// Own texts. <PS2X_MODS>/<mod>/texts/<any name>.txt: other words for what people say and for the menus; setting "mods" 1. Read again as soon as a file changes.
//
//     [3f9a21c04b7e] anything
//     Hey, Jack!
//     Somebody is here for you.
//     ---                       a new page
//     Hurry up!
//
// The number is made from the original line itself (FNV-1a over its bytes), so one entry changes the line wherever the disc has it.
// radiata-godot/tools/text_list.py writes the list of all lines in just this form; show() here and there must stay the same.
//
// How: the game asks one function for the address of a line (Message_FindLine, 2eb180). For a changed line it gets the address of ours, written into a part
// of the main thread's 128 KB of stack that the game never reaches. Format of the lines, commands: radiata-decomp docs/texts.md.
// Lines that speak of the console are replaced by our own words always (player_wording.inc). Buttons can stand in any text: {10c0} and so on, see read().
// Speech is set out anew: the middle of each line in the middle of the screen, height of plate and lines for 1 to 3 lines, as in all the game's own texts.
#ifndef TEXTS_ALONE
#include "runtime/player_guest.h"          // before windows.h, which has names of its own for some things in it
#endif
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <string>
#include <vector>
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

namespace
{
namespace fs = std::filesystem;
constexpr int kWidest = 490, kRows = 3;                 // a row of speech in dots; the game's own are up to 486
constexpr size_t kLongest = 4000, kMostLetters = 700;   // bytes of a line, letters of a menu text; the game's longest has 2904 bytes

struct Token { std::string raw; bool command = false; int op() const { return command ? (uint8_t)raw[0] : -1; } int kind() const { return (uint8_t)raw[1] & 15; }      // kind: the variant of a command
               bool is(int o, int k) const { return op() == o && kind() == k; } int arg(size_t i) const { return raw.size() >= 4 + 2 * i ? (uint8_t)raw[2 + 2 * i] | (uint8_t)raw[3 + 2 * i] << 8 : 0; }
               void arg(size_t i, int v) { if (raw.size() >= 4 + 2 * i) { raw[2 + 2 * i] = (char)v; raw[3 + 2 * i] = (char)(v >> 8); } } };
#define UTF(x) reinterpret_cast<const char *>(u8"" x)
using Tokens = std::vector<Token>;
bool space(const Token &t) { return t.op() == 1; }
bool newRow(const Token &t) { return t.op() == 10; }
int letters(const Tokens &v) { return (int)std::count_if(v.begin(), v.end(), [](const Token &t) { return !t.command; }); }

struct Letters                                          // number of a letter <-> UTF-8; widths
{
    std::map<std::string, std::string> of, to; std::vector<uint8_t> wide[2];
    void add(int page, int n, uint16_t sjis)
    {
        const char c[3] = {(char)sjis, (char)(sjis >> 8), 0}; wchar_t w[4] = {}; if (MultiByteToWideChar(932, MB_ERR_INVALID_CHARS, c, -1, w, 4) < 2) return;
        if (w[0] >= 0xFF01 && w[0] <= 0xFF5E) w[0] -= 0xFEE0; else if (w[0] == 0x2019) w[0] = '\''; w[1] = 0;
        char u[8] = {}; WideCharToMultiByte(CP_UTF8, 0, w, -1, u, 8, nullptr, nullptr); if (!*u || std::strchr("{}\\", *u)) return;
        const std::string raw{(char)(n % 240 + 16), (char)(n / 240 | page << 6)}; if (to.emplace(u, raw).second) of[raw] = u;
    }
    int width(const Token &t, int size) const
    {
        if (space(t)) return size * 12 >> 12; if (t.command) return t.is(15, 6) ? 8 * (size * 18 >> 12) : 0;            // a name put in later: a guess
        const int n = (uint8_t)t.raw[0] - 16 + ((uint8_t)t.raw[1] & 63) * 240, page = (uint8_t)t.raw[1] >> 6; return size * (page < 2 && n < (int)wide[page].size() ? wide[page][n] : 32) >> 12;
    }
    std::string text(const Token &t) const
    {
        if (!t.command) { if (const auto i = of.find(t.raw); i != of.end()) return i->second; }
        else if (t.op() == 1 && t.raw.size() == 2) return " "; else if (t.op() == 10 && t.raw.size() == 2) return "\n";
        char b[24]; std::string s = "{"; if (t.command) { std::snprintf(b, sizeof b, "%d.%x%s", t.op(), t.kind(), t.raw.size() > 2 ? " " : ""); s += b; }
        for (size_t i = t.command ? 2 : 0; i < t.raw.size(); ++i) { std::snprintf(b, sizeof b, "%02x", (uint8_t)t.raw[i]); s += b; } return s + "}";
    }
};
Tokens take(const uint8_t *d, size_t n, size_t *length = nullptr)           // up to the end (0.0); nothing if there is none
{
    Tokens v; size_t p = 0;
    while (p + 1 < n)
    {
        const size_t k = d[p] < 16 ? 2 + (d[p + 1] >> 4) * 2 : 2; if (p + k > n) break;
        if (d[p] == 0) { if (length) *length = p + k; return v; } v.push_back({std::string((const char *)d + p, k), d[p] < 16}); p += k;
    }
    return {};
}
std::string shown(const Letters &L, const Tokens &v)    // without spaces at the ends of rows and empty rows at the end: editors remove them
{
    std::string s; for (auto &t : v) { const std::string x = L.text(t); if (x == "\n") while (!s.empty() && s.back() == ' ') s.pop_back(); s += x; }
    while (!s.empty() && (s.back() == ' ' || s.back() == '\n')) s.pop_back(); return s;
}

struct Page { Tokens head, rest, whole; bool set = false, choice = false; };        // set: speech that is set out as usual; rest = what the player sees of it
constexpr int kHigh[4][3] = {{}, {0xBE}, {0xA8, 0xD0}, {0x88, 0xB0, 0xD8}}, kPlate[4] = {0, 0x76, 0x60, 0x40};
std::vector<Page> pages(const Tokens &line)
{
    std::vector<Page> r; if (line.empty()) return r;
    if (!line[0].is(15, 5)) { r.push_back({{}, line, line}); return r; }           // a text of the menus: one piece
    for (size_t a = 0, b; a < line.size(); a = b)
    {
        b = a + 1; while (b < line.size() && !line[b].is(15, 5)) ++b; Page p; const Tokens t(line.begin() + a, line.begin() + b); p.whole = t; size_t h = 0, plate = 0;
        while (h < t.size() && t[h].command && t[h].op() != 1 && t[h].op() != 10 && !(t[h].op() == 15 && t[h].kind() != 5 && t[h].kind() != 8)) { ++h; if (t[h - 1].is(14, 14)) { plate = h; break; } }
        if (plate) while (h < t.size() && (t[h].is(14, 13) || t[h].is(7, 0))) ++h;
        p.head.assign(t.begin(), t.begin() + h); Tokens rest(t.begin() + h, t.end()), own; int places = 0; std::vector<int> high;
        for (auto &x : p.head) if (x.is(4, 0)) { ++places; high.push_back(x.arg(1)); }
        bool ok = plate && places == 1; int rows = 1; size_t i = 0;
        for (; ok && i < rest.size() && !rest[i].is(15, 0) && !rest[i].is(15, 4); ++i)
        {
            const Token &x = rest[i]; if (x.op() == 4 || (x.op() == 15 && x.kind() != 6)) ok = false; own.push_back(x);
            if (newRow(x)) { if (++rows > kRows || i + 1 >= rest.size() || !rest[i + 1].is(4, 0)) ok = false; else high.push_back(rest[++i].arg(1)); }
        }
        const bool empty = own.empty(); if (ok && i < rest.size() && rest[i].is(15, 4)) { p.choice = true; own.insert(own.end(), rest.begin() + i, rest.end()); } else if (ok && i + 1 < rest.size()) ok = false;
        if (ok && !(empty && p.choice) && (!std::equal(high.begin(), high.end(), kHigh[rows]) || t[plate - 1].arg(2) != kPlate[rows])) ok = false;
        if (ok) { p.set = true; if (!p.choice && i < rest.size()) p.head.push_back(rest[i]); p.rest = own; }                // the wait at the end is kept at the end of the head
        else { p.rest = rest; p.choice = std::any_of(rest.begin(), rest.end(), [](const Token &x) { return x.is(15, 4) || x.is(15, 2); }); }
        r.push_back(p);
    }
    return r;
}
std::string show(const Letters &L, const Tokens &line) { std::string s; bool first = true; for (auto &p : pages(line)) { s += (first ? "" : "\n---\n") + shown(L, p.rest); first = false; } return s; }

struct Wrong { std::string what; };
bool g_all = false;                                     // for the test: set out unchanged lines too
Tokens read(const Letters &L, const std::string &s, const Tokens &original)
{
    Tokens v; static const std::map<std::string, const char *> other = {{"\"", UTF("\u201D")}, {UTF("\u2018"), "'"}, {UTF("\u2013"), "-"}, {UTF("\u2014"), "-"}, {UTF("\u00A0"), " "}, {"`", "'"}, {UTF("\u00DF"), "ss"}, {UTF("\u00E6"), "ae"}, {UTF("\u0153"), "oe"}, {UTF("\u00F8"), "o"}, {UTF("\u00AB"), UTF("\u201C")}, {UTF("\u00BB"), UTF("\u201D")}, {UTF("\u201E"), UTF("\u201C")}, {UTF("\u00BF"), ""}, {UTF("\u00A1"), ""}};
    const std::string two("\1\0", 2), row("\n\0", 2);
    for (size_t p = 0; p < s.size();)
    {
        if (s[p] == '{')
        {
            const size_t e = s.find('}', p); if (e == std::string::npos) throw Wrong{"a { without }"}; const std::string c = s.substr(p, e - p + 1); p = e + 1; bool ok = false;
            for (auto &t : original) if (L.text(t) == c) { v.push_back(t); ok = true; break; }                     // what stands in the original may stay
            if (!ok && c.size() == 6 && c[1] == '1' && c.compare(3, 3, "c0}") == 0 && std::isxdigit((unsigned char)c[2])) { const int n = (int)std::strtoul(c.substr(1, 2).c_str(), nullptr, 16); if (n < 0x1C) { v.push_back({std::string{(char)n, (char)0xC0}, false}); ok = true; } }      // a button: {10c0} circle, cross, square, triangle, R1, R2, L1, L2, D-pad up, down, right, left
            if (!ok)
            {
                int op = 0; unsigned kind = 0; int n = 0; std::string x; if (std::sscanf(c.c_str(), "{%d.%x%n", &op, &kind, &n) == 2) for (const char *q = c.c_str() + n + (c[n] == ' '); std::isxdigit((unsigned char)q[0]) && std::isxdigit((unsigned char)q[1]); q += 2) x += (char)std::strtoul(std::string(q, 2).c_str(), nullptr, 16);
                Token t{std::string{(char)op, (char)(kind | x.size() / 2 << 4)} + x, true};                         // colour, size, place, speed; everything else could stop the game
                ok = L.text(t) == c && ((((t.is(2, 0) || t.is(2, 1) || t.is(4, 0) || t.is(4, 1)) && x.size() == 4) || (t.is(3, 0) && x.size() == 4 && t.arg(0) > 0 && t.arg(0) <= 0x3000 && t.arg(1) > 0 && t.arg(1) <= 0x3000)) || (t.is(7, 0) && x.size() == 2)); if (ok) v.push_back(t);
            }
            if (!ok) throw Wrong{"the command " + c + " is not in the original line"}; continue;
        }
        if (s[p] == '\n') { v.push_back({row, true}); ++p; continue; } if (s[p] == ' ' || s[p] == '\t') { v.push_back({two, true}); ++p; continue; }
        size_t n = 1; while (p + n < s.size() && ((uint8_t)s[p + n] & 0xC0) == 0x80) ++n; std::string c = s.substr(p, n); p += n; auto i = L.to.find(c);
        if (i == L.to.end())
        {
            std::string instead; if (const auto o = other.find(c); o != other.end()) instead = o->second;
            else                                                                                                    // an accent the game does not have is left out
            { wchar_t w[4] = {}, d[8] = {}; MultiByteToWideChar(CP_UTF8, 0, c.c_str(), -1, w, 4); FoldStringW(MAP_COMPOSITE, w, -1, d, 8); if (d[0] && d[1] >= 0x300 && d[1] < 0x370) { d[1] = 0; char u[8] = {}; WideCharToMultiByte(CP_UTF8, 0, d, -1, u, 8, nullptr, nullptr); instead = u; } else if (!(w[0] >= 0x300 && w[0] < 0x370)) throw Wrong{"the game has no letter " + c}; }
            for (char q : instead == UTF("\u201D") || instead == UTF("\u201C") ? std::string() : instead) if (q == ' ') v.push_back({two, true}); else { i = L.to.find(std::string(1, q)); if (i == L.to.end()) throw Wrong{"the game has no letter " + c}; v.push_back({i->second, false}); }
            if (instead.size() > 2) { i = L.to.find(instead); if (i == L.to.end()) throw Wrong{"the game has no letter " + c}; v.push_back({i->second, false}); } continue;
        }
        v.push_back({i->second, false});
    }
    return v;
}
int answersIn(const Tokens &v)                          // rows from the command with the answers on: the game counts on them
{ auto i = std::find_if(v.begin(), v.end(), [](const Token &t) { return t.is(15, 4) || t.is(15, 2); }); return i == v.end() ? 0 : 1 + (int)std::count_if(i, v.end(), newRow); }
std::string plain(const Tokens &v) { std::string s; for (auto &t : v) s += t.raw; return s; }
std::vector<std::string> cut(const std::string &s)      // at lines "---"
{
    std::vector<std::string> r(1); size_t p = 0;
    while (p <= s.size()) { size_t e = s.find('\n', p); if (e == std::string::npos) e = s.size(); std::string l = s.substr(p, e - p); while (!l.empty() && (l.back() == ' ' || l.back() == '\t' || l.back() == '\r')) l.pop_back(); if (l == "---") r.emplace_back(); else { r.back() += l; r.back() += '\n'; } p = e + 1; }
    for (auto &x : r) while (!x.empty() && x.back() == '\n') x.pop_back(); return r;
}
// The new line, without its end. Empty: the same as before.
std::string build(const Letters &L, const Tokens &line, const std::string &text, int *count)
{
    const auto old = pages(line); const auto want = cut(text); const bool speech = !old.empty() && line[0].is(15, 5); std::string out; if (old.empty()) return out;
    if (std::any_of(line.begin(), line.end(), [](const Token &t) { return t.is(15, 7); })) throw Wrong{"this line has jumps in it and cannot be changed"};
    if (!speech && want.size() > 1) throw Wrong{"a text of the menus has only one page"};
    { std::string a = show(L, line), b; for (size_t i = 0; i < want.size(); ++i) b += (i ? "\n---\n" : "") + want[i]; if (a == b && !g_all) return out; }
    const size_t last = old.size() - 1; Tokens all;
    for (size_t i = 0; i < want.size(); ++i)
    {
        size_t from = std::min(i, last); if (old[last].choice) from = i + 1 == want.size() ? last : last ? std::min(i, last - 1) : 0;                      // answers stay on the last page
        const bool more = i > from || (i < want.size() - 1 && from == last && old[last].choice); const Page &p = old[from];
        if (!more && !g_all && want[i] == shown(L, p.rest)) { all.insert(all.end(), p.whole.begin(), p.whole.end()); continue; }
        Tokens v = read(L, want[i], line);
        if (answersIn(v) != answersIn(p.rest)) throw Wrong{"there must be as many answers as in the original"};
        if (!p.set)                                                                                                 // its own arrangement: as it is written
        {
            if (more) throw Wrong{"this line has pages of a special kind; it needs as many pages as the original"};
            std::string a, b; for (auto &t : p.rest) if (t.op() == 15) a += L.text(t); for (auto &t : v) if (t.op() == 15) b += L.text(t); if (a != b) throw Wrong{"the commands " + (a.empty() ? "of the original" : a) + " must stay, in this order"};
            Tokens h = p.head; if (!h.empty() && h[0].is(15, 5) && !(h[0].arg(0) & 3)) h[0].arg(1, std::max(0, h[0].arg(1) + letters(v) - letters(p.rest))); all.insert(all.end(), h.begin(), h.end()); all.insert(all.end(), v.begin(), v.end()); continue;
        }
        Tokens h = p.head, end, answers; if (!p.choice && h.back().is(15, 0)) { end.push_back(h.back()); h.pop_back(); }
        const auto c = std::find_if(v.begin(), v.end(), [](const Token &t) { return t.is(15, 4); }); if ((c != v.end()) != p.choice || (more && p.choice)) throw Wrong{"the command {15.4 ..} with the answers must stay on its page"}; answers.assign(c, v.end()); v.erase(c, v.end());
        for (auto &t : v) if (t.op() == 4 || (t.op() == 15 && t.kind() != 6)) throw Wrong{"the command " + L.text(t) + " cannot stand here"};
        int size = 0xB33; for (auto &t : h) if (t.is(3, 0)) size = t.arg(0);
        std::vector<Tokens> rows(1);
        for (auto &t : v) if (newRow(t)) rows.emplace_back(); else rows.back().push_back(t);
        for (size_t k = 0; k < rows.size(); ++k)                                                                    // too wide: on to the next row, at a space
        {
            int w = 0; size_t gap = 0, j = 0; for (; j < rows[k].size(); ++j) { if (space(rows[k][j])) gap = j; else if (!rows[k][j].command || rows[k][j].op() == 15) if (w + L.width(rows[k][j], size) > kWidest) break; w += L.width(rows[k][j], size); }
            if (j == rows[k].size()) continue; const size_t to = gap ? gap : std::max<size_t>(j, 1); Tokens next(rows[k].begin() + to + (gap ? 1 : 0), rows[k].end()); rows[k].resize(to); if (!next.empty()) rows.insert(rows.begin() + k + 1, next);
        }
        if (rows.size() == 1 && rows[0].empty())
        { if (!p.choice) throw Wrong{"an empty page"}; if (!(h[0].arg(0) & 3)) h[0].arg(1, std::max(0, h[0].arg(1) + letters(answers) - letters(p.rest))); all.insert(all.end(), h.begin(), h.end()); all.insert(all.end(), answers.begin(), answers.end()); continue; }
        if (p.choice && (p.rest.empty() || p.rest[0].is(15, 4))) throw Wrong{"there is no room for words in front of these answers; put them on a page before"};
        if (p.choice && rows.size() > kRows) throw Wrong{"too long for a page with answers"};
        for (size_t a = 0; a < rows.size(); a += kRows)                                                             // more than three rows: more pages
        {
            const size_t n = std::min<size_t>(kRows, rows.size() - a); const bool added = more || a; Tokens t = h, body;
            if (added) t.erase(std::remove_if(t.begin(), t.end(), [](const Token &x) { return x.is(15, 8); }), t.end());                      // the voice speaks once
            for (size_t k = 0; k < n; ++k)
            {
                Tokens &r = rows[a + k]; while (!r.empty() && space(r.back())) r.pop_back(); int w = 0; for (auto &x : r) w += L.width(x, size); const int high = kHigh[n][k];
                if (k == 0) { for (auto &x : t) if (x.is(4, 0)) { x.arg(0, -(w >> 1)); x.arg(1, high); } }
                else { body.push_back({std::string("\n\0", 2), true}); Token x{std::string("\4\x20\0\0\0\0", 6), true}; x.arg(0, -(w >> 1)); x.arg(1, high); body.push_back(x); }
                body.insert(body.end(), r.begin(), r.end());
            }
            for (auto &x : t) if (x.is(14, 14)) x.arg(2, kPlate[n]);
            if (a + kRows >= rows.size()) body.insert(body.end(), answers.begin(), answers.end()); if (!(t[0].arg(0) & 3)) t[0].arg(1, std::max(letters(body), p.choice ? h[0].arg(1) + letters(body) - letters(p.rest) : 0));
            Tokens stop = end; if (added && !stop.empty()) { Token &x = stop[0]; x.arg(1, 1); if (x.arg(0) != 0xFFFF) x.arg(0, std::max(x.arg(0), letters(body) * 4 + 60)); }      // time to read it, or the button
            all.insert(all.end(), t.begin(), t.end()); all.insert(all.end(), body.begin(), body.end()); all.insert(all.end(), stop.begin(), stop.end());
        }
    }
    out = plain(all); *count = letters(all); if (out.size() > kLongest || (!speech && *count > (int)kMostLetters)) throw Wrong{"too long"}; return out;
}
std::string key(const uint8_t *d, size_t n)
{ uint64_t h = 0xCBF29CE484222325u; for (size_t i = 0; i < n; ++i) h = (h ^ d[i]) * 0x100000001B3u; char b[20]; std::snprintf(b, sizeof b, "%012llx", (unsigned long long)(h >> 16)); return b; }

struct Entry { std::string text, mod, file; };
bool load(const fs::path &path, const std::string &mod, std::map<std::string, Entry> &all, std::vector<std::string> &told)      // false: cannot be read just now
{
    std::ifstream in(path, std::ios::binary); if (!in) return false; std::string s((std::istreambuf_iterator<char>(in)), {}), k; if (s.rfind("\xEF\xBB\xBF", 0) == 0) s.erase(0, 3); const auto u = path.filename().u8string(); const std::string file(u.begin(), u.end());
    if (s.size() > 1 && ((uint8_t)s[0] == 0xFF || (uint8_t)s[0] == 0xFE)) { told.push_back("Mod " + mod + ": save " + file + " as UTF-8"); return true; }
    if (!s.empty() && !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), (int)s.size(), nullptr, 0)) { told.push_back("Mod " + mod + ": save " + file + " as UTF-8"); return true; }
    for (size_t p = 0, e; p < s.size(); p = e + 1)
    {
        e = s.find('\n', p); if (e == std::string::npos) e = s.size(); std::string l = s.substr(p, e - p); if (!l.empty() && l.back() == '\r') l.pop_back();
        if (l == "#" || l.rfind("# ", 0) == 0) continue;
        if (l.size() >= 14 && l[0] == '[' && l[13] == ']' && l.find_first_not_of("0123456789abcdef", 1) == 13) { k = l.substr(1, 12); all[k] = {"", mod, file}; continue; }
        if (!k.empty()) all[k].text += l + "\n"; else if (l.find_first_not_of(" \t") != std::string::npos) { told.push_back("Mod " + mod + ": " + file + " has words before the first [number]"); k = "-"; }
    }
    return true;
}
}

