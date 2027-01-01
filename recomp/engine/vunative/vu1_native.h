// What the translated VU1 programs (vunative/gen) are made of. The caller has set the float mode to: toward zero, no denormals.
#pragma once
#include <cmath>
#include <cstdint>
#include <cstring>
#include <smmintrin.h>

struct Vu1Native
{
    float (*vf)[4]; int32_t *vi; float *acc; float q, p, i; uint32_t r, pc, mac, clip, top, itop;
    uint8_t *mem;                                               // 16 KB of data memory
    void (*kick)(void *owner, uint32_t qword); void *owner;     // XGKICK
};
using Vu1Function = bool (*)(Vu1Native &);                      // false: stopped at pc, the interpreter goes on
struct Vu1Image { const char *name; Vu1Function run; uint64_t key; };
// The last 112 bytes of code memory are empty in every program. Battle effects load a small routine there, whatever program is resident.
constexpr uint32_t VU1_TAIL = 0x3f90u;
struct Vu1Program { Vu1Function run, tail; };                   // tail: the routine at VU1_TAIL, when there is one
Vu1Program vu1Find(const uint8_t *code);                        // run is null: no translation (vu1_table.cpp)
bool vu1Run(const Vu1Program &program, Vu1Native &c);
uint64_t vu1CodeKey(const uint8_t *code);

#define VU1_LOAD \
    __m128 v[32]; for (int n = 0; n < 32; ++n) v[n] = _mm_loadu_ps(c.vf[n]); __m128 acc = _mm_loadu_ps(c.acc); \
    int32_t vi1 = c.vi[1], vi2 = c.vi[2], vi3 = c.vi[3], vi4 = c.vi[4], vi5 = c.vi[5], vi6 = c.vi[6], vi7 = c.vi[7], vi8 = c.vi[8], vi9 = c.vi[9], \
            vi10 = c.vi[10], vi11 = c.vi[11], vi12 = c.vi[12], vi13 = c.vi[13], vi14 = c.vi[14], vi15 = c.vi[15], vb = 0; \
    float q = c.q, p = c.p, i = c.i, qp = q, pp0 = p, pp1 = p, pp2 = p; \
    uint32_t r = c.r, pc = c.pc, mac = c.mac, st = 0, clip = c.clip, wclip = clip, m0 = 0, m1 = 0, m2 = 0, m3 = 0, m4 = 0, m5 = 0, m6 = 0, m7 = 0; \
    uint8_t *const mem = c.mem; bool full = true; int budget = 1 << 20;
#define VU1_SAVE \
    for (int n = 0; n < 32; ++n) _mm_storeu_ps(c.vf[n], v[n]); _mm_storeu_ps(c.acc, acc); \
    c.vi[1] = vi1; c.vi[2] = vi2; c.vi[3] = vi3; c.vi[4] = vi4; c.vi[5] = vi5; c.vi[6] = vi6; c.vi[7] = vi7; c.vi[8] = vi8; c.vi[9] = vi9; \
    c.vi[10] = vi10; c.vi[11] = vi11; c.vi[12] = vi12; c.vi[13] = vi13; c.vi[14] = vi14; c.vi[15] = vi15; \
    c.q = q; c.p = p; c.i = i; c.r = r; c.pc = pc; c.mac = mac; c.clip = clip; (void)st; (void)vb; (void)qp; (void)pp0; (void)pp1; (void)pp2; (void)wclip; \
    (void)m0; (void)m1; (void)m2; (void)m3; (void)m4; (void)m5; (void)m6; (void)m7;

