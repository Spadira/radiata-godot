// ============================================================================================
//  VULKAN GS BACKEND -- PHASE 0
// ============================================================================================
//
//  WHY VULKAN, AFTER GPU_BACKEND_PLAN.md CHOSE GL 4.3
//  --------------------------------------------------
//  That recommendation rested on two facts: the Vulkan SDK was not installed, and the hard part
//  (expressing GS semantics as shaders) is identical under both APIs. Both still hold. The
//  reason for switching is a third fact the original decision did not weigh:
//
//      ⭐ PCSX2's GS renderer IS VULKAN, and PCSX2 is this project's slot-#1 ground truth for GS
//        BEHAVIOUR -- because no GS User's Manual exists on this machine. Checked, not assumed:
//        sce/doc/tips/gsknhow.pdf is 190 lines with zero COLCLAMP/FBA/CLUT/blend text, and
//        neither Graphics PDF describes COLCLAMP behaviourally. The SDK settles ENCODINGS
//        (eestruct.h/libgraph.h) and nothing more.
//
//  So matching PCSX2's API turns the oracle from "a thing to compare against" into "a reference
//  implementation to read". For a project whose entire method is differential, that is worth more
//  than the ~1,500 lines of setup GL saved.
//
//  ⚠ NOTHING ABOUT THE GS SEMANTICS CHANGES. gs_gpu_backend.h is the spec for both backends, and
//  every line marked [n] in it was paid for by measurement. The GLSL in gs_gl_backend.cpp is
//  #version 430 with std430 storage buffers and ports essentially verbatim; the live dispatch
//  path already passes its arguments in an Args STORAGE BUFFER rather than as uniforms (12.2218
//  rejected 24 rlSetUniform calls per primitive), which is exactly the shape Vulkan wants.
//
//  HOW THIS FILE LOADS VULKAN
//  --------------------------
//  ⚠ Deliberately NOT linked against vulkan-1.lib. The loader (vulkan-1.dll) ships with the
//  graphics driver and is already in System32 on this machine; the SDK is needed only for
//  HEADERS at compile time and glslc at build time. Loading dynamically means:
//    * the tree still builds and runs on a machine with no SDK,
//    * a missing loader is a LOUD runtime refusal, not a link error, and
//    * there is no silent-stub failure mode of the kind that made GL Phase 0 non-negotiable
//      (rlComputeShaderDispatch was an empty function under 3.3: code linked, rendered nothing,
//      no diagnostic).
//
//  PHASE 0, AND WHY IT IS SPLIT
//  ----------------------------
//  GPU_BACKEND_PLAN.md's Phase 0 is "verify a trivial compute dispatch writes to a storage
//  buffer". That is one claim resting on two independent mechanisms, so it is two steps here:
//
//    0a  DEVICE + MEMORY ROUND TRIP. Instance, device, compute queue, a 4 MB device-local
//        buffer, upload, read back, compare. NO SHADER. Needs no glslc, so it is verifiable the
//        moment the headers exist.
//    0b  COMPUTE DISPATCH. A trivial kernel writes a known pattern through binding 0; read back
//        and compare. Needs SPIR-V, i.e. glslc from the SDK.
//
//  If 0b fails, 0a tells you whether the failure is the device/memory model or the pipeline. The
//  GL path had to guess at that distinction for three sections.
//
//  STATUS: 0a implemented. 0b implemented but REFUSES LOUDLY until the SPIR-V blob is built --
//  see CMakeLists (PS2X_VK_SPIRV_DIR). SubmitBatch/Present are NOT implemented and say so on the
//  first call, exactly as the GL backend does. A batch that vanishes silently is the failure mode
//  this whole file is arranged to prevent.
// ============================================================================================

#include "runtime/gs/gs_gpu_backend.h"
#include "runtime/gs/gs_cpu_backend.h"

#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <chrono>
#include <cstring>
#include <string>
#include <vector>

#if defined(PS2X_HAVE_VULKAN)

#if defined(_WIN32)
#  define VK_NO_PROTOTYPES 1
#  define WIN32_LEAN_AND_MEAN 1
#  include <windows.h>
#endif
#include <vulkan/vulkan.h>

#if defined(PS2X_HAVE_SHADERC)
#  include <shaderc/shaderc.hpp>
#endif

