// Attacks of the companions, chosen by the player like Jack's (the box Attacks of the game's page Status, player_moves.cpp).
//
// Every fighter has the same set as Jack: attacks 0..9 and a combo of five of them (object at [[fighter + 0x70] + 0x9c], combo at + 0x10, FF = empty).
// Jack's comes from story flags, everybody else's from the disc. What is chosen here is written over it in battle, for people of the party only. It is kept
// in the settings file, so it holds for every saved game. Mages have their spells (player_spells.h) here as well.
// Only what the companion can do now is offered: the moves of the record that fits them at present (some get another weapon in the story), and only as many as the CP of the weapon
// carry, as with Jack. All that holds while the player plays them; the computer keeps the combos of the disc (its mages cast the spells learned, in turn).
// The disc has 0 there for everybody else, so costs and limits are ours (cpOf, cpLimit below).
// The table (player_attacks.inc) is what the disc has, so that the menu can show it outside battle too.
#include "runtime/player_attacks.h"
#include "runtime/player_charge.h"
#include "runtime/player_guest.h"
#include "runtime/player_menu.h"
#include "runtime/player_spells.h"
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>

namespace
{
struct Record { uint32_t who; uint8_t key[3]; int8_t combo[5]; std::vector<Attack> attacks; std::vector<Help> helps; bool borrows; };
const std::vector<Record> &records()
{
    static const std::vector<Record> r = {
#include "player_attacks.inc"
    };
    return r;
}
std::mutex s_lock; std::vector<Companion> s_party;
std::array<std::atomic<uint8_t>, 0x131> s_stage{};           // byte 77 behind the head of the person's record: which weapon and figure they have now, part 1 of the key
template <class T> T get(const uint8_t *ram, uint32_t a) { T v{}; a &= 0x1FFFFFFu; if (a + sizeof(T) <= 0x2000000u) std::memcpy(&v, ram + a, sizeof(T)); return v; }

// The game's own rule: part 0 of the key has to fit, 0 in the others fits everything, an exact one goes first.
const Record *record(uint32_t who, const uint8_t *key)
{
    const Record *best = nullptr; int points = -1;
    for (const Record &r : records())
        if (r.who == who && r.key[0] == key[0] && (r.key[1] == 0u || r.key[1] == key[1]) && (r.key[2] == 0u || r.key[2] == key[2]))
            if (const int p = 2 * (r.key[1] != 0u) + (r.key[2] != 0u); p > points) { points = p; best = &r; }
    return best;
}
const Record *recordNow(uint32_t who)
{
    const uint8_t key[3] = {0u, who < 0x131u && s_stage[who] ? s_stage[who].load() : uint8_t(1u), 0u}; if (const Record *r = record(who, key)) return r;
    for (const Record &r : records()) if (r.who == who) return &r;
    return nullptr;
}
}

struct Named { uint32_t who; uint8_t key[3]; Told moves[12]; };
static const std::vector<Named> &told()
{
    static const std::vector<Named> n = {
#include "player_names.inc"
    };
    return n;
}
Told moveTold(uint32_t who, int number)
{
    Told t{"", ""}; const int k = number == 10 ? 11 : number == 12 ? 10 : number; if (k < 0 || k > 11) return t;
    const int stage = who < 0x131u ? s_stage[who].load() : 0; bool exact = false;             // Ridley's get better in the story
    for (const Named &n : told()) if (n.who == who && n.moves[k].name[0] && !exact) { t = n.moves[k]; exact = n.key[1] != 0u && n.key[1] == stage; }
    return t;
}
Told abilityTold(int ability)
{
    static const Told t[] = {
#include "player_abilities.inc"
    };
    return ability >= 1 && ability <= kAbilities ? t[ability - 1] : Told{"none", ""};
}

std::string personName(const uint8_t *ram, uint32_t who)        // records of 0x370 bytes; 16-bit letters, 28 above ASCII, capitals another 6
{
    std::string r; const uint32_t a = get<uint32_t>(ram, get<uint32_t>(ram, get<uint32_t>(ram, 0x37FE88u) + 0x54u) + 0x20u) + 0x38u + who * 0x370u;
    for (uint32_t k = 0; k < 20u; ++k) { const int c = get<uint16_t>(ram, a + 2u * k) - 28; if (c < 32 || c >= 127) break; r += (char)(c >= 71 && c <= 96 ? c - 6 : c); }
    return r;
}

