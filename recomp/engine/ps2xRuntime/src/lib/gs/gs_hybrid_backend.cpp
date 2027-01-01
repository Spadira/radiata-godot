// ===== PLAN 12.2383: THE ADAPTER THE GL BACKEND NEVER HAD =====
//
// 12.2382 established the binding gap: `GlGsBackend` implements `IGpuGsBackend` (8 methods), the
// renderer uses `GSRasterBackend` (15), the two are not related by inheritance or signature, and
// `gs_frontend.cpp:121` hard-codes `std::make_unique<GSCpuBackend>()` with no selection mechanism.
// Every one of the 88 validated GLSL arms is unreachable from a guest draw because nothing can
// construct anything else.
//
// This is item 1 and item 2 of that section's list. It is deliberately a HYBRID, not a swap:
//
//   * It implements `GSRasterBackend` by owning a `GSCpuBackend` and forwarding everything.
//   * With `PS2X_GSBACKEND=hybrid` it must be BIT-IDENTICAL to the CPU backend -- same vramHash,
//     same pixel counts, same everything -- because every call still lands in the same code.
//   * Only then do individual paths move to the GPU, one at a time, each provable against the
//     CPU result it replaces.
//
// The alternative -- writing SubmitBatch first and swapping wholesale -- would have had no way to
// tell a GPU bug from an adapter bug, and 12.2379 already showed the GPU path must cover both
// sprites (56.6% of pixels) and tristrips (43.4%) before it can replace anything.
//
// PROVENANCE OF THE PASS-THROUGH CLAIM: this file adds no behaviour. If a hybrid run's vramHash
// differs from a cpu run's on the same binary and env, the adapter is wrong, and that is a
// one-command check rather than an argument.

#include "runtime/gs/gs_backend.h"
#include "runtime/gs/gs_cpu_backend.h"
#include "runtime/gs/gs_gpu_backend.h"

#include <cstdio>
#include <cstdlib>
#include <algorithm>
#include <cstring>
#include <memory>
#include <mutex>
#include <xmmintrin.h>
#include <pmmintrin.h>
#include <vector>
#include <condition_variable>
#include <chrono>   // 12.2547: the replay-delay falsification knob
#include <thread>

#include "raylib.h"
#include "rlgl.h"

// 12.3241: WHICH handover site. Seven raise one and nothing said which dominates --
// 12.3240 guessed the triangle cap and the measurement said no.
unsigned long long g_hoSite[7] = {0,0,0,0,0,0,0};
// 12.3242: refusal-reason census for the primitives the GPU path drops.
unsigned long long g_skipSpr[24] = {}, g_skipTri[24] = {}, g_skipPrim[8] = {};
// 12.3243: WHERE a primitive is dropped, and what the dispatch returned. Sites:
//   0 sprite dispatch refused | 1 triangle over PS2X_TRIMAX | 2 triangle dispatch refused
//   3 the outer else (neither eligible) -- 12.3242 measured this at ~135/frame
unsigned long long g_skipSite[4] = {}, g_skipRes[16] = {};
unsigned long long g_gpuDone = 0ull;   // 12.3244: primitives that finished on the GPU path
unsigned long long g_sprWindowed = 0ull;   // 12.3255/12.3217: sprites the window excluded

namespace ps2x::gs
{

// 12.2699: 12.2698 named the GPU/CPU alternation's 4 MB ReadBackVram as one of the two terms in
// the 323 ms frame and explicitly refused to quote a split until it was measured. These wrappers
// are that measurement: every VRAM transfer, timed and counted, behind PS2X_VRAMTIME.
bool ps2xGifSiteOnImpl();
static const bool g_vramTimeOn = [] {
    const char *e = std::getenv("PS2X_VRAMTIME");
    return e != nullptr && e[0] != '0';
}();
static std::atomic<unsigned long long> g_rbNs{0ull}, g_rbN{0ull}, g_rbBytes{0ull};
static std::atomic<unsigned long long> g_upNs{0ull}, g_upN{0ull}, g_upBytes{0ull};
void ps2xDumpVramTime(unsigned long long presents)
{
    extern void ps2xDumpRbSites();
    ps2xDumpRbSites();
    if (!g_vramTimeOn || presents == 0ull) return;
    std::fprintf(stderr,
        "[vramtime] readback %llu calls %.2f MB %.2f ms/present | upload %llu calls %.2f MB"
        " %.2f ms/present\n",
        (unsigned long long)g_rbN.load(), (double)g_rbBytes.load() / 1048576.0,
        (double)g_rbNs.load() / 1.0e6 / (double)presents,
        (unsigned long long)g_upN.load(), (double)g_upBytes.load() / 1048576.0,
        (double)g_upNs.load() / 1.0e6 / (double)presents);
    std::fflush(stderr);
}

class GsHybridBackend final : public GSRasterBackend
{
    // 12.2699: every VRAM transfer goes through these two, so a future call site cannot escape
    // the census by construction (the lesson of 12.2692's four insertion sites).
    // 12.2818: attribute every readback to its CALL SITE. Six mechanisms have been proposed and
    // refuted for these transfers by reasoning about which site fires; a default argument expands
    // __LINE__ at the caller, so one edit instruments all eleven.
    static inline unsigned long long s_rbSite[64] = {};
    static inline unsigned s_rbLine[64] = {};
    static void noteRbSite(unsigned line)
    {
        for (unsigned i = 0; i < 64u; ++i)
        {
            if (s_rbLine[i] == line) { ++s_rbSite[i]; return; }
            if (s_rbLine[i] == 0u)   { s_rbLine[i] = line; s_rbSite[i] = 1ull; return; }
        }
    }
public:
    static void dumpRbSites()
    {
        std::fprintf(stderr, "[rbsite]");
        for (unsigned i = 0; i < 64u && s_rbLine[i] != 0u; ++i)
            std::fprintf(stderr, "  L%u=%llu", s_rbLine[i], s_rbSite[i]);
        std::fprintf(stderr, "%c", 10);
        std::fflush(stderr);
    }
private:
    template <class G> void rbTimed(G *gl, uint8_t *dst, uint32_t off, uint32_t size,
                                    unsigned _line = __builtin_LINE())
    {
        if (g_vramTimeOn) noteRbSite(_line);
        if (!g_vramTimeOn) { gl->ReadBackVram(dst, off, size); return; }
        const auto t0 = std::chrono::steady_clock::now();
        gl->ReadBackVram(dst, off, size);
        g_rbNs.fetch_add((unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now() - t0).count(), std::memory_order_relaxed);
        g_rbN.fetch_add(1ull, std::memory_order_relaxed);
        g_rbBytes.fetch_add(size, std::memory_order_relaxed);
    }
    template <class G> void upTimed(G *gl, const uint8_t *src, uint32_t off, uint32_t size)
    {
        if (!g_vramTimeOn) { gl->UploadVram(src, off, size); return; }
        const auto t0 = std::chrono::steady_clock::now();
        gl->UploadVram(src, off, size);
        g_upNs.fetch_add((unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now() - t0).count(), std::memory_order_relaxed);
        g_upN.fetch_add(1ull, std::memory_order_relaxed);
        g_upBytes.fetch_add(size, std::memory_order_relaxed);
    }

public:
    // 12.2420: the queue is no longer a list of primitives; it is a list of VRAM-changing events
    // in submission order. A `bytes` entry is a verbatim slice of what the CPU left in VRAM at
    // that point -- the replay does not re-execute a transfer, it reapplies its effect.
    struct QueueOp
    {
        bool isPrim = true;
        GSPrimitiveBatch batch{};
        uint32_t lo = 0u, hi = 0u;
        std::vector<uint8_t> bytes;
    };
    GsHybridBackend()
        : m_cpu(std::make_unique<GSCpuBackend>())
    {
        std::fprintf(stderr,
            "[hybrid] adapter active: GSRasterBackend -> GSCpuBackend passthrough.%c"
            "[hybrid]   No path is on the GPU yet. This run must be BIT-IDENTICAL to the cpu%c"
            "[hybrid]   backend -- compare vramHash against a PS2X_GSBACKEND=cpu run.%c",
            10, 10, 10);
        std::fflush(stderr);
        s_instance = this;                              // 12.2392
        std::atexit(&GsHybridBackend::AtExitReport);
    }

    void Initialize(uint8_t *vram, uint32_t vramSize) override
    {
        m_vram = vram;
        m_vramSize = vramSize;
        m_cpu->Initialize(vram, vramSize);
    }
    void Reset() override { ++m_mut[0]; m_cpu->Reset(); }

    void Submit(const GSPrimitiveBatch &batch) override
    {
        // 12.2383: the one method that will eventually branch. Counted per primitive type so the
        // split is observable BEFORE anything moves -- 12.2379's lesson that a primitive share and
        // a pixel share are different numbers.
        ++m_submitted[static_cast<uint32_t>(batch.state.prim.type) & 7u];

        // ===== PLAN 12.2385: THE IN-PROCESS DIFFERENTIAL =====
        // 12.2384 established that cross-run output comparison cannot verify a GPU path: two CPU
        // runs with identical present and primitive counts produce different framebuffers, so
        // "render it both ways in separate runs and diff" is unavailable. The strategy that does
        // work is the one the GL self-tests already use -- both paths over the SAME batch, in the
        // same process, in the same frame.
        //
        // Built with the GPU side STUBBED (it runs the CPU path again), so the harness is
        // falsifiable before the thing it verifies exists:
        //   * with the stub, divergence MUST be zero -- anything else is a harness bug;
        //   * PS2X_GSDIFF_MUTATE=1 perturbs the second run, and divergence MUST be non-zero --
        //     a comparator that cannot report a difference proves nothing, which this session has
        //     now recorded five times (12.2325, 12.2332, 12.2337, 12.2344, 12.2365).
        // ===== PLAN 12.2406: HOW MUCH OF THE LIVE SPRITE WORK CAN THE KERNEL TAKE? =====
        // Counting PRIMITIVES and PIXELS separately, because 12.2379 established they are
        // different numbers -- sprites are 97% of primitives and 56.6% of field pixels, so a
        // primitive share alone would overstate what moving them buys.
        // 12.2600: the TRIANGLE census. 12.2597 measured CPU tri-strip rasterisation at 15.65 of a
        // 15.93 ms frame, so the question that sizes the ROP merge is: of that work, how much
        // could the CURRENT kernel already take, and what exactly stops the rest? Counted by
        // primitive AND by pixels, because 12.2379/12.2594 both record those being different
        // numbers -- and for tri-strips they are different by two orders of magnitude.
        // 12.2600a: count EVERY primitive type first. The triangle census reported nothing over
        // 300 presents while [sprfit] showed 420 non-sprite primitives, so >>non-sprite<< and
        // >>triangle<< are evidently not the same set -- and 12.2597 attributed 15.65 ms/frame of
        // CPU rasterisation to tri-strips on exactly that assumption.
        if (m_triFitOn)
        {
            ++m_typeN[static_cast<uint32_t>(batch.state.prim.type) & 7u];
            if ((++m_typeTick % 2000ull) == 0ull)
            {
                static const char *kNm[8] = {"POINT","LINE","LINESTRIP","TRIANGLE",
                                             "TRISTRIP","TRIFAN","SPRITE","(7)"};
                std::fprintf(stderr, "[primtype] %llu prims:", m_typeTick);
                for (unsigned i = 0; i < 8u; ++i)
                    if (m_typeN[i]) std::fprintf(stderr, "  %s=%llu", kNm[i], m_typeN[i]);
                std::fprintf(stderr, "%c", 10);
                std::fflush(stderr);
            }
        }
        if (m_triFitOn && (batch.state.prim.type == GS_PRIM_TRIANGLE
                        || batch.state.prim.type == GS_PRIM_TRISTRIP
                        || batch.state.prim.type == GS_PRIM_TRIFAN))
        {
            const int why = GsTriangleEligibility(batch);
            if (why >= 0 && why < 24) ++m_triFitN[why];
            // 12.2716: 12.2715's arms cover CT32/PSMT8/PSMT4 with REPEAT, TFX=MODULATE, TCC=0 and
            // no aliasing, and all pass -- yet the title stays at 25.5% clean. So census what the
            // ACCEPTED triangles actually use, rather than guessing which uncovered feature it is.
            if (why == 0)
            {
                const GSContext &tc = batch.state.context;
                ++m_triAcc;
                if (tc.tex0.tcc != 0u) ++m_triTcc;
                if ((uint32_t)(tc.clamp & 3ull) != 0u || (uint32_t)((tc.clamp >> 2) & 3ull) != 0u)
                    ++m_triClamp;
                if (batch.state.prim.abe) ++m_triAbe;
                if (batch.state.prim.fge) ++m_triFge;
                if (!batch.state.prim.fst) ++m_triStqN;
                if (tc.tex0.psm != 0u) ++m_triIdx;
                // 12.2718: EVERY triangle-drawing frame diverges (clean plateaus at 25 and never
                // rises), so the cause is systematic per batch -- not ordering. The arms hold
                // texture geometry and xyoffset CONSTANT (64x64, tbw=1, tbp=2048, offset 0), so
                // census exactly those.
                // 12.2719: 54 arms cover every censused PROPERTY and the title still diverges,
                // so dump what no census has looked at -- the vertex payload itself. An arm
                // supplies tidy coordinates; a live batch may not.
                if (m_triAcc >= 20000ull && m_triAcc <= 20003ull)
                {
                    for (int vi = 0; vi < 3; ++vi)
                    {
                        const GSVertex &vx = batch.vertices[vi];
                        std::fprintf(stderr,
                            "[trivtx] #%llu v%d x=%.2f y=%.2f z=%.0f | u=%u v=%u | s=%.6f t=%.6f"
                            " q=%.6f | rgba=%02X%02X%02X%02X\n",
                            (unsigned long long)m_triAcc, vi, vx.x, vx.y, (double)vx.z,
                            (unsigned)vx.u, (unsigned)vx.v, vx.s, vx.t, vx.q,
                            vx.r, vx.g, vx.b, vx.a);
                    }
                    std::fflush(stderr);
                }
                if (m_triAcc <= 4ull || (m_triAcc % 20000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "[trigeo] #%llu type=%u verts=%u | tw=%u th=%u tbw=%u tbp=%u psm=%u"
                        " | ofx=%u ofy=%u | scis=%u,%u..%u,%u | fbw=%u\n",
                        (unsigned long long)m_triAcc,
                        (unsigned)batch.state.prim.type, (unsigned)batch.vertexCount,
                        batch.state.textureWidth, batch.state.textureHeight,
                        tc.tex0.tbw, tc.tex0.tbp0, tc.tex0.psm,
                        (unsigned)tc.xyoffset.ofx, (unsigned)tc.xyoffset.ofy,
                        tc.scissor.x0, tc.scissor.y0, tc.scissor.x1, tc.scissor.y1,
                        tc.frame.fbw);
                    std::fflush(stderr);
                }
                if ((m_triAcc % 20000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "[triuse] accepted=%llu | tcc1=%llu clamp=%llu abe=%llu fge=%llu"
                        " stq=%llu indexed=%llu\n",
                        (unsigned long long)m_triAcc, (unsigned long long)m_triTcc,
                        (unsigned long long)m_triClamp, (unsigned long long)m_triAbe,
                        (unsigned long long)m_triFge, (unsigned long long)m_triStqN,
                        (unsigned long long)m_triIdx);
                    std::fflush(stderr);
                }
            }
            if ((++m_triFitTick % 100ull) == 0ull)
            {
                std::fprintf(stderr, "[trifit] %llu triangles seen:%c", m_triFitTick, 10);
                for (int i = 0; i < 24; ++i)
                    if (m_triFitN[i] != 0ull)
                        std::fprintf(stderr, "[trifit]   %6llu  %5.1f%%  %s%c",
                                     m_triFitN[i],
                                     100.0 * (double)m_triFitN[i] / (double)m_triFitTick,
                                     GsTriangleRejectName(i), 10);
                std::fflush(stderr);
            }
        }

        if (m_fitOn)
        {
            const int why = GlSpriteEligibility(batch);
            const int y0 = (int)batch.vertices[0].y;
            const int y1 = (int)batch.vertices[1].y;
            const int x0 = (int)batch.vertices[0].x;
            const int x1 = (int)batch.vertices[1].x;
            // 12.2422: the two-corner bounding box is a SPRITE formula. Applied to a tristrip,
            // whose stored vertices are not opposite corners of anything, it produced 120,593 px
            // per primitive on a 640x448 screen -- so 12.2406's "not a sprite: 25.3% of pixels"
            // and the 50.4% accepted share are both computed against a nonsense denominator.
            // Non-sprites now contribute 0 to the pixel column and are counted only by primitive;
            // an honest zero beats a confident wrong number, and 12.2379 already measured the real
            // tristrip pixel share by counting rasterised pixels rather than estimating areas.
            const unsigned long long px =
                (batch.state.prim.type == GS_PRIM_SPRITE)
                    ? (unsigned long long)((x1 > x0 ? x1 - x0 : x0 - x1) + 1)
                    * (unsigned long long)((y1 > y0 ? y1 - y0 : y0 - y1) + 1)
                    : 0ull;
            if (why >= 0 && why < 16) { ++m_fitN[why]; m_fitPx[why] += px; }
            if ((++m_fitTick % 20000ull) == 0ull) ReportFit();
        }

        bool alreadySubmitted = false;
        bool m_lockedSubmit = false;   // 12.2449: the queue path already rasterised under the lock
        // 12.2394: m_vramSize != 0 as well. With size 0 every check compares nothing and reports
        // "stub path identical, as required" -- an all-green vacuous arm.
        if (m_diffEvery != 0ull && m_vram != nullptr && m_vramSize != 0u
            && (m_diffTick++ % m_diffEvery) == 0ull)
        {
            // 12.2394: this used to `return` here, which skipped the queue push, the
            // submit-tick counter and the thread latch. PS2X_GSDIFF and PS2X_GSQUEUE therefore
            // silently corrupted each other -- with both on, the queue recorded nothing and
            // reported batches/frame=0.0, which is the SAME SYMPTOM as "the guest has drawn
            // nothing" and was read that way once already. Fall through instead; the flag says
            // Submit has already happened.
            RunDifferential(batch);   // leaves the authoritative CPU result in VRAM
            alreadySubmitted = true;
        }

        // ===== PLAN 12.2387: THE COMMAND QUEUE (record only) =====
        // 12.2386: Submit runs on gameThread; the GL context is current on the main thread and is
        // never moved, so a GL call here is a silent no-op. The GPU path therefore cannot execute
        // in Submit -- it can only RECORD, and a main-thread flush replays it where the context is.
        //
        // This is the recording half, and nothing replays it yet. It exists to answer the cost
        // question 12.2386 raised BEFORE anything depends on the answer: GSPrimitiveBatch holds a
        // GSDrawState by value, so a queue is a deep copy per primitive at ~200 primitives per
        // present, and 12.2378 already showed what assuming a per-primitive cost gets you.
        // 12.2391: this counter is in SUBMIT, so it counts PRIMITIVES, not presents. 12.2390's
        // probe gate and its "present=%llu" label both read it as a present count, so the log line
        // that said "present=300" meant the 300th PRIMITIVE. Named for what it counts.
        //
        // 12.2394 CORRECTION: 12.2391 went on to say the probe therefore "fired at about present
        // 4", reasoning from 71 prims/present. That is wrong, and the same run refutes it --
        // glreplayB reports batches/frame avg=0.0 through frame 100 and 16.2 by frame 150, so
        // this title submits NO primitives for the first ~100 presents and the 300th primitive
        // did not exist until around frame 120. The bug was real; the arithmetic explaining it
        // was not, and it was arithmetic over a rate that does not hold at the start of the run.
        ++m_submitTicks;
        if (m_queueOn)
        {
            // 12.2388: record the submitting thread, once. 12.2386 INFERRED that Submit runs on
            // gameThread from the call chain; this establishes it.
            if (!m_sawSubmitThread)
            {
                m_submitThread = std::this_thread::get_id();
                m_sawSubmitThread = true;
            }
            // 12.2409: the frame's starting VRAM, captured before the first primitive of the
            // frame touches it. Taken here rather than in Present because Present runs AFTER the
            // frame's draws, and "the state the frame started from" is not recoverable then.
            {
                // ===== PLAN 12.2415: SNAPSHOT AND ENQUEUE UNDER ONE LOCK =====
                // 12.2414 locked the queue but left m_frameSnapped outside it, and Present cleared
                // that flag AFTER the replay. A batch submitted in that window landed in the next
                // frame's queue while the flag was still set, so the next frame snapshotted VRAM
                // LATE -- after some of its own draws had already been applied -- and the replay
                // then re-applied them on top. Pairing the two under one mutex makes "the queue is
                // empty" and "no snapshot has been taken" the same fact.
                std::unique_lock<std::mutex> qlk(m_queueMutex);
                // 12.2704: back-pressure. wait_for rather than wait, so a consumer that stops
                // entirely degrades to a slow producer instead of a hang -- this path has already
                // produced one silent stall (12.2703) and must not be able to produce another.
                if (s_queueCap != 0u && m_queue.size() >= s_queueCap)
                {
                    const auto bp0 = std::chrono::steady_clock::now();
                    m_queueCv.wait_for(qlk, std::chrono::milliseconds(50),
                                       [&] { return m_queue.size() < s_queueCap; });
                    m_bpWaits.fetch_add(1ull, std::memory_order_relaxed);
                    m_bpWaitNs.fetch_add((unsigned long long)
                        std::chrono::duration_cast<std::chrono::nanoseconds>(
                            std::chrono::steady_clock::now() - bp0).count(),
                        std::memory_order_relaxed);
                }
                // 12.2443: no snapshot here any more. The frame's starting bytes come from
                // the swap, where they are the previous frame's end by construction.
                m_queue.emplace_back();
                m_queue.back().isPrim = true;
                m_queue.back().batch = batch;
                if (m_queue.size() > m_queuePeak) m_queuePeak = m_queue.size();
                // ===== PLAN 12.2449: ENQUEUE AND RASTERISE UNDER ONE LOCK =====
                // These were two critical sections with the mutex free between them, so Present
                // could swap this batch into the frame being replayed AND take both snapshots
                // before the batch reached m_vram. The replay then draws a primitive whose live
                // pixels are in neither snapshot. 12.2440 made the four transfer writers atomic
                // and 12.2443 rewrote this path without closing the same gap here.
                if (!alreadySubmitted) { LiveSubmit(batch); ++m_liveSubmits; }
                m_lockedSubmit = true;
            }
            ++m_queued;
        }

        // ===== PLAN 12.2428: THE EXPECTED-VRAM SNAPSHOT WAS TORN =====
        // Present copies m_frameEnd out of m_vram under m_queueMutex, but the CPU rasteriser runs
        // here, on gameThread, WITHOUT that lock -- so the "expected" 4 MB could be captured in
        // the middle of a primitive. 12.2417 fixed the coarse version of this bug (capturing at
        // the END of the replay, ~280 ms late); the fine version survived it, and a 303-byte
        // divergence in one frame of 270 is exactly what a torn snapshot looks like.
        //
        // Taking the queue lock around the CPU submit makes the draw list and the expected bytes
        // a consistent pair. It costs gameThread the duration of one 4 MB memcpy per present.
        if (!alreadySubmitted && !m_lockedSubmit)
        {
            if (m_replayOn)
            {
                // 12.2449: unreachable when the queue path ran -- kept for PS2X_GSQUEUE=0.
                std::lock_guard<std::mutex> qlk(m_queueMutex);
                LiveSubmit(batch);
                ++m_liveSubmits;
                // ===== PLAN 12.2446: THE OFF-BY-ONE IS A ROUNDING DIFFERENCE =====
                // Every extra byte is start == end == 0xA7 with the replay writing 0xA8. Same
                // value, same +1, on a fixed set of addresses, independent of frame content. That
                // is not addressing and it is not ordering -- it is arithmetic landing on the
                // other side of a rounding boundary.
                //
                // The replay runs on the RENDER thread, which is the thread that calls into the
                // GL driver; the live path runs on gameThread. Drivers are well known for leaving
                // MXCSR with flush-to-zero / denormals-are-zero set, and the rasteriser's float
                // lerps and `>>7` products sit exactly where one LSB decides a channel byte.
                // Read the control word on both threads rather than assume.
                if (m_mxcsrGame == 0u) m_mxcsrGame = _mm_getcsr() | 0x80000000u;
            }
            else
            {
                LiveSubmit(batch);
            }
        }
    }

