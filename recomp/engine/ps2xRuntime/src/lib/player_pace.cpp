// What counts pictures instead of time. The original draws a fight 30 times a second and everything else 60 times, and nearly all of it moves by the length of a picture. A few things do a fixed
// amount in every picture instead; with more pictures than the original they run too fast: weapon trails half as long, eyes that jump, the mosaic of a blinded player closing in half the time.
// Found by reading, radiata-decomp/docs/picture-rate.md. Here each of them is put right before (or instead of) the game's own function, by g_picturePart = how much of one picture of the original
// this picture is: 1 = as the original, then none of this runs; 0.5 = twice as many pictures. PS2X_PACE=0 leaves all of it out, PS2X_PACELOG=1 says what was corrected.
// Hair and cloth are left alone on purpose: with their pushes scaled as the list says they swing too far (measured, radiata-decomp/docs/recomp-engine.md).
#include "runtime/player_guest.h"
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <unordered_map>

float g_picturePart = 1.0f;

namespace
{
constexpr uint32_t kImage = 0x381184u, kFight = 4u, kStep = 0x37F330u, kScale = 0x37F9BCu;
bool s_on() { static const bool on = [] { const char *e = std::getenv("PS2X_PACE"); return e == nullptr || *e != '0'; }(); return on; }
void note(const char *what, float a, float b)
{
    static const bool on = std::getenv("PS2X_PACELOG") != nullptr; if (!on) return;
    static std::unordered_map<std::string, uint32_t> seen; const uint32_t n = ++seen[what]; if (n <= 40u || n % 500u == 0u) std::fprintf(stderr, "[pace] %s %u: %.4f %.4f (part %.2f)\n", what, n, a, b, g_picturePart);
}

// A weapon's trail is a ring of points; every picture puts a new piece (+54 points) in front, and it keeps +50 of them (a sword 18 pieces of one point, a spell 4 of 8). So that a piece covers as much time as in the original, the newest is
// written again until it does: place and marks go back to what they were before it, and the game's function puts it there once more, longer.
struct Trail { int16_t place, count, placeAfter, countAfter; float part; uint8_t marks[64]; };
std::unordered_map<uint32_t, Trail> s_trails;
void trail(const Guest &g, uint32_t t, bool on)
{
    const int all = g.get<int32_t>(t + 0x5Cu), n = g.get<int32_t>(t + 0x54u); const uint32_t marks = g.word(t + 0x34u); if (n < 1 || n > 64 || all < n || marks < 0x100000u) return;
    const auto back = [&](int i, int k) { const int r = i - k; return r < 0 ? r + all : r; };
    if (s_trails.size() > 128u) s_trails.clear();
    Trail &k = s_trails[t]; const int16_t place = g.get<int16_t>(t + 0x38u), count = g.get<int16_t>(t + 0x3Au);
    const bool open = k.part > 0.0f && k.part < 0.99f && place == k.placeAfter && count == k.countAfter;       // else it is a new one, or was begun again
    if (open)
    {
        for (int i = 0; i < n; ++i) g.put<uint8_t>(marks + back(k.place, i + 1), k.marks[i]);
        g.put<int16_t>(t + 0x38u, k.place); g.put<int16_t>(t + 0x3Au, k.count); k.part += g_picturePart;
    }
    else { k.place = place; k.count = count; k.part = g_picturePart; for (int i = 0; i < n; ++i) k.marks[i] = g.get<uint8_t>(marks + back(place, i + 1)); }
    const bool falls = g.get<uint8_t>(marks + back(k.place, 4)) != 0u; k.placeAfter = (int16_t)back(k.place, n); k.countAfter = (int16_t)(k.count + (falls ? (on ? 0 : -1) : (on ? 1 : 0)));        // as Trail_AddPoint counts
    note(open ? "trail goes on" : "trail piece", (float)k.count, k.part);
}

// The pupils go a fixed way each picture (+10, +14) from where they are (+8, +c) to their goal (+0, +4).
void eyes(const Guest &g, uint32_t e)
{
    for (uint32_t a = 0u; a < 8u; a += 4u)
    {
        const float goal = g.get<float>(e + a), now = g.get<float>(e + 8u + a), way = g.get<float>(e + 0x10u + a); if (goal == now || way == 0.0f) continue;
        g.put<float>(e + 8u + a, now - way * (1.0f - g_picturePart)); if (a == 0u) note("eyes", now, way);
    }
}

// The figure of the player, shaken by the stick: 4 x a sine sideways each picture, added up in +40 and taken back at the end.
void shake(const Guest &g, uint32_t brain)
{
    const float left = g.get<float>(brain + 0x3Cu) - g.get<float>(kStep); if (left <= 0.0f || g.get<float>(brain + 0x3Cu) == 0.0f) return;
    const uint32_t actor = g.word(g.word(brain + 0xCu) + 0xA4u), figure = actor >= 0x100000u ? g.word(actor + 0x58u) : 0u; if (figure < 0x100000u) return;
    const uint32_t bone = g.call(0x239960u, figure, 0x3F3588u); if (bone < 0x100000u) return;
    const float less = -4.0f * std::sin(g.get<float>(brain + 0x44u) * left) * (1.0f - g_picturePart);
    g.put<float>(bone + 0x20u, g.get<float>(bone + 0x20u) + less); g.put<float>(brain + 0x40u, g.get<float>(brain + 0x40u) + less); note("shake", less, left);
}

// Water with rings: one drop each picture, and the speeds (+44) are multiplied by the mask (+48) each picture.
void water(const Guest &g, R5900Context *ctx, uint32_t w)
{
    const uint32_t data = g.word(w + 0x30u), speeds = g.word(w + 0x44u), mask = g.word(w + 0x48u); static std::unordered_map<uint32_t, float> s_drops; if (s_drops.size() > 64u) s_drops.clear(); float &drops = s_drops[w];
    const uint8_t wished = g.get<uint8_t>(data + 0x1Cu); bool drop = false; if (wished != 0u) { drops += g_picturePart; if (drops >= 0.99f) { drops = std::max(0.0f, drops - 1.0f); drop = true; } }
    const int across = g.get<int32_t>(data) + 2, down = g.get<int32_t>(data + 4u) + 2;
    if (g.get<uint8_t>(data + 0x1Du) == 0u && across > 2 && down > 2 && across * down <= 65536)
        for (int y = 1; y < down - 1; ++y) for (int x = 1; x < across - 1; ++x)
        {
            const uint32_t at = 4u * (uint32_t)(x + y * across); const float m = g.get<float>(mask + at); if (m <= 0.001f || m >= 1.0f) continue;
            g.put<float>(speeds + at, g.get<float>(speeds + at) * std::pow(m, g_picturePart - 1.0f));
        }
    if (wished != 0u && !drop) g.put<uint8_t>(data + 0x1Cu, 0u);
    const uint32_t r = g.call(0x26D2B0u, w, GPR_U32(ctx, 5)); if (wished != 0u) g.put<uint8_t>(data + 0x1Cu, wished);
    SET_GPR_S32(ctx, 2, (int32_t)r); note("water", (float)across, drop ? 1.0f : 0.0f);
}
}

