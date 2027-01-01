// ===== PLAN 12.2645: SIMD OPERAND NORMALISATION =====
// 12.2644: the frame needs 4.33 ms of work removed and the normalisation layer is ~1.5 ms of it.
// Every upper instruction normalises THREE 4-lane arrays one scalar call at a time -- 12 calls.
// normalizeOperand is pure bit manipulation (exp==0 -> signed zero, exp==0xFF -> sign|0x7F7FFFFF,
// else unchanged), so four lanes fit one SSE2 register exactly.
#include <emmintrin.h>
#include <cstdlib>
static const int g_vusimdnorm = [] {
    const char *e = std::getenv("PS2X_VUSIMDNORM");
    return e == nullptr ? 2 : std::atoi(e);
}();
// 12.2929: g_vusimdnorm is a file-static, so the [knob] banner in ps2_vu1_core.cpp could not
// read it and printed "(see upper.cpp)" -- a hole over exactly the knob 12.2909 found inert.
int ps2xVuSimdNormMode() { return g_vusimdnorm; }
static inline void ps2xNormalizeOperand4(const float *in, float *out)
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
#include "runtime/ps2_vu1.h"
#include "ps2_vu1_detail.h"
#include <atomic>

#include <cmath>
#include <cstdlib>
#include <cstring>
#include <limits>

// ===== PLAN 12.2566: MAGIC STATICS OFF THE PER-PAIR PATH =====
// Each function-local `static const` costs a thread-safe-initialisation guard on EVERY
// call: on MSVC a TLS _Init_thread_epoch load, an indexed load and a compare against a
// global -- a three-deep dependency chain, ~5 instructions with poor ILP. The VU1 pair
// loop paid roughly two dozen of them per instruction pair, every one of them gating a
// diagnostic that is off in every real run. 12.2529 already had to move three of these
// out of the texel loop for the same reason. Namespace-scope dynamic initialisation runs
// once before main and costs a plain load afterwards. Values and semantics unchanged.

const bool g_vupoh = [] {
    const char *e = std::getenv("PS2X_OPHIST");
    return e != nullptr && e[0] != '0';
}();
const bool g_vupww = [] {
    const char *e = std::getenv("PS2X_WWATCHVF3");
    const bool v = (e != nullptr && e[0] != '0');
    std::fprintf(stderr, "[wvf3] REGISTERED on=%d%c", v ? 1 : 0, 10);
    std::fflush(stderr);
    return v;
}();
const bool g_vupml = [] {
    const char *e = std::getenv("PS2X_DESTWATCH");
    return e != nullptr && e[0] != '0';
}();
const bool g_vupcf = [] {
    const char *e = std::getenv("PS2X_CFTRACE");
    const bool v = (e != nullptr && e[0] != '0');
    std::fprintf(stderr, "[cftrace] REGISTERED on=%d%c", v ? 1 : 0, 10);
    std::fflush(stderr);
    return v;
}();
const bool g_vupfw = [] {
    const char *e = std::getenv("PS2X_FORCEW");
    const bool v = (e != nullptr && e[0] != '0');
    std::fprintf(stderr, "[forcew] REGISTERED on=%d%c", v ? 1 : 0, 10);
    std::fflush(stderr);
    return v;
}();
const bool g_vupmd = [] {
    const char *e = std::getenv("PS2X_MATDUMP");
    const bool v = (e != nullptr && e[0] != '0');
    std::fprintf(stderr, "[matdump] REGISTERED on=%d%c", v ? 1 : 0, 10);
    std::fflush(stderr);
    return v;
}();
const bool g_vupqp = [] {
    const char *e = std::getenv("PS2X_QPROBE");
    return e != nullptr && e[0] != '0';
}();
const bool g_vupvd = [] {
    const char *e = std::getenv("PS2X_VUDATA2");
    return e != nullptr && e[0] != '0';
}();
const bool g_vupclipIn = [] {
    const char *e = std::getenv("PS2X_CLIPIN");
    return e != nullptr && e[0] != '0';
}();

namespace
{
    int32_t vuFloatToInt(float value, float scale)
    {
        const double scaled = static_cast<double>(value) * static_cast<double>(scale);
        if (scaled >= static_cast<double>(std::numeric_limits<int32_t>::max()))
            return std::numeric_limits<int32_t>::max();
        if (scaled <= static_cast<double>(std::numeric_limits<int32_t>::min()))
            return std::numeric_limits<int32_t>::min();
        return static_cast<int32_t>(scaled);
    }
}

