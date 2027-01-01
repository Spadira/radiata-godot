// Mods for rooms: hide, move, turn and resize objects, without touching a file of the game.
//
// A room's graphics file contains a scene tree (chunk FSS): one entry per object with name, parent, place, turn and size. One function of the game,
// f_0023a480, builds every room from it, the first time and again later. Just before it runs, the entries are corrected here; the game does the rest.
// The mods are read anew each time, so an edited file counts from the next door on.
//
// Setting "mods" 1, folder PS2X_MODS (play.py: radiata-godot/mods). <folder>/<mod>/rooms/<room>.json: {"hide": [names], "move": {name: {"by": [x,y,z], "turn": degrees, "size": 1.0}}}
// The same files work in the Godot test of radiata-godot, and the same rules hold: later folders come last, "off-..." is left out, what hangs on an
// object moves with it (the game does that by itself), an object turns and grows about its own pivot.
#include "runtime/player_mods.h"
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <sstream>
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

namespace
{
// ---- JSON, as much as mods need ----
struct Json
{
    enum Kind { Nothing, Number, Text, List, Table } kind = Nothing;
    double number = 0; std::string text; std::vector<Json> list; std::vector<std::pair<std::string, Json>> table;    // tables keep their order
    const Json *find(const char *name) const { for (auto &e : table) if (e.first == name) return &e.second; return nullptr; }
};
struct Reader
{
    const std::string &s; size_t at = 0; bool bad = false; int depth = 0;
    void space() { while (at < s.size() && (unsigned char)s[at] <= ' ') ++at; }
    bool take(char c) { space(); if (at < s.size() && s[at] == c) { ++at; return true; } return false; }
    std::string text()
    {
        std::string r;
        if (!take('"')) { bad = true; return r; }
        while (at < s.size() && s[at] != '"')
        {
            char c = s[at++];
            if (c != '\\') { r += c; continue; }
            if (at >= s.size()) break;
            c = s[at++];
            if (c == 'u')
            {
                const unsigned u = (unsigned)std::strtoul(s.substr(at, 4).c_str(), nullptr, 16); at += 4;     // the names contain nothing beyond 16 bits
                if (u < 0x80) r += (char)u;
                else if (u < 0x800) { r += (char)(0xC0 | u >> 6); r += (char)(0x80 | (u & 63)); }
                else { r += (char)(0xE0 | u >> 12); r += (char)(0x80 | (u >> 6 & 63)); r += (char)(0x80 | (u & 63)); }
            }
            else r += c == 'n' ? '\n' : c == 't' ? '\t' : c;
        }
        if (at >= s.size()) bad = true; else ++at;
        return r;
    }
    Json value()
    {
        Json j; space();
        if (bad || at >= s.size() || depth > 20) { bad = true; return j; }
        ++depth;
        if (s[at] == '"') { j.kind = Json::Text; j.text = text(); }
        else if (take('['))
        {
            j.kind = Json::List;
            if (!take(']')) { do j.list.push_back(value()); while (!bad && take(',')); if (!take(']')) bad = true; }
        }
        else if (take('{'))
        {
            j.kind = Json::Table;
            if (!take('}'))
            {
                do { std::string name = text(); if (!take(':')) bad = true; if (!bad) j.table.emplace_back(name, value()); } while (!bad && take(','));
                if (!take('}')) bad = true;
            }
        }
        else if (s.compare(at, 4, "true") == 0) { at += 4; j.kind = Json::Number; j.number = 1; }
        else if (s.compare(at, 5, "false") == 0) { at += 5; j.kind = Json::Number; }
        else if (s.compare(at, 4, "null") == 0) at += 4;
        else
        {
            const char *from = s.c_str() + at; char *to = nullptr; j.number = std::strtod(from, &to); j.kind = Json::Number;
            if (to == from || !std::isfinite(j.number)) bad = true; else at += (size_t)(to - from);
        }
        --depth; return j;
    }
};

// ---- the scene tree ----
struct Turn { double x = 0, y = 0, z = 0, w = 1; };
Turn operator*(const Turn &a, const Turn &b)
{
    return {a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z};
}
Turn back(const Turn &q) { return {-q.x, -q.y, -q.z, q.w}; }
struct Mat { double m[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}; };
Mat operator*(const Mat &a, const Mat &b) { Mat r; for (int i = 0; i < 3; ++i) for (int k = 0; k < 3; ++k) r.m[i][k] = a.m[i][0] * b.m[0][k] + a.m[i][1] * b.m[1][k] + a.m[i][2] * b.m[2][k]; return r; }
Mat matrix(const Turn &q, const float *size)
{
    Mat r; const double x = q.x, y = q.y, z = q.z, w = q.w;
    const double t[3][3] = {{1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)}, {2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)}, {2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)}};
    for (int i = 0; i < 3; ++i) for (int k = 0; k < 3; ++k) r.m[i][k] = t[i][k] * size[k];
    return r;
}
bool solve(const Mat &a, const double v[3], double r[3])            // a * r = v
{
    auto det = [](const double c[3][3]) { return c[0][0] * (c[1][1] * c[2][2] - c[1][2] * c[2][1]) - c[0][1] * (c[1][0] * c[2][2] - c[1][2] * c[2][0]) + c[0][2] * (c[1][0] * c[2][1] - c[1][1] * c[2][0]); };
    const double d = det(a.m); if (!(std::abs(d) > 1e-12)) return false;
    for (int k = 0; k < 3; ++k) { Mat b = a; for (int i = 0; i < 3; ++i) b.m[i][k] = v[i]; r[k] = det(b.m) / d; }
    return true;
}

