// Own prices, names of things and goods of shops; setting "mods" 1. Read again as soon as a file changes.
//
//     <PS2X_MODS>/<mod>/items.txt         [81 Iron Edge]        the number counts, words behind it are for the reader
//                                         price = 500
//                                         sell = 250
//                                         name = Old Edge        up to 20 letters
//     <PS2X_MODS>/<mod>/shops.txt         [112 Warc]            who sells
//                                         only = 81, 97         nothing but these (or: none)
//                                         remove = 97
//                                         add = 122, 141
//
// Prices and names are in basic tables 5 (28 bytes a thing, price +c, what one gets +10) and 6 (42 bytes, letters as in every text). The game unpacks them when it needs
// them and lets them go again, so they are changed whenever it asks for one (Archive_Get, 2aa320).
// A shop has no list: it shows what the seller carries (radiata-decomp docs/shops.md). While the game makes that list (Shop_FillList, 2fa840) the seller carries our goods, afterwards
// his own again. So nothing of this gets into a saved game, and buying takes nothing from a seller anyway.
#include "runtime/player_guest.h"
#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <optional>
#include <string>

int playerSetting(const char *name, int otherwise);     // player_menu.cpp
void playerNote(const std::string &text);
bool playerLetters(uint8_t *ram, const std::string &text, std::string *raw);       // player_texts.cpp: UTF-8 to the game's letters; false = not yet, or a letter it does not have

