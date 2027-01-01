// Changed models from mods, in the game's own picture.
//
// The game never copies a mesh to draw it: its list for the vector unit names every batch of it by address (a REF tag). ps2_memory.cpp asks here when it
// follows such a tag, and gets other batches to send if a mod has some. The game's memory stays as it is, so a changed mesh may be larger than its original.
//
// Files: <PS2X_MODS>/<mod>/engine/*.rmp, written by radiata-godot/tools/engine_model.py. Setting "mods" 1; folders that begin with "off-" do not count.
// Looked for again every second, so a model that was just saved shows up in the running game.
//   "RMP2", u32 entries; an entry: the first 64 bytes of the original batch, u32 from, to (bytes of it that are compared as well), u64 their sum,
//   i32 near + 64 bytes: when another mesh of the file has the same batch, what must stand that far from this one (0: nothing to compare),
//   u32 number of new batches, then for each u32 length and the batch itself. Batches: radiata-godot/docs/formats.md.
// Then, if a face moves: "MOVE", u32 blocks; a block: u32 entry, its new batch, 4 = decimals or 2 = whole numbers, corners; a corner: u32 its place in the new batch,
//   3 x i32 how far from the original batch three original corners stand, 3 x f32 how much of each, 3 x f32 what is added. The game moves the corners of a face in its memory
//   (blinking, talking); each new corner follows three of them.
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <string>
#include <unordered_map>
#include <vector>

#include "../../../gssoft/gs_textures.h"
int playerSetting(const char *name, int otherwise);

namespace
{
constexpr size_t kHead = 64, kRows = 80, kRowsSize = 14 * 16;
struct Corner { uint32_t at; int32_t from[3]; float share[3], base[3]; };
struct Moves { uint32_t size = 0; std::vector<Corner> corners; };
struct Entry { uint8_t head[kHead], other[kHead]; uint32_t from, to; int32_t near_; uint64_t sum; std::vector<std::vector<uint8_t>> batches; std::vector<Moves> moves; };
using Table = std::unordered_multimap<uint64_t, Entry>;

uint64_t sumOf(const uint8_t *p, size_t n) { uint64_t h = 14695981039346656037ull; for (size_t i = 0; i < n; ++i) h = (h ^ p[i]) * 1099511628211ull; return h; }
uint64_t firstOf(const uint8_t *p) { uint64_t a, b; std::memcpy(&a, p, 8); std::memcpy(&b, p + 8, 8); return a ^ b * 0x9E3779B97F4A7C15ull; }   // length, corners and four numbers that differ from batch to batch

bool read(const std::filesystem::path &file, Table &out)
{
    std::ifstream f(file, std::ios::binary); const std::vector<uint8_t> b((std::istreambuf_iterator<char>(f)), {});
    size_t at = 8; uint32_t count = 0; if (b.size() < 8 || std::memcmp(b.data(), "RMP2", 4) != 0) return false;
    std::memcpy(&count, b.data() + 4, 4); std::vector<Entry> t;
    auto word = [&](uint32_t &v) { if (b.size() - at < 4) return false; std::memcpy(&v, b.data() + at, 4); at += 4; return true; };
    for (uint32_t i = 0; i < count; ++i)
    {
        Entry e; uint32_t n = 0; if (b.size() - at < kHead) return false;
        std::memcpy(e.head, b.data() + at, kHead); at += kHead; if (!word(e.from) || !word(e.to) || b.size() - at < 12 + kHead) return false;
        std::memcpy(&e.sum, b.data() + at, 8); std::memcpy(&e.near_, b.data() + at + 8, 4); std::memcpy(e.other, b.data() + at + 12, kHead); at += 12 + kHead; if (!word(n) || e.from > e.to) return false;
        for (uint32_t k = 0; k < n; ++k)
        {
            uint32_t size = 0; if (!word(size) || size % 16u != 0u || b.size() - at < size) return false;
            e.batches.emplace_back(b.begin() + (std::ptrdiff_t)at, b.begin() + (std::ptrdiff_t)(at + size)); at += size;
        }
        t.push_back(std::move(e));
    }
    if (b.size() - at >= 8 && std::memcmp(b.data() + at, "MOVE", 4) == 0)
    {
        at += 4; uint32_t blocks = 0; word(blocks);
        for (uint32_t i = 0; i < blocks; ++i)
        {
            uint32_t entry, batch, size, n; if (!word(entry) || !word(batch) || !word(size) || !word(n) || entry >= t.size() || batch >= t[entry].batches.size() || (size != 4u && size != 2u) || (b.size() - at) / sizeof(Corner) < n) return false;
            t[entry].moves.resize(t[entry].batches.size()); Moves &m = t[entry].moves[batch]; m.size = size; m.corners.resize(n); std::memcpy(m.corners.data(), b.data() + at, n * sizeof(Corner)); at += n * sizeof(Corner);
            for (const Corner &c : m.corners) if (c.at > t[entry].batches[batch].size() || t[entry].batches[batch].size() - c.at < size * 3u) return false;
        }
    }
    for (Entry &e : t) out.emplace(firstOf(e.head), std::move(e));
    return at == b.size();
}

// new corners of a face: where the original ones stand at this moment
void follow(const Moves &m, uint8_t *batch, const uint8_t *data, const uint8_t *ram, uint32_t ramSize)
{
    const int64_t here = data - ram;
    for (const Corner &c : m.corners)
    {
        float p[3] = {c.base[0], c.base[1], c.base[2]}; bool good = true;
        for (int k = 0; k < 3 && good; ++k)
        {
            if (c.share[k] == 0.0f) continue;
            const int64_t a = here + c.from[k]; if (a < 0 || a + 12 > (int64_t)ramSize) { good = false; break; }
            for (int j = 0; j < 3; ++j) if (m.size == 4u) { float v; std::memcpy(&v, ram + a + j * 4, 4); p[j] += v * c.share[k]; } else { int16_t v; std::memcpy(&v, ram + a + j * 2, 2); p[j] += (float)v * c.share[k]; }
        }
        if (!good) continue;
        for (int j = 0; j < 3; ++j) if (m.size == 4u) std::memcpy(batch + c.at + j * 4, &p[j], 4); else { const int16_t v = (int16_t)std::lround(std::fmin(std::fmax(p[j], -32768.0f), 32767.0f)); std::memcpy(batch + c.at + j * 2, &v, 2); }
    }
}

struct Models
{
    Table table; std::string known; std::chrono::steady_clock::time_point next{};
    void look()
    {
        namespace fs = std::filesystem; const auto now = std::chrono::steady_clock::now(); if (now < next) return; next = now + std::chrono::seconds(1);
        static const char *const folder = std::getenv("PS2X_MODS"); std::map<std::u8string, fs::path> files; std::string all; std::error_code no;
        if (folder && *folder && playerSetting("mods", 0) != 0)
            for (fs::directory_iterator it(fs::path(std::u8string(folder, folder + std::strlen(folder))), no), end; !no && it != end; it.increment(no))
            {
                if (it->path().filename().u8string().rfind(u8"off-", 0) == 0) continue;
                std::error_code none; for (fs::directory_iterator f(it->path() / "engine", none), last; !none && f != last; f.increment(none))
                    if (f->path().extension() == ".rmp")
                    {
                        std::error_code e; const auto when = fs::last_write_time(f->path(), e).time_since_epoch().count(); const auto size = fs::file_size(f->path(), e); if (e) continue;
                        const std::u8string name = f->path().u8string(); files.emplace(name, f->path()); all += std::string(name.begin(), name.end()) + ' ' + std::to_string(when) + ' ' + std::to_string(size) + '\n';
                    }
            }
        if (all == known) return;
        known = all; table.clear();
        struct Told { ~Told() { ++gsTextureFiles.models; } } told;      // at the end: their pictures are looked for now
        for (auto &[name, path] : files) { const size_t before = table.size(); const bool ok = read(path, table); std::fprintf(stderr, "[models] %s: %zu batches%s\n", std::string(name.begin(), name.end()).c_str(), table.size() - before, ok ? "" : ", the file is damaged"); }
    }
} s_models;
}

