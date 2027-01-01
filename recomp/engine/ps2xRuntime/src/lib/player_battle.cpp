// Playing the companions: in a battle L2 / R2 (with SELECT held in every setting of the camera) hand the controls to another member of the party, Jack is then led by the computer like the others.
// L3 pressed: the next healing or support move out of the places chosen for it (the box Support of the game's page Status, player_moves.cpp).
// SELECT held: the computer leads everybody, the player only looks on (setting "battle").
//
// The game is built for it and never offers it. A fighter is made of the same parts whoever it is; only the part that decides (fighter + 0x28) differs:
// kind 0x101 follows the pad, kind 0x102 the fighter's own script. f_003a4650 gives a fighter such a part, and everything else (camera, display, defeat)
// asks for the person whose number stands at [0x37f9b4] + 0x830. So a switch is two calls and one number. The two bytes after that number are unused by
// the game; the first player's number is kept there while somebody else is played, so that saved states carry it too.
#include "runtime/player_attacks.h"
#include "runtime/player_charge.h"
#include "runtime/player_guest.h"
#include "runtime/player_menu.h"
#include "runtime/player_spells.h"
#include "runtime/player_buttons.h"
#include "runtime/player_symbols.h"
#include <cmath>
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

extern std::atomic<uint32_t> g_padHeld;                         // player_menu.cpp: what is really pressed

extern bool g_lending;                                          // below; ps2_runtime.cpp asks it at every call

