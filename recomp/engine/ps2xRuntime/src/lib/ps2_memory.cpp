// ===== PLAN 12.2631: PHASE SPLIT OF THE VIF1 DMA KICK =====
// 12.2630 put 63% of the frame on the VIF1_CHCR store. Everything under it runs synchronously:
// chain tag walk -> chainBuf assembly -> processVIF1Data (VIF unpack -> VU1 -> XGKICK) -> GIF.
// These accumulators split it. Guest execution is single-threaded (12.1281), so plain uint64.
#include "runtime/gfx_thread.h"
#include "runtime/ps2_selftime.h"
#include <chrono>
unsigned long long g_phVif1Ns = 0ull, g_phVif1Calls = 0ull;
// 12.3077: processVIF1Data is reported GROSS only (497 ms/present), and it contains BOTH the
// rasteriser (via XGKICK) and VU1 (via MSCAL). 12.2941 spent 47 sections on a gross field
// mistaken for a net one. Net form: subtract the raster delta and the mscal delta over the
// same interval, which brackets the VIF/GIF work that is neither.
unsigned long long g_phVif1NetNs = 0ull;
// 12.2651: is the per-kick chainBuf allocate+copy worth attacking? Count kicks and bytes
// before writing any optimisation (12.2243's rule).
unsigned long long g_chainKicks = 0ull, g_chainBytes = 0ull;
// 12.2651: 1.6 MB/present is assembled into chainBuf by repeated insert(), so the vector reallocates
// and re-copies as it grows. Reserve to a running high-water mark: after the first few kicks the
// growth path disappears entirely. Off by default so it can be A/B'd in ONE binary (12.2640).
unsigned long long g_chainHighWater = 0ull;
// 12.2662: how many separate segments does a kick's chain gather? If most kicks are ONE contiguous
// run, the flatten-into-chainBuf copy (1.6 MB/present, 12.2651) could be skipped entirely.
unsigned long long g_chainSegs = 0ull, g_chainSeg1 = 0ull;
// 12.2683: the GIF arbiter is the only part of the VIF1 store never timed.
unsigned long long g_arbDrainNoRasNs = 0ull;   // 12.2842
unsigned long long g_arbSubmitNs = 0ull, g_arbDrainNs = 0ull, g_arbSubmitN = 0ull;
// 12.2684: the chain WALK itself -- tag parse plus the 1.6 MB gather into chainBuf. Counted
// (bytes, segments) since 12.2662 but never TIMED, and it is the last untimed region in the store.
unsigned long long g_chainWalkNs = 0ull;
const bool g_chainReserve = [] {
    const char *e = std::getenv("PS2X_CHAINRESERVE");
    return e != nullptr && e[0] != '0';
}();
unsigned long long g_phGifNs = 0ull, g_phGifCalls = 0ull;
#include "runtime/ps2_memory.h"
#include "runtime/ps2_address.h"
#include "runtime/gs/gs_frontend.h"
#include "ps2_log.h"
#include <atomic>
#include <cstring>
#include <limits>
#include <stdexcept>
#include <algorithm>
#include <string>
#include <vector>
bool playerModel(const uint8_t *ram, uint32_t ramSize, const uint8_t *data, uint32_t rows, const uint8_t *after, uint32_t room, std::vector<uint8_t> &out, uint32_t *skip);      // player_models.cpp
#include "Kernel/radiata_fmv.h"   // 12.1858: the ch4 toIPU feed the header always claimed
extern std::atomic<uint64_t> g_vifTracePresent;   // ps2_vif1_interpreter.cpp
// PS2X_VIFTRACE=<present>: the VIF1 transfers of three presents go to dmatrace.txt; null at any other time
static std::FILE *dmaTraceFile()
{
    static const uint64_t s_at = [] { const char *e = std::getenv("PS2X_VIFTRACE"); return e ? std::strtoull(e, nullptr, 10) : ~0ull >> 1; }();
    if (g_vifTracePresent.load(std::memory_order_relaxed) - s_at >= 3u) return nullptr;
    static std::FILE *s_out = std::fopen("dmatrace.txt", "w"); return s_out;
}

// Buffers for DMA chains are used again: memory fresh from the system costs more (page faults) than filling it.
static std::vector<std::vector<uint8_t>> s_chainBuffers; static std::mutex s_chainBuffersMutex;
static std::vector<uint8_t> takeChainBuffer()
{
    std::lock_guard<std::mutex> l(s_chainBuffersMutex);
    if (s_chainBuffers.empty()) return {};
    std::vector<uint8_t> b = std::move(s_chainBuffers.back()); s_chainBuffers.pop_back(); b.clear(); return b;
}
static void returnChainBuffer(std::vector<uint8_t> &b)
{
    std::lock_guard<std::mutex> l(s_chainBuffersMutex);
    if (b.capacity() != 0u && s_chainBuffers.size() < 16u) s_chainBuffers.push_back(std::move(b));
}

// PLAN 12.1840: tag the FOUR sources that feed the GIF arbiter. 12.1839 showed the magenta
// follows the DATA, not the parser, and 12.1835 showed the buffer is not guest RAM --
// and exactly one of these four is a HOST vector (p.chainData). Same tag technique that
// settled 12.1837 and 12.1838 on the first run each.
thread_local const char *g_ps2PktSrc = "(none)";

namespace
{
    inline void inRange(uint32_t offset, size_t bytes, size_t regionSize, const char *op, uint32_t address)
    {
        if (static_cast<uint64_t>(offset) + static_cast<uint64_t>(bytes) > static_cast<uint64_t>(regionSize))
        {
            throw std::runtime_error(std::string(op) + " out-of-bounds at address: 0x" + std::to_string(address));
        }
    }

    template <typename T>
    inline T loadScalar(const uint8_t *base, uint32_t offset, size_t regionSize, const char *op, uint32_t address)
    {
        inRange(offset, sizeof(T), regionSize, op, address);
        T value{};
        std::memcpy(&value, base + offset, sizeof(T));
        return value;
    }

    template <typename T>
    inline void storeScalar(uint8_t *base, uint32_t offset, size_t regionSize, T value, const char *op, uint32_t address)
    {
        inRange(offset, sizeof(T), regionSize, op, address);
        std::memcpy(base + offset, &value, sizeof(T));
    }

    inline bool isGsPrivReg(uint32_t addr)
    {
        return Ps2AddressInRange(addr, PS2_GS_PRIV_REG_BASE, PS2_GS_PRIV_REG_SIZE);
    }

    inline bool isIoRegister(uint32_t addr)
    {
        return Ps2AddressInRange(addr, PS2_IO_BASE, PS2_IO_SIZE);
    }

    inline uint64_t *gsRegPtr(GSRegisters &gs, uint32_t addr)
    {
        // Support both 64-bit base offsets and +4 dword aliases.
        uint32_t off = (addr - PS2_GS_PRIV_REG_BASE) & ~0x7u;
        switch (off)
        {
        case 0x0000:
            return &gs.pmode;
        case 0x0010:
            return &gs.smode1;
        case 0x0020:
            return &gs.smode2;
        case 0x0030:
            return &gs.srfsh;
        case 0x0040:
            return &gs.synch1;
        case 0x0050:
            return &gs.synch2;
        case 0x0060:
            return &gs.syncv;
        case 0x0070:
            return &gs.dispfb1;
        case 0x0080:
            return &gs.display1;
        case 0x0090:
            return &gs.dispfb2;
        case 0x00A0:
            return &gs.display2;
        case 0x00B0:
            return &gs.extbuf;
        case 0x00C0:
            return &gs.extdata;
        case 0x00D0:
            return &gs.extwrite;
        case 0x00E0:
            return &gs.bgcolor;
        // CSR (offset 0x1000) is intentionally not handled here: it is
        // std::atomic<uint64_t> and no longer converts to uint64_t*. Callers must
        // check for offset 0x1000 themselves and go through writeCsrHalf/
        // writeCsrFull/gs.csr.load() instead of gsRegPtr().
        case 0x1010:
            return &gs.imr;
        case 0x1040:
            return &gs.busdir;
        case 0x1080:
            return &gs.siglblid;
        default:
            return nullptr;
        }
    }

    constexpr uint32_t kGsCsrRegOffset = 0x1000u;

    // Atomically apply a 32-bit write to one half (off=0 low dword, off=4 high
    // dword) of the GS CSR register. Bits 0..1 of the low dword (SIGNAL/FINISH) are
    // write-one-to-clear; everything else is a plain merge. Uses compare_exchange
    // so the whole read-modify-write is a single atomic step -- this register is
    // also touched by the vsync worker (FIELD bit) and the GIF (SIGNAL/FINISH) on
    // other threads, so a load-then-store here would race with them.
    inline void writeCsrHalf(std::atomic<uint64_t> &csr, uint32_t off, uint32_t value)
    {
        constexpr uint32_t kW1cMask = 0x3u;
        uint64_t expected = csr.load();
        uint64_t desired;
        do
        {
            if (off == 0u)
            {
                uint32_t oldLow = static_cast<uint32_t>(expected & 0xFFFFFFFFull);
                uint32_t mergedLow = (oldLow & kW1cMask) | (value & ~kW1cMask);
                desired = (expected & 0xFFFFFFFF00000000ull) | static_cast<uint64_t>(mergedLow);
                desired &= ~static_cast<uint64_t>(value & kW1cMask);
            }
            else
            {
                uint64_t mask = 0xFFFFFFFFull << (off * 8u);
                desired = (expected & ~mask) | (static_cast<uint64_t>(value) << (off * 8u));
            }
        } while (!csr.compare_exchange_weak(expected, desired));
    }

    // Same as writeCsrHalf but for a full 64-bit CSR write (bits 0..1 are still
    // write-one-to-clear against the current value).
    inline void writeCsrFull(std::atomic<uint64_t> &csr, uint64_t value)
    {
        constexpr uint64_t kW1cMask = 0x3ull;
        uint64_t expected = csr.load();
        uint64_t desired;
        do
        {
            desired = (expected & kW1cMask) | (value & ~kW1cMask);
            desired &= ~(value & kW1cMask);
        } while (!csr.compare_exchange_weak(expected, desired));
    }

    constexpr std::array<uint32_t, 4> kEeTimerBases = {
        0x10000000u,
        0x10000800u,
        0x10001000u,
        0x10001800u,
    };
    constexpr uint32_t kEeTimerCountOffset = 0x00u;
    constexpr uint32_t kEeTimerModeOffset = 0x10u;
    constexpr uint32_t kEeTimerCompareOffset = 0x20u;
    constexpr uint32_t kEeTimerHoldOffset = 0x30u;
    constexpr uint32_t kEeTimerModeClksMask = 0x3u;
    constexpr uint32_t kEeTimerModeConfigMask = 0x3FFu;
    constexpr uint32_t kEeTimerModeStatusMask = 0xC00u;
    constexpr uint32_t kEeTimerModeZret = 1u << 6;
    constexpr uint32_t kEeTimerModeCue = 1u << 7;
    constexpr uint32_t kEeTimerModeCmpe = 1u << 8;
    constexpr uint32_t kEeTimerModeOvfe = 1u << 9;
    constexpr uint32_t kEeTimerModeEquf = 1u << 10;
    constexpr uint32_t kEeTimerModeOvff = 1u << 11;
    constexpr uint64_t kEeClockHz = 294912000ull;
    constexpr std::array<uint64_t, 4> kEeTimerClockHz = {
        147456000ull,
        9216000ull,
        576000ull,
        15734ull,
    };

    // The slowest clock counts the lines of the picture. In the progressive mode (19e9c4, player_progressive.cpp) there are 525 in a sixtieth of a second, not 262.5,
    // and the game waits for twice as many: with the old clock its films ran at two thirds of their speed (Movie_NextPicture, 1af330).
    inline uint64_t eeTimerClock(uint32_t mode, const uint8_t *ram)
    {
        const uint32_t which = mode & kEeTimerModeClksMask; return which == 3u && ram != nullptr && ram[0x19E9C4u] != 0u ? 31469ull : kEeTimerClockHz[which];
    }

    inline bool decodeEeTimerRegister(uint32_t address, size_t &timerIndex, uint32_t &offset)
    {
        for (size_t index = 0; index < kEeTimerBases.size(); ++index)
        {
            const uint32_t candidateOffset = address - kEeTimerBases[index];
            if (candidateOffset == kEeTimerCountOffset ||
                candidateOffset == kEeTimerModeOffset ||
                candidateOffset == kEeTimerCompareOffset ||
                (index < 2u && candidateOffset == kEeTimerHoldOffset))
            {
                timerIndex = index;
                offset = candidateOffset;
                return true;
            }
        }
        return false;
    }

    constexpr uint64_t ticksUntilMatch(uint32_t count, uint32_t target)
    {
        const uint32_t distance = (target - count) & 0xFFFFu;
        return distance == 0u ? 0x10000ull : static_cast<uint64_t>(distance);
    }

    struct DmaTagView
    {
        uint16_t qwc = 0;
        uint8_t id = 0;
        bool irq = false;
        uint32_t addr = 0;
        uint32_t upper = 0;
    };

    inline DmaTagView decodeDmaTag(uint64_t tag)
    {
        DmaTagView out{};
        out.qwc = static_cast<uint16_t>(tag & 0xFFFFu);
        out.id = static_cast<uint8_t>((tag >> 28u) & 0x7u);
        out.irq = ((tag >> 31u) & 0x1ull) != 0ull;
        out.addr = static_cast<uint32_t>((tag >> 32u) & 0x7FFFFFFFu);
        out.upper = static_cast<uint32_t>((tag >> 16u) & 0xFFFFu);
        return out;
    }

    inline uint32_t gifTagNloop(uint64_t tagLo)
    {
        return static_cast<uint32_t>(tagLo & 0x7FFFu);
    }

    inline uint8_t gifTagFlg(uint64_t tagLo)
    {
        return static_cast<uint8_t>((tagLo >> 58u) & 0x3u);
    }

    inline uint32_t gifTagNreg(uint64_t tagLo)
    {
        uint32_t nreg = static_cast<uint32_t>((tagLo >> 60u) & 0xFu);
        return nreg == 0u ? 16u : nreg;
    }

}

// Helpers for GS VRAM addressing (PSMCT32 path).
static inline uint32_t gs_vram_offset(uint32_t basePage, uint32_t x, uint32_t y, uint32_t fbw)
{
    // basePage is in 2048-byte units; fbw is in blocks of 64 pixels.
    uint32_t strideBytes = fbw * 64 * 4;
    return basePage * 2048 + y * strideBytes + x * 4;
}

PS2Memory::PS2Memory()
    : m_rdram(nullptr), m_scratchpad(nullptr), iop_ram(nullptr), m_seenGifCopy(false), m_gsVRAM(nullptr)
{
    ps2SetScratchpadHostPtr(nullptr);
}

PS2Memory::~PS2Memory()
{
    if (m_rdram)
    {
        delete[] m_rdram;
        m_rdram = nullptr;
    }

    if (m_scratchpad)
    {
        ps2SetScratchpadHostPtr(nullptr);
        delete[] m_scratchpad;
        m_scratchpad = nullptr;
    }

    if (m_gsVRAM)
    {
        delete[] m_gsVRAM;
        m_gsVRAM = nullptr;
    }

    if (m_vu1Code)
    {
        delete[] m_vu1Code;
        m_vu1Code = nullptr;
    }
    if (m_vu1Data)
    {
        delete[] m_vu1Data;
        m_vu1Data = nullptr;
    }
    if (m_vu0Code)
    {
        delete[] m_vu0Code;
        m_vu0Code = nullptr;
    }
    if (m_vu0Data)
    {
        delete[] m_vu0Data;
        m_vu0Data = nullptr;
    }

    if (iop_ram)
    {
        delete[] iop_ram;
        iop_ram = nullptr;
    }
}

bool PS2Memory::initialize(size_t ramSize)
{
    auto cleanup = [this]()
    {
        delete[] m_rdram;
        delete[] m_scratchpad;
        delete[] iop_ram;
        delete[] m_gsVRAM;
        delete[] m_vu0Code;
        delete[] m_vu0Data;
        delete[] m_vu1Code;
        delete[] m_vu1Data;
        m_rdram = nullptr;
        m_scratchpad = nullptr;
        ps2SetScratchpadHostPtr(nullptr);
        iop_ram = nullptr;
        m_gsVRAM = nullptr;
        m_vu0Code = nullptr;
        m_vu0Data = nullptr;
        m_vu1Code = nullptr;
        m_vu1Data = nullptr;
    };

    cleanup();
    m_seenGifCopy = false;
    m_dmaStartCount.store(0, std::memory_order_relaxed);
    m_gifCopyCount.store(0, std::memory_order_relaxed);
    m_gsWriteCount.store(0, std::memory_order_relaxed);
    m_vifWriteCount.store(0, std::memory_order_relaxed);
    {
        std::lock_guard<std::mutex> lock(m_completedDmacMutex);
        m_completedDmacCauses.clear();
    }
    m_codeRegions.clear();
    m_path3Masked = false;
    m_path3MaskedFifo.clear();
    m_vif1PendingPath2ImageQwc = 0u;
    m_vif1PendingPath2DirectHl = false;
    resetEeTimers();

    try
    {
        // Allocate main RAM
        m_rdram = new uint8_t[ramSize];
        std::memset(m_rdram, 0, ramSize);

        // Allocate scratchpad
        m_scratchpad = new uint8_t[PS2_SCRATCHPAD_SIZE];
        std::memset(m_scratchpad, 0, PS2_SCRATCHPAD_SIZE);
        ps2SetScratchpadHostPtr(m_scratchpad);

        // Initialize EE TLB entries (R5900 has 48 entries).
        m_tlbEntries.assign(48, TLBEntry{0, 0, 0, false});

        // Allocate IOP RAM
        iop_ram = new uint8_t[2 * 1024 * 1024]; // 2MB

        // Initialize IOP RAM with zeros
        std::memset(iop_ram, 0, 2 * 1024 * 1024);

        // Initialize I/O registers
        m_ioRegisters.clear();

        // Initialize GS registers
        memset(&gs_regs, 0, sizeof(gs_regs));
        // memset zero-fills std::atomic<uint64_t>::csr's bytes, which is not itself
        // a guaranteed-valid atomic store; make the zero-initialization explicit.
        gs_regs.csr.store(0);
        gs_regs.dispfb1 = (0ULL << 0) | (10ULL << 9) | (0ULL << 15) | (0ULL << 32) | (0ULL << 43);
        gs_regs.display1 = (0ULL << 0) | (0ULL << 12) | (0ULL << 23) | (0ULL << 27) | (639ULL << 32) | (447ULL << 44);
        gs_regs.dispfb2 = gs_regs.dispfb1;
        gs_regs.display2 = gs_regs.display1;

        // Allocate GS VRAM (4MB)
        m_gsVRAM = new uint8_t[PS2_GS_VRAM_SIZE];
        std::memset(m_gsVRAM, 0, PS2_GS_VRAM_SIZE);

        m_vu0Code = new uint8_t[PS2_VU0_CODE_SIZE];
        m_vu0Data = new uint8_t[PS2_VU0_DATA_SIZE];
        std::memset(m_vu0Code, 0, PS2_VU0_CODE_SIZE);
        std::memset(m_vu0Data, 0, PS2_VU0_DATA_SIZE);

        m_vu1Code = new uint8_t[PS2_VU1_CODE_SIZE];
        m_vu1Data = new uint8_t[PS2_VU1_DATA_SIZE];
        std::memset(m_vu1Code, 0, PS2_VU1_CODE_SIZE);
        std::memset(m_vu1Data, 0, PS2_VU1_DATA_SIZE);
        markVU0CodeModified();
        markVU1CodeModified();

        // Initialize VIF registers
        memset(&vif0_regs, 0, sizeof(vif0_regs));
        memset(&vif1_regs, 0, sizeof(vif1_regs));

        // Initialize DMA registers
        memset(dma_regs, 0, sizeof(dma_regs));

        return true;
    }
    catch (const std::exception &e)
    {
        std::cerr << "Error initializing PS2 memory: " << e.what() << std::endl;
        cleanup();
        return false;
    }
}

