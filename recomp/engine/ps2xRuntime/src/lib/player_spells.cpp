// The spells the 36 mages learn with their level: radiata-decomp/docs/mage-spells.md, table player_spells.inc (made by spells.py).
//
// Every spell is on the disc, but most belong to somebody who is not in the fight. A spell is three things: the motion of the caster, the events that go
// with it (which start the ball, the rain of stones..) and what a hit does. The first two are cut out of the owner's motions, which the game's own store
// [0x37fe40] fetches from the disc when asked; the third comes from the library of attacks, which has everybody. The things a spell starts are fetched
// by the game itself. The pieces are kept in our own memory and laid into the lowest megabyte of the console's, where its system stood; the game leaves
// that empty. They are cast as the attacks 40.. (motions 225..), numbers nobody has, or, for those who have a big spell with the time it takes to
// gather it, in place of that (motion 14). The game looks a motion or a hit up by number in three functions, and there ours are handed out (spellsHook).
#include "runtime/player_spells.h"
#include "runtime/player_attacks.h"
#include "runtime/player_guest.h"
#include "runtime/player_menu.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <map>
#include <mutex>
#include <string>

bool g_spelling = false;

namespace
{
const std::vector<Spell> &table()
{
    static const std::vector<Spell> t = {
#include "player_spells.inc"
    };
    return t;
}
std::mutex s_lock; std::map<uint32_t, int> s_levels;
template <class T> T get(const uint8_t *ram, uint32_t a) { T v{}; a &= 0x1FFFFFFu; if (a + sizeof(T) <= 0x2000000u) std::memcpy(&v, ram + a, sizeof(T)); return v; }

// How it works: the game has no spells to learn, but other people have the motions. A Piece is a motion cut out of its owner's pack plus the
// attack that goes with it, kept in our own memory. For the mages present the pieces are laid into free places of the game's memory
// (kRooms, in the kernel's megabyte, which the game leaves alone), and spellsHook hands them out when the game asks for our numbers.
// kFirstMotion, kFirstAttack: numbers no fighter uses himself. kBig: the motion of the big spell, borrowed for spells that are gathered first.
constexpr uint32_t kFirstMotion = 225u, kFirstAttack = 40u, kBig = 14u, kPack = 0xC01u, kOurs = 0x80000000u;      // kPack: motions in a fight
// At kSignAt: a mark and a checksum of what was laid. A saved state brings its own memory, so when they don't fit all is laid anew.
constexpr uint32_t kSign = 0x4C455053u, kSignAt = 0x14000u, kMade = kSignAt + 0x40u;      // kMade: moving things made so far, 3 mages x 6 spells x 2 ways
struct Room { uint32_t from, to; }; constexpr Room kRooms[] = {{0x14100u, 0x74000u}, {0x84000u, 0x9F000u}, {0xA2000u, 0xFF000u}};

using Key = std::pair<uint32_t, int>;                           // owner, motion
struct Hit { bool there; uint8_t b[0x4C]; };
struct Piece { std::vector<uint8_t> archive; uint8_t attack[0x18]; std::vector<Hit> hits; bool failed = false; };
std::map<Key, Piece> s_pieces;                                  // kept as long as the program runs
struct Laid { int k; const Spell *s; uint32_t archive, attack, count; };
struct Mage { uint32_t who = 0u, fighter = 0u, archive = 0u, motions = 0u, set = 0u; int now = -1; std::vector<Laid> laid; }; Mage s_mages[3];     // now: the spell the big one stands for, -1 = the mage's own
struct Fetch { uint32_t who = 0u; bool asked = false; float since = 0.0f; } s_fetch;

Mage *mage(uint32_t who) { for (Mage &m : s_mages) if (m.who == who && who != 0u) return &m; return nullptr; }
const Laid *laid(const Mage &m, int k) { for (const Laid &l : m.laid) if (l.k == k) return &l; return nullptr; }
bool gathers(uint32_t who) { const auto h = ownHelps(who); return std::any_of(h.begin(), h.end(), [](const Help &x) { return x.number == 10; }); }

// One motion out of an unpacked pack ("Kods": a list of entries): motion m is entry 2m, with what belongs to it in 2m + 1. The length is
// not written anywhere; it ends where the next entry begins. The result is a small pack of its own with this one motion in place 1.
void cutMotion(const Guest &g, uint32_t pack, int motion, Piece &p)
{
    const uint32_t base = (pack + 0x3Fu) & ~0x3Fu, n = g.get<uint16_t>(base + 4u); if (g.word(base) != 0x73646F4Bu || n == 0u || n > 2000u) { p.failed = true; return; }       // "Kods"
    const uint32_t at[2] = {g.call(0x304DD0u, base, 2u * motion), g.call(0x304DD0u, base, 2u * motion + 1u)}; uint32_t end[2] = {~0u, ~0u};
    for (uint32_t k = 0; k < n; ++k) if (const uint32_t a = g.call(0x304DD0u, base, k); a != ~0u) for (int i = 0; i < 2; ++i) if (a > at[i] && a < end[i]) end[i] = a;
    if (at[0] == ~0u) { p.failed = true; return; }
    uint32_t len[2] = {}; for (int i = 0; i < 2; ++i) if (at[i] != ~0u) { len[i] = end[i] == ~0u ? 0x8000u : end[i] - at[i]; if (len[i] > 0x40000u) { p.failed = true; return; } }
    const uint32_t head[8] = {0x73646F4Bu, 6u | 4u << 16, ~0u, ~0u, 0u, at[1] != ~0u ? (len[0] + 15u) / 16u : ~0u, ~0u, ~0u};       // six places of 32 bit, counted in 16 bytes
    p.archive.assign(32u + ((len[0] + 15u) & ~15u) + ((len[1] + 15u) & ~15u), 0u); std::memcpy(p.archive.data(), head, 32u); uint32_t to = 32u;
    for (int i = 0; i < 2; ++i) if (len[i]) { std::memcpy(p.archive.data() + to, g.ram + (at[i] & 0x1FFFFFFu), len[i]); to += (len[i] + 15u) & ~15u; }
}
// The attack for a motion and its hits, out of a loaded set. +1c list, +20 how many, +24 number of the first.
void copyAttack(const Guest &g, uint32_t set, int motion, Piece &p)
{
    const uint32_t first = g.word(set + 0x24u), k = (uint32_t)motion - first, a = (uint32_t)motion >= first && k < g.word(set + 0x20u) ? g.word(g.word(set + 0x1Cu) + 4u * k) : 0u; if (a == 0u) { p.failed = true; return; }
    std::memcpy(p.attack, g.ram + (a & 0x1FFFFFFu), sizeof p.attack); const uint32_t n = std::min(g.word(a + 4u), 16u); p.hits.assign(n, Hit{});
    for (uint32_t i = 0; i < n; ++i) if (const uint32_t h = g.word(g.word(a) + 4u * i)) { p.hits[i].there = true; std::memcpy(p.hits[i].b, g.ram + (h & 0x1FFFFFFu), sizeof p.hits[i].b); }
}
uint32_t attackSet(const Guest &g, uint32_t fighter, uint32_t who)      // f_003846c0, called as f_003aec70 does
{
    const uint32_t key = kStack + 0x500u, about = key + 0x10u, body = g.word(fighter + kBody); for (uint32_t k = 0; k < 8u; ++k) g.put<uint32_t>(key + 4u * k, 0u);
    g.put<uint16_t>(key, (uint16_t)who); g.put<uint8_t>(key + 5u, 1u); g.put<uint32_t>(about, 0x15F880u); g.put<uint32_t>(about + 4u, body + 0x4Cu); g.put<uint32_t>(about + 8u, body + 0x54u);
    return g.call(0x3846C0u, g.word(g.call(0x2B4280u, 0x37F850u, 4u) + 0x20u), key, about);  // AttackSet_Load(battle module's list, key, about); 2b4280 = Module_Find, 4 = battle
}

// One owner after the other: asks the store, takes what is needed once it is there, gives it back.
void fetch(const Guest &g, uint32_t fighter, uint32_t donor, float step)
{
    const uint32_t store = g.word(0x37FE40u); if (s_fetch.who != donor) s_fetch = {donor, false, 0.0f};
    uint32_t pack = g.call(0x2AB940u, store, donor, kPack), unpacked = 0u;  // is it in memory already? 0 = no or not finished
    // 2abb70 = Person_Files: orders it. What is ordered has to be given back (2aba30, PersonFile_Release, below) with the same mark, or it stays in memory for good.
    if (pack == 0u && !s_fetch.asked) { s_fetch.asked = true; const int32_t r = (int32_t)g.call(0x2ABB70u, store, donor, kPack, kOurs); std::fprintf(stderr, "[spells] asked for the motions of %x: %d\n", donor, r); return; }
    const bool late = (s_fetch.since += step) > 600.0f; if (pack == 0u && !late) return;
    if (pack != 0u && (g.word(pack) & 0xFFFFFFu) == 0x5A4C53u)   // "SLZ"
    {
        // 12b730 = SLZ_Block (its size unpacked at +8), 124f50 = new[], 12b480 = SLZ_Unpack, not 0 = done. 80 more than needed, because a pack has to begin at a multiple of 40.
        const uint32_t unpacker = g.word(0x37F1F0u), about = g.call(0x12B730u, unpacker, pack, 0u), size = about ? g.word(about + 8u) : 0u; unpacked = size && size < 0x400000u ? g.call(0x124F50u, size + 0x80u, 0u) : 0u;
        const uint32_t to = (unpacked + 0x3Fu) & ~0x3Fu; if (unpacked && (g.call(0x12B480u, unpacker, pack, to, 0u) & 0xFFu) != 0u) pack = to; else pack = 0u;
    }
    const uint32_t set = attackSet(g, fighter, donor); size_t bytes = 0u; std::string took;
    for (const Spell &s : table()) if (s.donor == donor && s_pieces.find({donor, s.motion}) == s_pieces.end())
    {
        Piece p; if (pack != 0u) cutMotion(g, pack, s.motion, p); else p.failed = true;
        if (set != 0u) copyAttack(g, set, s.motion, p); else p.failed = true;
        bytes += p.archive.size(); took += std::string(" ") + s.name + (p.failed ? " (FAILED)" : ""); s_pieces[{donor, s.motion}] = std::move(p);
    }
    if (set != 0u) g.call(0x385550u, set);  // one user less; the last one frees the set
    if (unpacked != 0u) g.call(0x125030u, unpacked);  // delete
    if (s_fetch.asked) g.call(0x2ABA30u, store, donor, kPack, kOurs);
    std::fprintf(stderr, "[spells] from %x:%s, %zu KB\n", donor, took.c_str(), bytes >> 10); s_fetch = {};
}

uint32_t signature() { uint32_t h = 2166136261u ^ (uint32_t)s_pieces.size(); for (const Mage &m : s_mages) { h = (h ^ m.who) * 16777619u; h = (h ^ m.motions) * 16777619u; if (m.who) for (const Known &x : knownSpells(m.who)) h = (h ^ (uint32_t)(x.s - table().data() + 1)) * 16777619u; } return h; }
void lay(const Guest &g, uint32_t sign)                         // all pieces of those present, new; also after a saved state was loaded
{
    uint32_t at[3]; for (int i = 0; i < 3; ++i) at[i] = kRooms[i].from;
    const auto room = [&](uint32_t n) { n = (n + 0x3Fu) & ~0x3Fu; for (int i = 0; i < 3; ++i) if (at[i] + n <= kRooms[i].to) { const uint32_t a = at[i]; at[i] += n; return a; } return 0u; };
    std::map<Key, uint32_t> there; int n = 0;
    for (Mage &m : s_mages)
    {
        m.laid.clear(); if (m.who == 0u) continue;
        for (const Known &x : knownSpells(m.who))
        {
            const Key key{x.s->donor, x.s->motion}; const auto i = s_pieces.find(key); if (i == s_pieces.end() || i->second.failed) continue; const Piece &p = i->second;
            uint32_t &archive = there[key]; if (archive == 0u) { archive = room((uint32_t)p.archive.size()); if (archive) std::memcpy(g.ram + archive, p.archive.data(), p.archive.size()); }
            const uint32_t count = (uint32_t)p.hits.size(), attack = room(0x20u + 4u * count + 0x50u * count); if (archive == 0u || attack == 0u) { std::fprintf(stderr, "[spells] no room for %s of %x\n", x.s->name, m.who); continue; }
            std::memcpy(g.ram + attack, p.attack, sizeof p.attack); const uint32_t list = attack + 0x20u, first = list + 4u * count; g.put<uint32_t>(attack, list);
            for (uint32_t h = 0; h < count; ++h)
            {
                const uint32_t a = first + 0x50u * h; g.put<uint32_t>(list + 4u * h, p.hits[h].there ? a : 0u); if (!p.hits[h].there) continue;
                std::memcpy(g.ram + a, p.hits[h].b, sizeof p.hits[h].b); g.put<uint32_t>(a + 0x48u, attack);
                if (!x.s->heal) { if (g.get<float>(a + 0x14u) > 0.0f) g.put<float>(a + 0x14u, x.s->power / 100.0f); }
                else for (uint32_t e = 0; e < 4u; ++e) if ((g.word(a + 0x28u + 8u * e) & 0xFFFu) == 0x17u) g.put<uint32_t>(a + 0x2Cu + 8u * e, (uint32_t)x.s->power);       // 17 = gives back so many % of the health
            }
            m.laid.push_back({x.k, x.s, archive, attack, count}); ++n;
        }
    }
    for (uint32_t a = kMade; a < kSignAt + 0x100u; a += 4u) g.put<uint32_t>(a, 0u);
    g.put<uint32_t>(kSignAt, kSign); g.put<uint32_t>(kSignAt + 4u, sign); g_spelling = n > 0;
    std::fprintf(stderr, "[spells] %d ready, %u KB\n", n, (at[0] - kRooms[0].from + at[1] - kRooms[1].from + at[2] - kRooms[2].from) >> 10);
}
}