namespace
{
constexpr uint32_t kL2 = 0x100u, kR2 = 0x200u, kStep = 0x37F330u;            // kStep: how long this picture is, 1 = 1/60 second
// kGlobals: the saved part of the game (docs/save-data.md): +830 who leads, +834 the party. kPad: the buttons as the game sees them.
constexpr uint32_t kGlobals = 0x37F9B4u, kPlayer = 0x830u, kFirst = 0x832u, kPad = 0x37FD78u, kSelect = 1u, kHelp = 2u;       // kHelp: L3; the game throws it away, so it is read from g_padHeld
constexpr uint32_t kByNothing = 0x100u, kByPad = 0x101u, kByScript = 0x102u;

// The camera (scene object [0x37fe78], +0x1514) and a second follower in the scene keep a person's number and look the person up in every frame. camera + 40 is whom its target follows (Camera_StepTarget).
void look(const Guest &g, uint16_t old, uint16_t now)
{
    const uint32_t scene = g.word(0x37FE78u), camera = g.word(scene + 0x1514u); if (scene == 0u || camera == 0u) return;
    for (const uint32_t at : {camera + 0x40u, scene + 0x1590u}) if (g.get<uint16_t>(at) == old) g.put<uint16_t>(at, now);
}

std::string nameOf(const Guest &g, uint32_t who) { return personName(g.ram, who); }

// Jack has no script of his own on the disc. Somebody with the same kind of weapon lends him one: how he walks, whom he picks.
uint32_t weaponOf(const Guest &g, uint32_t f)                  // 0 one hand, 1 two hands, 2 axe, 3 spear
{
    static const char *const s_test = std::getenv("PS2X_JACKWEAPON"); if (s_test != nullptr) return (uint32_t)std::atoi(s_test) & 3u;
    const uint32_t item = g.call(0x389720u, f, 1u, 0u); return item != 0u ? std::min<uint32_t>(g.get<uint16_t>(item + 4u), 3u) : 0u;      // Fighter_HasWorn(fighter, 1 = weapon, first): his entry in the table of things; its kind of weapon at +4
}
// His own style on top of it, by his weapon. He makes the two calls the player's buttons make and no others, so his attacks are the ones chosen in the
// move menu. chain: how often (%) he goes on after the 1st, 2nd.. hit of that combo; volty: how often he ends it with the Volty attack once he has so many points.
struct Style { const char *name; uint32_t chain[4], volty, points; };
constexpr Style kStyles[4] = {{"one hand", {100, 95, 90, 80}, 25, 30}, {"two hands", {35, 0, 0, 0}, 80, 10}, {"axe", {90, 60, 20, 0}, 50, 10}, {"spear", {100, 0, 0, 0}, 35, 60}};

uint32_t teacher(const Guest &g, uint32_t jack)
{
    switch (weaponOf(g, jack)) { case 1: return 0x2u; case 2: return 0x3u; case 3: return 0xB3u; default: return 0xCu; }        // Ganz, Ridley, Gil, Elwen
}

// Both through Fighter_SetBrain (3a4650). f + 14 is where the six parts of a fighter are kept, f + a the number of the script it fights by.
void byPad(const Guest &g, uint32_t f, bool first) { if (first) g.put<int16_t>(f + 0xAu, -2); g.call(0x3A4650u, f + 0x14u, kByPad, 0u, f); }
// The lead of the pad is freed when another takes its place, and we do that in its own turn (Fighter_Update, 38a3c0). After the turn the game looks at +18 of what it still takes for that lead: when
// something else lies there by then and has a 1 there, the fighter gets the empty lead, which does nothing and never looks at the pad. So whoever was left is looked at once more in the next one's turn.
std::vector<uint32_t> s_left;
void byScript(const Guest &g, uint32_t f)
{
    if (g.kind(f) == kByPad) s_left.push_back(f);
    const uint32_t entry = g.word(f + 0xA4u), who = g.word(entry); const int16_t script = g.get<int16_t>(f + 0xAu);
    if (script == -2) g.put<int16_t>(f + 0xAu, 0);              // -2 = none, as the player has it; 0 = the person's own
    if (who != 1u) { g.call(0x3A4650u, f + 0x14u, kByScript, 0u, f); return; }
    const uint32_t from = teacher(g, f); g.put<uint32_t>(entry, from);      // scripts are kept by person and shared: for this one call his number is the teacher's
    g.call(0x3A4650u, f + 0x14u, kByScript, 0u, f); g.put<uint32_t>(entry, who);
    std::fprintf(stderr, "[battle] Jack fights like %s (%x)%s\n", nameOf(g, from).c_str(), from, g.word(g.word(f + 0x28u) + 0x20u) ? "" : ": NO SCRIPT");
}

void hand(const Guest &g, uint32_t from, uint32_t to, bool all)  // all: nobody follows the pad, only the view goes on
{
    const uint32_t globals = g.word(kGlobals); const uint16_t old = g.get<uint16_t>(globals + kPlayer), now = (uint16_t)g.person(to); uint16_t first = g.get<uint16_t>(globals + kFirst); if (first == 0u) first = old;
    g.put<uint16_t>(globals + kPlayer, now); g.put<uint16_t>(globals + kFirst, now == first ? 0u : first);      // before a script is chosen: the player's would be another one
    if (g.kind(from) == kByPad) byScript(g, from);
    if (!all) byPad(g, to, now == first);
    look(g, old, now); std::fprintf(stderr, "[battle] the pad goes from %x to %x\n", old, now); playerNote(nameOf(g, now));
}

// A script asks for a move by its sort (3D5A80, all hexadecimal: 64 a blow, 65 a shot, 66 help, 67 attacks of kinds 4, 5 and a, 68 a miracle that attacks,
// 69 a miracle that helps, 6C a blow or a shot, C8 help for the fighter it remembers, C9 whatever heals) and gets one from the fighter's own list.
// The teacher has other sorts than Jack; asked for one he cannot give, the game would end his script for good (ScriptBrain_Update drops a script with a fault). true: answered here.
bool otherMove(const Guest &g, R5900Context *ctx)
{
    const uint32_t me = g.word(GPR_U32(ctx, 4)), sort = GPR_U32(ctx, 5); if (me == 0u) return false;
    if (g.person(me) != 1u) return false;                       // companions choose as their scripts have it
    static const bool s_log = std::getenv("PS2X_BATTLELOG") != nullptr; if (s_log) std::fprintf(stderr, "[battle] Jack asks for %x\n", sort);
    const uint32_t list = g.method(g.word(me + kBody), kMoveList); if (list == 0u) return false;
    const auto has = [&](uint32_t k) { return g.get<uint8_t>(list + 9u + k) != 0u; };
    if (sort == 0x64u || sort == 0x65u || sort == 0x6Cu)
    {
        if ((GPR_U32(ctx, 6) & 0xFFu) == 1u) { SET_GPR_U32(ctx, 2, 0xFFFFFFFFu); return true; }      // -1: the next hit of the player's combo, here the first
        if (sort == 0x65u && !has(1u)) SET_GPR_U32(ctx, 5, 0x64u);      // only the question whether there is one
        return false;
    }
    const bool help = sort >= 0x66u && sort <= 0x69u ? !has(sort - 0x64u) : (sort == 0xC8u || sort == 0xC9u) && !has(2u) && !has(5u);
    if (help) SET_GPR_U32(ctx, 2, 0x7FFFFFFFu);                 // "no such move", as the game says it. For some sorts it would also call Brain_Fault (3d5790), which marks the script as faulty
    return help;
}

// 3D5960 runs once after each hit that another may follow; the script object holds the chance for it (%) at +35. true: answered here.
bool nextHit(const Guest &g, uint32_t script)
{
    const uint32_t me = g.word(script); if (me == 0u) return false;
    if (const uint32_t who = g.person(me); who != 1u)
    {
        if (std::getenv("PS2X_BATTLELOG")) std::fprintf(stderr, "[battle] %x: after hit %u, chance %u\n", who, g.get<uint8_t>(g.word(me + kMind) + kComboHits), g.get<uint8_t>(script + 0x35u));
        return false;
    }
    const uint32_t mind = g.word(me + kMind), body = g.word(me + kBody), hits = g.get<uint8_t>(mind + kComboHits), points = g.method(body, kGauge); const Style &st = kStyles[weaponOf(g, me)];
    static const bool s_log = std::getenv("PS2X_BATTLELOG") != nullptr; if (s_log) std::fprintf(stderr, "[battle] Jack (%s): after hit %u, %u points\n", st.name, hits, points);
    const uint32_t next = g.call(0x394270u, mind + 0x68u) & 0xFFu;                      // the next one of the combo; A = Volty, FF = none. In the next line 1239f0 = RandomBelow
    // 3d5960 goes on when a number from 0 to 99 is below the chance: so 101 = certainly, 0 = never.
    const bool on = next < 10u && g.call(0x1239F0u, 100u) < st.chain[std::min(hits > 0u ? hits - 1u : 0u, 3u)]; g.put<uint8_t>(script + 0x35u, on ? 101u : 0u);
    if (on || next == 10u) return false;                        // after a Volty nothing more
    if (points >= st.points && g.call(0x1239F0u, 100u) < st.volty && g.call(g.methodAt(mind, kAct), mind, 0xFFFFFFFDu, g.method(body, kTarget)) == 0u)       // -3: Volty
    { g.put<uint8_t>(script + 0xA5u, g.get<uint8_t>(script + 0xA5u) | 8u); if (s_log) std::fprintf(stderr, "[battle] Jack: VOLTY\n"); return true; }  // the same mark as 3d5960 sets when it has let an attack follow
    return false;
}

// Jack's attacks for those who have none. Nothing is copied: for the numbers of these attacks the lookups for the motion (304DD0: in the archive of the person's motions; 28C880: makes the
// moving thing) and for what the hit does (385180) go to Jack's tables. He is in every fight, so they are there. That is one person (Belflower); all others have at least a spell.
struct Lend { uint32_t who, fighter, archive, motions, set; }; Lend s_lends[3]; uint32_t s_jackArchive = 0u, s_jackSet = 0u, s_jack = 0u;
constexpr uint32_t kLentFrom = 26u, kLentTo = 28u;              // motions 26.. = attacks 1.., one more than with Jack: 0 is a barrier for two of them
uint32_t motionsOf(const Guest &g, uint32_t f) { return g.word(g.word(f + 0xA4u) + 0x74u); }
uint32_t setOf(const Guest &g, uint32_t f) { return g.word(g.word(f + kBody) + kAttackSet); }
void lend(const Guest &g, uint32_t me, uint32_t who)            // once a picture for each of ours
{
    const uint32_t m = motionsOf(g, me), slot = g.get<uint8_t>(g.word(me + kMind) + 0x28u); if (m == 0u || slot > 7u) return; const uint32_t archive = (g.word(m + 0x10u + 16u * slot) + 0x3Fu) & ~0x3Fu;
    if (who == 1u) { s_jack = me; s_jackArchive = archive; s_jackSet = setOf(g, me); return; }
    if (!borrows(who)) return;
    Lend *l = nullptr; for (Lend &x : s_lends) if (x.who == who) l = &x; for (Lend &x : s_lends) if (!l && (x.who == 0u || g.person(x.fighter) != x.who)) l = &x;
    if (l) *l = {who, me, archive, m, setOf(g, me)}; g_lending = true;
}

// Healing and support, L3. The game has three ways to begin them: method 110 for the moves 0..9, 111 for the big spell, 112 for those of kind 6 and 7; the first two are told whom they are for.
struct Aim { uint32_t me, whom, enemy; float since; bool cure, light = false; }; Aim s_aim{};       // light: a prayer, whose light goes to where the target stands; it is the friend for all that time
void aim(const Guest &g, uint32_t me, uint32_t whom) { const uint32_t body = g.word(me + kBody); if (g.method(body, kTarget) != whom) g.call(g.methodAt(body, kSetTarget), body, whom); }
void keepAim(const Guest &g, uint32_t me, float step)
{
    if (s_aim.me != me) return; s_aim.since += step; const uint32_t mind = g.word(me + kMind);
    const bool done = (s_aim.since > 20.0f && (g.method(mind, kCanAttack) & 0xFFu) == 1u) || (s_aim.since > 400.0f && g.get<uint8_t>(mind + kSpellPhase) == 0u) || !g.stands(me);
    if (s_aim.light) if (const uint32_t f = chargeWhom(g, me)) s_aim.whom = f;
    aim(g, me, !done ? s_aim.whom : s_aim.enemy != 0u && g.stands(s_aim.enemy) ? s_aim.enemy : 0u); if (done) s_aim = {};
}
uint32_t friendToHelp(const Guest &g)                          // the one worst off; for a cure somebody who has something to be cured of
{
    if (const uint32_t f = chargeWhom(g, s_aim.me)) return f;   // the player has chosen
    float worst = 9.0f; uint32_t whom = s_aim.me;
    for (const uint32_t f : g.party())
    {
        if (!g.stands(f)) continue; const uint32_t body = g.word(f + kBody), ill = g.method(body, kAilment) & 0xFFu; const int most = (int32_t)g.method(body, kMaxHp);
        float part = most > 0 ? (float)(int32_t)g.method(body, kHp) / most : 1.0f; if (s_aim.cure && ill != 0u) part -= 2.0f;
        if (std::getenv("PS2X_BATTLELOG")) std::fprintf(stderr, "[battle] to help: %x %.2f, condition %x\n", g.person(f), part, ill);
        if (part < worst) { worst = part; whom = f; }
    }
    return whom;
}
int32_t help(const Guest &g, uint32_t me, uint32_t who, int number)
{
    const auto all = helpsOf(who); const auto big = ownHelps(who); auto h = std::find_if(all.begin(), all.end(), [&](const Help &x) { return x.number == number; }); if (h == all.end()) { h = std::find_if(big.begin(), big.end(), [&](const Help &x) { return x.number == number; }); if (h == big.end()) return -1; }
    if (h->effect == 0x17 && h->kind == 3 && h->whom != 1 && number >= kSpellNumber && !spellGathers(who, number - kSpellNumber) && chargeReady(me) != number) { if (!chargeWaits(me) || chargeReady(me) >= 0) chargeWait(g, me, number, true, true); return -1; }
    const uint32_t mind = g.word(me + kMind); const auto run = [&](uint32_t n, uint32_t a1, uint32_t a2) { return (int32_t)g.call(g.methodAt(mind, n), mind, a1, a2); };
    const uint32_t body = g.word(me + kBody), enemy = g.method(body, kTarget); uint32_t whom = enemy;        // the one aimed at
    if (h->whom == 1) whom = me;
    else if (h->whom != 3 && h->kind >= 2) { whom = 0u; aim(g, me, 0u); s_aim = {me, 0u, enemy, 0.0f, h->effect != 0x17}; }      // aiming at nobody, the game asks his brain for the friend (friendToHelp); back to the enemy afterwards (keepAim)
    const bool light = h->effect == 0x17 && h->kind == 7; if (light) { s_aim.cure = false; whom = friendToHelp(g); aim(g, me, whom); s_aim.whom = whom; s_aim.light = true; }
    if (number == 10) spellNone(who);
    const int32_t r = number >= kSpellNumber ? castSpell(g, me, who, number - kSpellNumber, whom) : h->kind >= 6 ? run(kSpecialMove, number == 10 ? 14u : 25u + number, 0u) : number == 10 ? run(kBigSpell, 0u, whom) : run(kAct, (uint32_t)number, whom);
    std::fprintf(stderr, "[battle] %x helps: %d (kind %d) for %x: %d\n", who, number, h->kind, whom ? g.person(whom) : 0u, r); if (r >= 0 && light) chargeLight(me, whom, h->value); if (r >= 0) chargeBegun(g, me, who, number, light || (h->kind == 3 && h->whom != 1)); return r;
}

// Circle for a mage: each press the next of his places. below 0 = not now. A press while he still casts is kept until he is done, for three seconds.
uint32_t s_pressed = 0u, s_blow = 0u; float s_pressedFor = 0.0f, s_blowFor = 0.0f;
// sure: a volty blow, the spell has all its power at once.
int32_t nextInTurn(const Guest &g, uint32_t me, uint32_t who, float sure = 0.0f)
{
    static uint32_t of = 0u, place = 0u; if (of != who) { of = who; place = 0u; } const Combo c = comboOf(who); const uint32_t mind = g.word(me + kMind), enemy = g.method(g.word(me + kBody), kTarget);
    if ((g.method(mind, kCanAttack) & 0xFFu) != 1u || g.get<uint8_t>(mind + kSpellPhase) != 0u) return -1;
    s_pressed = 0u; if (std::getenv("PS2X_BATTLELOG")) std::fprintf(stderr, "[turn] %x place %u of %d %d %d %d %d\n", who, place, c[0], c[1], c[2], c[3], c[4]);
    for (uint32_t k = 0; k < 5u; ++k)
    {
        const int a = c[(place + k) % 5u]; if (a < 0 || (a >= kSpellNumber && !spellReady(who, a - kSpellNumber))) continue;
        if (sure > 0.0f && a < 10) continue;
        if (sure <= 0.0f && a >= kSpellNumber && !spellGathers(who, a - kSpellNumber) && chargeReady(me) != a) { if (!chargeWaits(me) || chargeReady(me) >= 0) chargeWait(g, me, a, false, false); s_pressed = me; return -1; }       // begins at once: charged first
        if (a == 10) spellNone(who);
        const int32_t r = a >= kSpellNumber ? castSpell(g, me, who, a - kSpellNumber, enemy) : (int32_t)g.call(g.methodAt(mind, a == 10 ? kBigSpell : kAct), mind, a == 10 ? 0u : (uint32_t)a, enemy);
        std::fprintf(stderr, "[battle] %x casts %d: %d\n", who, a, r); if (r >= 0) { if (a >= 10) chargeBegun(g, me, who, a, false, sure); place = (place + k + 1u) % 5u; return r; }
    }
    const auto own = ownHelps(who);                             // nothing there yet: the spell of the disc
    if (std::none_of(c.begin(), c.end(), [&](int a) { return a >= kSpellNumber && spellReady(who, a - kSpellNumber); }) && std::any_of(own.begin(), own.end(), [](const Help &h) { return h.number == 10; })) { spellNone(who); return (int32_t)g.call(g.methodAt(mind, kBigSpell), mind, 0u, enemy); }
    return -1;
}
// 399D20 (an attack or a help by number) and 39A620 (the big spell) are about to run for a fighter of ours. true: done here. The computer's mages: where they would cast the spell the disc
// gives them, they cast one of those they have learned, in turn; where they would heal, their best healing.
bool begins(const Guest &g, uint32_t function)
{
    R5900Context *ctx = g.ctx; const uint32_t mind = GPR_U32(ctx, 4), me = g.word(mind + 0xCu); if (me == 0u || (g.word(g.word(me + 0xA4u) + 4u) & 0xFFu) != 0u) return false;
    const uint32_t who = g.person(me); if (who < 2u || who >= 0x131u) return false;
    if (function == 0x399D20u && GPR_S32(ctx, 5) == -3 && g.kind(me) == kByPad) { s_blow = me; s_blowFor = 90.0f; SET_GPR_S32(ctx, 2, -1); return true; }      // Square: below, as soon as they can
    if (!inTurn(who, g.kind(me) == kByPad)) return false;
    { const auto p = companions(); if (std::none_of(p.begin(), p.end(), [&](const Companion &c) { return c.who == who; })) return false; }
    const int a1 = (int32_t)GPR_U32(ctx, 5); if (g.kind(me) == kByPad) { if (function != 0x399D20u || a1 != -1) return false; s_pressed = me; s_pressedFor = 180.0f; SET_GPR_S32(ctx, 2, nextInTurn(g, me, who)); return true; }
    if ((g.method(mind, kCanAttack) & 0xFFu) != 1u || g.get<uint8_t>(mind + kSpellPhase) != 0u) return false;
    if (function == 0x399D20u && (a1 < 0 || a1 > 9)) return false;
    bool heals = false; if (function == 0x399D20u) { const auto own = ownHelps(who); if (const auto h = std::find_if(own.begin(), own.end(), [&](const Help &x) { return x.number == a1; }); h != own.end()) { if (h->kind != 3) return false; heals = true; } }
    const Combo c = comboOf(who, false); std::vector<int> can; if (!heals) for (const int a : c) if (a >= kSpellNumber && spellReady(who, a - kSpellNumber)) can.push_back(a - kSpellNumber);
    if (heals) for (const Known &x : knownSpells(who)) if (x.s->heal && spellReady(who, x.k) && (can.empty() || x.s->power >= knownSpells(who)[0].s->power)) can.assign(1, x.k);
    if (can.empty()) return false;
    static uint32_t turn[0x131] = {}; const int k = can[turn[who]++ % can.size()]; const int32_t r = castSpell(g, me, who, k, GPR_U32(ctx, 6)); std::fprintf(stderr, "[battle] %x by script casts spell %d: %d\n", who, k, r); if (r < 0) return false;
    SET_GPR_S32(ctx, 2, r); return true;
}
}
bool g_lending = false;
bool playerLendHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    const Guest g{ram, ctx, rt}; const uint32_t a0 = GPR_U32(ctx, 4), a1 = GPR_U32(ctx, 5); if (g.word(0x381184u) != 4u) { g_lending = false; return false; }
    if (g_spelling && spellsHook(g, function)) return true;
    const auto lent = [](uint32_t motion) { return motion >= kLentFrom && motion <= kLentTo; };
    for (const Lend &l : s_lends)
    {
        if (l.who == 0u) continue;
        if (function == 0x304DD0u) { if (a0 == l.archive && lent(a1 >> 1)) { SET_GPR_U32(ctx, 4, s_jackArchive); SET_GPR_U32(ctx, 5, a1 - 2u); return false; } }
        else if (function == 0x385180u) { if (a0 == l.set && lent(a1 & 0xFFu)) { SET_GPR_U32(ctx, 4, s_jackSet); SET_GPR_U32(ctx, 5, a1 - 1u); return false; } }
        // 28c880, Motion_Create (motions of the person, which of the eight packs, number)
        else if (a0 == l.motions && a1 < 8u && lent(GPR_U32(ctx, 6)))
        {   // a person's own motions of a fight stand ready made (way 1); this one is made from the archive (way 0)
            const uint32_t at = a0 + 0x10u + 16u * a1, way = at + 0xCu, first = g.word(at); const uint8_t was = g.get<uint8_t>(way); g.put<uint32_t>(at, s_jackArchive); g.put<uint8_t>(way, 0u);
            const uint32_t r = g.call(function, a0, a1, GPR_U32(ctx, 6) - 1u); g.put<uint32_t>(at, first); g.put<uint8_t>(way, was); SET_GPR_S32(ctx, 2, (int32_t)r); return true;
        }
    }
    return false;
}