// Time passes after every few instructions, but a timer only matters when it is read, written or due to interrupt.
// Until then the cycles are only added up; the timers use exact integer arithmetic, so the result is the same.
static uint64_t s_eeTimerBacklog = 0u;   // cycles the timers do not have yet
static uint64_t s_eeTimerBudget = 0u;    // that many may wait

void PS2Memory::resetEeTimers() noexcept
{
    advanceEeTimers(0u);
    s_eeTimerBudget = 0u;
    m_eeTimers = {};
}

// [eewatch] EE Timer 2 counters. Three DISTINGUISHABLE outcomes in one run (PLAN 12.998a):
//   A=0            -> the guest never started T2, or our T2_MODE write drops CUE
//   A>0 and B=0    -> the compare value or the CLKS clock divider is wrong
//   B>0 and C=0    -> the flag logic is still wrong after the 12.998 fix
// Counters, not samples: "never happens" has to be provable (rule dcxxviii).
std::atomic<uint64_t> g_eeT2Cue{0};      // A: examined with CUE set
std::atomic<uint64_t> g_eeT2Cmp{0};      // B: compareReached true
std::atomic<uint64_t> g_eeT2Equf{0};     // C: EQUF raised
std::atomic<uint32_t> g_eeT2Mode{0};
std::atomic<uint32_t> g_eeT2Count{0};
std::atomic<uint32_t> g_eeT2Compare{0};
std::atomic<uint32_t> g_eeT2ModeAny{0};  // T2 mode even when CUE is clear -- distinguishes
                                         // "never written" from "written without CUE"
// OVERFLOW, which is what the guest's 64-bit clock actually depends on (PLAN 12.1002):
// now = ((high << 16) | T2_COUNT) << CLKS, and `high` at 0x146608 (Timer_Interrupt, 11d150) increments ONLY when the
// guest observes OVFF. If overflow never fires, `now` wraps every 65,536 ticks instead of
// advancing, every alarm deadline reads as already-passed, and the queue never drains.
// 12.999 counted the COMPARE flag and never counted this one.
std::atomic<uint64_t> g_eeT2Ovf{0};      // overflowReached true for T2
std::atomic<uint64_t> g_eeT2Ovff{0};     // OVFF raised for T2

// 0 cycles: bring the timers up to date now.
uint32_t PS2Memory::advanceEeTimers(uint64_t eeCycles) noexcept
{
    s_eeTimerBacklog += eeCycles;
    if (eeCycles != 0u && s_eeTimerBacklog < s_eeTimerBudget)
    {
        return 0u;
    }
    eeCycles = s_eeTimerBacklog;
    s_eeTimerBacklog = 0u;
    s_eeTimerBudget = 0u;
    if (eeCycles == 0u)
    {
        return 0u;
    }

    uint32_t interruptMask = 0u;
    for (size_t index = 0; index < m_eeTimers.size(); ++index)
    {
        EeTimer &timer = m_eeTimers[index];
        if (index == 2u)
        {
            // Publish T2's raw state BEFORE the CUE gate, so a timer that is configured
            // but never enabled is distinguishable from one never touched at all.
            g_eeT2ModeAny.store(timer.mode, std::memory_order_relaxed);
            g_eeT2Count.store(timer.count, std::memory_order_relaxed);
            g_eeT2Compare.store(timer.compare, std::memory_order_relaxed);
        }
        if ((timer.mode & kEeTimerModeCue) == 0u)
        {
            continue;
        }
        if (index == 2u)
        {
            g_eeT2Cue.fetch_add(1u, std::memory_order_relaxed);
            g_eeT2Mode.store(timer.mode, std::memory_order_relaxed);
        }

        const uint64_t clockHz = eeTimerClock(timer.mode, m_rdram);
        const uint64_t wholeSeconds = eeCycles / kEeClockHz;
        const uint64_t remainingCycles = eeCycles % kEeClockHz;
        const uint64_t scaled = remainingCycles * clockHz + timer.clockRemainder;
        const uint64_t ticks = wholeSeconds * clockHz + scaled / kEeClockHz;
        timer.clockRemainder = scaled % kEeClockHz;
        if (ticks == 0u)
        {
            continue;
        }

        const uint32_t oldCount = timer.count & 0xFFFFu;
        const uint32_t compare = timer.compare & 0xFFFFu;
        const uint64_t compareDistance = ticksUntilMatch(oldCount, compare);
        const uint64_t overflowDistance = 0x10000ull - oldCount;
        const bool zeroReturn = (timer.mode & kEeTimerModeZret) != 0u;
        const bool compareReached = ticks >= compareDistance;
        bool overflowReached = false;

        if (zeroReturn)
        {
            overflowReached = ticks >= overflowDistance && overflowDistance <= compareDistance;
            if (compareReached)
            {
                const uint64_t remaining = ticks - compareDistance;
                timer.count = compare == 0u
                                  ? static_cast<uint32_t>(remaining & 0xFFFFu)
                                  : static_cast<uint32_t>(remaining % compare);
            }
            else
            {
                timer.count = static_cast<uint32_t>((oldCount + ticks) & 0xFFFFu);
            }
        }
        else
        {
            overflowReached = ticks >= overflowDistance;
            timer.count = static_cast<uint32_t>((oldCount + ticks) & 0xFFFFu);
        }

        // ⚠ EQUF/OVFF are STATUS flags, not interrupt state. On EE hardware bit 10 (EQUF)
        // is raised whenever COUNT reaches COMPARE, and bit 11 (OVFF) on overflow,
        // REGARDLESS of the enable bits -- CMPE (bit 8) and OVFE (bit 9) gate only
        // whether an INTERRUPT is raised.
        //
        // These conditions once wanted CMPE/OVFE set before they touched the flag. Timer_Interrupt (11d150), the game's handler
        // for timer 2, first looks at EQUF (0x400 of T2_MODE, 0x10001010) and goes away at once when it is clear. So no alarm
        // ever rang, and whoever slept in DelayThread was not woken: 402,899,019 WaitSema calls were measured against 28,827
        // SignalSema.
        //
        // Setting the flag and raising the interrupt are now separate decisions.
        if (index == 2u && compareReached)
        {
            g_eeT2Cmp.fetch_add(1u, std::memory_order_relaxed);
        }
        if (compareReached && (timer.mode & kEeTimerModeEquf) == 0u)
        {
            timer.mode |= kEeTimerModeEquf;
            if (index == 2u)
            {
                g_eeT2Equf.fetch_add(1u, std::memory_order_relaxed);
            }
            if ((timer.mode & kEeTimerModeCmpe) != 0u)
            {
                interruptMask |= 1u << index;
            }
        }
        if (index == 2u && overflowReached)
        {
            g_eeT2Ovf.fetch_add(1u, std::memory_order_relaxed);
        }
        if (overflowReached && (timer.mode & kEeTimerModeOvff) == 0u)
        {
            timer.mode |= kEeTimerModeOvff;
            if (index == 2u)
            {
                g_eeT2Ovff.fetch_add(1u, std::memory_order_relaxed);
            }
            if ((timer.mode & kEeTimerModeOvfe) != 0u)
            {
                interruptMask |= 1u << index;
            }
        }
    }
    s_eeTimerBudget = std::min<uint64_t>(cyclesUntilNextEeTimerInterrupt(), 1u << 20);
    return interruptMask;
}

uint64_t PS2Memory::cyclesUntilNextEeTimerInterrupt() const noexcept
{
    uint64_t nearest = std::numeric_limits<uint64_t>::max();
    for (const EeTimer &timer : m_eeTimers)
    {
        if ((timer.mode & kEeTimerModeCue) == 0u)
        {
            continue;
        }

        const uint32_t count = timer.count & 0xFFFFu;
        const uint32_t compare = timer.compare & 0xFFFFu;
        const uint64_t compareDistance = ticksUntilMatch(count, compare);
        const uint64_t overflowDistance = 0x10000ull - count;
        uint64_t eventTicks = std::numeric_limits<uint64_t>::max();

        if ((timer.mode & kEeTimerModeCmpe) != 0u &&
            (timer.mode & kEeTimerModeEquf) == 0u)
        {
            eventTicks = compareDistance;
        }
        const bool overflowCanOccur = (timer.mode & kEeTimerModeZret) == 0u ||
                                      overflowDistance <= compareDistance;
        if (overflowCanOccur &&
            (timer.mode & kEeTimerModeOvfe) != 0u &&
            (timer.mode & kEeTimerModeOvff) == 0u)
        {
            eventTicks = std::min(eventTicks, overflowDistance);
        }
        if (eventTicks == std::numeric_limits<uint64_t>::max())
        {
            continue;
        }

        const uint64_t clockHz = eeTimerClock(timer.mode, m_rdram);
        const uint64_t numerator = eventTicks * kEeClockHz - timer.clockRemainder;
        const uint64_t cycles = (numerator + clockHz - 1u) / clockHz;
        nearest = std::min(nearest, std::max<uint64_t>(1u, cycles));
    }
    if (nearest != std::numeric_limits<uint64_t>::max() && s_eeTimerBacklog != 0u)
    {
        nearest = nearest > s_eeTimerBacklog ? nearest - s_eeTimerBacklog : 1u;
    }
    return nearest;
}

bool PS2Memory::isScratchpad(uint32_t address) const
{
    return ps2IsScratchpadAddress(address);
}

uint8_t *PS2Memory::mapVuMemory(uint32_t physAddr, uint32_t size, uint32_t &offset, uint32_t &limit)
{
    return const_cast<uint8_t *>(static_cast<const PS2Memory *>(this)->mapVuMemory(physAddr, size, offset, limit));
}

const uint8_t *PS2Memory::mapVuMemory(uint32_t physAddr, uint32_t size, uint32_t &offset, uint32_t &limit) const
{
    auto mapRange = [&](uint32_t base, uint32_t rangeSize, const uint8_t *ptr) -> const uint8_t *
    {
        if (!ptr || physAddr < base)
        {
            return nullptr;
        }
        const uint32_t local = physAddr - base;
        if (local >= rangeSize || size > (rangeSize - local))
        {
            return nullptr;
        }
        offset = local;
        limit = rangeSize;
        return ptr;
    };

    if (const uint8_t *ptr = mapRange(PS2_VU0_CODE_BASE, PS2_VU0_CODE_SIZE, m_vu0Code))
    {
        return ptr;
    }
    if (const uint8_t *ptr = mapRange(PS2_VU0_DATA_BASE, PS2_VU0_DATA_SIZE, m_vu0Data))
    {
        return ptr;
    }
    if (const uint8_t *ptr = mapRange(PS2_VU1_CODE_BASE, PS2_VU1_CODE_SIZE, m_vu1Code))
    {
        ps2x::gfxWait();
        return ptr;
    }
    const uint8_t *ptr = mapRange(PS2_VU1_DATA_BASE, PS2_VU1_DATA_SIZE, m_vu1Data);
    if (ptr) ps2x::gfxWait();
    return ptr;
}

uint32_t PS2Memory::translateAddress(uint32_t virtualAddress)
{
    if (isScratchpad(virtualAddress))
    {
        return ps2ScratchpadOffset(virtualAddress);
    }

    // EE uncached aliases of main RAM (per PS2 memory map):
    //   0x20000000-0x3FFFFFFF -> 32MB mirror of RDRAM
    // This includes the accelerated window rooted at 0x30100000.
    if (Ps2IsUncachedRamMirrorAddress(virtualAddress))
    {
        return virtualAddress & PS2_RAM_MASK;
    }

    // KSEG0/KSEG1 direct-mapped window.
    if (Ps2IsKseg01Address(virtualAddress))
    {
        return Ps2DirectMappedPhysicalAddress(virtualAddress);
    }

    // In this runtime, low segments are treated as physical-style addresses already.
    if (virtualAddress < 0x80000000)
    {
        return virtualAddress;
    }

    // KSEG2/KSEG3 are TLB mapped.
    if (Ps2IsKseg23Address(virtualAddress))
    {
        for (const auto &entry : m_tlbEntries)
        {
            if (entry.valid)
            {
                // PageMask uses bits [24:13]. Build an address-level mask (plus 4KB base page bits).
                const uint32_t mask = entry.mask & 0x01FFE000u;
                const uint32_t compareMask = ~(mask | 0xFFFu);
                if ((virtualAddress & compareMask) == (entry.vpn & compareMask))
                {
                    // TLB hit
                    const uint32_t pageOffsetMask = mask | 0xFFFu;
                    const uint32_t physBase = entry.pfn << 12;
                    return physBase | (virtualAddress & pageOffsetMask);
                }
            }
        }
        throw std::runtime_error("TLB miss for address: 0x" + std::to_string(virtualAddress));
    }

    return virtualAddress;
}

bool PS2Memory::tlbRead(uint32_t index, uint32_t &vpn, uint32_t &pfn, uint32_t &mask, bool &valid) const
{
    if (index >= m_tlbEntries.size())
    {
        return false;
    }

    const TLBEntry &entry = m_tlbEntries[index];
    vpn = entry.vpn;
    pfn = entry.pfn;
    mask = entry.mask;
    valid = entry.valid;
    return true;
}

bool PS2Memory::tlbWrite(uint32_t index, uint32_t vpn, uint32_t pfn, uint32_t mask, bool valid)
{
    if (index >= m_tlbEntries.size())
    {
        return false;
    }

    TLBEntry &entry = m_tlbEntries[index];
    entry.vpn = vpn & 0xFFFFF000u;
    entry.pfn = pfn & 0x000FFFFFu;
    entry.mask = mask & 0x01FFE000u;
    entry.valid = valid;
    return true;
}

int32_t PS2Memory::tlbProbe(uint32_t vpn) const
{
    const uint32_t normalizedVpn = vpn & 0xFFFFF000u;
    for (uint32_t i = 0; i < static_cast<uint32_t>(m_tlbEntries.size()); ++i)
    {
        const TLBEntry &entry = m_tlbEntries[i];
        if (!entry.valid)
        {
            continue;
        }

        const uint32_t mask = entry.mask & 0x01FFE000u;
        const uint32_t compareMask = ~(mask | 0xFFFu);
        if ((normalizedVpn & compareMask) == (entry.vpn & compareMask))
        {
            return static_cast<int32_t>(i);
        }
    }

    return -1;
}

uint8_t PS2Memory::read8(uint32_t address)
{
    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        return m_scratchpad[physAddr];
    }
    if (physAddr < PS2_RAM_SIZE)
    {
        return m_rdram[physAddr];
    }
    uint32_t vuOffset = 0;
    uint32_t vuLimit = 0;
    if (const uint8_t *vuMem = mapVuMemory(physAddr, sizeof(uint8_t), vuOffset, vuLimit))
    {
        (void)vuLimit;
        return vuMem[vuOffset];
    }
    else if (isIoRegister(physAddr))
    {
        uint32_t regAddr = physAddr & ~0x3;
        uint32_t value = readIORegister(regAddr);
        uint32_t shift = (physAddr & 3) * 8;
        return static_cast<uint8_t>((value >> shift) & 0xFF);
    }

    return 0;
}

uint16_t PS2Memory::read16(uint32_t address)
{
    if (address & 1)
    {
        throw std::runtime_error("Unaligned 16-bit read at address: 0x" + std::to_string(address));
    }

    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        return loadScalar<uint16_t>(m_scratchpad, physAddr, PS2_SCRATCHPAD_SIZE, "read16 scratchpad", address);
    }
    if (physAddr < PS2_RAM_SIZE)
    {
        return loadScalar<uint16_t>(m_rdram, physAddr, PS2_RAM_SIZE, "read16 rdram", address);
    }
    uint32_t vuOffset = 0;
    uint32_t vuLimit = 0;
    if (const uint8_t *vuMem = mapVuMemory(physAddr, sizeof(uint16_t), vuOffset, vuLimit))
    {
        return loadScalar<uint16_t>(vuMem, vuOffset, vuLimit, "read16 vu", address);
    }
    else if (isIoRegister(physAddr))
    {
        uint32_t regAddr = physAddr & ~0x3;
        uint32_t value = readIORegister(regAddr);
        uint32_t shift = (physAddr & 2) * 8;
        return static_cast<uint16_t>((value >> shift) & 0xFFFF);
    }

    return 0;
}

uint32_t PS2Memory::read32(uint32_t address)
{
    if (address & 3)
    {
        throw std::runtime_error("Unaligned 32-bit read at address: 0x" + std::to_string(address));
    }

    if (isGsPrivReg(address))
    {
        uint32_t off = address & 7;
        ps2x::gfxWait();
        const uint32_t regOff = (address - PS2_GS_PRIV_REG_BASE) & ~0x7u;
        if (regOff == kGsCsrRegOffset)
        {
            uint64_t val = gs_regs.csr.load();
            return (uint32_t)(val >> (off * 8));
        }
        uint64_t *reg = gsRegPtr(gs_regs, address);
        if (!reg)
            return 0;
        uint64_t val = *reg;
        return (uint32_t)(val >> (off * 8));
    }

    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        return loadScalar<uint32_t>(m_scratchpad, physAddr, PS2_SCRATCHPAD_SIZE, "read32 scratchpad", address);
    }
    if (physAddr < PS2_RAM_SIZE)
    {
        return loadScalar<uint32_t>(m_rdram, physAddr, PS2_RAM_SIZE, "read32 rdram", address);
    }
    uint32_t vuOffset = 0;
    uint32_t vuLimit = 0;
    if (const uint8_t *vuMem = mapVuMemory(physAddr, sizeof(uint32_t), vuOffset, vuLimit))
    {
        return loadScalar<uint32_t>(vuMem, vuOffset, vuLimit, "read32 vu", address);
    }
    else if (isIoRegister(physAddr))
    {
        return readIORegister(physAddr);
    }

    return 0;
}

uint64_t PS2Memory::read64(uint32_t address)
{
    if (address & 7)
    {
        throw std::runtime_error("Unaligned 64-bit read at address: 0x" + std::to_string(address));
    }

    if (isGsPrivReg(address))
    {
        ps2x::gfxWait();
        const uint32_t regOff = (address - PS2_GS_PRIV_REG_BASE) & ~0x7u;
        if (regOff == kGsCsrRegOffset)
        {
            return gs_regs.csr.load();
        }
        uint64_t *reg = gsRegPtr(gs_regs, address);
        return reg ? *reg : 0;
    }

    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        return loadScalar<uint64_t>(m_scratchpad, physAddr, PS2_SCRATCHPAD_SIZE, "read64 scratchpad", address);
    }
    if (physAddr < PS2_RAM_SIZE)
    {
        return loadScalar<uint64_t>(m_rdram, physAddr, PS2_RAM_SIZE, "read64 rdram", address);
    }
    uint32_t vuOffset = 0;
    uint32_t vuLimit = 0;
    if (const uint8_t *vuMem = mapVuMemory(physAddr, sizeof(uint64_t), vuOffset, vuLimit))
    {
        return loadScalar<uint64_t>(vuMem, vuOffset, vuLimit, "read64 vu", address);
    }

    // 64-bit IO read: compose from the two adjacent 32-bit IO register slots
    // to avoid any side-effects from read32 handlers.
    if (isIoRegister(address))
    {
        uint32_t lo = m_ioRegisters.count(address) ? m_ioRegisters[address] : 0u;
        uint32_t hi = m_ioRegisters.count(address + 4) ? m_ioRegisters[address + 4] : 0u;
        return static_cast<uint64_t>(lo) | (static_cast<uint64_t>(hi) << 32);
    }
    return (uint64_t)read32(address) | ((uint64_t)read32(address + 4) << 32);
}

