#include "runtime/gfx_thread.h"
#include "runtime/pace.h"
#include "runtime/savestate_io.h"
#include <vector>
#include "raylib.h"
#include "rlgl.h"
namespace ps2x { namespace gs { void GsBandEquivalenceTest();   // 12.2488
                                bool GlGsSelfTestSwizzle(uint32_t, uint32_t, uint32_t, uint32_t);
                                bool GlGsSelfTestIndexed(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
                                bool GlGsSelfTestClut(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
                                bool GlGsSelfTestBilinear(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
                                bool GlGsSelfTestFragment(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t,
                                                          uint32_t, uint32_t, uint32_t, uint32_t,
                                                          uint32_t, uint32_t, uint32_t, uint32_t,
                                                          uint32_t, uint32_t, uint32_t, uint32_t,
                                                          uint32_t, uint32_t, uint32_t, uint32_t,
                                                          uint32_t);
                                bool GlGsSelfTestRaster(uint32_t, uint32_t, uint32_t, uint32_t);
                                bool GlGsSelfTestSprite();
                                bool GlGsSelfTestSpriteTex();
                                bool GlGsSelfTestSpriteBind2();
                                bool GlGsSelfTestTriangle(); } }
#include <cstdlib>
#include <cstdio>
#include "raylib.h"
#include "runtime/player_menu.h"
#include "ps2_runtime.h"
#include "runtime/player_buttons.h"
#include "runtime/player_away.h"
#include "runtime/player_window.h"
#include "ps2_log.h"
#include "ps2_stubs.h"
#include "ps2_syscalls.h"
#include "game_overrides.h"
#include "ps2_runtime_macros.h"
#include "runtime/gs/gs_frontend.h"
#include "runtime/ee_scheduler.h"
#include "ThreadNaming.h"
#include "Kernel/Stubs/Audio.h"
#include "Kernel/Stubs/GS.h"
#include "Kernel/Stubs/MPEG.h"
#include "ps2_host_backend.h"
#include "ps2_iop_host.h"
#include "ps2x/iop/iop_subsystem.h"

extern bool g_vu1Resumed;                                       // vu/vu1_native_run.cpp
extern uint32_t g_ps2VuRandom; // vu/vu0_native_run.cpp
uint64_t ps2WaitVBlank(uint64_t seen, int maxMs); // Kernel/EeScheduler.cpp

#include <iostream>
#include <fstream>
#include <algorithm>
#include <array>
#include <cctype>
#include <cstring>
#include <limits>
#include <chrono>
int playerSetting(const char *name, int otherwise);     // player_menu.cpp
#include <atomic>
#include <thread>
#include <unordered_map>
#include <sstream>

namespace ps2_stubs
{
    void resetSifState();
}

#define ELF_MAGIC 0x464C457F // "\x7FELF" in little endian
#define ET_EXEC 2            // Executable file
#define EM_MIPS 8            // MIPS architecture
#define PT_LOAD 1            // Loadable segment

static constexpr int FB_WIDTH = 640;
static constexpr int FB_HEIGHT = 512;
static constexpr int DEFAULT_DISPLAY_HEIGHT = 448;
static constexpr uint32_t DEFAULT_FB_SIZE = FB_WIDTH * FB_HEIGHT * 4;
static constexpr uint32_t DEFAULT_FB_ADDR = (PS2_RAM_SIZE - DEFAULT_FB_SIZE - 0x10000u);
#if defined(PLATFORM_VITA)
static constexpr int HOST_WINDOW_WIDTH = 960;
static constexpr int HOST_WINDOW_HEIGHT = 544;
#else
static constexpr int HOST_WINDOW_WIDTH = 1280;          // 4:3, like the television picture
static constexpr int HOST_WINDOW_HEIGHT = 960;
#endif
struct ElfHeader
{
    uint32_t magic;
    uint8_t elf_class;
    uint8_t endianness;
    uint8_t version;
    uint8_t os_abi;
    uint8_t abi_version;
    uint8_t padding[7];
    uint16_t type;
    uint16_t machine;
    uint32_t version2;
    uint32_t entry;
    uint32_t phoff;
    uint32_t shoff;
    uint32_t flags;
    uint16_t ehsize;
    uint16_t phentsize;
    uint16_t phnum;
    uint16_t shentsize;
    uint16_t shnum;
    uint16_t shstrndx;
};

struct ProgramHeader
{
    uint32_t type;
    uint32_t offset;
    uint32_t vaddr;
    uint32_t paddr;
    uint32_t filesz;
    uint32_t memsz;
    uint32_t flags;
    uint32_t align;
};

namespace
{
    constexpr uint32_t kGuestHeapDefaultBase = 0x00100000u;
    constexpr uint32_t kGuestHeapDefaultAlignment = 16u;
    constexpr uint32_t kGuestHeapSafetyPad = 0x1000u;
    constexpr uint32_t kGuestHeapHardLimit = 0x01F80000u;
    // The game's main thread has its stack at the very top of memory. Callback stacks used to be handed out from the
    // same address downward: a deep callback overwrote the main thread's return addresses and the game stopped.
    constexpr uint32_t kMainStackReserve = 0x00040000u;
    constexpr uint32_t kCallbackStackTop = PS2_RAM_SIZE - kMainStackReserve;

    constexpr uint32_t COP0_CAUSE_EXCCODE_MASK = 0x0000007Cu;
    constexpr uint32_t COP0_CAUSE_BD = 0x80000000u;
    constexpr uint32_t COP0_STATUS_EXL = 0x00000002u;
    constexpr uint32_t COP0_STATUS_BEV = 0x00400000u;
    constexpr uint32_t EXCEPTION_VECTOR_GENERAL = 0x80000080u;
    constexpr uint32_t EXCEPTION_VECTOR_TLB_REFILL = 0x80000000u;
    constexpr uint32_t EXCEPTION_VECTOR_BOOT = 0xBFC00200u;

    struct DispatchHistory
    {
        std::array<uint32_t, 64> pcs{};
        uint32_t next = 0u;
        bool wrapped = false;
    };

    thread_local DispatchHistory g_dispatchHistory;

    bool computeFileCrc32(const std::string &path, uint32_t &crcOut)
    {
        std::ifstream file(path, std::ios::binary);
        if (!file.is_open())
        {
            return false;
        }

        static const std::array<uint32_t, 256> table = []
        {
            std::array<uint32_t, 256> values{};
            for (uint32_t i = 0; i < values.size(); ++i)
            {
                uint32_t value = i;
                for (uint32_t bit = 0; bit < 8; ++bit)
                {
                    value = (value & 1u) ? (0xEDB88320u ^ (value >> 1u)) : (value >> 1u);
                }
                values[i] = value;
            }
            return values;
        }();

        uint32_t crc = 0xFFFFFFFFu;
        std::array<uint8_t, 16 * 1024> buffer{};
        while (file.good())
        {
            file.read(reinterpret_cast<char *>(buffer.data()), static_cast<std::streamsize>(buffer.size()));
            const std::streamsize count = file.gcount();
            for (std::streamsize i = 0; i < count; ++i)
            {
                crc = table[(crc ^ buffer[static_cast<size_t>(i)]) & 0xFFu] ^ (crc >> 8u);
            }
        }
        if (file.bad())
        {
            return false;
        }
        crcOut = ~crc;
        return true;
    }

    void pushDispatchPc(uint32_t pc)
    {
        DispatchHistory &h = g_dispatchHistory;
        h.pcs[h.next] = pc;
        h.next = (h.next + 1u) % static_cast<uint32_t>(h.pcs.size());
        if (h.next == 0u)
        {
            h.wrapped = true;
        }
    }

    std::string formatDispatchHistory()
    {
        const DispatchHistory &h = g_dispatchHistory;
        const uint32_t count = h.wrapped ? static_cast<uint32_t>(h.pcs.size()) : h.next;
        if (count == 0u)
        {
            return "(empty)";
        }

        std::ostringstream oss;
        bool first = true;
        for (uint32_t i = 0u; i < count; ++i)
        {
            const uint32_t idx = (h.next + h.pcs.size() - count + i) % static_cast<uint32_t>(h.pcs.size());
            if (!first)
            {
                oss << " -> ";
            }
            first = false;
            oss << "0x" << std::hex << h.pcs[idx];
        }
        return oss.str();
    }

    uint32_t selectExceptionVector(const R5900Context *ctx, bool tlbRefill)
    {
        if (ctx->cop0_status & COP0_STATUS_BEV)
        {
            return EXCEPTION_VECTOR_BOOT;
        }
        return tlbRefill ? EXCEPTION_VECTOR_TLB_REFILL : EXCEPTION_VECTOR_GENERAL;
    }

    void seedVu0IdleSuccess(R5900Context *ctx)
    {
        if (!ctx)
        {
            return;
        }

        ctx->vu0_clip_flags = 0;
        ctx->vu0_clip_flags2 = 0;
        ctx->vu0_mac_flags = 0;
        ctx->vu0_status = 0;
        ctx->vu0_q = 1.0f;
        ctx->vu0_r = _mm_castsi128_ps(_mm_set1_epi32(0x3F800000));
        ctx->vu0_vpu_stat = 0;
        ctx->vu0_vpu_stat2 = 0;
    }

    void copyVu0ContextToState(const R5900Context *ctx, VU1State &state)
    {
        std::memset(&state, 0, sizeof(state));

        for (uint32_t i = 0; i < 32u; ++i)
        {
            _mm_storeu_ps(state.vf[i], ctx->vu0_vf[i]);
        }
        for (uint32_t i = 0; i < 16u; ++i)
        {
            state.vi[i] = static_cast<int16_t>(ctx->vi[i]);
        }

        _mm_storeu_ps(state.acc, ctx->vu0_acc);
        state.q = ctx->vu0_q;
        state.p = ctx->vu0_p;
        state.i = ctx->vu0_i;
        state.r = g_ps2VuRandom;
        state.pc = ctx->vu0_pc;
        state.mac = ctx->vu0_mac_flags;
        state.clip = ctx->vu0_clip_flags;
        state.status = ctx->vu0_status;
        state.itop = ctx->vu0_itop;
        state.dBitEnabled = (ctx->vu0_fbrst & (1u << 2)) != 0u;
        state.tBitEnabled = (ctx->vu0_fbrst & (1u << 3)) != 0u;

        state.vf[0][0] = 0.0f;
        state.vf[0][1] = 0.0f;
        state.vf[0][2] = 0.0f;
        state.vf[0][3] = 1.0f;
        state.vi[0] = 0;
    }

    void copyVu0StateToContext(const VU1State &state, R5900Context *ctx)
    {
        for (uint32_t i = 0; i < 32u; ++i)
        {
            ctx->vu0_vf[i] = _mm_loadu_ps(state.vf[i]);
        }
        for (uint32_t i = 0; i < 16u; ++i)
        {
            ctx->vi[i] = static_cast<uint16_t>(state.vi[i]);
        }

        ctx->vu0_acc = _mm_loadu_ps(state.acc);
        ctx->vu0_q = state.q;
        ctx->vu0_p = state.p;
        ctx->vu0_i = state.i;
        g_ps2VuRandom = 0x3F800000u | (state.r & 0x7FFFFFu);
        ctx->vu0_mac_flags = state.mac;
        ctx->vu0_clip_flags = state.clip;
        ctx->vu0_clip_flags2 = state.clip;
        ctx->vu0_status = static_cast<uint16_t>(state.status);
        ctx->vu0_itop = state.itop;
        ctx->vu0_pc = state.pc;
        ctx->vu0_tpc = state.pc;
        ctx->vu0_vpu_stat = (ctx->vu0_vpu_stat & 0xFF00u) | (state.stoppedByD ? (1u << 1) : 0u) | (state.stoppedByT ? (1u << 2) : 0u);
        ctx->vu0_vpu_stat2 = 0;

        ctx->vu0_vf[0] = _mm_set_ps(1.0f, 0.0f, 0.0f, 0.0f);
        ctx->vi[0] = 0;
    }

    void raiseCop0Exception(R5900Context *ctx, uint32_t exceptionCode, bool tlbRefill = false)
    {
        if (ctx->in_delay_slot)
        {
            ctx->cop0_epc = ctx->branch_pc;
            ctx->cop0_cause = (ctx->cop0_cause & ~COP0_CAUSE_EXCCODE_MASK) |
                              ((exceptionCode << 2) & COP0_CAUSE_EXCCODE_MASK) |
                              COP0_CAUSE_BD;
        }
        else
        {
            ctx->cop0_epc = ctx->pc;
            ctx->cop0_cause = (ctx->cop0_cause & ~(COP0_CAUSE_EXCCODE_MASK | COP0_CAUSE_BD)) |
                              ((exceptionCode << 2) & COP0_CAUSE_EXCCODE_MASK);
        }

        ctx->cop0_status |= COP0_STATUS_EXL;
        ctx->pc = selectExceptionVector(ctx, tlbRefill);
        ctx->in_delay_slot = false;
    }

    std::filesystem::path normalizeAbsolutePath(const std::filesystem::path &path)
    {
        if (path.empty())
        {
            return {};
        }

#if defined(PLATFORM_VITA)
        const std::string generic = path.generic_string();
        const std::size_t colon = generic.find(':');
        if (colon != std::string::npos && colon != 0u)
        {
            const std::size_t slash = generic.find_first_of("/\\");
            if (slash == std::string::npos || colon < slash)
            {
                return path.lexically_normal();
            }
        }
#endif

        std::error_code ec;
        const std::filesystem::path absolute = std::filesystem::absolute(path, ec);
        if (ec)
        {
            return path.lexically_normal();
        }
        return absolute.lexically_normal();
    }

    PS2Runtime::IoPaths &runtimeIoPaths()
    {
        static PS2Runtime::IoPaths paths = []()
        {
            PS2Runtime::IoPaths defaults;
            std::error_code ec;
            const std::filesystem::path cwd = std::filesystem::current_path(ec);
            defaults.elfDirectory = ec ? std::filesystem::path(".") : cwd.lexically_normal();
            defaults.hostRoot = defaults.elfDirectory;
            defaults.cdRoot = defaults.elfDirectory;
            defaults.mcRoot = defaults.elfDirectory / "mc0";
            return defaults;
        }();

        return paths;
    }

    std::string readGuestPrintableString(const uint8_t *rdram, uint32_t addr, size_t maxLen)
    {
        std::string out;
        if (!rdram || maxLen == 0)
        {
            return out;
        }

        out.reserve(std::min<size_t>(maxLen, 64));
        for (size_t i = 0; i < maxLen; ++i)
        {
            const char ch = static_cast<char>(rdram[(addr + static_cast<uint32_t>(i)) & PS2_RAM_MASK]);
            if (ch == '\0')
            {
                break;
            }
            if (ch >= 0x20 && ch < 0x7F)
            {
                out.push_back(ch);
            }
            else
            {
                out.push_back('.');
            }
        }
        return out;
    }
}

namespace GSInternal { extern std::atomic<uint64_t> g_vsyncTickMirror; }

void hwWatchTick(const uint8_t *rdram, unsigned present);   // hw_watch.cpp
extern std::atomic<uint64_t> g_vifTracePresent;   // ps2_vif1_interpreter.cpp
static unsigned g_presents = 0u;   // screen refreshes so far
static void UploadFrame(Texture2D &tex, PS2Runtime *rt, uint32_t &outWidth, uint32_t &outHeight, bool cardShows)
{
    static uint64_t s_lastPresentationTick = std::numeric_limits<uint64_t>::max();
    static bool s_hasLatchedInitialFrame = false;
    static uint32_t s_lastDisplayFbp = std::numeric_limits<uint32_t>::max();
    static uint32_t s_lastSourceFbp = std::numeric_limits<uint32_t>::max();
    static bool s_lastPreferred = false;
    static uint32_t s_lastWidth = 0u;
    static uint32_t s_lastHeight = 0u;
    static bool s_hasUploadedFrame = false;
    static std::vector<uint8_t> s_scratch;

    const uint64_t currentTick = rt->eeScheduler().currentVSyncTick(); extern uint64_t ps2VBlankEnds(); const uint64_t ends = ps2VBlankEnds();
    // 12.2235: mirror the TRUE vblank count so [hostfps] can print it beside `presents`.
    // Present is reached only from this loop, and this loop is frame-limited, so presents can
    // lag ticks. Every ms/present figure in 12.2222-12.2233 assumed they are equal.
    GSInternal::g_vsyncTickMirror.store(currentTick, std::memory_order_relaxed);
    extern bool g_cardShows; g_cardShows = cardShows;
    const bool needsLatch = !s_hasLatchedInitialFrame || ends != s_lastPresentationTick || (!cardShows && !s_hasUploadedFrame);     // the last: the menu opens, the game stands still, and we have no picture
    if (needsLatch)
    {
        {
            // PS2X_HANGDUMP=<presents>: when nothing was drawn for that many presents, every thread and the memory, once per hang
            extern std::atomic<unsigned> g_softIdlePresents;
            static const char *s_hang = std::getenv("PS2X_HANGDUMP");
            static unsigned s_all = 0u; ++s_all; { static ps2x::Pace s_pace{"picture"}; s_pace.beat(s_all); } g_presents = s_all; g_vifTracePresent.store(s_all, std::memory_order_relaxed); hwWatchTick(rt->memory().getRDRAM(), s_all); saveStateHostTick(s_all); { extern void testDriverTick(const uint8_t *, unsigned); testDriverTick(rt->memory().getRDRAM(), s_all); }
            static const char *s_at = std::getenv("PS2X_THREADDUMP");   // the same at a chosen present
            if ((s_hang != nullptr && g_softIdlePresents == (unsigned)std::atoi(s_hang)) || (s_at != nullptr && s_all == (unsigned)std::atoi(s_at)))
            {
                const EeKernelSnapshot k = rt->eeScheduler().snapshot();
                std::fprintf(stderr, "[hang] present %u running %d cycle %llu\n", s_all, k.runningThreadId, (unsigned long long)k.eeCycle);
                for (const EeThreadSnapshot &t : k.threads)
                    std::fprintf(stderr, "[hang] thread %d pc %08x entry %08x prio %d status %d wait %d id %d suspend %d wakeups %u\n", t.id, t.pc, t.entry,
                                 t.currentPriority, (int)t.status, (int)t.waitReason, t.waitId, t.suspendCount, t.wakeupCount);
                for (const EeSemaphoreSnapshot &q : k.semaphores)
                    if (q.waiters != 0u) std::fprintf(stderr, "[hang] sema %d count %d max %d waiters %u\n", q.id, q.count, q.maxCount, q.waiters);
                char name[64]; std::snprintf(name, sizeof name, "ram_hang%06u.bin", s_all);
                if (std::FILE *f = std::fopen(name, "wb")) { std::fwrite(rt->memory().getRDRAM(), 1, 32u << 20, f); std::fclose(f); }
                std::fflush(stderr);
            }
            // PS2X_RAMDUMP=<present>[,<present>...]: main memory, then the 16 KiB of VU1 data, to ram_p<n>.bin
            static const char *s_list = std::getenv("PS2X_RAMDUMP"); static unsigned s_n = 0u; ++s_n;
            if (s_list != nullptr)
                for (const char *c = s_list; c != nullptr && *c != 0; c = std::strchr(c, ','), c = c ? c + 1 : nullptr)
                    if ((unsigned)std::atoi(c) == s_n)
                    {
                        char name[64]; std::snprintf(name, sizeof name, "ram_p%06u.bin", s_n);
                        if (std::FILE *f = std::fopen(name, "wb")) { std::fwrite(rt->memory().getRDRAM(), 1, 32u << 20, f); std::fwrite(rt->memory().getVU1Data(), 1, 16384, f); std::fwrite(rt->memory().getVU0Code(), 1, 4096, f); std::fwrite(rt->memory().getVU0Data(), 1, 4096, f); std::fclose(f); }
                        std::fprintf(stderr, "[ramdump] %s\n", name); std::fflush(stderr);
                    }
        }
        rt->gs().latchHostPresentationFrame();
        s_lastPresentationTick = ends;
        s_hasLatchedInitialFrame = true;
        if (cardShows) { s_hasUploadedFrame = false; return; }  // only the next picture is ordered: this one is in the window already (gs_window.cpp)
    }
    else if (cardShows) return;
    else if (s_hasUploadedFrame)
    {
        outWidth = (s_lastWidth != 0u) ? s_lastWidth : FB_WIDTH;
        outHeight = (s_lastHeight != 0u) ? s_lastHeight : DEFAULT_DISPLAY_HEIGHT;
        return;
    }

    s_scratch.clear();
    uint32_t width = 0u;
    uint32_t height = 0u;
    uint32_t displayFbp = 0u;
    uint32_t sourceFbp = 0u;
    bool usedPreferredDisplaySource = false;
    if (!rt->gs().copyLatchedHostPresentationFrame(s_scratch,
                                                   width,
                                                   height,
                                                   &displayFbp,
                                                   &sourceFbp,
                                                   &usedPreferredDisplaySource))
    {
        UnloadTexture(tex); Image blank = GenImageColor(FB_WIDTH, FB_HEIGHT, MAGENTA); tex = LoadTextureFromImage(blank); UnloadImage(blank);
        outWidth = FB_WIDTH;
        outHeight = DEFAULT_DISPLAY_HEIGHT;
        s_lastWidth = outWidth;
        s_lastHeight = outHeight;
        s_hasUploadedFrame = true;
        return;
    }

    PS2_IF_AGRESSIVE_LOGS({
        static uint32_t s_uploadDebugCount = 0u;
        if (s_uploadDebugCount < 128u ||
            displayFbp != s_lastDisplayFbp ||
            sourceFbp != s_lastSourceFbp ||
            usedPreferredDisplaySource != s_lastPreferred ||
            width != s_lastWidth ||
            height != s_lastHeight)
        {
            std::cout << "[frame:upload] idx=" << s_uploadDebugCount
                      << " tick=" << currentTick
                      << " displayFbp=" << displayFbp
                      << " sourceFbp=" << sourceFbp
                      << " size=" << width << "x" << height
                      << " preferred=" << static_cast<uint32_t>(usedPreferredDisplaySource ? 1u : 0u)
                      << std::endl;
        }
        ++s_uploadDebugCount;
    });
    s_lastDisplayFbp = displayFbp;
    s_lastSourceFbp = sourceFbp;
    s_lastPreferred = usedPreferredDisplaySource;
    s_lastWidth = width;
    s_lastHeight = height;

    if (s_scratch.empty() || width == 0u || height == 0u) return;
    if (tex.width != (int)width || tex.height != (int)height)   // the texture is always as large as the picture
    {
        UnloadTexture(tex); Image blank = GenImageColor((int)width, (int)height, BLACK); tex = LoadTextureFromImage(blank); UnloadImage(blank);
        SetTextureFilter(tex, TEXTURE_FILTER_BILINEAR); SetTextureWrap(tex, TEXTURE_WRAP_CLAMP);
    }
    // PS2X_THUMBS=<file>, tests: vertical blank, number and 64 x 36 grey points of every picture, to see at which one a press of a button begins to show
    if (static std::FILE *const s_thumbs = [] { const char *e = std::getenv("PS2X_THUMBS"); return e ? std::fopen(e, "wb") : nullptr; }(); s_thumbs)
    {
        const uint32_t head[2] = {(uint32_t)currentTick, (uint32_t)ends}; std::fwrite(head, 4, 2, s_thumbs); uint8_t small[64 * 36];
        for (uint32_t y = 0; y < 36u; ++y) for (uint32_t x = 0; x < 64u; ++x)
        { unsigned sum = 0, n = 0; for (uint32_t v = y * height / 36u; v < (y + 1u) * height / 36u; v += 4u) for (uint32_t u = x * width / 64u; u < (x + 1u) * width / 64u; u += 4u, ++n) sum += s_scratch[((size_t)v * width + u) * 4u + 1u]; small[y * 64u + x] = (uint8_t)(n ? sum / n : 0u); }
        std::fwrite(small, 1, sizeof small, s_thumbs);
    }
    UpdateTexture(tex, s_scratch.data());
    outWidth = width;
    outHeight = height;
    s_hasUploadedFrame = true;
}

PS2Runtime::PS2Runtime()
{
    m_iopHost = std::make_unique<PS2IopHostAdapter>(*this);
    m_iopSubsystem = std::make_unique<ps2x::iop::IopSubsystem>(*m_iopHost);
    m_eeScheduler = std::make_unique<EeScheduler>(*this);
#if defined(PS2X_IOP_ENABLE_PLUGINS) && PS2X_IOP_ENABLE_PLUGINS && \
    !defined(PLATFORM_VITA) && (defined(_WIN32) || defined(__linux__))
    if (const char *applicationDirectory = GetApplicationDirectory();
        applicationDirectory && applicationDirectory[0] != '\0')
    {
        m_iopSubsystem->setPluginSearchPaths({std::filesystem::path(applicationDirectory) / "iop_plugins"});
    }
#endif

    std::memset(&m_cpuContext, 0, sizeof(m_cpuContext));

    // R0 is always zero in MIPS
    m_cpuContext.r[0] = _mm_set1_epi32(0);
    m_cpuContext.vu0_vf[0] = _mm_set_ps(1.0f, 0.0f, 0.0f, 0.0f);
    m_cpuContext.vu0_q = 1.0f;
    m_cpuContext.vu0_r = _mm_castsi128_ps(_mm_set1_epi32(0x3F800000));

    // COP0 Status.IE (bit 0) must start SET -- see the long note beside
    // `cop0_status` in R5900Context's constructor (ps2_runtime.h).
    //
    // âš  IT MUST BE RE-APPLIED **HERE**, AFTER THE memset ABOVE. R5900Context's
    // constructor sets it, and then `std::memset(&m_cpuContext, 0, sizeof(...))`
    // on the line above wipes the whole context back to zero -- so the constructor's
    // value never survives to the context that actually executes guest code. Setting
    // it only in the header compiled cleanly, changed nothing at runtime, and cost a
    // full ~340-TU rebuild to discover (rule dcxxvi).
    //
    // With IE clear, StartThread (113320) gives up before system call 0x22, so none of the game's threads starts, and the
    // main thread waits forever at 0x1379a0 (Disc_LoadDirectory) for the disc thread.
    m_cpuContext.cop0_status = 0x00000001;

    // Stack pointer (SP) and global pointer (GP) will be set by the loaded ELF

    m_loadedModules.clear();
    m_guestHeapBlocks.clear();
    m_guestHeapBase = kGuestHeapDefaultBase;
    m_guestHeapEnd = kGuestHeapDefaultBase;
    m_guestHeapLimit = std::min(kGuestHeapHardLimit, PS2_RAM_SIZE);
    m_guestHeapSuggestedBase = kGuestHeapDefaultBase;
    m_guestHeapConfigured = false;
    m_asyncCallbackStackFloor = std::min(kGuestHeapHardLimit, PS2_RAM_SIZE);
    m_asyncCallbackStackTop = kCallbackStackTop;
}

void PS2Runtime::setDebugUiCallbacks(DebugUiCallback initCallback,
                                     DebugUiCallback drawCallback,
                                     DebugUiCallback shutdownCallback,
                                     void *userData)
{
    if (m_debugUiInitialized && m_debugUiShutdownCallback)
    {
        m_debugUiShutdownCallback(*this, m_debugUiUserData);
        m_debugUiInitialized = false;
    }

    m_debugUiInitCallback = initCallback;
    m_debugUiDrawCallback = drawCallback;
    m_debugUiShutdownCallback = shutdownCallback;
    m_debugUiUserData = userData;
}

PS2Runtime::~PS2Runtime()
{
    try
    {
        requestStop();
        m_iopSubsystem.reset();
        m_iopHost.reset();
#if defined(PLATFORM_VITA)
        m_audioBackend.stopAll();
        m_audioBackend.setAudioReady(false);
#else
        if (IsAudioDeviceReady())
        {
            CloseAudioDevice();
            m_audioBackend.setAudioReady(false);
        }
#endif
        if (m_debugUiInitialized && m_debugUiShutdownCallback)
        {
            m_debugUiShutdownCallback(*this, m_debugUiUserData);
            m_debugUiInitialized = false;
        }

        if (IsWindowReady())
        {
            CloseWindow();
        }

        m_loadedModules.clear();
    }
    catch (const std::exception &e)
    {
        std::cerr << "[~PS2Runtime] cleanup exception: " << e.what() << std::endl;
    }
    catch (...)
    {
        std::cerr << "[~PS2Runtime] cleanup exception: unknown" << std::endl;
    }
}

void PS2Runtime::setIopPluginSearchPaths(std::vector<std::filesystem::path> paths)
{
    m_iopSubsystem->setPluginSearchPaths(std::move(paths));
}

ps2x::iop::RpcAbi PS2Runtime::selectIopRpcAbi(const ps2x::iop::RpcAbiRequest &request) const
{
    return m_iopSubsystem->selectRpcAbi(request);
}

ps2x::iop::RpcResult PS2Runtime::handleIopRpc(uint8_t *rdram, R5900Context *ctx, ps2x::iop::RpcRequest request)
{
    auto scope = m_iopHost->enterCall(ctx, rdram);
    request.callToken = scope.token();
    return m_iopSubsystem->handleRpc(request);
}

void PS2Runtime::notifyIopSifTransfer(uint8_t *rdram, const ps2x::iop::SifTransfer &transfer)
{
    auto scope = m_iopHost->enterCall(nullptr, rdram);
    m_iopSubsystem->onSifTransfer(transfer);
}

void PS2Runtime::iopFrame(uint8_t *rdram)
{
    auto scope = m_iopHost->enterCall(nullptr, rdram);
    m_iopSubsystem->frame();
}

bool PS2Runtime::ownsIopMemory() const
{
    return m_iopSubsystem->ownsIopMemory();
}

void PS2Runtime::resetIop()
{
    m_iopSubsystem->reset();
}

ps2x::iop::DebugSnapshot PS2Runtime::iopDebugSnapshot() const
{
    return m_iopSubsystem->debugSnapshot();
}

// PS2X_VU1LOG_EACH=<n>: the first n runs of every program instead (finds the rare ones; slow, hashes the code each time).
// PS2X_VU1LOG=<file>: every 7th VU1 run from present PS2X_VU1LOG_FROM on (at most 3000), for checking translated programs offline (vu1check.cpp).
// Record: "VU1R", start pc (~0 = continue), top, itop, code hash, sizeof(VU1State), packet bytes, 0; state and 16 KiB of data
// before; state and data after; packets, each with its size in front. The code goes to vu1code_<hash>.bin.
std::vector<uint8_t> *g_vu1LogPackets = nullptr;
namespace
{
template <class Run> void logVu1Run(VU1Interpreter &vu, const uint8_t *code, const uint8_t *data, uint32_t pc, uint32_t top, uint32_t itop, Run run)
{
    static const char *s_name = std::getenv("PS2X_VU1LOG"); static std::FILE *s_file = s_name ? std::fopen(s_name, "wb") : nullptr;
    static unsigned s_calls = 0u, s_written = 0u; static const unsigned s_from = [] { const char *e = std::getenv("PS2X_VU1LOG_FROM"); return e ? (unsigned)std::atoi(e) : 0u; }();
    static const unsigned s_every = [] { const char *e = std::getenv("PS2X_VU1LOG_EVERY"); return e && std::atoi(e) > 0 ? (unsigned)std::atoi(e) : 7u; }();
    static const unsigned s_each = [] { const char *e = std::getenv("PS2X_VU1LOG_EACH"); return e ? (unsigned)std::atoi(e) : 0u; }(); static std::unordered_map<uint32_t, unsigned> s_seen;
    if (s_file == nullptr || g_presents < s_from || (s_each == 0u && ++s_calls % s_every != 0u) || s_written >= 3000u) { run(); return; }
    uint32_t hash = 2166136261u; for (uint32_t i = 0; i < PS2_VU1_CODE_SIZE; ++i) hash = (hash ^ code[i]) * 16777619u;
    if (s_each != 0u && ++s_seen[hash] > s_each) { run(); return; }
    char name[64]; std::snprintf(name, sizeof name, "vu1code_%08x.bin", hash);
    if (std::FILE *f = std::fopen(name, "rb")) std::fclose(f);
    else if (std::FILE *g = std::fopen(name, "wb")) { std::fwrite(code, 1, PS2_VU1_CODE_SIZE, g); std::fclose(g); }
    const VU1State before = vu.state(); const std::vector<uint8_t> memory(data, data + PS2_VU1_DATA_SIZE); std::vector<uint8_t> packets;
    g_vu1LogPackets = &packets; run(); g_vu1LogPackets = nullptr;
    const uint32_t head[8] = {0x52315556u, pc, top, itop, hash, (uint32_t)sizeof(VU1State), (uint32_t)packets.size(), 0u};
    std::fwrite(head, 1, sizeof head, s_file); std::fwrite(&before, 1, sizeof before, s_file); std::fwrite(memory.data(), 1, memory.size(), s_file);
    std::fwrite(&vu.state(), 1, sizeof(VU1State), s_file); std::fwrite(data, 1, PS2_VU1_DATA_SIZE, s_file); std::fwrite(packets.data(), 1, packets.size(), s_file);
    if (++s_written % 50u == 0u) std::fflush(s_file);
}
}

bool PS2Runtime::syncCoreSubsystems()
{
    uint8_t *const rdram = m_memory.getRDRAM();
    uint8_t *const gsVram = m_memory.getGSVRAM();
    if (!rdram || !gsVram)
    {
        return false;
    }

    if (m_boundRdram == rdram && m_boundGSVram == gsVram)
    {
        return true;
    }

    m_gs.init(gsVram, static_cast<uint32_t>(PS2_GS_VRAM_SIZE), &m_memory.gs());
    m_gifArbiter.setProcessPacketFn([this](const uint8_t *data, uint32_t size)
                                    {
                                        // 12.1836b: this counter must live INSIDE the lambda body. The first draft put
                                        // it between the parameter list and the body, which is not a statement context;
                                        // the TU stopped compiling and every run afterwards silently used a stale exe.
                                        static uint64_t s_n = 0ull;
                                        if ((++s_n % 20000ull) == 1ull)
                                        {
                                            std::fprintf(stderr, "\n[gifsrc] EEGIF packets=%llu",
                                                         (unsigned long long)s_n);
                                            std::fflush(stderr);
                                        }
                                        m_gs.processGIFPacket(data, size);
                                    });
    m_memory.setGifArbiter(&m_gifArbiter);
    ps2x::gfxReadFbrst = [this] { R5900Context *c = m_eeScheduler ? m_eeScheduler->currentContext() : nullptr; return (c ? c : &m_cpuContext)->vu0_fbrst; };
    m_memory.setGsReadCallback([this](uint8_t *dst, uint32_t bytes) { return m_gs.consumeLocalToHostBytes(dst, bytes); });
    m_memory.setVu1MscalCallback([this](uint32_t startPC, uint32_t top, uint32_t itop)
                                 {
                                     const bool own = ps2x::gfxOnThread();          // then the game's context is not ours to touch
                                     R5900Context *cpuContext = m_eeScheduler && !own ? m_eeScheduler->currentContext() : nullptr;
                                     if (!cpuContext)
                                     {
                                         cpuContext = &m_cpuContext;
                                     }
                                     m_vu1.state().dBitEnabled =
                                         ((own ? ps2x::gfxFbrst() : cpuContext->vu0_fbrst) & (1u << 10)) != 0u;
                                     m_vu1.state().tBitEnabled =
                                         ((own ? ps2x::gfxFbrst() : cpuContext->vu0_fbrst) & (1u << 11)) != 0u;
                                     logVu1Run(m_vu1, m_memory.getVU1Code(), m_memory.getVU1Data(), startPC, top, itop, [&] {
                                     m_vu1.execute(m_memory.getVU1Code(), PS2_VU1_CODE_SIZE,
                                                   m_memory.getVU1Data(), PS2_VU1_DATA_SIZE,
                                                   m_gs, &m_memory, startPC, top, itop, 65536); });
                                     if (!own) cpuContext->vu0_vpu_stat =
                                         (cpuContext->vu0_vpu_stat & ~0x0600u) |
                                         (m_vu1.state().stoppedByD ? 0x0200u : 0u) |
                                         (m_vu1.state().stoppedByT ? 0x0400u : 0u); });
    m_memory.setVu1MscntCallback([this](uint32_t top, uint32_t itop)
                                 {
                                     const bool own = ps2x::gfxOnThread();          // then the game's context is not ours to touch
                                     R5900Context *cpuContext = m_eeScheduler && !own ? m_eeScheduler->currentContext() : nullptr;
                                     if (!cpuContext)
                                     {
                                         cpuContext = &m_cpuContext;
                                     }
                                     m_vu1.state().dBitEnabled =
                                         ((own ? ps2x::gfxFbrst() : cpuContext->vu0_fbrst) & (1u << 10)) != 0u;
                                     m_vu1.state().tBitEnabled =
                                         ((own ? ps2x::gfxFbrst() : cpuContext->vu0_fbrst) & (1u << 11)) != 0u;
                                     g_vu1Resumed = true;
                                     logVu1Run(m_vu1, m_memory.getVU1Code(), m_memory.getVU1Data(), ~0u, top, itop, [&] {
                                     m_vu1.resume(m_memory.getVU1Code(), PS2_VU1_CODE_SIZE,
                                                  m_memory.getVU1Data(), PS2_VU1_DATA_SIZE,
                                                  m_gs, &m_memory, top, itop, 65536); });
                                     g_vu1Resumed = false;
                                     if (!own) cpuContext->vu0_vpu_stat =
                                         (cpuContext->vu0_vpu_stat & ~0x0600u) |
                                         (m_vu1.state().stoppedByD ? 0x0200u : 0u) |
                                         (m_vu1.state().stoppedByT ? 0x0400u : 0u); });
    resetIop();
    m_vu0.reset();
    m_vu1.reset();

    m_boundRdram = rdram;
    m_boundGSVram = gsVram;
    return true;
}

bool PS2Runtime::initialize(const char *title)
{
    try
    {
        if (!m_memory.initialize())
        {
            std::cerr << "Failed to initialize PS2 memory" << std::endl;
            return false;
        }

        if (!syncCoreSubsystems())
        {
            std::cerr << "Failed to bind runtime core subsystems" << std::endl;
            return false;
        }
#if defined(PS2X_IOP_ENABLE_PLUGINS) && PS2X_IOP_ENABLE_PLUGINS && \
    !defined(PLATFORM_VITA) && (defined(_WIN32) || defined(__linux__))
        std::string pluginError;
        if (!m_iopSubsystem->loadPlugins(&pluginError))
        {
            std::cerr << "Failed to load IOP plugins: " << pluginError << std::endl;
            return false;
        }
#endif
#if defined(PLATFORM_VITA)
        InitWindow(HOST_WINDOW_WIDTH, HOST_WINDOW_HEIGHT, title); // raylib vita does not support audio
#else
        SetConfigFlags(FLAG_WINDOW_RESIZABLE | (std::getenv("PS2X_HIDDEN") ? FLAG_WINDOW_HIDDEN | FLAG_WINDOW_UNFOCUSED : 0) | (std::getenv("PS2X_ASIDE") ? FLAG_WINDOW_UNFOCUSED | FLAG_WINDOW_HIDDEN : 0));
        int width = HOST_WINDOW_WIDTH, height = HOST_WINDOW_HEIGHT; if (const char *e = std::getenv("PS2X_WINDOW")) std::sscanf(e, "%dx%d", &width, &height);
        InitWindow(width, height, title);
        if (std::getenv("PS2X_ASIDE")) { SetWindowPosition(-9000, 0); ClearWindowState(FLAG_WINDOW_HIDDEN); }      // tests: a real window, beside the screens, without the focus
        SetExitKey(KEY_NULL);                                   // Esc alone would quit at once: it has to be held (see run)
        windowBegin();
        InitAudioDevice();
        m_audioBackend.setAudioReady(IsAudioDeviceReady());
#endif
        // ===== PLAN 12.2235: THE HARNESS CEILING =====
        // Max present/s across ALL 190 logs in runs/logs/ab_sel09 is 54.85 -- never once above ~55,
        // in any configuration including the unstubbed baseline. That is this call: raylib blocks
        // the host loop to 60 fps, and GSCpuBackend::Present (the [hostfps] counter) is reached only
        // from this loop via UploadFrame. So `presents` is min(host loop rate, vsync tick rate), and
        // in fast configurations it measures the LIMITER, not the port. 12.2230's "0.74x real time"
        // and 12.2231's "~18 ms floor = the scheduler sleeping" both read this cap as a result.
        // PS2X_NOFPSCAP=1 removes it, so present/s can exceed 54.85 for the first time.
        {
            const char *e = std::getenv("PS2X_NOFPSCAP");
            if (e == nullptr || e[0] == '0')
                SetTargetFPS(0);   // the loop waits for the game's vertical blank instead (ps2WaitVBlank)
        }

        // ===== PLAN 12.2180 -- PHASE 0 OF THE GPU GS BACKEND: PROVE A COMPUTE DISPATCH RUNS. =====
        // The project was building GRAPHICS_API_OPENGL_33, under which every rlgl compute/SSBO body
        // is a stub: rlLoadComputeShaderProgram returns 0, rlLoadShaderBuffer returns 0, and
        // rlComputeShaderDispatch has NO #else at all -- it is a silent empty function. Compute code
        // LINKS CLEANLY AND RENDERS NOTHING with no diagnostic, which is precisely why this must be
        // observed rather than assumed. OPENGL_VERSION is now forced to 4.3 (ps2xRuntime/CMakeLists),
        // and this dispatches a trivial shader that writes a known pattern into an SSBO and reads it
        // back. If the readback matches, the GPU path is viable; if it does not, nothing downstream
        // of Phase 0 is meaningful.
        {
            static const bool s_gpuProbe = [] {
                const char *e = std::getenv("PS2X_GPUPROBE");
                return e != nullptr && e[0] != '0';
            }();
            // 12.2488: the band equivalence test runs on its OWN knob, not under GPUPROBE, because
            // it needs no GL context -- it is a pure CPU-rasteriser A/B and must be runnable on a
            // machine or a build where the GL probe cannot start.
            {
                static const bool s_bandTest = [] {
                    const char *e = std::getenv("PS2X_BANDTEST");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_bandTest) ps2x::gs::GsBandEquivalenceTest();
            }
            if (s_gpuProbe)
            {
                // rlgl does not re-export raw GL symbols; use its own version query.
                // RL_OPENGL_43 is only reachable when GRAPHICS_API_OPENGL_43 was compiled in,
                // so this line alone distinguishes a real 4.3 context from the silent 3.3 stub.
                std::fprintf(stderr, "[gpuprobe] rlGetVersion()=%d  RL_OPENGL_43=%d%c",
                             rlGetVersion(), (int)RL_OPENGL_43, 10);
                static const char *kCs =
                    "#version 430\n"
                    "layout(local_size_x = 64) in;\n"
                    "layout(std430, binding = 0) buffer Out { uint v[]; };\n"
                    "void main() { uint i = gl_GlobalInvocationID.x;\n"
                    "              v[i] = 0xC0DE0000u | (i & 0xFFFFu); }\n";
                unsigned int prog = rlLoadComputeShaderProgram(rlCompileShader(kCs, RL_COMPUTE_SHADER));
                const unsigned int kN = 256u;
                unsigned int ssbo = rlLoadShaderBuffer(kN * sizeof(unsigned int), nullptr, RL_DYNAMIC_COPY);
                    std::fprintf(stderr, "[gpuprobe] program=%u  ssbo=%u%c", prog, ssbo, 10);
                if (prog != 0u && ssbo != 0u)
                {
                    rlEnableShader(prog);
                    rlBindShaderBuffer(ssbo, 0);
                    rlComputeShaderDispatch(kN / 64u, 1u, 1u);
                    rlDisableShader();
                    std::vector<unsigned int> back(kN, 0u);
                    rlReadShaderBuffer(ssbo, back.data(), kN * sizeof(unsigned int), 0);
                    unsigned int ok = 0u;
                    for (unsigned int i = 0u; i < kN; ++i)
                        if (back[i] == (0xC0DE0000u | (i & 0xFFFFu))) ++ok;
                    std::fprintf(stderr,
                                 "[gpuprobe] dispatch wrote %u/%u words correctly  [%s]  first=0x%08X\n",
                                 ok, kN, (ok == kN) ? "PHASE 0 PASS -- GPU BACKEND IS VIABLE"
                                                    : "PHASE 0 FAIL -- compute is a no-op",
                                 back[0]);
                    rlUnloadShaderBuffer(ssbo);
                    // 12.2181 Phase 2: the CT32 swizzle must be a BIJECTION and must round-trip.
                    // Neither property needs a reference implementation, which is why it is the
                    // first real milestone (12.2179: the CPU path is not a correctness oracle).
                    ps2x::gs::GlGsSelfTestSwizzle(9u, 576u, 416u, 0u);      // main render target, page-aligned
                    ps2x::gs::GlGsSelfTestSwizzle(2u, 128u, 256u, 0u);      // a bloom level
                    // 12.2184 critic B.5: base&31 was DISCARDED by addrCT32. FBP/ZBP are
                    // page-granular so they hid it; TBP0 and CBP are BLOCK-granular.
                    // base=1 and base=17 were measured 100% wrong (4096/4096) before the fix.
                    ps2x::gs::GlGsSelfTestSwizzle(2u, 64u, 64u, 1u);        // NON-page-aligned
                    ps2x::gs::GlGsSelfTestSwizzle(2u, 64u, 64u, 17u);       // NON-page-aligned
                    // 12.2184 Phase 3: WATERTIGHTNESS, not area -- area is blind to the fill rule,
                    // a transposed x/y and a half-pixel offset (rule mCCcxlix).
                    ps2x::gs::GlGsSelfTestRaster(9u, 64u, 32u, 0u);
                    ps2x::gs::GlGsSelfTestRaster(9u, 100u, 30u, 0u);
                    // 12.2397: sprite RECT COVERAGE, diffed against the live DrawSprite. The
                    // raster tests above are triangles; sprites are axis-aligned rectangles on a
                    // separate code path (gs_cpu_backend.cpp:742-743) and share none of it.
                    ps2x::gs::GlGsSelfTestSprite();
                    ps2x::gs::GlGsSelfTestSpriteTex();
                    // 12.2431: the third SSBO, with data that differs from VRAM.
                    ps2x::gs::GlGsSelfTestSpriteBind2();
                    // 12.2458: triangle coverage, against the CPU rule not top-left.
                    ps2x::gs::GlGsSelfTestTriangle();
                    // 12.2185: CLOCKWISE. covered() required all three edges > 0, so every
                    // CW triangle rendered EMPTY (measured 0 px vs 1,056). TRISTRIP emits
                    // (v0,v1,v2),(v1,v2,v3),... with no winding correction, so consecutive
                    // strip triangles ALTERNATE winding. 12.2187: the magnitude is ~half of the
                    // ~2,420 triangles that actually reach Submit (gs_frontend.cpp:2051-2052),
                    // NOT half of all geometry -- and not "<0.2% of primitives" either, which
                    // compared triangles against a sprite-dominated denominator.
                    // The GS does not cull; the CPU path handles both (gs_cpu_backend.cpp:6138).
                    ps2x::gs::GlGsSelfTestRaster(9u, 64u, 32u, 1u);
                    ps2x::gs::GlGsSelfTestRaster(9u, 100u, 30u, 1u);
                    // 12.2187: h MUST exceed 32 in at least one case. bw enters addrCT32 only via
                    // (y>>5)*bw, so with h<=32 that term is identically zero and the test cannot
                    // distinguish bw=9 from bw=1 or bw=16 -- both impostors passed. 64x40 crosses
                    // the page row boundary and makes the term live.
                    ps2x::gs::GlGsSelfTestRaster(9u, 64u, 40u, 0u);
                    ps2x::gs::GlGsSelfTestRaster(9u, 64u, 40u, 1u);  // asymmetric: catches transposition
                    // ===== PLAN 12.2332: INDEXED FORMATS, GPU vs the LIVE CPU ADDRESS =====
                    // First swizzle test that a driver has ever seen for PSMT8/PSMT4. Differential
                    // against GSMem::AddrP8/AddrP4 (the real PageTable*), not a round-trip -- a
                    // round-trip cancels any offset shared by its write and read halves, which is
                    // precisely the shape of the bw<2 clamp bug 12.2326 found.
                    //
                    // bw=1 IS LIVE: gs_cpu_backend.cpp:2569 records tbp0=14560 sampled at tbw=1,
                    // and bw<2 is where PageId's (bw*64)/128 goes to zero -- the case the clamp got
                    // wrong and the case PS2X_SWIZTEST never covered (its PSMT8 loop is {2,4,8}).
                    int idxPass = 0, idxTot = 0;
                    auto IX = [&](uint32_t psm, uint32_t bw, uint32_t w, uint32_t h, uint32_t bp) {
                        ++idxTot;
                        if (ps2x::gs::GlGsSelfTestIndexed(psm, bw, w, h, bp)) ++idxPass;
                    };
                    IX(19u, 1u, 128u, 256u, 14560u);  // PSMT8, LIVE bw=1
                    IX(19u, 2u, 128u, 256u, 12800u);  // PSMT8, live base
                    IX(19u, 4u, 256u, 128u, 12480u);  // PSMT8, live base
                    IX(19u, 4u, 64u,  64u,  17u);     // NON-page-aligned
                    // h MUST cross a page row or bw is dead in the address (12.2187's lesson):
                    // P8 pages are 64 rows, P4 pages are 128, so 256 exercises both.
                    IX(20u, 1u, 128u, 256u, 14560u);  // PSMT4, bw=1
                    IX(20u, 4u, 128u, 256u, 14560u);  // PSMT4, live base
                    IX(20u, 4u, 64u,  64u,  1u);      // NON-page-aligned
                    // ===== PLAN 12.2334: ARMS ADDED AFTER A MUTATION SWEEP =====
                    // A critic mutated each TERM of addrP8/addrP4 and re-ran the seven arms above.
                    // Three mutations SURVIVED all seven -- i.e. those terms were untested:
                    //   * deleting addrP4's (x>>7u) page term: every P4 arm was <=128 wide and P4
                    //     pages are 128px, so x>>7 was identically 0. Needs a 256-wide P4 arm.
                    //   * deleting pageOff = (blockId>>5)<<14: dead in 100% of P4 texels (base&31
                    //     was 0, or the tile too small to reach blockTable values >=32), and live
                    //     in only 256 of 102,400 P8 texels.
                    //   * a wrong mask constant: measured ZERO texels above the mask across all
                    //     seven arms, so the mask was never entered on either side.
                    IX(20u, 4u, 256u, 256u, 16383u);  // P4: x>>7 live, and mask fires (~99%)
                    IX(19u, 4u, 256u, 256u, 16383u);  // P8: mask fires (~99%)
                    IX(20u, 4u, 256u, 256u, 12481u);  // P4: base&31=1, drives blockId >= 32
                    IX(19u, 0u, 128u, 256u, 14560u);  // bw=0: cited by the addrP8 comment, untested
                    // ===== PLAN 12.2337: PSMT8H, 43% OF LIVE INDEXED SAMPLING (12.2336) =====
                    // T8H is a CT32 surface whose ALPHA LANE holds the palette index, so the
                    // address function is addrCT32 and the oracle is PixelStorageTraits<P8H>.
                    // These arms answer a question I could not settle by reading: whether P8H's
                    // page/column/block extents really are C32's. If they are not, this fails loudly.
                    IX(27u, 2u, 128u, 256u, 12800u);  // PSMT8H, live-ish base
                    IX(27u, 4u, 256u, 256u, 16383u);  // PSMT8H, mask fires
                    IX(27u, 2u, 64u,  64u,  17u);     // PSMT8H, NON-page-aligned
                    // 12.2337b: mutant 1 (page-stride clamp) killed ZERO P8H arms, because its
                    // mutation `pageY * bw` -> `pageY * max(bw,2u)` only differs when bw<2 and no
                    // P8H arm used that. An arm no mutant can kill is an arm with no demonstrated
                    // sensitivity to that term. This closes the matrix: every mutant now kills at
                    // least one arm of every format.
                    IX(27u, 1u, 128u, 256u, 12800u);  // PSMT8H bw=1: makes mutant 1 discriminate
                    // ===== PLAN 12.2356: PSMZ24, the depth format 12.2355 measured live =====
                    // Z24 is a 32-bit surface with CT32 geometry but BlockTableZ32, which is NOT
                    // BlockTableC32. Reusing addrCT32 would have been the obvious move and wrong.
                    IX(49u, 9u, 256u, 128u, 3072u);   // page-aligned, crosses page rows
                    IX(49u, 2u, 128u, 128u, 3073u);   // base&31 != 0
                    IX(49u, 4u, 256u, 256u, 16383u);  // mask fires
                    IX(50u, 9u, 256u, 128u, 3072u);   // PSMZ16: page 64x64, column 16x8
                    IX(50u, 2u, 128u, 128u, 3073u);   // base&31 != 0
                    IX(50u, 4u, 256u, 256u, 16383u);  // mask fires
                    // 12.2360: bw<2 arms for the depth formats. 12.2356 cited 12.2326's no-clamp
                    // lesson and then shipped only bw = 9/2/4, where the clamp bug cannot manifest.
                    // The lesson was quoted, not applied.
                    IX(49u, 1u, 128u, 256u, 3072u);   // Z24 bw=1
                    IX(50u, 1u, 128u, 256u, 3072u);   // Z16 bw=1
                    IX(49u, 4u, 128u, 128u, 3073u);   // Z24 base&31 != 0, narrower
                    // ===== PLAN 12.2341: COMPOSED INDEX -> PALETTE -> COLOUR =====
                    // The address arms prove addressing. These prove the whole indexed fetch,
                    // compared as a 32-bit COLOUR against the live CPU path. tbp/cbp/bw are the
                    // live values 12.2340 measured for each format.
                    int clPass = 0, clTot = 0;
                    auto CL = [&](uint32_t psm, uint32_t bw, uint32_t w, uint32_t h,
                                  uint32_t tbp, uint32_t cbp) {
                        ++clTot;
                        if (ps2x::gs::GlGsSelfTestClut(psm, bw, w, h, tbp, cbp)) ++clPass;
                    };
                    CL(19u, 4u, 128u, 128u, 12800u, 3072u);   // PSMT8  (34.4% of textured pixels)
                    CL(19u, 2u,  64u, 128u, 12480u, 3200u);   // PSMT8, narrower stride
                    CL(20u, 4u, 128u, 128u, 14560u, 3072u);   // PSMT4  (12.5%)
                    CL(20u, 8u, 256u, 128u, 14560u, 3328u);   // PSMT4, wider stride
                    CL(27u, 2u, 128u, 128u, 12800u, 3072u);   // PSMT8H (0.6%)
                    // 12.2345b: two arms added so mutants 1 and 5 can DISCRIMINATE here. On the
                    // five arms above, bw is always >=2 (so the page-stride clamp is identity) and
                    // every tbp/cbp is a multiple of 32 (so base&31 is already 0). Both mutants
                    // would print MUTANT ACTIVE and let all five PASS -- coverage with no
                    // sensitivity, the failure this suite exists to avoid.
                    CL(19u, 1u,  64u, 128u, 12800u, 3072u);   // bw=1 -> mutant 1 bites
                    CL(19u, 4u, 128u, 128u, 12801u, 3073u);   // base&31 != 0 -> mutants 3/5 bite
                    // ===== PLAN 12.2347: THE FULL BILINEAR SAMPLE =====
                    // wrap -> 4 index reads -> 4 CLUT fetches -> per-channel lerp, against the
                    // live CPU primitives. Wrap modes are the two 12.2340 measured: PSMT8/PSMT4
                    // sample REPEAT, PSMCT32/PSMT8H sample CLAMP.
                    int blPass = 0, blTot = 0;
                    auto BL = [&](uint32_t psm, uint32_t bw, uint32_t w, uint32_t h,
                                  uint32_t tbp, uint32_t cbp, uint32_t wrap) {
                        ++blTot;
                        if (ps2x::gs::GlGsSelfTestBilinear(psm, bw, w, h, tbp, cbp, wrap)) ++blPass;
                    };
                    BL(19u, 4u, 128u, 128u, 12800u, 3072u, 0u);   // PSMT8  REPEAT (live combo)
                    BL(19u, 4u, 128u, 128u, 12800u, 3072u, 1u);   // PSMT8  CLAMP  (border taps)
                    BL(20u, 4u, 128u, 128u, 14560u, 3072u, 0u);   // PSMT4  REPEAT (live combo)
                    BL(27u, 2u, 128u, 128u, 12800u, 3072u, 1u);   // PSMT8H CLAMP  (live combo)
                    // 12.2353: arms that make mutants 1/5 and the wrap-axis transposition
                    // discriminate here. Without them all four arms above had bw>=2 and 32-aligned
                    // bases (mutants 1 and 5 are identities), and all were square, so swapping
                    // wrapC(cx,uW) with wrapC(cy,uH) was undetectable by construction.
                    BL(19u, 1u,  64u, 128u, 12800u, 3072u, 0u);   // bw=1 -> mutant 1 bites
                    BL(19u, 4u, 128u, 128u, 12801u, 3073u, 0u);   // base&31 != 0 -> mutant 5 bites
                    BL(19u, 4u, 256u, 128u, 12800u, 3072u, 0u);   // NON-SQUARE -> wrap axes distinct
                    // ===== PLAN 12.2358: THE FRAGMENT STAGE, INCREMENT 1 =====
                    // Z read + Z compare + colour write, against the LIVE WritePixel.
                    int fgPass = 0, fgTot = 0;
                    auto FG = [&](uint32_t w, uint32_t h, uint32_t fbp, uint32_t fbw,
                                  uint32_t zbp, uint32_t ztst,
                                  uint32_t ate, uint32_t atst, uint32_t aref, uint32_t afail,
                                  uint32_t abe = 0u, uint32_t bA = 0u, uint32_t bB = 0u,
                                  uint32_t bC = 0u, uint32_t bD = 0u, uint32_t bFix = 0u,
                                  uint32_t fba = 0u, uint32_t fbmsk = 0u,
                                  uint32_t date = 0u, uint32_t datm = 0u, uint32_t zmsk = 1u,
                                  uint32_t fpsm = 0u, uint32_t zpsm = 49u) {
                        ++fgTot;
                        if (ps2x::gs::GlGsSelfTestFragment(w, h, fbp, fbw, zbp, ztst,
                                                           ate, atst, aref, afail,
                                                           abe, bA, bB, bC, bD, bFix,
                                                           fba, fbmsk,
                                                           date, datm, zmsk, fpsm,
                                                           zpsm)) ++fgPass;
                    };
                    FG(128u, 128u, 187u, 9u, 96u, 2u, 0u, 0u, 0u, 0u);  // Z only, live 5.1% shape
                    FG(128u, 128u, 187u, 9u, 96u, 1u, 0u, 0u, 0u, 0u);  // ALWAYS
                    FG(64u,  64u,  384u, 2u, 96u, 2u, 0u, 0u, 0u, 0u);  // narrower stride
                    // 12.2363: the alpha test. ATST and AREF pairs are the ones 12.2359 measured
                    // live -- GREATER/0, GEQUAL/128, LESS/128 -- with both AFAIL modes.
                    FG(128u, 128u, 187u, 9u, 96u, 2u, 1u, 6u, 0u,   0u); // GREATER aref=0  KEEP
                    FG(128u, 128u, 187u, 9u, 96u, 1u, 1u, 6u, 128u, 0u); // GREATER aref=128 KEEP
                    FG(128u, 128u, 187u, 9u, 96u, 1u, 1u, 5u, 128u, 0u); // GEQUAL  aref=128 KEEP
                    FG(128u, 128u, 187u, 9u, 96u, 1u, 1u, 2u, 128u, 0u); // LESS    aref=128 KEEP
                    FG(128u, 128u, 187u, 9u, 96u, 1u, 1u, 6u, 128u, 1u); // GREATER aref=128 FB_ONLY
                    // ===== PLAN 12.2364: THE FIVE LIVE BLEND EQUATIONS (12.2361) =====
                    // A/B/D pick from {Cs, Cd, 0}; C picks {As, Ad, FIX}. Only the first reads FIX.
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 1u, 0u,1u,0u,1u,   0u); // (Cs-Cd)*As+Cd  67.1%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 1u, 0u,2u,0u,1u,   0u); // (Cs-0 )*As+Cd  26.9%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 1u, 2u,0u,0u,1u,   0u); // (0 -Cs)*As+Cd   1.9%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 1u, 1u,2u,0u,1u,   0u); // (Cd-0 )*As+Cd   1.9%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 1u, 1u,2u,2u,0u,  23u); // (Cd-0 )*FIX+Cs  1.9%
                    // and the dominant real shape: GEQUAL Z + GREATER alpha + the 67.1% blend
                    FG(128u,128u,187u,9u,96u,2u, 1u,6u,0u,0u, 1u, 0u,1u,0u,1u,   0u);
                    // ===== PLAN 12.2365: FBA and FBMSK =====
                    // 12.2355 measured fba=1 on 47.9% of pixels and fbmsk!=0 on 8.6%.
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 1u, 0x00000000u);
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u, 0x00FFFFFFu);
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u, 0xFF000000u);
                    // the dominant real shape again, now with its measured fba=1
                    FG(128u,128u,187u,9u,96u,2u, 1u,6u,0u,0u, 1u,0u,1u,0u,1u,0u, 1u, 0x00000000u);
                    // ===== PLAN 12.2366: DATE and the Z WRITE path =====
                    // 12.2355/12.2359 measured date=1 datm=1 on 8.6% of pixels, and zmsk=0 on
                    // several configurations -- nothing before this wrote depth at all.
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 1u,1u, 1u);
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 1u,0u, 1u);
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u, 0u);
                    FG(128u,128u,187u,9u,96u,2u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u, 0u);
                    // the live 8.6% shape: ALWAYS Z, GREATER alpha, DATE=1 DATM=1, blended
                    FG(128u,128u,187u,9u,96u,1u, 1u,6u,0u,0u, 1u,0u,1u,0u,1u,0u, 0u,0u, 1u,1u, 1u);
                    // ===== PLAN 12.2367: PSMCT24 DESTINATION (5.1%, 12.2355) =====
                    // CT24 shares CT32's address but its STORE preserves the destination's top
                    // byte, DATE always passes, and FBA is suppressed. Three behaviours, one psm.
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u, 1u, 1u);
                    FG(128u,128u,187u,9u,96u,2u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 1u,0u, 0u,0u, 1u, 1u);
                    // 12.2482: was `date=1 datm=1` on fpsm=1 (CT24) -- the arm the suite has been reporting
                    // INERT behind an unattributable message. It cannot discriminate at ANY setting:
                    // a CT24 destination has no stored alpha, the CPU injects 0x80, so the DATE MSB
                    // is a constant. DATM=1 passes every pixel, DATM=0 rejects every pixel, and the
                    // rule (correctly) counts both as non-discriminating. Replaced with the arm CT24
                    // actually needs: C=Ad (selector 1) reads that injected 0x80, which is the exact
                    // divergence flagged against the other two ROP copies -- they use the raw stored
                    // top byte where the CPU uses 0x80.