// The game's thread, before 3A3300 (what the pad does to the fighter it leads, once a frame), 3A15A0 (the same for a script) 3D5A80, 3D5960 (above) and 3D0340 (the fight is over) run.
// true: the function must not run any more.
// The menu while the computer plays everybody. In a fight the lead of the pad looks for Triangle, and nobody has that lead then. So the one the player follows gets the pad
// until the menu opens (at most 3 seconds, a blow has to end first) and for a moment after it: a thing chosen there is an order to him. The fight waits while the menu is open.
static float s_menuFor = 0.0f; static bool s_menuWanted = false, s_menuBack = false;
static void menuStep(const Guest &g, uint32_t me, bool all, bool pad, uint32_t keys, float step)
{
    static bool before = false; const bool down = (keys & 0x1000u) != 0u, fresh = down && !before; before = down; if (!all) { s_menuFor = 0.0f; s_menuWanted = false; return; }
    if (fresh && !pad) { s_menuWanted = s_menuBack = true; s_menuFor = 180.0f; } else if (s_menuFor > 0.0f) s_menuFor -= step;
    if (!s_menuWanted || !pad) return; if (s_menuFor <= 0.0f) { s_menuWanted = false; return; }
    const uint32_t mind = g.word(me + kMind), does = g.method(mind, 12u) & 0xFFu; if ((does != 1u && does != 2u) || (g.call(0x3B4ED0u, g.method(g.word(me + kBody), 21u)) & 0xFFu) == 0u || (g.method(mind, 81u) & 0xFFu) != 0u) return;      // as PadBrain_Update asks: stands or walks, no ailment against it, no link
    s_menuWanted = false; s_menuFor = 20.0f; g.put<uint16_t>(kPad + 0x26u, 0x1000u); std::fprintf(stderr, "[battle] the menu, while the computer plays\n");      // a fresh Triangle for the lead that runs now. The menu changes the thread, so it cannot be asked for from here
}

