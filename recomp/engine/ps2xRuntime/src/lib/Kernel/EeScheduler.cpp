#include "runtime/savestate_io.h"
#include "runtime/ps2_selftime.h"
#include "runtime/pace.h"
#include <functional>
#include <chrono>
#include <atomic>
#include <thread>
#include <unordered_map>
#include "runtime/ee_scheduler.h"
#include "ps2x/iop/frame_clock.h"

#include "ps2_log.h"
#include "ps2_runtime_macros.h"

#include <algorithm>
#include <cassert>
#include <cstring>
#include <limits>
#include <map>      // PLAN 12.1795: invocation-stack exhaustion census
#include <cstdio>
#include <sstream>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

// Defined in Kernel/Stubs/SIF.cpp. Declared here rather than including SIF.h, which drags in the
// whole ps2_stubs surface for one call. NOTE the enclosing namespace: this MUST match the
// definition's namespace exactly -- a mismatched extern is a different symbol that links only if
// something else happens to define it (LNK2019 otherwise).
namespace ps2_stubs
{
    void deliverPendingEeSifCmdAcks(uint8_t *rdram, PS2Runtime *runtime);
    void beginSifAckFrame();
}

namespace
{
    constexpr int KE_OK = 0;
    constexpr int KE_ERROR = -1;
    constexpr int KE_ILLEGAL_PRIORITY = -403;
    constexpr int KE_ILLEGAL_THID = -406;
    constexpr int KE_UNKNOWN_THID = -407;
    constexpr int KE_UNKNOWN_SEMID = -408;
    constexpr int KE_UNKNOWN_EVFID = -409;
    constexpr int KE_DORMANT = -413;
    constexpr int KE_NOT_DORMANT = -414;
    constexpr int KE_NOT_SUSPEND = -415;
    constexpr int KE_NOT_WAIT = -416;
    constexpr int KE_RELEASE_WAIT = -418;
    constexpr int KE_SEMA_ZERO = -419;
    constexpr int KE_SEMA_OVF = -420;
    constexpr int KE_EVF_COND = -421;
    constexpr int KE_WAIT_DELETE = -425;

    constexpr uint32_t WEF_OR = 0x01u;
    constexpr uint32_t WEF_CLEAR = 0x10u;
    constexpr uint32_t WEF_CLEAR_ALL = 0x20u;
    constexpr auto kVBlankPeriod = std::chrono::microseconds(16667);
    constexpr auto kVBlankDuration = std::chrono::microseconds(500);
    constexpr uint64_t kAlarmTickMicroseconds = 64u;
    constexpr uint32_t kDebugPublishDispatchInterval = 4096u;

    constexpr uint64_t microsecondsToEeCycles(uint64_t microseconds)
    {
        return (microseconds * EeScheduler::kEeClockHz + 999999ull) / 1000000ull;
    }

    constexpr uint64_t kVBlankPeriodCycles = microsecondsToEeCycles(16667u);
    constexpr uint64_t kVBlankDurationCycles = microsecondsToEeCycles(500u);
    constexpr uint64_t kAlarmTickCycles = microsecondsToEeCycles(kAlarmTickMicroseconds);

    template <typename Map>
    int allocatePositiveId(int &nextId, const Map &objects)
    {
        const int first = std::max(1, nextId);
        int candidate = first;
        do
        {
            if (!objects.contains(candidate))
            {
                nextId = (candidate == std::numeric_limits<int>::max()) ? 1 : candidate + 1;
                return candidate;
            }
            candidate = (candidate == std::numeric_limits<int>::max()) ? 1 : candidate + 1;
        } while (candidate != first);
        return 0;
    }
}

// Semaphores created with max_count == 0, which createSemaphore used to reject with -1.
// Declared HERE rather than beside the other counters at the bottom of the file: its use in
// createSemaphore() is ~870 lines above those, and a counter that does not compile is a
// counter that tempts you to drop it and keep the fix unmeasured.
std::atomic<uint64_t> g_eeSemaZeroMaxAccepted{0u};
uint64_t g_guestCallCount = 0ull;
// ===== PLAN 12.2627: TIME THE GUEST CALL =====
// 12.2626 measured the non-raster frame at 21.4 ms with VU1 accounting for only 4.0 ms, leaving
// ~17.4 ms completely unattributed. 12.2243 counted these calls but refused to time them, on the
// grounds (12.2214) that a steady_clock pair cannot honestly time a short operation and nobody knew
// whether these were short. They are NOT short: 942 calls/present against a 17.4 ms remainder is
// ~18.5 us each, where a ~40 ns clock pair is 0.2%. So the objection is now answered and the
// measurement is legitimate. Gated regardless.
uint64_t g_eeCallNs = 0ull;
uint64_t g_eeCallNoRasNs = 0ull;   // 12.2804
// 12.2685: slowest single guest call in the current frame and its entry pc. eeCall is a stopwatch at
// this boundary -- the one instrument the hitch has not contradicted (12.2684, 12.2656).
unsigned long long g_maxCallNs = 0ull; uint32_t g_maxCallPc = 0u; unsigned long long g_callsOver1ms = 0ull;
// 12.2630: the live guest context, for the sampling profiler. 12.2629 established that edge
// instrumentation cannot work here -- the recompiler emits BOTH direct calls and dispatchGuestBranch
// calls, and a profiler that sees one form reports the other's callees as self time.
std::atomic<R5900Context *> g_sampCtx{nullptr};
std::atomic<uint8_t *> g_sampRdram{nullptr};   // 12.2653
// 12.2659: is the thread RESUMED at 0x0012C760, or does it only ever enter at 0x0012C740?
// 12.2658 showed registerFunction counts entries only, and generated functions are re-enterable at
// any instruction (12.2628's switch-per-instruction), so entry count != execution count.
unsigned long long g_resume12C760 = 0ull, g_resume12C740 = 0ull, g_resumeOther = 0ull;
// ===== PLAN 12.2678: YIELD OUT OF TIGHT WAIT LOOPS =====
// 12.2677: the wait for the vertical blank (WaitForVBlank 12c740) is 16.70% of field guest time and burns its whole slice. Its body is
// provably side-effect free -- one load, two writes to $v0 that it recomputes every iteration, and
// a branch (verified in the generated source) -- and it ALREADY yields here via eeCheckpointDue.
// So yielding sooner cannot change what the guest computes, only when it observes the flag.
// Counts consecutive checkpoint calls within one guest invocation; reset on each dispatch.
unsigned long long g_ckptStreak = 0ull, g_spinYields = 0ull;
const unsigned long long g_spinYieldAt = [] {
    const char *e = std::getenv("PS2X_SPINYIELD");
    return (e == nullptr || e[0] == '0') ? 0ull : (unsigned long long)std::atoll(e);
}();
// 12.2634: how much does the pacing wait OVERSHOOT its deadline? kVBlankPeriod is 16667 us, yet
// 12.2633 measured the floor at ~17.5 ms. If the gap is condition-variable wake latency (Windows
// timer granularity), it is recoverable with a hybrid wait; if the deadline chain itself is spaced
// wider than 16.667 ms, it is not. Measure rather than assume.
// The game's vertical blanks, 60 a second when it keeps up. The window's loop waits for the next one, so there is one clock.
std::atomic<uint64_t> g_eeVBlanks{0ull}; static uint64_t s_vblankEnds = 0ull;
int playerBeats(bool plain); void playerBeat(uint8_t *ram); void playerVBlank();      // player_view.cpp
static std::mutex s_vblankMutex; static std::condition_variable s_vblankCv;
uint64_t ps2VBlankEnds() { std::lock_guard lock(s_vblankMutex); return s_vblankEnds; }
uint64_t ps2WaitVBlank(uint64_t seen, int maxMs)
{
    std::unique_lock lock(s_vblankMutex);
    s_vblankCv.wait_for(lock, std::chrono::milliseconds(maxMs), [&] { return s_vblankEnds != seen; });
    return s_vblankEnds;
}
// Fast-forward: the game's frames follow each other this many times faster than on the console. PS2X_SPEED=N, or hold F6.
std::atomic<int> g_gameSpeed{[] { const char *e = std::getenv("PS2X_SPEED"); const int n = e ? std::atoi(e) : 1; return n < 1 ? 1 : n > 16 ? 16 : n; }()};
int playerSetting(const char *name, int otherwise);             // player_menu.cpp
// PS2X_QUICKSTART=N: the first N ticks (logos and poem) run as fast as they can behind a black window, and Start is tapped, which passes over
// what can be passed over. On the title menu Start does nothing. Not when a saved state is loaded.
std::atomic<bool> g_quickStart{false}, g_quickTap{false};
static void quickStart(uint64_t tick)
{
    static const uint64_t s_ticks = [] { const char *e = std::getenv("PS2X_QUICKSTART"); return e && !std::getenv("PS2X_LOADSTATE") && playerSetting("logos", 0) == 0 ? std::strtoull(e, nullptr, 10) : 0ull; }();
    static bool s_over = s_ticks == 0u; if (s_over) return;
    if (tick >= s_ticks) { s_over = true; g_quickStart = g_quickTap = false; g_gameSpeed = 1; return; }
    if (!g_quickStart) { g_quickStart = true; g_gameSpeed = 16; }
    g_quickTap = tick % 16u < 6u;
}
std::atomic<uint64_t> g_pacingWaitNs{0ull}, g_eventWaitNs{0ull};
// Going through a door the picture turns black and the number of the room changes, within a few ticks of each other. Until the new room
// appears the game only loads, one piece per tick, so the clock is let go (g_loading) and the pause is as short as the computer can make it.
// Black pictures in the story have no new room and keep their length. PS2X_FASTLOAD=0: as long as on the console.
// PS2X_LOADLOG=1 tells how long each black pause took.
std::atomic<bool> g_loading{false};
std::atomic<uint64_t> g_discBytes{0ull}; extern std::atomic<uint32_t> g_blackPictures;
bool playerLoadsFast();                                         // player_menu.cpp
static void watchLoading(uint64_t tick, const uint8_t *ram)
{
    static const bool on = std::getenv("PS2X_LOADLOG") != nullptr; const bool fast = playerLoadsFast();
    static uint64_t from = 0u, bytes = 0u, idleNs = 0u, last = 0u; static std::chrono::steady_clock::time_point t0; const auto now = std::chrono::steady_clock::now();
    const bool black = g_blackPictures != 0u; const uint64_t disc = g_discBytes;
    if (disc - last > 65536u) { std::fprintf(stderr, "\n[load] tick %llu read %llu KB%s\n", (unsigned long long)tick, (unsigned long long)(disc - last) >> 10, black ? " (black)" : ""); } last = disc;
    // [37fe78] = the room that is shown, number in the low ten bits of +4.
    uint32_t scene, room = 0xFFFFu; std::memcpy(&scene, ram + 0x37fe78u, 4); if (scene >= 0x100000u && scene < 0x2000000u - 8u) { std::memcpy(&room, ram + scene + 4u, 4); room &= 0x3FFu; }
    static uint32_t roomWas = 0u; static uint64_t changed = 0u; const bool now0 = room != roomWas; if (now0) changed = tick;
    g_loading = fast && black && changed != 0u && tick - changed < 120u;
    if (!on) { roomWas = room; return; }
    if (now0) { std::fprintf(stderr, "\n[load] tick %llu room %x -> %x%s\n", (unsigned long long)tick, roomWas, room, black ? " (black)" : ""); roomWas = room; }
    if (black && from == 0u) { from = tick; bytes = disc; t0 = now; idleNs = g_eventWaitNs + g_pacingWaitNs; }
    if (!black && from != 0u)
    {
        std::fprintf(stderr, "\n[load] black from tick %llu: %llu ticks, %.0f ms, %.0f ms of it waiting, %llu KB read\n", (unsigned long long)from, (unsigned long long)(tick - from),
                     std::chrono::duration<double, std::milli>(now - t0).count(), (double)(g_eventWaitNs + g_pacingWaitNs - idleNs) / 1e6, (unsigned long long)(disc - bytes) >> 10); std::fflush(stderr); from = 0u;
    }
}
unsigned long long g_pacingOvershootNs = 0ull, g_pacingOvershootN = 0ull, g_pacingEarlyN = 0ull;
// 12.2634: HYBRID PACING WAIT. The CV wait overshoots by ~0.75 ms every time (measured), which is
// the whole 17.50 vs 16.667 gap. Sleep to (deadline - slack), then spin the remainder with the lock
// RELEASED so a producer can still signal. Off by default.
const bool g_paceSpin = [] {
    const char *e = std::getenv("PS2X_PACESPIN");
    return e != nullptr && e[0] != '0';
}();
// 12.2628: per-guest-address attribution. context.pc is the address the function was resolved from,
// so every key here maps back to a real routine via ps2recomp_lookup_function. ~934 calls/present
// against ~22 us each means a map lookup is ~0.2% -- affordable, and gated anyway.
// 12.2831: EXCLUSIVE time. 12.2830 showed the existing profile is inclusive -- its entries sum to
// wall-clock, so it ranks callers rather than costs. Standard child-time accounting, plus the
// thread-local raster counter from 12.2828 so guest work is separated from rasterisation it drives.
// 12.3122: `exclNoRas` subtracts nested EE calls and raster, but still contains every OTHER
// device cost the function triggers. `self` rides the 12.3121 SelfScope chain, so it also
// subtracts mscal, vif, store32, arbDrain and directSubmit: guest EE instructions, nothing else.
struct EeProfEntry { uint64_t ns; uint64_t calls; uint64_t excl; uint64_t exclNoRas; uint64_t self; };
thread_local uint64_t g_eeChildNs = 0ull;
thread_local uint64_t g_eeChildRasNs = 0ull;
std::unordered_map<uint32_t, EeProfEntry> g_eeProf;
const bool g_eeCallTime = [] {
    const char *e = std::getenv("PS2X_EECALLTIME");
    return e != nullptr && e[0] != '0';
}();
std::atomic<uint64_t> g_eventWaitCount{0ull};

// ===== PLAN 12.2280: DETERMINISTIC MODE =====
// 12.2279 proved the port is nondeterministic: identical exe, identical env, 1.3% different pixels
// drawn. The cause is that events fire on BOTH a cycle deadline and a WALL-CLOCK deadline, so guest
// control flow depends on how fast the host happened to be. That taxes every measurement -- effects
// under ~2-3% are not separable from it, and 12.2273's hash gate can be voided by it outright.
// PS2X_DETERMINISTIC=1 drops the wall-clock half: events fire purely on deadlineCycle <= m_eeCycle.
// The guest then sees a clock that advances only with emulated work, which is reproducible.
// SIDE EFFECT, and it is the point: with no host deadline there is nothing to pace against, so the
// port runs flat out. That is what a benchmark wants and NOT what a player wants -- this is a
// measurement mode, never a shipping default (rule S12.1479: a diagnostic that diverges from the
// model is never a baseline).
bool EeDeterministic()
{
    static const bool on = []() {
        const char *e = std::getenv("PS2X_DETERMINISTIC");
        const bool v = (e != nullptr && e[0] != '0');
        if (v) { std::fprintf(stderr, "[determ] wall-clock event gating DISABLED -- reproducible, unpaced\n");
                 std::fflush(stderr); }
        return v;
    }();
    return on;
}
std::atomic<uint64_t> g_pacingWaitCount{0ull};

EeScheduler::EeScheduler(PS2Runtime &runtime)
    : m_runtime(runtime)
{
}