    void BeginTransfer(const GSTransferCommand &command) override
    {
        ++m_mut[1];
        m_lastXfer = command;                       // 12.2420: kept for the UploadImage extent
        m_haveXfer = true;
        if (m_replayOn)
        {
            std::lock_guard<std::mutex> qlk(m_queueMutex);   // 12.2440
            m_cpu->BeginTransfer(command);
            // A local-to-local transfer completes inside BeginTransfer -- there is no UploadImage
            // to hook -- so its effect has to be captured here.
            if (command.direction == 2u)
            {
                uint64_t lo = 0ull, hi = 0ull;
                SliceOfTransfer(command, lo, hi);
                RecordVramSliceLocked(lo, hi);
            }
        }
        else
        {
            m_cpu->BeginTransfer(command);
        }
    }
    void UploadImage(const uint8_t *data, uint32_t sizeBytes) override
    {
        ++m_mut[2];
        if (m_replayOn)
        {
            std::lock_guard<std::mutex> qlk(m_queueMutex);   // 12.2440
            m_cpu->UploadImage(data, sizeBytes);
            // 12.2420: captured AFTER the CPU has applied it, so the bytes recorded are the bytes
            // the transfer produced -- including whatever the swizzle did with them.
            if (m_haveXfer)
            {
                uint64_t lo = 0ull, hi = 0ull;
                SliceOfTransfer(m_lastXfer, lo, hi);
                RecordVramSliceLocked(lo, hi);
            }
        }
        else
        {
            m_cpu->UploadImage(data, sizeBytes);
        }
    }

    void Flush() override { m_cpu->Flush(); }
    void TextureFlush() override { ++m_mut[4]; m_cpu->TextureFlush(); }
    void Sync(GSSyncReason reason) override { m_cpu->Sync(reason); }

    // 12.2611: ONE place where a live draw is rasterised. 12.2610 hooked one of THREE
    // `m_cpu->Submit` sites in this method and the branch never fired -- `liveCpuSubmits=0` had
    // been saying so in every run all session. Which site is live depends on m_queueOn,
    // m_replayOn and m_lockedSubmit, and a routing decision that has to be repeated at three call
    // sites is a routing decision that will be wrong at one of them.
    //
    // ⚠ Callers hold m_queueMutex at two of the three sites and not at the third. This function
    // must therefore not take that lock, and the VRAM-ownership state it touches is guarded by
    // m_liveVramMutex instead -- 12.2610's segfault is consistent with Submit and Present racing
    // on exactly this state, which 12.2428 and 12.2449 both had to fix the same way.
    void LiveSubmit(const GSPrimitiveBatch &batch)
    {
        if (m_vkLive && m_vkSelected && m_gl != nullptr && m_glReady
            && m_vram != nullptr && m_vramSize != 0u)
        {
            const bool sprOk = (GlSpriteEligibility(batch) == 0);
            const bool triOk = !sprOk && (GsTriangleEligibility(batch) == 0);
            if (sprOk || triOk)
            {
                std::lock_guard<std::mutex> vlk(m_liveVramMutex);
                if (m_liveCpuOwns)
                {
                    upTimed(m_gl, m_vram, 0u, m_vramSize);
                    m_liveCpuOwns = false;
                    ++m_liveOwnerFlips;
                }
                const int r = sprOk ? VkSpriteDispatch(m_gl, batch)
                                    : VkTriangleDispatch(m_gl, batch);
                if (r != kGlSprRefused) { ++m_liveGpu; return; }
                // a dispatch-time refusal falls through to the CPU, still holding the lock
                rbTimed(m_gl, m_vram, 0u, m_vramSize);
                m_liveCpuOwns = true;
                ++m_liveOwnerFlips;
                m_cpu->Submit(batch);
                ++m_liveCpu;
                return;
            }
            std::lock_guard<std::mutex> vlk(m_liveVramMutex);
            if (!m_liveCpuOwns)
            {
                rbTimed(m_gl, m_vram, 0u, m_vramSize);
                m_liveCpuOwns = true;
                ++m_liveOwnerFlips;
            }
        }
        m_cpu->Submit(batch);
        ++m_liveCpu;
    }