void playerBattleForget() { s_aim = {}; s_left.clear(); s_blow = s_pressed = 0u; }        // another state has been loaded
bool playerBattleHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    const Guest g{ram, ctx, rt}; if (g.word(0x381184u) != 4u) return false;     // another program lies there
    if (static const char *const s_combo = std::getenv("PS2X_JACKCOMBO"); s_combo != nullptr && function != 0x3D0340u)     // tests: "8,2,5" = these attacks as if chosen in the move menu
    {
        const uint32_t b = GPR_U32(ctx, 4), me = g.word(function >= 0x3D0000u ? b : b + 0xCu);  // a script has its fighter at +0, a brain or a mind at +c
        if (me != 0u && g.person(me) == 1u) if (const uint32_t combo = g.word(g.word(me + kBody) + kAttackSet); combo != 0u)
        { const char *t = s_combo; for (uint32_t k = 0; k < 5u; ++k) { g.put<uint8_t>(combo + 0x10u + k, *t ? (uint8_t)std::strtoul(t, const_cast<char **>(&t), 10) : 0xFFu); if (*t == ',') ++t; } }
    }
    if (function == 0x399D20u || function == 0x39A620u) return begins(g, function);
    if (function == 0x3CF020u) return !voltyBlast(g.person(GPR_U32(ctx, 5)));      // who has no volty blast is not asked for one
    if (function == 0x3D5A80u) return otherMove(g, ctx);
    if (function == 0x3D5960u) return nextHit(g, GPR_U32(ctx, 4));
    const uint32_t globals = g.word(kGlobals), first = g.get<uint16_t>(globals + kFirst), player = g.get<uint16_t>(globals + kPlayer);
    if (function == 0x3A0CF0u)                                  // the brain of the pad is asked whom a help is for; it always says nobody
    {
        if (s_aim.me == 0u || g.word(s_aim.me + kBrain) != GPR_U32(ctx, 4)) return false;
        SET_GPR_U32(ctx, 2, friendToHelp(g)); return true;
    }
    if (function == 0x3D0340u)
    {
        chargeOver(g); s_aim = {}; s_left.clear(); s_blow = 0u; if (first != 0u) { look(g, (uint16_t)player, (uint16_t)first); g.put<uint16_t>(globals + kPlayer, (uint16_t)first); g.put<uint16_t>(globals + kFirst, 0u); std::fprintf(stderr, "[battle] over: %x is the player again\n", first); }
        return false;
    }
    // class of the brain: 15f000 the pad's, 15eef0 the script's; anything else (the empty one, running away, a member of a link) is left alone
    if (!s_left.empty() && g.word(GPR_U32(ctx, 4) + 0xCu) != s_left.front())
    {
        const uint32_t f = s_left.front(); s_left.erase(s_left.begin());
        if (g.kind(f) == kByNothing && g.stands(f)) { byScript(g, f); std::fprintf(stderr, "[battle] %x was left without a lead: %s\n", g.person(f), g.kind(f) == kByScript ? "put right" : "STILL NONE"); }
    }
    const uint32_t brain = GPR_U32(ctx, 4); const bool pad = function == 0x3A3300u; if (g.word(brain) != (pad ? 0x15F000u : 0x15EEF0u)) return false;
    const uint32_t me = g.word(brain + 0xCu), who = g.person(me);
    if ((g.word(g.word(me + 0xA4u) + 4u) & 0xFFu) == 0u && who < 0x131u) { lend(g, me, who); spellsFollow(g, me, who); }
    comboFollows(ram, me, who, pad); const float step = std::clamp(g.get<float>(kStep), 0.1f, 4.0f);
    static float gone = 0.0f;                                        // his script has ended (4, and nothing there): once more from the start, after a second
    if (!pad && who == 1u) { if (g.get<uint8_t>(brain + 0x24u) == 4u && g.word(brain + 0x20u) == 0u && g.stands(me)) { if ((gone += step) >= 60.0f) { gone = 0.0f; byScript(g, me); return true; } } else gone = 0.0f; }
    if (!pad && who == 1u && g.get<uint8_t>(brain + 0x24u) == 2u)   // Jack's script comes from the disc; once it is there (2) it has to be started, which the game does only as a fight begins
    // 3a17a0 (ScriptBrain_Prepare) turns the places in the file into addresses and sets the state to 4 = ready, whatever comes of it; with a file that is no good there is no script afterwards (+20 = 0).
    { g.call(0x3A17A0u, brain); std::fprintf(stderr, "[battle] Jack's script runs (%d)\n", g.get<uint8_t>(brain + 0x24u)); }
    if (static const bool s_log = std::getenv("PS2X_BATTLELOG") != nullptr; s_log)     // health of everybody: the word method 28 gives
    {
        static uint32_t was[0x800] = {}; const uint32_t hp = g.word(g.word(g.word(g.word(me + kBody) + kValues) + kRecord)), k = (who * 7u + (me >> 4)) & 0x7FFu;
        if (hp != was[k] && was[k] != 0u) std::fprintf(stderr, "[battle] hp %x: %u -> %u\n", who, was[k], hp); was[k] = hp;
        // PS2X_TESTHURT=1: everybody of ours begins with a third of his health and the monsters keep all of theirs, to see healing; another number (hex) = only that person
        static const uint32_t s_only = [] { const char *e = std::getenv("PS2X_TESTHURT"); return e ? (uint32_t)std::strtoul(e, nullptr, 16) : 0u; }(); static const bool s_hurt = s_only != 0u; static uint32_t done[8] = {};
        if (s_hurt && who < 0x131u && (s_only == 1u || s_only == who) && std::find(std::begin(done), std::end(done), who) == std::end(done)) { *std::find(std::begin(done), std::end(done), 0u) = who; g.put<uint32_t>(g.word(g.word(g.word(me + kBody) + kValues) + kRecord), hp / 3u); }
        if (s_hurt && who >= 0x131u && hp != 0u) g.put<uint32_t>(g.word(g.word(g.word(me + kBody) + kValues) + kRecord), g.method(g.word(me + kBody), kMaxHp));
    }
    if (static const bool s_log = std::getenv("PS2X_BATTLELOG") != nullptr; s_log && who < 0x131u)      // which attack is begun: number at mind + 0x284, place in the combo at + 0x6c
    {
        // state of the combo: place, next one asked for, window open, stopped; which one would be next
        if (pad) { static uint32_t was = 0u; const uint32_t m = g.word(me + kMind), now = g.word(m + 0x6Cu), next = g.call(0x394270u, m + 0x68u) & 0xFFu; const uint32_t sum = now ^ next << 28; if (sum != was) std::fprintf(stderr, "[combo] %x: place %u asked %u open %u stopped %u, next %x\n", who, now & 255u, now >> 8 & 255u, now >> 16 & 255u, g.get<uint8_t>(m + 0x70u), next); was = sum; }
        static uint32_t was[0x131] = {}; const uint32_t mind = g.word(me + kMind), now = (g.word(mind + kAttackNow) & 0xFFFFu) << 8 | g.get<uint8_t>(mind + kComboHits);
        if (now != was[who]) std::fprintf(stderr, "[battle] %x by %s: attack %d, place %u\n", who, pad ? "pad" : "script", (int16_t)g.word(mind + kAttackNow), now & 0xFFu); was[who] = now;
    }
    if (who != player || (g.word(g.word(me + 0xA4u) + 4u) & 0xFFu) != 0u || (pad && g.word(brain + 0x1Cu) != 0u)) return false;

    // From here on: the one the player follows, once a picture. SELECT held = everybody by script, or not any more. L3 = healing and support.
    static float held = 0.0f; static uint32_t before = 0u; const uint32_t keys = g.get<uint16_t>(kPad), shoulder = g_padHeld.load() & (kL2 | kR2), fresh = shoulder & ~before; before = shoulder;        // the camera hides those two from the game (player_view.cpp)
    const bool down = (keys & kSelect) != 0u;
    constexpr float kHeld = 48.0f;      // 0.8 seconds, so that nobody does it by chance
    int next = 0; static bool used = false; static uint32_t helper = 0u; static int asked = 0, place = 0; static float since = 0.0f, tries = 0.0f; bool all = playerSetting("battle", 0) == 1; menuStep(g, me, all, pad, keys, step); if (s_menuFor > 0.0f && !down) all = false;
    if (down) { const bool was = held >= kHeld; held += step; if (!was && held >= kHeld && !used) { all = !all; playerChangeSetting("battle", all); playerNote(all ? "Auto battle: On" : "Auto battle: Off"); } }
    else
    {
        held = 0.0f; used = false;
    }
    if (fresh && down) used = true;
    static bool pressed = false; const bool help_ = (g_padHeld.load() & kHelp) != 0u; if (help_ && !pressed && pad) { asked = std::min(asked + 1, kHelps); since = 0.0f; } pressed = help_;
    if (playerSetting("camera", 0) == 0 || down) { if (fresh & kR2) next = 1; else if (fresh & kL2) next = -1; }
    const bool fell = !g.stands(me);
    if (static const bool s_gauge = std::getenv("PS2X_TESTGAUGE") != nullptr; s_gauge) gaugeTake(g, me, -100.0f);      // for tests: the volty gauge is always full
    keepAim(g, me, step);
    if (chargeStep(g, me, who, pad, step)) return true;
    if (pad && ((chargeWaits(me) && chargeReady(me) < 0) || g.get<uint8_t>(g.word(me + kMind) + kSpellPhase) != 0u)) { if (s_pressed == me) s_pressedFor = 180.0f; }       // Circle during a long spell, also one the computer began, counts for what comes after it
    if (s_blow != 0u)
    {
        if (s_blow != me || !pad || fell || next != 0 || (s_blowFor -= step) < 0.0f) s_blow = 0u;
        else if ((g.method(g.word(me + kMind), kCanAttack) & 0xFFu) == 1u && g.method(g.word(me + kBody), kGauge) >= 10u)
        {
            if (inTurn(who)) { if (nextInTurn(g, me, who, 1.0f) >= 0) { s_blow = 0u; gaugeTake(g, me, 10.0f); return true; } }
            else if (voltyBlow(g, me, who)) { s_blow = 0u; return true; }
        }
    }
    if (s_aim.me == me && pad) return true;                    // the brain of the pad would aim at the enemy again at once
    if (helper != who || fell || next != 0) { helper = who; asked = place = 0; } const uint32_t does = g.method(g.word(me + kMind), 12u) & 0xFFu; const bool thrown = (does >= 7u && does <= 11u) || does == 19u;      // guard broken, flies, falls, lies, stands up; flinches
    if (asked > 0 && (thrown || g.get<uint8_t>(g.word(me + kMind) + kSpellPhase) != 0u)) since = 0.0f; else since += step; if (since > 180.0f) { asked = place = 0; since = 0.0f; }       // three seconds without a tap: from the first place again. The end of a spell, also one the computer began, does not count, nor does the time on the ground
    if (asked > 0 && (g.call(g.word(g.word(g.word(me + kMind)) + 8u + 4u * 14u), g.word(me + kMind)) & 0xFFu) == 1u)
    {
        since = 0.0f; const int from = place; const auto all = helpCombo(who); int number = -1; for (int k = 0; k < kHelps && number < 0; ++k) number = all[place++ % kHelps];
        if (number < 0) { asked = 0; playerNote(nameOf(g, who) + " has no healing or support"); }
        else if (help(g, me, who, number) >= 0) { --asked; tries = 0.0f; return true; }
        else if (chargeWaits(me)) { tries = since = 0.0f; place = from; }
        else if ((tries += step) > 60.0f) { --asked; tries = 0.0f; } else place = from;      // refused: once more in the next step, for a second
    }
    if (s_pressed != 0u)
    {
        if (s_pressed != me || !pad || fell || next != 0 || asked > 0 || (s_pressedFor -= step) < 0.0f || !inTurn(who)) s_pressed = 0u;
        else if (nextInTurn(g, me, who) >= 0) return true;
    }
    if (next != 0 || (fell && (first != 0u || all)))
    {
        const std::vector<uint32_t> side = g.party(); size_t at = 0; while (at < side.size() && side[at] != me) ++at;
        for (const bool home : {true, false})                   // who falls gives the pad back to the first player, if that one stands
            for (size_t k = 1; k < side.size(); ++k)
            {
                const uint32_t f = side[(at + (next < 0 ? side.size() - k : k)) % side.size()], p = g.person(f); if (home && (!fell || p != first)) continue;
                // not empty, one of the 304 people, no double, led by a script and standing. Bit 0 of +af: the game's links do not change the brain of such a fighter either.
                if (f == me || p == 0u || p >= 0x131u || (g.word(g.word(f + 0xA4u) + 4u) & 0xFFu) != 0u || (g.get<uint8_t>(f + 0xAFu) & 1u) != 0u || g.kind(f) != kByScript || !g.stands(f)) continue;
                hand(g, me, f, all); return true;
            }
    }
    if (all == pad && !fell) { if (all) byScript(g, me); else byPad(g, me, first == 0u); std::fprintf(stderr, "[battle] %x: %s\n", who, all ? "everybody by script" : "by pad"); if (all && !s_menuBack) playerNote("Auto battle: On. Hold " + symbolOf(kActSelect, symbolsNow()) + " to turn it off"); if (all) s_menuBack = false; return true; }
    return false;
}