namespace
{
namespace fs = std::filesystem;
constexpr uint32_t kFiles = 0x37FE40u, kActors = 0x37FE88u, kThings = 1024u, kPeople = 0x131u, kPlaces = 100u, kNameBytes = 42u, kMostPrice = 42000000u, kMostSell = 20000000u;      // the game multiplies them by 100 (discount) and by 99 (pieces) in 32 bits
struct Thing { std::optional<uint32_t> price, sell; std::string name, mod; };
struct Goods { bool only = false; std::vector<uint32_t> all, less, more; };
std::map<uint32_t, Thing> s_things; std::map<uint32_t, Goods> s_goods; std::string s_seen; uint32_t s_version = 0; bool s_told = false;
struct Table { uint32_t at = 0, version = 0; std::map<uint32_t, std::pair<std::string, std::string>> was; } s_table[2];       // place -> what stood there, what we wrote

std::string trim(const std::string &s) { const size_t a = s.find_first_not_of(" \t\r"), b = s.find_last_not_of(" \t\r"); return a == std::string::npos ? "" : s.substr(a, b - a + 1); }
bool number(const std::string &s, uint32_t most, uint32_t *v)
{ if (s.empty() || s.size() > 9 || s.find_first_not_of("0123456789") != std::string::npos) return false; *v = (uint32_t)std::strtoul(s.c_str(), nullptr, 10); return *v <= most; }
bool numbers(const std::string &s, std::vector<uint32_t> *v)            // "81, 97 Iron Pike, 5": what follows a number is for the reader
{
    if (s == "none") return true;
    for (size_t p = 0, e; p <= s.size(); p = e + 1)
    { e = s.find(',', p); if (e == std::string::npos) e = s.size(); const std::string one = trim(s.substr(p, e - p)); uint32_t n = 0; if (!number(one.substr(0, one.find(' ')), kThings - 1u, &n) || n == 0u) return false; v->push_back(n); }
    return true;
}
bool load(const fs::path &path, const std::string &mod, bool shops, std::vector<std::string> *told)       // false: cannot be read just now
{
    std::ifstream in(path, std::ios::binary); if (!in) return false; std::string s((std::istreambuf_iterator<char>(in)), {}); if (s.rfind("\xEF\xBB\xBF", 0) == 0) s.erase(0, 3); uint32_t at = 0; int row = 0; bool known = false;
    for (size_t p = 0, e; p < s.size(); p = e + 1)
    {
        e = s.find('\n', p); if (e == std::string::npos) e = s.size(); const std::string l = trim(s.substr(p, e - p)); ++row; if (l.empty() || l[0] == '#') continue;
        const auto wrong = [&](const char *what) { told->push_back("Mod " + mod + (shops ? ", shops.txt" : ", items.txt") + ", row " + std::to_string(row) + ": " + what); };
        if (l[0] == '[')
        {
            const std::string in_ = trim(l.substr(1, l.find(']') - 1)); known = l.find(']') != std::string::npos && number(in_.substr(0, in_.find(' ')), (shops ? kPeople : kThings) - 1u, &at) && at > 0u;
            if (!known) wrong("a number is expected in [ ]"); else if (shops) s_goods[at]; else s_things[at].mod = mod; continue;
        }
        const size_t is = l.find('='); if (!known) { wrong("this belongs to no [number]"); continue; } if (is == std::string::npos) { wrong("there is no ="); continue; }
        const std::string what = trim(l.substr(0, is)), v = trim(l.substr(is + 1)); uint32_t n = 0; std::vector<uint32_t> list;
        if (!shops)
        {
            Thing &t = s_things[at];
            if (what == "price" || what == "sell") { if (!number(v, what == "price" ? kMostPrice : kMostSell, &n)) wrong(what == "price" ? "a number up to 42000000 is expected" : "a number up to 20000000 is expected"); else (what == "price" ? t.price : t.sell) = n; }
            else if (what == "name") { if (v.empty()) wrong("an empty name"); else t.name = v; } else wrong("only price, sell and name are known here");
        }
        else if (what != "only" && what != "add" && what != "remove") wrong("only only, add and remove are known here");
        else if (!numbers(v, &list)) wrong("numbers of things are expected, with commas");
        else { Goods &g = s_goods[at]; if (what == "only") { g = {}; g.only = true; g.all = list; } else { auto &to = what == "add" ? g.more : g.less; to.insert(to.end(), list.begin(), list.end()); } }
    }
    return true;
}
void look()                                             // once a second: has a file changed?
{
    using clock = std::chrono::steady_clock; static clock::time_point last; static bool first = true; if (!first && clock::now() - last < std::chrono::seconds(1)) return; first = false; last = clock::now();
    static const char *const folder = std::getenv("PS2X_MODS"); if (!folder || !*folder) return; std::error_code no; std::map<std::u8string, fs::path> mods; std::string seen;
    for (auto &m : fs::directory_iterator(fs::path(folder), no)) if (m.is_directory(no) && m.path().filename().u8string().rfind(u8"off-", 0) != 0) mods[m.path().filename().u8string()] = m.path();
    std::vector<std::pair<std::string, fs::path>> files;
    for (auto &[name, path] : mods) for (const char *f : {"items.txt", "shops.txt"}) if (fs::is_regular_file(path / f, no))       // later folders win
    { files.emplace_back(std::string(name.begin(), name.end()), path / f); seen += files.back().first + "/" + f + " " + std::to_string(fs::file_size(path / f, no)) + " " + std::to_string(fs::last_write_time(path / f, no).time_since_epoch().count()) + "\n"; }
    if (seen == s_seen) return; s_seen = seen; ++s_version; s_told = false; s_things.clear(); s_goods.clear(); std::vector<std::string> told; for (auto &[mod, f] : files) if (!load(f, mod, f.filename() == "shops.txt", &told)) s_seen = "?";      // somebody is writing it: again in a second
    std::fprintf(stderr, "[items] %zu changed things, %zu changed shops\n", s_things.size(), s_goods.size()); for (auto &t : told) std::fprintf(stderr, "[items] %s\n", t.c_str()); if (!told.empty()) playerNote(told.front());
}
void undo(uint8_t *ram, uint32_t n)                     // only if the game still has the table there: else the memory belongs to something else by now
{
    Table &t = s_table[n - 5u]; const Guest g{ram, nullptr, nullptr}; const uint32_t files = g.word(kFiles), at = files ? g.word(files + 0xD8u + 0x20u * n + 0x1Cu) & 0x1FFFFFFu : 0u;
    if (at != 0u && at == t.at) for (auto &[at, b] : t.was) if (std::memcmp(ram + at, b.second.data(), b.second.size()) == 0) std::memcpy(ram + at, b.first.data(), b.first.size());
    t = {};
}
void write(uint8_t *ram, Table &t, uint32_t at, const std::string &b)
{ if (at + b.size() > 0x2000000u) return; t.was[at] = {std::string((const char *)ram + at, b.size()), b}; std::memcpy(ram + at, b.data(), b.size()); }
bool stands(const uint8_t *ram, const Table &t) { return t.was.empty() || std::memcmp(ram + t.was.begin()->first, t.was.begin()->second.second.data(), t.was.begin()->second.second.size()) == 0; }

// Runs a function of the game in place of the call that is being made, on the stack the game is using (Guest::call has one stack only, and this can happen within such a call).
uint32_t here(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    constexpr uint32_t kBack = 0x000FFFE0u; const R5900Context before = *ctx; SET_GPR_S32(ctx, 31, (int32_t)kBack); ctx->pc = function; int steps = 0;
    while (ctx->pc != kBack && ctx->pc != 0u && ++steps < 50000000 && rt->hasFunction(ctx->pc)) rt->lookupFunction(ctx->pc)(ram, ctx, rt);
    if (ctx->pc != kBack) std::fprintf(stderr, "[items] %x did not come back (at %x)\n", function, ctx->pc);
    const uint32_t r = GPR_U32(ctx, 2); *ctx = before; return r;
}
bool s_busy = false;                                    // the game's own function is running for us
}