// The settings: "circle" and "select" with the person's number, 6 bits for each place, 0 = empty, else number + 1. Before there were spells: "attacks" and "support", one hex digit each.
static std::string named(const char *what, uint32_t who) { char t[24]; std::snprintf(t, sizeof t, "%s%x", what, who); return t; }
static bool places(const char *now, const char *once, uint32_t who, int *to, int n)
{
    if (const int v = playerSetting(named(now, who).c_str(), -1); v >= 0) { for (int k = 0; k < n; ++k) to[k] = (v >> (6 * k) & 63) - 1; return true; }
    if (const int v = playerSetting(named(once, who).c_str(), -1); v >= 0) { for (int k = 0; k < n; ++k) { const int d = v >> (4 * k) & 15; to[k] = d < 11 ? d : -1; } return true; }
    return false;
}
static void choosePlaces(const char *now, const char *once, uint32_t who, const int *from, int n)
{
    int v = -1; if (from) { v = 0; for (int k = 0; k < n; ++k) v |= (from[k] + 1) << (6 * k); }
    playerChangeSetting(named(now, who).c_str(), v); if (playerSetting(named(once, who).c_str(), -1) >= 0) playerChangeSetting(named(once, who).c_str(), -1);
}
template <class T> static bool has(const std::vector<T> &all, int number) { return std::any_of(all.begin(), all.end(), [&](const T &a) { return a.number == number; }); }

static std::vector<Attack> ownAttacks(uint32_t who)
{
    std::vector<Attack> all; if (const Record *r = recordNow(who)) all = r->attacks;
    std::sort(all.begin(), all.end(), [](const Attack &a, const Attack &b) { return a.number < b.number; }); return all;
}
// A mage's own moves are in the list of spells too; there they grow with the level.
template <class T> static void withoutSpells(uint32_t who, std::vector<T> &all)
{
    const auto spells = spellsOf(who); if (knownSpells(who).empty()) return;
    all.erase(std::remove_if(all.begin(), all.end(), [&](const T &a) { return std::any_of(spells.begin(), spells.end(), [&](const Spell *s) { return s->donor == who && s->motion == (a.number == 10 ? 14 : 25 + a.number); }); }), all.end());
}
std::vector<Attack> attacksOf(uint32_t who)
{
    auto all = ownAttacks(who); withoutSpells(who, all); for (const Known &x : knownSpells(who)) if (!x.s->heal) all.push_back({kSpellNumber + x.k, x.s->hits, x.s->power, true});
    return all;
}