namespace ps2x::gs
{
namespace
{

constexpr uint32_t kVramBytes = 4u * 1024u * 1024u;
// How many sprites may be recorded before a submit is forced. Bounded so the args ring is a fixed
// allocation and a pathological frame cannot grow it without limit.
constexpr uint32_t kBatchMax = 512u;

// ------------------------------------------------------------------------------------------
//  Dynamic loader. Only the entry points this backend actually calls, so an unresolved symbol
//  is a compile error naming exactly what was added, not a runtime null.
// ------------------------------------------------------------------------------------------
#define PS2X_VK_GLOBAL_FUNCS(X)                                                                \
    X(vkCreateInstance) X(vkEnumerateInstanceLayerProperties)                                   \
    X(vkEnumerateInstanceExtensionProperties)

#define PS2X_VK_INSTANCE_FUNCS(X)                                                              \
    X(vkDestroyInstance) X(vkEnumeratePhysicalDevices) X(vkGetPhysicalDeviceProperties) X(vkGetPhysicalDeviceFeatures)         \
    X(vkGetPhysicalDeviceMemoryProperties) X(vkGetPhysicalDeviceQueueFamilyProperties)          \
    X(vkCreateDevice) X(vkGetDeviceProcAddr)

// Optional: present only when VK_EXT_debug_utils is enabled, so these load separately and a null
// is not an error.
#define PS2X_VK_DEBUG_FUNCS(X)                                                                     X(vkCreateDebugUtilsMessengerEXT) X(vkDestroyDebugUtilsMessengerEXT)

#define PS2X_VK_DEVICE_FUNCS(X)                                                                \
    X(vkDestroyDevice) X(vkGetDeviceQueue) X(vkCreateBuffer) X(vkDestroyBuffer)                 \
    X(vkGetBufferMemoryRequirements) X(vkAllocateMemory) X(vkFreeMemory) X(vkBindBufferMemory)  \
    X(vkMapMemory) X(vkUnmapMemory) X(vkFlushMappedMemoryRanges)                                \
    X(vkInvalidateMappedMemoryRanges) X(vkCreateCommandPool) X(vkDestroyCommandPool)            \
    X(vkAllocateCommandBuffers) X(vkFreeCommandBuffers) X(vkBeginCommandBuffer)                 \
    X(vkEndCommandBuffer) X(vkCmdCopyBuffer) X(vkCmdPipelineBarrier) X(vkQueueSubmit)           \
    X(vkQueueWaitIdle) X(vkDeviceWaitIdle) X(vkCreateFence) X(vkDestroyFence)                   \
    X(vkWaitForFences) X(vkResetFences) X(vkCreateShaderModule) X(vkDestroyShaderModule)        \
    X(vkCreateDescriptorSetLayout) X(vkDestroyDescriptorSetLayout) X(vkCreateDescriptorPool)    \
    X(vkDestroyDescriptorPool) X(vkAllocateDescriptorSets) X(vkUpdateDescriptorSets)            \
    X(vkCreatePipelineLayout) X(vkDestroyPipelineLayout) X(vkCreateComputePipelines)            \
    X(vkDestroyPipeline) X(vkCmdBindPipeline) X(vkCmdBindDescriptorSets) X(vkCmdDispatch)

#define PS2X_VK_DECL(name) PFN_##name name = nullptr;
struct VkApi
{
    PFN_vkGetInstanceProcAddr vkGetInstanceProcAddr = nullptr;
    PS2X_VK_GLOBAL_FUNCS(PS2X_VK_DECL)
    PS2X_VK_INSTANCE_FUNCS(PS2X_VK_DECL)
    PS2X_VK_DEBUG_FUNCS(PS2X_VK_DECL)
    PS2X_VK_DEVICE_FUNCS(PS2X_VK_DECL)
};
#undef PS2X_VK_DECL

VkApi g_vk;
void *g_loaderModule = nullptr;

void Log(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    std::fprintf(stderr, "[vkgs] ");
    std::vfprintf(stderr, fmt, ap);
    std::fprintf(stderr, "%c", 10);
    va_end(ap);
    std::fflush(stderr);
}

// Every failure path in this file goes through here. The project's rule is that a backend must
// never fail quietly -- the GL Phase 0 lesson was a silent empty dispatch function.
bool Refuse(const char *what, VkResult r)
{
    Log("REFUSING: %s failed (VkResult %d)", what, (int)r);
    return false;
}

// ------------------------------------------------------------------------------------------
//  VALIDATION OUTPUT.
//  ⚠ Enabling the layer is NOT the same as being able to hear it. Without a debug messenger the
//  Khronos layer's default sink on Windows is OutputDebugString -- invisible in a console -- so a
//  run reported as "passed under validation" would establish only that the layer LOADED. That is
//  the exact shape of the capped-probe errors this project keeps paying for: an instrument that
//  cannot report, read as an instrument that found nothing.
//
//  So messages go to stderr, they are COUNTED, and PS2X_VKVALIDATE_SELFTEST provokes a KNOWN
//  error to prove the channel carries one -- before any conclusion is drawn from its silence.
// ------------------------------------------------------------------------------------------
unsigned long long g_valErrors = 0ull, g_valWarnings = 0ull, g_valOther = 0ull;

VKAPI_ATTR VkBool32 VKAPI_CALL DebugCb(VkDebugUtilsMessageSeverityFlagBitsEXT severity,
                                       VkDebugUtilsMessageTypeFlagsEXT types,
                                       const VkDebugUtilsMessengerCallbackDataEXT *data,
                                       void *user)
{
    (void)types; (void)user;
    const char *tag = "INFO";
    if (severity & VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT)        { tag = "ERROR";   ++g_valErrors; }
    else if (severity & VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT) { tag = "WARNING"; ++g_valWarnings; }
    else                                                                 { ++g_valOther; }
    std::fprintf(stderr, "[vkval] %s: %s%c", tag,
                 (data != nullptr && data->pMessage != nullptr) ? data->pMessage : "(no message)", 10);
    std::fflush(stderr);
    return VK_FALSE;   // a reporter, not a policy: never abort the call
}

bool LoadLoader()
{
    if (g_loaderModule != nullptr) return true;
#if defined(_WIN32)
    HMODULE h = ::LoadLibraryA("vulkan-1.dll");
    if (h == nullptr)
    {
        Log("REFUSING: vulkan-1.dll not found. That DLL ships with the GPU driver, so this means "
            "no Vulkan-capable driver is installed -- not that the SDK is missing.");
        return false;
    }
    g_loaderModule = (void *)h;
    g_vk.vkGetInstanceProcAddr =
        (PFN_vkGetInstanceProcAddr)::GetProcAddress(h, "vkGetInstanceProcAddr");
#else
    Log("REFUSING: dynamic Vulkan loading is only wired for Win32 in this file.");
    return false;
#endif
    if (g_vk.vkGetInstanceProcAddr == nullptr)
        return Refuse("GetProcAddress(vkGetInstanceProcAddr)", VK_ERROR_INITIALIZATION_FAILED);

#define PS2X_VK_LOAD_GLOBAL(name)                                                              \
    g_vk.name = (PFN_##name)g_vk.vkGetInstanceProcAddr(VK_NULL_HANDLE, #name);                  \
    if (g_vk.name == nullptr) { Log("REFUSING: global entry point %s missing", #name); return false; }
    PS2X_VK_GLOBAL_FUNCS(PS2X_VK_LOAD_GLOBAL)
#undef PS2X_VK_LOAD_GLOBAL
    return true;
}

// ------------------------------------------------------------------------------------------
//  SPIR-V loading. The blobs are produced at build time by glslc from the SAME GLSL the GL
//  backend runs -- not a retyped copy. PS2X_VK_SPIRV_DIR is baked in by CMake.
// ------------------------------------------------------------------------------------------
#ifndef PS2X_VK_SPIRV_DIR
#  define PS2X_VK_SPIRV_DIR ""
#endif

bool LoadSpirv(const char *name, std::vector<uint32_t> &out)
{
    const std::string dir = PS2X_VK_SPIRV_DIR;
    if (dir.empty())
    {
        Log("REFUSING: no SPIR-V directory was baked in. The Vulkan SDK was not found at CONFIGURE "
            "time, so glslc never ran. Install the SDK and re-run cmake -- this is a build gap, "
            "not a runtime one.");
        return false;
    }
    const std::string path = dir + "/" + name;
    std::FILE *f = std::fopen(path.c_str(), "rb");
    if (f == nullptr) { Log("REFUSING: cannot open SPIR-V %s", path.c_str()); return false; }
    std::fseek(f, 0, SEEK_END);
    const long n = std::ftell(f);
    std::fseek(f, 0, SEEK_SET);
    if (n <= 0 || (n % 4) != 0)
    {
        Log("REFUSING: %s is %ld bytes -- SPIR-V must be a non-empty multiple of 4", path.c_str(), n);
        std::fclose(f);
        return false;
    }
    out.resize((size_t)n / 4u);
    const size_t got = std::fread(out.data(), 1, (size_t)n, f);
    std::fclose(f);
    if (got != (size_t)n) { Log("REFUSING: short read on %s", path.c_str()); return false; }
    if (out[0] != 0x07230203u)
    {
        Log("REFUSING: %s does not start with the SPIR-V magic (got 0x%08X)", path.c_str(), out[0]);
        return false;
    }
    return true;
}

// ------------------------------------------------------------------------------------------
//  GLSL -> SPIR-V, IN PROCESS.
//
//  ⚠ This is required by the project's validation method, not chosen for convenience. The GS
//  kernels are assembled as STRINGS at runtime, and the 82 arms that validated them prove they
//  are not vacuous by MUTATING that string (ApplyGlMutant, gs_gl_backend.cpp:3859) -- it caught
//  four mutants that had deleted the very code they were meant to test. Compile the SPIR-V at
//  build time and every one of those arms becomes impossible.
//
//  shaderc_combined is static, so this costs build time only; the shipped binary needs no SDK.
// ------------------------------------------------------------------------------------------
bool CompileGlsl(const std::string &src, const char *label, std::vector<uint32_t> &out)
{
#if defined(PS2X_HAVE_SHADERC)
    shaderc::Compiler compiler;
    shaderc::CompileOptions opts;
    opts.SetTargetEnvironment(shaderc_target_env_vulkan, shaderc_env_version_vulkan_1_1);
    opts.SetOptimizationLevel(shaderc_optimization_level_performance);

    const shaderc::SpvCompilationResult res =
        compiler.CompileGlslToSpv(src, shaderc_compute_shader, label, opts);
    if (res.GetCompilationStatus() != shaderc_compilation_status_success)
    {
        // Print the message in full. A truncated shader diagnostic is worse than none: it names a
        // line number in a file that does not exist on disk, so the text has to carry the context.
        Log("REFUSING: %s failed to compile (%d error(s)):%c%s", label,
            (int)res.GetNumErrors(), 10, res.GetErrorMessage().c_str());
        return false;
    }
    out.assign(res.cbegin(), res.cend());
    if (out.empty() || out[0] != 0x07230203u)
    {
        Log("REFUSING: %s compiled but produced no valid SPIR-V", label);
        return false;
    }
    if (res.GetNumWarnings() != 0)
        Log("%s: %d warning(s):%c%s", label, (int)res.GetNumWarnings(), 10,
            res.GetErrorMessage().c_str());
    return true;
#else
    (void)src; (void)out;
    Log("REFUSING: %s cannot be compiled -- this binary was built without shaderc. That disables "
        "the mutation-based validation arms too, so it is a build gap that matters.", label);
    return false;
#endif
}

struct Buffer
{
    VkBuffer buf = VK_NULL_HANDLE;
    VkDeviceMemory mem = VK_NULL_HANDLE;
    uint32_t bytes = 0;
    bool hostVisible = false;
    bool hostCoherent = false;
};

class VkGsBackend final : public IGpuGsBackend
{
public:
    bool Initialise(void *existingContext, GpuGsCaps &outCaps) override;
    void Shutdown() override;
    void UploadVram(const uint8_t *src, uint32_t byteOffset, uint32_t byteCount) override;
    void ReadBackVram(uint8_t *dst, uint32_t byteOffset, uint32_t byteCount) override;
    void SubmitBatch(const GSPrimitiveBatch &batch) override;
    void Flush() override { FlushPending(); }
    void Present(uint32_t displayFbp, uint32_t displayFbw, uint32_t width, uint32_t height,
                 bool fieldDouble) override;

    bool ValidationChannelSpeaks();
    unsigned long long BaselineErrors() const { return m_baselineErrors; }
    // 12.2817: the DISPATCH stage has never had a census. 12.2816 established it is the binding
    // gate -- 17-42% of primitives reach the CPU here despite 99.8% passing the eligibility
    // filters, and every one costs a 4 MB drag-back. These counters have existed all along
    // (m_sprRefused, m_triRefused) and were never printed, exactly like 12.2594's handover count.
    void DispatchCensus()
    {
        // 12.2825: gated for the same reason as the raster timer -- four adds and a modulo on
        // every dispatch is instrumentation, not product.
        static const bool s_on = [] {
            const char *e = std::getenv("PS2X_VKDISP");
            return e != nullptr && e[0] != '0';
        }();
        if (!s_on) return;
        const unsigned long long tot = m_sprDispatched + m_sprRefused + m_triDispatched + m_triRefused;
        if (tot == 0ull || (tot % 20000ull) != 0ull) return;
        std::fprintf(stderr,
            "[vkdisp] sprites: ok=%llu refused=%llu | triangles: ok=%llu refused=%llu"
            " | refused share %.1f%%\n",
            m_sprDispatched, m_sprRefused, m_triDispatched, m_triRefused,
            100.0 * (double)(m_sprRefused + m_triRefused) / (double)tot);
        std::fprintf(stderr, "[trihit] batched=%llu noWork=%llu stride=%u B slots=%u%c",
                     m_triBatched, m_triNoWork, m_triArgStride, kBatchMax, 10);
        std::fflush(stderr);
    }
    void Counters(unsigned long long &d, unsigned long long &r, unsigned long long &n,
                  unsigned long long &a) const
    { d = m_sprDispatched; r = m_sprRefused; n = m_sprNoWork; a = m_sprAlias; }
    bool Phase0aMemoryRoundTrip();
    bool Phase0bComputeDispatch();
    bool SaturationBench();
    bool EnsureTrianglePath();
    int DispatchTriangle(const GSPrimitiveBatch &batch);
    bool BuildSpritePipeline(const std::vector<uint32_t> &spirv);
    bool EnsureSpritePath();
    int DispatchSprite(const GSPrimitiveBatch &batch);

private:
    bool CreateBuffer(uint32_t bytes, VkBufferUsageFlags usage, VkMemoryPropertyFlags want,
                      Buffer &out);
    void DestroyBuffer(Buffer &b);
    uint32_t FindMemoryType(uint32_t typeBits, VkMemoryPropertyFlags want, bool &found) const;
    VkCommandBuffer BeginOneShot();
    bool EndOneShotAndWait(VkCommandBuffer cb);
    bool EndAndWaitReusable(VkCommandBuffer cb);
    bool FlushPending();

    VkInstance m_instance = VK_NULL_HANDLE;
    VkDebugUtilsMessengerEXT m_messenger = VK_NULL_HANDLE;
    VkPhysicalDevice m_phys = VK_NULL_HANDLE;
    VkDevice m_device = VK_NULL_HANDLE;
    VkQueue m_queue = VK_NULL_HANDLE;
    uint32_t m_queueFamily = 0xFFFFFFFFu;
    VkCommandPool m_pool = VK_NULL_HANDLE;
    VkPhysicalDeviceMemoryProperties m_memProps{};
    VkPhysicalDeviceProperties m_props{};

    Buffer m_vram;      // 4 MB, device-local: the GS local memory
    Buffer m_staging;   // host-visible mirror for UPLOAD
    // 12.2596: a SEPARATE readback buffer, HOST_CACHED. The two directions want opposite memory:
    // uploads want write-combined (fast CPU writes, no read-back), readbacks want cached (fast CPU
    // reads). Sharing one HOST_COHERENT buffer gave 9.74 GB/s up and 0.37 GB/s down, because
    // memcpy FROM write-combined memory is uncached and catastrophic.
    Buffer m_readback;

    bool m_ready = false;
    unsigned long long m_droppedBatches = 0ull;
    unsigned long long m_presentCalls = 0ull;
    unsigned long long m_baselineErrors = 0ull, m_baselineWarnings = 0ull;
    // 12.2587: PS2X_VKTIME=1. Split so the measurement can ANSWER the batching question rather
    // than just size the total: m_nsSubmit is the per-sprite command-buffer + submit + wait that
    // batching would amortise; m_nsArgs is the args upload it would not.
    unsigned long long m_nsArgs = 0ull, m_timed = 0ull;
    // ⚠ Split by ALIASING. 38% of live dispatches carry a 4 MB vkCmdCopyBuffer inside the timed
    // command buffer, so a single blended mean attributes the snapshot's cost to dispatch
    // overhead. They need different fixes -- batching removes submit/wait, a smaller or
    // double-buffered snapshot removes the copy -- so they are counted apart.
    unsigned long long m_nsPlain = 0ull, m_nPlain = 0ull;
    unsigned long long m_nsAliased = 0ull, m_nAliased = 0ull;
    // 12.2588: pixels dispatched, so ns/dispatch can be divided into ns/px x px/dispatch. A
    // per-dispatch CONSTANT that grows is a leak; a constant px COST with growing px/dispatch is
    // the workload changing. The two need different fixes and the blended figure cannot tell them
    // apart. Windowed as well as cumulative -- 12.2526/12.2534 both record a lifetime mean being
    // quoted as a marginal cost.
    unsigned long long m_pxPlain = 0ull, m_pxAliased = 0ull;
    unsigned long long m_wNs = 0ull, m_wPx = 0ull, m_wN = 0ull;
    VkDescriptorSetLayout m_spriteSetLayout = VK_NULL_HANDLE;
    VkPipelineLayout m_spriteLayout = VK_NULL_HANDLE;
    VkPipeline m_spritePipe = VK_NULL_HANDLE;
    // 12.2602: the triangle path needs its OWN layout and pipeline -- binding 2 is Fargs (floats)
    // here and Tex in the sprite kernel (12.2598), so the two are not interchangeable.
    VkDescriptorSetLayout m_triSetLayout = VK_NULL_HANDLE;
    VkPipelineLayout m_triLayout = VK_NULL_HANDLE;
    VkPipeline m_triPipe = VK_NULL_HANDLE;
    VkDescriptorPool m_triPool = VK_NULL_HANDLE;
    VkDescriptorSet m_triSet = VK_NULL_HANDLE;
    Buffer m_triArgs, m_triFargs;
    // 12.3240: the triangle path is now BATCHED like the sprite path. Its args live in a ring so
    // a recorded-but-unsubmitted dispatch cannot have its arguments overwritten by the next
    // triangle -- which is the only reason the old code had to wait.
    uint32_t m_triSlot = 0u;
    uint32_t m_triArgStride = 0u;    // 46*4 rounded up to minStorageBufferOffsetAlignment
    uint32_t m_triFargStride = 0u;   // 20*4 likewise
    bool m_triReady = false;
    unsigned long long m_triDispatched = 0ull, m_triRefused = 0ull, m_triNoWork = 0ull;
    unsigned long long m_triBatched = 0ull;   // 12.3240/12.3217: proves the batched path ran
    VkDescriptorPool m_spritePool = VK_NULL_HANDLE;
    VkDescriptorSet m_spriteSet = VK_NULL_HANDLE;       // Tex bound to VRAM (the common case)
    VkDescriptorSet m_spriteSetAlias = VK_NULL_HANDLE;  // Tex bound to the snapshot
    Buffer m_args;                                      // binding 1: 39 int32
    Buffer m_scratch;                                   // binding 2 when the texture aliases
    // 12.2588: ONE command buffer, reset and reused. The first version allocated and freed one
    // per dispatch; with px/dispatch flat at ~9,190 the per-pixel cost still climbed 11 -> 14
    // ns/px over 8,000 dispatches, so something was accumulating and pool churn is the candidate
    // this tests.
    VkCommandBuffer m_cb = VK_NULL_HANDLE;
    // 12.2589: BATCHING. The GS is strictly in-order per pixel and blend/Z are read-modify-write,
    // so consecutive sprites must not race -- but that ordering is a DEVICE property. A pipeline
    // barrier between dispatches INSIDE one command buffer enforces it exactly, at no host cost.
    // What the old code paid per sprite was a vkQueueWaitIdle: a full host round trip that also
    // left the GPU idle long enough for the driver to hold it at 210-855 MHz (12.2588).
    bool m_recording = false;
    uint32_t m_pending = 0u;
    uint32_t m_argSlot = 0u;
    uint32_t m_argStride = 0u;          // 40*4 rounded up to minStorageBufferOffsetAlignment
    unsigned long long m_flushes = 0ull, m_flushSprites = 0ull;
    // ⚠ The submit+wait did not disappear when batching landed -- it MOVED here. Recording cost
    // alone is a partial quoted as a total, which is the error 12.2526 and 12.2534 both document.
    unsigned long long m_nsFlush = 0ull;
    unsigned long long m_aliasBytes = 0ull;
    bool m_spriteReady = false;
    unsigned long long m_sprDispatched = 0ull, m_sprRefused = 0ull,
                       m_sprNoWork = 0ull, m_sprAlias = 0ull;
};

uint32_t VkGsBackend::FindMemoryType(uint32_t typeBits, VkMemoryPropertyFlags want,
                                     bool &found) const
{
    for (uint32_t i = 0; i < m_memProps.memoryTypeCount; ++i)
    {
        if ((typeBits & (1u << i)) == 0u) continue;
        if ((m_memProps.memoryTypes[i].propertyFlags & want) == want) { found = true; return i; }
    }
    found = false;
    return 0u;
}

bool VkGsBackend::CreateBuffer(uint32_t bytes, VkBufferUsageFlags usage,
                               VkMemoryPropertyFlags want, Buffer &out)
{
    VkBufferCreateInfo bi{};
    bi.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
    bi.size = bytes;
    bi.usage = usage;
    bi.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    VkResult r = g_vk.vkCreateBuffer(m_device, &bi, nullptr, &out.buf);
    if (r != VK_SUCCESS) return Refuse("vkCreateBuffer", r);

    VkMemoryRequirements req{};
    g_vk.vkGetBufferMemoryRequirements(m_device, out.buf, &req);

    bool found = false;
    uint32_t type = FindMemoryType(req.memoryTypeBits, want, found);
    if (!found)
    {
        // Fall back to plain host-visible. Recorded rather than hidden: on this hardware the
        // preferred type should exist, so a fallback that fires is information.
        const VkMemoryPropertyFlags alt =
            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
        type = FindMemoryType(req.memoryTypeBits, alt, found);
        if (!found)
        {
            Log("REFUSING: no memory type satisfies 0x%X for a %u-byte buffer", (unsigned)want, bytes);
            return false;
        }
        Log("NOTE: memory property 0x%X unavailable; fell back to HOST_VISIBLE|COHERENT",
            (unsigned)want);
    }

    VkMemoryAllocateInfo ai{};
    ai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    ai.allocationSize = req.size;
    ai.memoryTypeIndex = type;
    r = g_vk.vkAllocateMemory(m_device, &ai, nullptr, &out.mem);
    if (r != VK_SUCCESS) return Refuse("vkAllocateMemory", r);
    r = g_vk.vkBindBufferMemory(m_device, out.buf, out.mem, 0);
    if (r != VK_SUCCESS) return Refuse("vkBindBufferMemory", r);

    const VkMemoryPropertyFlags got = m_memProps.memoryTypes[type].propertyFlags;
    out.bytes = bytes;
    out.hostVisible = (got & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) != 0u;
    out.hostCoherent = (got & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) != 0u;
    return true;
}

void VkGsBackend::DestroyBuffer(Buffer &b)
{
    if (b.buf != VK_NULL_HANDLE) { g_vk.vkDestroyBuffer(m_device, b.buf, nullptr); b.buf = VK_NULL_HANDLE; }
    if (b.mem != VK_NULL_HANDLE) { g_vk.vkFreeMemory(m_device, b.mem, nullptr); b.mem = VK_NULL_HANDLE; }
    b.bytes = 0;
}

VkCommandBuffer VkGsBackend::BeginOneShot()
{
    // 12.2609: anything that opens its OWN command buffer must be ordered after work already
    // recorded into the shared one. Without this, a deferred UploadVram submitted later lands
    // AFTER the one-shot dispatch that was supposed to read it -- which is exactly how Phase 0b
    // began reporting >>still the poison value: the dispatch did NOTHING<<. The instrument named
    // the failure precisely because it asserts on CONTENT and prints what it actually found.
    FlushPending();

    VkCommandBufferAllocateInfo ai{};
    ai.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
    ai.commandPool = m_pool;
    ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    ai.commandBufferCount = 1;
    VkCommandBuffer cb = VK_NULL_HANDLE;
    if (g_vk.vkAllocateCommandBuffers(m_device, &ai, &cb) != VK_SUCCESS) return VK_NULL_HANDLE;

    VkCommandBufferBeginInfo bi{};
    bi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    if (g_vk.vkBeginCommandBuffer(cb, &bi) != VK_SUCCESS)
    {
        g_vk.vkFreeCommandBuffers(m_device, m_pool, 1, &cb);
        return VK_NULL_HANDLE;
    }
    return cb;
}

// Same submit/wait as EndOneShotAndWait, minus the free -- the buffer is owned and reused.
// Submit whatever is recorded and wait. Called from the points that OBSERVE VRAM -- a readback
// or an upload that raced pending work would be a silent corruption, and the hybrid backend never
// calls Flush() on the GPU backend at all (gs_hybrid_backend.cpp:286 forwards it to the CPU one),
// so relying on that would have left the batch unsubmitted until the ring filled.
bool VkGsBackend::FlushPending()
{
    if (!m_recording) { m_argSlot = 0u; m_triSlot = 0u; return true; }   // 12.3240
    m_recording = false;
    const std::chrono::steady_clock::time_point f0 = std::chrono::steady_clock::now();
    const bool ok = EndAndWaitReusable(m_cb);
    m_nsFlush += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
        std::chrono::steady_clock::now() - f0).count();
    ++m_flushes;
    m_flushSprites += m_pending;
    m_pending = 0u;
    m_argSlot = 0u;
    m_triSlot = 0u;   // 12.3240: the triangle ring is submitted with the sprite ring
    return ok;
}

bool VkGsBackend::EndAndWaitReusable(VkCommandBuffer cb)
{
    VkResult r = g_vk.vkEndCommandBuffer(cb);
    if (r != VK_SUCCESS) return Refuse("vkEndCommandBuffer(reusable)", r);
    VkSubmitInfo si{};
    si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
    si.commandBufferCount = 1;
    si.pCommandBuffers = &cb;
    r = g_vk.vkQueueSubmit(m_queue, 1, &si, VK_NULL_HANDLE);
    if (r != VK_SUCCESS) return Refuse("vkQueueSubmit(reusable)", r);
    r = g_vk.vkQueueWaitIdle(m_queue);
    if (r != VK_SUCCESS) return Refuse("vkQueueWaitIdle(reusable)", r);
    return true;
}

bool VkGsBackend::EndOneShotAndWait(VkCommandBuffer cb)
{
    VkResult r = g_vk.vkEndCommandBuffer(cb);
    if (r != VK_SUCCESS) { g_vk.vkFreeCommandBuffers(m_device, m_pool, 1, &cb); return Refuse("vkEndCommandBuffer", r); }

    VkSubmitInfo si{};
    si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
    si.commandBufferCount = 1;
    si.pCommandBuffers = &cb;
    r = g_vk.vkQueueSubmit(m_queue, 1, &si, VK_NULL_HANDLE);
    if (r != VK_SUCCESS) { g_vk.vkFreeCommandBuffers(m_device, m_pool, 1, &cb); return Refuse("vkQueueSubmit", r); }
    r = g_vk.vkQueueWaitIdle(m_queue);
    g_vk.vkFreeCommandBuffers(m_device, m_pool, 1, &cb);
    if (r != VK_SUCCESS) return Refuse("vkQueueWaitIdle", r);
    return true;
}

bool VkGsBackend::Initialise(void *existingContext, GpuGsCaps &outCaps)
{
    (void)existingContext;   // Vulkan does not borrow raylib's GL context.
    if (m_ready) return true;
    if (!LoadLoader()) return false;

    // ---- instance -------------------------------------------------------------------------
    // ------------------------------------------------------------------------------------
    //  ⚠ THIRD-PARTY IMPLICIT LAYERS ARE DISABLED BY DEFAULT, and that is a deliberate
    //  behaviour choice rather than a tidy-up. This machine registers SIX of them in
    //  HKLM\SOFTWARE\Khronos\Vulkan\ImplicitLayers -- OBS capture, ReShade, GOG Galaxy overlay,
    //  Epic Online Services overlay, Steam overlay, Steam Fossilize -- and every one of them
    //  injects into every Vulkan instance created on it.
    //
    //  Two reasons that is unacceptable for THIS backend specifically:
    //    1. It is a rendering-correctness project whose entire method is differential. An overlay
    //       or a pipeline-capture layer in the instance is uncontrolled state sitting between the
    //       kernel under test and the result being compared.
    //    2. ReShade's layer FAILS TO LOAD here (error 1114, DLL_INIT_FAILED -- it wants a
    //       swapchain and this is a compute-only instance), so it emits a validation ERROR at
    //       instance creation on every single run. Left in place, that error is foreign noise in
    //       a tally whose whole value is that it reads zero.
    //
    //  ⚠ CAVEAT, measured: `~implicit~` is indiscriminate. It also disables NVIDIA's own
    //  VK_LAYER_NV_optimus and VK_LAYER_NV_present. On THIS machine that is harmless -- device
    //  enumeration still selects the RTX 3070, verified -- but on hybrid graphics NV_optimus is
    //  what steers a Vulkan app onto the discrete GPU. If this backend ever runs on a laptop and
    //  reports an integrated device, THIS LINE IS THE FIRST SUSPECT.
    //  PS2X_VKALLOWLAYERS=1 restores them. Requires loader >= 1.3.234; harmless on older ones.
    if (std::getenv("PS2X_VKALLOWLAYERS") == nullptr)
    {
#if defined(_WIN32)
        _putenv_s("VK_LOADER_LAYERS_DISABLE", "~implicit~");
#endif
        Log("third-party implicit layers DISABLED for this instance "
            "(PS2X_VKALLOWLAYERS=1 to keep them)");
    }
    else
    {
        Log("⚠ third-party implicit layers ALLOWED -- overlay/capture layers are in this instance");
    }

    const bool wantValidation = std::getenv("PS2X_VKVALIDATE") != nullptr;
    std::vector<const char *> layers;
    if (wantValidation)
    {
        uint32_t n = 0;
        g_vk.vkEnumerateInstanceLayerProperties(&n, nullptr);
        std::vector<VkLayerProperties> props(n);
        if (n != 0) g_vk.vkEnumerateInstanceLayerProperties(&n, props.data());
        bool have = false;
        for (const auto &p : props)
            if (std::strcmp(p.layerName, "VK_LAYER_KHRONOS_validation") == 0) have = true;
        if (have) { layers.push_back("VK_LAYER_KHRONOS_validation"); Log("validation layer ENABLED"); }
        else       Log("PS2X_VKVALIDATE set but VK_LAYER_KHRONOS_validation is not installed -- "
                       "continuing WITHOUT validation. Do not read a clean run as a validated one.");
    }

    VkApplicationInfo app{};
    app.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app.pApplicationName = "ps2x";
    app.apiVersion = VK_API_VERSION_1_1;

    // VK_EXT_debug_utils is what makes validation AUDIBLE. Requested only alongside the layer.
    std::vector<const char *> exts;
    if (!layers.empty()) exts.push_back(VK_EXT_DEBUG_UTILS_EXTENSION_NAME);

    VkDebugUtilsMessengerCreateInfoEXT dbg{};
    dbg.sType = VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT;
    dbg.messageSeverity = VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT |
                          VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT;
    dbg.messageType = VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT |
                      VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT |
                      VK_DEBUG_UTILS_MESSAGE_TYPE_PERFORMANCE_BIT_EXT;
    dbg.pfnUserCallback = &DebugCb;

    VkInstanceCreateInfo ici{};
    ici.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    ici.pApplicationInfo = &app;
    ici.enabledLayerCount = (uint32_t)layers.size();
    ici.ppEnabledLayerNames = layers.empty() ? nullptr : layers.data();
    ici.enabledExtensionCount = (uint32_t)exts.size();
    ici.ppEnabledExtensionNames = exts.empty() ? nullptr : exts.data();
    // Chaining it here means errors raised BY vkCreateInstance are reported too -- a messenger
    // created afterwards cannot see them.
    if (!layers.empty()) ici.pNext = &dbg;
    VkResult r = g_vk.vkCreateInstance(&ici, nullptr, &m_instance);
    if (r != VK_SUCCESS) return Refuse("vkCreateInstance", r);

#define PS2X_VK_LOAD_INSTANCE(name)                                                            \
    g_vk.name = (PFN_##name)g_vk.vkGetInstanceProcAddr(m_instance, #name);                      \
    if (g_vk.name == nullptr) { Log("REFUSING: instance entry point %s missing", #name); return false; }
    PS2X_VK_INSTANCE_FUNCS(PS2X_VK_LOAD_INSTANCE)
#undef PS2X_VK_LOAD_INSTANCE

    if (!layers.empty())
    {
        g_vk.vkCreateDebugUtilsMessengerEXT = (PFN_vkCreateDebugUtilsMessengerEXT)
            g_vk.vkGetInstanceProcAddr(m_instance, "vkCreateDebugUtilsMessengerEXT");
        g_vk.vkDestroyDebugUtilsMessengerEXT = (PFN_vkDestroyDebugUtilsMessengerEXT)
            g_vk.vkGetInstanceProcAddr(m_instance, "vkDestroyDebugUtilsMessengerEXT");
        if (g_vk.vkCreateDebugUtilsMessengerEXT == nullptr ||
            g_vk.vkCreateDebugUtilsMessengerEXT(m_instance, &dbg, nullptr, &m_messenger) != VK_SUCCESS)
        {
            // Not fatal, but it MUST be said: from here on, silence would mean nothing.
            Log("WARNING: validation layer is on but the debug messenger could NOT be created. "
                "Layer output is going to OutputDebugString, not here. Do not read a quiet run "
                "as a clean one.");
        }
    }

    // ---- physical device ------------------------------------------------------------------
    uint32_t count = 0;
    g_vk.vkEnumeratePhysicalDevices(m_instance, &count, nullptr);
    if (count == 0) { Log("REFUSING: no Vulkan physical devices"); return false; }
    std::vector<VkPhysicalDevice> devices(count);
    g_vk.vkEnumeratePhysicalDevices(m_instance, &count, devices.data());

    for (VkPhysicalDevice d : devices)
    {
        VkPhysicalDeviceProperties p{};
        g_vk.vkGetPhysicalDeviceProperties(d, &p);
        if (m_phys == VK_NULL_HANDLE || p.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU)
        {
            m_phys = d;
            m_props = p;
            if (p.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) break;
        }
    }
    g_vk.vkGetPhysicalDeviceMemoryProperties(m_phys, &m_memProps);
    Log("device: %s  api %u.%u.%u  maxWorkgroupX=%u  maxStorageRange=%u MB",
        m_props.deviceName,
        VK_VERSION_MAJOR(m_props.apiVersion), VK_VERSION_MINOR(m_props.apiVersion),
        VK_VERSION_PATCH(m_props.apiVersion),
        m_props.limits.maxComputeWorkGroupCount[0],
        (unsigned)(m_props.limits.maxStorageBufferRange / (1024u * 1024u)));

    // ---- compute queue --------------------------------------------------------------------
    uint32_t qn = 0;
    g_vk.vkGetPhysicalDeviceQueueFamilyProperties(m_phys, &qn, nullptr);
    std::vector<VkQueueFamilyProperties> qs(qn);
    g_vk.vkGetPhysicalDeviceQueueFamilyProperties(m_phys, &qn, qs.data());
    for (uint32_t i = 0; i < qn; ++i)
        if ((qs[i].queueFlags & VK_QUEUE_COMPUTE_BIT) != 0u) { m_queueFamily = i; break; }
    if (m_queueFamily == 0xFFFFFFFFu) { Log("REFUSING: no compute-capable queue family"); return false; }

    const float prio = 1.0f;
    VkDeviceQueueCreateInfo qci{};
    qci.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
    qci.queueFamilyIndex = m_queueFamily;
    qci.queueCount = 1;
    qci.pQueuePriorities = &prio;

    // 12.2603: the TRIANGLE kernel declares SPIR-V capability Float64 (it interpolates in double
    // precision), and creating a shader module that uses a capability the device was not created
    // with is invalid usage -- it happens to work on this NVIDIA part, which is exactly why the
    // validation layer had to be the thing that noticed. Requested only when supported, so a
    // device without fp64 refuses loudly instead of miscompiling.
    VkPhysicalDeviceFeatures avail{};
    g_vk.vkGetPhysicalDeviceFeatures(m_phys, &avail);
    VkPhysicalDeviceFeatures want{};
    if (avail.shaderFloat64) want.shaderFloat64 = VK_TRUE;
    else Log("WARNING: device reports NO shaderFloat64; the triangle kernel needs it");

    VkDeviceCreateInfo dci{};
    dci.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
    dci.queueCreateInfoCount = 1;
    dci.pQueueCreateInfos = &qci;
    dci.pEnabledFeatures = &want;
    r = g_vk.vkCreateDevice(m_phys, &dci, nullptr, &m_device);
    if (r != VK_SUCCESS) return Refuse("vkCreateDevice", r);

#define PS2X_VK_LOAD_DEVICE(name)                                                              \
    g_vk.name = (PFN_##name)g_vk.vkGetDeviceProcAddr(m_device, #name);                          \
    if (g_vk.name == nullptr) { Log("REFUSING: device entry point %s missing", #name); return false; }
    PS2X_VK_DEVICE_FUNCS(PS2X_VK_LOAD_DEVICE)
#undef PS2X_VK_LOAD_DEVICE

    g_vk.vkGetDeviceQueue(m_device, m_queueFamily, 0, &m_queue);

    VkCommandPoolCreateInfo pci{};
    pci.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
    pci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
    pci.queueFamilyIndex = m_queueFamily;
    r = g_vk.vkCreateCommandPool(m_device, &pci, nullptr, &m_pool);
    if (r != VK_SUCCESS) return Refuse("vkCreateCommandPool", r);

    // 12.2609: the shared command buffer is allocated HERE, not in EnsureSpritePath. Deferred
    // uploads record into it, and UploadVram runs long before any sprite path exists -- Phase 0a
    // uploads 4 MB immediately after Initialise. Allocating it lazily left m_cb null on that path
    // and vkBeginCommandBuffer(VK_NULL_HANDLE) segfaulted: exit 139 on the first run, which is the
    // loud version of this mistake and much better than the quiet one.
    VkCommandBufferAllocateInfo cbai{};
    cbai.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
    cbai.commandPool = m_pool;
    cbai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    cbai.commandBufferCount = 1;
    r = g_vk.vkAllocateCommandBuffers(m_device, &cbai, &m_cb);
    if (r != VK_SUCCESS) return Refuse("vkAllocateCommandBuffers(shared)", r);

    // ---- GS local memory ------------------------------------------------------------------
    // 4 MB device-local storage buffer. TRANSFER_SRC|DST because upload and readback go through
    // a staging copy rather than a persistent map: the readback path is explicitly allowed to be
    // slow (gs_gpu_backend.h) and must never sit on the per-draw path.
    if (!CreateBuffer(kVramBytes,
                      VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT |
                          VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                      VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, m_vram))
        return false;
    if (!CreateBuffer(kVramBytes,
                      VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
                      m_staging))
        return false;
    // HOST_CACHED for the readback direction. CreateBuffer falls back to HOST_VISIBLE|COHERENT and
    // says so if no cached type exists, so a machine without one still works -- slowly, and loudly.
    if (!CreateBuffer(kVramBytes,
                      VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_CACHED_BIT,
                      m_readback))
        return false;
    Log("staging: upload buf coherent=%d | readback buf cached (coherent=%d)",
        m_staging.hostCoherent ? 1 : 0, m_readback.hostCoherent ? 1 : 0);

    outCaps.computeShaders = true;
    outCaps.storageBuffers = true;
    outCaps.int64InShader = false;
    outCaps.maxWorkgroupX = m_props.limits.maxComputeWorkGroupCount[0];

    // Errors raised up to here belong to the LOADER and to layers, not to anything this backend
    // does. Counted separately so a foreign failure is reported but does not fail our own test --
    // and so that a real error of ours can never hide inside someone else's noise.
    m_baselineErrors = g_valErrors;
    m_baselineWarnings = g_valWarnings;
    if (m_baselineErrors != 0ull || m_baselineWarnings != 0ull)
        Log("⚠ %llu error(s) and %llu warning(s) were raised during INSTANCE/DEVICE creation, "
            "before any of this backend's work. Those are the loader's or a layer's.",
            m_baselineErrors, m_baselineWarnings);

    m_ready = true;
    Log("Phase 0 device ready (vram=4 MB device-local, staging=4 MB host-visible)");
    return true;
}

void VkGsBackend::Shutdown()
{
    if (!m_ready) return;
    g_vk.vkDeviceWaitIdle(m_device);
    if (m_sprDispatched != 0ull || m_sprRefused != 0ull || m_sprNoWork != 0ull)
        Log("sprites: %llu dispatched, %llu refused, %llu no-work (scissored), %llu aliased. "
            "12.2534: the defensible form is N dispatched / M verified -- this is N.",
            m_sprDispatched, m_sprRefused, m_sprNoWork, m_sprAlias);
    DestroyBuffer(m_triFargs);
    DestroyBuffer(m_triArgs);
    if (m_triPool != VK_NULL_HANDLE) { g_vk.vkDestroyDescriptorPool(m_device, m_triPool, nullptr); m_triPool = VK_NULL_HANDLE; }
    if (m_triPipe != VK_NULL_HANDLE) { g_vk.vkDestroyPipeline(m_device, m_triPipe, nullptr); m_triPipe = VK_NULL_HANDLE; }
    if (m_triLayout != VK_NULL_HANDLE) { g_vk.vkDestroyPipelineLayout(m_device, m_triLayout, nullptr); m_triLayout = VK_NULL_HANDLE; }
    if (m_triSetLayout != VK_NULL_HANDLE) { g_vk.vkDestroyDescriptorSetLayout(m_device, m_triSetLayout, nullptr); m_triSetLayout = VK_NULL_HANDLE; }
    DestroyBuffer(m_scratch);
    DestroyBuffer(m_args);
    if (m_spritePool != VK_NULL_HANDLE) { g_vk.vkDestroyDescriptorPool(m_device, m_spritePool, nullptr); m_spritePool = VK_NULL_HANDLE; }
    if (m_spritePipe != VK_NULL_HANDLE) { g_vk.vkDestroyPipeline(m_device, m_spritePipe, nullptr); m_spritePipe = VK_NULL_HANDLE; }
    if (m_spriteLayout != VK_NULL_HANDLE) { g_vk.vkDestroyPipelineLayout(m_device, m_spriteLayout, nullptr); m_spriteLayout = VK_NULL_HANDLE; }
    if (m_spriteSetLayout != VK_NULL_HANDLE) { g_vk.vkDestroyDescriptorSetLayout(m_device, m_spriteSetLayout, nullptr); m_spriteSetLayout = VK_NULL_HANDLE; }
    DestroyBuffer(m_readback);
    DestroyBuffer(m_staging);
    DestroyBuffer(m_vram);
    if (m_pool != VK_NULL_HANDLE) { g_vk.vkDestroyCommandPool(m_device, m_pool, nullptr); m_pool = VK_NULL_HANDLE; }
    if (m_device != VK_NULL_HANDLE) { g_vk.vkDestroyDevice(m_device, nullptr); m_device = VK_NULL_HANDLE; }
    if (m_messenger != VK_NULL_HANDLE && g_vk.vkDestroyDebugUtilsMessengerEXT != nullptr)
    { g_vk.vkDestroyDebugUtilsMessengerEXT(m_instance, m_messenger, nullptr); m_messenger = VK_NULL_HANDLE; }
    if (m_instance != VK_NULL_HANDLE) { g_vk.vkDestroyInstance(m_instance, nullptr); m_instance = VK_NULL_HANDLE; }
    m_ready = false;
}

// 12.2609: uploads are RECORDED, not submitted. Each one used to be map + one-shot command buffer
// + copy + barrier + submit + vkQueueWaitIdle -- a full synchronous round trip. 12.2608 measured
// two per frame at ~2.1 ms each on small slices, so the cost was the sync, not the bytes: exactly
// the defect 12.2589 removed from the per-sprite path, surviving in a path I had not looked at.
//
// ⚠ Staging uses the SAME offset as the destination, so two uploads in one unsubmitted batch can
// only collide if they target overlapping VRAM -- and then the later copy wins, which is the order
// they were issued in and the answer a memcpy would have given. Anything that READS (ReadBackVram)
// flushes first, so no reader can observe an unsubmitted upload.
void VkGsBackend::UploadVram(const uint8_t *src, uint32_t byteOffset, uint32_t byteCount)
{
    if (!m_ready || src == nullptr || byteCount == 0u) return;
    if (byteOffset + byteCount > kVramBytes) { Log("UploadVram out of range %u+%u", byteOffset, byteCount); return; }

    void *p = nullptr;
    if (g_vk.vkMapMemory(m_device, m_staging.mem, byteOffset, byteCount, 0, &p) != VK_SUCCESS) return;
    std::memcpy(p, src, byteCount);
    g_vk.vkUnmapMemory(m_device, m_staging.mem);

    // Open the shared command buffer if it is not already recording, and append to it.
    VkCommandBuffer cb = m_cb;
    if (!m_recording)
    {
        VkCommandBufferBeginInfo cbbi{};
        cbbi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
        cbbi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        if (g_vk.vkBeginCommandBuffer(cb, &cbbi) != VK_SUCCESS) return;
        m_recording = true;
    }
    VkBufferCopy copy{};
    copy.srcOffset = byteOffset;
    copy.dstOffset = byteOffset;
    copy.size = byteCount;
    g_vk.vkCmdCopyBuffer(cb, m_staging.buf, m_vram.buf, 1, &copy);

    // Make the transfer visible to a subsequent compute dispatch. The GL path learned this the
    // hard way (12.2394: a readback without a barrier is ordered but not coherent).
    VkBufferMemoryBarrier bar{};
    bar.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
    bar.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    bar.dstAccessMask = VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT;
    bar.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    bar.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    bar.buffer = m_vram.buf;
    bar.offset = byteOffset;
    bar.size = byteCount;
    g_vk.vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TRANSFER_BIT,
                              VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 0, nullptr, 1, &bar, 0, nullptr);
    // No submit. FlushPending does that, and every reader calls it first.
}

void VkGsBackend::ReadBackVram(uint8_t *dst, uint32_t byteOffset, uint32_t byteCount)
{
    if (!m_ready || dst == nullptr || byteCount == 0u) return;
    FlushPending();   // a readback that races recorded-but-unsubmitted work reads stale VRAM
    if (byteOffset + byteCount > kVramBytes) { Log("ReadBackVram out of range %u+%u", byteOffset, byteCount); return; }

    VkCommandBuffer cb = BeginOneShot();
    if (cb == VK_NULL_HANDLE) return;

    // Shader writes must be made available before the copy reads them.
    VkBufferMemoryBarrier bar{};
    bar.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
    bar.srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT;
    bar.dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
    bar.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    bar.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    bar.buffer = m_vram.buf;
    bar.offset = byteOffset;
    bar.size = byteCount;
    g_vk.vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                              VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, nullptr, 1, &bar, 0, nullptr);

    VkBufferCopy copy{};
    copy.srcOffset = byteOffset;
    copy.dstOffset = byteOffset;
    copy.size = byteCount;
    g_vk.vkCmdCopyBuffer(cb, m_vram.buf, m_readback.buf, 1, &copy);
    if (!EndOneShotAndWait(cb)) return;

    void *p = nullptr;
    if (g_vk.vkMapMemory(m_device, m_readback.mem, byteOffset, byteCount, 0, &p) != VK_SUCCESS) return;
    // A HOST_CACHED allocation is not necessarily HOST_COHERENT, and reading it without an
    // invalidate can return stale cache lines. Skipped when the type happens to be coherent.
    if (!m_readback.hostCoherent)
    {
        // offset and size MUST be multiples of nonCoherentAtomSize, so the range is widened
        // outward rather than passed raw -- an unaligned range is invalid usage, and the
        // validation layer would be right to reject it.
        const VkDeviceSize atom = m_props.limits.nonCoherentAtomSize ? m_props.limits.nonCoherentAtomSize : 1u;
        const VkDeviceSize lo = (byteOffset / atom) * atom;
        VkDeviceSize hi = ((VkDeviceSize)byteOffset + byteCount + atom - 1u) / atom * atom;
        if (hi > kVramBytes) hi = kVramBytes;
        VkMappedMemoryRange r{};
        r.sType = VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE;
        r.memory = m_readback.mem;
        r.offset = lo;
        r.size = hi - lo;
        g_vk.vkInvalidateMappedMemoryRanges(m_device, 1, &r);
    }
    std::memcpy(dst, p, byteCount);
    g_vk.vkUnmapMemory(m_device, m_readback.mem);
}

// One-time construction of everything the live sprite path needs beyond the pipeline: the args
// buffer, an aliasing snapshot buffer, and TWO descriptor sets that differ only in what binding 2
// points at. Two sets rather than one rewritten per draw, because vkUpdateDescriptorSets while a
// prior dispatch may still reference the set is precisely the hazard validation exists to catch.
bool VkGsBackend::EnsureSpritePath()
{
    if (m_spriteReady) return true;
    if (!m_ready) return false;

    if (m_spritePipe == VK_NULL_HANDLE)
    {
        std::vector<uint32_t> spirv;
        if (!CompileGlsl(GsSpriteKernelSource(true), "sprite kernel", spirv)) return false;
        if (!BuildSpritePipeline(spirv)) return false;
    }

    // One args SLOT per batched sprite. Every dispatch recorded into a command buffer reads its
    // own slot via a dynamic descriptor offset -- without this, N recorded dispatches would all
    // read whatever the LAST sprite wrote, which is a silent wrong-pixels bug rather than a
    // crash. The stride is padded to the device's minStorageBufferOffsetAlignment because a
    // dynamic offset that is not a multiple of it is invalid usage.
    {
        const VkDeviceSize align = m_props.limits.minStorageBufferOffsetAlignment;
        VkDeviceSize stride = 40u * 4u;   // 12.3271: +1 int for CSA
        if (align > 1u) stride = ((stride + align - 1u) / align) * align;
        m_argStride = (uint32_t)stride;
    }
    if (!CreateBuffer(m_argStride * kBatchMax,
                      VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                      VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
                      m_args))
        return false;
    Log("args ring: %u slots x %u B (align %llu)", kBatchMax, m_argStride,
        (unsigned long long)m_props.limits.minStorageBufferOffsetAlignment);
    // 12.2424: the snapshot for texture-overlaps-framebuffer. Allocated up front rather than
    // lazily -- an allocation failure in the middle of a frame is a far worse place to find out.
    if (!CreateBuffer(kVramBytes,
                      VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                      VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, m_scratch))
        return false;

    VkDescriptorPoolSize ps[2]{};
    ps[0].type = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    ps[0].descriptorCount = 4;              // bindings 0 and 2, x2 sets
    ps[1].type = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC;
    ps[1].descriptorCount = 2;              // binding 1, x2 sets
    VkDescriptorPoolCreateInfo dpci{};
    dpci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
    dpci.maxSets = 2;
    dpci.poolSizeCount = 2;
    dpci.pPoolSizes = ps;
    VkResult r = g_vk.vkCreateDescriptorPool(m_device, &dpci, nullptr, &m_spritePool);
    if (r != VK_SUCCESS) return Refuse("vkCreateDescriptorPool(sprite)", r);

    const VkDescriptorSetLayout layouts[2] = { m_spriteSetLayout, m_spriteSetLayout };
    VkDescriptorSetAllocateInfo dsai{};
    dsai.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
    dsai.descriptorPool = m_spritePool;
    dsai.descriptorSetCount = 2;
    dsai.pSetLayouts = layouts;
    VkDescriptorSet sets[2]{};
    r = g_vk.vkAllocateDescriptorSets(m_device, &dsai, sets);
    if (r != VK_SUCCESS) return Refuse("vkAllocateDescriptorSets(sprite)", r);
    m_spriteSet = sets[0];
    m_spriteSetAlias = sets[1];

    // 12.2424: in the common case binding 2 points at the SAME buffer as binding 0, so the
    // non-aliasing path costs nothing extra.
    const VkBuffer texFor[2] = { m_vram.buf, m_scratch.buf };
    VkDescriptorBufferInfo info[6]{};
    VkWriteDescriptorSet w[6]{};
    for (int set = 0; set < 2; ++set)
        for (int bind = 0; bind < 3; ++bind)
        {
            const int i = set * 3 + bind;
            info[i].buffer = (bind == 0) ? m_vram.buf : (bind == 1 ? m_args.buf : texFor[set]);
            info[i].offset = 0;
            // A dynamic descriptor's range is the WINDOW the offset slides, so it must be one
            // slot. VK_WHOLE_SIZE here would let a dispatch read past its own args into the next
            // sprite's -- and read the right values anyway on the first slot, so it would pass
            // every single-sprite test and fail only once batching turned on.
            info[i].range = (bind == 1) ? (VkDeviceSize)m_argStride : VK_WHOLE_SIZE;
            w[i].sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
            w[i].dstSet = sets[set];
            w[i].dstBinding = (uint32_t)bind;
            w[i].descriptorCount = 1;
            w[i].descriptorType = (bind == 1) ? VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC
                                              : VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
            w[i].pBufferInfo = &info[i];
        }
    g_vk.vkUpdateDescriptorSets(m_device, 6, w, 0, nullptr);

    m_spriteReady = true;
    Log("sprite path LIVE (args ring %u x %u B, alias scratch 4 MB copied by read extent, "
        "2 descriptor sets)", kBatchMax, m_argStride);
    return true;
}

void VkGsBackend::SubmitBatch(const GSPrimitiveBatch &batch)
{
    (void)DispatchSprite(batch);
}

// 12.2586: the same work, returning the tri-state the live/replay loop needs. Split out rather
// than duplicated because "handled, nothing to do" and "handled, work issued" are different
// answers and 12.2435 records what conflating them cost: every "N sprites rasterised by the GPU
// kernel" figure in 12.2418-12.2426 was inflated by fully-scissored sprites counted as dispatches.
int VkGsBackend::DispatchSprite(const GSPrimitiveBatch &batch)
{
    if (!EnsureSpritePath())
    {
        // LOUD, not silent -- a batch that vanishes without saying so is the failure mode this
        // backend's whole Phase 0 exists to rule out.
        ++m_droppedBatches;
        if (m_droppedBatches == 1ull)
            Log("SubmitBatch: the sprite path could not be built. Batches are being DROPPED.");
        return kGlSprRefused;
    }

    // Reuse the GL backend's filter verbatim. It is a careful conservative refusal (12.2406), and
    // 12.2535 measured that in this scene exactly ONE of its thirteen reasons ever fires.
    DispatchCensus();
    if (GlSpriteEligibility(batch) != 0)
    {
        ++m_sprRefused;
        ++m_droppedBatches;
        return kGlSprRefused;
    }

    int32_t args[40];   // 12.3271: +CSA
    GsSpriteRect rect{};
    if (!GsPackSpriteArgs(batch, args, rect))
    {
        // Fully scissored: drawing nothing IS the correct result, and it is NOT a dispatch
        // (12.2430 -- counting it as one inflated every GPU-sprite figure in 12.2418-12.2426).
        ++m_sprNoWork;
        return kGlSprNoWork;
    }

    static const bool s_time = std::getenv("PS2X_VKTIME") != nullptr;
    const std::chrono::steady_clock::time_point tA =
        s_time ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};

    // If the ring is full, submit what is recorded before reusing slot 0 -- otherwise this
    // sprite's args would overwrite one that a recorded-but-unsubmitted dispatch still reads.
    if (m_argSlot >= kBatchMax && !FlushPending()) return kGlSprRefused;

    const VkDeviceSize argOff = (VkDeviceSize)m_argSlot * (VkDeviceSize)m_argStride;
    void *p = nullptr;
    if (g_vk.vkMapMemory(m_device, m_args.mem, argOff, sizeof(args), 0, &p) != VK_SUCCESS)
        return kGlSprRefused;
    std::memcpy(p, args, sizeof(args));
    g_vk.vkUnmapMemory(m_device, m_args.mem);

    const std::chrono::steady_clock::time_point tB =
        s_time ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};

    const bool aliases = GlSpriteAliases(batch);
    if (aliases) ++m_sprAlias;

    // Open the command buffer once and keep recording into it. The pool was created with
    // RESET_COMMAND_BUFFER, so re-beginning a submitted buffer is legal.
    VkCommandBuffer cb = m_cb;
    if (!m_recording)
    {
        VkCommandBufferBeginInfo cbbi{};
        cbbi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
        cbbi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        if (g_vk.vkBeginCommandBuffer(cb, &cbbi) != VK_SUCCESS) return kGlSprRefused;
        m_recording = true;
    }

    if (aliases)
    {
        // The sampler must read a snapshot taken BEFORE this primitive, not the buffer the
        // primitive is writing. Whole-4 MB copy, as the GL path does; the alternative is refusing
        // 11.9% of the scene's pixels (12.2535).
        // 12.2590: copy only what this sprite READS. The whole-4 MB copy was ~104 us on 38% of
        // dispatches (12.2587); a 64x64 CT32 texture is 16 KB, i.e. 0.4% of it. The scratch
        // buffer keeps VRAM's addressing, so the copied range lands at the same offsets the
        // sampler will read -- no rebasing, and the untouched remainder of scratch is simply
        // never sampled by this primitive.
        uint32_t rLo = 0u, rHi = kVramBytes;
        if (!GsSpriteReadExtent(batch, rLo, rHi)) { rLo = 0u; rHi = kVramBytes; }
        VkBufferCopy copy{};
        copy.srcOffset = rLo;
        copy.dstOffset = rLo;
        copy.size = (VkDeviceSize)(rHi - rLo);
        g_vk.vkCmdCopyBuffer(cb, m_vram.buf, m_scratch.buf, 1, &copy);
        m_aliasBytes += (unsigned long long)(rHi - rLo);
        VkBufferMemoryBarrier bar{};
        bar.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
        bar.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        bar.dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
        bar.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        bar.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        bar.buffer = m_scratch.buf;
        bar.offset = rLo;
        bar.size = (VkDeviceSize)(rHi - rLo);
        g_vk.vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TRANSFER_BIT,
                                  VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0, 0, nullptr, 1, &bar,
                                  0, nullptr);
    }

    g_vk.vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_COMPUTE, m_spritePipe);
    const uint32_t dynOff = (uint32_t)argOff;
    g_vk.vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_COMPUTE, m_spriteLayout, 0, 1,
                                 aliases ? &m_spriteSetAlias : &m_spriteSet, 1, &dynOff);

    // The rect is INCLUSIVE -- 12.2540 lost a frame to dropping the +1 on both axes.
    const uint32_t gx = (uint32_t)((rect.x1 - rect.x0 + 1) + 7) / 8u;
    const uint32_t gy = (uint32_t)((rect.y1 - rect.y0 + 1) + 7) / 8u;
    g_vk.vkCmdDispatch(cb, gx, gy, 1);

    // The GS is strictly in-order per pixel, and blend and Z-write are read-modify-write against
    // VRAM, so the next primitive must see this one. One barrier per sprite is maximally
    // pessimistic and is exactly what M2.1 exists to price: 12.2558 puts the per-dispatch
    // constant at 20.5 us, which at ~1,100 primitives/frame is 22 ms -- more than the entire
    // frame budget. Correct first; batching is the next question, not this one.
    VkBufferMemoryBarrier after{};
    after.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
    after.srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT;
    after.dstAccessMask = VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT |
                          VK_ACCESS_TRANSFER_READ_BIT;
    after.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    after.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    after.buffer = m_vram.buf;
    after.offset = 0;
    after.size = VK_WHOLE_SIZE;
    g_vk.vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                              VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT,
                              0, 0, nullptr, 1, &after, 0, nullptr);

    // NO submit here. The barrier above already orders this dispatch against the next one on the
    // DEVICE, which is what the GS's per-pixel ordering requires; a host round trip was never
    // needed for correctness and 12.2588 measured what it cost.
    ++m_argSlot;
    ++m_pending;
    ++m_sprDispatched;
    // 12.2595: feed the SHARED frame counters. These are named g_glFramePx/g_glFrameDisp and are
    // declared in gs_gpu_backend.h, but only the GL dispatch was writing them -- so under
    // PS2X_VKGS the hybrid backend s [glframe] report (gs_hybrid_backend.cpp:902, gated on
    // s_px != 0) never fired at all. Silent inertness, the same shape as the GL-only shader probe
    // 12.2586 caught, differing only in that this one produced NO output rather than a wrong one.
    g_glFramePx.fetch_add((unsigned long long)(rect.x1 - rect.x0 + 1)
                        * (unsigned long long)(rect.y1 - rect.y0 + 1), std::memory_order_relaxed);
    g_glFrameDisp.fetch_add(1ull, std::memory_order_relaxed);

    if (s_time)
    {
        const std::chrono::steady_clock::time_point tC = std::chrono::steady_clock::now();
        const unsigned long long ns =
            (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(tC - tB).count();
        m_nsArgs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(tB - tA).count();
        // Dispatch RECT area, matching how the CPU's own g_pixCount counts (12.2536) so the two
        // ns/px are comparable. It over-counts scissored-away and alpha-rejected fragments on both
        // sides, which is the point: it is the same over-count.
        const unsigned long long px =
            (unsigned long long)(rect.x1 - rect.x0 + 1) * (unsigned long long)(rect.y1 - rect.y0 + 1);
        if (aliases) { m_nsAliased += ns; ++m_nAliased; m_pxAliased += px; }
        else         { m_nsPlain   += ns; ++m_nPlain;   m_pxPlain   += px; }
        m_wNs += ns; m_wPx += px; ++m_wN;
        ++m_timed;
        // Report on a cadence rather than at teardown: PS2X_EXITAFTER calls std::exit, so a
        // destructor-time summary never prints (the trap 12.2586 hit with the sprite counters).
        if ((m_timed % 2000ull) == 0ull)
        {
            // WINDOW = the last 2000 dispatches only. The cumulative means below are what grew in
            // 12.2587, and a cumulative mean cannot show whether the MARGINAL cost is rising.
            const double wUs = m_wN ? (double)m_wNs / (double)m_wN / 1000.0 : 0.0;
            const double wPxPer = m_wN ? (double)m_wPx / (double)m_wN : 0.0;
            const double wNsPx = m_wPx ? (double)m_wNs / (double)m_wPx : 0.0;
            Log("timing: %llu | PLAIN %.1f us x%llu (%.0f ns/px) | ALIASED %.1f us x%llu (%.0f ns/px)"
                " | args %.2f us",
                m_timed,
                m_nPlain   ? (double)m_nsPlain   / (double)m_nPlain   / 1000.0 : 0.0, m_nPlain,
                m_pxPlain  ? (double)m_nsPlain   / (double)m_pxPlain          : 0.0,
                m_nAliased ? (double)m_nsAliased / (double)m_nAliased / 1000.0 : 0.0, m_nAliased,
                m_pxAliased? (double)m_nsAliased / (double)m_pxAliased         : 0.0,
                (double)m_nsArgs / (double)m_timed / 1000.0);
            {
                // TOTAL per sprite = what recording cost + the submit/wait it was batched into.
                const double recUs = (double)(m_nsPlain + m_nsAliased) / (double)m_timed / 1000.0;
                const double flushUs = m_flushSprites
                    ? (double)m_nsFlush / (double)m_flushSprites / 1000.0 : 0.0;
                Log("  batching: %llu submits for %llu sprites (%.1f per submit) | record %.2f us"
                    " + flush %.2f us = %.2f us/sprite TOTAL",
                    m_flushes, m_flushSprites,
                    m_flushes ? (double)m_flushSprites / (double)m_flushes : 0.0,
                    recUs, flushUs, recUs + flushUs);
                Log("  alias snapshot: %llu copies, %.1f KB mean (was 4096 KB each)",
                    m_nAliased,
                    m_nAliased ? (double)m_aliasBytes / (double)m_nAliased / 1024.0 : 0.0);
            }
            Log("  WINDOW(last %llu): %.2f us/dispatch | %.0f px/dispatch | %.2f ns/px"
                "   <- if us/dispatch grows while ns/px holds, the WORKLOAD grew, not the cost",
                m_wN, wUs, wPxPer, wNsPx);
            m_wNs = 0ull; m_wPx = 0ull; m_wN = 0ull;
        }
    }
    return kGlSprDispatched;
}

void VkGsBackend::Present(uint32_t displayFbp, uint32_t displayFbw, uint32_t width,
                          uint32_t height, bool fieldDouble)
{
    (void)displayFbp; (void)displayFbw; (void)width; (void)height; (void)fieldDouble;
    ++m_presentCalls;
    if (m_presentCalls == 1ull)
        Log("Present is not implemented yet (Phase 6). Nothing is being displayed from this backend.");
}

// ------------------------------------------------------------------------------------------
//  IS THE VALIDATION CHANNEL AUDIBLE?
//
//  Provokes a KNOWN, harmless error -- a zero-size buffer, which VUID-VkBufferCreateInfo-size-00912
//  makes illegal -- and checks the messenger actually delivered it. Nothing is dispatched and no
//  GPU work occurs, so the provocation cannot perturb anything measured later.
//
//  Why this exists: "ran under validation and saw nothing" is only evidence if a mistake WOULD
//  have been seen. Eight capped probes in this project each produced a confident wrong answer
//  before anything counted what they dropped; a validation layer with no messenger is the same
//  error wearing a Khronos badge.
// ------------------------------------------------------------------------------------------
bool VkGsBackend::ValidationChannelSpeaks()
{
    if (m_messenger == VK_NULL_HANDLE)
    {
        Log("validation channel: NOT ARMED (no messenger). A quiet run proves nothing.");
        return false;
    }
    const unsigned long long before = g_valErrors;

    VkBufferCreateInfo bad{};
    bad.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
    bad.size = 0;                                        // illegal on purpose
    bad.usage = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;
    bad.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    VkBuffer b = VK_NULL_HANDLE;
    Log("validation channel: provoking one deliberate error (zero-size buffer) --");
    const VkResult r = g_vk.vkCreateBuffer(m_device, &bad, nullptr, &b);
    if (r == VK_SUCCESS && b != VK_NULL_HANDLE) g_vk.vkDestroyBuffer(m_device, b, nullptr);

    const bool heard = (g_valErrors > before);
    if (heard)
        Log("validation channel: AUDIBLE -- the deliberate error was delivered here (%llu total). "
            "Silence in the runs below is therefore meaningful.", g_valErrors - before);
    else
        Log("validation channel: SILENT despite a known-illegal call. The layer is loaded but its "
            "output is NOT reaching this process. Treat every 'clean' validated run as unproven.");

    g_valErrors = before;   // do not carry the deliberate error into the run's own tally
    return heard;
}

// ------------------------------------------------------------------------------------------
//  PHASE 0a -- device and memory round trip, NO SHADER.
//  Writes a pattern every byte of which differs from its neighbours, so a copy that lands at the
//  wrong offset is visible rather than plausible. (12.2453: a Knuth-hash pattern is the right
//  choice for an ADDRESSING test and the wrong one for everything else -- this is an addressing
//  test.)
// ------------------------------------------------------------------------------------------

bool VkGsBackend::Phase0aMemoryRoundTrip()
{
    if (!m_ready) { Log("Phase 0a: backend not initialised"); return false; }

    std::vector<uint8_t> src(kVramBytes), got(kVramBytes, 0u);
    uint32_t h = 0x9E3779B9u;
    for (uint32_t i = 0; i < kVramBytes; ++i) { h = h * 1664525u + 1013904223u; src[i] = (uint8_t)(h >> 24); }

    UploadVram(src.data(), 0, kVramBytes);
    ReadBackVram(got.data(), 0, kVramBytes);

    uint32_t bad = 0, firstBad = 0xFFFFFFFFu;
    for (uint32_t i = 0; i < kVramBytes; ++i)
        if (src[i] != got[i]) { if (bad == 0) firstBad = i; ++bad; }

    if (bad != 0)
    {
        Log("Phase 0a FAIL: %u of %u bytes differ, first at %u (wrote 0x%02X, read 0x%02X)",
            bad, kVramBytes, firstBad, src[firstBad], got[firstBad]);
        return false;
    }

    // A round trip of the WHOLE buffer can pass while a sub-range copy uses the wrong offset,
    // because both sides shift together. Check a non-page-aligned partial range separately.
    const uint32_t off = 1237u, len = 65539u;
    std::vector<uint8_t> patch(len), back(len, 0u);
    for (uint32_t i = 0; i < len; ++i) patch[i] = (uint8_t)(0xA5u ^ (i & 0xFFu));
    UploadVram(patch.data(), off, len);
    ReadBackVram(back.data(), off, len);
    for (uint32_t i = 0; i < len; ++i)
        if (patch[i] != back[i])
        {
            Log("Phase 0a FAIL: partial range off=%u len=%u differs at %u", off, len, i);
            return false;
        }
    // ...and that it did not disturb the byte immediately before it.
    uint8_t guard = 0u;
    ReadBackVram(&guard, off - 1u, 1u);
    if (guard != src[off - 1u])
    {
        Log("Phase 0a FAIL: the partial upload overwrote byte %u (expected 0x%02X, got 0x%02X)",
            off - 1u, src[off - 1u], guard);
        return false;
    }

    Log("Phase 0a PASS: 4 MB round trip byte-exact, plus a non-aligned 65539-byte sub-range "
        "with its lower guard byte intact");
    return true;
}

// ------------------------------------------------------------------------------------------
//  PHASE 0b -- a trivial compute dispatch writes through binding 0.
//  This is the step GPU_BACKEND_PLAN.md calls non-negotiable, and the reason is worth repeating:
//  under GL 3.3 the whole compute path linked cleanly and did nothing, with no diagnostic. The
//  Vulkan equivalent of that failure is a pipeline that creates fine and a dispatch that touches
//  nothing, so the test asserts on CONTENT, not on VkResult.
// ------------------------------------------------------------------------------------------
bool VkGsBackend::Phase0bComputeDispatch()
{
    if (!m_ready) { Log("Phase 0b: backend not initialised"); return false; }

    std::vector<uint32_t> spirv;
    if (!LoadSpirv("phase0_fill.comp.spv", spirv)) return false;

    VkShaderModule mod = VK_NULL_HANDLE;
    VkShaderModuleCreateInfo smci{};
    smci.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
    smci.codeSize = spirv.size() * 4u;
    smci.pCode = spirv.data();
    VkResult r = g_vk.vkCreateShaderModule(m_device, &smci, nullptr, &mod);
    if (r != VK_SUCCESS) return Refuse("vkCreateShaderModule", r);

    VkDescriptorSetLayoutBinding b0{};
    b0.binding = 0;
    b0.descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    b0.descriptorCount = 1;
    b0.stageFlags = VK_SHADER_STAGE_COMPUTE_BIT;

    VkDescriptorSetLayout dsl = VK_NULL_HANDLE;
    VkDescriptorSetLayoutCreateInfo dlci{};
    dlci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
    dlci.bindingCount = 1;
    dlci.pBindings = &b0;
    r = g_vk.vkCreateDescriptorSetLayout(m_device, &dlci, nullptr, &dsl);
    if (r != VK_SUCCESS) return Refuse("vkCreateDescriptorSetLayout", r);

    VkDescriptorPoolSize ps{};
    ps.type = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    ps.descriptorCount = 1;
    VkDescriptorPool dp = VK_NULL_HANDLE;
    VkDescriptorPoolCreateInfo dpci{};
    dpci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
    dpci.maxSets = 1;
    dpci.poolSizeCount = 1;
    dpci.pPoolSizes = &ps;
    r = g_vk.vkCreateDescriptorPool(m_device, &dpci, nullptr, &dp);
    if (r != VK_SUCCESS) return Refuse("vkCreateDescriptorPool", r);

    VkDescriptorSet ds = VK_NULL_HANDLE;
    VkDescriptorSetAllocateInfo dsai{};
    dsai.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
    dsai.descriptorPool = dp;
    dsai.descriptorSetCount = 1;
    dsai.pSetLayouts = &dsl;
    r = g_vk.vkAllocateDescriptorSets(m_device, &dsai, &ds);
    if (r != VK_SUCCESS) return Refuse("vkAllocateDescriptorSets", r);

    VkDescriptorBufferInfo dbi{};
    dbi.buffer = m_vram.buf;
    dbi.offset = 0;
    dbi.range = VK_WHOLE_SIZE;
    VkWriteDescriptorSet w{};
    w.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
    w.dstSet = ds;
    w.dstBinding = 0;
    w.descriptorCount = 1;
    w.descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    w.pBufferInfo = &dbi;
    g_vk.vkUpdateDescriptorSets(m_device, 1, &w, 0, nullptr);

    VkPipelineLayout pl = VK_NULL_HANDLE;
    VkPipelineLayoutCreateInfo plci{};
    plci.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
    plci.setLayoutCount = 1;
    plci.pSetLayouts = &dsl;
    r = g_vk.vkCreatePipelineLayout(m_device, &plci, nullptr, &pl);
    if (r != VK_SUCCESS) return Refuse("vkCreatePipelineLayout", r);

    VkComputePipelineCreateInfo cpci{};
    cpci.sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO;
    cpci.stage.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    cpci.stage.stage = VK_SHADER_STAGE_COMPUTE_BIT;
    cpci.stage.module = mod;
    cpci.stage.pName = "main";
    cpci.layout = pl;
    VkPipeline pipe = VK_NULL_HANDLE;
    r = g_vk.vkCreateComputePipelines(m_device, VK_NULL_HANDLE, 1, &cpci, nullptr, &pipe);
    if (r != VK_SUCCESS) return Refuse("vkCreateComputePipelines", r);

    // Poison VRAM first, so "the dispatch did nothing" cannot be mistaken for a pass.
    std::vector<uint8_t> poison(kVramBytes, 0xCD);
    UploadVram(poison.data(), 0, kVramBytes);

    const uint32_t words = kVramBytes / 4u;
    const uint32_t groups = (words + 255u) / 256u;

    VkCommandBuffer cb = BeginOneShot();
    if (cb == VK_NULL_HANDLE) return false;
    g_vk.vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_COMPUTE, pipe);
    g_vk.vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_COMPUTE, pl, 0, 1, &ds, 0, nullptr);
    g_vk.vkCmdDispatch(cb, groups, 1, 1);
    const bool ran = EndOneShotAndWait(cb);

