// ===== PLAN 12.2667: WHICH GIF FORMAT OWNS THE 42 ns/qword? =====
// 12.2666: DIRECT pushes 91,803 qw/present through processGIFPacket at 42 ns each, and the arbiter
// copy is only 4% of it. PACKED / REGLIST / IMAGE are the three per-qword paths; time them.
#include "runtime/gfx_thread.h"
#include "runtime/savestate_io.h"
#include "gs_recorder.h"
#include "../../../../gssoft/gs_soft_async.h"
#include <chrono>
#include <cstdlib>
// 12.2959: ATOMIC. These were plain `unsigned long long` incremented with `+=` from every thread
// that formats a GIF packet -- with GSQUEUE=1 that is the EE thread AND the drain worker -- while
// [hitch] differences g_gifFmtNs[2] against a saved baseline. A lost update makes the counter go
// backwards and the subtraction wraps to 2^64, which is the IMAGE=18446744073598.29ms sample
// 12.2958 had to filter. Same failure as 12.2873, race instead of reset.
std::atomic<unsigned long long> g_gifFmtNs[3], g_gifFmtN[3];
static const bool g_gifFmtTime = [] {
    const char *e = std::getenv("PS2X_GIFFMTTIME");
    return e != nullptr && e[0] != '0';
}();
struct Ps2xGifFmtTimer {
    std::chrono::steady_clock::time_point t0; int k; bool on;
    explicit Ps2xGifFmtTimer(int kk)
        : t0(std::chrono::steady_clock::now()), k(kk), on(g_gifFmtTime) {}
    ~Ps2xGifFmtTimer() {
        if (!on) return;
        g_gifFmtNs[k].fetch_add((unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t0).count(),
            std::memory_order_relaxed);
        g_gifFmtN[k].fetch_add(1ull, std::memory_order_relaxed);
    }
};
void ps2xDumpGifFmt()
{
    if (!g_gifFmtTime) return;
    static unsigned long long s_prevNs[3] = {}, s_prevN[3] = {};
    unsigned long long dNs[3], dN[3];
    for (int k = 0; k < 3; ++k)
    {
        const unsigned long long nowNs = g_gifFmtNs[k].load(std::memory_order_relaxed);
        const unsigned long long nowN  = g_gifFmtN[k].load(std::memory_order_relaxed);
        dNs[k] = (nowNs >= s_prevNs[k]) ? (nowNs - s_prevNs[k]) : nowNs;
        dN[k]  = (nowN  >= s_prevN[k])  ? (nowN  - s_prevN[k])  : nowN;
    }
    const double tot = (double)(dNs[0] + dNs[1] + dNs[2]);
    if (tot <= 0.0) return;
    static const char *nm[3] = {"PACKED", "REGLIST", "IMAGE"};
    std::fprintf(stderr, "\n[giffmt] total=%.2f ms/present |", tot / 1.0e6 / 100.0);
    for (int k = 0; k < 3; ++k)
        std::fprintf(stderr, "  %s=%.2f ms(n=%llu,%.0fns)", nm[k],
                     (double)dNs[k] / 1.0e6 / 100.0,
                     (unsigned long long)(dN[k] / 100ull),
                     dN[k] ? (double)dNs[k] / (double)dN[k] : 0.0);
    std::fprintf(stderr, "\n");
    // 12.2960: THIS RESET was the real cause of IMAGE=18446744073598.29ms, not the race 12.2959
    // named. [hitch] (ps2_runtime.cpp:1972) differences g_gifFmtNs[2] against its own saved
    // baseline; zeroing the counter here makes the next difference compute 0 - pi and wrap.
    // EXACTLY 12.2873's fault: two readers, one of which resets what the other differences.
    // Difference against our own baseline instead, so the counter has no resetter at all.
    for (int k = 0; k < 3; ++k)
    {
        s_prevNs[k] = g_gifFmtNs[k].load(std::memory_order_relaxed);
        s_prevN[k]  = g_gifFmtN[k].load(std::memory_order_relaxed);
    }
    std::fflush(stderr);
}
#include "runtime/gs/gs_frontend.h"
#include "runtime/gs/gs_cpu_backend.h"
#include "ps2_log.h"
#include "runtime/ps2_memory.h"
#include <atomic>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <sstream>

// §12.1503: which vertexKick call site supplied the current vertex.
// 1/2 = PACKED XYZF2/XYZ2 with ADC, 3/4 = XYZ3/XYZF3 NO-DRAW, 5/6 = direct XYZ2/XYZF2.
// Declared here (before the call sites) rather than beside the other globals further down.
uint32_t g_vkSite = 0u;

// S12.1511: env-gated ADC override, read once.
bool g_ignoreAdc = [] {
    const char *e = std::getenv("PS2X_IGNOREADC");
    return e != nullptr && e[0] != '0';
}();

namespace
{
    static constexpr uint32_t kHostFrameWidth = 640u;

    GSPrimReg decodePrimRegister(uint64_t value)
    {
        GSPrimReg prim{};
        prim.type = static_cast<GSPrimType>(value & 0x7u);
        prim.iip = ((value >> 3) & 1u) != 0u;
        prim.tme = ((value >> 4) & 1u) != 0u;
        prim.fge = ((value >> 5) & 1u) != 0u;
        prim.abe = ((value >> 6) & 1u) != 0u;
        prim.aa1 = ((value >> 7) & 1u) != 0u;
        prim.fst = ((value >> 8) & 1u) != 0u;
        prim.ctxt = ((value >> 9) & 1u) != 0u;
        prim.fix = ((value >> 10) & 1u) != 0u;
        return prim;
    }

    static inline uint64_t loadLE64(const uint8_t *p)
    {
        uint64_t v;
        std::memcpy(&v, p, 8);
        return v;
    }

    struct PackedGifPacketTag
    {
        uint64_t lo = 0u;
        uint64_t hi = 0u;
        uint32_t payloadOffset = 0u;
        uint32_t nloop = 0u;
        uint32_t nreg = 0u;
        uint8_t regs[16]{};
    };

    template <typename Visitor>
    bool visitPackedGifPacket(const uint8_t *data, uint32_t sizeBytes, Visitor &&visitor)
    {
        uint32_t offset = 0u;
        while (offset + 16u <= sizeBytes)
        {
            PackedGifPacketTag tag{};
            tag.lo = loadLE64(data + offset);
            tag.hi = loadLE64(data + offset + 8u);

            const uint8_t flg = static_cast<uint8_t>((tag.lo >> 58u) & 0x3u);
            if (flg != GIF_FMT_PACKED)
                return false;

            tag.nloop = static_cast<uint32_t>(tag.lo & 0x7FFFu);
            tag.nreg = static_cast<uint32_t>((tag.lo >> 60u) & 0xFu);
            if (tag.nreg == 0u)
                tag.nreg = 16u;

            const uint64_t payloadBytes64 =
                static_cast<uint64_t>(tag.nloop) * static_cast<uint64_t>(tag.nreg) * 16ull;
            if (payloadBytes64 > 0xFFFFFFFFull)
                return false;

            offset += 16u;
            const uint32_t payloadBytes = static_cast<uint32_t>(payloadBytes64);
            if (payloadBytes > sizeBytes - offset)
                return false;

            tag.payloadOffset = offset;
            for (uint32_t i = 0u; i < tag.nreg; ++i)
                tag.regs[i] = static_cast<uint8_t>((tag.hi >> (i * 4u)) & 0xFu);

            if (!visitor(tag))
                return false;

            offset += payloadBytes;
        }

        return offset == sizeBytes;
    }

    bool validatePackedGifPacket(const uint8_t *data, uint32_t sizeBytes)
    {
        return visitPackedGifPacket(data, sizeBytes, [](const PackedGifPacketTag &)
                                    { return true; });
    }

    std::atomic<uint32_t> s_debugGifPacketCount{0};
    std::atomic<uint32_t> s_debugGsRegisterCount{0};
    std::atomic<uint32_t> s_debugGsPackedVertexCount{0};
    std::atomic<uint32_t> s_debugGsVertexKickCount{0};
    std::atomic<uint32_t> s_debugCopyRegCount{0};
    std::atomic<uint32_t> s_debugTexaWriteCount{0};
    std::atomic<uint32_t> s_debugCvFontUploadCount{0};
    std::atomic<uint32_t> s_debugLocalCopyCount{0};
}


// 12.2383: the selection point 12.2382 found missing. Default is unchanged -- the factory returns
// nullptr unless PS2X_GSBACKEND explicitly asks, so a run with no env var constructs exactly the
// GSCpuBackend it always did, on the same line it always did.
namespace ps2x { namespace gs { std::unique_ptr<GSRasterBackend> CreateSelectedRasterBackend(); } }

static std::unique_ptr<GSRasterBackend> SelectRasterBackend()
{
    std::unique_ptr<GSRasterBackend> sel = ps2x::gs::CreateSelectedRasterBackend();
    if (sel) return sel;
    return std::make_unique<GSCpuBackend>();
}

// PS2X_GSBACKEND=soft: whole GIF packets go to the renderer in gssoft/, which works directly in the
// runtime's GS memory. The code below then only sees the registers that talk to the EE (SIGNAL,
// FINISH, LABEL, display). Every use is under m_stateMutex.
extern std::atomic<uint64_t> g_eeVBlanks;               // Kernel/EeScheduler.cpp
int playerSetting(const char *name, int otherwise);     // player_menu.cpp
extern std::atomic<int> g_gameSpeed;                    // the same: turbo
extern std::atomic<bool> g_loading;                     // the same: a room loads behind a black picture
std::atomic<int> g_scaleWish{1};                        // resolution, times the console's (player_menu.cpp)
static int softScale() { const char *e = std::getenv("PS2X_SCALE"); const int v = playerSetting("resolution", e ? std::atoi(e) : 1); return v > 0 ? v : 2; }      // 0 = automatic: player_menu.cpp follows the window
static std::unique_ptr<GsSoftAsync> s_soft;            // draws on its own thread
// Who draws: 0 = the processor, 1 = the graphics card through Vulkan, 2 = through Direct3D 12. Setting "renderer", else PS2X_RENDERER. If the card can't, the processor does.
std::atomic<int> g_rendererWish{0}; static int s_renderer = 0;
// Turbo makes more pictures than anybody can see. As many are drawn as the player has chosen a second (60 or 120), always one of the same number, so that they follow each other evenly.
static int picturesPerShown()
{
    if (g_loading.load(std::memory_order_relaxed)) return 3; const int speed = g_gameSpeed.load(std::memory_order_relaxed); if (speed <= 1) return 1;
    static int fps = 60; static uint64_t asked = 0u; if (const uint64_t t = g_eeVBlanks.load(std::memory_order_relaxed); t != asked) { asked = t; fps = std::max(60, playerSetting("fps", 60)); }
    static const bool old = std::getenv("PS2X_OLDTURBO") != nullptr; return old ? std::min(speed, 6) : std::clamp((speed * 60 + fps - 1) / fps, 1, 8);
}
bool gsNextUnseen() { return s_soft && s_soft->nextUnseen(); }
static std::unique_ptr<GsSoftAsync> makeSoft(uint32_t *memory)
{
    std::unique_ptr<GsGpu> gpu; std::string why;
    int who = 0;
    for (int k = g_rendererWish; !gpu && k >= 1 && k <= 2; ++k)     // Vulkan, else Direct3D 12, else the processor
    {
        gpu = GsGpu::make(k == 1 ? "vulkan" : "d3d12", g_scaleWish.load(), why); if (gpu) who = k;
        if (gpu) std::fprintf(stderr, "[gssoft] drawn by %s\n", gpu->name().c_str()); else std::fprintf(stderr, "[gssoft] %s is not possible here (%s)\n", k == 1 ? "Vulkan" : "Direct3D 12", why.c_str());
    }
    if (!gpu) std::fprintf(stderr, "[gssoft] drawn by the processor\n");
    s_renderer = who; g_rendererWish = s_renderer; return std::make_unique<GsSoftAsync>(memory, g_scaleWish, true, 0, std::move(gpu));
}
std::atomic<unsigned> g_softIdlePresents{0};   // presents in a row with nothing drawn (PS2X_HANGDUMP)
static bool s_softHost = false;                                // a host register is being passed back

// The picture is made on the renderer's thread; the frame given back here is the newest one that is finished, usually the one before.
static std::mutex s_softPictureMutex; static PresentationFrame s_softPicture;
std::atomic<uint32_t> g_blackPictures{0u};             // so many pictures in a row were black (Kernel/EeScheduler.cpp: loading)
static void softPicture(const GSPresentationRequest &q, const GsSoft::Stats &stats, const std::vector<uint32_t> &px, int w, int h)
{
    static uint64_t n = 0, prims = 0, flushes = 0, ticks0 = 0; static auto t0 = std::chrono::steady_clock::now();
    static const int every = [] { const char *e = std::getenv("PS2X_SOFTSHOT_EVERY"); return e ? std::atoi(e) : 0; }();
    g_softIdlePresents = stats.prims != 0 ? 0u : g_softIdlePresents + 1u;
    prims += stats.prims; flushes += stats.flushes;
    ++n;
    if (static std::FILE *const log = [] { const char *e = std::getenv("PS2X_PICLOG"); return e ? std::fopen(e, "w") : nullptr; }(); log)      // tests: when each picture was there, and the game's 1/60 second it was asked for in
    { std::fprintf(log, "%.3f %llu\n", std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count(), (unsigned long long)q.vsyncTick); if (n % 20u == 0u) std::fflush(log); }
    if (n % 300u == 0u)
    {
        const auto t1 = std::chrono::steady_clock::now();
        std::fprintf(stderr, "[gssoft] present %llu: %llu prims, %llu flushes, %.1f ms per present, %.2f ms per game tick\n", (unsigned long long)n,
                     (unsigned long long)(prims / 300u), (unsigned long long)(flushes / 300u), std::chrono::duration<double, std::milli>(t1 - t0).count() / 300.0,
                     std::chrono::duration<double, std::milli>(t1 - t0).count() / (double)std::max<uint64_t>(1u, g_eeVBlanks.load() - ticks0));
        ticks0 = g_eeVBlanks.load();
        std::fflush(stderr); prims = flushes = 0; t0 = t1;
    }
    if (w <= 0 || h <= 0) return;
    { bool black = true; for (size_t i = 0; i < px.size() && black; i += 61u) black = (px[i] & 0xF8F8F8u) == 0u; g_blackPictures = black ? g_blackPictures + 1u : 0u; }
    if (every > 0 && n % (uint64_t)every == 0u)
    {
        char name[64]; std::snprintf(name, sizeof name, "soft_p%06llu.ppm", (unsigned long long)n);
        if (std::FILE *o = std::fopen(name, "wb"))
        {
            std::vector<uint8_t> rgb; rgb.reserve((size_t)w * h * 3u); for (uint32_t v : px) { rgb.push_back((uint8_t)v); rgb.push_back((uint8_t)(v >> 8)); rgb.push_back((uint8_t)(v >> 16)); }
            std::fprintf(o, "P6\n%d %d\n255\n", w, h); std::fwrite(rgb.data(), 1, rgb.size(), o); std::fclose(o);
        }
    }
    static PresentationFrame f; f.width = (uint32_t)w; f.height = (uint32_t)h; f.pixels.resize((size_t)w * h * 4u); std::memcpy(f.pixels.data(), px.data(), f.pixels.size());   // rows without gaps
    f.displayFbp = f.sourceFbp = (uint32_t)((q.pmode & 2u ? q.dispfb2 : q.dispfb1) & 0x1FFu);
    std::lock_guard<std::mutex> l(s_softPictureMutex); std::swap(s_softPicture, f);      // the one before becomes the room for the next
}
bool gsSoftNewest(std::vector<uint8_t> &px, int &w, int &h)     // the newest finished picture, for the small ones in the list of saves
{ std::lock_guard<std::mutex> l(s_softPictureMutex); px = s_softPicture.pixels; w = (int)s_softPicture.width; h = (int)s_softPicture.height; return !px.empty(); }
void gsSoftFollowScale();
bool g_cardShows = false;                               // the card put it into the window itself: no copy is wanted (ps2_runtime.cpp)
int g_holdPictures = 0;                                 // so many pictures are not shown: the screen was made again and nothing is drawn in it yet (player_progressive.cpp)
static void softPresent(const GSPresentationRequest &q, PresentationFrame &f)
{
    if (s_renderer != 0 && s_soft->gpuLost()) { g_rendererWish = 0; gsSoftFollowScale(); }       // the card failed: a renderer for the processor, with all its threads
    if (static const bool count = std::getenv("PS2X_NEWPICS") != nullptr; count) { static std::string row; static int n = 0; char t[24]; std::snprintf(t, sizeof t, "%x/%x@%llu ", (unsigned)(q.dispfb1 & 0x1FF), (unsigned)(q.dispfb2 & 0x1FF), (unsigned long long)(g_eeVBlanks.load() % 1000)); row += t; if (++n == 12) { std::fprintf(stderr, "\n[shown] %s\n", row.c_str()); n = 0; row.clear(); } }
    if (g_holdPictures > 0) { --g_holdPictures; if (!g_cardShows) { std::lock_guard<std::mutex> l(s_softPictureMutex); f = s_softPicture; } return; }      // the last one stays
    s_soft->present({q.pmode, q.smode2, q.dispfb1, q.display1, q.dispfb2, q.display2, q.bgcolor}, [q](const GsSoft::Stats &stats, std::vector<uint32_t> &px, int w, int h) { softPicture(q, stats, px, w, h); });
    if (g_cardShows) return;
    std::lock_guard<std::mutex> l(s_softPictureMutex); f = s_softPicture;
}

