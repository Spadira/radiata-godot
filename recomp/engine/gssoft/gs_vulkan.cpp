// The Vulkan side of gs_gpu.h: one device, one queue, seven buffers, five compute programs. vulkan-1.dll comes with the graphics driver and is loaded at run time.
// PS2X_VKDEBUG=1 turns on the validation layer (Vulkan SDK), which prints what it finds; 2 also makes one mistake on purpose, to hear it speak.
// PS2X_GPUFAIL=N: the Nth piece of work fails, to test the way back to the processor.
#define VK_NO_PROTOTYPES
#define VK_USE_PLATFORM_WIN32_KHR
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include "gs_gpu.h"
#include <windows.h>
#include <vulkan/vulkan.h>
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include "gen/vk_DRAW.h"
#include "gen/vk_TAKE.h"
#include "gen/vk_PUT.h"
#include "gen/vk_KEEP.h"
#include "gen/vk_LIGHT.h"
#include "gen/vk_LAMPS.h"
#include "gen/vk_SOFTEN.h"
#include "gen/vk_CALM.h"
#include "gen/vk_SHOW.h"
#include "gen/vk_LOOK.h"

namespace
{
#define GLOBAL(F) F(vkCreateInstance) F(vkEnumerateInstanceLayerProperties)
#define INSTANCE(F) F(vkDestroyInstance) F(vkEnumeratePhysicalDevices) F(vkGetPhysicalDeviceProperties) F(vkGetPhysicalDeviceFeatures) F(vkGetPhysicalDeviceMemoryProperties) F(vkGetPhysicalDeviceQueueFamilyProperties) F(vkCreateDevice) F(vkGetDeviceProcAddr)
#define DEVICE(F) F(vkDestroyDevice) F(vkGetDeviceQueue) F(vkCreateBuffer) F(vkDestroyBuffer) F(vkGetBufferMemoryRequirements) F(vkAllocateMemory) F(vkFreeMemory) F(vkBindBufferMemory) F(vkMapMemory) F(vkInvalidateMappedMemoryRanges) \
    F(vkCreateShaderModule) F(vkDestroyShaderModule) F(vkCreateDescriptorSetLayout) F(vkDestroyDescriptorSetLayout) F(vkCreatePipelineLayout) F(vkDestroyPipelineLayout) F(vkCreateComputePipelines) F(vkDestroyPipeline) \
    F(vkCreateDescriptorPool) F(vkDestroyDescriptorPool) F(vkAllocateDescriptorSets) F(vkUpdateDescriptorSets) F(vkCreateCommandPool) F(vkDestroyCommandPool) F(vkResetCommandPool) F(vkAllocateCommandBuffers) \
    F(vkBeginCommandBuffer) F(vkEndCommandBuffer) F(vkCmdBindPipeline) F(vkCmdBindDescriptorSets) F(vkCmdPushConstants) F(vkCmdDispatch) F(vkCmdPipelineBarrier) F(vkCmdCopyBuffer) F(vkCmdFillBuffer) \
    F(vkQueueSubmit) F(vkCreateFence) F(vkDestroyFence) F(vkWaitForFences) F(vkResetFences) F(vkGetFenceStatus) F(vkDeviceWaitIdle)
// only for the window; without them the pictures go the long way
#define SCREEN_I(F) F(vkCreateWin32SurfaceKHR) F(vkDestroySurfaceKHR) F(vkGetPhysicalDeviceSurfaceSupportKHR) F(vkGetPhysicalDeviceSurfaceCapabilitiesKHR) F(vkGetPhysicalDeviceSurfaceFormatsKHR) F(vkGetPhysicalDeviceSurfacePresentModesKHR)
#define SCREEN_D(F) F(vkCreateSwapchainKHR) F(vkDestroySwapchainKHR) F(vkGetSwapchainImagesKHR) F(vkAcquireNextImageKHR) F(vkQueuePresentKHR) F(vkCreateSemaphore) F(vkDestroySemaphore) F(vkCreateImage) F(vkDestroyImage) \
    F(vkGetImageMemoryRequirements) F(vkBindImageMemory) F(vkCmdCopyBufferToImage) F(vkCmdCopyImageToBuffer) F(vkCmdBlitImage) F(vkCmdClearColorImage)

class VulkanDevice final : public GsDevice
{
#define DECLARE(f) PFN_##f f = nullptr;
    GLOBAL(DECLARE) INSTANCE(DECLARE) DEVICE(DECLARE) SCREEN_I(DECLARE) SCREEN_D(DECLARE)
#undef DECLARE
    struct Memory { VkBuffer buffer = VK_NULL_HANDLE; VkDeviceMemory memory = VK_NULL_HANDLE; uint8_t *at = nullptr; bool coherent = true; };
    struct Turn { Memory up; uint32_t used = 0; VkCommandPool pool = VK_NULL_HANDLE; VkCommandBuffer cmd = VK_NULL_HANDLE; VkFence fence = VK_NULL_HANDLE; VkDescriptorSet set = VK_NULL_HANDLE; bool open = false, away = false; };
    static constexpr int kTurns = 8; static constexpr uint32_t kRead = 64u << 20;
    HMODULE m_library = nullptr; VkInstance m_instance = VK_NULL_HANDLE; VkPhysicalDevice m_card = VK_NULL_HANDLE; VkDevice m_device = VK_NULL_HANDLE; VkQueue m_queue = VK_NULL_HANDLE; uint32_t m_family = 0;
    VkPhysicalDeviceMemoryProperties m_kinds{}; Memory m_buffer[Buffers], m_back; Turn m_turn[kTurns]; int m_now = 0;
    VkDescriptorSetLayout m_setLayout = VK_NULL_HANDLE; VkPipelineLayout m_layout = VK_NULL_HANDLE; VkDescriptorPool m_pool = VK_NULL_HANDLE; VkPipeline m_kernel[Kernels] = {};

