#include "gs_textures.h"
#include <algorithm>
#include <bitset>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <filesystem>
#include <mutex>
#include <thread>
#include <unordered_map>

const uint32_t *gsLuts(uint32_t &words);                        // gs_soft.cpp: all tables of pixel places in a row
uint32_t gsLutAt(uint32_t psm);

namespace
{
int classOf(uint32_t psm) { return psm == 2 || psm == 10 || psm == 0x32 || psm == 0x3A ? 1 : psm == 0x13 ? 2 : psm == 0x14 ? 3 : 0; }       // 32, 16, 8, 4 bits
bool top(uint32_t psm) { return psm == 0x1B || psm == 0x24 || psm == 0x2C; }
constexpr int kBlockW[4] = {8, 16, 16, 32}, kBlockH[4] = {8, 8, 16, 16};
// The mods' name for a picture, as tools/export_room.py of radiata-godot makes it: SHA-1 of the pixels and "(height, width, 4)", the first 12 digits.
std::string keyOf(const GsPicture &p)
{
    std::vector<uint8_t> b((size_t)p.w * p.h * 4u); std::memcpy(b.data(), p.px.data(), b.size());
    for (char c : "(" + std::to_string(p.h) + ", " + std::to_string(p.w) + ", 4)") b.push_back((uint8_t)c);
    const uint64_t bits = b.size() * 8u; b.push_back(0x80); while (b.size() % 64u != 56u) b.push_back(0); for (int i = 7; i >= 0; --i) b.push_back((uint8_t)(bits >> i * 8));
    const auto turn = [](uint32_t v, int n) { return v << n | v >> (32 - n); }; uint32_t h[5] = {0x67452301u, 0xEFCDAB89u, 0x98BADCFEu, 0x10325476u, 0xC3D2E1F0u};
    for (size_t at = 0; at < b.size(); at += 64)
    {
        uint32_t w[80]; for (int i = 0; i < 16; ++i) { const uint8_t *q = &b[at + i * 4u]; w[i] = (uint32_t)q[0] << 24 | (uint32_t)q[1] << 16 | (uint32_t)q[2] << 8 | q[3]; }
        for (int i = 16; i < 80; ++i) w[i] = turn(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        uint32_t A = h[0], B = h[1], C = h[2], D = h[3], E = h[4];
        for (int i = 0; i < 80; ++i)
        {
            const uint32_t f = i < 20 ? (B & C) | (~B & D) : i < 40 ? B ^ C ^ D : i < 60 ? (B & C) | (B & D) | (C & D) : B ^ C ^ D, k = i < 20 ? 0x5A827999u : i < 40 ? 0x6ED9EBA1u : i < 60 ? 0x8F1BBCDCu : 0xCA62C1D6u;
            const uint32_t t = turn(A, 5) + f + E + k + w[i]; E = D; D = C; C = turn(B, 30); B = A; A = t;
        }
        h[0] += A; h[1] += B; h[2] += C; h[3] += D; h[4] += E;
    }
    char t[20]; std::snprintf(t, sizeof t, "%08x%04x", h[0], h[1] >> 16); return t;
}
// The pictures of the mods; a later folder wins, "off-..." is left out.
std::unordered_map<std::string, std::string> modPictures()
{
    namespace fs = std::filesystem; std::unordered_map<std::string, std::string> r; if (!gsTextureFiles.modsOn || gsTextureFiles.mods.empty()) return r; std::error_code e; std::vector<fs::path> all;
    for (fs::directory_iterator i(gsTextureFiles.mods, e), end; !e && i != end; i.increment(e)) if (i->path().filename().string().rfind("off-", 0) != 0) all.push_back(i->path());
    std::sort(all.begin(), all.end());
    for (const auto &m : all) { std::error_code f; for (fs::directory_iterator i(m / "textures", f), end; !f && i != end; i.increment(f)) { const auto x = i->path().extension(); if (x == ".png" || x == ".PNG") r[i->path().stem().string()] = i->path().string(); } }
    return r;
}
// The pictures models of mods bring along, by the number in their batches.
std::unordered_map<uint32_t, std::string> modelPictures()
{
    namespace fs = std::filesystem; std::unordered_map<uint32_t, std::string> r; if (!gsTextureFiles.modsOn || gsTextureFiles.mods.empty()) return r; std::error_code e;
    for (fs::directory_iterator i(gsTextureFiles.mods, e), end; !e && i != end; i.increment(e))
    {
        if (i->path().filename().string().rfind("off-", 0) == 0) continue;
        std::error_code f; for (fs::directory_iterator k(i->path() / "engine", f), last; !f && k != last; k.increment(f))
        { const std::string n = k->path().stem().string(); if (k->path().extension() == ".png" && n.size() > 9 && n[n.size() - 9] == '-') r[(uint32_t)std::strtoul(n.c_str() + n.size() - 8, nullptr, 16)] = k->path().string(); }
    }
    return r;
}
inline uint64_t mix(uint64_t h, uint64_t v) { h = (h ^ v) * 0x9E3779B97F4A7C15ull; return h ^ h >> 29; }
}

struct GsTextures::Impl
{
    struct Load { uint64_t when = 0, hash = 0; uint32_t blocks = 0; };
    struct Entry { std::string name, file; enum { Nothing, Wanted, Coming, There } is = Nothing; bool saved = false, keyed = false; uint32_t at = 0, size = 0, words = 0; };
    const uint32_t *memory, *luts; uint64_t clock = 1, drawn[2][512] = {}, written[2][16384] = {};      // [1]: the top byte
    std::unordered_map<uint64_t, Load> loads; Load last[2][16384];        // by place and number of blocks; the last one that begins there
    std::unordered_map<uint64_t, uint32_t> numbers; std::vector<Entry> entries{1}; std::unordered_map<std::string, std::string> files, byKey; std::unordered_map<uint32_t, uint32_t> owned; int ownedFor = -1; bool mods = false, replace = false, onlyModels = false; uint32_t poolTop = 0; std::deque<uint32_t> inPool;
    struct Place { std::vector<uint32_t> blocks; std::vector<uint16_t> pages; }; std::unordered_map<uint64_t, Place> places; const Place *place = nullptr; const bool log = std::getenv("PS2X_TEXLOG") != nullptr; double ms = 0; uint64_t asked = 0, count = 0, bytes = 0; int shown = 0;
    struct Job { std::string path; uint32_t entry; GsPicture p; }; struct Come { uint32_t entry; int w, h; std::vector<uint32_t> px; };
    std::thread thread; std::mutex lock; std::condition_variable go; std::deque<Job> jobs; std::deque<Come> came; bool quit = false;

