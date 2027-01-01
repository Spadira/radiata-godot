// Based on Blackline Interactive implementation
// 12.2632: UNPACK phase timer. 12.2631 put 15.00 ms/present inside processVIF1Data with VU1
// accounting for only 4.0 ms; this splits the remaining ~11 ms.
// 12.2650: the VIF1 opcode histogram increments were UNCONDITIONAL in the command loop -- the
// 12.2236 trap, in pre-existing code. Gated behind the same flag its report already used.
#include <atomic>
#include <smmintrin.h>
#include "runtime/ps2_selftime.h"
#include <cstdlib>
static const bool g_vifCensusOn = [] {
    const char *e = std::getenv("PS2X_VIFCENSUS");
    return e != nullptr && e[0] != '0';
}();
#include <chrono>
unsigned long long g_phUnpackNs = 0ull, g_phUnpackCalls = 0ull;
// 12.2664: VIFcodes per present -- ns-per-code decides whether the command loop is worth touching.
unsigned long long g_vifCodes = 0ull;
// 12.2666: how much data does DIRECT push through PATH2, and what does submitGifPacket cost per
// qword? 46.6 us per command (12.2665) is either a big payload or a slow per-qword path.
unsigned long long g_directQw = 0ull, g_directN = 0ull, g_directNs = 0ull;
// ===== PLAN 12.2665: PER-OPCODE TIME IN THE VIF1 COMMAND LOOP =====
// 12.2664: 3,705 codes/present and ~980 ns each on average -- far too high for a decode, so the cost
// must sit in a few opcodes. RAII, because every dispatch arm exits via continue (12.2663).
unsigned long long g_vifOpNs[128] = {}, g_vifOpN[128] = {};
// Reading the clock around every VIF command took a good part of the frame. The timings are only taken when asked for.
static const bool g_vifTime = std::getenv("PS2X_VIFTIME") != nullptr || std::getenv("PS2X_VIFOPTIME") != nullptr;
static inline std::chrono::steady_clock::time_point vifNow()
{
    return g_vifTime ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};
}
static const bool g_vifOpTime = [] {
    const char *e = std::getenv("PS2X_VIFOPTIME");
    return e != nullptr && e[0] != '0';
}();
struct Ps2xVifOpTimer {
    std::chrono::steady_clock::time_point t0;
    uint8_t op;
    bool on;
    explicit Ps2xVifOpTimer(uint8_t o)
        : t0(vifNow()), op(o), on(g_vifOpTime) {}
    ~Ps2xVifOpTimer() {
        if (!on) return;
        g_vifOpNs[op & 0x7Fu] += (unsigned long long)
            std::chrono::duration_cast<std::chrono::nanoseconds>(
                vifNow() - t0).count();
        ++g_vifOpN[op & 0x7Fu];
    }
};
void ps2xDumpVifOpTime()
{
    if (!g_vifOpTime) return;
    double tot = 0.0;
    for (int i = 0; i < 128; ++i) tot += (double)g_vifOpNs[i];
    if (tot <= 0.0) return;
    std::fprintf(stderr, "\n[vifoptime] total=%.2f ms |", tot / 1.0e6);
    for (int i = 0; i < 128; ++i)
        if (g_vifOpNs[i] * 200ull >= (unsigned long long)tot)
            std::fprintf(stderr, "  %02X:%.1f%%(n=%llu,%.0fns)", i,
                         100.0 * (double)g_vifOpNs[i] / tot,
                         (unsigned long long)g_vifOpN[i],
                         (double)g_vifOpNs[i] / (double)(g_vifOpN[i] ? g_vifOpN[i] : 1));
    std::fprintf(stderr, "\n");
    for (int i = 0; i < 128; ++i) { g_vifOpNs[i] = 0ull; g_vifOpN[i] = 0ull; }
    std::fflush(stderr);
}
// 12.2663: RAII. The previous probe started a clock at the branch head and accumulated at the
// branch TAIL -- but the body exits via continue/break, so the tail was unreachable and the
// counter read n=0 for three sections. A destructor records on every exit path.
struct Ps2xUnpackTimer {
    std::chrono::steady_clock::time_point t0;
    Ps2xUnpackTimer() : t0(vifNow()) {}
    ~Ps2xUnpackTimer() {
        g_phUnpackNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
            vifNow() - t0).count();
        ++g_phUnpackCalls;
    }
};
// 12.2632: MSCAL wall time per present. [vutime] reports a CUMULATIVE ratio over a
// window that includes the logo; the field rate is what must be compared to VUSTUB.
unsigned long long g_directNoRasNs = 0ull;   // 12.2842
unsigned long long g_phMscalNs = 0ull, g_phMscalCalls = 0ull;
#include <chrono>
#include <cmath>
#include "runtime/ps2_memory.h"
#include <cstring>


// 12.1847: 12.1846 measured the magenta fill and the real texture BOTH on path 2, which
// comes from here -- while my 12.1840 tagging only covered the Path3 DMA sites. The tag is
// thread_local and was never cleared, so Path2 packets inherited a stale "rdram" from an
// earlier Path3 submit. Tag this site too.
extern thread_local const char *g_ps2PktSrc;
extern thread_local uint32_t g_ps2PktSrcPhys;

enum VIFCmd : uint8_t
{
    VIF_NOP = 0x00,
    VIF_STCYCL = 0x01,
    VIF_OFFSET = 0x02,
    VIF_BASE = 0x03,
    VIF_ITOP = 0x04,
    VIF_STMOD = 0x05,
    VIF_MSKPATH3 = 0x06,
    VIF_MARK = 0x07,
    VIF_FLUSHE = 0x10,
    VIF_FLUSH = 0x11,
    VIF_FLUSHA = 0x13,
    VIF_MSCAL = 0x14,
    VIF_MSCALF = 0x15,
    VIF_MSCNT = 0x17,
    VIF_STMASK = 0x20,
    VIF_STROW = 0x30,
    VIF_STCOL = 0x31,
    VIF_MPG = 0x4A,
    VIF_DIRECT = 0x50,
    VIF_DIRECTHL = 0x51,
};

// §12.1332: ring of recent VU1 UNPACKs, dumped at the first illegal VIFcode so the immediately
// preceding unpack's cl/wl and actual advance are visible. File scope because the recording site
// (the UNPACK handler) and the reporting site (the opcode validator) are far apart in one function.
struct GSInternal_UnpRing
{
    uint32_t vn, vl, num, cl, wl, srcVec, wrVec, bpv, total, posBefore, posAfter;
};
static GSInternal_UnpRing g_unpRing[8] = {};
static uint32_t g_unpRingPos = 0u;

namespace
{
    constexpr uint8_t kGifFmtImage = 2u;

    uint32_t gifImageQwcFromTag(const uint8_t *data, uint32_t sizeBytes)
    {
        if (!data || sizeBytes < 16u)
            return 0u;

        uint64_t tagLo = 0u;
        std::memcpy(&tagLo, data, sizeof(tagLo));
        const uint8_t flg = static_cast<uint8_t>((tagLo >> 58) & 0x3u);
        if (flg != kGifFmtImage)
            return 0u;

        return static_cast<uint32_t>(tagLo & 0x7FFFu);
    }
}

void PS2Memory::processVIF0Data(uint32_t srcPhys, uint32_t sizeBytes)
{
    if (sizeBytes == 0u || srcPhys >= PS2_RAM_SIZE)
        return;

    const uint64_t requestedEnd = static_cast<uint64_t>(srcPhys) + static_cast<uint64_t>(sizeBytes);
    if (requestedEnd > static_cast<uint64_t>(PS2_RAM_SIZE))
        sizeBytes = PS2_RAM_SIZE - srcPhys;

    processVIF0Data(m_rdram + srcPhys, sizeBytes);
}