GS::GS()
    : m_backend(SelectRasterBackend())
{
    reset();
}

void GS::init(uint8_t *vram, uint32_t vramSize, GSRegisters *privRegs)
{
    m_localMemoryStorage = vram;
    m_localMemorySize = vramSize;
    m_privRegs = privRegs;
    if (!m_backend)
        m_backend = SelectRasterBackend();   // 12.2383
    m_backend->Initialize(vram, vramSize);
    if (const char *e = std::getenv("PS2X_GSBACKEND"); e && std::strcmp(e, "soft") == 0 && vram && vramSize >= (4u << 20))
    {
        // PS2X_SCALE=2: twice as many pixels each way.
        g_scaleWish = softScale(); const char *who = std::getenv("PS2X_RENDERER"); g_rendererWish = playerSetting("renderer", who ? std::atoi(who) : 0);
        s_soft = makeSoft(reinterpret_cast<uint32_t *>(vram));
        std::fprintf(stderr, "[gssoft] scale %d\n", s_soft->scale());
        s_soft->onHostRegister = [this](uint32_t r, uint64_t v) { s_softHost = true; writeRegister((uint8_t)r, v); s_softHost = false; };
        std::fprintf(stderr, "[gssoft] renderer active\n");
    }
    reset();
}

// Another resolution (player's menu) while the game stands still and nothing is on its way to the renderer (saveStatePoll).
void gsSoftFollowScale()
{
    if (!s_soft || (g_scaleWish == s_soft->scale() && g_rendererWish == s_renderer)) return;
    std::vector<uint8_t> all; s_soft->sync().state([&](void *p, size_t n) { const size_t at = all.size(); all.resize(at + n); std::memcpy(&all[at], p, n); });
    uint32_t *memory = s_soft->sync().vram(); auto host = s_soft->onHostRegister; s_soft.reset();
    s_soft = makeSoft(memory); s_soft->onHostRegister = host; g_scaleWish = s_soft->scale();
    size_t at = 0; s_soft->sync().state([&](void *p, size_t n) { std::memcpy(p, &all[at], n); at += n; }); s_soft->restart();
    std::fprintf(stderr, "[gssoft] scale now %d\n", s_soft->scale());
}

bool gsSoftResting() { static const bool never = std::getenv("PS2X_NOREST") != nullptr; return !never && s_soft && s_soft->resting(); }      // on the graphics thread (ps2_vif1_interpreter.cpp)

void GS::reset()
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    std::memset(m_ctx, 0, sizeof(m_ctx));
    m_prim = {};
    m_primRegister = {};
    m_prmodeRegister = {};
    m_curR = 0x80;
    m_curG = 0x80;
    m_curB = 0x80;
    m_curA = 0x80;
    m_curQ = 1.0f;
    m_curS = 0.0f;
    m_curT = 0.0f;
    m_curU = 0;
    m_curV = 0;
    m_curFog = 0;
    m_fogR = 0;
    m_fogG = 0;
    m_fogB = 0;
    m_prmodecont = true;
    m_pabe = false;
    m_scanmsk = 0u;
    m_dimx = 0u;
    m_dthe = 0u;
    // S12.1605: init was 0 = MASK, the OPPOSITE of the rasteriser s always-clamp behaviour. Now
    // that COLCLAMP is actually honoured, an unwritten default of 0 would silently flip every draw
    // to wrap and the experiment would measure the initialiser rather than the game (the exact
    // failure mode that spoiled PS2X_NOBLEND, PS2X_NOADD and PS2X_DARKFILL). The GS powers up
    // clamping, so 1 is both correct and the safe default.
    // S12.1605: PS2X_FORCEMASK=1 starts in MASK mode so wrap-vs-clamp can be A/B tested. The game
    // has never been observed to write COLCLAMP (the only clean writes are the port s own seeded
    // constant from Support.h), so the default decides the behaviour and the experiment must set it
    // explicitly rather than inherit it.
    {
        static const bool s_forceMask = [] {
            const char *e = std::getenv("PS2X_FORCEMASK");
            return e != nullptr && e[0] != '0';
        }();
        m_colclamp = s_forceMask ? 0u : 1u;
    }
    m_texa = {0u, false, 0u};
    m_texclut = {0u, 0u, 0u};
    m_bitbltbuf = {};
    m_trxpos = {};
    m_trxreg = {};
    m_trxdir = 3;
    m_vtxCount = 0;
    m_vtxIndex = 0;
    m_preferredDisplaySourceFrame = {};
    m_preferredDisplayDestFbp = 0;
    m_hasPreferredDisplaySource = false;
    if (m_backend)
    {
        m_backend->Flush();
        m_backend->Sync(GSSyncReason::Reset);
        m_backend->Reset();
    }
    {
        std::lock_guard<std::mutex> presentationLock(m_presentationMutex);
        m_hostPresentationFrame.clear();
        m_hostPresentationWidth = 0u;
        m_hostPresentationHeight = 0u;
        m_hostPresentationDisplayFbp = 0u;
        m_hostPresentationSourceFbp = 0u;
        m_hostPresentationUsedPreferred = false;
        m_hasHostPresentationFrame = false;
    }

    m_debugHistoryWrite = 0;
    m_debugHistoryCount = 0;
    m_debugNextSeq = 1;
    m_debugFrameIndex = 0;
    m_debugLastVsyncTick = UINT64_MAX;

    for (int i = 0; i < 2; ++i)
    {
        m_ctx[i].frame.fbw = 10;
        m_ctx[i].scissor = {0, 639, 0, 447};
        m_ctx[i].xyoffset = {0, 0};
    }
}

GSContext &GS::activeContext()
{
    return m_ctx[m_prim.ctxt ? 1 : 0];
}

void GS::snapshotVRAM()
{
    // Presentation/debug snapshots run outside m_stateMutex so the EE can keep
    // feeding the GS while a backend performs host-side conversion. Keep the
    // selected backend alive and unswappable for the duration of the call.
    std::lock_guard<std::mutex> backendLock(m_backendLifetimeMutex);
    if (!m_backend)
        return;
    std::vector<uint8_t> snapshot;
    m_backend->Sync(GSSyncReason::DebugReadback);
    m_backend->SnapshotVram(snapshot);
    std::lock_guard<std::mutex> lock(m_snapshotMutex);
    m_displaySnapshot.swap(snapshot);
}

const uint8_t *GS::lockDisplaySnapshot(uint32_t &outSize)
{
    m_snapshotMutex.lock();
    if (m_displaySnapshot.empty())
    {
        outSize = 0;
        return nullptr;
    }

    outSize = static_cast<uint32_t>(m_displaySnapshot.size());
    return m_displaySnapshot.data();
}

GSDebugSnapshot GS::getDebugSnapshot() const
{
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);

    GSDebugSnapshot snapshot{};
    snapshot.ctx[0] = m_ctx[0];
    snapshot.ctx[1] = m_ctx[1];
    snapshot.prim = m_prim;
    snapshot.texa = m_texa;
    snapshot.texclut = m_texclut;
    snapshot.scanmsk = m_scanmsk;
    snapshot.dimx = m_dimx;
    snapshot.dthe = m_dthe;
    snapshot.colclamp = m_colclamp;
    snapshot.bitbltbuf = m_bitbltbuf;
    snapshot.trxpos = m_trxpos;
    snapshot.trxreg = m_trxreg;
    const GSTransferSnapshot transfer = m_backend ? m_backend->GetTransferSnapshot() : GSTransferSnapshot{};
    snapshot.trxdir = transfer.direction;
    snapshot.transferX = transfer.x;
    snapshot.transferY = transfer.y;
    snapshot.transferTotalPixels = transfer.totalPixels;
    snapshot.transferCopiedPixels = transfer.copiedPixels;
    snapshot.lastDisplayBaseBytes = m_lastDisplayBaseBytes;
    snapshot.preferredDisplaySourceFrame = m_preferredDisplaySourceFrame;
    snapshot.preferredDisplayDestFbp = m_preferredDisplayDestFbp;
    snapshot.hasPreferredDisplaySource = m_hasPreferredDisplaySource;
    {
        std::lock_guard<std::mutex> presentationLock(m_presentationMutex);
        snapshot.hostPresentationWidth = m_hostPresentationWidth;
        snapshot.hostPresentationHeight = m_hostPresentationHeight;
        snapshot.hostPresentationDisplayFbp = m_hostPresentationDisplayFbp;
        snapshot.hostPresentationSourceFbp = m_hostPresentationSourceFbp;
        snapshot.hostPresentationUsedPreferred = m_hostPresentationUsedPreferred;
        snapshot.hasHostPresentationFrame = m_hasHostPresentationFrame;
    }
    snapshot.localToHostPendingBytes = transfer.localToHostPendingBytes;
    return snapshot;
}

std::vector<GSDebugHistoryEntry> GS::getDebugHistory() const
{
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);

    std::vector<GSDebugHistoryEntry> out;
    out.reserve(m_debugHistoryCount);
    const size_t first = (m_debugHistoryWrite + kDebugHistoryCapacity - m_debugHistoryCount) % kDebugHistoryCapacity;
    for (size_t i = 0; i < m_debugHistoryCount; ++i)
    {
        out.push_back(m_debugHistory[(first + i) % kDebugHistoryCapacity]);
    }
    return out;
}

void GS::clearDebugHistory()
{
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    m_debugHistoryWrite = 0;
    m_debugHistoryCount = 0;
    m_debugNextSeq = 1;
    m_debugFrameIndex = 0;
    m_debugLastVsyncTick = UINT64_MAX;
}

bool GS::isDebugHistoryPaused() const
{
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    return m_debugHistoryPaused;
}

void GS::setDebugHistoryPaused(bool paused)
{
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    m_debugHistoryPaused = paused;
}

GSDebugHistoryEntry GS::makeDebugEventUnlocked(GSDebugEventKind kind) const
{
    GSDebugHistoryEntry entry{};
    entry.kind = kind;
    entry.prim = m_prim;
    const uint32_t ci = m_prim.ctxt ? 1u : 0u;
    entry.frame = m_ctx[ci].frame;
    entry.zbuf = m_ctx[ci].zbuf;
    entry.tex0 = m_ctx[ci].tex0;
    entry.scissor = m_ctx[ci].scissor;
    entry.test = m_ctx[ci].test;
    entry.alpha = m_ctx[ci].alpha;
    entry.bitbltbuf = m_bitbltbuf;
    entry.trxpos = m_trxpos;
    entry.trxreg = m_trxreg;
    const GSTransferSnapshot transfer = m_backend ? m_backend->GetTransferSnapshot() : GSTransferSnapshot{};
    entry.trxdir = transfer.direction;
    entry.transferPixels = transfer.totalPixels;
    return entry;
}

void GS::recordDebugEventUnlocked(GSDebugHistoryEntry entry)
{
    if (m_debugHistoryPaused)
    {
        return;
    }

    const uint64_t tick = m_privRegs ? m_privRegs->vsyncTick.load(std::memory_order_acquire) : 0u;
    if (m_debugLastVsyncTick == UINT64_MAX)
    {
        m_debugLastVsyncTick = tick;
    }
    else if (tick != m_debugLastVsyncTick)
    {
        ++m_debugFrameIndex;
        m_debugLastVsyncTick = tick;
    }

    entry.seq = m_debugNextSeq++;
    entry.vsyncTick = tick;
    entry.frameIndex = m_debugFrameIndex;

    m_debugHistory[m_debugHistoryWrite] = entry;
    m_debugHistoryWrite = (m_debugHistoryWrite + 1u) % kDebugHistoryCapacity;
    if (m_debugHistoryCount < kDebugHistoryCapacity)
    {
        ++m_debugHistoryCount;
    }
}


// ===== PLAN 12.2107: PATH1 (VU1) VERTICES ARRIVE SHORT BY EXACTLY 0x8000 = 2048.0 px. =====
// Measured over 8,520 TRI_STRIP draws: only 26 (0.3%) of VU1 primitives land inside the viewport
// as decoded, but 6,483 (76.1%) do once 0x8000 is added to the raw 12.4 XY. EE-generated SPRITEs
// go through the identical decode, the identical /16 and the identical XYOFFSET subtraction and
// are 97.7% correct as-is -- which is what rules out the decode, the offset and the sign handling.
// Span collapses from median 228.13 px to 32.06 px, and 35% of strips currently straddle the
// unsigned 16-bit wrap (one vertex ~40, another ~4060), which is the entire source of
// meanArea=208,216 and the 28.2% "degenerate slivers" of 12.2105.
// The constant is not arbitrary: 12.1984 recorded the guest's own viewport matrix as
// qw54 = [+2048.0 +2048.0 -56.2744 +1.0], i.e. ox = oy = 2048 -- the exact value missing.
//
// WARNING -- THIS IS A DIAGNOSTIC SHIM, NOT A FIX. It papers over a value the VU1 pipeline should
// have added itself; the real defect is upstream (either the qw54 row never reaches the FMAC, or
// the offset survives the float transform and is lost in the integer/store/XGKICK path). Gated so
// the default tree is unchanged and it can be A/B'd against the same binary. Authorised by the
// standing instruction to alter runtime behaviour to reach a playable state.
static bool ps2xXyBiasEnabled()
{
    static const bool s_on = []() {
        const char *e = std::getenv("PS2X_XYBIAS");
        const bool v = (e != nullptr && e[0] != '0');
        std::fprintf(stderr, "[xybias] REGISTERED on=%d (adds 0x8000 to PATH1 raw XY)%c", v ? 1 : 0, 10);
        std::fflush(stderr);
        return v;
    }();
    return s_on;
}
// 12.2107a: the g_gifCurrentPath==0 gate NEVER FIRED -- [xybias] REGISTERED printed but the
// "applied" counter never did. VU1's XGKICK reaches processGIFPacket directly (see 12.2084) without
// establishing an arbiter path context, so PATH1 traffic is not identifiable that way here.
// Gate on the PRIMITIVE TYPE instead, which is what the measurement actually separates: TRI_STRIP
// (VU1-transformed) is displaced by 2048 and SPRITE (EE-generated, 97.7% already inside the
// viewport) is not. Biasing sprites would break the one path that is currently correct.
static inline void ps2xApplyXyBias(uint16_t &x, uint16_t &y, GSPrimType primType)
{
    if (!ps2xXyBiasEnabled()) return;
    if (primType == GS_PRIM_SPRITE) return;
    x = static_cast<uint16_t>(x + 0x8000u);
    y = static_cast<uint16_t>(y + 0x8000u);
    static std::atomic<unsigned long long> s_n{0ull};
    const unsigned long long n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
    if ((n % 2000000ull) == 1ull)
    {
        std::fprintf(stderr, "[xybias] applied to %llu PATH1 vertices%c", n, 10);
        std::fflush(stderr);
    }
}