    uint32_t at(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const       // in units of the format; see gs_kernels.hlsl
    {
        const uint32_t *l = luts + gsLutAt(psm);
        switch (classOf(psm))
        {
            case 0: return (base * 64 + ((y >> 5) * bw + (x >> 6)) * 2048 + l[(y & 31) << 7 | (x & 63)]) & 0xFFFFF;
            case 1: return (base * 128 + ((y >> 6) * bw + (x >> 6)) * 4096 + l[(y & 63) << 7 | (x & 63)]) & 0x1FFFFF;
            case 2: return (base * 256 + ((y >> 6) * (bw >> 1) + (x >> 7)) * 8192 + l[(y & 63) << 7 | (x & 127)]) & 0x3FFFFF;
            default: return (base * 512 + ((y >> 7) * (bw >> 1) + (x >> 7)) * 16384 + l[(y & 127) << 7 | (x & 127)]) & 0x7FFFFF;
        }
    }
    void list(uint32_t psm, uint32_t base, uint32_t bw, int w, int h)     // the blocks it lies in
    {
        Place &p = places[(uint64_t)base | (uint64_t)bw << 14 | (uint64_t)psm << 20 | (uint64_t)w << 26 | (uint64_t)h << 38]; place = &p; if (!p.blocks.empty() || w < 1 || h < 1) return;
        const int c = classOf(psm); std::bitset<512> in;
        for (int y = 0; y < h; y += kBlockH[c]) for (int x = 0; x < w; x += kBlockW[c]) { const uint32_t i = at(psm, base, bw, (uint32_t)x, (uint32_t)y), b = (c == 0 ? i : i >> c) >> 6; p.blocks.push_back(b); in.set(b >> 5); }
        for (int i = 0; i < 512; ++i) if (in[i]) p.pages.push_back((uint16_t)i);
    }
    // The order of the blocks does not matter, only the place of each: a load and the texture made of it have the same blocks in another order.
    uint64_t hash(uint32_t base, bool top)
    {
        const uint64_t mask = top ? 0xFF000000FF000000ull : ~0ull;
        const auto &blocks = place->blocks; uint64_t sum = blocks.size(); for (uint32_t b : blocks) { const uint32_t *p = memory + b * 64u; uint64_t h = ((b - base) & 16383u) + 1u, k[4] = {h, h + 1, h + 2, h + 3}, v[4];
          for (int i = 0; i < 64; i += 8) { std::memcpy(v, p + i, 32); for (int j = 0; j < 4; ++j) k[j] = mix(k[j], v[j] & mask); }     // four at once: they do not wait for each other
          h = mix(mix(k[0], k[1]), mix(k[2], k[3])); sum += h ^ h >> 32; }
        ++count; bytes += blocks.size() * 256u; return sum ? sum : 1;
    }
    void job(Job &&j) { std::lock_guard<std::mutex> l(lock); jobs.push_back(std::move(j)); if (!thread.joinable()) thread = std::thread([this] { work(); }); go.notify_one(); }
    void work()
    {
        std::unique_lock<std::mutex> l(lock);
        for (;;)
        {
            go.wait(l, [this] { return quit || !jobs.empty(); }); if (quit && (jobs.empty() || jobs.front().p.px.empty())) return;
            Job j = std::move(jobs.front()); jobs.pop_front(); l.unlock(); std::error_code e;
            if (!j.p.px.empty())
            { if (!std::filesystem::exists(j.path, e)) { std::filesystem::create_directories(std::filesystem::path(j.path).parent_path(), e); if (!gsTextureFiles.save(j.path, j.p)) std::fprintf(stderr, "[textures] cannot write %s\n", j.path.c_str()); } l.lock(); continue; }
            Come c{j.entry, 0, 0, {}}; GsPicture p;
            if (!gsTextureFiles.load(j.path, p) || p.w < 1 || p.h < 1 || p.w > 8192 || p.h > 8192) std::fprintf(stderr, "[textures] cannot use %s\n", j.path.c_str());
            else
            {
                c.w = p.w; c.h = p.h; c.px = std::move(p.px); for (uint32_t &v : c.px) v = (v & 0xFFFFFF) | ((v >> 24) * 128u + 127u) / 255u << 24;
                size_t from = 0; for (int w = p.w, h = p.h; w > 1 || h > 1;)     // half as large, again and again
                {
                    const int W = std::max(w / 2, 1), H = std::max(h / 2, 1); const size_t to = c.px.size(); c.px.resize(to + (size_t)W * H);
                    for (int y = 0; y < H; ++y) for (int x = 0; x < W; ++x)
                    {
                        uint32_t sum[4] = {}, clear[3] = {}; for (int k = 0; k < 4; ++k) { const uint32_t v = c.px[from + (size_t)std::min(y * 2 + k / 2, h - 1) * w + std::min(x * 2 + k % 2, w - 1)], a = v >> 24; sum[3] += a; for (int i = 0; i < 3; ++i) { sum[i] += (v >> i * 8 & 255) * a; clear[i] += v >> i * 8 & 255; } }
                        uint32_t o = (sum[3] + 2) / 4 << 24; for (int i = 0; i < 3; ++i) o |= (sum[3] ? (sum[i] + sum[3] / 2) / sum[3] : (clear[i] + 2) / 4) << i * 8; c.px[to + (size_t)y * W + x] = o;        // what is transparent has no say in the colour
                    }
                    from = to; w = W; h = H;
                }
            }
            l.lock(); came.push_back(std::move(c));
        }
    }
    void readFolder()                                           // which replacements are there: the two numbers at the start of a file's name count, the rest is free
    {
        std::error_code e; for (std::filesystem::recursive_directory_iterator i(gsTextureFiles.folder + "/replace", e), end; !e && i != end; i.increment(e))
        { const std::string n = i->path().stem().string(), x = i->path().extension().string(); if (n.size() >= 25 && n[16] == '-' && (x == ".png" || x == ".PNG")) files[n.substr(0, 25)] = i->path().string(); }
        std::fprintf(stderr, "[textures] %zu replacements in %s/replace\n", files.size(), gsTextureFiles.folder.c_str());
    }
};

GsTextures::GsTextures(const uint32_t *memory, bool replace, bool onlyModels) : m(new Impl) { uint32_t n; m->memory = memory; m->luts = gsLuts(n); m->mods = gsTextureFiles.modsOn; m->replace = replace; m->onlyModels = onlyModels; if (replace && !onlyModels) { m->readFolder(); m->byKey = modPictures(); if (m->mods) std::fprintf(stderr, "[textures] %zu pictures in mods\n", m->byKey.size()); } }
bool GsTextures::withMods() const { return m->mods; } bool GsTextures::onlyModels() const { return m->onlyModels; }
GsTextures::~GsTextures() { { std::lock_guard<std::mutex> l(m->lock); m->quit = true; } m->go.notify_all(); if (m->thread.joinable()) m->thread.join(); }
bool GsTextures::any(bool onlyModels) { if (!modelPictures().empty()) return true; if (onlyModels) return false; if (!modPictures().empty()) return true; std::error_code e; for (std::filesystem::recursive_directory_iterator i(gsTextureFiles.folder + "/replace", e), end; !e && i != end; i.increment(e)) { const auto x = i->path().extension(); if (x == ".png" || x == ".PNG") return true; } return false; }
void GsTextures::forget() { m->loads.clear(); for (auto &t : m->last) std::fill(std::begin(t), std::end(t), Impl::Load{}); for (auto &t : m->drawn) std::fill(std::begin(t), std::end(t), 0ull); }
void GsTextures::drew(const std::array<uint64_t, 16> &pages) { ++m->clock; for (int i = 0; i < 1024; ++i) if (pages[i >> 6] >> (i & 63) & 1u) m->drawn[i >> 9][i & 511] = m->clock; }

void GsTextures::loaded(uint32_t psm, uint32_t base, uint32_t bw, int x, int y, int w, int h)
{
    const auto t0 = std::chrono::steady_clock::now(); ++m->clock; m->list(psm, base, bw, w, h); const bool high = top(psm);
    if (x == 0 && y == 0) { const Impl::Load l{m->clock, m->hash(base, high), (uint32_t)m->place->blocks.size()}; m->loads[(uint64_t)high << 63 | (uint64_t)base << 32 | l.blocks] = l; m->last[high][base & 16383u] = l; }
    for (uint32_t b : m->place->blocks) { m->written[1][b] = m->clock; if (!high) m->written[0][b] = m->clock; }
    m->ms += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
}

uint32_t GsTextures::see(const Asked &asked, uint32_t &size)
{
    Asked a = asked; const bool high = top(a.psm); const int c = classOf(a.psm); if (c < 2 && !high) return 0; if (high && !m->last[1][a.base & 16383u].when) return 0;      // most often the picture itself, read for the cel shading
    const bool wide = a.psm == 0x13 || a.psm == 0x1B; const int row = kBlockW[c] * kBlockH[c];
    const auto t0 = std::chrono::steady_clock::now(); a.w = std::min(a.w, (int)std::max(1u, a.bw) * 64); ++m->asked; m->list(a.psm, a.base, a.bw, a.w, a.h);
    const auto drawnSince = [&](uint64_t when) { return std::any_of(m->place->pages.begin(), m->place->pages.end(), [&](uint32_t p) { return m->drawn[1][p] > when || (!high && m->drawn[0][p] > when); }); };
    Impl::Load k; const uint64_t key = (uint64_t)high << 63 | (uint64_t)a.base << 32 | m->place->blocks.size(); const auto found = m->loads.find(key); if (found != m->loads.end()) k = found->second;
    if (const Impl::Load &l = m->last[high][a.base & 16383u]; (high ? l.when > k.when : k.when == 0) && l.when && l.blocks < m->place->blocks.size() && l.blocks * (uint32_t)row % (uint32_t)a.w == 0 && l.blocks * (uint32_t)row >= (uint32_t)a.w * (uint32_t)a.h / 2u)        // the game says 256 lines and loads 192
    { k = l; a.h = (int)(l.blocks * (uint32_t)row / (uint32_t)a.w); m->list(a.psm, a.base, a.bw, a.w, a.h); if (m->place->blocks.size() != l.blocks) return 0; }
    if (k.when == 0) { if (high || drawnSince(0)) return 0; k = {++m->clock, m->hash(a.base, false), (uint32_t)m->place->blocks.size()}; m->loads[key] = k; }       // loaded before we looked, as after a save was loaded: what is there now
    else if (drawnSince(k.when)) return 0;
    size = (uint32_t)a.w | (uint32_t)a.h << 16;
    const int n = wide ? 256 : 16; uint64_t p = 0; for (int i = 0; i < n; i += 2) p = mix(p, (uint64_t)a.palette[i] | (uint64_t)a.palette[i + 1] << 32);
    const uint64_t hash = mix(k.hash, (uint64_t)a.w << 32 | (uint64_t)a.h << 8 | a.psm); const uint32_t pal = (uint32_t)(p ^ p >> 32); uint32_t &number = m->numbers[mix(hash, pal)];
    if (number == 0)
    {
        number = (uint32_t)m->entries.size(); Impl::Entry e; char t[64]; std::snprintf(t, sizeof t, "%016llx-%08x", (unsigned long long)hash, pal); e.name = t; if (const auto f = m->files.find(e.name); f != m->files.end()) { e.file = f->second; e.is = Impl::Entry::Wanted; } m->entries.push_back(e);
    }
    Impl::Entry &e = m->entries[number];
    const bool save = gsTextureFiles.mode == 2 && !e.saved && gsTextureFiles.save, ask = !e.keyed && !m->byKey.empty() && e.file.empty();
    if ((save || ask) && std::none_of(m->place->blocks.begin(), m->place->blocks.end(), [&](uint32_t b) { return m->written[high][b] > k.when; }))      // only while it is all there
    {
        GsPicture q; q.w = a.w; q.h = a.h; q.px.resize((size_t)a.w * a.h);
        for (int y = 0; y < a.h; ++y) for (int x = 0; x < a.w; ++x)
        { const uint32_t i = m->at(a.psm, a.base, a.bw, (uint32_t)x, (uint32_t)y), v = a.palette[a.psm == 0x1B ? m->memory[i] >> 24 : a.psm == 0x24 ? m->memory[i] >> 24 & 15 : a.psm == 0x2C ? m->memory[i] >> 28 : c == 2 ? m->memory[i >> 2] >> (i & 3) * 8 & 255 : m->memory[i >> 3] >> (i & 7) * 4 & 15]; q.px[(size_t)y * a.w + x] = (v & 0xFFFFFF) | std::min(255u, (v >> 24) * 255u / 128u) << 24; }
        if (ask)
        {
            e.keyed = true; const std::string key = keyOf(q); const auto f = m->byKey.find(key); if (f != m->byKey.end()) { e.file = f->second; e.is = Impl::Entry::Wanted; }
            if (m->log) std::fprintf(stderr, "[textures] key %s %s %dx%d psm %x%s\n", key.c_str(), e.name.c_str(), a.w, a.h, a.psm, f != m->byKey.end() ? " replaced" : "");
        }
        if (save) { e.saved = true; m->job({gsTextureFiles.folder + "/saved/" + e.name + "-" + std::to_string(a.w) + "x" + std::to_string(a.h) + ".png", 0, std::move(q)}); }
    }
    m->ms += std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count(); return number;
}

uint32_t GsTextures::own(uint32_t key)
{
    if (!m->replace) return 0;
    if (const int now = gsTextureFiles.models; now != m->ownedFor)        // new models: new pictures; those known keep their number
    {
        m->ownedFor = now; for (auto i = m->owned.begin(); i != m->owned.end();) if (i->second == 0) i = m->owned.erase(i); else ++i;
        for (const auto &[k, path] : modelPictures()) if (!m->owned.count(k)) { m->owned[k] = (uint32_t)m->entries.size(); Impl::Entry e; e.name = "model"; e.file = path; e.is = Impl::Entry::Wanted; e.saved = e.keyed = true; m->entries.push_back(e); }
    }
    const auto [i, missing] = m->owned.try_emplace(key, 0u); if (missing) std::fprintf(stderr, "[textures] a model asks for the picture %08x, which is not there\n", key); return i->second;
}

GsTextures::Found GsTextures::find(uint32_t number)
{
    if (!number || number >= m->entries.size()) return {}; Impl::Entry &e = m->entries[number]; if (e.is == Impl::Entry::There) return {e.at + 1u, e.size};
    if (e.is == Impl::Entry::Wanted && gsTextureFiles.load) { e.is = Impl::Entry::Coming; m->job({e.file, number, {}}); } return {};
}

bool GsTextures::next(Ready &r)
{
    Impl::Come c; { std::lock_guard<std::mutex> l(m->lock); if (m->came.empty()) return false; c = std::move(m->came.front()); m->came.pop_front(); }
    Impl::Entry &e = m->entries[c.entry]; const uint32_t n = (uint32_t)c.px.size(); if (n == 0 || n > kPool) { e.is = Impl::Entry::Nothing; r.px.clear(); return true; }
    if (m->poolTop + n > kPool) m->poolTop = 0; const uint32_t from = m->poolTop, to = from + n;       // round and round: the oldest make room
    for (auto i = m->inPool.begin(); i != m->inPool.end();) { Impl::Entry &o = m->entries[*i]; if (o.at < to && o.at + o.words > from) { o.is = Impl::Entry::Wanted; i = m->inPool.erase(i); } else ++i; }
    m->poolTop = to; e.at = from; e.words = n; e.size = (uint32_t)c.w | (uint32_t)c.h << 16; e.is = Impl::Entry::There; m->inPool.push_back(c.entry); r.at = from; r.px = std::move(c.px); return true;
}

void GsTextures::picture()
{
    if (!m->log || ++m->shown < 300) return;
    std::fprintf(stderr, "[textures] a picture: %.2f ms, %.0f chosen, %.0f loaded (%.0f KB); %zu different so far, %zu on the card\n", m->ms / m->shown, (double)m->asked / m->shown, (double)m->count / m->shown, m->bytes / 1024.0 / m->shown, m->entries.size() - 1u, m->inPool.size());
    m->ms = 0; m->asked = m->count = m->bytes = 0; m->shown = 0;
}