    bool ok = false;
    if (ran)
    {
        std::vector<uint8_t> got(kVramBytes, 0u);
        ReadBackVram(got.data(), 0, kVramBytes);
        const uint32_t *gw = (const uint32_t *)got.data();
        uint32_t bad = 0, firstBad = 0xFFFFFFFFu;
        for (uint32_t i = 0; i < words; ++i)
            if (gw[i] != (i ^ 0x5A5A5A5Au)) { if (bad == 0) firstBad = i; ++bad; }
        if (bad == 0)
        {
            Log("Phase 0b PASS: a compute dispatch wrote all %u words through binding 0 "
                "(%u workgroups of 256)", words, groups);
            ok = true;
        }
        else
        {
            Log("Phase 0b FAIL: %u of %u words wrong, first at %u (expected 0x%08X, got 0x%08X)%s",
                bad, words, firstBad, firstBad ^ 0x5A5A5A5Au, gw[firstBad],
                gw[firstBad] == 0xCDCDCDCDu ? "  -- still the poison value: the dispatch did NOTHING"
                                            : "");
        }
    }

    g_vk.vkDestroyPipeline(m_device, pipe, nullptr);
    g_vk.vkDestroyPipelineLayout(m_device, pl, nullptr);
    g_vk.vkDestroyDescriptorPool(m_device, dp, nullptr);
    g_vk.vkDestroyDescriptorSetLayout(m_device, dsl, nullptr);
    g_vk.vkDestroyShaderModule(m_device, mod, nullptr);
    return ok;
}

// Three storage buffers, matching the kernel's declarations exactly: 0 Vram, 1 Args, 2 Tex.
// 12.2424: when the texture does not alias the framebuffer, binding 2 points at the SAME buffer
// as binding 0, so the common case allocates nothing extra.
bool VkGsBackend::BuildSpritePipeline(const std::vector<uint32_t> &spirv)
{
    VkShaderModule mod = VK_NULL_HANDLE;
    VkShaderModuleCreateInfo smci{};
    smci.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
    smci.codeSize = spirv.size() * 4u;
    smci.pCode = spirv.data();
    VkResult r = g_vk.vkCreateShaderModule(m_device, &smci, nullptr, &mod);
    if (r != VK_SUCCESS) return Refuse("vkCreateShaderModule(sprite)", r);

    VkDescriptorSetLayoutBinding bind[3]{};
    for (uint32_t i = 0; i < 3u; ++i)
    {
        bind[i].binding = i;
        bind[i].descriptorType = (i == 1u) ? VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC
                                           : VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
        bind[i].descriptorCount = 1;
        bind[i].stageFlags = VK_SHADER_STAGE_COMPUTE_BIT;
    }
    VkDescriptorSetLayoutCreateInfo dlci{};
    dlci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
    dlci.bindingCount = 3;
    dlci.pBindings = bind;
    r = g_vk.vkCreateDescriptorSetLayout(m_device, &dlci, nullptr, &m_spriteSetLayout);
    if (r != VK_SUCCESS) { g_vk.vkDestroyShaderModule(m_device, mod, nullptr); return Refuse("vkCreateDescriptorSetLayout(sprite)", r); }

    VkPipelineLayoutCreateInfo plci{};
    plci.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
    plci.setLayoutCount = 1;
    plci.pSetLayouts = &m_spriteSetLayout;
    r = g_vk.vkCreatePipelineLayout(m_device, &plci, nullptr, &m_spriteLayout);
    if (r != VK_SUCCESS) { g_vk.vkDestroyShaderModule(m_device, mod, nullptr); return Refuse("vkCreatePipelineLayout(sprite)", r); }

    VkComputePipelineCreateInfo cpci{};
    cpci.sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO;
    cpci.stage.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    cpci.stage.stage = VK_SHADER_STAGE_COMPUTE_BIT;
    cpci.stage.module = mod;
    cpci.stage.pName = "main";
    cpci.layout = m_spriteLayout;
    r = g_vk.vkCreateComputePipelines(m_device, VK_NULL_HANDLE, 1, &cpci, nullptr, &m_spritePipe);
    g_vk.vkDestroyShaderModule(m_device, mod, nullptr);   // the pipeline owns it now
    if (r != VK_SUCCESS) return Refuse("vkCreateComputePipelines(sprite)", r);

    Log("sprite pipeline CREATED (3 storage bindings: 0 Vram, 1 Args, 2 Tex)");
    return true;
}

VkGsBackend g_backend;

} // namespace

