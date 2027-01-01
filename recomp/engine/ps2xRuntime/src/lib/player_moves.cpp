// The companions' attacks, spells, support and ability on the game's own page Status, each in the box where Jack has his. The boxes, their lists and the pictures are the game's; it only opens them for the
// leader. Here they open for a companion, too, filled with what player_attacks.cpp and player_spells.cpp say.
//   Attacks          Cross clears the combo and opens the list of moves. Below the moves stand the spells still to come, dark; with nothing chosen, "End" is "Default": the combo of the disc again.
//   Support          Jack's box "Commands", which companions do not have: what they can do for others. Cross gives a line the next of the three places for L3, or takes it back; Square explains it.
//   Equipped Skill   the list of abilities: their own and those Jack has learned.
// Inside the boxes a move is the number of its line in the list, 0 to 9 (rows()), because the game keeps a move in half a byte and looks its costs up in tables of ten; we hand it small tables of our own.
// Its texts: while one of these boxes writes itself (Writing), the lookup of a line (2eb180) is given the right line, or words of ours.
// Functions named here: radiata-decomp/docs/functions.txt.
#include "runtime/player_guest.h"
#include "runtime/player_attacks.h"
#include "runtime/player_spells.h"
#include "runtime/player_buttons.h"
#include "runtime/player_symbols.h"
#include <algorithm>
#include <cstdlib>
#include <map>
#include <string>

bool playerLetters(uint8_t *ram, const std::string &text, std::string *raw);       // player_texts.cpp
uint32_t playerTextPut(uint8_t *ram, const std::string &bytes);
int playerSetting(const char *name, int otherwise);             // player_menu.cpp
extern uint32_t g_ownLine;                                      // player_attacks.cpp: the next line of text the game looks up

bool g_movesBack = false;                                       // a companion stands in for the leader until the next call of anybody, interrupts too, or a box is being written (playerMovesBack)