__m128i PS2Memory::read128(uint32_t address)
{
    if (address & 15)
    {
        throw std::runtime_error("Unaligned 128-bit read at address: 0x" + std::to_string(address));
    }

    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        inRange(physAddr, sizeof(__m128i), PS2_SCRATCHPAD_SIZE, "read128 scratchpad", address);
        return _mm_loadu_si128(reinterpret_cast<__m128i *>(&m_scratchpad[physAddr]));
    }
    if (physAddr < PS2_RAM_SIZE)
    {
        inRange(physAddr, sizeof(__m128i), PS2_RAM_SIZE, "read128 rdram", address);
        return _mm_loadu_si128(reinterpret_cast<__m128i *>(&m_rdram[physAddr]));
    }
    uint32_t vuOffset = 0;
    uint32_t vuLimit = 0;
    if (const uint8_t *vuMem = mapVuMemory(physAddr, sizeof(__m128i), vuOffset, vuLimit))
    {
        inRange(vuOffset, sizeof(__m128i), vuLimit, "read128 vu", address);
        return _mm_loadu_si128(reinterpret_cast<const __m128i *>(vuMem + vuOffset));
    }

    if (physAddr == 0x10005000u)                                 // VIF1 FIFO: a quadword from the GS
    {
        alignas(16) uint8_t q[16] = {}; readFromGs(q, 16u);
        return _mm_load_si128(reinterpret_cast<const __m128i *>(q));
    }

    // 128-bit reads are primarily for quad-word loads in the EE, which are only valid for RAM areas
    // Return zeroes for unsupported areas
    return _mm_setzero_si128();
}

void PS2Memory::write8(uint32_t address, uint8_t value)
{
    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        m_scratchpad[physAddr] = value;
    }
    else if (physAddr < PS2_RAM_SIZE)
    {
        m_rdram[physAddr] = value;
    }
    else
    {
        uint32_t vuOffset = 0;
        uint32_t vuLimit = 0;
        if (uint8_t *vuMem = mapVuMemory(physAddr, sizeof(uint8_t), vuOffset, vuLimit))
        {
            (void)vuLimit;
            vuMem[vuOffset] = value;
            if (vuMem == m_vu0Code)
                markVU0CodeModified();
            else if (vuMem == m_vu1Code)
                markVU1CodeModified();
            return;
        }
    }
    if (isIoRegister(physAddr))
    {
        // IO registers - handle byte writes by modifying the appropriate byte in the word
        uint32_t regAddr = physAddr & ~0x3;
        uint32_t shift = (physAddr & 3) * 8;
        uint32_t mask = ~(0xFF << shift);
        uint32_t newValue = (m_ioRegisters[regAddr] & mask) | ((uint32_t)value << shift);
        writeIORegister(regAddr, newValue);
    }
}

void PS2Memory::write16(uint32_t address, uint16_t value)
{
    if (address & 1)
    {
        throw std::runtime_error("Unaligned 16-bit write at address: 0x" + std::to_string(address));
    }

    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        storeScalar<uint16_t>(m_scratchpad, physAddr, PS2_SCRATCHPAD_SIZE, value, "write16 scratchpad", address);
    }
    else if (physAddr < PS2_RAM_SIZE)
    {
        storeScalar<uint16_t>(m_rdram, physAddr, PS2_RAM_SIZE, value, "write16 rdram", address);
    }
    else
    {
        uint32_t vuOffset = 0;
        uint32_t vuLimit = 0;
        if (uint8_t *vuMem = mapVuMemory(physAddr, sizeof(uint16_t), vuOffset, vuLimit))
        {
            storeScalar<uint16_t>(vuMem, vuOffset, vuLimit, value, "write16 vu", address);
            if (vuMem == m_vu0Code)
                markVU0CodeModified();
            else if (vuMem == m_vu1Code)
                markVU1CodeModified();
            return;
        }
    }
    if (isIoRegister(physAddr))
    {
        uint32_t regAddr = physAddr & ~0x3;
        uint32_t shift = (physAddr & 2) * 8;
        uint32_t mask = ~(0xFFFF << shift);
        uint32_t newValue = (m_ioRegisters[regAddr] & mask) | ((uint32_t)value << shift);
        writeIORegister(regAddr, newValue);
    }
}

void PS2Memory::write32(uint32_t address, uint32_t value)
{
    if (address & 3)
    {
        throw std::runtime_error("Unaligned 32-bit write at address: 0x" + std::to_string(address));
    }

    if (isGsPrivReg(address))
    {
        uint32_t off = address & 7;
        ps2x::gfxWait();
        const uint32_t regOff = (address - PS2_GS_PRIV_REG_BASE) & ~0x7u;
        if (regOff == kGsCsrRegOffset)
        {
            // CSR: bits 0..1 of the low dword are write-one-to-clear status bits.
            // Done as a single atomic RMW -- see writeCsrHalf's comment.
            writeCsrHalf(gs_regs.csr, off, value);
        }
        else if (uint64_t *reg = gsRegPtr(gs_regs, address))
        {
            uint64_t mask = 0xFFFFFFFFULL << (off * 8);
            uint64_t newVal = (*reg & ~mask) | ((uint64_t)value << (off * 8));
            *reg = newVal;
        }
        return;
    }

    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        storeScalar<uint32_t>(m_scratchpad, physAddr, PS2_SCRATCHPAD_SIZE, value, "write32 scratchpad", address);
    }
    else if (physAddr < PS2_RAM_SIZE)
    {
        // Check if this might be code modification
        markModified(address, 4);

        storeScalar<uint32_t>(m_rdram, physAddr, PS2_RAM_SIZE, value, "write32 rdram", address);
    }
    else
    {
        uint32_t vuOffset = 0;
        uint32_t vuLimit = 0;
        if (uint8_t *vuMem = mapVuMemory(physAddr, sizeof(uint32_t), vuOffset, vuLimit))
        {
            storeScalar<uint32_t>(vuMem, vuOffset, vuLimit, value, "write32 vu", address);
            if (vuMem == m_vu0Code)
                markVU0CodeModified();
            else if (vuMem == m_vu1Code)
                markVU1CodeModified();
            return;
        }
    }
    if (isIoRegister(physAddr))
    {
        writeIORegister(physAddr, value);
    }
}

void PS2Memory::write64(uint32_t address, uint64_t value)
{
    if (address & 7)
    {
        throw std::runtime_error("Unaligned 64-bit write at address: 0x" + std::to_string(address));
    }

    if (isGsPrivReg(address))
    {
        ps2x::gfxWait();
        const uint32_t regOff = (address - PS2_GS_PRIV_REG_BASE) & ~0x7u;
        if (regOff == kGsCsrRegOffset)
        {
            // CSR: bits 0..1 are write-one-to-clear status bits. Done as a single
            // atomic RMW -- see writeCsrFull's comment.
            writeCsrFull(gs_regs.csr, value);
        }
        else if (uint64_t *reg = gsRegPtr(gs_regs, address))
        {
            *reg = value;

            // §12.1167: DISPFB watch on the **write64** path.
            //
            // ⚠ The first version of this probe instrumented only writeIORegister()'s 32-bit path
            // and reported "0 DISPFB writes", which contradicted the dumps (DISPFB2 = 0x1475 while
            // init sets 0x1400) -- so the PROBE was wrong, not the system (rule x). GS privileged
            // registers have FIVE write entry points (write8/16/32/64/128) and the generated guest
            // code stores DISPFB with a 64-bit store: func_00110E38 does
            // `Store64(0x12000090, ...)`. That lands HERE, not in the 32-bit path.
            if (regOff == 0x70u || regOff == 0x90u)
            {
                static const bool s_df = [] {
                    const char *e = std::getenv("PS2X_DISPFBWATCH");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_df)
                {
                    static std::atomic<uint32_t> s_n{0u};
                    static uint64_t s_prev1 = ~0ull, s_prev2 = ~0ull;
                    uint64_t &prev = (regOff == 0x70u) ? s_prev1 : s_prev2;
                    if (value != prev)
                    {
                        prev = value;
                        const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
                        if (k <= 40u)
                            std::cerr << "[dispfb] #" << std::dec << k
                                      << (regOff == 0x70u ? " DISPFB1" : " DISPFB2")
                                      << " w64 val=0x" << std::hex << value << std::dec
                                      << "  fbp=" << (unsigned)(value & 0x1FFull)
                                      << " fbw=" << (unsigned)((value >> 9) & 0x3Full)
                                      << " psm=" << (unsigned)((value >> 15) & 0x1Full)
                                      << std::endl;
                    }
                }
            }
        }
        return;
    }

    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        storeScalar<uint64_t>(m_scratchpad, physAddr, PS2_SCRATCHPAD_SIZE, value, "write64 scratchpad", address);
    }
    else if (physAddr < PS2_RAM_SIZE)
    {
        markModified(address, 8);
        storeScalar<uint64_t>(m_rdram, physAddr, PS2_RAM_SIZE, value, "write64 rdram", address);
    }
    else
    {
        uint32_t vuOffset = 0;
        uint32_t vuLimit = 0;
        if (uint8_t *vuMem = mapVuMemory(physAddr, sizeof(uint64_t), vuOffset, vuLimit))
        {
            storeScalar<uint64_t>(vuMem, vuOffset, vuLimit, value, "write64 vu", address);
            if (vuMem == m_vu0Code)
                markVU0CodeModified();
            else if (vuMem == m_vu1Code)
                markVU1CodeModified();
            return;
        }
    }
    if (isIoRegister(physAddr))
    {
        write32(address, (uint32_t)value);
        write32(address + 4, (uint32_t)(value >> 32));
    }
}

void PS2Memory::write128(uint32_t address, __m128i value)
{
    if (address & 15)
    {
        throw std::runtime_error("Unaligned 128-bit write at address: 0x" + std::to_string(address));
    }

    const bool scratch = isScratchpad(address);
    uint32_t physAddr = translateAddress(address);

    if (scratch)
    {
        inRange(physAddr, sizeof(__m128i), PS2_SCRATCHPAD_SIZE, "write128 scratchpad", address);
        _mm_storeu_si128(reinterpret_cast<__m128i *>(&m_scratchpad[physAddr]), value);
    }
    else if (physAddr < PS2_RAM_SIZE)
    {
        markModified(address, 16);
        inRange(physAddr, sizeof(__m128i), PS2_RAM_SIZE, "write128 rdram", address);
        _mm_storeu_si128(reinterpret_cast<__m128i *>(&m_rdram[physAddr]), value);
    }
    else
    {
        uint32_t vuOffset = 0;
        uint32_t vuLimit = 0;
        if (uint8_t *vuMem = mapVuMemory(physAddr, sizeof(__m128i), vuOffset, vuLimit))
        {
            inRange(vuOffset, sizeof(__m128i), vuLimit, "write128 vu", address);
            _mm_storeu_si128(reinterpret_cast<__m128i *>(vuMem + vuOffset), value);
            if (vuMem == m_vu0Code)
                markVU0CodeModified();
            else if (vuMem == m_vu1Code)
                markVU1CodeModified();
            return;
        }
    }
    if (physAddr == 0x10005000u)                                 // VIF1 FIFO: four VIF codes (the game opens path 3 again this way after reading from the GS)
    {
        alignas(16) uint8_t q[16]; _mm_store_si128(reinterpret_cast<__m128i *>(q), value);
        if (ps2x::gfxThreadOn() && !ps2x::gfxOnThread())
        {
            PendingTransfer pt; pt.fromScratchpad = false; pt.srcAddr = 0u; pt.qwc = 0u; pt.chainData.assign(q, q + 16);
            m_pendingVif1Transfers.push_back(std::move(pt)); postGraphicsTransfers();
        }
        else { processVIF1Data(q, 16u); if (m_gifArbiter) m_gifArbiter->drain(); }
        return;
    }
    if (isIoRegister(physAddr))
    {
        // Non-RAM 128-bit stores are modeled as two 64-bit stores.
        uint64_t lo = _mm_extract_epi64(value, 0);
        uint64_t hi = _mm_extract_epi64(value, 1);

        write64(address, lo);
        write64(address + 8, hi);
    }
}

