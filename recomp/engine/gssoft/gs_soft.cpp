// The console's graphics chip (GS) in software: reads the same packets, keeps the same 4 MB of memory, and draws in
// the same order. From top to bottom: places in memory, packets and registers, palettes, transfers, the queue
// of primitives, the drawing, and the picture for the window.
// How it stays fast without changing the result: primitives are collected in m_prims until one of them reads what another one draws
// ("flush"). Then all threads go through the whole list, each drawing only its own groups of eight lines. So the order of drawing is kept
// for every pixel, and no thread ever waits for another. Which memory is read and written is known by the page of 8 KB (Pages).
// With a graphics card (m_gpu) this class still reads the packets and builds the queue; only the drawing itself goes to gs_gpu.cpp.
#include "gs_soft.h"
#include "gs_gpu.h"
#include <immintrin.h>
#include <intrin.h>
#include <cstdlib>
#include <algorithm>
#include <cmath>
#include <cstring>

namespace
{
enum : uint32_t { CT32 = 0, CT24 = 1, CT16 = 2, CT16S = 0xA, T8 = 0x13, T4 = 0x14, T8H = 0x1B, T4HL = 0x24, T4HH = 0x2C,
                  Z32 = 0x30, Z24 = 0x31, Z16 = 0x32, Z16S = 0x3A };

// ---- memory layout: offset of a pixel inside its 8 KiB page, in units of the pixel size ----
const uint8_t kBlock32[4][8] = {{0, 1, 4, 5, 16, 17, 20, 21}, {2, 3, 6, 7, 18, 19, 22, 23}, {8, 9, 12, 13, 24, 25, 28, 29}, {10, 11, 14, 15, 26, 27, 30, 31}};
const uint8_t kBlock16[8][4] = {{0, 2, 8, 10}, {1, 3, 9, 11}, {4, 6, 12, 14}, {5, 7, 13, 15}, {16, 18, 24, 26}, {17, 19, 25, 27}, {20, 22, 28, 30}, {21, 23, 29, 31}};
const uint8_t kBlock16S[8][4] = {{0, 2, 16, 18}, {1, 3, 17, 19}, {8, 10, 24, 26}, {9, 11, 25, 27}, {4, 6, 20, 22}, {5, 7, 21, 23}, {12, 14, 28, 30}, {13, 15, 29, 31}};
const uint8_t kCol32[2][8] = {{0, 1, 4, 5, 8, 9, 12, 13}, {2, 3, 6, 7, 10, 11, 14, 15}};
const uint8_t kCol16[2][16] = {{0, 2, 8, 10, 16, 18, 24, 26, 1, 3, 9, 11, 17, 19, 25, 27}, {4, 6, 12, 14, 20, 22, 28, 30, 5, 7, 13, 15, 21, 23, 29, 31}};
const uint8_t kCol8[4][16] = {{0, 4, 16, 20, 32, 36, 48, 52, 2, 6, 18, 22, 34, 38, 50, 54}, {8, 12, 24, 28, 40, 44, 56, 60, 10, 14, 26, 30, 42, 46, 58, 62},
                              {33, 37, 49, 53, 1, 5, 17, 21, 35, 39, 51, 55, 3, 7, 19, 23}, {41, 45, 57, 61, 9, 13, 25, 29, 43, 47, 59, 63, 11, 15, 27, 31}};

// Where a pixel lies inside its page, for every storage format. The chip shuffles pixels in blocks and columns; the depth formats are the
// colour formats with the blocks in another order (^ 24). Index: line << 7 | column.
struct Luts
{
    uint32_t c32[4096], z32[4096], c16[8192], c16s[8192], z16[8192], z16s[8192], t8[8192], t4[16384];
    Luts()
    {
        for (int y = 0; y < 32; ++y) for (int x = 0; x < 64; ++x)
        {
            const uint32_t b = kBlock32[y >> 3][x >> 3], c = kCol32[y & 1][x & 7] + ((y & 7) >> 1) * 16u;
            c32[y << 7 | x] = b * 64u + c; z32[y << 7 | x] = (b ^ 24u) * 64u + c;
        }
        for (int y = 0; y < 64; ++y) for (int x = 0; x < 64; ++x)
        {
            const uint32_t b = kBlock16[y >> 3][x >> 4], s = kBlock16S[y >> 3][x >> 4], c = kCol16[y & 1][x & 15] + ((y & 7) >> 1) * 32u;
            c16[y << 7 | x] = b * 128u + c; z16[y << 7 | x] = (b ^ 24u) * 128u + c;
            c16s[y << 7 | x] = s * 128u + c; z16s[y << 7 | x] = (s ^ 24u) * 128u + c;
        }
        for (int y = 0; y < 64; ++y) for (int x = 0; x < 128; ++x)
        {
            // columns 1 and 3 swap the two halves of the pattern
            const int col = (y & 15) >> 2;
            t8[y << 7 | x] = kBlock32[y >> 4][x >> 4] * 256u + col * 64u + (kCol8[y & 3][x & 15] ^ (col & 1 ? 32u : 0u));
        }
        for (int y = 0; y < 128; ++y) for (int x = 0; x < 128; ++x)
        {
            // a 4-bit column is an 8-bit column of the same shape with two pixels per byte position
            const int col = (y & 15) >> 2, i = x & 31;
            const uint32_t k = kCol8[y & 3][i & 7];
            uint32_t c = (k & ~1u) * 2u + (k & 1u) + (uint32_t)(i >> 3) * 2u;
            if (col & 1) c ^= 64u;
            t4[y << 7 | x] = kBlock16[y >> 4][x >> 5] * 512u + col * 128u + c;
        }
    }
    const uint32_t *of(uint32_t psm) const
    {
        switch (psm)
        {
        case CT16: return c16; case CT16S: return c16s; case Z16: return z16; case Z16S: return z16s;
        case T8: return t8; case T4: return t4; case Z32: case Z24: return z32; default: return c32;
        }
    }
};
// The tables only shuffle bits, so an entry is (part of x) ^ (part of y), and each part the xor of what its groups of three bits give:
// 6 x 8 entries (x 0-2, 3-5, 6; y the same) that fit in registers, where gs_soft_span8.cpp looks them up without touching memory.
struct Steps
{
    uint32_t t[8][48];
    static int index(uint32_t psm) { switch (psm) { case CT16: return 1; case CT16S: return 2; case Z16: return 3; case Z16S: return 4; case T8: return 5; case T4: return 6; case Z32: case Z24: return 7; default: return 0; } }
    explicit Steps(const Luts &l)
    {
        const uint32_t kinds[8] = {CT32, CT16, CT16S, Z16, Z16S, T8, T4, Z32};
        for (uint32_t psm : kinds)
        {
            const uint32_t *lut = l.of(psm), o = lut[0]; uint32_t *to = t[index(psm)];
            const int w = psm == T8 || psm == T4 ? 128 : 64, h = psm == T4 ? 128 : psm == CT32 || psm == Z32 ? 32 : 64;
            for (int g = 0; g < 3; ++g) for (int i = 0; i < 8; ++i)
            {
                to[g * 8 + i] = lut[(i << g * 3) & (w - 1)] ^ (g ? o : 0u);
                to[24 + g * 8 + i] = lut[((i << g * 3) & (h - 1)) << 7] ^ o;
            }
        }
    }
};
const Luts g_luts;                                             // not a function static: that costs a guard check per pixel
const Steps g_steps(g_luts);
inline const Luts &luts() { return g_luts; }

inline int sizeClass(uint32_t psm)                              // 0 = 32 bit words, 1 = 16, 2 = 8, 3 = 4
{
    switch (psm) { case CT16: case CT16S: case Z16: case Z16S: return 1; case T8: return 2; case T4: return 3; default: return 0; }
}
// Place of a pixel in units of its own size. base counts in 256 bytes, bw in 64 pixels, as in the chip's registers.
inline uint32_t at32(const uint32_t *l, uint32_t base, uint32_t bw, uint32_t x, uint32_t y)
{ return (base * 64u + ((y >> 5) * bw + (x >> 6)) * 2048u + l[(y & 31u) << 7 | (x & 63u)]) & 0xFFFFFu; }
inline uint32_t at16(const uint32_t *l, uint32_t base, uint32_t bw, uint32_t x, uint32_t y)
{ return (base * 128u + ((y >> 6) * bw + (x >> 6)) * 4096u + l[(y & 63u) << 7 | (x & 63u)]) & 0x1FFFFFu; }
inline uint32_t at8(const uint32_t *l, uint32_t base, uint32_t bw, uint32_t x, uint32_t y)
{ return (base * 256u + ((y >> 6) * (bw >> 1) + (x >> 7)) * 8192u + l[(y & 63u) << 7 | (x & 127u)]) & 0x3FFFFFu; }
inline uint32_t at4(const uint32_t *l, uint32_t base, uint32_t bw, uint32_t x, uint32_t y)
{ return (base * 512u + ((y >> 7) * (bw >> 1) + (x >> 7)) * 16384u + l[(y & 127u) << 7 | (x & 127u)]) & 0x7FFFFFu; }

inline uint32_t from16(uint32_t c) { return (c & 0x1Fu) << 3 | (c & 0x3E0u) << 6 | (c & 0x7C00u) << 9 | (c & 0x8000u) << 16; }
inline uint32_t to16(uint32_t c) { return (c >> 3 & 0x1Fu) | (c >> 6 & 0x3E0u) | (c >> 9 & 0x7C00u) | (c >> 16 & 0x8000u); }
inline uint32_t bits(uint64_t v, int at, int n) { return (uint32_t)(v >> at) & ((1u << n) - 1u); }
inline int ceil16(int v) { return (v + 15) >> 4; }
inline int64_t floordiv(int64_t a, int64_t b) { const int64_t q = a / b; return q * b > a ? q - 1 : q; }   // b > 0
inline int ifloor(float f) { const int i = (int)f; return i - (f < (float)i); }
inline float asFloat(uint32_t v) { float f; std::memcpy(&f, &v, 4); return f; }
}

// For the graphics card: the same tables, one after the other.
const uint32_t *gsLuts(uint32_t &words) { words = sizeof(Luts) / 4u; return g_luts.c32; }
uint32_t gsLutAt(uint32_t psm) { return (uint32_t)(g_luts.of(psm) - g_luts.c32); }

void GsSoft::setGpu(std::unique_ptr<GsGpu> gpu) { m_gpu = std::move(gpu); m_gpu->m_memory = m_vram; }
void GsSoft::loseGpu() { m_gpu.reset(); for (Full &f : m_full) { f.good = false; f.w = f.h = 0; f.px.clear(); } m_drawn = {}; m_dirty = true; }
void GsSoft::fetchPages(const Pages &p) { if (m_gpu) m_gpu->valid(m_vram, GsGpu::flat(p)); }
void GsSoft::fetchAll() { if (m_gpu) m_gpu->valid(m_vram, GsGpu::Set().set()); }
void GsSoft::sendAll() { if (m_gpu) m_gpu->allNew(); }
void GsSoft::drawAlone(const Prim &p, const Pages &pages) { const std::vector<Prim> one{p}; m_gpu->draw(one, m_states, m_palettes, pages, false, true); }

// ---------------------------------------------------------------------------------------------------
GsSoft::GsSoft(int threads, uint32_t *memory) : m_vram(memory ? memory : new uint32_t[1u << 20]()), m_ownMemory(!memory)
{
    m_reg[0x1A] = 1u;
    m_n = threads > 0 ? threads : std::max(1, std::min(12, (int)std::thread::hardware_concurrency() / 2));
    m_bands = m_n == 1 ? 1 : 40;
    for (int i = 1; i < m_n; ++i) m_threads.emplace_back([this] { worker(); });
}
GsSoft::~GsSoft()
{
    { std::lock_guard<std::mutex> l(m_mutex); m_quit = true; }
    m_go.notify_all(); for (auto &t : m_threads) t.join();
    if (m_ownMemory) delete[] m_vram;
}

