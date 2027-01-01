// Accessories for the companions, in the game's own page Status. The game shows what everybody wears there, but opens the list of things only for the leader. Here the lines with accessories open it for
// companions, too, and the free line under them when they wear fewer than two. The list offers what is the person's own and what the leader has in the bag. A thing put on leaves the bag; Cross on the one
// that is worn takes it off and it goes back. Weapon and armour stay as they are.
// Each person has a list of a hundred things of their own, and a save keeps it for all of them. Something lent carries bit 5 of the entry's last byte (free in the game), so we know whose it is; what is lent
// to somebody who is not in the party can still be taken from them, by the leader or by a companion.
// The game's own functions do the work (effects, values, figure). We only move entries and fill the list before they run: they make objects, and there the game may switch to another thread, which a call
// from here would not survive (Guest::call). The functions named here: radiata-decomp/docs/functions.txt.
#include "runtime/player_guest.h"
#include <cstdlib>

bool g_wornAsLeader = false;                                    // a companion stands in for the leader until the game has asked (playerWornBack)

namespace
{
constexpr uint32_t kWeapon = 1u, kArmour = 2u, kAccessory = 3u, kInUse = 1u, kLoot = 2u, kLent = 0x20u, kEntries = 0x6Eu, kNowhere = 0x7FFFu;
uint32_t s_box = 0u; uint16_t s_leader = 0u;                    // the lines of what is worn on the page of a companion; who leads really

struct Worn : Guest
{
    uint32_t table = 0u;                                        // basic table 5, 28 bytes for each thing
    uint32_t kind(uint32_t item) { if (table == 0u) table = call(0x2AA320u, word(0x37FE40u), 5u); return table ? get<uint8_t>(table + item * 28u + 0x14u) >> 4 : 0u; }
    uint32_t shown(uint32_t box) const                          // the person of the page
    {
        const uint32_t page = word(box + 0xC8u); if (page == 0u) return 0u; const uint32_t n = method(page, 7u); return call(methodAt(page, 8u), page, n);
    }
    bool inParty(uint32_t who) const { for (uint32_t k = 0; k < 5u; ++k) if (get<uint16_t>(saved() + 0x834u + 4u * k) == who) return true; return false; }

    // The things of somebody: f(place, entry), the place counted as the game does (Person_Skill 292a00): ten and a hundred, empty ones left out.
    template <class F> void things(uint32_t who, F f) const
    {
        uint32_t place = 0u; const uint32_t r = record(who);
        for (uint32_t k = 0; k < 110u; ++k) if (const uint32_t e = r + 0x84u + 4u * k; get<uint16_t>(e) != 0u) f(place++, e);
    }
    uint32_t entry(uint32_t who, uint32_t place) const { uint32_t r = 0u; things(who, [&](uint32_t p, uint32_t e) { if (p == place) r = e; }); return r; }
    uint32_t item(uint32_t e) const { return get<uint16_t>(e); }
    uint32_t bits(uint32_t e) const { return get<uint8_t>(e + 3u); }

    // The lines of the page, as MenuStatusWorn_Load (3ff900) makes them: up to two weapons, one armour, up to two accessories. For each its kind and its place.
    struct Line { uint32_t kind, place; };
    std::vector<Line> lines(uint32_t who)
    {
        std::vector<Line> of[4], r; things(who, [&](uint32_t p, uint32_t e) { if (bits(e) & kInUse) if (const uint32_t k = kind(item(e)); k >= 1u && k <= 3u && of[k].size() < (k == kArmour ? 1u : 2u)) of[k].push_back({k, p}); });
        for (const uint32_t k : {kWeapon, kArmour, kAccessory}) r.insert(r.end(), of[k].begin(), of[k].end()); if (r.size() > 4u) r.resize(4u); return r;
    }
    bool ours(uint32_t who, int n)                              // a line with an accessory, or the free one
    {
        const auto l = lines(who); if (n < 0 || n > 3 || n > (int)l.size()) return false; if (n < (int)l.size()) return l[(size_t)n].kind == kAccessory;
        int have = 0; for (const Line &x : l) have += x.kind == kAccessory; return have < 2;
    }