#ifndef TEXTS_ALONE
int playerSetting(const char *name, int otherwise);     // player_menu.cpp
void playerNote(const std::string &text);
namespace
{
std::map<std::string, Entry> s_all; std::map<std::string, bool> s_told; Letters s_letters; std::string s_seen;
constexpr uint32_t kPool = 0x1FEB000u, kPoolEnd = 0x1FF8000u; uint32_t s_at = kPool;       // below: player_guest.h's own stack, its tables and the notes of player_charge.cpp; above: 32 KB for the game's, which uses 15
struct Kept { uint32_t at; std::string bytes; }; std::map<std::string, Kept> s_kept;

void look()                                             // once a second: has a file changed?
{
    using clock = std::chrono::steady_clock; static clock::time_point last; static bool first = true; if (!first && clock::now() - last < std::chrono::seconds(1)) return; first = false; last = clock::now();
    static const char *const folder = std::getenv("PS2X_MODS"); if (!folder || !*folder) return; std::error_code no; std::map<std::u8string, fs::path> mods; std::vector<std::pair<std::string, fs::path>> files; std::string seen;
    for (auto &m : fs::directory_iterator(fs::path(folder), no)) if (m.is_directory(no) && m.path().filename().u8string().rfind(u8"off-", 0) != 0) mods[m.path().filename().u8string()] = m.path();
    for (auto &[name, path] : mods)                     // later folders win
    {
        std::map<std::u8string, fs::path> own; for (auto &f : fs::directory_iterator(path / "texts", no)) if (f.path().extension() == ".txt") own[f.path().filename().u8string()] = f.path();
        for (auto &[n, f] : own) { files.emplace_back(std::string(name.begin(), name.end()), f); seen += std::string(n.begin(), n.end()) + " " + files.back().first + " " + std::to_string(fs::file_size(f, no)) + " " + std::to_string(fs::last_write_time(f, no).time_since_epoch().count()) + "\n"; }
    }
    if (seen == s_seen) return; s_seen = seen; s_all.clear(); s_told.clear(); s_kept.clear(); std::vector<std::string> told; for (auto &[mod, f] : files) if (!load(f, mod, s_all, told)) s_seen = "?";      // somebody is writing it: again in a second
    std::fprintf(stderr, "[texts] %zu changed lines in %zu files\n", s_all.size(), files.size()); for (auto &t : told) std::fprintf(stderr, "[texts] %s\n", t.c_str()); if (!told.empty()) playerNote(told.front());
}
bool alphabet(const Guest &g)                           // from the game's own file 26: which letter is which (+a58, how many +a60), widths of the usual set (+a48)
{
    if (!s_letters.to.empty()) return true; const uint32_t t = g.word(0x37FE60u); if (t < 0x100000u) return false;
    uint32_t list[2], n[2], wide[2]; for (uint32_t i = 0; i < 2; ++i) { list[i] = g.word(t + 0xA58u + 4u * i); n[i] = g.word(t + 0xA60u + 4u * i); wide[i] = g.word(t + 0xA48u + 4u * i); if (list[i] < 0x100000u || n[i] == 0u || n[i] > 4000u) return false; }
    for (uint32_t i = 0; i < 2; ++i) for (uint32_t k = 0; k < n[i]; ++k) { s_letters.add((int)i, (int)k, g.get<uint16_t>(list[i] + 2u * k)); if (wide[i] >= 0x100000u) s_letters.wide[i].push_back(g.get<uint8_t>(wide[i] + k)); }
    return true;
}
uint32_t put(const Guest &g, const std::string &bytes)
{
    const uint32_t n = (uint32_t)(bytes.size() + 15u) & ~15u, texts = g.word(0x37FE60u);
    for (int turn = 0; turn < 400; ++turn)
    {
        if (s_at + n > kPoolEnd) s_at = kPool; bool busy = false;
        for (uint32_t i = 1; i < 256u && !busy && turn < 399; ++i) if (const uint32_t e = g.word(texts + 4u * i); e >= 0x100000u) { const uint32_t p = g.word(e + 0x34u) & 0x1FFFFFFu; busy = p + 0x1000u > s_at && p < s_at + n; }      // still being read; in an older state such a line can begin below the pool
        if (!busy || turn == 399) break; s_at += 256u;
    }
    const uint32_t at = s_at; std::memcpy(g.ram + at, bytes.data(), bytes.size()); s_at += n; return at;
}
}