bool PS2Memory::writeIORegister(uint32_t address, uint32_t value)
{
    size_t timerIndex = 0u;
    uint32_t timerOffset = 0u;
    if (decodeEeTimerRegister(address, timerIndex, timerOffset))
    {
        advanceEeTimers(0u);
        s_eeTimerBudget = 0u;   // the next interrupt may move
        EeTimer &timer = m_eeTimers[timerIndex];
        switch (timerOffset)
        {
        case kEeTimerCountOffset:
            timer.count = value & 0xFFFFu;
            timer.clockRemainder = 0u;
            break;
        case kEeTimerModeOffset:
        {
            const uint32_t previousMode = timer.mode;
            const uint32_t status = (previousMode & kEeTimerModeStatusMask) &~(value & kEeTimerModeStatusMask);
            timer.mode = (value & kEeTimerModeConfigMask) | status;
            if (((previousMode ^ timer.mode) & (kEeTimerModeClksMask | kEeTimerModeCue)) != 0u)
            {
                timer.clockRemainder = 0u;
            }
            break;
        }
        case kEeTimerCompareOffset:
            timer.compare = value & 0xFFFFu;
            break;
        case kEeTimerHoldOffset:
            timer.hold = value & 0xFFFFu;
            break;
        default:
            return false;
        }
        return true;
    }

    if (isGsPrivReg(address))
    {
        // NB: unreachable from write8/16/32/64 today since those all funnel IO
        // register writes through addresses in PS2_IO_BASE's range, which is
        // disjoint from PS2_GS_PRIV_REG_BASE; kept correct for direct callers.
        m_ioRegisters[address] = value;
        const uint32_t off = address & 7u;
        ps2x::gfxWait();
        const uint32_t regOff = (address - PS2_GS_PRIV_REG_BASE) & ~0x7u;
        if (regOff == kGsCsrRegOffset)
        {
            writeCsrHalf(gs_regs.csr, off, value);
        }
        else if (uint64_t *reg = gsRegPtr(gs_regs, address))
        {
            const uint64_t mask = 0xFFFFFFFFull << (off * 8u);
            *reg = (*reg & ~mask) | (static_cast<uint64_t>(value) << (off * 8u));

            // §12.1167: LOG EVERY DISPFB WRITE, WITH ITS DECODED FBP.
            //
            // The game draws every picture at page 187 (bb hex) and copies it to page 117 (75) or 304 (130), the two that are
            // shown in turn; pages 0-116 are the depth buffer. A display that stays black on 117 therefore means the copy at the
            // end of a round (Screen_Present, 1271a0) did not arrive, not that the wrong page is shown. (In the progressive mode the
            // pages are others.) DISPFB is written in two ways, by the store at 0x12000090/0x12000070 (sceGsPutDispEnv, 110e38)
            // and by the GIF registers 0x59/0x5b in gs_frontend.cpp, so both are watched.
            const uint32_t dfbOff = regOff;
            if (dfbOff == 0x70u || dfbOff == 0x90u)
            {
                static const bool s_df = [] {
                    const char *e = std::getenv("PS2X_DISPFBWATCH");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_df)
                {
                    const uint64_t full = *reg;
                    static std::atomic<uint32_t> s_n{0u};
                    static uint64_t s_last1 = ~0ull, s_last2 = ~0ull;
                    uint64_t &prev = (dfbOff == 0x70u) ? s_last1 : s_last2;
                    if (full != prev)
                    {
                        prev = full;
                        const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
                        if (k <= 40u)
                            std::cerr << "[dispfb] #" << std::dec << k
                                      << (dfbOff == 0x70u ? " DISPFB1" : " DISPFB2")
                                      << " (mmio 0x" << std::hex << address << ") val=0x" << full
                                      << std::dec
                                      << "  fbp=" << (unsigned)(full & 0x1FFull)
                                      << " fbw=" << (unsigned)((full >> 9) & 0x3Full)
                                      << " psm=" << (unsigned)((full >> 15) & 0x1Full)
                                      << std::endl;
                    }
                }
            }
        }
        m_gsWriteCount.fetch_add(1, std::memory_order_relaxed);
        return true;
    }

    if (address >= 0x10002000 && address <= 0x10002030)
    {
        if (address == 0x10002010)
        {
            m_ioRegisters[address] = value & ~(1u << 31);
            if (value & (1u << 30))
            {
                m_ioRegisters[0x10002000] = 0;
                m_ioRegisters[0x10002020] = 0;
                m_ioRegisters[0x10002030] = 0;
            }
        }
        else
        {
            m_ioRegisters[address] = value;
        }
        return true;
    }

    if (address == 0x1000E010u)
    {
        const uint32_t current = m_ioRegisters.count(address) ? m_ioRegisters[address] : 0u;
        uint32_t status = current & 0x3FFu;
        uint32_t mask = (current >> 16) & 0x3FFu;

        // D_STAT low bits are W1C status, high bits [16..25] toggle masks on write-one.
        status &= ~(value & 0x3FFu);
        mask ^= ((value >> 16) & 0x3FFu);

        uint32_t next = (current & ~((0x3FFu) | (0x3FFu << 16) | (1u << 31)));
        next |= status | (mask << 16);
        if ((status & mask) != 0u)
            next |= (1u << 31);
        m_ioRegisters[address] = next;
        return true;
    }

    m_ioRegisters[address] = value;

    if (address >= 0x10003C00u && address < 0x10003E00u)
    {
        ps2x::gfxWait();
        m_vifWriteCount.fetch_add(1, std::memory_order_relaxed);

        switch (address)
        {
        case 0x10003C00u:     // VIF1_STAT: only the direction can be written; from the CPU's side the FIFO starts empty
            m_vif1FromGs.clear();
            break;
        case 0x10003C10u:     // VIF1_FBRST
            if (value & 0x1u) // RST
            {
                std::memset(&vif1_regs, 0, sizeof(vif1_regs));
                m_vif1PendingPath2ImageQwc = 0u;
                m_vif1PendingPath2DirectHl = false;
            }
            if (value & 0x8u) // STC
            {
                vif1_regs.stat &= ~((1u << 8) | (1u << 9) | (1u << 10) | (1u << 11) | (1u << 12) | (1u << 13));
            }
            break;
        case 0x10003C30u:
            vif1_regs.mark = value & 0xFFFFu;
            vif1_regs.stat &= ~(1u << 6); // clear MRK flag on CPU write
            break;
        case 0x10003C40u:
            vif1_regs.cycle = value & 0xFFFFu;
            break;
        case 0x10003C50u:
            vif1_regs.mode = value & 0x3u;
            break;
        case 0x10003C60u:
            vif1_regs.num = value & 0xFFu;
            break;
        case 0x10003C70u:
            vif1_regs.mask = value;
            break;
        case 0x10003C80u:
            vif1_regs.code = value;
            break;
        case 0x10003C90u:
            vif1_regs.itops = value & 0x3FFu;
            break;
        case 0x10003CA0u:
            vif1_regs.base = value & 0x3FFu;
            break;
        case 0x10003CB0u:
            vif1_regs.ofst = value & 0x3FFu;
            break;
        case 0x10003CC0u:
            vif1_regs.tops = value & 0x3FFu;
            break;
        case 0x10003CD0u:
            vif1_regs.itop = value & 0x3FFu;
            break;
        case 0x10003CE0u:
            vif1_regs.top = value & 0x3FFu;
            break;
        default:
            break;
        }

        return true;
    }

    if (address >= 0x10003800u && address < 0x10003A00u)
    {
        m_vifWriteCount.fetch_add(1, std::memory_order_relaxed);
        return true;
    }

    if (address >= 0x10008000 && address < 0x1000F000)
    {
        if ((address & 0xFF) == 0x00 && (value & 0x100))
        {
            const auto dctrlIt = m_ioRegisters.find(0x1000E000u);
            const bool dmacEnabled = (dctrlIt == m_ioRegisters.end()) || ((dctrlIt->second & 0x1u) != 0u);
            if (!dmacEnabled)
            {
                return true;
            }

            const uint32_t channelBase = address & 0xFFFFFF00;
            const uint32_t madr = m_ioRegisters[channelBase + 0x10];
            const uint32_t qwc = m_ioRegisters[channelBase + 0x20];
            m_dmaStartCount.fetch_add(1, std::memory_order_relaxed);

            // SPR DMA (ch8 fromSPR 0x1000D000 / ch9 toSPR 0x1000D400). The merge deleted the
            // ~250-line implementation; these starts now fall through this hook UNHANDLED, so
            // the transfer never runs and the busy bit never clears. Before restoring 250 lines
            // on static evidence, establish whether this boot REACHES them at all -- the ack
            // path taught that "the code is referenced somewhere in the image" and "the code
            // runs in the boot we actually get" are different claims.
            // ===== SPR DMA RESTORED (PLAN 12.1093) =====
            //
            // DMAC ch8 = fromSPR (scratchpad -> main RAM) at 0x1000D000
            //       ch9 = toSPR   (main RAM -> scratchpad) at 0x1000D400
            // (PS2 DMAC channel order: 0 VIF0, 1 VIF1, 2 GIF, 3 fromIPU, 4 toIPU,
            //  5 SIF0, 6 SIF1, 7 SIF2, 8 fromSPR, 9 toSPR.)
            //
            // An earlier merge had dropped this and the starts fell through: nothing was copied and the STR busy bit stayed set.
            // Measured then: 13 lost transfers per boot, all `madr=0x4d9160 qwc=0x291 sadr=0x70000000`. That is the game's table of
            // the picture memory (2910 hex bytes): Scratchpad_Load (26bf50) fetches it before the packets of a picture are built,
            // Scratchpad_Save (26bed0) puts it back. The scratchpad also holds the stack during World_Update (from 0x70003FF0 down).
            //
            // Deliberately synchronous: the guest polls STR to detect completion, and a
            // transfer that completes instantly is indistinguishable to it from a fast one.
            // Doing it inline also avoids inventing a new async path for a channel whose
            // ordering guarantees are not modelled anywhere else in this runtime.
            if (channelBase == 0x1000D000u || channelBase == 0x1000D400u)
            {
                const bool toSpr = (channelBase == 0x1000D400u);
                const uint32_t sadrRaw = m_ioRegisters[channelBase + 0x80];
                uint32_t sprOff = sadrRaw & (PS2_SCRATCHPAD_SIZE - 1u);
                uint32_t mainOff = madr & 0x01FFFFFFu;
                uint64_t bytes = static_cast<uint64_t>(qwc) * 16ull;

                // Clamp to BOTH buffers rather than trusting the guest's qwc. A bad qwc here
                // would memcpy past a 16 KB heap buffer -- report the clamp instead of hiding it.
                uint64_t maxSpr = (sprOff < PS2_SCRATCHPAD_SIZE) ? (PS2_SCRATCHPAD_SIZE - sprOff) : 0ull;
                uint64_t maxMain = (mainOff < PS2_RAM_SIZE) ? (PS2_RAM_SIZE - mainOff) : 0ull;
                const uint64_t want = bytes;
                bytes = std::min(bytes, std::min(maxSpr, maxMain));

                // ⭐ CHAIN MODE (§12.1143). CHCR bits [3:2] select the mode, and this site is
                // reached in BOTH: the ordinary transfers use chcr=0x101 (MOD=00, QWC-driven), but
                // Mesh_RunModifiers (1ec910: moving texture coordinates, waves) uses **chcr=0x105 (MOD=01, CHAIN)
                // with QWC=0** and drives the transfer from TADR instead:
                //     0x1ed204  sw $zero, D9_QWC     ; QWC = 0
                //     0x1ed228  sw $a0,   D9_TADR    ; the tag chain
                //     0x1ed238  sw $v0,   D9_CHCR    ; 0x105 -> MOD=01 STR=1
                // A qwc-only implementation moves ZERO bytes there. Raising D_STAT for that would
                // manufacture a completion for a transfer that never ran -- the guest stops waiting
                // and then consumes whatever stale bytes were already in scratchpad. Measured:
                // every post-fix run contains exactly one `chcr=0x105 qwc=0x0 sadr=0x70000180
                // moved=0`, and 0x70000180 is this call site's SADR.
                const uint32_t dmaMode = (value >> 2) & 0x3u;
                bool chainOk = true;
                if (dmaMode == 1u)
                {
                    bytes = 0u;
                    if (!toSpr)
                    {
                        // fromSPR destination-chain is NOT implemented and has never been observed
                        // here. Refuse to fabricate a completion for it -- an honest wedge is
                        // debuggable, a fabricated one corrupts data far downstream (§12.1143).
                        // ===== PLAN 12.1806: fromSPR DESTINATION CHAIN. =====
                        // This is where the port parked after 12.1804 got the field bank loaded:
                        // the guest kicks chcr=0x105 on D8 and then spins on a D_STAT bit that was
                        // never raised, because chainOk stayed false here.
                        // The layout was NOT inferred -- 12.1805 dumped the scratchpad at SADR and
                        // the first qword decodes, with the SAME field extraction the working toSPR
                        // walker uses, as:
                        //     0b 00 00 10 30 4d 9a 00  ->  qwc=11  id=1  addr=0x009A4D30
                        // and the address is a valid main-RAM address that varies per call
                        // (0x009A4D30, 0x009A3B30, ...), which is what a real destination chain
                        // looks like. So this mirrors the toSPR walker with the direction reversed:
                        // for fromSPR the tags live in SCRATCHPAD and ADDR is the MAIN RAM
                        // DESTINATION, with each tag's payload following it in scratchpad.
                        // Every tag is logged for the first few transfers, and a clamp is reported
                        // rather than silently truncating. PS2X_NO_SPR_DESTCHAIN=1 is the control.
                        static const bool kNoDestChain = []
                        {
                            const char *e = std::getenv("PS2X_NO_SPR_DESTCHAIN");
                            return e != nullptr && e[0] != 0x30;
                        }();
                        if (kNoDestChain || m_scratchpad == nullptr || m_rdram == nullptr)
                        {
                            chainOk = false;
                            std::cerr << "[sprdma] UNIMPLEMENTED fromSPR CHAIN chcr=0x" << std::hex << value
                                      << " tadr=0x" << m_ioRegisters[channelBase + 0x30]
                                      << std::dec << " -- D_STAT NOT raised" << std::endl;
                        }
                        else
                        {
                            static int s_nDest = 0;
                            const bool verbose = (s_nDest++ < 6);
                            uint32_t sprPos = sprOff & (PS2_SCRATCHPAD_SIZE - 1u);
                            uint32_t tagsSeen = 0u;
                            for (; tagsSeen < PS2_SCRATCHPAD_SIZE / 16u; ++tagsSeen)
                            {
                                if (static_cast<uint64_t>(sprPos) + 16ull > PS2_SCRATCHPAD_SIZE) break;
                                uint64_t tag = 0ull;
                                std::memcpy(&tag, m_scratchpad + sprPos, 8u);
                                const uint32_t tQwc = static_cast<uint32_t>(tag & 0xFFFFu);
                                const uint32_t tId = static_cast<uint32_t>((tag >> 28) & 0x7ull);
                                const uint32_t tAddr = static_cast<uint32_t>((tag >> 32) & 0x7FFFFFFFull);
                                const uint32_t dOff = tAddr & 0x01FFFFF0u;
                                const uint32_t dataPos = sprPos + 16u;
                                const uint64_t want2 = static_cast<uint64_t>(tQwc) * 16ull;
                                const uint64_t roomSpr = (dataPos < PS2_SCRATCHPAD_SIZE)
                                                             ? (PS2_SCRATCHPAD_SIZE - dataPos) : 0ull;
                                const uint64_t roomMain = (dOff < PS2_RAM_SIZE) ? (PS2_RAM_SIZE - dOff) : 0ull;
                                const uint64_t move = std::min(want2, std::min(roomSpr, roomMain));
                                if (verbose)
                                    std::cerr << "[destchain] tag#" << tagsSeen << " qwc=" << tQwc
                                              << " id=" << tId << " -> 0x" << std::hex << dOff
                                              << std::dec << " move=" << move << std::endl;
                                if (move != 0ull)
                                {
                                    std::memcpy(m_rdram + dOff, m_scratchpad + dataPos,
                                                static_cast<size_t>(move));
                                    bytes += move;
                                }
                                if (move != want2)
                                    std::cerr << "[destchain] CLAMPED want=" << want2
                                              << " moved=" << move << std::endl;
                                sprPos = dataPos + static_cast<uint32_t>(want2);
                                // Only 7 (end) terminates. 0 (cnts) differs from 1 (cnt) in stall control alone: the next
                                // tag follows it. The game pads unused slots with zero quadwords, which are cnts tags of
                                // length 0 (ribbon builder 0x1BEB50); stopping there left stale memory in the shape and VIF1
                                // ran into it.
                                if (tId == 7u) break;
                                if (tId > 1u)
                                {
                                    std::cerr << "[destchain] unexpected tag id=" << tId
                                              << " -- stopping" << std::endl;
                                    break;
                                }
                            }
                            // 12.1806a: DO NOT write channelBase + 0x00 -- that is CHCR, not SADR.
                            // The first draft stored sprPos there, clobbering the channel control
                            // register, and the very next run produced a DirectJump to 0x004D2FC0
                            // (the SLE block buffer -- a DATA address) with pc == ra == target, plus
                            // a LOWER frame count than the run before it. SADR is channelBase+0x80
                            // and is already advanced by sadrRaw + bytes at the end of this handler,
                            // exactly as the toSPR chain relies on, so nothing needs writing here.
                            (void)sprPos;
                            // 12.1835: print the REGION BASES once. [upsrc] prints the upload source pointer; the
                            // difference against these names the region it lives in. This site was chosen because
                            // 12.1807 measured it running 18,501 times, so unlike the last three probes it is
                            // certain to execute -- and it has both m_rdram and m_scratchpad in scope.
                            {
                                static bool s_once = false;
                                if (!s_once)
                                {
                                    s_once = true;
                                    std::fprintf(stderr,
                                                 "\n[membase] rdram=%p size=0x%X | scratchpad=%p size=0x%X | vram base is in the GS\n",
                                                 (const void *)m_rdram, (unsigned)PS2_RAM_SIZE,
                                                 (const void *)m_scratchpad, (unsigned)PS2_SCRATCHPAD_SIZE);
                                    std::fflush(stderr);
                                }
                            }
                            if (verbose) std::cerr << "[destchain] fromSPR chain done: " << tagsSeen
                                      << " tags, " << bytes << " bytes -- D_STAT WILL be raised"
                                      << std::endl;
                        }
                        // ===== PLAN 12.1805: DUMP THE TAG BEFORE WRITING A WALKER. =====
                        // This is where the port now parks (12.1804: it is the last EE-side line of
                        // the run, and the guest spins on a D_STAT bit that is never raised because
                        // chainOk stays false here). Implementing a fromSPR destination-chain walker
                        // on an INFERRED tag layout is exactly the mistake this project has already
                        // paid for, so dump the bytes first and let them name the format.
                        // For fromSPR the source is the SCRATCHPAD, so the tags are at SADR -- the
                        // mirror of the toSPR path below, which reads tags from main RAM at TADR.
                        // Decoded with the SAME field extraction the working toSPR walker uses, so
                        // a plausible-looking result is evidence the two share a layout, and a
                        // nonsensical one says the source is somewhere else entirely.
                        if (m_scratchpad != nullptr)
                        {
                            static int s_nSprTag = 0;
                            if (s_nSprTag++ < 4)
                            {
                                const uint32_t off = sprOff & (PS2_SCRATCHPAD_SIZE - 1u);
                                std::cerr << "[sprtag] sadr_off=0x" << std::hex << off
                                          << " madr=0x" << m_ioRegisters[channelBase + 0x10]
                                          << " qwc=0x" << m_ioRegisters[channelBase + 0x20]
                                          << std::dec << " scratchpad[sadr..+64]:" << std::endl;
                                for (uint32_t r = 0; r < 4u; ++r)
                                {
                                    std::cerr << "[sprtag]   +0x" << std::hex << (r * 16u) << " ";
                                    for (uint32_t c = 0; c < 16u; ++c)
                                    {
                                        const uint32_t a = (off + r * 16u + c) &
                                                           (PS2_SCRATCHPAD_SIZE - 1u);
                                        const unsigned b = m_scratchpad[a];
                                        std::cerr << (b < 16 ? "0" : "") << b << " ";
                                    }
                                    std::cerr << std::dec << std::endl;
                                }
                                uint64_t t0 = 0ull;
                                std::memcpy(&t0, m_scratchpad + off, 8u);
                                std::cerr << "[sprtag]   decoded as a DMAtag: qwc=" << (t0 & 0xFFFFull)
                                          << " id=" << ((t0 >> 28) & 0x7ull)
                                          << " addr=0x" << std::hex
                                          << ((t0 >> 32) & 0x7FFFFFFFull) << std::dec
                                          << "   (addr must land in RAM for this to be the layout)"
                                          << std::endl;
                            }
                        }
                    }
                    else if (m_scratchpad != nullptr && m_rdram != nullptr)
                    {
                        // toSPR source chain: tags live in main RAM at TADR; each tag's payload is
                        // copied into scratchpad, which auto-advances from SADR.
                        uint32_t tagAddr = m_ioRegisters[channelBase + 0x30] & 0x01FFFFF0u;
                        uint32_t sprPos = sprOff;
                        uint32_t tagsSeen = 0u;
                        for (; tagsSeen < 512u; ++tagsSeen)
                        {
                            if (static_cast<uint64_t>(tagAddr) + 16ull > PS2_RAM_SIZE) break;
                            uint64_t tag = 0ull;
                            std::memcpy(&tag, m_rdram + tagAddr, 8u);
                            const uint32_t tQwc = static_cast<uint32_t>(tag & 0xFFFFu);
                            const uint32_t tId = static_cast<uint32_t>((tag >> 28) & 0x7ull);
                            const uint32_t tAddr = static_cast<uint32_t>((tag >> 32) & 0x7FFFFFFFull);

                            uint32_t dataAddr = 0u;
                            bool endChain = false;
                            switch (tId)   // same ID semantics as the GIF/VIF walker above
                            {
                            case 0: dataAddr = tAddr;        tagAddr += 16u;                        endChain = true; break;
                            case 1: dataAddr = tagAddr + 16u; tagAddr = dataAddr + tQwc * 16u;                        break;
                            case 2: dataAddr = tagAddr + 16u; tagAddr = tAddr;                                        break;
                            case 3:
                            case 4: dataAddr = tAddr;        tagAddr += 16u;                                          break;
                            case 7: dataAddr = tAddr;        tagAddr += 16u;                        endChain = true; break;
                            default:
                                // call/ret (5/6) need the ASR stack; not seen on this channel.
                                std::cerr << "[sprdma] CHAIN unhandled tag id=" << tId
                                          << " at 0x" << std::hex << tagAddr << std::dec << std::endl;
                                endChain = true;
                                break;
                            }

                            uint64_t want2 = static_cast<uint64_t>(tQwc) * 16ull;
                            const uint32_t dOff = dataAddr & 0x01FFFFFFu;
                            const uint64_t roomSpr = (sprPos < PS2_SCRATCHPAD_SIZE) ? (PS2_SCRATCHPAD_SIZE - sprPos) : 0ull;
                            const uint64_t roomMain = (dOff < PS2_RAM_SIZE) ? (PS2_RAM_SIZE - dOff) : 0ull;
                            const uint64_t move = std::min(want2, std::min(roomSpr, roomMain));
                            if (move != 0ull)
                            {
                                std::memcpy(m_scratchpad + sprPos, m_rdram + dOff, static_cast<size_t>(move));
                                sprPos += static_cast<uint32_t>(move);
                                bytes += move;
                            }
                            if (move != want2)
                                std::cerr << "[sprdma] CHAIN CLAMPED want=" << want2 << " moved=" << move << std::endl;
                            if (endChain) break;
                        }
                        m_ioRegisters[channelBase + 0x30] = tagAddr;
                    }
                }
                else if (bytes != 0u && m_scratchpad != nullptr && m_rdram != nullptr)
                {
                    if (toSpr)
                        std::memcpy(m_scratchpad + sprOff, m_rdram + mainOff, static_cast<size_t>(bytes));
                    else
                        std::memcpy(m_rdram + mainOff, m_scratchpad + sprOff, static_cast<size_t>(bytes));
                }

                // Retire the channel: clear STR (bit 8), drain QWC, advance MADR/SADR. Without
                // clearing STR the guest's completion poll never ends -- which is the actual
                // failure this restores.
                m_ioRegisters[channelBase + 0x00] = value & ~0x100u;
                m_ioRegisters[channelBase + 0x20] = 0u;
                m_ioRegisters[channelBase + 0x10] = madr + static_cast<uint32_t>(bytes);
                m_ioRegisters[channelBase + 0x80] = sadrRaw + static_cast<uint32_t>(bytes);

                // ⭐ RAISE D_STAT's CHANNEL INTERRUPT BIT (§12.1141). Clearing STR is NOT enough:
                // the guest ALSO polls D_STAT (0x1000E010) for the per-channel completion bit, and
                // that poll is a tight busy-wait with no timeout and no yield --
                //     0x1ed2dc  lw   $v0, 0x1000E010
                //     0x1ed330  andi $v0, $v0, 0x200      ; ch9 (toSPR)
                //     0x1ed33c  bnez -> spin WHILE CLEAR
                //     0x1ed430  andi $v0, $v0, 0x100      ; ch8 (fromSPR)
                // -- so with the bit never set, the EE thread spins forever inside Mesh_RunModifiers'
                // tail. That is exactly the observed wedge: element[127]'s update never returns, the
                // round of UpdateAll (139f60) stops at object 127, the EVD record is never retired and
                // the title waits for ever in step 32 (hex, its menu), part 2.
                //
                // ⚠ This completes the SPR restore of §12.1090, which moved the DATA but not the
                // STATUS and was recorded at the time as "did NOT move the frontier". It didn't,
                // because a transfer nobody is told about is invisible to the guest.
                // Same CIS/mask/bit-31 semantics as raiseDStatChannel(): low 10 bits are the
                // per-channel status, [16..25] the masks, bit 31 the aggregate.
                if (chainOk)
                {
                    const uint32_t chBit = toSpr ? 9u : 8u;
                    uint32_t dstat = m_ioRegisters.count(0x1000E010u) ? m_ioRegisters[0x1000E010u] : 0u;
                    dstat |= (1u << chBit);
                    const uint32_t status = dstat & 0x3FFu;
                    const uint32_t mask = (dstat >> 16) & 0x3FFu;
                    if ((status & mask) != 0u)
                        dstat |= (1u << 31);
                    else
                        dstat &= ~(1u << 31);
                    m_ioRegisters[0x1000E010u] = dstat;
                }

                static std::atomic<uint32_t> s_sprStarts{0u};
                const uint32_t n = s_sprStarts.fetch_add(1u, std::memory_order_relaxed);
                if (n < 12u || (n & 255u) == 0u)
                {
                    std::cerr << "[sprdma] start #" << std::dec << n
                              << (toSpr ? " toSPR" : " fromSPR")
                              << " chcr=0x" << std::hex << value
                              << " madr=0x" << madr
                              << " qwc=0x" << qwc
                              << " sadr=0x" << sadrRaw
                              << std::dec << " moved=" << bytes
                              // ⚠ `want` is derived from QWC and is MEANINGLESS in chain mode (QWC
                              // is 0 there by design; the length comes from the tags). Printing
                              // "CLAMPED(want=0)" next to a correct 656-byte chain transfer reads as
                              // a truncation that did not happen -- exactly the class of misleading
                              // log line that has cost this investigation the most (§12.1143).
                              << (dmaMode == 1u
                                      ? " [CHAIN, qwc n/a]"
                                      : (want != bytes ? " CLAMPED(want=" : " (want="))
                              << (dmaMode == 1u ? std::string() : std::to_string(want))
                              << (dmaMode == 1u ? "" : ")")
                              << std::endl;
                }
                return true;
            }

            // §12.1145: POSITIVE census of the GIF/VIF -> GS path.
            //
            // The port now runs the full scene ladder and responds to input (§12.1144) but renders
            // no imagery. Before theorising, establish which of the three gates on this path is
            // actually closed, by COUNTING -- not by grepping for a tag's absence, which has cost
            // five retractions this session (rule dccxiv).
            //   gate 1  m_gsVRAM == nullptr        -> GIF/VIF1 starts dropped entirely here
            //   gate 2  m_path3Masked              -> writeGifPacket/GS upload dropped (2152/2344)
            //   gate 3  neither -> the transfer is enqueued and the path is live
            // PS2X_GSCENSUS=1 enables; prints every 256 starts so it is a RATE, not a ladder
            // (rule ii), and reports the gate state at each sample.
            if (channelBase == 0x1000A000u || channelBase == 0x10009000u || channelBase == 0x10008000u)
            {
                static const bool s_census = [] {
                    const char *e = std::getenv("PS2X_GSCENSUS");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_census)
                {
                    static std::atomic<uint32_t> s_gifStarts{0u};
                    static std::atomic<uint32_t> s_gifDropped{0u};
                    const bool passes = (m_gsVRAM != nullptr) || (channelBase == 0x10008000u);
                    if (!passes) s_gifDropped.fetch_add(1u, std::memory_order_relaxed);
                    const uint32_t gk = s_gifStarts.fetch_add(1u, std::memory_order_relaxed) + 1u;
                    if (gk <= 3u || (gk % 256u) == 0u)
                        std::cerr << "[gscensus] starts=" << std::dec << gk
                                  << " droppedAtGate1=" << s_gifDropped.load()
                                  << " ch=0x" << std::hex << channelBase
                                  << std::dec << " gsVRAM=" << (m_gsVRAM ? "OK" : "**NULL**")
                                  << " path3Masked=" << (m_path3Masked ? "**YES**" : "no")
                                  << " qwc=0x" << std::hex << qwc
                                  << " chcr=0x" << value << std::dec << std::endl;
                }
            }

            // ===== PLAN 12.1858: DMA CHANNEL 4 (toIPU) -- THE MISSING PRODUCER. =====
            // 12.1857 found radiataFmvFeed had NO caller anywhere in the tree, so the decoder was
            // fed zero bytes, so radiataFmvWriteFrame correctly declined to write, so the guest
            // frame buffer kept its stale contents and the blitter uploaded those forever. The
            // consumer half (radiata_overrides.cpp) was always wired; this is the half that was
            // not. Neither 0x1000B400 (toIPU) nor 0x1000B000 (fromIPU) appeared anywhere in this
            // file -- the IPU channels were simply unimplemented.
            // Tag decoding mirrors the existing source-chain walker above, deliberately, rather
            // than being re-derived: same QWC/ID/ADDR/IRQ bit positions, same case 0-7 semantics.
            if (channelBase == 0x1000B400u && m_rdram != nullptr && ((value >> 8) & 1u) != 0u)
            {
                const uint32_t mode = (value >> 2) & 3u;
                uint64_t fedBytesNow = 0ull;
                uint32_t blocks = 0u;
                uint32_t lastData = madr;
                uint32_t endTagAddr = 0u;
                bool irqPending = false;

                auto feedBlock = [&](uint32_t addr, uint32_t qwCount)
                {
                    if (qwCount == 0u)
                        return;
                    const uint32_t phys = addr & 0x01FFFFF0u;
                    if (phys >= PS2_RAM_SIZE)
                        return;
                    uint64_t bytes = static_cast<uint64_t>(qwCount) * 16ull;
                    if (phys + bytes > PS2_RAM_SIZE)
                        bytes = PS2_RAM_SIZE - phys;
                    if (bytes == 0ull)
                        return;
                    // ===== PLAN 12.1863: IS THIS EVEN AN ELEMENTARY STREAM? =====
                    // [decstat] shows the decoder emitting 640x704 flat-grey frames with pts=-1,
                    // byte-identical to each other. The movie is 640x448; 0x2C0 vs 0x1C0 differs by
                    // ONE BIT, which is the signature of a misaligned bitstream rather than a failed
                    // decode. So the question is no longer "why so few feeds" but "are the bytes I
                    // feed actually the video ES, starting where it should start?"
                    // MPEG-2 start codes are 00 00 01 xx; a sequence header is 00 00 01 B3.
                    {
                        static std::atomic<uint32_t> s_esN{0u};
                        const uint32_t en = s_esN.fetch_add(1u, std::memory_order_relaxed) + 1u;
                        if (en <= 10u || (en % 50u) == 0u)
                        {
                            const uint8_t *q0 = m_rdram + phys;
                            const uint8_t *q = q0;
                            int firstSC = -1;
                            // 12.1864: the sequence header at block #1 is byte-aligned and declares
                            // 640x704 itself, so "misaligned bitstream" is refuted -- the decoder
                            // reads what it is given. But later blocks show long zero runs, and real
                            // MPEG-2 video is dense. If the fed buffer is mostly zeros, the all-zero
                            // coefficients behind the 0x82 grey are explained by there being no
                            // picture data to decode. Density decides it; an 8-byte head sample
                            // cannot.
                            uint32_t nzBytes = 0u;
                            // 12.1865: dense data + "Missing picture start code" x2110 + damaged
                            // slices is NOT an empty buffer and NOT a misaligned one. It is the
                            // signature of a VIDEO decoder being fed a MULTIPLEXED stream. PSS/PES
                            // carries pack headers (00 00 01 BA), system headers (BB), padding (BE)
                            // and audio PES (BD/C0-DF) interleaved with video PES (E0-EF). A video
                            // ES contains NONE of those -- only 00 (picture), B3 (sequence), B8
                            // (GOP) and 01-AF (slices). Classifying the start codes decides it.
                            uint32_t scPic = 0u, scSeq = 0u, scGop = 0u, scSlice = 0u;
                            uint32_t scPack = 0u, scSys = 0u, scPad = 0u, scAudio = 0u, scVideoPes = 0u;
                            for (size_t z = 0; z + 3 < static_cast<size_t>(bytes); ++z)
                            {
                                if (q0[z] != 0u || q0[z + 1] != 0u || q0[z + 2] != 1u) continue;
                                const uint8_t c = q0[z + 3];
                                if (c == 0x00u) ++scPic;
                                else if (c == 0xB3u) ++scSeq;
                                else if (c == 0xB8u) ++scGop;
                                else if (c >= 0x01u && c <= 0xAFu) ++scSlice;
                                else if (c == 0xBAu) ++scPack;
                                else if (c == 0xBBu) ++scSys;
                                else if (c == 0xBEu) ++scPad;
                                else if (c == 0xBDu || (c >= 0xC0u && c <= 0xDFu)) ++scAudio;
                                else if (c >= 0xE0u && c <= 0xEFu) ++scVideoPes;
                            }
                            for (size_t z = 0; z < static_cast<size_t>(bytes); ++z)
                                if (q0[z] != 0u) ++nzBytes;
                            const size_t scan = (bytes < 4096ull) ? static_cast<size_t>(bytes) : 4096u;
                            for (size_t z = 0; z + 3 < scan; ++z)
                                if (q[z] == 0u && q[z + 1] == 0u && q[z + 2] == 1u)
                                { firstSC = static_cast<int>(z); break; }
                            std::fprintf(stderr,
                                         "%c[esbytes] #%u phys=0x%08X len=%llu head=%02X %02X %02X %02X "
                                         "%02X %02X %02X %02X | firstStartCode=%d code=0x%02X nonZero=%u/%llu | pic=%u seq=%u gop=%u slice=%u || pack=%u sys=%u pad=%u audioPES=%u videoPES=%u", 10,
                                         en, phys, (unsigned long long)bytes,
                                         q[0], q[1], q[2], q[3], q[4], q[5], q[6], q[7],
                                         firstSC,
                                         (firstSC >= 0) ? q[firstSC + 3] : 0u,
                                         nzBytes, (unsigned long long)bytes,
                                         scPic, scSeq, scGop, scSlice,
                                         scPack, scSys, scPad, scAudio, scVideoPes);
                            std::fflush(stderr);
                        }
                    }
                    // PS2X_IPU_ES_DUMP=<file>: every byte handed to the video decoder, in order.
                    {
                        static std::FILE *s_esDump = []() -> std::FILE * {
                            const char *path = std::getenv("PS2X_IPU_ES_DUMP");
                            return (path != nullptr && path[0] != 0) ? std::fopen(path, "wb") : nullptr;
                        }();
                        if (s_esDump != nullptr)
                        {
                            std::fwrite(m_rdram + phys, 1u, static_cast<size_t>(bytes), s_esDump);
                            std::fflush(s_esDump);
                        }
                    }
                    ps2_stubs::radiataFmvFeed(m_rdram + phys, static_cast<size_t>(bytes));
                    fedBytesNow += bytes;
                    lastData = phys + static_cast<uint32_t>(bytes);
                    ++blocks;
                };

                if (mode == 0u)
                {
                    feedBlock(madr, qwc);
                }
                else if (mode == 1u)
                {
                    uint32_t tagAddr = m_ioRegisters.count(channelBase + 0x30u)
                                           ? m_ioRegisters[channelBase + 0x30u]
                                           : 0u;
                    uint32_t asr0 = 0u, asr1 = 0u, asp = 0u;
                    for (uint32_t guard = 0u; guard < 4096u; ++guard)
                    {
                        const uint32_t physTag = tagAddr & 0x01FFFFF0u;
                        if (physTag + 16u > PS2_RAM_SIZE)
                            break;
                        uint64_t tag = 0ull;
                        std::memcpy(&tag, m_rdram + physTag, sizeof(tag));
                        const uint32_t tagQwc = static_cast<uint32_t>(tag & 0xFFFFull);
                        const uint32_t id = static_cast<uint32_t>((tag >> 28) & 0x7ull);
                        const bool tagIrq = ((tag >> 31) & 0x1ull) != 0ull;
                        const uint32_t addr = static_cast<uint32_t>((tag >> 32) & 0x7FFFFFFFull);
                        uint32_t dataAddr = 0u;
                        bool endChain = false;
                        switch (id)
                        {
                        case 0: dataAddr = addr;          tagAddr += 16u; endChain = true; break;
                        case 1: dataAddr = tagAddr + 16u; tagAddr = dataAddr + tagQwc * 16u; break;
                        case 2: dataAddr = tagAddr + 16u; tagAddr = addr; break;
                        case 3:
                        case 4: dataAddr = addr;          tagAddr += 16u; break;
                        case 5:
                            dataAddr = tagAddr + 16u;
                            {
                                const uint32_t retAddr = dataAddr + tagQwc * 16u;
                                if (asp == 0u)      { asr0 = retAddr; asp = 1u; }
                                else if (asp == 1u) { asr1 = retAddr; asp = 2u; }
                            }
                            tagAddr = addr;
                            break;
                        case 6:
                            dataAddr = tagAddr + 16u;
                            if (asp == 2u)      { tagAddr = asr1; asp = 1u; }
                            else if (asp == 1u) { tagAddr = asr0; asp = 0u; }
                            else                { endChain = true; }
                            break;
                        default: dataAddr = tagAddr + 16u; endChain = true; break;
                        }
                        feedBlock(dataAddr, tagQwc);
                        // 12.1862: an IRQ tag with CHCR.TIE (bit 7) interrupts the EE. The existing
                        // walker extracts this bit; my first version dropped it. The game's film tags
                        // do not ask for it (MovieStream_Send, 1b14a0); it is here to be complete.
                        if (tagIrq && ((value >> 7) & 1u) != 0u)
                            irqPending = true;
                        endTagAddr = tagAddr;
                        if (endChain)
                            break;
                    }
                }

                // 12.1862: hardware ADVANCES TADR and MADR as it walks a source chain. The first
                // version read TADR at entry and wrote neither back, so both stayed frozen at their
                // initial values. The game goes on from TADR and looks at MADR (MovieStream_Send, 1b14a0) to see how far
                // the transfer got, and so read stale state after the very first transfer -- and the
                // observed shape is exactly "works twice, then never again".
                if (mode == 1u && endTagAddr != 0u)
                    m_ioRegisters[channelBase + 0x30u] = endTagAddr;
                m_ioRegisters[channelBase + 0x10u] = lastData;
                m_ioRegisters[channelBase + 0x20u] = 0u;                 // QWC drained
                m_ioRegisters[channelBase] = value & ~0x100u;            // clear STR

                // 12.1859: raise the channel-4 completion bit. Same CIS/mask/bit-31 semantics as
                // the fromSPR path and raiseDStatChannel(): low 10 bits per-channel status,
                // [16..25] the masks, bit 31 the aggregate. (Measured: necessary for fidelity but
                // NOT sufficient -- raising it alone did not increase the feed count.)
                {
                    uint32_t dstat = m_ioRegisters.count(0x1000E010u) ? m_ioRegisters[0x1000E010u] : 0u;
                    dstat |= (1u << 4);                       // channel 4 = toIPU
                    const uint32_t status = dstat & 0x3FFu;
                    const uint32_t maskBits = (dstat >> 16) & 0x3FFu;
                    if ((status & maskBits) != 0u)
                        dstat |= (1u << 31);
                    else
                        dstat &= ~(1u << 31);
                    m_ioRegisters[0x1000E010u] = dstat;
                }

                // 12.1860: this handler consumes the whole elementary stream synchronously, so the
                // IPU input FIFO is genuinely empty the instant it returns, while IPU_CTRL would
                // otherwise read back whatever was last written. Clearing IFC/BUSY is correct on
                // those grounds. (Measured: also NOT the blocker -- the feed count stayed at 2.)
                {
                    uint32_t ipuCtrl = m_ioRegisters.count(0x10002010u) ? m_ioRegisters[0x10002010u] : 0u;
                    ipuCtrl &= ~0xFu;                 // IFC = 0: input FIFO empty
                    ipuCtrl &= ~(1u << 31);           // BUSY = 0: command complete
                    m_ioRegisters[0x10002010u] = ipuCtrl;
                }

                {
                    static std::atomic<uint32_t> s_ipuN{0u};
                    const uint32_t in = s_ipuN.fetch_add(1u, std::memory_order_relaxed) + 1u;
                    if (in <= 12u || (in % 200u) == 0u)
                        std::fprintf(stderr,
                                     "%c[ipufeed] #%u mode=%u chcr=0x%08X madr=0x%08X qwc=%u "
                                     "-> blocks=%u bytes=%llu tadr=0x%08X irq=%u", 10,
                                     in, mode, value, madr, qwc, blocks,
                                     (unsigned long long)fedBytesNow, endTagAddr,
                                     irqPending ? 1u : 0u);
                }
            }
            if ((channelBase == 0x1000A000u || channelBase == 0x10009000u || channelBase == 0x10008000u) &&
                (m_gsVRAM || channelBase == 0x10008000u))
            {
                auto enqueueTransfer = [&](uint32_t srcAddr, uint32_t qwCount)
                {
                    if (qwCount == 0)
                        return;
                    const bool scratch = isScratchpad(srcAddr);
                    PendingTransfer pt;
                    pt.fromScratchpad = scratch;
                    pt.srcAddr = srcAddr;
                    pt.qwc = qwCount;
                    if (channelBase == 0x1000A000u)
                        m_pendingGifTransfers.push_back(pt);
                    else if (channelBase == 0x10009000u)
                        m_pendingVif1Transfers.push_back(pt);
                    else if (channelBase == 0x10008000u)
                        m_pendingVif0Transfers.push_back(pt);
                };

                uint32_t chcr = value;
                uint32_t mode = (chcr >> 2) & 0x3;

                if (channelBase == 0x10009000u)
                    if (std::FILE *s_out = dmaTraceFile()) { std::fprintf(s_out, "start mode %u madr %08x qwc %x tadr %08x chcr %08x\n", mode, madr, qwc, m_ioRegisters[channelBase + 0x30], chcr); std::fflush(s_out); }
                if (channelBase == 0x10009000u && (chcr & 1u) == 0u)      // to memory: what the GS sends back (16 x 16 depths: is the sun covered; 8 x 8: what the camera focuses on; columns of the old picture for a fade)
                {
                    const bool scratch = isScratchpad(madr) || (madr >> 31) != 0u; const uint32_t size = scratch ? PS2_SCRATCHPAD_SIZE : PS2_RAM_SIZE, bytes = qwc * 16u;
                    std::vector<uint8_t> got(bytes); const uint32_t n = readFromGs(got.data(), bytes);
                    for (uint32_t i = 0u; i < n; ++i) (scratch ? m_scratchpad : m_rdram)[(madr + i) & (size - 1u)] = got[i];
                    static std::atomic<uint32_t> s_reads{0u}, s_short{0u}; const uint32_t k = s_reads.fetch_add(1u) + 1u;
                    if (n < bytes) s_short.fetch_add(1u);
                    if (k <= 4u || k % 1000u == 0u) std::fprintf(stderr, "[gsread] %u transfers from the GS, %u too short; last %u of %u bytes to %08x\n", k, s_short.load(), n, bytes, madr);
                    m_ioRegisters[channelBase + 0x10] = madr + bytes; m_vif1Stored = true;
                }
                else if (mode == 0 && qwc > 0)
                {
                    enqueueTransfer(madr, qwc);
                }
                else if (mode == 1)
                {
                    uint32_t tagAddr = m_ioRegisters[channelBase + 0x30];
                    uint32_t asr0 = m_ioRegisters[channelBase + 0x40];
                    uint32_t asr1 = m_ioRegisters[channelBase + 0x50];
                    uint32_t asp = (chcr >> 4) & 0x3u;
                    const bool tieEnabled = (chcr & (1u << 7)) != 0u;
                    const int kMaxChainTags = 4096;
                    const auto _cw0 = std::chrono::steady_clock::now();   // 12.2684
                    std::vector<uint8_t> chainBuf = takeChainBuffer();
                    if (g_chainReserve && g_chainHighWater)
                        chainBuf.reserve((size_t)g_chainHighWater);

                    auto appendData = [&](uint32_t srcAddr, uint32_t qwCount)
                    {
                        // ===== PLAN 12.1855: THE ONLY SITE THAT HAS A REAL GUEST ADDRESS. =====
                        // 12.1853/12.1854 were built on `g_vif1SrcPhys + pos`, which for these
                        // packets is a stale base plus an offset into a HOST vector: the magenta
                        // arrives via processVIF1Data(p.chainData.data(), ...), the pointer
                        // overload, which never assigns g_vif1SrcPhys. An offset into a flattened
                        // chain buffer advances BY CONSTRUCTION and can carry identical guest bytes
                        // any number of times -- so it cannot distinguish streaming from duplication.
                        // appendData is the one place that still holds the guest address.
                        if (channelBase == 0x10009000u)
                        {
                            static std::atomic<uint32_t> s_csN{0u};
                            static uint32_t s_csPrev = 0xFFFFFFFFu;
                            static uint32_t s_csRepeat = 0u;
                            const uint32_t cn = s_csN.fetch_add(1u, std::memory_order_relaxed) + 1u;
                            if (srcAddr == s_csPrev)
                                ++s_csRepeat;
                            s_csPrev = srcAddr;
                            // print early tags AND a periodic sample the run can actually reach --
                            // 12.1854's [vifsize] claimed a periodic guarantee with a period of
                            // 200000 on a run that reached 37817, so it never fired at all.
                            if (cn <= 48u || (cn % 2000u) == 0u)
                                std::fprintf(stderr,
                                             "%c[chainsrc] #%u srcAddr=0x%08X qwc=%u bufOff=%zu "
                                             "repeatsSoFar=%u", 10,
                                             cn, srcAddr, qwCount, chainBuf.size(), s_csRepeat);

                            // ===== PLAN 12.1857: CLOSE THE CHAIN OF CUSTODY. =====
                            // qwc=1792 is the FMV image REF tag (1792 qw = 0x7000 = one 16x448
                            // macroblock column). 12.1856 established that the only writer of that
                            // buffer is the port's own MPEG.cpp:writeDecodedFrameToGuest, which
                            // copies FFmpeg RGBA and hardcodes alpha 0x80. Reading GUEST RAM here,
                            // at the TRUE source address, decides where the magenta enters:
                            //   magenta in guest RAM => the decode produced it, upstream of DMA,
                            //                           VIF1 and the GS entirely
                            //   not magenta         => the port corrupts it in transit
                            if (qwCount == 1792u)
                            {
                                static std::atomic<uint32_t> s_fmvN{0u};
                                const uint32_t fn = s_fmvN.fetch_add(1u, std::memory_order_relaxed) + 1u;
                                if (fn <= 12u || (fn % 500u) == 0u)
                                {
                                    const uint32_t gp = srcAddr & 0x01FFFFFFu;
                                    uint32_t w[4] = {0u, 0u, 0u, 0u};
                                    uint32_t mag = 0u, nz = 0u;
                                    if (static_cast<uint64_t>(gp) + 0x7000u <= PS2_RAM_SIZE)
                                    {
                                        std::memcpy(w, m_rdram + gp, sizeof(w));
                                        for (uint32_t q = 0; q < 0x7000u; q += 4u)
                                        {
                                            uint32_t v = 0u;
                                            std::memcpy(&v, m_rdram + gp + q, 4u);
                                            if (v != 0u) ++nz;
                                            if ((v & 0x000000FFu) == 0xFFu &&
                                                ((v >> 8) & 0xFFu) == 0u &&
                                                ((v >> 16) & 0xFFu) == 0xFFu)
                                                ++mag;
                                        }
                                    }
                                    std::fprintf(stderr,
                                                 "%c[fmvsrc] #%u guest=0x%08X w0=0x%08X w1=0x%08X "
                                                 "w2=0x%08X w3=0x%08X magenta=%u/7168 nonZero=%u", 10,
                                                 fn, gp, w[0], w[1], w[2], w[3], mag, nz);
                                    std::fflush(stderr);
                                }
                            }
                        }
                        const uint64_t bytes64 = static_cast<uint64_t>(qwCount) * 16ull;
                        uint32_t bytes = (bytes64 > 0xFFFFFFFFull) ? 0xFFFFFFFFu : static_cast<uint32_t>(bytes64);
                        const bool scratch = isScratchpad(srcAddr);
                        uint32_t src = 0;
                        src = translateAddress(srcAddr);
                        const uint8_t *base2;
                        uint32_t maxSz2;
                        if (scratch)
                        {
                            base2 = m_scratchpad;
                            maxSz2 = PS2_SCRATCHPAD_SIZE;
                        }
                        else
                        {
                            base2 = m_rdram;
                            maxSz2 = PS2_RAM_SIZE;
                        }

                        while (bytes > 0)
                        {
                            if (src >= maxSz2)
                                src = 0;
                            uint32_t chunk = bytes;
                            if (src + chunk > maxSz2)
                                chunk = maxSz2 - src;
                            if (chunk == 0)
                                break;
                            ++g_chainSegs;   // 12.2662: one data segment gathered into the flat buffer
                            chainBuf.insert(chainBuf.end(), base2 + src, base2 + src + chunk);
                            bytes -= chunk;
                            src += chunk;
                        }
                    };

                    auto appendCompactVif1TagData = [&](uint32_t localTagAddr, uint32_t qwCount)
                    {
                        uint32_t tagPhys = 0u;
                        const bool tagScratch = isScratchpad(localTagAddr);
                        tagPhys = translateAddress(localTagAddr);

                        const uint8_t *localBase = tagScratch ? m_scratchpad : m_rdram;
                        const uint32_t localMax = tagScratch ? PS2_SCRATCHPAD_SIZE : PS2_RAM_SIZE;
                        if (tagPhys + 16u > localMax)
                            return;

                        // §12.1337: the DMAC transfers a DMAtag's UPPER quadword to the peripheral
                        // ONLY when CHCR.TTE (bit 6) is set. This insert has always been
                        // unconditional, so with TTE clear it prepends 8 bytes of ordinary tag
                        // storage to the VIF stream -- which is exactly the 8-byte non-VIFcode
                        // prefix measured in §12.1336. LOG FIRST, gate second: the prediction is
                        // that every prefixed packet has TTE=0. If a prefixed packet shows TTE=1
                        // the diagnosis is wrong and the gate must NOT be applied.
                        {
                            const bool tte = ((chcr >> 6) & 1u) != 0u;
                            static const bool s_tt = [] {
                                const char *e = std::getenv("PS2X_TTEWATCH");
                                return e != nullptr && e[0] != '0';
                            }();
                            static uint32_t s_n = 0u, s_tte0 = 0u, s_tte1 = 0u;
                            if (tte) ++s_tte1; else ++s_tte0;
                            if (s_tt && (++s_n <= 12u || (s_n % 500u) == 0u))
                            {
                                uint32_t w0 = 0u, w1 = 0u;
                                std::memcpy(&w0, localBase + tagPhys + 8u, 4u);
                                std::memcpy(&w1, localBase + tagPhys + 12u, 4u);
                                std::fprintf(stderr,
                                             "\n[tte] n=%u TTE=%u chcr=0x%08X tagAddr=0x%08X qwc=%u"
                                             " upper=[0x%08X 0x%08X] (tte0=%u tte1=%u)",
                                             s_n, tte ? 1u : 0u, chcr, localTagAddr, qwCount,
                                             w0, w1, s_tte0, s_tte1);
                            }
                        }
                        // §12.1338 THE FIX. VIF packet helpers embed 8 bytes of VIF stream in the
                        // DMAtag's upper half -- but ONLY when CHCR.TTE (bit 6) is set. This insert
                        // was unconditional, so with TTE clear it prepended 8 bytes of ordinary tag
                        // storage to the VIF stream. CONFIRMED by direct correlation (§12.1337):
                        // every sampled tag had TTE=0 (tte0=8, tte1=0) and its `upper` words are
                        // byte-for-byte the illegal opcodes the VIF parser reported at pos=0 and
                        // pos=4 -- 0x42000037/0x1D3800DC, 0x4DEB258C/0x36118310, 0xBFF87888/...
                        if (((chcr >> 6) & 1u) != 0u)
                            chainBuf.insert(chainBuf.end(), localBase + tagPhys + 8u, localBase + tagPhys + 16u);
                        appendData(localTagAddr + 16u, qwCount);
                    };

                    int tagsProcessed = 0;
                    uint32_t lastTagUpper = (chcr >> 16) & 0xFFFFu;

                    while (tagsProcessed < kMaxChainTags)
                    {
                        const uint32_t currentTagAddr = tagAddr;
                        const bool tagInSPR = isScratchpad(tagAddr);
                        uint32_t physTag = 0;
                        try
                        {
                            physTag = translateAddress(tagAddr);
                        }
                        catch (...)
                        {
                            break;
                        }
                        const uint8_t *tagBase;
                        uint32_t tagMax;
                        if (tagInSPR)
                        {
                            tagBase = m_scratchpad;
                            tagMax = PS2_SCRATCHPAD_SIZE;
                        }
                        else
                        {
                            tagBase = m_rdram;
                            tagMax = PS2_RAM_SIZE;
                        }
                        if (physTag + 16 > tagMax)
                            break;

                        const uint8_t *tp = tagBase + physTag;
                        uint64_t tag = loadScalar<uint64_t>(tp, 0, 16, "dma chain tag", tagAddr);
                        uint16_t tagQwc = static_cast<uint16_t>(tag & 0xFFFF);
                        uint32_t id = static_cast<uint32_t>((tag >> 28) & 0x7);
                        const bool irq = ((tag >> 31) & 0x1ull) != 0ull;
                        uint32_t addr = static_cast<uint32_t>((tag >> 32) & 0x7FFFFFFF);
                        lastTagUpper = static_cast<uint32_t>((tag >> 16) & 0xFFFFu);
                        ++tagsProcessed;

                        uint32_t dataAddr = 0;
                        bool hasPayload = (tagQwc > 0);
                        bool endChain = false;

                        switch (id)
                        {
                        case 0:
                            dataAddr = addr;
                            tagAddr = tagAddr + 16;
                            endChain = true;
                            break;
                        case 1:
                            dataAddr = tagAddr + 16;
                            tagAddr = dataAddr + static_cast<uint32_t>(tagQwc) * 16u;
                            break;
                        case 2:
                            dataAddr = tagAddr + 16;
                            tagAddr = addr;
                            break;
                        case 3:
                        case 4:
                            dataAddr = addr;
                            tagAddr = tagAddr + 16;
                            break;
                        case 5:
                            dataAddr = tagAddr + 16;
                            {
                                const uint32_t retAddr = dataAddr + static_cast<uint32_t>(tagQwc) * 16u;
                                if (asp == 0u)
                                {
                                    asr0 = retAddr;
                                    asp = 1u;
                                }
                                else if (asp == 1u)
                                {
                                    asr1 = retAddr;
                                    asp = 2u;
                                }
                            }
                            tagAddr = addr;
                            break;
                        case 6:
                            dataAddr = tagAddr + 16;
                            if (asp == 2u)
                            {
                                tagAddr = asr1;
                                asp = 1u;
                            }
                            else if (asp == 1u)
                            {
                                tagAddr = asr0;
                                asp = 0u;
                            }
                            else
                            {
                                endChain = true;
                            }
                            break;
                        case 7:
                            dataAddr = tagAddr + 16;
                            endChain = true;
                            break;
                        default:
                            hasPayload = false;
                            endChain = true;
                            break;
                        }

                        if (std::FILE *s_out = channelBase == 0x10009000u ? dmaTraceFile() : nullptr)
                        {
                            uint32_t up[2]; std::memcpy(up, tp + 8, 8);
                            std::fprintf(s_out, "%d at %08x id %u qwc %04x addr %08x up %08x %08x asp %u buf %zx\n", tagsProcessed, currentTagAddr, id, tagQwc, addr, up[0], up[1], asp, chainBuf.size());
                            std::fflush(s_out);
                        }
                        const bool compactVifLocalTag =
                            (channelBase == 0x10009000u || channelBase == 0x10008000u) &&
                            (id == 1u || id == 2u || id == 5u || id == 6u || id == 7u);
                        if (compactVifLocalTag)
                            appendCompactVif1TagData(currentTagAddr, 0u);

                        uint32_t modelSkip = 0;
                        if (hasPayload)
                        {
                            if (compactVifLocalTag)
                                appendData(currentTagAddr + 16u, tagQwc);
                            else if (!(id == 3u && channelBase == 0x10009000u && !isScratchpad(dataAddr) && !tagInSPR && (dataAddr & 0x1FFFFFFu) + tagQwc * 16u <= PS2_RAM_SIZE &&
                                       playerModel(m_rdram, PS2_RAM_SIZE, m_rdram + (dataAddr & 0x1FFFFFFu), tagQwc, tp + 16, tagMax - physTag - 16u, chainBuf, &modelSkip)))      // a changed model from a mod
                                appendData(dataAddr, tagQwc);
                        }
                        if (modelSkip) { tagAddr += modelSkip == 2u ? 48u : 32u; }      // what followed is sent already: [15 rows by address], one row with the start command
                        if (irq && tieEnabled)
                            endChain = true;
                        if (endChain)
                            break;
                    }

                    m_ioRegisters[channelBase + 0x30] = tagAddr;
                    m_ioRegisters[channelBase + 0x40] = asr0;
                    m_ioRegisters[channelBase + 0x50] = asr1;
                    chcr = (chcr & ~(0x3u << 4)) | ((asp & 0x3u) << 4);
                    chcr = (chcr & 0x0000FFFFu) | (lastTagUpper << 16);
                    m_ioRegisters[channelBase + 0x00] = chcr;

                    if (!chainBuf.empty())
                    {
                        ++g_chainKicks; g_chainBytes += (unsigned long long)chainBuf.size();
                        { static unsigned long long lastSegs = 0ull;
                          if (g_chainSegs - lastSegs == 1ull) ++g_chainSeg1;
                          lastSegs = g_chainSegs; }
                        if (chainBuf.size() > g_chainHighWater) g_chainHighWater = chainBuf.size();
                        PendingTransfer pt;
                        pt.fromScratchpad = false;
                        pt.srcAddr = 0;
                        pt.qwc = 0;
                        pt.chainData = std::move(chainBuf);
                        g_chainWalkNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now()-_cw0).count();   // 12.2684
                        if (channelBase == 0x1000A000)
                        {
                            m_pendingGifTransfers.push_back(std::move(pt));
                        }
                        else if (channelBase == 0x10009000u)
                        {
                            m_pendingVif1Transfers.push_back(std::move(pt));
                        }
                        else if (channelBase == 0x10008000u)
                        {
                            m_pendingVif0Transfers.push_back(std::move(pt));
                        }
                    }
                    // else if (channelBase == 0x10009000u)
                    // {

                    // }
                }
                else if (qwc > 0)
                {
                    enqueueTransfer(madr, qwc);
                }

                const bool autoProcessTransfers =
                    (channelBase == 0x1000A000u) ? (m_gifPacketCallback || m_gifArbiter != nullptr) : true;
                if (autoProcessTransfers)
                {
                    processPendingTransfers();
                }
            }
        }
        return true;
    }

    if (address >= 0x10000000 && address < 0x10010000)
    {
        if (address >= 0x10000200 && address < 0x10000300)
        {
            return true;
        }
        if (address >= 0x10000000 && address < 0x10000100)
        {
            return true;
        }
    }

    return false;
}