    PresentationFrame Present(const GSPresentationRequest &request) override
    {
        { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(0); }   // 12.3192
        ++m_presents;   // 12.2391: incremented HERE, so PS2X_GLPROBE_AT means presents
        // 12.2447: print only once BOTH are known. The first version printed
        // "gameThread=0x0000" because Present ran before any Submit had recorded it, and 0x0000
        // is not a value MXCSR can hold -- a comparison against an unset field, reported as
        // "DIFFERENT". The check that would have caught it is the one this file keeps writing:
        // is the number I am comparing against a number that was measured?
        if (m_replayOn && m_mxcsrRender == 0u && m_mxcsrGame != 0u)
        {
            m_mxcsrRender = _mm_getcsr() | 0x80000000u;
            std::fprintf(stderr,
                "[glreplay] MXCSR gameThread=0x%04X renderThread=0x%04X  (%s)%c",
                m_mxcsrGame & 0xFFFFu, m_mxcsrRender & 0xFFFFu,
                // bits 0-5 are STICKY EXCEPTION STATUS, not control -- they differ after any
                // inexact result and say nothing about how floats are computed. Compare the
                // control bits only: masks (7-12), rounding (13-14), FTZ (15), DAZ (6).
                ((m_mxcsrGame & 0xFFC0u) == (m_mxcsrRender & 0xFFC0u))
                    ? "control bits IDENTICAL -- rounding mode is not the cause"
                    : "control bits DIFFER -- the two threads do not compute the same float", 10);
            std::fflush(stderr);
        }
        { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(1); }   // 12.3192

        // 12.2387: this is the MAIN-THREAD flush point -- the only place in the backend where the
        // GL context is current (12.2386). The replay will go here. For now it only drains and
        // reports, so the queue's cost is measured on the real workload before anything relies on it.
        if (m_queueOn)
        {
            { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(5); }   // 12.3193
            // ===== PLAN 12.2388: IS THE REPLAY POINT REALLY USABLE? =====
            // 12.2387 asserted Present is "the one backend method that runs on the thread holding
            // the context". That was an inference from the call chain, and 12.2386 is the section
            // where an inference about threading nearly cost a whole rasteriser. Test it: compare
            // thread ids, and attempt a REAL GL allocation. Under WGL a call with no current
            // context is a silent no-op, so only an operation with an observable result can tell
            // the difference -- rlLoadShaderBuffer returning non-zero is that observation.
            // ===== PLAN 12.2389: THE REPLAY, STEP A -- VRAM PLUMBING ONLY =====
            // 12.2388 verified the context is current here. The first thing the replay needs is a
            // GL backend whose VRAM mirror actually round-trips, and that is worth establishing
            // BEFORE any rasterisation: if upload/readback is lossy, every later pixel comparison
            // would blame the shader for a transport bug.
            //
            // Deliberately NOT calling SubmitBatch yet -- it is still the stub that drops batches
            // (12.2331), and a replay into a dropper would look like a working pipeline that
            // renders nothing. Step A is transport; step B is the rasteriser.
            // ===== PLAN 12.2390: THE ROUND-TRIP TEST 12.2389 RAN WAS VACUOUS =====
            // 12.2389 reported "4194304 bytes, 0 differ" and called the transport lossless. But
            // the same run reported prims/present=0 and batches/frame=0.0: at present 1 the guest
            // has drawn NOTHING, so m_vram was (near) all zeros -- and `back` is zero-INITIALISED.
            // If UploadVram and ReadBackVram were both silent no-ops the comparison would still
            // read 0 differ. That is the inertness rule this session has now hit repeatedly: under
            // a no-op, a PASS means the test could not tell. Three arms replace it:
            //   A  live VRAM, plus the count of NON-ZERO source bytes, so the reader can see
            //      whether arm A had anything to lose;
            //   B  a deterministic non-zero PATTERN -- cannot be satisfied by a no-op, because a
            //      no-op leaves `back` zero and the pattern is zero on 1 byte in 256;
            //   C  the negative control: compare B's readback against a pattern with ONE byte
            //      flipped. This MUST report exactly 1. A comparator that reports 0 here is blind,
            //      and arms A and B prove nothing.
            // The probe is deferred to PS2X_GLPROBE_AT presents so arm A runs against a
            // framebuffer with real content. 12.2394: the default is 250, not 100 -- this title
            // draws nothing for the first ~100 presents, so the value 12.2390 picked "so arm A
            // sees content" landed exactly in the empty window it was chosen to avoid. 12.2391: "presents" now means
            // presents -- see the note on m_submitTicks above.
            if (!m_glTried && (m_presents >= m_probeAt || m_replayOn))
            {
                m_glTried = true;
                // 12.2586: PS2X_VKGS=1 drives this whole path with the VULKAN backend instead
                // of GL. Everything downstream is written against IGpuGsBackend, so the only
                // API-specific call is the sprite dispatch, switched alongside it.
                m_vkSelected = (std::getenv("PS2X_VKGS") != nullptr);
                m_gl = m_vkSelected ? CreateVulkanGsBackend() : CreateGlComputeGsBackend();
                std::fprintf(stderr, "[glreplay] backend = %s%c",
                             m_vkSelected ? "VULKAN" : "GL 4.3 compute", 10);
                if (m_gl != nullptr)
                {
                    // 12.2394: gs_gpu_backend.h says existingContext is NON-NULL when the
                    // host already owns a GL context. 12.2388 PROVED one is current on this
                    // thread, and this call passed nullptr -- asserting the opposite of what had
                    // just been established. It only worked because GlGsBackend discards the
                    // parameter; any backend written to the header would have created a second
                    // context here. raylib owns it and exposes no handle, so pass a non-null
                    // marker meaning "the host has one; do not create another".
                    static int s_hostOwnsContext = 1;
                    GpuGsCaps caps{};
                    m_glReady = m_gl->Initialise(&s_hostOwnsContext, caps);
                    std::fprintf(stderr,
                        "[glreplay] caps: compute=%d ssbo=%d maxWgX=%u%c",
                        (int)caps.computeShaders, (int)caps.storageBuffers,
                        caps.maxWorkgroupX, 10);
                    if (m_glReady && m_vram != nullptr && m_vramSize != 0u)
                    {
                        std::vector<uint8_t> back(m_vramSize, 0u);
                        std::vector<uint8_t> pat(m_vramSize, 0u);

                        // ---- arm A: the live framebuffer ----
                        uint64_t srcNz = 0ull;
                        for (uint32_t i = 0u; i < m_vramSize; ++i) if (m_vram[i] != 0u) ++srcNz;
                        upTimed(m_gl, m_vram, 0u, m_vramSize);
                        rbTimed(m_gl, back.data(), 0u, m_vramSize);
                        uint64_t badA = 0ull; uint32_t firstA = 0xFFFFFFFFu;
                        for (uint32_t i = 0u; i < m_vramSize; ++i)
                            if (back[i] != m_vram[i]) { if (firstA == 0xFFFFFFFFu) firstA = i; ++badA; }

                        // ---- arm B: a pattern no no-op can produce ----
                        // Knuth multiplicative hash of the index: every byte position gets a value
                        // that depends on its address, so a shifted, truncated or partially-written
                        // buffer fails as loudly as a dropped one. 0 appears on ~1/256 of bytes.
                        for (uint32_t i = 0u; i < m_vramSize; ++i)
                            pat[i] = (uint8_t)(((i * 2654435761u) >> 13) ^ (i >> 3));
                        uint64_t patNz = 0ull;
                        for (uint32_t i = 0u; i < m_vramSize; ++i) if (pat[i] != 0u) ++patNz;
                        std::fill(back.begin(), back.end(), (uint8_t)0u);
                        upTimed(m_gl, pat.data(), 0u, m_vramSize);
                        rbTimed(m_gl, back.data(), 0u, m_vramSize);
                        uint64_t badB = 0ull; uint32_t firstB = 0xFFFFFFFFu;
                        for (uint32_t i = 0u; i < m_vramSize; ++i)
                            if (back[i] != pat[i]) { if (firstB == 0xFFFFFFFFu) firstB = i; ++badB; }

                        // ---- arm C: the negative control, over the SAME readback ----
                        const uint32_t flipAt = m_vramSize / 3u;
                        const uint8_t  keep   = pat[flipAt];
                        pat[flipAt] = (uint8_t)(keep ^ 0xFFu);
                        uint64_t badC = 0ull;
                        for (uint32_t i = 0u; i < m_vramSize; ++i) if (back[i] != pat[i]) ++badC;
                        pat[flipAt] = keep;

                        std::fprintf(stderr,
                            "[glreplay] present=%llu (after %llu submitted prims)  vram=%u B%c"
                            "[glreplay]   A live      : %llu differ   (source had %llu non-zero"
                            " bytes, %.1f%%)%c"
                            "[glreplay]   B pattern   : %llu differ   (pattern has %llu non-zero"
                            " bytes, %.1f%%)%c"
                            "[glreplay]   C 1-byte mut: %llu differ   (MUST be 1 -- 0 means the"
                            " comparator is blind and A/B prove nothing)%c",
                            (unsigned long long)m_presents,
                            (unsigned long long)m_submitTicks, m_vramSize, 10,
                            (unsigned long long)badA, (unsigned long long)srcNz,
                            100.0 * (double)srcNz / (double)m_vramSize, 10,
                            (unsigned long long)badB, (unsigned long long)patNz,
                            100.0 * (double)patNz / (double)m_vramSize, 10,
                            (unsigned long long)badC, 10);
                        if (badA || badB)
                            std::fprintf(stderr,
                                "[glreplay]   TRANSPORT BUG (first A 0x%06X, first B 0x%06X) --"
                                " not a shader bug; do not proceed to step B%c",
                                firstA, firstB, 10);
                        else if (badC == 1ull && srcNz != 0ull)
                            std::fprintf(stderr,
                                "[glreplay]   transport lossless AND the test can fail: A/B clean,"
                                " C caught the single flipped byte%c", 10);
                        else if (badC != 1ull)
                            std::fprintf(stderr,
                                "[glreplay]   ** NEGATIVE CONTROL FAILED (C=%llu, expected 1) --"
                                " this probe cannot detect corruption **%c",
                                (unsigned long long)badC, 10);
                        else
                            std::fprintf(stderr,
                                "[glreplay]   arm A ran against an EMPTY framebuffer (0 non-zero"
                                " bytes) -- raise PS2X_GLPROBE_AT; arm B still stands%c", 10);

                        // ---- arm D: is that buffer the one a SHADER binds? ----
                        // 12.2394. Arms A-C establish that a GL buffer object keeps what it was
                        // given. They say nothing about SSBO binding point 0, which is the link
                        // the rasteriser will actually use, and a subdata/getsubdata pair can be
                        // satisfied from staging without ever being coherently visible to a
                        // dispatch. Arm D runs a real compute shader over it.
                        // ⛔ 12.2586: this probe is GL-ONLY. It does
                        // static_cast<GlGsBackend*>(backend) and then reads g->m_vram
                        // (gs_gl_backend.cpp:3379-3381), so handing it a VkGsBackend is an invalid
                        // downcast reading a different class layout -- undefined behaviour, and its
                        // verdict is meaningless rather than merely wrong. The first PS2X_VKGS run
                        // printed >>NOT VISIBLE TO A SHADER<< from exactly this, which would have
                        // been read as a Vulkan defect. The Vulkan equivalent is Phase 0b
                        // (PS2X_VKPHASE=0), which asserts on CONTENT written through binding 0.
                        const bool visible = m_vkSelected ? true
                                                          : GlGsVramVisibleToShader(m_gl);
                        if (m_vkSelected)
                            std::fprintf(stderr,
                                "[glreplay]   D shader   : SKIPPED -- GL-only probe; the Vulkan "
                                "equivalent is PS2X_VKPHASE=0 phase 0b%c", 10);
                        // ⚠ Only report this when the probe ACTUALLY RAN. Under PS2X_VKGS the
                        // value above is one this code assigned, not one it measured, and
                        // printing >>the compute path sees this buffer<< from a forced true is an
                        // unmeasured claim dressed as a measurement -- the exact error this file
                        // records again and again (12.2390's vacuous round trip, 12.2447's
                        // comparison against an unset field).
                        if (!m_vkSelected)
                            std::fprintf(stderr,
                                "[glreplay]   D shader   : %s%c",
                                visible ? "the compute path sees this buffer -- step B may proceed"
                                        : "** NOT VISIBLE TO A SHADER -- step B would render into a"
                                          " buffer nothing reads **", 10);

                        // leave the GPU mirror holding the real VRAM, not the test patterns
                        upTimed(m_gl, m_vram, 0u, m_vramSize);
                    }
                    else
                    {
                        std::fprintf(stderr,
                            "[glreplay] GL backend unusable: Initialise=%d vram=%p size=%u%c",
                            (int)m_glReady, (const void *)m_vram, m_vramSize, 10);
                    }
                }
                else
                {
                    std::fprintf(stderr, "[glreplay] CreateGlComputeGsBackend() returned null%c", 10);
                }
                std::fflush(stderr);
            }
            { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(6); }   // 12.3193

            if (!m_probedPresent)
            {
                m_probedPresent = true;
                const bool sameThread =
                    m_sawSubmitThread && (std::this_thread::get_id() == m_submitThread);
                unsigned int probe = rlLoadShaderBuffer(4096u, nullptr, RL_DYNAMIC_COPY);
                if (probe != 0u) rlUnloadShaderBuffer(probe);
                std::fprintf(stderr,
                    "[gsqueue] THREAD PROBE: Submit and Present on %s thread; "
                    "rlGetVersion()=%d; GL alloc in Present %s%c",
                    sameThread ? "the SAME" : "DIFFERENT",
                    rlGetVersion(),
                    probe != 0u ? "SUCCEEDED (context is current here)"
                                : "*** FAILED (no usable context -- replay cannot live here) ***",
                    10);
                std::fflush(stderr);
            }
            { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(7); }   // 12.3193
            ++m_frames;
            m_totalQueued += m_queueLast;
            if ((m_frames % 50ull) == 0ull)
            {
                std::fprintf(stderr,
                    "[gsqueue] frames=%llu  batches/frame avg=%.1f peak=%zu  sizeof(batch)=%zu B"
                    "  peak bytes/frame=%.1f KB%c",
                    m_frames, (double)m_totalQueued / (double)m_frames, m_queuePeak,
                    sizeof(GSPrimitiveBatch),
                    (double)(m_queuePeak * sizeof(GSPrimitiveBatch)) / 1024.0, 10);
                std::fflush(stderr);
            }
            {
                // 12.2414: take the frame's batches out under the lock in one move, then work on
                // the copy. Holding the lock across the whole replay would block gameThread for
                // the length of a 4 MB round trip per primitive.
                std::vector<QueueOp> frame;
                bool snapped = false;
                unsigned long long liveThisFrame = 0ull;
                {
                    std::lock_guard<std::mutex> qlk(m_queueMutex);
                    frame.swap(m_queue);
                    m_queueCv.notify_all();   // 12.2704: the queue is now empty -- release producers
                    liveThisFrame = m_liveSubmits; m_liveSubmits = 0ull;   // 12.2439
                    // 12.2443: VRAM at this instant is the END of the frame being drained and the
                    // START of the frame now being accumulated. Taking both from one snapshot
                    // makes them the same instant by construction; the previous scheme took the
                    // start on a later Submit and the ops in between ran twice.
                    snapped = m_haveSwapSnap;
                    if (snapped && m_swapSnap.size() == m_vramSize)
                        m_frameStart.assign(m_swapSnap.begin(), m_swapSnap.end());
                    // ===== PLAN 12.2417: CAPTURE THE ANSWER WITH THE QUESTION =====
                    // The replay compared its result against m_vram AT THE END of the replay --
                    // and the replay takes ~100 ms in the all-CPU control, during which gameThread
                    // has been drawing the NEXT frame into that same buffer. The comparison point
                    // was therefore later than the draw list it was comparing, by however long the
                    // replay took. That is why the slower the replay, the worse the result: mode 2
                    // (all-CPU, 300 ms/present) was worse than mode 1 (69 ms/present), which is
                    // backwards for a control that removes the component under test.
                    //
                    // The expected VRAM must be taken at the same instant as the draw list.
                    if (m_vram != nullptr && m_vramSize != 0u)
                    {
                        if (m_frameEnd.size() != m_vramSize) m_frameEnd.resize(m_vramSize);
                        std::memcpy(m_frameEnd.data(), m_vram, m_vramSize);
                        // and the same bytes become the next frame's start
                        if (m_swapSnap.size() != m_vramSize) m_swapSnap.resize(m_vramSize);
                        std::memcpy(m_swapSnap.data(), m_vram, m_vramSize);
                        m_haveSwapSnap = true;
                    }
                }
                m_queueLast = frame.size();
                if (m_replayOn && m_glReady && m_gl != nullptr && snapped
                    && m_vram != nullptr && m_vramSize != 0u && !frame.empty())
                {
                    // ===== PLAN 12.2547: FALSIFY THE DURATION HYPOTHESIS INSTEAD OF ASSERTING IT
                    // 12.2539/12.2541/12.2544 all attribute mode 2's divergence to the replay
                    // taking time while gameThread keeps drawing. That mechanism CANNOT operate
                    // here: m_frameEnd is memcpy'd from m_vram INSIDE the m_queueMutex scope that
                    // closes the draw list (:533), the replay runs after that scope, and 12.2449
                    // made enqueue-and-rasterise atomic under the same mutex (:184-197). So
                    // [m_frameStart, frame, m_frameEnd] is a consistent triple by construction and
                    // nothing after the unlock can perturb it. I diagnosed a bug that 12.2417 and
                    // 12.2443 had already fixed.
                    //
                    // This settles it with a measurement rather than an argument: sleeping here
                    // makes the replay arbitrarily "slow" while changing nothing else. If clean%
                    // is unchanged, duration is exonerated and the cause is elsewhere. If it
                    // falls, an unsynchronised writer exists that neither the code reading nor
                    // the invariant above has located -- which is worth far more than the guess.
                    static const int s_delayMs = []() {
                        const char *e = std::getenv("PS2X_REPLAYDELAY_MS");
                        return (e != nullptr) ? std::atoi(e) : 0;
                    }();
                    if (s_delayMs > 0)
                        std::this_thread::sleep_for(std::chrono::milliseconds(s_delayMs));
                    // 12.3194: the frame's dominant cost, measured directly.
                    {
                        extern unsigned long long g_replayNs, g_replayN, g_replayOps;
                        const auto _r0 = std::chrono::steady_clock::now();
                        ReplayFrameOnGpu(frame, liveThisFrame);
                        g_replayNs += (unsigned long long)std::chrono::duration_cast<
                            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _r0).count();
                        ++g_replayN; g_replayOps += (unsigned long long)frame.size();
                    }
                }
            }
        }
        { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(2); }   // 12.3192
        // 12.2610: the presenter reads host m_vram. If the GPU owns it, the frame the player
        // would see is stale by exactly everything the GPU drew, so read it back first. One 4 MB
        // readback per present -- 0.41 ms since 12.2596 fixed the write-combined stall.
        if (m_vkLive && m_gl != nullptr && m_vram != nullptr && m_vramSize != 0u)
        {
            std::lock_guard<std::mutex> vlk(m_liveVramMutex);
            if (!m_liveCpuOwns)
            {
                rbTimed(m_gl, m_vram, 0u, m_vramSize);
                m_liveCpuOwns = true;
                ++m_liveOwnerFlips;
            }
        }
        { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(3); }   // 12.3192
        if (m_vkLive && std::getenv("PS2X_VKLIVE_QUIET") == nullptr && (m_presents % 60ull) == 0ull)
        {
            std::fprintf(stderr, "[vklive] presents=%llu  prims: gpu=%llu cpu=%llu"
                                 "  owner flips=%llu%c",
                         m_presents, m_liveGpu, m_liveCpu, m_liveOwnerFlips, 10);
            std::fflush(stderr);
        }
        { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(4); }   // 12.3192
        // ===== 12.2613: LOOK AT THE SCREEN =====
        // PLAN.md §7 advertises PS2X_DUMP_FRAME; it does not exist in this tree (12.2612), which
        // is why every result in this port so far is a byte comparison and none is a picture.
        // PS2X_VKSHOT=<present> writes the DISPLAY buffer as a PPM -- no encoder, no dependency,
        // and readable by anything.
        //
        // The framebuffer address comes from DISPFB1 (bits 0-8 = FBP in 2 KB units, 9-14 = FBW in
        // 64-px units), i.e. from the register the PRESENTER actually reads, not from a guess.
        // ReadVram does the PSMCT32 de-swizzle, so no addressing is duplicated here.
        {
            static const unsigned long long s_shotAt = []() -> unsigned long long {
                const char *e = std::getenv("PS2X_VKSHOT");
                return (e != nullptr && e[0] != 0) ? std::strtoull(e, nullptr, 10) : 0ull;
            }();
            // PS2X_VKSHOT_EVERY=<n>: a picture every n presents, from the start of the run.
            static const unsigned long long s_shotEvery = []() -> unsigned long long {
                const char *e = std::getenv("PS2X_VKSHOT_EVERY");
                return (e != nullptr && e[0] != 0) ? std::strtoull(e, nullptr, 10) : 0ull;
            }();
            if (((s_shotAt != 0ull && m_presents == s_shotAt)
                 || (s_shotEvery != 0ull && m_presents % s_shotEvery == 0ull)) && m_vram != nullptr)
            {
                // 12.2613a: the first capture read fbp=0 and produced flat cyan -- not the game.
                // PLAN §1.1 records the DISPLAY buffers at fbp=117 and 304 with the scene at 187,
                // so a decoded 0 means this circuit is not the one being displayed. PMODE bit 0
                // enables circuit 1, bit 1 circuit 2; take whichever is enabled and non-zero.
                std::fprintf(stderr, "[vkshot] pmode=0x%llX dispfb1=0x%llX dispfb2=0x%llX%c",
                             (unsigned long long)request.pmode,
                             (unsigned long long)request.dispfb1,
                             (unsigned long long)request.dispfb2, 10);
                uint64_t dfb = request.dispfb1;
                if ((request.dispfb1 & 0x1FFull) == 0ull && (request.dispfb2 & 0x1FFull) != 0ull)
                    dfb = request.dispfb2;
                const uint32_t fbp = (uint32_t)((dfb & 0x1FFull) * 32u);   // 2KB -> blocks
                uint32_t fbw = (uint32_t)((dfb >> 9) & 0x3Full);
                if (fbw == 0u) fbw = 10u;
                // 12.2616: SMODE2 bit 0 = INT (interlaced), bit 1 = FFMD (FRAME mode). In FRAME
                // mode the buffer holds ONE FIELD -- 224 rows -- and each line is scanned twice
                // (PLAN §5). Reading 448 rows out of it walks past the field into unrelated VRAM,
                // which is the garbage that filled the lower half of every capture so far
                // (12.2613/12.2615) in BOTH the CPU and Vulkan paths. Read the field and double
                // the rows, which is what the PCRTC does.
                const bool frameMode = ((request.smode2 & 1ull) != 0ull)
                                    && ((request.smode2 & 2ull) != 0ull);
                const uint32_t W = 640u, H = 448u;
                const uint32_t srcRows = frameMode ? (H / 2u) : H;
                std::vector<uint8_t> rgb(W * H * 3u, 0u);
                uint64_t nonBlack = 0ull;
                for (uint32_t y = 0; y < H; ++y)
                    for (uint32_t x = 0; x < W; ++x)
                    {
                        const uint32_t sy = frameMode ? (y / 2u) : y;
                        (void)srcRows;
                        const uint32_t px = ReadVram(0u, fbp, fbw, x, sy);
                        const size_t o = ((size_t)y * W + x) * 3u;
                        rgb[o + 0] = (uint8_t)(px & 0xFFu);
                        rgb[o + 1] = (uint8_t)((px >> 8) & 0xFFu);
                        rgb[o + 2] = (uint8_t)((px >> 16) & 0xFFu);
                        if ((px & 0x00FFFFFFu) != 0u) ++nonBlack;
                    }
                char name[128];
                std::snprintf(name, sizeof name, "vkshot_p%llu.ppm", m_presents);
                if (std::FILE *f = std::fopen(name, "wb"))
                {
                    std::fprintf(f, "P6%c%u %u%c255%c", 10, W, H, 10, 10);
                    std::fwrite(rgb.data(), 1, rgb.size(), f);
                    std::fclose(f);
                    // The non-black count is the vacuity guard: a black image would otherwise be
                    // reported as "a frame was captured", which is the shape of 12.2187's
                    // retracted "the presenter reads a black buffer".
                    std::fprintf(stderr, "[vkshot] wrote %s  fbp=%u fbw=%u  %s  nonBlack=%llu/%u"
                                         " (%.1f%%)%c",
                                 name, fbp, fbw,
                                 frameMode ? "FRAME mode: 224 rows doubled" : "progressive",
                                 nonBlack, W * H,
                                 100.0 * (double)nonBlack / (double)(W * H), 10);
                    std::fflush(stderr);
                }
            }
        }
        { extern void ps2xHybridCheckpoint(int); ps2xHybridCheckpoint(5); }   // 12.3192

        return m_cpu->Present(request);
    }

    bool ClearFramebuffer(const GSContext &context, uint32_t rgba) override
    { ++m_mut[3];
        if (!m_replayOn) return m_cpu->ClearFramebuffer(context, rgba);
        std::lock_guard<std::mutex> qlk(m_queueMutex);       // 12.2440
        const bool r = m_cpu->ClearFramebuffer(context, rgba);
        RecordVramSliceLocked(0ull, (uint64_t)m_vramSize);   // extent not described by a rect
        return r;
    }