// For names in other tables (player_items.cpp).
bool playerLetters(uint8_t *ram, const std::string &text, std::string *raw)
{
    if (!alphabet(Guest{ram, nullptr, nullptr})) return false; if (text.find('{') != std::string::npos) return false;
    try { *raw = plain(read(s_letters, text, {})); return true; } catch (const Wrong &) { return false; }
}

uint32_t playerTextPut(uint8_t *ram, const std::string &bytes) { return put(Guest{ram, nullptr, nullptr}, bytes); }        // for a line made elsewhere (player_forge.cpp)

// Lines that spoke of the console (memory cards, televisions): always changed, whatever the setting "mods"; a mod's own words come first.
#include "runtime/player_symbols.h"
#include "runtime/player_buttons.h"
struct Wording { const char *key, *text; };
static const Wording kWording[] = {
#include "player_wording.inc"
};
int boundCode(int action, int column);                          // player_buttons.cpp
static const std::string *wording(const std::string &k, const Tokens &old)      // nullptr: the line stays
{
    static std::map<std::string, std::string> made; const Wording *w = nullptr; for (const Wording &x : kWording) if (k == x.key) w = &x; if (!w) return nullptr;
    static const int kArrows[] = {265, 264, 263, 262}; const bool keys = symbolsNow() == kSymbolsKeys; bool plain = true; for (int i = 0; i < 4; ++i) { plain &= boundCode(kActUp + i, 0) == kArrows[i]; }      // as at first
    std::string t = w->text; if (t[0] == '~') { std::string s = show(s_letters, old); for (size_t p = 1; p < t.size();) { const size_t e = std::min(t.find('~', p), t.size()), m = t.find("=>", p); const std::string a = t.substr(p, m - p), b = t.substr(m + 2, e - m - 2); for (size_t at = 0; (at = s.find(a, at)) != std::string::npos; at += b.size()) s.replace(at, a.size(), b); p = e + 1; } t = s; }
    for (size_t at; (at = t.find("{dpad}")) != std::string::npos;) t.replace(at, 6, !keys ? "D-pad" : plain ? "arrow keys" : "direction keys"); return &(made[k] = t);
}

