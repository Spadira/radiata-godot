// Who is led by the player goes the new way at once. The original turns him at a limited speed and holds his step while more than a little of the turn is left: from left to right he stops, swings round and only then runs.
// Here the way counts at once and the figure follows within about four pictures, short enough to feel direct and long enough that it does not jump. Everybody else turns as before.
// The way across the middle: a stick thrown to the other side counts as let go for one picture (Pad_Read 2bde20, so that a stick springing back does not turn him), a thumb changing buttons lets go for a moment as well.
// The original makes him stand then and begin his run anew, some fifteen pictures. Here the old direction holds for a twentieth of a second; if nothing new has come by then, he stops.
// Turner (radiata-decomp/docs/actors.md): +4 actor, +c 0 = a share (+40) of the rest in each 1/60 second, else a fixed speed, +20 where to, +30 now. Actor: +a bit 2 = the way (+10) is meant in his own axes.
// PS2X_TURN=0 leaves it out; PS2X_TURNLOG=1 writes every round.
#include "runtime/player_guest.h"
#include <algorithm>
#include <cmath>
#include <cstdlib>

namespace
{
constexpr uint32_t kImage = 0x381184u, kFieldProgram = 3u, kFightProgram = 4u, kSetWish = 0x29E9B0u, kUpdate = 0x29F270u, kWalkBy = 0x39ABF0u, kPadRead = 0x2BDE20u, kPads = 0x37FD78u, kPadOn = 0x37FDD2u, kStep = 0x37F330u;
constexpr float kShare = 0.6f;                                  // of what is left, in each 1/60 second: half a turn is done but for 5 degrees after four
uint32_t s_turner = 0u; bool s_led = false;                     // whose; the walk that is being asked for comes from the pad

struct Quat { float x, y, z, w; };
Quat mul(const Quat &a, const Quat &b)
{ return {a.w * b.x + b.w * a.x + a.y * b.z - a.z * b.y, a.w * b.y + b.w * a.y + a.z * b.x - a.x * b.z, a.w * b.z + b.w * a.z + a.x * b.y - a.y * b.x, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z}; }
float heading(const Quat &q) { return std::atan2(2.0f * (q.w * q.y + q.x * q.z), 1.0f - 2.0f * (q.x * q.x + q.y * q.y)); }

void round(const Guest &g, uint32_t t)
{
    const uint32_t actor = g.word(t + 4u); if (actor < 0x100000u) { s_turner = 0u; g.call(kUpdate, t); return; }
    const uint32_t kind = g.word(t + 0xCu); const float share = g.get<float>(t + 0x40u); const Quat way = g.get<Quat>(actor + 0x10u), was = g.get<Quat>(t + 0x30u);
    g.put<uint32_t>(t + 0xCu, 0u); g.put<float>(t + 0x40u, kShare); g.call(kUpdate, t); g.put<uint32_t>(t + 0xCu, kind); g.put<float>(t + 0x40u, share);
    const Quat to = g.get<Quat>(t + 0x20u), now = g.get<Quat>(t + 0x30u); float left = heading(mul(Quat{-now.x, -now.y, -now.z, now.w}, to)); Quat go = way;
    if (g.get<uint8_t>(actor + 0xAu) & 4u) { const float all = heading(mul(Quat{-was.x, -was.y, -was.z, was.w}, to)), s = std::sin(all), c = std::cos(all); go.x = way.x * c - way.z * s; go.z = way.z * c + way.x * s; }      // his matrix still has the turn of the round before
    g.put<Quat>(actor + 0x10u, go);
    static const bool log = std::getenv("PS2X_TURNLOG") != nullptr; if (log) std::fprintf(stderr, "[turn] was %.0f now %.0f to %.0f, way %.2f %.2f\n", heading(was) * 57.3f, heading(now) * 57.3f, heading(to) * 57.3f, go.x, go.z);
    if (std::fabs(left) < 0.017f) s_turner = 0u;                // there; the next push of the stick begins anew
}

// First pad: +0 buttons (10 up, 20 right, 40 down, 80 left), +4 and +8 left stick, +30 its direction, +40 its length (0 to 90).
constexpr float kHold = 3.1f, kPushed = 50.0f;                  // in 1/60 second; from this length on he runs or walks fast
struct Stick { int32_t x, y; float turn, length; }; Stick s_true{}, s_last{}; float s_free = 99.0f, s_noKey = 99.0f; uint16_t s_keys = 0u, s_trueKeys = 0u; bool s_put = false, s_putKeys = false;
Stick stick(const Guest &g) { return {g.get<int32_t>(kPads + 4u), g.get<int32_t>(kPads + 8u), g.get<float>(kPads + 0x30u), g.get<float>(kPads + 0x40u)}; }
void stick(const Guest &g, const Stick &s) { g.put(kPads + 4u, s.x); g.put(kPads + 8u, s.y); g.put(kPads + 0x30u, s.turn); g.put(kPads + 0x40u, s.length); }
void padRead(const Guest &g, uint32_t pads)
{
    if (s_put) stick(g, s_true); if (s_putKeys) g.put<uint16_t>(kPads, s_trueKeys); s_put = s_putKeys = false;      // the game goes on from what was really there
    g.call(kPadRead, pads); const uint32_t image = g.word(kImage); const float step = std::clamp(g.get<float>(kStep), 0.1f, 4.0f);
    if ((image != kFieldProgram && image != kFightProgram) || g.get<uint8_t>(kPadOn) == 0u) { s_free = s_noKey = 99.0f; s_keys = 0u; return; }
    s_true = stick(g); s_trueKeys = g.get<uint16_t>(kPads);
    if (s_true.length >= kPushed) { s_last = s_true; s_free = 0.0f; }
    else if ((s_free += step) <= kHold) { stick(g, s_last); s_put = true; }
    uint16_t keys = s_trueKeys & 0xF0u; for (const uint16_t both : {0xA0u, 0x50u}) if ((keys & both) == both) { const uint16_t before = s_keys & both; keys &= ~(before ? before : both); }      // both at once: the newer one counts
    if (keys != 0u) { if ((s_trueKeys & 0xF0u) == keys) s_keys = keys; s_noKey = 0.0f; } else if ((s_noKey += step) <= kHold) keys = s_keys; else s_keys = 0u;
    if (keys != (s_trueKeys & 0xF0u)) { g.put<uint16_t>(kPads, (uint16_t)((s_trueKeys & ~0xF0u) | keys)); s_putKeys = true; }
}
}

// player_hooks.cpp. True = done here.
bool playerTurnHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function, uint32_t from)
{
    static const bool on = [] { const char *e = std::getenv("PS2X_TURN"); return e == nullptr || *e != '0'; }(); if (!on) return false;
    const Guest g{ram, ctx, rt}; const uint32_t image = g.word(kImage), me = GPR_U32(ctx, 4);
    if (function == kPadRead) { padRead(g, me); return true; }
    if (function == kWalkBy) { if (image == kFightProgram) s_led = from >= 0x3A2D60u && from < 0x3A31C0u; return false; }      // only the pad's part of the brain, not the computer's
    if (function == kSetWish)
    {
        const bool mine = image == kFieldProgram ? from >= 0x387E90u && from < 0x388B10u : image == kFightProgram && s_led && from >= kWalkBy && from < kWalkBy + 0x200u;
        if (mine) s_turner = me; else if (s_turner == me) s_turner = 0u;
        return false;
    }
    if (function != kUpdate || me != s_turner) return false;
    round(g, me); return true;
}
