#include <chrono>
#include <bit>   // 12.2566: countr_zero, to iterate the VI bitmasks by SET BIT
#include "runtime/ps2_vu1.h"
#include "runtime/gs/ps2_gif_arbiter.h"
#include "runtime/gs/gs_frontend.h"
#include "runtime/ps2_memory.h"
#include "ps2_vu1_detail.h"

// S12.2000: furthest VU1 PC actually executed. [clipin] shows the CLIP handler never runs
// although the resident renderer contains 13 CLIP instructions, so the question is whether
// execution ever reaches their addresses at all.
std::atomic<uint32_t> g_vu1MaxPcReached{0u};

#include <algorithm>
#include <vector>
#include <mutex>
#include <cfenv>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <limits>
#include <ps2_log.h>
#include <atomic>

// 12.2569: per-instance gate. Declared before use; defined as a member-aware helper below.
// ===== PLAN 12.2568: DERIVE THE FMAC FLAGS FROM THE FLOAT, NOT FROM A RE-EXECUTION =====
// 12.2567 measured the whole-program gate at exactly zero because the resident renderer contains
// three MAC/STATUS readers in 512 pairs -- three instructions closing the gate on the other 509.
// Deferring the flag computation to those three readers would need the OPERANDS snapshotted, not
// just the results, because calculateFmacExactResult re-reads m_state.vf[fs]/vf[ft]/acc: about 56
// bytes per FMAC. Cheaper, and needing no gate at all:
//
// What the long-double path actually buys over normalizeResult(float) is the Z/S/U/O flag bits in
// ROUNDING-BOUNDARY cases -- an exact result just under FLT_MAX whose float rounds to infinity, or
// an exact result too small to be representable that rounds to zero. In those cases the two
// disagree about which bucket the value is in. Everywhere else they agree bit for bit, because
// both classify the same number.
//
// 12.2569 CORRECTIONS, from a critic: run() sets fesetround(FE_TOWARDZERO) (:2972), and under RTZ
// an overflowing op returns +/-FLT_MAX and NEVER infinity -- so normalizeResult's exponent==0xFF
// branch is UNREACHABLE from here and the O bit is lost for EVERY overflow, not just at a
// rounding boundary. Also, this normalizeResult fallback was DEAD CODE for FMAC before the knob:
// every upper op that reaches applyFmacDest is handled by calculateFmacExactResult, and the ones
// that are not (MAX/MINI/ABS/CLIP) use plain applyDest. What saves this in practice is what the game's fourteen VU1 programs (0 to d) ask for: nearly all readers are FMAND, with
// masks in MAC bits 0-7, i.e. Z and S only. STATUS is read in three programs: 1 and c (meshes cut at the edge) want the sticky sign (FSSET 0, then FSAND 80 hex), a (bodies of shadows)
// the sign (FSAND 2). U and O are never read.
//
// PS2X_VUFLAGFLOAT=1 keeps the flag pipeline fully live -- updateFmacFlags still runs, MAC and
// STATUS are still maintained and the three readers still read them -- and only stops deriving the
// bits from a second, double-precision execution of the instruction. It also stops accumulating
// the product sticky bits, which are the other double-precision re-multiply.
//
// Unlike PS2X_VUFLAGFAST this needs NO program gate: it is a change of how the same bits are
// computed, not a decision to stop computing them.
// ===== PLAN 12.2569: VU0 IS THE SAME CLASS, AND ITS STATUS ESCAPES TO THE EE =====
// 12.2567's comment asserted "VU1Interpreter is instantiated for VU1 only, so nothing outside this
// file observes MAC/STATUS". Both halves are false. `VU1Interpreter m_vu0{Unit::VU0};` sits at
// ps2_runtime.h:629, VCALLMS runs it, and copyVu0StateToContext writes ctx->vu0_status -- which
// RECOMPILED GUEST CODE BRANCHES ON: `(!(ctx->vu0_status & 0x1))` at
// src/runner/func_003292B0_0x3292b0.cpp:3524 and :3584, and three more sites. Bit 0 is Z, and Z is
// the one bit this knob can flip. So the knob is restricted to VU1.
const bool g_vuFlagFloat = [] {
    const char *e = std::getenv("PS2X_VUFLAGFLOAT");
    return e != nullptr && e[0] != '0';
}();

// ===== PLAN 12.2571: SPLIT THE KNOB, KEEP THE HALF THAT IS PROVABLE =====
// 12.2570 settled it with an A/A control: two runs of the SAME configuration produce five
// byte-identical frames, and turning PS2X_VUFLAGFLOAT on changes two of the five. The exact-result
// skip is NOT output-neutral and stays off.
//
// But the knob did two things, and only one of them is implicated. extraSticky feeds STATUS sticky bits 6-9 and NOTHING else, and most of the game's fourteen VU1 programs never read
// STATUS. Three do (1, a and c, see above), so this half is unobservable only program by program; the scan the decode cache rebuild is already doing tells which. So it gets its own gate:
// skip the product-sticky re-multiply exactly when this instance's resident program has no STATUS reader.
// ===== PLAN 12.2572: STOP COMPARING RUNS; COMPARE THE TWO PATHS IN ONE RUN =====
// 12.2570a read an A/A control that passed and called the knob's effect real. The very next A/A,
// same protocol, FAILED -- frames 003 and 004 differed between two runs of the identical
// configuration. So a PPM at present index N is not a deterministic observable: the guest runs on
// its own thread and how far it has progressed by present N varies with host scheduling, which is
// the same effect already recorded as ticks landing on 500, 501 or 502. Comparing frame N of two
// runs compares two different guest states.
//
// The observable has to be content-addressed, not time-addressed. PS2X_VUFLAGDIFF=1 computes BOTH
// flag paths for every FMAC lane in ONE process and counts where they disagree -- deterministic by
// construction, no cross-run comparison, and it answers the actual question (do these paths ever
// differ on this workload?) rather than a proxy for it.
std::atomic<unsigned long long> g_vfdLanes{0ull}, g_vfdFlagDiff{0ull}, g_vfdValDiff{0ull};
std::atomic<unsigned long long> g_vfdBit[4] = {};       // Z, S, U, O
std::atomic<unsigned long long> g_vfdStickyNonZero{0ull}, g_vfdStickyCalls{0ull};
const bool g_vuFlagDiff = [] {
    const char *e = std::getenv("PS2X_VUFLAGDIFF");
    return e != nullptr && e[0] != '0';
}();

const int g_vuNoSticky = [] {
    const char *e = std::getenv("PS2X_VUNOSTICKY");
    return e == nullptr ? 1 : std::atoi(e);
}();

// 12.2567: default OFF. The gate is computed from the microprogram, but the fast path is
// still a behaviour-AFFECTING change if the gate is ever wrong, so it opts in until a run
// has shown identical output with it on.
const bool g_vuFlagFast = [] {
    const char *e = std::getenv("PS2X_VUFLAGFAST");
    return e != nullptr && e[0] != '0';
}();

// 12.3032: the flag-fast gate is WHOLE-PROGRAM (`!m_programReadsFlags`) and 12.2567 found it
// can never engage for VU1 -- readsMacOrStatus=1. But the scan also reports how MANY readers
// there are, and for VU1 it is 5-12 MAC readers in 2048 pairs with ZERO status readers. So
// nearly every FMAC derives flags that no instruction ever observes. 12.2567b proposed the
// per-instruction gate (mark only the last flag-writer reaching a reader) and left it unbuilt
// for want of a size. This knob is the SIZING ARM and it is deliberately unsound: it forces
// the fast path regardless of the program gate. =1 shadow arm only, so the differential says
// how much the flags actually change; =2 always, for timing.
const int g_vuflagdead = [] { const char *e = std::getenv("PS2X_VUFLAGDEAD");
                              return e == nullptr ? 0 : std::atoi(e); }();

// 12.3033: what is the flag derivation actually WORTH? =1 times normalizeFmacResult +
// updateFmacFlags, =2 is the EMPTY-region control (12.3028's rule). Sound either way -- it
// only times, it never changes behaviour, so no program substitution (12.3032).
unsigned long long g_flgNs = 0ull, g_flgN = 0ull;

// 12.3034: THE PER-INSTRUCTION FLAG GATE that 12.2567b proposed and left unbuilt.
// A pair's flag derivation is needed only if a flag READER is reachable from it. Computed as
// exact forward-CFG reachability within K steps: live_0 = isReader, live_{k+1}[p] = live_k[p]
// or live_k[succ(p)] over fallthrough AND branch target. K covers the flag pipeline depth --
// a reader does not see the immediately preceding write, it sees whatever has COMMITTED, so
// the window must be generous. K is a knob and PS2X_VURECOMPDIFF adjudicates it (12.3032:
// deleting flags wholesale moves gif in 5.5% of runs, so this is not free by assumption).
// PER-UNIT indexed: this file has had three shared-global bugs (12.3016/12.3019/12.3024).
bool g_flagLive[2][2048];
bool g_flagLiveValid[2] = {false, false};
// 12.3034c: the fixpoint is O(passes x budget x pairs) and rebuildDecodedCodeCache runs on
// EVERY MPG upload -- 42,000+ per run. Computing it there cost 168.0 ns/instr against a 141.9
// baseline and inflated the small programs to 838-1303 ns/instr. Memoise on the program hash:
// the analysis is a pure function of the code bytes. The same mistake as 12.2236.
// 12.3034d: a SINGLE-entry memo thrashes -- the units alternate between programs across
// 42,748 rebuilds, so every rebuild missed and the small programs paid the whole fixpoint
// (4e7f6d94 went 73 ms -> 493 ms). Content-addressed table instead: the analysis is a pure
// function of the code bytes, so it is computed once per DISTINCT program for the run.
unsigned long long g_flagLiveHash[2] = {0ull, 0ull};
struct FlagSet { unsigned long long hash; bool live[2048]; };
FlagSet g_flagSets[8] = {};
unsigned g_nFlagSets = 0u;
unsigned long long g_flagSetHit = 0ull, g_flagSetMiss = 0ull;
// 12.3036: MEASURED AND REMOVED. 20 dead const-knob checks in the per-pair loop cost
// 6.2 ns/instr = 0.31 ns each (a `volatile` variant read 0.435 -- it forces a reload the
// real const knobs avoid). The loop carries 42 such checks over ~25 knobs => ~13.0
// ns/instr, 57% of the 22.75 ns 'glue' of 12.3035 and 10.4% of VU1 time.
unsigned long long g_flgSkip = 0ull, g_flgKeep = 0ull;
// 12.3038: the capture/undo dance -- execute into m_state, capture the new value, restore the
// old, queue the write with its latency. It is the last big unmeasured term of the 19.4 ns
// 'real work' glue (12.3037) and it is exactly what a compile-time schedule deletes (12.2790).
// =1 times it, =2 is the EMPTY-region control (12.3028's rule).
unsigned long long g_capNs = 0ull, g_capN = 0ull;
// 12.3040: advanceOneCycle is 40.62 ns and now very nearly the ONLY deletable term (12.3039).
// Split it by outcome: a commit that RETIRES something is doing writes a trace emitter must
// also do; a commit that retires NOTHING is pure scan, which a compile-time schedule deletes
// outright. 33.2% retire nothing (12.3030) but their COST was never measured.
// =1 times the body split by outcome, =2 the EMPTY-region control (12.3028's rule).
unsigned long long g_cwNs = 0ull, g_cwN = 0ull, g_cnNs = 0ull, g_cnN = 0ull;
// 12.3084: the O(1) watermark 12.3083 specified. store/vf/vi/acc already gate their sub-walks
// on live counters; what runs unconditionally on an EMPTY commit is the flag walk (8) + fdiv
// (1) + efu (2). 70.3% of walks now commit nothing (the trace path stopped queueing), so gate
// the WHOLE function on 'anything pending'. m_flagLive is maintained DECREMENTALLY -- 12.3039
// failed because it RECOUNTED 8 entries after every walk, which costs what the skip saves.
unsigned long long g_apSkip = 0ull, g_apRun = 0ull;
// 12.3105: 12.3104 showed the phase subtraction does not close, so measure the largest
// unmeasured region DIRECTLY, with its own empty-region control. The region is the post-exec
// write extraction: restore/queue for upper, lower, acc and vi, plus markPairWrites.
// =1 times it, =2 is the control (same two reads, work done outside the timed span).
unsigned long long g_wexNs = 0ull, g_wexN = 0ull;
const int g_vuwex = [] { const char *e = std::getenv("PS2X_VUWEX");
                         return e == nullptr ? 0 : std::atoi(e); }();
// 12.3085: BANKED, DEFAULT 2. 49.2% of commits skipped, 119.4 vs 123.5 ns/instr (-4.1), and
// state=0 gif=0 pkts=0 cycles=0 over 154,001 paired runs. =0 disables, =1 shadow arm only.
// 12.3113: PS2X_VUBOOK=0 restores the pre-12.3106 bookkeeping so the accumulated
// strictly-less-work changes can be A/B'd on ONE binary at n=6 (12.3111's method):
//   (12.3106s readyAt hoist is NOT covered -- un-hoisting needs a duplicated loop, not a branch)
//   12.3112 gated m_pipeMinReady maintenance on the watermark being enabled
//   12.3113 guards the progressXgkick CALL on m_xgkick.active (it returns immediately for
//           15.5M of 15.6M calls, after a scope object and two census branches)
// bit 0 = 12.3113 xgkick guard, bit 1 = 12.3112 pipeMinReady gate, bit 2 = 12.3114 commit guard.
int g_vubook = [] { const char *e = std::getenv("PS2X_VUBOOK");
                          return e == nullptr ? 763 : std::atoi(e); }();   // +512 = 12.3178   // bits 0,1,3,4 on; bit 2 off (12.3114)
const bool g_vuunit = [] { const char *e = std::getenv("PS2X_VUUNIT");
                           return e != nullptr && e[0] != '0'; }();   // 12.3087
unsigned long long g_fpCalls = 0ull, g_fpCycles = 0ull, g_ppCalls = 0ull;
unsigned long long g_jtCalls = 0ull, g_jtCycles = 0ull, g_jtIdleCalls = 0ull, g_jtIdleCycles = 0ull;
unsigned long long g_jtHist[8] = {0ull,0ull,0ull,0ull,0ull,0ull,0ull,0ull};
const int g_vupret = [] { const char *e = std::getenv("PS2X_VUPRET");
                          return e == nullptr ? 0 : std::atoi(e); }();   // 12.3161
unsigned long long g_preNs = 0ull, g_preN = 0ull;
// 12.3207: split the preamble by armed-window membership, as 12.3203 did for the whole pair.
// The block emitter replaces the LOOP BODY of covered pairs (12.3206), so what matters is what
// the preamble still costs INSIDE a window -- outside pairs are not the emitter's to win.
unsigned long long g_preWinNs = 0ull, g_preWinN = 0ull,
                   g_preOutNs = 0ull, g_preOutN = 0ull;
// 12.3213: BISECT THE PREAMBLE. It is 34.9 of the in-window pair's 68.2 ns of non-arithmetic
// overhead and only 3.3 ns of that is accounted for (decode read 1.0, window entry 2.29).
// Close a second timer just before the trace/window block: EARLY = loop top -> there.
const int g_vupre2 = [] { const char *e = std::getenv("PS2X_VUPRE2");
                          return e == nullptr ? 0 : std::atoi(e); }();
// 12.3215: time the LATE preamble DIRECTLY -- open at the window block, close before exec, in ONE
// run with its own control arm. 12.3213 got this term by subtracting two different runs and was
// wrong by 10x (12.3214). Never again: one region, one run, one control.
const int g_vulate = [] { const char *e = std::getenv("PS2X_VULATE");
                          return e == nullptr ? 0 : std::atoi(e); }();
unsigned long long g_ltWinNs = 0ull, g_ltWinN = 0ull,
                   g_ltOutNs = 0ull, g_ltOutN = 0ull;
unsigned long long g_p2WinNs = 0ull, g_p2WinN = 0ull,
                   g_p2OutNs = 0ull, g_p2OutN = 0ull;
const int g_vucmt2 = [] { const char *e = std::getenv("PS2X_VUCMT2");
                          return e == nullptr ? 0 : std::atoi(e); }();   // 12.3154
unsigned long long g_c2Ns = 0ull, g_c2N = 0ull;
const int g_vuflgt = [] { const char *e = std::getenv("PS2X_VUFLGT");
                          return e == nullptr ? 0 : std::atoi(e); }();   // 12.3153
unsigned long long g_fqNs = 0ull, g_fqN = 0ull;
const int g_vuafdt = [] { const char *e = std::getenv("PS2X_VUAFDT");
                          return e == nullptr ? 0 : std::atoi(e); }();   // 12.3180
unsigned long long g_afdNs = 0ull, g_afdN = 0ull;
const int g_vunfrt = [] { const char *e = std::getenv("PS2X_VUNFRT");
                          return e == nullptr ? 0 : std::atoi(e); }();   // 12.3179
unsigned long long g_nfrNs = 0ull, g_nfrN = 0ull;
const int g_vuwbt = [] { const char *e = std::getenv("PS2X_VUWBT");
                         return e == nullptr ? 0 : std::atoi(e); }();   // 12.3150
unsigned long long g_wbNs = 0ull, g_wbN = 0ull;
const int g_vujumpc = [] { const char *e = std::getenv("PS2X_VUJUMPC");
                           return e == nullptr ? 0 : std::atoi(e); }();
int g_vuanypend = [] { const char *e = std::getenv("PS2X_VUANYPEND");
                             return e == nullptr ? 2 : std::atoi(e); }();
// 12.3041: progressXgkick opens with `XgkScope xgkT_{g_vuvurate}` -- TWO clock reads on every
// one of 23.4M calls, enabled by PS2X_VURATE. But VURATE also gates [vuprog], the instrument
// every ns/instr figure in this session was read from, so the probe could not be switched off
// without losing the measurement. Decoupled: XGKTIME defaults to VURATE's value, =0 disables
// the xgkick timing while leaving [vuprog] intact. Three XgkScope sites, all three changed.
const int g_xgktime = [] { const char *e = std::getenv("PS2X_XGKTIME");
                           return e == nullptr ? -1 : std::atoi(e); }();
// 12.3044: THE BUILD SPEC OF 12.3042, IMPLEMENTED. The commit walk is driven by the CYCLE
// LOOP, so the only way to delete it is to stop calling it. Inside the trace window, do the
// per-pair cycle tick INLINE -- ++m_cycle and nothing else -- and defer a single
// commitReadyPipelines to trace exit. 11 pairs become 1 walk instead of 11.
// =1 shadow arm (the differential adjudicates), =2 always. PS2X_VUTRACEBAT.
bool g_traceDeferred = false;
unsigned long long g_traceBatches = 0ull, g_traceSkippedWalks = 0ull;
// 12.3045: extended from ONE trace to the TEN hot run-starts of 12.3025, which carry 58.8% of
// this program's executed pairs. Each window runs from a hot start to its first branch (the
// distances are static facts about vuprog_03_4447590A03F58E1A_16384.bin, verified by hashing
// the file). A bitmap, not ten range tests, because this is read once per pair.
// PS2X_VUTRACEN caps how many windows are armed, so coverage can be swept 1..10.
bool g_traceWin[2048];
bool g_traceDrop[2048];   // 12.3166: regions excluded for WAITQ/FDIV
bool g_traceQ[2048];   // 12.3170: pairs that must take the EXACT hazard query
// 12.3171 BANKED: mark WAITQ/FDIV pairs for the exact query instead of dropping their
// whole region. Differential cycles=0 over 154,001 paired runs; work preserved to 0.02%.
const int g_vuqinwin = [] { const char *e = std::getenv("PS2X_VUQINWIN");
                            return e == nullptr ? 1 : std::atoi(e); }();
unsigned long long g_dropExec = 0ull;
// 12.3048: THE COMPILE-TIME STALL SCHEDULE. The fast path skips calculatePairReadyCycle, so
// any intra-trace RAW under latency 4 loses a stall the authoritative arm takes. Static
// analysis of vuprog_03_4447590A03F58E1A_16384.bin finds exactly two across the ten traces:
// pair 43 (trace 37) and pair 55 (trace 50), both reading a value written 3 pairs back, so
// both need 4 - 3 = 1 extra cycle. This is the whole of "resolve the write schedule at
// compile time" for these traces -- two integers.
unsigned char g_traceStall[2048];
// 12.3055: three hypotheses for the cycle drift were refuted by an invariant count (12.3054).
// Stop guessing: count cycles consumed PER ARM PER PAIR inside armed regions. The differential
// already runs both arms, and the fast path is shadow-only at VUTRACEBAT=1, so the difference
// localises the drift to a pair instead of eliminating one candidate per run.
unsigned long long g_tcCyc[2][2048] = {};
unsigned long long g_tcN[2][2048] = {};
uint64_t g_pairC0 = 0ull;
// 12.3056: calculatePairReadyCycle reads m_vfReady/m_viReady/m_accReady -- TIMESTAMPS, not
// pipeline occupancy. PS2X_VUFASTVF=2 is banked, so vf writes publish directly and never enter
// the pipeline: m_vfLive reads 0 (my quiescence test passes) while m_vfReady still holds a
// FUTURE cycle. That is the entry stall 12.3055 measured at pair 37 (auth 1.889 vs 1.007).
// Fix: do the ready query ONCE, on the trace's first pair, and skip it for the rest.
// 12.3059: the entry query must cover the LATENCY WINDOW, not just the first pair. Pairs 38
// and 39 still drift +0.110 -- a FRACTIONAL stall, so it is data-dependent: their operands
// can also be pending from before the trace, and the trace is entered from several
// predecessors. Query for the first kFmacLatency pairs; after that the trace's own writes
// dominate and the static schedule covers them.
unsigned g_traceEntryLeft = 0u;
// 12.3065: the saving is (trace length - Q), so a region shorter than the entry query is pure
// cost (12.3064: program-wide regions mean 4.3 pairs and the wide arm was worth 0.5 ns).
// Arm only regions of at least this many pairs. 0 = no filter.
// 12.3068: the axis is EXECUTED PAIRS PER ARMED PAIR (12.3066), so extend the selection rule
// that won rather than a different one: arm regions containing one of the top-N hot
// run-starts. Measured shares for 4447590a: top-10 66.4%, top-20 82.1%, top-30 90.4%.
// PS2X_VUTRACEHOT=N selects how many; 0 = fall back to length/coverage arming.
// 12.3072: TRIED AND REVERTED. 21.4% of executed lower slots are the canonical no-ops
// (0x00000000 / 0x8000033C) and skipping them at the CALL SITE is byte- and cycle-exact --
// and worth nothing (125.9 vs 125.3). execLower ALREADY early-outs on exactly those two
// encodings on its second line (ps2_vu1_lower.cpp:87), so the skip only hoisted a check the
// callee had already made. execLower's 16.46 ns is spent on the 78.6% that are real.
const int g_vutracesuf = [] { const char *e = std::getenv("PS2X_VUTRACESUF");
                              return e == nullptr ? 0 : std::atoi(e); }();
const int g_vutracehot = [] { const char *e = std::getenv("PS2X_VUTRACEHOT");
                              return e == nullptr ? 0 : std::atoi(e); }();
// 12.3171 BANKED: minimum window length 4. 12.3164 measured MINLEN 10/6/4 all safe and
// MINLEN=0 inflating VU1 work 13.8x -- windows of 1-3 pairs break the deferred advance.
// 12.3204: NOT const -- sel 13 flips it per A/B arm. 12.3164's 13.8x was measured BEFORE
// Q-in-window existed; with QINWIN the differential at MINLEN=2 is clean (12.3204).
int g_vutraceminlen = [] { const char *e = std::getenv("PS2X_VUTRACEMINLEN");
                           return e == nullptr ? 4 : std::atoi(e); }();
// 12.3212: dump the armed-window inventory once, for the block emitter's generator.
const bool g_vuwindump = [] { const char *e = std::getenv("PS2X_VUWINDUMP");
                              return e != nullptr && e[0] != '0'; }();
// 12.3214: BLOCK-LITE. 12.3213 measured the per-pair window DECISION at 23.29 ns -- the largest
// single item in an in-window pair, worth 0.81 ms/present. An emitted block would know its window
// at compile time; this gets the same term without a generator by deciding ONCE per window entry
// and counting down. g_traceRunLen[q] = pairs remaining in q's window AFTER q.
unsigned short g_traceRunLen[2048] = {};
unsigned g_traceRunLeft = 0u;
int g_vublk2 = [] { const char *e = std::getenv("PS2X_VUBLK2");
                    return e == nullptr ? 1 : std::atoi(e); }();
unsigned long long g_blkFast = 0ull, g_blkSlow = 0ull;
// 12.3216: BLOCK-LITE II. 12.3215 measured 20.86 ns/pair still in the late region with block-lite
// on. Two items there are pure per-pair recomputation of invariants: traceFast() is evaluated FIVE
// times per pair, each reloading g_inTrace and g_vutracebat; and the stall test does two array
// loads plus a knob test when one precomputed byte answers it.
unsigned char g_traceStallAny[2048] = {};
int g_vublk3 = [] { const char *e = std::getenv("PS2X_VUBLK3");
                    return e == nullptr ? 1 : std::atoi(e); }();
// 12.3217: GENERATED WINDOW BLOCKS. =1 authoritative arm only, so VURECOMPDIFF compares the
// generated code against the interpreter running in the shadow arm; =2 both arms (production).
// Default OFF -- nothing generated runs until the differential says cycles=0.
int g_vublockgen = [] { const char *e = std::getenv("PS2X_VUBLOCKGEN");
                        return e == nullptr ? 0 : std::atoi(e); }();
unsigned short g_pairToWin[2048];
unsigned long long g_genRuns = 0ull, g_genPairs = 0ull, g_genMiss = 0ull;
// 12.3220: which generated windows ran during the CURRENT invocation, for the localiser.
char g_genTrail[256] = "(none)";
unsigned g_genTrailLen = 0u;
unsigned long long g_vrdLoc = 0ull;
// 12.3221: does the block's own cycle delta match the pairs it ran?
unsigned long long g_genPairsRun = 0ull, g_genCycMismatch = 0ull, g_genCycOk = 0ull;
// 12.3221: pairs executed in the CURRENT invocation, per arm. If arm B runs more PAIRS the block
// is skipping one; if the pair counts match but the cycles do not, a pair stalls in B and not in A.
unsigned long long g_invPairs = 0ull, g_invPairsA = 0ull;
// 12.3222: the pc TRACE, per arm. 12.3221 proved arm A runs one fewer PAIR; this records which
// pairs each arm ran so the first divergent position names the skipped pc outright.
unsigned short g_trc[2][8192];
unsigned g_trcN[2] = {0u, 0u};
int g_trcArm = 0;
bool g_trcOn = false;
// 12.3221: skip generation at specific entry pairs, e.g. PS2X_VUBLOCKSKIP=251,259 -- every one
// of the twelve localiser reports named exactly those two and no others.
unsigned char g_genSkip[2048] = {};
const bool g_genSkipOn = [] {
    const char *e = std::getenv("PS2X_VUBLOCKSKIP");
    if (e == nullptr || e[0] == 0) return false;
    unsigned v = 0u; bool any = false;
    for (const char *c = e; ; ++c)
    {   if (*c >= '0' && *c <= '9') { v = v * 10u + (unsigned)(*c - '0'); any = true; }
        else { if (any && v < 2048u) g_genSkip[v] = 1u; v = 0u; any = false;
               if (*c == 0) break; } }
    return true; }();
const bool g_vutracestrict = [] { const char *e = std::getenv("PS2X_VUTRACESTRICT");
                                  return e == nullptr ? false : (e[0] != '0'); }();
// 12.3171 BANKED: auto-enumerated windows. With MINLEN=4 and Q handled in-window this
// reaches 80.9% of executed pairs against the hand-picked table's 44.3% (12.3170).
const bool g_vutracewide = [] { const char *e = std::getenv("PS2X_VUTRACEWIDE");
                                return e == nullptr ? true : (e[0] != '0'); }();
const int g_vutraceq = [] { const char *e = std::getenv("PS2X_VUTRACEQ");
                            return e == nullptr ? 4 : std::atoi(e); }();
const bool g_vutracecyc = [] { const char *e = std::getenv("PS2X_VUTRACECYC");
                               return e != nullptr && e[0] != '0'; }();
// 12.3055b: the stall schedule ADDS cycles. If the authoritative arm does not stall there --
// its write landed through the normal pipeline with its own timing -- then the schedule is
// creating drift rather than removing it. =0 disables it, to test exactly that.
const bool g_vutracestall = [] { const char *e = std::getenv("PS2X_VUTRACESTALL");
                                 return e == nullptr ? true : (e[0] != '0'); }();
bool g_traceWinBuilt = false;
// 12.3046b: the fast path skips calculatePairReadyCycle, so it is only sound when NOTHING is
// pending -- an entry queued BEFORE the trace would neither stall us nor commit (the walk is
// deferred), and we would read a stale operand. 12.2870 measured <=4 live pipeline writes at
// run boundaries, so this is a real case. Arm the fast path only on a QUIESCENT entry.
bool g_traceArmed = false;
// 12.3080: the quiescence gate (12.3046b) tests PIPELINE OCCUPANCY, and 12.3056 showed that is
// the wrong test -- calculatePairReadyCycle reads m_vfReady TIMESTAMPS, and VUFASTVF publishes
// vf writes directly so an empty pipeline can still owe a stall. The entry query now handles
// exactly that. If the gate is redundant, dropping it raises armed entries from ~50% to 100%.
// =1 keeps it (default), =0 drops it.
// 12.3081: BANKED OFF, DEFAULT false. The gate cost 2.2 ns/instr for nothing: with it,
// 124.5 ns/instr; without, 122.3; OFF 127.5 -- so the win goes 3.0 -> 5.2 ns, and the
// differential stays state=0 gif=0 pkts=0 cycles=0 over 154,001 runs. Set =1 to restore it.
const bool g_vutracequiet = [] { const char *e = std::getenv("PS2X_VUTRACEQUIET");
                                 return e == nullptr ? false : (e[0] != '0'); }();
unsigned long long g_traceEntryOk = 0ull, g_traceEntryBusy = 0ull;
uint32_t g_traceExpPc = 0xFFFFFFFFu;
const int g_vutracen = [] { const char *e = std::getenv("PS2X_VUTRACEN");
                            return e == nullptr ? 10 : std::atoi(e); }();
void buildTraceWindows(const bool *fdivPair)
{
    // start pair, pairs to its first branch (12.3025)
    // 12.3047: ORDERED so the two traces carrying an intra-trace RAW stall are LAST.
    // Static analysis of the image finds exactly two: trace 37 (pair 43 reads a value written
    // 3 pairs back, latency 4) and trace 50 (pair 55, same shape). The other eight have NO
    // intra-trace stall at all, so the fast path -- which skips calculatePairReadyCycle --
    // cannot diverge on them. PS2X_VUTRACEN=8 arms only those eight.
    static const unsigned short kWin[10][2] = {
        {  21, 14}, {1496,  7}, { 368,  9}, { 325, 13}, { 247,  5},
        { 306,  6}, { 220, 16}, { 350,  2},          /* clean: 8 */
        {  37, 11}, {  50, 14} };                    /* stall-bearing */
    for (uint32_t i = 0; i < 2048u; ++i) g_traceWin[i] = false;
    for (uint32_t i = 0; i < 2048u; ++i) g_traceQ[i] = false;   // 12.3170
    const int nw = (g_vutracen < 0) ? 0 : (g_vutracen > 10 ? 10 : g_vutracen);
    unsigned dropped = 0u;
    for (int w = 0; w < nw; ++w)
    {
        // 12.3049: EXCLUDE any window containing an FDIV-pipeline op. DIV/SQRT/RSQRT have
        // latency 7-13 and WAITQ is an explicit wait on Q -- the fast path skips
        // calculatePairReadyCycle, so WAITQ would not wait and m_state.q would be read stale.
        // This is what made trace 50 diverge (6,397 runs) while the other nine were exact.
        bool hasFdiv = false;
        for (unsigned k = 0; k < kWin[w][1] && !hasFdiv; ++k)
        {   const unsigned idx = kWin[w][0] + k;
            if (idx >= 2048u) break;
            if (fdivPair[idx]) hasFdiv = true; }
        if (hasFdiv) { ++dropped; continue; }
        for (unsigned k = 0; k < kWin[w][1]; ++k)
        { const unsigned idx = kWin[w][0] + k; if (idx < 2048u) g_traceWin[idx] = true; }
    }
    for (uint32_t i = 0; i < 2048u; ++i) g_traceStall[i] = 0u;   // 12.3048
    g_traceStall[43] = 1u;   // trace 37: pair 43 reads a value written at pair 40
    g_traceStall[55] = 1u;   // trace 50: pair 55, same shape
    unsigned c = 0u; for (uint32_t i = 0; i < 2048u; ++i) if (g_traceWin[i]) ++c;
    g_traceWinBuilt = true;
    std::fprintf(stderr, "[vutracewin] %d windows requested, %u dropped for WAITQ, %u distinct pairs armed%c",
                 nw, dropped, c, 10);
}
// 12.3050: BANKED, DEFAULT 2. 12.3049 measured 125.1 vs 134.5 ns/instr (-9.4, 7.0% of VU1)
// with state=0 gif=0 pkts=0 over 154,001 paired runs and the hash set intact. `cycles` differs
// (35,025) and is advisory per 12.2891 -- m_cycle is private, budget truncation fires 0 of
// 105,079, and the identical gif/pkts columns show it reaches nothing observable.
// =0 disables, =1 shadow arm only when re-adjudicating.
int g_vutracebat = [] { const char *e = std::getenv("PS2X_VUTRACEBAT");
                              return e == nullptr ? 2 : std::atoi(e); }();

// 12.3042: TRIED AND REVERTED. Letting the trace's writes stand directly -- no undo, no queue
// insert -- was byte- AND cycle-exact (all four differential columns zero, 154,001 runs) and
// 3.0 ns/instr SLOWER. commitReadyPipelines calls were UNCHANGED (23.28M vs 23.39M); only
// their emptiness rose, 33.2% -> 54.1%. The walk is driven by the CYCLE LOOP, not by pipeline
// contents, so removing writes cannot remove it. An emitter must delete the CALLS.
const int g_vucmtt = [] { const char *e = std::getenv("PS2X_VUCMTT");
                          return e == nullptr ? 0 : std::atoi(e); }();
// 12.3039: TRIED AND REVERTED. store/vf/vi/acc each gate their commit walk on a live-counter;
// the flag pipeline has none, and since the flag gate banked (12.3034) it is nearly always
// empty -- so gating it looked like the same free win. It is not: the flag walk is 8 entries
// of `!valid` checks, already cheap, and an exact recount after each walk costs what the walk
// saved. Measured 126.4 vs 125.5 ns/instr. The differential was perfectly clean (all four
// columns zero) -- it was correct and worthless.
const int g_vucap = [] { const char *e = std::getenv("PS2X_VUCAP");
                         return e == nullptr ? 0 : std::atoi(e); }();
// 12.3035: BANKED, DEFAULT 2. 12.3034 measured -16.4 ns/instr (141.9 -> 125.5, -11.6% of VU1)
// with gif=0 pkts=0 over 154,001 paired runs and the hash set intact. Set to 0 to disable,
// 1 for the shadow arm only when re-adjudicating.
int g_vuflaggate = [] { const char *e = std::getenv("PS2X_VUFLAGGATE");
                              return e == nullptr ? 2 : std::atoi(e); }();
// 12.3035: BANKED, DEFAULT 8 = kMaxFlagEntries. The budget is FLAG-WRITERS of slack, and 8 is
// the pipeline depth -- the exact number of entries that can be in flight, so a reader can
// observe at most 8 writers back. A pair-distance window is NOT equivalent (12.3034).
const int g_vuflagk = [] { const char *e = std::getenv("PS2X_VUFLAGK");
                           return e == nullptr ? 8 : std::atoi(e); }();
const int g_vuflagt = [] { const char *e = std::getenv("PS2X_VUFLAGT");
                           return e == nullptr ? 0 : std::atoi(e); }();

// ===== PLAN 12.2566: MAGIC STATICS OFF THE PER-PAIR PATH =====
// Each function-local `static const` costs a thread-safe-initialisation guard on EVERY
// call: on MSVC a TLS _Init_thread_epoch load, an indexed load and a compare against a
// global -- a three-deep dependency chain, ~5 instructions with poor ILP. The VU1 pair
// loop paid roughly two dozen of them per instruction pair, every one of them gating a
// diagnostic that is off in every real run. 12.2529 already had to move three of these
// out of the texel loop for the same reason. Namespace-scope dynamic initialisation runs
// once before main and costs a plain load afterwards. Values and semantics unchanged.

int ps2xVuSimdNormMode();   // 12.2938: defined in ps2_vu1_upper.cpp, at GLOBAL
                            // scope -- an `extern` inside the anonymous namespace
                            // mangles into it and does not link (12.2938).
bool g_vuvurate = []() {   // 12.3145: mutable so the interleaved A/B can price the instrument
    const char *e = std::getenv("PS2X_VURATE");
    return e != nullptr && e[0] != '0';
}();
// ===== PLAN 12.2620: THE VU1 RECOMPILER DIFFERENTIAL =====
// PS2X_VURECOMPDIFF=1 runs BOTH paths off one snapshot in one process and compares content.
// PS2X_VURECOMPFAULT=1 corrupts the shadow's OUTPUT   -> proves the comparator can see a difference
// PS2X_VURECOMPFAULT=2 corrupts the shadow's INPUT    -> proves restore+execute+hash is a live chain
// A harness that reports "0 differences" is indistinguishable from one that compares nothing, and
// this file has shipped that mistake before (12.2586's dead probe, 12.2595's dead [glframe]).
const bool g_vudump = []() {
    const char *e = std::getenv("PS2X_VUDUMP");
    return e != nullptr && e[0] != '0';
}();
// ===== PLAN 12.2622: IS THE STALL MODEL OBSERVABLE? =====
// The recompiler's core hypothesis is that emitted code can issue each pair immediately -- no
// deferral, no stall scan -- because S12.1533-S12.1535 found latencies of 0, 4 and 64 all
// bit-identical. That was inferred from cross-run frame comparison, which 12.2572 later proved is
// not a deterministic observable. PS2X_VUSEQTEST=1 applies no-stall issue to the SHADOW ARM ONLY,
// so the differential measures exactly this one difference on real batches, in one process.
// ===== PLAN 12.2623: LATENCY-0 -- WRITES LAND IMMEDIATELY, NOTHING IS EVER PENDING =====
// 12.2622 established that PS2X_NOLOCK tests a DIFFERENT model (stale reads). This is the one the
// recompiler actually needs: remove the deferral itself, so today's semantics are preserved and
// the only thing that changes is that no cycle is ever spent waiting.
// bit0 = vf VALUE writes only (queueVfWrite -- the EXPENSIVE per-commit scan)
// bit3 = vf READINESS tracking (m_vfReady). Under VUFASTVF the value is already
//        published, so any stall it causes is a wait for something already there.
// bit2 = FLAG pipelines only (updateFmacFlags, queueFsset, queueFcset -- a shift register)
// bit1 = everything else -- Q, P, clip, vi, store. Q/P are architecturally visible via WAITQ/WAITP.
// ===== PLAN 12.2625: DELETE THE vf WRITE PIPELINE, DO NOT MERELY SHORTEN IT =====
// 12.2624 proved the deferral is unobservable (0 state / 0 GIF over 70,001 invocations), but
// VULAT0=1 only set readyCycle earlier -- the queue insert, the slot search and the per-commit scan
// all still ran, so it sized nothing. This bypasses the pipeline entirely, which is what a
// recompiler would emit. 1 = shadow arm only (verify with the differential), 2 = always (measure).
// ===== PLAN 12.2626: SIZING ARMS. KNOWINGLY INCORRECT; NEVER A BASELINE (S12.1479) =====
// 12.2625 deleted the vf pipeline for a verified 1.42 ms and M3 needs ~14. Before building a
// translated form, find out which part of the per-instruction envelope actually holds the time, by
// deleting each part outright and measuring. These arms BREAK the machine on purpose -- they bound
// a prize, they do not propose a change.
//   PS2X_VUNOCOMMIT=1   skip commitReadyPipelines() (runs TWICE per pair: :3086 and the tick)
//   PS2X_VUNOSTALL=1    skip calculatePairReadyCycle()'s operand scan; assume always ready
const bool g_vunocommit = []() {
    const char *e = std::getenv("PS2X_VUNOCOMMIT");
    return e != nullptr && e[0] != '0';
}();
// 12.2694: PS2X_VUREADBITS=1 iterates the SET LANES of a vf/acc read instead of all four
// components. 12.2566 made exactly this change for viRead; the measurement that motivates it is
// 14.16 probes/pair against 4.70 hits -- two thirds of the iterations test a mask and fall through.
// =1 arms it on the SHADOW arm only so the differential adjudicates it; =2 always.
// 12.2696: =1 shadow arm only (differential adjudicates), =2 always.
const int g_vuskipcommit = []() {
    const char *e = std::getenv("PS2X_VUSKIPCOMMIT");
    return (e == nullptr) ? 2 : std::atoi(e);
}();
const int g_vureadbits = []() {
    const char *e = std::getenv("PS2X_VUREADBITS");
    return (e == nullptr) ? 2 : std::atoi(e);
}();
const bool g_vunostall = []() {
    const char *e = std::getenv("PS2X_VUNOSTALL");
    return e != nullptr && e[0] != '0';
}();
// 12.2925: BANKED, DEFAULT 2, TOGETHER WITH PS2X_VUSKIPVFSCAN (12.2922: the measured
// configuration is the PAIR -- this knob makes `g_vufastvf == 2 && g_vuskipvfscan` reachable and
// that one makes it true; only then is the vf commit walk skipped unconditionally).
//   correctness  12.2917: 154,001 paired runs, state=0 gif=0 pkts=0, reproducing 12.2625
//                field for field on a different binary; 12.2919: ZERO divergence of any column
//                over the last 88,000 invocations, i.e. across the entire field workload.
//   timing       12.2924: off [1237.60, 1245.18] vs on [1076.79, 1090.95], disjoint by 146.65 ms
//                against a ~15 ms measured noise floor; -12.85% on the comparator and
//   12.2923:     -12.53% across ALL FOUR resident programs, ~-1.23 ms/present.
// 12.2769 rejected this knob on cycles=11,100 alone. 12.2891 proved that column advisory
// (m_cycle is private; budget truncation fires 0 of 105,079) and 12.2919 showed the divergence
// does not occur at all on the workload the milestone measures.
const int g_vufastvf = []() {
    const char *e = std::getenv("PS2X_VUFASTVF");
    return e == nullptr ? 2 : std::atoi(e);
}();
// 12.2647: same mask, applied on BOTH arms so a verified-safe category can actually be enabled.
const int g_vulat0always = []() {
    const char *e = std::getenv("PS2X_VULAT0ALWAYS");
    return e == nullptr ? 0 : std::atoi(e);
}();
const int g_vulat0 = []() {
    const char *e = std::getenv("PS2X_VULAT0");
    return e == nullptr ? 0 : std::atoi(e);
}();
const bool g_vuseqtest = []() {
    const char *e = std::getenv("PS2X_VUSEQTEST");
    return e != nullptr && e[0] != '0';
}();
// ===== PLAN 12.2636: SIZE THE OP EXECUTION ITSELF. KNOWINGLY INCORRECT (S12.1479) =====
// Three envelope cuts have returned 0.69 ms of 12.10. If execUpper/execLower dominate what is left,
// only real codegen helps; if they do not, the envelope still does. bit0=skip upper, bit1=skip lower.
const int g_vuskipexec = []() {
    const char *e = std::getenv("PS2X_VUSKIPEXEC");
    return e == nullptr ? 0 : std::atoi(e);
}();
// 12.2640: BOTH paths in ONE binary. 12.2638 measured build-to-build variance at ~0.9 ms, which
// exceeds this effect, so a cross-build A/B cannot resolve it. =1 uses the cached decode.
// 12.2641: the PS2X_VUNONORM sizing arm was REMOVED after measuring -- its branch in the two
// normalise leaves cost ~1 ms even when false (10.96 -> 11.95 baseline). Result: 1.56 ms.
// ===== PLAN 12.2643: GUARDED FMAC FAST PATH =====
// 12.2642 measured the float and exact paths over 30,210,368 lanes: valDiff=0 (values NEVER differ)
// and flagDiff=0.025%, all of it Z (7,437) / S (2,673) / O (150), U exactly 0. Those are the
// ABNORMAL results -- zero, denormal, Inf/NaN -- which are cheap to detect from the exponent. So the
// exact path is only needed on abnormal lanes; normal lanes can take the float flags directly.
// 1 = shadow arm only (the differential adjudicates), 2 = always.
// 12.2646: independent flag so the dead-scan skip can be A/B'd within ONE binary (12.2640).
// 12.2648: commitReadyPipelines runs ~2.2x per pair and walks flag(8)+store(8)+vi(8)+acc(8).
// Every pipeline insert takes its readyCycle from readyAt(), so that one function can maintain a
// lower bound on the earliest pending entry. When m_cycle is below it, NOTHING can be ready and the
// whole commit is skippable -- removing work from the common path (12.2645's discriminator).
// 12.2679: how often is each pipeline EMPTY at commit? A live-entry count can skip an empty scan
// without the rescan that sank the watermark (12.2648) -- but only if they are often empty. Count.
unsigned long long g_occN = 0ull, g_occEmpty[5] = {};
// 12.2871: [vuocc] sits BEFORE the watermark early-out, so it reports on calls that then do no
// work at all. What prices the emitter is the calls that get PAST the watermark: how many slots
// they visit against how many are actually live. Same PS2X_VUOCC gate, measured after the return.
unsigned long long g_scanCalls = 0ull, g_scanSlots = 0ull, g_scanLive = 0ull, g_scanVf = 0ull;
// 12.2920: which PROGRAM diverges. 12.2919 read the cycles column's progression and inferred the
// divergence belongs to the pre-field programs because it stops where the field workload starts.
// Attributing it costs one lookup against the same g_prog table [vuprog] already keys by hash.
unsigned long long g_vrdByProg[8] = {}, g_vrdRunsByProg[8] = {};
// 12.2882: the ONLY path by which a VU1 cycle-count difference becomes observable outside VU1 is
// budget exhaustion -- it truncates the microprogram. It has never been counted. If it is zero on
// the field workload, the `cycles` column is advisory by construction and not merely by observation.
unsigned long long g_budgetHit = 0ull, g_runEnds = 0ull;
// 12.2679: =1 skips on the SHADOW ARM ONLY so the differential can adjudicate the counts
// themselves; =2 always. The counts are maintained on both arms either way.
const int g_vuskipempty = [] {
    const char *e = std::getenv("PS2X_VUSKIPEMPTY");
    return e == nullptr ? 2 : std::atoi(e);
}();
const bool g_vuocc = [] {
    const char *e = std::getenv("PS2X_VUOCC");
    return e != nullptr && e[0] != '0';
}();
// 12.2771: skip execUpper entirely when the upper slot is a NOP. Same ==1 shadow / ==2 always
// convention as the rest, so the differential adjudicates it before any default is changed.
// 12.2778: the recompiled upper path. ==1 shadow arm only (so the differential adjudicates it),
// ==2 always. Gated on the program hash so only 4447590A takes it.
// 12.2782: partition the 180 ns/instruction. A clock call is ~20-25 ns against a ~180 ns
// instruction, so this DISTORTS -- which is why only ONE phase is timed at a time, and why the
// first phase timed is execUpper, whose true share is known independently (45.2%, by ablation in
// 12.2764). If the timer reports ~45% the overhead is tolerable and the method transfers to the
// phases that have no independent estimate; if it does not, the method is rejected outright.
unsigned long long g_phaseNs = 0ull, g_phaseN = 0ull;
// 12.2785: second accumulator so the containing region and the exec calls are timed in ONE run.
// 12.2784 derived the bookkeeping share by subtracting across runs, which this project forbids;
// phase 6 makes it a within-run subtraction.
unsigned long long g_phase2Ns = 0ull, g_phase2N = 0ull;
const int g_vuphaseKnob = []() {   // 12.3026: shadowed per-unit inside runInterpreted
    const char *e = std::getenv("PS2X_VUPHASE");
    return e == nullptr ? 0 : std::atoi(e);
}();
// 12.2795: recomputePipeMinReady walks all seven pipelines (flag 8 + store 8 + vf 16 + vi 8 +
// acc 8 + fdiv + efu 2 = 50 entries) after EVERY commit, i.e. ~62 entry-visits per instruction at
// 1.24 commits/instr. readyAt already maintains m_pipeMinReady incrementally as a LOWER bound, and
// a bound that is too low is SAFE -- it only makes the watermark early-out fire less often. Only a
// bound that is too HIGH could skip a needed commit. So the rescan can be dropped by construction.
// ==1 shadow arm only (the differential adjudicates), ==2 always.
// 12.2801: its own knob, NOT shared with g_vuskipempty -- otherwise the vf guard cannot be
// A/B'd inside one binary, and 12.2788 established that cross-build timing cannot resolve
// anything under ~0.9 ms. Default 2 (on); =0 disables for the comparison.
// 12.2871: iterate the vf pipeline by occupancy mask instead of walking all 16 slots.
// ==1 shadow arm only (the differential adjudicates), ==2 always. Same convention as the rest.
// 12.2889: BANKED, DEFAULT 2. Verified byte-exact over 154,001 paired runs, four columns zero
// (12.2872), and timed disjoint at N=4 vs N=3 on 562a8b6c (identical calls=17073 and
// instr=6,951,314 in every arm): off [1204.20, 1230.17], on [1174.14, 1182.97], 21.23 ms apart,
// mean -3.16%. 12.2876 predicted 1.07-3.22% from a cost model built before the runs.
// 12.2977: RE-TESTED ON THE SHIPPED BASELINE AND IT IS INERT THERE. With VUFASTVF=2 and
// VUSKIPVFSCAN on (banked 12.2928, AFTER this), ps2_vu1_core.cpp:2016 skips the vf commit walk
// UNCONDITIONALLY -- so the walk this mask makes cheaper no longer runs. Measured: VUVFMASK=0
// gives 903.08 ms against a VUVFMASK=2 range of [888.53, 904.61] -- inside it. The default stays
// 2: it costs one predicted branch, it is verified byte-exact (12.2872), and it matters again for
// anyone running with PS2X_VUFASTVF=0.
const int g_vuvfmask = []() {
    const char *e = std::getenv("PS2X_VUVFMASK");
    return e == nullptr ? 2 : std::atoi(e);
}();
const int g_vuvflive = []() {
    const char *e = std::getenv("PS2X_VUVFLIVE");
    return e == nullptr ? 2 : std::atoi(e);
}();
const int g_vuminready = []() {
    const char *e = std::getenv("PS2X_VUMINREADY");
    return e == nullptr ? 2 : std::atoi(e);
}();
int g_vurecomp = []() {   // 12.3130: mutable so the interleaved A/B can flip it
    const char *e = std::getenv("PS2X_VURECOMP");
    return e == nullptr ? 0 : std::atoi(e);
}();
// 12.2866: the emitted upper path is byte-exact (196,001 paired runs) but times at PARITY, and
// the first candidate explanation is that it hardly ever runs: recompCovered admits only
// PLAIN {0x28,0x2A,0x2C} and BCFAM {0x00,0x04,0x08,0x18}, which is ADD/SUB/MUL and their bc
// forms -- no MADD/MSUB, no MAX/MINI, no FTOI/ITOF, no CLIP, no q/i forms. Census the DYNAMIC
// share before drawing any conclusion about the emitter's speed. Gated; a census that always
// runs is the mistake 12.2825 and 12.2856 both made.
// 12.2869: 12.2826 rejected the program-level emitter on a STATIC block census -- median block
// 2 pairs over the whole 16 KB micromem. But an emitter is paid by the blocks that RUN, and that
// census was unweighted: 16 of its 521 blocks are >= 16 pairs, and if execution lives in those the
// rejection is wrong. Measure the run length between PC discontinuities as executed. VU1 steps on
// one thread, so plain statics are correct here and an atomic would only cost.
const bool g_vublk = [] {
    const char *ev = std::getenv("PS2X_VUBLK");
    return ev != nullptr && ev[0] != '0';
}();
unsigned long long g_blkRuns = 0ull, g_blkInstr = 0ull, g_blkHist[40] = {};
// 12.3013: the same census restricted to the emitter's target program, weighted by INSTRUCTIONS
// rather than runs -- what matters is the share of executed pairs inside long straight-line runs.
unsigned long long g_tgtRuns = 0ull, g_tgtInstr = 0ull, g_tgtHist[40] = {};
unsigned g_tgtStartN[3][2048] = {}; unsigned long long g_tgtStartI[3][2048] = {};  // 12.3019: per-program
unsigned long long g_vu1Prog[3] = {}, g_vu1ProgRuns[3] = {}, g_vu1ProgPairs[3] = {};  // 12.3019
unsigned long long g_gateOk = 0ull, g_gateMiss = 0ull;   // 12.3020
// 12.3027: phase 9 wraps only the in-loop advanceOneCycle sites; advanceTo() calls it in a
// LOOP (the interlock) and that path is untimed, so 42.42 ns/instr UNDER-counts the commit
// machinery. Time every call, from inside, with xgkick subtracted as phase 9 does.
unsigned long long g_advNs = 0ull, g_advN = 0ull;
// 12.3028: =1 times the real region, =2 times an EMPTY region with the same two clock reads
// and the same accumulation -- the probe-only positive control. True cost = arm1 - arm2.
// At 23.2M calls two steady_clock reads are NOT negligible against the thing being measured.
const int g_vuadv = [] { const char *e = std::getenv("PS2X_VUADV");
                         return e == nullptr ? 0 : std::atoi(e); }();
// 12.3029: the 26.56 ns 'scaffolding' term of 12.3028 is a SUBTRACTION, not a measurement.
// Time its two named components directly: the ready calculation and the write-queue insert
// (which carries the per-lane WAW test). =1 real, =2 EMPTY-region control (12.3028's rule).
unsigned long long g_rdyNs = 0ull, g_rdyN = 0ull, g_qvwNs = 0ull, g_qvwN = 0ull;
// 12.3030: 77% of everything deletable is advanceOneCycle's commit walk (12.3029). Before
// building a trace emitter to delete it, establish whether it is PRODUCTIVE work or a scan
// that finds nothing: a compile-time schedule deletes the second entirely and the first only
// gets cheaper. Pure counters -- no timing, so no probe to correct for (12.3028).
unsigned long long g_cmtCalls = 0ull, g_cmtEarly = 0ull, g_cmtWork = 0ull, g_cmtNothing = 0ull;
// 12.3031: THE FIRST TRACE. 12.3030 decoded pairs 37-47 of 4447590a (pc 0x0128-0x0178, the
// hottest run-start at 17.2%) and found ZERO WAW across 27 (reg,lane) writes and exactly one
// RAW pair -- pair 43 reading vf09 written at pair 40, 3 pairs at latency 4, which clears only
// because 3 x 1.38 cycles/pair = 4.14 >= 4. Every read in the trace therefore already sees the
// POST-write value, so applying the trace's writes with ZERO latency must be byte-exact.
// That is a prediction, and this knob is the experiment: =1 shadow arm only so
// PS2X_VURECOMPDIFF adjudicates it, =2 always (timing). Same convention as VUWATERMARK.
bool g_inTrace = false;
unsigned long long g_tracePairs = 0ull, g_tracePairsAll = 0ull;
const int g_vutrace = [] { const char *e = std::getenv("PS2X_VUTRACE");
                           return e == nullptr ? 0 : std::atoi(e); }();
const bool g_vucmt = [] { const char *e = std::getenv("PS2X_VUCMT");
                          return e != nullptr && e[0] != '0'; }();
const int g_vuscaf = [] { const char *e = std::getenv("PS2X_VUSCAF");
                          return e == nullptr ? 0 : std::atoi(e); }();
// 12.3021: PS2X_VUGATEOLD=1 restores the pre-12.3019 contaminated gate so both can be timed
// on ONE binary. Default 0 = fixed. This is a timing arm only; the fixed gate is correct.
const bool g_vugateold = [] { const char *e = std::getenv("PS2X_VUGATEOLD");
                              return e != nullptr && e[0] != '0'; }();
uint32_t g_blkStart = 0u;   // 12.3015: pc at which the current run began
// 12.3016: g_blkStart/g_blkCur are GLOBAL across units and programs, but 12.3015 attributed
// the flush by g_curProgHash AT FLUSH TIME with no m_unit guard -- so a run accumulated under
// VU0 or another program was credited to whatever was resident when it ended. Capture the
// identity at run START and require it to still hold at flush; count what that discards.
uint64_t g_blkStartHash = 0ull; int g_blkStartUnit = -1;
unsigned long long g_tgtMixRuns = 0ull, g_tgtMixInstr = 0ull;
// 12.2870: the trace emitter's central assumption is that a run's write schedule can be resolved
// at COMPILE time. That holds only if the pipeline state at run ENTRY is knowable -- if an
// arbitrary set of writes is in flight when a trace begins, the emitted code must materialise
// them and the scaffolding comes back. Census the live entries at each run boundary.
unsigned long long g_blkLiveHist[24] = {}, g_blkEmptyEntries = 0ull;
unsigned g_blkCur = 0u; uint32_t g_blkExpPc = 0xFFFFFFFFu;
const bool g_vucov = [] {
    const char *e = std::getenv("PS2X_VUCOV");
    return e != nullptr && e[0] != '0';
}();
unsigned long long g_covTot = 0ull, g_covHit = 0ull, g_covNop = 0ull;
unsigned long long g_covOp[64] = {};
// 12.3097: BANKED, DEFAULT 2. execUpper does FIVE operand normalisations, four member
// writes and the field extraction BEFORE reaching the NOP case -- there is no early-out,
// unlike execLower (12.3072). Measured 117.2 vs 119.9 ns/instr same-binary (-2.7, both
// pairs consistent) with state=0 gif=0 pkts=0 cycles=0 over 154,001 paired runs.
// It was BUILT and left at 0; 12.3072 called it "banked" in passing and it was not.
int g_vunopskip = []() {
    const char *e = std::getenv("PS2X_VUNOPSKIP");
    return e == nullptr ? 2 : std::atoi(e);
}();
const int g_vuwatermark = [] {
    const char *e = std::getenv("PS2X_VUWATERMARK");
    return e == nullptr ? 0 : std::atoi(e);
}();
// 12.2925: BANKED, DEFAULT ON, as half of the pair above. 12.2906: this knob has exactly one use
// site and it is conjoined with `g_vufastvf == 2`, so it was INERT for its whole existence while
// VUFASTVF defaulted to 0 -- which is why era 1 measured it at -0.85 ms (with VUFASTVF on) and
// era 2 at "no measurable effect" (with VUFASTVF off). Both correct; one mechanism, two switches.
const bool g_vuskipvfscan = [] {
    const char *e = std::getenv("PS2X_VUSKIPVFSCAN");
    return (e == nullptr) ? true : (e[0] != '0');
}();
// 12.3098: BANKED, DEFAULT 2. Skips the extended-precision path on NORMAL lanes (12.2643
// measured the two paths agreeing in value always and in flags on all but 1 lane in 4,000,
// every exception being zero/denormal/Inf-NaN, which this code detects and falls through).
// Measured 113.9 vs 117.3 ns/instr same-binary (-3.4, both pairs consistent) with
// state=0 gif=0 pkts=0 cycles=0 over 156,001 paired runs. Found by a knob survey (12.3097).
int g_vufmacfast = [] {
    const char *e = std::getenv("PS2X_VUFMACFAST");
    return e == nullptr ? 2 : std::atoi(e);
}();
const bool g_vufmacdec = [] {
    const char *e = std::getenv("PS2X_VUFMACDEC");
    return e != nullptr && e[0] != '0';
}();
// 12.2692: PS2X_VUFLAGFIFO=1 runs the flag pipeline as a ring instead of a scanned array.
const int g_vuflagfifo = []() {
    const char *e = std::getenv("PS2X_VUFLAGFIFO");
    return (e == nullptr) ? 2 : std::atoi(e);
}();
const bool g_vucensus = []() {
    const char *e = std::getenv("PS2X_VUCENSUS");
    return e != nullptr && e[0] != '0';
}();
std::atomic<unsigned long long> g_cCycles{0ull}, g_cRuns{0ull}, g_cUpper[64], g_cUpperExt[2048], g_cLower[128], g_cLowerExt[2048], g_cPairs{0ull}, g_cIbit{0ull};
std::atomic<unsigned long long> g_cPairsTot{0ull};   // 12.2762: never reset; see below
const bool g_vurecompdiff = []() {
    const char *e = std::getenv("PS2X_VURECOMPDIFF");
    return e != nullptr && e[0] != '0';
}();
const int g_vurecompfault = []() {
    const char *e = std::getenv("PS2X_VURECOMPFAULT");
    return e == nullptr ? 0 : std::atoi(e);
}();
std::atomic<unsigned long long> g_vrdRuns{0ull}, g_vrdStateDiff{0ull}, g_vrdGifDiff{0ull},
                                g_vrdPktDiff{0ull}, g_vrdCycDiff{0ull}, g_vrdPktTotal{0ull};
const bool g_vunoLock = [] {
    const char *e = std::getenv("PS2X_NOLOCK");
    return e != nullptr && e[0] != '0';
}();
const int g_vulatFix = [] {
    const char *e = std::getenv("PS2X_LATFIX");
    return (e != nullptr) ? std::atoi(e) : 0;
}();
const bool g_vunf = [] {
    const char *e = std::getenv("PS2X_NORMFIX");
    return e != nullptr && e[0] != '0';
}();
const bool g_vusub = [] {
    const char *e = std::getenv("PS2X_SUBHIST");
    return e != nullptr && e[0] != '0';
}();
const bool g_vunlCensus = [] {
    const char *e = std::getenv("PS2X_NOLOCKCENSUS");
    return e != nullptr && e[0] != '0';
}();
const bool g_vuforce = [] {
    const char *e = std::getenv("PS2X_FORCEVF3W");
    return e != nullptr && e[0] != '0';
}();
const bool g_vuw3 = [] {
    const char *e = std::getenv("PS2X_VF3WATCH");
    return e != nullptr && e[0] != '0';
}();
const bool g_vuord = [] {
    const char *e = std::getenv("PS2X_ORDERCOMMIT");
    return e != nullptr && e[0] != '0';
}();
const bool g_vuordCensus = [] {
    const char *e = std::getenv("PS2X_ORDCENSUS");
    return e != nullptr && e[0] != '0';
}();
const bool g_vuqw = [] {
    const char *e = std::getenv("PS2X_QW36WATCH");
    return e != nullptr && e[0] != '0';
}();
const bool g_vups = [] {
    const char *e = std::getenv("PS2X_PTRWATCH");
    return e != nullptr && e[0] != '0';
}();
const bool g_vudw = [] {
    const char *e = std::getenv("PS2X_DESTWATCH");
    const bool v = (e != nullptr && e[0] != '0');
    std::fprintf(stderr, "[destwatch] REGISTERED on=%d%c", v ? 1 : 0, 10);
    std::fflush(stderr);
    return v;
}();
const bool g_vuq85 = [] {
    const char *e = std::getenv("PS2X_QW85");
    return e != nullptr && e[0] != '0';
}();
const bool g_vuq3 = [] {
    const char *e = std::getenv("PS2X_VF3WATCH");
    return e != nullptr && e[0] != '0';
}();
const bool g_vuxs = [] {
    const char *e = std::getenv("PS2X_XGKSRC");
    return e != nullptr && e[0] != '0';
}();
const bool g_vusw = [] {
    const char *e = std::getenv("PS2X_STOREWATCH");
    return e != nullptr && e[0] != '0';
}();
const bool g_vuvp = [] {
    const char *e = std::getenv("PS2X_VUPROG");
    return e != nullptr && e[0] != '0';
}();

// 12.1847: 12.1846 measured the magenta fill and the real texture BOTH on path 2, which
// comes from here -- while my 12.1840 tagging only covered the Path3 DMA sites. The tag is
// thread_local and was never cleared, so Path2 packets inherited a stale "rdram" from an
// earlier Path3 submit. Tag this site too.
extern thread_local const char *g_ps2PktSrc;

// S12.1512: DOES VU1 STOP COMMITTING STORES? The [vuadc] series shows ADC-clear vertices
// accumulating normally to ~kick 14,000 and then FREEZING PERMANENTLY -- a latch, not a rate.
// A store pipeline that overflows and never drains leaves VU data memory stale from that
// instant on, which is exactly that signature. These counters are UNCONDITIONAL (rule cmxli).
static std::atomic<unsigned long long> g_vuStoreOk{0ull};
static std::atomic<unsigned long long> g_vuStoreDrop{0ull};
static std::atomic<unsigned long long> g_vuSentinel[16];
static std::atomic<unsigned long long> g_vuRealDecode{0ull};

// S12.1556: EXECUTED-PC RING. S12.1555 found every MSCAL entry point lies ABOVE 0x0210, yet the
// matrix spill at "pc 0x0210" was measured executing -- so either a backward branch reaches it or
// the reported pc is off by one pair (S12.1522 caught exactly that in another probe). Recording
// the pc BEFORE each pair executes settles both at once: the ring shows the real control flow and
// its last entry is the true address of the instruction that fired.
static uint32_t g_pcRing[64] = {0u};
static uint32_t g_pcRingPos = 0u;
static bool g_pcRingOn = false;

// S12.1534: ACC FORWARDING DISTANCE, TUNABLE FOR ONE EXPERIMENT (PS2X_ACCLAT; unset = unchanged).
// S12.1533 refuted the clip-latency hypothesis, promoting the ACC chain -- MULAx / MADDAy /
// MADDAz / MADDw -- to suspect #1. That chain IS the matrix-vector product whose output
// S12.1518 measured as garbage, and its forwarding distance has never been varied. Defined in
// the .cpp so no header is touched (a header edit is a ~9,000-TU rebuild).
static uint32_t vuAccLatency(uint32_t dflt)
{
    static const long s_v = [] {
        const char *e = std::getenv("PS2X_ACCLAT");
        return e != nullptr ? std::strtol(e, nullptr, 10) : -1L;
    }();
    return (s_v >= 0) ? (uint32_t)s_v : dflt;
}


namespace
{
    constexpr uint8_t laneForComponent(uint32_t component)
    {
        return static_cast<uint8_t>(1u << (3u - component));
    }
}

void VU1Interpreter::addVfRead(InstructionUsage &usage, uint8_t reg, uint8_t lanes)
{
    if (lanes == 0u)
        return;
    for (uint32_t index = 0; index < usage.vfReadCount; ++index)
    {
        if (usage.vfRead[index].reg == reg)
        {
            usage.vfRead[index].lanes |= lanes;
            return;
        }
    }
    if (usage.vfReadCount < usage.vfRead.size())
        usage.vfRead[usage.vfReadCount++] = {reg, lanes};
}

void VU1Interpreter::addVfWrite(InstructionUsage &usage, uint8_t reg, uint8_t lanes)
{
    if (reg == 0u || lanes == 0u)
        return;
    if (usage.vfWrite.reg == 0u)
        usage.vfWrite = {reg, lanes};
    else if (usage.vfWrite.reg == reg)
        usage.vfWrite.lanes |= lanes;
}

uint8_t VU1Interpreter::vfReadLanes(const InstructionUsage &usage, uint8_t reg)
{
    for (uint32_t index = 0; index < usage.vfReadCount; ++index)
    {
        if (usage.vfRead[index].reg == reg)
            return usage.vfRead[index].lanes;
    }
    return 0u;
}

VU1Interpreter::VU1Interpreter(Unit unit)
    : m_unit(unit)
{
    reset();
}

void VU1Interpreter::resetScheduler()
{
    // S12.1541: DOES resetScheduler THROW AWAY REAL WORK? It clears every pipeline outright, and
    // it is called from execute(). S12.1512b measured "zero pipeline drops", but that probe counted
    // OVERFLOW drops via reportReservedInstruction -- this path discards SILENTLY and is the last
    // named candidate on S12.1532s composition list. Count the PRECONDITION (calls) alongside the
    // HAZARD (calls that discard something uncommitted), per rule (cmxcix).
    {
        static const bool s_on = [] {
            const char *e = std::getenv("PS2X_RESETCENSUS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_on)
        {
            static unsigned long long s_calls = 0ull, s_lossy = 0ull;
            static unsigned long long s_vf = 0ull, s_vi = 0ull, s_st = 0ull, s_fl = 0ull;
            ++s_calls;
            unsigned long long vf = 0ull, vi = 0ull, st = 0ull, fl = 0ull;
            for (const PendingVfWrite &w : m_vfWritePipeline) if (w.valid) ++vf;
            for (const PendingViWrite &w : m_viWritePipeline) if (w.valid) ++vi;
            for (const PendingStore &w : m_storePipeline)     if (w.valid) ++st;
            for (const FlagPipelineEntry &e2 : m_flagPipeline) if (e2.valid) ++fl;
            s_vf += vf; s_vi += vi; s_st += st; s_fl += fl;
            if ((vf | vi | st | fl) != 0ull) ++s_lossy;
            if (s_calls <= 2ull || (s_calls % 2000ull) == 0ull)   // S12.1541: readable period (rule cmxiii)
            {
                std::fprintf(stderr,
                             "\n[resetc] resets=%llu | **lossyResets=%llu** | discarded:"
                             " vf=%llu vi=%llu stores=%llu flags=%llu\n",
                             s_calls, s_lossy, s_vf, s_vi, s_st, s_fl);
                std::fflush(stderr);
            }
        }
    }
    m_flagPipeline = {};
    m_flagHead = 0u; m_flagTail = 0u;
    m_commitDirty = true;
    m_fdiv = {};
    m_efu = {};
    m_storePipeline = {};
    m_vfWritePipeline = {};  m_vfMask = 0u;   // 12.2871
    m_viWritePipeline = {};
    m_accWritePipeline = {};
    m_xgkick.reset();
    m_vfReady = {};
    m_viReady = {};
    m_accReady = {};
    m_vfLatestWrite = {};
    m_viLatestWrite = {};
    m_accLatestWrite = {};
    m_nextWriteSequence = 0;
    m_efuResourceReady = 0;
    m_workingClip = m_state.clip;
    m_viBranchBackupValue = 0;
    m_viBranchBackupReg = 0;
    m_viBranchBackupValid = false;
    m_stopRequested = false;
    m_pendingHaltD = false;
    m_pendingHaltT = false;
}

void VU1Interpreter::reset()
{
    std::memset(&m_state, 0, sizeof(m_state));
    m_state.vf[0][3] = 1.0f;
    m_state.q = 1.0f;
    m_state.r = 0x3F800000u;
    m_cycle = 0;
    resetScheduler();
}

float VU1Interpreter::broadcast(const float *vf, uint8_t bc)
{
    return normalizeOperand(vf[bc & 3u]);
}

float VU1Interpreter::normalizeOperand(float value) const
{
    uint32_t bits = 0;
    std::memcpy(&bits, &value, sizeof(bits));
    const uint32_t exponent = (bits >> 23) & 0xFFu;
    if (exponent == 0u)
    {
        bits &= 0x80000000u;
    }
    else if (exponent == 0xFFu)
    {
        bits = (bits & 0x80000000u) | 0x7F7FFFFFu;
    }
    std::memcpy(&value, &bits, sizeof(value));
    return value;
}

float VU1Interpreter::normalizeResult(float value, uint32_t &laneFlags) const
{
    uint32_t bits = 0;
    std::memcpy(&bits, &value, sizeof(bits));
    const uint32_t sign = bits & 0x80000000u;
    const uint32_t magnitude = bits & 0x7FFFFFFFu;
    const uint32_t exponent = (bits >> 23) & 0xFFu;

    laneFlags = sign != 0u ? 0x2u : 0u;
    if (magnitude == 0u)
    {
        laneFlags |= 0x1u;
    }
    else if (exponent == 0u)
    {
        laneFlags |= 0x5u;
        bits = sign;
    }
    else if (exponent == 0xFFu)
    {
        laneFlags |= 0x8u;
        bits = sign | 0x7F7FFFFFu;
    }

    std::memcpy(&value, &bits, sizeof(value));
    return value;
}

uint32_t VU1Interpreter::microAddressMask() const
{
    return m_unit == Unit::VU1 ? 0x3FFFu : 0x0FFFu;
}

int32_t VU1Interpreter::readBranchVi(uint8_t reg) const
{
    if (reg == 0u)
        return 0;
    if (m_viBranchBackupValid &&
        m_viBranchBackupReg == reg)
    {
        return m_viBranchBackupValue;
    }
    return m_state.vi[reg];
}

void VU1Interpreter::recordViWriteForBranch(uint8_t reg, int32_t oldValue)
{
    if (reg == 0u)
        return;
    m_viBranchBackupValue = oldValue;
    m_viBranchBackupReg = reg;
    m_viBranchBackupValid = true;
}

uint32_t g_mlastPc[5][4] = {};
float g_mlastVal[5][4] = {};

void VU1Interpreter::applyDest(float *dst, const float *result, uint8_t dest)
{
    // ===== PLAN 12.2120: WATCH THE WRITE ITSELF, NOT THE INSTRUCTION BOUNDARY. =====
    // 12.2119 sampled vf03.w at the top of each UPPER instruction and blamed, in turn, an
    // instruction from a VU0 image (a shared function-local static across both units) and then
    // `ILW.w vi10` (an INTEGER write that cannot touch vf03). Both were innocent: the resolution is
    // wrong. execUpper fires once per VLIW pair, and 0x07A8 is a JALR, so an entire subroutine can
    // run between two samples. Every float-register write funnels through applyDest, so watching
    // HERE names the writer with no ambiguity at all.
    // ⚠ Scoped to VU1 (m_unit) -- the same class serves VU0, and a shared static already produced
    // one false accusation this session (rule mCCcvi).
    {
        // ===== PLAN 12.2121: FOLLOW THE CHAIN TO vf12. =====
        // 12.2119 named pc 0x0178 (MULz.w vf03,vf00,vf12z) as the writer of the zero, and showed the
        // instruction is CORRECT -- it copies vf12.z, which is already 0 where the stage dump says it
        // should be 1.0. So watch vf12 the same way: every write to any lane, with the pc. If no
        // write appears in the window, vf12 is STALE and 12.2117's structural hazard (six LQ sites
        // into vf01-04, none inside the vertex program; no SQ to qw92) is the answer.
        if (g_vudw && m_unit == Unit::VU1 && dst == m_state.vf[12])
        {
            static unsigned long long s_n12 = 0ull;
            const unsigned long long n = ++s_n12;
            if (n <= 16ull || (n % 500000ull) == 0ull)
            {
                std::fprintf(stderr,
                    "%c[destwatch12] vf12 write at pc=0x%04X upper=0x%08X dest=0x%X | "
                    "was [%.4f %.4f %.4f %.4f] -> in [%.4f %.4f %.4f %.4f]  n=%llu%c",
                    10, m_state.pc & 0x3FFFu, m_currentUpperInstruction, dest,
                    (double)dst[0], (double)dst[1], (double)dst[2], (double)dst[3],
                    (double)result[0], (double)result[1], (double)result[2], (double)result[3],
                    n, 10);
                std::fflush(stderr);
            }
        }
        // ===== PLAN 12.2122: MATRIX REGISTER LIFETIME LOG. =====
        // 12.2121: every instruction in the chain is correct and faithfully propagates bad data, so
        // the defect is in the SCHEDULE -- which composition runs when, and what vf01..vf04 hold by
        // the time the vertex loop reads them. Log every write to vf01..vf04 with its pc, in order,
        // plus a marker when the vertex loop is entered, and the schedule becomes readable directly
        // instead of inferred from sampled snapshots.
        if (g_vudw && m_unit == Unit::VU1)
        {
            // ===== PLAN 12.2123: EXTEND THE LIFETIME LOG THROUGH THE STORE/RELOAD WINDOW. =====
            // 12.2122 read the schedule to entry 60 and found the composed matrix correct at entry
            // 45 (vf03.w = 1.36), overwritten at pc 0x0318 by the world matrix -- which is CORRECT,
            // because 0x0308 stores the result to qw89-92 first. The defect is therefore the
            // round-trip, and the reload at 0x0608-0x0638 copies from vf20..vf23. Watch those too,
            // and run the log far enough to reach the reload and the vertex loop.
            // ===== PLAN 12.2124: RECORD THE LAST WRITER OF EACH MATRIX LANE. =====
            // 12.2123a withdrew the store-subroutine attribution (it was the NORMAL matrix -- ERLENG
            // gave it away). The vertex loop still reads vf03 = [2785.28, 2785.28, -63.08, 0.0000]
            // on every entry, so the question is exactly: WHO WROTE THAT ZERO LAST, before the
            // consumer read it? A rolling last-writer record, printed at vertex-loop entry, answers
            // it directly -- no sampling, no inference from a schedule, no attribution by proximity.
            // ⚠ VU1-scoped (rule mCCcvi): only the VU1 instance touches this.
            {
                extern uint32_t g_mlastPc[5][4];
                extern float    g_mlastVal[5][4];
                for (int r = 1; r <= 4; ++r)
                    if (dst == m_state.vf[r])
                    {
                        for (int L = 0; L < 4; ++L)
                            if (dest & (0x8u >> L))
                            {
                                g_mlastPc[r][L] = m_state.pc & 0x3FFFu;
                                g_mlastVal[r][L] = result[L];
                            }
                        break;
                    }
            }
            int reg = -1;
            for (int r = 1; r <= 4; ++r) if (dst == m_state.vf[r]) { reg = r; break; }
            if (reg < 0)
                for (int r = 20; r <= 23; ++r) if (dst == m_state.vf[r]) { reg = r; break; }
            if (reg > 0)
            {
                static unsigned long long s_nLife = 0ull;
                const unsigned long long n = ++s_nLife;
                if (n <= 260ull)
                    std::fprintf(stderr,
                        "[mlife] %3llu pc=0x%04X dest=0x%X vf%02d <- [%12.4f %12.4f %12.4f %12.4f]%c",
                        n, m_state.pc & 0x3FFFu, dest, reg,
                        (double)result[0], (double)result[1], (double)result[2], (double)result[3], 10);
            }
        }
        // Snapshot vf09..vf12 exactly where the transpose reads them.
        if (g_vudw && m_unit == Unit::VU1 && (m_state.pc & 0x3FFFu) == 0x0178u &&
            dst == m_state.vf[3])
        {
            static unsigned long long s_nSnap = 0ull;
            const unsigned long long n = ++s_nSnap;
            if (n <= 4ull)
            {
                for (int r = 9; r <= 12; ++r)
                {
                    const float *m = m_state.vf[r];
                    std::fprintf(stderr,
                        "[transposeIn]   vf%02d = [%16.4f %16.4f %16.4f %16.4f]%c",
                        r, (double)m[0], (double)m[1], (double)m[2], (double)m[3], 10);
                }
                std::fflush(stderr);
            }
        }
        if (g_vudw && m_unit == Unit::VU1 && dst == m_state.vf[3] && (dest & 0x1u) != 0u &&
            dst[3] != 0.0f && result[3] == 0.0f)
        {
            static unsigned long long s_n = 0ull;
            const unsigned long long n = ++s_n;
            if (n <= 12ull || (n % 200000ull) == 0ull)
            {
                std::fprintf(stderr,
                    "%c[destwatch] vf03.w %.4f -> 0 written at pc=0x%04X upper=0x%08X"
                    "  dest=0x%X  n=%llu%c",
                    10, (double)dst[3], m_state.pc & 0x3FFFu, m_currentUpperInstruction,
                    dest, n, 10);
                std::fflush(stderr);
            }
        }
    }
    if (dest & 0x8u)
        dst[0] = result[0];
    if (dest & 0x4u)
        dst[1] = result[1];
    if (dest & 0x2u)
        dst[2] = result[2];
    if (dest & 0x1u)
        dst[3] = result[3];
}

void VU1Interpreter::applyDestAcc(const float *result, uint8_t dest)
{
    applyDest(m_state.acc, result, dest);
}

// 12.2569: the knob applies to VU1 only.
bool VU1Interpreter::flagFloatHere() const
{
    return g_vuFlagFloat && m_unit == Unit::VU1;
}

// 12.2571: the sticky bits are dead for this program if nothing in it reads STATUS. VU1-only for
// the same reason as above -- vu0_bbbd857200d1.bin contains FSSET followed by three FSAND on
// sticky bit 7, which is exactly the idiom this would break, and VU0's STATUS reaches the EE.
bool VU1Interpreter::skipStickyHere() const
{
    // 12.2636: =1 always, =2 SHADOW ARM ONLY so the differential can adjudicate it on real batches.
    // 12.2571 proved the sticky bits feed STATUS 6-9 and nothing else, and !m_programReadsStatus is
    // a per-program guard -- but that proof predates 12.2621 finding FIVE programs, not three.
    const bool on = (g_vuNoSticky == 1) || (g_vuNoSticky == 2 && m_diffShadow);
    return on && m_unit == Unit::VU1 && !m_programReadsStatus;
}

// 12.3179: price normalizeFmacResult before vectorising it. 12.3178's restructure measured
// null, but that may be because the FUNCTION is small, not because the lane loop is fast.
void VU1Interpreter::normalizeFmacResult(float *result, uint8_t dest, uint8_t laneFlags[4])
{
    if (g_vunfrt == 0) { normalizeFmacResultImpl(result, dest, laneFlags); return; }
    const auto _f0 = std::chrono::steady_clock::now();
    if (g_vunfrt == 1) normalizeFmacResultImpl(result, dest, laneFlags);
    g_nfrNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                   std::chrono::steady_clock::now() - _f0).count();
    ++g_nfrN;
    if (g_vunfrt == 2) normalizeFmacResultImpl(result, dest, laneFlags);
}

void VU1Interpreter::normalizeFmacResultImpl(float *result, uint8_t dest,
                                         uint8_t laneFlags[4])
{
    // 12.3178: FOUR-LANE FAST PATH. For a NORMAL lane normalizeResult() returns the value
    // unchanged and sets exactly one flag bit (sign -> 0x2); every other bit needs zero,
    // denormal or Inf/NaN. So when every SELECTED lane is normal the whole per-lane loop --
    // four memcpys, four calls, four flag words -- collapses to a sign-bit extraction.
    // Same condition VUFMACFAST already tests per lane (12.2643), hoisted to all four at once.
    if ((g_vubook & 512) != 0 &&
        (g_vufmacfast == 2 || (g_vufmacfast == 1 && m_diffShadow)) && !g_vuFlagDiff)
    {
        uint32_t b0, b1, b2, b3;
        std::memcpy(&b0, &result[0], 4u); std::memcpy(&b1, &result[1], 4u);
        std::memcpy(&b2, &result[2], 4u); std::memcpy(&b3, &result[3], 4u);
        const uint32_t bits[4] = {b0, b1, b2, b3};
        bool allNormal = true;
        for (uint32_t c = 0; c < 4u && allNormal; ++c)
        {
            if ((dest & laneForComponent(c)) == 0u) continue;   // lane not written: no constraint
            const uint32_t e = (bits[c] >> 23) & 0xFFu;
            if (e == 0u || e == 0xFFu || (bits[c] & 0x7FFFFFFFu) == 0u) allNormal = false;
        }
        if (allNormal)
        {
            for (uint32_t c = 0; c < 4u; ++c)
                laneFlags[c] = ((dest & laneForComponent(c)) != 0u)
                                   ? (uint8_t)((bits[c] >> 30) & 0x2u) : (uint8_t)0u;
            return;   // values are unchanged for normal lanes, by construction
        }
    }
    for (uint32_t component = 0; component < 4u; ++component)
    {
        laneFlags[component] = 0u;
        if ((dest & laneForComponent(component)) == 0u)
            continue;

        // 12.2572: run BOTH paths on the same lane and record every disagreement.
        if (g_vuFlagDiff)
        {
            long double dbg = 0.0L;
            const float raw = result[component];
            float exactVal = raw, floatVal = raw;
            uint8_t exactFlags = 0u;
            uint32_t floatFlags = 0u;
            const bool haveExact = calculateFmacExactResult(component, dbg);
            if (haveExact)
                exactFlags = normalizeFmacExactResult(exactVal, dbg);
            floatVal = normalizeResult(floatVal, floatFlags);
            if (haveExact)
            {
                g_vfdLanes.fetch_add(1ull, std::memory_order_relaxed);
                const uint8_t ff = static_cast<uint8_t>(floatFlags);
                if (ff != exactFlags)
                {
                    g_vfdFlagDiff.fetch_add(1ull, std::memory_order_relaxed);
                    const uint8_t x = static_cast<uint8_t>(ff ^ exactFlags);
                    for (uint32_t b = 0; b < 4u; ++b)
                        if ((x & (1u << b)) != 0u)
                            g_vfdBit[b].fetch_add(1ull, std::memory_order_relaxed);
                }
                if (std::memcmp(&exactVal, &floatVal, sizeof(float)) != 0)
                    g_vfdValDiff.fetch_add(1ull, std::memory_order_relaxed);
            }
        }
        // 12.2643: skip the extended-precision path on NORMAL lanes, where 12.2642 measured the
        // two paths to agree in value always and in flags on all but 1 lane in 4,000 -- and every
        // one of those exceptions is zero / denormal / Inf-NaN, i.e. detectable right here.
        if (g_vufmacfast == 2 || (g_vufmacfast == 1 && m_diffShadow))
        {
            uint32_t rb = 0u;
            std::memcpy(&rb, &result[component], sizeof(rb));
            const uint32_t rexp = (rb >> 23) & 0xFFu;
            if ((rb & 0x7FFFFFFFu) != 0u && rexp != 0u && rexp != 0xFFu)
            {
                uint32_t ffl = 0u;
                result[component] = normalizeResult(result[component], ffl);
                laneFlags[component] = static_cast<uint8_t>(ffl);
                continue;
            }
        }
        long double exactResult = 0.0L;
        if (!flagFloatHere() && calculateFmacExactResult(component, exactResult))
        {
            laneFlags[component] = normalizeFmacExactResult(result[component], exactResult);
            continue;
        }

        uint32_t flags = 0u;
        result[component] = normalizeResult(result[component], flags);
        laneFlags[component] = static_cast<uint8_t>(flags);
    }
}


bool VU1Interpreter::calculateFmacExactResult(uint32_t component,
                                               long double &result) const
{
    // 12.2640: cached decode (=1) vs re-derived per lane (=0), selectable in ONE binary.
    const uint32_t upper = m_currentUpperInstruction;
    const uint8_t op = g_vufmacdec ? m_fmacOp : static_cast<uint8_t>(upper & 0x3Fu);
    const uint8_t special = g_vufmacdec ? m_fmacSpecial
                                        : (op >= 0x3Cu ? static_cast<uint8_t>((upper & 3u) | ((upper >> 4) & 0x7Cu))
                                                       : (uint8_t)0xFFu);
    const uint8_t fs = g_vufmacdec ? m_fmacFs : FS(upper);
    const uint8_t ft = g_vufmacdec ? m_fmacFt : FT(upper);

    const auto operand = [this](float value)
    {
        return static_cast<long double>(normalizeOperand(value));
    };
    const auto vs = [&](uint32_t lane)
    {
        return operand(m_state.vf[fs][lane]);
    };
    const auto vt = [&](uint32_t lane)
    {
        return operand(m_state.vf[ft][lane]);
    };
    const auto acc = [&](uint32_t lane)
    {
        return operand(m_state.acc[lane]);
    };

    const long double q = operand(m_state.q);
    const long double i = operand(m_state.i);

    if (op < 0x3Cu)
    {
        if (op <= 0x03u)
            result = vs(component) + vt(op & 3u);
        else if (op <= 0x07u)
            result = vs(component) - vt(op & 3u);
        else if (op <= 0x0Bu)
            result = acc(component) + vs(component) * vt(op & 3u);
        else if (op <= 0x0Fu)
            result = acc(component) - vs(component) * vt(op & 3u);
        else if (op >= 0x18u && op <= 0x1Bu)
            result = vs(component) * vt(op & 3u);
        else
        {
            switch (op)
            {
            case 0x1Cu:
                result = vs(component) * q;
                break;
            case 0x1Eu:
                result = vs(component) * i;
                break;
            case 0x20u:
                result = vs(component) + q;
                break;
            case 0x21u:
                result = acc(component) + vs(component) * q;
                break;
            case 0x22u:
                result = vs(component) + i;
                break;
            case 0x23u:
                result = acc(component) + vs(component) * i;
                break;
            case 0x24u:
                result = vs(component) - q;
                break;
            case 0x25u:
                result = acc(component) - vs(component) * q;
                break;
            case 0x26u:
                result = vs(component) - i;
                break;
            case 0x27u:
                result = acc(component) - vs(component) * i;
                break;
            case 0x28u:
                result = vs(component) + vt(component);
                break;
            case 0x29u:
                result = acc(component) + vs(component) * vt(component);
                break;
            case 0x2Au:
                result = vs(component) * vt(component);
                break;
            case 0x2Cu:
                result = vs(component) - vt(component);
                break;
            case 0x2Du:
                result = acc(component) - vs(component) * vt(component);
                break;
            case 0x2Eu:
            {
                static constexpr uint8_t left[4] = {1u, 2u, 0u, 3u};
                static constexpr uint8_t right[4] = {2u, 0u, 1u, 3u};
                result = component == 3u
                             ? 0.0L
                             : acc(component) - vs(left[component]) * vt(right[component]);
                break;
            }
            default:
                return false;
            }
        }
        return true;
    }

    if (special <= 0x03u)
        result = vs(component) + vt(special & 3u);
    else if (special <= 0x07u)
        result = vs(component) - vt(special & 3u);
    else if (special <= 0x0Bu)
        result = acc(component) + vs(component) * vt(special & 3u);
    else if (special <= 0x0Fu)
        result = acc(component) - vs(component) * vt(special & 3u);
    else if (special >= 0x18u && special <= 0x1Bu)
        result = vs(component) * vt(special & 3u);
    else
    {
        switch (special)
        {
        case 0x1Cu:
            result = vs(component) * q;
            break;
        case 0x1Eu:
            result = vs(component) * i;
            break;
        case 0x20u:
            result = vs(component) + q;
            break;
        case 0x21u:
            result = acc(component) + vs(component) * q;
            break;
        case 0x22u:
            result = vs(component) + i;
            break;
        case 0x23u:
            result = acc(component) + vs(component) * i;
            break;
        case 0x24u:
            result = vs(component) - q;
            break;
        case 0x25u:
            result = acc(component) - vs(component) * q;
            break;
        case 0x26u:
            result = vs(component) - i;
            break;
        case 0x27u:
            result = acc(component) - vs(component) * i;
            break;
        case 0x28u:
            result = vs(component) + vt(component);
            break;
        case 0x29u:
            result = acc(component) + vs(component) * vt(component);
            break;
        case 0x2Au:
            result = vs(component) * vt(component);
            break;
        case 0x2Cu:
            result = vs(component) - vt(component);
            break;
        case 0x2Du:
            result = acc(component) - vs(component) * vt(component);
            break;
        case 0x2Eu:
        {
            static constexpr uint8_t left[4] = {1u, 2u, 0u, 3u};
            static constexpr uint8_t right[4] = {2u, 0u, 1u, 3u};
            result = component == 3u
                         ? 0.0L
                         : vs(left[component]) * vt(right[component]);
            break;
        }
        default:
            return false;
        }
    }
    return true;
}

uint8_t VU1Interpreter::normalizeFmacExactResult(float &value,
                                                  long double exactResult) const
{
    const bool negative = std::signbit(exactResult);
    const long double magnitude = std::fabs(exactResult);
    const long double maximum = static_cast<long double>(std::numeric_limits<float>::max());
    const long double minimum = static_cast<long double>(std::numeric_limits<float>::min());
    uint8_t flags = negative ? 0x2u : 0u;

    uint32_t bits = negative ? 0x80000000u : 0u;
    if (magnitude == 0.0L)
    {
        flags |= 0x1u;
        std::memcpy(&value, &bits, sizeof(value));
    }
    else if (magnitude > maximum)
    {
        flags |= 0x8u;
        bits |= 0x7F7FFFFFu;
        std::memcpy(&value, &bits, sizeof(value));
    }
    else if (magnitude < minimum)
    {
        flags |= 0x5u;
        std::memcpy(&value, &bits, sizeof(value));
    }

    return flags;
}

uint32_t VU1Interpreter::calculateFmacProductSticky(uint8_t dest) const
{
    uint32_t extraSticky = 0u;
    const uint32_t upper = m_currentUpperInstruction;
    const uint8_t op = static_cast<uint8_t>(upper & 0x3Fu);
    const uint8_t special = op >= 0x3Cu ? static_cast<uint8_t>((upper & 3u) | ((upper >> 4) & 0x7Cu)) : 0xFFu;
    const bool productSum =
        (op >= 0x08u && op <= 0x0Fu) ||
        op == 0x21u || op == 0x23u || op == 0x25u || op == 0x27u ||
        op == 0x29u || op == 0x2Du || op == 0x2Eu ||
        (special >= 0x08u && special <= 0x0Fu) ||
        special == 0x21u || special == 0x23u || special == 0x25u ||
        special == 0x27u || special == 0x29u || special == 0x2Du;
    if (!productSum)
        return 0u;

    const uint8_t fs = FS(upper);
    const uint8_t ft = FT(upper);
    for (uint32_t component = 0; component < 4u; ++component)
    {
        if ((dest & laneForComponent(component)) == 0u)
            continue;
        static constexpr uint8_t crossLeft[4] = {1u, 2u, 0u, 3u};
        static constexpr uint8_t crossRight[4] = {2u, 0u, 1u, 3u};
        const uint8_t leftComponent = op == 0x2Eu ? crossLeft[component] : static_cast<uint8_t>(component);
        const float left = normalizeOperand(m_state.vf[fs][leftComponent]);
        float right = 0.0f;
        if ((op >= 0x08u && op <= 0x0Fu) || (special >= 0x08u && special <= 0x0Fu))
        {
            right = normalizeOperand(m_state.vf[ft][(op >= 0x08u && op <= 0x0Fu ? op : special) & 3u]);
        }
        else if (op == 0x21u || op == 0x25u || special == 0x21u || special == 0x25u)
        {
            right = normalizeOperand(m_state.q);
        }
        else if (op == 0x23u || op == 0x27u || special == 0x23u || special == 0x27u)
        {
            right = normalizeOperand(m_state.i);
        }
        else if (op == 0x2Eu)
        {
            right = normalizeOperand(m_state.vf[ft][crossRight[component]]);
        }
        else
        {
            right = normalizeOperand(m_state.vf[ft][component]);
        }

        float product = left * right;
        const long double exactProduct = static_cast<long double>(left) * static_cast<long double>(right);
        const uint8_t productFlags = normalizeFmacExactResult(product, exactProduct);
        // Product-sum instructions report Z/S/U/O from the add/subtract result
        // as current flags, while every product condition accumulates into the
        // corresponding sticky flag.
        extraSticky |= productFlags & 0xFu;
    }
    return extraSticky;
}

void VU1Interpreter::updateFmacFlags(const uint8_t laneFlags[4], uint8_t dest,
                                     uint32_t extraSticky)
{
    if (dest == 0u)
        return;

    uint32_t mac = 0u;
    uint32_t status = 0u;
    for (uint32_t component = 0; component < 4u; ++component)
    {
        const uint8_t lane = laneForComponent(component);
        if ((dest & lane) == 0u)
            continue;

        const uint32_t flags = laneFlags[component];
        if ((flags & 0x1u) != 0u)
            mac |= lane;
        if ((flags & 0x2u) != 0u)
            mac |= static_cast<uint32_t>(lane) << 4;
        if ((flags & 0x4u) != 0u)
            mac |= static_cast<uint32_t>(lane) << 8;
        if ((flags & 0x8u) != 0u)
            mac |= static_cast<uint32_t>(lane) << 12;
        status |= flags;
    }

    FlagPipelineEntry *entry = allocFlagEntry();
    if (!entry)
    {
        reportReservedInstruction(true, 0xFFFFFFFFu);
        return;
    }

    entry->valid = true;
    entry->issueCycle = m_cycle;
    entry->readyCycle = readyAt(kFmacLatency, 4u);
    entry->mac = mac;
    entry->status = status;
    entry->extraSticky = extraSticky;
    entry->writesMac = true;
    entry->writesStatus = true;
}

// 12.2567: the fast path still normalises every active lane -- normalizeResult performs the same
// zero-flush, the same denormal-flush and the same +/-FLT_MAX overflow clamp on the float that
// normalizeFmacExactResult performs on the long double. What it skips is the double-precision
// re-execution of the operation, the double-precision re-multiply for the sticky bits, and the
// flag-pipeline entry -- i.e. exactly the work whose only consumer is a register this program
// never reads.
// 12.2790: applyFmacDest with the store removed. Every other effect -- lane normalisation, the
// fast-path gate, the flag-diff probe, updateFmacFlags and the sticky term -- is identical, so the
// only difference from the interpreter is that the caller owns the value.
// 12.3034: is THIS pair's flag write observable? Unknown programs and unbuilt sets answer
// yes -- the gate must fail closed, or a program whose set was never built loses its flags.
// 12.3046: the three halves TOGETHER. 12.3042 (direct writes) and 12.3044/45 (deferred walk)
// each failed alone, and 12.3045 diagnosed why: deferring the walk while STILL QUEUEING the
// writes leaves entries unretired, so calculatePairReadyCycle stalls and the interlock
// re-imports the walks. Queue nothing AND defer the walk AND skip the ready query, and there
// is nothing pending to stall on -- the feedback loop has no state to run on.
static inline bool traceFast(bool shadow)
{ return g_inTrace && (g_vutracebat == 2 || (g_vutracebat == 1 && shadow)); }

bool VU1Interpreter::flagObservableHere() const
{
    if (g_vuflaggate == 0) return true;
    if (g_vuflaggate == 1 && !m_diffShadow) return true;   // shadow arm only
    const unsigned u = (m_unit == Unit::VU1) ? 1u : 0u;
    if (!g_flagLiveValid[u]) return true;
    const uint32_t idx = m_state.pc / 8u;
    if (idx >= 2048u) return true;
    const bool live = g_flagLive[u][idx];
    if (live) ++g_flgKeep; else ++g_flgSkip;
    return live;
}

void VU1Interpreter::applyFmacDestNS(float *result, uint8_t dest)
{
    if ((g_vuFlagFast && !m_programReadsFlags) ||
        g_vuflagdead == 2 || (g_vuflagdead == 1 && m_diffShadow) ||   // 12.3032
        !flagObservableHere())                                        // 12.3034
    {
        for (uint32_t c = 0; c < 4u; ++c)
            if ((dest & laneForComponent(c)) != 0u)
            {
                uint32_t f = 0u;
                result[c] = normalizeResult(result[c], f);
            }
        return;
    }
    uint8_t laneFlags[4]{};
    normalizeFmacResult(result, dest, laneFlags);
    updateFmacFlags(laneFlags, dest, skipStickyHere() ? 0u : calculateFmacProductSticky(dest));
}

// 12.3180: price applyFmacDest -- the tail of execUpper: updateFmacFlags, the sticky
// product scan, and applyDest. execUpper is 18.22 ns/instr and normalizeFmacResult is only
// 1.30 of it (12.3179); this is the next-largest named piece.
void VU1Interpreter::applyFmacDest(float *dst, float *result, uint8_t dest)
{
    if (g_vuafdt == 0) { applyFmacDestImpl(dst, result, dest); return; }
    const auto _a0 = std::chrono::steady_clock::now();
    if (g_vuafdt == 1) applyFmacDestImpl(dst, result, dest);
    g_afdNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                   std::chrono::steady_clock::now() - _a0).count();
    ++g_afdN;
    if (g_vuafdt == 2) applyFmacDestImpl(dst, result, dest);
}

void VU1Interpreter::applyFmacDestImpl(float *dst, float *result, uint8_t dest)
{
    if ((g_vuFlagFast && !m_programReadsFlags) ||
        g_vuflagdead == 2 || (g_vuflagdead == 1 && m_diffShadow) ||   // 12.3032
        !flagObservableHere())                                        // 12.3034
    {
        for (uint32_t c = 0; c < 4u; ++c)
            if ((dest & laneForComponent(c)) != 0u)
            {
                uint32_t f = 0u;
                result[c] = normalizeResult(result[c], f);
            }
        applyDest(dst, result, dest);
        return;
    }
    if (g_vuflagt != 0)   // 12.3033
    {   const auto _f0 = std::chrono::steady_clock::now();
        uint8_t lf[4]{};
        if (g_vuflagt == 1)
        {   normalizeFmacResult(result, dest, lf);
            updateFmacFlags(lf, dest, skipStickyHere() ? 0u : calculateFmacProductSticky(dest)); }
        g_flgNs += (unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _f0).count();
        ++g_flgN;
        if (g_vuflagt == 2)
        {   normalizeFmacResult(result, dest, lf);
            updateFmacFlags(lf, dest, skipStickyHere() ? 0u : calculateFmacProductSticky(dest)); }
        applyDest(dst, result, dest);
        return;
    }
    uint8_t laneFlags[4]{};
    normalizeFmacResult(result, dest, laneFlags);
    if (g_vuFlagDiff)
    {
        g_vfdStickyCalls.fetch_add(1ull, std::memory_order_relaxed);
        if (calculateFmacProductSticky(dest) != 0u)
            g_vfdStickyNonZero.fetch_add(1ull, std::memory_order_relaxed);
    }
    updateFmacFlags(laneFlags, dest, skipStickyHere() ? 0u : calculateFmacProductSticky(dest));
    applyDest(dst, result, dest);
}

void VU1Interpreter::applyFmacDestAcc(float *result, uint8_t dest)
{
    if ((g_vuFlagFast && !m_programReadsFlags) ||
        g_vuflagdead == 2 || (g_vuflagdead == 1 && m_diffShadow) ||   // 12.3032
        !flagObservableHere())                                        // 12.3034
    {
        for (uint32_t c = 0; c < 4u; ++c)
            if ((dest & laneForComponent(c)) != 0u)
            {
                uint32_t f = 0u;
                result[c] = normalizeResult(result[c], f);
            }
        applyDestAcc(result, dest);
        return;
    }
    uint8_t laneFlags[4]{};
    normalizeFmacResult(result, dest, laneFlags);
    updateFmacFlags(laneFlags, dest, skipStickyHere() ? 0u : calculateFmacProductSticky(dest));
    applyDestAcc(result, dest);
}

// 12.3153: the flag/scalar pipeline queue calls, on the PS2X_VUFLGT counter.
void VU1Interpreter::queueFsset(uint16_t immediate)
{
    if (g_vuflgt == 0) { queueFssetImpl(immediate); return; }
    const auto _f0 = std::chrono::steady_clock::now();
    if (g_vuflgt == 1) queueFssetImpl(immediate);
    g_fqNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _f0).count();
    ++g_fqN;
    if (g_vuflgt == 2) queueFssetImpl(immediate);
}

void VU1Interpreter::queueFssetImpl(uint16_t immediate)
{
    for (FlagPipelineEntry &entry : m_flagPipeline)
    {
        if (entry.valid && entry.issueCycle == m_cycle)
            entry.writesStatus = false;
    }

    if (FlagPipelineEntry *e = allocFlagEntry())
    {
        e->valid = true;
        e->issueCycle = m_cycle;
        e->readyCycle = readyAt(kFmacLatency, 4u);
        e->status = static_cast<uint32_t>(immediate) & 0xFC0u;
        e->writesSticky = true;
        return;
    }
    reportReservedInstruction(false, 0xFFFFFFFEu);
}

// 12.3153: the flag/scalar pipeline queue calls, on the PS2X_VUFLGT counter.
void VU1Interpreter::queueClip(uint32_t clip)
{
    if (g_vuflgt == 0) { queueClipImpl(clip); return; }
    const auto _f0 = std::chrono::steady_clock::now();
    if (g_vuflgt == 1) queueClipImpl(clip);
    g_fqNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _f0).count();
    ++g_fqN;
    if (g_vuflgt == 2) queueClipImpl(clip);
}

void VU1Interpreter::queueClipImpl(uint32_t clip)
{
    m_workingClip = ((m_workingClip << 6) | (clip & 0x3Fu)) & 0xFFFFFFu;
    // S12.1533: CLIP -> FC* VISIBILITY DISTANCE, MADE TUNABLE FOR ONE EXPERIMENT.
    // S12.1532 narrowed the defect to how instructions are COMPOSED: the code and its matrix
    // constants are byte-identical to hardware and every instruction is individually spec-exact,
    // so what remains is WHEN each result becomes visible to the next. This is the top candidate:
    // if hardware publishes clip flags sooner than kFmacLatency (4), every FCAND in the game
    // reads the PREVIOUS vertex's flags. PS2X_CLIPLAT sets the distance; unset = unchanged.
    static const long s_clipLat = [] {
        const char *e = std::getenv("PS2X_CLIPLAT");
        return e != nullptr ? std::strtol(e, nullptr, 10) : -1L;
    }();
    const uint32_t clipLatency = (s_clipLat >= 0) ? (uint32_t)s_clipLat : kFmacLatency;
    {
        static unsigned long long s_clipCalls = 0ull, s_clipOverridden = 0ull;
        ++s_clipCalls;
        if (clipLatency != kFmacLatency) ++s_clipOverridden;
        if (s_clipCalls == 1ull || (s_clipCalls % 400000ull) == 0ull)
        {
            std::fprintf(stderr,
                         "\n[vulat] queueClip calls=%llu | clipLatency=%u (default %u)"
                         " overriddenCalls=%llu | accLatency=%u (default %u)\n",
                         s_clipCalls, clipLatency, (unsigned)kFmacLatency, s_clipOverridden,
                         vuAccLatency(kAccForwardLatency), (unsigned)kAccForwardLatency);
            std::fflush(stderr);
        }
    }
    if (FlagPipelineEntry *e = allocFlagEntry())
    {
        e->valid = true;
        e->issueCycle = m_cycle;
        e->readyCycle = readyAt(clipLatency, 2u);
        e->clip = m_workingClip;
        e->writesClip = true;
        return;
    }
    reportReservedInstruction(true, 0xFFFFFFFDu);
}

// 12.3153: the flag/scalar pipeline queue calls, on the PS2X_VUFLGT counter.
void VU1Interpreter::queueFcset(uint32_t clip)
{
    if (g_vuflgt == 0) { queueFcsetImpl(clip); return; }
    const auto _f0 = std::chrono::steady_clock::now();
    if (g_vuflgt == 1) queueFcsetImpl(clip);
    g_fqNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _f0).count();
    ++g_fqN;
    if (g_vuflgt == 2) queueFcsetImpl(clip);
}

void VU1Interpreter::queueFcsetImpl(uint32_t clip)
{
    m_workingClip = clip & 0xFFFFFFu;
    for (FlagPipelineEntry &entry : m_flagPipeline)
    {
        if (entry.valid && entry.issueCycle == m_cycle)
            entry.writesClip = false;
    }
    for (FlagPipelineEntry &entry : m_flagPipeline)
    {
        if (false) {}
    }
    if (FlagPipelineEntry *e = allocFlagEntry())
    {
        e->valid = true;
        e->issueCycle = m_cycle;
        e->readyCycle = readyAt(kFmacLatency, 4u);
        e->clip = m_workingClip;
        e->writesClip = true;
        return;
    }
    reportReservedInstruction(false, 0xFFFFFFFAu);
}

// 12.3153: the flag/scalar pipeline queue calls, on the PS2X_VUFLGT counter.
void VU1Interpreter::queueQ(float value, uint32_t latency, uint32_t statusDi)
{
    if (g_vuflgt == 0) { queueQImpl(value, latency, statusDi); return; }
    const auto _f0 = std::chrono::steady_clock::now();
    if (g_vuflgt == 1) queueQImpl(value, latency, statusDi);
    g_fqNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _f0).count();
    ++g_fqN;
    if (g_vuflgt == 2) queueQImpl(value, latency, statusDi);
}

void VU1Interpreter::queueQImpl(float value, uint32_t latency, uint32_t statusDi)
{
    // S12.1535: Q PIPELINE LATENCY, TUNABLE, WITH ITS FIRED-COUNTER IN THE SAME EDIT.
    // S12.1534 eliminated the clip-flag and ACC forwarding distances (all three arms bit-identical,
    // with the override PROVEN to fire) and noted that neither knob touches Q. DIV is queued at 7
    // cycles and RSQRT at 13; the DIV result feeds the perspective divide whose output S12.1518
    // measured as garbage. PS2X_QLAT overrides both; unset = unchanged.
    {
        static const long s_qLat = [] {
            const char *e = std::getenv("PS2X_QLAT");
            return e != nullptr ? std::strtol(e, nullptr, 10) : -1L;
        }();
        static unsigned long long s_calls = 0ull, s_overridden = 0ull;
        ++s_calls;
        const uint32_t requested = latency;
        if (s_qLat >= 0 && (uint32_t)s_qLat != latency)
        {
            latency = (uint32_t)s_qLat;
            ++s_overridden;
        }
        if (s_calls == 1ull || (s_calls % 400000ull) == 0ull)
        {
            std::fprintf(stderr,
                         "\n[qlat] queueQ calls=%llu | latency=%u (requested %u)"
                         " **overriddenCalls=%llu**\n",
                         s_calls, latency, requested, s_overridden);
            std::fflush(stderr);
        }
    }
    uint32_t ignoredFlags = 0u;
    value = normalizeResult(value, ignoredFlags);
    m_fdiv.valid = true;
    m_fdiv.readyCycle = readyAt(latency, 2u);
    m_fdiv.value = value;
    m_fdiv.statusDi = statusDi & 0x30u;
}

// 12.3153: the flag/scalar pipeline queue calls, on the PS2X_VUFLGT counter.
void VU1Interpreter::queueP(float value, uint32_t latency)
{
    if (g_vuflgt == 0) { queuePImpl(value, latency); return; }
    const auto _f0 = std::chrono::steady_clock::now();
    if (g_vuflgt == 1) queuePImpl(value, latency);
    g_fqNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _f0).count();
    ++g_fqN;
    if (g_vuflgt == 2) queuePImpl(value, latency);
}

void VU1Interpreter::queuePImpl(float value, uint32_t latency)
{
    uint32_t ignoredFlags = 0u;
    value = normalizeResult(value, ignoredFlags);
    for (ScalarPipelineEntry &entry : m_efu)
    {
        if (!entry.valid)
        {
            entry.valid = true;
            entry.readyCycle = readyAt(latency, 2u);
            entry.value = value;
            // EFU throughput is one cycle shorter than result visibility.
            m_efuResourceReady = m_cycle + (latency > 0u ? latency - 1u : 0u);
            return;
        }
    }
    reportReservedInstruction(false, 0xFFFFFFF9u);
}

// 12.3152: the other three write-back calls, on the same VUWBT counter as queueVfWrite.
void VU1Interpreter::queueStore(uint32_t address, const uint32_t words[4], uint8_t laneMask)
{
    if (g_vuwbt == 0) { queueStoreImpl(address, words, laneMask); return; }
    const auto _w0 = std::chrono::steady_clock::now();
    if (g_vuwbt == 1) queueStoreImpl(address, words, laneMask);
    g_wbNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _w0).count();
    ++g_wbN;
    if (g_vuwbt == 2) queueStoreImpl(address, words, laneMask);
}

void VU1Interpreter::queueStoreImpl(uint32_t address, const uint32_t words[4], uint8_t laneMask)
{
    // S12.1552: WHO WRITES QWORD 85? S12.1551 found vf9 -- a clip-matrix column -- is loaded from
    // qword 85, and S12.1548 showed 85 is NOT in the VIF-uploaded set, so VU1 computes it. Every VU
    // store routes through here, so this names the instruction and the value. Gated on the
    // generation (a pc is meaningless without one, S12.1526) and counting unconditionally first.
    {
        if (g_vuq85)
        {
            static unsigned long long s_all = 0ull, s_hit = 0ull;
            ++s_all;
            g_pcRingOn = true;   // S12.1556: arm the ring once the qw85 probe is enabled
            const uint32_t qw = address / 16u;
            if (qw == 85u && (long)m_cachedCodeGeneration == 10L)
            {
                ++s_hit;
                if (s_hit == 1ull)
                {
                    // S12.1556: the last 64 executed pcs, oldest first, ending with the pair that
                    // performed this store. Its final entry is the store's TRUE address.
                    std::fprintf(stderr, "\n[pcring] control flow into the qw85 store (oldest first):\n  ");
                    const uint32_t n = (g_pcRingPos < 64u) ? g_pcRingPos : 64u;
                    for (uint32_t i = 0u; i < n; ++i)
                    {
                        const uint32_t idx = (g_pcRingPos - n + i) & 63u;
                        std::fprintf(stderr, " 0x%X", g_pcRing[idx]);
                        if (((i + 1u) % 16u) == 0u) std::fprintf(stderr, "\n  ");
                    }
                    std::fprintf(stderr, "\n[pcring] m_state.pc reported by the probe = 0x%X\n", m_state.pc);
                    std::fflush(stderr);
                }
                if (s_hit <= 10ull || (s_hit % 500ull) == 0ull)
                    std::fprintf(stderr,
                                 "\n[qw85] stores=%llu **writesToQw85=%llu** | gen=%llu pc=0x%X"
                                 " lanes=0x%X | value=%08X %08X %08X %08X\n",
                                 s_all, s_hit, (unsigned long long)m_cachedCodeGeneration,
                                 m_state.pc, (unsigned)laneMask,
                                 words[0], words[1], words[2], words[3]);
            }
            if ((s_all % 4000000ull) == 0ull)
            {
                std::fprintf(stderr, "\n[qw85] stores=%llu writesToQw85=%llu (gen10 only)\n",
                             s_all, s_hit);
                std::fflush(stderr);
            }
        }
    }
    // S12.1515: WHO SETS BIT 15? FTOI4 provably computes the DRAW constant 0x0FF0 every time and
    // NEVER 0x8FF0 (S12.1514b: 800,000 lanes, mask count 0), yet 276,813 of 279,192 vertex qwords
    // in VU data memory carry 0x8FF0. The bit is therefore set between the conversion and the
    // store. Every VU store routes through here, so this names the instruction that writes it.
    // Unconditional lane counter first (rule cmxli), match second.
    {
        static const bool s_on = [] {
            const char *e = std::getenv("PS2X_STPC");
            return e != nullptr && e[0] != '0';
        }();
        if (s_on)
        {
            static unsigned long long s_stores = 0ull, s_mask = 0ull, s_draw = 0ull;
            static uint32_t s_pc[10] = {0u}; static unsigned long long s_cnt[10] = {0ull};
            // S12.1516: split each pc/lanemask slot into DRAW and MASK, and aggregate separately
            // over stores that ACTUALLY WRITE W (laneMask & 1). The previous version counted
            // words[3] even for XYZ-only (mask 0xE) stores, where that word is never written --
            // so its ~50/50 split was an artefact of counting a slot nobody stores.
            static unsigned long long s_cntM[10] = {0ull};
            static unsigned long long s_wDraw = 0ull, s_wMask = 0ull;
            static uint8_t s_lm[10] = {0u};
            ++s_stores;
            const uint32_t w = words[3];
            if ((w & 0xFFFFu) == 0x8FF0u || (w & 0xFFFFu) == 0x0FF0u)
            {
                if ((w & 0xFFFFu) == 0x8FF0u) ++s_mask; else ++s_draw;
                const uint32_t pc = m_state.pc;
                unsigned slot = 10u;
                for (unsigned i = 0u; i < 10u; ++i)
                    if ((s_cnt[i] | s_cntM[i]) != 0ull && s_pc[i] == pc && s_lm[i] == laneMask) { slot = i; break; }
                if (slot == 10u)
                    for (unsigned i = 0u; i < 10u; ++i)
                        if ((s_cnt[i] | s_cntM[i]) == 0ull) { s_pc[i] = pc; s_lm[i] = laneMask; slot = i; break; }
                const bool isMask = ((w & 0xFFFFu) == 0x8FF0u);
                if (slot < 10u) { if (isMask) ++s_cntM[slot]; else ++s_cnt[slot]; }
                if ((laneMask & 1u) != 0u) { if (isMask) ++s_wMask; else ++s_wDraw; }
                // S12.1518: THE ADC STORE IS `ISW.w VI15, -1(VI10)` AT pc 0xA78, AND EIGHT
                // INSTRUCTIONS EARLIER pc 0xA38 IS `FCAND VI01, 0x03FFFF` -- the 18-bit (three
                // vertex) clip test. So the clip register IS the decider. Print it, its FCAND
                // result VI01, and the stored value VI15, at the store itself. Unconditional
                // counters first (rule cmxli): clipZero/clipNonZero over EVERY W-lane store.
                if ((laneMask & 1u) != 0u)
                {
                    static unsigned long long s_cz = 0ull, s_cnz = 0ull, s_v1set = 0ull, s_n = 0ull;
                    const uint32_t clip = m_state.clip & 0xFFFFFFu;
                    if (clip == 0u) ++s_cz; else ++s_cnz;
                    if ((m_state.vi[1] & 0xFFFFu) != 0u) ++s_v1set;
                    if (++s_n <= 3ull || (s_n % 20000ull) == 0ull)
                    {
                        std::fprintf(stderr,
                                     "\n[clipst] wStores=%llu | **clip==0=%llu clip!=0=%llu** VI01set=%llu"
                                     " | now: pc=0x%X clip=0x%06X VI01=%d VI15=0x%04X stored=0x%08X\n",
                                     s_n, s_cz, s_cnz, s_v1set, m_state.pc, clip,
                                     (int)(int16_t)m_state.vi[1], (unsigned)(m_state.vi[15] & 0xFFFFu), w);
                        std::fflush(stderr);
                    }
                }
                // S12.1517: ONE-SHOT MICROCODE DUMP around the instruction that writes ADC=1.
                // pc 0xA78 stores the mask value into the W lane 37,824 times and the draw value
                // ZERO times, so whatever supplies its source register is the whole bug. Dump the
                // surrounding microprogram once so it can be disassembled directly.
                if (isMask && (laneMask & 1u) != 0u && m_cachedVuCode != nullptr)
                {
                    static bool s_done = false;
                    if (!s_done)
                    {
                        s_done = true;
                        const uint32_t lo = (pc > 0x140u) ? (pc - 0x140u) : 0u;
                        const uint32_t hi = (pc + 0x60u < m_cachedCodeSize) ? (pc + 0x60u) : m_cachedCodeSize;
                        std::fprintf(stderr, "\n[vucode] **gen=%llu** storePc=0x%X codeSize=%u dumping 0x%X..0x%X\n",
                                     (unsigned long long)m_cachedCodeGeneration, pc, m_cachedCodeSize, lo, hi);
                        for (uint32_t a = lo & ~7u; a + 8u <= hi; a += 8u)
                        {
                            uint32_t w0 = 0u, w1 = 0u;
                            std::memcpy(&w0, m_cachedVuCode + a, 4u);
                            std::memcpy(&w1, m_cachedVuCode + a + 4u, 4u);
                            std::fprintf(stderr, "[vucode] 0x%04X  lower=0x%08X  upper=0x%08X%s\n",
                                         a, w0, w1, (a == pc) ? "   <<<< ADC STORE" : "");
                        }
                        std::fflush(stderr);
                    }
                }
            }
            if (s_stores <= 4ull || (s_stores % 200000ull) == 0ull)
            {
                std::fprintf(stderr,
                             "\n[stpc] **stores=%llu** wMask(0x8FF0)=%llu wDraw(0x0FF0)=%llu"
                             " | **W-LANE STORES ONLY: draw=%llu mask=%llu** | pc/lanemask draw:mask =",
                             s_stores, s_mask, s_draw, s_wDraw, s_wMask);
                for (unsigned i = 0u; i < 10u; ++i)
                    if ((s_cnt[i] | s_cntM[i]) != 0ull)
                        std::fprintf(stderr, " 0x%X/m%X=%llu:%llu", s_pc[i], (unsigned)s_lm[i], s_cnt[i], s_cntM[i]);
                std::fprintf(stderr, "\n");
                std::fflush(stderr);
            }
        }
    }
    for (PendingStore &store : m_storePipeline)
    {
        if (!store.valid)
        {
            store.valid = true;
            ++m_storeLive; // 12.2679
            store.readyCycle = readyAt(1u, 2u);
            store.address = address;
            store.laneMask = laneMask;
            std::copy(words, words + 4, store.words.begin());
            g_vuStoreOk.fetch_add(1ull, std::memory_order_relaxed);   // S12.1512
            return;
        }
    }
    g_vuStoreDrop.fetch_add(1ull, std::memory_order_relaxed);         // S12.1512: PIPELINE FULL
    reportReservedInstruction(false, 0xFFFFFFFCu);
}

// 12.3150: price the WRITE-BACK phase (queueVfWrite is its dominant call, 6199/6207/6219).
// Never measured; it is part of the 35.93 ns still unattributed in the step loop (12.3149).
void VU1Interpreter::queueVfWrite(uint8_t reg, uint8_t laneMask, const float value[4], uint32_t latency)
{
    if (g_vuwbt == 0) { queueVfWriteImpl(reg, laneMask, value, latency); return; }
    const auto _w0 = std::chrono::steady_clock::now();
    if (g_vuwbt == 1) queueVfWriteImpl(reg, laneMask, value, latency);
    g_wbNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _w0).count();
    ++g_wbN;
    if (g_vuwbt == 2) queueVfWriteImpl(reg, laneMask, value, latency);
}

void VU1Interpreter::queueVfWriteImpl(uint8_t reg, uint8_t laneMask,
                                  const float value[4], uint32_t latency)
{
    // 12.3029: RAII -- queueVfWrite has early returns (the VUFASTVF fast path among them),
    // and a probe that misses a return path under-reports exactly the path that is fastest.
    struct QvwT {
        std::chrono::steady_clock::time_point t0; bool on;
        ~QvwT() { if (!on) return;
                  g_qvwNs += (unsigned long long)std::chrono::duration_cast<
                      std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t0).count();
                  ++g_qvwN; }
    } qvwT_{std::chrono::steady_clock::now(), g_vuscaf == 1};
    if (g_vuscaf == 2)   // control: same two reads, empty region, then fall through
    { const auto _q0 = std::chrono::steady_clock::now();
      g_qvwNs += (unsigned long long)std::chrono::duration_cast<
          std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _q0).count();
      ++g_qvwN; }
    // S12.1523: NAME THE ISSUING INSTRUCTION. The S12.1522 value-watch showed vf3.w going
    // 1000.0 -> 0.0 at the pair at pc 0x828, but that pair decodes to `MULA ACC, vf1, vf1z | NOP`,
    // which cannot write vf3 -- so the write is a QUEUED entry committing there, issued earlier.
    // Log the issue site, with the lane mask and the value, at the moment it is queued.
    if (reg == 3u)
    {
        if (g_vuq3)
        {
            static unsigned long long s_q = 0ull;
            // S12.1523b: first-40 sampling is rule (iii). Head + period, and stamp the CYCLE so
            // this probe and the value-watch can be correlated against each other.
            static const long s_qGen = [] {
                const char *e = std::getenv("PS2X_VF3GEN");
                return e != nullptr ? std::strtol(e, nullptr, 10) : -1L;
            }();
            const bool genOk = (s_qGen < 0) || ((long)m_cachedCodeGeneration == s_qGen);
            if ((laneMask & 1u) != 0u && genOk) ++s_q;
            if ((laneMask & 1u) != 0u && genOk && (s_q <= 6ull || (s_q % 400ull) == 0ull))
                std::fprintf(stderr,
                             "\n[vf3q] wQueues=%llu **gen=%llu** cyc=%llu pc=0x%X lanes=0x%X lat=%u value=(%.4f, %.4f, %.4f, **%.4f**)\n",
                             s_q, (unsigned long long)m_cachedCodeGeneration,
                             (unsigned long long)m_cycle, m_state.pc, (unsigned)laneMask, latency,
                             (double)value[0], (double)value[1], (double)value[2], (double)value[3]);
        }
    }
    if (reg == 0u || laneMask == 0u)
        return;
    // 12.2625: publish directly. Commit applies latest-write-wins per component, and immediate
    // writes apply in issue order, so the final value matches; what this DOES change is intra-pair
    // ordering against the upperVfShadowReg / suppressedLowerVf logic. The differential decides.
    if (g_vufastvf == 2 || (g_vufastvf == 1 && m_diffShadow))
    {
        for (uint32_t component = 0; component < 4u; ++component)
            if ((laneMask & laneForComponent(component)) != 0u)
                m_state.vf[reg][component] = value[component];
        return;
    }
    for (size_t vfSlot = 0; vfSlot < m_vfWritePipeline.size(); ++vfSlot)
    {
        PendingVfWrite &write = m_vfWritePipeline[vfSlot];
        if (!write.valid)
        {
            write = {};
            write.valid = true;
            m_vfMask |= (uint16_t)(1u << vfSlot);   // 12.2871
            ++m_vfLive;   // 12.2801
            write.readyCycle = readyAt(latency, 1u);
            write.sequence = ++m_nextWriteSequence;
            write.reg = reg;
            write.laneMask = laneMask;
            std::copy(value, value + 4, write.value.begin());
            for (uint32_t component = 0; component < 4u; ++component)
            {
                if ((laneMask & laneForComponent(component)) != 0u)
                    m_vfLatestWrite[reg][component] = write.sequence;
            }
            return;
        }
    }
    reportReservedInstruction(false, 0xFFFFFFF7u);
}

// 12.3152: the other three write-back calls, on the same VUWBT counter as queueVfWrite.
void VU1Interpreter::queueViWrite(uint8_t reg, int32_t value, uint32_t latency)
{
    if (g_vuwbt == 0) { queueViWriteImpl(reg, value, latency); return; }
    const auto _w0 = std::chrono::steady_clock::now();
    if (g_vuwbt == 1) queueViWriteImpl(reg, value, latency);
    g_wbNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _w0).count();
    ++g_wbN;
    if (g_vuwbt == 2) queueViWriteImpl(reg, value, latency);
}

void VU1Interpreter::queueViWriteImpl(uint8_t reg, int32_t value, uint32_t latency)
{
    if (reg == 0u)
        return;
    for (PendingViWrite &write : m_viWritePipeline)
    {
        if (!write.valid)
        {
            write = {};
            write.valid = true;
            ++m_viLive;    // 12.2679
            write.readyCycle = readyAt(latency, 2u);
            write.sequence = ++m_nextWriteSequence;
            write.reg = reg;
            write.value = value;
            m_viLatestWrite[reg] = write.sequence;
            return;
        }
    }
    reportReservedInstruction(false, 0xFFFFFFF6u);
}

// 12.3152: the other three write-back calls, on the same VUWBT counter as queueVfWrite.
void VU1Interpreter::queueAccWrite(uint8_t laneMask, const float value[4], uint32_t latency)
{
    if (g_vuwbt == 0) { queueAccWriteImpl(laneMask, value, latency); return; }
    const auto _w0 = std::chrono::steady_clock::now();
    if (g_vuwbt == 1) queueAccWriteImpl(laneMask, value, latency);
    g_wbNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _w0).count();
    ++g_wbN;
    if (g_vuwbt == 2) queueAccWriteImpl(laneMask, value, latency);
}

void VU1Interpreter::queueAccWriteImpl(uint8_t laneMask, const float value[4], uint32_t latency)
{
    if (laneMask == 0u)
        return;
    for (PendingAccWrite &write : m_accWritePipeline)
    {
        if (!write.valid)
        {
            write = {};
            write.valid = true;
            ++m_accLive;   // 12.2679
            write.readyCycle = readyAt(latency, 2u);
            write.sequence = ++m_nextWriteSequence;
            write.laneMask = laneMask;
            std::copy(value, value + 4, write.value.begin());
            for (uint32_t component = 0; component < 4u; ++component)
            {
                if ((laneMask & laneForComponent(component)) != 0u)
                    m_accLatestWrite[component] = write.sequence;
            }
            return;
        }
    }
    reportReservedInstruction(true, 0xFFFFFFF5u);
    if ((g_vubook & 256) != 0) m_commitBound = m_cycle + 1ull;   // 12.3162
}

void VU1Interpreter::recomputePipeMinReady()
{
    uint64_t m = ~0ull;
    for (const FlagPipelineEntry &e : m_flagPipeline)   if (e.valid && e.readyCycle < m) m = e.readyCycle;
    for (const PendingStore &e : m_storePipeline)       if (e.valid && e.readyCycle < m) m = e.readyCycle;
    for (const PendingVfWrite &e : m_vfWritePipeline)   if (e.valid && e.readyCycle < m) m = e.readyCycle;
    for (const PendingViWrite &e : m_viWritePipeline)   if (e.valid && e.readyCycle < m) m = e.readyCycle;
    for (const PendingAccWrite &e : m_accWritePipeline) if (e.valid && e.readyCycle < m) m = e.readyCycle;
    if (m_fdiv.valid && m_fdiv.readyCycle < m) m = m_fdiv.readyCycle;
    for (const ScalarPipelineEntry &e : m_efu)          if (e.valid && e.readyCycle < m) m = e.readyCycle;
    m_pipeMinReady = m;
}

uint64_t VU1Interpreter::readyAt(uint32_t latency, uint32_t cat) const
{
    uint64_t r;
    if (g_inTrace && (g_vutrace == 2 || (g_vutrace == 1 && m_diffShadow)))
        r = m_cycle;                               // 12.3031: the trace's compile-time schedule
    else if ((g_vulat0always & (int)cat) != 0)     r = m_cycle;
    else if (m_diffShadow && (g_vulat0 & (int)cat) != 0) r = m_cycle;
    else                                           r = m_cycle + latency;
    // 12.3112: m_pipeMinReady has EXACTLY ONE reader -- the watermark early-out, which needs
    // g_vuwatermark != 0 and is off by default (12.3083 measured it losing 24 ns/instr when
    // enabled, because the rescan it needs costs more than the walks it skips). Maintaining a
    // bound nobody reads is dead work on every readyAt call. Same shape as the flag gate.
    if (((g_vubook & 2) == 0 || g_vuwatermark != 0) && r < m_pipeMinReady) m_pipeMinReady = r;   // 12.3112
    if ((g_vubook & 256) != 0 && r < m_commitBound) m_commitBound = r;   // 12.3162
    m_commitDirty = true;                          // 12.2696: something is now scheduled
    return r;
}

// 12.2692: =1 arms the ring on the SHADOW arm only, so the differential adjudicates it; =2 always.
// Same convention as g_vuwatermark and g_vuskipempty.
bool VU1Interpreter::useFlagFifo() const
{
    // The ring retires strictly in issue order, which is only equivalent to the scan when
    // readyCycle is non-decreasing in issue order. That holds while every writer uses the same
    // latency; PS2X_VUCLIPLAT can break it, so the ring refuses to arm when it is overridden.
    static const bool s_latOk = [] {
        const char *e = std::getenv("PS2X_VUCLIPLAT");
        return e == nullptr || (uint32_t)std::atoi(e) == kFmacLatency;
    }();
    if (!s_latOk) return false;
    return g_vuflagfifo == 2 || (g_vuflagfifo == 1 && m_diffShadow);
}

// The scanned path allocates FIRST-FIT, so when the shadow arm inherits its state the valid entries
// sit in arbitrary slots and the ring cursors mean nothing. Pack them into issue order -- the order
// the ring retires them in, and the order g_vuord exists to impose -- and set the cursors to match.
// ⛔ 12.2692: THE RING'S FIRST CUT CONVERTED ONE WRITER AND THERE ARE FOUR.
// I grepped `writesMac` and concluded "exactly ONE insertion site". The other three set
// writesSticky / writesClip and allocated first-fit into slots the ring knew nothing about, so
// their entries never retired: VU1 semantics broke and the game froze at the logo (vramHash
// identical across presents 400/500/600). Every writer now goes through this one allocator.
VU1Interpreter::FlagPipelineEntry *VU1Interpreter::allocFlagEntry()
{
    if (useFlagFifo())
    {
        if ((m_flagTail - m_flagHead) >= kMaxFlagEntries) return nullptr;
        FlagPipelineEntry *e = &m_flagPipeline[m_flagTail++ % kMaxFlagEntries];
        *e = {};
        ++m_flagLive;   // 12.3084
        return e;
    }
    for (FlagPipelineEntry &cand : m_flagPipeline)
        if (!cand.valid) { cand = {}; ++m_flagLive; return &cand; }   // 12.3084
    return nullptr;
}

void VU1Interpreter::rebuildFlagFifo()
{
    FlagPipelineEntry tmp[kMaxFlagEntries];
    uint32_t n = 0u;
    for (const FlagPipelineEntry &e : m_flagPipeline)
        if (e.valid) tmp[n++] = e;
    for (uint32_t i = 1u; i < n; ++i)          // insertion sort by issueCycle, n <= 8
    {
        FlagPipelineEntry k = tmp[i];
        uint32_t j = i;
        while (j > 0u && tmp[j - 1u].issueCycle > k.issueCycle) { tmp[j] = tmp[j - 1u]; --j; }
        tmp[j] = k;
    }
    m_flagPipeline = {};
    for (uint32_t i = 0u; i < n; ++i) m_flagPipeline[i] = tmp[i];
    m_flagHead = 0u;
    m_flagTail = n;
}

// 12.3114: 12.3113's lesson applied to the other per-cycle call. VUANYPEND's O(1) test is
// CALLEE-side, so advanceOneCycle pays the register-clobber barrier ~24M times to reach a
// function that declines ~49% of them. Hoist the identical test to the call site. The callee
// clears m_commitDirty BEFORE its early-out, so the call site must do that too, and it must
// defer to the callee whenever any commit diagnostic is live (they count calls we would skip).
// 12.3115: the interleaved A/B instrument flips knob bits mid-run from the present hook.
// Defined out here because g_vubook lives in an anonymous namespace and cannot be extern'd.
// 12.3116: let the interleaved instrument flip the BANKED knobs too, so every sub-0.5 ms
// claim in PLAN.md can be re-adjudicated against a real error bar. Arm B forces the knob OFF;
// arm A restores whatever it was at startup. The defaults are captured on first call, which is
// before any flip, so a restore is always exact.
void ps2xVuAbApply(int sel, int arm)
{
    static const int d1 = g_vuanypend,  d2 = g_vunopskip, d3 = g_vufmacfast,
                     d4 = g_vuflaggate, d5 = g_vutracebat;
    const bool off = (arm != 0);
    switch (sel)
    {
    case 1: g_vuanypend  = off ? 0 : d1; break;
    case 2: g_vunopskip  = off ? 0 : d2; break;
    case 3: g_vufmacfast = off ? 0 : d3; break;
    case 4: g_vuflaggate = off ? 0 : d4; break;
    case 5: g_vutracebat = off ? 0 : d5; break;
    // 12.3128: sel 7 = ALL FIVE AT ONCE. Three banked numbers have now been cut down by the
    // proper instrument, so the question is no longer "what is each worth" but "is the
    // session's claimed 2.51 ms aggregate real at all".
    // 12.3130: sel 8 = the per-pair EMITTER itself (vu1gen.py's 452-case switch). 12.2866
    // called it "byte-exact but times at PARITY" on the pre-12.3115 instrument. Arm A turns
    // it ON, arm B leaves the interpreter -- so a NEGATIVE reading means the emitter wins.
    case 8: g_vurecomp = off ? 0 : 2; break;
    // 12.3145: sel 12 prices the BENCHMARK INSTRUMENT itself -- PS2X_VURATE gates an atomic
    // fetch_add per interpreted pair plus the XgkScope clock reads. ship.bat does not set it.
    // Arm A = instrument OFF (what ships), arm B = ON (what every measurement has carried).
    case 12: g_vuvurate = off; break;
    // 12.3208c: sel 14 = THE 12.3207 FIX ITSELF. Arm A = trace path live (what the fix gives),
    // arm B = g_traceProgOk forced false (what every player has been running). NEGATIVE wins.
    case 14: { extern bool g_traceSuppress; g_traceSuppress = off; } break;
    // 12.3210: sel 15 = THE 12.3209 VU0 FIX. Arm A = key published (8 rebuilds), arm B = stale
    // (632). 12.3209 estimated 0.05-0.1 ms/present by arithmetic and refused to bank it.
    case 15: { extern bool g_vu0KeyStale; g_vu0KeyStale = off; } break;
    // 12.3214: sel 16 = BLOCK-LITE. Arm A = the per-window decision (hoisted), arm B = the
    // per-pair block 12.3213 measured at 23.29 ns/pair. NEGATIVE means the hoist wins.
    case 16: { extern int g_vublk2; g_vublk2 = off ? 0 : 1; } break;
    // 12.3216: sel 17 = BLOCK-LITE II, the WHOLE change: arm B re-derives traceFast() at all five
    // consumers AND takes the two-array stall test, so the A/B prices what was actually built.
    case 17: { extern int g_vublk3; g_vublk3 = off ? 0 : 1; } break;
    // 12.3222: sel 18 = THE GENERATED BLOCKS. Arm A runs them in BOTH diff arms (mode 2, i.e.
    // production), arm B is the pure interpreter. NEGATIVE means the recompiled code wins.
    // Only legitimate now that mode 1 reports state=0 gif=0 pkts=0 cycles=0 over 1,228,436
    // generated pairs, with fault=1 confirming the harness still convicts.
    case 18: { extern int g_vublockgen; g_vublockgen = off ? 0 : 2; } break;
    // 12.3204: sel 13 = TRACE COVERAGE. 12.3203 priced the 24% of pairs outside armed windows
    // at 44.87 ns/pair each = 0.495 ms/present, and MINLEN is the knob that admits them.
    // Arm A = MINLEN 2 (wider coverage), arm B = MINLEN 4 (banked) -- NEGATIVE means wider wins.
    // The window set is rebuilt on every flip, so each arm runs on its own schedule.
    case 13:
        {   extern bool g_traceWinBuilt;
            static const int s_cand = [] { const char *e = std::getenv("PS2X_VUABMINLEN");
                                          return e == nullptr ? 2 : std::atoi(e); }();
            const int want = off ? 4 : s_cand;
            if (g_vutraceminlen != want) { g_vutraceminlen = want; g_traceWinBuilt = false; } }
        break;
    case 7:
        g_vuanypend  = off ? 0 : d1;
        g_vunopskip  = off ? 0 : d2;
        g_vufmacfast = off ? 0 : d3;
        g_vuflaggate = off ? 0 : d4;
        g_vutracebat = off ? 0 : d5;
        break;
    default: break;
    }
}

void ps2xVuJumpCensus()
{
    if (!g_vujumpc) return;
    std::fprintf(stderr,
        "%c[vujump] advanceTo calls=%llu cycles=%llu | IDLE calls=%llu (%.1f%%) cycles=%llu (%.1f%%)"
        "  span hist 0,1,2,4,8,16,32,64+: %llu %llu %llu %llu %llu %llu %llu %llu"
        "%c[vujump] flushPipelines calls=%llu cycles=%llu | pipelinesPending calls=%llu"
        " (each walks FIVE arrays)%c",
        10, g_jtCalls, g_jtCycles, g_jtIdleCalls,
        g_jtCalls ? 100.0 * (double)g_jtIdleCalls / (double)g_jtCalls : 0.0,
        g_jtIdleCycles, g_jtCycles ? 100.0 * (double)g_jtIdleCycles / (double)g_jtCycles : 0.0,
        g_jtHist[0], g_jtHist[1], g_jtHist[2], g_jtHist[3],
        g_jtHist[4], g_jtHist[5], g_jtHist[6], g_jtHist[7],
        10, g_fpCalls, g_fpCycles, g_ppCalls, 10);
}

int ps2xVuGetBook() { return g_vubook; }
void ps2xVuSetBook(int v) { g_vubook = v; }

bool VU1Interpreter::commitSkippable() const
{
    if ((g_vubook & 4) == 0) return false;
    if (g_vunocommit || g_vuocc || g_vucmtt != 0 || g_vucmt != 0) return false;
    if (g_vuanypend != 2) return false;
    return (m_storeLive | m_vfLive | m_viLive | m_accLive | m_flagLive) == 0u
           && !m_fdiv.valid && !m_efu[0].valid && !m_efu[1].valid;
}

// 12.3154: a REAL control arm for commitReadyPipelines. 12.3140 showed PS2X_VUCMTT's two
// arms both time the same region (they swap labels, not work), so its 6.70 ns has been INFERRED
// in every table since. PS2X_VUCMT2 uses the wrapper shape that has worked eight times.
void VU1Interpreter::commitReadyPipelines()
{
    if (g_vucmt2 == 0) { commitReadyPipelinesImpl(); return; }
    const auto _c0 = std::chrono::steady_clock::now();
    if (g_vucmt2 == 1) commitReadyPipelinesImpl();
    g_c2Ns += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _c0).count();
    ++g_c2N;
    if (g_vucmt2 == 2) commitReadyPipelinesImpl();
}

void VU1Interpreter::commitReadyPipelinesImpl()
{
    if (g_vunocommit) return;   // 12.2626 sizing arm -- diagnostic only
    // 12.3040: outcome-split timing. The live counters are the cheap signature -- if none of
    // them moved, nothing retired from the gated pipelines.
    const bool cmtT = (g_vucmtt != 0);
    const uint32_t liveBefore = cmtT ? (m_storeLive + m_vfLive + m_viLive + m_accLive) : 0u;
    const auto _c0 = cmtT ? std::chrono::steady_clock::now()
                          : std::chrono::steady_clock::time_point{};
    struct CmtT {
        VU1Interpreter *self; bool on; uint32_t before;
        std::chrono::steady_clock::time_point t0;
        ~CmtT() {
            if (!on) return;
            const unsigned long long d = (g_vucmtt == 2) ? 0ull :
                (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - t0).count();
            const unsigned long long probe = (g_vucmtt == 2) ?
                (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - t0).count() : 0ull;
            const uint32_t after = self->m_storeLive + self->m_vfLive +
                                  self->m_viLive + self->m_accLive;
            if (after != before) { g_cwNs += d + probe; ++g_cwN; }
            else                 { g_cnNs += d + probe; ++g_cnN; }
        }
    } cmtT_{this, cmtT, liveBefore, _c0};
    m_commitDirty = false;      // 12.2696: after this, everything ready at m_cycle is committed
    if (g_vuocc)
    {
        ++g_occN;
        bool anyFlag = false, anyStore = false, anyVi = false, anyAcc = false;
        bool anyVf = false;   // 12.2795: the one pipeline [vuocc] never reported
        for (const FlagPipelineEntry &e : m_flagPipeline)   if (e.valid) { anyFlag = true; break; }
        for (const PendingStore &e : m_storePipeline)       if (e.valid) { anyStore = true; break; }
        for (const PendingViWrite &e : m_viWritePipeline)   if (e.valid) { anyVi = true; break; }
        for (const PendingAccWrite &e : m_accWritePipeline) if (e.valid) { anyAcc = true; break; }
        for (const PendingVfWrite &e : m_vfWritePipeline)   if (e.valid) { anyVf = true; break; }
        if (!anyFlag)  ++g_occEmpty[0];
        if (!anyStore) ++g_occEmpty[1];
        if (!anyVi)    ++g_occEmpty[2];
        if (!anyAcc)   ++g_occEmpty[3];
        if (!anyVf)    ++g_occEmpty[4];
    }
    // 12.2648: nothing pending can be ready yet -- skip all four walks.
    // 12.2648: =1 skips on the SHADOW ARM ONLY so the differential can adjudicate the bound
    // itself; =2 always. The bound is maintained on both arms either way.
    if (g_vuanypend == 2 || (g_vuanypend == 1 && m_diffShadow))   // 12.3084: O(1) watermark
    {
        const bool anyPend = (m_storeLive | m_vfLive | m_viLive | m_accLive | m_flagLive) != 0u
                             || m_fdiv.valid || m_efu[0].valid || m_efu[1].valid;
        if (!anyPend) { ++g_apSkip; return; }
        ++g_apRun;
    }
    // 12.3162: THE COMMIT BOUND. A completed walk commits everything ready at m_cycle, so the
    // next thing that can retire is at m_cycle+1 or later. Nothing lowers that except a NEW
    // queued write, and every queue path goes through readyAt -- so the bound is maintained in
    // one place. This is 12.3083's watermark without the rescan that made it lose 24 ns.
    if ((g_vubook & 256) != 0 && m_cycle < m_commitBound) return;
    if (g_vucmt) ++g_cmtCalls;   // 12.3030
    if ((g_vuwatermark == 2 || (g_vuwatermark == 1 && m_diffShadow)) && m_cycle < m_pipeMinReady)
    {   if (g_vucmt) ++g_cmtEarly;   // 12.3030: watermark says nothing can be ready
        return;
    }
    // 12.3030: past the watermark -- does this call actually commit anything? Count an entry
    // as ready by the same test the walks use (valid && readyCycle <= m_cycle).
    if (g_vucmt)
    {   bool any = false;
        for (const FlagPipelineEntry &e : m_flagPipeline)
            if (e.valid && e.readyCycle <= m_cycle) { any = true; break; }
        if (!any) for (const PendingStore &e : m_storePipeline)
            if (e.valid && e.readyCycle <= m_cycle) { any = true; break; }
        if (!any) for (const PendingVfWrite &e : m_vfWritePipeline)
            if (e.valid && e.readyCycle <= m_cycle) { any = true; break; }
        if (!any) for (const PendingViWrite &e : m_viWritePipeline)
            if (e.valid && e.readyCycle <= m_cycle) { any = true; break; }
        if (!any) for (const PendingAccWrite &e : m_accWritePipeline)
            if (e.valid && e.readyCycle <= m_cycle) { any = true; break; }
        if (any) ++g_cmtWork; else ++g_cmtNothing;
    }
    if (g_vuocc)   // 12.2871, CORRECTED: m_storeLive/m_vfLive/m_viLive/m_accLive already gate
    {   // each walk (12.2679, 12.2801, banked), so an unconditional 40 OVERSTATES the visits.
        unsigned live = 0u, slots = 0u;
        if (m_storeLive) { slots += (unsigned)m_storePipeline.size();
            for (const PendingStore &e : m_storePipeline)       if (e.valid) ++live; }
        if (m_vfLive)    { slots += (unsigned)m_vfWritePipeline.size();
            for (const PendingVfWrite &e : m_vfWritePipeline)   if (e.valid) ++live; }
        if (m_viLive)    { slots += (unsigned)m_viWritePipeline.size();
            for (const PendingViWrite &e : m_viWritePipeline)   if (e.valid) ++live; }
        if (m_accLive)   { slots += (unsigned)m_accWritePipeline.size();
            for (const PendingAccWrite &e : m_accWritePipeline) if (e.valid) ++live; }
        ++g_scanCalls; g_scanSlots += slots; g_scanLive += live;
        g_scanVf += m_vfLive ? (unsigned long long)m_vfWritePipeline.size() : 0ull;
    }
    // S12.1536: DOES THE PIPELINE EVER GATE A READ? S12.1535 showed clip/ACC/Q latencies set to 0
    // AND to 64 all produce bit-identical output with the overrides proven to fire, which says the
    // machinery is inert. That was inferred from five identical runs; this measures it directly.
    // A genuinely pending entry is one with readyCycle > m_cycle at commit time. If that count is
    // ZERO across a run, nothing is ever deferred and the model is sequential by construction.
    {
        static const bool s_on = [] {
            const char *e = std::getenv("PS2X_PENDING");
            return e != nullptr && e[0] != '0';
        }();
        if (s_on)
        {
            static unsigned long long s_calls = 0ull, s_valid = 0ull, s_pending = 0ull;
            static unsigned long long s_vfValid = 0ull, s_vfPending = 0ull;
            ++s_calls;
            for (const FlagPipelineEntry &e2 : m_flagPipeline)
                if (e2.valid) { ++s_valid; if (e2.readyCycle > m_cycle) ++s_pending; }
            for (const PendingVfWrite &w : m_vfWritePipeline)
                if (w.valid) { ++s_vfValid; if (w.readyCycle > m_cycle) ++s_vfPending; }
            if (s_calls <= 3ull || (s_calls % 2000000ull) == 0ull)
            {
                std::fprintf(stderr,
                             "\n[pending] commits=%llu | flag entries valid=%llu **PENDING=%llu**"
                             " | vf writes valid=%llu **PENDING=%llu**\n",
                             s_calls, s_valid, s_pending, s_vfValid, s_vfPending);
                std::fflush(stderr);
            }
        }
    }
    // S12.1540: COMMIT FLAG ENTRIES IN ISSUE ORDER, NOT ARRAY-SLOT ORDER.
    // The loop below walks m_flagPipeline in slot order, and slots are allocated first-fit, so when
    // two entries become ready in the same call the LATER-ISSUED one can be applied FIRST and then
    // overwritten by the earlier one -- clip and MAC/status end up holding a stale value. The audit
    // called this latent because advanceTo usually steps one cycle at a time, but S12.1536 measured
    // 85% of entries PENDING at commit, so multiple entries genuinely do come ready together.
    // PS2X_ORDERCOMMIT=1 applies them oldest-issueCycle first; unset = unchanged.
    {
        // ===== PLAN 12.2548: THIS DIAGNOSTIC RAN UNCONDITIONALLY, TWICE PER PAIR =====
        // `g_vuord` gated only the REORDERING FIX below. Everything above it -- the counter
        // increments, a full walk of m_flagPipeline computing readyCount/unordered, and a 64-bit
        // modulo by a non-power-of-two -- executed on EVERY call, and commitReadyPipelines() runs
        // twice per instruction pair (loop top, and inside advanceOneCycle). 12.2547 measured VU1
        // execution proper at 13.9 ms/present over ~53,000 pairs, so this is ~106,000
        // unconditional pipeline walks per present, in the loop that costs the most.
        //
        // Same class as 12.2520 (24 guard loads per texel) and 12.2529 (a gate inside the loop it
        // gates). The census is preserved behind its own flag rather than deleted: the
        // multiReady/slotOrderWRONG counts are what established that reordering matters at all.
        bool unordered = false;
        if (g_vuord || g_vuordCensus)
        {
            static unsigned long long s_calls = 0ull, s_multi = 0ull, s_outOfOrder = 0ull;
            ++s_calls;
            uint32_t readyCount = 0u;
            uint64_t prevIssue = 0ull;
            bool seen = false;
            for (const FlagPipelineEntry &e2 : m_flagPipeline)
            {
                if (!e2.valid || e2.readyCycle > m_cycle) continue;
                ++readyCount;
                if (seen && e2.issueCycle < prevIssue) unordered = true;
                prevIssue = e2.issueCycle;
                seen = true;
            }
            if (readyCount > 1u) ++s_multi;
            if (unordered) ++s_outOfOrder;
            if (g_vuordCensus && (s_calls == 1ull || (s_calls % 4000000ull) == 0ull))
            {
                std::fprintf(stderr,
                             "\n[ordcommit] commits=%llu | **multiReady=%llu** **slotOrderWRONG=%llu**\n",
                             s_calls, s_multi, s_outOfOrder);
                std::fflush(stderr);
            }
        }
        if (g_vuord && unordered)
        {
            // apply strictly by ascending issueCycle
            for (;;)
            {
                FlagPipelineEntry *best = nullptr;
                for (FlagPipelineEntry &e2 : m_flagPipeline)
                {
                    if (!e2.valid || e2.readyCycle > m_cycle) continue;
                    if (best == nullptr || e2.issueCycle < best->issueCycle) best = &e2;
                }
                if (best == nullptr) break;
                if (m_flagLive) --m_flagLive;   // 12.3084
                if (best->writesMac) m_state.mac = best->mac;
                if (best->writesStatus)
                {
                    const uint32_t cur = best->status & 0xFu;
                    m_state.status = (m_state.status & 0xFF0u) | cur | ((cur | best->extraSticky) << 6);
                }
                if (best->writesSticky)
                    m_state.status = (m_state.status & 0x03Fu) | (best->status & 0xFC0u);
                if (best->writesClip) m_state.clip = best->clip;
                *best = {};
            }
        }
    }
    if (useFlagFifo())
    {
        // 12.2692: readyCycle is monotonic in issue order (one insertion site, constant latency),
        // so if the head is not ready nothing behind it is. No scan, and no g_vuord pass -- the
        // ring IS issue order.
        while (m_flagHead != m_flagTail)
        {
            FlagPipelineEntry &e = m_flagPipeline[m_flagHead % kMaxFlagEntries];
            if (!e.valid || e.readyCycle > m_cycle) break;
            if (e.writesMac) m_state.mac = e.mac;
            if (e.writesStatus)
            {
                const uint32_t cur = e.status & 0xFu;
                m_state.status = (m_state.status & 0xFF0u) | cur | ((cur | e.extraSticky) << 6);
            }
            if (e.writesSticky)
                m_state.status = (m_state.status & 0x03Fu) | (e.status & 0xFC0u);
            if (e.writesClip) m_state.clip = e.clip;
            e = {};
            ++m_flagHead;
            if (m_flagLive) --m_flagLive;   // 12.3084
        }
    }
    else
    if ((g_vubook & 64) != 0 && !(m_flagLive != 0u)) {} else   // 12.3155
    for (FlagPipelineEntry &entry : m_flagPipeline)
    {
        if (!entry.valid || entry.readyCycle > m_cycle)
            continue;

        if (entry.writesMac)
            m_state.mac = entry.mac;
        if (entry.writesStatus)
        {
            const uint32_t current = entry.status & 0xFu;
            m_state.status = (m_state.status & 0xFF0u) | current | ((current | entry.extraSticky) << 6);
        }
        if (entry.writesSticky)
        {
            m_state.status = (m_state.status & 0x03Fu) | (entry.status & 0xFC0u);
        }
        if (entry.writesClip)
            m_state.clip = entry.clip;
        entry = {};
        if (m_flagLive) --m_flagLive;   // 12.3084
    }

    if (m_fdiv.valid && m_fdiv.readyCycle <= m_cycle)
    {
        m_state.q = m_fdiv.value;
        const uint32_t currentDi = m_fdiv.statusDi & 0x30u;
        m_state.status = (m_state.status & 0xFCFu) | currentDi | (currentDi << 6);
        m_fdiv = {};
    }

    if ((g_vubook & 64) != 0 && !(m_efu[0].valid || m_efu[1].valid)) {} else   // 12.3155
    for (ScalarPipelineEntry &entry : m_efu)
    {
        if (entry.valid && entry.readyCycle <= m_cycle)
        {
            m_state.p = entry.value;
            entry = {};
        }
    }

    if (!(g_vuskipempty == 2 || (g_vuskipempty == 1 && m_diffShadow)) || m_storeLive != 0)
    {
    if ((g_vubook & 64) != 0 && !(m_storeLive != 0u)) {} else   // 12.3155
    for (PendingStore &store : m_storePipeline)
    {
        if (!store.valid || store.readyCycle > m_cycle)
            continue;
        // Â§12.1352: TWO COUNTERS, PAIRED ON PURPOSE. The bounds check below discards a store with no
        // counter and no log, so "VU1 never stores qw81" and "VU1 stored qw81 and we ate it" are
        // indistinguishable without the drop count beside the target count. qw81 = 81*16 = 0x510.
        {
            static uint64_t s_toQw81 = 0ull, s_dropped = 0ull, s_drop81 = 0ull, s_total = 0ull;
            const bool inBounds = (m_activeVuData && store.address + 16u <= m_activeVuDataSize);
            ++s_total;
            if (store.address == 0x510u) ++s_toQw81;
            if (!inBounds) { ++s_dropped; if (store.address == 0x510u) ++s_drop81; }
            if (g_vusw && (s_total % 100000ull) == 0ull)
                std::fprintf(stderr,
                             "\n[storewatch] stores=%llu toQw81=%llu dropped=%llu droppedQw81=%llu"
                             " | vuDataSize=%u lastAddr=0x%X",
                             (unsigned long long)s_total, (unsigned long long)s_toQw81,
                             (unsigned long long)s_dropped, (unsigned long long)s_drop81,
                             m_activeVuDataSize, store.address);
        }
        if (m_activeVuData && store.address + 16u <= m_activeVuDataSize)
        {
            uint32_t oldWords[4]{};
            std::memcpy(oldWords, m_activeVuData + store.address, sizeof(oldWords));
            for (uint32_t component = 0; component < 4u; ++component)
            {
                if ((store.laneMask & laneForComponent(component)) != 0u)
                    oldWords[component] = store.words[component];
            }
            std::memcpy(m_activeVuData + store.address, oldWords, sizeof(oldWords));
        }
        if (m_storeLive) --m_storeLive;   // 12.2679
        store = {};
    }
    }

    // 12.2646: with PS2X_VUFASTVF=2 queueVfWrite publishes directly and NEVER populates this
    // pipeline (12.2625), so all 16 entries are permanently invalid -- yet this scan ran on every
    // commit, and commitReadyPipelines runs ~2.2x per pair. Skipping it removes work from the
    // COMMON path rather than adding a test to it (12.2645's discriminator).
    // 12.2801: skip the 16-entry walk when nothing is pending, mirroring m_storeLive/m_viLive/
    // m_accLive. The vf pipeline is empty ~60% of commits (12.2795's occupancy probe).
    if (!(g_vufastvf == 2 && g_vuskipvfscan) &&
        (!(g_vuvflive == 2 || (g_vuvflive == 1 && m_diffShadow)) || m_vfLive != 0))
    {
    const bool vfByMask = (g_vuvfmask == 2 || (g_vuvfmask == 1 && m_diffShadow));   // 12.2871
    uint16_t vfIter = vfByMask ? m_vfMask : (uint16_t)0xFFFFu;
    if ((g_vubook & 64) != 0 && !(m_vfLive != 0u)) {} else   // 12.3155
    for (size_t vfSlot = 0; vfSlot < m_vfWritePipeline.size(); ++vfSlot)
    {
        if (vfByMask)
        {
            if (vfIter == 0u) break;
            vfSlot = (size_t)std::countr_zero(vfIter);
            vfIter &= (uint16_t)(vfIter - 1u);
        }
        PendingVfWrite &write = m_vfWritePipeline[vfSlot];
        if (!write.valid || write.readyCycle > m_cycle)
            continue;
        for (uint32_t component = 0; component < 4u; ++component)
        {
            if ((write.laneMask & laneForComponent(component)) != 0u &&
                m_vfLatestWrite[write.reg][component] == write.sequence)
            {
                // S12.1537: IS THE PIPELINE A SHADOW? S12.1536 proved 85% of entries are genuinely
                // pending, yet no latency change alters the output -- which is only possible if the
                // value was ALREADY published before the commit. Compare the architectural value
                // with the one about to be written: all-equal means the commit is redundant and
                // hazards are never modelled; differing means the pipeline really is the publisher.
                {
                    static const bool s_on = [] {
                        const char *e = std::getenv("PS2X_SHADOW");
                        return e != nullptr && e[0] != '0';
                    }();
                    if (s_on)
                    {
                        static unsigned long long s_same = 0ull, s_diff = 0ull;
                        uint32_t a = 0u, b = 0u;
                        std::memcpy(&a, &m_state.vf[write.reg][component], 4u);
                        std::memcpy(&b, &write.value[component], 4u);
                        if (a == b) ++s_same; else ++s_diff;
                        const unsigned long long tot = s_same + s_diff;
                        if (tot <= 3ull || (tot % 4000000ull) == 0ull)
                        {
                            std::fprintf(stderr,
                                         "\n[shadow] vf commits=%llu | **alreadyEqual=%llu**  **changed=%llu**\n",
                                         tot, s_same, s_diff);
                            std::fflush(stderr);
                        }
                    }
                }
                m_state.vf[write.reg][component] = write.value[component];
            }
        }
        write = {};
        m_vfMask &= (uint16_t)~(1u << vfSlot);   // 12.2871
        if (m_vfLive) --m_vfLive;   // 12.2801: only the claim site increments, so the count can
                                    // never read LOW -- a high count merely costs a scan.
    }
    }

    if (!(g_vuskipempty == 2 || (g_vuskipempty == 1 && m_diffShadow)) || m_viLive != 0)
    {
    if ((g_vubook & 64) != 0 && !(m_viLive != 0u)) {} else   // 12.3155
    for (PendingViWrite &write : m_viWritePipeline)
    {
        if (!write.valid || write.readyCycle > m_cycle)
            continue;
        if (m_viLatestWrite[write.reg] == write.sequence)
            m_state.vi[write.reg] = static_cast<int16_t>(write.value);
        if (m_viLive) --m_viLive;   // 12.2679
        write = {};
    }
    }

    if (!(g_vuskipempty == 2 || (g_vuskipempty == 1 && m_diffShadow)) || m_accLive != 0)
    {
    if ((g_vubook & 64) != 0 && !(m_accLive != 0u)) {} else   // 12.3155
    for (PendingAccWrite &write : m_accWritePipeline)
    {
        if (!write.valid || write.readyCycle > m_cycle)
            continue;
        for (uint32_t component = 0; component < 4u; ++component)
        {
            if ((write.laneMask & laneForComponent(component)) != 0u &&
                m_accLatestWrite[component] == write.sequence)
            {
                m_state.acc[component] = write.value[component];
            }
        }
        if (m_accLive) --m_accLive;   // 12.2679
        write = {};
    }
    }
    if (g_vuwatermark != 0 &&
        !(g_vuminready == 2 || (g_vuminready == 1 && m_diffShadow)))
        recomputePipeMinReady();   // 12.2648: tighten the bound after committing
}

// Â§12.1148: XGKICK failure diagnostics. The three abort sites shared two sentinel values routed
// through reportReservedInstruction, which prints "[VU1 reserved lower] instruction=0x...". That
// wording cost this investigation two full sections: it is not a fetch and not an instruction, and
// it does not distinguish a reserved GIFtag FLG from a staging-buffer overflow. Each site now
// names itself and dumps the datum that caused it. Sampled -- these fire ~78,000 times per run.
#define XGK_DIAG(reason, tagLo_, nloop_, format_, nreg_, tagBytes_)                                 \
    do {                                                                                           \
        static const bool s_xgk = [] {                                                             \
            const char *e = std::getenv("PS2X_XGKDIAG");                                            \
            return e != nullptr && e[0] != '0';                                                    \
        }();                                                                                       \
        if (s_xgk) {                                                                               \
            static std::atomic<uint32_t> s_xn{0u};                                                 \
            const uint32_t xk = s_xn.fetch_add(1u, std::memory_order_relaxed) + 1u;                \
            if (xk <= 8u || (xk % 5000u) == 0u)                                                    \
                std::fprintf(stderr,                                                               \
                    "\n[xgk] k=%u %s pc=0x%X src=0x%X copied=%u vuDataSize=%u"                     \
                    " tagLo=0x%016llX nloop=%u fmt=%u nreg=%u tagBytes=%llu\n",                     \
                    xk, (reason), m_state.pc, m_xgkick.sourceAddress, m_xgkick.copiedBytes,        \
                    m_activeVuDataSize, (unsigned long long)(tagLo_), (unsigned)(nloop_),          \
                    (unsigned)(format_), (unsigned)(nreg_), (unsigned long long)(tagBytes_));      \
        }                                                                                          \
    } while (0)

// 12.2758: XGKICK executes INSIDE the microprogram, so mscal time contains GIF assembly and
// rasterisation (12.2757). Disabling the rasteriser to isolate VU1 changes the workload -- the
// vu1i control caught it in three configurations. So subtract instead: time the XGKICK path and
// report mscal-minus-xgkick as the VU1-only clock. Gated on PS2X_VURATE, which is already the
// "I am measuring VU1" switch, so the hot path is unchanged when off.
unsigned long long g_xgkNs = 0ull, g_xgkN = 0ull;

// 12.2760: WHICH resident program owns the 15.73 ms (12.2759)? The recompiler's first target
// must be the hot one, and "three programs are resident" (12.2571) says nothing about their
// share. Content-addressed per 12.1997's FNV-1a; time attributed as (wall - xgkick), the same
// subtraction 12.2759 validated. Gated on PS2X_VURATE.
void ps2xVuRecompCoverage(unsigned long long *calls, unsigned long long *miss);  // 12.3022
void ps2xVuUnitInstr(unsigned long long *u0, unsigned long long *u1);  // 12.3024
unsigned long long g_curProgHash = 0ull;
// 12.3018: g_curProgHash is FNV over codeSize, which is the LAST MPG transfer's length, not
// the program's extent (12.3017: 4096 for a program executing out to pc 0x2EC0). This is the
// identity over the WHOLE micromem, so two images sharing a 4 KB prefix are distinguishable.
// g_curProgHash is left alone: the SHIPPED emitter gate (4447590a) is keyed to it.
unsigned long long g_curProgFull = 0ull;
// 12.3019: PER-UNIT identity. g_curProgHash is one global written by rebuildDecodedCodeCache,
// which BOTH units call, so a VU0 rebuild leaves VU0's hash visible to every VU1 consumer.
// g_curProgHash is kept (other readers depend on it) but everything that means "which VU1
// program is running" must read g_curProgHashU[1].
unsigned long long g_curProgHashU[2] = {0ull, 0ull};   // [0]=VU0 [1]=VU1
// 12.3138: the trace-window test ran a 64-bit compare of g_curProgHashU[1] against the hot
// program's hash ON EVERY PAIR, to answer a question that changes only when a microprogram is
// uploaded. Latch it at the one site that assigns the hash. This is the block-emitter direction
// in miniature: move per-pair work to per-program work.
bool g_traceProgOk = false;
extern bool g_traceSuppress;
// 12.3208: memoisation census -- hashes actually computed vs queries served.
unsigned long long g_pgHashes = 0ull, g_pgQueries = 0ull;
// 12.3208c: sel 14 forces the SHIPPED-BEFORE-THE-FIX state (trace path dead) as arm B, so the
// fix can be priced in-process instead of by cross-run comparison.
bool g_traceSuppress = false;
// 12.3210: sel 15 forces VU0's flag-gate cache key stale, reproducing the pre-12.3209 thrash
// (632 analysis rebuilds instead of 8) as arm B, so the fix can be priced instead of estimated.
bool g_vu0KeyStale = false;
// 12.3139: price markPairWrites. =1 times the real call, =2 times an EMPTY region with the
// same two clock reads -- 12.3028 showed a probe can be 26% of its own measurement, so the
// control arm is not optional. Report is (arm1 - arm2) per pair.
const int g_vumarkt = [] { const char *e = std::getenv("PS2X_VUMARKT");
                           return e == nullptr ? 0 : std::atoi(e); }();
unsigned long long g_mkNs = 0ull, g_mkN = 0ull;
// 12.3142: price the ARITHMETIC with a control arm, replacing 12.3126's 30 ns which came
// from a semantics-breaking VUSKIPEXEC arm that changed the program hash. =1 times the real
// call, =2 times an empty region and does the work outside it.
const int g_vuexect = [] { const char *e = std::getenv("PS2X_VUEXECT");
                           return e == nullptr ? 0 : std::atoi(e); }();
unsigned long long g_exUNs = 0ull, g_exUN = 0ull, g_exLNs = 0ull, g_exLN = 0ull;   // 12.3177
// 12.3205: WINDOW ENTRY COST. 12.3204 closed coverage-by-arming and left entry cost as the
// only route to the 24% outside. Price it directly. ARM1 = real, ARM2 = empty region in the
// same place under the same predicate (the ~10.2 ns probe control, 12.3141).
const int g_vuentt = [] { const char *e = std::getenv("PS2X_VUENTT");
                          return e == nullptr ? 0 : std::atoi(e); }();
unsigned long long g_enNs = 0ull, g_enN = 0ull;
const int g_vupairt = [] { const char *e = std::getenv("PS2X_VUPAIRT");
                           return e == nullptr ? 0 : std::atoi(e); }();   // 12.3143
unsigned long long g_prNs = 0ull, g_prN = 0ull;
unsigned long long g_prWinNs = 0ull, g_prWinN = 0ull,
                   g_prOutNs = 0ull, g_prOutN = 0ull;   // 12.3203
const int g_vudect = [] { const char *e = std::getenv("PS2X_VUDECT");
                          return e == nullptr ? 0 : std::atoi(e); }();   // 12.3144
unsigned long long g_dcNs = 0ull, g_dcN = 0ull;
const int g_vurdyt = [] { const char *e = std::getenv("PS2X_VURDYT");
                          return e == nullptr ? 0 : std::atoi(e); }();   // 12.3149
unsigned long long g_rdNs = 0ull, g_rdN = 0ull;
void ps2xDumpVuProg();
namespace {
struct ProgStat { unsigned long long hash, ns, instr, calls; };
ProgStat g_prog[8] = {};
// 12.2912: every knob error this session was invisible in the output -- an inert knob and an
// active one produce identical logs (12.2908: VUFASTVF=1 read as enabled and was not; 12.2909:
// VUSIMDNORM and VUFMACFAST the same; 12.2906: VUSKIPVFSCAN inert unless VUFASTVF==2). Print the
// ACTIVATION, evaluated by the same expression the hot path uses, not the value.
void ps2xDumpVuKnobs()
{
    auto tri = [](int v) { return v == 2 ? "ACTIVE" : (v == 1 ? "shadow-only" : "off"); };
    std::fprintf(stderr, "%c[knob] VU1 activation, as the hot path evaluates it:%c", 10, 10);
    std::fprintf(stderr, "[knob]   VUFASTVF=%s  VUFMACFAST=%s  VUSIMDNORM=%s%c",
                 tri(g_vufastvf), tri(g_vufmacfast), tri(ps2xVuSimdNormMode()), 10);
    std::fprintf(stderr, "[knob]   VUSKIPCOMMIT=%s  VUREADBITS=%s  VUFLAGFIFO=%s%c",
                 tri(g_vuskipcommit), tri(g_vureadbits), tri(g_vuflagfifo), 10);
    std::fprintf(stderr, "[knob]   VUMINREADY=%s  VUVFLIVE=%s  VUSKIPEMPTY=%s  VUVFMASK=%s%c",
                 tri(g_vuminready), tri(g_vuvflive), tri(g_vuskipempty), tri(g_vuvfmask), 10);
    std::fprintf(stderr, "[knob]   VUNOPSKIP=%s  VUWATERMARK=%s  VURECOMP=%s%c",
                 tri(g_vunopskip), tri(g_vuwatermark), tri(g_vurecomp), 10);
    // inverted convention (12.2679): ==1 always, ==2 shadow
    std::fprintf(stderr, "[knob]   VUNOSTICKY=%s  (INVERTED: 1=always, 2=shadow)%c",
                 g_vuNoSticky == 1 ? "ACTIVE" : (g_vuNoSticky == 2 ? "shadow-only" : "off"), 10);
    // plain bools
    std::fprintf(stderr, "[knob]   VUANYPEND=%s%c",
                 g_vuanypend == 2 ? "ACTIVE" : (g_vuanypend == 1 ? "shadow-only" : "off"), 10);
    std::fprintf(stderr, "[knob]   VUTRACEBAT=%s%c",
                 g_vutracebat == 2 ? "ACTIVE" : (g_vutracebat == 1 ? "shadow-only" : "off"), 10);
    std::fprintf(stderr, "[knob]   VUFLAGGATE=%s (writerBudget=%d)%c",
                 g_vuflaggate == 2 ? "ACTIVE" : (g_vuflaggate == 1 ? "shadow-only" : "off"),
                 g_vuflagk, 10);
    std::fprintf(stderr, "[knob]   VUFMACDEC=%s  VUSKIPVFSCAN=%s%c",
                 g_vufmacdec ? "on" : "off", g_vuskipvfscan ? "on" : "off", 10);
    // 12.2906: VUSKIPVFSCAN is INERT unless VUFASTVF==2 -- the only knob-on-knob guard in the file
    std::fprintf(stderr, "[knob]   -> vf commit walk skipped unconditionally: %s%c",
                 (g_vufastvf == 2 && g_vuskipvfscan) ? "YES" : "no", 10);
    // 12.2896: a bitmask over write categories, 1 = vf writes
    std::fprintf(stderr, "[knob]   VULAT0ALWAYS=0x%X  (bit0=vf writes -> %s)%c",
                 (unsigned)g_vulat0always, (g_vulat0always & 1) ? "ZERO LATENCY" : "normal", 10);
    std::fflush(stderr);
}

void dumpProg()
{
    ps2xVuJumpCensus();   // 12.3117: self-gated on g_vujumpc
    if (g_vupairt != 0)
        std::fprintf(stderr, "[pairwin] IN-WINDOW %llu pairs %.3f ns/pair | OUTSIDE %llu pairs %.3f ns/pair%c",
                     g_prWinN, g_prWinN ? (double)g_prWinNs / (double)g_prWinN : 0.0,
                     g_prOutN, g_prOutN ? (double)g_prOutNs / (double)g_prOutN : 0.0, 10);
    if (g_vuafdt != 0)
    {   unsigned long long _r0 = 0ull, _r1 = 0ull; ps2xVuUnitInstr(&_r0, &_r1);
        std::fprintf(stderr, "[vuafdt] ARM%d %.2f ms over %llu calls -> %.3f ns/call, %.3f ns per VU1 instr%c",
                     g_vuafdt, (double)g_afdNs / 1.0e6, g_afdN,
                     g_afdN ? (double)g_afdNs / (double)g_afdN : 0.0,
                     _r1 ? (double)g_afdNs / (double)_r1 : 0.0, 10);
    }
    if (g_vunfrt != 0)
    {   unsigned long long _q0 = 0ull, _q1 = 0ull; ps2xVuUnitInstr(&_q0, &_q1);
        std::fprintf(stderr, "[vunfrt] ARM%d %.2f ms over %llu calls -> %.3f ns/call, %.3f ns per VU1 instr%c",
                     g_vunfrt, (double)g_nfrNs / 1.0e6, g_nfrN,
                     g_nfrN ? (double)g_nfrNs / (double)g_nfrN : 0.0,
                     _q1 ? (double)g_nfrNs / (double)_q1 : 0.0, 10);
    }
    if (g_ltWinN || g_ltOutN)
        std::fprintf(stderr, "[vulate] ARM%d LATE(window blk->exec) IN-WINDOW %llu pairs %.3f "
                             "ns/pair | OUTSIDE %llu pairs %.3f ns/pair%c",
                     g_vulate, g_ltWinN,
                     g_ltWinN ? (double)g_ltWinNs / (double)g_ltWinN : 0.0,
                     g_ltOutN, g_ltOutN ? (double)g_ltOutNs / (double)g_ltOutN : 0.0, 10);
    if (g_p2WinN || g_p2OutN)
            std::fprintf(stderr, "[pre2] ARM%d EARLY(top->window blk) IN-WINDOW %llu pairs %.3f "
                             "ns/pair | OUTSIDE %llu pairs %.3f ns/pair%c",
                     g_vupre2, g_p2WinN,
                     g_p2WinN ? (double)g_p2WinNs / (double)g_p2WinN : 0.0,
                     g_p2OutN, g_p2OutN ? (double)g_p2OutNs / (double)g_p2OutN : 0.0, 10);
    if (g_vupret != 0)
    {   unsigned long long _p0 = 0ull, _p1 = 0ull; ps2xVuUnitInstr(&_p0, &_p1);
        std::fprintf(stderr, "[vupret] ARM%d %.2f ms over %llu iters -> %.3f ns/iter, %.3f ns per VU1 instr%c",
                     g_vupret, (double)g_preNs / 1.0e6, g_preN,
                     g_preN ? (double)g_preNs / (double)g_preN : 0.0,
                     _p1 ? (double)g_preNs / (double)_p1 : 0.0, 10);
        if (g_preWinN || g_preOutN)
            std::fprintf(stderr, "[prewin] IN-WINDOW %llu pairs %.3f ns/pair | OUTSIDE %llu pairs "
                                 "%.3f ns/pair%c",
                         g_preWinN, g_preWinN ? (double)g_preWinNs / (double)g_preWinN : 0.0,
                         g_preOutN, g_preOutN ? (double)g_preOutNs / (double)g_preOutN : 0.0, 10);
    }
    if (g_vucmt2 != 0)
    {   unsigned long long _k0 = 0ull, _k1 = 0ull; ps2xVuUnitInstr(&_k0, &_k1);
        std::fprintf(stderr, "[vucmt2] ARM%d %.2f ms over %llu calls -> %.3f ns/call, %.3f ns per VU1 instr%c",
                     g_vucmt2, (double)g_c2Ns / 1.0e6, g_c2N,
                     g_c2N ? (double)g_c2Ns / (double)g_c2N : 0.0,
                     _k1 ? (double)g_c2Ns / (double)_k1 : 0.0, 10);
    }
    if (g_vuflgt != 0)
    {   unsigned long long _f0 = 0ull, _f1 = 0ull; ps2xVuUnitInstr(&_f0, &_f1);
        std::fprintf(stderr, "[vuflgt] ARM%d %.2f ms over %llu calls -> %.3f ns/call, %.3f ns per VU1 instr%c",
                     g_vuflgt, (double)g_fqNs / 1.0e6, g_fqN,
                     g_fqN ? (double)g_fqNs / (double)g_fqN : 0.0,
                     _f1 ? (double)g_fqNs / (double)_f1 : 0.0, 10);
    }
    if (g_vuwbt != 0)
    {   unsigned long long _w0 = 0ull, _w1 = 0ull; ps2xVuUnitInstr(&_w0, &_w1);
        std::fprintf(stderr, "[vuwbt] ARM%d %.2f ms over %llu calls -> %.3f ns/call, %.3f ns per VU1 instr%c",
                     g_vuwbt, (double)g_wbNs / 1.0e6, g_wbN,
                     g_wbN ? (double)g_wbNs / (double)g_wbN : 0.0,
                     _w1 ? (double)g_wbNs / (double)_w1 : 0.0, 10);
    }
    if (g_vurdyt != 0)
    {   unsigned long long _y0 = 0ull, _y1 = 0ull; ps2xVuUnitInstr(&_y0, &_y1);
        std::fprintf(stderr, "[vurdyt] ARM%d %.2f ms over %llu calls -> %.3f ns/call, %.3f ns per VU1 instr%c",
                     g_vurdyt, (double)g_rdNs / 1.0e6, g_rdN,
                     g_rdN ? (double)g_rdNs / (double)g_rdN : 0.0,
                     _y1 ? (double)g_rdNs / (double)_y1 : 0.0, 10);
    }
    if (g_vudect != 0)
    {   unsigned long long _q0 = 0ull, _q1 = 0ull; ps2xVuUnitInstr(&_q0, &_q1);
        std::fprintf(stderr, "[vudect] ARM%d %.2f ms over %llu reads -> %.3f ns/read, %.3f ns per VU1 instr%c",
                     g_vudect, (double)g_dcNs / 1.0e6, g_dcN,
                     g_dcN ? (double)g_dcNs / (double)g_dcN : 0.0,
                     _q1 ? (double)g_dcNs / (double)_q1 : 0.0, 10);
    }
    if (g_vuentt != 0)
    {   unsigned long long _n0 = 0ull, _n1 = 0ull; ps2xVuUnitInstr(&_n0, &_n1);
        std::fprintf(stderr, "[vuentt] ARM%d %.2f ms over %llu window entries -> %.3f ns/entry, "
                             "%.3f ns per VU1 instr | entryOk=%llu entryBusy=%llu%c",
                     g_vuentt, (double)g_enNs / 1.0e6, g_enN,
                     g_enN ? (double)g_enNs / (double)g_enN : 0.0,
                     _n1 ? (double)g_enNs / (double)_n1 : 0.0,
                     g_traceEntryOk, g_traceEntryBusy, 10);
    }
    if (g_vupairt != 0)
    {   unsigned long long _r0 = 0ull, _r1 = 0ull; ps2xVuUnitInstr(&_r0, &_r1);
        std::fprintf(stderr, "[vupairt] ARM%d %.2f ms over %llu iterations -> %.3f ns/iter, %.3f ns per VU1 instr%c",
                     g_vupairt, (double)g_prNs / 1.0e6, g_prN,
                     g_prN ? (double)g_prNs / (double)g_prN : 0.0,
                     _r1 ? (double)g_prNs / (double)_r1 : 0.0, 10);
    }
    if (g_vuexect != 0)
    {   unsigned long long _e0 = 0ull, _e1 = 0ull; ps2xVuUnitInstr(&_e0, &_e1);
        std::fprintf(stderr, "[vuexect] ARM%d UPPER %.2f ms / %llu calls -> %.3f ns/call, %.3f ns/instr"
                             " | LOWER %.2f ms / %llu calls -> %.3f ns/call, %.3f ns/instr%c",
                     g_vuexect,
                     (double)g_exUNs / 1.0e6, g_exUN,
                     g_exUN ? (double)g_exUNs / (double)g_exUN : 0.0,
                     _e1 ? (double)g_exUNs / (double)_e1 : 0.0,
                     (double)g_exLNs / 1.0e6, g_exLN,
                     g_exLN ? (double)g_exLNs / (double)g_exLN : 0.0,
                     _e1 ? (double)g_exLNs / (double)_e1 : 0.0, 10);
    }
    if (g_vucap != 0)   // 12.3141: printed where dumpProg reaches (same trap as 12.3140)
    {   unsigned long long _p0 = 0ull, _p1 = 0ull; ps2xVuUnitInstr(&_p0, &_p1);
        std::fprintf(stderr, "[vucap] ARM%d %.2f ms over %llu pairs -> %.3f ns/pair, %.3f ns per VU1 instr%c",
                     g_vucap, (double)g_capNs / 1.0e6, g_capN,
                     g_capN ? (double)g_capNs / (double)g_capN : 0.0,
                     _p1 ? (double)g_capNs / (double)_p1 : 0.0, 10);
    }
    if (g_vucmtt != 0)   // 12.3140: self-contained, printed where dumpProg reaches
    {   unsigned long long _c0 = 0ull, _c1 = 0ull; ps2xVuUnitInstr(&_c0, &_c1);
        std::fprintf(stderr, "[vucmtt] ARM%d retired %.2f ms/%llu calls  empty %.2f ms/%llu calls"
                             "  -> per VU1 instr: retired %.3f ns, empty %.3f ns%c",
                     g_vucmtt, (double)g_cwNs / 1.0e6, g_cwN, (double)g_cnNs / 1.0e6, g_cnN,
                     _c1 ? (double)g_cwNs / (double)_c1 : 0.0,
                     _c1 ? (double)g_cnNs / (double)_c1 : 0.0, 10);
    }
    // 12.3140: [vuadv] lives deep in a chain that does not always execute -- the same trap
    // that hid [vujump] (12.3117) and [tracecov] (12.3127). Print it where dumpProg is known
    // to reach.
    if (g_vuadv != 0)
    {   unsigned long long _b0 = 0ull, _b1 = 0ull; ps2xVuUnitInstr(&_b0, &_b1);
        std::fprintf(stderr, "[vuadv] ARM%d %.2f ms over %llu calls -> %.2f ns/call, %.3f ns per VU1 instr%c",
                     g_vuadv, (double)g_advNs / 1.0e6, g_advN,
                     g_advN ? (double)g_advNs / (double)g_advN : 0.0,
                     _b1 ? (double)g_advNs / (double)_b1 : 0.0, 10);
    }
    if (g_vumarkt != 0)
        std::fprintf(stderr, "[vumarkt] ARM%d markPairWrites calls=%llu total=%.2f ms -> %.2f ns/call%c",
                     g_vumarkt, g_mkN, (double)g_mkNs / 1.0e6,
                     g_mkN ? (double)g_mkNs / (double)g_mkN : 0.0, 10);
    // 12.3127: trace-window COVERAGE. VUTRACEBAT is worth 0.86 ms over the pairs it arms;
    // the headroom for extending it is set by what fraction of executed pairs those are.
    if (g_vutrace != 0)
        std::fprintf(stderr, "[tracedrop] executed pairs inside WAITQ/FDIV-excluded regions: "
                     "%llu of %llu (%.1f%%)%c", g_dropExec, g_tracePairsAll,
                     g_tracePairsAll ? 100.0 * (double)g_dropExec / (double)g_tracePairsAll : 0.0, 10);
    if (g_vutrace != 0)
        std::fprintf(stderr, "[tracecov] armed-window pairs %llu of %llu executed VU1 pairs (%.1f%%)%c",
                     g_tracePairs, g_tracePairsAll,
                     g_tracePairsAll ? 100.0 * (double)g_tracePairs / (double)g_tracePairsAll : 0.0, 10);
    std::fprintf(stderr, "[vuprog] resident program shares:\n");
    unsigned long long tot = 0ull;
    for (const ProgStat &e : g_prog) tot += e.ns;
    for (const ProgStat &e : g_prog)
    {
        if (e.calls == 0ull) continue;
        std::fprintf(stderr,
            "[vuprog]   %016llx  %8.2f ms  %6.1f%%  instr=%llu  calls=%llu  -> %.1f ns/instr\n",
            e.hash, e.ns / 1.0e6, tot ? 100.0 * (double)e.ns / (double)tot : 0.0,
            e.instr, e.calls, e.instr ? (double)e.ns / (double)e.instr : 0.0);
    }
    if (g_vublk)   // 12.2869
    {
        std::fprintf(stderr, "\n[vublk] runs=%llu instr=%llu -> mean run %.2f pairs\n",
                     g_blkRuns, g_blkInstr,
                     g_blkRuns ? (double)g_blkInstr / (double)g_blkRuns : 0.0);
        unsigned long long acc = 0ull;
        for (unsigned k = 1u; k < 40u; ++k)
            if (g_blkHist[k] != 0ull)
            {
                acc += g_blkHist[k] * (unsigned long long)k;
                std::fprintf(stderr, "[vublk]   len=%2u%s runs=%8llu  instr=%9llu  cum=%5.1f%%\n",
                             k, (k == 39u ? "+" : " "), g_blkHist[k],
                             g_blkHist[k] * (unsigned long long)k,
                             g_blkInstr ? 100.0 * (double)acc / (double)g_blkInstr : 0.0);
            }
    }

    if (g_vublk && g_tgtRuns)   // 12.3013
    {
        for (unsigned pg = 0; pg < 3u; ++pg)   // 12.3019: per VU1 program
        {   if (g_vu1Prog[pg] == 0ull) continue;
            unsigned ord[2048];
            for (unsigned i = 0; i < 2048u; ++i) ord[i] = i;
            const double den = (double)(g_vu1ProgPairs[pg] ? g_vu1ProgPairs[pg] : 1ull);
            double cum = 0.0;
            for (unsigned a = 0; a < 30u; ++a)   // 12.3067: top 30, not 10
            { unsigned best = a;
              for (unsigned b2 = a + 1u; b2 < 2048u; ++b2)
                  if (g_tgtStartI[pg][ord[b2]] > g_tgtStartI[pg][ord[best]]) best = b2;
              const unsigned t = ord[a]; ord[a] = ord[best]; ord[best] = t;
              if (g_tgtStartI[pg][ord[a]] == 0ull) break;
              const double sh = 100.0 * (double)g_tgtStartI[pg][ord[a]] / den;
              cum += sh;
              std::fprintf(stderr, "[vuhot] %016llX pair %4u pc 0x%04X runs %8u pairs %9llu %5.1f%% cum %5.1f%%%c",
                           g_vu1Prog[pg], ord[a], ord[a] * 8u, g_tgtStartN[pg][ord[a]],
                           g_tgtStartI[pg][ord[a]], sh, cum, 10); }
        }
        {   // 12.3022: dynamic emitter coverage over executed upper ops
            unsigned long long g_recompCalls = 0ull, g_recompMiss = 0ull;
            ps2xVuRecompCoverage(&g_recompCalls, &g_recompMiss);
            std::fprintf(stderr, "[vucov] execUpperRecomp calls=%llu miss=%llu -> DYNAMIC HIT %.1f%% (static coverage 72.3%%)%c",
                         g_recompCalls, g_recompMiss,
                         g_recompCalls ? 100.0 * (double)(g_recompCalls - g_recompMiss) /
                                         (double)g_recompCalls : 0.0, 10);
        }
        if (g_vutracecyc)   // 12.3055: where do the two arms disagree on cycles?
        {   std::fprintf(stderr, "[vutracecyc] per-pair cycles, authoritative vs shadow%c", 10);
            for (unsigned q = 0; q < 2048u; ++q)
            {   if (g_tcN[0][q] == 0ull && g_tcN[1][q] == 0ull) continue;
                const double a0 = g_tcN[0][q] ? (double)g_tcCyc[0][q] / (double)g_tcN[0][q] : 0.0;
                const double a1 = g_tcN[1][q] ? (double)g_tcCyc[1][q] / (double)g_tcN[1][q] : 0.0;
                if (a0 - a1 > 0.001 || a1 - a0 > 0.001)
                    std::fprintf(stderr, "[vutracecyc]   pair %4u  auth %.3f (n=%llu)  shadow %.3f (n=%llu)  delta %+.3f%c",
                                 q, a0, g_tcN[0][q], a1, g_tcN[1][q], a0 - a1, 10); } }
        if (g_vuwex != 0)   // 12.3105
        {   unsigned long long w0 = 0ull, w1 = 0ull; ps2xVuUnitInstr(&w0, &w1);
            std::fprintf(stderr, "[vuwex] ARM%d write-extraction %.2f ms over %llu pairs -> %.2f ns/pair, %.2f ns per VU1 instr%c",
                         g_vuwex, (double)g_wexNs / 1.0e6, g_wexN,
                         g_wexN ? (double)g_wexNs / (double)g_wexN : 0.0,
                         w1 ? (double)g_wexNs / (double)w1 : 0.0, 10);
        }
        if (g_vuanypend != 0)   // 12.3084
            std::fprintf(stderr, "[vuanypend] commits SKIPPED %llu, ran %llu -> %.1f%% skipped%c",
                         g_apSkip, g_apRun,
                         (g_apSkip + g_apRun) ? 100.0 * (double)g_apSkip /
                             (double)(g_apSkip + g_apRun) : 0.0, 10);
        if (g_pgQueries)
            std::fprintf(stderr, "[vupghash] program-identity queries=%llu, FNV hashes actually "
                                 "computed=%llu (%.4f%%) | traceProgOk=%d%c",
                         g_pgQueries, g_pgHashes,
                         100.0 * (double)g_pgHashes / (double)g_pgQueries,
                         g_traceProgOk ? 1 : 0, 10);
        if (g_vublockgen != 0)
            std::fprintf(stderr, "[vublockcyc] block cycle delta == pairs run: OK %llu, "
                                 "MISMATCH %llu%c",
                         g_genCycOk, g_genCycMismatch, 10);
        if (g_vublockgen != 0)
            std::fprintf(stderr, "[vublockgen] GENERATED windows run=%llu (pairs=%llu), "
                                 "missed=%llu | mode=%d%c",
                         g_genRuns, g_genPairs, g_genMiss, g_vublockgen, 10);
        if (g_blkFast || g_blkSlow)
            std::fprintf(stderr, "[vublk2] window decision: FAST %llu, slow %llu -> %.1f%% of "
                                 "pairs skipped the per-pair block%c",
                         g_blkFast, g_blkSlow,
                         (g_blkFast + g_blkSlow) ? 100.0 * (double)g_blkFast /
                             (double)(g_blkFast + g_blkSlow) : 0.0, 10);
        if (g_vutracebat != 0)   // 12.3044
            std::fprintf(stderr, "[vutracebat] batches=%llu  walks SKIPPED=%llu  | entries armed=%llu busy=%llu (%.1f%% quiescent)%c",
                         g_traceBatches, g_traceSkippedWalks,
                         g_traceEntryOk, g_traceEntryBusy,
                         (g_traceEntryOk + g_traceEntryBusy) ? 100.0 * (double)g_traceEntryOk /
                             (double)(g_traceEntryOk + g_traceEntryBusy) : 0.0, 10);
        if (g_vucmtt != 0)   // 12.3040
        {   unsigned long long f0 = 0ull, f1 = 0ull; ps2xVuUnitInstr(&f0, &f1);
            std::fprintf(stderr, "[vucmtt] ARM%d RETIRED %.2f ms / %llu calls -> %.2f ns/call | EMPTY %.2f ms / %llu calls -> %.2f ns/call | per VU1 instr: retired %.2f empty %.2f%c",
                         g_vucmtt, (double)g_cwNs / 1.0e6, g_cwN,
                         g_cwN ? (double)g_cwNs / (double)g_cwN : 0.0,
                         (double)g_cnNs / 1.0e6, g_cnN,
                         g_cnN ? (double)g_cnNs / (double)g_cnN : 0.0,
                         f1 ? (double)g_cwNs / (double)f1 : 0.0,
                         f1 ? (double)g_cnNs / (double)f1 : 0.0, 10);
        }
        if (g_vucap != 0)   // 12.3038
        {   unsigned long long e0 = 0ull, e1 = 0ull; ps2xVuUnitInstr(&e0, &e1);
            std::fprintf(stderr, "[vucap] ARM%d capture half %.2f ms over %llu pairs -> %.2f ns/pair, %.2f ns per VU1 instr%c",
                         g_vucap, (double)g_capNs / 1.0e6, g_capN,
                         g_capN ? (double)g_capNs / (double)g_capN : 0.0,
                         e1 ? (double)g_capNs / (double)e1 : 0.0, 10);
        }
        if (g_vuflaggate != 0)   // 12.3034
        {   std::fprintf(stderr, "[vuflaggate] analysis built %llu times, reused %llu%c",
                         g_flagSetMiss, g_flagSetHit, 10);
            std::fprintf(stderr, "[vuflaggate] flag derivations SKIPPED %llu, kept %llu -> %.1f%% skipped at runtime%c",
                         g_flgSkip, g_flgKeep,
                         (g_flgSkip + g_flgKeep) ? 100.0 * (double)g_flgSkip /
                             (double)(g_flgSkip + g_flgKeep) : 0.0, 10);
        }
        if (g_vuflagt != 0)   // 12.3033
        {   unsigned long long d0 = 0ull, d1 = 0ull; ps2xVuUnitInstr(&d0, &d1);
            std::fprintf(stderr, "[vuflagt] ARM%d flag derivation %.2f ms over %llu calls -> %.2f ns/call, %.2f ns per VU1 instr%c",
                         g_vuflagt, (double)g_flgNs / 1.0e6, g_flgN,
                         g_flgN ? (double)g_flgNs / (double)g_flgN : 0.0,
                         d1 ? (double)g_flgNs / (double)d1 : 0.0, 10);
        }
        if (g_vutrace != 0)   // 12.3031
            std::fprintf(stderr, "[vutrace] ARM%d pairs executed inside the trace window (pc 0x0128-0x0178) = %llu of %llu VU1 pairs (%.1f%%)%c",
                         g_vutrace, g_tracePairs, g_tracePairsAll,
                         g_tracePairsAll ? 100.0 * (double)g_tracePairs /
                             (double)g_tracePairsAll : 0.0, 10);
        if (g_vucmt)   // 12.3030
            std::fprintf(stderr, "[vucmt] commitReadyPipelines calls=%llu | watermark early-out %llu (%.1f%%) | reached the walks %llu, of which committed NOTHING %llu (%.1f%% of walks)%c",
                         g_cmtCalls, g_cmtEarly,
                         g_cmtCalls ? 100.0 * (double)g_cmtEarly / (double)g_cmtCalls : 0.0,
                         g_cmtWork + g_cmtNothing, g_cmtNothing,
                         (g_cmtWork + g_cmtNothing) ? 100.0 * (double)g_cmtNothing /
                             (double)(g_cmtWork + g_cmtNothing) : 0.0, 10);
        if (g_vuscaf != 0)   // 12.3029
        {   unsigned long long c0 = 0ull, c1 = 0ull; ps2xVuUnitInstr(&c0, &c1);
            std::fprintf(stderr, "[vuscaf] ARM%d readyCalc %.2f ms / %llu calls -> %.2f ns per VU1 instr | queueVfWrite %.2f ms / %llu calls -> %.2f ns per VU1 instr%c",
                         g_vuscaf, (double)g_rdyNs / 1.0e6, g_rdyN,
                         c1 ? (double)g_rdyNs / (double)c1 : 0.0,
                         (double)g_qvwNs / 1.0e6, g_qvwN,
                         c1 ? (double)g_qvwNs / (double)c1 : 0.0, 10);
        }
        if (g_vuadv != 0)   // 12.3027
        {   unsigned long long b0 = 0ull, b1 = 0ull; ps2xVuUnitInstr(&b0, &b1);
            std::fprintf(stderr, "[vuadv] ARM%d %.2f ms over %llu calls -> %.2f ns/call, %.2f calls per VU1 instr, %.2f ns per VU1 instr%c",
                         g_vuadv, (double)g_advNs / 1.0e6, g_advN,
                         g_advN ? (double)g_advNs / (double)g_advN : 0.0,
                         b1 ? (double)g_advN / (double)b1 : 0.0,
                         b1 ? (double)g_advNs / (double)b1 : 0.0, 10);
        }
        {   // 12.3026: the phase split, VU1-only, reported directly rather than parsed out
            // of [hitch] deltas. ns/instr uses the VU1 instruction count, not the shared one.
            unsigned long long a0 = 0ull, a1 = 0ull; ps2xVuUnitInstr(&a0, &a1);
            if (g_vuphaseKnob != 0 && a1 != 0ull)
                std::fprintf(stderr, "[vuphase] PHASE %d: %.2f ms over %llu samples -> %.2f ns per VU1 instruction (VU1 instr=%llu)%c",
                             g_vuphaseKnob, (double)g_phaseNs / 1.0e6, g_phaseN,
                             (double)g_phaseNs / (double)a1, a1, 10);
        }
        {   // 12.3024: how much of the "VU1" instruction count is actually VU0?
            unsigned long long u0 = 0ull, u1 = 0ull; ps2xVuUnitInstr(&u0, &u1);
            std::fprintf(stderr, "[vuunit] instructions VU1=%llu VU0=%llu -> VU0 is %.1f%% of the shared g_vu1InstrCount%c",
                         u1, u0, (u0 + u1) ? 100.0 * (double)u0 / (double)(u0 + u1) : 0.0, 10);
        }
        std::fprintf(stderr, "[vugate] 4447590a executed: old gate LIVE %llu, old gate DEAD %llu -> emitter was off for %.1f%% of it%c",
                     g_gateOk, g_gateMiss,
                     (g_gateOk + g_gateMiss) ? 100.0 * (double)g_gateMiss /
                                               (double)(g_gateOk + g_gateMiss) : 0.0, 10);
        for (unsigned q = 0; q < 3u; ++q)   // 12.3019: which VU1 program actually runs
            if (g_vu1Prog[q] != 0ull)
                std::fprintf(stderr, "[vu1prog] %016llX  runs=%llu  pairs=%llu  mean %.2f%c",
                             g_vu1Prog[q], g_vu1ProgRuns[q], g_vu1ProgPairs[q],
                             g_vu1ProgRuns[q] ? (double)g_vu1ProgPairs[q] /
                                                (double)g_vu1ProgRuns[q] : 0.0, 10);
        std::fprintf(stderr, "[vuhot] DISCARDED (unit/program changed mid-run): runs=%llu pairs=%llu%c",
                     g_tgtMixRuns, g_tgtMixInstr, 10);
        std::fprintf(stderr, "%c[vutgt] 562a8b6c: runs=%llu instr=%llu mean %.2f pairs%c",
                     10, g_tgtRuns, g_tgtInstr,
                     (double)g_tgtInstr / (double)g_tgtRuns, 10);
        unsigned long long acc = 0ull;
        for (unsigned k = 39u; k >= 1u; --k)
        {
            acc += g_tgtHist[k];
            if (g_tgtHist[k] != 0ull && (k >= 30u || k == 20u || k == 13u || k == 9u || k == 4u))
                std::fprintf(stderr, "[vutgt]   runs >= %2u carry %5.1f%% of executed pairs%c",
                             k, 100.0 * (double)acc / (double)g_tgtInstr, 10);
        }
    }
    if (g_vublk)   // 12.2870
    {
        std::fprintf(stderr, "\n[vublkent] run entries with an EMPTY pipeline: %llu of %llu (%.1f%%)\n",
                     g_blkEmptyEntries, g_blkRuns,
                     g_blkRuns ? 100.0 * (double)g_blkEmptyEntries / (double)g_blkRuns : 0.0);
        for (unsigned k = 0u; k < 24u; ++k)
            if (g_blkLiveHist[k] != 0ull)
                std::fprintf(stderr, "[vublkent]   live=%2u%s  runs=%9llu  %5.1f%%\n",
                             k, (k == 23u ? "+" : " "), g_blkLiveHist[k],
                             g_blkRuns ? 100.0 * (double)g_blkLiveHist[k] / (double)g_blkRuns : 0.0);
    }

    if (g_vucov)   // 12.2866
    {
        std::fprintf(stderr,
            "[vucov] instr=%llu recompCovered=%llu (%.1f%%) upperNop=%llu (%.1f%%)%c",
            g_covTot, g_covHit, g_covTot ? 100.0*(double)g_covHit/(double)g_covTot : 0.0,
            g_covNop, g_covTot ? 100.0*(double)g_covNop/(double)g_covTot : 0.0, 10);
        for (unsigned k = 0; k < 64u; ++k)
            if (g_covOp[k] != 0ull)
                std::fprintf(stderr, "[vucov]   uo=0x%02X  %8llu  %5.1f%%%c", k, g_covOp[k],
                             100.0*(double)g_covOp[k]/(double)g_covTot, 10);
    }
    std::fflush(stderr);
}

void noteProg(unsigned long long h, unsigned long long ns, unsigned long long instr)
{
    for (ProgStat &e : g_prog)
    {
        if (e.hash == h || e.calls == 0ull)
        { e.hash = h; e.ns += ns; e.instr += instr; ++e.calls; return; }
    }
}
}
namespace {
// 12.2758: as first written this counted every entry, and the three entry points NEST --
// 83,288 calls against 65,204 instructions, giving xgk=761ms inside mscal=397ms. Only the
// OUTERMOST scope may accumulate, or the same nanoseconds are charged two and three times.
thread_local unsigned g_xgkDepth = 0u;
struct XgkScope {
    std::chrono::steady_clock::time_point t0;
    bool on;
    explicit XgkScope(bool enabled) : on(enabled && g_xgkDepth == 0u)
    { ++g_xgkDepth; if (on) t0 = std::chrono::steady_clock::now(); }
    ~XgkScope()
    {
        --g_xgkDepth;
        if (!on) return;
        g_xgkNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now() - t0).count();
        ++g_xgkN;
    }
};
}


void VU1Interpreter::progressXgkick()
{
    const XgkScope xgkT_{g_xgktime < 0 ? g_vuvurate : (g_xgktime != 0)};   // 12.3041
    // Â§12.1353: READ THE POINTER SLOTS AT THE MOMENT XGKICK USES THEM. Both are written
    // (qw36 by VIF UNPACK 1,259x, qw81 by VU1 ISW 7,737x -- Â§12.1353), so the "missing pointer"
    // theory is dead and the question is whether the VALUES are right. Â§12.1158 measured qw81
    // holding 0x47825343 -- a float -- which would mean VU1 stores the wrong thing.
    // Measured AT THE RESOURCE per rule (dcccxviii), not at any producer.
    {
        // Â§12.1360: the Â§12.1354 sampler fired on a FIXED STRIDE against a value the microprogram
        // provably alternates (disassembly 0x7B8-0x810: 544 <-> 720). "Identical every sample" was
        // therefore the ALIASING signature and the broken-toggle signature at once -- indistinguishable.
        // Replaced with an UNALIASABLE census: every kick is classified, none sampled.
        {
            static uint64_t s_kicks = 0ull, s_at544 = 0ull, s_at720 = 0ull, s_at896 = 0ull, s_other = 0ull;
            static uint32_t s_lastOther = 0u;
            if (m_xgkick.active)
            {
                ++s_kicks;
                const uint32_t srcQw = m_xgkick.sourceAddress / 16u;
                if (srcQw == 544u) ++s_at544;
                else if (srcQw == 720u) ++s_at720;
                else if (srcQw == 896u) ++s_at896;
                else { ++s_other; s_lastOther = srcQw; }
                static const bool s_kw = [] {
                    const char *e = std::getenv("PS2X_KICKWATCH");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_kw && (s_kicks % 2000ull) == 1ull)
                    std::fprintf(stderr,
                                 "\n[kickwatch] kicks=%llu | qw544=%llu qw720=%llu qw896=%llu other=%llu"
                                 " (lastOther=%u)",
                                 (unsigned long long)s_kicks, (unsigned long long)s_at544,
                                 (unsigned long long)s_at720, (unsigned long long)s_at896,
                                 (unsigned long long)s_other, s_lastOther);
            }
        }
        static uint64_t s_n = 0ull;
        if (g_vups && m_activeVuData && m_activeVuDataSize >= 0x520u && (++s_n % 20000ull) == 1ull)
        {
            uint32_t q36[4]{}, q81[4]{};
            std::memcpy(q36, m_activeVuData + 36u * 16u, 16u);
            std::memcpy(q81, m_activeVuData + 81u * 16u, 16u);
            float f81w; std::memcpy(&f81w, &q81[3], 4u);
            float f36y; std::memcpy(&f36y, &q36[1], 4u);
            std::fprintf(stderr,
                         "\n[ptrwatch] n=%llu active=%u | qw36=[%08X %08X %08X %08X] (.Y=%.3f)"
                         " | qw81=[%08X %08X %08X %08X] (.W=%.3f)",
                         (unsigned long long)s_n, m_activeVuDataSize,
                         q36[0], q36[1], q36[2], q36[3], f36y,
                         q81[0], q81[1], q81[2], q81[3], f81w);
        }
    }
    if (!m_xgkick.active || !m_activeVuData || m_activeVuDataSize == 0u)
        return;

    ++m_xgkick.cycleCredit;
    while (m_xgkick.active && m_xgkick.cycleCredit >= 2u)
    {
        m_xgkick.cycleCredit -= 2u;
        // Â§12.1148: DISAMBIGUATE THE THREE XGKICK FAILURES.
        //
        // All three previously called reportReservedInstruction with just two sentinel values
        // (0xFFFFFFFB twice, 0xFFFFFFF8 once), which prints as "[VU1 reserved lower]
        // instruction=0x..." -- a message that reads as a fetched reserved INSTRUCTION and is
        // neither a fetch nor an instruction. Two whole sections were built on that wording.
        // Each site now says which one it is and dumps the data that caused it.
        if (m_xgkick.copiedBytes > XgkickPipeline::kBufferSize - 16u)
        {
            XGK_DIAG("BUFFER-FULL", 0ull, 0u, 0u, 0u, 0ull);
            reportReservedInstruction(false, 0xFFFFFFFBu);
            m_xgkick.active = false;
            return;
        }

        const uint32_t qwordOffset = m_xgkick.copiedBytes;
        for (uint32_t i = 0; i < 16u; ++i)
        {
            const uint32_t source = (m_xgkick.sourceAddress + m_xgkick.copiedBytes + i) % m_activeVuDataSize;
            m_xgkick.packet[m_xgkick.copiedBytes + i] = m_activeVuData[source];
        }
        m_xgkick.copiedBytes += 16u;

        if (m_xgkick.currentTagEnd == 0u)
        {
            uint64_t tagLo = 0;
            std::memcpy(&tagLo, m_xgkick.packet.data() + qwordOffset, sizeof(tagLo));
            const uint32_t nloop = static_cast<uint32_t>(tagLo & 0x7FFFu);
            const uint32_t format = static_cast<uint32_t>((tagLo >> 58) & 0x3u);
            uint32_t nreg = static_cast<uint32_t>((tagLo >> 60) & 0xFu);
            if (nreg == 0u)
                nreg = 16u;

            uint64_t tagBytes = 16u;
            if (format == 0u)
                tagBytes += static_cast<uint64_t>(nloop) * nreg * 16u;
            else if (format == 1u)
                tagBytes += ((static_cast<uint64_t>(nloop) * nreg + 1u) & ~1ull) * 8u;
            else                                        // 3 is reserved and works like IMAGE on the console
                tagBytes += static_cast<uint64_t>(nloop) * 16u;

            if (tagBytes > XgkickPipeline::kBufferSize - qwordOffset)
            {
                XGK_DIAG("TAGBYTES-OVERFLOW", tagLo, nloop, format, nreg, tagBytes);
                reportReservedInstruction(false, 0xFFFFFFFBu);
                m_xgkick.active = false;
                return;
            }
            m_xgkick.currentTagEnd = qwordOffset + static_cast<uint32_t>(tagBytes);
            m_xgkick.currentTagEop = ((tagLo >> 15) & 1u) != 0u;
            if (m_xgkick.currentTagEop)
                m_xgkick.totalBytes = m_xgkick.currentTagEnd;
        }

        if (m_xgkick.copiedBytes >= m_xgkick.currentTagEnd)
        {
            if (m_xgkick.currentTagEop)
                finishXgkick();
            else
            {
                // The next transferred qword is another GIFtag.
                m_xgkick.currentTagEnd = 0u;
                m_xgkick.currentTagEop = false;
            }
        }
    }
}

// ===== PLAN 12.2539: SEPARATE VU1 EXECUTION FROM WHAT XGKICK COSTS DOWNSTREAM =====
// Every VU1 cost figure in this project is an upper bound, and 12.2498 named the reason:
// PS2X_VUSTUB skips the whole microprogram, and XGKICK executes INSIDE it -- so the stub also
// deletes GIF packet assembly, the arbiter's per-packet allocate/copy/sort, processGIFPacket's
// tag parse and GS register writes, batch assembly, and the DrawPrimitive prologue. 12.2536
// measured how much that is worth: with the rasteriser ON, VUSTUB removes 54% of ALL pixels.
//
// This gate skips ONLY the submit, leaving interpretation and packet assembly running. Under
// PS2X_NORASTER=1:
//     XGKSTUB - VUSTUB   = VU1 execution proper
//     baseline - XGKSTUB = the PATH1 GIF/GS front end
// It is a divergent arm, but the divergence is COMMON-MODE with VUSTUB -- both produce zero GS
// output, both freeze vramHash -- so it cancels in the subtraction, which is exactly what
// 12.2489's `baseline - VUSTUB` could not claim.
//
// File scope, not a function-local static: 12.2529's lesson. finishXgkick runs per XGKICK.
static const bool g_xgkStub = [] {
    const char *e = std::getenv("PS2X_XGKSTUB");
    return e != nullptr && e[0] != '0';
}();

extern std::vector<uint8_t> *g_vu1LogPackets;   // ps2_runtime.cpp, PS2X_VU1LOG
void VU1Interpreter::finishXgkick()
{
    const XgkScope xgkT_{g_xgktime < 0 ? g_vuvurate : (g_xgktime != 0)};   // 12.3041
    if (!m_xgkick.active)
        return;

    // 12.2539: state is still cleared, so the microprogram continues exactly as it would;
    // only the packet never reaches the GIF.
    if (g_xgkStub)
    {
        m_xgkick.active = false;
        return;
    }

    // ===== PLAN 12.2620: DIGEST THE PACKET; ON THE SHADOW ARM DO NOT SUBMIT IT =====
    // The GIF packet is what VU1 is FOR -- the registers are intermediate, these bytes are the
    // product. So they are the primary observable of the differential. And the shadow arm must
    // reproduce the computation without the side effect: running the program twice and submitting
    // twice would draw the frame twice. Digest always, submit only on the real arm.
    {
        uint64_t h = m_gifDigest ? m_gifDigest : 1469598103934665603ull;
        const uint8_t *pb = m_xgkick.packet.data();
        const uint32_t n = m_xgkick.totalBytes;
        for (uint32_t i = 0; i < n; ++i) { h ^= pb[i]; h *= 1099511628211ull; }
        m_gifDigest = h;
        ++m_gifPackets;
    }
    if (m_diffShadow)
    {
        m_xgkick.active = false;
        return;
    }

    if (g_vu1LogPackets != nullptr && m_unit == Unit::VU1)
    {
        const uint8_t *size = reinterpret_cast<const uint8_t *>(&m_xgkick.totalBytes);
        g_vu1LogPackets->insert(g_vu1LogPackets->end(), size, size + 4);
        g_vu1LogPackets->insert(g_vu1LogPackets->end(), m_xgkick.packet.data(), m_xgkick.packet.data() + m_xgkick.totalBytes);
    }
    if (m_activeMemory)
    {   // 12.1847a: braced -- this if was braceless and the tag insert stole its body
        g_ps2PktSrc = "vu1-xgkick";
        m_activeMemory->submitGifPacket(GifPathId::Path1, m_xgkick.packet.data(), m_xgkick.totalBytes);
        // 12.2084: WHICH BRANCH IS LIVE? The else-if's [gifsrc] counter proves that branch runs,
        // but nothing counted THIS one, so "the arbiter path is live" was never measured. If this
        // never prints, m_activeMemory is always null and the brace bug below was inert.
        {
            static uint64_t s_mem = 0ull;
            if ((++s_mem % 20000ull) == 1ull)
            {
                std::fprintf(stderr, "%c[xgkick] via m_activeMemory (arbiter) packets=%llu%c",
                             10, (unsigned long long)s_mem, 10);
                std::fflush(stderr);
            }
        }
    }
    else if (m_activeGs)
    {   // ===== PLAN 12.2084: THE 12.1847a BRACE BUG, STILL LIVE IN THE ELSE-IF. =====
        // The comment three lines up records fixing exactly this in the `if`. The `else if` was
        // left braceless, so the { } logging block below became its ENTIRE body and the
        // processGIFPacket call fell OUTSIDE the chain -- executing unconditionally. When
        // m_activeMemory is set, the packet went to the arbiter AND was drawn again directly;
        // when m_activeGs is null it is a null dereference. Bracing restores the intended
        // if/else-if and is a no-op on the m_activeMemory==null path (the branch is taken anyway).
        // 12.1836: processGIFPacket has TWO callers and 12.1832 cost a build and a run by
        // instrumenting one of three without checking. Count BOTH, so the live path is a
        // measurement rather than an assumption. 12.1835 showed the upload source pointer is a
        // HOST buffer (132 MB outside guest RAM), and m_xgkick.packet is a std::vector -- which
        // would make VU1 the origin of the magenta. This decides it.
        {
            static uint64_t s_n = 0ull;
            if ((++s_n % 20000ull) == 1ull)
            {
                std::fprintf(stderr, "\n[gifsrc] XGKICK packets=%llu",
                             (unsigned long long)s_n);
                std::fflush(stderr);
            }
        }
            m_activeGs->processGIFPacket(m_xgkick.packet.data(), m_xgkick.totalBytes);
        }
    m_xgkick.active = false;
}

void VU1Interpreter::startXgkick(uint32_t qwordAddress)
{
    const XgkScope xgkT_{g_xgktime < 0 ? g_vuvurate : (g_xgktime != 0)};   // 12.3041
    if (m_unit != Unit::VU1 || !m_activeVuData || m_activeVuDataSize < 16u)
        return;

    const uint32_t sourceAddress = (qwordAddress * 16u) % m_activeVuDataSize;

    // Â§12.1149: IS THE XGKICK SOURCE POINTER SANE?
    //
    // The qwords XGKICK decodes are demonstrably not GIFtags (nreg==0 and fmt==0 in every sample,
    // nloop implying 1 MB packets in a 16 KB space). The decoder matches the hardware layout, so it
    // is being pointed at the wrong bytes. VU1 data memory is 16 KB = 1024 qwords, so ANY
    // qwordAddress >= 1024 wraps silently through `% m_activeVuDataSize` and reads arbitrary vertex
    // or texture data as a tag. Report the operand BEFORE the modulo hides it -- the wrap is the
    // thing that makes a bad pointer look like a plausible one.
    {
        if (g_vuxs)
        {
            const uint32_t qwCapacity = m_activeVuDataSize / 16u;
            const bool wrapped = qwordAddress >= qwCapacity;
            static std::atomic<uint32_t> s_n{0u}, s_wrap{0u};
            if (wrapped) s_wrap.fetch_add(1u, std::memory_order_relaxed);
            const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
            // Â§12.1150: DECODE THE TAG **AT ISSUE TIME**, which is the discriminator between the two
            // surviving candidates. progressXgkick decodes it later, after copying; if the qword is
            // already malformed the instant XGKICK is issued, the DATA is wrong where the pointer
            // lands (candidate B, upstream: UNPACK / TOPS-TOP double buffering). If it looks like a
            // valid tag here but fails later, something OVERWRITES VU data between issue and copy.
            // qwAddr=0 failing (Â§12.1150) is why this matters -- an in-range pointer reading garbage
            // cannot be blamed on the pointer.
            // Â§12.1492: HOW MANY KICKS CARRY nloop=0, AND WHAT PRIM DO THE REST ASK FOR?
        // Â§12.1491 saw a valid tag with **nloop=0** (a well-formed packet that draws nothing) in a
        // 3-line sample. `nloop` was printed for the first 8 kicks only and never counted, so its
        // frequency across the ~36,800 kicks of a run is unknown -- and that frequency is the
        // remaining question. PRIM lives in tag bits 47..57 and PRE (the "use PRIM" flag) at bit 46;
        // both are decoded here rather than inferred. Printed on a period so the count is READ, not
        // extrapolated (rule cmxiii).
        {
            uint64_t tg = 0ull;
            std::memcpy(&tg, m_activeVuData + (sourceAddress % m_activeVuDataSize), 8u);
            const uint32_t nl = (uint32_t)(tg & 0x7FFFu);
            const uint32_t pre = (uint32_t)((tg >> 46) & 0x1u);
            const uint32_t prim = (uint32_t)((tg >> 47) & 0x7FFu);
            static std::atomic<uint64_t> s_zero{0ull}, s_nonzero{0ull};
            static std::atomic<uint64_t> s_primType[8];
            if (nl == 0u) s_zero.fetch_add(1ull, std::memory_order_relaxed);
            else
            {
                s_nonzero.fetch_add(1ull, std::memory_order_relaxed);
                if (pre) s_primType[prim & 7u].fetch_add(1ull, std::memory_order_relaxed);
            }
            const uint64_t tot = s_zero.load(std::memory_order_relaxed) +
                                 s_nonzero.load(std::memory_order_relaxed);
            if ((tot % 4000ull) == 0ull)
            {
                // PRIM 3=TRI 4=TRISTRIP 5=TRIFAN 6=SPRITE
                std::fprintf(stderr,
                             "\n[nloop] total=%llu  **nloop0=%llu**  nonzero=%llu | PRE'd PRIM:"
                             " p0=%llu p1=%llu p2=%llu **p3=%llu p4=%llu p5=%llu** p6=%llu p7=%llu\n",
                             (unsigned long long)tot,
                             (unsigned long long)s_zero.load(std::memory_order_relaxed),
                             (unsigned long long)s_nonzero.load(std::memory_order_relaxed),
                             (unsigned long long)s_primType[0].load(std::memory_order_relaxed),
                             (unsigned long long)s_primType[1].load(std::memory_order_relaxed),
                             (unsigned long long)s_primType[2].load(std::memory_order_relaxed),
                             (unsigned long long)s_primType[3].load(std::memory_order_relaxed),
                             (unsigned long long)s_primType[4].load(std::memory_order_relaxed),
                             (unsigned long long)s_primType[5].load(std::memory_order_relaxed),
                             (unsigned long long)s_primType[6].load(std::memory_order_relaxed),
                             (unsigned long long)s_primType[7].load(std::memory_order_relaxed));
                std::fflush(stderr);
            }
        }

        // S12.1510: THE PROBE NOW ASSERTS ITS OWN PREMISE (rules i, cmxxii, cmxl).
        // S12.1509 recorded a probe that had never fired and could not say why: there was no
        // unconditional counter, so "not reached", "reached but the gate never matched" and
        // "matched but throttled" all looked identical -- silence. This version counts EVERY entry
        // and EVERY gate term separately, and prints unconditionally on a period, so its own
        // plumbing is verified by the same output that carries the measurement.
        {
            uint64_t t0 = 0ull;
            std::memcpy(&t0, m_activeVuData + (sourceAddress % m_activeVuDataSize), 8u);
            uint64_t t1 = 0ull;
            std::memcpy(&t1, m_activeVuData + ((sourceAddress + 8u) % m_activeVuDataSize), 8u);
            const uint32_t nl = (uint32_t)(t0 & 0x7FFFu);
            const uint32_t nrRaw = (uint32_t)((t0 >> 60) & 0xFu);
            const uint32_t nr = (nrRaw == 0u) ? 16u : nrRaw;
            const uint32_t fmt = (uint32_t)((t0 >> 58) & 0x3u);
            const bool pre = ((t0 >> 46) & 1u) != 0u;
            const uint32_t pr = (uint32_t)((t0 >> 47) & 0x7u);

            static std::atomic<uint64_t> s_reached{0ull};
            static std::atomic<uint64_t> s_nlOk{0ull}, s_nrOk{0ull}, s_preOk{0ull}, s_prOk{0ull};
            static std::atomic<uint64_t> s_fmt0{0ull}, s_hasXyzf2{0ull}, s_allOk{0ull};
            static std::atomic<uint64_t> s_adcSet[3], s_adcClr[3], s_meas{0ull};
            // S12.1513: the critic is right that nobody has looked at the COORDINATES. Decode
            // X/Y/Z per vertex and keep the range for masked and unmasked separately, plus a
            // histogram of the W word (expected: only FTOI4(255)=0x0FF0 and FTOI4(2303)=0x8FF0),
            // plus a tail-vs-middle split to test the fixed-loop-padding explanation.
            static std::atomic<uint64_t> s_wHist[3];      // 0 = 0x0FF0, 1 = 0x8FF0, 2 = other
            static std::atomic<uint64_t> s_tail[2], s_mid[2];   // [0] = drawn, [1] = masked
            static uint32_t s_xMin[2] = {0xFFFFFFFFu, 0xFFFFFFFFu}, s_xMax[2] = {0u, 0u};
            static uint32_t s_yMin[2] = {0xFFFFFFFFu, 0xFFFFFFFFu}, s_yMax[2] = {0u, 0u};
            static uint32_t s_zMin[2] = {0xFFFFFFFFu, 0xFFFFFFFFu}, s_zMax[2] = {0u, 0u};
            static uint32_t s_wOther = 0u;
            static uint64_t s_lastVhi = 0ull, s_lastVhi2 = 0ull, s_lastTag = 0ull, s_lastRegs = 0ull;

            const uint64_t rr = s_reached.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            if (nl != 0u)  s_nlOk.fetch_add(1ull, std::memory_order_relaxed);
            if (nr == 3u)  s_nrOk.fetch_add(1ull, std::memory_order_relaxed);
            if (pre)       s_preOk.fetch_add(1ull, std::memory_order_relaxed);
            if (pr == 4u)  s_prOk.fetch_add(1ull, std::memory_order_relaxed);
            if (fmt == 0u) s_fmt0.fetch_add(1ull, std::memory_order_relaxed);

            // Find an XYZF2 (0x4) or XYZ2 (0x5) descriptor anywhere in REGS -- do not assume order.
            uint32_t xyzIdx = 0xFFFFu;
            for (uint32_t i = 0u; i < nr && i < 16u; ++i)
            {
                const uint32_t d = (uint32_t)((t1 >> (i * 4u)) & 0xFu);
                if (d == 0x4u || d == 0x5u) { xyzIdx = i; break; }
            }
            const bool hasXyz = (xyzIdx != 0xFFFFu);
            if (hasXyz) s_hasXyzf2.fetch_add(1ull, std::memory_order_relaxed);
            if (nl != 0u && nr == 3u && pre && pr == 4u) s_allOk.fetch_add(1ull, std::memory_order_relaxed);

            // S12.1512: MEASURE **EVERY** VERTEX IN THE PACKET, BUCKETED BY ITS POSITION IN THE
            // STRIP -- not just the first (rule iii: never first-N sampling, which S12.1510 broke).
            // A PS2 tri-strip legitimately carries ADC=1 on the leading vertices of each strip so
            // the vertex queue primes without drawing degenerate triangles. Sampling only loop 0
            // therefore reports ~100% ADC=1 on a COMPLETELY HEALTHY stream. The discriminator is
            // the rate at loop index >= 2, where a healthy strip must be overwhelmingly ADC=0.
            if (nl != 0u && fmt == 0u && hasXyz)
            {
                s_meas.fetch_add(1ull, std::memory_order_relaxed);
                const uint32_t loops = (nl < 64u) ? nl : 64u;   // bound the walk, not the sample
                for (uint32_t n = 0u; n < loops; ++n)
                {
                    const uint32_t vaddr =
                        (sourceAddress + 16u * (1u + n * nr + xyzIdx)) % m_activeVuDataSize;
                    uint64_t vhi = 0ull;
                    std::memcpy(&vhi, m_activeVuData + ((vaddr + 8u) % m_activeVuDataSize), 8u);
                    const bool adc = ((vhi >> 47) & 1u) != 0u;
                    const uint32_t b = (n < 2u) ? n : 2u;       // bucket 0, 1, and "rest"
                    if (adc) s_adcSet[b].fetch_add(1ull, std::memory_order_relaxed);
                    else     s_adcClr[b].fetch_add(1ull, std::memory_order_relaxed);
                    // S12.1513: X/Y/Z/W of the same qword. PACKED XYZF2: X = bits 0..15,
                    // Y = bits 32..47, Z = bits 64..87, W word = bits 96..127.
                    {
                        uint64_t vlo = 0ull;
                        std::memcpy(&vlo, m_activeVuData + vaddr, 8u);
                        const uint32_t vx = (uint32_t)(vlo & 0xFFFFu);
                        const uint32_t vy = (uint32_t)((vlo >> 32) & 0xFFFFu);
                        const uint32_t vz = (uint32_t)(vhi & 0xFFFFFFu);
                        const uint32_t vw = (uint32_t)(vhi >> 32);
                        if (vw == 0x00000FF0u)      s_wHist[0].fetch_add(1ull, std::memory_order_relaxed);
                        else if (vw == 0x00008FF0u) s_wHist[1].fetch_add(1ull, std::memory_order_relaxed);
                        else { s_wHist[2].fetch_add(1ull, std::memory_order_relaxed); s_wOther = vw; }
                        const uint32_t g = adc ? 1u : 0u;
                        if (vx < s_xMin[g]) s_xMin[g] = vx;   if (vx > s_xMax[g]) s_xMax[g] = vx;
                        if (vy < s_yMin[g]) s_yMin[g] = vy;   if (vy > s_yMax[g]) s_yMax[g] = vy;
                        if (vz < s_zMin[g]) s_zMin[g] = vz;   if (vz > s_zMax[g]) s_zMax[g] = vz;
                        if (n + 1u == nl) s_tail[g].fetch_add(1ull, std::memory_order_relaxed);
                        else              s_mid[g].fetch_add(1ull, std::memory_order_relaxed);
                    }
                    if (n == 0u) { s_lastVhi = vhi; s_lastTag = t0; s_lastRegs = t1; }
                    if (n == 2u) s_lastVhi2 = vhi;
                }
            }

            // UNCONDITIONAL report: fires on entry count, never on a gate. Silence here means the
            // function is not reached at all -- which is a different fact from an unmatched gate.
            // The ADC numbers are reported PER STRIP POSITION: v0 and v1 are the priming vertices a
            // healthy tri-strip legitimately masks; **vRest is the discriminator**.
            if (rr <= 3ull || (rr % 2000ull) == 0ull)
            {
                std::fprintf(stderr,
                             "\n[vuadc] reached=%llu | terms: nl!=0=%llu nr==3=%llu pre=%llu pr==4=%llu"
                             " fmt0=%llu hasXYZ=%llu strictAll=%llu | packets=%llu"
                             " | ADC v0 set/clr=%llu/%llu  v1 set/clr=%llu/%llu"
                             "  **vRest set/clr=%llu/%llu**"
                             " | top=%u itop=%u qw=%u src=0x%X | tag=0x%016llX regs=0x%016llX vhi0=0x%016llX vhi2=0x%016llX\n",
                             (unsigned long long)rr,
                             (unsigned long long)s_nlOk.load(std::memory_order_relaxed),
                             (unsigned long long)s_nrOk.load(std::memory_order_relaxed),
                             (unsigned long long)s_preOk.load(std::memory_order_relaxed),
                             (unsigned long long)s_prOk.load(std::memory_order_relaxed),
                             (unsigned long long)s_fmt0.load(std::memory_order_relaxed),
                             (unsigned long long)s_hasXyzf2.load(std::memory_order_relaxed),
                             (unsigned long long)s_allOk.load(std::memory_order_relaxed),
                             (unsigned long long)s_meas.load(std::memory_order_relaxed),
                             (unsigned long long)s_adcSet[0].load(std::memory_order_relaxed),
                             (unsigned long long)s_adcClr[0].load(std::memory_order_relaxed),
                             (unsigned long long)s_adcSet[1].load(std::memory_order_relaxed),
                             (unsigned long long)s_adcClr[1].load(std::memory_order_relaxed),
                             (unsigned long long)s_adcSet[2].load(std::memory_order_relaxed),
                             (unsigned long long)s_adcClr[2].load(std::memory_order_relaxed),
                             m_state.top, m_state.itop, qwordAddress, sourceAddress,
                             (unsigned long long)s_lastTag, (unsigned long long)s_lastRegs,
                             (unsigned long long)s_lastVhi, (unsigned long long)s_lastVhi2);
                std::fprintf(stderr,
                             "[vugeom] W: 0x0FF0(draw)=%llu 0x8FF0(mask)=%llu other=%llu(last=0x%08X)"
                             " | tail drawn/masked=%llu/%llu  mid drawn/masked=%llu/%llu"
                             " | DRAWN x[%u..%u] y[%u..%u] z[%u..%u]"
                             " | MASKED x[%u..%u] y[%u..%u] z[%u..%u]\n",
                             (unsigned long long)s_wHist[0].load(std::memory_order_relaxed),
                             (unsigned long long)s_wHist[1].load(std::memory_order_relaxed),
                             (unsigned long long)s_wHist[2].load(std::memory_order_relaxed), s_wOther,
                             (unsigned long long)s_tail[0].load(std::memory_order_relaxed),
                             (unsigned long long)s_tail[1].load(std::memory_order_relaxed),
                             (unsigned long long)s_mid[0].load(std::memory_order_relaxed),
                             (unsigned long long)s_mid[1].load(std::memory_order_relaxed),
                             s_xMin[0], s_xMax[0], s_yMin[0], s_yMax[0], s_zMin[0], s_zMax[0],
                             s_xMin[1], s_xMax[1], s_yMin[1], s_yMax[1], s_zMin[1], s_zMax[1]);
                std::fflush(stderr);
            }
        }

        uint64_t issueTagLo = 0ull;
            std::memcpy(&issueTagLo, m_activeVuData + (sourceAddress % m_activeVuDataSize), 8u);
            const uint32_t iNloop = (uint32_t)(issueTagLo & 0x7FFFu);
            const uint32_t iFmt = (uint32_t)((issueTagLo >> 58) & 0x3u);
            uint32_t iNreg = (uint32_t)((issueTagLo >> 60) & 0xFu);
            const bool iNregWasZero = (iNreg == 0u);
            if (iNreg == 0u) iNreg = 16u;
            // A tag is "plausible" if it fits the 16 KB data space at all.
            const uint64_t iBytes = (iFmt == 0u) ? 16ull + (uint64_t)iNloop * iNreg * 16ull
                                  : (iFmt == 1u) ? 16ull + (((uint64_t)iNloop * iNreg + 1u) & ~1ull) * 8ull
                                  : (iFmt == 2u) ? 16ull + (uint64_t)iNloop * 16ull
                                                 : 0ull;
            const bool plausible = (iFmt != 3u) && (iBytes != 0ull) && (iBytes <= m_activeVuDataSize);
            if (k <= 8u || wrapped || !plausible || (k % 20000u) == 0u)
                std::fprintf(stderr,
                             "\n[xgksrc] k=%u wrapped=%u qwAddr=%u (0x%X) qwCap=%u src=0x%X"
                             " top=%u itop=%u pc=0x%X %s | ISSUE tag=0x%016llX nloop=%u fmt=%u"
                             " nreg=%u%s bytes=%llu %s\n",
                             k, s_wrap.load(std::memory_order_relaxed), qwordAddress, qwordAddress,
                             qwCapacity, sourceAddress, m_state.top, m_state.itop, m_state.pc,
                             wrapped ? "<<<WRAPPED" : "",
                             (unsigned long long)issueTagLo, iNloop, iFmt, iNreg,
                             iNregWasZero ? "(raw0)" : "", (unsigned long long)iBytes,
                             plausible ? "PLAUSIBLE" : "<<< NOT A VALID TAG AT ISSUE");
        }
    }
    m_xgkick.reset();
    m_xgkick.active = true;
    m_xgkick.sourceAddress = sourceAddress;
    m_xgkick.cycleCredit = 1u; // XGKICK's issue cycle counts toward PATH1.
    m_xgkick.issueCycle = m_cycle;
}

void VU1Interpreter::advanceOneCycle()
{
    // Â§12.1162: WATCH qw36 FOR **CHANGE**, and name the transition.
    //
    // UNPACK writes the correct XGKICK pointer there (qw36.Y = 0x2D0 = 720) yet the kick reads
    // [0,0,0,0x47825343]. Four sections theorised about WHO writes it -- UNPACK, TOPS, wrapping --
    // and two of those were retracted. So stop asking who writes and ask what CHANGES: snapshot the
    // 16 bytes each cycle and report every transition with the VU pc in effect. If a VU instruction
    // (e.g. ISW) is doing it, the pc names it; if the bytes change while VU1 is not executing, the
    // writer is outside VU1 and the pc will not move.
    {
        if (g_vuqw && m_activeVuData != nullptr && m_activeVuDataSize >= (36u * 16u + 16u))
        {
            static uint32_t s_prev[4] = {0u, 0u, 0u, 0u};
            static bool s_have = false;
            uint32_t cur[4];
            std::memcpy(cur, m_activeVuData + 36u * 16u, 16u);
            if (!s_have || std::memcmp(cur, s_prev, 16u) != 0)
            {
                static std::atomic<uint32_t> s_n{0u};
                const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
                if (k <= 24u || (k % 2000u) == 0u)
                    std::fprintf(stderr,
                                 "\n[qw36] k=%u pc=0x%X cycle=%llu  [%08X %08X %08X %08X] -> [%08X %08X %08X %08X]\n",
                                 k, m_state.pc, (unsigned long long)m_cycle,
                                 s_prev[0], s_prev[1], s_prev[2], s_prev[3],
                                 cur[0], cur[1], cur[2], cur[3]);
                std::memcpy(s_prev, cur, 16u);
                s_have = true;
            }
        }
    }
    if (g_vuadv == 0)   // 12.3027
    {
        ++m_cycle;
        m_state.cycles = m_cycle;
        m_commitDirty = true;
        if (commitSkippable()) m_commitDirty = false; else commitReadyPipelines();   // 12.3114
        if ((g_vubook & 1) == 0 || m_xgkick.active) progressXgkick();   // 12.3113
        return;
    }
    if (g_vuadv == 2)   // 12.3028: probe-only control -- same two reads, empty region
    {
        const auto _c0 = std::chrono::steady_clock::now();
        const unsigned long long _cx0 = g_xgkNs;
        const unsigned long long _cd = (unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _c0).count();
        const unsigned long long _cxd = g_xgkNs - _cx0;
        g_advNs += (_cd > _cxd) ? (_cd - _cxd) : 0ull;
        ++g_advN;
        ++m_cycle;
        m_state.cycles = m_cycle;
        m_commitDirty = true;
        if (commitSkippable()) m_commitDirty = false; else commitReadyPipelines();   // 12.3114
        if ((g_vubook & 1) == 0 || m_xgkick.active) progressXgkick();   // 12.3113
        return;
    }
    {
        const auto _a0 = std::chrono::steady_clock::now();
        const unsigned long long _x0 = g_xgkNs;
        ++m_cycle;
        m_state.cycles = m_cycle;
        m_commitDirty = true;
        if (commitSkippable()) m_commitDirty = false; else commitReadyPipelines();   // 12.3114
        if ((g_vubook & 1) == 0 || m_xgkick.active) progressXgkick();   // 12.3113
        const unsigned long long _d = (unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _a0).count();
        const unsigned long long _xd = g_xgkNs - _x0;
        g_advNs += (_d > _xd) ? (_d - _xd) : 0ull;
        ++g_advN;
    }
}

// 12.3117: advanceTo steps ONE CYCLE AT A TIME. If no pipeline is live and XGKICK is idle,
// every iteration commits nothing, kicks nothing, and only increments a counter -- the whole
// span could be assigned in one store. Census first (PS2X_VUJUMPC), optimisation second: this
// file has too many sections that optimised a span nobody had measured.
void VU1Interpreter::advanceTo(uint64_t targetCycle)
{
    if (g_vujumpc)
    {
        const uint64_t span = (targetCycle > m_cycle) ? (targetCycle - m_cycle) : 0ull;
        const bool idle = (m_storeLive | m_vfLive | m_viLive | m_accLive | m_flagLive) == 0u
                          && !m_fdiv.valid && !m_efu[0].valid && !m_efu[1].valid
                          && !m_xgkick.active;
        ++g_jtCalls; g_jtCycles += span;
        if (idle) { ++g_jtIdleCalls; g_jtIdleCycles += span; }
        unsigned b = 0u; while (b < 7u && span > (1ull << b)) ++b;
        ++g_jtHist[b];
    }
    // 12.3137: 12.3117 measured 1.27M idle cycles/run here and DECLINED to write this,
    // because 0.05 ms/present was under the frame metric's floor. 12.3135's ns/instr metric
    // has a floor of 0.03 ms, so it is now measurable. Nothing live means no commit can fire
    // and no xgkick can progress, so the whole span is one store.
    if ((g_vubook & 8) != 0 && m_cycle < targetCycle
        && (m_storeLive | m_vfLive | m_viLive | m_accLive | m_flagLive) == 0u
        && !m_fdiv.valid && !m_efu[0].valid && !m_efu[1].valid && !m_xgkick.active)
    {
        m_cycle = targetCycle;
        m_state.cycles = m_cycle;
        m_commitDirty = true;
        return;
    }
    while (m_cycle < targetCycle)
        advanceOneCycle();
}

bool VU1Interpreter::pipelinesPending() const
{
    if (g_vujumpc) ++g_ppCalls;
    // 12.3137: 12.3118 counted 1,542,540 calls here, each walking FIVE arrays, and declined
    // the rewrite at ~0.11 ms/present -- under the old floor, over the new one. The live
    // counters already encode exactly what the walks are looking for (12.2648/12.3084).
    if ((g_vubook & 16) != 0)
        return (m_storeLive | m_vfLive | m_viLive | m_accLive | m_flagLive) != 0u
               || m_fdiv.valid || m_xgkick.active || m_efu[0].valid || m_efu[1].valid;
    if (m_fdiv.valid || m_xgkick.active)
        return true;
    for (const ScalarPipelineEntry &entry : m_efu)
        if (entry.valid)
            return true;
    for (const FlagPipelineEntry &entry : m_flagPipeline)
        if (entry.valid)
            return true;
    for (const PendingStore &store : m_storePipeline)
        if (store.valid)
            return true;
    for (const PendingVfWrite &write : m_vfWritePipeline)
        if (write.valid)
            return true;
    for (const PendingViWrite &write : m_viWritePipeline)
        if (write.valid)
            return true;
    for (const PendingAccWrite &write : m_accWritePipeline)
        if (write.valid)
            return true;
    return false;
}

void VU1Interpreter::flushPipelines()
{
    if (g_vujumpc) { ++g_fpCalls; const uint64_t c0 = m_cycle;
                     while (pipelinesPending()) advanceOneCycle();
                     g_fpCycles += (m_cycle - c0); return; }
    while (pipelinesPending())
        advanceOneCycle();
}

uint64_t VU1Interpreter::calculatePairReadyCycle(const DecodedInstructionPair &decoded) const
{
    // 12.3149: price the hazard scan inside the 44.50 ns step loop (12.3143). The trace fast
    // path exists to SKIP this, and it still runs for the ~56% of pairs outside a window.
    // =1 times the real scan, =2 times an empty region in the same place.
    if (g_vurdyt != 0)
    {
        const auto _y0 = std::chrono::steady_clock::now();
        uint64_t r = 0ull;
        if (g_vurdyt == 1) r = calculatePairReadyCycleImpl(decoded);
        g_rdNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                      std::chrono::steady_clock::now() - _y0).count();
        ++g_rdN;
        if (g_vurdyt == 2) r = calculatePairReadyCycleImpl(decoded);
        return r;
    }
    return calculatePairReadyCycleImpl(decoded);
}

uint64_t VU1Interpreter::calculatePairReadyCycleImpl(const DecodedInstructionPair &decoded) const
{
    // 12.2694: the probe/hit census that motivated the set-bit form (14.16 probes/pair against
    // ~0.9 ms/present even switched OFF. The numbers live in PLAN 12.2694, not in the loop.

    uint64_t ready = m_cycle;
    const InstructionUsage *usages[2] = {
        &decoded.upperUsage,
        &decoded.lowerUsage};
    for (const InstructionUsage *usage : usages)
    {
        if (!usage)
            continue;
        for (uint32_t index = 0; index < usage->vfReadCount; ++index)
        {
            const VfAccess &access = usage->vfRead[index];
            if (g_vureadbits == 2 || (g_vureadbits == 1 && m_diffShadow))
            {
                // laneForComponent(c) = 1 << (3 - c), so set bit b IS component 3 - b. The order
                // becomes descending; std::max is commutative, so the result is bit-identical --
                // the same argument 12.2566 made for viRead.
                for (uint32_t lm = (uint32_t)access.lanes & 0xFu; lm != 0u; lm &= (lm - 1u))
                {
                    ready = std::max(ready,
                        m_vfReady[access.reg][3u - (uint32_t)std::countr_zero(lm)]);
                }
            }
            else
            for (uint32_t component = 0; component < 4u; ++component)
            {
                if ((access.lanes & laneForComponent(component)) != 0u)
                {
                    ready = std::max(ready, m_vfReady[access.reg][component]);
                }
            }
        }
        // ===== PLAN 12.2566: ITERATE THE SET BITS, NOT THE REGISTER FILE =====
        // viRead is a uint16_t bitmask and this walked all 15 registers to find the 0-2 that are
        // set. calculatePairReadyCycle runs TWICE per pair, so this loop alone was 30 iterations
        // per pair to service a 5% stall rate. Bit-identical result: same registers, same order
        // (countr_zero yields ascending indices), and std::max is commutative anyway.
        for (uint32_t m = (uint32_t)usage->viRead & 0xFFFEu; m != 0u; m &= (m - 1u))
            ready = std::max(ready, m_viReady[(uint32_t)std::countr_zero(m)]);
        if (g_vureadbits == 2 || (g_vureadbits == 1 && m_diffShadow))
        {
            for (uint32_t am = (uint32_t)usage->accRead & 0xFu; am != 0u; am &= (am - 1u))
            {
                ready = std::max(ready, m_accReady[3u - (uint32_t)std::countr_zero(am)]);
            }
        }
        else
        for (uint32_t component = 0; component < 4u; ++component)
        {
            if ((usage->accRead & laneForComponent(component)) != 0u)
            {
                ready = std::max(ready, m_accReady[component]);
            }
        }
    }

    if (decoded.lowerUsage.pipeline == PipelineFdiv && m_fdiv.valid)
        ready = std::max(ready, m_fdiv.readyCycle);
    if (decoded.lowerUsage.pipeline == PipelineEfu)
        ready = std::max(ready, m_efuResourceReady);
    if (decoded.lowerUsage.waitQ && m_fdiv.valid)
        ready = std::max(ready, m_fdiv.readyCycle);
    if (decoded.lowerUsage.waitP)
    {
        for (const ScalarPipelineEntry &entry : m_efu)
            if (entry.valid)
                ready = std::max(ready, entry.readyCycle);
    }
    if (decoded.lowerUsage.pipeline == PipelineXgkick && m_xgkick.active)
        ready = std::max(ready, m_cycle + 1u);
    return ready;
}

void VU1Interpreter::execUpper(uint32_t instr)
{
    if (g_vuexect == 0) { execUpperImpl(instr); return; }
    const auto _e0 = std::chrono::steady_clock::now();
    if (g_vuexect == 1) execUpperImpl(instr);
    g_exUNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _e0).count();
    ++g_exUN;   // 12.3177: upper and lower counted separately
    if (g_vuexect == 2) execUpperImpl(instr);
}

void VU1Interpreter::execLower(uint32_t instr, uint8_t *vuData, uint32_t dataSize, GS &gs,
                               PS2Memory *memory, uint32_t upperInstr)
{
    if (g_vuexect == 0) { execLowerImpl(instr, vuData, dataSize, gs, memory, upperInstr); return; }
    const auto _e0 = std::chrono::steady_clock::now();
    if (g_vuexect == 1) execLowerImpl(instr, vuData, dataSize, gs, memory, upperInstr);
    g_exLNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                  std::chrono::steady_clock::now() - _e0).count();
    ++g_exLN;   // 12.3177
    if (g_vuexect == 2) execLowerImpl(instr, vuData, dataSize, gs, memory, upperInstr);
}

void VU1Interpreter::markPairWrites(const DecodedInstructionPair &decoded)
{
    if (g_vumarkt != 0)
    {
        const auto _m0 = std::chrono::steady_clock::now();
        if (g_vumarkt == 1) markPairWritesImpl(decoded);
        g_mkNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                      std::chrono::steady_clock::now() - _m0).count();
        ++g_mkN;
        if (g_vumarkt == 2) markPairWritesImpl(decoded);   // outside the timed region
        return;
    }
    markPairWritesImpl(decoded);
}

void VU1Interpreter::markPairWritesImpl(const DecodedInstructionPair &decoded)
{
    const VfAccess lowerWrite = decoded.lowerUsage.vfWrite;
    if (lowerWrite.reg != 0u &&
        decoded.suppressedLowerVf != lowerWrite.reg)
    {
        const uint32_t latency = decoded.lowerUsage.vfLatency != 0u
                                     ? decoded.lowerUsage.vfLatency
                                     : decoded.lowerUsage.latency;
        // 12.3106: readyAt was called PER LANE -- up to four identical calls per write, each
        // recomputing m_cycle + latency and repeating the same idempotent m_pipeMinReady and
        // m_commitDirty updates. 12.2566 hoisted exactly this for the vi block and the vf
        // blocks were left alone. One call, then assign.
        const uint64_t lowRdy = readyAt(latency, 8u);
        for (uint32_t component = 0; component < 4u; ++component)
        {
            if ((lowerWrite.lanes & laneForComponent(component)) != 0u)
                m_vfReady[lowerWrite.reg][component] = lowRdy;
        }
    }

    const VfAccess upperWrite = decoded.upperUsage.vfWrite;
    if (upperWrite.reg != 0u)
    {
        const uint32_t latency = decoded.upperUsage.vfLatency != 0u
                                     ? decoded.upperUsage.vfLatency
                                     : decoded.upperUsage.latency;
        const uint64_t upRdy = readyAt(latency, 8u);   // 12.3106
        for (uint32_t component = 0; component < 4u; ++component)
        {
            if ((upperWrite.lanes & laneForComponent(component)) != 0u)
                m_vfReady[upperWrite.reg][component] = upRdy;
        }
    }

    // 12.2566: same rewrite, same reasoning. The latency expression is loop-invariant, so hoist it
    // as well rather than re-evaluating the ternary per register.
    if (((uint32_t)decoded.lowerUsage.viWrite & 0xFFFEu) != 0u)
    {
        const uint64_t viLat = m_cycle + (decoded.lowerUsage.viLatency != 0u
                                              ? decoded.lowerUsage.viLatency
                                              : decoded.lowerUsage.latency);
        for (uint32_t m = (uint32_t)decoded.lowerUsage.viWrite & 0xFFFEu; m != 0u; m &= (m - 1u))
            m_viReady[(uint32_t)std::countr_zero(m)] = viLat;
    }
    if (decoded.upperUsage.accWrite != 0u)   // 12.3106: hoist, and skip the loop entirely
    {                                       // when nothing writes acc
        const uint64_t accRdy = m_cycle + vuAccLatency(kAccForwardLatency);
        for (uint32_t component = 0; component < 4u; ++component)
        {
            if ((decoded.upperUsage.accWrite & laneForComponent(component)) != 0u)
                m_accReady[component] = accRdy;
        }
    }
}

std::atomic<uint64_t> g_vu1InstrCount{0ull};
// 12.3024: runInterpreted is shared by VU0 and VU1, so g_vu1InstrCount -- the denominator
// behind every ns/instr figure in this file, including the 331 ns headline (12.2495) -- has
// been counting BOTH units under a VU1 name. Same class of defect as 12.3019. Split it.
std::atomic<uint64_t> g_vuInstrU0{0ull}, g_vuInstrU1{0ull};
void ps2xVuUnitInstr(unsigned long long *u0, unsigned long long *u1)   // 12.3024: accessor,
{   // the reader is in an anonymous namespace, hence the accessor.
    // 12.3089: FALL BACK AT THE SOURCE. 12.3087 gated the per-unit counters and broke every
    // reporter that divides by them -- [vuphase] printed nothing and [vuadv] printed
    // "0.00 ns per VU1 instr". 12.3088 patched one caller; there were two. Fix it here so a
    // third cannot be missed: with the split off, report the shared counter as VU1.
    *u0 = g_vuInstrU0.load(); *u1 = g_vuInstrU1.load();
    if (*u0 == 0ull && *u1 == 0ull)
        *u1 = g_vu1InstrCount.load(std::memory_order_relaxed); }


VU1Interpreter::InstructionUsage VU1Interpreter::decodeUpperUsage(uint32_t upper) const
{
    InstructionUsage usage;
    usage.pipeline = PipelineFmac;
    usage.latency = kFmacLatency;

    const uint8_t op = static_cast<uint8_t>(upper & 0x3Fu);
    const uint8_t dest = DEST(upper);
    const uint8_t fs = FS(upper);
    const uint8_t ft = FT(upper);
    const uint8_t fd = FD(upper);

    if (op <= 0x2Fu)
    {
        addVfRead(usage, fs, dest);
        addVfWrite(usage, fd, dest);
        if (op <= 0x1Bu)
            addVfRead(usage, ft, laneForComponent(op & 3u));
        else if (op >= 0x28u)
            addVfRead(usage, ft, op == 0x2Eu ? 0xEu : dest);
        if (op == 0x08u || op == 0x09u || op == 0x0Au || op == 0x0Bu ||
            op == 0x0Cu || op == 0x0Du || op == 0x0Eu || op == 0x0Fu ||
            op == 0x21u || op == 0x23u || op == 0x25u || op == 0x27u ||
            op == 0x29u || op == 0x2Du || op == 0x2Eu)
        {
            usage.accRead = dest;
        }
        return usage;
    }

    if (op >= 0x3Cu)
    {
        const uint8_t special = static_cast<uint8_t>((upper & 3u) | ((upper >> 4) & 0x7Cu));
        const bool writesAcc =
            special <= 0x0Fu ||
            (special >= 0x18u && special <= 0x1Cu) ||
            special == 0x1Eu ||
            (special >= 0x20u && special <= 0x2Au) ||
            (special >= 0x2Cu && special <= 0x2Eu);
        if (writesAcc)
        {
            addVfRead(usage, fs, dest);
            if (special <= 0x1Bu)
                addVfRead(usage, ft, laneForComponent(special & 3u));
            else if ((special >= 0x28u && special <= 0x2Eu))
                addVfRead(usage, ft, special == 0x2Eu ? 0xEu : dest);
            usage.accWrite = dest;
            if ((special >= 0x08u && special <= 0x0Fu) ||
                special == 0x21u || special == 0x23u || special == 0x25u ||
                special == 0x27u || special == 0x29u || special == 0x2Du)
            {
                usage.accRead = dest;
            }
        }
        else if (special >= 0x10u && special <= 0x17u)
        {
            addVfRead(usage, fs, dest);
            addVfWrite(usage, ft, dest);
        }
        else if (special == 0x1Du)
        {
            addVfRead(usage, fs, dest);
            addVfWrite(usage, ft, dest);
        }
        else if (special == 0x1Fu)
        {
            addVfRead(usage, fs, 0xEu);
            addVfRead(usage, ft, 0x1u);
            usage.writesClip = true;
        }
        else if (special != 0x2Fu && special != 0x30u)
        {
            usage.reserved = true;
        }
        return usage;
    }

    usage.reserved = true;
    return usage;
}

VU1Interpreter::InstructionUsage VU1Interpreter::decodeLowerUsage(uint32_t lower) const
{
    InstructionUsage usage;
    if (lower == 0u || lower == 0x8000033Cu)
        return usage;

    const uint8_t opHi = static_cast<uint8_t>((lower >> 25) & 0x7Fu);
    const uint8_t vfT = FT(lower);
    const uint8_t vfS = FS(lower);
    const uint8_t viT = VIT(lower);
    const uint8_t viS = VIS(lower);
    const uint8_t viD = VID(lower);
    const uint8_t dest = DEST(lower);
    auto readVi = [&](uint8_t reg)
    {
        if (reg != 0u)
            usage.viRead |= static_cast<uint16_t>(1u << reg);
    };
    auto writeVi = [&](uint8_t reg)
    {
        if (reg != 0u)
            usage.viWrite |= static_cast<uint16_t>(1u << reg);
    };

    switch (opHi)
    {
    case 0x00:
        usage.pipeline = PipelineLsu;
        usage.latency = 4u;
        readVi(viS);
        addVfWrite(usage, vfT, dest);
        return usage;
    case 0x01:
        usage.pipeline = PipelineLsu;
        usage.latency = 1u;
        readVi(viT);
        addVfRead(usage, vfS, dest);
        return usage;
    case 0x04:
        usage.pipeline = PipelineLsu;
        usage.latency = 4u;
        readVi(viS);
        writeVi(viT);
        return usage;
    case 0x05:
        usage.pipeline = PipelineLsu;
        usage.latency = 1u;
        readVi(viS);
        readVi(viT);
        return usage;
    case 0x08:
    case 0x09:
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        usage.delaysNextBranchRead = true;
        readVi(viS);
        writeVi(viT);
        return usage;
    case 0x10:
    case 0x12:
    case 0x13:
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        usage.readsClip = true;
        writeVi(1u);
        return usage;
    case 0x11:
        usage.pipeline = PipelineFmac;
        usage.latency = kFmacLatency;
        usage.writesClip = true;
        return usage;
    case 0x14:
    case 0x16:
    case 0x17:
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        writeVi(viT);
        return usage;
    case 0x15:
        usage.pipeline = PipelineFmac;
        usage.latency = kFmacLatency;
        return usage;
    case 0x18:
    case 0x1A:
    case 0x1B:
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        readVi(viS);
        writeVi(viT);
        return usage;
    case 0x1C:
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        usage.readsClip = true;
        writeVi(viT);
        return usage;
    case 0x20:
        usage.pipeline = PipelineBranch;
        return usage;
    case 0x21:
        usage.pipeline = PipelineBranch;
        usage.latency = 1u;
        writeVi(viT);
        return usage;
    case 0x24:
        usage.pipeline = PipelineBranch;
        readVi(viS);
        return usage;
    case 0x25:
        usage.pipeline = PipelineBranch;
        usage.latency = 1u;
        readVi(viS);
        writeVi(viT);
        return usage;
    case 0x28:
    case 0x29:
        usage.pipeline = PipelineBranch;
        readVi(viS);
        readVi(viT);
        return usage;
    case 0x2C:
    case 0x2D:
    case 0x2E:
    case 0x2F:
        usage.pipeline = PipelineBranch;
        readVi(viS);
        return usage;
    case 0x40:
        break;
    default:
        usage.reserved = true;
        return usage;
    }

    const uint8_t direct = static_cast<uint8_t>(lower & 0x3Fu);
    if (direct == 0x30u || direct == 0x31u || direct == 0x34u || direct == 0x35u)
    {
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        usage.delaysNextBranchRead = true;
        readVi(viS);
        readVi(viT);
        writeVi(viD);
        return usage;
    }
    if (direct == 0x32u)
    {
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        usage.delaysNextBranchRead = true;
        readVi(viS);
        writeVi(viT);
        return usage;
    }
    if (direct < 0x3Cu)
    {
        usage.reserved = true;
        return usage;
    }

    const uint8_t special = static_cast<uint8_t>((lower & 3u) | ((lower >> 4) & 0x7Cu));
    switch (special)
    {
    case 0x30:
    case 0x31:
        usage.pipeline = PipelineFmac;
        usage.latency = 4u;
        addVfRead(usage, vfS, special == 0x31u ? 0xFu : dest);
        addVfWrite(usage, vfT, dest);
        break;
    case 0x34:
    case 0x36:
        usage.pipeline = PipelineLsu;
        usage.latency = 4u;
        usage.viLatency = 1u;
        usage.delaysNextBranchRead = true;
        readVi(viS);
        writeVi(viS);
        addVfWrite(usage, vfT, dest);
        break;
    case 0x35:
    case 0x37:
        usage.pipeline = PipelineLsu;
        usage.latency = 1u;
        usage.delaysNextBranchRead = true;
        readVi(viT);
        writeVi(viT);
        addVfRead(usage, vfS, dest);
        break;
    case 0x38:
        usage.pipeline = PipelineFdiv;
        usage.latency = 7u;
        addVfRead(usage, vfS, laneForComponent((lower >> 21) & 3u));
        addVfRead(usage, vfT, laneForComponent((lower >> 23) & 3u));
        break;
    case 0x39:
        usage.pipeline = PipelineFdiv;
        usage.latency = 7u;
        addVfRead(usage, vfT, laneForComponent((lower >> 23) & 3u));
        break;
    case 0x3A:
        usage.pipeline = PipelineFdiv;
        usage.latency = 13u;
        addVfRead(usage, vfS, laneForComponent((lower >> 21) & 3u));
        addVfRead(usage, vfT, laneForComponent((lower >> 23) & 3u));
        break;
    case 0x3B:
        usage.pipeline = PipelineFdiv;
        usage.waitQ = true;
        break;
    case 0x3C:
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        usage.delaysNextBranchRead = true;
        addVfRead(usage, vfS, laneForComponent((lower >> 21) & 3u));
        writeVi(viT);
        break;
    case 0x3D:
        usage.pipeline = PipelineFmac;
        usage.latency = 4u;
        readVi(viS);
        addVfWrite(usage, vfT, dest);
        break;
    case 0x3E:
        usage.pipeline = PipelineLsu;
        usage.latency = 4u;
        readVi(viS);
        writeVi(viT);
        break;
    case 0x3F:
        usage.pipeline = PipelineLsu;
        usage.latency = 1u;
        readVi(viS);
        readVi(viT);
        break;
    case 0x40:
    case 0x41:
        usage.pipeline = PipelineFmac;
        usage.latency = 4u;
        addVfWrite(usage, vfT, dest);
        break;
    case 0x42:
    case 0x43:
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        addVfRead(usage, vfS, laneForComponent((lower >> 21) & 3u));
        break;
    case 0x64:
        if (m_unit == Unit::VU0)
        {
            usage.reserved = true;
            break;
        }
        usage.pipeline = PipelineFmac;
        usage.latency = 4u;
        addVfWrite(usage, vfT, dest);
        break;
    case 0x68:
    case 0x69:
        usage.pipeline = PipelineIalu;
        usage.latency = 1u;
        writeVi(viT);
        break;
    case 0x6C:
        if (m_unit == Unit::VU0)
        {
            usage.reserved = true;
            break;
        }
        usage.pipeline = PipelineXgkick;
        usage.latency = 2u;
        readVi(viS);
        break;
    case 0x70:
    case 0x71:
    case 0x72:
    case 0x73:
    case 0x74:
    case 0x75:
    case 0x76:
    case 0x78:
    case 0x79:
    case 0x7A:
    case 0x7C:
    case 0x7D:
    case 0x7E:
        if (m_unit == Unit::VU0)
        {
            usage.reserved = true;
            break;
        }
        usage.pipeline = PipelineEfu;
        switch (special)
        {
        case 0x70:
            usage.latency = 11u;
            break;
        case 0x71:
        case 0x72:
        case 0x79:
            usage.latency = 18u;
            break;
        case 0x73:
            usage.latency = 24u;
            break;
        case 0x74:
        case 0x75:
        case 0x7D:
            usage.latency = 54u;
            break;
        case 0x76:
        case 0x78:
        case 0x7A:
            usage.latency = 12u;
            break;
        case 0x7C:
            usage.latency = 29u;
            break;
        case 0x7E:
            usage.latency = 44u;
            break;
        default:
            break;
        }
        if (special >= 0x70u && special <= 0x73u)
            addVfRead(usage, vfS, 0xEu);
        else if (special == 0x74u)
            addVfRead(usage, vfS, 0xCu);
        else if (special == 0x75u)
            addVfRead(usage, vfS, 0xAu);
        else if (special == 0x76u)
            addVfRead(usage, vfS, 0xFu);
        else
            addVfRead(usage, vfS, laneForComponent((lower >> 21) & 3u));
        break;
    case 0x7B:
        if (m_unit == Unit::VU0)
        {
            usage.reserved = true;
            break;
        }
        usage.pipeline = PipelineEfu;
        usage.waitP = true;
        break;
    default:
        usage.reserved = true;
        break;
    }
    return usage;
}

VU1Interpreter::DecodedInstructionPair VU1Interpreter::decodeInstructionPair(const uint8_t *vuCode, uint32_t pc) const
{
    DecodedInstructionPair decoded;
    std::memcpy(&decoded.lower, vuCode + pc, sizeof(decoded.lower));
    std::memcpy(&decoded.upper, vuCode + pc + sizeof(decoded.lower), sizeof(decoded.upper));
    decoded.iBit = (decoded.upper & 0x80000000u) != 0u;
    decoded.eBit = (decoded.upper & 0x40000000u) != 0u;
    decoded.mBit = (decoded.upper & 0x20000000u) != 0u;
    decoded.dBit = (decoded.upper & 0x10000000u) != 0u;
    decoded.tBit = (decoded.upper & 0x08000000u) != 0u;
    decoded.upperUsage = decodeUpperUsage(decoded.upper);
    {   // 12.2771: NOP is specialOp 0x2F or 0x30 within the 0x3C-0x3F special group.
        const uint32_t uo = decoded.upper & 0x3Fu;
        const uint32_t sp = (decoded.upper & 3u) | ((decoded.upper >> 4) & 0x7Cu);
        decoded.upperNop = (uo >= 0x3Cu) && (sp == 0x2Fu || sp == 0x30u);
        // 12.2779: mirrors vu1gen.py PLAIN {0x28,0x2A,0x2C} + BCFAM {0x00,0x04,0x08,0x18}.
        const uint32_t fam = uo & ~3u;
        decoded.recompCovered = (uo < 0x3Cu) &&
            (uo == 0x28u || uo == 0x2Au || uo == 0x2Cu ||
             fam == 0x00u || fam == 0x04u || fam == 0x08u || fam == 0x18u);
    }
    if (!decoded.iBit)
        decoded.lowerUsage = decodeLowerUsage(decoded.lower);

    const uint8_t upperWriteReg = decoded.upperUsage.vfWrite.reg;
    if (upperWriteReg != 0u && (vfReadLanes(decoded.lowerUsage, upperWriteReg) != 0u || decoded.lowerUsage.vfWrite.reg == upperWriteReg))
    {
        decoded.upperVfShadowReg = upperWriteReg;
        // S12.1521: only treat the lower write as suppressed when the upper covers EVERY lane it
        // writes. A lower write on lanes the upper does not touch is a real, surviving write.
        if (decoded.lowerUsage.vfWrite.reg == upperWriteReg &&
            (decoded.lowerUsage.vfWrite.lanes & ~decoded.upperUsage.vfWrite.lanes) == 0u)
            decoded.suppressedLowerVf = upperWriteReg;
    }
    return decoded;
}

void VU1Interpreter::rebuildDecodedCodeCache(const uint8_t *vuCode, uint32_t codeSize,
                                             const PS2Memory *memory, uint64_t generation)
{
    // ===== PLAN 12.2621: DUMP EACH DISTINCT RESIDENT MICROPROGRAM, ONCE =====
    // A recompiler cannot be designed against an assumption about its input. 12.2571 says there are
    // three programs on disk; this reports how many are actually RESIDENT and executed, and writes
    // the bytes out so the opcode mix and loop structure can be read directly.
    if (g_vudump && vuCode != nullptr && codeSize > 0u)
    {
        uint64_t ph = 1469598103934665603ull;
        for (uint32_t i = 0; i < codeSize; ++i) { ph ^= vuCode[i]; ph *= 1099511628211ull; }
        static std::mutex s_dmx;
        static std::vector<uint64_t> s_seen;
        std::lock_guard<std::mutex> lk(s_dmx);
        if (std::find(s_seen.begin(), s_seen.end(), ph) == s_seen.end())
        {
            s_seen.push_back(ph);
            char nm[160];
            std::snprintf(nm, sizeof(nm), "vuprog_%02u_%016llX_%u.bin",
                          (unsigned)s_seen.size(), (unsigned long long)ph, (unsigned)codeSize);
            if (FILE *f = std::fopen(nm, "wb"))
            {
                std::fwrite(vuCode, 1u, codeSize, f);
                std::fclose(f);
            }
            std::fprintf(stderr, "\n[vudump] program #%u  hash=%016llX  bytes=%u  pairs=%u\n",
                         (unsigned)s_seen.size(), (unsigned long long)ph,
                         (unsigned)codeSize, (unsigned)(codeSize / 8u));
            std::fflush(stderr);
        }
    }
    const uint32_t pairCount = std::min<uint32_t>(codeSize / 8u, kMaxDecodedPairs);
    for (uint32_t i = 0; i < pairCount; ++i)
        m_decodedCodeCache[i] = decodeInstructionPair(vuCode, i * 8u);

    // ===== PLAN 12.2567: DOES THIS MICROPROGRAM EVER READ MAC OR STATUS? =====
    // Every FMAC arithmetic op is executed a SECOND time in double, once per destination lane
    // (calculateFmacExactResult), plus a second double multiply per lane for the sticky bits
    // (calculateFmacProductSticky), and the result of all of it feeds updateFmacFlags and nothing
    // else. The only readers of m_state.mac and m_state.status in the entire runtime are six
    // lower instructions -- FSEQ 0x14, FSAND 0x16, FSOR 0x17, FMEQ 0x18, FMAND 0x1A, FMOR 0x1B
    // (ps2_vu1_lower.cpp:443,457,465,473,481,489) -- and VU1Interpreter is instantiated for VU1
    // only, so nothing outside this file observes them either.
    //
    // If the resident program contains none of those six, the entire flag machinery is dead code
    // for that program. The scan is O(pairs) once per MPG upload and zero per pair.
    //
    // Two conservative guards: a pair whose I-bit is set carries an IMMEDIATE in the lower word,
    // not an instruction, so it is skipped -- an immediate can trivially alias opHi 0x1A. And a
    // program longer than the cache is assumed to read flags, because the tail was never scanned.
    //
    // 12.2567a: that guard was written `>=` and fired on the FIRST run: VU1 micro memory is 16 KB
    // and kMaxDecodedPairs is 2048 = 16384/8, so the cache covers the WHOLE address space and
    // pairCount is 2048 for every upload. `[vuflag] pairs=2048 readsMacOrStatus=1 fastPath=0` --
    // the optimisation could never engage. There is no tail to be conservative about; the correct
    // comparison is against the true pair count, not the clamped one.
    // 12.2567b: COUNT the readers rather than stopping at the first one. A whole-program gate is
    // all-or-nothing, and it measured nothing (12.2567) because the resident renderer does read
    // flags somewhere. What matters for a per-instruction gate is HOW MANY readers there are: if a
    // 512-pair program contains two, then all but a handful of FMAC ops write flags nobody reads,
    // and the win is recoverable by marking only the ops that are the last flag-writer reaching a
    // reader. This line is the datum that decides whether that is worth building.
    m_programReadsFlags = ((codeSize / 8u) > kMaxDecodedPairs);
    m_programReadsStatus = m_programReadsFlags;   // 12.2571: conservative if the scan was skipped
    uint32_t nReaders = 0u, nFmac = 0u, nStatus = 0u;
    for (uint32_t i = 0; i < pairCount; ++i)
    {
        const DecodedInstructionPair &d = m_decodedCodeCache[i];
        if ((d.upper & 0x3Fu) != 0x2Fu)      // 0x2F is the NOP-ish upper; anything else may FMAC
            ++nFmac;
        if (d.iBit)
            continue;
        const uint32_t opHi = (d.lower >> 25) & 0x7Fu;
        if (opHi == 0x14u || opHi == 0x16u || opHi == 0x17u
            || opHi == 0x18u || opHi == 0x1Au || opHi == 0x1Bu)
        {
            ++nReaders;
            m_programReadsFlags = true;
            // 12.2571: FSEQ/FSAND/FSOR read STATUS; FMEQ/FMAND/FMOR read MAC. Only the STATUS
            // readers can observe the product sticky bits.
            if (opHi == 0x14u || opHi == 0x16u || opHi == 0x17u)
            {
                ++nStatus;
                m_programReadsStatus = true;
            }
        }
    }
    static const bool s_told = std::getenv("PS2X_TRACE") != nullptr;
    if (s_told) std::fprintf(stderr,
                 "[vuflag] unit=%s pairs=%u macReaders=%u statusReaders=%u"
                 " readsMacOrStatus=%d skipSticky=%d%c",
                 m_unit == Unit::VU1 ? "VU1" : "VU0",
                 pairCount, nReaders - nStatus, nStatus, m_programReadsFlags ? 1 : 0,
                 skipStickyHere() ? 1 : 0, 10);
    if (g_vuflaggate != 0)   // 12.3034: build the reachability set for this program
    {
        const unsigned u = (m_unit == Unit::VU1) ? 1u : 0u;
        const unsigned long long ph = g_curProgHashU[u];   // 12.3034c/d
        if (ph != 0ull)
            for (unsigned k = 0; k < g_nFlagSets; ++k)
                if (g_flagSets[k].hash == ph)
                {   std::memcpy(g_flagLive[u], g_flagSets[k].live, sizeof(g_flagLive[u]));
                    g_flagLiveValid[u] = true; g_flagLiveHash[u] = ph;
                    ++g_flagSetHit;
                    goto flagGateDone; }
        ++g_flagSetMiss;
        g_flagLiveHash[u] = ph;
        static bool s_reader[2048];
        const uint32_t nP = pairCount < 2048u ? pairCount : 2048u;
        for (uint32_t i = 0; i < 2048u; ++i) { s_reader[i] = false; g_flagLive[u][i] = false; }
        for (uint32_t i = 0; i < nP; ++i)
        {
            const DecodedInstructionPair &d = m_decodedCodeCache[i];
            if (d.iBit) continue;
            const uint32_t o = (d.lower >> 25) & 0x7Fu;
            if (o == 0x14u || o == 0x16u || o == 0x17u ||
                o == 0x18u || o == 0x1Au || o == 0x1Bu) s_reader[i] = true;
        }
        // 12.3034b: the budget is counted in FLAG-WRITERS, not pairs. kMaxFlagEntries = 8,
        // so at most 8 entries are in flight and a reader can observe at most 8 writers back;
        // a pair-distance window is a proxy for that with a density assumption baked in (the
        // image is 30.5% FMAC, so 16 pairs is only ~5 writers -- the proxy was UNSOUND).
        static bool wr[2048];
        for (uint32_t i = 0; i < nP; ++i)
        {   const DecodedInstructionPair &d = m_decodedCodeCache[i];
            const uint32_t uo = d.upper & 0x3Fu;
            const uint32_t sp = (d.upper & 3u) | ((d.upper >> 4) & 0x7Cu);
            wr[i] = !(uo >= 0x3Cu && (sp == 0x2Fu || sp == 0x30u));   // non-NOP upper = FMAC
        }
        const int B = (g_vuflagk > 0 && g_vuflagk <= 32) ? g_vuflagk : 8;   // writers of slack
        static bool R[33][2048];
        for (int b = 0; b <= B; ++b)
            for (uint32_t i = 0; i < nP; ++i) R[b][i] = s_reader[i];
        for (int pass = 0; pass < 64; ++pass)
        {   bool changed = false;
            for (int b = 0; b <= B; ++b)
                for (uint32_t i = 0; i < nP; ++i)
                {   if (R[b][i]) continue;
                    const int nb = b - (wr[i] ? 1 : 0);
                    if (nb < 0) continue;
                    bool v = false;
                    if (i + 1u < nP && R[nb][i + 1u]) v = true;
                    if (!v)
                    {   const DecodedInstructionPair &d = m_decodedCodeCache[i];
                        if (!d.iBit)
                        {   const uint32_t o = (d.lower >> 25) & 0x7Fu;
                            if (o == 0x20u || o == 0x21u || o == 0x24u || o == 0x25u ||
                                o == 0x28u || o == 0x29u || o == 0x2Cu || o == 0x2Du ||
                                o == 0x2Eu || o == 0x2Fu)
                            {   int32_t imm = (int32_t)(d.lower & 0x7FFu);
                                if (imm & 0x400) imm -= 0x800;
                                const int32_t t = (int32_t)i + 1 + imm;
                                if (t >= 0 && (uint32_t)t < nP && R[nb][(uint32_t)t]) v = true; } } }
                    if (v) { R[b][i] = true; changed = true; }
                }
            if (!changed) break;
        }
        for (uint32_t i = 0; i < nP; ++i) g_flagLive[u][i] = R[B][i];
        unsigned nLive = 0u;
        for (uint32_t i = 0; i < nP; ++i) if (g_flagLive[u][i]) ++nLive;
        g_flagLiveValid[u] = true;
        if (ph != 0ull && g_nFlagSets < 8u)   // 12.3034d: publish into the table
        {   g_flagSets[g_nFlagSets].hash = ph;
            std::memcpy(g_flagSets[g_nFlagSets].live, g_flagLive[u],
                        sizeof(g_flagSets[g_nFlagSets].live));
            ++g_nFlagSets; }
        std::fprintf(stderr, "[vuflaggate] unit=%s writerBudget=%d pairs=%u flag-LIVE=%u (%.1f%%)"
                             " -> gate can skip %.1f%% of flag derivations%c",
                     m_unit == Unit::VU1 ? "VU1" : "VU0", B, nP, nLive,
                     nP ? 100.0 * (double)nLive / (double)nP : 0.0,
                     nP ? 100.0 * (double)(nP - nLive) / (double)nP : 0.0, 10);
    }
    flagGateDone:;   // 12.3034c
    (void)nFmac;
    std::fflush(stderr);

    // 12.2781: the decode cache is streamed one entry per instruction. If it exceeds L1 the
    // interpreter pays a miss per op, which would explain a diffuse cost no compute-side change
    // has touched (12.2780).
    {
        static bool s_once = false;
        if (!s_once)
        {
            s_once = true;
            std::fprintf(stderr,
                "[vusize] DecodedInstructionPair=%u B  InstructionUsage=%u B  decodeCache=%u KB"
                "  vfReady=%u B  vfLatestWrite=%u B  interpreter=%u KB%c",
                (unsigned)sizeof(DecodedInstructionPair), (unsigned)sizeof(InstructionUsage),
                (unsigned)(sizeof(m_decodedCodeCache) / 1024u),
                (unsigned)sizeof(m_vfReady), (unsigned)sizeof(m_vfLatestWrite),
                (unsigned)(sizeof(*this) / 1024u), 10);
            std::fflush(stderr);
        }
    }
    m_cachedVuCode = vuCode;
    m_cachedMemory = memory;
    m_cachedCodeSize = codeSize;
    m_cachedCodeGeneration = generation;
    m_decodedCodeCacheValid = true;

    // S12.1997: IDENTIFY THE RESIDENT MICROPROGRAM BY CONTENT, NOT BY GENERATION.
    // Memory records that "generation" is only an upload counter and that gens 10/730/1192 are
    // byte-identical, so the gen-gated probes elsewhere in this file may select the wrong program.
    // What matters is whether the resident renderer does frustum CLIP: vu1_38b0b3b0df36.bin has
    // ZERO CLIP instructions while vu1_6aa6412e7d96.bin has 13. A CLIP-less program rejects
    // nothing outside the frustum (backface cull only), consistent with the measured
    // meanSpan=1093 px on a 640 px screen. [clipin] printed nothing all run, so CLIP never
    // executed -- this reports WHICH program that was, by FNV-1a hash, and counts CLIP/XGKICK so
    // the identification does not depend on the hash matching a cached file.
    // 12.3208: THE TRACE PATH'S IDENTITY, DECOUPLED FROM THE INSTRUMENT. 12.3207 found
    // g_traceProgOk set only inside the g_vuvurate block below, so with PS2X_VURATE unset
    // (which is what ships) inWin was false for every pair and the whole windowed fast path
    // never ran. The hash cannot be recomputed per mscal -- ~214/present over codeSize bytes --
    // so memoise it against the VIF micromem generation, which only moves on an MPG upload.
    // 12.3209: BOTH UNITS. 12.3208 published g_curProgHashU[1] only, and the VU0 flag-gate
    // analysis cache is keyed on g_curProgHashU[0] -- so without PS2X_VURATE it rebuilt 632
    // times instead of 8. rebuildDecodedCodeCache already RECEIVES a per-unit `generation`,
    // so no new counter is needed (12.3208's g_vu1MicroGen duplicated markVU1CodeModified).
    if (vuCode != nullptr && codeSize >= 8u)
    {
        const unsigned ui = (m_unit == Unit::VU1) ? 1u : 0u;
        static uint64_t s_pgGen[2]  = {~0ull, ~0ull};
        static const uint8_t *s_pgCode[2] = {nullptr, nullptr};
        static uint32_t s_pgSize[2] = {0u, 0u};
        static uint64_t s_pgHash[2] = {0ull, 0ull};
        if (generation != s_pgGen[ui] || vuCode != s_pgCode[ui] || codeSize != s_pgSize[ui])
        {
            s_pgGen[ui] = generation; s_pgCode[ui] = vuCode; s_pgSize[ui] = codeSize;
            uint64_t ph = 1469598103934665603ull;
            for (uint32_t i = 0; i < codeSize; ++i)
            { ph ^= (uint64_t)vuCode[i]; ph *= 1099511628211ull; }
            s_pgHash[ui] = ph;
            ++g_pgHashes;
        }
        {   extern bool g_vu0KeyStale;
            g_curProgHashU[ui] = (ui == 0u && g_vu0KeyStale) ? 0ull : s_pgHash[ui]; }
        if (ui == 1u) g_traceProgOk = (s_pgHash[1] == 0x4447590A03F58E1Aull);   // 12.3138
        ++g_pgQueries;
    }
    if (g_vuvurate && vuCode != nullptr && codeSize >= 8u)
    {
        uint64_t hh = 1469598103934665603ull;
        for (uint32_t i = 0; i < codeSize; ++i)
        { hh ^= (uint64_t)vuCode[i]; hh *= 1099511628211ull; }
        g_curProgHash = hh;
        g_curProgHashU[(m_unit == Unit::VU1) ? 1 : 0] = hh;   // 12.3019
        if (m_unit == Unit::VU1)
            g_traceProgOk = (hh == 0x4447590A03F58E1Aull);   // 12.3138
        {   // 12.3018: the full-micromem identity. VU1 micromem is 16 KB, VU0's is 4 KB,
            // and vuCode is the micromem BASE (getDecodedPairRef compares it to
            // memory->getVU1Code()), so the whole image is addressable here.
            const uint32_t full = (m_unit == Unit::VU1) ? 16384u : 4096u;
            uint64_t hf = 1469598103934665603ull;
            for (uint32_t i = 0; i < full; ++i)
            { hf ^= (uint64_t)vuCode[i]; hf *= 1099511628211ull; }
            g_curProgFull = hf;
        }
        {   // 12.3017: the hash covers codeSize bytes -- report it, because a hash over a
            // 4 KB prefix cannot distinguish two 16 KB images that share that prefix.
            static unsigned long long s_last = 0ull;
            if (hh != s_last)
            { s_last = hh;
              std::fprintf(stderr, "[vuchk] %s partial 0x%016llX over codeSize=%u |"
                                   " FULL 0x%016llX%s%c",
                           (m_unit == Unit::VU1) ? "VU1" : "VU0", hh, codeSize, g_curProgFull,
                           (codeSize == ((m_unit == Unit::VU1) ? 16384u : 4096u))
                               ? "" : "   <- PARTIAL IDENTITY", 10); }
        }
        {   // 12.2885: PS2X_VUCODEDIR=<dir> writes vu1_<hash>.bin once per distinct resident
            // program. Content-addressed, so a re-upload of the same code writes nothing.
            static const char *s_dir = std::getenv("PS2X_VUCODEDIR");
            if (s_dir != nullptr && vuCode != nullptr)
            {
                static unsigned long long s_seen[16] = {};
                static unsigned s_nSeen = 0u;
                // 12.3018: key the dedup and the FILENAME on the full identity. Keying on
                // the partial hash meant the first image to present a given 4 KB prefix won
                // and every later, DIFFERENT image was silently dropped (12.3017).
                const unsigned long long key = g_curProgFull;
                bool fresh = true;
                for (unsigned k = 0; k < s_nSeen; ++k) if (s_seen[k] == key) { fresh = false; break; }
                if (fresh && s_nSeen < 16u)
                {
                    s_seen[s_nSeen++] = key;
                    char path[512];
                    std::snprintf(path, sizeof(path), "%s/vu1full_%016llx.bin", s_dir, key);
                    // 12.3004: dump the WHOLE micromem, not `codeSize`. 12.3003 found the
                    // hash site sees codeSize=4096 for a program that executes with
                    // m_cachedCodeSize=16384 and reaches pc 0x2F40 -- so the old dump was a
                    // quarter of the program and every structural finding from it was of a prefix.
                    const uint32_t dumpSz = 16384u;
                    if (std::FILE *f = std::fopen(path, "wb"))
                    { std::fwrite(vuCode, 1, dumpSz, f); std::fclose(f); }
                    std::fprintf(stderr, "[vucode] wrote %s (%u bytes, full identity;"
                                         " partial hash was 0x%016llX over %u)%c",
                                 path, dumpSz, hh, codeSize, 10);
                }
            }
        }
    }
    {
        if (g_vuvp && vuCode != nullptr && codeSize >= 8u)
        {
            uint64_t h = 1469598103934665603ull;
            for (uint32_t i = 0; i < codeSize; ++i)
            { h ^= (uint64_t)vuCode[i]; h *= 1099511628211ull; }
            uint32_t nClip = 0u, nFtoi = 0u;
            static uint32_t s_clipPc[8] = {};
            for (uint32_t a = 0; a + 8u <= codeSize; a += 8u)
            {
                uint32_t lo = 0u, up = 0u;
                std::memcpy(&lo, vuCode + a, 4u);
                std::memcpy(&up, vuCode + a + 4u, 4u);
                // S12.1999: CORRECTED DECODE. The UPPER opcode is (i & 0x3F); (i >> 25) & 0x7F is
                // the LOWER field, and using it made every count zero (vu1_dis.py:56 vs :98).
                // Verified on the known FTOI4 at 0x0A28 (word 0x01D3917D): 0x7D & 0x3F = 0x3D is
                // in range, ext = (0x7D & 3) | ((0x01D3917D >> 4) & 0x7C) = 0x15 = FTOI4.
                const uint32_t opU = up & 0x3Fu;
                if (opU >= 0x3Cu && opU <= 0x3Fu)
                {
                    const uint32_t ext = (up & 3u) | ((up >> 4) & 0x7Cu);
                    if (ext == 0x1Fu)
                    {
                        // S12.2000: record WHERE the CLIP instructions are. [clipin] proves none of
                        // them execute, so the question is reachability -- and the cheapest test is
                        // to compare these PCs against the furthest PC the program actually reaches.
                        if (nClip < 8u) s_clipPc[nClip] = a;
                        ++nClip;
                    }
                    if ((ext & ~3u) == 0x14u) ++nFtoi;      // FTOI0/4/12/15
                }
                // S12.1999: XGKICK COUNTING REMOVED RATHER THAN SHIPPED WRONG.
                // A real XGKICK lower word is 0x80000EFC, and (0x80000EFC >> 25) & 0x7F = 0x40,
                // which is outside the 0x3C-0x3F special range this decode assumes -- so both my
                // first attempt (primary 0x38 = DIV) and my second (lower-special ext 0x6C) count
                // zero. A zero that looks like a finding is worse than no field at all, so the
                // count is dropped until the lower decode is verified. CLIP is the question here
                // and it IS verified: this logic reproduces vu1_dis's CLIP=13 for
                // vu1_6aa6412e7d96.bin and CLIP=0 for vu1_38b0b3b0df36.bin.
                (void)lo;
            }
            static uint64_t s_lastHash = 0ull;
            if (h != s_lastHash)
            {
                s_lastHash = h;
                std::fprintf(stderr,
                             "[vuprog] RESIDENT hash=0x%016llX size=%u gen=%llu | CLIP=%u"
                             " FTOI=%u  %s%c",
                             (unsigned long long)h, codeSize,
                             (unsigned long long)generation, nClip, nFtoi,
                             (nClip == 0u) ? "<== NO FRUSTUM CLIP" : "(clips)", 10);
                if (nClip != 0u)
                {
                    std::fprintf(stderr, "[vuprog]   CLIP at PCs:");
                    for (uint32_t z = 0u; z < nClip && z < 8u; ++z)
                        std::fprintf(stderr, " 0x%04X", s_clipPc[z]);
                    std::fprintf(stderr, "  | maxPcReached=0x%04X%c",
                                 g_vu1MaxPcReached.load(std::memory_order_relaxed), 10);
                }
                std::fflush(stderr);
            }
        }
    }
}

const VU1Interpreter::DecodedInstructionPair &VU1Interpreter::getDecodedPairRef(
    const uint8_t *vuCode, uint32_t codeSize, PS2Memory *memory, uint32_t pc)
{
    const bool trackedVu1Code = memory != nullptr &&
                                ((m_unit == Unit::VU1 && vuCode == memory->getVU1Code()) ||
                                 (m_unit == Unit::VU0 && vuCode == memory->getVU0Code()));
    if (trackedVu1Code)
    {
        const uint64_t generation = m_unit == Unit::VU1 ? memory->getVU1CodeGeneration()
                                                        : memory->getVU0CodeGeneration();
        if (!m_decodedCodeCacheValid || m_cachedVuCode != vuCode || m_cachedMemory != memory ||
            m_cachedCodeSize != codeSize || m_cachedCodeGeneration != generation)
        {
            rebuildDecodedCodeCache(vuCode, codeSize, memory, generation);
        }
        const uint32_t pairIndex = pc / 8u;
        if (pairIndex < kMaxDecodedPairs)
            return m_decodedCodeCache[pairIndex];
    }
    m_scratchPair = decodeInstructionPair(vuCode, pc);
    return m_scratchPair;
}

VU1Interpreter::DecodedInstructionPair VU1Interpreter::getDecodedInstructionPairForPc(
    const uint8_t *vuCode, uint32_t codeSize, PS2Memory *memory, uint32_t pc)
{
    if ((pc & 7u) != 0u)
        return decodeInstructionPair(vuCode, pc);

    const bool trackedVu1Code = memory != nullptr &&
                                ((m_unit == Unit::VU1 && vuCode == memory->getVU1Code()) ||
                                 (m_unit == Unit::VU0 && vuCode == memory->getVU0Code()));
    if (!trackedVu1Code)
        return decodeInstructionPair(vuCode, pc);

    const uint64_t generation = m_unit == Unit::VU1 ? memory->getVU1CodeGeneration() : memory->getVU0CodeGeneration();
    if (!m_decodedCodeCacheValid ||
        m_cachedVuCode != vuCode ||
        m_cachedMemory != memory ||
        m_cachedCodeSize != codeSize ||
        m_cachedCodeGeneration != generation)
    {
        rebuildDecodedCodeCache(vuCode, codeSize, memory, generation);
    }
    const uint32_t pairIndex = pc / 8u;
    if (pairIndex >= kMaxDecodedPairs)
        return decodeInstructionPair(vuCode, pc);
    return m_decodedCodeCache[pairIndex];
}

// ===== PLAN 12.2639: WINDOWED OPCODE CENSUS =====
// 12.2638: 12.2621's ranking covered 600 presents INCLUDING boot and the logo, and MOVE turned out
// to be 7.6% of field lower ops rather than 28.5%. A recompiler priority list must come from the
// FIELD. This prints and then RESETS, so each report covers exactly the last 100 presents.
void ps2xDumpVuOccupancy()
{
    if (!g_vuocc || g_occN == 0ull) return;
    if (g_vuocc)   // 12.2882
        std::fprintf(stderr,
            "\n[vubudget] run() exits on budget exhaustion: %llu of %llu invocations (%.4f%%)\n",
            g_budgetHit, g_runEnds,
            g_runEnds ? 100.0 * (double)g_budgetHit / (double)g_runEnds : 0.0);
    if (g_scanCalls != 0ull)   // 12.2871
        std::fprintf(stderr,
            "\n[vuscan] past-watermark commits=%llu  slots visited=%llu  live=%llu"
            "  -> %.2f live per call, %.1f%% of visits are empty slots\n",
            g_scanCalls, g_scanSlots, g_scanLive,
            (double)g_scanLive / (double)g_scanCalls,
            100.0 * (1.0 - (double)g_scanLive / (double)(g_scanSlots ? g_scanSlots : 1ull)));
    if (g_scanSlots != 0ull)
        std::fprintf(stderr, "[vuscan] the vf pipeline alone is %llu of those visits (%.1f%%)\n",
                     g_scanVf, 100.0 * (double)g_scanVf / (double)g_scanSlots);
    std::fprintf(stderr, "\n[vuocc] commits=%llu  empty: flag=%.1f%% store=%.1f%% vi=%.1f%% acc=%.1f%% vf=%.1f%%\n",
                 g_occN,
                 100.0 * (double)g_occEmpty[0] / (double)g_occN,
                 100.0 * (double)g_occEmpty[1] / (double)g_occN,
                 100.0 * (double)g_occEmpty[2] / (double)g_occN,
                 100.0 * (double)g_occEmpty[3] / (double)g_occN,
                 100.0 * (double)g_occEmpty[4] / (double)g_occN);
    g_occN = 0ull;
    for (int i = 0; i < 4; ++i) g_occEmpty[i] = 0ull;
    std::fflush(stderr);
}

void ps2xDumpVuCensus()
{
    if (!g_vucensus) return;
    const unsigned long long pairs = g_cPairs.exchange(0ull, std::memory_order_relaxed);
    if (pairs == 0ull) return;
    std::fprintf(stderr, "\n[vufield] pairs=%llu ibit=%llu\n", pairs,
                 (unsigned long long)g_cIbit.exchange(0ull, std::memory_order_relaxed));
    std::fprintf(stderr, "  upper:");
    for (int i = 0; i < 64; ++i)
    {
        const unsigned long long v = g_cUpper[i].exchange(0ull, std::memory_order_relaxed);
        if (v * 200ull >= pairs) std::fprintf(stderr, "  U%02X=%.1f%%", i, 100.0 * (double)v / (double)pairs);
    }
    std::fprintf(stderr, "\n  upperExt:");
    for (int i = 0; i < 2048; ++i)
    {
        const unsigned long long v = g_cUpperExt[i].exchange(0ull, std::memory_order_relaxed);
        if (v * 200ull >= pairs) std::fprintf(stderr, "  X%03X=%.1f%%", i, 100.0 * (double)v / (double)pairs);
    }
    std::fprintf(stderr, "\n  lower:");
    for (int i = 0; i < 128; ++i)
    {
        const unsigned long long v = g_cLower[i].exchange(0ull, std::memory_order_relaxed);
        if (v * 200ull >= pairs) std::fprintf(stderr, "  L%02X=%.1f%%", i, 100.0 * (double)v / (double)pairs);
    }
    std::fprintf(stderr, "\n  lowerExt:");
    for (int i = 0; i < 2048; ++i)
    {
        const unsigned long long v = g_cLowerExt[i].exchange(0ull, std::memory_order_relaxed);
        if (v * 200ull >= pairs) std::fprintf(stderr, "  E%03X=%.1f%%", i, 100.0 * (double)v / (double)pairs);
    }
    std::fprintf(stderr, "\n");
    std::fflush(stderr);
}

void VU1Interpreter::reportReservedInstruction(bool upper, uint32_t instruction)
{
    // S12.1512: SPLIT THE SENTINELS. This one function reports SIX different events -- a genuine
    // decoder gap and five silent pipeline-overflow drops (clip 0xFFFFFFFD, store 0xFFFFFFFC,
    // EFU 0xFFFFFFF9, ...) -- and the ~78,000/run figure conflates all of them.
    {
        if (instruction >= 0xFFFFFFF0u) g_vuSentinel[instruction & 0xFu].fetch_add(1ull, std::memory_order_relaxed);
        else                            g_vuRealDecode.fetch_add(1ull, std::memory_order_relaxed);
        static std::atomic<unsigned long long> s_tot{0ull};
        const unsigned long long t = s_tot.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        if (t <= 3ull || (t % 20000ull) == 0ull)
        {
            std::fprintf(stderr,
                         "\n[vudrop] reports=%llu | **storeOk=%llu storeDROP=%llu** | realDecodeFail=%llu"
                         " | sentinels: store=%llu clip=%llu efu=%llu others=%llu\n",
                         t,
                         g_vuStoreOk.load(std::memory_order_relaxed),
                         g_vuStoreDrop.load(std::memory_order_relaxed),
                         g_vuRealDecode.load(std::memory_order_relaxed),
                         g_vuSentinel[0xCu].load(std::memory_order_relaxed),
                         g_vuSentinel[0xDu].load(std::memory_order_relaxed),
                         g_vuSentinel[0x9u].load(std::memory_order_relaxed),
                         g_vuSentinel[0x5u].load(std::memory_order_relaxed) +
                         g_vuSentinel[0x6u].load(std::memory_order_relaxed) +
                         g_vuSentinel[0x7u].load(std::memory_order_relaxed) +
                         g_vuSentinel[0x8u].load(std::memory_order_relaxed) +
                         g_vuSentinel[0xAu].load(std::memory_order_relaxed) +
                         g_vuSentinel[0xBu].load(std::memory_order_relaxed) +
                         g_vuSentinel[0xEu].load(std::memory_order_relaxed) +
                         g_vuSentinel[0xFu].load(std::memory_order_relaxed));
            std::fflush(stderr);
        }
    }
    // Â§12.1147a: DUMP THE RAW WORD PAIR, because this message is only the DECODER'S OPINION.
    //
    // VU1 code memory is memset to 0 at allocation (ps2_memory.cpp:378-380), so an all-ones
    // instruction was WRITTEN, not left stale -- which means "the upload is missing" and "the
    // decoder is incomplete" both produce this identical line. They are separated by the actual
    // bytes at pc:
    //     0xFFFFFFFF-class pair  -> something really wrote garbage into VU1 code space
    //     plausible microcode    -> THIS DECODER is the defect, and the upload story is a red
    //                               herring (rule dccxviii -- confirm the datum, not the verdict)
    // Sampled, because this fires ~78,000 times per run and an unbounded dump would bury the log.
    {
        static const bool s_dump = [] {
            const char *e = std::getenv("PS2X_VUDUMP");
            return e != nullptr && e[0] != '0';
        }();
        if (s_dump && m_cachedVuCode != nullptr)
        {
            static std::atomic<uint32_t> s_n{0u};
            const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
            if (k <= 6u || (k % 5000u) == 0u)
            {
                const uint32_t base = m_state.pc & ~7u;
                uint32_t lo = 0u, hi = 0u;
                uint32_t nonZero = 0u, allOnes = 0u;
                if (base + 8u <= m_cachedCodeSize)
                {
                    std::memcpy(&lo, m_cachedVuCode + base, 4u);
                    std::memcpy(&hi, m_cachedVuCode + base + 4u, 4u);
                }
                // Census the whole buffer once per sample: how much of VU1 code space is
                // zero (never written), plausible, or all-ones (written garbage)?
                for (uint32_t o = 0u; o + 4u <= m_cachedCodeSize; o += 4u)
                {
                    uint32_t w = 0u;
                    std::memcpy(&w, m_cachedVuCode + o, 4u);
                    if (w != 0u) ++nonZero;
                    if ((w & 0xFFFFFFF0u) == 0xFFFFFFF0u) ++allOnes;
                }
                std::fprintf(stderr,
                             "\n[vudump] k=%u pc=0x%X %s raw=[lo=0x%08X hi=0x%08X] codeSize=%u"
                             " words: nonZero=%u allOnes=%u\n",
                             k, m_state.pc, upper ? "UPPER" : "LOWER", lo, hi,
                             m_cachedCodeSize, nonZero, allOnes);
            }
        }
    }
    RUNTIME_ERROR(
        "[VU" << (m_unit == Unit::VU1 ? "1" : "0")
              << " reserved " << (upper ? "upper" : "lower")
              << "] cycle=" << m_cycle
              << " pc=0x" << std::hex << m_state.pc
              << " instruction=0x" << instruction
              << std::dec << '\n');
    m_stopRequested = true;
}

void VU1Interpreter::execute(uint8_t *vuCode, uint32_t codeSize,
                             uint8_t *vuData, uint32_t dataSize,
                             GS &gs, PS2Memory *memory,
                             uint32_t startPC, uint32_t top, uint32_t itop,
                             uint32_t maxCycles)
{
    m_state.pc = startPC & microAddressMask();
    m_state.ebit = false;
    m_state.haltAfterDelaySlot = false;
    m_state.stoppedByD = false;
    m_state.stoppedByT = false;
    m_state.top = top;
    m_state.itop = itop;
    m_state.branchPending = false;
    m_state.branchTarget = 0;
    m_state.branchDelay = 0;
    m_state.vf[0][0] = 0.0f;
    m_state.vf[0][1] = 0.0f;
    m_state.vf[0][2] = 0.0f;
    m_state.vf[0][3] = 1.0f;
    if (m_unit == Unit::VU1 && memory != nullptr && vuCode == memory->getVU1Code())
    {
        m_xgkick.active = false;
        if (runNative(vuData, memory)) return;                  // needs no scheduler: skips clearing its tables
    }
    resetScheduler();
    run(vuCode, codeSize, vuData, dataSize, gs, memory, maxCycles);
}

void VU1Interpreter::resume(uint8_t *vuCode, uint32_t codeSize,
                            uint8_t *vuData, uint32_t dataSize,
                            GS &gs, PS2Memory *memory,
                            uint32_t top, uint32_t itop, uint32_t maxCycles)
{
    m_state.top = top;
    m_state.itop = itop;
    m_state.stoppedByD = false;
    m_state.stoppedByT = false;
    run(vuCode, codeSize, vuData, dataSize, gs, memory, maxCycles);
}

// ===== PLAN 12.2620: SNAPSHOT / RESTORE / CONTENT HASH =====
void VU1Interpreter::captureExec(ExecSnapshot &s) const
{
    s.state = m_state;
    s.flagPipeline = m_flagPipeline;   s.fdiv = m_fdiv;   s.efu = m_efu;
    s.flagHead = m_flagHead; s.flagTail = m_flagTail;
    s.storePipeline = m_storePipeline; s.vfWritePipeline = m_vfWritePipeline;
    s.viWritePipeline = m_viWritePipeline; s.accWritePipeline = m_accWritePipeline;
    s.xgkick = m_xgkick;
    s.vfReady = m_vfReady; s.viReady = m_viReady; s.accReady = m_accReady;
    s.vfLatestWrite = m_vfLatestWrite; s.viLatestWrite = m_viLatestWrite;
    s.accLatestWrite = m_accLatestWrite;
    s.cycle = m_cycle; s.nextWriteSequence = m_nextWriteSequence;
    s.efuResourceReady = m_efuResourceReady; s.workingClip = m_workingClip;
    s.currentUpperInstruction = m_currentUpperInstruction;
    s.viBranchBackupValue = m_viBranchBackupValue;
    s.viBranchBackupReg = m_viBranchBackupReg;
    s.viBranchBackupValid = m_viBranchBackupValid;
    s.stopRequested = m_stopRequested;
    s.pendingHaltD = m_pendingHaltD; s.pendingHaltT = m_pendingHaltT;
    s.vuData.assign(m_activeVuData, m_activeVuData + (m_activeVuData ? m_activeVuDataSize : 0u));
}

void VU1Interpreter::restoreExec(const ExecSnapshot &s)
{
    m_state = s.state;
    m_flagPipeline = s.flagPipeline;   m_fdiv = s.fdiv;   m_efu = s.efu;
    m_flagHead = s.flagHead; m_flagTail = s.flagTail;
    m_commitDirty = true;   // 12.2696: never inherit a "clean" claim across a snapshot restore
    m_storePipeline = s.storePipeline; m_vfWritePipeline = s.vfWritePipeline;
    m_vfMask = 0u;   // 12.2871: rebuild the mask from the restored array, never carry it across
    for (size_t i = 0; i < m_vfWritePipeline.size(); ++i)
        if (m_vfWritePipeline[i].valid) m_vfMask |= (uint16_t)(1u << i);
    m_viWritePipeline = s.viWritePipeline; m_accWritePipeline = s.accWritePipeline;
    m_xgkick = s.xgkick;
    m_vfReady = s.vfReady; m_viReady = s.viReady; m_accReady = s.accReady;
    m_vfLatestWrite = s.vfLatestWrite; m_viLatestWrite = s.viLatestWrite;
    m_accLatestWrite = s.accLatestWrite;
    m_cycle = s.cycle; m_nextWriteSequence = s.nextWriteSequence;
    m_efuResourceReady = s.efuResourceReady; m_workingClip = s.workingClip;
    m_currentUpperInstruction = s.currentUpperInstruction;
    {   // 12.2640: keep the cached FMAC decode in sync with the restored instruction, or the shadow
        // arm computes exact results for whatever instruction ran last before the restore.
        const uint32_t _u = s.currentUpperInstruction;
        const uint8_t _op = (uint8_t)(_u & 0x3Fu);
        m_fmacOp = _op;
        m_fmacSpecial = _op >= 0x3Cu ? (uint8_t)((_u & 3u) | ((_u >> 4) & 0x7Cu)) : (uint8_t)0xFFu;
        m_fmacFs = (uint8_t)((_u >> 11) & 0x1Fu);
        m_fmacFt = (uint8_t)((_u >> 16) & 0x1Fu);
    }
    m_viBranchBackupValue = s.viBranchBackupValue;
    m_viBranchBackupReg = s.viBranchBackupReg;
    m_viBranchBackupValid = s.viBranchBackupValid;
    m_stopRequested = s.stopRequested;
    m_pendingHaltD = s.pendingHaltD; m_pendingHaltT = s.pendingHaltT;
    if (m_activeVuData && s.vuData.size() == (size_t)m_activeVuDataSize)
        std::memcpy(m_activeVuData, s.vuData.data(), s.vuData.size());
}

// Field-by-field, never a memcpy of the struct: VU1State has padding, and hashing padding makes
// the "hash" depend on bytes no instruction ever wrote. Floats are hashed as BIT PATTERNS -- -0.0
// and 0.0 are different results on this machine, and NaN payloads carry VU flag information.
// m_cycle is deliberately EXCLUDED: a recompiler need not be cycle-exact to be correct, and folding
// it in would make every comparison fail for a reason the harness is not asking about.
uint64_t VU1Interpreter::hashObservables() const
{
    uint64_t h = 1469598103934665603ull;
    auto mix = [&h](uint64_t v) { for (int b = 0; b < 8; ++b) { h ^= (v >> (b * 8)) & 0xFFull; h *= 1099511628211ull; } };
    auto mixf = [&mix](float f) { uint32_t u; std::memcpy(&u, &f, 4); mix(u); };
    for (int r = 0; r < 32; ++r) for (int c = 0; c < 4; ++c) mixf(m_state.vf[r][c]);
    for (int r = 0; r < 16; ++r) mix((uint64_t)(uint32_t)m_state.vi[r]);
    for (int c = 0; c < 4; ++c) mixf(m_state.acc[c]);
    mixf(m_state.q); mixf(m_state.p); mixf(m_state.i);
    mix(m_state.r); mix(m_state.pc); mix(m_state.mac); mix(m_state.clip); mix(m_state.status);
    mix(m_state.top); mix(m_state.itop);
    mix((uint64_t)m_state.ebit); mix((uint64_t)m_state.stoppedByD); mix((uint64_t)m_state.stoppedByT);
    mix((uint64_t)m_state.branchPending); mix(m_state.branchTarget); mix(m_state.branchDelay);
    if (m_activeVuData)
        for (uint32_t i = 0; i < m_activeVuDataSize; ++i) { h ^= m_activeVuData[i]; h *= 1099511628211ull; }
    return h;
}

// ===== PLAN 12.2620: THE DIFFERENTIAL WRAPPER =====
// Off by default: one predictable branch on a cached bool, then the interpreter exactly as before.
void VU1Interpreter::run(uint8_t *vuCode, uint32_t codeSize,
                         uint8_t *vuData, uint32_t dataSize,
                         GS &gs, PS2Memory *memory, uint32_t maxCycles)
{
    if (!g_vurecompdiff)
    {
        runInterpreted(vuCode, codeSize, vuData, dataSize, gs, memory, maxCycles);
        return;
    }

    if (!m_diffSnap)      m_diffSnap.reset(new ExecSnapshot());
    if (!m_diffSnapAfter) m_diffSnapAfter.reset(new ExecSnapshot());

    // captureExec reads m_activeVuData, which runInterpreted sets. Set it FIRST or the snapshot
    // captures the previous invocation's data memory and every comparison is meaningless.
    m_activeVuData = vuData;
    m_activeVuDataSize = dataSize;
    captureExec(*m_diffSnap);

    const uint64_t gifBase = m_gifDigest;
    const uint64_t pktBase = m_gifPackets;

    // 12.3220: the generated code runs in arm A, so the trail must be cleared before IT, not
    // before arm B -- clearing it later reported an empty window list on every divergence.
    g_genTrail[0] = 0; g_genTrailLen = 0u;
    g_invPairs = 0ull;   // 12.3221
    g_trcOn = (g_vublockgen != 0); g_trcArm = 0; g_trcN[0] = 0u; g_trcN[1] = 0u;   // 12.3222
    // ---- arm A: the interpreter. Authoritative, and the only arm with side effects ----
    runInterpreted(vuCode, codeSize, vuData, dataSize, gs, memory, maxCycles);
    const uint64_t hashA  = hashObservables();
    const uint64_t gifA   = m_gifDigest;
    const uint64_t pktA   = m_gifPackets - pktBase;
    const uint64_t cycA   = m_cycle;
    captureExec(*m_diffSnapAfter);

    g_invPairsA = g_invPairs; g_invPairs = 0ull;   // 12.3221
    g_trcArm = 1;   // 12.3222
    // ---- arm B: the shadow, from the identical input state ----
    restoreExec(*m_diffSnap);
    m_gifDigest  = gifBase;
    m_gifPackets = pktBase;
    if (g_vurecompfault == 2)
        m_state.vf[1][0] = -m_state.vf[1][0] - 1.0f;   // perturb the INPUT
    m_diffShadow = true;
    if (g_vuflagfifo == 1) rebuildFlagFifo();   // 12.2692: arm B inherits a first-fit array
    // 12.2620: the recompiled path goes HERE. Until it exists this is an A/A control, which is
    // exactly what a new harness must pass before it is allowed to judge anything.
    runInterpreted(vuCode, codeSize, vuData, dataSize, gs, memory, maxCycles);
    m_diffShadow = false;
    if (g_vurecompfault == 1)
        m_state.vi[3] ^= 0x1234;                       // perturb the OUTPUT
    // 12.2776: fault=1 perturbs vi[3], which reaches hashObservables but NOT the GIF digest --
    // so 12.2775 proved the state observable detects and left the GIF observable unproven.
    // =3 perturbs the digest, =4 the packet count, so every reported column has a positive
    // control before the emitter (which WILL alter packet assembly) is judged by them.
    if (g_vurecompfault == 3)
        m_gifDigest ^= 0x9E3779B97F4A7C15ull;         // perturb the GIF DIGEST
    if (g_vurecompfault == 4)
        ++m_gifPackets;                               // perturb the PACKET COUNT
    // 12.2776: the CYCLES column caught PS2X_VUFASTVF (12.2769) when state, gif and pkts all
    // reported clean -- the single most consequential detection of the session -- and it was the
    // one column with no positive control. =5 supplies it.
    if (g_vurecompfault == 5)
        ++m_cycle;                                    // perturb the CYCLE COUNT
    if (!m_diffSnapB) m_diffSnapB.reset(new ExecSnapshot());
    captureExec(*m_diffSnapB);
    const uint64_t hashB = hashObservables();
    const uint64_t gifB  = m_gifDigest;
    const uint64_t pktB  = m_gifPackets - pktBase;
    const uint64_t cycB  = m_cycle;

    // ---- verdict, then reinstall arm A: the interpreter remains the machine's real state ----
    restoreExec(*m_diffSnapAfter);
    m_gifDigest  = gifA;
    m_gifPackets = pktBase + pktA;

    // 12.3220: LOCALISE THE DIVERGENCE. Four correct hypotheses in 12.3219 failed to move the
    // residual because the harness reports HOW MANY invocations disagree, never WHICH FIELD.
    // Compare arm A's post-state against arm B's field by field and name the first difference,
    // together with the generated windows this invocation ran.
    if (g_vublockgen != 0 && hashA != hashB && g_vrdLoc < 12ull)
    {
        ++g_vrdLoc;
        const ExecSnapshot &A = *m_diffSnapAfter;
        const ExecSnapshot &B = *m_diffSnapB;
        char what[160]; what[0] = 0;
        for (int r = 0; r < 32 && !what[0]; ++r)
            for (int c = 0; c < 4 && !what[0]; ++c)
                if (A.state.vf[r][c] != B.state.vf[r][c])
                    std::snprintf(what, sizeof(what),
                                  "vf[%d][%d]  A=%.9g  B=%.9g", r, c,
                                  (double)A.state.vf[r][c], (double)B.state.vf[r][c]);
        for (int r = 0; r < 16 && !what[0]; ++r)
            if (A.state.vi[r] != B.state.vi[r])
                std::snprintf(what, sizeof(what), "vi[%d]  A=%d  B=%d",
                              r, (int)A.state.vi[r], (int)B.state.vi[r]);
        for (int c = 0; c < 4 && !what[0]; ++c)
            if (A.state.acc[c] != B.state.acc[c])
                std::snprintf(what, sizeof(what), "acc[%d]  A=%.9g  B=%.9g",
                              c, (double)A.state.acc[c], (double)B.state.acc[c]);
        if (!what[0] && A.state.q != B.state.q)
            std::snprintf(what, sizeof(what), "q  A=%.9g  B=%.9g",
                          (double)A.state.q, (double)B.state.q);
        if (!what[0] && A.state.p != B.state.p)
            std::snprintf(what, sizeof(what), "p  A=%.9g  B=%.9g",
                          (double)A.state.p, (double)B.state.p);
        if (!what[0] && A.state.mac != B.state.mac)
            std::snprintf(what, sizeof(what), "MAC  A=0x%04X  B=0x%04X",
                          (unsigned)A.state.mac, (unsigned)B.state.mac);
        if (!what[0] && A.state.status != B.state.status)
            std::snprintf(what, sizeof(what), "STATUS  A=0x%04X  B=0x%04X",
                          (unsigned)A.state.status, (unsigned)B.state.status);
        if (!what[0] && A.state.clip != B.state.clip)
            std::snprintf(what, sizeof(what), "CLIP  A=0x%06X  B=0x%06X",
                          (unsigned)A.state.clip, (unsigned)B.state.clip);
        if (!what[0] && A.cycle != B.cycle)
            std::snprintf(what, sizeof(what), "cycle  A=%llu  B=%llu",
                          (unsigned long long)A.cycle, (unsigned long long)B.cycle);
        if (!what[0] && A.vuData != B.vuData)
        {   size_t at = 0; const size_t nn = A.vuData.size() < B.vuData.size()
                                             ? A.vuData.size() : B.vuData.size();
            while (at < nn && A.vuData[at] == B.vuData[at]) ++at;
            std::snprintf(what, sizeof(what),
                          "VU DATA MEM byte %zu  A=0x%02X  B=0x%02X", at,
                          at < nn ? (unsigned)A.vuData[at] : 0u,
                          at < nn ? (unsigned)B.vuData[at] : 0u); }
        if (!what[0]) std::snprintf(what, sizeof(what),
                                    "(hash differs but no compared field does)");
        std::fprintf(stderr, "%c[vudiverge] #%llu  FIRST DIFF: %s%c"
                             "[vudiverge]   windows this run: %s%c"
                             "[vudiverge]   PAIRS  A=%llu  B=%llu   (%s)%c",
                     10, (unsigned long long)g_vrdLoc, what, 10,
                     g_genTrail, 10,
                     g_invPairsA, g_invPairs,
                     g_invPairsA == g_invPairs ? "same pairs -> a pair STALLS in B"
                                               : "different pair counts -> the block SKIPS pairs",
                     10);
        {   // 12.3222: first position where the two pc sequences part company
            unsigned k = 0u;
            while (k < g_trcN[0] && k < g_trcN[1] && g_trc[0][k] == g_trc[1][k]) ++k;
            std::fprintf(stderr, "[vudiverge]   pc TRACE parts at step %u of A=%u B=%u%c"
                                 "[vudiverge]     A: ", k, g_trcN[0], g_trcN[1], 10);
            for (unsigned j = (k >= 4u ? k - 4u : 0u); j < k + 6u && j < g_trcN[0]; ++j)
                std::fprintf(stderr, "%s%u%s", j == k ? ">>" : "", (unsigned)g_trc[0][j],
                             j == k ? "<< " : " ");
            std::fprintf(stderr, "%c[vudiverge]     B: ", 10);
            for (unsigned j = (k >= 4u ? k - 4u : 0u); j < k + 6u && j < g_trcN[1]; ++j)
                std::fprintf(stderr, "%s%u%s", j == k ? ">>" : "", (unsigned)g_trc[1][j],
                             j == k ? "<< " : " ");
            std::fprintf(stderr, "%c", 10); }
        std::fflush(stderr);
    }
    const unsigned long long n = g_vrdRuns.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
    // 12.2620: how many packets the REAL arm emitted. Without this, "gif=0 differences"
    // is indistinguishable from "the GIF observable never ran".
    g_vrdPktTotal.fetch_add(pktA, std::memory_order_relaxed);
    if (hashA != hashB) g_vrdStateDiff.fetch_add(1ull, std::memory_order_relaxed);
    if (gifA  != gifB)  g_vrdGifDiff.fetch_add(1ull, std::memory_order_relaxed);
    if (pktA  != pktB)  g_vrdPktDiff.fetch_add(1ull, std::memory_order_relaxed);
    if (cycA  != cycB)  g_vrdCycDiff.fetch_add(1ull, std::memory_order_relaxed);
    {   // 12.2920: attribute this invocation to its program, same slot rule as noteProg
        for (int k = 0; k < 8; ++k)
            if (g_prog[k].hash == g_curProgHashU[1] || g_prog[k].calls == 0ull)   // 12.3023
            { ++g_vrdRunsByProg[k]; if (cycA != cycB) ++g_vrdByProg[k]; break; }
    }
    if ((n % 2000ull) == 1ull)
    {
        std::fprintf(stderr,
                     "\n[vurecompdiff] runs=%llu state=%llu gif=%llu pkts=%llu cycles=%llu"
                     "  pktsEmitted=%llu (fault=%d)\n",
                     n,
                     (unsigned long long)g_vrdStateDiff.load(std::memory_order_relaxed),
                     (unsigned long long)g_vrdGifDiff.load(std::memory_order_relaxed),
                     (unsigned long long)g_vrdPktDiff.load(std::memory_order_relaxed),
                     (unsigned long long)g_vrdCycDiff.load(std::memory_order_relaxed),
                     (unsigned long long)g_vrdPktTotal.load(std::memory_order_relaxed),
                     g_vurecompfault);
        std::fprintf(stderr, "[vurecompdiff]   by program:");
        for (int k = 0; k < 8; ++k)
            if (g_vrdRunsByProg[k] != 0ull)
                std::fprintf(stderr, "  %016llx runs=%llu cycDiff=%llu",
                             g_prog[k].hash, g_vrdRunsByProg[k], g_vrdByProg[k]);
        std::fprintf(stderr, "%c", 10);
        std::fflush(stderr);
    }
}

// 12.3226: ONE FUNCTION PER WINDOW. The .inc now defines a member per emitted window plus the
// dispatcher, so it is included at FILE scope rather than inside a single oversized member --
// 12.3225 left 72% of the block penalty unexplained with a 5,795-line switch as the suspect.
#include "vu1_blocks.inc"

void VU1Interpreter::runInterpreted(uint8_t *vuCode, uint32_t codeSize,
                         uint8_t *vuData, uint32_t dataSize,
                         GS &gs, PS2Memory *memory, uint32_t maxCycles)
{
    // 12.3026: the phase probes fire for BOTH units -- runInterpreted is shared and VU0 is
    // 10.1% of interpreted instructions (12.3024). Every phase ns/instr in this file is
    // therefore a VU0+VU1 blend. Shadow the knob with a VU1-only local; 0 = off.
    const int g_vuphase = (m_unit == Unit::VU1) ? g_vuphaseKnob : 0;
    // 12.2760: attribute this invocation's VU1-only time to the resident program by content
    // hash. RAII so every early return is covered -- a profiler that misses a return path
    // silently under-reports the program that takes it.
    struct ProgT {
        std::chrono::steady_clock::time_point t0; unsigned long long x0, i0; bool on;
        ~ProgT() {
            if (!on) return;
            extern std::atomic<uint64_t> g_vu1InstrCount;
            const unsigned long long wall = (unsigned long long)
                std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - t0).count();
            const unsigned long long xg = g_xgkNs - x0;
            // 12.3023: per-unit. Keying [vuprog] on the shared global filed 985 ms of VU1
            // time under a VU0 hash for a dozen sections (12.3019).
            // `on` is already (g_vuvurate && m_unit == Unit::VU1), so this is VU1 by construction.
            noteProg(g_curProgHashU[1],
                     wall > xg ? wall - xg : 0ull,
                     g_vu1InstrCount.load(std::memory_order_relaxed) - i0);
        }
    } progT_{std::chrono::steady_clock::now(), g_xgkNs,
             g_vuvurate ? g_vu1InstrCount.load(std::memory_order_relaxed) : 0ull,
             g_vuvurate && m_unit == Unit::VU1};

    // 12.2626: cycles-per-pair is the multiplier on ALL per-cycle work. advanceTo() steps one cycle
    // at a time and each cycle runs commitReadyPipelines() AND progressXgkick(), so if the machine
    // advances k cycles per pair the envelope costs k times what one scan costs.
    const uint64_t vuCycles0 = m_cycle;
    m_activeVuData = vuData;
    m_activeVuDataSize = dataSize;
    m_activeGs = &gs;
    m_activeMemory = memory;

    // ===== PLAN 12.2636: RESOLVE THE PROGRAM ONCE PER INVOCATION, NOT PER PAIR =====
    // The accessor re-validated the decode cache on EVERY pair -- 5 comparisons plus a call, for a
    // program that cannot change while it runs: VU1 cannot upload its own microcode, and the EE is
    // blocked inside the store that kicked this MSCAL. Resolve once, then index a raw pointer.
    const DecodedInstructionPair *transProgram = nullptr;
    {
        const bool tracked = memory != nullptr &&
                             ((m_unit == Unit::VU1 && vuCode == memory->getVU1Code()) ||
                              (m_unit == Unit::VU0 && vuCode == memory->getVU0Code()));
        if (tracked)
        {
            const uint64_t gen = m_unit == Unit::VU1 ? memory->getVU1CodeGeneration()
                                                     : memory->getVU0CodeGeneration();
            if (!m_decodedCodeCacheValid || m_cachedVuCode != vuCode || m_cachedMemory != memory ||
                m_cachedCodeSize != codeSize || m_cachedCodeGeneration != gen)
            {
                rebuildDecodedCodeCache(vuCode, codeSize, memory, gen);
            }
            transProgram = m_decodedCodeCache.data();
        }
    }

    // 12.2693: cycles-per-pair is the multiplier on ALL per-cycle work (12.2626). Measure it
    // before restructuring advanceTo, or the restructuring optimises a factor of one.
    extern std::atomic<uint64_t> g_vu1InstrCount;
    static const bool s_cycOn = [] {
        const char *e = std::getenv("PS2X_VUCYC");
        return e != nullptr && e[0] != '0';
    }();
    struct CycProbe {
        const uint64_t *cyc; uint64_t c0; uint64_t p0; bool on;
        ~CycProbe() {
            if (!on) return;
            extern std::atomic<uint64_t> g_vu1InstrCount;
            static std::atomic<unsigned long long> sC{0ull}, sP{0ull}, sN{0ull};
            const unsigned long long dc = (unsigned long long)(*cyc - c0);
            const unsigned long long dp =
                (unsigned long long)(g_vu1InstrCount.load(std::memory_order_relaxed) - p0);
            const unsigned long long tc = sC.fetch_add(dc, std::memory_order_relaxed) + dc;
            const unsigned long long tp = sP.fetch_add(dp, std::memory_order_relaxed) + dp;
            if ((sN.fetch_add(1ull, std::memory_order_relaxed) % 20000ull) == 0ull && tp > 0ull)
            {
                std::fprintf(stderr, "[vucyc] cycles=%llu pairs=%llu -> %.2f cycles/pair\n",
                             tc, tp, (double)tc / (double)tp);
                std::fflush(stderr);
            }
        }
    } cycProbe{&m_cycle, vuCycles0,
               s_cycOn ? g_vu1InstrCount.load(std::memory_order_relaxed) : 0ull, s_cycOn};

    const int previousRoundingMode = std::fegetround();
    const bool useVuRounding = std::fesetround(FE_TOWARDZERO) == 0;
    const uint64_t budgetEnd = m_cycle + maxCycles;
    if (g_vuocc) ++g_runEnds;   // 12.2882: denominator for the truncation census
    bool programEnded = false;
    const bool skipTopCommit =
        (g_vuskipcommit == 2 || (g_vuskipcommit == 1 && m_diffShadow));
    // 12.2791: every term of the recomp predicate except the per-pair coverage bit is constant
    // for the whole loop -- the knob, the program hash and the unit do not change inside it. As
    // written in 12.2790 it re-evaluated four conditions including a 64-bit hash compare on every
    // instruction, which is the overhead that made the emitted step 0.45 ms SLOWER.
    const bool recompEnabled =
        (g_vurecomp == 2 || (g_vurecomp == 1 && m_diffShadow)) &&
        // 12.3001: RETARGETED to 562a8b6c. 12.2868 found the gate was on 4447590a -- 55.8% of
        // VU1 time but 334 branches, 74 BAL and an indirect JALR, median block 2 pairs.
        // 562a8b6c is 40.2% of VU1, 10 branches in 512 pairs, a 236-pair loop and a 125-pair
        // branch-free block (12.2890, 12.2894), and the generator covers 72.2% of it (12.2996).
        // 12.3002: REVERTED to 4447590a. The retarget failed the differential -- state=442,
        // gif=195 in 14,001 paired runs -- because the generated switch is keyed by BYTE OFFSET
        // IN THE DUMP and assumes offset == m_state.pc. That holds for 4447590a (16 KB, the whole
        // micromem) and is unverified for 562a8b6c (4 KB). Re-target only after the dump's base
        // address is established.
        (g_vugateold ? g_curProgHash : g_curProgHashU[1]) == 0x4447590A03F58E1Aull &&
        m_unit == Unit::VU1;   // 12.3019/12.3021:
        // was g_curProgHash -- a shared global. Whenever VU0 rebuilt more recently than VU1
        // this gate read a VU0 hash and silently disabled the emitter (m_unit constrains who
        // is RUNNING, not whose hash is in the variable).

    {   // 12.3020: how often did the OLD gate disagree with the fixed one? This is the
        // fraction of VU1 execution of 4447590a for which the shipped emitter was silently
        // switched off because VU0 had rebuilt its decode cache more recently.
        extern unsigned long long g_gateOk, g_gateMiss;
        if (m_unit == Unit::VU1 && g_curProgHashU[1] == 0x4447590A03F58E1Aull)
        { if (g_curProgHash == 0x4447590A03F58E1Aull) ++g_gateOk; else ++g_gateMiss; }
    }

    while (m_cycle < budgetEnd && !m_stopRequested)
    {
        const bool branchWasDue = m_state.branchPending && m_state.branchDelay == 0u; const uint32_t firstTarget = m_state.branchTarget;
        // 12.3143: time ONE WHOLE PAIR ITERATION. Every other number in the attribution is a
        // part; this is the whole, measured directly instead of divided out of mscal. RAII so
        // the many `continue`/`break` exits from this body are all covered. ARM2 times an empty
        // region in the same place -- the probe is ~10.2 ns (12.3141) and the body is ~94.
        struct PairT
        {
            bool on; std::chrono::steady_clock::time_point t0;
            explicit PairT(bool o) : on(o) { if (on) t0 = std::chrono::steady_clock::now(); }
            ~PairT()
            {
                if (!on) return;
                const unsigned long long d = (unsigned long long)std::chrono::duration_cast<
                    std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t0).count();
                g_prNs += d; ++g_prN;
                // 12.3203: split by ARMED-WINDOW membership. The block emitter's headroom is
                // whatever a covered pair still costs -- if the trace fast path has already made
                // in-window pairs cheap, "residual x coverage" overstates what is left to win.
                if (inWin) { g_prWinNs += d; ++g_prWinN; }
                else       { g_prOutNs += d; ++g_prOutN; }
            }
            bool inWin = false;
        } pairT_{g_vupairt == 1};
        if (g_vupairt == 1)
        {   const uint32_t wi = m_state.pc / 8u;
            pairT_.inWin = (wi < 2048u) && g_traceWin[wi] && g_traceProgOk; }
        // 12.3161: time the PREAMBLE -- loop top to just before exec. It contains commit
        // (12.37), the hazard scan (8.08) and the decode read (0.49), all measured; whatever
        // is left over is the pure per-iteration structure the emitter would delete.
        const auto _pre0 = (g_vupret != 0 || g_vupre2 != 0)
                               ? std::chrono::steady_clock::now()
                               : std::chrono::steady_clock::time_point{};
        if (g_vupret == 2)
        {   g_preNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - _pre0).count();
            ++g_preN; }
        if (g_vupairt == 2)
        {   const auto _z0 = std::chrono::steady_clock::now();
            g_prNs += (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _z0).count();
            ++g_prN; }
        if (!skipTopCommit || m_commitDirty)
            commitReadyPipelines();
        if (m_state.pc + 8u > codeSize)
            break;

        // ===== [vurate] PLAN 12.2231 =====
        // 12.2230 measured VU1 + rasteriser at 98.7% of frame time together, and VU1 alone at ~55%
        // by the VUSTUB difference. VU1 is a per-instruction interpreter with a decode CACHE
        // (m_decodedCodeCache), so the cost is dispatch+execute, not decode. Before optimising or
        // recompiling anything, get the one number that decides which: instructions per present.
        //   ~5M instr/present at ~170 ns each -> the interpreter is pathologically slow per op
        //   ~50M instr/present at ~17 ns each -> the op count is the problem, not the dispatch
        // Counter only -- a relaxed increment, no clock (12.2214: never time a ~20 ns operation).
        // 12.2236: GATED. As first written this was an UNCONDITIONAL atomic fetch_add on a path
        // that runs millions of times per present -- an instrument added to the hot loop in the
        // same build being used to measure a hot-loop speedup, which is the mistake this project
        // has now made three times (12.1284, 12.2214, here). Behind PS2X_VURATE it costs one
        // predictable branch on a cached bool when off.
        if (g_vuvurate)
        {
            extern std::atomic<uint64_t> g_vu1InstrCount;
            g_vu1InstrCount.fetch_add(1ull, std::memory_order_relaxed);
            // 12.3087: GATED. 12.3024 added a SECOND atomic fetch_add per interpreted
            // instruction -- 16M per run, on top of g_vu1InstrCount's -- to answer one
            // question (VU0 is 10.1% of the shared counter). The answer is recorded; the
            // probe stayed in the hot loop. This is 12.2236's mistake, made by me.
            if (g_vuunit)
            {   extern std::atomic<uint64_t> g_vuInstrU0, g_vuInstrU1;   // 12.3024
                (m_unit == Unit::VU1 ? g_vuInstrU1 : g_vuInstrU0)
                    .fetch_add(1ull, std::memory_order_relaxed); }
        }
        const uint32_t transIndex = m_state.pc / 8u;
        // 12.3144: price the decode-cache read inside the 44.50 ns step loop (12.3143).
        // 12.2793 timed it with phase 7 and NO control arm, so that number is ~10 ns of probe.
        // =1 times the read, =2 times an empty region in the same place.
        const auto _d0 = (g_vudect != 0) ? std::chrono::steady_clock::now()
                                         : std::chrono::steady_clock::time_point{};
        if (g_vudect == 2)
        {   g_dcNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - _d0).count();
            ++g_dcN; }
        // 12.2793: phase 7 -- the decode-cache read. 68 bytes from a 136 KB array (12.2781).
        if (g_vuphase == 7) { const auto _q0 = std::chrono::steady_clock::now();
        const DecodedInstructionPair &decoded =
            (transProgram != nullptr && transIndex < kMaxDecodedPairs)
                ? transProgram[transIndex]
                : getDecodedPairRef(vuCode, codeSize, memory, m_state.pc);
            g_phaseNs += (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _q0).count();
            ++g_phaseN; }
        const DecodedInstructionPair &decoded =
            (transProgram != nullptr && transIndex < kMaxDecodedPairs)
                ? transProgram[transIndex]
                : getDecodedPairRef(vuCode, codeSize, memory, m_state.pc);
        if (g_vudect == 1)
        {   g_dcNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - _d0).count();
            ++g_dcN; }
        // ===== PLAN 12.2621: WHAT DOES THE RECOMPILER ACTUALLY HAVE TO EMIT? =====
        // Coverage AND priority in one pass: which opcodes execute, and how often. Gated -- an
        // unconditional histogram in this loop is the mistake 12.2236 caught in the [vurate] probe.
        if (g_vucensus)
        {
            g_cPairs.fetch_add(1ull, std::memory_order_relaxed);
            // 12.2762: g_cPairs is EXCHANGEd to zero by the census dump, so dividing the
            // never-reset g_cCycles by it gave 5.68-51.31 cycles/pair against the true 1.25.
            g_cPairsTot.fetch_add(1ull, std::memory_order_relaxed);
            const uint32_t uop = decoded.upper & 0x3Fu;
            g_cUpper[uop].fetch_add(1ull, std::memory_order_relaxed);
            if (uop >= 0x3Cu)
                g_cUpperExt[decoded.upper & 0x7FFu].fetch_add(1ull, std::memory_order_relaxed);
            if (decoded.iBit)
                g_cIbit.fetch_add(1ull, std::memory_order_relaxed);
            else
            {
                const uint32_t lop = (decoded.lower >> 25) & 0x7Fu;
                g_cLower[lop].fetch_add(1ull, std::memory_order_relaxed);
                if (lop == 0x40u)
                    g_cLowerExt[decoded.lower & 0x7FFu].fetch_add(1ull, std::memory_order_relaxed);
            }
            const unsigned long long tot = g_cPairs.load(std::memory_order_relaxed);
            if ((tot % 4000000ull) == 0ull)
            {
                std::fprintf(stderr, "\n[vucensus] pairs=%llu ibit=%llu\n", tot,
                             (unsigned long long)g_cIbit.load(std::memory_order_relaxed));
                for (int i = 0; i < 64; ++i)
                    if (g_cUpper[i].load(std::memory_order_relaxed))
                        std::fprintf(stderr, "  U%02X=%llu", i,
                                     (unsigned long long)g_cUpper[i].load(std::memory_order_relaxed));
                std::fprintf(stderr, "\n  --ext--");
                for (int i = 0; i < 2048; ++i)
                    if (g_cUpperExt[i].load(std::memory_order_relaxed))
                        std::fprintf(stderr, "  X%03X=%llu", i,
                                     (unsigned long long)g_cUpperExt[i].load(std::memory_order_relaxed));
                std::fprintf(stderr, "\n  --lower--");
                for (int i = 0; i < 128; ++i)
                    if (g_cLower[i].load(std::memory_order_relaxed))
                        std::fprintf(stderr, "  L%02X=%llu", i,
                                     (unsigned long long)g_cLower[i].load(std::memory_order_relaxed));
                std::fprintf(stderr, "\n  --lowerext--");
                for (int i = 0; i < 2048; ++i)
                    if (g_cLowerExt[i].load(std::memory_order_relaxed))
                        std::fprintf(stderr, "  E%03X=%llu", i,
                                     (unsigned long long)g_cLowerExt[i].load(std::memory_order_relaxed));
                std::fprintf(stderr, "\n");
                std::fflush(stderr);
            }
        }
        if (decoded.upperUsage.reserved || decoded.lowerUsage.reserved)
        {
            reportReservedInstruction(decoded.upperUsage.reserved, decoded.upperUsage.reserved ? decoded.upper : decoded.lower);
            break;
        }

        // S12.1538: THE INTERLOCK BYPASS. S12.1537 read this block and found the interpreter
        // STALLS until every operand of the next pair is ready -- a fully interlocked model of a
        // machine that has NO interlocks. On PS2 a read in the shadow of a pending write returns
        // the OLD value; here the machine waits and returns the NEW one. That is invisible to every
        // latency knob (S12.1533-S12.1535: 0, 4 and 64 all bit-identical) because the wait makes
        // results latency-INDEPENDENT by construction. PS2X_NOLOCK=1 issues each pair immediately.
        // DIVERGES FROM THE CURRENT MODEL BY DESIGN -- diagnostic, never a baseline (S12.1479).
        // S12.1567: NEUTRALISE THE LATERAL TRANSLATION AT THE POINT OF USE.
        // S12.1566 measured a systematic view-space offset of ~5700 in x and ~1000 in y with the
        // DEPTH correct (121.9, just past a near plane at 98.9) and the rotation/scale sane. The
        // MADDw at pc 0x09F0 broadcasts vf12 -- the translation column (S12.1564). Zeroing its x/y
        // lanes removes the lateral offset and NOTHING else, so the frame answers one question:
        // is the rest of the geometry sound? Visible bedroom => vertices+rotations are fine and the
        // translation is the sole defect. Still blank/garbage => the vertices are wrong too.
        // DIVERGES FROM HARDWARE BY DESIGN -- diagnostic, never a baseline (S12.1479).
        {
            if (g_vulatFix != 0 && m_state.pc == 0x09F0u)
            {
                static unsigned long long s_lf = 0ull;
                const float z = 0.0f;
                std::memcpy(&m_state.vf[12][0], &z, sizeof(z));
                std::memcpy(&m_state.vf[12][1], &z, sizeof(z));
                if ((++s_lf % 200000ull) == 1ull)
                {
                    std::fprintf(stderr, "\n[latfix] applied=%llu (vf12.xy zeroed at pc 0x09F0)\n", s_lf);
                    std::fflush(stderr);
                }
            }
        }
        // S12.1574: NORMALISE THE VIEW MATRIX ROWS BEFORE THE CLIP-MATRIX MATMUL.
        // S12.1573 established that qw048-051 arrives as an EXACT signed axis permutation carrying a
        // per-row pre-scale of 807.26 / 807.26^2 / 807.26, that NORMCOLS (the row normaliser) runs
        // only AFTER the clip matrix is spilled, and that a NON-UNIFORM row scale cannot cancel in
        // the perspective divide. The matrix is loaded into vf1..vf3 at 0x0280-0x0290 and goes into
        // MATMUL via the BAL at 0x0298 whose delay slot is 0x02A0. Normalise vf1..vf3 there -- divide
        // every lane of each row by that row s xyz length -- which is exactly what the offline
        // reconstruction showed yields a unit rotation with sane world translations.
        // DIVERGES FROM THE GUEST MICROCODE BY DESIGN -- diagnostic, never a baseline (S12.1479).
        {
            if (g_vunf && m_state.pc == 0x02A0u)
            {
                static unsigned long long s_nfN = 0ull, s_nfScaled = 0ull;
                ++s_nfN;
                for (uint32_t r = 1u; r <= 3u; ++r)
                {
                    float v[4];
                    std::memcpy(v, m_state.vf[r], sizeof(v));
                    const float len = std::sqrt(v[0]*v[0] + v[1]*v[1] + v[2]*v[2]);
                    if (len > 1.0e-6f && (len < 0.999f || len > 1.001f))
                    {
                        const float inv = 1.0f / len;
                        for (uint32_t c = 0u; c < 4u; ++c) v[c] *= inv;
                        std::memcpy(m_state.vf[r], v, sizeof(v));
                        ++s_nfScaled;
                    }
                }
                if (s_nfN == 1ull || (s_nfN % 20000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[normfix] sites=%llu rowsScaled=%llu\n",
                                 s_nfN, s_nfScaled);
                    std::fflush(stderr);
                }
            }
        }
        // S12.1573: DOES NORMCOLS EXECUTE? The uploaded matrix at qw048-051 normalises to an EXACT
        // signed axis permutation with sane world translations -- it is a legitimate matrix that is
        // PRE-SCALED per row (807.26, 807.26^2, 807.26). NORMCOLS at 0x0190 is an RSQRT-based row
        // normaliser whose whole job is to remove exactly that scale. If it never runs, the scale
        // survives into the clip matrix and produces the measured blow-up. Count entries to each
        // subroutine unconditionally (rule cmxli: print on a counter you increment unconditionally).
        {
            if (g_vusub)
            {
                static unsigned long long s_pairs = 0ull;
                static unsigned long long s_hit[7] = {};
                static const uint32_t kAddr[7] = {0x0068u, 0x00A8u, 0x0128u, 0x0190u, 0x0210u, 0x0238u, 0x0340u};
                ++s_pairs;
                const uint32_t pc = m_state.pc;
                for (uint32_t z = 0u; z < 7u; ++z) if (pc == kAddr[z]) ++s_hit[z];
                if ((s_pairs % 20000000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "\n[subhist] pairs=%llu | NEGTRANS(0x68)=%llu MATMUL(0xA8)=%llu"
                        " TRANSPOSE(0x128)=%llu **NORMCOLS(0x190)=%llu** SPILL4(0x210)=%llu"
                        " ENTRY(0x238)=%llu DRIVER(0x340)=%llu\n",
                        s_pairs, s_hit[0], s_hit[1], s_hit[2], s_hit[3], s_hit[4], s_hit[5], s_hit[6]);
                    std::fflush(stderr);
                }
            }
        }
        // S12.1556: record the pc of the pair ABOUT to execute (pre-advance).
        if (g_pcRingOn)
        {
            g_pcRing[g_pcRingPos & 63u] = m_state.pc;
            ++g_pcRingPos;
        }
        // 12.3031: the trace window, content-addressed and unit-guarded. Set per pair; the
        // interpreter is single-threaded per invocation so a file-scope flag is safe here,
        // but it is guarded anyway -- this file has had three per-unit global bugs (12.3024).
        const auto _lt0 = (g_vulate != 0) ? std::chrono::steady_clock::now()
                                          : std::chrono::steady_clock::time_point{};
        if (g_vulate == 2)
        {   const unsigned long long _ld = (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _lt0).count();
            const uint32_t _lw = m_state.pc / 8u;
            if (_lw < 2048u && g_traceWin[_lw] && g_traceProgOk)
                 { g_ltWinNs += _ld; ++g_ltWinN; }
            else { g_ltOutNs += _ld; ++g_ltOutN; } }
        if (g_vupre2 != 0)
        {   const auto _e1 = std::chrono::steady_clock::now();
            const unsigned long long _ed = (g_vupre2 == 2)
                ? 0ull
                : (unsigned long long)std::chrono::duration_cast<
                      std::chrono::nanoseconds>(_e1 - _pre0).count();
            const unsigned long long _ec = (g_vupre2 == 2)
                ? (unsigned long long)std::chrono::duration_cast<
                      std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _e1).count()
                : _ed;
            const uint32_t _ew = m_state.pc / 8u;
            if (_ew < 2048u && g_traceWin[_ew] && g_traceProgOk)
                 { g_p2WinNs += _ec; ++g_p2WinN; }
            else { g_p2OutNs += _ec; ++g_p2OutN; } }
        if (g_vutrace != 0 || g_vutracebat != 0)   // 12.3044
        {
            // 12.3053: GENERALISATION REVERTED. Arming all 1,988 straight-line pairs broke
            // GIF output (gif=17835 pkts=17835 with state=0 -- correct registers, wrong
            // output). Excluding WAITQ/XGKICK/store regions dropped the armed set to 1,680
            // and left the divergence IDENTICAL to the unit, so the cause is not region
            // content: it is accumulated m_cycle drift (37,412 vs 35,025) reaching XGKICK
            // progress, which is driven off m_cycle. The bounded nine-trace set stays exact.
            if (!g_traceWinBuilt && m_unit == Unit::VU1 &&
                g_curProgHashU[1] == 0x4447590A03F58E1Aull)
            {   static bool s_fdiv[2048];
                for (uint32_t q = 0; q < 2048u; ++q)
                {   const DecodedInstructionPair &dp = m_decodedCodeCache[q];
                    bool f = false;
                    if (!dp.iBit && ((dp.lower >> 25) & 0x7Fu) == 0x40u &&
                        (dp.lower & 0x3Fu) >= 0x3Cu)
                    {   const uint32_t sp2 = (dp.lower & 3u) | ((dp.lower >> 4) & 0x7Cu);
                        f = (sp2 == 0x3Bu); }
                    s_fdiv[q] = f; }
                // 12.3061: PROGRAM-WIDE. 12.3053 armed every straight-line region and had to
                // revert -- gif=17835 from accumulated m_cycle drift reaching XGKICK. The path
                // is cycle-exact now (12.3060), so that failure mode is gone. Arm every region
                // that contains no WAITQ; PS2X_VUTRACEWIDE=0 falls back to the ten windows.
                // 12.3069: SUFFIXES from the top-N hot starts -- the unit the banked nine use
                // (start -> first branch), which 12.3068 showed is worth 3x arming the whole
                // region containing the same start. Computed here instead of hand-listed.
                if (g_vutracesuf > 0)
                {
                    static const unsigned short kHot2[30] = {
                         325,   37, 1496,   21, 1465,  368,  321, 1175,  306,  247,
                        1444,  220,   50,   66,  365,  291,   71,  193, 1312,    0,
                         350, 1491,  355,  383,  175,  185,   85,  507, 1288,  117 };
                    for (uint32_t q = 0; q < 2048u; ++q) g_traceWin[q] = false;
                    const int nh = g_vutracesuf > 30 ? 30 : g_vutracesuf;
                    uint32_t armedS = 0u, dropS = 0u;
                    for (int h = 0; h < nh; ++h)
                    {
                        const uint32_t st = kHot2[h];
                        uint32_t e = st;
                        while (e < 2048u)
                        {   if (m_decodedCodeCache[e].lowerUsage.pipeline == PipelineBranch) break;
                            ++e; }
                        // 12.3070: stop BEFORE the branch. The hand-listed nine arm
                        // 'pairs to first branch' exclusive (trace 37 = pairs 37..47, branch
                        // at 48); this walk was inclusive, arming one extra pair per window --
                        // and a branch pair ends the run anyway, so the deferral settles there.
                        if (e >= 2048u) e = 2047u;
                        if (e > st) --e; else continue;
                        bool bad = false;
                        for (uint32_t q = st; q <= e && !bad; ++q)
                        {   if (s_fdiv[q]) { bad = true; break; }
                            const DecodedInstructionPair &dq = m_decodedCodeCache[q];
                            if (dq.iBit) continue;
                            if (((dq.lower >> 25) & 0x7Fu) != 0x40u) continue;
                            if ((dq.lower & 0x3Fu) < 0x3Cu) continue;
                            const uint32_t sp5 = (dq.lower & 3u) | ((dq.lower >> 4) & 0x7Cu);
                            if (sp5 == 0x38u || sp5 == 0x39u || sp5 == 0x3Au) bad = true;
                        }
                        if (bad) { ++dropS; continue; }
                        for (uint32_t q = st; q <= e; ++q)
                            if (!g_traceWin[q]) { g_traceWin[q] = true; ++armedS; }
                    }
                    g_traceWinBuilt = true;
                    std::fprintf(stderr, "[vutracewin] SUFFIX: %d starts, armed %u pairs,"
                                         " %u windows dropped%c", nh, armedS, dropS, 10);
                }
                else if (g_vutracewide)
                {
                    for (uint32_t q = 0; q < 2048u; ++q) g_traceWin[q] = false;
                    static bool leader[2048];
                    for (uint32_t q = 0; q < 2048u; ++q) leader[q] = false;
                    leader[0] = true;
                    for (uint32_t q = 0; q < 2048u; ++q)
                    {
                        const DecodedInstructionPair &dp = m_decodedCodeCache[q];
                        if (dp.lowerUsage.pipeline != PipelineBranch) continue;
                        int32_t imm = (int32_t)(dp.lower & 0x7FFu);
                        if (imm & 0x400) imm -= 0x800;
                        const int32_t t = (int32_t)q + 1 + imm;
                        if (t >= 0 && t < 2048) leader[t] = true;
                        if (q + 2u < 2048u) leader[q + 2u] = true;
                    }
                    uint32_t armedP = 0u, dropP = 0u, a3 = 0u;
                    while (a3 < 2048u)
                    {
                        uint32_t b3 = a3 + 1u;
                        while (b3 < 2048u && !leader[b3]) ++b3;
                        const uint32_t e3 = b3 - 1u;
                        bool bad = false;
                        // 12.3062: on the CYCLE-EXACT path, retest the exclusions 12.3052
                        // could not evaluate (the metric could not respond then). XGKICK reads
                        // VU memory; SQ/SQD/ISWR land through the STORE pipeline, which the
                        // fast path never bypassed -- with the walk deferred a store may not
                        // have committed when a later kick reads it.
                        for (uint32_t q = a3; q <= e3 && !bad; ++q)
                        {
                            // 12.3170: instead of dropping the whole region for a WAITQ or an
                            // FDIV writer, ARM it and mark THAT PAIR as needing the exact query.
                            // 12.3060 already queries at pairs the schedule marks, so the
                            // machinery exists; 12.3049/12.3063 excluded the region only because
                            // nothing marked the individual pair.
                            if (s_fdiv[q]) { if (g_vuqinwin) { g_traceQ[q] = true; continue; }
                                             bad = true; break; }   // WAITQ
                            const DecodedInstructionPair &dq = m_decodedCodeCache[q];
                            if (dq.iBit) continue;
                            if (((dq.lower >> 25) & 0x7Fu) != 0x40u) continue;
                            if ((dq.lower & 0x3Fu) < 0x3Cu) continue;
                            const uint32_t sp4 = (dq.lower & 3u) | ((dq.lower >> 4) & 0x7Cu);
                            // 12.3063: exclude the FDIV WRITERS too, not just WAITQ.
                            // calculatePairReadyCycle stalls a new DIV/SQRT/RSQRT on
                            // `pipeline == PipelineFdiv && m_fdiv.valid` -- 7 to 13 cycles
                            // waiting for the previous one. Pair 506 measured auth 7.2 cycles
                            // against shadow 1.0, and it is exactly that stall. 12.3049c's
                            // "exclude the reader, not the writer" is right for Q CORRECTNESS
                            // and wrong for CYCLE exactness: the writer stalls as well.
                            if (sp4 == 0x38u || sp4 == 0x39u || sp4 == 0x3Au)
                            {   if (g_vuqinwin) g_traceQ[q] = true; else bad = true; }   // 12.3170
                            if (g_vutracestrict &&
                                (sp4 == 0x64u || sp4 == 0x35u || sp4 == 0x37u || sp4 == 0x3Fu))
                                bad = true;
                        }
                        if (!bad && g_vutracehot > 0)
                        {   // 12.3068: keep only regions containing a top-N hot run-start
                            static const unsigned short kHot[30] = {
                                 325,   37, 1496,   21, 1465,  368,  321, 1175,  306,  247,
                                1444,  220,   50,   66,  365,  291,   71,  193, 1312,    0,
                                 350, 1491,  355,  383,  175,  185,   85,  507, 1288,  117 };
                            const int nh = g_vutracehot > 30 ? 30 : g_vutracehot;
                            bool hasHot = false;
                            for (int h = 0; h < nh && !hasHot; ++h)
                                if (kHot[h] >= a3 && kHot[h] <= e3) hasHot = true;
                            if (!hasHot) bad = true;
                        }
                        if (!bad && g_vutraceminlen > 0 &&
                            (int)(e3 - a3 + 1u) < g_vutraceminlen)
                            bad = true;   // 12.3065: too short to amortise the entry query
                        // 12.3166: mark the DROPPED regions too. 826 of 2,048 pairs are
                        // excluded for WAITQ/FDIV; what matters for the emitter's ceiling is
                        // what fraction of EXECUTED pairs they carry, not how many they are.
                        if (bad) { dropP += e3 - a3 + 1u;
                                   for (uint32_t q = a3; q <= e3 && q < 2048u; ++q)
                                       g_traceDrop[q] = true; }
                        else if (false) {}
                        else { for (uint32_t q = a3; q <= e3; ++q) g_traceWin[q] = true;
                               armedP += e3 - a3 + 1u; }
                        a3 = b3;
                    }
                    g_traceWinBuilt = true;
                    std::fprintf(stderr, "[vutracewin] WIDE: armed %u pairs, %u dropped for"
                                         " WAITQ%c", armedP, dropP, 10);

                }
                else buildTraceWindows(s_fdiv);
                // 12.3054: compute the stall schedule for EVERY armed pair from the decode
                // cache's real latencies, instead of the two hand-picked integers of 12.3048.
                // The drift that caps coverage (cycles=35,025) is stalls the authoritative arm
                // takes and the fast path does not; two entries cannot cover 83 pairs.
                {
                    uint32_t nStall = 0u, maxStall = 0u;
                    for (uint32_t q = 0; q < 2048u; ++q) g_traceStall[q] = 0u;
                    uint32_t a2 = 0u;
                    while (a2 < 2048u)
                    {
                        if (!g_traceWin[a2]) { ++a2; continue; }
                        uint32_t e2 = a2;
                        while (e2 + 1u < 2048u && g_traceWin[e2 + 1u]) ++e2;
                        // 12.3058: SIMULATE THE CLOCK. The first model computed each stall from
                        // PAIR DISTANCE to the last writer, which double-charges every pair
                        // after a stall: once pair 233 has waited, the value is ready and
                        // 234/235 do not wait -- pair-distance says they still do. Measured
                        // exactly that: table entries at 43/233/234/235, interpreter stalls
                        // only at 43/233. Track ready CYCLES against a running position.
                        uint64_t rdyVf[32][4]; for (int r = 0; r < 32; ++r)
                            for (int l = 0; l < 4; ++l) rdyVf[r][l] = 0ull;
                        uint64_t rdyVi[16]; for (int r = 0; r < 16; ++r) rdyVi[r] = 0ull;
                        uint64_t cyc = 0ull;
                        for (uint32_t q = a2; q <= e2; ++q)
                        {
                            const DecodedInstructionPair &dp = m_decodedCodeCache[q];
                            uint64_t rdy = cyc;
                            const InstructionUsage *us[2] = { &dp.upperUsage, &dp.lowerUsage };
                            for (int u = 0; u < 2; ++u)
                            {
                                for (uint8_t k = 0; k < us[u]->vfReadCount && k < 2u; ++k)
                                {   const VfAccess &ra = us[u]->vfRead[k];
                                    for (int l = 0; l < 4; ++l)
                                        if (ra.lanes & (8u >> l))
                                        {   const uint64_t t = rdyVf[ra.reg & 31][l];
                                            if (t > rdy) rdy = t; } }
                                for (int r = 1; r < 16; ++r)
                                    if (us[u]->viRead & (1u << r))
                                    {   const uint64_t t = rdyVi[r];
                                        if (t > rdy) rdy = t; }
                            }
                            const uint32_t need = (uint32_t)(rdy - cyc);
                            cyc = rdy;
                            g_traceStall[q] = (unsigned char)(need > 255u ? 255u : need);
                            if (need) { ++nStall; if (need > maxStall) maxStall = need; }
                            for (int u = 0; u < 2; ++u)
                            {
                                const VfAccess &wa = us[u]->vfWrite;
                                const uint8_t lat = us[u]->vfLatency ? us[u]->vfLatency
                                                                     : us[u]->latency;
                                if (wa.lanes != 0u)
                                    for (int l = 0; l < 4; ++l)
                                        if (wa.lanes & (8u >> l))
                                            rdyVf[wa.reg & 31][l] = cyc + lat;
                                const uint8_t vlat = us[u]->viLatency ? us[u]->viLatency
                                                                      : us[u]->latency;
                                for (int r = 1; r < 16; ++r)
                                    if (us[u]->viWrite & (1u << r)) rdyVi[r] = cyc + vlat;
                            }
                            ++cyc;   // 12.3058: the pair itself
                        }
                        a2 = e2 + 1u;
                    }
                    std::fprintf(stderr, "[vutracestall] %u armed pairs carry a stall, max %u%c",
                                 nStall, maxStall, 10);
                    for (uint32_t q = 0; q < 2048u; ++q)   // 12.3058: WHICH pairs
                        if (g_traceStall[q])
                            std::fprintf(stderr, "[vutracestall]   pair %4u  +%u cycle%c",
                                         q, (unsigned)g_traceStall[q], 10);
                    // 12.3217: WINDOW INVENTORY -- MOVED here from before the stall
                    // schedule was computed. Read early it reported stalls=0 for EVERY window while
                    // [vutracestall] said 117 pairs stall, and the generator emitted them as safe.
                    // ORIGINALLY 12.3212: WINDOW INVENTORY for the block emitter. The generator needs the
                    // exact contiguous armed runs of the resident program, plus their static
                    // stalls. Printed once, gated, machine-readable.
                    // 12.3216: fold stall + Q into one byte per pair.
                    for (uint32_t q = 0; q < 2048u; ++q)
                        g_traceStallAny[q] = (unsigned char)
                            ((g_traceStall[q] != 0u ||
                              (g_vuqinwin != 0 && g_traceQ[q])) ? 1u : 0u);
                    {   // 12.3214: run lengths for the block-lite fast path
                        // 12.3217: and the pair -> window index map. The scan order here IS the
                        // generator's window numbering -- both walk low to high.
                        uint32_t a5 = 0u, wi5 = 0u;
                        for (uint32_t q = 0; q < 2048u; ++q) g_pairToWin[q] = 0xFFFFu;
                        while (a5 < 2048u)
                        {   if (!g_traceWin[a5]) { g_traceRunLen[a5] = 0u; ++a5; continue; }
                            uint32_t e5 = a5;
                            while (e5 + 1u < 2048u && g_traceWin[e5 + 1u]) ++e5;
                            for (uint32_t q = a5; q <= e5; ++q)
                            {   g_traceRunLen[q] = (unsigned short)(e5 - q);
                                g_pairToWin[q] = (unsigned short)wi5; }
                            ++wi5; a5 = e5 + 1u; } }
                    if (g_vuwindump)
                    {   uint32_t nw = 0u, a4 = 0u, hist[9] = {};
                        while (a4 < 2048u)
                        {   if (!g_traceWin[a4]) { ++a4; continue; }
                            uint32_t e4 = a4;
                            while (e4 + 1u < 2048u && g_traceWin[e4 + 1u]) ++e4;
                            const uint32_t len = e4 - a4 + 1u;
                            uint32_t st = 0u;
                            // 12.3219: count Q/FDIV pairs as stalling too. They take the exact
                            // calculatePairReadyCycle just as a scheduled stall does, and counting
                            // only g_traceStall let the generator emit windows containing them.
                            for (uint32_t q = a4; q <= e4; ++q)
                                if (g_traceStall[q] ||
                                    (g_vuqinwin != 0 && g_traceQ[q])) ++st;
                            // 12.3220: BRANCHES. Windows are delimited AT branch leaders, so a
                            // branch and its delay slot sit INSIDE a window. Generated code
                            // assigns m_state.pc a literal per pair, which destroys the branch --
                            // the localiser's first two reports were vf[1][0] and vi[1] wholesale
                            // wrong, which is control flow, not arithmetic. Count them so the
                            // generator can exclude those windows; the runtime does the decode,
                            // so the generator never has to guess the lower-slot encoding.
                            // 12.3220b: 77 of 83 windows contain a branch, so EXCLUDING them
                            // leaves 2.1% of the armed set. Report the FIRST branch pair instead,
                            // so the generator can emit the window UP TO it and hand the branch
                            // and its delay slot back to the interpreter.
                            uint32_t br = 0u, firstBr = 0xFFFFu;
                            for (uint32_t q = a4; q <= e4; ++q)
                                if (m_decodedCodeCache[q].lowerUsage.pipeline == PipelineBranch)
                                {   ++br; if (firstBr == 0xFFFFu) firstBr = q; }
                            std::fprintf(stderr, "[vuwin] %3u  pc 0x%04X-0x%04X  pairs %2u  "
                                                 "stalls %u branches %u firstbr %u%c",
                                         nw, a4 * 8u, e4 * 8u, len, st, br, firstBr, 10);
                            unsigned b4 = 0u; while (b4 < 8u && (1u << b4) < len) ++b4;
                            ++hist[b4]; ++nw; a4 = e4 + 1u; }
                        std::fprintf(stderr, "[vuwin] TOTAL %u windows | len hist "
                                             "1,2,4,8,16,32,64,128,+: ", nw);
                        for (int h = 0; h < 9; ++h) std::fprintf(stderr, "%u ", hist[h]);
                        std::fprintf(stderr, "%c", 10); }
                }
            }
            // The windows are addresses in a VU1 program. A VU0 program at the same address used to
            // take the shortcut too and skipped its WAITQ: the camera's focus distance was multiplied
            // by the previous Q and the whole scene went out of focus.
            if (m_unit != Unit::VU1)
            {
                g_inTrace = false;
                goto traceDecided;
            }
            // 12.3214: BLOCK-LITE FAST PATH. Continuing an armed run: window identity,
            // membership, contiguity and arming are all already decided. Everything the slow
            // block recomputes per pair is invariant here -- including two global counter RMWs.
            if (g_vublk2 && g_traceRunLeft != 0u && g_traceArmed && g_traceDeferred &&
                m_state.pc == g_traceExpPc)
            {
                --g_traceRunLeft;
                g_inTrace = true;
                g_traceExpPc = m_state.pc + 8u;
                if (g_vutracecyc) g_pairC0 = m_cycle;
                ++g_tracePairs;
                ++g_tracePairsAll;
                ++g_blkFast;
                goto traceDecided;
            }
            ++g_blkSlow;
            {
            const uint32_t tIdx = m_state.pc / 8u;
            // 12.3208d: consult the suppression HERE, not at program latch -- latches happen
            // ~0.4x per present, so a latch-time flip left arm B still running arm A's setting
            // for most of a 5-present block and inflated the sd to 4.4 ms.
            const bool inWin = ((g_vubook & 32) != 0)
                               ? (g_traceProgOk && !g_traceSuppress &&
                                  tIdx < 2048u && g_traceWin[tIdx])   // 12.3138
                               : ((m_unit == Unit::VU1) &&
                                  g_curProgHashU[1] == 0x4447590A03F58E1Aull &&
                                  tIdx < 2048u && g_traceWin[tIdx]);
            const bool contiguous = g_traceDeferred && m_state.pc == g_traceExpPc;
            const bool _entHere = (g_vuentt != 0) && inWin && !contiguous;
            const auto _en0 = _entHere ? std::chrono::steady_clock::now()
                                       : std::chrono::steady_clock::time_point{};
            if (g_vuentt == 2 && _entHere)
            {   g_enNs += (unsigned long long)std::chrono::duration_cast<
                    std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _en0).count();
                ++g_enN; }
            if (inWin && !contiguous)
            {   // 12.3046b: entering a window -- arm only if the machine is quiescent
                bool quiet = (m_storeLive == 0u && m_vfLive == 0u &&
                              m_viLive == 0u && m_accLive == 0u && !m_fdiv.valid);
                // 12.3157: m_flagLive is maintained (12.3084) and is exactly what this scan
                // computes. Window ENTRY cost is 12.3129's suspect for why WIDE coverage
                // regressed 13.9 ms -- with many small windows the entry runs constantly.
                if (quiet && (g_vubook & 128) != 0)
                    quiet = (m_flagLive == 0u);
                else if (quiet)
                    for (const FlagPipelineEntry &fe : m_flagPipeline)
                        if (fe.valid) { quiet = false; break; }
                if (quiet)
                    for (const ScalarPipelineEntry &ee : m_efu)
                        if (ee.valid) { quiet = false; break; }
                g_traceArmed = quiet || !g_vutracequiet;   // 12.3080
                if (quiet) ++g_traceEntryOk; else ++g_traceEntryBusy;
            }
            if (g_vuentt == 1 && _entHere)
            {   g_enNs += (unsigned long long)std::chrono::duration_cast<
                    std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _en0).count();
                ++g_enN; }
            g_inTrace = inWin && g_traceArmed && (contiguous || !g_traceDeferred);
            if (g_inTrace && !contiguous)   // 12.3056/12.3059: entering a trace
                g_traceEntryLeft = (unsigned)(g_vutraceq < 0 ? 0 : g_vutraceq);
            g_traceExpPc = m_state.pc + 8u;
            if (g_vutracecyc) g_pairC0 = m_cycle;   // 12.3055/12.3055c
            if (g_inTrace) ++g_tracePairs;
            if (m_unit == Unit::VU1) ++g_tracePairsAll;
            if (m_unit == Unit::VU1 && g_vutrace != 0)
            {   const uint32_t di = m_state.pc / 8u;
                if (di < 2048u && g_traceDrop[di]) ++g_dropExec; }   // 12.3166
            // 12.3214: arm the countdown for the remainder of this window.
            g_traceRunLeft = (g_inTrace && tIdx < 2048u) ? g_traceRunLen[tIdx] : 0u;
            }
            traceDecided:;
        }
        // 12.3217: GENERATED BLOCK. At the first pair of an armed, stall-free window, run the
        // whole window as straight-line generated code and rejoin the loop past it.
        if (g_vublockgen != 0 && g_inTrace && g_traceArmed && g_traceEntryLeft == 0u &&
            m_unit == Unit::VU1 && g_traceProgOk &&
            (g_vublockgen == 2 || !m_diffShadow))
        {
            const uint32_t gi = m_state.pc / 8u;
            // 12.3218: enter ANYWHERE in the window. g_vutraceq=4 means the interpreter takes
            // the first four pairs with an exact ready query; generated code takes the rest.
            // The .inc's kGenOk table rejects pairs of stall-carrying windows.
            const unsigned long long before = g_genRuns;
            const uint64_t genC0 = m_cycle;
            g_genPairsRun = 0ull;
            if (gi < 2048u && g_traceWin[gi] && !(g_genSkipOn && g_genSkip[gi]) &&
                runGeneratedWindow(gi, vuData, dataSize, gs, memory))
            {
                if (m_cycle - genC0 == g_genPairsRun) ++g_genCycOk;
                else ++g_genCycMismatch;
                g_traceDeferred = true;
                g_traceRunLeft = 0u;
                // 12.3221: the block advances m_state.pc but the interpreter's contiguity test is
                // `pc == g_traceExpPc`. Leaving that stale made the pair AFTER a block look like a
                // fresh window entry, which re-armed g_traceEntryLeft=4 and re-ran the entry ready
                // query -- one extra cycle, on exactly the invocations the localiser named.
                g_traceExpPc = m_state.pc;
                if (g_vublockgen != 0 && g_genTrailLen + 8u < sizeof(g_genTrail))
                {   const int wrote = std::snprintf(g_genTrail + g_genTrailLen,
                                                    sizeof(g_genTrail) - g_genTrailLen,
                                                    "%u ", gi);
                    if (wrote > 0) g_genTrailLen += (unsigned)wrote; }
                ++g_genRuns;
                // 12.3224: MAKE THE PAIR METRIC VALID AGAIN. PairT counts ONE iteration for the
                // whole block, so with blocks on, [vuab-pair] divided by a denominator the blocks
                // themselves shrink (12.3223: arm A logged 4.2% fewer iterations and the metric
                // read +8.15 ns/iter as an artefact). Credit the block with the pairs it ran, so
                // the metric is ns per PAIR in both arms and the denominator is workload, not
                // loop shape.
                if (g_vupairt == 1 && g_genPairsRun > 0ull)
                    g_prN += g_genPairsRun - 1ull;
                g_invPairs += g_genPairsRun;   // 12.3221
                g_genPairs += (unsigned long long)g_traceRunLen[gi] + 1ull;
                continue;
            }
            if (g_genRuns == before) ++g_genMiss;
        }
        ++g_invPairs;   // 12.3221
        if (g_trcOn && g_trcN[g_trcArm] < 8192u)                       // 12.3222
            g_trc[g_trcArm][g_trcN[g_trcArm]++] = (unsigned short)(m_state.pc / 8u);
        // 12.3216: evaluate ONCE. Five sites below re-derived this per pair.
        const bool tfast = traceFast(m_diffShadow);
        uint64_t readyCycle;
        if (g_vublk3 ? tfast : traceFast(m_diffShadow))
            // 12.3056: query ONCE on entry -- m_vfReady can hold a future cycle even with the
            // pipelines empty (VUFASTVF publishes directly). Inside the trace we skip it.
        {   // 12.3060: query at the entry window AND at the two pairs the static schedule
            // marks as stalling. A static +1 is right on average and wrong per-traversal --
            // pair 43 over-charged by 0.110 once the entry stalls were reproduced, because
            // the clock is sometimes already past the hazard. The query is exact and costs
            // two pairs of the armed set.
            const uint32_t qIdx = m_state.pc / 8u;
            const bool stallHere = (qIdx < 2048u) &&
                                   (g_vublk3 ? (g_traceStallAny[qIdx] != 0u)     // 12.3216
                                             : (g_traceStall[qIdx] != 0u ||
                                                (g_vuqinwin != 0 && g_traceQ[qIdx])));
            if (g_traceEntryLeft != 0u || stallHere)
            {   readyCycle = calculatePairReadyCycle(decoded);
                if (g_traceEntryLeft != 0u) --g_traceEntryLeft; }
            else readyCycle = m_cycle; }
        else if (g_vuscaf == 0) readyCycle = g_vunostall ? m_cycle : calculatePairReadyCycle(decoded);
        else
        {   const auto _r0 = std::chrono::steady_clock::now();
            if (g_vuscaf == 2) readyCycle = m_cycle;   // control: probe only, work below
            else readyCycle = g_vunostall ? m_cycle : calculatePairReadyCycle(decoded);
            g_rdyNs += (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _r0).count();
            ++g_rdyN;
            if (g_vuscaf == 2)
                readyCycle = g_vunostall ? m_cycle : calculatePairReadyCycle(decoded);
        }
        {
            // 12.2548: the STALL-SKIP is behaviour and stays unconditional; the census around
            // it does not. `++s_pairs`, the wouldStall tally and the periodic report ran on every
            // pair regardless of any flag. Smaller than [ordcommit] -- a constant modulo compiles
            // to a multiply -- but it is free to remove and it sits in the same loop.
            const bool wouldStall = (readyCycle > m_cycle);
            if ((g_vunoLock || (g_vuseqtest && m_diffShadow)) && wouldStall) readyCycle = m_cycle;
            if (g_vunlCensus)
            {
                static unsigned long long s_pairs = 0ull, s_wouldStall = 0ull, s_skipped = 0ull;
                ++s_pairs;
                if (wouldStall) ++s_wouldStall;
                if (g_vunoLock && wouldStall) ++s_skipped;
                if (s_pairs == 1ull || (s_pairs % 4000000ull) == 0ull)
                {
                    // 12.2572: the flag-path differ, on the same schedule as [nolock].
                    if (g_vuFlagDiff)
                    {
                        std::fprintf(stderr,
                            "[vufdiff] lanes=%llu flagDiff=%llu valDiff=%llu"
                            " | byBit Z=%llu S=%llu U=%llu O=%llu"
                            " | stickyCalls=%llu stickyNonZero=%llu%c",
                            g_vfdLanes.load(std::memory_order_relaxed),
                            g_vfdFlagDiff.load(std::memory_order_relaxed),
                            g_vfdValDiff.load(std::memory_order_relaxed),
                            g_vfdBit[0].load(std::memory_order_relaxed),
                            g_vfdBit[1].load(std::memory_order_relaxed),
                            g_vfdBit[2].load(std::memory_order_relaxed),
                            g_vfdBit[3].load(std::memory_order_relaxed),
                            g_vfdStickyCalls.load(std::memory_order_relaxed),
                            g_vfdStickyNonZero.load(std::memory_order_relaxed), 10);
                        std::fflush(stderr);
                    }
                    std::fprintf(stderr,
                                 "\n[nolock] pairs=%llu | **wouldStall=%llu** **stallsSkipped=%llu**\n",
                                 s_pairs, s_wouldStall, s_skipped);
                    std::fflush(stderr);
                }
            }
        }
        while (readyCycle > m_cycle)
        {
            if (readyCycle >= budgetEnd)
            {
                advanceTo(budgetEnd);
                break;
            }
            advanceTo(readyCycle);
            readyCycle = calculatePairReadyCycle(decoded);
            if (g_vunoLock || (g_vuseqtest && m_diffShadow)) readyCycle = m_cycle;   // S12.1538: do not re-arm the stall
        }
        if (m_cycle >= budgetEnd)
        {
            if (g_vuocc) ++g_budgetHit;   // 12.2882
            break;
        }


        // 12.2790: an emitted instruction produces its result in a local, so the capture/undo
        // dance is unnecessary for it. Decided here because the captures happen before exec.
        if (g_vublk)   // 12.2869
        {
            if (m_state.pc != g_blkExpPc && g_blkCur != 0u)
            {
                ++g_blkRuns; g_blkInstr += g_blkCur;
                ++g_blkHist[g_blkCur < 40u ? g_blkCur : 39u];
                // 12.3019: 562a8b6c was VU0. Census every VU1 program by its own identity
                // rather than one hard-coded hash, so the target is CHOSEN from the data.
                if (g_blkStartUnit == 1 && m_unit == Unit::VU1 &&
                    g_curProgHashU[1] == g_blkStartHash)
                { ++g_tgtRuns; g_tgtInstr += g_blkCur;
                  g_tgtHist[g_blkCur < 40u ? g_blkCur : 39u] += g_blkCur;
                  // 12.3015: WHICH run-starts are hot. 12.3013 showed executed runs (9.54 pairs)
                  // are far shorter than static blocks (20.7), so the big blocks are cold and the
                  // emitter's work list is the HOT starts, which nothing has measured.
                  const uint32_t rs = g_blkStart >> 3;
                  unsigned slot = 3u;   // 12.3019: per-VU1-program run/pair totals
                  for (unsigned q = 0; q < 3u; ++q)
                  { if (g_vu1Prog[q] == g_blkStartHash) { slot = q; break; }
                    if (g_vu1Prog[q] == 0ull) { g_vu1Prog[q] = g_blkStartHash; slot = q; break; } }
                  if (slot < 3u) { ++g_vu1ProgRuns[slot]; g_vu1ProgPairs[slot] += g_blkCur; }
                  if (rs < 2048u && slot < 3u)
                  { ++g_tgtStartN[slot][rs]; g_tgtStartI[slot][rs] += g_blkCur; } }
                else if (g_blkStartHash == 0x562A8B6C84E3A2CAull || 
                         g_curProgHash == 0x562A8B6C84E3A2CAull)
                { ++g_tgtMixRuns; g_tgtMixInstr += g_blkCur; }   // 12.3016: mis-attributable
                g_blkCur = 0u;
                unsigned live = 0u;   // 12.2870: what is in flight as the NEXT run begins
                for (const FlagPipelineEntry &fe : m_flagPipeline)   if (fe.valid) ++live;
                for (const PendingStore &pe : m_storePipeline)       if (pe.valid) ++live;
                for (const PendingVfWrite &ve : m_vfWritePipeline)   if (ve.valid) ++live;
                for (const PendingViWrite &ie : m_viWritePipeline)   if (ie.valid) ++live;
                for (const PendingAccWrite &ae : m_accWritePipeline) if (ae.valid) ++live;
                if (m_fdiv.valid) ++live;
                for (const ScalarPipelineEntry &ee : m_efu) if (ee.valid) ++live;
                ++g_blkLiveHist[live < 24u ? live : 23u];
                if (live == 0u) ++g_blkEmptyEntries;
            }
            // 12.3017: pair 321 (pc 0x0A08) carries the E bit in the DUMP, so a run starting
            // there must be 2 pairs; the census says 5,880 runs averaging 20.7. Print what
            // ACTUALLY executes there -- if it differs from the dump, the hash does not
            // identify the code the emitter would compile against.
            if (g_vublk && m_unit == Unit::VU1 && m_state.pc == 0x0A08u &&
                g_curProgHash == 0x562A8B6C84E3A2CAull)
            {
                static int s_n = 0;
                if (s_n < 3)
                { ++s_n;
                  std::fprintf(stderr, "[vuchk] pc 0x0A08 LIVE up=0x%08X lo=0x%08X  E=%u"
                                       "  (dump says up=0xC1CF893C lo=0x40490FDB E=1)%c",
                               decoded.upper, decoded.lower,
                               (unsigned)((decoded.upper >> 30) & 1u), 10); }
            }
            if (g_blkCur == 0u)
            { g_blkStart = m_state.pc;   // 12.3015/12.3016/12.3023
              g_blkStartHash = g_curProgHashU[(m_unit == Unit::VU1) ? 1 : 0];
              g_blkStartUnit = (m_unit == Unit::VU1) ? 1 : 0; }
            ++g_blkCur;
            g_blkExpPc = m_state.pc + 8u;
        }
        if (g_vublk && m_unit == Unit::VU1)   // 12.3003: PC RANGE PER PROGRAM
        {   // 12.3002 hypothesised the emitter's `case` labels (dump byte offset) do not equal
            // m_state.pc for a program smaller than micromem. Record the observed pc range and
            // the code size per program hash; if pc ever exceeds codeSize the labels are wrong.
            static unsigned long long s_h[8] = {}; static uint32_t s_lo[8], s_hi[8], s_sz[8];
            static unsigned s_n = 0u;
            unsigned k = 0u;
            for (; k < s_n; ++k) if (s_h[k] == g_curProgHash) break;
            if (k == s_n && s_n < 8u) { s_h[s_n] = g_curProgHash; s_lo[s_n] = 0xFFFFFFFFu;
                                        s_hi[s_n] = 0u; s_sz[s_n] = m_cachedCodeSize; ++s_n; }
            if (k < 8u && k < s_n)
            { if (m_state.pc < s_lo[k]) s_lo[k] = m_state.pc;
              if (m_state.pc > s_hi[k]) s_hi[k] = m_state.pc; }
            static unsigned long long s_t = 0ull;
            if ((++s_t % 4000000ull) == 0ull)
                for (unsigned j = 0; j < s_n; ++j)
                    std::fprintf(stderr, "[vupc] %016llx  pc [0x%04X, 0x%04X]  codeSize %u%c",
                                 s_h[j], s_lo[j], s_hi[j], s_sz[j], 10);
        }
        const bool recompStep = recompEnabled && decoded.recompCovered;
        if (g_vucov)   // 12.2866
        {
            ++g_covTot;
            if (decoded.recompCovered) ++g_covHit;
            if (decoded.upperNop)      ++g_covNop;
            ++g_covOp[decoded.upper & 0x3Fu];
        }
        float recompRes[4]{};
        bool recompDid = false;

        // 12.2793: phase 8 -- capture + queue, measured as a containing region; exec sits
        // inside it, so subtract 12.2782-83's exec figures rather than reading it directly.
        struct QPhaseT {
            std::chrono::steady_clock::time_point t0; bool on;
            explicit QPhaseT(bool e) : on(e) { if (on) t0 = std::chrono::steady_clock::now(); }
            ~QPhaseT() {
                if (!on) return;
                g_phaseNs += (unsigned long long)std::chrono::duration_cast<
                    std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t0).count();
                ++g_phaseN;
            }
        } qphaseT_{g_vuphase == 8};

        // 12.2566: the LOWEST set bit, which is exactly what the break-on-first loop found.
        uint8_t writtenVi = 0u;
        int32_t oldVi = 0;
        if (const uint32_t vwMask = (uint32_t)decoded.lowerUsage.viWrite & 0xFFFEu; vwMask != 0u)
        {
            writtenVi = static_cast<uint8_t>(std::countr_zero(vwMask));
            oldVi = m_state.vi[writtenVi];
        }

        const VfAccess upperWrite = decoded.upperUsage.vfWrite;
        const VfAccess lowerWrite = decoded.lowerUsage.vfWrite;
        const bool hasUpperWrite = upperWrite.reg != 0u;
        const bool hasLowerWrite = lowerWrite.reg != 0u && decoded.suppressedLowerVf != lowerWrite.reg;
        const bool hasDistinctLowerWrite = hasLowerWrite && (!hasUpperWrite || lowerWrite.reg != upperWrite.reg);
        float oldUpperVf[4]{};
        float newUpperVf[4]{};
        float oldLowerVf[4]{};
        float newLowerVf[4]{};
        float oldAcc[4]{};
        float newAcc[4]{};
        if (g_vulate == 1)
        {   const unsigned long long _ld = (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _lt0).count();
            const uint32_t _lw = m_state.pc / 8u;
            if (_lw < 2048u && g_traceWin[_lw] && g_traceProgOk)
                 { g_ltWinNs += _ld; ++g_ltWinN; }
            else { g_ltOutNs += _ld; ++g_ltOutN; } }
        {   // 12.3038: the CAPTURE half
            const bool tim = (g_vucap != 0);
            const auto _k0 = tim ? std::chrono::steady_clock::now()
                                 : std::chrono::steady_clock::time_point{};
            if (g_vupret == 1)
            {   const unsigned long long _pd = (unsigned long long)std::chrono::duration_cast<
                    std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _pre0).count();
                g_preNs += _pd; ++g_preN;
                const uint32_t _pw = m_state.pc / 8u;
                if (_pw < 2048u && g_traceWin[_pw] && g_traceProgOk)
                     { g_preWinNs += _pd; ++g_preWinN; }
                else { g_preOutNs += _pd; ++g_preOutN; } }
            if (g_vucap != 2)
            {
                if (hasUpperWrite && !recompStep)
                    std::memcpy(oldUpperVf, m_state.vf[upperWrite.reg], sizeof(oldUpperVf));
                if (hasDistinctLowerWrite)
                    std::memcpy(oldLowerVf, m_state.vf[lowerWrite.reg], sizeof(oldLowerVf));
                if (decoded.upperUsage.accWrite != 0u)
                    std::memcpy(oldAcc, m_state.acc, sizeof(oldAcc));
            }
            if (tim)
            {   g_capNs += (unsigned long long)std::chrono::duration_cast<
                    std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _k0).count();
                ++g_capN; }
            if (g_vucap == 2)   // control: do the work AFTER the timed region
            {
                if (hasUpperWrite && !recompStep)
                    std::memcpy(oldUpperVf, m_state.vf[upperWrite.reg], sizeof(oldUpperVf));
                if (hasDistinctLowerWrite)
                    std::memcpy(oldLowerVf, m_state.vf[lowerWrite.reg], sizeof(oldLowerVf));
                if (decoded.upperUsage.accWrite != 0u)
                    std::memcpy(oldAcc, m_state.acc, sizeof(oldAcc));
            }
        }

        if (decoded.iBit)
        {
            if ((g_vuskipexec & 1) == 0 &&
                !(decoded.upperNop && (g_vunopskip == 2 || (g_vunopskip == 1 && m_diffShadow))))
            {
                const bool useRecomp = recompStep;
                if (g_vuphase == 1)
                {
                    const auto _p0 = std::chrono::steady_clock::now();
                    if (recompStep)
                        recompDid = execUpperRecompNS(m_state.pc, recompRes);
                    if (!recompDid && (!useRecomp || !execUpperRecomp(m_state.pc)))
                        execUpper(decoded.upper);
                    g_phaseNs += (unsigned long long)std::chrono::duration_cast<
                        std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _p0).count();
                    ++g_phaseN;
                }
                else
                {
                    if (recompStep)
                        recompDid = execUpperRecompNS(m_state.pc, recompRes);
                    if (!recompDid && (!useRecomp || !execUpperRecomp(m_state.pc)))
                        execUpper(decoded.upper);
                }
            }
            float immediate = 0.0f;
            std::memcpy(&immediate, &decoded.lower, sizeof(immediate));
            m_state.i = normalizeOperand(immediate);
        }
        else if (decoded.upperVfShadowReg != 0u)
        {
            float oldVf[4]{};
            float upperVf[4]{};
            std::memcpy(oldVf,
                        m_state.vf[decoded.upperVfShadowReg],
                        sizeof(oldVf));
            if ((g_vuskipexec & 1) == 0 &&
                !(decoded.upperNop && (g_vunopskip == 2 || (g_vunopskip == 1 && m_diffShadow))))
            {
                const bool useRecomp = recompStep;
                if (g_vuphase == 1)
                {
                    const auto _p0 = std::chrono::steady_clock::now();
                    if (recompStep)
                        recompDid = execUpperRecompNS(m_state.pc, recompRes);
                    if (!recompDid && (!useRecomp || !execUpperRecomp(m_state.pc)))
                        execUpper(decoded.upper);
                    g_phaseNs += (unsigned long long)std::chrono::duration_cast<
                        std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _p0).count();
                    ++g_phaseN;
                }
                else
                {
                    if (recompStep)
                        recompDid = execUpperRecompNS(m_state.pc, recompRes);
                    if (!recompDid && (!useRecomp || !execUpperRecomp(m_state.pc)))
                        execUpper(decoded.upper);
                }
            }
            std::memcpy(upperVf,
                        m_state.vf[decoded.upperVfShadowReg],
                        sizeof(upperVf));
            std::memcpy(m_state.vf[decoded.upperVfShadowReg],
                        oldVf,
                        sizeof(oldVf));
            if (g_vuphase == 2)
            {
                const auto _p0 = std::chrono::steady_clock::now();
                if ((g_vuskipexec & 2) == 0) execLower(decoded.lower, vuData, dataSize, gs, memory, decoded.upper);
                g_phaseNs += (unsigned long long)std::chrono::duration_cast<
                    std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _p0).count();
                ++g_phaseN;
            }
            else if ((g_vuskipexec & 2) == 0) execLower(decoded.lower, vuData, dataSize, gs, memory, decoded.upper);
            // S12.1521: RESTORE ONLY THE LANES THE UPPER ACTUALLY WROTE.
            // This memcpy used to copy all four lanes back, so when the upper and lower of a pair
            // wrote the SAME register on DISJOINT fields -- e.g. `MADDz.xyz vf3,.. | LQ.w vf3,..`
            // -- the lower's lane was silently clobbered by the upper's stale copy of it. On PS2
            // both writes land; the upper wins only where the two dest masks OVERLAP. That bug is
            // what left vf3.w = 0 instead of 1.36, which flattened the screen matrix's W row to a
            // constant and destroyed the perspective divide for every vertex (S12.1518-S12.1520).
            {
                const uint8_t upLanes = decoded.upperUsage.vfWrite.lanes;
                for (uint32_t c = 0u; c < 4u; ++c)
                    if ((upLanes & laneForComponent(c)) != 0u)
                        m_state.vf[decoded.upperVfShadowReg][c] = upperVf[c];
            }
        }
        else
        {
            if ((g_vuskipexec & 1) == 0 &&
                !(decoded.upperNop && (g_vunopskip == 2 || (g_vunopskip == 1 && m_diffShadow))))
            {
                const bool useRecomp = recompStep;
                if (g_vuphase == 1)
                {
                    const auto _p0 = std::chrono::steady_clock::now();
                    if (recompStep)
                        recompDid = execUpperRecompNS(m_state.pc, recompRes);
                    if (!recompDid && (!useRecomp || !execUpperRecomp(m_state.pc)))
                        execUpper(decoded.upper);
                    g_phaseNs += (unsigned long long)std::chrono::duration_cast<
                        std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _p0).count();
                    ++g_phaseN;
                }
                else
                {
                    if (recompStep)
                        recompDid = execUpperRecompNS(m_state.pc, recompRes);
                    if (!recompDid && (!useRecomp || !execUpperRecomp(m_state.pc)))
                        execUpper(decoded.upper);
                }
            }
            if (g_vuphase == 2)
            {
                const auto _p0 = std::chrono::steady_clock::now();
                if ((g_vuskipexec & 2) == 0) execLower(decoded.lower, vuData, dataSize, gs, memory, decoded.upper);
                g_phaseNs += (unsigned long long)std::chrono::duration_cast<
                    std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _p0).count();
                ++g_phaseN;
            }
            else if ((g_vuskipexec & 2) == 0) execLower(decoded.lower, vuData, dataSize, gs, memory, decoded.upper);
        }

        m_viBranchBackupValid = false;

        // S12.1524: DECISIVE TEST OF THE vf3.w HYPOTHESIS, WITHOUT PCSX2.
        // PCSX2's debug interface exposes VU0 registers but NOT VU1, so the hardware read of
        // vf3.w that S12.1523 asked for is not available. The complementary experiment is
        // available though, and it is decisive in the same way: FORCE the lane to the value the
        // matrix algebra says belongs there and measure whether the transform straightens out.
        //   insideXY jumps    -> S12.1521's model is right and the defect is upstream of 0xB40
        //   insideXY unmoved  -> the model is wrong and the "one dead lane" story is RETRACTED
        // DIVERGES FROM HARDWARE BY CONSTRUCTION -- diagnostic only, NEVER a baseline (S12.1479).
        {
            if (g_vuforce)
            {
                static unsigned long long s_forced = 0ull, s_seen = 0ull;
                ++s_seen;
                float w3 = 0.0f;
                std::memcpy(&w3, &m_state.vf[3][3], sizeof(w3));
                if (w3 == 0.0f)
                {
                    const float repl = 1.36f;
                    std::memcpy(&m_state.vf[3][3], &repl, sizeof(repl));
                    ++s_forced;
                }
                if ((s_seen % 4000000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[forcevf3] pairs=%llu forced=%llu\n",
                                 s_seen, s_forced);
                    std::fflush(stderr);
                }
            }
        }

        // S12.1522: WHO WRITES vf3? S12.1521 proved the whole transform collapses because
        // vf3.w is 0.0000 where the matrix requires 1.3600, and that vf1..vf4 are established
        // before pc 0x0938 -- outside every window dumped so far. A value WATCH catches every
        // writer regardless of which path wrote it (immediate applyDest, queued VF write, or a
        // pair-shadow restore), which a probe on any single write path would not.
        {
            if (g_vuw3)
            {
                static float s_last[4] = {0.0f, 0.0f, 0.0f, 0.0f};
                static unsigned long long s_pairs = 0ull, s_changes = 0ull;
                ++s_pairs;
                float cur[4];
                std::memcpy(cur, m_state.vf[3], sizeof(cur));
                bool diff = false;
                for (uint32_t c = 0u; c < 4u; ++c)
                    if (std::memcmp(&cur[c], &s_last[c], 4u) != 0) diff = true;
                // S12.1527: restrict to one MPG generation. vf3 under generation 6 and vf3 under
                // generation 10 are different variables sharing storage (rule cmlxxii), so a
                // history pooled across reloads is not a history of anything.
                static const long s_genOnly = [] {
                    const char *e = std::getenv("PS2X_VF3GEN");
                    return e != nullptr ? std::strtol(e, nullptr, 10) : -1L;
                }();
                if (s_genOnly >= 0 && (long)m_cachedCodeGeneration != s_genOnly) diff = false;
                if (diff)
                {
                    ++s_changes;
                    // S12.1522: report the pc of the pair that RAN, not m_state.pc, which has
                    // already advanced. The first version printed the following instruction and
                    // it decoded to MULA (an ACC write) -- an off-by-one that would have named
                    // the wrong instruction as the writer.
                    const uint32_t wrotePc = (m_state.pc >= 8u) ? (m_state.pc - 8u) : 0u;
                    if (s_changes <= 40ull)
                        std::fprintf(stderr,
                                     "\n[vf3w] change #%llu at pc=0x%X (pair %llu) vf3 = (%.4f, %.4f, %.4f, **%.4f**)"
                                     "  **gen=%llu** cyc=%llu upper=0x%08X lower=0x%08X\n",
                                     s_changes, wrotePc, s_pairs,
                                     (double)cur[0], (double)cur[1], (double)cur[2], (double)cur[3],
                                     (unsigned long long)m_cachedCodeGeneration,
                                     (unsigned long long)m_cycle, decoded.upper, decoded.lower);
                    std::memcpy(s_last, cur, sizeof(s_last));
                }
                if ((s_pairs % 2000000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[vf3w] pairs=%llu changes=%llu | vf3.w now %.4f\n",
                                 s_pairs, s_changes, (double)cur[3]);
                    std::fflush(stderr);
                }
            }
        }

        const bool wexT = (g_vuwex != 0);   // 12.3105
        const auto _wx0 = wexT ? std::chrono::steady_clock::now()
                               : std::chrono::steady_clock::time_point{};
        if (g_vuwex == 2)   // control: close the span before the work
        {   g_wexNs += (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _wx0).count();
            ++g_wexN; }
        if (hasUpperWrite)
        {
            const uint32_t latency =
                decoded.upperUsage.vfLatency != 0u
                    ? decoded.upperUsage.vfLatency
                    : decoded.upperUsage.latency;
            if (recompDid)
            {
                // 12.2790: the register was never written, so there is nothing to read back or
                // undo -- three memcpys and a restore removed per emitted write.
                queueVfWrite(upperWrite.reg, upperWrite.lanes, recompRes, latency);
            }
            else if (g_vublk3 ? tfast : traceFast(m_diffShadow))
            {   /* 12.3046: the value is already in m_state.vf -- no undo, no queue */ }
            else
            {
                std::memcpy(newUpperVf, m_state.vf[upperWrite.reg], sizeof(newUpperVf));
                std::memcpy(m_state.vf[upperWrite.reg], oldUpperVf, sizeof(oldUpperVf));
                queueVfWrite(upperWrite.reg, upperWrite.lanes, newUpperVf, latency);
            }
        }
        if (hasDistinctLowerWrite && (g_vublk3 ? tfast : traceFast(m_diffShadow)))
        {   /* 12.3046 */ }
        else if (hasDistinctLowerWrite)
        {
            std::memcpy(newLowerVf, m_state.vf[lowerWrite.reg], sizeof(newLowerVf));
            std::memcpy(m_state.vf[lowerWrite.reg], oldLowerVf, sizeof(oldLowerVf));
            const uint32_t latency = decoded.lowerUsage.vfLatency != 0u
                                         ? decoded.lowerUsage.vfLatency
                                         : decoded.lowerUsage.latency;
            queueVfWrite(lowerWrite.reg, lowerWrite.lanes, newLowerVf, latency);
        }
        if (decoded.upperUsage.accWrite != 0u && (g_vublk3 ? tfast : traceFast(m_diffShadow)))
        {   /* 12.3046 */ }
        else if (decoded.upperUsage.accWrite != 0u)
        {
            std::memcpy(newAcc, m_state.acc, sizeof(newAcc));
            std::memcpy(m_state.acc, oldAcc, sizeof(oldAcc));
            // ACC is forwarded to the next upper instruction. Its arithmetic
            // flags still use the normal four-cycle FMAC timeline.
            queueAccWrite(decoded.upperUsage.accWrite, newAcc,
                          vuAccLatency(kAccForwardLatency));
        }
        if (writtenVi != 0u && (g_vublk3 ? tfast : traceFast(m_diffShadow)))
        {   /* 12.3046: vi write stands */ }
        else if (writtenVi != 0u)
        {
            const int32_t newVi = m_state.vi[writtenVi];
            m_state.vi[writtenVi] = oldVi;
            const uint32_t latency =
                decoded.lowerUsage.viLatency != 0u
                    ? decoded.lowerUsage.viLatency
                    : decoded.lowerUsage.latency;
            queueViWrite(writtenVi, newVi, latency);
        }

        markPairWrites(decoded);
        if (g_vuwex == 1)   // 12.3105: close the span after the work
        {   g_wexNs += (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _wx0).count();
            ++g_wexN; }
        if (writtenVi != 0u && decoded.lowerUsage.delaysNextBranchRead)
            recordViWriteForBranch(writtenVi, oldVi);

        m_state.vf[0][0] = 0.0f;
        m_state.vf[0][1] = 0.0f;
        m_state.vf[0][2] = 0.0f;
        m_state.vf[0][3] = 1.0f;
        m_state.vi[0] = 0;

        uint32_t nextPc = m_state.pc + 8u;
        if (nextPc >= codeSize)
            nextPc = 0u;
        m_state.pc = nextPc;

        if (m_state.branchPending)
        {
            if (branchWasDue && m_state.branchDelay != 0u)
            {
                // A taken branch in the delay slot of another: one pair at the first target, then on to the second.
                m_state.pc = firstTarget & microAddressMask();
                m_state.branchDelay = 0u;
            }
            else if (m_state.branchDelay == 0u)
            {
                m_state.pc = m_state.branchTarget & microAddressMask();
                m_state.branchPending = false;
            }
            else
            {
                --m_state.branchDelay;
            }
        }

        const bool dHalt = decoded.dBit && m_state.dBitEnabled;
        const bool tHalt = decoded.tBit && m_state.tBitEnabled;
        const bool haltBit = dHalt || tHalt;
        const bool haltBranch = haltBit && decoded.lowerUsage.pipeline == PipelineBranch;

        if (m_state.haltAfterDelaySlot)
        {
            m_state.stoppedByD = m_pendingHaltD;
            m_state.stoppedByT = m_pendingHaltT;
            programEnded = true;
        }
        else if (m_state.ebit)
            programEnded = true;
        else if (haltBit && !haltBranch)
        {
            m_state.stoppedByD = dHalt;
            m_state.stoppedByT = tHalt;
            programEnded = true;
        }
        else if (decoded.eBit)
            m_state.ebit = true;
        else if (haltBranch)
        {
            m_state.haltAfterDelaySlot = true;
            m_pendingHaltD = dHalt;
            m_pendingHaltT = tHalt;
        }

        // 12.2793: phase 9 -- the per-pair cycle advance (commit + xgkick progress inside).
        if (g_vuphase == 9)
        {
            // 12.2793: advanceOneCycle calls progressXgkick, whose time is SUBTRACTED from the
            // VU1-only denominator (mscal - xgk). Timing it raw put xgkick in the numerator and
            // not the denominator -- the containment error of 12.2758/12.2774 in a third guise.
            // Subtract the xgk delta over the same interval so numerator and denominator agree.
            extern unsigned long long g_xgkNs;
            const auto _r0 = std::chrono::steady_clock::now();
            const unsigned long long _x0 = g_xgkNs;
            advanceOneCycle();
            const unsigned long long _d = (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _r0).count();
            const unsigned long long _xd = g_xgkNs - _x0;
            g_phaseNs += (_d > _xd) ? (_d - _xd) : 0ull;
            ++g_phaseN;
        }
        else
            if (g_vuphase == 9)
        {
            extern unsigned long long g_xgkNs;
            const auto _r0 = std::chrono::steady_clock::now();
            const unsigned long long _x0 = g_xgkNs;
            advanceOneCycle();
            const unsigned long long _d = (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _r0).count();
            const unsigned long long _xd = g_xgkNs - _x0;
            g_phaseNs += (_d > _xd) ? (_d - _xd) : 0ull;
            ++g_phaseN;
        }
        else if (g_vublk3 ? tfast : traceFast(m_diffShadow))
        {   // 12.3044: inline tick, walk deferred to trace exit
            // 12.3048: plus the statically known stall for this pair, if any. m_state.pc has
            // already advanced past the pair that ran, so index the pair that just executed.
            const uint32_t sIdx = (m_state.pc >= 8u) ? ((m_state.pc - 8u) / 8u) : 0u;
            // 12.3060: the static addition is retired -- the query above handles those pairs.
            (void)sIdx;
            ++m_cycle;
            m_state.cycles = m_cycle;
            m_commitDirty = true;
            if ((g_vubook & 1) == 0 || m_xgkick.active) progressXgkick();   // 12.3113
            g_traceDeferred = true;
            ++g_traceSkippedWalks;
        }
        else
        {
            if (g_traceDeferred)   // 12.3044: left the window -- settle the deferred walk
            { g_traceDeferred = false; ++g_traceBatches; commitReadyPipelines(); }
            advanceOneCycle();
        }
        // 12.3055c: gate the MEASUREMENT on the window bitmap, not g_inTrace -- g_inTrace
        // depends on g_traceDeferred, which only the fast path sets, so it is arm-dependent
        // and produced "auth n=0" rows that looked like the arms executing different pairs.
        if (g_vutracecyc)
        {   const uint32_t ci = (m_state.pc >= 8u) ? ((m_state.pc - 8u) / 8u) : 0u;
            if (ci < 2048u && g_traceWin[ci])
            {   const unsigned arm = m_diffShadow ? 1u : 0u;
                g_tcCyc[arm][ci] += (unsigned long long)(m_cycle - g_pairC0);
                ++g_tcN[arm][ci]; } }
        if (programEnded)
            break;
    }

    if (g_traceDeferred)   // 12.3044: never leave an invocation with a deferred walk
    { g_traceDeferred = false; ++g_traceBatches; commitReadyPipelines(); }
    if (programEnded)
    {
        flushPipelines();
        m_state.ebit = false;
        m_state.haltAfterDelaySlot = false;
        m_pendingHaltD = false;
        m_pendingHaltT = false;
    }
    m_state.cycles = m_cycle;
    if (useVuRounding && previousRoundingMode != -1)
        std::fesetround(previousRoundingMode);
    if (g_vucensus)
    {
        const unsigned long long dc = (unsigned long long)(m_cycle - vuCycles0);
        g_cCycles.fetch_add(dc, std::memory_order_relaxed);
        const unsigned long long r = g_cRuns.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        if ((r % 20000ull) == 0ull)
        {
            const double pr = (double)g_cPairsTot.load(std::memory_order_relaxed);
            const double cy = (double)g_cCycles.load(std::memory_order_relaxed);
            std::fprintf(stderr, "\n[vucyc] runs=%llu pairs=%.0f cycles=%.0f -> %.2f cycles/pair\n",
                         r, pr, cy, pr > 0.0 ? cy / pr : 0.0);
            std::fflush(stderr);
        }
    }
}

void ps2xDumpVuProg() { static bool once = false; if (!once) { once = true; ps2xDumpVuKnobs(); } dumpProg(); }