// Before Message_FindLine(messages, line, place 0-3 or -1 = the running file). True: v0 is set, the game's function is left out.
extern uint32_t g_ownLine;                                      // player_attacks.cpp: this line instead
uint32_t playerForgeLine(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t line);      // player_forge.cpp
bool playerTextsHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt)
{
    if (g_ownLine != 0u) { SET_GPR_S32(ctx, 2, (int32_t)g_ownLine); g_ownLine = 0u; return true; }
    if (const Guest g{ram, ctx, rt}; (int)GPR_U32(ctx, 6) >= 0 && (int)GPR_U32(ctx, 6) <= 3)      // the question of a smith
    {
        const uint32_t file = g.word(GPR_U32(ctx, 4) + 0x2Cu + 0x20u * GPR_U32(ctx, 6) + 0x14u) & 0x1FFFFFFu, line = GPR_U32(ctx, 5); const bool text = file >= 0x100000u && g.word(file) == 0x31464D52u && line < g.word(file + 0x10u);
        const uint32_t off = text ? g.word(file + 0x18u + 4u * line) : 0u; if (off != 0u && off < 0x400000u) if (const uint32_t r = playerForgeLine(ram, ctx, rt, file + off)) { SET_GPR_S32(ctx, 2, (int32_t)r); return true; }
    }
    const bool mods = playerSetting("mods", 0) != 0; if (mods) look(); static const bool log = std::getenv("PS2X_TEXTLOG") != nullptr;
    const Guest g{ram, ctx, nullptr}; const uint32_t messages = GPR_U32(ctx, 4), line = GPR_U32(ctx, 5); const int place = (int)GPR_U32(ctx, 6); if (place < -1 || place > 3) return false;
    const uint32_t file = g.word(place < 0 ? messages + 0xACu : messages + 0x2Cu + 0x20u * (uint32_t)place + 0x14u) & 0x1FFFFFFu; if (file < 0x100000u || g.word(file) != 0x31464D52u || line >= g.word(file + 0x10u)) return false;       // RMF1
    const uint32_t off = g.word(file + 0x18u + 4u * line); if (off == 0u || off == 0xFFFFFFFFu || off > 0x400000u) return false; const uint32_t at = file + off, who = g.word(at + 4u), from = at + 8u + 4u * who; if (who > 10u || from + 0x4000u > 0x2000000u) return false;
    size_t length = 0; const Tokens old = take(ram + from, 0x4000u, &length); if (old.empty()) return false; const std::string k = key(ram + from, length);
    if (log && alphabet(g)) std::fprintf(stderr, "[texts] line %u, place %d: [%s] %s\n", line, place, k.c_str(), show(s_letters, old).c_str());
    Entry e; if (const auto i = s_all.find(k); mods && i != s_all.end()) e = i->second; else { if (!alphabet(g)) return false; const std::string *t = wording(k, old); if (!t) return false; e = {*t, "", "player_wording.inc"}; }
    if (!alphabet(g)) return false; const std::string mark = k + (e.mod.empty() ? symbolsNow() == kSymbolsKeys ? "k " : "o " : " ") + std::string((const char *)ram + at + 4u, 4u + 4u * who);         // the same words can have other speakers elsewhere
    if (const auto i = s_kept.find(mark); i != s_kept.end() && std::memcmp(ram + i->second.at, i->second.bytes.data(), i->second.bytes.size()) == 0) { SET_GPR_S32(ctx, 2, (int32_t)i->second.at); return true; }
    if (s_told.count(mark)) return false;
    try
    {
        int n = 0; const std::string s = build(s_letters, old, e.text, &n); if (s.empty()) { s_told[mark] = true; return false; }
        std::string b((const char *)ram + at, 8u + 4u * who); const uint32_t count = (uint32_t)n; std::memcpy(b.data(), &count, 4); b += s; b.append(4, '\0'); const uint32_t to = put(g, b); s_kept[mark] = {to, b};
        std::fprintf(stderr, "[texts] [%s] from %s: %zu bytes, was %zu, at %x\n", k.c_str(), e.mod.empty() ? e.file.c_str() : e.mod.c_str(), s.size(), length, to); SET_GPR_S32(ctx, 2, (int32_t)to); return true;
    }
    catch (const Wrong &w) { s_told[mark] = true; const std::string t = "Mod " + e.mod + ", " + e.file + " [" + k + "]: " + w.what; std::fprintf(stderr, "[texts] %s\n", t.c_str()); playerNote(t); return false; }
}
#endif

