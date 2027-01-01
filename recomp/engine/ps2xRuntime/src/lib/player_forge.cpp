// The smiths: Warc in the Survivor Armory (Radiata) and Vladimir, the dwarf of the Triston Armory, who moves to Fort Helencia on the nonhuman side. When Jack has company, their question "Buy, Sell, .."
// has a further answer. It opens the shop's own window with one line for each companion's weapon; buying a line makes that weapon stronger.
// The game gives all weapons of the companions attack 0, so what the smith adds is the weapon's whole value. How often it can be done depends on the person: who hits hard anyway gets few steps
// (forge.py -> player_forge.inc). Every step is worth the same and costs more than the last.
//
// Kept in the game's variables 200 to 238 (nothing on the disc uses 96 to 246), four bits for each person: part of every save. A save without them has zeros there.
// The lines are things 974 to 978, which are empty in the game's tables; they borrow the row of the real weapon and get a name of our own. Functions named here: radiata-decomp/docs/shops.md.
#include "runtime/player_guest.h"
#include <algorithm>
#include <cstdlib>
#include <map>
#include <string>

bool playerLetters(uint8_t *ram, const std::string &text, std::string *raw);       // player_texts.cpp
uint32_t playerTextPut(uint8_t *ram, const std::string &bytes);
void playerHammer(int level, bool last);                        // player_sound.cpp
extern uint32_t g_ownLine;                                      // player_attacks.cpp: the next line of text the game looks up
extern std::map<uint32_t, std::string> g_ownNames; extern uint32_t g_ownNamesVersion;       // player_items.cpp: the game unpacks the table of names for every drawing, so they are put in each time