// ------------------------------------------------------------------------------------------
//  PHASE 1 -- does the REAL GS sprite kernel compile as Vulkan GLSL, and build a pipeline?
//
//  This is the first question with a GS answer rather than a plumbing answer. The kernel is
//  ~5,000 characters of #version 430 written against GL: the swizzle tables for CT32/Z24/Z16/
//  PSMT8/PSMT4, the bilinear sampler, the ROP tail, 39 packed draw parameters. GsSpriteKernelSource
//  emits it in the Vulkan dialect from the SAME builder the GL backend and all 49 sprite arms use.
//
//  ⚠ Compiling is NOT correctness. It says the text is valid Vulkan GLSL and that a pipeline can
//  be created from it -- nothing about whether it computes the GS's answer. That is what the
//  ported arms are for, and they come next.
// ------------------------------------------------------------------------------------------
bool VkGsCompileSpriteKernel()
{
    GpuGsCaps caps{};
    if (!g_backend.Initialise(nullptr, caps)) return false;

    const std::string glsl = GsSpriteKernelSource(true);
    std::fprintf(stderr, "[vkgs] sprite kernel: %zu chars of Vulkan GLSL from the shared builder%c",
                 glsl.size(), 10);

    std::vector<uint32_t> spirv;
    if (!CompileGlsl(glsl, "sprite kernel", spirv)) return false;
    std::fprintf(stderr, "[vkgs] sprite kernel: compiled to %zu SPIR-V words (%zu bytes)%c",
                 spirv.size(), spirv.size() * 4u, 10);

    // A module that creates but a pipeline that will not is a real and separate failure -- the
    // descriptor layout has to agree with what the shader declares.
    return g_backend.BuildSpritePipeline(spirv);
}

// 12.2598: the same question for the TRIANGLE kernel, which 12.2597 made the highest-value item in
// the port -- CPU tri-strip rasterisation is 15.65 of a 15.93 ms frame while the whole Vulkan
// sprite path costs 0.28 ms.
//
// ⚠ Compiling is not capability. This kernel has no ROP tail and no indexed formats (12.2592), so
// even a clean compile leaves it unable to draw the game's blended tri-strips. What this
// establishes is only that the text is valid Vulkan GLSL and its bindings are coherent -- the same
// narrow claim Phase 1 made for sprites, and worth making first for the same reason.
bool VkGsCompileTriangleKernel()
{
    GpuGsCaps caps{};
    if (!g_backend.Initialise(nullptr, caps)) return false;

    const std::string glsl = GsTriangleKernelSource(true);
    std::fprintf(stderr, "[vkgs] triangle kernel: %zu chars of Vulkan GLSL%c", glsl.size(), 10);

    std::vector<uint32_t> spirv;
    if (!CompileGlsl(glsl, "triangle kernel", spirv)) return false;
    std::fprintf(stderr, "[vkgs] triangle kernel: compiled to %zu SPIR-V words (%zu bytes)%c",
                 spirv.size(), spirv.size() * 4u, 10);
    std::fprintf(stderr, "[vkgs] ⚠ no ROP tail and no indexed formats (12.2592) -- this kernel "
                         "cannot yet draw the game's blended tri-strips%c", 10);
    return true;
}