void PS2Memory::processVIF0Data(const uint8_t *data, uint32_t sizeBytes)
{
    if (sizeBytes == 0u)
        return;

    uint32_t pos = 0;
    while (pos + 4 <= sizeBytes)
    {
        uint32_t cmd = 0u;
        std::memcpy(&cmd, data + pos, sizeof(cmd));
        pos += 4u;

        const uint8_t opcode = static_cast<uint8_t>((cmd >> 24) & 0x7Fu);
        const uint16_t imm = static_cast<uint16_t>(cmd & 0xFFFFu);
        const uint8_t num = static_cast<uint8_t>((cmd >> 16) & 0xFFu);
        const bool irq = (cmd & 0x80000000u) != 0u;

        vif0_regs.code = cmd;
        vif0_regs.num = num;
        if (irq)
            vif0_regs.stat |= (1u << 11);

        if (opcode == VIF_NOP)
        {
            continue;
        }
        else if (opcode == VIF_STCYCL)
        {
            vif0_regs.cycle = imm;
            continue;
        }
        else if (opcode == VIF_ITOP)
        {
            vif0_regs.itops = imm & 0x3FFu;
            continue;
        }
        else if (opcode == VIF_STMOD)
        {
            vif0_regs.mode = imm & 3u;
            continue;
        }
        else if (opcode == VIF_MARK)
        {
            vif0_regs.mark = imm;
            vif0_regs.stat |= (1u << 6);
            continue;
        }
        else if (opcode == VIF_FLUSHE || opcode == VIF_FLUSH || opcode == VIF_FLUSHA)
        {
            continue;
        }
        else if (opcode == VIF_STMASK)
        {
            if (pos + 4u > sizeBytes)
                break;
            std::memcpy(&vif0_regs.mask, data + pos, sizeof(vif0_regs.mask));
            pos += 4u;
            continue;
        }
        else if (opcode == VIF_STROW)
        {
            if (pos + 16u > sizeBytes)
                break;
            std::memcpy(vif0_regs.row, data + pos, 16u);
            pos += 16u;
            continue;
        }
        else if (opcode == VIF_STCOL)
        {
            if (pos + 16u > sizeBytes)
                break;
            std::memcpy(vif0_regs.col, data + pos, 16u);
            pos += 16u;
            continue;
        }
        else if (opcode == VIF_MPG)
        {
            const uint32_t destAddr = static_cast<uint32_t>(imm & 0x1FFu) * 8u;
            const uint32_t instructionCount = (num == 0u) ? 256u : static_cast<uint32_t>(num);
            const uint32_t mpgBytes = instructionCount * 8u;
            uint32_t copyBytes = 0u;
            if (m_vu0Code && destAddr < PS2_VU0_CODE_SIZE && mpgBytes > 0u)
            {
                copyBytes = mpgBytes;
                if (destAddr + copyBytes > PS2_VU0_CODE_SIZE)
                    copyBytes = PS2_VU0_CODE_SIZE - destAddr;
                if (pos + copyBytes <= sizeBytes)
                {
                    std::memcpy(m_vu0Code + destAddr, data + pos, copyBytes);
                    markVU0CodeModified();
                }
            }

            pos += mpgBytes;
            if (pos > sizeBytes)
                break;
            continue;
        }
        else if ((opcode & 0x60u) == 0x60u)
        {
            const uint8_t vn = static_cast<uint8_t>((opcode >> 2) & 0x3u);
            const uint8_t vl = static_cast<uint8_t>(opcode & 0x3u);
            const int components = static_cast<int>(vn) + 1;
            int bitsPerComponent = 32;
            switch (vl)
            {
            case 0:
                bitsPerComponent = 32;
                break;
            case 1:
                bitsPerComponent = 16;
                break;
            case 2:
                bitsPerComponent = 8;
                break;
            case 3:
                bitsPerComponent = (vn == 3u) ? 4 : 16;
                break;
            default:
                break;
            }
            const int bitsPerVector = (vl == 3u && vn == 3u) ? 16 : (components * bitsPerComponent);
            uint32_t bytesPerVector = static_cast<uint32_t>((bitsPerVector + 7) / 8);
            const uint32_t writeVectorCount = (num == 0u) ? 256u : static_cast<uint32_t>(num);
            uint32_t cl = vif0_regs.cycle & 0xFFu;
            uint32_t wl = (vif0_regs.cycle >> 8) & 0xFFu;
            if (cl == 0u)
                cl = 1u;
            if (wl == 0u)
                wl = 1u;
            uint32_t sourceVectorCount = writeVectorCount;
            if (cl < wl)
            {
                const uint32_t fullBlocks = writeVectorCount / wl;
                uint32_t remainder = writeVectorCount % wl;
                if (remainder > cl)
                    remainder = cl;
                sourceVectorCount = fullBlocks * cl + remainder;
            }
            uint32_t totalBytes = sourceVectorCount * bytesPerVector;
            totalBytes = (totalBytes + 3u) & ~3u;

            if (m_vu0Data && pos + totalBytes <= sizeBytes && vl == 0u)
            {
                uint32_t vuAddr = static_cast<uint32_t>(imm & 0x3FFu);
                if ((imm & 0x8000u) != 0u)
                    vuAddr = (vuAddr + (vif0_regs.tops & 0x3FFu)) & 0x3FFu;
                const uint8_t *srcBase = data + pos;
                uint32_t srcIndex = 0u;
                for (uint32_t writeIndex = 0; writeIndex < writeVectorCount; ++writeIndex)
                {
                    const uint32_t cyclePos = writeIndex % wl;
                    const bool sourceAvailable = (cl >= wl) || (cyclePos < cl);
                    uint32_t destVec = (cl >= wl) ? ((vuAddr + (writeIndex / wl) * cl + cyclePos) & 0x3FFu)
                                                  : ((vuAddr + writeIndex) & 0x3FFu);
                    const uint32_t destOff = destVec * 16u;
                    if (destOff + 16u > PS2_VU0_DATA_SIZE)
                    {
                        if (sourceAvailable && srcIndex < sourceVectorCount)
                            ++srcIndex;
                        continue;
                    }
                    if (!sourceAvailable || srcIndex >= sourceVectorCount)
                        continue;
                    const uint8_t *srcVec = srcBase + srcIndex * bytesPerVector;
                    ++srcIndex;
                    uint32_t lanes[4] = {0u, 0u, 0u, 0u};
                    std::memcpy(lanes, m_vu0Data + destOff, sizeof(lanes));
                    const uint32_t limit = (components > 4) ? 4u : static_cast<uint32_t>(components);
                    for (uint32_t c = 0; c < limit; ++c)
                    {
                        uint32_t scalar = 0u;
                        std::memcpy(&scalar, srcVec + c * 4u, sizeof(scalar));
                        lanes[c] = scalar;
                    }
                    _mm_storeu_si128(reinterpret_cast<__m128i *>(m_vu0Data + destOff), _mm_loadu_si128(reinterpret_cast<const __m128i *>(lanes)));
                }
            }
            pos += totalBytes;
            if (pos > sizeBytes)
                break;
            continue;
        }
        else
        {
            break;
        }
    }
}

// S12.1530: EE physical source of the VIF1 packet currently being interpreted.
static uint32_t g_vif1SrcPhys = 0u;
static uint32_t g_vif1SrcBytes = 0u;

std::atomic<uint64_t> g_vifTracePresent{0u};       // set in ps2_runtime.cpp

// UNPACK without row addition and without fill cycles. That is nearly all of them. `out` is the 16 KB of VU1 data memory.
// Lanes a V2 or V3 format does not name keep their value, as in the general loop below. PS2X_UNPACKFAST=0 turns it off,
// PS2X_UNPACKFAST=2 runs both and reports a difference.
namespace
{
template <typename F> void unpackEach(uint8_t *out, const uint8_t *src, uint32_t stride, uint32_t at, uint32_t count, uint32_t cl, uint32_t wl, F &&write)
{
    for (uint32_t n = 0u, cycle = 0u; n < count; ++n, src += stride)
    {
        write(out + (at & 0x3FFu) * 16u, src); ++at;
        if (++cycle == wl) { cycle = 0u; at += cl - wl; }
    }
}
template <typename T> __m128i unpackLoad(const uint8_t *src) { T x; std::memcpy(&x, src, sizeof x); return sizeof(T) == 8u ? _mm_cvtsi64_si128((long long)x) : _mm_cvtsi32_si128((int)x); }
void unpackStore(uint8_t *to, __m128i v) { _mm_storeu_si128(reinterpret_cast<__m128i *>(to), v); }

bool unpackPlain(uint8_t *out, const uint8_t *src, uint32_t format, uint32_t at, uint32_t count, uint32_t cl, uint32_t wl, bool zero)
{
    const auto each = [&](uint32_t stride, auto &&write) { unpackEach(out, src, stride, at, count, cl, wl, write); return true; };
    const auto wide16 = [zero](__m128i v) { return zero ? _mm_cvtepu16_epi32(v) : _mm_cvtepi16_epi32(v); };
    const auto wide8 = [zero](__m128i v) { return zero ? _mm_cvtepu8_epi32(v) : _mm_cvtepi8_epi32(v); };
    switch (format)
    {
    case 0x0: return each(4u, [](uint8_t *to, const uint8_t *s) { unpackStore(to, _mm_shuffle_epi32(unpackLoad<uint32_t>(s), 0)); });
    case 0x1: return each(2u, [&](uint8_t *to, const uint8_t *s) { unpackStore(to, _mm_shuffle_epi32(wide16(unpackLoad<uint16_t>(s)), 0)); });
    case 0x2: return each(1u, [&](uint8_t *to, const uint8_t *s) { unpackStore(to, _mm_shuffle_epi32(wide8(unpackLoad<uint8_t>(s)), 0)); });
    case 0x4: return each(8u, [](uint8_t *to, const uint8_t *s) { std::memcpy(to, s, 8); });
    case 0x5: return each(4u, [&](uint8_t *to, const uint8_t *s) { _mm_storel_epi64(reinterpret_cast<__m128i *>(to), wide16(unpackLoad<uint32_t>(s))); });
    case 0x6: return each(2u, [&](uint8_t *to, const uint8_t *s) { _mm_storel_epi64(reinterpret_cast<__m128i *>(to), wide8(unpackLoad<uint16_t>(s))); });
    case 0x8: return each(12u, [](uint8_t *to, const uint8_t *s) { std::memcpy(to, s, 12); });
    case 0x9: return each(6u, [&](uint8_t *to, const uint8_t *s) { uint64_t x = 0u; std::memcpy(&x, s, 6); alignas(16) uint32_t v[4]; _mm_store_si128(reinterpret_cast<__m128i *>(v), wide16(_mm_cvtsi64_si128((long long)x))); std::memcpy(to, v, 12); });
    case 0xA: return each(3u, [&](uint8_t *to, const uint8_t *s) { uint32_t x = 0u; std::memcpy(&x, s, 3); alignas(16) uint32_t v[4]; _mm_store_si128(reinterpret_cast<__m128i *>(v), wide8(_mm_cvtsi32_si128((int)x))); std::memcpy(to, v, 12); });
    case 0xC:
        if (cl == wl && (at & 0x3FFu) + count <= 1024u) { std::memcpy(out + (at & 0x3FFu) * 16u, src, count * 16u); return true; }
        return each(16u, [](uint8_t *to, const uint8_t *s) { std::memcpy(to, s, 16); });
    case 0xD: return each(8u, [&](uint8_t *to, const uint8_t *s) { unpackStore(to, wide16(unpackLoad<uint64_t>(s))); });
    case 0xE: return each(4u, [&](uint8_t *to, const uint8_t *s) { unpackStore(to, wide8(unpackLoad<uint32_t>(s))); });
    case 0xF: return each(2u, [](uint8_t *to, const uint8_t *s) { uint16_t x; std::memcpy(&x, s, 2); unpackStore(to, _mm_setr_epi32(x & 31, x >> 5 & 31, x >> 10 & 31, x >> 15)); });
    default: return false;
    }
}

// The same with the write mask: two bits per lane and cycle choose the data, the row, the column of that cycle, or no write.
bool unpackMasked(uint8_t *out, const uint8_t *src, uint32_t format, uint32_t at, uint32_t count, uint32_t cl, uint32_t wl, bool zero, uint32_t mask, const uint32_t *row, const uint32_t *col)
{
    alignas(16) static uint8_t s_data[256 * 16]; const uint32_t kind = format >> 2;
    if (kind == 1u || kind == 2u)                               // V2 and V3 leave lanes as they are
        for (uint32_t n = 0u; n < count; ++n) std::memcpy(s_data + n * 16u, out + ((at + n / wl * cl + n % wl) & 0x3FFu) * 16u, 16);
    if (!unpackPlain(s_data, src, format, 0u, count, 1u, 1u, zero)) return false;
    __m128i take[4], keep[4], fixed[4]; const __m128i rows = _mm_loadu_si128(reinterpret_cast<const __m128i *>(row));
    for (uint32_t c = 0u; c < 4u; ++c)
    {
        const auto lanes = [&](uint32_t what) { const auto is = [&](uint32_t f) { return (mask >> ((c * 4u + f) * 2u) & 3u) == what ? -1 : 0; }; return _mm_setr_epi32(is(0), is(1), is(2), is(3)); };
        take[c] = lanes(0u); keep[c] = lanes(3u);
        fixed[c] = _mm_or_si128(_mm_and_si128(lanes(1u), rows), _mm_and_si128(lanes(2u), _mm_set1_epi32((int)col[c])));
    }
    for (uint32_t n = 0u, cycle = 0u; n < count; ++n)
    {
        __m128i *to = reinterpret_cast<__m128i *>(out + (at & 0x3FFu) * 16u); const uint32_t c = cycle < 3u ? cycle : 3u; ++at;
        _mm_storeu_si128(to, _mm_or_si128(fixed[c], _mm_or_si128(_mm_and_si128(take[c], _mm_load_si128(reinterpret_cast<const __m128i *>(s_data) + n)), _mm_and_si128(keep[c], _mm_loadu_si128(to)))));
        if (++cycle == wl) { cycle = 0u; at += cl - wl; }
    }
    return true;
}
}

