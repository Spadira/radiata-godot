// The Direct3D 12 side of gs_gpu.h, for computers whose Vulkan driver is missing or poor. Same buffers and the same compute programs as gs_vulkan.cpp (gs_kernels.hlsl).
// PS2X_D3DDEBUG=1 turns on the debug layer (Windows' optional "Graphics Tools") and prints what it finds. PS2X_GPUFAIL=N: the Nth piece of work fails (a test).
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include "gs_gpu.h"
#include <windows.h>
#include <d3d12.h>
#include <d3d12sdklayers.h>
#include <dxgi1_6.h>
#include <wrl/client.h>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include "gen/dx_DRAW.h"
#include "gen/dx_TAKE.h"
#include "gen/dx_PUT.h"
#include "gen/dx_KEEP.h"
#include "gen/dx_LIGHT.h"
#include "gen/dx_LAMPS.h"
#include "gen/dx_SOFTEN.h"
#include "gen/dx_CALM.h"
#include "gen/dx_SHOW.h"
#include "gen/dx_LOOK.h"

namespace
{
using Microsoft::WRL::ComPtr;
class D3d12Device final : public GsDevice
{
    struct Turn { ComPtr<ID3D12Resource> up, near_; uint8_t *at = nullptr; uint32_t used = 0, moved = 0; ComPtr<ID3D12CommandAllocator> memory; UINT64 fence = 0; bool open = false; };     // near_: the same bytes in the card's own memory
    static constexpr int kTurns = 8; static constexpr uint32_t kRead = 64u << 20;
    HMODULE m_d3d = nullptr, m_dxgi = nullptr;
    ComPtr<ID3D12Device> m_device; ComPtr<ID3D12CommandQueue> m_queue; ComPtr<ID3D12GraphicsCommandList> m_list; ComPtr<ID3D12Fence> m_fence; UINT64 m_sent = 0; HANDLE m_event = nullptr; ComPtr<ID3D12InfoQueue> m_says;
    ComPtr<ID3D12RootSignature> m_root; ComPtr<ID3D12PipelineState> m_kernel[Kernels]; ComPtr<ID3D12Resource> m_buffer[Buffers], m_back; uint8_t *m_backAt = nullptr; D3D12_RESOURCE_STATES m_state[Buffers] = {}, m_nearState = D3D12_RESOURCE_STATE_COMMON;
    Turn m_turn[kTurns]; int m_now = 0;
    static constexpr UINT kInTurn = 3; ComPtr<IDXGIFactory6> m_factory; struct Screen { bool can = true; void *handle = nullptr; ComPtr<IDXGISwapChain3> chain; UINT w = 0, h = 0; bool hdr = false, tears = false; } m_screen;