std::vector<const Spell *> spellsOf(uint32_t who) { std::vector<const Spell *> r; for (const Spell &s : table()) if (s.who == who) r.push_back(&s); return r; }
// The level last seen; 0 = not seen yet. Asked by the window's thread too, hence the lock.
int levelOf(uint32_t who) { std::lock_guard<std::mutex> l(s_lock); const auto i = s_levels.find(who); return i == s_levels.end() ? 0 : i->second; }
// What this person knows at the present level: of each spell only the highest rank. k is the place among the person's different spells
// and stays the same when more are learned.
std::vector<Known> knownSpells(uint32_t who, int level)
{
    // PS2X_TESTSPELLS=<person, hex>,<line of the table>,..: this one knows these, up to six
    static const std::vector<int> s_test = [] { std::vector<int> v; const char *t = std::getenv("PS2X_TESTSPELLS"); for (int base = 16; t && *t; base = 10) { char *e = nullptr; v.push_back((int)std::strtol(t, &e, base)); t = *e == ',' ? e + 1 : nullptr; } return v; }();
    if (!s_test.empty() && who == (uint32_t)s_test[0]) { std::vector<Known> r; for (size_t k = 1; k < s_test.size() && k < 7u; ++k) r.push_back({(int)k - 1, &table()[s_test[k]]}); return r; }
    if (level == 0) level = levelOf(who); std::vector<Known> r; std::vector<const char *> names;
    for (const Spell *s : spellsOf(who))
    {
        int k = 0; while (k < (int)names.size() && std::strcmp(names[k], s->name) != 0) ++k;
        if (k == (int)names.size()) names.push_back(s->name);
        if (s->level > level) continue;
        const auto i = std::find_if(r.begin(), r.end(), [&](const Known &x) { return x.k == k; }); if (i == r.end()) r.push_back({k, s}); else if (s->rank >= i->s->rank) i->s = s;
    }
    return r;
}
// What a new level brought. The game raises the level before its results are on the screen, so this is told when Jack is back in the field, one thing after the other.
extern std::atomic<uint64_t> g_eeVBlanks;                       // Kernel/EeScheduler.cpp
static std::vector<std::string> s_brought; static uint64_t s_toldAt = 0u;
static void levelSeen(uint32_t who, int now)
{
    static const char *const s_test = std::getenv("PS2X_TESTLEVEL"); if (s_test) now = std::atoi(s_test);      // for tests: everybody of ours counts as that level here
    const int before = levelOf(who); if (now == before || now < 1 || now > 100) return;
    { std::lock_guard<std::mutex> l(s_lock); s_levels[who] = now; }
    if (before == 0 || now < before || now - before > 5) return; std::string name; for (const Companion &c : companions()) if (c.who == who) name = c.name;
    for (const Spell *s : spellsOf(who)) if (s->level > before && s->level <= now) s_brought.push_back(name + " has learned " + s->name + " Lv." + std::to_string(s->rank));
}
void spellsSeen(const uint8_t *ram)
{
    if (get<uint32_t>(ram, 0x381184u) != 4u) { g_spelling = false; if (get<uint32_t>(ram, kSignAt) == kSign) std::memset(const_cast<uint8_t *>(ram) + kSignAt, 0, 0x100u); for (Mage &m : s_mages) m = {}; s_fetch = {}; }
    if (get<uint32_t>(ram, 0x381184u) != 3u) s_toldAt = g_eeVBlanks - 90u;                       // the picture comes back a moment after the field is there
    else if (!s_brought.empty() && g_eeVBlanks - s_toldAt > 240u) { playerNote(s_brought.front()); s_brought.erase(s_brought.begin()); s_toldAt = g_eeVBlanks; }
    const uint32_t globals = get<uint32_t>(ram, 0x37F9B4u); if (globals < 0x100000u) return;
    // The records of all people (docs/porting-guide.md, 5) from their +c on, health first: so level and number stand at +25 and +26 here, +31 and +32 there.
    const auto person = [&](uint32_t base, uint32_t who) { return get<uint16_t>(ram, base + (who - 1u) * 0x370u + 0x26u) == who; };
    for (const uint32_t base : {globals + 0x2837Cu, globals + 0x2807Cu})
    {
        if (!person(base, 1u) || !person(base, 2u) || !person(base, 3u)) continue;
        for (const Companion &c : companions()) if (person(base, c.who)) levelSeen(c.who, get<uint8_t>(ram, base + (c.who - 1u) * 0x370u + 0x25u));
        return;
    }
}

