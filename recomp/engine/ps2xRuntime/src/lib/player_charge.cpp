// Charging: whoever leads a mage or a cleric can hold the button of attacks while a spell is gathered. It grows from 1 to 1.5 times its power in two seconds and goes off when the button is let go.
//
// The game gathers its big spells itself (mind + 2D2: 1 walks up, 2 begins, 3 on the way, 4 the time counts, 5 gone off; + 2D8 time so far, + 2DC time needed), so for those the time needed is
// put out of reach until the button is let go. All other spells begin at once; for them the waiting comes before the beginning. The power is a number in each hit of the attack (+ 14 the strength,
// + 28.. up to four effects of 8 bytes, 17 = gives back so many % of the health); it is multiplied there and put back when the next one begins, some seconds later, or as the fight ends.
//
// The light of a cleric's prayer is a hit with a place in the world, and in the game it is luck whom it touches. For whoever is played, the one under the arrow gets what the prayer gives even if it
// misses: four seconds after it goes off, and only if the light has not healed them by then (it takes up to three and a half).
#include "runtime/player_charge.h"
#include "runtime/player_attacks.h"
#include "runtime/player_guest.h"
#include "runtime/player_menu.h"
#include "runtime/player_spells.h"
#include <chrono>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <mutex>

extern std::atomic<uint64_t> g_eeVBlanks;       // Kernel/EeScheduler.cpp

