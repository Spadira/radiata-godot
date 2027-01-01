// Drawing on the graphics card, the part that Vulkan and Direct3D 12 share. GsSoft reads the packets and decides what can be drawn together;
// this turns the queue into lists for the compute programs in gs_kernels.hlsl; gs_vulkan.cpp and gs_d3d12.cpp only carry them out.
// The card holds the chip's 4 MB once for each shifted picture (scale x scale). Who has the newest version is known by page of 8 KB:
//   m_own    the card has drawn there      m_stale  our memory is older than the card's      m_dirty  the card's is older than ours
#include <cstdlib>
#include "gs_gpu.h"
#include <algorithm>
#include <cmath>
#include <chrono>
#include <cstring>

const uint32_t *gsLuts(uint32_t &words);                        // gs_soft.cpp: all tables of pixel places in a row
uint32_t gsLutAt(uint32_t psm);

namespace
{
constexpr uint32_t kState = 42, kPrim = 52;
inline uint32_t raw(float f) { uint32_t u; std::memcpy(&u, &f, 4); return u; }
inline void raw(uint32_t *to, double d) { std::memcpy(to, &d, 8); }
GsSoft::Pages both(const std::bitset<512> &s) { GsSoft::Pages p{}; for (int i = 0; i < 512; ++i) if (s[i]) { p[i >> 6] |= 1ull << (i & 63); p[8 + (i >> 6)] |= 1ull << (i & 63); } return p; }
inline int ceil16(int v) { return (v + 15) >> 4; }
}

std::unique_ptr<GsGpu> GsGpu::make(const char *kind, int scale, std::string &why)
{
    std::unique_ptr<GsGpu> g(new GsGpu); g->m_n = std::clamp(scale, 1, 4); uint32_t words = 0; const uint32_t *luts = gsLuts(words);
    if (std::string(kind) == "vulkan") g->m_device.reset(gsVulkanDevice(g->m_n * g->m_n, luts, words, why)); else if (std::string(kind) == "d3d12") g->m_device.reset(gsD3d12Device(g->m_n * g->m_n, luts, words, why)); else why = "no such renderer";
    if (!g->m_device) return nullptr;
    g->allNew(); return g;
}

// What was changed on our side goes to the card, to all its copies. Neighbouring pages in one piece.
void GsGpu::sendPages()
{
    if (m_dirty.none()) return;
    std::vector<uint32_t> pages; for (uint32_t p = 0; p < 512; ++p) if (m_dirty[p]) pages.push_back(p);
    m_dirty.reset(); counts.sentPages += pages.size();
    uint32_t word; uint8_t *to = m_device->reserve((uint32_t)pages.size() * 8192u, word); std::vector<GsDevice::Region> r;
    for (size_t i = 0; i < pages.size(); ++i) std::memcpy(to + i * 8192u, m_memory + pages[i] * 2048u, 8192u);
    for (int k = 0; k < m_n * m_n; ++k) for (size_t i = 0; i < pages.size();)
    {
        size_t e = i + 1; while (e < pages.size() && pages[e] == pages[e - 1] + 1u) ++e;
        r.push_back({word * 4u + (uint32_t)i * 8192u, ((uint32_t)k << 22) + pages[i] * 8192u, (uint32_t)(e - i) * 8192u}); i = e;
    }
    m_device->send(GsDevice::Vram, r);
}

// The other way: pages the game, a palette or a copy is about to read. The slow part is waiting for the card.
void GsGpu::doValid(uint32_t *memory, const Set &pages)
{
    const Set need = pages & m_stale; if (need.none()) return;
    std::vector<GsDevice::Region> r; std::vector<uint32_t> list; for (uint32_t p = 0; p < 512; ++p) if (need[p]) { r.push_back({p * 8192u, (uint32_t)list.size() * 8192u, 8192u}); list.push_back(p); }
    ++counts.reads; counts.readPages += list.size(); const uint8_t *from = m_device->read(GsDevice::Vram, r);
    for (size_t i = 0; i < list.size(); ++i) std::memcpy(memory + list[i] * 2048u, from + i * 8192u, 8192u);
    m_stale &= ~need;
}