    struct Screen
    {
        bool can = false; void *handle = nullptr; VkSurfaceKHR surface = VK_NULL_HANDLE; VkSwapchainKHR chain = VK_NULL_HANDLE; VkExtent2D size{}; bool old = false, bgr = true, hdr = false, wish = false, whole = false; std::vector<VkImage> images; std::vector<VkSemaphore> drawn;
        VkFence free = VK_NULL_HANDLE; int next = -1;           // the picture we were given, and whether the window has really let go of it
        VkImage picture = VK_NULL_HANDLE; VkDeviceMemory memory = VK_NULL_HANDLE; int w = 0, h = 0;
    } m_screen;
    VkSemaphore m_signal = VK_NULL_HANDLE;      // of the next submit

    static void need(VkResult r, const char *what) { if (r != VK_SUCCESS) throw std::runtime_error(std::string(what) + " failed (" + std::to_string((int)r) + ")"); }
    Memory make(VkDeviceSize size, VkBufferUsageFlags usage, std::initializer_list<VkMemoryPropertyFlags> wishes)
    {
        Memory m; VkBufferCreateInfo b{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO}; b.size = size; b.usage = usage; need(vkCreateBuffer(m_device, &b, nullptr, &m.buffer), "vkCreateBuffer");
        VkMemoryRequirements r; vkGetBufferMemoryRequirements(m_device, m.buffer, &r);
        for (VkMemoryPropertyFlags want : wishes) for (uint32_t i = 0; i < m_kinds.memoryTypeCount; ++i)
        {
            const VkMemoryPropertyFlags has = m_kinds.memoryTypes[i].propertyFlags; if (!(r.memoryTypeBits >> i & 1u) || (has & want) != want) continue;
            VkMemoryAllocateInfo a{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO}; a.allocationSize = r.size; a.memoryTypeIndex = i; if (vkAllocateMemory(m_device, &a, nullptr, &m.memory) != VK_SUCCESS) continue;
            need(vkBindBufferMemory(m_device, m.buffer, m.memory, 0), "vkBindBufferMemory"); m.coherent = has & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
            if (want & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) need(vkMapMemory(m_device, m.memory, 0, VK_WHOLE_SIZE, 0, (void **)&m.at), "vkMapMemory");
            return m;
        }
        vkDestroyBuffer(m_device, m.buffer, nullptr); throw std::runtime_error("not enough graphics memory");
    }
    void drop(Memory &m) { if (m.buffer) vkDestroyBuffer(m_device, m.buffer, nullptr); if (m.memory) vkFreeMemory(m_device, m.memory, nullptr); m = {}; }

