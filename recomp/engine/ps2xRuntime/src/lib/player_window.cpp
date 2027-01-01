// Windowed, borderless, full screen. Settings: "window" = 0, 1, 2 (before: "fullscreen" = 1, borderless), "screen" = width * 10000 + height of the window,
// "screenfull" = the same for full screen (0: as the monitor is). Two of them, or a size chosen for one would be forced on the other.
// Borderless covers the screen as it is. Full screen has the monitor itself switched to the chosen size; the system sets it back when the game ends or loses the focus.
#include "runtime/player_window.h"
#include "runtime/player_menu.h"
#include "raylib.h"
#include <algorithm>
#include <cstdio>
#include <cstdlib>

extern "C"                                                      // GLFW is inside of raylib, its header is not to be had here
{
struct GLFWwindow; struct GLFWmonitor; struct GLFWvidmode { int width, height, redBits, greenBits, blueBits, refreshRate; };
GLFWwindow *glfwGetCurrentContext(void); GLFWmonitor *glfwGetWindowMonitor(GLFWwindow *window); const GLFWvidmode *glfwGetVideoMode(GLFWmonitor *monitor);
void glfwSetWindowMonitor(GLFWwindow *window, GLFWmonitor *monitor, int x, int y, int width, int height, int hz);
GLFWmonitor **glfwGetMonitors(int *count); const GLFWvidmode *glfwGetVideoModes(GLFWmonitor *monitor, int *count);
}

namespace
{
int s_kind = -1; Size s_size{0, 0};                             // wishes; -1 and 0: none

const char *sizeKey(int kind) { return kind == kFullScreen ? "screenfull" : "screen"; }
Size kept(int kind) { const int v = playerSetting(sizeKey(kind), 0); return {v / 10000, v % 10000}; }
GLFWmonitor *monitor() { int n = 0; GLFWmonitor **m = glfwGetMonitors(&n); const int k = GetCurrentMonitor(); return k < n ? m[k] : nullptr; }
int s_hz = 60;                                                  // what the screen runs at by itself; kept in full screen: another rate can cost HDR
Size screenOwn()                                                // not asked for while it is switched to another size
{
    static Size s_own{0, 0}; if (windowKind() != kFullScreen || s_own.first == 0) if (GLFWmonitor *m = monitor()) if (const GLFWvidmode *v = glfwGetVideoMode(m)) { s_own = {v->width, v->height}; s_hz = v->refreshRate; } return s_own;
}
void place(Size size)                                           // a window of this size in the middle of its screen, the title bar always to be seen
{
    SetWindowSize(size.first, size.second); if (std::getenv("PS2X_ASIDE") || std::getenv("PS2X_HIDDEN")) return; const int m = GetCurrentMonitor(); const Vector2 at = GetMonitorPosition(m); const Size own = screenOwn();
    SetWindowPosition((int)at.x + std::max(0, (own.first - size.first) / 2), (int)at.y + std::max(32, (own.second - size.second) / 2));
}
void leave(Size size)                                           // full screen
{
    const Vector2 at = GetMonitorPosition(GetCurrentMonitor()); if (size.first == 0) size = {1600, 900}; glfwSetWindowMonitor(glfwGetCurrentContext(), nullptr, (int)at.x + 64, (int)at.y + 64, size.first, size.second, 0);
}
// The change itself. Everything here runs on the window's thread; others leave a wish (windowWish), and windowFollow does it.
void become(WindowKind to, Size size)
{
    const WindowKind from = windowKind(); static Size s_window{0, 0}; if (from == kWindowed) s_window = windowSize();
    if (to == kFullScreen)
    {
        const Size own = screenOwn(); if (size.first == 0) size = own; if (from == kBorderless) ToggleBorderlessWindowed();
        if (GLFWmonitor *m = monitor()) glfwSetWindowMonitor(glfwGetCurrentContext(), m, 0, 0, size.first, size.second, s_hz);     // not raylib's: that one takes the highest rate there is
    }
    else if (to == kBorderless) { if (from == kFullScreen) leave(s_window); if (from != kBorderless) ToggleBorderlessWindowed(); }
    else
    {
        if (from == kFullScreen) leave(s_window); if (from == kBorderless) ToggleBorderlessWindowed();
        if (size.first == 0) size = s_window; if (size.first != 0) place(size);
    }
    static const char *const kNames[] = {"window", "borderless", "full screen"}; std::fprintf(stderr, "[window] %s, %d x %d\n", kNames[windowKind()], GetScreenWidth(), GetScreenHeight());
}
}