namespace
{
constexpr uint32_t kCross = 0x4000u, kL1R1 = 0xC00u, kNone = 0xFu, kEnd = 10u, kLater = 0x80806850u;
constexpr uint32_t kNeeds = kStack + 0x800u, kCosts = kStack + 0x880u;      // our tables: what a move asks for, what it costs (+a)
constexpr uint32_t kBoxClass = 0x162890u, kSupportClass = 0x162660u;
const bool s_log = std::getenv("PS2X_BATTLELOG") != nullptr;
uint16_t s_leader = 0u; bool s_standard = false; uint32_t s_entry = 0u;    // who leads really; "Default" was chosen, in this entry of the menu

uint32_t s_abilities = 0u;                                      // whose abilities are being written, 0 = Jack's

struct Row { int number; const Spell *later; };                 // later: not learned yet
enum Kind { kNothing, kBox, kList, kNote, kListNote, kSupport, kBig };
// Such a function is never run from here (Guest::call): it makes letters, and there the game may switch to another thread. So we note where the stack is when it begins, and it lasts as long as calls come from below.
struct Writing { Kind kind = kNothing; uint32_t who = 0u, stack = 0u, box = 0u; int looked = 0; bool free = false, bare = false; } s_writing;
bool writing(const R5900Context *ctx) { const uint32_t sp = GPR_U32(ctx, 29); return s_writing.kind != kNothing && sp < s_writing.stack && sp + 0x2000u > s_writing.stack; }
uint32_t s_sound = 0u, s_soundBox = 0u;                       // to be made in the next picture

struct Page : Guest
{
    uint32_t shown(uint32_t widget) const { const uint32_t m = word(widget + 0xC8u); if (m == 0u) return 0u; const uint32_t n = method(m, 7u); return call(methodAt(m, 8u), m, n); }
    uint32_t ours(uint32_t widget) const { const uint32_t who = shown(widget); return who > 1u && who < 0x131u && who != leader() ? who : 0u; }      // the companion on the page, else 0
    uint32_t part(uint32_t widget, uint32_t n) const { return call(0x320830u, widget, n); }
    void sound(uint32_t widget, uint32_t n) const { s_sound = n + 1u; s_soundBox = widget; }      // 0 yes, 1 back, 2 refused
};

const std::vector<Row> &rows(uint32_t who)
{
    static std::vector<Row> all; all.clear(); for (const Attack &a : attacksOf(who)) if (all.size() < 10u) all.push_back({a.number, nullptr});
    const auto known = knownSpells(who);
    for (const Spell *s : spellsOf(who)) if (all.size() < 10u && !s->heal && s->level > levelOf(who))
        if (std::none_of(known.begin(), known.end(), [&](const Known &k) { return std::strcmp(k.s->name, s->name) == 0; }) && std::none_of(all.begin(), all.end(), [&](const Row &r) { return r.later && std::strcmp(r.later->name, s->name) == 0; })) all.push_back({-1, s});
    return all;
}
const std::vector<Row> &supports(uint32_t who)
{
    static std::vector<Row> all; all.clear(); for (const Help &h : helpsOf(who)) all.push_back({h.number, nullptr});
    const auto known = knownSpells(who);
    for (const Spell *s : spellsOf(who)) if (s->heal && s->level > levelOf(who))
        if (std::none_of(known.begin(), known.end(), [&](const Known &k) { return std::strcmp(k.s->name, s->name) == 0; }) && std::none_of(all.begin(), all.end(), [&](const Row &r) { return r.later && std::strcmp(r.later->name, s->name) == 0; })) all.push_back({-1, s});
    if (!all.empty()) all.push_back({-2, nullptr});             // "Default"
    if (all.size() > 30u) all.resize(30u); return all;
}
const Spell *spell(uint32_t who, int number) { for (const Known &k : knownSpells(who)) if (k.k == number - kSpellNumber) return k.s; return nullptr; }

// Words in the game's form. The same words stay at the same place, as the game goes on reading them.
struct Words
{
    const Guest &g; std::string b = {}; uint32_t n = 0u, rows = 0u;
    Words &say(const std::string &t) { std::string r; if (playerLetters(g.ram, t, &r)) { b += r; n += (uint32_t)(r.size() / 2u); } return *this; }
    Words &row() { b.append("\n\0", 2); ++rows; return *this; }
    Words &colour(uint32_t c) { b.append("\2\x20", 2); b.append((const char *)&c, 4); return *this; }
    Words &wrapped(const std::string &t, size_t most)
    {
        size_t used = 0; for (size_t p = 0; p < t.size();) { const size_t e = std::min(t.find(' ', p), t.size()), k = e - p; if (used && used + 1u + k > most) { row(); used = 0; } if (used) { say(" "); ++used; } say(t.substr(p, k)); used += k; p = e + 1u; } return *this;
    }
    uint32_t put() const
    {
        std::string s(8, '\0'); std::memcpy(s.data(), &n, 4); s += b + std::string(4, '\0'); static std::map<std::string, uint32_t> kept; if (kept.size() > 400u) kept.clear();
        if (const auto i = kept.find(s); i != kept.end() && std::memcmp(g.ram + i->second, s.data(), s.size()) == 0) return i->second; return kept[s] = playerTextPut(g.ram, s);
    }
};
bool lent(uint32_t who, int number) { const auto own = helpsOf(who); return borrows(who) && !std::any_of(own.begin(), own.end(), [&](const Help &h) { return h.number == number; }); }        // one of Jack's, for the person without any
std::string nameOf(uint32_t who, const Row &r)
{
    if (r.later) return std::string(r.later->name) + (r.later->rank > 1 ? " Lv." + std::to_string(r.later->rank) : "");
    if (r.number >= kSpellNumber) { const Spell *s = spell(who, r.number); return s ? std::string(s->name) + (s->rank > 1 ? " Lv." + std::to_string(s->rank) : "") : "-"; }
    if (lent(who, r.number)) return "Jack's attack " + std::to_string(r.number + 1);
    const char *const n = moveTold(who, r.number).name; return n[0] ? n : r.number == 10 ? "Big spell" : "Move " + std::to_string(r.number + 1);
}
std::string spellTold(const Spell &s)
{
    std::string t = s.heal ? "Heals " + std::to_string(s.power) + "%, " : "Strength " + std::to_string(s.power) + (s.hits > 1 && !std::strstr(s.what, "hit") ? " x" + std::to_string(s.hits) : "") + (std::strcmp(s.element, "None") ? std::string(", ") + s.element : "") + ", ";
    return t + s.what + ".";
}
std::string told(uint32_t who, const Row &r)
{
    if (r.later) return "Learned at level " + std::to_string(r.later->level) + ". " + spellTold(*r.later);
    if (r.number >= kSpellNumber)
    {
        const Spell *s = spell(who, r.number), *next = nullptr; if (!s) return "";
        for (const Spell *x : spellsOf(who)) if (std::strcmp(x->name, s->name) == 0 && x->level > levelOf(who) && (!next || x->level < next->level)) next = x;
        return spellTold(*s) + (next ? " Lv." + std::to_string(next->rank) + " at level " + std::to_string(next->level) + ": " + std::to_string(next->power) + (s->heal ? "%." : ".") : "");
    }
    if (lent(who, r.number)) return "One of Jack's attacks."; std::string t = moveTold(who, r.number).what;
    for (const Help &h : helpsOf(who)) if (h.number == r.number && h.effect == 0x17) t += " Heals " + std::to_string(h.value) + "%.";
    for (const Attack &a : attacksOf(who)) if (a.number == r.number && a.strength > 0 && t.size() < 66u) t = "Strength " + std::to_string(a.strength) + (a.hits > 1 ? ", " + std::to_string(a.hits) + " hits. " : ". ") + t; return t;   
}
// The game's pictures for the kinds of stroke (table 41aab0, made for Jack's forty moves): 0 down, 1 up, 2 low, 3 across, 5 slanting, 7 round, 9 thrust. The disc has none for the others, so it is taken from
// how the disc describes the move. -1: none (powders, tackles, magic).
int stroke(uint32_t who, const Row &r)
{
    if (r.later || r.number < 0 || r.number > 9 || borrows(who)) return -1; const Told is = moveTold(who, r.number); std::string s = std::string(is.name) + " " + is.what; for (char &c : s) c = (char)std::tolower((unsigned char)c);
    for (const char *w : {"throws a", "throws c", "throws p", "throws b", "thrown", "powder", " gas", "bomb", "heaves", "breath", "magic", "tackle", "slingshot", "missile"}) if (s.find(w) != std::string::npos) return -1;
    static const std::pair<const char *, int> kWords[] = {{"spin", 7}, {"whirl", 7}, {"surround", 7}, {"twirl", 7}, {"rotat", 7}, {"tornado", 7}, {"thrust", 9}, {"stab", 9}, {"lunge", 9}, {"pierc", 9}, {"poke", 9}, {"punch", 9}, {"jab", 9}, {"straight", 9}, {"plunge", 0},
        {"upper", 1}, {"upward", 1}, {"launch", 1}, {"into the air", 1}, {"rising", 1}, {"foot", 2}, {"feet", 2}, {"low ", 2}, {"sweep", 3}, {"horizontal", 3}, {"sideways", 3}, {"downward", 0}, {"jump", 0}, {"leap", 0}, {"smash", 0}, {"bash", 0}, {"hammer", 0}, {"overhead", 0}, {"drop", 0},
        {"kick", 2}, {"slash", 5}, {"slice", 5}, {"swing", 5}, {"cut", 5}, {"cleave", 0}, {"sword", 5}, {"axe", 0}, {"blow", 0}, {"strike", 0}};
    for (const auto &[w, n] : kWords) if (s.find(w) != std::string::npos) return n; return -1;
}
int fileLine(int number) { return number == 10 ? 11 : number; }          // of the texts about moves: ten attacks, Volty, the big spell

int slotOf(const std::vector<Row> &all, int number) { for (size_t k = 0; k < all.size(); ++k) if (!all[k].later && all[k].number == number) return (int)k; return -1; }
std::vector<int> compact(const Combo &c) { std::vector<int> r; for (const int a : c) if (a >= 0) r.push_back(a); return r; }

// The box Attacks (MenuStatusMoves_Load 3fcc20): +ec the combo kept, +f1 the one shown, +f6 pale, +104 how many, +10c and +110 CP used and allowed.
void load(const Page &g, uint32_t box, uint32_t who)
{
    const auto &all = rows(who); const Combo combo = comboOf(who); uint32_t n = 0u;
    std::memset(g.ram + ((box + 0xECu) & 0x1FFFFFFu), (int)kNone, 10u); std::memset(g.ram + ((box + 0xF6u) & 0x1FFFFFFu), 0, 5u);
    for (const int a : compact(combo)) if (const int s = slotOf(all, a); s >= 0) { g.put<uint8_t>(box + 0xECu + n, (uint8_t)s); g.put<uint8_t>(box + 0xF1u + n, (uint8_t)s); ++n; }
    for (uint32_t k = 0; k < 10u; ++k)
    {
        const bool there = k < all.size(); g.put<uint8_t>(kCosts + 0xAu + k, there && !all[k].later ? (uint8_t)cpOf(who, all[k].number) : 0xFFu);
    }
    std::memset(g.ram + kNeeds - 0x20u, 0, 0x60u);             // nothing asked for
    g.put<uint32_t>(box + 0xE4u, who); g.put<uint32_t>(box + 0xFCu, 0u); g.put<uint32_t>(box + 0x104u, n); g.put<uint8_t>(box + 0xFBu, (uint8_t)n); g.put<uint16_t>(box + 0x108u, 0u);
    g.put<uint32_t>(box + 0x10Cu, (uint32_t)cpUsed(who, combo)); g.put<uint32_t>(box + 0x110u, (uint32_t)cpLimit(who)); g.put<uint32_t>(box + 0x134u, kNeeds); g.put<uint32_t>(box + 0x138u, kCosts);
    for (uint32_t i = 0; i < 5u; ++i)                           // the lines in the leader's colours
    {
        const uint32_t p = g.part(box, 0x1Cu + i), s = p ? g.call(0x325EC0u, p) : 0u; if (s == 0u) continue;
        for (uint32_t j = 0; j < 4u; ++j) g.call(g.word(g.word(s + 0x2Cu) + 8u + 4u * 5u), s, j, g.word(box + 0x120u + 4u * j)); g.call(0x325E70u, p, g.word(p + 0xCu));
    }
}

void tell(const R5900Context *ctx, Kind k, uint32_t who, uint32_t box = 0u) { s_writing = {k, who, GPR_U32(ctx, 29), box}; g_movesBack = true; }
void collect(const Page &g, uint32_t box, uint32_t who)         // MenuStatusCommands_Collect 3fb2f0
{
    const uint32_t n = (uint32_t)supports(who).size(); std::memset(g.ram + ((box + 0x100u) & 0x1FFFFFFu), 0, 0x7Cu); for (uint32_t k = 0; k < n; ++k) g.put<uint32_t>(box + 0x100u + 4u * k, k + 1u);
    g.put<uint32_t>(box + 0xECu, n); g.put<uint32_t>(box + 0xE8u, 0u); g.put<uint8_t>(box + 0x18Cu, 0u); if (g.get<uint8_t>(box + 0xD8u)) g.put<uint8_t>(box + 0x18Du, 1u);
}

// The combo is kept (MenuStatusMoves_Store 3fd1e0, "End" or Circle at the first place).
// Afterwards the game's own function does the rest: with kind of weapon 0 (load) it leaves Jack's flags alone.
void store(const Page &g, uint32_t box, uint32_t who)
{
    if (s_standard) { s_standard = false; g.put<uint32_t>(s_entry + 0x18u, kEnd); chooseCombo(who, nullptr); load(g, box, who); return; }
    const int n = std::abs(g.get<int>(box + 0x104u)); if (n == 0) return; const auto &all = rows(who); std::vector<int> want;
    for (int k = 0; k < n && k < 5; ++k) if (const uint32_t s = g.get<uint8_t>(box + 0xF1u + (uint32_t)k); s < all.size() && !all[s].later) want.push_back(all[s].number);
    if (!want.empty() && want != compact(comboOf(who))) { Combo c{-1, -1, -1, -1, -1}; std::copy(want.begin(), want.end(), c.begin()); chooseCombo(who, &c); }
    if (s_log) { std::fprintf(stderr, "[moves] %x:", who); for (const int a : want) std::fprintf(stderr, " %d", a); std::fprintf(stderr, ", %d of %d CP\n", cpUsed(who, comboOf(who)), cpLimit(who)); }
    load(g, box, who);
}
void toggle(const Page &g, uint32_t box, uint32_t who, int line)
{
    const auto &all = supports(who); if (line < 0 || line >= (int)all.size() || all[(size_t)line].later) { g.sound(box, 2u); return; } const int number = all[(size_t)line].number;
    if (number == -2) { chooseHelp(who, nullptr); g.sound(box, 0u); return; }
    std::vector<int> has; for (const int a : helpCombo(who)) if (a >= 0) has.push_back(a);
    const auto i = std::find(has.begin(), has.end(), number); if (i != has.end()) has.erase(i); else if (has.size() < (size_t)kHelps) has.push_back(number); else { g.sound(box, 2u); return; }
    std::array<int, kHelps> c; c.fill(-1); std::copy(has.begin(), has.end(), c.begin()); chooseHelp(who, &c); g.sound(box, i != has.end() ? 1u : 0u);
}

// The list of abilities (162520): +110 their numbers, +ec how many. The own one shows the companion's level, a lent one Jack's.
int abilityLevel(const Page &g, uint32_t who, int k)
{
    if (k != abilityOwn(who)) return abilityLearned(k); const uint32_t r = g.record(who); if (g.get<uint8_t>(r + 0x58u) == k) return g.get<uint8_t>(r + 0x59u);
    return std::max(abilityOwnLevel(who), 1);
}
void abilities(const Page &g, uint32_t list, uint32_t who)      // MenuAbilityList_Collect 3fa560
{
    uint32_t n = 0u; for (int k = 1; k <= kAbilities; ++k) if (abilityLevel(g, who, k) > 0 && abilityTold(k).name[0]) g.put<uint8_t>(list + 0x110u + n++, (uint8_t)k); g.put<uint32_t>(list + 0xECu, n);
}

uint32_t words(const Guest &g, uint32_t &line, int place)                   // our line instead of that one; 0 = the game's, perhaps another number (line)
{
    const uint32_t who = s_writing.who; Words w{g}; const auto L3 = [] { return symbolsNow() == kSymbolsKeys ? boundName(kActL3, 0) : std::string("L3"); };
    switch (s_writing.kind)
    {
    case kBox: case kList: case kNote: case kListNote:
    {
        const bool note = s_writing.kind == kNote || s_writing.kind == kListNote; const auto &all = rows(who);
        if (!note && place != 0) return s_writing.kind == kList && line == 0x28u && s_writing.free && attacksChosen(who) ? w.say("Default").put() : 0u;
        const uint32_t row = line / 2u;                         // names and explanations take turns in the text about moves
        if (row == kEnd)
        {
            const int most = cpLimit(who); int next = std::max(levelOf(who), 1); while (next < 99 && cpLimit(who, next) <= most) ++next;
            return w.wrapped(cpLimit(who, next) > most ? "Max CP: " + std::to_string(most) + ". At level " + std::to_string(next) + ": " + std::to_string(cpLimit(who, next)) + "." : "Max CP: " + std::to_string(most) + ".", 24).put();
        }
        if (row >= all.size()) return w.say(" ").put(); const Row &r = all[row];
        if (!r.later && r.number <= 10 && !borrows(who) && !note) { line = 2u * (uint32_t)fileLine(r.number) + (line & 1u); return 0u; }      // the game's own words
        if (!note) return w.say(nameOf(who, r)).put(); const std::string cost = r.later ? "" : "\xE3\x80\x90" "CP" + std::to_string(cpOf(who, r.number)) + "\xE3\x80\x91 ", is = told(who, r);       // the brackets the game has with Jack
        Words both{g}; both.wrapped(cost + is, 24); return both.rows < 4u ? both.put() : w.wrapped(is, 24).put();          // four lines are all there is room for
    }
    case kSupport: case kBig:
    {
        if (s_writing.kind == kSupport && line == 0x29u) return w.say("Support (" + L3() + ")").put(); if (s_writing.kind == kSupport && line == 0x2Bu) return w.say(" ").put();       // "Single", "Party"
        const auto &all = supports(who); if (line == 0u || line > all.size()) return 0u; const Row &r = all[line - 1u];
        if (s_writing.kind == kBig && s_writing.looked++ > 0) return w.wrapped(r.number == -2 ? "Resets to default." : told(who, r), 27).put();
        if (r.number == -2) return w.say("Default").put(); if (s_writing.kind == kBig) return w.say(nameOf(who, r)).put();
        if (r.later) return w.colour(kLater).say(nameOf(who, r) + " (level " + std::to_string(r.later->level) + ")").put();
        const auto c = helpCombo(who); const auto i = std::find(c.begin(), c.end(), r.number); std::string n = (i != c.end() ? std::to_string(i - c.begin() + 1) + " " : "- ") + nameOf(who, r);
        for (const Help &h : helpsOf(who)) if (h.number == r.number && h.effect == 0x17 && h.value > 0) n += " " + std::to_string(h.value) + "%"; return w.say(n).put();
    }
    default: return 0u;
    }
}
}

