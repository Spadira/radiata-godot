// The picture of the game in the window, put there by the graphics card itself (gsWindow, gs_vulkan.cpp). A window without a frame lies over the inside of the
// real one, which still belongs to raylib: keys, the menu, notes and films. While one of those is to be seen this one is hidden and the picture takes the old
// way, card - memory - OpenGL. That way costs 17 ms a picture at 2304 x 1664. PS2X_GLWINDOW=1: always the old way.
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include "../../../gssoft/gs_gpu.h"
#include <windows.h>
#include <dxgi1_6.h>
#include <wrl/client.h>

// What the screen can do that the window is on: HDR, how bright white is there and how bright it can get. PS2X_HDR=0: as if it had none; PS2X_HDR=white,peak: as if it were such a one.
static void lookAtScreen(HWND w)
{
    using Microsoft::WRL::ComPtr; static ComPtr<IDXGIFactory6> f; static HMONITOR was = nullptr; const HMONITOR now = MonitorFromWindow(w, MONITOR_DEFAULTTONEAREST); if (f && f->IsCurrent() && now == was) return; was = now;
    static const char *const wish = std::getenv("PS2X_HDR"); if (wish) { float a = 0, b = 0; if (std::sscanf(wish, "%f,%f", &a, &b) == 2 && a > 0) { gsWindow.white = a; gsWindow.peak = b; gsWindow.hdr = true; } }
    static const auto create = (HRESULT(WINAPI *)(UINT, REFIID, void **))GetProcAddress(LoadLibraryA("dxgi.dll"), "CreateDXGIFactory2"); f.Reset(); if (!create || FAILED(create(0, IID_PPV_ARGS(&f)))) return; if (wish) return;
    bool hdr = false; float white = 200, peak = 200; ComPtr<IDXGIAdapter1> card; wchar_t name[32] = {};
    for (UINT i = 0; f->EnumAdapters1(i, card.ReleaseAndGetAddressOf()) == S_OK; ++i)
    {
        ComPtr<IDXGIOutput> o; for (UINT k = 0; card->EnumOutputs(k, o.ReleaseAndGetAddressOf()) == S_OK; ++k)
        { ComPtr<IDXGIOutput6> six; DXGI_OUTPUT_DESC1 d; if (FAILED(o.As(&six)) || FAILED(six->GetDesc1(&d)) || d.Monitor != now) continue; hdr = d.ColorSpace == DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020; peak = d.MaxLuminance; std::memcpy(name, d.DeviceName, sizeof name); }
    }
    UINT32 paths = 0, modes = 0; std::vector<DISPLAYCONFIG_PATH_INFO> p; std::vector<DISPLAYCONFIG_MODE_INFO> m;
    if (hdr && GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &paths, &modes) == ERROR_SUCCESS) { p.resize(paths); m.resize(modes); if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &paths, p.data(), &modes, m.data(), nullptr) != ERROR_SUCCESS) paths = 0; } else paths = 0;
    for (UINT32 i = 0; i < paths; ++i)                          // the brightness Windows gives everything that is not HDR: ours stays the same
    {
        DISPLAYCONFIG_SOURCE_DEVICE_NAME n{}; n.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME, sizeof n, p[i].sourceInfo.adapterId, p[i].sourceInfo.id}; if (DisplayConfigGetDeviceInfo(&n.header) != ERROR_SUCCESS || std::wcscmp(n.viewGdiDeviceName, name)) continue;
        DISPLAYCONFIG_SDR_WHITE_LEVEL v{}; v.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SDR_WHITE_LEVEL, sizeof v, p[i].targetInfo.adapterId, p[i].targetInfo.id}; if (DisplayConfigGetDeviceInfo(&v.header) == ERROR_SUCCESS && v.SDRWhiteLevel) white = v.SDRWhiteLevel * 80.0f / 1000.0f;
    }
    gsWindow.white = white; gsWindow.peak = peak; gsWindow.hdr = hdr; std::fprintf(stderr, "[window] the screen: %s, white %.0f nits, at most %.0f\n", hdr ? "HDR" : "no HDR", white, peak);
}

// The window's thread, once a picture. want: nothing else is to be drawn. true: the card's window is to be seen, nothing has to be drawn here.
bool gsWindowFollow(void *parent, int width, int height, int shape, bool want)
{
    static HWND w = nullptr; static bool tried = false, seen = false; static int isW = 0, isH = 0;
    static const bool never = std::getenv("PS2X_GLWINDOW") != nullptr; if (never || parent == nullptr) return false;
    if (!tried)
    {
        tried = true; WNDCLASSA c{}; c.lpfnWndProc = DefWindowProcA; c.hInstance = GetModuleHandleA(nullptr); c.lpszClassName = "RadiataPicture"; c.hCursor = LoadCursorA(nullptr, (LPCSTR)IDC_ARROW); RegisterClassA(&c);
        w = CreateWindowExA(WS_EX_NOPARENTNOTIFY, c.lpszClassName, "", WS_CHILD | WS_DISABLED, 0, 0, std::max(width, 1), std::max(height, 1), (HWND)parent, nullptr, c.hInstance, nullptr);      // disabled: mouse and keys go to the real one
        gsWindow.handle = w;
    }
    if (w == nullptr) return false;
    if (width != isW || height != isH) { SetWindowPos(w, nullptr, 0, 0, std::max(width, 1), std::max(height, 1), SWP_NOZORDER | SWP_NOACTIVATE); isW = width; isH = height; }
    static int every = 0; if (every++ % 60 == 0) lookAtScreen(w);
    gsWindow.shape = shape; gsWindow.on = want; const bool show = want && gsWindow.direct;
    if (!want) gsWindow.direct = false;
    if (show != seen) { ShowWindow(w, show ? SW_SHOWNOACTIVATE : SW_HIDE); seen = show; }
    return show;
}

bool gsWindowGrab(std::vector<uint32_t> &px, int &w, int &h, bool ask)       // tests: ask, and later fetch what stands in it
{
    if (ask) { gsWindow.grab = true; return false; }
    std::lock_guard<std::mutex> l(gsWindow.lock); if (gsWindow.grab || gsWindow.px.empty()) return false;
    px.swap(gsWindow.px); w = gsWindow.w; h = gsWindow.h; gsWindow.px.clear(); return true;
}
