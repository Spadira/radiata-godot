#include "runtime/savestate_io.h"
#include "Common.h"
#include "SIF.h"
#include "../Syscalls/RPC.h"
#include "../../ps2_iop_transport.h"
#include "runtime/ps2_address.h"
#include "runtime/ee_scheduler.h" // GuestInvocation / invokeCurrent, for SIF-CMD ack delivery

#include <deque>

#include <algorithm>
#include <limits>
#include <map>
#include <vector>

namespace ps2_stubs
{
    void sceSifCmdIntrHdlr(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        TODO_NAMED("sceSifCmdIntrHdlr", rdram, ctx, runtime);
    }

    void sceSifLoadModule(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::SifLoadModule(rdram, ctx, runtime);
    }

    void sceSifSendCmd(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t srcAddr = getRegU32(ctx, 7); // $a3
        const uint32_t dstAddr = readStackU32(rdram, ctx, 16);
        const uint32_t size = readStackU32(rdram, ctx, 20);
        if (size != 0u && srcAddr != 0u && dstAddr != 0u)
        {
            for (uint32_t i = 0; i < size; ++i)
            {
                const uint8_t *src = getConstMemPtr(rdram, srcAddr + i);
                uint8_t *dst = getMemPtr(rdram, dstAddr + i);
                if (!src || !dst)
                {
                    break;
                }
                *dst = *src;
            }
        }

        setReturnS32(ctx, 1);
    }

    namespace
    {
        struct Ps2SifDmaTransfer
        {
            uint32_t src = 0;
            uint32_t dest = 0;
            int32_t size = 0;
            int32_t attr = 0;
        };
        static_assert(sizeof(Ps2SifDmaTransfer) == 16u, "Unexpected SIF DMA descriptor size");

        std::mutex g_sifDmaTransferMutex;
        uint32_t g_nextSifDmaTransferId = 1u;
        std::mutex g_sifCmdStateMutex;
        std::mutex g_sifHeapMutex;
        std::unordered_map<uint32_t, uint32_t> g_sifRegs;
        std::unordered_map<uint32_t, uint32_t> g_sifSregs;
        std::unordered_map<uint32_t, uint32_t> g_sifCmdHandlers;
        std::unordered_map<uint32_t, uint32_t> g_sifCmdHandlerGp;
        std::map<uint32_t, uint32_t> g_sifHeapAllocations;
        std::array<uint8_t, kIopHeapLimit - kIopHeapBase> g_sifHeapStorage{};
        uint32_t g_sifCmdBuffer = 0u;
        uint32_t g_sifSysCmdBuffer = 0u;
        bool g_sifCmdInitialized = false;
        uint32_t g_sifGetRegLogCount = 0u;
        uint32_t g_sifSetRegLogCount = 0u;

        constexpr uint32_t kSifRegBootStatus = 0x4u;
        constexpr uint32_t kSifRegMainAddr = 0x80000000u;
        constexpr uint32_t kSifRegSubAddr = 0x80000001u;
        constexpr uint32_t kSifRegMsCom = 0x80000002u;
        constexpr uint32_t kSifBootReadyMask = 0x00020000u;

        // SMFLAG bit polled by the guest's SifIopSync().
        // sceSifSyncIop (0011B8C0) begins with:
        //     $a0 = 4 ; jal SifGetReg ; lui $v1,0x4 ; and $v0,$v0,$v1 ; beqz -> return 0
        // i.e. `SifGetReg(4) & 0x00040000`. On hardware the IOP sets this bit once it has
        // finished rebooting; here the IOP subsystem is in-process and always up, so the
        // bit must simply be present. Two things stopped it being: the seed used
        // kSifBootReadyMask (0x20000, the WRONG bit), and sceSifSetReg overwrites the
        // register wholesale, so SifIopReset's own trailing writes to reg 4 cleared it.
        // `while (!SifIopSync())` then spun forever -- an 8%-CPU quiet hang with no log
        // output, because SifGetReg's trace is capped at 128 lines AND compiled out
        // unless PS2_IF_AGRESSIVE_LOGS is on.
        constexpr uint32_t kSifIopSyncedMask = 0x00040000u;

        void seedDefaultSifRegsLocked()
        {
            g_sifRegs.clear();
            g_sifSregs.clear();
            g_sifCmdHandlers.clear();
            g_sifCmdHandlerGp.clear();
            g_sifCmdBuffer = 0u;
            g_sifSysCmdBuffer = 0u;
            g_sifCmdInitialized = false;
            g_sifGetRegLogCount = 0u;
            g_sifSetRegLogCount = 0u;

            g_sifRegs[kSifRegBootStatus] = kSifBootReadyMask | kSifIopSyncedMask;
            g_sifRegs[kSifRegMainAddr] = 0u;
            g_sifRegs[kSifRegSubAddr] = 0u;
            g_sifRegs[kSifRegMsCom] = 0u;
        }

        bool shouldTraceSifReg(uint32_t reg)
        {
            switch (reg)
            {
            case 0x2u:
            case 0x4u:
            case 0x80000000u:
            case 0x80000001u:
            case 0x80000002u:
                return true;
            default:
                return false;
            }
        }

        struct SifStateInitializer
        {
            SifStateInitializer()
            {
                std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
                seedDefaultSifRegsLocked();
            }
        } g_sifStateInitializer;

        uint32_t allocateSifDmaTransferId()
        {
            std::lock_guard<std::mutex> lock(g_sifDmaTransferMutex);
            uint32_t id = g_nextSifDmaTransferId++;
            if (id == 0u)
            {
                id = g_nextSifDmaTransferId++;
            }
            return id;
        }