// ============================================================================================
//  PHASE 2 -- THE VULKAN SPRITE PATH AGAINST THE CPU REFERENCE, HEADLESS.
//
//  This is the first test here with a GS answer rather than a plumbing answer. It runs the LIVE
//  SubmitBatch -- not a bespoke dispatch written for the test -- so what passes is the code the
//  game will use.
//
//  ⚠ THE CPU IS A CHANGE DETECTOR, NOT AN ORACLE (12.2179/12.2184). Its known divergences are
//  COLCLAMP, SCANMSK, fog +/-1 and CLUT invalidation. The arms below are chosen to stay off that
//  list -- no fog, no COLCLAMP dependence, no CLUT -- so a disagreement here is a real defect
//  rather than a listed one. Outside that list the CPU path IS usable as truth, and 12.2184
//  records that refusing it wholesale is its own expensive error.
//
//  ⚠ AND THE Z BUFFER MUST NOT ALIAS THE FRAMEBUFFER (12.2403). zbp=160 pages sits clear of a
//  640x448 CT32 target. With them overlapping, the CPU (pixel-ordered, so pixel N's depth read
//  can observe pixel N-1's colour write) and a compute dispatch (no ordering between invocations)
//  are DIFFERENT ALGORITHMS, not two implementations of one -- so such a batch would be an unfair
//  arm, not a failing one.
// ============================================================================================
namespace
{

struct VkSprArm
{
    const char *nm;
    float x0, y0, x1, y1;
    int sx0, sy0, sx1, sy1;      // scissor
    uint32_t fbw, fpsm;
    // 12.2585: declared rather than special-cased by name. A fully-scissored sprite writing
    // nothing IS its result; every arm that has not declared this is still failed as VACUOUS if
    // its reference writes nothing.
    uint32_t expectEmpty;
};

// Address-dependent seed: every byte differs from its neighbours, so a write that lands at the
// wrong address is visible rather than plausible (the reason 12.2453 keeps the pattern population
// alongside the real-VRAM one -- this is an ADDRESSING test).
void VkSeedVram(std::vector<uint8_t> &seed)
{
    seed.resize(kVramBytes);
    // 12.2593: PS2X_VRAMSEED substitutes REAL GS VRAM lifted from a PCSX2 savestate. 12.2453
    // established why this is a SECOND population and not a replacement: a hashed pattern is the
    // right choice for an ADDRESSING test -- every byte differs from its neighbours, so a write at
    // the wrong address is visible -- and the wrong choice for everything else, because real texels
    // have runs of equal bytes, real palettes have structure, and real framebuffers carry alpha of
    // 0x80 or 0x00 far more often than uniformly random. A shader can be wrong in a way that only
    // shows on data with structure.
    //
    // LOUD on failure, deliberately: a seed file that cannot be read REFUSES rather than silently
    // falling back to the pattern, which is the stale-artefact error 12.2451 records.
    if (const char *path = std::getenv("PS2X_VRAMSEED"))
    {
        if (std::FILE *f = std::fopen(path, "rb"))
        {
            const size_t got = std::fread(seed.data(), 1, kVramBytes, f);
            std::fclose(f);
            if (got == kVramBytes)
            {
                uint64_t nz = 0;
                for (uint32_t i = 0; i < kVramBytes; ++i) if (seed[i] != 0u) ++nz;
                Log("seed: REAL VRAM from %s -- %.1f%% non-zero", path,
                    100.0 * (double)nz / (double)kVramBytes);
                return;
            }
            Log("REFUSING: %s is %llu bytes, need %u", path,
                (unsigned long long)got, kVramBytes);
            std::exit(1);
        }
        Log("REFUSING: cannot open PS2X_VRAMSEED=%s", path);
        std::exit(1);
    }
    uint32_t h = 0x9E3779B9u;
    for (uint32_t i = 0; i < kVramBytes; ++i) { h = h * 1664525u + 1013904223u; seed[i] = (uint8_t)(h >> 24); }
}

struct VkTexArm
{
    const char *nm;
    float x0, y0, x1, y1;
    int u0, v0, u1, v1;
    uint32_t tw, th, wms, wmt, lin, tcc;
    uint32_t psm;                 // 0 CT32, 19 PSMT8, 20 PSMT4, 27 PSMT8H
    // 12.2582: the ROP tail. Appended at the END so every arm row above zero-fills these and
    // keeps its existing meaning -- aggregate initialisation with fewer initialisers value-
    // initialises the rest, so no previously-passing arm changes behaviour.
    uint32_t ate, atst, aref, afail;      // TEST bits 0, 1-3, 4-11, 12-13
    uint32_t date, datm;                  // TEST bits 14, 15
    uint32_t zte, ztst, zwrite; uint32_t zval;  // TEST b16, b17-18; zwrite=1 enables the depth write.
    // ⚠ INVERTED relative to the hardware ZMSK on purpose: every arm row above this addition
    // leaves it 0, and 0 must keep meaning >>no depth write<<, which is what those arms were
    // written and verified against. A field whose zero value silently changes older rows is a
    // regression disguised as an extension.
    uint32_t abe, bA, bB, bC, bD, bFix;   // PRIM.ABE; ALPHA bits 0-1,2-3,4-5,6-7,32-39
    uint32_t fba, fbmsk;
    // 12.2583, appended last so every row above zero-fills them:
    //   tbp0Override  0 = use kVkTexTbp0 (clear of the framebuffer)
    //   wantAlias     1 = this arm is SUPPOSED to alias the framebuffer and exercise the snapshot
    //                     path; the harness then requires GlSpriteAliases to fire instead of
    //                     treating it as a wrong test.
    uint32_t tbp0Override, wantAlias;
    // 12.2585: prepZ=1 means this arm's fixture is PREPARED by a prior CPU draw that writes the
    // depth buffer at this same zval, so the fragment depth and the stored depth are EQUAL over
    // the covered pixels. That is the only configuration in which ZTST GEQUAL and GREATER differ,
    // and a hashed depth seed produces it with probability ~2^-24 per pixel (12.2582).
    uint32_t prepZ;
    // 12.2585: expectEmpty=1 says >>writing nothing IS this arm's result<<. ZTST GREATER against a
    // depth buffer holding exactly the fragment's own z must reject every pixel; that is the
    // discriminating outcome, not a vacuous one. Declared per arm rather than special-cased by
    // name, so the vacuity check stays honest for every arm that has NOT declared it.
    uint32_t expectEmpty;
};

// ⚠ VRAM LAYOUT, and every number in it is a constraint rather than a preference:
//   framebuffer  fbp=0,   640x448 CT32 = 1,146,880 B = 4,480 blocks   -> blocks    0..4479
//   depth        zbp=160 pages = 5,120 blocks, Z16 = 573,440 B        -> blocks 5120..7359
//   texture      tbp0 = 8,192 blocks                                  -> clear of both
// The texture must not overlap the framebuffer or GlSpriteAliases turns this into a test of the
// snapshot path instead of the sampler (12.2424), and it must not overlap Z for the reason
// 12.2403 gives: with the buffers aliased the CPU and a compute dispatch are different
// algorithms, so such an arm would be unfair rather than failing.
// 12.2593: overridable, because with a REAL VRAM seed the address decides whether the arms mean
// anything. In the first savestate tried, block 8192 held 2 distinct bytes per 4 KB -- effectively
// a flat colour -- so every textured arm sampled the same value and 53 pairs collapsed into
// identical references. Real texture content in that dump sits at 0x300000 (block 12288) and
// 0x380000 (block 14336).
uint32_t VkTexTbp0()
{
    static const uint32_t s_base = []() -> uint32_t {
        if (const char *e = std::getenv("PS2X_VKTEXBASE"))
        {
            const long v = std::strtol(e, nullptr, 0);
            if (v > 0) return (uint32_t)v;
        }
        return 8192u;
    }();
    return s_base;
}

GSPrimitiveBatch VkMakeTexBatch(const VkTexArm &arm)
{
    GSPrimitiveBatch batch{};
    batch.vertexCount = 2;
    batch.state.prim.type = GS_PRIM_SPRITE;
    batch.state.prim.tme = true;
    batch.state.prim.fst = true;        // eligibility refuses !fst
    // 12.2582: gs_types.h defaults colclamp to 0, but S12.2062 measured 0 of 1.3 BILLION blended
    // fragments in MASK mode -- GS::reset() sets m_colclamp=1 (gs_frontend.cpp:188) and stamps
    // every batch from it. A synthetic batch that leaves the struct default is asking for a state
    // the game never reaches, and eligibility correctly REFUSED both blend arms because of it.
    batch.state.colclamp = 1u;
    batch.state.prim.fge = false;       // fog is on the CPU's known-divergence list
    batch.state.context.frame.fbp = 0u;
    batch.state.context.frame.fbw = 10u;
    batch.state.context.frame.psm = 0u;
    batch.state.context.scissor.x0 = 0u;   batch.state.context.scissor.y0 = 0u;
    batch.state.context.scissor.x1 = 639u; batch.state.context.scissor.y1 = 447u;
    batch.state.context.zbuf.zbp = 160u;
    batch.state.context.zbuf.psm = 49u;
    // TEST is a packed bitfield and every census in this file keys on the packed value, so it is
    // built here in the same layout GsPackSpriteArgs reads back (12.2402): ATE b0, ATST b1-3,
    // AREF b4-11, AFAIL b12-13, DATE b14, DATM b15, ZTE b16, ZTST b17-18.
    batch.state.context.test =
          (uint64_t)(arm.ate & 1u)
        | ((uint64_t)(arm.atst & 7u) << 1)
        | ((uint64_t)(arm.aref & 0xFFu) << 4)
        | ((uint64_t)(arm.afail & 3u) << 12)
        | ((uint64_t)(arm.date & 1u) << 14)
        | ((uint64_t)(arm.datm & 1u) << 15)
        | ((uint64_t)(arm.zte & 1u) << 16)
        | ((uint64_t)(arm.ztst & 3u) << 17);
    // ALPHA: A b0-1, B b2-3, C b4-5, D b6-7, FIX b32-39. MODULATE identity is 128, and so is the
    // blend's -- FIX is a 0..255 fraction over 128, not over 255.
    batch.state.context.alpha =
          (uint64_t)(arm.bA & 3u)
        | ((uint64_t)(arm.bB & 3u) << 2)
        | ((uint64_t)(arm.bC & 3u) << 4)
        | ((uint64_t)(arm.bD & 3u) << 6)
        | ((uint64_t)(arm.bFix & 0xFFu) << 32);
    batch.state.prim.abe = (arm.abe != 0u);
    batch.state.context.fba = (uint64_t)(arm.fba & 1u);
    batch.state.context.frame.fbmsk = arm.fbmsk;
    batch.state.context.zbuf.zmask = (arm.zwrite == 0u);
    batch.vertices[1].z = (double)arm.zval;

    batch.state.context.tex0.tbp0 = arm.tbp0Override ? arm.tbp0Override : VkTexTbp0();
    // tbw=1 for the aliasing arm: its page arithmetic (12.2584) depends on the texture
    // advancing ONE page per 32 rows, which tbw=16 would not do.
    batch.state.context.tex0.tbw = arm.wantAlias ? 1u : 16u;
    batch.state.context.tex0.psm = (uint8_t)arm.psm;
    batch.state.context.tex0.tfx = 0u;      // MODULATE; eligibility refuses anything else
    batch.state.context.tex0.tcc = (uint8_t)arm.tcc;
    // The census behind 12.2406 reports CPSM=CT32, CSM1 and CSA=0 for 100% of live lookups, and
    // eligibility refuses any other combination, so an arm that set them differently would only
    // be testing the refusal.
    batch.state.context.tex0.cpsm = 0u;
    batch.state.context.tex0.csm = 0u;
    batch.state.context.tex0.csa = 0u;
    batch.state.context.tex0.cbp = 0u;
    batch.state.textureWidth = (uint16_t)arm.tw;
    batch.state.textureHeight = (uint16_t)arm.th;
    batch.state.linearFilter = (arm.lin != 0u);
    batch.state.context.clamp = (uint64_t)(arm.wms & 3u) | ((uint64_t)(arm.wmt & 3u) << 2);

    batch.vertices[0].x = arm.x0;  batch.vertices[0].y = arm.y0;
    batch.vertices[1].x = arm.x1;  batch.vertices[1].y = arm.y1;
    // 12.2399: the sprite path takes UV as v.u >> 4, so these are 12.4 fixed point.
    batch.vertices[0].u = (uint16_t)(arm.u0 << 4);
    batch.vertices[0].v = (uint16_t)(arm.v0 << 4);
    batch.vertices[1].u = (uint16_t)(arm.u1 << 4);
    batch.vertices[1].v = (uint16_t)(arm.v1 << 4);
    // Flat shaded from vertex 1 (12.2397); vertex 0 differs so reading the wrong corner fails.
    batch.vertices[1].r = 0x80u; batch.vertices[1].g = 0x80u;
    batch.vertices[1].b = 0x80u; batch.vertices[1].a = 0x80u;   // MODULATE identity is 128
    batch.vertices[0].r = 0xFEu; batch.vertices[0].g = 0xDCu;
    batch.vertices[0].b = 0xBAu; batch.vertices[0].a = 0x98u;
    return batch;
}

GSPrimitiveBatch VkMakeSpriteBatch(const VkSprArm &arm)
{
    GSPrimitiveBatch batch{};
    batch.vertexCount = 2;
    // GlSpriteEligibility's FIRST test is prim.type, and omitting it made all five drawing arms
    // report >>the dispatch wrote nothing<< with no reason attached -- the refusal was invisible
    // because the test never asked for it. Both halves of that are fixed here.
    batch.state.prim.type = GS_PRIM_SPRITE;
    batch.state.prim.tme = false;          // untextured: the coverage/ROP question, not sampling
    batch.state.prim.abe = false;
    batch.state.prim.fge = false;          // fog is on the known-divergence list -- kept off
    batch.state.prim.fst = true;
    batch.state.context.frame.fbp = 0u;
    batch.state.context.frame.fbw = arm.fbw;
    batch.state.context.frame.psm = (uint8_t)arm.fpsm;
    batch.state.context.frame.fbmsk = 0u;
    batch.state.context.scissor.x0 = (uint16_t)arm.sx0;
    batch.state.context.scissor.y0 = (uint16_t)arm.sy0;
    batch.state.context.scissor.x1 = (uint16_t)arm.sx1;
    batch.state.context.scissor.y1 = (uint16_t)arm.sy1;
    // 12.2403: clear of the 640x448 CT32 framebuffer. See the note above -- this is a fairness
    // requirement on the ARM, not a workaround in the backend.
    batch.state.context.zbuf.zbp = 160u;
    batch.state.context.zbuf.psm = 49u;
    batch.state.context.zbuf.zmask = true;    // no depth write
    batch.state.context.test = 0u;            // ATE=0, ZTE=0 (the CPU reads ZTE=0 as ALWAYS)
    batch.state.context.alpha = 0u;
    batch.state.context.fba = 0u;
    batch.vertices[0].x = arm.x0;  batch.vertices[0].y = arm.y0;
    batch.vertices[1].x = arm.x1;  batch.vertices[1].y = arm.y1;
    // 12.2397: a sprite is FLAT SHADED FROM VERTEX 1. Vertex 0 gets a DIFFERENT colour so that
    // reading the wrong corner fails loudly instead of tying silently -- the trap that let
    // 12.2364's DATE arm pass while rejecting every pixel.
    batch.vertices[1].r = 0x21u; batch.vertices[1].g = 0x43u;
    batch.vertices[1].b = 0x65u; batch.vertices[1].a = 0x87u;
    batch.vertices[0].r = 0xFEu; batch.vertices[0].g = 0xDCu;
    batch.vertices[0].b = 0xBAu; batch.vertices[0].a = 0x98u;
    return batch;
}

} // namespace

// ============================================================================================
//  PHASE 3 -- SATURATION. WHAT DOES THIS KERNEL ACTUALLY COST PER PIXEL?
//
//  Every ns/px figure so far (12.2587, 12.2589, 12.2590) was taken on a GPU sitting at 210-495 MHz
//  with NVML reporting GpuIdle, because the replay hands VRAM back to the host every frame and the
//  device never has enough queued work to justify clocking up. Those numbers are SCHEDULING
//  LATENCY. This measures throughput instead: thousands of dispatches recorded back to back with
//  no host round trip, submitted in large blocks, run long enough for the clocks to respond.
//
//  ⚠ PRE-REGISTERED, both arms declared before running (the discipline 12.2542 and 12.2299 both
//  credit with saving the work):
//
//    ORDERED    a barrier between every dispatch -- what the shipping path does, because the GS is
//               strictly in-order per pixel and blend/Z are read-modify-write. Correct, and it
//               serialises the device.
//    UNORDERED  the same dispatches with NO barriers. INCORRECT BY CONSTRUCTION -- overlapping
//               primitives race and the output is nondeterministic. It is not a candidate
//               implementation and its pixels are never compared; it exists solely to price what
//               the ordering requirement COSTS.
//
//  The prediction being tested: one sprite is ~9,200 px = 144 workgroups of 8x8, which is small
//  for a 46-SM part, so ORDERED should leave the GPU badly underoccupied and the two arms should
//  differ by a lot. If they do NOT differ, the ordering constraint is free and tile binning
//  (GPU_BACKEND_PLAN.md's Phase 3 decision) is solving a problem this workload does not have.
// ============================================================================================
bool VkGsSaturationBench()
{
    GpuGsCaps caps{};
    if (!g_backend.Initialise(nullptr, caps)) return false;
    return g_backend.SaturationBench();
}

bool VkGsBackend::SaturationBench()
{
    if (!EnsureSpritePath()) return false;

    // One representative sprite, reused: a 64x64 CT32 textured quad, the shape 12.2581 verified.
    VkTexArm arm{};
    arm.nm = "bench"; arm.x0 = 40; arm.y0 = 20; arm.x1 = 104; arm.y1 = 84;
    arm.u0 = 0; arm.v0 = 0; arm.u1 = 64; arm.v1 = 64;
    arm.tw = 64; arm.th = 64; arm.tcc = 1; arm.psm = 0u;
    const GSPrimitiveBatch batch = VkMakeTexBatch(arm);
    if (GlSpriteEligibility(batch) != 0) { Log("bench: the arm is not eligible"); return false; }

    int32_t args[40];   // 12.3271: +CSA
    GsSpriteRect rect{};
    if (!GsPackSpriteArgs(batch, args, rect)) { Log("bench: pack failed"); return false; }
    const uint64_t pxPer = (uint64_t)(rect.x1 - rect.x0 + 1) * (uint64_t)(rect.y1 - rect.y0 + 1);
    const uint32_t gx = (uint32_t)((rect.x1 - rect.x0 + 1) + 7) / 8u;
    const uint32_t gy = (uint32_t)((rect.y1 - rect.y0 + 1) + 7) / 8u;

    // Every slot holds the same args, so the ring needs writing once.
    for (uint32_t slot = 0; slot < kBatchMax; ++slot)
    {
        void *p = nullptr;
        if (g_vk.vkMapMemory(m_device, m_args.mem, (VkDeviceSize)slot * m_argStride,
                             sizeof(args), 0, &p) != VK_SUCCESS)
            return false;
        std::memcpy(p, args, sizeof(args));
        g_vk.vkUnmapMemory(m_device, m_args.mem);
    }

    std::vector<uint8_t> seed(kVramBytes);
    uint32_t h = 0x9E3779B9u;
    for (uint32_t i = 0; i < kVramBytes; ++i) { h = h * 1664525u + 1013904223u; seed[i] = (uint8_t)(h >> 24); }
    UploadVram(seed.data(), 0, kVramBytes);

    for (int ordered = 1; ordered >= 0; --ordered)
    {
        // Warm-up block first: the first submissions run at whatever clock the device happens to
        // be at, and including them would measure the ramp rather than the steady state.
        unsigned long long totalNs = 0ull, totalPx = 0ull;
        for (int pass = 0; pass < 9; ++pass)
        {
            const bool timed = (pass >= 3);
            const std::chrono::steady_clock::time_point t0 = std::chrono::steady_clock::now();

            VkCommandBufferBeginInfo bi{};
            bi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
            bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
            if (g_vk.vkBeginCommandBuffer(m_cb, &bi) != VK_SUCCESS) return false;
            g_vk.vkCmdBindPipeline(m_cb, VK_PIPELINE_BIND_POINT_COMPUTE, m_spritePipe);
            for (uint32_t i = 0; i < kBatchMax; ++i)
            {
                const uint32_t off = i * m_argStride;
                g_vk.vkCmdBindDescriptorSets(m_cb, VK_PIPELINE_BIND_POINT_COMPUTE, m_spriteLayout,
                                             0, 1, &m_spriteSet, 1, &off);
                g_vk.vkCmdDispatch(m_cb, gx, gy, 1);
                if (ordered)
                {
                    VkBufferMemoryBarrier b{};
                    b.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
                    b.srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT;
                    b.dstAccessMask = VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT;
                    b.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
                    b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
                    b.buffer = m_vram.buf;
                    b.offset = 0;
                    b.size = VK_WHOLE_SIZE;
                    g_vk.vkCmdPipelineBarrier(m_cb, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                                              VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, 0,
                                              0, nullptr, 1, &b, 0, nullptr);
                }
            }
            if (!EndAndWaitReusable(m_cb)) return false;

            if (timed)
            {
                totalNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - t0).count();
                totalPx += pxPer * (uint64_t)kBatchMax;
            }
        }
        Log("bench %-9s : %u dispatches x6 timed passes | %.3f ns/px | %.2f us/dispatch | %.1f Mpx/s",
            ordered ? "ORDERED" : "UNORDERED", kBatchMax,
            (double)totalNs / (double)totalPx,
            (double)totalNs / (double)(kBatchMax * 6u) / 1000.0,
            (double)totalPx / ((double)totalNs / 1e9) / 1e6);
    }
    Log("bench: UNORDERED is incorrect by construction (overlapping primitives race). It prices the"
        " ordering requirement; it is not a candidate implementation.");

    // ---- transfers -------------------------------------------------------------------------
    // 12.2595 measured handovers at 14.73 ms/frame over 3 ops = ~4.9 ms per 4 MB round trip, which
    // is ~0.8 GB/s and absurd for PCIe. That figure came from the replay, where each transfer is
    // tangled with frame bookkeeping. Timed in ISOLATION here, because the answer decides an
    // architecture: if 4.9 ms is inherent, the CPU can own no primitive class and the triangle
    // kernel is mandatory; if it is my synchronous implementation, a hybrid cutover is viable and
    // far cheaper.
    {
        std::vector<uint8_t> host(kVramBytes, 0xA5);
        for (int warm = 0; warm < 2; ++warm) { UploadVram(host.data(), 0, kVramBytes); ReadBackVram(host.data(), 0, kVramBytes); }

        const int kN = 20;
        std::chrono::steady_clock::time_point t0 = std::chrono::steady_clock::now();
        for (int i = 0; i < kN; ++i) UploadVram(host.data(), 0, kVramBytes);
        const double upMs = (double)std::chrono::duration_cast<std::chrono::microseconds>(
            std::chrono::steady_clock::now() - t0).count() / 1000.0 / (double)kN;

        t0 = std::chrono::steady_clock::now();
        for (int i = 0; i < kN; ++i) ReadBackVram(host.data(), 0, kVramBytes);
        const double dnMs = (double)std::chrono::duration_cast<std::chrono::microseconds>(
            std::chrono::steady_clock::now() - t0).count() / 1000.0 / (double)kN;

        Log("bench transfer: upload 4 MB %.2f ms (%.2f GB/s) | readback 4 MB %.2f ms (%.2f GB/s)"
            " | round trip %.2f ms",
            upMs, 4.0 / 1024.0 / (upMs / 1000.0),
            dnMs, 4.0 / 1024.0 / (dnMs / 1000.0), upMs + dnMs);
        Log("bench transfer: 12.2595 saw ~4.9 ms per handover in the replay. If the round trip here"
            " is far cheaper, that 4.9 ms is harness/sync, not the transfer.");
    }
    return true;
}

// 12.2602: build the triangle pipeline. Three storage buffers -- 0 Vram, 1 Args (35 int),
// 2 Fargs (20 float). Plain (non-dynamic) descriptors and a one-shot submit per dispatch: this is
// the correctness path, and batching it would mean sharing the sprite path's command buffer and
// args ring, which is a second problem best not entangled with the first.
bool VkGsBackend::EnsureTrianglePath()
{
    if (m_triReady) return true;
    if (!m_ready) return false;

    std::vector<uint32_t> spirv;
    if (!CompileGlsl(GsTriangleKernelSource(true), "triangle kernel", spirv)) return false;

    VkShaderModule mod = VK_NULL_HANDLE;
    VkShaderModuleCreateInfo smci{};
    smci.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
    smci.codeSize = spirv.size() * 4u;
    smci.pCode = spirv.data();
    if (g_vk.vkCreateShaderModule(m_device, &smci, nullptr, &mod) != VK_SUCCESS) return false;

    VkDescriptorSetLayoutBinding bind[3]{};
    for (uint32_t i = 0; i < 3u; ++i)
    {
        bind[i].binding = i;
        // 12.3240: args and fargs are ring slots now, addressed by dynamic offset at bind time.
        bind[i].descriptorType = (i == 0u) ? VK_DESCRIPTOR_TYPE_STORAGE_BUFFER
                                           : VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC;
        bind[i].descriptorCount = 1;
        bind[i].stageFlags = VK_SHADER_STAGE_COMPUTE_BIT;
    }
    VkDescriptorSetLayoutCreateInfo dlci{};
    dlci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
    dlci.bindingCount = 3;
    dlci.pBindings = bind;
    VkResult r = g_vk.vkCreateDescriptorSetLayout(m_device, &dlci, nullptr, &m_triSetLayout);
    if (r != VK_SUCCESS) { g_vk.vkDestroyShaderModule(m_device, mod, nullptr); return Refuse("vkCreateDescriptorSetLayout(tri)", r); }

    VkPipelineLayoutCreateInfo plci{};
    plci.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
    plci.setLayoutCount = 1;
    plci.pSetLayouts = &m_triSetLayout;
    r = g_vk.vkCreatePipelineLayout(m_device, &plci, nullptr, &m_triLayout);
    if (r != VK_SUCCESS) { g_vk.vkDestroyShaderModule(m_device, mod, nullptr); return Refuse("vkCreatePipelineLayout(tri)", r); }

    VkComputePipelineCreateInfo cpci{};
    cpci.sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO;
    cpci.stage.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    cpci.stage.stage = VK_SHADER_STAGE_COMPUTE_BIT;
    cpci.stage.module = mod;
    cpci.stage.pName = "main";
    cpci.layout = m_triLayout;
    r = g_vk.vkCreateComputePipelines(m_device, VK_NULL_HANDLE, 1, &cpci, nullptr, &m_triPipe);
    g_vk.vkDestroyShaderModule(m_device, mod, nullptr);
    if (r != VK_SUCCESS) return Refuse("vkCreateComputePipelines(tri)", r);

    {   // 12.3240: kBatchMax slots each, aligned exactly as the sprite ring is (:998).
        const VkDeviceSize align = m_props.limits.minStorageBufferOffsetAlignment;
        // 12.3271: 46, NOT 45. 12.3268 grew the triangle args to carry CSA and grew the
        // dispatch-side sizeof(args) with it, but left THIS stride at 45*4=180. Whether that
        // overruns depends on minStorageBufferOffsetAlignment, which the Log line below prints.
        VkDeviceSize as = 46u * 4u, fs = 20u * 4u;
        if (align > 1u)
        {   as = ((as + align - 1u) / align) * align;
            fs = ((fs + align - 1u) / align) * align; }
        m_triArgStride = (uint32_t)as;
        m_triFargStride = (uint32_t)fs;
        Log("tri args ring: %u slots x %u B / %u B (align %llu)", kBatchMax,
            m_triArgStride, m_triFargStride, (unsigned long long)align);
        if (!CreateBuffer(as * kBatchMax,
                          VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                          VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
                          m_triArgs)) return false;
        if (!CreateBuffer(fs * kBatchMax,
                          VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                          VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
                          m_triFargs)) return false;
    }

    VkDescriptorPoolSize ps[2]{};
    ps[0].type = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    ps[0].descriptorCount = 1;                                   // binding 0: VRAM
    ps[1].type = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC;      // 12.3240: bindings 1 and 2
    ps[1].descriptorCount = 2;
    VkDescriptorPoolCreateInfo dpci{};
    dpci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
    dpci.maxSets = 1;
    dpci.poolSizeCount = 2;   // 12.3240: one STORAGE_BUFFER + two STORAGE_BUFFER_DYNAMIC
    dpci.pPoolSizes = ps;
    r = g_vk.vkCreateDescriptorPool(m_device, &dpci, nullptr, &m_triPool);
    if (r != VK_SUCCESS) return Refuse("vkCreateDescriptorPool(tri)", r);

    VkDescriptorSetAllocateInfo dsai{};
    dsai.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
    dsai.descriptorPool = m_triPool;
    dsai.descriptorSetCount = 1;
    dsai.pSetLayouts = &m_triSetLayout;
    r = g_vk.vkAllocateDescriptorSets(m_device, &dsai, &m_triSet);
    if (r != VK_SUCCESS) return Refuse("vkAllocateDescriptorSets(tri)", r);

    const VkBuffer bufs[3] = { m_vram.buf, m_triArgs.buf, m_triFargs.buf };
    VkDescriptorBufferInfo info[3]{};
    VkWriteDescriptorSet w[3]{};
    for (int i = 0; i < 3; ++i)
    {
        info[i].buffer = bufs[i];
        info[i].offset = 0;
        // 12.3240: a DYNAMIC binding's range is the SLOT, and the offset supplied at bind time is
        // added to it. VK_WHOLE_SIZE here would make every dynamic offset past slot 0 overrun.
        info[i].range = (i == 0u) ? VK_WHOLE_SIZE
                                  : (VkDeviceSize)((i == 1u) ? m_triArgStride : m_triFargStride);
        w[i].sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
        w[i].dstSet = m_triSet;
        w[i].dstBinding = (uint32_t)i;
        w[i].descriptorCount = 1;
        w[i].descriptorType = (i == 0u) ? VK_DESCRIPTOR_TYPE_STORAGE_BUFFER
                                        : VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC;
        w[i].pBufferInfo = &info[i];
    }
    g_vk.vkUpdateDescriptorSets(m_device, 3, w, 0, nullptr);

    m_triReady = true;
    Log("triangle path LIVE (args 35 int, fargs 20 float, own layout -- binding 2 is Fargs)");
    return true;
}