// A queue becomes: the primitives (kPrim words each), the states (kState words), palettes, and for every tile of 16 x 16 pixels the list of
// primitives that touch it, in their order. One group of the program does one tile and goes through its list, so the order is the console's.
// own: a primitive reads the pixel it writes. alone: it reads its neighbours, so it gets a copy of the pages as they were before (Snap).
// Whoever changes the layout here has to change gs_kernels.hlsl, and then run kernels.bat.
void GsGpu::doDraw(const std::vector<GsSoft::Prim> &prims, const std::vector<std::unique_ptr<GsSoft::State>> &states, const std::vector<std::unique_ptr<uint32_t[]>> &palettes, const GsSoft::Pages &written, bool own, bool alone)
{
    using State = GsSoft::State; using Vertex = GsSoft::Vertex;
    sendPages(); m_pairs.clear(); m_words.clear(); m_count.assign(128u * 128u, 0u); m_used.clear(); const int over = (m_n - 1) * 16 / m_n, inst = m_n * m_n; uint32_t made = 0; bool depth = false;
    const auto add = [&](const GsSoft::Prim &p, uint32_t kind, int rx, int ry, double z, double zx, double zy, const float *v, const float *dx, const float *dy, const uint32_t *edge, const int64_t *plane, int x0, int y0, int x1, int y1) {
        const State &s = *p.st; x0 = std::max(x0, s.scx0); y0 = std::max(y0, s.scy0); x1 = std::min({x1, s.scx1, 2048}); y1 = std::min({y1, s.scy1, 2048}); if (x0 >= x1 || y0 >= y1) return;
        const size_t at = m_words.size(); m_words.resize(at + kPrim); uint32_t *w = &m_words[at];
        w[0] = s.index; w[1] = kind | (uint32_t)p.shifted << 4; w[2] = (uint32_t)rx; w[3] = (uint32_t)ry; w[4] = (uint32_t)s.scx0; w[5] = (uint32_t)s.scx1; w[6] = (uint32_t)s.scy0; w[7] = (uint32_t)s.scy1;
        raw(w + 8, z); raw(w + 10, zx); raw(w + 12, zy); std::memcpy(w + 14, edge, 48); for (int i = 0; i < 8; ++i) { w[28 + i] = raw(v[i]); w[36 + i] = raw(dx[i]); w[44 + i] = raw(dy[i]); }
        depth |= s.zTest || s.zWrite; const int reach = p.shifted ? 240 + over : 240;
        for (int ty = y0 >> 4; ty <= (y1 - 1) >> 4; ++ty) for (int tx = x0 >> 4; tx <= (x1 - 1) >> 4; ++tx)
        {
            if (plane)                                          // does the triangle touch the tile at all?
            {
                bool out = false;
                for (int i = 0; i < 3 && !out; ++i) { const int64_t ex = (int)edge[i * 4], ey = (int)edge[i * 4 + 1]; out = ex * (ty * 256 + (ex > 0 ? reach : 0)) - ey * (tx * 256 + (ey < 0 ? reach : 0)) + plane[i] < 0; }
                if (out) continue;
            }
            const uint32_t t = (uint32_t)(ty << 7 | tx); if (m_count[t]++ == 0u) m_used.push_back(t); m_pairs.push_back({t, made});
        }
        ++made;
    };
    for (const GsSoft::Prim &p : prims)
    {
        const State &s = *p.st; const Vertex *a = &p.v[0], *b = &p.v[1], *c = &p.v[2]; const int less = p.shifted ? over : 0; uint32_t edge[12] = {};
        const auto values = [&](const Vertex &k, float *v) { const float t[8] = {(float)k.r, (float)k.g, (float)k.b, (float)k.a, (float)k.f, s.fst ? (float)k.u : k.s, s.fst ? (float)k.v : k.t, k.q}; std::memcpy(v, t, sizeof t); };
        float va[8], vb[8], vc[8], dx[8] = {}, dy[8] = {};
        if (p.kind == 3)
        {
            int64_t det = (int64_t)(b->x - a->x) * (c->y - a->y) - (int64_t)(c->x - a->x) * (b->y - a->y); if (det == 0) continue;
            if (det < 0) { std::swap(b, c); det = -det; }
            const double inv = 1.0 / (double)det, bx = b->x - a->x, by = b->y - a->y, cx = c->x - a->x, cy = c->y - a->y;
            auto plane = [&](double f0, double f1, double f2, double &gx, double &gy) { const double d1 = f1 - f0, d2 = f2 - f0; gx = (d1 * cy - d2 * by) * inv; gy = (d2 * bx - d1 * cx) * inv; };
            double zx, zy; plane(a->z, b->z, c->z, zx, zy); values(*a, va); values(*b, vb); values(*c, vc);
            for (int i = 0; i < 8; ++i) { double gx, gy; plane(va[i], vb[i], vc[i], gx, gy); dx[i] = (float)gx; dy[i] = (float)gy; }
            const Vertex *e[4] = {a, b, c, a}; int64_t K[3];
            for (int i = 0; i < 3; ++i)
            {
                const int64_t ex = e[i + 1]->x - e[i]->x, ey = e[i + 1]->y - e[i]->y; K[i] = -ex * e[i]->y + ey * e[i]->x - (ey < 0 || (ey == 0 && ex > 0) ? 0 : 1);
                edge[i * 4] = (uint32_t)(int)ex; edge[i * 4 + 1] = (uint32_t)(int)ey; std::memcpy(&edge[i * 4 + 2], &K[i], 8);
            }
            add(p, 3, a->x, a->y, a->z, zx, zy, va, dx, dy, edge, K, ceil16(std::min({a->x, b->x, c->x}) - less), ceil16(std::min({a->y, b->y, c->y}) - less), ceil16(std::max({a->x, b->x, c->x})), ceil16(std::max({a->y, b->y, c->y})));
        }
        else if (p.kind == 6)
        {
            const int w = b->x - a->x, h = b->y - a->y; if (!w || !h) continue;
            const float v[8] = {(float)b->r, (float)b->g, (float)b->b, (float)b->a, (float)b->f, s.fst ? (float)a->u : a->s, s.fst ? (float)a->v : a->t, b->q};
            dx[5] = ((s.fst ? (float)b->u : b->s) - v[5]) / (float)w; dy[6] = ((s.fst ? (float)b->v : b->t) - v[6]) / (float)h;
            const int x0 = std::min(a->x, b->x), x1 = std::max(a->x, b->x), y0 = std::min(a->y, b->y), y1 = std::max(a->y, b->y); const int e[6] = {x0, x1, y0, y1, s.textured ? ceil16(x1) - 1 : 1 << 20, s.textured ? ceil16(y1) - 1 : 1 << 20};
            std::memcpy(edge, e, sizeof e); add(p, 6, a->x, a->y, b->z, 0.0, 0.0, v, dx, dy, edge, nullptr, ceil16(x0 - less), ceil16(y0 - less), ceil16(x1), ceil16(y1));
        }
        else
        {
            const int w = b->x - a->x, h = b->y - a->y, n = p.kind == 1 ? 1 : std::max(1, (std::max(std::abs(w), std::abs(h)) + 15) >> 4); values(*a, va); values(*b, vb);
            for (int i = 0; i < n; ++i)
            {
                const float t = p.kind == 1 ? 0.0f : (float)i / (float)n; const int x = (int)std::floor(a->x + w * t + 8.0f), y = (int)std::floor(a->y + h * t + 8.0f); float v[8]; for (int k = 0; k < 8; ++k) v[k] = va[k] + (vb[k] - va[k]) * t;
                add(p, 1, x, y, a->z + ((double)b->z - a->z) * t, 0.0, 0.0, v, dx, dy, edge, nullptr, (x - less) >> 4, (y - less) >> 4, (x >> 4) + 1, (y >> 4) + 1);
            }
        }
    }
    ++counts.draws; counts.prims += made; counts.pairs += m_pairs.size(); counts.alone += alone;
    if (made)
    {
        const State &f = *prims[0].st; const uint32_t nState = (uint32_t)states.size(), nPal = (uint32_t)palettes.size();
        const uint32_t total = (uint32_t)m_words.size() + nState * kState + nPal * 256u + (uint32_t)m_used.size() * 3u + (uint32_t)m_pairs.size(); uint32_t word; uint32_t *to = (uint32_t *)m_device->reserve(total * 4u, word); const uint32_t *const start = to; const auto here = [&] { return word + (uint32_t)(to - start); };
        const uint32_t primAt = here(); std::memcpy(to, m_words.data(), m_words.size() * 4u); to += m_words.size();
        const uint32_t palAt = here(); for (auto &p : palettes) { std::memcpy(to, p.get(), 1024u); to += 256; }
        const uint32_t stateAt = here();
        for (auto &sp : states)
        {
            const State &s = *sp; uint32_t w[kState] = {}; const bool b[20] = {s.zWrite, s.zTest, s.zGreaterOnly, s.colorWrite, s.textured, s.fog, s.blend, s.fst, s.alphaTest, s.date, s.datm, s.colclamp, s.pabe, s.fba, s.dither, s.tcc, s.magLinear, s.lodFixed, s.aem, false};
            for (int i = 0; i < 20; ++i) w[0] |= (uint32_t)b[i] << i;
            w[1] = s.frameMask; w[2] = s.atst | s.afail << 4 | s.aref << 8; w[3] = s.a | s.b << 2 | s.c << 4 | s.d << 6 | s.fix << 8; std::memcpy(w + 4, s.dimx, 16); w[8] = s.fogR | s.fogG << 8 | s.fogB << 16;
            w[9] = s.texPsm; w[10] = gsLutAt(s.texPsm); w[11] = (uint32_t)s.texW; w[12] = (uint32_t)s.texH; w[13] = s.tfx | s.wms << 4 | s.wmt << 8 | s.minFilter << 12 | (uint32_t)s.maxLevel << 16 | (uint32_t)s.lodL << 20;
            w[14] = (uint32_t)s.minu; w[15] = (uint32_t)s.maxu; w[16] = (uint32_t)s.minv; w[17] = (uint32_t)s.maxv; w[18] = raw(s.lodK); w[19] = raw(std::exp2(s.lodK / (float)(1 << s.lodL))); w[20] = s.ta0; w[21] = s.ta1; w[22] = palAt + s.paletteIndex * 256u; w[23] = s.scanmsk;
            for (int i = 0; i < 7; ++i) { w[24 + i] = s.texBase[i]; w[31 + i] = s.texBw[i]; } if (m_textures && s.number) { const auto f = m_textures->find(s.number); w[38] = f.at; w[39] = f.size; w[40] = s.loadedSize; } std::memcpy(to, w, sizeof w); to += kState;
        }
        const uint32_t tileAt = here(); uint32_t *tile = to; to += m_used.size() * 3u; uint32_t at = here(); uint32_t *const lists = to - at;      // lists[at]: the same place as up[at]
        for (uint32_t t : m_used) { *tile++ = (t & 127u) | (t >> 7) << 16; *tile++ = at; *tile++ = m_count[t]; const uint32_t n = m_count[t]; m_count[t] = at; at += n; }
        for (const Pair &p : m_pairs) lists[m_count[p.tile]++] = p.prim;
        if (alone)
        {
            std::vector<GsDevice::Region> r; const Set pages = flat(written); for (int k = 0; k < inst; ++k) for (uint32_t i = 0; i < 512; ++i) if (pages[i]) r.push_back({((uint32_t)k << 22) + i * 8192u, ((uint32_t)k << 22) + i * 8192u, 8192u});
            m_device->copy(GsDevice::Snap, GsDevice::Vram, r);
        }
        const uint32_t push[32] = {primAt, stateAt, tileAt, (uint32_t)m_n, f.frameBase, f.frameWidth, f.framePsm, gsLutAt(f.framePsm), f.zBase, f.zPsm, gsLutAt(f.zPsm), (own ? 1u : 0u) | (alone ? 2u : 0u) | (depth ? 4u : 0u)};
        m_device->run(GsDevice::Draw, push, (uint32_t)m_used.size(), (uint32_t)inst, 1);
        if ((m_waiting += made) >= 1000u) { m_device->submit(); m_waiting = 0; }        // the card starts while the rest of the picture is prepared
    }
    const Set w = flat(written); m_own |= w; m_stale |= w; if (m_textures) m_textures->drew(written);
}

