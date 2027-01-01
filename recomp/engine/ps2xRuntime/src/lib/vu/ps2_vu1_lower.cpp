// ===== PLAN 12.2638: SPECIALISED MOVE =====
// 12.2637: 183 ns/pair, 76% of it inside execUpper/execLower. MOVE is 28.5% of all lower slots
// (12.2621) and its BODY is a 16-byte memcpy plus applyDest -- a few ns. Everything else is the cost
// of reaching it through execLower's nested dispatch. This is the cheapest possible test of the
// specialisation hypothesis: 1 = shadow arm only (verify), 2 = always (measure).
#include <cstdlib>
unsigned long long g_vuFastMoveHits = 0ull, g_vuLowerCalls = 0ull;
const int g_vufastops = [] {
    const char *e = std::getenv("PS2X_VUFASTOPS");
    return e == nullptr ? 2 : std::atoi(e);
}();
#include "runtime/ps2_vu1.h"
#include "runtime/gs/ps2_gif_arbiter.h"
#include "runtime/gs/gs_frontend.h"
#include "runtime/ps2_memory.h"
#include "ps2_vu1_detail.h"

#include <cmath>
#include <cstring>
#include <limits>

namespace
{
    float vuEatan(float value)
    {
        constexpr float coefficients[] = {
            0.999999344348907f,
            -0.333298563957214f,
            0.199465364217758f,
            -0.13085337519646f,
            0.096420042216778f,
            -0.055909886956215f,
            0.021861229091883f,
            -0.004054057877511f};
        constexpr float quarterPi = 0.785398185253143f;

        const float squared = value * value;
        float polynomial = coefficients[7];
        for (int index = 6; index >= 0; --index)
            polynomial = coefficients[index] + squared * polynomial;
        return quarterPi + value * polynomial;
    }

    float vuEsin(float value)
    {
        constexpr float coefficients[] = {
            1.0f,
            -0.166666567325592f,
            0.008333025500178f,
            -0.000198074136279f,
            0.000002601886990f};

        const float squared = value * value;
        float polynomial = coefficients[4];
        for (int index = 3; index >= 0; --index)
            polynomial = coefficients[index] + squared * polynomial;
        return value * polynomial;
    }

    float vuEexp(float value)
    {
        constexpr float coefficients[] = {
            0.249998688697815f,
            0.031257584691048f,
            0.002591371303424f,
            0.000171562001924f,
            0.000005430199963f,
            0.000000690600018f};

        float polynomial = coefficients[5];
        for (int index = 4; index >= 0; --index)
            polynomial = coefficients[index] + value * polynomial;
        polynomial = 1.0f + value * polynomial;
        polynomial *= polynomial;
        polynomial *= polynomial;
        return polynomial != 0.0f ? 1.0f / polynomial : std::numeric_limits<float>::max();
    }
}

