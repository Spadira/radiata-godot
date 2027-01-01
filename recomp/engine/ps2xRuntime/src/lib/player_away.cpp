// The game pauses by itself when the player is suddenly away: the window goes behind another program, or the controller in use is gone (empty battery, cable out).
// It is the game's own pause, the one of the START button, and START goes on. Where the game allows none (films, change of room, pages of the menu) it comes as soon as it may,
// as long as the player is still away. Setting "away" = 0 leaves it out.
// PS2X_AWAYTEST=<file>: for tests, "1" in it = the window is behind others, "2" = no controller; read once a picture.
#include "runtime/player_away.h"
#include "runtime/player_guest.h"
#include "runtime/player_menu.h"
#include "runtime/player_symbols.h"
#include "raylib.h"
#include <atomic>
#include <cstdio>
#include <cstdlib>

namespace
{
constexpr uint32_t kGame = 0x37F850u, kPauseSet = 0x2A8DE0u, kAllowed = 0x2A8CC0u;      // Pause_Set (game, 1): 1 = paused now; Pause_IsAllowed (game): -1 = not
enum Away { kHere, kBehind, kNoPad };
std::atomic<int> s_wish{kHere};                                 // window's thread writes, the game's thread takes it back once it pauses
}

void awayFrame()
{
    static bool front = false, padInUse = false; static int pads = 0; static const char *const s_test = std::getenv("PS2X_AWAYTEST");
    if (!IsWindowState(FLAG_WINDOW_ALWAYS_RUN)) SetWindowState(FLAG_WINDOW_ALWAYS_RUN);      // else raylib waits while it is minimised, and nobody would notice
    bool isFront = IsWindowFocused(); int now = 0; for (int g = 0; g < 4; ++g) now += IsGamepadAvailable(g) ? 1 : 0;
    if (s_test) { int t = 0; if (std::FILE *f = std::fopen(s_test, "r")) { if (std::fscanf(f, "%d", &t) != 1) t = 0; std::fclose(f); } isFront = t != 1; now = t == 2 ? 0 : 1; }
    if (front && !isFront) s_wish = kBehind;
    else if (now < pads && (padInUse || s_test)) s_wish = kNoPad;
    if (s_wish == kBehind && isFront && !front) s_wish = kHere;  // back before the game could pause
    if (s_wish == kNoPad && now > pads) s_wish = kHere;
    if (now >= pads) padInUse = symbolsUsed() == 1;             // a lost controller is no longer the one in use: what was before counts
    front = isFront; pads = now;
}

void awayGuest(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt)
{
    const int why = s_wish; if (why == kHere) return;
    if (playerSetting("away", 1) == 0) { s_wish = kHere; return; }
    static int hold = 0;                                        // after a page or a change of room the picture comes back first
    Guest g{ram, ctx, rt}; if ((int32_t)g.call(kAllowed, kGame) < 0) { hold = 60; return; }
    if (hold > 0) { --hold; return; }
    if ((int32_t)g.call(kPauseSet, kGame, 1u) != 1) return;
    int was = why; s_wish.compare_exchange_strong(was, kHere);
    std::fprintf(stderr, "[away] paused: %s\n", why == kBehind ? "the window is not in front" : "the controller is gone");
}