namespace
{
constexpr float kFull = 120.0f, kMost = 1.5f, kFar = 1.0e6f, kBlow = 2.0f;      // 1/60 seconds; the most a charge gives; "not yet"; what a volty blow is worth
constexpr uint32_t kPadAt = 0x37FD78u, kAttackKey = 0x2000u, kLeft = 0x80u, kRight = 0x20u, kSpent = 0x2D8u, kNeeded = 0x2DCu, kHeals = 0x17u;
std::vector<uint32_t> friends(const Guest &g) { std::vector<uint32_t> r; for (const uint32_t f : g.party()) if (const uint32_t p = g.person(f); p != 0u && p < 0x400u) r.push_back(f); return r; }       // without ffc, a thing of the game nobody sees, with 1 HP
bool s_log() { static const bool on = std::getenv("PS2X_BATTLELOG") != nullptr; return on; }

struct Change { uint32_t at, was, is; };
struct Scaled { std::vector<Change> all; float since = 0.0f; } s_scaled;
void unscale(const Guest &g) { for (const Change &c : s_scaled.all) if (g.word(c.at) == c.is) g.put<uint32_t>(c.at, c.was); s_scaled = {}; }
// every hit of the attack this motion stands for; blow: it also breaks a guard and knocks down, as Jack's do
void scale(const Guest &g, uint32_t me, uint32_t motion, float by, bool blow)
{
    unscale(g); const uint32_t body = g.word(me + kBody), first = g.call(g.methodAt(body, 76u), body, motion, 0u), attack = first ? g.word(first + 0x48u) : 0u; if (attack < 0x10000u) return;
    const uint32_t list = g.word(attack), n = std::min(g.word(attack + 4u), 16u); if (list < 0x10000u) return;
    const auto put = [&](uint32_t at, uint32_t v) { if (v != g.word(at)) { s_scaled.all.push_back({at, g.word(at), v}); g.put<uint32_t>(at, v); } };
    for (uint32_t k = 0; k < n; ++k)
    {
        const uint32_t h = g.word(list + 4u * k); if (h < 0x10000u) continue;
        if (const float p = g.get<float>(h + 0x14u); p > 0.0f) { const float to = p * by; uint32_t v; std::memcpy(&v, &to, 4); put(h + 0x14u, v); }
        for (uint32_t e = 0; e < 4u; ++e) if ((g.word(h + 0x28u + 8u * e) & 0xFFFu) == kHeals) put(h + 0x2Cu + 8u * e, (uint32_t)std::clamp((float)g.get<int32_t>(h + 0x2Cu + 8u * e) * by + 0.5f, 0.0f, 100.0f));
        if (blow) put(h, (g.word(h) & 0x00FFFFFFu) | 0x00030000u | 0x02000000u);       // + 2: 2 = breaks a guard, 1 = volty; + 3: 1 flinches, 2 falls
    }
    if (s_log()) std::fprintf(stderr, "[charge] motion %u: %zu numbers times %.2f\n", motion, s_scaled.all.size(), by);
}

struct Charge { uint32_t me = 0u, who = 0u; int number = -1; bool aims = false, begun = false, help = false, ready = false, held = false, away = false, done = false; float power = 0.0f, since = 0.0f, needed = -1.0f; uint32_t whom = 0u; } s_c;
struct Light { uint32_t me = 0u, whom = 0u; int percent = 0, last = 0; float power = 1.0f, since = 0.0f, gone = 0.0f; bool came = false; } s_lights[6];         // one for each prayer under way: the next may begin 3.5 seconds after one went off, before its light is there.       // gone: time since it went off

// what the window draws
struct Mark { bool on = false; float x = 0, y = 0; };
std::mutex s_lock; Mark s_arrow, s_ring; float s_ringFull = 0.0f; uint64_t s_shown = 0u;
Mark place(const Guest &g, uint32_t f, float up, bool always = false)
{
    Mark m; const uint32_t part = g.word(g.word(f + 0xA4u) + 0x5Cu), eye = g.word(g.word(0x37F268u) + 0x94u); if (part < 0x100000u || eye < 0x100000u) return m;
    const float p[3] = {g.get<float>(part + 0x20u), g.get<float>(part + 0x24u) - up, g.get<float>(part + 0x28u)}; float e[3];
    for (uint32_t i = 0; i < 3u; ++i) e[i] = g.get<float>(eye + 0x2C0u + 16u * i) * p[0] + g.get<float>(eye + 0x2C4u + 16u * i) * p[1] + g.get<float>(eye + 0x2C8u + 16u * i) * p[2] + g.get<float>(eye + 0x2CCu + 16u * i);
    if (e[2] < 50.0f) { if (always) { m.on = true; m.x = e[0] < 0.0f ? -1.0f : 2.0f; m.y = 0.9f; } return m; } m.x = 0.5f + g.get<float>(eye + 0x300u) * e[0] / e[2] / 640.0f; m.y = 0.5f + g.get<float>(eye + 0x314u) * e[1] / e[2] / 448.0f; m.on = always || m.x > -0.1f && m.x < 1.1f && m.y > -0.2f && m.y < 1.2f; return m;
}
void show(const Mark &arrow, const Mark &ring, float full) { std::lock_guard<std::mutex> l(s_lock); s_arrow = arrow; s_ring = ring; s_ringFull = full; s_shown = g_eeVBlanks; }

bool ours(const Guest &g, uint32_t f) { for (const uint32_t p : friends(g)) if (p == f) return true; return false; }
float health(const Guest &g, uint32_t f) { const uint32_t b = g.word(f + kBody); const int most = (int32_t)g.method(b, kMaxHp); return most > 0 ? (float)(int32_t)g.method(b, kHp) / most : 1.0f; }
uint32_t worst(const Guest &g, uint32_t me) { uint32_t r = me; float least = 9.0f; for (const uint32_t f : friends(g)) if (g.stands(f)) if (const float h = health(g, f); h < least) { least = h; r = f; } return r; }
uint32_t phase(const Guest &g, uint32_t me) { return g.get<uint8_t>(g.word(me + kMind) + kSpellPhase); }
float factor() { return 1.0f + (kMost - 1.0f) * std::clamp(s_c.power / kFull, 0.0f, 1.0f); }

void lightOne(const Guest &g, float step, Light &s_l, uint32_t &lit)
{
    if (s_l.me == 0u) return; const uint32_t now = g.stands(s_l.me) ? phase(g, s_l.me) : 0u; s_l.since += step; if (now >= 5u || s_l.gone > 0.0f) s_l.gone += step;
    if (s_l.gone == 0.0f) { if ((now == 0u && s_l.since > 10.0f) || s_l.since > 3000.0f) { if (s_log()) std::fprintf(stderr, "[charge] the prayer of %x broken off after %.1f s\n", g.person(s_l.me), s_l.since / 60.0f); s_l = {}; } return; }        // broken off
    if (s_l.whom == 0u || !g.stands(s_l.whom)) { if (s_log()) std::fprintf(stderr, "[charge] nobody left for the light\n"); s_l = {}; return; }
    const uint32_t body = g.word(s_l.whom + kBody); const int hp = (int)g.method(body, kHp), most = (int)g.method(body, kMaxHp), gives = most * std::min(100, (int)((float)s_l.percent * s_l.power + 0.5f)) / 100;
    if (s_l.last > 0 && lit != s_l.whom && (hp - s_l.last > gives / 2 || (hp >= most && s_l.last < most))) { s_l.came = true; lit = s_l.whom; } s_l.last = hp; if (s_l.gone < 250.0f && !s_l.came) return;      // the game's own light has come 1.9 to 3.4 seconds after a prayer went off, that of a big one to everybody: given only when it surely stays away
    if (!s_l.came && hp < most)
    {
        g.put<uint8_t>(0x3F52D8u, 1u); g.call(g.methodAt(body, 18u), body, (uint32_t)gives, 0u); g.put<uint8_t>(0x3F52D8u, 0u);        // as heal_percent of the battle scripts does it (3dbfd0)
        constexpr uint32_t kSignOfHealing = 0x15E790u;          // one of the game's signs: 38f790 = the part all have; method 4 begins it on somebody (below 0: could not), 3 ends it
        if (const uint32_t t = g.call(0x124F10u, 0x18u, 0u)) { g.call(0x38F790u, t); g.put<uint32_t>(t + 4u, kSignOfHealing); g.put<uint8_t>(t + 0x14u, 1u); const bool on = (int32_t)g.call(g.word(kSignOfHealing + 24u), t, s_l.whom) >= 0; g.call(g.word(kSignOfHealing + 20u), t, on ? 1u : 0u); }
    }
    if (s_log()) std::fprintf(stderr, "[charge] the light on %x: %s, %d -> %d\n", g.person(s_l.whom), s_l.came ? "came by itself" : "given", hp, (int)g.method(body, kHp));
    if (const int more = (int)g.method(body, kHp) - hp; more > 0) for (Light &x : s_lights) if (&x != &s_l && x.whom == s_l.whom && x.last > 0) x.last += more;      // what this one gave is not the light of another
    s_l = {};
}
// The oldest first: one light that arrives settles one prayer only.
void lightStep(const Guest &g, float step)
{
    Light *order[std::size(s_lights)]; size_t n = 0; for (Light &x : s_lights) if (x.me != 0u) order[n++] = &x; std::sort(order, order + n, [](const Light *a, const Light *b) { return a->gone > b->gone; });
    uint32_t lit = 0u; for (size_t k = 0; k < n; ++k) lightOne(g, step, *order[k], lit);
}
void letGo(const Guest &g)                                      // the gathering goes on as the game has it, with the power reached
{
    const uint32_t mind = g.word(s_c.me + kMind); const float f = factor(); if (s_c.needed >= 0.0f) { g.put<float>(mind + kNeeded, s_c.needed); s_c.needed = -1.0f; }
    if (f > 1.001f) scale(g, s_c.me, 14u, f, false); for (Light &x : s_lights) if (x.me == s_c.me && x.me != 0u && x.gone == 0.0f) { x.power = f; if (s_c.whom != 0u) x.whom = s_c.whom; }
    s_c.away = true; std::fprintf(stderr, "[charge] %x lets %d go with %.2f\n", s_c.who, s_c.number, f);
}
}

