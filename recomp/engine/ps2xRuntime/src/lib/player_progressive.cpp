// The game's own progressive picture (480 lines, no fields) from the first logo on.
//
// Interlaced, the game copies its finished picture into two buffers of 224 lines, the second one taken almost a line lower, and shows them in turn. A television needs
// that; on a monitor the picture hops up and down. The game can do without: StartUp (124630) reads the flag 19e9c4 just before it chooses the video mode. Nothing on the
// disc ever sets it that early; the player has to hold cross and triangle at power on and answer a question. We set it there, the rest is the game's own code.
//
// Saves of ours are whole states of the machine and carry the mode they were made in. One of the other kind is changed after loading, the way the script behind that
// question does it: GameValue_ScanMode (276d20) picks the video mode and makes the screen again.
//
// There is no setting for it. For tests PS2X_PROGRESSIVE=0 leaves the mode to the game.
#include "runtime/player_guest.h"
#include <cstdio>
#include <cstdlib>

extern int g_holdPictures;                              // gs/gs_frontend.cpp
void playerTrailKeep(uint8_t *ram);                     // player_view.cpp
constexpr uint32_t kProgressive = 0x19E9C4u, kScreen = 0x37F2B8u;

// ps2_runtime.cpp, before two calls; gives back the function to call. 1030b0 from StartUp is the last one before the flag is read. 314fe0 (DebugText_Begin) comes near the end
// of a round of the main loop (2b5320), when everything is drawn and only the wait for the picture is left; it begins the packet of the small test text (colours, size, place), so for
// one round the change of mode can be called in its stead. It has to be the game's own call: the change waits for the graphics hardware, and a call from inside a hook would never come back from that.
uint32_t playerProgressiveHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function, uint32_t from)
{
    static const bool s_left = [] { const char *e = std::getenv("PS2X_PROGRESSIVE"); return e && e[0] == '0'; }(); const Guest g{ram, ctx, rt}; if (s_left || g.get<uint8_t>(kProgressive) != 0u) return function;
    if (function == 0x1030B0u) { if (from >= 0x124630u && from < 0x124E90u) { g.put<uint8_t>(kProgressive, 1u); std::fprintf(stderr, "[run] the game starts in its progressive mode\n"); } return function; }
    if (from < 0x2B5320u || from >= 0x2B55B0u || g.word(kScreen) == 0u) return function;
    std::fprintf(stderr, "[run] the save was made in the interlaced mode: changed to progressive\n");
    g_holdPictures = 2;                                      // the new buffers are shown before anything is copied into them: one garbled picture
    playerTrailKeep(ram);                                    // making the screen again forgets the tint of the after-image
    SET_GPR_S32(ctx, 4, 0x37F850); SET_GPR_S32(ctx, 5, 0); SET_GPR_S32(ctx, 6, 1); return 0x276D20u;
}