void PS2Memory::processVIF1Data(uint32_t srcPhys, uint32_t sizeBytes)
{
    if (sizeBytes == 0u || srcPhys >= PS2_RAM_SIZE)
        return;

    const uint64_t requestedEnd = static_cast<uint64_t>(srcPhys) + static_cast<uint64_t>(sizeBytes);
    if (requestedEnd > static_cast<uint64_t>(PS2_RAM_SIZE))
        sizeBytes = PS2_RAM_SIZE - srcPhys;

    // S12.1530: REMEMBER THE EE PHYSICAL SOURCE OF THIS PACKET. S12.1529 found PCSX2 returns
    // zeros for VU1 memory but reads EE RAM correctly, so the microprogram must be compared
    // BEFORE its DMA into VU1 -- which means recording the EE address it is DMA-ing from.
    g_vif1SrcPhys = srcPhys;
    g_vif1SrcBytes = sizeBytes;
    // 12.2849: processVIF1Data has MULTIPLE call sites and only the ps2_memory.cpp one feeds
    // g_phVif1Ns. This one contains L952, the DIRECT site carrying 86.5% of GIF quadwords
    // (12.2848), which is why VIF1 did not contain directSubmit. 12.2839 removed this timer as a
    // "phantom fix" -- the phantom was the diagnosis, not the timer.
    {
        const auto _t0 = vifNow();
        processVIF1Data(m_rdram + srcPhys, sizeBytes);
        extern unsigned long long g_phVif1Ns, g_phVif1Calls;
        g_phVif1Ns += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
            vifNow() - _t0).count();
        ++g_phVif1Calls;
    }
}