// One pixel in any format, slow and simple. The formats T8H, T4HL and T4HH live in the top byte of 32-bit pixels.
uint32_t GsSoft::readPixel(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const
{
    const uint32_t *l = luts().of(psm);
    switch (psm)
    {
    case CT32: case Z32: return m_vram[at32(l, base, bw, x, y)];
    case CT24: case Z24: return m_vram[at32(l, base, bw, x, y)] & 0xFFFFFFu;
    case T8H: return m_vram[at32(l, base, bw, x, y)] >> 24;
    case T4HL: return m_vram[at32(l, base, bw, x, y)] >> 24 & 15u;
    case T4HH: return m_vram[at32(l, base, bw, x, y)] >> 28;
    case T8: return ((const uint8_t *)m_vram)[at8(l, base, bw, x, y)];
    case T4: { const uint32_t a = at4(l, base, bw, x, y); return ((const uint8_t *)m_vram)[a >> 1] >> ((a & 1u) * 4u) & 15u; }
    default: return ((const uint16_t *)m_vram)[at16(l, base, bw, x, y)];
    }
}
void GsSoft::writePixel(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t v)
{
    const uint32_t *l = luts().of(psm);
    auto put = [&](uint32_t mask, uint32_t val) { uint32_t &p = m_vram[at32(l, base, bw, x, y)]; p = (p & ~mask) | (val & mask); };
    switch (psm)
    {
    case CT32: case Z32: m_vram[at32(l, base, bw, x, y)] = v; break;
    case CT24: case Z24: put(0xFFFFFFu, v); break;
    case T8H: put(0xFF000000u, v << 24); break;
    case T4HL: put(0x0F000000u, v << 24); break;
    case T4HH: put(0xF0000000u, v << 28); break;
    case T8: ((uint8_t *)m_vram)[at8(l, base, bw, x, y)] = (uint8_t)v; break;
    case T4: { const uint32_t a = at4(l, base, bw, x, y), s = (a & 1u) * 4u; uint8_t &p = ((uint8_t *)m_vram)[a >> 1]; p = (uint8_t)((p & ~(15u << s)) | (v & 15u) << s); break; }
    default: ((uint16_t *)m_vram)[at16(l, base, bw, x, y)] = (uint16_t)v; break;
    }
}

// Pages touched by a rectangle (x1, y1 exclusive).
// planes: a page counts twice, as its lower 24 bits (1) and its top byte (2), because the game keeps the depth in one and the menus' textures in the other.
void GsSoft::markPages(GsSoft::Pages &set, uint32_t psm, uint32_t base, uint32_t bw, int x0, int y0, int x1, int y1, int planes) const
{
    if (x1 <= x0 || y1 <= y0) return;
    if (planes < 0) planes = psm == T8H || psm == T4HL || psm == T4HH ? 2 : psm == CT24 || psm == Z24 ? 1 : 3;
    const int c = sizeClass(psm), pw = c >= 2 ? 7 : 6, ph = c == 0 ? 5 : c == 3 ? 7 : 6; const uint32_t w = c >= 2 ? bw >> 1 : bw;
    for (int y = std::max(0, y0) >> ph; y <= (y1 - 1) >> ph; ++y) for (int x = std::max(0, x0) >> pw; x <= (x1 - 1) >> pw; ++x)
    {
        const uint32_t p = (base >> 5) + y * w + x;
        for (int plane = 0; plane < 2; ++plane)
        {
            if (!(planes >> plane & 1)) continue;
            set[plane * 8 + ((p & 511u) >> 6)] |= 1ull << (p & 63u);
            if (base & 31u) set[plane * 8 + (((p + 1u) & 511u) >> 6)] |= 1ull << ((p + 1u) & 63u);
        }
    }
}
static bool overlap(const GsSoft::Pages &a, const GsSoft::Pages &b)
{ for (int i = 0; i < 16; ++i) if (a[i] & b[i]) return true; return false; }

// The texels a primitive can reach. The game declares 1024 x 1024 for small textures, so the declared size says nothing.
static void texelRange(float lo, float hi, uint32_t mode, int size, int mn, int mx, int &from, int &to)
{
    from = 0; to = size - 1;
    if (mode == 3u) { from = mx; to = mn | mx; return; }
    if (mode == 2u) { from = std::min(mn, mx); to = std::max(mn, mx); }
    if (!(lo > -1.0e6f && hi < 1.0e6f)) return;
    const int a = (int)std::floor(lo) - 2, b = (int)std::floor(hi) + 2;   // room for the filter and rounding
    if (mode == 0u) { if (floordiv(a, size) == floordiv(b, size)) { from = a & (size - 1); to = b & (size - 1); } return; }
    const int f = from, t = to; from = std::clamp(a, f, t); to = std::clamp(b, f, t);
}
// The pages a primitive's texture can touch. When the coordinates can't be trusted (Q of both signs, no number), the whole texture.
void GsSoft::markTexture(Pages &set, const State &s, int kind, const Vertex *v) const
{
    const int n = kind == 1 ? 1 : kind == 3 ? 3 : 2; float u0 = 1e9f, u1 = -1e9f, v0 = 1e9f, v1 = -1e9f; bool sound = true; const float sign = v[n - 1].q;
    for (int i = 0; i < n; ++i)
    {
        float u, w;
        if (s.fst) { u = (float)v[i].u / 16.0f; w = (float)v[i].v / 16.0f; }
        else { const float q = kind == 6 ? v[1].q : v[i].q; if (!(q * sign > 0.0f)) sound = false; u = v[i].s / q * (float)s.texW; w = v[i].t / q * (float)s.texH; }
        if (!(u == u && w == w)) sound = false;
        u0 = std::min(u0, u); u1 = std::max(u1, u); v0 = std::min(v0, w); v1 = std::max(v1, w);
    }
    if (!sound) { u0 = v0 = -1e9f; u1 = v1 = 1e9f; }
    int x0, x1, y0, y1; texelRange(u0, u1, s.wms, s.texW, s.minu, s.maxu, x0, x1); texelRange(v0, v1, s.wmt, s.texH, s.minv, s.maxv, y0, y1);
    markPages(set, s.texPsm, s.texBase[0], s.texBw[0], x0, y0, x1 + 1, y1 + 1);
    if (s.minFilter >= 2u) for (int i = 1; i <= s.maxLevel; ++i) markPages(set, s.texPsm, s.texBase[i], s.texBw[i], 0, 0, std::max(1, s.texW >> i), std::max(1, s.texH >> i));
}

// ---- GIF ------------------------------------------------------------------------------------------
// Reads GIF packets. A packet may end anywhere, so the state of the tag (m_loops, m_flg, m_regs ...) stays for the next call.
// Formats: 0 packed (one register in 16 bytes), 1 two registers in 16 bytes, 2 and 3 picture data.
void GsSoft::packet(const uint8_t *data, uint32_t size)
{
    uint32_t at = 0;
    while (at + 16u <= size)
    {
        if (m_loops == 0u)
        {
            uint64_t lo; std::memcpy(&lo, data + at, 8); std::memcpy(&m_regs, data + at + 8, 8); at += 16u;
            m_loops = (uint32_t)lo & 0x7FFFu; m_flg = bits(lo, 58, 2); m_nreg = bits(lo, 60, 4); if (!m_nreg) m_nreg = 16u;
            m_regIndex = 0u; m_q = 1.0f;
            if (m_loops && m_flg == 0u && (lo >> 46 & 1u)) writeReg(0, bits(lo, 47, 11));
            continue;
        }
        if (m_flg >= 2u)
        {
            const uint32_t n = std::min(m_loops, (size - at) / 16u);
            hostData(data + at, n * 16u); at += n * 16u; m_loops -= n; continue;
        }
        if (m_flg == 1u)                                        // REGLIST: two registers per quadword
        {
            for (int half = 0; half < 2 && m_loops; ++half)
            {
                uint64_t v; std::memcpy(&v, data + at + half * 8, 8);
                const uint32_t r = (uint32_t)(m_regs >> (m_regIndex * 4u)) & 15u;
                if (r < 0xEu) writeReg(r, v);
                if (++m_regIndex == m_nreg) { m_regIndex = 0u; --m_loops; }
            }
            at += 16u; continue;
        }
        uint64_t lo, hi; std::memcpy(&lo, data + at, 8); std::memcpy(&hi, data + at + 8, 8); at += 16u;
        const uint32_t r = (uint32_t)(m_regs >> (m_regIndex * 4u)) & 15u;
        switch (r)
        {
        case 0x1: { uint32_t q; std::memcpy(&q, &m_q, 4);
                    m_reg[1] = (lo & 0xFFu) | (lo >> 24 & 0xFF00u) | (hi & 0xFFu) << 16 | (hi >> 8 & 0xFF000000u) | (uint64_t)q << 32; break; }
        case 0x2: m_reg[2] = lo; m_q = asFloat((uint32_t)hi); break;
        case 0x3: m_reg[3] = (lo & 0x3FFFu) | (lo >> 16 & 0x3FFF0000u); break;
        case 0x4: writeReg((hi >> 47 & 1u) ? 0xCu : 4u, (lo & 0xFFFFu) | (lo >> 16 & 0xFFFF0000u) | (hi >> 4 & 0xFFFFFFull) << 32 | (hi >> 36 & 0xFFull) << 56); break;
        case 0x5: writeReg((hi >> 47 & 1u) ? 0xDu : 5u, (lo & 0xFFFFu) | (lo >> 16 & 0xFFFF0000u) | (hi & 0xFFFFFFFFull) << 32); break;
        case 0xC: writeReg(0xCu, (lo & 0xFFFFu) | (lo >> 16 & 0xFFFF0000u) | (hi >> 4 & 0xFFFFFFull) << 32 | (hi >> 36 & 0xFFull) << 56); break;
        case 0xD: writeReg(0xDu, (lo & 0xFFFFu) | (lo >> 16 & 0xFFFF0000u) | (hi & 0xFFFFFFFFull) << 32); break;
        case 0xA: m_reg[0xA] = (hi >> 36 & 0xFFull) << 56; break;
        case 0xE: if (((uint32_t)hi & 0x7Eu) == 6u && (uint32_t)hi >> 8 == 0x524D50u) m_ownNext = (uint32_t)(hi >> 32);     // a model of a mod names its picture where the chip does not look
                  writeReg((uint32_t)hi & 0x7Fu, lo); break;
        case 0xF: break;
        case 0x0: writeReg(0, lo & 0x7FFu); break;
        default: writeReg(r, lo); break;
        }
        if (++m_regIndex == m_nreg) { m_regIndex = 0u; --m_loops; }
    }
}

// One register, by its number in the manual. A write of the same value is left out, because every real change costs a new State.
// 0 PRIM, 1 RGBAQ, 2 ST, 3 UV, 4 / 5 / C / D vertices, 6 / 7 TEX0, 16 / 17 TEX2, 50-53 transfers, 54 data, 60-62 SIGNAL, FINISH, LABEL.
void GsSoft::writeReg(uint32_t r, uint64_t v)
{
    switch (r)
    {
    case 0x00: if (m_reg[0] != v) { m_reg[0] = v; m_dirty = true; } m_count = 0; return;      // the same value again changes nothing
    case 0x01: case 0x02: case 0x03: case 0x0A: m_reg[r] = v; return;
    case 0x04: case 0x05: case 0x0C: case 0x0D:
        m_reg[r] = v;
        {
            Vertex &p = m_v[m_count++];
            p.x = (int)(v & 0xFFFFu); p.y = (int)(v >> 16 & 0xFFFFu);
            const bool withFog = r == 4u || r == 0xCu;
            p.z = withFog ? (uint32_t)(v >> 32) & 0xFFFFFFu : (uint32_t)(v >> 32);
            p.f = withFog ? (uint8_t)(v >> 56) : (uint8_t)(m_reg[0xA] >> 56);
            const uint64_t c = m_reg[1];
            p.r = (uint8_t)c; p.g = (uint8_t)(c >> 8); p.b = (uint8_t)(c >> 16); p.a = (uint8_t)(c >> 24); p.q = asFloat((uint32_t)(c >> 32));
            p.s = asFloat((uint32_t)m_reg[2]); p.t = asFloat((uint32_t)(m_reg[2] >> 32));
            p.u = (int)(m_reg[3] & 0x3FFFu); p.v = (int)(m_reg[3] >> 16 & 0x3FFFu);
        }
        vertex(r < 0xCu); return;
    case 0x06: case 0x07:
        if (m_ownPicture != m_ownNext) { m_ownPicture = m_ownNext; m_dirty = true; } m_ownNext = 0;
        if (m_reg[r] != v) { m_reg[r] = v; m_dirty = true; } loadClut(v, false); mipFromTex0((int)r - 6); return;
    case 0x16: case 0x17:
    {
        const uint64_t keep = 0x3FFull << 26 | 0xFFFFFull | (0x7ull << 34) | 0ull;   // TBP0 TBW TW TH TCC TFX
        const uint64_t mask = 0x3Full << 20 | (~0ull << 37); (void)keep;
        uint64_t &t = m_reg[r - 0x10u]; t = (t & ~mask) | (v & mask); m_dirty = true; loadClut(t, false); return;
    }
    case 0x3F: return;                                          // TEXFLUSH: nothing is cached
    case 0x50: case 0x51: case 0x52: m_reg[r] = v; return;
    case 0x53: m_reg[r] = v; startTransfer(); return;
    case 0x54: hostData((const uint8_t *)&v, 8u); return;
    default:
        if (r >= 0x59u) { if (onHostRegister) onHostRegister(hostContext, r, v); return; }
        if (r < 0x50u) { if (m_reg[r] != v) { m_reg[r] = v; m_dirty = true; } }
        return;
    }
}

// The smaller versions of a texture follow it directly in memory: works out their places as the chip does.
void GsSoft::mipFromTex0(int ctx)
{
    if (!(m_reg[0x14 + ctx] >> 9 & 1u)) return;                 // TEX1.MTBA: levels follow each other
    const uint64_t t = m_reg[6 + ctx]; uint32_t base = bits(t, 0, 14), bw = bits(t, 14, 6), w = 1u << bits(t, 26, 4), h = 1u << bits(t, 30, 4);
    static const int shift[4] = {2, 1, 0, -1}; const int c = sizeClass(bits(t, 20, 6)); uint64_t m = 0;
    for (int i = 0; i < 3; ++i)
    {
        const uint32_t bytes = shift[c] >= 0 ? (w * h) << shift[c] : (w * h) >> 1;
        base += std::max(1u, bytes >> 8); w = std::max(1u, w >> 1); h = std::max(1u, h >> 1); bw = std::max(1u, bw >> 1);
        m |= ((uint64_t)(base & 0x3FFFu) | (uint64_t)bw << 14) << (20 * i);
    }
    if (m_reg[0x34 + ctx] != m) { m_reg[0x34 + ctx] = m; m_dirty = true; }
}

// ---- CLUT -----------------------------------------------------------------------------------------
// Copies a palette from picture memory into the chip's own store, when the CLD field asks for it. The colours are turned into 32 bits
// later, in buildState, because that depends on TEXA.
void GsSoft::loadClut(uint64_t t, bool force)
{
    const uint32_t psm = bits(t, 20, 6), cbp = bits(t, 37, 14), cpsm = bits(t, 51, 4), csa = bits(t, 56, 5), cld = bits(t, 61, 3);
    const bool wide = psm == T8 || psm == T8H; if (!wide && psm != T4 && psm != T4HL && psm != T4HH) return;
    bool load = force;
    switch (cld)
    {
    case 1: load = true; break;
    case 2: load = true; m_cbp0 = cbp; break;
    case 3: load = true; m_cbp1 = cbp; break;
    case 4: if (m_cbp0 != cbp) { load = true; m_cbp0 = cbp; } break;
    case 5: if (m_cbp1 != cbp) { load = true; m_cbp1 = cbp; } break;
    default: break;
    }
    if (!load) return;
    const bool csm2 = bits(t, 55, 1); const uint64_t tc = m_reg[0x1C]; const uint32_t n = wide ? 256u : 16u;
    const uint32_t bw = csm2 ? bits(tc, 0, 6) : 1u, cou = bits(tc, 6, 6) * 16u, cov = bits(tc, 12, 10);
    if (!m_prims.empty() || m_gpu)
    {
        Pages p{};
        if (csm2) markPages(p, cpsm, cbp, bw, cou, cov, cou + n, cov + 1); else markPages(p, cpsm, cbp, 1, 0, 0, 16, 16);
        if (!m_prims.empty() && overlap(p, m_written)) { ++stats.why[0]; flush(); }
        fetchPages(p);
    }
    bool changed = m_clutKey == ~0ull; const auto store = [&](uint16_t &to, uint16_t c) { changed |= to != c; to = c; };
    for (uint32_t i = 0; i < n; ++i)
    {
        const uint32_t x = csm2 ? cou + i : (i & 7u) | (i >> 1 & 8u), y = csm2 ? cov : (i >> 4 & 0xEu) | (i >> 3 & 1u);
        const uint32_t c = readPixel(cpsm, cbp, bw, x, y);
        if (sizeClass(cpsm) == 0) { const uint32_t k = (csa * 16u + i) & 0xFFu; store(m_clut[k], (uint16_t)c); store(m_clut[k + 256u], (uint16_t)(c >> 16)); }
        else store(m_clut[(csa * 16u + i) & 0x1FFu], (uint16_t)c);
    }
    if (changed) { m_clutKey = 0; m_dirty = true; }
}

// ---- transfers ------------------------------------------------------------------------------------
// A transfer begins: 0 into picture memory, 1 out of it, 2 from one place in it to another. Draws the queue first if it touches the same pages.
void GsSoft::startTransfer()
{
    m_trxDir = (int)(m_reg[0x53] & 3u); m_tx = m_ty = 0u; m_partial.clear();
    const uint64_t b = m_reg[0x50], p = m_reg[0x51], r = m_reg[0x52]; const int w = (int)bits(r, 0, 12), h = (int)bits(r, 32, 12);
    if (m_trxDir > 2) return;
    if (m_trxDir != 1)                                          // what is there afterwards was not drawn (a copy of something drawn still counts as drawn)
    {
        Pages from{}, to{}; const int dx = (int)bits(p, 32, 11), dy = (int)bits(p, 48, 11);
        markPages(to, bits(b, 56, 6), bits(b, 32, 14), bits(b, 48, 6), dx, dy, dx + w, dy + h);
        if (m_trxDir == 2) markPages(from, bits(b, 24, 6), bits(b, 0, 14), bits(b, 16, 6), (int)bits(p, 0, 11), (int)bits(p, 16, 11), (int)bits(p, 0, 11) + w, (int)bits(p, 16, 11) + h);
        const bool copied = overlap(from, m_drawn); for (int i = 0; i < 16; ++i) if (copied) m_drawn[i] |= to[i]; else m_drawn[i] &= ~to[i];
        spoilDisplay(bits(b, 32, 14));
    }
    if (!m_prims.empty())
    {
        Pages src{}, dst{};
        const int sx = (int)bits(p, 0, 11), sy = (int)bits(p, 16, 11), dx = (int)bits(p, 32, 11), dy = (int)bits(p, 48, 11);
        if (m_trxDir != 0) markPages(src, bits(b, 24, 6), bits(b, 0, 14), bits(b, 16, 6), sx, sy, sx + w, sy + h);
        if (m_trxDir != 1) markPages(dst, bits(b, 56, 6), bits(b, 32, 14), bits(b, 48, 6), dx, dy, dx + w, dy + h);
        if (overlap(src, m_written) || overlap(dst, m_written) || overlap(dst, m_read) || overlap(dst, m_depthRead)) { ++stats.why[1]; flush(); }
    }
    if (m_gpu && m_trxDir != 1)
    {
        const uint32_t psm = bits(b, 56, 6), base = bits(b, 32, 14), bw = bits(b, 48, 6); const int dx = (int)bits(p, 32, 11), dy = (int)bits(p, 48, 11), c = sizeClass(psm);
        m_transfer = {}; markPages(m_transfer, psm, base, bw, dx, dy, dx + w, dy + h, 3);
        if (m_trxDir == 0 && !(base & 31u) && (c != 0 || psm == CT32 || psm == Z32))         // pages that are replaced from edge to edge: what the card has there is over
        {
            const int pw = c >= 2 ? 128 : 64, ph = c == 0 ? 32 : c == 3 ? 128 : 64; const uint32_t across = c >= 2 ? bw >> 1 : bw; bool flushed = m_prims.empty();
            for (int y = (dy + ph - 1) / ph; (y + 1) * ph <= dy + h; ++y) for (int x = (dx + pw - 1) / pw; (x + 1) * pw <= dx + w; ++x)
            { const uint32_t k = ((base >> 5) + (uint32_t)y * across + (uint32_t)x) & 511u; if (m_gpu->m_own[k] && !flushed) { flush(); flushed = true; } m_gpu->m_own[k] = false; m_gpu->m_stale[k] = false; }
        }
        if (m_trxDir == 2)
        {
            Pages from{}; const int sx = (int)bits(p, 0, 11), sy = (int)bits(p, 16, 11); markPages(from, bits(b, 24, 6), bits(b, 0, 14), bits(b, 16, 6), sx, sy, sx + w, sy + h, 3);
            const auto f = GsGpu::flat(from), t = GsGpu::flat(m_transfer); if (!m_prims.empty() && ((f | t) & GsGpu::flat(m_written)).any()) flush();
            if (((f | t) & m_gpu->m_own).any()) { m_gpu->move(bits(b, 24, 6), bits(b, 0, 14), bits(b, 16, 6), (uint32_t)sx, (uint32_t)sy, (uint32_t)w, (uint32_t)h, psm, base, bw, (uint32_t)dx, (uint32_t)dy, t); m_trxDir = 3; return; }
            m_gpu->m_dirty |= t;
        }
    }
    if (m_trxDir == 2) { localCopy(); m_trxDir = 3; }
}

// Picture data arriving. It may come in pieces that end in the middle of a pixel (m_partial). With a card, data that lands on something
// the card has drawn is sent there as well (scatter); everything else only marks its pages (m_dirty), which go over before the next drawing.
void GsSoft::hostData(const uint8_t *data, uint32_t size)
{
    if (m_trxDir != 0) return;
    const uint64_t b = m_reg[0x50], p = m_reg[0x51], r = m_reg[0x52];
    const uint32_t base = bits(b, 32, 14), bw = bits(b, 48, 6), psm = bits(b, 56, 6), dx = bits(p, 32, 11), dy = bits(p, 48, 11), w = bits(r, 0, 12), h = bits(r, 32, 12);
    if (!w || !h) return;
    bool scatter = false; const uint32_t first = m_ty * w + m_tx;
    if (m_gpu)
    {
        const auto t = GsGpu::flat(m_transfer); if (!m_prims.empty() && (t & GsGpu::flat(m_written)).any()) flush();
        scatter = (t & m_gpu->m_own).any(); m_gpu->m_dirty |= t & ~m_gpu->m_own; m_values.clear();
    }
    std::vector<uint8_t> joined;
    if (!m_partial.empty()) { joined = m_partial; joined.insert(joined.end(), data, data + size); data = joined.data(); size = (uint32_t)joined.size(); m_partial.clear(); }
    auto put = [&](uint32_t v) { if (scatter) m_values.push_back(v); writePixel(psm, base, bw, (dx + m_tx) & 2047u, (dy + m_ty) & 2047u, v); if (++m_tx == w) { m_tx = 0u; if (++m_ty == h) m_trxDir = 3; } };
    uint32_t unit;
    switch (psm) { case CT32: case Z32: unit = 4; break; case CT24: case Z24: unit = 3; break; case T8: case T8H: case T4: case T4HL: case T4HH: unit = 1; break; default: unit = 2; }
    uint32_t at = 0;
    // The usual formats a row at a time: the page and the line of the table stay the same for a whole stretch.
    const int c = sizeClass(psm);
    if (!scatter && dx + w <= 2048u && dy + h <= 2048u && (psm == CT32 || psm == Z32 || c != 0) && !(c == 3 && ((w | m_tx | dx) & 1u)))
    {
        const uint32_t *l = luts().of(psm), pw = c >= 2 ? 128u : 64u, across = c >= 2 ? bw >> 1 : bw; uint8_t *bytes = (uint8_t *)m_vram; uint16_t *halves = (uint16_t *)m_vram;
        const uint32_t ys = c == 0 ? 5u : c == 3 ? 7u : 6u, page = 2048u << c, start = base * (64u << c), mask = (0x100000u << c) - 1u;
        while (m_trxDir == 0)
        {
            const uint32_t have = c == 3 ? (size - at) * 2u : (size - at) / unit, x = dx + m_tx, y = dy + m_ty, n = std::min({have, w - m_tx, pw - (x & (pw - 1u))}); if (!n) break;
            const uint32_t o = start + ((y >> ys) * across + x / pw) * page, *row = l + ((y & ((1u << ys) - 1u)) << 7 | (x & (pw - 1u))); const uint8_t *from = data + at;
            if (c == 0) for (uint32_t i = 0; i < n; ++i) std::memcpy(m_vram + ((o + row[i]) & mask), from + i * 4u, 4u);
            else if (c == 1) for (uint32_t i = 0; i < n; ++i) std::memcpy(halves + ((o + row[i]) & mask), from + i * 2u, 2u);
            else if (c == 2) for (uint32_t i = 0; i < n; ++i) bytes[(o + row[i]) & mask] = from[i];
            else for (uint32_t i = 0; i < n; ++i) { const uint32_t t = (o + row[i]) & mask, sh = (t & 1u) * 4u; bytes[t >> 1] = (uint8_t)((bytes[t >> 1] & ~(15u << sh)) | (from[i >> 1] >> ((i & 1u) * 4u) & 15u) << sh); }
            at += c == 3 ? n / 2u : n * unit; m_tx += n; if (m_tx == w) { m_tx = 0u; if (++m_ty == h) m_trxDir = 3; }
        }
    }
    // The menus keep their textures in the top byte of the depth buffer (24 bits) and load them again for every picture.
    if (psm == T8H && dx + w <= 2048u && dy + h <= 2048u)
    {
        const uint32_t *l = luts().of(psm); uint8_t *bytes = (uint8_t *)m_vram; if (scatter) m_values.reserve(size);
        while (m_trxDir == 0)
        {
            const uint32_t x = dx + m_tx, y = dy + m_ty, n = std::min({size - at, w - m_tx, 64u - (x & 63u)}); if (!n) break;
            const uint32_t o = base * 64u + ((y >> 5) * bw + x / 64u) * 2048u, *row = l + ((y & 31u) << 7 | (x & 63u)); const uint8_t *from = data + at;
            for (uint32_t i = 0; i < n; ++i) bytes[((o + row[i]) & 0xFFFFFu) * 4u + 3u] = from[i];
            if (scatter) { const size_t k = m_values.size(); m_values.resize(k + n); for (uint32_t i = 0; i < n; ++i) m_values[k + i] = from[i]; }
            at += n; m_tx += n; if (m_tx == w) { m_tx = 0u; if (++m_ty == h) m_trxDir = 3; }
        }
    }
    for (; at + unit <= size && m_trxDir == 0; at += unit)
    {
        if (unit == 4) { uint32_t v; std::memcpy(&v, data + at, 4); put(v); }
        else if (unit == 3) put((uint32_t)data[at] | (uint32_t)data[at + 1] << 8 | (uint32_t)data[at + 2] << 16);
        else if (unit == 2) put((uint32_t)data[at] | (uint32_t)data[at + 1] << 8);
        else if (psm == T8 || psm == T8H) put(data[at]);
        else { put(data[at] & 15u); if (m_trxDir == 0) put(data[at] >> 4); }
    }
    if (m_trxDir == 0 && at < size) m_partial.assign(data + at, data + size);
    if (m_gpu && m_gpu->m_textures && m_trxDir == 3) { m_gpu->m_textures->loaded(psm, base, bw, (int)dx, (int)dy, (int)w, (int)h); m_dirty = true; }
    if (scatter) m_gpu->put(psm, base, bw, dx, dy, w, h, first, m_values);      // onto something drawn: the card has to do it as well
}

// A copy inside picture memory. dir: which corner it starts from, important when source and target overlap.
void GsSoft::localCopy()
{
    const uint64_t b = m_reg[0x50], p = m_reg[0x51], r = m_reg[0x52]; const uint32_t w = bits(r, 0, 12), h = bits(r, 32, 12), dir = bits(p, 59, 2);
    const uint32_t sx = bits(p, 0, 11), sy = bits(p, 16, 11), dx = bits(p, 32, 11), dy = bits(p, 48, 11);
    const uint32_t psm = bits(b, 24, 6), sb = bits(b, 0, 14), sw = bits(b, 16, 6), db = bits(b, 32, 14), dw = bits(b, 48, 6), *l = luts().of(psm);
    // The usual case, both sides in one format and inside the 2048 square: the same pixels in the same order, without the calls.
    if (psm == bits(b, 56, 6) && sx + w <= 2048u && sy + h <= 2048u && dx + w <= 2048u && dy + h <= 2048u && (psm == T8 || psm == T4 || psm == CT32 || psm == Z32))
    {
        const uint32_t pw = psm == T8 || psm == T4 ? 128u : 64u, ph = psm == T4 ? 128u : psm == T8 ? 64u : 32u, across = psm == T8 || psm == T4 ? 1u : 0u;
        if (((sx | dx | w) & (pw - 1u)) == 0u && ((sy | dy | h) & (ph - 1u)) == 0u)       // whole pages: one block each
        {
            const uint32_t pages = w / pw * (h / ph); bool plain = pages <= 64u; uint32_t from[64], to[64];
            for (uint32_t k = 0; plain && k < pages; ++k)
            {
                const uint32_t i = k % (w / pw), j = k / (w / pw);
                from[k] = sb * 64u + ((sy / ph + j) * (sw >> across) + sx / pw + i) * 2048u; to[k] = db * 64u + ((dy / ph + j) * (dw >> across) + dx / pw + i) * 2048u;
                plain = from[k] + 2048u <= 0x100000u && to[k] + 2048u <= 0x100000u;
            }
            for (uint32_t k = 0; plain && k < pages; ++k) for (uint32_t n = 0; n < pages; ++n) plain &= from[k] + 2048u <= to[n] || to[n] + 2048u <= from[k];
            if (plain) { for (uint32_t k = 0; k < pages; ++k) std::memcpy(m_vram + to[k], m_vram + from[k], 8192u); return; }
        }
        auto each = [&](auto pixel) { for (uint32_t j = 0; j < h; ++j) { const uint32_t y = dir & 1u ? h - 1u - j : j; for (uint32_t i = 0; i < w; ++i) { const uint32_t x = dir & 2u ? w - 1u - i : i; pixel(sx + x, sy + y, dx + x, dy + y); } } };
        uint8_t *bytes = (uint8_t *)m_vram; uint32_t *words = m_vram;
        if (psm == T8) each([=](uint32_t x, uint32_t y, uint32_t u, uint32_t v) { bytes[at8(l, db, dw, u, v)] = bytes[at8(l, sb, sw, x, y)]; });
        else if (psm == T4) each([=](uint32_t x, uint32_t y, uint32_t u, uint32_t v) { const uint32_t f = at4(l, sb, sw, x, y), t = at4(l, db, dw, u, v), s = (t & 1u) * 4u, c = bytes[f >> 1] >> ((f & 1u) * 4u) & 15u; bytes[t >> 1] = (uint8_t)((bytes[t >> 1] & ~(15u << s)) | c << s); });
        else each([=](uint32_t x, uint32_t y, uint32_t u, uint32_t v) { words[at32(l, db, dw, u, v)] = words[at32(l, sb, sw, x, y)]; });
        return;
    }
    for (uint32_t j = 0; j < h; ++j) for (uint32_t i = 0; i < w; ++i)
    {
        const uint32_t x = dir & 2u ? w - 1u - i : i, y = dir & 1u ? h - 1u - j : j;
        writePixel(bits(b, 56, 6), bits(b, 32, 14), bits(b, 48, 6), (dx + x) & 2047u, (dy + y) & 2047u, readPixel(bits(b, 24, 6), bits(b, 0, 14), bits(b, 16, 6), (sx + x) & 2047u, (sy + y) & 2047u));
    }
}

// The game reads picture memory back (through VIF1).
uint32_t GsSoft::readTransfer(uint8_t *dst, uint32_t maxBytes)
{
    if (m_trxDir != 1) return 0u;
    flush();
    if (m_gpu) { const uint64_t b = m_reg[0x50], p = m_reg[0x51], r = m_reg[0x52]; Pages from{}; markPages(from, bits(b, 24, 6), bits(b, 0, 14), bits(b, 16, 6), (int)bits(p, 0, 11), (int)bits(p, 16, 11), (int)(bits(p, 0, 11) + bits(r, 0, 12)), (int)(bits(p, 16, 11) + bits(r, 32, 12)), 3); fetchPages(from); }
    const uint64_t b = m_reg[0x50], p = m_reg[0x51], r = m_reg[0x52]; const uint32_t psm = bits(b, 24, 6), w = bits(r, 0, 12), h = bits(r, 32, 12);
    uint32_t n = 0; auto next = [&] { const uint32_t v = readPixel(psm, bits(b, 0, 14), bits(b, 16, 6), (bits(p, 0, 11) + m_tx) & 2047u, (bits(p, 16, 11) + m_ty) & 2047u);
                                      if (++m_tx == w) { m_tx = 0u; if (++m_ty == h) m_trxDir = 3; } return v; };
    const int c = sizeClass(psm); const uint32_t unit = psm == CT24 || psm == Z24 ? 3u : (psm == T8H || psm == T4HL || psm == T4HH || c >= 2) ? 1u : c == 1 ? 2u : 4u;
    while (m_trxDir == 1 && n + unit <= maxBytes)
    {
        uint32_t v = next(); if (psm == T4 || psm == T4HL || psm == T4HH) v |= (m_trxDir == 1 ? next() : 0u) << 4;
        std::memcpy(dst + n, &v, unit); n += unit;
    }
    return n;
}

// ---- primitives -----------------------------------------------------------------------------------
// A vertex is complete. Enough of them make a primitive; strips and fans keep the ones they share. draw = false only moves the strip on.
void GsSoft::vertex(bool draw)
{
    const int type = (int)(m_reg[0] & 7u); static const int need[8] = {1, 2, 2, 3, 3, 3, 2, 1};
    if (m_count < need[type]) return;
    if (draw && type != 7)
    {
        if (type == 0) queue(1, m_v[0], m_v[0], m_v[0]);
        else if (type <= 2) queue(2, m_v[0], m_v[1], m_v[1]);
        else if (type == 6) queue(6, m_v[0], m_v[1], m_v[1]);
        else queue(3, m_v[0], m_v[1], m_v[2]);
    }
    switch (type)
    {
    case 2: m_v[0] = m_v[1]; m_count = 1; break;
    case 4: m_v[0] = m_v[1]; m_v[1] = m_v[2]; m_count = 2; break;
    case 5: m_v[1] = m_v[2]; m_count = 2; break;
    default: m_count = 0; break;
    }
}

// Everything the drawing needs to know, decoded from the registers once and shared by all primitives until a register changes.
const GsSoft::State *GsSoft::buildState()
{
    const uint64_t prim = (m_reg[0x1A] & 1u) ? m_reg[0] : (m_reg[0] & 7u) | (m_reg[0x1B] & ~7ull);
    const int x = (int)(prim >> 9 & 1u);
    m_states.emplace_back(new State{}); State &s = *m_states.back(); s.index = (uint32_t)m_states.size() - 1u;
    const uint64_t frame = m_reg[0x4C + x], zbuf = m_reg[0x4E + x], test = m_reg[0x47 + x], sc = m_reg[0x40 + x], al = m_reg[0x42 + x], t0 = m_reg[6 + x], t1 = m_reg[0x14 + x], cl = m_reg[8 + x], ta = m_reg[0x3B];
    s.frameBase = bits(frame, 0, 9) * 32u; s.frameWidth = bits(frame, 16, 6); s.framePsm = bits(frame, 24, 6); s.frameMask = (uint32_t)(frame >> 32);
    s.zBase = bits(zbuf, 0, 9) * 32u; s.zPsm = bits(zbuf, 24, 4) | 0x30u;
    const uint32_t ztst = test >> 16 & 1u ? bits(test, 17, 2) : 1u;
    s.zWrite = !(zbuf >> 32 & 1u); s.zTest = ztst >= 2u; s.zGreaterOnly = ztst == 3u; s.zNever = ztst == 0u; s.colorWrite = s.frameMask != 0xFFFFFFFFu;
    s.scx0 = (int)bits(sc, 0, 11); s.scx1 = (int)bits(sc, 16, 11) + 1; s.scy0 = (int)bits(sc, 32, 11); s.scy1 = (int)bits(sc, 48, 11) + 1;
    s.gouraud = prim >> 3 & 1u; s.textured = prim >> 4 & 1u; s.fog = prim >> 5 & 1u; s.blend = prim >> 6 & 1u; s.fst = prim >> 8 & 1u;
    s.alphaTest = test & 1u; s.atst = bits(test, 1, 3); s.aref = bits(test, 4, 8); s.afail = bits(test, 12, 2); s.date = test >> 14 & 1u; s.datm = test >> 15 & 1u;
    if (s.alphaTest && s.atst == 1u) s.alphaTest = false;
    if (s.framePsm == CT24 || s.framePsm == Z24) s.date = false;
    s.a = bits(al, 0, 2); s.b = bits(al, 2, 2); s.c = bits(al, 4, 2); s.d = bits(al, 6, 2); s.fix = bits(al, 32, 8);
    s.colclamp = m_reg[0x46] & 1u; s.pabe = m_reg[0x49] & 1u; s.fba = m_reg[0x4A + x] & 1u; s.dither = (m_reg[0x45] & 1u) && sizeClass(s.framePsm) == 1;
    for (int j = 0; j < 4; ++j) for (int i = 0; i < 4; ++i) { const int v = (int)bits(m_reg[0x44], (j * 4 + i) * 4, 3); s.dimx[j][i] = (int8_t)(v >= 4 ? v - 8 : v); }
    s.fogR = bits(m_reg[0x3D], 0, 8); s.fogG = bits(m_reg[0x3D], 8, 8); s.fogB = bits(m_reg[0x3D], 16, 8); s.scanmsk = m_reg[0x22] & 3u;
    s.frameLut = luts().of(s.framePsm); s.zLut = luts().of(s.zPsm);
    if (s.textured)
    {
        s.texPsm = bits(t0, 20, 6); s.tw = std::min(10u, bits(t0, 26, 4)); s.th = std::min(10u, bits(t0, 30, 4)); s.texW = 1 << s.tw; s.texH = 1 << s.th;
        s.tcc = t0 >> 34 & 1u; s.tfx = bits(t0, 35, 2); s.texLut = luts().of(s.texPsm); s.texSteps = g_steps.t[Steps::index(s.texPsm)];
        s.texBase[0] = bits(t0, 0, 14); s.texBw[0] = bits(t0, 14, 6);
        for (int i = 0; i < 6; ++i) { const uint64_t m = m_reg[(i < 3 ? 0x34 : 0x36) + x]; s.texBase[i + 1] = bits(m, (i % 3) * 20, 14); s.texBw[i + 1] = bits(m, (i % 3) * 20 + 14, 6); }
        s.wms = bits(cl, 0, 2); s.wmt = bits(cl, 2, 2); s.minu = (int)bits(cl, 4, 10); s.maxu = (int)bits(cl, 14, 10); s.minv = (int)bits(cl, 24, 10); s.maxv = (int)bits(cl, 34, 10);
        s.lodFixed = t1 & 1u; s.maxLevel = std::min(6, (int)bits(t1, 2, 3)); s.magLinear = t1 >> 5 & 1u; s.minFilter = bits(t1, 6, 3); s.lodL = (int)bits(t1, 19, 2);
        int k = (int)bits(t1, 32, 12); if (k >= 2048) k -= 4096; s.lodK = (float)k / 16.0f;
        s.ta0 = bits(ta, 0, 8); s.ta1 = bits(ta, 32, 8); s.aem = ta >> 15 & 1u;
        const bool wide = s.texPsm == T8 || s.texPsm == T8H;
        if (wide || s.texPsm == T4 || s.texPsm == T4HL || s.texPsm == T4HH)
        {
            const uint32_t cpsm = bits(t0, 51, 4), csa = bits(t0, 56, 5), n = wide ? 256u : 16u; const uint64_t key = 1ull + (cpsm | csa << 4 | (wide ? 512u : 0u) | s.ta0 << 10 | s.ta1 << 18 | (s.aem ? 1u << 26 : 0u));
            if (key != m_clutKey || m_palettes.empty())
            {
                m_palettes.emplace_back(new uint32_t[256]); uint32_t *p = m_palettes.back().get(); m_clutKey = key;
                for (uint32_t i = 0; i < n; ++i)
                    if (sizeClass(cpsm) == 0)
                    {
                        const uint32_t e = (csa * 16u + i) & 0xFFu; uint32_t c = m_clut[e] | (uint32_t)m_clut[e + 256u] << 16;
                        if (cpsm == CT24) { c &= 0xFFFFFFu; c |= (s.aem && !c ? 0u : s.ta0) << 24; }
                        p[i] = c;
                    }
                    else
                    {
                        const uint32_t c = m_clut[(csa * 16u + i) & 0x1FFu];
                        p[i] = (from16(c) & 0xFFFFFFu) | (c & 0x8000u ? s.ta1 : s.aem && !c ? 0u : s.ta0) << 24;
                    }
            }
            s.palette = m_palettes.back().get(); s.paletteIndex = (uint32_t)m_palettes.size() - 1u;
            if (m_gpu && m_gpu->m_textures) s.number = m_gpu->m_textures->see({s.texBase[0], s.texBw[0], s.texPsm, s.texW, s.texH, s.palette}, s.loadedSize);
            if (m_ownPicture && m_gpu && m_gpu->m_textures) if (const uint32_t n = m_gpu->m_textures->own(m_ownPicture)) { s.number = n; if (!s.loadedSize) s.loadedSize = (uint32_t)s.texW | (uint32_t)s.texH << 16; }
        }
    }
    m_prim = prim;
    return &s;
}

// Does every pixel read only itself? The game counts its shadows like this: triangles that take the alpha bits of the picture through a
// palette and write them back in place. The bands keep the order of drawing, so such a triangle needs no flush. (v relative to the window)
bool GsSoft::readsItself(const State &s, int kind, const Vertex *v, int x1, int y1, const Pages &tex) const
{
    if (kind != 3 || s.zWrite || s.magLinear || s.minFilter != 0u || s.texBase[0] != s.frameBase || s.texBw[0] != s.frameWidth || x1 > s.texW || y1 > s.texH) return false;
    if ((s.framePsm != CT32 && s.framePsm != CT24) || (s.texPsm != CT32 && s.texPsm != CT24 && s.texPsm != T8H && s.texPsm != T4HL && s.texPsm != T4HH)) return false;
    if (s.wms > 1u || s.wmt > 1u || (!s.fst && !(v[0].q > 0.0f && v[0].q == v[1].q && v[0].q == v[2].q))) return false;
    for (int i = 0; i < 3; ++i)
    {
        const float du = (s.fst ? (float)v[i].u / 16.0f : v[i].s / v[i].q * (float)s.texW) - (float)v[i].x / 16.0f;
        const float dv = (s.fst ? (float)v[i].v / 16.0f : v[i].t / v[i].q * (float)s.texH) - (float)v[i].y / 16.0f;
        if (!(du > 0.05f && du < 0.95f && dv > 0.05f && dv < 0.95f)) return false;
    }
    Pages depth{}; markPages(depth, s.zPsm, s.zBase, s.frameWidth, s.scx0, s.scy0, s.scx1, s.scy1);
    return !overlap(tex, depth);
}

// Does a primitive read other lines of the very area it draws to (soft focus: the picture over itself, slightly shifted)? Then its lines
// depend on each other, and sharing them between threads would make the result a matter of luck.
bool GsSoft::readsNeighbours(const State &s, int kind, const Vertex *v, int x0, int y0, int x1, int y1)
{
    if (s.texBase[0] != s.frameBase || s.texBw[0] != s.frameWidth || sizeClass(s.texPsm) != sizeClass(s.framePsm) || (kind != 3 && kind != 6)) return false;
    float lo[2] = {1e9f, 1e9f}, hi[2] = {-1e9f, -1e9f}; const bool filtered = s.magLinear || s.minFilter == 1u || s.minFilter >= 4u;
    const auto coord = [&](const Vertex &p, float q, int k) { return s.fst ? (float)(k ? p.v : p.u) / 16.0f : (k ? p.t : p.s) / q * (float)(k ? s.texH : s.texW); };
    for (int k = 0; k < 2; ++k)
    {
        if (kind == 6)                                               // the first and the last pixel say it all
        {
            const float a = coord(v[0], v[1].q, k), b = coord(v[1], v[1].q, k), p = (float)(k ? v[0].y : v[0].x) / 16.0f, w = (float)(k ? v[1].y - v[0].y : v[1].x - v[0].x) / 16.0f; if (w == 0.0f) return false;
            const float f = a + ((float)(k ? y0 : x0) - p) * (b - a) / w, l = a + ((float)(k ? y1 : x1) - 1.0f - p) * (b - a) / w; lo[k] = std::min(f, l); hi[k] = std::max(f, l);
        }
        else for (int i = 0; i < 3; ++i) { const float c = coord(v[i], v[i].q, k); lo[k] = std::min(lo[k], c); hi[k] = std::max(hi[k], c); }
        if (!(lo[k] > -1e6f && hi[k] < 1e6f)) return true;
        if (filtered) { lo[k] -= 0.5f; hi[k] += 0.5f; }
    }
    if (kind == 6 && !filtered && (int)std::floor(lo[1]) == y0 && (int)std::floor(hi[1]) == y1 - 1) return false;       // every line reads itself
    return std::floor(lo[0]) < (float)x1 && std::floor(hi[0]) >= (float)x0 && std::floor(lo[1]) < (float)y1 && std::floor(hi[1]) >= (float)y0;
}

// One primitive into the queue: place in the window, shift for the finer picture, clipping box, and the question whether the queue
// has to be drawn first. This is where the console's order of drawing is protected.
void GsSoft::queue(int kind, const Vertex &a, const Vertex &b, const Vertex &c)
{
    Prim p; p.kind = (uint8_t)kind; p.v[0] = a; p.v[1] = b; p.v[2] = c;
    for (int attempt = 0;; ++attempt)
    {
        const bool fresh = m_dirty || !m_state;
        if (fresh)
        {
            m_state = buildState(); m_dirty = false;
            const State &s = *m_state;
            const uint64_t target = (uint64_t)s.frameBase | (uint64_t)s.frameWidth << 14 | (uint64_t)s.framePsm << 20 | (uint64_t)s.zBase << 26 | (uint64_t)s.zPsm << 40;
            if (!m_prims.empty() && target != m_target) { ++stats.why[2]; flush(); continue; }
            m_target = target;
        }
        break;
    }
    const State s = *m_state; p.st = m_state;                    // a copy: a flush below throws the object away
    const int x = (int)(m_prim >> 9 & 1u), ox = (int)(m_reg[0x18 + x] & 0xFFFFu), oy = (int)(m_reg[0x18 + x] >> 32 & 0xFFFFu);
    const int n = kind == 1 ? 1 : kind == 3 ? 3 : 2; p.shifted = 0u;
    int x0 = 1 << 30, x1 = -(1 << 30), y0 = x0, y1 = x1;
    for (int i = 0; i < 3; ++i) { p.v[i].x -= ox; p.v[i].y -= oy; if (s.fst) p.v[i].q = 1.0f; }
    Pages mine{}, tex{}; if (s.textured) markTexture(tex, s, kind, p.v);
    const Vertex plain[3] = {p.v[0], p.v[1], p.v[2]};
    const bool fine = m_gpu && m_gpu->scale() > 1;               // the card draws all the shifted pictures from one list
    if ((m_shiftX | m_shiftY) || fine)
    {
        // A picture that was drawn already has the shift in it, so it is read as if there were none; a sprite that shows it stays where it is.
        // So does one that shows a texture dot for dot: between its dots there is nothing to see.
        const bool picture = s.textured && overlap(tex, m_drawn); bool stay = kind == 6 && picture;
        if (kind == 6 && s.textured && !stay)
        {
            const float q = p.v[1].q, w = std::fabs((float)(p.v[1].x - p.v[0].x)) / 16.0f, h = std::fabs((float)(p.v[1].y - p.v[0].y)) / 16.0f;
            const float tw = s.fst ? std::fabs((float)(p.v[1].u - p.v[0].u)) / 16.0f : std::fabs(p.v[1].s - p.v[0].s) / q * (float)s.texW, th = s.fst ? std::fabs((float)(p.v[1].v - p.v[0].v)) / 16.0f : std::fabs(p.v[1].t - p.v[0].t) / q * (float)s.texH;
            stay = std::fabs(tw - w) <= 0.1f * w && std::fabs(th - h) <= 0.1f * h;
        }
        if (!stay) { if (!fine) for (Vertex &v : p.v) { v.x -= m_shiftX; v.y -= m_shiftY; } p.shifted = picture ? 2u : 1u; }
    }
    for (int i = 0; i < n; ++i) { x0 = std::min(x0, p.v[i].x); x1 = std::max(x1, p.v[i].x); y0 = std::min(y0, p.v[i].y); y1 = std::max(y1, p.v[i].y); }
    if (fine && p.shifted) { x0 -= 15; y0 -= 15; }
    if (!s.gouraud) for (int i = 0; i < n - 1; ++i) { const Vertex &l = p.v[n - 1]; p.v[i].r = l.r; p.v[i].g = l.g; p.v[i].b = l.b; p.v[i].a = l.a; }
    if (kind == 1 || kind == 2) { x0 = x0 >> 4; y0 = y0 >> 4; x1 = (x1 >> 4) + 2; y1 = (y1 >> 4) + 2; }
    else { x0 = ceil16(x0); y0 = ceil16(y0); x1 = ceil16(x1); y1 = ceil16(y1); }
    x0 = std::max(x0, s.scx0); y0 = std::max(y0, s.scy0); x1 = std::min(x1, s.scx1); y1 = std::min(y1, s.scy1);
    if (x0 >= x1 || y0 >= y1 || s.zNever || (!s.colorWrite && !s.zWrite)) return;
    p.y0 = y0; p.y1 = y1;
    if (progressive)
    {
        bool copying = false; for (const Full &f : m_full) copying |= f.base == s.frameBase;
        if (!copying && m_copying) m_skip = m_skipNext;
        m_copying = copying; if (copying && s.textured) m_scene = s.texBase[0];
        // The after-image lives in a small picture of its own: what was in it, a little weaker, plus those pixels of the scene whose alpha is below 128, tinted. In a picture that is left out
        // the scene is still the finished one from before, with its alpha wiped: all of it would go in, and the next picture shown would have the tint everywhere. So it waits, too.
        if (kind == 6 && s.textured && s.texBase[0] == m_scene && s.frameWidth == 2u && s.alphaTest && s.atst == 2u && s.aref == 128u && s.blend) m_trail = s.frameBase;
        if (m_skip && (copying || s.frameBase == m_scene || (s.frameBase == m_trail && s.frameWidth == 2u && kind == 6 && s.textured))) return;
    }
    if (m_gpu && (gsLight.shade || gsLight.lamps || (gsLight.sun && gsLight.bright > 0.0f)))                                  // the scene is finished when the game reads it for the first time, to make its glow or its blur
    {
        if (s.frameWidth >= 10u) { m_lit.done = false; m_lit.solid = 0; }
        else if (kind == 3 && s.zWrite && s.colorWrite && s.frameWidth == 9u && s.framePsm == CT32)
        { if (m_lit.base != s.frameBase) m_lit = {}; m_lit.base = s.frameBase; m_lit.width = s.frameWidth; m_lit.psm = s.framePsm; m_lit.zBase = s.zBase; m_lit.zPsm = s.zPsm; m_lit.w = std::max(m_lit.w, std::min(s.scx1, 576)); m_lit.h = std::max(m_lit.h, std::min(s.scy1, 448)); ++m_lit.solid; }
        else if (!m_lit.done && m_lit.solid > 200u && s.textured && s.texBase[0] == m_lit.base && s.frameBase != m_lit.base && s.frameWidth < 9u && sizeClass(m_lit.zPsm) == 0)
        {
            m_lit.done = true; if (!m_prims.empty()) { const uint64_t target = m_target; flush(); m_state = buildState(); m_dirty = false; m_target = target; p.st = m_state; }
            Pages all{}; markPages(all, m_lit.psm, m_lit.base, m_lit.width, 0, 0, m_lit.w, m_lit.h); m_gpu->light(m_lit.base, m_lit.width, m_lit.psm, m_lit.zBase, m_lit.zPsm, m_lit.w, m_lit.h, GsGpu::flat(all));
        }
        else if (m_lit.done && m_gpu->sparksNow() != GsGpu::NoSparks)                          // more comes into the scene after that, up to the moment the game makes its glow (a picture 4 x 64 wide): sparks, fire and rays in a fight, the halos of street lamps elsewhere
        {
            const auto now = [&] { if (!m_prims.empty()) { const uint64_t target = m_target; flush(); m_state = buildState(); m_dirty = false; m_target = target; p.st = m_state; } };
            if (s.frameWidth == 4u && s.textured && s.texBase[0] == m_lit.base) { if (m_gpu->sparksNow() == GsGpu::SeeSparks) { now(); m_gpu->sparks(); } else m_gpu->noSparks(); }
            else if (kind == 3 && s.frameBase == m_lit.base && s.blend && s.colorWrite && !s.zWrite && s.textured && m_gpu->sparksNow() == GsGpu::AwaitSparks) { now(); m_gpu->beforeSparks(); }
        }
    }
    if (m_gpu && gsLight.soft && s.framePsm == CT32 && s.frameWidth == 9u && !s.zWrite && sizeClass(s.zPsm) == 0)             // figures' shadows: first counted in the top bits, then darkened where the count says so
    {
        if (kind == 3 && s.frameMask == 0xFFFFFFu && s.zGreaterOnly && s.textured && s.texPsm == T4HH && s.texBase[0] == s.frameBase)
        {
            if (m_shadow.done || m_shadow.x0 >= m_shadow.x1) { m_shadow.x0 = x0; m_shadow.y0 = y0; m_shadow.x1 = x1; m_shadow.y1 = y1; m_shadow.done = false; }
            else { m_shadow.x0 = std::min(m_shadow.x0, x0); m_shadow.y0 = std::min(m_shadow.y0, y0); m_shadow.x1 = std::max(m_shadow.x1, x1); m_shadow.y1 = std::max(m_shadow.y1, y1); }
        }
        else if (kind == 6 && s.frameMask == 0u && !s.textured && s.date && s.datm && s.fba && s.blend && s.a == 0u && s.b == 1u && s.c == 0u && s.d == 1u)
        {
            if (m_shadow.done) return;                                                // the other strips of the same step
            if (m_shadow.x0 < m_shadow.x1)
            {
                if (!m_prims.empty()) { const uint64_t target = m_target; flush(); m_state = buildState(); m_dirty = false; m_target = target; p.st = m_state; }
                Pages all{}; const int w = std::min(s.scx1, 576), h = std::min(s.scy1, 448); markPages(all, s.framePsm, s.frameBase, s.frameWidth, 0, 0, w, h); const Vertex &v = p.v[n - 1];
                if (m_gpu->soften(s.frameBase, s.frameWidth, s.framePsm, s.zBase, s.zPsm, w, h, m_shadow.x0 - 15, m_shadow.y0 - 15, m_shadow.x1 + 15, m_shadow.y1 + 15, (uint32_t)v.r | (uint32_t)v.g << 8 | (uint32_t)v.b << 16, (float)v.a / 128.0f, GsGpu::flat(all))) { m_shadow.done = true; return; }
            }
        }
    }
    if (progressive && s.colorWrite)
    {
        if (kind == 6 && s.textured && copyToDisplay(s, plain, tex)) { if (m_helper) return; if (!m_state) { m_state = buildState(); m_dirty = false; p.st = m_state; } }
        else spoilDisplay(s.frameBase);
    }
    const bool deep = s.framePsm == CT32 || s.framePsm == Z32;
    markPages(mine, s.framePsm, s.frameBase, s.frameWidth, x0, y0, x1, y1, !s.colorWrite ? 0 : deep ? ((s.frameMask & 0xFFFFFFu) != 0xFFFFFFu ? 1 : 0) | (s.frameMask >> 24 != 0xFFu ? 2 : 0) : -1);
    if (s.zWrite) markPages(mine, s.zPsm, s.zBase, s.frameWidth, x0, y0, x1, y1);
    const bool own = s.textured && overlap(tex, mine) && readsItself(s, kind, plain, x1, y1, tex);
    if (!m_prims.empty())
    {
        const bool drawn = s.textured && !own && overlap(tex, m_written), read = overlap(mine, m_read);      // reads what is queued; draws on what the queue still reads
        if (drawn || read)
        {
            ++stats.why[drawn ? 3 : 4]; const uint64_t target = m_target; flush();                   // the state object goes with the queue: make it again
            m_state = buildState(); m_dirty = false; m_target = target; p.st = m_state;
        }
    }
    for (int i = 0; i < 16; ++i) m_drawn[i] |= mine[i];
    if (s.textured && !own && (m_n > 1 || m_gpu) && overlap(tex, mine) && readsNeighbours(*p.st, kind, plain, x0, y0, x1, y1))
    {
        if (!m_prims.empty()) { const uint64_t target = m_target; flush(); m_state = buildState(); m_dirty = false; m_target = target; p.st = m_state; }
        if (m_gpu) drawAlone(p, mine);
        else { const int bands = m_bands; m_bands = 1; m_prims.push_back(p); drawBand(0); m_bands = bands; m_prims.clear(); }     // alone, from top to bottom
        ++stats.prims; stats.pixels += (uint64_t)(x1 - x0) * (uint64_t)(y1 - y0) / (kind == 3 ? 2u : 1u) + 16u; return;
    }
    if (p.st->zTest && !p.st->zWrite) markPages(m_depthRead, p.st->zPsm, p.st->zBase, p.st->frameWidth, x0, y0, x1, y1);
    for (int i = 0; i < 16; ++i) { m_written[i] |= mine[i]; (own ? m_depthRead : m_read)[i] |= tex[i]; }
    m_ownRead |= own; m_prims.push_back(p); ++stats.prims; const uint64_t area = (uint64_t)(x1 - x0) * (uint64_t)(y1 - y0) / (kind == 3 ? 2u : 1u) + 16u; m_area += area; stats.pixels += area;
    if (m_prims.size() >= 16384u || (m_gpu && m_area > 500000000u)) flush();
}

// Draws everything in the queue and empties it. States and palettes belong to the queue and go with it.
void GsSoft::flush()
{
    if (!m_prims.empty())
    {
        ++stats.flushes;
        if (m_gpu) { m_gpu->draw(m_prims, m_states, m_palettes, m_written, m_ownRead, false); m_ownRead = false; }
        else if (m_n == 1 || m_area < 6000u) for (int i = 0; i < m_bands; ++i) drawBand(i);
        else
        {
            // The bands are waited for, not the helpers: one that wakes too late finds nothing to take and joins in the next time.
            m_left = m_bands; m_next = 0;
            if (m_asleep != 0) { { std::lock_guard<std::mutex> l(m_mutex); } m_go.notify_all(); }
            drawBands();
            for (int i = 0; i < 4000 && m_left != 0; ++i) _mm_pause();        // the others are nearly done: sleeping would cost more
            if (m_left != 0) { std::unique_lock<std::mutex> l(m_mutex); m_waiting = true; m_done.wait(l, [this] { return m_left == 0; }); m_waiting = false; }
        }
    }
    m_prims.clear(); m_states.clear(); m_palettes.clear(); m_state = nullptr; m_dirty = true; m_area = 0; m_clutKey = 0;
    std::fill(m_written.begin(), m_written.end(), 0ull); std::fill(m_read.begin(), m_read.end(), 0ull); m_depthRead.fill(0ull);
}

// A helper thread: looks out for work a short while, then sleeps.
void GsSoft::worker()
{
    const auto work = [this] { return m_quit || m_next < m_bands; };
    for (;;)
    {
        for (int i = 0; i < 2000 && !work(); ++i) _mm_pause();
        if (!work()) { std::unique_lock<std::mutex> l(m_mutex); ++m_asleep; m_go.wait(l, work); --m_asleep; }
        if (m_quit) return;
        drawBands();
    }
}

void GsSoft::drawBands()     // whoever is free takes the next: cores differ in speed
{
    for (int i = m_next; i < m_bands;)
    {
        if (!m_next.compare_exchange_weak(i, i + 1)) continue;
        drawBand(i);
        if (--m_left == 0 && m_waiting) { { std::lock_guard<std::mutex> l(m_mutex); } m_done.notify_one(); }
        i = m_next;
    }
}

// All primitives, but only the lines whose group of eight belongs to this band.
void GsSoft::drawBand(int index)
{
    for (const Prim &p : m_prims)
    {
        if (p.y1 - p.y0 <= 8 * (m_bands - 1))                       // small: does any of its line groups belong to this thread?
        {
            bool any = false; for (int g = p.y0 >> 3; g <= (p.y1 - 1) >> 3 && !any; ++g) any = g % m_bands == index;
            if (!any) continue;
        }
        if (p.kind == 3) drawTriangle(p, index); else if (p.kind == 6) drawSprite(p, index); else drawLine(p, index);
    }
}

void gsSoftSpan8(const GsSoft::State &s, uint32_t *vram, int y, int x0, int x1, double zr, double zx, const float *vr, const float *dv, int rx);   // gs_soft_span8.cpp
static const bool kWide = [] { int r[4]; __cpuid(r, 0); if (r[0] < 7 || std::getenv("PS2X_SOFTSCALAR")) return false; __cpuidex(r, 7, 0); const bool avx2 = r[1] >> 5 & 1; __cpuid(r, 1); return avx2 && (r[2] >> 27 & 1) && (_xgetbv(0) & 6u) == 6u; }();

// Attributes as planes over the window: value at the reference point plus a change per 1/16 pixel.
struct Planes
{
    double z, zx, zy; float v[8], dx[8], dy[8]; int rx, ry;     // r g b a f s/u t/v q
    void row(int y, double &z0, float *v0) const
    { const int h = y * 16 - ry; z0 = z + zy * h; for (int i = 0; i < 8; ++i) v0[i] = v[i] + dy[i] * (float)h; }
};

// One line of a primitive, pixel by pixel, in the order of the chip: depth test, texture, fog, alpha test, test of the target's alpha,
// blending, dither, writing. gs_soft_span8.cpp does the same for eight pixels at once; whoever changes one has to change the other, and
// gs_kernels.hlsl (the third copy, for the card) as well. PS2X_SOFTSCALAR=1 uses this one everywhere, to compare.
template <class I> void GsSoft::span(const State &s, int y, int x0, int x1, const I &it)
{
    double zr; float vr[8]; it.row(y, zr, vr);
    if (s.scanmsk >= 2u && (uint32_t)(y & 1) == (s.scanmsk & 1u)) return;
    if (kWide) { gsSoftSpan8(s, m_vram, y, x0, x1, zr, it.zx, vr, it.dx, it.rx); return; }
    const int fc = sizeClass(s.framePsm), zc = sizeClass(s.zPsm); const bool f24 = s.framePsm == CT24 || s.framePsm == Z24, z24 = s.zPsm == Z24;
    const double zmax = zc ? 65535.0 : z24 ? 16777215.0 : 4294967295.0;
    for (int x = x0; x < x1; ++x)
    {
        const float h = (float)(x * 16 - it.rx);
        uint32_t *z32 = nullptr; uint16_t *z16 = nullptr; uint32_t z = 0u;
        if (s.zTest || s.zWrite)
        {
            double zd = zr + it.zx * (double)(x * 16 - it.rx); zd = zd < 0.0 ? 0.0 : zd > zmax ? zmax : zd; z = (uint32_t)zd;
            uint32_t old;
            if (zc) { z16 = (uint16_t *)m_vram + at16(s.zLut, s.zBase, s.frameWidth, x, y); old = *z16; }
            else { z32 = m_vram + at32(s.zLut, s.zBase, s.frameWidth, x, y); old = z24 ? *z32 & 0xFFFFFFu : *z32; }
            if (s.zTest && (s.zGreaterOnly ? z <= old : z < old)) continue;
        }
        auto channel = [&](int i) { const float c = vr[i] + it.dx[i] * h + 0.01f; return c < 0.0f ? 0 : c > 255.0f ? 255 : (int)c; };
        int r = channel(0), g = channel(1), b = channel(2), a = channel(3);
        if (s.textured)
        {
            const uint32_t t = sample(s, vr[5] + it.dx[5] * h, vr[6] + it.dx[6] * h, vr[7] + it.dx[7] * h);
            const int tr = t & 255, tg = t >> 8 & 255, tb = t >> 16 & 255, tA = t >> 24;
            auto mod = [](int p, int q) { const int m = p * q >> 7; return m > 255 ? 255 : m; }; auto add = [](int p, int q) { const int m = p + q; return m > 255 ? 255 : m; };
            switch (s.tfx)
            {
            case 0: r = mod(tr, r); g = mod(tg, g); b = mod(tb, b); if (s.tcc) a = mod(tA, a); break;
            case 1: r = tr; g = tg; b = tb; if (s.tcc) a = tA; break;
            default: r = add(mod(tr, r), a); g = add(mod(tg, g), a); b = add(mod(tb, b), a); if (s.tcc) a = s.tfx == 2u ? add(tA, a) : tA; break;
            }
        }
        if (s.fog)
        {
            const int f = channel(4), i = 255 - f;
            r = (f * r + i * (int)s.fogR) >> 8; g = (f * g + i * (int)s.fogG) >> 8; b = (f * b + i * (int)s.fogB) >> 8;
        }
        bool writeZ = s.zWrite, writeC = s.colorWrite; uint32_t mask = s.frameMask;
        if (s.alphaTest)
        {
            const uint32_t u = (uint32_t)a; bool ok = false;
            switch (s.atst) { case 0: ok = false; break; case 2: ok = u < s.aref; break; case 3: ok = u <= s.aref; break; case 4: ok = u == s.aref; break;
                              case 5: ok = u >= s.aref; break; case 6: ok = u > s.aref; break; case 7: ok = u != s.aref; break; default: ok = true; }
            if (!ok) switch (s.afail)
            {
            case 0: continue;
            case 1: writeZ = false; break;
            case 2: writeC = false; break;
            default: writeZ = false; if (fc == 0) mask |= 0xFF000000u; break;
            }
        }
        uint32_t *p32 = nullptr; uint16_t *p16 = nullptr; uint32_t dst;
        if (fc) { p16 = (uint16_t *)m_vram + at16(s.frameLut, s.frameBase, s.frameWidth, x, y); dst = from16(*p16); }
        else { p32 = m_vram + at32(s.frameLut, s.frameBase, s.frameWidth, x, y); dst = *p32; }
        if (s.date && (dst >> 31 != 0u) != s.datm) continue;
        if (writeZ) { if (z16) *z16 = (uint16_t)z; else if (z24) *z32 = (*z32 & 0xFF000000u) | z; else *z32 = z; }
        if (!writeC) continue;
        if (s.blend && !(s.pabe && a < 128))
        {
            const int dr = dst & 255, dg = dst >> 8 & 255, db = dst >> 16 & 255, da = f24 ? 128 : (int)(dst >> 24);
            const int k = s.c == 0u ? a : s.c == 1u ? da : (int)s.fix;
            auto mix = [&](int src, int d) { const int A = s.a == 0u ? src : s.a == 1u ? d : 0, B = s.b == 0u ? src : s.b == 1u ? d : 0, D = s.d == 0u ? src : s.d == 1u ? d : 0; return ((A - B) * k >> 7) + D; };
            r = mix(r, dr); g = mix(g, dg); b = mix(b, db);
        }
        if (s.dither) { const int q = s.dimx[y & 3][x & 3]; r += q; g += q; b += q; }
        if (s.colclamp) { r = r < 0 ? 0 : r > 255 ? 255 : r; g = g < 0 ? 0 : g > 255 ? 255 : g; b = b < 0 ? 0 : b > 255 ? 255 : b; }
        else { r &= 255; g &= 255; b &= 255; }
        if (s.fba) a |= 128;
        uint32_t out = (uint32_t)r | (uint32_t)g << 8 | (uint32_t)b << 16 | (uint32_t)a << 24;
        if (p16) { const uint32_t m = to16(mask); *p16 = (uint16_t)((to16(out) & ~m) | (*p16 & m)); }
        else { if (f24) mask |= 0xFF000000u; *p32 = (out & ~mask) | (*p32 & mask); }
    }
}

// One texel of a level. F: storage of the texture (0 = T8, 1 = T4, 2 = 32-bit words, 3 = 16-bit).
template <int F> struct Texels
{
    const GsSoft::State &s; const uint32_t *vram; uint32_t base, bw; int level, mw, mh, lu, hu, lv, hv;
    Texels(const GsSoft::State &st, const uint32_t *m, int l) : s(st), vram(m), base(st.texBase[l]), bw(st.texBw[l]), level(l)
    {
        mw = (s.texW >> l ? s.texW >> l : 1) - 1; mh = (s.texH >> l ? s.texH >> l : 1) - 1;
        lu = s.minu >> l; hu = s.maxu >> l; lv = s.minv >> l; hv = s.maxv >> l;
    }
    static __forceinline uint32_t wrap(uint32_t mode, int c, int m, int lo, int hi)
    {
        switch (mode) { case 0: return (uint32_t)(c & m); case 1: return (uint32_t)(c < 0 ? 0 : c > m ? m : c);
                        case 2: return (uint32_t)(c < lo ? lo : c > hi ? hi : c); default: return (uint32_t)((c & lo) | hi); }
    }
    __forceinline uint32_t wx(int u) const { return wrap(s.wms, u, mw, lu, hu); }
    __forceinline uint32_t wy(int v) const { return wrap(s.wmt, v, mh, lv, hv); }
    __forceinline uint32_t get(uint32_t x, uint32_t y) const
    {
        const uint32_t *l = s.texLut;
        if constexpr (F == 0) return s.palette[((const uint8_t *)vram)[at8(l, base, bw, x, y)]];
        else if constexpr (F == 1) { const uint32_t a = at4(l, base, bw, x, y); return s.palette[((const uint8_t *)vram)[a >> 1] >> ((a & 1u) * 4u) & 15u]; }
        else if constexpr (F == 2)
        {
            const uint32_t c = vram[at32(l, base, bw, x, y)];
            switch (s.texPsm)
            {
            case T8H: return s.palette[c >> 24]; case T4HL: return s.palette[c >> 24 & 15u]; case T4HH: return s.palette[c >> 28];
            case CT24: case Z24: { const uint32_t v = c & 0xFFFFFFu; return v | (s.aem && !v ? 0u : s.ta0) << 24; }
            default: return c;
            }
        }
        else { const uint32_t c = ((const uint16_t *)vram)[at16(l, base, bw, x, y)]; return (from16(c) & 0xFFFFFFu) | (c & 0x8000u ? s.ta1 : s.aem && !c ? 0u : s.ta0) << 24; }
    }
};

template <int F> static uint32_t fetchTexel(const GsSoft::State &s, const uint32_t *vram, int level, bool linear, float u, float v)
{
    const Texels<F> t(s, vram, level);
    const float k = 1.0f / (float)(1 << level), fu = u * k + 0.01f, fv = v * k + 0.01f;
    const int iu = ifloor(std::max(-1e8f, std::min(1e8f, fu))), iv = ifloor(std::max(-1e8f, std::min(1e8f, fv)));
    if (!linear) return t.get(t.wx(iu >> 4), t.wy(iv >> 4));
    const int a = iu - 8, b = iv - 8, x = a & 15, y = b & 15; const uint32_t x0 = t.wx(a >> 4), x1 = t.wx((a >> 4) + 1), y0 = t.wy(b >> 4), y1 = t.wy((b >> 4) + 1);
    const uint32_t t00 = t.get(x0, y0), t10 = t.get(x1, y0), t01 = t.get(x0, y1), t11 = t.get(x1, y1);
    const uint32_t w00 = (16 - x) * (16 - y), w10 = x * (16 - y), w01 = (16 - x) * y, w11 = x * y, m = 0x00FF00FFu;   // two channels at a time, weights add up to 256
    const uint32_t lo = (t00 & m) * w00 + (t10 & m) * w10 + (t01 & m) * w01 + (t11 & m) * w11;
    const uint32_t hi = (t00 >> 8 & m) * w00 + (t10 >> 8 & m) * w10 + (t01 >> 8 & m) * w01 + (t11 >> 8 & m) * w11;
    return (lo >> 8 & m) | (hi & ~m);
}

// The colour of a texture at a place: which size of it, filtered or not, and the mixture of two sizes. u and v count in 1/16 texel;
// the small amount added in fetchTexel makes up for the last bits lost by the division.
uint32_t GsSoft::sample(const State &s, float u, float v, float q) const
{
    if (!s.fst) { const float i = 1.0f / q; u = u * i * (float)(s.texW * 16); v = v * i * (float)(s.texH * 16); }
    bool linear = s.magLinear; int level = 0; float blend = 0.0f; bool two = false;
    if (s.minFilter != (s.magLinear ? 1u : 0u) || s.maxLevel)
    {
        float lod = s.lodK; if (!s.lodFixed && !s.fst) lod -= std::log2(std::fabs(q)) * (float)(1 << s.lodL);
        if (lod > 0.0f)
        {
            linear = s.minFilter == 1u || s.minFilter >= 4u;
            if (s.minFilter >= 2u)
            {
                lod = std::min(lod, (float)s.maxLevel);
                if (s.minFilter & 1u) { level = (int)lod; blend = lod - (float)level; two = level < s.maxLevel && blend > 0.0f; } else level = (int)(lod + 0.5f);
            }
        }
    }
    const auto fetch = [&](int l) {
        switch (sizeClass(s.texPsm)) { case 2: return fetchTexel<0>(s, m_vram, l, linear, u, v); case 3: return fetchTexel<1>(s, m_vram, l, linear, u, v);
                                       case 0: return fetchTexel<2>(s, m_vram, l, linear, u, v); default: return fetchTexel<3>(s, m_vram, l, linear, u, v); } };
    const uint32_t c0 = fetch(level); if (!two) return c0;
    const uint32_t c1 = fetch(level + 1); const int f = (int)(blend * 16.0f); uint32_t o = 0u;
    for (int sh = 0; sh < 32; sh += 8) o |= (((c0 >> sh & 255u) * (16 - f) + (c1 >> sh & 255u) * f) >> 4) << sh;
    return o;
}

// Edges in whole numbers of 1/16 pixel, so neighbouring triangles share no pixel and leave none out. Values are planes over the window.
void GsSoft::drawTriangle(const Prim &p, int index)
{
    const State &s = *p.st; const Vertex *a = &p.v[0], *b = &p.v[1], *c = &p.v[2];
    int64_t det = (int64_t)(b->x - a->x) * (c->y - a->y) - (int64_t)(c->x - a->x) * (b->y - a->y);
    if (det == 0) return;
    if (det < 0) { std::swap(b, c); det = -det; }
    Planes pl; pl.rx = a->x; pl.ry = a->y; const double inv = 1.0 / (double)det;
    const double bx = b->x - a->x, by = b->y - a->y, cx = c->x - a->x, cy = c->y - a->y;
    auto plane = [&](double f0, double f1, double f2, double &gx, double &gy) { const double d1 = f1 - f0, d2 = f2 - f0; gx = (d1 * cy - d2 * by) * inv; gy = (d2 * bx - d1 * cx) * inv; };
    pl.z = a->z; plane(a->z, b->z, c->z, pl.zx, pl.zy);
    const float va[8] = {(float)a->r, (float)a->g, (float)a->b, (float)a->a, (float)a->f, s.fst ? (float)a->u : a->s, s.fst ? (float)a->v : a->t, a->q};
    const float vb[8] = {(float)b->r, (float)b->g, (float)b->b, (float)b->a, (float)b->f, s.fst ? (float)b->u : b->s, s.fst ? (float)b->v : b->t, b->q};
    const float vc[8] = {(float)c->r, (float)c->g, (float)c->b, (float)c->a, (float)c->f, s.fst ? (float)c->u : c->s, s.fst ? (float)c->v : c->t, c->q};
    for (int i = 0; i < 8; ++i) { double gx, gy; plane(va[i], vb[i], vc[i], gx, gy); pl.v[i] = va[i]; pl.dx[i] = (float)gx; pl.dy[i] = (float)gy; }
    if (p.shifted == 2u) for (int i = 5; i < 8; ++i) pl.v[i] -= pl.dx[i] * (float)m_shiftX + pl.dy[i] * (float)m_shiftY;
    const Vertex *e[4] = {a, b, c, a};
    for (int y = p.y0; y < p.y1; ++y)
    {
        if ((y >> 3) % m_bands != index) { y |= 7; continue; }
        int64_t l = s.scx0, r = (int64_t)s.scx1 - 1; const int64_t Y = (int64_t)y * 16;
        for (int i = 0; i < 3; ++i)
        {
            const int64_t dx = e[i + 1]->x - e[i]->x, dy = e[i + 1]->y - e[i]->y, C = dx * (Y - e[i]->y) + dy * e[i]->x - (dy < 0 || (dy == 0 && dx > 0) ? 0 : 1), A = -dy * 16;
            if (A > 0) l = std::max(l, -floordiv(C, A)); else if (A < 0) r = std::min(r, floordiv(C, -A)); else if (C < 0) { r = l - 1; break; }
        }
        if (l <= r) span(s, y, (int)l, (int)r + 1, pl);
    }
}

// A rectangle: texture coordinates run along the sides, colour, depth and Q come from the second corner.
void GsSoft::drawSprite(const Prim &p, int index)
{
    const State &s = *p.st; Vertex a = p.v[0]; const Vertex &b = p.v[1]; const int w = b.x - a.x, h = b.y - a.y; if (!w || !h) return;
    Planes pl; pl.rx = a.x; pl.ry = a.y; pl.z = b.z; pl.zx = pl.zy = 0.0;
    const float c[8] = {(float)b.r, (float)b.g, (float)b.b, (float)b.a, (float)b.f, s.fst ? (float)a.u : a.s, s.fst ? (float)a.v : a.t, b.q};
    for (int i = 0; i < 8; ++i) { pl.v[i] = c[i]; pl.dx[i] = pl.dy[i] = 0.0f; }
    pl.dx[5] = ((s.fst ? (float)b.u : b.s) - c[5]) / (float)w; pl.dy[6] = ((s.fst ? (float)b.v : b.t) - c[6]) / (float)h;
    const int x0 = std::max(s.scx0, ceil16(std::min(a.x, b.x))), x1 = std::min(s.scx1, ceil16(std::max(a.x, b.x)));
    if (!p.shifted || !s.textured) { for (int y = p.y0; y < p.y1; ++y) { if ((y >> 3) % m_bands != index) { y |= 7; continue; } if (x0 < x1) span(s, y, x0, x1, pl); } return; }
    // Further right than the console looks lies the neighbour of this picture in the texture: the last column and the last line stay where they are.
    const int ex = ceil16(std::max(a.x, b.x) + m_shiftX) - 1, ey = ceil16(std::max(a.y, b.y) + m_shiftY) - 1; Planes last = pl; last.v[5] -= pl.dx[5] * (float)m_shiftX;
    for (int y = p.y0; y < p.y1; ++y)
    {
        if ((y >> 3) % m_bands != index) { y |= 7; continue; }
        const float dy = y >= ey ? pl.dy[6] * (float)m_shiftY : 0.0f; Planes q = pl, e = last; q.v[6] -= dy; e.v[6] -= dy; const int m = std::clamp(ex, x0, x1);
        if (x0 < m) span(s, y, x0, m, q); if (m < x1) span(s, y, m, x1, e);
    }
}

// Lines and points, one pixel after the other.
void GsSoft::drawLine(const Prim &p, int index)
{
    const State &s = *p.st; const Vertex &a = p.v[0], &b = p.v[1]; const int w = b.x - a.x, h = b.y - a.y, n = std::max(1, (std::max(std::abs(w), std::abs(h)) + 15) >> 4);
    for (int i = 0; i < (p.kind == 1 ? 1 : n); ++i)
    {
        const float t = p.kind == 1 ? 0.0f : (float)i / (float)n; const int x = (int)std::floor((a.x + w * t) / 16.0f + 0.5f), y = (int)std::floor((a.y + h * t) / 16.0f + 0.5f);
        if (x < s.scx0 || x >= s.scx1 || y < s.scy0 || y >= s.scy1 || (y >> 3) % m_bands != index) continue;
        Planes pl; pl.rx = x * 16; pl.ry = y * 16; pl.z = a.z + ((double)b.z - a.z) * t; pl.zx = pl.zy = 0.0;
        const float va[8] = {(float)a.r, (float)a.g, (float)a.b, (float)a.a, (float)a.f, s.fst ? (float)a.u : a.s, s.fst ? (float)a.v : a.t, a.q};
        const float vb[8] = {(float)b.r, (float)b.g, (float)b.b, (float)b.a, (float)b.f, s.fst ? (float)b.u : b.s, s.fst ? (float)b.v : b.t, b.q};
        for (int k = 0; k < 8; ++k) { pl.v[k] = va[k] + (vb[k] - va[k]) * t; pl.dx[k] = pl.dy[k] = 0.0f; }
        span(s, y, x, x + 1, pl);
    }
}

void GsSoft::clear(int x, uint32_t rgba)
{
    flush(); if (m_gpu) { fetchAll(); sendAll(); }
    const uint64_t f = m_reg[0x4C + x], sc = m_reg[0x40 + x]; const uint32_t psm = bits(f, 24, 6), v = sizeClass(psm) == 1 ? to16(rgba) : rgba;
    for (uint32_t j = bits(sc, 32, 11); j <= bits(sc, 48, 11); ++j) for (uint32_t i = bits(sc, 0, 11); i <= bits(sc, 16, 11); ++i) writePixel(psm, bits(f, 0, 9) * 32u, bits(f, 16, 6), i, j, v);
}

// ---- display --------------------------------------------------------------------------------------
// The picture kept by copyToDisplay is out of date: something else was drawn there.
void GsSoft::spoilDisplay(uint32_t base) { for (Full &f : m_full) if (f.base == base) f.good = false; }

// The copy into the buffer on display comes in strips of 32 columns. It is made here with all the pixels of a higher resolution, which the console's buffer has no room for.
bool GsSoft::copyToDisplay(const State &s, const Vertex *v, const Pages &tex)
{
    Full *f = nullptr; for (Full &k : m_full) if (k.base == s.frameBase) f = &k; if (!f) return false;
    const int h = (v[1].y - v[0].y + 8) >> 4, u0 = v[0].u >> 4, u1 = v[1].u >> 4, lines = (v[1].v - v[0].v) >> 4;
    // The game's progressive mode, always on (player_progressive.cpp): 416 lines go once into 448. The console's usual mode, twice into 224, is only shown as it is.
    const bool whole = h >= 400 && h <= 512 && s.scy1 - s.scy0 >= 400 && lines >= h * 3 / 4;
    if (!s.fst || v[0].y != 0 || !whole || lines > 512 || u1 <= u0 || u1 > 1024 || (v[0].v >> 4) != 0 || sizeClass(s.framePsm) != 0) return false;
    if ((s.texPsm != CT32 && s.texPsm != CT24) || s.alphaTest || s.date || s.fog || s.tfx > 1u) return false;      // the depth test is on, but lets everything through
    if (!m_prims.empty() && overlap(tex, m_written)) { ++stats.why[3]; const uint64_t target = m_target; flush(); m_target = target; }
    if (u0 == 0) { if (f->h != lines || f->w < u1) { f->w = u1; f->h = lines; if (m_gpu) m_gpu->clearKept((int)(f - m_full)); else f->px.assign((size_t)f->w * lines, 0xFF000000u); } f->good = true; }
    if (!f->good || f->h != lines) return false;
    if (m_gpu) f->w = std::max(f->w, u1);
    if (u1 > f->w)                                              // the first picture: wider with every strip
    {
        std::vector<uint32_t> n((size_t)u1 * lines, 0xFF000000u); for (int y = 0; y < lines; ++y) std::memcpy(&n[(size_t)y * u1], &f->px[(size_t)y * f->w], (size_t)f->w * 4u); f->px = std::move(n); f->w = u1;
    }
    const uint32_t *l = luts().of(s.texPsm); const Vertex &k = v[1]; const bool full = s.tfx == 1u || (k.r == 128 && k.g == 128 && k.b == 128), solid = !s.blend || (s.a == 0u && s.b == 1u && s.c == 0u && s.d == 1u && !s.tcc && k.a == 128);
    if (m_gpu)
    {
        m_gpu->keep((int)(f - m_full), s.texBase[0], s.texBw[0], s.texPsm, u0, u1, lines, (full && solid ? 1u : 0u) | (s.blend ? 2u : 0u) | (s.tcc ? 4u : 0u) | (s.tfx == 1u ? 8u : 0u) | (s.texPsm == CT24 ? 16u : 0u),
                    k.r | (uint32_t)k.g << 8 | (uint32_t)k.b << 16 | (uint32_t)k.a << 24, s.ta0, s.a | s.b << 2 | s.c << 4 | s.d << 6 | s.fix << 8);
        return true;
    }
    for (int y = 0; y < lines; ++y)
    {
        uint32_t *to = &f->px[(size_t)y * f->w];
        for (int x = u0; x < u1; ++x)
        {
            uint32_t t = m_vram[at32(l, s.texBase[0], s.texBw[0], (uint32_t)x, (uint32_t)y)];
            if (full && solid) { to[x] = t | 0xFF000000u; continue; }
            const uint32_t d = to[x]; const int tA = (int)(s.texPsm == CT24 ? s.ta0 : t >> 24), a = !s.tcc ? k.a : s.tfx == 1u ? tA : std::min(255, tA * k.a >> 7), m[3] = {k.r, k.g, k.b}; uint32_t o = 0xFF000000u;
            for (int i = 0; i < 3; ++i)
            {
                int q = (int)(t >> i * 8 & 255u); if (s.tfx == 0u) q = std::min(255, q * m[i] >> 7); const int e = (int)(d >> i * 8 & 255u);
                if (s.blend) { const auto pick = [&](uint32_t w) { return w == 0u ? q : w == 1u ? e : 0; }; q = ((pick(s.a) - pick(s.b)) * (s.c == 0u ? a : s.c == 1u ? 128 : (int)s.fix) >> 7) + pick(s.d); }
                o |= (uint32_t)std::clamp(q, 0, 255) << i * 8;
            }
            to[x] = o;
        }
    }
    return true;
}

const std::vector<uint32_t> *GsSoft::full(const GsSoftDisplay &d, int &w, int &h)
{
    if (!progressive || (d.pmode & 3u) != 2u) return nullptr;   // the game shows its picture through the second circuit alone
    const uint32_t base = bits(d.dispfb2, 0, 9) * 32u; Full *f = nullptr, *oldest = &m_full[0]; ++m_shows;
    for (Full &k : m_full) { if (k.base == base) f = &k; if (k.shown < oldest->shown) oldest = &k; }
    if (!f) { f = oldest; f->base = base; f->good = false; }    // copies into it are watched from now on
    f->shown = m_shows; if (!f->good || (!m_gpu && f->px.empty())) return nullptr;
    if (m_gpu) { m_gpu->show((int)(f - m_full), f->w, f->h, m_picture); if (m_gpu->lost()) return nullptr; w = f->w * m_gpu->scale(); h = f->h * m_gpu->scale(); return &m_picture; }
    w = f->w; h = f->h; return &f->px;
}

void GsSoft::present(const GsSoftDisplay &d, std::vector<uint32_t> &out, int &w, int &h)
{
    flush();
    struct Circuit { bool on; uint32_t base, bw, psm; int dbx, dby, x, y, w, h, mx, my; } c[2];
    const uint64_t fb[2] = {d.dispfb1, d.dispfb2}, di[2] = {d.display1, d.display2};
    const bool interlaced = d.smode2 & 1u, frame = interlaced && (d.smode2 & 2u);
    int left = 1 << 20, top = 1 << 20, right = 0, bottom = 0;
    for (int i = 0; i < 2; ++i)
    {
        Circuit &k = c[i]; k.on = d.pmode >> i & 1u; k.base = bits(fb[i], 0, 9) * 32u; k.bw = bits(fb[i], 9, 6); k.psm = bits(fb[i], 15, 5); k.dbx = (int)bits(fb[i], 32, 11); k.dby = (int)bits(fb[i], 43, 11);
        k.mx = (int)bits(di[i], 23, 4) + 1; k.my = (int)bits(di[i], 27, 2) + 1; k.x = (int)bits(di[i], 0, 12) / k.mx; k.y = (int)bits(di[i], 12, 11); k.w = ((int)bits(di[i], 32, 12) + 1) / k.mx; k.h = ((int)bits(di[i], 44, 11) + 1) / k.my;
        if (!k.on) continue;
        left = std::min(left, k.x); top = std::min(top, k.y); right = std::max(right, k.x + k.w); bottom = std::max(bottom, k.y + k.h);
    }
    w = std::min(1024, std::max(0, right - left)); h = std::min(1024, std::max(0, bottom - top)); out.assign((size_t)w * h, 0xFF000000u);
    auto pixel = [&](const Circuit &k, int x, int y, uint32_t &v) {
        x += left - k.x; y += top - k.y; if (!k.on || x < 0 || y < 0 || x >= k.w || y >= k.h) return false;
        if (frame) y >>= 1;                                     // both fields show the same lines
        v = readPixel(k.psm, k.base, k.bw, (uint32_t)(x + k.dbx) & 2047u, (uint32_t)(y + k.dby) & 2047u);
        if (sizeClass(k.psm) == 1) v = from16(v); else if (k.psm == CT24) v |= 0x80000000u; return true; };
    if (m_gpu) { Pages p{}; for (const Circuit &k : c) if (k.on) markPages(p, k.psm, k.base, k.bw, k.dbx, k.dby, k.dbx + k.w, k.dby + k.h, 3); fetchPages(p); }
    const uint32_t alp = bits(d.pmode, 8, 8); const bool fixedAlpha = d.pmode >> 5 & 1u, toBackground = d.pmode >> 7 & 1u;
    for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x)
    {
        uint32_t v1 = 0u, v2 = 0u; const bool h1 = pixel(c[0], x, y, v1), h2 = pixel(c[1], x, y, v2); if (toBackground || !h2) v2 = (uint32_t)d.bgcolor & 0xFFFFFFu;
        if (h1) { const uint32_t a = fixedAlpha ? alp : std::min(255u, (v1 >> 24) * 2u); uint32_t o = 0u; for (int s = 0; s < 24; s += 8) o |= (((v1 >> s & 255u) * a + (v2 >> s & 255u) * (255u - a)) / 255u) << s; v2 = o; }
        out[(size_t)y * w + x] = (v2 & 0xFFFFFFu) | 0xFF000000u;
    }
}
