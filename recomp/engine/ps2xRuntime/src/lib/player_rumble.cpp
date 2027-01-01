// Vibration. The game sends two values to the console's controller driver (dbcman.cpp): a small motor, on or off, and a big one, 0 to 255.
// Here they go to the player's controller: through XInput where there is one (Xbox, or anything that passes for it, DS4Windows too), else straight to a
// DualSense or DualShock 4 on the cable. Nothing shakes while the game is in the background, stands still or has our menu open.
// Setting "rumble": 0 off, 1 weak, 2 as the game means it, 3 strong. PS2X_RUMBLELOG=1 is for tests: it writes down what would be sent
// and leaves the real controller alone.
#include "runtime/player_rumble.h"
#include "runtime/player_menu.h"
#include "raylib.h"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <thread>


namespace
{
using Clock = std::chrono::steady_clock;
std::atomic<uint32_t> s_wish{0u};                               // small << 8 | big, as the game sent it
std::atomic<int64_t> s_alive{0};                                // when the game last read the controller
int64_t now() { return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now().time_since_epoch()).count(); }
}

#ifdef _WIN32
// Of Windows only what is needed: its header and raylib's have the same names for different things.
extern "C"
{
__declspec(dllimport) void *__stdcall LoadLibraryA(const char *name);
__declspec(dllimport) void *__stdcall GetProcAddress(void *module, const char *name);
__declspec(dllimport) void *__stdcall CreateFileW(const wchar_t *path, unsigned long access, unsigned long share, void *security, unsigned long how, unsigned long flags, void *like);
__declspec(dllimport) int __stdcall WriteFile(void *file, const void *data, unsigned long size, unsigned long *written, void *overlapped);
__declspec(dllimport) int __stdcall CloseHandle(void *file);
__declspec(dllimport) void *__stdcall GetForegroundWindow(void);
}

namespace
{
struct Guid { unsigned long a; unsigned short b, c; unsigned char d[8]; };
struct InterfaceData { unsigned long size; Guid guid; unsigned long flags; uintptr_t reserved; };
struct Attributes { unsigned long size; unsigned short vendor, product, version; };
struct Motors { unsigned short big, small; };
void *const kNone = reinterpret_cast<void *>(~uintptr_t{0});

template <class F> F *in(void *module, const char *name) { return module ? reinterpret_cast<F *>(GetProcAddress(module, name)) : nullptr; }

bool toXInput(uint8_t small, uint8_t big)                       // false: none is connected
{
    static void *const s_dll = LoadLibraryA("xinput1_4.dll");
    static auto *const s_set = in<unsigned long __stdcall(unsigned long, Motors *)>(s_dll, "XInputSetState");
    bool any = false; Motors m{static_cast<unsigned short>(big * 257), static_cast<unsigned short>(small * 257)};
    for (unsigned long i = 0; s_set && i < 4; ++i) any |= s_set(i, &m) == 0;
    return any;
}

void *s_pad = kNone; bool s_dualSense = false;
void openPad()                                                  // the first controller of Sony's on the cable
{
    static void *const s_setup = LoadLibraryA("setupapi.dll"), *const s_hid = LoadLibraryA("hid.dll");
    static auto *const s_guid = in<void __stdcall(Guid *)>(s_hid, "HidD_GetHidGuid");
    static auto *const s_attributes = in<unsigned char __stdcall(void *, Attributes *)>(s_hid, "HidD_GetAttributes");
    static auto *const s_list = in<void *__stdcall(const Guid *, const wchar_t *, void *, unsigned long)>(s_setup, "SetupDiGetClassDevsW");
    static auto *const s_next = in<int __stdcall(void *, void *, const Guid *, unsigned long, InterfaceData *)>(s_setup, "SetupDiEnumDeviceInterfaces");
    static auto *const s_path = in<int __stdcall(void *, InterfaceData *, void *, unsigned long, unsigned long *, void *)>(s_setup, "SetupDiGetDeviceInterfaceDetailW");
    static auto *const s_end = in<int __stdcall(void *)>(s_setup, "SetupDiDestroyDeviceInfoList");
    if (!s_guid || !s_attributes || !s_list || !s_next || !s_path || !s_end) return;
    Guid hid; s_guid(&hid); void *const all = s_list(&hid, nullptr, nullptr, 0x12u); if (all == kNone) return;      // present, with an interface
    for (unsigned long i = 0; s_pad == kNone; ++i)
    {
        InterfaceData d{sizeof(InterfaceData)}; if (!s_next(all, nullptr, &hid, i, &d)) break;
        alignas(8) unsigned char room[2048]; *reinterpret_cast<unsigned long *>(room) = 8u;                          // the size of the struct's fixed part in 64 bits
        if (!s_path(all, &d, room, sizeof room, nullptr, nullptr)) continue;
        void *const f = CreateFileW(reinterpret_cast<const wchar_t *>(room + 4), 0xC0000000u, 3u, nullptr, 3u, 0u, nullptr); if (f == kNone) continue;
        Attributes a{sizeof(Attributes)}; const bool known = s_attributes(f, &a) && a.vendor == 0x054C;
        s_dualSense = known && (a.product == 0x0CE6 || a.product == 0x0DF2);
        if (s_dualSense || (known && (a.product == 0x05C4 || a.product == 0x09CC))) s_pad = f; else CloseHandle(f);
    }
    s_end(all);
}
bool toSony(uint8_t small, uint8_t big)
{
    for (int again = 0; again < 2; ++again)
    {
        if (s_pad == kNone) openPad(); if (s_pad == kNone) return false;
        unsigned char r[48] = {}; unsigned long size = 48, written = 0;
        if (s_dualSense) { r[0] = 0x02; r[1] = 0x03; r[3] = small; r[4] = big; }                                     // 03: the old kind of vibration, not the sound kind
        else { size = 32; r[0] = 0x05; r[1] = 0x01; r[4] = small; r[5] = big; }
        if (WriteFile(s_pad, r, size, &written, nullptr)) return true;
        CloseHandle(s_pad); s_pad = kNone;                      // unplugged: look once more
    }
    return false;
}
bool inFront() { return GetForegroundWindow() == GetWindowHandle(); }       // raylib says yes for a window that has never been in front
const char *send(uint8_t small, uint8_t big) { return toXInput(small, big) ? "XInput" : toSony(small, big) ? (s_dualSense ? "DualSense" : "DualShock 4") : "no controller"; }
}