// 12.2485: was A0 B1 C1 D1 -- with da forced to 128 that is
                    // ((Cs-Cd)*128>>7)+Cd == Cs exactly, i.e. bit-identical to no blending, so a
                    // mutant "skip the blend when fpsm==1" passes it. B=2 (zero) gives
                    // (Cs-0)*Ad/128 + Cd == Cs+Cd, which discriminates the CONSTANT and the
                    // PRESENCE of the blend.
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 1u,0u,2u,1u,1u,0u, 0u,0u, 0u,0u, 1u, 1u);
                    // 12.2485: the same selector on CT32. Before this, C=Ad had ZERO coverage on
                    // ANY format (45 of 47 arms use C=As, one uses FIX), and after 12.2483 the only
                    // C=Ad arm was fpsm=1 where da is the injected constant -- so the
                    // `(dst >> 24) & 255` branch of the fix was still never executed. This arm is
                    // the one that reads a real, varying destination alpha.
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 1u,0u,2u,1u,1u,0u, 0u,0u, 0u,0u, 1u);
                    // the live 5.1% shape: GEQUAL Z, no alpha test, unblended, CT24 dest
                    FG(128u,128u,187u,9u,96u,2u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u, 1u, 1u);
                    // ===== PLAN 12.2368: ONE ARM PER MEASURED CONFIGURATION =====
                    // 12.2367 recorded the honest limit: the arms tested features in ISOLATION,
                    // and only four reproduced a measured row end to end. An interaction defect
                    // between two features each correct alone would have passed. These are the 16
                    // rows 12.2355/12.2359 measured, transcribed verbatim, largest share first.
                    // args: w h fbp fbw zbp ztst | ate atst aref afail | abe A B C D FIX | fba fbmsk | date datm zmsk | fpsm zpsm
                    FG(128u,128u,187u,9u,96u,2u, 1u,6u,0u,0u, 1u,0u,1u,0u,1u,0u, 1u,0u, 0u,0u,1u, 0u,49u); // 35.9%
                    FG(128u,128u,187u,9u,96u,1u, 1u,6u,0u,0u, 1u,0u,1u,0u,1u,0u, 0u,0u, 1u,1u,1u, 0u,50u); //  8.6%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u,0u, 0u,49u); //  8.6%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 1u,0u,1u,0u,1u,0u, 0u,0u, 0u,0u,1u, 0u,50u); //  5.8%
                    FG(128u,128u,187u,9u,96u,2u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u,1u, 0u,49u); //  5.1%
                    FG(128u,128u,187u,9u,96u,2u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u,1u, 1u,49u); //  5.1% CT24
                    FG(128u,128u,187u,9u,96u,2u, 1u,6u,0u,0u, 0u,0u,0u,0u,0u,0u, 1u,0u, 0u,0u,0u, 0u,49u); //  4.3%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 1u,0x00FFFFFFu, 0u,0u,1u, 0u,50u); // 4.3%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0x00FFFFFFu, 0u,0u,1u, 0u,50u); // 4.3%
                    FG(128u,128u,187u,9u,96u,1u, 1u,6u,0u,0u, 1u,0u,1u,0u,1u,0u, 0u,0u, 0u,0u,1u, 0u,50u); //  4.3%
                    FG(128u,128u,187u,9u,96u,2u, 1u,5u,128u,1u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u,0u, 0u,49u); // 3.9%
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u,1u, 0u,50u); //  2.7%
                    FG(128u,128u,187u,9u,96u,2u, 1u,5u,128u,1u, 1u,0u,1u,0u,1u,0u, 0u,0u, 0u,0u,0u, 0u,49u); // 2.5%
                    FG(128u,128u,187u,9u,96u,1u, 1u,6u,0u,0u, 1u,0u,1u,0u,1u,0u, 1u,0u, 0u,0u,1u, 0u,50u); //  2.3%
                    FG(128u,128u,187u,9u,96u,1u, 1u,2u,128u,0u, 1u,0u,1u,0u,1u,0u, 0u,0u, 0u,0u,1u, 0u,50u); //  1.2%
                    FG(128u,128u,187u,9u,96u,1u, 1u,6u,0u,0u, 0u,0u,0u,0u,0u,0u, 1u,0u, 0u,0u,1u, 0u,50u); //  1.2%
                    // ===== PLAN 12.2369: ARMS FOR TERMS NO ARM EXERCISED =====
                    // A critic found three shader terms with zero coverage. Each gets an arm:
                    //  - AFAIL=FB_ONLY suppressing the DEPTH write needs afail=1 AND zmsk=0.
                    //    Every previous arm had one or the other, so `&& apass` in writeZ could be
                    //    deleted and all 43 arms still passed. This is the measured 3.9% row.
                    FG(128u,128u,187u,9u,96u,2u, 1u,5u,128u,1u, 0u,0u,0u,0u,0u,0u, 0u,0u, 0u,0u,0u, 0u,49u);
                    //  - FBA and FBMSK ORDER: no arm set both, so swapping the two statements in
                    //    the shader changed nothing. 12.2365 is named after that order.
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 1u,0xFF000000u, 0u,0u,1u, 0u,49u);
                    //  - DATE with a destination alpha that actually varies (12.2369 seed fix), so
                    //    the gate rejects some pixels rather than none or all.
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 1u,1u,1u, 0u,49u);
                    FG(128u,128u,187u,9u,96u,1u, 0u,0u,0u,0u, 0u,0u,0u,0u,0u,0u, 0u,0u, 1u,0u,1u, 0u,49u);
                    std::fprintf(stderr, "[glgs] fragment suite: %d/%d arms passed%s%c",
                                 fgPass, fgTot, (fgPass == fgTot) ? "" : "  ** SOME FAILED **", 10);
                    std::fflush(stderr);
                    std::fprintf(stderr, "[glgs] bilinear suite: %d/%d arms passed%s%c",
                                 blPass, blTot, (blPass == blTot) ? "" : "  ** SOME FAILED **", 10);
                    std::fflush(stderr);
                    std::fprintf(stderr, "[glgs] clut suite: %d/%d arms passed%s%c",
                                 clPass, clTot, (clPass == clTot) ? "" : "  ** SOME FAILED **", 10);
                    std::fflush(stderr);
                    std::fprintf(stderr,
                        "[glgs] indexed addr suite: %d/%d arms passed%s%c",
                        idxPass, idxTot, (idxPass == idxTot) ? "" : "  ** SOME ARMS FAILED **", 10);
                    std::fflush(stderr);
                    rlUnloadShaderProgram(prog);
                }
                else
                {
                    std::fprintf(stderr, "[gpuprobe] PHASE 0 FAIL -- rlgl returned 0 "
                                         "(compute/SSBO still stubbed; check GRAPHICS_API_OPENGL_43)\n");
                }
                std::fflush(stderr);
            }
        }

        if (m_debugUiInitCallback)
        {
            m_debugUiInitCallback(*this, m_debugUiUserData);
            m_debugUiInitialized = true;
        }

        return true;
    }
    catch (const std::exception &e)
    {
        std::cerr << "Failed to initialize PS2 runtime: " << e.what() << std::endl;
    }
    catch (...)
    {
        std::cerr << "Failed to initialize PS2 runtime: unknown exception" << std::endl;
    }

    return false;
}