        uint32_t alignIopHeapSize(uint32_t size)
        {
            return (size + (kIopHeapAlign - 1u)) & ~(kIopHeapAlign - 1u);
        }

        uint32_t allocateSifHeapBlock(uint32_t requestSize)
        {
            const uint32_t alignedSize = alignIopHeapSize(requestSize);
            if (alignedSize == 0u)
            {
                return 0u;
            }

            std::lock_guard<std::mutex> lock(g_sifHeapMutex);
            uint32_t candidate = kIopHeapBase;
            for (const auto &[addr, size] : g_sifHeapAllocations)
            {
                if (candidate + alignedSize <= addr)
                {
                    break;
                }

                const uint32_t blockEnd = alignIopHeapSize(addr + size);
                if (blockEnd > candidate)
                {
                    candidate = blockEnd;
                }
            }

            if (candidate < kIopHeapBase || candidate + alignedSize > kIopHeapLimit)
            {
                return 0u;
            }

            g_sifHeapAllocations[candidate] = alignedSize;
            std::fill_n(g_sifHeapStorage.data() + (candidate - kIopHeapBase),
                        alignedSize,
                        uint8_t{0});
            g_iopHeapNext = candidate + alignedSize;
            return candidate;
        }

        bool freeSifHeapBlock(uint32_t addr)
        {
            std::lock_guard<std::mutex> lock(g_sifHeapMutex);
            const auto it = g_sifHeapAllocations.find(addr);
            if (it == g_sifHeapAllocations.end())
            {
                return false;
            }

            g_sifHeapAllocations.erase(it);
            if (g_sifHeapAllocations.empty())
            {
                g_iopHeapNext = kIopHeapBase;
            }
            return true;
        }

        void resetSifHeapState()
        {
            std::lock_guard<std::mutex> lock(g_sifHeapMutex);
            g_sifHeapAllocations.clear();
            g_sifHeapStorage.fill(0u);
            g_iopHeapNext = kIopHeapBase;
        }

        bool isAllocatedSifHeapRangeLocked(uint32_t address, size_t size)
        {
            if (address < kIopHeapBase || address >= kIopHeapLimit || size > static_cast<size_t>(kIopHeapLimit - address))
            {
                return false;
            }

            auto it = g_sifHeapAllocations.upper_bound(address);
            if (it == g_sifHeapAllocations.begin())
            {
                return false;
            }
            --it;

            const uint64_t allocationEnd = static_cast<uint64_t>(it->first) + it->second;
            const uint64_t rangeEnd = static_cast<uint64_t>(address) + size;
            return address >= it->first && rangeEnd <= allocationEnd;
        }

        bool isCopyableGuestAddress(uint32_t addr)
        {
            if (Ps2AddressInRange(addr, PS2_SCRATCHPAD_BASE, PS2_SCRATCHPAD_SIZE))
            {
                return true;
            }

            if (addr < PS2_EE_UNCACHED_RAM_MIRROR_BASE)
            {
                return true;
            }

            if (Ps2IsUncachedRamMirrorAddress(addr))
            {
                return true;
            }

            if (Ps2IsKseg01Address(addr))
            {
                return true;
            }

            return false;
        }

        bool canCopyAddressRange(const uint8_t *rdram, uint32_t address, uint32_t sizeBytes)
        {
            if (isSifIopHeapRange(address, sizeBytes))
            {
                return true;
            }
            if (isSifIopHeapAddress(address) || !rdram)
            {
                return false;
            }
            if (sizeBytes == 0u)
            {
                return true;
            }
            if (sizeBytes - 1u > std::numeric_limits<uint32_t>::max() - address)
            {
                return false;
            }
            for (uint32_t i = 0u; i < sizeBytes; ++i)
            {
                const uint32_t byteAddress = address + i;
                if (!isCopyableGuestAddress(byteAddress) ||getConstMemPtr(rdram, byteAddress) == nullptr)
                {
                    return false;
                }
            }
            return true;
        }

        bool canCopyGuestByteRange(const uint8_t *rdram, uint32_t dstAddr, uint32_t srcAddr, uint32_t sizeBytes)
        {
            return canCopyAddressRange(rdram, srcAddr, sizeBytes) && canCopyAddressRange(rdram, dstAddr, sizeBytes);
        }

        bool copyGuestByteRange(uint8_t *rdram, uint32_t dstAddr, uint32_t srcAddr, uint32_t sizeBytes)
        {
            if (!canCopyGuestByteRange(rdram, dstAddr, srcAddr, sizeBytes))
            {
                return false;
            }

            if (sizeBytes == 0u)
            {
                return true;
            }

            const bool sourceIsIop = isSifIopHeapRange(srcAddr, sizeBytes);
            const bool destinationIsIop = isSifIopHeapRange(dstAddr, sizeBytes);
            if (sourceIsIop || destinationIsIop)
            {
                std::vector<uint8_t> payload(sizeBytes);
                if (sourceIsIop)
                {
                    if (!readSifIopHeap(srcAddr, payload.data(), payload.size()))
                    {
                        return false;
                    }
                }
                else
                {
                    for (uint32_t i = 0u; i < sizeBytes; ++i)
                    {
                        const uint8_t *src = getConstMemPtr(rdram, srcAddr + i);
                        if (!src)
                        {
                            return false;
                        }
                        payload[i] = *src;
                    }
                }

                if (destinationIsIop)
                {
                    return writeSifIopHeap(dstAddr, payload.data(), payload.size());
                }

                ps2TraceGuestRangeWrite(rdram, dstAddr, sizeBytes, "sifCopyGuestByteRange", nullptr);
                for (uint32_t i = 0u; i < sizeBytes; ++i)
                {
                    uint8_t *dst = getMemPtr(rdram, dstAddr + i);
                    if (!dst)
                    {
                        return false;
                    }
                    *dst = payload[i];
                }
                return true;
            }

            ps2TraceGuestRangeWrite(rdram, dstAddr, sizeBytes, "sifCopyGuestByteRange", nullptr);

            const uint64_t srcBegin = srcAddr;
            const uint64_t srcEnd = srcBegin + static_cast<uint64_t>(sizeBytes);
            const uint64_t dstBegin = dstAddr;
            const bool copyBackward = (dstBegin > srcBegin) && (dstBegin < srcEnd);

            if (copyBackward)
            {
                for (uint32_t i = sizeBytes; i > 0u; --i)
                {
                    const uint32_t index = i - 1u;
                    const uint8_t *src = getConstMemPtr(rdram, srcAddr + index);
                    uint8_t *dst = getMemPtr(rdram, dstAddr + index);
                    if (!src || !dst)
                    {
                        return false;
                    }
                    *dst = *src;
                }
                return true;
            }

            for (uint32_t i = 0; i < sizeBytes; ++i)
            {
                const uint8_t *src = getConstMemPtr(rdram, srcAddr + i);
                uint8_t *dst = getMemPtr(rdram, dstAddr + i);
                if (!src || !dst)
                {
                    return false;
                }
                *dst = *src;
            }
            return true;
        }
    }