void PS2Memory::processVIF1Data(const uint8_t *data, uint32_t sizeBytes)
{
    if (sizeBytes == 0u)
        return;

    // ===== PLAN 12.1853: HOW BIG IS ONE VIF1 TRANSFER? =====
    // 12.1852 showed the magenta uploads read from a source that advances by 0x7110 every time,
    // spanning ~28.8 MB across ~1,043 uploads -- on a 32 MB machine. Since the recorded address is
    // g_vif1SrcPhys + pos, that whole span is `pos` walking WITHIN ONE CALL. So the question is not
    // "what replays the packet" (nothing does; every read is from a fresh address) but "why is one
    // transfer this long". A DMA length that should be kilobytes and is instead megabytes makes the
    // interpreter march through unrelated RAM interpreting whatever it finds as VIFcodes and GIF
    // image data -- which is exactly the observed behaviour.
    {
        static std::atomic<uint32_t> s_vsMax{0u};
        static std::atomic<uint64_t> s_vsN{0ull}, s_vsBig{0ull};
        const uint64_t vsn = s_vsN.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        uint32_t prevMax = s_vsMax.load(std::memory_order_relaxed);
        while (sizeBytes > prevMax &&
               !s_vsMax.compare_exchange_weak(prevMax, sizeBytes, std::memory_order_relaxed))
        {
        }
        const bool big = (sizeBytes >= (1u << 20));          // >= 1 MB in a single VIF1 transfer
        const uint64_t nb = big ? (s_vsBig.fetch_add(1ull, std::memory_order_relaxed) + 1ull) : 0ull;
        if ((big && nb <= 8ull) || (vsn % 200000ull) == 0ull)
        {
            std::fprintf(stderr,
                         "%c[vifsize] #%llu sizeBytes=%u (%.2f MB) max=%u big(>=1MB)=%llu", 10,
                         (unsigned long long)vsn, sizeBytes,
                         (double)sizeBytes / 1048576.0,
                         (unsigned)s_vsMax.load(std::memory_order_relaxed),
                         (unsigned long long)s_vsBig.load(std::memory_order_relaxed));
            std::fflush(stderr);
        }
    }
    uint32_t pos = 0;

    while (pos + 4 <= sizeBytes)
    {
        if (m_vif1PendingPath2ImageQwc != 0u)
        {
            const uint32_t availableQw = (sizeBytes - pos) / 16u;
            if (availableQw == 0u)
            {
                break;
            }

            const uint32_t chunkQw = std::min<uint32_t>(m_vif1PendingPath2ImageQwc, availableQw);
            std::vector<uint8_t> imagePacket(16u + static_cast<size_t>(chunkQw) * 16u, 0u);
            const uint64_t imageTag =
                static_cast<uint64_t>(chunkQw & 0x7FFFu) |
                ((m_vif1PendingPath2ImageQwc == chunkQw) ? (1ull << 15) : 0ull) |
                (static_cast<uint64_t>(kGifFmtImage) << 58);
            std::memcpy(imagePacket.data(), &imageTag, sizeof(imageTag));
            std::memcpy(imagePacket.data() + 16u, data + pos, static_cast<size_t>(chunkQw) * 16u);
            // 12.1848: this site does NOT forward guest data -- it SYNTHESISES a GIF image tag
            // for the remainder of a transfer split across DMA chunks. It must be
            // distinguishable from the real DIRECT payload, because "the port invents this"
            // and "the guest sends this" need opposite fixes.
            g_ps2PktSrc = "vif1-cont";
            g_ps2PktSrcPhys = g_vif1SrcPhys + pos;
            submitGifPacket(GifPathId::Path2,
                            imagePacket.data(),
                            static_cast<uint32_t>(imagePacket.size()),
                            true,
                            m_vif1PendingPath2DirectHl);

            pos += chunkQw * 16u;
            m_vif1PendingPath2ImageQwc -= chunkQw;
            if (m_vif1PendingPath2ImageQwc == 0u)
            {
                m_vif1PendingPath2DirectHl = false;
            }
            continue;
        }

        uint32_t cmd;
        memcpy(&cmd, data + pos, 4);
        pos += 4;

        ++g_vifCodes;   // 12.2664
        uint8_t opcode = (cmd >> 24) & 0x7F;
        Ps2xVifOpTimer _vot(opcode);   // 12.2665: records on every exit path
        uint16_t imm = cmd & 0xFFFF;
        uint8_t num = (cmd >> 16) & 0xFF;
        const bool irq = (cmd & 0x80000000u) != 0u;

        // Â§12.1323: UNCONDITIONAL VIFCODE OPCODE HISTOGRAM (VU1 path). Counting is NOT gated --
        // only printing is. Â§12.1323 exists because two probes (UNPACKWATCH/UNPACKOVER) sat behind
        // inner conditions that never held, so their silence could not be told apart from "the
        // opcode never executed". A census whose COUNTER can be disarmed answers a different
        // question than the one asked.
        // One histogram answers four open items: does UNPACK ever run (Â§12.1323), which opcode
        // mis-advances `pos` (Â§12.1320), where valid content ends (Â§12.1322), does MSCAL fire
        // (Â§12.1317).
        {
            static uint64_t s_op[128] = {};
            static uint64_t s_total = 0ull, s_bad = 0ull, s_packets = 0ull;
            static uint32_t s_firstBadPos = 0xFFFFFFFFu;
            static uint32_t s_prevOpAtBad = 0xFFu;
            static uint32_t s_badCmd = 0u, s_prevPos = 0u, s_prevAdvance = 0u;
            static uint8_t s_prevOp = 0xFFu;
            if (g_vifCensusOn) { ++s_op[opcode & 0x7Fu]; ++s_total; }
            // 12.2650: the existing histogram's report is nested inside an anomaly branch that does
            // not fire on a healthy run, so the data was being collected and never shown. Periodic
            // unconditional dump, same gate.
            {
                if (g_vifCensusOn && s_total != 0ull && (s_total % 400000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[vifops] codes=%llu |", (unsigned long long)s_total);
                    for (uint32_t o = 0u; o < 128u; ++o)
                        if (s_op[o])
                            std::fprintf(stderr, " %02X:%.1f%%", o, 100.0 * (double)s_op[o] / (double)s_total);
                    std::fprintf(stderr, "\n");
                    std::fflush(stderr);
                }
            }
            // Rule (viii): assert the probe's own premise. An MPG immediate addresses VU1 micro
            // memory (16 KB = 2048 doublewords), so imm > 0x7FF is IMPOSSIBLE for a real MPG. The
            // first such code marks where the parse left valid content, and the opcode BEFORE it is
            // the one that mis-advanced.
            // Â§12.1329: trigger on the FIRST INVALID OPCODE, not the first bad MPG. The histogram
            // showed 0x2A x116, 0x37 x28, 0x3F x19 -- all illegal -- and `prevOpAtBad` was itself
            // 0x2A, i.e. the MPG alarm fired long after the parse had already left the rails. The
            // legal VIF set is 00-07, 10/11/13, 14/15/17, 20, 30/31, 4A, 50/51, 60-7F.
            const bool legalOp =
                (opcode <= 0x07u) || (opcode == 0x10u) || (opcode == 0x11u) || (opcode == 0x13u) ||
                (opcode == 0x14u) || (opcode == 0x15u) || (opcode == 0x17u) || (opcode == 0x20u) ||
                (opcode == 0x30u) || (opcode == 0x31u) || (opcode == 0x4Au) || (opcode == 0x50u) ||
                (opcode == 0x51u) || (opcode >= 0x60u);
            if (!legalOp || (opcode == VIF_MPG && imm > 0x7FFu))
            {
                ++s_bad;
                // §12.1334: confirm the DMAtag diagnosis across MANY packets, not one word. A single
                // word that happens to parse as a tag is weak; a run of them with valid IDs and sane
                // QWCs is not. Print the first 12 offenders with both decodings side by side.
                if (s_bad <= 12ull)
                {
                    static const bool s_dbg = [] {
                        const char *e = std::getenv("PS2X_VIFCENSUS");
                        return e != nullptr && e[0] != '0';
                    }();
                    if (s_dbg)
                    {
                        std::fprintf(stderr,
                                     "\n[badcode] n=%llu pos=%u cmd=0x%08X | asVIF op=0x%02X"
                                     " | asDMAtag ID=%u QWC=%u size=%u",
                                     (unsigned long long)s_bad, pos - 4u, cmd, opcode,
                                     (unsigned)((cmd >> 28) & 0x7u), (unsigned)(cmd & 0xFFFFu),
                                     sizeBytes);
                        // §12.1335: the CONTENT at the fault distinguishes the remaining
                        // explanations at a glance -- a fill pattern means uninitialised memory,
                        // MPEG-looking bytes mean the FMV path is routing through here, plausible
                        // VIF means a shift, and texture-looking data means a wrong source address.
                        const uint32_t base = (pos >= 36u) ? (pos - 36u) : 0u;
                        std::fprintf(stderr, "\n   [hex@%u]", base);
                        for (uint32_t h = 0u; h < 64u && (base + h) < sizeBytes; ++h)
                        {
                            if ((h & 15u) == 0u)
                                std::fprintf(stderr, "\n     %06u:", base + h);
                            std::fprintf(stderr, " %02X", data[base + h]);
                        }
                    }
                }
                if (s_firstBadPos == 0xFFFFFFFFu)
                {
                    s_firstBadPos = pos - 4u;
                    s_prevOpAtBad = s_prevOp;
                    s_badCmd = cmd;
                    s_prevAdvance = pos - 4u - s_prevPos;
                }
            }
            s_prevPos = pos - 4u;
            s_prevOp = opcode;
            // Â§12.1325: the histogram is now printed from the FIRST bad MPG onwards rather than at
            // an end-of-packet condition that desynced packets never reach. The bad code itself is
            // the event worth reporting, and it carries `prevOpAtBad` -- the opcode that mis-advanced.
            // §12.1331: the report trigger is DERIVED from the detect condition (`s_firstBadPos`
            // was just set by it), never restated. Restating it is how §12.1329's detector change
            // silently failed: the detector accepted any illegal opcode while the print still
            // demanded an MPG, so 1,415 abnormal exits produced ZERO census lines.
            if (s_bad == 1ull && s_firstBadPos == (pos - 4u))
            {
                ++s_packets;
                static const bool s_vc = [] {
                    const char *e = std::getenv("PS2X_VIFCENSUS");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_vc)
                {
                    std::fprintf(stderr, "\n[vifcensus] packets=%llu codes=%llu badMPG=%llu"
                                         " firstBadPos=%d prevOpAtBad=0x%02X prevAdvance=%u badCmd=0x%08X size=%u |",
                                 (unsigned long long)s_packets, (unsigned long long)s_total,
                                 (unsigned long long)s_bad,
                                 (s_firstBadPos == 0xFFFFFFFFu) ? -1 : (int)s_firstBadPos,
                                 s_prevOpAtBad, s_prevAdvance, s_badCmd, sizeBytes);
                    for (uint32_t o = 0u; o < 128u; ++o)
                        if (s_op[o])
                            std::fprintf(stderr, " %02X:%llu", o, (unsigned long long)s_op[o]);
                    // §12.1332: the last 8 UNPACKs, newest last. The one whose `posAfter` equals the
                    // position of this illegal code is the immediate predecessor -- and if its
                    // cl > wl, that is SKIPPING mode (spec: CL>=WL skips), which IS modelled here.
                    for (uint32_t u = 0u; u < 8u; ++u)
                    {
                        const GSInternal_UnpRing &r = g_unpRing[(g_unpRingPos + u) & 7u];
                        if (r.total == 0u && r.posAfter == 0u)
                            continue;
                        std::fprintf(stderr,
                                     "\n   [unp] vn=%u vl=%u num=%-3u cl=%-3u wl=%-3u %s"
                                     " wrVec=%-4u srcVec=%-4u bpv=%-2u total=%-6u pos %u->%u",
                                     r.vn, r.vl, r.num, r.cl, r.wl,
                                     (r.cl > r.wl) ? "SKIPPING(cl>wl)" : ((r.cl < r.wl) ? "FILLING(cl<wl)" : "normal        "),
                                     r.wrVec, r.srcVec, r.bpv, r.total, r.posBefore, r.posAfter);
                    }
                    std::fprintf(stderr, "\n");
                }
            }
        }

        // PS2X_VIFTRACE=<present>: every VIF1 code of three presents from there on, with the registers it uses (vif1trace.txt)
        {
            static const char *s_e = std::getenv("PS2X_VIFTRACE");
            static const uint64_t s_at = s_e ? std::strtoull(s_e, nullptr, 10) : 0u; static std::FILE *s_out = s_e ? std::fopen("vif1trace.txt", "w") : nullptr;
            if (s_out && g_vifTracePresent.load(std::memory_order_relaxed) - s_at < 3u)
            {
                std::fprintf(s_out, "%08x cycle %04x tops %03x mode %u mask %08x row %08x %08x %08x %08x col %08x %08x %08x %08x |", cmd, vif1_regs.cycle, vif1_regs.tops, vif1_regs.mode, vif1_regs.mask,
                             vif1_regs.row[0], vif1_regs.row[1], vif1_regs.row[2], vif1_regs.row[3], vif1_regs.col[0], vif1_regs.col[1], vif1_regs.col[2], vif1_regs.col[3]);
                for (uint32_t w = 0u; w < 8u && pos + w * 4u + 4u <= sizeBytes; ++w) { uint32_t x; std::memcpy(&x, data + pos + w * 4u, 4); std::fprintf(s_out, " %08x", x); }
                std::fprintf(s_out, " | after %x of %x\n", (unsigned)pos, (unsigned)sizeBytes); std::fflush(s_out);
            }
        }
        // Track most-recent command for VIFn_CODE emulation.
        vif1_regs.code = cmd;
        vif1_regs.num = num;
        if (irq)
            vif1_regs.stat |= (1u << 11); // INT

        if (opcode == VIF_NOP)
        {
            continue;
        }
        else if (opcode == VIF_STCYCL)
        {
            vif1_regs.cycle = imm;
            continue;
        }
        // Ã‚Â§12.1161: TOPS INVARIANT CHECK.
        //
        // 13% of unpacks start at an address that leaves no room (e.g. tops=1016 -> vuAddr=1023 for
        // a 14-vector transfer), and TOPS was seen taking 96/320/602/911/1016 -- far more values
        // than a DOUBLE BUFFER can legitimately have. TOPS must always be one of exactly two:
        //     tops == base            (DBF cleared)
        //     tops == (base+ofst)&0x3FF (DBF set)
        // Ã‚Â§12.1157 checked this code's STRUCTURE and found it plausible; the VALUES were never
        // checked. Assert the invariant at every writer so the first violation names its writer,
        // instead of inferring from downstream damage.
#define VIF1_TOPS_CHECK(where)                                                                     \
        do {                                                                                       \
            static const bool s_tc = [] {                                                          \
                const char *e = std::getenv("PS2X_TOPSCHECK");                                      \
                return e != nullptr && e[0] != '0';                                                 \
            }();                                                                                   \
            if (s_tc) {                                                                            \
                const uint32_t b_ = vif1_regs.base & 0x3FFu;                                        \
                const uint32_t o_ = vif1_regs.ofst & 0x3FFu;                                        \
                const uint32_t t_ = vif1_regs.tops & 0x3FFu;                                        \
                const bool ok_ = (t_ == b_) || (t_ == ((b_ + o_) & 0x3FFu));                        \
                static std::atomic<uint32_t> s_n_{0u}, s_bad_{0u};                                  \
                if (!ok_) s_bad_.fetch_add(1u, std::memory_order_relaxed);                          \
                const uint32_t k_ = s_n_.fetch_add(1u, std::memory_order_relaxed) + 1u;             \
                if (k_ <= 8u || (!ok_ && (s_bad_.load(std::memory_order_relaxed) % 100u) == 1u))    \
                    std::fprintf(stderr,                                                            \
                        "\n[tops] k=%u bad=%u @%s base=%u ofst=%u tops=%u top=%u dbf=%u %s\n",       \
                        k_, s_bad_.load(std::memory_order_relaxed), (where), b_, o_, t_,             \
                        (unsigned)(vif1_regs.top & 0x3FFu),                                          \
                        (unsigned)((vif1_regs.stat >> 7) & 1u),                                      \
                        ok_ ? "" : "<<< INVARIANT VIOLATED");                                        \
            }                                                                                       \
        } while (0)

        else if (opcode == VIF_OFFSET)
        {
            // VIF double-buffer setup. OFFSET clears DBF and resets TOPS to BASE.
            // Do not rewrite BASE from the previous TOPS value.
            vif1_regs.ofst = imm & 0x3FFu;
            vif1_regs.tops = vif1_regs.base & 0x3FFu;
            vif1_regs.stat &= ~(1u << 7); // clear DBF
            VIF1_TOPS_CHECK("OFFSET");
            continue;
        }
        else if (opcode == VIF_BASE)
        {
            // BASE only updates the base register. TOPS changes on OFFSET/MSCAL.
            vif1_regs.base = imm & 0x3FFu;
            VIF1_TOPS_CHECK("BASE");
            continue;
        }
        else if (opcode == VIF_ITOP)
        {
            // ITOP VIFcode writes pending ITOPS; VU XITOP observes it after MSCAL/MSCNT.
            vif1_regs.itops = imm & 0x3FFu;
            continue;
        }
        else if (opcode == VIF_STMOD)
        {
            vif1_regs.mode = imm & 3u;
            continue;
        }
        else if (opcode == VIF_MSKPATH3)
        {
            // VIF command docs: MSKPATH3 uses IMMEDIATE bit 15.
            const bool wasMasked = m_path3Masked;
            m_path3Masked = (imm & 0x8000u) != 0u;
            if (wasMasked && !m_path3Masked)
                flushMaskedPath3Packets();
            continue;
        }
        else if (opcode == VIF_MARK)
        {
            vif1_regs.mark = imm;
            vif1_regs.stat |= (1u << 6); // MRK
            continue;
        }
        else if (opcode == VIF_FLUSHE || opcode == VIF_FLUSH || opcode == VIF_FLUSHA)
        {
            continue;
        }
        else if (opcode == VIF_MSCAL || opcode == VIF_MSCALF)
        {
            uint32_t startPC = (uint32_t)imm * 8u;

        // §12.1486: DOES THE MICROPROGRAM KEEP BEING STARTED AFTER GEOMETRY STOPS?
        // §12.1485 showed VIF packet processing continues past the last triangle (tristrip
        // freezes at 2,982, deterministic across three runs) -- so the guest is still sending.
        // This separates "MSCAL stops" from "MSCAL runs but its output is lost". Written to
        // stderr so it INTERLEAVES BY LINE with [tristrip] and needs no cross-file join
        // (rule cmxvii). Gated by PS2X_VUTRACE, default OFF.
        {
            static const bool s_vt = []() {
                const char *e = std::getenv("PS2X_VUTRACE");
                return e != nullptr && e[0] != '\0' && e[0] != '0';
            }();
            if (s_vt)
            {
                static std::atomic<uint64_t> s_mscal{0ull};
                const uint64_t mk = s_mscal.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                // S12.1555: AN UNCONDITIONAL HISTOGRAM OF DISTINCT ENTRY POINTS.
                // S12.1554 sampled four start addresses from 46 printed lines representing ~8,400 MSCALs and
                // explicitly could not claim the set was complete -- a rare fifth entry would be invisible.
                // Count every startPC into a small table and print the WHOLE table, so the set is measured
                // rather than sampled (rules cmxli, mxxv).
                {
                    static uint32_t s_pcTab[16] = {0u};
                    static unsigned long long s_pcCnt[16] = {0ull};
                    static unsigned long long s_pcOther = 0ull;
                    unsigned slot = 16u;
                    for (unsigned i = 0u; i < 16u; ++i)
                        if (s_pcCnt[i] != 0ull && s_pcTab[i] == startPC) { slot = i; break; }
                    if (slot == 16u)
                        for (unsigned i = 0u; i < 16u; ++i)
                            if (s_pcCnt[i] == 0ull) { s_pcTab[i] = startPC; slot = i; break; }
                    if (slot < 16u) ++s_pcCnt[slot]; else ++s_pcOther;
                    if ((mk % 2000ull) == 0ull)
                    {
                        std::fprintf(stderr, "\n[mscalh] totalMSCAL=%llu | distinct entry points:",
                                     (unsigned long long)mk);
                        for (unsigned i = 0u; i < 16u; ++i)
                            if (s_pcCnt[i] != 0ull)
                                std::fprintf(stderr, " 0x%X=%llu", s_pcTab[i], s_pcCnt[i]);
                        std::fprintf(stderr, " | overflow=%llu\n", s_pcOther);
                        std::fflush(stderr);
                    }
                }
                // Print often enough that the count is READ, not inferred (rule cmxiii --
                // this document has misread a throttle as a total four times).
                if (mk <= 4ull || (mk % 200ull) == 0ull)
                {
                    std::fprintf(stderr, "[mscal] #%llu startPC=0x%X\n",
                                 (unsigned long long)mk, startPC);
                    std::fflush(stderr);
                }
            }
        }

            // Values visible to the VU program for this MSCAL.
            // DobieStation semantics: ITOP = ITOPS; TOP = current TOPS;
            // then TOPS/DBF are prepared for the next buffer.
            const uint32_t runTop = vif1_regs.tops & 0x3FFu;
            const uint32_t runItop = vif1_regs.itops & 0x3FFu;
            vif1_regs.top = runTop;
            vif1_regs.itop = runItop;

            const bool dbf = (vif1_regs.stat & (1u << 7)) != 0u;
            if (dbf)
                vif1_regs.tops = vif1_regs.base & 0x3FFu;
            else
                vif1_regs.tops = (vif1_regs.base + vif1_regs.ofst) & 0x3FFu;
            VIF1_TOPS_CHECK("MSCAL");
            vif1_regs.stat ^= (1u << 7); // toggle DBF

            if (m_vu1MscalCallback)
            {
                // ===== [vutime] PLAN 12.2210 =====
                // 12.2209 ruled out the frame governor and the software rasteriser as the port's
                // bottleneck by A/B. VU1 is a per-instruction interpreter (5,695 lines, switch(op))
                // driven from here by MSCAL. This times the microprogram directly instead of
                // inferring: wall-clock inside the callback vs wall-clock since the first MSCAL.
                static const bool s_vt = []() {
                    const char *e = std::getenv("PS2X_VUTIME");
                        return e != nullptr && e[0] != '0';
                }();
                // ===== [vustub] PLAN 12.2226 =====
                // 12.2225: removing the whole rasteriser saves only 54% at the late segment, so 46%
                // is NOT the GS. VU1 is the largest candidate. Same stub protocol, same valid
                // metric ([hostfps]) that settled the GS ladder.
                static const bool s_vustub = []() {
                    const char *e = std::getenv("PS2X_VUSTUB");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_vustub) { /* skip the microprogram entirely */ }
                else if (!s_vt) { m_vu1MscalCallback(startPC, runTop, runItop); }
                else
                {
                    using clk = std::chrono::steady_clock;
                    static std::atomic<uint64_t> s_ns{0ull}, s_n{0ull}, s_rep{0ull};
                    static const clk::time_point s_t0 = clk::now();
                    const clk::time_point a = clk::now();
                    { ps2x::SelfScope _msc(&g_selfMscal);   // 12.3121: charges mscal ONLY the
                      m_vu1MscalCallback(startPC, runTop, runItop); }   // time not spent in xgkick
                    const uint64_t d = (uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(clk::now() - a).count();
                    g_phMscalNs += d; ++g_phMscalCalls;
                    const uint64_t tot = s_ns.fetch_add(d, std::memory_order_relaxed) + d;
                    const uint64_t n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                    if ((n % 20000ull) == 0ull && s_rep.fetch_add(1ull) < 30ull)
                    {
                        const uint64_t wall = (uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(clk::now() - s_t0).count();
                        std::fprintf(stderr, "[vutime] mscal=%llu  inVU1=%.2f s  wall=%.2f s  -> %.1f%% of runtime\n",
                                     (unsigned long long)n, tot/1e9, wall/1e9, 100.0*(double)tot/(double)(wall?wall:1));
                    }
                }
            }
            continue;
        }
        else if (opcode == VIF_MSCNT)
        {
            const uint32_t runTop = vif1_regs.tops & 0x3FFu;
            const uint32_t runItop = vif1_regs.itops & 0x3FFu;
            vif1_regs.top = runTop;
            vif1_regs.itop = runItop;

            const bool dbf = (vif1_regs.stat & (1u << 7)) != 0u;
            if (dbf)
                vif1_regs.tops = vif1_regs.base & 0x3FFu;
            else
                vif1_regs.tops = (vif1_regs.base + vif1_regs.ofst) & 0x3FFu;
            VIF1_TOPS_CHECK("MSCAL");
            vif1_regs.stat ^= (1u << 7); // toggle DBF

            if (m_vu1MscntCallback)
                m_vu1MscntCallback(runTop, runItop);
            continue;
        }
        else if (opcode == VIF_STMASK)
        {
            if (pos + 4 > sizeBytes)
                break;
            uint32_t maskValue = 0;
            std::memcpy(&maskValue, data + pos, sizeof(maskValue));
            vif1_regs.mask = maskValue;
            pos += 4;
            continue;
        }
        else if (opcode == VIF_STROW)
        {
            if (pos + 16 > sizeBytes)
                break;
            std::memcpy(vif1_regs.row, data + pos, 16);
            pos += 16;
            continue;
        }
        else if (opcode == VIF_STCOL)
        {
            if (pos + 16 > sizeBytes)
                break;
            std::memcpy(vif1_regs.col, data + pos, 16);
            pos += 16;
            continue;
        }
        else if (opcode == VIF_MPG)
        {
            // S12.1530: the microprogram's EE RAM address, its size, and a cheap fingerprint,
            // so the SAME bytes can be read out of PCSX2 (EE RAM reads work; VU memory does not).
            {
                static const bool s_on = [] {
                    const char *e = std::getenv("PS2X_MPGSRC");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_on)
                {
                    static unsigned long long s_n = 0ull;
                    const uint32_t cnt = (num == 0u) ? 256u : (uint32_t)num;
                    const uint32_t bytes = cnt * 8u;
                    uint32_t h = 2166136261u;
                    for (uint32_t k = 0u; k < bytes && (pos + k) < sizeBytes; ++k)
                    { h ^= data[pos + k]; h *= 16777619u; }
                    if (++s_n <= 24ull || (s_n % 500ull) == 0ull)
                        std::fprintf(stderr,
                                     "\n[mpgsrc] #%llu **eeSrc=0x%08X** pktBytes=%u pktOff=%u"
                                     " -> vuDest=0x%04X mpgBytes=%u fnv=0x%08X\n",
                                     s_n, g_vif1SrcPhys + pos, g_vif1SrcBytes, pos,
                                     (unsigned)(imm * 8u), bytes, h);
                }
            }
            uint32_t destAddr = (uint32_t)imm * 8u;
            // VIF MPG semantics: NUM==0 means 256 instructions (2048 bytes).
            // MPG payload is instruction-packed and should not be QW-aligned.
            const uint32_t instructionCount = (num == 0u) ? 256u : static_cast<uint32_t>(num);
            const uint32_t mpgBytes = instructionCount * 8u;
            // Ã‚Â§12.1147: VU1 MICRO-MEMORY UPLOAD CENSUS.
            //
            // VU1 is executing all-ones garbage 91,371 times per run (Ã‚Â§12.1146: instruction
            // 0xfffffff8/0xfffffffb at pc 0x7a0/0xb50/0x660/...), which is the signature of
            // uninitialised micro memory, and nothing is drawn into the framebuffer the display
            // circuit is correctly reading from. Three candidate failures must be SEPARATED before
            // anything is changed:
            //   (a) MPG never runs           -> uploads == 0
            //   (b) MPG runs but is SKIPPED  -> the `pos + copyBytes <= sizeBytes` guard below
            //                                   silently drops a payload split across packets
            //   (c) MPG runs to the wrong    -> uploads land in a destAddr range that does not
            //       address                     cover the pcs VU1 faults at
            // Report all three positively (rule dccxiv: never infer from a probe's silence), as a
            // RATE plus a running coverage range, and ALWAYS announce a skip -- a silent skip here
            // is indistinguishable from a successful upload in every existing log.
            {
                static const bool s_mpg = [] {
                    const char *e = std::getenv("PS2X_MPGCENSUS");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_mpg)
                {
                    static std::atomic<uint32_t> s_seen{0u}, s_copied{0u}, s_skipped{0u};
                    static std::atomic<uint32_t> s_lo{0xFFFFFFFFu}, s_hi{0u};
                    static std::atomic<uint64_t> s_bytes{0ull};
                    const uint32_t k = s_seen.fetch_add(1u, std::memory_order_relaxed) + 1u;
                    const bool wouldSkip = !(m_vu1Code && destAddr < PS2_VU1_CODE_SIZE && mpgBytes > 0) ||
                                           (pos + std::min(mpgBytes, (destAddr < PS2_VU1_CODE_SIZE)
                                                                        ? (PS2_VU1_CODE_SIZE - destAddr)
                                                                        : 0u) > sizeBytes);
                    if (wouldSkip) s_skipped.fetch_add(1u, std::memory_order_relaxed);
                    else
                    {
                        s_copied.fetch_add(1u, std::memory_order_relaxed);
                        s_bytes.fetch_add(mpgBytes, std::memory_order_relaxed);
                        uint32_t cur = s_lo.load(std::memory_order_relaxed);
                        while (destAddr < cur && !s_lo.compare_exchange_weak(cur, destAddr)) {}
                        const uint32_t end = destAddr + mpgBytes;
                        cur = s_hi.load(std::memory_order_relaxed);
                        while (end > cur && !s_hi.compare_exchange_weak(cur, end)) {}
                    }
                    if (k <= 4u || wouldSkip || (k % 200u) == 0u)
                        std::fprintf(stderr,
                                     "\n[mpg] k=%u copied=%u skipped=%u bytes=%llu dest=0x%X num=%u"
                                     " mpgBytes=%u pos=%u size=%u range=[0x%X..0x%X] %s\n",
                                     k, s_copied.load(), s_skipped.load(),
                                     (unsigned long long)s_bytes.load(),
                                     destAddr, num, mpgBytes, pos, sizeBytes,
                                     s_lo.load(), s_hi.load(),
                                     wouldSkip ? "<<< SKIPPED (payload truncated)" : "");
                }
            }
            if (m_vu1Code && destAddr < PS2_VU1_CODE_SIZE && mpgBytes > 0)
            {
                uint32_t copyBytes = mpgBytes;
                if (destAddr + copyBytes > PS2_VU1_CODE_SIZE)
                    copyBytes = PS2_VU1_CODE_SIZE - destAddr;
                if (pos + copyBytes <= sizeBytes)
                {
                    std::memcpy(m_vu1Code + destAddr, data + pos, copyBytes);
                    markVU1CodeModified();
                }
            }
            pos += mpgBytes;
            if (pos > sizeBytes)
                break;
            continue;
        }
        else if (opcode == VIF_DIRECT || opcode == VIF_DIRECTHL)
        {
            uint32_t qwCount = imm;
            if (qwCount == 0)
                qwCount = 65536;
            const uint32_t availableQw = (sizeBytes - pos) / 16u;
            const bool truncated = qwCount > availableQw;
            if (qwCount > availableQw)
                qwCount = availableQw;

            if (qwCount > 0)
            {
                const bool directHl = (opcode == VIF_DIRECTHL);
                g_ps2PktSrc = "vif1-direct";
                g_ps2PktSrcPhys = g_vif1SrcPhys + pos;
                { extern thread_local unsigned long long g_rasterNsTL;   // 12.2842
                  const unsigned long long _sr0 = g_rasterNsTL;
                  const auto _d0 = vifNow();
                  { ps2x::SelfScope _dself(&g_selfDirect);   // 12.3121
                    submitGifPacket(GifPathId::Path2, data + pos, qwCount * 16, true, directHl); }
                  g_directNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                      vifNow() - _d0).count();
                  { extern unsigned long long g_directNoRasNs;
                    const unsigned long long _sd = (unsigned long long)std::chrono::duration_cast<
                        std::chrono::nanoseconds>(vifNow() - _d0).count();
                    const unsigned long long _sx = g_rasterNsTL - _sr0;
                    g_directNoRasNs += (_sd > _sx) ? (_sd - _sx) : 0ull; }
                  g_directQw += qwCount; ++g_directN; }

                const uint32_t imageQw = gifImageQwcFromTag(data + pos, qwCount * 16u);
                if (imageQw != 0u)
                {
                    const uint32_t inlineImageQw = (qwCount > 0u) ? (qwCount - 1u) : 0u;
                    if (imageQw > inlineImageQw)
                    {
                        m_vif1PendingPath2ImageQwc = imageQw - inlineImageQw;
                        m_vif1PendingPath2DirectHl = directHl;
                    }
                }
            }

            pos += qwCount * 16;
            if (truncated)
            {
                pos = sizeBytes;
                break;
            }
            continue;
        }
        else if ((opcode & 0x60) == 0x60)
        {
          Ps2xUnpackTimer _tu;   // 12.2663: records on EVERY exit path
            uint8_t vn = (opcode >> 2) & 0x3;
            uint8_t vl = opcode & 0x3;
            const bool maskEnable = (opcode & 0x10u) != 0u;
            int components = vn + 1;
            int bitsPerComponent = 32;
            switch (vl)
            {
            case 0:
                bitsPerComponent = 32;
                break;
            case 1:
                bitsPerComponent = 16;
                break;
            case 2:
                bitsPerComponent = 8;
                break;
            case 3:
                bitsPerComponent = (vn == 3) ? 4 : 16;
                break;
            default:
                break;
            }
            int bitsPerVector = (vl == 3 && vn == 3) ? 16 : (components * bitsPerComponent);
            uint32_t bytesPerVector = (bitsPerVector + 7) / 8;
            // UNPACK semantics: NUM is 8-bit and NUM==0 means 256 vectors (writes).
            const uint32_t writeVectorCount = (num == 0u) ? 256u : static_cast<uint32_t>(num);

            // STCYCL controls write cycles for UNPACK.
            uint32_t cl = vif1_regs.cycle & 0xFFu;
            uint32_t wl = (vif1_regs.cycle >> 8) & 0xFFu;
            if (cl == 0u)
                cl = 1u;
            if (wl == 0u)
                wl = 1u;

            uint32_t sourceVectorCount = writeVectorCount;
            if (cl < wl)
            {
                const uint32_t fullBlocks = writeVectorCount / wl;
                uint32_t remainder = writeVectorCount % wl;
                if (remainder > cl)
                    remainder = cl;
                sourceVectorCount = fullBlocks * cl + remainder;
            }

            uint32_t totalBytes = sourceVectorCount * bytesPerVector;
            totalBytes = (totalBytes + 3) & ~3u;

            uint32_t vuAddr = (uint32_t)imm & 0x3FFu;
            if ((imm & 0x8000u) != 0u)
                vuAddr = (vuAddr + (vif1_regs.tops & 0x3FFu)) & 0x3FFu;

            const bool zeroExtend = (imm & 0x4000u) != 0u;

            // Ã‚Â§12.1160: IS THE WRAPPING UNPACK OVER-LONG, OR MIS-STARTED?
            //
            // An unpack starting near the top of VU1 data memory wraps via
            // `destVec = (vuAddr + writeIndex) & 0x3FF` into the LOW qwords and overwrites the
            // XGKICK pointer slots at qw36/qw81 -- which UNPACK itself had earlier filled correctly
            // (qw36.Y = 0x2D0 = 720, a valid pointer). Wrapping alone is not proof of a bug: VU1
            // data memory is 1024 qwords and hardware masks too. What decides it is whether the
            // transfer's DECLARED LENGTH fits in the space from its start address:
            //     vuAddr + writeVectorCount > 1024  -> the transfer is longer than the memory it
            //                                          was aimed at = a real defect (NUM/cl/wl), and
            //                                          its surplus is landing on live data
            //     fits                              -> the start address or the ordering is at fault
            // Reported per unpack (not per write) so the two are never conflated.
            {
                static const bool s_ov = [] {
                    const char *e = std::getenv("PS2X_UNPACKOVER");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_ov)
                {
                    const uint32_t endVec = vuAddr + writeVectorCount;
                    const bool overruns = endVec > 1024u;
                    static std::atomic<uint32_t> s_n{0u}, s_over{0u};
                    if (overruns) s_over.fetch_add(1u, std::memory_order_relaxed);
                    const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
                    if (k <= 8u || (overruns && (s_over.load(std::memory_order_relaxed) % 200u) == 1u))
                        std::fprintf(stderr,
                                     "\n[unpackov] k=%u over=%u vuAddr=%u num=%u wvc=%u svc=%u end=%u"
                                     " cl=%u wl=%u vn=%u vl=%u imm=0x%04X tops=%u %s\n",
                                     k, s_over.load(std::memory_order_relaxed), vuAddr,
                                     (unsigned)num, writeVectorCount, sourceVectorCount, endVec,
                                     cl, wl, (unsigned)vn, (unsigned)vl, (unsigned)imm,
                                     (vif1_regs.tops & 0x3FFu),
                                     overruns ? "<<< OVERRUNS 1024, WRAPS OVER LOW MEMORY" : "");
                }
            }

            static const int s_fast = [] { const char *e = std::getenv("PS2X_UNPACKFAST"); return e != nullptr ? std::atoi(e) : 1; }();
            const bool plain = s_fast != 0 && cl >= wl && (vif1_regs.mode & 3u) % 3u == 0u && m_vu1Data && totalBytes > 0 && pos + totalBytes <= sizeBytes;
            const auto direct = [&](uint8_t *out)
            {
                if (maskEnable) return unpackMasked(out, data + pos, opcode & 0xFu, vuAddr, writeVectorCount, cl, wl, zeroExtend, vif1_regs.mask, vif1_regs.row, vif1_regs.col);
                return unpackPlain(out, data + pos, opcode & 0xFu, vuAddr, writeVectorCount, cl, wl, zeroExtend);
            };
            static uint8_t s_twin[PS2_VU1_DATA_SIZE];
            if (plain && s_fast == 2) std::memcpy(s_twin, m_vu1Data, sizeof s_twin);
            const bool done = plain && s_fast == 1 && direct(m_vu1Data), twin = plain && s_fast == 2 && direct(s_twin);

            if (!done && m_vu1Data && totalBytes > 0 && pos + totalBytes <= sizeBytes)
            {
                const uint8_t *srcBase = data + pos;
                uint32_t srcIndex = 0u;
                for (uint32_t writeIndex = 0; writeIndex < writeVectorCount; ++writeIndex)
                {
                    const uint32_t cyclePos = writeIndex % wl;
                    const bool sourceAvailable = (cl >= wl) || (cyclePos < cl);

                    uint32_t destVec = 0;
                    if (cl >= wl)
                    {
                        destVec = (vuAddr + (writeIndex / wl) * cl + cyclePos) & 0x3FFu;
                    }
                    else
                    {
                        destVec = (vuAddr + writeIndex) & 0x3FFu;
                    }

                    uint32_t destOff = destVec * 16u;
                    if (destOff + 16u > PS2_VU1_DATA_SIZE)
                    {
                        if (sourceAvailable && srcIndex < sourceVectorCount)
                            ++srcIndex;
                        continue;
                    }

                    uint32_t lanes[4] = {0u, 0u, 0u, 0u};
                    std::memcpy(lanes, m_vu1Data + destOff, sizeof(lanes));
                    uint32_t decompressed[4] = {lanes[0], lanes[1], lanes[2], lanes[3]};
                    bool decoded = false;

                    const uint8_t *srcVec = nullptr;
                    if (sourceAvailable && srcIndex < sourceVectorCount)
                    {
                        srcVec = srcBase + srcIndex * bytesPerVector;
                        ++srcIndex;
                        decoded = true;
                    }

                    auto extend16 = [&](uint16_t raw) -> uint32_t
                    {
                        if (zeroExtend)
                            return static_cast<uint32_t>(raw);
                        return static_cast<uint32_t>(static_cast<int32_t>(static_cast<int16_t>(raw)));
                    };

                    auto extend8 = [&](uint8_t raw) -> uint32_t
                    {
                        if (zeroExtend)
                            return static_cast<uint32_t>(raw);
                        return static_cast<uint32_t>(static_cast<int32_t>(static_cast<int8_t>(raw)));
                    };

                    bool handledFormat = true;
                    if (!decoded)
                    {
                        handledFormat = false;
                    }
                    else if (vl == 0u)
                    {
                        if (components == 1)
                        {
                            uint32_t scalar = 0;
                            std::memcpy(&scalar, srcVec, sizeof(scalar));
                            decompressed[0] = scalar;
                            decompressed[1] = scalar;
                            decompressed[2] = scalar;
                            decompressed[3] = scalar;
                        }
                        else
                        {
                            const uint32_t limit = (components > 4) ? 4u : static_cast<uint32_t>(components);
                            for (uint32_t c = 0; c < limit; ++c)
                            {
                                uint32_t scalar = 0;
                                std::memcpy(&scalar, srcVec + c * 4u, sizeof(scalar));
                                decompressed[c] = scalar;
                            }
                        }
                    }
                    else if (vl == 1u)
                    {
                        if (components == 1)
                        {
                            uint16_t raw = 0;
                            std::memcpy(&raw, srcVec, sizeof(raw));
                            const uint32_t scalar = extend16(raw);
                            decompressed[0] = scalar;
                            decompressed[1] = scalar;
                            decompressed[2] = scalar;
                            decompressed[3] = scalar;
                        }
                        else
                        {
                            const uint32_t limit = (components > 4) ? 4u : static_cast<uint32_t>(components);
                            for (uint32_t c = 0; c < limit; ++c)
                            {
                                uint16_t raw = 0;
                                std::memcpy(&raw, srcVec + c * 2u, sizeof(raw));
                                decompressed[c] = extend16(raw);
                            }
                        }
                    }
                    else if (vl == 2u)
                    {
                        if (components == 1)
                        {
                            const uint32_t scalar = extend8(srcVec[0]);
                            decompressed[0] = scalar;
                            decompressed[1] = scalar;
                            decompressed[2] = scalar;
                            decompressed[3] = scalar;
                        }
                        else
                        {
                            const uint32_t limit = (components > 4) ? 4u : static_cast<uint32_t>(components);
                            for (uint32_t c = 0; c < limit; ++c)
                            {
                                decompressed[c] = extend8(srcVec[c]);
                            }
                        }
                    }
                    else if (vl == 3u && vn == 3u)
                    {
                        // V4-5: packed color-like format in a single 16-bit value.
                        uint16_t packed = 0;
                        std::memcpy(&packed, srcVec, sizeof(packed));
                        decompressed[0] = packed & 0x1Fu;
                        decompressed[1] = (packed >> 5) & 0x1Fu;
                        decompressed[2] = (packed >> 10) & 0x1Fu;
                        decompressed[3] = (packed >> 15) & 0x01u;
                    }
                    else
                    {
                        handledFormat = false;
                    }

                    // Unknown compressed format fallback: preserve legacy raw-copy behavior.
                    if (!handledFormat && decoded && !maskEnable && (vif1_regs.mode == 0u || vif1_regs.mode == 3u))
                    {
                        uint32_t copyBytes = (bytesPerVector < 16u) ? bytesPerVector : 16u;
                        std::memcpy(m_vu1Data + destOff, srcVec, copyBytes);
                        continue;
                    }

                    const bool canAdd = (vl != 3u || vn != 3u);
                    const uint32_t mode = vif1_regs.mode & 3u;
                    const uint32_t colIdx = (cyclePos > 3u) ? 3u : cyclePos;
                    const uint32_t maskCycle = (cyclePos > 3u) ? 3u : cyclePos;

                    for (uint32_t field = 0u; field < 4u; ++field)
                    {
                        uint32_t maskSpec = 0u;
                        if (maskEnable)
                        {
                            const uint32_t shift = ((maskCycle * 4u) + field) * 2u;
                            maskSpec = (vif1_regs.mask >> shift) & 0x3u;
                        }

                        // In fill-write cycles with suspended source reads, treat raw-data selections as row-fill.
                        if (!decoded && maskSpec == 0u)
                            maskSpec = 1u;

                        uint32_t writeVal = lanes[field];
                        if (maskSpec == 0u)
                        {
                            if (handledFormat)
                            {
                                writeVal = decompressed[field];
                                if (canAdd && (mode == 1u || mode == 2u))
                                {
                                    writeVal = writeVal + vif1_regs.row[field];
                                    if (mode == 2u)
                                        vif1_regs.row[field] = writeVal;
                                }
                            }
                        }
                        else if (maskSpec == 1u)
                        {
                            writeVal = vif1_regs.row[field];
                        }
                        else if (maskSpec == 2u)
                        {
                            writeVal = vif1_regs.col[colIdx];
                        }
                        else
                        {
                            continue; // write-protect
                        }

                        lanes[field] = writeVal;
                    }

                    // Ã‚Â§12.1158: WHO WRITES THE TWO QWORDS THE XGKICK POINTER IS LOADED FROM?
                    //
                    // The microprogram reads its XGKICK address via
                    //   ILW vi10,(vi00+81).W  and  ILW vi10,(vi00+36).Y
                    // and those slots were measured holding 0x00000000 and 0x47825343 -- a FLOAT,
                    // not an address (Ã‚Â§12.1158). Log every UNPACK write that lands on qword 36 or
                    // 81, with the full addressing context, so the responsible unpack is named
                    // rather than inferred: if the write that should place an address there is
                    // going somewhere else, vuAddr / tops / cl / wl is where it diverges.
                    // §12.1345: the guard below was `destVec == 36 || destVec == 81`, and it never
                    // fired -- which MEANS no UNPACK writes the XGKICK pointer slots. Track the
                    // range that IS written so the miss can be characterised: a constant offset
                    // from 36/81 implicates the TOPS/double-buffer base; 36/81 lying outside every
                    // written range means the address was never meant to come from UNPACK at all.
                    // S12.1565: WHICH EE ADDRESS SUPPLIES THE OBJECT MATRIX AND THE CAMERA MATRIX?
                    // S12.1565 proved VU1 computes the clip matrix correctly from its uploads, and that the
                    // object-matrix slot qw048-051 arrives as EXACT IDENTITY while the camera sits 4302 units
                    // off the geometry. The defect is therefore in what the EE uploads. Report the EE physical
                    // source address of every UNPACK landing on the matrix slots, with the value written, so
                    // the producing EE function can be found by address rather than guessed at.
                    {
                        static const bool s_ms = [] {
                            const char *e = std::getenv("PS2X_MATSRC");
                            return e != nullptr && e[0] != '0';
                        }();
                        static unsigned long long s_msSeen = 0ull, s_msHit = 0ull;
                        if (s_ms)
                        {
                            ++s_msSeen;
                            // S12.1983: WATCH ALL THREE CHAINED MATRICES, NOT JUST THE FIRST.
                            // The VU1 microcode loads qw48-51 (0x0280), then qw52-55 (0x02B8) and
                            // qw56-59 (0x0340), each followed by MATMUL. Only the first was ever
                            // whitelisted, so the projection/viewport stage at qw52-55 (which
                            // decodes to 2048 = the GS screen offset) has NEVER been observed.
                            const bool isMat = (destVec >= 9u && destVec <= 12u) ||
                                               (destVec >= 48u && destVec <= 59u) || (destVec == 72u);
                            // S12.1566: CHANGE-DETECTION, NOT FIRST-N. The first version capped at the first
                            // 400 hits and saw only early-boot packets -- every one identity -- which says
                            // NOTHING about the field scene (rule mxli). Print a slot only when its value
                            // CHANGES, so every distinct object/camera matrix in the run is reported.
                            static uint32_t s_last[128][4] = {};
                            static bool     s_seenSlot[128] = {};
                            bool changed = false;
                            if (isMat && destVec < 128u)
                            {
                                if (!s_seenSlot[destVec] || s_last[destVec][0] != lanes[0] ||
                                    s_last[destVec][1] != lanes[1] || s_last[destVec][2] != lanes[2] ||
                                    s_last[destVec][3] != lanes[3])
                                {
                                    changed = true;
                                    s_seenSlot[destVec] = true;
                                    for (uint32_t c = 0u; c < 4u; ++c) s_last[destVec][c] = lanes[c];
                                }
                            }
                            // S12.1570: PER-SLOT BUDGET, NOT A GLOBAL CAP. The global cap of 3000 was hit exactly
                            // (the run reported "changes: 3000"), so later changes to qw048-051 were never printed
                            // and the slot was wrongly recorded as having a single value all run. Budget each slot
                            // separately so a busy slot cannot starve a quiet one (rules mxli, mLi -- third time).
                            static unsigned long long s_slotBudget[128] = {};
                            bool allow = false;
                            // S12.1983: 30 WAS TOO SMALL AND PRODUCED A CENSUS OF BOOT.
                            // Every busy slot pegged at exactly 30 while 9.2M writes reached the
                            // probe. The real 3D camera basis first appeared at print 26 and the
                            // budget died on it, so the run read as "no camera ever arrives".
                            // The comment above already recorded this same failure at S12.1566
                            // with a cap of 400 -- raising the number is not a fix by itself.
                            if (changed && destVec < 128u && s_slotBudget[destVec] < 400ull)
                            {
                                ++s_slotBudget[destVec];
                                allow = true;
                            }
                            // S12.1575: NORMALISE THE LOOK-AT BASIS AS IT IS UPLOADED.
                    // The world->view matrix at qw048-051 arrives with row lengths (S, S^2, S) where
                    // float32(S_row0 * S_row2) equals row1 s length BIT-EXACTLY -- the signature of a look-at
                    // basis built as z = eye-target, x = cross(up,z), y = cross(z,x) whose normalise step never
                    // divided (|y| = |x|*|z| falls straight out). Dividing each row by its own length recovers an
                    // exact orthonormal look-at with a sane eye position. Doing it HERE, in VU data memory as the
                    // UNPACK lands, covers every consumer -- unlike S12.1574 s register-level patch at pc 0x02A0,
                    // which changed nothing and may simply not have been on the live path.
                    // DIVERGES FROM THE GUEST BY DESIGN -- diagnostic (S12.1479), but a candidate real fix.
                    {
                        static const bool s_nu = [] {
                            const char *e = std::getenv("PS2X_NORMUP");
                            return e != nullptr && e[0] != '0';
                        }();
                        if (s_nu && destVec >= 48u && destVec <= 50u)
                        {
                            float f[4];
                            std::memcpy(f, lanes, sizeof(f));
                            const double len = std::sqrt((double)f[0]*f[0] + (double)f[1]*f[1] + (double)f[2]*f[2]);
                            if (len > 1.0e-6 && (len < 0.999 || len > 1.001))
                            {
                                static unsigned long long s_nuN = 0ull;
                                const float inv = (float)(1.0 / len);
                                for (uint32_t c = 0u; c < 4u; ++c) f[c] *= inv;
                                std::memcpy(lanes, f, sizeof(f));
                                if ((++s_nuN % 500ull) == 1ull)
                                {
                                    std::fprintf(stderr,
                                        "\n[normup] rows=%llu qw%03u len=%.4f -> unit | %.5f %.5f %.5f t=%.4f\n",
                                        s_nuN, destVec, len, (double)f[0], (double)f[1], (double)f[2], (double)f[3]);
                                    std::fflush(stderr);
                                }
                            }
                        }
                    }
                    // S12.1573: WHAT STRUCTURE DOES THE MATRIX SIT IN? The matrix arrives inside a VIF
                            // packet delivered by a 100 KB IopHost bulk transfer (S12.1571), and knowing whether
                            // its neighbours are a GIF tag, a scene header, or more matrices constrains what the
                            // slot IS (S12.1572 left that open). Dump the raw packet bytes AROUND the upload the
                            // first time a NON-IDENTITY object matrix lands, once only.
                            if (changed && destVec == 48u && lanes[0] != 0x3F800000u)
                            {
                                static bool s_ctxDone = false;
                                if (!s_ctxDone)
                                {
                                    s_ctxDone = true;
                                    const uint32_t vecB = (bytesPerVector != 0u) ? bytesPerVector : 16u;
                                    const uint32_t here = pos + (srcIndex - 1u) * vecB;
                                    const uint32_t lo = (here >= 128u) ? (here - 128u) : 0u;
                                    uint32_t hi = here + 192u;
                                    if (hi > sizeBytes) hi = sizeBytes;
                                    std::fprintf(stderr,
                                        "\n[pktctx] eeBase=0x%08X pktBytes=%u dumping ee 0x%08X..0x%08X (matrix at 0x%08X)\n",
                                        g_vif1SrcPhys, sizeBytes, g_vif1SrcPhys + lo, g_vif1SrcPhys + hi,
                                        g_vif1SrcPhys + here);
                                    for (uint32_t a = lo; a + 16u <= hi; a += 16u)
                                    {
                                        uint32_t w[4];
                                        std::memcpy(w, data + a, sizeof(w));
                                        std::fprintf(stderr, "[pktctx] 0x%08X  %08X %08X %08X %08X%s\n",
                                                     g_vif1SrcPhys + a, w[0], w[1], w[2], w[3],
                                                     (a == here) ? "   <== MATRIX ROW 0" : "");
                                    }
                                    std::fflush(stderr);
                                }
                            }
                            if (allow)
                            {
                                ++s_msHit;
                                const uint32_t vecBytes = (bytesPerVector != 0u) ? bytesPerVector : 16u;
                                const uint32_t eeSrc = (srcVec != nullptr)
                                    ? (g_vif1SrcPhys + pos + (srcIndex - 1u) * vecBytes)
                                    : 0xFFFFFFFFu;
                                std::fprintf(stderr,
                                    "\n[matsrc] #%llu qw%03u **eeSrc=0x%08X** pktBase=0x%08X pos=%u vecB=%u"
                                    " cl=%u wl=%u vuAddr=%u | val %08X %08X %08X %08X\n",
                                    s_msHit, destVec, eeSrc, g_vif1SrcPhys, pos, vecBytes,
                                    (unsigned)cl, (unsigned)wl, (unsigned)vuAddr,
                                    lanes[0], lanes[1], lanes[2], lanes[3]);
                                std::fflush(stderr);
                            }
                            if ((s_msSeen % 400000ull) == 0ull)
                            {
                                std::fprintf(stderr, "\n[matsrc] reached=%llu matrixWrites=%llu\n",
                                             s_msSeen, s_msHit);
                                std::fflush(stderr);
                            }
                        }
                    }
                    {
                        static uint32_t s_lo = 0xFFFFFFFFu, s_hi = 0u;
                        static uint64_t s_writes = 0ull, s_hit36 = 0ull, s_hit81 = 0ull;
                        if (destVec < s_lo) s_lo = destVec;
                        if (destVec > s_hi) s_hi = destVec;
                        ++s_writes;
                        // S12.1548: WHICH QWORDS DOES VIF ACTUALLY UPLOAD? S12.1547 showed the
                        // EE-RAM content search can only find UPLOADED data -- anything VU1
                        // computes for itself is invisible to it by construction. So before the
                        // vertex-stream comparison can mean anything, the uploaded set must be
                        // known. Record a bitmap of qwords 0..127 that VIF writes, and print it
                        // as a compact index list.
                        {
                            static const bool s_map = [] {
                                const char *e = std::getenv("PS2X_VIFMAP");
                                return e != nullptr && e[0] != '0';
                            }();
                            if (s_map)
                            {
                                static uint32_t s_bits[4] = {0u, 0u, 0u, 0u};   // 128 qwords
                                static unsigned long long s_n = 0ull;
                                if (destVec < 128u) s_bits[destVec >> 5] |= (1u << (destVec & 31u));
                                if ((++s_n % 400000ull) == 0ull)
                                {
                                    std::fprintf(stderr, "\n[vifmap] writes=%llu | VIF-written qwords 0..127:",
                                                 s_n);
                                    for (uint32_t q = 0u; q < 128u; ++q)
                                        if ((s_bits[q >> 5] >> (q & 31u)) & 1u)
                                            std::fprintf(stderr, " %u", q);
                                    std::fprintf(stderr, "\n");
                                    std::fflush(stderr);
                                }
                            }
                        }
                        if (destVec == 36u) ++s_hit36;
                        if (destVec == 81u) ++s_hit81;
                        static const bool s_dv = [] {
                            const char *e = std::getenv("PS2X_DESTVEC");
                            return e != nullptr && e[0] != '0';
                        }();
                        // §12.1347: does the STRIDING path (cl > wl) ever execute, and does any
                        // strided unpack span 81 while skipping it? A min/max range hides gaps, so
                        // count the modes explicitly and record whether 81 falls inside a strided
                        // span. `spans81` = this unpack's destVec sequence brackets 81.
                        static uint64_t s_fill = 0ull, s_skip = 0ull, s_norm = 0ull, s_span81 = 0ull;
                        if (cl > wl) ++s_fill; else if (cl < wl) ++s_skip; else ++s_norm;
                        if (cl > wl && destVec < 81u)
                        {
                            const uint32_t nextV = destVec + ((cyclePos + 1u == wl) ? (cl - wl + 1u) : 1u);
                            if (nextV > 81u) ++s_span81;   // 81 stepped over, never written
                        }
                        if (s_dv && (s_writes % 200000ull) == 0ull)
                            std::fprintf(stderr,
                                         "\n[destvec] writes=%llu range=[%u..%u] hit36=%llu hit81=%llu"
                                         " | modes skip(cl>wl)=%llu FILL(cl<wl)=%llu norm=%llu"
                                         " stepped-over-81=%llu | vuAddr=%u tops=%u cl=%u wl=%u",
                                         (unsigned long long)s_writes, s_lo, s_hi,
                                         (unsigned long long)s_hit36, (unsigned long long)s_hit81,
                                         (unsigned long long)s_fill, (unsigned long long)s_skip,
                                         (unsigned long long)s_norm, (unsigned long long)s_span81,
                                         vuAddr, (vif1_regs.tops & 0x3FFu), cl, wl);
                    }
                    if ((destVec == 36u || destVec == 81u))
                    {
                        static const bool s_uw = [] {
                            const char *e = std::getenv("PS2X_UNPACKWATCH");
                            return e != nullptr && e[0] != '0';
                        }();
                        if (s_uw)
                        {
                            static std::atomic<uint32_t> s_n{0u};
                            const uint32_t uk = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
                            if (uk <= 12u || (uk % 500u) == 0u)
                                std::fprintf(stderr,
                                             "\n[unpackw] k=%u destVec=%u vuAddr=%u tops=%u imm=0x%04X"
                                             " cl=%u wl=%u vn=%u vl=%u wIdx=%u decoded=%d"
                                             " lanes=[0x%08X 0x%08X 0x%08X 0x%08X]\n",
                                             uk, destVec, vuAddr, (vif1_regs.tops & 0x3FFu),
                                             (unsigned)imm, cl, wl, (unsigned)vn, (unsigned)vl,
                                             writeIndex, (int)decoded,
                                             lanes[0], lanes[1], lanes[2], lanes[3]);
                        }
                    }
                    std::memcpy(m_vu1Data + destOff, lanes, sizeof(lanes));
                }
            }
            if (s_fast == 2)
            {
                static uint64_t s_formats[32] = {}, s_other = 0u, s_different = 0u, s_all = 0u; static uint32_t s_seen = 0u;
                if (twin) { ++s_formats[opcode & 0x1Fu]; s_seen |= (cl > wl ? 2u : 1u) | (zeroExtend ? 4u : 8u) | (vuAddr + writeVectorCount > 1024u ? 16u : 0u); } else ++s_other;
                if (twin && std::memcmp(s_twin, m_vu1Data, sizeof s_twin) != 0 && ++s_different <= 8u)
                    std::fprintf(stderr, "[unpackfast] DIFFERENT format %x at %u count %u cl %u wl %u zero %d\n", opcode & 0xFu, vuAddr, writeVectorCount, cl, wl, (int)zeroExtend);
                if (++s_all % 50000u == 0u)
                {
                    std::fprintf(stderr, "[unpackfast] %llu unpacks, %llu different, %llu not plain, cases %02x, by format:", (unsigned long long)s_all, (unsigned long long)s_different, (unsigned long long)s_other, s_seen);
                    for (uint32_t f = 0u; f < 32u; ++f) if (s_formats[f]) std::fprintf(stderr, " %x:%llu", f, (unsigned long long)s_formats[f]);
                    std::fprintf(stderr, "\n"); std::fflush(stderr);
                }
            }
            // §12.1332: record the last few UNPACKs so the one preceding the first illegal opcode can
            // be inspected. The hypothesis under test is that FILLING MODE (cl > wl) is unmodelled --
            // `sourceVectorCount` is reduced only for `cl < wl`, so a cl>wl unpack over-consumes and
            // over-advances `pos`. The prediction is specific: the bad UNPACK must have cl > wl.
            {
                GSInternal_UnpRing &r = g_unpRing[g_unpRingPos & 7u];
                r.vn = vn; r.vl = vl; r.num = num;
                r.cl = cl; r.wl = wl;
                r.srcVec = sourceVectorCount; r.wrVec = writeVectorCount;
                r.bpv = bytesPerVector; r.total = totalBytes;
                r.posBefore = pos; r.posAfter = pos + totalBytes;
                ++g_unpRingPos;
            }
            pos += totalBytes;

            if (pos > sizeBytes)
                break;
            continue;

        }
        else
        {
            continue;
        }
    }

    // Â§12.1325: REPORT AFTER THE LOOP, ON EVERY EXIT PATH.
    //
    // The Â§12.1323 version printed from inside the loop when `pos + 4 >= sizeBytes` -- i.e. only when
    // the walk landed EXACTLY at the buffer end. A packet that desyncs overshoots and leaves via
    // `break` (or the while condition) without ever satisfying that, so the instrument built to find
    // desynced packets reported only packets that did NOT desync. `badMPG=0` was guaranteed by
    // construction. Here the report is unavoidable: the function cannot return without passing it.
    // `exitPos` vs `sizeBytes` makes the overshoot itself visible (rule dcccviii).
    {
        static const bool s_vc = [] {
            const char *e = std::getenv("PS2X_VIFCENSUS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_vc)
        {
            static uint64_t s_packets = 0ull, s_over = 0ull;
            ++s_packets;
            const bool overshot = (pos != sizeBytes);
            if (overshot)
                ++s_over;
            // Print every packet that ended abnormally, plus a periodic heartbeat so the clean
            // baseline stays visible for comparison (rule i: keep the positive control in frame).
            if (overshot || s_packets <= 3ull || (s_packets % 500ull) == 0ull)
                std::fprintf(stderr,
                             "\n[vifexit] pkt=%llu size=%u exitPos=%u delta=%d overshotPkts=%llu %s",
                             (unsigned long long)s_packets, sizeBytes, pos,
                             (int)((int64_t)pos - (int64_t)sizeBytes),
                             (unsigned long long)s_over,
                             overshot ? "<<< ABNORMAL EXIT" : "");
        }
    }
}