uint32_t PS2Memory::readFromGs(uint8_t *dst, uint32_t bytes)
{
    const uint32_t kept = std::min<uint32_t>(bytes, static_cast<uint32_t>(m_vif1FromGs.size()));
    if (kept != 0u) { std::memcpy(dst, m_vif1FromGs.data(), kept); m_vif1FromGs.erase(m_vif1FromGs.begin(), m_vif1FromGs.begin() + kept); }
    return kept + (kept < bytes && m_gsReadCallback ? m_gsReadCallback(dst + kept, bytes - kept) : 0u);
}

// Hands the waiting path 3 and VIF1 transfers to the graphics thread, in the order the loops below would take them.
void PS2Memory::postGraphicsTransfers()
{
    struct Batch { std::vector<PendingTransfer> gif, vif1; };
    auto b = std::make_shared<Batch>(); b->gif.swap(m_pendingGifTransfers); b->vif1.swap(m_pendingVif1Transfers);
    for (auto *list : {&b->gif, &b->vif1})
        for (auto &p : *list)
        {
            if (!p.chainData.empty() || p.qwc == 0u) continue;       // a chain is a copy already; this one still lies in the game's memory
            uint32_t at = 0u; try { at = translateAddress(p.srcAddr); } catch (const std::exception &) { continue; }
            const uint8_t *from = p.fromScratchpad ? m_scratchpad : m_rdram; const uint32_t size = p.fromScratchpad ? PS2_SCRATCHPAD_SIZE : PS2_RAM_SIZE;
            p.chainData = takeChainBuffer();
            for (size_t left = (size_t)p.qwc * 16u; left > 0u;)
            {
                if (at >= size) at = 0u;
                const size_t n = std::min<size_t>(left, size - at); p.chainData.insert(p.chainData.end(), from + at, from + at + n); at += (uint32_t)n; left -= n;
            }
        }
    ps2x::gfxPost([this, b]
    {
        for (auto &p : b->gif)
            if (!p.chainData.empty())
            {
                m_seenGifCopy = true; m_gifCopyCount.fetch_add(1, std::memory_order_relaxed); g_ps2PktSrc = "chaindata-host";
                submitGifPacket(GifPathId::Path3, p.chainData.data(), static_cast<uint32_t>(p.chainData.size()), false);
            }
        for (auto &p : b->vif1) if (!p.chainData.empty()) processVIF1Data(p.chainData.data(), static_cast<uint32_t>(p.chainData.size()));
        if (m_gifArbiter) m_gifArbiter->drain();
        for (auto &p : b->gif) returnChainBuffer(p.chainData);
        for (auto &p : b->vif1) returnChainBuffer(p.chainData);
    });
}