bool PS2Runtime::loadELF(const std::string &elfPath)
{
    configureIoPathsFromElf(elfPath);

    std::ifstream file(elfPath, std::ios::binary);
    if (!file)
    {
        std::cerr << "Failed to open ELF file: " << elfPath << std::endl;
        return false;
    }

    file.seekg(0, std::ios::end);
    const std::streamoff fileSize = file.tellg();
    if (fileSize < static_cast<std::streamoff>(sizeof(ElfHeader)))
    {
        std::cerr << "ELF file is too small: " << elfPath << std::endl;
        return false;
    }
    file.seekg(0, std::ios::beg);

    ElfHeader header{};
    if (!file.read(reinterpret_cast<char *>(&header), sizeof(header)))
    {
        std::cerr << "Failed to read ELF header from: " << elfPath << std::endl;
        return false;
    }

    if (header.magic != ELF_MAGIC)
    {
        std::cerr << "Invalid ELF magic number" << std::endl;
        return false;
    }

    if (header.elf_class != 1u || header.endianness != 1u)
    {
        std::cerr << "Unsupported ELF format (expected 32-bit little-endian)." << std::endl;
        return false;
    }

    if (header.machine != EM_MIPS || header.type != ET_EXEC)
    {
        std::cerr << "Not a MIPS executable ELF file" << std::endl;
        return false;
    }

    if (header.phnum != 0u && header.phentsize < sizeof(ProgramHeader))
    {
        std::cerr << "Unsupported ELF program-header entry size: " << header.phentsize << std::endl;
        return false;
    }

    const uint64_t programHeaderTableEnd =
        static_cast<uint64_t>(header.phoff) +
        static_cast<uint64_t>(header.phnum) * static_cast<uint64_t>(header.phentsize);
    if (programHeaderTableEnd > static_cast<uint64_t>(fileSize))
    {
        std::cerr << "ELF program-header table is out of range." << std::endl;
        return false;
    }

    m_cpuContext.pc = header.entry;
    m_debugPc.store(m_cpuContext.pc, std::memory_order_relaxed);

    uint32_t maxLoadedRdramEnd = kGuestHeapDefaultBase;
    uint32_t moduleBase = std::numeric_limits<uint32_t>::max();
    uint32_t moduleEnd = 0u;
    bool loadedAnySegment = false;

    for (uint16_t i = 0; i < header.phnum; i++)
    {
        const uint64_t phOffset =
            static_cast<uint64_t>(header.phoff) +
            static_cast<uint64_t>(i) * static_cast<uint64_t>(header.phentsize);
        if (phOffset + sizeof(ProgramHeader) > static_cast<uint64_t>(fileSize))
        {
            std::cerr << "ELF program header " << i << " is out of range." << std::endl;
            return false;
        }

        ProgramHeader ph{};
        file.seekg(static_cast<std::streamoff>(phOffset), std::ios::beg);
        if (!file.read(reinterpret_cast<char *>(&ph), sizeof(ph)))
        {
            std::cerr << "Failed to read ELF program header " << i << std::endl;
            return false;
        }

        if (ph.type != PT_LOAD || ph.memsz == 0u)
        {
            continue;
        }

        if (ph.filesz > ph.memsz)
        {
            std::cerr << "ELF segment " << i << " has filesz > memsz." << std::endl;
            return false;
        }

        const uint64_t segmentFileEnd = static_cast<uint64_t>(ph.offset) + static_cast<uint64_t>(ph.filesz);
        if (segmentFileEnd > static_cast<uint64_t>(fileSize))
        {
            std::cerr << "ELF segment " << i << " exceeds file bounds." << std::endl;
            return false;
        }

        const bool scratch =
            ph.vaddr >= PS2_SCRATCHPAD_BASE &&
            ph.vaddr < (PS2_SCRATCHPAD_BASE + PS2_SCRATCHPAD_SIZE);

        uint32_t physAddr = 0u;
        try
        {
            physAddr = m_memory.translateAddress(ph.vaddr);
        }
        catch (const std::exception &e)
        {
            std::cerr << "Failed to translate ELF segment " << i
                      << " virtual address 0x" << std::hex << ph.vaddr
                      << std::dec << ": " << e.what() << std::endl;
            return false;
        }
        const uint64_t regionSize = scratch ? static_cast<uint64_t>(PS2_SCRATCHPAD_SIZE)
                                            : static_cast<uint64_t>(PS2_RAM_SIZE);
        const uint64_t segmentMemEnd = static_cast<uint64_t>(physAddr) + static_cast<uint64_t>(ph.memsz);
        if (segmentMemEnd > regionSize)
        {
            std::cerr << "ELF segment " << i << " exceeds "
                      << (scratch ? "scratchpad" : "RDRAM")
                      << " bounds (vaddr=0x" << std::hex << ph.vaddr
                      << " memsz=0x" << ph.memsz << std::dec << ")." << std::endl;
            return false;
        }

        uint8_t *destBase = scratch ? m_memory.getScratchpad() : m_memory.getRDRAM();
        if (!destBase)
        {
            std::cerr << "ELF segment " << i << " has no destination memory backing." << std::endl;
            return false;
        }

        uint8_t *dest = destBase + physAddr;
        if (ph.filesz > 0u)
        {
            file.seekg(static_cast<std::streamoff>(ph.offset), std::ios::beg);
            if (!file.read(reinterpret_cast<char *>(dest), ph.filesz))
            {
                std::cerr << "Failed to read ELF segment " << i << " payload." << std::endl;
                return false;
            }
        }

        if (ph.memsz > ph.filesz)
        {
            std::memset(dest + ph.filesz, 0, ph.memsz - ph.filesz);
        }

        RUNTIME_LOG("Loading segment: 0x" << std::hex << ph.vaddr
                                          << " - 0x" << (static_cast<uint64_t>(ph.vaddr) + static_cast<uint64_t>(ph.memsz))
                                          << " (filesz: 0x" << ph.filesz
                                          << ", memsz: 0x" << ph.memsz << ")"
                                          << std::dec << std::endl);

        if (!scratch)
        {
            maxLoadedRdramEnd = std::max(maxLoadedRdramEnd, static_cast<uint32_t>(segmentMemEnd));
        }

        if (ph.flags & 0x1u) // PF_X
        {
            const uint64_t execEnd = static_cast<uint64_t>(ph.vaddr) + static_cast<uint64_t>(ph.filesz);
            if (execEnd <= std::numeric_limits<uint32_t>::max())
            {
                m_memory.registerCodeRegion(ph.vaddr, static_cast<uint32_t>(execEnd));
            }
        }

        loadedAnySegment = true;
        moduleBase = std::min(moduleBase, ph.vaddr);
        const uint64_t segmentVirtualEnd = static_cast<uint64_t>(ph.vaddr) + static_cast<uint64_t>(ph.memsz);
        const uint32_t clampedVirtualEnd =
            (segmentVirtualEnd > std::numeric_limits<uint32_t>::max())
                ? std::numeric_limits<uint32_t>::max()
                : static_cast<uint32_t>(segmentVirtualEnd);
        moduleEnd = std::max(moduleEnd, clampedVirtualEnd);
    }

    if (!loadedAnySegment)
    {
        std::cerr << "ELF contains no loadable PT_LOAD segments." << std::endl;
        return false;
    }

    if (maxLoadedRdramEnd > PS2_RAM_SIZE)
    {
        maxLoadedRdramEnd = PS2_RAM_SIZE;
    }

    const uint32_t paddedEnd = (maxLoadedRdramEnd > (PS2_RAM_SIZE - kGuestHeapSafetyPad))
                                   ? PS2_RAM_SIZE
                                   : (maxLoadedRdramEnd + kGuestHeapSafetyPad);
    const uint32_t suggestedHeapBase = alignGuestHeapValue(paddedEnd, kGuestHeapDefaultAlignment);
    {
        std::lock_guard<std::mutex> lock(m_guestHeapMutex);
        if (!m_guestHeapConfigured)
        {
            const uint32_t hardLimit = std::min(kGuestHeapHardLimit, PS2_RAM_SIZE);
            m_guestHeapSuggestedBase = std::min(suggestedHeapBase, hardLimit);
            m_guestHeapBase = m_guestHeapSuggestedBase;
            m_guestHeapEnd = m_guestHeapSuggestedBase;
            m_guestHeapLimit = hardLimit;
        }
    }
    {
        std::lock_guard<std::mutex> lock(m_asyncCallbackStackMutex);
        const uint32_t hardLimit = std::min(kGuestHeapHardLimit, PS2_RAM_SIZE);
        m_asyncCallbackStackFloor = std::min(std::max(hardLimit, suggestedHeapBase), PS2_RAM_SIZE);
        m_asyncCallbackStackTop = kCallbackStackTop;
    }

    LoadedModule module;
    module.name = elfPath.substr(elfPath.find_last_of("/\\") + 1);
    module.baseAddress = (moduleBase == std::numeric_limits<uint32_t>::max()) ? 0x00100000u : moduleBase;
    module.size = (moduleEnd > module.baseAddress) ? static_cast<size_t>(moduleEnd - module.baseAddress) : 0u;
    module.active = true;

    m_loadedModules.push_back(module);

    uint32_t elfCrc32 = 0u;
    const bool elfCrc32Valid = computeFileCrc32(elfPath, elfCrc32);
    if (!elfCrc32Valid)
    {
        std::cerr << "[ps2xIOP] failed to compute ELF CRC32 for '" << elfPath << "'" << std::endl;
    }
    ps2x::iop::GameIdentity identity;
    identity.elfName = module.name;
    identity.entryPoint = m_cpuContext.pc;
    identity.crc32 = elfCrc32;
    std::string iopError;
    if (!m_iopSubsystem->configure(identity, &iopError))
    {
        std::cerr << "[ps2xIOP] failed to configure profile: " << iopError << std::endl;
        return false;
    }

    ps2_game_overrides::applyMatching(*this,
                                      elfPath,
                                      m_cpuContext.pc,
                                      elfCrc32,
                                      elfCrc32Valid);

    RUNTIME_LOG("ELF file loaded successfully. Entry point: 0x" << std::hex << m_cpuContext.pc << std::dec);
    return true;
}

const PS2Runtime::IoPaths &PS2Runtime::getIoPaths()
{
    return runtimeIoPaths();
}