bool voltyBlast(uint32_t who) { return who == 1u || moveTold(who, 12).name[0] != 0; }

bool chargeHeld(const Guest &g) { return (g.get<uint16_t>(kPadAt) & kAttackKey) != 0u; }
void chargeWait(const Guest &g, uint32_t me, int number, bool help, bool aims)
{
    s_c = {}; s_c.me = me; s_c.who = g.person(me); s_c.number = number; s_c.help = help; s_c.aims = aims; s_c.held = true; if (aims) s_c.whom = worst(g, me);
}
void chargeLight(uint32_t me, uint32_t whom, int percent)
{
    Light *l = nullptr; for (Light &x : s_lights) if (x.me == me && x.gone == 0.0f) l = &x;        // the same person began anew
    if (l == nullptr) for (Light &x : s_lights) if (x.me == 0u) { l = &x; break; }
    if (l == nullptr) l = std::max_element(std::begin(s_lights), std::end(s_lights), [](const Light &a, const Light &b) { return a.gone < b.gone; });
    *l = {}; l->me = me; l->whom = whom; l->percent = percent;
}
bool chargeWaits(uint32_t me) { return s_c.me == me && me != 0u && !s_c.begun; }
int chargeReady(uint32_t me) { return chargeWaits(me) && s_c.ready ? s_c.number : -1; }
void chargeBegun(const Guest &g, uint32_t me, uint32_t who, int number, bool aims, float sure)
{
    const bool waited = chargeWaits(me) && s_c.number == number; const Charge before = s_c; s_c = {}; s_c.me = me; s_c.who = who; s_c.number = number; s_c.aims = aims; s_c.begun = true; s_c.held = true;
    if (waited) { s_c.power = before.power; s_c.whom = before.whom; s_c.done = true; }
    if (aims && s_c.whom == 0u) s_c.whom = worst(g, me);
    if (sure > 0.0f) { s_c.power = kFull; s_c.held = false; s_c.done = true; }
    if (phase(g, me) == 0u)                                     // begins at once: its power counts from now on
    {
        const float f = factor(); if (f > 1.001f) scale(g, me, number >= kSpellNumber ? 225u + (uint32_t)(number - kSpellNumber) : 25u + (uint32_t)number, f, false);
        s_c.done = s_c.away = true; if (!aims) s_c = {};
    }
}
uint32_t chargeWhom(const Guest &g, uint32_t me) { return s_c.me == me && me != 0u && s_c.aims && s_c.whom != 0u && g.stands(s_c.whom) ? s_c.whom : 0u; }