    // One thing goes from one person to another (as Items_Add 292cd0 and Items_RemoveEntry 292bc0 do it). The new place, or -1 when there is no room.
    int give(uint32_t from, uint32_t place, uint32_t to)
    {
        const uint32_t e = entry(from, place), what = e ? item(e) : 0u; if (what == 0u || kind(what) == 0u) return -1; const uint32_t list = record(to) + 0xACu; uint32_t x = 0u;
        const bool single = (get<uint8_t>(table + what * 28u + 0x16u) & 0x10u) != 0u; const uint8_t mark = to == leader() ? 0u : (uint8_t)kLent;
        if (!single) for (uint32_t k = 0; k < 100u && x == 0u; ++k) if (const uint32_t c = list + 4u * k; item(c) == what && bits(c) == mark && get<uint8_t>(c + 2u) < 99u) { x = c; put<uint8_t>(c + 2u, (uint8_t)(get<uint8_t>(c + 2u) + 1u)); }
        for (uint32_t k = 0; k < 100u && x == 0u; ++k) if (const uint32_t c = list + 4u * k; item(c) == 0u) { x = c; put<uint16_t>(c, (uint16_t)what); put<uint8_t>(c + 2u, 1u); put<uint8_t>(c + 3u, mark); }
        if (x == 0u) return -1; int at = -1; things(to, [&](uint32_t p, uint32_t c) { if (c == x) at = (int)p; });
        if (const uint8_t n = get<uint8_t>(e + 2u); n > 1u) { put<uint8_t>(e + 2u, (uint8_t)(n - 1u)); return at; }
        const uint32_t end = record(from) + (e < record(from) + 0xACu ? 0xACu : 0x23Cu);
        for (uint32_t c = e; c + 4u < end; c += 4u) put<uint32_t>(c, word(c + 4u)); put<uint32_t>(end - 4u, 0u); return at;
    }
    // What is lent and no longer worn goes back into the bag; without room there it stays where it is.
    void tidy()
    {
        const uint32_t first = leader();
        for (uint32_t who = 1u; who < 0x131u; ++who) if (who != first)
            for (bool again = true; again;) { again = false; int p = -1; things(who, [&](uint32_t k, uint32_t e) { if ((bits(e) & kLent) && !(bits(e) & kInUse)) p = (int)k; }); if (p >= 0) again = give(who, (uint32_t)p, first) >= 0; }
    }
};

// The list of things for a line (MenuWornList_Collect 3fe850): 16 bytes each from +2ec: item, place, which of the leader's two accessories, whether worn. False: the game fills it.
bool collect(Worn &g, uint32_t list)
{
    const uint32_t who = g.shown(list), first = g.leader(), now = g.word(list + 0x2DCu); const bool leads = who == first; if (who == 0u || who >= 0x131u) return false;
    if (leads && (now ? g.kind(now) : g.word(0x41AA70u + 4u * (g.word(list + 0x2E8u) & 3u))) != kAccessory) return false;
    g.tidy(); std::memset(g.ram + ((list + 0x2ECu) & 0x1FFFFFFu), 0, 0x6E0u); g.put<uint32_t>(list + 0x2E0u, kAccessory); uint32_t n = 0u;
    const auto l = g.lines(who); const uint32_t line = g.word(list + 0x2E8u), old = !leads && line < l.size() ? l[line].place : kNowhere;
    const auto from = [&](uint32_t whose, auto fits)            // somebody else's: person and place in one number
    {
        g.things(whose, [&](uint32_t p, uint32_t e)
        {
            const uint32_t b = g.bits(e); if (n >= kEntries - 1u || !fits(b) || g.kind(g.item(e)) != kAccessory) return; const bool own = whose == who; const uint32_t at = list + 0x2ECu + 16u * n++;
            g.put<uint32_t>(at, g.item(e)); g.put<uint32_t>(at + 4u, own ? p : whose << 16 | p); g.put<uint8_t>(at + 12u, own && (b & kInUse) ? 1u : 0u);
            g.put<uint32_t>(at + 8u, leads ? b >> 7 : p == old ? line - 2u : 99u);       // the game takes off the one whose number is that of the line
        });
    };
    from(who, [&](uint32_t b) { return leads || (b & kInUse) || !(b & kLoot); }); if (!leads) from(first, [](uint32_t b) { return !(b & kInUse); });
    for (uint32_t k = 1u; k < 0x131u; ++k) if (k != who && k != first && !g.inParty(k)) from(k, [](uint32_t b) { return (b & kLent) != 0u; });
    g.put<uint32_t>(list + 0xECu, n); return true;
}

// Cross in the list (MenuWornList_Pressed 3fea00): what comes from somebody else is handed over first; then the game puts it on.
void pressed(Worn &g, uint32_t list, uint32_t where, uint32_t buttons)
{
    const uint32_t box = g.word(list + 0x9CCu), who = g.shown(list); if (!(buttons & 0x4000u) || who == 0u || who >= 0x131u || g.word(list + 0x2E0u) != kAccessory) return;
    if ((g.call(g.word(g.word(box + 4u) + 8u + 4u * 47u), box) & 0xFFu) != 0u || g.call(0x281240u, g.word(0x37FE88u), 0u, 0u, 0xFFFFu) != 0u) return;        // the big view is open, or something is still loading
    const uint32_t count = g.word(list + 0xECu); const int n = g.get<int>(where + 0x18u) - 1 + g.get<int>(list + 0xE8u); if (g.get<int>(where + 0x18u) < 0 || n < 0 || n >= (int)count) return;
    const uint32_t at = list + 0x2ECu + 16u * (uint32_t)n, code = g.word(at + 4u); const bool worn = g.get<uint8_t>(at + 12u) != 0u;
    if (code >> 16) { const int p = g.give(code >> 16, code & 0xFFFFu, who); if (p < 0) g.put<uint8_t>(at + 12u, 1u); else g.put<uint32_t>(at + 4u, (uint32_t)p); }      // no room: refused like something that is worn
    else if (worn && who != g.leader() && g.word(at + 8u) == g.word(list + 0x2E8u) - 2u)
    {                                                           // the one of this line: off. The game finds what to take off in a copy at the end of the list, and nothing to put on
        std::memcpy(g.ram + ((list + 0x2ECu + 16u * count) & 0x1FFFFFFu), g.ram + (at & 0x1FFFFFFu), 16u); g.put<uint32_t>(list + 0xECu, count + 1u);
        g.put<uint32_t>(at, 0u); g.put<uint32_t>(at + 4u, kNowhere); g.put<uint32_t>(at + 8u, 99u); g.put<uint8_t>(at + 12u, 0u);
    }
    if (std::getenv("PS2X_BATTLELOG")) std::fprintf(stderr, "[worn] %u: thing %u from %u, place %x, instead of %u\n", who, g.word(at), code >> 16, g.word(at + 4u), g.word(list + 0x2DCu));
}
}