// A state is written: in its picture of the memory the leader leads, and the box has its own numbers.
void playerMovesKept(uint8_t *copy)
{
    const Guest g{copy, nullptr, nullptr}; if (s_leader != 0u) g.lead(s_leader);
    if (s_writing.kind == kBox) { g.put<uint32_t>(s_writing.box + 0xE4u, s_writing.who); g.put<uint32_t>(s_writing.box + 0x100u, s_writing.who); }
}
void playerMovesForget() { s_leader = 0u; s_writing = {}; s_sound = s_soundBox = 0u; g_movesBack = false; }

// Before the next call, whatever it is.
void playerMovesBack(uint8_t *ram, R5900Context *ctx)
{
    const Guest g{ram, nullptr, nullptr}; if (s_leader != 0u) { g.lead(s_leader); s_leader = 0u; }
    const uint32_t sp = GPR_U32(ctx, 29);
    if (s_writing.kind != kNothing && sp >= s_writing.stack && sp < s_writing.stack + 0x4000u)          // the function that writes is done
    { if (s_writing.kind == kBox) { g.put<uint32_t>(s_writing.box + 0xE4u, s_writing.who); g.put<uint32_t>(s_writing.box + 0x100u, s_writing.who); } s_writing.kind = kNothing; }
    g_movesBack = s_writing.kind != kNothing;
}