void GS::recordGifTagDebugEventUnlocked(uint32_t sizeBytes, uint32_t nloop, uint8_t flg, uint32_t nreg)
{
    if (m_debugHistoryPaused)
    {
        return;
    }

    GSDebugHistoryEntry entry = makeDebugEventUnlocked(GSDebugEventKind::GifTag);
    entry.gifSizeBytes = sizeBytes;
    entry.gifNloop = nloop;
    entry.gifFlg = flg;
    entry.gifNreg = static_cast<uint8_t>(std::min<uint32_t>(nreg, 16u));
    recordDebugEventUnlocked(entry);
}

void GS::recordRegisterDebugEventUnlocked(uint8_t regAddr, uint64_t value)
{
    if (m_debugHistoryPaused)
    {
        return;
    }

    switch (regAddr)
    {
    case GS_REG_PRIM:
    case GS_REG_TEX0_1:
    case GS_REG_TEX0_2:
    case GS_REG_TEX2_1:
    case GS_REG_TEX2_2:
    case GS_REG_TEXA:
    case GS_REG_TEXCLUT:
    case GS_REG_FRAME_1:
    case GS_REG_FRAME_2:
    case GS_REG_ZBUF_1:
    case GS_REG_ZBUF_2:
    case GS_REG_ALPHA_1:
    case GS_REG_ALPHA_2:
    case GS_REG_TEST_1:
    case GS_REG_TEST_2:
    case GS_REG_SCISSOR_1:
    case GS_REG_SCISSOR_2:
    case GS_REG_XYOFFSET_1:
    case GS_REG_XYOFFSET_2:
    case GS_REG_BITBLTBUF:
    case GS_REG_TRXPOS:
    case GS_REG_TRXREG:
    case GS_REG_TRXDIR:
        break;
    default:
        return;
    }

    GSDebugHistoryEntry entry = makeDebugEventUnlocked(GSDebugEventKind::Register);
    entry.reg = regAddr;
    entry.regValue = value;
    recordDebugEventUnlocked(entry);
}

void GS::recordDrawDebugEventUnlocked(int vertexCount)
{
    if (m_debugHistoryPaused)
    {
        return;
    }

    if (vertexCount <= 0)
    {
        return;
    }

    GSDebugHistoryEntry entry = makeDebugEventUnlocked(GSDebugEventKind::Draw);
    entry.vertexCount = static_cast<uint32_t>(vertexCount);

    const int count = std::min(vertexCount, kMaxVerts);
    entry.xMin = entry.xMax = m_vtxQueue[0].x;
    entry.yMin = entry.yMax = m_vtxQueue[0].y;
    entry.zMin = entry.zMax = m_vtxQueue[0].z;
    entry.aMin = entry.aMax = m_vtxQueue[0].a;

    for (int i = 1; i < count; ++i)
    {
        const GSVertex &v = m_vtxQueue[i];
        entry.xMin = std::min(entry.xMin, v.x);
        entry.xMax = std::max(entry.xMax, v.x);
        entry.yMin = std::min(entry.yMin, v.y);
        entry.yMax = std::max(entry.yMax, v.y);
        entry.zMin = std::min(entry.zMin, v.z);
        entry.zMax = std::max(entry.zMax, v.z);
        entry.aMin = std::min(entry.aMin, v.a);
        entry.aMax = std::max(entry.aMax, v.a);
    }

    recordDebugEventUnlocked(entry);
}

void GS::recordTransferDebugEventUnlocked()
{
    if (m_debugHistoryPaused)
    {
        return;
    }

    GSDebugHistoryEntry entry = makeDebugEventUnlocked(GSDebugEventKind::Transfer);
    entry.transferPixels = m_backend ? m_backend->GetTransferSnapshot().totalPixels : 0u;
    recordDebugEventUnlocked(entry);
}

void GS::recordPresentDebugEventUnlocked(uint32_t displayFbp, uint32_t sourceFbp, uint32_t width, uint32_t height, bool usedPreferred)
{
    if (m_debugHistoryPaused)
    {
        return;
    }

    GSDebugHistoryEntry entry = makeDebugEventUnlocked(GSDebugEventKind::Present);
    entry.displayFbp = displayFbp;
    entry.sourceFbp = sourceFbp;
    entry.width = width;
    entry.height = height;
    entry.usedPreferred = usedPreferred;
    recordDebugEventUnlocked(entry);
}

bool GS::getPreferredDisplaySource(GSFrameReg &outSource, uint32_t &outDestFbp) const
{
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    if (!m_hasPreferredDisplaySource)
    {
        outSource = {};
        outDestFbp = 0u;
        return false;
    }

    outSource = m_preferredDisplaySourceFrame;
    outDestFbp = m_preferredDisplayDestFbp;
    return true;
}

void GS::unlockDisplaySnapshot()
{
    m_snapshotMutex.unlock();
}

uint32_t GS::getLastDisplayBaseBytes() const
{
    return m_lastDisplayBaseBytes;
}

void GS::refreshDisplaySnapshot()
{
    snapshotVRAM();
}

GSPresentationRequest GS::buildPresentationRequestUnlocked() const
{
    GSPresentationRequest request{};
    if (!m_privRegs)
        return request;
    request.pmode = m_privRegs->pmode;
    request.smode2 = m_privRegs->smode2;
    request.dispfb1 = m_privRegs->dispfb1;
    request.display1 = m_privRegs->display1;
    request.dispfb2 = m_privRegs->dispfb2;
    request.display2 = m_privRegs->display2;
    request.bgcolor = m_privRegs->bgcolor;
    request.vsyncTick = m_privRegs->vsyncTick.load(std::memory_order_acquire);
    request.contextFrames[0] = m_ctx[0].frame;
    request.contextFrames[1] = m_ctx[1].frame;
    request.preferredSource = m_preferredDisplaySourceFrame;
    request.preferredDestFbp = m_preferredDisplayDestFbp;
    request.hasPreferredSource = m_hasPreferredDisplaySource;
    return request;
}

// The game turns its two pictures over in its interrupt for the vertical blank. The window's thread must not read the display registers
// by itself: it came before or after that by chance, showed one picture twice and missed the next (40 different ones of 60).
static std::mutex s_displayMutex; static GSPresentationRequest s_display{}; static bool s_displayKnown = false;
void GS::noteDisplay()
{
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex); if (!m_privRegs) return;
    std::lock_guard<std::mutex> l(s_displayMutex); s_display = buildPresentationRequestUnlocked(); s_displayKnown = true;
}