void PS2Memory::processPendingTransfers()
{
    const bool stored = m_vif1Stored; m_vif1Stored = false;             // VIF1 to memory: done already, only its end is still to be told
    const bool hadGif = !m_pendingGifTransfers.empty(), hadVif1 = !m_pendingVif1Transfers.empty() || stored;
    const bool threaded = ps2x::gfxThreadOn() && !ps2x::gfxOnThread();
    if (threaded && (hadGif || !m_pendingVif1Transfers.empty())) postGraphicsTransfers();     // leaves both lists empty
    for (size_t idx = 0; idx < m_pendingGifTransfers.size(); ++idx)
    {
        auto &p = m_pendingGifTransfers[idx];
        if (!p.chainData.empty())
        {
            m_seenGifCopy = true;
            m_gifCopyCount.fetch_add(1, std::memory_order_relaxed);
            g_ps2PktSrc = "chaindata-host";
            { const auto _t0 = std::chrono::steady_clock::now();
            submitGifPacket(GifPathId::Path3, p.chainData.data(), static_cast<uint32_t>(p.chainData.size()), false);
              g_phGifNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now()-_t0).count(); ++g_phGifCalls; }
        }
        else if (p.qwc > 0)
        {
            const uint64_t bytes64 = static_cast<uint64_t>(p.qwc) * 16ull;
            uint32_t sizeBytes = (bytes64 > 0xFFFFFFFFull) ? 0xFFFFFFFFu : static_cast<uint32_t>(bytes64);
            uint32_t srcPhys = 0;
            try
            {
                srcPhys = translateAddress(p.srcAddr);
            }
            catch (const std::exception &)
            {
                continue;
            }
            if (p.fromScratchpad)
            {
                uint32_t bytesLeft = sizeBytes;
                while (bytesLeft >= 16)
                {
                    if (srcPhys >= PS2_SCRATCHPAD_SIZE)
                        srcPhys = 0;
                    uint32_t chunk = bytesLeft;
                    if (srcPhys + chunk > PS2_SCRATCHPAD_SIZE)
                        chunk = PS2_SCRATCHPAD_SIZE - srcPhys;
                    if (chunk == 0)
                        break;
                    m_seenGifCopy = true;
                    m_gifCopyCount.fetch_add(1, std::memory_order_relaxed);
                    g_ps2PktSrc = "scratchpad";
                    submitGifPacket(GifPathId::Path3, m_scratchpad + srcPhys, chunk, false);
                    bytesLeft -= chunk;
                    srcPhys += chunk;
                }
            }
            else
            {
                uint32_t bytesLeft = sizeBytes;
                while (bytesLeft >= 16)
                {
                    if (srcPhys >= PS2_RAM_SIZE)
                        srcPhys = 0;
                    uint32_t chunk = bytesLeft;
                    if (srcPhys + chunk > PS2_RAM_SIZE)
                        chunk = PS2_RAM_SIZE - srcPhys;
                    if (chunk == 0)
                        break;
                    m_seenGifCopy = true;
                    m_gifCopyCount.fetch_add(1, std::memory_order_relaxed);
                    g_ps2PktSrc = "rdram";
                    // ===== PLAN 12.1841: PRINT THE GUEST ADDRESS OF A MAGENTA PACKET. =====
                    // 12.1840: packets from THIS site (pkt=rdram) are 43.5% magenta, while my own [destchain]
                    // walker (chaindata-host) is 0.0% -- exonerated. But that collides with 12.1834, which
                    // scanned all 32 MB of guest RAM and found FF00FF80 ZERO times.
                    // The scan fired at the 1st and 6th post-field decode, so the likeliest resolution is TIMING:
                    // it looked before the magenta was written. Rather than re-time a scan, take the address
                    // directly -- this site has srcPhys in hand, so a magenta packet can name its own location.
                    if (m_rdram != nullptr && chunk >= 32u)
                    {
                        static const bool s_ms = [] {
                            const char *e = std::getenv("PS2X_MAGADDR");
                            return e != nullptr && e[0] != 0x30;
                        }();
                        if (s_ms)
                        {
                            const uint8_t *q = m_rdram + srcPhys;
                            uint32_t mag = 0u, n = chunk / 4u;
                            for (uint32_t z = 0; z < n; ++z)
                                if (q[z * 4u] == 0xFFu && q[z * 4u + 1u] == 0x00u &&
                                    q[z * 4u + 2u] == 0xFFu && q[z * 4u + 3u] == 0x80u)
                                    ++mag;
                            static uint64_t s_seen = 0ull, s_hit = 0ull;
                            ++s_seen;
                            if (mag * 4u > n)   // at least a quarter of the packet is the exact pattern
                            {
                                if (s_hit < 10ull)
                                    std::fprintf(stderr,
                                                 "\n[magaddr] srcPhys=0x%08X chunk=%u exactFF00FF80=%u/%u",
                                                 srcPhys, chunk, mag, n);
                                ++s_hit;
                            }
                            if ((s_seen % 4000ull) == 0ull)
                            {
                                std::fprintf(stderr, "\n[magaddr] packets %llu, magenta-heavy %llu",
                                             (unsigned long long)s_seen, (unsigned long long)s_hit);
                                std::fflush(stderr);
                            }
                        }
                    }
                    submitGifPacket(GifPathId::Path3, m_rdram + srcPhys, chunk, false);
                    bytesLeft -= chunk;
                    srcPhys += chunk;
                }
            }
        }
    }
    for (auto &p : m_pendingGifTransfers) returnChainBuffer(p.chainData);
    m_pendingGifTransfers.clear();

    const bool hadVif0 = !m_pendingVif0Transfers.empty();
    for (auto &p : m_pendingVif0Transfers)
    {
        if (!p.chainData.empty())
        {
            processVIF0Data(p.chainData.data(), static_cast<uint32_t>(p.chainData.size()));
        }
        else if (p.qwc > 0)
        {
            uint32_t srcPhys = 0;
            const uint64_t bytes64 = static_cast<uint64_t>(p.qwc) * 16ull;
            uint32_t sizeBytes = (bytes64 > 0xFFFFFFFFull) ? 0xFFFFFFFFu : static_cast<uint32_t>(bytes64);
            try
            {
                srcPhys = translateAddress(p.srcAddr);
            }
            catch (const std::exception &)
            {
                continue;
            }
            if (p.fromScratchpad)
            {
                uint32_t bytesLeft = sizeBytes;
                while (bytesLeft > 0)
                {
                    if (srcPhys >= PS2_SCRATCHPAD_SIZE)
                        srcPhys = 0;
                    uint32_t chunk = bytesLeft;
                    if (srcPhys + chunk > PS2_SCRATCHPAD_SIZE)
                        chunk = PS2_SCRATCHPAD_SIZE - srcPhys;
                    if (chunk == 0)
                        break;
                    processVIF0Data(m_scratchpad + srcPhys, chunk);
                    bytesLeft -= chunk;
                    srcPhys += chunk;
                }
            }
            else
            {
                uint32_t bytesLeft = sizeBytes;
                while (bytesLeft > 0)
                {
                    if (srcPhys >= PS2_RAM_SIZE)
                        srcPhys = 0;
                    uint32_t chunk = bytesLeft;
                    if (srcPhys + chunk > PS2_RAM_SIZE)
                        chunk = PS2_RAM_SIZE - srcPhys;
                    if (chunk == 0)
                        break;
                    processVIF0Data(srcPhys, chunk);
                    bytesLeft -= chunk;
                    srcPhys += chunk;
                }
            }
        }
    }
    for (auto &p : m_pendingVif0Transfers) returnChainBuffer(p.chainData);
    m_pendingVif0Transfers.clear();

    for (auto &p : m_pendingVif1Transfers)
    {
        if (!p.chainData.empty())
        {
            { const auto _t0 = std::chrono::steady_clock::now();
              extern thread_local unsigned long long g_rasterNsTL;   // 12.3077
              extern unsigned long long g_phMscalNs;
              const unsigned long long _r0 = g_rasterNsTL, _m0 = g_phMscalNs;
            processVIF1Data(p.chainData.data(), static_cast<uint32_t>(p.chainData.size()));
              const unsigned long long _d = (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now()-_t0).count();
              // 12.3078: subtract MSCAL ONLY. mscal already contains XGKICK, which contains
              // the rasteriser, so subtracting the raster delta as well removes it TWICE --
              // that read vifNET=0.47 ms, i.e. (raster + mscal) almost exactly equal to vif.
              // Raster outside mscal but inside this interval is ~0: XGKICK is the only path
              // into the rasteriser from here.
              (void)_r0;
              const unsigned long long _sub = (g_phMscalNs - _m0);
              g_phVif1Ns += _d; g_phVif1NetNs += (_d > _sub) ? (_d - _sub) : 0ull;
              g_selfVif += (_d > _sub) ? (_d - _sub) : 0ull;   // 12.3121
              ++g_phVif1Calls; }
        }
        else if (p.qwc > 0)
        {
            uint32_t srcPhys = 0;
            const uint64_t bytes64 = static_cast<uint64_t>(p.qwc) * 16ull;
            uint32_t sizeBytes = (bytes64 > 0xFFFFFFFFull) ? 0xFFFFFFFFu : static_cast<uint32_t>(bytes64);
            try
            {
                srcPhys = translateAddress(p.srcAddr);
            }
            catch (const std::exception &)
            {
                continue;
            }
            if (p.fromScratchpad)
            {
                uint32_t bytesLeft = sizeBytes;
                while (bytesLeft > 0)
                {
                    if (srcPhys >= PS2_SCRATCHPAD_SIZE)
                        srcPhys = 0;
                    uint32_t chunk = bytesLeft;
                    if (srcPhys + chunk > PS2_SCRATCHPAD_SIZE)
                        chunk = PS2_SCRATCHPAD_SIZE - srcPhys;
                    if (chunk == 0)
                        break;
                    { const auto _t0 = std::chrono::steady_clock::now();
                    processVIF1Data(m_scratchpad + srcPhys, chunk);
                      g_phVif1Ns += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now()-_t0).count(); ++g_phVif1Calls; }
                    bytesLeft -= chunk;
                    srcPhys += chunk;
                }
            }
            else
            {
                uint32_t bytesLeft = sizeBytes;
                while (bytesLeft > 0)
                {
                    if (srcPhys >= PS2_RAM_SIZE)
                        srcPhys = 0;
                    uint32_t chunk = bytesLeft;
                    if (srcPhys + chunk > PS2_RAM_SIZE)
                        chunk = PS2_RAM_SIZE - srcPhys;
                    if (chunk == 0)
                        break;
                    processVIF1Data(srcPhys, chunk);
                    bytesLeft -= chunk;
                    srcPhys += chunk;
                }
            }
        }
    }
    for (auto &p : m_pendingVif1Transfers) returnChainBuffer(p.chainData);
    m_pendingVif1Transfers.clear();

    if (m_gifArbiter && !threaded)
        m_gifArbiter->drain();

    static constexpr uint32_t GIF_CHANNEL = 0x1000A000;
    static constexpr uint32_t VIF0_CHANNEL = 0x10008000;
    static constexpr uint32_t VIF1_CHANNEL = 0x10009000;
    static constexpr uint32_t D_STAT = 0x1000E010u;

    auto raiseDStatChannel = [&](uint32_t channelBit)
    {
        uint32_t dstat = m_ioRegisters.count(D_STAT) ? m_ioRegisters[D_STAT] : 0u;
        dstat |= (1u << channelBit);

        const uint32_t status = dstat & 0x3FFu;
        const uint32_t mask = (dstat >> 16) & 0x3FFu;
        if ((status & mask) != 0u)
            dstat |= (1u << 31);
        else
            dstat &= ~(1u << 31);

        m_ioRegisters[D_STAT] = dstat;
    };

    if (hadGif)
    {
        raiseDStatChannel(2u); // GIF channel
        queueCompletedDmacCause(2u);
        m_ioRegisters[GIF_CHANNEL + 0x00] &= ~0x100u;
        m_ioRegisters[GIF_CHANNEL + 0x20] = 0;
    }
    if (hadVif0)
    {
        raiseDStatChannel(0u); // VIF0 channel
        queueCompletedDmacCause(0u);
        m_ioRegisters[VIF0_CHANNEL + 0x00] &= ~0x100u;
        m_ioRegisters[VIF0_CHANNEL + 0x20] = 0;
    }
    if (hadVif1)
    {
        raiseDStatChannel(1u); // VIF1 channel
        queueCompletedDmacCause(1u);
        m_ioRegisters[VIF1_CHANNEL + 0x00] &= ~0x100u;
        m_ioRegisters[VIF1_CHANNEL + 0x20] = 0;
    }
}