// Picture data onto something the card has drawn. first: number of the first pixel, counted along the rectangle.
void GsGpu::doPut(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t first, const std::vector<uint32_t> &values)
{
    if (values.empty()) return;
    sendPages(); ++counts.puts;
    for (uint32_t at = 0; at < values.size(); at += 1u << 20)
    {
        const uint32_t n = std::min<uint32_t>(1u << 20, (uint32_t)values.size() - at); uint32_t word; std::memcpy(m_device->reserve(n * 4u, word), &values[at], n * 4u);
        const uint32_t push[32] = {base, bw, psm, gsLutAt(psm), x, y, w, h, first + at, n, word, 1u}; m_device->run(GsDevice::Put, push, (n + 255u) / 256u, (uint32_t)(m_n * m_n), 1);
    }
}

// A copy inside picture memory, by way of a buffer: first all is read, then written.
void GsGpu::doMove(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t toPsm, uint32_t toBase, uint32_t toBw, uint32_t toX, uint32_t toY, const Set &to)
{
    sendPages(); ++counts.copies;
    for (uint32_t at = 0; at < w * h; at += 1u << 20)
    {
        const uint32_t n = std::min(1u << 20, w * h - at), groups = (n + 255u) / 256u;
        const uint32_t a[32] = {base, bw, psm, gsLutAt(psm), x, y, w, h, at, n, 0u, 0u}, b[32] = {toBase, toBw, toPsm, gsLutAt(toPsm), toX, toY, w, h, at, n, 0u, 0u};
        m_device->run(GsDevice::Take, a, groups, (uint32_t)(m_n * m_n), 1); m_device->run(GsDevice::Put, b, groups, (uint32_t)(m_n * m_n), 1);
    }
    m_own |= to; m_stale |= to; if (m_textures) m_textures->drew(both(to));
}