void GS::latchHostPresentationFrame()
{
    ps2x::gfxWait();
    GSPresentationRequest request{};
    {
        std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
        if (!m_backend || !m_privRegs)
        {
            std::lock_guard<std::mutex> presentationLock(m_presentationMutex);
            m_hostPresentationFrame.clear();
            m_hasHostPresentationFrame = false;
            m_hostPresentationWidth = m_hostPresentationHeight = 0u;
            return;
        }
        if (GsRecorder::get().present(*m_privRegs))
        {
            m_backend->Flush();
            m_backend->Sync(GSSyncReason::DebugReadback);
            std::vector<uint8_t> vram;
            if (s_soft) { const uint8_t *v = reinterpret_cast<const uint8_t *>(s_soft->sync().vram()); vram.assign(v, v + (4u << 20)); }
            else m_backend->SnapshotVram(vram);
            GsRecorder::get().start(vram, *m_privRegs);
        }
        request = buildPresentationRequestUnlocked();
        if (s_soft) { std::lock_guard<std::mutex> l(s_displayMutex); if (s_displayKnown) request = s_display; }
    }

    PresentationFrame frame{};
    if (s_soft)
    {
        std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
        softPresent(request, frame);
    }
    else
    {
        std::lock_guard<std::mutex> backendLock(m_backendLifetimeMutex);
        if (m_backend)
        {
            // 12.3187: the presentation latch is 424 ms/present (12.3186), 75% of the whole
            // frame. Split it three ways -- Flush drains queued GS work, Sync waits for the
            // backend, Present produces the pixels. They imply different fixes.
            extern unsigned long long g_latchFlushNs, g_latchSyncNs, g_latchPresentNs, g_latchN;
            const auto _l0 = std::chrono::steady_clock::now();
            m_backend->Flush();
            const auto _l1 = std::chrono::steady_clock::now();
            m_backend->Sync(GSSyncReason::Presentation);
            const auto _l2 = std::chrono::steady_clock::now();
            frame = m_backend->Present(request);
            const auto _l3 = std::chrono::steady_clock::now();
            g_latchFlushNs   += (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(_l1 - _l0).count();
            g_latchSyncNs    += (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(_l2 - _l1).count();
            g_latchPresentNs += (unsigned long long)std::chrono::duration_cast<
                std::chrono::nanoseconds>(_l3 - _l2).count();
            ++g_latchN;
        }
    }

    const bool hasFrame = static_cast<bool>(frame);
    const uint32_t displayFbp = frame.displayFbp;
    const uint32_t sourceFbp = frame.sourceFbp;
    const uint32_t width = frame.width;
    const uint32_t height = frame.height;
    const bool usedPreferred = frame.usedPreferred;
    {
        std::lock_guard<std::mutex> presentationLock(m_presentationMutex);
        m_hostPresentationFrame = std::move(frame.pixels);
        m_hostPresentationWidth = width;
        m_hostPresentationHeight = height;
        m_hostPresentationDisplayFbp = displayFbp;
        m_hostPresentationSourceFbp = sourceFbp;
        m_hostPresentationUsedPreferred = usedPreferred;
        m_hasHostPresentationFrame = hasFrame;
    }

    if (hasFrame)
    {
        std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
        recordPresentDebugEventUnlocked(displayFbp, sourceFbp, width, height, usedPreferred);
    }
}

bool GS::copyLatchedHostPresentationFrame(std::vector<uint8_t> &outPixels,
                                          uint32_t &outWidth,
                                          uint32_t &outHeight,
                                          uint32_t *outDisplayFbp,
                                          uint32_t *outSourceFbp,
                                          bool *outUsedPreferred) const
{
    std::lock_guard<std::mutex> lock(m_presentationMutex);
    if (!m_hasHostPresentationFrame || m_hostPresentationFrame.empty())
    {
        outPixels.clear();
        outWidth = 0u;
        outHeight = 0u;
        if (outDisplayFbp)
            *outDisplayFbp = 0u;
        if (outSourceFbp)
            *outSourceFbp = 0u;
        if (outUsedPreferred)
            *outUsedPreferred = false;
        return false;
    }

    outWidth = m_hostPresentationWidth;
    outHeight = m_hostPresentationHeight;
    if (outDisplayFbp)
        *outDisplayFbp = m_hostPresentationDisplayFbp;
    if (outSourceFbp)
        *outSourceFbp = m_hostPresentationSourceFbp;
    if (outUsedPreferred)
        *outUsedPreferred = m_hostPresentationUsedPreferred;

    const size_t packedRowBytes = static_cast<size_t>(outWidth) * 4u;
    outPixels.resize(packedRowBytes * static_cast<size_t>(outHeight));
    if (outWidth != 0u && outHeight != 0u)
    {
        const size_t sourceRowBytes = m_hostPresentationFrame.size() == outPixels.size() ? packedRowBytes : static_cast<size_t>(kHostFrameWidth) * 4u;
        for (uint32_t y = 0; y < outHeight; ++y)
        {
            const size_t srcOffset = static_cast<size_t>(y) * sourceRowBytes;
            const size_t dstOffset = static_cast<size_t>(y) * packedRowBytes;
            if (srcOffset + packedRowBytes > m_hostPresentationFrame.size() ||
                dstOffset + packedRowBytes > outPixels.size())
            {
                outPixels.clear();
                outWidth = 0u;
                outHeight = 0u;
                if (outDisplayFbp)
                    *outDisplayFbp = 0u;
                if (outSourceFbp)
                    *outSourceFbp = 0u;
                if (outUsedPreferred)
                    *outUsedPreferred = false;
                return false;
            }

            std::memcpy(outPixels.data() + dstOffset,
                        m_hostPresentationFrame.data() + srcOffset,
                        packedRowBytes);
        }
    }
    return true;
}

// PLAN 12.1836a: STOP GUESSING WHICH CALLER IS LIVE.
// Three probes in a row (12.1832 DMA site, 12.1836 processGIFPacket x2) reported nothing
// while uploads demonstrably ran, each because the instrumented path was not the live one.
// Tag every route instead and let UploadImage report whichever tag was set -- if none is,
// that proves a route exists which none of this grep-chasing has found.
thread_local const char *g_ps2GifRoute = "(none)";
// 12.1838: which CALLER of uploadImageNativeUnlocked. 12.1837 showed that function
// delivers 100% magenta; this says which of its entries supplies it. The dma tag also
// re-tests 12.1832, whose "never executes" was measured during the stale-binary window.
thread_local const char *g_ps2UpEntry = "(none)";

void GS::processGIFPacket(const uint8_t *data, uint32_t sizeBytes)
{
    ps2x::gfxWait();
    // 12.2858: 4.5 ms/present over ~54 packets is 83 us each -- the scale of a LOCK WAIT, not a
    // parse. m_stateMutex is also taken by the flush/submit thread, so the guest can block here.
    // Time the acquisition separately from the work it guards.
    static const bool s_lkOn = [] {
        const char *e = std::getenv("PS2X_GIFLOCK");
        return e != nullptr && e[0] != '0';
    }();
    if (s_lkOn)
    {
        static std::atomic<unsigned long long> s_ns{0ull}, s_n{0ull}, s_max{0ull};
        const auto _l0 = std::chrono::steady_clock::now();
        m_stateMutex.lock();
        const unsigned long long _d = (unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - _l0).count();
        const unsigned long long _t = s_ns.fetch_add(_d, std::memory_order_relaxed) + _d;
        const unsigned long long _c = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        unsigned long long _m = s_max.load(std::memory_order_relaxed);
        while (_d > _m && !s_max.compare_exchange_weak(_m, _d)) {}
        if ((_c % 20000ull) == 0ull)
        { std::fprintf(stderr, "[giflock] acquires=%llu total=%.1f ms mean=%.1f us max=%.1f us%c",
                       _c, _t/1.0e6, _t/1.0e3/(double)_c, s_max.load()/1.0e3, 10);
          std::fflush(stderr); }
        m_stateMutex.unlock();
    }
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    if (!data || sizeBytes < 16 || !m_backend)
        return;
    GsRecorder::get().packet(data, sizeBytes);
    if (s_soft) { s_soft->setLoading(picturesPerShown()); extern const uint8_t *symbolsPacket(const uint8_t *, uint32_t); s_soft->packet(symbolsPacket(data, sizeBytes), sizeBytes); return; }      // player_symbols.cpp

    // Â§12.1494: WHERE DO THE PATH1 PACKETS GO?
    // Â§Â§12.1492-12.1493 narrowed the loss to this function: ~21,500 PATH1 packets in, ~2,420
    // primitives out (~11 %), with the input side proven well-formed and explicitly requesting
    // PRIM=4 (TRIANGLE STRIP). This is the FIRST early-out in the function -- a packet swallowed
    // here emits no primitive at all, silently. Count the split before doing anything else.
    // Gated by PS2X_GIFCONSUME, default OFF: this is the hot path and Â§12.1441 cost 2.2x to
    // exactly this kind of ungated per-item instrumentation.
    {
        static const bool s_gc = []() {
            const char *e = std::getenv("PS2X_GIFCONSUME");
            return e != nullptr && e[0] != '\0' && e[0] != '0';
        }();
        if (s_gc)
        {
            extern std::atomic<uint32_t> g_gifCurrentPath;   // Â§12.1487
            const uint32_t gp = g_gifCurrentPath.load(std::memory_order_relaxed);
            const uint64_t t0 = loadLE64(data);
            const uint32_t nl = static_cast<uint32_t>(t0 & 0x7FFFu);
            const uint32_t fl = static_cast<uint32_t>((t0 >> 58) & 0x3u);
            const bool img = tryProcessNativeImageUploadPacket(data, sizeBytes);
            static std::atomic<uint64_t> s_in[5], s_img[5], s_nl0[5];
            // §12.1496: 0xFF (no arbiter context) gets its OWN bucket 4 -- masking it with &3 aliased
            // every un-attributed call onto PATH3 and produced §12.1495's impossible numbers.
            const uint32_t pi = (gp <= 3u) ? gp : 4u;
            s_in[pi].fetch_add(1ull, std::memory_order_relaxed);
            if (img) s_img[pi].fetch_add(1ull, std::memory_order_relaxed);
            if (nl == 0u) s_nl0[pi].fetch_add(1ull, std::memory_order_relaxed);
            static std::atomic<uint64_t> s_tot{0ull};
            const uint64_t tk = s_tot.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            if ((tk % 5000ull) == 0ull)
            {
                std::fprintf(stderr, "\n[gifconsume] tot=%llu |", (unsigned long long)tk);
                for (uint32_t p = 1u; p <= 4u; ++p)
                    std::fprintf(stderr, " path%u in=%llu **swallowedAsImage=%llu** nloop0=%llu |",
                                 p,
                                 (unsigned long long)s_in[p].load(std::memory_order_relaxed),
                                 (unsigned long long)s_img[p].load(std::memory_order_relaxed),
                                 (unsigned long long)s_nl0[p].load(std::memory_order_relaxed));
                std::fprintf(stderr, " (lastFlg=%u nloop=%u)\n", fl, nl);
                std::fflush(stderr);
            }
            if (img) return;
            // fall through to the normal parse below WITHOUT calling the helper twice
            goto gif_parse_body;
        }
    }
    if (tryProcessNativeImageUploadPacket(data, sizeBytes))
        return;
gif_parse_body:;

    PS2_IF_AGRESSIVE_LOGS({
        const uint32_t packetIndex = s_debugGifPacketCount.fetch_add(1, std::memory_order_relaxed);
        if (packetIndex < 48u)
        {
            const uint64_t tagLo = loadLE64(data);
            const uint32_t nloop = static_cast<uint32_t>(tagLo & 0x7FFFu);
            }
            const uint8_t flg = static_cast<uint8_t>((tagLo >> 58) & 0x3u);
            uint32_t nreg = static_cast<uint32_t>((tagLo >> 60) & 0xFu);
            if (nreg == 0u)
                nreg = 16u;
            RUNTIME_LOG("[gs:gif] idx=" << packetIndex
                                        << " size=" << sizeBytes
                                        << " nloop=" << nloop
                                        << " flg=" << static_cast<uint32_t>(flg)
                                        << " nreg=" << nreg
                                        << " ctx0fbp=" << m_ctx[0].frame.fbp
                                        << " ctx1fbp=" << m_ctx[1].frame.fbp
                                        << std::endl);
        }
    });

    uint32_t offset = 0;
    while (offset + 16 <= sizeBytes)
    {
        uint64_t tagLo = loadLE64(data + offset);
        uint64_t tagHi = loadLE64(data + offset + 8);
        offset += 16;

        m_curQ = 1.0f;

        uint32_t nloop = static_cast<uint32_t>(tagLo & 0x7FFF);
        uint8_t flg = static_cast<uint8_t>((tagLo >> 58) & 0x3);
        uint32_t nreg = static_cast<uint32_t>((tagLo >> 60) & 0xF);
        {   // 12.2860: the REAL parse loop -- ungated, verified by mapping the function's gates
            // first (12.2859's rule). Count tags and their nloop x nreg work before timing
            // anything (12.2243). PS2X_GIFLOCK is the GIF-accounting switch.
            static const bool s_cnt = [] {
                const char *e = std::getenv("PS2X_GIFLOCK");
                return e != nullptr && e[0] != '0';
            }();
            if (s_cnt)
            {
                // 12.2862: split by FLG. Only PACKED (0) and REGLIST (1) perform nloop x nreg
                // register writes; IMAGE (2) carries nloop QUADWORDS of pixel data and no register
                // writes at all. 12.2860 multiplied regardless and inflated the count.
                static std::atomic<unsigned long long> s_t{0ull}, s_reg{0ull}, s_img{0ull},
                                                       s_nP{0ull}, s_nI{0ull};
                const unsigned long long _t = s_t.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                const unsigned long long _nl = (unsigned long long)nloop;
                const unsigned long long _nr = (unsigned long long)(nreg ? nreg : 16u);
                if (flg == 2u) { s_img.fetch_add(_nl, std::memory_order_relaxed);
                                 s_nI.fetch_add(1ull, std::memory_order_relaxed); }
                else           { s_reg.fetch_add(_nl * _nr, std::memory_order_relaxed);
                                 s_nP.fetch_add(1ull, std::memory_order_relaxed); }
                if ((_t % 50000ull) == 0ull)
                    std::fprintf(stderr, "[giftag] tags=%llu | reg-mode tags=%llu writes=%llu"
                                 " | IMAGE tags=%llu qwords=%llu\n",
                                 _t, s_nP.load(), s_reg.load(), s_nI.load(), s_img.load());
            }
        }
        if (nreg == 0)
            nreg = 16;

        recordGifTagDebugEventUnlocked(sizeBytes, nloop, flg, nreg);

        // Â§12.1495: TAG-LEVEL CENSUS INSIDE THE PARSE LOOP.
        // Â§12.1494 killed the image-upload early-out (swallowedAsImage=0 everywhere) and showed the
        // PATH1 yield is ~54 % BEFORE the freeze and collapses after it. This counts tags by `flg`
        // and by PRE'd PRIM, cumulatively, printed on a period -- so DIFFERENCING two consecutive
        // blocks shows what changes across the freeze (rule dccclxxix; the same technique that made
        // the frozen tristrip counter visible in Â§12.1475).
        // flg: 0=PACKED 1=REGLIST 2=IMAGE 3=disable.
        {
            static const bool s_tc = []() {
                const char *e = std::getenv("PS2X_GIFCONSUME");
                return e != nullptr && e[0] != '\0' && e[0] != '0';
            }();
            if (s_tc)
            {
                extern std::atomic<uint32_t> g_gifCurrentPath;   // Â§12.1487
                const uint32_t gpRaw = g_gifCurrentPath.load(std::memory_order_relaxed);
                const uint32_t gp = (gpRaw <= 3u) ? gpRaw : 4u;   // §12.1496: unknown -> bucket 4
                static std::atomic<uint64_t> s_tagsByFlg[5][4];   // [path(4=unknown)][flg]
                static std::atomic<uint64_t> s_p4[5], s_nl0[5];
                s_tagsByFlg[gp][flg & 3u].fetch_add(1ull, std::memory_order_relaxed);
                if (nloop == 0u) s_nl0[gp].fetch_add(1ull, std::memory_order_relaxed);
                if (((tagLo >> 46) & 1) && (((tagLo >> 47) & 0x7u) == 4u))
                    s_p4[gp].fetch_add(1ull, std::memory_order_relaxed);
                // §12.1507: the REGS NIBBLES themselves, for PATH1 PACKED PRIM=4 tags.
                // §12.1506 exonerated the whole GS consumer by reading -- `(tagHi >> (i*4)) & 0xF`
                // cannot turn 0x05 into 0x0D -- so if XYZ3 reaches vertexKick, the TAG must carry
                // 0x0D. This prints the nibbles directly, which is the last inference removed:
                // XYZ2=0x05 (draw) vs XYZ3=0x0D (no-draw) differ only by bit 3.
                if (gp == 1u && flg == 0u && ((tagLo >> 46) & 1) && (((tagLo >> 47) & 0x7u) == 4u))
                {
                    static std::atomic<uint64_t> s_nib[16];
                    for (uint32_t i = 0u; i < nreg && i < 16u; ++i)
                        s_nib[(uint32_t)((tagHi >> (i * 4u)) & 0xFu)].fetch_add(1ull, std::memory_order_relaxed);
                    static std::atomic<uint64_t> s_nt{0ull};
                    const uint64_t nt = s_nt.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                    if ((nt % 4000ull) == 0ull)
                    {
                        std::fprintf(stderr, "\n[regs] p1 PACKED PRIM4 tags=%llu | nibbles:",
                                     (unsigned long long)nt);
                        for (uint32_t n = 0u; n < 16u; ++n)
                            if (s_nib[n].load(std::memory_order_relaxed))
                                std::fprintf(stderr, " %s0x%X=%llu",
                                             (n == 0x5u || n == 0xDu) ? "**" : "", n,
                                             (unsigned long long)s_nib[n].load(std::memory_order_relaxed));
                        std::fprintf(stderr, "   (0x5=XYZ2 draw, 0xD=XYZ3 NO-DRAW)\n");
                        std::fflush(stderr);
                    }
                }
                static std::atomic<uint64_t> s_tags{0ull};
                const uint64_t tg = s_tags.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                if ((tg % 20000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[giftag] tags=%llu |", (unsigned long long)tg);
                    for (uint32_t p = 1u; p <= 4u; ++p)
                        std::fprintf(stderr,
                                     " p%u[PACKED=%llu REGLIST=%llu IMAGE=%llu dis=%llu nloop0=%llu **PRIM4=%llu**] |",
                                     p,
                                     (unsigned long long)s_tagsByFlg[p][0].load(std::memory_order_relaxed),
                                     (unsigned long long)s_tagsByFlg[p][1].load(std::memory_order_relaxed),
                                     (unsigned long long)s_tagsByFlg[p][2].load(std::memory_order_relaxed),
                                     (unsigned long long)s_tagsByFlg[p][3].load(std::memory_order_relaxed),
                                     (unsigned long long)s_nl0[p].load(std::memory_order_relaxed),
                                     (unsigned long long)s_p4[p].load(std::memory_order_relaxed));
                    std::fprintf(stderr, "\n");
                    std::fflush(stderr);
                }
            }
        }

        bool pre = ((tagLo >> 46) & 1) != 0;
        if (pre)
        {
            writeRegisterUnlocked(GS_REG_PRIM, (tagLo >> 47) & 0x7FF);
        }

        uint8_t regs[16];
        for (uint32_t i = 0; i < nreg; ++i)
            regs[i] = static_cast<uint8_t>((tagHi >> (i * 4)) & 0xF);

        if (flg == GIF_FMT_PACKED)
        {
            Ps2xGifFmtTimer _gft(0);   // 12.2667
            for (uint32_t loop = 0; loop < nloop; ++loop)
            {
                for (uint32_t r = 0; r < nreg; ++r)
                {
                    if (offset + 16 > sizeBytes)
                        return;
                    uint64_t lo = loadLE64(data + offset);
                    uint64_t hi = loadLE64(data + offset + 8);
                    offset += 16;
                    writeRegisterPacked(regs[r], lo, hi);
                }
            }
        }
        else if (flg == GIF_FMT_REGLIST)
        {
            Ps2xGifFmtTimer _gft(1);   // 12.2667
            for (uint32_t loop = 0; loop < nloop; ++loop)
            {
                for (uint32_t r = 0; r < nreg; ++r)
                {
                    if (offset + 8 > sizeBytes)
                        return;
                    writeRegisterUnlocked(regs[r], loadLE64(data + offset));
                    offset += 8;
                }
            }
            if ((nloop * nreg) & 1)
                offset += 8;
        }
        else if (flg == GIF_FMT_IMAGE)
        {
            Ps2xGifFmtTimer _gft(2);   // 12.2667
            uint32_t imageBytes = nloop * 16;
            if (offset + imageBytes > sizeBytes)
                imageBytes = sizeBytes - offset;
            g_ps2GifRoute = "gifpkt-offset";
            processImageData(data + offset, imageBytes);
            offset += imageBytes;
        }
    }
}

bool GS::processNativePackedGIFPacket(const uint8_t *data, uint32_t sizeBytes)
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    if (!data || sizeBytes < 16u || !m_backend)
        return false;

    if (!validatePackedGifPacket(data, sizeBytes))
        return false;

    const bool processed = visitPackedGifPacket(data, sizeBytes, [&](const PackedGifPacketTag &tag)
                                                {
        m_curQ = 1.0f;

        recordGifTagDebugEventUnlocked(sizeBytes, tag.nloop, GIF_FMT_PACKED, tag.nreg);

        const bool pre = ((tag.lo >> 46u) & 1u) != 0u;
        if (pre)
            writeRegisterUnlocked(GS_REG_PRIM, (tag.lo >> 47u) & 0x7FFu);

        uint32_t offset = tag.payloadOffset;
        for (uint32_t loop = 0u; loop < tag.nloop; ++loop)
        {
            for (uint32_t r = 0u; r < tag.nreg; ++r)
            {
                const uint64_t lo = loadLE64(data + offset);
                const uint64_t hi = loadLE64(data + offset + 8u);
                offset += 16u;
                writeRegisterPacked(tag.regs[r], lo, hi);
            }
        }

        return true; });

    if (!processed)
        return false;

    ++m_nativePackedGIFPacketCount;
    return true;
}

void GS::uploadImageNative(uint64_t bitbltbuf,
                           uint64_t trxpos,
                           uint64_t trxreg,
                           uint64_t trxdir,
                           const uint8_t *data,
                           uint32_t sizeBytes)
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    g_ps2UpEntry = "native-entry";
    if (GsRecorder::get().active() && data && sizeBytes)
        GsRecorder::get().upload({bitbltbuf, trxpos, trxreg, trxdir}, data, sizeBytes);
    uploadImageNativeUnlocked(bitbltbuf, trxpos, trxreg, trxdir, data, sizeBytes);
}