    bool isSifIopHeapAddress(uint32_t address)
    {
        return address >= kIopHeapBase && address < kIopHeapLimit;
    }

    bool isSifIopHeapRange(uint32_t address, size_t size)
    {
        std::lock_guard<std::mutex> lock(g_sifHeapMutex);
        return isAllocatedSifHeapRangeLocked(address, size);
    }

    bool readSifIopHeap(uint32_t address, void *destination, size_t size)
    {
        if (!destination && size != 0u)
        {
            return false;
        }
        std::lock_guard<std::mutex> lock(g_sifHeapMutex);
        if (!isAllocatedSifHeapRangeLocked(address, size))
        {
            return false;
        }
        if (size != 0u)
        {
            std::memcpy(destination,
                        g_sifHeapStorage.data() + (address - kIopHeapBase),
                        size);
        }
        return true;
    }

    bool writeSifIopHeap(uint32_t address, const void *source, size_t size)
    {
        if (!source && size != 0u)
        {
            return false;
        }
        std::lock_guard<std::mutex> lock(g_sifHeapMutex);
        if (!isAllocatedSifHeapRangeLocked(address, size))
        {
            return false;
        }
        if (size != 0u)
        {
            std::memcpy(g_sifHeapStorage.data() + (address - kIopHeapBase),
                        source,
                        size);
        }
        return true;
    }

    bool zeroSifIopHeap(uint32_t address, size_t size)
    {
        std::lock_guard<std::mutex> lock(g_sifHeapMutex);
        if (!isAllocatedSifHeapRangeLocked(address, size))
        {
            return false;
        }
        if (size != 0u)
        {
            std::memset(g_sifHeapStorage.data() + (address - kIopHeapBase), 0, size);
        }
        return true;
    }

    void resetSifState()
    {
        std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
        seedDefaultSifRegsLocked();
        resetSifHeapState();
    }

    uint32_t lookupSifCmdHandler(uint32_t cid)
    {
        std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
        const auto it = g_sifCmdHandlers.find(cid);
        return it != g_sifCmdHandlers.end() ? it->second : 0u;
    }

    uint32_t lookupSifCmdHandlerGp(uint32_t cid)
    {
        std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
        const auto it = g_sifCmdHandlerGp.find(cid);
        return it != g_sifCmdHandlerGp.end() ? it->second : 0u;
    }

    void sceSifAddCmdHandler(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t cid = getRegU32(ctx, 4);
        const uint32_t handler = getRegU32(ctx, 5);
        std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
        g_sifCmdHandlers[cid] = handler;
        // Capture $gp AT REGISTRATION. When the ack is finally delivered we are inside some
        // unrelated caller's syscall, and inheriting that caller's $gp would point the handler
        // at the wrong module's global area -- the handler would run, read garbage globals and
        // "succeed". Registration time is the only moment we know the handler's own $gp.
        g_sifCmdHandlerGp[cid] = getRegU32(ctx, 28);
        setReturnS32(ctx, 0);
    }

    // ---- EE->IOP SIF-CMD acknowledgement synthesis --------------------------------------
    //
    // The guest's sceSifSendCmd pushes user-cid command packets plus data blocks to the IOP
    // via SetDma. On hardware the receiving IOP module processes each block and answers with
    // an IOP->EE SIF CMD, whose EE handler (registered via sceSifAddCmdHandler) advances the
    // sender's block loop. This runtime never executes IOP module code, so an HLE service
    // standing in for that module calls IopHost::postEeSifCommand, which lands here.
    //
    // MEASURED NECESSITY (not inherited belief): with this path absent, exactly ONE ack was
    // dropped -- `cid=1 dsize=0x1000 src=0x19eeb0` -- and the boot then ran 19,080 frames
    // without a single further disc read or sound command. cid 1 is the block loop of a sound set
    // (0x13CAA0 -> func_0013EFA0 sel 1 -> 0x13eff0: remaining -= 0x1000, requeue via
    // func_13CC90), so dropping it stalls the upload after block #1 of ~110.
    //
    // Delivery discipline (each rule is a scar):
    //  - Exactly-once: the queue is the single consumption point.
    //  - HELD, NOT DROPPED, while the receiver is unarmed. Radiata's inbound cid handlers all
    //    do `lui at,0x1A; lw a0,0x1EC0(at)` = [0x001A1EC0] and no-op while it is 0, so an
    //    early delivery is consumed WITHOUT EFFECT and the block loop stalls one block short
    //    -- indistinguishable from never delivering, but harder to see.
    //  - Held while no handler is registered for the cid yet.
    //  - Delivered with the handler's OWN $gp (see above).
    std::deque<uint32_t> g_pendingSifAcks;