namespace
{
constexpr uint8_t kSteps[] = {
#include "player_forge.inc"
};
constexpr uint32_t kPeople = 0x131u, kWorth = 12u, kFirst = 974u, kLines = 5u, kLine = 24u, kList = 0x35Cu, kCount = 0xDACu, kThing = 28u, kName = 42u, kCross = 0x4000u, kR1 = 0x800u, kSides = 0x300u;
constexpr uint32_t kPrice[] = {3000u, 6000u, 12000u, 20000u, 32000u, 48000u, 70000u, 100000u, 140000u, 200000u};
uint32_t s_speaker = 0u, s_page = 0u, s_new = 0u;              // who is speaking; the window; whose weapon has just been made stronger
constexpr uint32_t kNote = kStack + 0x740u, kAsks = 1u, kOpen = 2u;      // our answer is on the screen; it was chosen. In the game's memory, so that a saved state knows it

struct Forge : Guest
{
    uint32_t place(uint32_t who) const { return saved() + 0x410u + 4u * (200u + who / 8u); }
    uint32_t most(uint32_t who) const { return who < std::size(kSteps) ? kSteps[who] : 0u; }
    uint32_t step(uint32_t who) const { return who > 1u && who < kPeople && saved() ? std::min(word(place(who)) >> (who % 8u * 4u) & 15u, most(who)) : 0u; }
    void raise(uint32_t who) const { put<uint32_t>(place(who), (word(place(who)) & ~(15u << (who % 8u * 4u))) | (step(who) + 1u) << (who % 8u * 4u)); }
    uint32_t table(uint32_t n) const { return call(0x2AA320u, word(0x37FE40u), n); }
    uint32_t weapon(uint32_t who, uint32_t things) const         // the first weapon in use
    {
        for (uint32_t k = 0; k < 110u; ++k) if (const uint32_t e = record(who) + 0x84u + 4u * k, i = get<uint16_t>(e); i != 0u && i < 1024u && (get<uint8_t>(e + 3u) & 1u) && get<uint8_t>(things + i * kThing + 0x14u) >> 4 == 1u) return i;
        return 0u;
    }
    std::vector<uint32_t> company() const { std::vector<uint32_t> r; for (uint32_t k = 0; k < kLines; ++k) if (const uint32_t p = get<uint16_t>(saved() + 0x834u + 4u * k); p > 1u && p < kPeople && most(p)) r.push_back(p); return r; }
    bool ours(uint32_t page) const { const uint32_t i = get<uint16_t>(page + kList); return word(page + 0x350u) == 8u && word(page + kCount) != 0u && i >= kFirst && i < kFirst + kLines; }
    uint32_t whose(uint32_t page, uint32_t line) const { return line < word(page + kCount) && line < kLines ? word(page + kList + kLine * line + 0x10u) : 0u; }      // where the game keeps the place of the thing
};

// The question of the shop with one more answer before the last: the command "15.4 time n", then n answers, each ended by a zero.
uint32_t question(Forge &g, uint32_t line)
{
    const uint8_t *d = g.ram + (line & 0x1FFFFFFu); const uint32_t who = g.word(line + 4u); if (who > 10u) return 0u; size_t p = 8u + 4u * who, choice = 0, count = 0, at = 0; int ends = 0;
    while (p < 600u && ends < 3)
    {
        const size_t k = d[p] < 16u ? 2u + (d[p + 1] >> 4) * 2u : 2u; const int op = d[p] < 16u ? d[p] : -1, kind = d[p + 1] & 15; if (op == 0 && !choice) return 0u;
        if (op == 15 && kind == 4) { choice = p; if ((d[p + 4] & 0x7F) != 3) return 0u; } else if (op == 15 && kind == 5) count = p; else if (op == 0 && ++ends == 2) at = p + k; p += k;
    }
    std::string word; if (ends != 3 || !playerLetters(g.ram, "Forge", &word)) return 0u; const uint32_t letters = 5u; word.resize(2u * letters); word.append(2, '\0');
    std::string b((const char *)d, p); const auto add = [&](size_t o, uint32_t n) { b[o] = (char)((uint8_t)b[o] + n); }; add(0, letters); if (count) add(count + 4, letters); add(choice + 4, 1u); b.insert(at, word); b.append(4, '\0'); return playerTextPut(g.ram, b);
}

std::string letters(Forge &g, uint32_t from, uint32_t most) { std::string s; for (uint32_t k = 0; k < most && g.get<uint16_t>(from + 2u * k); ++k) s.append((const char *)g.ram + ((from + 2u * k) & 0x1FFFFFFu), 2u); return s; }
std::string text(Forge &g, const std::string &t) { std::string r; playerLetters(g.ram, t, &r); return r; }
// "Blaze Axe" with "+2" behind it, for the table of names. The level is always seen; a long name gives way.
std::string levelName(Forge &g, const std::string &before, uint32_t real, uint32_t step, const std::string &after)
{
    const uint32_t table = g.table(6u); std::string end = (step ? text(g, "+" + std::to_string(step)) : std::string()) + after, r = before + (table ? letters(g, table + real * kName, 20u) : std::string()); const size_t room = kName - 2u - end.size();
    if (r.size() > room) r.resize(room); r += end; r.resize(kName, '\0'); return r;
}
void rename(const std::map<uint32_t, std::string> &all) { if (all != g_ownNames) { g_ownNames = all; ++g_ownNamesVersion; } }

// A line in the game's form, made of pieces: words, new rows and a colour for what has grown.
struct Line
{
    Forge &g; std::string b; uint32_t n = 0u;
    Line &say(const std::string &t) { b += text(g, t); n += (uint32_t)t.size(); return *this; }
    Line &raw(const std::string &t) { b += t; n += (uint32_t)t.size() / 2u; return *this; }
    Line &row() { b.append("\n\0", 2); return *this; }
    Line &colour(uint32_t c) { b.append("\2\x20", 2); b.append((const char *)&c, 4); return *this; }
    uint32_t put() const { std::string s(8, '\0'); std::memcpy(s.data(), &n, 4); return playerTextPut(g.ram, s + b + std::string(4, '\0')); }
};
constexpr uint32_t kGrown = 0x801414C0u;

// The box beside the list: what the next step does, or what the last one has done.
uint32_t about(Forge &g, uint32_t who, uint32_t ink)
{
    const uint32_t step = g.step(who), most = g.most(who), r = g.record(who); const bool fresh = s_new == who, more = step < most; const uint32_t a = fresh ? step - 1u : step, b = fresh || !more ? step : step + 1u;
    const int bare = g.get<int16_t>(r + 0x14u) + g.get<int16_t>(r + 0x16u); const auto num = [](int v) { return std::to_string(v); }; Line l{g}; l.colour(ink);
    if (fresh) l.colour(kGrown).say("Forged to +" + num((int)step) + "!").colour(ink); else if (more) l.say("Next: +" + num((int)b)); else l.say("Finished: +" + num((int)step)); l.row();
    l.say("Weapon: " + num((int)(kWorth * a))); if (b != a) l.say(" > ").colour(kGrown).say(num((int)(kWorth * b))).colour(ink); l.row();
    l.say("Strength: " + num(bare + (int)(kWorth * a))); if (b != a) l.say(" > ").colour(kGrown).say(num(bare + (int)(kWorth * b))).colour(ink); l.row();
    l.say("Upgrades: " + num((int)step) + " of " + num((int)most)); return l.put();
}

// The names of the lines: "Ridley: Blaze Axe+1", with MAX behind it when nothing more can be done.
void names(Forge &g, uint32_t page, uint32_t things)
{
    std::map<uint32_t, std::string> all; (void)things;
    for (uint32_t n = 0; n < g.word(page + kCount) && n < kLines; ++n)
    {
        const uint32_t who = g.whose(page, n), step = g.step(who); all[kFirst + n] = levelName(g, letters(g, g.record(who) + 0x2Cu, 18u) + text(g, ": "), g.weapon(who, things), step, step >= g.most(who) ? text(g, " MAX") : "");
    }
    rename(all);
}

// The list of the window (Shop_FillList 2fa840): 24 bytes a line: thing, price, how many one can take, the number shown behind it (how often it was done), and the person.
bool fill(Forge &g, uint32_t page)
{
    const uint32_t things = g.table(5u), money = g.word(g.record(g.word(page + 0x2D0u)) + 0x5Cu); if (!things) return false; const auto all = g.company(); if (all.empty()) return false;
    std::memset(g.ram + ((page + kList) & 0x1FFFFFFu), 0, 0xA50u); uint32_t n = 0u;
    for (const uint32_t who : all)
    {
        const uint32_t real = g.weapon(who, things); if (real == 0u) continue; const uint32_t step = g.step(who), line = page + kList + kLine * n, thing = kFirst + n++; const bool done = step >= g.most(who); const uint32_t price = done ? 0u : kPrice[step];
        std::memcpy(g.ram + ((things + thing * kThing) & 0x1FFFFFFu), g.ram + ((things + real * kThing) & 0x1FFFFFFu), kThing); g.put<uint32_t>(things + thing * kThing + 0xCu, price); g.put<uint32_t>(things + thing * kThing + 0x10u, 0u);
        g.put<uint16_t>(line, (uint16_t)thing); g.put<uint8_t>(line + 2u, 1u); g.put<uint32_t>(line + 4u, price); g.put<uint32_t>(line + 8u, !done && money >= price ? 1u : 0u); g.put<uint32_t>(line + 0xCu, kWorth * step); g.put<uint32_t>(line + 0x10u, who);
    }
    g.put<uint32_t>(page + kCount, n); g.put<uint32_t>(g.call(g.word(g.word(page + 0xCu) + 8u + 4u * 23u), page) + 0x18u, n); names(g, page, things); return true;
}
}