// CP. Jack's moves cost 1, 1, 2, 2, 3, 3, 3, 4, 4, 4 with each kind of weapon, and his weapons carry 4 (the first shop) to 15 (the best one).
// Everybody else: a move costs by its strength, 1 to 4 for what is as strong as Jack's, 5 and 6 for the few with many hits. The weapon carries what the full combo of the disc costs at the
// level they have when the game begins. From there it grows with their level towards 15, in step with what Jack can be expected to carry: 8 to 10 at level 20, when the shops
// have their second stock.
static int cost(int strength)
{
    if (strength <= 0) return 3;                                // the disc gives no strength (Ridley's Earth Splitter: "deals great damage")
    int n = 1; for (const int most : {80, 110, 150, 200, 300}) n += strength > most; return n;
}
static int cpIn(const Record &r, int number)
{
    static const int jack[10] = {1, 1, 2, 2, 3, 3, 3, 4, 4, 4}; if (r.borrows) return number >= 0 && number < 10 ? jack[number] : 0;
    for (const Attack &a : r.attacks) if (a.number == number) return cost(a.strength); return 0;
}
int cpOf(uint32_t who, int number)
{
    if (number < 0) return 0;
    if (number >= kSpellNumber)                                 // a spell gets stronger with its ranks, but costs what the first one does
    {
        for (const Known &x : knownSpells(who)) if (x.k == number - kSpellNumber) for (const Spell *s : spellsOf(who)) if (std::strcmp(s->name, x.s->name) == 0) return cost(s->power);
        return 0;
    }
    const Record *r = recordNow(who); return r ? cpIn(*r, number) : 0;
}
int cpUsed(uint32_t who, const Combo &c) { int n = 0; for (const int a : c) n += cpOf(who, a); return n; }
static float jackCarries(int level)
{
    static const float at[][2] = {{1.f, 4.f}, {10.f, 6.f}, {20.f, 8.f}, {35.f, 10.f}, {50.f, 11.f}, {70.f, 12.5f}, {99.f, 15.f}};
    for (size_t k = 1; k < std::size(at); ++k) if ((float)level <= at[k][0]) return at[k - 1][1] + (at[k][1] - at[k - 1][1]) * (std::max((float)level, 1.f) - at[k - 1][0]) / (at[k][0] - at[k - 1][0]);
    return 15.f;
}
// All spells learned that do harm; those around himself only if there is nothing else.
static Combo spellsInTurn(uint32_t who, int level = 0)
{
    Combo c{-1, -1, -1, -1, -1}; int n = 0; const auto known = knownSpells(who, level);
    for (const bool around : {false, true}) if (n == 0) for (const Known &x : known) if (!x.s->heal && shield(*x.s) == around && n < 5) c[n++] = kSpellNumber + x.k;
    return c;
}
int cpLimit(uint32_t who, int level)
{
    static const uint8_t begins[0x131] = {
#include "player_levels.inc"
    };
    const int first = who < 0x131u ? std::max<int>(begins[who], 1) : 1; if (level == 0) level = std::max(levelOf(who), first);
    int full = 0; const auto spells = spellsOf(who);
    if (!spells.empty())                                        // a mage: the spells known at the first level
    {
        std::vector<const char *> had; for (const bool around : {false, true}) if (full == 0) for (const Spell *s : spells)
            if (s->level <= first && !s->heal && shield(*s) == around && had.size() < 5u && std::none_of(had.begin(), had.end(), [&](const char *n) { return std::strcmp(n, s->name) == 0; })) { had.push_back(s->name); full += cost(s->power); }
    }
    if (const Record *r = recordNow(who); r && full == 0)
    {
        for (const int a : r->combo) full += cpIn(*r, a);
        if (full == 0) for (const Attack &a : r->attacks) full = full ? std::min(full, cpIn(*r, a.number)) : cpIn(*r, a.number);       // no combo on the disc: the cheapest move
    }
    full = std::max(full, spells.empty() ? 1 : 3); const float then = jackCarries(first); int limit = full;
    if (full < 15 && then < 15.f) limit = std::max(full, (int)((float)full + (float)(15 - full) * (jackCarries(level) - then) / (15.f - then) + 0.5f));
    int learned = 0; const auto known = knownSpells(who, level); for (const int a : spellsInTurn(who, level)) for (const Known &x : known) if (a == kSpellNumber + x.k) for (const Spell *s : spells) if (std::strcmp(s->name, x.s->name) == 0) { learned += cost(s->power); break; }
    return std::max(limit, learned);                            // whoever learns a spell can use it
}
bool attacksChosen(uint32_t who) { int c[5]; return places("circle", "attacks", who, c, 5); }
Combo comboOf(uint32_t who, bool byPad)
{
    Combo c{-1, -1, -1, -1, -1};
    if (byPad && places("circle", "attacks", who, c.data(), 5))          // what is not there now, or too much for the weapon, is passed over but stays in the settings
    {
        const auto can = attacksOf(who); int left = cpLimit(who); for (int &a : c) if (!has(can, a) || cpOf(who, a) > left) a = -1; else left -= cpOf(who, a);
        if (std::any_of(c.begin(), c.end(), [](int a) { return a >= 0; })) return c; c.fill(-1);
    }
    if (const Combo spells = spellsInTurn(who); spells[0] >= 0) return spells;                // a mage: one after the other
    if (const Record *r = recordNow(who)) for (int k = 0; k < 5; ++k) c[k] = r->combo[k];
    if (c[0] < 0) if (const auto a = attacksOf(who); !a.empty()) c[0] = a[0].number;       // casters: nothing on the disc, so nothing would happen
    return c;
}
bool inTurn(uint32_t who, bool byPad) { const Combo c = comboOf(who, byPad); return std::any_of(c.begin(), c.end(), [](int a) { return a >= 10; }); }
std::vector<Help> ownHelps(uint32_t who)
{
    std::vector<Help> all; if (const Record *r = recordNow(who)) for (const Help &h : r->helps) if (!has(all, h.number)) all.push_back(h);
    std::sort(all.begin(), all.end(), [](const Help &a, const Help &b) { return a.number < b.number; }); return all;
}
std::vector<Help> helpsOf(uint32_t who)                         // first what heals, then shields, then the rest
{
    auto own = ownHelps(who); withoutSpells(who, own); std::vector<Help> all; if (has(ownAttacks(who), 10)) own.erase(std::remove_if(own.begin(), own.end(), [](const Help &h) { return h.number == 10; }), own.end());      // that one is his attack
    const auto known = knownSpells(who);     // the disc has Rika's Healing twice, as a move and as a spell: once is enough
    own.erase(std::remove_if(own.begin(), own.end(), [&](const Help &h) { return h.effect == 0x17 && std::any_of(known.begin(), known.end(), [&](const Known &x) { return x.s->heal && x.s->effect == h.effect && x.s->whom == h.whom && x.s->power == h.value; }); }), own.end());
    const auto rest = std::stable_partition(own.begin(), own.end(), [](const Help &h) { return h.effect == 0x17; });
    for (const bool heals : {true, false}) { if (!heals) all.insert(all.end(), own.begin(), rest); for (const Known &x : known) if (x.s->heal == heals && (heals || shield(*x.s))) all.push_back({kSpellNumber + x.k, x.s->kind, x.s->whom, x.s->effect, x.s->heal ? x.s->power : 0, x.s->hits, x.s->power}); }
    all.insert(all.end(), rest, own.end()); return all;
}
bool helpChosen(uint32_t who) { int c[kHelps]; return places("select", "support", who, c, kHelps); }
std::array<int, kHelps> helpCombo(uint32_t who)
{
    std::array<int, kHelps> c; c.fill(-1); const auto all = helpsOf(who);
    if (places("select", "support", who, c.data(), kHelps)) { for (int &a : c) if (!has(all, a)) a = -1; return c; }
    for (int k = 0; k < kHelps && k < (int)all.size(); ++k) c[k] = all[k].number;
    return c;
}
void chooseHelp(uint32_t who, const std::array<int, kHelps> *c) { choosePlaces("select", "support", who, c ? c->data() : nullptr, kHelps); }
bool borrows(uint32_t who) { const Record *r = recordNow(who); return r != nullptr && r->borrows; }
void chooseCombo(uint32_t who, const Combo *c) { choosePlaces("circle", "attacks", who, c ? c->data() : nullptr, 5); }