// For each mage of ours in a fight, once a round: gets missing pieces, one owner at a time, and lays them when anything has changed.
void spellsFollow(const Guest &g, uint32_t fighter, uint32_t who)
{
    if (spellsOf(who).empty()) return; const auto party = companions(); size_t at = 0; while (at < party.size() && party[at].who != who) ++at; if (at >= 3u || at == party.size()) return;
    const uint32_t motions = g.word(g.word(fighter + 0xA4u) + 0x74u), slot = g.get<uint8_t>(g.word(fighter + kMind) + 0x28u), set = g.word(g.word(fighter + kBody) + kAttackSet); if (motions == 0u || slot > 7u || set == 0u) return;
    Mage &m = s_mages[at]; const int now = m.who == who && m.fighter == fighter ? m.now : -1; m.who = who; m.fighter = fighter; m.motions = motions; m.set = set; m.archive = (g.word(motions + 0x10u + 16u * slot) + 0x3Fu) & ~0x3Fu; m.now = now;
    if (const uint32_t own = g.word(g.word(g.word(fighter + kBody) + kValues) + kRecord); g.get<uint16_t>(own + 0x26u) == who) levelSeen(who, g.get<uint8_t>(own + 0x25u));
    for (const Known &x : knownSpells(who)) if (s_pieces.find({x.s->donor, x.s->motion}) == s_pieces.end())
    { if (s_fetch.who == 0u || s_fetch.who == x.s->donor) fetch(g, fighter, x.s->donor, std::clamp(g.get<float>(0x37F330u), 0.1f, 4.0f)); return; }
    if (const uint32_t sign = signature(); g.word(kSignAt) != kSign || g.word(kSignAt + 4u) != sign || m.laid.empty()) lay(g, sign);      // empty: a state saved in this fight was loaded into a program just started
}
bool spellReady(uint32_t who, int k) { const Mage *m = mage(who); return m && laid(*m, k); }
bool spellGathers(uint32_t who, int k) { for (const Known &x : knownSpells(who)) if (x.k == k) return x.s->motion == (int)kBig && gathers(who); return false; }
void spellNone(uint32_t who) { if (Mage *m = mage(who)) m->now = -1; }