int VkGsBackend::DispatchTriangle(const GSPrimitiveBatch &batch)
{
    if (!EnsureTrianglePath()) return kGlSprRefused;
    DispatchCensus();
    if (GsTriangleEligibility(batch) != 0) { ++m_triRefused; return kGlSprRefused; }

    int32_t args[46];   // 12.3268: +1 for CSA
    float fargs[20];
    GsTriRect rect{};
    if (!GsPackTriangleArgs(batch, args, fargs, rect)) { ++m_triNoWork; return kGlSprNoWork; }

    // 12.3240: NO FlushPending and NO one-shot. The sprite path's recorded work and this
    // triangle share one command buffer; the barrier below orders them on the DEVICE, which is
    // what the GS's in-order-per-pixel rule actually requires. The old code flushed the sprite
    // batch here and then submitted-and-waited per triangle, which is why [vkgs] reported
    // "1.0 per submit" and 262.79 us of flush per sprite (12.3239).
    // If the ring is full, submit what is recorded before reusing slot 0 -- otherwise this
    // triangle's args would overwrite ones a recorded-but-unsubmitted dispatch still reads.
    if (m_triSlot >= kBatchMax && !FlushPending()) return kGlSprRefused;

    const VkDeviceSize aOff = (VkDeviceSize)m_triSlot * (VkDeviceSize)m_triArgStride;
    const VkDeviceSize fOff = (VkDeviceSize)m_triSlot * (VkDeviceSize)m_triFargStride;
    void *p = nullptr;
    if (g_vk.vkMapMemory(m_device, m_triArgs.mem, aOff, sizeof(args), 0, &p) != VK_SUCCESS) return kGlSprRefused;
    std::memcpy(p, args, sizeof(args));
    g_vk.vkUnmapMemory(m_device, m_triArgs.mem);
    if (g_vk.vkMapMemory(m_device, m_triFargs.mem, fOff, sizeof(fargs), 0, &p) != VK_SUCCESS) return kGlSprRefused;
    std::memcpy(p, fargs, sizeof(fargs));
    g_vk.vkUnmapMemory(m_device, m_triFargs.mem);

    VkCommandBuffer cb = m_cb;
    if (!m_recording)
    {
        VkCommandBufferBeginInfo cbbi{};
        cbbi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
        cbbi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        if (g_vk.vkBeginCommandBuffer(cb, &cbbi) != VK_SUCCESS) return kGlSprRefused;
        m_recording = true;
    }
    const uint32_t dynOff[2] = { (uint32_t)aOff, (uint32_t)fOff };
    g_vk.vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_COMPUTE, m_triPipe);
    g_vk.vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_COMPUTE, m_triLayout, 0, 1,
                                 &m_triSet, 2, dynOff);
    // The self-test's grid, transcribed: (extent + 8) / 8, not (extent + 7) / 8. The rect is
    // inclusive, so this is the same +1 the sprite path spells differently (12.2540).
    const uint32_t gx = (uint32_t)(rect.x1 - rect.x0 + 8) / 8u;
    const uint32_t gy = (uint32_t)(rect.y1 - rect.y0 + 8) / 8u;
    g_vk.vkCmdDispatch(cb, gx, gy, 1);

    VkBufferMemoryBarrier bar{};
    bar.sType = VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER;
    bar.srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT;
    bar.dstAccessMask = VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT | VK_ACCESS_TRANSFER_READ_BIT;
    bar.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    bar.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    bar.buffer = m_vram.buf;
    bar.offset = 0;
    bar.size = VK_WHOLE_SIZE;
    // 12.3269: PROBE. The triangle path records a FULL VRAM barrier between every dispatch.
    // 12.3268 admitted ~2,565 triangles/frame and the GPU frame went to 1.9-3.8 s; if those
    // barriers serialise the device, removing them collapses it. ⛔ ORDERING IS THEN WRONG
    // where triangles overlap -- this is a measurement arm, exactly like PS2X_TRIPSM.
    static const bool s_noBar = [] { const char *e = std::getenv("PS2X_TRINOBAR");
                                     return e != nullptr && e[0] != '0'; }();
    if (!s_noBar)
    g_vk.vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,
                              VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT,
                              0, 0, nullptr, 1, &bar, 0, nullptr);
    // 12.3240: recorded, not submitted. FlushPending() lands it when the ring fills, when a
    // readback needs it (:927), or when the frontend calls Flush().
    ++m_triSlot;
    ++m_pending;
    ++m_triBatched;                 // hit counter for the new path, per 12.3217
    ++m_triDispatched;
    return kGlSprDispatched;
}