    static void need(HRESULT r, const char *what) { if (FAILED(r)) { char t[96]; std::snprintf(t, sizeof t, "%s failed (%08lx)", what, (unsigned long)r); throw std::runtime_error(t); } }
    void listen()
    {
        if (!m_says) return;
        for (UINT64 i = 0, n = m_says->GetNumStoredMessages(); i < n; ++i) { SIZE_T size = 0; m_says->GetMessage(i, nullptr, &size); std::vector<char> b(size); auto *m = (D3D12_MESSAGE *)b.data(); if (SUCCEEDED(m_says->GetMessage(i, m, &size)) && m->Severity <= D3D12_MESSAGE_SEVERITY_WARNING) std::fprintf(stderr, "[d3d12] %s\n", m->pDescription); }
        m_says->ClearStoredMessages();
    }
    ComPtr<ID3D12Resource> make(UINT64 size, D3D12_HEAP_TYPE kind, D3D12_RESOURCE_STATES state, bool written)
    {
        D3D12_HEAP_PROPERTIES h{}; h.Type = kind; D3D12_RESOURCE_DESC d{}; d.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER; d.Width = size; d.Height = 1; d.DepthOrArraySize = 1; d.MipLevels = 1; d.SampleDesc.Count = 1; d.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR; d.Flags = written ? D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS : D3D12_RESOURCE_FLAG_NONE;
        ComPtr<ID3D12Resource> r; need(m_device->CreateCommittedResource(&h, D3D12_HEAP_FLAG_NONE, &d, state, nullptr, IID_PPV_ARGS(&r)), "CreateCommittedResource"); return r;
    }
    void wait(UINT64 value) { if (m_fence->GetCompletedValue() < value) { need(m_fence->SetEventOnCompletion(value, m_event), "SetEventOnCompletion"); WaitForSingleObject(m_event, INFINITE); } if (m_fence->GetCompletedValue() == UINT64_MAX) need(m_device->GetDeviceRemovedReason(), "the device"); }
    Turn &turn()
    {
        Turn &t = m_turn[m_now]; if (t.open) return t;
        wait(t.fence); need(t.memory->Reset(), "Reset"); need(m_list->Reset(t.memory.Get(), nullptr), "Reset"); t.used = t.moved = 0; t.open = true;
        for (auto &s : m_state) s = D3D12_RESOURCE_STATE_COMMON; m_nearState = D3D12_RESOURCE_STATE_COMMON;                    // buffers fall back to this by themselves between two lists
        m_list->SetComputeRootSignature(m_root.Get()); for (int k = 0; k < 5; ++k) m_list->SetComputeRootUnorderedAccessView(1 + k, m_buffer[k]->GetGPUVirtualAddress());
        m_list->SetComputeRootShaderResourceView(6, t.near_->GetGPUVirtualAddress()); m_list->SetComputeRootShaderResourceView(7, m_buffer[Lut]->GetGPUVirtualAddress()); m_list->SetComputeRootUnorderedAccessView(8, m_buffer[InWindow]->GetGPUVirtualAddress()); m_list->SetComputeRootShaderResourceView(9, m_buffer[Pictures]->GetGPUVirtualAddress()); return t;
    }
    void become(ID3D12Resource *r, D3D12_RESOURCE_STATES &is, D3D12_RESOURCE_STATES to, std::vector<D3D12_RESOURCE_BARRIER> &b)
    { if (is != to && is != D3D12_RESOURCE_STATE_COMMON) { D3D12_RESOURCE_BARRIER k{}; k.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION; k.Transition = {r, D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES, is, to}; b.push_back(k); } is = to; }
    void barriers(const std::vector<D3D12_RESOURCE_BARRIER> &b) { if (!b.empty()) m_list->ResourceBarrier((UINT)b.size(), b.data()); }
    void copyRegions(ID3D12Resource *to, ID3D12Resource *from, const std::vector<Region> &r) { for (const Region &k : r) m_list->CopyBufferRegion(to, k.to, from, k.from, k.size); }

public:
    void open(int instances, const uint32_t *luts, uint32_t lutWords)
    {
        m_d3d = LoadLibraryA("d3d12.dll"); m_dxgi = LoadLibraryA("dxgi.dll"); if (!m_d3d || !m_dxgi) throw std::runtime_error("there is no Direct3D 12 here");
        const auto create = (PFN_D3D12_CREATE_DEVICE)GetProcAddress(m_d3d, "D3D12CreateDevice"); const auto serialize = (PFN_D3D12_SERIALIZE_ROOT_SIGNATURE)GetProcAddress(m_d3d, "D3D12SerializeRootSignature");
        const auto factoryOf = (HRESULT(WINAPI *)(UINT, REFIID, void **))GetProcAddress(m_dxgi, "CreateDXGIFactory2"); if (!create || !serialize || !factoryOf) throw std::runtime_error("this Windows is too old for Direct3D 12");
        const bool debug = std::getenv("PS2X_D3DDEBUG") != nullptr;
        if (debug) { const auto get = (PFN_D3D12_GET_DEBUG_INTERFACE)GetProcAddress(m_d3d, "D3D12GetDebugInterface"); ComPtr<ID3D12Debug> d; if (get && SUCCEEDED(get(IID_PPV_ARGS(&d)))) d->EnableDebugLayer(); else std::fprintf(stderr, "[d3d12] the debug layer is not installed\n"); }
        ComPtr<IDXGIFactory6> factory; need(factoryOf(0, IID_PPV_ARGS(&factory)), "CreateDXGIFactory2"); m_factory = factory; ComPtr<IDXGIAdapter1> card;
        for (UINT i = 0; factory->EnumAdapterByGpuPreference(i, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, IID_PPV_ARGS(card.ReleaseAndGetAddressOf())) != DXGI_ERROR_NOT_FOUND; ++i)
        {
            DXGI_ADAPTER_DESC1 d; card->GetDesc1(&d); if (d.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) continue; ComPtr<ID3D12Device> v; if (FAILED(create(card.Get(), D3D_FEATURE_LEVEL_11_0, IID_PPV_ARGS(&v)))) continue;
            D3D12_FEATURE_DATA_D3D12_OPTIONS o{}; D3D12_FEATURE_DATA_D3D12_OPTIONS1 o1{}; D3D12_FEATURE_DATA_SHADER_MODEL m{D3D_SHADER_MODEL_6_2};
            if (FAILED(v->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS, &o, sizeof o)) || FAILED(v->CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS1, &o1, sizeof o1)) || FAILED(v->CheckFeatureSupport(D3D12_FEATURE_SHADER_MODEL, &m, sizeof m))) continue;
            if (!o.DoublePrecisionFloatShaderOps || !o1.Int64ShaderOps || m.HighestShaderModel < D3D_SHADER_MODEL_6_2) continue;
            m_device = v; char t[256] = {}; WideCharToMultiByte(CP_UTF8, 0, d.Description, -1, t, sizeof t - 1, nullptr, nullptr); name = std::string("Direct3D 12, ") + t; break;
        }
        if (!m_device) throw std::runtime_error("no graphics card with what is needed (64-bit numbers in shaders)");
        if (debug) m_device.As(&m_says);
        D3D12_COMMAND_QUEUE_DESC q{}; q.Type = D3D12_COMMAND_LIST_TYPE_DIRECT; need(m_device->CreateCommandQueue(&q, IID_PPV_ARGS(&m_queue)), "CreateCommandQueue"); need(m_device->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&m_fence)), "CreateFence"); m_event = CreateEventW(nullptr, FALSE, FALSE, nullptr);

        const UINT64 each = (UINT64)instances << 22, sizes[Buffers] = {each, each, (UINT64)instances << 23, each, (UINT64)instances << 21, 0, (UINT64)lutWords * 4u, kWindow * 4u, 256u};
        for (int k = 0; k < Buffers; ++k) if (sizes[k]) m_buffer[k] = make(sizes[k], D3D12_HEAP_TYPE_DEFAULT, D3D12_RESOURCE_STATE_COMMON, true);
        m_back = make(kRead, D3D12_HEAP_TYPE_READBACK, D3D12_RESOURCE_STATE_COPY_DEST, false); need(m_back->Map(0, nullptr, (void **)&m_backAt), "Map");
        D3D12_ROOT_PARAMETER p[10] = {}; p[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS; p[0].Constants.Num32BitValues = 32;
        for (UINT k = 0; k < 7; ++k) { p[1 + k].ParameterType = k < 5 ? D3D12_ROOT_PARAMETER_TYPE_UAV : D3D12_ROOT_PARAMETER_TYPE_SRV; p[1 + k].Descriptor.ShaderRegister = k < 5 ? k : k - 5; }
        p[8].ParameterType = D3D12_ROOT_PARAMETER_TYPE_UAV; p[8].Descriptor.ShaderRegister = 5; p[9].ParameterType = D3D12_ROOT_PARAMETER_TYPE_SRV; p[9].Descriptor.ShaderRegister = 2;
        D3D12_ROOT_SIGNATURE_DESC r{10, p, 0, nullptr, D3D12_ROOT_SIGNATURE_FLAG_NONE}; ComPtr<ID3DBlob> blob, error; need(serialize(&r, D3D_ROOT_SIGNATURE_VERSION_1, &blob, &error), "D3D12SerializeRootSignature"); need(m_device->CreateRootSignature(0, blob->GetBufferPointer(), blob->GetBufferSize(), IID_PPV_ARGS(&m_root)), "CreateRootSignature");
        const D3D12_SHADER_BYTECODE code[Kernels] = {{dx_DRAW, sizeof dx_DRAW}, {dx_TAKE, sizeof dx_TAKE}, {dx_PUT, sizeof dx_PUT}, {dx_KEEP, sizeof dx_KEEP}, {dx_SHOW, sizeof dx_SHOW}, {dx_LOOK, sizeof dx_LOOK}, {dx_LIGHT, sizeof dx_LIGHT}, {dx_LAMPS, sizeof dx_LAMPS}, {dx_SOFTEN, sizeof dx_SOFTEN}, {dx_CALM, sizeof dx_CALM}};
        for (int k = 0; k < Kernels; ++k) { D3D12_COMPUTE_PIPELINE_STATE_DESC d{}; d.pRootSignature = m_root.Get(); d.CS = code[k]; need(m_device->CreateComputePipelineState(&d, IID_PPV_ARGS(&m_kernel[k])), "CreateComputePipelineState"); }
        for (Turn &t : m_turn)
        {
            t.up = make(kRoom, D3D12_HEAP_TYPE_UPLOAD, D3D12_RESOURCE_STATE_GENERIC_READ, false); D3D12_RANGE none{0, 0}; need(t.up->Map(0, &none, (void **)&t.at), "Map"); t.near_ = make(kRoom, D3D12_HEAP_TYPE_DEFAULT, D3D12_RESOURCE_STATE_COMMON, false);
            need(m_device->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&t.memory)), "CreateCommandAllocator");
        }
        need(m_device->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, m_turn[0].memory.Get(), nullptr, IID_PPV_ARGS(&m_list)), "CreateCommandList"); need(m_list->Close(), "Close");
        uint32_t word; std::memcpy(reserve(lutWords * 4u, word), luts, lutWords * 4u); send(Lut, {{word * 4u, 0u, lutWords * 4u}}); listen();
    }
    ~D3d12Device() override
    {
        if (m_queue && m_fence && m_event) { const UINT64 v = ++m_sent; if (SUCCEEDED(m_queue->Signal(m_fence.Get(), v)) && m_fence->GetCompletedValue() < v && SUCCEEDED(m_fence->SetEventOnCompletion(v, m_event))) WaitForSingleObject(m_event, 5000); }
        listen(); if (m_event) CloseHandle(m_event);            // the libraries stay loaded: the objects are released after this
    }

    uint8_t *reserve(uint32_t bytes, uint32_t &word) override
    {
        if (bytes > kRoom) throw std::runtime_error("too much at once"); Turn *t = &turn(); if (t->used + bytes > kRoom) { submit(); t = &turn(); }
        word = t->used / 4u; uint8_t *p = t->at + t->used; t->used += (bytes + 255u) & ~255u; return p;
    }
    void send(Buffer to, const std::vector<Region> &r) override
    { Turn &t = turn(); std::vector<D3D12_RESOURCE_BARRIER> b; if (m_state[to] == D3D12_RESOURCE_STATE_COPY_DEST && to != Pictures) become(m_buffer[to].Get(), m_state[to], D3D12_RESOURCE_STATE_UNORDERED_ACCESS, b); become(m_buffer[to].Get(), m_state[to], D3D12_RESOURCE_STATE_COPY_DEST, b); barriers(b); copyRegions(m_buffer[to].Get(), t.up.Get(), r); }
    void copy(Buffer to, Buffer from, const std::vector<Region> &r) override
    { turn(); std::vector<D3D12_RESOURCE_BARRIER> b; become(m_buffer[to].Get(), m_state[to], D3D12_RESOURCE_STATE_COPY_DEST, b); become(m_buffer[from].Get(), m_state[from], D3D12_RESOURCE_STATE_COPY_SOURCE, b); barriers(b); copyRegions(m_buffer[to].Get(), m_buffer[from].Get(), r); }
    void fill(Buffer to, uint64_t at, uint64_t bytes, uint32_t value) override
    {
        const uint32_t piece = (uint32_t)std::min<uint64_t>(bytes, 1u << 20); uint32_t word; uint32_t *p = (uint32_t *)reserve(piece, word); std::fill(p, p + piece / 4u, value);
        std::vector<Region> r; for (uint64_t k = 0; k < bytes; k += piece) r.push_back({word * 4u, (uint32_t)(at + k), (uint32_t)std::min<uint64_t>(piece, bytes - k)}); send(to, r);
    }
    void run(Kernel k, const uint32_t (&push)[32], uint32_t x, uint32_t y, uint32_t z) override
    {
        Turn &t = turn(); std::vector<D3D12_RESOURCE_BARRIER> b;
        if (t.moved < t.used) { become(t.near_.Get(), m_nearState, D3D12_RESOURCE_STATE_COPY_DEST, b); barriers(b); b.clear(); m_list->CopyBufferRegion(t.near_.Get(), t.moved, t.up.Get(), t.moved, t.used - t.moved); t.moved = t.used; }
        become(t.near_.Get(), m_nearState, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, b); become(m_buffer[Lut].Get(), m_state[Lut], D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, b); become(m_buffer[Pictures].Get(), m_state[Pictures], D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, b);
        for (int i : {0, 1, 2, 3, 4, (int)InWindow}) become(m_buffer[i].Get(), m_state[i], D3D12_RESOURCE_STATE_UNORDERED_ACCESS, b);
        D3D12_RESOURCE_BARRIER all{}; all.Type = D3D12_RESOURCE_BARRIER_TYPE_UAV; b.push_back(all); barriers(b);
        m_list->SetPipelineState(m_kernel[k].Get()); m_list->SetComputeRoot32BitConstants(0, 32, push, 0); m_list->Dispatch(x, y, z);
    }
    const uint8_t *read(Buffer from, const std::vector<Region> &r) override
    { turn(); std::vector<D3D12_RESOURCE_BARRIER> b; become(m_buffer[from].Get(), m_state[from], D3D12_RESOURCE_STATE_COPY_SOURCE, b); barriers(b); copyRegions(m_back.Get(), m_buffer[from].Get(), r); submit(); wait(m_sent); return m_backAt; }
    void idle() { submit(); wait(m_sent); }
    void room(Buffer of, uint64_t bytes) override { idle(); m_buffer[of].Reset(); m_buffer[of] = make(bytes, D3D12_HEAP_TYPE_DEFAULT, D3D12_RESOURCE_STATE_COMMON, true); m_state[of] = D3D12_RESOURCE_STATE_COMMON; }
    bool openScreen(void *handle)                               // the pictures the window shows in turn, as large as it is now; false: it has no size
    {
        Screen &z = m_screen; RECT r{}; GetClientRect((HWND)handle, &r); const UINT w = (UINT)r.right, h = (UINT)r.bottom; if (!w || !h) return false; if (stride(w) * h > kWindow) throw std::runtime_error("the window is too large");
        const bool hdr = gsWindow.look && gsWindow.hdr; if (z.chain && z.handle == handle && z.w == w && z.h == h && z.hdr == hdr) return true;
        idle(); const DXGI_FORMAT format = hdr ? DXGI_FORMAT_R10G10B10A2_UNORM : DXGI_FORMAT_R8G8B8A8_UNORM;
        if (z.chain && z.handle == handle) need(z.chain->ResizeBuffers(kInTurn, w, h, format, z.tears ? DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING : 0), "ResizeBuffers");
        else
        {
            z.chain.Reset(); DXGI_SWAP_CHAIN_DESC1 d{}; d.Width = w; d.Height = h; d.Format = format; d.SampleDesc.Count = 1; d.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT; d.BufferCount = kInTurn; d.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD; d.Scaling = DXGI_SCALING_NONE;
            BOOL can = FALSE; z.tears = SUCCEEDED(m_factory->CheckFeatureSupport(DXGI_FEATURE_PRESENT_ALLOW_TEARING, &can, sizeof can)) && can; if (z.tears) d.Flags = DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING;
            ComPtr<IDXGISwapChain1> made; need(m_factory->CreateSwapChainForHwnd(m_queue.Get(), (HWND)handle, &d, nullptr, nullptr, &made), "CreateSwapChainForHwnd"); need(made.As(&z.chain), "IDXGISwapChain3"); m_factory->MakeWindowAssociation((HWND)handle, DXGI_MWA_NO_WINDOW_CHANGES | DXGI_MWA_NO_ALT_ENTER);
        }
        need(z.chain->SetColorSpace1(hdr ? DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020 : DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709), "SetColorSpace1"); z.handle = handle; z.w = w; z.h = h; z.hdr = hdr;
        std::fprintf(stderr, "[gssoft] the card shows its pictures itself: %u x %u, Direct3D 12%s\n", w, h, hdr ? ", HDR" : ""); return true;
    }
    bool window(int w, int h, int n) override
    {
        Screen &z = m_screen; void *const handle = gsWindow.handle; if (!z.can || !handle) return false;
        try
        {
            if (!openScreen(handle)) return false; look(w, h, n, z.w, z.h, z.hdr, false); ComPtr<ID3D12Resource> to; need(z.chain->GetBuffer(z.chain->GetCurrentBackBufferIndex(), IID_PPV_ARGS(&to)), "GetBuffer");
            std::vector<D3D12_RESOURCE_BARRIER> b; become(m_buffer[InWindow].Get(), m_state[InWindow], D3D12_RESOURCE_STATE_COPY_SOURCE, b); D3D12_RESOURCE_BARRIER k{}; k.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION; k.Transition = {to.Get(), 0, D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_COPY_DEST}; b.push_back(k); barriers(b);
            D3D12_TEXTURE_COPY_LOCATION d{}, f{}; d.pResource = to.Get(); d.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX; f.pResource = m_buffer[InWindow].Get(); f.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT; f.PlacedFootprint.Footprint = {z.hdr ? DXGI_FORMAT_R10G10B10A2_UNORM : DXGI_FORMAT_R8G8B8A8_UNORM, z.w, z.h, 1, stride(z.w) * 4u};
            m_list->CopyTextureRegion(&d, 0, 0, 0, &f, nullptr); std::swap(k.Transition.StateBefore, k.Transition.StateAfter); m_list->ResourceBarrier(1, &k); submit();
            const HRESULT r = z.chain->Present(0, DXGI_PRESENT_DO_NOT_WAIT | (z.tears && !gsWindow.whole ? DXGI_PRESENT_ALLOW_TEARING : 0)); if (r != DXGI_ERROR_WAS_STILL_DRAWING) need(r, "Present");       // the game has its own clock: a picture the window has no time for is passed over
            if (gsWindow.grab) grabbed(z.w, z.h, z.hdr, false); return true;
        }
        catch (const std::exception &e)                         // the window can go on without this
        { if (std::strstr(e.what(), "PS2X_GPUFAIL") || FAILED(m_device->GetDeviceRemovedReason())) throw; z.can = false; std::fprintf(stderr, "[gssoft] the card cannot show its pictures itself: %s\n", e.what()); return false; }
    }
    void submit() override
    {
        Turn &t = m_turn[m_now]; if (!t.open) return;
        static const int fail = [] { const char *e = std::getenv("PS2X_GPUFAIL"); return e ? std::atoi(e) : 0; }(); static int sent = 0; if (fail && ++sent == fail) throw std::runtime_error("PS2X_GPUFAIL (a test)");
        need(m_list->Close(), "Close"); ID3D12CommandList *l = m_list.Get(); m_queue->ExecuteCommandLists(1, &l); need(m_queue->Signal(m_fence.Get(), ++m_sent), "Signal"); t.fence = m_sent; t.open = false; m_now = (m_now + 1) % kTurns; listen();
    }
};
}

GsDevice *gsD3d12Device(int instances, const uint32_t *luts, uint32_t lutWords, std::string &why)
{ auto d = std::make_unique<D3d12Device>(); try { d->open(instances, luts, lutWords); return d.release(); } catch (const std::exception &e) { why = e.what(); return nullptr; } }