void GS::uploadImageNativeUnlocked(uint64_t bitbltbuf,
                                   uint64_t trxpos,
                                   uint64_t trxreg,
                                   uint64_t trxdir,
                                   const uint8_t *data,
                                   uint32_t sizeBytes)
{
    if (!data || sizeBytes == 0 || !m_backend)
        return;

    writeRegisterUnlocked(GS_REG_BITBLTBUF, bitbltbuf);
    writeRegisterUnlocked(GS_REG_TRXPOS, trxpos);
    writeRegisterUnlocked(GS_REG_TRXREG, trxreg);
    writeRegisterUnlocked(GS_REG_TRXDIR, trxdir);
    g_ps2GifRoute = "native-unlocked";
    processImageData(data, sizeBytes);
    ++m_nativeImageUploadCount;
}

bool GS::tryProcessNativeImageUploadPacket(const uint8_t *data, uint32_t sizeBytes)
{
    // ===== PLAN 12.1839: DISABLE THE NATIVE FAST PATH AND SEE IF THE MAGENTA GOES. =====
    // 12.1837/12.1838 measured, by route and by entry:
    //     route=native-unlocked entry=trypacket  x106  -> 100.0% magenta of 151,911,424 px
    //     route=gifpkt-offset   entry=(none)     x63   ->   0.1% magenta of 222,041,312 px
    // i.e. EVERY pixel that reaches the GS through this function is magenta, while the ordinary
    // GIF walk delivers clean data. This function is a port-specific shortcut that recognises an
    // image-upload packet and bypasses the normal parse.
    // Returning false here sends those packets down the ordinary path instead. If the frame stops
    // being magenta, this function is the defect and the normal walk already handles the packet.
    // If the magenta persists, the two routes carry DIFFERENT packets and the split was a
    // correlation, not a cause -- which would itself be worth knowing.
    // Behaviour alteration to reach a playable state is authorized; PS2X_NO_NATIVEUP=1 enables it,
    // so the default build is unchanged and this is a controlled experiment, not a silent patch.
    {
        static const bool kOff = [] {
            const char *e = std::getenv("PS2X_NO_NATIVEUP");
            return e != nullptr && e[0] != 0x30;
        }();
        if (kOff)
            return false;
    }
    constexpr uint32_t kSetupRegisters = 4u;
    constexpr uint32_t kPackedAdPayloadBytes = kSetupRegisters * 16u;
    constexpr uint64_t kPackedAdDescriptor = 0x0Eull;

    if (!data || sizeBytes < 16u + kPackedAdPayloadBytes + 16u)
        return false;

    const uint64_t setupTagLo = loadLE64(data);
    const uint64_t setupTagHi = loadLE64(data + 8u);
    const uint32_t setupNloop = static_cast<uint32_t>(setupTagLo & 0x7FFFu);
    const uint8_t setupFlg = static_cast<uint8_t>((setupTagLo >> 58u) & 0x3u);
    uint32_t setupNreg = static_cast<uint32_t>((setupTagLo >> 60u) & 0xFu);
    if (setupNreg == 0u)
        setupNreg = 16u;

    if (setupNloop != kSetupRegisters ||
        setupFlg != GIF_FMT_PACKED ||
        setupNreg != 1u ||
        (setupTagHi & 0xFull) != kPackedAdDescriptor)
    {
        return false;
    }

    uint64_t regs[kSetupRegisters] = {};
    uint32_t offset = 16u;
    constexpr uint8_t expectedRegs[kSetupRegisters] = {
        GS_REG_BITBLTBUF,
        GS_REG_TRXPOS,
        GS_REG_TRXREG,
        GS_REG_TRXDIR,
    };

    for (uint32_t i = 0; i < kSetupRegisters; ++i)
    {
        regs[i] = loadLE64(data + offset);
        const uint64_t reg = loadLE64(data + offset + 8u);
        if ((reg & 0xFFu) != expectedRegs[i])
            return false;
        offset += 16u;
    }

    const uint32_t trxdirMode = static_cast<uint32_t>(regs[3] & 0x3ull);
    const uint32_t rrw = static_cast<uint32_t>(regs[2] & 0xFFFull);
    const uint32_t rrh = static_cast<uint32_t>((regs[2] >> 32u) & 0xFFFull);
    if (trxdirMode != 0u || rrw == 0u || rrh == 0u)
        return false;

    if (offset + 16u > sizeBytes)
        return false;

    const uint64_t imageTagLo = loadLE64(data + offset);
    const uint8_t imageFlg = static_cast<uint8_t>((imageTagLo >> 58u) & 0x3u);
    const uint32_t imageNloop = static_cast<uint32_t>(imageTagLo & 0x7FFFu);
    if (imageFlg != GIF_FMT_IMAGE || imageNloop == 0u)
        return false;

    offset += 16u;
    const uint64_t imageBytes64 = static_cast<uint64_t>(imageNloop) * 16ull;
    if (imageBytes64 > 0xFFFFFFFFull)
        return false;
    const uint32_t imageBytes = static_cast<uint32_t>(imageBytes64);
    if (offset + imageBytes != sizeBytes)
        return false;

    g_ps2UpEntry = "trypacket";
    uploadImageNativeUnlocked(regs[0], regs[1], regs[2], regs[3], data + offset, imageBytes);
    return true;
}

void GS::writeRegisterPacked(uint8_t regDesc, uint64_t lo, uint64_t hi)
{
    switch (regDesc)
    {
    case 0x00:
        writeRegisterUnlocked(GS_REG_PRIM, lo & 0x7FF);
        break;
    case 0x01:
        m_curR = static_cast<uint8_t>(lo & 0xFF);
        m_curG = static_cast<uint8_t>((lo >> 32) & 0xFF);
        m_curB = static_cast<uint8_t>(hi & 0xFF);
        m_curA = static_cast<uint8_t>((hi >> 32) & 0xFF);
        // Â§12.1306: same census on the PACKED path. Both paths are instrumented at once because
        // rule (xxv) -- instrumenting only one and finding nothing would prove nothing about the
        // other, and Â§12.1298 already showed a silent second channel can carry the whole story.
        {
            static uint64_t s_hist[256] = {};
            static uint64_t s_n = 0ull;
            ++s_hist[m_curA];
            if ((++s_n % 200000ull) == 0ull)
            {
                std::printf("\n[rgbaqA] path=PACKED n=%llu |", (unsigned long long)s_n);
                for (uint32_t v = 0u; v < 256u; ++v)
                    if (s_hist[v])
                        std::printf(" %u:%llu", v, (unsigned long long)s_hist[v]);
            }
        }
        break;
    case 0x02:
    {
        uint32_t sBits = static_cast<uint32_t>(lo & 0xFFFFFFFF);
        uint32_t tBits = static_cast<uint32_t>((lo >> 32) & 0xFFFFFFFF);
        uint32_t qBits = static_cast<uint32_t>(hi & 0xFFFFFFFF);
        std::memcpy(&m_curS, &sBits, 4);
        std::memcpy(&m_curT, &tBits, 4);
        std::memcpy(&m_curQ, &qBits, 4);
        if (m_curQ == 0.0f)
            m_curQ = 1.0f;
        break;
    }
    case 0x03:
        m_curU = static_cast<uint16_t>(lo & 0x3FFFu);
        m_curV = static_cast<uint16_t>((lo >> 32) & 0x3FFFu);
        break;
    case 0x04:
    {
        uint16_t x = static_cast<uint16_t>(lo & 0xFFFF);
        uint16_t y = static_cast<uint16_t>((lo >> 32) & 0xFFFF);
        ps2xApplyXyBias(x, y, m_prim.type);   // 12.2107
        uint32_t z = static_cast<uint32_t>((hi >> 4) & 0xFFFFFF);
        uint8_t f = static_cast<uint8_t>((hi >> 36) & 0xFF);
        bool adk = ((hi >> 47) & 1) != 0;
        // S12.1511: PS2X_IGNOREADC=1 -- force-clear the ADC mask bit. S12.1510 proved VU1 sets
        // ADC=1 on 45,556 of 45,556 vertices in its own data memory. This arm asks the
        // complementary question end to end: with the mask ignored, does geometry appear?
        if (g_ignoreAdc) adk = false;
        PS2_IF_AGRESSIVE_LOGS({
            const uint32_t debugIndex = s_debugGsPackedVertexCount.fetch_add(1, std::memory_order_relaxed);
            if (debugIndex < 64u)
            {
                RUNTIME_LOG("[gs:packed-xyzf] idx=" << debugIndex
                                                    << " x=" << x
                                                    << " y=" << y
                                                    << " z=0x" << std::hex << z
                                                    << std::dec
                                                    << " fog=" << static_cast<uint32_t>(f)
                                                    << " kick=" << static_cast<uint32_t>(!adk ? 1u : 0u)
                                                    << " prim=" << static_cast<uint32_t>(m_prim.type)
                                                    << std::endl);
            }
        });
        GSVertex &vtx = m_vtxQueue[m_vtxCount % kMaxVerts];
        vtx.x = static_cast<float>(x) / 16.0f;
        vtx.y = static_cast<float>(y) / 16.0f;
        vtx.z = static_cast<float>(z);
        vtx.r = m_curR;
        vtx.g = m_curG;
        vtx.b = m_curB;
        vtx.a = m_curA;
        vtx.q = m_curQ;
        vtx.s = m_curS;
        vtx.t = m_curT;
        vtx.u = m_curU;
        vtx.v = m_curV;
        vtx.fog = f;
        // S12.1574: WHERE DO 1.25M TRANSFORMED PRIMITIVES GO? The rasteriser draws 2,982 triangles
        // in the whole run and then exactly ZERO, while VU1 keeps clipping 1.25M vertices. Count
        // vertices arriving here and how many are ADC-masked, so the loss is LOCATED between the
        // transform and DrawTriangle rather than inferred. Shared counter across both kick sites.
        {
            static const bool s_vc = [] {
                const char *e = std::getenv("PS2X_VTXCENSUS");
                return e != nullptr && e[0] != '0';
            }();
            if (s_vc)
            {
                static unsigned long long s_seen = 0ull, s_masked = 0ull;
                ++s_seen; if (adk) ++s_masked;
                if ((s_seen % 200000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "\n[vtxcensus] verticesAtKick=%llu **adcMasked=%llu (%.1f%%)** kicked=%llu\n",
                        s_seen, s_masked, 100.0 * (double)s_masked / (double)s_seen, s_seen - s_masked);
                    std::fflush(stderr);
                }
            }
        }
        g_vkSite = 1u; vertexKick(!adk);   // §12.1503 site1/2: PACKED XYZF2/XYZ2 with ADC
        break;
    }
    case 0x05:
    {
        uint16_t x = static_cast<uint16_t>(lo & 0xFFFF);
        uint16_t y = static_cast<uint16_t>((lo >> 32) & 0xFFFF);
        ps2xApplyXyBias(x, y, m_prim.type);   // 12.2107
        uint32_t z = static_cast<uint32_t>(hi & 0xFFFFFFFF);
        bool adk = ((hi >> 47) & 1) != 0;
        // S12.1511: PS2X_IGNOREADC=1 -- force-clear the ADC mask bit. S12.1510 proved VU1 sets
        // ADC=1 on 45,556 of 45,556 vertices in its own data memory. This arm asks the
        // complementary question end to end: with the mask ignored, does geometry appear?
        if (g_ignoreAdc) adk = false;
        PS2_IF_AGRESSIVE_LOGS({
            const uint32_t debugIndex = s_debugGsPackedVertexCount.fetch_add(1, std::memory_order_relaxed);
            if (debugIndex < 64u)
            {
                RUNTIME_LOG("[gs:packed-xyz] idx=" << debugIndex
                                                   << " x=" << x
                                                   << " y=" << y
                                                   << " z=0x" << std::hex << z
                                                   << std::dec
                                                   << " kick=" << static_cast<uint32_t>(!adk ? 1u : 0u)
                                                   << " prim=" << static_cast<uint32_t>(m_prim.type)
                                                   << std::endl);
            }
        });
        GSVertex &vtx = m_vtxQueue[m_vtxCount % kMaxVerts];
        vtx.x = static_cast<float>(x) / 16.0f;
        vtx.y = static_cast<float>(y) / 16.0f;
        vtx.z = static_cast<float>(z);
        vtx.r = m_curR;
        vtx.g = m_curG;
        vtx.b = m_curB;
        vtx.a = m_curA;
        vtx.q = m_curQ;
        vtx.s = m_curS;
        vtx.t = m_curT;
        vtx.u = m_curU;
        vtx.v = m_curV;
        vtx.fog = m_curFog;
        g_vkSite = 1u; vertexKick(!adk);   // §12.1503 site1/2: PACKED XYZF2/XYZ2 with ADC
        break;
    }
    case 0x0A:
        m_curFog = static_cast<uint8_t>((hi >> 36) & 0xFF);
        break;
    case 0x0C:
    {
        PS2_IF_AGRESSIVE_LOGS({
            const uint32_t debugIndex = s_debugGsPackedVertexCount.fetch_add(1, std::memory_order_relaxed);
            if (debugIndex < 64u)
            {
                RUNTIME_LOG("[gs:packed-xyzf3] idx=" << debugIndex
                                                     << " x=" << static_cast<uint32_t>(lo & 0xFFFFu)
                                                     << " y=" << static_cast<uint32_t>((lo >> 32) & 0xFFFFu)
                                                     << " kick=0"
                                                     << " prim=" << static_cast<uint32_t>(m_prim.type)
                                                     << std::endl);
            }
        });
        GSVertex &vtx = m_vtxQueue[m_vtxCount % kMaxVerts];
        vtx.x = static_cast<float>(lo & 0xFFFF) / 16.0f;
        vtx.y = static_cast<float>((lo >> 32) & 0xFFFF) / 16.0f;
        vtx.z = static_cast<float>((hi >> 4) & 0xFFFFFF);
        vtx.r = m_curR;
        vtx.g = m_curG;
        vtx.b = m_curB;
        vtx.a = m_curA;
        vtx.q = m_curQ;
        vtx.s = m_curS;
        vtx.t = m_curT;
        vtx.u = m_curU;
        vtx.v = m_curV;
        vtx.fog = static_cast<uint8_t>((hi >> 36) & 0xFF);
        g_vkSite = 3u; vertexKick(false);   // §12.1503 site3/4: XYZ3/XYZF3 NO-DRAW
        break;
    }
    case 0x0D:
    {
        PS2_IF_AGRESSIVE_LOGS({
            const uint32_t debugIndex = s_debugGsPackedVertexCount.fetch_add(1, std::memory_order_relaxed);
            if (debugIndex < 64u)
            {
                RUNTIME_LOG("[gs:packed-xyz3] idx=" << debugIndex
                                                    << " x=" << static_cast<uint32_t>(lo & 0xFFFFu)
                                                    << " y=" << static_cast<uint32_t>((lo >> 32) & 0xFFFFu)
                                                    << " kick=0"
                                                    << " prim=" << static_cast<uint32_t>(m_prim.type)
                                                    << std::endl);
            }
        });
        GSVertex &vtx = m_vtxQueue[m_vtxCount % kMaxVerts];
        vtx.x = static_cast<float>(lo & 0xFFFF) / 16.0f;
        vtx.y = static_cast<float>((lo >> 32) & 0xFFFF) / 16.0f;
        vtx.z = static_cast<float>(hi & 0xFFFFFFFF);
        vtx.r = m_curR;
        vtx.g = m_curG;
        vtx.b = m_curB;
        vtx.a = m_curA;
        vtx.q = m_curQ;
        vtx.s = m_curS;
        vtx.t = m_curT;
        vtx.u = m_curU;
        vtx.v = m_curV;
        vtx.fog = m_curFog;
        g_vkSite = 3u; vertexKick(false);   // §12.1503 site3/4: XYZ3/XYZF3 NO-DRAW
        break;
    }
    case 0x0E:
    {
        uint8_t addr = static_cast<uint8_t>(hi & 0xFF);
        writeRegisterUnlocked(addr, lo);
        break;
    }
    case 0x0F:
        break;
    default:
        writeRegisterUnlocked(regDesc, lo);
        break;
    }
}