// ============================================================================
// Upper instructions (FMAC pipeline)
// ============================================================================
void VU1Interpreter::execUpperImpl(uint32_t instr)
{
    m_currentUpperInstruction = instr;
    // 12.2640: decode ONCE per instruction. calculateFmacExactResult re-derived op/special/fs/ft
    // from m_currentUpperInstruction on EVERY LANE -- four times per FMAC, all loop-invariant.
    {
        const uint8_t _op = (uint8_t)(instr & 0x3Fu);
        m_fmacOp = _op;
        m_fmacSpecial = _op >= 0x3Cu ? (uint8_t)((instr & 3u) | ((instr >> 4) & 0x7Cu)) : (uint8_t)0xFFu;
        m_fmacFs = (uint8_t)((instr >> 11) & 0x1Fu);
        m_fmacFt = (uint8_t)((instr >> 16) & 0x1Fu);
    }
    uint8_t dest = DEST(instr);
    uint8_t ft = FT(instr);
    uint8_t fs = FS(instr);
    uint8_t fd = FD(instr);
    uint8_t op = instr & 0x3F;

    // S12.2001: HISTOGRAM OF THE UPPER OPCODE ACTUALLY EXECUTED.
    // maxPcReached=0x3F88 proves execution runs past every CLIP PC (highest 0x0D50), yet [clipin]
    // -- an ungated direct child of case 0x1F -- never prints. Max PC cannot distinguish "reached
    // 0x0A00" from "branched over it", so count what executeUpper actually dispatches. If ops
    // 0x3C-0x3F never appear, no special-group upper instruction is executing at all and the
    // problem is upstream of the CLIP case; if they do appear, CLIP is being decoded as a
    // different specialOp and the ext computation is where to look.
    {
        if (g_vupoh)
        {
            static std::atomic<unsigned long long> s_hist[64];
            static std::atomic<unsigned long long> s_spec[128];
            static std::atomic<unsigned long long> s_n{0ull};
            const uint32_t o = instr & 0x3Fu;
            s_hist[o].fetch_add(1ull, std::memory_order_relaxed);
            if (o >= 0x3Cu && o <= 0x3Fu)
                s_spec[(instr & 3u) | ((instr >> 4) & 0x7Cu)].fetch_add(1ull, std::memory_order_relaxed);
            const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            if ((k % 20000000ull) == 0ull)
            {
                std::fprintf(stderr, "[ophist] n=%llu | special(0x3C-0x3F)=", k);
                unsigned long long sp = 0ull;
                for (uint32_t z = 0x3Cu; z <= 0x3Fu; ++z)
                    sp += s_hist[z].load(std::memory_order_relaxed);
                std::fprintf(stderr, "%llu | specialOp: ", sp);
                for (uint32_t z = 0u; z < 128u; ++z)
                {
                    const unsigned long long v = s_spec[z].load(std::memory_order_relaxed);
                    if (v != 0ull) std::fprintf(stderr, "0x%02X:%llu ", z, v);
                }
                std::fprintf(stderr, " | CLIP(0x1F)=%llu%c",
                             s_spec[0x1Fu].load(std::memory_order_relaxed), 10);
                std::fflush(stderr);
            }
        }
    }

    // S12.2000: track the furthest PC reached (see ps2_vu1_core.cpp).
    {
        extern std::atomic<uint32_t> g_vu1MaxPcReached;
        const uint32_t pcNow = m_state.pc & 0x3FFFu;
        uint32_t prev = g_vu1MaxPcReached.load(std::memory_order_relaxed);
        while (pcNow > prev &&
               !g_vu1MaxPcReached.compare_exchange_weak(prev, pcNow, std::memory_order_relaxed))
        { }
    }

    // ===== PLAN 12.2119: WATCHPOINT ON vf03.w -- NAME THE INSTRUCTION THAT DESTROYS IT. =====
    // 12.2117 narrowed the loss to "after 0x0310, before 0xA48" by sampling three pcs. Sampling more
    // pcs is guesswork, and a pc does not identify an instruction here (PS2X_VUPROG reports TWO
    // resident programs, with CLIP at 0x02E0 in one of them). A watchpoint is exact: record vf03.w at
    // the top of every upper instruction and report the transition non-zero -> zero together with the
    // pc and encoding of the instruction that was executing when it happened.
    // WARNING: this observes the UPPER pipe. Upper and lower issue together as one VLIW pair, so the
    // reported pc is the right instruction PAIR, but if the zeroing is done by the LOWER half
    // (LQ / MOVE / MR32 / SQ all live there) the guilty half is the lower one. Recorded so the
    // result is not misread as "an upper instruction did it".
    {
        // 12.2119a: SCOPE TO VU1. The first cut used a function-local `static` for the previous
        // value -- and the SAME VU1Interpreter class runs BOTH VU0 and VU1 (m_unit), so one static
        // interleaved two register files and reported phantom transitions. It blamed
        // pc=0x0248 instr=0x00470103, which disassembles to `ADDw.z vf04,vf00,vf07w` in
        // vu0_bbbd857200d1.bin -- a **VU0** image; all three VU1 images have `MULx.w vf21` there.
        // The instruction was innocent and the probe was the defect.
        // RULE (mCCcvi): A FUNCTION-LOCAL STATIC IS SHARED BY EVERY INSTANCE. In a class that is
        // instantiated per hardware unit, per-instance history MUST be a member or keyed by unit.
        if (g_vupww && m_unit == Unit::VU1)
        {
            static float s_prevW = 0.0f;
            static uint32_t s_prevPc = 0u, s_prevInstr = 0u;
            const float nowW = m_state.vf[3][3];
            if (s_prevW != 0.0f && nowW == 0.0f)
            {
                static unsigned long long s_kills = 0ull;
                const unsigned long long k = ++s_kills;
                if (k <= 12ull || (k % 200000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "%c[wvf3] vf03.w %.4f -> 0 : killed at pc=0x%04X instr=0x%08X (upper op=0x%02X"
                        " dest=0x%X ft=%u fs=%u fd=%u)  kills=%llu%c",
                        10, (double)s_prevW, s_prevPc, s_prevInstr, s_prevInstr & 0x3Fu,
                        (s_prevInstr >> 21) & 0xFu, (s_prevInstr >> 16) & 0x1Fu,
                        (s_prevInstr >> 11) & 0x1Fu, (s_prevInstr >> 6) & 0x1Fu, k, 10);
                    std::fflush(stderr);
                }
            }
            s_prevW = nowW;
            s_prevPc = m_state.pc & 0x3FFFu;
            s_prevInstr = instr;
        }
    }

    // 12.2122: mark entry to the vertex loop so the lifetime log shows the ORDER of the
    // compositions relative to the consumer.
    {
        if (g_vupml && m_unit == Unit::VU1 && (m_state.pc & 0x3FFFu) == 0x0A28u)
        {
            static unsigned long long s_vn = 0ull;
            const unsigned long long v = ++s_vn;
            if (v <= 3ull)
            {
                {
                    extern uint32_t g_mlastPc[5][4];
                    extern float    g_mlastVal[5][4];
                    static const char *kL[4] = {"x","y","z","w"};
                    for (int r = 3; r <= 4; ++r)
                    {
                        std::fprintf(stderr, "[mlast] vf%02d last written by:", r);
                        for (int L = 0; L < 4; ++L)
                            std::fprintf(stderr, "  %s=pc0x%04X(%.4f)", kL[L],
                                         g_mlastPc[r][L], (double)g_mlastVal[r][L]);
                        std::fprintf(stderr, "%c", 10);
                    }
                }
                std::fprintf(stderr,
                    "[mlife] ---- VERTEX LOOP ENTRY #%llu (pc=0x0A28) : vf03=[%.4f %.4f %.4f %.4f]"
                    " vf04=[%.4f %.4f %.4f %.4f]%c",
                    v, (double)m_state.vf[3][0], (double)m_state.vf[3][1],
                    (double)m_state.vf[3][2], (double)m_state.vf[3][3],
                    (double)m_state.vf[4][0], (double)m_state.vf[4][1],
                    (double)m_state.vf[4][2], (double)m_state.vf[4][3], 10);
                std::fflush(stderr);
            }
        }
    }

    // ===== PLAN 12.2125: HOW IS 0x0178 REACHED AFTER THE RESTORE? =====
    // 12.2124: the restore at 0x0608-0x0638 writes the CORRECT matrix, then only the TAIL of the
    // transpose (0x0178 / 0x0180 / 0x0188) executes and clobbers exactly the lanes that end up
    // wrong. A full pass would write vf01..vf04 ~12 times across 0x0148-0x0188; four writes appear.
    // 0x0180 carries `JR vi15`, so the tail is reached by a RETURN -- leading hypothesis, a stale
    // link register. But a deliberate jump into a subroutine tail is a real idiom, so trace it
    // rather than assert it: keep a ring of recent pcs and dump it the first few times 0x0178 runs
    // AFTER the restore has been seen. The predecessor pc names the transfer.
    {
        if (g_vupcf && m_unit == Unit::VU1)
        {
            static uint32_t s_ring[24] = {};
            static uint32_t s_head = 0u;
            static bool s_sawRestore = false;
            static unsigned long long s_dumps = 0ull;
            const uint32_t pcNow = m_state.pc & 0x3FFFu;
            if (pcNow == 0x0618u || pcNow == 0x0638u) s_sawRestore = true;
            if (s_sawRestore && pcNow == 0x0178u && s_dumps < 3ull)
            {
                ++s_dumps;
                std::fprintf(stderr, "%c[cftrace] 0x0178 reached after restore; previous 24 pcs:%c",
                             10, 10);
                std::fprintf(stderr, "[cftrace]  ");
                for (uint32_t i = 0u; i < 24u; ++i)
                    std::fprintf(stderr, " 0x%04X", s_ring[(s_head + i) % 24u]);
                std::fprintf(stderr, "%c[cftrace]  vi15=0x%04X%c",
                             10, m_state.vi[15] & 0xFFFFu, 10);
                std::fflush(stderr);
            }
            s_ring[s_head] = pcNow;
            s_head = (s_head + 1u) % 24u;
        }
    }

    float *vd = m_state.vf[fd];
    float normalizedVs[4];
    float normalizedVt[4];
    float normalizedAcc[4];
    // 12.3096: TRIED AND REVERTED. Gating the acc normalisation on the decoder's
    // accRead is byte- AND cycle-exact (all four columns zero) and worth NOTHING:
    // 119.45 vs 119.50 ns/instr. ps2xNormalizeOperand4 is a handful of SIMD ops on
    // all four lanes at once; the branch costs what the work costs. The flag gate
    // paid because its dead work was 20.76 ns/instr, not because the SHAPE pays.
    if (g_vusimdnorm == 2 || (g_vusimdnorm == 1 && m_diffShadow))
    {
        ps2xNormalizeOperand4(m_state.vf[fs], normalizedVs);
        ps2xNormalizeOperand4(m_state.vf[ft], normalizedVt);
        ps2xNormalizeOperand4(m_state.acc,    normalizedAcc);
    }
    else
    for (uint32_t component = 0; component < 4u; ++component)
    {
        normalizedVs[component] = normalizeOperand(m_state.vf[fs][component]);
        normalizedVt[component] = normalizeOperand(m_state.vf[ft][component]);
        normalizedAcc[component] = normalizeOperand(m_state.acc[component]);
    }
    const float *vs = normalizedVs;
    const float *vt = normalizedVt;
    const float *acc = normalizedAcc;
    const float q = normalizeOperand(m_state.q);
    const float i = normalizeOperand(m_state.i);
    float result[4];

    // ===== PLAN 12.2115: FORCE THE LOST W LANE AND SEE IF THE SYMPTOMS RESOLVE. =====
    // 12.2114: vf03.w is zero in 97.7% of 300,000 matmul hits, while the uploaded qw54.w is exactly
    // 1.0 (12.2113a). 12.2113c derived that vf01..vf04 are COLUMNS and that column 3's w=1.0 is what
    // makes W' = z, hence x_screen = sx*x/z + ox -- so losing it destroys the perspective divide AND
    // the constant offset together. This forces the lane back at the instruction that consumes vf03
    // (0xA40, MADDAz.xyzw ACC,vf03,vf17z) and tests that derivation end to end.
    //
    // WARNING -- DIAGNOSTIC SHIM, NOT A FIX. It asserts a value the composition should have produced;
    // it does not repair whatever drops it, and 1.0 is the SCREEN matrix's column-3 w, which is only
    // the correct composed value if the view/world composition preserves it. If the image improves,
    // the derivation is right and the real fix is upstream; if it does not, the derivation is wrong.
    // Env-gated so the default tree is unchanged and it A/Bs against the same binary. Authorised by
    // the standing instruction to alter runtime behaviour to reach a playable state.
    {
        if (g_vupfw && m_unit == Unit::VU1)   // 12.2124: was ungated -- fired for VU0 too
        {
            static const uint32_t s_fwPc = [] {
                const char *e = std::getenv("PS2X_FORCEW_PC");
                return e ? (uint32_t)std::strtoul(e, nullptr, 16) : 0xA40u;
            }();
            if ((m_state.pc & 0x3FFFu) == s_fwPc && m_state.vf[3][3] == 0.0f)
            {
                m_state.vf[3][3] = 1.0f;
                static unsigned long long s_fwN = 0ull;
                const unsigned long long n = ++s_fwN;
                if ((n % 500000ull) == 1ull)
                {
                    std::fprintf(stderr, "[forcew] set vf03.w = 1.0 at pc 0x%X, count=%llu%c",
                                 s_fwPc, n, 10);
                    std::fflush(stderr);
                }
            }
        }
    }

    // ===== PLAN 12.2113: IS THE VIEWPORT OFFSET IN THE COMPOSED MATRIX? =====
    // 12.2111 established that the ~2050 px displacement cannot be introduced or lost downstream of
    // the FMAC: every writer of vf18 in 0x900..0xC00 is `vf18 = vf24 * Q` or the matmul, there is no
    // constant-add between the perspective divide and FTOI4, and the whole FTOI4 -> SQ -> XGKICK ->
    // GIF path is verified 32-bit clean. And the histogram mass sits at X mean 134.95 with 84% in
    // -500..+500, which is 12.2107's "qw54 never reached the FMAC" branch.
    // qw54 carries ox = oy = 2048 in the row whose w = 1.0, so after composition
    //     x_screen = sx * X/W + ox
    // and the offset lives distributed across the x-lanes of ALL FOUR rows of the composed matrix in
    // vf01..vf04. Dump those 16 floats where the matmul consumes them (pc 0xA48,
    // MADDAz/MADDw feeding vf24) together with vf17 (the source vertex), vf24 and Q.
    // TEST: the composed matrix must satisfy  vf0i.x - 2048*vf0i.w ~ sx*P[i][0]  for every i.
    {
        if (g_vupmd && m_unit == Unit::VU1)   // 12.2124: was ungated -- fired for VU0 too
        {
            const uint32_t pcNow = m_state.pc & 0x3FFFu;
            // ===== PLAN 12.2117: DUMP THE COMPOSITION AT THREE STAGES, NOT ONE. =====
            // A critic reconstructed the composed matrix and got 11/16 lanes exact, isolating TWO
            // defects: vf03.w = 0 (should be 1.36 = qw54.w scaled by the world scale, NOT 1.0 --
            // which is why 12.2115's FORCEW shim was wrong), and vf04 = the RAW world translation
            // [qw09.w, qw10.w, qw11.w, qw11.w] never multiplied by the screen matrix. The second
            // one means repairing vf03.w alone CANNOT restore the offset.
            // The composition chain is 0x0298 BAL 0xA8 -> 0x02D0 BAL 0x128 -> 0x02E0 BAL 0xA8 ->
            // 0x02F8 BAL 0x128 -> 0x0308 BAL 0x210. Sampling the three return points localises the
            // guilty stage in ONE run:
            //   0x02E0  after the first transpose  -- T(qw52-55): row3 should be [0,0,1.0,0]
            //   0x02E8  after the matmul           -- R1: w-col should be [-4380660,-579604,7.78e8,121.89]
            //   0x0310  after the second transpose -- R2: should match the predicted table
            static const uint32_t s_wantPc = [] {
                const char *e = std::getenv("PS2X_MATDUMP_PC");
                return e ? (uint32_t)std::strtoul(e, nullptr, 16) : 0xA48u;
            }();
            // ===== PLAN 12.2118: THE MATRIX IS CORRECT AT 0x0310 AND WRONG AT 0xA48. =====
            // Measured: at 0x0310 vf03 = [2785.2800, 2785.2800, -63.0819, 1.3600] -- w is EXACTLY the
            // predicted 1.36 -- and by 0xA48 it reads w = 0 with vf04 replaced by the raw world
            // translation. So the composition is CORRECT and the corruption is in the store/reload
            // round-trip: 0x0308 BAL 0x210 stores the result to qw89-92, and 0x0608-0x0638
            // (MULw.xyzw vf01..vf04, vf20..vf23, vf00w) reloads it -- with NO SQ to qw92, so vf04
            // can be arbitrarily stale. Sample the reload sites to catch it in the act.
            const bool stagePc = (pcNow == 0x02E0u || pcNow == 0x02E8u || pcNow == 0x0310u ||
                                  pcNow == 0x0608u || pcNow == 0x0618u || pcNow == 0x0628u ||
                                  pcNow == 0x0638u || pcNow == 0x0640u);
            if (pcNow == s_wantPc || stagePc)
            {
                static unsigned long long s_hit = 0ull;
                static unsigned long long s_stageHit[4] = {0ull, 0ull, 0ull, 0ull};
                if (stagePc)
                {
                    const int si = (pcNow == 0x02E0u) ? 0 : (pcNow == 0x02E8u) ? 1
                                 : (pcNow == 0x0310u) ? 2 : 3;
                    const unsigned long long sh = ++s_stageHit[si];
                    if (sh <= 2ull)
                    {
                        const char *what = (si == 0) ? "after T(qw52-55)"
                                         : (si == 1) ? "after matmul R1"
                                         : (si == 2) ? "after 2nd transpose R2"
                                                     : "RELOAD SITE (qw89-92 -> vf01..vf04)";
                        std::fprintf(stderr, "%c[matstage] pc=0x%04X %s  hit=%llu%c",
                                     10, pcNow, what, sh, 10);
                        for (int r = 1; r <= 4; ++r)
                        {
                            const float *m = m_state.vf[r];
                            std::fprintf(stderr,
                                "[matstage]   vf%02d = [%16.4f %16.4f %16.4f %16.4f]%c",
                                r, (double)m[0], (double)m[1], (double)m[2], (double)m[3], 10);
                        }
                        std::fflush(stderr);
                    }
                    // NOTE: must NOT return here -- this block sits inside execUpper and an early
                    // return would skip the instruction itself and corrupt the microprogram.
                    // Fall through with the census suppressed instead.
                }
                const unsigned long long h = stagePc ? s_hit : ++s_hit;
                if (!stagePc)
                // ===== PLAN 12.2114: CENSUS vf17 OVER EVERY HIT, NOT FOUR SAMPLES. =====
                // 12.2113c observed vf17.z ~ 0 on the four sampled vertices and flagged that, if
                // representative, the ox*z term would vanish even with a corrected vf03.w. Four
                // early samples cannot establish that -- and reading a distribution off a handful
                // of prints is the error species this session has repeated five times. Accumulate
                // over EVERY hit so the claim rests on the population, and also count how often
                // vf03.w is non-zero, which is the fix's own success criterion.
                {
                    // ===== PLAN 12.2116: CENSUS ALL FOUR LANES OF THE SOURCE VERTEX. =====
                    // 12.2115 forced vf03.w to 1.0 (verified: matcensus vf03.w != 0 went 2.3% ->
                    // 99.9%, matdump shows 1.0000) and NOTHING moved -- meanArea 208,163,
                    // offscreen 99.6%, ZFAIL 84.4%, all baseline. So the w lane was not the
                    // mechanism, and 12.2114's second suspect is promoted: the SOURCE VERTEX.
                    // The sampled vf17 reads [128.2611, 0.0001, -0.0000, 0.0000] -- y, z AND w all
                    // ~0, i.e. only x is populated, which is not a plausible 3D vertex. Census all
                    // four lanes over every hit rather than reading four prints.
                    static double s_lMin[4] = {1e30,1e30,1e30,1e30}, s_lMax[4] = {-1e30,-1e30,-1e30,-1e30};
                    static double s_lAbs[4] = {0.0,0.0,0.0,0.0};
                    static unsigned long long s_lN[4] = {0ull,0ull,0ull,0ull};
                    static unsigned long long s_lZero[4] = {0ull,0ull,0ull,0ull};
                    for (int L = 0; L < 4; ++L)
                    {
                        const double vv = (double)m_state.vf[17][L];
                        if (!(vv > -1.0e9 && vv < 1.0e9)) continue;
                        if (vv < s_lMin[L]) s_lMin[L] = vv;
                        if (vv > s_lMax[L]) s_lMax[L] = vv;
                        s_lAbs[L] += (vv < 0.0 ? -vv : vv); ++s_lN[L];
                        if (vv > -0.5 && vv < 0.5) ++s_lZero[L];
                    }
                    static double s_zMin = 1e30, s_zMax = -1e30, s_zSum = 0.0, s_zAbsSum = 0.0;
                    static unsigned long long s_zN = 0ull, s_zNearZero = 0ull, s_w3NonZero = 0ull;
                    const double vz = (double)m_state.vf[17][2];
                    if (vz > -1.0e9 && vz < 1.0e9)
                    {
                        if (vz < s_zMin) s_zMin = vz;
                        if (vz > s_zMax) s_zMax = vz;
                        s_zSum += vz; s_zAbsSum += (vz < 0.0 ? -vz : vz); ++s_zN;
                        if (vz > -0.5 && vz < 0.5) ++s_zNearZero;
                    }
                    if (m_state.vf[3][3] != 0.0f) ++s_w3NonZero;
                    if ((h % 100000ull) == 0ull)
                    {
                        std::fprintf(stderr,
                            "%c[matcensus] hits=%llu | vf17.z n=%llu min=%.3f mean=%.3f meanAbs=%.3f max=%.3f"
                            " |z|<0.5 : %llu (%.1f%%) | vf03.w != 0 : %llu (%.1f%%)%c",
                            10, h, s_zN, s_zMin, s_zN ? s_zSum/(double)s_zN : 0.0,
                            s_zN ? s_zAbsSum/(double)s_zN : 0.0, s_zMax,
                            s_zNearZero, s_zN ? 100.0*(double)s_zNearZero/(double)s_zN : 0.0,
                            s_w3NonZero, h ? 100.0*(double)s_w3NonZero/(double)h : 0.0, 10);
                        {
                            static const char *kL[4] = {"x","y","z","w"};
                            std::fprintf(stderr, "[matcensus] vf17 lanes:");
                            for (int L = 0; L < 4; ++L)
                                std::fprintf(stderr, "  %s[min=%.2f meanAbs=%.2f max=%.2f |v|<0.5:%.1f%%]",
                                             kL[L], s_lMin[L],
                                             s_lN[L] ? s_lAbs[L]/(double)s_lN[L] : 0.0, s_lMax[L],
                                             s_lN[L] ? 100.0*(double)s_lZero[L]/(double)s_lN[L] : 0.0);
                            std::fprintf(stderr, "%c", 10);
                        }
                        std::fflush(stderr);
                    }
                }
                if (!stagePc && (h <= 3ull || (h % 200000ull) == 0ull))
                {
                    std::fprintf(stderr, "%c[matdump] pc=0x%X hit=%llu  composed matrix vf01..vf04:%c",
                                 10, pcNow, h, 10);
                    for (int r = 1; r <= 4; ++r)
                    {
                        const float *m = m_state.vf[r];
                        // x - 2048*w is what the x-lane should reduce to if the offset IS folded in
                        std::fprintf(stderr,
                            "[matdump]   vf%02d = [%14.4f %14.4f %14.4f %14.4f]  x-2048*w = %14.4f%c",
                            r, (double)m[0], (double)m[1], (double)m[2], (double)m[3],
                            (double)(m[0] - 2048.0 * m[3]), 10);
                    }
                    const float *v17 = m_state.vf[17];
                    const float *v24 = m_state.vf[24];
                    std::fprintf(stderr,
                        "[matdump]   vf17(src) = [%12.4f %12.4f %12.4f %12.4f]%c",
                        (double)v17[0], (double)v17[1], (double)v17[2], (double)v17[3], 10);
                    std::fprintf(stderr,
                        "[matdump]   vf24(acc) = [%12.4f %12.4f %12.4f %12.4f]  Q=%.6f%c",
                        (double)v24[0], (double)v24[1], (double)v24[2], (double)v24[3],
                        (double)m_state.q, 10);
                    // The decisive line: does ANY row's x-lane carry a 2048*w term?
                    double maxOff = 0.0;
                    for (int r = 1; r <= 4; ++r)
                    {
                        const float *m = m_state.vf[r];
                        const double off = std::fabs(2048.0 * (double)m[3]);
                        if (off > maxOff) maxOff = off;
                    }
                    std::fprintf(stderr, "[matdump]   max |2048*w| across rows = %.4f%s%c",
                                 maxOff,
                                 (maxOff > 1.0)
                                     ? "   <== w-column is non-zero: the ox term CAN be carried"
                                     : "   <== w-column ~0: the ox*col_w term CANNOT be present",
                                 10);
                    std::fflush(stderr);
                }
            }
        }
    }

    // Upper opcode decoding (bits 5:0 of upper word)
    switch (op)
    {
    case 0x00:
    case 0x01:
    case 0x02:
    case 0x03: // ADDbc
    {
        float bc = broadcast(vt, op & 3);
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] + bc;
        applyFmacDest(vd, result, dest);
        return;
    }
    case 0x04:
    case 0x05:
    case 0x06:
    case 0x07: // SUBbc
    {
        float bc = broadcast(vt, op & 3);
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] - bc;
        applyFmacDest(vd, result, dest);
        return;
    }
    case 0x08:
    case 0x09:
    case 0x0A:
    case 0x0B: // MADDbc
    {
        float bc = broadcast(vt, op & 3);
        for (int c = 0; c < 4; c++)
            result[c] = acc[c] + vs[c] * bc;
        applyFmacDest(vd, result, dest);
        return;
    }
    case 0x0C:
    case 0x0D:
    case 0x0E:
    case 0x0F: // MSUBbc
    {
        float bc = broadcast(vt, op & 3);
        for (int c = 0; c < 4; c++)
            result[c] = acc[c] - vs[c] * bc;
        applyFmacDest(vd, result, dest);
        return;
    }
    case 0x10:
    case 0x11:
    case 0x12:
    case 0x13: // MAXbc
    {
        float bc = broadcast(vt, op & 3);
        for (int c = 0; c < 4; c++)
            result[c] = (vs[c] > bc) ? vs[c] : bc;
        applyDest(vd, result, dest);
        return;
    }
    case 0x14:
    case 0x15:
    case 0x16:
    case 0x17: // MINIbc
    {
        float bc = broadcast(vt, op & 3);
        for (int c = 0; c < 4; c++)
            result[c] = (vs[c] < bc) ? vs[c] : bc;
        applyDest(vd, result, dest);
        return;
    }
    case 0x18:
    case 0x19:
    case 0x1A:
    case 0x1B: // MULbc
    {
        float bc = broadcast(vt, op & 3);
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] * bc;
        applyFmacDest(vd, result, dest);
        return;
    }
    case 0x1C: // MULq
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] * q;
        // S12.1553: WHAT VALUE DOES Q CARRY WHERE IT SCALES THE MATRIX?
        // S12.1552 traced the clip-matrix column back to vf1, and vf1.x is scaled here by
        // `MULq vf1, vf1, Q` at pc 0x01C8 under gen 10. S12.1535 varied Q LATENCY and found it
        // changes nothing -- but it never inspected Q CONTENT, and the audit verified DIV as an
        // instruction, not the operands it receives at runtime. Log Q and the lane it scales.
        {
            if (g_vupqp)
            {
                static unsigned long long s_all = 0ull, s_hit = 0ull;
                ++s_all;
                if ((long)m_cachedCodeGeneration == 10L && (m_state.pc & 0xFFFFu) == 0x01C8u)
                {
                    ++s_hit;
                    if (s_hit <= 8ull || (s_hit % 500ull) == 0ull)
                        std::fprintf(stderr,
                                     "\n[qprobe] allMULq=%llu **at0x1C8=%llu** | **Q=%.6f**"
                                     " vf%u.x %.6f -> %.6f  dest=0x%X\n",
                                     s_all, s_hit, (double)q, (unsigned)fd,
                                     (double)vs[0], (double)result[0], (unsigned)dest);
                }
                if ((s_all % 2000000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[qprobe] allMULq=%llu at0x1C8=%llu\n", s_all, s_hit);
                    std::fflush(stderr);
                }
            }
        }
        applyFmacDest(vd, result, dest);
        return;
    case 0x1D: // MAXi
        for (int c = 0; c < 4; c++)
            result[c] = (vs[c] > i) ? vs[c] : i;
        applyDest(vd, result, dest);
        return;
    case 0x1E: // MULi
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] * i;
        applyFmacDest(vd, result, dest);
        return;
    case 0x1F: // MINIi
        for (int c = 0; c < 4; c++)
            result[c] = (vs[c] < i) ? vs[c] : i;
        applyDest(vd, result, dest);
        return;
    case 0x20: // ADDq
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] + q;
        applyFmacDest(vd, result, dest);
        return;
    case 0x21: // MADDq
        for (int c = 0; c < 4; c++)
            result[c] = acc[c] + vs[c] * q;
        applyFmacDest(vd, result, dest);
        return;
    case 0x22: // ADDi
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] + i;
        applyFmacDest(vd, result, dest);
        return;
    case 0x23: // MADDi
        for (int c = 0; c < 4; c++)
            result[c] = acc[c] + vs[c] * i;
        applyFmacDest(vd, result, dest);
        return;
    case 0x24: // SUBq
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] - q;
        applyFmacDest(vd, result, dest);
        return;
    case 0x25: // MSUBq
        for (int c = 0; c < 4; c++)
            result[c] = acc[c] - vs[c] * q;
        applyFmacDest(vd, result, dest);
        return;
    case 0x26: // SUBi
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] - i;
        applyFmacDest(vd, result, dest);
        return;
    case 0x27: // MSUBi
        for (int c = 0; c < 4; c++)
            result[c] = acc[c] - vs[c] * i;
        applyFmacDest(vd, result, dest);
        return;
    case 0x28: // ADD
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] + vt[c];
        applyFmacDest(vd, result, dest);
        return;
    case 0x29: // MADD
        for (int c = 0; c < 4; c++)
            result[c] = acc[c] + vs[c] * vt[c];
        applyFmacDest(vd, result, dest);
        return;
    case 0x2A: // MUL
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] * vt[c];
        applyFmacDest(vd, result, dest);
        return;
    case 0x2B: // MAX
        for (int c = 0; c < 4; c++)
            result[c] = (vs[c] > vt[c]) ? vs[c] : vt[c];
        applyDest(vd, result, dest);
        return;
    case 0x2C: // SUB
        for (int c = 0; c < 4; c++)
            result[c] = vs[c] - vt[c];
        applyFmacDest(vd, result, dest);
        return;
    case 0x2D: // MSUB
        for (int c = 0; c < 4; c++)
            result[c] = acc[c] - vs[c] * vt[c];
        applyFmacDest(vd, result, dest);
        return;
    case 0x2E: // OPMSUB
        result[0] = acc[0] - vs[1] * vt[2];
        result[1] = acc[1] - vs[2] * vt[0];
        result[2] = acc[2] - vs[0] * vt[1];
        result[3] = 0.0f;
        applyFmacDest(vd, result, dest);
        return;
    case 0x2F: // MINI
        for (int c = 0; c < 4; c++)
            result[c] = (vs[c] < vt[c]) ? vs[c] : vt[c];
        applyDest(vd, result, dest);
        return;

    // Upper special group (low op 0x3C..0x3F).
    // Like lower1 special, the real selector is not just bits 5:0.  Dobie decodes:
    //   op = (instr & 0x3) | ((instr >> 4) & 0x7C)
    // Several instructions in this group also use FT as the destination, not FD.
    case 0x3C:
    case 0x3D:
    case 0x3E:
    case 0x3F:
    {
        const uint8_t specialOp = static_cast<uint8_t>((instr & 0x3u) | ((instr >> 4) & 0x7Cu));
        float *vtDest = m_state.vf[ft];

        switch (specialOp)
        {
        case 0x00:
        case 0x01:
        case 0x02:
        case 0x03: // ADDAbc
        {
            float bc = broadcast(vt, specialOp & 3);
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] + bc;
            applyFmacDestAcc(result, dest);
            return;
        }
        case 0x04:
        case 0x05:
        case 0x06:
        case 0x07: // SUBAbc
        {
            float bc = broadcast(vt, specialOp & 3);
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] - bc;
            applyFmacDestAcc(result, dest);
            return;
        }
        case 0x08:
        case 0x09:
        case 0x0A:
        case 0x0B: // MADDAbc
        {
            float bc = broadcast(vt, specialOp & 3);
            for (int c = 0; c < 4; c++)
                result[c] = acc[c] + vs[c] * bc;
            applyFmacDestAcc(result, dest);
            return;
        }
        case 0x0C:
        case 0x0D:
        case 0x0E:
        case 0x0F: // MSUBAbc
        {
            float bc = broadcast(vt, specialOp & 3);
            for (int c = 0; c < 4; c++)
                result[c] = acc[c] - vs[c] * bc;
            applyFmacDestAcc(result, dest);
            return;
        }
        case 0x10: // ITOF0
            for (int c = 0; c < 4; c++)
            {
                int32_t iv;
                std::memcpy(&iv, &m_state.vf[fs][c], 4);
                result[c] = static_cast<float>(iv);
            }
            applyDest(vtDest, result, dest);
            return;
        case 0x11: // ITOF4
            for (int c = 0; c < 4; c++)
            {
                int32_t iv;
                std::memcpy(&iv, &m_state.vf[fs][c], 4);
                result[c] = static_cast<float>(iv) / 16.0f;
            }
            applyDest(vtDest, result, dest);
            return;
        case 0x12: // ITOF12
            for (int c = 0; c < 4; c++)
            {
                int32_t iv;
                std::memcpy(&iv, &m_state.vf[fs][c], 4);
                result[c] = static_cast<float>(iv) / 4096.0f;
            }
            applyDest(vtDest, result, dest);
            return;
        case 0x13: // ITOF15
            for (int c = 0; c < 4; c++)
            {
                int32_t iv;
                std::memcpy(&iv, &m_state.vf[fs][c], 4);
                result[c] = static_cast<float>(iv) / 32768.0f;
            }
            applyDest(vtDest, result, dest);
            return;
        case 0x14: // FTOI0
            for (int c = 0; c < 4; c++)
            {
                int32_t iv = vuFloatToInt(vs[c], 1.0f);
                std::memcpy(&result[c], &iv, 4);
            }
            applyDest(vtDest, result, dest);
            return;
        case 0x15: // FTOI4
            for (int c = 0; c < 4; c++)
            {
                int32_t iv = vuFloatToInt(vs[c], 16.0f);
                std::memcpy(&result[c], &iv, 4);
                // S12.1514: WHICH INSTRUCTION MAKES THE ADC CONSTANT? The vertex W word is one of
                // FTOI4(255)=0x0FF0 (draw), FTOI4(2303)=0x8FF0 (mask) or FTOI4(-1793)=0xFFFF8FF0
                // (also mask -- bit 15 set). 2303 = 255+2048 and -1793 = 255-2048, and 2048*16 is
                // exactly the ADC bit. Catch the conversion that produces them and name the pc, so
                // the microcode that chooses +2048 / -2048 / 0 can be disassembled directly.
                // S12.1514b: RULE (cmxli), AGAIN. The first version printed only on a match, so
                // "FTOI4 never runs" and "FTOI4 runs but never makes this value" were both silence.
                // Count EVERY FTOI4 lane unconditionally; match on ANY lane, both constants.
                {
                    static const bool s_on = [] {
                        const char *e = std::getenv("PS2X_FTOIPC");
                        return e != nullptr && e[0] != '0';
                    }();
                    if (s_on)
                    {
                        static unsigned long long s_lanes = 0ull, s_mask = 0ull, s_draw = 0ull;
                        static uint32_t s_pc[8] = {0u}; static unsigned long long s_cnt[8] = {0ull};
                        static int s_lane[8] = {0};
                        // ===== PLAN 12.2108: WHERE IS THE 2048 LOST? =====
                        // 12.2107: every VU1 vertex reaches the GS short by exactly 0x8000 raw =
                        // 2048.0 px while EE sprites are correct, and 2048 is the guest's own
                        // viewport constant (12.1984: qw54 = [+2048 +2048 -56.2744 +1.0]).
                        // Two candidates remain, distinguished by ONE number -- the float FTOI4
                        // converts on the X/Y lanes (FTOI4 scales by 16, so this float IS the pixel):
                        //   ~1760..2336 => the offset SURVIVES the transform and is lost afterwards
                        //                  in the integer / store / XGKICK / GIF path.
                        //   ~-288..+288 => qw54 never reaches the FMAC; the bug is the VU1 matmul.
                        static double s_xyMin[2] = {1e30, 1e30}, s_xyMax[2] = {-1e30, -1e30};
                        static double s_xySum[2] = {0.0, 0.0};
                        static unsigned long long s_xyN[2] = {0ull, 0ull};
                        static unsigned long long s_xyHist[7] = {0ull,0ull,0ull,0ull,0ull,0ull,0ull};
                        static unsigned long long s_xyMidN = 0ull; static double s_xyMidSum = 0.0;
                        static uint32_t s_xyMidPc = 0u;
                        // 12.2108a: SCOPE THIS TO THE VERTEX-PACKING FTOI4 ONLY.
                        // The first cut averaged lanes 0/1 of EVERY FTOI4, but FTOI4 runs on
                        // arbitrary data and the min/max came back as +-FLT_MAX (3.4e38), making the
                        // mean meaningless and its verdict worthless. The vertex conversion is
                        // identifiable: its W lane produces the ADC constant 0x0FF0 (draw) or
                        // 0x8FF0 (mask). Record X and Y from the SAME vector, only when the W lane
                        // says this is a vertex -- and reject non-finite / absurd values outright.
                        // 12.2108b: SCOPING BY THE W-LANE CONSTANT WAS ALSO WRONG. At pc 0x9F8
                        // (38,539 of 38,692 matches) the vertex FTOI4's lanes 0/1 are IDENTICALLY
                        // ZERO -- that instruction packs only the ADC/W value, and the coordinates
                        // are converted by some other FTOI4. So stop guessing which instruction
                        // carries XY and HISTOGRAM every finite FTOI4 lane-0/1 value by magnitude.
                        // The question is only ever "do values in 1760..2336 exist?" -- if the
                        // 1500-2500 bucket is populated the offset survives the transform and is
                        // lost downstream; if the mass sits in -500..500 the qw54 row never reached
                        // the FMAC. Also key the busiest bucket by pc so the instruction is named.
                        if (c == 0 || c == 1)
                        {
                            const double vv = (double)vs[c];
                            if (vv > -1.0e6 && vv < 1.0e6)
                            {
                                const int b = (vv < -500.0) ? 0 : (vv < 0.0) ? 1 : (vv < 500.0) ? 2
                                            : (vv < 1500.0) ? 3 : (vv < 2500.0) ? 4
                                            : (vv < 4096.0) ? 5 : 6;
                                ++s_xyHist[b];
                                if (b == 4)
                                {
                                    ++s_xyMidN;
                                    s_xyMidSum += vv;
                                    if (s_xyMidPc == 0u) s_xyMidPc = m_state.pc;
                                }
                                if (vv < s_xyMin[c]) s_xyMin[c] = vv;
                                if (vv > s_xyMax[c]) s_xyMax[c] = vv;
                                s_xySum[c] += vv; ++s_xyN[c];
                            }
                        }
                        ++s_lanes;
                        const uint32_t lo16 = (uint32_t)(iv & 0xFFFF);
                        if (lo16 == 0x8FF0u || lo16 == 0x0FF0u)
                        {
                            if (lo16 == 0x8FF0u) ++s_mask; else ++s_draw;
                            const uint32_t pc = m_state.pc;
                            unsigned slot = 8u;
                            for (unsigned i = 0u; i < 8u; ++i)
                                if (s_cnt[i] != 0ull && s_pc[i] == pc && s_lane[i] == c) { slot = i; break; }
                            if (slot == 8u)
                                for (unsigned i = 0u; i < 8u; ++i)
                                    if (s_cnt[i] == 0ull) { s_pc[i] = pc; s_lane[i] = c; slot = i; break; }
                            if (slot < 8u) ++s_cnt[slot];
                        }
                        if (s_lanes <= 4ull || (s_lanes % 400000ull) == 0ull)
                        {
                            std::fprintf(stderr,
                                         "\n[ftoipc] **ftoi4Lanes=%llu** mask(0x8FF0)=%llu draw(0x0FF0)=%llu"
                                         " lastSrc=%.4f | pc:lane =",
                                         s_lanes, s_mask, s_draw, (double)vs[c]);
                            for (unsigned i = 0u; i < 8u; ++i)
                                if (s_cnt[i] != 0ull)
                                    std::fprintf(stderr, " 0x%X:%d=%llu", s_pc[i], s_lane[i], s_cnt[i]);
                            std::fprintf(stderr, "\n");
                            std::fprintf(stderr,
                                "[ftoixy] X n=%llu min=%.2f mean=%.2f max=%.2f | Y n=%llu min=%.2f mean=%.2f max=%.2f%s",
                                s_xyN[0], s_xyMin[0], s_xyN[0] ? s_xySum[0]/(double)s_xyN[0] : 0.0, s_xyMax[0],
                                s_xyN[1], s_xyMin[1], s_xyN[1] ? s_xySum[1]/(double)s_xyN[1] : 0.0, s_xyMax[1],
                                (s_xyHist[4] > 1000ull)
                                    ? "   <== 1500-2500 POPULATED: offset survives, lost DOWNSTREAM"
                                    : "   <== 1500-2500 EMPTY: qw54 never reached the FMAC");
                            std::fprintf(stderr, "%c", 10);
                            std::fprintf(stderr,
                                "[ftoixy] hist <-500=%llu -500..0=%llu 0..500=%llu 500..1500=%llu"
                                " 1500..2500=%llu 2500..4096=%llu >4096=%llu | midN=%llu midMean=%.2f midPc=0x%X%c",
                                s_xyHist[0], s_xyHist[1], s_xyHist[2], s_xyHist[3], s_xyHist[4],
                                s_xyHist[5], s_xyHist[6], s_xyMidN,
                                s_xyMidN ? s_xyMidSum/(double)s_xyMidN : 0.0, s_xyMidPc, 10);
                            std::fflush(stderr);
                        }
                    }
                }
            }
            applyDest(vtDest, result, dest);
            return;
        case 0x16: // FTOI12
            for (int c = 0; c < 4; c++)
            {
                int32_t iv = vuFloatToInt(vs[c], 4096.0f);
                std::memcpy(&result[c], &iv, 4);
            }
            applyDest(vtDest, result, dest);
            return;
        case 0x17: // FTOI15
            for (int c = 0; c < 4; c++)
            {
                int32_t iv = vuFloatToInt(vs[c], 32768.0f);
                std::memcpy(&result[c], &iv, 4);
            }
            applyDest(vtDest, result, dest);
            return;
        case 0x18:
        case 0x19:
        case 0x1A:
        case 0x1B: // MULAbc
        {
            float bc = broadcast(vt, specialOp & 3);
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] * bc;
            applyFmacDestAcc(result, dest);
            return;
        }
        case 0x1C: // MULAq
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] * q;
            applyFmacDestAcc(result, dest);
            return;
        case 0x1D: // ABS
            for (int c = 0; c < 4; c++)
                result[c] = std::fabs(vs[c]);
            applyDest(vtDest, result, dest);
            return;
        case 0x1E: // MULAi
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] * i;
            applyFmacDestAcc(result, dest);
            return;
        case 0x1F: // CLIP
        {
            uint32_t wBits = 0u;
            std::memcpy(&wBits, &m_state.vf[ft][3], sizeof(wBits));
            const int32_t limit = (wBits & 0x7F800000u) != 0u ? static_cast<int32_t>(wBits & 0x7FFFFFFFu) : 0x007FFFFF;
            // S12.1544: VU1 DATA MEMORY, DUMPED TWICE, WITH ITS OWN COUNTER AND NO INHERITED GATE.
            // S12.1542 and S12.1543 both failed because the dump was nested inside another probe's
            // `if` (first the first-CLIP block, then the microcode block) and inherited its condition.
            // This version is a direct child of `case 0x1F:` and counts for itself, so no other gate can
            // reach it. Purpose: diff pass 0 against pass 1 to separate the STATIC projection constants
            // (verified byte-identical to hardware, S12.1532) from the PER-FRAME camera/model rows,
            // which are written by the recompiled EE code and have never been examined (S12.1541).
            {
                // S12.1545: SAMPLE TWICE WITHIN ONE MICROPROGRAM. S12.1544 sampled at gen=10 and gen=730,
                // and a different program lays out VU data memory differently, so that diff could not
                // separate per-frame rows from static ones. Count CLIPs *within the target generation* and
                // take both passes inside its lifetime. The generation-local total is also reported, so its
                // lifetime is measured rather than assumed (rule cmxli).
                static unsigned long long s_vdN = 0ull;      // CLIPs under the target generation
                static unsigned long long s_vdOther = 0ull;  // CLIPs under any other generation
                static const long s_vdGen = [] {
                    const char *e = std::getenv("PS2X_VUDATA_GEN");
                    return e != nullptr ? std::strtol(e, nullptr, 10) : 10L;
                }();
                static const unsigned long long s_vdAt = [] {
                    const char *e = std::getenv("PS2X_VUDATA_AT");
                    return e != nullptr ? std::strtoull(e, nullptr, 10) : 2000ull;
                }();
                // S12.1568: THE GENERATION NUMBER DRIFTS BETWEEN RUNS (983 and 1192 measured on two runs of
                // the same boot), so a hard-coded target cannot address the live program. PS2X_VUDATA_GEN=-1
                // LOCKS ONTO whatever generation is executing after a warm-up of PS2X_VUDATA_WARM clips
                // (default 300000, i.e. well past gen 10 s 472), and reports which one it locked.
                static long s_lockedGen = -1L;
                static unsigned long long s_warmSeen = 0ull;
                static const unsigned long long s_warm = [] {
                    const char *e = std::getenv("PS2X_VUDATA_WARM");
                    return e != nullptr ? std::strtoull(e, nullptr, 10) : 300000ull;
                }();
                if (s_vdGen < 0L)
                {
                    ++s_warmSeen;
                    if (s_lockedGen < 0L && s_warmSeen >= s_warm)
                    {
                        s_lockedGen = (long)m_cachedCodeGeneration;
                        std::fprintf(stderr, "\n[genlock] **LOCKED onto generation %ld** after %llu clips\n",
                                     s_lockedGen, s_warmSeen);
                        std::fflush(stderr);
                    }
                }
                const long s_effGen = (s_vdGen < 0L) ? s_lockedGen : s_vdGen;
                const bool genMatch = (s_effGen >= 0L) && ((long)m_cachedCodeGeneration == s_effGen);
                unsigned long long k = ~0ull;
                if (genMatch) k = s_vdN++; else ++s_vdOther;
                // S12.1568: THE PRINT WAS GATED ON genMatch, SO IT COULD NEVER REPORT THE OTHER-GENERATION
                // COUNT ONCE THE TARGET GENERATION STOPPED RUNNING. That is how "otherGens=0" was read as
                // "every clip is gen 10" when [clipin] counted 1.25M clips in the same run. Print on the
                // UNCONDITIONAL total, and name the generation actually executing (rules cmxli, mLi).
                static unsigned long long s_vdAll = 0ull;
                static unsigned long long s_genHist[64] = {};
                ++s_vdAll;
                {
                    const unsigned long long g = (unsigned long long)m_cachedCodeGeneration;
                    if (g < 64ull) ++s_genHist[g]; else ++s_genHist[63];
                }
                if (g_vupvd && (s_vdAll % 200000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[gencensus] totalCLIPs=%llu | target gen%ld=%llu otherGens=%llu | curGen=%llu\n",
                                 s_vdAll, s_vdGen, s_vdN, s_vdOther,
                                 (unsigned long long)m_cachedCodeGeneration);
                    std::fprintf(stderr, "[gencensus] clips by generation:");
                    for (unsigned g = 0u; g < 64u; ++g)
                        if (s_genHist[g] != 0ull)
                            std::fprintf(stderr, " gen%u=%llu", g, s_genHist[g]);
                    std::fprintf(stderr, "\n");
                    std::fflush(stderr);
                }
                if (g_vupvd && genMatch && (k == 0ull || k == s_vdAt) &&
                    m_activeVuData != nullptr && m_activeVuDataSize >= 128u * 16u)
                {
                    const unsigned long long pass = (k == 0ull) ? 0ull : 1ull;
                    // S12.1557: coverage over the WHOLE 16 KB, plus the double-buffer state.
        {
            uint32_t nz = 0u, hi = 0u;
            for (uint32_t q = 0u; q < 1024u && q * 16u + 16u <= m_activeVuDataSize; ++q)
            {
                uint32_t b[4];
                std::memcpy(b, m_activeVuData + q * 16u, sizeof(b));
                if ((b[0] | b[1] | b[2] | b[3]) != 0u) { ++nz; hi = q; }
            }
            std::fprintf(stderr,
                         "\n[vucover] nonZeroQwords=%u highestNonZero=%u of %u | top=%u itop=%u\n",
                         nz, hi, (unsigned)(m_activeVuDataSize / 16u), m_state.top, m_state.itop);
        }
        std::fprintf(stderr, "\n[vudata2] **pass=%llu** clipCount=%llu gen=%llu\n",
                                 pass, k, (unsigned long long)m_cachedCodeGeneration);
                    for (uint32_t q = 0u; q < 1024u && q * 16u + 16u <= m_activeVuDataSize; ++q)
                    {
                        uint32_t b[4];
                        std::memcpy(b, m_activeVuData + q * 16u, sizeof(b));
                        if ((b[0] | b[1] | b[2] | b[3]) == 0u) continue;
            if (q >= 128u && (q % 8u) != 0u) continue;   // S12.1557: thin the high region
                        float f[4];
                        std::memcpy(f, m_activeVuData + q * 16u, sizeof(f));
                        std::fprintf(stderr,
                                     "[vudata2] P%llu qw%03u raw %08X %08X %08X %08X  (%.4f, %.4f, %.4f, %.4f)\n",
                                     pass, q, b[0], b[1], b[2], b[3],
                                     (double)f[0], (double)f[1], (double)f[2], (double)f[3]);
                    }
                    std::fflush(stderr);
                }
            }
            // S12.1519: WHAT DOES THE TRANSFORM HAND TO CLIP? The clip register is NOT saturated
            // (0x00002A, 0x000A8A, 0x204204 -- structured and varying; clip==0 only 150 times in
            // 200,000 W-lane stores), so FCAND answers honestly and the vertices really do fall
            // outside the frustum. That moves the defect upstream, to the transform that produced
            // these clip-space coordinates. Print them. Unconditional counter first (rule cmxli).
            {
                if (g_vupclipIn)
                {
                    static unsigned long long s_n = 0ull, s_wNeg = 0ull, s_wTiny = 0ull, s_wHuge = 0ull;
                    static unsigned long long s_inside = 0ull;
                    float wv = 0.0f, cx = 0.0f, cy = 0.0f, cz = 0.0f;
                    std::memcpy(&wv, &m_state.vf[ft][3], sizeof(wv));
                    std::memcpy(&cx, &m_state.vf[fs][0], sizeof(cx));
                    std::memcpy(&cy, &m_state.vf[fs][1], sizeof(cy));
                    std::memcpy(&cz, &m_state.vf[fs][2], sizeof(cz));
                    const float aw = (wv < 0.0f) ? -wv : wv;
                    if (wv < 0.0f) ++s_wNeg;
                    if (aw < 1e-6f) ++s_wTiny;
                    if (aw > 1e6f) ++s_wHuge;
                    if (cx <= aw && cx >= -aw && cy <= aw && cy >= -aw) ++s_inside;
                    // S12.1520: ONE-SHOT REGISTER-FILE DUMP AT CLIP. S12.1518 found clip-space x frozen at
            // -2264.1562 across vertices whose y and z both vary. For x' = m00*x + m10*y + m20*z + m30*w
            // that means row 0 of the transform is zero except its translation term. Print every VF
            // register as floats once, so the matrix rows can be read directly and the dead one named.
            if (s_n == 0ull || s_n == 50000ull || s_n == 600000ull)   // S12.1570: a LATE sample too -- [vudata]
            {
                std::fprintf(stderr, "\n[vfdump] at first CLIP: **gen=%llu** fs=%u ft=%u  pc=0x%X\n",
                             (unsigned long long)m_cachedCodeGeneration, (unsigned)fs, (unsigned)ft, m_state.pc);
                for (unsigned r = 0u; r < 32u; ++r)
                {
                    float f[4];
                    std::memcpy(f, &m_state.vf[r][0], sizeof(f));
                    std::fprintf(stderr, "[vfdump] VF%02u = (%14.4f, %14.4f, %14.4f, %14.4f)\n",
                                 r, (double)f[0], (double)f[1], (double)f[2], (double)f[3]);
                }
                for (unsigned r = 0u; r < 16u; r += 8u)
                    std::fprintf(stderr, "[vfdump] VI%02u..%02u = %5d %5d %5d %5d %5d %5d %5d %5d\n",
                                 r, r + 7u,
                                 (int)(int16_t)m_state.vi[r+0], (int)(int16_t)m_state.vi[r+1],
                                 (int)(int16_t)m_state.vi[r+2], (int)(int16_t)m_state.vi[r+3],
                                 (int)(int16_t)m_state.vi[r+4], (int)(int16_t)m_state.vi[r+5],
                                 (int)(int16_t)m_state.vi[r+6], (int)(int16_t)m_state.vi[r+7]);

    // S12.1525: DUMP THE UNEXAMINED MICROCODE REGION 0x0000-0x0938, where vf1..vf4 and
    // vf9/vf27/vf29/vf12 -- the two transform matrices -- are established. S12.1517 dumped only
    // 0x0938-0x0AD8 (the vertex loop). S12.1524 retracted the vf3.w diagnosis, so the question is
    // now one level up: WHICH registers are the matrix, and where do their values come from.
    // S12.1570: ONE DUMP PER GENERATION, not one per run. The old gate (s_n == 0) fired on
        // the FIRST clip of the run, which is generation 10 -- the program S12.1568 showed
        // does 0.04% of the work. Dump each distinct generation once, up to 4 of them.
        static unsigned long long s_dumpedGen[4] = {~0ull, ~0ull, ~0ull, ~0ull};
        static unsigned s_dumpedN = 0u;
        bool s_newGen = false;
        {
            const unsigned long long g = (unsigned long long)m_cachedCodeGeneration;
            bool seen = false;
            for (unsigned z = 0u; z < s_dumpedN; ++z) if (s_dumpedGen[z] == g) seen = true;
            if (!seen && s_dumpedN < 4u) { s_dumpedGen[s_dumpedN++] = g; s_newGen = true; }
        }
        if (s_newGen && m_cachedVuCode != nullptr)
    {
        // S12.1527: dump the WHOLE program, not just 0x0000-0x0938. S12.1526 showed the transform
        // runs under a specific MPG generation and that a pc is meaningless without it, so the
        // useful artifact is one complete program with its generation stamped on it.
        const uint32_t hi = m_cachedCodeSize;

        std::fprintf(stderr, "\n[vcode0] **gen=%llu** dumping 0x0000..0x%X (codeSize=%u)\n",
                     (unsigned long long)m_cachedCodeGeneration, hi, m_cachedCodeSize);
        for (uint32_t a = 0u; a + 8u <= hi; a += 8u)
        {
            uint32_t w0 = 0u, w1 = 0u;
            std::memcpy(&w0, m_cachedVuCode + a, 4u);
            std::memcpy(&w1, m_cachedVuCode + a + 4u, 4u);
            if (w0 == 0u && w1 == 0u) continue;   // skip never-written code space
            std::fprintf(stderr, "[vcode0] 0x%04X  lower=0x%08X  upper=0x%08X\n", a, w0, w1);
        }
        std::fflush(stderr);
    }
                std::fflush(stderr);
            }
            if (++s_n <= 4ull || (s_n % 50000ull) == 0ull)
                    {
                        std::fprintf(stderr,
                                     "\n[clipin] clips=%llu | **wNeg=%llu wTiny=%llu wHuge=%llu insideXY=%llu**"
                                     " | now xyz=(%.4f, %.4f, %.4f) w=%.6f\n",
                                     s_n, s_wNeg, s_wTiny, s_wHuge, s_inside,
                                     (double)cx, (double)cy, (double)cz, (double)wv);
                        std::fflush(stderr);
                    }
                }
            }

            const auto exceedsClipPlane = [limit](float value, uint32_t signMask)
            {
                uint32_t bits = 0u;
                std::memcpy(&bits, &value, sizeof(bits));
                bits ^= signMask;
                int32_t orderedBits = 0;
                std::memcpy(&orderedBits, &bits, sizeof(orderedBits));
                return orderedBits > limit;
            };

            uint32_t flags = 0u;
            if (exceedsClipPlane(m_state.vf[fs][0], 0x00000000u))
                flags |= 0x01u;
            if (exceedsClipPlane(m_state.vf[fs][0], 0x80000000u))
                flags |= 0x02u;
            if (exceedsClipPlane(m_state.vf[fs][1], 0x00000000u))
                flags |= 0x04u;
            if (exceedsClipPlane(m_state.vf[fs][1], 0x80000000u))
                flags |= 0x08u;
            if (exceedsClipPlane(m_state.vf[fs][2], 0x00000000u))
                flags |= 0x10u;
            if (exceedsClipPlane(m_state.vf[fs][2], 0x80000000u))
                flags |= 0x20u;
            queueClip(flags);
            return;
        }
        case 0x20: // ADDAq
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] + q;
            applyFmacDestAcc(result, dest);
            return;
        case 0x21: // MADDAq
            for (int c = 0; c < 4; c++)
                result[c] = acc[c] + vs[c] * q;
            applyFmacDestAcc(result, dest);
            return;
        case 0x22: // ADDAi
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] + i;
            applyFmacDestAcc(result, dest);
            return;
        case 0x23: // MADDAi
            for (int c = 0; c < 4; c++)
                result[c] = acc[c] + vs[c] * i;
            applyFmacDestAcc(result, dest);
            return;
        case 0x24: // SUBAq
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] - q;
            applyFmacDestAcc(result, dest);
            return;
        case 0x25: // MSUBAq
            for (int c = 0; c < 4; c++)
                result[c] = acc[c] - vs[c] * q;
            applyFmacDestAcc(result, dest);
            return;
        case 0x26: // SUBAi
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] - i;
            applyFmacDestAcc(result, dest);
            return;
        case 0x27: // MSUBAi
            for (int c = 0; c < 4; c++)
                result[c] = acc[c] - vs[c] * i;
            applyFmacDestAcc(result, dest);
            return;
        case 0x28: // ADDA
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] + vt[c];
            applyFmacDestAcc(result, dest);
            return;
        case 0x29: // MADDA
            for (int c = 0; c < 4; c++)
                result[c] = acc[c] + vs[c] * vt[c];
            applyFmacDestAcc(result, dest);
            return;
        case 0x2A: // MULA
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] * vt[c];
            applyFmacDestAcc(result, dest);
            return;
        case 0x2C: // SUBA
            for (int c = 0; c < 4; c++)
                result[c] = vs[c] - vt[c];
            applyFmacDestAcc(result, dest);
            return;
        case 0x2D: // MSUBA
            for (int c = 0; c < 4; c++)
                result[c] = acc[c] - vs[c] * vt[c];
            applyFmacDestAcc(result, dest);
            return;
        case 0x2E: // OPMULA
            result[0] = vs[1] * vt[2];
            result[1] = vs[2] * vt[0];
            result[2] = vs[0] * vt[1];
            result[3] = 0.0f;
            applyFmacDestAcc(result, dest);
            return;
        case 0x2F:
        case 0x30: // NOP
            return;
        default:
            reportReservedInstruction(true, instr);
            return;
        }
    }

    case 0x30:
    case 0x31:
    case 0x32:
    case 0x33:
    default:
        reportReservedInstruction(true, instr);
        return;
    }
}