// Lets the mind (methods 110 attack, 111 big spell) cast spell k at whom. -1 = not now, as the game says it.
int32_t castSpell(const Guest &g, uint32_t fighter, uint32_t who, int k, uint32_t whom)
{
    Mage *m = mage(who); const Laid *l = m ? laid(*m, k) : nullptr; if (l == nullptr) return -1; const uint32_t mind = g.word(fighter + kMind);
    if (static const char *const s_near = std::getenv("PS2X_TESTNEAR"); s_near && who == 0x2Fu && whom != 0u && whom != fighter)     // for tests: the caster stands so far from the enemy
    {
        const uint32_t me = g.word(g.word(fighter + 0xA4u) + 0x5Cu) + 0x20u, it = g.word(g.word(whom + 0xA4u) + 0x5Cu) + 0x20u; const float dx = g.get<float>(me) - g.get<float>(it), dz = g.get<float>(me + 8u) - g.get<float>(it + 8u), far_ = std::sqrt(dx * dx + dz * dz), to = (float)std::atof(s_near);
        std::fprintf(stderr, "[spells] %s from %.1f away\n", l->s->name, far_); if (to > 0.0f && far_ > to) { g.put<float>(me, g.get<float>(it) + dx * to / far_); g.put<float>(me + 8u, g.get<float>(it + 8u) + dz * to / far_); }
    }
    if (l->s->motion != (int)kBig || !gathers(who)) return (int32_t)g.call(g.methodAt(mind, kAct), mind, kFirstAttack + k, whom);
    if (g.get<uint8_t>(mind + kSpellPhase) != 0u) return -1;          // one is being gathered already
    const int before = m->now; m->now = k; const int32_t r = (int32_t)g.call(g.methodAt(mind, kBigSpell), mind, (uint32_t)l->s->rank, whom); if (r < 0) m->now = before; return r;
}