// The brain runs before the mind counts the time, so what is put into + 2DC here holds in the same picture.
static bool stepNow(const Guest &g, uint32_t me, uint32_t who, bool pad, float step)
{
    lightStep(g, step);
    if (!s_scaled.all.empty() && (s_scaled.since += step) > 480.0f) unscale(g);
    if (s_c.me == 0u)
    {
        if (const uint32_t mind = g.word(me + kMind), now = phase(g, me); now >= 2u && now <= 4u && g.get<float>(mind + kNeeded) >= kFar) g.put<float>(mind + kNeeded, 0.0f);      // a state saved while it was charging
        show({}, {}, 0.0f); return false;
    }
    if (s_c.me != me || !pad || !g.stands(s_c.me)) { if (s_c.begun && !s_c.away && g.stands(s_c.me)) letGo(g); s_c = {}; show({}, {}, 0.0f); return false; }
    s_c.since += step; const bool held = chargeHeld(g); const uint32_t mind = g.word(me + kMind), now = phase(g, me);
    static uint16_t before = 0u; const uint16_t keys = g.get<uint16_t>(kPadAt), fresh = keys & ~before; before = keys;
    if (s_c.aims && (fresh & (kLeft | kRight)) && !s_c.away)
    {
        const auto side = friends(g); size_t at = 0; while (at < side.size() && side[at] != s_c.whom) ++at;
        for (size_t k = 1; k <= side.size(); ++k) if (const uint32_t f = side[(at + ((fresh & kLeft) ? side.size() * 2u - k : k)) % side.size()]; g.stands(f)) { s_c.whom = f; if (s_c.since > 20.0f) s_c.since = 20.0f; break; }
    }
    if (s_c.aims && !g.stands(s_c.whom)) s_c.whom = worst(g, me);
    bool grows = false, over = false;
    if (!s_c.begun)                                             // waits for the button, before it begins
    {
        const uint32_t state = g.method(mind, 12u) & 0xFFu; const bool calm = state <= 3u;      // stands, walks, runs; hit or on the ground: from the start again
        if (!calm) s_c.power = 0.0f; else if (held) { s_c.power += step; grows = true; }
        s_c.ready = !held && s_c.since > (s_c.help ? 30.0f : 0.0f); if (s_c.ready && s_c.since > 900.0f) over = true;
    }
    else if (now == 0u || now >= 5u) { if (!s_c.away && now >= 5u) letGo(g); over = now == 0u ? s_c.since > 6.0f && (!s_c.aims || !s_c.away || s_c.since > 100.0f) : false; if (!s_c.away && now == 0u && s_c.since > 6.0f && s_log()) std::fprintf(stderr, "[charge] %x was interrupted\n", who); }
    else if (!s_c.away)
    {
        if (held && !s_c.done) { if (s_c.needed < 0.0f) { s_c.needed = g.get<float>(mind + kNeeded); g.put<float>(mind + kNeeded, kFar); } if (now >= 3u) { s_c.power += step; grows = true; } }
        else if (now == 4u || s_c.needed >= 0.0f) { if (!s_c.held && s_c.needed < 0.0f) g.put<float>(mind + kNeeded, 0.0f); letGo(g); }
    }
    if (over) { s_c = {}; show({}, {}, 0.0f); return false; }
    Mark arrow; if (s_c.aims) { arrow = place(g, s_c.whom, 205.0f, true); arrow.x = std::clamp(arrow.x, 0.03f, 0.97f); arrow.y = std::clamp(arrow.y, 0.08f, 0.97f); }        // out of sight: at the edge, on their side
    show(arrow, grows || (s_c.power > 0.0f && !s_c.away) ? place(g, me, 90.0f) : Mark{}, std::clamp(s_c.power / kFull, 0.0f, 1.0f));
    // The pad's brain would aim, open windows, and a step or a blow breaks a spell off: until it goes off (5) only Cross does. L3 is the stick he walks with.
    constexpr uint16_t kBreaks = 0x4000u; const bool gathers = now != 0u && now < 5u && (keys & kBreaks) == 0u;
    return s_c.begun ? now != 0u && (!s_c.away || gathers) : s_c.help && !s_c.ready;
}
void gaugeTake(const Guest &g, uint32_t me, float points) { const uint32_t body = g.word(me + kBody); float &f12 = g.ctx->f[12]; const float was = f12; f12 = -points; g.call(g.methodAt(body, 49u), body); f12 = was; }
static void keep(const Guest &g);
void chargeOver(const Guest &g) { unscale(g); for (Light &x : s_lights) x = {}; s_c = {}; show({}, {}, 0.0f); keep(g); }