void PS2Runtime::setIoPaths(const IoPaths &paths)
{
    IoPaths normalized = paths;
    normalized.elfPath = normalizeAbsolutePath(normalized.elfPath);
    normalized.elfDirectory = normalizeAbsolutePath(normalized.elfDirectory);
    normalized.hostRoot = normalizeAbsolutePath(normalized.hostRoot);
    normalized.cdRoot = normalizeAbsolutePath(normalized.cdRoot);
    normalized.mcRoot = normalizeAbsolutePath(normalized.mcRoot);
    normalized.cdImage = normalizeAbsolutePath(normalized.cdImage);

    if (normalized.elfDirectory.empty() && !normalized.elfPath.empty())
    {
        normalized.elfDirectory = normalized.elfPath.parent_path();
    }

    if (normalized.hostRoot.empty())
    {
        normalized.hostRoot = normalized.elfDirectory;
    }
    if (normalized.cdRoot.empty())
    {
        normalized.cdRoot = normalized.elfDirectory;
    }
    if (normalized.mcRoot.empty())
    {
        normalized.mcRoot = normalized.elfDirectory / "mc0";
    }

    runtimeIoPaths() = normalized;
}

void PS2Runtime::configureIoPathsFromElf(const std::string &elfPath)
{
    IoPaths paths = runtimeIoPaths();
    paths.elfPath = normalizeAbsolutePath(std::filesystem::path(elfPath));
    if (!paths.elfPath.empty())
    {
        paths.elfDirectory = paths.elfPath.parent_path();
    }

    if (!paths.elfDirectory.empty())
    {
        paths.hostRoot = paths.elfDirectory;
        paths.cdRoot = paths.elfDirectory;
        paths.mcRoot = paths.elfDirectory / "mc0";
    }

    setIoPaths(paths);
}

namespace
{
    bool generatedFunctionTableSlot(uint32_t address, uint32_t &slot)
    {
        if ((address & 3u) != 0u || g_ps2RecompiledFunctionTableSlotCount == 0u)
        {
            return false;
        }

        if (address < g_ps2RecompiledFunctionTableBase || address >= g_ps2RecompiledFunctionTableEnd)
        {
            return false;
        }

        const uint32_t offset = address - g_ps2RecompiledFunctionTableBase;
        slot = offset >> 2;
        return slot < g_ps2RecompiledFunctionTableSlotCount;
    }
}

bool PS2Runtime::replaceFunction(uint32_t address, RecompiledFunction func)
{
    uint32_t slot = 0u;
    if (!generatedFunctionTableSlot(address, slot))
    {
        std::cerr << "[function-table] cannot replace guest PC 0x" << std::hex << address
                  << ": outside generated dense table [0x" << g_ps2RecompiledFunctionTableBase
                  << ", 0x" << g_ps2RecompiledFunctionTableEnd << ")"
                  << std::dec << std::endl;
        return false;
    }

    g_ps2RecompiledFunctionTable[slot] = func;
    return true;
}

bool PS2Runtime::registerFunction(uint32_t address, RecompiledFunction func)
{
    return replaceFunction(address, func);
}

bool PS2Runtime::hasFunction(uint32_t address) const
{
    uint32_t slot = 0u;
    return generatedFunctionTableSlot(address, slot) && g_ps2RecompiledFunctionTable[slot] != nullptr;
}

const char *describeGuestBranchKind(PS2Runtime::GuestBranchKind kind)
{
    switch (kind)
    {
    case PS2Runtime::GuestBranchKind::DirectJump:
        return "DirectJump";
    case PS2Runtime::GuestBranchKind::DirectCall:
        return "DirectCall";
    case PS2Runtime::GuestBranchKind::IndirectJump:
        return "IndirectJump";
    case PS2Runtime::GuestBranchKind::IndirectCall:
        return "IndirectCall";
    case PS2Runtime::GuestBranchKind::Return:
        return "Return";
    default:
        return "Unknown";
    }
}

PS2Runtime::RecompiledFunction PS2Runtime::lookupFunction(uint32_t address)
{
    pushDispatchPc(address);

    uint32_t slot = 0u;
    if (generatedFunctionTableSlot(address, slot))
    {
        RecompiledFunction fn = g_ps2RecompiledFunctionTable[slot];
        if (fn != nullptr)
        {
            return fn;
        }
    }

    std::cerr << "Error: No exact recompiled function for guest PC 0x" << std::hex << address
              << " tableBase=0x" << g_ps2RecompiledFunctionTableBase
              << " tableEnd=0x" << g_ps2RecompiledFunctionTableEnd
              << " codeRegion=" << (m_memory.isCodeAddress(address) ? "yes" : "no")
              << " trace=" << formatDispatchHistory()
              << std::dec << std::endl;

    static RecompiledFunction missingFunction = [](uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t badPc = ctx->pc;
        runtime->reportMissingFunction(rdram,
                                       ctx,
                                       badPc,
                                       0u,
                                       PS2Runtime::GuestBranchKind::IndirectJump,
                                       "dispatch");
    };

    return missingFunction;
}

void PS2Runtime::setMissingFunctionPolicy(MissingFunctionPolicy policy)
{
    m_missingFunctionPolicy.store(static_cast<uint32_t>(policy), std::memory_order_release);
}

PS2Runtime::MissingFunctionPolicy PS2Runtime::missingFunctionPolicy() const
{
    return static_cast<MissingFunctionPolicy>(m_missingFunctionPolicy.load(std::memory_order_acquire));
}

void PS2Runtime::resetMissingFunctionReportOnce()
{
    m_missingFunctionReported.store(false, std::memory_order_release);
}

void PS2Runtime::reportMissingFunction(uint8_t *rdram,
                                       R5900Context *ctx,
                                       uint32_t targetPc,
                                       uint32_t sourcePc,
                                       GuestBranchKind kind,
                                       const char *debugName)
{
    const MissingFunctionPolicy policy = missingFunctionPolicy();
    const bool firstReport = !m_missingFunctionReported.exchange(true, std::memory_order_acq_rel);

    const uint32_t pc = ctx->pc;
    const uint32_t ra = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[31], 0));
    const uint32_t sp = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[29], 0));
    const uint32_t gp = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[28], 0));
    const uint32_t a0 = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[4], 0));
    const uint32_t a1 = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[5], 0));
    const uint32_t a2 = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[6], 0));
    const uint32_t a3 = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[7], 0));
    const uint32_t s0 = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[16], 0));
    const uint32_t s1 = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[17], 0));
    const uint32_t v0 = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[2], 0));
    const uint32_t v1 = static_cast<uint32_t>(_mm_extract_epi32(ctx->r[3], 0));

    auto readGuestU32At = [rdram](uint32_t addr, uint32_t &out) -> bool
    {
        // TODO this !rdram exist only because of test fix those test later
        if (!rdram || addr > PS2_RAM_SIZE - sizeof(uint32_t))
        {
            out = 0u;
            return false;
        }

        std::memcpy(&out, rdram + addr, sizeof(uint32_t));
        return true;
    };

    auto readGuestU32Offset = [&readGuestU32At](uint32_t base, uint32_t offset, uint32_t &out) -> bool
    {
        if (base > PS2_RAM_SIZE - sizeof(uint32_t) || offset > PS2_RAM_SIZE - sizeof(uint32_t) - base)
        {
            out = 0u;
            return false;
        }

        return readGuestU32At(base + offset, out);
    };

    uint32_t a0Word0 = 0u;
    uint32_t a0Word4 = 0u;
    uint32_t a0Word8 = 0u;
    uint32_t a0WordC = 0u;
    const bool a0Readable =
        readGuestU32Offset(a0, 0x00u, a0Word0) &&
        readGuestU32Offset(a0, 0x04u, a0Word4) &&
        readGuestU32Offset(a0, 0x08u, a0Word8) &&
        readGuestU32Offset(a0, 0x0cu, a0WordC);

    uint32_t s0Word0 = 0u;
    uint32_t s0Word4 = 0u;
    uint32_t s0Word8 = 0u;
    uint32_t s0WordC = 0u;
    const bool s0Readable =
        readGuestU32Offset(s0, 0x00u, s0Word0) &&
        readGuestU32Offset(s0, 0x04u, s0Word4) &&
        readGuestU32Offset(s0, 0x08u, s0Word8) &&
        readGuestU32Offset(s0, 0x0cu, s0WordC);

    uint32_t recordWord0 = 0u;
    uint32_t recordWord4 = 0u;
    uint32_t recordWord8 = 0u;
    uint32_t recordWordC = 0u;
    const bool recordReadable =
        s0Readable && s0Word4 != 0u &&
        readGuestU32Offset(s0Word4, 0x00u, recordWord0) &&
        readGuestU32Offset(s0Word4, 0x04u, recordWord4) &&
        readGuestU32Offset(s0Word4, 0x08u, recordWord8) &&
        readGuestU32Offset(s0Word4, 0x0cu, recordWordC);

    uint32_t vtableSlot0 = 0u;
    uint32_t vtableSlot4 = 0u;
    uint32_t vtableSlot8 = 0u;
    uint32_t vtableSlotC = 0u;
    const bool vtableReadable =
        a0Readable && a0Word0 != 0u &&
        readGuestU32Offset(a0Word0, 0x00u, vtableSlot0) &&
        readGuestU32Offset(a0Word0, 0x04u, vtableSlot4) &&
        readGuestU32Offset(a0Word0, 0x08u, vtableSlot8) &&
        readGuestU32Offset(a0Word0, 0x0cu, vtableSlotC);

    // Every address once: an early report used to hide all later ones, also the one that ended the game.
    static std::mutex s_seenLock; static std::unordered_map<uint32_t, uint32_t> s_seen; bool newTarget = false;
    { std::lock_guard<std::mutex> seenGuard(s_seenLock); newTarget = s_seen.size() < 256u && ++s_seen[targetPc] == 1u; }
    if (firstReport || newTarget)
    {
        std::ostringstream oss;
        oss << "[guest-branch:missing-target] kind=" << describeGuestBranchKind(kind)
            << " op=" << (debugName ? debugName : "<unknown>")
            << " source=0x" << std::hex << sourcePc
            << " target=0x" << targetPc
            << " pc=0x" << pc
            << " ra=0x" << ra
            << " sp=0x" << sp
            << " gp=0x" << gp
            << " a0=0x" << a0
            << " a1=0x" << a1
            << " a2=0x" << a2
            << " a3=0x" << a3
            << " s0=0x" << s0
            << " s1=0x" << s1
            << " v0=0x" << v0
            << " v1=0x" << v1
            << " a0Readable=" << (a0Readable ? "yes" : "no")
            << " a0[0]=0x" << a0Word0
            << " a0[4]=0x" << a0Word4
            << " a0[8]=0x" << a0Word8
            << " a0[c]=0x" << a0WordC
            << " s0Readable=" << (s0Readable ? "yes" : "no")
            << " s0[0]=0x" << s0Word0
            << " s0[4]=0x" << s0Word4
            << " s0[8]=0x" << s0Word8
            << " s0[c]=0x" << s0WordC
            << " recordReadable=" << (recordReadable ? "yes" : "no")
            << " record[0]=0x" << recordWord0
            << " record[4]=0x" << recordWord4
            << " record[8]=0x" << recordWord8
            << " record[c]=0x" << recordWordC
            << " vtableReadable=" << (vtableReadable ? "yes" : "no")
            << " vtbl[0]=0x" << vtableSlot0
            << " vtbl[4]=0x" << vtableSlot4
            << " vtbl[8]=0x" << vtableSlot8
            << " vtbl[c]=0x" << vtableSlotC
            << " codeRegion=" << (m_memory.isCodeAddress(targetPc) ? "yes" : "no")
            << " policy=" << static_cast<uint32_t>(policy)
            << " trace=" << formatDispatchHistory()
            << std::dec;

        static std::mutex s_missingFunctionLogMutex;
        {
            std::lock_guard<std::mutex> lock(s_missingFunctionLogMutex);
            std::cerr << oss.str() << std::endl;
        }
    }

    if (firstReport && policy == MissingFunctionPolicy::BreakOnce)
    {
#if defined(_MSC_VER)
        __debugbreak();
#endif // TODO others breakpoints
    }

    if (ctx)
    {
        ctx->pc = targetPc;
    }

    if (policy == MissingFunctionPolicy::Stop)
    {
        requestStop();
    }
}

// ===== PLAN 12.2629: COUNT BEFORE TIMING (12.2243's rule, applied again) =====
// 12.2628's per-address profile is INCLUSIVE: every JAL goes through dispatchGuestBranch, so a
// callee's time is billed to whichever scheduler slice is on top. To find LEAF hotspots this is
// the site to instrument -- but only if the calls are long enough to time honestly. Count first.
unsigned long long g_dgbCount = 0ull;
// The call at 0x0013A0A8 in UpdateAll (139f60), which goes through all objects that want a turn in every round. A ~12 ms
// call into it showed up every 50 frames; this names WHICH object's method costs it.
unsigned long long g_walkNs = 0ull, g_walkN = 0ull, g_walkMaxNs = 0ull;
// One level deeper: calls that start INSIDE World_Update (2c4be0 to 2c4f4c), the method that costs ~12 ms for the object
// 0x0037FA08: scripts, motions, camera, room, actors, windows, texts, fades. Its cost includes what it calls.
unsigned long long g_c4Ns = 0ull, g_c4N = 0ull, g_c4MaxNs = 0ull; uint32_t g_c4MaxTarget = 0u;
uint32_t g_walkMaxTarget = 0u, g_walkMaxElem = 0u;
// ===== PLAN 12.2629: EXCLUSIVE-TIME PROFILER =====
// 12.2628's profile was INCLUSIVE and I said so only after checking: targetFn is invoked here
// (nested on the host stack), so a callee's time is billed to every ancestor. This keeps a stack of
// child-time accumulators, so self = total - children. 3,504 dispatches/present at ~6 us each means
// a clock pair is 0.7% -- the 12.2243 count-before-timing test passes. RAII pop, because
// EeDispatcherTransfer is thrown THROUGH this frame and a manual pop would corrupt the stack.
struct DgbProfEntry { unsigned long long self, calls; };
static std::unordered_map<uint32_t, DgbProfEntry> g_dgbProf;
static std::vector<unsigned long long> g_dgbChild;
static const bool g_dgbProfOn = [] {
    const char *e = std::getenv("PS2X_EEPROF");
    return e != nullptr && e[0] != '0';
}();
struct DgbFrame {
    std::chrono::steady_clock::time_point t0;
    uint32_t pc;
    DgbFrame(uint32_t p) : t0(std::chrono::steady_clock::now()), pc(p) { g_dgbChild.push_back(0ull); }
    ~DgbFrame() {
        const unsigned long long total = (unsigned long long)
            std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - t0).count();
        const unsigned long long child = g_dgbChild.empty() ? 0ull : g_dgbChild.back();
        if (!g_dgbChild.empty()) g_dgbChild.pop_back();
        DgbProfEntry &e = g_dgbProf[pc];
        e.self += (total > child ? total - child : 0ull);
        ++e.calls;
        if (!g_dgbChild.empty()) g_dgbChild.back() += total;
    }
};
// ===== PLAN 12.2630: SAMPLING PROFILER ON ctx->pc =====
// Immune to call form, zero instrumentation on the guest thread, and INSTRUCTION-level. It is only
// this easy because of 12.2628's defect: the recompiler stores ctx->pc before nearly every
// instruction (786,396 stores), so ctx->pc is a continuously maintained program counter.
extern std::atomic<R5900Context *> g_sampCtx;
// 12.2867: 12.2852 established that the EE PC sampler cannot localise non-raster time, because
// rasterisation runs ON THE EE THREAD inside Store32 and freezes context.pc at the `sw` for the
// whole draw -- so 98.8% of samples pile onto store PCs and the histogram answers "where does
// wall-clock go", not "where does NON-RASTER time go". The fix is not a new sampler: it is to
// drop samples taken while the EE thread is inside RasterScope. g_eeRasterBusy is bumped by
// RasterScope in gs_cpu_backend.cpp, but ONLY on the EE thread -- rasterisation on a submit
// thread must not blind the sampler to guest code running concurrently on the EE thread.
std::atomic<unsigned> g_eeRasterBusy{0u};
std::atomic<unsigned long long> g_eeThreadTag{0ull};
static std::atomic<unsigned long long> g_sampRastSkip{0ull};
static const bool g_sampNoRast = [] {
    const char *ev = std::getenv("PS2X_SAMPNORAST");
    return ev != nullptr && ev[0] != '0';
}();
static std::vector<uint32_t> g_sampHist;
static std::atomic<unsigned long long> g_sampTotal{0ull}, g_sampNull{0ull};
static std::atomic<bool> g_sampRun{false};
static uint32_t g_pollA0[8] = {};
static unsigned long long g_pollCnt[8] = {};
static int g_pollN = 0;
static uint32_t g_raV[8] = {};
static unsigned long long g_raC[8] = {};
static int g_raN = 0;
// Watch the field that WaitForVBlank asks (0x18E9CC: pads object + c, vertical blanks since the last round) from the
// sampler thread, which costs the game nothing. Counts how often it goes from 0 to something, once per waited blank.
extern std::atomic<uint8_t *> g_sampRdram;
static std::atomic<unsigned long long> g_fwZero{0ull}, g_fwSet{0ull}, g_fwTrans{0ull};
static uint32_t g_fwPrev = 0xFFFFFFFFu;
static uint32_t g_fwPc[12] = {};
static unsigned long long g_fwPcC[12] = {};
static int g_fwN = 0;
static const bool g_sampOn = [] {
    const char *e = std::getenv("PS2X_EESAMPLE");
    return e != nullptr && e[0] != '0';
}();
void ps2xStartSampler()
{
    if (!g_sampOn || g_sampRun.exchange(true)) return;
    g_sampHist.assign(1u << 23, 0u);   // 12.2657: 23 bits -- guest PCs reach 0x02000000,
                                   // so a 20-bit index ALIASED every 0x400000 bytes.
    std::thread([] {
        while (g_sampRun.load(std::memory_order_relaxed))
        {
            R5900Context *c = g_sampCtx.load(std::memory_order_relaxed);
            if (c != nullptr)
            {
                const uint32_t pc = c->pc;
                if (g_sampNoRast &&                      // 12.2867
                    g_eeRasterBusy.load(std::memory_order_relaxed) != 0u)
                {
                    g_sampRastSkip.fetch_add(1ull, std::memory_order_relaxed);
                    continue;
                }
                ++g_sampHist[(pc >> 2) & 0x7FFFFFu];
                g_sampTotal.fetch_add(1ull, std::memory_order_relaxed);
                // The loop at 0x0012C760 (WaitForVBlank) is 13.67% of guest time. It reads [a0+0xC] and a0 is the pads object, always
                // 0x18E9C0; record which values of a0 appear, to be sure.
                {
                    uint8_t *rd = g_sampRdram.load(std::memory_order_relaxed);
                    if (rd != nullptr)
                    {
                        uint32_t fv = 0u;
                        std::memcpy(&fv, rd + ((0x0018E9C0u + 0x0Cu) & 0x01FFFFFCu), 4u);
                        if (fv == 0u) g_fwZero.fetch_add(1ull, std::memory_order_relaxed);
                        else          g_fwSet.fetch_add(1ull, std::memory_order_relaxed);
                        if (g_fwPrev == 0u && fv != 0u) g_fwTrans.fetch_add(1ull, std::memory_order_relaxed);
                        // 12.2660: WHO sets it? (VBlank_Work at 12ccc4 does; WaitForVBlank clears it.) Capture the guest pc at the moment the value
                        // changes -- the sampler is already polling, so this costs nothing extra.
                        if (fv != g_fwPrev && g_fwPrev != 0xFFFFFFFFu)
                        {
                            const uint32_t wpc = c->pc;
                            bool sn = false;
                            for (int k = 0; k < g_fwN; ++k)
                                if (g_fwPc[k] == wpc) { ++g_fwPcC[k]; sn = true; break; }
                            if (!sn && g_fwN < 12) { g_fwPc[g_fwN] = wpc; g_fwPcC[g_fwN] = 1; ++g_fwN; }
                        }
                        g_fwPrev = fv;
                    }
                }
                if (pc == 0x0012C760u)
                {
                    const uint32_t a0 = (uint32_t)PS2_EXTRACT_EPI32_0(c->r[4]);
                    bool seen = false;
                    for (int k = 0; k < g_pollN; ++k)
                        if (g_pollA0[k] == a0) { ++g_pollCnt[k]; seen = true; break; }
                    if (!seen && g_pollN < 8)
                    { g_pollA0[g_pollN] = a0; g_pollCnt[g_pollN] = 1; ++g_pollN; }
                    // 12.2655: who calls this? $ra identifies the caller directly, the same way
                    // $a0 identified the object in 12.2652.
                    const uint32_t ra = (uint32_t)PS2_EXTRACT_EPI32_0(c->r[31]);
                    bool rseen = false;
                    for (int k = 0; k < g_raN; ++k)
                        if (g_raV[k] == ra) { ++g_raC[k]; rseen = true; break; }
                    if (!rseen && g_raN < 8)
                    { g_raV[g_raN] = ra; g_raC[g_raN] = 1; ++g_raN; }
                }
            }
            else
                g_sampNull.fetch_add(1ull, std::memory_order_relaxed);
            std::this_thread::yield();
        }
    }).detach();
}
// 12.2680: per-present interval histogram. Buckets in ms: <16, 16-17, 17-18, 18-20, 20-25,
// 25-35, 35-50, >=50. Called once per present from the GS present path.
unsigned long long g_store32NoRasNs = 0ull;   // 12.2850
// 12.3075: Store32 net of raster is 12.14 ms/present and CONTAINS VU1's 7.21 (MSCAL is an EE
// store to the VU1 control register), leaving ~4.9 ms never examined (12.3074). The handler
// body is two calls: m_memory.write32 -- which dispatches to the device handlers, including
// the VIF1 path that runs VU1 -- and drainCompletedDmacHandlers. Split them, net of raster.
// =1 times the real regions, =2 is the EMPTY-region control (12.3028's rule).
unsigned long long g_s32WriteNs = 0ull, g_s32DrainNs = 0ull, g_s32SplitN = 0ull;
// 12.3079: every slow-path store is MMIO (12.3078's [storecls]), and ~3.4 ms/present of
// Store32 is neither VU1 nor the VIF path. WHICH registers? Census by address, timed net of
// raster and net of mscal so the VIF1 CHCR row does not simply restate VU1.
struct S32Reg { uint32_t addr; unsigned long long n, ns; };
S32Reg g_s32Reg[64] = {};
unsigned g_s32RegN = 0u;
const bool g_s32census = [] { const char *e = std::getenv("PS2X_S32CENSUS");
                              return e != nullptr && e[0] != '0'; }();
const int g_s32split = [] { const char *e = std::getenv("PS2X_S32SPLIT");
                            return e == nullptr ? 0 : std::atoi(e); }();
// 12.2852: shared so the SAMPLER THREAD can tell whether the guest is inside the VIF1
// CHCR store handler at sample time. A thread_local would be invisible to it.
// 12.2861: the 6.1 ms outside Store32 is guest loads and non-32-bit stores (12.2853). Time them
// together, gated, so the term stops being "everything else".
unsigned long long g_otherMemNs = 0ull, g_otherMemN = 0ull;
extern const bool g_fhOnPub;
namespace { struct OtherMemT {
    std::chrono::steady_clock::time_point t0; bool on;
    OtherMemT() : on(g_fhOnPub) { if (on) t0 = std::chrono::steady_clock::now(); }
    ~OtherMemT() { if (!on) return;
        g_otherMemNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now() - t0).count();
        ++g_otherMemN; }
}; }
#include "runtime/ps2_selftime.h"
#include "runtime/ps2_fmv_player.h"   // 12.3181
namespace ps2x { thread_local unsigned long long g_selfChildNs = 0ull;
                 bool g_selfTimeOn = [] { const char *e = std::getenv("PS2X_SELFTIME");
                                          return e != nullptr && e[0] != '0'; }(); }
bool g_ps2IdleYield = [] { const char *e = std::getenv("PS2X_IDLEYIELD");
                           return e != nullptr && e[0] != '0'; }();   // 12.3123
unsigned long long g_selfIdleYields = 0ull;
unsigned long long g_vsyncWaitNs = 0ull;   // 12.3125
// 12.3202: gated. These were unconditional steady_clock reads on the present path -- a probe
// left live in the shipped build is exactly what 12.2236 and 12.3132 were about.
static const bool g_cpOn = [] { const char *e = std::getenv("PS2X_PRESENT_CP");
                                return e != nullptr && e[0] != '0'; }();