    Turn &turn()                                                // the one that takes commands
    {
        Turn &t = m_turn[m_now]; if (t.open) return t;
        if (t.away) { need(vkWaitForFences(m_device, 1, &t.fence, VK_TRUE, ~0ull), "vkWaitForFences"); need(vkResetFences(m_device, 1, &t.fence), "vkResetFences"); t.away = false; }
        need(vkResetCommandPool(m_device, t.pool, 0), "vkResetCommandPool"); t.used = 0; VkCommandBufferBeginInfo b{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO}; b.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        need(vkBeginCommandBuffer(t.cmd, &b), "vkBeginCommandBuffer"); vkCmdBindDescriptorSets(t.cmd, VK_PIPELINE_BIND_POINT_COMPUTE, m_layout, 0, 1, &t.set, 0, nullptr); t.open = true; return t;
    }
    void after(VkCommandBuffer c)                               // everything before is finished and visible to everything after
    {
        VkMemoryBarrier b{VK_STRUCTURE_TYPE_MEMORY_BARRIER}; b.srcAccessMask = VK_ACCESS_SHADER_WRITE_BIT | VK_ACCESS_TRANSFER_WRITE_BIT; b.dstAccessMask = VK_ACCESS_SHADER_READ_BIT | VK_ACCESS_SHADER_WRITE_BIT | VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_TRANSFER_WRITE_BIT;
        const VkPipelineStageFlags s = VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT; vkCmdPipelineBarrier(c, s, s, 0, 1, &b, 0, nullptr, 0, nullptr);
    }
    void copyRegions(VkBuffer to, VkBuffer from, const std::vector<Region> &r)
    { if (r.empty()) return; std::vector<VkBufferCopy> c; c.reserve(r.size()); for (const Region &k : r) c.push_back({k.from, k.to, k.size}); Turn &t = turn(); after(t.cmd); vkCmdCopyBuffer(t.cmd, from, to, (uint32_t)c.size(), c.data()); }

public:
    void open(int instances, const uint32_t *luts, uint32_t lutWords)
    {
        m_library = LoadLibraryA("vulkan-1.dll"); if (!m_library) throw std::runtime_error("there is no Vulkan driver"); const auto get = (PFN_vkGetInstanceProcAddr)GetProcAddress(m_library, "vkGetInstanceProcAddr"); if (!get) throw std::runtime_error("vulkan-1.dll is damaged");
#define LOAD(f) f = (PFN_##f)get(m_instance, #f); if (!f) throw std::runtime_error(#f " is missing");
        GLOBAL(LOAD)
        VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO}; app.apiVersion = VK_API_VERSION_1_1; VkInstanceCreateInfo i{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO}; i.pApplicationInfo = &app;
        const char *layer = "VK_LAYER_KHRONOS_validation"; if (std::getenv("PS2X_VKDEBUG")) { i.enabledLayerCount = 1; i.ppEnabledLayerNames = &layer; }
        const char *const surface[3] = {VK_KHR_SURFACE_EXTENSION_NAME, VK_KHR_WIN32_SURFACE_EXTENSION_NAME, VK_EXT_SWAPCHAIN_COLOR_SPACE_EXTENSION_NAME}; i.enabledExtensionCount = 3; i.ppEnabledExtensionNames = surface; m_screen.can = true;
        if (vkCreateInstance(&i, nullptr, &m_instance) == VK_ERROR_EXTENSION_NOT_PRESENT) { i.enabledExtensionCount = 2; m_instance = VK_NULL_HANDLE; }      // without HDR then
        if (!m_instance && vkCreateInstance(&i, nullptr, &m_instance) == VK_ERROR_EXTENSION_NOT_PRESENT) { m_screen.can = false; i.enabledExtensionCount = 0; m_instance = VK_NULL_HANDLE; }
        if (!m_instance) need(vkCreateInstance(&i, nullptr, &m_instance), "vkCreateInstance");
        INSTANCE(LOAD)
#undef LOAD
#define LOAD(f) f = (PFN_##f)get(m_instance, #f); m_screen.can &= f != nullptr;
        SCREEN_I(LOAD)
#undef LOAD
        uint32_t n = 0; vkEnumeratePhysicalDevices(m_instance, &n, nullptr); std::vector<VkPhysicalDevice> cards(n); vkEnumeratePhysicalDevices(m_instance, &n, cards.data()); int best = -1;
        for (VkPhysicalDevice c : cards)
        {
            VkPhysicalDeviceProperties p; vkGetPhysicalDeviceProperties(c, &p); VkPhysicalDeviceFeatures f; vkGetPhysicalDeviceFeatures(c, &f); if (!f.shaderFloat64 || !f.shaderInt64 || p.apiVersion < VK_API_VERSION_1_1 || p.limits.maxStorageBufferRange < 128u << 20) continue;
            const int worth = p.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 3 : p.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ? 2 : p.deviceType == VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU ? 1 : 0; if (worth <= best) continue;
            uint32_t q = 0; vkGetPhysicalDeviceQueueFamilyProperties(c, &q, nullptr); std::vector<VkQueueFamilyProperties> families(q); vkGetPhysicalDeviceQueueFamilyProperties(c, &q, families.data());
            for (uint32_t k = 0; k < q; ++k) if ((families[k].queueFlags & (VK_QUEUE_COMPUTE_BIT | VK_QUEUE_GRAPHICS_BIT)) == (VK_QUEUE_COMPUTE_BIT | VK_QUEUE_GRAPHICS_BIT)) { best = worth; m_card = c; m_family = k; name = std::string("Vulkan, ") + p.deviceName; break; }
        }
        if (!m_card) throw std::runtime_error("no graphics card with what is needed (64-bit numbers in shaders)");
        vkGetPhysicalDeviceMemoryProperties(m_card, &m_kinds);
        const float one = 1.0f; VkDeviceQueueCreateInfo q{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO}; q.queueFamilyIndex = m_family; q.queueCount = 1; q.pQueuePriorities = &one; VkPhysicalDeviceFeatures f{}; f.shaderFloat64 = f.shaderInt64 = VK_TRUE;
        VkDeviceCreateInfo d{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO}; d.queueCreateInfoCount = 1; d.pQueueCreateInfos = &q; d.pEnabledFeatures = &f; const char *const chain = VK_KHR_SWAPCHAIN_EXTENSION_NAME;
        if (m_screen.can) { d.enabledExtensionCount = 1; d.ppEnabledExtensionNames = &chain; if (vkCreateDevice(m_card, &d, nullptr, &m_device) != VK_SUCCESS) { m_device = VK_NULL_HANDLE; m_screen.can = false; d.enabledExtensionCount = 0; } }
        if (!m_device) need(vkCreateDevice(m_card, &d, nullptr, &m_device), "vkCreateDevice");
#define LOAD(f) f = (PFN_##f)vkGetDeviceProcAddr(m_device, #f); if (!f) throw std::runtime_error(#f " is missing");
        DEVICE(LOAD)
#undef LOAD
#define LOAD(f) f = (PFN_##f)vkGetDeviceProcAddr(m_device, #f); m_screen.can &= f != nullptr;
        if (m_screen.can) { SCREEN_D(LOAD) }
#undef LOAD
        vkGetDeviceQueue(m_device, m_family, 0, &m_queue);