// The changed hits are also written into the game's memory, in a part of the stack above player_guest.h's own (the pool of player_texts.cpp begins behind it), so that a saved state brings them along. Another number there than the one we wrote last = a state
// was loaded: what it says is true then.
static constexpr uint32_t kKept = kStack + 0x2000u; static uint32_t s_wrote = 0u;
static void keep(const Guest &g)
{
    std::vector<uint32_t> v{(uint32_t)s_scaled.all.size()}; for (const Change &c : s_scaled.all) v.insert(v.end(), {c.at, c.was, c.is});
    static std::vector<uint32_t> last; if (v.size() > 0x3F0u || (v == last && g.word(kKept) == s_wrote)) return; last = v;
    if (s_wrote == 0u) s_wrote = (uint32_t)std::chrono::steady_clock::now().time_since_epoch().count() | 1u; s_wrote += 2u; g.put<uint32_t>(kKept, s_wrote); for (size_t k = 0; k < v.size(); ++k) g.put<uint32_t>(kKept + 4u + 4u * (uint32_t)k, v[k]);
}
static void recall(const Guest &g)
{
    const uint32_t is = g.word(kKept); if (is == s_wrote) return; s_wrote = is; s_scaled = {}; s_c = {}; for (Light &x : s_lights) x = {}; if (is == 0u) return; const uint32_t hits = g.word(kKept + 4u); if (hits > 160u) return;
    for (uint32_t k = 0; k < hits; ++k) { Change c{}; const uint32_t at = kKept + 8u + 12u * k; c.at = g.word(at); c.was = g.word(at + 4u); c.is = g.word(at + 8u); s_scaled.all.push_back(c); } if (s_log()) std::fprintf(stderr, "[charge] from the state: %u changed hits\n", hits);
}
bool chargeStep(const Guest &g, uint32_t me, uint32_t who, bool pad, float step) { recall(g); const bool r = stepNow(g, me, who, pad, step); keep(g); return r; }

// Square. Only Jack has such a blow on the disc. The others put all they have into their strongest one: twice its strength, through any guard, and the foe falls.
bool voltyBlow(const Guest &g, uint32_t me, uint32_t who)
{
    const uint32_t body = g.word(me + kBody), mind = g.word(me + kMind), enemy = g.method(body, kTarget); if (g.method(body, kGauge) < 10u) return false; int best = -1, most = -1; bool from = false;
    for (const Attack &a : attacksOf(who)) if (a.number < 10 && a.strength > most) { most = a.strength; best = a.number; } if (borrows(who)) { best = 1; from = true; } if (best < 0) return false;
    unscale(g); const int32_t r = (int32_t)g.call(g.methodAt(mind, kAct), mind, (uint32_t)best, enemy); if (r < 0) return false;
    scale(g, me, 25u + (uint32_t)best, kBlow, true); gaugeTake(g, me, 10.0f);
    std::fprintf(stderr, "[charge] volty blow of %x: attack %d%s, %u left\n", who, best, from ? " (borrowed)" : "", g.method(body, kGauge)); return true;
}

