// The pixel loop of gs_soft.cpp, eight pixels at a time (AVX2). Same steps, same rounding: the pictures have to be identical.
// This file alone is compiled with /arch:AVX2 /fp:precise; gs_soft.cpp asks the processor before it calls in here.
#include "gs_soft.h"
#include <cmath>
#include <immintrin.h>

namespace
{
using V = __m256i; using F = __m256;
inline V set(int v) { return _mm256_set1_epi32(v); }
inline F setf(float v) { return _mm256_set1_ps(v); }
inline V mul(V a, V b) { return _mm256_madd_epi16(a, b); }          // factors that fit 16 bits, the second one not negative
inline V top(V a) { return _mm256_min_epi32(a, set(255)); }
inline V gather(const uint32_t *p, V i) { return _mm256_i32gather_epi32((const int *)p, i, 4); }
inline V pick(V a, V b, V m) { return _mm256_blendv_epi8(a, b, m); } // b where m
inline int size(uint32_t psm) { switch (psm) { case 0x02: case 0x0A: case 0x32: case 0x3A: return 1; case 0x13: return 2; case 0x14: return 3; default: return 0; } }
inline V from16(V c)
{
    return _mm256_or_si256(_mm256_or_si256(_mm256_slli_epi32(_mm256_and_si256(c, set(0x1F)), 3), _mm256_slli_epi32(_mm256_and_si256(c, set(0x3E0)), 6)),
                           _mm256_or_si256(_mm256_slli_epi32(_mm256_and_si256(c, set(0x7C00)), 9), _mm256_slli_epi32(_mm256_and_si256(c, set(0x8000)), 16)));
}
inline uint32_t to16(uint32_t c) { return (c >> 3 & 0x1Fu) | (c >> 6 & 0x3E0u) | (c >> 9 & 0x7C00u) | (c >> 16 & 0x8000u); }

// addresses of eight neighbours in a frame or depth buffer; x is a multiple of 8
// Eight neighbours of a 32-bit buffer are every other pair of words in one 64-byte column: two loads instead of eight.
// The words between them are the line above or below, which belongs to the same thread, so they may be written back unchanged.
struct Column
{
    V *p; bool odd; V a, b;
    Column() = default;
    Column(uint32_t *vram, const uint32_t *l, uint32_t base, uint32_t bw, int x, int y)
        : p((V *)(vram + ((base * 64u + ((y >> 5) * bw + (x >> 6)) * 2048u + (l[(y & 31) << 7 | (x & 63)] & ~15u)) & 0xFFFFFu))), odd(y & 1), a(_mm256_loadu_si256(p)), b(_mm256_loadu_si256(p + 1)) {}
    V get() const { return _mm256_permute4x64_epi64(odd ? _mm256_unpackhi_epi64(a, b) : _mm256_unpacklo_epi64(a, b), 0xD8); }
    void put(V v, V where)                                           // where: all ones in the lanes to write
    {
        v = _mm256_permute4x64_epi64(v, 0xD8); where = _mm256_permute4x64_epi64(where, 0xD8); const V none = _mm256_setzero_si256();
        const V ma = odd ? _mm256_unpacklo_epi64(none, where) : _mm256_unpacklo_epi64(where, none), mb = odd ? _mm256_unpackhi_epi64(none, where) : _mm256_unpackhi_epi64(where, none);
        _mm256_storeu_si256(p, pick(a, _mm256_unpacklo_epi64(v, v), ma)); _mm256_storeu_si256(p + 1, pick(b, _mm256_unpackhi_epi64(v, v), mb));
    }
};
inline V row16(const uint32_t *l, uint32_t base, uint32_t bw, int x, int y)
{ return _mm256_and_si256(_mm256_add_epi32(set((int)(base * 128u + ((y >> 6) * bw + (x >> 6)) * 4096u)), _mm256_loadu_si256((const V *)(l + ((y & 63) << 7 | (x & 63))))), set(0x1FFFFF)); }
inline V load16(const uint32_t *m, V a)
{ return _mm256_and_si256(_mm256_srlv_epi32(gather(m, _mm256_srli_epi32(a, 1)), _mm256_slli_epi32(_mm256_and_si256(a, set(1)), 4)), set(0xFFFF)); }

// How a texture goes on beyond its edge: 0 again, 1 last texel, 2 last texel of a region, 3 a region again.
inline V wrap(uint32_t mode, V c, int m, int lo, int hi)
{
    switch (mode)
    {
    case 0: return _mm256_and_si256(c, set(m)); case 1: return _mm256_min_epi32(_mm256_max_epi32(c, _mm256_setzero_si256()), set(m));
    case 2: return _mm256_blendv_epi8(_mm256_min_epi32(c, set(hi)), set(lo), _mm256_cmpgt_epi32(set(lo), c));
    default: return _mm256_or_si256(_mm256_and_si256(c, set(lo)), set(hi));
    }
}

// Eight texels at a time out of a texture of storage kind K. mw, mh: size - 1 of this level; lu .. hv: the region.
template <int K> struct Texels                                       // K: storage, 0 = T8, 1 = T4, 2 = 32-bit words, 3 = 16-bit
{
    const GsSoft::State &s; const uint32_t *vram; uint32_t base, bw; int mw, mh, lu, hu, lv, hv;
    Texels(const GsSoft::State &st, const uint32_t *m, int l) : s(st), vram(m), base(st.texBase[l]), bw(st.texBw[l])
    { mw = (s.texW >> l ? s.texW >> l : 1) - 1; mh = (s.texH >> l ? s.texH >> l : 1) - 1; lu = s.minu >> l; hu = s.maxu >> l; lv = s.minv >> l; hv = s.maxv >> l; }
    V wx(V u) const { return wrap(s.wms, u, mw, lu, hu); }
    V wy(V v) const { return wrap(s.wmt, v, mh, lv, hv); }
    struct Part { V page, in; };                                     // what one coordinate adds: whole pages, and its bits inside the page
    static V step(const uint32_t *t, V i) { return _mm256_permutevar8x32_epi32(_mm256_loadu_si256((const V *)t), i); }   // the low three bits count
    V inside(const uint32_t *t, V c) const { return _mm256_xor_si256(_mm256_xor_si256(step(t, c), step(t + 8, _mm256_srli_epi32(c, 3))), step(t + 16, _mm256_srli_epi32(c, 6))); }
    static constexpr int kXs = K < 2 ? 7 : 6, kYs = K == 1 ? 7 : K == 2 ? 5 : 6, kPage = K == 0 ? 13 : K == 1 ? 14 : K == 2 ? 11 : 12;
    static constexpr int kUnit = K == 0 ? 256 : K == 1 ? 512 : K == 2 ? 64 : 128, kMask = K == 0 ? 0x3FFFFF : K == 1 ? 0x7FFFFF : K == 2 ? 0xFFFFF : 0x1FFFFF;
    Part px(V x) const { return {_mm256_slli_epi32(_mm256_srli_epi32(x, kXs), kPage), inside(s.texSteps, x)}; }
    Part py(V y) const
    { return {_mm256_add_epi32(set((int)(base * (uint32_t)kUnit)), _mm256_slli_epi32(mul(_mm256_srli_epi32(y, kYs), set((int)(K < 2 ? bw >> 1 : bw))), kPage)), inside(s.texSteps + 24, y)}; }
    static V address(const Part &x, const Part &y) { return _mm256_and_si256(_mm256_add_epi32(_mm256_add_epi32(x.page, y.page), _mm256_xor_si256(x.in, y.in)), set(kMask)); }
    V colour16(V i) const                                            // one of 16 colours; bits above the fourth do not count
    {
        const __m256 low = _mm256_castsi256_ps(step(s.palette, i)), high = _mm256_castsi256_ps(step(s.palette + 8, i));
        return _mm256_castps_si256(_mm256_blendv_ps(low, high, _mm256_castsi256_ps(_mm256_slli_epi32(i, 28))));
    }
    V alpha(V c, V none, V a) const { return _mm256_or_si256(c, _mm256_slli_epi32(s.aem ? _mm256_andnot_si256(none, a) : a, 24)); }
    V get(const Part &x, const Part &y) const
    {
        if constexpr (K == 0)
        {
            const V a = address(x, y);
            return gather(s.palette, _mm256_and_si256(_mm256_srlv_epi32(gather(vram, _mm256_srli_epi32(a, 2)), _mm256_slli_epi32(_mm256_and_si256(a, set(3)), 3)), set(255)));
        }
        else if constexpr (K == 1)
        {
            const V a = address(x, y);
            return colour16(_mm256_srlv_epi32(gather(vram, _mm256_srli_epi32(a, 3)), _mm256_slli_epi32(_mm256_and_si256(a, set(7)), 2)));
        }
        else if constexpr (K == 2)
        {
            const V c = gather(vram, address(x, y));
            switch (s.texPsm)
            {
            case 0x1B: return gather(s.palette, _mm256_srli_epi32(c, 24)); case 0x24: return colour16(_mm256_srli_epi32(c, 24));
            case 0x2C: return colour16(_mm256_srli_epi32(c, 28));
            case 0x01: case 0x31: { const V v = _mm256_and_si256(c, set(0xFFFFFF)); return alpha(v, _mm256_cmpeq_epi32(v, _mm256_setzero_si256()), set((int)s.ta0)); }
            default: return c;
            }
        }
        else
        {
            const V c = load16(vram, address(x, y)), high = _mm256_cmpgt_epi32(_mm256_and_si256(c, set(0x8000)), _mm256_setzero_si256());
            return alpha(_mm256_and_si256(from16(c), set(0xFFFFFF)), _mm256_cmpeq_epi32(c, _mm256_setzero_si256()), pick(set((int)s.ta0), set((int)s.ta1), high));
        }
    }
    V fetch(int level, V linear, int mixed, F u, F v) const          // mixed: 0 = no pixel is filtered, 1 = all are, 2 = some
    {
        const F k = setf(1.0f / (float)(1 << level)), o = setf(0.01f), big = setf(1e8f), low = setf(-1e8f);
        const V iu = _mm256_cvttps_epi32(_mm256_floor_ps(_mm256_max_ps(low, _mm256_min_ps(big, _mm256_add_ps(_mm256_mul_ps(u, k), o)))));
        const V iv = _mm256_cvttps_epi32(_mm256_floor_ps(_mm256_max_ps(low, _mm256_min_ps(big, _mm256_add_ps(_mm256_mul_ps(v, k), o)))));
        V plain{}; if (mixed != 1) { plain = get(px(wx(_mm256_srai_epi32(iu, 4))), py(wy(_mm256_srai_epi32(iv, 4)))); if (!mixed) return plain; }
        const V a = _mm256_sub_epi32(iu, set(8)), b = _mm256_sub_epi32(iv, set(8)), x = _mm256_and_si256(a, set(15)), y = _mm256_and_si256(b, set(15)), one = set(1), n = set(16);
        const V a4 = _mm256_srai_epi32(a, 4), b4 = _mm256_srai_epi32(b, 4); const Part x0 = px(wx(a4)), y0 = py(wy(b4));
        const bool onX = _mm256_testz_si256(x, x), onY = _mm256_testz_si256(y, y);     // exactly on a texel: the neighbour would count zero times
        if (onX && onY) { const V f = get(x0, y0); return mixed == 1 ? f : pick(plain, f, linear); }
        const V X = _mm256_sub_epi32(n, x), Y = _mm256_sub_epi32(n, y), m = set(0x00FF00FF); V lo = _mm256_setzero_si256(), hi = lo;
        const auto add = [&](V t, V w) { w = _mm256_or_si256(w, _mm256_slli_epi32(w, 16)); lo = _mm256_add_epi16(lo, _mm256_mullo_epi16(_mm256_and_si256(t, m), w)); hi = _mm256_add_epi16(hi, _mm256_mullo_epi16(_mm256_and_si256(_mm256_srli_epi32(t, 8), m), w)); };
        add(get(x0, y0), mul(X, Y));
        if (onY) add(get(px(wx(_mm256_add_epi32(a4, one))), y0), mul(x, Y));
        else if (onX) add(get(x0, py(wy(_mm256_add_epi32(b4, one)))), mul(X, y));
        else
        {
            const Part x1 = px(wx(_mm256_add_epi32(a4, one))), y1 = py(wy(_mm256_add_epi32(b4, one)));
            add(get(x1, y0), mul(x, Y)); add(get(x0, y1), mul(X, y)); add(get(x1, y1), mul(x, y));
        }
        const V f = _mm256_or_si256(_mm256_and_si256(_mm256_srli_epi32(lo, 8), m), _mm256_andnot_si256(m, hi));
        return mixed == 1 ? f : pick(plain, f, linear);
    }
};
// From the format, known only while running, to the version made for it.
inline V fetch(const GsSoft::State &s, const uint32_t *m, int level, V linear, int mixed, F u, F v)
{
    switch (size(s.texPsm)) { case 2: return Texels<0>(s, m, level).fetch(level, linear, mixed, u, v); case 3: return Texels<1>(s, m, level).fetch(level, linear, mixed, u, v);
                              case 0: return Texels<2>(s, m, level).fetch(level, linear, mixed, u, v); default: return Texels<3>(s, m, level).fetch(level, linear, mixed, u, v); }
}

// GsSoft::sample for eight pixels. live: those that are still in the race; what the others get doesn't matter, but they must not decide
// which size of the texture is read.
V sample(const GsSoft::State &s, const uint32_t *m, V live, F u, F v, F q)
{
    if (!s.fst) { const F i = _mm256_div_ps(setf(1.0f), q); u = _mm256_mul_ps(_mm256_mul_ps(u, i), setf((float)(s.texW * 16))); v = _mm256_mul_ps(_mm256_mul_ps(v, i), setf((float)(s.texH * 16))); }
    const V all = set(-1), none = _mm256_setzero_si256(); const bool minLinear = s.minFilter == 1u || s.minFilter >= 4u;
    if (!(s.minFilter != (s.magLinear ? 1u : 0u) || s.maxLevel)) return fetch(s, m, 0, all, s.magLinear, u, v);
    alignas(32) float qs[8]; alignas(32) int on[8]; _mm256_store_ps(qs, q); _mm256_store_si256((V *)on, live);
    const bool fixed = s.lodFixed || s.fst;
    if (s.minFilter < 2u)                                             // only filtered or not depends on the distance
    {
        if (minLinear == s.magLinear) return fetch(s, m, 0, all, s.magLinear, u, v);
        V smaller;
        if (fixed) smaller = s.lodK > 0.0f ? all : none;
        else smaller = _mm256_castps_si256(_mm256_cmp_ps(_mm256_andnot_ps(setf(-0.0f), q), setf(std::exp2(s.lodK / (float)(1 << s.lodL))), _CMP_LT_OQ));
        const V linear = minLinear ? smaller : _mm256_xor_si256(smaller, all); const int bits = _mm256_movemask_ps(_mm256_castsi256_ps(linear)), want = _mm256_movemask_ps(_mm256_castsi256_ps(live));
        return fetch(s, m, 0, linear, (bits & want) == want ? 1 : (bits & want) == 0 ? 0 : 2, u, v);
    }
    alignas(32) int level[8], part[8], lin[8]; uint32_t levels = 0u, second = 0u;
    for (int i = 0; i < 8; ++i)
    {
        level[i] = -1; part[i] = 0; lin[i] = 0; if (!on[i]) continue;
        float l = s.lodK; if (!fixed) l -= std::log2(std::fabs(qs[i])) * (float)(1 << s.lodL);
        lin[i] = s.magLinear ? -1 : 0; level[i] = 0;
        if (l > 0.0f)
        {
            lin[i] = minLinear ? -1 : 0; l = l < (float)s.maxLevel ? l : (float)s.maxLevel;
            if (s.minFilter & 1u) { level[i] = (int)l; const float f = l - (float)level[i]; if (level[i] < s.maxLevel && f > 0.0f) { part[i] = (int)(f * 16.0f); second |= 1u << (level[i] + 1); } } else level[i] = (int)(l + 0.5f);
        }
        levels |= 1u << level[i];
    }
    const V L = _mm256_load_si256((const V *)level), P = _mm256_load_si256((const V *)part), N = _mm256_load_si256((const V *)lin); V c0 = none, c1 = none;
    for (int l = 0; l <= 7; ++l)
    {
        if (!((levels | second) >> l & 1u)) continue;
        const V c = fetch(s, m, l, N, 2, u, v); c0 = pick(c0, c, _mm256_cmpeq_epi32(L, set(l))); c1 = pick(c1, c, _mm256_cmpeq_epi32(L, set(l - 1)));
    }
    if (!second) return c0;
    const V mask = set(0x00FF00FF), w1 = _mm256_or_si256(P, _mm256_slli_epi32(P, 16)), w0 = _mm256_sub_epi16(_mm256_set1_epi16(16), w1);
    const auto mix = [&](V a, V b) { return _mm256_and_si256(_mm256_srli_epi16(_mm256_add_epi16(_mm256_mullo_epi16(_mm256_and_si256(a, mask), w0), _mm256_mullo_epi16(_mm256_and_si256(b, mask), w1)), 4), mask); };
    return _mm256_or_si256(mix(c0, c1), _mm256_slli_epi32(mix(_mm256_srli_epi32(c0, 8), _mm256_srli_epi32(c1, 8)), 8));
}
}