// The ability is a byte of the person's record (+ 64, its level behind it); fights read it there, and so does the page Status. It goes into the saved game, and so does their own one
// with its level as long as another is chosen (setting "ability"). After some fights together Jack learns what a companion has: while that is counted up they have their own.
// One can lend them only what Jack has learned himself, and it works at his level.
//
// Where the own one is kept: the game's variables 96 to 197, ten bits for each person, three in a variable: ability (6), level (3); 0 = the record holds their own. Nothing on the disc
// uses 96 to 246 (player_forge.cpp has 200 to 238). Older saves have zeros there; then it was in the settings, which all saves share ("own", "ownlevel"), and could be lost by another save.
struct Own { int ability = 0, level = 0; };
static const Own kFromStart[0x131] = {
#include "player_own.inc"
};
static uint32_t ownPlace(const uint8_t *ram, uint32_t who) { const uint32_t saved = get<uint32_t>(ram, 0x37F9B4u); return saved < 0x100000u ? 0u : (saved + 0x410u + 4u * (96u + who / 3u)) & 0x1FFFFFFu; }
static Own ownKept(const uint8_t *ram, uint32_t who) { const uint32_t v = get<uint32_t>(ram, ownPlace(ram, who)) >> who % 3u * 10u; return {int(v & 63u), int(v >> 6 & 7u)}; }
static void ownKeep(uint8_t *ram, uint32_t who, const Own &o)
{
    const uint32_t at = ownPlace(ram, who), by = who % 3u * 10u, v = (get<uint32_t>(ram, at) & ~(1023u << by)) | uint32_t(o.ability | o.level << 6) << by; std::memcpy(ram + at, &v, 4);
}
static std::array<std::atomic<int>, 0x131> s_own{}, s_ownLevel{}; static bool s_rest = false; static std::array<std::atomic<int>, kAbilities + 1> s_learned{};
int abilityLearned(int ability) { return ability >= 1 && ability <= kAbilities ? s_learned[ability].load() : 0; }
int abilityChosen(uint32_t who) { const int k = std::clamp(playerSetting(named("ability", who).c_str(), 0), 0, kAbilities); return abilityLearned(k) > 0 ? k : 0; }
static void jackKnows(const uint8_t *ram, uint32_t table)       // three story flags for each ability from 708 on (Ability_Choose, 3fa1a0); the one he uses is written there only when he changes it
{
    const uint32_t flags = get<uint32_t>(ram, 0x37F850u + 0x164u) + 0x10u, jack = table + 0x370u + 0x64u;
    for (int k = 1; k <= kAbilities; ++k)
    {
        int level = 0; for (uint32_t b = 0; b < 3u; ++b) { const uint32_t n = 0x708u + 3u * (uint32_t)(k - 1) + b; level |= (int)(get<uint32_t>(ram, flags + 4u * (n >> 5)) >> (n & 31u) & 1u) << b; }
        if (get<uint8_t>(ram, jack) == k) level = std::max<int>(level, get<uint8_t>(ram, jack + 1u));
        s_learned[k] = std::min(level, 5);
    }
}
int abilityOwn(uint32_t who) { return who < 0x131u ? s_own[who].load() : 0; }
int abilityOwnLevel(uint32_t who) { return who < 0x131u ? s_ownLevel[who].load() : 0; }
void chooseAbility(uint32_t who, int ability) { playerChangeSetting(named("ability", who).c_str(), ability == abilityOwn(who) ? 0 : ability); }
// Which effect belongs to which ability, and its value per level: docs/effects.md of the decompilation.
// What an ability does is an entry in the game's list of effects ([0x37FE88] + 0x60), made when somebody joins and not looked up again: the byte alone only changes the page. So the
// entry is exchanged as the game does it itself (3c5360): f_002e4970 takes away what is of the kind 0xC000, f_002df980 puts in what the byte says.
static uint32_t s_view = 0u, s_shown = 0u; static bool s_redraw = false;
void abilityPage(uint32_t function, uint32_t object) { if (function == 0x404DB0u) { s_view = object; s_redraw = false; s_shown = 0u; } else if (s_redraw) s_shown = object; }
static void abilityWorks(const Guest &g, uint32_t who)
{
    s_redraw = true; const uint32_t list = g.word(g.word(0x37FE88u) + 0x60u); if (list < 0x100000u) return;
    // Effect_End ends one and says -1 when there is none left, hence the loop; 16 only so that it cannot run for ever. Effect_AddAbility then reads the byte. Link_LeaveMember (3c5360) does it in the same order.
    int gone = 0; while (gone < 16 && (int32_t)g.call(0x2E4970u, list, 0xC000u, who, 0u, 0xF000u, ~0u) >= 0) ++gone;
    g.call(0x2DF980u, list, who, 0u); std::fprintf(stderr, "[battle] effect of %x: %d taken away\n", who, gone);
}
static bool abilityFollows(uint8_t *ram, uint32_t who, bool own)     // true: it is another one now
{
    const uint32_t table = get<uint32_t>(ram, get<uint32_t>(ram, get<uint32_t>(ram, 0x37FE88u) + 0x54u) + 0x20u), at = (table + who * 0x370u + 0x64u) & 0x1FFFFFFu; if (table < 0x100000u || get<uint16_t>(ram, at - 0x32u) != who) return false;
    const int is = ram[at], levelIs = ram[at + 1u], wish = abilityChosen(who); if (is == 0 || is > kAbilities || ownPlace(ram, who) == 0u) return false;
    const Own before = ownKept(ram, who); Own mine = before; if (is == mine.ability || mine.ability == 0) mine = {is, levelIs};      // they have their own, and its level is the one in the record
    if (before.ability == 0) if (const Own first = kFromStart[who]; first.ability != 0 && is != first.ability)
    {                                                           // an older save. The game never changes the ability of a companion, so this one is lent: their own is the one from the start
        const int was = playerSetting(named("own", who).c_str(), 0); if (was == first.ability || abilityLearned(is) > 0)      // the level as the settings have it, else the one from the start: it can have been higher, but nobody knows
        { mine = {first.ability, std::clamp(was == first.ability ? playerSetting(named("ownlevel", who).c_str(), first.level) : first.level, first.level, 5)}; std::fprintf(stderr, "[battle] ability of %x in an older save: their own is %s, level %d\n", who, abilityTold(mine.ability).name, mine.level); }
    }
    s_own[who] = mine.ability; s_ownLevel[who] = mine.level; const bool lent = wish > 0 && wish != mine.ability && !own; const int to = lent ? wish : mine.ability, level = lent ? abilityLearned(wish) : mine.level;
    if (const Own keep = lent ? mine : Own{}; keep.ability != before.ability || keep.level != before.level) ownKeep(ram, who, keep);
    if (to == is && level == levelIs) return false;
    ram[at] = (uint8_t)to; ram[at + 1u] = (uint8_t)level; std::fprintf(stderr, "[battle] ability of %x: %s, level %d\n", who, abilityTold(to).name, level); return true;
}
void abilitiesForget() { s_rest = false; s_view = s_shown = 0u; s_redraw = false; }        // another state has been loaded
void abilitiesRest(uint8_t *ram) { if (!s_rest) for (const Companion &c : companions()) abilityFollows(ram, c.who, true); s_rest = true; }