// Before a function of these boxes. True: it has been done here (the answer is in v0). "function" can become another one, which then runs instead.
bool playerMovesHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function, uint32_t from)
{
    static const bool on = std::getenv("PS2X_OWNMENUS") != nullptr; if (!on) return false;
    if (function == 0x2EB180u) { if (writing(ctx)) { const Guest g{ram, ctx, rt}; if (s_log) std::fprintf(stderr, "[moves] text %d: line %x, place %d\n", s_writing.kind, GPR_U32(ctx, 5), (int)GPR_U32(ctx, 6)); uint32_t line = GPR_U32(ctx, 5); if (const uint32_t t = words(g, line, (int)GPR_U32(ctx, 6))) g_ownLine = t; else SET_GPR_S32(ctx, 5, (int32_t)line); } return false; }
    const Page g{{ram, ctx, rt}}; const uint32_t a0 = GPR_U32(ctx, 4), a1 = GPR_U32(ctx, 5), buttons = GPR_U32(ctx, 7) & 0xFFFFu; const auto here = [&] { return g.word(0x3FCB40u) == 0x27BDFFD0u && g.word(0x3FC0F8u) == 0x0C0FF478u; };       // else another program lies there
    const auto answer = [&](uint32_t v) { SET_GPR_S32(ctx, 2, (int32_t)v); return true; };
    const auto lead = [&](uint32_t who) { s_leader = (uint16_t)g.leader(); g.lead(who); g_movesBack = true; };
    // Status_Redraw and Status_MakeParts give the box "Commands" to the leader, once a story flag is on: a companion with something for L3 passes for him there.
    if (from == 0x403D10u || from == 0x4041F8u) { if (!here()) return false; const uint32_t who = g.word(a0 + 0x28u) < 4u ? g.word(a0 + 0x18u + 4u * a1) : 0u; return who > 1u && who < 0x131u && who != g.leader() && !supports(who).empty() ? answer(g.leader()) : false; }
    if (function == 0x276FC0u)
    {
        if (from >= 0x3FAB20u && from < 0x3FADF0u)              // MenuAbilityList_WriteLine: three flags for the level of each ability
        { if (s_abilities == 0u || a1 < 0x708u || a1 >= 0x708u + 3u * kAbilities || !here()) return false; const uint32_t k = a1 - 0x708u; return answer((uint32_t)abilityLevel(g, s_abilities, (int)(k / 3u) + 1) >> k % 3u & 1u); }
        return (from == 0x403D30u || from == 0x404218u) && a1 == 0x13Fu && here() && g.ours(GPR_U32(ctx, 16)) ? answer(1u) : false;      // only asked when the lookup above has let them pass
    }
    if (function == 0x3255B0u) { if (writing(ctx) && s_writing.bare) SET_GPR_S32(ctx, 6, 0); s_writing.bare = false; return false; }       // no picture for this move
    if (from == 0x3FC844u) { if (writing(ctx) && s_writing.free) SET_GPR_S32(ctx, 7, -1); return false; }          // "Default" is not dark
    switch (function)
    {
    case 0x3FC2C0u: case 0x3FB420u: case 0x3FCC20u: case 0x3FDBF0u: case 0x3FD8F0u: case 0x3FD1E0u: case 0x3FC3B0u: case 0x3FC0C0u: case 0x3FCBA0u: case 0x402EB0u: case 0x3FCA40u: case 0x3FB2F0u: case 0x3FBCB0u: case 0x3FB4E0u: case 0x3FB170u: case 0x3FBF10u: case 0x3FBC10u:
    case 0x401D70u: case 0x3FA560u: case 0x3FAB20u: case 0x3FA1A0u: break;
    default: return false;
    }
    if (!here()) return false; const uint32_t who = g.ours(a0); if (function == 0x3FAB20u) { s_abilities = who; return false; }
    if (who == 0u) return false;
    if (function == 0x401D70u) { if ((buttons & kCross) && g.word(a1 + 0x18u) == 2u && abilityOwn(who) != 0) lead(who); return false; }
    if (function == 0x3FA560u) { abilities(g, a0, who); return true; }
    if (function == 0x3FA1A0u) { if (abilityLevel(g, who, (int)a1) == 0) return answer(0u); chooseAbility(who, (int)a1); return answer(1u); }       // the record follows in the next round (abilityFollows), and the page is written again
    if (rows(who).empty() && function != 0x3FB2F0u && function != 0x3FBCB0u && function != 0x3FBC10u && function != 0x3FB170u && function != 0x3FBF10u && function != 0x3FB4E0u) return false;
    switch (function)
    {
    case 0x3FCC20u: { load(g, a0, who); const uint32_t panels = g.method(g.word(a0 + 0xC8u), 29u); SET_GPR_S32(ctx, 4, (int32_t)panels); function = g.methodAt(panels, 0u); return false; }       // the game begins with this call; it is all that is left to do
    case 0x3FDBF0u:                                             // it writes everything only for the leader: the box says that it is his until it is written. +100: who was written last; another one's names fade in
        if (g.word(a0 + 0xE4u) != who) return false; g.put<uint32_t>(a0 + 0x100u, g.word(a0 + 0x100u) == who ? g.leader() : 0u); g.put<uint32_t>(a0 + 0xE4u, g.leader()); tell(ctx, kBox, who, a0); return false;
    case 0x3FD8F0u: if (buttons & kCross) lead(who); return false;
    case 0x3FD1E0u: store(g, a0, who); return false;
    case 0x3FC3B0u: tell(ctx, kList, who); s_writing.free = g.word(g.word(a0 + 0xE4u) + 0x10Cu) == 0u && attacksChosen(who); return false;
    case 0x3FC2C0u:                                             // the menu of the list: only lines with something in them, and "End", in a ring
    {
        const uint32_t menu = g.method(g.word(a0 + 0xC8u), 28u); std::vector<uint32_t> e; if (menu == 0u) return false; g.call(0x31FE50u, menu);
        for (uint32_t k = 0; k <= kEnd; ++k) if (k == kEnd || k < rows(who).size()) e.push_back(g.call(0x31FD10u, menu, a0, k + 0x10u, k));
        for (size_t k = 0; k < e.size(); ++k) if (const uint32_t next = e[(k + 1u) % e.size()]; e[k] && next) { g.put<uint32_t>(e[k] + 0xCu, next); g.put<uint32_t>(next + 8u, e[k]); }
        function = 0x31DD00u; return false;
    }
    case 0x3FB420u:
        if (s_sound == 0u || s_soundBox != a0) return false; SET_GPR_S32(ctx, 4, (int32_t)(a0 + 0xD0u)); function = g.methodAt(a0 + 0xD0u, s_sound - 1u); s_sound = 0u; return false;       // the sound instead of this step
    case 0x3FC0C0u:
        if ((buttons & kCross) && g.word(a1 + 0x18u) == kEnd && g.word(g.word(a0 + 0xE4u) + 0x104u) == 0u && attacksChosen(who)) { s_standard = true; s_entry = a1; } return false;
    case 0x3FCBA0u: { const auto &all = rows(who); const int n = a1 < all.size() ? stroke(who, all[a1]) : -1; s_writing.bare = n < 0; return answer((uint32_t)std::max(n, 0)); }
    case 0x402EB0u: { const uint32_t kind = g.word(a0 + 0xD4u); if (kind < 7u || kind > 0xBu) return false; tell(ctx, kNote, who); return false; }
    case 0x3FCA40u: { tell(ctx, kListNote, who); return false; }
    case 0x3FB2F0u: collect(g, a0, who); return true;
    case 0x3FBCB0u: { if (!g.get<uint8_t>(a0 + 0xD8u)) collect(g, a0, who); tell(ctx, kSupport, who); return false; }
    case 0x3FBC10u: { tell(ctx, kSupport, who); return false; }
    case 0x3FB170u: SET_GPR_S32(ctx, 5, 0); return false;       // there is no other half behind L1 and R1
    case 0x3FBF10u: { tell(ctx, kBig, who); return false; }
    case 0x3FB4E0u:
        if (g.word(a0 + 0x180u) != 0u || !g.get<uint8_t>(a0 + 0xD8u) || a1 == 0u) return false; if (buttons & 0xA000u) return false; if (buttons & kL1R1) return true; if (!(buttons & kCross)) return false;
        if ((g.call(0x320360u, a0, ~0u) & 0xFFu) != 0u || g.word(a0 + 0x94u) != g.word(a0 + 0x98u) || g.get<int>(a1 + 0x18u) < 1) return true;
        toggle(g, a0, who, g.get<int>(a1 + 0x18u) - 1 + g.get<int>(a0 + 0xE8u)); tell(ctx, kSupport, who); function = 0x3FBCB0u; return false;
    }
    return false;
}