// Before functions of the shop, the messages and the values. True: it has been done here. It may name another function to call instead.
bool playerForgeHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function)
{
    Forge g{{ram, ctx, rt}}; const uint32_t a0 = GPR_U32(ctx, 4), a1 = GPR_U32(ctx, 5), a2 = GPR_U32(ctx, 6), a3 = GPR_U32(ctx, 7); static const bool log = std::getenv("PS2X_BATTLELOG") != nullptr;
    switch (function)
    {
    case 0x2EC180u: s_speaker = GPR_U32(ctx, 9) & 0xFFFFu; g.put<uint32_t>(kNote, g.word(kNote) & ~kAsks); return false;                                               // Message_Start: who speaks
    case 0x2C9AE0u:                                             // Cond_Message: the script asks for the answer. Ours is "buy" with another list; the last one has moved down
        if (!(g.word(kNote) & kAsks) || (g.get<uint8_t>(a1) & 1u)) return false;
        { const uint32_t at = g.word(0x37FE80u) + 0x110u, n = g.word(at); g.put<uint32_t>(kNote, n == 3u ? kOpen : 0u); if (n == 3u || n == 4u) g.put<uint32_t>(at, n == 3u ? 1u : 3u); if (log) std::fprintf(stderr, "[forge] answer %u\n", n); } return false;
    case 0x2FA840u:
        if (g.word(a0 + 0x350u) != 8u || !((g.word(kNote) & kOpen) || g.ours(a0)) || !fill(g, a0)) return false; s_page = a0; if (log) std::fprintf(stderr, "[forge] %u lines\n", g.word(a0 + kCount)); return true;
    case 0x2FA1F0u: if (!g.ours(a0)) return false; SET_GPR_S32(ctx, 2, 1); return true;                                              // nothing goes into the bag: there is always room
    case 0x2FA510u:                                             // Shop_Trade
    {
        const uint32_t who = g.ours(a0) ? g.whose(a0, a1) : 0u; if (who == 0u) return false; const uint32_t step = g.step(who), purse = g.record(g.word(a0 + 0x2D0u)) + 0x5Cu; SET_GPR_S32(ctx, 2, 0);
        if (step < g.most(who) && g.word(purse) >= kPrice[step]) { g.put<uint32_t>(purse, g.word(purse) - kPrice[step]); g.raise(who); s_new = who; playerHammer((int)step + 1, step + 1u >= g.most(who)); std::fprintf(stderr, "[forge] %u: step %u of %u for %u\n", who, step + 1u, g.most(who), kPrice[step]); } return true;
    }
    case 0x2FB740u: if (!g_ownNames.empty()) { g_ownNames.clear(); ++g_ownNamesVersion; } g.put<uint32_t>(kNote, 0u); s_page = s_new = 0u; return false;              // Shop_End
    case 0x2F8F00u: return s_new != 0u;                         // Shop_Sound: the hammer instead of the coins
    case 0x323C50u:                                             // PartText_File11, the heads of the list: "Own" is the strength of the weapon here
        if (s_page && a2 == 0x3Cu && g.word(a0 + 0xCu) && g.ours(s_page)) g_ownLine = Line{g}.say("STR").put(); return false;
    case 0x324340u:                                             // PartText_Item(part, owner, thing, 1 = its description)
        if (s_page && a3 == 1u && a2 >= kFirst && a2 < kFirst + kLines && g.word(a0 + 0xCu) && g.ours(s_page)) if (const uint32_t who = g.whose(s_page, a2 - kFirst)) { g_ownLine = about(g, who, g.word(g.word(a0 + 0xCu) + 0x30u)); SET_GPR_S32(ctx, 8, (int32_t)0x80808080u); } return false;      // 80808080: the letters keep their own colours
    case 0x4006F0u:                                             // MenuStatusWorn_Write: the weapon with its level on the page Status
    {
        if (g.word(0x3FFEB4u) != 0xFFBF0020u || g.word(0x3FFEB8u) != 0x7FB10010u) return false; std::map<uint32_t, std::string> all; const uint32_t page = g.word(a0 + 0xC8u), who = page ? g.call(g.methodAt(page, 8u), page, g.method(page, 7u)) : 0u;
        if (const uint32_t step = who < kPeople ? g.step(who) : 0u) if (const uint32_t things = g.table(5u)) if (const uint32_t real = g.weapon(who, things)) all[real] = levelName(g, "", real, step, ""); rename(all); return false;
    }
    case 0x2F9180u: { s_new = 0u; const uint32_t page = g.word(a0 + 0x10Cu), box = g.word(page + 0x304u), who = g.ours(page) ? g.whose(page, a1) : 0u; if (who && box) g.put<uint32_t>(box + 0xECu, who); return false; }      // the values beside the list are those of the line's person
    case 0x2F86A0u:                                             // buttons of the list
    {
        const uint32_t page = g.word(a0 + 0x10Cu); if (!g.ours(page) || a1 == 0u || g.word(a0 + 0x114u) || g.word(a0 + 0x11Cu)) return false; const uint32_t line = g.word(a0 + 0xE8u) + g.word(a1 + 0x18u) - 1u, who = g.whose(page, line); if (who == 0u) return false; if (g_ownNames.empty()) names(g, page, g.table(5u));      // after a saved state was loaded
        uint32_t b = a3 & ~kSides; const bool swap = g.word(page + 0x2FCu) != 0u; g.put<uint32_t>(page + 0x2D4u, swap && (a3 & kR1) ? who : g.word(page + 0x2D0u)); s_page = page;       // +2d4: whose values, but also whose money is counted
        if (g_ownNames.empty()) names(g, page, 0u);              // a state was loaded in which the window is open
        if (g.step(who) >= g.most(who)) b &= ~kCross; SET_GPR_S32(ctx, 7, (int32_t)b); return false;
    }
    case 0x31A320u:                                             // Items_WornValue(.., 1 = weapon, things, thing on trial or -1)
    {
        if (a1 != 1u) return false; const uint32_t who = g.get<uint16_t>(a2 + 0x26u); const bool trial = a3 >= kFirst && a3 < kFirst + kLines; if (who < 2u || who >= kPeople || (!trial && (a3 != ~0u || g.step(who) == 0u))) return false;
        SET_GPR_S32(ctx, 2, (int32_t)(kWorth * std::min(g.step(who) + (trial ? 1u : 0u), g.most(who)))); return true;
    }
    case 0x3BB4C0u:                                             // Stats_Compute(values), in a fight: +90 is the value of the weapon
    {
        if (g.word(0x381184u) != 4u || g.word(0x3BB4C4u) != 0xFFBF0010u) return false; const uint32_t r = g.word(a0 + kRecord); if (r < 0x100000u || g.get<uint8_t>(a0 + 0x69u) != 0u) return false; const uint32_t who = g.get<uint16_t>(r + 0x26u);
        if (const uint32_t n = g.step(who); n && (g.get<uint8_t>(g.record(who) + 0x10u) & 0x10u)) { g.put<int16_t>(a0 + 0x90u, (int16_t)(kWorth * n)); if (log) std::fprintf(stderr, "[forge] %u fights with +%u\n", who, kWorth * n); } return false;      // only while he is a friend
    }
    default: return false;
    }
}

void playerForgeForget() { s_speaker = s_page = s_new = 0u; rename({}); }        // another state has been loaded; a window of ours in it is known by its lines

// A line of text was looked up while a smith speaks: the changed question, or 0.
uint32_t playerForgeLine(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t line)
{
    if ((s_speaker != 112u && s_speaker != 165u) || line < 0x100000u) return 0u; Forge g{{ram, ctx, rt}}; if (g.company().empty()) return 0u; const uint32_t r = question(g, line); if (r) g.put<uint32_t>(kNote, g.word(kNote) | kAsks); return r;
}