// Once a picture, when its length is known (player_view.cpp). usual = how many 1/60 seconds the original gives a picture here: 2 in fights, else 1.
void playerPace(uint8_t *ram, float usual)
{
    const Guest g{ram, nullptr, nullptr}; const float step = g.get<float>(kStep), scale = g.get<float>(kScale);
    g_picturePart = s_on() && step > 0.0f && scale > 0.0f ? std::clamp(step / (usual * scale), 0.05f, 1.0f) : 1.0f;     // slower than the original: as the original does it then
}

// Before a call, only while g_picturePart < 1. True = done here, the game's function must not run.
bool playerPaceHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function, uint32_t from)
{
    const Guest g{ram, ctx, rt}; const uint32_t me = GPR_U32(ctx, 4); const float less = 1.0f - g_picturePart; if (me < 0x100000u) return false;
    switch (function)
    {
    case 0x313CC0u: trail(g, me, (GPR_U32(ctx, 7) & 0xFFu) != 0u); return false;
    case 0x2AEAF0u: eyes(g, me); return false;
    case 0x2AE9D0u: return (float)std::rand() / ((float)RAND_MAX + 1.0f) >= g_picturePart;         // now and then a look aside: a chance of 1 in 50 each picture
    case 0x26D2B0u: water(g, ctx, me); return true;
    default: break;
    }
    if (g.word(kImage) != kFight) return false;                 // from here on the program of fights; elsewhere other functions lie there
    switch (function)
    {
    case 0x2C15F0u: if (from >= 0x388B10u && from < 0x389370u) { note("camera", ctx->f[12], g_picturePart); ctx->f[12] *= 0.8f * g_picturePart; } return false;    // L2 / R2 push the camera 0.5 degrees a picture; of its two steps there only the first is spared the brake (0.1), here every one is
    case 0x3C0320u: if (g.get<uint8_t>(me + 0x10u) == 1u) { g.put<float>(me + 0x24u, g.get<float>(me + 0x24u) - 1.0471976f * less); note("leap", g.get<float>(me + 0x24u), 0.0f); } return false;      // 60 degrees each picture
    case 0x3A31C0u: shake(g, me); return false;
    case 0x3B1950u: if (g.word(me + 0x280u) != 0u && g.call(0x2A8E90u, 0x37F850u) == 0u) { g.put<float>(me + 0x284u, g.get<float>(me + 0x284u) - less / 30.0f); note("mosaic", g.get<float>(me + 0x284u), 0.0f); } return false;
    case 0x3D6290u:                                             // a fighter led by a script lowers its guard three pictures after it was told to
    {
        const uint32_t wish = GPR_U32(ctx, 5) & 0xFFu; const uint8_t now = g.get<uint8_t>(me + 0xA4u) >> 7, later = g.get<uint8_t>(me + 0xA5u); const int16_t wait = g.get<int16_t>(me + 0x40u);
        if (wish == now || wish == 1u || (wait > 0 && (later & 1u) == wish)) return false;
        g.put<int16_t>(me + 0x40u, (int16_t)std::lround(3.0f / g_picturePart)); g.put<uint8_t>(me + 0xA5u, (uint8_t)((later & 0xFEu) | (wish & 1u))); note("guard", 3.0f / g_picturePart, 0.0f); return true;
    }
    default: return false;
    }
}