void PS2Memory::queueCompletedDmacCause(uint32_t cause)
{
    std::lock_guard<std::mutex> lock(m_completedDmacMutex);
    m_completedDmacCauses.push_back(cause);
}

std::vector<uint32_t> PS2Memory::consumeCompletedDmacCauses()
{
    std::lock_guard<std::mutex> lock(m_completedDmacMutex);
    std::vector<uint32_t> causes;
    causes.swap(m_completedDmacCauses);
    return causes;
}

void PS2Memory::flushMaskedPath3Packets(bool drainImmediately)
{
    if (m_path3Masked || m_path3MaskedFifo.empty())
        return;

    auto emit = [&](const uint8_t *packetData, uint32_t packetSize)
    {
        if (m_gifArbiter)
            m_gifArbiter->submit(GifPathId::Path3, packetData, packetSize, false);
        else if (m_gifPacketCallback)
            m_gifPacketCallback(packetData, packetSize);
    };

    for (const auto &packet : m_path3MaskedFifo)
    {
        if (packet.size() >= 16u)
            emit(packet.data(), static_cast<uint32_t>(packet.size()));
    }
    m_path3MaskedFifo.clear();

    if (m_gifArbiter && drainImmediately)
        m_gifArbiter->drain();
}

void PS2Memory::submitGifPacket(GifPathId pathId, const uint8_t *data, uint32_t sizeBytes, bool drainImmediately, bool path2DirectHl, unsigned _site)
{
    // 12.2848: which of the eight call sites carries the GIF submission cost? Same technique that
    // attributed 99.6% of readbacks to one line in 12.2818. Gated on PS2X_VRAMTIME, already the
    // "I am measuring the GS path" switch.
    {
        extern bool ps2xGifSiteOn();
        if (ps2xGifSiteOn())
        {
            static unsigned s_line[16] = {};
            static unsigned long long s_n[16] = {}, s_qw[16] = {}, s_tick = 0ull;
            for (unsigned k = 0; k < 16u; ++k)
            {
                if (s_line[k] == _site || s_line[k] == 0u)
                { s_line[k] = _site; ++s_n[k]; s_qw[k] += sizeBytes / 16u; break; }
            }
            if ((++s_tick % 20000ull) == 0ull)
            {
                std::fprintf(stderr, "[gifsite]");
                for (unsigned k = 0; k < 16u && s_line[k]; ++k)
                    std::fprintf(stderr, "  L%u:n=%llu,qw=%llu", s_line[k], s_n[k], s_qw[k]);
                std::fprintf(stderr, "%c", 10);
                std::fflush(stderr);
            }
        }
    }

    if (!data || sizeBytes < 16)
        return;
    ps2x::gfxWait();

    if (pathId == GifPathId::Path3)
    {
        if (m_path3Masked)
        {
            m_path3MaskedFifo.emplace_back(data, data + sizeBytes);
            return;
        }
        flushMaskedPath3Packets(false);
    }

    if (m_gifArbiter)
        { const auto _a0 = std::chrono::steady_clock::now();
          m_gifArbiter->submit(pathId, data, sizeBytes, path2DirectHl);
          g_arbSubmitNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now()-_a0).count(); ++g_arbSubmitN; }
    else if (m_gifPacketCallback)
        m_gifPacketCallback(data, sizeBytes);

    if (m_gifArbiter && drainImmediately)
        { extern thread_local unsigned long long g_rasterNsTL;   // 12.2842
          const unsigned long long _dr0 = g_rasterNsTL;
          const auto _d0 = std::chrono::steady_clock::now();
          { ps2x::SelfScope _arbself(&g_selfArbDrain); m_gifArbiter->drain(); }   // 12.3121
          { extern unsigned long long g_arbDrainNoRasNs;
            const unsigned long long _dd = (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _d0).count();
            const unsigned long long _dx = g_rasterNsTL - _dr0;
            g_arbDrainNs += _dd;
            g_arbDrainNoRasNs += (_dd > _dx) ? (_dd - _dx) : 0ull; } }
}

void PS2Memory::processGIFPacket(uint32_t srcPhysAddr, uint32_t qwCount)
{
    if (!m_rdram || qwCount == 0)
        return;
    const uint64_t bytes64 = static_cast<uint64_t>(qwCount) * 16ull;
    uint32_t sizeBytes = (bytes64 > 0xFFFFFFFFull) ? 0xFFFFFFFFu : static_cast<uint32_t>(bytes64);
    uint32_t bytesLeft = sizeBytes;
    while (bytesLeft >= 16)
    {
        if (srcPhysAddr >= PS2_RAM_SIZE)
            srcPhysAddr = 0;
        uint32_t chunk = bytesLeft;
        if (srcPhysAddr + chunk > PS2_RAM_SIZE)
            chunk = PS2_RAM_SIZE - srcPhysAddr;
        if (chunk == 0)
            break;

        m_seenGifCopy = true;
        m_gifCopyCount.fetch_add(1, std::memory_order_relaxed);
        g_ps2PktSrc = "rdram-direct";
        submitGifPacket(GifPathId::Path3, m_rdram + srcPhysAddr, chunk);

        bytesLeft -= chunk;
        srcPhysAddr += chunk;
    }
}

void PS2Memory::processGIFPacket(const uint8_t *data, uint32_t sizeBytes)
{
    if (m_gifArbiter)
        submitGifPacket(GifPathId::Path3, data, sizeBytes);
    else if (m_gifPacketCallback && data && sizeBytes >= 16)
        m_gifPacketCallback(data, sizeBytes);
}