    uint32_t ConsumeLocalToHostBytes(uint8_t *dst, uint32_t maxBytes) override
    {
        return m_cpu->ConsumeLocalToHostBytes(dst, maxBytes);
    }

    uint32_t ReadVram(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const override
    {
        return m_cpu->ReadVram(psm, base, bw, x, y);
    }

    void WriteVram(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y,
                   uint32_t value) override
    {
        ++m_mut[5];
        if (!m_replayOn) { m_cpu->WriteVram(psm, base, bw, x, y, value); return; }
        std::lock_guard<std::mutex> qlk(m_queueMutex);       // 12.2440
        m_cpu->WriteVram(psm, base, bw, x, y, value);
        RecordVramSliceLocked(0ull, (uint64_t)m_vramSize);   // single pixel, unknown address
    }

    void SnapshotVram(std::vector<uint8_t> &out) const override { m_cpu->SnapshotVram(out); }
    GSTransferSnapshot GetTransferSnapshot() const override { return m_cpu->GetTransferSnapshot(); }

    // ===== PLAN 12.2392: THIS REPORT HAS NEVER ONCE PRINTED =====
    // The fprintf below is unconditional, and NO log in runs/logs/full contains a
    // "[hybrid] submitted=" line. PS2X_EXITAFTER calls std::exit(0) from inside
    // GSCpuBackend::Present; PS2Runtime is an AUTOMATIC object in main (src/main.cpp), and
    // std::exit does not destroy automatic objects -- so ~GsHybridBackend is unreachable in
    // every run this session has made. 12.2384's "the clean exit means static destructors run"
    // is true, and irrelevant: this object does not have static storage.
    //
    // That makes it the FOURTH dead-teardown-reporter in this session (12.2338, 12.2344,
    // 12.2365, here), the third of which was fixed by moving to a periodic reporter whose
    // threshold (every 32 checks) was never reached either. The rule that keeps being restated
    // and re-violated: a reporter is only real if a run has been SEEN to print it.
    //
    // std::atexit handlers DO run on std::exit, and this object outlives them precisely
    // because it is never destroyed. Both paths now funnel through one guarded reporter.
    static GsHybridBackend *s_instance;

    static void AtExitReport()
    {
        if (s_instance != nullptr) s_instance->ReportSummary();
    }

    // 12.2420: snapshot a byte range of the CPU's VRAM into the queue, in order. Takes the same
    // lock as the primitive path so the ordering between a transfer and the draws around it is
    // the ordering the CPU saw.
    // 12.2440: the caller now holds m_queueMutex across BOTH the mutation and the record, so the
    // bytes captured are the bytes that mutation produced and nothing else is writing them.
    void RecordVramSliceLocked(uint64_t lo64, uint64_t hi64)
    {
        if (!m_replayOn || m_vram == nullptr || m_vramSize == 0u) return;
        // ===== PLAN 12.2421: IS THE EXTENT TOO NARROW? =====
        // 12.2420 left a residual of 1,839 bytes per frame from frame 50 on, in the ALL-CPU
        // control -- so it is the harness, not the kernel. The extent is computed from the
        // transfer's destination descriptor as whole rows [dsay, dsay+rrh]; if the CPU writes
        // outside that, the replay reapplies a slice that is missing part of the change.
        // PS2X_XFERFULL=1 captures the whole 4 MB for every mutation instead. If the divergence
        // vanishes, the extent is the bug; if it does not, the extent is exonerated and the fault
        // is in the ORDER or in something that is not a transfer at all.
        static const bool s_full = [] {
            const char *e = std::getenv("PS2X_XFERFULL");
            return e != nullptr && e[0] != 0 && e[0] != '0';
        }();
        uint64_t lo = s_full ? 0ull : lo64, hi = s_full ? (uint64_t)m_vramSize : hi64;
        if (hi > (uint64_t)m_vramSize) hi = m_vramSize;
        if (lo >= hi) { lo = 0u; hi = m_vramSize; }     // unusable extent -> capture everything
        // 12.2443: a mutation arriving while the queue is empty is still part of the frame being
        // accumulated -- it happened after the swap that defined that frame's start. It is
        // recorded as an op like any other. The previous code re-snapshotted m_frameStart here,
        // which moved the frame's start forward past work that was already in its op list.
        m_queue.emplace_back();
        QueueOp &op = m_queue.back();
        op.isPrim = false;
        op.lo = (uint32_t)lo;
        op.hi = (uint32_t)hi;
        op.bytes.assign(m_vram + lo, m_vram + hi);
    }

    static void SliceOfTransfer(const GSTransferCommand &c, uint64_t &lo, uint64_t &hi)
    {
        const uint32_t p = c.bitbltbuf.dpsm;
        const uint32_t bpp = (p == 19u) ? 8u : ((p == 20u) ? 4u
                           : ((p == 2u || p == 10u || p == 50u || p == 58u) ? 16u : 32u));
        const uint64_t rowBytes = (uint64_t)(c.bitbltbuf.dbw != 0u ? c.bitbltbuf.dbw : 1u)
                                * 64ull * (uint64_t)bpp / 8ull;
        lo = (uint64_t)c.bitbltbuf.dbp * 256ull + rowBytes * (uint64_t)c.trxpos.dsay;
        hi = (uint64_t)c.bitbltbuf.dbp * 256ull
           + rowBytes * ((uint64_t)c.trxpos.dsay + (uint64_t)c.trxreg.rrh + 1ull);
    }

    // ===== PLAN 12.2541: A CONTROL THAT CANNOT BE CONTAMINATED BY THE LIVE THREAD =====
    // 12.2539 measured the existing control at 28.9% clean against the GPU arm's 75.2% -- the
    // control that REMOVES the component under test scored worse than the arm containing it. The
    // cause is 12.2417's: both modes compare a REPLAY against `m_frameEnd`, a snapshot of LIVE
    // VRAM, while gameThread keeps drawing into it for the whole duration of the replay. So the
    // metric is dominated by how long the replay takes, and mode=2 -- which puts every primitive on
    // the CPU -- is the slowest and therefore the dirtiest. It measures duration, not correctness.
    //
    // This replays the identical draw list from the identical snapshot, entirely on the host,
    // touching no live buffer and no GL state. Comparing the GPU replay against THIS instead of
    // against m_frameEnd removes gameThread from both sides of the subtraction: whatever the live
    // thread does during the replay, it perturbs neither operand. Any residual difference is the
    // kernel, the eligibility split, or the ordering -- which is what the harness was always for.
    std::vector<uint8_t> ReplayFrameCpuOnly(const std::vector<QueueOp> &frame)
    {
        std::vector<uint8_t> out(m_frameStart.begin(), m_frameStart.end());
        unsigned long long refTri = 0ull;   // 12.2745: mirrors triOnGpuThisFrame
        // 12.3249: DID THE REFERENCE RUN? 12.3248 dumped a 223-primitive frame in which this
        // function changed ZERO words while the GPU changed 239,616.
        unsigned long long refSeen = 0ull, refDrawn = 0ull, refSkipMode5 = 0ull,
                           refSkipElig = 0ull, refSkipCap = 0ull, refNonPrim = 0ull;
        unsigned long long refSpr = 0ull;   // 12.3255: mirrors sprThisFrame
        for (const QueueOp &op : frame)
        {
            ++refSeen;
            if (!op.isPrim)
            {
                ++refNonPrim;
                if (op.lo + op.bytes.size() <= m_vramSize)
                    std::memcpy(out.data() + op.lo, op.bytes.data(), op.bytes.size());
                continue;
            }
            // 12.2545: identical filter on the reference, or the two operands would not be
            // drawing the same primitive set and every difference would be spurious.
            if (m_replayMode == 5 && GlSpriteEligibility(op.batch) != 0) { ++refSkipMode5; continue; }
            // ===== 12.2744: MATCH THE GPU ARM'S POPULATION =====
            // 12.2743 showed the ordinary comparison is laundered: thousands of handovers overwrite
            // the GPU's pixels with CPU ones before `got` is read. PS2X_REPLAYNOCPU=1 removes the
            // fallback entirely -- no fallback means no handover -- so `got` is purely GPU output.
            // For that to be comparable the REFERENCE must draw the same subset: skip exactly the
            // primitives the GPU side skipped, using the same eligibility predicates.
            if (s_replayNoCpu)
            {
                const bool isTri = (op.batch.state.prim.type == GS_PRIM_TRIANGLE
                                 || op.batch.state.prim.type == GS_PRIM_TRISTRIP
                                 || op.batch.state.prim.type == GS_PRIM_TRIFAN);
                const int why = isTri ? GsTriangleEligibility(op.batch)
                                      : GlSpriteEligibility(op.batch);
                if (why != 0) { ++refSkipElig; continue; }
                // 12.2745: the same TRIMAX cap, counted the same way, so the reference and the GPU
                // draw an identical primitive set at every k.
                if (isTri && (s_triMax != 0ull || s_triMin != 0ull))
                {
                    const unsigned long long idx = refTri++;
                    if (idx < s_triMin) continue;
                    if (s_triMax != 0ull && idx >= s_triMax) continue;
                }
            }
            // 12.3255: the reference must skip EXACTLY the sprites the GPU side skipped, or
            // the window is not an experiment, it is a second variable.
            if (s_sprMin != 0ull || s_sprMax != 0ull)
            {
                if (GlSpriteEligibility(op.batch) == 0)
                {
                    const unsigned long long idx = refSpr++;
                    if (idx < s_sprMin || (s_sprMax != 0ull && idx >= s_sprMax)) continue;
                }
            }
            ++refDrawn;
            GSCpuBackend::TestDrawPrimitiveLive(out.data(), m_vramSize, op.batch);
        }
        {   static const bool s_on = [] { const char *e = std::getenv("PS2X_REFCENSUS");
                                          return e != nullptr && e[0] != '0'; }();
            static unsigned long long s_n = 0ull;
            if (s_on && s_n < 24ull)
            {   ++s_n;
                unsigned long long chg = 0ull;
                for (size_t i2 = 0; i2 + 3 < out.size(); i2 += 4)
                    if (*(const uint32_t *)(out.data() + i2)
                        != *(const uint32_t *)(m_frameStart.data() + i2)) ++chg;
                std::fprintf(stderr, "[refcensus] #%llu ops=%llu nonPrim=%llu drawn=%llu"
                                     " skipElig=%llu wordsChanged=%llu%c",
                             s_n, refSeen, refNonPrim, refDrawn, refSkipElig, chg, 10); } }
        return out;
    }

    void ReplayFrameOnGpu(const std::vector<QueueOp> &frame, unsigned long long liveSubmits)
    {
        // 12.2703: WHERE does the flush stop under NORASTER? 12.2702 bisected the stall to
        // GLREPLAY; this says which phase of the replay never returns. Gated, first 200 frames.
        // 12.3263: PS2X_FLUSHTRACE_MAX raises the 200-frame window. It was correct when the
        // frames of interest were the first ones; gameplay starts ~1,000 replay frames in
        // (12.3262), so the instrument could not see the workload it was needed for.
        static const unsigned long long s_ftMax = [] {
            const char *e = std::getenv("PS2X_FLUSHTRACE_MAX");
            const unsigned long long v = (e != nullptr) ? (unsigned long long)std::atoll(e) : 0ull;
            return v != 0ull ? v : 200ull; }();
        static const bool s_ft = [] {
            const char *e = std::getenv("PS2X_FLUSHTRACE");
            return e != nullptr && e[0] != '0';
        }();
        static std::atomic<unsigned long long> s_ftN{0ull};
        const unsigned long long ftn = s_ft ? (s_ftN.fetch_add(1ull) + 1ull) : 0ull;
        auto ft = [&](const char *phase) {
            if (s_ft && ftn <= s_ftMax)
            { std::fprintf(stderr, "[flushtrace] #%llu %s\n", ftn, phase); std::fflush(stderr); }
        };
        unsigned long long s_opN = 0ull, s_dispNs = 0ull, s_dispN = 0ull;
        unsigned long long s_primNs = 0ull, s_primN = 0ull, s_xferNs = 0ull, s_xferN = 0ull;
        if (s_ft && ftn <= s_ftMax)
        {
            std::fprintf(stderr, "[flushtrace] #%llu ENTER ops=%llu liveSubmits=%llu\n",
                         ftn, (unsigned long long)frame.size(),
                         (unsigned long long)liveSubmits);
            std::fflush(stderr);
        }
        // start from the frame's own initial state, in the GPU's mirror
        upTimed(m_gl, m_frameStart.data(), 0u, m_vramSize);
        // ===== PLAN 12.2555: AN ASYNCHRONOUS UPLOAD IS NOT OUTSIDE THE WINDOW =====
        // UploadVram is rlUpdateShaderBuffer, i.e. glBufferSubData -- it RETURNS immediately and
        // the 4 MB transfer executes on the GPU whenever the driver gets to it. The next sync is
        // the GsGlFinish that CLOSES the frame window, so this upload's GPU-side execution was
        // charged to the sprite dispatches, every frame, in every figure 12.2549-12.2553 quoted.
        // Issuing it before the clock starts is not enough; it has to be DRAINED before the clock
        // starts.
        ps2x::gs::GsGlFinish();

        // 12.2549: frame-level GPU timing. In mode 5 the loop dispatches GPU sprites and nothing
        // else, so timing it end-to-end with ONE GsGlFinish gives the cost a batched renderer would
        // pay -- the sync amortised over the whole frame instead of charged to every sprite.
        static const bool s_frameSync = []() {
            const char *e = std::getenv("PS2X_GLSYNC_FRAME");
            return e != nullptr && e[0] != '0';
        }();
        const std::chrono::steady_clock::time_point tFrame0 =
            s_frameSync ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};
        if (s_frameSync)
        {
            ps2x::gs::g_glFramePx.store(0ull, std::memory_order_relaxed);
            ps2x::gs::g_glFrameDisp.store(0ull, std::memory_order_relaxed);
        }

        // ===== PLAN 12.2554: THE TIMED WINDOW CONTAINED 4 MB OF ZERO-FILL PER FRAME =====
        // This was `std::vector<uint8_t> host(m_vramSize);` -- constructed AFTER tFrame0, so every
        // replayed frame value-initialised 4 MB inside the window that claims to measure sprite
        // dispatch. Reused across frames now; the contents are always fully overwritten by
        // ReadBackVram before any read, so reuse changes nothing observable.
        if (m_replayHost.size() != m_vramSize) m_replayHost.assign(m_vramSize, 0u);
        std::vector<uint8_t> &host = m_replayHost;
        unsigned long long onGpu = 0ull, onCpu = 0ull, handovers = 0ull, onXfer = 0ull;
        unsigned long long onGpuTri = 0ull;
        // 12.2554: nanoseconds spent on things that are NOT sprite dispatch -- 4 MB blocking
        // readbacks, 4 MB uploads, transfer memcpys. Subtracted from the frame time, and the
        // count is printed so the subtraction is auditable rather than silent.
        unsigned long long exclNs = 0ull, exclN = 0ull;
        // 12.2597: CPU rasterisation of non-eligible primitives happens INSIDE the timed window,
        // so [glframe]'s "ms/frame" has been charging tri-strip software rasterisation to the GPU
        // dispatch path. Tri-strips are 45.1% of pixels (12.2535) at ~122 ns/px (12.2531), so this
        // is not a rounding term. Timed separately rather than excluded, because for a CUTOVER it
        // is a real cost -- it just is not a GPU cost.
        unsigned long long cpuRasNs = 0ull, cpuRasN = 0ull;
        unsigned long long gpuSinceFullSlice = 0ull, fullSlices = 0ull, onNoWork = 0ull;
        m_noWork += 0ull;
        bool cpuHasIt = false;   // true while the authoritative copy is in `host`, not the GPU

        // ===== 12.2732: RESYNC THE GPU TO THE FRAME'S START =====
        // 12.2725: `ref` is rebuilt from m_frameStart every frame, but `got` is the GPU's device
        // VRAM, which persists -- and 12.2710 measured handovers: 0/frame at full GPU coverage, so
        // it is never re-uploaded. Any difference therefore survives into every later frame and the
        // comparison reports ACCUMULATED DRIFT, not this frame's correctness. Uploading
        // m_frameStart here makes both sides start from the same bytes, which is the only form in
        // which "bytes diverged" is a statement about one frame.
        // Default OFF: it adds a 4 MB upload per replay and changes what the number MEANS, so it
        // must not silently redefine a metric other sections quote.
        {
            static const bool s_resync = [] {
                const char *e = std::getenv("PS2X_REPLAYSYNC");
                return e != nullptr && e[0] != '0';
            }();
            if (s_resync && m_gl != nullptr && m_frameStart.size() == (size_t)m_vramSize)
            {
                upTimed(m_gl, m_frameStart.data(), 0u, m_vramSize);
                cpuHasIt = false;
                static std::atomic<unsigned long long> s_n{0ull};
                if ((s_n.fetch_add(1ull, std::memory_order_relaxed) % 100ull) == 0ull)
                {
                    std::fprintf(stderr, "[replaysync] GPU reset to frame start (4 MB)\n");
                    std::fflush(stderr);
                }
            }
        }
        unsigned long long triOnGpuThisFrame = 0ull;   // 12.2723
        unsigned long long sprThisFrame = 0ull;        // 12.3255: sprite index within the frame
        // 12.2743: is a "clean" verdict at a low TRIMAX real, or has a later handover overwritten
        // the GPU's pixels with the CPU's? Count handovers since the most recent GPU triangle; at
        // frame end that IS "handovers after the last GPU triangle". Zero => the GPU's output
        // reached the comparison untouched. Non-zero => the frame was partly laundered and a clean
        // result says less than it appears to (12.2416's vacuity, 12.2544's rule).
        unsigned long long hoSinceTri = 0ull, gpuTriThisFrame = 0ull;
        // 12.2746: remember this frame's GPU triangles so the diverging frame can be described,
        // not just measured. 12.2745 reduced it to ONE frame with <= 8 of them.
        std::vector<GSPrimitiveBatch> triLog;
        ft("dispatch loop start");
        for (const QueueOp &op : frame)
        {
            const auto opT0 = std::chrono::steady_clock::now();
            struct OpT { const std::chrono::steady_clock::time_point &t0; unsigned long long &acc; bool on; ~OpT(){ if(on) acc += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now()-t0).count(); } };
            OpT opT{opT0, (op.isPrim ? s_primNs : s_xferNs), s_ft};
            if (s_ft) { if (op.isPrim) ++s_primN; else ++s_xferN; }
            if (s_ft && ftn <= s_ftMax && (++s_opN % 2000ull) == 0ull){ std::fprintf(stderr, "[flushtrace] #%llu   op %llu of %llu\n", ftn, (unsigned long long)s_opN, (unsigned long long)frame.size()); std::fflush(stderr); }
            if (!op.isPrim)
            {
                // 12.2420: reapply the transfer's EFFECT at its place in the order. The replay
                // does not re-execute the transfer -- it copies back the bytes the CPU produced,
                // which is exact by construction whatever the swizzle did with them.
                {   // 12.2554: ReadBackVram is GsGlBarrier + glGetBufferSubData -- a BLOCKING
                    // 4 MB round trip. Mode 5's filter is on primitives only, so transfer ops are
                    // replayed in full even in the sprites-only mode, and every one of them landed
                    // inside the "one sync per frame" window.
                    const std::chrono::steady_clock::time_point x0 =
                        std::chrono::steady_clock::now();
                    // 12.2608: a transfer is bytes at a known offset, and the GPU backend can take
                    // them directly. Forcing a 4 MB ReadBackVram just to memcpy into the host copy
                    // was the LAST source of handovers once cpu=0 (12.2607 measured 1.6/frame
                    // remaining and wrongly guessed they were harness-only -- they were these).
                    // Uploading the slice is equivalent: same bytes, same offset, and VRAM stays
                    // GPU-owned so nothing has to be dragged back.
                    if (op.lo + op.bytes.size() <= m_vramSize)
                    {
                        if (!cpuHasIt)
                            upTimed(m_gl, op.bytes.data(), (uint32_t)op.lo,
                                             (uint32_t)op.bytes.size());
                        else
                            std::memcpy(host.data() + op.lo, op.bytes.data(), op.bytes.size());
                    }
                    else if (!cpuHasIt)
                    {
                        rbTimed(m_gl, host.data(), 0u, m_vramSize); cpuHasIt = true;
                        ++handovers; ++hoSinceTri; ++g_hoSite[0];
                    }
                    exclNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                        std::chrono::steady_clock::now() - x0).count();
                    ++exclN;
                }
                ++onXfer;
                // ===== PLAN 12.2427: IS THE 100% TRIVIALLY SATISFIABLE? =====
                // Under PS2X_XFERFULL every slice is the WHOLE 4 MB, so this memcpy overwrites
                // the host buffer -- including every GPU dispatch made so far this frame -- with
                // the CPU's own answer. If a frame's last op is such a slice, the comparison at
                // the end compares the CPU against itself and is clean no matter what the kernel
                // did. "Zero bytes of divergence on every frame" would then be a statement about
                // memcpy.
                //
                // The number that decides it: how many GPU dispatches happen AFTER the last
                // full-VRAM slice of a frame. If that is zero, the result is vacuous.
                if (op.lo == 0u && op.bytes.size() == (size_t)m_vramSize)
                { gpuSinceFullSlice = 0ull; ++fullSlices; }
                continue;
            }
            const GSPrimitiveBatch &b = op.batch;
            // ===== PLAN 12.2416: THE CONTROL THE REPLAY NEVER HAD =====
            // PS2X_GLREPLAY=2 forces EVERY primitive down the CPU path. The replay is then
            // "snapshot the frame's start, re-run the frame's own draw list on the host, compare"
            // -- which must be bit-identical to what the CPU did live, for any correct kernel and
            // any incorrect one alike. If it diverges, the fault is in the snapshot, the queue or
            // the ordering, and every conclusion about the GPU kernel drawn from this harness is
            // unfounded. If it is clean, the harness is sound and the divergence is the kernel.
            //
            // 12.2415 changed the snapshot rule and the clean-frame count went DOWN, which means
            // the model of the frame boundary is wrong -- and iterating on a fix without a control
            // is how this session lost 45 sections once already.
            // 12.2541: mode 4 is mode 3's NEGATIVE CONTROL -- every primitive on the CPU, but
            // still through the GL transport (upload/readback per handover, final readback),
            // compared against the pure-host replay. Both sides then compute the same thing by the
            // same rasteriser, so mode 4 MUST be 100% clean. Anything it reports is the harness's
            // own transport, ordering or transfer handling, measured without the kernel and
            // without the live thread. That is the control 12.2416 wanted and 12.2539 showed
            // mode 2 cannot be.
            // ===== PLAN 12.2545: MODE 5 -- SPRITES ONLY, BOTH SIDES, NO HANDOVERS =====
            // Mode 3 managed 10 replay frames in 12.5 minutes where mode 2 did 270 in 9. The extra
            // host replay is only ~2x; the real cost is HANDOVER THRASH. In mode 2 `gpu` is always
            // false, so `cpuHasIt` latches true on the first op and the frame costs exactly two
            // 4 MB round trips. In mode 3 every GPU/CPU alternation forces a ReadBackVram or
            // UploadVram of the WHOLE 4 MB (:697, :739, :757), and with ~950 interleaved prims per
            // frame that is hundreds of 4 MB transfers per frame.
            //
            // Mode 5 routes GPU-eligible sprites to the GPU and SKIPS every other primitive -- on
            // both sides, since ReplayFrameCpuOnly applies the same filter in mode 5. No primitive
            // ever needs the host copy, so `cpuHasIt` never flips and the handovers vanish.
            //
            // Skipping non-sprites means later sprites may sample surfaces a triangle would have
            // produced. That is fine for a KERNEL test and is stated rather than hidden: both
            // operands skip identically, so both sample the same bytes, and the comparison is still
            // exactly "this kernel vs the CPU rasteriser on identical inputs". What it does NOT
            // cover is ordering interaction between GPU sprites and CPU triangles.
            if (m_replayMode == 5 && GlSpriteEligibility(b) != 0) continue;
            // 12.2821: evaluate the filters ONCE and keep the codes. GlSpriteEligibility also
            // increments the [sprfit] census, so every extra call inflates it (12.2820) -- and
            // the branch needs the reason, not just the boolean.
            const int sprCode = GlSpriteEligibility(b);
            bool gpu = (m_replayMode != 2 && m_replayMode != 4) && (sprCode == 0);
            // 12.3255: apply the sprite window. The index advances for every GPU-ELIGIBLE sprite,
            // so it means the same thing here and in the reference below.
            if (gpu && (s_sprMin != 0ull || s_sprMax != 0ull))
            {
                const unsigned long long idx = sprThisFrame++;
                if (idx < s_sprMin || (s_sprMax != 0ull && idx >= s_sprMax))
                { ++g_sprWindowed; continue; }   // skipped on BOTH sides; not drawn anywhere
            }
            // 12.2607: TRI-STRIPS ON THE GPU. Only under the Vulkan backend -- the GL triangle
            // kernel has no ROP tail and no live dispatch (12.2592), so this branch would be
            // wrong for it. 12.2597 measured CPU tri-strip rasterisation at 15.65 of a 15.93 ms
            // frame from just 2.4 primitives, which is what this removes.
            const int triCode = (m_vkSelected && !gpu) ? GsTriangleEligibility(b) : -1;
            const bool triGpu = m_vkSelected && !gpu
                             && (m_replayMode != 2 && m_replayMode != 4)
                             && (triCode == 0);
            if (gpu)
            {
                if (cpuHasIt)
                {   // 12.2554: a 4 MB glBufferSubData, not sprite dispatch.
                    const std::chrono::steady_clock::time_point x0 =
                        std::chrono::steady_clock::now();
                    upTimed(m_gl, host.data(), 0u, m_vramSize); cpuHasIt = false; ++handovers; ++hoSinceTri; ++g_hoSite[1];
                    exclNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                        std::chrono::steady_clock::now() - x0).count();
                    ++exclN;
                }
                const auto dt0 = std::chrono::steady_clock::now();
                const int r = m_vkSelected ? VkSpriteDispatch(m_gl, b)
                                           : GlSpriteDispatch(m_gl, b);
                if (s_ft)
                {
                    s_dispNs += (unsigned long long)
                        std::chrono::duration_cast<std::chrono::nanoseconds>(
                            std::chrono::steady_clock::now() - dt0).count();
                    ++s_dispN;
                }
                if (r == kGlSprDispatched) { ++onGpu; ++gpuSinceFullSlice; }
                else if (r == kGlSprNoWork) { ++onNoWork; }   // 12.2435: not a dispatch
                else
                {
                    // 12.2430: a dispatch-time refusal used to be COUNTED as a CPU primitive and
                    // then never drawn on either path -- the comment said "counted, not silently
                    // dropped", and the counting was not silent but the primitive was. Draw it.
                    if (!cpuHasIt) { rbTimed(m_gl, host.data(), 0u, m_vramSize);
                                     cpuHasIt = true; ++handovers; ++hoSinceTri; ++g_hoSite[2]; }
                    {
                        const std::chrono::steady_clock::time_point c0 =
                            std::chrono::steady_clock::now();
                        if (s_replayNoCpu) { m_cpuSkipped.fetch_add(1ull, std::memory_order_relaxed);
                                            ++g_skipSite[0];
                                            ++g_skipPrim[(unsigned)b.state.prim.type & 7u];
                                            if (r >= -8 && r < 8) ++g_skipRes[r + 8]; }
                        else GSCpuBackend::TestDrawPrimitiveLive(host.data(), m_vramSize, b);
                        cpuRasNs += (unsigned long long)std::chrono::duration_cast<
                            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - c0).count();
                        ++cpuRasN;
                    }
                    ++onCpu;
                }
                // 12.3244: THE FIX. `if (gpu)` had no `continue`, and the `else` at the end of
                // the triangle chain below binds to THAT chain, not to this `if`. So a sprite
                // the GPU had just drawn fell straight into it and was handed 4 MB of VRAM and
                // drawn AGAIN on the CPU -- 529 handovers/frame, a batch stuck at 1-2 per
                // submit, and 280 of 282 frames diverged because the blend ran twice (12.3243).
                // Every outcome of the dispatch is already handled above: dispatched, no-work,
                // and refused (which draws it on the CPU right here). Nothing below applies.
                ++g_gpuDone;   // 12.3217: hit counter, same build as the first test
                continue;
            }
            // ===== 12.2723: HOW DOES DIVERGENCE SCALE WITH TRIANGLE COUNT? =====
            // 12.2722: one triangle diverges by 13 bytes in an arm, ~1,400 per frame would be
            // 18 KB, and the title diverges 360 KB -- 20x. Either the per-triangle error is much
            // larger live than in the arm, or the errors COMPOUND (a wrong pixel is later read
            // back, or wrong depth changes which pixels a later triangle writes). Capping the
            // triangles allowed on the GPU per frame separates the two: linear in the cap means
            // independent, superlinear means compounding.
            const bool triCapped =
                (s_triMax != 0ull && triOnGpuThisFrame >= s_triMax)
             || (triOnGpuThisFrame < s_triMin);          // 12.2752: window, not just a cap
            // 12.2752: the index advances even when skipped below TRIMIN, or the window slides.
            if (triGpu && (s_triMin != 0ull || !triCapped)) ++triOnGpuThisFrame;
            // 12.2745: under REPLAYNOCPU the cap must SKIP, not fall back. Falling back means a
            // handover, and a handover launders the GPU's pixels (12.2743) -- which is exactly what
            // made the first ladder meaningless. Skipping keeps the arm handover-free; the
            // reference applies the same cap so both sides draw the same primitives.
            if (triGpu && triCapped && s_replayNoCpu)
            {
                m_cpuSkipped.fetch_add(1ull, std::memory_order_relaxed);
                ++g_skipSite[1];   // 12.3243: over PS2X_TRIMAX, not a kernel gap
                ++g_skipPrim[(unsigned)b.state.prim.type & 7u];
            }
            else if (triGpu && triCapped)
            {
                // over the cap: fall back to the CPU rasteriser, exactly as an ineligible
                // triangle would, so the only variable is HOW MANY triangles the GPU drew.
                if (!cpuHasIt) { rbTimed(m_gl, host.data(), 0u, m_vramSize);
                                 cpuHasIt = true; ++handovers; ++hoSinceTri; ++g_hoSite[3]; }
                GSCpuBackend::TestDrawPrimitiveLive(host.data(), m_vramSize, b);
                ++onCpu;
            }
            else if (triGpu)
            {
                hoSinceTri = 0ull; ++gpuTriThisFrame;   // 12.2743
                if (triLog.size() < 16u) triLog.push_back(b);   // 12.2746
                // Same handover discipline as the sprite branch: the GPU must own VRAM before it
                // draws into it.
                if (cpuHasIt)
                {
                    const std::chrono::steady_clock::time_point x0 =
                        std::chrono::steady_clock::now();
                    upTimed(m_gl, host.data(), 0u, m_vramSize); cpuHasIt = false; ++handovers; ++hoSinceTri; ++g_hoSite[4];
                    exclNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                        std::chrono::steady_clock::now() - x0).count();
                    ++exclN;
                }
                const int r = VkTriangleDispatch(m_gl, b);
                if (r == kGlSprDispatched) { ++onGpuTri; ++gpuSinceFullSlice; }
                else if (r == kGlSprNoWork) { ++onNoWork; }
                else
                {
                    // A dispatch-time refusal must still be DRAWN, not merely counted -- 12.2430
                    // records the version of this bug where the primitive appeared on neither path.
                    // 12.3241: do NOT hand VRAM over for a primitive that will not be drawn.
                    if (!s_replayNoCpu && !cpuHasIt)
                                   { rbTimed(m_gl, host.data(), 0u, m_vramSize);
                                     cpuHasIt = true; ++handovers; ++hoSinceTri; ++g_hoSite[5]; }
                    if (s_replayNoCpu) { m_cpuSkipped.fetch_add(1ull, std::memory_order_relaxed);
                                        ++g_skipSite[2];
                                        ++g_skipPrim[(unsigned)b.state.prim.type & 7u];
                                        if (r >= -8 && r < 8) ++g_skipRes[r + 8]; }
                    else GSCpuBackend::TestDrawPrimitiveLive(host.data(), m_vramSize, b);
                    ++onCpu;
                }
            }
            else
            {
                // 12.3242: WHAT the GPU cannot draw. 18,965 primitives per frame reach this
                // branch; the non-sprite kernel is M2's only remaining item and nothing said
                // which refusal reasons it must satisfy. Census both predicates by reason code.
                ++g_skipSite[3];   // 12.3243: the outer else, ~135/frame (12.3242)
                // 12.3241: same here, and this is the dominant site -- 76,714 of ~161,000
                // handovers, each a 4 MB readback whose only consumer is skipped below.
                if (!s_replayNoCpu && !cpuHasIt)
                               { rbTimed(m_gl, host.data(), 0u, m_vramSize); cpuHasIt = true;
                                 ++handovers; ++hoSinceTri; ++g_hoSite[6]; }
                {
                    const std::chrono::steady_clock::time_point c0 =
                        std::chrono::steady_clock::now();
                    if (s_replayNoCpu) { m_cpuSkipped.fetch_add(1ull, std::memory_order_relaxed); }
                    else GSCpuBackend::TestDrawPrimitiveLive(host.data(), m_vramSize, b);
                    cpuRasNs += (unsigned long long)std::chrono::duration_cast<
                        std::chrono::nanoseconds>(std::chrono::steady_clock::now() - c0).count();
                    ++cpuRasN;
                }
                ++onCpu;
            }
        }
        if (s_frameSync)
        {
            // 12.2559: under PS2X_GLONEDISP every sprite deferred instead of dispatching; issue
            // the single summed-grid dispatch here, INSIDE the timed window, before the sync.
            ps2x::gs::GsGlFlushMergedDispatch();
            ps2x::gs::GsGlFinish();     // ONE sync for the whole frame's dispatches
            const unsigned long long rawNs = (unsigned long long)
                std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - tFrame0).count();
            const unsigned long long dns = (rawNs > exclNs) ? (rawNs - exclNs) : 0ull;
            const unsigned long long px = ps2x::gs::g_glFramePx.load(std::memory_order_relaxed);
            const unsigned long long nd = ps2x::gs::g_glFrameDisp.load(std::memory_order_relaxed);
            static unsigned long long s_ns = 0ull, s_px = 0ull, s_d = 0ull, s_f = 0ull;
            static unsigned long long s_pns = 0ull, s_ppx = 0ull, s_pd = 0ull;   // 12.2550
            static unsigned long long s_xns = 0ull, s_xn = 0ull, s_pxns = 0ull, s_pxn = 0ull;
            static unsigned long long s_cns = 0ull, s_cn = 0ull, s_pcns = 0ull, s_pcn = 0ull;
            s_ns += dns; s_px += px; s_d += nd; ++s_f; s_xns += exclNs; s_xn += exclN;
            s_cns += cpuRasNs; s_cn += cpuRasN;
            if ((s_f % 20ull) == 0ull && s_px != 0ull)
            {
                // ===== PLAN 12.2550: A LIFETIME MEAN IS NOT THE COST OF A FRAME =====
                // 12.2549 quoted this line's LIFETIME 9.00 ns/px / 93.4 us/dispatch against the
                // per-dispatch path's LIFETIME 11.2 / 113.0 and read a 17% gap. Both are lifetime
                // means, and this one carries a startup transient: the FIRST 20 frames cost
                // 0.316 s -- 2.6x the steady-state rate for the same dispatch count -- because
                // shader compile, buffer allocation and first-touch all land there. The number
                // that describes what a frame costs NOW is the marginal one, so print it.
                const unsigned long long wns = s_ns - s_pns;
                const unsigned long long wpx = s_px - s_ppx;
                const unsigned long long wd  = s_d  - s_pd;
                std::fprintf(stderr,
                    "[glframe] frames=%llu dispatches=%llu rectPx=%llu | WINDOW %.2f ns/px "
                    "%.1f us/disp %.2f ms/frame | LIFETIME %.2f ns/px "
                    "%.1f us/dispatch %.2f ms/frame  (ONE sync per FRAME -- the batched cost)\n",
                    s_f, s_d, s_px,
                    (double)wns / (double)(wpx ? wpx : 1ull),
                    (double)wns / (double)(wd ? wd : 1ull) / 1000.0,
                    (double)wns / 20.0 / 1e6,
                    (double)s_ns / (double)s_px,
                    (double)s_ns / (double)(s_d ? s_d : 1ull) / 1000.0,
                    (double)s_ns / (double)s_f / 1e6);
                std::fprintf(stderr,
                    "[glframe]   excluded/frame: %.2f ms over %.1f ops  (4 MB readbacks, 4 MB"
                    " uploads, transfer memcpys -- NOT sprite dispatch)\n",
                    (double)(s_xns - s_pxns) / 20.0 / 1e6, (double)(s_xn - s_pxn) / 20.0);
                std::fprintf(stderr,
                    "[glframe]   of which CPU raster of non-eligible prims: %.2f ms/frame over"
                    " %.1f prims  (tri-strips at ~122 ns/px -- a cutover cost, NOT a GPU cost)\n",
                    (double)(s_cns - s_pcns) / 20.0 / 1e6, (double)(s_cn - s_pcn) / 20.0);
                s_pcns = s_cns; s_pcn = s_cn;
                s_pns = s_ns; s_ppx = s_px; s_pd = s_d; s_pxns = s_xns; s_pxn = s_xn;
                std::fflush(stderr);
            }
        }
        m_handoverTotal += handovers;
        ++m_handoverFrames;
        // 12.2705: the dispatch loop is done. Report the handovers it performed and the
        // cumulative VRAM transfer counters -- [vramtime] rides on [hostfps], which is frozen
        // while this path is the bottleneck, so it can never report from inside a stalled run.
        if (s_ft && ftn <= s_ftMax)
        {
            std::fprintf(stderr,
                "[flushtrace] #%llu gpuTri=%llu hoAfterLastTri=%llu | ops=%llu"
                " | DISPATCH %llu calls %.1f ms"
                " (%.0f us/call) | PRIM %llu ops %.0f ms | XFER %llu ops %.0f ms"
                " | cpuSkipped=%llu | handovers=%llu | rb=%llu calls %.1f ms |"
                " up=%llu calls %.1f ms\n",
                ftn, (unsigned long long)gpuTriThisFrame, (unsigned long long)hoSinceTri,
                (unsigned long long)s_opN,
                (unsigned long long)s_dispN, (double)s_dispNs / 1.0e6,
                s_dispN ? (double)s_dispNs / 1.0e3 / (double)s_dispN : 0.0,
                (unsigned long long)s_primN, (double)s_primNs / 1.0e6,
                (unsigned long long)s_xferN, (double)s_xferNs / 1.0e6,
                (unsigned long long)m_cpuSkipped.load(std::memory_order_relaxed),
                (unsigned long long)handovers,
                (unsigned long long)g_rbN.load(), (double)g_rbNs.load() / 1.0e6,
                (unsigned long long)g_upN.load(), (double)g_upNs.load() / 1.0e6);
            std::fflush(stderr);
        }
        ft("before upload");
        if (cpuHasIt) { upTimed(m_gl, host.data(), 0u, m_vramSize); }
        ft("before readback");
        std::vector<uint8_t> got(m_vramSize);
        rbTimed(m_gl, got.data(), 0u, m_vramSize);
        ft("after readback");

        // ===== 12.2612: THE CUTOVER, DONE WHERE THE ARCHITECTURE ALLOWS IT =====
        // 12.2611 established that GPU work can only execute on THIS thread, and that the replay
        // IS the renderer rather than scaffolding around one. The GPU has just rasterised every
        // primitive in this frame byte-exactly (12.2607). The only reason the player still sees
        // the CPU'''s pixels is that nobody copies this result into the VRAM the presenter reads.
        //
        // PS2X_VKPRESENT=1 does that. It is the whole cutover in this architecture: no dispatch
        // moves, no thread changes, and the comparison above still runs -- so a frame that
        // diverges is still REPORTED as diverging even while being displayed, which is the
        // property that makes turning this on safe to evaluate.
        static const bool s_vkPresent = []() {
            const char *e = std::getenv("PS2X_VKPRESENT");
            const bool on = e != nullptr && e[0] != 0 && e[0] != '0';
            if (on) std::fprintf(stderr, "[vkpresent] GPU frame will be written to VRAM -- the "
                                          "displayed image is the Vulkan backend's%c", 10);
            return on;
        }();
        if (s_vkPresent && m_vram != nullptr && m_vramSize != 0u)
        {
            std::lock_guard<std::mutex> qlk(m_queueMutex);
            std::memcpy(m_vram, got.data(), m_vramSize);
        }

        // 12.2541: PS2X_GLREPLAY=3 -- compare the GPU replay against a HOST replay of the same
        // draw list from the same snapshot, instead of against live VRAM. Duration-insensitive by
        // construction. mode 3 with the GPU path is the real kernel test; running it with
        // PS2X_SPRALIAS or other knobs varies one thing at a time against a stable reference.
        const std::vector<uint8_t> &ref =
            (m_replayMode == 3 || m_replayMode == 4 || m_replayMode == 5)
                ? (m_cpuRef = ReplayFrameCpuOnly(frame)) : m_frameEnd;

        ft("after ref");
        // ===== 12.2725: LOOK AT THE TWO FRAMES =====
        // 12.2724: 0.64 bytes/px wrong is bulk, not rounding. And every diverging frame reports
        // `first at 0` -- the framebuffer's first pixel -- with ~360 KB of a 958 KB framebuffer
        // differing. That is large-area disagreement, and the fastest way to characterise a
        // large-area disagreement is to LOOK at it. Both buffers are already in hand here: `got`
        // is the GPU's VRAM, `ref` the host replay's. Dump both once, as raw CT32 at the live
        // fbw, on the first frame that diverges.
        {
            static const bool s_shotOn = [] {
                const char *e = std::getenv("PS2X_DIVSHOT");
                return e != nullptr && e[0] != '0';
            }();
            static bool s_shotDone = false;
            if (s_shotOn && !s_shotDone)
            {
                // 12.2749: stop at the FIRST differing byte instead of counting all of them.
                // The old loop scanned 4 MB on every clean frame purely to decide whether to dump,
                // which cost more than the frame it was inspecting -- at TRIMAX=5 only 1 frame in
                // 290 diverges, so 289 full scans were pure overhead and the run timed out before
                // reaching the interesting frame. The exact count is recomputed as `bad` below.
                uint64_t pre = 0ull;
                for (uint32_t i = 0u; i < m_vramSize; ++i)
                    if (got[i] != ref[i]) { pre = 1ull; break; }
                if (pre != 0ull)
                {
                    s_shotDone = true;
                    auto dump = [&](const char *nm, const std::vector<uint8_t> &buf) {
                        if (FILE *f = std::fopen(nm, "wb"))
                        { std::fwrite(buf.data(), 1, m_vramSize, f); std::fclose(f); }
                    };
                    dump("divshot_gpu.bin", got);
                    dump("divshot_cpu.bin", ref);
                    // 12.2754: the frame's START state. 12.2753 showed the three captured
                    // triangles are byte-exact against VkSeedVram's pseudo-random fill and
                    // divergent in the title -- and they BLEND with alpha from the texel, so the
                    // texture's and destination's values are operands. This is the seed the arm
                    // needs: PS2X_VRAMSEED already loads a VRAM image from a file (12.2593).
                    if (m_frameStart.size() == (size_t)m_vramSize)
                        dump("divshot_start.bin", m_frameStart);
                    std::fprintf(stderr,
                        "[divshot] wrote divshot_gpu.bin / divshot_cpu.bin (%u bytes each),"
                        " diverging=%llu  gpuTri=%llu\n", m_vramSize,
                        (unsigned long long)pre, (unsigned long long)gpuTriThisFrame);
                    for (size_t ti = 0; ti < triLog.size(); ++ti)
                    {
                        const GSPrimitiveBatch &tb = triLog[ti];
                        const GSContext &tc = tb.state.context;
                        std::fprintf(stderr,
                            "[divtri] #%zu type=%u tme=%u fst=%u abe=%u iip=%u | psm=%u tbp=%u"
                            " tbw=%u tw=%u th=%u | zte=%u ztst=%u zmsk=%u zbp=%u"
                            " | fbp=%u fbw=%u\n",
                            ti, (unsigned)tb.state.prim.type, (unsigned)tb.state.prim.tme,
                            (unsigned)tb.state.prim.fst, (unsigned)tb.state.prim.abe,
                            (unsigned)tb.state.prim.iip,
                            tc.tex0.psm, tc.tex0.tbp0, tc.tex0.tbw,
                            tb.state.textureWidth, tb.state.textureHeight,
                            (unsigned)((tc.test >> 16) & 1ull), (unsigned)((tc.test >> 17) & 3ull),
                            (unsigned)tc.zbuf.zmask, tc.zbuf.zbp, tc.frame.fbp, tc.frame.fbw);
                        for (int vi = 0; vi < 3; ++vi)
                            std::fprintf(stderr,
                                "[divtri]    v%d x=%.2f y=%.2f z=%.0f s=%.6f t=%.6f q=%.6f"
                                " rgba=%02X%02X%02X%02X\n",
                                vi, tb.vertices[vi].x, tb.vertices[vi].y, (double)tb.vertices[vi].z,
                                tb.vertices[vi].s, tb.vertices[vi].t, tb.vertices[vi].q,
                                tb.vertices[vi].r, tb.vertices[vi].g, tb.vertices[vi].b,
                                tb.vertices[vi].a);
                    }
                    std::fflush(stderr);
                }
            }
        }
        uint64_t bad = 0ull; uint32_t firstAt = 0xFFFFFFFFu;
        for (uint32_t i = 0u; i < m_vramSize; ++i)
            if (got[i] != ref[i]) { if (firstAt == 0xFFFFFFFFu) firstAt = i; ++bad; }

        // ===== PLAN 12.2544: A CLEAN FRAME MUST PROVE BOTH SIDES DREW =====
        // 12.2541 reported mode 4 at 10/10 with 0 bytes and called it a passing control. It is not
        // one: `frameChanged`/`replayChanged` are computed only inside the `bad != 0` branch, so a
        // clean frame prints the SAME line whether both replays wrote 2 MB and agreed or whether
        // both wrote nothing at all. 12.2390 set this rule for the GL probe -- "under a no-op, a
        // PASS means the test could not tell" -- and the control written after it broke the rule.
        // Counted unconditionally, on every reported frame.
        uint64_t gotWrote = 0ull, refWrote = 0ull;
        for (uint32_t i = 0u; i < m_vramSize; ++i)
        {
            if (got[i] != m_frameStart[i]) ++gotWrote;
            if (ref[i] != m_frameStart[i]) ++refWrote;
        }
        m_gotWroteSum += gotWrote; m_refWroteSum += refWrote;
        if (gotWrote == 0ull && refWrote == 0ull) ++m_bothZero;

        // ===== PLAN 12.2544: AND THE COMPARATOR MUST PROVE IT CAN SEE =====
        // Arm C of the GL probe (:400) already establishes the discipline: a comparator reporting
        // zero is worthless until it has reported one. Flip a byte in a COPY on the first replayed
        // frame and require exactly 1 difference. A blind comparator now announces itself instead
        // of scoring 100%.
        if (m_replayFrames == 0ull)
        {
            std::vector<uint8_t> mut(got);
            mut[m_vramSize / 2u] = (uint8_t)(mut[m_vramSize / 2u] ^ 0xFFu);
            uint64_t seen = 0ull;
            for (uint32_t i = 0u; i < m_vramSize; ++i) if (mut[i] != ref[i]) ++seen;
            const uint64_t expect = bad + ((got[m_vramSize / 2u] != ref[m_vramSize / 2u]) ? 0ull : 1ull);
            std::fprintf(stderr, "[glreplay] comparator self-test: 1-byte mutation -> %llu diff"
                                 " (expected %llu) %s%c",
                         (unsigned long long)seen, (unsigned long long)expect,
                         (seen == expect) ? "OK" : "** COMPARATOR IS BLIND **", 10);
            std::fflush(stderr);
        }

        // 12.2418: split the outcome by whether the frame contained a VRAM mutation the queue
        // does not record. If every clean frame has none and every diverging frame has some, the
        // remaining cause is exactly the unreplayed transfers -- and the residual is measured,
        // not inferred from the six frames the reporter happens to print.
        const bool hadXfer = (m_mut[1] != m_mutPrev[1]) || (m_mut[2] != m_mutPrev[2])
                          || (m_mut[3] != m_mutPrev[3]) || (m_mut[5] != m_mutPrev[5])
                          || (m_mut[0] != m_mutPrev[0]);
        const int bucket = (hadXfer ? 2 : 0) + ((bad == 0ull) ? 0 : 1);
        m_split[bucket]++;
        // 12.2419: how much work was in each bucket. "34 frames reproduce 4 MB byte for byte" is
        // worth nothing if those 34 are the frames that drew nothing -- and the no-mutation frames
        // are exactly the ones most likely to be quiet. Counting the primitives and the covered
        // pixels per bucket is the only way to tell, and it is the question a critic asks first.
        m_survivingGpu += gpuSinceFullSlice;
        m_noWork += onNoWork;
        m_fullSlices += fullSlices;
        if (gpuSinceFullSlice == 0ull && onGpu != 0ull) ++m_erasedFrames;
        m_splitGpu[bucket] += onGpu;
        m_splitCpu[bucket] += onCpu;
        for (const QueueOp &qop : frame)
        {
            if (!qop.isPrim) continue;
            const GSPrimitiveBatch &b = qop.batch;
            const int ax0 = (int)b.vertices[0].x, ax1 = (int)b.vertices[1].x;
            const int ay0 = (int)b.vertices[0].y, ay1 = (int)b.vertices[1].y;
            m_splitPx[bucket] += (unsigned long long)((ax1 > ax0 ? ax1 - ax0 : ax0 - ax1) + 1)
                               * (unsigned long long)((ay1 > ay0 ? ay1 - ay0 : ay0 - ay1) + 1);
        }
        ++m_replayFrames;
        m_replayGpu += onGpu; m_replayCpu += onCpu;
        if (bad == 0ull) ++m_replayClean; else m_replayBad += bad;
        if (bad != 0ull && m_replayReported < 6ull)
        {
            ++m_replayReported;
            // ===== PLAN 12.2434: NAME THE PRIMITIVE, DO NOT GUESS IT =====
            // The residual is deterministic -- same byte count, same address, same GPU primitive
            // count, three runs. A deterministic defect can be attributed rather than theorised
            // about: walk the frame's own op list and print every primitive whose destination
            // surface covers the first differing byte. 0x3C9C6F is at 3.97 MB, nowhere near a
            // 640x448 CT32 framebuffer at FBP 0, so the culprit is a draw to some other target
            // and its identity is a fact the harness already holds.
            // ===== PLAN 12.2436: DID THE REPLAY DO TOO LITTLE, OR TOO MUCH? =====
            // The all-CPU control diverges on 41 of 270 heavy-trajectory frames with ZERO GPU
            // dispatches, so the harness is wrong and nothing measured on those runs is about the
            // kernel. Two shapes of wrongness, and they are distinguishable without guessing:
            //   * the frame CHANGED more bytes than the replay did  -> ops are missing from the
            //     queue, i.e. something mutates VRAM outside the five methods that are recorded;
            //   * the replay changed MORE than the frame did        -> ops are being applied that
            //     the live path did not run, or applied twice.
            // ===== PLAN 12.2441: HOW MANY OPS FOLLOW THE FRAME'S LAST SLICE? =====
            // Under PS2X_XFERFULL a slice sets the WHOLE buffer to the live VRAM at the moment
            // it was captured, so everything before the frame's last slice agrees by
            // construction. If a frame ends with a slice and STILL diverges, then live VRAM
            // changed between that capture and Present's m_frameEnd -- by something the queue
            // does not hold, which the prim-count delta of zero says is not a primitive.
            size_t lastSlice = 0u, afterLast = 0u, k = 0u;
            for (const QueueOp &q : frame) { ++k; if (!q.isPrim) lastSlice = k; }
            afterLast = (lastSlice == 0u) ? frame.size() : (frame.size() - lastSlice);
            std::fprintf(stderr,
                "[glreplay]   last slice at op %zu of %zu; %zu ops follow it%c",
                lastSlice, frame.size(), afterLast, 10);
            // 12.2449: 12.2443 deleted the code that assigned m_startVsPrevEnd and left the
            // reporter behind, so it printed a compile-time 0 on every diverging frame and read
            // as a passing check. SIXTH dead reporter in this session, and the first that was
            // dead rather than merely unreachable. Deleted rather than repaired: with the frame
            // boundary defined by the swap, the two snapshots come from one memcpy and the
            // quantity it measured no longer exists.
            // 12.2541b: these secondary classifiers compared m_frameEnd against m_frameStart,
            // but in modes 3 and 4 the reference is the host replay, not live VRAM. Left as they
            // were, every "frameChanged" figure would describe a DIFFERENT comparison than the
            // headline clean count printed beside it -- which is exactly the kind of line a later
            // section quotes as if the two matched. They now use `ref`, which is m_frameEnd in
            // modes 1/2 and the host replay in modes 3/4, so all modes stay self-consistent.
            uint64_t frameChanged = 0ull, replayChanged = 0ull, both = 0ull;
            for (uint32_t i = 0u; i < m_vramSize; ++i)
            {
                const bool f = (ref[i] != m_frameStart[i]);
                const bool r = (got[i] != m_frameStart[i]);
                if (f) ++frameChanged;
                if (r) ++replayChanged;
                if (f && r) ++both;
            }
            unsigned long long prims = 0ull;
            for (const QueueOp &q : frame) if (q.isPrim) ++prims;
            std::fprintf(stderr,
                "[glreplay]   queued prims=%llu, live m_cpu->Submit calls=%llu, delta=%lld%c",
                prims, liveSubmits, (long long)prims - (long long)liveSubmits, 10);
            std::fflush(stderr);
            // ===== PLAN 12.2444: WHERE ARE THE EXTRA BYTES? =====
            // The extra is 297,569 bytes on every diverging frame, across binaries and across
            // frames with completely different content. A constant that survives a change of
            // content is a REGION, not an accumulation -- so name it: the span of addresses the
            // replay wrote and the frame did not.
            uint32_t exLo = 0xFFFFFFFFu, exHi = 0u; uint64_t exN = 0ull;
            for (uint32_t i = 0u; i < m_vramSize; ++i)
            {
                const bool f = (ref[i] != m_frameStart[i]);
                const bool r = (got[i] != m_frameStart[i]);
                if (r && !f) { if (exLo == 0xFFFFFFFFu) exLo = i; exHi = i; ++exN; }
            }
            // ===== PLAN 12.2445: WHAT ARE THE EXTRA BYTES? =====
            // Two hypotheses with opposite implications and the byte COUNT cannot separate them:
            //   * got == frameStart at those addresses -> the replay never touched them and the
            //     LIVE frame did; something the queue does not hold wrote them.
            //   * got == neither -> the replay wrote something of its own there.
            // Print the values. Three addresses is enough to tell them apart.
            // 12.2448: the mod-4 observation rested on three addresses printed by a scan that
            // starts at 0 -- a biased sample by construction. Count the alignment of ALL the extra
            // bytes instead; if they really are the alpha lane, byte 3 holds essentially all of
            // them, and if they do not, the claim dies here rather than in a later section.
            {
                uint64_t byAlign[4] = {0,0,0,0};
                for (uint32_t i = 0u; i < m_vramSize; ++i)
                {
                    const bool f = (ref[i] != m_frameStart[i]);
                    const bool r = (got[i] != m_frameStart[i]);
                    if (r && !f) ++byAlign[i & 3u];
                }
                std::fprintf(stderr,
                    "[glreplay]   extra bytes by word alignment: b0=%llu b1=%llu b2=%llu b3=%llu%c",
                    byAlign[0], byAlign[1], byAlign[2], byAlign[3], 10);
            }
            {
                unsigned shown = 0u;
                for (uint32_t i = 0u; i < m_vramSize && shown < 3u; ++i)
                {
                    const bool f = (ref[i] != m_frameStart[i]);
                    const bool r = (got[i] != m_frameStart[i]);
                    if (!(r && !f)) continue;
                    ++shown;
                    std::fprintf(stderr,
                        "[glreplay]   extra @0x%06X: start=%02X end=%02X replay=%02X  (%s)%c",
                        i, m_frameStart[i], m_frameEnd[i], got[i],
                        // 12.2449: this used to print a verdict whose other branch could not
                        // occur -- the population is DEFINED as `got != frameStart`, so
                        // "replay left it alone" was unreachable and "replay wrote its own value"
                        // was a tautology. 12.2438 recorded exactly this design error three
                        // sections earlier. The values are the only part that carries
                        // information, so only the values are printed.
                        "values only -- the verdict this line used to print was tautological", 10);
                }
            }
            if (exN != 0ull)
                std::fprintf(stderr,
                    "[glreplay]   EXTRA %llu B spanning [0x%06X..0x%06X] = %u B of span"
                    "  (density %.1f%%)%c",
                    (unsigned long long)exN, exLo, exHi, exHi - exLo + 1u,
                    100.0 * (double)exN / (double)(exHi - exLo + 1u), 10);
            std::fprintf(stderr,
                "[glreplay]   frame changed %llu B, replay changed %llu B, overlap %llu B"
                "  (%s)%c",
                (unsigned long long)frameChanged, (unsigned long long)replayChanged,
                (unsigned long long)both,
                (replayChanged < frameChanged) ? "replay did TOO LITTLE -- ops missing"
                                               : ((replayChanged > frameChanged)
                                                    ? "replay did TOO MUCH -- extra or doubled ops"
                                                    : "same volume, different content"), 10);
            // 12.2437: the smallest possible repro is a frame the LIVE path did not change at all
            // while the replay changed something. There is no gate-flip story available for it --
            // no earlier discrepancy to propagate, because there is no earlier change. Dump the
            // whole op list for such a frame; it is small by construction.
            if (frameChanged == 0ull && replayChanged != 0ull)
            {
                std::fprintf(stderr,
                    "[glreplay]   ZERO-CHANGE FRAME with a non-empty replay: %zu ops%c",
                    frame.size(), 10);
                // ===== PLAN 12.2439: THE BISECTOR WAS DESIGNED WRONG =====
                // 12.2438 reported "the FIRST op that moves a byte" and it was always op 1 --
                // necessarily, because the live path's op 1 moves bytes too and a later op undoes
                // them. An instrument that can only return one answer is not an instrument. What
                // IS diagnostic, given that the replay consistently does TOO MUCH and its overlap
                // with the frame's own changes is exact, is whether the queue holds more
                // primitives than the live path actually rasterised.

            }
            unsigned int idx = 0u, hits = 0u;
            for (const QueueOp &q : frame)
            {
                ++idx;
                if (!q.isPrim) continue;
                const GSContext &c = q.batch.state.context;
                int ya = (int)q.batch.vertices[0].y - ((int)c.xyoffset.ofy >> 4);
                int yb = (int)q.batch.vertices[1].y - ((int)c.xyoffset.ofy >> 4);
                if (ya > yb) { const int t = ya; ya = yb; yb = t; }
                if (ya < 0) ya = 0;
                const uint64_t rowBytes = (uint64_t)(c.frame.fbw ? c.frame.fbw : 1u) * 64ull * 4ull;
                const uint64_t lo = (uint64_t)(c.frame.fbp << 5) * 256ull + rowBytes * (uint64_t)ya;
                const uint64_t hi = (uint64_t)(c.frame.fbp << 5) * 256ull
                                  + rowBytes * (uint64_t)(yb + 1);
                if ((uint64_t)firstAt < lo || (uint64_t)firstAt >= hi) continue;
                if (++hits > 4u) break;
                std::fprintf(stderr,
                    "[glreplay]   suspect op %u: prim=%u tme=%d fbp=%u fbw=%u fpsm=%u"
                    " tbp0=%u tpsm=%u y=[%d..%d] eligible=%d alias=%d%c",
                    idx, (unsigned)q.batch.state.prim.type, q.batch.state.prim.tme ? 1 : 0,
                    c.frame.fbp, c.frame.fbw, c.frame.psm, c.tex0.tbp0, c.tex0.psm, ya, yb,
                    GlSpriteEligibility(q.batch), GlSpriteAliases(q.batch) ? 1 : 0, 10);
            }
            std::fprintf(stderr,
                "[glreplay] frame %llu DIVERGES: %llu of %u bytes, first at 0x%06X"
                "  (%llu prims on GPU, %llu on CPU, %llu replayed transfers, %llu handovers;"
                " frame had reset=%llu beginXfer=%llu upload=%llu clear=%llu texflush=%llu"
                " writeVram=%llu)%c",
                m_replayFrames, (unsigned long long)bad, m_vramSize, firstAt,
                onGpu, onCpu, onXfer, handovers,
                m_mut[0] - m_mutPrev[0], m_mut[1] - m_mutPrev[1], m_mut[2] - m_mutPrev[2],
                m_mut[3] - m_mutPrev[3], m_mut[4] - m_mutPrev[4], m_mut[5] - m_mutPrev[5], 10);
            std::fflush(stderr);
        }
        // 12.2422: this snapshot is taken AFTER the byte compare, so `hadXfer` covers
        // [end of previous replay, end of this replay] -- an interval that includes both replays'
        // durations -- while the interval actually compared is [frameStart, m_frameEnd]. The two
        // windows do not coincide. The error is CONSERVATIVE (a monotone counter can only
        // over-report), so it cannot manufacture a false clean frame; but "no-mutation frame"
        // means "the guest was quiet across a whole replay period", which selects for quiescence.
        // Recorded rather than repaired: repairing it changes what the split means, and the split
        // is the evidence for the diagnosis.
        for (int i = 0; i < 6; ++i) m_mutPrev[i] = m_mut[i];
        if ((m_replayFrames % 10ull) == 0ull)
        {
            std::fprintf(stderr, "[glreplay] tri-on-gpu this frame: %llu%c", onGpuTri, 10);
                if (s_sprMin != 0ull || s_sprMax != 0ull)
                    std::fprintf(stderr, "[sprwin] window [%llu,%llu) excluded %llu sprites"
                                         " on BOTH sides%c",
                                 s_sprMin, s_sprMax, g_sprWindowed, 10);
                {   std::fprintf(stderr, "[gpudone] primitives completed on the GPU path"
                                         " (12.3244): %llu%c", g_gpuDone, 10); }
                {   std::fprintf(stderr, "[skipsite] sprRefused=%llu triOverCap=%llu"
                                         " triRefused=%llu neitherEligible=%llu%c",
                                 g_skipSite[0], g_skipSite[1], g_skipSite[2], g_skipSite[3], 10);
                    std::fprintf(stderr, "[skipres] dispatch result (r+8):");
                    for (unsigned t = 0; t < 16u; ++t)
                        if (g_skipRes[t]) std::fprintf(stderr, " r%d=%llu", (int)t - 8, g_skipRes[t]);
                    std::fprintf(stderr, "%c", 10); }
                {   std::fprintf(stderr, "[skipprim] by PRIM type:");
                    for (unsigned t = 0; t < 8u; ++t)
                        if (g_skipPrim[t]) std::fprintf(stderr, " t%u=%llu", t, g_skipPrim[t]);
                    std::fprintf(stderr, "%c[skipspr] sprite-refusal reasons:", 10);
                    for (unsigned t = 0; t < 24u; ++t)
                        if (g_skipSpr[t]) std::fprintf(stderr, " r%u=%llu", t, g_skipSpr[t]);
                    std::fprintf(stderr, "%c[skiptri] triangle-refusal reasons:", 10);
                    for (unsigned t = 0; t < 24u; ++t)
                        if (g_skipTri[t]) std::fprintf(stderr, " r%u=%llu", t, g_skipTri[t]);
                    std::fprintf(stderr, "%c", 10); }
                {   std::fprintf(stderr, "[hosite] nondraw=%llu cpu2gpu_a=%llu sprRefuse=%llu"
                                         " triCapped=%llu cpu2gpu_b=%llu dispRefuse=%llu"
                                         " last=%llu%c",
                                 g_hoSite[0], g_hoSite[1], g_hoSite[2], g_hoSite[3],
                                 g_hoSite[4], g_hoSite[5], g_hoSite[6], 10); }
            std::fprintf(stderr,
                "[glreplay] handovers: %llu over %llu frames (%.1f/frame = %.1f MB/frame of "
                "4 MB transfers)%c",
                m_handoverTotal, m_handoverFrames,
                m_handoverFrames ? (double)m_handoverTotal / (double)m_handoverFrames : 0.0,
                m_handoverFrames
                    ? 4.0 * (double)m_handoverTotal / (double)m_handoverFrames : 0.0, 10);
            std::fprintf(stderr,
                // ===== 12.2724: THE GUARD THE RULE KEEPS ASKING FOR =====
                // Six times this session a figure was quoted from a window that predates the
                // workload (12.2689, 12.2690, 12.2695, 12.2708, 12.2716, 12.2723). Every one was
                // caught AFTER the number was in hand, because nothing in the output said the
                // window was empty. 12.2718 measured the clean count plateauing at 25, i.e. the
                // first triangle-drawing frame is ~25 -- so a report below that has drawn no
                // triangles and its "100% clean, 0 diverged" is vacuous by construction.
                // The runner now says so itself rather than relying on the reader remembering.
                "[glreplay] mode=%d frames=%llu%s clean=%llu (%.1f%%)  prims: gpu=%llu cpu=%llu"
                "  bytes diverged total=%llu%c"
                "[glreplay]   no-mutation frames: %llu clean / %llu diverged;"
                "  with-mutation frames: %llu clean / %llu diverged%c"
                "[glreplay]   SURVIVING GPU prims (dispatched after the frame's last"
                " full-VRAM slice): %llu of %llu;  frames whose GPU work was fully erased: %llu;"
                "  full slices applied: %llu;  scissored (no work): %llu;"
                "  wrapping extents seen: %llu%c"
                "[glreplay]   CLEAN no-mutation frames did gpu=%llu cpu=%llu prims,"
                " %llu covered px; diverged no-mutation: gpu=%llu cpu=%llu%c"
                // 12.2544: without these, a clean frame where BOTH sides wrote nothing prints
                // exactly the same line as one where both wrote megabytes and agreed.
                "[glreplay]   POSITIVE CONTROL: bytes changed vs frameStart -- GPU side=%llu"
                " host ref=%llu;  frames where BOTH wrote nothing=%llu%s%c",
                m_replayMode, m_replayFrames,
                (m_replayFrames < 30ull)
                    ? "  <<< PRE-WORKLOAD: no triangles drawn yet, this comparison is VACUOUS"
                    : "",
                m_replayClean,
                100.0 * (double)m_replayClean / (double)m_replayFrames,
                m_replayGpu, m_replayCpu, m_replayBad, 10,
                m_split[0], m_split[1], m_split[2], m_split[3], 10,
                m_survivingGpu, m_replayGpu, m_erasedFrames, m_fullSlices,
                m_noWork, g_glSpriteWraps, 10,
                m_splitGpu[0], m_splitCpu[0], m_splitPx[0],
                m_splitGpu[1], m_splitCpu[1], 10,
                m_gotWroteSum, m_refWroteSum, m_bothZero,
                (m_bothZero == m_replayFrames && m_replayFrames != 0ull)
                    ? "   ** EVERY FRAME WROTE NOTHING -- this run proves nothing **" : "", 10);
            std::fflush(stderr);
        }
    }

    void ReportFit()
    {
        unsigned long long tot = 0ull, totPx = 0ull, sprTot = 0ull;
        for (int i = 0; i < 16; ++i) { tot += m_fitN[i]; totPx += m_fitPx[i]; }
        // sprite batches only: everything except the "not a sprite" bucket
        for (int i = 0; i < 16; ++i) if (i != 1) sprTot += m_fitN[i];
        if (tot == 0ull) return;
        std::fprintf(stderr,
                     "[sprfit] batches=%llu  sprite-batches=%llu  sprite-pixels=%llu"
                     "  (the pixel column counts SPRITES ONLY -- 12.2422)%c",
                     tot, sprTot, totPx, 10);
        for (int i = 0; i < 16; ++i)
        {
            if (m_fitN[i] == 0ull) continue;
            // 12.2433: print BOTH denominators. The percentage used to be over ALL batches, and
            // it was read as a share of SPRITE batches twice in a row -- "the kernel accepts
            // 60.7% of sprite batches" when the sprite-relative figure is 62.3%. A column that
            // can be read as either is a column that will be.
            // 12.2478a: sprTot EXCLUDES bucket 1 ("not a sprite"), so printing bucket 1 against
            // it produced "not a sprite  102.3% of sprites" -- a share of a denominator the row is
            // defined to be outside of. 12.2433 added the second denominator to stop this column
            // being misread and then fed one row a number that cannot be read at all. Blank it.
            char sprCol[24];
            if (i == 1) std::snprintf(sprCol, sizeof sprCol, "%8s", "n/a");
            else std::snprintf(sprCol, sizeof sprCol, "%5.1f%% of sprites",
                               sprTot ? 100.0 * (double)m_fitN[i] / (double)sprTot : 0.0);
            std::fprintf(stderr,
                         "[sprfit]   %-26s %10llu prim (%5.1f%% of all, %s)"
                         "  %12llu px (%5.1f%% of sprite px)%c",
                         GlSpriteRejectName(i), m_fitN[i],
                         100.0 * (double)m_fitN[i] / (double)tot,
                         sprCol,
                         m_fitPx[i],
                         totPx ? 100.0 * (double)m_fitPx[i] / (double)totPx : 0.0, 10);
        }
        std::fflush(stderr);
    }

    void ReportSummary()
    {
        // 12.2406: the fit census reports from the SAME guarded path as everything else, because
        // a reporter that only runs at teardown is a reporter that does not exist (12.2392).
        if (m_fitOn && !m_reported) ReportFit();
        if (m_reported) return;         // destructor and atexit must not double-print
        m_reported = true;
        unsigned long long tot = 0ull;
        for (unsigned i = 0u; i < 8u; ++i) tot += m_submitted[i];
        // ===== PLAN 12.2555: THIS LINE ASSERTED ITS OWN CONCLUSION =====
        // It was `"... | gpu=0 cpu=%llu (100.0%% still CPU)", tot, tot` -- `gpu=0` and `100.0%`
        // were LITERAL TEXT and both arguments were the same total. It could not have printed
        // anything else, and I quoted it repeatedly as evidence that the GPU path was dropping
        // batches in the live renderer. It never was: GlGsBackend::SubmitBatch prints
        // "Batches are being DROPPED" on its FIRST call, and that string appears in no log, so
        // SubmitBatch has never been called even once. The GPU backend is not on the live path
        // at all -- which is a different, larger fact than "its batches are dropped".
        if (ps2x::gs::GsGlMergeFlushes() != 0ull)
            std::fprintf(stderr, "[glmerge] flushes=%llu groups=%llu (PS2X_GLONEDISP -- ONE grid"
                                 " per frame of the summed workgroup count; renders GARBAGE)%c",
                         ps2x::gs::GsGlMergeFlushes(), ps2x::gs::GsGlMergeGroups(), 10);
        std::fprintf(stderr, "[hybrid] submitted=%llu | liveCpuSubmits=%llu glSubmitBatch=%llu"
                             "  presents=%llu%c",
                     tot, m_liveSubmits, ps2x::gs::GsGlSubmitBatchCalls(), m_presents, 10);
        if (m_diffEvery != 0ull)
            std::fprintf(stderr,
                "[gsdiff] mutate=%d checked=%llu  wrote-pixels=%llu  diverged=%llu"
                "  (%.1f%% of the checks where EITHER path wrote)%s%c",
                m_diffMutate, m_diffChecked, m_diffWrote, m_diffFailed,
                m_diffWrote ? 100.0 * (double)m_diffFailed / (double)m_diffWrote : 0.0,
                m_diffMutate
                    ? (m_diffFailed ? "  (MUTANT: divergence expected -- comparator works)"
                                    : "  ** MUTANT FOUND NOTHING -- COMPARATOR IS BLIND **")
                    : (m_diffFailed ? "  ** UNEXPECTED: stub path must be identical **" : "  (stub path identical, as required)"),
                10);
        std::fflush(stderr);
    }

    ~GsHybridBackend() override { ReportSummary(); }