void companionsSeen(const Guest &g)                         // the game's thread, once a round: who is in the party ([0x37f9b4] + 0x834, five places of 4 bytes; the first is Jack's, here the next three)
{
    uint8_t *ram = g.ram; std::vector<Companion> now; const uint32_t globals = get<uint32_t>(ram, 0x37F9B4u);
    if (globals >= 0x100000u && get<uint32_t>(ram, 0x37FE88u) != 0u) for (uint32_t k = 0; k < 3u; ++k) if (const uint32_t who = get<uint16_t>(ram, globals + 0x838u + 4u * k); who > 1u && who < 0x131u) now.push_back({who, {}});
    if (!now.empty()) if (const uint32_t table = get<uint32_t>(ram, get<uint32_t>(ram, get<uint32_t>(ram, 0x37FE88u) + 0x54u) + 0x20u); table >= 0x100000u)
    { jackKnows(ram, table); for (const Companion &c : now) { const uint8_t v = get<uint8_t>(ram, table + c.who * 0x370u + 0x83u); s_stage[c.who] = v == 0u || (v & 1u) ? v : uint8_t(v - 1u); } }      // odd in a fight too (Fighter_LoadAttacks, 203aec70)
    if (get<uint32_t>(ram, 0x381184u) != 4u) s_rest = false; if (!s_rest) for (const Companion &c : now) if (abilityFollows(ram, c.who, false)) abilityWorks(g, c.who);
    // As MenuStatus_RedrawSoon (403380) orders it. Only while the page belongs to the pause menu that is open now (+c8 = that menu); whom the page shows is not asked.
    if (s_redraw && s_shown != 0u) { if (s_view != 0u && g.word(s_view + 0xC8u) == s_shown) if (g.get<int32_t>(s_view + 0xE8u) < 0) g.put<uint32_t>(s_view + 0xE8u, 2u); s_redraw = false; s_shown = 0u; }
    std::lock_guard<std::mutex> l(s_lock);
    if (now.size() == s_party.size() && std::equal(now.begin(), now.end(), s_party.begin(), [](const Companion &a, const Companion &b) { return a.who == b.who; })) return;
    for (Companion &c : now) c.name = personName(ram, c.who);
    s_party = now;
}
std::vector<Companion> companions() { std::lock_guard<std::mutex> l(s_lock); return s_party; }