EeScheduler::~EeScheduler()
{
    requestStop();
}

void EeScheduler::reset(uint8_t *rdram, const R5900Context &mainContext)
{
    m_executorThread = std::this_thread::get_id();
    m_rdram = rdram;
    m_readyQueues = {};
    m_threads.clear();
    m_semaphores.clear();
    m_eventFlags.clear();
    m_alarms.clear();
    m_intcHandlers.clear();
    m_dmacHandlers.clear();
    m_nextThreadId = kFirstThreadId;
    m_nextInvocationThreadId = -1;
    m_nextSemaphoreId = 1;
    m_nextEventFlagId = 1;
    m_nextAlarmId = 1;
    m_nextIntcHandlerId = 1;
    m_nextDmacHandlerId = 1;
    m_intcHeadOrder = 0;
    m_intcTailOrder = 1000;
    m_dmacHeadOrder = 0;
    m_dmacTailOrder = 1000;
    m_enabledIntcMask = 0xFFFFFFFFu;
    m_enabledDmacMask = 0xFFFFFFFFu;
    m_currentThreadId = 0;
    m_rescheduleRequested = false;
    m_timeSliceExpired = false;
    m_insideInterrupt = false;
    m_pendingEeTimerInterrupts = 0u;
    m_eeCycle = 0u;
    m_sliceEndCycle = kDefaultTimeSliceCycles;
    m_stopRequested.store(false, std::memory_order_release);
    m_checkpointPending.store(false, std::memory_order_release);
    m_debugPublishCountdown = 0u;
    {
        std::lock_guard lock(m_eventMutex);
        m_events.clear();
        m_deadlines.clear();
        m_pendingInvocations.clear();
    }
    m_eventSequence = 0;
    m_invocationSequence = 0;
    m_vsyncTick = 0;
    m_vsyncFlagAddress = 0;
    m_vsyncTickAddress = 0;
    m_gsVSyncCallback = 0;
    m_gsVSyncCallbackGp = 0;
    m_gsVSyncCallbackSp = 0;
    m_runtime.memory().gs().vsyncTick.store(0u, std::memory_order_release);
    m_runtime.memory().resetEeTimers();

    GuestThread main{};
    main.id = kMainThreadId;
    main.context = mainContext;
    main.entry = mainContext.pc;
    // $sp is live execution state, not the stable initial stack descriptor
    // returned by ReferThreadStatus. SetupThread records that metadata.
    main.stack = 0u;
    main.gp = getRegU32(&mainContext, 28);
    main.initialPriority = 0;
    main.currentPriority = 0;
    main.status = EeThreadStatus::Ready;
    m_threads.emplace(main.id, std::move(main));
    m_readyQueues[0].push_back(kMainThreadId);
    scheduleEvent(m_eeCycle + kVBlankPeriodCycles,
                  std::chrono::steady_clock::now() + kVBlankPeriod,
                  EeEvent{EeEventType::VBlankStart, 0, 0});
    publishSnapshot();
}