void GS::writeRegister(uint8_t regAddr, uint64_t value)
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    writeRegisterUnlocked(regAddr, value);
}

void GS::writeRegisterUnlocked(uint8_t regAddr, uint64_t value)
{
    GsRecorder::get().shadow(regAddr, value);
    if (s_soft && !s_softHost && regAddr < 0x59u) { s_soft->writeReg(regAddr, value); return; }
    const bool interestingReg =
        regAddr == GS_REG_PRIM ||
        regAddr == GS_REG_RGBAQ ||
        regAddr == GS_REG_ST ||
        regAddr == GS_REG_UV ||
        regAddr == GS_REG_XYZ2 ||
        regAddr == GS_REG_XYZ3 ||
        regAddr == GS_REG_XYZF2 ||
        regAddr == GS_REG_XYZF3 ||
        regAddr == GS_REG_TEX0_1 ||
        regAddr == GS_REG_TEX0_2 ||
        regAddr == GS_REG_TEX2_1 ||
        regAddr == GS_REG_TEX2_2 ||
        regAddr == GS_REG_TEXCLUT ||
        regAddr == GS_REG_TEXA ||
        regAddr == GS_REG_XYOFFSET_1 ||
        regAddr == GS_REG_XYOFFSET_2 ||
        regAddr == GS_REG_SCISSOR_1 ||
        regAddr == GS_REG_SCISSOR_2 ||
        regAddr == GS_REG_FRAME_1 ||
        regAddr == GS_REG_FRAME_2 ||
        regAddr == GS_REG_ALPHA_1 ||
        regAddr == GS_REG_ALPHA_2 ||
        regAddr == GS_REG_TEST_1 ||
        regAddr == GS_REG_TEST_2 ||
        regAddr == GS_REG_BITBLTBUF ||
        regAddr == GS_REG_TRXPOS ||
        regAddr == GS_REG_TRXREG ||
        regAddr == GS_REG_TRXDIR;

    PS2_IF_AGRESSIVE_LOGS({
        if (interestingReg)
        {
            const uint32_t debugIndex = s_debugGsRegisterCount.fetch_add(1, std::memory_order_relaxed);
            if (debugIndex < 128u)
            {
                RUNTIME_LOG("[gs:reg] idx=" << debugIndex
                                            << " reg=0x" << std::hex << static_cast<uint32_t>(regAddr)
                                            << " value=0x" << value
                                            << std::dec
                                            << std::endl);
            }
        }
    });

    const bool isCopyRelevantReg =
        regAddr == GS_REG_PRIM ||
        regAddr == GS_REG_TEX0_2 ||
        regAddr == GS_REG_TEX1_2 ||
        regAddr == GS_REG_ALPHA_2 ||
        regAddr == GS_REG_TEST_2 ||
        regAddr == GS_REG_PABE ||
        regAddr == GS_REG_FRAME_2 ||
        regAddr == GS_REG_XYOFFSET_2 ||
        regAddr == GS_REG_SCISSOR_2;
    PS2_IF_AGRESSIVE_LOGS({
        if (isCopyRelevantReg &&
            s_debugCopyRegCount.fetch_add(1u, std::memory_order_relaxed) < 64u)
        {
            RUNTIME_LOG("[gs:copy-reg] reg=0x"
                        << std::hex << static_cast<uint32_t>(regAddr)
                        << " value=0x" << value
                        << std::dec
                        << " primCtxt=" << static_cast<uint32_t>(m_prim.ctxt)
                        << " ctx0fbp=" << m_ctx[0].frame.fbp
                        << " ctx1fbp=" << m_ctx[1].frame.fbp
                        << std::endl);
        }
    });

    switch (regAddr)
    {
    case GS_REG_PRIM:
    {
        m_primRegister = decodePrimRegister(value);
        if (m_prmodecont)
        {
            m_prim = m_primRegister;
        }
        else
        {
            // PRIM always selects the primitive topology. With AC=0, all
            // rendering attributes remain sourced from PRMODE.
            m_prim.type = m_primRegister.type;
        }
        m_vtxCount = 0;
        m_vtxIndex = 0;
        break;
    }
    case GS_REG_RGBAQ:
    {
        m_curR = static_cast<uint8_t>(value & 0xFF);
        m_curG = static_cast<uint8_t>((value >> 8) & 0xFF);
        m_curB = static_cast<uint8_t>((value >> 16) & 0xFF);
        m_curA = static_cast<uint8_t>((value >> 24) & 0xFF);
        // Â§12.1306: Â§12.1305 showed 41 M untextured pixels stamp A=129 into the render target 5984,
        // and that 129 is the VERTEX alpha unmediated. RGBAQ's decode is already verified correct
        // (Â§12.1303), so this asks the only remaining upstream question: does the GUEST write 129,
        // or does 129 appear later? Histogram over the whole run -- not first-N (rule iii).
        {
            static uint64_t s_hist[256] = {};
            static uint64_t s_n = 0ull;
            ++s_hist[m_curA];
            if ((++s_n % 200000ull) == 0ull)
            {
                std::printf("\n[rgbaqA] path=unpacked n=%llu |", (unsigned long long)s_n);
                for (uint32_t v = 0u; v < 256u; ++v)
                    if (s_hist[v])
                        std::printf(" %u:%llu", v, (unsigned long long)s_hist[v]);
            }
        }
        uint32_t qBits = static_cast<uint32_t>((value >> 32) & 0xFFFFFFFF);
        std::memcpy(&m_curQ, &qBits, 4);
        if (m_curQ == 0.0f)
            m_curQ = 1.0f;
        break;
    }
    case GS_REG_ST:
    {
        uint32_t sBits = static_cast<uint32_t>(value & 0xFFFFFFFF);
        uint32_t tBits = static_cast<uint32_t>((value >> 32) & 0xFFFFFFFF);
        std::memcpy(&m_curS, &sBits, 4);
        std::memcpy(&m_curT, &tBits, 4);
        break;
    }
    case GS_REG_UV:
    {
        m_curU = static_cast<uint16_t>(value & 0x3FFFu);
        m_curV = static_cast<uint16_t>((value >> 16) & 0x3FFFu);
        break;
    }
    case GS_REG_XYZF2:
    case GS_REG_XYZF3:
    {
        GSVertex &vtx = m_vtxQueue[m_vtxCount % kMaxVerts];
        vtx.x = static_cast<float>(value & 0xFFFF) / 16.0f;
        vtx.y = static_cast<float>((value >> 16) & 0xFFFF) / 16.0f;
        vtx.z = static_cast<double>((value >> 32) & 0xFFFFFF);
        vtx.fog = static_cast<uint8_t>((value >> 56) & 0xFF);
        vtx.r = m_curR;
        vtx.g = m_curG;
        vtx.b = m_curB;
        vtx.a = m_curA;
        vtx.q = m_curQ;
        vtx.s = m_curS;
        vtx.t = m_curT;
        vtx.u = m_curU;
        vtx.v = m_curV;
        g_vkSite = 5u; vertexKick(regAddr == GS_REG_XYZF2);   // §12.1503 site5: REGLIST/direct XYZF2
        break;
    }
    case GS_REG_XYZ2:
    case GS_REG_XYZ3:
    {
        GSVertex &vtx = m_vtxQueue[m_vtxCount % kMaxVerts];
        vtx.x = static_cast<float>(value & 0xFFFF) / 16.0f;
        vtx.y = static_cast<float>((value >> 16) & 0xFFFF) / 16.0f;
        vtx.z = static_cast<double>((value >> 32) & 0xFFFFFFFF);
        vtx.r = m_curR;
        vtx.g = m_curG;
        vtx.b = m_curB;
        vtx.a = m_curA;
        vtx.q = m_curQ;
        vtx.s = m_curS;
        vtx.t = m_curT;
        vtx.u = m_curU;
        vtx.v = m_curV;
        vtx.fog = m_curFog;
        g_vkSite = 6u; vertexKick(regAddr == GS_REG_XYZ2);   // §12.1503 site6: REGLIST/direct XYZ2
        break;
    }
    case GS_REG_TEX0_1:
    case GS_REG_TEX0_2:
    {
        int ci = (regAddr == GS_REG_TEX0_2) ? 1 : 0;
        auto &t = m_ctx[ci].tex0;
        t.tbp0 = static_cast<uint32_t>(value & 0x3FFF);
        t.tbw = static_cast<uint8_t>((value >> 14) & 0x3F);
        t.psm = static_cast<uint8_t>((value >> 20) & 0x3F);
        t.tw = static_cast<uint8_t>((value >> 26) & 0xF);
        t.th = static_cast<uint8_t>((value >> 30) & 0xF);
        t.tcc = static_cast<uint8_t>((value >> 34) & 0x1);
        t.tfx = static_cast<uint8_t>((value >> 35) & 0x3);
        t.cbp = static_cast<uint32_t>((value >> 37) & 0x3FFF);
        t.cpsm = static_cast<uint8_t>((value >> 51) & 0xF);
        t.csm = static_cast<uint8_t>((value >> 55) & 0x1);
        t.csa = static_cast<uint8_t>((value >> 56) & 0x1F);
        t.cld = static_cast<uint8_t>((value >> 61) & 0x7);
        // S12.1579: request a CLUT reload on any CLD != 0. Hardware CLD semantics:
        //   0 = do not load (use the latched CLUT)   1 = load from CBP
        //   2 = load and copy CBP to CBP0            3 = load and copy CBP to CBP1
        //   4/5 = load only if CBP differs from CBP0/CBP1, then copy
        // Measured on this title: CLD=0 90.6%, CLD=2 9.4% -- i.e. the game latches, then reuses.
        // Treating 4/5 as unconditional loads is conservative: it can only refresh too often.
        if (t.cld != 0u) { extern std::atomic<uint64_t> g_ps2xClutGen;
                           g_ps2xClutGen.fetch_add(1ull, std::memory_order_relaxed); }   // 12.2266
        // S12.1579: DOES THE GAME EVER *LATCH* A PALETTE? The backend comment at
        // gs_cpu_backend.cpp:1901 predicts that a mostly-CLD=0 distribution makes the MISSING
        // CLUT CACHE the live suspect: on hardware CLD=0 means "do not reload, use the latched
        // CLUT", but this runtime has no latch and re-reads live VRAM at CBP on every lookup.
        // The parent measured CLD=0 on 100% of 1.4e9 textured PIXELS -- but pixels only see the
        // TEX0 in force at draw time. The discriminating question is whether a CLD!=0 TEX0 WRITE
        // ever occurs. Count TEX0 writes by CLD here, at the register write itself.
        {
            static const bool s_cc = [] {
                const char *e = std::getenv("PS2X_CLDCENSUS");
                return e != nullptr && e[0] != '0';
            }();
            if (s_cc)
            {
                static unsigned long long s_tex0Writes = 0ull, s_byCld[8] = {};
                static unsigned long long s_cbpSeen = 0ull;
                static uint32_t s_lastCbp = 0xFFFFFFFFu;
                ++s_tex0Writes;
                ++s_byCld[t.cld & 7u];
                if (t.cbp != s_lastCbp) { s_lastCbp = t.cbp; ++s_cbpSeen; }
                if (s_tex0Writes == 1ull || (s_tex0Writes % 20000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[cldcensus] TEX0writes=%llu cbpChanges=%llu | byCLD:",
                                 s_tex0Writes, s_cbpSeen);
                    for (unsigned k = 0u; k < 8u; ++k)
                        if (s_byCld[k]) std::fprintf(stderr, " **%u=%llu**", k, s_byCld[k]);
                    std::fprintf(stderr, "\n");
                    std::fflush(stderr);
                }
            }
        }
        break;
    }
    case GS_REG_CLAMP_1:
    case GS_REG_CLAMP_2:
    {
        int ci = (regAddr == GS_REG_CLAMP_2) ? 1 : 0;
        m_ctx[ci].clamp = value;
        break;
    }
    case GS_REG_FOG:
        m_curFog = static_cast<uint8_t>((value >> 56) & 0xFF);
        break;
    case GS_REG_TEX1_1:
    case GS_REG_TEX1_2:
    {
        int ci = (regAddr == GS_REG_TEX1_2) ? 1 : 0;
        m_ctx[ci].tex1 = value;
        break;
    }
    case GS_REG_TEX2_1:
    case GS_REG_TEX2_2:
    {
        int ci = (regAddr == GS_REG_TEX2_2) ? 1 : 0;
        auto &t = m_ctx[ci].tex0;
        t.psm = static_cast<uint8_t>((value >> 20) & 0x3F);
        t.cbp = static_cast<uint32_t>((value >> 37) & 0x3FFF);
        t.cpsm = static_cast<uint8_t>((value >> 51) & 0xF);
        t.csm = static_cast<uint8_t>((value >> 55) & 0x1);
        t.csa = static_cast<uint8_t>((value >> 56) & 0x1F);
        t.cld = static_cast<uint8_t>((value >> 61) & 0x7);
        // S12.1579: request a CLUT reload on any CLD != 0. Hardware CLD semantics:
        //   0 = do not load (use the latched CLUT)   1 = load from CBP
        //   2 = load and copy CBP to CBP0            3 = load and copy CBP to CBP1
        //   4/5 = load only if CBP differs from CBP0/CBP1, then copy
        // Measured on this title: CLD=0 90.6%, CLD=2 9.4% -- i.e. the game latches, then reuses.
        // Treating 4/5 as unconditional loads is conservative: it can only refresh too often.
        if (t.cld != 0u) { extern std::atomic<uint64_t> g_ps2xClutGen;
                           g_ps2xClutGen.fetch_add(1ull, std::memory_order_relaxed); }   // 12.2266
        // S12.1579: same census for the SECOND TEX0 context, so "context 2 is unused" is measured
        // rather than assumed. Tagged ctx2 to keep the two streams distinguishable.
        {
            static const bool s_cc2 = [] {
                const char *e = std::getenv("PS2X_CLDCENSUS");
                return e != nullptr && e[0] != '0';
            }();
            if (s_cc2)
            {
                static unsigned long long s_w2 = 0ull, s_byCld2[8] = {};
                ++s_w2;
                ++s_byCld2[t.cld & 7u];
                if (s_w2 == 1ull || (s_w2 % 20000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[cldcensus-ctx2] TEX0writes=%llu | byCLD:", s_w2);
                    for (unsigned k = 0u; k < 8u; ++k)
                        if (s_byCld2[k]) std::fprintf(stderr, " **%u=%llu**", k, s_byCld2[k]);
                    std::fprintf(stderr, "\n");
                    std::fflush(stderr);
                }
            }
        }
        break;
    }
    case GS_REG_XYOFFSET_1:
    case GS_REG_XYOFFSET_2:
    {
        int ci = (regAddr == GS_REG_XYOFFSET_2) ? 1 : 0;
        m_ctx[ci].xyoffset.ofx = static_cast<uint16_t>(value & 0xFFFF);
        m_ctx[ci].xyoffset.ofy = static_cast<uint16_t>((value >> 32) & 0xFFFF);
        break;
    }
    case GS_REG_PRMODECONT:
    {
        m_prmodecont = (value & 1) != 0;
        const GSPrimType type = m_primRegister.type;
        m_prim = m_prmodecont ? m_primRegister : m_prmodeRegister;
        m_prim.type = type;
        break;
    }
    case GS_REG_PRMODE:
    {
        m_prmodeRegister = decodePrimRegister(value);
        if (!m_prmodecont)
        {
            const GSPrimType type = m_primRegister.type;
            m_prim = m_prmodeRegister;
            m_prim.type = type;
        }
        break;
    }
    case GS_REG_TEXCLUT:
        m_texclut.cbw = static_cast<uint8_t>(value & 0x3Fu);
        m_texclut.cou = static_cast<uint8_t>((value >> 6) & 0x3Fu);
        m_texclut.cov = static_cast<uint16_t>((value >> 12) & 0x3FFu);
        break;
    case GS_REG_SCISSOR_1:
    case GS_REG_SCISSOR_2:
    {
        int ci = (regAddr == GS_REG_SCISSOR_2) ? 1 : 0;
        m_ctx[ci].scissor.x0 = static_cast<uint16_t>(value & 0x7FF);
        m_ctx[ci].scissor.x1 = static_cast<uint16_t>((value >> 16) & 0x7FF);
        m_ctx[ci].scissor.y0 = static_cast<uint16_t>((value >> 32) & 0x7FF);
        m_ctx[ci].scissor.y1 = static_cast<uint16_t>((value >> 48) & 0x7FF);
        break;
    }
    case GS_REG_ALPHA_1:
    case GS_REG_ALPHA_2:
    {
        int ci = (regAddr == GS_REG_ALPHA_2) ? 1 : 0;
        m_ctx[ci].alpha = value;
        break;
    }
    case GS_REG_TEST_1:
    case GS_REG_TEST_2:
    {
        int ci = (regAddr == GS_REG_TEST_2) ? 1 : 0;
        m_ctx[ci].test = value;
        break;
    }
    case GS_REG_FRAME_1:
    case GS_REG_FRAME_2:
    {
        int ci = (regAddr == GS_REG_FRAME_2) ? 1 : 0;
        m_ctx[ci].frame.fbp = static_cast<uint32_t>(value & 0x1FF);
        m_ctx[ci].frame.fbw = static_cast<uint32_t>((value >> 16) & 0x3F);
        m_ctx[ci].frame.psm = static_cast<uint8_t>((value >> 24) & 0x3F);
        m_ctx[ci].frame.fbmsk = static_cast<uint32_t>((value >> 32) & 0xFFFFFFFF);
        break;
    }
    case GS_REG_ZBUF_1:
    case GS_REG_ZBUF_2:
    {
        int ci = (regAddr == GS_REG_ZBUF_2) ? 1 : 0;
        m_ctx[ci].zbuf.zbp = value & 0x1FF;
        m_ctx[ci].zbuf.psm = ((value >> 24) & 0xF) | 0x30;
        m_ctx[ci].zbuf.zmask = (value >> 32) & 1;
        break;
    }
    case GS_REG_FBA_1:
    case GS_REG_FBA_2:
    {
        int ci = (regAddr == GS_REG_FBA_2) ? 1 : 0;
        // Log of what is written to FBA. The game wants it: FBA is on for nearly everything in a room, so that each of its pixels gets the top bit of alpha = "marked". The glow takes only places
        // that have an alpha, the after-image takes only pixels WITHOUT the bit. So an after-image (fbp=484) that finds nothing is no sign of a value left over from an earlier draw.
        // This is the single write site, so the whole history is seen here. Only changes are logged: the same value again says nothing.
        {
            static const bool s_fw = [] {
                const char *e = std::getenv("PS2X_FBAWRITES");
                const bool v = (e != nullptr && e[0] != '0');
                std::fprintf(stderr, "[fbawrite] REGISTERED on=%d (PS2X_FBAWRITES)%c", v ? 1 : 0, 10);
                std::fflush(stderr);
                return v;
            }();
            if (s_fw)
            {
                static unsigned long long s_n[2] = {}, s_set[2] = {}, s_clr[2] = {};
                static uint64_t s_prev[2] = {0xFFFFFFFFFFFFFFFFull, 0xFFFFFFFFFFFFFFFFull};
                ++s_n[ci];
                const uint64_t oldv = m_ctx[ci].fba;
                if (s_prev[ci] != value)
                {
                    if ((value & 1ull) && !(oldv & 1ull)) ++s_set[ci];
                    if (!(value & 1ull) && (oldv & 1ull)) ++s_clr[ci];
                    std::fprintf(stderr,
                        "[fbawrite] ctx%d  0x%llX -> 0x%llX   (writes ctx0=%llu ctx1=%llu | 0->1 ctx0=%llu ctx1=%llu"
                        " | 1->0 ctx0=%llu ctx1=%llu)%c",
                        ci, (unsigned long long)oldv, (unsigned long long)value,
                        s_n[0], s_n[1], s_set[0], s_set[1], s_clr[0], s_clr[1], 10);
                    std::fflush(stderr);
                    s_prev[ci] = value;
                }
            }
        }
        m_ctx[ci].fba = value;
        break;
    }
    case GS_REG_BITBLTBUF:
    {
        m_bitbltbuf.sbp = static_cast<uint32_t>(value & 0x3FFF);
        m_bitbltbuf.sbw = static_cast<uint8_t>((value >> 16) & 0x3F);
        m_bitbltbuf.spsm = static_cast<uint8_t>((value >> 24) & 0x3F);
        m_bitbltbuf.dbp = static_cast<uint32_t>((value >> 32) & 0x3FFF);
        m_bitbltbuf.dbw = static_cast<uint8_t>((value >> 48) & 0x3F);
        m_bitbltbuf.dpsm = static_cast<uint8_t>((value >> 56) & 0x3F);
        // ===== PLAN 12.1854: WHAT DOES THE GUEST ACTUALLY ASK FOR? =====
        // 12.1853 measured ONE VIF1 transfer of 1,157,808 bytes = exactly 40 x 0x7110 tiles, and
        // all 40 land on dbp=14560 with dsay=0 and only dsax cycling 0/16/32/48 -- i.e. the same
        // 64x448 destination overwritten ten times inside a single transfer. Legitimate texture
        // streaming would advance dsay or dbp between tiles. So either the guest really asks for
        // this, or the port is DROPPING the BITBLTBUF updates that should redirect each tile.
        // This logs what the guest writes, at the register, before any transfer machinery sees it.
        {
            static std::atomic<uint32_t> s_bbN{0u};
            const uint32_t bn = s_bbN.fetch_add(1u, std::memory_order_relaxed) + 1u;
            if (bn <= 48u)
                std::fprintf(stderr,
                             "%c[bltbuf] #%u dbp=%u dbw=%u dpsm=%u | sbp=%u sbw=%u spsm=%u", 10,
                             bn, (unsigned)m_bitbltbuf.dbp, (unsigned)m_bitbltbuf.dbw,
                             (unsigned)m_bitbltbuf.dpsm, (unsigned)m_bitbltbuf.sbp,
                             (unsigned)m_bitbltbuf.sbw, (unsigned)m_bitbltbuf.spsm);
        }
        break;
    }
    case GS_REG_TRXPOS:
    {
        m_trxpos.ssax = static_cast<uint16_t>(value & 0x7FF);
        m_trxpos.ssay = static_cast<uint16_t>((value >> 16) & 0x7FF);
        m_trxpos.dsax = static_cast<uint16_t>((value >> 32) & 0x7FF);
        m_trxpos.dsay = static_cast<uint16_t>((value >> 48) & 0x7FF);
        m_trxpos.dir = static_cast<uint8_t>((value >> 59) & 0x3);
        break;
    }
    case GS_REG_TRXREG:
    {
        m_trxreg.rrw = static_cast<uint16_t>(value & 0xFFF);
        m_trxreg.rrh = static_cast<uint16_t>((value >> 32) & 0xFFF);
        break;
    }
    case GS_REG_TRXDIR:
    {
        m_trxdir = static_cast<uint32_t>(value & 0x3);

        if (m_backend)
        {
            GSTransferCommand command{};
            command.bitbltbuf = m_bitbltbuf;
            command.trxpos = m_trxpos;
            command.trxreg = m_trxreg;
            command.direction = m_trxdir;
            m_backend->BeginTransfer(command);
        }
        recordTransferDebugEventUnlocked();
        break;
    }
    case GS_REG_HWREG:
    {
        uint8_t buf[8];
        std::memcpy(buf, &value, 8);
        g_ps2GifRoute = "buf8";
        processImageData(buf, 8);
        break;
    }
    case GS_REG_PABE:
        m_pabe = (value & 1u) != 0u;
        break;
    case GS_REG_FOGCOL:
        m_fogR = static_cast<uint8_t>(value & 0xFFu);
        m_fogG = static_cast<uint8_t>((value >> 8) & 0xFFu);
        m_fogB = static_cast<uint8_t>((value >> 16) & 0xFFu);
        break;
    case GS_REG_TEXFLUSH:
        if (m_backend)
            m_backend->TextureFlush();
        break;
    case GS_REG_SCANMSK:
        m_scanmsk = value;
        break;
    case GS_REG_DIMX:
        m_dimx = value;
        break;
    case GS_REG_DTHE:
        m_dthe = value;
        break;
    case GS_REG_COLCLAMP:
        m_colclamp = value;
        // S12.1601: COLCLAMP is decoded here, copied to batch.state.colclamp, and then NEVER READ
        // by the rasteriser (grep colclamp gs_cpu_backend.cpp -> 0 hits). CLAMP=0 means MASK: keep
        // the low 8 bits and WRAP, which darkens an overflowing sum; the port always clamps bright.
        // The scene receives ~4.85 full-target coverages per frame of the pure-additive equation
        // 0x48 (Cd + Cs*As/128), which has no fixed point below 255 -- so clamp-vs-wrap decides
        // whether those passes blow out to white or fold back dark.
        //
        // S12.2062 -- THE ABOVE CONCERN IS RESOLVED AND THIS COMMENT'S PREMISE WAS FALSE.
        // (1) "m_colclamp is initialised to 0 (MASK) at construction" is WRONG. The header default
        //     (gs_frontend.h:204) IS 0, but GS::GS() calls reset() (:119-122) and reset() sets
        //     m_colclamp = s_forceMask ? 0 : 1 (:176). It is 1 (SATURATE) from construction unless
        //     PS2X_FORCEMASK is set.
        // (2) "Nothing has ever measured what the game WRITES here" -- it has now. The game writes
        //     CLAMP=1 on 2000/2000 register writes, and 0 of 1.3 BILLION blended fragments are in
        //     MASK mode (0 of 462M additive). Measured twice, independently.
        // (3) Therefore PS2X_COLCLAMPFIX=1 is a guaranteed NO-OP: doMask is false by construction.
        //     Only PS2X_FORCEMASK can exercise the MASK arm at all.
        // ==> COLCLAMP being unread by the rasteriser is a REAL defect but is INERT for this title.
        //
        // SEPARATE SMELL, worth its own investigation: of the 2000 writes to this register, only
        // TWO carry a legal 1-bit value. The rest are payloads like 0x014B0120008C00A7 --
        // vertex-looking data landing on register 0x46. Their bit 0 happens to be 1, so the outcome
        // is unaffected, but ~1998 junk writes to a 1-bit register suggests a GIF A+D decode issue.
        {
            static const bool s_cc = [] {
                const char *e = std::getenv("PS2X_COLCLAMP");
                return e != nullptr && e[0] != '0';
            }();
            if (s_cc)
            {
                static unsigned long long s_n = 0ull, s_zero = 0ull, s_one = 0ull;
                ++s_n;
                if ((value & 1ull) == 0ull) ++s_zero; else ++s_one;
                if (s_n <= 8ull || (s_n % 2000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "\n[colclamp] writes=%llu **CLAMP=0(MASK)=%llu  CLAMP=1=%llu** raw=0x%016llX\n",
                        s_n, s_zero, s_one, (unsigned long long)value);
                    std::fflush(stderr);
                }
            }
        }
        break;
    case GS_REG_MIPTBP1_1:
    case GS_REG_MIPTBP1_2:
    {
        const int ci = (regAddr == GS_REG_MIPTBP1_2) ? 1 : 0;
        m_ctx[ci].miptbp1 = value;
        break;
    }
    case GS_REG_MIPTBP2_1:
    case GS_REG_MIPTBP2_2:
    {
        const int ci = (regAddr == GS_REG_MIPTBP2_2) ? 1 : 0;
        m_ctx[ci].miptbp2 = value;
        break;
    }
    case GS_REG_TEXA:
    {
        m_texa.ta0 = static_cast<uint8_t>(value & 0xFFu);
        m_texa.aem = ((value >> 15) & 0x1u) != 0u;
        m_texa.ta1 = static_cast<uint8_t>((value >> 32) & 0xFFu);
        PS2_IF_AGRESSIVE_LOGS({
            const uint32_t texaIndex = s_debugTexaWriteCount.fetch_add(1u, std::memory_order_relaxed);
            if (texaIndex < 24u)
            {
                RUNTIME_LOG("[gs:texa] idx=" << texaIndex
                                             << " value=0x" << std::hex << value
                                             << " ta0=0x" << ((value >> 0) & 0xFFu)
                                             << " aem=" << ((value >> 15) & 0x1u)
                                             << " ta1=0x" << ((value >> 32) & 0xFFu)
                                             << std::dec
                                             << std::endl);
            }
        });
        break;
    }
    case GS_REG_SIGNAL:
    {
        if (m_privRegs)
        {
            uint32_t id = static_cast<uint32_t>(value & 0xFFFFFFFF);
            uint32_t mask = static_cast<uint32_t>(value >> 32);
            uint32_t lo = static_cast<uint32_t>(m_privRegs->siglblid & 0xFFFFFFFF);
            lo = (lo & ~mask) | (id & mask);
            m_privRegs->siglblid = (m_privRegs->siglblid & 0xFFFFFFFF00000000ULL) | lo;
            m_privRegs->csr.fetch_or(0x1);
        }
        break;
    }
    case GS_REG_FINISH:
    {
        if (m_backend)
        {
            m_backend->Flush();
            m_backend->Sync(GSSyncReason::Finish);
        }
        if (m_privRegs)
            m_privRegs->csr.fetch_or(0x2);
        break;
    }
    case GS_REG_LABEL:
    {
        if (m_privRegs)
        {
            uint32_t id = static_cast<uint32_t>(value & 0xFFFFFFFF);
            uint32_t mask = static_cast<uint32_t>(value >> 32);
            uint32_t hi = static_cast<uint32_t>(m_privRegs->siglblid >> 32);
            hi = (hi & ~mask) | (id & mask);
            m_privRegs->siglblid = (static_cast<uint64_t>(hi) << 32) | (m_privRegs->siglblid & 0xFFFFFFFF);
        }
        break;
    }
    case 0x59:
        if (m_privRegs)
            m_privRegs->dispfb1 = value;
        break;
    case 0x5a:
        if (m_privRegs)
            m_privRegs->display1 = value;
        break;
    case 0x5b:
        if (m_privRegs)
        {
            // Â§12.1167: the OTHER DISPFB route -- a GIF register write rather than an MMIO store.
            // Watched here too so "the guest never asks for fbp=187" can be asserted from BOTH
            // paths instead of from one and an assumption about the other.
            static const bool s_df = [] {
                const char *e = std::getenv("PS2X_DISPFBWATCH");
                return e != nullptr && e[0] != '0';
            }();
            if (s_df && value != m_privRegs->dispfb2)
                std::fprintf(stderr,
                             "[dispfb] GIF-REG DISPFB2 val=0x%llX fbp=%u fbw=%u psm=%u\n",
                             (unsigned long long)value, (unsigned)(value & 0x1FFull),
                             (unsigned)((value >> 9) & 0x3Full), (unsigned)((value >> 15) & 0x1Full));
            m_privRegs->dispfb2 = value;
        }
        break;
    case 0x5c:
        if (m_privRegs)
            m_privRegs->display2 = value;
        break;
    case 0x5f:
        if (m_privRegs)
            m_privRegs->bgcolor = value;
        break;
    default:
        break;
    }

    recordRegisterDebugEventUnlocked(regAddr, value);
}

// §12.1498: the GIF path in effect when the CURRENT primitive's FIRST vertex was decoded.
// §12.1497 showed `[tristrip] path=` was sampled inside Submit(), i.e. at FLUSH time -- one
// pipeline stage too late, so a batch could be labelled with whichever packet happened to be
// draining when it completed. Stamp at creation instead (rule cmxxviii). Read via `extern`
// in gs_cpu_backend.cpp's [tristrip] probe; no header change, no arbiter change.
std::atomic<uint32_t> g_gifPathAtVertex0{0xFFu};

void GS::vertexKick(bool drawing)
{
    if (m_vtxCount == 0u)
    {
        extern std::atomic<uint32_t> g_gifCurrentPath;   // §12.1487
        g_gifPathAtVertex0.store(g_gifCurrentPath.load(std::memory_order_relaxed),
                                 std::memory_order_relaxed);
    }
    ++m_vtxCount;
    ++m_vtxIndex;

    PS2_IF_AGRESSIVE_LOGS({
        const uint32_t debugIndex = s_debugGsVertexKickCount.fetch_add(1, std::memory_order_relaxed);
        if (debugIndex < 96u)
        {
            RUNTIME_LOG("[gs:kick] idx=" << debugIndex
                                         << " drawing=" << static_cast<uint32_t>(drawing ? 1u : 0u)
                                         << " prim=" << static_cast<uint32_t>(m_prim.type)
                                         << " vtxCount=" << m_vtxCount
                                         << std::endl);
        }
    });

    int needed = 0;
    switch (m_prim.type)
    {
    case GS_PRIM_POINT:
        needed = 1;
        break;
    case GS_PRIM_LINE:
        needed = 2;
        break;
    case GS_PRIM_LINESTRIP:
        needed = 2;
        break;
    case GS_PRIM_TRIANGLE:
        needed = 3;
        break;
    case GS_PRIM_TRISTRIP:
        needed = 3;
        break;
    case GS_PRIM_TRIFAN:
        needed = 3;
        break;
    case GS_PRIM_SPRITE:
        needed = 2;
        break;
    default:
        return;
    }

    // §12.1500: WHERE DO THE 73,041 PRIM=4 TAGS GO?
    // §12.1499 (complete run): PATH1 emits 73,041 PRIM=4 tags and only 2,420 triangles reach
    // Submit() -- ~3 % yield -- and there is exactly ONE Submit() call site, a few lines below.
    // The guard immediately following is the most likely sink: a primitive whose REGS walk never
    // accumulates `needed` vertices silently produces nothing. Count both sides.
    // Gated by PS2X_VTXKICK (default OFF -- hot path; §12.1441 cost 2.2x to ungated probes).
    {
        static const bool s_vk = []() {
            const char *e = std::getenv("PS2X_VTXKICK");
            return e != nullptr && e[0] != '\0' && e[0] != '0';
        }();
        if (s_vk)
        {
            // §12.1502: SPLIT BY PRIMITIVE TYPE, so consecutive blocks can be DIFFERENCED across
            // the freeze instead of divided (rule cmxxxii -- three denominators, three wrong loss
            // figures). The question is "did prim-4 vertex kicks stop?", which is a difference.
            static std::atomic<uint64_t> s_enter[8], s_short[8], s_emit[8];
            // §12.1503: and WHICH CALL SITE supplied each eligible-but-unemitted prim4 kick.
            static std::atomic<uint64_t> s_site[8];
            const uint32_t pt = static_cast<uint32_t>(m_prim.type) & 7u;
            static std::atomic<uint64_t> s_tot{0ull};
            const uint64_t en = s_tot.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            s_enter[pt].fetch_add(1ull, std::memory_order_relaxed);
            if (m_vtxCount < needed) s_short[pt].fetch_add(1ull, std::memory_order_relaxed);
            else if (drawing && m_backend) s_emit[pt].fetch_add(1ull, std::memory_order_relaxed);

            // eligible (enough vertices) but NOT drawn -- record where it came from.

            if (m_vtxCount >= needed && !drawing) s_site[g_vkSite & 7u].fetch_add(1ull, std::memory_order_relaxed);
            if ((en % 50000ull) == 0ull)
            {
                std::fprintf(stderr, "\n[vtxkick] tot=%llu |", (unsigned long long)en);
                // 3=TRI 4=TRISTRIP 5=TRIFAN 6=SPRITE -- print all, name the ones that matter.
                for (uint32_t t = 0u; t < 8u; ++t)
                    if (s_enter[t].load(std::memory_order_relaxed))
                        std::fprintf(stderr, " %sprim%u[enter=%llu short=%llu **emit=%llu**]",
                                     (t == 4u) ? "**" : "", t,
                                     (unsigned long long)s_enter[t].load(std::memory_order_relaxed),
                                     (unsigned long long)s_short[t].load(std::memory_order_relaxed),
                                     (unsigned long long)s_emit[t].load(std::memory_order_relaxed));
                std::fprintf(stderr, " | notDrawnBySite:");

                for (uint32_t s = 0u; s < 8u; ++s)

                    if (s_site[s].load(std::memory_order_relaxed))

                        std::fprintf(stderr, " site%u=%llu", s, (unsigned long long)s_site[s].load(std::memory_order_relaxed));

                std::fprintf(stderr, "\\n");
                std::fflush(stderr);
            }
        }
    }
    if (m_vtxCount < needed)
        return;

    if (drawing && m_backend)
    {
        GSPrimitiveBatch batch = buildDrawBatch(needed);
        updatePreferredDisplaySourceForDraw(batch);
        m_backend->Submit(batch);
        recordDrawDebugEventUnlocked(needed);
    }

    switch (m_prim.type)
    {
    case GS_PRIM_LINE:
    case GS_PRIM_TRIANGLE:
    case GS_PRIM_SPRITE:
    case GS_PRIM_POINT:
        m_vtxCount = 0;
        break;
    case GS_PRIM_LINESTRIP:
        m_vtxQueue[0] = m_vtxQueue[1];
        m_vtxCount = 1;
        break;
    case GS_PRIM_TRISTRIP:
        m_vtxQueue[0] = m_vtxQueue[1];
        m_vtxQueue[1] = m_vtxQueue[2];
        m_vtxCount = 2;
        break;
    case GS_PRIM_TRIFAN:
        m_vtxQueue[1] = m_vtxQueue[2];
        m_vtxCount = 2;
        break;
    default:
        m_vtxCount = 0;
        break;
    }
}

void GS::processImageData(const uint8_t *data, uint32_t sizeBytes)
{
    if (s_soft)                                                 // as an IMAGE tag, the data is whole quadwords
    {
        for (uint32_t at = 0; at + 8u <= sizeBytes; at += 8u) { uint64_t v; std::memcpy(&v, data + at, 8); s_soft->writeReg(0x54u, v); }
        return;
    }
    if (m_backend)
        m_backend->UploadImage(data, sizeBytes);
}


bool GS::clearFramebufferContext(uint32_t contextIndex, uint32_t rgba)
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    if (s_soft) { s_soft->clear(contextIndex != 0u ? 1 : 0, rgba); return true; }
    return m_backend && m_backend->ClearFramebuffer(m_ctx[(contextIndex != 0u) ? 1 : 0], rgba);
}