// How light from effects comes and goes in a fight, in seconds (up, down, and how it follows its place); and from how much light on, by day and in the dark, it grows only slowly any more.
static constexpr float kUp = 0.035f, kDown = 0.1f, kAlong = 0.035f, kByDay = 0.8f, kInTheDark = 3.0f;
// Soft shading of a finished scene, see LIGHT in gs_kernels.hlsl.
bool GsGpu::light(uint32_t base, uint32_t bw, uint32_t psm, uint32_t zBase, uint32_t zPsm, int w, int h, const Set &pages)
{
    const int shade = gsLight.shade, lamps = gsLight.lamps; const float bright = gsLight.bright, sun = gsLight.sun == 0 ? 0.0f : (gsLight.sun == 1 ? 0.38f : 0.6f) * bright; const float red = gsLight.room[0], green = gsLight.room[1], blue = gsLight.room[2], room = (red + green + blue) / 3.0f, a = gsLight.a, b = gsLight.b, across = gsLight.across, down = gsLight.down; if ((!shade && !lamps && !(sun > 0.0f)) || m_lost || !(b > 1e6f) || !(across > 50.0f) || !(down > 50.0f)) return false;
    // By day lamps count for little. In a fight what is drawn as an effect (spells, fire, hits) keeps at least kFlash of its strength; everything else that is bright stays as weak as before.
    const bool own = gsSources.on; constexpr float kFlash = 0.5f, kCandle = 0.35f; const bool fight = gsLight.fight != 0; const float day = std::clamp((0.95f - room) * 2.0f, 0.0f, 1.0f), most = fight ? std::max(day, kFlash) : day;
    safely([&] {
        sendPages(); m_sparks = NoSparks; bool late = m_late && lamps && most > 0.0f; m_late = false;
        uint32_t push[32] = {base, bw, gsLutAt(psm), gsLutAt(zPsm), zBase, (uint32_t)w, (uint32_t)h, (uint32_t)(m_n * m_n), raw(a), raw(b), raw(across), raw(down), raw(shade == 0 ? 0.0f : shade == 1 ? 1.0f : 1.8f), raw(70.0f), shade ? m_n <= 2 ? 12u : m_n == 3 ? 8u : 6u : 0u, gsLight.thrown ? 1u : 0u,
                                                      raw(lamps == 0 ? 0.0f : (lamps == 1 ? 1.0f : 1.8f) * most), raw(std::clamp(100.0f + 160.0f * room, 150.0f, 235.0f)), raw(std::max(red, 0.2f)), raw(std::max(green, 0.2f)), raw(std::max(blue, 0.2f)), raw(gsLight.to[0]), raw(gsLight.to[1]), raw(gsLight.to[2]), raw(sun),
                                                      fight ? 1u : 0u, raw(most > 0.0f ? day / most : 1.0f), raw(std::clamp(100.0f + 130.0f * room, 150.0f, 205.0f)), 0u, raw(fight ? 0.0f : std::clamp((0.56f - room) * 20.0f, 0.0f, 1.0f))};
        // The list from the picture before belongs to another place when the lens, the room's light or fight and field have changed since.
        const auto same = [&] { const auto was = [&](int i) { float f; std::memcpy(&f, &m_lightPush[i], 4); return f; }; return push[25] == m_lightPush[25] && std::fabs(was(18) - std::max(red, 0.2f)) + std::fabs(was(19) - std::max(green, 0.2f)) + std::fabs(was(20) - std::max(blue, 0.2f)) < 0.05f; };
        if (late) late = push[10] == m_lightPush[10] && push[11] == m_lightPush[11] && same();
        push[28] = late ? 2u : 0u;
        if (own && fight && lamps)                              // places of the effects: kPlaces in gs_kernels.hlsl
        {
            uint32_t list[24 * 4 + 18]{}, at, ticks; float eye[12]; { std::lock_guard<std::mutex> l(gsSources.lock); push[30] = (uint32_t)std::clamp(gsSources.n, 0, 24); std::memcpy(list, gsSources.at, push[30] * 16u); std::memcpy(eye, gsSources.eye, sizeof eye); ticks = gsSources.ticks; }
            // Then what fade() needs. The game's clock counts, 60 a second: at 30, 60 or 120 pictures a second light comes and goes alike. After a pause, in another room or another fight it starts afresh.
            const uint32_t gone = ticks - m_fadeTicks; const float dt = gone / 60.0f; const bool fresh = !m_fading || gone > 30u || !same();
            for (int i = 0; i < 3; ++i) { float to = eye[i * 4 + 3]; for (int j = 0; j < 3; ++j) { float turn = 0.0f; for (int k = 0; k < 3; ++k) turn += eye[i * 4 + k] * m_fadeEye[j * 4 + k]; list[96 + i * 4 + j] = raw(turn); to -= turn * m_fadeEye[j * 4 + 3]; } list[96 + i * 4 + 3] = raw(to); }
            const auto part = [&](float seconds) { return raw(fresh ? 1.0f : 1.0f - std::exp(-dt / seconds)); }; list[108] = part(kUp); list[109] = part(kDown); list[110] = part(kAlong); list[111] = fresh; list[112] = late; list[113] = raw(kByDay + (kInTheDark - kByDay) * day);
            std::memcpy(m_device->reserve(sizeof list, at), list, sizeof list); m_device->send(GsDevice::Temp, {{at * 4u, 600u * 4u, (uint32_t)sizeof list}}); std::memcpy(m_fadeEye, eye, sizeof eye); m_fadeTicks = ticks; m_fading = true;
        }
        else m_fading = false;
        if (lamps && most > 0.0f && base % 32u == 0u && bw == 9u && w <= 576 && h <= 448) { std::memcpy(m_lightPush, push, sizeof push); m_sparks = AwaitSparks; }
        if (lamps)
        {
            // Candles: the game draws their flames after this, as solid things, so the search below cannot meet them. They stand in the list before it begins; without a strength of their own for shadows and halos (word 7).
            uint32_t list[8 + 24 * 8]{}, at; if (own && !fight && most > 0.0f) { std::lock_guard<std::mutex> l(gsSources.lock); list[0] = (uint32_t)std::clamp(gsSources.candles, 0, 24); for (uint32_t i = 0; i < list[0]; ++i) { const float *c = gsSources.flame[i]; uint32_t *o = list + 8 + i * 8; for (int j = 0; j < 3; ++j) o[j] = raw(c[j]); o[3] = raw(kCandle * c[3]); o[4] = raw(1.0f); o[5] = raw(0.5f); o[6] = raw(0.14f); } }
            if (const uint32_t size = 32u + list[0] * 32u; list[0]) { std::memcpy(m_device->reserve(size, at), list, size); m_device->send(GsDevice::Temp, {{at * 4u, 0u, size}}); }
            else m_device->fill(GsDevice::Temp, 0, 16, 0);
            m_device->run(GsDevice::Lamps, push, (uint32_t)(w + 31) / 32u, (uint32_t)(h + 31) / 32u, 1);
            if (m_fading) { push[28] = 3u; m_device->run(GsDevice::Lamps, push, 1, 1, 1); push[28] = 0u; }        // the sparks are in the faded list now
        }
        for (auto k : {GsDevice::Light, GsDevice::Calm}) m_device->run(k, push, (uint32_t)(w + 15) / 16u, (uint32_t)(h + 15) / 16u, (uint32_t)(m_n * m_n)); m_own |= pages; m_stale |= pages; if (m_textures) m_textures->drew(both(pages));
    });
    return true;
}