unsigned long long g_drawIters = 0ull;   // 12.3183
unsigned long long g_drawNs = 0ull;   // 12.3184
unsigned long long g_upNs = 0ull, g_upN = 0ull;   // 12.3186
unsigned long long g_pflmNs = 0ull, g_pflmN = 0ull;   // 12.3188
unsigned long long g_initNs = 0ull, g_initN = 0ull;   // 12.3190
unsigned long long g_replayNs = 0ull, g_replayN = 0ull, g_replayOps = 0ull;   // 12.3194
// 12.3192: bisect the HYBRID backend's Present body (gs_hybrid_backend.cpp 530-931).
// Checkpoints sit only at method-body-level braces so every one of them executes.
unsigned long long g_hcNs[8] = {0,0,0,0,0,0,0,0};
static std::chrono::steady_clock::time_point g_hcLast;
void ps2xHybridCheckpoint(int which)
{
    if (!g_cpOn) return;   // 12.3202: same gate
    const auto now = std::chrono::steady_clock::now();
    if (which == 0) { g_hcLast = now; return; }
    if (which > 0 && which < 8)
        g_hcNs[which] += (unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(now - g_hcLast).count();
    g_hcLast = now;
}
// 12.3189: bisect GSCpuBackend::Present. Checkpoint 0 opens the timer at entry; 1..6 close
// successive segments at body-level brace boundaries (lines 10100/10153/10192/10318/10493/10512).
unsigned long long g_cpNs[8] = {0,0,0,0,0,0,0,0};
static std::chrono::steady_clock::time_point g_cpLast;
void ps2xPresentCheckpoint(int which)
{
    if (!g_cpOn) return;
    const auto now = std::chrono::steady_clock::now();
    if (which == 0) { g_cpLast = now; return; }
    if (which > 0 && which < 8)
        g_cpNs[which] += (unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(now - g_cpLast).count();
    g_cpLast = now;
}
unsigned long long g_latchFlushNs = 0ull, g_latchSyncNs = 0ull,
                   g_latchPresentNs = 0ull, g_latchN = 0ull;   // 12.3187
bool g_dgbTimeOn = [] { const char *e = std::getenv("PS2X_DGBTIME");
                        return e != nullptr && e[0] != '0'; }();   // 12.3133: default OFF
bool g_walkProbe = [] { const char *e = std::getenv("PS2X_WALKPROBE");
                        return e != nullptr && e[0] != '0'; }();   // 12.3132: default OFF
unsigned long long g_selfMscal = 0ull, g_selfVif = 0ull, g_selfStore32 = 0ull,
                   g_selfArbDrain = 0ull, g_selfDirect = 0ull, g_selfRaster = 0ull;
unsigned long long g_store32Ns = 0ull, g_store32N = 0ull;   // 12.2684
static unsigned long long g_fhBucket[8] = {};
static std::chrono::steady_clock::time_point g_fhLast{};
const bool g_fhOnPub = [] {
    const char *e = std::getenv("PS2X_FRAMEHIST");
    return e != nullptr && e[0] != '0';
}();
static const bool g_fhOn = [] {
    const char *e = std::getenv("PS2X_FRAMEHIST");
    return e != nullptr && e[0] != '0';
}();
unsigned long long g_presentSeq = 0ull;   // 12.3185: bumped on every GS present

void ps2xNotePresent()
{
    ++g_presentSeq;   // 12.3185: unconditional -- the draw gate needs it even without FRAMEHIST
    if (!g_fhOn) return;
    static unsigned long long s_idx = 0ull;
    ++s_idx;
    const auto now = std::chrono::steady_clock::now();
    if (g_fhLast.time_since_epoch().count() != 0)
    {
        const double ms = std::chrono::duration<double, std::milli>(now - g_fhLast).count();
        int b = 0;
        if (ms >= 50.0)      b = 7;
        else if (ms >= 35.0) b = 6;
        else if (ms >= 25.0) b = 5;
        else if (ms >= 20.0) b = 4;
        else if (ms >= 18.0) b = 3;
        else if (ms >= 17.0) b = 2;
        else if (ms >= 16.0) b = 1;
        ++g_fhBucket[b];
        // 12.2681: per-present deltas of counters that are normally averaged over 100 presents.
        // The previous values must be refreshed on EVERY frame, not only on outliers, or the delta
        // spans from the last hitch instead of the last frame.
        {
            extern unsigned long long g_chainBytes, g_chainKicks, g_vifCodes;
            extern unsigned long long g_phMscalNs, g_phUnpackNs, g_directQw, g_directNs;
            extern std::atomic<unsigned long long> g_gifFmtNs[3];   // 12.2959
            extern unsigned long long g_phVif1Ns, g_phVif1Calls;   // 12.2683
            extern unsigned long long g_phVif1NetNs;   // 12.3077
            static unsigned long long pvn = 0ull;
            extern unsigned long long g_chainSegs;   // 12.2684
            extern unsigned long long g_arbSubmitNs, g_arbDrainNs, g_arbSubmitN;
            extern std::atomic<uint64_t> g_vu1InstrCount;   // 12.2757
            extern unsigned long long g_xgkNs, g_xgkN;   // 12.2758
            extern unsigned long long g_rasterNs, g_rasterN;   // 12.2774
            extern unsigned long long g_phaseNs, g_phaseN;   // 12.2800
            extern unsigned long long g_directNoRasNs, g_arbDrainNoRasNs;   // 12.2842
            extern unsigned long long g_store32NoRasNs;   // 12.2850
            extern unsigned long long g_otherMemNs, g_otherMemN;   // 12.2861
            extern unsigned long long g_phaseNs, g_phaseN;   // 12.2782
            extern unsigned long long g_phase2Ns, g_phase2N;   // 12.2785
            extern unsigned long long g_chainWalkNs;
            static unsigned long long p32=0ull, p32n=0ull;
            extern unsigned long long g_maxCallNs, g_callsOver1ms;
            extern unsigned long long g_walkNs, g_walkN, g_walkMaxNs;
            extern uint32_t g_walkMaxTarget, g_walkMaxElem;
            extern unsigned long long g_c4Ns, g_c4N, g_c4MaxNs;
            extern uint32_t g_c4MaxTarget;
            static unsigned long long pc4=0ull, pc4n=0ull;
            static unsigned long long pwn=0ull, pwc=0ull;
            extern uint32_t g_maxCallPc;
            static unsigned long long pcw=0ull;
            static unsigned long long pas=0ull, pad=0ull, pan=0ull;
            static unsigned long long ps=0ull;
            static unsigned long long pv=0ull, pvc=0ull;
            extern uint64_t g_eeCallNs;                       // guest function time
            extern uint64_t g_eeCallNoRasNs;                  // 12.2804
            extern std::atomic<uint64_t> g_pacingWaitNs;      // deliberate waiting
            extern unsigned long long g_guestCallCount;
            static unsigned long long pe=0ull, pw=0ull, pg=0ull;
            static unsigned long long pb=0ull, pk=0ull, pc=0ull, pm=0ull, pu=0ull, pq=0ull, pd=0ull, pi=0ull, pvi=0ull, pxg=0ull, pxn=0ull, prs=0ull, prn=0ull, pph=0ull, ppn=0ull, pp2=0ull, penr=0ull, pdnr=0ull, padnr=0ull, ps32nr=0ull, pom=0ull, pomn=0ull;
            // 12.3115: IN-PROCESS INTERLEAVED A/B. Alternating the arms every K presents inside
            // ONE run makes thermal drift, background load and run-to-run variance COMMON MODE --
            // they hit both arms equally and cancel in the difference. 12.3114 needed this: its
            // within-arm spread was ~1.1 ms across runs, and its first pair had the wrong sign.
            {
                extern int ps2xVuGetBook();
                extern void ps2xVuSetBook(int);
                extern void ps2xVuAbApply(int, int);
                static const int s_ab = [] { const char *e = std::getenv("PS2X_VUAB");
                                             return e == nullptr ? 0 : std::atoi(e); }();
                if (s_ab > 0 && pb != 0ull)
                {
                    static const int s_bit = [] { const char *e = std::getenv("PS2X_VUABBIT");
                                                  return e == nullptr ? 1 : std::atoi(e); }();
                    static const unsigned long long s_from = [] {
                        const char *e = std::getenv("PS2X_VUABFROM");
                        return e == nullptr ? 380ull : (unsigned long long)std::atoll(e); }();
                    static const int s_sel = [] { const char *e = std::getenv("PS2X_VUABSEL");
                                                 return e == nullptr ? 0 : std::atoi(e); }();
                    static const int s_base = ps2xVuGetBook();
                    // 12.3115c: POOLED MEANS ARE NOT ROBUST. The ABBA null still read +0.82 ms on
                    // its last print because a scene change late in the run lifted both arms from
                    // 16.6 to 20.3 ms and did not lift them equally. So difference WITHIN each ABBA
                    // block -- A and B are then minutes apart at most -- and treat each block delta
                    // as one sample. That yields a mean AND an sd, which every frame measurement
                    // this session has lacked.
                    // 12.3135: the frame metric cannot resolve 0.2-0.4 ms (12.3134 withdrew a
                    // win over exactly that). VU1 ns/instr has a ~1.7 ns same-binary floor, which
                    // at 45,900 instr/present is ~0.08 ms/present -- 4x finer. Accumulate the VU1
                    // self-time and instruction count PER ARM so the same interleaved run reports
                    // both metrics, and VU1-internal changes can be judged on the sharper one.
                    // 12.3147: per-arm VUPAIRT accumulation. ns/iter needs NO instruction
                    // counter, so it survives flipping VURATE -- which is exactly the quantity
                    // 12.3146 could not settle, because the ns/instr metric divides by a counter
                    // that the flip switches off.
                    static unsigned long long s_armPNs[2] = {0ull, 0ull};
                    static unsigned long long s_armPN[2] = {0ull, 0ull};
                    static unsigned long long ppNs = 0ull, ppN = 0ull;
                    static unsigned long long s_armNs[2] = {0ull, 0ull};
                    static unsigned long long s_armIn[2] = {0ull, 0ull};
                    static unsigned long long pmsc = 0ull, pinstr = 0ull;
                    static double s_ssum[4] = {0.0, 0.0, 0.0, 0.0};
                    static unsigned long long s_scnt[4] = {0ull, 0ull, 0ull, 0ull};
                    static unsigned long long s_blk = ~0ull;
                    static int s_cur = -1;
                    static double s_mean = 0.0, s_m2 = 0.0;
                    static unsigned long long s_nb = 0ull;
                    const unsigned long long seg = s_idx / (unsigned long long)s_ab;
                    const int pos = (int)(seg & 3ull);
                    const unsigned long long blk = seg >> 2;
                    const int arm = (pos == 0 || pos == 3) ? 0 : 1;   // ABBA
                    // 12.3125: the metric is COMPUTE. Subtract the guest's vsync spin as
                    // well as the rasteriser -- a wall-clock wait inside the metric absorbs
                    // real wins and reports them as nulls (12.3124).
                    static unsigned long long pvs = 0ull;
                    const double vsw = (double)(g_vsyncWaitNs - pvs) / 1.0e6;
                    pvs = g_vsyncWaitNs;
                    const double budget = ms - (double)(g_rasterNs - prs) / 1.0e6 - vsw;
                    if (blk != s_blk)
                    {
                        if (s_blk != ~0ull && s_scnt[0] && s_scnt[1] && s_scnt[2] && s_scnt[3])
                        {
                            const double a = (s_ssum[0] / (double)s_scnt[0] +
                                              s_ssum[3] / (double)s_scnt[3]) * 0.5;
                            const double b = (s_ssum[1] / (double)s_scnt[1] +
                                              s_ssum[2] / (double)s_scnt[2]) * 0.5;
                            const double d = a - b;
                            ++s_nb;
                            const double prev = s_mean;
                            s_mean += (d - s_mean) / (double)s_nb;
                            s_m2 += (d - prev) * (d - s_mean);
                            const double sd = (s_nb > 1ull) ? std::sqrt(s_m2 / (double)(s_nb - 1ull)) : 0.0;
                            const double se = (s_nb > 1ull) ? sd / std::sqrt((double)s_nb) : 0.0;
                            std::fprintf(stderr,
                                "%c[vuab] sel=%d bit=0x%X block %llu: A-B = %+.3f ms | running %+.3f "
                                "+/- %.3f ms (sd %.3f, n=%llu blocks)%c",
                                10, s_sel, s_bit, s_nb, d, s_mean, se, sd, s_nb, 10);
                            if (s_armPN[0] > 0ull && s_armPN[1] > 0ull)
                            {
                                const double pA = (double)s_armPNs[0] / (double)s_armPN[0];
                                const double pB = (double)s_armPNs[1] / (double)s_armPN[1];
                                std::fprintf(stderr,
                                    "[vuab-pair] A=%.2f ns/iter (%llu iters) | B=%.2f ns/iter "
                                    "(%llu iters) | A-B = %+.2f ns/iter%c",
                                    pA, s_armPN[0], pB, s_armPN[1], pA - pB, 10);
                            }
                            if (s_armIn[0] > 0ull && s_armIn[1] > 0ull)
                            {
                                const double nsA = (double)s_armNs[0] / (double)s_armIn[0];
                                const double nsB = (double)s_armNs[1] / (double)s_armIn[1];
                                std::fprintf(stderr,
                                    "[vuab-ns] VU1 A=%.2f ns/instr (%llu instr) | B=%.2f ns/instr "
                                    "(%llu instr) | A-B = %+.2f ns/instr%c",
                                    nsA, s_armIn[0], nsB, s_armIn[1], nsA - nsB, 10);
                            }
                        }
                        s_ssum[0] = s_ssum[1] = s_ssum[2] = s_ssum[3] = 0.0;
                        s_scnt[0] = s_scnt[1] = s_scnt[2] = s_scnt[3] = 0ull;
                        s_blk = blk;
                    }
                    // first present of a segment carries the switch transient -- dropped by design
                    {
                        // 12.3135b: g_selfMscal only fills when PS2X_SELFTIME is on; g_phMscalNs
                        // always accumulates. It is inclusive of xgkick, which is common-mode
                        // across the arms and therefore cancels in the difference.
                        // 12.3135c: mscal is INCLUSIVE of xgkick, which contains the rasteriser
                        // -- raw it reads 6,277 ns/instr. Subtract xgkick, the same correction
                        // 12.3119 cross-checked against the instruction count (6.02 vs 5.19 ms).
                        const unsigned long long mnow = g_phMscalNs - g_xgkNs;
                        const unsigned long long dns = (mnow > pmsc) ? (mnow - pmsc) : 0ull;
                        const unsigned long long din =
                            g_vu1InstrCount.load(std::memory_order_relaxed) - pinstr;
                        pmsc = mnow;
                        pinstr = g_vu1InstrCount.load(std::memory_order_relaxed);
                        {
                            extern unsigned long long g_prNs, g_prN;
                            const unsigned long long dpn = g_prNs - ppNs;
                            const unsigned long long dpc = g_prN - ppN;
                            ppNs = g_prNs; ppN = g_prN;
                            if (s_idx >= s_from && arm == s_cur)
                            { s_armPNs[arm] += dpn; s_armPN[arm] += dpc; }
                        }
                        if (s_idx >= s_from && arm == s_cur)
                        { s_armNs[arm] += dns; s_armIn[arm] += din; }
                    }
                    if (s_idx >= s_from && arm == s_cur)
                    {
                        s_ssum[pos] += budget;
                        ++s_scnt[pos];
                    }
                    if (arm != s_cur)
                    {
                        s_cur = arm;
                        // 12.3116: VUABSEL picks WHAT to flip. 0 = a VUBOOK bit (12.3115),
                        // 1..5 = the banked knobs anypend/nopskip/fmacfast/flaggate/tracebat.
                        // 12.3123: sel 6 flips the idle-loop yield. Arm A = whatever the
                        // environment set (normally ON), arm B = the old spin-to-checkpoint.
                        // 12.3134: sel 11 = BOTH leftover probes at once
                        if (s_sel == 11)     { g_dgbTimeOn = (arm != 0); g_walkProbe = (arm != 0); }
                        else if (s_sel == 10) g_dgbTimeOn   = (arm != 0);   // 12.3133
                        else if (s_sel == 9) g_walkProbe    = (arm != 0);   // 12.3132
                        else if (s_sel == 6) g_ps2IdleYield = (arm == 0);
                        else if (s_sel != 0) ps2xVuAbApply(s_sel, arm);
                        else            ps2xVuSetBook(arm != 0 ? (s_base ^ s_bit) : s_base);
                    }
                }
            }
            {   // 12.3121: the ONLY additive decomposition of the budget in this runtime
                static unsigned long long pm2=0ull, pv2=0ull, ps2=0ull, pa2=0ull, pd2=0ull, pr2=0ull;
                static unsigned long long pvs2 = 0ull;
                if (pb != 0ull)
                {
                    { extern unsigned long long g_drawIters; static unsigned long long pdi=0ull;
                      extern unsigned long long g_drawNs; static unsigned long long pdn=0ull;
                      extern unsigned long long g_upNs, g_upN; static unsigned long long pun=0ull, punN=0ull;
                      std::fprintf(stderr, "%c[draw] present=%llu iterations=%llu drawMs=%.3f"
                                           " uploadMs=%.3f uploads=%llu%c",
                                   10, s_idx, g_drawIters - pdi,
                                   (double)(g_drawNs - pdn) / 1.0e6,
                                   (double)(g_upNs - pun) / 1.0e6, g_upN - punN, 10);
                      pdi = g_drawIters; pdn = g_drawNs; pun = g_upNs; punN = g_upN;
                      extern unsigned long long g_latchFlushNs, g_latchSyncNs, g_latchPresentNs, g_latchN;
                      static unsigned long long pf=0ull, ps_=0ull, pp=0ull, pn=0ull;
                      std::fprintf(stderr, "[latch] present=%llu n=%llu flushMs=%.2f syncMs=%.2f presentMs=%.2f%c",
                                   s_idx, g_latchN - pn,
                                   (double)(g_latchFlushNs - pf) / 1.0e6,
                                   (double)(g_latchSyncNs - ps_) / 1.0e6,
                                   (double)(g_latchPresentNs - pp) / 1.0e6, 10);
                      { extern unsigned long long g_pflmNs, g_pflmN;
                        static unsigned long long pl=0ull, pln=0ull;
                        std::fprintf(stderr, "[pflm] present=%llu n=%llu localMemMs=%.2f%c",
                                     s_idx, g_pflmN - pln, (double)(g_pflmNs - pl) / 1.0e6, 10);
                        pl = g_pflmNs; pln = g_pflmN; }
                      { extern unsigned long long g_initNs, g_initN;
                        static unsigned long long pi=0ull, pin=0ull;
                        std::fprintf(stderr, "[init] present=%llu n=%llu initMs=%.2f%c",
                                     s_idx, g_initN - pin, (double)(g_initNs - pi) / 1.0e6, 10);
                        pi = g_initNs; pin = g_initN; }
                      { extern unsigned long long g_cpNs[8]; static unsigned long long pc[8]={0,0,0,0,0,0,0,0};
                        std::fprintf(stderr, "[cp] present=%llu seg1=%.1f seg2=%.1f seg3=%.1f"
                                             " seg4=%.1f seg5=%.1f seg6=%.1f%c", s_idx,
                                     (double)(g_cpNs[1]-pc[1])/1e6, (double)(g_cpNs[2]-pc[2])/1e6,
                                     (double)(g_cpNs[3]-pc[3])/1e6, (double)(g_cpNs[4]-pc[4])/1e6,
                                     (double)(g_cpNs[5]-pc[5])/1e6, (double)(g_cpNs[6]-pc[6])/1e6, 10);
                        std::fprintf(stderr, "[cp7] present=%llu seg7=%.1f%c", s_idx,
                                     (double)(g_cpNs[7]-pc[7])/1e6, 10);
                        { extern unsigned long long g_hcNs[8]; static unsigned long long ph[8]={0,0,0,0,0,0,0,0};
                          std::fprintf(stderr, "[hyb] present=%llu h1=%.1f h2=%.1f h3=%.1f h4=%.1f h5=%.1f%c",
                                       s_idx, (double)(g_hcNs[1]-ph[1])/1e6, (double)(g_hcNs[2]-ph[2])/1e6,
                                       (double)(g_hcNs[3]-ph[3])/1e6, (double)(g_hcNs[4]-ph[4])/1e6,
                                       (double)(g_hcNs[5]-ph[5])/1e6, 10);
                          { extern unsigned long long g_replayNs, g_replayN, g_replayOps;
                            static unsigned long long pr_=0ull, prn=0ull, pro=0ull;
                            std::fprintf(stderr, "[replay] present=%llu n=%llu ms=%.1f ops=%llu%c",
                                         s_idx, g_replayN - prn, (double)(g_replayNs - pr_) / 1.0e6,
                                         g_replayOps - pro, 10);
                            pr_ = g_replayNs; prn = g_replayN; pro = g_replayOps; }
                          std::fprintf(stderr, "[hyb2] present=%llu h6=%.1f h7=%.1f%c", s_idx,
                                       (double)(g_hcNs[6]-ph[6])/1e6, (double)(g_hcNs[7]-ph[7])/1e6, 10);
                          for (int i=0;i<8;++i) ph[i]=g_hcNs[i]; }
                        for (int i=0;i<8;++i) pc[i]=g_cpNs[i]; }
                      pf = g_latchFlushNs; ps_ = g_latchSyncNs; pp = g_latchPresentNs; pn = g_latchN; }
                    { extern unsigned long long g_dgbCount; static unsigned long long pdgb=0ull;
                      std::fprintf(stderr, "%c[dgb] present=%llu indirect dispatches=%llu%c",
                                   10, s_idx, g_dgbCount - pdgb, 10); pdgb = g_dgbCount; }
                    std::fprintf(stderr, "%c[vsw] present=%llu vsw=%.3f ms%c", 10, s_idx,
                                 (double)(g_vsyncWaitNs - pvs2) / 1.0e6, 10);
                    pvs2 = g_vsyncWaitNs;
                }
                if (ps2x::g_selfTimeOn && pb != 0ull)
                {
                    const double M=(double)(g_selfMscal-pm2)/1e6, V=(double)(g_selfVif-pv2)/1e6,
                                 S=(double)(g_selfStore32-ps2)/1e6, A=(double)(g_selfArbDrain-pa2)/1e6,
                                 D=(double)(g_selfDirect-pd2)/1e6, R=(double)(g_selfRaster-pr2)/1e6;
                    std::fprintf(stderr,
                        "%c[self] present=%llu frame=%.2f | mscal=%.2f vif=%.2f store32=%.2f "
                        "arbDrain=%.2f direct=%.2f raster=%.2f | SUM=%.2f (%.0f%% of frame)%c",
                        10, s_idx, ms, M, V, S, A, D, R, M+V+S+A+D+R,
                        ms > 0.0 ? 100.0*(M+V+S+A+D+R)/ms : 0.0, 10);
                    pm2=g_selfMscal; pv2=g_selfVif; ps2=g_selfStore32;
                    pa2=g_selfArbDrain; pd2=g_selfDirect; pr2=g_selfRaster;
                }
            }
            if (ms >= 20.0 && pb != 0ull)
            {
                std::fprintf(stderr,
                    "%c[hitch] present=%llu (mod100=%llu) %.1f ms | chainBytes=%llu kicks=%llu vifCodes=%llu | mscal=%.2fms"
                    " unpack=%.2fms vu1i=%llu xgk=%.2fms n=%llu ras=%.2fms rn=%llu ph=%.2fms pn=%llu ex=%.2fms eenr=%.2fms | directQw=%llu directSubmit=%.2fms | IMAGE=%.2fms"
                    " || eeCall=%.2fms pacingWait=%.2fms guestCalls=%llu"
                    " || processVIF1Data=%.2fms vifNET=%.2fms n=%llu chainSegs=%llu"
                    " || arbSubmit=%.2fms n=%llu arbDrain=%.2fms chainWalk=%.2fms"
                    " || Store32=%.2fms n=%llu || maxCall=%.2fms@0x%08X over1ms=%llu"
                    " || walk=%.2fms n=%llu max=%.2fms tgt=0x%08X elem=0x%08X"
                    " || s32w=%.2fms s32drain=%.2fms n=%llu"
                    " || c4=%.2fms n=%llu max=%.2fms tgt=0x%08X || dsNR=%.2fms adNR=%.2fms s32NR=%.2fms othr=%.2fms n=%llu%c",
                    10, s_idx, s_idx % 100ull, ms,
                    g_chainBytes - pb, g_chainKicks - pk, g_vifCodes - pc,
                    (double)(g_phMscalNs - pm) / 1.0e6, (double)(g_phUnpackNs - pu) / 1.0e6,
                    (unsigned long long)(g_vu1InstrCount.load(std::memory_order_relaxed) - pvi),
                    (double)(g_xgkNs - pxg) / 1.0e6, (unsigned long long)(g_xgkN - pxn),
                    (double)(g_rasterNs - prs) / 1.0e6, (unsigned long long)(g_rasterN - prn),
                    (double)(g_phaseNs - pph) / 1.0e6, (unsigned long long)(g_phaseN - ppn),
                    (double)(g_phase2Ns - pp2) / 1.0e6,
                    (double)(g_eeCallNoRasNs - penr) / 1.0e6,
                    g_directQw - pq, (double)(g_directNs - pd) / 1.0e6,
                    (double)(g_gifFmtNs[2].load(std::memory_order_relaxed) - pi) / 1.0e6,
                    (double)(g_eeCallNs - pe) / 1.0e6,
                    (double)((double)g_pacingWaitNs.load(std::memory_order_relaxed) - (double)pw) / 1.0e6,
                    g_guestCallCount - pg,
                    (double)(g_phVif1Ns - pv) / 1.0e6,
                    (double)(g_phVif1NetNs - pvn) / 1.0e6, g_phVif1Calls - pvc,
                    g_chainSegs - ps,
                    (double)(g_arbSubmitNs - pas) / 1.0e6, g_arbSubmitN - pan,
                    (double)(g_arbDrainNs - pad) / 1.0e6,
                    (double)(g_chainWalkNs - pcw) / 1.0e6,
                    (double)(g_store32Ns - p32) / 1.0e6, g_store32N - p32n,
                    (double)g_maxCallNs / 1.0e6, g_maxCallPc, g_callsOver1ms,
                    (double)(g_walkNs - pwn) / 1.0e6, g_walkN - pwc,
                    (double)g_walkMaxNs / 1.0e6, g_walkMaxTarget, g_walkMaxElem,
                    (double)g_s32WriteNs / 1.0e6, (double)g_s32DrainNs / 1.0e6, g_s32SplitN,
                    (double)(g_c4Ns - pc4) / 1.0e6, g_c4N - pc4n,
                    (double)g_c4MaxNs / 1.0e6, g_c4MaxTarget,
                    (double)(g_directNoRasNs - pdnr) / 1.0e6,
                    (double)(g_arbDrainNoRasNs - padnr) / 1.0e6,
                    (double)(g_store32NoRasNs - ps32nr) / 1.0e6,
                    (double)(g_otherMemNs - pom) / 1.0e6, (unsigned long long)(g_otherMemN - pomn), 10);
                std::fflush(stderr);
            }
            // 12.2682: dump the instruction profile for THIS frame if it hitched, then clear
            // so the next frame starts fresh. Normal frames are discarded unprinted.
            // 12.2685: the eeprof windowing is REMOVED -- g_dgbProf is an unordered_map written by
            // the guest thread, and clearing it from the present thread is a data race that killed
            // the run at present 100. The sampler's histogram is a plain vector of counters and is
            // safe to reset this way; a container with structure is not.
            if (ms >= 20.0) { extern void ps2xDumpSampler(); ps2xDumpSampler(); }
            else            { extern void ps2xResetSampler(); ps2xResetSampler(); }
            pc4=g_c4Ns; pc4n=g_c4N; g_c4MaxNs=0ull;
            pwn=g_walkNs; pwc=g_walkN; g_walkMaxNs=0ull;
            g_maxCallNs = 0ull; g_maxCallPc = 0u; g_callsOver1ms = 0ull;
            p32=g_store32Ns; p32n=g_store32N;
            pcw=g_chainWalkNs;
            pas=g_arbSubmitNs; pad=g_arbDrainNs; pan=g_arbSubmitN;
            ps=g_chainSegs;
            pv=g_phVif1Ns; pvc=g_phVif1Calls;
            pe=g_eeCallNs; pw=(unsigned long long)g_pacingWaitNs.load(std::memory_order_relaxed);
            pg=g_guestCallCount;
            pb=g_chainBytes; pk=g_chainKicks; pc=g_vifCodes; pm=g_phMscalNs;
            pu=g_phUnpackNs; pq=g_directQw; pd=g_directNs; pi=g_gifFmtNs[2].load(std::memory_order_relaxed);
            pvi=g_vu1InstrCount.load(std::memory_order_relaxed);
            pxg=g_xgkNs; pxn=g_xgkN;
            prs=g_rasterNs; prn=g_rasterN;
            pph=g_phaseNs; ppn=g_phaseN;
            pdnr=g_directNoRasNs; padnr=g_arbDrainNoRasNs; ps32nr=g_store32NoRasNs;
            pvn=g_phVif1NetNs;   // 12.3077
            if (g_s32census)   // 12.3079: which MMIO registers, and what they cost
            {   for (unsigned k = 0; k < g_s32RegN; ++k)
                {   if (g_s32Reg[k].ns < 50000000ull) continue;   // >= 50 ms cumulative
                    std::fprintf(stderr, "[s32reg] pa=0x%08X n=%llu net=%.1f ms%c",
                                 g_s32Reg[k].addr, g_s32Reg[k].n,
                                 (double)g_s32Reg[k].ns / 1.0e6, 10); }
                std::fflush(stderr); }
            pom=g_otherMemNs; pomn=g_otherMemN;
            pph=g_phaseNs; ppn=g_phaseN;
            pp2=g_phase2Ns;
            penr=g_eeCallNoRasNs;
            { extern void ps2xDumpVuProg(); static unsigned long long np=0ull;
              if ((++np % 50ull) == 0ull) ps2xDumpVuProg(); }
        }
    }
    g_fhLast = now;
}
void ps2xDumpFrameHist()
{
    if (!g_fhOn) return;
    unsigned long long tot = 0ull;
    for (int i = 0; i < 8; ++i) tot += g_fhBucket[i];
    if (tot == 0ull) return;
    static const char *nm[8] = {"<16", "16-17", "17-18", "18-20", "20-25", "25-35", "35-50", ">=50"};
    std::fprintf(stderr, "\n[framehist] n=%llu |", tot);
    for (int i = 0; i < 8; ++i)
        if (g_fhBucket[i])
            std::fprintf(stderr, "  %s:%llu(%.1f%%)", nm[i], g_fhBucket[i],
                         100.0 * (double)g_fhBucket[i] / (double)tot);
    std::fprintf(stderr, "\n");
    for (int i = 0; i < 8; ++i) g_fhBucket[i] = 0ull;
    std::fflush(stderr);
}

// 12.2682: clear the sample histogram without printing, so it can be accumulated PER FRAME and
// dumped only for the 2% that hitch (12.2681). The instrument has to match the question's shape.
void ps2xResetSampler()
{
    if (!g_sampOn || g_sampHist.empty()) return;
    std::fill(g_sampHist.begin(), g_sampHist.end(), 0u);
    g_sampTotal.store(0ull, std::memory_order_relaxed);
    g_sampNull.store(0ull, std::memory_order_relaxed);
}

void ps2xDumpSampler()
{
    if (!g_sampOn || g_sampHist.empty()) return;
    std::vector<std::pair<uint32_t, uint32_t>> v;
    for (uint32_t i = 0; i < g_sampHist.size(); ++i)
        if (g_sampHist[i]) v.emplace_back(i << 2, g_sampHist[i]);
    std::sort(v.begin(), v.end(), [](const std::pair<uint32_t, uint32_t> &a,
                                     const std::pair<uint32_t, uint32_t> &b)
              { return a.second > b.second; });
    // 12.2677: the sampler thread keeps running during this dump, so g_sampTotal and the histogram
    // are read at different instants -- which produced a per-PC share of 108.84%, i.e. more samples
    // in one bucket than the reported total. Derive the total FROM the snapshot instead, so the
    // percentages are self-consistent by construction whatever the sampler did meanwhile.
    double tot = 0.0;
    for (const auto &e : v) tot += (double)e.second;
    if (g_sampNoRast)   // 12.2867
    {
        const double sk = (double)g_sampRastSkip.load(std::memory_order_relaxed);
        std::fprintf(stderr,
            "\n[sampnorast] kept=%.0f rasterSkipped=%.0f -> %.1f%% of EE-thread samples are"
            " rasterisation; the histogram below is the OTHER %.1f%%\n",
            tot, sk, 100.0 * sk / ((tot + sk) > 0.0 ? (tot + sk) : 1.0),
            100.0 * tot / ((tot + sk) > 0.0 ? (tot + sk) : 1.0));
    }
    std::fprintf(stderr, "\n[eesample] samples=%.0f nullSamples=%llu distinctPc=%zu\n",
                 tot, (unsigned long long)g_sampNull.load(std::memory_order_relaxed), v.size());
    std::fprintf(stderr, "\n[fieldwatch] 0x0018E9C0+0xC: zero=%llu set=%llu transitions=%llu\n",
                 (unsigned long long)g_fwZero.load(std::memory_order_relaxed),
                 (unsigned long long)g_fwSet.load(std::memory_order_relaxed),
                 (unsigned long long)g_fwTrans.load(std::memory_order_relaxed));
    if (g_fwN)
    {
        std::fprintf(stderr, "\n[fwpc] guest pc when 0x0018E9CC changes: %d |", g_fwN);
        for (int k = 0; k < g_fwN; ++k)
            std::fprintf(stderr, " 0x%08X:%llu", g_fwPc[k], g_fwPcC[k]);
        std::fprintf(stderr, "\n");
    }
    if (g_raN)
    {
        std::fprintf(stderr, "\n[pollra] callers of the 0x0012C760 poll: %d |", g_raN);
        for (int k = 0; k < g_raN; ++k)
            std::fprintf(stderr, " ra=0x%08X:%llu", g_raV[k], g_raC[k]);
        std::fprintf(stderr, "\n");
    }
    if (g_pollN)
    {
        std::fprintf(stderr, "\n[poll] distinct a0 at 0x0012C760: %d |", g_pollN);
        for (int k = 0; k < g_pollN; ++k)
            std::fprintf(stderr, " 0x%08X:%llu", g_pollA0[k], g_pollCnt[k]);
        std::fprintf(stderr, "\n");
    }
    for (size_t i = 0; i < v.size() && i < 24u; ++i)
        std::fprintf(stderr, "  pc=0x%08X  %6.2f%%  n=%u\n",
                     v[i].first, 100.0 * (double)v[i].second / (tot > 0.0 ? tot : 1.0), v[i].second);
    // 12.2658: RESET, so each report covers only the last 100 presents. 12.2657: this sampler was
    // cumulative from process start while every other figure in this runtime is a field-only
    // increment, and mixing the two produced a wrong diagnosis three sections running.
    std::fill(g_sampHist.begin(), g_sampHist.end(), 0u);
    g_sampTotal.store(0ull, std::memory_order_relaxed);
    g_sampNull.store(0ull, std::memory_order_relaxed);
    std::fflush(stderr);
}
// 12.2685: clear the per-entry profile without printing, so it can be windowed to hitch frames.
void ps2xResetEeProf()
{
    if (!g_dgbProfOn) return;
    g_dgbProf.clear();
}

void ps2xDumpEeProf()
{
    if (!g_dgbProfOn || g_dgbProf.empty()) return;
    std::vector<std::pair<uint32_t, DgbProfEntry>> v(g_dgbProf.begin(), g_dgbProf.end());
    std::sort(v.begin(), v.end(), [](const std::pair<uint32_t, DgbProfEntry> &a,
                                     const std::pair<uint32_t, DgbProfEntry> &b)
              { return a.second.self > b.second.self; });
    double tot = 0.0;
    for (const auto &e : v) tot += (double)e.second.self;
    std::fprintf(stderr, "\n[eeself] distinct=%zu totalSelf=%.1f ms\n", v.size(), tot / 1.0e6);
    for (size_t i = 0; i < v.size() && i < 20u; ++i)
        std::fprintf(stderr, "  pc=0x%08X  self=%8.1f ms  %5.1f%%  calls=%llu  avg=%.2f us\n",
                     v[i].first, (double)v[i].second.self / 1.0e6,
                     100.0 * (double)v[i].second.self / (tot > 0.0 ? tot : 1.0),
                     v[i].second.calls,
                     (double)v[i].second.self / 1.0e3 / (double)v[i].second.calls);
    g_dgbProf.clear();   // 12.2685: window
    std::fflush(stderr);
}
// PS2X_CALLS=<lo>,<hi>,<word>[,<max>] (hex): log every dispatched call into [lo,hi) with its arguments and the
// guest word at <word> -- e.g. 3d90d0,3e0000,3f5350 follows a battle AI script (its read pointer).
static uint32_t g_callsLo = 0, g_callsHi = 0, g_callsWord = 0, g_callsLeft = 0;
static const bool g_calls = []
{
    const char *e = std::getenv("PS2X_CALLS");
    g_callsLeft = 0x4000;
    return e != nullptr && std::sscanf(e, "%x,%x,%x,%x", &g_callsLo, &g_callsHi, &g_callsWord, &g_callsLeft) >= 3;
}();
static const uint64_t g_callsFrom = [] { const char *e = std::getenv("PS2X_CALLSFROM"); return e ? std::strtoull(e, nullptr, 10) : 0ull; }();       // first tick that is logged
extern std::atomic<uint64_t> g_eeVBlanks;                            // Kernel/EeScheduler.cpp
bool playerHooks(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &to, uint32_t from);      // player_hooks.cpp
bool g_debugPanelSeen = false;                          // the window of F1 (ps2_debug_panel.cpp)
bool PS2Runtime::dispatchGuestBranch(uint8_t *rdram,
                                     R5900Context *ctx,
                                     uint32_t targetPc,
                                     uint32_t sourcePc,
                                     uint32_t fallthroughPc,
                                     GuestBranchKind kind,
                                     const char *debugName)
{
    ++g_dgbCount;   // 12.2629: plain non-atomic; guest execution is single-threaded (12.1281)
    if (g_calls && targetPc >= g_callsLo && targetPc < g_callsHi && g_callsLeft != 0 && g_eeVBlanks >= g_callsFrom)
    {
        --g_callsLeft;
        uint32_t v = 0;
        std::memcpy(&v, rdram + (g_callsWord & 0x01FFFFFCu), 4);
        std::fprintf(stderr, "[call] %x from %x t %llu a0 %x a1 %x a2 %x a3 %x f12 %g v0 %x v1 %x word %x\n", targetPc, sourcePc, (unsigned long long)g_eeVBlanks.load(),
                     GPR_U32(ctx, 4), GPR_U32(ctx, 5), GPR_U32(ctx, 6), GPR_U32(ctx, 7), ctx->f[12], GPR_U32(ctx, 2), GPR_U32(ctx, 3), v);
    }
    const bool isCall = (kind == GuestBranchKind::DirectCall || kind == GuestBranchKind::IndirectCall);
    if (playerHooks(rdram, ctx, this, targetPc, sourcePc))      // done by us: on behind the call, or at ra after a jump (virtual functions go through a thunk)
    {
        if (isCall) { ctx->pc = fallthroughPc; return true; }
        ctx->pc = GPR_U32(ctx, 31); return false;
    }
    ctx->pc = targetPc;

    // PS2X_PROFILE=1: how often each function is called, to port_profile.csv
    {
        static const bool s_prof = [] {
            const char *e = std::getenv("PS2X_PROFILE");
            return e != nullptr && e[0] != '0';
        }();
        // Both call forms -- DirectCall (jal) and IndirectCall (jalr) -- count as a function entry.
        // The enum has no plain `Call`; the members are DirectJump/DirectCall/IndirectJump/
        // IndirectCall/Return (ps2_runtime.h:435-442), verified rather than assumed (rule vi).
        if (s_prof && (kind == GuestBranchKind::DirectCall || kind == GuestBranchKind::IndirectCall))
        {
            static std::mutex s_pmtx;
            static std::unordered_map<uint32_t, uint64_t> s_hits;
            static uint64_t s_total = 0ull;
            std::lock_guard<std::mutex> pl(s_pmtx);
            ++s_hits[targetPc];
            if ((++s_total % 2000000ull) == 0ull)
            {
                std::vector<std::pair<uint32_t, uint64_t>> v(s_hits.begin(), s_hits.end());
                std::sort(v.begin(), v.end(),
                          [](const auto &a, const auto &b) { return a.second > b.second; });
                // ⚠ WRITE THE **FULL** SET TO A FILE, not a top-N to the log. A top-25 print
                // cannot answer "does the port ever call function X" -- absence from it is absence
                // from a ranking, not from the run, and that is the same first-N trap that has
                // cost this session repeatedly. The CSV is meant to be SET-DIFFERENCED against
                // pcsx2_trace_samples.csv's function list: functions hardware executes and the port
                // never enters are missing features, which is the one question this profile can
                // answer soundly (call counts and PC samples are NOT comparable as weights).
                std::fprintf(stderr, "\n[profile] --- %llu calls, %zu distinct -> port_profile.csv ---\n",
                             (unsigned long long)s_total, v.size());
                if (FILE *f = std::fopen("port_profile.csv", "w"))
                {
                    std::fprintf(f, "addr,calls\n");
                    for (const auto &e : v)
                        std::fprintf(f, "0x%08X,%llu\n", e.first, (unsigned long long)e.second);
                    std::fclose(f);
                }
                const size_t lim = v.size() < 10u ? v.size() : 10u;
                for (size_t i = 0u; i < lim; ++i)
                    std::fprintf(stderr, "    %8.3f%%  %10llu  func_%08X\n",
                                 100.0 * (double)v[i].second / (double)s_total,
                                 (unsigned long long)v[i].second, v[i].first);
            }
        }
    }

    // Every inter-function transfer is also a deterministic EE safe point.
    // Backward edges inside generated functions use eeCheckpointDue(), while
    // this charge bounds straight-line call chains that have no local loop.
    if (m_eeScheduler && m_eeScheduler->checkpointDue(EeScheduler::kGuestDispatchCycles)) return false;

    if (!isCall)
    {
        if (!hasFunction(targetPc))
        {
            reportMissingFunction(rdram, ctx, targetPc, sourcePc, kind, debugName);
        }

        ctx->pc = targetPc;
        return false;
    }

    if (!hasFunction(targetPc))
    {
        reportMissingFunction(rdram, ctx, targetPc, sourcePc, kind, debugName);

        const MissingFunctionPolicy policy = missingFunctionPolicy();

        if (policy == MissingFunctionPolicy::SkipCallDebug && isCall)
        {
            ctx->pc = fallthroughPc;
            return true;
        }

        if (policy == MissingFunctionPolicy::ContinueToTarget)
        {
            ctx->pc = targetPc;
            return true;
        }

        return false;
    }

    RecompiledFunction targetFn = lookupFunction(targetPc);
    const uint32_t entryPc = ctx->pc;
    const uint32_t spBefore = static_cast<uint32_t>(PS2_EXTRACT_EPI32_0(ctx->r[29]));
    // 12.2686: time the registry walker's per-element dispatch WITHOUT forking the control flow.
    // The first attempt duplicated this call site and skipped the post-call logic below, which
    // changed behaviour: the hitches vanished and every frame slowed to 17-18 ms. A probe that
    // reroutes the code it measures is not a probe.
    const bool _isC4 = (sourcePc >= 0x002C4BE0u && sourcePc < 0x002C4F4Cu);
    // 12.3133: this clock read was UNCONDITIONAL -- one steady_clock::now() on EVERY guest
    // indirect call in the game, serving two PC-specific probes (World_Update 0x002C4BE0 and the 0x0013A0A8
    // walker) that are only read when their census prints. Same class as 12.3132's probe but on
    // a broader path: every jalr, not just the entity loop's.
    const bool _isWalk = (sourcePc == 0x0013A0A8u);
    const bool _dgbTime = g_dgbTimeOn && (_isC4 || _isWalk);
    const uint32_t _walkElem = (_dgbTime && _isWalk) ? (uint32_t)PS2_EXTRACT_EPI32_0(ctx->r[4]) : 0u;
    const auto _w0 = _dgbTime ? std::chrono::steady_clock::now()
                              : std::chrono::steady_clock::time_point{};
    if (g_dgbProfOn)
    {
        DgbFrame prof(targetPc);
        targetFn(rdram, ctx, this);
    }
    else
        targetFn(rdram, ctx, this);
    if (_dgbTime && _isC4)
    {
        const unsigned long long _cns = (unsigned long long)
            std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - _w0).count();
        g_c4Ns += _cns; ++g_c4N;
        if (_cns > g_c4MaxNs) { g_c4MaxNs = _cns; g_c4MaxTarget = targetPc; }
    }
    if (_dgbTime && _isWalk)
    {
        const unsigned long long _wns = (unsigned long long)
            std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - _w0).count();
        g_walkNs += _wns; ++g_walkN;
        if (_wns > g_walkMaxNs) { g_walkMaxNs = _wns; g_walkMaxTarget = targetPc; g_walkMaxElem = _walkElem; }
    }

    if (isStopRequested() || ctx->pc == 0u) return false;

    // A call has returned when the stack is back where it was, not merely when the pc is the return address: every
    // level of a recursive function has the same return address and the same entry. A level that was paused there
    // (time slice over) used to count as finished, its stack frame was lost and the main thread ended up in data.
    const bool stackBack = static_cast<uint32_t>(PS2_EXTRACT_EPI32_0(ctx->r[29])) == spBefore;
    if (ctx->pc == entryPc && stackBack)
    {
        ctx->pc = fallthroughPc;
    }

    // Generated code does "if (!dispatchGuestBranch(...)) return;": false takes the whole nest of calls apart, back to the scheduler, which goes on at ctx->pc.
    return ctx->pc == fallthroughPc && stackBack;
}