// Places in an entry. 0x50 lies behind the size and is 1.0 everywhere on the disc; nobody reads it. The smallest step above 1.0 there means
// "corrected already": the game builds a room again from the same memory, and a saved game contains the corrected tree.
constexpr uint32_t kSize = 0x00, kName = 0x02, kParent = 0x04, kMesh = 0x08, kKind = 0x0F, kOf = 0x18, kTurn = 0x24, kPlace = 0x34, kScale = 0x44, kMark = 0x50, kOwnSize = 0x74;
constexpr uint32_t kDone = 0x3F800001u;
struct Entry { uint32_t at; int parent; std::string name; };        // name empty: not an object with a mesh

struct Tree
{
    uint8_t *ram; uint32_t size; std::vector<Entry> all;
    template <class T> T get(uint32_t a) const { T v{}; if (a < size && sizeof(T) <= size - a) std::memcpy(&v, ram + a, sizeof(T)); return v; }
    template <class T> void put(uint32_t a, T v) const { if (a < size && sizeof(T) <= size - a) std::memcpy(ram + a, &v, sizeof(T)); }
    uint32_t word(uint32_t a) const { return get<uint32_t>(a); }

    std::string nameAt(uint32_t e) const                            // Shift-JIS in the file, UTF-8 in the mods; the signs Godot does not allow become _
    {
        char raw[17] = {}; const uint32_t a = e + get<uint16_t>(e + kName); if (a + 16 > size) return "object"; std::memcpy(raw, ram + a, 16);
        wchar_t wide[32]; char utf[100]; const int n = MultiByteToWideChar(932, 0, raw, -1, wide, 32); std::string r;
        if (n > 0 && WideCharToMultiByte(CP_UTF8, 0, wide, -1, utf, sizeof utf, nullptr, nullptr) > 0) r = utf;
        for (char &c : r) if (std::strchr(".:@/\"%", c) && c) c = '_';
        return r.empty() ? "object" : r;
    }
    bool read(uint32_t file)
    {
        file = (file + 0x7Fu) & ~0x7Fu; uint32_t p = file;          // the chunks: tag, length, distance back, distance on
        for (int n = 0; word(p) != 0x535346u; ++n) { const uint32_t on = word(p + 12u); if (!on || n > 20000 || p + on >= size) return false; p += on; }
        p += 16u; uint32_t count = 0u;
        for (int n = 0; n < 64; ++n)                                // the head: pieces of fixed length, as f_0023a480 reads them
        {
            const uint32_t what = word(p); p += 4u;
            if (what == 2u) { count = word(p + 4u); p += 8u; }
            else if (what == 4u) p += 32u;
            else if (what == 5u) p += 4u + 16u * word(p);
            else if (what == 6u) p += 256u;
            else if (what == 7u || what == 10u || what == 11u) p += 4u;
            else if (what == 8u || what == 9u) p += 20u;
            else if (what == 3u) break;
            else return false;
        }
        if (count == 0u || count > 5000u) return false;
        std::map<std::string, int> seen;
        for (uint32_t i = 0; i < count; ++i)
        {
            const uint32_t step = get<uint16_t>(p); if (step < 0x90u || p + step > size) return false;
            Entry e{p, i ? get<int32_t>(p + kParent) : -1, {}}; if (e.parent >= (int)i) return false;
            const uint8_t kind = get<uint8_t>(p + kKind); const uint32_t of = word(p + kOf);
            const uint32_t mesh = word((of != 0u && of < i ? all[of].at : p) + kMesh);          // a copy shows the mesh of another entry, always an earlier one
            if ((kind == 1u || kind == 8u) && mesh < size && word(file + mesh) == 0x535046u)
            {
                e.name = nameAt(p); const int k = ++seen[e.name]; if (k > 1) e.name += "_" + std::to_string(k);       // the second of a name is name_2, as the converter does
            }
            all.push_back(e); p += step;
        }
        return true;
    }
    Turn turn(int i) const { const uint32_t a = all[i].at + kTurn; return {-get<float>(a), -get<float>(a + 4), -get<float>(a + 8), get<float>(a + 12)}; }      // the file has the inverse
    void above(int i, Mat &m, Turn &q) const                        // everything over entry i together; the first entry (Root) has no values
    {
        for (int k = all[i].parent; k > 0; k = all[k].parent)
        { float s[3]; for (int j = 0; j < 3; ++j) s[j] = get<float>(all[k].at + kScale + 4u * j); m = matrix(turn(k), s) * m; q = turn(k) * q; }
    }
    int called(const std::string &name) const { for (size_t i = 0; i < all.size(); ++i) if (!all[i].name.empty() && all[i].name == name) return (int)i; return -1; }