// Places in temp, in words: the results of LIGHT end at 1024 + 2 x 576 x 448; then the scene without sparks, one picture instance, its pages as they are; the list of sparks at the very end.
static constexpr uint32_t kThen = 1024u + 2u * 576u * 448u, kSparks = (1u << 20) - 1024u;
void GsGpu::beforeSparks()
{
    if (m_sparks != AwaitSparks) return; m_sparks = SeeSparks;
    safely([&] { sendPages(); const uint32_t from = m_lightPush[0] * 64u, size = (m_lightPush[6] + 31u) / 32u * m_lightPush[1] * 2048u; if (from + size > (1u << 20)) { m_sparks = NoSparks; return; } m_device->copy(GsDevice::Temp, GsDevice::Vram, {{from * 4u, kThen * 4u, size * 4u}}); });
}

void GsGpu::sparks()
{
    if (m_sparks != SeeSparks) return; m_sparks = NoSparks;
    safely([&] {
        sendPages(); uint32_t push[32]; std::memcpy(push, m_lightPush, sizeof push); push[28] = 1u; m_device->fill(GsDevice::Temp, kSparks * 4u, 16, 0);
        m_device->run(GsDevice::Lamps, push, (push[5] + 31u) / 32u, (push[6] + 31u) / 32u, 1); m_late = true;
    });
}