// ============================================================================
// Lower instructions
// ============================================================================
void VU1Interpreter::execLowerImpl(uint32_t instr, uint8_t *vuData, uint32_t dataSize, GS &gs, PS2Memory *memory, uint32_t upperInstr)
{
    (void)upperInstr;
    if (g_vufastops) ++g_vuLowerCalls;   // 12.2638: GATED. Ungated it cost 0.73 ms (12.2236's trap).
    if (instr == 0x00000000 || instr == 0x8000033C) // NOP
        return;

    // 12.2638: MOVE fast path, bypassing the nested opHi/funct/funct2 dispatch.
    if (g_vufastops == 2 || (g_vufastops == 1 && m_diffShadow))
    {
        if (((instr >> 25) & 0x7Fu) == 0x40u && (instr & 0x3Fu) >= 0x3Cu &&
            ((uint8_t)((instr & 0x3u) | ((instr >> 4) & 0x7Cu))) == 0x30u)
        {
            const uint8_t mvT = (uint8_t)((instr >> 16) & 0x1Fu);
            const uint8_t mvS = (uint8_t)((instr >> 11) & 0x1Fu);
            const uint8_t mvD = (uint8_t)((instr >> 21) & 0xFu);
            float tmp[4];
            std::memcpy(tmp, m_state.vf[mvS], 16);
            applyDest(m_state.vf[mvT], tmp, mvD);
            ++g_vuFastMoveHits;
            return;
        }
    }

    uint8_t opHi = (instr >> 25) & 0x7F;
    const uint32_t pcMask = microAddressMask();

    // The lower instruction encoding uses bits 31:25 for the primary opcode
    switch (opHi)
    {
    case 0x00: // LQ (Load Quadword from VU data memory)
    {
        uint8_t it = FT(instr);  // VF destination
        uint8_t is = VIS(instr); // VI base
        uint8_t dest = (instr >> 21) & 0xF;
        int16_t imm = IMM11(instr);
        uint32_t addr = ((uint32_t)(int32_t)(m_state.vi[is] + imm)) * 16u;
        addr &= (dataSize - 1);
        // S12.1551: DOES THE CLIP-MATRIX COLUMN GET LOADED FROM AN ALL-ZERO QWORD?
        // S12.1550: qword 37 is all-zero in every dump, sits in the VIF-written range, and the gen-10
        // microcode does `LQ vf9, 37(vi0)` -- while vf9 is a column of the clip matrix and reads
        // (0, 0.5429, 0, 0) at the first CLIP, i.e. NOT zero. Log every LQ into vf9, with the qword
        // index, the loaded value and vf9 after, so "never executes" / "loads zero then is overwritten"
        // / "wrong address model" become three distinguishable outcomes. Unconditional counter first.
        // 12.3102: the capture was UNCONDITIONAL on every LQ -- a 16-byte memcpy feeding a
        // diagnostic (S12.1551) that is off by default. Its own comment says "Unconditional
        // counter first." Gated on the flag that gates its only reader (line 279).
        static const bool s_lq9 = [] {
                const char *e = std::getenv("PS2X_LQVF9");
                return e != nullptr && e[0] != '0';
            }();
        float preVf9[4] = {0.0f, 0.0f, 0.0f, 0.0f};
        if (s_lq9) std::memcpy(preVf9, m_state.vf[9], sizeof(preVf9));
        if (addr + 16 <= dataSize)
        {
            float tmp[4];
            std::memcpy(tmp, vuData + addr, 16);
            applyDest(m_state.vf[it], tmp, dest);
        }
        {
            // 12.3102: hoisted above the capture it gates.

            // S12.1561: FORCE THE VERTEX W LANE ON THE DOMINANT REGISTERS, ALL GENERATIONS.
        // S12.1559 measured vf15/vf16/vf17 at ~31-34k loads each; the previous attempt forced 200
        // loads (0.1% of the run) and could never have moved the metric. This block is a DIRECT CHILD
        // of the LQ handler -- no inherited gate -- and writes the register that was actually loaded.
        // DIVERGES FROM HARDWARE BY DESIGN: diagnostic, never a baseline (S12.1479).
        {
            static const bool s_fw2 = [] {
                const char *e = std::getenv("PS2X_FORCEVW2");
                return e != nullptr && e[0] != '0';
            }();
            if (s_fw2 && (it == 15u || it == 16u || it == 17u))
            {
                static unsigned long long s_seen = 0ull, s_forced2 = 0ull;
                ++s_seen;
                float w = 0.0f;
                std::memcpy(&w, &m_state.vf[it][3], sizeof(w));
                if (w != 1.0f)
                {
                    const float one = 1.0f;
                    std::memcpy(&m_state.vf[it][3], &one, sizeof(one));
                    ++s_forced2;
                }
                if ((s_seen % 20000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[forcevw2] vertexLoads=%llu **forced=%llu**\n",
                                 s_seen, s_forced2);
                    std::fflush(stderr);
                }
            }
        }
        // S12.1560: WHICH REGISTER ACTUALLY CARRIES THE BULK OF THE VERTICES?
        // S12.1559 showed the vf17 path is ~200 loads against ~200,000 CLIPs -- a tiny subset, so
        // S12.1558 described one minor path as "the vertex loads". Histogram EVERY LQ by destination
        // register, with the w-lane distribution per register, across ALL generations. The register
        // with the dominant count is the real vertex operand.
        {
            static const bool s_lh = [] {
                const char *e = std::getenv("PS2X_LQHIST");
                return e != nullptr && e[0] != '0';
            }();
            if (s_lh)
            {
                static unsigned long long s_cnt[32] = {0ull};
                static unsigned long long s_w1[32] = {0ull}, s_w0[32] = {0ull}, s_wo[32] = {0ull};
                static unsigned long long s_tot = 0ull;
                float vv[4] = {0.0f, 0.0f, 0.0f, 0.0f};
                if (addr + 16u <= dataSize) std::memcpy(vv, vuData + addr, sizeof(vv));
                ++s_cnt[it & 31u];
                if (vv[3] == 1.0f) ++s_w1[it & 31u];
                else if (vv[3] == 0.0f) ++s_w0[it & 31u];
                else ++s_wo[it & 31u];
                if ((++s_tot % 200000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[lqhist] totalLQ=%llu | reg: count (w1/w0/other)\n", s_tot);
                    for (unsigned r = 0u; r < 32u; ++r)
                        if (s_cnt[r] != 0ull)
                            std::fprintf(stderr, "  vf%02u = %llu (%llu/%llu/%llu)\n",
                                         r, s_cnt[r], s_w1[r], s_w0[r], s_wo[r]);
                    std::fflush(stderr);
                }
            }
        }
        // S12.1558: THE VERTEX OPERAND AND ITS TOP BINDING.
        // S12.1557: vi14 = VIF1 TOP (XTOP at the entry points), and the vertex is loaded TOP-relative
        // at "LQ vf17 <- MEM[vi13+3]" -- the ONLY address-bound operand of the CLIP expression.
        // S12.1520 already showed VF17 = (248.2611, 0.0001, -0.0000, **0.0000**) at the first CLIP:
        // a model-space position normally carries w = 1.0 so the matrix translation column applies.
        // Histogram vf17.w on every load, with the effective qword and the buffer state beside it.
        {
            static const bool s_vtx = [] {
                const char *e = std::getenv("PS2X_VTX");
                return e != nullptr && e[0] != '0';
            }();
            if (s_vtx && it == 17u && (long)m_cachedCodeGeneration == 10L)
            {
                static unsigned long long s_n = 0ull, s_w1 = 0ull, s_w0 = 0ull, s_wOther = 0ull;
                static uint32_t s_qMin = 0xFFFFFFFFu, s_qMax = 0u;
                float v[4] = {0.0f, 0.0f, 0.0f, 0.0f};
                if (addr + 16u <= dataSize) std::memcpy(v, vuData + addr, sizeof(v));
                const uint32_t qw = addr / 16u;
                if (qw < s_qMin) s_qMin = qw;
                if (qw > s_qMax) s_qMax = qw;
                if (v[3] == 1.0f) ++s_w1; else if (v[3] == 0.0f) ++s_w0; else ++s_wOther;
                // S12.1559: DECISIVE TEST. Every vertex loads with w = 0.0, and the transform chain
                // ends in a MADDw against the matrix translation column -- so w = 0 drops translation
                // entirely, which would place every vertex relative to the origin instead of the
                // camera and put it outside the frustum. On PS2, V3-32 UNPACK does not write W; the
                // game expects the VIF ROW register to supply it. Force w = 1.0 and measure.
                // DIVERGES FROM THE CURRENT MODEL BY DESIGN -- diagnostic, never a baseline (S12.1479).
                {
                    static const bool s_fw = [] {
                        const char *e = std::getenv("PS2X_FORCEVW");
                        return e != nullptr && e[0] != '0';
                    }();
                    static unsigned long long s_forced = 0ull;
                    // S12.1561: widen from the gen-10 vf17 path (200 loads, 0.1%) to the DOMINANT vertex
            // registers across all generations -- S12.1559 measured vf15/vf16/vf17 at ~31-34k loads
            // each. Forcing 200 vertices could never move a 200,000-clip metric; ~97,000 can.
            if (false)   // S12.1561: superseded -- this block is nested inside the it==17/gen-10 gate (rules miii, mv)
                    {
                        const float one = 1.0f;
                        std::memcpy(&m_state.vf[17][3], &one, sizeof(one));
                        ++s_forced;
                        if ((s_forced % 100ull) == 0ull)
                        {
                            std::fprintf(stderr, "\n[forcevw] **verticesForced=%llu**\n", s_forced);
                            std::fflush(stderr);
                        }
                    }
                }
                if (++s_n <= 6ull || (s_n % 500ull) == 0ull)
                    std::fprintf(stderr,
                                 "\n[vtx] loads=%llu | **w==1.0=%llu w==0.0=%llu other=%llu**"
                                 " | qw=%u range[%u..%u] top=%u itop=%u vi13=%d vi14=%d"
                                 " | v=(%.4f, %.4f, %.4f, **%.4f**)\n",
                                 s_n, s_w1, s_w0, s_wOther, qw, s_qMin, s_qMax,
                                 m_state.top, m_state.itop,
                                 (int)(int16_t)m_state.vi[13], (int)(int16_t)m_state.vi[14],
                                 (double)v[0], (double)v[1], (double)v[2], (double)v[3]);
            }
        }
        if (s_lq9)
            {
                static unsigned long long s_all = 0ull, s_vf9 = 0ull, s_zeroSrc = 0ull;
                ++s_all;
                if (it == 9u)
                {
                    ++s_vf9;
                    uint32_t w[4] = {0u, 0u, 0u, 0u};
                    if (addr + 16u <= dataSize) std::memcpy(w, vuData + addr, sizeof(w));
                    if ((w[0] | w[1] | w[2] | w[3]) == 0u) ++s_zeroSrc;
                    if (s_vf9 <= 8ull || (s_vf9 % 2000ull) == 0ull)
                        std::fprintf(stderr,
                                     "\n[lqvf9] allLQ=%llu **intoVF9=%llu zeroSrc=%llu** | gen=%llu pc=0x%X"
                                     " qw=%u dest=0x%X | src=%08X %08X %08X %08X"
                                     " | vf9 %.4f,%.4f,%.4f,%.4f -> %.4f,%.4f,%.4f,%.4f\n",
                                     s_all, s_vf9, s_zeroSrc,
                                     (unsigned long long)m_cachedCodeGeneration, m_state.pc,
                                     addr / 16u, (unsigned)dest, w[0], w[1], w[2], w[3],
                                     (double)preVf9[0], (double)preVf9[1], (double)preVf9[2], (double)preVf9[3],
                                     (double)m_state.vf[9][0], (double)m_state.vf[9][1],
                                     (double)m_state.vf[9][2], (double)m_state.vf[9][3]);
                }
            }
        }
        return;
    }
    case 0x01: // SQ (Store Quadword to VU data memory)
    {
        uint8_t is = FS(instr);  // VF source
        uint8_t it = VIT(instr); // VI base
        uint8_t dest = (instr >> 21) & 0xF;
        int16_t imm = IMM11(instr);
        uint32_t addr = ((uint32_t)(int32_t)(m_state.vi[it] + imm)) * 16u;
        addr &= (dataSize - 1);
        if (addr + 16 <= dataSize)
        {
            uint32_t words[4]{};
            std::memcpy(words, m_state.vf[is], sizeof(words));
            // S12.1570: WHO WRITES THE OBJECT MATRIX qw048-051? S12.1569 measured it in the LIVE
            // generation with its middle row carrying the SQUARE of the other rows scale. The VIF
            // [matsrc] probe reports only ONE value for that slot all run, so the live value is NOT
            // arriving by the instrumented UNPACK path -- VU1 stores it itself. Name the storing pc,
            // and print on CHANGE so the field write is seen rather than the boot one (rule mLi).
            {
                static const bool s_s48 = [] {
                    const char *e = std::getenv("PS2X_STORE48");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_s48)
                {
                    const uint32_t qw = addr / 16u;
                    if (qw >= 48u && qw <= 51u)
                    {
                        static uint32_t s_last[4][4] = {};
                        static bool s_seen[4] = {};
                        static unsigned long long s_hits = 0ull, s_chg = 0ull;
                        ++s_hits;
                        const uint32_t sl = qw - 48u;
                        if (!s_seen[sl] || s_last[sl][0] != words[0] || s_last[sl][1] != words[1] ||
                            s_last[sl][2] != words[2] || s_last[sl][3] != words[3])
                        {
                            s_seen[sl] = true;
                            for (uint32_t c = 0u; c < 4u; ++c) s_last[sl][c] = words[c];
                            if (++s_chg <= 40ull)
                            {
                                std::fprintf(stderr,
                                    "\n[store48] chg=%llu hits=%llu **qw%03u <- vf%u** pc=0x%04X gen=%llu"
                                    " dest=0x%X | %08X %08X %08X %08X\n",
                                    s_chg, s_hits, qw, (unsigned)is, m_state.pc,
                                    (unsigned long long)m_cachedCodeGeneration, (unsigned)dest,
                                    words[0], words[1], words[2], words[3]);
                                std::fflush(stderr);
                            }
                        }
                        if ((s_hits % 100000ull) == 0ull)
                        {
                            std::fprintf(stderr, "\n[store48] hits=%llu changes=%llu\n", s_hits, s_chg);
                            std::fflush(stderr);
                        }
                    }
                }
            }
            queueStore(addr, words, dest);
        }
        return;
    }
    case 0x04: // ILW (Integer Load Word from VU data memory)
    {
        uint8_t it = VIT(instr); // VI destination
        uint8_t is = VIS(instr); // VI base
        uint8_t dest = (instr >> 21) & 0xF;
        int16_t imm = IMM11(instr);
        uint32_t addr = ((uint32_t)(int32_t)(m_state.vi[is] + imm)) * 16u;
        addr &= (dataSize - 1);
        if (addr + 16 <= dataSize)
        {
            int comp = 0;
            if (dest & 0x8)
                comp = 0;
            else if (dest & 0x4)
                comp = 1;
            else if (dest & 0x2)
                comp = 2;
            else
                comp = 3;
            uint32_t v;
            std::memcpy(&v, vuData + addr + comp * 4, 4);
            // §12.1163: MEASURE THE LOAD ITSELF, not the memory around it.
            //
            // Four sections tried to explain where VI10's out-of-range value comes from by reading
            // VU data memory near the load, and §12.1158's "confirmed" chain matched the wrong LANE
            // of the right qword (the ILW selects a component; I compared W while the load reads Y).
            // So log exactly what THIS instruction computed and stored: the address it formed, the
            // component it picked, the whole qword, and the value it put in VI10. Scoped to VI10 so
            // it cannot flood, and it reports the out-of-range cases unconditionally.
            if (it == 10u)
            {
                static const bool s_il = [] {
                    const char *e = std::getenv("PS2X_ILWWATCH");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_il)
                {
                    const uint32_t loaded = (uint32_t)(int32_t)(int16_t)(v & 0xFFFFu);
                    const bool oor = loaded >= 1024u;
                    uint32_t q[4] = {0u, 0u, 0u, 0u};
                    std::memcpy(q, vuData + addr, 16u);
                    static std::atomic<uint32_t> s_n{0u}, s_bad{0u};
                    if (oor) s_bad.fetch_add(1u, std::memory_order_relaxed);
                    const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
                    if (k <= 10u || (oor && (s_bad.load(std::memory_order_relaxed) % 500u) == 1u))
                        std::fprintf(stderr,
                                     "\n[ilw10] k=%u bad=%u pc=0x%X vi%u_base=%d imm=%d addr=0x%X qw=%u"
                                     " dest=0x%X comp=%u raw=0x%08X -> VI10=%u  qword=[%08X %08X %08X %08X] %s\n",
                                     k, s_bad.load(std::memory_order_relaxed), m_state.pc, is,
                                     (int)m_state.vi[is], (int)imm, addr, addr / 16u,
                                     dest, (unsigned)comp, v, loaded,
                                     q[0], q[1], q[2], q[3],
                                     oor ? "<<< OUT OF RANGE" : "");
                }
            }
            if (it != 0)
                m_state.vi[it] = (int32_t)(int16_t)(v & 0xFFFF);
        }
        return;
    }
    case 0x05: // ISW (Integer Store Word to VU data memory)
    {
        uint8_t it = VIT(instr); // VI source
        uint8_t is = VIS(instr); // VI base
        uint8_t dest = (instr >> 21) & 0xF;
        int16_t imm = IMM11(instr);
        uint32_t addr = ((uint32_t)(int32_t)(m_state.vi[is] + imm)) * 16u;
        addr &= (dataSize - 1);
        if (addr + 16 <= dataSize)
        {
            const uint32_t val = static_cast<uint32_t>(static_cast<uint16_t>(m_state.vi[it] & 0xFFFF));
            const uint32_t words[4] = {val, val, val, val};
            queueStore(addr, words, dest);
        }
        return;
    }
    case 0x08: // IADDIU
    {
        uint8_t it = VIT(instr);
        uint8_t is = VIS(instr);
        int16_t imm = (int16_t)(instr & 0x7FF) | ((instr >> 10) & 0x7800);
        if (it != 0)
            m_state.vi[it] = (int16_t)(m_state.vi[is] + imm);
        return;
    }
    case 0x09: // ISUBIU
    {
        uint8_t it = VIT(instr);
        uint8_t is = VIS(instr);
        int16_t imm = (int16_t)(instr & 0x7FF) | ((instr >> 10) & 0x7800);
        if (it != 0)
            m_state.vi[it] = (int16_t)(m_state.vi[is] - imm);
        return;
    }
    case 0x10: // FCEQ
    {
        uint32_t imm24 = instr & 0xFFFFFF;
        if (1 != 0)
            m_state.vi[1] = ((m_state.clip & 0xFFFFFF) == imm24) ? 1 : 0;
        return;
    }
    case 0x11: // FCSET
    {
        queueFcset(instr & 0xFFFFFFu);
        return;
    }
    case 0x12: // FCAND
    {
        uint32_t imm24 = instr & 0xFFFFFF;
        if (1 != 0)
            m_state.vi[1] = ((m_state.clip & imm24) != 0) ? 1 : 0;
        return;
    }
    case 0x13: // FCOR
    {
        uint32_t imm24 = instr & 0xFFFFFF;
        if (1 != 0)
            m_state.vi[1] = ((m_state.clip | imm24) == 0xFFFFFF) ? 1 : 0;
        return;
    }
    case 0x14: // FSEQ
    {
        const uint8_t it = VIT(instr);
        const uint16_t imm12 = static_cast<uint16_t>((((instr >> 21) & 0x1u) << 11) | (instr & 0x7FFu));
        if (it != 0)
            m_state.vi[it] = ((m_state.status & 0xFFFu) == imm12) ? 1 : 0;
        return;
    }
    case 0x15: // FSSET
    {
        const uint16_t imm12 = static_cast<uint16_t>((((instr >> 21) & 0x1u) << 11) | (instr & 0x7FFu));
        queueFsset(imm12);
        return;
    }
    case 0x16: // FSAND
    {
        const uint8_t it = VIT(instr);
        const uint16_t imm12 = static_cast<uint16_t>((((instr >> 21) & 0x1u) << 11) | (instr & 0x7FFu));
        if (it != 0)
            m_state.vi[it] = static_cast<int32_t>((m_state.status & 0xFFFu) & imm12);
        return;
    }
    case 0x17: // FSOR
    {
        const uint8_t it = VIT(instr);
        const uint16_t imm12 = static_cast<uint16_t>((((instr >> 21) & 0x1u) << 11) | (instr & 0x7FFu));
        if (it != 0)
            m_state.vi[it] = static_cast<int32_t>((m_state.status & 0xFFFu) | imm12);
        return;
    }
    case 0x18: // FMEQ
    {
        uint8_t it = VIT(instr);
        uint8_t is = VIS(instr);
        if (it != 0)
            m_state.vi[it] = ((m_state.mac & 0xFFFF) == (uint32_t)(uint16_t)m_state.vi[is]) ? 1 : 0;
        return;
    }
    case 0x1A: // FMAND
    {
        uint8_t it = VIT(instr);
        uint8_t is = VIS(instr);
        if (it != 0)
            m_state.vi[it] = (int32_t)(m_state.mac & (uint32_t)(uint16_t)m_state.vi[is]);
        return;
    }
    case 0x1B: // FMOR
    {
        uint8_t it = VIT(instr);
        uint8_t is = VIS(instr);
        if (it != 0)
            m_state.vi[it] = (int32_t)(m_state.mac | (uint32_t)(uint16_t)m_state.vi[is]);
        return;
    }
    case 0x1C: // FCGET
    {
        const uint8_t it = VIT(instr);
        if (it != 0)
            m_state.vi[it] = static_cast<int32_t>(m_state.clip & 0x0FFFu);
        return;
    }
    case 0x20: // B (unconditional branch)
    {
        int16_t imm = IMM11(instr);
        uint32_t target = (m_state.pc + 8 + imm * 8) & pcMask;
        m_state.branchPending = true;
        m_state.branchTarget = target;
        m_state.branchDelay = 1;
        return;
    }
    case 0x21: // BAL (Branch and link)
    {
        uint8_t it = VIT(instr);
        int16_t imm = IMM11(instr);
        uint32_t target = (m_state.pc + 8 + imm * 8) & pcMask;
        if (it != 0)
            m_state.vi[it] = (int32_t)((m_state.pc + 16) / 8);
        m_state.branchPending = true;
        m_state.branchTarget = target;
        m_state.branchDelay = 1;
        return;
    }
    case 0x24: // JR
    {
        uint8_t is = VIS(instr);
        // ===== PLAN 12.2129: JR READS THE LIVE VI. THE HAZARD IS BRANCH-ONLY. =====
        // Verified two independent ways. (1) INTERNAL: this image contains the same prologue twice
        // -- `IADDIU vi01,vi00,1288 / JALR vi15,vi01` at 0x07A0 and `BAL vi15,0x2840` at 0x08A8 --
        // and 1288*8 = 0x2840. `BAL vi15,0x2840` is the ONLY static reference to that address,
        // proving it is a real entry point, while 0x0178 (where the stale read lands) is targeted
        // by nothing at all. Reproduced in vu1_38b0b3b0df36 (1266*8 = 0x2790). Three jump tables
        // reachable only by JR/JALR have their base constant supplied by the instruction
        // immediately before the jump (793*8=0x18C8, 1182*8=0x24F0, 1359*8=0x2A78, each landing on
        // an entry boundary). All 65 JR/JALR were enumerated: no site requires the stale value.
        // (2) UPSTREAM: cottonvibes (author of PCSX2's microVU), "PS2 VU Vector Unit Documentation
        // Part 1" -- "This only applies to conditional branches, and not to jumps (JR/JALR)."
        // Matched by PCSX2's interpreter (_vuJR reads VU->VI[_Is_] live) and microVU, DobieStation,
        // and Play! (which defines a conditional branch as opcodes 0x28-0x2F, excluding JR/JALR).
        // The hazard REMAINS for the six IB* conditional branches -- one site in this microcode
        // (`ISUBIU vi07,vi07,1 / IBNE vi07,vi00,0x21A8`, a loop counter) depends on it.
        uint32_t target = ((uint32_t)(uint16_t)m_state.vi[is] * 8u) & pcMask;
        m_state.branchPending = true;
        m_state.branchTarget = target;
        m_state.branchDelay = 1;
        return;
    }
    case 0x25: // JALR
    {
        uint8_t it = VIT(instr);
        uint8_t is = VIS(instr);
        // ===== PLAN 12.2126/12.2129: THE VI BRANCH HAZARD IS BRANCH-ONLY; JALR READS LIVE. =====
        // This site is where the defect was found. At 0x07A0/0x07A8 the microcode is
        //     07A0: IADDIU vi01, vi00, 1288
        //     07A8: JALR   vi15, vi01          -> 1288*8 = 0x2840
        // and applying the hazard here made the jump read a stale vi01 (=47), landing at 0x0178
        // inside the transpose and corrupting the composed screen matrix. Fixed: read the live VI.
        // 12.2129: JALR reads the live VI -- see the JR case above for the full justification.
        uint32_t target = ((uint32_t)(uint16_t)m_state.vi[is] * 8u) & pcMask;
        if (it != 0)
            m_state.vi[it] = (int32_t)((m_state.pc + 16) / 8);
        m_state.branchPending = true;
        m_state.branchTarget = target;
        m_state.branchDelay = 1;
        return;
    }
    case 0x28: // IBEQ
    {
        uint8_t it = VIT(instr);
        uint8_t is = VIS(instr);
        int16_t imm = IMM11(instr);
        if ((int16_t)readBranchVi(is) == (int16_t)readBranchVi(it))
        {
            uint32_t target = (m_state.pc + 8 + imm * 8) & pcMask;
            m_state.branchPending = true;
            m_state.branchTarget = target;
            m_state.branchDelay = 1;
        }
        return;
    }
    case 0x29: // IBNE
    {
        uint8_t it = VIT(instr);
        uint8_t is = VIS(instr);
        int16_t imm = IMM11(instr);
        if ((int16_t)readBranchVi(is) != (int16_t)readBranchVi(it))
        {
            uint32_t target = (m_state.pc + 8 + imm * 8) & pcMask;
            m_state.branchPending = true;
            m_state.branchTarget = target;
            m_state.branchDelay = 1;
        }
        return;
    }
    case 0x2C: // IBLTZ
    {
        uint8_t is = VIS(instr);
        int16_t imm = IMM11(instr);
        if ((int16_t)readBranchVi(is) < 0)
        {
            uint32_t target = (m_state.pc + 8 + imm * 8) & pcMask;
            m_state.branchPending = true;
            m_state.branchTarget = target;
            m_state.branchDelay = 1;
        }
        return;
    }
    case 0x2D: // IBGTZ
    {
        uint8_t is = VIS(instr);
        int16_t imm = IMM11(instr);
        if ((int16_t)readBranchVi(is) > 0)
        {
            uint32_t target = (m_state.pc + 8 + imm * 8) & pcMask;
            m_state.branchPending = true;
            m_state.branchTarget = target;
            m_state.branchDelay = 1;
        }
        return;
    }
    case 0x2E: // IBLEZ
    {
        uint8_t is = VIS(instr);
        int16_t imm = IMM11(instr);
        if ((int16_t)readBranchVi(is) <= 0)
        {
            uint32_t target = (m_state.pc + 8 + imm * 8) & pcMask;
            m_state.branchPending = true;
            m_state.branchTarget = target;
            m_state.branchDelay = 1;
        }
        return;
    }
    case 0x2F: // IBGEZ
    {
        uint8_t is = VIS(instr);
        int16_t imm = IMM11(instr);
        if ((int16_t)readBranchVi(is) >= 0)
        {
            uint32_t target = (m_state.pc + 8 + imm * 8) & pcMask;
            m_state.branchPending = true;
            m_state.branchTarget = target;
            m_state.branchDelay = 1;
        }
        return;
    }

    case 0x40: // Lower1 / lower special. Bit31 set; low 6 bits select integer or special op.
    {
        const uint8_t funct = instr & 0x3Fu;
        const uint8_t vfT = FT(instr);
        const uint8_t vfS = FS(instr);
        const uint8_t viT = VIT(instr);
        const uint8_t viS = VIS(instr);
        const uint8_t viD = VID(instr);
        const uint8_t dest = (instr >> 21) & 0xF;

        switch (funct)
        {
        case 0x30: // IADD
            if (viD != 0)
                m_state.vi[viD] = (int16_t)(m_state.vi[viS] + m_state.vi[viT]);
            return;
        case 0x31: // ISUB
            if (viD != 0)
                m_state.vi[viD] = (int16_t)(m_state.vi[viS] - m_state.vi[viT]);
            return;
        case 0x32: // IADDI
        {
            int16_t imm5 = (int16_t)((int32_t)((instr >> 6) & 0x1F) << 27 >> 27);
            if (viT != 0)
                m_state.vi[viT] = (int16_t)(m_state.vi[viS] + imm5);
            return;
        }
        case 0x34: // IAND
            if (viD != 0)
                m_state.vi[viD] = m_state.vi[viS] & m_state.vi[viT];
            return;
        case 0x35: // IOR
            if (viD != 0)
                m_state.vi[viD] = m_state.vi[viS] | m_state.vi[viT];
            return;

        case 0x3C:
        case 0x3D:
        case 0x3E:
        case 0x3F: // Lower1 special. Dobie decodes this as (instr & 3) | ((instr >> 4) & 0x7C).
        {
            const uint8_t funct2 = (uint8_t)((instr & 0x3u) | ((instr >> 4) & 0x7Cu));
            switch (funct2)
            {
            case 0x30: // MOVE
            {
                float tmp[4];
                std::memcpy(tmp, m_state.vf[vfS], 16);
                applyDest(m_state.vf[vfT], tmp, dest);
                return;
            }
            case 0x31: // MR32 (rotate right by 32 bits = shift xyzw -> yzwx)
            {
                float tmp[4] = {m_state.vf[vfS][1], m_state.vf[vfS][2], m_state.vf[vfS][3], m_state.vf[vfS][0]};
                applyDest(m_state.vf[vfT], tmp, dest);
                return;
            }
            case 0x34: // LQI (Load Quadword, post-increment)
            {
                uint32_t addr = ((uint32_t)(uint16_t)m_state.vi[viS]) * 16u;
                addr &= (dataSize - 1);
                if (addr + 16 <= dataSize)
                {
                    float tmp[4];
                    std::memcpy(tmp, vuData + addr, 16);
                    applyDest(m_state.vf[vfT], tmp, dest);
                }
                if (viS != 0)
                    m_state.vi[viS] = (int16_t)(m_state.vi[viS] + 1);
                return;
            }
            case 0x35: // SQI (Store Quadword, post-increment)
            {
                uint32_t addr = ((uint32_t)(uint16_t)m_state.vi[viT]) * 16u;
                addr &= (dataSize - 1);
                if (addr + 16 <= dataSize)
                {
                    uint32_t words[4]{};
                    std::memcpy(words, m_state.vf[vfS], sizeof(words));
                    queueStore(addr, words, dest);
                }
                if (viT != 0)
                    m_state.vi[viT] = (int16_t)(m_state.vi[viT] + 1);
                return;
            }
            case 0x36: // LQD (Load Quadword, pre-decrement)
            {
                if (viS != 0)
                    m_state.vi[viS] = (int16_t)(m_state.vi[viS] - 1);
                uint32_t addr = ((uint32_t)(uint16_t)m_state.vi[viS]) * 16u;
                addr &= (dataSize - 1);
                if (addr + 16 <= dataSize)
                {
                    float tmp[4];
                    std::memcpy(tmp, vuData + addr, 16);
                    applyDest(m_state.vf[vfT], tmp, dest);
                }
                return;
            }
            case 0x37: // SQD (Store Quadword, pre-decrement)
            {
                if (viT != 0)
                    m_state.vi[viT] = (int16_t)(m_state.vi[viT] - 1);
                uint32_t addr = ((uint32_t)(uint16_t)m_state.vi[viT]) * 16u;
                addr &= (dataSize - 1);
                if (addr + 16 <= dataSize)
                {
                    uint32_t words[4]{};
                    std::memcpy(words, m_state.vf[vfS], sizeof(words));
                    queueStore(addr, words, dest);
                }
                return;
            }
            case 0x38: // DIV
            {
                int fsf = (instr >> 21) & 0x3;
                int ftf = (instr >> 23) & 0x3;
                const float num = normalizeOperand(m_state.vf[vfS][fsf]);
                const float den = normalizeOperand(m_state.vf[vfT][ftf]);
                uint32_t statusDi = 0u;
                float result = 0.0f;
                if (den == 0.0f)
                {
                    statusDi = num == 0.0f ? 0x10u : 0x20u;
                    result = std::signbit(num) != std::signbit(den)
                                 ? -std::numeric_limits<float>::max()
                                 : std::numeric_limits<float>::max();
                }
                else
                {
                    result = num / den;
                }
                uint32_t ignoredFlags = 0u;
                result = normalizeResult(result, ignoredFlags);
                queueQ(result, 7u, statusDi);
                return;
            }
            case 0x39: // SQRT
            {
                int ftf = (instr >> 23) & 0x3;
                const float val = normalizeOperand(m_state.vf[vfT][ftf]);
                queueQ(std::sqrt(std::fabs(val)), 7u,
                       val < 0.0f ? 0x10u : 0u);
                return;
            }
            case 0x3A: // RSQRT
            {
                int fsf = (instr >> 21) & 0x3;
                int ftf = (instr >> 23) & 0x3;
                const float num = normalizeOperand(m_state.vf[vfS][fsf]);
                const float radicand = normalizeOperand(m_state.vf[vfT][ftf]);
                const float den = std::sqrt(std::fabs(radicand));
                uint32_t statusDi = radicand < 0.0f ? 0x10u : 0u;
                float result = 0.0f;
                if (den != 0.0f)
                    result = num / den;
                else
                {
                    statusDi = num == 0.0f ? 0x10u : 0x20u;
                    result = std::signbit(num)
                                 ? -std::numeric_limits<float>::max()
                                 : std::numeric_limits<float>::max();
                }
                uint32_t ignoredFlags = 0u;
                result = normalizeResult(result, ignoredFlags);
                queueQ(result, 13u, statusDi);
                return;
            }
            case 0x3B: // WAITQ
                return;
            case 0x3C: // MTIR (Move To Integer Register)
            {
                // MTIR encodes a two-bit fsf component selector in bits
                // 22:21. It is not a four-bit destination mask.
                const uint32_t comp = (instr >> 21) & 0x3u;
                uint32_t fval;
                std::memcpy(&fval, &m_state.vf[vfS][comp], 4);
                if (viT != 0)
                    m_state.vi[viT] = (int32_t)(int16_t)(fval & 0xFFFF);
                return;
            }
            case 0x3D: // MFIR (Move From Integer Register)
            {
                float result[4];
                int32_t val = (int32_t)(int16_t)(m_state.vi[viS] & 0xFFFF);
                std::memcpy(&result[0], &val, 4);
                result[1] = result[0];
                result[2] = result[0];
                result[3] = result[0];
                applyDest(m_state.vf[vfT], result, dest);
                return;
            }
            case 0x3E: // ILWR - integer load word from address in VI[is]
            {
                uint32_t addr = ((uint32_t)(uint16_t)m_state.vi[viS]) * 16u;
                addr &= (dataSize - 1);
                if (addr + 16 <= dataSize)
                {
                    int comp = 0;
                    if (dest & 0x8)
                        comp = 0;
                    else if (dest & 0x4)
                        comp = 1;
                    else if (dest & 0x2)
                        comp = 2;
                    else
                        comp = 3;
                    uint32_t v;
                    std::memcpy(&v, vuData + addr + comp * 4, 4);
                    if (viT != 0)
                        m_state.vi[viT] = (int32_t)(int16_t)(v & 0xFFFF);
                }
                return;
            }
            case 0x3F: // ISWR - integer store word to address in VI[is]
            {
                uint32_t addr = ((uint32_t)(uint16_t)m_state.vi[viS]) * 16u;
                addr &= (dataSize - 1);
                if (addr + 16 <= dataSize)
                {
                    const uint32_t val =
                        static_cast<uint32_t>(static_cast<uint16_t>(m_state.vi[viT] & 0xFFFF));
                    const uint32_t words[4] = {val, val, val, val};
                    queueStore(addr, words, dest);
                }
                return;
            }
            case 0x40: // RNEXT
            {
                const uint32_t x = (m_state.r >> 4) & 1u;
                const uint32_t y = (m_state.r >> 22) & 1u;
                m_state.r = ((m_state.r << 1) ^ x ^ y) & 0x007FFFFFu;
                m_state.r |= 0x3F800000u;
                float value = 0.0f;
                std::memcpy(&value, &m_state.r, sizeof(value));
                const float result[4] = {value, value, value, value};
                applyDest(m_state.vf[vfT], result, dest);
                return;
            }
            case 0x41: // RGET
            {
                float value = 0.0f;
                std::memcpy(&value, &m_state.r, sizeof(value));
                const float result[4] = {value, value, value, value};
                applyDest(m_state.vf[vfT], result, dest);
                return;
            }
            case 0x42: // RINIT
            {
                const uint32_t component = (instr >> 21) & 3u;
                uint32_t bits = 0u;
                std::memcpy(&bits, &m_state.vf[vfS][component], sizeof(bits));
                m_state.r = 0x3F800000u | (bits & 0x007FFFFFu);
                return;
            }
            case 0x43: // RXOR
            {
                const uint32_t component = (instr >> 21) & 3u;
                uint32_t bits = 0u;
                std::memcpy(&bits, &m_state.vf[vfS][component], sizeof(bits));
                m_state.r = 0x3F800000u | ((m_state.r ^ bits) & 0x007FFFFFu);
                return;
            }
            case 0x64: // MFP (Move From P register)
            {
                float result[4] = {m_state.p, m_state.p, m_state.p, m_state.p};
                applyDest(m_state.vf[vfT], result, dest);
                return;
            }
            case 0x68: // XTOP - move current VIF1 TOP into VI register
            {
                if (viT != 0)
                    m_state.vi[viT] = (int32_t)(m_state.top & 0x3FFu);
                return;
            }
            case 0x69: // XITOP - move current VIF1 ITOP into VI register
            {
                if (viT != 0)
                    m_state.vi[viT] = (int32_t)(m_state.itop & 0x3FFu);
                return;
            }
            case 0x6C: // XGKICK - send GIF packet from VU1 data memory
            {
                // §12.1486: DOES THE KICK STILL FIRE AFTER GEOMETRY STOPS?
                // Paired with [mscal] in the VIF interpreter and [tristrip] in the GS backend,
                // all three on stderr so they interleave BY LINE (rule cmxvii). Together they
                // split the three possibilities §12.1485 enumerated:
                //   mscal continues + xgkick stops   -> the kick is lost (§§12.1345-12.1346's
                //                                       "qw81 is never written" becomes live)
                //   mscal stops                      -> the microprogram is no longer started
                //   both continue, no triangles      -> loss inside VU1 exec or GIF->Submit
                {
                    static const bool s_vt = []() {
                        const char *e = std::getenv("PS2X_VUTRACE");
                        return e != nullptr && e[0] != '\0' && e[0] != '0';
                    }();
                    if (s_vt)
                    {
                        static std::atomic<uint64_t> s_xk{0ull};
                        const uint64_t xk = s_xk.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                        if (xk <= 4ull || (xk % 200ull) == 0ull)
                        {
                            std::fprintf(stderr, "[xgkick] #%llu\n", (unsigned long long)xk);
                            std::fflush(stderr);
                        }
                    }
                }
                // §12.1151: WHICH VI, AND WHAT IS IN IT BEFORE TRUNCATION?
                //
                // Every malformed GIFtag comes from an out-of-range qword address, and every
                // in-range one decodes correctly -- so the pointer is the defect. The microprogram
                // writes this VI, so the question is now whether the RUNTIME's VU integer semantics
                // produced it. Two things this reports that the callee cannot see:
                //   * viS -- if in-range and out-of-range XGKICKs use DIFFERENT VI registers, the
                //     fault is localised to one address-computation chain rather than the ISA.
                //   * the FULL int32 vi value vs the uint16_t the callee receives. VU VI registers
                //     are 16-bit; if the runtime stores wider values and the microprogram's
                //     arithmetic overflowed, the truncation here is where a sane number becomes an
                //     insane one -- and the callee, seeing only the truncated value, cannot tell.
                {
                    static const bool s_vi = [] {
                        const char *e = std::getenv("PS2X_XGKVI");
                        return e != nullptr && e[0] != '0';
                    }();
                    if (s_vi)
                    {
                        const int32_t raw = m_state.vi[viS];
                        const uint32_t trunc = static_cast<uint32_t>(static_cast<uint16_t>(raw));
                        const bool oor = trunc >= 1024u;   // VU1 data memory = 1024 qwords
                        static std::atomic<uint32_t> s_n{0u};
                        const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
                        // §12.1152: ONE-SHOT MICROCODE DUMP AT THE FIRST BAD XGKICK.
                        //
                        // VI08 is the faulting register and the garbage is already in it, so the
                        // write that produced it happened EARLIER in this microprogram. The
                        // microcode is uploaded at runtime and therefore is NOT in the generated
                        // corpus -- but the buffer holds valid code (§12.1148) and can be read here.
                        // Dump the 24 instruction pairs before pc and flag every LOWER instruction
                        // whose destination field IT (bits 16-20) is 8: those are the candidate
                        // writers of VI08. Once only -- this is for reading, not for statistics.
                        if (oor && m_cachedVuCode != nullptr)
                        {
                            static std::atomic<bool> s_dumped{false};
                            bool expected = false;
                            if (s_dumped.compare_exchange_strong(expected, true))
                            {
                                // ⚠ A 24-instruction window found NO writer of VI08 -- the value is
                                // set earlier in the program, so scan the WHOLE microprogram. Report
                                // every lower instruction whose destination field IT is 8, plus the
                                // XGKICK sites, so the writer and its consumer can be read together.
                                // Target register is parameterised: VI08 turned out to be a mere
                                // copy of VI10 (§12.1155), and the corrupting value may be several
                                // moves further up. PS2X_VITRACE=<n> re-points this scan without a
                                // rebuild per level.
                                static const uint32_t s_target = [] {
                                    if (const char *e = std::getenv("PS2X_VITRACE"))
                                        return (uint32_t)std::strtoul(e, nullptr, 10);
                                    return 8u;
                                }();
                                std::fprintf(stderr,
                                             "\n[vudis] FULL SCAN for VI%02u writers (XGKICK at pc=0x%X, codeSize=%u)\n",
                                             s_target, m_state.pc, m_cachedCodeSize);
                                uint32_t writers = 0u, kicks = 0u;
                                for (uint32_t a = 0u; a + 8u <= m_cachedCodeSize; a += 8u)
                                {
                                    uint32_t lo = 0u, hi = 0u;
                                    std::memcpy(&lo, m_cachedVuCode + a, 4u);
                                    std::memcpy(&hi, m_cachedVuCode + a + 4u, 4u);
                                    if (lo == 0u && hi == 0u) continue;
                                    // ⚠⚠ THE DESTINATION FIELD DEPENDS ON THE OPCODE. Two earlier
                                    // versions of this scan were wrong: the first used a 5-bit mask
                                    // (VU has 16 VI regs -> 4 bits), and the second still treated
                                    // bits 16-19 as "the VI destination" for EVERY instruction. It
                                    // is not: for LQ (opHi 0x00) that field is FT, a **VF** float
                                    // register, and for IADD/ISUB/IAND/IOR (opHi 0x40, funct
                                    // 0x30-0x35) the destination is VID = (i>>6)&0xF entirely.
                                    // Decoded here exactly as execLower does it, per opcode class:
                                    //   opHi 0x04 ILW, 0x08 IADDIU, 0x09 ISUBIU, 0x18 FMEQ,
                                    //   0x1A FMAND                              -> dest = VIT
                                    //   opHi 0x40 funct 0x30/0x31/0x32/0x34/0x35 (IADD/ISUB/IADDI/
                                    //   IAND/IOR)                               -> dest = VID
                                    //   opHi 0x40 funct2 0x3C MTIR, 0x3D MFIR, 0x3E ILWR,
                                    //   0x68 XTOP, 0x69 XITOP                   -> dest = VIT
                                    const uint32_t opHi = (lo >> 25) & 0x7Fu;
                                    const uint32_t vit = (lo >> 16) & 0xFu;
                                    const uint32_t vid = (lo >> 6) & 0xFu;
                                    const uint32_t is = (lo >> 11) & 0xFu;
                                    const uint32_t funct = lo & 0x3Fu;
                                    uint32_t it = 0xFFu;   // 0xFF = "does not write a VI register"
                                    const char *mn = "";
                                    if (opHi == 0x04u)      { it = vit; mn = "ILW"; }
                                    else if (opHi == 0x08u) { it = vit; mn = "IADDIU"; }
                                    else if (opHi == 0x09u) { it = vit; mn = "ISUBIU"; }
                                    else if (opHi == 0x18u) { it = vit; mn = "FMEQ"; }
                                    else if (opHi == 0x1Au) { it = vit; mn = "FMAND"; }
                                    else if (opHi == 0x40u)
                                    {
                                        if (funct == 0x30u || funct == 0x31u || funct == 0x32u ||
                                            funct == 0x34u || funct == 0x35u)
                                        { it = vid; mn = "IALU"; }
                                        else if (funct == 0x3Cu)
                                        {
                                            const uint32_t f2 = (lo >> 6) & 0x1Fu;
                                            if (f2 == 0x1Cu || f2 == 0x1Du || f2 == 0x1Eu)
                                            { it = vit; mn = "MTIR/MFIR/ILWR"; }
                                            else if (f2 == 0x08u || f2 == 0x09u)
                                            { it = vit; mn = "XTOP/XITOP"; }
                                        }
                                    }
                                    const bool isKick = ((lo & 0xFFu) == 0xFCu) && ((lo >> 31) & 1u);
                                    if (it == s_target && !isKick)
                                    {
                                        if (++writers <= 24u)
                                            std::fprintf(stderr,
                                                         "    W 0x%04X: lo=0x%08X hi=0x%08X %s opHi=0x%02X funct=0x%02X"
                                                         " vis=%u vit=%u vid=%u -> VI%02u\n",
                                                         a, lo, hi, mn, opHi, funct, is, vit, vid, s_target);
                                    }
                                    else if (isKick)
                                    {
                                        if (++kicks <= 12u)
                                            std::fprintf(stderr,
                                                         "    K 0x%04X: lo=0x%08X XGKICK src=VI%u%s\n",
                                                         a, lo, is, (a == m_state.pc) ? "  <== THIS ONE" : "");
                                    }
                                }
                                std::fprintf(stderr, "    totals: VI%02u writers=%u  XGKICK sites=%u\n",
                                             s_target, writers, kicks);

                                // §12.1157: THE LAST LINK -- WHAT IS AT THE ADDRESS THE ILW READS?
                                //
                                // VI10 comes from `ILW vi10,(vi00+imm)` (§12.1156), i.e. a load from
                                // a FIXED VU data-memory location, and VI08 is just a copy of VI10
                                // (§12.1155). Decoding the two ILW encodings with the runtime's own
                                // IMM11 (sign-extended bits 0-10) and dest mask:
                                //     0x082A0051 -> imm=81, dest=1 -> qword 81, W component (byte 1308)
                                //     0x088A0024 -> imm=36, dest=4 -> qword 36, Y component (byte 580)
                                // Dump both qwords in full. If the W/Y word holds something that
                                // looks like packed vertex/texture data rather than a small qword
                                // address, then VIF1 UNPACK wrote the wrong thing there and the
                                // defect is upstream of VU1 entirely.
                                if (vuData != nullptr)
                                {
                                    const uint32_t probes[2] = {81u, 36u};
                                    for (uint32_t pi = 0u; pi < 2u; ++pi)
                                    {
                                        const uint32_t qw = probes[pi];
                                        const uint32_t base = qw * 16u;
                                        if (base + 16u > dataSize) continue;
                                        uint32_t w[4] = {0u, 0u, 0u, 0u};
                                        std::memcpy(w, vuData + base, 16u);
                                        std::fprintf(stderr,
                                                     "    DATA qw=%u (byte 0x%04X): X=0x%08X Y=0x%08X Z=0x%08X W=0x%08X"
                                                     "  | Y=%u W=%u\n",
                                                     qw, base, w[0], w[1], w[2], w[3],
                                                     (unsigned)(w[1] & 0xFFFFu), (unsigned)(w[3] & 0xFFFFu));
                                    }
                                }
                            }
                        }
                        if (k <= 10u || oor)
                        {
                            static std::atomic<uint32_t> s_oor{0u};
                            if (oor) s_oor.fetch_add(1u, std::memory_order_relaxed);
                            if (k <= 10u || (s_oor.load(std::memory_order_relaxed) % 4000u) == 0u)
                                std::fprintf(stderr,
                                             "\n[xgkvi] k=%u oor=%u viS=%u raw=%d (0x%08X) trunc=%u pc=0x%X %s\n",
                                             k, s_oor.load(std::memory_order_relaxed), viS, raw,
                                             (uint32_t)raw, trunc, m_state.pc,
                                             oor ? "<<< OUT OF RANGE" : "");
                        }
                    }
                }
                startXgkick(static_cast<uint32_t>(static_cast<uint16_t>(m_state.vi[viS])));
                return;
            }
            case 0x70: // ESADD
            {
                const float x = normalizeOperand(m_state.vf[vfS][0]);
                const float y = normalizeOperand(m_state.vf[vfS][1]);
                const float z = normalizeOperand(m_state.vf[vfS][2]);
                queueP(x * x + y * y + z * z, 11u);
                return;
            }
            case 0x71: // ERSADD
            {
                const float x = normalizeOperand(m_state.vf[vfS][0]);
                const float y = normalizeOperand(m_state.vf[vfS][1]);
                const float z = normalizeOperand(m_state.vf[vfS][2]);
                const float sum = x * x + y * y + z * z;
                queueP(sum != 0.0f ? 1.0f / sum : sum, 18u);
                return;
            }
            case 0x72: // ELENG
            {
                const float x = normalizeOperand(m_state.vf[vfS][0]);
                const float y = normalizeOperand(m_state.vf[vfS][1]);
                const float z = normalizeOperand(m_state.vf[vfS][2]);
                queueP(std::sqrt(x * x + y * y + z * z), 18u);
                return;
            }
            case 0x73: // ERLENG
            {
                const float x = normalizeOperand(m_state.vf[vfS][0]);
                const float y = normalizeOperand(m_state.vf[vfS][1]);
                const float z = normalizeOperand(m_state.vf[vfS][2]);
                const float len = std::sqrt(x * x + y * y + z * z);
                queueP(len != 0.0f ? 1.0f / len : len, 24u);
                return;
            }
            case 0x74: // EATANxy
            {
                const float x = normalizeOperand(m_state.vf[vfS][0]);
                const float y = normalizeOperand(m_state.vf[vfS][1]);
                queueP(x != 0.0f ? vuEatan(y / x) : 0.0f, 54u);
                return;
            }
            case 0x75: // EATANxz
            {
                const float x = normalizeOperand(m_state.vf[vfS][0]);
                const float z = normalizeOperand(m_state.vf[vfS][2]);
                queueP(x != 0.0f ? vuEatan(z / x) : 0.0f, 54u);
                return;
            }
            case 0x76: // ESUM
            {
                float sum = 0.0f;
                for (uint32_t component = 0; component < 4u; ++component)
                    sum += normalizeOperand(m_state.vf[vfS][component]);
                queueP(sum, 12u);
                return;
            }
            case 0x79: // ERSQRT
            {
                const uint32_t component = (instr >> 21) & 3u;
                const float value = normalizeOperand(m_state.vf[vfS][component]);
                float result = value;
                if (result >= 0.0f)
                {
                    result = std::sqrt(result);
                    if (result != 0.0f)
                        result = 1.0f / result;
                }
                queueP(result, 18u);
                return;
            }
            case 0x78: // ESQRT
            {
                const uint32_t component = (instr >> 21) & 3u;
                const float value = normalizeOperand(m_state.vf[vfS][component]);
                queueP(value >= 0.0f ? std::sqrt(value) : value, 12u);
                return;
            }
            case 0x7C: // ESIN
            {
                const uint32_t component = (instr >> 21) & 3u;
                const float value = normalizeOperand(m_state.vf[vfS][component]);
                queueP(vuEsin(value), 29u);
                return;
            }
            case 0x7A: // ERCPR
            {
                const uint32_t component = (instr >> 21) & 3u;
                const float value = normalizeOperand(m_state.vf[vfS][component]);
                queueP(value != 0.0f ? 1.0f / value : value, 12u);
                return;
            }
            case 0x7B: // WAITP
                return;
            case 0x7D: // EATAN
            {
                const uint32_t component = (instr >> 21) & 3u;
                queueP(vuEatan(normalizeOperand(m_state.vf[vfS][component])), 54u);
                return;
            }
            case 0x7E: // EEXP
            {
                const uint32_t component = (instr >> 21) & 3u;
                queueP(vuEexp(normalizeOperand(m_state.vf[vfS][component])), 44u);
                return;
            }
            default:
                reportReservedInstruction(false, instr);
                return;
            }
        }
        default:
            reportReservedInstruction(false, instr);
            return;
        }
    }
    default:
        reportReservedInstruction(false, instr);
        break;
    }
}