void PS2Runtime::SignalException(R5900Context *ctx, PS2Exception exception)
{
    if (exception == EXCEPTION_INTEGER_OVERFLOW)
    {
        HandleIntegerOverflow(ctx);
        return;
    }

    raiseCop0Exception(ctx, static_cast<uint32_t>(exception),
                       exception == EXCEPTION_TLB_REFILL);
}

int vu0NativeMode();                                                       // vu/vu0_native_run.cpp
bool vu0RunNative(R5900Context *ctx, PS2Memory &memory, uint32_t start);
void vu0Compare(const R5900Context *ctx, const R5900Context *other, const uint8_t *memory, const uint8_t *data, uint32_t start);

void PS2Runtime::executeVU0Microprogram(uint8_t *rdram, R5900Context *ctx, uint32_t address)
{
    (void)rdram;

    uint8_t *const vu0Code = m_memory.getVU0Code();
    uint8_t *const vu0Data = m_memory.getVU0Data();
    const uint32_t startPC = address & ~0x7u;

    if (!vu0Code || !vu0Data || startPC + 8u > PS2_VU0_CODE_SIZE)
    {
        seedVu0IdleSuccess(ctx);
        return;
    }

    // PS2X_VU0LOG=<file>: the first 60 calls of each program: address, then VF0-31, ACC, Q before and after
    static std::FILE *s_log = [] { const char *e = std::getenv("PS2X_VU0LOG"); return e != nullptr ? std::fopen(e, "wb") : nullptr; }();
    static uint8_t s_calls[512] = {};
    static const uint32_t s_only = [] { const char *e = std::getenv("PS2X_VU0LOG_PC"); return e != nullptr ? (uint32_t)std::strtoul(e, nullptr, 16) : 0u; }();   // only calls from this address, all of them
    const bool logged = s_log != nullptr && (s_only != 0u ? ctx->pc == s_only : s_calls[(startPC >> 3) & 511u] < 60u);
    auto snap = [&] { std::fwrite(&ctx->vu0_vf[0], 16, 32, s_log); std::fwrite(&ctx->vu0_acc, 16, 1, s_log); float q[4] = {(float)ctx->vu0_q, 0.0f, 0.0f, 0.0f}; std::fwrite(q, 16, 1, s_log); };
    if (logged) { if (s_calls[(startPC >> 3) & 511u] < 255u) ++s_calls[(startPC >> 3) & 511u]; const uint32_t h[4] = {startPC, 0u, 0u, 0u}; std::fwrite(h, 16, 1, s_log); snap(); }
    static const int s_native = vu0NativeMode();
    if (s_native == 1 && vu0RunNative(ctx, m_memory, startPC)) { if (logged) { snap(); std::fflush(s_log); } return; }
    static R5900Context s_other; static uint8_t s_data[PS2_VU0_DATA_SIZE]; bool compare = false;
    if (s_native == 2)
    {
        uint8_t before[PS2_VU0_DATA_SIZE]; std::memcpy(before, vu0Data, sizeof before); s_other = *ctx;
        compare = vu0RunNative(&s_other, m_memory, startPC);
        if (compare) { std::memcpy(s_data, vu0Data, sizeof s_data); std::memcpy(vu0Data, before, sizeof before); }
    }
    m_vu0.reset();
    copyVu0ContextToState(ctx, m_vu0.state());
    m_vu0.execute(vu0Code, PS2_VU0_CODE_SIZE,
                  vu0Data, PS2_VU0_DATA_SIZE,
                  m_gs, &m_memory,
                  startPC, 0u, ctx->vu0_itop, 4096);
    copyVu0StateToContext(m_vu0.state(), ctx);
    if (compare) vu0Compare(ctx, &s_other, vu0Data, s_data, startPC);
    if (logged) { snap(); std::fflush(s_log); }
}

void PS2Runtime::vu0StartMicroProgram(uint8_t *rdram, R5900Context *ctx, uint32_t address)
{
    // VCALLMS and VCALLMSR both route here.
    executeVU0Microprogram(rdram, ctx, address);
}

void PS2Runtime::handleSyscall(uint8_t *rdram, R5900Context *ctx)
{
    handleSyscall(rdram, ctx, 0);
}

void PS2Runtime::handleSyscall(uint8_t *rdram, R5900Context *ctx, uint32_t encodedSyscallId)
{
    if (ctx->in_delay_slot)
    {
        throw std::runtime_error("Attempted to execute a syscall inside a branch delay slot! "
                                 "This breaks the atomic basic block model and is structurally unsupported by the emulator.");
    }

    const uint32_t syscallId = (encodedSyscallId != 0u)
                                   ? encodedSyscallId
                                   : getRegU32(ctx, 3); // $v1 / $3 is the EE kernel syscall number

    // Charge EE cycles for the syscall itself.
    //
    // WHY: nothing else does. Cycles accrue ONLY at generated backward edges (32 cyc)
    // and at dispatchGuestBranch (8 cyc) -- no syscall path charges anything. A guest
    // loop built purely from syscalls therefore never advances m_eeCycle, never reaches
    // m_sliceEndCycle, and can never be preempted, no matter how long it runs. That is
    // exactly the measured failure: a worker cycling WaitSema/SignalSema (whose fast
    // paths return without touching the scheduler at all) held the CPU indefinitely.
    //
    // Charging here rather than inside WaitSema keeps this structural -- every syscall
    // costs time, so no single syscall can become an unpreemptible spin (rule xxvi).
    // Each syscall's own transferIfRequested() then delivers the pending reschedule.
    constexpr uint32_t kSyscallCycles = 64u;
    if (m_eeScheduler)
    {
        (void)m_eeScheduler->checkpointDue(kSyscallCycles);
    }

    // [eewatch] syscall histogram, keyed by the LOW BYTE of the syscall id.
    // The worker threads' pcs only ever show syscall-stub RETURN addresses, which says
    // "it is doing syscalls" but not WHICH -- and the loop they are stuck in is defined
    // by which syscalls it repeats. Counting is aliasing-proof, unlike sampling a pc.
    {
        extern std::atomic<uint64_t> g_eeSyscallHist[256];
        g_eeSyscallHist[syscallId & 0xFFu].fetch_add(1u, std::memory_order_relaxed);
    }

    if (ps2_syscalls::dispatchNumericSyscall(syscallId, rdram, ctx, this))
    {
        return;
    }

    // God help you
    ps2_syscalls::TODO(rdram, ctx, this, encodedSyscallId);
}

void PS2Runtime::handleBreak(uint8_t *rdram, R5900Context *ctx)
{
    raiseCop0Exception(ctx, EXCEPTION_BREAKPOINT);
}

void PS2Runtime::drainCompletedDmacHandlers(uint8_t *rdram)
{
    for (uint32_t cause : m_memory.consumeCompletedDmacCauses())
    {
        ps2_syscalls::dispatchDmacHandlersForCause(rdram, this, cause);
    }
}

void PS2Runtime::handleTrap(uint8_t *rdram, R5900Context *ctx)
{
    raiseCop0Exception(ctx, EXCEPTION_TRAP);
}

void PS2Runtime::handleTLBR(uint8_t *rdram, R5900Context *ctx)
{
    uint32_t vpn = 0;
    uint32_t pfn = 0;
    uint32_t mask = 0;
    bool valid = false;

    const uint32_t index = ctx->cop0_index & 0x3Fu;
    if (!m_memory.tlbRead(index, vpn, pfn, mask, valid))
    {
        raiseCop0Exception(ctx, EXCEPTION_RESERVED_INSTRUCTION);
        return;
    }

    // Preserve low ASID bits in EntryHi.
    ctx->cop0_entryhi = (ctx->cop0_entryhi & 0x00000FFFu) | (vpn & 0xFFFFF000u);
    ctx->cop0_entrylo0 = (ctx->cop0_entrylo0 & ~0x03FFFFC2u) |
                         ((pfn & 0x000FFFFFu) << 6) |
                         (valid ? 0x2u : 0u);
    ctx->cop0_pagemask = mask & 0x01FFE000u;
}

void PS2Runtime::handleTLBWI(uint8_t *rdram, R5900Context *ctx)
{
    const uint32_t index = ctx->cop0_index & 0x3Fu;
    const uint32_t vpn = ctx->cop0_entryhi & 0xFFFFF000u;
    const uint32_t pfn = (ctx->cop0_entrylo0 >> 6) & 0x000FFFFFu;
    const uint32_t mask = ctx->cop0_pagemask & 0x01FFE000u;
    const bool valid = (ctx->cop0_entrylo0 & 0x2u) != 0u;

    if (!m_memory.tlbWrite(index, vpn, pfn, mask, valid))
    {
        raiseCop0Exception(ctx, EXCEPTION_RESERVED_INSTRUCTION);
    }
}

void PS2Runtime::handleTLBWR(uint8_t *rdram, R5900Context *ctx)
{
    const uint32_t entryCount = static_cast<uint32_t>(m_memory.tlbEntryCount());
    if (entryCount == 0)
    {
        raiseCop0Exception(ctx, EXCEPTION_RESERVED_INSTRUCTION);
        return;
    }

    const uint32_t wired = std::min(ctx->cop0_wired, entryCount - 1);
    uint32_t random = ctx->cop0_random % entryCount;
    if (random < wired)
    {
        random = wired;
    }

    const uint32_t vpn = ctx->cop0_entryhi & 0xFFFFF000u;
    const uint32_t pfn = (ctx->cop0_entrylo0 >> 6) & 0x000FFFFFu;
    const uint32_t mask = ctx->cop0_pagemask & 0x01FFE000u;
    const bool valid = (ctx->cop0_entrylo0 & 0x2u) != 0u;

    if (!m_memory.tlbWrite(random, vpn, pfn, mask, valid))
    {
        raiseCop0Exception(ctx, EXCEPTION_RESERVED_INSTRUCTION);
        return;
    }

    // Keep COP0 bookkeeping in sync with the selected slot.
    ctx->cop0_index = (ctx->cop0_index & ~0x3Fu) | (random & 0x3Fu);
    ctx->cop0_random = (random <= wired) ? (entryCount - 1) : (random - 1);
}

void PS2Runtime::handleTLBP(uint8_t *rdram, R5900Context *ctx)
{
    const int32_t index = m_memory.tlbProbe(ctx->cop0_entryhi & 0xFFFFF000u);
    if (index >= 0)
    {
        ctx->cop0_index = (ctx->cop0_index & ~0x8000003Fu) |
                          (static_cast<uint32_t>(index) & 0x3Fu);
    }
    else
    {
        // MIPS sets probe failure bit (P) in Index[31].
        ctx->cop0_index |= 0x80000000u;
    }
}