// ---- the window ----
bool chargeShows() { std::lock_guard<std::mutex> l(s_lock); return (s_arrow.on || s_ring.on) && g_eeVBlanks - s_shown < 8u; }      // nobody is led while a volty blast or the menu is on
std::shared_ptr<ChargePicture> chargePicture(float X, float Y, float W, float H)
{
    Mark a, r; float full; { std::lock_guard<std::mutex> l(s_lock); a = s_arrow; r = s_ring; full = s_ringFull; } if (!a.on && !r.on) return nullptr;
    const float u = H / 448.0f, ax = X + a.x * W, ay = Y + a.y * H, rx = X + r.x * W, ry = Y + r.y * H, R = 30.0f * u, aw = 13.0f * u, ah = 20.0f * u; float x0 = 1e9f, y0 = 1e9f, x1 = -1e9f, y1 = -1e9f;
    const auto box = [&](float l, float t, float q, float b) { x0 = std::min(x0, l); y0 = std::min(y0, t); x1 = std::max(x1, q); y1 = std::max(y1, b); };
    if (a.on) box(ax - aw - 3 * u, ay - ah - 3 * u, ax + aw + 3 * u, ay + 3 * u); if (r.on) box(rx - R - 6 * u, ry - R - 6 * u, rx + R + 6 * u, ry + R + 6 * u);
    x0 = std::max(x0, X); y0 = std::max(y0, Y); x1 = std::min(x1, X + W); y1 = std::min(y1, Y + H); if (x1 - x0 < 2.0f || y1 - y0 < 2.0f) return nullptr;
    auto o = std::make_shared<ChargePicture>(); o->x = (int)x0; o->y = (int)y0; o->w = (int)(x1 - x0); o->h = (int)(y1 - y0); o->px.assign((size_t)o->w * o->h, 0u);
    const auto put = [&](int x, int y, float red, float green, float blue, float alpha)        // over what is there already
    {
        if (x < 0 || y < 0 || x >= o->w || y >= o->h || alpha <= 0.0f) return; alpha = std::min(alpha, 1.0f); uint32_t &p = o->px[(size_t)y * o->w + x]; const float c[4] = {red * alpha, green * alpha, blue * alpha, 255.0f * alpha}; uint32_t v = 0u;
        for (int k = 0; k < 4; ++k) v |= (uint32_t)std::clamp(c[k] + (float)(p >> (8 * k) & 255u) * (1.0f - alpha) + 0.5f, 0.0f, 255.0f) << (8 * k); p = v;
    };
    if (r.on) for (int y = (int)(ry - R - 6 * u) - o->y; y <= (int)(ry + R + 6 * u) - o->y; ++y) for (int x = (int)(rx - R - 6 * u) - o->x; x <= (int)(rx + R + 6 * u) - o->x; ++x)
    {
        const float dx = (float)(x + o->x) + 0.5f - rx, dy = (float)(y + o->y) + 0.5f - ry, d = std::sqrt(dx * dx + dy * dy); float turn = std::atan2(dx, -dy) / 6.2831853f; if (turn < 0.0f) turn += 1.0f;
        put(x, y, 20, 14, 30, 0.55f * std::clamp(5.0f * u - std::fabs(d - R) + 0.5f, 0.0f, 1.0f));
        if (turn <= full || full >= 1.0f) { const float in = std::clamp(3.2f * u - std::fabs(d - R) + 0.5f, 0.0f, 1.0f); if (full >= 1.0f) put(x, y, 255, 214, 90, in); else put(x, y, 120.0f + 90.0f * full, 190, 255, in); }
    }
    if (a.on) for (int y = (int)(ay - ah - 3 * u) - o->y; y <= (int)(ay + 3 * u) - o->y; ++y) for (int x = (int)(ax - aw - 3 * u) - o->x; x <= (int)(ax + aw + 3 * u) - o->x; ++x)
    {
        const float dx = std::fabs((float)(x + o->x) + 0.5f - ax), up = ay - ((float)(y + o->y) + 0.5f); const auto in = [&](float more) { return std::clamp(std::min((up + more * 1.6f) * (aw / ah) - dx, ah + more - up) + 0.5f, 0.0f, 1.0f); };
        put(x, y, 16, 40, 24, 0.85f * in(2.0f * u)); put(x, y, 150.0f + 80.0f * up / ah, 255, 150.0f + 60.0f * up / ah, in(0.0f));
    }
    return o;
}