        const VkBufferUsageFlags all = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT; const VkMemoryPropertyFlags local = VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, seen = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
        const VkDeviceSize each = (VkDeviceSize)instances << 22, sizes[Buffers] = {each, each, (VkDeviceSize)instances << 23, each, (VkDeviceSize)instances << 21, 0, (VkDeviceSize)lutWords * 4u, kWindow * 4u, 256u};      // the picture has at most 1024 x 512 pixels per instance
        for (int k = 0; k < Buffers; ++k) if (sizes[k]) m_buffer[k] = make(sizes[k], all, {local});
        m_back = make(kRead, VK_BUFFER_USAGE_TRANSFER_DST_BIT, {VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_CACHED_BIT, seen});

        VkDescriptorSetLayoutBinding b[Buffers]; for (uint32_t k = 0; k < Buffers; ++k) b[k] = {k, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, nullptr};
        VkDescriptorSetLayoutCreateInfo l{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO}; l.bindingCount = Buffers; l.pBindings = b; need(vkCreateDescriptorSetLayout(m_device, &l, nullptr, &m_setLayout), "vkCreateDescriptorSetLayout");
        const VkPushConstantRange range{VK_SHADER_STAGE_COMPUTE_BIT, 0, 128}; VkPipelineLayoutCreateInfo p{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO}; p.setLayoutCount = 1; p.pSetLayouts = &m_setLayout; p.pushConstantRangeCount = 1; p.pPushConstantRanges = &range; need(vkCreatePipelineLayout(m_device, &p, nullptr, &m_layout), "vkCreatePipelineLayout");
        const struct { const void *code; size_t size; } code[Kernels] = {{vk_DRAW, sizeof vk_DRAW}, {vk_TAKE, sizeof vk_TAKE}, {vk_PUT, sizeof vk_PUT}, {vk_KEEP, sizeof vk_KEEP}, {vk_SHOW, sizeof vk_SHOW}, {vk_LOOK, sizeof vk_LOOK}, {vk_LIGHT, sizeof vk_LIGHT}, {vk_LAMPS, sizeof vk_LAMPS}, {vk_SOFTEN, sizeof vk_SOFTEN}, {vk_CALM, sizeof vk_CALM}};
        for (int k = 0; k < Kernels; ++k)
        {
            std::vector<uint32_t> words(code[k].size / 4u); std::memcpy(words.data(), code[k].code, code[k].size); VkShaderModuleCreateInfo s{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO}; s.codeSize = code[k].size; s.pCode = words.data(); VkShaderModule module; need(vkCreateShaderModule(m_device, &s, nullptr, &module), "vkCreateShaderModule");
            VkComputePipelineCreateInfo c{VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO}; c.layout = m_layout; c.stage = {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0, VK_SHADER_STAGE_COMPUTE_BIT, module, "main", nullptr};
            const VkResult r = vkCreateComputePipelines(m_device, VK_NULL_HANDLE, 1, &c, nullptr, &m_kernel[k]); vkDestroyShaderModule(m_device, module, nullptr); need(r, "vkCreateComputePipelines");
        }
        const VkDescriptorPoolSize size{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, Buffers * kTurns}; VkDescriptorPoolCreateInfo o{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO}; o.maxSets = kTurns; o.poolSizeCount = 1; o.pPoolSizes = &size; need(vkCreateDescriptorPool(m_device, &o, nullptr, &m_pool), "vkCreateDescriptorPool");
        for (Turn &t : m_turn)
        {
            t.up = make(kRoom, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT, {seen | local, seen});
            VkCommandPoolCreateInfo c{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO}; c.queueFamilyIndex = m_family; need(vkCreateCommandPool(m_device, &c, nullptr, &t.pool), "vkCreateCommandPool");
            VkCommandBufferAllocateInfo a{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO}; a.commandPool = t.pool; a.commandBufferCount = 1; need(vkAllocateCommandBuffers(m_device, &a, &t.cmd), "vkAllocateCommandBuffers");
            VkFenceCreateInfo e{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO}; need(vkCreateFence(m_device, &e, nullptr, &t.fence), "vkCreateFence");
            VkDescriptorSetAllocateInfo s{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO}; s.descriptorPool = m_pool; s.descriptorSetCount = 1; s.pSetLayouts = &m_setLayout; need(vkAllocateDescriptorSets(m_device, &s, &t.set), "vkAllocateDescriptorSets");
            VkDescriptorBufferInfo info[Buffers]; VkWriteDescriptorSet w[Buffers];
            for (uint32_t k = 0; k < Buffers; ++k) { info[k] = {k == Up ? t.up.buffer : m_buffer[k].buffer, 0, VK_WHOLE_SIZE}; w[k] = {VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, nullptr, t.set, k, 0, 1, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, nullptr, &info[k], nullptr}; }
            vkUpdateDescriptorSets(m_device, Buffers, w, 0, nullptr);
        }
        if (const char *e = std::getenv("PS2X_VKDEBUG"); e && e[0] == '2') vkCmdFillBuffer(turn().cmd, m_buffer[Lut].buffer, 0, 3, 0);      // wrong on purpose: does the validation layer speak?
        uint32_t word; std::memcpy(reserve(lutWords * 4u, word), luts, lutWords * 4u); send(Lut, {{word * 4u, 0u, lutWords * 4u}});
    }
    ~VulkanDevice() override
    {
        if (m_device && vkDeviceWaitIdle)
        {
            vkDeviceWaitIdle(m_device); closeScreen(); for (Turn &t : m_turn) { drop(t.up); if (t.fence) vkDestroyFence(m_device, t.fence, nullptr); if (t.pool) vkDestroyCommandPool(m_device, t.pool, nullptr); }
            for (Memory &m : m_buffer) drop(m); drop(m_back); for (VkPipeline k : m_kernel) if (k) vkDestroyPipeline(m_device, k, nullptr);
            if (m_pool) vkDestroyDescriptorPool(m_device, m_pool, nullptr); if (m_layout) vkDestroyPipelineLayout(m_device, m_layout, nullptr); if (m_setLayout) vkDestroyDescriptorSetLayout(m_device, m_setLayout, nullptr); vkDestroyDevice(m_device, nullptr);
        }
        if (m_instance && vkDestroyInstance) vkDestroyInstance(m_instance, nullptr);
        if (m_library) FreeLibrary(m_library);
    }

