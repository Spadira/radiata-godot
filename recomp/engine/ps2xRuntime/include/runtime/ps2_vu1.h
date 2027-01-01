#ifndef PS2_VU1_H
#define PS2_VU1_H

#include <array>
#include <memory>
#include <vector>
#include <cstdint>

class GS;
class PS2Memory;

struct VU1State
{
    float vf[32][4];
    int32_t vi[16];
    float acc[4];
    float q;
    float p;
    float i;
    uint32_t r;
    uint32_t pc;
    uint32_t mac;
    uint32_t clip;
    uint32_t status;
    uint64_t cycles;
    bool ebit;
    bool haltAfterDelaySlot;
    bool dBitEnabled;
    bool tBitEnabled;
    bool stoppedByD;
    bool stoppedByT;
    uint32_t top;  // VIF TOP visible to XTOP
    uint32_t itop; // VIF ITOP visible to XITOP

    bool branchPending;
    uint32_t branchTarget;
    uint32_t branchDelay;
};

class VU1Interpreter
{
public:
    enum class Unit : uint8_t
    {
        VU0,
        VU1
    };

    explicit VU1Interpreter(Unit unit = Unit::VU1);

    void reset();

    void execute(uint8_t *vuCode, uint32_t codeSize,
                 uint8_t *vuData, uint32_t dataSize,
                 GS &gs, PS2Memory *memory = nullptr,
                 uint32_t startPC = 0, uint32_t top = 0, uint32_t itop = 0,
                 uint32_t maxCycles = 65536);

    void resume(uint8_t *vuCode, uint32_t codeSize,
                uint8_t *vuData, uint32_t dataSize,
                GS &gs, PS2Memory *memory = nullptr,
                uint32_t top = 0, uint32_t itop = 0, uint32_t maxCycles = 65536);

    VU1State &state() { return m_state; }
    const VU1State &state() const { return m_state; }

private:
    enum Pipeline : uint8_t
    {
        PipelineNone = 0,
        PipelineFmac,
        PipelineLsu,
        PipelineFdiv,
        PipelineEfu,
        PipelineIalu,
        PipelineBranch,
        PipelineXgkick
    };

    struct VfAccess
    {
        uint8_t reg = 0;
        uint8_t lanes = 0;
    };

    struct InstructionUsage
    {
        std::array<VfAccess, 2> vfRead{};
        VfAccess vfWrite{};
        uint8_t vfReadCount = 0;
        uint16_t viRead = 0;
        uint16_t viWrite = 0;
        uint8_t accRead = 0;
        uint8_t accWrite = 0;
        uint8_t latency = 0;
        uint8_t vfLatency = 0;
        uint8_t viLatency = 0;
        Pipeline pipeline = PipelineNone;
        bool waitQ = false;
        bool waitP = false;
        bool readsClip = false;
        bool writesClip = false;
        bool delaysNextBranchRead = false;
        bool reserved = false;
    };

    struct DecodedInstructionPair
    {
        uint32_t lower = 0;
        uint32_t upper = 0;
        InstructionUsage lowerUsage{};
        InstructionUsage upperUsage{};
        bool iBit = false;
        bool eBit = false;
        bool mBit = false;
        bool dBit = false;
        bool tBit = false;
        uint8_t upperVfShadowReg = 0;
        uint8_t suppressedLowerVf = 0;
        // 12.2771: 27% of executed pairs have a NOP upper (12.2762: X2FF = 1,064,658 of
        // 4,000,000). execUpper is called unconditionally and runs its whole prologue and two
        // switch levels to reach "case 0x2F: return;". Constant-fold it at decode time.
        bool upperNop = false;
        // 12.2779: is this pair emitted by vu1gen.py? Coverage is purely opcode-based, so the
        // generator's predicate is evaluated once at decode time. Without it the 452-case switch
        // was consulted on all 2,034 pairs and returned false for 1,582 of them (12.2778).
        bool recompCovered = false;
    };

    struct FlagPipelineEntry
    {
        uint64_t readyCycle = 0;
        uint64_t issueCycle = 0;
        uint32_t mac = 0;
        uint32_t status = 0;
        uint32_t extraSticky = 0;
        uint32_t clip = 0;
        bool valid = false;
        bool writesMac = false;
        bool writesStatus = false;
        bool writesSticky = false;
        bool writesClip = false;
    };

    struct ScalarPipelineEntry
    {
        uint64_t readyCycle = 0;
        float value = 0.0f;
        uint32_t statusDi = 0;
        bool valid = false;
    };