// The game's thread, for each fighter of ours in every picture. True: this one fights with the player's choice.
bool comboFollows(uint8_t *ram, uint32_t fighter, uint32_t who, bool byPad)
{
    if (who < 2u || who >= 0x131u) return false;
    { std::lock_guard<std::mutex> l(s_lock); if (std::none_of(s_party.begin(), s_party.end(), [&](const Companion &c) { return c.who == who; })) return false; }
    // 15e378 = the class of a set of attacks; +30 the person it was loaded for, +34 the key it was chosen by.
    const uint32_t set = get<uint32_t>(ram, get<uint32_t>(ram, fighter + 0x70u) + 0x9Cu); if (get<uint32_t>(ram, set) != 0x15E378u || get<uint16_t>(ram, set + 0x30u) != who) return false;
    const uint8_t key[3] = {get<uint8_t>(ram, set + 0x34u), get<uint8_t>(ram, set + 0x35u), get<uint8_t>(ram, set + 0x36u)}; const Record *r = record(who, key); if (r == nullptr) return false;
    uint8_t want[5] = {0xFFu, 0xFFu, 0xFFu, 0xFFu, 0xFFu}; int n = 0; const bool chosen = byPad && attacksChosen(who) && !inTurn(who);
    if (chosen) for (const int a : comboOf(who)) if (std::any_of(r->attacks.begin(), r->attacks.end(), [&](const Attack &b) { return b.number == a && a < 10; })) want[n++] = (uint8_t)a;       // Ridley's attacks change in the story
    const bool own = n > 0; if (!own && (byPad || !r->borrows)) for (const int a : r->combo) if (a >= 0 && a < 10) want[n++] = (uint8_t)a;
    if (n == 0 && byPad && !r->attacks.empty() && r->attacks[0].number < 10) want[0] = (uint8_t)r->attacks[0].number;
    if (std::memcmp(ram + ((set + 0x10u) & 0x1FFFFFFu), want, 5) != 0)
    { std::memcpy(ram + ((set + 0x10u) & 0x1FFFFFFu), want, 5); std::fprintf(stderr, "[battle] attacks of %x: %x %x %x %x %x\n", who, want[0], want[1], want[2], want[3], want[4]); }
    return own;
}