bool GsGpu::soften(uint32_t base, uint32_t bw, uint32_t psm, uint32_t zBase, uint32_t zPsm, int w, int h, int x0, int y0, int x1, int y1, uint32_t colour, float strength, const Set &pages)
{
    const int soft = gsLight.soft; const float a = gsLight.a, b = gsLight.b, across = gsLight.across, down = gsLight.down; if (!soft || m_lost || !(b > 1e6f) || !(across > 50.0f) || !(down > 50.0f)) return false;
    const auto raw = [](float f) { uint32_t v; std::memcpy(&v, &f, 4); return v; }; x0 = std::max(x0, 0) & ~15; y0 = std::max(y0, 0) & ~15; x1 = std::min(x1, w); y1 = std::min(y1, h); if (x0 >= x1 || y0 >= y1) return true;
    safely([&] {
        sendPages(); const uint32_t push[32] = {base, bw, gsLutAt(psm), gsLutAt(zPsm), zBase, (uint32_t)w, (uint32_t)h, (uint32_t)(m_n * m_n), raw(a), raw(b), raw(across), raw(down), raw(soft == 1 ? 6.0f : 12.0f), colour & 0xFFFFFFu, raw(strength), (uint32_t)x0 | (uint32_t)y0 << 16};
        m_device->run(GsDevice::Soften, push, (uint32_t)(x1 - x0 + 15) / 16u, (uint32_t)(y1 - y0 + 15) / 16u, (uint32_t)(m_n * m_n)); m_own |= pages; m_stale |= pages; if (m_textures) m_textures->drew(both(pages));
    });
    return true;
}