    struct PendingStore
    {
        uint64_t readyCycle = 0;
        uint32_t address = 0;
        std::array<uint32_t, 4> words{};
        uint8_t laneMask = 0;
        bool valid = false;
    };

    struct PendingVfWrite
    {
        uint64_t readyCycle = 0;
        uint64_t sequence = 0;
        std::array<float, 4> value{};
        uint8_t reg = 0;
        uint8_t laneMask = 0;
        bool valid = false;
    };

    struct PendingViWrite
    {
        uint64_t readyCycle = 0;
        uint64_t sequence = 0;
        int32_t value = 0;
        uint8_t reg = 0;
        bool valid = false;
    };

    struct PendingAccWrite
    {
        uint64_t readyCycle = 0;
        uint64_t sequence = 0;
        std::array<float, 4> value{};
        uint8_t laneMask = 0;
        bool valid = false;
    };

    struct XgkickPipeline
    {
        static constexpr uint32_t kBufferSize = 0x10000u;
        std::array<uint8_t, kBufferSize> packet{};
        uint32_t sourceAddress = 0;
        uint32_t totalBytes = 0;
        uint32_t copiedBytes = 0;
        uint32_t currentTagEnd = 0;
        uint32_t cycleCredit = 0;
        uint64_t issueCycle = 0;
        bool active = false;
        bool currentTagEop = false;
        void reset()                                            // everything but the 64 KB of packet, which is written before it is read
        { sourceAddress = totalBytes = copiedBytes = currentTagEnd = cycleCredit = 0; issueCycle = 0; active = currentTagEop = false; }
    };

    static constexpr uint32_t kFmacLatency = 4u;
    static constexpr uint32_t kAccForwardLatency = 1u;
    static constexpr uint32_t kMaxFlagEntries = 8u;
    static constexpr uint32_t kMaxPendingStores = 8u;
    static constexpr uint32_t kMaxPendingVfWrites = 16u;
    static constexpr uint32_t kMaxPendingViWrites = 8u;
    static constexpr uint32_t kMaxPendingAccWrites = 8u;
    static constexpr uint32_t kMaxDecodedPairs = 0x4000u / 8u;

    Unit m_unit;
    bool flagFloatHere() const;   // 12.2569: PS2X_VUFLAGFLOAT, VU1 only
    bool skipStickyHere() const;  // 12.2571: PS2X_VUNOSTICKY, VU1 + no STATUS reader
    // ===== PLAN 12.2620: THE VU1 DIFFERENTIAL HARNESS =====
    // 12.2572 settled the METHOD before M3 needed it: a PPM at present N is not a deterministic
    // observable, so the two things being compared must run in ONE process off ONE input state.
    // For the recompiler that means: snapshot everything execution touches, run the interpreter,
    // capture the observables, restore the snapshot, run the recompiled path, compare.
    //
    // The observable is CONTENT, not time: the architectural state, guest data memory, and the
    // GIF packet bytes the program emitted -- which are VU1's actual product.
    struct ExecSnapshot
    {
        VU1State state{};
        std::array<FlagPipelineEntry, kMaxFlagEntries> flagPipeline{};
        uint32_t flagHead{0u};    // 12.2692: FIFO cursors are part of exec state
        uint32_t flagTail{0u};
        ScalarPipelineEntry fdiv{};
        std::array<ScalarPipelineEntry, 2> efu{};
        std::array<PendingStore, kMaxPendingStores> storePipeline{};
        std::array<PendingVfWrite, kMaxPendingVfWrites> vfWritePipeline{};
        std::array<PendingViWrite, kMaxPendingViWrites> viWritePipeline{};
        std::array<PendingAccWrite, kMaxPendingAccWrites> accWritePipeline{};
        XgkickPipeline xgkick{};
        std::array<std::array<uint64_t, 4>, 32> vfReady{};
        std::array<uint64_t, 16> viReady{};
        std::array<uint64_t, 4> accReady{};
        std::array<std::array<uint64_t, 4>, 32> vfLatestWrite{};
        std::array<uint64_t, 16> viLatestWrite{};
        std::array<uint64_t, 4> accLatestWrite{};
        uint64_t cycle = 0, nextWriteSequence = 0, efuResourceReady = 0;
        uint32_t workingClip = 0, currentUpperInstruction = 0;
        int32_t viBranchBackupValue = 0;
        uint8_t viBranchBackupReg = 0;
        bool viBranchBackupValid = false, stopRequested = false;
        bool pendingHaltD = false, pendingHaltT = false;
        std::vector<uint8_t> vuData;   // guest VU data memory, the program's scratch AND output
    };
    void captureExec(ExecSnapshot &snap) const;
    void restoreExec(const ExecSnapshot &snap);
    uint64_t hashObservables() const;   // arch state + data memory, content-addressed