    bool move(int i, const double by[3], double degrees, double grow) const       // units of the mods: 100 of the game's, height upwards
    {
        const uint32_t e = all[i].at; Mat m; Turn over; above(i, m, over);
        const double v[3] = {by[0] * 100, by[1] * -100, by[2] * -100}; double d[3]; if (!solve(m, v, d)) return false;
        if (degrees != 0)
        {
            const double half = -degrees * 3.14159265358979323846 / 360; const Turn t{0, std::sin(half), 0, std::cos(half)};
            const Turn q = back(back(over) * t * over * turn(i)); const double value[4] = {q.x, q.y, q.z, q.w}; for (int k = 0; k < 4; ++k) put<float>(e + kTurn + 4u * k, (float)value[k]);
        }
        for (uint32_t k = 0; k < 3; ++k) { const uint32_t p = e + kPlace + 4u * k, s = e + kScale + 4u * k; put<float>(p, (float)(get<float>(p) + d[k])); put<float>(s, (float)(get<float>(s) * grow)); }
        return true;
    }
};
}

std::vector<std::string> modsNames(uint8_t *ram, uint32_t ramSize, uint32_t file)
{
    Tree t{ram, ramSize, {}}; std::vector<std::string> r; if (t.read(file)) for (auto &e : t.all) if (!e.name.empty()) r.push_back(e.name);
    return r;
}

