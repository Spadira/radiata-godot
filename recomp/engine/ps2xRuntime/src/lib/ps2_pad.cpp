#include "runtime/ps2_pad.h"
#include "ps2_host_backend.h"
#include "runtime/player_settings.h"
#include "runtime/player_buttons.h"
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace
{
    constexpr uint8_t kPadAnalogMarker = 0x73;
    constexpr uint8_t kPadStickCenter = 0x80;

    constexpr uint16_t PAD_START = 0x0008u;
    constexpr uint16_t PAD_R3 = 0x0004u;
    constexpr uint16_t PAD_L3 = 0x0002u;
}

#include <atomic>
extern std::atomic<uint32_t> g_padHeld; extern std::atomic<bool> g_quickTap;     // player_menu.cpp
extern std::atomic<uint64_t> g_eeVBlanks;
void playerPadPoll() { PSPadBackend b; uint8_t d[32]; b.readState(0, 0, d, sizeof d); }     // while the game stands still nobody else reads it

bool PSPadBackend::readState(int /*port*/, int /*slot*/, uint8_t *data, size_t size)
{
    if (!data || size < 32)
        return false;

    std::memset(data, 0, 32);
    data[0] = 0x01;
    data[1] = kPadAnalogMarker;
    data[2] = 0xFF;
    data[3] = 0xFF;
    data[4] = data[5] = data[6] = data[7] = kPadStickCenter;

    uint16_t btns = 0xFFFFu;
    // Keyboard and controllers together, as the player has bound them (player_buttons.cpp). Windows may list other devices before the player's controller,
    // or it is switched on later: every device is read. Buttons add up, for a stick the one pushed further counts.
    auto stick = [&data](int at, float value)
    {
        const uint8_t v = static_cast<uint8_t>(128 + std::clamp(value, -1.0f, 1.0f) * 127);
        if (std::abs(v - 128) > std::abs(data[at] - 128)) data[at] = v;
    };
    static bool known[4] = {};
    for (int k = 0; k < 4; ++k)
        if (const bool here = IsGamepadAvailable(k); here != known[k])
        {
            known[k] = here; const char *name = here ? GetGamepadName(k) : nullptr;
            std::fprintf(stderr, "[pad] device %d %s: %s\n", k, here ? "connected" : "gone", name ? name : "-");
        }
    btns = static_cast<uint16_t>(~buttonsHeld()); if (const uint32_t k = playerSettingsKeys()) btns = static_cast<uint16_t>(~k);
    float axis[4]; sticksHeld(axis); for (int i = 0; i < 4; ++i) stick(4 + i, axis[i]);

    // PS2X_PAD_TEST=<file>: for tests, "BUTTONS RX RY LX LY" (buttons in hex as the pad sends them, sticks -1 to 1), read again whenever the pad is.
    static const char *const s_test = std::getenv("PS2X_PAD_TEST");
    static const uint64_t s_testFrom = [] { const char *e = std::getenv("PS2X_PAD_TESTFROM"); return e ? std::strtoull(e, nullptr, 10) : 0ull; }();      // not before this tick
    if (s_test && ::g_eeVBlanks >= s_testFrom)
        if (std::FILE *f = std::fopen(s_test, "r"))
        {
            unsigned held = 0; float s[4] = {}; if (std::fscanf(f, "%x %f %f %f %f", &held, &s[0], &s[1], &s[2], &s[3]) >= 1) { btns &= static_cast<uint16_t>(~held); for (int i = 0; i < 4; ++i) stick(4 + i, s[i]); }
            std::fclose(f);
        }

    // The sticks pressed in belong to the player. While a new key is chosen the game sees nothing, and afterwards not before all is let go.
    static std::atomic<bool> s_wait{false}; const uint32_t held = static_cast<uint16_t>(~btns); g_padHeld = held;
    if (playerSettingsCatch()) s_wait = true; else if (held == 0u) s_wait = false;
    if (s_wait) { btns = 0xFFFFu; data[4] = data[5] = data[6] = data[7] = kPadStickCenter; }
    { extern std::atomic<float> g_rightStick[2]; g_rightStick[0] = (data[4] - 128) / 127.0f; g_rightStick[1] = (data[5] - 128) / 127.0f; }      // player_view.cpp
    btns |= PAD_L3 | PAD_R3;
    if (g_quickTap) btns = static_cast<uint16_t>(~PAD_START);
    data[2] = static_cast<uint8_t>(btns & 0xFF);
    data[3] = static_cast<uint8_t>(btns >> 8);
    return true;
}