    std::unique_ptr<ExecSnapshot> m_diffSnap, m_diffSnapAfter, m_diffSnapB;   // 12.3220   // lazily allocated; XgkickPipeline is 64 KB
    // Set while the SHADOW arm runs: GIF packets are digested but NOT submitted, so running the
    // program twice does not draw it twice. Without this the harness would be a corruption engine.
    bool m_diffShadow = false;
    uint64_t m_gifDigest = 0;      // FNV-1a over every emitted packet's bytes
    uint64_t m_gifPackets = 0;

    VU1State m_state;
    std::array<DecodedInstructionPair, kMaxDecodedPairs> m_decodedCodeCache{};
    const uint8_t *m_cachedVuCode = nullptr;
    const PS2Memory *m_cachedMemory = nullptr;
    uint32_t m_cachedCodeSize = 0;
    uint64_t m_cachedCodeGeneration = 0;
    // 12.2567: true unless the resident microprogram provably never reads MAC or STATUS.
    bool m_programReadsFlags = true;
    bool m_programReadsStatus = true;   // 12.2571: FSEQ/FSAND/FSOR present?
    bool m_decodedCodeCacheValid = false;

    std::array<FlagPipelineEntry, kMaxFlagEntries> m_flagPipeline{};
    uint32_t m_flagLive = 0u;
    mutable uint64_t m_commitBound = 0ull;   // 12.3162: earliest cycle anything can retire   // 12.3084: DECREMENTAL, unlike 12.3039's recount
    // ===== 12.2692: THE FLAG PIPELINE AS A CYCLE-ORDERED FIFO =====
    // Slots were allocated FIRST-FIT, so slot order != issue order -- which is the entire reason
    // the g_vuord corrective pass exists. There is exactly ONE insertion site and it always uses
    // readyAt(kFmacLatency, 4), a constant latency, so readyCycle is monotonic in issue order.
    // A ring therefore makes ordering correct BY CONSTRUCTION and turns the per-commit 8-slot
    // scan into "is the head ready?".
    uint32_t m_flagHead{0u};
    uint32_t m_flagTail{0u};
    bool     useFlagFifo() const;   // 12.2692
    void     rebuildFlagFifo();     // 12.2692: pack a scanned array into ring order
    FlagPipelineEntry *allocFlagEntry();   // 12.2692: the ONE allocator all four writers use
    // 12.2696: commitReadyPipelines() runs ~2.24x per pair -- once at the loop top and 1.24x inside
    // advanceTo. The loop-top call is redundant unless something was SCHEDULED or the cycle MOVED
    // since the last commit. readyAt() is the single choke point for scheduling (all 14 pipeline
    // readyCycle assignments go through it), so one flag set there and in advanceOneCycle makes the
    // redundancy detectable exactly.
    mutable bool m_commitDirty{true};
    ScalarPipelineEntry m_fdiv{};
    std::array<ScalarPipelineEntry, 2> m_efu{};
    std::array<PendingStore, kMaxPendingStores> m_storePipeline{};
    std::array<PendingVfWrite, kMaxPendingVfWrites> m_vfWritePipeline{};
    std::array<PendingViWrite, kMaxPendingViWrites> m_viWritePipeline{};
    std::array<PendingAccWrite, kMaxPendingAccWrites> m_accWritePipeline{};
    XgkickPipeline m_xgkick{};
    std::array<std::array<uint64_t, 4>, 32> m_vfReady{};
    std::array<uint64_t, 16> m_viReady{};
    std::array<uint64_t, 4> m_accReady{};
    std::array<std::array<uint64_t, 4>, 32> m_vfLatestWrite{};
    std::array<uint64_t, 16> m_viLatestWrite{};
    std::array<uint64_t, 4> m_accLatestWrite{};