#define VU static __forceinline
// An exponent of 255 is an ordinary huge number for the VU, not infinity or NaN: it counts as the largest float.
VU __m128 N(__m128 a) { const __m128i b = _mm_castps_si128(a); return _mm_castsi128_ps(_mm_min_epu32(_mm_min_epi32(b, _mm_set1_epi32(0x7f7fffff)), _mm_set1_epi32((int)0xff7fffff))); }
VU float NI(uint32_t b) { if ((b & 0x7f800000u) == 0u) b &= 0x80000000u; if ((b & 0x7f800000u) == 0x7f800000u) b = (b & 0x80000000u) | 0x7f7fffffu; float f; std::memcpy(&f, &b, 4); return f; }
VU __m128 S1(float f) { return _mm_set1_ps(f); }
// The adder of the hardware shifts the smaller number to the larger one's exponent and drops what falls more than one place below
// the last bit. The PC remembers that something was there, so a number minus next to nothing is one step too small.
VU __m128 VADD(__m128 a, __m128 b)
{
    alignas(16) uint32_t x[4], y[4]; _mm_store_ps((float *)x, a); _mm_store_ps((float *)y, b);
    for (int n = 0; n < 4; ++n)
    {
        const int d = (int)((x[n] >> 23) & 255u) - (int)((y[n] >> 23) & 255u); uint32_t &low = d > 0 ? y[n] : x[n]; const int k = d > 0 ? d : -d;
        if (k >= 25) low &= 0x80000000u; else if (k > 1) low &= 0xffffffffu << (k - 1);
    }
    return _mm_add_ps(_mm_load_ps((const float *)x), _mm_load_ps((const float *)y));
}
VU __m128 VSUB(__m128 a, __m128 b) { return VADD(a, _mm_xor_ps(b, _mm_castsi128_ps(_mm_set1_epi32((int)0x80000000u)))); }
#define BC(a, n) _mm_shuffle_ps(a, a, (n) * 0x55)
#define MR32(a) _mm_shuffle_ps(a, a, 0x39)
#define L(a, n) _mm_cvtss_f32(BC(a, n))
#define LI(a, n) _mm_extract_epi32(_mm_castps_si128(a), n)
#ifndef VU_MEM
#define VU_MEM 0x3ff0u                                            // VU0 has 4 KB
#endif
#define AT(q) (mem + (((uint32_t)(q) * 16u) & VU_MEM))
#define LD(a) _mm_load_ps((const float *)(a))
#define LW(a, n) ((int32_t)*(const int16_t *)((a) + (n) * 4))
#define ST(a, x, m) do { float *const to = (float *)(a); _mm_store_ps(to, (m) == 15 ? (x) : _mm_blend_ps(_mm_load_ps(to), x, m)); } while (0)
#define SW(a, x, m) do { float *const to = (float *)(a); _mm_store_ps(to, _mm_blend_ps(_mm_load_ps(to), _mm_castsi128_ps(_mm_set1_epi32((uint16_t)(x))), m)); } while (0)
#define VABS(a) _mm_and_ps(a, _mm_castsi128_ps(_mm_set1_epi32(0x7fffffff)))
#define XYZ0(a) _mm_blend_ps(a, _mm_setzero_ps(), 8)
VU __m128 CROSS(__m128 a, __m128 b) { return XYZ0(_mm_mul_ps(_mm_shuffle_ps(a, a, 0x09), _mm_shuffle_ps(b, b, 0x12))); }
VU __m128 ITOF(__m128 a, int scale) { return _mm_mul_ps(_mm_cvtepi32_ps(_mm_castps_si128(a)), _mm_set1_ps(1.0f / (float)scale)); }
VU __m128 FTOI(__m128 a, int scale)
{
    const __m128 x = _mm_mul_ps(a, _mm_set1_ps((float)scale)); const __m128 big = _mm_cmpge_ps(x, _mm_set1_ps(2147483648.0f));
    return _mm_castsi128_ps(_mm_xor_si128(_mm_cvttps_epi32(x), _mm_castps_si128(big)));
}
// zero flags in bits 0-3, sign flags in bits 4-7, w first; m has the written lanes with x first
VU uint32_t MAC(__m128 a, int m)
{
    static const uint8_t turn[16] = {0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15};
    return turn[_mm_movemask_ps(_mm_cmpeq_ps(a, _mm_setzero_ps())) & m] | (uint32_t)turn[_mm_movemask_ps(a) & m] << 4;
}
VU uint32_t STATUS(uint32_t mac) { return (mac & 0xfu ? 1u : 0u) | (mac & 0xf0u ? 2u : 0u) | (mac & 0xf00u ? 4u : 0u) | (mac & 0xf000u ? 8u : 0u); }
VU uint32_t CLIP(__m128 a, __m128 b)
{
    const uint32_t w = (uint32_t)LI(b, 3); const __m128i limit = _mm_set1_epi32((w & 0x7f800000u) != 0u ? (int)(w & 0x7fffffffu) : 0x007fffff), x = _mm_castps_si128(a);
    const int over = _mm_movemask_ps(_mm_castsi128_ps(_mm_cmpgt_epi32(x, limit))), under = _mm_movemask_ps(_mm_castsi128_ps(_mm_cmpgt_epi32(_mm_xor_si128(x, _mm_set1_epi32((int)0x80000000)), limit)));
    static const uint8_t wide[8] = {0, 1, 4, 5, 16, 17, 20, 21}; return wide[over & 7] | (uint32_t)wide[under & 7] << 1;
}
VU float DIV(float a, float b)
{
    if (b != 0.0f) return a / b;
    uint32_t x, y; std::memcpy(&x, &a, 4); std::memcpy(&y, &b, 4); x = ((x ^ y) & 0x80000000u) | 0x7f7fffffu; std::memcpy(&a, &x, 4); return a;
}
VU float ROOT(float a) { return _mm_cvtss_f32(_mm_sqrt_ss(_mm_set_ss(a))); }
VU float SQRT(float a) { return ROOT(std::fabs(a)); }
VU float RSQRT(float a, float b) { return DIV(a, SQRT(b)); }
VU uint32_t RNEXT(uint32_t r) { return (((r << 1) ^ (r >> 4 & 1u) ^ (r >> 22 & 1u)) & 0x7fffffu) | 0x3f800000u; }
VU float SUM3(__m128 a) { return L(a, 0) * L(a, 0) + L(a, 1) * L(a, 1) + L(a, 2) * L(a, 2); }
VU float ESADD(__m128 a) { return SUM3(a); }
VU float ERSADD(__m128 a) { const float s = SUM3(a); return s != 0.0f ? 1.0f / s : s; }
VU float ELENG(__m128 a) { return ROOT(SUM3(a)); }
VU float ERLENG(__m128 a) { const float s = ROOT(SUM3(a)); return s != 0.0f ? 1.0f / s : s; }
VU float ESUM(__m128 a) { return 0.0f + L(a, 0) + L(a, 1) + L(a, 2) + L(a, 3); }
VU float ERSQRT(float a) { if (a >= 0.0f) { a = ROOT(a); if (a != 0.0f) a = 1.0f / a; } return a; }
VU float ESQRT(float a) { return a >= 0.0f ? ROOT(a) : a; }
VU float ERCPR(float a) { return a != 0.0f ? 1.0f / a : a; }
static float EATAN(float a)
{
    const float k[] = {0.999999344348907f, -0.333298563957214f, 0.199465364217758f, -0.13085337519646f, 0.096420042216778f, -0.055909886956215f, 0.021861229091883f, -0.004054057877511f}, s = a * a;
    float x = k[7]; for (int n = 6; n >= 0; --n) x = k[n] + s * x; return 0.785398185253143f + a * x;
}
VU float EATANXY(__m128 a) { return L(a, 0) != 0.0f ? EATAN(L(a, 1) / L(a, 0)) : 0.0f; }
VU float EATANXZ(__m128 a) { return L(a, 0) != 0.0f ? EATAN(L(a, 2) / L(a, 0)) : 0.0f; }
static float ESIN(float a) { const float k[] = {1.0f, -0.166666567325592f, 0.008333025500178f, -0.000198074136279f, 0.000002601886990f}, s = a * a; float x = k[4]; for (int n = 3; n >= 0; --n) x = k[n] + s * x; return a * x; }
static float EEXP(float a)
{
    const float k[] = {0.249998688697815f, 0.031257584691048f, 0.002591371303424f, 0.000171562001924f, 0.000005430199963f, 0.000000690600018f};
    float x = k[5]; for (int n = 4; n >= 0; --n) x = k[n] + a * x; x = 1.0f + a * x; x *= x; x *= x; return x != 0.0f ? 1.0f / x : 3.402823466e+38f;
}