bool PS2Memory::tryProcessNativeGifImageUploadChain(GS &gs, uint32_t tadr, uint32_t chcr)
{
    static constexpr uint32_t GIF_CHANNEL = 0x1000A000u;
    static constexpr uint32_t D_STAT = 0x1000E010u;
    static constexpr uint32_t D_CTRL = 0x1000E000u;

    if (ps2x::gfxThreadOn()) return false;          // everything goes through the one queue
    if (!m_rdram || !m_gsVRAM || m_path3Masked)
        return false;
    if (m_gifArbiter && !m_gifArbiter->empty())
        return false;
    if ((chcr & 0x100u) == 0u || ((chcr >> 2u) & 0x3u) != 1u)
        return false;
    if ((chcr & (1u << 7u)) != 0u || ((chcr >> 4u) & 0x3u) != 0u)
        return false;

    const auto dctrlIt = m_ioRegisters.find(D_CTRL);
    if (dctrlIt != m_ioRegisters.end() && ((dctrlIt->second & 0x1u) == 0u))
        return false;

    auto resolveContiguous = [&](uint32_t guestAddr, uint32_t bytes, const uint8_t *&out) -> bool
    {
        try
        {
            const bool scratch = isScratchpad(guestAddr);
            const uint32_t phys = translateAddress(guestAddr);
            const uint8_t *base = scratch ? m_scratchpad : m_rdram;
            const uint32_t limit = scratch ? PS2_SCRATCHPAD_SIZE : PS2_RAM_SIZE;
            if (!base || phys > limit || bytes > limit - phys)
                return false;
            out = base + phys;
            return true;
        }
        catch (const std::exception &)
        {
            return false;
        }
    };

    auto loadDmaTagAt = [&](uint32_t guestAddr, DmaTagView &out) -> bool
    {
        const uint8_t *ptr = nullptr;
        if (!resolveContiguous(guestAddr, 16u, ptr))
            return false;
        out = decodeDmaTag(loadScalar<uint64_t>(ptr, 0u, 16u, "native gif dma tag", guestAddr));
        return true;
    };

    auto decodeSetupPayload = [&](const uint8_t *payload, uint64_t (&regs)[4]) -> bool
    {
        const uint64_t tagLo = loadScalar<uint64_t>(payload, 0u, 80u, "native gif setup tag", 0u);
        const uint64_t tagHi = loadScalar<uint64_t>(payload, 8u, 80u, "native gif setup regs", 0u);
        if (gifTagNloop(tagLo) != 4u ||
            gifTagFlg(tagLo) != GIF_FMT_PACKED ||
            gifTagNreg(tagLo) != 1u ||
            (tagHi & 0xFull) != 0x0Eull)
        {
            return false;
        }

        static constexpr uint8_t kExpectedRegs[4] = {
            GS_REG_BITBLTBUF,
            GS_REG_TRXPOS,
            GS_REG_TRXREG,
            GS_REG_TRXDIR,
        };

        uint32_t offset = 16u;
        for (uint32_t i = 0; i < 4u; ++i)
        {
            regs[i] = loadScalar<uint64_t>(payload, offset, 80u, "native gif setup value", 0u);
            const uint64_t reg = loadScalar<uint64_t>(payload, offset + 8u, 80u, "native gif setup register", 0u);
            if ((reg & 0xFFu) != kExpectedRegs[i])
                return false;
            offset += 16u;
        }

        const uint32_t trxdirMode = static_cast<uint32_t>(regs[3] & 0x3ull);
        const uint32_t rrw = static_cast<uint32_t>(regs[2] & 0xFFFull);
        const uint32_t rrh = static_cast<uint32_t>((regs[2] >> 32u) & 0xFFFull);
        return trxdirMode == 0u && rrw != 0u && rrh != 0u;
    };

    DmaTagView setupTag{};
    if (!loadDmaTagAt(tadr, setupTag) ||
        setupTag.id != 1u ||
        setupTag.qwc != 5u ||
        setupTag.irq)
    {
        return false;
    }

    const uint8_t *setupPayload = nullptr;
    const uint32_t setupPayloadAddr = tadr + 16u;
    if (!resolveContiguous(setupPayloadAddr, 5u * 16u, setupPayload))
        return false;

    uint64_t setupRegs[4] = {};
    if (!decodeSetupPayload(setupPayload, setupRegs))
        return false;

    uint32_t imageTagDmaAddr = setupPayloadAddr + 5u * 16u;
    DmaTagView imageTagDma{};
    if (!loadDmaTagAt(imageTagDmaAddr, imageTagDma) ||
        imageTagDma.id != 1u ||
        imageTagDma.qwc != 1u ||
        imageTagDma.irq)
    {
        return false;
    }

    const uint8_t *imageGifTag = nullptr;
    if (!resolveContiguous(imageTagDmaAddr + 16u, 16u, imageGifTag))
        return false;

    const uint64_t imageTagLo = loadScalar<uint64_t>(imageGifTag, 0u, 16u, "native gif image tag", imageTagDmaAddr + 16u);
    if (gifTagFlg(imageTagLo) != GIF_FMT_IMAGE)
        return false;

    const uint32_t imageQwc = gifTagNloop(imageTagLo);
    if (imageQwc == 0u)
        return false;

    const uint64_t imageBytes64 = static_cast<uint64_t>(imageQwc) * 16ull;
    if (imageBytes64 > 0xFFFFFFFFull)
        return false;
    const uint32_t imageBytes = static_cast<uint32_t>(imageBytes64);

    const uint32_t payloadTagAddr = imageTagDmaAddr + 32u;
    DmaTagView payloadTag{};
    if (!loadDmaTagAt(payloadTagAddr, payloadTag) ||
        payloadTag.qwc != imageQwc ||
        payloadTag.irq)
    {
        return false;
    }

    uint32_t imageDataAddr = 0u;
    uint32_t finalTadr = payloadTagAddr;
    uint32_t lastTagUpper = payloadTag.upper;
    if (payloadTag.id == 3u || payloadTag.id == 4u)
    {
        imageDataAddr = payloadTag.addr;
        const uint32_t terminalTagAddr = payloadTagAddr + 16u;
        DmaTagView terminalTag{};
        if (!loadDmaTagAt(terminalTagAddr, terminalTag) ||
            terminalTag.qwc != 0u ||
            terminalTag.irq ||
            (terminalTag.id != 0u && terminalTag.id != 7u))
        {
            return false;
        }
        finalTadr = (terminalTag.id == 0u) ? (terminalTagAddr + 16u) : terminalTagAddr;
        lastTagUpper = terminalTag.upper;
    }
    else if (payloadTag.id == 7u)
    {
        imageDataAddr = payloadTagAddr + 16u;
        finalTadr = payloadTagAddr;
    }
    else
    {
        return false;
    }

    const uint8_t *imageData = nullptr;
    if (!resolveContiguous(imageDataAddr, imageBytes, imageData))
        return false;

    m_dmaStartCount.fetch_add(1, std::memory_order_relaxed);
    m_seenGifCopy = true;
    m_gifCopyCount.fetch_add(1, std::memory_order_relaxed);
    // ===== PLAN 12.1832: WHICH GUEST ADDRESS SUPPLIES THE MAGENTA? =====
    // 12.1831 measured the upload SOURCE as FF00FF80 repeated and exonerated the entire GS
    // pipeline; no magenta fill constant exists anywhere in ps2xRuntime, so the pattern is in
    // GUEST RAM. This is the DMA site that hands it over, and it is the first place the GUEST
    // ADDRESS is known -- everything downstream sees only a host pointer.
    // Report the address of every upload whose payload is magenta, so the existing write-watch
    // machinery can then be pointed at it to ask who wrote it.
    {
        static const bool s_ma = [] {
            const char *e = std::getenv("PS2X_MAGSRC");
            return e != nullptr && e[0] != 0x30;
        }();
        if (s_ma && imageData != nullptr && imageBytes >= 16u)
        {
            const uint32_t px = imageBytes / 4u;
            uint32_t mag = 0u;
            for (uint32_t q = 0; q < px; ++q)
                if (imageData[q * 4u + 1u] == 0u && imageData[q * 4u] > 0u &&
                    imageData[q * 4u + 2u] > 0u)
                    ++mag;
            static uint64_t s_n = 0ull, s_magN = 0ull;
            ++s_n;
            if (mag * 2u > px)   // majority-magenta payload
            {
                if (s_magN < 12ull)
                    std::printf("\n[magsrc] guest 0x%08X bytes=%u magentaPx=%u/%u"
                                " first %02X%02X%02X%02X",
                                imageDataAddr, imageBytes, mag, px, imageData[0],
                                imageData[1], imageData[2], imageData[3]);
                ++s_magN;
            }
            if ((s_n % 2000ull) == 0ull)
            {
                std::printf("\n[magsrc] uploads %llu, majority-magenta %llu",
                            (unsigned long long)s_n, (unsigned long long)s_magN);
                std::fflush(stdout);
            }
        }
    }
    extern thread_local const char *g_ps2UpEntry;
    g_ps2UpEntry = "dma";   // 12.1838: re-test of 12.1832, measured on a stale binary
    gs.uploadImageNative(setupRegs[0], setupRegs[1], setupRegs[2], setupRegs[3], imageData, imageBytes);

    m_ioRegisters[GIF_CHANNEL + 0x30u] = finalTadr;
    m_ioRegisters[GIF_CHANNEL + 0x40u] = 0u;
    m_ioRegisters[GIF_CHANNEL + 0x50u] = 0u;
    m_ioRegisters[GIF_CHANNEL + 0x00u] = ((chcr & 0x0000FFFFu) | (lastTagUpper << 16u)) & ~0x100u;
    m_ioRegisters[GIF_CHANNEL + 0x20u] = 0u;

    uint32_t dstat = m_ioRegisters.count(D_STAT) ? m_ioRegisters[D_STAT] : 0u;
    dstat |= (1u << 2u);
    const uint32_t status = dstat & 0x3FFu;
    const uint32_t mask = (dstat >> 16u) & 0x3FFu;
    if ((status & mask) != 0u)
        dstat |= (1u << 31u);
    else
        dstat &= ~(1u << 31u);
    m_ioRegisters[D_STAT] = dstat;
    queueCompletedDmacCause(2u);
    return true;
}

bool PS2Memory::tryProcessNativeGifPackedChain(GS &gs, uint32_t tadr, uint32_t chcr)
{
    static constexpr uint32_t GIF_CHANNEL = 0x1000A000u;
    static constexpr uint32_t D_STAT = 0x1000E010u;
    static constexpr uint32_t D_CTRL = 0x1000E000u;

    if (ps2x::gfxThreadOn()) return false;          // everything goes through the one queue
    if (!m_rdram || !m_gsVRAM || m_path3Masked)
        return false;
    if (m_gifArbiter && !m_gifArbiter->empty())
        return false;
    if ((chcr & 0x100u) == 0u || ((chcr >> 2u) & 0x3u) != 1u)
        return false;
    if ((chcr & (1u << 7u)) != 0u || ((chcr >> 4u) & 0x3u) != 0u)
        return false;

    const auto dctrlIt = m_ioRegisters.find(D_CTRL);
    if (dctrlIt != m_ioRegisters.end() && ((dctrlIt->second & 0x1u) == 0u))
        return false;

    auto resolveContiguous = [&](uint32_t guestAddr, uint32_t bytes, const uint8_t *&out) -> bool
    {
        try
        {
            const bool scratch = isScratchpad(guestAddr);
            const uint32_t phys = translateAddress(guestAddr);
            const uint8_t *base = scratch ? m_scratchpad : m_rdram;
            const uint32_t limit = scratch ? PS2_SCRATCHPAD_SIZE : PS2_RAM_SIZE;
            if (!base || phys > limit || bytes > limit - phys)
                return false;
            out = base + phys;
            return true;
        }
        catch (const std::exception &)
        {
            return false;
        }
    };

    const uint8_t *tagPtr = nullptr;
    if (!resolveContiguous(tadr, 16u, tagPtr))
        return false;

    const DmaTagView tag = decodeDmaTag(loadScalar<uint64_t>(tagPtr, 0u, 16u, "native packed gif dma tag", tadr));
    if (tag.id != 7u || tag.qwc == 0u || tag.irq)
        return false;

    const uint64_t payloadBytes64 = static_cast<uint64_t>(tag.qwc) * 16ull;
    if (payloadBytes64 > 0xFFFFFFFFull)
        return false;
    const uint32_t payloadBytes = static_cast<uint32_t>(payloadBytes64);

    const uint8_t *payload = nullptr;
    if (!resolveContiguous(tadr + 16u, payloadBytes, payload))
        return false;
    if (!gs.processNativePackedGIFPacket(payload, payloadBytes))
        return false;

    m_dmaStartCount.fetch_add(1, std::memory_order_relaxed);
    m_seenGifCopy = true;
    m_gifCopyCount.fetch_add(1, std::memory_order_relaxed);

    m_ioRegisters[GIF_CHANNEL + 0x30u] = tadr;
    m_ioRegisters[GIF_CHANNEL + 0x40u] = 0u;
    m_ioRegisters[GIF_CHANNEL + 0x50u] = 0u;
    m_ioRegisters[GIF_CHANNEL + 0x00u] = ((chcr & 0x0000FFFFu) | (tag.upper << 16u)) & ~0x100u;
    m_ioRegisters[GIF_CHANNEL + 0x20u] = 0u;

    uint32_t dstat = m_ioRegisters.count(D_STAT) ? m_ioRegisters[D_STAT] : 0u;
    dstat |= (1u << 2u);
    const uint32_t status = dstat & 0x3FFu;
    const uint32_t mask = (dstat >> 16u) & 0x3FFu;
    if ((status & mask) != 0u)
        dstat |= (1u << 31u);
    else
        dstat &= ~(1u << 31u);
    m_ioRegisters[D_STAT] = dstat;
    queueCompletedDmacCause(2u);
    return true;
}

int PS2Memory::pollDmaRegisters()
{
    return 0;
}

uint32_t PS2Memory::readIORegister(uint32_t address)
{
    if (address == 0x10003C00u && m_ioRegisters.count(address) != 0u && (m_ioRegisters[address] & 0x800000u) != 0u)      // VIF1_STAT while the FIFO runs from the GS: how many quadwords wait
    {
        if (m_vif1FromGs.size() < 256u && m_gsReadCallback)
        {
            uint8_t more[256]; uint32_t n = m_gsReadCallback(more, 256u - static_cast<uint32_t>(m_vif1FromGs.size()));
            m_vif1FromGs.insert(m_vif1FromGs.end(), more, more + n); if (n != 0u && n % 16u != 0u && m_vif1FromGs.size() % 16u != 0u) m_vif1FromGs.resize((m_vif1FromGs.size() + 15u) & ~size_t(15u));      // the last quadword is filled up
        }
        return 0x800000u | (std::min<uint32_t>(static_cast<uint32_t>(m_vif1FromGs.size() / 16u), 16u) << 24);
    }
    size_t timerIndex = 0u;
    uint32_t timerOffset = 0u;
    if (decodeEeTimerRegister(address, timerIndex, timerOffset))
    {
        const_cast<PS2Memory *>(this)->advanceEeTimers(0u);
        const EeTimer &timer = m_eeTimers[timerIndex];
        switch (timerOffset)
        {
        case kEeTimerCountOffset:
            return timer.count & 0xFFFFu;
        case kEeTimerModeOffset:
            return timer.mode & (kEeTimerModeConfigMask | kEeTimerModeStatusMask);
        case kEeTimerCompareOffset:
            return timer.compare & 0xFFFFu;
        case kEeTimerHoldOffset:
            return timer.hold & 0xFFFFu;
        default:
            return 0u;
        }
    }

    if (isGsPrivReg(address))
    {
        // NB: unreachable from read8/16/32/64 today, same reasoning as the write
        // path above; kept correct for direct callers.
        const uint32_t off = address & 7u;
        ps2x::gfxWait();
        const uint32_t regOff = (address - PS2_GS_PRIV_REG_BASE) & ~0x7u;
        if (regOff == kGsCsrRegOffset)
        {
            return static_cast<uint32_t>((gs_regs.csr.load() >> (off * 8u)) & 0xFFFFFFFFull);
        }
        if (uint64_t *reg = gsRegPtr(gs_regs, address))
        {
            return static_cast<uint32_t>((*reg >> (off * 8u)) & 0xFFFFFFFFull);
        }
        return 0u;
    }

    if (address >= 0x10002000 && address <= 0x10002030)
    {
        uint32_t val = 0;
        switch (address)
        {
        case 0x10002000:
            val = m_ioRegisters[address];
            break;
        case 0x10002010:
            val = m_ioRegisters[address] & ~(1u << 31);
            break;
        case 0x10002020:
        case 0x10002030:
            val = m_ioRegisters[address];
            break;
        default:
            val = 0;
            break;
        }
        return val;
    }
    if (address >= 0x10000000 && address < 0x10010000)
    {
        if (address >= 0x10008000 && address < 0x1000F000)
        {
            if ((address & 0xFF) == 0x00)
            {
                uint32_t channelStatus = m_ioRegisters[address] & ~0x100u;
                m_ioRegisters[address] = channelStatus;
                return channelStatus;
            }
        }

        if (address >= 0x10000200 && address < 0x10000300)
        {
            return 0;
        }

        if (address >= 0x1000F200 && address <= 0x1000F260)
        {
            if (address == 0x1000F230)
            {
                return 0x60000;
            }
            if (address == 0x1000F240)
            {
                return 0xF0000002;
            }
            return 0;
        }
    }

    auto it = m_ioRegisters.find(address);
    if (it != m_ioRegisters.end())
    {
        return it->second;
    }

    return 0;
}

void PS2Memory::registerCodeRegion(uint32_t start, uint32_t end)
{
    if (end <= start)
    {
        std::cerr << "Ignoring invalid code region: start=0x" << std::hex << start
                  << " end=0x" << end << std::dec << std::endl;
        return;
    }

    if ((end - start) > PS2_RAM_SIZE)
    {
        std::cerr << "Ignoring oversized code region: start=0x" << std::hex << start
                  << " end=0x" << end << std::dec << std::endl;
        return;
    }

    for (const auto &existing : m_codeRegions)
    {
        if (existing.start == start && existing.end == end)
        {
            return;
        }
    }

    CodeRegion region;
    region.start = start;
    region.end = end;

    size_t sizeInWords = (end - start + 3u) / 4u;
    region.modified.resize(sizeInWords, false);

    m_codeRegions.push_back(region);
    RUNTIME_LOG("Registered code region: " << std::hex << start << " - " << end << std::dec);
}

bool PS2Memory::isAddressInRegion(uint32_t address, const CodeRegion &region)
{
    return (address >= region.start && address < region.end);
}

bool PS2Memory::isCodeAddress(uint32_t address) const
{
    for (const auto &region : m_codeRegions)
    {
        if (address >= region.start && address < region.end)
        {
            return true;
        }
    }
    return false;
}

void PS2Memory::markModified(uint32_t address, uint32_t size)
{
    if (size == 0)
    {
        return;
    }

    const uint64_t writeEnd = static_cast<uint64_t>(address) + static_cast<uint64_t>(size);
    for (auto &region : m_codeRegions)
    {
        const uint64_t regionStart = region.start;
        const uint64_t regionEnd = region.end;
        if (writeEnd <= regionStart || static_cast<uint64_t>(address) >= regionEnd)
        {
            continue;
        }

        uint32_t overlapStart = static_cast<uint32_t>(std::max<uint64_t>(address, regionStart));
        uint32_t overlapEnd = static_cast<uint32_t>(std::min<uint64_t>(writeEnd, regionEnd));

        for (uint32_t addr = overlapStart; addr < overlapEnd; addr += 4)
        {
            size_t bitIndex = (addr - region.start) / 4;
            if (bitIndex < region.modified.size())
            {
                region.modified[bitIndex] = true;
                RUNTIME_LOG("Marked code at " << std::hex << addr << std::dec << " as modified");
            }
        }
    }
}

bool PS2Memory::isCodeModified(uint32_t address, uint32_t size)
{
    if (size == 0)
    {
        return false;
    }

    const uint64_t writeEnd = static_cast<uint64_t>(address) + static_cast<uint64_t>(size);
    for (const auto &region : m_codeRegions)
    {
        const uint64_t regionStart = region.start;
        const uint64_t regionEnd = region.end;
        if (writeEnd <= regionStart || static_cast<uint64_t>(address) >= regionEnd)
        {
            continue;
        }

        uint32_t overlapStart = static_cast<uint32_t>(std::max<uint64_t>(address, regionStart));
        uint32_t overlapEnd = static_cast<uint32_t>(std::min<uint64_t>(writeEnd, regionEnd));

        for (uint32_t addr = overlapStart; addr < overlapEnd; addr += 4)
        {
            size_t bitIndex = (addr - region.start) / 4;
            if (bitIndex < region.modified.size() && region.modified[bitIndex])
            {
                return true; // Found modified code
            }
        }
    }

    return false; // No modifications found
}

void PS2Memory::clearModifiedFlag(uint32_t address, uint32_t size)
{
    if (size == 0)
    {
        return;
    }

    const uint64_t writeEnd = static_cast<uint64_t>(address) + static_cast<uint64_t>(size);
    for (auto &region : m_codeRegions)
    {
        const uint64_t regionStart = region.start;
        const uint64_t regionEnd = region.end;
        if (writeEnd <= regionStart || static_cast<uint64_t>(address) >= regionEnd)
        {
            continue;
        }

        uint32_t overlapStart = static_cast<uint32_t>(std::max<uint64_t>(address, regionStart));
        uint32_t overlapEnd = static_cast<uint32_t>(std::min<uint64_t>(writeEnd, regionEnd));

        for (uint32_t addr = overlapStart; addr < overlapEnd; addr += 4)
        {
            size_t bitIndex = (addr - region.start) / 4;
            if (bitIndex < region.modified.size())
            {
                region.modified[bitIndex] = false;
            }
        }
    }
}