// GsSoft::copyToDisplay on the card: keeps the picture itself before it is squeezed into a field of the television.
void GsGpu::doKeep(int slot, uint32_t base, uint32_t bw, uint32_t psm, int u0, int u1, int lines, uint32_t flags, uint32_t colour, uint32_t ta0, uint32_t alpha)
{
    sendPages(); const uint32_t push[32] = {base, bw, gsLutAt(psm), (uint32_t)slot, (uint32_t)u0, (uint32_t)u1, (uint32_t)lines, flags, colour, ta0, alpha, (uint32_t)(m_n * m_n)};
    m_device->run(GsDevice::Keep, push, (uint32_t)(u1 - u0 + 15) / 16u, (uint32_t)(lines + 15) / 16u, (uint32_t)(m_n * m_n));
}

// Once a picture: textures by their content or not, and the replacements that have come from the disk; not many at once, the picture before must not wait.
void GsGpu::followTextures()
{
    const int mode = gsTextureFiles.mode ? gsTextureFiles.mode.load() : gsTextureFiles.modsOn ? 8 : 0; /* 8: only what models of mods bring along */ if (!mode || m_noTextures) { m_textures.reset(); m_texturesFor = 0; return; }
    const int want = mode | (gsTextureFiles.modsOn ? 16 : 0) | (gsTextureFiles.models & 0xFFFFFF) << 5; if (m_textures && (m_textures->withMods() != ((want & 16) != 0) || m_textures->onlyModels() != (mode == 8))) { m_textures.reset(); return; }      // mods switched on or off: again, from the next picture on
    if (!m_textures)
    {
        if (m_texturesFor == want) return; m_texturesFor = want; const bool any = GsTextures::any(mode == 8); if (mode != 2 && !any) return;       // nothing to replace: no work, no memory
        if (any) try { m_device->room(GsDevice::Pictures, (uint64_t)GsTextures::kPool * 4u); } catch (const std::exception &e) { std::fprintf(stderr, "[textures] not possible: %s\n", e.what()); m_noTextures = true; m_device->room(GsDevice::Pictures, 256u); return; }
        m_textures = std::make_unique<GsTextures>(m_memory, any, mode == 8); m_textures->drew(both(m_own));
    }
    m_textures->picture(); GsTextures::Ready r; constexpr size_t kPiece = 4u << 20;
    for (size_t sent = 0; sent < kPiece && m_textures->next(r); sent += r.px.size())
        for (size_t k = 0; k < r.px.size(); k += kPiece)
        { const uint32_t n = (uint32_t)std::min(kPiece, r.px.size() - k) * 4u; uint32_t word; std::memcpy(m_device->reserve(n, word), &r.px[k], n); m_device->send(GsDevice::Pictures, {{word * 4u, (uint32_t)(r.at + k) * 4u, n}}); }
}