    // Radiata-specific arming cell: SoundPort_Now, the sound port that gets the driver's messages. Set
    // by SoundPort_Start (00140AC0, at 0x140BC4), cleared by SoundThread_Start (0013D4E0, at 0x13D57C).
    // Positive offset -- NOT 0x19EEC0.
    constexpr uint32_t kRadiataSifAckArmedCell = 0x001A1EC0u;

    void noteEeToIopSifCmd(uint32_t cid, uint32_t dataSize)
    {
        size_t depth = 0u;
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            g_pendingSifAcks.push_back(cid);
            depth = g_pendingSifAcks.size();
        }
        static std::atomic<uint32_t> s_noteLogs{0u};
        const uint32_t n = s_noteLogs.fetch_add(1u, std::memory_order_relaxed);
        if (n < 8u || (n & 63u) == 0u)
        {
            std::cerr << "[sifack] queued cid=0x" << std::hex << cid
                      << " dsize=0x" << dataSize << std::dec
                      << " pending=" << depth << std::endl;
        }
    }

    // Set while a queued ack handler has not yet finished. See the pacing note below.
    std::atomic<uint32_t> g_sifAckInFlight{0u};
    std::atomic<uint32_t> g_sifAckStallTicks{0u};
    std::atomic<uint32_t> g_sifAcksThisFrame{0u};
    void beginSifAckFrame() { g_sifAcksThisFrame.store(0u, std::memory_order_relaxed); }
    // ~1 s at 60 Hz. Long enough that a merely slow handler is never cut short, short enough
    // that a lost completion costs a second rather than the run.
    constexpr uint32_t kSifAckStallLimit = 60u;

    void deliverPendingEeSifCmdAcks(uint8_t *rdram, PS2Runtime *runtime)
    {
        if (!rdram || !runtime)
        {
            return;
        }

        // â›” SUPERSEDED 2026-08-16 -- DO NOT FOLLOW. The default is now ON; see the
        // block at the s_enabled lambda below. This paragraph is retained only as the historical
        // record of a verdict that was WRONG and whose evidence had expired. Leaving it phrased as
        // a live directive is exactly the trap that cost a whole session.
        // HISTORICAL TEXT FOLLOWS:
        //
        // Delivering these acks is NET NEGATIVE as currently implemented, measured by a clean
        // A/B on one binary:
        //
        //            missing-target        main thread            stderr
        //   acks ON   1 (jalr $v0=0 @0x142584)  st=5 DORMANT       91 KB
        //   acks OFF  0                          st=0 RUNNING      404 KB, 9,173 DMA chains
        //
        // With delivery on, main dies on a null indirect call and the render path never starts.
        // With it off, main survives and the boot drives 9,173 DMA chains plus SLZ decompression.
        // The ack path buys 2 extra radiata-snd commands (6 -> 8) and costs all of that, so the
        // honest default is off until the corruption is understood.
        //
        // LEADING HYPOTHESIS, not yet proven: `GuestInvocation invocation{}` zero-initialises the
        // whole context, so the handler at 0x13caa0 runs with EVERY register zero except the pc,
        // $gp, $sp and $ra that are set explicitly. If it dereferences any other register it
        // writes through a null base -- which would corrupt guest memory and is exactly the shape
        // needed to leave a vtable slot zero and produce `jalr $v0` with $v0 == 0 later.
        // NEXT: log what the handler writes (PS2X_WWATCH around the device object), or seed the
        // invocation context from the interrupted thread instead of from zero.
        //
        // âš  This path and the guest-heap ceiling landed in ONE build -- my own rule (iv),
        // "bracket the transformation", broken -- which is why attributing it needed three extra
        // runs and a pool revert that turned out to be irrelevant.
        // ===== 2026-08-16, PLAN 12.1086: DEFAULT FLIPPED BACK TO **ON**. =====
        //
        // EVERYTHING ABOVE THIS LINE IS SUPERSEDED HISTORY. Defaulting this OFF is what silently
        // broke the boot for an entire session. Measured on ONE binary, one run each, identical
        // otherwise:
        //
        //            disc reads  modrestore  ctors  slekey  modinit  gate  1418E0  drv_2C55E0
        //   acks ON      12          6         4      3        3      5      1        1
        //   acks OFF      4          0         1      0        0      0      0        0
        //
        // With acks OFF the first sound set (file 3) never arrives in full, and StartUp (00124630) waits for
        // it in a loop. Only behind that loop does it unpack the program images and start them
        // (Image_Activate, 001418E0), so the segment restore that hangs on 001418E0 never fires and the
        // overlay banks at LBA 856417/856368/856352 are never requested. Scene ladder dies at 0x0/0
        // instead of reaching 0x32/2.
        //
        // The old A/B measured "main thread DORMANT via null jalr @0x142584" with acks ON. That
        // symptom is GONE on the current tree (missing-target = 0 with acks ON), so it was fixed by
        // something else in the interim and the verdict was never re-tested.
        //
        // RULE (dclxxxix): a DEFAULT chosen from a measurement is only as good as that measurement.
        // When the tree moves on, a stale default is an untested behaviour change silently applied
        // to every future run. Re-test defaults, or make them announce themselves.
        static const bool s_enabled = []
        {
            const char *value = std::getenv("PS2X_SIFACK");
            const bool on = (value == nullptr || value[0] != '0');
            std::fprintf(stderr, "[sifack] EE<-IOP ack delivery %s (PS2X_SIFACK=%s)\n",
                         on ? "ENABLED (default)" : "DISABLED",
                         value != nullptr ? value : "unset");
            return on;
        }();
        if (!s_enabled)
        {
            return;
        }

        // âš  PACING IS THE WHOLE DESIGN, and it took two dead runs to accept it.
        //
        // v1 delivered with invokeCurrent at the tail of sceSifSetDma: the handler issues the
        // NEXT SetDma from inside the previous ack's invocation, so depth grew one frame per
        // block -> "EE invocation stack space exhausted" after 8 blocks.
        // v2 swapped invokeCurrent for queueInvocation but kept the SetDma-tail call site --
        // and died at exactly 8 again, because the call SITE, not the primitive, was the
        // problem: an ack still went out while the previous handler was mid-flight.
        //
        // The pre-merge design said "deferred to the IRQ worker tick, NEVER synchronous with
        // the send", and both failures were me reasoning past that sentence. This is now
        // called from the VBlank tick -- the modern equivalent, and the same place the GS
        // vsync callback queues its invocation -- with an explicit in-flight interlock so at
        // most one ack handler is outstanding. ~1 block/frame retires a ~110-block bank in
        // under two seconds, which is well inside what the boot tolerates.
        // âš  The interlock must not be able to latch. It is cleared by the invocation's
        // onComplete, and if a handler never completes (or its completion is dropped) then
        // "at most one outstanding" silently becomes "never again" -- a deadlock that looks
        // exactly like a finished transfer. First cut of this stalled at 9 acks with the
        // armed-gate counter at 0, i.e. it stopped for no visible reason, which is precisely
        // the failure a silent flag produces. So the flag carries a watchdog and SAYS SO.
        if (g_sifAckInFlight.load(std::memory_order_acquire) != 0u)
        {
            const uint32_t stalled = g_sifAckStallTicks.fetch_add(1u, std::memory_order_relaxed) + 1u;
            if (stalled >= kSifAckStallLimit)
            {
                g_sifAckStallTicks.store(0u, std::memory_order_relaxed);
                g_sifAckInFlight.store(0u, std::memory_order_release);
                static std::atomic<uint32_t> s_wdLogs{0u};
                const uint32_t n = s_wdLogs.fetch_add(1u, std::memory_order_relaxed);
                if (n < 8u || (n & 31u) == 0u)
                {
                    std::cerr << "[sifack] WATCHDOG: ack handler did not complete within "
                              << kSifAckStallLimit << " ticks -- releasing interlock (n=" << n
                              << "). The handler is not returning; the interlock is not the bug."
                              << std::endl;
                }
            }
            return;
        }
        g_sifAckStallTicks.store(0u, std::memory_order_relaxed);
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            if (g_pendingSifAcks.empty())
            {
                return;
            }
        }

        // Hold while the receiver object is unarmed.
        {
            const uint8_t *armedPtr = getMemPtr(rdram, kRadiataSifAckArmedCell);
            uint32_t armed = 0u;
            if (armedPtr)
            {
                std::memcpy(&armed, armedPtr, sizeof(armed));
            }
            if (armed == 0u)
            {
                static std::atomic<uint32_t> s_holdLogs{0u};
                const uint32_t n = s_holdLogs.fetch_add(1u, std::memory_order_relaxed);
                if (n < 4u)
                {
                    std::cerr << "[sifack] HELD: receiver at 0x" << std::hex
                              << kRadiataSifAckArmedCell << " is unarmed" << std::dec << std::endl;
                }
                return;
            }
        }

        uint32_t cid = 0u;
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            if (g_pendingSifAcks.empty())
            {
                return;
            }
            cid = g_pendingSifAcks.front();
        }

        const uint32_t handler = lookupSifCmdHandler(cid);
        if (handler == 0u || !runtime->hasFunction(handler))
        {
            return; // hold until the guest registers a handler for this cid
        }

        // Pop BEFORE dispatching: invokeCurrent is [[noreturn]], so there is no "after".
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            if (g_pendingSifAcks.empty())
            {
                return;
            }
            g_pendingSifAcks.pop_front();
        }

        static std::atomic<uint32_t> s_ackLogs{0u};
        const uint32_t n = s_ackLogs.fetch_add(1u, std::memory_order_relaxed);
        if (n < 8u || (n & 63u) == 0u)
        {
            std::cerr << "[sifack] delivering #" << std::dec << n
                      << " cid=0x" << std::hex << cid
                      << " handler=0x" << handler << std::dec << std::endl;
        }

        // âš  QUEUE, DO NOT invokeCurrent. The first version of this used invokeCurrent and died
        // with "EE invocation stack space exhausted" after exactly 8 acks. The handler issues
        // the NEXT SetDma while still inside the previous ack's invocation, so every block
        // added a frame and the depth grew with the transfer instead of the chain "driving
        // itself". The pre-merge code's "deferred to the tick, NEVER synchronous with the send"
        // was load-bearing, and reasoning past it cost a run.
        //
        // queueInvocation is the modern form of that deferral -- the same primitive the VSync
        // GS callback and alarms use. The scheduler runs the handler at a safe point, the
        // syscall returns normally, and depth stays flat no matter how many blocks follow.
        //
        // The context is SYNTHETIC (not a copy of the caller): a SIF cmd handler is an
        // asynchronous callback, so inheriting the interrupted thread's registers would give
        // it a caller's stack and globals it has no claim to.
        g_sifAckInFlight.store(1u, std::memory_order_release);

        GuestInvocation invocation{};
        invocation.kind = GuestInvocationKind::RpcCallback;
        invocation.context.pc = handler;
        SET_GPR_U32(&invocation.context, 4, 0u); // packet ptr: Radiata's handler ignores it
        SET_GPR_U32(&invocation.context, 5, 0u);
        SET_GPR_U32(&invocation.context, 28, lookupSifCmdHandlerGp(cid));
        SET_GPR_U32(&invocation.context, 29, 0u); // the scheduler gives it a stack when it runs; at a vblank there may be no current thread to take one from
        SET_GPR_U32(&invocation.context, 31, 0u);
        // The finished handler's frame is gone by the time this runs, so the next command can go out at
        // once without nesting. A real driver answers several times per frame while the game loads sound.
        invocation.onComplete = [rdram, runtime](const R5900Context &, R5900Context &)
        {
            g_sifAckInFlight.store(0u, std::memory_order_release);
            if (g_sifAcksThisFrame.fetch_add(1u, std::memory_order_relaxed) < 16u)
                deliverPendingEeSifCmdAcks(rdram, runtime);
        };
        runtime->eeScheduler().queueInvocation(std::move(invocation));
    }

    void sceSifAllocIopHeap(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        (void)rdram;
        (void)runtime;

        const uint32_t reqSize = getRegU32(ctx, 4);
        setReturnU32(ctx, allocateSifHeapBlock(reqSize));
    }

    void sceSifAllocSysMemory(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        (void)rdram;
        (void)runtime;

        const uint32_t size = getRegU32(ctx, 5);
        setReturnU32(ctx, allocateSifHeapBlock(size));
    }

    void sceSifBindRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::SifBindRpc(rdram, ctx, runtime);
    }

    void sceSifCheckStatRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::SifCheckStatRpc(rdram, ctx, runtime);
    }

    void sceSifDmaStat(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        (void)rdram;
        (void)runtime;
        (void)getRegU32(ctx, 4); // trid

        // Transfers are applied immediately by sceSifSetDma in this runtime.
        setReturnS32(ctx, -1);
    }

    void sceSifExecRequest(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 0);
    }

    void sceSifExitCmd(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
        seedDefaultSifRegsLocked();
        setReturnS32(ctx, 0);
    }

    void sceSifExitRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 0);
    }

    void sceSifFreeIopHeap(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        (void)rdram;
        (void)runtime;

        const uint32_t addr = getRegU32(ctx, 4);
        setReturnS32(ctx, freeSifHeapBlock(addr) ? 0 : -1);
    }

    void sceSifFreeSysMemory(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        (void)rdram;
        (void)runtime;

        const uint32_t addr = getRegU32(ctx, 4);
        setReturnS32(ctx, freeSifHeapBlock(addr) ? 0 : -1);
    }

    void sceSifGetDataTable(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
        setReturnU32(ctx, g_sifCmdBuffer);
    }

    void sceSifGetIopAddr(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnU32(ctx, getRegU32(ctx, 4));
    }

    void sceSifGetNextRequest(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 0);
    }

    void sceSifGetOtherData(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t rdAddr = getRegU32(ctx, 4);
        const uint32_t srcAddr = getRegU32(ctx, 5);
        const uint32_t dstAddr = getRegU32(ctx, 6);
        const int32_t sizeSigned = static_cast<int32_t>(getRegU32(ctx, 7));

        if (sizeSigned <= 0)
        {
            setReturnS32(ctx, 0);
            return;
        }

        const uint32_t size = static_cast<uint32_t>(sizeSigned);
        if (size > PS2_RAM_SIZE)
        {
            static uint32_t warnCount = 0;
            if (warnCount < 32u)
            {
                std::cerr << "sceSifGetOtherData rejected oversized transfer size=0x"
                          << std::hex << size << std::dec << std::endl;
                ++warnCount;
            }
            setReturnS32(ctx, -1);
            return;
        }

        if (runtime)
        {
            PS2IopTransport::notifyTransfer(runtime, rdram, {
                ps2x::iop::SifTransferKind::GetOtherData,
                ps2x::iop::SifTransferPhase::BeforeCopy,
                srcAddr,
                dstAddr,
                size,
            });
        }

        if (!copyGuestByteRange(rdram, dstAddr, srcAddr, size))
        {
            static uint32_t warnCount = 0;
            if (warnCount < 32u)
            {
                PS2_IF_AGRESSIVE_LOGS({
                    std::cerr << "sceSifGetOtherData copy failed src=0x" << std::hex << srcAddr
                              << " dst=0x" << dstAddr
                              << " size=0x" << size
                              << std::dec << std::endl;
                });
                ++warnCount;
            }
            setReturnS32(ctx, -1);
            return;
        }

        // SifRpcReceiveData_t keeps src/dest/size at offsets 0x10/0x14/0x18.
        if (uint8_t *rd = getMemPtr(rdram, rdAddr))
        {
            std::memcpy(rd + 0x10u, &srcAddr, sizeof(srcAddr));
            std::memcpy(rd + 0x14u, &dstAddr, sizeof(dstAddr));
            std::memcpy(rd + 0x18u, &size, sizeof(size));
        }

        if (runtime)
        {
            PS2IopTransport::notifyTransfer(runtime, rdram, {
                ps2x::iop::SifTransferKind::GetOtherData,
                ps2x::iop::SifTransferPhase::AfterCopy,
                srcAddr,
                dstAddr,
                size,
            });
        }

        setReturnS32(ctx, 0);
    }

    void sceSifGetReg(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t reg = getRegU32(ctx, 4);
        uint32_t value = 0u;
        bool shouldLog = false;
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            auto it = g_sifRegs.find(reg);
            if (it != g_sifRegs.end())
            {
                value = it->second;
            }
            shouldLog = shouldTraceSifReg(reg) && g_sifGetRegLogCount < 128u;
            if (shouldLog)
            {
                ++g_sifGetRegLogCount;
            }
        }
        if (shouldLog)
        {
            PS2_IF_AGRESSIVE_LOGS({
                auto flags = std::cerr.flags();
                std::cerr << "[sceSifGetReg] reg=0x" << std::hex << reg
                          << " value=0x" << value
                          << " pc=0x" << (ctx ? ctx->pc : 0u)
                          << " ra=0x" << (ctx ? getRegU32(ctx, 31) : 0u)
                          << std::dec << std::endl;
                std::cerr.flags(flags);
            });
        }
        setReturnU32(ctx, value);
    }

    void sceSifGetSreg(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t reg = getRegU32(ctx, 4);
        uint32_t value = 0u;
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            auto it = g_sifSregs.find(reg);
            if (it != g_sifSregs.end())
            {
                value = it->second;
            }
        }
        setReturnU32(ctx, value);
    }

    void sceSifInitCmd(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
        g_sifCmdInitialized = true;
        setReturnS32(ctx, 0);
    }

    void sceSifInitIopHeap(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        resetSifHeapState();
        setReturnS32(ctx, 0);
    }

    void sceSifInitRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::SifInitRpc(rdram, ctx, runtime);
    }

    void sceSifIsAliveIop(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 1);
    }

    void sceSifLoadElf(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::sceSifLoadElf(rdram, ctx, runtime);
    }

    void sceSifLoadElfPart(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::sceSifLoadElfPart(rdram, ctx, runtime);
    }

    void sceSifLoadFileReset(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 0);
    }

    void sceSifLoadIopHeap(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 0);
    }

    void sceSifLoadModuleBuffer(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::sceSifLoadModuleBuffer(rdram, ctx, runtime);
    }

    void sceSifRebootIop(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 1);
    }

    void sceSifRegisterRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::SifRegisterRpc(rdram, ctx, runtime);
    }

    void sceSifRemoveCmdHandler(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t cid = getRegU32(ctx, 4);
        std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
        g_sifCmdHandlers.erase(cid);
        setReturnS32(ctx, 0);
    }

    void sceSifRemoveRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::SifRemoveRpc(rdram, ctx, runtime);
    }

    void sceSifRemoveRpcQueue(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::SifRemoveRpcQueue(rdram, ctx, runtime);
    }

    void sceSifResetIop(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 1);
    }

    void sceSifRpcLoop(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 0);
    }

    void sceSifSetCmdBuffer(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t newBuffer = getRegU32(ctx, 4);
        uint32_t prev = 0u;
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            prev = g_sifCmdBuffer;
            g_sifCmdBuffer = newBuffer;
        }
        setReturnU32(ctx, prev);
    }

    void isceSifSetDChain(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        sceSifSetDChain(rdram, ctx, runtime);
    }

    void isceSifSetDma(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        sceSifSetDma(rdram, ctx, runtime);
    }

    void sceSifSetDChain(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        (void)rdram;
        (void)runtime;
        setReturnS32(ctx, 0);
    }

    void sceSifSetDma(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t dmatAddr = getRegU32(ctx, 4);
        const uint32_t count = getRegU32(ctx, 5);

        const uint32_t listAddr = getRegU32(ctx, 4);
        PS2_IF_AGRESSIVE_LOGS({
            std::cerr << "[sceSifSetDma:CALL] pc=0x" << std::hex << ctx->pc
                      << " ra=0x" << getRegU32(ctx, 31)
                      << " list=0x" << listAddr
                      << " count=" << std::dec << count
                      << std::endl;

            for (uint32_t i = 0; i < count; ++i)
            {
                const uint32_t desc = listAddr + i * 16;
                const uint32_t src = READ32(desc + 0);
                const uint32_t dst = READ32(desc + 4);
                const uint32_t size = READ32(desc + 8);
                const uint32_t attr = READ32(desc + 12);

                std::cerr << "[sceSifSetDma:DESC] i=" << i
                          << " src=0x" << std::hex << src
                          << " dst=0x" << dst
                          << " size=0x" << size
                          << " attr=0x" << attr
                          << " pc=0x" << ctx->pc
                          << " ra=0x" << getRegU32(ctx, 31)
                          << std::dec << std::endl;
            }
        });

        if (!dmatAddr || count == 0u || count > 32u)
        {
            setReturnS32(ctx, 0);
            return;
        }

        std::array<Ps2SifDmaTransfer, 32u> pending{};
        uint32_t pendingCount = 0u;
        bool ok = true;
        for (uint32_t i = 0; i < count; ++i)
        {
            const uint32_t entryAddr = dmatAddr + (i * static_cast<uint32_t>(sizeof(Ps2SifDmaTransfer)));
            const uint8_t *entry = getConstMemPtr(rdram, entryAddr);
            if (!entry)
            {
                ok = false;
                break;
            }

            Ps2SifDmaTransfer xfer{};
            std::memcpy(&xfer, entry, sizeof(xfer));
            if (xfer.size <= 0)
            {
                continue;
            }

            const uint32_t sizeBytes = static_cast<uint32_t>(xfer.size);
            if (sizeBytes > PS2_RAM_SIZE)
            {
                ok = false;
                break;
            }
            if (!canCopyGuestByteRange(rdram, xfer.dest, xfer.src, sizeBytes))
            {
                ok = false;
                break;
            }

            pending[pendingCount++] = xfer;
        }

        if (ok)
        {
            for (uint32_t i = 0; i < pendingCount; ++i)
            {
                const Ps2SifDmaTransfer &xfer = pending[i];
                if (runtime)
                {
                    PS2IopTransport::notifyTransfer(runtime, rdram, {
                        ps2x::iop::SifTransferKind::SetDma,
                        ps2x::iop::SifTransferPhase::BeforeCopy,
                        xfer.src,
                        xfer.dest,
                        static_cast<uint32_t>(xfer.size),
                    });
                }
                // The destination is in the I/O processor's memory. If that is emulated, copying here would
                // overwrite the game's own memory at the same address.
                if (!(runtime && runtime->ownsIopMemory()) &&
                    !copyGuestByteRange(rdram, xfer.dest, xfer.src, static_cast<uint32_t>(xfer.size)))
                {
                    ok = false;
                    break;
                }
                if (runtime)
                {
                    PS2IopTransport::notifyTransfer(runtime, rdram, {
                        ps2x::iop::SifTransferKind::SetDma,
                        ps2x::iop::SifTransferPhase::AfterCopy,
                        xfer.src,
                        xfer.dest,
                        static_cast<uint32_t>(xfer.size),
                    });
                }
            }
        }

        if (!ok)
        {
            static uint32_t warnCount = 0;
            if (warnCount < 32u)
            {
                PS2_IF_AGRESSIVE_LOGS({
                    std::cerr << "sceSifSetDma failed dmat=0x" << std::hex << dmatAddr
                              << " count=0x" << count
                              << std::dec << std::endl;
                });
                ++warnCount;
            }
            setReturnS32(ctx, 0);
            return;
        }

        ps2_syscalls::dispatchDmacHandlersForCause(rdram, runtime, 5u);

        setReturnS32(ctx, static_cast<int32_t>(allocateSifDmaTransferId()));
        // â›” Do NOT drain acks here. This looks like the natural site (the acks are produced by
        // this very syscall) and it is exactly the site that exhausted the EE invocation stack
        // twice -- see the pacing note in deliverPendingEeSifCmdAcks. Delivery happens
        // some microseconds later, by a timed event (EeEventType::Dmac in EeScheduler.cpp), and on the VBlank tick.
    }

    void sceSifSetIopAddr(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnU32(ctx, getRegU32(ctx, 5));
    }

    void sceSifSetReg(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t reg = getRegU32(ctx, 4);
        const uint32_t value = getRegU32(ctx, 5);
        uint32_t prev = 0u;
        bool shouldLog = false;
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            auto it = g_sifRegs.find(reg);
            if (it != g_sifRegs.end())
            {
                prev = it->second;
            }
            g_sifRegs[reg] = value;
            if (reg == kSifRegBootStatus)
            {
                // Keep ONLY the IOP-synced bit latched. Deliberately narrower than
                // giving the whole register set-bit (|=) semantics: the guest may
                // legitimately need to clear other SMFLAG bits, and this bit is one
                // the emulated IOP owns and never retracts.
                g_sifRegs[reg] |= kSifIopSyncedMask;
            }
            shouldLog = shouldTraceSifReg(reg) && g_sifSetRegLogCount < 128u;
            if (shouldLog)
            {
                ++g_sifSetRegLogCount;
            }
        }
        if (shouldLog)
        {
            PS2_IF_AGRESSIVE_LOGS({
                auto flags = std::cerr.flags();
                std::cerr << "[sceSifSetReg] reg=0x" << std::hex << reg
                          << " prev=0x" << prev
                          << " value=0x" << value
                          << " pc=0x" << (ctx ? ctx->pc : 0u)
                          << " ra=0x" << (ctx ? getRegU32(ctx, 31) : 0u)
                          << std::dec << std::endl;
                std::cerr.flags(flags);
            });
        }
        setReturnU32(ctx, prev);
    }

    void sceSifSetRpcQueue(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        ps2_syscalls::SifSetRpcQueue(rdram, ctx, runtime);
    }

    void sceSifSetSreg(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t reg = getRegU32(ctx, 4);
        const uint32_t value = getRegU32(ctx, 5);
        uint32_t prev = 0u;
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            auto it = g_sifSregs.find(reg);
            if (it != g_sifSregs.end())
            {
                prev = it->second;
            }
            g_sifSregs[reg] = value;
        }
        setReturnU32(ctx, prev);
    }

    void sceSifSetSysCmdBuffer(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t newBuffer = getRegU32(ctx, 4);
        uint32_t prev = 0u;
        {
            std::lock_guard<std::mutex> lock(g_sifCmdStateMutex);
            prev = g_sifSysCmdBuffer;
            g_sifSysCmdBuffer = newBuffer;
        }
        setReturnU32(ctx, prev);
    }

    void sceSifStopDma(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 0);
    }

    void sceSifSyncIop(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 1);
    }

    void sceSifWriteBackDCache(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        setReturnS32(ctx, 0);
    }
}

// ---- save states ----
namespace ps2_stubs
{
static void saveStateHere(SaveIo &io)
{
    std::lock_guard<std::mutex> a(g_sifCmdStateMutex); std::lock_guard<std::mutex> b(g_sifHeapMutex);
    io.pod(g_nextSifDmaTransferId); io.map(g_sifRegs); io.map(g_sifSregs); io.map(g_sifCmdHandlers); io.map(g_sifCmdHandlerGp); io.map(g_sifHeapAllocations);
    io.block(g_sifHeapStorage.data(), g_sifHeapStorage.size()); io.pods(g_sifCmdBuffer, g_sifSysCmdBuffer, g_sifCmdInitialized); io.list(g_pendingSifAcks);
}
static void saveStateResetHere() { g_sifAckInFlight.store(0u); g_sifAckStallTicks.store(0u); }
static bool saveStateIdleHere() { return g_sifAckInFlight.load() == 0u; }
}
void saveStateSif(SaveIo &io) { ps2_stubs::saveStateHere(io); }
bool saveStateSifIdle() { return ps2_stubs::saveStateIdleHere(); }
void saveStateSifReset() { ps2_stubs::saveStateResetHere(); }