void PS2Runtime::clearLLBit(R5900Context *ctx)
{
    // LL/SC reservation is tracked separately from COP0 Status.
    ctx->llbit = 0;
    ctx->lladdr = 0;
}

uint32_t PS2Runtime::alignGuestHeapValue(uint32_t value, uint32_t alignment)
{
    if (alignment == 0)
    {
        return value;
    }

    const uint32_t mask = alignment - 1u;
    if (value > (std::numeric_limits<uint32_t>::max() - mask))
    {
        return std::numeric_limits<uint32_t>::max();
    }
    return (value + mask) & ~mask;
}

bool PS2Runtime::isGuestHeapAlignmentValid(uint32_t alignment)
{
    return alignment != 0u && (alignment & (alignment - 1u)) == 0u;
}

uint32_t PS2Runtime::normalizeGuestHeapAlignment(uint32_t alignment)
{
    if (!isGuestHeapAlignmentValid(alignment))
    {
        return kGuestHeapDefaultAlignment;
    }
    return std::max(alignment, kGuestHeapDefaultAlignment);
}

uint32_t PS2Runtime::clampGuestHeapBase(uint32_t guestBase) const
{
    uint32_t normalized = guestBase;
    if (normalized >= PS2_RAM_SIZE)
    {
        normalized &= PS2_RAM_MASK;
    }
    const uint32_t hardLimit = std::min(kGuestHeapHardLimit, PS2_RAM_SIZE);
    return std::min(normalized, hardLimit);
}

uint32_t PS2Runtime::clampGuestHeapLimit(uint32_t guestLimit) const
{
    const uint32_t hardLimit = std::min(kGuestHeapHardLimit, PS2_RAM_SIZE);
    if (guestLimit == 0u || guestLimit > hardLimit)
    {
        return hardLimit;
    }
    return guestLimit;
}

void PS2Runtime::resetGuestHeapLocked(uint32_t guestBase, uint32_t guestLimit)
{
    uint32_t base = alignGuestHeapValue(clampGuestHeapBase(guestBase), kGuestHeapDefaultAlignment);
    uint32_t limit = clampGuestHeapLimit(guestLimit);
    if (base == 0u)
    {
        const uint32_t fallbackBase = (m_guestHeapSuggestedBase != 0u) ? m_guestHeapSuggestedBase : kGuestHeapDefaultBase;
        base = alignGuestHeapValue(clampGuestHeapBase(fallbackBase), kGuestHeapDefaultAlignment);
    }

    if (limit <= base)
    {
        base = alignGuestHeapValue(clampGuestHeapBase(m_guestHeapSuggestedBase), kGuestHeapDefaultAlignment);
        limit = clampGuestHeapLimit(0u);
    }

    if (limit <= base)
    {
        base = 0u;
        limit = 0u;
    }

    m_guestHeapBlocks.clear();
    if (limit > base)
    {
        m_guestHeapBlocks.push_back({base, limit - base, true});
    }

    m_guestHeapBase = base;
    m_guestHeapEnd = base;
    m_guestHeapLimit = limit;
    m_guestHeapConfigured = true;
}

void PS2Runtime::ensureGuestHeapInitializedLocked()
{
    if (m_guestHeapConfigured)
    {
        return;
    }

    const uint32_t suggested = (m_guestHeapSuggestedBase == 0u) ? kGuestHeapDefaultBase : m_guestHeapSuggestedBase;
    resetGuestHeapLocked(suggested, clampGuestHeapLimit(0u));
}

int32_t PS2Runtime::findGuestHeapBlockIndexLocked(uint32_t guestAddr) const
{
    const uint32_t normalizedAddr = guestAddr & PS2_RAM_MASK;
    for (size_t i = 0; i < m_guestHeapBlocks.size(); ++i)
    {
        const GuestHeapBlock &block = m_guestHeapBlocks[i];
        if (!block.free && block.addr == normalizedAddr)
        {
            return static_cast<int32_t>(i);
        }
    }
    return -1;
}

uint32_t PS2Runtime::allocateGuestBlockLocked(uint32_t size, uint32_t alignment)
{
    if (size == 0u)
    {
        return 0u;
    }

    const uint32_t normalizedAlignment = normalizeGuestHeapAlignment(alignment);
    if (size > (std::numeric_limits<uint32_t>::max() - (kGuestHeapDefaultAlignment - 1u)))
    {
        return 0u;
    }

    const uint32_t allocSize = alignGuestHeapValue(size, kGuestHeapDefaultAlignment);
    if (allocSize == 0u)
    {
        return 0u;
    }

    for (size_t i = 0; i < m_guestHeapBlocks.size(); ++i)
    {
        const GuestHeapBlock block = m_guestHeapBlocks[i];
        if (!block.free)
        {
            continue;
        }

        const uint64_t blockStart = block.addr;
        const uint64_t blockEnd = blockStart + static_cast<uint64_t>(block.size);
        const uint32_t alignedAddr = alignGuestHeapValue(block.addr, normalizedAlignment);
        if (alignedAddr < block.addr)
        {
            continue;
        }

        const uint64_t alignedStart = alignedAddr;
        if (alignedStart > blockEnd)
        {
            continue;
        }

        const uint64_t allocEnd = alignedStart + static_cast<uint64_t>(allocSize);
        if (allocEnd > blockEnd)
        {
            continue;
        }

        const uint32_t prefixSize = static_cast<uint32_t>(alignedStart - blockStart);
        const uint32_t suffixSize = static_cast<uint32_t>(blockEnd - allocEnd);

        std::vector<GuestHeapBlock> replacement;
        replacement.reserve(3);
        if (prefixSize > 0u)
        {
            replacement.push_back({block.addr, prefixSize, true});
        }
        replacement.push_back({alignedAddr, allocSize, false});
        if (suffixSize > 0u)
        {
            replacement.push_back({static_cast<uint32_t>(allocEnd), suffixSize, true});
        }

        m_guestHeapBlocks.erase(m_guestHeapBlocks.begin() + static_cast<std::ptrdiff_t>(i));
        m_guestHeapBlocks.insert(m_guestHeapBlocks.begin() + static_cast<std::ptrdiff_t>(i),
                                 replacement.begin(),
                                 replacement.end());

        m_guestHeapEnd = std::max(m_guestHeapEnd, static_cast<uint32_t>(allocEnd));
        return alignedAddr;
    }

    return 0u;
}

void PS2Runtime::coalesceGuestHeapLocked()
{
    if (m_guestHeapBlocks.empty())
    {
        return;
    }

    size_t i = 1;
    while (i < m_guestHeapBlocks.size())
    {
        GuestHeapBlock &prev = m_guestHeapBlocks[i - 1];
        GuestHeapBlock &curr = m_guestHeapBlocks[i];
        const uint64_t prevEnd = static_cast<uint64_t>(prev.addr) + static_cast<uint64_t>(prev.size);
        if (prev.free && curr.free && prevEnd == curr.addr)
        {
            prev.size += curr.size;
            m_guestHeapBlocks.erase(m_guestHeapBlocks.begin() + static_cast<std::ptrdiff_t>(i));
            continue;
        }
        ++i;
    }
}

void PS2Runtime::freeGuestBlockLocked(uint32_t guestAddr)
{
    const int32_t index = findGuestHeapBlockIndexLocked(guestAddr);
    if (index < 0)
    {
        return;
    }

    m_guestHeapBlocks[static_cast<size_t>(index)].free = true;
    coalesceGuestHeapLocked();
}

void PS2Runtime::configureGuestHeap(uint32_t guestBase, uint32_t guestLimit)
{
    std::lock_guard<std::mutex> lock(m_guestHeapMutex);
    uint32_t normalizedBase = alignGuestHeapValue(clampGuestHeapBase(guestBase), kGuestHeapDefaultAlignment);
    if (normalizedBase == 0u)
    {
        normalizedBase = (m_guestHeapSuggestedBase != 0u) ? m_guestHeapSuggestedBase : kGuestHeapDefaultBase;
    }
    m_guestHeapSuggestedBase = normalizedBase;
    resetGuestHeapLocked(normalizedBase, guestLimit);
}

uint32_t PS2Runtime::guestMalloc(uint32_t size, uint32_t alignment)
{
    std::lock_guard<std::mutex> lock(m_guestHeapMutex);
    ensureGuestHeapInitializedLocked();
    return allocateGuestBlockLocked(size, alignment);
}

uint32_t PS2Runtime::guestCalloc(uint32_t count, uint32_t size, uint32_t alignment)
{
    if (count == 0u || size == 0u)
    {
        return 0u;
    }
    if (count > (std::numeric_limits<uint32_t>::max() / size))
    {
        return 0u;
    }

    const uint32_t totalSize = count * size;
    const uint32_t guestAddr = guestMalloc(totalSize, alignment);
    if (guestAddr != 0u)
    {
        uint8_t *rdram = m_memory.getRDRAM();
        if (rdram)
        {
            uint32_t physAddr = guestAddr & PS2_RAM_MASK;
            if (physAddr + totalSize <= PS2_RAM_SIZE)
                std::memset(rdram + physAddr, 0, totalSize);
        }
    }

    return guestAddr;
}

uint32_t PS2Runtime::guestRealloc(uint32_t guestAddr, uint32_t newSize, uint32_t alignment)
{
    if (guestAddr == 0u)
    {
        return guestMalloc(newSize, alignment);
    }
    if (newSize == 0u)
    {
        guestFree(guestAddr);
        return 0u;
    }

    if (newSize > (std::numeric_limits<uint32_t>::max() - (kGuestHeapDefaultAlignment - 1u)))
    {
        return 0u;
    }

    const uint32_t normalizedAlignment = normalizeGuestHeapAlignment(alignment);
    const uint32_t requestedSize = alignGuestHeapValue(newSize, kGuestHeapDefaultAlignment);

    std::lock_guard<std::mutex> lock(m_guestHeapMutex);
    ensureGuestHeapInitializedLocked();

    const int32_t index = findGuestHeapBlockIndexLocked(guestAddr);
    if (index < 0)
    {
        return 0u;
    }

    const size_t blockIndex = static_cast<size_t>(index);
    const uint32_t oldAddr = m_guestHeapBlocks[blockIndex].addr;
    const uint32_t oldSize = m_guestHeapBlocks[blockIndex].size;

    if (requestedSize <= oldSize)
    {
        if (requestedSize < oldSize)
        {
            const uint32_t tailAddr = oldAddr + requestedSize;
            const uint32_t tailSize = oldSize - requestedSize;
            m_guestHeapBlocks[blockIndex].size = requestedSize;
            m_guestHeapBlocks.insert(m_guestHeapBlocks.begin() + static_cast<std::ptrdiff_t>(blockIndex + 1u),
                                     GuestHeapBlock{tailAddr, tailSize, true});
            coalesceGuestHeapLocked();
        }
        return oldAddr;
    }

    if (blockIndex + 1u < m_guestHeapBlocks.size())
    {
        GuestHeapBlock &next = m_guestHeapBlocks[blockIndex + 1u];
        const uint64_t blockEnd = static_cast<uint64_t>(m_guestHeapBlocks[blockIndex].addr) +
                                  static_cast<uint64_t>(m_guestHeapBlocks[blockIndex].size);
        if (next.free && blockEnd == next.addr)
        {
            const uint64_t combined = static_cast<uint64_t>(m_guestHeapBlocks[blockIndex].size) +
                                      static_cast<uint64_t>(next.size);
            if (combined >= requestedSize)
            {
                const uint32_t extraNeeded = requestedSize - m_guestHeapBlocks[blockIndex].size;
                m_guestHeapBlocks[blockIndex].size = requestedSize;
                if (next.size == extraNeeded)
                {
                    m_guestHeapBlocks.erase(m_guestHeapBlocks.begin() + static_cast<std::ptrdiff_t>(blockIndex + 1u));
                }
                else
                {
                    next.addr += extraNeeded;
                    next.size -= extraNeeded;
                }
                m_guestHeapEnd = std::max(m_guestHeapEnd, oldAddr + requestedSize);
                return oldAddr;
            }
        }
    }

    const uint32_t newAddr = allocateGuestBlockLocked(newSize, normalizedAlignment);
    if (newAddr == 0u)
    {
        return 0u;
    }

    uint8_t *rdram = m_memory.getRDRAM();
    if (rdram)
    {
        const uint32_t copyBytes = std::min(oldSize, newSize);
        uint32_t dstPhys = newAddr & PS2_RAM_MASK;
        uint32_t srcPhys = oldAddr & PS2_RAM_MASK;
        if (dstPhys + copyBytes <= PS2_RAM_SIZE && srcPhys + copyBytes <= PS2_RAM_SIZE)
            std::memmove(rdram + dstPhys, rdram + srcPhys, copyBytes);
    }

    freeGuestBlockLocked(oldAddr);
    return newAddr;
}

void PS2Runtime::guestFree(uint32_t guestAddr)
{
    if (guestAddr == 0u)
    {
        return;
    }

    std::lock_guard<std::mutex> lock(m_guestHeapMutex);
    ensureGuestHeapInitializedLocked();
    freeGuestBlockLocked(guestAddr);
}

uint32_t PS2Runtime::guestHeapBase() const
{
    std::lock_guard<std::mutex> lock(m_guestHeapMutex);
    return m_guestHeapConfigured ? m_guestHeapBase : m_guestHeapSuggestedBase;
}

uint32_t PS2Runtime::guestHeapEnd() const
{
    std::lock_guard<std::mutex> lock(m_guestHeapMutex);
    return m_guestHeapConfigured ? m_guestHeapEnd : m_guestHeapSuggestedBase;
}

uint32_t PS2Runtime::guestHeapLimit() const
{
    std::lock_guard<std::mutex> lock(m_guestHeapMutex);
    return m_guestHeapConfigured ? m_guestHeapLimit : m_guestHeapSuggestedBase;
}

uint32_t PS2Runtime::reserveAsyncCallbackStack(uint32_t size, uint32_t alignment)
{
    if (size == 0u)
    {
        return 0u;
    }

    const uint32_t normalizedAlignment = normalizeGuestHeapAlignment(alignment);
    const uint32_t allocSize = alignGuestHeapValue(size, kGuestHeapDefaultAlignment);
    if (allocSize == 0u)
    {
        return 0u;
    }

    std::lock_guard<std::mutex> lock(m_asyncCallbackStackMutex);
    uint32_t top = m_asyncCallbackStackTop;
    if (top > PS2_RAM_SIZE)
    {
        top = PS2_RAM_SIZE;
    }
    top &= ~(kGuestHeapDefaultAlignment - 1u);

    if (top <= allocSize)
    {
        return 0u;
    }

    uint32_t base = top - allocSize;
    base &= ~(normalizedAlignment - 1u);
    if (base < m_asyncCallbackStackFloor || base >= top)
    {
        return 0u;
    }

    m_asyncCallbackStackTop = base;
    return top - 0x10u;
}

uint8_t PS2Runtime::Load8(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr)
{
    try
    {
        return m_memory.read8(vaddr);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_LOAD);
        return 0;
    }
}

uint16_t PS2Runtime::Load16(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr)
{
    try
    {
        return m_memory.read16(vaddr);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_LOAD);
        return 0;
    }
}

uint32_t PS2Runtime::Load32(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr)
{
    const OtherMemT _omt;
    try
    {
        return m_memory.read32(vaddr);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_LOAD);
        return 0;
    }
}

uint64_t PS2Runtime::Load64(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr)
{
    try
    {
        return m_memory.read64(vaddr);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_LOAD);
        return 0;
    }
}

__m128i PS2Runtime::Load128(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr)
{
    try
    {
        return m_memory.read128(vaddr);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_LOAD);
        return _mm_setzero_si128();
    }
}

void PS2Runtime::Store8(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr, uint8_t value)
{
    ps2TraceGuestWrite(rdram, vaddr, 1u, value, 0u, "WRITE8", ctx);
    try
    {
        m_memory.write8(vaddr, value);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_STORE);
    }
}

void PS2Runtime::Store16(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr, uint16_t value)
{
    ps2TraceGuestWrite(rdram, vaddr, 2u, value, 0u, "WRITE16", ctx);
    try
    {
        m_memory.write16(vaddr, value);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_STORE);
    }
}

void PS2Runtime::Store32(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr, uint32_t value)
{
    // 12.2684: bound the region before optimising inside it. The sampler puts 94% of a hitch frame
    // at the VIF1 CHCR store (12.2682), but the timed sub-phases inside it sum to only ~9 of ~24 ms.
    // If THIS whole handler is ~24 ms the missing time is genuinely here; if it is ~9 ms, ctx->pc was
    // merely stale and the search must move.
    struct _S32T {
        std::chrono::steady_clock::time_point t0;
_S32T() : t0(std::chrono::steady_clock::now())
        { extern thread_local unsigned long long g_rasterNsTL; r0 = g_rasterNsTL;
          }
        unsigned long long r0 = 0ull;
        ~_S32T() { extern unsigned long long g_store32Ns, g_store32N;
                   { extern thread_local unsigned long long g_rasterNsTL;
                     extern unsigned long long g_store32NoRasNs;   // 12.2850
                     const unsigned long long _sd = (unsigned long long)std::chrono::duration_cast<
                         std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t0).count();
                     const unsigned long long _sx = g_rasterNsTL - r0;
                     g_store32Ns += _sd;
                     g_store32NoRasNs += (_sd > _sx) ? (_sd - _sx) : 0ull; }
                   ++g_store32N; }
    } _s32t;
    ps2x::SelfScope _s32self(&g_selfStore32);   // 12.3121

    {   // 12.2855: how many of the ~2,900 slow-path stores per present are DEVICE writes and
        // how many are plain RAM the recompiler could not prove? Lever 1 of 12.2854 is worth
        // exactly the RAM fraction. Gated on PS2X_FRAMEHIST, already the frame-accounting switch.
        extern const bool g_fhOnPub;
        if (g_fhOnPub)
        {
            static unsigned long long s_ram = 0ull, s_mmio = 0ull, s_scratch = 0ull, s_other = 0ull;
            const uint32_t pa = vaddr & 0x1FFFFFFFu;
            if (pa < 0x02000000u)        ++s_ram;
            else if (pa >= 0x10000000u && pa < 0x14000000u) ++s_mmio;
            else if (pa >= 0x70000000u && pa < 0x70004000u) ++s_scratch;
            else ++s_other;
            const unsigned long long t = s_ram + s_mmio + s_scratch + s_other;
            if ((t % 500000ull) == 0ull)
            { std::fprintf(stderr, "[storecls] ram=%llu (%.1f%%) mmio=%llu (%.1f%%) spr=%llu other=%llu%c",
                           s_ram, 100.0*(double)s_ram/(double)t, s_mmio,
                           100.0*(double)s_mmio/(double)t, s_scratch, s_other, 10);
              std::fflush(stderr); }
        }
    }
    ps2TraceGuestWrite(rdram, vaddr, 4u, value, 0u, "WRITE32", ctx);
    try
    {
        if (g_s32census)
        {   extern thread_local unsigned long long g_rasterNsTL;
            extern unsigned long long g_phMscalNs;
            const auto _c0 = std::chrono::steady_clock::now();
            const unsigned long long _cr = g_rasterNsTL, _cm = g_phMscalNs;
            m_memory.write32(vaddr, value);
            drainCompletedDmacHandlers(rdram);
            const unsigned long long _cd = (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _c0).count();
            // mscal contains xgkick contains raster (12.3078) -- subtract the LARGER of the
            // two deltas, never their sum.
            const unsigned long long _cx = (g_phMscalNs - _cm) > (g_rasterNsTL - _cr)
                                         ? (g_phMscalNs - _cm) : (g_rasterNsTL - _cr);
            const unsigned long long _cn = (_cd > _cx) ? (_cd - _cx) : 0ull;
            const uint32_t pa2 = vaddr & 0x1FFFFFFFu;
            unsigned k = 0u;
            for (; k < g_s32RegN; ++k) if (g_s32Reg[k].addr == pa2) break;
            if (k == g_s32RegN && g_s32RegN < 64u) { g_s32Reg[k].addr = pa2; ++g_s32RegN; }
            if (k < 64u) { ++g_s32Reg[k].n; g_s32Reg[k].ns += _cn; }
        }
        else if (g_s32split == 0)
        {   m_memory.write32(vaddr, value);
            drainCompletedDmacHandlers(rdram); }
        else
        {   extern thread_local unsigned long long g_rasterNsTL;
            const auto _w0 = std::chrono::steady_clock::now();
            const unsigned long long _wr0 = g_rasterNsTL;
            if (g_s32split == 1) m_memory.write32(vaddr, value);
            const unsigned long long _wd = (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _w0).count();
            const unsigned long long _wx = g_rasterNsTL - _wr0;
            g_s32WriteNs += (_wd > _wx) ? (_wd - _wx) : 0ull;
            if (g_s32split == 2) m_memory.write32(vaddr, value);
            const auto _d0 = std::chrono::steady_clock::now();
            const unsigned long long _dr0 = g_rasterNsTL;
            if (g_s32split == 1) drainCompletedDmacHandlers(rdram);
            const unsigned long long _dd = (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _d0).count();
            const unsigned long long _dx = g_rasterNsTL - _dr0;
            g_s32DrainNs += (_dd > _dx) ? (_dd - _dx) : 0ull;
            if (g_s32split == 2) drainCompletedDmacHandlers(rdram);
            ++g_s32SplitN; }
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_STORE);
    }
}

void PS2Runtime::Store64(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr, uint64_t value)
{
    const OtherMemT _omt;
    ps2TraceGuestWrite(rdram, vaddr, 8u, value, 0u, "WRITE64", ctx);
    try
    {
        m_memory.write64(vaddr, value);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_STORE);
    }
}

void PS2Runtime::Store128(uint8_t *rdram, R5900Context *ctx, uint32_t vaddr, __m128i value)
{
    alignas(16) uint64_t _parts[2];
    _mm_storeu_si128(reinterpret_cast<__m128i *>(_parts), value);
    ps2TraceGuestWrite(rdram, vaddr, 16u, _parts[0], _parts[1], "WRITE128", ctx);
    try
    {
        m_memory.write128(vaddr, value);
    }
    catch (const std::exception &)
    {
        SignalException(ctx, EXCEPTION_ADDRESS_ERROR_STORE);
    }
}

void PS2Runtime::kickGifDmaChainFromMMIO(uint8_t *rdram,
                                         R5900Context *ctx,
                                         uint32_t dPcrValue,
                                         uint32_t dStatValue,
                                         uint32_t tadr,
                                         uint32_t chcr)
{
    constexpr uint32_t D_PCR = 0x1000E020u;
    constexpr uint32_t D_STAT = 0x1000E010u;
    constexpr uint32_t GIF_TADR = 0x1000A030u;
    constexpr uint32_t GIF_CHCR = 0x1000A000u;

    ps2TraceGuestWrite(rdram, D_PCR, 4u, dPcrValue, 0u, "WRITE32", ctx);
    m_memory.writeIORegister(D_PCR, dPcrValue);
    ps2TraceGuestWrite(rdram, D_STAT, 4u, dStatValue, 0u, "WRITE32", ctx);
    m_memory.writeIORegister(D_STAT, dStatValue);
    ps2TraceGuestWrite(rdram, GIF_TADR, 4u, tadr, 0u, "WRITE32", ctx);
    m_memory.writeIORegister(GIF_TADR, tadr);
    ps2TraceGuestWrite(rdram, GIF_CHCR, 4u, chcr, 0u, "WRITE32", ctx);
    if (m_memory.tryProcessNativeGifImageUploadChain(m_gs, tadr, chcr))
    {
        drainCompletedDmacHandlers(rdram);
        return;
    }
    if (m_memory.tryProcessNativeGifPackedChain(m_gs, tadr, chcr))
    {
        drainCompletedDmacHandlers(rdram);
        return;
    }
    m_memory.writeIORegister(GIF_CHCR, chcr);
    m_memory.processPendingTransfers();
    drainCompletedDmacHandlers(rdram);
}

void PS2Runtime::requestStop()
{
    m_stopRequested.store(true, std::memory_order_relaxed);
    if (m_eeScheduler)
    {
        m_eeScheduler->requestStop();
    }
}

bool PS2Runtime::isStopRequested() const
{
    return m_stopRequested.load(std::memory_order_relaxed);
}

EeScheduler &PS2Runtime::eeScheduler()
{
    return *m_eeScheduler;
}

const EeScheduler &PS2Runtime::eeScheduler() const
{
    return *m_eeScheduler;
}

void PS2Runtime::postEeEvent(EeEvent event)
{
    m_eeScheduler->postEvent(event);
}

std::atomic<bool> g_ps2LateRaster{false};
std::atomic<bool> g_ps2FieldEntered{false};

thread_local int g_ps2NoCheckpointDepth = 0;

bool PS2Runtime::eeCheckpointDue(uint32_t cycles) noexcept
{
    // PLAN 12.1799: A/B ON THE COOPERATIVE-YIELD RESUME PATH.
    // The SLZ decoder (func_0012A440 / func_0012A840) yields here on its back edge:
    //     ctx->pc = 0x12A450; if (runtime->eeCheckpointDue()) return;
    // A false return from the generated code makes dispatchGuestBranch see pc != fallthrough,
    // which unwinds the WHOLE call nest to the host, which then re-dispatches 0x12A450. All of
    // the decoder state lives in guest registers (a1 src, a2 dst, a0 flag word, v1 bit count),
    // so if any of it does not survive that unwind/re-dispatch, the decode corrupts or stops.
    // Measured 12.1798: the decoder is asked for 0x3F800 bytes and never writes 0x3C0400.
    // Setting PS2X_NO_EECHECKPOINT=1 makes every back edge run straight through, so the decode
    // completes inside ONE host call with no unwind at all.
    // If the jump table then appears, the resume path is the bug and the decoder is fine.
    // If it still does not, the decoder itself is wrong and the yield is exonerated.
    // ⚠ DIAGNOSTIC ONLY -- this disables cooperative scheduling for the entire EE, so a run
    // with it set may starve other threads or spin forever. It answers one question.
    static const bool kSuppress = []
    {
        const char *e = std::getenv("PS2X_NO_EECHECKPOINT");
        const bool on = (e != nullptr && e[0] != '0');
        if (on)
            std::fprintf(stderr,
                         "[eeckpt] PS2X_NO_EECHECKPOINT -- every back edge runs through, "
                         "no cooperative yields\n");
        return on;
    }();
    if (kSuppress || g_ps2NoCheckpointDepth > 0)
        return false;
    return m_eeScheduler->checkpointDue(cycles);
}

[[noreturn]] void PS2Runtime::eeWaitVSyncTicks(uint32_t ticks, uint32_t resumePc)
{
    const uint64_t currentTick = m_eeScheduler->currentVSyncTick();
    const uint64_t waitTicks = std::max<uint64_t>(1u, ticks);
    // Set now, not by a callback at the end: a waiting thread that is only data can go into a save state.
    m_eeScheduler->currentThread()->activeContext().pc = resumePc;
    m_eeScheduler->waitVSync(currentTick + waitTicks - 1u, 0);
}