private:
    // Submit the batch twice over identical starting VRAM and compare. The CPU result is what
    // remains, so enabling the differential cannot change what is rendered -- only what is
    // reported. That property is why this can run inside a normal frame at all.
    void RunDifferential(const GSPrimitiveBatch &batch)
    {
        if (m_before.size() != m_vramSize) m_before.resize(m_vramSize);
        if (m_afterA.size() != m_vramSize) m_afterA.resize(m_vramSize);
        std::memcpy(m_before.data(), m_vram, m_vramSize);

        m_cpu->Submit(batch);                                  // path A: the reference
        std::memcpy(m_afterA.data(), m_vram, m_vramSize);

        // 12.2393: did path A write ANYTHING? A primitive that writes no pixels cannot diverge
        // under any mutation, so it belongs in neither numerator nor denominator.
        bool wroteA = false;
        for (uint32_t i = 0u; i < m_vramSize; ++i)
            if (m_afterA[i] != m_before[i]) { wroteA = true; break; }

        std::memcpy(m_vram, m_before.data(), m_vramSize);       // rewind
        if (m_diffMutate)
        {
            // 12.2385: the negative control. Perturb path B so the comparator has something to
            // find. Without this a comparator that always reports zero is indistinguishable from
            // a correct one.
            GSPrimitiveBatch mutated = batch;
            switch (m_diffMutate)
            {
            case 2:
                // 12.2393: SAME code path, different coverage. Nothing in the rasteriser
                // branches on x, so this cannot be satisfied by a path switch the way mode 1's
                // fbmsk can. This is the mutation a GPU differential has to survive.
                for (uint8_t v = 0u; v < mutated.vertexCount && v < 3u; ++v)
                    mutated.vertices[v].x += 1.0f;
                break;
            case 3:
                // vertex colour. Under TFX=MODULATE (100% of live draws, 12.2350) the product
                // is (texel * rgb) >> 7, so a small delta can round away -- 0x40 is chosen to
                // be large enough that it cannot.
                for (uint8_t v = 0u; v < mutated.vertexCount && v < 3u; ++v)
                    mutated.vertices[v].r = (uint8_t)(mutated.vertices[v].r ^ 0x40u);
                break;
            default:
                mutated.state.context.frame.fbmsk ^= 0x00FF0000u;
                break;
            }
            m_cpu->Submit(mutated);
        }
        else
        {
            m_cpu->Submit(batch);                               // path B: the stub (still CPU)
        }

        // 12.2395: and did path B write anything? 12.2393 used "path A wrote" as the
        // denominator and mode 2 promptly reported 33 divergences over 22 -- 150%, which is not a
        // rate. The error: a check CAN diverge with A writing nothing, if the mutation makes B
        // write. (Mode 2 shifts x by a pixel, so a primitive scissored out in A can be inside in
        // B.) The set that can possibly diverge is "A wrote OR B wrote", not "A wrote".
        uint64_t bytes = 0ull;
        uint32_t firstAt = 0xFFFFFFFFu;
        bool wroteB = false;
        for (uint32_t i = 0u; i < m_vramSize; ++i)
        {
            if (m_vram[i] != m_afterA[i])
            {
                if (firstAt == 0xFFFFFFFFu) firstAt = i;
                ++bytes;
            }
            if (!wroteB && m_vram[i] != m_before[i]) wroteB = true;
        }
        if (wroteA || wroteB) ++m_diffWrote;

        ++m_diffChecked;
        // 12.2385a: REPORT PERIODICALLY, NOT ONLY AT TEARDOWN. The summary lived in the destructor
        // and never printed -- the backend outlives stderr's usefulness under std::exit, and
        // runlog.ps1's kill never runs destructors at all. 12.2338 hit this with FinalReport and
        // 12.2342 hit it again with a present counter that was always zero. Third time; the rule is
        // that a reporter reachable only at teardown is a reporter that does not exist.
        if ((m_diffChecked % 32ull) == 0ull)
        {
            std::fprintf(stderr, "[gsdiff] mutate=%d checked=%llu wrote=%llu diverged=%llu%s%c",
                         m_diffMutate, m_diffChecked, m_diffWrote, m_diffFailed,
                         m_diffMutate
                             ? (m_diffFailed ? "  (MUTANT: divergence found -- comparator works)"
                                             : "  ** MUTANT FOUND NOTHING -- COMPARATOR IS BLIND **")
                             : (m_diffFailed ? "  ** UNEXPECTED: stub path must be identical **"
                                             : "  (stub path identical, as required)"),
                         10);
            std::fflush(stderr);
        }
        if (bytes != 0ull)
        {
            ++m_diffFailed;
            if (m_diffFailed <= 8ull)
            {
                std::fprintf(stderr,
                    "[gsdiff] DIVERGENCE prim=%u : %llu bytes differ, first at VRAM 0x%06X%c",
                    (unsigned)(static_cast<uint32_t>(batch.state.prim.type) & 7u),
                    (unsigned long long)bytes, firstAt, 10);
                std::fflush(stderr);
            }
        }
        // restore the authoritative reference result
        std::memcpy(m_vram, m_afterA.data(), m_vramSize);
    }

    std::unique_ptr<GSCpuBackend> m_cpu;
    unsigned long long m_submitted[8] = {};
    uint8_t *m_vram = nullptr;
    uint32_t m_vramSize = 0u;
    std::vector<uint8_t> m_before, m_afterA;
    std::vector<QueueOp> m_queue;
    std::mutex m_queueMutex;              // 12.2414
    std::size_t m_queueLast = 0u;
    std::size_t m_queuePeak = 0u;
    std::thread::id m_submitThread{};
    bool m_sawSubmitThread = false, m_probedPresent = false;
    // 12.2544: positive-control accumulators. Members, not function-local statics, because the
    // reporter lives outside ReplayFrameOnGpu.
    unsigned long long m_gotWroteSum = 0ull, m_refWroteSum = 0ull, m_bothZero = 0ull;
    std::vector<uint8_t> m_cpuRef;   // 12.2541: the duration-insensitive reference
    IGpuGsBackend *m_gl = nullptr;
    bool m_glTried = false, m_glReady = false;
    unsigned long long m_presents = 0ull, m_submitTicks = 0ull;
    bool m_reported = false;
    unsigned long long m_liveSubmits = 0ull;   // 12.2439
    unsigned long long m_startVsPrevEnd = 0ull, m_gapReported = 0ull;   // 12.2442
    unsigned int m_mxcsrGame = 0u, m_mxcsrRender = 0u;                  // 12.2446
    unsigned long long m_fitN[16] = {}, m_fitPx[16] = {}, m_fitTick = 0ull;
    std::vector<uint8_t> m_frameStart, m_frameEnd, m_swapSnap;
    std::vector<uint8_t> m_replayHost;   // 12.2554: hoisted out of the timed replay window
    bool m_haveSwapSnap = false;   // 12.2443
    GSTransferCommand m_lastXfer{};
    bool m_haveXfer = false;
    unsigned long long m_mut[6] = {}, m_mutPrev[6] = {}, m_split[4] = {},
                       m_splitGpu[4] = {}, m_splitCpu[4] = {}, m_splitPx[4] = {},
                       m_survivingGpu = 0ull, m_erasedFrames = 0ull, m_fullSlices = 0ull,
                       m_noWork = 0ull;
    bool m_frameSnapped = false;
    unsigned long long m_replayFrames = 0ull, m_replayClean = 0ull, m_replayGpu = 0ull,
                       m_replayCpu = 0ull, m_replayBad = 0ull, m_replayReported = 0ull;
    const int m_replayMode = []() -> int {
        const char *e = std::getenv("PS2X_GLREPLAY");
        if (e == nullptr || e[0] == 0 || e[0] == '0') return 0;
        return std::atoi(e);
    }();
    // 12.2594: handovers decide whether a PER-PRIMITIVE cutover is viable at all -- each one is a
    // 4 MB transfer in one direction, so the count per frame is the whole question. Accumulated
    // into a member because the existing report fires only at teardown and PS2X_EXITAFTER calls
    // std::exit, which is why this number has never been seen.
    unsigned long long m_handoverTotal = 0ull, m_handoverFrames = 0ull;
    unsigned long long m_triFitN[24] = {0};
    unsigned long long m_typeN[8] = {0};
    unsigned long long m_typeTick = 0ull;
    unsigned long long m_triFitTick = 0ull;
    const bool m_triFitOn = []() {
        const char *e = std::getenv("PS2X_TRIFIT");
        return e != nullptr && e[0] != 0 && e[0] != '0';
    }();
    // 12.2610: THE LIVE CUTOVER. PS2X_VKLIVE=1 routes the game's OWN draws to the Vulkan backend
    // instead of the CPU rasteriser, and Present reads the result back so the existing presenter
    // displays GPU-rendered pixels. Off by default: this is the shipping path, and everything
    // before now was a comparison harness that could not affect what the player sees.
    //
    // VRAM ownership is tracked exactly as the replay tracks it (cpuHasIt): whoever is about to
    // touch VRAM must own it first. 12.2608 got handovers to zero by keeping the GPU the owner,
    // and the same discipline applies here -- the difference is that a mistake now corrupts the
    // frame the player sees rather than a comparison buffer.
    // ⛔ 12.2611: PS2X_VKLIVE IS A KNOWN-CRASHING PATH. Dispatching from Submit runs Vulkan on
    // gameThread while Present flushes on the main thread, and VkGsBackend is NOT thread-safe --
    // one command buffer, one recording flag, one args ring, all unsynchronised. Exit 139.
    // The architecture records on gameThread and executes on the main thread (12.2386); the real
    // cutover is making Present's flush the renderer, not moving dispatch into Submit.
    // ===== 12.2704: BACK-PRESSURE =====
    // 12.2703 measured the queue growing 16 -> 3 -> 108 -> 418 -> 881 -> 2761 -> 10200 -> 125237
    // -> 1,735,007 ops across nine flushes with the CPU rasteriser off. The producer outruns the
    // consumer and each longer flush admits more work, so the divergence is geometric. The
    // software rasteriser was the only thing bounding it. PS2X_QUEUECAP=N blocks the producer
    // while the queue holds N or more ops, which turns an unbounded queue into a frame rate.
    static inline const size_t s_queueCap = [] () -> size_t {
        const char *e = std::getenv("PS2X_QUEUECAP");
        return (e == nullptr) ? 0u : (size_t)std::strtoull(e, nullptr, 10);
    }();
    // ===== 12.2706: THE ELIGIBILITY CEILING, MADE MEASURABLE =====
    // 12.2705 measured the replay's CPU fallback at ~1 ms/primitive for ~70% of primitives while
    // PS2X_NORASTER=1 was set: TestDrawPrimitiveLive deliberately calls DrawPrimitiveBanded to
    // BYPASS that gate (its own comment says so), because its other callers are test arms that
    // must draw. PS2X_REPLAYNOCPU=1 skips the fallback at the three REPLAY sites only, so the
    // consumer's cost becomes GPU-only. ⚠ OUTPUT IS INCOMPLETE UNDER THIS FLAG -- it answers
    // "what would the consumer cost if every primitive were eligible", nothing else.
    // 12.2745: hoisted to class scope so ReplayFrameCpuOnly can apply the SAME cap -- the
    // reference and the GPU must draw an identical primitive set or the comparison is void.
    // 12.2752: skip the FIRST n GPU triangles of each frame, symmetrically. With TRIMAX this
    // selects a window: 12.2751 showed triangle #4 is byte-exact alone and divergent in situ, so
    // the question is whether its PREDECESSORS matter or the surrounding sprites/transfers do.
    //   TRIMIN=4 TRIMAX=5  -> draw only #4, in the real frame, after the real sprites
    //   clean  => the preceding TRIANGLES are what matter
    //   dirty  => the non-triangle context is what matters
    static inline const unsigned long long s_triMin = [] () -> unsigned long long {
        const char *e = std::getenv("PS2X_TRIMIN");
        return (e == nullptr) ? 0ull : std::strtoull(e, nullptr, 10);
    }();
    static inline const unsigned long long s_triMax = [] () -> unsigned long long {
        const char *e = std::getenv("PS2X_TRIMAX");
        return (e == nullptr) ? 0ull : std::strtoull(e, nullptr, 10);
    }();
    static inline const bool s_replayNoCpu = [] {
        const char *e = std::getenv("PS2X_REPLAYNOCPU");
        return e != nullptr && e[0] != '0';
    }();
    std::atomic<unsigned long long> m_cpuSkipped{0ull};
    unsigned long long m_triAcc = 0ull, m_triTcc = 0ull, m_triClamp = 0ull;
    unsigned long long m_triAbe = 0ull, m_triFge = 0ull, m_triStqN = 0ull, m_triIdx = 0ull;
    std::condition_variable m_queueCv;
    std::atomic<unsigned long long> m_bpWaits{0ull}, m_bpWaitNs{0ull};

    const bool m_vkLive = []() {
        const char *e = std::getenv("PS2X_VKLIVE");
        return e != nullptr && e[0] != 0 && e[0] != '0';
    }();
    bool m_liveCpuOwns = true;          // the CPU rasteriser starts as the owner
    mutable std::mutex m_liveVramMutex; // Submit and Present run on DIFFERENT threads
    unsigned long long m_liveGpu = 0ull, m_liveCpu = 0ull, m_liveOwnerFlips = 0ull;

    bool m_vkSelected = false;
    const bool m_replayOn = m_replayMode != 0;
    const bool m_fitOn = []() {
        const char *e = std::getenv("PS2X_SPRFIT");
        return e != nullptr && e[0] != 0 && e[0] != '0';
    }();
    const unsigned long long m_probeAt = []() -> unsigned long long {
        const char *e = std::getenv("PS2X_GLPROBE_AT");
        // 12.2390: probe late enough that arm A sees a framebuffer with content. 12.2389 probed
        // at present 1; 12.2394 raised the default from 100 to 250 because the queue census shows
        // this title submits its first primitive at around present 100.
        if (e == nullptr || e[0] == 0) return 250ull;
        const long long v = std::atoll(e);
        return v < 0 ? 0ull : (unsigned long long)v;
    }();
    unsigned long long m_queued = 0ull, m_frames = 0ull, m_totalQueued = 0ull;
    const bool m_queueOn = []() {
        // 12.2396: PS2X_GSQUEUE="" used to read as ON. 12.2392 fixed exactly this in the
        // PS2X_GSDIFF parser eight lines away and asserted "every other env parser in this
        // codebase tests for the empty string" -- refuted by the line it was sitting next to.
        const char *e = std::getenv("PS2X_GSQUEUE");
        return e != nullptr && e[0] != 0 && e[0] != '0';
    }();
    unsigned long long m_diffTick = 0ull, m_diffChecked = 0ull, m_diffFailed = 0ull,
                       m_diffWrote = 0ull;
    // 12.3255: SPRITE WINDOW. Same shape as PS2X_TRIMIN/TRIMAX, and for the same reason --
    // a window is only a valid experiment if the REFERENCE skips the identical set (12.2745).
    // Default 0/0 = no window, every sprite dispatched, which is the shipping behaviour.
    static inline unsigned long long s_sprMin = []() -> unsigned long long {
        const char *e = std::getenv("PS2X_SPRMIN");
        return (e != nullptr) ? (unsigned long long)std::atoll(e) : 0ull; }();
    static inline unsigned long long s_sprMax = []() -> unsigned long long {
        const char *e = std::getenv("PS2X_SPRMAX");
        return (e != nullptr) ? (unsigned long long)std::atoll(e) : 0ull; }();
    const unsigned long long m_diffEvery = []() -> unsigned long long {
        const char *e = std::getenv("PS2X_GSDIFF");
        if (e == nullptr || e[0] == 0 || e[0] == '0') return 0ull;
        const long long v = std::atoll(e);
        return v > 1 ? (unsigned long long)v : 1ull;   // PS2X_GSDIFF=N -> check every Nth primitive
    }();
    // 12.2393: 0 = off, 1 = fbmsk (changes code path), 2 = x+1px (same path), 3 = vertex red.
    const int m_diffMutate = []() -> int {
        const char *e = std::getenv("PS2X_GSDIFF_MUTATE");
        if (e == nullptr || e[0] == 0 || e[0] == '0') return 0;
        const int v = std::atoi(e);
        return (v >= 1 && v <= 3) ? v : 1;
    }();
};

GsHybridBackend *GsHybridBackend::s_instance = nullptr;

// The selection point 12.2382 found missing. Returns nullptr unless explicitly asked for, so the
// default path is byte-for-byte what it was before this file existed.
std::unique_ptr<GSRasterBackend> CreateSelectedRasterBackend()
{
    const char *e = std::getenv("PS2X_GSBACKEND");
    if (e != nullptr && (e[0] == 'h' || e[0] == 'H'))
        return std::make_unique<GsHybridBackend>();
    return nullptr;   // caller falls back to GSCpuBackend
}

void ps2xDumpRbSites() { GsHybridBackend::dumpRbSites(); }
bool ps2xGifSiteOnImpl() { return g_vramTimeOn; }
} // namespace ps2x::gs

bool ps2xGifSiteOn() { return ps2x::gs::ps2xGifSiteOnImpl(); }