    uint8_t *reserve(uint32_t bytes, uint32_t &word) override
    {
        if (bytes > kRoom) throw std::runtime_error("too much at once"); Turn *t = &turn(); if (t->used + bytes > kRoom) { submit(); t = &turn(); }
        word = t->used / 4u; uint8_t *p = t->up.at + t->used; t->used += (bytes + 255u) & ~255u; return p;
    }
    void send(Buffer to, const std::vector<Region> &r) override { copyRegions(m_buffer[to].buffer, turn().up.buffer, r); }
    void copy(Buffer to, Buffer from, const std::vector<Region> &r) override { copyRegions(m_buffer[to].buffer, m_buffer[from].buffer, r); }
    void fill(Buffer to, uint64_t at, uint64_t bytes, uint32_t value) override { Turn &t = turn(); after(t.cmd); vkCmdFillBuffer(t.cmd, m_buffer[to].buffer, at, bytes, value); }
    void run(Kernel k, const uint32_t (&push)[32], uint32_t x, uint32_t y, uint32_t z) override
    { Turn &t = turn(); after(t.cmd); vkCmdBindPipeline(t.cmd, VK_PIPELINE_BIND_POINT_COMPUTE, m_kernel[k]); vkCmdPushConstants(t.cmd, m_layout, VK_SHADER_STAGE_COMPUTE_BIT, 0, 128, push); vkCmdDispatch(t.cmd, x, y, z); }
    const uint8_t *read(Buffer from, const std::vector<Region> &r) override
    {
        copyRegions(m_back.buffer, m_buffer[from].buffer, r); Turn &t = turn();
        VkMemoryBarrier b{VK_STRUCTURE_TYPE_MEMORY_BARRIER}; b.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT; b.dstAccessMask = VK_ACCESS_HOST_READ_BIT; vkCmdPipelineBarrier(t.cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0, 1, &b, 0, nullptr, 0, nullptr);
        submit(); need(vkWaitForFences(m_device, 1, &t.fence, VK_TRUE, ~0ull), "vkWaitForFences");
        if (!m_back.coherent) { VkMappedMemoryRange k{VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE}; k.memory = m_back.memory; k.size = VK_WHOLE_SIZE; vkInvalidateMappedMemoryRanges(m_device, 1, &k); }
        return m_back.at;
    }
    void dropFree()                                             // a fence the window still holds is left alone
    { Screen &z = m_screen; if (z.free && (z.next < 0 || vkWaitForFences(m_device, 1, &z.free, VK_TRUE, 20000000ull) == VK_SUCCESS)) vkDestroyFence(m_device, z.free, nullptr); z.free = VK_NULL_HANDLE; z.next = -1; }
    void closeScreen()
    {
        Screen &z = m_screen; if (z.chain) vkDestroySwapchainKHR(m_device, z.chain, nullptr); for (VkSemaphore k : z.drawn) vkDestroySemaphore(m_device, k, nullptr); dropFree();
        if (z.surface) vkDestroySurfaceKHR(m_instance, z.surface, nullptr); if (z.picture) vkDestroyImage(m_device, z.picture, nullptr); if (z.memory) vkFreeMemory(m_device, z.memory, nullptr); const bool can = z.can; z = Screen{}; z.can = can;
    }
    bool openScreen(void *handle)                               // the pictures the window shows in turn, as large as it is now; false: it has no size
    {
        Screen &z = m_screen; if (z.surface && z.handle != handle) { vkDeviceWaitIdle(m_device); closeScreen(); }
        VkSemaphoreCreateInfo e{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        if (!z.surface)
        {
            VkWin32SurfaceCreateInfoKHR i{VK_STRUCTURE_TYPE_WIN32_SURFACE_CREATE_INFO_KHR}; i.hinstance = GetModuleHandleA(nullptr); i.hwnd = (HWND)handle; need(vkCreateWin32SurfaceKHR(m_instance, &i, nullptr, &z.surface), "vkCreateWin32SurfaceKHR"); z.handle = handle;
            VkBool32 good = VK_FALSE; vkGetPhysicalDeviceSurfaceSupportKHR(m_card, m_family, z.surface, &good); if (!good) throw std::runtime_error("this card cannot show pictures in the window");
        }
        VkSurfaceCapabilitiesKHR a; need(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(m_card, z.surface, &a), "vkGetPhysicalDeviceSurfaceCapabilitiesKHR"); if (!a.currentExtent.width || !a.currentExtent.height) return false;
        const bool hdr = gsWindow.look && gsWindow.hdr; const bool whole = gsWindow.whole; if (z.wish != hdr || z.whole != whole) { z.wish = hdr; z.whole = whole; z.old = true; }
        if (z.chain && !z.old && a.currentExtent.width == z.size.width && a.currentExtent.height == z.size.height) return true;
        uint32_t n = 0; vkGetPhysicalDeviceSurfaceFormatsKHR(m_card, z.surface, &n, nullptr); std::vector<VkSurfaceFormatKHR> f(n); vkGetPhysicalDeviceSurfaceFormatsKHR(m_card, z.surface, &n, f.data()); VkSurfaceFormatKHR format{VK_FORMAT_UNDEFINED, VK_COLOR_SPACE_SRGB_NONLINEAR_KHR};
        for (const auto &k : f) if ((k.format == VK_FORMAT_B8G8R8A8_UNORM || k.format == VK_FORMAT_R8G8B8A8_UNORM) && k.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) { format = k; break; }
        if (format.format == VK_FORMAT_UNDEFINED) throw std::runtime_error("the window has no usual colours"); if (hdr) for (const auto &k : f) if (k.format == VK_FORMAT_A2B10G10R10_UNORM_PACK32 && k.colorSpace == VK_COLOR_SPACE_HDR10_ST2084_EXT) format = k;
        z.bgr = format.format == VK_FORMAT_B8G8R8A8_UNORM; z.hdr = format.colorSpace == VK_COLOR_SPACE_HDR10_ST2084_EXT;
        n = 0; vkGetPhysicalDeviceSurfacePresentModesKHR(m_card, z.surface, &n, nullptr); std::vector<VkPresentModeKHR> modes(n); vkGetPhysicalDeviceSurfacePresentModesKHR(m_card, z.surface, &n, modes.data()); VkPresentModeKHR mode = VK_PRESENT_MODE_FIFO_KHR;
        if (whole) { for (VkPresentModeKHR k : modes) if (k == VK_PRESENT_MODE_MAILBOX_KHR) mode = k; }
        else for (VkPresentModeKHR want : {VK_PRESENT_MODE_FIFO_RELAXED_KHR, VK_PRESENT_MODE_MAILBOX_KHR, VK_PRESENT_MODE_IMMEDIATE_KHR}) for (VkPresentModeKHR k : modes) if (k == want) mode = k;       // the game has its own clock: never wait for the monitor, the newest picture wins
        vkDeviceWaitIdle(m_device); VkSwapchainCreateInfoKHR c{VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR}; c.surface = z.surface; c.minImageCount = std::max(3u, a.minImageCount); if (a.maxImageCount) c.minImageCount = std::min(c.minImageCount, a.maxImageCount);
        c.imageFormat = format.format; c.imageColorSpace = format.colorSpace; c.imageExtent = a.currentExtent; c.imageArrayLayers = 1; c.imageUsage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | (a.supportedUsageFlags & VK_IMAGE_USAGE_TRANSFER_SRC_BIT);
        c.preTransform = a.currentTransform; c.compositeAlpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR; c.presentMode = mode; c.clipped = VK_TRUE; c.oldSwapchain = z.chain; VkSwapchainKHR made = VK_NULL_HANDLE; const VkResult r = vkCreateSwapchainKHR(m_device, &c, nullptr, &made);
        if (z.chain) vkDestroySwapchainKHR(m_device, z.chain, nullptr); dropFree(); z.chain = made; need(r, "vkCreateSwapchainKHR"); z.size = a.currentExtent; z.old = false; VkFenceCreateInfo q{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO}; need(vkCreateFence(m_device, &q, nullptr, &z.free), "vkCreateFence");
        n = 0; vkGetSwapchainImagesKHR(m_device, z.chain, &n, nullptr); z.images.resize(n); vkGetSwapchainImagesKHR(m_device, z.chain, &n, z.images.data()); while (z.drawn.size() < n) { VkSemaphore k; need(vkCreateSemaphore(m_device, &e, nullptr, &k), "vkCreateSemaphore"); z.drawn.push_back(k); }
        std::fprintf(stderr, "[gssoft] the card shows its pictures itself: %u x %u, %u in turn, mode %d%s\n", z.size.width, z.size.height, n, (int)mode, z.hdr ? ", HDR" : ""); return true;
    }
    void pictureOf(int w, int h)
    {
        Screen &z = m_screen; if (z.picture && z.w == w && z.h == h) return;
        vkDeviceWaitIdle(m_device); if (z.picture) vkDestroyImage(m_device, z.picture, nullptr); if (z.memory) vkFreeMemory(m_device, z.memory, nullptr); z.picture = VK_NULL_HANDLE; z.memory = VK_NULL_HANDLE;
        VkImageCreateInfo i{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO}; i.imageType = VK_IMAGE_TYPE_2D; i.format = VK_FORMAT_R8G8B8A8_UNORM; i.extent = {(uint32_t)w, (uint32_t)h, 1}; i.mipLevels = i.arrayLayers = 1; i.samples = VK_SAMPLE_COUNT_1_BIT; i.usage = VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
        need(vkCreateImage(m_device, &i, nullptr, &z.picture), "vkCreateImage"); VkMemoryRequirements r; vkGetImageMemoryRequirements(m_device, z.picture, &r); z.w = w; z.h = h;
        for (uint32_t k = 0; k < m_kinds.memoryTypeCount && !z.memory; ++k) if (r.memoryTypeBits >> k & 1u && m_kinds.memoryTypes[k].propertyFlags & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT) { VkMemoryAllocateInfo a{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO}; a.allocationSize = r.size; a.memoryTypeIndex = k; if (vkAllocateMemory(m_device, &a, nullptr, &z.memory) != VK_SUCCESS) z.memory = VK_NULL_HANDLE; }
        if (!z.memory) throw std::runtime_error("not enough graphics memory"); need(vkBindImageMemory(m_device, z.picture, z.memory, 0), "vkBindImageMemory");
    }
    bool window(int w, int h, int n) override
    {
        Screen &z = m_screen; void *const handle = gsWindow.handle; if (!z.can || !handle) return false;
        try
        {
            if (!openScreen(handle)) return false; pictureOf(w, h);
            for (int again = 0; z.next < 0; ++again)
            {
                uint32_t k = 0; const VkResult r = vkAcquireNextImageKHR(m_device, z.chain, 0ull, VK_NULL_HANDLE, z.free, &k); if (r == VK_SUCCESS || r == VK_SUBOPTIMAL_KHR) { z.next = (int)k; break; }
                if (r == VK_TIMEOUT || r == VK_NOT_READY) break; if (r != VK_ERROR_OUT_OF_DATE_KHR || again) need(r, "vkAcquireNextImageKHR"); z.old = true; if (!openScreen(handle)) return false;
            }
            // A covered window lets go of none, and nobody sees it. The drawing must never wait for that: such a picture is passed over.
            const bool busy = z.next < 0 || vkGetFenceStatus(m_device, z.free) != VK_SUCCESS; static const bool time = std::getenv("PS2X_SHOWTIME") != nullptr; static int count = 0, over = 0;
            if (time) { over += busy; if (++count == 300) { std::fprintf(stderr, "[showtime] %d of 300 pictures passed over\n", over); count = over = 0; } }
            if (busy) return true;
            need(vkResetFences(m_device, 1, &z.free), "vkResetFences"); const uint32_t k = (uint32_t)z.next; z.next = -1; const uint32_t line = stride(z.size.width);
            const bool drawn = (gsWindow.look || z.hdr || gsWindow.lying()) && line * z.size.height <= kWindow; if (drawn) look(w, h, n, z.size.width, z.size.height, z.hdr, z.bgr);
            Turn *const t = &turn();
            const auto turnTo = [&](VkImage i, VkImageLayout from, VkImageLayout to, VkAccessFlags before, VkAccessFlags then, VkPipelineStageFlags last) {
                VkImageMemoryBarrier b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER}; b.srcAccessMask = before; b.dstAccessMask = then; b.oldLayout = from; b.newLayout = to; b.srcQueueFamilyIndex = b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED; b.image = i; b.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
                vkCmdPipelineBarrier(t->cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, last, 0, 0, nullptr, 0, nullptr, 1, &b); };
            constexpr VkImageLayout kNew = VK_IMAGE_LAYOUT_UNDEFINED, kTo = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, kFrom = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL; constexpr VkAccessFlags W = VK_ACCESS_TRANSFER_WRITE_BIT, R = VK_ACCESS_TRANSFER_READ_BIT; constexpr VkPipelineStageFlags T = VK_PIPELINE_STAGE_TRANSFER_BIT;
            const VkImage to = z.images[k]; const VkImageSubresourceLayers one{VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}; after(t->cmd);
            if (drawn) { turnTo(to, kNew, kTo, 0, W, T); VkBufferImageCopy c{}; c.bufferRowLength = line; c.imageSubresource = one; c.imageExtent = {z.size.width, z.size.height, 1}; vkCmdCopyBufferToImage(t->cmd, m_buffer[InWindow].buffer, to, kTo, 1, &c); }
            else
            {
            turnTo(z.picture, kNew, kTo, 0, W, T); VkBufferImageCopy c{}; c.imageSubresource = one; c.imageExtent = {(uint32_t)w, (uint32_t)h, 1}; vkCmdCopyBufferToImage(t->cmd, m_buffer[Shown].buffer, z.picture, kTo, 1, &c); turnTo(z.picture, kTo, kFrom, W, R, T);
            turnTo(to, kNew, kTo, 0, W, T); const VkClearColorValue black{{0, 0, 0, 1}}; const VkImageSubresourceRange all{VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}; vkCmdClearColorImage(t->cmd, to, kTo, &black, 1, &all); turnTo(to, kTo, kTo, W, W, T);
            const Place at = place(z.size.width, z.size.height);
            VkImageBlit b{}; b.srcSubresource = b.dstSubresource = one; b.srcOffsets[1] = {w, h, 1}; b.dstOffsets[0] = {at.x, at.y, 0}; b.dstOffsets[1] = {at.x + at.w, at.y + at.h, 1};
            vkCmdBlitImage(t->cmd, z.picture, kFrom, to, kTo, 1, &b, VK_FILTER_LINEAR);
            }
            const bool grab = !drawn && gsWindow.grab && (uint64_t)z.size.width * z.size.height * 4u <= kRead; const VkFence fence = t->fence;
            if (grab) { turnTo(to, kTo, kFrom, W, R, T); VkBufferImageCopy g{}; g.imageSubresource = one; g.imageExtent = {z.size.width, z.size.height, 1}; vkCmdCopyImageToBuffer(t->cmd, to, kFrom, m_back.buffer, 1, &g); }
            turnTo(to, grab ? kFrom : kTo, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, grab ? R : W, 0, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
            m_signal = z.drawn[k]; submit(); m_signal = VK_NULL_HANDLE;
            if (grab)
            {
                need(vkWaitForFences(m_device, 1, &fence, VK_TRUE, ~0ull), "vkWaitForFences"); if (!m_back.coherent) { VkMappedMemoryRange q{VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE}; q.memory = m_back.memory; q.size = VK_WHOLE_SIZE; vkInvalidateMappedMemoryRanges(m_device, 1, &q); }
                std::lock_guard<std::mutex> l(gsWindow.lock); gsWindow.w = (int)z.size.width; gsWindow.h = (int)z.size.height; gsWindow.px.resize((size_t)gsWindow.w * gsWindow.h); std::memcpy(gsWindow.px.data(), m_back.at, gsWindow.px.size() * 4u);
                for (uint32_t &v : gsWindow.px) v = 0xFF000000u | (z.bgr ? (v & 0xFF00u) | (v >> 16 & 0xFFu) | (v & 0xFFu) << 16 : v & 0xFFFFFFu); gsWindow.grab = false;
            }
            VkPresentInfoKHR p{VK_STRUCTURE_TYPE_PRESENT_INFO_KHR}; p.waitSemaphoreCount = 1; p.pWaitSemaphores = &z.drawn[k]; p.swapchainCount = 1; p.pSwapchains = &z.chain; p.pImageIndices = &k; const VkResult r = vkQueuePresentKHR(m_queue, &p);
            if (r == VK_ERROR_OUT_OF_DATE_KHR || r == VK_SUBOPTIMAL_KHR) z.old = true; else need(r, "vkQueuePresentKHR"); if (drawn && gsWindow.grab) grabbed(z.size.width, z.size.height, z.hdr, z.bgr); return true;
        }
        catch (const std::exception &e)                         // the window can go on without this
        { m_signal = VK_NULL_HANDLE; if (std::strstr(e.what(), "(-4)") || std::strstr(e.what(), "PS2X_GPUFAIL")) throw; z.can = false; std::fprintf(stderr, "[gssoft] the card cannot show its pictures itself: %s\n", e.what()); return false; }
    }
    void room(Buffer of, uint64_t bytes) override
    {
        submit(); need(vkDeviceWaitIdle(m_device), "vkDeviceWaitIdle"); drop(m_buffer[of]);
        m_buffer[of] = make(bytes, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT, {VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT}); const VkDescriptorBufferInfo i{m_buffer[of].buffer, 0, VK_WHOLE_SIZE};
        for (Turn &t : m_turn) { const VkWriteDescriptorSet w{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, nullptr, t.set, (uint32_t)of, 0, 1, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, nullptr, &i, nullptr}; vkUpdateDescriptorSets(m_device, 1, &w, 0, nullptr); }
    }
    void submit() override
    {
        Turn &t = m_turn[m_now]; if (!t.open) return;
        static const int fail = [] { const char *e = std::getenv("PS2X_GPUFAIL"); return e ? std::atoi(e) : 0; }(); static int sent = 0; if (fail && ++sent == fail) throw std::runtime_error("PS2X_GPUFAIL (a test)");
        need(vkEndCommandBuffer(t.cmd), "vkEndCommandBuffer"); VkSubmitInfo s{VK_STRUCTURE_TYPE_SUBMIT_INFO}; s.commandBufferCount = 1; s.pCommandBuffers = &t.cmd;
        if (m_signal) { s.signalSemaphoreCount = 1; s.pSignalSemaphores = &m_signal; }
        need(vkQueueSubmit(m_queue, 1, &s, t.fence), "vkQueueSubmit"); t.open = false; t.away = true; m_now = (m_now + 1) % kTurns;
    }
};
}

GsDevice *gsVulkanDevice(int instances, const uint32_t *luts, uint32_t lutWords, std::string &why)
{ auto d = std::make_unique<VulkanDevice>(); try { d->open(instances, luts, lutWords); return d.release(); } catch (const std::exception &e) { why = e.what(); return nullptr; } }