// "CP UP" on the panel with the new values of a level (LevelNotice_Draw 3fb390), in the colour of the values that rose. The panel has no place of its own for it: it is written in the gap before MAX HP (part 3,
// line 14 of the page's texts), in letters a little smaller. While the game writes that line again, it is given ours (g_ownLine, asked by playerTextsHook). The codes: docs/texts.md of the decompilation.
uint32_t g_ownLine = 0u;
void playerLevelNotice(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt)
{
    const Guest g{ram, ctx, rt}; const uint32_t notice = GPR_U32(ctx, 4); g.call(0x3FB390u, notice);
    const uint32_t from = g.word(notice + 0x138u); if (from < 0x100000u || g.get<uint8_t>(notice + 0x145u) == 0u) return;       // the old values are shown first
    const uint32_t fighter = g.word(from), who = fighter ? g.person(fighter) : 0u; const int before = g.get<int>(notice + 0x114u), now = g.get<int>(from + 4u);
    if (who < 2u || who >= 0x131u || now <= before || cpLimit(who, now) <= cpLimit(who, before)) return;
    const uint32_t part = g.call(0x320830u, notice, 3u), sprite = g.word(part + 0xCu), style = g.call(0x320F20u, notice, 0u), at = kStack + 0x700u; if (sprite == 0u) return;
    std::vector<uint16_t> t; const auto letter = [&](char c) { t.push_back(c == ' ' ? 1u : (uint16_t)(c + 0x22)); }; const auto code = [&](uint32_t n, uint32_t kind, uint16_t a, uint16_t b) { t.push_back((uint16_t)(n | (0x20u | kind) << 8)); t.push_back(a); t.push_back(b); };
    const auto colour = [&](uint32_t c) { code(2u, 0u, (uint16_t)c, (uint16_t)(c >> 16)); };
    colour(g.word(sprite + 0x30u)); for (const char c : {'M', 'A', 'X', ' ', 'H', 'P'}) letter(c);       // first, because the first letter stands where the part is
    code(4u, 0u, (uint16_t)-52, (uint16_t)-4); code(3u, 1u, 0xC80u, 0xC80u); colour(0x8028416Eu); for (const char c : {'C', 'P', ' ', 'U', 'P'}) letter(c); t.push_back(0u); t.push_back(0u);
    g.put<uint32_t>(at, 9u); g.put<uint32_t>(at + 4u, 0u); std::memcpy(ram + at + 8u, t.data(), 2u * t.size());
    g_ownLine = at; g.call(g.word(g.word(part + 4u) + 8u + 4u * 15u), part, style, 14u, 0x80808080u); g_ownLine = 0u;
    if (std::getenv("PS2X_BATTLELOG")) { std::fprintf(stderr, "[battle] %x: CP UP, %d to %d; places", who, cpLimit(who, before), cpLimit(who, now)); for (const uint32_t k : {3u, 8u, 14u, 15u, 16u}) { const uint32_t sp = g.word(g.call(0x320830u, notice, k) + 0xCu); std::fprintf(stderr, " %u: %d %d", k, g.get<int16_t>(sp + 0x14u), g.get<int16_t>(sp + 0x16u)); } std::fprintf(stderr, "\n"); }
}
