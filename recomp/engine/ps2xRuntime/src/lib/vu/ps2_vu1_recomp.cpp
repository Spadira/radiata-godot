// ===== PLAN 12.2778: THE RECOMPILED VU1 UPPER PATH =====
// 12.2771 measured that dispatch, prologue and field extraction cost ~0.5 ns/call together, so a
// dispatch recompiler wins nothing. The only remaining source of gain is making the OPERANDS
// compile-time constants, so the dest mask folds into the stores, the register indices become
// fixed offsets, and the compiler can inline applyFmacDest and optimise across it.
//
// One template instantiation per emitted instruction; the generated switch is keyed by PC.
// Anything not covered returns false and falls back to execUpper, so partial coverage is safe.
#include "runtime/ps2_vu1.h"
#include <cstdint>
#include <cstring>
#include <emmintrin.h>

// 12.2778: copied verbatim from ps2_vu1_upper.cpp, where it is static to that TU. The first
// emit used the scalar normalizeOperand instead and came out 1.20 ms SLOWER than the
// interpreter -- "equivalent in result" (12.2769 verified that) is not "equivalent in cost".
// VUSIMDNORM is a BANKED optimisation and the recompiled path had silently dropped it.
static inline void ps2xNormalizeOperand4v(const float *in, float *out)
{
    const __m128i b        = _mm_castps_si128(_mm_loadu_ps(in));
    const __m128i signMask = _mm_set1_epi32((int)0x80000000);
    const __m128i sign     = _mm_and_si128(b, signMask);
    const __m128i expo     = _mm_and_si128(_mm_srli_epi32(b, 23), _mm_set1_epi32(0xFF));
    const __m128i isZero   = _mm_cmpeq_epi32(expo, _mm_setzero_si128());
    const __m128i isMax    = _mm_cmpeq_epi32(expo, _mm_set1_epi32(0xFF));
    const __m128i satur    = _mm_or_si128(sign, _mm_set1_epi32(0x7F7FFFFF));
    __m128i r = b;
    r = _mm_or_si128(_mm_and_si128(isZero, sign),  _mm_andnot_si128(isZero, r));
    r = _mm_or_si128(_mm_and_si128(isMax,  satur), _mm_andnot_si128(isMax,  r));
    _mm_storeu_ps(out, _mm_castsi128_ps(r));
}


template <uint8_t DEST, uint8_t FD, uint8_t FS, uint8_t FT, uint8_t BC, int OP, uint32_t INSTR>
void VU1Interpreter::fmacT()
{
    // 12.2778: calculateFmacExactResult re-reads these per LANE (12.2640 hoisted them out of the
    // lane loop into execUpper's prologue). The first emit omitted them and derived every flag
    // from the PREVIOUS instruction -- state=28,659 gif=10,614 of 200,001 runs.
    m_currentUpperInstruction = INSTR;
    m_fmacOp      = (uint8_t)(INSTR & 0x3Fu);
    m_fmacSpecial = 0xFFu;                       // covered ops are all non-special (op < 0x3C)
    m_fmacFs      = FS;
    m_fmacFt      = FT;

    // Same normalisation as execUpper. Its SIMD helper is static to the other TU, so the scalar
    // member is used here -- 12.2769 verified the two paths equivalent differentially (VUSIMDNORM),
    // so this is a faithful substitution, not an approximation.
    float vs[4], vt[4], acc[4];
    ps2xNormalizeOperand4v(m_state.vf[FS], vs);
    ps2xNormalizeOperand4v(m_state.vf[FT], vt);
    ps2xNormalizeOperand4v(m_state.acc,    acc);

    const float bc = vt[BC];
    float result[4];
    for (int c = 0; c < 4; ++c)
    {
        switch (OP)   // resolved at compile time
        {
        case OP_ADD:    result[c] = vs[c] + vt[c];        break;
        case OP_MUL:    result[c] = vs[c] * vt[c];        break;
        case OP_SUB:    result[c] = vs[c] - vt[c];        break;
        case OP_ADDbc:  result[c] = vs[c] + bc;           break;
        case OP_SUBbc:  result[c] = vs[c] - bc;           break;
        case OP_MADDbc: result[c] = acc[c] + vs[c] * bc;  break;
        case OP_MULbc:  result[c] = vs[c] * bc;           break;
        }
    }
    // 12.2790: when the caller supplies a destination the register is never written; flags are
    // derived and the value handed back so the loop can queue it directly.
    if (m_nsOut != nullptr)
    {
        applyFmacDestNS(result, DEST);
        std::memcpy(m_nsOut, result, sizeof(float) * 4);
        return;
    }
    applyFmacDest(m_state.vf[FD], result, DEST);
}

// 12.3022: static coverage is 452/625 = 72.3% of the image's upper ops. What matters is the
// DYNAMIC hit rate over executed instructions, which nothing had measured -- 12.3021 found the
// emitter live and dead arms both at ~142 ns/instr, and that is only interpretable against it.
unsigned long long g_recompCalls = 0ull, g_recompMiss = 0ull;

// accessor, because the reader lives inside an anonymous namespace in the core TU where a
// local `extern` declares an internal-linkage symbol instead (C7631).
void ps2xVuRecompCoverage(unsigned long long *calls, unsigned long long *miss)
{ *calls = g_recompCalls; *miss = g_recompMiss; }

bool VU1Interpreter::execUpperRecomp(uint32_t pc)
{
    ++g_recompCalls;
    switch (pc & 0x3FFFu)
    {
#include "vu1_recomp_gen.inc"
    default: ++g_recompMiss; return false;
    }
}

bool VU1Interpreter::execUpperRecompNS(uint32_t pc, float out[4])
{
    m_nsOut = out;
    const bool handled = execUpperRecomp(pc);
    m_nsOut = nullptr;
    return handled;
}