WindowKind windowKind() { return glfwGetWindowMonitor(glfwGetCurrentContext()) != nullptr ? kFullScreen : IsWindowState(FLAG_BORDERLESS_WINDOWED_MODE) ? kBorderless : kWindowed; }
Size windowSize() { return {GetScreenWidth(), GetScreenHeight()}; }
void windowWish(WindowKind kind) { playerChangeSetting("window", kind); s_kind = kind; }
void windowWish(Size size) { if (s_kind < 0) s_kind = windowKind(); playerChangeSetting(sizeKey(s_kind), size.first * 10000 + size.second); s_size = size; }
// F11: between the window and the kind of large picture used last.
void windowFlip() { static WindowKind s_large = kBorderless; const WindowKind now = windowKind(); if (now != kWindowed) s_large = now; windowWish(now == kWindowed ? s_large : kWindowed); }

// At the start: as the settings say.
void windowBegin()
{
    const int kind = std::getenv("PS2X_FULLSCREEN") ? (int)kBorderless : std::clamp(playerSetting("window", playerSetting("fullscreen", 0) != 0 ? 1 : 0), 0, 2);
    if (kind != kWindowed || kept(kind).first != 0) become((WindowKind)kind, kept(kind));
}
// Once a picture: carries out a wish. Not in the middle of drawing the menu, where it was made.
void windowFollow()
{
    static int s_state = -1; if (const int now = (IsWindowFocused() ? 1 : 0) + (IsWindowMinimized() ? 2 : 0); now != s_state) { std::fprintf(stderr, "[window] %.1f s: %s%s\n", GetTime(), now & 1 ? "in front" : "not in front", now & 2 ? ", minimised" : ""); s_state = now; }
    if (s_kind < 0) return; const WindowKind to = (WindowKind)s_kind; const Size size = s_size.first ? s_size : kept(to); s_kind = -1; s_size = {0, 0};
    if (IsWindowMaximized()) RestoreWindow(); become(to, size);
}

// The sizes offered in the menu: what the monitor can switch to, or usual sizes that fit into the screen. Asked again every five seconds.
std::vector<Size> windowSizes()
{
    static std::vector<Size> all; static int of = -1; static double at = -10.0; const int now = GetCurrentMonitor() * 4 + windowKind(); if (now == of && GetTime() - at < 5.0) return all;
    of = now; at = GetTime(); all.clear(); const Size own = screenOwn(); if (windowKind() == kBorderless) { all.push_back(own); return all; }
    if (windowKind() == kFullScreen)
    {
        int modes = 0; GLFWmonitor *m = monitor(); const GLFWvidmode *v = m ? glfwGetVideoModes(m, &modes) : nullptr;
        for (int i = 0; i < modes; ++i) if (v[i].width >= 800 && v[i].height >= 600) all.push_back({v[i].width, v[i].height});
    }
    else for (const Size s : {Size{960, 540}, {1024, 768}, {1280, 720}, {1280, 960}, {1600, 900}, {1600, 1200}, {1920, 1080}, {1920, 1200}, {1920, 1440}, {2560, 1080}, {2560, 1440}, {3440, 1440}, {3200, 1800}, {3840, 2160}}) if (s.first <= own.first && s.second <= own.second) all.push_back(s);
    std::sort(all.begin(), all.end()); all.erase(std::unique(all.begin(), all.end()), all.end()); return all;
}