    uint64_t m_cycle = 0;
    uint64_t m_nextWriteSequence = 0;
    uint64_t m_efuResourceReady = 0;
    uint32_t m_workingClip = 0;
    uint32_t m_currentUpperInstruction = 0;
    uint8_t m_fmacOp = 0, m_fmacSpecial = 0xFFu, m_fmacFs = 0, m_fmacFt = 0;   // 12.2640
    // 12.2679: live-entry counts. 12.2679 measured store/vi/acc EMPTY at commit 94%/83%/89% of
    // the time, so their scans are almost always wasted. A count needs no rescan to stay
    // tight, which is what sank the watermark (12.2648).
    uint8_t m_storeLive = 0, m_viLive = 0, m_accLive = 0;
    // 12.2801: the vf pipeline is the only one without a live counter, and it is the largest
    // (16 entries vs 8) and the only ungated scan left in commit. Empty ~60% of the time.
    uint8_t m_vfLive = 0;
    // 12.2871: the vf pipeline's 16-slot linear walk is 65.8% of ALL remaining pipeline slot
    // visits (69,964,320 of 106,403,744) and finds ~1.2 live entries per commit across all four
    // pipelines. A 16-bit occupancy mask turns the walk into an iteration over set bits, in the
    // SAME index order, so the committed set and its order are unchanged by construction.
    uint16_t m_vfMask = 0u;
    int32_t m_viBranchBackupValue = 0;
    uint8_t m_viBranchBackupReg = 0;
    bool m_viBranchBackupValid = false;
    uint8_t *m_activeVuData = nullptr;
    uint32_t m_activeVuDataSize = 0;
    GS *m_activeGs = nullptr;
    PS2Memory *m_activeMemory = nullptr;
    bool m_stopRequested = false;
    bool m_pendingHaltD = false;
    bool m_pendingHaltT = false;

    void run(uint8_t *vuCode, uint32_t codeSize,
             uint8_t *vuData, uint32_t dataSize,
             GS &gs, PS2Memory *memory, uint32_t maxCycles);
    // 12.2620: the real interpreter body; run() is the differential wrapper around it.
    // 12.2623: latency-0 shadow arm -- the recompiler's ACTUAL hypothesis (12.2622).
    uint64_t readyAt(uint32_t latency, uint32_t cat) const;
    void recomputePipeMinReady();          // 12.2648
    mutable uint64_t m_pipeMinReady = ~0ull;   // 12.2648: lower bound on any pending readyCycle
    // 12.2635: by-REFERENCE decoded-pair access. The by-value accessor copies a struct holding two
    // InstructionUsage blocks TWICE per pair (return + call-site init). Sizing that before
    // committing to full translation.
    const DecodedInstructionPair &getDecodedPairRef(const uint8_t *vuCode, uint32_t codeSize,
                                                    PS2Memory *memory, uint32_t pc);
    DecodedInstructionPair m_scratchPair{};
    bool runNative(uint8_t *vuData, PS2Memory *memory);         // the translated programs (vunative)
    void runInterpreted(uint8_t *vuCode, uint32_t codeSize,
                        uint8_t *vuData, uint32_t dataSize,
                        GS &gs, PS2Memory *memory, uint32_t maxCycles);
    // 12.3217: generated straight-line window blocks (tools/vu1_blockgen.py).
    bool runGeneratedWindow(uint32_t startPair, uint8_t *vuData, uint32_t dataSize,
                            GS &gs, PS2Memory *memory);
    // 12.3226: one member per emitted window, declared by the generator.
#include "../../src/lib/vu/vu1_blocks_decl.inc"

    InstructionUsage decodeUpperUsage(uint32_t upper) const;
    InstructionUsage decodeLowerUsage(uint32_t lower) const;
    static void addVfRead(InstructionUsage &usage, uint8_t reg, uint8_t lanes);
    static void addVfWrite(InstructionUsage &usage, uint8_t reg, uint8_t lanes);
    static uint8_t vfReadLanes(const InstructionUsage &usage, uint8_t reg);
    DecodedInstructionPair decodeInstructionPair(const uint8_t *vuCode, uint32_t pc) const;
    DecodedInstructionPair getDecodedInstructionPairForPc(const uint8_t *vuCode, uint32_t codeSize, PS2Memory *memory, uint32_t pc);
    void rebuildDecodedCodeCache(const uint8_t *vuCode, uint32_t codeSize, const PS2Memory *memory, uint64_t generation);

    void execUpper(uint32_t instr);
    void execUpperImpl(uint32_t instr);   // 12.3142