int modsApply(uint8_t *ram, uint32_t ramSize, uint32_t file, uint32_t room, const std::string &folder, std::vector<std::string> &told)
{
    namespace fs = std::filesystem; std::error_code no; std::vector<fs::path> mods;
    for (fs::directory_iterator it(fs::path(std::u8string(folder.begin(), folder.end())), no), end; !no && it != end; it.increment(no)) if (it->is_directory(no) && it->path().filename().u8string().rfind(u8"off-", 0) != 0) mods.push_back(it->path());
    std::sort(mods.begin(), mods.end(), [](const fs::path &a, const fs::path &b) { return a.filename().u8string() < b.filename().u8string(); });
    char name[16]; std::snprintf(name, sizeof name, "%x.json", room);
    Tree tree{ram, ramSize, {}}; bool known = false; std::vector<int> touched; int changed = 0;
    for (const fs::path &mod : mods)
    {
        std::ifstream f(mod / "rooms" / name, std::ios::binary); if (!f) continue;
        std::stringstream whole; whole << f.rdbuf(); std::string s = whole.str(); if (s.rfind("\xEF\xBB\xBF", 0) == 0) s.erase(0, 3);
        const std::u8string u = mod.filename().u8string(); const std::string who(u.begin(), u.end());
        Reader r{s}; const Json j = r.value(); r.space();
        if (r.bad || r.at != s.size() || j.kind != Json::Table) { told.push_back("Mod " + who + ": rooms/" + name + " has a mistake near character " + std::to_string(r.at)); continue; }
        if (!known)
        {
            if (!tree.read(file)) { told.push_back(std::string("Room ") + name + ": scene tree not understood, no mods"); return 0; }
            known = true; for (auto &e : tree.all) if (tree.word(e.at + kMark) == kDone) return 0;      // built again from the same memory
        }
        auto entry = [&](const std::string &n) { const int i = tree.called(n); if (i < 0) told.push_back("Mod " + who + ": room " + std::string(name, std::strlen(name) - 5) + " has no object '" + n + "'"); return i; };
        if (const Json *hide = j.find("hide")) for (const Json &n : hide->list) if (const int i = entry(n.text); i >= 0)
        {
            // The second placement of an entry counts for its own mesh only: made tiny, the mesh is gone and what hangs on it stays. (Not usable: 0x18, the
            // entry whose mesh is shared, and flag 0x2000 at 0x1c, which is only about marks for the after-image.)
            for (uint32_t k = 0; k < 3; ++k) tree.put<float>(tree.all[i].at + kOwnSize + 4u * k, 1e-4f);
            touched.push_back(i); ++changed;
        }
        if (const Json *moves = j.find("move")) for (auto &[n, m] : moves->table) if (const int i = entry(n); i >= 0)
        {
            double by[3] = {0, 0, 0}; if (const Json *b = m.find("by")) for (size_t k = 0; k < 3 && k < b->list.size(); ++k) by[k] = b->list[k].number;
            const Json *t = m.find("turn"), *g = m.find("size"); const double grow = g ? g->number : 1.0;
            if (!(grow > 0) || !tree.move(i, by, t ? t->number : 0.0, grow)) { told.push_back("Mod " + who + ": '" + n + "' cannot be placed like that"); continue; }
            touched.push_back(i); ++changed;
        }
    }
    for (int i : touched) tree.put<uint32_t>(tree.all[i].at + kMark, kDone);
    return changed;
}

#ifndef MODS_ALONE
void playerNote(const std::string &text);                           // player_menu.cpp
int playerSetting(const char *name, int otherwise);

// Before f_0023a480(scene, ..) runs. Only the two calls out of the room loader f_00275630: the third builds other things than rooms.
void playerModsHook(uint8_t *ram, uint32_t scene, uint32_t from)
{
    static const char *const folder = std::getenv("PS2X_MODS"); if (!folder || !*folder || (from != 0x2758F4u && from != 0x275F24u) || playerSetting("mods", 0) == 0) return;
    auto word = [&](uint32_t a) { uint32_t v = 0; a &= 0x1FFFFFFu; if (a <= 0x1FFFFFCu) std::memcpy(&v, ram + a, 4); return v; };
    const uint32_t file = word(scene + 0x14u) & 0x1FFFFFFu, room = word(word(0x37FE78u) + 4u) & 0x3FFu; if (!file) return;
    std::vector<std::string> told; const int n = modsApply(ram, 0x2000000u, file, room, folder, told);
    std::fprintf(stderr, "[mods] room %x from %x: %d objects changed\n", room, from, n);
    for (auto &t : told) std::fprintf(stderr, "[mods] %s\n", t.c_str());
    if (!told.empty()) playerNote(told.front());
}
#endif