// data: the batch the tag names, rows of 16 bytes; after: the tags that follow in the same memory, room: how many bytes of them there are. ram for the data they name.
// true = the new batches are in out. Between two of them stands what the game puts behind this one: sometimes 15 rows by address, always one row with the start command.
// That command is 150000dc for the first batch of a mesh, 140000ee for a later one with a new picture and 14000110 for one that goes on; so the first new batch
// gets the game's command, those after it 14000110, or 140000ee with a picture of their own. The 15 rows are the 14 of a new picture again, with the places filled in. The vector unit fills two halves of its memory in turn, and each half needs the 15 rows once after a new picture. The game's own row comes once more at the end, therefore *skip says how many tags the caller leaves out.
static bool model(const uint8_t *ram, uint32_t ramSize, const uint8_t *data, uint32_t rows, const uint8_t *after, uint32_t room, std::vector<uint8_t> &out, uint32_t *skip)
{
    *skip = 0; s_models.look(); if (s_models.table.empty() || rows * 16u < kHead) return false;
    static const uint8_t *last = nullptr; static uint32_t lastSize = 0;        // the 15 rows this mesh was given most recently
    if (uint32_t t[2]; room >= 16u) { std::memcpy(t, after, 8); if (t[0] == 0x3000000Fu && (t[1] & 0x1FFFFFFu) + 240u <= ramSize) { last = ram + (t[1] & 0x1FFFFFFu); lastSize = 240u; } }
    auto [a, b] = s_models.table.equal_range(firstOf(data)); const Entry *found = nullptr;
    for (; a != b; ++a) if (const Entry &e = a->second; std::memcmp(e.head, data, kHead) == 0 && e.to <= rows * 16u && sumOf(data + e.from, e.to - e.from) == e.sum)
    {
        const int64_t other = (data - ram) + (int64_t)e.near_; if (e.near_ && (other < 0 || other + (int64_t)kHead > (int64_t)ramSize || std::memcmp(ram + other, e.other, kHead) != 0)) continue;
        found = &e;
    }
    if (!found) return false;
    const uint8_t *shared = nullptr, *start = nullptr; uint32_t at = 0, sharedSize = 0; uint32_t w[8];
    if (room >= 16u) { std::memcpy(w, after, 16); if (w[0] >> 16 == 0x3000u && (w[0] & 0xFFFFu) <= 64u && (w[1] & 0x1FFFFFFu) + (w[0] & 0xFFFFu) * 16u <= ramSize) { shared = ram + (w[1] & 0x1FFFFFFu); sharedSize = (w[0] & 0xFFFFu) * 16u; at = 16u; } }
    if (room >= at + 32u) { std::memcpy(w, after + at, 32); if (w[0] == 0x10000001u && (w[7] >> 24 == 0x14u || w[7] >> 24 == 0x15u)) start = after + at + 16u; }
    if (found->batches.size() > 1 && !start) { static int told = 0; if (told++ < 5) std::fprintf(stderr, "[models] a batch is followed by something unknown: %08x %08x, original kept\n", w[0], w[1]); return false; }
    bool pictureBefore = false; const uint8_t *named = nullptr;       // the last new batch that brought picture rows
    for (size_t i = 0; i < found->batches.size(); ++i)
    {
        const size_t begin = out.size(); const std::vector<uint8_t> &b = found->batches[i]; out.insert(out.end(), b.begin(), b.end());
        if (i < found->moves.size() && found->moves[i].size) follow(found->moves[i], out.data() + begin, data, ram, ramSize);
        // The 14 rows of a new picture: the game writes into them where in the graphics memory the picture lies at the moment, so they are the running game's.
        uint32_t has = 0, had = 0; if (b.size() >= kRows + kRowsSize) { std::memcpy(&has, b.data() + kRows - 4, 4); std::memcpy(&had, data + kRows - 4, 4); }
        if (has == 0x6C0E8007u && had == has && rows * 16u >= kRows + kRowsSize) {
            std::memcpy(out.data() + begin + kRows, data + kRows, kRowsSize);
        }
        if (found->batches.size() == 1) break;
        // as the game does it: a batch with a new picture and the one after it, so that both halves have them
        const bool picture = has == 0x6C0E8007u; if (i == 0 ? shared != nullptr : picture || pictureBefore) 
        {
            if (picture) named = b.data() + kRows; const size_t here = out.size();
            if (shared) out.insert(out.end(), shared, shared + sharedSize); else if (last) out.insert(out.end(), last, last + lastSize);
            for (size_t r = 0; named && r < kRowsSize && here + 16 + r + 16 <= out.size(); r += 16)     // a picture of the mod's own stands where the chip does not look, see gs_soft.cpp
            { uint32_t name; std::memcpy(&name, named + r + 8, 4); if (name >> 8 == 0x524D50u) std::memcpy(out.data() + here + 16 + r + 8, named + r + 8, 8); }
        }
        pictureBefore = picture;
        uint32_t go[4]; std::memcpy(go, start, 16); if (i) go[3] = has == 0x6C0E8007u ? 0x140000EEu : 0x14000110u;
        const uint8_t *g = reinterpret_cast<const uint8_t *>(go); out.insert(out.end(), g, g + 16); *skip = shared ? 2u : 1u;
    }
    return true;
}

bool playerModel(const uint8_t *ram, uint32_t ramSize, const uint8_t *data, uint32_t rows, const uint8_t *after, uint32_t room, std::vector<uint8_t> &out, uint32_t *skip)
{
    static const bool timed = std::getenv("PS2X_MODELTIME") != nullptr; if (!timed) return model(ram, ramSize, data, rows, after, room, out, skip);      // PS2X_MODELTIME=1: what it costs
    static long long ns = 0, asked = 0, changed = 0; const size_t size = out.size(); const auto a = std::chrono::steady_clock::now(); const bool yes = model(ram, ramSize, data, rows, after, room, out, skip);
    static long long other = 0, longer = 0; if (yes) { const size_t n = rows * 16u, had = out.size() - size; other += had != n || std::memcmp(out.data() + size, data, n) != 0; longer += (long long)had - (long long)n; }
    ns += (std::chrono::steady_clock::now() - a).count(); changed += yes; if (++asked % 100000 == 0) { std::fprintf(stderr, "[models] 100000 references, %lld changed, %lld of them other bytes, %lld bytes longer, %.1f ms together\n", changed, other, longer, ns / 1e6); ns = changed = other = longer = 0; }
    return yes;
}