    // 12.2778: recompiled upper path. One template instantiation per emitted instruction, so
    // DEST/FD/FS/FT/BC are compile-time constants -- the only remaining source of gain (12.2771).
    enum RecompOp { OP_ADD, OP_MUL, OP_SUB, OP_ADDbc, OP_SUBbc, OP_MADDbc, OP_MULbc };
    template <uint8_t DEST, uint8_t FD, uint8_t FS, uint8_t FT, uint8_t BC, int OP, uint32_t INSTR>
    void fmacT();
    bool execUpperRecomp(uint32_t pc);
    // 12.2790: same as applyFmacDest but WITHOUT the store. The interpreter writes the register,
    // reads it back, restores the old value and queues the new one (12.2789); emitted code has
    // the value in a local already, so it derives flags and queues directly -- no memcpy, no undo.
    bool flagObservableHere() const;
    bool commitSkippable() const;   // 12.3114
    void markPairWritesImpl(const DecodedInstructionPair &decoded);   // 12.3139
    uint64_t calculatePairReadyCycleImpl(const DecodedInstructionPair &decoded) const;   // 12.3149
    void queueVfWriteImpl(uint8_t reg, uint8_t laneMask, const float value[4], uint32_t latency);   // 12.3150
    void queueStoreImpl(uint32_t address, const uint32_t words[4], uint8_t laneMask);   // 12.3152
    void queueViWriteImpl(uint8_t reg, int32_t value, uint32_t latency);   // 12.3152
    void queueAccWriteImpl(uint8_t laneMask, const float value[4], uint32_t latency);   // 12.3152
    void queueFssetImpl(uint16_t immediate);   // 12.3153
    void queueClipImpl(uint32_t clip);   // 12.3153
    void queueFcsetImpl(uint32_t clip);   // 12.3153
    void queueQImpl(float value, uint32_t latency, uint32_t statusDi);   // 12.3153
    void queuePImpl(float value, uint32_t latency);   // 12.3153
    void commitReadyPipelinesImpl();   // 12.3154
    void normalizeFmacResultImpl(float *result, uint8_t dest, uint8_t laneFlags[4]);   // 12.3179
    void applyFmacDestImpl(float *dst, float *result, uint8_t dest);   // 12.3180   // 12.3034: per-instruction flag gate
    void applyFmacDestNS(float *result, uint8_t dest);
    bool execUpperRecompNS(uint32_t pc, float out[4]);
    float *m_nsOut = nullptr;
    void execLower(uint32_t instr, uint8_t *vuData, uint32_t dataSize, GS &gs, PS2Memory *memory, uint32_t upperInstr);
    void execLowerImpl(uint32_t instr, uint8_t *vuData, uint32_t dataSize, GS &gs, PS2Memory *memory, uint32_t upperInstr);   // 12.3142

    void applyDest(float *dst, const float *result, uint8_t dest);
    void applyDestAcc(const float *result, uint8_t dest);
    void applyFmacDest(float *dst, float *result, uint8_t dest);
    void applyFmacDestAcc(float *result, uint8_t dest);
    void normalizeFmacResult(float *result, uint8_t dest, uint8_t laneFlags[4]);
    bool calculateFmacExactResult(uint32_t component, long double &result) const;
    uint8_t normalizeFmacExactResult(float &value, long double exactResult) const;
    uint32_t calculateFmacProductSticky(uint8_t dest) const;
    void updateFmacFlags(const uint8_t laneFlags[4], uint8_t dest, uint32_t extraSticky);
    void queueFsset(uint16_t immediate);
    void queueClip(uint32_t clip);
    void queueFcset(uint32_t clip);
    void queueQ(float value, uint32_t latency, uint32_t statusDi);
    void queueP(float value, uint32_t latency);
    void queueStore(uint32_t address, const uint32_t words[4], uint8_t laneMask);
    void queueVfWrite(uint8_t reg, uint8_t laneMask, const float value[4], uint32_t latency);
    void queueViWrite(uint8_t reg, int32_t value, uint32_t latency);
    void queueAccWrite(uint8_t laneMask, const float value[4], uint32_t latency);
    void startXgkick(uint32_t qwordAddress);

    void resetScheduler();
    void commitReadyPipelines();
    void advanceOneCycle();
    void advanceTo(uint64_t targetCycle);
    void flushPipelines();
    void progressXgkick();
    void finishXgkick();
    uint64_t calculatePairReadyCycle(const DecodedInstructionPair &decoded) const;
    void markPairWrites(const DecodedInstructionPair &decoded);
    bool pipelinesPending() const;

    float normalizeOperand(float value) const;
    float normalizeResult(float value, uint32_t &laneFlags) const;
    uint32_t microAddressMask() const;
    int32_t readBranchVi(uint8_t reg) const;
    void recordViWriteForBranch(uint8_t reg, int32_t oldValue);
    void reportReservedInstruction(bool upper, uint32_t instruction);
    float broadcast(const float *vf, uint8_t bc);
};

#endif