bool GS::clearActiveFramebuffer(uint32_t rgba)
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    return m_backend && m_backend->ClearFramebuffer(activeContext(), rgba);
}

uint32_t GS::consumeLocalToHostBytes(uint8_t *dst, uint32_t maxBytes)
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    if (s_soft) return s_soft->sync().readTransfer(dst, maxBytes);
    return m_backend ? m_backend->ConsumeLocalToHostBytes(dst, maxBytes) : 0u;
}

void GS::setRasterBackend(std::unique_ptr<GSRasterBackend> backend)
{
    ps2x::gfxWait();
    if (!backend)
        backend = std::make_unique<GSCpuBackend>();

    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    std::lock_guard<std::mutex> backendLock(m_backendLifetimeMutex);
    if (m_backend)
    {
        m_backend->Flush();
        m_backend->Sync(GSSyncReason::Reset);

        // The external 4 MiB GS allocation is the backend hand-off format.
        // This keeps hot backend replacement deterministic even when a future
        // GPU backend keeps a private/mirrored local-memory representation.
        if (m_localMemoryStorage && m_localMemorySize != 0u)
        {
            std::vector<uint8_t> localMemory;
            m_backend->SnapshotVram(localMemory);
            const size_t bytes = std::min<size_t>(localMemory.size(), m_localMemorySize);
            if (bytes != 0u)
                std::memcpy(m_localMemoryStorage, localMemory.data(), bytes);
        }
    }

    m_backend = std::move(backend);
    m_backend->Initialize(m_localMemoryStorage, m_localMemorySize);
}