void PS2Runtime::addEeExitHandler(int threadId, uint32_t function, uint32_t argument)
{
    std::lock_guard lock(m_eeKernelStateMutex);
    m_eeExitHandlers[threadId].push_back({function, argument});
}

std::vector<PS2Runtime::EeExitHandlerRegistration> PS2Runtime::takeEeExitHandlers(int threadId)
{
    std::lock_guard lock(m_eeKernelStateMutex);
    auto it = m_eeExitHandlers.find(threadId);
    if (it == m_eeExitHandlers.end())
    {
        return {};
    }
    auto handlers = std::move(it->second);
    m_eeExitHandlers.erase(it);
    return handlers;
}

void PS2Runtime::removeEeExitHandlers(int threadId)
{
    std::lock_guard lock(m_eeKernelStateMutex);
    m_eeExitHandlers.erase(threadId);
}

bool PS2Runtime::findEeSyscallOverride(uint32_t syscallNumber, uint32_t &handler) const
{
    std::lock_guard lock(m_eeKernelStateMutex);
    const auto it = m_eeSyscallOverrides.find(syscallNumber);
    if (it == m_eeSyscallOverrides.end())
    {
        return false;
    }
    handler = it->second;
    return true;
}

void PS2Runtime::setEeSyscallOverride(uint8_t *rdram, uint32_t syscallNumber, uint32_t handler)
{
    constexpr uint32_t kTableBase = 0x80011F80u & 0x1FFFFFFFu;
    constexpr uint32_t kMirrorLimit = 0x00080000u;
    const int64_t offset = static_cast<int64_t>(static_cast<int32_t>(syscallNumber)) * 4;
    const int64_t address = static_cast<int64_t>(kTableBase) + offset;

    std::lock_guard lock(m_eeKernelStateMutex);
    if (handler == 0u)
    {
        m_eeSyscallOverrides.erase(syscallNumber);
    }
    else
    {
        m_eeSyscallOverrides[syscallNumber] = handler;
    }
    if (!rdram || address < 0 || address + 4 > kMirrorLimit)
    {
        return;
    }
    const uint32_t guestAddress = static_cast<uint32_t>(address);
    std::memcpy(rdram + guestAddress, &handler, sizeof(handler));
    if (handler == 0u)
    {
        m_eeSyscallMirrorAddresses.erase(guestAddress);
    }
    else
    {
        m_eeSyscallMirrorAddresses.insert(guestAddress);
    }
}

void PS2Runtime::initializeEeKernelState(uint8_t *rdram)
{
    if (!rdram)
    {
        return;
    }
    constexpr uint32_t kTableGuestBase = 0x80011F80u;
    constexpr uint32_t kTableBase = kTableGuestBase & 0x1FFFFFFFu;
    constexpr uint32_t kMirrorLimit = 0x00080000u;
    constexpr uint32_t kProbeBase = 0x000002F0u;

    std::lock_guard lock(m_eeKernelStateMutex);
    for (const uint32_t address : m_eeSyscallMirrorAddresses)
    {
        const uint32_t zero = 0u;
        std::memcpy(rdram + address, &zero, sizeof(zero));
    }
    m_eeSyscallMirrorAddresses.clear();
    const uint32_t high = kTableGuestBase >> 16;
    const uint32_t low = kTableGuestBase & 0xFFFFu;
    std::memcpy(rdram + kProbeBase, &high, sizeof(high));
    std::memcpy(rdram + kProbeBase + 8u, &low, sizeof(low));
    m_eeSyscallMirrorAddresses.insert(kProbeBase);
    m_eeSyscallMirrorAddresses.insert(kProbeBase + 8u);

    for (const auto &[syscallNumber, handler] : m_eeSyscallOverrides)
    {
        const int64_t offset = static_cast<int64_t>(static_cast<int32_t>(syscallNumber)) * 4;
        const int64_t address = static_cast<int64_t>(kTableBase) + offset;
        if (address < 0 || address + 4 > kMirrorLimit)
        {
            continue;
        }
        const uint32_t guestAddress = static_cast<uint32_t>(address);
        std::memcpy(rdram + guestAddress, &handler, sizeof(handler));
        m_eeSyscallMirrorAddresses.insert(guestAddress);
    }
}

void PS2Runtime::HandleIntegerOverflow(R5900Context *ctx)
{
    raiseCop0Exception(ctx, EXCEPTION_INTEGER_OVERFLOW);
}

void PS2Runtime::run()
{
    m_stopRequested.store(false, std::memory_order_relaxed);
    ps2_stubs::resetSifState();
    resetIop();
    ps2_stubs::resetAudioStubState();
    ps2_stubs::resetMpegStubState();
    initializeEeKernelState(m_memory.getRDRAM());
    m_cpuContext.r[4] = _mm_setzero_si128();
    m_cpuContext.r[5] = _mm_setzero_si128();
    m_cpuContext.r[29] = _mm_set_epi64x(0, static_cast<int64_t>(PS2_RAM_SIZE - 0x10u));
    m_debugPc.store(m_cpuContext.pc, std::memory_order_relaxed);
    m_debugRa.store(static_cast<uint32_t>(_mm_extract_epi32(m_cpuContext.r[31], 0)), std::memory_order_relaxed);
    m_debugSp.store(static_cast<uint32_t>(_mm_extract_epi32(m_cpuContext.r[29], 0)), std::memory_order_relaxed);
    m_debugGp.store(static_cast<uint32_t>(_mm_extract_epi32(m_cpuContext.r[28], 0)), std::memory_order_relaxed);

    RUNTIME_LOG("Starting execution at address 0x" << std::hex << m_cpuContext.pc << std::dec);

    // A blank image to use as a framebuffer
    Image blank = GenImageColor(FB_WIDTH, FB_HEIGHT, BLANK);
    Texture2D frameTex = LoadTextureFromImage(blank);
    UnloadImage(blank);

    std::atomic<bool> gameThreadFinished{false};

    std::thread gameThread([&]()
                           {
        ThreadNaming::SetCurrentThreadName("GameThread");
        try
        {
            m_eeScheduler->reset(m_memory.getRDRAM(), m_cpuContext);
            m_eeScheduler->run();
            uint32_t pc = m_debugPc.load(std::memory_order_relaxed);
            RUNTIME_LOG("Game thread returned. PC=0x" << std::hex << pc
                      << " RA=0x" << static_cast<uint32_t>(_mm_extract_epi32(m_cpuContext.r[31], 0)) << std::dec << std::endl);
        }
        catch (const std::exception &e)
        {
            std::cerr << "Error during program execution: " << e.what() << std::endl;
        }
        catch (...)
        {
            std::cerr << "Error during program execution: unknown exception" << std::endl;
        }
        gameThreadFinished.store(true, std::memory_order_release); });

    uint64_t tick = 0;
    while (!isStopRequested() && !gameThreadFinished.load(std::memory_order_acquire))
    {
        PS2_IF_AGRESSIVE_LOGS({
            tick++;
            if ((tick % 120) == 0)
            {
                uint64_t curDma = m_memory.dmaStartCount();
                uint64_t curGif = m_memory.gifCopyCount();
                uint64_t curGs = m_memory.gsWriteCount();
                uint64_t curVif = m_memory.vifWriteCount();
                const GSRegisters &gs = m_memory.gs();
                const uint32_t dbgPc = m_debugPc.load(std::memory_order_relaxed);
                const uint32_t dbgRa = m_debugRa.load(std::memory_order_relaxed);
                const uint32_t dbgSp = m_debugSp.load(std::memory_order_relaxed);
                const uint32_t dbgGp = m_debugGp.load(std::memory_order_relaxed);
                const auto eeSnapshot = m_eeScheduler->snapshot();

                RUNTIME_LOG("[run:tick] tick=" << tick
                                               << " pc=0x" << std::hex << dbgPc
                                               << " ra=0x" << dbgRa
                                               << " sp=0x" << dbgSp
                                               << " gp=0x" << dbgGp
                                               << " dispfb1=0x" << gs.dispfb1
                                               << " display1=0x" << gs.display1
                                               << std::dec
                                               << " activeThreads=" << eeSnapshot.threads.size()
                                               << " dma=" << curDma
                                               << " gif=" << curGif
                                               << " gsw=" << curGs
                                               << " vif=" << curVif
                                               << std::endl);
            }

        });

        // [eewatch] -- env-gated (PS2X_EEWATCH=1) external observer of the EE scheduler.
        //
        // âš  THIS BLOCK MUST STAY OUTSIDE PS2_IF_AGRESSIVE_LOGS. Everything above,
        // INCLUDING `tick++` ITSELF, is inside that macro, which expands to `((void)0)`
        // when AGRESSIVE_LOGS is 0 (ps2_log.h:206) -- the default. So `tick` never
        // increments in a normal build, and the first version of this probe was placed
        // inside the macro and silently compiled out: it produced zero output and I
        // briefly read that as "the render loop is stalled" (rule i, POSITIVE CONTROL --
        // prove the probe fires before trusting its silence). It therefore keeps its OWN
        // counter and writes straight to std::cerr, bypassing RUNTIME_LOG, which is
        // gated the same way (ps2_log.h:119).
        //
        // A blocked guest thread cannot report its own state (rule xx), so this is the
        // only external view: per-thread status/waitReason/waitId from
        // EeScheduler::snapshot().
        //   status: 0 Running 1 Ready 2 Waiting 3 WaitingSuspended 4 Suspended 5 Dormant
        //   wait:   0 None 1 Sleep 2 Semaphore 3 EventFlag 4 VSync 5 External 6 Mpeg
        {
            static const bool s_eeWatch = []
            {
                const char *v = std::getenv("PS2X_EEWATCH");
                return v != nullptr && v[0] != '0';
            }();
            if (s_eeWatch)
            {
                static uint64_t s_watchTick = 0;
                if ((++s_watchTick % 180) == 0)
                {
                    // IRQ delivery counters (defined in EeScheduler.cpp). `irqRej` is the
                    // one that matters: a non-zero value means handlers WERE registered
                    // and the runtime silently refused to deliver them because
                    // hasFunction() missed on the handler address.
                    extern std::atomic<uint32_t> g_eeIrqDispatchCount;
                    extern std::atomic<uint32_t> g_eeIrqRejectedCount;
                    extern std::atomic<uint32_t> g_eeIrqLastRejectedAddr;
                    // Context switches. A flat count across samples proves starvation in
                    // a way that sampling `running=<id>` never can (it could alias).
                    extern std::atomic<uint64_t> g_eeSwitchCount;
                    extern std::atomic<uint32_t> g_eeLastSwitchTo;
                    extern std::atomic<uint64_t> g_eeSwitchPerThread[16];
                    // EE Timer 2 -- the subject of the 402M-iteration poll (12.997).
                    extern std::atomic<uint64_t> g_eeT2Cue;
                    extern std::atomic<uint64_t> g_eeT2Cmp;
                    extern std::atomic<uint64_t> g_eeT2Equf;
                    extern std::atomic<uint32_t> g_eeT2ModeAny;
                    extern std::atomic<uint32_t> g_eeT2Count;
                    extern std::atomic<uint32_t> g_eeT2Compare;
                    extern std::atomic<uint64_t> g_eeT2Ovf;
                    extern std::atomic<uint64_t> g_eeT2Ovff;

                    const auto snap = m_eeScheduler->snapshot();
                    std::ostringstream os;
                    os << "[eewatch] frame=" << s_watchTick
                       << " sw=" << g_eeSwitchCount.load(std::memory_order_relaxed)
                       << " swTo=" << g_eeLastSwitchTo.load(std::memory_order_relaxed)
                       << " swPer=["
                       << [&]
                       {
                           std::ostringstream t;
                           for (int i = 1; i < 12; ++i)
                           {
                               const uint64_t n = g_eeSwitchPerThread[i].load(std::memory_order_relaxed);
                               if (n != 0u)
                               {
                                   t << i << ':' << n << ' ';
                               }
                           }
                           return t.str();
                       }()
                       << "]"
                       << " sc=["
                       << [&]
                       {
                           extern std::atomic<uint64_t> g_eeSyscallHist[256];
                           // Top 6 syscall ids by count -- the loop's shape in one field.
                           std::vector<std::pair<uint64_t, int>> v;
                           for (int i = 0; i < 256; ++i)
                           {
                               const uint64_t n = g_eeSyscallHist[i].load(std::memory_order_relaxed);
                               if (n != 0u)
                               {
                                   v.emplace_back(n, i);
                               }
                           }
                           std::sort(v.begin(), v.end(), std::greater<>());
                           std::ostringstream t;
                           for (size_t i = 0; i < v.size() && i < 6; ++i)
                           {
                               t << std::hex << v[i].second << std::dec << ':' << v[i].first << ' ';
                           }
                           return t.str();
                       }()
                       << "]"
                       << " ws=["
                       << [&]
                       {
                           // Defined in EeScheduler.cpp. Reads `tot=` against `binned=` and
                           // `ovf=` -- if those three do not reconcile, the top ids listed
                           // here are an artefact of the binning, not a property of the guest.
                           extern std::string eeWaitSemaHistSummary(size_t topN);
                           return eeWaitSemaHistSummary(6);
                       }()
                       << "]"
                       << " d2=["
                       << [&]
                       {
                           extern std::string deci2CodeSummary();
                           return deci2CodeSummary();
                       }()
                       << "]"
                       << " T2[cue=" << g_eeT2Cue.load(std::memory_order_relaxed)
                       << " cmp=" << g_eeT2Cmp.load(std::memory_order_relaxed)
                       << " equf=" << g_eeT2Equf.load(std::memory_order_relaxed)
                       << " mode=0x" << std::hex << g_eeT2ModeAny.load(std::memory_order_relaxed)
                       << " cnt=0x" << g_eeT2Count.load(std::memory_order_relaxed)
                       << " cmpv=0x" << g_eeT2Compare.load(std::memory_order_relaxed) << std::dec << " ovf=" << g_eeT2Ovf.load(std::memory_order_relaxed) << " ovff=" << g_eeT2Ovff.load(std::memory_order_relaxed) << std::hex
                       << std::dec << "]"
                       << " irqOk=" << g_eeIrqDispatchCount.load(std::memory_order_relaxed)
                       << " irqRej=" << g_eeIrqRejectedCount.load(std::memory_order_relaxed)
                       << " irqRejAddr=0x" << std::hex
                       << g_eeIrqLastRejectedAddr.load(std::memory_order_relaxed) << std::dec
                       << " running=" << snap.runningThreadId
                       << " eeCycle=" << snap.eeCycle
                       << " threads=" << snap.threads.size()
                       << " sema=" << snap.semaphores.size()
                       << " evf=" << snap.eventFlags.size();
                    for (const auto &t : snap.threads)
                    {
                        // A Dormant thread has pc=0, so its pc does not tell WHICH thread failed to start, and `entry` helps only to part
                        // Sony's threads from the game's: all of the game's own begin at Thread_Main (12d960). Those are told apart by their
                        // priority (hex): 25 disc, clock and hard disk, 26 pads, 2a sound, 2b streams, 2c film, 2d main. In the list and
                        // Dormant = made but never started; not in the list = the game never made it.
                        os << " | id=" << t.id
                           << " pc=0x" << std::hex << t.pc
                           << " en=0x" << t.entry << std::dec
                           // Priority is the datum that decides whether a Ready thread
                           // that never runs is a BUG or correct behaviour: on PS2 a
                           // LOWER number is HIGHER priority, so a main thread that has
                           // demoted itself below the workers is being starved legally.
                           << " pri=" << t.currentPriority << "/" << t.initialPriority
                           << " st=" << static_cast<int>(t.status)
                           << " wr=" << static_cast<int>(t.waitReason)
                           << " wid=" << t.waitId
                           << " susp=" << t.suspendCount
                           << " wake=" << t.wakeupCount;
                    }
                    // Semaphores with a NON-ZERO count are the ones a WaitSema can pass
                    // through without blocking. A worker looping WaitSema/SignalSema
                    // forever (measured: the running thread alternates only between
                    // 0x112228 and 0x112208, the `jr $ra` of those two stubs) is passing
                    // straight through a semaphore that should be holding it, and thereby
                    // starving every Ready thread -- including the main thread, which sat
                    // Ready and unscheduled across all 64 samples.
                    // Zero-count semaphores are omitted: with 18 of them the line would be
                    // unreadable, and only the non-zero ones can fail to block.
                    // âš  UNFILTERED. This previously skipped `count==0 && waiters==0`
                    // for readability, which made a semaphore that DOES NOT EXIST
                    // indistinguishable from one sitting idle at zero -- and that is
                    // exactly the question for sem7, which WaitSema hammers 88M times
                    // (12.982). An absent id here now means genuinely absent.
                    os << " || sems=" << snap.semaphores.size() << ":";
                    for (const auto &s : snap.semaphores)
                    {
                        os << " " << s.id << "=" << s.count
                           << "/" << s.maxCount << "w" << s.waiters;
                    }
                    std::cerr << os.str() << std::endl;
                }
            }
        }
        // 50 ms: the window stays alive when the game hangs. While waiting, the controllers are asked again and again: the game reads them just after this.
        { static uint64_t s_seen = 0; const auto until = std::chrono::steady_clock::now() + std::chrono::milliseconds(50); for (;;) { padSample(true); const uint64_t now = ps2WaitVBlank(s_seen, 1); if (now != s_seen || std::chrono::steady_clock::now() > until) { s_seen = now; break; } } }
        uint32_t presentWidth = FB_WIDTH;
        uint32_t presentHeight = DEFAULT_DISPLAY_HEIGHT;
        // 12.3183: how often does this draw block actually run? 12.3182 inferred ~26x per GS
        // present from the FMV player's call count. If that is right, UploadFrame (a full
        // framebuffer texture upload) and the whole BeginDrawing/EndDrawing pair run 26x more
        // often than the game presents -- inside the measured budget.
        // 12.3185: DRAW ONCE PER PRESENT. The host loop reaches this block ~900 times per GS
        // present (12.3183) and each pass runs UploadFrame + a full BeginDrawing/EndDrawing.
        // Redrawing an unchanged framebuffer 900 times cannot be necessary; gate on the present
        // sequence and keep one periodic redraw so the window still pumps when the guest stalls.
        {
            static const bool s_drawGate = [] { const char *e = std::getenv("PS2X_DRAWGATE");
                                                return e != nullptr && e[0] != '0'; }();
            extern unsigned long long g_presentSeq;
            static unsigned long long s_lastSeq = ~0ull;
            static std::chrono::steady_clock::time_point s_lastDraw{};
            if (s_drawGate)
            {
                const auto nowT = std::chrono::steady_clock::now();
                const bool newFrame = (g_presentSeq != s_lastSeq);
                const bool stale = std::chrono::duration<double>(nowT - s_lastDraw).count() > 0.100;
                if (!newFrame && !stale) { continue; }
                s_lastSeq = g_presentSeq; s_lastDraw = nowT;
            }
        }
        { extern unsigned long long g_drawIters; ++g_drawIters; }
        static bool s_cardPicture = false;   // the card shows the game's picture itself
        // 12.3184: time the whole draw block. 975 iterations per GS present (12.3183) means
        // anything in here is multiplied by ~1000 against the frame budget.
        static const int s_drawT = [] { const char *e = std::getenv("PS2X_DRAWT");
                                        return e == nullptr ? 0 : std::atoi(e); }();
        const auto _dt0 = (s_drawT != 0) ? std::chrono::steady_clock::now()
                                         : std::chrono::steady_clock::time_point{};
        if (s_drawT == 2)
        {   extern unsigned long long g_drawNs;
            g_drawNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - _dt0).count(); }
        // 12.3186: split the 552 ms draw block -- is it the framebuffer UPLOAD (a GPU readback
        // and texture upload) or the raylib draw/swap? They need different fixes.
        {
            extern unsigned long long g_upNs, g_upN;
            const auto _u0 = std::chrono::steady_clock::now();
            extern bool gsWindowFollow(void *parent, int width, int height, int shape, bool want); extern bool playerDraws(bool); extern std::atomic<int> g_gameWide; static bool s_card = false;
            s_card = gsWindowFollow(GetWindowHandle(), GetScreenWidth(), GetScreenHeight(), g_gameWide, !IsWindowMinimized() && !playerDraws(s_card) && !ps2xFmvActive() && !IsKeyDown(KEY_ESCAPE) && !g_debugPanelSeen); playerDraws(s_card);
            s_cardPicture = s_card; UploadFrame(frameTex, this, presentWidth, presentHeight, s_card);
            g_upNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - _u0).count();
            ++g_upN;
            if (static const bool s_time = std::getenv("PS2X_SHOWTIME") != nullptr; s_time) { static double ms = 0; static int n = 0; ms += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - _u0).count(); if (++n == 300) { std::fprintf(stderr, "[showtime] to the window %.2f ms\n", ms / n); ms = 0; n = 0; } }
        }

        BeginDrawing();
        ClearBackground(BLACK);
        const float srcWidth = static_cast<float>(std::max<uint32_t>(1u, presentWidth));
        const float srcHeight = static_cast<float>(std::max<uint32_t>(1u, presentHeight));
        const float screenWidth = static_cast<float>(GetScreenWidth());
        const float screenHeight = static_cast<float>(GetScreenHeight());
        // The console's 640x448 fill a 4:3 television, whatever the number of lines (PS2X_SQUAREPIXELS=1: dot for dot).
        static const bool square = std::getenv("PS2X_SQUAREPIXELS") != nullptr;
        extern std::atomic<int> g_gameWide;                     // what the game draws for: 0 = 4:3, 1 = 16:9, 2 = 21:9 (64:27)
        static const float kShape[3][2] = {{4.0f, 3.0f}, {16.0f, 9.0f}, {64.0f, 27.0f}}; const float *shape = kShape[g_gameWide];
        const float shapeWidth = square ? srcWidth : shape[0], shapeHeight = square ? srcHeight : shape[1];
        const float scale = std::min(screenWidth / shapeWidth, screenHeight / shapeHeight);
        const float dstWidth = shapeWidth * scale;
        const float dstHeight = shapeHeight * scale;
        const Rectangle srcRect{0.0f, 0.0f, srcWidth, srcHeight};
        const Rectangle dstRect{
            (screenWidth - dstWidth) * 0.5f,
            (screenHeight - dstHeight) * 0.5f,
            dstWidth,
            dstHeight};
        static unsigned int smoothed = 0;
        if (smoothed != frameTex.id) { SetTextureFilter(frameTex, TEXTURE_FILTER_BILINEAR); SetTextureWrap(frameTex, TEXTURE_WRAP_CLAMP); smoothed = frameTex.id; }
        DrawTexturePro(frameTex, srcRect, dstRect, Vector2{0.0f, 0.0f}, 0.0f, WHITE);
        // 12.3181: the attract movie used to be handed to a detached ffplay.exe, which opened
        // its OWN WINDOW. Decode it in-process instead and draw it over the game frame here,
        // in the one window the runtime owns.
        {
            const uint8_t *fmvPix = nullptr; int fmvW = 0, fmvH = 0;
            if (ps2xFmvActive() && ps2xFmvFrame(&fmvPix, &fmvW, &fmvH) && fmvW > 0 && fmvH > 0)
            {
                static Texture2D s_fmvTex{}; static int s_fmvW = 0, s_fmvH = 0;
                if (s_fmvW != fmvW || s_fmvH != fmvH)
                {
                    if (s_fmvW != 0) UnloadTexture(s_fmvTex);
                    Image img = GenImageColor(fmvW, fmvH, BLACK);
                    ImageFormat(&img, PIXELFORMAT_UNCOMPRESSED_R8G8B8A8);
                    s_fmvTex = LoadTextureFromImage(img);
                    UnloadImage(img);
                    SetTextureFilter(s_fmvTex, TEXTURE_FILTER_BILINEAR); SetTextureWrap(s_fmvTex, TEXTURE_WRAP_CLAMP);
                    s_fmvW = fmvW; s_fmvH = fmvH;
                }
                UpdateTexture(s_fmvTex, fmvPix);
                const float fw = static_cast<float>(fmvW), fh = static_cast<float>(fmvH);
                const Rectangle fsrc{0.0f, 0.0f, fw, fh};
                const Rectangle fdst = dstRect;                 // the same 4:3 picture
                DrawTexturePro(s_fmvTex, fsrc, fdst, Vector2{0.0f, 0.0f}, 0.0f, WHITE);
            }
        }
        if (m_debugUiInitialized && m_debugUiDrawCallback)
        {
            m_debugUiDrawCallback(*this, m_debugUiUserData);
        }
        { extern void playerPadPoll(); playerPadPoll(); extern void playerMenuOver(const Rectangle &); if (s_cardPicture) playerMenuOver(dstRect); else playerMenuFrame(dstRect); }
        static double escSince = 0.0;
        if (!IsKeyDown(KEY_ESCAPE)) escSince = 0.0;
        else if (escSince == 0.0) escSince = GetTime();
        const bool escHeld = escSince != 0.0 && GetTime() - escSince > 1.2;
        if (escSince != 0.0)
            DrawText("Keep holding Esc to quit", static_cast<int>(dstRect.x) + 24, static_cast<int>(dstRect.y) + 24, 28, RAYWHITE);
        // V-sync for pictures that go through OpenGL; while the card shows its own, this window lies behind them and must not wait
        { static bool s_waits = false; const bool wait = !s_cardPicture && playerSetting("vsync", 1) != 0; if (wait != s_waits) { s_waits = wait; if (wait) SetWindowState(FLAG_VSYNC_HINT); else ClearWindowState(FLAG_VSYNC_HINT); } }
        EndDrawing(); padSample(false);
        if (s_drawT == 1)
        {   extern unsigned long long g_drawNs;
            g_drawNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - _dt0).count(); }

        if (actionPressed(kActWindow)) windowFlip();
        windowFollow();
        awayFrame();
        if (escHeld || WindowShouldClose())
        {
            RUNTIME_LOG("[run] window close requested, breaking out of loop");
            requestStop();
            break;
        }
    }

    // The player closes the game: ask the threads to end, but do not wait for ever for one that sleeps.
    std::fprintf(stderr, "[run] closing\n");
    saveStateFinish();
    std::thread([] {
        std::this_thread::sleep_for(std::chrono::seconds(2));
        std::fprintf(stderr, "[run] closed without waiting for the game thread\n");
        std::fflush(nullptr);
        std::_Exit(0);
    }).detach();
    requestStop();
    if (gameThread.joinable())
    {
        gameThread.join();
    }
    std::fprintf(stderr, "[run] game thread ended\n");

    if (m_debugUiInitialized && m_debugUiShutdownCallback)
    {
        m_debugUiShutdownCallback(*this, m_debugUiUserData);
        m_debugUiInitialized = false;
    }
    UnloadTexture(frameTex);
    CloseWindow();

    RUNTIME_LOG("[run] exiting loop");
}