// savestate.cpp: a save holds the whole memory. Before it is written the game gets its own prices and names back (they are changed again when it next asks for a table);
// after one is loaded nothing of what we knew is true any more.
void playerItemsSave(uint8_t *ram, bool saving) { if (saving) { undo(ram, 5u); undo(ram, 6u); } else { s_table[0] = {}; s_table[1] = {}; } }

std::map<uint32_t, std::string> g_ownNames; uint32_t g_ownNamesVersion = 0u;       // names in the game's letters for empty things, whatever the setting (player_forge.cpp)

// Before Archive_Get(files, n) and Shop_FillList(page). True: it has been run already, v0 is set.
bool playerItemsHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    const Guest g{ram, ctx, rt};
    if (function == 0x2AA320u)
    {
        const uint32_t n = GPR_U32(ctx, 5); if (n != 5u && n != 6u) return false; if (s_busy) return false; const bool on = playerSetting("mods", 0) != 0; if (on) look(); Table &t = s_table[n - 5u]; const bool own = n == 6u && !g_ownNames.empty(), mods = on && !s_things.empty(); const uint32_t version = s_version + (n == 6u ? g_ownNamesVersion << 16 : 0u);
        if (!mods && !own) { if (!t.was.empty()) undo(ram, n); return false; }
        uint32_t at = g.word(GPR_U32(ctx, 4) + 0xD8u + 0x20u * n + 0x1Cu) & 0x1FFFFFFu; const bool ready = at != 0u; if (ready && at == t.at && t.version == version && stands(ram, t)) return false;
        if (!ready) { s_busy = true; at = here(ram, ctx, rt, function) & 0x1FFFFFFu; s_busy = false; SET_GPR_S32(ctx, 2, (int32_t)at); }
        if (at < 0x100000u) return !ready;
        undo(ram, n); bool all = true;
        if (own) for (auto &[k, raw] : g_ownNames) write(ram, t, at + kNameBytes * k, raw);
        if (mods) for (auto &[k, x] : s_things)
        {
            if (n == 5u) { const auto put = [&](uint32_t off, uint32_t v) { write(ram, t, at + 28u * k + off, std::string((const char *)&v, 4)); }; if (x.price) put(0xCu, *x.price); if (x.sell) put(0x10u, *x.sell); continue; }
            if (x.name.empty()) continue; std::string raw;
            if (!playerLetters(ram, x.name, &raw) || raw.size() > kNameBytes - 2u) { all = false; if (!s_told) { s_told = true; playerNote("Mod " + x.mod + ", items.txt [" + std::to_string(k) + "]: the name is too long or has letters the game does not have"); } continue; }
            raw.resize(kNameBytes, '\0'); write(ram, t, at + kNameBytes * k, raw);
        }
        t.at = at; t.version = version; if (mods) std::fprintf(stderr, "[items] table %u at %x: %zu places changed%s\n", n, at, t.was.size(), all ? "" : ", not all names"); return !ready;
    }
    if (function != 0x2FA840u || s_busy || playerSetting("mods", 0) == 0) return false; look(); const uint32_t page = GPR_U32(ctx, 4), seller = g.word(page + 0x2CCu);
    static const bool log = std::getenv("PS2X_ITEMLOG") != nullptr; if (log) std::fprintf(stderr, "[items] shop: kind %u, seller %u, buyer %u\n", g.word(page + 0x350u), seller, g.word(page + 0x2D0u));
    if (g.word(page + 0x350u) != 8u) return false; const auto i = s_goods.find(seller); if (i == s_goods.end()) return false;
    const uint32_t people = g.word(g.word(kActors) + 0x54u), list = people ? g.word(people + 0x20u) : 0u; if (list < 0x100000u) return false; const uint32_t own = (list + 0x370u * seller + 0xCu) & 0x1FFFFFFu; if (own + 0x370u > 0x2000000u) return false;
    constexpr uint32_t kFirst = 0x84u, kMore = 0xACu, kBytes = kMore + 4u * kPlaces - kFirst; const std::string before((const char *)ram + own + kFirst, kBytes); std::vector<uint32_t> have; const Goods &want = i->second;
    const auto has = [](const std::vector<uint32_t> &v, uint32_t n) { for (uint32_t x : v) if (x == n) return true; return false; };
    // The ten places for what he wears stay; what is for sale there cannot be taken away from him, because worn things are not shown anyway.
    for (uint32_t k = 0; k < kPlaces; ++k) { const uint32_t v = g.word(own + kMore + 4u * k); if ((v & 0xFFFFu) == 0u) break; const bool sold = (v >> 24 & 7u) == 0u; if (!sold || !(want.only || has(want.less, v & 0xFFFFu))) have.push_back(v); }
    const auto give = [&](const std::vector<uint32_t> &v) { for (uint32_t n : v) { bool there = false; for (uint32_t &x : have) if ((x & 0xFFFFu) == n && (x >> 24 & 7u) == 0u) there = true; if (!there && have.size() < kPlaces) have.push_back(n | 1u << 16); } };
    std::vector<uint32_t> all; for (uint32_t n : want.all) if (!has(want.less, n)) all.push_back(n); give(all); give(want.more);
    for (uint32_t k = 0; k < kPlaces; ++k) g.put<uint32_t>(own + kMore + 4u * k, k < have.size() ? have[k] : 0u);
    s_busy = false; const std::string ours((const char *)ram + own + kFirst, kBytes); static bool filling = false; if (filling) return false; filling = true; const uint32_t r = here(ram, ctx, rt, function); filling = false;
    if (std::memcmp(ram + own + kFirst, ours.data(), kBytes) != 0) std::fprintf(stderr, "[items] the seller's things changed while the list was made\n");
    std::memcpy(ram + own + kFirst, before.data(), kBytes); SET_GPR_S32(ctx, 2, (int32_t)r); std::fprintf(stderr, "[items] shop of %u: %u lines\n", seller, g.word(page + 0xDACu)); return true;
}
