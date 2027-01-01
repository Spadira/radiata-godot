// Support definitions for src/overrides/radiata_overrides.cpp.
//
// WHY THIS FILE EXISTS. radiata_overrides.cpp needs four families of names that an upstream merge had deleted, together with the lines in CMake
// that build it. For a while it was therefore not compiled and none of its hooks existed. It is in the build again (ps2xRuntime/CMakeLists.txt,
// OVERRIDE_SRC_FILES). Putting the names back one at a time only moved the link error, so they are gathered here.
//
// Of those families:
//   - radiata_fmv.h and the ps2_stubs::radiataFmv* implementations were restored properly, into
//     Kernel/radiata_fmv.h and Kernel/Stubs/MPEG.cpp, because their dependencies
//     (MpegFfmpegDecoder, MpegDecodedFrame, writeDecodedFrameToGuest) all survived upstream.
//   - hleDelayThreadMicroseconds could NOT be restored verbatim: it was written against the
//     pre-#184 threading model (ensureCurrentThreadInfo / THS_WAIT /
//     waitWithGuestExecutionReleasedUntilUnlocked), none of which exists now. Rewritten below
//     against EeScheduler.
//   - the published diagnostic cells are defined here as honest, clearly-labelled storage.

#include "Kernel/Syscalls/Common.h"
#include "ps2_runtime.h"
#include "runtime/ee_scheduler.h"

#include <atomic>
#include <cstdint>

// ---------------------------------------------------------------------------------------------
// Cells the override PUBLISHES and nothing currently consumes.
//
// The override only ever STORES to these; every reader lived in the GS diagnostic code that the
// merge moved to src/lib/GS/ and rewrote (surface dumps, the pointer-identity FMV census). So
// defining them here costs no behaviour -- the writes are a publish, not a control path.
//
// âš  They are therefore NOT live state. Do not read them back and conclude anything about the
// running system: nothing updates them except the override, and nothing acts on them.
std::atomic<uint32_t> g_fmvDbp{0u};
std::atomic<uintptr_t> g_fmvFrameLo{0u};
std::atomic<uintptr_t> g_fmvFrameHi{0u};
std::atomic<uint32_t> g_fmvGuestLo{0u};
std::atomic<uint32_t> g_fmvGuestHi{0u};

// 384080 is code of the title program. In the field and in fights something else lies at that address.
// The guest's boot scene-state, published by the override's dispatch hook at 0x00384080. This is
// the cell PLAN's `scene` telemetry reads. The value is the step of the title program (image 2).
std::atomic<uint32_t> g_radiataSceneState{0u};

// ---------------------------------------------------------------------------------------------
// Per-thread id used by two of the override's diagnostic lines (the heap-op trace and the
// alloc-in-flight record).
//
// âš  NOTHING ASSIGNS TO THIS. Upstream's thread identity lives in EeScheduler
// (currentThreadId()), and a thread_local cannot mirror it without a hook on every switch. It is
// defined so the override links and so those two log lines keep their shape; it will read 0.
// A zero here means "not tracked", NOT "thread 0" -- if either diagnostic ever matters, route it
// through runtime->eeScheduler().currentThreadId() instead of reviving this.
thread_local int g_currentThreadId = 0;

namespace ps2_syscalls
{
    // Native DelayThread (guest 0x00113258; the disc and clock threads take their pauses here), registered by the override.
    //
    // The game's own function takes one of 64 alarms (188480) with interrupts off, and the interrupt of timer 2 gives it
    // back. On the console that is safe: no interrupt can come in between. When this was written, threads and interrupts of
    // the game still ran at the same time on several threads of the PC; an alarm got lost, two sleepers then shared one, and
    // the wake-up for the first went to the wrong semaphore, so it waited forever. Measured then: 4 of 12 boots hung with the
    // game's function, 0 of 12 with this one. Not measured again since one scheduler runs everything.
    //
    // A host mutex cannot fix the guest's race: recompiled functions return to the host
    // mid-function and resume via switch(ctx->pc), so any lock_guard is released partway through
    // the guest's critical section. Replacing the whole call is what works -- this owns its
    // frame. Semantics are exactly "block this thread for usec, then continue", and the
    // per-call semaphore and alarm entry were private to the call, so nothing observable is lost.
    //
    // âš  CONTROL FLOW. delayCurrentThreadMicroseconds is [[noreturn]] -- every EeScheduler wait
    // transfers to the EE dispatcher. The override's call site does this:
    //     ps2_syscalls::hleDelayThreadMicroseconds(rdram, ctx, rt, usec);
    //     setReturnS32(ctx, 0);
    //     ctx->pc = getRegU32(ctx, 31);
    // so for a non-zero delay those last two lines never execute, and the completion lambda
    // below performs that exact epilogue on resume instead. For usec == 0 this returns normally
    // and the call site's own epilogue runs. Both paths leave $v0 = 0 and pc = $ra.
    void hleDelayThreadMicroseconds(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime,
                                    uint32_t usec)
    {
        (void)rdram;
        if (runtime == nullptr || ctx == nullptr)
        {
            return;
        }
        if (usec == 0u)
        {
            // A zero delay is a scheduling hint, not a wait. Returning lets the caller's
            // epilogue run; blocking for 0 us would cost a full transfer for nothing.
            return;
        }

        // The return to $ra is set up before the wait (the wait itself gives $v0 = 0), so that the waiting thread is only
        // data and can go into a save state.
        ctx->pc = GPR_U32(ctx, 31);
        runtime->eeScheduler().delayCurrentThreadMicroseconds(usec, {});
    }
}