// GsSoft::span for eight pixels. X is always a multiple of 8, so eight pixels are one row of a column in memory; live holds the
// pixels inside x0 .. x1 that have passed the tests so far. zr, vr: values at the start of the line, zx, dv: change per 1/16 pixel.
void gsSoftSpan8(const GsSoft::State &s, uint32_t *vram, int y, int x0, int x1, double zr, double zx, const float *vr, const float *dv, int rx)
{
    const int fc = size(s.framePsm), zc = size(s.zPsm); const bool f24 = s.framePsm == 0x01 || s.framePsm == 0x31, z24 = s.zPsm == 0x31, useZ = s.zTest || s.zWrite;
    const double zmax = zc ? 65535.0 : z24 ? 16777215.0 : 4294967295.0; const V zero = _mm256_setzero_si256(), lanes = _mm256_setr_epi32(0, 1, 2, 3, 4, 5, 6, 7), c255 = set(255), sign = set((int)0x80000000u);
    const V dither = s.dither ? _mm256_setr_epi32(s.dimx[y & 3][0], s.dimx[y & 3][1], s.dimx[y & 3][2], s.dimx[y & 3][3], s.dimx[y & 3][0], s.dimx[y & 3][1], s.dimx[y & 3][2], s.dimx[y & 3][3]) : zero;
    for (int X = x0 & ~7; X < x1; X += 8)
    {
        const V x = _mm256_add_epi32(set(X), lanes); V live = _mm256_andnot_si256(_mm256_cmpgt_epi32(set(x0), x), _mm256_cmpgt_epi32(set(x1), x));
        const V hi = _mm256_sub_epi32(_mm256_slli_epi32(x, 4), set(rx)); const F h = _mm256_cvtepi32_ps(hi);
        V z = zero, zat = zero, zold = zero; Column zc32;
        if (useZ)
        {
            const auto half = [&](__m128i i) { const __m256d d = _mm256_add_pd(_mm256_set1_pd(zr), _mm256_mul_pd(_mm256_set1_pd(zx), _mm256_cvtepi32_pd(i)));
                                               return _mm256_cvttpd_epi32(_mm256_sub_pd(_mm256_floor_pd(_mm256_min_pd(_mm256_max_pd(d, _mm256_setzero_pd()), _mm256_set1_pd(zmax))), _mm256_set1_pd(2147483648.0))); };
            z = _mm256_xor_si256(_mm256_set_m128i(half(_mm256_extracti128_si256(hi, 1)), half(_mm256_castsi256_si128(hi))), sign);
            V old;
            if (zc) { zat = row16(s.zLut, s.zBase, s.frameWidth, X, y); old = load16(vram, zat); }
            else { zc32 = Column(vram, s.zLut, s.zBase, s.frameWidth, X, y); zold = zc32.get(); old = z24 ? _mm256_and_si256(zold, set(0xFFFFFF)) : zold; }
            if (s.zTest)
            {
                const V a = _mm256_xor_si256(z, sign), b = _mm256_xor_si256(old, sign);
                live = s.zGreaterOnly ? _mm256_and_si256(live, _mm256_cmpgt_epi32(a, b)) : _mm256_andnot_si256(_mm256_cmpgt_epi32(b, a), live);
                if (_mm256_testz_si256(live, live)) continue;
            }
        }
        const auto plane = [&](int i) { return _mm256_add_ps(setf(vr[i]), _mm256_mul_ps(setf(dv[i]), h)); };
        const auto channel = [&](int i) { return _mm256_cvttps_epi32(_mm256_min_ps(_mm256_max_ps(_mm256_add_ps(plane(i), setf(0.01f)), _mm256_setzero_ps()), setf(255.0f))); };
        V r = channel(0), g = channel(1), b = channel(2), a = channel(3);
        if (s.textured)
        {
            const V t = sample(s, vram, live, plane(5), plane(6), plane(7)), tr = _mm256_and_si256(t, c255), tg = _mm256_and_si256(_mm256_srli_epi32(t, 8), c255), tb = _mm256_and_si256(_mm256_srli_epi32(t, 16), c255), tA = _mm256_srli_epi32(t, 24);
            const auto mod = [](V p, V q) { return top(_mm256_srli_epi32(mul(p, q), 7)); };
            switch (s.tfx)
            {
            case 0: r = mod(tr, r); g = mod(tg, g); b = mod(tb, b); if (s.tcc) a = mod(tA, a); break;
            case 1: r = tr; g = tg; b = tb; if (s.tcc) a = tA; break;
            default: r = top(_mm256_add_epi32(mod(tr, r), a)); g = top(_mm256_add_epi32(mod(tg, g), a)); b = top(_mm256_add_epi32(mod(tb, b), a)); if (s.tcc) a = s.tfx == 2u ? top(_mm256_add_epi32(tA, a)) : tA; break;
            }
        }
        if (s.fog)
        {
            const V f = channel(4), i = _mm256_sub_epi32(c255, f); const auto fog = [&](V c, uint32_t to) { return _mm256_srli_epi32(_mm256_add_epi32(mul(f, c), mul(i, set((int)to))), 8); };
            r = fog(r, s.fogR); g = fog(g, s.fogG); b = fog(b, s.fogB);
        }
        V writeZ = s.zWrite ? live : zero, writeC = s.colorWrite ? live : zero, mask = set((int)s.frameMask);
        if (s.alphaTest)
        {
            const V ref = set((int)s.aref); V ok;
            switch (s.atst) { case 0: ok = zero; break; case 2: ok = _mm256_cmpgt_epi32(ref, a); break; case 3: ok = _mm256_xor_si256(_mm256_cmpgt_epi32(a, ref), set(-1)); break; case 4: ok = _mm256_cmpeq_epi32(a, ref); break;
                              case 5: ok = _mm256_xor_si256(_mm256_cmpgt_epi32(ref, a), set(-1)); break; case 6: ok = _mm256_cmpgt_epi32(a, ref); break; case 7: ok = _mm256_xor_si256(_mm256_cmpeq_epi32(a, ref), set(-1)); break; default: ok = set(-1); }
            switch (s.afail)
            {
            case 0: writeZ = _mm256_and_si256(writeZ, ok); writeC = _mm256_and_si256(writeC, ok); break;
            case 1: writeZ = _mm256_and_si256(writeZ, ok); break;
            case 2: writeC = _mm256_and_si256(writeC, ok); break;
            default: writeZ = _mm256_and_si256(writeZ, ok); if (fc == 0) mask = _mm256_or_si256(mask, _mm256_andnot_si256(ok, set((int)0xFF000000u))); break;
            }
        }
        V cat = zero, dst; Column col;
        if (fc) { cat = row16(s.frameLut, s.frameBase, s.frameWidth, X, y); dst = from16(load16(vram, cat)); }
        else { col = Column(vram, s.frameLut, s.frameBase, s.frameWidth, X, y); dst = col.get(); }
        if (s.date) { const V high = _mm256_srai_epi32(dst, 31), ok = s.datm ? high : _mm256_xor_si256(high, set(-1)); writeZ = _mm256_and_si256(writeZ, ok); writeC = _mm256_and_si256(writeC, ok); }
        uint32_t zm = (uint32_t)_mm256_movemask_ps(_mm256_castsi256_ps(writeZ)); const uint32_t cm = (uint32_t)_mm256_movemask_ps(_mm256_castsi256_ps(writeC));
        if (zm)
        {
            if (zc)
            {
                alignas(32) uint32_t at[8], v[8]; _mm256_store_si256((V *)at, zat); _mm256_store_si256((V *)v, z);
                for (; zm; zm &= zm - 1u) { const uint32_t i = _tzcnt_u32(zm); ((uint16_t *)vram)[at[i]] = (uint16_t)v[i]; }
            }
            else zc32.put(z24 ? _mm256_or_si256(_mm256_and_si256(zold, set((int)0xFF000000u)), z) : z, writeZ);
        }
        if (!cm) continue;
        if (s.blend)
        {
            const V dr = _mm256_and_si256(dst, c255), dg = _mm256_and_si256(_mm256_srli_epi32(dst, 8), c255), db = _mm256_and_si256(_mm256_srli_epi32(dst, 16), c255);
            const V k = s.c == 0u ? a : s.c == 1u ? (f24 ? set(128) : _mm256_srli_epi32(dst, 24)) : set((int)s.fix);
            const auto mix = [&](V c, V d) { const V A = s.a == 0u ? c : s.a == 1u ? d : zero, B = s.b == 0u ? c : s.b == 1u ? d : zero, D = s.d == 0u ? c : s.d == 1u ? d : zero; return _mm256_add_epi32(_mm256_srai_epi32(mul(_mm256_sub_epi32(A, B), k), 7), D); };
            const V R = mix(r, dr), G = mix(g, dg), B = mix(b, db);
            if (s.pabe) { const V on = _mm256_cmpgt_epi32(a, set(127)); r = pick(r, R, on); g = pick(g, G, on); b = pick(b, B, on); } else { r = R; g = G; b = B; }
        }
        if (s.dither) { r = _mm256_add_epi32(r, dither); g = _mm256_add_epi32(g, dither); b = _mm256_add_epi32(b, dither); }
        if (s.colclamp) { r = top(_mm256_max_epi32(r, zero)); g = top(_mm256_max_epi32(g, zero)); b = top(_mm256_max_epi32(b, zero)); }
        else { r = _mm256_and_si256(r, c255); g = _mm256_and_si256(g, c255); b = _mm256_and_si256(b, c255); }
        if (s.fba) a = _mm256_or_si256(a, set(128));
        V out = _mm256_or_si256(_mm256_or_si256(r, _mm256_slli_epi32(g, 8)), _mm256_or_si256(_mm256_slli_epi32(b, 16), _mm256_slli_epi32(a, 24)));
                if (fc)
        {
            alignas(32) uint32_t at[8], v[8]; _mm256_store_si256((V *)at, cat); uint32_t left = cm; _mm256_store_si256((V *)v, out); const uint32_t m = to16(s.frameMask);
            for (; left; left &= left - 1u) { const uint32_t i = _tzcnt_u32(left); uint16_t &p = ((uint16_t *)vram)[at[i]]; p = (uint16_t)((to16(v[i]) & ~m) | (p & m)); }
            continue;
        }
        if (f24) mask = _mm256_or_si256(mask, set((int)0xFF000000u));
        out = _mm256_or_si256(_mm256_andnot_si256(mask, out), _mm256_and_si256(mask, dst)); col.put(out, writeC);
    }
}