void EeScheduler::run()
{
    assertExecutor();
    ps2SetGuestFloatMode();
    m_running.store(true, std::memory_order_release);

    while (!m_stopRequested.load(std::memory_order_acquire))
    {
        processPendingEvents();
        if (m_stopRequested.load(std::memory_order_acquire))
        {
            break;
        }
        if (saveStatePoll(*this))                               // a state was loaded: start over with its threads
        {
            continue;
        }

        if (m_currentThreadId == 0)
        {
            GuestThread *next = selectReady();
            if (!next && m_pendingInvocations.empty())
            {
                publishSnapshot();
                waitForEvent();
                continue;
            }
            if (next)
            {
                makeRunning(*next);
            }
            else
            {
                GuestThread *owner = &acquireInvocationThread();
                GuestInvocation invocation = std::move(m_pendingInvocations.front());
                m_pendingInvocations.pop_front();
                owner->status = EeThreadStatus::Running;
                m_currentThreadId = owner->id;
                renewTimeSlice();
                // Always a stack of its own, as below: the handler's registered $sp is that of the thread that installed it,
                // and that thread's frames are still there while it waits (cold start: main returned to 0x909600).
                SET_GPR_U32(&invocation.context, 29, invocationStackTop());
                owner->invocations.push_back(std::move(invocation));
            }
        }

        GuestThread *running = currentThread();
        assert(running != nullptr);
        if (running->resumeCompletion)
        {
            auto completion = std::move(running->resumeCompletion);
            running->resumeCompletion = {};
            try
            {
                completion(running->activeContext());
            }
            catch (const EeDispatcherTransfer &)
            {
            }
            if (m_currentThreadId == 0)
            {
                continue;
            }
        }
        R5900Context &context = running->activeContext();
        if (m_debugPublishCountdown == 0u)
        {
            copyMainContextToRuntime();
            publishSnapshot();
            m_debugPublishCountdown = kDebugPublishDispatchInterval - 1u;
        }
        else
        {
            --m_debugPublishCountdown;
        }

        m_runtime.m_debugPc.store(context.pc, std::memory_order_relaxed);
        m_runtime.m_debugRa.store(getRegU32(&context, 31), std::memory_order_relaxed);
        m_runtime.m_debugSp.store(getRegU32(&context, 29), std::memory_order_relaxed);
        m_runtime.m_debugGp.store(getRegU32(&context, 28), std::memory_order_relaxed);

        if (context.pc == 0u)
        {
            if (!running->invocations.empty())
            {
                GuestInvocation completed = std::move(running->invocations.back());
                running->invocations.pop_back();
                if (completed.onComplete)
                {
                    try
                    {
                        completed.onComplete(completed.context, running->activeContext());
                    }
                    catch (const EeDispatcherTransfer &)
                    {
                    }
                }
                continue;
            }
            makeDormant(*running);
            m_currentThreadId = 0;
            continue;
        }

        if (!m_pendingInvocations.empty())
        {
            GuestInvocation invocation = std::move(m_pendingInvocations.front());
            m_pendingInvocations.pop_front();
            // ⚠ UNCONDITIONAL. This was `if ($sp == 0)`, so an invocation whose context
            // was copied from a running thread kept THAT THREAD'S $sp and built its
            // frames on the thread's stack.
            //
            // Measured (PLAN 12.995): main ran at $sp=0x01FFFEE0 while an invocation
            // (ra=0) ran at $sp=0x01FFFF00 -- INSIDE main's frame (0x1FFFEE0..0x1FFFF60).
            // Both wrote only within their own frames, yet the invocation's sp+0x40/+0x50
            // land on main's sp+0x60/+0x70 -- the saved $ra slot. Main then returned to a
            // zeroed $ra and the boot ended.
            //
            // An invocation must never inherit a stack it does not own; that is exactly
            // what invocationStackTop() exists to provide (rule dcxl).
            if (true)
            {
                SET_GPR_U32(&invocation.context, 29, invocationStackTop());
            }
            running->invocations.push_back(std::move(invocation));
            continue;
        }

        if (!m_runtime.hasFunction(context.pc))
        {
            if (!running->invocations.empty())
            {
                context.pc = 0u;
            }
            else
            {
                m_runtime.reportMissingFunction(m_rdram,
                                                &context,
                                                context.pc,
                                                context.pc,
                                                PS2Runtime::GuestBranchKind::DirectJump,
                                                "EE scheduler");
                makeDormant(*running);
                m_currentThreadId = 0;
            }
            continue;
        }
        PS2Runtime::RecompiledFunction function = m_runtime.lookupFunction(context.pc);

        if (checkpointDue(kGuestDispatchCycles))
        {
            continue;
        }

        try
        {
            m_insideInterrupt = !running->invocations.empty() && running->invocations.back().kind == GuestInvocationKind::Interrupt;
            m_guestExecuting.store(true, std::memory_order_release);
            // ===== [guestcalls] PLAN 12.2243 =====
            // 12.2241: at pixels/present = 0 the port still needs 29.3 ms/present, so a free
            // rasteriser does not reach 60 Hz and the non-GS path is now a first-class target.
            // This is where every recompiled guest function is invoked. COUNT before timing:
            // 12.2214 established that a steady_clock pair (~20 ns x2) cannot honestly time a
            // short operation, and whether these calls are short is exactly what is unknown.
            // Plain non-atomic ++ -- the scheduler is single-threaded per 12.1281 -- so this is
            // one increment on a path whose body is an entire recompiled function.
            if (context.pc == 0x0012C760u)      ++g_resume12C760;
            else if (context.pc == 0x0012C740u) ++g_resume12C740;
            else                               ++g_resumeOther;
            g_ckptStreak = 0ull;   // 12.2678: new invocation, new streak
            // 12.2867: publish the EE thread's identity so RasterScope can tell whether the
            // rasterisation it is timing is the EE thread's own (which freezes context.pc and
            // poisons the sampler) or a submit thread's (which does not).
            {
                extern std::atomic<unsigned long long> g_eeThreadTag;
                const unsigned long long tag = (unsigned long long)
                    std::hash<std::thread::id>{}(std::this_thread::get_id());
                if (g_eeThreadTag.load(std::memory_order_relaxed) != tag)
                    g_eeThreadTag.store(tag, std::memory_order_relaxed);
            }
            g_sampCtx.store(&context, std::memory_order_relaxed);
            g_sampRdram.store(m_rdram, std::memory_order_relaxed);
            ++g_guestCallCount;
            if (g_eeCallTime)
            {
                const uint32_t profPc = context.pc;   // capture BEFORE the call mutates it
                // 12.2804: eeCall reads 120 ms against a 23 ms non-raster budget because guest
                // code triggers rasterisation inside it. Subtract the raster delta over the same
                // interval so the figure is comparable to the non-raster budget -- the technique
                // 12.2759 validated for VU1 and 12.2793 needed again for advanceOneCycle.
                // 12.2828: thread-local, so the delta is rasterisation done INSIDE this call
                // on this thread -- not another thread's concurrent progress (12.2804's zero).
                extern thread_local unsigned long long g_rasterNsTL;
                const unsigned long long r0 = g_rasterNsTL;
                const uint64_t parentChild = g_eeChildNs;
                const uint64_t parentChildRas = g_eeChildRasNs;
                g_eeChildNs = 0ull;
                g_eeChildRasNs = 0ull;
                const auto t0 = std::chrono::steady_clock::now();
                EeProfEntry &peSelf = g_eeProf[profPc];   // 12.3122: unordered_map refs are stable
                const uint64_t _selfBefore = peSelf.self;
                { ps2x::SelfScope _eeself(&peSelf.self);
                  function(m_rdram, &context, &m_runtime); }
                // 12.3125: 0x0012C760 is the guest's VSYNC SPIN (12.3124). It waits on a
                // 16.667 ms HOST timer, so it is wall-clock time, not compute, and leaving it
                // in the budget makes the metric absorb every win elsewhere. Counted here so
                // it can be subtracted.
                if (profPc == 0x0012C760u)
                {
                    extern unsigned long long g_vsyncWaitNs;
                    g_vsyncWaitNs += (peSelf.self - _selfBefore);
                }
                const uint64_t dns = (uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(
                                  std::chrono::steady_clock::now() - t0).count();
                g_eeCallNs += dns;
                const unsigned long long rd = g_rasterNsTL - r0;
                extern uint64_t g_eeCallNoRasNs;
                g_eeCallNoRasNs += (dns > rd) ? (dns - rd) : 0ull;
                // 12.2829: print the RAW counters from where they are incremented --
                // bypassing the extern and the [hitch] format string, both of which are still
                // candidates for the exact-0.00 in 12.2804 and 12.2828.
                {
                    static unsigned long long s_n = 0ull;
                    if ((++s_n % 200000ull) == 0ull)
                        std::fprintf(stderr,
                            "[eeraw] calls=%llu eeCallNs=%llu noRasNs=%llu lastDns=%llu lastRd=%llu\n",
                            s_n, (unsigned long long)g_eeCallNs,
                            (unsigned long long)g_eeCallNoRasNs,
                            (unsigned long long)dns, (unsigned long long)rd);
                }
                if (dns > g_maxCallNs) { g_maxCallNs = dns; g_maxCallPc = profPc; }
                if (dns > 1000000ull) ++g_callsOver1ms;
                const uint64_t ownRas = (rd > g_eeChildRasNs) ? (rd - g_eeChildRasNs) : 0ull;
                const uint64_t excl   = (dns > g_eeChildNs) ? (dns - g_eeChildNs) : 0ull;
                EeProfEntry &pe = g_eeProf[profPc];
                pe.ns += dns;
                pe.excl += excl;
                pe.exclNoRas += (excl > ownRas) ? (excl - ownRas) : 0ull;
                ++pe.calls;
                g_eeChildNs    = parentChild + dns;
                g_eeChildRasNs = parentChildRas + rd;
                if ((g_guestCallCount % 200000ull) == 0ull)
                {
                    std::vector<std::pair<uint32_t, EeProfEntry>> v(g_eeProf.begin(), g_eeProf.end());
                    std::sort(v.begin(), v.end(), [](const std::pair<uint32_t, EeProfEntry> &x,
                                                     const std::pair<uint32_t, EeProfEntry> &y)
                              { return x.second.exclNoRas > y.second.exclNoRas; });
                    double tot = 0.0;
                    for (const auto &e : v) tot += (double)e.second.exclNoRas;
                    std::fprintf(stderr, "\n[eeprof] calls=%llu distinct=%zu total=%.1f ms\n",
                                 (unsigned long long)g_guestCallCount, v.size(), tot / 1.0e6);
                    for (size_t i = 0; i < v.size() && i < 20u; ++i)
                        std::fprintf(stderr, "  pc=0x%08X  %8.1f ms  %6.1f%%  calls=%llu  avg=%.1f us  SELF=%8.1f ms\n",
                                     v[i].first, (double)v[i].second.exclNoRas / 1.0e6,
                                     100.0 * (double)v[i].second.exclNoRas / (tot > 0.0 ? tot : 1.0),
                                     (unsigned long long)v[i].second.calls,
                                     (double)v[i].second.exclNoRas / 1.0e3 / (double)v[i].second.calls,
                                     (double)v[i].second.self / 1.0e6);
                    std::fflush(stderr);
                }
            }
            else
                function(m_rdram, &context, &m_runtime);
            g_sampCtx.store(nullptr, std::memory_order_relaxed);
            m_guestExecuting.store(false, std::memory_order_release);
            m_insideInterrupt = false;
        }
        catch (const EeDispatcherTransfer &)
        {
            m_guestExecuting.store(false, std::memory_order_release);
            m_insideInterrupt = false;
        }
        catch (...)
        {
            m_guestExecuting.store(false, std::memory_order_release);
            m_running.store(false, std::memory_order_release);
            publishSnapshot();
            throw;
        }

        processPendingEvents();
        if (m_rescheduleRequested && m_currentThreadId != 0)
        {
            GuestThread *preempted = currentThread();
            assert(preempted != nullptr);
            // [suspend] -- catch the MOMENT a thread is requeued at a pc that is not a
            // function entry. That thread is already doomed: nothing here validates the
            // pc, so the failure only surfaces much later at :267 as
            // `missing-target ... op=EE scheduler`, by which time the path that produced
            // the bad pc is long gone. Logging at the transition is the difference
            // between "a thread died at 0x26ed00" and "THIS is what suspended it there".
            {
                const R5900Context &pc_ctx = preempted->activeContext();
                if (!m_runtime.hasFunction(pc_ctx.pc))
                {
                    static std::atomic<uint32_t> s_n{0};
                    if (s_n.fetch_add(1u, std::memory_order_relaxed) < 24u)
                    {
                        std::cerr << "[suspend] BAD-PC id=" << preempted->id
                                  << " pc=0x" << std::hex << pc_ctx.pc
                                  << " ra=0x" << getRegU32(&pc_ctx, 31)
                                  << " sp=0x" << getRegU32(&pc_ctx, 29) << std::dec
                                  << " sliceExpired=" << (m_timeSliceExpired ? 1 : 0)
                                  << " invocations=" << preempted->invocations.size()
                                  << " insideIrq=" << (m_insideInterrupt ? 1 : 0)
                                  << std::endl;
                    }
                }
            }
            enqueueReady(*preempted, !m_timeSliceExpired);
            m_currentThreadId = 0;
            m_rescheduleRequested = false;
            m_timeSliceExpired = false;
        }
    }

    m_guestExecuting.store(false, std::memory_order_release);
    m_running.store(false, std::memory_order_release);
    copyMainContextToRuntime();
    publishSnapshot();
}

void EeScheduler::requestStop()
{
    m_stopRequested.store(true, std::memory_order_release);
    m_checkpointPending.store(true, std::memory_order_release);
    m_eventCv.notify_all();
}

void EeScheduler::postEvent(EeEvent event)
{
    if (event.type == EeEventType::Stop)
    {
        requestStop();
        return;
    }

    {
        std::lock_guard lock(m_eventMutex);
        m_events.push_back(event);
        m_checkpointPending.store(true, std::memory_order_release);
    }
    m_eventCv.notify_one();
}

bool EeScheduler::checkpointDue(uint32_t cycles) noexcept
{
    accountCycles(cycles);
    // 12.2678: a loop that has spun this many times without the scheduler regaining control is
    // waiting, not computing. Yield so the time becomes idle instead of work.
    if (g_spinYieldAt != 0ull && ++g_ckptStreak >= g_spinYieldAt)
    {
        g_ckptStreak = 0ull;
        ++g_spinYields;
        return true;
    }

    if (m_checkpointPending.load(std::memory_order_acquire) ||
        m_stopRequested.load(std::memory_order_acquire))
    {
        return true;
    }

    const uint64_t nextEventCycle = m_nextDeadlineCycle.load(std::memory_order_acquire);
    if (nextEventCycle != 0u && m_eeCycle >= nextEventCycle)
    {
        m_checkpointPending.store(true, std::memory_order_release);
        return true;
    }

    if (m_eeCycle < m_sliceEndCycle)
    {
        return false;
    }

    const GuestThread *running = currentThread();
    if (running != nullptr && hasReadyAtOrAbovePriority(running->currentPriority))
    {
        m_rescheduleRequested = true;
        m_timeSliceExpired = true;
        return true;
    }

    renewTimeSlice();
    return false;
}

void EeScheduler::accountCycles(uint32_t cycles) noexcept
{
    const uint64_t elapsed = std::max<uint64_t>(1u, cycles);
    m_eeCycle += elapsed;
    m_pendingEeTimerInterrupts |= m_runtime.memory().advanceEeTimers(elapsed);
    if (m_pendingEeTimerInterrupts != 0u)
    {
        m_checkpointPending.store(true, std::memory_order_release);
    }
}

bool EeScheduler::isExecutingGuest() const noexcept
{
    return m_guestExecuting.load(std::memory_order_acquire);
}

void EeScheduler::setupCurrentThread(uint32_t stack, uint32_t stackSize, uint32_t gp)
{
    assertExecutor();
    GuestThread *target = currentThread();
    if (!target)
    {
        return;
    }

    target->stack = stack;
    target->stackSize = stackSize;
    target->gp = gp;
    publishSnapshot();
}

int EeScheduler::createThread(const EeThreadCreateParams &params)
{
    assertExecutor();
    if (params.priority < 1 || params.priority >= kPriorityCount)
    {
        return KE_ILLEGAL_PRIORITY;
    }

    const int id = allocateThreadId();
    if (id == 0)
    {
        return KE_ERROR;
    }

    GuestThread thread{};
    thread.id = id;
    thread.entry = params.entry;
    thread.stack = params.stack;
    thread.stackSize = params.stackSize;
    thread.gp = params.gp;
    thread.attr = params.attr;
    thread.option = params.option;
    thread.initialPriority = params.priority;
    thread.currentPriority = params.priority;
    thread.status = EeThreadStatus::Dormant;
    m_threads.emplace(id, std::move(thread));
    publishSnapshot();
    return id;
}

int EeScheduler::deleteThread(int id, uint32_t &ownedStack)
{
    assertExecutor();
    ownedStack = 0;
    if (id <= kMainThreadId)
    {
        return KE_ILLEGAL_THID;
    }
    auto it = m_threads.find(id);
    if (it == m_threads.end())
    {
        return KE_UNKNOWN_THID;
    }
    if (it->second.status != EeThreadStatus::Dormant)
    {
        return KE_NOT_DORMANT;
    }
    if (it->second.ownsStack)
    {
        ownedStack = it->second.stack;
    }
    m_threads.erase(it);
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::startThread(int id, uint32_t arg, const R5900Context &caller, bool interruptSafe)
{
    assertExecutor();
    GuestThread *target = thread(id);
    if (!target)
    {
        return KE_UNKNOWN_THID;
    }
    if (target->status != EeThreadStatus::Dormant)
    {
        return KE_NOT_DORMANT;
    }

    target->context = R5900Context{};

    // COP0 Status is a CPU-GLOBAL register, not per-thread state. Resetting it to the
    // R5900Context default for every new thread is a modelling error, and it is what
    // kept the thread that reads the disc spinning.
    //
    // Disc_Thread (135560) without an order takes and gives back its lock (+18) three times and then sleeps for a sixtieth
    // of a second: `jal` at 0x135678 to DelayThread (113258) with $a0 = 0x411A (16,666 us). DelayThread returns 0x80008008
    // at once unless **EIE (bit 16)** of Status is set. `ei` sets it, in `_start` for the main thread and in EIntr (11c2f0).
    // A thread started here got a default context with IE but no EIE, so its sleep failed silently and the loop, which needs
    // no more than 60 turns a second, made 88,310,251.
    //
    // Corroboration: CreateSema (0x40) was called only 22 times in a whole run, because
    // the rest of DelayThread, which makes a semaphore for each sleep, essentially never executed.
    //
    // Inheriting the caller's Status is both the minimal fix and the correct model:
    // one CPU, one Status register.
    target->context.cop0_status = caller.cop0_status;

    target->context.pc = target->entry;
    target->arg = arg;
    target->suspendCount = 0;
    target->wakeupCount = 0;
    target->wait = {};
    SET_GPR_U32(&target->context, 4, arg);
    SET_GPR_U32(&target->context, 28, target->gp != 0u ? target->gp : getRegU32(&caller, 28));
    // ⚠ NEVER fall back to the caller's $sp. That "sensible default" gives the new
    // thread the CALLER'S STACK POINTER, so two threads run on one stack and the new
    // thread's frames silently destroy the caller's.
    //
    // Measured: main's saved $ra at 0x1FFFF50 was set to zero (`[wwatch] STORE WRITE64 addr=0x01FFFF50 val=0x0
    // pc=0x0011D16C ra=0x00000000`), and main then returned to nowhere: hasFunction() miss -> makeDormant -> boot over.
    // 11D16C is in the first lines of Timer_Interrupt (11d150), the handler of timer 2, so that store came from an interrupt
    // on main's stack (ra=0 marks handlers as well as fresh threads); the cure for it is in run(), where every handler gets
    // a stack of its own. A thread without a stack would do the same damage, hence the rule here.
    //
    // Thread.cpp:274-283 already allocates when (stack==0 && stackSize!=0), so the gap is
    // a thread created with stack_size == 0. Close it HERE as well, so no caller can
    // reintroduce the borrow (rule xxvi: fix the structure, not the instance).
    uint32_t stackTop = 0u;
    if (target->stack != 0u)
    {
        stackTop = (target->stack + target->stackSize) & ~0xFu;
    }
    else
    {
        constexpr uint32_t kDefaultGuestStackBytes = 64u * 1024u;
        const uint32_t bytes = target->stackSize != 0u ? target->stackSize : kDefaultGuestStackBytes;
        const uint32_t allocated = m_runtime.guestMalloc(bytes, 16u);
        if (allocated == 0u)
        {
            std::cerr << "[startthread] FAIL id=" << id
                      << " could not allocate a " << bytes << "-byte stack" << std::endl;
            return KE_ERROR;
        }
        target->stack = allocated;
        target->stackSize = bytes;
        target->ownsStack = true;
        stackTop = (allocated + bytes) & ~0xFu;
        std::cerr << "[startthread] id=" << id
                  << " had NO STACK -- allocated 0x" << std::hex << allocated
                  << " size 0x" << bytes << std::dec
                  << " (would previously have borrowed the caller's $sp)" << std::endl;
    }
    SET_GPR_U32(&target->context, 29, stackTop);
    SET_GPR_U32(&target->context, 31, 0u);
    enqueueReady(*target);
    requestPreemptionIfHigher(*target, interruptSafe);
    publishSnapshot();
    return KE_OK;
}

[[noreturn]] void EeScheduler::exitCurrent(bool deleteThreadRecord)
{
    assertExecutor();
    GuestThread *exiting = currentThread();
    assert(exiting != nullptr);
    const int id = exiting->id;
    const uint32_t ownedStack = deleteThreadRecord && exiting->ownsStack ? exiting->stack : 0u;
    makeDormant(*exiting);
    m_currentThreadId = 0;
    if (deleteThreadRecord && id != kMainThreadId)
    {
        m_threads.erase(id);
    }
    if (ownedStack != 0u)
    {
        m_runtime.guestFree(ownedStack);
    }
    publishSnapshot();
    throw EeDispatcherTransfer{};
}

int EeScheduler::terminateThread(int id, uint32_t &ownedStack, bool interruptSafe)
{
    assertExecutor();
    ownedStack = 0;
    if (id == 0 || id == m_currentThreadId)
    {
        return KE_ILLEGAL_THID;
    }
    GuestThread *target = thread(id);
    if (!target)
    {
        return KE_UNKNOWN_THID;
    }
    if (target->status == EeThreadStatus::Dormant)
    {
        return KE_DORMANT;
    }
    if (target->ownsStack)
    {
        ownedStack = target->stack;
        target->ownsStack = false;
    }
    makeDormant(*target);
    (void)interruptSafe;
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::suspendThread(int id, bool interruptSafe)
{
    assertExecutor();
    if (id == 0)
    {
        id = m_currentThreadId;
    }
    GuestThread *target = thread(id);
    if (!target)
    {
        return KE_UNKNOWN_THID;
    }
    if (target->status == EeThreadStatus::Dormant)
    {
        return KE_DORMANT;
    }

    ++target->suspendCount;
    switch (target->status)
    {
    case EeThreadStatus::Running:
        target->status = EeThreadStatus::Suspended;
        m_currentThreadId = 0;
        m_rescheduleRequested = true;
        break;
    case EeThreadStatus::Ready:
        removeReady(*target);
        target->status = EeThreadStatus::Suspended;
        break;
    case EeThreadStatus::Waiting:
        target->status = EeThreadStatus::WaitingSuspended;
        break;
    case EeThreadStatus::WaitingSuspended:
    case EeThreadStatus::Suspended:
        break;
    case EeThreadStatus::Dormant:
        break;
    }
    if (interruptSafe && m_insideInterrupt)
    {
        m_rescheduleRequested = true;
    }
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::resumeThread(int id, bool interruptSafe)
{
    assertExecutor();
    if (id == 0)
    {
        return KE_ILLEGAL_THID;
    }
    GuestThread *target = thread(id);
    if (!target)
    {
        return KE_UNKNOWN_THID;
    }
    if (target->suspendCount == 0)
    {
        return KE_NOT_SUSPEND;
    }
    --target->suspendCount;
    if (target->suspendCount != 0)
    {
        return KE_OK;
    }
    if (target->status == EeThreadStatus::WaitingSuspended)
    {
        target->status = EeThreadStatus::Waiting;
    }
    else if (target->status == EeThreadStatus::Suspended)
    {
        enqueueReady(*target);
        requestPreemptionIfHigher(*target, interruptSafe);
    }
    publishSnapshot();
    return KE_OK;
}

void EeScheduler::sleepCurrent()
{
    assertExecutor();
    GuestThread *self = currentThread();
    assert(self != nullptr);
    if (self->wakeupCount != 0u)
    {
        --self->wakeupCount;
        setReturnS32(&self->activeContext(), KE_OK);
        return;
    }
    blockCurrent(EeWaitState{EeWaitReason::Sleep, std::monostate{}});
}

int EeScheduler::wakeupThread(int id, bool interruptSafe)
{
    assertExecutor();
    if (id == 0 || id == m_currentThreadId)
    {
        return KE_ILLEGAL_THID;
    }
    GuestThread *target = thread(id);
    if (!target)
    {
        return KE_UNKNOWN_THID;
    }
    if (target->status == EeThreadStatus::Dormant)
    {
        return KE_DORMANT;
    }
    if ((target->status == EeThreadStatus::Waiting || target->status == EeThreadStatus::WaitingSuspended) &&
        target->wait.reason == EeWaitReason::Sleep)
    {
        makeReady(*target, KE_OK, interruptSafe);
    }
    else
    {
        ++target->wakeupCount;
    }
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::cancelWakeup(int id)
{
    assertExecutor();
    if (id == 0)
    {
        id = m_currentThreadId;
    }
    GuestThread *target = thread(id);
    if (!target)
    {
        return KE_UNKNOWN_THID;
    }
    const int old = static_cast<int>(target->wakeupCount);
    target->wakeupCount = 0;
    publishSnapshot();
    return old;
}

int EeScheduler::changePriority(int id, int priority, bool interruptSafe, int &oldPriority)
{
    assertExecutor();
    if (priority < 1 || priority >= kPriorityCount)
    {
        return KE_ILLEGAL_PRIORITY;
    }
    if (id == 0)
    {
        id = m_currentThreadId;
    }
    GuestThread *target = thread(id);
    if (!target)
    {
        return KE_UNKNOWN_THID;
    }
    oldPriority = target->currentPriority;
    if (target->status == EeThreadStatus::Ready)
    {
        removeReady(*target);
        target->currentPriority = priority;
        enqueueReady(*target);
        requestPreemptionIfHigher(*target, interruptSafe);
    }
    else
    {
        target->currentPriority = priority;
        if (target->status == EeThreadStatus::Running)
        {
            for (int p = 0; p < target->currentPriority; ++p)
            {
                if (!m_readyQueues[p].empty())
                {
                    m_rescheduleRequested = true;
                    break;
                }
            }
        }
    }
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::rotateReadyQueue(int priority, bool interruptSafe)
{
    assertExecutor();
    if (priority == 0)
    {
        const GuestThread *self = currentThread();
        priority = self ? self->currentPriority : 0;
    }
    if (priority < 0 || priority >= kPriorityCount)
    {
        return KE_ILLEGAL_PRIORITY;
    }

    GuestThread *self = currentThread();
    if (self && self->currentPriority == priority)
    {
        enqueueReady(*self);
        m_currentThreadId = 0;
        m_rescheduleRequested = true;
    }
    else
    {
        auto &queue = m_readyQueues[priority];
        if (queue.size() > 1u)
        {
            const int head = queue.front();
            queue.pop_front();
            queue.push_back(head);
        }
    }
    (void)interruptSafe;
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::releaseWait(int id, bool interruptSafe)
{
    assertExecutor();
    if (id == 0)
    {
        return KE_ILLEGAL_THID;
    }
    GuestThread *target = thread(id);
    if (!target)
    {
        return KE_UNKNOWN_THID;
    }
    if (target->status != EeThreadStatus::Waiting && target->status != EeThreadStatus::WaitingSuspended)
    {
        return KE_NOT_WAIT;
    }
    removeFromWaitObject(*target);
    makeReady(*target, KE_RELEASE_WAIT, interruptSafe);
    publishSnapshot();
    return KE_OK;
}

void EeScheduler::transferIfRequested(bool interruptSafe)
{
    assertExecutor();
    if (interruptSafe || m_insideInterrupt || !m_rescheduleRequested)
    {
        return;
    }
    if (m_currentThreadId != 0)
    {
        GuestThread *self = currentThread();
        assert(self != nullptr);
        // âš  MUST honour m_timeSliceExpired, exactly as applyPendingPreemption does.
        // This used to be an unconditional `enqueueReady(*self, /*front=*/true)`, which
        // puts a thread preempted BY ITS TIME SLICE straight back at the HEAD of its
        // ready queue -- so selectReady() picks the very same thread again and round
        // robin never happens for anyone at that priority.
        //
        // Measured consequence: threads 3 and 4 ping-ponged 116,404 switches EACH while
        // the main thread got exactly 1 in the whole run. Main had demoted itself into
        // the same priority band via ChangeThreadPriority (changePriority's Running
        // branch, :724, permits lowering your own priority), so it sat at the TAIL of a
        // queue whose head was being continuously re-occupied and never ran again.
        //
        // Front insertion is only correct for a VOLUNTARY yield to a higher-priority
        // thread, where the yielder should resume as soon as that thread is done.
        //
        // [suspend] XFER -- the OTHER enqueueReady site (the one at :314 was cleared by
        // 12.986). Same not-an-entry test, same predicate as the site that kills the
        // thread, so a hit here names this path and a zero rules it out.
        {
            const R5900Context &x_ctx = self->activeContext();
            if (!m_runtime.hasFunction(x_ctx.pc))
            {
                static std::atomic<uint32_t> s_nx{0};
                if (s_nx.fetch_add(1u, std::memory_order_relaxed) < 24u)
                {
                    std::cerr << "[suspend] XFER-BAD-PC id=" << self->id
                              << " pc=0x" << std::hex << x_ctx.pc
                              << " ra=0x" << getRegU32(&x_ctx, 31) << std::dec
                              << " invocations=" << self->invocations.size()
                              << std::endl;
                }
            }
        }
        enqueueReady(*self, !m_timeSliceExpired);
        m_currentThreadId = 0;
    }
    m_rescheduleRequested = false;
    m_timeSliceExpired = false;
    publishSnapshot();
    throw EeDispatcherTransfer{};
}

int EeScheduler::createSemaphore(int initCount, int maxCount, uint32_t attr, uint32_t option)
{
    assertExecutor();
    // â›” `maxCount <= 0` REJECTED A LEGAL SEMAPHORE and cost 309 million spins a run.
    //
    // The sound thread is made at 0x13d6d0 (SoundThread_Create). It seeds the number of the semaphore that wakes it with the -1 sentinel, then
    // overwrites it with CreateSema's return:
    //     0x13d710  sw $a3, 0x340($a0)   ; $a3 = -1
    //     0x13d738  jal CreateSema       ; ee_sema_t at $sp+0x40, max_count=0 init_count=0
    //     0x13d740  sw $v0, 0x340($s0)
    // KE_ERROR is -1 -- the SAME value as the sentinel -- so a rejected create is
    // indistinguishable from "never created", and the sound thread at 0x13d3c0 then loops on
    // WaitSema(-1) forever. WaitSema returns KE_UNKNOWN_SEMID without blocking, so the spin
    // runs at full CPU: 43,875 calls/frame against ~4 context switches, WaitSema 309,707,941
    // vs SignalSema 22,174.
    //
    // max_count == 0 is a legal EE semaphore and the game ships with it: the very next create
    // (0x13d750) passes max_count=1/init_count=1, the binary-mutex idiom, which pins the field
    // layout beyond doubt. A 0/0 semaphore is the EVENT idiom -- waiters block, SignalSema
    // wakes one, and a signal with no waiter is dropped. signalSemaphore() already implements
    // exactly that: it consults maxCount only on the no-waiter path. Nothing below this line
    // ever needed maxCount > 0; only this guard did. The game runs on hardware, so the real
    // kernel accepts it, and a stricter-than-hardware kernel is a port bug, not a safety net.
    //
    // Negative stays rejected -- that is a genuinely malformed request.
    if (maxCount < 0 || initCount < 0 || initCount > maxCount)
    {
        return KE_ERROR;
    }
    if (maxCount == 0)
    {
        // Counts exactly what the OLD rule would have killed, so the claim above is a
        // measurement and not a story. If this stays 0, the -1 came from somewhere else
        // (a startup ordering race) and this fix is not the one that mattered.
        g_eeSemaZeroMaxAccepted.fetch_add(1u, std::memory_order_relaxed);
    }
    const int id = allocatePositiveId(m_nextSemaphoreId, m_semaphores);
    if (id == 0)
    {
        return KE_ERROR;
    }
    EeSemaphore semaphore{};
    semaphore.id = id;
    semaphore.count = initCount;
    semaphore.maxCount = maxCount;
    semaphore.initCount = initCount;
    semaphore.attr = attr;
    semaphore.option = option;
    m_semaphores.emplace(id, std::move(semaphore));
    publishSnapshot();
    return id;
}

int EeScheduler::deleteSemaphore(int id, bool interruptSafe)
{
    assertExecutor();
    auto it = m_semaphores.find(id);
    if (it == m_semaphores.end())
    {
        return KE_UNKNOWN_SEMID;
    }
    std::deque<int> waiters = std::move(it->second.waiters);
    m_semaphores.erase(it);
    for (const int threadId : waiters)
    {
        if (GuestThread *waiter = thread(threadId))
        {
            makeReady(*waiter, KE_WAIT_DELETE, interruptSafe);
        }
    }
    publishSnapshot();
    return id;
}

int EeScheduler::signalSemaphore(int id, bool interruptSafe)
{
    assertExecutor();
    EeSemaphore *object = semaphore(id);
    if (!object)
    {
        return KE_UNKNOWN_SEMID;
    }
    if (!object->waiters.empty())
    {
        const int waiterId = object->waiters.front();
        object->waiters.pop_front();
        GuestThread *waiter = thread(waiterId);
        assert(waiter != nullptr);
        makeReady(*waiter, id, interruptSafe);
        publishSnapshot();
        return id;
    }
    if (object->count == object->maxCount)
    {
        return KE_SEMA_OVF;
    }
    ++object->count;
    publishSnapshot();
    return id;
}

int EeScheduler::pollSemaphore(int id)
{
    assertExecutor();
    EeSemaphore *object = semaphore(id);
    if (!object)
    {
        return KE_UNKNOWN_SEMID;
    }
    if (object->count == 0)
    {
        return KE_SEMA_ZERO;
    }
    --object->count;
    publishSnapshot();
    return id;
}

void EeScheduler::waitSemaphore(int id)
{
    assertExecutor();
    EeSemaphore *object = semaphore(id);
    if (!object)
    {
        GuestThread *self = currentThread();
        assert(self != nullptr);
        setReturnS32(&self->activeContext(), KE_UNKNOWN_SEMID);
        return;
    }
    if (object->count != 0)
    {
        --object->count;
        GuestThread *self = currentThread();
        assert(self != nullptr);
        setReturnS32(&self->activeContext(), id);
        publishSnapshot();
        return;
    }
    GuestThread *self = currentThread();
    assert(self != nullptr);
    object->waiters.push_back(self->id);
    blockCurrent(EeWaitState{EeWaitReason::Semaphore, EeSemaphoreWait{id}});
}

int EeScheduler::createEventFlag(uint32_t initialBits, uint32_t attr, uint32_t option)
{
    assertExecutor();
    const int id = allocatePositiveId(m_nextEventFlagId, m_eventFlags);
    if (id == 0)
    {
        return KE_ERROR;
    }
    EeEventFlag flag{};
    flag.id = id;
    flag.attr = attr;
    flag.option = option;
    flag.initBits = initialBits;
    flag.bits = initialBits;
    m_eventFlags.emplace(id, std::move(flag));
    publishSnapshot();
    return id;
}

int EeScheduler::deleteEventFlag(int id, bool interruptSafe)
{
    assertExecutor();
    auto it = m_eventFlags.find(id);
    if (it == m_eventFlags.end())
    {
        return KE_UNKNOWN_EVFID;
    }
    std::deque<int> waiters = std::move(it->second.waiters);
    m_eventFlags.erase(it);
    for (const int threadId : waiters)
    {
        if (GuestThread *waiter = thread(threadId))
        {
            makeReady(*waiter, KE_WAIT_DELETE, interruptSafe);
        }
    }
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::setEventFlag(int id, uint32_t bits, bool interruptSafe)
{
    assertExecutor();
    EeEventFlag *flag = eventFlag(id);
    if (!flag)
    {
        return KE_UNKNOWN_EVFID;
    }
    flag->bits |= bits;
    finishEventWaiters(*flag, interruptSafe);
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::clearEventFlag(int id, uint32_t mask)
{
    assertExecutor();
    EeEventFlag *flag = eventFlag(id);
    if (!flag)
    {
        return KE_UNKNOWN_EVFID;
    }
    flag->bits &= mask;
    publishSnapshot();
    return KE_OK;
}

int EeScheduler::pollEventFlag(int id, uint32_t bits, uint32_t mode, uint32_t &observedBits)
{
    assertExecutor();
    EeEventFlag *flag = eventFlag(id);
    if (!flag)
    {
        return KE_UNKNOWN_EVFID;
    }
    if (!eventCondition(flag->bits, bits, mode))
    {
        return KE_EVF_COND;
    }
    observedBits = flag->bits;
    if ((mode & WEF_CLEAR_ALL) != 0u)
    {
        flag->bits = 0;
    }
    else if ((mode & WEF_CLEAR) != 0u)
    {
        flag->bits &= ~bits;
    }
    publishSnapshot();
    return KE_OK;
}

void EeScheduler::waitEventFlag(int id, uint32_t bits, uint32_t mode, uint32_t resultAddress)
{
    assertExecutor();
    EeEventFlag *flag = eventFlag(id);
    GuestThread *self = currentThread();
    assert(self != nullptr);
    if (!flag)
    {
        setReturnS32(&self->activeContext(), KE_UNKNOWN_EVFID);
        return;
    }
    if (eventCondition(flag->bits, bits, mode))
    {
        const uint32_t observed = flag->bits;
        writeGuestU32(resultAddress, observed);
        if ((mode & WEF_CLEAR_ALL) != 0u)
        {
            flag->bits = 0;
        }
        else if ((mode & WEF_CLEAR) != 0u)
        {
            flag->bits &= ~bits;
        }
        setReturnS32(&self->activeContext(), KE_OK);
        publishSnapshot();
        return;
    }
    flag->waiters.push_back(self->id);
    blockCurrent(EeWaitState{EeWaitReason::EventFlag,
                             EeEventFlagWait{id, bits, mode, resultAddress}});
}

int EeScheduler::setAlarm(uint16_t ticks,
                          uint32_t handler,
                          uint32_t argument,
                          uint32_t gp,
                          uint32_t sp)
{
    assertExecutor();
    if (handler == 0u || !m_runtime.hasFunction(handler))
    {
        return KE_ERROR;
    }
    const int id = allocatePositiveId(m_nextAlarmId, m_alarms);
    if (id == 0)
    {
        return KE_ERROR;
    }
    m_alarms.emplace(id, EeAlarm{id, ticks, handler, argument, gp, sp});
    const uint64_t tickCount = ticks == 0u ? 1u : static_cast<uint64_t>(ticks);
    scheduleEvent(m_eeCycle + tickCount * kAlarmTickCycles,
                  std::chrono::steady_clock::now(),   // due by game cycles; only the vertical blank is tied to real time
                  EeEvent{EeEventType::Alarm, static_cast<uint32_t>(id), 0});
    return id;
}

int EeScheduler::cancelAlarm(int id)
{
    assertExecutor();
    if (m_alarms.erase(id) == 0u)
    {
        return KE_ERROR;
    }
    {
        std::lock_guard lock(m_eventMutex);
        std::erase_if(m_deadlines, [id](const ScheduledEvent &scheduled)
                      { return scheduled.event.type == EeEventType::Alarm &&
                               scheduled.event.id == static_cast<uint32_t>(id); });
        updateNextDeadline();
    }
    return KE_OK;
}

// The game has a widescreen mode (Settings, Screen): a wider camera, and flat pictures drawn narrower. Its own function for that (276F30: sets
// the bit, sets up the cameras again) is called whenever the setting does not fit the window. A loaded save brings its own setting along.
// 21:9 is ours: the game's 16:9 with other numbers (widepatch.py), and the factor for flat pictures ([[37FE48]+118], 1 on 4:3, 0.7494 on 16:9) kept at 9/16.
bool g_ultraWide = false;
void EeScheduler::followWindow()
{
    extern std::atomic<int> g_wideWish, g_gameWide;
    constexpr uint32_t kSwitch = 0x276F30u, kOwner = 0x37F850u; constexpr float kFlat = 0.5625f;
    uint8_t *ram = m_runtime.memory().getRDRAM(); auto word = [&](uint32_t a) { uint32_t v = 0u; a &= 0x1FFFFFFu; if (a + 4u <= PS2_RAM_SIZE) std::memcpy(&v, ram + a, 4); return v; };
    const uint32_t settings = word(0x37F9B4u); if (settings == 0u || settings != word(kOwner + 0x164u)) { g_gameWide = 0; return; }
    const bool is = (word(settings) & 2u) != 0u; const int wish = g_wideWish;
    const uint32_t flatAt = (word(0x37FE48u) & 0x1FFFFFFu) + 0x118u; float flat = 0.0f; if (flatAt > 0x118u && flatAt + 4u <= PS2_RAM_SIZE) std::memcpy(&flat, ram + flatAt, 4);
    if (is && g_ultraWide && flat > 0.7f && flat < 0.8f && m_wideNow == 2) std::memcpy(ram + flatAt, &kFlat, 4);
    g_gameWide = !is ? 0 : g_ultraWide ? 2 : 1;
    const bool fits = is == (wish > 0) && (m_wideNow == wish || (wish < 2 && !g_ultraWide)) && !(flat == kFlat && !g_ultraWide);
    // A fight places its faces and gauges once, at its beginning, for 4:3 or for wide. A state from the other shape, or a window that changes, would tear
    // them apart: the fight keeps its shape, with bars at the sides, and the change comes after it. (381184: the part of the program in memory, 4 = fights.)
    if (word(0x381184u) == 4u && is != (wish > 0)) return;
    if (wish < 0 || fits || m_vsyncTick < m_wideAgain || m_threads.empty() || !m_runtime.hasFunction(kSwitch)) return;
    m_wideAgain = m_vsyncTick + 10u; m_wideNow = wish; g_ultraWide = wish == 2;
    GuestInvocation v{}; v.kind = GuestInvocationKind::GsCallback; v.context.pc = kSwitch;
    SET_GPR_U32(&v.context, 4, kOwner); SET_GPR_U32(&v.context, 5, wish != 0 ? 1u : 0u);
    SET_GPR_U32(&v.context, 28, m_threads.begin()->second.gp); SET_GPR_U32(&v.context, 31, 0u);     // it gets a stack of its own (run)
    queueInvocation(std::move(v));
}

void EeScheduler::queueInvocation(GuestInvocation invocation)
{
    assertExecutor();
    invocation.sequence = ++m_invocationSequence;
    m_pendingInvocations.push_back(std::move(invocation));
    m_checkpointPending.store(true, std::memory_order_release);
}

[[noreturn]] void EeScheduler::invokeCurrent(GuestInvocation invocation)
{
    assertExecutor();
    GuestThread *owner = currentThread();
    assert(owner != nullptr);
    if (getRegU32(&invocation.context, 29) == 0u)
    {
        SET_GPR_U32(&invocation.context, 29, invocationStackTop());
    }
    invocation.sequence = ++m_invocationSequence;
    owner->invocations.push_back(std::move(invocation));
    publishSnapshot();
    throw EeDispatcherTransfer{};
}

[[noreturn]] void EeScheduler::invokeCurrentSequence(std::vector<GuestInvocation> invocations)
{
    assertExecutor();
    GuestThread *owner = currentThread();
    assert(owner != nullptr);
    assert(!invocations.empty());
    for (auto it = invocations.rbegin(); it != invocations.rend(); ++it)
    {
        if (getRegU32(&it->context, 29) == 0u)
        {
            SET_GPR_U32(&it->context, 29, invocationStackTop());
        }
        it->sequence = ++m_invocationSequence;
        owner->invocations.push_back(std::move(*it));
    }
    publishSnapshot();
    throw EeDispatcherTransfer{};
}

bool EeScheduler::hasInvocation(GuestInvocationKind kind, uint64_t tag) const
{
    const GuestThread *owner = currentThread();
    if (!owner)
    {
        return false;
    }
    return std::any_of(owner->invocations.begin(), owner->invocations.end(),
                       [kind, tag](const GuestInvocation &invocation)
                       {
                           return invocation.kind == kind && invocation.tag == tag;
                       });
}

uint32_t EeScheduler::invocationStackTop()
{
    assertExecutor();
    const GuestThread *owner = currentThread();
    if (!owner)
    {
        throw std::logic_error("EE invocation stack requested without a current guest context");
    }
    const size_t depth = owner ? owner->invocations.size() : 0u;
    const uint64_t key = (static_cast<uint64_t>(static_cast<uint32_t>(owner->id)) << 32u) |
                         static_cast<uint32_t>(depth);
    const auto existing = m_invocationStackTops.find(key);
    if (existing != m_invocationStackTops.end())
    {
        return existing->second;
    }
    constexpr uint32_t kInvocationStackSize = 0x4000u;
    uint32_t top = m_runtime.reserveAsyncCallbackStack(kInvocationStackSize, 16u);
    if (top == 0u)
    {
        // The pool is used up: take over a stack nobody is on. The stack of (thread, depth) is in use
        // only while that thread has more than `depth` invocations; a thread that is gone uses none.
        for (auto it = m_invocationStackTops.begin(); it != m_invocationStackTops.end(); ++it)
        {
            const GuestThread *holder = thread(static_cast<int>(static_cast<uint32_t>(it->first >> 32u)));
            if (holder != nullptr && holder->invocations.size() > static_cast<uint32_t>(it->first))
                continue;
            top = it->second;
            m_invocationStackTops.erase(it);
            break;
        }
    }
    if (top == 0u)
    {
        // PLAN 12.1795: THIS IS WHERE BOTH ADVANCED RUNS ACTUALLY END.
        // A critic pass found wwatch_banktail_1789.err and wwatch_leaf1_1791.err both
        // terminating on this throw -- not at a null jump, and not at their time cap.
        // Invocation stacks are 0x4000 each, keyed by (threadId, depth), cached in
        // m_invocationStackTops and NEVER released; the pool is
        // [m_asyncCallbackStackFloor, PS2_RAM_SIZE), about 1 MB by default, so roughly
        // 64 of them exist before this fires.
        // Do not guess which key multiplies -- report the distribution, so one run
        // separates "one thread recursing deep" from "many short-lived thread ids".
        {
            std::map<uint32_t, uint32_t> perOwner;   // ownerId -> count
            uint32_t maxDepth = 0u;
            for (const auto &kv : m_invocationStackTops)
            {
                const uint32_t oid = static_cast<uint32_t>(kv.first >> 32u);
                const uint32_t dep = static_cast<uint32_t>(kv.first & 0xFFFFFFFFu);
                perOwner[oid] += 1u;
                if (dep > maxDepth) maxDepth = dep;
            }
            std::fprintf(stderr,
                         "\n[invstack] EXHAUSTED: %zu reserved, %zu distinct "
                         "owners, maxDepth=%u, requesting owner=%u depth=%u\n",
                         m_invocationStackTops.size(), perOwner.size(), maxDepth,
                         static_cast<uint32_t>(owner->id), static_cast<uint32_t>(depth));
            for (const GuestInvocation &inv : owner->invocations)
                std::fprintf(stderr, "[invstack]   kind %d pc %x sp %x\n", static_cast<int>(inv.kind), inv.context.pc, getRegU32(&inv.context, 29));
            uint32_t shown = 0u;
            for (const auto &kv : perOwner)
            {
                if (shown++ >= 12u) break;
                std::fprintf(stderr, "[invstack]   owner %u : %u stacks\n", kv.first,
                             kv.second);
            }
            std::fflush(stderr);
        }
        throw std::runtime_error("EE invocation stack space exhausted");
    }
    // PLAN 12.1796: IS THE DEPTH CLIMBING, OR IS 24 A ONE-OFF DEEP NEST?
    // The exhaustion census showed 32 stacks over 9 owners with owner 1 holding
    // depths 0..23 and asking for 24 -- a SINGLE thread nesting, not a thread-id
    // leak. That distinguishes "the pool is too small for a legitimately deep
    // call" from "something re-enters without unwinding", and only the shape of
    // the growth over time separates them. Report each NEW maximum depth once.
    {
        static std::atomic<uint32_t> s_maxDepth{0u};
        const uint32_t d = static_cast<uint32_t>(depth);
        uint32_t prev = s_maxDepth.load(std::memory_order_relaxed);
        while (d > prev &&
               !s_maxDepth.compare_exchange_weak(prev, d, std::memory_order_relaxed))
        {
        }
        if (d > prev)
        {
            std::fprintf(stderr, "[invdepth] new max depth %u (owner %u, %zu stacks)\n",
                         d, static_cast<uint32_t>(owner->id),
                         m_invocationStackTops.size() + 1u);
            std::fflush(stderr);
        }
    }
    m_invocationStackTops.emplace(key, top);
    return top;
}

int EeScheduler::addIrqHandler(bool dmac,
                               uint32_t cause,
                               uint32_t handler,
                               bool append,
                               uint32_t argument,
                               uint32_t gp,
                               uint32_t sp)
{
    assertExecutor();
    auto &handlers = dmac ? m_dmacHandlers : m_intcHandlers;
    int &nextId = dmac ? m_nextDmacHandlerId : m_nextIntcHandlerId;
    const int id = allocatePositiveId(nextId, handlers);
    if (id == 0)
    {
        return KE_ERROR;
    }
    int &head = dmac ? m_dmacHeadOrder : m_intcHeadOrder;
    int &tail = dmac ? m_dmacTailOrder : m_intcTailOrder;
    handlers.emplace(id,
                     EeIrqHandler{id,
                                  cause,
                                  handler,
                                  argument,
                                  gp,
                                  sp,
                                  true,
                                  append ? ++tail : --head});
    return id;
}

int EeScheduler::removeIrqHandler(bool dmac, uint32_t cause, int id)
{
    assertExecutor();
    auto &handlers = dmac ? m_dmacHandlers : m_intcHandlers;
    auto it = handlers.find(id);
    if (it != handlers.end() && it->second.cause == cause)
    {
        handlers.erase(it);
    }
    return KE_OK;
}

int EeScheduler::setIrqHandlerEnabled(bool dmac, int id, bool enabled)
{
    assertExecutor();
    auto &handlers = dmac ? m_dmacHandlers : m_intcHandlers;
    auto it = handlers.find(id);
    if (it != handlers.end())
    {
        it->second.enabled = enabled;
    }
    return KE_OK;
}

int EeScheduler::setIrqCauseEnabled(bool dmac, uint32_t cause, bool enabled)
{
    assertExecutor();
    if (cause < 32u)
    {
        uint32_t &mask = dmac ? m_enabledDmacMask : m_enabledIntcMask;
        if (enabled)
        {
            mask |= 1u << cause;
        }
        else
        {
            mask &= ~(1u << cause);
        }
    }
    return KE_OK;
}

// [eewatch] IRQ-delivery counters. Defined here (not in a header) so adding them costs
// one TU + a link instead of a ~9,000-TU rebuild; read via `extern` in ps2_runtime.cpp.
std::atomic<uint32_t> g_eeIrqDispatchCount{0u};
std::atomic<uint32_t> g_eeIrqRejectedCount{0u};
std::atomic<uint32_t> g_eeIrqLastRejectedAddr{0u};

void EeScheduler::dispatchIrq(bool dmac, uint32_t cause)
{
    assertExecutor();
    const uint32_t mask = dmac ? m_enabledDmacMask : m_enabledIntcMask;
    if (cause < 32u && (mask & (1u << cause)) == 0u)
    {
        return;
    }
    const auto &handlers = dmac ? m_dmacHandlers : m_intcHandlers;
    std::vector<EeIrqHandler> matching;
    for (const auto &[id, handler] : handlers)
    {
        (void)id;
        if (handler.enabled && handler.cause == cause && handler.handler != 0u)
        {
            // âš  `hasFunction` gates IRQ delivery, and a miss is SILENT -- the handler is
            // simply dropped and the guest waits forever for an interrupt that the
            // runtime decided not to deliver. This is the same defect class as the
            // 12.967 boot wedge and the StartThread KE_ERROR path: an address the
            // recompiler never registered as a function entry makes a whole subsystem
            // quietly do nothing. Counted separately so "no handler registered" and
            // "handler registered but rejected" can never be confused again.
            if (m_runtime.hasFunction(handler.handler))
            {
                matching.push_back(handler);
            }
            else
            {
                g_eeIrqRejectedCount.fetch_add(1u, std::memory_order_relaxed);
                g_eeIrqLastRejectedAddr.store(handler.handler, std::memory_order_relaxed);
            }
        }
    }
    g_eeIrqDispatchCount.fetch_add(static_cast<uint32_t>(matching.size()),
                                   std::memory_order_relaxed);
    std::sort(matching.begin(), matching.end(), [](const EeIrqHandler &left, const EeIrqHandler &right)
              { return left.order < right.order; });
    for (const EeIrqHandler &handler : matching)
    {
        GuestInvocation invocation{};
        invocation.kind = GuestInvocationKind::Interrupt;
        invocation.context.pc = handler.handler;
        SET_GPR_U32(&invocation.context, 4, cause);
        SET_GPR_U32(&invocation.context, 5, handler.argument);
        SET_GPR_U32(&invocation.context, 28, handler.gp);
        SET_GPR_U32(&invocation.context, 29, handler.sp);
        SET_GPR_U32(&invocation.context, 31, 0u);
        queueInvocation(std::move(invocation));
    }
}

void EeScheduler::setVSyncFlag(uint32_t flagAddress, uint32_t tickAddress)
{
    assertExecutor();
    m_vsyncFlagAddress = flagAddress;
    m_vsyncTickAddress = tickAddress;
    writeGuestU32(flagAddress, 0u);
    if (tickAddress != 0u)
    {
        const uint32_t physical = tickAddress & 0x1FFFFFFFu;
        if (m_rdram && physical <= PS2_RAM_SIZE - sizeof(uint64_t))
        {
            const uint64_t zero = 0u;
            std::memcpy(m_rdram + physical, &zero, sizeof(zero));
        }
    }
}

uint64_t EeScheduler::currentVSyncTick() const noexcept
{
    return m_vsyncTick;
}

uint32_t EeScheduler::setGsVSyncCallback(uint32_t callback, uint32_t gp, uint32_t sp)
{
    assertExecutor();
    (void)sp;
    const uint32_t previous = m_gsVSyncCallback;
    m_gsVSyncCallback = callback;
    m_gsVSyncCallbackGp = gp;
    m_gsVSyncCallbackSp = 0u;
    return previous;
}

[[noreturn]] void EeScheduler::waitVSync(uint64_t afterTick, int fixedResult, std::function<void(R5900Context &)> completion)
{
    blockCurrent(EeWaitState{
        EeWaitReason::VSync,
        EeVSyncWait{afterTick, fixedResult},
        std::move(completion)});
}

void EeScheduler::completeVSync(uint64_t tick)
{
    assertExecutor();
    std::vector<int> completed;
    for (const auto &[id, candidate] : m_threads)
    {
        if ((candidate.status == EeThreadStatus::Waiting || candidate.status == EeThreadStatus::WaitingSuspended) &&
            candidate.wait.reason == EeWaitReason::VSync &&
            std::get<EeVSyncWait>(candidate.wait.payload).afterTick < tick)
        {
            completed.push_back(id);
        }
    }
    std::sort(completed.begin(), completed.end());
    for (const int id : completed)
    {
        GuestThread *waiter = thread(id);
        assert(waiter != nullptr);
        const EeVSyncWait wait = std::get<EeVSyncWait>(waiter->wait.payload);
        const int result = wait.fixedResult >= 0
                               ? wait.fixedResult
                               : static_cast<int>((tick - 1u) & 1u);
        makeReady(*waiter, result, false);
    }
    publishSnapshot();
}

void EeScheduler::completeExternalWait(uint32_t type, uint64_t token, int result)
{
    assertExecutor();
    std::vector<int> completed;
    for (const auto &[id, candidate] : m_threads)
    {
        if ((candidate.status != EeThreadStatus::Waiting && candidate.status != EeThreadStatus::WaitingSuspended) ||
            (candidate.wait.reason != EeWaitReason::External &&
             candidate.wait.reason != EeWaitReason::Mpeg))
        {
            continue;
        }
        const auto &external = std::get<EeExternalWait>(candidate.wait.payload);
        if (external.type == type && external.token == token)
        {
            completed.push_back(id);
        }
    }
    std::sort(completed.begin(), completed.end());
    for (const int id : completed)
    {
        GuestThread *waiter = thread(id);
        assert(waiter != nullptr);
        makeReady(*waiter, result, false);
    }
    publishSnapshot();
}

[[noreturn]] void EeScheduler::waitExternal(EeWaitReason reason,
                                            uint32_t type,
                                            uint64_t token,
                                            std::function<void(R5900Context &)> completion)
{
    EeWaitState wait{reason, EeExternalWait{type, token}, std::move(completion)};
    blockCurrent(std::move(wait));
}

void EeScheduler::delayCurrentThreadMicroseconds(uint32_t usec,
                                                 std::function<void(R5900Context &)> completion)
{
    // A distinct token per call so two concurrent delays cannot wake each other. The type tag
    // is arbitrary but must not collide with another waitExternal user (MPEG uses its own).
    constexpr uint32_t kDelayWaitType = 0x52414454u; // 'RADT'
    const uint64_t token = m_eventSequence + 1u;                // scheduleEvent below counts it up; save states keep it

    scheduleEvent(m_eeCycle + microsecondsToEeCycles(static_cast<uint64_t>(usec)),
                  std::chrono::steady_clock::now(),
                  EeEvent{EeEventType::ExternalWake, kDelayWaitType, token});

    waitExternal(EeWaitReason::External, kDelayWaitType, token, std::move(completion)); // [[noreturn]]
}

GuestThread *EeScheduler::thread(int id)
{
    auto it = m_threads.find(id);
    return it == m_threads.end() ? nullptr : &it->second;
}

const GuestThread *EeScheduler::thread(int id) const
{
    auto it = m_threads.find(id);
    return it == m_threads.end() ? nullptr : &it->second;
}

EeSemaphore *EeScheduler::semaphore(int id)
{
    auto it = m_semaphores.find(id);
    return it == m_semaphores.end() ? nullptr : &it->second;
}

const EeSemaphore *EeScheduler::semaphore(int id) const
{
    auto it = m_semaphores.find(id);
    return it == m_semaphores.end() ? nullptr : &it->second;
}

EeEventFlag *EeScheduler::eventFlag(int id)
{
    auto it = m_eventFlags.find(id);
    return it == m_eventFlags.end() ? nullptr : &it->second;
}

const EeEventFlag *EeScheduler::eventFlag(int id) const
{
    auto it = m_eventFlags.find(id);
    return it == m_eventFlags.end() ? nullptr : &it->second;
}

GuestThread *EeScheduler::currentThread()
{
    return thread(m_currentThreadId);
}

const GuestThread *EeScheduler::currentThread() const
{
    return thread(m_currentThreadId);
}

int EeScheduler::currentThreadId() const noexcept
{
    return m_currentThreadId;
}

R5900Context *EeScheduler::currentContext()
{
    GuestThread *self = currentThread();
    return self ? &self->activeContext() : nullptr;
}

uint8_t *EeScheduler::rdram() const noexcept
{
    return m_rdram;
}

void EeScheduler::bindMainContextForSyscall(R5900Context &ctx, uint8_t *rdram)
{
    if (m_executorThread == std::thread::id{})
    {
        reset(rdram, ctx);
        GuestThread *main = selectReady();
        assert(main != nullptr);
        makeRunning(*main);
        return;
    }
    assertExecutor();
    m_rdram = rdram;
    if (m_currentThreadId == 0)
    {
        GuestThread *main = thread(kMainThreadId);
        assert(main != nullptr);
        assert(main->status == EeThreadStatus::Ready);
        removeReady(*main);
        makeRunning(*main);
    }
}

EeKernelSnapshot EeScheduler::snapshot() const
{
    std::lock_guard lock(m_snapshotMutex);
    return m_snapshot;
}

void EeScheduler::publishSnapshot()
{
    EeKernelSnapshot next{};
    next.sequence = ++m_snapshotSequence;
    next.eeCycle = m_eeCycle;
    next.sliceEndCycle = m_sliceEndCycle;
    next.nextEventCycle = m_nextDeadlineCycle.load(std::memory_order_acquire);
    next.runningThreadId = m_currentThreadId;
    next.threads.reserve(m_threads.size());
    for (const auto &[id, item] : m_threads)
    {
        if (id < 0)
        {
            continue;
        }
        EeThreadSnapshot snapshot{};
        snapshot.id = id;
        snapshot.pc = item.activeContext().pc;
        snapshot.entry = item.entry;
        snapshot.stack = item.stack;
        snapshot.stackSize = item.stackSize;
        snapshot.gp = item.gp;
        snapshot.initialPriority = item.initialPriority;
        snapshot.currentPriority = item.currentPriority;
        snapshot.status = item.status;
        snapshot.waitReason = item.wait.reason;
        snapshot.waitId = waitObjectId(item.wait);
        snapshot.suspendCount = item.suspendCount;
        snapshot.wakeupCount = item.wakeupCount;
        next.threads.push_back(snapshot);
    }
    std::sort(next.threads.begin(), next.threads.end(), [](const auto &left, const auto &right)
              { return left.id < right.id; });
    next.semaphores.reserve(m_semaphores.size());
    for (const auto &[id, item] : m_semaphores)
    {
        next.semaphores.push_back(EeSemaphoreSnapshot{id,
                                                      item.count,
                                                      item.maxCount,
                                                      static_cast<uint32_t>(item.waiters.size())});
    }
    std::sort(next.semaphores.begin(), next.semaphores.end(), [](const auto &left, const auto &right)
              { return left.id < right.id; });
    next.eventFlags.reserve(m_eventFlags.size());
    for (const auto &[id, item] : m_eventFlags)
    {
        next.eventFlags.push_back(EeEventFlagSnapshot{id,
                                                      item.bits,
                                                      item.initBits,
                                                      item.attr,
                                                      static_cast<uint32_t>(item.waiters.size())});
    }
    std::sort(next.eventFlags.begin(), next.eventFlags.end(), [](const auto &left, const auto &right)
              { return left.id < right.id; });
    {
        std::lock_guard lock(m_snapshotMutex);
        m_snapshot = std::move(next);
    }
}

void EeScheduler::assertExecutor() const
{
    assert(m_executorThread == std::this_thread::get_id());
}

int EeScheduler::allocateThreadId()
{
    for (int attempts = 0; attempts <= kLastThreadId - kFirstThreadId; ++attempts)
    {
        const int candidate = m_nextThreadId;
        m_nextThreadId = candidate == kLastThreadId ? kFirstThreadId : candidate + 1;
        if (!m_threads.contains(candidate))
        {
            return candidate;
        }
    }
    return 0;
}

GuestThread &EeScheduler::acquireInvocationThread()
{
    for (auto &[id, candidate] : m_threads)
    {
        if (id < 0 && candidate.status == EeThreadStatus::Dormant && candidate.invocations.empty())
        {
            return candidate;
        }
    }

    GuestThread dispatcher{};
    dispatcher.id = m_nextInvocationThreadId--;
    dispatcher.initialPriority = 0;
    dispatcher.currentPriority = 0;
    dispatcher.status = EeThreadStatus::Dormant;
    return m_threads.emplace(dispatcher.id, std::move(dispatcher)).first->second;
}

void EeScheduler::enqueueReady(GuestThread &item, bool front)
{
    assert(item.currentPriority >= 0 && item.currentPriority < kPriorityCount);
    item.status = EeThreadStatus::Ready;
    auto &queue = m_readyQueues[item.currentPriority];
    if (front)
    {
        queue.push_front(item.id);
    }
    else
    {
        queue.push_back(item.id);
    }
}

void EeScheduler::removeReady(GuestThread &item)
{
    if (item.status != EeThreadStatus::Ready)
    {
        return;
    }
    auto &queue = m_readyQueues[item.currentPriority];
    auto it = std::find(queue.begin(), queue.end(), item.id);
    assert(it != queue.end());
    queue.erase(it);
}

GuestThread *EeScheduler::selectReady()
{
    for (auto &queue : m_readyQueues)
    {
        if (queue.empty())
        {
            continue;
        }
        const int id = queue.front();
        queue.pop_front();
        GuestThread *selected = thread(id);
        assert(selected != nullptr);
        assert(selected->status == EeThreadStatus::Ready);
        return selected;
    }
    return nullptr;
}

// Context-switch counters, read via extern in the [eewatch] block.
// âš  These exist because SAMPLING CANNOT PROVE STARVATION. [eewatch] samples every 180
// frames and saw `running=4` every time, but that is also what rapid alternation would
// look like under aliasing. A monotonic counter cannot alias: if the scheduler really
// never switches, g_eeSwitchCount stays at its start value no matter how it is sampled.
std::atomic<uint64_t> g_eeSwitchCount{0u};
std::atomic<uint32_t> g_eeLastSwitchTo{0u};
// PER-THREAD switch counts. `lastSwitchTo` was useless: at ~36 switches per frame and a
// 180-frame sample interval, it only ever reports whichever switch happened last, which
// made a busy round-robin look identical to one thread monopolising the CPU. Counting
// per id is aliasing-proof and answers "who actually gets the CPU" directly.
std::atomic<uint64_t> g_eeSwitchPerThread[16]{};
// Syscall histogram by low byte of the id; filled in PS2Runtime::handleSyscall.
std::atomic<uint64_t> g_eeSyscallHist[256]{};
// WaitSema target histogram by semaphore id; filled in Syscalls/Sync.cpp.
//
// â›” The previous version of this was `std::atomic<uint64_t> g_eeWaitSemaHist[64]` indexed
// directly by semaId, guarded by `if (semaId >= 0 && semaId < 64)`. That guard is correct
// defensively and CATASTROPHIC diagnostically: this guest allocates semaphores with ids in
// the fifteen thousands (CreateSema fired 15,512 times), so 339,806,374 WaitSema calls were
// binned into 23,253 survivors -- 0.007% -- and the largest id BELOW the bound looked like
// the dominant one. §12.982 named semaphore 7 as the livelock's subject purely on that
// artefact. A fixed-size histogram does not merely lose the tail, it silently REPORTS THE
// WRONG MAXIMUM, because the survivors are exactly the entries the bound did not delete.
//
// The replacement is an open-addressed table keyed by the id itself, so no id is privileged
// by its magnitude, plus the two fields that make the failure self-announcing: a drop count
// and the largest id ever seen. If ovf != 0 the summary is incomplete AND SAYS SO.
namespace
{
    constexpr size_t kEeWsSlots = 512;                 // power of two; ~2x the observed live set
    std::atomic<uint32_t> g_eeWsKey[kEeWsSlots]{};     // 0 = empty; stored value is semaId + 1
    std::atomic<uint64_t> g_eeWsCount[kEeWsSlots]{};
    std::atomic<uint64_t> g_eeWsOverflow{0u};          // dropped: negative id, or table full
    std::atomic<uint64_t> g_eeWsTotal{0u};             // every call, before any binning
    std::atomic<int64_t> g_eeWsMaxId{-1};
}

// â›” SECOND truncation, caught by the accounting above: ids=512 == kEeWsSlots means the
// table FILLED. The guest allocates a fresh semaphore per rendezvous (max climbs ~2/frame),
// so the first 512 distinct ids claimed every slot and the remaining 308,150,210 calls
// overflowed. Bounding by magnitude and bounding by insertion order are the same bug wearing
// different clothes: any fixed set of bins reports whichever keys ARRIVED, not whichever keys
// MATTER. So the top-1 question gets an algorithm that cannot fill up -- Boyer-Moore majority
// vote, O(1) state, exact whenever one key holds a true majority (and 308M of 308M is not a
// close call). The table stays for the tail; the leader is what answers the question.
std::atomic<uint32_t> g_eeWsLeaderId{0u};      // semaId + 1; 0 = none yet
std::atomic<int64_t> g_eeWsLeaderWeight{0};
std::atomic<uint32_t> g_eeWsLastId{0u};        // semaId + 1, most recent call
// Caller histogram. $ra at the syscall is the guest instruction after the libkernel stub's
// call -- i.e. THE CALL SITE. "Which semaphore" is a fact about the runtime; "which guest
// function spins on it" is a fact I can act on, and there are few enough call sites that a
// table genuinely holds them.
std::atomic<uint32_t> g_eeWsRaKey[kEeWsSlots]{};
std::atomic<uint64_t> g_eeWsRaCount[kEeWsSlots]{};
std::atomic<uint64_t> g_eeWsRaOverflow{0u};

void eeWaitSemaHistRecord(int semaId, uint32_t ra)
{
    g_eeWsTotal.fetch_add(1u, std::memory_order_relaxed);
    g_eeWsLastId.store(static_cast<uint32_t>(semaId) + 1u, std::memory_order_relaxed);

    // Boyer-Moore. Racy under threads -- deliberately: a lock here would perturb the very
    // spin being measured, and the vote only needs to survive a 4-orders-of-magnitude gap.
    {
        const uint32_t candidate = static_cast<uint32_t>(semaId) + 1u;
        if (g_eeWsLeaderId.load(std::memory_order_relaxed) == candidate)
        {
            g_eeWsLeaderWeight.fetch_add(1, std::memory_order_relaxed);
        }
        else if (g_eeWsLeaderWeight.fetch_sub(1, std::memory_order_relaxed) <= 1)
        {
            g_eeWsLeaderId.store(candidate, std::memory_order_relaxed);
            g_eeWsLeaderWeight.store(1, std::memory_order_relaxed);
        }
    }

    if (ra != 0u)
    {
        size_t raSlot = (ra * 2654435761u) & (kEeWsSlots - 1u);
        bool placed = false;
        for (size_t probe = 0; probe < kEeWsSlots; ++probe, raSlot = (raSlot + 1u) & (kEeWsSlots - 1u))
        {
            const uint32_t key = g_eeWsRaKey[raSlot].load(std::memory_order_relaxed);
            if (key == ra)
            {
                g_eeWsRaCount[raSlot].fetch_add(1u, std::memory_order_relaxed);
                placed = true;
                break;
            }
            if (key == 0u)
            {
                uint32_t expected = 0u;
                if (g_eeWsRaKey[raSlot].compare_exchange_strong(expected, ra, std::memory_order_relaxed) ||
                    expected == ra)
                {
                    g_eeWsRaCount[raSlot].fetch_add(1u, std::memory_order_relaxed);
                    placed = true;
                    break;
                }
            }
        }
        if (!placed)
        {
            g_eeWsRaOverflow.fetch_add(1u, std::memory_order_relaxed);
        }
    }

    int64_t seen = g_eeWsMaxId.load(std::memory_order_relaxed);
    while (semaId > seen &&
           !g_eeWsMaxId.compare_exchange_weak(seen, semaId, std::memory_order_relaxed))
    {
    }

    if (semaId < 0)
    {
        g_eeWsOverflow.fetch_add(1u, std::memory_order_relaxed);
        return;
    }

    const uint32_t want = static_cast<uint32_t>(semaId) + 1u;
    size_t slot = (static_cast<uint32_t>(semaId) * 2654435761u) & (kEeWsSlots - 1u);
    for (size_t probe = 0; probe < kEeWsSlots; ++probe, slot = (slot + 1u) & (kEeWsSlots - 1u))
    {
        const uint32_t key = g_eeWsKey[slot].load(std::memory_order_relaxed);
        if (key == want)
        {
            g_eeWsCount[slot].fetch_add(1u, std::memory_order_relaxed);
            return;
        }
        if (key == 0u)
        {
            uint32_t expected = 0u;
            if (g_eeWsKey[slot].compare_exchange_strong(expected, want, std::memory_order_relaxed) ||
                expected == want)
            {
                g_eeWsCount[slot].fetch_add(1u, std::memory_order_relaxed);
                return;
            }
            // Lost the claim to a DIFFERENT id -- keep probing rather than overwrite.
        }
    }
    g_eeWsOverflow.fetch_add(1u, std::memory_order_relaxed);
}

// Rendered by the [eewatch] block. Returns the top ids AND the accounting that proves
// whether the top ids are the real ones: tot (all calls), ovf (dropped), max (largest id).
std::string eeWaitSemaHistSummary(size_t topN)
{
    std::vector<std::pair<uint64_t, uint32_t>> v;
    uint64_t binned = 0u;
    for (size_t i = 0; i < kEeWsSlots; ++i)
    {
        const uint32_t key = g_eeWsKey[i].load(std::memory_order_relaxed);
        if (key == 0u)
        {
            continue;
        }
        const uint64_t n = g_eeWsCount[i].load(std::memory_order_relaxed);
        binned += n;
        if (n != 0u)
        {
            v.emplace_back(n, key - 1u);
        }
    }
    std::sort(v.begin(), v.end(), std::greater<>());

    std::ostringstream t;
    for (size_t i = 0; i < v.size() && i < topN; ++i)
    {
        t << v[i].second << ':' << v[i].first << ' ';
    }
    t << "| ids=" << v.size()
      << " tot=" << g_eeWsTotal.load(std::memory_order_relaxed)
      << " binned=" << binned
      << " ovf=" << g_eeWsOverflow.load(std::memory_order_relaxed)
      << " max=" << g_eeWsMaxId.load(std::memory_order_relaxed);

    const uint32_t leader = g_eeWsLeaderId.load(std::memory_order_relaxed);
    const uint32_t last = g_eeWsLastId.load(std::memory_order_relaxed);
    t << " lead=" << (leader == 0u ? -1 : static_cast<int64_t>(leader) - 1)
      << "/w" << g_eeWsLeaderWeight.load(std::memory_order_relaxed)
      << " last=" << (last == 0u ? -1 : static_cast<int64_t>(last) - 1);

    // Call sites, hottest first -- these are guest addresses, feed them to Ghidra.
    std::vector<std::pair<uint64_t, uint32_t>> ra;
    for (size_t i = 0; i < kEeWsSlots; ++i)
    {
        const uint32_t key = g_eeWsRaKey[i].load(std::memory_order_relaxed);
        if (key != 0u)
        {
            ra.emplace_back(g_eeWsRaCount[i].load(std::memory_order_relaxed), key);
        }
    }
    std::sort(ra.begin(), ra.end(), std::greater<>());
    t << " zmax=" << g_eeSemaZeroMaxAccepted.load(std::memory_order_relaxed);

    t << " ra=[";
    for (size_t i = 0; i < ra.size() && i < 4; ++i)
    {
        t << "0x" << std::hex << ra[i].second << std::dec << ':' << ra[i].first << ' ';
    }
    t << "n=" << ra.size() << " ovf=" << g_eeWsRaOverflow.load(std::memory_order_relaxed) << ']';
    return t.str();
}

void EeScheduler::makeRunning(GuestThread &item)
{
    assert(m_currentThreadId == 0);
    assert(item.status == EeThreadStatus::Ready);
    item.status = EeThreadStatus::Running;
    m_currentThreadId = item.id;
    g_eeSwitchCount.fetch_add(1u, std::memory_order_relaxed);
    g_eeLastSwitchTo.store(static_cast<uint32_t>(item.id), std::memory_order_relaxed);
    if (item.id >= 0 && item.id < 16)
    {
        g_eeSwitchPerThread[item.id].fetch_add(1u, std::memory_order_relaxed);
    }
    renewTimeSlice();
}

void EeScheduler::makeDormant(GuestThread &item)
{
    removeReady(item);
    removeFromWaitObject(item);
    item.status = EeThreadStatus::Dormant;
    item.wait = {};
    item.resumeCompletion = {};
    item.suspendCount = 0;
    item.wakeupCount = 0;
    item.invocations.clear();
}

void EeScheduler::removeFromWaitObject(GuestThread &item)
{
    const int id = item.id;
    if (item.wait.reason == EeWaitReason::Semaphore)
    {
        const int objectId = std::get<EeSemaphoreWait>(item.wait.payload).id;
        if (EeSemaphore *object = semaphore(objectId))
        {
            auto it = std::find(object->waiters.begin(), object->waiters.end(), id);
            if (it != object->waiters.end())
            {
                object->waiters.erase(it);
            }
        }
    }
    else if (item.wait.reason == EeWaitReason::EventFlag)
    {
        const int objectId = std::get<EeEventFlagWait>(item.wait.payload).id;
        if (EeEventFlag *object = eventFlag(objectId))
        {
            auto it = std::find(object->waiters.begin(), object->waiters.end(), id);
            if (it != object->waiters.end())
            {
                object->waiters.erase(it);
            }
        }
    }
    item.wait = {};
}

void EeScheduler::blockCurrent(EeWaitState wait)
{
    GuestThread *self = currentThread();
    assert(self != nullptr);
    // [suspend] BLOCK -- the pc a thread PARKS with. 12.986 eliminated the preemption
    // requeue, so if the bad pc is planted before suspension rather than on resume, it
    // must be visible here: whatever pc the thread blocks with is the pc it will be
    // resumed at, and if that is not a function entry the thread is already dead.
    {
        const R5900Context &b_ctx = self->activeContext();
        if (!m_runtime.hasFunction(b_ctx.pc))
        {
            static std::atomic<uint32_t> s_nb{0};
            if (s_nb.fetch_add(1u, std::memory_order_relaxed) < 24u)
            {
                std::cerr << "[suspend] BLOCK-BAD-PC id=" << self->id
                          << " pc=0x" << std::hex << b_ctx.pc
                          << " ra=0x" << getRegU32(&b_ctx, 31) << std::dec
                          << " invocations=" << self->invocations.size()
                          << std::endl;
            }
        }
    }
    self->wait = std::move(wait);
    self->status = self->suspendCount == 0 ? EeThreadStatus::Waiting : EeThreadStatus::WaitingSuspended;
    m_currentThreadId = 0;
    publishSnapshot();
    throw EeDispatcherTransfer{};
}

void EeScheduler::makeReady(GuestThread &item, int result, bool interruptSafe)
{
    auto completion = std::move(item.wait.completion);
    item.wait = {};
    setReturnS32(&item.activeContext(), result);
    item.resumeCompletion = std::move(completion);
    if (item.suspendCount != 0)
    {
        item.status = EeThreadStatus::Suspended;
        return;
    }
    enqueueReady(item);
    requestPreemptionIfHigher(item, interruptSafe);
}

void EeScheduler::requestPreemptionIfHigher(const GuestThread &readyThread, bool interruptSafe)
{
    const GuestThread *running = currentThread();
    if (!running || readyThread.currentPriority >= running->currentPriority)
    {
        return;
    }
    m_rescheduleRequested = true;
    if (interruptSafe || m_insideInterrupt)
    {
        m_checkpointPending.store(true, std::memory_order_release);
    }
}

void EeScheduler::applyPendingPreemption()
{
    if (!m_rescheduleRequested)
    {
        return;
    }
    if (m_currentThreadId == 0)
    {
        m_rescheduleRequested = false;
        m_timeSliceExpired = false;
        return;
    }
    GuestThread *self = currentThread();
    assert(self != nullptr);
    enqueueReady(*self, !m_timeSliceExpired);
    m_currentThreadId = 0;
    m_rescheduleRequested = false;
    m_timeSliceExpired = false;
}

void EeScheduler::processPendingEvents()
{
    assertExecutor();
    processDueDeadlines();
    const uint32_t timerInterrupts = m_pendingEeTimerInterrupts;
    m_pendingEeTimerInterrupts = 0u;
    for (uint32_t timer = 0u; timer < 4u; ++timer)
    {
        if ((timerInterrupts & (1u << timer)) != 0u)
        {
            dispatchIrq(false, 9u + timer);
        }
    }
    std::deque<EeEvent> pending;
    {
        std::lock_guard lock(m_eventMutex);
        pending.swap(m_events);
    }
    for (const EeEvent &event : pending)
    {
        processEvent(event);
    }

    {
        std::lock_guard lock(m_eventMutex);
        const uint64_t nextEventCycle = m_nextDeadlineCycle.load(std::memory_order_acquire);
        const bool cycleEventDue = nextEventCycle != 0u && m_eeCycle >= nextEventCycle;
        const bool pendingWork = !m_events.empty() || cycleEventDue || m_stopRequested.load(std::memory_order_acquire);
        m_checkpointPending.store(pendingWork, std::memory_order_release);
    }
    applyPendingPreemption();
}

void EeScheduler::processDueDeadlines()
{
    for (;;)
    {
        std::vector<ScheduledEvent> due;
        std::chrono::steady_clock::time_point pacingDeadline{};
        {
            std::unique_lock lock(m_eventMutex);
            const auto now = std::chrono::steady_clock::now();
            for (const ScheduledEvent &item : m_deadlines)
            {
                if (item.deadlineCycle <= m_eeCycle &&
                    (pacingDeadline == std::chrono::steady_clock::time_point{} ||
                     item.hostDeadline < pacingDeadline))
                {
                    pacingDeadline = item.hostDeadline;
                }
            }

            if (pacingDeadline == std::chrono::steady_clock::time_point{})
            {
                updateNextDeadline();
                return;
            }

            if (!EeDeterministic() && now < pacingDeadline)
            {
                // ===== [pacing] PLAN 12.2235 =====
                // 12.2231 claimed this wait is why the port floors at ~18 ms/present with graphics
                // stubbed, and concluded non-graphics work is free. A critic showed the floor is
                // instead raylib's SetTargetFPS(60) on the HOST loop (ps2_runtime.cpp:734), and that
                // this wait can only fire when the guest is AHEAD of an absolute, never-re-anchored
                // deadline chain (:170, :2346) -- which a port ~200 s in arrears can never be.
                // Settle it by measurement rather than by reading: accumulate the wall time actually
                // spent here. ~0 means the throttle never engages and 12.2231's headline is dead.
                const auto pw0 = std::chrono::steady_clock::now();
                {
                    auto _pred = [this]() { return !m_events.empty() ||
                                                   m_stopRequested.load(std::memory_order_acquire); };
                    if (!g_paceSpin)
                        m_eventCv.wait_until(lock, pacingDeadline, _pred);
                    else
                    {
                        const auto _spinAt = pacingDeadline - std::chrono::microseconds(1500);
                        if (std::chrono::steady_clock::now() < _spinAt)
                            m_eventCv.wait_until(lock, _spinAt, _pred);
                        if (!_pred())
                        {
                            lock.unlock();
                            while (std::chrono::steady_clock::now() < pacingDeadline)
                                std::this_thread::yield();
                            lock.lock();
                        }
                    }
                }
                {
                    const auto pw1 = std::chrono::steady_clock::now();
                    g_pacingWaitNs.fetch_add((uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(
                                                 pw1 - pw0).count(), std::memory_order_relaxed);
                    if (pw1 >= pacingDeadline)
                    {
                        g_pacingOvershootNs += (unsigned long long)
                            std::chrono::duration_cast<std::chrono::nanoseconds>(pw1 - pacingDeadline).count();
                        ++g_pacingOvershootN;
                    }
                    else
                        ++g_pacingEarlyN;
                }
                g_pacingWaitCount.fetch_add(1ull, std::memory_order_relaxed);
                if (!m_events.empty() || m_stopRequested.load(std::memory_order_acquire))
                {
                    updateNextDeadline();
                    return;
                }
            }

            const auto pacedNow = std::chrono::steady_clock::now();
            auto firstFuture = std::partition(m_deadlines.begin(), m_deadlines.end(),
                                              [this, pacedNow](const ScheduledEvent &item)
                                              { return item.deadlineCycle <= m_eeCycle &&
                                                       (EeDeterministic() || item.hostDeadline <= pacedNow); });
            due.insert(due.end(),
                       std::make_move_iterator(m_deadlines.begin()),
                       std::make_move_iterator(firstFuture));
            m_deadlines.erase(m_deadlines.begin(), firstFuture);
            updateNextDeadline();
        }

        std::sort(due.begin(), due.end(), [](const ScheduledEvent &left, const ScheduledEvent &right)
                  {
                      if (left.deadlineCycle != right.deadlineCycle)
                      {
                          return left.deadlineCycle < right.deadlineCycle;
                      }
                      if (left.event.type != right.event.type)
                      {
                          return left.event.type < right.event.type;
                      }
                      if (left.event.id != right.event.id)
                      {
                          return left.event.id < right.event.id;
                      }
                      return left.sequence < right.sequence; });

        if (due.empty())
        {
            return;
        }

        for (ScheduledEvent &scheduled : due)
        {
            if (scheduled.event.type == EeEventType::VBlankStart)
            {
                // More than 60 pictures: beats between the vertical blanks (player_view.cpp). They are ends of a vertical blank with a number: 1 = go on, 2 = show it.
                const int speed = g_loading ? 16 : g_gameSpeed.load(std::memory_order_relaxed), beats = playerBeats(speed == 1);
                for (int k = 1; k < beats; ++k) scheduleEvent(scheduled.deadlineCycle + kVBlankPeriodCycles * k / beats, scheduled.hostDeadline + kVBlankPeriod * k / beats, EeEvent{EeEventType::VBlankEnd, 1u, m_vsyncTick + 1u});
                scheduleEvent(scheduled.deadlineCycle + kVBlankDurationCycles,
                              scheduled.hostDeadline + kVBlankDuration,
                              EeEvent{EeEventType::VBlankEnd, 0, m_vsyncTick + 1u});
                // Turbo faster than this computer can go would run each 1/60 second as fast as it happens to be done, and what is seen jerks. So the pace follows what can be kept up: a little slower while we are late, else back towards what is wished.
                static double s_slower = 1.0; const bool turbo = speed > 1 && speed < 16 && !g_quickStart;
                if (!turbo) s_slower = 1.0; else if (std::chrono::steady_clock::now() - scheduled.hostDeadline > std::chrono::milliseconds(2)) s_slower = std::min(s_slower * 1.01, (double)speed); else s_slower = std::max(1.0, s_slower * 0.9985);
                scheduleEvent(scheduled.deadlineCycle + kVBlankPeriodCycles,
                              // After a stall the game goes on from here; it does not race to catch up.
                              std::max(scheduled.hostDeadline + std::chrono::duration_cast<std::chrono::steady_clock::duration>(kVBlankPeriod * s_slower / speed),
                                       std::chrono::steady_clock::now() - std::chrono::milliseconds(turbo ? 12 : 100)),      // turbo: no sprint after a hitch either
                              EeEvent{EeEventType::VBlankStart, 0, 0});
            }
            processEvent(scheduled.event);
        }
    }
}

void EeScheduler::processEvent(const EeEvent &event)
{
    switch (event.type)
    {
    case EeEventType::Stop:
        requestStop();
        break;
    case EeEventType::VBlankStart:
        ++m_vsyncTick;
        { static ps2x::Pace s_pace{"game tick"}; s_pace.beat(m_vsyncTick); }
        watchLoading(m_vsyncTick, m_runtime.memory().getRDRAM()); { extern void saveStateRam(const uint8_t *); saveStateRam(m_runtime.memory().getRDRAM()); }
        followWindow(); quickStart(m_vsyncTick);
        { extern void playerBridge(const uint8_t *, uint32_t); playerBridge(m_runtime.memory().getRDRAM(), uint32_t(m_vsyncTick)); }      // player_bridge.cpp: Godot draws along
        { extern void playerLight(const uint8_t *); playerLight(m_runtime.memory().getRDRAM()); }      // player_light.cpp: soft shading
        { extern void playerPeople(const uint8_t *); playerPeople(m_runtime.memory().getRDRAM()); }     // player_people.cpp: where everybody is
        // PS2X_TICKPOS=<first>,<last>: where person 1 stands at each of these ticks, for comparing speeds
        if (static const char *s_where = std::getenv("PS2X_TICKPOS"); s_where && m_rdram)
        {
            static unsigned from = 0, to = 0; static bool once = false; if (!once) { once = true; std::sscanf(s_where, "%u,%u", &from, &to); } const uint64_t t = g_eeVBlanks;
            auto word = [this](uint32_t a) { uint32_t v = 0; std::memcpy(&v, m_rdram + (a & 0x1FFFFFCu), 4); return v; }; auto real = [&](uint32_t a) { const uint32_t v = word(a); float f; std::memcpy(&f, &v, 4); return f; };
            if (t >= from && t <= to)
                // [37fe88] = all actors of the scene: +10 how many, +14 the list, 80 (hex) bytes each: +0 the person, +5c the body with its place at +20. 63e05c = Jack's health.
                if (const uint32_t m = word(0x37FE88u))
                    for (uint32_t i = 0, o = word(m + 0x14u); i < std::min(word(m + 0x10u), 64u); ++i, o += 0x80u)
                        if (const uint32_t at = word(o + 0x5Cu); at && word(o) == 1u) { std::fprintf(stderr, "\n[at] %u %.2f %.2f %.2f hp %u\n", (unsigned)t, real(at + 0x20u), real(at + 0x24u), real(at + 0x28u), word(0x63E05Cu)); break; }
        }
        // PS2X_TICKDUMP=<first>,<every>,<how many>: main memory to ram_t<n>.bin at these ticks, the game standing still meanwhile (to compare speeds)
        if (static const char *s_dump = std::getenv("PS2X_TICKDUMP"); s_dump && m_rdram)
        {
            static unsigned from = 0, every = 1, many = 0; static bool once = false; if (!once) { once = true; std::sscanf(s_dump, "%u,%u,%u", &from, &every, &many); }
            const uint64_t t = g_eeVBlanks;
            if (t >= from && (t - from) % every == 0 && (t - from) / every < many)
            { char name[64]; std::snprintf(name, sizeof name, "ram_t%06u.bin", (unsigned)t); if (std::FILE *f = std::fopen(name, "wb")) { std::fwrite(m_rdram, 1, 32u << 20, f); std::fclose(f); } }
        }
        ++g_eeVBlanks; playerVBlank();
        m_runtime.memory().gs().vsyncTick.store(m_vsyncTick, std::memory_order_release);
        if ((m_vsyncTick & 1u) != 0u)
        {
            m_runtime.memory().gs().csr.fetch_or(0x2000ull, std::memory_order_acq_rel);
        }
        else
        {
            m_runtime.memory().gs().csr.fetch_and(~0x2000ull, std::memory_order_acq_rel);
        }
        writeGuestU32(m_vsyncFlagAddress, 1u);
        if (m_vsyncTickAddress != 0u)
        {
            const uint32_t physical = m_vsyncTickAddress & 0x1FFFFFFFu;
            if (m_rdram && physical <= PS2_RAM_SIZE - sizeof(uint64_t))
            {
                std::memcpy(m_rdram + physical, &m_vsyncTick, sizeof(m_vsyncTick));
            }
        }
        m_vsyncFlagAddress = 0u;
        m_vsyncTickAddress = 0u;
        completeVSync(m_vsyncTick);
        if (m_gsVSyncCallback != 0u && m_runtime.hasFunction(m_gsVSyncCallback))
        {
            GuestInvocation invocation{};
            invocation.kind = GuestInvocationKind::GsCallback;
            invocation.context.pc = m_gsVSyncCallback;
            SET_GPR_U32(&invocation.context, 4, static_cast<uint32_t>(m_vsyncTick));
            SET_GPR_U32(&invocation.context, 28, m_gsVSyncCallbackGp);
            SET_GPR_U32(&invocation.context, 29, m_gsVSyncCallbackSp);
            SET_GPR_U32(&invocation.context, 31, 0u);
            queueInvocation(std::move(invocation));
        }
        // IOP->EE SIF command acknowledgements. This is the modern "IRQ worker tick": the one
        // place per frame where queueing a guest callback is unambiguously safe, which is why
        // the GS vsync callback above uses it too. Delivering these on the send path instead
        // nests an invocation frame per transferred block and dies after 8.
        if (m_rdram)
        {
            // The sound processor. In turbo it does not run faster: music, voices and noises keep their speed, only the game asks for them sooner. A 1/60 second of the game has its share of sound or none.
            static bool s_heard = true; static auto s_due = std::chrono::steady_clock::now();
            if (s_heard) { ps2x::iop::g_framePart = 1.0; m_runtime.iopFrame(m_rdram); }
            const auto now = std::chrono::steady_clock::now(); static const bool s_old = std::getenv("PS2X_OLDTURBO") != nullptr;
            if (g_gameSpeed.load(std::memory_order_relaxed) > 1 && !g_quickStart && !g_loading && !s_old) { s_due = std::max(s_due, now - kVBlankPeriod * 3); s_heard = now >= s_due; if (s_heard) s_due += kVBlankPeriod; }
            else { s_heard = true; s_due = now; }
            ps2x::iop::g_framePart = 0.0;
            if (s_heard) scheduleEvent(m_eeCycle + kVBlankPeriodCycles / 16u, std::chrono::steady_clock::now(), EeEvent{EeEventType::Dmac, 1u, 1u});
            ps2_stubs::beginSifAckFrame();
            ps2_stubs::deliverPendingEeSifCmdAcks(m_rdram, &m_runtime);
        }
        dispatchIrq(false, 2u);
        break;
    case EeEventType::ExternalWake:
        completeExternalWait(event.id, event.value, KE_OK);
        break;
    case EeEventType::VBlankEnd:
        if (event.id == 1u)
        {
            if (m_rdram) playerBeat(m_rdram);
            scheduleEvent(m_eeCycle + kVBlankDurationCycles, std::chrono::steady_clock::now() + kVBlankDuration, EeEvent{EeEventType::VBlankEnd, 2u, event.value}); break;
        }
        m_runtime.gs().noteDisplay(); { std::lock_guard lock(s_vblankMutex); ++s_vblankEnds; } s_vblankCv.notify_all();     // now the window may fetch the picture
        if (event.id == 2u) break;
        dispatchIrq(false, 3u);
        break;
    case EeEventType::Dmac:
    {
        // A command from the sound processor. It interrupts the game about 20 us after it was sent (value 1), or as soon as the game
        // allows interrupts again: its send function does its bookkeeping with them off. Waiting for the vblank instead let a status
        // report overtake the reply to a block, and the game then overwrote a block of music that had not been fetched yet.
        const GuestThread *running = currentThread();
        const bool off = running && !(running->activeContext().cop0_status & 0x10000u);
        if (event.id == 1u) // the sound processor's clock: 16 steps a frame
        {
            if (!m_rdram) break;
            ps2x::iop::g_framePart = double(event.value) / 16.0;
            m_runtime.iopFrame(m_rdram);
            if (event.value < 15u) scheduleEvent(m_eeCycle + kVBlankPeriodCycles / 16u, std::chrono::steady_clock::now(), EeEvent{EeEventType::Dmac, 1u, event.value + 1u});
        }
        else if (event.value == 0u || off)
        {
            EeEvent later = event;
            later.value = 1u;
            scheduleEvent(m_eeCycle + (event.value == 0u ? 6000u : 600u), std::chrono::steady_clock::now(), later);
        }
        else if (m_rdram)
        {
            ps2_stubs::deliverPendingEeSifCmdAcks(m_rdram, &m_runtime);
        }
        break;
    }
    case EeEventType::Alarm:
    {
        auto it = m_alarms.find(static_cast<int>(event.id));
        if (it == m_alarms.end())
        {
            break;
        }
        const EeAlarm alarm = it->second;
        m_alarms.erase(it);
        GuestInvocation invocation{};
        invocation.kind = GuestInvocationKind::Alarm;
        invocation.context.pc = alarm.handler;
        SET_GPR_U32(&invocation.context, 4, static_cast<uint32_t>(alarm.id));
        SET_GPR_U32(&invocation.context, 5, static_cast<uint32_t>(alarm.ticks));
        SET_GPR_U32(&invocation.context, 6, alarm.argument);
        SET_GPR_U32(&invocation.context, 28, alarm.gp);
        SET_GPR_U32(&invocation.context, 29, alarm.sp);
        SET_GPR_U32(&invocation.context, 31, 0u);
        queueInvocation(std::move(invocation));
        break;
    }
    }
}

void EeScheduler::finishEventWaiters(EeEventFlag &flag, bool interruptSafe)
{
    for (auto it = flag.waiters.begin(); it != flag.waiters.end();)
    {
        GuestThread *waiter = thread(*it);
        assert(waiter != nullptr);
        const EeEventFlagWait wait = std::get<EeEventFlagWait>(waiter->wait.payload);
        if (!eventCondition(flag.bits, wait.bits, wait.mode))
        {
            ++it;
            continue;
        }
        const uint32_t observed = flag.bits;
        writeGuestU32(wait.resultAddress, observed);
        if ((wait.mode & WEF_CLEAR_ALL) != 0u)
        {
            flag.bits = 0;
        }
        else if ((wait.mode & WEF_CLEAR) != 0u)
        {
            flag.bits &= ~wait.bits;
        }
        it = flag.waiters.erase(it);
        makeReady(*waiter, KE_OK, interruptSafe);
    }
}

bool EeScheduler::eventCondition(uint32_t current, uint32_t requested, uint32_t mode)
{
    return (mode & WEF_OR) != 0u ? (current & requested) != 0u
                                 : (current & requested) == requested;
}

int EeScheduler::waitObjectId(const EeWaitState &wait)
{
    switch (wait.reason)
    {
    case EeWaitReason::Semaphore:
        return std::get<EeSemaphoreWait>(wait.payload).id;
    case EeWaitReason::EventFlag:
        return std::get<EeEventFlagWait>(wait.payload).id;
    default:
        return 0;
    }
}

void EeScheduler::writeGuestU32(uint32_t address, uint32_t value)
{
    if (address == 0u)
    {
        return;
    }
    const uint32_t physical = address & 0x1FFFFFFFu;
    if (!m_rdram || physical > PS2_RAM_SIZE - sizeof(value))
    {
        return;
    }
    std::memcpy(m_rdram + physical, &value, sizeof(value));
}

void EeScheduler::waitForEvent()
{
    std::unique_lock lock(m_eventMutex);
    if (!m_events.empty() || m_stopRequested.load(std::memory_order_acquire))
    {
        return;
    }
    const uint64_t timerCycles = m_runtime.memory().cyclesUntilNextEeTimerInterrupt();
    const bool hasTimerDeadline = timerCycles != std::numeric_limits<uint64_t>::max();
    if (m_deadlines.empty() && !hasTimerDeadline)
    {
        // ===== [eventwait] PLAN 12.2257 =====
        // 12.2251b: "work = period - pacingWait" counts ANY idling here as work, because only the
        // pacing wait in processDueDeadlines was instrumented. This is the unbounded one -- entered
        // when there is no ready guest thread and no pending deadline at all. Instrument both.
        {
            const auto ew0 = std::chrono::steady_clock::now();
            m_eventCv.wait(lock, [this]()
                           { return !m_events.empty() || m_stopRequested.load(std::memory_order_acquire); });
            g_eventWaitNs.fetch_add((uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(
                                        std::chrono::steady_clock::now() - ew0).count(),
                                    std::memory_order_relaxed);
            g_eventWaitCount.fetch_add(1ull, std::memory_order_relaxed);
        }
        return;
    }

    uint64_t deadlineCycle = 0u;
    auto hostDeadline = std::chrono::steady_clock::time_point::max();
    if (!m_deadlines.empty())
    {
        const auto next = std::min_element(m_deadlines.begin(), m_deadlines.end(),
                                           [](const ScheduledEvent &left, const ScheduledEvent &right)
                                           {
                                               if (left.deadlineCycle != right.deadlineCycle)
                                               {
                                                   return left.deadlineCycle < right.deadlineCycle;
                                               }
                                               return left.sequence < right.sequence;
                                           });
        deadlineCycle = next->deadlineCycle;
        hostDeadline = next->hostDeadline;
    }
    if (hasTimerDeadline)
    {
        if (m_deadlines.empty() || m_eeCycle + timerCycles < deadlineCycle)
        {
            deadlineCycle = m_eeCycle + timerCycles;
            hostDeadline = std::chrono::steady_clock::now();
        }
    }

    // ===== 12.2261: FIXED. As written in 12.2257 the timestamp AND both fetch_adds sat BEFORE the
    // wait_until, so the interval spanned two adjacent clock reads and this site would have reported
    // ~0 s no matter how long the thread blocked -- and would then have "confirmed" 12.2251's
    // "non-graphics work is close to zero" with an instrument incapable of measuring it. This is the
    // TIMED sibling, which fires whenever a deadline is pending, i.e. the common case.
    const auto ew1 = std::chrono::steady_clock::now();
    const bool signaled = m_eventCv.wait_until(lock, hostDeadline, [this]()
                                               { return !m_events.empty() ||
                                                        m_stopRequested.load(std::memory_order_acquire); });
    g_eventWaitNs.fetch_add((uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(
                                std::chrono::steady_clock::now() - ew1).count(),
                            std::memory_order_relaxed);
    g_eventWaitCount.fetch_add(1ull, std::memory_order_relaxed);
    if (!signaled)
    {
        const uint64_t elapsed = deadlineCycle > m_eeCycle ? deadlineCycle - m_eeCycle : 0u;
        lock.unlock();
        uint64_t remaining = elapsed;
        while (remaining > 0u)
        {
            const uint32_t step = static_cast<uint32_t>(std::min<uint64_t>(remaining, std::numeric_limits<uint32_t>::max()));
            accountCycles(step);
            remaining -= step;
        }
        m_checkpointPending.store(true, std::memory_order_release);
    }
}

void EeScheduler::scheduleEvent(uint64_t deadlineCycle,
                                std::chrono::steady_clock::time_point hostDeadline,
                                EeEvent event)
{
    {
        std::lock_guard lock(m_eventMutex);
        m_deadlines.push_back(ScheduledEvent{deadlineCycle, hostDeadline, event, ++m_eventSequence});
        updateNextDeadline();
    }
    m_eventCv.notify_one();
}

void EeScheduler::updateNextDeadline()
{
    if (m_deadlines.empty())
    {
        m_nextDeadlineCycle.store(0u, std::memory_order_release);
        return;
    }
    const auto it = std::min_element(m_deadlines.begin(), m_deadlines.end(),
                                     [](const ScheduledEvent &left, const ScheduledEvent &right)
                                     {
                                         if (left.deadlineCycle != right.deadlineCycle)
                                         {
                                             return left.deadlineCycle < right.deadlineCycle;
                                         }
                                         return left.sequence < right.sequence;
                                     });
    m_nextDeadlineCycle.store(it->deadlineCycle, std::memory_order_release);
}

bool EeScheduler::hasReadyAtOrAbovePriority(int priority) const
{
    const int last = std::clamp(priority, 0, kPriorityCount - 1);
    for (int p = 0; p <= last; ++p)
    {
        if (!m_readyQueues[static_cast<size_t>(p)].empty())
        {
            return true;
        }
    }
    return false;
}

void EeScheduler::renewTimeSlice()
{
    m_sliceEndCycle = m_eeCycle + kDefaultTimeSliceCycles;
    m_timeSliceExpired = false;
}

void EeScheduler::copyMainContextToRuntime()
{
    const GuestThread *main = thread(kMainThreadId);
    if (main)
    {
        m_runtime.m_cpuContext = main->context;
    }
}