// The game has asked who leads.
void playerWornBack(uint8_t *ram) { const Guest g{ram, nullptr, nullptr}; g.lead(s_leader); g_wornAsLeader = false; }

void playerWornKept(uint8_t *copy) { if (g_wornAsLeader) Guest{copy, nullptr, nullptr}.lead(s_leader); }        // in the picture of the memory that goes into a state the leader leads
void playerWornForget() { g_wornAsLeader = false; }

// Before a function of the page. True: it has been done here.
bool playerWornHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    Worn g{{ram, ctx, rt}}; if (g.word(0x3FFEB4u) != 0xFFBF0020u || g.word(0x3FFEB8u) != 0x7FB10010u || g.word(0x3FEA04u) != 0xFFBF0080u || g.word(0x3FEA08u) != 0x7FB70070u) return false;      // another program lies there
    const uint32_t a0 = GPR_U32(ctx, 4), a1 = GPR_U32(ctx, 5), a3 = GPR_U32(ctx, 7);
    if (function == 0x3FE850u) { if (!collect(g, a0)) return false; SET_GPR_S32(ctx, 2, 0); return true; }
    if (function == 0x3FEA00u) { pressed(g, a0, a1, a3 & 0xFFFFu); return false; }
    const uint32_t who = g.shown(a0); if (function == 0x3FFEB0u) { if (a1 == 0u) g.tidy(); s_box = who == g.leader() ? 0u : a0; } if (who == g.leader() || who == 0u || who >= 0x131u) return false;
    if (function == 0x3FFEB0u) { if (a1 != g.lines(who).size() || !g.ours(who, (int)a1)) return false; SET_GPR_S32(ctx, 2, 1); return true; }          // the free line can be chosen, too
    const bool opens = function == 0x400210u && (a3 & 0x4000u) && g.word(a0 + 0x118u) == 0u && g.ours(who, g.get<int>(a1 + 0x18u) - 3);
    if (opens || (function == 0x401790u && (a1 == kAccessory || (GPR_U32(ctx, 8) & 0xFFu) == 1u))) { s_leader = (uint16_t)g.leader(); g.lead(who); g_wornAsLeader = true; }      // opens the list; shows what a thing or an ability would change
    return false;
}