// A picture of what the window really shows, for tests. With HDR it is turned back into ordinary colours.
void GsDevice::grabbed(uint32_t W, uint32_t H, bool hdr, bool blueFirst)
{
    const uint32_t line = stride(W); const uint32_t *from = (const uint32_t *)read(InWindow, {{0u, 0u, line * H * 4u}}); std::lock_guard<std::mutex> l(gsWindow.lock); gsWindow.w = (int)W; gsWindow.h = (int)H; gsWindow.px.resize((size_t)W * H); const double peak = std::max(gsWindow.peak.load(), gsWindow.white.load());
    for (uint32_t y = 0; y < H; ++y) for (uint32_t x = 0; x < W; ++x)
    {
        uint32_t v = from[y * line + x], o = 0;
        if (hdr)
        {
            double c[3]; for (int i = 0; i < 3; ++i) { const double e = std::pow((v >> i * 10 & 1023u) / 1023.0, 1 / 78.84375); c[i] = std::pow(std::max(e - 0.8359375, 0.0) / (18.8515625 - 18.6875 * e), 1 / 0.1593017578125) * 10000 / peak; }
            const double b[3] = {1.6605 * c[0] - 0.5876 * c[1] - 0.0728 * c[2], -0.1246 * c[0] + 1.1329 * c[1] - 0.0083 * c[2], -0.0182 * c[0] - 0.1006 * c[1] + 1.1187 * c[2]};
            for (int i = 0; i < 3; ++i) o |= (uint32_t)(std::pow(std::clamp(b[i], 0.0, 1.0), 1 / 2.2) * 255 + 0.5) << i * 8;
        }
        else o = blueFirst ? (v & 0xFF00u) | (v >> 16 & 0xFFu) | (v & 0xFFu) << 16 : v & 0xFFFFFFu;
        gsWindow.px[(size_t)y * W + x] = o | 0xFF000000u;
    }
    gsWindow.grab = false;
}

// The finished picture: into the window directly where that is on, and back to our memory for everything else that wants it.
void GsGpu::doShow(int slot, int w, int h, std::vector<uint32_t> &out)
{
    followTextures();
    const uint32_t push[32] = {(uint32_t)slot, (uint32_t)w, (uint32_t)h, (uint32_t)m_n}, bytes = (uint32_t)(w * h * m_n * m_n) * 4u;
    m_device->run(GsDevice::Show, push, (uint32_t)(w * m_n + 15) / 16u, (uint32_t)(h * m_n + 15) / 16u, 1); out.resize(bytes / 4u); gsWindow.direct = gsWindow.on && m_device->window(w * m_n, h * m_n, m_n);
    // PS2X_SHOWTIME=1: what the way of the picture back to the processor costs, apart from waiting until it is drawn
    static const bool time = std::getenv("PS2X_SHOWTIME") != nullptr; using Clock = std::chrono::steady_clock; const auto t0 = Clock::now(); if (time) m_device->read(GsDevice::Shown, {{0u, 0u, 4u}});
    const auto t1 = Clock::now(); const uint8_t *from = m_device->read(GsDevice::Shown, {{0u, 0u, bytes}}); const auto t2 = Clock::now(); std::memcpy(out.data(), from, bytes); const auto t3 = Clock::now();
    if (static const bool count = std::getenv("PS2X_NEWPICS") != nullptr; count)      // how many of the pictures shown differ from the one before
    { static uint64_t was = 0; static int n = 0, fresh = 0; static std::string row; uint64_t h = 0; for (size_t i = 0; i < out.size(); i += 7) h = (h ^ out[i]) * 0x9E3779B97F4A7C15ull; row += h != was ? '#' : '.'; fresh += h != was; was = h; if (++n == 60) { static auto since = Clock::now(); const double ms = std::chrono::duration<double, std::milli>(Clock::now() - since).count(); since = Clock::now(); std::fprintf(stderr, "[newpics] %.0f a second, %d of 60 new  %s\n", 60000.0 / ms, fresh, row.c_str()); n = fresh = 0; row.clear(); } }
    if (time) { static double a = 0, b = 0, d = 0; static int n = 0; const auto ms = [](auto x) { return std::chrono::duration<double, std::milli>(x).count(); }; a += ms(t1 - t0); b += ms(t2 - t1); d += ms(t3 - t2);
        if (++n == 300) { std::fprintf(stderr, "[showtime] %dx%d: drawing %.2f ms, back from the card %.2f, copy %.2f\n", w * m_n, h * m_n, a / n, b / n, d / n); a = b = d = 0; n = 0; } }
}