// Which controller of Sony's is there: 0 none, 1 DualShock 4, 2 DualSense. Only asked for its name, nothing is sent. Looked up again every five seconds.
int rumbleSonyPad()
{
    static std::atomic<int> s_is{0}; static std::atomic<int64_t> s_when{-100000}; if (now() - s_when < 5000) return s_is; s_when = now();
    std::thread([]
    {
        void *const setup = LoadLibraryA("setupapi.dll"), *const hidDll = LoadLibraryA("hid.dll"); auto *const guid = in<void __stdcall(Guid *)>(hidDll, "HidD_GetHidGuid"); auto *const list = in<void *__stdcall(const Guid *, const wchar_t *, void *, unsigned long)>(setup, "SetupDiGetClassDevsW");
        auto *const next = in<int __stdcall(void *, void *, const Guid *, unsigned long, InterfaceData *)>(setup, "SetupDiEnumDeviceInterfaces"); auto *const path = in<int __stdcall(void *, InterfaceData *, void *, unsigned long, unsigned long *, void *)>(setup, "SetupDiGetDeviceInterfaceDetailW"); auto *const end = in<int __stdcall(void *)>(setup, "SetupDiDestroyDeviceInfoList");
        if (!guid || !list || !next || !path || !end) return; Guid hid; guid(&hid); void *const all = list(&hid, nullptr, nullptr, 0x12u); if (all == kNone) return; int is = 0;
        for (unsigned long i = 0;; ++i)
        {
            InterfaceData d{sizeof(InterfaceData)}; if (!next(all, nullptr, &hid, i, &d)) break; alignas(8) unsigned char room[2048] = {}; *reinterpret_cast<unsigned long *>(room) = 8u; if (!path(all, &d, room, sizeof room - 2u, nullptr, nullptr)) continue;
            std::string p; for (const wchar_t *c = reinterpret_cast<const wchar_t *>(room + 4); *c; ++c) p += *c >= 'A' && *c <= 'Z' ? static_cast<char>(*c + 32) : static_cast<char>(*c);      // by radio: vid&0002054c_pid&0ce6
            if (p.find("054c") == std::string::npos) continue; if (p.find("pid_0ce6") != std::string::npos || p.find("pid&0ce6") != std::string::npos || p.find("pid_0df2") != std::string::npos || p.find("pid&0df2") != std::string::npos) is = 2;
            else if (p.find("pid_05c4") != std::string::npos || p.find("pid&05c4") != std::string::npos || p.find("pid_09cc") != std::string::npos || p.find("pid&09cc") != std::string::npos) is = std::max(is, 1);
        }
        end(all); s_is = is;
    }).detach();
    return s_is;
}
#else
int rumbleSonyPad() { return 0; }
namespace { bool inFront() { return IsWindowFocused(); } const char *send(uint8_t, uint8_t) { return "not on this system"; } }
#endif

namespace
{
void work()
{
    static const bool s_log = std::getenv("PS2X_RUMBLELOG") != nullptr;
    uint32_t sent = 0u, heard = 0u;
    for (;; std::this_thread::sleep_for(std::chrono::milliseconds(8)))
    {
        const uint32_t wish = s_wish; if (s_log && wish != heard) std::fprintf(stderr, "[rumble] game: small %u big %u\n", wish >> 8, wish & 255u); heard = wish;
        static constexpr float kStrength[] = {0.0f, 0.5f, 1.0f, 1.6f}; const float k = kStrength[std::clamp(playerSetting("rumble", 2), 0, 3)];
        const bool on = (s_log || inFront()) && now() - s_alive < 300;
        const auto part = [&](float v) { return static_cast<uint32_t>(std::min(255.0f, v * k)); };
        const uint32_t want = on ? part((wish >> 8) ? 160.0f : 0.0f) << 8 | part(static_cast<float>(wish & 255u)) : 0u;
        if (want == sent) continue;
        sent = want; if (s_log) std::fprintf(stderr, "[rumble] would send: small %u big %u\n", want >> 8, want & 255u); else send(static_cast<uint8_t>(want >> 8), static_cast<uint8_t>(want));
    }
}
}

void rumbleGame(uint8_t small, uint8_t big)
{
    s_wish = (small ? 1u : 0u) << 8 | big;
}
bool rumbleWished() { return playerSetting("rumble", 2) != 0; }
void rumbleAlive()
{
    s_alive = now(); static const bool s_started = [] { std::thread(work).detach(); return true; }(); (void)s_started;
}
void rumbleEnd()                                                // the program ends: nothing may go on shaking
{
    s_alive = 0; std::this_thread::sleep_for(std::chrono::milliseconds(30));
}