bool VkGsSpritePhase2()
{
    GpuGsCaps caps{};
    if (!g_backend.Initialise(nullptr, caps)) return false;

    static const VkSprArm kArms[] = {
        { "inside",      40,  20,  72,  44,   0, 0, 639, 447, 10, 0 },
        { "clip-left",  -16,  20,  40,  44,   8, 8, 639, 447, 10, 0 },
        { "clip-right", 600,  20, 700,  44,   0, 0, 639, 447, 10, 0 },
        { "clip-top",    40,  -9,  72,  20,   0, 4, 639, 447, 10, 0 },
        { "scissored",   40,  20,  72,  44, 400, 0, 639, 447, 10, 0, 1 },
        { "one-column",  40,  20,  41,  44,   0, 0, 639, 447, 10, 0 },
    };

    std::vector<uint8_t> seed;
    VkSeedVram(seed);

    // ⚠ PRE-FLIGHT. Textured arms sample from VkTexTbp0(); if that region has no structure they
    // all return the same texel and agree with the CPU for a reason that has nothing to do with
    // the sampler. That failure is SILENT in the pass/fail logic -- it shows up only as reference
    // collisions -- so it is diagnosed here by name rather than left to be inferred from a wall of
    // NOT DISCRIMINATING lines.
    {
        const uint32_t texOff = VkTexTbp0() * 256u;
        bool seen[256] = {false};
        uint32_t distinct = 0;
        if (texOff + 4096u <= kVramBytes)
            for (uint32_t i = 0; i < 4096u; ++i)
            {
                const uint8_t b = seed[texOff + i];
                if (!seen[b]) { seen[b] = true; ++distinct; }
            }
        Log("texture source: block %u (byte 0x%06X), %u distinct bytes in the first 4 KB",
            VkTexTbp0(), texOff, distinct);
        if (distinct < 16u)
            Log("  ⚠ THAT IS NEARLY UNIFORM. Every textured arm will sample the same value and "
                "agree for a reason unrelated to the sampler. Point PS2X_VKTEXBASE at content.");
    }

    int pass = 0, fail = 0;
    for (const VkSprArm &arm : kArms)
    {
        const GSPrimitiveBatch batch = VkMakeSpriteBatch(arm);

        // Ask the filter FIRST and name the reason. Without this a refusal is indistinguishable
        // from a kernel that ran and wrote nothing -- which is exactly how the first Phase 2 run
        // reported five failures whose single cause was an unset prim.type.
        const int elig = GlSpriteEligibility(batch);
        if (elig != 0)
        {
            Log("  arm %-11s REFUSED by eligibility: %s", arm.nm, GlSpriteRejectName(elig));
            ++fail;
            continue;
        }

        // reference: the CPU path, into a plain buffer
        std::vector<uint8_t> want(seed);
        GSCpuBackend::TestDrawSpriteLive(want.data(), kVramBytes, batch);

        // subject: the LIVE Vulkan path
        g_backend.UploadVram(seed.data(), 0, kVramBytes);
        g_backend.SubmitBatch(batch);
        std::vector<uint8_t> got(kVramBytes, 0u);
        g_backend.ReadBackVram(got.data(), 0, kVramBytes);

        uint32_t diff = 0, firstAt = 0xFFFFFFFFu;
        for (uint32_t i = 0; i < kVramBytes; ++i)
            if (want[i] != got[i]) { if (diff == 0) firstAt = i; ++diff; }

        // How many bytes the reference changed at all. A "0 differing" verdict on an arm whose
        // reference changed NOTHING is vacuous -- it is the shape of the four self-deleting
        // mutants (12.2361/2366/2398/2400), so it is reported rather than counted as a pass.
        uint32_t refTouched = 0;
        for (uint32_t i = 0; i < kVramBytes; ++i) if (want[i] != seed[i]) ++refTouched;

        if (diff == 0)
        {
            if (refTouched == 0 && arm.expectEmpty == 0u)
            {
                Log("  arm %-11s ** VACUOUS ** agrees, but the reference wrote NOTHING", arm.nm);
                ++fail;
            }
            else
            {
                Log("  arm %-11s PASS  (reference wrote %u bytes)", arm.nm, refTouched);
                ++pass;
            }
        }
        else
        {
            Log("  arm %-11s FAIL  %u of %u bytes differ, first at %u "
                "(want 0x%02X, got 0x%02X; reference wrote %u)",
                arm.nm, diff, kVramBytes, firstAt, want[firstAt], got[firstAt], refTouched);
            ++fail;
        }
    }

    // 12.2581: a per-arm hash of the REFERENCE image. Two arms that are supposed to differ and
    // whose references are IDENTICAL are not two arms -- they are one arm run twice, and the
    // second one cannot fail. This is the same vacuity question that caught four self-deleting
    // mutants (12.2361/2366/2398/2400), asked of the arm TABLE instead of the shader.
    std::vector<std::pair<const char *, uint64_t>> refHash;
    auto hashOf = [](const std::vector<uint8_t> &v) {
        uint64_t h = 1469598103934665603ull;
        for (uint8_t b : v) { h ^= (uint64_t)b; h *= 1099511628211ull; }
        return h;
    };

    // ---- textured arms: the sampler, which the six above never touch ----------------------
    // 12.2519 measured texture sampling at 48.8% of frame time, and it is the largest single part
    // of the kernel: the bilinear quad, CT32/PSMT8/PSMT4 source addressing, TEXA and MODULATE.
    // None of it ran above.
    static const VkTexArm kTexArms[] = {
        { "ct32-near",   40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u },
        // 12.2581: the ORIGINAL ct32-lin drew 64 texels across 64 pixels. That steps exactly one
        // texel per pixel and lands on texel CENTRES, so both bilinear weights are zero and the
        // filter degenerates to nearest -- its reference was byte-identical to ct32-near and the
        // arm could not fail. 64 texels across 100 pixels makes the weights non-zero. The two
        // arms below share IDENTICAL geometry and differ only in the filter flag, so if they still match,
        // filtering is not happening.
        { "ct32-nfrac",  40, 20, 140,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u },
        { "ct32-lfrac",  40, 20, 140,  84,  0,  0, 64, 64, 64, 64, 0, 0, 1, 1,  0u },
        { "ct32-clamp",  40, 20, 104,  84,  0,  0, 96, 96, 64, 64, 1, 1, 0, 1,  0u },
        { "ct32-repeat", 40, 20, 104,  84,  0,  0, 96, 96, 64, 64, 0, 0, 0, 1,  0u },
        { "ct32-tcc0",   40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 0,  0u },
        { "ct32-nonsq",  40, 20, 136,  52,  0,  0, 96, 32, 96, 32, 0, 0, 0, 1,  0u },
        { "psmt8-near",  40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1, 19u },
        { "psmt8-nfrac", 40, 20, 140,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1, 19u },
        { "psmt8-lfrac", 40, 20, 140,  84,  0,  0, 64, 64, 64, 64, 0, 0, 1, 1, 19u },
        { "psmt4-near",  40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1, 20u },
        { "psmt8h-near", 40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1, 27u },

        // ===== 12.2582: THE ROP TAIL =====
        // All TEXTURED with tcc=1 on purpose. A FLAT sprite gives every pixel the same alpha, so
        // an alpha test on one is all-or-nothing and cannot discriminate per pixel; taking alpha
        // from the texture makes the test actually select. Fields after `psm` are, in order:
        //   ate atst aref afail | date datm | zte ztst zmsk zval | abe bA bB bC bD bFix | fba fbmsk
        // ATST: 0 NEVER 1 ALWAYS 2 LESS 3 LEQUAL 4 EQUAL 5 GEQUAL 6 GREATER 7 NOTEQUAL
        // AFAIL: 0 KEEP 1 FB_ONLY 2 ZB_ONLY 3 RGB_ONLY
        { "ate-gequal",  40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          1, 5, 0x40, 0,  0, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0 },
        { "ate-less",    40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          1, 2, 0x40, 0,  0, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0 },
        // AFAIL=RGB_ONLY is distinct ONLY for CT32 (12.2163) -- it degrades to FB_ONLY for
        // CT24/CT16 and the destination alpha must be re-injected. This arm is CT32.
        { "ate-rgbonly", 40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          1, 5, 0x40, 3,  0, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0 },
        // AFAIL=FB_ONLY says >>on alpha-test failure write the framebuffer but NOT the depth<<.
        // With the depth write already off it has nothing to suppress, so its reference came out
        // byte-identical to ct32-near and the arm could not fail. zwrite=1 gives it something to
        // withhold.
        { "ate-fbonly",  40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          1, 5, 0x40, 1,  0, 0,  1, 1, 1, 0x400000,  0, 0, 0, 0, 0, 0,  0, 0 },
        // Blend. out = ((A-B)*C>>7)+D, with A/B/D selecting Cs(0)/Cd(1)/0(2) and C selecting
        // As(0)/Ad(1)/FIX(2). The GS blends RGB ONLY -- alpha is never blended (12.2170).
        { "blend-src-a", 40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  0, 0, 0, 0,  1, 0, 1, 0, 1, 0,  0, 0 },
        // C=FIX (2) means the blend never reads As at all -- the 12.2163 case, where the fragment
        // alpha is still stored, gates PABE, feeds FBA and becomes the next draw's Ad.
        { "blend-fix",   40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  0, 0, 0, 0,  1, 1, 2, 2, 0, 0x60,  0, 0 },
        // FBMSK is 1 = PROTECT, applied in RGBA8888 before any 16-bit conversion.
        { "fbmsk-green", 40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0x0000FF00u },
        // FBA forces bit 7 of the stored alpha. It is PER CONTEXT (gs_gpu_backend.h) -- the
        // single most-corrected line in the spec.
        { "fba-set",     40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  1, 0 },
        // Z test with depth WRITE enabled (zmsk=0). Safe as a single sprite: each pixel owns its
        // own depth address, so there is no intra-primitive read-after-write and the CPU's
        // pixel-ordered execution and a parallel dispatch agree (cf. 12.2403, which is about the
        // buffers ALIASING, a different thing).
        { "ztst-geq",    40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  1, 2, 1, 0x400000,  0, 0, 0, 0, 0, 0,  0, 0 },
        // ⚠ The obvious companion arm here was ZTST=GREATER, and it was REMOVED after measuring
        // that its reference is byte-identical to GEQUAL. The two differ only where the fragment
        // depth EQUALS the stored depth, and on a hashed 24-bit depth seed that is ~2^-24 per
        // pixel -- across 16 K pixels it never happened once. A GREATER arm on this seed is not a
        // weak test, it is not a test. Separating them needs a depth buffer seeded with the
        // fragment's own z, which is a different fixture.
        { "ztst-always", 40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  1, 1, 1, 0x400000,  0, 0, 0, 0, 0, 0,  0, 0 },

        // ===== 12.2585: ZTST GREATER, WHICH 12.2582 RECORDED AS UNTESTABLE =====
        // Both arms run on a fixture whose depth buffer was written at THIS zval by a prior CPU
        // draw, so stored depth == fragment depth over every covered pixel. GEQUAL therefore
        // passes and GREATER fails on exactly those pixels, which is the one configuration that
        // separates them. On the hashed seed they were byte-identical and the GREATER arm was not
        // a test at all.
        { "zprep-geq",   40, 20, 120,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  1, 2, 0, 0x400000,  0, 0, 0, 0, 0, 0,  0, 0,   0, 0,  1 },
        { "zprep-gtr",   40, 20, 120,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  1, 3, 0, 0x400000,  0, 0, 0, 0, 0, 0,  0, 0,   0, 0,  1, 1 },

        // DATE tests the DESTINATION alpha already in the framebuffer; DATM selects the polarity.
        // Each pixel reads the destination at its OWN address, so a single sprite has no
        // intra-primitive read-after-write and the CPU's pixel-ordered execution and a parallel
        // dispatch remain the same algorithm. The seed is a hash, so both polarities select
        // roughly half the pixels and the pair must differ.
        { "date-0",      40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  1, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0,   0, 0 },
        { "date-1",      40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  1, 1,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0,   0, 0 },

        // ===== 12.2583: THE SNAPSHOT PATH, 11.9% OF THE SCENE'S PIXELS (12.2535) =====
        // tbp0 inside the framebuffer's own address range, so GlSpriteAliases fires and
        // SubmitBatch takes the 4 MB snapshot branch. block 2048 with fbw=10 lands near pixel
        // (256,192); the sprite writes (40..104, 20..84), so the texels READ and the pixels
        // WRITTEN do not overlap. That distinction is the whole point: the detector is
        // conservative and fires on address-range overlap, but only an actual read/write overlap
        // would make the CPU (pixel-ordered) and a compute dispatch (reads a pre-dispatch
        // snapshot) different algorithms rather than two implementations of one.
        // ⛔ 12.2583: THE SNAPSHOT PATH IS STILL UNTESTED, and the attempt to test it here failed
        // for an instructive reason. GlSpriteAliases is NOT whole-buffer conservative: it takes
        // the row extent of ONLY the rows the sprite touches (yA..yB) and intersects that with the
        // texture's extent. tbp0=2048 is nowhere near rows 20..84, so it correctly reported no
        // aliasing and the arm was a WRONG TEST rather than a pass.
        //
        // The difficulty this exposes is real: because the detector is row-precise, making it fire
        // essentially requires the texels READ to land in the rows being WRITTEN -- and that is
        // the case where the CPU (pixel-ordered, so a texel read can observe an earlier pixel's
        // write) and a compute dispatch (reads a pre-dispatch snapshot) are DIFFERENT ALGORITHMS,
        // not two implementations of one. Such an arm would be unfair, exactly as 12.2403 is about
        // Z aliasing.
        //
        // A fair fixture exists but has to be built deliberately: the sprite writes only
        // x=40..104 while the row extent spans the full 640, so a texture inside those rows but
        // beyond x=104 aliases by the detector's test while its texels are disjoint from the
        // written pixels. The CLUT case 12.2430 records is the same shape -- texels clear of the
        // framebuffer, palette inside the written rows. Both need swizzle arithmetic done
        // carefully rather than guessed, so they are left OPEN rather than approximated.
        //
        // What remains here is an honest tbp0 variation, which is worth little but is not a lie.
        { "ct32-tbp2k",  40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0,   2048u, 0u },

        // ===== 12.2584: THE FAIR SNAPSHOT ARM, DERIVED RATHER THAN GUESSED =====
        // Requirement: GlSpriteAliases must FIRE (so SubmitBatch takes the 4 MB snapshot branch)
        // while the texels READ stay disjoint from the pixels WRITTEN -- otherwise the CPU
        // (pixel-ordered) and a compute dispatch (pre-dispatch snapshot) are different algorithms
        // and the arm is unfair rather than failing (12.2403's lesson, applied to texture rather
        // than depth).
        //
        // A PSMCT32 page is 64x32 px, and with fbw=10 page = pageY*10 + pageX.
        //   WRITTEN  x=40..104, y=20..84 -> pageX 0..1, pageY 0..2 -> pages 0,1,10,11,20,21
        //   TEXTURE  tbp0=160 blocks = page 5 (a CT32 page is 32 blocks), tbw=1 so the texture
        //            advances one page per 32 rows -> pages 5 and 6, i.e. x=320..384
        //   DETECTOR fb row extent for rows 20..84 spans page rows 0..2 = pages 0..29, which
        //            CONTAINS pages 5-6 -> fLo < tHi && tLo < fHi -> fires
        // Pages {5,6} and {0,1,10,11,20,21} are disjoint, so the sample source is never written.
        { "alias-fair",  40, 20, 104,  84,  0,  0, 64, 64, 64, 64, 0, 0, 0, 1,  0u,
          0, 0, 0, 0,  0, 0,  0, 0, 0, 0,  0, 0, 0, 0, 0, 0,  0, 0,   160u, 1u },
    };

    for (const VkTexArm &arm : kTexArms)
    {
        const GSPrimitiveBatch batch = VkMakeTexBatch(arm);

        const int elig = GlSpriteEligibility(batch);
        // An arm that needs the snapshot path SKIPS when that path is switched off, rather than
        // failing. It ships off (12.2425), so a default run would otherwise report FAIL for a
        // configuration reason and the next reader would go looking for a defect.
        if (elig != 0 && arm.wantAlias && std::getenv("PS2X_SPRALIAS") == nullptr)
        {
            Log("  tex %-11s SKIP  needs PS2X_SPRALIAS=1 (the snapshot path ships OFF)", arm.nm);
            continue;
        }
        if (elig != 0)
        {
            Log("  tex %-11s REFUSED by eligibility: %s%s", arm.nm, GlSpriteRejectName(elig),
                arm.wantAlias ? "  -- this arm needs PS2X_SPRALIAS=1; the snapshot path ships OFF"
                                " because 12.2425 established only that it DIFFERS, not that it is"
                                " correct" : "");
            ++fail;
            continue;
        }
        // Aliasing is checked in BOTH directions. An arm that aliases when it should not is
        // measuring the snapshot path while claiming to measure the sampler (12.2424); an arm
        // that does NOT alias when it is supposed to is measuring nothing it claims to.
        const bool aliases = GlSpriteAliases(batch);
        if (aliases != (arm.wantAlias != 0u))
        {
            Log("  tex %-11s ** WRONG TEST ** GlSpriteAliases=%d but the arm wants %u",
                arm.nm, aliases ? 1 : 0, arm.wantAlias);
            ++fail;
            continue;
        }

        // 12.2585: some arms need a fixture rather than a raw seed. The preparation is done by
        // the CPU reference itself, so no swizzle arithmetic is duplicated here to work out where
        // a depth value lands -- and both sides start from the SAME prepared bytes, which is what
        // keeps the comparison honest.
        std::vector<uint8_t> fixture(seed);
        if (arm.prepZ)
        {
            VkTexArm prep = arm;
            prep.ate = 0; prep.atst = 0; prep.aref = 0; prep.afail = 0;
            prep.date = 0; prep.datm = 0;
            prep.zte = 0; prep.ztst = 0;      // ZTE=0 reads as ALWAYS, so every pixel writes
            prep.zwrite = 1;                  // ...its depth
            prep.abe = 0; prep.fbmsk = 0; prep.fba = 0;
            GSPrimitiveBatch prepBatch = VkMakeTexBatch(prep);
            // ⚠ The prep MUST differ in colour from the arm under test. The first version reused
            // the arm's own modulate colour, so the fixture already held the exact pixels the test
            // draw would produce and BOTH prepared arms reported >>the reference wrote NOTHING<<:
            // the fixture was the answer. Halving the modulate makes the test draw's write visible.
            prepBatch.vertices[1].r = 0x40u; prepBatch.vertices[1].g = 0x40u;
            prepBatch.vertices[1].b = 0x40u; prepBatch.vertices[1].a = 0x40u;
            GSCpuBackend::TestDrawSpriteLive(fixture.data(), kVramBytes, prepBatch);
        }

        std::vector<uint8_t> want(fixture);
        GSCpuBackend::TestDrawSpriteLive(want.data(), kVramBytes, batch);

        g_backend.UploadVram(fixture.data(), 0, kVramBytes);
        g_backend.SubmitBatch(batch);
        std::vector<uint8_t> got(kVramBytes, 0u);
        g_backend.ReadBackVram(got.data(), 0, kVramBytes);

        uint32_t diff = 0, firstAt = 0xFFFFFFFFu, refTouched = 0;
        for (uint32_t i = 0; i < kVramBytes; ++i)
        {
            if (want[i] != got[i]) { if (diff == 0) firstAt = i; ++diff; }
            if (want[i] != fixture[i]) ++refTouched;
        }

        if (diff == 0 && refTouched == 0 && arm.expectEmpty == 0u)
        {
            Log("  tex %-11s ** VACUOUS ** agrees, but the reference wrote NOTHING", arm.nm);
            ++fail;
        }
        else if (diff == 0 && refTouched == 0)
        {
            Log("  tex %-11s PASS  (wrote nothing, as declared)", arm.nm);
            refHash.emplace_back(arm.nm, hashOf(want));
            ++pass;
        }
        else if (diff == 0)
        {
            Log("  tex %-11s PASS  (reference wrote %u bytes)", arm.nm, refTouched);
            refHash.emplace_back(arm.nm, hashOf(want));
            ++pass;
        }
        else
        {
            Log("  tex %-11s FAIL  %u of %u differ, first at %u (want 0x%02X, got 0x%02X; "
                "reference wrote %u)",
                arm.nm, diff, kVramBytes, firstAt, want[firstAt], got[firstAt], refTouched);
            ++fail;
        }
    }

    // Which arms cannot tell themselves apart?
    int collisions = 0;
    for (size_t i = 0; i < refHash.size(); ++i)
        for (size_t j = i + 1; j < refHash.size(); ++j)
            if (refHash[i].second == refHash[j].second)
            {
                // Note this reports REDUNDANCY as well as vacuity: two arms can test different
                // registers and still land on the same final image (ztst ALWAYS with a depth
                // write ends up where GEQUAL-on-equal-depth does). Either way the second arm adds
                // no evidence the first did not, which is what the suite is entitled to object to.
                Log("  ** NOT DISCRIMINATING ** '%s' and '%s' produce an IDENTICAL reference "
                    "image, so the second adds no evidence the first did not",
                    refHash[i].first, refHash[j].first);
                ++collisions;
            }
    if (collisions == 0 && !refHash.empty())
        Log("  arm distinctness: all %zu textured references differ", refHash.size());

    // ---- TRIANGLE arms -----------------------------------------------------------------------
    // 12.2602: the harness that must exist BEFORE the ROP merge (12.2599's ordering). Same oracle,
    // same whole-4 MB comparison, same vacuity rule. Every arm here stays inside what the CURRENT
    // kernel supports -- no blend, no alpha test -- because 12.2600 measured that those two
    // account for 100% of live refusals and they are what the merge will add. An arm that used
    // them today would be testing the refusal, not the kernel.
    {
        struct VkTriArm
        {
            const char *nm;
            float x[3], y[3];
            uint32_t iip, tme, zte, ztst, zwrite;
            uint32_t expectEmpty;
            // 12.2605: per-vertex depth. Every arm above leaves these 0 and falls back to a flat
            // 0x400000, which is exactly why none of them can tell interpolated depth from flat --
            // the failure mode the ROP merge is most likely to introduce (12.2604).
            uint32_t z0, z1, z2;
            uint32_t prepZ;      // prepare the depth buffer with a CPU draw first
            // 12.2606: the two stages the ROP merge added. 12.2600 measured them as 100% of live
            // refusals, so a merge that opened the gate without arms exercising it would be
            // capability nobody tested.
            uint32_t ate, atst, aref, abe, bA, bB, bC, bD, bFix;
            // ===== 12.2715: TEXTURE, WHICH NO TRIANGLE ARM HAS EVER HAD =====
            // 12.2714 found every `tri` arm untextured: the kernel's whole sampling path -- both
            // coordinate modes and every format -- has never been covered. These fields turn the
            // existing fixture into a textured one. VkSeedVram already fills VRAM with pseudo-
            // random bytes and the CPU reference samples the SAME bytes, so no texture needs
            // seeding -- only addressing has to agree.
            uint32_t texPsm;     // 0 = CT32, 19 = PSMT8, 20 = PSMT4, 27 = PSMT8H
            uint32_t tbp, tbw, tw, th, cbp;
            uint32_t stq;        // 0 = FST (u/v), 1 = STQ (s/t/q) -- exercises 12.2709
            // 12.2717: TCC. 12.2716 censused the title's accepted triangles at **99.6% TCC=1**
            // and every arm above sets 0, so the single most-used texture setting in the game is
            // the one nothing tests. TCC=1 takes alpha from the texel; TCC=0 forces the vertex
            // alpha. With ABE on (86% of them) a wrong alpha becomes a wrong COLOUR through the
            // blend, which is what a 74% frame divergence looks like.
            uint32_t tcc;
            // 12.2718: XYOFFSET. Every arm above draws at offset 0; the title runs
            // ofx=28160 ofy=29440 (1760,1840 px) on EVERY triangle -- and every frame that draws
            // a triangle diverges, which is a systematic per-batch signature. `ofs=1` draws the
            // SAME screen pixels through the offset path, so a pass/fail difference isolates the
            // offset handling and nothing else.
            uint32_t ofs;
            // ===== 12.2719: A CAPTURED BATCH, NOT A CONSTRUCTED ONE =====
            // 54 arms cover every censused property and the title still diverges. [trivtx] dumped
            // a live batch and it differs from every arm in a way no property census could show:
            // q = 0.001372, s/t ~1e-3. **Every STQ arm sets q = 1.0**, which makes the perspective
            // divide an identity -- so the divide has never actually been exercised. `live=1`
            // replays the captured vertex payload verbatim.
            uint32_t live;
            // ===== 12.2734: THE SECOND TRIANGLE =====
            // 12.2733 measured ONE GPU triangle per frame as byte-exact over 30 live frames while
            // ~1,400 diverge -- so the defect is an INTERACTION, and every arm in this suite draws
            // exactly one triangle into a fresh fixture. `second=1` draws the SAME triangle twice,
            // overlapping, with depth enabled: the second draw must z-test against the first's
            // writes. That is the smallest possible population of two and the only state the
            // kernel carries between primitives that no arm has ever exercised.
            // 12.2738: a repeat COUNT, not a flag. 12.2737 retracted three sections because a
            // mis-placed initialiser left this 0 and nothing checked -- so the arm now REPORTS the
            // number of draws it actually performed, and a row that fails to set it is visible in
            // the log rather than in an analysis three sections later.
            uint32_t second;   // extra draws beyond the first: total draws = 1 + second
            // ===== 12.2739: THE SPRITE/TRIANGLE SEAM =====
            // 12.2738: 64 overlapping depth-tested triangles are byte-exact, so the interaction
            // 12.2733 measured on the title is not triangle-vs-triangle. A frame interleaves
            // ~92,000 sprites with ~109,000 triangles, and the two paths do NOT share mechanics:
            // different descriptor layouts (12.2598) and different dispatch (sprites batch into one
            // command buffer with barriers, 12.2589; triangles submit-and-wait, 12.2736).
            // `interleave=1` draws a SPRITE between each pair of triangles, on both sides.
            uint32_t interleave;
            // 12.2719: the live frame is fbw=9, not the arms' 10. With 10 the frame extent grows
            // and the captured texture (tbp=12096, tbw=4, 256 rows) collides with it, so the arm
            // was refused by 12.2716's alias test for a reason the real batch does not have. A
            // fixture that differs from its source in the FRAME is not a capture.
            uint32_t fbw;
            // 12.2747: the failing frame runs fbp=187 with the Z buffer at zbp=0 -- the OPPOSITE
            // arrangement to all 61 arms, which use fbp=0/zbp=160 because the first arm did and
            // every row copied it. The extent and alias predicates (12.2403, 12.2432) have never
            // been exercised against a Z buffer at address 0 beneath a high framebuffer.
            uint32_t fbpOv, zbpOv;
            // 12.2750: the scissor. The failing frame runs 0,0..575,415 (a 576-px-wide buffer at
            // fbw=9) and its divergent triangle crosses the RIGHT edge; the arms all use
            // 0,0..639,447 and never reach it. Safe to append -- new rows use designators.
            uint32_t scisX1, scisY1;
        };
        static const VkTriArm kTri[] = {
            { "flat",       {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 0,0,0, 0 },
            { "gouraud",    {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 1,0, 0,0,0, 0 },
            { "thin",       {40.f,200.f, 42.f}, {20.f, 24.f, 26.f}, 0,0, 0,0,0, 0 },
            { "wide",       {10.f,600.f,300.f}, {10.f, 30.f,300.f}, 1,0, 0,0,0, 0 },
            { "ztest-geq",  {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 1,2,1, 0 },
            // ===== 12.2605: THE ARM THAT CAN SEE FLAT-vs-INTERPOLATED DEPTH =====
            // Vertices at 0x300000 / 0x400000 / 0x500000 against a buffer prepared flat at
            // 0x400000, tested GEQUAL. Interpolated depth passes roughly the half of the triangle
            // whose z >= 0x400000; a FLAT depth passes all of it or none of it. That difference is
            // the only thing separating a correct ROP merge from the one 12.2604 predicts, and no
            // other arm here can express it.
            { "z-slope",    {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 1,2,0, 0,
              0x300000u, 0x400000u, 0x500000u, 1 },
            // ===== 12.2606: the two stages the merge added =====
            // Gouraud (iip=1) so the interpolated ALPHA varies across the triangle -- with a flat
            // alpha an alpha test is all-or-nothing and cannot discriminate per pixel, the same
            // trap 12.2582 hit on the sprite side.
            { "ate-gequal", {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 1,0, 0,0,0, 0, 0,0,0, 0,
              1, 5, 0x60, 0, 0,0,0,0,0 },
            { "ate-less",   {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 1,0, 0,0,0, 0, 0,0,0, 0,
              1, 2, 0x60, 0, 0,0,0,0,0 },
            // out = ((A-B)*C>>7)+D with A=Cs B=Cd C=As D=Cd -- the standard source-alpha blend.
            { "blend-src",  {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 1,0, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 1, 0,1,0,1, 0 },
            // ===== 12.2715: the four arms 12.2714 said were missing =====
            // ct32-near answers "does triangle texturing work at all"; ct32-stq is the ONLY thing
            // that exercises 12.2709's packer fix; psmt8/psmt4 are the arms that should FAIL today
            // and turn 12.2712's "25.5% clean over a title" into one named primitive.
            { "tex-ct32",   {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 0, 0,0,0,0, 0,   0u, 2048u, 1u, 64u, 64u, 0u, 0u },
            { "tex-stq",    {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 0, 0,0,0,0, 0,   0u, 2048u, 1u, 64u, 64u, 0u, 1u },
            { "tex-psmt8",  {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 0, 0,0,0,0, 0,  19u, 2048u, 1u, 64u, 64u, 3072u, 0u },
            { "tex-psmt4",  {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 0, 0,0,0,0, 0,  20u, 2048u, 1u, 64u, 64u, 3072u, 0u },
            // ===== 12.2717: the two settings the title actually uses =====
            { "tex-tcc1",   {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 0, 0,0,0,0, 0,   0u, 2048u, 1u, 64u, 64u, 0u, 0u, 1u },
            // out = ((A-B)*C>>7)+D with A=Cs B=Cd C=As D=Cd, i.e. source-alpha -- and with TCC=1
            // that As comes from the TEXEL, so this arm fails if either half is wrong.
            { "tex-tcc1-abe", {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 1, 0,1,0,1, 0,   0u, 2048u, 1u, 64u, 64u, 0u, 0u, 1u },
            // ===== 12.2717: THE COMBINATION THE TITLE ACTUALLY DRAWS =====
            // Every feature above passes ALONE, and the title is still ~26% clean. Its typical
            // triangle is not one of these -- it is all of them at once: 12.2716 censused
            // indexed 99.6% + STQ 100% + TCC=1 99.6% + ABE 86%. Individual coverage passing while
            // the combination fails is the ordinary shape of an interaction bug, and nothing in
            // this suite has ever drawn one.
            { "tex-title",  {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 1, 0,1,0,1, 0,  19u, 2048u, 1u, 64u, 64u, 3072u, 1u, 1u },
            // 12.2718: the same triangle, drawn through a non-zero XYOFFSET.
            { "tex-ofs",    {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 0, 0,0,0,0, 0,   0u, 2048u, 1u, 64u, 64u, 0u, 0u, 0u, 1u },
            { "tri-ofs",    {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 0, 0,0,0,0, 0,   0u,    0u, 0u,  0u,  0u, 0u, 0u, 0u, 1u },
            // ===== 12.2718: THE TITLE'S ACTUAL TEXTURE GEOMETRY =====
            // [trigeo] on live batches: tw=256 th=256 tbw=4 tbp=12096/12544 psm=20/19, offset
            // 28160/29440. Every arm so far is 64x64 / tbw=1 / tbp=2048 / offset 0. These two
            // reproduce the live geometry exactly -- the last per-batch difference left.
            { "tex-geo8",   {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 1, 0,1,0,1, 0,  19u, 12544u, 4u, 256u, 256u, 3072u, 1u, 1u, 1u },
            { "tex-geo4",   {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 1, 0,1,0,1, 0,  20u, 12096u, 4u, 256u, 256u, 3072u, 1u, 1u, 1u },
            // ===== 12.2735: DOES A SINGLE DRAW WRITE INTERPOLATED DEPTH CORRECTLY? =====
            // 12.2734's pair arm diverges ONLY in the Z buffer (6 bytes, framebuffer identical),
            // which sends me back to the existing depth arms: `z-slope` sets zwrite=0 and
            // `ztest-geq` uses FLAT per-vertex z. **No arm has ever written INTERPOLATED depth.**
            // This is z-slope with writes enabled and one draw: if it fails, 12.2734's
            // "interaction" is wrong and the defect is in the depth WRITE, visible with a single
            // triangle -- which the pair arm merely made observable by reading it back.
            { "z-write",    {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 1,2,1, 0,
              0x300000u, 0x400000u, 0x500000u, 0 },
            // 12.2734: two overlapping triangles, z-test GEQUAL with depth WRITES on, so the
            // second draw reads what the first wrote. zte=1 ztst=2 zwrite=1.
            { "tri-pair",   {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 1,2,1, 0,
              0x300000u, 0x400000u, 0x500000u, 0,
              // 12.2737: `second` is the 11th field after bFix, `fbw` the 12th. The first cut had
              // twelve initialisers ending in 1u, which set fbw=1 (a 64-px-wide framebuffer) and
              // left second=0 -- so "tri-pair" never drew twice, and 12.2734's headline was wrong.
              0,0,0, 0, 0,0,0,0, 0,   0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 1u },
            // 12.2738: raise the population. If two identical draws are clean, try eight and
            // sixty-four -- the title runs ~1,400 per frame, so two may simply be too few.
            { "tri-x8",     {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 1,2,1, 0,
              0x300000u, 0x400000u, 0x500000u, 0,
              0,0,0, 0, 0,0,0,0, 0,   0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 7u },
            { "tri-x64",    {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 1,2,1, 0,
              0x300000u, 0x400000u, 0x500000u, 0,
              0,0,0, 0, 0,0,0,0, 0,   0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 63u },
            // ===== 12.2746: THE DIVERGING FRAME'S OWN TRIANGLE =====
            // Dumped from the single frame that diverges at TRIMAX=8. Every attribute is copied
            // from [divtri] #0: TRISTRIP, textured, STQ, blended, PSMT8 at tbw=8 with a 512x128
            // surface, z-test GEQUAL with depth writes MASKED -- and **iip=1**.
            // Every textured arm in this suite sets iip=0; the only Gouraud arm is untextured.
            // Gouraud-interpolated vertex colour modulating a texel is therefore UNTESTED, and it
            // is what the failing frame does on every one of its eight triangles.
            { "tex-gouraud", {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 1,1, 1,2,0, 0,
              0x300000u, 0x400000u, 0x500000u, 0,
              0,0,0, 1, 0,1,0,1, 0,  19u, 15072u, 8u, 512u, 128u, 3072u, 1u, 1u },
            // ===== 12.2747: DESIGNATED INITIALISERS, AND THE FAILING FRAME'S BUFFER LAYOUT =====
            // 12.2737 and 12.2740 were both retractions caused by mis-counted positional lists in
            // this table. C++20 lets each element choose its form, so new rows are written with
            // designators and cannot be corrupted by a field appended later.
            { .nm = "tex-layout", .x = {40.f,120.f, 60.f}, .y = {20.f, 40.f,100.f},
              .iip = 1, .tme = 1, .zte = 1, .ztst = 2, .zwrite = 0,
              .z0 = 0x300000u, .z1 = 0x400000u, .z2 = 0x500000u,
              .abe = 1, .bA = 0, .bB = 1, .bC = 0, .bD = 1,
              .texPsm = 19u, .tbp = 15072u, .tbw = 8u, .tw = 512u, .th = 128u, .cbp = 3072u,
              .stq = 1u, .tcc = 1u, .fbw = 9u, .fbpOv = 187u, .zbpOv = 0u },
            // ===== 12.2750: THE CLIPPING PAIR, COPIED FROM THE CAPTURED FRAME =====
            // 12.2749: of five identical-attribute triangles, the four that stay inside or cross
            // the LEFT scissor edge are clean and the one that crosses the RIGHT edge diverges.
            // These two are that comparison, at the frame's own scissor (575x415) and layout:
            //   clipR  x 291..771  crosses the right edge   -- the predicted failure
            //   clipL  x -190..291 crosses the left edge    -- the control, predicted clean
            { .nm = "tex-clipR", .x = {291.f,771.f,291.f}, .y = {221.f,221.f,461.f},
              .iip = 1, .tme = 1, .zte = 1, .ztst = 2, .zwrite = 0,
              .z0 = 0x300000u, .z1 = 0x400000u, .z2 = 0x500000u,
              .abe = 1, .bA = 0, .bB = 1, .bC = 0, .bD = 1,
              .texPsm = 19u, .tbp = 14560u, .tbw = 8u, .tw = 512u, .th = 256u, .cbp = 3072u,
              .stq = 1u, .tcc = 1u, .fbw = 9u, .fbpOv = 187u, .zbpOv = 0u,
              .scisX1 = 575u, .scisY1 = 415u },
            { .nm = "tex-clipL", .x = {-190.f,291.f,-190.f}, .y = {221.f,221.f,461.f},
              .iip = 1, .tme = 1, .zte = 1, .ztst = 2, .zwrite = 0,
              .z0 = 0x300000u, .z1 = 0x400000u, .z2 = 0x500000u,
              .abe = 1, .bA = 0, .bB = 1, .bC = 0, .bD = 1,
              .texPsm = 19u, .tbp = 14560u, .tbw = 8u, .tw = 512u, .th = 256u, .cbp = 3072u,
              .stq = 1u, .tcc = 1u, .fbw = 9u, .fbpOv = 187u, .zbpOv = 0u,
              .scisX1 = 575u, .scisY1 = 415u },
            // 12.2753: all three captured triangles, in order -- the minimal reproduction.
            { .nm = "cap-234", .x = {0.f,0.f,0.f}, .y = {0.f,0.f,0.f},
              .iip = 1, .tme = 1, .zte = 1, .ztst = 2, .zwrite = 0,
              .abe = 1, .bA = 0, .bB = 1, .bC = 0, .bD = 1,
              .texPsm = 19u, .tbp = 14560u, .tbw = 8u, .tw = 512u, .th = 256u, .cbp = 3072u,
              .stq = 1u, .tcc = 1u, .ofs = 1u, .live = 4u, .second = 2u,
              .fbw = 9u, .fbpOv = 187u, .zbpOv = 0u, .scisX1 = 575u, .scisY1 = 415u },
            // 12.2751: the captured pair. Same attributes; only the payload distinguishes them.
            { .nm = "cap-tri4", .x = {0.f,0.f,0.f}, .y = {0.f,0.f,0.f},
              .iip = 1, .tme = 1, .zte = 1, .ztst = 2, .zwrite = 0,
              .abe = 1, .bA = 0, .bB = 1, .bC = 0, .bD = 1,
              .texPsm = 19u, .tbp = 14560u, .tbw = 8u, .tw = 512u, .th = 256u, .cbp = 3072u,
              .stq = 1u, .tcc = 1u, .ofs = 1u, .live = 2u,
              .fbw = 9u, .fbpOv = 187u, .zbpOv = 0u, .scisX1 = 575u, .scisY1 = 415u },
            { .nm = "cap-tri3", .x = {0.f,0.f,0.f}, .y = {0.f,0.f,0.f},
              .iip = 1, .tme = 1, .zte = 1, .ztst = 2, .zwrite = 0,
              .abe = 1, .bA = 0, .bB = 1, .bC = 0, .bD = 1,
              .texPsm = 19u, .tbp = 14560u, .tbw = 8u, .tw = 512u, .th = 256u, .cbp = 3072u,
              .stq = 1u, .tcc = 1u, .ofs = 1u, .live = 3u,
              .fbw = 9u, .fbpOv = 187u, .zbpOv = 0u, .scisX1 = 575u, .scisY1 = 415u },
            // 12.2739: sprite between every pair of triangles -- the seam a frame has and no arm has.
            { "seam-x8",    {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,0, 1,2,1, 0,
              0x300000u, 0x400000u, 0x500000u, 0,
              // 12.2740: second=7, interleave=1, fbw defaulted. The first cut had THIRTEEN
              // initialisers -- second=7, interleave=0, fbw=1 -- so this arm never drew a sprite
              // and ran a 64-px framebuffer, reproducing 12.2734's artefact at the same address.
              0,0,0, 0, 0,0,0,0, 0,   0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u, 7u, 1u },
            { "tex-pair",   {40.f,120.f, 60.f}, {20.f, 40.f,100.f}, 0,1, 1,2,1, 0,
              0x300000u, 0x400000u, 0x500000u, 0,
              0,0,0, 1, 0,1,0,1, 0,  19u, 2048u, 1u, 64u, 64u, 3072u, 1u, 1u, 0u, 0u, 1u },
            // 12.2719: captured from the title at [trivtx] #20000 -- coordinates, STQ, colour and
            // depth verbatim. If this fails, the title's divergence is a fixture.
            { "tex-live",   {2050.43f,2213.93f,2229.68f}, {1902.56f,2088.75f,1920.37f},
              0,1, 0,0,0, 0, 0,0,0, 0,
              0,0,0, 1, 0,1,0,1, 0,  20u, 12096u, 4u, 256u, 256u, 3072u, 1u, 1u, 1u, 1u, 9u },
        };

        // ===== 12.2753: THE THREE CAPTURED TRIANGLES =====
        // 12.2752 reduced the title's divergence to exactly #2, #3, #4 of one frame -- #3+#4 alone
        // is clean, and the frame's sprites and transfers are innocent. These are their vertices
        // as [divtri] printed them. `live = 4` draws all three, in order, on both sides.
        struct CapTri { float x[3], y[3], s[3], t[3]; };
        static const CapTri kCap[3] = {
            { {1570.38f,1570.38f,2050.69f}, {2061.12f,2301.56f,2061.12f},
              {0.001180f,0.001180f,0.002586f}, {0.000004f,0.001405f,0.000004f} },   // #2
            { {1570.38f,2050.69f,2050.69f}, {2301.56f,2061.12f,2301.56f},
              {0.001180f,0.002586f,0.002586f}, {0.001405f,0.000004f,0.001405f} },   // #3
            { {2050.69f,2050.69f,2531.06f}, {2061.12f,2301.56f,2061.12f},
              {0.001180f,0.001180f,0.002586f}, {0.000004f,0.001405f,0.000004f} },   // #4
        };
        auto applyCap = [&](GSPrimitiveBatch &bb, int idx) {
            for (int i = 0; i < 3; ++i)
            {
                bb.vertices[i].x = kCap[idx].x[i];  bb.vertices[i].y = kCap[idx].y[i];
                bb.vertices[i].s = kCap[idx].s[i];  bb.vertices[i].t = kCap[idx].t[i];
                bb.vertices[i].z = 963159.0;        bb.vertices[i].q = 0.001409f;
                bb.vertices[i].r = 0u; bb.vertices[i].g = 0u;
                bb.vertices[i].b = 0u; bb.vertices[i].a = 0u;
            }
        };
        // 12.2719: the captured arm is not yet a faithful reproduction -- it is refused by
        // 12.2716's own alias test, which the live batch is not. Until the fixture matches its
        // source it must not sit in the default suite reporting FAIL for the wrong reason.
        static const bool s_triLive = [] {
            const char *e = std::getenv("PS2X_TRILIVE");
            return e != nullptr && e[0] != '0';
        }();
        for (const VkTriArm &a : kTri)
        {
            if (a.live == 1u && !s_triLive) continue;   // 12.2751: only 12.2719's row is gated
            // 12.2740: PS2X_ARMONLY=<name> runs a single triangle arm. 12.2739 found two arms with
            // an identical first draw producing different results, which can only mean the shared
            // singleton backend carries state between them -- so every arm's verdict is currently
            // conditional on the arms before it. This makes isolation testable.
            {
                static const char *s_only = std::getenv("PS2X_ARMONLY");
                if (s_only != nullptr && s_only[0] != 0 && std::strcmp(s_only, a.nm) != 0) continue;
            }
            GSPrimitiveBatch b{};
            b.vertexCount = 3;
            b.state.prim.type = GS_PRIM_TRIANGLE;
            b.state.prim.iip = (a.iip != 0u);
            b.state.prim.tme = (a.tme != 0u);
            b.state.prim.fst = (a.stq == 0u);
            b.state.prim.abe = (a.abe != 0u);
            b.state.prim.fge = false;
            b.state.colclamp = 1u;         // 12.2582: the struct default of 0 is dead in production
            b.state.context.frame.fbp = a.fbpOv;   // 12.2747
            b.state.context.frame.fbw = (a.fbw != 0u) ? a.fbw : 10u;
            b.state.context.frame.psm = 0u;
            b.state.context.frame.fbmsk = 0u;
            b.state.context.scissor.x0 = 0u;   b.state.context.scissor.y0 = 0u;
            b.state.context.scissor.x1 = (a.scisX1 != 0u) ? a.scisX1 : 639u;   // 12.2750
            b.state.context.scissor.y1 = (a.scisY1 != 0u) ? a.scisY1 : 447u;
            b.state.context.zbuf.zbp = (a.zbpOv != 0u || a.fbpOv != 0u)
                                       ? a.zbpOv : 160u;   // 12.2747; default clear of the frame
            b.state.context.zbuf.psm = 49u;
            b.state.context.zbuf.zmask = (a.zwrite == 0u);
            b.state.context.test = (uint64_t)(a.ate & 1u)
                                 | (uint64_t)(a.atst & 7u) << 1
                                 | (uint64_t)(a.aref & 0xFFu) << 4
                                 | (uint64_t)(a.zte & 1u) << 16
                                 | (uint64_t)(a.ztst & 3u) << 17;
            b.state.context.alpha = (uint64_t)(a.bA & 3u)
                                  | (uint64_t)(a.bB & 3u) << 2
                                  | (uint64_t)(a.bC & 3u) << 4
                                  | (uint64_t)(a.bD & 3u) << 6
                                  | (uint64_t)(a.bFix & 0xFFu) << 32;
            b.state.context.fba = 0u;
            // 12.2715: texture state. tfx=MODULATE and wms/wmt=REPEAT keep the arm inside the
            // eligibility filter; anything else would be refused and report nothing.
            if (a.tme != 0u)
            {
                b.state.context.tex0.tbp0 = a.tbp;
                b.state.context.tex0.tbw  = a.tbw;
                b.state.context.tex0.psm  = a.texPsm;
                b.state.context.tex0.tfx  = 0u;
                b.state.context.tex0.tcc  = a.tcc;
                b.state.context.tex0.cbp  = a.cbp;
                b.state.context.tex0.csm  = 0u;
                b.state.context.tex0.cpsm = 0u;
                b.state.context.tex0.csa  = 0u;
                b.state.textureWidth  = a.tw;
                b.state.textureHeight = a.th;
                b.state.context.clamp = 0ull;   // REPEAT/REPEAT
            }
            // 12.2718: the title's own offset, applied to both the context and the vertices so
            // the triangle lands on the SAME pixels as its offset-0 twin.
            const float ofsPx = (a.ofs != 0u) ? 1760.0f : 0.0f;
            const float ofsPy = (a.ofs != 0u) ? 1840.0f : 0.0f;
            if (a.ofs != 0u)
            {
                b.state.context.xyoffset.ofx = 28160u;
                b.state.context.xyoffset.ofy = 29440u;
            }
            const uint32_t zv[3] = { a.z0 ? a.z0 : 0x400000u,
                                     a.z1 ? a.z1 : 0x400000u,
                                     a.z2 ? a.z2 : 0x400000u };
            for (int i = 0; i < 3; ++i)
            {
                b.vertices[i].x = a.x[i] + ofsPx;
                b.vertices[i].y = a.y[i] + ofsPy;
                b.vertices[i].z = (double)zv[i];
                b.vertices[i].q = 1.0f;
            }
            if (a.live == 2u || a.live == 3u)
            {
                // ===== 12.2751: THE CAPTURED PAYLOAD, VERBATIM =====
                // 12.2750: copying a primitive's ATTRIBUTES is not capturing it. These are the
                // exact vertices [divtri] printed for the diverging frame -- x/y in offset
                // coordinates, z, s/t/q and colour, transcribed digit for digit.
                //   live=2  -> #4, the primitive that introduces the divergence
                //   live=3  -> #3, its clean predecessor in the same strip
                // Their s/q spans 0.8375..1.835, so u reaches 940 on a 512-wide texture and WRAPS.
                // No constructed arm has ever done that.
                static const float k4x[3] = { 2050.69f, 2050.69f, 2531.06f };
                static const float k4y[3] = { 2061.12f, 2301.56f, 2061.12f };
                static const float k4s[3] = { 0.001180f, 0.001180f, 0.002586f };
                static const float k4t[3] = { 0.000004f, 0.001405f, 0.000004f };
                static const float k3x[3] = { 1570.38f, 2050.69f, 2050.69f };
                static const float k3y[3] = { 2301.56f, 2061.12f, 2301.56f };
                static const float k3s[3] = { 0.001180f, 0.002586f, 0.002586f };
                static const float k3t[3] = { 0.001405f, 0.000004f, 0.001405f };
                const bool four = (a.live == 2u);
                for (int i = 0; i < 3; ++i)
                {
                    b.vertices[i].x = four ? k4x[i] : k3x[i];
                    b.vertices[i].y = four ? k4y[i] : k3y[i];
                    b.vertices[i].z = 963159.0;
                    b.vertices[i].s = four ? k4s[i] : k3s[i];
                    b.vertices[i].t = four ? k4t[i] : k3t[i];
                    b.vertices[i].q = 0.001409f;
                    b.vertices[i].r = 0u; b.vertices[i].g = 0u;
                    b.vertices[i].b = 0u; b.vertices[i].a = 0u;
                }
            }
            else if (a.live != 0u)
            {
                // 12.2719: the captured payload. q is NOT 1, so `is * (1/iq) * tw` is a real
                // perspective divide rather than the identity every other STQ arm performs.
                static const float ls[3] = { 0.000457f, 0.000914f, 0.000914f };
                static const float lt[3] = { 0.000004f, 0.000686f, 0.000004f };
                static const float lq[3] = { 0.001372f, 0.001372f, 0.001372f };
                for (int i = 0; i < 3; ++i)
                {
                    b.vertices[i].s = ls[i];
                    b.vertices[i].t = lt[i];
                    b.vertices[i].q = lq[i];
                    b.vertices[i].z = 938285.0;
                    b.vertices[i].r = 0x6Eu; b.vertices[i].g = 0x6Eu;
                    b.vertices[i].b = 0x6Eu; b.vertices[i].a = 0x00u;
                }
            }
            else if (a.tme != 0u)
            {
                // Corners of the texture, so the sample walks the whole surface rather than one
                // texel -- a single-texel arm would agree for the wrong reason.
                const float su[3] = { 0.0f, 1.0f, 0.0f };
                const float sv[3] = { 0.0f, 0.0f, 1.0f };
                for (int i = 0; i < 3; ++i)
                {
                    if (a.stq != 0u)
                    {
                        // ===== 12.2720: A q THAT ACTUALLY DIVIDES =====
                        // 12.2719: every STQ arm set q = 1.0, making `is * (1/iq) * tw` an
                        // identity -- so these arms took the FST=0 branch without ever exercising
                        // the perspective divide, and would pass for any implementation of it.
                        // q varies per vertex here, and s/t are PRE-MULTIPLIED by it so the
                        // sampled coordinate is still the intended corner: texcoord = s/q.
                        // ===== 12.2731: KEEP THE DIVIDE, LOSE THE EXACT BOUNDARY =====
                        // 12.2730: with q = {0.5, 1, 2} and texcoords 0..1, `u = texcoord*64`
                        // passes through EXACTLY 32.0, and the CPU and GPU -- agreeing to within
                        // one ULP -- truncate it to texel 31 and 32. That is a property of the
                        // comparison, not of either renderer, and no byte-exact criterion can
                        // survive it. Perturbing q and the texcoord span off round values keeps
                        // the perspective divide fully exercised (q still varies 3.9x across the
                        // triangle) while making an exact-integer landing vanishingly unlikely.
                        // The criterion stays byte-exact; only the ill-posed tie-break goes.
                        static const float qv[3] = { 0.5137f, 1.0f, 1.9731f };
                        static const float k = 0.9137f;   // span 0..0.9137 of the texture
                        b.vertices[i].q = qv[i];
                        b.vertices[i].s = su[i] * k * qv[i];
                        b.vertices[i].t = sv[i] * k * qv[i];
                    }
                    else
                    {   // FST: the 12.4 fixed-point UV registers
                        b.vertices[i].u = (uint16_t)(su[i] * (float)(a.tw - 1u) * 16.0f);
                        b.vertices[i].v = (uint16_t)(sv[i] * (float)(a.th - 1u) * 16.0f);
                    }
                }
            }
            // Distinct per-vertex colours: with iip=1 they interpolate, with iip=0 the LAST vertex
            // flat-shades the whole triangle. Identical colours would make the pair vacuous.
            // 12.2606: per-vertex ALPHA must vary too. With a constant 0x80 the interpolated alpha
            // is flat, so an alpha test is all-or-nothing and cannot discriminate per pixel --
            // ate-less rejected every pixel and reported VACUOUS. 0x20/0x80/0xE0 straddles an
            // AREF of 0x60, and it also makes the source-alpha blend vary across the triangle.
            // Same trap 12.2582 recorded on the sprite side, met again from the other direction.
            b.vertices[0].r = 0xF0u; b.vertices[0].g = 0x10u; b.vertices[0].b = 0x20u; b.vertices[0].a = 0x20u;
            b.vertices[1].r = 0x10u; b.vertices[1].g = 0xF0u; b.vertices[1].b = 0x30u; b.vertices[1].a = 0x80u;
            b.vertices[2].r = 0x20u; b.vertices[2].g = 0x30u; b.vertices[2].b = 0xF0u; b.vertices[2].a = 0xE0u;

            if (a.live == 4u) applyCap(b, 0);          // 12.2753: first draw is #2
            const int elig = GsTriangleEligibility(b);
            if (elig != 0)
            {
                Log("  tri %-11s REFUSED by eligibility: %s", a.nm, GsTriangleRejectName(elig));
                ++fail;
                continue;
            }

            // 12.2605: prepare the depth buffer with a FLAT mid-range draw, so the test arm's
            // interpolated depths straddle it. Done by the CPU reference itself -- no swizzle
            // arithmetic is duplicated to work out where a depth value lands, and both sides start
            // from the same prepared bytes (12.2585's technique).
            std::vector<uint8_t> fixture(seed);
            if (a.prepZ)
            {
                GSPrimitiveBatch pb = b;
                pb.state.context.test = 0u;              // ZTE=0 reads as ALWAYS
                pb.state.context.zbuf.zmask = false;     // write depth
                for (int i = 0; i < 3; ++i) pb.vertices[i].z = (double)0x400000u;
                pb.vertices[0].r = 0x40u; pb.vertices[1].r = 0x40u; pb.vertices[2].r = 0x40u;
                GSCpuBackend::TestDrawPrimitiveLive(fixture.data(), kVramBytes, pb);
            }

            std::vector<uint8_t> want(fixture);
            GSCpuBackend::TestDrawPrimitiveLive(want.data(), kVramBytes, b);
            // 12.2734: the second draw. Same batch, same state -- so with ZTST=GEQUAL and depth
            // writes on, it z-tests against the depth the FIRST draw wrote. Both sides draw twice
            // or neither does, so the comparison stays honest.
            // 12.2737: snapshot BETWEEN the draws. 12.2736 reduced the defect to three checkable
            // statements -- (a) the Z buffers agree after draw 1, (b) draw 2 recomputes the same
            // zc, (c) the compare behaves as read when zc == storedZ -- and only the intermediate
            // states can say which is false.
            std::vector<uint8_t> want1;
            unsigned drewCpu = 1u;
            // 12.2738: each repeat is TRANSLATED, so the draws overlap PARTIALLY rather than
            // exactly. 64 identical draws are byte-exact (this suite), so if an interaction exists
            // it needs triangles that cover different pixels -- which is what a real frame has and
            // what an exact repeat cannot express. The same batch object is shifted for both
            // sides, so the two renderers still receive identical input.
            GSPrimitiveBatch rb = b;
            for (uint32_t r = 0u; r < a.second; ++r)
            {
                if (r == 0u) want1 = want;                       // state after draw 1
                if (a.live == 4u) applyCap(rb, (int)(r + 1u));      // 12.2753
                else for (int vi = 0; vi < 3; ++vi)
                { rb.vertices[vi].x = b.vertices[vi].x + (float)(3 * (r + 1u));
                  rb.vertices[vi].y = b.vertices[vi].y + (float)(2 * (r + 1u)); }
                if (a.interleave != 0u)
                {
                    VkTexArm sa{}; sa.nm = "seam"; sa.x0 = 30; sa.y0 = 30; sa.x1 = 90; sa.y1 = 70;
                    sa.tw = 64; sa.th = 64; sa.psm = 0u;
                    const GSPrimitiveBatch sb = VkMakeTexBatch(sa);
                    GSCpuBackend::TestDrawPrimitiveLive(want.data(), kVramBytes, sb);
                }
                GSCpuBackend::TestDrawPrimitiveLive(want.data(), kVramBytes, rb);
                ++drewCpu;
            }

            g_backend.UploadVram(fixture.data(), 0, kVramBytes);
            g_backend.DispatchTriangle(b);
            std::vector<uint8_t> got1;
            unsigned drewGpu = 1u;
            for (uint32_t r = 0u; r < a.second; ++r)
            {
                if (r == 0u)
                {
                    got1.assign(kVramBytes, 0u);
                    g_backend.ReadBackVram(got1.data(), 0, kVramBytes);   // state after draw 1
                }
                GSPrimitiveBatch gb = b;
                if (a.live == 4u) applyCap(gb, (int)(r + 1u));      // 12.2753
                else for (int vi = 0; vi < 3; ++vi)
                { gb.vertices[vi].x = b.vertices[vi].x + (float)(3 * (r + 1u));
                  gb.vertices[vi].y = b.vertices[vi].y + (float)(2 * (r + 1u)); }
                if (a.interleave != 0u)
                {
                    VkTexArm sa{}; sa.nm = "seam"; sa.x0 = 30; sa.y0 = 30; sa.x1 = 90; sa.y1 = 70;
                    sa.tw = 64; sa.th = 64; sa.psm = 0u;
                    const GSPrimitiveBatch sb = VkMakeTexBatch(sa);
                    (void)g_backend.DispatchSprite(sb);
                }
                g_backend.DispatchTriangle(gb);
                ++drewGpu;
            }
            std::vector<uint8_t> got(kVramBytes, 0u);
            g_backend.ReadBackVram(got.data(), 0, kVramBytes);

            uint32_t diff = 0, firstAt = 0xFFFFFFFFu, refTouched = 0;
            for (uint32_t i = 0; i < kVramBytes; ++i)
            {
                if (want[i] != got[i]) { if (diff == 0) firstAt = i; ++diff; }
                if (want[i] != fixture[i]) ++refTouched;
            }

            if (diff == 0 && refTouched == 0 && a.expectEmpty == 0u)
            {
                Log("  tri %-11s ** VACUOUS ** agrees, but the reference wrote NOTHING", a.nm);
                ++fail;
            }
            else if (diff == 0)
            {
                Log("  tri %-11s PASS  (reference wrote %u bytes%s)", a.nm, refTouched,
                    (a.second != 0u) ? "; MULTI-DRAW" : "");
                if (a.second != 0u && (drewCpu != drewGpu || drewCpu != a.second + 1u))
                    Log("  ** ARM DID NOT DRAW AS DECLARED: cpu=%u gpu=%u expected=%u **",
                        drewCpu, drewGpu, a.second + 1u);
                // 12.2740: the row's own trailing fields, echoed. Twice now a mis-counted
                // initialiser list has put a value in the wrong member and been read as a result
                // (12.2737, and again here). Checking `second` alone did not catch the second
                // occurrence; printing the whole tail does.
                if (a.second != 0u || a.interleave != 0u || a.fbw != 0u)
                    Log("      declared: draws=%u interleave=%u fbw=%u",
                        a.second + 1u, a.interleave, (a.fbw != 0u) ? a.fbw : 10u);
                refHash.emplace_back(a.nm, hashOf(want));
                ++pass;
            }
            else
            {
                Log("  tri %-11s FAIL  %u of %u differ, first at %u (want 0x%02X, got 0x%02X;"
                    " reference wrote %u)",
                    a.nm, diff, kVramBytes, firstAt, want[firstAt], got[firstAt], refTouched);
                // ===== 12.2728: DUMP THE ARM'S BUFFERS, NOT JUST ITS COUNT =====
                // 12.2726 dumped the TITLE's two frames and identified its defect's shape in one
                // diff. The arms have only ever reported a count and one byte -- and 12.2727 found
                // that byte (`want 0x5F, got 0x14`) rules out the rounding story the title's dump
                // supports, i.e. the two are different faults. The arm is the fixture I control,
                // so it is the one worth dumping.
                {
                    static bool s_armDumped = false;
                    if (!s_armDumped)
                    {
                        s_armDumped = true;
                        auto dump = [&](const char *nm, const std::vector<uint8_t> &buf) {
                            if (FILE *f = std::fopen(nm, "wb"))
                            { std::fwrite(buf.data(), 1, kVramBytes, f); std::fclose(f); }
                        };
                        dump("armshot_want.bin", want);
                        dump("armshot_got.bin", got);
                        Log("  [armshot] second=%u want1=%zu got1=%zu",
                            a.second, want1.size(), got1.size());
                        if (!want1.empty()) dump("armshot_want1.bin", want1);   // 12.2737
                        if (!got1.empty())  dump("armshot_got1.bin", got1);
                        Log("  [armshot] wrote armshot_want.bin / armshot_got.bin for '%s'", a.nm);
                    }
                }
                ++fail;
            }
        }
    }

    // 12.2603: count validation errors too. Without this the suite reported SELFTEST PASS while
    // the layer was printing a Float64 capability ERROR -- arms agreeing with the CPU says nothing
    // about whether the API was used legally, and those are different questions.
    const unsigned long long valMine = g_valErrors - g_backend.BaselineErrors();
    Log("PHASE 2 sprite vs CPU reference: %d PASS, %d FAIL, %d non-discriminating pair(s),"
        " %llu validation error(s)", pass, fail, collisions, valMine);
    return fail == 0 && collisions == 0 && valMine == 0ull;
}

IGpuGsBackend *CreateVulkanGsBackend()
{
    return &g_backend;
}

// Mirrors GlSpriteDispatch's contract exactly, so the replay/live loop can call either backend
// through one shape. The backend is a singleton, so the pointer is checked rather than cast.
int VkSpriteDispatch(IGpuGsBackend *backend, const GSPrimitiveBatch &batch)
{
    if (backend != &g_backend) return kGlSprRefused;
    return g_backend.DispatchSprite(batch);
}

// 12.2607: the triangle twin, same tri-state contract. 12.2597 measured CPU tri-strip
// rasterisation at 15.65 of a 15.93 ms frame, so this is the call that removes the largest single
// cost in the port -- provided the kernel is right, which 12.2606's 43 arms establish.
int VkTriangleDispatch(IGpuGsBackend *backend, const GSPrimitiveBatch &batch)
{
    if (backend != &g_backend) return kGlSprRefused;
    return g_backend.DispatchTriangle(batch);
}

void VkGsSpriteCounters(unsigned long long &dispatched, unsigned long long &refused,
                        unsigned long long &noWork, unsigned long long &aliased)
{
    g_backend.Counters(dispatched, refused, noWork, aliased);
}

// PS2X_VKPHASE0=1 runs both halves and reports. Deliberately a separate entry point rather than
// something Initialise does implicitly: a self-test that runs on every boot is a self-test nobody
// reads.
bool VkGsPhase0SelfTest()
{
    GpuGsCaps caps{};
    if (!g_backend.Initialise(nullptr, caps)) return false;
    const bool audible = g_backend.ValidationChannelSpeaks();
    const bool a = g_backend.Phase0aMemoryRoundTrip();
    const bool b = g_backend.Phase0bComputeDispatch();
    const unsigned long long mine = g_valErrors - g_backend.BaselineErrors();
    std::fprintf(stderr,
                 "[vkgs] PHASE 0: 0a %s, 0b %s | validation %s | %llu error(s) from THIS backend "
                 "(%llu more from the loader/layers before it started)%c",
                 a ? "PASS" : "FAIL", b ? "PASS" : "FAIL",
                 audible ? "AUDIBLE" : "NOT PROVEN", mine, g_backend.BaselineErrors(), 10);
    std::fflush(stderr);
    // A validation error raised by OUR work fails Phase 0 -- the plumbing is small enough that
    // there is no such thing as an acceptable one. Foreign errors are reported, never inherited.
    return a && b && (mine == 0ull);
}

} // namespace ps2x::gs

#else  // !PS2X_HAVE_VULKAN

namespace ps2x::gs
{
IGpuGsBackend *CreateVulkanGsBackend()
{
    std::fprintf(stderr,
                 "[vkgs] REFUSING: this binary was built without Vulkan headers "
                 "(PS2X_HAVE_VULKAN undefined). Install the Vulkan SDK and re-run cmake.%c", 10);
    std::fflush(stderr);
    return nullptr;
}
bool VkGsPhase0SelfTest() { return false; }
bool VkGsCompileSpriteKernel() { return false; }
bool VkGsSpritePhase2() { return false; }
bool VkGsSaturationBench() { return false; }
bool VkGsCompileTriangleKernel() { return false; }
int VkSpriteDispatch(IGpuGsBackend *, const GSPrimitiveBatch &) { return 0; }
int VkTriangleDispatch(IGpuGsBackend *, const GSPrimitiveBatch &) { return 0; }
void VkGsSpriteCounters(unsigned long long &d, unsigned long long &r, unsigned long long &n,
                        unsigned long long &a) { d = r = n = a = 0ull; }
} // namespace ps2x::gs

#endif // PS2X_HAVE_VULKAN