// Called before 304dd0 (entry of a pack), 385180 (the hit of an attack) and 28c880 (make a motion). For our numbers the first gets other
// arguments and goes on, the others are answered here (true). Everything else passes untouched.
bool spellsHook(const Guest &g, uint32_t function)
{
    R5900Context *ctx = g.ctx; const uint32_t a0 = GPR_U32(ctx, 4), a1 = GPR_U32(ctx, 5), a2 = GPR_U32(ctx, 6);
    for (size_t n = 0; n < 3u; ++n)
    {
        const Mage &m = s_mages[n]; if (m.who == 0u) continue;
        if (a0 != (function == 0x304DD0u ? m.archive : function == 0x385180u ? m.set : m.motions)) continue;
        const uint32_t motion = function == 0x304DD0u ? a1 >> 1 : function == 0x385180u ? a1 & 0xFFu : a2; const int k = motion == kBig ? m.now : motion >= kFirstMotion && motion < kFirstMotion + 6u ? (int)(motion - kFirstMotion) : -1;
        const Laid *l = k >= 0 ? laid(m, k) : nullptr; if (l == nullptr) return false;
        if (function == 0x304DD0u) { SET_GPR_U32(ctx, 4, l->archive); SET_GPR_U32(ctx, 5, 2u | (a1 & 1u)); return false; }
        if (function == 0x385180u)
        {
            uint32_t hit = std::min(a2 & 0xFFu, l->count ? l->count - 1u : 0u), a = g.word(l->attack + 0x20u + 4u * hit); for (uint32_t h = 0; a == 0u && h < l->count; ++h) a = g.word(l->attack + 0x20u + 4u * h);
            if (a == 0u) return false; SET_GPR_S32(ctx, 2, (int32_t)a); return true;
        }
        if (a1 >= 8u) return false;                              // makes the moving thing; once for each spell, later the same again, as the game does with a fighter's own
        const uint32_t made = kMade + 4u * (6u * (uint32_t)n + (uint32_t)k); uint32_t r = g.word(made);
        if (r != 0u) { if ((g.call(0x22AAF0u, r, g.word(a0), g.word(a0 + 4u)) & 0xFFu) == 0u) r = 0u; }  // Motion_ReadHeader connects its curves with the bones of this figure; 0 = it is no motion
        else
        {
            const uint32_t at = a0 + 0x10u + 16u * a1, way = at + 0xCu, first = g.word(at); const uint8_t was = g.get<uint8_t>(way); g.put<uint32_t>(at, l->archive); g.put<uint8_t>(way, 0u);
            r = g.call(function, a0, a1, 1u); g.put<uint32_t>(at, first); g.put<uint8_t>(way, was); g.put<uint32_t>(made, r);
        }
        SET_GPR_S32(ctx, 2, (int32_t)r); return true;
    }
    return false;
}