uint32_t GS::ReadVram(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    return m_backend ? m_backend->ReadVram(psm, base, bw, x, y) : 0u;
}

void GS::WriteVram(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t value)
{
    ps2x::gfxWait();
    std::lock_guard<std::recursive_mutex> lock(m_stateMutex);
    if (m_backend)
        m_backend->WriteVram(psm, base, bw, x, y, value);
}

GSPrimitiveBatch GS::buildDrawBatch(int vertexCount) const
{
    GSPrimitiveBatch batch{};
    batch.vertexCount = static_cast<uint8_t>(std::min(vertexCount, 3));
    for (int i = 0; i < batch.vertexCount; ++i)
        batch.vertices[static_cast<size_t>(i)] = m_vtxQueue[i];
    batch.state.context = m_ctx[m_prim.ctxt ? 1 : 0];
    batch.state.prim = m_prim;
    // 12.2175: both contexts' FBA, so the backend can see whether the two differ and whether the
    // selected one is the one the guest programmed.
    batch.state.fbaCtx0 = static_cast<uint8_t>(m_ctx[0].fba & 0x1ull);
    batch.state.fbaCtx1 = static_cast<uint8_t>(m_ctx[1].fba & 0x1ull);
    batch.state.texa = m_texa;
    batch.state.texclut = m_texclut;
    batch.state.pabe = m_pabe;
    batch.state.scanmsk = m_scanmsk;
    batch.state.dimx = m_dimx;
    batch.state.dthe = m_dthe;
    batch.state.colclamp = m_colclamp;
    batch.state.fogR = m_fogR;
    batch.state.fogG = m_fogG;
    batch.state.fogB = m_fogB;
    batch.state.textureWidth = static_cast<uint16_t>(1u << std::min<uint32_t>(batch.state.context.tex0.tw, 10u));
    batch.state.textureHeight = static_cast<uint16_t>(1u << std::min<uint32_t>(batch.state.context.tex0.th, 10u));
    const uint64_t tex1 = batch.state.context.tex1;
    const uint8_t mmag = static_cast<uint8_t>((tex1 >> 5u) & 0x1u);
    const uint8_t mmin = static_cast<uint8_t>((tex1 >> 6u) & 0x7u);
    // S12.1596: this ORs MMAG with MMIN into one flag. Hardware selects MMAG when MAGNIFYING and
    // MMIN when minifying, so a game asking for NEAREST magnification and LINEAR minification gets
    // bilinear EVERYWHERE here. S12.1594 measured 0.3132 texels/pixel -- this scene is magnifying
    // almost everywhere -- so the wrong branch is being taken on nearly every triangle, smoothing
    // a texture the game wanted point-sampled. PS2X_MAGFILT=1 selects MMAG only, which is the
    // correct choice under magnification and is the cheapest possible test of the effect.
    static const bool s_magFilt = [] {
        const char *e = std::getenv("PS2X_MAGFILT");
        return e != nullptr && e[0] != '0';
    }();
    batch.state.linearFilter = s_magFilt ? (mmag != 0u)
                                         : (mmag != 0u || mmin == 1u || (mmin & 0x4u) != 0u);
    batch.state.texMmag = static_cast<uint8_t>(mmag & 1u);    // 12.2342: raw, for the census
    batch.state.texMmin = static_cast<uint8_t>(mmin & 7u);
    return batch;
}

void GS::updatePreferredDisplaySourceForDraw(const GSPrimitiveBatch &batch)
{
    const GSDrawState &state = batch.state;
    const GSContext &ctx = state.context;
    if (m_hasPreferredDisplaySource && ctx.frame.fbp == m_preferredDisplayDestFbp)
        m_hasPreferredDisplaySource = false;
    if (state.prim.type != GS_PRIM_SPRITE || batch.vertexCount < 2u)
        return;

    const GSVertex &v0 = batch.vertices[0];
    const GSVertex &v1 = batch.vertices[1];
    int x0 = static_cast<int>(v0.x) - (ctx.xyoffset.ofx >> 4);
    int y0 = static_cast<int>(v0.y) - (ctx.xyoffset.ofy >> 4);
    int x1 = static_cast<int>(v1.x) - (ctx.xyoffset.ofx >> 4);
    int y1 = static_cast<int>(v1.y) - (ctx.xyoffset.ofy >> 4);
    if (x0 > x1) std::swap(x0, x1);
    if (y0 > y1) std::swap(y0, y1);
    const int xEnd = x0 + std::max(1, x1 - x0) - 1;
    const int yEnd = y0 + std::max(1, y1 - y0) - 1;
    const uint8_t alphaMode = static_cast<uint8_t>(ctx.alpha & 0xFFu);
    const uint8_t alphaFix = static_cast<uint8_t>((ctx.alpha >> 32u) & 0xFFu);
    const bool displayCopy = state.prim.tme && state.prim.abe && state.prim.fst && state.prim.ctxt &&
                             ctx.frame.fbp != ctx.tex0.tbp0 && alphaMode == 0x64u &&
                             (alphaFix == 0x60u || alphaFix == 0x80u) &&
                             x0 <= 0 && y0 <= 0 && xEnd >= 639 && yEnd >= 447;
    if (displayCopy)
    {
        m_preferredDisplaySourceFrame = {ctx.tex0.tbp0, ctx.tex0.tbw, ctx.tex0.psm, 0u};
        m_preferredDisplayDestFbp = ctx.frame.fbp;
        m_hasPreferredDisplaySource = true;
    }
}

void saveStateGs(SaveIo &io)
{
    ps2x::gfxWait();
    bool soft = s_soft != nullptr, had = soft; io.pod(had);
    if (had != soft) throw std::runtime_error("save state was made with another renderer (PS2X_GSBACKEND)");
    if (soft) { s_soft->sync().state([&](void *p, size_t n) { io.block(p, n); }); s_soft->restart(); }
}