#ifdef TEXTS_ALONE
// radiata-godot/tests/texts.py: IN OUT. In: both alphabets (n, letters, widths), then lines (mode, length, bytes, length, words). Out for each: number, words shown, new line, complaint.
int main(int, char **a)
{
    std::ifstream in(a[1], std::ios::binary); std::ofstream out(a[2], std::ios::binary); auto num = [&] { uint32_t v = 0; in.read((char *)&v, 4); return v; }; auto str = [&] { std::string s(num(), 0); in.read(s.data(), (std::streamsize)s.size()); return s; };
    auto give = [&](const std::string &s) { const uint32_t n = (uint32_t)s.size(); out.write((const char *)&n, 4); out << s; }; Letters L;
    for (int i = 0; i < 2; ++i) { const std::string m = str(), w = str(); for (size_t k = 0; k + 1 < m.size(); k += 2) L.add(i, (int)k / 2, (uint16_t)((uint8_t)m[k] | (uint8_t)m[k + 1] << 8)); L.wide[i].assign(w.begin(), w.end()); }
    for (uint32_t mode; mode = num(), in; )
    {
        const std::string b = str(), w = str(); size_t n = 0; const Tokens old = take((const uint8_t *)b.data(), b.size(), &n); std::string s, bad; int count = 0; g_all = mode != 0;
        try { s = build(L, old, w, &count); } catch (const Wrong &x) { bad = x.what; } give(key((const uint8_t *)b.data(), n)); give(show(L, old)); give(s); give(bad); give(std::to_string(count));
    }
}
#endif
