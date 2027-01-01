#if defined(_WIN32)
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include "runtime/ps2_selftime.h"
#include <windows.h>
#include <psapi.h>
#endif
// 12.2271: the GSBand pool needs these unconditionally -- they were inside the _WIN32
// block, so INT_MIN/INT_MAX, condition_variable and getenv/atoi had no guaranteed
// declaration off Windows.
#include <mutex>
#include <vector>
#include <condition_variable>
#include <functional>
#include <cstdlib>
#include <climits>
#include <thread>
#include "runtime/gs/gs_cpu_backend.h"
#include <atomic>
#include <cstdio>

// PLAN 12.1718 colour/depth fill census (see the raster path below).
std::atomic<unsigned long long> g_gsColorWrites{0ull};
std::atomic<unsigned long long> g_gsDepthWrites{0ull};
#include "runtime/gs/ps2_gs_common.h"
#include "runtime/gs/ps2_gs_psmct16.h"
#include "runtime/gs/ps2_gs_psmct32.h"
#include "runtime/gs/ps2_gs_psmt4.h"
#include "runtime/gs/ps2_gs_psmt8.h"
#include "runtime/gs/ps2_gs_memory.h"
// 12.2533: GlSpriteEligibility -- sizing Phase 3 needs the GPU kernel's own refusal filter,
// not a by-primitive-type proxy. Header is self-contained (cstdint + gs_types.h).
#include "runtime/gs/gs_gpu_backend.h"
#include "ps2_log.h"
#include <atomic>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iostream>

// PLAN 12.1811: late-raster handshake. This TU does not include ps2_runtime.h, so declare the
// two flags directly. Defined in src/lib/ps2_runtime.cpp; g_ps2FieldEntered is raised by the
// bank-swap detector in radiata_overrides.cpp when the field bank (variant 3) is registered.
#include <atomic>

// ===== 12.2726: FP CONTRACTION TESTED HERE AND EXONERATED =====
// This file compiles with /fp:fast, which permits MSVC to reassociate and contract a*b+c*d into
// an FMA, while GLSL `precise` forbids both -- an obvious candidate for the 13-byte STQ mismatch.
// Wrapping the rasteriser in `#pragma float_control(precise, on, push)` changed the four arms by
// **exactly nothing**: 13/19/13/17 diverging bytes before and after. Contraction is not the cause,
// and the pragma is not kept because it can only cost speed on the 122 ns/px path.

// 12.2699: the VRAM transfer census lives in gs_hybrid_backend.cpp (ps2x::gs).
namespace ps2x { namespace gs { void ps2xDumpVramTime(unsigned long long); } }

// 12.1843: hoisted -- the [magfill] probe at ~1775 uses these, well above their old
// declaration site at ~4049.
extern thread_local const char *g_ps2GifRoute;
// ===== PLAN 12.1875: THESE ARE thread_local AND ARE nullptr ON ANY THREAD THAT NEVER SET THEM.
// Nineteen consecutive runs this session died with APPCRASH 0xc0000005 at ucrtbase.dll+0x19615 --
// printf("%s", nullptr) is an access violation in the MSVC CRT, and g_ps2GifRoute[0] dereferences
// null outright. Every crash had the identical fault offset, i.e. one deterministic site.
static inline const char *ps2SafeTag(const char *p) { return p != nullptr ? p : "(null)"; }
extern thread_local const char *g_ps2PktSrc;
extern uint32_t g_ps2PktSrcPhysCur;
// 12.1846: the arbiter publishes the GIF PATH for the duration of each packet
// (ps2_gif_arbiter.cpp, g_gifCurrentPath). It also stable_sorts the queue BY PATH before
// draining, so packets the guest issued in one order can be processed in another. If the
// magenta fill and the real texture ride different paths, that sort reorders them.
extern std::atomic<uint32_t> g_gifCurrentPath;
extern thread_local const char *g_ps2UpEntry;
extern std::atomic<bool> g_ps2LateRaster;
extern std::atomic<bool> g_ps2FieldEntered;

// S12.1574: file-scope so both DrawTriangle and the present dump see the same symbol.
// S12.1619: how many present-dumps have completed. The [draworder] probe waits on this so
// it captures the TITLE SCREEN rather than the first 400 draws of a cold boot -- the same
// early-window trap that made [rastdump] lie for three sections (S12.1618).
std::atomic<uint32_t> g_ps2xPresents{0u};
// 12.2342a: presents actually completed. g_ps2xPresents above counts DUMPED frames only.
unsigned long long g_ps2xTriangles = 0ull;
// S12.1580: maybeDumpPresent() is a free function in an anonymous namespace, so it has
// no `this` and cannot reach m_vram. Publish the pointer at Initialize time.
uint8_t *g_ps2xVram = nullptr;
// S12.1579: THE MISSING CLUT LATCH. Measured: 100% of textured pixels are PSMT8/PSMT4 (indexed,
// so every texel goes through a palette) and TEX0 writes split **CLD=0 90.6% / CLD=2 9.4%**.
// On hardware CLD=2 means "load the CLUT from CBP and latch it"; CLD=0 means "do NOT reload, use
// the latched CLUT". This backend had no latch (`// TODO: clut cache`) and re-read LIVE VRAM at
// CBP on every lookup, so once the game reused that staging VRAM every paletted texel resolved
// through whatever happened to be there. Set by gs_frontend.cpp on any TEX0 write with CLD != 0.
// 12.2266: a GENERATION COUNTER, not a flag. The palette cache is now thread_local (one per band
// worker), and a shared bool would be CONSUMED by whichever worker cleared it first -- every other
// worker would then miss the reload and keep rasterising the SAME primitive with a stale palette.
// A monotonically increasing counter is observed independently by every thread.
std::atomic<uint64_t> g_ps2xClutGen{0ull};
unsigned long long g_ps2xTrisTextured = 0ull;
unsigned long long g_ps2xTrisLinear = 0ull;

using namespace GSInternal;

// Ã‚Â§12.1194: shared ordering state for the upload-vs-fetch sequence test. Lives in GSInternal so
// both the UploadImage site and the texel-fetch site stamp the SAME monotonic counter -- comparing
// two independent counters would prove nothing about order.
namespace GSInternal
{
    std::atomic<uint64_t> g_gsSeq{1ull};

    // Â§12.1316: THE GEOMETRY BUDGET. Declared here because Submit() precedes the other GSInternal
    // block. Non-atomic: Â§12.1281 established one thread does all of this, and Â§12.1284 measured
    // what atomics cost on a hot path (4 %, and this one is far hotter per unit of information).
    uint64_t g_primsSubmitted = 0ull;
    uint64_t g_primsByType[8] = {};
    // 12.2379: pixels per primitive type. 12.2378 measured 97.4% of PRIMITIVES are sprites and
    // said out loud that this does not imply 97.4% of PIXELS -- a sprite and a tristrip do not
    // cover comparable area. This is the column that was missing. Atomic because band workers
    // reach WritePixel concurrently; relaxed load/store, never fetch_add, per 12.2327.
    std::atomic<uint64_t> g_pixByType[8] = {};
    // ===== PLAN 12.2533: HOW MANY PIXELS COULD THE GPU ACTUALLY TAKE TODAY? =====
    // [primcfg] splits pixels by PRIMITIVE TYPE, and its own comment says it exists so
    // "SubmitBatch has to know which primitive shape to implement first". But type is not
    // eligibility: GlSpriteEligibility refuses sprites for PABE, COLCLAMP=0, unsupported texture
    // /frame/depth PSMs, REGION wrap, non-CSM1 CLUTs and frame/depth aliasing. The number that
    // sizes Phase 3 is the pixel share of ACCEPTED sprites, and nothing measures it.
    // Weighted by PIXELS, not primitives, because a full-screen sprite and a 4x4 one are one
    // count each and are not one unit of work each (rule mCCcxxvii).
    std::atomic<uint64_t> g_pixByElig[16] = {};
    std::atomic<uint64_t> g_primByElig[16] = {};
    const char *const kPrimName[8] = {"point", "line", "linestrip", "tri",
                                      "tristrip", "trifan", "sprite", "inv"};

    struct PageOrder
    {
        uint32_t bp = 0u;
        uint64_t firstUpload = 0ull;
        uint64_t firstFetch = 0ull;
        uint64_t lastFetch = 0ull;
        uint64_t fetches = 0ull;
        uint64_t fetchesAfterUpload = 0ull;
        uint64_t uploads = 0ull;
    };

    static std::mutex g_orderMtx;
    static PageOrder g_order[32];
    static uint32_t g_orderCount = 0u;

    PageOrder &orderSlot(uint32_t bp)
    {
        std::lock_guard<std::mutex> lk(g_orderMtx);
        for (uint32_t i = 0u; i < g_orderCount; ++i)
            if (g_order[i].bp == bp) return g_order[i];
        if (g_orderCount < 32u)
        {
            g_order[g_orderCount].bp = bp;
            return g_order[g_orderCount++];
        }
        return g_order[31];   // overflow bucket -- reported as bp of the last slot
    }

    void dumpPageOrder()
    {
        std::lock_guard<std::mutex> lk(g_orderMtx);
        std::fprintf(stderr, "\n[order] page: firstUpload / firstFetch / lastFetch / fetches / fetchesAFTERupload\n");
        for (uint32_t i = 0u; i < g_orderCount; ++i)
        {
            const PageOrder &o = g_order[i];
            std::fprintf(stderr,
                         "    bp=%-6u up1=%-12llu f1=%-12llu fN=%-12llu fetches=%-12llu afterUp=%-12llu %s\n",
                         o.bp, (unsigned long long)o.firstUpload, (unsigned long long)o.firstFetch,
                         (unsigned long long)o.lastFetch, (unsigned long long)o.fetches,
                         (unsigned long long)o.fetchesAfterUpload,
                         (o.firstUpload == 0ull) ? "<< NEVER UPLOADED"
                             : (o.fetchesAfterUpload == 0ull ? "<< ALL FETCHES PRECEDE THE UPLOAD" : ""));
        }
    }
}

namespace
{
    // 12.2138: MISNAMED, NOT BUGGY. A critic flagged this as "does not take an absolute value
    // despite its name". It must not: the result feeds 1.0f/q for the perspective divide, which has
    // to preserve sign. The |q| test is only a divide-by-zero guard. Renaming it would touch three
    // call sites for no behavioural gain, so the intent is recorded here instead.
    float fabsQ(float q)   // reads: "q, guarded against a near-zero divisor"
    {
        return (std::fabs(q) > 1.0e-8f) ? q : 1.0f;
    }

    u16 Rgba8888ToRgba5551(u32 c)
    {
        uint32_t r = ((c >> 0) & 0xFF) >> 3;
        uint32_t g = ((c >> 8) & 0xFF) >> 3;
        uint32_t b = ((c >> 16) & 0xFF) >> 3;
        uint32_t a = ((c >> 24) & 0xFF) >> 7;

        return (r | (g << 5) | (b << 10) | (a << 15));
    }

    u32 Rgba5551ToRgba8888(u16 c)
    {
        u32 r = ((c >> 0) & 0x1F) << 3;
        u32 g = ((c >> 5) & 0x1F) << 3;
        u32 b = ((c >> 10) & 0x1F) << 3;
        u32 a = ((c >> 15) & 0x01) << 7;

        return (r | (g << 8) | (b << 16) | (a << 24));
    }

    // 12.2138: the maximum green seen among green-dominant vertices, so a reader can see the
    // headroom above vgreen's predicate instead of trusting the gate (rule mCCcxiii).
    static std::atomic<unsigned> g_vgreenMaxG{0u};
    // 12.2147: bumped once per Present so the per-fragment path can tell frames apart.
    static std::atomic<uint32_t> g_frameNo{0u};

    // ===== PLAN 12.2143: CAPTURE BOTH MODULATE OPERANDS FOR THE BAR CENSUS. =====
    // 12.2142 measured the post-MODULATE fragment (+30.6 green at the bars) and, in a SEPARATE run,
    // the texel under a neutral shade (-6.7). Dividing one by the other across runs suggests the
    // shade green is ~128 at the bars and ~83 between, with red and blue identical -- but that is a
    // cross-run inference, which is exactly the mistake 12.2142 was written to correct. Record both
    // operands in the same fragment so the split is measured, not derived. thread_local because the
    // rasteriser may be threaded; each worker then sees its own last combine.
    thread_local uint8_t g_lastShade[4] = {128u, 128u, 128u, 128u};
    thread_local uint8_t g_lastTexel[4] = {0u, 0u, 0u, 0u};
    // 12.2153: the POST-WRAP texel coordinate of the last sample, so the bar census can ask whether
    // the texel green tracks u (the source carries a comb) or screen x (the sampler makes one).
    thread_local int g_lastU = 0;
    thread_local int g_lastV = 0;

    u32 pack32(u8 r, u8 g, u8 b, u8 a)
    {
        // 12.2138: each operand promotes to *signed* int, so `a << 24` is signed overflow -- i.e.
        // undefined behaviour -- for every alpha >= 128, which is most of them. It happens to work
        // on MSVC, but it licenses the optimiser to do anything. Cast to u32 before shifting.
        return static_cast<u32>(r) | (static_cast<u32>(g) << 8) |
               (static_cast<u32>(b) << 16) | (static_cast<u32>(a) << 24);
    }

    uint32_t applyTexa(const GSTexaReg &texa, uint8_t psm, uint32_t texel)
    {
        if (psm == GS_PSM_CT32)
            return texel;

        const uint8_t r = static_cast<uint8_t>(texel & 0xFFu);
        const uint8_t g = static_cast<uint8_t>((texel >> 8) & 0xFFu);
        const uint8_t b = static_cast<uint8_t>((texel >> 16) & 0xFFu);
        const bool rgbZero = r == 0u && g == 0u && b == 0u;
        uint8_t a = static_cast<uint8_t>((texel >> 24) & 0xFFu);

        switch (psm)
        {
        case GS_PSM_CT24:
            a = (texa.aem && rgbZero) ? 0u : texa.ta0;
            break;
        case GS_PSM_CT16:
        case GS_PSM_CT16S:
            if ((a & 0x80u) != 0u)
                a = texa.ta1;
            else
                a = (texa.aem && rgbZero) ? 0u : texa.ta0;
            break;
        default:
            break;
        }

        return (texel & 0x00FFFFFFu) | (static_cast<uint32_t>(a) << 24);
    }

    uint32_t addrPSMCT16Family(uint32_t basePtr, uint32_t width, uint8_t psm, uint32_t x, uint32_t y)
    {
        switch (psm)
        {
        case GS_PSM_CT16:
            return GSPSMCT16::addrPSMCT16(basePtr, width, x, y);
        case GS_PSM_CT16S:
            return GSPSMCT16::addrPSMCT16S(basePtr, width, x, y);
        case GS_PSM_Z16:
            return GSPSMCT16::addrPSMZ16(basePtr, width, x, y);
        case GS_PSM_Z16S:
            return GSPSMCT16::addrPSMZ16S(basePtr, width, x, y);
        default:
            return 0u;
        }
    }

    std::atomic<uint32_t> s_debugPrimitiveCount{0};
    std::atomic<uint32_t> s_debugPixelCount{0};
    std::atomic<uint32_t> s_debugContext1PrimitiveCount{0};
    std::atomic<uint32_t> s_debugFbp150PixelCount{0};

    int wrapTextureCoordinate(int coordinate,
                              int textureSize,
                              uint8_t mode,
                              uint16_t regionMin,
                              uint16_t regionMax)
    {
        switch (mode & 0x3u)
        {
        case 0: // REPEAT
            return static_cast<int>(static_cast<uint32_t>(coordinate) & static_cast<uint32_t>(textureSize - 1));
        case 1: // CLAMP
            return clampInt(coordinate, 0, textureSize - 1);
        case 2: // REGION_CLAMP
            return std::min(std::max(coordinate, static_cast<int>(regionMin)), static_cast<int>(regionMax));
        case 3: // REGION_REPEAT
            return static_cast<int>((static_cast<uint32_t>(coordinate) & static_cast<uint32_t>(regionMin)) | static_cast<uint32_t>(regionMax));
        default:
            return coordinate;
        }
    }

    bool passesAlphaTest(uint64_t testReg, uint8_t alpha)
    {
        if ((testReg & 0x1u) == 0u)
            return true;

        const uint8_t atst = static_cast<uint8_t>((testReg >> 1) & 0x7u);
        const uint8_t aref = static_cast<uint8_t>((testReg >> 4) & 0xFFu);

        switch (atst)
        {
        case 0:
            return false;
        case 1:
            return true;
        case 2:
            return alpha < aref;
        case 3:
            return alpha <= aref;
        case 4:
            return alpha == aref;
        case 5:
            return alpha >= aref;
        case 6:
            return alpha > aref;
        case 7:
            return alpha != aref;
        default:
            return true;
        }
    }

    struct PixelWriteMask
    {
        bool writeRgb = true;
        bool writeAlpha = true;
        bool writeDepth = true;

        bool writesFramebuffer() const
        {
            return writeRgb || writeAlpha;
        }

        bool writesAnything() const
        {
            return writesFramebuffer() || writeDepth;
        }
    };

    PixelWriteMask classifyAlphaTest(uint64_t testReg, uint8_t alpha, uint8_t framePsm)
    {
        // Â§12.1310: POSITIVE CONTROL FOR THE ENTIRE Â§12.1309 CHAIN, env-gated and default OFF.
        // The chain claims the near-empty screen is caused by two passes being 100 % culled by the
        // alpha test (Â§12.1301). If that is true, forcing every alpha test to PASS must make the
        // screen substantially more populated; if the screen is unchanged, the chain is wrong and
        // ~10 sections have been chasing a symptom. This is rule (i) applied to a causal story
        // rather than to a probe -- the cheapest possible test of the whole theory at once.
        // NOTE this is a deliberate behaviour alteration and is NOT a fix: it disables a real GS
        // feature and will draw things the game intends to discard.
        static const bool s_noAlphaTest = []() {
            const char *e = std::getenv("PS2X_NOALPHATEST");
            return e != nullptr && e[0] != '0';
        }();
        const bool pass = s_noAlphaTest || passesAlphaTest(testReg, alpha);
        if (pass)
            return {};

        // TEST.AFAIL controls what happens when the alpha comparison fails.
        switch (static_cast<uint8_t>((testReg >> 12) & 0x3u))
        {
        case 1: // FB_ONLY
            return {true, true, false};
        case 2: // ZB_ONLY
            return {false, false, true};
        case 3: // RGB_ONLY
            // RGB_ONLY is only distinct for RGBA32. The GS treats it as
            // FB_ONLY for RGB24 and RGBA16 framebuffers.
            if (framePsm == GS_PSM_CT32)
                return {true, false, false};
            return {true, true, false};
        case 0: // KEEP
        default:
            return {false, false, false};
        }
    }

    bool passesDestinationAlphaTest(uint64_t testReg, uint8_t framePsm, uint32_t rawFramebufferPixel)
    {
        const bool date = ((testReg >> 14) & 0x1u) != 0u;
        if (!date)
            return true;

        const bool datm = ((testReg >> 15) & 0x1u) != 0u;
        switch (framePsm)
        {
        case GS_PSM_CT32:
            return (((rawFramebufferPixel >> 31) & 0x1u) != 0u) == datm;
        case GS_PSM_CT16:
        case GS_PSM_CT16S:
            return (((rawFramebufferPixel >> 15) & 0x1u) != 0u) == datm;
        case GS_PSM_CT24:
            // RGB24 has no destination alpha, so DATE always passes.
            return true;
        default:
            return true;
        }
    }

    struct TextureCombineResult
    {
        uint8_t r;
        uint8_t g;
        uint8_t b;
        uint8_t a;
    };

    TextureCombineResult combineTexture(const GSTex0Reg &tex,
                                        uint8_t vr,
                                        uint8_t vg,
                                        uint8_t vb,
                                        uint8_t va,
                                        uint8_t tr,
                                        uint8_t tg,
                                        uint8_t tb,
                                        uint8_t ta)
    {
        // ===== PLAN 12.2140: THE DECISIVE A/B -- IS THE GREEN IN THE SHADE OR THE TEXEL? =====
        // 12.2139 claimed "the source TEXEL is green-elevated" from barsrc's srcRGB. That claim is
        // unsupported: srcR/srcG/srcB are WritePixel's parameters, i.e. the POST-texture-function
        // fragment colour, and TFX=MODULATE computes out = texel * shade >> 7. So a green-dominant
        // VERTEX colour reproduces the whole measured signature -- dG large, dR/dB ~ 0 (shade 128 is
        // the identity there), dA negative -- with no memory defect at all. And [vgreen] at a
        // threshold below the signal reports 270,693 green-dominant TEXTURED primitives with
        // maxGreenDomG=165, so that population exists and is large.
        // Forcing the shade neutral separates the two in one run, with no plumbing:
        //     dG collapses  => the green was in the VERTEX COLOUR; every memory/swizzle/FBW-TBW
        //                      and format-alias hypothesis dies at once.
        //     dG survives   => it really is in the texel, and the sampler's arithmetic is next.
        static const bool s_flatShade = [] {
            const char *e = std::getenv("PS2X_FLATSHADE");
            const bool on = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[flatshade] REGISTERED enabled=%d (PS2X_FLATSHADE)%c", on ? 1 : 0, 10);
            std::fflush(stderr);
            return on;
        }();
        if (s_flatShade) { vr = 128u; vg = 128u; vb = 128u; va = 128u; }
        // ===== PLAN 12.2144: A/B THAT CANNOT CHANGE THE PIXEL POPULATION. =====
        // PS2X_FLATSHADE also set va=128, and out.a = tcc ? (ta*va)>>7 : va feeds the ALPHA TEST
        // (these states are ate=1 atst=6 aref=0). So it changed WHICH pixels survive: 12608's barPx
        // went 3,456,562 -> 1,527,970 and the dominant state changed identity entirely. The A/B was
        // therefore not an A/B, and 12.2141's "two thirds shade, one third texel" is void.
        // Setting vg = vr touches ONLY the green lane: alpha, and hence the alpha and z tests, are
        // bit-identical. vr is measured flat across bar/neighbour (ratio 0.9895), so this replaces
        // the green shade with a known-flat one. The experiment self-validates: if any barPx/nbrPx
        // differs between the legs, it is void and must be discarded.
        static const bool s_geqr = [] {
            const char *e = std::getenv("PS2X_GEQR");
            const bool on = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[geqr] REGISTERED enabled=%d (PS2X_GEQR)%c", on ? 1 : 0, 10);
            std::fflush(stderr);
            return on;
        }();
        if (s_geqr) { vg = vr; }
        g_lastShade[0] = vr; g_lastShade[1] = vg; g_lastShade[2] = vb; g_lastShade[3] = va;
        g_lastTexel[0] = tr; g_lastTexel[1] = tg; g_lastTexel[2] = tb; g_lastTexel[3] = ta;

        const bool textureHasAlpha = tex.tcc != 0u;
        TextureCombineResult out{tr, tg, tb, textureHasAlpha ? ta : va};

        // S12.2061: IS THE GREEN IN THE TEXEL OR THE VERTEX COLOUR?
        // The bars are a pure (0,G,0) source rendered faithfully by an additive blend -- the colour
        // path itself is exonerated (x never reaches colour arithmetic). So the source is either the
        // TEXEL or the VERTEX colour, and [vcol] counts vg==0/grey/magenta but has no counter for
        // the exact predicate here: r==0 && b==0 && g>0. This adds it for BOTH inputs.
        // NOT nested inside another probe's gate (rule mCCcxlix): combineTexture's body is ungated.
        {
            static const bool s_gs = [] {
                const char *e = std::getenv("PS2X_GREENSRC");
                const bool on = (e != nullptr && e[0] != '0');
                std::fprintf(stderr, "[greensrc] REGISTERED enabled=%d (PS2X_GREENSRC)%c",
                             on ? 1 : 0, 10);
                std::fflush(stderr);
                return on;
            }();
            if (s_gs)
            {
                static std::atomic<unsigned long long> s_n{0ull};
                static std::atomic<unsigned long long> s_vGreen{0ull}, s_tGreen{0ull};
                static std::atomic<unsigned long long> s_vBright{0ull}, s_tBright{0ull};
                const bool vGreenOnly = (vr == 0u && vb == 0u && vg > 0u);
                const bool tGreenOnly = (tr == 0u && tb == 0u && tg > 0u);
                if (vGreenOnly) s_vGreen.fetch_add(1ull, std::memory_order_relaxed);
                if (tGreenOnly) s_tGreen.fetch_add(1ull, std::memory_order_relaxed);
                // also: strongly green-dominant, not necessarily exactly zero elsewhere
                if (vg > 64u && vg > (unsigned)(vr + 48) && vg > (unsigned)(vb + 48))
                    s_vBright.fetch_add(1ull, std::memory_order_relaxed);
                if (tg > 64u && tg > (unsigned)(tr + 48) && tg > (unsigned)(tb + 48))
                    s_tBright.fetch_add(1ull, std::memory_order_relaxed);
                const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                if ((k % 50000000ull) == 0ull)
                {
                    std::fprintf(stderr,
                                 "[greensrc] n=%llu | VERTEX (0,G,0)=%llu greenDom=%llu"
                                 " | TEXEL (0,G,0)=%llu greenDom=%llu"
                                 " | now v=(%u,%u,%u) t=(%u,%u,%u)%c",
                                 k, s_vGreen.load(std::memory_order_relaxed),
                                 s_vBright.load(std::memory_order_relaxed),
                                 s_tGreen.load(std::memory_order_relaxed),
                                 s_tBright.load(std::memory_order_relaxed),
                                 (unsigned)vr, (unsigned)vg, (unsigned)vb,
                                 (unsigned)tr, (unsigned)tg, (unsigned)tb, 10);
                    std::fflush(stderr);
                }
            }
        }

        // 12.1828a: hoisted to function scope. The counters were declared inside the probe block
        // that sits after `case 0:`, so the output counters -- which must run after the MODULATE
        // math -- could not see them.
        static const bool s_vcOn = [] {
            const char *e = std::getenv("PS2X_VCOL");
            return e != nullptr && e[0] != 0x30;
        }();
        static uint64_t s_oMag = 0ull, s_oGrey = 0ull;
        switch (tex.tfx)
        {
        case 0: // MODULATE
            // 12.1824a: this MUST sit after the case label -- the first draft put it
            // between `switch (tex.tfx) {` and `case 0:`, which is unreachable code, and
            // the probe printed nothing at all while MODULATE ran 110 million times.
        // ===== PLAN 12.1824: HISTOGRAM THE VERTEX COLOUR REACHING MODULATE. =====
        // 12.1823 solved the arithmetic: with the measured texels (73% grey RGB(17,17,17)) the only
        // vertex colour that yields the observed R==B, G==0 frame is MAGENTA (255,0,255) -- vg=0
        // forces out.g=0 for every texel, and a grey texel then forces out.r==out.b.
        // BOTH RGBAQ decode paths in gs_frontend.cpp are correct on inspection (PACKED takes
        // lo&0xFF / (lo>>32)&0xFF / hi&0xFF / (hi>>32)&0xFF; the AD path takes bytes 0..3), and the
        // file CLAIMS "RGBAQ decode is already verified correct" -- a claim this project does not
        // accept on its own. So measure the operand instead of reading more code: histogram the
        // (vr,vg,vb) actually arriving here. The existing [rgbaqA] probe histograms ALPHA only.
        {
            static const bool s_vc = [] {
                const char *e = std::getenv("PS2X_VCOL");
                return e != nullptr && e[0] != 0x30;
            }();
            if (s_vc)
            {
                struct VC { uint32_t rgb; uint64_t n; };
                static VC s_v[24] = {};
                static uint32_t s_used = 0u;
                static uint64_t s_tot = 0ull, s_over = 0ull;
                static uint64_t s_nGrey = 0ull, s_nVgZero = 0ull, s_nRbEq = 0ull, s_nMagenta = 0ull;
                static uint64_t s_nTexMag = 0ull;
                const uint32_t key = (static_cast<uint32_t>(vr) << 16) |
                                     (static_cast<uint32_t>(vg) << 8) | static_cast<uint32_t>(vb);
                bool hit = false;
                for (uint32_t z = 0; z < s_used; ++z)
                    if (s_v[z].rgb == key) { ++s_v[z].n; hit = true; break; }
                if (!hit)
                {
                    if (s_used < 24u) { s_v[s_used].rgb = key; s_v[s_used].n = 1ull; ++s_used; }
                    else ++s_over;   // rule: no silent caps
                }
                // ===== PLAN 12.1825: COUNTERS, NOT A TABLE. =====
                // The 24-slot table reported "all 24 distinct vertex colours are grey" while ALSO
                // reporting overflow=554,760,448 -- 38% of samples had colours it never recorded, so
                // "all grey" was never a conclusion the data supported. Counters cannot overflow, and
                // they test 12.1823 directly: magenta output requires vg==0 with vr,vb > 0.
                if (vr == vg && vg == vb) ++s_nGrey;
                if (vg == 0u) ++s_nVgZero;
                if (vr == vb && vr != vg) ++s_nRbEq;
                if (vg == 0u && vr > 0u && vb > 0u) ++s_nMagenta;
                if (tg == 0u && tr > 0u && tb > 0u) ++s_nTexMag;   // 12.1828: is the TEXEL magenta-ish?
                if ((++s_tot % 20000000ull) == 0ull)
                {
                    std::printf("\n[vcol] total %llu: grey %llu (%.1f%%) | vg==0 %llu (%.1f%%)"
                                " | r==b!=g %llu (%.1f%%) | vtx-magenta %llu (%.1f%%)"
                                " | TEXEL-magenta %llu (%.1f%%) | OUT-magenta %llu (%.1f%%)"
                                " | OUT-grey %llu (%.1f%%)",
                                (unsigned long long)s_tot,
                                (unsigned long long)s_nGrey, 100.0 * s_nGrey / s_tot,
                                (unsigned long long)s_nVgZero, 100.0 * s_nVgZero / s_tot,
                                (unsigned long long)s_nRbEq, 100.0 * s_nRbEq / s_tot,
                                (unsigned long long)s_nMagenta, 100.0 * s_nMagenta / s_tot,
                                (unsigned long long)s_nTexMag, 100.0 * s_nTexMag / s_tot,
                                (unsigned long long)s_oMag, 100.0 * s_oMag / s_tot,
                                (unsigned long long)s_oGrey, 100.0 * s_oGrey / s_tot);
                    std::fflush(stdout);
                }
            }
        }
            // ===== PLAN 12.2092: PER-SOURCE COMBINE CENSUS. WHICH OPERAND IS ZERO? =====
            // 12.2091: the sampler DOES return non-zero texels from the render target (tbp0=5984
            // reads 82.0% zero in the late window, i.e. 8.4M non-zero texels), yet the copy writes
            // srcNonZero=0. MODULATE is out=(t*v)>>7, so a zero VERTEX colour blacks out any texel.
            // [vcol] histograms vr/vg/vb globally, which mixes every draw in the frame together --
            // exactly the aggregate-vs-member trap. Key by tbp0 so "the COPY's vertex colour" is
            // separable from "some vertex colour somewhere".
            {
                static const bool s_cs = [] {
                    const char *e = std::getenv("PS2X_COMBSRC");
                    return e != nullptr && e[0] != 0x30;
                }();
                if (s_cs)
                {
                    struct CS { uint32_t tbp0; uint64_t n, vtxZero, texZero, outZero, vtx128; };
                    static CS s_cs_tab[16] = {};
                    static uint32_t s_used = 0u;
                    static uint64_t s_tot = 0ull, s_over = 0ull;
                    static std::mutex s_m;
                    std::lock_guard<std::mutex> lk(s_m);
                    CS *e2 = nullptr;
                    for (uint32_t z = 0u; z < s_used; ++z)
                        if (s_cs_tab[z].tbp0 == tex.tbp0) { e2 = &s_cs_tab[z]; break; }
                    if (e2 == nullptr && s_used < 16u)
                    { s_cs_tab[s_used].tbp0 = tex.tbp0; e2 = &s_cs_tab[s_used++]; }
                    if (e2 == nullptr) ++s_over;   // rule: no silent caps
                    else
                    {
                        ++e2->n;
                        if (vr == 0u && vg == 0u && vb == 0u) ++e2->vtxZero;
                        if (tr == 0u && tg == 0u && tb == 0u) ++e2->texZero;
                        if (((tr * vr) >> 7) == 0u && ((tg * vg) >> 7) == 0u &&
                            ((tb * vb) >> 7) == 0u) ++e2->outZero;
                        if (vr == 128u && vg == 128u && vb == 128u) ++e2->vtx128;
                    }
                    if ((++s_tot % 20000000ull) == 0ull)
                    {
                        std::fprintf(stderr, "%c[combsrc] --- MODULATE operand census (total %llu, overflow %llu) ---%c",
                                     10, (unsigned long long)s_tot, (unsigned long long)s_over, 10);
                        for (uint32_t z = 0u; z < s_used; ++z)
                        {
                            const CS &c = s_cs_tab[z];
                            const double N = c.n ? (double)c.n : 1.0;
                            std::fprintf(stderr,
                                "    tbp0=%-6u n=%-12llu vtxRGB==0:%-12llu (%5.1f%%)  texRGB==0:%-12llu (%5.1f%%)"
                                "  OUT==0:%-12llu (%5.1f%%)  vtx==128:%llu (%.1f%%)%s%c",
                                c.tbp0, (unsigned long long)c.n,
                                (unsigned long long)c.vtxZero, 100.0*(double)c.vtxZero/N,
                                (unsigned long long)c.texZero, 100.0*(double)c.texZero/N,
                                (unsigned long long)c.outZero, 100.0*(double)c.outZero/N,
                                (unsigned long long)c.vtx128, 100.0*(double)c.vtx128/N,
                                (c.tbp0 == 5984u) ? "   <== THE RT->DISPLAY COPY" : "", 10);
                        }
                        std::fflush(stderr);
                    }
                }
            }
            out.r = clampU8((tr * vr) >> 7);
            out.g = clampU8((tg * vg) >> 7);
            out.b = clampU8((tb * vb) >> 7);
            // ===== PLAN 12.1828: COUNT THE COMBINE OUTPUT, NOT JUST ITS INPUTS. =====
            // 12.1826 proved the store is lossless (0 mismatches / 1.08e9) and [flathunt] hooks the WRITE
            // and sees magenta, so the value is already magenta by the time it is stored. 12.1825 measured
            // both INPUTS as grey. The one thing never measured is what this combine actually EMITS.
            // This is cheaper and sharper than the per-primitive split 12.1827 proposed: it sits inside
            // combineTexture, so it covers BOTH DrawSprite and DrawTriangle, and it halves the remaining
            // search space either way.
            //   out magenta-ish  =>  the corruption is INSIDE this combine, despite grey inputs
            //   out grey         =>  it is strictly AFTER the combine and BEFORE the store
            if (s_vcOn)
            {
                if (out.g == 0u && out.r > 0u && out.b > 0u) ++s_oMag;
                if (out.r == out.g && out.g == out.b) ++s_oGrey;
            }
            out.a = textureHasAlpha ? clampU8((ta * va) >> 7) : va;
            break;
        case 1: // DECAL
            out.r = tr;
            out.g = tg;
            out.b = tb;
            out.a = textureHasAlpha ? ta : va;
            break;
        case 2: // HIGHLIGHT
            out.r = clampU8(((tr * vr) >> 7) + va);
            out.g = clampU8(((tg * vg) >> 7) + va);
            out.b = clampU8(((tb * vb) >> 7) + va);
            out.a = textureHasAlpha ? clampU8(ta + va) : va;
            break;
        case 3: // HIGHLIGHT2
            out.r = clampU8(((tr * vr) >> 7) + va);
            out.g = clampU8(((tg * vg) >> 7) + va);
            out.b = clampU8(((tb * vb) >> 7) + va);
            out.a = textureHasAlpha ? ta : va;
            break;
        default:
            out.r = tr;
            out.g = tg;
            out.b = tb;
            out.a = textureHasAlpha ? ta : va;
            break;
        }

        return out;
    }

    bool Ps2xCpuMutateActiveFwd();   // 12.2349, defined at the end of this file

    uint32_t swizzleClutIndexCSM1(uint32_t index)
    {
        if (Ps2xCpuMutateActiveFwd()) return index;   // 12.2349: the shared-blindness control
        // CSM1 swaps address bits 3 and 4. Preserve the remaining bits:
        // 16-bit CLUTs expose a ninth address bit through CSA[4].
        return (index & ~0x18u) | ((index & 0x08u) << 1u) | ((index & 0x10u) >> 1u);
    }

    // TODO: clut cache
    uint32_t resolveClutIndex(uint8_t index, uint8_t cpsm, uint8_t csm, uint8_t csa, uint8_t sourcePsm)
    {
        uint32_t clutIndex = static_cast<uint32_t>(index);

        // CSM2 addresses the source directly through TEXCLUT. CSA is required
        // to be zero there, so it must not offset the source coordinates.
        if (csm != 0u)
            return (sourcePsm == GS_PSM_T4 ||
                    sourcePsm == GS_PSM_T4HH ||
                    sourcePsm == GS_PSM_T4HL)
                       ? (clutIndex & 0x0Fu)
                       : clutIndex;

        const bool is16BitClut = cpsm == GS_PSM_CT16 || cpsm == GS_PSM_CT16S;
        const uint32_t csaMask = is16BitClut ? 0x1Fu : 0x0Fu;
        const uint32_t clutIndexMask = is16BitClut ? 0x1FFu : 0x0FFu;
        const uint32_t clutBase = (static_cast<uint32_t>(csa) & csaMask) << 4u;

        switch (sourcePsm)
        {
        case GS_PSM_T4:
        case GS_PSM_T4HH:
        case GS_PSM_T4HL:
            clutIndex = clutBase + (clutIndex & 0x0Fu);
            break;
        case GS_PSM_T8:
        case GS_PSM_T8H:
            clutIndex = clutBase + clutIndex;
            break;
        default:
            return clutIndex;
        }

        return swizzleClutIndexCSM1(clutIndex & clutIndexMask);
    }

    // ===== PLAN 12.2526: std::lround, FOUR TIMES PER PIXEL, IN THE HOTTEST LOOP =====
    // The 12.2525 ladder (baseline / PS2X_NOFILTER / PS2X_TEXSTUB_ALL, N=1, interleaved) priced ONE
    // whole bilinear tap at 0.86 ns/px, so all four taps together are ~3.4 ns -- while the whole
    // bilinear tail costs 13.30 ns/px. ~10.7 ns/px is therefore NOT tap work, which inverts the
    // model 12.2524 was working from and explains why its wrap CSE measured as noise: the wraps
    // were never the cost.
    //
    // `std::lround` takes a double. `top + (bottom-top)*fy` is float, so every call promotes and
    // lands in the CRT's lround -- and MSVC does not fold it to a single instruction. That is four
    // calls per pixel, plus 16 uint8->float converts, to round four numbers that are provably in
    // [0, 255].
    //
    // fx and fy are fractional parts (`texUf - 0.5f - floor(texUf - 0.5f)`), so both are in [0,1),
    // which makes `top` and `bottom` convex combinations of values in [0,255] and the final result
    // likewise. It is therefore NON-NEGATIVE, and on non-negative input lround (half away from zero)
    // and (int)(v + 0.5f) (half up) are the same function. The identity claim is not left to that
    // argument alone: the arm is gated so ONE binary runs both, and vramHash decides.
    // 12.2255 is the standing warning here -- a memo added at this call site measured 4.3-5.0%
    // SLOWER and was reverted -- so this ships only if the A/B says otherwise.
    // 12.2529: file-scope, NOT a function-local static. lerpChannel is called FOUR TIMES per
    // pixel, so a magic static here would add four thread-safe-init guard loads per pixel while
    // removing four lround calls -- blunting the very change it gates. Same defect 12.2520 fixed.
    static const bool g_lerpSlow = [] {
        const char *e = std::getenv("PS2X_LERPSLOW");
        return e != nullptr && e[0] != '0';
    }();

    uint8_t lerpChannel(uint8_t c00, uint8_t c10, uint8_t c01, uint8_t c11, float fx, float fy)
    {
        const float top = static_cast<float>(c00) + (static_cast<float>(c10) - static_cast<float>(c00)) * fx;
        const float bottom = static_cast<float>(c01) + (static_cast<float>(c11) - static_cast<float>(c01)) * fx;
        const float v = top + (bottom - top) * fy;
        if (!g_lerpSlow)
            return clampU8(static_cast<int>(v + 0.5f));
        return clampU8(static_cast<int>(std::lround(v)));
    }
}

namespace
{
    static constexpr uint32_t kDefaultDisplayWidth = 640u;
    static constexpr uint32_t kDefaultDisplayHeight = 448u;
    static constexpr uint32_t kHostFrameWidth = 640u;
    static constexpr uint32_t kHostFrameHeight = 512u;

    uint16_t encodeFramePixelPSMCT16(uint8_t r, uint8_t g, uint8_t b, uint8_t a)
    {
        return static_cast<uint16_t>(((r >> 3) & 0x1Fu) |
                                     (((g >> 3) & 0x1Fu) << 5) |
                                     (((b >> 3) & 0x1Fu) << 10) |
                                     ((a >= 0x40u) ? 0x8000u : 0u));
    }

    void decodeDisplaySize(uint64_t display64, uint32_t &outWidth, uint32_t &outHeight)
    {
        const uint32_t dw = static_cast<uint32_t>((display64 >> 32) & 0x0FFFu);
        const uint32_t dh = static_cast<uint32_t>((display64 >> 44) & 0x07FFu);
        const uint32_t magh = static_cast<uint32_t>((display64 >> 23) & 0x0Fu);
        // Ãƒâ€šÃ‚Â§12.1199: MAGV (bits 27-28) was never decoded. DH counts output scanlines AFTER vertical
        // magnification, exactly as DW counts output pixels after horizontal magnification, so the
        // source height must be divided by (MAGV+1) for symmetry with the width above. MAGV is 0
        // for the DISPLAY value this title programs, so this is a latent bug rather than the cause
        // of the current corruption -- fixed because it is wrong either way.
        // Ãƒâ€šÃ‚Â§12.1205: the MAGV fix is ENV-GATED so both arms live in ONE binary. gs_cpu_backend.cpp is
        // the only TU compiled between the 14:46 run that rendered 1.88e9 pixels and the 7/7 runs
        // that hang, and MAGV is its only always-active semantic change. Rebuilding to switch arms
        // would let a second variable (the rebuild itself) ride along; a runtime switch cannot.
        // PS2X_MAGV=1 applies the fix, default OFF reproduces the pre-15:00 behaviour exactly.
        static const bool s_magvFix = [] {
            const char *e = std::getenv("PS2X_MAGV");
            return e != nullptr && e[0] != '0';
        }();
        const uint32_t magv = s_magvFix ? static_cast<uint32_t>((display64 >> 27) & 0x3u) : 0u;

        outWidth = (dw + 1u) / (magh + 1u);
        outHeight = (dh + 1u) / (magv + 1u);
        // Ãƒâ€šÃ‚Â§12.1210: this fallback SILENTLY REPLACES a decoded size with 640x448. If DISPLAY is
        // unprogrammed or small, the presenter then reads 448 scanlines out of whatever the guest
        // actually allocated -- which is exactly the observed corruption (clean to a page boundary,
        // garbage after). A fallback that cannot be distinguished from a real decode is a probe
        // hazard, so say when it fires. PS2X_DISPDECODE=1.
        const bool fellBack = (outWidth < 64u || outHeight < 64u);
        if (fellBack)
        {
            outWidth = kDefaultDisplayWidth;
            outHeight = kDefaultDisplayHeight;
        }
        {
            static const bool s_dbg = [] {
                const char *e = std::getenv("PS2X_DISPDECODE");
                return e != nullptr && e[0] != '0';
            }();
            if (s_dbg)
            {
                static std::atomic<uint32_t> s_k{0u};
                if (s_k.fetch_add(1u, std::memory_order_relaxed) < 12u)
                    std::fprintf(stderr,
                                 "\n[dispdecode] raw=0x%016llX dw=%u dh=%u magh=%u magv=%u"
                                 " -> %ux%u fellBack=%d\n",
                                 (unsigned long long)display64, dw, dh, magh, magv,
                                 outWidth, outHeight, fellBack ? 1 : 0);
            }
        }
        outWidth = std::min<uint32_t>(outWidth, kHostFrameWidth);
        outHeight = std::min<uint32_t>(outHeight, kHostFrameHeight);
    }

    GSFrameReg decodeDisplayFrame(uint64_t dispfb64)
    {
        GSFrameReg frame{};
        frame.fbp = static_cast<uint32_t>(dispfb64 & 0x1FFu);
        frame.fbw = static_cast<uint32_t>((dispfb64 >> 9) & 0x3Fu);
        frame.psm = static_cast<uint8_t>((dispfb64 >> 15) & 0x1Fu);
        return frame;
    }

    struct GSDisplayReadOrigin
    {
        uint32_t x = 0u;
        uint32_t y = 0u;
    };

    GSDisplayReadOrigin decodeDisplayReadOrigin(uint64_t dispfb64)
    {
        return {
            static_cast<uint32_t>((dispfb64 >> 32) & 0x7FFu),
            static_cast<uint32_t>((dispfb64 >> 43) & 0x7FFu)};
    }

    bool hasDisplaySetup(uint64_t display64, const GSFrameReg &frame)
    {
        const uint32_t dw = static_cast<uint32_t>((display64 >> 32) & 0x0FFFu);
        const uint32_t dh = static_cast<uint32_t>((display64 >> 44) & 0x07FFu);
        const uint32_t magh = static_cast<uint32_t>((display64 >> 23) & 0x0Fu);
        return frame.fbw != 0u || dw != 0u || dh != 0u || magh != 0u;
    }

    struct GSPmodeState
    {
        bool enableCrt1 = false;
        bool enableCrt2 = false;
        bool mmod = false;
        bool amod = false;
        bool slbg = false;
        uint8_t alp = 0u;
    };

    GSPmodeState decodePmode(uint64_t pmode64)
    {
        return {
            (pmode64 & 0x1ull) != 0ull,
            (pmode64 & 0x2ull) != 0ull,
            ((pmode64 >> 5) & 0x1ull) != 0ull,
            ((pmode64 >> 6) & 0x1ull) != 0ull,
            ((pmode64 >> 7) & 0x1ull) != 0ull,
            static_cast<uint8_t>((pmode64 >> 8) & 0xFFu)};
    }

    struct GSSmode2State
    {
        bool interlaced = false;
        bool frameMode = true;
    };

    GSSmode2State decodeSMode2(uint64_t smode2)
    {
        return {(smode2 & 0x1ull) != 0ull, ((smode2 >> 1) & 0x1ull) != 0ull};
    }

    void applyFieldPresentation(std::vector<uint8_t> &pixels, uint32_t width, uint32_t height, bool oddField)
    {
        if (pixels.empty() || width == 0u || height < 2u)
            return;
        const std::vector<uint8_t> source = pixels;
        for (uint32_t y = 0; y < height; ++y)
        {
            uint32_t sourceY = ((y >> 1u) << 1u) + (oddField ? 1u : 0u);
            if (sourceY >= height)
                sourceY = height - 1u;
            std::memcpy(pixels.data() + y * kHostFrameWidth * 4u,
                        source.data() + sourceY * kHostFrameWidth * 4u,
                        width * 4u);
        }
    }

    // GROUND TRUTH for the on-screen image (PLAN.md 12.1199). Screen-scraping the port window
    // mixes ImGui chrome and window scaling into the sample; this writes the EXACT pixels the
    // presenter produced, with their true width/height, to a binary PPM. Gated by
    // PS2X_DUMP_PRESENT=<every-n-frames>; PS2X_DUMP_PRESENT_MAX caps the file count (default 4).
    void maybeDumpPresent(const std::vector<uint8_t> &pixels, uint32_t width, uint32_t height,
                          const char *path_tag, uint32_t fbp, uint32_t fbw, uint32_t psm,
                          uint32_t ox, uint32_t oy, uint32_t srcFbp)
    {
        // Ãƒâ€šÃ‚Â§12.1200: report the presenter's READ PARAMETERS alongside the result, so an all-black
        // frame can be attributed to a specific (fbp,fbw,psm,origin) rather than guessed at.
        static const uint32_t s_pevery = []() -> uint32_t {
            const char *e = std::getenv("PS2X_PRESRC");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
        }();
        static uint32_t s_pcalls = 0u;
        if (s_pevery != 0u && (s_pcalls++ % s_pevery) == 0u)
        {
            uint64_t nonBlack = 0ull;
            const size_t px = static_cast<size_t>(width) * height;
            for (size_t i = 0; i < px && (i * 4u + 2u) < pixels.size(); ++i)
                if (pixels[i * 4u] | pixels[i * 4u + 1u] | pixels[i * 4u + 2u])
                    ++nonBlack;
            std::printf("\n[predst] fieldEntered=%d lateRaster=%d path=%s %ux%u fbp=%u fbw=%u psm=%u origin=(%u,%u) srcFbp=%u nonBlackPx=%llu/%zu",
                        (int)g_ps2FieldEntered.load(std::memory_order_relaxed),
                        (int)g_ps2LateRaster.load(std::memory_order_relaxed),
                        path_tag, width, height, fbp, fbw, psm, ox, oy, srcFbp,
                        (unsigned long long)nonBlack, px);
            std::fflush(stdout);
            // ===== PLAN 12.1815: DUMP THE FRAME, DO NOT JUST COUNT IT. =====
            // 12.1814 measured 99.32% non-black coverage post-gate and said plainly that coverage
            // is not correctness -- 284,762 lit pixels could be a correct field or a screen of
            // garbage, and nonBlackPx cannot tell them apart.
            // PS2X_DUMP_FB=N writes the first N post-gate presents as raw RGBA, for
            // tools/fb_to_png.py to turn into a viewable image. Raw bytes rather than an encoder
            // keeps this dependency-free: raylib already compiles its own stb_image_write, and a
            // second copy risks duplicate symbols.
            // Post-gate and non-black only -- a pre-gate frame is black BY CONSTRUCTION (12.1813)
            // and is worthless for this question.
            {
                static const uint32_t s_fbMax = []() -> uint32_t {
                    const char *e = std::getenv("PS2X_DUMP_FB");
                    return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
                }();
                static std::atomic<uint32_t> s_fbN{0u};
                if (s_fbMax != 0u && g_ps2FieldEntered.load(std::memory_order_relaxed) &&
                    nonBlack != 0ull)
                {
                    const uint32_t n = s_fbN.fetch_add(1u, std::memory_order_relaxed);
                    // PLAN 12.1878: "first N presents" spent the whole budget inside the opening
                    // FMV, so all six dumps were byte-identical copies of the movie's grey frame and
                    // said nothing about the screen once the game moved on. Keep the first few (the
                    // early frames are still worth having) and then sample PERIODICALLY, so a dump
                    // exists for whatever is on screen later. PS2X_DUMP_FB_EVERY sets the period.
                    static const uint32_t s_fbEvery = []() -> uint32_t {
                        const char *e = std::getenv("PS2X_DUMP_FB_EVERY");
                        return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 600u;
                    }();
                    const bool periodic = (s_fbEvery != 0u) && (n % s_fbEvery) == 0u;
                    if (n < s_fbMax || periodic)
                    {
                        char nm[96];
                        std::snprintf(nm, sizeof(nm), "fb_%02u_%ux%u.rgba", n, width, height);
                        FILE *f = std::fopen(nm, "wb");
                        if (f != nullptr)
                        {
                            std::fwrite(pixels.data(), 1u, pixels.size(), f);
                            std::fclose(f);
                            std::printf("\n[fbdump] #%u %ux%u %zu bytes nonBlack=%llu -> %s",
                                        n, width, height, pixels.size(),
                                        (unsigned long long)nonBlack, nm);
                            std::fflush(stdout);
                        }
                    }
                }
            }
        }
    }

    void maybeDumpPresentPixels(const std::vector<uint8_t> &pixels, uint32_t width, uint32_t height)
    {
        static const uint32_t s_every = []() -> uint32_t {
            const char *e = std::getenv("PS2X_DUMP_PRESENT");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
        }();
        if (s_every == 0u || width == 0u || height == 0u || pixels.size() < static_cast<size_t>(width) * height * 4u)
            return;
        static const uint32_t s_max = []() -> uint32_t {
            const char *e = std::getenv("PS2X_DUMP_PRESENT_MAX");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 4u;
        }();
        static uint32_t s_calls = 0u;
        static uint32_t s_written = 0u;
        if ((s_calls++ % s_every) != 0u || s_written >= s_max)
            return;
        {
            static unsigned long long s_prevTris = 0ull;
            std::fprintf(stderr,
                "\n[frametris] present_%03u  trianglesThisFrame=%llu  totalTriangles=%llu  **textured=%llu linear=%llu**\n",
                s_written, g_ps2xTriangles - s_prevTris, g_ps2xTriangles,
                g_ps2xTrisTextured, g_ps2xTrisLinear);
            std::fflush(stderr);
            s_prevTris = g_ps2xTriangles;
        }
        // S12.1598: DOES THE PRESENT PATH ADD THE PEDESTAL? The display copy writes 49M pixels
        // averaging luma 32 with 65% EXACTLY ZERO into fbp=304/117, yet the PPM this same call
        // produces has no pixel below luma 73. Histogram the RAW display buffer here, immediately
        // beside the PPM write, so the two are the same frame and the same instant. VRAM reaching
        // 0 while the PPM floors at 73 puts the defect in the present path.
        {
            // Ã‚Â§12.1618: THE WIDTH IS FBW*64, AND IT IS NOT THE SAME FOR EVERY BUFFER.
            // The render target at fbp=187 is FBW=9 -> 576 px; the display buffers at
            // fbp=304/117 are FBW=10 -> 640 px. My first repair of this probe hardcoded 640
            // for all three, which merely traded a 2x over-read for an 11% one on the render
            // target. Take the width per buffer instead of assuming one.
            // 12.1902: this probe reads the GLOBAL g_ps2xVram, but the rasteriser stores into the
            // member m_vram. If those are two allocations, "117/304 receive 854k/738k non-black
            // pixels" and "117/304 read 100% zero" are both true of DIFFERENT memory, and whichever
            // buffer scanout reads is the black-screen cause. Print the pointer so the two sites
            // can be compared directly instead of assumed identical.
            {
                static const int s_vid = [&]{
                    std::fprintf(stderr, "%c[vramid] DUMP path g_ps2xVram=%p%c", 10,
                                 (const void *)g_ps2xVram, 10);
                    std::fflush(stderr); return 0; }();
                (void)s_vid;
            }
            auto hist = [](uint32_t fbpBlocks, uint32_t fbw, const char *name) {
                if (g_ps2xVram == nullptr) return;
                const uint32_t widthPx = std::max<uint32_t>(fbw, 1u) * 64u;
                const uint32_t kRtBufferBytes = widthPx * 224u * 4u;
                const uint32_t base = fbpBlocks * 8192u;   // FBP is in 2048-word (8192-byte) pages
                // Ã‚Â§12.1616: THE BUFFER IS 640x224, NOT 640x448. Measured: in present_mask_011 rows
                // (2k, 2k+1) are byte-identical for 100.00% of pairs -- applyFieldPresentation
                // line-doubles on the way out. Reading 640*448*4 here spanned 140 pages when the
                // buffer is 70, so DISPLAY-B (fbp 117) covered 117..257 and RENDER-TGT (fbp 187)
                // covered 187..327: the two windows OVERLAPPED on [187,257], which is why they
                // reported near-identical statistics. That similarity was an artifact of this
                // read length, not evidence about the render-target-to-display copy.
                unsigned long long zero = 0ull, n = 0ull, sum = 0ull; unsigned lo = 255u, hi = 0u;
                for (uint32_t o = base; o + 4u <= base + kRtBufferBytes && o + 4u <= 4u*1024u*1024u; o += 4u)
                {
                    uint32_t w; std::memcpy(&w, g_ps2xVram + o, 4u);
                    const unsigned r = w & 0xFFu, g2 = (w >> 8) & 0xFFu, b = (w >> 16) & 0xFFu;
                    const unsigned lum = (299u*r + 587u*g2 + 114u*b) / 1000u;
                    ++n; sum += lum; if (lum == 0u) ++zero;
                    if (lum < lo) lo = lum; if (lum > hi) hi = lum;
                }
                std::fprintf(stderr,
                    "\n[dispvram] %s fbp=%u fbw=%u (%upx wide) @0x%06X words=%llu **luma min=%u max=%u avg=%llu** **zeroPixels=%.1f%%**\n",
                    name, fbpBlocks, fbw, widthPx, base, n, lo, hi, (n ? sum / n : 0ull),
                    n ? (100.0 * (double)zero / (double)n) : 0.0);
            };
            hist(304u, 10u, "DISPLAY-A");
            hist(117u, 10u, "DISPLAY-B");
            hist(187u,  9u, "RENDER-TGT");
            std::fflush(stderr);
        }
        // What it is: the small picture of the after-image (128 x 256), the trail of things drawn without a mark. Each round the old one is drawn onto itself in a colour of its own, then the
        // scene is added, but only pixels with alpha below 80 (hex). Rooms and figures are marked with 80 and more (a script can take a figure's mark away), so it is black whenever nothing unmarked is in sight.
        // S12.1580: IS THE BUFFER AT FBP 484 ACTUALLY IN GS MEMORY? The census says the game draws
        // 11.6M pixels into fbp=484 (44% non-zero) and that sampling the SAME memory as a texture
        // at tbp0=15488 returns RGB=0 on all 85M samples. FBP 484 * 2048 words == TBP 15488 * 64
        // words == byte 3,964,928, so they are the same address by construction -- it seemed one of the two
        // paths must be wrong; black is also what an empty after-image gives. TBP 5984 (= FBP 187) is the CONTROL: its render-target-to-texture
        // readback demonstrably works (38% non-zero when sampled).
        {
            auto density = [](uint32_t byteOff, uint32_t bytes) -> double {
                if (g_ps2xVram == nullptr) return -1.0;
                unsigned long long nz = 0ull, n = 0ull;
                const uint32_t cap = 4u * 1024u * 1024u;
                for (uint32_t o = byteOff; o + 4u <= byteOff + bytes && o + 4u <= cap; o += 64u)
                {
                    uint32_t w; std::memcpy(&w, g_ps2xVram + o, 4u);
                    ++n; if ((w & 0x00FFFFFFu) != 0u) ++nz;
                }
                return n ? (100.0 * (double)nz / (double)n) : -1.0;
            };
            // Ã‚Â§12.1616: THE TWO SIDES OF THIS COMPARISON USED DIFFERENT READ LENGTHS, and neither
            // matched the buffer. FBP 484 was read over 224*1024 = 229,376 bytes (only 40% of the
            // buffer) while the FBP 187 "control" was read over 1,146,880 bytes (2x the buffer,
            // spilling into whatever follows it). So the control's 100.00% was measured partly on
            // memory that is not the control, and the 0.42% was measured on part of its target.
            // The buffer is 640 x 224 x 4 = 573,440 bytes; use it for BOTH so the two figures are
            // comparable at all.
            // Ã‚Â§12.1618: EACH BUFFER GETS ITS OWN EXTENT, because they are not the same shape.
            //   FBP 484 / TBP 15488 : FBW=2  -> 128 px wide, and [uvrange] samples it at
            //                         u=[0..127] v=[0..255], so 128 x 256.
            //   FBP 187 / TBP  5984 : FBW=9  -> 576 px wide, 224 tall.
            // Using one shared extent for both (my first repair used 640x224 for each) is what
            // made these two figures non-comparable in the first place.
            constexpr uint32_t kBytes484 = 128u * 256u * 4u;
            constexpr uint32_t kBytes187 = 576u * 224u * 4u;
            std::fprintf(stderr,
                "\n[vramchk] frame=%u | **TBP15488/FBP484 @0x%06X nonZeroRGB=%.2f%%** (128x256, %u B) | TBP5984/FBP187 @0x%06X nonZeroRGB=%.2f%% (control, 576x224, %u B)\n",
                s_written, 15488u * 256u, density(15488u * 256u, kBytes484), kBytes484,
                5984u * 256u, density(5984u * 256u, kBytes187), kBytes187);
            std::fflush(stderr);
        }
        char path[256];
        // S12.1582: fixed filenames meant present_000..015 were overwritten by every later run, so
        // S12.1579 s decisive frames are now permanently unverifiable. PS2X_DUMPTAG namespaces them.
        static const char *s_dumpTag = [] {
            const char *e = std::getenv("PS2X_DUMPTAG");
            return (e != nullptr && e[0] != '\0') ? e : "run";
        }();
        std::snprintf(path, sizeof(path), "runs/logs/present_%s_%03u_%ux%u.ppm", s_dumpTag, s_written, width, height);
        if (FILE *f = std::fopen(path, "wb"))
        {
            std::fprintf(f, "P6\n%u %u\n255\n", width, height);
            std::vector<uint8_t> row(static_cast<size_t>(width) * 3u);
            for (uint32_t y = 0; y < height; ++y)
            {
                const uint8_t *src = pixels.data() + static_cast<size_t>(y) * width * 4u;
                for (uint32_t x = 0; x < width; ++x)
                {
                    row[x * 3u + 0u] = src[x * 4u + 0u];
                    row[x * 3u + 1u] = src[x * 4u + 1u];
                    row[x * 3u + 2u] = src[x * 4u + 2u];
                }
                std::fwrite(row.data(), 1, row.size(), f);
            }
            std::fclose(f);
            std::printf("\n[dumppresent] wrote %s (call %u)", path, s_calls - 1u);
            std::fflush(stdout);
        }
        ++s_written;
        g_ps2xPresents.fetch_add(1u, std::memory_order_relaxed);
    }

    void normalizePresentationAlpha(std::vector<uint8_t> &pixels, uint32_t width, uint32_t height)
    {
        for (uint32_t y = 0; y < height; ++y)
        {
            uint8_t *row = pixels.data() + y * kHostFrameWidth * 4u;
            for (uint32_t x = 0; x < width; ++x)
                row[x * 4u + 3u] = 255u;
        }
    }

    uint8_t blendPresentationChannel(uint8_t src, uint8_t dst, uint32_t factor)
    {
        const int delta = static_cast<int>(src) - static_cast<int>(dst);
        return GSInternal::clampU8(static_cast<int>(dst) + ((delta * static_cast<int>(factor)) / 255));
    }

    uint32_t countNonBlackPixels(const std::vector<uint8_t> &pixels, uint32_t width, uint32_t height)
    {
        uint32_t count = 0u;
        for (uint32_t y = 0; y < height; ++y)
        {
            const uint8_t *row = pixels.data() + y * kHostFrameWidth * 4u;
            for (uint32_t x = 0; x < width; ++x)
            {
                if (row[x * 4u] != 0u || row[x * 4u + 1u] != 0u || row[x * 4u + 2u] != 0u)
                    ++count;
            }
        }
        return count;
    }
}

GSCpuBackend::GSCpuBackend()
{
    using namespace GSMem;
    static std::once_flag lookupTablesOnce;
    std::call_once(lookupTablesOnce, []()
                   { InitLookupTables(); });
    for (size_t i = 0; i < kPsmHandlerCount; ++i)
    {
        switch (i)
        {
        case GS_PSM_CT32:
            m_readVramFuncs[i] = ReadCT32;
            m_writeVramFuncs[i] = WriteCT32;
            break;
        case GS_PSM_CT24:
            m_readVramFuncs[i] = ReadCT24;
            m_writeVramFuncs[i] = WriteCT24;
            break;
        case GS_PSM_CT16:
            m_readVramFuncs[i] = ReadCT16;
            m_writeVramFuncs[i] = WriteCT16;
            break;
        case GS_PSM_CT16S:
            m_readVramFuncs[i] = ReadCT16S;
            m_writeVramFuncs[i] = WriteCT16S;
            break;
        case GS_PSM_T8:
            m_readVramFuncs[i] = ReadP8;
            m_writeVramFuncs[i] = WriteP8;
            break;
        case GS_PSM_T8H:
            m_readVramFuncs[i] = ReadP8H;
            m_writeVramFuncs[i] = WriteP8H;
            break;
        case GS_PSM_T4:
            m_readVramFuncs[i] = ReadP4;
            m_writeVramFuncs[i] = WriteP4;
            break;
        case GS_PSM_T4HH:
            m_readVramFuncs[i] = ReadP4HH;
            m_writeVramFuncs[i] = WriteP4HH;
            break;
        case GS_PSM_T4HL:
            m_readVramFuncs[i] = ReadP4HL;
            m_writeVramFuncs[i] = WriteP4HL;
            break;
        case GS_PSM_Z32:
            m_readVramFuncs[i] = ReadZ32;
            m_writeVramFuncs[i] = WriteZ32;
            break;
        case GS_PSM_Z24:
            m_readVramFuncs[i] = ReadZ24;
            m_writeVramFuncs[i] = WriteZ24;
            break;
        case GS_PSM_Z16:
            m_readVramFuncs[i] = ReadZ16;
            m_writeVramFuncs[i] = WriteZ16;
            break;
        case GS_PSM_Z16S:
            m_readVramFuncs[i] = ReadZ16S;
            m_writeVramFuncs[i] = WriteZ16S;
            break;
        default:
            m_readVramFuncs[i] = ReadNull;
            m_writeVramFuncs[i] = WriteNull;
            break;
        }
    }
    Reset();
}

void GSCpuBackend::Initialize(uint8_t *vram, uint32_t vramSize)
{
    // S12.1590: IS THE PSMT4 ADDRESS MAP INJECTIVE AT tbw=4? S12.1589 measured the SAME texture
    // memory returning 234 distinct indices read as PSMT8 and 2 read as PSMT4, with the failures
    // clustering at tbw=4 while tbw=8 is healthy (16 of 16 over 241M samples). If distinct (x,y)
    // collapse onto one address, that is flattening by construction. Self-test the REAL swizzle
    // into a scratch buffer -- no VRAM side effects, no reimplementation risk: write a distinct
    // value per texel, read it back, and count how many disagree.
    {
        static const bool s_st = [] {
            const char *e = std::getenv("PS2X_SWIZTEST");
            return e != nullptr && e[0] != '0';
        }();
        if (s_st)
        {
            // ===== PLAN 12.2333: THE SWIZTEST ARMS WERE MOSTLY DEAD =====
            // Measured over the old arms (bw*64 wide, H=128):
            //   P4 bw=1: y-page DEAD, x-page DEAD, stride=0   P4 bw=2: y-page DEAD, x-page DEAD
            //   P4 bw=4: y-page DEAD                          P4 bw=8: y-page DEAD
            //   P8 bw=2: x-page DEAD                          P8 bw=1: NEVER TESTED
            // H=128 is EXACTLY one PSMT4 page row, so (y>>7)*(bw>>1) was identically zero in all
            // four P4 arms -- the page-row stride, the term the 12.2326 bug lived in, was never
            // exercised for PSMT4 at all. W=bw*64 is narrower than a 128px page for bw<=2, killing
            // the x-page term too. H=256 and W>=256 make every term live in every arm.
            //
            // And the old test was a ROUND TRIP: it wrote and read through the same Address, so it
            // proved INJECTIVITY, not correctness -- any bijection passes, including one with a
            // systematic offset. That is the same blind spot 12.2332 found in the GL CT32 test.
            // The differential below fixes it: PixelStorageTraits<...>::Address (live, page-table)
            // against GSPSMT8/GSPSMT4::addrPSMT{8,4} (independent closed form). Two implementations
            // that were written separately; agreement is evidence, a round trip is not.
            std::vector<uint8_t> buf(4u * 1024u * 1024u, 0u);
            for (uint32_t bw : {1u, 2u, 4u, 8u})
            {
                // 12.2333a: W is the DECLARED stride, bw*64. Widening it to 256 (the first attempt) samples
                // PAST the declared width, which legitimately wraps onto the next page row and made the
                // round trip report 37.5% "failures" at P8 bw=2 that were correct GS behaviour. The
                // x-page term being constant for narrow textures is not a test gap -- it is the only
                // legitimate x domain. H is the term that genuinely needed raising.
                const uint32_t W = bw * 64u, H = 256u;
                std::fill(buf.begin(), buf.end(), 0u);
                for (uint32_t y = 0u; y < H; ++y)
                    for (uint32_t x = 0u; x < W; ++x)
                        // 12.2333b: the ^(y>>7u) term is load-bearing. Without it the pattern was
                        // (x ^ y*5) & 0xF, and at bw=1 rows 0 and 128 share an address (zero page
                        // stride, equal y%128) while 128*5 = 640 vanishes mod 16 -- so the two
                        // aliased rows carried IDENTICAL values for all 64 x, and the round trip
                        // reported 0.00% on a 4-bit pattern that could not see its own collision.
                        // A false PASS, in the arm added specifically to cover bw=1.
                        GSMem::WriteP4(buf.data(), 0u, bw, x, y, ((x ^ (y * 5u) ^ (y >> 7u)) & 0x0Fu));
                unsigned long long bad = 0ull, tot = 0ull, dif = 0ull;
                for (uint32_t y = 0u; y < H; ++y)
                    for (uint32_t x = 0u; x < W; ++x)
                    {
                        ++tot;
                        if (GSMem::ReadP4(buf.data(), 0u, bw, x, y) != ((x ^ (y * 5u) ^ (y >> 7u)) & 0x0Fu)) ++bad;
                        if (GSMem::AddrP4(0u, bw, x, y) != GSPSMT4::addrPSMT4(0u, bw, x, y)) ++dif;
                    }
                std::fprintf(stderr,
                    "%c[swiztest] PSMT4 bw=%u %ux%u texels=%llu roundtrip_bad=%llu (%.2f%%)"
                    "  live_vs_closedform_differ=%llu%s%c",
                    10, bw, W, H, tot, bad, 100.0 * (double)bad / (double)tot, dif,
                    ((dif != 0ull || bad != 0ull) && bw >= 2u) ? "  ** UNEXPECTED **"
                        : (bw < 2u ? "  (bw<2: zero page stride -- aliasing and clamp divergence both EXPECTED)"
                                   : ""), 10);
            }
            for (uint32_t bw : {1u, 2u, 4u, 8u})
            {
                const uint32_t W = bw * 64u, H = 256u;   // 12.2333a: declared stride, see above
                std::fill(buf.begin(), buf.end(), 0u);
                for (uint32_t y = 0u; y < H; ++y)
                    for (uint32_t x = 0u; x < W; ++x)
                        GSMem::WriteP8(buf.data(), 0u, bw, x, y, ((x * 7u + y * 13u) & 0xFFu));
                unsigned long long bad = 0ull, tot = 0ull, dif = 0ull;
                for (uint32_t y = 0u; y < H; ++y)
                    for (uint32_t x = 0u; x < W; ++x)
                    {
                        ++tot;
                        if (GSMem::ReadP8(buf.data(), 0u, bw, x, y) != ((x * 7u + y * 13u) & 0xFFu)) ++bad;
                        if (GSMem::AddrP8(0u, bw, x, y) != GSPSMT8::addrPSMT8(0u, bw, x, y)) ++dif;
                    }
                // bw<2 MUST differ: the closed form carries the max(...,1) page-stride clamp that
                // PixelStorageTraits::PageId does not (12.2326). Anywhere else is a real defect.
                std::fprintf(stderr,
                    "[swiztest] PSMT8 bw=%u %ux%u texels=%llu roundtrip_bad=%llu (%.2f%%)"
                    "  live_vs_closedform_differ=%llu%s%c",
                    bw, W, H, tot, bad, 100.0 * (double)bad / (double)tot, dif,
                    ((dif != 0ull || bad != 0ull) && bw >= 2u) ? "  ** UNEXPECTED **"
                        : (bw < 2u ? "  (bw<2: zero page stride -- aliasing and clamp divergence both EXPECTED)"
                                   : ""), 10);
            }
            std::fflush(stderr);
        }
    }
    std::lock_guard<std::mutex> lock(m_mutex);
    m_vram = vram;
    g_ps2xVram = vram;   // S12.1580
    m_vramSize = vramSize;
    ResetUnlocked();
}

void GSCpuBackend::Reset()
{
    std::lock_guard<std::mutex> lock(m_mutex);
    ResetUnlocked();
}

void GSCpuBackend::ResetUnlocked()
{
    m_transfer = {};
    m_transfer.direction = 3u;
    m_transferState = {};
    m_transferState.direction = 3u;
    m_localToHostBuffer.clear();
    m_localToHostReadPos = 0u;
}


// ===== [gsprof] PLAN 12.2217: sampling profiler =====
namespace GSProf {
enum Stage : int {
    kIdle = 0, kSubmit, kSpriteSetup, kSpriteSpan, kTexSample, kWritePixel,
    kTriSetup, kTriSpan, kTransfer, kPresent, kStageCount
};
static const char *kStageName[kStageCount] = {
    "idle/other", "Submit+dispatch", "sprite setup", "sprite span loop", "texture sample",
    "WritePixel", "tri setup", "tri span loop", "VRAM transfer", "present"
};
std::atomic<int> g_stage{kIdle};
std::atomic<uint64_t> g_hist[kStageCount];
std::atomic<bool> g_run{false};

// 12.2271: the ctor/dtor stored to the single shared g_stage atom TWICE PER PIXEL even with the
// profiler off -- the ternary at the call sites chooses the VALUE, not whether the Marker exists.
// Under banding that is two more contended lines per pixel. Skip both stores when disabled; and
// note the save/restore stack is meaningless across N threads anyway (12.2217 already declared this
// profiler invalid for a multithreaded process).
struct Marker {
    int prev;
    bool on;
    explicit Marker(int st) : prev(0), on(g_run.load(std::memory_order_relaxed))
    {
        if (on) { prev = g_stage.load(std::memory_order_relaxed);
                  g_stage.store(st, std::memory_order_relaxed); }
    }
    ~Marker() { if (on) g_stage.store(prev, std::memory_order_relaxed); }
};

inline bool enabled() {
    static const bool on = []() {
        const char *e = std::getenv("PS2X_GSPROF");
        const bool v = (e != nullptr && e[0] != '0');
        if (v) {
            g_run.store(true, std::memory_order_relaxed);
            std::thread([]{
                using namespace std::chrono;
                const auto t0 = steady_clock::now();
                uint64_t n = 0ull;
                while (g_run.load(std::memory_order_relaxed)) {
                    std::this_thread::sleep_for(milliseconds(1));
                    const int st = g_stage.load(std::memory_order_relaxed);
                    if (st >= 0 && st < kStageCount)
                        g_hist[st].fetch_add(1ull, std::memory_order_relaxed);
                    if ((++n % 5000ull) == 0ull) {
                        uint64_t tot = 0ull;
                        for (int i = 0; i < kStageCount; ++i) tot += g_hist[i].load(std::memory_order_relaxed);
                        const double sec = duration_cast<milliseconds>(steady_clock::now()-t0).count()/1000.0;
                        std::fprintf(stderr, "[gsprof] %.0f s, %llu samples:", sec, (unsigned long long)tot);
                        for (int i = 0; i < kStageCount; ++i) {
                            const uint64_t v = g_hist[i].load(std::memory_order_relaxed);
                            if (v) std::fprintf(stderr, "  %s=%.1f%%", kStageName[i], 100.0*(double)v/(double)(tot?tot:1));
                        }
                        std::fprintf(stderr, "\n");
                        std::fflush(stderr);
                    }
                }
            }).detach();
        }
        return v;
    }();
    return on;
}
} // namespace GSProf

void GSCpuBackend::Submit(const GSPrimitiveBatch &batch)
{
    GSProf::Marker _gsm(GSProf::enabled() ? GSProf::kSubmit : GSProf::kIdle);
    // Â§12.1316: THE GEOMETRY BUDGET. `[rastcensus] distinct=13` says this whole run uses thirteen
    // draw-state combinations and exactly ONE non-render-target texture -- absurd for a 3D RPG. The
    // retired chain measured PIXELS; the question that separates "the game submits almost nothing"
    // from "it submits plenty and the rasteriser kills it" is PRIMITIVES. Counted per prim type so a
    // scene made entirely of sprites (post-process quads) is distinguishable from real geometry.
    ++GSInternal::g_primsSubmitted;
    ++GSInternal::g_primsByType[static_cast<uint32_t>(batch.state.prim.type) & 7u];
    // Â§12.1477: WHEN DOES 3D SUBMISSION STOP?
    // Â§Â§12.1475-12.1476 showed the tristrip counter FREEZES at 2,982 within the first ~1,000
    // presents and never moves again, through the title screen, a menu selection and two scene
    // transitions -- while sprites climb to 381,715. A frozen counter has a LAST INCREMENT, and
    // that increment is the event. There are only ~2,982 tristrip batches in an entire run, so
    // logging EVERY one is cheap and the final line names the moment 3D drawing ceases.
    // Prints the running tristrip index, the scene state word (the metric Â§12.1467 established),
    // and the draw state, so the last line is self-describing without cross-referencing.
    // Gated by PS2X_TRISTRIP (default OFF) -- it must not perturb ordinary runs.
    {
        const uint32_t pt = static_cast<uint32_t>(batch.state.prim.type) & 7u;
        // Â§12.1487: the GIF path currently being drained (see ps2_gif_arbiter.cpp).
        // GifPathId: 0=Path1 (VU1/XGKICK), 1=Path2 (DIRECT), 2=Path3 (direct DMA); 0xFF=idle.
        extern std::atomic<uint32_t> g_gifCurrentPath;
        // §12.1498: prefer the CREATION-time stamp (path when this primitive's first vertex was
        // decoded) over the flush-time global -- §12.1497 showed the latter attributes a batch to
        // whatever packet happened to be draining when it completed.
        extern std::atomic<uint32_t> g_gifPathAtVertex0;
        const uint32_t gpath = g_gifPathAtVertex0.load(std::memory_order_relaxed);
        // Â§12.1480: THE SPRITE CENSUS. PS2X_NOCOVER dropped only THREE untextured sprites at
        // fbp=187, so the 29 M-pixel covering pass (Â§12.1472) is not that -- my filter was aimed
        // from arithmetic, not measurement. Sprites are far too numerous to log individually
        // (381,715 in a run), so histogram their DRAW STATE instead: a fixed 24-entry table keyed
        // on (fbp, tme, tbp0, psm), printed periodically. Whatever writes 29 M pixels must be the
        // dominant entry, and then the filter can be aimed at a measured signature.
        if (pt == 6u)
        {
            static const bool s_spr = []() {
                const char *e = std::getenv("PS2X_SPRITECENSUS");
                return e != nullptr && e[0] != '\0' && e[0] != '0';
            }();
            if (s_spr)
            {
                struct SprEnt { uint32_t fbp, tme, tbp0, psm; uint64_t n; };
                static SprEnt s_tab[24] = {};
                static uint32_t s_cnt = 0u;
                static std::atomic<uint64_t> s_tot{0ull};
                const uint32_t fb = batch.state.context.frame.fbp;
                const uint32_t tm = static_cast<uint32_t>(batch.state.prim.tme);
                const uint32_t tb = batch.state.context.tex0.tbp0;
                const uint32_t ps = static_cast<uint32_t>(batch.state.context.tex0.psm);


                uint32_t i = 0u;
                for (; i < s_cnt; ++i)
                    if (s_tab[i].fbp == fb && s_tab[i].tme == tm && s_tab[i].tbp0 == tb && s_tab[i].psm == ps)
                        break;
                if (i == s_cnt && s_cnt < 24u) { s_tab[s_cnt] = SprEnt{fb, tm, tb, ps, 0ull}; ++s_cnt; }
                if (i < s_cnt) ++s_tab[i].n;
                const uint64_t tk = s_tot.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                if ((tk % 40000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[sprites] total=%llu distinct=%u |", (unsigned long long)tk, s_cnt);
                    for (uint32_t j = 0u; j < s_cnt; ++j)
                        std::fprintf(stderr, " p%u/fbp=%u/tme=%u/tbp0=%u/psm=%u:%llu",
                                     gpath, s_tab[j].fbp, s_tab[j].tme, s_tab[j].tbp0, s_tab[j].psm,
                                     (unsigned long long)s_tab[j].n);
                    std::fprintf(stderr, "\n");
                    std::fflush(stderr);
                }
            }
        }
        // PS2 PRIM.PRIM: 3 = triangle, 4 = triangle strip, 5 = triangle fan, 6 = sprite.
        if (pt == 3u || pt == 4u || pt == 5u)
        {
            static const bool s_on = []() {
                const char *e = std::getenv("PS2X_TRISTRIP");
                return e != nullptr && e[0] != '\0' && e[0] != '0';
            }();
            if (s_on)
            {
                static std::atomic<uint64_t> s_n{0ull};
                const uint64_t k = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                // No rdram pointer exists in this backend (verified against
                // include/runtime/gs/gs_cpu_backend.h -- rule vi), so the scene is NOT read here.
                // Both this probe and the `scene=` reporters write to stderr, so the surrounding
                // lines in the same log give the scene by proximity without a cross-file join.
                std::fprintf(stderr,
                             "[tristrip] #%llu path=%u type=%u verts=%u fbp=%u tbp0=%u tme=%u psm=%u\n",
                             (unsigned long long)k, gpath, pt, batch.vertexCount,
                             batch.state.context.frame.fbp, batch.state.context.tex0.tbp0,
                             (unsigned)batch.state.prim.tme,
                             (unsigned)batch.state.context.tex0.psm);
                std::fflush(stderr);
            }
        }
    }
    // Â§12.1479: âš âš  PS2X_NOCOVER -- DIVERGES FROM HARDWARE. NEVER A BASELINE.
    // What else such a quad is: the game wipes the picture this way at the beginning of every round (its last colour, 0 from the start on, with alpha 81 hex), and the shadows of figures are laid on by
    // untextured rectangles over the whole picture. Without them the picture is never wiped.
    // Â§12.1478 proposed a mechanism: the title art IS drawn (2,982 triangles, 81 % textured, into
    // fbp=187 = render target 5984), submission then stops, and every later frame lays a
    // FULL-SCREEN UNTEXTURED quad over the same target (Â§12.1472: tme=0, 29,014,649 px, wrNZ=0).
    // Rule (dccclxxvi) says force the suspect before building sections on it. Dropping exactly
    // those draws tests the mechanism in one run, with no reasoning in between.
    // Filter: untextured (tme=0) SPRITES targeting fbp=187. Triangles are NOT dropped -- 440 of
    // them are also tme=0 and they are part of the artwork burst we want to keep.
    // Declared in advance (rule dcccxxxvi):
    //   the title screen becomes visible -> Â§12.1478's mechanism is CONFIRMED and the question
    //       becomes why that quad is untextured / why it is drawn at all
    //   the screen stays flat but changes colour -> the quad is one of several covering passes
    //   the screen goes black or unchanged -> the covering hypothesis is wrong and Â§12.1478 is
    //       over-read; the artwork must be being lost some other way
    {
        static const bool s_noCover = []() {
            const char *e = std::getenv("PS2X_NOCOVER");
            return e != nullptr && e[0] != '\0' && e[0] != '0';
        }();
        if (s_noCover &&
            (static_cast<uint32_t>(batch.state.prim.type) & 7u) == 6u &&   // sprite
            batch.state.prim.tme == 0u &&
            batch.state.context.frame.fbp == 187u)
        {
            static std::atomic<uint64_t> s_dropped{0ull};
            const uint64_t dk = s_dropped.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            // Â§12.1480: the previous gate was `dk <= 3 || dk % 20000 == 0`, which reports exactly
            // three lines for any run shorter than 20,000 drops -- and I read that as "three
            // events". Print often enough that the count is READ, not inferred (rule cmxiii).
            if (dk <= 3ull || (dk % 500ull) == 0ull)
                std::fprintf(stderr,
                             "[nocover] dropped #%llu untextured sprite -> fbp=187"
                             "   (DIVERGES FROM HARDWARE)\n", (unsigned long long)dk);
            return;
        }
    }
    std::lock_guard<std::mutex> lock(m_mutex);
    if (!m_vram || batch.vertexCount == 0u)
        return;
    DrawPrimitive(batch);
}

void GSCpuBackend::Flush()
{
    // CPU backend is immediate. GPU backends may submit command buffers here.
}

void GSCpuBackend::TextureFlush()
{
    // CPU texture reads are coherent with local memory. Future cached/GPU
    // backends use this boundary to invalidate texture views.
}

void GSCpuBackend::Sync(GSSyncReason)
{
    // CPU backend is immediate. GPU backends may wait on fences/readbacks here.
}

uint32_t GSCpuBackend::ReadVram(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const
{
    std::lock_guard<std::mutex> lock(m_mutex);
    return ReadVramUnlocked(psm, base, bw, x, y);
}

uint32_t GSCpuBackend::ReadVramUnlocked(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const
{
    if (!m_vram)
        return 0u;
    // ===== PLAN 12.2234: BYPASS THE INDIRECT CALL FOR THE HOT FORMAT =====
    // 12.2233 measured 283 ns/pixel against a 3.49 ns budget. This function is reached ~7x per
    // pixel -- four bilinear taps (:5600-5610), the framebuffer read (:3576) and two Z reads
    // (:3637/:3641) -- and every one of them is an INDIRECT call through m_readVramFuncs, which
    // costs a mispredictable branch AND blocks inlining of the swizzle address arithmetic.
    // The texture probes report psm=0 (PSMCT32) throughout, so a direct call on that one format
    // turns 7 indirect calls per pixel into 7 inlinable ones. Behaviour is unchanged: this is the
    // same function the table holds for psm 0 (:1133).
    // 12.2246: off switch so one binary can A/B the fast path (see the header note).
    static const bool s_noFastPsm = []() {
        const char *e = std::getenv("PS2X_NOFASTPSM");
        return e != nullptr && e[0] != '0';
    }();
    // ===== PLAN 12.2259: EXTEND THE BYPASS TO THE FORMATS THAT DOMINATE =====
    // 12.2258 measured the psm==0 direct call at 6.5% on a clean factorial. It covers PSMCT32 only,
    // which 12.2247 measured at 24-48% of texture samples. PSMT8 (44-63%) and PSMT4 (13-16%) still
    // take the indirect m_readVramFuncs[psm] dispatch on every access. Same construction, same
    // safety argument: gs_types.h:25-26 give GS_PSM_T8=19 and GS_PSM_T4=20, :1149/:1153 map exactly
    // those indices to ReadP8/ReadP4, and each index is written once and never reassigned -- so a
    // direct call is the same function the table holds, with the same & 0x3F mask.
    if (!s_noFastPsm)
    {
        switch (psm & 0x3Fu)
        {
        case 0u:  return GSMem::ReadCT32(m_vram, base, bw, x, y);
        case 19u: return GSMem::ReadP8(m_vram, base, bw, x, y);
        case 20u: return GSMem::ReadP4(m_vram, base, bw, x, y);
        default:  break;
        }
    }
    return m_readVramFuncs[psm & 0x3Fu](m_vram, base, bw, x, y);
}

void GSCpuBackend::WriteVram(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t value)
{
    std::lock_guard<std::mutex> lock(m_mutex);
    WriteVramUnlocked(psm, base, bw, x, y, value);
}

// Ãƒâ€šÃ‚Â§12.1202: THE POSITIVE CONTROL FOR EVERY "VRAM IS EMPTY" CLAIM (rule dccxli).
// Every path that puts a pixel into local memory funnels through WriteVramUnlocked -- raster,
// upload, local-to-local. These counters make "the buffer is empty" and "nothing has been drawn"
// distinguishable in ONE line, which is precisely what Ã‚Â§12.1200/Ã‚Â§12.1201 could not do. They stay
// unconditional so no env gate can accidentally disarm the control.
//
// Ã‚Â§12.1284: the ORIGINAL comment here claimed "a relaxed increment is noise next to the per-pixel
// work". That was a performance assertion made without a measurement, and it was wrong. This path
// runs 13.8 MILLION times per second (2.36 M writes per frame, 8.2x the framebuffer), so two
// fetch_add's cost ~27.6 M lock-prefixed RMWs/s = 14-55 % of the single pegged core.
//
// The fix keeps the counters and their always-on guarantee but drops the bus lock: a relaxed
// load + relaxed store is NOT a read-modify-write, so it compiles to a plain mov/inc/mov with no
// `lock` prefix. These are atomics, so this is well-defined and race-free in the UB sense; the
// only cost is that a concurrent writer can lose an update. For a diagnostic counter whose job is
// to distinguish "billions" from "zero", an occasional lost increment is irrelevant -- and per
// Ã‚Â§12.1281 one thread does 91 % of all work, so contention is near-nil in practice.
namespace GSInternal
{
    std::atomic<uint64_t> g_vramWrites{0ull};
std::atomic<uint64_t> g_primCount{0ull};
std::atomic<uint64_t> g_pixCount{0ull};

    // ===== PLAN 12.2271: BATCHED COUNTERS FOR THE BANDED RASTERISER =====
    // g_pixCount, g_gsColorWrites and g_gsDepthWrites were `lock xadd` on three shared cachelines
    // ONCE PER PIXEL. Single-threaded that is a few cycles; with 16 band workers it is a serialised
    // bus, and the 12.2265 scaling test would have measured the contention and blamed band
    // imbalance. Accumulate per-thread, flush every 4096. Worst-case lag is 4096 pixels per thread
    // against ~4.7 M per present -- under 0.1% at a report boundary, and the counters remain exact
    // in the long run because every thread flushes its remainder as it crosses the threshold.
    // 12.2281: the first draft flushed only at 4096 and never otherwise, so ANY run with fewer than
    // 4096 VRAM writes reported exactly ZERO -- the rule dccxli positive control ("is the buffer
    // empty, or was nothing drawn?") would read identically to the failure it exists to exclude.
    // Delay is acceptable; truncation-to-zero is not. Each counter now keeps a registry of its
    // per-thread residuals so a reader can force a flush before sampling.
    // 12.2327: MONOTONIC RESIDUAL + DELTA FLUSH. Supersedes 12.2324, which was a bad trade.
    //
    // 12.2271 left the residual a plain uint64_t that FlushBatched zeroed under the registry mutex
    // while the owner did ++local / local = 0 unlocked -- a real race on the denominator of every
    // ns/px figure. 12.2324 "fixed" it by making the slot std::atomic and using fetch_add/exchange
    // on BOTH sides. That is conservation-correct and it is the wrong fix: fetch_add and exchange
    // are read-modify-writes, and on x86-64 an RMW carries a LOCK prefix no matter what memory
    // order is requested. relaxed does not buy a cheaper instruction. So 12.2324 put 3-5 lock-
    // prefixed RMWs back on the per-pixel path -- the exact instruction class 12.1284 MEASURED at
    // 14-55% of a pegged core and 12.2271 existed to remove. It paid ~14-55% of a core to fix an
    // error bounded at ~1.4% worst case and ~0 in practice.
    //
    // The owner needs no atomicity. Only the flush does. So: the residual is MONOTONIC -- the owner
    // only ever increments it and NEVER resets it -- and the flusher publishes deltas against a
    // lastSeen it alone owns. The hot path becomes a relaxed load, an add, and a relaxed store:
    // plain mov/add/mov on x86-64, no lock prefix, which is what the pre-12.2324 code compiled to.
    // Conservation is exact because the counter is monotonic and 64-bit: every increment is seen by
    // exactly one delta, and a delta can be neither lost nor double-counted.
    //
    // 12.2327 also closes the write-after-free 12.2324 did not: &local is the address of a
    // thread_local pushed into a process-lifetime registry with no unregister path. ps2_runtime.cpp
    // runs the guest on a gameThread which owns band 0's residual; the present loop only re-checks
    // gameThreadFinished at the TOP of an iteration, so a FlushBatched can run after that thread's
    // TLS is freed. Registration is now RAII: the destructor folds the final delta and marks the
    // entry dead under the mutex, so the registry never holds a pointer to a dead thread's TLS.
    // 12.2330: NO POINTER-TO-COUNTER MEMBER. 12.2282 templated BumpBatched on `auto` to fix an
    // LP64 mismatch (uint64_t is `unsigned long` there, while several of these globals are declared
    // `unsigned long long`, so a fixed std::atomic<unsigned long long>* parameter was a hard error
    // off MSVC). It moved the same mismatch two lines down into this struct member and called it
    // fixed -- BumpBatched<&g_pixCount> passes a std::atomic<uint64_t>* into a
    // std::atomic<unsigned long long>* field, so the file still breaks on LP64, and breaks on SOME
    // instantiations and not others depending on how each global happens to be declared.
    // Type-erasing the fold removes the member entirely: the counter's type stays inside the
    // template, where it is always correct by construction.
    struct BatchResidual
    {
        void (*fold)(uint64_t);
        std::atomic<uint64_t> *slot;
        uint64_t lastSeen;
        bool dead;
    };
    template <auto G>
    inline void FoldIntoG(uint64_t d) { G->fetch_add(d, std::memory_order_relaxed); }
    inline std::vector<BatchResidual> &BatchRegistry()
    {
        // 12.2516: immortal, like BandRegistry. 12.2511 made BatchRegistryMutex immortal and left
        // THIS vector destructible -- the same defect class, one object over, and the one whose
        // registrar has no bounds check. Every worker reaches it via WritePixel -> BumpBatched.
        static std::vector<BatchResidual> *regp = new std::vector<BatchResidual>();
        std::vector<BatchResidual> &reg = *regp;
        return reg;
    }
    // 12.2511: immortal for the same reason as BandRegistryMutex -- BumpBatched touches this from
    // WritePixel on worker threads, so its registrar's destructor runs during thread exit.
    inline std::mutex &BatchRegistryMutex()
    {
        static std::mutex *m = new std::mutex();
        return *m;
    }
    // Fold one entry's outstanding delta. Caller MUST hold BatchRegistryMutex.
    inline void FoldLocked(BatchResidual &r)
    {
        if (r.dead || r.slot == nullptr || r.fold == nullptr) return;
        const uint64_t cur = r.slot->load(std::memory_order_relaxed);
        if (cur != r.lastSeen)
        {
            r.fold(cur - r.lastSeen);
            r.lastSeen = cur;
        }
    }
    // RAII registration: folds and unregisters when the owning thread exits (12.2327).
    struct BatchRegistrar
    {
        std::size_t idx;
        BatchRegistrar(void (*fold)(uint64_t), std::atomic<uint64_t> *slot)
        {
            std::lock_guard<std::mutex> lk(BatchRegistryMutex());
            idx = BatchRegistry().size();
            BatchRegistry().push_back(BatchResidual{fold, slot, 0ull, false});
        }
        ~BatchRegistrar()
        {
            std::lock_guard<std::mutex> lk(BatchRegistryMutex());
            if (idx >= BatchRegistry().size()) return;   // 12.2516, as ~BandRegistrar has
            BatchResidual &r = BatchRegistry()[idx];
            FoldLocked(r);
            r.slot = nullptr;
            r.fold = nullptr;
            r.dead = true;
        }
    };
    // 12.2282: templated on `auto`, not std::atomic<uint64_t>*. On LP64 uint64_t is `unsigned long`
    // while these globals are declared `unsigned long long`, so the fixed pointer type was a hard
    // mismatch off MSVC -- a portability defect introduced by the edit that fixed one.
    template <auto G>
    inline void BumpBatched()
    {
        static thread_local std::atomic<uint64_t> local{0ull};
        static thread_local BatchRegistrar reg(&FoldIntoG<G>, &local);
        (void)reg;
        // No RMW. Relaxed load + store is plain mov on x86-64; the owner is the only incrementer,
        // and the flusher never writes this slot.
        local.store(local.load(std::memory_order_relaxed) + 1ull, std::memory_order_relaxed);
    }
    // Fold every live thread's outstanding delta into its global. Called at the [hostfps] report so
    // the counters are exact when read, not merely exact in the long run.
    inline void FlushBatched()
    {
        std::lock_guard<std::mutex> lk(BatchRegistryMutex());
        for (BatchResidual &r : BatchRegistry()) FoldLocked(r);
    }

std::atomic<uint64_t> g_vsyncTickMirror{0ull};
    std::atomic<uint64_t> g_presentTick{0ull};   // 12.2342a: real presents, for probe pacing

// ===== PLAN 12.2292: WHERE IS THE 39% SERIAL FRACTION? =====
// 12.2291 measured s = 0.387 from the N=1..16 speedup curve. One timer around the whole of
// DrawPrimitive separates the candidates: if it accounts for ~61% of wall the serial part is
// OUTSIDE it (guest EE / VIF / Present); if ~100%, the serial part is the per-primitive setup
// replicated N times INSIDE it. 217 calls/present x ~40 ns = ~9 us against a ~231 ms frame.
std::atomic<unsigned long long> g_drawPrimNs{0ull};
// 12.2293: time spent in the SCANLINE LOOPS specifically. DrawPrimitive minus this is per-primitive
// setup -- the quantity 12.2292 identified by elimination and 12.2281 wrongly dismissed. Measured
// directly rather than inferred: ~217 primitives x N bands clock pairs per present (~70 us at N=8
// against a ~231 ms frame).
std::atomic<unsigned long long> g_spanNs{0ull};

// ===== PLAN 12.2265: BANDED PARALLEL RASTERISATION =====
// 12.2251b: a frame is dominated by per-pixel work (slope ~116 ns/px). 12.2250: the only lever large
// enough for the 39-43x requirement is 16 cores x AVX2. 12.2260 fixed the decomposition:
//
//   worker k owns the half-open ROW BAND [k*H/N, (k+1)*H/N) and runs the SAME primitive stream,
//   intersecting each primitive's y-range with its own band.
//
// Bands are disjoint in y, so every pixel is written by exactly one worker; within a worker,
// primitives run in submission order. Each pixel therefore sees the identical write sequence it sees
// today, so the output is BIT-IDENTICAL by construction of the partition -- not by empirical check.
// That matters because the GS is order-dependent (blend, Z, DATE, FBMSK all depend on submission
// order at each pixel), which is exactly what naive per-primitive threading would break.
//
// Default N = 1: the band stays wide open, the three clamps fold away, and no thread is created.
namespace GSBand
{
    // 12.2286: per-band pixel accounting. 12.2260 and 12.2265 both pre-registered this as the FIRST
    // thing to measure if scaling disappointed, before any dynamic scheduling is added. N=8 delivers
    // 2.2-2.6x where 5-7x was expected; if the bands are balanced the fault is overhead, and if they
    // are not it is geometry. Do not tune blind.
    enum { kMaxBands = 64 };
    thread_local int t_bandIndex = -1;
    // 12.2288: thread_local, NOT an atomic array. As std::atomic<unsigned long long>[64] the first
    // eight counters share ONE 64-byte cacheline, so at N=8 every worker hammered the same line on
    // every pixel -- textbook false sharing, introduced by the diagnostic measuring the thing it
    // was destroying. 12.2286 flagged the cost and underestimated it by assuming per-counter
    // separation. Per-thread storage removes the sharing entirely; the report sums the residuals
    // the same way FlushBatched does.
    // 12.2328: same treatment as 12.2327's BatchResidual, for the same two defects.
    // (a) RACE: `++tally.n` here was plain and unlocked while the [bandbal] report did a
    //     non-atomic read-then-zero (`t->n = 0ull`) of another thread's LIVE counter. Bit-for-bit
    //     the bug 12.2324/12.2327 fixed for BatchResidual -- and on the counter backing [bandbal],
    //     which 12.2286 pre-registered as the FIRST instrument to consult if scaling disappointed.
    //     It is the evidence base for the 2.2-2.6x measured against 5-7x ideal.
    // (b) DANGLING TLS: `&tally` went into a process-lifetime registry with no unregister path.
    // Monotonic counter + delta read, so the hot path stays a relaxed load/store (plain mov on
    // x86-64, NO lock prefix -- see 12.2327 for why fetch_add would be the wrong instrument here).
    struct BandTally { std::atomic<unsigned long long> n{0ull}; std::atomic<int> band{-1}; };
    struct BandEntry { BandTally *t; unsigned long long lastSeen; bool dead; };
    // ===== PLAN 12.2511: IMMORTAL. A STATIC A THREAD TOUCHES WHILE EXITING MUST NEVER BE DESTROYED.
    // A reproduced shutdown deadlock (6/6 in a minimal repro, 0/6 with this fix) worked like this:
    // ThePool()'s `static Pool p` is constructed at the FIRST BANDED DRAW; BandRegistry() and
    // BandRegistryMutex() are constructed either by the first worker pixel (during that same Run)
    // or by the present-100 [hostfps] report, whichever comes first. atexit runs in REVERSE
    // construction order, so when the pool wins the race the registry is destroyed BEFORE ~Pool.
    // ~Pool then joins the workers; each exiting worker runs its thread_local ~BandRegistrar, which
    // takes BandRegistryMutex and indexes a vector whose _Myfirst is already null -> access
    // violation INSIDE the mutex -> the faulting worker never releases it -> the next worker blocks
    // -> join() never returns -> std::exit never completes.
    //
    // The intermittency was never luck about threads: it is decided by whether the guest had drawn
    // a primitive before host present 100, which is why it correlated perfectly with the elevated
    // tick count (a slow host loop lets the guest advance further per present). 12.2507a's "0 of 8
    // hung, deadlock speculation withdrawn" was eight samples of the SAFE branch -- running
    // back-to-back on a quiet machine is exactly the condition that produces the safe order.
    //
    // Leaking is the fix, not a workaround: an ordering hack re-breaks the moment a call site moves.
    inline std::vector<BandEntry> &BandRegistry()
    { static std::vector<BandEntry> *r = new std::vector<BandEntry>(); return *r; }
    inline std::mutex &BandRegistryMutex() { static std::mutex *m = new std::mutex(); return *m; }
    // Deltas from threads that exited between reports. Guarded by BandRegistryMutex.
    inline unsigned long long *BandRetired()
    {
        static unsigned long long r[kMaxBands] = {};
        return r;
    }
    // Fold one entry's outstanding delta into `out` (or into the retired pool). Caller holds mutex.
    inline unsigned long long FoldBandLocked(BandEntry &e, unsigned long long *per)
    {
        if (e.dead || e.t == nullptr) return 0ull;
        const unsigned long long cur = e.t->n.load(std::memory_order_relaxed);
        const unsigned long long d = cur - e.lastSeen;
        e.lastSeen = cur;
        if (d != 0ull && per != nullptr)
        {
            const int b = e.t->band.load(std::memory_order_relaxed);
            if (b >= 0 && b < kMaxBands) per[b] += d;
        }
        return d;
    }
    struct BandRegistrar
    {
        std::size_t idx;
        explicit BandRegistrar(BandTally *t)
        {
            std::lock_guard<std::mutex> lk(BandRegistryMutex());
            idx = BandRegistry().size();
            BandRegistry().push_back(BandEntry{t, 0ull, false});
        }
        ~BandRegistrar()
        {
            std::lock_guard<std::mutex> lk(BandRegistryMutex());
            if (idx >= BandRegistry().size()) return;   // 12.2511: belt and braces
            BandEntry &e = BandRegistry()[idx];
            FoldBandLocked(e, BandRetired());   // so an exiting thread's tail is not lost
            e.t = nullptr;
            e.dead = true;
        }
    };
    inline void CountBandPixel(int band)
    {
        static thread_local BandTally tally;
        static thread_local BandRegistrar reg(&tally);
        (void)reg;
        tally.band.store(band, std::memory_order_relaxed);
        tally.n.store(tally.n.load(std::memory_order_relaxed) + 1ull, std::memory_order_relaxed);
    }
    // 12.2295: X-BANDS. 12.2294 measured the average primitive at 640x38 -- WIDER than the
    // framebuffer band height, so a y-band split leaves it inside a single band and idles
    // 7 of 8 workers. Splitting by COLUMN fits the geometry: a 640-wide primitive covers
    // every x-band. Alignment: columnTable4 puts the two nibbles of a P4 byte at (0,0) and
    // (4,2), differing in BOTH axes, so x-bands are snapped to the 32-px column width for
    // the same reason y-bands are snapped to 32 rows (12.2281/12.2287).
    thread_local int t_bandX0 = INT_MIN;
    thread_local int t_bandX1 = INT_MAX;
    thread_local int t_bandY0 = INT_MIN;
    thread_local int t_bandY1 = INT_MAX;

    // 12.2295: which axis to partition. Default X -- 12.2294 measured primitives at 640x38, so a
    // y-split leaves them inside one band. PS2X_BAND_AXIS=y restores the 12.2265 behaviour for A/B.
    inline bool BandByX()
    {
        static const bool byX = []() {
            const char *e = std::getenv("PS2X_BAND_AXIS");
            // 12.2296: default Y. X-banding was tried (12.2295) on the theory that 640x38
            // primitives fit one y-band, and measured 1.21-1.40x against Y's 2.48-3.75x -- WORSE
            // despite better band balance. Opt in with PS2X_BAND_AXIS=x.
            return (e != nullptr && (e[0] == 'x' || e[0] == 'X'));
        }();
        return byX;
    }

    inline int Threads()
    {
        static const int n = []() {
            const char *e = std::getenv("PS2X_RASTER_THREADS");
            int v = (e != nullptr) ? std::atoi(e) : 1;
            if (v < 1) v = 1;
            if (v > 64) v = 64;
            if (v > 1)
            {
                std::fprintf(stderr, "[band] banded rasteriser ENABLED: %d workers\n", v);
                std::fflush(stderr);
            }
            return v;
        }();
        return n;
    }

    // A persistent pool. Fork/join per primitive is ~1-2 us against ~220 primitives per present,
    // i.e. ~0.4 ms against 547 ms (0.07%, 12.2260). A per-FRAME dispatch would be cheaper still but
    // would require capturing GS state per primitive, which is the complexity this design avoids.
    class Pool
    {
    public:
        explicit Pool(int n) : m_n(n)
        {
            for (int i = 1; i < n; ++i)
                m_workers.emplace_back([this, i]() { WorkerLoop(i); });
        }
        ~Pool()
        {
            { std::lock_guard<std::mutex> lk(m_m); m_stop = true; }
            m_stopAtomic.store(true, std::memory_order_release);   // 12.2294
            m_cv.notify_all();
            for (auto &t : m_workers) if (t.joinable()) t.join();
        }
        // Run fn on every band. Band 0 runs on the calling thread so a 1-worker pool is free.
        // 12.2284: partition [yLo, yHi], not [0, height). Bands over the 11-bit maximum meant that
        // with a 448-row framebuffer and N=8, six of eight workers owned rows 512-2047 and
        // rasterised nothing -- measured 1.12x where 5-7x was pre-registered. The scissor is the
        // region the guest can actually draw into and is known at dispatch.
        void Run(const std::function<void()> &fn, int yLo, int yHi, int xLo, int xHi)
        {
            {
                // 12.2271: publish INSIDE the lock. It was race-free only by accident of sequencing
                // before the guard's release; moving notify_all up, or hoisting the store, would
                // have broken it silently.
                std::lock_guard<std::mutex> lk(m_m);
                m_fn = &fn; m_yLo = yLo; m_yHi = yHi; m_xLo = xLo; m_xHi = xHi;
                { // 12.2516: clear at dispatch ENTRY. It was consumed only on the !err path, so
                  // an exception from dispatch K where band 0 ALSO threw stayed in the member and
                  // was rethrown on K+1 -- attributed to the wrong primitive.
                    std::lock_guard<std::mutex> elk(m_errM);
                    m_workerErr = nullptr;
                }
                m_pendingAtomic.store(m_n - 1, std::memory_order_relaxed);
                m_pending = m_n - 1;
                ++m_gen;
                // 12.2294: release AFTER the payload so a spinning worker that observes the new
                // generation is guaranteed to see m_fn/m_yLo/m_yHi.
                m_genAtomic.store(m_gen, std::memory_order_release);
            }
            m_cv.notify_all();
            // 12.2271: if band 0 throws we must STILL join the workers before unwinding -- they are
            // executing through m_fn, which points at a std::function temporary in the caller's
            // frame. Returning early destroys it under them (use-after-free) and leaves the next
            // Run() overwriting m_fn/m_pending mid-generation.
            std::exception_ptr err;
            try { RunBand(0); } catch (...) { err = std::current_exception(); }
            {
                // 12.2294: spin on the completion count. Bands are short (a few hundred us) so the
                // caller is never parked for long, and this removes the second CV round trip.
                // 12.2511: a worker that returns on m_stopAtomic never reaches the fetch_sub, so
                // m_pendingAtomic never hits 0 and this spin would burn a core forever. Any Run
                // issued after ~Pool does the same unconditionally.
                unsigned spins = 0u;
                while (m_pendingAtomic.load(std::memory_order_acquire) != 0)
                {
                    if (m_stopAtomic.load(std::memory_order_acquire)) break;
                    if (++spins < 200000u) { YieldProcessor(); continue; }
                    std::this_thread::yield();
                }
            }
            // 12.2513: a worker's exception reaches the caller too, after the join, exactly as
            // band 0's does. Band 0 wins if both threw -- it is the caller's own band.
            if (!err)
            {
                std::lock_guard<std::mutex> elk(m_errM);
                if (m_workerErr) { err = m_workerErr; m_workerErr = nullptr; }
            }
            if (err) std::rethrow_exception(err);
        }
    private:
        std::mutex m_errM;                 // 12.2513: guards m_workerErr
        std::exception_ptr m_workerErr;    // first exception raised on any worker band

        void RunBand(int k)
        {
            // 12.2281: band boundaries are SNAPPED TO A MULTIPLE OF 32 ROWS.
            // PixelStorageTraits<P4>::Write is a non-atomic read-modify-write of a byte holding TWO
            // nibbles, and per columnTable4 those two nibbles belong to rows differing in y. If a
            // band boundary falls between them, two workers RMW the same byte and one update is
            // lost -- silently, and only for thread counts whose boundaries are not already aligned
            // (N=3,5,6,7,9... ; N=16 over 2048 rows happens to give multiples of 128 and is safe).
            // Snapping makes every N safe rather than relying on that coincidence. 32 also covers
            // the 8x8 CT32 block and the 16-row P4 column, so no storage granule straddles a band.
            // Cost: the last band absorbs the remainder, so loads differ by at most 31 rows.
            // 12.2284: bands now span the scissor [m_yLo, m_yHi] rather than [0, height).
            // Boundaries stay snapped to 32 rows (12.2281: PSMT4 shares a byte across rows), and
            // the snap is applied to the OFFSET from m_yLo so alignment is preserved wherever the
            // scissor starts.
            // 12.2287: snap in ABSOLUTE row numbers, not in the offset from m_yLo. The 12.2281
            // PSMT4 hazard is about absolute rows -- two nibbles of one byte belong to rows that
            // differ in y -- so a boundary must be a multiple of 32 in absolute terms. Snapping the
            // OFFSET only works when m_yLo happens to be 32-aligned: with a scissor starting at
            // y0=10 the offset form yields boundaries at 106/234/330, none 32-aligned, and the
            // hazard returns silently.
            // Band 0 starts at m_yLo unsnapped, which is safe: rows below the scissor are never
            // drawn, so the partial 32-row group at the top belongs entirely to band 0.
            const long long span = (long long)m_yHi - m_yLo + 1;
            auto snapAbs = [](long long v) -> long long { return (v / 32) * 32; };
            const int lo = (k == 0) ? m_yLo
                                    : (int)snapAbs((long long)m_yLo + (long long)k * span / m_n);
            const int hi = (k + 1 == m_n)
                             ? m_yHi
                             : (int)(snapAbs((long long)m_yLo + (long long)(k + 1) * span / m_n) - 1);
            // 12.2266: restore on ANY exit. WritePixel's callers can throw (EeDispatcherTransfer
            // propagates through the GS path), and a leaked band would silently clip every
            // subsequent primitive on this thread to one strip -- a corruption that looks like a
            // rasteriser bug, not a threading bug.
            struct Restore { ~Restore() { GSBand::t_bandY0 = INT_MIN; GSBand::t_bandY1 = INT_MAX;
                                          GSBand::t_bandX0 = INT_MIN; GSBand::t_bandX1 = INT_MAX; } } guard;
            GSBand::t_bandIndex = k;   // 12.2286
            if (GSBand::BandByX())
            {
                // 12.2295: partition columns instead of rows; y stays wide open.
                GSBand::t_bandY0 = INT_MIN; GSBand::t_bandY1 = INT_MAX;
                const long long xs = (long long)m_xHi - m_xLo + 1;
                auto snapX = [](long long v) -> long long { return (v / 32) * 32; };
                GSBand::t_bandX0 = (k == 0) ? m_xLo
                                            : (int)snapX((long long)m_xLo + (long long)k * xs / m_n);
                GSBand::t_bandX1 = (k + 1 == m_n)
                                     ? m_xHi
                                     : (int)(snapX((long long)m_xLo + (long long)(k + 1) * xs / m_n) - 1);
                (*m_fn)();
                return;
            }
            GSBand::t_bandX0 = INT_MIN; GSBand::t_bandX1 = INT_MAX;
            GSBand::t_bandY0 = lo;
            GSBand::t_bandY1 = hi;
            (*m_fn)();
        }
        void WorkerLoop(int k)
        {
            unsigned long long seen = 0ull;
            for (;;)
            {
                // ===== PLAN 12.2294: SPIN, DO NOT BLOCK =====
                // 12.2293 measured 647 us per primitive of fork/join + idle -- 216x the ~3 us
                // 12.2288 assumed, and the entire 2.6x ceiling. With ~217 dispatches per present a
                // condition_variable round trip (park, kernel wake, reschedule) is far too slow.
                // Spin on the generation counter with a pause hint, then fall back to the CV after
                // a bounded number of iterations so an idle port does not burn 16 cores.
                {
                    unsigned spins = 0u;
                    for (;;)
                    {
                        const unsigned long long g = m_genAtomic.load(std::memory_order_acquire);
                        if (m_stopAtomic.load(std::memory_order_acquire)) return;
                        if (g != seen) { seen = g; break; }
                        if (++spins < 20000u) { YieldProcessor(); continue; }
                        std::unique_lock<std::mutex> lk(m_m);
                        m_cv.wait_for(lk, std::chrono::milliseconds(1), [&]() {
                            return m_stop || m_genAtomic.load(std::memory_order_relaxed) != seen; });
                        if (m_stop) return;
                        spins = 0u;
                    }
                }
                // 12.2271: an exception out of RunBand would escape the thread function
                // (std::terminate) AND leave m_pending non-zero, hanging Run() forever.
                // EeDispatcherTransfer propagates through this path, so this is not hypothetical.
                // 12.2513: CAPTURE it, do not discard it. The catch itself is required -- the note
                // above is right that an escaping exception calls std::terminate and leaves
                // m_pending non-zero -- but swallowing it makes N>1 SEMANTICALLY DIFFERENT from
                // N=1, where band 0's exception is rethrown to the caller (:1953). At N=8 an
                // EeDispatcherTransfer raised on 7 of 8 bands simply vanished. No VRAM comparison
                // can detect that, which is why the band harness passed it byte-identically.
                try { RunBand(k); }
                catch (...)
                {
                    std::lock_guard<std::mutex> elk(m_errM);
                    if (!m_workerErr) m_workerErr = std::current_exception();
                }
                m_pendingAtomic.fetch_sub(1, std::memory_order_acq_rel);   // 12.2294
            }
        }
        int m_n;
        std::vector<std::thread> m_workers;
        std::mutex m_m;
        std::condition_variable m_cv, m_done;
        bool m_stop = false;
        int m_pending = 0;
        unsigned long long m_gen = 0ull;
        std::atomic<unsigned long long> m_genAtomic{0ull};   // 12.2294
        std::atomic<int> m_pendingAtomic{0};
        std::atomic<bool> m_stopAtomic{false};
        const std::function<void()> *m_fn = nullptr;
        int m_yLo = 0;
        int m_yHi = 0;
        int m_xLo = 0;
        int m_xHi = 0;
    };

    inline Pool &ThePool()
    {
        // 12.2516: IMMORTAL. ~Pool's join is the thing that hangs, and 12.2511's m_stopAtomic break
        // in Run() made it worse: Run can now return while workers still execute (*m_fn)(), which
        // points at a std::function temporary in the caller's frame -- verbatim the use-after-free
        // the join exists to prevent. A pool that is never destroyed has no join at exit and no
        // window in which m_m/m_cv/m_errM can be destroyed under a worker. The OS reclaims the
        // threads. This is what 12.2511's own rule required and did not apply to itself.
        static Pool *p = new Pool(Threads());
        return *p;
    }
}

    std::atomic<uint64_t> g_vramWritesNonZero{0ull};
    std::atomic<uint64_t> g_vramWriteNullDrops{0ull};

    // Lock-free, non-atomic-RMW bump. See the note above for why this is safe and why it matters.
    static inline void BumpRelaxed(std::atomic<uint64_t> &c)
    {
        c.store(c.load(std::memory_order_relaxed) + 1ull, std::memory_order_relaxed);
    }

    // Ã‚Â§12.1286: ATTRIBUTION. Ã‚Â§12.1284 measured 2.36 M VRAM writes per frame (8.2x the framebuffer)
    // but could not say WHICH subsystem issues them, and Ã‚Â§12.1285's lesson is that the arithmetic
    // "fitting" a guess (8.22 ~ 4 clears of colour+depth) is not evidence. Rather than edit all 14
    // call sites, each producer sets a file-static category and WriteVramUnlocked bins by it. A
    // file-static keeps this inside one .cpp -- a member would touch the header and force a
    // ~9,000-TU rebuild. Single-threaded per Ã‚Â§12.1281, so no synchronisation is needed.
    enum WrCat : uint32_t { WR_OTHER = 0, WR_RASTER, WR_UPLOAD, WR_L2L, WR_CLEAR, WR_PRESENT, WR_COUNT };
    static const char *const kWrCatName[WR_COUNT] = {"other", "raster", "upload", "l2l", "clear", "present"};
    // 12.2266: thread_local, not static. WrCatScope sets this on EVERY WritePixel, so under
    // 12.2265's banded rasteriser N workers would write one non-atomic word concurrently. It is a
    // marker for "what is THIS thread doing", so per-thread is also the correct semantics, not just
    // the safe one.
    thread_local uint32_t g_wrCat = WR_OTHER;
    // 12.2266: likewise thread_local. These are 12.1291 diagnostic totals; under banding each
    // worker keeps its own and the reported figures become per-thread rather than global. That is
    // a documented loss of a DIAGNOSTIC, not of the 12.1202 positive control (g_vramWrites /
    // g_vramWritesNonZero remain unconditional relaxed atomics and stay global).
    thread_local uint64_t g_wrByCat[WR_COUNT] = {0ull, 0ull, 0ull, 0ull, 0ull, 0ull};

    // Sets the category for the dynamic extent of a producer, restoring the previous value so that
    // nesting (e.g. a present that internally uploads) attributes to the innermost producer rather
    // than silently mislabelling everything after the first nested call.
    struct WrCatScope
    {
        uint32_t prev;
        explicit WrCatScope(uint32_t c) : prev(g_wrCat) { g_wrCat = c; }
        ~WrCatScope() { g_wrCat = prev; }
    };

    // Ã‚Â§12.1289: upload destination census. Keyed on the full (dbp,dbw,dpsm) triple rather than dbp
    // alone, because Ã‚Â§12.1288's live suspicion is a WIDTH/FORMAT mismatch between where the data is
    // written and how the sampler reads it -- keying on dbp only would hide exactly that.
    // A fixed 96-entry table with linear search, NOT a std::map: this runs once per uploaded word
    // (325,632 per frame, Ã‚Â§12.1286), so an allocation or a lock here would distort the very cost
    // Ã‚Â§12.1285 was measuring. No mutex -- Ã‚Â§12.1281 established one thread does all of this. Distinct
    // destinations are few (Ã‚Â§12.1288 saw ~14), so a short linear scan stays in L1.
    // Ã‚Â§12.1291: keyed on (CATEGORY, dbp, dbw, dpsm). The category is in the key because Ã‚Â§12.1289
    // asserted "nothing writes 15488 -- not upload, not raster" while only the UPLOAD destinations
    // had ever been measured. Recording every producer's destinations makes that claim testable
    // instead of half-measured; rule (dccxci) applies to my own load-bearing assertions first.
    struct UplEnt
    {
        // 12.1842: magWords added. 12.1841 found dbp=14560 uploaded at BOTH dbw=4 and
        // dbw=1 while the sampler reads tbw=1. Counting magenta-ish words per entry
        // separates a genuine stride bug from ordinary VRAM re-use: if one width is
        // magenta and the other clean, the stride is the defect; if both are equally
        // magenta, it is a red herring and the block is simply shared.
        uint32_t cat, dbp, dbw, dpsm;
        uint64_t magWords;
        uint64_t words, nonZeroWords;
    };
    static UplEnt g_uplByDst[192] = {};
    static uint32_t g_uplCount = 0u;
    static uint64_t g_uplOverflow = 0ull; // never silently drop: Ã‚Â§12.1286's lesson about hidden caps

    // Ã‚Â§12.1292: per-FRAME.FBP raster state census. `srcNonZero` is the load-bearing column: it counts
    // how often WritePixel was HANDED a non-black colour for that target. If it is large while the
    // target's stored non-zero count is 0, colour is being destroyed inside WritePixel (fbmsk/blend);
    // if it is 0, the black arrives from upstream (texture sample or vertex colour) and WritePixel is
    // innocent. One column, and it eliminates half the candidate list either way.
    struct RastEnt
    {
        uint32_t fbp, fbmsk, tme, tbp0, texGeom;
        uint64_t alpha;
        uint64_t test; // Ã‚Â§12.1300: ATE b0, ATST b1-3, AREF b4-11, AFAIL b12-13, DATE b14, ZTE b16, ZTST b17-18
        // Ã‚Â§12.1302: the alpha the ALPHA TEST actually sees. Ã‚Â§12.1301 inferred "our sampler returns
        // A >= 128 for every texel of 5984" from the fact that an ATST=LESS/AREF=128 pass discarded
        // 100 % of its pixels. That is an inference from a cull count; these columns measure it.
        uint32_t aMin, aMax;
        uint64_t aGE128, aZero;
        uint64_t pixels, srcNonZero;
        // Ã‚Â§12.1298: `pixels`/`srcNonZero` are counted BEFORE the scissor test, so they are CANDIDATES,
        // not writes. Comparing them against write counts (as Ã‚Â§Ã‚Â§12.1292-12.1296 did) compares two
        // different populations. These two columns are counted at the actual VRAM write, with the
        // final post-blend pixel, so candidate -> written -> non-black is one comparable ladder.
        uint64_t written, writtenNonZero;
        // S12.1598: WHICH STATE WRITES THE FLOOR? After the MMAG fix the frame still has p1=73.4
        // luma where the reference reaches 17.1 -- an additive pedestal on every pixel. `written`
        // and `writtenNonZero` say HOW MANY pixels a state wrote, never HOW BRIGHT. Track the
        // luma of the final post-blend pixel: the state responsible for a floor has a high MINIMUM.
        uint32_t wLumaMin, wLumaMax;
        uint64_t wLumaSum;
    };
    static RastEnt g_rastByFbp[96] = {};
    static uint32_t g_rastCount = 0u;

    // Ã‚Â§12.1294: tbp0 is in the key so this yields the SAMPLE -> TARGET edge list. Ã‚Â§12.1293 closed the
    // cascade narratively but could not name its root, because nothing recorded which texture each
    // failing draw actually read. With this, the cascade becomes a directed graph: a target whose
    // draws sample a page that nothing ever fills is the seed.
    // Ã‚Â§12.1294 asked the one question this can answer: `3744 <- 5984` yields 754,109 non-black samples
    // while `15488 <- 5984` yields ZERO, from the SAME texture page. The difference must live in the
    // rest of the sampling state, so tbw/tw/th/psm/tcc go into the key (rule dccxcvi: the key encodes
    // the hypothesis -- the distinguishing variable must be IN it or the census reports no difference).
    static uint64_t g_rastOverflow = 0ull; // Ã‚Â§12.1298: no silent caps (critic's experiment #4)

    // Â§12.1438: MASTER GATE FOR THE PER-PIXEL CENSUS PROBES.
    //
    // NoteRasterState / NoteRasterWrite / NoteAlpha / NoteFlat / NoteUV / NoteUpload /
    // NoteOrderWrite ran UNCONDITIONALLY in the innermost loops -- NoteRasterState from
    // WritePixel even *before* the scissor test, so every one of Â§12.1299's 41.4 million
    // shaded pixels paid a linear scan over a 7-field key holding two uint64_ts.
    // Â§12.1281 measured 6-8 fps with one thread at 105 % of a core and asked "what is that
    // thread doing"; these probes are its own instrumentation and were never env-gated.
    // Default OFF. Set PS2X_GSCENSUS=1 to restore the Â§Â§12.1286-12.1305 measurements.
    static inline bool CensusOn()
    {
        static const bool s_on = []() -> bool {
            const char *e = std::getenv("PS2X_GSCENSUS");
            return (e != nullptr && e[0] != '\0' && e[0] != '0');
        }();
        return s_on;
    }

    static inline RastEnt *FindOrAddRast(uint32_t fbp, uint32_t fbmsk, uint64_t alpha, uint32_t tme,
                                         uint32_t tbp0, uint32_t texGeom, uint64_t test)
    {
        for (uint32_t i = 0u; i < g_rastCount; ++i)
            if (g_rastByFbp[i].fbp == fbp && g_rastByFbp[i].fbmsk == fbmsk &&
                g_rastByFbp[i].tme == tme && g_rastByFbp[i].alpha == alpha &&
                g_rastByFbp[i].tbp0 == tbp0 && g_rastByFbp[i].texGeom == texGeom &&
                g_rastByFbp[i].test == test)
                return &g_rastByFbp[i];
        if (g_rastCount >= 96u) { ++g_rastOverflow; return nullptr; }
        g_rastByFbp[g_rastCount] = RastEnt{fbp, fbmsk, tme, tbp0, texGeom, alpha, test,
                                           0xFFFFFFFFu, 0u, 0ull, 0ull, 0ull, 0ull, 0ull, 0ull};
        return &g_rastByFbp[g_rastCount++];
    }

    static inline void NoteRasterState(uint32_t fbp, uint32_t fbmsk, uint64_t alpha, uint32_t tme,
                                       uint32_t tbp0, uint32_t texGeom, uint64_t test, uint32_t srcRgb,
                                       uint32_t srcA)
    {
        if (!CensusOn()) return;   // Â§12.1438
        RastEnt *e = FindOrAddRast(fbp, fbmsk, alpha, tme, tbp0, texGeom, test);
        if (!e) return;
        ++e->pixels;
        e->srcNonZero += (srcRgb != 0u) ? 1ull : 0ull;
        if (srcA < e->aMin) e->aMin = srcA;
        if (srcA > e->aMax) e->aMax = srcA;
        e->aGE128 += (srcA >= 128u) ? 1ull : 0ull;
        e->aZero += (srcA == 0u) ? 1ull : 0ull;
        // S12.1580: the raster-state table was populated but NEVER DUMPED. Forcing alpha blending
        // off makes the frame perfectly uniform, which says a flat full-screen layer covers the
        // scene -- so the question is simply WHICH raster state owns the most pixels. Report the
        // top states by pixel count, with the fields that identify the layer.
        {
            static unsigned long long s_seen = 0ull;
            if ((++s_seen % 20000000ull) == 0ull)
            {
                uint32_t order[96];
                const uint32_t n = (g_rastCount < 96u) ? g_rastCount : 96u;
                for (uint32_t i = 0u; i < n; ++i) order[i] = i;
                for (uint32_t i = 0u; i < n; ++i)
                    for (uint32_t j = i + 1u; j < n; ++j)
                        if (g_rastByFbp[order[j]].pixels > g_rastByFbp[order[i]].pixels)
                        { const uint32_t t = order[i]; order[i] = order[j]; order[j] = t; }
                std::fprintf(stderr, "\n[rastdump] pixels=%llu states=%u overflow=%llu\n",
                             s_seen, g_rastCount, g_rastOverflow);
                // ===== PLAN 12.2095: A TOP-N LEADERBOARD HIDES THE ROWS THAT MATTER. =====
                // S12.1580 raised this from 8 to 24 for the same reason it must now go further:
                // in the field phase the RT->display copy states (fbp=117/304, ~143k px each) rank
                // below 24 large fbp=187 states, so they VANISHED from exactly the windows that
                // mattered and 12.2092 read their absence as "the copy does not run". The census
                // table holds 96 entries; print all of them (rule mCCcxciii).
                const uint32_t kPrint = [] {
                    const char *e = std::getenv("PS2X_RASTDUMP_TOP");
                    const uint32_t v = e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 96u;
                    return v ? v : 96u;
                }();
                for (uint32_t k = 0u; k < n && k < kPrint; ++k)
                {
                    const RastEnt &r = g_rastByFbp[order[k]];
                    std::fprintf(stderr,
                        "[rastdump] #%u **pixels=%-12llu** fbp=%-5u fbw=%-2u **tme=%u abe=%u** tbp0=%-6u tbw=%-3u psm=%-3u **tcc=%u tfx=%u**"
                        " **written=%-12llu wrNonZero=%-12llu**"
                        " **wLuma[%3u..%3u avg%3llu]**"
                        " **zte=%u ztst=%u** ate=%u atst=%u aref=%-3u"
                        " fbmsk=0x%08X alpha=0x%016llX FBA=%u srcNonZero=%llu aMin=%u aMax=%u aZero=%llu\n",
                        k, (unsigned long long)r.pixels, r.fbp,
                        (unsigned)((r.texGeom >> 24) & 0x3Fu),   // 12.2139: FRAME.FBW at write time
                        r.tme & 1u, (r.tme >> 1) & 1u, r.tbp0,
                        (unsigned)(r.texGeom & 0x3Fu),  // 12.2136: tbw was KEYED but never PRINTED
                        (unsigned)((r.texGeom >> 6) & 0x3Fu),
                        (unsigned)((r.texGeom >> 20) & 1u),
                        // 12.2152: TFX IS A 2-BIT FIELD, packed as (tfx & 0x3) << 21. Printing
                        // only bit 21 made tfx=2 (HIGHLIGHT) read as 0 (MODULATE) and tfx=3 read
                        // as 1 (DECAL). Every tfx figure in the section history is bit 21 alone.
                        (unsigned)((r.texGeom >> 21) & 3u),
                        (unsigned long long)r.written, (unsigned long long)r.writtenNonZero,
                        r.written ? r.wLumaMin : 0u, r.written ? r.wLumaMax : 0u,
                        (unsigned long long)(r.written ? (r.wLumaSum / r.written) : 0ull),
                        (unsigned)((r.test >> 16) & 1ull), (unsigned)((r.test >> 17) & 3ull),
                        (unsigned)(r.test & 1ull), (unsigned)((r.test >> 1) & 7ull),
                        (unsigned)((r.test >> 4) & 0xFFull), r.fbmsk,
                        (unsigned long long)r.alpha,
                        (unsigned)((r.texGeom >> 30) & 1u),   // 12.2171: FBA
                        (unsigned long long)r.srcNonZero,
                        r.aMin, r.aMax, (unsigned long long)r.aZero);
                }
                std::fflush(stderr);
                // S12.1618: RESET AFTER EVERY DUMP. This census accumulated from process start and
                // never reset, so the FIRST window -- early boot, before anything has been rendered --
                // polluted every later reading. A row reading `srcNonZero=0` in that window means
                // "nothing drawn yet", NOT "the sampler returns black", and it was read the second
                // way. S12.1190 recorded this exact trap costing ~15 sections for [pixwin]; [pixwin]
                // got its per-window reset and [rastdump] never did.
                // This also clears the 96-entry saturation (overflow reached 203,749,233), which had
                // made every "state X does not appear" conclusion unsound.
                for (uint32_t i = 0u; i < g_rastCount; ++i) g_rastByFbp[i] = RastEnt{};
                g_rastCount = 0u;
                g_rastOverflow = 0ull;
                s_seen = 0ull;
            }
        }
    }

    // Ã‚Â§12.1298: counted at the ACTUAL VRAM write with the final post-blend pixel.
    static inline void NoteRasterWrite(uint32_t fbp, uint32_t fbmsk, uint64_t alpha, uint32_t tme,
                                       uint32_t tbp0, uint32_t texGeom, uint64_t test, uint32_t pixel)
    {
        if (!CensusOn()) return;   // Â§12.1438
        RastEnt *e = FindOrAddRast(fbp, fbmsk, alpha, tme, tbp0, texGeom, test);
        if (!e) return;
        ++e->written;
        e->writtenNonZero += ((pixel & 0x00FFFFFFu) != 0u) ? 1ull : 0ull;
        {
            const uint32_t pr = pixel & 0xFFu, pg = (pixel >> 8) & 0xFFu, pb = (pixel >> 16) & 0xFFu;
            const uint32_t lum = (299u * pr + 587u * pg + 114u * pb) / 1000u;
            if (e->written == 1ull) { e->wLumaMin = lum; e->wLumaMax = lum; }
            else { if (lum < e->wLumaMin) e->wLumaMin = lum; if (lum > e->wLumaMax) e->wLumaMax = lum; }
            e->wLumaSum += lum;
        }
    }

    // Ã‚Â§12.1373: WHO PAINTS THE FLAT FILL? The presented buffer (fbp=304 -> block 9728, PSMCT24) is
    // 286,720/286,720 non-black and every pixel is the SAME colour, RGB(56,46,31) = 0x1F2E38 in
    // pack32(r,g,b,a) order. A single colour covering an entire framebuffer is ONE identifiable pass,
    // and unlike every hypothesis in Ã‚Â§Ã‚Â§12.1288-12.1362 it can be looked up BY ITS EXACT VALUE instead
    // of hunted through the pipeline. Histogram the final post-blend pixel written to a watched
    // framebuffer, keyed by colour, carrying the source state of the draw that wrote it.
    // Gated by PS2X_FLATHUNT=<fbpBlock> (e.g. 9728); 0/unset disables.
    struct FlatEnt
    {
        uint32_t rgb;
        uint32_t tbp0, tme, texGeom;
        uint64_t n;
    };
    static FlatEnt g_flat[32] = {};
    static uint32_t g_flatCount = 0u;
    static uint64_t g_flatOverflow = 0ull; // rule (dccxcii): no silent caps
    static uint64_t g_flatTotal = 0ull;

    // The pass is that of the after-image, and the test is meant so: it takes only pixels with alpha below 128. 129 (81 hex) is the alpha the game wipes the picture with, 128 and more is what FBA
    // gives to rooms and figures: "marked, not for the after-image". That all of it is thrown away is right for a scene without unmarked things.
    // Ã‚Â§12.1377: WHERE DOES ALPHA 129 COME FROM? The pass that fills the post-process source buffer
    // 15488 from the main render target is 100 % discarded by `ATST=LESS AREF=128` against a CONSTANT
    // fragment alpha of 129 (Ã‚Â§12.1376) -- it fails by exactly one. 5984 is the texture it samples, so
    // the question is what alpha gets STORED into 5984. Histogram it on both sides of the FBA stamp:
    // if pre=1 the draws supply 1 and FBA makes it 0x81; if pre=0 and post=129 the arithmetic is
    // wrong somewhere else; if FBA is not even set, the whole FBA hypothesis dies in one run.
    static uint64_t g_aPre[256] = {};
    static uint64_t g_aPost[256] = {};
    static uint64_t g_aFbaOn = 0ull, g_aFbaOff = 0ull, g_aTotal = 0ull;

    static inline uint32_t AlphaWatchBlock()
    {
        static const uint32_t s_blk = []() -> uint32_t {
            const char *e = std::getenv("PS2X_ALPHAHUNT");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
        }();
        return s_blk;
    }

    // Ã‚Â§12.1378: 30.6 M writes of alpha 0x80 and 29.7 M of 0x81 are TWO PASSES, not one distribution.
    // Carry the producing draw in the key so they are named rather than counted -- the same move that
    // made `[flathunt]` name the flat-fill pass the moment its key carried `lastWriter`.
    struct AlphaEnt
    {
        uint32_t tbp0, tme, tfx, abe;
        uint64_t n;
        uint64_t hist[256];
    };
    static AlphaEnt g_aBy[24] = {};
    static uint32_t g_aByCount = 0u;
    static uint64_t g_aByOverflow = 0ull;

    static inline void NoteAlpha(uint32_t fbpBlock, uint32_t aPre, uint32_t aPost, bool fbaApplied,
                                 uint32_t tbp0, uint32_t tme, uint32_t tfx, uint32_t abe)
    {
        const uint32_t watch = AlphaWatchBlock();
        if (watch == 0u || fbpBlock != watch) return;
        ++g_aTotal;
        ++g_aPre[aPre & 0xFFu];
        ++g_aPost[aPost & 0xFFu];
        if (fbaApplied) ++g_aFbaOn; else ++g_aFbaOff;

        AlphaEnt *e = nullptr;
        for (uint32_t i = 0u; i < g_aByCount; ++i)
            if (g_aBy[i].tbp0 == tbp0 && g_aBy[i].tme == tme && g_aBy[i].tfx == tfx &&
                g_aBy[i].abe == abe)
            {
                e = &g_aBy[i];
                break;
            }
        if (e == nullptr)
        {
            if (g_aByCount >= 24u) { ++g_aByOverflow; return; }
            e = &g_aBy[g_aByCount++];
            e->tbp0 = tbp0; e->tme = tme; e->tfx = tfx; e->abe = abe; e->n = 0ull;
            for (uint32_t k = 0u; k < 256u; ++k) e->hist[k] = 0ull;
        }
        ++e->n;
        ++e->hist[aPost & 0xFFu];
    }

    // Ã‚Â§12.1380: THE ONLY SEQUENCE-AWARE QUESTION LEFT. Every census in this file is a RUN TOTAL and
    // therefore blind to order (rule dcccxxx). 5984 receives BOTH a full-screen RGB=0 clear (29.3 M
    // writes, Ã‚Â§12.1378) and real warm-brown content (64.5 M writes, Ã‚Â§12.1373); which one the
    // post-process extraction reads is purely a matter of WHEN. This records, at every sample of
    // 5984-as-a-texture, whether the most recent WRITE to 5984 was black or coloured.
    // No histogram, no totals -- a single ordering fact, counted.
    static uint64_t g_ordSeq = 0ull;
    static uint64_t g_ordLastZero = 0ull;    // seq of the last RGB==0 write to the watched block
    static uint64_t g_ordLastColour = 0ull;  // seq of the last RGB!=0 write
    static uint64_t g_ordReadAfterZero = 0ull;
    static uint64_t g_ordReadAfterColour = 0ull;
    static uint64_t g_ordReadNoWrite = 0ull;
    static uint64_t g_ordReadSrcNonZero = 0ull; // cross-check: did the sample actually return colour?

    // Ã‚Â§12.1383: the READ-side twin of `[flathunt]`. 64.5 M warm-brown writes cover the render target
    // from a textured pass sourced at `tbp0=14048` (Ã‚Â§12.1382); the only question left is whether that
    // TEXTURE is uniform. `[texsample]`'s existing column is zero-vs-non-zero, which a uniform
    // warm-brown texture passes perfectly -- rule (dcccxxiii). Same 512-bucket 3-bit quantisation as
    // the screen analysis, applied to the sampled texel, so probe and symptom are comparable.
    static uint64_t g_texBin[512] = {};
    static uint64_t g_texBinTotal = 0ull;

    static inline uint32_t TexBinWatch()
    {
        static const uint32_t s_tbp = []() -> uint32_t {
            const char *e = std::getenv("PS2X_TEXBINS");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0xFFFFFFFFu;
        }();
        return s_tbp;
    }

    static inline void NoteTexBin(uint32_t tbp0, uint32_t rgb)
    {
        const uint32_t watch = TexBinWatch();
        if (watch == 0xFFFFFFFFu || tbp0 != watch) return;
        ++g_texBinTotal;
        ++g_texBin[(((rgb & 0xFFu) >> 5) << 6) | ((((rgb >> 8) & 0xFFu) >> 5) << 3) |
                   (((rgb >> 16) & 0xFFu) >> 5)];
    }

    static inline uint32_t OrderWatchBlock()
    {
        static const uint32_t s_blk = []() -> uint32_t {
            const char *e = std::getenv("PS2X_ORDERWATCH");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
        }();
        return s_blk;
    }

    static inline void NoteOrderWrite(uint32_t fbpBlock, uint32_t pixel)
    {
        const uint32_t watch = OrderWatchBlock();
        if (watch == 0u || fbpBlock != watch) return;
        ++g_ordSeq;
        if ((pixel & 0x00FFFFFFu) != 0u) g_ordLastColour = g_ordSeq;
        else g_ordLastZero = g_ordSeq;
    }

    static inline void NoteOrderRead(uint32_t tbp0, uint32_t sampledRgb)
    {
        const uint32_t watch = OrderWatchBlock();
        if (watch == 0u || tbp0 != watch) return;
        ++g_ordSeq;
        if (sampledRgb != 0u) ++g_ordReadSrcNonZero;
        if (g_ordLastZero == 0ull && g_ordLastColour == 0ull) { ++g_ordReadNoWrite; return; }
        if (g_ordLastZero > g_ordLastColour) ++g_ordReadAfterZero;
        else ++g_ordReadAfterColour;
    }

    static inline uint32_t FlatWatchBlock()
    {
        static const uint32_t s_blk = []() -> uint32_t {
            const char *e = std::getenv("PS2X_FLATHUNT");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
        }();
        return s_blk;
    }

    // Ã‚Â§12.1373 REVISION: the first cut was a 32-entry EXACT-colour table and it overflowed
    // 6,842,406 times -- it filled with the first 32 colours it happened to see (the logo's blacks and
    // greys) and every colour after that was dropped. That is rule (iii), never first-N sampling, in
    // the instrument that was built to answer "which colour fills the screen". Replaced with a
    // 512-bucket quantised histogram (3 bits per channel) which CANNOT overflow, and which is the
    // SAME metric the PPM screen analysis uses -- so probe and screen are directly comparable
    // (rule dcccxxiii). The exact-colour table is kept alongside for the top few, with its cap
    // honestly reported.
    static uint64_t g_flatBin[512] = {};
    static uint32_t g_flatBinTbp0[512] = {};
    static uint32_t g_flatBinGeom[512] = {};

    // Ã‚Â§12.1385: `g_flatBinTbp0` stores the LAST writer of each colour bin and is overwritten on every
    // hit, so it names whichever pass most recently deposited that colour -- NOT the pass that
    // deposited most of it. Ã‚Â§12.1384 read it as the latter and attributed 64.5 M warm-brown writes to
    // `tbp0=14048`, which Ã‚Â§12.1385 then measured as sampling 100 % BLACK. A last-writer field cannot
    // support an attribution. Key the COLOUR and the PRODUCER jointly instead -- rule (dcccxxix), for
    // the fourth time.
    struct FlatJoint
    {
        uint32_t bin, tbp0, tme, tfx, abe;
        uint64_t n;
    };
    static FlatJoint g_fj[96] = {};
    static uint32_t g_fjCount = 0u;
    static uint64_t g_fjOverflow = 0ull;

    static inline void NoteFlat(uint32_t fbpBlock, uint32_t tbp0, uint32_t tme, uint32_t texGeom,
                                uint32_t pixel)
    {
        const uint32_t watch = FlatWatchBlock();
        if (watch == 0u || fbpBlock != watch) return;
        const uint32_t rgb = pixel & 0x00FFFFFFu;
        ++g_flatTotal;
        const uint32_t bin = (((rgb & 0xFFu) >> 5) << 6) |
                             ((((rgb >> 8) & 0xFFu) >> 5) << 3) |
                             (((rgb >> 16) & 0xFFu) >> 5);
        ++g_flatBin[bin];
        g_flatBinTbp0[bin] = tbp0;
        g_flatBinGeom[bin] = texGeom | ((tme & 1u) << 20);
        {
            const uint32_t abe = (texGeom >> 24) & 1u;
            const uint32_t tfx = (texGeom >> 6) & 3u;
            FlatJoint *j = nullptr;
            for (uint32_t i = 0u; i < g_fjCount; ++i)
                if (g_fj[i].bin == bin && g_fj[i].tbp0 == tbp0 && g_fj[i].tme == tme &&
                    g_fj[i].tfx == tfx && g_fj[i].abe == abe)
                {
                    j = &g_fj[i];
                    break;
                }
            if (j == nullptr)
            {
                if (g_fjCount >= 96u) { ++g_fjOverflow; }
                else { g_fj[g_fjCount] = FlatJoint{bin, tbp0, tme, tfx, abe, 0ull}; j = &g_fj[g_fjCount++]; }
            }
            if (j != nullptr) ++j->n;
        }
        for (uint32_t i = 0u; i < g_flatCount; ++i)
            if (g_flat[i].rgb == rgb)
            {
                ++g_flat[i].n;
                g_flat[i].tbp0 = tbp0;      // last writer of this colour
                g_flat[i].tme = tme;
                g_flat[i].texGeom = texGeom;
                return;
            }
        if (g_flatCount >= 32u) { ++g_flatOverflow; return; }
        g_flat[g_flatCount] = FlatEnt{rgb, tbp0, tme, texGeom, 1ull};
        ++g_flatCount;
    }

    // The game expects this: from 11968 on lies its memory for textures, where the glow takes room for its pictures too and a place is given out again as soon as nobody holds it.
    // Ã‚Â§12.1293: ORDERING. 11968 and 15488 receive BOTH a 97.7 %-non-zero upload and 5.6 M raster
    // zeros. Legitimate VRAM reuse and "the rasteriser destroys the uploaded texture" produce
    // identical totals and are distinguishable ONLY by sequence. Count producer transitions per
    // address: an upload->raster edge means raster ran after (and over) real texture data.
    // PLAN 12.1819: 5984 ADDED. These are HARDCODED watch addresses from an earlier
    // investigation, not a census -- and 12.1818 briefly misread "bp=5984 never appears" as
    // "5984 is never uploaded to", when in fact the probe simply never watched it. (The
    // apparent 11968 == 5984 * 2 was coincidence with a typed-in constant.)
    // 12.1816 pinned the magenta frame to a draw sampling tbp0=5984, and 12.1818 showed that
    // block and +-64 around it are entirely zero on a stride-free linear read. So the question
    // is whether anything EVER uploads there: this probe answers it, because it records the
    // last producer per watched block.
    // PLAN 12.1830: 14560 ADDED, 11968 dropped. 12.1829 showed 14560 returns MAGENTA on 100% of
    // 369 million samples and is the genesis; 12.1830's FLATHUNT on it reports writes=0, but
    // FLATHUNT hooks the RASTER path only, so an upload or a local-to-local blit is invisible to
    // it. This probe records the producer KIND per watched block (upload / raster / none), which
    // is exactly the distinction needed -- and [wrcat] has just started reporting l2l=81920 where
    // every earlier log had l2l=0.
    // ===== PLAN 12.2289: OUT-OF-BOUNDS WRITE, PRE-EXISTING =====
    // kWatchBp has THREE entries and NoteOrder loops s < 3, but all four state arrays were sized
    // [2]. Every VRAM write to dbp == 5984 (s = 2) wrote one element past the end of four adjacent
    // statics -- g_edge[2][WR_COUNT][WR_COUNT] alone overruns by up to 288 bytes. Block 5984 is the
    // extract source this project tracks most heavily, and NoteOrder is called from
    // WriteVramUnlocked on EVERY write with no census gate, so this fired constantly.
    // Sized to kWatchCount and made thread_local: 12.2265's banding now has N workers on this path,
    // and the "one thread does all of this" note at 12.1281 no longer holds.
    enum { kWatchCount = 3 };
    static const uint32_t kWatchBp[kWatchCount] = {14560u, 15488u, 5984u};
    thread_local uint32_t g_lastCatAt[kWatchCount] = {0xFFFFFFFFu, 0xFFFFFFFFu, 0xFFFFFFFFu};
    thread_local uint64_t g_edge[kWatchCount][WR_COUNT][WR_COUNT] = {};
    thread_local uint64_t g_runLen[kWatchCount] = {0ull, 0ull, 0ull};
    thread_local uint64_t g_maxRun[kWatchCount][WR_COUNT] = {};

    static inline void NoteOrder(uint32_t cat, uint32_t dbp)
    {
        for (uint32_t s = 0u; s < (uint32_t)kWatchCount; ++s)
        {
            if (dbp != kWatchBp[s]) continue;
            const uint32_t prev = g_lastCatAt[s];
            if (prev == 0xFFFFFFFFu) { g_lastCatAt[s] = cat; g_runLen[s] = 1ull; return; }
            if (prev == cat) { ++g_runLen[s]; return; }
            if (prev < WR_COUNT && cat < WR_COUNT) ++g_edge[s][prev][cat];
            if (prev < WR_COUNT && g_runLen[s] > g_maxRun[s][prev]) g_maxRun[s][prev] = g_runLen[s];
            g_lastCatAt[s] = cat;
            g_runLen[s] = 1ull;
            return;
        }
    }

    // Ã‚Â§12.1296: sampled-coordinate range per (target FBP, source TBP0, fst) edge.
    struct UvEnt
    {
        uint32_t fbp, tbp0, fst;
        float uMin, uMax, vMin, vMax;
        uint64_t n, beyondWidth;
    };
    static UvEnt g_uvByEdge[96] = {};
    static uint32_t g_uvCount = 0u;

    static inline void NoteUV(uint32_t fbp, uint32_t tbp0, uint32_t fst, float uf, float vf, uint32_t realW)
    {
        if (!CensusOn()) return;   // Â§12.1438 -- this ran per TEXEL
        const uint64_t beyond = (realW != 0u && uf >= static_cast<float>(realW)) ? 1ull : 0ull;
        for (uint32_t i = 0u; i < g_uvCount; ++i)
            if (g_uvByEdge[i].fbp == fbp && g_uvByEdge[i].tbp0 == tbp0 && g_uvByEdge[i].fst == fst)
            {
                UvEnt &e = g_uvByEdge[i];
                if (uf < e.uMin) e.uMin = uf;
                if (uf > e.uMax) e.uMax = uf;
                if (vf < e.vMin) e.vMin = vf;
                if (vf > e.vMax) e.vMax = vf;
                ++e.n;
                e.beyondWidth += beyond;
                return;
            }
        if (g_uvCount >= 96u) return;
        g_uvByEdge[g_uvCount] = UvEnt{fbp, tbp0, fst, uf, uf, vf, vf, 1ull, beyond};
        ++g_uvCount;
    }

    static inline void NoteUpload(uint32_t cat, uint32_t dbp, uint32_t dbw, uint32_t dpsm, uint32_t value)
    {
        if (!CensusOn()) return;   // Â§12.1438 -- this ran per uploaded WORD
        const uint32_t magw = (((value >> 8) & 0xFFu) == 0u && (value & 0xFFu) > 0u &&
                               ((value >> 16) & 0xFFu) > 0u) ? 1u : 0u;
        // ===== PLAN 12.1843: WHO ISSUES THE MAGENTA FILL? =====
        // 12.1842: dbp=14560 is uploaded at dbw=4 (0.0% magenta, the real texture) and at dbw=1
        // (100.0% magenta, 73.7M words of a SOLID FILL) -- and tbw=1 is what the sampler reads.
        // The route/entry/pkt tags from 12.1837-1840 already travel with every upload, so the
        // issuer can be named without new machinery: print them for the first few fill words.
        // 14560 lies in the game's memory for textures (11968 to 15360), and a place there is given out again and again, even within one picture. Two widths at one address are mostly two
        // different textures, not a placeholder and its picture.
        // ===== PLAN 12.1844: WHICH WIDTH WRITES *LAST*? =====
        // 12.1843: both uploads to 14560 are legitimate -- 91M words of real texture at dbw=4 and
        // 73.7M words of magenta placeholder at dbw=1. A game filling a slot with placeholder and
        // then uploading the real texture is ordinary; the defect would be the ORDER. Track the
        // transitions and the last width. If the fill lands last, the texture is being clobbered.
        if (dbp == 14560u)
        {
            static uint32_t s_lastW = 0u;
            // 12.1845: COUNT THE WIDTHS, do not assume two. 12.1844 flagged an arithmetic anomaly:
            // 35,057,742 transitions INTO dbw=1 require as many transitions OUT of it, yet ->dbw4
            // fired once. That is only possible if a THIRD width exists for this block, which the
            // aggregated census could not show. If the counter is wrong, the ordering conclusion of
            // 12.1844 is wrong too -- so this is settled before anything is built on it.
            static uint64_t s_wHist[8] = {};
            static uint64_t s_to1 = 0ull, s_to4 = 0ull, s_rep = 0ull;
            ++s_wHist[dbw < 8u ? dbw : 7u];
            // ===== PLAN 12.1848: WHICH SUBMITTER DELIVERS THE MAGENTA? =====
            // 12.1847 relocated both uploads to path 2, which is VIF1 -- and VIF1 has TWO submit
            // sites with opposite meanings: one FORWARDS the guest's DIRECT payload, the other
            // SYNTHESISES a GIF image tag for the remainder of a split transfer. Counting words by
            // (width, source) decides between "the guest sends the fill" and "the port invents it",
            // which need opposite fixes. Aggregating them, as every previous census did, cannot.
            static uint64_t s_srcByW[8][5] = {};
            {
                const char *psrc = g_ps2PktSrc;
                uint32_t sid = 4u;
                if (psrc != nullptr)
                {
                    if (std::strcmp(psrc, "vif1-direct") == 0) sid = 0u;
                    else if (std::strcmp(psrc, "vif1-cont") == 0) sid = 1u;
                    else if (std::strcmp(psrc, "vu1-xgkick") == 0) sid = 2u;
                    else if (std::strcmp(psrc, "(stale)") == 0) sid = 3u;
                }
                if (dbw < 8u) ++s_srcByW[dbw][sid];
            }
            static uint64_t s_pathByW[8][4] = {};
            const uint32_t curPath = g_gifCurrentPath.load(std::memory_order_relaxed);
                    if (dbw < 8u && curPath < 4u) ++s_pathByW[dbw][curPath];
            if (dbw != s_lastW)
            {
                if (dbw == 1u) ++s_to1; else if (dbw == 4u) ++s_to4;
                s_lastW = dbw;
            }
            // ===== PLAN 12.1876: BISECT THE CRASH. =====
            // Nineteen runs died at ucrtbase+0x19615, and every stderr log ends mid-print inside
            // THIS block, right after " dbw0/(untagged)=1". The 12.1875 null-guards did not stop it,
            // so the faulting %s is elsewhere in this census. Rather than keep guessing, gate the
            // whole block OFF by default: if the crash disappears it is here; if it moves, the next
            // log tail names the new site. The census has already done its job (it measured dbw1
            // collapsing from 247M to 4.5M words), so losing it costs nothing.
            static const bool s_uporderOn = []() {
                const char *e = std::getenv("PS2X_UPORDER");
                return e != nullptr && e[0] != '0';
            }();
            if (s_uporderOn && (++s_rep % 20000000ull) == 0ull)
            {
                std::fprintf(stderr,
                             "\n[uporder] dbp=14560 lastWidth=%u | switches ->dbw1 %llu, ->dbw4 %llu",
                             s_lastW, (unsigned long long)s_to1, (unsigned long long)s_to4);
                             std::fprintf(stderr, "\n[uporder]   width histogram (words per dbw):");
                             for (uint32_t w = 0; w < 8u; ++w)
                                 if (s_wHist[w])
                                     std::fprintf(stderr, " dbw%u=%llu", w, (unsigned long long)s_wHist[w]);
                             std::fprintf(stderr, "\n[uporder]   path by width:");
                             for (uint32_t w = 0; w < 8u; ++w)
                                 for (uint32_t pth = 0; pth < 4u; ++pth)
                                     if (s_pathByW[w][pth])
                                         std::fprintf(stderr, " dbw%u/path%u=%llu", w, pth,
                                                      (unsigned long long)s_pathByW[w][pth]);
                static const char *kSrcName[5] = {"vif1-direct(fwd)", "vif1-cont(synth)",
                                                  "vu1-xgkick", "(untagged)", "other"};
                std::fprintf(stderr, "%c[uporder]   SOURCE by width (words):", 10);
                for (uint32_t w = 0; w < 8u; ++w)
                    for (uint32_t sd = 0; sd < 5u; ++sd)
                        if (s_srcByW[w][sd])
                            std::fprintf(stderr, " dbw%u/%s=%llu", w, kSrcName[sd],
                                         (unsigned long long)s_srcByW[w][sd]);
                std::fflush(stderr);
            }
        }
        if (dbp == 14560u && dbw == 1u && magw != 0u)
        {
            static uint64_t s_fill = 0ull;
            if (s_fill < 6ull)
                std::fprintf(stderr,
                             "\n[magfill] dbp=%u dbw=%u dpsm=%u value=0x%08X route=%s entry=%s pkt=%s path=%u",
                             dbp, dbw, dpsm, value, ps2SafeTag(g_ps2GifRoute), ps2SafeTag(g_ps2UpEntry),
                             ps2SafeTag(g_ps2PktSrc), g_gifCurrentPath.load(std::memory_order_relaxed));
            ++s_fill;
            if ((s_fill % 20000000ull) == 0ull)
            {
                std::fprintf(stderr, "\n[magfill] fill words so far %llu",
                             (unsigned long long)s_fill);
                std::fflush(stderr);
            }
        }
        const uint32_t nz = ((value & 0x00FFFFFFu) != 0u) ? 1u : 0u;
        for (uint32_t i = 0u; i < g_uplCount; ++i)
            if (g_uplByDst[i].dbp == dbp && g_uplByDst[i].dbw == dbw &&
                g_uplByDst[i].dpsm == dpsm && g_uplByDst[i].cat == cat)
            {
                ++g_uplByDst[i].words;
                g_uplByDst[i].nonZeroWords += nz;
                g_uplByDst[i].magWords += magw;
                return;
            }
        if (g_uplCount >= 192u) { ++g_uplOverflow; return; }
        g_uplByDst[g_uplCount] = UplEnt{cat, dbp, dbw, dpsm, 1ull, nz};
        ++g_uplCount;
    }
}

// 12.2865: DEFAULT ON. The block-address cache takes the CT32 image upload from 4.28 ms to
// 1.08 ms/present (63 -> ~16 cycles/pixel), and the 43-arm GS suite returns identical results with
// it on and off (57 PASS / 2 FAIL both ways, phase-2 sprites 52/14 both ways). PS2X_UPBLK=0 restores
// the per-pixel path for bisection.
static const bool g_upBlk = [] {
    const char *e = std::getenv("PS2X_UPBLK");
    return (e == nullptr) ? true : (e[0] != '0');
}();
static uint32_t s_blkX = 0xFFFFFFFFu, s_blkY = 0xFFFFFFFFu;
static uint32_t s_blkBp = 0xFFFFFFFFu, s_blkBw = 0xFFFFFFFFu, s_blkBase = 0u;
static uint32_t s_blkDelta[8][8] = {};
static bool s_blkPairOk = false;
static const bool g_wrCountOn = [] {
    const char *e = std::getenv("PS2X_WRCOUNT");
    return e != nullptr && e[0] != '0';
}();
void GSCpuBackend::WriteVramUnlocked(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t value)
{
    if (!m_vram)
    {
        GSInternal::BumpRelaxed(GSInternal::g_vramWriteNullDrops);
        return;
    }
    // 12.2671: GATED. These ran on EVERY VRAM write -- ~350,000 image-upload pixels per
    // present alone. The comment on the first has said "still unconditional" since 12.2271.
    if (g_wrCountOn)
    {
        GSInternal::BumpBatched<&GSInternal::g_vramWrites>();   // 12.2271: still unconditional
        ++GSInternal::g_wrByCat[GSInternal::g_wrCat < GSInternal::WR_COUNT ? GSInternal::g_wrCat : 0u];
    }
    // ===== PLAN 12.1897: WHERE DO THE RASTER PIXELS ACTUALLY LAND? =====
    // 12.1896 measured DISPLAY-A(304), DISPLAY-B(117) and RENDER-TGT(187) as entirely zero
    // (luma min=max=avg=0), while [wrcat] reports +127M raster writes per interval. Both cannot
    // describe the same memory. Rather than theorise, count raster writes PER DESTINATION BASE --
    // the same `base` the sampler and NoteUpload use -- and print the top destinations.
    // If 187/304/117 are absent from this list, the rasteriser is writing somewhere else entirely.
    // Plain (non-atomic) counters: this is a 127M/interval hot path and a census tolerates races;
    // a lost increment cannot invent a destination that was never written.
    // 12.1899: the guest programs DISPFB2 to fbp 117 then 304 (verified via the 64-bit store
    // probe), so the display pointer is INTENTIONAL. 12.1598 records a display copy that once wrote
    // 49M pixels into 304/117, yet today both histogram as entirely zero -- so the copy that should
    // move the render target into the display buffer is the suspect. Census L2L destinations the
    // same way as raster: if no l2l lands on 117/304, the blit is missing, not merely small.
    // ===== PLAN 12.2240: GATE THE BY-BASE TABLES ONLY =====
    // s_rasterByBase is uint64_t[16384] = 128 KB, larger than L1, and it was incremented at a
    // RANDOM index on EVERY raster pixel write -- two per pixel. Rule dccxli (12.1202) requires the
    // vramWrites counters stay unconditional as the "VRAM is empty" positive control, and they do:
    // they are two relaxed bumps. What is gated here is only the 12.1291 by-base ATTRIBUTION
    // tables, which are pure diagnostics and cost an L1 miss apiece.
    static const bool s_wrCensus = []() {
        const char *e = std::getenv("PS2X_WRCENSUS");
        return e != nullptr && e[0] != '0';
    }();
    if (s_wrCensus && GSInternal::g_wrCat == GSInternal::WR_L2L)
    {
        static uint64_t s_l2lByBase[16384] = {};
        static uint64_t s_l2lTotal = 0ull;
        if (base < 16384u) ++s_l2lByBase[base];
        ++s_l2lTotal;
        if (s_l2lTotal <= 4ull || (s_l2lTotal % 20000ull) == 0ull)
        {
            uint32_t bi[5] = {0,0,0,0,0}; uint64_t bv[5] = {0,0,0,0,0};
            for (uint32_t k = 0; k < 16384u; ++k)
            {
                uint64_t v = s_l2lByBase[k];
                if (v == 0ull) continue;
                for (int sl = 0; sl < 5; ++sl)
                    if (v > bv[sl]) { for (int m = 4; m > sl; --m) { bv[m]=bv[m-1]; bi[m]=bi[m-1]; }
                                      bv[sl]=v; bi[sl]=k; break; }
            }
            std::fprintf(stderr, "%c[l2ldst] total=%llu top:", 10,
                         (unsigned long long)s_l2lTotal);
            for (int sl = 0; sl < 5; ++sl)
                if (bv[sl]) std::fprintf(stderr, " base=%u:%llu", bi[sl],
                                         (unsigned long long)bv[sl]);
            std::fflush(stderr);
        }
    }
    if (s_wrCensus && GSInternal::g_wrCat == GSInternal::WR_RASTER)
    {
        static uint64_t s_rasterByBase[16384] = {};
        static uint64_t s_rasterTotal = 0ull;
        if (base < 16384u) ++s_rasterByBase[base];
        if ((++s_rasterTotal % 20000000ull) == 0ull)
        {
            uint32_t bi[5] = {0,0,0,0,0}; uint64_t bv[5] = {0,0,0,0,0};
            for (uint32_t k = 0; k < 16384u; ++k)
            {
                uint64_t v = s_rasterByBase[k];
                if (v == 0ull) continue;
                for (int sl = 0; sl < 5; ++sl)
                    if (v > bv[sl]) { for (int m = 4; m > sl; --m) { bv[m]=bv[m-1]; bi[m]=bi[m-1]; }
                                      bv[sl]=v; bi[sl]=k; break; }
            }
            std::fprintf(stderr, "%c[rasterdst] total=%llu top:", 10,
                         (unsigned long long)s_rasterTotal);
            for (int sl = 0; sl < 5; ++sl)
                if (bv[sl]) std::fprintf(stderr, " base=%u:%llu", bi[sl],
                                         (unsigned long long)bv[sl]);
            std::fflush(stderr);
        }
    }
    // Ã‚Â§12.1289: record WHERE uploads land, in the same (base,bw,psm) terms the sampler uses, so the
    // upload census and the [texsample] per-TBP0 census are directly comparable.
    GSInternal::NoteUpload(GSInternal::g_wrCat, base, bw, psm, value);
    // Ã‚Â§12.1393: order-track EVERY producer, uploads included. The hook in WritePixel only sees
    // raster writes, so a texture that is UPLOADED and then sampled looked like "never written".
    GSInternal::NoteOrderWrite(base, value);
    GSInternal::NoteOrder(GSInternal::g_wrCat, base); // Ã‚Â§12.1293
    if ((value & 0x00FFFFFFu) != 0u)
        GSInternal::BumpBatched<&GSInternal::g_vramWritesNonZero>();   // 12.2271
    // ===== PLAN 12.2240: THE WRITE-SIDE TWIN OF 12.2238's 2.40x =====
    // WritePixel writes twice per pixel (colour at :3576-region, Z at :3637-region) and both went
    // through this indirect dispatch. gs_types.h:21 has GS_PSM_CT32 = 0 and :1133-1134 maps index 0
    // to WriteCT32, so a direct call on psm 0 is behaviour-identical with the same & 0x3F masking.
    // 12.2246: off switch so one binary can A/B the fast path (see the header note).
    static const bool s_noFastPsmW = []() {
        const char *e = std::getenv("PS2X_NOFASTPSM");
        return e != nullptr && e[0] != '0';
    }();
    // 12.2259: same extension on the write side (see the read-side note above).
    bool fastDone = false;
    if (!s_noFastPsmW)
    {
        switch (psm & 0x3Fu)
        {
        case 0u:  GSMem::WriteCT32(m_vram, base, bw, x, y, value); fastDone = true; break;
        case 19u: GSMem::WriteP8(m_vram, base, bw, x, y, value);   fastDone = true; break;
        case 20u: GSMem::WriteP4(m_vram, base, bw, x, y, value);   fastDone = true; break;
        default:  break;
        }
    }
    if (!fastDone)
        m_writeVramFuncs[psm & 0x3Fu](m_vram, base, bw, x, y, value);
    // ===== PLAN 12.1826: READ-AFTER-WRITE CHECK ON THE STORE PATH. =====
    // 12.1825 eliminated everything up to and including the texture combine: the texel is grey,
    // the vertex colour is grey ((128,128,128), an identity multiply), and vg==0 never occurs in
    // 360M fragments -- yet the framebuffer is magenta. So the corruption is at or after this
    // store. Write the pixel, read it straight back with the MATCHING read func for the same psm,
    // and count mismatches. A lossless store/load pair exonerates this stage entirely; a mismatch
    // localises it to the swizzle or the format conversion, and prints the exact pair.
    // Counters, not a table (12.1824: a 24-slot histogram overflowed by 38% and proved nothing).
    {
        static const bool s_raw = [] {
            const char *e = std::getenv("PS2X_RAWCHECK");
            return e != nullptr && e[0] != 0x30;
        }();
        if (s_raw)
        {
            const uint32_t back = m_readVramFuncs[psm & 0x3Fu](m_vram, base, bw, x, y);
            static uint64_t s_n = 0ull, s_bad = 0ull;
            static uint32_t s_ex[6] = {};
            const uint32_t wrote = value & 0x00FFFFFFu;
            const uint32_t got = back & 0x00FFFFFFu;
            if (wrote != got)
            {
                if (s_bad < 3ull)
                {
                    s_ex[s_bad * 2u] = wrote;
                    s_ex[s_bad * 2u + 1u] = got;
                }
                ++s_bad;
            }
            if ((++s_n % 20000000ull) == 0ull)
            {
                std::printf("\n[rawcheck] psm=%u stores %llu mismatches %llu (%.3f%%)",
                            psm & 0x3Fu, (unsigned long long)s_n,
                            (unsigned long long)s_bad, 100.0 * s_bad / s_n);
                for (uint32_t z = 0; z < 3u && z * 2u < 6u; ++z)
                    if (s_ex[z * 2u] || s_ex[z * 2u + 1u])
                        std::printf("\n[rawcheck]   wrote 0x%06X -> read 0x%06X",
                                    s_ex[z * 2u], s_ex[z * 2u + 1u]);
                std::fflush(stdout);
            }
        }
    }
}

void GSCpuBackend::SnapshotVram(std::vector<uint8_t> &out) const
{
    std::lock_guard<std::mutex> lock(m_mutex);
    if (!m_vram || m_vramSize == 0u)
    {
        out.clear();
        return;
    }
    out.resize(m_vramSize);
    std::memcpy(out.data(), m_vram, m_vramSize);
}

GSTransferSnapshot GSCpuBackend::GetTransferSnapshot() const
{
    std::lock_guard<std::mutex> lock(m_mutex);
    GSTransferSnapshot result = m_transferState;
    result.localToHostPendingBytes = m_localToHostReadPos < m_localToHostBuffer.size()
                                         ? m_localToHostBuffer.size() - m_localToHostReadPos
                                         : 0u;
    return result;
}

// ===== PLAN 12.2497: DO NOT BAND A PRIMITIVE THAT SAMPLES ITS OWN TARGET =====
// 12.2496 MEASURED this: a textured sprite whose tbp0 is its own framebuffer is bit-exact at N=1
// and non-reproducible at N=8, because band j's sampler reads rows band i is concurrently writing.
// The texture coordinate bears no relation to the destination row, so no band alignment can fix it
// -- it is read-while-write across the whole surface, not a granularity problem like 12.2492's.
//
// This is the game's own configuration: fbp=187 is sampled with tbp0=5984, and 5984 == 187<<5. The
// GPU path already refuses exactly these sprites (kSprAliasTex in gs_gl_backend.cpp); the banded
// CPU path had no equivalent.
//
// ONE function, called from both DrawPrimitive and TestDrawPrimitiveBanded. Two spellings of one
// rule is the defect this session has recorded four times (12.2475, 12.2476, 12.2477, 12.2483).
//
// Deliberately coarse and conservative in the direction 12.2403 argues for: whole-surface byte
// extents with no row bounds, and any wrap past 4 MB treated as overlapping. Over-refusing costs
// throughput on those draws; under-refusing renders nondeterministically. A refused primitive still
// draws -- single-banded.
// 12.2500: the frame extent is the rows this PRIMITIVE WRITES, not a hardcoded 448. The first
// version assumed a 448-row frame for every surface, which made the RT->display copies
// (fbp=117/304 sampling tbp0=5984) look like self-aliases: at 448 rows a buffer based at page 117
// runs to page 257 and swallows 187, but the display buffer is 224 rows (line-doubled field) and
// ends at page 187 EXACTLY -- adjacent, not overlapping. Between 10,000 and 100,000 primitives per
// 500 presents were being refused on that false positive.
//
// This mirrors the GPU side's validated shape (12.2407): rows [y0,y1] for the frame, the WHOLE
// texture for the source, and whole rows on the X axis because the swizzle interleaves columns
// within a page.
// 12.2503: bound the TEXTURE by the rows this primitive actually samples, not by the whole declared
// texture. 12.2502 measured the refusal costing 21% of the threading gain, and the critic showed
// what fires live is RT->display copies (fbp=117/304/439 against tbp0=5984) whose "overlap" comes
// entirely from charging a 1024-tall declared texture its full 2.6 MB extent -- which swallows most
// of VRAM whatever the destination. Those are FALSE POSITIVES: source and destination are genuinely
// different surfaces.
//
// Only sound for FST (raw UV). Under STQ the coordinate needs a per-pixel divide and cannot be
// bounded from the vertices, so that path keeps the whole-texture extent -- conservative, per
// 12.2403's direction.
static bool GSBandSelfAlias(const GSDrawState &state, int yMin, int yMax,
                            int vMin, int vMax)
{
    if (!state.prim.tme) return false;
    if (yMax < yMin) return false;
    const uint64_t kVram = 4ull * 1024ull * 1024ull;
    const uint64_t fbBase  = (uint64_t)state.context.frame.fbp * 8192ull;
    const uint64_t fbBpp   = (state.context.frame.psm == 2u || state.context.frame.psm == 10u) ? 2ull : 4ull;
    const uint64_t fbRowBytes = (uint64_t)state.context.frame.fbw * 64ull * fbBpp;
    const uint64_t fbLo = fbBase + (uint64_t)(yMin < 0 ? 0 : yMin) * fbRowBytes;
    const uint64_t fbBytes = (uint64_t)((yMax - (yMin < 0 ? 0 : yMin)) + 1) * fbRowBytes;
    const uint64_t txBase  = (uint64_t)state.context.tex0.tbp0 * 256ull;
    const uint64_t txBpp   = (state.context.tex0.psm == 19u || state.context.tex0.psm == 20u) ? 1ull : 4ull;
    // 12.2518: tbw==0 gave txBytes==0 -> no overlap -> banded. An under-refusal by construction,
    // and under-refusing is the direction that renders wrongly (12.2403). Treat 0 as 1.
    const uint64_t txBw = (uint64_t)(state.context.tex0.tbw ? state.context.tex0.tbw : 1u);
    const uint64_t txRowBytes = txBw * 64ull * txBpp;
    uint64_t txLo = txBase;
    uint64_t txBytes = (uint64_t)state.textureHeight * txRowBytes;
    // 12.2518: REGION_REPEAT/REGION_CLAMP (wms/wmt > 1) address OUTSIDE 2^TH, so the sampled-row
    // bound derived from the vertices understates the real footprint. Fall back to the whole
    // texture there, as the STQ path already does.
    const uint32_t wms = (uint32_t)(state.context.clamp & 3ull);
    const uint32_t wmt = (uint32_t)((state.context.clamp >> 2) & 3ull);
    if (state.prim.fst && wms <= 1u && wmt <= 1u && vMax >= vMin && vMin >= 0 &&
        (uint32_t)vMax < (uint32_t)state.textureHeight)
    {
        txLo    = txBase + (uint64_t)vMin * txRowBytes;
        txBytes = (uint64_t)(vMax - vMin + 1) * txRowBytes;
    }
    // 12.2501: the DEPTH surface too. The predicate compared frame-vs-texture only, but a texture
    // that aliases the ZBUF is the identical hazard: band j's sampler reads bytes band i is writing
    // as depth. Nothing about the race cares which surface the write went to. zbp is in PAGES like
    // fbp (ZBUF.ZBP, units of 2048 words), and the depth extent uses the same primitive row range.
    const uint64_t zBase = (uint64_t)state.context.zbuf.zbp * 8192ull;
    const uint64_t zBpp  = (state.context.zbuf.psm == 50u) ? 2ull : 4ull;   // 50 = PSMZ16
    const uint64_t zRowBytes = (uint64_t)state.context.frame.fbw * 64ull * zBpp;
    const uint64_t zLo = zBase + (uint64_t)(yMin < 0 ? 0 : yMin) * zRowBytes;
    const uint64_t zBytes = state.context.zbuf.zmask
                          ? 0ull    // depth writes masked off: nothing to race against
                          : (uint64_t)((yMax - (yMin < 0 ? 0 : yMin)) + 1) * zRowBytes;
    // 12.2518: THE CLUT. A PSMT4/PSMT8/PSMT8H texture reads its palette from tex0.cbp for every
    // texel, and cbp was never compared against the surfaces being written -- so a CLUT sitting
    // inside rows another band writes raced with nothing to catch it. 12.2512 established these
    // formats are live on this title ([bltbuf] dpsm=20 and dpsm=27), so this is not hypothetical.
    // Extent: CSM1 CT32 is 256 entries x 4 bytes; charge the full 1 KB regardless of csa, which
    // over-estimates in the conservative direction.
    const uint32_t tp = (uint32_t)state.context.tex0.psm;
    const bool paletted = (tp == 19u || tp == 20u || tp == 27u || tp == 36u || tp == 44u);
    uint64_t clLo = 0ull, clBytes = 0ull;
    if (paletted)
    {
        clLo = (uint64_t)state.context.tex0.cbp * 256ull;
        clBytes = 1024ull;
        if (clLo + clBytes > kVram) return true;
    }
    if (fbLo + fbBytes > kVram || txLo + txBytes > kVram) return true;
    if (zBytes != 0ull && zLo + zBytes > kVram) return true;
    const bool hitFb = (fbLo < txLo + txBytes) && (txLo < fbLo + fbBytes);
    const bool hitZ  = (zBytes != 0ull) && (zLo < txLo + txBytes) && (txLo < zLo + zBytes);
    const bool hitCl = (clBytes != 0ull) &&
                       (((fbLo < clLo + clBytes) && (clLo < fbLo + fbBytes)) ||
                        ((zBytes != 0ull) && (zLo < clLo + clBytes) && (clLo < zLo + zBytes)));
    const bool hit = hitFb || hitZ || hitCl;
    if (hit)
    {
        static std::atomic<unsigned long long> s_n{0ull};
        const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed);
        // 12.2499: report on a LOG schedule, not every millionth. The first version printed at
        // k==0 and every 1e6, so "1 primitives" meant "at least one" and the magnitude -- the
        // number that decides whether this coarse extent over-refuses -- was invisible. A counter
        // whose reporting schedule hides its own size is the same defect as a probe that is off by
        // default.
        bool report = (k < 4ull);
        for (unsigned long long d = 10ull; d <= 100000000ull && !report; d *= 10ull)
            if (k + 1ull == d) report = true;
        if (report)
        {
            std::fprintf(stderr, "[bandalias] %llu primitives forced single-band: texture overlaps"
                                 " %s (fbp=%u zbp=%u tbp0=%u)%c",
                         k + 1ull, hitCl ? "its CLUT" : (hitFb ? (hitZ ? "frame+depth" : "its own target")
                                                       : "the DEPTH buffer"),
                         (unsigned)state.context.frame.fbp, (unsigned)state.context.zbuf.zbp,
                         (unsigned)state.context.tex0.tbp0, 10);
            // 12.2503: WHY it fired. Bounding the texture by the sampled V range changed the count
            // by nothing, so the bound is not reaching these primitives -- print the inputs that
            // decide it rather than guessing which of fst/vRange/extent is responsible.
            std::fprintf(stderr,
                "[bandalias]     fst=%u fbw=%u tbw=%u texH=%u  y=[%d,%d] v=[%d,%d]"
                "  fb=[%llu,%llu) tx=[%llu,%llu)%c",
                (unsigned)state.prim.fst, (unsigned)state.context.frame.fbw,
                (unsigned)state.context.tex0.tbw, (unsigned)state.textureHeight,
                yMin, yMax, vMin, vMax,
                (unsigned long long)fbLo, (unsigned long long)(fbLo + fbBytes),
                (unsigned long long)txLo, (unsigned long long)(txLo + txBytes), 10);
            std::fflush(stderr);
        }
    }
    return hit;
}

// 12.2533: forward declaration -- the definition sits with the other probe flags further down,
// but DrawPrimitive is the writer and comes first in the file.
extern thread_local int g_eligNow;

// ===== PLAN 12.2560: THREE UNCACHED getenv CALLS PER PRIMITIVE =====
// DrawPrimitive called std::getenv three times on EVERY primitive -- PS2X_STRIPX once and
// PS2X_BASEALIGN twice -- to decide whether to run diagnostics that are off in every real run.
// Every other env read on this runtime's hot path is inside a `static const` initialiser; these
// three were not. On Windows the UCRT getenv takes a critical section and linear-scans the whole
// inherited environment, and runlog.ps1 hands the process a full PowerShell environment plus its
// own variables. At ~330 primitives per present that is ~1000 environment scans per present, in
// the middle of the loop whose cost the entire GIF/GS budget is attributed to.
//
// Hoisted to file scope rather than to function-local `static const`: a magic static costs a
// thread-safe-initialisation guard load on every call, and 12.2529 already had to move three of
// those out of a hot loop after adding them. Namespace-scope dynamic initialisation runs once
// before main and costs a plain load thereafter.
//
// These gate diagnostics only. Rendered output is unchanged by construction.
const bool g_dpStripX    = (std::getenv("PS2X_STRIPX")    != nullptr);
const bool g_dpBaseAlign = (std::getenv("PS2X_BASEALIGN") != nullptr);
// PS2X_GETENVSLOW=1 restores the per-primitive lookups, so the A/B runs on ONE binary. Comparing
// a fixed build against an older log would be the cross-binary splice 12.2557 just withdrew.
const bool g_dpEnvSlow   = (std::getenv("PS2X_GETENVSLOW") != nullptr);

// 12.2774: the non-raster budget (12.2536's 28.9 ms) is the premise M3 rests on, and it has never
// been re-measured on this binary. xgkick is 67% of the frame but contains BOTH GIF packet assembly
// and rasterisation. Time the rasteriser itself and subtract -- the technique 12.2759 validated.
// Depth-guarded: 12.2758 charged the same nanoseconds three times by ignoring nesting.
unsigned long long g_rasterNs = 0ull, g_rasterN = 0ull;
// 12.2828: a THREAD-LOCAL twin. 12.2804 subtracted the shared counter from an EE-thread interval
// and got exactly 0.00 on every sample, because rasterisation advances it concurrently on the
// submit thread. Only rasterisation performed BY THIS THREAD is inside a caller's scope.
thread_local unsigned long long g_rasterNsTL = 0ull;
static thread_local unsigned g_rasterDepth = 0u;
// 12.2825: GATED. As written in 12.2774 this took a steady_clock pair on EVERY DrawPrimitive --
// an unconditional instrument in a shipped path, which is 12.2236's error and the one this file
// has recorded four times. PS2X_RASTIME=1 turns it on; off, it costs one predicted branch.
static const bool g_rasTimeOn = [] {
    const char *e = std::getenv("PS2X_RASTIME");
    return e != nullptr && e[0] != '0';
}();
// 12.2867: the sampler's blind spot. Bumped ONLY on the EE thread and only when the sampler
// asked for it -- off, this is one relaxed load of a cached atomic per outermost draw.
extern std::atomic<unsigned> g_eeRasterBusy;
extern std::atomic<unsigned long long> g_eeThreadTag;
static const bool g_sampNoRastGs = [] {
    const char *ev = std::getenv("PS2X_SAMPNORAST");
    return ev != nullptr && ev[0] != '0';
}();
static bool ps2xIsEeThread()
{
    static thread_local const unsigned long long myTag = (unsigned long long)
        std::hash<std::thread::id>{}(std::this_thread::get_id());
    return myTag == g_eeThreadTag.load(std::memory_order_relaxed);
}
namespace { struct RasterScope {
    std::chrono::steady_clock::time_point t0; bool on; bool ee;
    RasterScope() : on(g_rasTimeOn && g_rasterDepth == 0u),
                    ee(g_sampNoRastGs && g_rasterDepth == 0u && ps2xIsEeThread())
    { ++g_rasterDepth;
      if (ee) g_eeRasterBusy.fetch_add(1u, std::memory_order_relaxed);
      if (on) t0 = std::chrono::steady_clock::now(); }
    ~RasterScope() {
        --g_rasterDepth;
        if (ee) g_eeRasterBusy.fetch_sub(1u, std::memory_order_relaxed);
        if (!on) return;
        const unsigned long long _d = (unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t0).count();
        g_rasterNs += _d;
        g_rasterNsTL += _d;   // 12.2828
        { extern unsigned long long g_selfRaster; g_selfRaster += _d; }   // 12.3121: innermost, self == inclusive
        ps2x::g_selfChildNs += _d;   // 12.3121: and it is a CHILD of whatever timed it
        ++g_rasterN;
    }
}; }

void GSCpuBackend::DrawPrimitive(const GSPrimitiveBatch &batch)
{
    const RasterScope rasterT_;
    // 12.2533: one eligibility call per BATCH. batch.state is used (the `state` alias is declared
    // further down), the same care 12.2509's PSM census needed at this spot.
    {
        static const bool s_pe = []() {
            const char *e = std::getenv("PS2X_ELIGCFG");
            return e != nullptr && e[0] != '0';
        }();
        if (s_pe)
        {
            g_eligNow = ps2x::gs::GlSpriteEligibility(batch);
            if (g_eligNow >= 0 && g_eligNow < 16)
                GSInternal::g_primByElig[g_eligNow].fetch_add(1ull, std::memory_order_relaxed);
        }
    }
    // 12.2510: moved to the TOP of DrawPrimitive. It previously sat AFTER the PS2X_NORASTER
    // early return, so the enumeration would have been silently empty under NORASTER -- the
    // run that produced it had NORASTER off, so the result stands, but a census whose
    // completeness depends on an unrelated flag is one flag away from reading as "nothing
    // occurs". Nothing precedes it now.
    // ===== PLAN 12.2509: WHICH PSMs ARE EVER RENDER TARGETS? =====
    // The one blocker to adopting PS2X_RASTER_THREADS>1 as a default is PSMT4: 12.2281's 32-row
    // band snap exists because two nibbles of a P4 byte belong to rows differing in y, and no arm
    // covers it because a P4 render target is what it would take. If the game never renders TO a
    // P4 target, the hazard cannot arise through banding at all -- transfers are not banded.
    //
    // The sprite reject census answers this for sprites (zero "frame PSM unsupported" across every
    // log, 79,395 sprite batches) but NOT for the 52% of batches that are non-sprites, because
    // GlSpriteEligibility returns kSprNotSprite before it looks at frame.psm. [rastdump] does not
    // record FRAME.PSM either (12.2485). One bitmask over every primitive closes it, and reports
    // only when a psm is seen for the FIRST time -- so it is silent once the set is known.
    {
        static std::atomic<uint64_t> s_fpsmSeen{0ull};
        const uint32_t fp = (uint32_t)batch.state.context.frame.psm & 63u;
        const uint64_t bit = 1ull << fp;
        if ((s_fpsmSeen.fetch_or(bit, std::memory_order_relaxed) & bit) == 0ull)
        {
            const uint64_t now = s_fpsmSeen.load(std::memory_order_relaxed) | bit;
            std::fprintf(stderr, "[fpsm] NEW frame.psm=%u (prim.type=%u)  set so far:", fp,
                         (unsigned)batch.state.prim.type);
            for (uint32_t i = 0; i < 64u; ++i)
                if (now & (1ull << i)) std::fprintf(stderr, " %u", i);
            std::fprintf(stderr, "%c", 10);
            std::fflush(stderr);
        }
    }
    const GSDrawState &state = batch.state;
    const auto &ctx = state.context;

    // ===== [stripx] PLAN 12.2207 =====
    // The comb is a ~7 px bright band at x = 34 (mod 36) in the 576-wide RT, 16 of them, phase-stable
    // across frames of very different brightness. A blend or alpha defect has no reason to prefer a
    // fixed x; a DRAW does. So: histogram the x-extents of every primitive writing fbp=187, mod 36.
    //   extents tile at 36 / cluster near 34  -> the target is drawn in 16 vertical strips and the
    //                                            comb is a strip-seam defect. Hunt over.
    //   extents are full-width                -> the stripe is generated WITHIN one primitive, which
    //                                            excludes seams and points at the texture/shading path.
    if ((g_dpEnvSlow ? (std::getenv("PS2X_STRIPX") != nullptr) : g_dpStripX)
        && ctx.frame.fbp == 187u)
    {
        static std::atomic<uint64_t> hMin[36] = {};
        static std::atomic<uint64_t> hMax[36] = {};
        static std::atomic<uint64_t> nPrim{0ull}, nFull{0ull}, nRep{0ull};
        int lo = 1 << 30, hi = -(1 << 30);
        for (uint32_t i = 0u; i < batch.vertexCount; ++i)
        {
            const int xv = (int)(batch.vertices[i].x);
            if (xv < lo) lo = xv;
            if (xv > hi) hi = xv;
        }
        if (hi >= lo)
        {
            const int ox = (int)ctx.xyoffset.ofx / 16;
            int a = lo - ox, b = hi - ox;
            if (a < 0) a = 0;
            if (b < 0) b = 0;
            hMin[((a % 36) + 36) % 36].fetch_add(1ull, std::memory_order_relaxed);
            hMax[((b % 36) + 36) % 36].fetch_add(1ull, std::memory_order_relaxed);
            if ((b - a) >= 512) nFull.fetch_add(1ull, std::memory_order_relaxed);
            const uint64_t n = nPrim.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            if ((n % 200000ull) == 0ull && nRep.fetch_add(1ull) < 12ull)
            {
                std::fprintf(stderr, "[stripx] n=%llu fullWidth(>=512px)=%llu\n",
                             (unsigned long long)n, (unsigned long long)nFull.load());
                std::fprintf(stderr, "[stripx]   xmin mod 36:");
                for (uint32_t k = 0u; k < 36u; ++k)
                    std::fprintf(stderr, " %llu", (unsigned long long)hMin[k].load());
                std::fprintf(stderr, "\n[stripx]   xmax mod 36:");
                for (uint32_t k = 0u; k < 36u; ++k)
                    std::fprintf(stderr, " %llu", (unsigned long long)hMax[k].load());
                std::fprintf(stderr, "\n");
            }
        }
    }

    // ===== [basealign] PLAN 12.2185 =====
    // 12.2184 fixed addrCT32 dropping `base & 31`. FBP/ZBP are page-granular and could never expose
    // it; TBP0 and CBP are BLOCK-granular and would have been 100% wrong. Whether THIS GAME ever
    // issues a non-page-aligned base was NOT established: the 57 tbp0 values in the logs are all
    // %32==0, but that census is capped at 24 slots AND scoped to sprites, and cbp was never measured.
    // Two traps avoided deliberately:
    //   (a) COUNTERS ONLY -- no table, no slots, nothing to overflow. The capped-probe trap that
    //       produced eight wrong answers this session cannot apply here.
    //   (b) sited in DrawPrimitive, NOT in the sprite census. The first version of this probe was
    //       nested inside `if (PS2X_SPRITECENSUS)` and so never executed -- 5th occurrence of the
    //       half-wired probe -- and gating on it would have scoped the answer to sprites alone.
    if (g_dpEnvSlow ? (std::getenv("PS2X_BASEALIGN") != nullptr) : g_dpBaseAlign)
    {
        static std::atomic<uint64_t> nA{0ull}, nU{0ull}, nR{0ull};
        static std::atomic<uint32_t> firstBad{0xFFFFFFFFu};
        const uint32_t tb = ctx.tex0.tbp0;
        if ((tb & 31u) == 0u) nA.fetch_add(1ull, std::memory_order_relaxed);
        else { nU.fetch_add(1ull, std::memory_order_relaxed);
               uint32_t expv = 0xFFFFFFFFu; firstBad.compare_exchange_strong(expv, tb); }
        const uint64_t tot = nA.load() + nU.load();
        if ((tot % 500000ull) == 0ull && nR.fetch_add(1ull) < 40ull)
            std::fprintf(stderr,
                         "[basealign] TBP0 over ALL primitives: aligned=%llu  UNALIGNED=%llu"
                         "  firstUnaligned=%u\n",
                         (unsigned long long)nA.load(), (unsigned long long)nU.load(),
                         firstBad.load());
    }

    // CBP, same site and same rules. The first version sat inside `if (PS2X_CLUTPROBE)` and never
    // ran -- 6th occurrence of the half-wired probe in this session. CBP is a BLOCK index
    // (gs_cpu_backend.cpp uses `c.cbp * 256u`, and a GS block is 256 bytes), so cbp % 32 is exactly
    // the intra-page offset that 12.2184's addrCT32 bug discarded.
    if (g_dpEnvSlow ? (std::getenv("PS2X_BASEALIGN") != nullptr) : g_dpBaseAlign)
    {
        static std::atomic<uint64_t> cA{0ull}, cU{0ull}, cR{0ull};
        static std::atomic<uint32_t> cFirst{0xFFFFFFFFu};
        // "The CBP register holds an unaligned value" is NOT "an unaligned CBP is actually used to
        // fetch a palette". This session has repeatedly mistaken a value present in state for a value
        // in use, so the census is gated to primitives that ACTUALLY sample a CLUT format:
        // TME on, and psm in {T8=19, T4=20, T8H=27, T4HL=36, T4HH=44} (gs_types.h:25-29).
        const uint32_t cb = ctx.tex0.cbp;
        const uint32_t ps = static_cast<uint32_t>(ctx.tex0.psm);
        const bool clutFmt = (ps == 19u || ps == 20u || ps == 27u || ps == 36u || ps == 44u);
        const bool usesClut = (state.prim.tme != 0) && clutFmt;
        static std::atomic<uint64_t> uA{0ull}, uU{0ull};
        // 12.2186: firstUnaligned was recorded ONLY in the all-primitives branch below, and then
        // reported on the CLUT-SAMPLING row -- an ungated value attributed to a gated population.
        // That is rule mCCclii (a probe's gate is part of its key) broken one paragraph after it was
        // coined. The gated population now carries its own first value.
        static std::atomic<uint32_t> uFirst{0xFFFFFFFFu};
        if (usesClut)
        {
            if ((cb & 31u) == 0u) uA.fetch_add(1ull, std::memory_order_relaxed);
            else { uU.fetch_add(1ull, std::memory_order_relaxed);
                   uint32_t e3 = 0xFFFFFFFFu; uFirst.compare_exchange_strong(e3, cb); }
        }
        if ((cb & 31u) == 0u) cA.fetch_add(1ull, std::memory_order_relaxed);
        else { cU.fetch_add(1ull, std::memory_order_relaxed);
               uint32_t e2 = 0xFFFFFFFFu; cFirst.compare_exchange_strong(e2, cb); }
        const uint64_t t2 = cA.load() + cU.load();
        if ((t2 == 1ull || (t2 % 500000ull) == 0ull) && cR.fetch_add(1ull) < 40ull)
            std::fprintf(stderr,
                         "[basealign] CBP: allPrims aligned=%llu UNALIGNED=%llu | "
                         "CLUT-SAMPLING prims aligned=%llu UNALIGNED=%llu | firstUnaligned allPrims=%u CLUT=%u\n",
                         (unsigned long long)cA.load(), (unsigned long long)cU.load(),
                         (unsigned long long)uA.load(), (unsigned long long)uU.load(),
                         cFirst.load(), uFirst.load());
    }

    // S12.2063: VERTEX COLOURS SPLIT BY tme, AT A SITE ALL PRIMITIVES REACH.
    // [greensrc] found NO green source in combineTexture across 250M calls -- but that function
    // only runs for TEXTURED draws, so untextured (tme=0) primitives were invisible to it by
    // construction. The bars are an additive blend of a source with R,B ~ 0, and an untextured
    // additive draw takes its colour straight from the VERTEX colour. DrawPrimitive is reached by
    // every primitive type, textured or not (rule mCCcliii: site the probe where nothing is
    // excluded). Ungated scope -- not nested in another probe's condition (rule mCCcxlix).
    {
        static const bool s_vg = [] {
            const char *e = std::getenv("PS2X_VGREEN");
            const bool on = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[vgreen] REGISTERED enabled=%d (PS2X_VGREEN)%c", on ? 1 : 0, 10);
            std::fflush(stderr);
            return on;
        }();
        if (s_vg && !batch.vertices.empty())
        {
            static std::atomic<unsigned long long> s_n0{0ull}, s_n1{0ull};
            static std::atomic<unsigned long long> s_g0{0ull}, s_g1{0ull};
            static std::atomic<unsigned long long> s_d0{0ull}, s_d1{0ull};
            static std::atomic<unsigned long long> s_tot{0ull};
            // S12.2067: TEST EVERY VERTEX, NOT JUST THE FIRST.
            // All prior green counts read vertices[0] only, so a primitive whose SECOND or THIRD
            // vertex is green was invisible to every elimination so far. That was the single
            // remaining route by which a (0,G,0) source could enter, and it is cheap to close.
            const GSVertex &v = batch.vertices[0];
            unsigned r = v.r, g = v.g, b = v.b;
            bool exact = false, dom = false;
            for (size_t vi = 0; vi < batch.vertices.size(); ++vi)
            {
                const unsigned rr = batch.vertices[vi].r;
                const unsigned gg = batch.vertices[vi].g;
                const unsigned bb = batch.vertices[vi].b;
                if (rr == 0u && bb == 0u && gg > 0u) exact = true;
                // ===== PLAN 12.2138: THE THRESHOLD WAS ABOVE THE SIGNAL. =====
                // 12.2135 read "greenDom=0 across 3.5M primitives" as a total elimination. But the
                // bar source is around g=62 with dG=+43.8, and this predicate demanded g>64 with a
                // 48-unit margin -- it could not fire on the very thing it was built to find. That
                // is rule mCCcxiii (a threshold detector reports its threshold) inside my own probe,
                // one section after I wrote the rule.
                if (gg > 24u && gg > rr + 12u && gg > bb + 12u)
                {
                    dom = true;
                    r = rr; g = gg; b = bb;   // report the green vertex, not vertex 0
                    { unsigned prev = g_vgreenMaxG.load(std::memory_order_relaxed);
                      while (gg > prev && !g_vgreenMaxG.compare_exchange_weak(prev, gg)) {} }
                }
            }
            const bool tex   = (state.prim.tme != 0u);
            // S12.2065: WHERE DO THE GREEN-DOMINANT PRIMITIVES LAND?
            // 1,054 of 453,905 textured primitives (0.23%) carry a green-dominant first vertex.
            // The bars sit at x ~ 70,151,232,313,394,475,557 with ~81px pitch. If these primitives
            // land there, they ARE the bars; if they are scattered, they are unrelated.
            // Histogram their screen-x centre into 640 columns.
            if (dom)
            {
                static std::atomic<unsigned long long> s_gcol[640];
                static std::atomic<unsigned long long> s_gn{0ull};
                const int ofxPix = ctx.xyoffset.ofx >> 4;
                float mnx = batch.vertices[0].x, mxx = mnx;
                for (size_t vi = 1; vi < batch.vertices.size(); ++vi)
                {
                    const float xv = batch.vertices[vi].x;
                    if (xv < mnx) mnx = xv;
                    if (xv > mxx) mxx = xv;
                }
                const int cx = (int)((mnx + mxx) * 0.5f) - ofxPix;
                if (cx >= 0 && cx < 640) s_gcol[cx].fetch_add(1ull, std::memory_order_relaxed);
                if ((s_gn.fetch_add(1ull, std::memory_order_relaxed) + 1ull) % 500ull == 0ull)
                {
                    unsigned long long mx8[8] = {}; int mi8[8] = {};
                    for (int c = 0; c < 640; ++c)
                        for (int z = 0; z < 8; ++z)
                            if (s_gcol[c].load(std::memory_order_relaxed) > mx8[z])
                            {
                                for (int w = 7; w > z; --w) { mx8[w]=mx8[w-1]; mi8[w]=mi8[w-1]; }
                                mx8[z]=s_gcol[c].load(std::memory_order_relaxed); mi8[z]=c; break;
                            }
                    std::fprintf(stderr, "[vgreen] GREENDOM columns (top8 of %llu):",
                                 s_gn.load(std::memory_order_relaxed));
                    for (int z = 0; z < 8; ++z)
                        std::fprintf(stderr, " x=%d:%llu", mi8[z], mx8[z]);
                    std::fprintf(stderr, " | span=%.0f..%.0f%c", (double)mnx - ofxPix,
                                 (double)mxx - ofxPix, 10);
                    std::fflush(stderr);
                }
            }
            if (tex) { s_n1.fetch_add(1ull, std::memory_order_relaxed);
                       if (exact) s_g1.fetch_add(1ull, std::memory_order_relaxed);
                       if (dom)   s_d1.fetch_add(1ull, std::memory_order_relaxed); }
            else     { s_n0.fetch_add(1ull, std::memory_order_relaxed);
                       if (exact) s_g0.fetch_add(1ull, std::memory_order_relaxed);
                       if (dom)   s_d0.fetch_add(1ull, std::memory_order_relaxed); }
            if ((s_tot.fetch_add(1ull, std::memory_order_relaxed) + 1ull) % 100000ull == 0ull)
            {
                std::fprintf(stderr,
                             "[vgreen] prims=%llu | UNTEXTURED n=%llu (0,G,0)=%llu greenDom=%llu"
                             " | TEXTURED n=%llu (0,G,0)=%llu greenDom=%llu | now rgb=(%u,%u,%u) tme=%u"
                             " | maxGreenDomG=%u%c",
                             s_tot.load(std::memory_order_relaxed),
                             s_n0.load(std::memory_order_relaxed),
                             s_g0.load(std::memory_order_relaxed),
                             s_d0.load(std::memory_order_relaxed),
                             s_n1.load(std::memory_order_relaxed),
                             s_g1.load(std::memory_order_relaxed),
                             s_d1.load(std::memory_order_relaxed),
                             r, g, b, (unsigned)state.prim.tme,
                             g_vgreenMaxG.load(std::memory_order_relaxed), 10);
                std::fflush(stderr);
            }
        }
    }
    // ===== PLAN 12.2156: HOW MANY PRIMITIVES IS THE DEPOSITOR DRAW MADE OF, AND HOW WIDE? =====
    // 12.2155 concluded the comb is in the source CONTENT because the sampled texel differs +28.16
    // between bar and neighbour columns. But 12.2154 found 482 SHARED (u,v) bins where the two
    // classes agree to +0.368 -- so they DO overlap in texture space, and the +28.16 must come from
    // the NON-overlapping part, i.e. from bar columns mapping to different (u,v). "Two disjoint
    // column sets sample different texels" is something ordinary content produces for free; what it
    // does not explain by itself is why the difference is PERIODIC at 36 px.
    // A periodic UV mapping would. If the composite is drawn as ~16 quads across the screen, each
    // seam falls at a 36 px interval and each strip samples its own slice of the texture. That is
    // 12.2127b's strip-seam hypothesis, whose ONLY refutation was [edgehist] -- which 12.2135 later
    // proved a NULL PROBE (no fbp filter, unweighted, ~64 samples/frame against a ~2083/bin noise
    // floor). It was therefore never actually tested. Measure it directly.
    {
        static const bool s_px2 = [] {
            const char *e = std::getenv("PS2X_PRIMX");
            const bool v = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[primx] REGISTERED on=%d (PS2X_PRIMX)%c", v ? 1 : 0, 10);
            std::fflush(stderr);
            return v;
        }();
        if (s_px2 && !batch.vertices.empty() && ctx.frame.fbp == 187u && state.prim.tme &&
            (ctx.tex0.tbp0 == 11968u || ctx.tex0.tbp0 == 12544u || ctx.tex0.tbp0 == 12608u ||
             ctx.tex0.tbp0 == 12000u))
        {
            static std::mutex s_m3;
            static unsigned long long s_wHist[80] = {};
            static unsigned long long s_lHist[36] = {};
            static unsigned long long s_nPrim = 0ull, s_rep3 = 0ull;
            std::lock_guard<std::mutex> lk3(s_m3);
            const int ofx = (int)(ctx.xyoffset.ofx >> 4);
            float mn = batch.vertices[0].x, mx = mn;
            for (size_t vi = 1; vi < batch.vertices.size(); ++vi)
            { const float xv = batch.vertices[vi].x; if (xv < mn) mn = xv; if (xv > mx) mx = xv; }
            const int x0 = (int)mn - ofx, x1 = (int)mx - ofx;
            const int w = x1 - x0;
            if (w >= 0 && w < 640) { int b3 = w / 8; if (b3 > 79) b3 = 79; ++s_wHist[b3]; }
            { int lm = x0 % 36; if (lm < 0) lm += 36; ++s_lHist[lm]; }
            ++s_nPrim;
            if ((++s_rep3 % 200000ull) == 0ull)
            {
                std::fprintf(stderr, "%c[primx] depositor primitives: n=%llu%c", 10,
                             (unsigned long long)s_nPrim, 10);
                std::fprintf(stderr, "    width histogram (8 px bins, non-empty):");
                for (unsigned q = 0u; q < 80u; ++q)
                    if (s_wHist[q]) std::fprintf(stderr, " [%u-%u]:%llu", q * 8u, q * 8u + 7u,
                                                 (unsigned long long)s_wHist[q]);
                std::fprintf(stderr, "%c    left-edge mod 36:", 10);
                for (unsigned q = 0u; q < 36u; ++q)
                    if (s_lHist[q]) std::fprintf(stderr, " %u:%llu", q, (unsigned long long)s_lHist[q]);
                std::fprintf(stderr, "%c", 10);
                std::fflush(stderr);
                for (unsigned q = 0u; q < 80u; ++q) s_wHist[q] = 0ull;
                for (unsigned q = 0u; q < 36u; ++q) s_lHist[q] = 0ull;
            }
        }
    }

    // S12.1619: [draworder] -- THE ONE THING [rastdump] STRUCTURALLY CANNOT REPORT.
    //
    // [rastdump] sorts by pixel count and aggregates across frames, so it licenses no claim
    // about the ORDER draws are submitted in (rule mClix). But the remaining question IS an
    // ordering question: content draws write luma 22..255 into fbp=187, yet the frame that
    // reaches the display is a flat 68..121. Either something late flattens it, or the rich
    // content is drawn first and then buried.
    //
    // This samples the TARGET's luma min/max/mean immediately BEFORE and AFTER each draw, in
    // submission order. A draw that collapses the range shows up as a wide "before" and a
    // narrow "after", by name, with no inference required.
    //
    // An RAII guard is used deliberately: DrawPrimitive has several early returns, and a
    // hand-placed "after" scan would silently miss exactly the draws that take them.
    //
    // PS2X_DRAWORDER=<fbp> picks the target (e.g. 187). It rescans the buffer twice per draw,
    // so it is opt-in and stops after PS2X_DRAWORDER_MAX draws.
    struct DrawOrderProbe
    {
        bool on = false;
        uint32_t seq = 0u, base = 0u, bytes = 0u;
        uint32_t srcNZ = 0u, srcBase = 0u;   // 12.2091: source (render target) census at copy time
        const GSDrawState *st = nullptr;
        unsigned lo0 = 0u, hi0 = 0u; unsigned long long av0 = 0ull;
        static void scan(uint32_t base, uint32_t bytes, unsigned &lo, unsigned &hi,
                         unsigned long long &avg)
        {
            lo = 255u; hi = 0u; unsigned long long sum = 0ull, n = 0ull;
            for (uint32_t o = base; o + 4u <= base + bytes && o + 4u <= 4u*1024u*1024u; o += 64u)
            {
                uint32_t w; std::memcpy(&w, g_ps2xVram + o, 4u);
                const unsigned r = w & 0xFFu, g2 = (w >> 8) & 0xFFu, b = (w >> 16) & 0xFFu;
                const unsigned lum = (299u*r + 587u*g2 + 114u*b) / 1000u;
                if (lum < lo) lo = lum; if (lum > hi) hi = lum;
                sum += lum; ++n;
            }
            avg = n ? (sum / n) : 0ull;
        }
        ~DrawOrderProbe()
        {
            if (!on) return;
            unsigned lo1 = 0u, hi1 = 0u; unsigned long long av1 = 0ull;
            scan(base, bytes, lo1, hi1, av1);
            const auto &c = st->context;
            // Everything is widened into a local of known type first. The previous version
            // built the argument list inline and the compiler counted four fewer arguments
            // than the format string wanted -- a printf arity bug in a DIAGNOSTIC is the
            // worst kind, because it corrupts the very numbers you are about to trust.
            const unsigned uFbp   = (unsigned)c.frame.fbp;
            const unsigned uTme   = (unsigned)st->prim.tme;
            const unsigned uAbe   = (unsigned)st->prim.abe;
            const unsigned uTbp0  = (unsigned)c.tex0.tbp0;
            const unsigned uTpsm  = (unsigned)c.tex0.psm;
            const unsigned uTcc   = (unsigned)c.tex0.tcc;
            const unsigned uTfx   = (unsigned)c.tex0.tfx;
            // ctx.test and ctx.alpha are RAW REGISTER WORDS (uint64_t), not structs -- unpack
            // them the same way the [rastdump] printer does, so the two probes cannot disagree.
            // TEST: ATE b0, ATST b1-3, AREF b4-11, AFAIL b12-13, DATE b14, ZTE b16, ZTST b17-18.
            const uint64_t rawTest  = static_cast<uint64_t>(c.test);
            const uint64_t rawAlpha = static_cast<uint64_t>(c.alpha);
            const unsigned uAte   = (unsigned)(rawTest & 1ull);
            const unsigned uAtst  = (unsigned)((rawTest >> 1) & 7ull);
            const unsigned uAref  = (unsigned)((rawTest >> 4) & 0xFFull);
            const unsigned uAlpha = (unsigned)(rawAlpha & 0xFFull);
            const unsigned uFbmsk = (unsigned)c.frame.fbmsk;
            // 12.2484: the WIDTHS, in submission order. [rastdump] prints fbw and tbw but
            // aggregates and sorts by pixel count, so it cannot pair a write width to the read
            // width that follows it; [draworder] has the order and did not print the widths.
            // 12.2482 measured, over the whole run, that every PSMCT32 buffer's read-width SET
            // equals its write-width SET -- but two buffers carry more than one width on each
            // side, and one of them (fbp=374 == tbp0 11968) is the green comb's depositor. Set
            // equality is not pairing equality, and this is the field that decides it.
            const unsigned uFbw   = (unsigned)c.frame.fbw;
            const unsigned uTbw   = (unsigned)c.tex0.tbw;
            const unsigned uAv0   = (unsigned)av0;
            const unsigned uAv1   = (unsigned)av1;
            const bool collapsed  = (hi0 > lo0) && ((hi0 - lo0) > 40u) &&
                                    ((hi1 - lo1) * 2u < (hi0 - lo0));
            const char *mark = collapsed ? "   <<< RANGE COLLAPSED" : "";
            std::fprintf(stderr,
                "[draworder] #%-4u fbp=%-4u fbw=%-2u tme=%u abe=%u tbp0=%-6u tbw=%-2u tpsm=%-3u tcc=%u tfx=%u"
                " ate=%u atst=%u aref=%-3u alpha=0x%02X fbmsk=0x%08X"
                " | before[%3u..%3u avg%3u] -> after[%3u..%3u avg%3u]%s\n",
                seq, uFbp, uFbw, uTme, uAbe, uTbp0, uTbw, uTpsm, uTcc, uTfx,
                uAte, uAtst, uAref, uAlpha, uFbmsk,
                lo0, hi0, uAv0, lo1, hi1, uAv1, mark);
            std::fprintf(stderr, "   srcNZ=%u/2048 @0x%06X%s%c", srcNZ, srcBase,
                         (srcNZ == 0u) ? "  <== SOURCE EMPTY AT COPY TIME" : "", 10);
            std::fflush(stderr);
        }
    } s_doProbe;
    {
        static const uint32_t s_watchFbp = [] {
            const char *e = std::getenv("PS2X_DRAWORDER");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0xFFFFFFFFu;
        }();
        static const uint32_t s_maxDraws = [] {
            const char *e = std::getenv("PS2X_DRAWORDER_MAX");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 400u;
        }();
        static const uint32_t s_afterPresents = [] {
            const char *e = std::getenv("PS2X_DRAWORDER_AFTER");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 5u;
        }();
        if (s_watchFbp != 0xFFFFFFFFu && ctx.frame.fbp == s_watchFbp && g_ps2xVram != nullptr &&
            g_ps2xPresents.load(std::memory_order_relaxed) >= s_afterPresents)
        {
            // ===== PLAN 12.2091: SAMPLE ACROSS THE RUN, AND MEASURE THE *SOURCE*. =====
            // 12.2090 recorded 400 consecutive copies all reading before[0..0] -> after[0..0],
            // but a plain "first N" cap samples only the boot phase -- the same bias that made
            // 12.2081's gate useless. PS2X_DRAWORDER_EVERY takes every Nth draw instead.
            // And the destination alone cannot separate the two live hypotheses: "the copy runs
            // before the geometry" and "the copy runs after, but the SOURCE is empty" both give
            // after[0..0]. So census the SOURCE at the same instant -- srcNZ = non-zero 32-bit
            // words in one 8 KB page of the render target being sampled.
            static const uint32_t s_every = [] {
                const char *e = std::getenv("PS2X_DRAWORDER_EVERY");
                const uint32_t v = e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 1u;
                return v ? v : 1u;
            }();
            static std::atomic<uint32_t> s_hits{0u};
            const uint32_t hit = s_hits.fetch_add(1u, std::memory_order_relaxed);
            if ((hit % s_every) == 0u)
            {
            static std::atomic<uint32_t> s_seq{0u};
            const uint32_t seq = s_seq.fetch_add(1u, std::memory_order_relaxed);
            if (seq < s_maxDraws)
            {
                s_doProbe.on = true;
                s_doProbe.seq = seq;
                s_doProbe.st = &state;
                s_doProbe.base = ctx.frame.fbp * 8192u;
                s_doProbe.bytes = std::max<uint32_t>(ctx.frame.fbw, 1u) * 64u * 224u * 4u;
                DrawOrderProbe::scan(s_doProbe.base, s_doProbe.bytes,
                                     s_doProbe.lo0, s_doProbe.hi0, s_doProbe.av0);
                {
                    uint32_t nz = 0u;
                    const uint32_t sbase = ctx.tex0.tbp0 * 256u;   // TBP0 is in 256-byte blocks
                    if (sbase + 8192u <= (4u * 1024u * 1024u) && g_ps2xVram != nullptr)
                    {
                        for (uint32_t i = 0u; i < 2048u; ++i)
                        {
                            uint32_t w; std::memcpy(&w, g_ps2xVram + sbase + i * 4u, 4u);
                            if (w != 0u) ++nz;
                        }
                    }
                    s_doProbe.srcNZ = nz;
                    s_doProbe.srcBase = sbase;
                }
            }
            }
        }
    }
    PS2_IF_AGRESSIVE_LOGS({
        const uint32_t primitiveIndex = s_debugPrimitiveCount.fetch_add(1u, std::memory_order_relaxed);
        if (primitiveIndex < 64u)
        {
            std::cout << "[gs:prim] idx=" << primitiveIndex
                      << " type=" << static_cast<uint32_t>(state.prim.type)
                      << " tme=" << static_cast<uint32_t>(state.prim.tme)
                      << " abe=" << static_cast<uint32_t>(state.prim.abe)
                      << " fst=" << static_cast<uint32_t>(state.prim.fst)
                      << " ctxt=" << static_cast<uint32_t>(state.prim.ctxt)
                      << " fbp=" << ctx.frame.fbp
                      << " fbw=" << ctx.frame.fbw
                      << " psm=0x" << std::hex << static_cast<uint32_t>(ctx.frame.psm) << std::dec
                      << " tex0=("
                      << "tbp0=" << ctx.tex0.tbp0
                      << " tbw=" << static_cast<uint32_t>(ctx.tex0.tbw)
                      << " psm=0x" << std::hex << static_cast<uint32_t>(ctx.tex0.psm) << std::dec
                      << " tw=" << static_cast<uint32_t>(ctx.tex0.tw)
                      << " th=" << static_cast<uint32_t>(ctx.tex0.th)
                      << " tcc=" << static_cast<uint32_t>(ctx.tex0.tcc)
                      << " tfx=" << static_cast<uint32_t>(ctx.tex0.tfx)
                      << " cbp=" << ctx.tex0.cbp
                      << " cpsm=0x" << std::hex << static_cast<uint32_t>(ctx.tex0.cpsm) << std::dec
                      << " csm=" << static_cast<uint32_t>(ctx.tex0.csm)
                      << " csa=" << static_cast<uint32_t>(ctx.tex0.csa)
                      << ")"
                      << " texclut=("
                      << "cbw=" << static_cast<uint32_t>(state.texclut.cbw)
                      << " cou=" << static_cast<uint32_t>(state.texclut.cou)
                      << " cov=" << state.texclut.cov
                      << ")"
                      << " ofx=" << (ctx.xyoffset.ofx >> 4)
                      << " ofy=" << (ctx.xyoffset.ofy >> 4)
                      << " scissor=(" << ctx.scissor.x0
                      << "," << ctx.scissor.y0
                      << ")-(" << ctx.scissor.x1
                      << "," << ctx.scissor.y1 << ")"
                      << " test=0x" << std::hex << ctx.test
                      << " alpha=0x" << ctx.alpha
                      << std::dec
                      << " v0=(" << batch.vertices[0].x << "," << batch.vertices[0].y << ")"
                      << " uv0=(" << (batch.vertices[0].u >> 4) << "," << (batch.vertices[0].v >> 4) << ")"
                      << " stq0=(" << batch.vertices[0].s << "," << batch.vertices[0].t << "," << batch.vertices[0].q << ")"
                      << " v1=(" << batch.vertices[1].x << "," << batch.vertices[1].y << ")"
                      << " uv1=(" << (batch.vertices[1].u >> 4) << "," << (batch.vertices[1].v >> 4) << ")"
                      << " stq1=(" << batch.vertices[1].s << "," << batch.vertices[1].t << "," << batch.vertices[1].q << ")"
                      << " v2=(" << batch.vertices[2].x << "," << batch.vertices[2].y << ")"
                      << " uv2=(" << (batch.vertices[2].u >> 4) << "," << (batch.vertices[2].v >> 4) << ")"
                      << " stq2=(" << batch.vertices[2].s << "," << batch.vertices[2].t << "," << batch.vertices[2].q << ")"
                      << " rgba0=(" << static_cast<uint32_t>(batch.vertices[0].r) << ","
                      << static_cast<uint32_t>(batch.vertices[0].g) << ","
                      << static_cast<uint32_t>(batch.vertices[0].b) << ","
                      << static_cast<uint32_t>(batch.vertices[0].a) << ")"
                      << " rgba1=(" << static_cast<uint32_t>(batch.vertices[1].r) << ","
                      << static_cast<uint32_t>(batch.vertices[1].g) << ","
                      << static_cast<uint32_t>(batch.vertices[1].b) << ","
                      << static_cast<uint32_t>(batch.vertices[1].a) << ")"
                      << " rgba2=(" << static_cast<uint32_t>(batch.vertices[2].r) << ","
                      << static_cast<uint32_t>(batch.vertices[2].g) << ","
                      << static_cast<uint32_t>(batch.vertices[2].b) << ","
                      << static_cast<uint32_t>(batch.vertices[2].a) << ")"
                      << std::endl;
        }
    });

    PS2_IF_AGRESSIVE_LOGS({
        if ((state.prim.ctxt != 0u || ctx.frame.fbp == 150u) &&
            s_debugContext1PrimitiveCount.fetch_add(1u, std::memory_order_relaxed) < 32u)
        {
            std::cout << "[gs:copy-prim]"
                      << " type=" << static_cast<uint32_t>(state.prim.type)
                      << " tme=" << static_cast<uint32_t>(state.prim.tme)
                      << " abe=" << static_cast<uint32_t>(state.prim.abe)
                      << " fst=" << static_cast<uint32_t>(state.prim.fst)
                      << " ctxt=" << static_cast<uint32_t>(state.prim.ctxt)
                      << " fbp=" << ctx.frame.fbp
                      << " fbw=" << ctx.frame.fbw
                      << " psm=0x" << std::hex << static_cast<uint32_t>(ctx.frame.psm) << std::dec
                      << " tex0=("
                      << "tbp0=" << ctx.tex0.tbp0
                      << " tbw=" << static_cast<uint32_t>(ctx.tex0.tbw)
                      << " psm=0x" << std::hex << static_cast<uint32_t>(ctx.tex0.psm) << std::dec
                      << " tcc=" << static_cast<uint32_t>(ctx.tex0.tcc)
                      << " tfx=" << static_cast<uint32_t>(ctx.tex0.tfx)
                      << " cbp=" << ctx.tex0.cbp
                      << " cpsm=0x" << std::hex << static_cast<uint32_t>(ctx.tex0.cpsm) << std::dec
                      << " csm=" << static_cast<uint32_t>(ctx.tex0.csm)
                      << " csa=" << static_cast<uint32_t>(ctx.tex0.csa)
                      << ")"
                      << " texclut=("
                      << "cbw=" << static_cast<uint32_t>(state.texclut.cbw)
                      << " cou=" << static_cast<uint32_t>(state.texclut.cou)
                      << " cov=" << state.texclut.cov
                      << ")"
                      << " ofx=" << (ctx.xyoffset.ofx >> 4)
                      << " ofy=" << (ctx.xyoffset.ofy >> 4)
                      << " scissor=(" << ctx.scissor.x0
                      << "," << ctx.scissor.y0
                      << ")-(" << ctx.scissor.x1
                      << "," << ctx.scissor.y1 << ")"
                      << " test=0x" << std::hex << ctx.test
                      << " alpha=0x" << ctx.alpha
                      << std::dec << std::endl;
        }
    });

    // PLAN 12.1725: PS2X_NORASTER=1 -- SKIP ALL PIXEL WORK, KEEP EVERYTHING ELSE.
    //
    // ⚠⚠ THIS DELIBERATELY BREAKS RENDERING. It exists to answer one question that no passive
    // measurement can: the title screen is a SCRIPT-TIMED sequence (12.1721 -- a ladder of waits
    // on variable 1 at thresholds 15, 17, 20, 30) and this rasteriser runs it at 1.3-3.2 fps
    // against hardware's 60. If the title's failure to advance is purely the guest starving for
    // wall-clock, then removing the fill cost should let the same ladder complete in seconds.
    //
    // Gated at the primitive level rather than per-pixel so the scanline loops are skipped
    // entirely; register writes, texture uploads, VRAM transfers and present all still happen,
    // so the guest sees an unchanged GS state machine and only the pixels go missing.
    //
    // DECLARED IN ADVANCE:
    //   title advances quickly and leaves 0x32  -> the title is fill-rate starved, full stop;
    //                                              the blocker is throughput, not logic.
    //   title still parks at the same var1      -> something other than time is holding it, and
    //                                              the fill rate is a red herring for THIS gate.
    // 12.1811: set by the bank-swap detector in radiata_overrides.cpp when the FIELD bank
    // (variant 3) is registered, which 12.1810 confirmed is the moment field code starts running.
    static const bool kLateOnce = []() {
        const char *e = std::getenv("PS2X_LATE_RASTER");
        const bool on = (e != nullptr && e[0] == '1');
        g_ps2LateRaster.store(on, std::memory_order_relaxed);
        if (on)
            std::fprintf(stderr,
                         "[lateraster] ENABLED -- pixels suppressed until the field bank swaps in\n");
        return on;
    }();
    (void)kLateOnce;
    static const bool s_noRaster = []() {
        const char *e = std::getenv("PS2X_NORASTER");
        const bool on = (e != nullptr && e[0] == '1');
        std::fprintf(stderr, "[noraster] %s (PS2X_NORASTER=%s)\n",
                     on ? "ENABLED -- NO PIXELS WILL BE DRAWN" : "disabled (default)",
                     e ? e : "unset");
        std::fflush(stderr);
        return on;
    }();
    // ===== PLAN 12.1811: LATE RASTER -- SKIP PIXELS UNTIL THE FIELD IS ENTERED. =====
    // 12.1810 established the port DOES reach the field, but only with PS2X_NORASTER=1; a 1500s
    // run with the rasteriser on never reached the 0x62 handler at all (fill-rate starved, exactly
    // as 12.1725 measured). So the two things needed to answer "does the field draw" are mutually
    // exclusive under a static gate: pixels off gets you there, pixels on renders.
    // PS2X_LATE_RASTER=1 resolves that -- pixels are skipped until the bank swap to variant 3
    // (the field bank) fires, and drawn from then on. The guest sees an unchanged GS state machine
    // either way, since only the scanline loops are gated.
    // ⚠ Everything drawn BEFORE the switch is missing, so the first field frames may inherit a
    // stale or empty framebuffer. This measures "does the field rasteriser produce pixels", NOT
    // "does the game look correct".
    // 12.3259: 12.3258 measured 968 post-field-swap frames with ras=0 and vu1i=0 while GIF
    // traffic flowed. Two explanations and no evidence: the gate fires, or DrawPrimitive is
    // never reached. THIS counts both, and prints the gate's own inputs -- the thing no probe
    // in 12.3257-58 could see. Gated on PS2X_RASGATE so it costs nothing when unset.
    {
        static const bool s_on = [] { const char *e = std::getenv("PS2X_RASGATE");
                                      return e != nullptr && e[0] != '0'; }();
        if (s_on)
        {
            static unsigned long long s_enter = 0ull, s_blocked = 0ull, s_n = 0ull;
            ++s_enter;
            const bool late = g_ps2LateRaster.load(std::memory_order_relaxed);
            const bool fld  = g_ps2FieldEntered.load(std::memory_order_relaxed);
            if (s_noRaster && !(late && fld)) ++s_blocked;
            if ((s_enter % 20000ull) == 1ull && s_n < 30ull)
            {   ++s_n;
                std::fprintf(stderr, "[rasgate] DrawPrimitive entered=%llu blocked=%llu"
                                     " | noRaster=%d lateRaster=%d fieldEntered=%d%c",
                             s_enter, s_blocked, (int)s_noRaster, (int)late, (int)fld, 10);
                std::fflush(stderr); }
        }
    }
    if (s_noRaster && !(g_ps2LateRaster.load(std::memory_order_relaxed) &&
                        g_ps2FieldEntered.load(std::memory_order_relaxed)))
    {
        return;
    }

    // ===== PLAN 12.2265: BANDED DISPATCH =====
    // Run the identical primitive on every row band. Bands partition [0, 1024) -- the GS maximum
    // height -- so they cover any scissor and remain disjoint regardless of the current framebuffer
    // geometry. Band 0 executes on the calling thread, so N=1 costs nothing and creates no thread.
    // 12.2292: RAII, so the early returns (NORASTER, LATE_RASTER, degenerate scissor) are all
    // accounted rather than only the fall-through path.
    struct DrawPrimTimer {
        std::chrono::steady_clock::time_point t0;
        DrawPrimTimer() : t0(std::chrono::steady_clock::now()) {}
        ~DrawPrimTimer() {
            GSInternal::g_drawPrimNs.fetch_add(
                (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - t0).count(),
                std::memory_order_relaxed);
        }
    } _dpt;
    // 12.2281: counted HERE -- once per primitive, before any band dispatch.
    if (state.prim.type == GS_PRIM_SPRITE)
        GSInternal::g_primCount.fetch_add(1ull, std::memory_order_relaxed);
    // 12.2289: the three triangle counters, hoisted out of DrawTriangle for the same reason.
    if (state.prim.type == GS_PRIM_TRIANGLE || state.prim.type == GS_PRIM_TRISTRIP ||
        state.prim.type == GS_PRIM_TRIFAN)
    {
        ++g_ps2xTriangles;
        if (state.prim.tme) ++g_ps2xTrisTextured;
        if (state.linearFilter) ++g_ps2xTrisLinear;
    }
    {
        const int nBands = GSBand::Threads();
        if (nBands > 1)
        {
            // 12.2271: 2048, not 1024. SCAY0/SCAY1 are ELEVEN bits (gs_frontend.cpp:1672-1673,
            // `(value >> 32) & 0x7FF`), so scanlines up to 2047 are legal. At 1024 every row in
            // [1024,2047] would be claimed by NO band and silently vanish -- and only under
            // threading, so it would read as a threading rendering bug.
            // 12.2284: hand the pool the SCISSOR, which is what the guest can draw into.
            int paMin = INT_MAX, paMax = INT_MIN, paVMin = INT_MAX, paVMax = INT_MIN;
            for (uint32_t vi = 0; vi < batch.vertexCount && vi < 3u; ++vi)
            {
                const int vy = (int)batch.vertices[vi].y - ((int)state.context.xyoffset.ofy >> 4);
                if (vy < paMin) paMin = vy;
                if (vy > paMax) paMax = vy;
                            const int tv = (int)((state.prim.fst ? batch.vertices[vi].v : 0u) >> 4);
                if (tv < paVMin) paVMin = tv;
                if (tv > paVMax) paVMax = tv;
}
            // 12.2502: `&& !selfAlias` was appended to the DEGENERATE-SCISSOR condition, whose
            // fall-through `return` correctly DISCARDS the primitive. So a refused primitive was
            // not single-banded -- it was DELETED, drawing zero pixels. That is why pixels/present
            // fell 4,658,420 -> 4,286,648 at N=8, an 8% deficit I attributed in 12.2499 to guest
            // perturbation; the control refutes that outright, because run-to-run perturbation at
            // a fixed N=8 is +-0.07% (4,653,930..4,660,514) and N=1 is pixel- and hash-identical
            // across the two builds. 371,772 pixels per present were being deleted.
            //
            // 12.2497 says "The primitive still draws; it draws single-banded" and 12.2496 says
            // "fall back to nBands = 1". Neither was what this code did. The harness call site DID
            // do it (it has a real else-branch), so the two call sites took OPPOSITE actions on the
            // same predicate -- the two-spellings defect that section claims to have avoided by
            // sharing the predicate. Sharing the predicate is not sharing the behaviour.
            // 12.2505: and the same rule applies to the SAMPLED V range, which 12.2504 fixed on
            // the destination axis only. The survivors printed fb=[2490368,...) against
            // tx=[...,2492672) -- an overlap of 2,304 bytes, which at tbw=9 is exactly ONE TEXTURE
            // ROW, the mirror image of the destination-side row 12.2504 removed. v=[0,416] is 417
            // rows where the sprite samples 416.
            // 12.2504: a SPRITE's second vertex is the EXCLUSIVE bottom edge -- it covers rows
            // [y0, y1-1], not [y0, y1]. Counting the extra row made the display buffer's extent
            // 225 rows instead of 224, which pushed its end from byte 1,531,904 to 1,534,464 and
            // overlapped the scene RT's first row by exactly 2,560 bytes = ONE ROW. That single
            // off-by-one caused every one of the >=10,000 refusals per 500 presents and the entire
            // 21%% throughput cost measured in 12.2502. The diagnostic printed fb=[958464,1534464)
            // against tx=[1531904,...) and the arithmetic was immediate.
            if (state.prim.type == GS_PRIM_SPRITE && paMax > paMin) --paMax;
            if (state.prim.type == GS_PRIM_SPRITE && paVMax > paVMin) --paVMax;   // 12.2505
            // 12.2506: CLAMP THE DESTINATION TO THE SCISSOR. The extent used raw vertex coordinates, so
            // an unclipped triangle at y=[-938,1040] charged the frame 1,978 rows -- 2.4 MB -- which
            // swallowed a bloom buffer at tbp0=12096 that the primitive cannot reach. The guest cannot
            // write outside the scissor, so those rows are not part of the write set.
            {
                const int sy0 = (int)state.context.scissor.y0, sy1 = (int)state.context.scissor.y1;
                if (paMin < sy0) paMin = sy0;
                if (paMax > sy1) paMax = sy1;
            }
            if (!GSBandSelfAlias(state, paMin, paMax, paVMin, paVMax))
            {
                const auto &sc = state.context.scissor;
                const int scLo = (int)sc.y0;
                const int scHi = (int)sc.y1;
                if (scHi >= scLo)
                    GSBand::ThePool().Run([&]() { this->DrawPrimitiveBanded(batch); }, scLo, scHi,
                                          (int)sc.x0, (int)sc.x1);   // 12.2295
                return;   // degenerate scissor still discards, as before
            }
            // self-aliasing: fall through to the unbanded path below and DRAW IT
        }

    }
    DrawPrimitiveBanded(batch);
}

// The primitive dispatch proper. Split out of DrawPrimitive so the banded pool can invoke exactly
// this, once per band, with GSBand::t_bandY0/Y1 set. Everything above it in DrawPrimitive --
// state latching, the census probes, the NORASTER/LATE_RASTER gates -- must run ONCE per primitive,
// not once per band, which is why the split is here and not at the top of the function.
void GSCpuBackend::DrawPrimitiveBanded(const GSPrimitiveBatch &batch)
{
    const GSDrawState &state = batch.state;
    switch (state.prim.type)
    {
    case GS_PRIM_SPRITE:
        DrawSprite(batch);
        break;
    case GS_PRIM_TRIANGLE:
    case GS_PRIM_TRISTRIP:
    case GS_PRIM_TRIFAN:
        DrawTriangle(batch);
        break;
    case GS_PRIM_LINE:
    case GS_PRIM_LINESTRIP:
        DrawLine(batch);
        break;
    case GS_PRIM_POINT:
    {
        const GSVertex &v = batch.vertices[0];
        const auto &ctx = state.context;
        int px = static_cast<int>(v.x) - (ctx.xyoffset.ofx >> 4);
        int py = static_cast<int>(v.y) - (ctx.xyoffset.ofy >> 4);
        // 12.2270: same hazard as DrawLine -- a point has no scanline loop to clamp, so without
        // this every worker would write it.
        if (py >= GSBand::t_bandY0 && py <= GSBand::t_bandY1)
            WritePixel(state, px, py, static_cast<u32>(v.z), v.r, v.g, v.b, v.a, v.fog);
        break;
    }
    default:
        break;
    }
}


// ===== PLAN 12.2083: ATTRIBUTE THE 91.6% PIXEL LOSS TO ONE SPECIFIC GATE. =====
// [rastdump] shows 1,331 raster states rasterising 1.587e9 candidate pixels into fbp=187 and
// writing only 133.3e6 -- 91.6% lost. 748 states write LITERALLY ZERO across 1.06e9 pixels.
// The alpha test is NOT the cause: srcA recorded by NoteRasterState is the SAME variable `a`
// passed to classifyAlphaTest, and aZero is 1.62% with aMax=128, so ~98.4% pass ATST GREATER 0.
// WritePixel has exactly five exits; this counts each one so the loss is attributed rather than
// inferred. Reporting is driven by the CANDIDATE counter, never by the pass counter -- a probe
// that only reports when pixels survive cannot report "nothing survives", which is the very
// hypothesis under test (the S12.2080 gate-never-advanced trap).
namespace GSInternal
{
struct PxRejCounters
{
    std::atomic<unsigned long long> cand{0ull}, scis{0ull}, amask{0ull}, destA{0ull},
                                    zfail{0ull}, pass{0ull};
    std::atomic<unsigned long long> zSum{0ull}, sSum{0ull}, sZero{0ull}, sMax{0ull}, zGT{0ull};
    // ===== PLAN 12.2086: THE Z-WRITE SIDE. =====
    // 12.2083 proved the Z test discards 81.7% of candidates and that avgStoredZ climbs
    // monotonically (3.96M -> 14.90M of a 0xFFFFFF max) while incoming avgZ falls. That is a Z
    // buffer that is never cleared. The clear is a DRAW -- ~55 full-screen ztst=1 passes are in
    // the census -- so the question is whether those draws reach the depth write at all, and what
    // z they store. Counted separately for ztst==1 (ALWAYS, i.e. the clear) and everything else.
    std::atomic<unsigned long long> zwReach{0ull}, zwMasked{0ull}, zwNoDepth{0ull}, zwDone{0ull};
    std::atomic<unsigned long long> zwSum{0ull}, zwMax{0ull}, zwZero{0ull};
    std::atomic<unsigned long long> clrReach{0ull}, clrMasked{0ull}, clrNoDepth{0ull},
                                    clrDone{0ull}, clrSum{0ull}, clrMax{0ull}, clrZero{0ull};
    std::atomic<unsigned long long> zNeg{0ull}, zOver{0ull};
};
static PxRejCounters g_pxrej;
static std::atomic<uint32_t> g_zcZbp{0u}, g_zcPsm{0u}, g_zcFbw{0u}, g_zcHeight{416u};
static inline bool PxRejOn()
{
    static const bool s_on = []() {
        const char *e = std::getenv("PS2X_PXREJ");
        const bool v = (e != nullptr && e[0] != '0');
        std::fprintf(stderr, "[pxrej] REGISTERED on=%d%c", v ? 1 : 0, 10);
        std::fflush(stderr);
        return v;
    }();
    return s_on;
}

// ===== PLAN 12.2162: SCOPE THE REJECTION CENSUS TO ONE FRAMEBUFFER. =====
// [pxrej] is global, so it reports the whole frame's rejection mix and cannot say why ONE pass is being killed. The pass it was made for: fbp=484 (block 15488) fed from
// tbp0=5984, ALPHA=0x29, 24,936,448 candidate fragments across 128 dumps and ZERO written. It was taken for the first step of the glow. It is the after-image: it takes only pixels
// with alpha below 128, and rooms and figures are marked with 128 or more, so nothing written is the usual answer. The glow has pictures of its own in the texture memory (from
// block 11968 on) and does not read 15488. PS2X_PXREJ_FBP=<n> restricts every counter to that FRAME.FBP.
static inline uint32_t PxRejFbp()
{
    static const uint32_t s_fbp = []() -> uint32_t {
        const char *e = std::getenv("PS2X_PXREJ_FBP");
        const uint32_t v = e ? (uint32_t)std::strtoul(e, nullptr, 10) : 0xFFFFFFFFu;
        std::fprintf(stderr, "[pxrej] scope fbp=%u (0xFFFFFFFF = all)%c", v, 10);
        std::fflush(stderr);
        return v;
    }();
    return s_fbp;
}
static void PxRejReport()
{
    const unsigned long long c = g_pxrej.cand.load(), s = g_pxrej.scis.load(),
                             a = g_pxrej.amask.load(), d = g_pxrej.destA.load(),
                             zf = g_pxrej.zfail.load(), p = g_pxrej.pass.load();
    const double C = c ? (double)c : 1.0;
    std::fprintf(stderr,
        "[pxrej] cand=%llu | scissor=%llu (%.2f%%) alphamask=%llu (%.2f%%) destalpha=%llu (%.2f%%)"
        " ZFAIL=%llu (%.2f%%) PASS=%llu (%.2f%%)%c",
        c, s, 100.0*(double)s/C, a, 100.0*(double)a/C, d, 100.0*(double)d/C,
        zf, 100.0*(double)zf/C, p, 100.0*(double)p/C, 10);
    const unsigned long long n = g_pxrej.zSum.load() ? (zf + p) : (zf + p);
    if (n != 0ull)
        std::fprintf(stderr,
            "[pxrej] zTested=%llu avgZ=%.1f avgStoredZ=%.1f storedZ==0:%llu (%.2f%%)"
            " storedZmax=%llu z>storedZ:%llu (%.2f%%)%c",
            n, (double)g_pxrej.zSum.load()/(double)n, (double)g_pxrej.sSum.load()/(double)n,
            g_pxrej.sZero.load(), 100.0*(double)g_pxrej.sZero.load()/(double)n,
            g_pxrej.sMax.load(), g_pxrej.zGT.load(), 100.0*(double)g_pxrej.zGT.load()/(double)n, 10);
    {
        const unsigned long long wr = g_pxrej.zwDone.load(), cr = g_pxrej.clrDone.load();
        std::fprintf(stderr,
            "[zwrite] GEOM reach=%llu masked=%llu noDepth=%llu WROTE=%llu avgZ=%.1f maxZ=%llu z==0:%llu%c",
            g_pxrej.zwReach.load(), g_pxrej.zwMasked.load(), g_pxrej.zwNoDepth.load(), wr,
            wr ? (double)g_pxrej.zwSum.load()/(double)wr : 0.0,
            g_pxrej.zwMax.load(), g_pxrej.zwZero.load(), 10);
        std::fprintf(stderr,
            "[zwrite] CLEAR(ztst=1) reach=%llu masked=%llu noDepth=%llu WROTE=%llu avgZ=%.1f maxZ=%llu z==0:%llu%c",
            g_pxrej.clrReach.load(), g_pxrej.clrMasked.load(), g_pxrej.clrNoDepth.load(), cr,
            cr ? (double)g_pxrej.clrSum.load()/(double)cr : 0.0,
            g_pxrej.clrMax.load(), g_pxrej.clrZero.load(), 10);
        std::fprintf(stderr, "[zclamp] NEGATIVE z:%llu  OVER-RANGE z:%llu%c",
                     g_pxrej.zNeg.load(), g_pxrej.zOver.load(), 10);
    }
    std::fflush(stderr);
}
}

namespace {
inline unsigned key_tme(uint32_t k) { return k & 1u; }
inline unsigned key_abe(uint32_t k) { return (k >> 1) & 1u; }
inline unsigned key_psm(uint32_t k) { return (k >> 2) & 0x3Fu; }
inline unsigned key_tbp(uint32_t k) { return (k >> 8) & 0xFFFFu; }
}

void GSCpuBackend::WritePixel(const GSDrawState &state, int x, int y, int z, uint8_t r, uint8_t g, uint8_t b, uint8_t a, uint8_t fog)
{
    GSProf::Marker _gsm(GSProf::enabled() ? GSProf::kWritePixel : GSProf::kIdle);
    GSInternal::BumpBatched<&GSInternal::g_pixCount>();   // 12.2271
    // 12.2286: attribute this pixel to the band that drew it (-1 == single-threaded).
    if (GSBand::t_bandIndex >= 0)
        GSBand::CountBandPixel(GSBand::t_bandIndex);   // 12.2288: thread_local, no shared line
    // ===== PLAN 12.2361: THE BLEND EQUATION, THE FIELD 12.2355 MEASURED AS A BOOLEAN =====
    // 12.2355 keyed `abe` as one bit and called the result "a bounded enumeration, not an
    // open-ended port". The blend is (A - B) * C >> 7 + D, where A/B/D each select from
    // {source, dest, zero} and C selects {source alpha, dest alpha, FIX}. That is the expensive
    // combinatorial field and it was the one not enumerated. The existing [blendcensus] covers
    // only (A,B), per PRIMITIVE, and omits C, D and FIX entirely.
    // ALPHA layout: A b0-1, B b2-3, C b4-5, D b6-7, FIX b32-39.
    {
        static const bool s_bc = []() {
            const char *e = std::getenv("PS2X_BLENDCFG");
            return e != nullptr && e[0] != '0';
        }();
        if (s_bc && state.prim.abe)
        {
            enum { kSlots = 128 };
            static std::atomic<uint64_t> s_k[kSlots];
            static std::atomic<uint64_t> s_c[kSlots];
            static std::atomic<uint64_t> s_n{0ull}, s_ov{0ull}, s_next{1000000ull};
            static std::atomic<uint32_t> s_lastP{0u};
            const uint64_t al = state.context.alpha;
            const uint64_t key = 1ull
                | ((al & 3ull) << 8)            // A
                | (((al >> 2) & 3ull) << 10)    // B
                | (((al >> 4) & 3ull) << 12)    // C
                | (((al >> 6) & 3ull) << 14)    // D
                | (((al >> 32) & 0xFFull) << 16);   // FIX
            bool placed = false;
            for (int i = 0; i < kSlots && !placed; ++i)
            {
                uint64_t k = s_k[i].load(std::memory_order_relaxed);
                if (k == 0ull)
                {
                    uint64_t expect = 0ull;
                    if (s_k[i].compare_exchange_strong(expect, key, std::memory_order_relaxed)) k = key;
                    else k = expect;
                }
                if (k == key) { s_c[i].fetch_add(1ull, std::memory_order_relaxed); placed = true; }
            }
            if (!placed) s_ov.fetch_add(1ull, std::memory_order_relaxed);
            const uint64_t n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            const uint32_t pres = (uint32_t)GSInternal::g_presentTick.load(std::memory_order_relaxed);
            uint32_t lp = s_lastP.load(std::memory_order_relaxed);
            const bool byP = (pres >= lp + 50u)
                && s_lastP.compare_exchange_strong(lp, pres, std::memory_order_relaxed);
            uint64_t nx = s_next.load(std::memory_order_relaxed);
            const bool byC = (n >= nx)
                && s_next.compare_exchange_strong(nx, nx * 2ull, std::memory_order_relaxed);
            if (byP || byC)
            {
                static const char *kSel[4] = { "Cs", "Cd", "0", "?" };
                static const char *kCSel[4] = { "As", "Ad", "FIX", "?" };
                std::fprintf(stderr, "%c[blendcfg] blendedPixels=%llu present=%u overflow=%llu%c",
                             10, (unsigned long long)n, pres,
                             (unsigned long long)s_ov.load(std::memory_order_relaxed), 10);
                for (int i = 0; i < kSlots; ++i)
                {
                    const uint64_t k = s_k[i].load(std::memory_order_relaxed);
                    const uint64_t c = s_c[i].load(std::memory_order_relaxed);
                    if (k == 0ull || c == 0ull) continue;
                    const unsigned A = (unsigned)((k >> 8) & 3u), B = (unsigned)((k >> 10) & 3u);
                    const unsigned C = (unsigned)((k >> 12) & 3u), D = (unsigned)((k >> 14) & 3u);
                    std::fprintf(stderr,
                        "[blendcfg]   A=%u(%s) B=%u(%s) C=%u(%s) D=%u(%s) FIX=%3u"
                        "  -> (%s-%s)*%s>>7 + %s : %llu (%.1f%%)%c",
                        A, kSel[A], B, kSel[B], C, kCSel[C], D, kSel[D],
                        (unsigned)((k >> 16) & 0xFFu),
                        kSel[A], kSel[B], kCSel[C], kSel[D],
                        (unsigned long long)c, 100.0 * (double)c / (double)n, 10);
                }
                std::fflush(stderr);
            }
        }
    }

    {
        static const bool s_pt = []() {
            const char *e = std::getenv("PS2X_PRIMCFG");
            return e != nullptr && e[0] != '0';
        }();
        if (s_pt)
        {
            std::atomic<uint64_t> &c =
                GSInternal::g_pixByType[static_cast<uint32_t>(state.prim.type) & 7u];
            c.store(c.load(std::memory_order_relaxed) + 1ull, std::memory_order_relaxed);
        }
    }

    // 12.2533: same gate, same per-pixel site, but keyed on the GPU kernel's verdict for the
    // batch this pixel belongs to. The verdict is computed ONCE PER BATCH in DrawPrimitive and
    // stashed -- GlSpriteEligibility walks extents, and calling it per pixel would cost more than
    // the rasteriser.
    {
        extern thread_local int g_eligNow;
        static const bool s_pe = []() {
            const char *e = std::getenv("PS2X_ELIGCFG");
            return e != nullptr && e[0] != '0';
        }();
        if (s_pe && g_eligNow >= 0 && g_eligNow < 16)
        {
            std::atomic<uint64_t> &c = GSInternal::g_pixByElig[g_eligNow];
            c.store(c.load(std::memory_order_relaxed) + 1ull, std::memory_order_relaxed);
        }
    }

    // ===== PLAN 12.2355: WHAT MUST THE FRAGMENT STAGE OF THE GL BACKEND SUPPORT? =====
    // The sampler is specified and validated (12.2340-12.2354). SubmitBatch is the remaining gap,
    // and its fragment half is this function: alpha test, Z test, blend, FBMSK, FBA, dest format.
    // Same discipline as 12.2340: measure which combinations are reachable BEFORE writing GLSL for
    // them, so dead branches are not ported and live ones are not missed. Per PIXEL.
    //
    // Built with every fix this session produced: everything inside the gate (12.2317), present-
    // driven reporting so a killed run still covers the run (12.2342), exponential backoff as a
    // second trigger (12.2338a), and an overflow counter that is actually reachable (12.2336).
    {
        static const bool s_fb = []() {
            const char *e = std::getenv("PS2X_FBCFG");
            return e != nullptr && e[0] != '0';
        }();
        if (s_fb)
        {
            enum { kSlots = 256 };   // 12.2359: AREF widens the key space
            static std::atomic<uint64_t> s_k[kSlots];
            static std::atomic<uint64_t> s_c[kSlots];
            static std::atomic<uint64_t> s_n{0ull}, s_ov{0ull}, s_next{2000000ull};
            static std::atomic<uint32_t> s_lastP{0u};
            const auto &cx = state.context;
            const uint64_t key = 1ull
                | (((cx.test >> 16) & 1ull)  << 8)    // ZTE
                | (((cx.test >> 17) & 3ull)  << 9)    // ZTST
                | (((cx.test >>  0) & 1ull)  << 11)   // ATE
                | (((cx.test >>  1) & 7ull)  << 12)   // ATST
                | (((cx.test >> 12) & 3ull)  << 15)   // AFAIL
                // 12.2359: DATE IS BIT 14, NOT 15. gs_cpu_backend.cpp:2126 and :3253 both spell the
                // layout out -- "ATE b0, ATST b1-3, AREF b4-11, AFAIL b12-13, DATE b14, ZTE b16,
                // ZTST b17-18" -- and bit 15 is DATM, the DATE *mode*. 12.2355 read bit 15 and
                // labelled it DATE, so its "date=1 on 8.6% of pixels" was a DATM reading. Both bits
                // are now keyed separately so the mistake cannot recur silently.
                | (((cx.test >> 14) & 1ull)  << 17)   // DATE
                | (((cx.test >> 15) & 1ull)  << 34)   // DATM
                | (((cx.test >>  4) & 0xFFull) << 35) // AREF: ATST=GREATER with aref=0 and with
                                                      // aref=128 are different shaders (12.2355
                                                      // omitted it and still called 16 keys "the
                                                      // complete spec")
                | (static_cast<uint64_t>(state.prim.abe ? 1u : 0u) << 18)
                | (static_cast<uint64_t>(cx.frame.psm & 0x3Fu) << 19)
                | (static_cast<uint64_t>(cx.zbuf.psm & 0x3Fu) << 25)
                | (static_cast<uint64_t>(cx.zbuf.zmask ? 1u : 0u) << 31)
                | (static_cast<uint64_t>(cx.frame.fbmsk != 0u ? 1u : 0u) << 32)
                | ((cx.fba & 1ull) << 33);
            bool placed = false;
            for (int i = 0; i < kSlots && !placed; ++i)
            {
                uint64_t k = s_k[i].load(std::memory_order_relaxed);
                if (k == 0ull)
                {
                    uint64_t expect = 0ull;
                    if (s_k[i].compare_exchange_strong(expect, key, std::memory_order_relaxed)) k = key;
                    else k = expect;
                }
                if (k == key) { s_c[i].fetch_add(1ull, std::memory_order_relaxed); placed = true; }
            }
            if (!placed) s_ov.fetch_add(1ull, std::memory_order_relaxed);
            const uint64_t n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            const uint32_t pres = (uint32_t)GSInternal::g_presentTick.load(std::memory_order_relaxed);
            uint32_t lp = s_lastP.load(std::memory_order_relaxed);
            const bool byP = (pres >= lp + 50u)
                && s_lastP.compare_exchange_strong(lp, pres, std::memory_order_relaxed);
            uint64_t nx = s_next.load(std::memory_order_relaxed);
            const bool byC = (n >= nx)
                && s_next.compare_exchange_strong(nx, nx * 2ull, std::memory_order_relaxed);
            if (byP || byC)
            {
                std::fprintf(stderr, "%c[fbcfg] pixels=%llu present=%u overflow=%llu%c",
                             10, (unsigned long long)n, pres,
                             (unsigned long long)s_ov.load(std::memory_order_relaxed), 10);
                for (int i = 0; i < kSlots; ++i)
                {
                    const uint64_t k = s_k[i].load(std::memory_order_relaxed);
                    const uint64_t c = s_c[i].load(std::memory_order_relaxed);
                    if (k == 0ull || c == 0ull) continue;
                    std::fprintf(stderr,
                        "[fbcfg]   zte=%u ztst=%u ate=%u atst=%u aref=%-3u afail=%u date=%u"
                        " datm=%u abe=%u fpsm=%2u zpsm=%2u zmsk=%u fbmsk=%u fba=%u : %llu (%.1f%%)%c",
                        (unsigned)((k >> 8) & 1u),  (unsigned)((k >> 9) & 3u),
                        (unsigned)((k >> 11) & 1u), (unsigned)((k >> 12) & 7u),
                        (unsigned)((k >> 35) & 0xFFu),
                        (unsigned)((k >> 15) & 3u), (unsigned)((k >> 17) & 1u),
                        (unsigned)((k >> 34) & 1u),
                        (unsigned)((k >> 18) & 1u), (unsigned)((k >> 19) & 0x3Fu),
                        (unsigned)((k >> 25) & 0x3Fu), (unsigned)((k >> 31) & 1u),
                        (unsigned)((k >> 32) & 1u), (unsigned)((k >> 33) & 1u),
                        (unsigned long long)c, 100.0 * (double)c / (double)n, 10);
                }
                std::fflush(stderr);
            }
        }
    }

    // ===== [pixstub] PLAN 12.2215 =====
    // 12.2214: instrument-free A/Bs beat in-process timers. WritePixel is ~1,570 lines of per-pixel
    // work (alpha test, Z test, blend, FBMSK, fog, DATE, a destination READ and two VRAM writes).
    // PS2X_PIXSTUB=1 returns immediately; compare FRAME COUNTS against the 229 baseline.
    static const bool s_pixstub = []() {
        const char *e = std::getenv("PS2X_PIXSTUB");
        return e != nullptr && e[0] != '0';
    }();
    if (s_pixstub) return;

    GSInternal::WrCatScope wrcat_(GSInternal::WR_RASTER); // Ã‚Â§12.1286
    const auto &ctx = state.context;
    // Ã‚Â§12.1292: the two dbw=2 render targets take 5.6 M raster writes and ZERO non-zero ones
    // (Ã‚Â§12.1291). The single question that splits every remaining hypothesis is whether this
    // function RECEIVES colour and discards it, or is handed black already. Record the INCOMING
    // r|g|b next to the state that could discard it, keyed per FRAME.FBP.
    // Â§12.1438: gate the CALL SITE too -- the argument list is ~10 shift/or expressions and this
    // runs before the scissor test, i.e. on every candidate pixel, not just every written one.
    if (GSInternal::CensusOn())
    // The game blends this copy only when a scene asks for a smear over the last picture (share of the new one at +3e70 of the screen). Otherwise ABE is off, and the equation is only written along.
    // S12.1598: carry ABE in bit 1 of the tme key. The display-copy states (#5/#6, fbp=304/117)
    // show aZero == their whole pixel count under equation 0x44 = (Cs-Cd)*As + Cd, which with
    // As=0 evaluates to exactly Cd -- i.e. the scene is never copied to the display buffer. But
    // that only applies IF ABE is enabled, and the census never recorded it.
    GSInternal::NoteRasterState(ctx.frame.fbp, ctx.frame.fbmsk, ctx.alpha,
                                static_cast<uint32_t>(state.prim.tme) |
                                    (static_cast<uint32_t>(state.prim.abe) << 1), ctx.tex0.tbp0,
                                (static_cast<uint32_t>(ctx.tex0.tbw) & 0x3Fu) |
                                    ((static_cast<uint32_t>(ctx.tex0.psm) & 0x3Fu) << 6) |
                                    ((static_cast<uint32_t>(ctx.tex0.tw) & 0xFu) << 12) |
                                    ((static_cast<uint32_t>(ctx.tex0.th) & 0xFu) << 16) |
                                    ((static_cast<uint32_t>(ctx.tex0.tcc) & 0x1u) << 20) | ((static_cast<uint32_t>(ctx.tex0.tfx) & 0x3u) << 21) |
                                    // ===== PLAN 12.2139: CARRY THE *WRITER* WIDTH TOO. =====
                                    // The bar-painting texels come from buffers that are both
                                    // written as framebuffers and read back as textures. If
                                    // FRAME.FBW at write time differs from TEX0.TBW at read time,
                                    // the two disagree about where each page starts -- which
                                    // produces an error periodic at exactly the page width, and
                                    // the source comb measures period 64 texels = the PSMCT32 page
                                    // width. The census could never see this: it carried TBW and
                                    // never FBW.
                                    ((static_cast<uint32_t>(ctx.frame.fbw) & 0x3Fu) << 24) |
                                    // 12.2174: PACK FBA. The column added in 12.2171 printed
                                    // (texGeom >> 30) & 1 while NOTHING EVER SET BIT 30 -- the patch
                                    // that was supposed to add it aborted on a failed assertion and
                                    // only the format string and the argument landed. So "FBA=0 on
                                    // all 247 states" was a probe reporting an unset bit, and
                                    // 12.2171's acquittal of FBA is void: [fbacount] measures
                                    // ctx.fba SET on 26.045% of fragments (10,418,088), which
                                    // [alphahunt] independently corroborates (fbaApplied=10,589,603).
                                    // BOTH call sites, per rule mCCcxxviii.
                                    ((static_cast<uint32_t>(ctx.fba) & 0x1u) << 30),
                                ctx.test,
                                static_cast<uint32_t>(r) |
                                (static_cast<uint32_t>(g) << 8) | (static_cast<uint32_t>(b) << 16),
                                static_cast<uint32_t>(a));
    // ===== PLAN 12.2163: WHERE IN THE FRAME DOES EACH FRAMEBUFFER GET WRITTEN? =====
    // 12.2162a: the after-image (fbp=484, first taken for the glow) samples the main render target and always reads
    // srcNonZero=0 / aMin=aMax=0, and [combseq] showed fbp=187 starts each frame CLEARED and only
    // fills by bucket 2 of 8. So the pass may simply run before the scene exists. [combseq] buckets
    // only fbp=187 fragments, so it cannot place fbp=484 on the same axis.
    // This counts ALL fragments of a frame in submission order and reports, per destination fbp,
    // which eighth of the frame its writes fall in -- one shared axis for every buffer.
    {
        static const bool s_fs = [] {
            const char *e = std::getenv("PS2X_FRAGSEQ");
            const bool v = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[fragseq] REGISTERED on=%d (PS2X_FRAGSEQ)%c", v ? 1 : 0, 10);
            std::fflush(stderr);
            return v;
        }();
        if (s_fs)
        {
            static std::mutex s_fm;
            static uint32_t s_frame4 = 0xFFFFFFFFu;
            static unsigned long long s_seq4 = 0ull, s_rep4 = 0ull;
            // ===== PLAN 12.2164: KEY ON THE PRODUCING DRAW, NOT JUST THE DESTINATION. =====
            // 12.2163b: sub-128 alpha IS written to 5984 (0x5E/0x66/0x77, ~670k writes from tbp0=0)
            // but the bright-pass reads aMin=128 everywhere, so the two TME=0 constant-128 stamps
            // (tbp0=15488 and tbp0=11968, 5,511,168 writes) must be overwriting it first. That is an
            // ordering question and [alphahunt] is a run-total histogram -- order-blind by
            // construction. Keying the per-eighth census on (fbp, tbp0, tme) places each producer on
            // the shared submission-order axis, and records the ALPHA it writes so the 128-stamps and
            // the varied-alpha pass are identifiable without cross-referencing another probe.
            struct FsEnt { uint32_t fbp; uint32_t tbp0; uint32_t tme;
                           unsigned long long n[8]; unsigned long long srcNZ[8]; unsigned long long aSum[8]; };
            // ===== PLAN 12.2172: 24 SLOTS DROPPED 77,700,344 FRAGMENTS. =====
            // The overflow counter added in 12.2171 fired on its first run: slots=24/24,
            // overflow=77.7 MILLION. So every [fragseq] figure quoted since 12.2164 -- including
            // 12.2169's "the extract sits in buckets 2-5 and the sub-128 writer in 4-7", which was
            // booked as the pre-registered ordering confirmation -- came from a table discarding most
            // of its input. Widen to 192 and keep the counter: a census that has ever saturated
            // cannot enumerate, only confirm (rule mCCcxxvi).
            static FsEnt s_fs_tab[192] = {};
            static uint32_t s_fsUsed = 0u;
            std::lock_guard<std::mutex> lk4(s_fm);
            const uint32_t f4 = g_frameNo.load(std::memory_order_relaxed);
            // ===== PLAN 12.2165: NORMALISE BY THE FRAME'S OWN LENGTH. =====
            // 12.2164: the bucket was min(seq/300000, 7) -- an ABSOLUTE count in a VARIABLE-LENGTH
            // frame -- so bucket 7 became a catch-all and buckets 3-6 read empty for short frames.
            // That is rule mCCcxxix, which I wrote in 12.2160 after the identical defect invalidated
            // [combseq], and then reproduced here one section later. Scale by the PREVIOUS frame's
            // measured total so every bucket is a true eighth.
            static unsigned long long s_prevTotal = 2400000ull;
            if (f4 != s_frame4) { s_prevTotal = s_seq4 > 1000ull ? s_seq4 : s_prevTotal;
                                  s_frame4 = f4; s_seq4 = 0ull; }
            unsigned long long b4 = (s_seq4 * 8ull) / (s_prevTotal ? s_prevTotal : 1ull);
            if (b4 > 7ull) b4 = 7ull;   // still clamps, but only for frames LONGER than the last one
            ++s_seq4;
            FsEnt *fe = nullptr;
            const uint32_t fsTme = (uint32_t)state.prim.tme;
            for (uint32_t z = 0u; z < s_fsUsed; ++z)
                if (s_fs_tab[z].fbp == ctx.frame.fbp && s_fs_tab[z].tbp0 == ctx.tex0.tbp0 &&
                    s_fs_tab[z].tme == fsTme) { fe = &s_fs_tab[z]; break; }
            static unsigned long long s_fsOver = 0ull;   // 12.2171: SEVENTH capped probe this session
            if (fe == nullptr && s_fsUsed < 192u)
            { s_fs_tab[s_fsUsed].fbp = ctx.frame.fbp; s_fs_tab[s_fsUsed].tbp0 = ctx.tex0.tbp0;
              s_fs_tab[s_fsUsed].tme = fsTme; fe = &s_fs_tab[s_fsUsed++]; }
            else if (fe == nullptr) ++s_fsOver;
            if (fe != nullptr)
            {
                ++fe->n[b4];
                fe->aSum[b4] += (unsigned long long)a;
                if ((((uint32_t)g_lastTexel[0] | g_lastTexel[1] | g_lastTexel[2]) & 0xFFu) != 0u)
                    ++fe->srcNZ[b4];
            }
            if ((++s_rep4 % 20000000ull) == 0ull)
            {
                std::fprintf(stderr, "%c[fragseq] writes per eighth of the frame, keyed (fbp,tbp0,tme)"
                                     " | slots=%u/192 overflow=%llu%c", 10, s_fsUsed,
                             (unsigned long long)s_fsOver, 10);
                for (uint32_t z = 0u; z < s_fsUsed; ++z)
                {
                    const FsEnt &e4 = s_fs_tab[z];
                    unsigned long long tot = 0ull; for (unsigned q = 0u; q < 8u; ++q) tot += e4.n[q];
                    if (tot < 5000ull) continue;
                    std::fprintf(stderr, "    fbp=%-4u <- tbp0=%-6u tme=%u tot=%-11llu |",
                                 e4.fbp, e4.tbp0, e4.tme, tot);
                    for (unsigned q = 0u; q < 8u; ++q)
                        std::fprintf(stderr, " %5.1f%%", 100.0 * (double)e4.n[q] / (double)tot);
                    std::fprintf(stderr, " | meanA:");
                    for (unsigned q = 0u; q < 8u; ++q)
                        std::fprintf(stderr, " %5.1f", e4.n[q] ? (double)e4.aSum[q] / (double)e4.n[q] : 0.0);
                    std::fprintf(stderr, "%c", 10);
                }
                std::fflush(stderr);
                for (uint32_t z = 0u; z < s_fsUsed; ++z) s_fs_tab[z] = FsEnt{};
                s_fsUsed = 0u;
            }
        }
    }

    // Both layers are known now. The extract is the after-image, which takes only alpha below 128. The tme=0 pass with tbp0=5984 is the shadows of figures: colours locked, they write 20 or 70 (hex)
    // into the alpha of the whole picture and count on it, and their own texture register names the picture itself. Neither has to do with the glow.
    // ===== PLAN 12.2165: WHERE, NOT WHEN. =====
    // 12.2164 cleared ordering: the 128-stamps run early and the sub-128 alpha (meanA 54-112, from a
    // tme=0 pass bound to tbp0=5984) lands after them and survives. So the extract's aMin=128 must be
    // about WHERE it samples. This lays a 16x16 grid over the 576x416 render target and records two
    // layers on the same grid:
    //   layer W -- the alpha WRITTEN to fbp=187 by the tme=0 self-alias pass (the sub-128 producer)
    //   layer S -- the alpha the EXTRACT samples (fbp=484 fragments, via g_lastTexel[3])
    // If the two layers do not overlap, the extract keys on a region the producer never touches and
    // the empty after-image is a geometry/UV problem, not an alpha problem.
    {
        static const bool s_ws = [] {
            const char *e = std::getenv("PS2X_WHERE");
            const bool v = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[where] REGISTERED on=%d (PS2X_WHERE)%c", v ? 1 : 0, 10);
            std::fflush(stderr);
            return v;
        }();
        if (s_ws && x >= 0 && y >= 0)   // 12.2166: bounds are applied per-layer below
        {
            static std::mutex s_wm;
            static unsigned long long s_wN[256], s_wA[256], s_wLo[256];
            static unsigned long long s_sN[256], s_sA[256], s_sLo[256];
            static unsigned long long s_wRep = 0ull;
            // ===== PLAN 12.2166: INDEX EACH LAYER IN THE SPACE ITS QUESTION LIVES IN. =====
            // The first cut indexed BOTH layers by the DESTINATION (x,y) scaled to 576. For the
            // extract that destination is fbp=484, which is only 128 px wide (fbw=2), so every
            // fragment collapsed into the leftmost 4 of 16 columns -- "40 cells" was grid arithmetic,
            // not geography. The question "where does the extract SAMPLE" lives in the SOURCE space,
            // so key layer S on the post-wrap (u,v) it read from 5984, which is 576 wide and directly
            // comparable to layer W's destination (x,y) in the same buffer.
            std::lock_guard<std::mutex> lkw(s_wm);
            if (ctx.frame.fbp == 187u && state.prim.tme == 0u && ctx.tex0.tbp0 == 5984u)
            {
                const unsigned wi = (unsigned)(y * 16 / 416) * 16u + (unsigned)(x * 16 / 576);
                ++s_wN[wi]; s_wA[wi] += a; if (a < 128u) ++s_wLo[wi];
            }
            if (ctx.frame.fbp == 484u && state.prim.tme != 0u && ctx.tex0.tbp0 == 5984u)
            {
                const int su = g_lastU < 0 ? 0 : (g_lastU > 575 ? 575 : g_lastU);
                const int sv = g_lastV < 0 ? 0 : (g_lastV > 415 ? 415 : g_lastV);
                const unsigned si = (unsigned)(sv * 16 / 416) * 16u + (unsigned)(su * 16 / 576);
                ++s_sN[si]; s_sA[si] += g_lastTexel[3]; if (g_lastTexel[3] < 128u) ++s_sLo[si];
            }
            if ((++s_wRep % 30000000ull) == 0ull)
            {
                std::fprintf(stderr, "%c[where] 16x16 grid over fbp=187. W = alpha WRITTEN by the tme=0"
                                     " self-alias pass; S = alpha SAMPLED by the extract.%c", 10, 10);
                unsigned long long wt = 0ull, st = 0ull, wlo = 0ull, slo = 0ull, both = 0ull;
                for (unsigned q = 0u; q < 256u; ++q)
                { wt += s_wN[q]; st += s_sN[q]; wlo += s_wLo[q]; slo += s_sLo[q];
                  if (s_wN[q] && s_sN[q]) ++both; }
                std::fprintf(stderr, "    W: %llu frags in %u cells, %llu (%.1f%%) with alpha<128%c",
                             wt, [&]{unsigned c=0;for(unsigned q=0;q<256u;++q) if(s_wN[q]) ++c; return c;}(),
                             wlo, wt ? 100.0*(double)wlo/(double)wt : 0.0, 10);
                std::fprintf(stderr, "    S: %llu frags in %u cells, %llu (%.1f%%) with alpha<128%c",
                             st, [&]{unsigned c=0;for(unsigned q=0;q<256u;++q) if(s_sN[q]) ++c; return c;}(),
                             slo, st ? 100.0*(double)slo/(double)st : 0.0, 10);
                std::fprintf(stderr, "    cells where BOTH occur: %llu of 256%c", both, 10);
                for (unsigned r = 0u; r < 16u; ++r)
                {
                    std::fprintf(stderr, "    row%2u W:", r);
                    for (unsigned c2 = 0u; c2 < 16u; ++c2)
                    { const unsigned q = r*16u+c2;
                      if (s_wN[q]) std::fprintf(stderr, " %3.0f", (double)s_wA[q]/(double)s_wN[q]);
                      else std::fprintf(stderr, "   ."); }
                    std::fprintf(stderr, "   S:");
                    for (unsigned c2 = 0u; c2 < 16u; ++c2)
                    { const unsigned q = r*16u+c2;
                      if (s_sN[q]) std::fprintf(stderr, " %3.0f", (double)s_sA[q]/(double)s_sN[q]);
                      else std::fprintf(stderr, "   ."); }
                    std::fprintf(stderr, "%c", 10);
                }
                std::fflush(stderr);
                for (unsigned q = 0u; q < 256u; ++q)
                { s_wN[q]=s_wA[q]=s_wLo[q]=0ull; s_sN[q]=s_sA[q]=s_sLo[q]=0ull; }
            }
        }
    }

    // ===== PLAN 12.2177: DOES THE FBA=1 STAMP COVER WHAT THE EXTRACT READS? =====
    // 12.2176 closed on one unresolved contradiction. The sequence that fits every measurement is:
    // FBA=1 draws establish a >=128 alpha plane early -> the extract reads it and rejects 100% ->
    // FBA=0 draws write 94/95 later. But the GIF arbiter is cleared (12.2173), so that order is the
    // GUEST's own, and hardware would run it the same way -- meaning hardware must be reading
    // something the port does not have there. The stamp that destroys it is itself a guest draw.
    // Two possibilities, distinguished by COVERAGE, which has never been compared:
    //   the stamp covers the whole region the extract samples -> hardware differs in ORDER, not
    //       coverage, and the question is why the guest's own order works there and not here.
    //   the stamp covers only part of it -> the extract should find sub-128 alpha in the uncovered
    //       part, and finding NONE (0 of 2,000,000) becomes the anomaly.
    // Record the actual written extent and the live scissor for both, in screen space, in one run.
    {
        static const bool s_se = [] {
            const char *e = std::getenv("PS2X_STAMPEXT");
            const bool v = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[stampext] REGISTERED on=%d (PS2X_STAMPEXT)%c", v ? 1 : 0, 10);
            std::fflush(stderr);
            return v;
        }();
        if (s_se)
        {
            static std::mutex s_sm;
            struct Ext { int x0, y0, x1, y1; unsigned long long n; int sx0, sy0, sx1, sy1; };
            static Ext s_stamp{1 << 30, 1 << 30, -(1 << 30), -(1 << 30), 0ull, 0, 0, 0, 0};
            static Ext s_extr {1 << 30, 1 << 30, -(1 << 30), -(1 << 30), 0ull, 0, 0, 0, 0};
            static unsigned long long s_seRep = 0ull;
            const bool isStamp   = (ctx.frame.fbp == 187u) && ((ctx.fba & 0x1ull) != 0ull);
            const bool isExtract = (ctx.frame.fbp == 484u) && (ctx.tex0.tbp0 == 5984u) && state.prim.tme;
            if (isStamp || isExtract)
            {
                std::lock_guard<std::mutex> lk(s_sm);
                Ext &e = isStamp ? s_stamp : s_extr;
                if (x < e.x0) e.x0 = x;   if (x > e.x1) e.x1 = x;
                if (y < e.y0) e.y0 = y;   if (y > e.y1) e.y1 = y;
                e.sx0 = (int)ctx.scissor.x0; e.sx1 = (int)ctx.scissor.x1;
                e.sy0 = (int)ctx.scissor.y0; e.sy1 = (int)ctx.scissor.y1;
                ++e.n;
                if ((++s_seRep % 20000000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "%c[stampext] FBA=1 stamp into fbp=187 : written x=[%d..%d] y=[%d..%d] n=%llu"
                        " | scissor x=[%d..%d] y=[%d..%d]%c",
                        10, s_stamp.x0, s_stamp.x1, s_stamp.y0, s_stamp.y1,
                        (unsigned long long)s_stamp.n,
                        s_stamp.sx0, s_stamp.sx1, s_stamp.sy0, s_stamp.sy1, 10);
                    std::fprintf(stderr,
                        "[stampext] extract dest fbp=484        : written x=[%d..%d] y=[%d..%d] n=%llu"
                        " | scissor x=[%d..%d] y=[%d..%d]%c",
                        s_extr.x0, s_extr.x1, s_extr.y0, s_extr.y1,
                        (unsigned long long)s_extr.n,
                        s_extr.sx0, s_extr.sx1, s_extr.sy0, s_extr.sy1, 10);
                    std::fflush(stderr);
                }
            }
        }
    }

    const bool pxrej_ = GSInternal::PxRejOn() &&
                        (GSInternal::PxRejFbp() == 0xFFFFFFFFu ||
                         ctx.frame.fbp == GSInternal::PxRejFbp());   // 12.2162
    if (pxrej_)
    {
        const unsigned long long nC =
            GSInternal::g_pxrej.cand.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        if ((nC % 20000000ull) == 0ull) GSInternal::PxRejReport();
    }
    if (x < ctx.scissor.x0 || x > ctx.scissor.x1 || y < ctx.scissor.y0 || y > ctx.scissor.y1)
    {
        if (pxrej_) GSInternal::g_pxrej.scis.fetch_add(1ull, std::memory_order_relaxed);
        return;
    }

    if (state.prim.fge)
    {
        // 12.2105: PCSX2 2.8 (PR #13844, "GS/HW: Improve fog accuracy"): "The original formula
        // was based on doing 255 - fog_coeff, which is incorrect, it's actually 256 - fog_coeff."
        // The two differ by one 256th of the fog colour on every fogged pixel -- small per pixel,
        // but a visible tint shift over a whole frame, and free to correct.
        const uint32_t inverseFog = 256u - fog;
        auto applyFog = [&](uint8_t input, uint8_t fogColor) -> uint8_t
        {
            return static_cast<uint8_t>(((static_cast<uint32_t>(fog) * input) >> 8) + ((inverseFog * fogColor) >> 8));
        };

        r = applyFog(r, state.fogR);
        g = applyFog(g, state.fogG);
        b = applyFog(b, state.fogB);
    }

    const u32 fbp = GSInternal::framePageBaseToBlock(ctx.frame.fbp);
    const u32 fbw = std::max<u32>(ctx.frame.fbw, 1u);
    const u32 fpsm = ctx.frame.psm;
    const u32 zbp = GSInternal::framePageBaseToBlock(ctx.zbuf.zbp);
    const u32 zpsm = ctx.zbuf.psm;

    const PixelWriteMask writeMask = classifyAlphaTest(ctx.test, a, static_cast<uint8_t>(fpsm));
    if (!writeMask.writesAnything())
    {
        if (pxrej_) GSInternal::g_pxrej.amask.fetch_add(1ull, std::memory_order_relaxed);
        return;
    }

    // The base fill is the wipe at the beginning of a picture: the colour given last to Screen_SetClearColour, in a room the colour of its sky.
    // S12.1606: WHAT COLOUR IS THE BASE FILL, ACTUALLY? The census reports wLuma[55..55] for it,
    // which proves a constant LUMA -- many RGB triples share a luma, so keying a blackout on an
    // assumed RGB(65,54,36) could silently match nothing (rule mCxxxiii: an override must report
    // its match set). Census the DISTINCT SOURCE COLOURS of untextured, unblended draws into the
    // scene target, with pixel counts, and let the data name the fill.
    {
        static const bool s_fc = [] {
            const char *e = std::getenv("PS2X_FILLCENSUS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_fc && !state.prim.tme && !state.prim.abe && ctx.frame.fbp == 187u)
        {
            struct FC { uint32_t rgb; unsigned long long n; };
            static FC s_fcT[24] = {};
            static uint32_t s_fcN = 0u;
            static unsigned long long s_fcTot = 0ull, s_fcOver = 0ull;
            const uint32_t rgb = (uint32_t)r | ((uint32_t)g << 8) | ((uint32_t)b << 16);
            ++s_fcTot;
            FC *e2 = nullptr;
            for (uint32_t q = 0u; q < s_fcN; ++q) if (s_fcT[q].rgb == rgb) { e2 = &s_fcT[q]; break; }
            if (e2 == nullptr && s_fcN < 24u) { s_fcT[s_fcN].rgb = rgb; e2 = &s_fcT[s_fcN++]; }
            if (e2 != nullptr) ++e2->n; else ++s_fcOver;
            if ((s_fcTot % 20000000ull) == 0ull)
            {
                std::fprintf(stderr,
                    "\n[fillcensus] untextured+unblended into fbp=187: fragments=%llu keys=%u/24 overflow=%llu\n",
                    s_fcTot, s_fcN, s_fcOver);
                for (uint32_t q = 0u; q < s_fcN; ++q)
                {
                    const uint32_t cr = s_fcT[q].rgb & 0xFFu;
                    const uint32_t cg = (s_fcT[q].rgb >> 8) & 0xFFu;
                    const uint32_t cb = (s_fcT[q].rgb >> 16) & 0xFFu;
                    std::fprintf(stderr,
                        "[fillcensus]   **RGB(%3u,%3u,%3u)** luma=%3u  fragments=%-12llu (%.1f%%)\n",
                        cr, cg, cb, (299u*cr + 587u*cg + 114u*cb) / 1000u,
                        s_fcT[q].n, 100.0 * (double)s_fcT[q].n / (double)s_fcTot);
                }
                std::fflush(stderr);
            }
        }
    }
    // S12.1603: THE BASE FILL IS 80% OF THE PEDESTAL. It is an untextured, unblended, full-target
    // opaque repaint at constant luma 55 (RGB 65,54,36) every frame, and the reference reaches
    // luma 17 at its 1st percentile. Two possibilities: the colour is data-driven and the port
    // reads the wrong source, or the game genuinely asks for it. PS2X_DARKFILL=1 forces that one
    // draw to black, which measures how much of the floor it owns WITHOUT changing anything else
    // (identical control flow, depth write, masks). Signature: untextured, ABE off, ZTST ALWAYS,
    // no alpha test, no framebuffer mask, into the scene target.
    // DIVERGES FROM HARDWARE BY DESIGN -- diagnostic, never a baseline.
    {
        static const bool s_darkFill = [] {
            const char *e = std::getenv("PS2X_DARKFILL");
            return e != nullptr && e[0] != '0';
        }();
        if (s_darkFill && !state.prim.tme && !state.prim.abe &&
            ctx.frame.fbp == 187u && ((ctx.test >> 17) & 3ull) == 1ull &&
            (ctx.test & 1ull) == 0ull && ctx.frame.fbmsk == 0u)
        {
            static unsigned long long s_df = 0ull;
            if ((++s_df % 5000000ull) == 1ull)
            {
                std::fprintf(stderr,
                    "\n[darkfill] forced=%llu base-fill fragments to black (was r=%u g=%u b=%u)\n",
                    s_df, (unsigned)r, (unsigned)g, (unsigned)b);
                std::fflush(stderr);
            }
            r = 0u; g = 0u; b = 0u;
        }
    }
    // S12.1601: ARE THE ADDITIVE PASSES LEGITIMATE? The scene target receives ~4.85 full-target
    // coverages per frame of ALPHA=0x48 (A0 B2 C0 D1 = Cd + Cs*As/128), a pure additive deposit
    // with no fixed point below 255. Base fill is luma 55; the finished buffer floors at 68 and
    // averages 91. PS2X_NOADD=1 suppresses exactly those draws so the additive contribution can be
    // measured by difference: if the floor drops toward 55 they are the lift; if it does not, they
    // are innocent and the lift is elsewhere. DIVERGES FROM HARDWARE BY DESIGN -- diagnostic.
    {
        static const bool s_noAdd = [] {
            const char *e = std::getenv("PS2X_NOADD");
            return e != nullptr && e[0] != '0';
        }();
        if (s_noAdd && state.prim.abe && ((ctx.alpha & 0xFFull) == 0x48ull))
        {
            static unsigned long long s_ad = 0ull;
            if ((++s_ad % 5000000ull) == 1ull)
            {
                std::fprintf(stderr, "\n[noadd] neutralised=%llu additive fragments (Cs=0)\n", s_ad);
                std::fflush(stderr);
            }
            // S12.1602: the first version RETURNED here, which also skipped the DEPTH WRITE, so
            // different geometry survived and the floor went UP -- the override measured its own
            // side effect. Neutralise the CONTRIBUTION instead: with Cs = 0 the additive equation
            // Cd + Cs*As/128 becomes Cd + 0, a no-op, while every other side effect is unchanged.
            r = 0u; g = 0u; b = 0u;
        }
    }
    // S12.1587: DROP THE DARKENING LAYER BY ITS FULL STATE SIGNATURE.
    // S12.1584 measured state #21 writing 14,620,470 pixels into the scene target fbp=187, 97.2%
    // of them black: untextured (tme=0), psm=27, ATST=5 AREF=128, ALPHA FIX=0x80 -- a half-strength
    // black blend over the whole frame. Every upstream stage is now measured correct (S12.1587),
    // so this is the only remaining mechanism that can crush 27%-varying texels to a 0.10% edge
    // rate. PS2X_NOCOVER filters on a hard-coded fbp=187 and drops far more than this; match the
    // SIGNATURE instead. DIVERGES FROM HARDWARE BY DESIGN -- diagnostic, never a baseline.
    // Declared in advance (rule dcccxxxvi): edges rise sharply => this layer is the flattener;
    // edges unchanged => it is innocent and MODULATE is the last untested stage.
    {
        static const bool s_dropDark = [] {
            const char *e = std::getenv("PS2X_NODARK");
            return e != nullptr && e[0] != '0';
        }();
        if (s_dropDark && !state.prim.tme && ctx.frame.fbp == 187u &&
            ctx.tex0.psm == 27u && ((ctx.test >> 1) & 7ull) == 5ull &&
            ((ctx.test >> 4) & 0xFFull) == 128ull)
        {
            static unsigned long long s_dropped = 0ull;
            if ((++s_dropped % 5000000ull) == 1ull)
            {
                std::fprintf(stderr, "\n[nodark] dropped=%llu pixels of the darkening layer\n", s_dropped);
                std::fflush(stderr);
            }
            return;
        }
    }
    // S12.1582: ZTE (TEST bit 16) was decoded in the census and never consulted here, so a draw
    // with the depth test DISABLED was still run through ZTST -- and ZTST=0 means NEVER, i.e. the
    // port would have rejected every pixel of such a draw. Measured latent on this title (zte=1 on
    // every one of the top 24 raster states), fixed anyway: latent is not correct.
    const bool zTestEnabled = ((ctx.test >> 16) & 1ull) != 0ull;
    const uint32_t ztestMethod = zTestEnabled ? static_cast<uint32_t>((ctx.test >> 17) & 3u) : 1u;
    // S12.1579: IS THE DETAIL BEING BLENDED AWAY? The palettes are varied (palDistinct 126-130 of
    // 256, palDistinctVisible 123-128, retNonZeroRGB 100%) and the indices are varied (idxDistinct
    // 145-241), so the TEXELS carry detail -- yet the frame has a mean adjacent-pixel luma delta of
    // 0.3/255. With ~19,600 triangles per frame over 640x448, thousands of blended layers would
    // average into exactly this smooth wash. PS2X_NOBLEND=1 forces ABE off so the question is
    // settled by one frame: detail appears => blending/overdraw is the defect; still flat => the
    // loss is elsewhere. DIVERGES FROM HARDWARE BY DESIGN -- diagnostic (S12.1479).
    static const bool s_noBlend = [] {
        const char *e = std::getenv("PS2X_NOBLEND");
        return e != nullptr && e[0] != '0';
    }();
    {
        static const bool s_bc = [] {
            const char *e = std::getenv("PS2X_BLENDCENSUS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_bc)
        {
            static unsigned long long s_n = 0ull, s_abe = 0ull, s_tfx[4] = {};
            static unsigned long long s_eq[16] = {};
            ++s_n;
            if (state.prim.abe) ++s_abe;
            ++s_tfx[state.context.tex0.tfx & 3u];
            // ALPHA is a raw 64-bit register here: A=bits0-1 B=2-3 C=4-5 D=6-7, FIX=32-39.
            const uint64_t alphaReg = state.context.alpha;
            const unsigned aSel = static_cast<unsigned>(alphaReg & 3u);
            const unsigned bSel = static_cast<unsigned>((alphaReg >> 2) & 3u);
            ++s_eq[((aSel << 2) | bSel) & 15u];
            if (s_n == 1ull || (s_n % 20000ull) == 0ull)
            {
                std::fprintf(stderr,
                    "\n[blendcensus] prims=%llu **abe=%llu (%.1f%%)** | tfx: 0=%llu 1=%llu 2=%llu 3=%llu"
                    " | alpha(A,B):", s_n, s_abe, 100.0 * (double)s_abe / (double)s_n,
                    s_tfx[0], s_tfx[1], s_tfx[2], s_tfx[3]);
                for (unsigned k = 0u; k < 16u; ++k)
                    if (s_eq[k]) std::fprintf(stderr, " A%uB%u=%llu", k >> 2, k & 3u, s_eq[k]);
                std::fprintf(stderr, "\n");
                std::fflush(stderr);
            }
        }
    }
    const bool alphaBlendEnabled = state.prim.abe && !s_noBlend;
    // ===== PLAN 12.2311: THE ALU-ONLY PROBE 12.2310 SAID WAS NEEDED =====
    // PS2X_NOBLEND clears abe BEFORE frmw is computed (:4056), so it also removes ~72% of the
    // framebuffer READS and cannot separate ALU from memory. This gate leaves alphaBlendEnabled --
    // and therefore frmw, and therefore the read -- completely alone, and skips only the blend
    // ARITHMETIC at the application site. NOBLEND minus BLENDPASS is then the memory half, and
    // BLENDPASS alone is the ALU half.
    // Diagnostic, not a shipping option: the output is wrong with it on (S12.1479).
    static const bool s_blendPass = [] {
        const char *e = std::getenv("PS2X_BLENDPASS");
        return e != nullptr && e[0] != '0';
    }();
    const bool preserveDestinationAlpha = writeMask.writeRgb && !writeMask.writeAlpha && fpsm == GS_PSM_CT32;
    const bool destinationAlphaTestNeedsRead = ((ctx.test >> 14) & 0x1u) != 0u && (fpsm == GS_PSM_CT32 || fpsm == GS_PSM_CT16 || fpsm == GS_PSM_CT16S);

    // small optimization, avoid reading the framebuffer for simple draws
    // TODO: only one address lookup for rmw
    const bool frmw = destinationAlphaTestNeedsRead || (writeMask.writesFramebuffer() && ((ctx.frame.fbmsk != 0) || alphaBlendEnabled || preserveDestinationAlpha));

    u32 rawFramebufferPixel = 0;
    u32 fbrgba = 0;
    if (frmw)
    {
        rawFramebufferPixel = ReadVramUnlocked(fpsm, fbp, fbw, x, y);
        fbrgba = rawFramebufferPixel;

        if (bitsPerPixel(fpsm) == 16)
        {
            fbrgba = Rgba5551ToRgba8888(fbrgba);
        }
        else if (fpsm == GS_PSM_CT24)
        {
            // The GS supplies 0x80 as destination alpha for RGB24 blending.
            fbrgba |= 0x80000000u;
        }
    }

    if (!passesDestinationAlphaTest(ctx.test, static_cast<uint8_t>(fpsm), rawFramebufferPixel))
    {
        if (pxrej_) GSInternal::g_pxrej.destA.fetch_add(1ull, std::memory_order_relaxed);
        return;
    }

    // ===== PLAN 12.2088: Z MUST BE CLAMPED TO THE Z BUFFER'S FORMAT RANGE. =====
    // The store and load are already masked (PixelStorageTraits<Z24>::Read returns v & 0xFFFFFF),
    // but the COMPARE used the raw 32-bit value, so an out-of-range z compared as larger than
    // anything the buffer can hold. Clamping here makes compare and store agree and matches
    // hardware, where Z is physically only as wide as the surface.
    uint32_t zClamped = (z < 0) ? 0u : static_cast<uint32_t>(z);
    {
        uint32_t zLimit = 0xFFFFFFFFu;
        if (zpsm == GS_PSM_Z24) zLimit = 0x00FFFFFFu;
        else if (zpsm == GS_PSM_Z16 || zpsm == GS_PSM_Z16S) zLimit = 0x0000FFFFu;
        // 12.2088a: SATURATE WAS WRONG. Clamping an over-range z to zLimit writes exactly the
        // format MAXIMUM -- the most unbeatable value the buffer can hold -- i.e. the fix wrote
        // the poison it was meant to prevent. The storage layer MASKS
        // (PixelStorageTraits<Z24>::Write keeps value & 0x00FFFFFF), and hardware's Z is
        // physically only as wide as the surface, so mask here too and let compare and store
        // agree. Measured: NEGATIVE z = 0, so only the over-range path ever fires.
        zClamped &= zLimit;
        if (pxrej_)
        {
            if (z < 0) GSInternal::g_pxrej.zNeg.fetch_add(1ull, std::memory_order_relaxed);
            else if (static_cast<uint32_t>(z) > zLimit)
                GSInternal::g_pxrej.zOver.fetch_add(1ull, std::memory_order_relaxed);
        }
    }
    static const bool s_noZClamp = []() {
        const char *e = std::getenv("PS2X_NOZCLAMP");
        return e != nullptr && e[0] != '0';
    }();
    const uint32_t zUse = s_noZClamp ? static_cast<uint32_t>(z) : zClamped;

    bool zpass = false;
    uint32_t storedZ = 0u;
    switch (ztestMethod)
    {
    case 0:
        zpass = false;
        break;
    case 1:
        zpass = true;
        break;
    case 2:
        storedZ = ReadVramUnlocked(zpsm, zbp, fbw, x, y);
        zpass = zUse >= storedZ;
        break;
    case 3:
        storedZ = ReadVramUnlocked(zpsm, zbp, fbw, x, y);
        zpass = zUse > storedZ;
        break;
    }

    // ===== PLAN 12.2308: IS THE ZTST=ALWAYS POPULATION A FULL-SCREEN FILL? =====
    // 12.2306 found 272,043,008 of 527,976,105 passing pixels on the ztestMethod==1 path, and
    // 81,709,056 depth writes of literal zero -- i.e. a Z clear being executed one pixel at a time
    // through WritePixel. If those draws are also untextured, unblended and unmasked they are a
    // memset and half the pixel work is recoverable. If they are textured or blended they are real
    // rendering and there is nothing to hoist. Measure before building (12.2277/12.2299).
    {
        static const bool s_fillCensus = []() {
            const char *e = std::getenv("PS2X_FILLCENSUS2");
            return e != nullptr && e[0] != '0';
        }();
        if (s_fillCensus && ztestMethod == 1u)
        {
            static thread_local unsigned long long n = 0ull, plain = 0ull, tex = 0ull,
                                                   blend = 0ull, masked = 0ull;
            ++n;
            const bool tme  = state.prim.tme != 0u;
            const bool abe  = state.prim.abe != 0u;
            const bool fbm  = ctx.frame.fbmsk != 0u;
            if (tme) ++tex;
            if (abe) ++blend;
            if (fbm) ++masked;
            if (!tme && !abe && !fbm) ++plain;
            if ((n % 20000000ull) == 0ull)
            {
                std::fprintf(stderr,
                    "[fill2] ALWAYS-z pixels=%llu  plain(no tex,no blend,no mask)=%.1f%%  "
                    "textured=%.1f%%  blended=%.1f%%  masked=%.1f%%\n",
                    n, 100.0*(double)plain/(double)n, 100.0*(double)tex/(double)n,
                    100.0*(double)blend/(double)n, 100.0*(double)masked/(double)n);
                std::fflush(stderr);
            }
        }
    }
    if (pxrej_ && ztestMethod >= 2u)
    {
        // Only methods 2/3 actually READ storedZ; 0/1 leave it at 0 and would bias the average.
        GSInternal::g_pxrej.zSum.fetch_add((unsigned long long)(uint32_t)z, std::memory_order_relaxed);
        GSInternal::g_pxrej.sSum.fetch_add((unsigned long long)storedZ, std::memory_order_relaxed);
        if (storedZ == 0u) GSInternal::g_pxrej.sZero.fetch_add(1ull, std::memory_order_relaxed);
        if ((uint32_t)z > storedZ) GSInternal::g_pxrej.zGT.fetch_add(1ull, std::memory_order_relaxed);
        unsigned long long cur = GSInternal::g_pxrej.sMax.load(std::memory_order_relaxed);
        while ((unsigned long long)storedZ > cur &&
               !GSInternal::g_pxrej.sMax.compare_exchange_weak(cur, (unsigned long long)storedZ)) {}
    }
    if (!zpass)
    {
        if (pxrej_) GSInternal::g_pxrej.zfail.fetch_add(1ull, std::memory_order_relaxed);
        return;
    }
    if (pxrej_) GSInternal::g_pxrej.pass.fetch_add(1ull, std::memory_order_relaxed);

    if (writeMask.writesFramebuffer())
    {
        const u8 srcR = r;
        const u8 srcG = g;
        const u8 srcB = b;

        // S12.1582: this was gated on raw state.prim.abe, so PS2X_NOBLEND suppressed only the
        // framebuffer READ while the full A/B/C/D equation still ran with Cd = 0 -- producing
        // black rather than unblended output. S12.1579 built a headline on that artefact.
        if (alphaBlendEnabled && s_blendPass)
        {
            // 12.2311: the read has already happened (frmw was computed with the real abe); consume
            // it so the compiler cannot elide the load, then skip every blend operation.
            volatile u32 sink = fbrgba;
            (void)sink;
        }
        else if (alphaBlendEnabled)
        {
            uint8_t dr = fbrgba & 0xFF;
            uint8_t dg = (fbrgba >> 8) & 0xFF;
            uint8_t db = (fbrgba >> 16) & 0xFF;
            uint8_t da = (fbrgba >> 24) & 0xFF;

            // S12.2069: IS THE GREEN ALREADY IN THE FRAMEBUFFER? Measure Cd, by column.
            // Every colour INPUT has been eliminated: no texel, no vertex (any vertex), and no
            // interpolated pixel colour carries green. The blend is Cs*As>>7 + Cd, so if Cs has no
            // green the green must be in Cd -- the destination read back from VRAM. Cd is the one
            // blend input never measured, and unlike the colour path it CAN be x-periodic, because
            // x enters the VRAM address (WritePixel uses x for exactly two things: the scissor test
            // and the address). Ungated scope (rule mCCcxlix); registration line (rule mCCcxvii).
            {
                static const bool s_cd = [] {
                    const char *e = std::getenv("PS2X_CDGREEN");
                    const bool on = (e != nullptr && e[0] != '0');
                    std::fprintf(stderr, "[cdgreen] REGISTERED enabled=%d (PS2X_CDGREEN)%c",
                                 on ? 1 : 0, 10);
                    std::fflush(stderr);
                    return on;
                }();
                if (s_cd && x >= 0 && x < 640)
                {
                    static std::atomic<unsigned long long> s_col[640];
                    static std::atomic<unsigned long long> s_gcol[640];
                    static std::atomic<unsigned long long> s_n{0ull}, s_gn{0ull};
                    const bool cdGreen = ((unsigned)dg > 64u &&
                                          (unsigned)dg > (unsigned)dr + 48u &&
                                          (unsigned)dg > (unsigned)db + 48u);
                    s_col[x].fetch_add(1ull, std::memory_order_relaxed);
                    if (cdGreen) { s_gcol[x].fetch_add(1ull, std::memory_order_relaxed);
                                   s_gn.fetch_add(1ull, std::memory_order_relaxed); }
                    if ((s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull) % 20000000ull == 0ull)
                    {
                        const int bx[7] = {74, 155, 236, 318, 399, 480, 561};
                        std::fprintf(stderr, "[cdgreen] reads=%llu cdGreenTotal=%llu | bars:",
                                     s_n.load(std::memory_order_relaxed),
                                     s_gn.load(std::memory_order_relaxed));
                        for (int z = 0; z < 7; ++z)
                        {
                            const int c = bx[z], nb = bx[z] - 6;
                            const double g = (double)s_gcol[c].load(std::memory_order_relaxed);
                            const double t = (double)s_col[c].load(std::memory_order_relaxed);
                            const double gn = (double)s_gcol[nb].load(std::memory_order_relaxed);
                            std::fprintf(stderr, " x=%d:%.0f/%.0f(nbr %.0f)", c, g, t, gn);
                        }
                        std::fprintf(stderr, " | now Cd=(%u,%u,%u)%c",
                                     (unsigned)dr, (unsigned)dg, (unsigned)db, 10);
                        std::fflush(stderr);
                    }
                }
            }

            // PABE disables alpha blending when the source alpha MSB is clear.
            if (!(state.pabe && (a & 0x80u) == 0u))
            {
                uint64_t alphaReg = ctx.alpha;
                uint8_t asel = alphaReg & 3;
                uint8_t bsel = (alphaReg >> 2) & 3;
                uint8_t csel = (alphaReg >> 4) & 3;
                uint8_t dsel = (alphaReg >> 6) & 3;
                uint8_t fix = static_cast<uint8_t>((alphaReg >> 32) & 0xFF);

                auto pickRGB = [&](uint8_t sel, int cs, int cd) -> int
                {
                    if (sel == 0)
                        return cs;
                    if (sel == 1)
                        return cd;
                    return 0;
                };
                int cAlpha = (csel == 0) ? a : (csel == 1) ? da
                                                           : fix;

                // S12.1605: COLCLAMP was decoded, plumbed to batch.state.colclamp and NEVER read.
                // CLAMP=1 saturates; CLAMP=0 (MASK) keeps the low 8 bits and WRAPS, which folds an
                // overflowing additive sum back to dark. It governs the ALPHA-BLEND OUTPUT ONLY and
                // RGB only -- deliberately NOT applied to the texture-function clamps or the
                // interpolation clamps. PS2X_COLCLAMPFIX=1 honours it so the two modes can be A/B d.
                static const bool s_ccFix = [] {
                    const char *e = std::getenv("PS2X_COLCLAMPFIX");
                    return e != nullptr && e[0] != '0';
                }();
                // S12.2049: CENSUS THE COLCLAMP VALUE THE GAME ACTUALLY SETS.
                // Without this, "the A/B changed nothing" is ambiguous between "the game sets
                // CLAMP=1 so doMask is false by construction" and "COLCLAMP is not what produces
                // the artefact". Rules mCCcxviii / mCCcxxvi: every predicted outcome needs its own
                // output path.
                {
                    static const bool s_ccC = [] {
                        const char *e = std::getenv("PS2X_CCCENSUS");
                        const bool on = (e != nullptr && e[0] != '0');
                        std::fprintf(stderr, "[cccensus] REGISTERED enabled=%d (PS2X_CCCENSUS)%c",
                                     on ? 1 : 0, 10);
                        std::fflush(stderr);
                        return on;
                    }();
                    if (s_ccC)
                    {
                        static std::atomic<unsigned long long> s_c0{0ull}, s_c1{0ull}, s_n{0ull};
                        if ((state.colclamp & 1ull) == 0ull)
                            s_c0.fetch_add(1ull, std::memory_order_relaxed);
                        else
                            s_c1.fetch_add(1ull, std::memory_order_relaxed);
                        const unsigned long long k =
                            s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                        if ((k % 20000000ull) == 0ull)
                        {
                            std::fprintf(stderr,
                                         "[cccensus] blended=%llu | CLAMP=0(MASK/wrap)=%llu"
                                         " CLAMP=1(saturate)=%llu | fixActive=%d%c",
                                         k, s_c0.load(std::memory_order_relaxed),
                                         s_c1.load(std::memory_order_relaxed),
                                         s_ccFix ? 1 : 0, 10);
                            std::fflush(stderr);
                        }
                    }
                }
                const bool doMask = s_ccFix && ((state.colclamp & 1ull) == 0ull);
                auto outClamp = [doMask](int v) -> uint8_t {
                    return doMask ? static_cast<uint8_t>(static_cast<uint32_t>(v) & 0xFFu) : clampU8(v);
                };
                {
                    static const bool s_ccCensus = [] {
                        const char *e = std::getenv("PS2X_CCCENSUS");
                        return e != nullptr && e[0] != '0';
                    }();
                    if (s_ccCensus)
                    {
                        static unsigned long long s_n = 0ull, s_mask = 0ull, s_add = 0ull, s_addMask = 0ull;
                        ++s_n;
                        const bool isAdd = ((ctx.alpha & 0xFFull) == 0x48ull);
                        // S12.2054: DO ADDITIVE FRAGMENTS CONCENTRATE AT THE BAR COLUMNS?
                        // S12.2045 measured seven green bars at constant ~81px screen pitch
                        // (x ~ 70,151,232,313,394,475,557) with a monotonically rising intensity
                        // ramp, and called that an ACCUMULATION signature. This probe is 17.5%
                        // additive by fragment count -- so the testable question is whether those
                        // additive fragments are SPATIALLY concentrated at those columns.
                        // Fresh tag [addcol]: rule mCCcxlv, grep before reusing a tag.
                        {
                            static const bool s_ac = [] {
                                const char *e = std::getenv("PS2X_ADDCOL");
                                const bool on = (e != nullptr && e[0] != '0');
                                std::fprintf(stderr,
                                             "[addcol] REGISTERED enabled=%d (PS2X_ADDCOL)%c",
                                             on ? 1 : 0, 10);
                                std::fflush(stderr);
                                return on;
                            }();
                            // S12.2057: ALL-FRAGMENT column histogram, not just additive.
                            // Additive proved spatially uniform, so it does not make the bars. But a
                            // G-channel arithmetic bug cannot produce 81px periodicity either. The
                            // remaining possibility is that the bars are EXTRA GEOMETRY -- S12.2039
                            // logged a clip=1x416 primitive, i.e. a 1px-wide 416-tall quad, which is
                            // bar-shaped. If so, those columns receive MORE fragments than their
                            // neighbours. This counts every blended fragment by column.
                            if (s_ac && x >= 0 && x < 640)
                            {
                                static unsigned long long s_all[640] = {};
                                static unsigned long long s_allTot = 0ull;
                                ++s_all[x];
                                if ((++s_allTot % 4000000ull) == 0ull)
                                {
                                    double mean = (double)s_allTot / 640.0;
                                    std::fprintf(stderr, "[allcol] frags=%llu mean/col=%.0f | bars:",
                                                 s_allTot, mean);
                                    const int bx[7] = {74, 155, 236, 318, 399, 480, 561};
                                    for (int z = 0; z < 7; ++z)
                                    {
                                        // ratio of the bar column to a neighbour 6px to its left
                                        const int nb = bx[z] - 6;
                                        const double bc = (double)s_all[bx[z]];
                                        const double nc = (double)s_all[nb];
                                        std::fprintf(stderr, " x=%d:%.0f(%.2fx nbr)", bx[z], bc,
                                                     nc > 0.0 ? bc / nc : 0.0);
                                    }
                                    std::fprintf(stderr, "%c", 10);
                                    std::fflush(stderr);
                                }
                            }
                            if (s_ac && isAdd && x >= 0 && x < 640)
                            {
                                static unsigned long long s_col[640] = {};
                                static unsigned long long s_tot = 0ull;
                                ++s_col[x];
                                if ((++s_tot % 2000000ull) == 0ull)
                                {
                                    // report the ten busiest columns and the mean, so a flat
                                    // distribution is distinguishable from spikes
                                    unsigned long long mx[10] = {}; int mi[10] = {};
                                    for (int c = 0; c < 640; ++c)
                                        for (int z = 0; z < 10; ++z)
                                            if (s_col[c] > mx[z])
                                            {
                                                for (int w = 9; w > z; --w) { mx[w]=mx[w-1]; mi[w]=mi[w-1]; }
                                                mx[z]=s_col[c]; mi[z]=c; break;
                                            }
                                    std::fprintf(stderr, "[addcol] additiveFrags=%llu mean/col=%.0f | top:",
                                                 s_tot, (double)s_tot/640.0);
                                    for (int z = 0; z < 10; ++z)
                                        std::fprintf(stderr, " x=%d:%llu", mi[z], mx[z]);
                                    std::fprintf(stderr, "%c", 10);
                                    std::fflush(stderr);
                                }
                            }
                        }
                        if ((state.colclamp & 1ull) == 0ull) ++s_mask;
                        if (isAdd) { ++s_add; if ((state.colclamp & 1ull) == 0ull) ++s_addMask; }
                        if ((s_n % 20000000ull) == 0ull)
                        {
                            std::fprintf(stderr,
                                "\n[cccensus] blendedFragments=%llu **maskMode=%llu (%.2f%%)**"
                                " additive=%llu **additiveInMaskMode=%llu**\n",
                                s_n, s_mask, 100.0*(double)s_mask/(double)s_n, s_add, s_addMask);
                            std::fflush(stderr);
                        }
                    }
                }
                r = outClamp(((pickRGB(asel, r, dr) - pickRGB(bsel, r, dr)) * cAlpha >> 7) + pickRGB(dsel, r, dr));
                g = outClamp(((pickRGB(asel, g, dg) - pickRGB(bsel, g, dg)) * cAlpha >> 7) + pickRGB(dsel, g, dg));
                b = outClamp(((pickRGB(asel, b, db) - pickRGB(bsel, b, db)) * cAlpha >> 7) + pickRGB(dsel, b, db));
            }
            else
            {
                r = srcR;
                g = srcG;
                b = srcB;
            }
        }

        const uint32_t alphaBeforeFba = static_cast<uint32_t>(a);
        // ===== PLAN 12.2174: SETTLE THE FBA CONTRADICTION WITH A COUNTER THAT CANNOT BE CAPPED. =====
        // [rastdump] reports FBA=0 on all 247 raster states; [alphahunt] reports fbaApplied=1,604,900
        // with a visible 0x7F->0xFF migration. Two probes, one register. Both read ctx.fba, and there
        // is only ONE fbaApplies site, so they cannot disagree about the value -- but [rastdump]'s
        // table is 96 slots and RESETS per window, so an FBA=1 state at ~2.8% of writes may simply
        // never make a printed window. That is a sampling artefact, not a disagreement about the
        // register. This counts every fragment unconditionally, per destination fbp, with no table.
        {
            static const bool s_fc = [] {
                const char *e = std::getenv("PS2X_FBACOUNT");
                const bool v = (e != nullptr && e[0] != '0');
                std::fprintf(stderr, "[fbacount] REGISTERED on=%d (PS2X_FBACOUNT)%c", v ? 1 : 0, 10);
                std::fflush(stderr);
                return v;
            }();
            if (s_fc)
            {
                static std::atomic<unsigned long long> s_tot{0ull}, s_set{0ull}, s_applied{0ull};
                static std::atomic<unsigned long long> s_setFbp187{0ull}, s_setFbp484{0ull};
                const unsigned long long t = s_tot.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                const bool fbaBit = (ctx.fba & 0x1ull) != 0ull;
                if (fbaBit)
                {
                    s_set.fetch_add(1ull, std::memory_order_relaxed);
                    if (ctx.frame.fbp == 187u) s_setFbp187.fetch_add(1ull, std::memory_order_relaxed);
                    if (ctx.frame.fbp == 484u) s_setFbp484.fetch_add(1ull, std::memory_order_relaxed);
                    if (writeMask.writeAlpha && ctx.frame.psm != GS_PSM_CT24)
                        s_applied.fetch_add(1ull, std::memory_order_relaxed);
                }
                // 12.2175: split by which context the draw SELECTED and what each context holds.
                static std::atomic<unsigned long long> s_c[8] = {};
                {
                    const unsigned sel = state.prim.ctxt ? 1u : 0u;
                    const unsigned f0 = state.fbaCtx0 & 1u, f1 = state.fbaCtx1 & 1u;
                    s_c[(sel << 2) | (f1 << 1) | f0].fetch_add(1ull, std::memory_order_relaxed);
                }
                if ((t % 20000000ull) == 0ull)
                {
                    std::fprintf(stderr, "[fbactx] fragments by (selected ctx, fbaCtx1, fbaCtx0):");
                    for (unsigned q = 0u; q < 8u; ++q)
                        if (s_c[q].load(std::memory_order_relaxed))
                            std::fprintf(stderr, " ctxt%u/f1=%u/f0=%u:%llu", (q >> 2) & 1u,
                                         (q >> 1) & 1u, q & 1u,
                                         (unsigned long long)s_c[q].load(std::memory_order_relaxed));
                    std::fprintf(stderr, "%c", 10);
                    std::fprintf(stderr,
                        "[fbacount] fragments=%llu | ctx.fba SET on %llu (%.3f%%) | would APPLY on %llu (%.3f%%)"
                        " | of the SET: fbp=187:%llu fbp=484:%llu%c",
                        t, s_set.load(std::memory_order_relaxed),
                        100.0 * (double)s_set.load(std::memory_order_relaxed) / (double)t,
                        s_applied.load(std::memory_order_relaxed),
                        100.0 * (double)s_applied.load(std::memory_order_relaxed) / (double)t,
                        s_setFbp187.load(std::memory_order_relaxed),
                        s_setFbp484.load(std::memory_order_relaxed), 10);
                    std::fflush(stderr);
                }
            }
        }

        const bool fbaApplies = writeMask.writeAlpha && (ctx.fba & 0x1ull) != 0ull &&
                                ctx.frame.psm != GS_PSM_CT24;
        if (fbaApplies)
        {
            a = static_cast<uint8_t>(a | 0x80u);
        }
        GSInternal::NoteAlpha(ctx.frame.fbp << 5, alphaBeforeFba, static_cast<uint32_t>(a),
                              fbaApplies, ctx.tex0.tbp0,
                              static_cast<uint32_t>(state.prim.tme),
                              static_cast<uint32_t>(ctx.tex0.tfx),
                              static_cast<uint32_t>(state.prim.abe)); // Ã‚Â§Ã‚Â§12.1377/12.1378

        u32 pixel = pack32(r, g, b, a);

        if (ctx.frame.fbmsk != 0)
        {
            pixel = (pixel & ~ctx.frame.fbmsk) | (fbrgba & ctx.frame.fbmsk);
        }

        if (preserveDestinationAlpha)
        {
            pixel = (pixel & 0x00FFFFFFu) | (fbrgba & 0xFF000000u);
        }

        // format conversion
        if (bitsPerPixel(fpsm) == 16)
        {
            pixel = Rgba8888ToRgba5551(pixel);
        }

        // The two are the picture the game draws (fbp 187) and the small picture of its after-image (fbp 484), which is often black with good reason.
        // Ã‚Â§12.1195: WHAT COLOUR DO THE DRAWS ACTUALLY DEPOSIT?
        //
        // 1.74 BILLION of ~1.8 billion texture fetches read bp=5984 and bp=15488, which are
        // fbp=187 and fbp=484 -- RENDER TARGETS that no upload ever fills (up1=0, Ã‚Â§12.1195). Their
        // blackness is therefore a statement about what the rasteriser WROTE, not about uploads.
        // This counts, per destination framebuffer, how many pixels are written and how many carry
        // non-zero RGB. Black draws mean the fault is upstream in the geometry/colour the GS is
        // handed; coloured draws mean the pixels exist and something later erases them.
        {
            static const bool s_dc = [] {
                const char *e = std::getenv("PS2X_DRAWCOLOR");
                return e != nullptr && e[0] != '0';
            }();
            if (s_dc)
            {
                struct FbStat { uint32_t fbp; uint64_t px; uint64_t nonBlack; };
                static FbStat s_fb[16] = {};
                static uint32_t s_n = 0u;
                static std::mutex s_m;
                std::lock_guard<std::mutex> lk(s_m);
                FbStat *f = nullptr;
                for (uint32_t i = 0u; i < s_n; ++i) if (s_fb[i].fbp == fbp) { f = &s_fb[i]; break; }
                if (f == nullptr && s_n < 16u) { s_fb[s_n].fbp = fbp; f = &s_fb[s_n++]; }
                if (f != nullptr) { ++f->px; if ((pixel & 0x00FFFFFFu) != 0u) ++f->nonBlack; }
                static uint64_t s_rep = 0ull;
                if ((++s_rep % 20000000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[drawcol] pixels written per framebuffer (block base):\n");
                    for (uint32_t i = 0u; i < s_n; ++i)
                        std::fprintf(stderr,
                                     "    fbpBlock=%-6u px=%-12llu nonBlackRGB=%-12llu (%5.1f%%)%s\n",
                                     s_fb[i].fbp, (unsigned long long)s_fb[i].px,
                                     (unsigned long long)s_fb[i].nonBlack,
                                     100.0 * (double)s_fb[i].nonBlack / (double)(s_fb[i].px ? s_fb[i].px : 1ull),
                                     (s_fb[i].fbp == 5984u) ? "  <== fbp=187 (main RT)"
                                         : (s_fb[i].fbp == 15488u ? "  <== fbp=484 (2nd RT)" : ""));
                }
            }
        }
        // Ã‚Â§12.1298: same key as the candidate-side call, but counted HERE -- past the scissor, past
        // alpha/z test, with the final post-blend `pixel`. This is the fork the critic identified as
        // the last one in the causal chain: if a pass with non-zero srcNonZero still writes zeros,
        // colour dies between the sample and the store; if it never reaches here, it is culled.
        // ===== PLAN 12.2147: DOES THE GAIN EXIST AT THE START OF THE FRAME, OR BUILD ACROSS IT? =====
        // 12.2146 showed the comb is a CONSTANT ~1.6x green ratio present from the first frame with
        // content, so there is no cross-frame accumulation and the loop closes inside one frame.
        // This buckets fbp=187 fragments by how far through the frame they are and records the
        // DESTINATION green -- what the render target already held when each fragment arrived.
        // Bucket 0 is the start of the frame; if the ratio is already ~1.6 there, nothing in the
        // draw sequence builds it and the source is upstream of the first draw.
        {
            static const bool s_cs = [] {
                const char *e = std::getenv("PS2X_COMBSEQ");
                const bool v = (e != nullptr && e[0] != '0');
                std::fprintf(stderr, "[combseq] REGISTERED on=%d (PS2X_COMBSEQ)%c", v ? 1 : 0, 10);
                std::fflush(stderr);
                return v;
            }();
            if (s_cs && ctx.frame.fbp == 187u && y >= 54 && y <= 391)
            {
                int dm2 = ((int)x - 358) % 36; if (dm2 < -17) dm2 += 36; if (dm2 > 18) dm2 -= 36;
                const int ad2 = dm2 < 0 ? -dm2 : dm2;
                if (ad2 <= 2 || (ad2 >= 8 && ad2 <= 14))
                {
                    static std::mutex s_m2;
                    static uint32_t s_frame = 0xFFFFFFFFu;
                    static unsigned long long s_seq = 0ull;
                    static unsigned long long s_bN[8], s_nN[8], s_bG[8], s_nG[8];
                    static unsigned long long s_rep2 = 0ull;
                    std::lock_guard<std::mutex> lk(s_m2);
                    const uint32_t f = g_frameNo.load(std::memory_order_relaxed);
                    if (f != s_frame) { s_frame = f; s_seq = 0ull; }
                    const unsigned bkt = (unsigned)std::min<unsigned long long>(s_seq / 170000ull, 7ull);
                    ++s_seq;
                    const unsigned gd = (fbrgba >> 8) & 0xFFu;
                    if (ad2 <= 2) { ++s_bN[bkt]; s_bG[bkt] += gd; }
                    else          { ++s_nN[bkt]; s_nG[bkt] += gd; }
                    // ===== PLAN 12.2150: NAME THE STATES ACTIVE ACROSS THE TRANSITION. =====
                    // 12.2149 localised the whole comb to the step between bucket 5 and bucket 6:
                    // the target is flat (d <= +1.6) for five eighths of the frame and then carries
                    // +35.20 in one bucket. So census states ONLY in buckets 5 and 6, keyed by
                    // bucket, and record the green each one WRITES as well as the green it FINDS.
                    // A state that appears in bucket 6 with a large bar/neighbour write differential,
                    // and that is absent or flat in bucket 5, is the depositor.
                    // Per-state aggregates pooled over the whole frame (12.2137-12.2147) mix the
                    // fragments before the event with those after and cannot answer this.
                    // ===== PLAN 12.2153: DOES THE TEXEL COMB LIVE IN u, OR IN SCREEN x? =====
                    // 12.2150 named tbp0=12000/12544/12608 as depositing a green comb onto a
                    // destination measured flat. Two possibilities remain and a dump cannot separate
                    // them (a Present-time dump of 12544 read FLAT while the sampled texels read
                    // +43.71 -- different instants, rule mCCcxxiv).
                    //   the source really carries a comb  -> texel green varies with u and NOT with
                    //                                        screen x once u is held fixed
                    //   the sampler manufactures it       -> texel green varies with screen x at a
                    //                                        FIXED u
                    // The RT bar period is 36 px and these sources are tbw=4 (256 px), so 36/2.25 =
                    // 16 texels: cross-tabulate the sampled texel green by (u mod 16) against the
                    // bar/neighbour partition. This needs no dump and no timing assumption.
                    {
                        const uint32_t tb = (uint32_t)ctx.tex0.tbp0;
                        // ===== PLAN 12.2154: PIN THE FORMAT TOO, AND BIN THE FULL (u,v). =====
                        // Two confounds remained. (1) v&3 pins only the low 2 bits of v, so a bin
                        // still pooled texels 4, 8, 100 rows apart. (2) These blocks are sampled as
                        // psm 0/2/19/20 at tbw 1/2/4 -- DIFFERENT formats legitimately return
                        // different bytes from the same address, so pooling across them guarantees a
                        // difference and proves nothing. Gate on one (tbp0, psm, tbw) triple and bin
                        // the exact texel. Then a bar/neighbour difference within a bin cannot be
                        // content and cannot be format: it can only be the memory changing between
                        // the two samples, or addressing that depends on more than (u,v).
                        // ===== PLAN 12.2157: KEY ON u ALONE, ON THE DEPOSITOR'S OWN BUFFER, NO PARTITION. =====
                        // 12.2154's "exact (u,v)" key was not exact: it used (v & 255) while
                        // [uvcensus] shows v reaching 509.9, so v aliased 2:1. Worse, requiring both
                        // classes to populate a bin SELECTS AGAINST THE EFFECT -- at ~2.25 px/texel a
                        // texel lying wholly inside the 5 px bar window has nbrN=0 and is dropped, so
                        // only STRADDLING texels survived, where a periodic difference is near zero
                        // by construction (471 of ~51k bins; bar/nbr ratio 0.13 against a global
                        // 0.357). d=+0.368 discriminated nothing.
                        // Fix all of it by asking a simpler question with no partition at all:
                        // what is the mean sampled texel green as a function of ABSOLUTE u?
                        //   period-16 ripple of order +-15  => the source content IS combed
                        //   smooth, total range under ~10   => no partition of u can produce +28,
                        //                                      so the +28 comes from the MAPPING
                        // v never enters, so the aliasing bug cannot recur, and per-bin n rises ~256x.
                        // Gated to the depositor's own triple (11968, psm=0, tbw=4) -- 47 draws.
                        // 12.2195: the triple was hardcoded to (11968, psm=0, tbw=4). The per-block
                        // hypothesis needs the SAME instrument pointed at a DIFFERENT pixel format,
                        // because its whole prediction is that the TEXEL period tracks the format's
                        // block width (CT32 8, PSMT8 16, PSMT4 32) while the CELL COUNT stays fixed.
                        // PS2X_TEXBYU_TBP0 / _PSM / _TBW override; defaults preserve 12.2157 exactly.
                        static const uint32_t s_byuTbp0 = []() -> uint32_t {
                            const char *e = std::getenv("PS2X_TEXBYU_TBP0");
                            return e ? (uint32_t)std::strtoul(e, nullptr, 10) : 11968u; }();
                        static const uint32_t s_byuPsm = []() -> uint32_t {
                            const char *e = std::getenv("PS2X_TEXBYU_PSM");
                            return e ? (uint32_t)std::strtoul(e, nullptr, 10) : 0u; }();
                        static const uint32_t s_byuTbw = []() -> uint32_t {
                            const char *e = std::getenv("PS2X_TEXBYU_TBW");
                            return e ? (uint32_t)std::strtoul(e, nullptr, 10) : 4u; }();
                        if (tb == s_byuTbp0 && (uint32_t)ctx.tex0.psm == s_byuPsm
                            && (uint32_t)ctx.tex0.tbw == s_byuTbw)
                        {
                            static std::mutex s_mu;
                            static std::vector<unsigned long long> s_bN2(65536), s_nN2(65536), s_bG2(65536), s_nG2(65536);
                            static unsigned long long s_uRep = 0ull;
                            std::lock_guard<std::mutex> lk2(s_mu);
                            // ===== PLAN 12.2154: BIN THE FULL (u,v), NOT u MOD 16. =====
                            // The first cut binned only (u mod 16), which does NOT pin the texel:
                            // fragments sharing u mod 16 may have u = 5, 21, 37 ... and any v, so bar
                            // and neighbour columns sampled DIFFERENT parts of the texture and the
                            // +30 green gap it reported is equally well explained by "the source has
                            // a comb". The probe could not separate its two hypotheses.
                            // The rigorous test is sharper: a deterministic sampler reading unchanging
                            // memory MUST return the same texel for the same (u,v). So bin on the FULL
                            // coordinate and compare bar against neighbour WITHIN a bin. Any non-zero
                            // difference there cannot be content -- it can only be the memory changing
                            // between the two samples, or the address arithmetic depending on
                            // something other than (u,v).
                            // ===== PLAN 12.2160: A WITHIN-LEG CONTROL THAT SCENE DRIFT CANNOT MOVE. =====
                            // PixelStorageTraits::Address has bw enter ONLY through PageId:
                            // row = (y/32)*bw. For v in [0,32) that term is 0 for ANY bw, so the
                            // computed address is BIT-IDENTICAL under tbw=2 and tbw=4. Splitting the
                            // u-profile on v<32 therefore gives a control and a treatment inside the
                            // SAME run, immune to the 230-frame scene offset that invalidated the
                            // 12.2158 A/B.
                            //   spikes unchanged at v<32, gone at v>=32 -> effTbw merely moved to
                            //       other pages; the spikes are in memory and the WRITER is next.
                            //   spikes gone at v<32 too -> something other than effTbw changed and
                            //       the whole reading is wrong.
                            const unsigned um = (unsigned)((g_lastU & 255) | (g_lastV < 32 ? 0u : 256u));
                            ++s_bN2[um]; s_bG2[um] += g_lastTexel[1]; s_nG2[um] += g_lastTexel[3];
                            static const unsigned long long s_byuEvery = []() -> unsigned long long {
                                const char *e = std::getenv("PS2X_TEXBYU_EVERY");
                                return e ? std::strtoull(e, nullptr, 10) : 3000000ull; }();
                            // 12.2199: the threshold was hardcoded at 3M. The SHUFFLE state
                            // (fbp=394 <- tbp0=12608 psm=2) accumulates only ~363k samples, so it
                            // could never print -- the probe was structurally blind to the one draw
                            // the census identified as the producer.
                            if ((++s_uRep % s_byuEvery) == 0ull)
                            {
                                std::fprintf(stderr, "%c[texbyu] tbp0=%u psm=%u tbw=%u -- mean sampled texel GREEN and ALPHA vs ABSOLUTE u (no partition)%c",
                                             10, tb, (unsigned)ctx.tex0.psm, (unsigned)ctx.tex0.tbw, 10);
                                double gmin = 1e9, gmax = -1e9, gsum = 0.0; unsigned gn = 0u;
                                for (unsigned q = 0u; q < 512u; ++q)
                                {
                                    if (s_bN2[q] < 200ull) continue;
                                    const double gg2 = (double)s_bG2[q] / (double)s_bN2[q];
                                    if (gg2 < gmin) gmin = gg2; if (gg2 > gmax) gmax = gg2;
                                    gsum += gg2; ++gn;
                                }
                                if (gn)
                                {
                                    std::fprintf(stderr, "    u-profile: %u populated bins, green range %.2f .. %.2f (span %.2f), mean %.2f%c",
                                                 gn, gmin, gmax, gmax - gmin, gsum / gn, 10);
                                    // print the profile compactly so a period-16 ripple is visible
                                    for (unsigned q = 0u; q < 512u; q += 16u)
                                    {
                                        std::fprintf(stderr, "    %s u=%3u..%3u:",
                                                     q < 256u ? "v<32 " : "v>=32", q & 255u, (q & 255u) + 15u);
                                        for (unsigned r = q; r < q + 16u; ++r)
                                            if (s_bN2[r] >= 200ull)
                                                std::fprintf(stderr, " %5.1f", (double)s_bG2[r] / (double)s_bN2[r]);
                                            else std::fprintf(stderr, "     .");
                                        std::fprintf(stderr, "%c", 10);
                                    }
                                }
                                else
                                    std::fprintf(stderr, "    (no bin reached 200 samples)%c", 10);
                                std::fflush(stderr);
                                for (unsigned q = 0u; q < 512u; ++q) { s_bN2[q]=s_nN2[q]=s_bG2[q]=s_nG2[q]=0ull; }
                            }
                        }
                    }
                    if (bkt >= 5u)
                    {
                        struct SeqEnt { uint32_t key; unsigned bkt;
                                        unsigned long long bN, nN, bW, nW, bD, nD; };
                        static SeqEnt s_st[96] = {};
                        static uint32_t s_stUsed = 0u;
                        static unsigned long long s_stOver = 0ull;
                        const uint32_t skey = (uint32_t)(state.prim.tme & 1u)
                                            | ((uint32_t)(state.prim.abe & 1u) << 1)
                                            | (((uint32_t)ctx.tex0.tbp0 & 0xFFFFu) << 2)
                                            | (((uint32_t)ctx.alpha & 0xFFu) << 18);
                        SeqEnt *se = nullptr;
                        for (uint32_t z = 0u; z < s_stUsed; ++z)
                            if (s_st[z].key == skey && s_st[z].bkt == bkt) { se = &s_st[z]; break; }
                        if (se == nullptr && s_stUsed < 96u)
                        { s_st[s_stUsed].key = skey; s_st[s_stUsed].bkt = bkt; se = &s_st[s_stUsed++]; }
                        if (se == nullptr) ++s_stOver;
                        else
                        {
                            const unsigned gw = (pixel >> 8) & 0xFFu;
                            if (ad2 <= 2) { ++se->bN; se->bW += gw; se->bD += gd; }
                            else          { ++se->nN; se->nW += gw; se->nD += gd; }
                        }
                        static unsigned long long s_stRep = 0ull;
                        if ((++s_stRep % 40000000ull) == 0ull)
                        {
                            std::fprintf(stderr, "%c[seqstate] states in buckets 5 and 6 (overflow %llu)%c",
                                         10, (unsigned long long)s_stOver, 10);
                            for (uint32_t z = 0u; z < s_stUsed; ++z)
                            {
                                const SeqEnt &e3 = s_st[z];
                                if (e3.bN < 500ull || e3.nN < 500ull) continue;
                                const double bw2 = (double)e3.bW / (double)e3.bN;
                                const double nw2 = (double)e3.nW / (double)e3.nN;
                                const double bd2 = (double)e3.bD / (double)e3.bN;
                                const double nd2 = (double)e3.nD / (double)e3.nN;
                                std::fprintf(stderr,
                                    "    bkt=%u tme=%u abe=%u tbp0=%-6u ALPHA=%02X | writeG %7.2f/%7.2f d=%+7.2f"
                                    " | destG %7.2f/%7.2f d=%+7.2f | n=%llu/%llu%s%c",
                                    e3.bkt, e3.key & 1u, (e3.key >> 1) & 1u,
                                    (e3.key >> 2) & 0xFFFFu, (e3.key >> 18) & 0xFFu,
                                    bw2, nw2, bw2 - nw2, bd2, nd2, bd2 - nd2,
                                    (unsigned long long)e3.bN, (unsigned long long)e3.nN,
                                    ((bw2 - nw2) > 10.0 && (bd2 - nd2) < 5.0)
                                        ? "   <<< DEPOSITS THE COMB ONTO A FLAT TARGET" : "", 10);
                            }
                            std::fflush(stderr);
                            for (uint32_t z = 0u; z < s_stUsed; ++z) s_st[z] = SeqEnt{};
                            s_stUsed = 0u; s_stOver = 0ull;
                        }
                    }
                    if ((++s_rep2 % 40000000ull) == 0ull)
                    {
                        std::fprintf(stderr, "%c[combseq] destination green by position within the frame%c", 10, 10);
                        for (unsigned q = 0u; q < 8u; ++q)
                        {
                            const double bg = s_bN[q] ? (double)s_bG[q] / (double)s_bN[q] : 0.0;
                            const double ng = s_nN[q] ? (double)s_nG[q] / (double)s_nN[q] : 0.0;
                            std::fprintf(stderr, "    bucket %u/8  barDestG=%7.2f nbrDestG=%7.2f  d=%+7.2f  ratio=%5.3f  (n=%llu/%llu)%c",
                                         q, bg, ng, bg - ng, ng > 0.01 ? bg / ng : 0.0,
                                         (unsigned long long)s_bN[q], (unsigned long long)s_nN[q], 10);
                        }
                        std::fflush(stderr);
                        for (unsigned q = 0u; q < 8u; ++q) { s_bN[q]=s_nN[q]=s_bG[q]=s_nG[q]=0ull; }
                    }
                }
            }
        }

        // ===== PLAN 12.2110: WHICH DRAW PAINTS THE GREEN BARS? =====
        // 12.2109 proved the bars are already in the render target (RT bars=8 while DISP/OUT=0 in the
        // same Present call), that their period is 73.45 texels -- not an integer divisor of any
        // buffer geometry -- and that the green-only property is REAL (A_G/A_R = 62; a common
        // address error would predict A_R ~ 5.6 against an observed 0.366). So one or more DRAWS
        // paint them. Rather than census the whole RT per state, ask the direct question: for each
        // state writing fbp=187, how many of its pixels land ON a bar column versus on the
        // neighbouring columns, and what green does it write there?
        // RT bar centres measured at f=1123/1124: 67 140 214 287 360 433 504 (RT space, 576 wide).
        // A state that paints the bars will show barPx >> nbrPx and a much higher green at the bars.
        {
            static const bool s_bc = [] {
                const char *e = std::getenv("PS2X_BARSRC");
                const bool v = (e != nullptr && e[0] != '0');
                std::fprintf(stderr, "[barsrc] REGISTERED on=%d%c", v ? 1 : 0, 10);
                std::fflush(stderr);
                return v;
            }();
            // ===== PLAN 12.2138: GATE ON THE BAND THE COMB ACTUALLY OCCUPIES. =====
            // The comb is not full-height: amplitude steps 5.5 -> 42.9 between y=53 and y=54, and
            // rows 0..53 are BRIGHTER than the band yet carry no comb at all. Pooling those rows
            // diluted every per-state dG by ~25% and made the artefact look scene-modulated.
            if (s_bc && ctx.frame.fbp == 187u && y >= 54 && y <= 391)
            {
                // 12.2130: RE-KEYED to the POST-FIX RT columns. The pre-fix set
                // {67,140,214,287,360,433,504} was measured on geometry rendered with the corrupted
                // screen matrix (12.2126) and is void -- the pitch changed 73 -> 36 texels. Any
                // result from the old columns says nothing about the current bars (rule mCCcxi).
                // ===== PLAN 12.2135: THE HARDCODED COLUMN LIST WAS ITSELF MIS-KEYED. =====
                // The RT dump (12.2134) fits a comb of period EXACTLY 36 through the peak at 358.
                // The old list had 319 where the grid says 322 -- 3 px off, i.e. OUTSIDE the +-2
                // window, so that slot sampled OFF-bar and diluted every "bar" average. It also
                // omitted x=178. Use the modular grid instead of a list: it cannot drift, and it
                // covers all 16 bars rather than 10 of them.
                int dm = (x - 358) % 36; if (dm < -17) dm += 36; if (dm > 18) dm -= 36;
                const int ad = dm < 0 ? -dm : dm;
                const int onBar = (ad <= 2) ? 1 : 0;
                const int onNbr = (ad >= 8 && ad <= 14) ? 1 : 0;
                if (onBar || onNbr)
                {
                    // ===== PLAN 12.2131: 24 SLOTS OVERFLOWED BY 69%. =====
                    // The re-keyed census reported overflow=83,002,049 of n=120,000,000 -- more than
                    // two thirds of fragments never entered the tally, so "no state paints the bars"
                    // was a statement about the minority that fit. Widen the table; the key is
                    // (tme,abe,tpsm,tbp0) and this scene has far more than 24 distinct textures.
                    // ===== PLAN 12.2133: IS SOURCE ALPHA HIGHER AT THE BAR COLUMNS? =====
                    // 12.2132: the two bar-painting states both use ALPHA=0x44 =
                    // (Cs - Cd)*As>>7 + Cd -- a LERP from Cd toward Cs by As. A lerp is
                    // CONTRACTIVE: repeated application converges to Cs, it cannot amplify. So the
                    // accumulation reading of 12.2131 is wrong, and the control proves it -- the
                    // one state that COULD accumulate (ALPHA=0x48, B=2 -> additive Cs*As + Cd)
                    // reads dG=+0.6, flat. For a lerp the only way to land further toward Cs at
                    // particular columns is a HIGHER As there. Record the source alpha per column.
                    struct BarEnt { uint32_t key; unsigned long long barN, nbrN, barG, nbrG, barA, nbrA; long long barR, nbrR;
                                   unsigned long long barSR, barSG, barSB, nbrSR, nbrSG, nbrSB;
                                   unsigned long long barDG, nbrDG;
                                   unsigned long long barShG, nbrShG, barShR, nbrShR, barTxG, nbrTxG;
                                   // 12.2155: with Cd, shade and texel all measured FLAT, As is the
                                   // only term of Cd + (Cs-Cd)*As/128 left that can carry the comb.
                                   unsigned long long barTxA, nbrTxA, barShA, nbrShA; };
                    static BarEnt s_tab[192] = {};
                    static uint32_t s_used = 0u;
                    static unsigned long long s_tot = 0ull, s_over = 0ull;
                    static std::mutex s_m;
                    // ===== PLAN 12.2132: DOES THE BAR-PAINTING BLEND READ Cd? =====
                    // 12.2131: every state with a positive dG has abe=1, and one of them is
                    // UNTEXTURED -- so the only source it can read for a screen-locked stripe is the
                    // DESTINATION. The PS2 blend is (A-B)*C>>7 + D with each of A/B/D selecting
                    // Cs(0) / Cd(1) / 0(2). If A, B or D selects Cd, the pass amplifies whatever is
                    // already in the render target, which is the accumulation hypothesis. Carry the
                    // ALPHA register's low byte in the key so the equation is reported per state.
                    const uint32_t key = (static_cast<uint32_t>(state.prim.tme) & 1u)
                                       | ((static_cast<uint32_t>(state.prim.abe) & 1u) << 1)
                                       | ((static_cast<uint32_t>(ctx.tex0.psm) & 0x3Fu) << 2)
                                       | ((static_cast<uint32_t>(ctx.tex0.tbp0) & 0xFFFFu) << 8)
                                       | ((static_cast<uint32_t>(ctx.alpha) & 0xFFu) << 24);
                    std::lock_guard<std::mutex> lk(s_m);
                    BarEnt *e2 = nullptr;
                    for (uint32_t z = 0u; z < s_used; ++z) if (s_tab[z].key == key) { e2 = &s_tab[z]; break; }
                    if (e2 == nullptr && s_used < 192u) { s_tab[s_used].key = key; e2 = &s_tab[s_used++]; }
                    if (e2 == nullptr) { ++s_over; }
                    else {
                    // ===== PLAN 12.2135: RECORD THE GREEN THAT IS ACTUALLY WRITTEN, AND THE
                    // DELTA IT MAKES TO THE RENDER TARGET. =====
                    // The old code accumulated the LOCAL `g`, which is pre-fbmsk: a state with
                    // fbmsk=0x00FFFFFF (alpha-only) contributed green it never stored. Worse, source
                    // green answers the wrong question. What paints a stripe is a state that RAISES
                    // the destination green more at the bar columns than beside them, so measure
                    // exactly that: post-fbmsk written green minus the destination green it replaced.
                    const unsigned gWritten = (pixel >> 8) & 0xFFu;
                    const unsigned gDest    = (fbrgba >> 8) & 0xFFu;
                    const long long gRaise  = (long long)gWritten - (long long)gDest;
                    if (onBar) { ++e2->barN; e2->barG += gWritten; e2->barA += a; e2->barR += gRaise;
                                 e2->barSR += srcR; e2->barSG += srcG; e2->barSB += srcB;
                                 e2->barDG += gDest;
                                 e2->barShG += g_lastShade[1]; e2->barShR += g_lastShade[0];
                                 e2->barTxG += g_lastTexel[1];
                                 e2->barTxA += g_lastTexel[3]; e2->barShA += g_lastShade[3]; }
                    else { ++e2->nbrN; e2->nbrG += gWritten; e2->nbrA += a; e2->nbrR += gRaise;
                           e2->nbrSR += srcR; e2->nbrSG += srcG; e2->nbrSB += srcB;
                           e2->nbrDG += gDest;
                           e2->nbrShG += g_lastShade[1]; e2->nbrShR += g_lastShade[0];
                           e2->nbrTxG += g_lastTexel[1];
                           e2->nbrTxA += g_lastTexel[3]; e2->nbrShA += g_lastShade[3]; }
                    }
                    if ((++s_tot % 20000000ull) == 0ull)
                    {
                        std::fprintf(stderr, "%c[barsrc] --- fbp=187 pixels at bar columns vs neighbours (n=%llu, overflow=%llu) ---%c",
                                     10, s_tot, s_over, 10);
                        uint32_t order[192];
                        for (uint32_t z = 0u; z < s_used; ++z) order[z] = z;
                        // ===== PLAN 12.2135: SORT BY THE EFFECT, NOT BY THE VOLUME. =====
                        // Sorting by barN and printing the top 16 hid every low-volume state --
                        // exactly where a 64k-pixel composite pass would sit. Rank by the mean green
                        // RAISE differential (bar minus neighbour), which is the quantity the
                        // hypothesis is about, and print EVERY used slot.
                        auto rank = [&](uint32_t z) -> double {
                            const BarEnt &q = s_tab[z];
                            if (q.barN < 200ull || q.nbrN < 200ull) return -1e9;
                            return (double)q.barR / (double)q.barN - (double)q.nbrR / (double)q.nbrN;
                        };
                        for (uint32_t a = 0u; a < s_used; ++a)
                            for (uint32_t b2 = a + 1u; b2 < s_used; ++b2)
                                if (rank(order[b2]) > rank(order[a]))
                                { const uint32_t t = order[a]; order[a] = order[b2]; order[b2] = t; }
                        for (uint32_t zz = 0u; zz < s_used; ++zz)
                        {
                            const uint32_t z = order[zz];
                            const BarEnt &b = s_tab[z];
                            const double bg = b.barN ? (double)b.barG / (double)b.barN : 0.0;
                            const double ng = b.nbrN ? (double)b.nbrG / (double)b.nbrN : 0.0;
                            const double ba = b.barN ? (double)b.barA / (double)b.barN : 0.0;
                            const double na = b.nbrN ? (double)b.nbrA / (double)b.nbrN : 0.0;
                            std::fprintf(stderr,
                                "    tme=%u abe=%u tpsm=%-3u tbp0=%-6u ALPHA=%02X(A=%u B=%u C=%u D=%u%s) | "
                                "barPx=%-10llu avgG=%6.1f avgA=%5.1f | nbrPx=%-10llu avgG=%6.1f avgA=%5.1f | dG=%+7.1f dA=%+6.1f%s%c",
                                key_tme(b.key), key_abe(b.key), key_psm(b.key), key_tbp(b.key),
                                (b.key >> 24) & 0xFFu,
                                (b.key >> 24) & 0x3u, ((b.key >> 26) & 0x3u),
                                ((b.key >> 28) & 0x3u), ((b.key >> 30) & 0x3u),
                                (((b.key >> 24) & 0x3u) == 1u || ((b.key >> 26) & 0x3u) == 1u ||
                                 ((b.key >> 30) & 0x3u) == 1u) ? " READS-Cd" : "",
                                b.barN, bg, ba, b.nbrN, ng, na, bg - ng, ba - na,
                                (b.barN > 1000ull && b.nbrN > 1000ull &&
                                 ((double)b.barR / (double)b.barN - (double)b.nbrR / (double)b.nbrN) > 2.0)
                                    ? "   <<< THIS STATE PAINTS THE BARS" : "", 10);
                            // 12.2138: is the SOURCE colour itself green-only? That splits
                            // "the source really is green" from "green is manufactured downstream",
                            // and the downstream path is provably channel-symmetric.
                            std::fprintf(stderr,
                                "        srcRGB bar=(%5.1f,%5.1f,%5.1f) nbr=(%5.1f,%5.1f,%5.1f)%c",
                                b.barN ? (double)b.barSR / (double)b.barN : 0.0,
                                b.barN ? (double)b.barSG / (double)b.barN : 0.0,
                                b.barN ? (double)b.barSB / (double)b.barN : 0.0,
                                b.nbrN ? (double)b.nbrSR / (double)b.nbrN : 0.0,
                                b.nbrN ? (double)b.nbrSG / (double)b.nbrN : 0.0,
                                b.nbrN ? (double)b.nbrSB / (double)b.nbrN : 0.0, 10);
                            // ===== PLAN 12.2141: PRINT THE DESTINATION GREEN DIRECTLY. =====
                            // 12.2140 had to INFER Cd by solving the blend equation from greenRAISE
                            // and the texel, and got Cd = 76.7 at the bars against 110.8 beside them
                            // -- i.e. the comb is already in the render target before this pass runs,
                            // and the pass REDUCES it. That conclusion is too important to rest on
                            // algebra when the probe already holds the measured value.
                            std::fprintf(stderr,
                                "        shadeG bar=%6.2f nbr=%6.2f d=%+6.2f | shadeR bar=%6.2f nbr=%6.2f"
                                " | texelG bar=%6.2f nbr=%6.2f d=%+6.2f%c",
                                b.barN ? (double)b.barShG / (double)b.barN : 0.0,
                                b.nbrN ? (double)b.nbrShG / (double)b.nbrN : 0.0,
                                (b.barN && b.nbrN) ? (double)b.barShG / (double)b.barN
                                                   - (double)b.nbrShG / (double)b.nbrN : 0.0,
                                b.barN ? (double)b.barShR / (double)b.barN : 0.0,
                                b.nbrN ? (double)b.nbrShR / (double)b.nbrN : 0.0,
                                b.barN ? (double)b.barTxG / (double)b.barN : 0.0,
                                b.nbrN ? (double)b.nbrTxG / (double)b.nbrN : 0.0,
                                (b.barN && b.nbrN) ? (double)b.barTxG / (double)b.barN
                                                   - (double)b.nbrTxG / (double)b.nbrN : 0.0, 10);
                            // ===== PLAN 12.2155: MEASURE THE ALPHA OPERANDS. =====
                            // 12.2154 proved the sampled texel is a clean function of (u,v): at the
                            // same texel and the same format, bar and neighbour fragments get the
                            // same green (mean signed d = +0.368 over 482 bins). So Cs is flat, Cd is
                            // flat, the shade is flat -- and As is the ONLY remaining term of
                            // out = Cd + (Cs-Cd)*As/128. A comb in As times a GREEN-DOMINANT (Cs-Cd)
                            // gives a green-only comb, with R and B suppressed in proportion, which
                            // is the whole measured signature. tcc=1 here, so As = (ta*va)>>7:
                            // print both factors separately.
                            std::fprintf(stderr, "        texelA bar=%6.2f nbr=%6.2f d=%+7.2f | shadeA bar=%6.2f nbr=%6.2f d=%+7.2f%c",
                                b.barN ? (double)b.barTxA / (double)b.barN : 0.0,
                                b.nbrN ? (double)b.nbrTxA / (double)b.nbrN : 0.0,
                                (b.barN && b.nbrN) ? (double)b.barTxA / (double)b.barN
                                                   - (double)b.nbrTxA / (double)b.nbrN : 0.0,
                                b.barN ? (double)b.barShA / (double)b.barN : 0.0,
                                b.nbrN ? (double)b.nbrShA / (double)b.nbrN : 0.0,
                                (b.barN && b.nbrN) ? (double)b.barShA / (double)b.barN
                                                   - (double)b.nbrShA / (double)b.nbrN : 0.0, 10);
                            std::fprintf(stderr, "        destG bar=%6.2f nbr=%6.2f  d=%+7.2f%c",
                                b.barN ? (double)b.barDG / (double)b.barN : 0.0,
                                b.nbrN ? (double)b.nbrDG / (double)b.nbrN : 0.0,
                                (b.barN && b.nbrN)
                                    ? (double)b.barDG / (double)b.barN - (double)b.nbrDG / (double)b.nbrN
                                    : 0.0, 10);
                            std::fprintf(stderr, "        greenRAISE bar=%+7.2f nbr=%+7.2f  d=%+7.2f%c",
                                b.barN ? (double)b.barR / (double)b.barN : 0.0,
                                b.nbrN ? (double)b.nbrR / (double)b.nbrN : 0.0,
                                (b.barN && b.nbrN)
                                    ? (double)b.barR / (double)b.barN - (double)b.nbrR / (double)b.nbrN
                                    : 0.0, 10);
                        }
                        std::fflush(stderr);
                        // ===== PLAN 12.2144: RESET PER WINDOW. THE COUNTERS HAD FROZEN. =====
                        // barsrc accumulated from process start and never reset, so tbp0=12608 and
                        // 12544 stopped changing after the 4th and 5th of 43 dumps (~n=80M of 860M):
                        // every figure 12.2137-12.2141 drew from them describes the first ~10% of the
                        // run, while the live large writer is tbp0=11968. This is the SAME cumulative
                        // trap [rastdump] fixed at 12.1618 and [texsample] at 12.2136 -- third probe,
                        // same bug, and I repaired this one twice without noticing it.
                        for (uint32_t z = 0u; z < s_used; ++z) s_tab[z] = BarEnt{};
                        s_used = 0u;
                        s_over = 0ull;
                    }
                }
            }
        }
        GSInternal::NoteRasterWrite(ctx.frame.fbp, ctx.frame.fbmsk, ctx.alpha,
                                    static_cast<uint32_t>(state.prim.tme) | (static_cast<uint32_t>(state.prim.abe) << 1), ctx.tex0.tbp0,
                                    (static_cast<uint32_t>(ctx.tex0.tbw) & 0x3Fu) |
                                        ((static_cast<uint32_t>(ctx.tex0.psm) & 0x3Fu) << 6) |
                                        ((static_cast<uint32_t>(ctx.tex0.tw) & 0xFu) << 12) |
                                        ((static_cast<uint32_t>(ctx.tex0.th) & 0xFu) << 16) |
                                        ((static_cast<uint32_t>(ctx.tex0.tcc) & 0x1u) << 20) | ((static_cast<uint32_t>(ctx.tex0.tfx) & 0x3u) << 21) |
                                        // 12.2152: PACK FBW HERE TOO. 12.2139 added FRAME.FBW to
                                        // texGeom on the CANDIDATE side only. FindOrAddRast keys on
                                        // texGeom, so write-side entries formed SEPARATE rows with
                                        // bits 24-29 zero, and the census then read as "half of all
                                        // draws have FBW=0" -- 12.2151, withdrawn. Two call sites,
                                        // one key: patch both or neither.
                                        ((static_cast<uint32_t>(ctx.frame.fbw) & 0x3Fu) << 24) |
                                        ((static_cast<uint32_t>(ctx.fba) & 0x1u) << 30),   // 12.2174: both sites
                                    ctx.test, pixel);
        GSInternal::NoteFlat(ctx.frame.fbp << 5, ctx.tex0.tbp0,
                             static_cast<uint32_t>(state.prim.tme),
                             (static_cast<uint32_t>(ctx.tex0.psm) & 0x3Fu) |
                                 ((static_cast<uint32_t>(ctx.tex0.tfx) & 0x3u) << 6) |
                                 ((static_cast<uint32_t>(ctx.alpha & 0xFFFFull) & 0xFFFu) << 8) |
                                 ((static_cast<uint32_t>(state.prim.abe) & 1u) << 24), // Ã‚Â§12.1385
                             pixel);
        GSInternal::NoteOrderWrite(ctx.frame.fbp << 5, pixel); // Ã‚Â§12.1380
        // ===== PLAN 12.1901: SEPARATE COLOUR FROM DEPTH. =====
        // [rasterdst] counted BOTH this call and the Z write below, because both run under
        // WR_RASTER -- so its top destinations (5984/9728/3744) may be Z bases, not frame bases,
        // and the "renders to 5984, displays 117/304" contradiction may be an artifact of mixing
        // them. Count the COLOUR destination separately: this is FRAME.FBP, the buffer the picture
        // actually lands in.
        {
            // 12.2282: GATED, not thread_local. As thread_local these two arrays are 256 KiB of TLS
            // PER THREAD -- 4 MiB at N=16 -- and the report divides by thread, so the [colbase]
            // census would print 1/N of the data labelled as the total: a concurrency fix that
            // silently corrupts a probe. This is a 12.1292 diagnostic, so gating removes the TLS
            // bloat, the race AND the per-colour-write work from the default path at once.
            static const bool s_colCensus = []() {
                const char *e = std::getenv("PS2X_COLCENSUS");
                return e != nullptr && e[0] != '0';
            }();
            if (!s_colCensus) { /* diagnostic disabled */ }
            else {
            static thread_local uint64_t s_colByBase[16384] = {};
            static thread_local uint64_t s_colTotal = 0ull;         // 12.2271
            // 12.1902: identity check. 117/304 receive millions of non-black pixels while
            // [dispvram] reads them as 100% zero. Before hunting a clear, prove the two sites
            // touch the SAME allocation -- a second GSCpuBackend, or a dumper reading a snapshot
            // rather than live VRAM, reconciles both observations with no clear at all.
            {
                static thread_local const uint8_t *s_seenVram = nullptr;     // 12.2271
                static thread_local const uint8_t *s_seenGlobal = nullptr;   // 12.2271
                if (m_vram != s_seenVram || g_ps2xVram != s_seenGlobal)
                {
                    s_seenVram = m_vram; s_seenGlobal = g_ps2xVram;
                    std::fprintf(stderr,
                                 "%c[vramid] WRITE path backend=%p m_vram=%p global=%p size=%llu %s%c", 10,
                                 (const void *)this, (const void *)m_vram, (const void *)g_ps2xVram,
                                 (unsigned long long)m_vramSize,
                                 (m_vram == g_ps2xVram) ? "SAME" : "<<< DIFFERENT BUFFERS", 10);
                    std::fflush(stderr);
                }
            }
            static thread_local uint64_t s_colNonBlack[16384] = {};  // 12.2271
            if (fbp < 16384u) { ++s_colByBase[fbp];
                                if ((pixel & 0x00FFFFFFu) != 0u) ++s_colNonBlack[fbp]; }
            if ((++s_colTotal % 20000000ull) == 0ull)
            {
                uint32_t bi[5] = {0,0,0,0,0}; uint64_t bv[5] = {0,0,0,0,0};
                for (uint32_t k = 0; k < 16384u; ++k)
                {
                    uint64_t v = s_colByBase[k];
                    if (v == 0ull) continue;
                    for (int sl = 0; sl < 5; ++sl)
                        if (v > bv[sl]) { for (int m = 4; m > sl; --m) { bv[m]=bv[m-1]; bi[m]=bi[m-1]; }
                                          bv[sl]=v; bi[sl]=k; break; }
                }
                std::fprintf(stderr, "%c[colourdst] total=%llu top:", 10,
                             (unsigned long long)s_colTotal);
                for (int sl = 0; sl < 5; ++sl)
                    if (bv[sl])
                    {
                        // 12.1901: the addressing is now PROVEN consistent -- base is a 256-byte
                        // block pointer, fbp<<5, so base*256 == fbp*8192, exactly where [dispvram]
                        // reads. 32M colour pixels land in fbp=117 and fbp=304 and the dump reads
                        // all zeros. So the only remaining question is what COLOUR those pixels
                        // are. Lock-free (the existing PS2X_DRAWCOLOR probe takes a mutex per
                        // pixel and would never reach the field on a 300M-write path).
                        const uint64_t nb = s_colNonBlack[bi[sl]];
                        std::fprintf(stderr, " fbp=%u(=%u):%llu nonBlack=%llu(%.1f%%)",
                                     bi[sl], bi[sl] >> 5, (unsigned long long)bv[sl],
                                     (unsigned long long)nb,
                                     100.0 * (double)nb / (double)(bv[sl] ? bv[sl] : 1ull));
                    }
                std::fflush(stderr);
            }
            }   // 12.2282: end of the PS2X_COLCENSUS block
        }
        WriteVramUnlocked(fpsm, fbp, fbw, x, y, pixel);
    }

    // PLAN 12.1718: COLOUR-vs-DEPTH census. The title screen is fill-rate bound in this software
    // rasteriser (1.97-5.10 fps at 1.7M-4.8M pixel writes/frame, vs ~19M writes/s sustained).
    // Every covered pixel costs ONE store here and a SECOND below if depth writing is on, so on a
    // 2D screen that needs no Z the depth half is pure waste. Counted with relaxed atomics on the
    // hot path and printed rarely.
    {
        extern std::atomic<unsigned long long> g_gsColorWrites;
        GSInternal::BumpBatched<&g_gsColorWrites>();   // 12.2271
    }
    if (pxrej_)
    {
        // Split by ztst: method 1 (ALWAYS) is what a full-screen Z clear looks like.
        const bool isClear = (ztestMethod == 1u);
        auto &reach = isClear ? GSInternal::g_pxrej.clrReach : GSInternal::g_pxrej.zwReach;
        auto &mskd  = isClear ? GSInternal::g_pxrej.clrMasked : GSInternal::g_pxrej.zwMasked;
        auto &nodep = isClear ? GSInternal::g_pxrej.clrNoDepth : GSInternal::g_pxrej.zwNoDepth;
        auto &done  = isClear ? GSInternal::g_pxrej.clrDone : GSInternal::g_pxrej.zwDone;
        auto &sum   = isClear ? GSInternal::g_pxrej.clrSum : GSInternal::g_pxrej.zwSum;
        auto &mx    = isClear ? GSInternal::g_pxrej.clrMax : GSInternal::g_pxrej.zwMax;
        auto &zro   = isClear ? GSInternal::g_pxrej.clrZero : GSInternal::g_pxrej.zwZero;
        reach.fetch_add(1ull, std::memory_order_relaxed);
        if (!writeMask.writeDepth) nodep.fetch_add(1ull, std::memory_order_relaxed);
        else if (ctx.zbuf.zmask) mskd.fetch_add(1ull, std::memory_order_relaxed);
        else
        {
            done.fetch_add(1ull, std::memory_order_relaxed);
            sum.fetch_add((unsigned long long)(uint32_t)z, std::memory_order_relaxed);
            if ((uint32_t)z == 0u) zro.fetch_add(1ull, std::memory_order_relaxed);
            unsigned long long cur = mx.load(std::memory_order_relaxed);
            while ((unsigned long long)(uint32_t)z > cur &&
                   !mx.compare_exchange_weak(cur, (unsigned long long)(uint32_t)z)) {}
        }
        // Remember the live Z surface so a frame-boundary clear can address it (PS2X_ZCLEAR).
        GSInternal::g_zcZbp.store(zbp, std::memory_order_relaxed);
        GSInternal::g_zcPsm.store(zpsm, std::memory_order_relaxed);
        GSInternal::g_zcFbw.store(fbw, std::memory_order_relaxed);
        GSInternal::g_zcHeight.store((uint32_t)(ctx.scissor.y1 + 1), std::memory_order_relaxed);
    }
    if (writeMask.writeDepth && !ctx.zbuf.zmask)
    {
        {
            extern std::atomic<unsigned long long> g_gsDepthWrites;
            GSInternal::BumpBatched<&g_gsDepthWrites>();   // 12.2271
        }
        WriteVramUnlocked(zpsm, zbp, fbw, x, y, static_cast<int>(zUse));
    }
    {
        extern std::atomic<unsigned long long> g_gsColorWrites;
        extern std::atomic<unsigned long long> g_gsDepthWrites;
        // 12.2300: THIS PROBE READ ZERO. 12.2271 batched g_gsColorWrites/g_gsDepthWrites into
        // thread_local residuals flushed only at the [hostfps] report, so both the VALUE read here
        // and its `% 20000000` trigger were dead -- the census printed "color=0 depth=0" for every
        // run since. Third instrument broken by that optimisation ([colbase] and [wrcat] were the
        // other two). Trigger on a local count, and flush the residuals before reading.
        // 12.2315: GATED. This block ran on EVERY pixel of EVERY run, including the baselines
        // 12.2307 called "probe-free" -- an unconditional tick plus an atomic load per pixel.
        static const bool s_zcOn = []() {
            const char *e = std::getenv("PS2X_ZCENSUS");
            return e != nullptr && e[0] != '0';
        }();
        static thread_local unsigned long long s_zcTick = 0ull;
        if (s_zcOn && (++s_zcTick % 20000000ull) == 0ull)
        {
            GSInternal::FlushBatched();
        }
        // 12.2317: BOTH conditions must carry the gate. 12.2315 added `s_zcOn &&` to the first
        // one only. Short-circuit then meant ++s_zcTick never ran, s_zcTick stayed 0, and
        // `0 % 20000000 == 0` is TRUE -- so this block printed and fflushed stderr ON EVERY PIXEL.
        // The port produced no [hostfps] at all in two 400 s runs. A gate applied to one of two
        // uses of the same variable is worse than no gate: it inverted the condition it guarded.
        if (!s_zcOn) { /* census off */ }
        else
        {
        const unsigned long long cw = g_gsColorWrites.load(std::memory_order_relaxed);
        if ((s_zcTick % 20000000ull) == 0ull)
        {
            std::fprintf(stderr, "[zcensus] color=%llu depth=%llu  depthShare=%.1f%%\n",
                         cw, g_gsDepthWrites.load(std::memory_order_relaxed),
                         100.0 * (double)g_gsDepthWrites.load(std::memory_order_relaxed) /
                             (double)(cw ? cw : 1ull));
            std::fflush(stderr);
        }
        }   // 12.2317: end of the PS2X_ZCENSUS block
    }
}

uint32_t GSCpuBackend::LookupCLUT(const GSDrawState &state,
                                  uint8_t index,
                                  uint32_t cbp,
                                  uint8_t cpsm,
                                  uint8_t csm,
                                  uint8_t csa,
                                  uint8_t sourcePsm)
{
    // ===== PLAN 12.2336: WHICH CLUT CONFIGURATIONS ARE ACTUALLY LIVE? =====
    // Before writing GLSL for the palette fetch, measure which of it is reachable. 12.2326's rule,
    // generalised: do not implement what nothing uses, and do not assume which branch is taken.
    // LookupCLUT spans CSM1/CSM2, four CLUT formats and a CSA offset; the GLSL only has to cover
    // what this title actually issues, and the census says which.
    //
    // Gating discipline (12.2317, 12.2325): the ENTIRE body is inside `if (s_on)`, including the
    // tick. The [zcensus] bug was a `s_on && (++tick % N)` whose short-circuit froze the tick at 0
    // while a second, ungated `tick % N == 0` then fired on every pixel. Nothing here mutates state
    // outside the gate, and there is no second reader.
    {
        static const bool s_on = []() {
            const char *e = std::getenv("PS2X_CLUTCFG");
            return e != nullptr && e[0] != '0';
        }();
        if (s_on)
        {
            enum { kSlots = 64, kMaxReports = 200 };
            static std::atomic<uint64_t> s_key[kSlots];
            static std::atomic<uint64_t> s_cnt[kSlots];
            static std::atomic<uint64_t> s_calls{0ull}, s_rep{0ull}, s_over{0ull};
            static std::atomic<uint64_t> s_next{4000000ull};   // 12.2338a: doubling report threshold
            // 12.2338: A CENSUS THAT STOPS REPORTING MUST SAY SO, AND MUST REPORT ITS TRUE TOTAL.
            // 12.2336 read the 8th report as the run total, concluded PSMT8 was unused, and wrote
            // a section retracting a correct spec. The window was the title screen; the real answer
            // was 71.5% PSMT8. Nothing in the output marked it as truncated -- it printed
            // "calls=32000000" as though that were everything. This teardown reporter prints the
            // FINAL totals on a CLEAN exit. NOTE: runlog.ps1 kills the process at its time cap, so this
                // does NOT run in capped runs -- the backoff below is what actually guarantees a
                // whole-run report. Kept for clean shutdowns only.
            struct FinalReport
            {
                ~FinalReport()
                {
                    const uint64_t n = s_calls.load(std::memory_order_relaxed);
                    if (n == 0ull) return;
                    const uint64_t reps = s_rep.load(std::memory_order_relaxed);
                    std::fprintf(stderr, "%c[clutcfg] ===== FINAL ===== calls=%llu overflow=%llu%s%c",
                                 10, (unsigned long long)n,
                                 (unsigned long long)s_over.load(std::memory_order_relaxed),
                                 (reps >= (uint64_t)kMaxReports)
                                     ? "  (periodic reporting was CAPPED; the lines above are PARTIAL)"
                                     : "", 10);
                    for (int i = 0; i < kSlots; ++i)
                    {
                        const uint64_t k = s_key[i].load(std::memory_order_relaxed);
                        const uint64_t c = s_cnt[i].load(std::memory_order_relaxed);
                        if (k == 0ull || c == 0ull) continue;
                        std::fprintf(stderr,
                            "[clutcfg] FINAL cpsm=%2u csm=%u csa=%2u srcPsm=%2u lin=%u : %llu (%.1f%%)%c",
                            (unsigned)((k >> 8) & 0xFFu), (unsigned)((k >> 16) & 0xFFu),
                            (unsigned)((k >> 24) & 0xFFu), (unsigned)((k >> 32) & 0xFFu),
                            (unsigned)((k >> 40) & 1u),
                            (unsigned long long)c, 100.0 * (double)c / (double)n, 10);
                    }
                    std::fflush(stderr);
                }
            };
            static FinalReport s_final;
            // key is 1-based so 0 means "empty"; pack the whole configuration.
            // 12.2339: linearFilter is in the KEY. LookupCLUT is called ONCE from samplePoint
            // when point-sampling and FOUR TIMES under bilinear (gs_cpu_backend.cpp:6425-6428), so
            // these are TAP counts, not texel counts, and a bilinear format is weighted 4x against
            // a point-sampled one. 12.2336/12.2338 both called them "texels". Splitting by filter
            // makes the weighting visible instead of silently folded into the shares.
            const uint64_t key = 1ull
                | (static_cast<uint64_t>(cpsm) << 8)
                | (static_cast<uint64_t>(csm) << 16)
                | (static_cast<uint64_t>(csa) << 24)
                | (static_cast<uint64_t>(sourcePsm) << 32)
                | (static_cast<uint64_t>(state.linearFilter ? 1u : 0u) << 40);
            bool placed = false;
            for (int i = 0; i < kSlots && !placed; ++i)
            {
                uint64_t k = s_key[i].load(std::memory_order_relaxed);
                if (k == 0ull)
                {
                    uint64_t expect = 0ull;
                    if (s_key[i].compare_exchange_strong(expect, key, std::memory_order_relaxed))
                        k = key;
                    else
                        k = expect;
                }
                if (k == key) { s_cnt[i].fetch_add(1ull, std::memory_order_relaxed); placed = true; }
            }
            if (!placed) s_over.fetch_add(1ull, std::memory_order_relaxed);
            const uint64_t n = s_calls.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            // 12.2338: the cap was 8 reports = the first 32M calls, and 12.2336 then described
            // that window as if it were the run. [rastdump] in the SAME run shows psm=19 states
            // drawing 56,325 px with written=14,065 and a real luma spread -- which cannot happen
            // without a psm=19 CLUT lookup. Either those draws land after call 32,000,000 or one of
            // the two censuses is wrong. Raise the cap so the question is answerable.
            // 12.2338a: EXPONENTIAL BACKOFF, not a fixed period with a cap.
            // The teardown reporter above does NOT fire under this harness -- runlog.ps1 kills the
            // process at the time cap, so static destructors never run (verified: 0 FINAL lines in
            // a 45 s run). A "fix" that cannot execute is not a fix, which is the same mistake in
            // miniature as the one it was meant to repair.
            // Backoff fixes it structurally: report at 4M, 8M, 16M, 32M, ... so the LAST report
            // always covers the whole run to date, at ~log2(n) lines instead of n/4M. There is no
            // cap to hit and therefore no window to mistake for the total.
            // 12.2350: PRESENT-DRIVEN REPORTING, as [sampcfg] already has. Backoff alone leaves
            // up to 50% of calls after the final report, and 12.2349 recorded that the shader's
            // warrant for eliding CSA / TEXCLUT / TEXA -- "cpsm=0, csm=0, csa=0 for 100% of 1.02e9
            // lookups" -- rested on exactly such a prefix. A single csa != 0 draw in the unmeasured
            // tail would make the shader wrong with no arm able to see it, because both the arms
            // and the oracle hardcode csa=0. This makes the claim cover the run.
            static std::atomic<uint32_t> s_lastPres{0u};
            const uint32_t pres = (uint32_t)GSInternal::g_presentTick.load(std::memory_order_relaxed);
            uint32_t lp = s_lastPres.load(std::memory_order_relaxed);
            const bool byPres = (pres >= lp + 50u)
                && s_lastPres.compare_exchange_strong(lp, pres, std::memory_order_relaxed);
            uint64_t nx = s_next.load(std::memory_order_relaxed);
            const bool byCnt = (n >= nx)
                && s_next.compare_exchange_strong(nx, nx * 2ull, std::memory_order_relaxed);
            if (byPres || byCnt)
            {
                std::fprintf(stderr, "%c[clutcfg] calls=%llu present=%u overflow=%llu%c",
                             10, (unsigned long long)n, pres,
                             (unsigned long long)s_over.load(std::memory_order_relaxed), 10);
                for (int i = 0; i < kSlots; ++i)
                {
                    const uint64_t k = s_key[i].load(std::memory_order_relaxed);
                    const uint64_t c = s_cnt[i].load(std::memory_order_relaxed);
                    if (k == 0ull || c == 0ull) continue;
                    std::fprintf(stderr,
                        "[clutcfg]   cpsm=%2u csm=%u csa=%2u srcPsm=%2u lin=%u : %llu (%.1f%%)%c",
                        (unsigned)((k >> 8) & 0xFFu), (unsigned)((k >> 16) & 0xFFu),
                        (unsigned)((k >> 24) & 0xFFu), (unsigned)((k >> 32) & 0xFFu),
                        (unsigned)((k >> 40) & 1u),
                        (unsigned long long)c, 100.0 * (double)c / (double)n, 10);
                }
                std::fflush(stderr);
            }
        }
    }

    // Ã‚Â§12.1363: the fetch is factored out so the probe below can re-run it over the WHOLE palette
    // with a key's own TEXA/TEXCLUT, not just the one index this call asked for.
    auto fetchClut = [this](const GSTexaReg &texa, const GSTexClutReg &texclut, uint8_t idx,
                            uint32_t bcbp, uint8_t bcpsm, uint8_t bcsm, uint8_t bcsa,
                            uint8_t bspsm) -> uint32_t {
        const uint32_t clutIndex = resolveClutIndex(idx, bcpsm, bcsm, bcsa, bspsm);
        // Ã‚Â§12.1366: TEXCLUT (CBW/COU/COV) is a CSM2-ONLY register. The previous form applied it
        // unconditionally, so a single TEXCLUT write anywhere in the run displaced EVERY subsequent
        // CSM1 palette read -- and `m_texclut` is one global, not per-context (`gs_frontend.h:206`),
        // so there is no scope limiting the damage. COV in particular pushes y past the 32-row page
        // height into a different page, which turns every paletted texel into the same unwritten
        // value. Measured latent on this title (`cou=0 cov=0`), fixed anyway: latent is not correct.
        // CSM2 is also a 1-D run at (COU*16 + i, COV) -- COU is in units of 16 pixels
        // (`gs_frontend.cpp:1334` stores it raw) -- not the 16-wide wrap CSM1 uses.
        const bool csm2 = (bcsm != 0u);
        const uint32_t clutWidth = (csm2 && texclut.cbw != 0u) ? static_cast<uint32_t>(texclut.cbw) : 1u;
        const uint32_t clutX = csm2 ? (static_cast<uint32_t>(texclut.cou) * 16u + clutIndex)
                                    : (clutIndex & 0x0Fu);
        const uint32_t clutY = csm2 ? static_cast<uint32_t>(texclut.cov) : (clutIndex >> 4);

        switch (bcpsm)
        {
        case GS_PSM_CT32:
            return applyTexa(texa, bcpsm, GSMem::ReadCT32(m_vram, bcbp, clutWidth, clutX, clutY));
        case GS_PSM_CT24:
            return applyTexa(texa, bcpsm, GSMem::ReadCT24(m_vram, bcbp, clutWidth, clutX, clutY));
        case GS_PSM_CT16:
            return applyTexa(texa, bcpsm, Rgba5551ToRgba8888(GSMem::ReadCT16(m_vram, bcbp, clutWidth, clutX, clutY)));
        case GS_PSM_CT16S:
            return applyTexa(texa, bcpsm, Rgba5551ToRgba8888(GSMem::ReadCT16S(m_vram, bcbp, clutWidth, clutX, clutY)));
        default:
            break;
        }
        return 0xFFFF00FFu;
    };

    // S12.1579: serve from the latch. Refill when the game asks for a reload (CLD != 0) or when
    // the palette IDENTITY changes -- keying on (cbp,cpsm,csm,csa,srcPsm) keeps two textures with
    // different palettes from sharing one snapshot, which a naive one-slot cache would do.
    static const bool s_clutCache = [] {
        const char *e = std::getenv("PS2X_CLUTCACHE");
        return e == nullptr || e[0] != '0';   // DEFAULT ON: this is a fix, not a diagnostic
    }();
    uint32_t result;
    if (s_clutCache)
    {
        // 12.2266: thread_local. All bands rasterise the SAME primitive simultaneously, so they
        // would refill this one-slot cache with identical data concurrently -- benign in value but
        // a formal data race, and a torn read of s_pal mid-refill is a real possibility. Per-thread
        // costs 1 KB per worker and removes both. Hit rate is unaffected: the key is per-primitive,
        // and every band sees the same primitive.
        static thread_local uint32_t s_pal[256];
        static thread_local uint32_t s_key[5] = {0xFFFFFFFFu, 0, 0, 0, 0};
        static thread_local bool s_valid = false;
        // 12.2271: LookupCLUT runs with s_clutCache DEFAULT ON, so these two increment on
        // every paletted texel from every band. 12.2266 made s_pal/s_key/s_valid
        // thread_local and left these behind.
        static thread_local unsigned long long s_refills = 0ull, s_hits = 0ull;
        const uint32_t key[5] = {cbp, cpsm, csm, csa, sourcePsm};
        bool same = s_valid;
        for (uint32_t k = 0u; k < 5u && same; ++k) if (s_key[k] != key[k]) same = false;
        // 12.2266: compare against this thread's own last-seen generation.
        static thread_local uint64_t s_seenGen = 0ull;
        const uint64_t curGen = g_ps2xClutGen.load(std::memory_order_relaxed);
        if (!same || s_seenGen != curGen)
        {
            for (uint32_t e = 0u; e < 256u; ++e)
                s_pal[e] = fetchClut(state.texa, state.texclut, static_cast<uint8_t>(e),
                                     cbp, cpsm, csm, csa, sourcePsm);
            for (uint32_t k = 0u; k < 5u; ++k) s_key[k] = key[k];
            s_valid = true;
            s_seenGen = curGen;   // 12.2266: per-thread, never consumed globally
            ++s_refills;
        }
        else ++s_hits;
        result = s_pal[index & 0xFFu];
        static const bool s_rep = [] {
            const char *e = std::getenv("PS2X_CLUTSTATS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_rep && ((s_refills + s_hits) % 2000000ull) == 0ull)
        {
            std::fprintf(stderr, "\n[clutcache] lookups=%llu refills=%llu hits=%llu\n",
                         s_refills + s_hits, s_refills, s_hits);
            std::fflush(stderr);
        }
    }
    else
    {
        result = fetchClut(state.texa, state.texclut, index, cbp, cpsm, csm, csa, sourcePsm);
    }

    // Ã‚Â§12.1363 -- THE HEADWATER. Ã‚Â§12.1297 named `tbp0=0 psm=27` (PSMT8H) as the ONLY source of real
    // colour in the whole frame and the CLUT path as unmeasured; 65 sections went upstream instead.
    // Ã‚Â§12.1361 has since PROVEN geometry is lossless (16,988 primitives, ~1 per XGKICK), so the
    // 2-colour-bin output cannot be starvation -- it has to be what the samples RETURN.
    // Two numbers separate the two remaining stories, and nothing else does:
    //   distinct INDICES sampled  -- if 1, the index data is wrong (texture reads are constant)
    //   distinct non-zero PALETTE entries -- if ~0, the palette is wrong (CLUT upload/addressing)
    // Both are counted per (cbp,cpsm,csm,csa,sourcePsm) key, because a single wrong CSA or CBP would
    // otherwise average away against the keys that work.
    {
        static const bool s_on = [] {
            const char *e = std::getenv("PS2X_CLUTPROBE");
            return e != nullptr && e[0] != '0';
        }();
        if (s_on)
        {
            struct ClutEnt
            {
                uint32_t cbp;
                uint8_t cpsm, csm, csa, spsm;
                GSTexaReg texa;
                GSTexClutReg texclut;
                uint64_t idxSeen[4]; // 256-bit set of RAW indices this key was asked for
                uint64_t n, retNonZeroRgb;
                // TEX0.CLD is parsed (gs_frontend.cpp:1272/1302) and then IGNORED -- there is no CLUT
                // cache (`// TODO: clut cache`, :358), so every lookup re-reads LIVE VRAM at CBP.
                // On hardware CLD=0 means "do NOT reload, use the latched CLUT". If the game stages a
                // palette, latches it, then reuses that VRAM, live reads return whatever is there now.
                // A mostly-CLD=0 distribution makes the missing cache a live suspect; all-CLD=1 clears it.
                uint32_t cldSeen;
                // Ã‚Â§12.1364: "non-zero" is NOT "visible". The screen metric that separates the port
                // from PCSX2 is DISTINCT COLOUR BINS (2 vs 14-19), and a palette of 77 distinct but
                // near-black greys satisfies every non-zero test ever run here while still landing in
                // one bin. Bucket the returned colour by max(R,G,B) so brightness is measured, not
                // assumed, and count index frequency so a palette that is bright in entries nobody
                // samples cannot masquerade as a bright frame.
                uint64_t lumHist[8];
                uint32_t idxCount[256];
            };
            static ClutEnt s_c[24] = {};
            static uint32_t s_cn = 0u;
            static uint64_t s_cOverflow = 0ull; // rule (dccxcii): no silent caps
            static uint64_t s_tick = 0ull;


            ClutEnt *e = nullptr;
            for (uint32_t i = 0u; i < s_cn; ++i)
                if (s_c[i].cbp == cbp && s_c[i].cpsm == cpsm && s_c[i].csm == csm &&
                    s_c[i].csa == csa && s_c[i].spsm == sourcePsm)
                {
                    e = &s_c[i];
                    break;
                }
            if (e == nullptr)
            {
                if (s_cn < 24u)
                {
                    e = &s_c[s_cn++];
                    e->cbp = cbp;
                    e->cpsm = cpsm;
                    e->csm = csm;
                    e->csa = csa;
                    e->spsm = sourcePsm;
                    e->texa = state.texa;
                    e->texclut = state.texclut;
                    e->idxSeen[0] = e->idxSeen[1] = e->idxSeen[2] = e->idxSeen[3] = 0ull;
                    e->n = 0ull;
                    e->retNonZeroRgb = 0ull;
                    e->cldSeen = 0u;
                    for (uint32_t k = 0u; k < 8u; ++k) e->lumHist[k] = 0ull;
                    for (uint32_t k = 0u; k < 256u; ++k) e->idxCount[k] = 0u;
                }
                else
                {
                    ++s_cOverflow;
                }
            }
            if (e != nullptr)
            {
                ++e->n;
                e->idxSeen[index >> 6] |= 1ull << (index & 63u);
                e->retNonZeroRgb += ((result & 0x00FFFFFFu) != 0u) ? 1ull : 0ull;
                e->cldSeen |= 1u << (state.context.tex0.cld & 0x7u);
                ++e->idxCount[index];
                const uint32_t rr = result & 0xFFu;
                const uint32_t gg = (result >> 8) & 0xFFu;
                const uint32_t bb = (result >> 16) & 0xFFu;
                const uint32_t lum = (rr > gg ? (rr > bb ? rr : bb) : (gg > bb ? gg : bb));
                const uint32_t bucket = (lum == 0u)   ? 0u
                                        : (lum < 8u)  ? 1u
                                        : (lum < 16u) ? 2u
                                        : (lum < 32u) ? 3u
                                        : (lum < 64u) ? 4u
                                        : (lum < 128u) ? 5u
                                        : (lum < 192u) ? 6u
                                                       : 7u;
                ++e->lumHist[bucket];
            }

            // Rule (ii): report on a schedule that fires even when this path is a SMALL FRACTION of
            // all texture fetches. CLUT lookups are a minority of the ~1.8 G fetches per run, so a
            // 20 M-only threshold could report nothing at all and be misread as "the path is cold".
            ++s_tick;
            if (s_tick == 200000ull || s_tick == 2000000ull || (s_tick % 20000000ull) == 0ull)
            {
                std::fprintf(stderr,
                             "\n[clut] --- palette vs index census (keys=%u overflow=%llu lookups=%llu) ---\n",
                             s_cn, (unsigned long long)s_cOverflow, (unsigned long long)s_tick);
                for (uint32_t i = 0u; i < s_cn; ++i)
                {
                    const ClutEnt &c = s_c[i];
                    const bool is4 = (c.spsm == GS_PSM_T4 || c.spsm == GS_PSM_T4HH || c.spsm == GS_PSM_T4HL);
                    const uint32_t entries = is4 ? 16u : 256u;

                    uint32_t idxDistinct = 0u;
                    for (uint32_t w = 0u; w < 4u; ++w)
                        for (uint32_t b = 0u; b < 64u; ++b)
                            if ((c.idxSeen[w] >> b) & 1ull) ++idxDistinct;

                    uint32_t pal[256];
                    uint32_t palDistinct = 0u, palNonZeroRgb = 0u, palDistinctNonZero = 0u;
                    for (uint32_t k = 0u; k < entries; ++k)
                    {
                        const uint32_t v = fetchClut(c.texa, c.texclut, static_cast<uint8_t>(k),
                                                     c.cbp, c.cpsm, c.csm, c.csa, c.spsm);
                        bool dup = false;
                        for (uint32_t j = 0u; j < palDistinct; ++j)
                            if (pal[j] == v) { dup = true; break; }
                        if (!dup) pal[palDistinct++] = v;
                        if ((v & 0x00FFFFFFu) != 0u) ++palNonZeroRgb;
                    }
                    // Ã‚Â§12.1368 (harsh-critic correction): `& 0x00FFFFFF` counts the 178-entry pad
                    // constant 0x00008700 as a real colour -- its GREEN byte is 0x87 -- so
                    // palDistinctNonZero read 77 when only 76 entries carry usable colour, and the
                    // "77 indices == 77 colours" identity Ã‚Â§12.1365 leaned on was arithmetic on two
                    // quantities that are not the same thing. An entry with ALPHA=0 cannot contribute
                    // colour whatever its RGB, so count VISIBLE entries separately.
                    uint32_t palDistinctVisible = 0u;
                    for (uint32_t j = 0u; j < palDistinct; ++j)
                    {
                        if ((pal[j] & 0x00FFFFFFu) != 0u) ++palDistinctNonZero;
                        if ((pal[j] & 0x00FFFFFFu) != 0u && (pal[j] & 0xFF000000u) != 0u)
                            ++palDistinctVisible;
                    }

                    std::fprintf(stderr,
                                 "    cbp=%-6u cpsm=%-3u csm=%u csa=%-2u srcPsm=%-3u | lookups=%-12llu "
                                 "idxDistinct=%-4u/%u | palDistinct=%-4u palNonZeroRGB=%-4u/%u "
                                 "palDistinctNonZero=%-4u palDistinctVisible=%-4u | retNonZeroRGB=%llu (%5.1f%%)\n",
                                 c.cbp, (unsigned)c.cpsm, (unsigned)c.csm, (unsigned)c.csa,
                                 (unsigned)c.spsm, (unsigned long long)c.n, idxDistinct, entries,
                                 palDistinct, palNonZeroRgb, entries, palDistinctNonZero,
                                 palDistinctVisible,
                                 (unsigned long long)c.retNonZeroRgb,
                                 100.0 * (double)c.retNonZeroRgb / (double)(c.n ? c.n : 1ull));
                    std::fprintf(stderr,
                                 "        cldMask=0x%02X texclut(cbw=%u cou=%u cov=%u) texa(ta0=%u aem=%u ta1=%u) pal[0..7]=",
                                 c.cldSeen,
                                 (unsigned)c.texclut.cbw, (unsigned)c.texclut.cou,
                                 (unsigned)c.texclut.cov, (unsigned)c.texa.ta0,
                                 c.texa.aem ? 1u : 0u, (unsigned)c.texa.ta1);
                    for (uint32_t k = 0u; k < 8u && k < entries; ++k)
                        std::fprintf(stderr, "%08X ",
                                     fetchClut(c.texa, c.texclut, static_cast<uint8_t>(k),
                                               c.cbp, c.cpsm, c.csm, c.csa, c.spsm));
                    std::fprintf(stderr, "\n");
                    // Where they lie: 3C0000 to 3C8000 (hex) are the 32 palettes for the textures of the 3D picture; the small picture of the after-image begins right behind, at 3C8000, and is often empty.
                    // S12.1583: RAW VRAM vs WHAT fetchClut RETURNS, side by side. The dominant palettes resolve
                    // to 0xXXFFFFFF -- constant white RGB with only alpha moving -- and under TFX=0 MODULATE a
                    // white texel contributes no colour. Two rival explanations: the palette DATA in VRAM is
                    // white, or the palette READ is wrong. Printing the raw words at cbp*256 beside the decoded
                    // entries separates them. These CLUTs also sit at 0x3C1400-0x3C6800, the same last-256KB
                    // region where a render target measured 99.58% empty.
                    if (m_vram != nullptr)
                    {
                        const uint32_t base = c.cbp * 256u;
                        std::fprintf(stderr, "        rawVRAM@0x%06X =", base);
                        for (uint32_t k = 0u; k < 8u; ++k)
                        {
                            uint32_t w = 0u;
                            std::memcpy(&w, m_vram + ((base + k * 4u) & 0x003FFFFCu), 4u);
                            std::fprintf(stderr, " %08X", w);
                        }
                        unsigned long long nz = 0ull, ones = 0ull;
                        for (uint32_t k = 0u; k < 256u; ++k)
                        {
                            uint32_t w = 0u;
                            std::memcpy(&w, m_vram + ((base + k * 4u) & 0x003FFFFCu), 4u);
                            if ((w & 0x00FFFFFFu) != 0u) ++nz;
                            if ((w & 0x00FFFFFFu) == 0x00FFFFFFu) ++ones;
                        }
                        std::fprintf(stderr, " | of 256 words: **nonZeroRGB=%llu whiteRGB=%llu**\n", nz, ones);
                        std::fflush(stderr);
                    }

                    // Ã‚Â§12.1364: brightness of what the lookups RETURNED, bucketed by max(R,G,B).
                    // If everything piles into buckets 0-3 the palette is "non-zero" and still black
                    // on screen, which is the only story left that fits 2 colour bins.
                    std::fprintf(stderr,
                                 "        retLum max(R,G,B): 0=%llu 1-7=%llu 8-15=%llu 16-31=%llu "
                                 "32-63=%llu 64-127=%llu 128-191=%llu 192-255=%llu\n",
                                 (unsigned long long)c.lumHist[0], (unsigned long long)c.lumHist[1],
                                 (unsigned long long)c.lumHist[2], (unsigned long long)c.lumHist[3],
                                 (unsigned long long)c.lumHist[4], (unsigned long long)c.lumHist[5],
                                 (unsigned long long)c.lumHist[6], (unsigned long long)c.lumHist[7]);

                    // Top indices by sample frequency, with the colour each one resolves to. A bright
                    // palette entry that nothing samples contributes nothing to the frame.
                    std::fprintf(stderr, "        top idx: ");
                    {
                        uint32_t used[8] = {0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u};
                        uint32_t nUsed = 0u;
                        for (uint32_t slot = 0u; slot < 8u; ++slot)
                        {
                            uint32_t best = 0xFFFFFFFFu, bestN = 0u;
                            for (uint32_t k = 0u; k < 256u; ++k)
                            {
                                bool taken = false;
                                for (uint32_t j = 0u; j < nUsed; ++j)
                                    if (used[j] == k) { taken = true; break; }
                                if (taken) continue;
                                if (c.idxCount[k] > bestN) { bestN = c.idxCount[k]; best = k; }
                            }
                            if (best == 0xFFFFFFFFu) break;
                            used[nUsed++] = best;
                            std::fprintf(stderr, "%u(n=%u,%08X) ", best, bestN,
                                         fetchClut(c.texa, c.texclut, static_cast<uint8_t>(best),
                                                   c.cbp, c.cpsm, c.csm, c.csa, c.spsm));
                        }
                    }
                    std::fprintf(stderr, "\n");

                    // Full palette, once, so the shape (dark ramp vs scrambled vs correct) is visible
                    // rather than inferred from eight entries.
                    if (s_tick == 200000ull)
                    {
                        std::fprintf(stderr, "        FULL PALETTE (%u entries):\n", entries);
                        for (uint32_t k = 0u; k < entries; ++k)
                        {
                            if ((k % 16u) == 0u) std::fprintf(stderr, "          [%3u] ", k);
                            std::fprintf(stderr, "%08X ",
                                         fetchClut(c.texa, c.texclut, static_cast<uint8_t>(k),
                                                   c.cbp, c.cpsm, c.csm, c.csa, c.spsm));
                            if ((k % 16u) == 15u) std::fprintf(stderr, "\n");
                        }
                    }
                }
            }
        }
    }

    return result;
}

// ===== PLAN 12.2520: THE PER-TEXEL ENV GUARDS =====
// 12.2519 measured SampleTexture at 48.8% of frame time. Reading it, the per-texel lambda
// `samplePoint` carried SIX function-local `static const bool` env reads -- and MSVC emits a
// guard-variable load and test for each, on every texel, forever, whether or not the probe
// is on. Plus two thread_local stores (g_lastU/g_lastV) for the 12.2153 u-profile probe
// whose entire investigation line was WITHDRAWN at 12.2200.
//
// This is 12.2236 verbatim -- "an instrument added to the hot loop in the same build being
// used to measure a hot-loop speedup, which is the mistake this project has now made three
// times" -- sitting in the single hottest function in the port.
//
// Hoisted to file scope: dynamically initialised once at static-init, no guard on access.
// Semantics are identical; only the per-call guard disappears.
static const bool g_tpBloomw = []() { const char *e = std::getenv("PS2X_BLOOMW");
                                  return e != nullptr && e[0] != '0'; }();
static const bool g_tpAlphachk = []() { const char *e = std::getenv("PS2X_ALPHACHK");
                                  return e != nullptr && e[0] != '0'; }();
static const bool g_tpTexsample = []() { const char *e = std::getenv("PS2X_TEXSAMPLE");
                                  return e != nullptr && e[0] != '0'; }();
static const bool g_tpVramid = []() { const char *e = std::getenv("PS2X_VRAMID");
                                  return e != nullptr && e[0] != '0'; }();
static const bool g_tpOrder = []() { const char *e = std::getenv("PS2X_ORDER");
                                  return e != nullptr && e[0] != '0'; }();
static const bool g_tpIdxbins = []() { const char *e = std::getenv("PS2X_IDXBINS");
                                  return e != nullptr && e[0] != '0'; }();
// 12.2533: the current batch's GPU-eligibility verdict, computed once per DrawPrimitive and read
// at the per-pixel census site. -1 = not evaluated this batch.
//
// ⚠ N=1 ONLY, stated here rather than discovered from a wrong number later. This is thread_local
// and it is WRITTEN in DrawPrimitive (submitting thread) but READ in the per-pixel path, which at
// N>1 runs on band workers -- they would each see their own -1 and count nothing, yielding a
// silent, plausible-looking zero. The band dispatch would have to carry the verdict for N>1 to
// work. Every census run below pins PS2X_RASTER_THREADS=1, and the report prints the pixel total
// so a collapse to zero is visible rather than inferred.
thread_local int g_eligNow = -1;

// 12.2529: file scope, NOT function-local statics. See 12.2520 -- a magic static costs a
// thread-safe-init guard load per call, and these sit in the bilinear quad path.
static const bool g_tpNoLerp = []() { const char *e = std::getenv("PS2X_NOLERP");
                                      return e != nullptr && e[0] != '0'; }();
static const bool g_tpQuad = []() { const char *e = std::getenv("PS2X_TAPQUAD");
                                    return e != nullptr && e[0] != '0'; }();
static const bool g_tpAnyU = []() { const char *e = std::getenv("PS2X_UVPROFILE");
                                    return e != nullptr && e[0] != '0'; }();

uint32_t GSCpuBackend::SampleTexture(const GSDrawState &state, float s, float t, float q, uint16_t u, uint16_t v)
{
    // 12.2519: this marker was declared in the GSProf enum and NEVER PLACED, so the profile
    // reported "texture sample=0%" -- which reads as a measurement of zero and is nothing of the kind.
    // Only kSubmit/kWritePixel/kSpriteSetup/kTriSetup existed, so "tri setup 44.9%" was
    // actually ALL of DrawTriangle except the ROP, with sampling and span iteration folded
    // into a label that names neither.
    GSProf::Marker _gsm(GSProf::enabled() ? GSProf::kTexSample : GSProf::kIdle);
    const auto &ctx = state.context;
    const auto &tex = ctx.tex0;

    const int texW = state.textureWidth;
    const int texH = state.textureHeight;
    const uint64_t clamp = ctx.clamp;
    const uint8_t wrapU = static_cast<uint8_t>(clamp & 0x3u);
    const uint8_t wrapV = static_cast<uint8_t>((clamp >> 2) & 0x3u);
    const uint16_t minU = static_cast<uint16_t>((clamp >> 4) & 0x3FFu);
    const uint16_t maxU = static_cast<uint16_t>((clamp >> 14) & 0x3FFu);
    const uint16_t minV = static_cast<uint16_t>((clamp >> 24) & 0x3FFu);
    const uint16_t maxV = static_cast<uint16_t>((clamp >> 34) & 0x3FFu);

    // S12.2024: DOES THE GAME INTEND TO TILE? This is the reference the investigation lacks.
    // UV extents never exceed one texture (S12.2005) and the sampler's width is correct
    // (S12.2024), so the ~10x magnification is either under-scaled ST or oversized primitives.
    // WMS/WMT settles the intent: REPEAT(0) means the game EXPECTS coordinates to run past the
    // texture and wrap -- so UVs confined to 0..texW-1 would be under-scaled. CLAMP(1) means it
    // expects a single stretched copy, and the present density may be correct.
    //   0=REPEAT  1=CLAMP  2=REGION_CLAMP  3=REGION_REPEAT
    {
        static const bool s_wc = [] {
            const char *e = std::getenv("PS2X_WRAPCENSUS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_wc)
        {
            static std::atomic<unsigned long long> s_hist[16];
            static std::atomic<unsigned long long> s_n{0ull};
            s_hist[((wrapU & 3u) << 2) | (wrapV & 3u)].fetch_add(1ull, std::memory_order_relaxed);
            const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            if ((k % 50000000ull) == 0ull)
            {
                static const char *kName[4] = {"REPEAT", "CLAMP", "REGCLAMP", "REGREPEAT"};
                std::fprintf(stderr, "[wrapcensus] samples=%llu |", k);
                for (uint32_t z = 0u; z < 16u; ++z)
                {
                    const unsigned long long v = s_hist[z].load(std::memory_order_relaxed);
                    if (v != 0ull)
                        std::fprintf(stderr, " U=%s,V=%s:%llu", kName[(z >> 2) & 3u],
                                     kName[z & 3u], v);
                }
                std::fprintf(stderr, "%c", 10);
                std::fflush(stderr);
            }
        }
    }

    float texUf, texVf;
    if (state.prim.fst)
    {
        texUf = static_cast<float>(u) / 16.0f;
        texVf = static_cast<float>(v) / 16.0f;
    }
    else
    {
        const float invQ = 1.0f / fabsQ(q);
        texUf = s * invQ * static_cast<float>(texW);
        texVf = t * invQ * static_cast<float>(texH);
    }

    // Ã‚Â§12.1296: the last variable standing (Ã‚Â§12.1295). Record the U/V RANGE per (target, tbp0) edge,
    // plus how many samples land at u >= the buffer's real width -- 5984 is 576 px wide (tbw=9) but
    // DECLARED 1024x1024, so any u past 576 reads memory the rasteriser never wrote. `fst` is in the
    // key because the two coordinate paths above are completely different code.
    // S12.2030: DISTRIBUTION OF S/T MAGNITUDE AS THEY ARRIVE AT THE DIVIDE.
    // REPEAT is set on 94.6% of texels (the game intends TILING) yet UV extents never exceed one
    // texture, and q<1 AMPLIFIES s -- so s itself must be small. This buckets |s| and |t| by
    // magnitude and tracks extremes, to turn "s must be small" into a measured distribution.
    // S12.2029 RULE mCCcxvii: announce at REGISTRATION, not only at the period, so that silence
    // before the first period is distinguishable from a disabled probe.
    {
        static const bool s_sc = [] {
            const char *e = std::getenv("PS2X_STCENSUS");
            const bool on = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[stcensus] REGISTERED enabled=%d (PS2X_STCENSUS)%c",
                         on ? 1 : 0, 10);
            std::fflush(stderr);
            return on;
        }();
        if (s_sc)
        {
            static std::atomic<unsigned long long> s_n{0ull};
            static std::atomic<unsigned long long> s_b[8];   // |s| magnitude buckets
            static std::atomic<unsigned long long> s_zero{0ull};
            const float as = (s < 0.0f) ? -s : s;
            unsigned bi = 0u;
            if (as == 0.0f) { s_zero.fetch_add(1ull, std::memory_order_relaxed); bi = 0u; }
            else if (as < 1.0e-3f) bi = 1u;
            else if (as < 1.0e-1f) bi = 2u;
            else if (as < 1.0f)    bi = 3u;
            else if (as < 10.0f)   bi = 4u;
            else if (as < 100.0f)  bi = 5u;
            else if (as < 1000.0f) bi = 6u;
            else                   bi = 7u;
            s_b[bi].fetch_add(1ull, std::memory_order_relaxed);
            const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            if ((k % 50000000ull) == 0ull)
            {
                static const char *kN[8] = {"==0", "<1e-3", "<0.1", "<1", "<10", "<100",
                                            "<1e3", ">=1e3"};
                std::fprintf(stderr, "[stcensus] n=%llu |s| buckets:", k);
                for (unsigned z = 0u; z < 8u; ++z)
                    std::fprintf(stderr, " %s:%llu", kN[z],
                                 s_b[z].load(std::memory_order_relaxed));
                std::fprintf(stderr, " | exact0=%llu | now s=%.6f t=%.6f q=%.6f -> u=%.2f v=%.2f%c",
                             s_zero.load(std::memory_order_relaxed),
                             (double)s, (double)t, (double)q, (double)texUf, (double)texVf, 10);
                std::fflush(stderr);
            }
        }
    }

    // S12.2027: MEASURE THE Q VALUE REACHING THE RASTERISER. Never done before.
    // gs_frontend.cpp:763 and :905 execute `m_curQ = 1.0f;` at the head of EVERY GIFtag, but on
    // hardware Q is a LATCHED register that persists across tags. If Q is wrongly 1.0, then
    // S/Q collapses to S, and under-scaled S is exactly the ~10x magnification signature
    // (S12.1992). The interpolation of Q is verified correct (per-pixel DDA); its VALUE is not.
    // The only existing Q printer is behind PS2_IF_AGRESSIVE_LOGS, capped at 64 primitives, and
    // "stq0=" appears in zero logs on disk -- so this quantity has never been observed.
    {
        static const bool s_qc = [] {
            const char *e = std::getenv("PS2X_QCENSUS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_qc)
        {
            static std::atomic<unsigned long long> s_n{0ull}, s_exact1{0ull}, s_near1{0ull};
            static std::atomic<unsigned long long> s_lt{0ull}, s_gt{0ull}, s_bad{0ull};
            const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            if (!(q > -1.0e30f && q < 1.0e30f)) s_bad.fetch_add(1ull, std::memory_order_relaxed);
            else if (q == 1.0f) s_exact1.fetch_add(1ull, std::memory_order_relaxed);
            else if (q > 0.999f && q < 1.001f) s_near1.fetch_add(1ull, std::memory_order_relaxed);
            else if (q < 1.0f) s_lt.fetch_add(1ull, std::memory_order_relaxed);
            else s_gt.fetch_add(1ull, std::memory_order_relaxed);
            if ((k % 50000000ull) == 0ull)
            {
                std::fprintf(stderr,
                             "[qcensus] n=%llu | q==1.0 EXACT=%llu near1=%llu q<1=%llu q>1=%llu"
                             " nonfinite=%llu | sample q=%.6f s=%.3f t=%.3f%c",
                             k, s_exact1.load(std::memory_order_relaxed),
                             s_near1.load(std::memory_order_relaxed),
                             s_lt.load(std::memory_order_relaxed),
                             s_gt.load(std::memory_order_relaxed),
                             s_bad.load(std::memory_order_relaxed),
                             (double)q, (double)s, (double)t, 10);
                std::fflush(stderr);
            }
        }
    }

    GSInternal::NoteUV(state.context.frame.fbp, state.context.tex0.tbp0,
                       static_cast<uint32_t>(state.prim.fst), texUf, texVf,
                       static_cast<uint32_t>(state.context.tex0.tbw) * 64u);

    auto samplePoint = [&](int sampleU, int sampleV) -> uint32_t
    {
        // 12.2524: the wrap is now the caller's job for the bilinear quad -- see samplePointWrapped
        // below. Point sampling still wraps here.
        sampleU = wrapTextureCoordinate(sampleU, texW, wrapU, minU, maxU);
        sampleV = wrapTextureCoordinate(sampleV, texH, wrapV, minV, maxV);
        if (g_tpAnyU) { g_lastU = sampleU; g_lastV = sampleV; }   // 12.2520: 12.2153's
        // u-profile probe, whose line was withdrawn at 12.2200. Two TLS stores per texel.

        // Careful with fixed addresses here: 11968 is only the first block of the game's memory for textures (11968 to 15360). It gives out the first gap that fits, to textures and to the
        // pictures of the glow alike, anew as things come and go. So one address is loaded and drawn in several widths, and it is the glow's only as long as nothing else has taken it.
        // ===== PLAN 12.2158: READ THE BLOOM LEVELS AT THE WIDTH THEY WERE WRITTEN. =====
        // 12.2157 found bright-green spikes at u = 0 and 7 (mod 8) -- the first and last column of
        // every 8-wide PSMCT32 block -- in tbp0=11968 sampled at tbw=4. [uvcensus] shows 11968 is
        // the 128x128 level of the bloom pyramid (11968 <- 13216 with u,v = [2..128]) and the
        // u-profile populates only bins 0..127, so the buffer really is 128 texels wide. Reading a
        // 128-wide surface with tbw=4 (256) gives the reader a row stride twice the writer's, so its
        // block-column arithmetic lands on the wrong words at every block boundary -- exactly the
        // observed period. Corroborated by wwatch.log: 11968 is written by cat=upload at BOTH dbw=4
        // and dbw=2, and by cat=raster at dbw=1. Three strides on one region.
        // Gated, and scoped to the bloom family only: these blocks are legitimately read at tbw=1, 2
        // and 4 by different draws (12.2153), so a blanket override would trade one addressing bug
        // for another.
        uint32_t effTbw = tex.tbw;
        {
            const bool s_bw = g_tpBloomw;   // 12.2520 hoisted
            if (s_bw && tex.tbw == 4u && tex.psm == 0u &&
                (tex.tbp0 == 11968u || tex.tbp0 == 12544u || tex.tbp0 == 12608u ||
                 tex.tbp0 == 12000u || tex.tbp0 == 12032u || tex.tbp0 == 12096u))
                effTbw = 2u;
        }

        u32 out = ReadVramUnlocked(tex.psm, tex.tbp0, effTbw, sampleU, sampleV);

        // ===== PLAN 12.2168: SAME ADDRESS, SAME INSTANT, TWO READS. =====
        // 12.2167 dumped the render target's alpha plane for the first time and found 11.32% of it
        // below 128 (0x00 x18,432, 0x7F x10,790) -- yet the extract reports aMin=128 everywhere.
        // Those two are from DIFFERENT INSTANTS (the dump runs at Present, the extract mid-frame),
        // so rule mCCcxxiv forbids concluding a fetch defect from them. This removes the instant
        // from the comparison entirely: for the extract's own state, re-read the SAME (u,v) through
        // the SAME primitive and compare the alpha byte against what the sampler is about to return.
        // A disagreement here cannot be ordering, cannot be location, and cannot be format -- both
        // reads use identical arguments.
        {
            const bool s_ac = g_tpAlphachk;   // 12.2520 hoisted
            // 12.2168a: SCOPE IT TO THE EXTRACT. `tbp0==5984 && psm==0` also matches the two
            // display copies (3744<-5984, 9728<-5984) and the pyramid's 13504<-5984, so a sub-128
            // population in the pooled figure says nothing about the extract's own fetches. This is
            // the same over-broad scoping that made PS2X_PXREJ_FBP=484 unreadable in 12.2163.
            if (s_ac && tex.tbp0 == 5984u && tex.psm == 0u && ctx.frame.fbp == 484u)
            {
                // ===== PLAN 12.2170: SAME (u,v), TWO READS, ONE WITH THE DUMP'S ARGUMENTS. =====
                // The [rtalpha] PGM shows 4.50% of the render target holds alpha=127, and the
                // extract's own sampling grid over that plane hits it 4.64% of the time -- yet this
                // probe reports 0.00% of 20,000,000. Two possibilities remain and they differ only
                // in WHERE the read lands:
                //   the fetch is defective   -> a second read at the SAME (u,v) with the dump's
                //                               arguments returns 127 where the sampler returned >=128
                //   the (u,v) never lands there -> both reads agree, and the extract's coordinate
                //                               mapping systematically avoids the 127 runs
                // Reading twice at one address removes every remaining confound: same instant, same
                // memory, same format, same width.
                static std::atomic<unsigned long long> s_n{0ull}, s_lo{0ull}, s_diff{0ull};
                static std::atomic<unsigned long long> s_refLo{0ull};
                const unsigned aRaw = (unsigned)((out >> 24) & 0xFFu);
                const uint32_t ref = ReadVramUnlocked(0u /*PSMCT32*/, 5984u, 9u, sampleU, sampleV);
                const unsigned aRef = (unsigned)((ref >> 24) & 0xFFu);
                // 12.2171: report on THIS caller's ticket. The old code did fetch_add then a
                // separate load, so `k` was not the caller's own index and the modulo test could fire
                // zero times under a threaded rasteriser -- which is why the headline figure never
                // reached a preserved log.
                const unsigned long long myTicket = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                if (aRaw < 128u) s_lo.fetch_add(1ull, std::memory_order_relaxed);
                if (aRef < 128u) s_refLo.fetch_add(1ull, std::memory_order_relaxed);
                if (aRaw != aRef) s_diff.fetch_add(1ull, std::memory_order_relaxed);
                const unsigned long long k = myTicket;
                if ((k % 2000000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "[alphachk] extract fetches=%llu | sampler alpha<128: %llu (%.3f%%)"
                        " | reference read at SAME (u,v) alpha<128: %llu (%.3f%%)"
                        " | the two reads DISAGREE on %llu (%.3f%%)%c",
                        k, s_lo.load(std::memory_order_relaxed),
                        100.0 * (double)s_lo.load(std::memory_order_relaxed) / (double)k,
                        s_refLo.load(std::memory_order_relaxed),
                        100.0 * (double)s_refLo.load(std::memory_order_relaxed) / (double)k,
                        s_diff.load(std::memory_order_relaxed),
                        100.0 * (double)s_diff.load(std::memory_order_relaxed) / (double)k, 10);
                    std::fflush(stderr);
                }
            }
        }

        // Ãƒâ€šÃ‚Â§12.1170: IS THE COMPOSITE SAMPLING REAL PIXELS?
        //
        // The game renders the scene into fbp=187 and then draws it in strips of 32 pixels into the
        // display buffer with TEX0.TBP0 = 5984, and 5984 x 256 == 187 x 8192 -- i.e. it TEXTURES
        // FROM THE RENDER TARGET. The whole pipeline exists; the screen is still black. Static
        // reading has confirmed there is no texture cache and that FBP is correctly converted
        // pages->blocks (framePageBaseToBlock) while TBP0 is already blocks, so the addressing
        // SHOULD agree. Rather than reason further, count what the sampler actually returns from
        // that base: if the texels are overwhelmingly zero while 20k draws went into fbp=187, the
        // composite is reading somewhere the drawing did not land.
        {
            const bool s_ts = g_tpTexsample;   // 12.2520 hoisted
            if (s_ts)
            {
                // ÃƒÂ¢Ã…Â¡Ã‚Â  COUNTERS KEYED BY TBP0. The first version used ONE global pair of counters but
                // printed the CURRENT sample's tbp0 alongside them, which invites reading the label
                // as the scope of the count -- the 71% figure it produced mixed the render target
                // with every other texture and meant nothing (Ãƒâ€šÃ‚Â§12.1171). Per-source counters are the
                // only way to say "the RENDER TARGET reads black" as opposed to "textures in general
                // contain black pixels", which is unremarkable.
                // Ãƒâ€šÃ‚Â§12.1174: RECORD TBW TOO. The upload writes dbp=14560 with dbw=4 and the sampler
                // reads tbp0=14560 with a tbw that has never been compared against it. GS addressing
                // is a function of (bp, bw, x, y), so a differing bw makes reader and writer address
                // different pixels of the same page -- which reads exactly as zeros.
                // 12.1829: mag = texels with G==0 and R,B>0. 12.1828 showed 61.1% of texels reaching
                // the combine are magenta and that the combine passes them through unchanged,
                // so the question is WHICH texture supplies them -- a real one, or the render
                // target 5984 sampling its own output back (feedback).
                struct TexStat { uint32_t tbp0; uint32_t tbw; uint32_t psm; uint64_t n; uint64_t zero; uint64_t mag; };
                // ===== PLAN 12.2136: THE TEXTURE CENSUS DROPPED 65.4% OF ITS INPUT SILENTLY. =====
                // 24 slots, linear scan, and `slot` simply stays null when the table is full -- no
                // overflow counter, no reset. The last census summed n=789,197,399 against
                // s_total=2,280,000,000, so 1,490,802,601 samples (65.4%) were never counted. Every
                // "only X reads black" / "Y never appears" conclusion drawn from it was therefore
                // unsound: absence of a row proved nothing, and presence was a race between keys.
                static TexStat s_stats[192] = {};
                static std::mutex s_mtx;
                static uint64_t s_total = 0ull;
                static uint64_t s_texOver = 0ull;
                std::lock_guard<std::mutex> lk(s_mtx);
                TexStat *slot = nullptr;
                // Ã¢Å¡Â  KEYED BY THE FULL TUPLE (tbp0,tbw,psm), NOT tbp0 ALONE. The previous version
                // stored tbw/psm only when the slot was CREATED, so those columns were first-seen
                // values and a page sampled with several widths reported just one. Ã‚Â§12.1178's
                // "11968 is written dbw=4 and read tbw=2" rests entirely on that column, so it
                // cannot be asserted until each (bp,bw,psm) combination is counted separately.
                for (auto &st : s_stats)
                {
                    if (st.n != 0ull && st.tbp0 == tex.tbp0 && st.tbw == tex.tbw && st.psm == tex.psm)
                    { slot = &st; break; }
                    if (st.n == 0ull) { st.tbp0 = tex.tbp0; st.tbw = tex.tbw; st.psm = tex.psm; slot = &st; break; }
                }
                if (slot == nullptr) ++s_texOver;
                if (slot != nullptr)
                {
                    ++slot->n;
                    if ((out & 0x00FFFFFFu) == 0u) ++slot->zero;
                    {
                        const uint32_t mr = out & 0xFFu, mg = (out >> 8) & 0xFFu,
                                       mb = (out >> 16) & 0xFFu;
                        if (mg == 0u && mr > 0u && mb > 0u) ++slot->mag;
                    }
                }

                // Ã‚Â§12.1189: PER-PIXEL COMPARISON AT THE POINT THE 100% FIGURE IS MEASURED.
                //
                // Page-level coverage came back identical (0..15 both sides) and so cannot decide
                // anything: a PSMCT32 page is 64x32 = 2,048 pixels, and the width divergence
                // relocates reads WITHIN a page. Do it per pixel instead, here in the sampler:
                // fetch the SAME (u,v) through the writer's width (dbw=4 for this page) and compare
                // with what the sampler actually got through tbw. This answers the open question
                // directly -- "why is the fetch zero when the pages were written non-zero" --
                // because it reports, for the very fetches counted as zero, whether the data exists
                // at the writer's address for those coordinates.
                // Ã‚Â§12.1193: WHICH m_vram IS THE SAMPLER READING?
                //
                // Every page-specific hypothesis is now dead by measurement, and the result is
                // uniform: 100.0% black on every texture, every format, cleared or not, uploaded or
                // not. A defect that uniform is structural. Present() does
                //     SnapshotVram(snapshot); snapshotBackend.Initialize(snapshot.data(), ...)
                // so there is a SECOND backend instance with its OWN m_vram. Every "write verifies"
                // result came from the uploading instance; every "reads zero" result comes from
                // whichever instance runs the draws. If they are different buffers, all twenty
                // sections reconcile at once. One-line identity check, positive, no statistics.
                {
                    const bool s_id = g_tpVramid;   // 12.2520 hoisted
                    if (s_id)
                    {
                        static std::atomic<uint32_t> s_k{0u};
                        if (s_k.fetch_add(1u, std::memory_order_relaxed) < 3u)
                            std::fprintf(stderr, "\n[vramid] SAMPLER  this=%p m_vram=%p tbp0=%u\n",
                                         (const void *)this, (const void *)m_vram, tex.tbp0);
                    }
                }

                // Ã‚Â§12.1194: ORDERING -- DOES ANY FETCH OF A PAGE HAPPEN **AFTER** ITS FIRST UPLOAD?
                //
                // Every census so far is order-blind: it aggregates over the run and cannot tell
                // "the page was never filled" from "every counted fetch preceded the fill". Uploader
                // and sampler share one buffer (Ã‚Â§12.1194) and writes verify, so ordering is the last
                // cheap structural explanation for a flat 100.0% black. Both sites stamp a SHARED
                // monotonic sequence; per page record first-upload-seq and first/last fetch-seq,
                // plus how many fetches fall after the first upload.
                {
                    const bool s_ord = g_tpOrder;   // 12.2520 hoisted
                    if (s_ord)
                    {
                        const uint64_t seq = GSInternal::g_gsSeq.fetch_add(1ull, std::memory_order_relaxed);
                        GSInternal::PageOrder &po = GSInternal::orderSlot(tex.tbp0);
                        if (po.firstFetch == 0ull) po.firstFetch = seq;
                        po.lastFetch = seq;
                        if (po.firstUpload != 0ull && seq > po.firstUpload) ++po.fetchesAfterUpload;
                        ++po.fetches;
                        static std::atomic<uint64_t> s_rep{0ull};
                        if ((s_rep.fetch_add(1ull, std::memory_order_relaxed) % 20000000ull) == 0ull)
                            GSInternal::dumpPageOrder();
                    }
                }
                if (tex.tbp0 == 11968u)
                {
                    static std::atomic<uint64_t> s_n{0ull}, s_zeroBoth{0ull}, s_zeroOnlyTbw{0ull};
                    const uint32_t viaWriter = ReadVramUnlocked(tex.psm, tex.tbp0, 4u, sampleU, sampleV);
                    const bool zTbw = (out & 0x00FFFFFFu) == 0u;
                    const bool zDbw = (viaWriter & 0x00FFFFFFu) == 0u;
                    const uint64_t n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                    if (zTbw && zDbw) s_zeroBoth.fetch_add(1ull, std::memory_order_relaxed);
                    else if (zTbw && !zDbw) s_zeroOnlyTbw.fetch_add(1ull, std::memory_order_relaxed);
                    // Ã¢Å¡Â  PER-WINDOW, NOT CUMULATIVE. A lifetime total cannot distinguish "never
                    // populated" from "populated late" -- it is dominated by the unpopulated
                    // warm-up and reads as a steady 100% (Ã‚Â§12.1190, which cost ~15 sections).
                    // Counters reset each window so the TIME COURSE is visible and an asymptote
                    // can actually be observed.
                    if ((n % 10000000ull) == 0ull)
                    {
                        const uint64_t zb = s_zeroBoth.exchange(0ull, std::memory_order_relaxed);
                        const uint64_t zt = s_zeroOnlyTbw.exchange(0ull, std::memory_order_relaxed);
                        std::fprintf(stderr,
                                     "\n[pixwin] 11968 window#%llu (10M fetches) | zero via BOTH=%llu (%.1f%%) | "
                                     "zero via tbw=%u only=%llu (%.1f%%)\n",
                                     (unsigned long long)(n / 10000000ull),
                                     (unsigned long long)zb, 100.0 * (double)zb / 10000000.0,
                                     tex.tbw,
                                     (unsigned long long)zt, 100.0 * (double)zt / 10000000.0);
                    }
                }

                // Ã‚Â§12.1188: PAGE COVERAGE -- SAMPLER SIDE (same arithmetic as the writer probe).
                // If the pages the sampler reads are DISJOINT from the pages the uploads wrote,
                // the width divergence is a complete explanation for 100.0% black. If they OVERLAP,
                // it is real but secondary and something else empties them.
                if (tex.tbp0 == 11968u)
                {
                    static std::atomic<uint32_t> s_rpages[64] = {};
                    const uint32_t pg = (tex.tbp0 / 32u) + ((uint32_t)sampleV / 32u) * ((tex.tbw * 64u) / 64u)
                                      + ((uint32_t)sampleU / 64u);
                    const uint32_t basePg = 11968u / 32u;
                    if (pg >= basePg && (pg - basePg) < 64u)
                        s_rpages[pg - basePg].fetch_or(1u, std::memory_order_relaxed);
                    static std::atomic<uint32_t> s_rrep{0u};
                    if ((s_rrep.fetch_add(1u, std::memory_order_relaxed) % 5000000u) == 0u)
                    {
                        std::fprintf(stderr, "\n[rpages] 11968 sampled page offsets:");
                        for (uint32_t i = 0u; i < 64u; ++i)
                            if (s_rpages[i].load(std::memory_order_relaxed))
                                std::fprintf(stderr, " %u", i);
                        std::fprintf(stderr, "\n");
                    }
                }

                // Ã‚Â§12.1181: WHERE IN THE TEXTURE IS THE SAMPLER LOOKING?
                //
                // Every write verifies, every read uses the same wrappers on the same VRAM, and
                // still the fetch returns 0. The remaining way both can be true: the sampler reads
                // COORDINATES THE UPLOAD NEVER COVERED. Uploads arrive as 256x64 / 128x128 tiles
                // while TEX0 declares sizes like 1024x1024, so a U/V outside the populated tile
                // lands on untouched VRAM -- which is exactly zero, and which no write-side probe
                // could ever detect. Track the U/V RANGE actually sampled per texture, so it can be
                // compared against the region the uploads populated (Ã‚Â§12.1176's tally).
                // Ã¢Â­Â This also links the two open threads: VU1 emits the GIF packets that carry
                // these UVs, and VU1 is known to abort on malformed tags (Ã‚Â§12.1148).
                {
                    static std::mutex s_uvMtx;
                    struct UvStat { uint32_t tbp0; int umin, umax, vmin, vmax; uint64_t n; };
                    static UvStat s_uv[16] = {};
                    static uint32_t s_uvN = 0u;
                    static uint64_t s_uvTot = 0ull;
                    std::lock_guard<std::mutex> ul(s_uvMtx);
                    UvStat *u = nullptr;
                    for (uint32_t i = 0u; i < s_uvN; ++i)
                        if (s_uv[i].tbp0 == tex.tbp0) { u = &s_uv[i]; break; }
                    if (u == nullptr && s_uvN < 16u)
                    {
                        u = &s_uv[s_uvN++];
                        u->tbp0 = tex.tbp0;
                        u->umin = u->vmin = 1 << 30;
                        u->umax = u->vmax = -(1 << 30);
                    }
                    if (u != nullptr)
                    {
                        ++u->n;
                        if (sampleU < u->umin) u->umin = sampleU;
                        if (sampleU > u->umax) u->umax = sampleU;
                        if (sampleV < u->vmin) u->vmin = sampleV;
                        if (sampleV > u->vmax) u->vmax = sampleV;
                    }
                    if ((++s_uvTot % 20000000ull) == 0ull)
                    {
                        std::fprintf(stderr, "\n[uvrange] --- sampled U/V extents per texture ---\n");
                        for (uint32_t i = 0u; i < s_uvN; ++i)
                            std::fprintf(stderr,
                                         "    tbp0=%-6u u=[%d..%d] v=[%d..%d] samples=%llu%s\n",
                                         s_uv[i].tbp0, s_uv[i].umin, s_uv[i].umax,
                                         s_uv[i].vmin, s_uv[i].vmax,
                                         (unsigned long long)s_uv[i].n,
                                         (s_uv[i].tbp0 == 5984u) ? "  <== render target" : "");
                    }
                }
                if ((++s_total % 20000000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[texsample] --- per-TBP0 census (total %llu samples, overflow %llu) ---\n",
                                 (unsigned long long)s_total, (unsigned long long)s_texOver);
                    for (const auto &st : s_stats)
                    {
                        if (st.n == 0ull) continue;
                        std::fprintf(stderr,
                                     "    tbp0=%-6u tbw=%-3u psm=%-3u n=%-12llu zeroRGB=%-12llu (%5.1f%%)"
                                     "  MAGENTA=%-12llu (%5.1f%%)%s\n",
                                     st.tbp0, st.tbw, st.psm,
                                     (unsigned long long)st.n, (unsigned long long)st.zero,
                                     100.0 * (double)st.zero / (double)st.n,
                                     (unsigned long long)st.mag, 100.0 * (double)st.mag / (double)st.n,
                                     (st.tbp0 == 5984u) ? "   <== THE RENDER TARGET (fbp=187)" : "");
                    }
                    // 12.2136: reset per window. Cumulative rows made a boot transient look like a
                    // steady state -- the trap [rastdump] fixed at 12.1618 and this table never did.
                    for (auto &st : s_stats) st = TexStat{};
                    s_texOver = 0ull;
                }
            }
        }

        GSInternal::NoteOrderRead(tex.tbp0, out & 0x00FFFFFFu); // Ã‚Â§12.1380
        GSInternal::NoteTexBin(tex.tbp0, out & 0x00FFFFFFu);    // Ã‚Â§12.1383
        // S12.1587: IS THE TEXTURE IMAGE ITSELF UNIFORM? A triangle walks 200+ texels and only 2
        // distinct palette indices come back (cbp=15416, 342M lookups), so either the texel data
        // in GS memory is near-uniform or the read collapses it. `out` here is the RAW INDEX for
        // T8/T4, before the CLUT. Histogram it per tbp0. The existing NoteTexBin census records the
        // same thing but its report never fires -- third table in this project populated and never
        // printed (rule mLxxxiv).
        {
            const bool s_ib = g_tpIdxbins;   // 12.2520 hoisted
            if (s_ib && (tex.psm == GS_PSM_T8 || tex.psm == GS_PSM_T8H ||
                         tex.psm == GS_PSM_T4 || tex.psm == GS_PSM_T4HL || tex.psm == GS_PSM_T4HH))
            {
                // S12.1589: added tbw (ps2_gs_memory.h:402 computes pagesPerRow = bw>>1, which is
                // ZERO at bw=1 and folds every page row onto row 0 -- a genuine flattening bug for
                // narrow PSMT8/PSMT4 textures) and an OVERFLOW counter: the first version had a
                // 16-entry table with no overflow, printed exactly 16 full rows, and its rows summed
                // to 9.88% less than its own header (rule mLxi -- ninth instance).
                struct IB { uint32_t tbp0, psm, tbw; unsigned long long n; uint64_t seen[4]; };
                static IB s_ib_t[48] = {};
                static unsigned long long s_ibOverflow = 0ull;
                static uint32_t s_ibn = 0u;
                static unsigned long long s_ibTot = 0ull;
                IB *e2 = nullptr;
                for (uint32_t q = 0u; q < s_ibn; ++q)
                    if (s_ib_t[q].tbp0 == tex.tbp0 && s_ib_t[q].psm == tex.psm &&
                        s_ib_t[q].tbw == tex.tbw) { e2 = &s_ib_t[q]; break; }
                if (e2 == nullptr && s_ibn < 48u)
                { s_ib_t[s_ibn].tbp0 = tex.tbp0; s_ib_t[s_ibn].psm = tex.psm;
                  s_ib_t[s_ibn].tbw = tex.tbw; e2 = &s_ib_t[s_ibn++]; }
                else if (e2 == nullptr) ++s_ibOverflow;
                if (e2 != nullptr)
                {
                    ++e2->n;
                    const uint32_t idx = out & 0xFFu;
                    e2->seen[idx >> 6] |= (1ull << (idx & 63u));
                }
                if ((++s_ibTot % 20000000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[idxbins] samples=%llu keys=%u/48 **overflow=%llu**\n",
                                 s_ibTot, s_ibn, s_ibOverflow);
                    for (uint32_t q = 0u; q < s_ibn; ++q)
                    {
                        if (s_ib_t[q].n == 0ull) continue;
                        uint32_t d = 0u;
                        for (uint32_t w = 0u; w < 4u; ++w)
                            for (uint32_t b = 0u; b < 64u; ++b)
                                if ((s_ib_t[q].seen[w] >> b) & 1ull) ++d;
                        std::fprintf(stderr,
                            "[idxbins]   tbp0=%-6u psm=%-3u **tbw=%-3u** samples=%-12llu distinctIndices=%u%s\n",
                            s_ib_t[q].tbp0, s_ib_t[q].psm, s_ib_t[q].tbw, s_ib_t[q].n, d,
                            (s_ib_t[q].tbw <= 1u) ? "   <== **tbw<=1: pagesPerRow folds to 0**" : "");
                    }
                    std::fflush(stderr);
                }
            }
        }

        switch (tex.psm)
        {
        case GS_PSM_CT32:
        case GS_PSM_Z32:
        case GS_PSM_CT24:
        case GS_PSM_Z24:
            return applyTexa(state.texa, tex.psm, out);
        case GS_PSM_CT16:
        case GS_PSM_CT16S:
        case GS_PSM_Z16:
        case GS_PSM_Z16S:
            return applyTexa(state.texa, tex.psm, Rgba5551ToRgba8888(out));
        case GS_PSM_T8:
        case GS_PSM_T8H:
        case GS_PSM_T4:
        case GS_PSM_T4HL:
        case GS_PSM_T4HH:
            return LookupCLUT(state, static_cast<u8>(out), tex.cbp, tex.cpsm, tex.csm, tex.csa, tex.psm);
        }

        return 0xFFFF00FFu;
    };
    auto samplePointWrapped = [&](int sampleU, int sampleV) -> uint32_t
    {
        // 12.2524: coordinates arrive ALREADY WRAPPED. Identical to samplePoint otherwise.
        if (g_tpAnyU) { g_lastU = sampleU; g_lastV = sampleV; }   // 12.2520: 12.2153's
        // u-profile probe, whose line was withdrawn at 12.2200. Two TLS stores per texel.

        // Careful with fixed addresses here: 11968 is only the first block of the game's memory for textures (11968 to 15360). It gives out the first gap that fits, to textures and to the
        // pictures of the glow alike, anew as things come and go. So one address is loaded and drawn in several widths, and it is the glow's only as long as nothing else has taken it.
        // ===== PLAN 12.2158: READ THE BLOOM LEVELS AT THE WIDTH THEY WERE WRITTEN. =====
        // 12.2157 found bright-green spikes at u = 0 and 7 (mod 8) -- the first and last column of
        // every 8-wide PSMCT32 block -- in tbp0=11968 sampled at tbw=4. [uvcensus] shows 11968 is
        // the 128x128 level of the bloom pyramid (11968 <- 13216 with u,v = [2..128]) and the
        // u-profile populates only bins 0..127, so the buffer really is 128 texels wide. Reading a
        // 128-wide surface with tbw=4 (256) gives the reader a row stride twice the writer's, so its
        // block-column arithmetic lands on the wrong words at every block boundary -- exactly the
        // observed period. Corroborated by wwatch.log: 11968 is written by cat=upload at BOTH dbw=4
        // and dbw=2, and by cat=raster at dbw=1. Three strides on one region.
        // Gated, and scoped to the bloom family only: these blocks are legitimately read at tbw=1, 2
        // and 4 by different draws (12.2153), so a blanket override would trade one addressing bug
        // for another.
        uint32_t effTbw = tex.tbw;
        {
            const bool s_bw = g_tpBloomw;   // 12.2520 hoisted
            if (s_bw && tex.tbw == 4u && tex.psm == 0u &&
                (tex.tbp0 == 11968u || tex.tbp0 == 12544u || tex.tbp0 == 12608u ||
                 tex.tbp0 == 12000u || tex.tbp0 == 12032u || tex.tbp0 == 12096u))
                effTbw = 2u;
        }

        u32 out = ReadVramUnlocked(tex.psm, tex.tbp0, effTbw, sampleU, sampleV);

        // ===== PLAN 12.2168: SAME ADDRESS, SAME INSTANT, TWO READS. =====
        // 12.2167 dumped the render target's alpha plane for the first time and found 11.32% of it
        // below 128 (0x00 x18,432, 0x7F x10,790) -- yet the extract reports aMin=128 everywhere.
        // Those two are from DIFFERENT INSTANTS (the dump runs at Present, the extract mid-frame),
        // so rule mCCcxxiv forbids concluding a fetch defect from them. This removes the instant
        // from the comparison entirely: for the extract's own state, re-read the SAME (u,v) through
        // the SAME primitive and compare the alpha byte against what the sampler is about to return.
        // A disagreement here cannot be ordering, cannot be location, and cannot be format -- both
        // reads use identical arguments.
        {
            const bool s_ac = g_tpAlphachk;   // 12.2520 hoisted
            // 12.2168a: SCOPE IT TO THE EXTRACT. `tbp0==5984 && psm==0` also matches the two
            // display copies (3744<-5984, 9728<-5984) and the pyramid's 13504<-5984, so a sub-128
            // population in the pooled figure says nothing about the extract's own fetches. This is
            // the same over-broad scoping that made PS2X_PXREJ_FBP=484 unreadable in 12.2163.
            if (s_ac && tex.tbp0 == 5984u && tex.psm == 0u && ctx.frame.fbp == 484u)
            {
                // ===== PLAN 12.2170: SAME (u,v), TWO READS, ONE WITH THE DUMP'S ARGUMENTS. =====
                // The [rtalpha] PGM shows 4.50% of the render target holds alpha=127, and the
                // extract's own sampling grid over that plane hits it 4.64% of the time -- yet this
                // probe reports 0.00% of 20,000,000. Two possibilities remain and they differ only
                // in WHERE the read lands:
                //   the fetch is defective   -> a second read at the SAME (u,v) with the dump's
                //                               arguments returns 127 where the sampler returned >=128
                //   the (u,v) never lands there -> both reads agree, and the extract's coordinate
                //                               mapping systematically avoids the 127 runs
                // Reading twice at one address removes every remaining confound: same instant, same
                // memory, same format, same width.
                static std::atomic<unsigned long long> s_n{0ull}, s_lo{0ull}, s_diff{0ull};
                static std::atomic<unsigned long long> s_refLo{0ull};
                const unsigned aRaw = (unsigned)((out >> 24) & 0xFFu);
                const uint32_t ref = ReadVramUnlocked(0u /*PSMCT32*/, 5984u, 9u, sampleU, sampleV);
                const unsigned aRef = (unsigned)((ref >> 24) & 0xFFu);
                // 12.2171: report on THIS caller's ticket. The old code did fetch_add then a
                // separate load, so `k` was not the caller's own index and the modulo test could fire
                // zero times under a threaded rasteriser -- which is why the headline figure never
                // reached a preserved log.
                const unsigned long long myTicket = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                if (aRaw < 128u) s_lo.fetch_add(1ull, std::memory_order_relaxed);
                if (aRef < 128u) s_refLo.fetch_add(1ull, std::memory_order_relaxed);
                if (aRaw != aRef) s_diff.fetch_add(1ull, std::memory_order_relaxed);
                const unsigned long long k = myTicket;
                if ((k % 2000000ull) == 0ull)
                {
                    std::fprintf(stderr,
                        "[alphachk] extract fetches=%llu | sampler alpha<128: %llu (%.3f%%)"
                        " | reference read at SAME (u,v) alpha<128: %llu (%.3f%%)"
                        " | the two reads DISAGREE on %llu (%.3f%%)%c",
                        k, s_lo.load(std::memory_order_relaxed),
                        100.0 * (double)s_lo.load(std::memory_order_relaxed) / (double)k,
                        s_refLo.load(std::memory_order_relaxed),
                        100.0 * (double)s_refLo.load(std::memory_order_relaxed) / (double)k,
                        s_diff.load(std::memory_order_relaxed),
                        100.0 * (double)s_diff.load(std::memory_order_relaxed) / (double)k, 10);
                    std::fflush(stderr);
                }
            }
        }

        // Ãƒâ€šÃ‚Â§12.1170: IS THE COMPOSITE SAMPLING REAL PIXELS?
        //
        // The game renders the scene into fbp=187 and then draws it in strips of 32 pixels into the
        // display buffer with TEX0.TBP0 = 5984, and 5984 x 256 == 187 x 8192 -- i.e. it TEXTURES
        // FROM THE RENDER TARGET. The whole pipeline exists; the screen is still black. Static
        // reading has confirmed there is no texture cache and that FBP is correctly converted
        // pages->blocks (framePageBaseToBlock) while TBP0 is already blocks, so the addressing
        // SHOULD agree. Rather than reason further, count what the sampler actually returns from
        // that base: if the texels are overwhelmingly zero while 20k draws went into fbp=187, the
        // composite is reading somewhere the drawing did not land.
        {
            const bool s_ts = g_tpTexsample;   // 12.2520 hoisted
            if (s_ts)
            {
                // ÃƒÂ¢Ã…Â¡Ã‚Â  COUNTERS KEYED BY TBP0. The first version used ONE global pair of counters but
                // printed the CURRENT sample's tbp0 alongside them, which invites reading the label
                // as the scope of the count -- the 71% figure it produced mixed the render target
                // with every other texture and meant nothing (Ãƒâ€šÃ‚Â§12.1171). Per-source counters are the
                // only way to say "the RENDER TARGET reads black" as opposed to "textures in general
                // contain black pixels", which is unremarkable.
                // Ãƒâ€šÃ‚Â§12.1174: RECORD TBW TOO. The upload writes dbp=14560 with dbw=4 and the sampler
                // reads tbp0=14560 with a tbw that has never been compared against it. GS addressing
                // is a function of (bp, bw, x, y), so a differing bw makes reader and writer address
                // different pixels of the same page -- which reads exactly as zeros.
                // 12.1829: mag = texels with G==0 and R,B>0. 12.1828 showed 61.1% of texels reaching
                // the combine are magenta and that the combine passes them through unchanged,
                // so the question is WHICH texture supplies them -- a real one, or the render
                // target 5984 sampling its own output back (feedback).
                struct TexStat { uint32_t tbp0; uint32_t tbw; uint32_t psm; uint64_t n; uint64_t zero; uint64_t mag; };
                // ===== PLAN 12.2136: THE TEXTURE CENSUS DROPPED 65.4% OF ITS INPUT SILENTLY. =====
                // 24 slots, linear scan, and `slot` simply stays null when the table is full -- no
                // overflow counter, no reset. The last census summed n=789,197,399 against
                // s_total=2,280,000,000, so 1,490,802,601 samples (65.4%) were never counted. Every
                // "only X reads black" / "Y never appears" conclusion drawn from it was therefore
                // unsound: absence of a row proved nothing, and presence was a race between keys.
                static TexStat s_stats[192] = {};
                static std::mutex s_mtx;
                static uint64_t s_total = 0ull;
                static uint64_t s_texOver = 0ull;
                std::lock_guard<std::mutex> lk(s_mtx);
                TexStat *slot = nullptr;
                // Ã¢Å¡Â  KEYED BY THE FULL TUPLE (tbp0,tbw,psm), NOT tbp0 ALONE. The previous version
                // stored tbw/psm only when the slot was CREATED, so those columns were first-seen
                // values and a page sampled with several widths reported just one. Ã‚Â§12.1178's
                // "11968 is written dbw=4 and read tbw=2" rests entirely on that column, so it
                // cannot be asserted until each (bp,bw,psm) combination is counted separately.
                for (auto &st : s_stats)
                {
                    if (st.n != 0ull && st.tbp0 == tex.tbp0 && st.tbw == tex.tbw && st.psm == tex.psm)
                    { slot = &st; break; }
                    if (st.n == 0ull) { st.tbp0 = tex.tbp0; st.tbw = tex.tbw; st.psm = tex.psm; slot = &st; break; }
                }
                if (slot == nullptr) ++s_texOver;
                if (slot != nullptr)
                {
                    ++slot->n;
                    if ((out & 0x00FFFFFFu) == 0u) ++slot->zero;
                    {
                        const uint32_t mr = out & 0xFFu, mg = (out >> 8) & 0xFFu,
                                       mb = (out >> 16) & 0xFFu;
                        if (mg == 0u && mr > 0u && mb > 0u) ++slot->mag;
                    }
                }

                // Ã‚Â§12.1189: PER-PIXEL COMPARISON AT THE POINT THE 100% FIGURE IS MEASURED.
                //
                // Page-level coverage came back identical (0..15 both sides) and so cannot decide
                // anything: a PSMCT32 page is 64x32 = 2,048 pixels, and the width divergence
                // relocates reads WITHIN a page. Do it per pixel instead, here in the sampler:
                // fetch the SAME (u,v) through the writer's width (dbw=4 for this page) and compare
                // with what the sampler actually got through tbw. This answers the open question
                // directly -- "why is the fetch zero when the pages were written non-zero" --
                // because it reports, for the very fetches counted as zero, whether the data exists
                // at the writer's address for those coordinates.
                // Ã‚Â§12.1193: WHICH m_vram IS THE SAMPLER READING?
                //
                // Every page-specific hypothesis is now dead by measurement, and the result is
                // uniform: 100.0% black on every texture, every format, cleared or not, uploaded or
                // not. A defect that uniform is structural. Present() does
                //     SnapshotVram(snapshot); snapshotBackend.Initialize(snapshot.data(), ...)
                // so there is a SECOND backend instance with its OWN m_vram. Every "write verifies"
                // result came from the uploading instance; every "reads zero" result comes from
                // whichever instance runs the draws. If they are different buffers, all twenty
                // sections reconcile at once. One-line identity check, positive, no statistics.
                {
                    const bool s_id = g_tpVramid;   // 12.2520 hoisted
                    if (s_id)
                    {
                        static std::atomic<uint32_t> s_k{0u};
                        if (s_k.fetch_add(1u, std::memory_order_relaxed) < 3u)
                            std::fprintf(stderr, "\n[vramid] SAMPLER  this=%p m_vram=%p tbp0=%u\n",
                                         (const void *)this, (const void *)m_vram, tex.tbp0);
                    }
                }

                // Ã‚Â§12.1194: ORDERING -- DOES ANY FETCH OF A PAGE HAPPEN **AFTER** ITS FIRST UPLOAD?
                //
                // Every census so far is order-blind: it aggregates over the run and cannot tell
                // "the page was never filled" from "every counted fetch preceded the fill". Uploader
                // and sampler share one buffer (Ã‚Â§12.1194) and writes verify, so ordering is the last
                // cheap structural explanation for a flat 100.0% black. Both sites stamp a SHARED
                // monotonic sequence; per page record first-upload-seq and first/last fetch-seq,
                // plus how many fetches fall after the first upload.
                {
                    const bool s_ord = g_tpOrder;   // 12.2520 hoisted
                    if (s_ord)
                    {
                        const uint64_t seq = GSInternal::g_gsSeq.fetch_add(1ull, std::memory_order_relaxed);
                        GSInternal::PageOrder &po = GSInternal::orderSlot(tex.tbp0);
                        if (po.firstFetch == 0ull) po.firstFetch = seq;
                        po.lastFetch = seq;
                        if (po.firstUpload != 0ull && seq > po.firstUpload) ++po.fetchesAfterUpload;
                        ++po.fetches;
                        static std::atomic<uint64_t> s_rep{0ull};
                        if ((s_rep.fetch_add(1ull, std::memory_order_relaxed) % 20000000ull) == 0ull)
                            GSInternal::dumpPageOrder();
                    }
                }
                if (tex.tbp0 == 11968u)
                {
                    static std::atomic<uint64_t> s_n{0ull}, s_zeroBoth{0ull}, s_zeroOnlyTbw{0ull};
                    const uint32_t viaWriter = ReadVramUnlocked(tex.psm, tex.tbp0, 4u, sampleU, sampleV);
                    const bool zTbw = (out & 0x00FFFFFFu) == 0u;
                    const bool zDbw = (viaWriter & 0x00FFFFFFu) == 0u;
                    const uint64_t n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                    if (zTbw && zDbw) s_zeroBoth.fetch_add(1ull, std::memory_order_relaxed);
                    else if (zTbw && !zDbw) s_zeroOnlyTbw.fetch_add(1ull, std::memory_order_relaxed);
                    // Ã¢Å¡Â  PER-WINDOW, NOT CUMULATIVE. A lifetime total cannot distinguish "never
                    // populated" from "populated late" -- it is dominated by the unpopulated
                    // warm-up and reads as a steady 100% (Ã‚Â§12.1190, which cost ~15 sections).
                    // Counters reset each window so the TIME COURSE is visible and an asymptote
                    // can actually be observed.
                    if ((n % 10000000ull) == 0ull)
                    {
                        const uint64_t zb = s_zeroBoth.exchange(0ull, std::memory_order_relaxed);
                        const uint64_t zt = s_zeroOnlyTbw.exchange(0ull, std::memory_order_relaxed);
                        std::fprintf(stderr,
                                     "\n[pixwin] 11968 window#%llu (10M fetches) | zero via BOTH=%llu (%.1f%%) | "
                                     "zero via tbw=%u only=%llu (%.1f%%)\n",
                                     (unsigned long long)(n / 10000000ull),
                                     (unsigned long long)zb, 100.0 * (double)zb / 10000000.0,
                                     tex.tbw,
                                     (unsigned long long)zt, 100.0 * (double)zt / 10000000.0);
                    }
                }

                // Ã‚Â§12.1188: PAGE COVERAGE -- SAMPLER SIDE (same arithmetic as the writer probe).
                // If the pages the sampler reads are DISJOINT from the pages the uploads wrote,
                // the width divergence is a complete explanation for 100.0% black. If they OVERLAP,
                // it is real but secondary and something else empties them.
                if (tex.tbp0 == 11968u)
                {
                    static std::atomic<uint32_t> s_rpages[64] = {};
                    const uint32_t pg = (tex.tbp0 / 32u) + ((uint32_t)sampleV / 32u) * ((tex.tbw * 64u) / 64u)
                                      + ((uint32_t)sampleU / 64u);
                    const uint32_t basePg = 11968u / 32u;
                    if (pg >= basePg && (pg - basePg) < 64u)
                        s_rpages[pg - basePg].fetch_or(1u, std::memory_order_relaxed);
                    static std::atomic<uint32_t> s_rrep{0u};
                    if ((s_rrep.fetch_add(1u, std::memory_order_relaxed) % 5000000u) == 0u)
                    {
                        std::fprintf(stderr, "\n[rpages] 11968 sampled page offsets:");
                        for (uint32_t i = 0u; i < 64u; ++i)
                            if (s_rpages[i].load(std::memory_order_relaxed))
                                std::fprintf(stderr, " %u", i);
                        std::fprintf(stderr, "\n");
                    }
                }

                // Ã‚Â§12.1181: WHERE IN THE TEXTURE IS THE SAMPLER LOOKING?
                //
                // Every write verifies, every read uses the same wrappers on the same VRAM, and
                // still the fetch returns 0. The remaining way both can be true: the sampler reads
                // COORDINATES THE UPLOAD NEVER COVERED. Uploads arrive as 256x64 / 128x128 tiles
                // while TEX0 declares sizes like 1024x1024, so a U/V outside the populated tile
                // lands on untouched VRAM -- which is exactly zero, and which no write-side probe
                // could ever detect. Track the U/V RANGE actually sampled per texture, so it can be
                // compared against the region the uploads populated (Ã‚Â§12.1176's tally).
                // Ã¢Â­Â This also links the two open threads: VU1 emits the GIF packets that carry
                // these UVs, and VU1 is known to abort on malformed tags (Ã‚Â§12.1148).
                {
                    static std::mutex s_uvMtx;
                    struct UvStat { uint32_t tbp0; int umin, umax, vmin, vmax; uint64_t n; };
                    static UvStat s_uv[16] = {};
                    static uint32_t s_uvN = 0u;
                    static uint64_t s_uvTot = 0ull;
                    std::lock_guard<std::mutex> ul(s_uvMtx);
                    UvStat *u = nullptr;
                    for (uint32_t i = 0u; i < s_uvN; ++i)
                        if (s_uv[i].tbp0 == tex.tbp0) { u = &s_uv[i]; break; }
                    if (u == nullptr && s_uvN < 16u)
                    {
                        u = &s_uv[s_uvN++];
                        u->tbp0 = tex.tbp0;
                        u->umin = u->vmin = 1 << 30;
                        u->umax = u->vmax = -(1 << 30);
                    }
                    if (u != nullptr)
                    {
                        ++u->n;
                        if (sampleU < u->umin) u->umin = sampleU;
                        if (sampleU > u->umax) u->umax = sampleU;
                        if (sampleV < u->vmin) u->vmin = sampleV;
                        if (sampleV > u->vmax) u->vmax = sampleV;
                    }
                    if ((++s_uvTot % 20000000ull) == 0ull)
                    {
                        std::fprintf(stderr, "\n[uvrange] --- sampled U/V extents per texture ---\n");
                        for (uint32_t i = 0u; i < s_uvN; ++i)
                            std::fprintf(stderr,
                                         "    tbp0=%-6u u=[%d..%d] v=[%d..%d] samples=%llu%s\n",
                                         s_uv[i].tbp0, s_uv[i].umin, s_uv[i].umax,
                                         s_uv[i].vmin, s_uv[i].vmax,
                                         (unsigned long long)s_uv[i].n,
                                         (s_uv[i].tbp0 == 5984u) ? "  <== render target" : "");
                    }
                }
                if ((++s_total % 20000000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[texsample] --- per-TBP0 census (total %llu samples, overflow %llu) ---\n",
                                 (unsigned long long)s_total, (unsigned long long)s_texOver);
                    for (const auto &st : s_stats)
                    {
                        if (st.n == 0ull) continue;
                        std::fprintf(stderr,
                                     "    tbp0=%-6u tbw=%-3u psm=%-3u n=%-12llu zeroRGB=%-12llu (%5.1f%%)"
                                     "  MAGENTA=%-12llu (%5.1f%%)%s\n",
                                     st.tbp0, st.tbw, st.psm,
                                     (unsigned long long)st.n, (unsigned long long)st.zero,
                                     100.0 * (double)st.zero / (double)st.n,
                                     (unsigned long long)st.mag, 100.0 * (double)st.mag / (double)st.n,
                                     (st.tbp0 == 5984u) ? "   <== THE RENDER TARGET (fbp=187)" : "");
                    }
                    // 12.2136: reset per window. Cumulative rows made a boot transient look like a
                    // steady state -- the trap [rastdump] fixed at 12.1618 and this table never did.
                    for (auto &st : s_stats) st = TexStat{};
                    s_texOver = 0ull;
                }
            }
        }

        GSInternal::NoteOrderRead(tex.tbp0, out & 0x00FFFFFFu); // Ã‚Â§12.1380
        GSInternal::NoteTexBin(tex.tbp0, out & 0x00FFFFFFu);    // Ã‚Â§12.1383
        // S12.1587: IS THE TEXTURE IMAGE ITSELF UNIFORM? A triangle walks 200+ texels and only 2
        // distinct palette indices come back (cbp=15416, 342M lookups), so either the texel data
        // in GS memory is near-uniform or the read collapses it. `out` here is the RAW INDEX for
        // T8/T4, before the CLUT. Histogram it per tbp0. The existing NoteTexBin census records the
        // same thing but its report never fires -- third table in this project populated and never
        // printed (rule mLxxxiv).
        {
            const bool s_ib = g_tpIdxbins;   // 12.2520 hoisted
            if (s_ib && (tex.psm == GS_PSM_T8 || tex.psm == GS_PSM_T8H ||
                         tex.psm == GS_PSM_T4 || tex.psm == GS_PSM_T4HL || tex.psm == GS_PSM_T4HH))
            {
                // S12.1589: added tbw (ps2_gs_memory.h:402 computes pagesPerRow = bw>>1, which is
                // ZERO at bw=1 and folds every page row onto row 0 -- a genuine flattening bug for
                // narrow PSMT8/PSMT4 textures) and an OVERFLOW counter: the first version had a
                // 16-entry table with no overflow, printed exactly 16 full rows, and its rows summed
                // to 9.88% less than its own header (rule mLxi -- ninth instance).
                struct IB { uint32_t tbp0, psm, tbw; unsigned long long n; uint64_t seen[4]; };
                static IB s_ib_t[48] = {};
                static unsigned long long s_ibOverflow = 0ull;
                static uint32_t s_ibn = 0u;
                static unsigned long long s_ibTot = 0ull;
                IB *e2 = nullptr;
                for (uint32_t q = 0u; q < s_ibn; ++q)
                    if (s_ib_t[q].tbp0 == tex.tbp0 && s_ib_t[q].psm == tex.psm &&
                        s_ib_t[q].tbw == tex.tbw) { e2 = &s_ib_t[q]; break; }
                if (e2 == nullptr && s_ibn < 48u)
                { s_ib_t[s_ibn].tbp0 = tex.tbp0; s_ib_t[s_ibn].psm = tex.psm;
                  s_ib_t[s_ibn].tbw = tex.tbw; e2 = &s_ib_t[s_ibn++]; }
                else if (e2 == nullptr) ++s_ibOverflow;
                if (e2 != nullptr)
                {
                    ++e2->n;
                    const uint32_t idx = out & 0xFFu;
                    e2->seen[idx >> 6] |= (1ull << (idx & 63u));
                }
                if ((++s_ibTot % 20000000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[idxbins] samples=%llu keys=%u/48 **overflow=%llu**\n",
                                 s_ibTot, s_ibn, s_ibOverflow);
                    for (uint32_t q = 0u; q < s_ibn; ++q)
                    {
                        if (s_ib_t[q].n == 0ull) continue;
                        uint32_t d = 0u;
                        for (uint32_t w = 0u; w < 4u; ++w)
                            for (uint32_t b = 0u; b < 64u; ++b)
                                if ((s_ib_t[q].seen[w] >> b) & 1ull) ++d;
                        std::fprintf(stderr,
                            "[idxbins]   tbp0=%-6u psm=%-3u **tbw=%-3u** samples=%-12llu distinctIndices=%u%s\n",
                            s_ib_t[q].tbp0, s_ib_t[q].psm, s_ib_t[q].tbw, s_ib_t[q].n, d,
                            (s_ib_t[q].tbw <= 1u) ? "   <== **tbw<=1: pagesPerRow folds to 0**" : "");
                    }
                    std::fflush(stderr);
                }
            }
        }

        switch (tex.psm)
        {
        case GS_PSM_CT32:
        case GS_PSM_Z32:
        case GS_PSM_CT24:
        case GS_PSM_Z24:
            return applyTexa(state.texa, tex.psm, out);
        case GS_PSM_CT16:
        case GS_PSM_CT16S:
        case GS_PSM_Z16:
        case GS_PSM_Z16S:
            return applyTexa(state.texa, tex.psm, Rgba5551ToRgba8888(out));
        case GS_PSM_T8:
        case GS_PSM_T8H:
        case GS_PSM_T4:
        case GS_PSM_T4HL:
        case GS_PSM_T4HH:
            return LookupCLUT(state, static_cast<u8>(out), tex.cbp, tex.cpsm, tex.csm, tex.csa, tex.psm);
        }

        return 0xFFFF00FFu;
    };

    // S12.1989: PS2X_NOFILTER forces point sampling so the bilinear path can be A/B'd.
    // The rendered field shows evenly spaced full-height bright-green vertical bars on a
    // ~81 px pitch (640/81 = 7.9 = 8 repeats), i.e. one bar per texture tile seam. All four
    // bilinear taps DO go through samplePoint(), which wraps internally at :3299, so the
    // naive "neighbour tap is unwrapped" bug is already ruled out -- but that only shows the
    // taps are wrapped, not that they are wrapped at the right coordinate. Point sampling
    // touches exactly one texel and cannot straddle a seam, so:
    //     bars vanish   => the seam is created by the 2x2 filter footprint
    //     bars persist  => filtering is innocent; the wrap point or the UVs are wrong
    // ===== PLAN 12.2304: A WHOLE-RENDERER TEXTURE STUB =====
    // The ladder had no way to remove texture fetching from BOTH draw paths. PS2X_TEXSTUB is inside
    // DrawSprite (gatescope.py: "SPRITES ONLY"), which is why 12.2301 reached for it and produced an
    // incomparable column that 12.2302 had to withdraw. This sits in SampleTexture, alongside
    // PS2X_NOFILTER, so the two ARE comparable: NOFILTER removes 3 of 4 taps, TEXSTUB_ALL removes
    // all 4. Their difference is then a real measurement of the last tap.
    static const bool s_texStubAll = [] {
        const char *e = std::getenv("PS2X_TEXSTUB_ALL");
        return e != nullptr && e[0] != '0';
    }();
    if (s_texStubAll)
    {
        return 0xFF808080u;   // the same neutral grey PS2X_TEXSTUB returns
    }

    // ===== PLAN 12.2340: THE SAMPLER CONFIGURATION THE GLSL MUST COVER =====
    // Per PIXEL (not per tap -- 12.2339 established LookupCLUT is called 4x under bilinear, so the
    // CLUT census counts taps). This is the denominator the tap counts should be read against, and
    // it says which branches of wrapTextureCoordinate and which tfx/tcc combinations are live.
    // Same discipline as 12.2336, with 12.2338's fixes baked in: everything inside the gate, and
    // EXPONENTIAL BACKOFF so the last report always covers the whole run rather than an early
    // window. 12.2336 capped its reports at 32M calls, read that as the total, and retracted a
    // correct spec on the strength of it.
    {
        static const bool s_sc = []() {
            const char *e = std::getenv("PS2X_SAMPCFG");
            return e != nullptr && e[0] != '0';
        }();
        if (s_sc)
        {
            enum { kSlots = 96 };
            static std::atomic<uint64_t> s_k[kSlots];
            static std::atomic<uint64_t> s_c[kSlots];
            static std::atomic<uint64_t> s_n{0ull}, s_ov{0ull}, s_next{2000000ull};
            const uint64_t key = 1ull
                | (static_cast<uint64_t>(wrapU & 3u) << 8)
                | (static_cast<uint64_t>(wrapV & 3u) << 12)
                | (static_cast<uint64_t>(state.linearFilter ? 1u : 0u) << 16)
                | (static_cast<uint64_t>(tex.psm & 0x3Fu) << 20)
                | (static_cast<uint64_t>(tex.tfx & 3u) << 28)
                | (static_cast<uint64_t>(tex.tcc & 1u) << 32)
                | (static_cast<uint64_t>(state.texMmag & 1u) << 36)   // 12.2342: RAW TEX1 fields
                | (static_cast<uint64_t>(state.texMmin & 7u) << 40);
            bool placed = false;
            for (int i = 0; i < kSlots && !placed; ++i)
            {
                uint64_t k = s_k[i].load(std::memory_order_relaxed);
                if (k == 0ull)
                {
                    uint64_t expect = 0ull;
                    if (s_k[i].compare_exchange_strong(expect, key, std::memory_order_relaxed)) k = key;
                    else k = expect;
                }
                if (k == key) { s_c[i].fetch_add(1ull, std::memory_order_relaxed); placed = true; }
            }
            if (!placed) s_ov.fetch_add(1ull, std::memory_order_relaxed);
            const uint64_t n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            // 12.2342: REPORT ON PRESENT BOUNDARIES. Exponential backoff alone leaves up to 50%
            // of calls after the final report -- measured at 32% of wall clock in 12.2339's run,
            // and the unmeasured tail is the HEAVIER half. runlog.ps1 kills the process, so a
            // teardown reporter never runs (12.2338a). Presents advance at a bounded rate, so
            // keying the report on them guarantees a late report regardless of call volume.
            static std::atomic<uint32_t> s_lastPresent{0u};
            const uint32_t pres = (uint32_t)GSInternal::g_presentTick.load(std::memory_order_relaxed);
            uint32_t lp = s_lastPresent.load(std::memory_order_relaxed);
            const bool byPresent = (pres >= lp + 50u)
                && s_lastPresent.compare_exchange_strong(lp, pres, std::memory_order_relaxed);
            uint64_t nx = s_next.load(std::memory_order_relaxed);
            const bool byCount = (n >= nx)
                && s_next.compare_exchange_strong(nx, nx * 2ull, std::memory_order_relaxed);
            if (byPresent || byCount)
            {
                std::fprintf(stderr, "%c[sampcfg] texels=%llu present=%u overflow=%llu%c",
                             10, (unsigned long long)n, pres,
                             (unsigned long long)s_ov.load(std::memory_order_relaxed), 10);
                for (int i = 0; i < kSlots; ++i)
                {
                    const uint64_t k = s_k[i].load(std::memory_order_relaxed);
                    const uint64_t c = s_c[i].load(std::memory_order_relaxed);
                    if (k == 0ull || c == 0ull) continue;
                    static const char *kWrap[4] = { "REPEAT", "CLAMP", "RGN_CLAMP", "RGN_REPEAT" };
                    std::fprintf(stderr,
                        "[sampcfg]   wms=%-10s wmt=%-10s lin=%u MMAG=%u MMIN=%u psm=%2u tfx=%u"
                        " tcc=%u : %llu (%.1f%%)%c",
                        kWrap[(k >> 8) & 3u], kWrap[(k >> 12) & 3u], (unsigned)((k >> 16) & 1u),
                        (unsigned)((k >> 36) & 1u), (unsigned)((k >> 40) & 7u),
                        (unsigned)((k >> 20) & 0x3Fu), (unsigned)((k >> 28) & 3u),
                        (unsigned)((k >> 32) & 1u),
                        (unsigned long long)c, 100.0 * (double)c / (double)n, 10);
                }
                std::fflush(stderr);
            }
        }
    }

    static const bool s_noFilter = [] {
        const char *e = std::getenv("PS2X_NOFILTER");
        return e != nullptr && e[0] != '0';
    }();
    if (!state.linearFilter || s_noFilter)
    {
        return samplePoint(static_cast<int>(texUf), static_cast<int>(texVf));
    }

    const float sampleU = texUf - 0.5f;
    const float sampleV = texVf - 0.5f;
    const int u0 = static_cast<int>(std::floor(sampleU));
    const int v0 = static_cast<int>(std::floor(sampleV));
    const int u1 = u0 + 1;
    const int v1 = v0 + 1;
    const float fx = sampleU - static_cast<float>(u0);
    const float fy = sampleV - static_cast<float>(v0);

    // ===== PLAN 12.2524: WRAP FOUR COORDINATES, NOT EIGHT =====
    // The four bilinear taps call samplePoint, which wraps BOTH axes on entry -- so u0 is wrapped
    // twice, u1 twice, v0 twice and v1 twice: eight wrapTextureCoordinate calls for four distinct
    // values, per pixel, in the function 12.2519 measured at ~45% of game-thread time. wrapping is
    // a pure function of (coord, size, mode, min, max), so hoisting it is a common-subexpression
    // elimination and cannot change a texel.
    const int wu0 = wrapTextureCoordinate(u0, texW, wrapU, minU, maxU);
    const int wu1 = wrapTextureCoordinate(u1, texW, wrapU, minU, maxU);
    const int wv0 = wrapTextureCoordinate(v0, texH, wrapV, minV, maxV);
    const int wv1 = wrapTextureCoordinate(v1, texH, wrapV, minV, maxV);
    // ===== PLAN 12.2525: DO THE FOUR TAPS SHARE A PAGE? =====
    // 12.2524 showed the sampler's ~45% is not coordinate arithmetic, leaving the four swizzled
    // VRAM reads and their address computation. Whether hoisting the address math across the quad
    // can pay depends entirely on how often the taps land in one page -- PageId is
    // (y/pageH)*bw + (x/pageW), so adjacent texels usually agree and occasionally straddle. Counting
    // it before building anything, per 12.2209's rule: measure the subsystem before optimising it.
    {
        if (g_tpQuad)   // 12.2529: hoisted to file scope
        {
            static std::atomic<unsigned long long> s_n{0ull}, s_same{0ull}, s_sameRow{0ull},
                                                   s_sameBlk{0ull};
            const bool sameU = ((wu0 >> 6) == (wu1 >> 6));      // same 64-wide page column
            const bool sameV = ((wv0 >> 5) == (wv1 >> 5));      // same 32-tall page row (CT32)
            const bool sameB = ((wu0 >> 3) == (wu1 >> 3)) && ((wv0 >> 3) == (wv1 >> 3));
            const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed);
            if (sameU && sameV) s_same.fetch_add(1ull, std::memory_order_relaxed);
            if (sameV) s_sameRow.fetch_add(1ull, std::memory_order_relaxed);
            if (sameB) s_sameBlk.fetch_add(1ull, std::memory_order_relaxed);
            if ((k % 20000000ull) == 0ull && k != 0ull)
            {
                const double n = (double)k;
                std::fprintf(stderr, "[tapquad] quads=%llu  same PAGE=%.1f%%  same page ROW=%.1f%%"
                                     "  same 8x8 BLOCK=%.1f%%%c", k,
                             100.0 * (double)s_same.load() / n,
                             100.0 * (double)s_sameRow.load() / n,
                             100.0 * (double)s_sameBlk.load() / n, 10);
                std::fflush(stderr);
            }
        }
    }
    const uint32_t c00 = samplePointWrapped(wu0, wv0);
    const uint32_t c10 = samplePointWrapped(wu1, wv0);
    const uint32_t c01 = samplePointWrapped(wu0, wv1);
    const uint32_t c11 = samplePointWrapped(wu1, wv1);

    // ===== PLAN 12.2527: THE ARM THE LADDER ACTUALLY NEEDED =====
    // 12.2525's three-arm ladder cannot price a tap, because PS2X_TEXSTUB_ALL returns 0xFF808080
    // (:7365) -- alpha 0xFF, which never fails ATST=LESS AREF=128 and so suppresses the rejection
    // that kills ~37% of candidates, ADDING ROP work. The contamination is visible rather than
    // theoretical: at segments 100-200 and 200-300 the 0-tap stub is SLOWER than the 1-tap NOFILTER
    // arm (70.4 vs 67.3 and 64.5 vs 61.5 ns/px, i.e. 0.955x). Removing the last tap cannot make
    // rendering slower, so any "cost of one tap" read off that pair -- in either direction -- is
    // reading ROP work, not sampling.
    //
    // This arm keeps all four taps and skips only the interpolation, returning c00: a REAL texel,
    // with a real alpha, so the alpha-test population stays representative. That gives a clean
    // decomposition the stub cannot:
    //     NOLERP - NOFILTER = the three extra taps   (both arms return a real texel)
    //     baseline - NOLERP = the interpolation tail (both arms take the same four taps)
    if (g_tpNoLerp)   // 12.2529: file scope, same reason
        return c00;

    const uint8_t r = lerpChannel(static_cast<uint8_t>(c00 & 0xFFu),
                                  static_cast<uint8_t>(c10 & 0xFFu),
                                  static_cast<uint8_t>(c01 & 0xFFu),
                                  static_cast<uint8_t>(c11 & 0xFFu),
                                  fx, fy);
    const uint8_t g = lerpChannel(static_cast<uint8_t>((c00 >> 8) & 0xFFu),
                                  static_cast<uint8_t>((c10 >> 8) & 0xFFu),
                                  static_cast<uint8_t>((c01 >> 8) & 0xFFu),
                                  static_cast<uint8_t>((c11 >> 8) & 0xFFu),
                                  fx, fy);
    const uint8_t b = lerpChannel(static_cast<uint8_t>((c00 >> 16) & 0xFFu),
                                  static_cast<uint8_t>((c10 >> 16) & 0xFFu),
                                  static_cast<uint8_t>((c01 >> 16) & 0xFFu),
                                  static_cast<uint8_t>((c11 >> 16) & 0xFFu),
                                  fx, fy);
    const uint8_t a = lerpChannel(static_cast<uint8_t>((c00 >> 24) & 0xFFu),
                                  static_cast<uint8_t>((c10 >> 24) & 0xFFu),
                                  static_cast<uint8_t>((c01 >> 24) & 0xFFu),
                                  static_cast<uint8_t>((c11 >> 24) & 0xFFu),
                                  fx, fy);

    return static_cast<uint32_t>(r) |
           (static_cast<uint32_t>(g) << 8) |
           (static_cast<uint32_t>(b) << 16) |
           (static_cast<uint32_t>(a) << 24);
}

void GSCpuBackend::DrawSprite(const GSPrimitiveBatch &batch)
{
    GSProf::Marker _gsm(GSProf::enabled() ? GSProf::kSpriteSetup : GSProf::kIdle);
    // 12.2281: g_primCount MOVED to DrawPrimitive. DrawSprite is invoked once per BAND, so counting
    // here would report ~N x the true primitive count and make 12.2273's gate precondition
    // ("prims/present must agree between arms") unsatisfiable by construction. 12.2265 stated the
    // split invariant -- census probes run once per primitive -- and then left this one on the
    // wrong side of it.
    // ===== [sprstub] PLAN 12.2216 =====
    // 12.2215: per-pixel work is only ~19% of the rasteriser cost; ~80% is per-primitive setup.
    // Sprites are ~381,715 of ~385,000 primitives, so isolate DrawSprite ENTIRELY before bisecting
    // inside it. If this approaches the NORASTER frame count, sprite setup is the whole cost.
    static const bool s_sprstub = []() {
        const char *e = std::getenv("PS2X_SPRSTUB");
        return e != nullptr && e[0] != '0';
    }();
    if (s_sprstub) return;

    // ===== [slowdown] PLAN 12.2218: VALIDATE THE METRIC =====
    // 12.2217: eight sections attributed cost in [DD580] increments without ever checking that
    // [DD580] responds to HOST speed. If the guest paces itself against an emulated vblank, the
    // counter is guest-paced and every frames-per-55s figure measures something else.
    // PS2X_SLOWDOWN=N burns N microseconds of real host work per sprite. If the counter is a
    // throughput metric it MUST fall roughly proportionally; if it barely moves, it is not.
    {
        static const int s_slow = []() {
            const char *e = std::getenv("PS2X_SLOWDOWN");
            return e ? std::atoi(e) : 0;
        }();
        if (s_slow > 0)
        {
            volatile double sink = 0.0;
            const int iters = s_slow * 200;   // ~200 fp ops per microsecond, order-of-magnitude
            for (int i = 0; i < iters; ++i) sink += (double)i * 1.000001;
            (void)sink;
        }
    }

    const GSDrawState &state = batch.state;
    const GSVertex &v0 = batch.vertices[0];
    const GSVertex &v1 = batch.vertices[1];
    const auto &ctx = state.context;

    int ofx = ctx.xyoffset.ofx >> 4;
    int ofy = ctx.xyoffset.ofy >> 4;

    int x0 = static_cast<int>(v0.x) - ofx;
    int y0 = static_cast<int>(v0.y) - ofy;
    int x1 = static_cast<int>(v1.x) - ofx;
    int y1 = static_cast<int>(v1.y) - ofy;
    u32 z1 = static_cast<u32>(v1.z);

    if (x0 > x1)
        std::swap(x0, x1);
    if (y0 > y1)
        std::swap(y0, y1);

    const int unclippedX0 = x0;
    const int unclippedY0 = y0;
    const int spanX = std::max(1, x1 - x0);
    const int spanY = std::max(1, y1 - y0);
    const int unclippedX1 = unclippedX0 + spanX - 1;
    const int unclippedY1 = unclippedY0 + spanY - 1;

    // If the sprite rectangle is fully outside scissor, nothing should render.
    if (unclippedX1 < ctx.scissor.x0 || unclippedX0 > ctx.scissor.x1 ||
        unclippedY1 < ctx.scissor.y0 || unclippedY0 > ctx.scissor.y1)
        return;

    const int drawX0 = clampInt(unclippedX0, ctx.scissor.x0, ctx.scissor.x1);
    const int drawY0 = clampInt(unclippedY0, ctx.scissor.y0, ctx.scissor.y1);
    const int drawX1 = clampInt(unclippedX1, ctx.scissor.x0, ctx.scissor.x1);
    const int drawY1 = clampInt(unclippedY1, ctx.scissor.y0, ctx.scissor.y1);

    const uint64_t alphaReg = ctx.alpha;
    const uint8_t alphaMode = static_cast<uint8_t>(alphaReg & 0xFFu);
    const uint8_t alphaFix = static_cast<uint8_t>((alphaReg >> 32) & 0xFFu);

    uint8_t r = v1.r, g = v1.g, b = v1.b, a = v1.a;

    if (state.prim.tme)
    {
        const auto &tex = ctx.tex0;
        const int texW = state.textureWidth;
        const int texH = state.textureHeight;

        float u0f, v0f, u1f, v1f;
        if (state.prim.fst)
        {
            u0f = static_cast<float>(v0.u >> 4);
            v0f = static_cast<float>(v0.v >> 4);
            u1f = static_cast<float>(v1.u >> 4);
            v1f = static_cast<float>(v1.v >> 4);
        }
        else
        {
            const float q0 = fabsQ(v0.q);
            const float q1 = fabsQ(v1.q);
            u0f = (v0.s / q0) * static_cast<float>(texW);
            v0f = (v0.t / q0) * static_cast<float>(texH);
            u1f = (v1.s / q1) * static_cast<float>(texW);
            v1f = (v1.t / q1) * static_cast<float>(texH);
        }

        float spriteW = static_cast<float>(spanX);
        float spriteH = static_cast<float>(spanY);
        if (spriteW < 1.0f)
            spriteW = 1.0f;
        if (spriteH < 1.0f)
            spriteH = 1.0f;

        // 12.2265: clamp this scanline range to the worker band. Single-threaded the band is
        // INT_MIN/INT_MAX and both folds vanish.
        const int bandLo0 = std::max(drawY0, GSBand::t_bandY0);
        const int bandHi0 = std::min(drawY1, GSBand::t_bandY1);
        {   // 12.2293: span-loop timer
        std::chrono::steady_clock::time_point _sp0 = std::chrono::steady_clock::now();
        struct SpanT { std::chrono::steady_clock::time_point &t; ~SpanT() {
            GSInternal::g_spanNs.fetch_add((unsigned long long)
                std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - t).count(), std::memory_order_relaxed); } } _spt{_sp0};
        // 12.2519: the sprite span loop, previously folded into "sprite setup".
        GSProf::Marker _gsmSpan(GSProf::enabled() ? GSProf::kSpriteSpan : GSProf::kIdle);
        for (int y = bandLo0; y <= bandHi0; ++y)
        {
            static const float s_sprOfs = []() -> float {
                const char *e = std::getenv("PS2X_SPRUVOFS");
                return e ? static_cast<float>(std::atof(e)) : 0.5f;
            }();
            float ty = (static_cast<float>(y - unclippedY0) + s_sprOfs) / spriteH;
            float texVf = v0f + (v1f - v0f) * ty;

            // 12.2295: clamp to the worker x-band (INT_MIN/INT_MAX when banding by y or N=1).
            const int bx0 = std::max(drawX0, GSBand::t_bandX0);
            const int bX0 = std::min(drawX1, GSBand::t_bandX1);
            for (int x = bx0; x <= bX0; ++x)
            {
                float tx = (static_cast<float>(x - unclippedX0) + s_sprOfs) / spriteW;
                float texUf = u0f + (u1f - u0f) * tx;
                uint32_t texel = 0xFFFF00FFu;
                if (state.prim.fst)
                {
                    const int fixedU = static_cast<int>((texUf * 16.0f) + 0.5f);
                    const int fixedV = static_cast<int>((texVf * 16.0f) + 0.5f);
                    const uint16_t sampleU = static_cast<uint16_t>(clampInt(fixedU, 0, 0xFFFF));
                    const uint16_t sampleV = static_cast<uint16_t>(clampInt(fixedV, 0, 0xFFFF));
                    // ===== [textime] PLAN 12.2213 =====
                    // 12.2212 located SampleTexture (3x full swizzle address chain per texel) as the
                    // suspected hot path. TIME IT BEFORE OPTIMISING -- the same discipline that
                    // cleared the per-pixel instrumentation in 12.2212 rather than assuming it.
                    static const bool s_tt = []() {
                        const char *e = std::getenv("PS2X_TEXTIME");
                        return e != nullptr && e[0] != '0';
                    }();
                    // 12.2214: a per-call clock costs ~20 ns x2 on Windows and cannot honestly
                    // time a ~20 ns operation. PS2X_TEXSTUB=1 short-circuits the fetch entirely and
                    // we compare FRAME COUNTS -- the instrument-free A/B that settled NORASTER.
                    static const bool s_stub = []() {
                        const char *e = std::getenv("PS2X_TEXSTUB");
                        return e != nullptr && e[0] != '0';
                    }();
                    if (s_stub) { texel = 0xFF808080u; }
                    else if (!s_tt) { texel = SampleTexture(state, 0.0f, 0.0f, 1.0f, sampleU, sampleV); }
                    else
                    {
                        using clk = std::chrono::steady_clock;
                        static std::atomic<uint64_t> s_ns{0ull}, s_n{0ull}, s_rep{0ull};
                        static const clk::time_point s_t0 = clk::now();
                        const clk::time_point a = clk::now();
                        texel = SampleTexture(state, 0.0f, 0.0f, 1.0f, sampleU, sampleV);
                        const uint64_t d = (uint64_t)std::chrono::duration_cast<
                            std::chrono::nanoseconds>(clk::now() - a).count();
                        const uint64_t tot = s_ns.fetch_add(d, std::memory_order_relaxed) + d;
                        const uint64_t n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                        if ((n % 4000000ull) == 0ull && s_rep.fetch_add(1ull) < 20ull)
                        {
                            const uint64_t wall = (uint64_t)std::chrono::duration_cast<
                                std::chrono::nanoseconds>(clk::now() - s_t0).count();
                            std::fprintf(stderr,
                                "[textime] samples=%llu  inSample=%.2f s  wall=%.2f s  -> %.1f%%\n"
                                , (unsigned long long)n, tot/1e9, wall/1e9,
                                100.0*(double)tot/(double)(wall?wall:1));
                        }
                    }
                }
                else
                {
                    texel = SampleTexture(state, texUf / static_cast<float>(texW), texVf / static_cast<float>(texH), 1.0f, 0u, 0u);
                }

                // ===== PLAN 12.2102: TRACE THE COPY'S TEXTURE COORDINATE ALONG ONE SCANLINE. =====
                // The seven green bars (pitch exactly 81 px, R and B bit-identical across each bar,
                // G boosted ~1.28x) are ABSENT from the render target and PRESENT in the presented
                // frame, and the copy is the ONLY state that writes the display buffers (19 draws
                // each into fbp=117 and fbp=304, nothing else). MODULATE is a pass-through
                // (vtx=128), so the boost must already be in the sampled TEXEL. The scene is olive:
                // R and B are nearly flat spatially while G varies 159..203, so a ONE-TEXEL address
                // error moves G and leaves R,B alone -- exactly the observed signature.
                // Log (x, texUf, u, texel) for one row so the error appears as a discontinuity in
                // the coordinate rather than being inferred from the image.
                {
                    static const int s_uvrow = [] {
                        const char *e = std::getenv("PS2X_UVTRACE_ROW");
                        return e ? std::atoi(e) : -1;
                    }();
                    if (s_uvrow >= 0 && y == s_uvrow && tex.tbp0 == 5984u)
                    {
                        static std::atomic<uint32_t> s_rows{0u};
                        if (x == drawX0) s_rows.fetch_add(1u, std::memory_order_relaxed);
                        if (s_rows.load(std::memory_order_relaxed) <= 2u)
                            std::fprintf(stderr,
                                "[uvtrace] y=%d x=%4d texUf=%10.4f u=%10.7f texel=%02X%02X%02X%c",
                                y, x, (double)texUf,
                                (double)(texUf / static_cast<float>(texW)),
                                (unsigned)(texel & 0xFF), (unsigned)((texel >> 8) & 0xFF),
                                (unsigned)((texel >> 16) & 0xFF), 10);
                    }
                }
                uint8_t tr = static_cast<uint8_t>(texel & 0xFF);
                uint8_t tg = static_cast<uint8_t>((texel >> 8) & 0xFF);
                uint8_t tb = static_cast<uint8_t>((texel >> 16) & 0xFF);
                uint8_t ta = static_cast<uint8_t>((texel >> 24) & 0xFF);

                const TextureCombineResult color = combineTexture(tex, r, g, b, a, tr, tg, tb, ta);
                WritePixel(state, x, y, z1, color.r, color.g, color.b, color.a, v1.fog);
            }
        }
        }
    }
    else
    {
        // 12.2265: clamp this scanline range to the worker band. Single-threaded the band is
        // INT_MIN/INT_MAX and both folds vanish.
        const int bandLo1 = std::max(drawY0, GSBand::t_bandY0);
        const int bandHi1 = std::min(drawY1, GSBand::t_bandY1);
        {   // 12.2293: span-loop timer
        std::chrono::steady_clock::time_point _sp0 = std::chrono::steady_clock::now();
        struct SpanT { std::chrono::steady_clock::time_point &t; ~SpanT() {
            GSInternal::g_spanNs.fetch_add((unsigned long long)
                std::chrono::duration_cast<std::chrono::nanoseconds>(
                    std::chrono::steady_clock::now() - t).count(), std::memory_order_relaxed); } } _spt{_sp0};
        // 12.2295: clamp to the worker x-band (INT_MIN/INT_MAX when banding by y or N=1).
        const int bx1 = std::max(drawX0, GSBand::t_bandX0);
        const int bX1 = std::min(drawX1, GSBand::t_bandX1);
        for (int y = bandLo1; y <= bandHi1; ++y)
            for (int x = bx1; x <= bX1; ++x)
                WritePixel(state, x, y, z1, r, g, b, a, v1.fog);
        }
    }
}

// S12.1574: PER-FRAME PRIMITIVE COUNT. Two different alterations of the clip matrix (PS2X_LATFIX,
// PS2X_NORMFIX) left the screen BYTE-IDENTICAL at a flat (65,54,36). If the transform mattered in
// that phase, changing the matrix would change something -- so the question is whether ANY geometry
// reaches the rasteriser then. Count triangles and report the per-frame delta beside each dumped
// frame, so primitives and pixels are correlated rather than inferred.
void GSCpuBackend::DrawTriangle(const GSPrimitiveBatch &batch)
{
    GSProf::Marker _gsm(GSProf::enabled() ? GSProf::kTriSetup : GSProf::kIdle);
    // 12.2289: counted once per PRIMITIVE in DrawPrimitive, not once per band.
    // Same defect as g_primCount (12.2281) in three siblings that were never swept:
    // plain unsigned long long, incremented by N workers -> a data race AND an ~Nx
    // overcount, with the totals read back at :974/:977.
    // S12.1577: the render is non-empty but heavily blurred/washed out. Large soft colour
    // gradients are what UNTEXTURED gouraud triangles look like, so split the count by TME
    // before theorising about texture coordinates or filtering.
    // S12.1577: textures ARE enabled (99.3% TME=1) yet the image is smeared, so the question is
    // WHICH texture. A tiny or 1x1 texture magnified with linear filtering produces exactly this
    // soft-gradient look. Histogram the texture dimensions actually bound at draw time.
    {
        static const bool s_td = [] {
            const char *e = std::getenv("PS2X_TEXDIM");
            return e != nullptr && e[0] != '0';
        }();
        if (s_td && batch.state.prim.tme)
        {
            static unsigned long long s_n = 0ull;
            static unsigned long long s_bucket[8] = {};   // 1,2,4,8,16,32,64,>=128 by max(w,h)
            static unsigned long long s_deg = 0ull;
            ++s_n;
            const unsigned w = batch.state.textureWidth, h = batch.state.textureHeight;
            const unsigned m = (w > h) ? w : h;
            unsigned b = 0u; while (b < 7u && (1u << b) < m) ++b;
            ++s_bucket[b];
            if (w <= 1u || h <= 1u) ++s_deg;
            if (s_n == 1ull || (s_n % 20000ull) == 0ull)   // S12.1577: 200000 exceeded a whole run (~83k tris) and printed nothing
            {
                std::fprintf(stderr,
                    "\n[texdim] texturedTris=%llu **degenerate(w<=1||h<=1)=%llu** | by max(w,h):"
                    " 1=%llu 2=%llu 4=%llu 8=%llu 16=%llu 32=%llu 64=%llu >=128=%llu\n",
                    s_n, s_deg, s_bucket[0], s_bucket[1], s_bucket[2], s_bucket[3],
                    s_bucket[4], s_bucket[5], s_bucket[6], s_bucket[7]);
                std::fflush(stderr);
            }
        }
    }
    // S12.1577: WHY IS THE IMAGE SMEARED? Textures are enabled (99.3%), filtered, and all >=128px,
    // so the remaining candidate is the COORDINATES: ST is divided by Q for perspective correction
    // and Q is a separate per-vertex quantity, so XYZ can be right while ST/Q is not. Measure the
    // TEXEL span against the PIXEL span per triangle: texels/pixel << 1 means a tiny patch of
    // texture is being magnified across many pixels, which is exactly what a soft gradient looks
    // like. Uses fst=0 (ST/Q) and fst=1 (UV) paths separately.
    {
        static const bool s_tx = [] {
            const char *e = std::getenv("PS2X_TEXDENS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_tx && batch.state.prim.tme)
        {
            static unsigned long long s_n = 0ull, s_mag = 0ull, s_fst = 0ull, s_badq = 0ull;
            static double s_sumRatio = 0.0;
            static double s_sumPix = 0.0, s_sumTex = 0.0;
            // S12.1596: the sums below accumulate only inside `if (pixSpan > 0.5)` but were being
            // divided by s_n (EVERY textured triangle), biasing every headline low. Count the
            // accumulated population separately. Also track a SCREEN-CLIPPED span: S12.1594 read
            // meanPixelSpan=2806 as "the geometry is 2-3x too big", but that bbox is unclipped, so
            // a triangle with vertices far off-screen inflates it without covering more pixels.
            static unsigned long long s_ratioN = 0ull;
            static double s_sumPixClip = 0.0;
            ++s_n;
            const GSVertex &a0 = batch.vertices[0];
            const GSVertex &b0 = batch.vertices[1];
            const GSVertex &c0 = batch.vertices[2];
            double us[3], vs[3];
            bool ok = true;
            if (batch.state.prim.fst)
            {
                ++s_fst;
                us[0] = a0.u / 16.0; us[1] = b0.u / 16.0; us[2] = c0.u / 16.0;
                vs[0] = a0.v / 16.0; vs[1] = b0.v / 16.0; vs[2] = c0.v / 16.0;
            }
            else
            {
                const GSVertex *vv[3] = {&a0, &b0, &c0};
                for (int k = 0; k < 3; ++k)
                {
                    const double q = (double)vv[k]->q;
                    if (!(q > 1e-20 || q < -1e-20)) { ok = false; break; }
                    us[k] = ((double)vv[k]->s / q) * (double)batch.state.textureWidth;
                    vs[k] = ((double)vv[k]->t / q) * (double)batch.state.textureHeight;
                }
            }
            if (!ok) ++s_badq;
            else
            {
                double umin = us[0], umax = us[0], vmin = vs[0], vmax = vs[0];
                for (int k = 1; k < 3; ++k)
                {
                    if (us[k] < umin) umin = us[k]; if (us[k] > umax) umax = us[k];
                    if (vs[k] < vmin) vmin = vs[k]; if (vs[k] > vmax) vmax = vs[k];
                }
                const double texSpan = (umax - umin) + (vmax - vmin);
                double xmin = a0.x, xmax = a0.x, ymin = a0.y, ymax = a0.y;
                const GSVertex *pv[3] = {&a0, &b0, &c0};
                for (int k = 1; k < 3; ++k)
                {
                    if (pv[k]->x < xmin) xmin = pv[k]->x; if (pv[k]->x > xmax) xmax = pv[k]->x;
                    if (pv[k]->y < ymin) ymin = pv[k]->y; if (pv[k]->y > ymax) ymax = pv[k]->y;
                }
                // S12.1593: GSVertex.x/.y are ALREADY IN PIXELS (gs_frontend.cpp: vtx.x = x/16.0f),
                // and DrawTriangle consumes them as pixels (fx0 = v0.x - (ofx>>4)). Dividing by 16
                // here converted a second time, understating the pixel span 16x and OVERSTATING
                // texels-per-pixel 16x. The reported 4.96 was really ~0.31 -- magnification, not
                // minification -- and that one figure "cleared" the texture coordinates for twelve
                // sections (rule mCxii).
                const double pixSpan = (xmax - xmin) + (ymax - ymin);
                if (pixSpan > 0.5)
                {
                    const double ratio = texSpan / pixSpan;
                    s_sumRatio += ratio;
                    ++s_ratioN;
                    s_sumPix += pixSpan;
                    {
                        // S12.1596b: xmin/xmax are ALREADY PIXELS (GSVertex.x = raw/16 in the
                        // frontend). The first version of this clamp divided by 16 again -- the
                        // very error S12.1593 was written about, repeated inside its own fix.
                        const double cx0 = (xmin > 0.0) ? xmin : 0.0;
                        const double cx1 = (xmax < 640.0) ? xmax : 640.0;
                        const double cy0 = (ymin > 0.0) ? ymin : 0.0;
                        // Ã‚Â§12.1616: clip to the REAL render height. 448 is the PRESENTED height;
                        // the target is 640x224 and applyFieldPresentation line-doubles it on the
                        // way out (measured: 100.00% of row pairs byte-identical). Clipping to 448
                        // let off-target geometry count as visible and inflated meanPixelSpanCLIPPED.
                        const double cy1 = (ymax < 224.0) ? ymax : 224.0;
                        const double cw = (cx1 > cx0) ? (cx1 - cx0) : 0.0;
                        const double ch = (cy1 > cy0) ? (cy1 - cy0) : 0.0;
                        s_sumPixClip += cw + ch;
                    }
                    s_sumTex += texSpan;
                    if (ratio < 0.25) ++s_mag;
                }
            }
            // Ã‚Â§12.1616 / rule (mCliv): THIS ACCUMULATOR MUST RUN PER TRIANGLE.
            // It used to sit INSIDE the [texdens] reporting gate below, so de->n advanced
            // only on the 1st and every 20,000th textured triangle -- every row printed
            // tris=1 or tris=2, i.e. SIX samples out of 120,000, on a fixed stride that can
            // lock onto one recurring draw. Ã‚Â§12.1585 drew a conclusion from that table.
            // Only the PRINT belongs in a gate; the counting never did.
            {
                struct DEnt { uint32_t cbp; unsigned long long n; double sum; unsigned long long tiny; };
                static DEnt s_d[24] = {};
                static uint32_t s_dn = 0u;
                const uint32_t cbpKey = batch.state.context.tex0.cbp;
                DEnt *de = nullptr;
                for (uint32_t q = 0u; q < s_dn; ++q) if (s_d[q].cbp == cbpKey) { de = &s_d[q]; break; }
                if (de == nullptr && s_dn < 24u) { s_d[s_dn].cbp = cbpKey; de = &s_d[s_dn++]; }
                if (de != nullptr && ok)
                {
                    ++de->n;
                    double umin = us[0], umax = us[0], vmin = vs[0], vmax = vs[0];
                    for (int q = 1; q < 3; ++q)
                    {
                        if (us[q] < umin) umin = us[q]; if (us[q] > umax) umax = us[q];
                        if (vs[q] < vmin) vmin = vs[q]; if (vs[q] > vmax) vmax = vs[q];
                    }
                    const double span = (umax - umin) + (vmax - vmin);
                    de->sum += span;
                    if (span < 1.0) ++de->tiny;
                }
                if (s_n == 1ull || (s_n % 20000ull) == 0ull)
                {
                    std::fprintf(stderr, "\n[texspan] per-CBP texel span across each triangle:\n");
                    for (uint32_t q = 0u; q < s_dn; ++q)
                        if (s_d[q].n != 0ull)
                            std::fprintf(stderr,
                                "[texspan]   cbp=%-6u tris=%-10llu **meanTexelSpan=%9.3f** spanUnder1=%llu (%.1f%%)\n",
                                s_d[q].cbp, s_d[q].n, s_d[q].sum / (double)s_d[q].n,
                                s_d[q].tiny, 100.0 * (double)s_d[q].tiny / (double)s_d[q].n);
                    std::fflush(stderr);
                }
            }
            if (s_n == 1ull || (s_n % 20000ull) == 0ull)
            {
                std::fprintf(stderr,
                    "\n[texdens] tris=%llu **meanTexelsPerPixel=%.4f** magnified(<0.25)=%llu"
                    " fstUV=%llu badQ=%llu | accN=%llu **meanTexPerPix=%.4f**"
                    " **meanPixelSpan=%.2f meanPixelSpanCLIPPED=%.2f** meanTexelSpan=%.2f\n",
                    s_n, (s_ratioN ? s_sumRatio / (double)s_ratioN : 0.0), s_mag, s_fst, s_badq,
                    s_ratioN, (s_ratioN ? s_sumRatio / (double)s_ratioN : 0.0),
                    (s_ratioN ? s_sumPix / (double)s_ratioN : 0.0),
                    (s_ratioN ? s_sumPixClip / (double)s_ratioN : 0.0),
                    (s_ratioN ? s_sumTex / (double)s_ratioN : 0.0));
                // S12.1585: the aggregate 4.96 texels/pixel cleared the texture coordinates in
                // S12.1577, but a palette resolving to 2 distinct indices over 342M lookups does
                // NOT have healthy coordinates. The run is dominated by alpha-mask draws that ARE
                // sampled correctly, so the average hides the colour textures entirely. Break the
                // same measurement out per CBP so the minority that carries all the visible detail
                // is measured on its own (rule mXCvii).
                std::fflush(stderr);
            }
        }
    }
    const GSDrawState &state = batch.state;
    const GSVertex &v0 = batch.vertices[0];
    const GSVertex &v1 = batch.vertices[1];
    const GSVertex &v2 = batch.vertices[2];
    const auto &ctx = state.context;

    // ===== PLAN 12.2106: IS XYOFFSET SUBTRACTED TWICE? PRINT THE RAW VERTEX. =====
    // [trivert] #200000 reported v0=(-1604.31,-1716.18) with area=40.21 -- a NORMAL-sized triangle
    // at an impossible position. XYOFFSET is ofx=28160 ofy=29440 = 1760.0/1840.0 px, and adding
    // those back puts all three vertices on screen: (155.69,123.82) (144.13,103.44) (143.94,110.07).
    // The probe prints fx0 = v0.x - ofx, so that is consistent with EITHER (a) v0.x arriving already
    // offset-corrected and being corrected a second time here, or (b) the game genuinely emitting
    // small XY for which no subtraction is due. Those differ only in the RAW value, which was never
    // printed. Print it, with ofx/ofy beside it, and the question closes in one run.
    int ofx = ctx.xyoffset.ofx >> 4;
    int ofy = ctx.xyoffset.ofy >> 4;

    float fx0 = v0.x - static_cast<float>(ofx);
    float fy0 = v0.y - static_cast<float>(ofy);
    float fx1 = v1.x - static_cast<float>(ofx);
    float fy1 = v1.y - static_cast<float>(ofy);
    float fx2 = v2.x - static_cast<float>(ofx);
    float fy2 = v2.y - static_cast<float>(ofy);

    // S12.1994: MEASURE TRIANGLE DEGENERACY DIRECTLY, WITH REAL COORDINATES.
    // [texdens] reports meanPixelSpanCLIPPED=154.9 while [rastdump] gives 20.0 M pixels over
    // 1.22 M triangles = 16.4 px COVERED each -- 633x thinner than an equilateral triangle of
    // that span. "Span" is a bounding box, not an area, so the two are not in conflict: the
    // triangles are long thin SLIVERS. Rather than rank mechanisms for that, print the actual
    // screen-space vertices and the signed area, and bucket the aspect ratio.
    {
        static const bool s_tv = [] {
            const char *e = std::getenv("PS2X_TRIVERT");
            return e != nullptr && e[0] != '0';
        }();
        if (s_tv)
        {
            // ===== PLAN 12.2128: DO TRIANGLE EDGES CONCENTRATE AT THE BAR COLUMNS? =====
            // 12.2127b: the bars are IN the render target at ~36-texel pitch (16 divisions of 576),
            // are screen-locked across frames, and their pitch tracks the vertex transform. Strip
            // seams fit all three. If so, primitive edges must cluster at the bar columns; if edges
            // are uniform, the seam reading dies. Histogram the x of every triangle's left and right
            // extent into 576 bins and print the profile -- the peaks (or their absence) decide it.
            {
                static const bool s_eh = [] {
                    const char *e = std::getenv("PS2X_EDGEHIST");
                    const bool v = (e != nullptr && e[0] != '0');
                    std::fprintf(stderr, "[edgehist] REGISTERED on=%d%c", v ? 1 : 0, 10);
                    std::fflush(stderr);
                    return v;
                }();
                if (s_eh)
                {
                    static unsigned long long s_bin[576] = {};
                    static unsigned long long s_n = 0ull;
                    const double mnx = std::min(fx0, std::min(fx1, fx2));
                    const double mxx = std::max(fx0, std::max(fx1, fx2));
                    if (mnx >= 0.0 && mnx < 576.0) ++s_bin[(int)mnx];
                    if (mxx >= 0.0 && mxx < 576.0) ++s_bin[(int)mxx];
                    if ((++s_n % 300000ull) == 0ull)
                    {
                        // The RT bar columns measured at f=1376, and controls midway between them.
                        static const int kBar[10] = {214,251,287,319,358,393,431,466,503,537};
                        static const int kCtl[9]  = {232,269,303,338,375,412,448,484,520};
                        unsigned long long bs = 0ull, cs = 0ull;
                        for (int i = 0; i < 10; ++i)
                            for (int d = -1; d <= 1; ++d)
                            { const int x = kBar[i]+d; if (x>=0 && x<576) bs += s_bin[x]; }
                        for (int i = 0; i < 9; ++i)
                            for (int d = -1; d <= 1; ++d)
                            { const int x = kCtl[i]+d; if (x>=0 && x<576) cs += s_bin[x]; }
                        const double bAvg = (double)bs / 30.0;
                        const double cAvg = (double)cs / 27.0;
                        std::fprintf(stderr,
                            "%c[edgehist] tris=%llu | edges at BAR columns=%llu (avg %.1f/col) | "
                            "at CONTROL columns=%llu (avg %.1f/col) | ratio=%.2f%s%c",
                            10, s_n, bs, bAvg, cs, cAvg, cAvg > 0.0 ? bAvg/cAvg : 0.0,
                            (cAvg > 0.0 && bAvg/cAvg > 1.5) ? "   <<< EDGES CLUSTER AT THE BARS"
                                                            : "   <<< no clustering",
                            10);
                        std::fflush(stderr);
                    }
                }
            }
            const double area2 = std::fabs((double)(fx1 - fx0) * (double)(fy2 - fy0) -
                                           (double)(fx2 - fx0) * (double)(fy1 - fy0));
            const double area = area2 * 0.5;
            const double minx = std::min(fx0, std::min(fx1, fx2));
            const double maxx = std::max(fx0, std::max(fx1, fx2));
            const double miny = std::min(fy0, std::min(fy1, fy2));
            const double maxy = std::max(fy0, std::max(fy1, fy2));
            const double span = std::max(maxx - minx, maxy - miny);
            // thinness = how far from equilateral: 1.0 == equilateral, ->0 == degenerate sliver
            const double thin = (span > 0.5) ? (area / (0.433 * span * span)) : -1.0;
            static unsigned long long s_n = 0ull, s_deg = 0ull, s_zero = 0ull, s_dup = 0ull;
            static double s_sumThin = 0.0, s_sumArea = 0.0, s_sumSpan = 0.0;
            // ===== PLAN 12.2107: A MEAN CANNOT DESCRIBE THIS DISTRIBUTION. =====
            // meanArea=208,217 px on a 239,616 px screen, yet BOTH individual triangles ever
            // printed have area 40.21 and 192.04 -- ordinary sizes. So the mean is carried by
            // outliers, and "0.87 screens per triangle" (12.2105) describes the tail, not typical
            // geometry. Histogram the area and count off-screen vertices: if most triangles are
            // small while a few span the 4096x4096 coordinate space, the defect is that a handful
            // of primitives CONNECT DISTANT VERTICES (strip not reset, or ADC not honoured), and
            // NOT that the transform scales everything.
            static unsigned long long s_areaHist[8] = {0ull,0ull,0ull,0ull,0ull,0ull,0ull,0ull};
            static unsigned long long s_offscreen = 0ull;
            {
                const int bi = (area < 10.0) ? 0 : (area < 100.0) ? 1 : (area < 1000.0) ? 2
                             : (area < 10000.0) ? 3 : (area < 60000.0) ? 4 : (area < 240000.0) ? 5
                             : (area < 1000000.0) ? 6 : 7;
                ++s_areaHist[bi];
                const float vx[3] = {fx0, fx1, fx2};
                const float vy[3] = {fy0, fy1, fy2};
                for (int q = 0; q < 3; ++q)
                    if (vx[q] < 0.0f || vx[q] > 576.0f || vy[q] < 0.0f || vy[q] > 416.0f)
                        ++s_offscreen;
            }
            ++s_n;
            if (area < 0.5) ++s_zero;
            if (thin >= 0.0 && thin < 0.05) ++s_deg;
            const bool dup = ((fx0 == fx1 && fy0 == fy1) || (fx1 == fx2 && fy1 == fy2) ||
                              (fx0 == fx2 && fy0 == fy2));
            if (dup) ++s_dup;
            if (thin >= 0.0) { s_sumThin += thin; s_sumArea += area; s_sumSpan += span; }
            if (s_n <= 12ull || (s_n % 200000ull) == 0ull)
            {
                std::fprintf(stderr,
                             "[trivert] #%llu RAWv0=(%.2f,%.2f) ofx=%d ofy=%d | v0=(%.2f,%.2f) v1=(%.2f,%.2f) v2=(%.2f,%.2f)"
                             " area=%.2f span=%.2f thin=%.4f%s%c",
                             s_n, (double)v0.x, (double)v0.y, ofx, ofy,
                             fx0, fy0, fx1, fy1, fx2, fy2, area, span, thin,
                             dup ? "  <== DUPLICATE VERTEX" : "", 10);
                std::fprintf(stderr,
                             "[trivert] totals n=%llu meanThin=%.4f meanArea=%.1f meanSpan=%.1f"
                             " degenerate(thin<0.05)=%llu zeroArea=%llu dupVertex=%llu%c",
                             s_n, (s_n ? s_sumThin / (double)s_n : 0.0),
                             (s_n ? s_sumArea / (double)s_n : 0.0),
                             (s_n ? s_sumSpan / (double)s_n : 0.0), s_deg, s_zero, s_dup, 10);
                {
                    static const char *kN[8] = {"<10","10-100","100-1k","1k-10k",
                                                "10k-60k","60k-240k","240k-1M",">=1M"};
                    unsigned long long tot = 0ull;
                    for (int b = 0; b < 8; ++b) tot += s_areaHist[b];
                    std::fprintf(stderr, "[trivert] areaHist");
                    for (int b = 0; b < 8; ++b)
                        std::fprintf(stderr, " %s=%llu(%.1f%%)", kN[b], s_areaHist[b],
                                     tot ? 100.0 * (double)s_areaHist[b] / (double)tot : 0.0);
                    std::fprintf(stderr, " | offscreenVerts=%llu/%llu (%.1f%%)%c",
                                 s_offscreen, s_n * 3ull,
                                 s_n ? 100.0 * (double)s_offscreen / (double)(s_n * 3ull) : 0.0, 10);
                }
                std::fflush(stderr);
            }
        }
    }

    int minX = static_cast<int>(std::floor(std::min({fx0, fx1, fx2})));
    int maxX = static_cast<int>(std::ceil(std::max({fx0, fx1, fx2})));
    int minY = static_cast<int>(std::floor(std::min({fy0, fy1, fy2})));
    int maxY = static_cast<int>(std::ceil(std::max({fy0, fy1, fy2})));

    minX = clampInt(minX, ctx.scissor.x0, ctx.scissor.x1);
    maxX = clampInt(maxX, ctx.scissor.x0, ctx.scissor.x1);
    minY = clampInt(minY, ctx.scissor.y0, ctx.scissor.y1);
    maxY = clampInt(maxY, ctx.scissor.y0, ctx.scissor.y1);

    // S12.2033: THE JOINT PER-TRIANGLE MEASUREMENT. Clipped extent AND texel span, same record.
    // Every number in the magnification dispute has been an average over SEPARATELY collected
    // aggregates: [texdens] texel spans, [trivert] unclipped areas, and the image lattice. S12.2033
    // showed they share an inflated denominator (unclipped bbox, 1090 px vs 155 px clipped) and that
    // geometry+texture imply ~1 px/texel while the image shows ~10. Recording both quantities for the
    // SAME triangle settles it with no external reference.
    // Registration line per rule mCCcxvii so "disabled" != "waiting".
    {
        static const bool s_jd = [] {
            const char *e = std::getenv("PS2X_JOINTDENS");
            const bool on = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[jointdens] REGISTERED enabled=%d (PS2X_JOINTDENS)%c", on ? 1 : 0, 10);
            std::fflush(stderr);
            return on;
        }();
        if (s_jd && state.prim.tme)
        {
            const double clipW = (double)(maxX - minX + 1);
            const double clipH = (double)(maxY - minY + 1);
            const double clipArea = (clipW > 0.0 && clipH > 0.0) ? (clipW * clipH) : 0.0;
            // texel extent of THIS triangle, from its own three vertices
            const double tw = (double)state.textureWidth, th = (double)state.textureHeight;
            auto uOf = [&](const GSVertex &vv) -> double {
                return state.prim.fst ? (double)vv.u
                                      : ((vv.q != 0.0f) ? ((double)vv.s / (double)vv.q) * tw : 0.0);
            };
            auto vOf = [&](const GSVertex &vv) -> double {
                return state.prim.fst ? (double)vv.v
                                      : ((vv.q != 0.0f) ? ((double)vv.t / (double)vv.q) * th : 0.0);
            };
            const double u0 = uOf(v0), u1 = uOf(v1), u2 = uOf(v2);
            const double vv0 = vOf(v0), vv1 = vOf(v1), vv2 = vOf(v2);
            const double uSpan = std::max(u0, std::max(u1, u2)) - std::min(u0, std::min(u1, u2));
            const double vSpan = std::max(vv0, std::max(vv1, vv2)) - std::min(vv0, std::min(vv1, vv2));
            const double texSpan = (uSpan > vSpan) ? uSpan : vSpan;
            const double pxSpan = (clipW > clipH) ? clipW : clipH;
            // S12.2043: SPANS ARE BOUNDING BOXES AND OVERSTATE A TRIANGLE'S EXTENT.
            // The image-side analysis found ~1 texel/pixel while the span ratio said 6-15, and the
            // diagonal's 1-pixel tread proves no 10x magnification exists. The rigorous, bbox-free
            // measure is the AREA RATIO -- screen-space triangle area over texture-space triangle
            // area -- which is what mipmap LOD selection uses. Crucially the RATIO is unaffected by
            // clipping (an affine map scales both areas together), which sidesteps the
            // clipped/unclipped confusion that has broken every previous attempt (S12.1994, S12.2033).
            const double sArea = std::fabs((fx1 - fx0) * (fy2 - fy0) - (fx2 - fx0) * (fy1 - fy0)) * 0.5;
            const double tArea = std::fabs((u1 - u0) * (vv2 - vv0) - (u2 - u0) * (vv1 - vv0)) * 0.5;
            const double pxPerTexelArea = (tArea > 1.0e-9) ? std::sqrt(sArea / tArea) : -1.0;
            static std::atomic<unsigned long long> s_n{0ull}, s_skip{0ull};
            static std::atomic<unsigned long long> s_b[6];   // px per texel buckets (by TRIANGLE)
            static std::atomic<unsigned long long> s_px[6];  // same buckets, by PIXEL COVERAGE
            if (clipArea <= 0.0 || texSpan <= 0.0)
            {
                // S12.2034: report skips INDEPENDENTLY. Previously the skip count printed only
                // inside the s_n branch, so "everything skipped" produced total silence -- the
                // fourth pre-registered outcome was invisible by construction (same class of flaw
                // as S12.2029).
                const unsigned long long sk =
                    s_skip.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                if ((sk % 20000ull) == 0ull)
                {
                    std::fprintf(stderr,
                                 "[jointdens] SKIPPED=%llu (clipArea=%.0f texSpan=%.2f fst=%u)%c",
                                 sk, clipArea, texSpan, (unsigned)state.prim.fst, 10);
                    std::fflush(stderr);
                }
            }
            else
            {
                // S12.2043: prefer the area-ratio measure; fall back to the span ratio only if
                // the texture-space triangle is degenerate.
                const double pxPerTexel = (pxPerTexelArea > 0.0) ? pxPerTexelArea
                                                                 : (pxSpan / texSpan);
                unsigned bi = (pxPerTexel < 0.5) ? 0u : (pxPerTexel < 1.5) ? 1u
                            : (pxPerTexel < 3.0) ? 2u : (pxPerTexel < 6.0) ? 3u
                            : (pxPerTexel < 15.0) ? 4u : 5u;
                s_b[bi].fetch_add(1ull, std::memory_order_relaxed);
                // S12.2036: PIXEL-WEIGHT the same buckets. A frame is made of pixels, not
                // triangles: 68.9% of triangles are clip=1x1 (one pixel each) while the 576x416
                // quad covers 239,616. A triangle-weighted mean answers a question about the mesh,
                // not about what is visible (rule mCCcxxvii).
                // S12.2045: WEIGHT BY TRUE TRIANGLE AREA, NOT THE BOUNDING BOX.
                // clipArea = clipW*clipH is a BBOX, and for a thin diagonal sliver (e.g. the
                // clip=1x416 sample) it vastly exceeds real coverage -- so the pixel weighting was
                // over-counting exactly the slivers whose density is highest. This is the same
                // bbox-for-area error as the px/texel measure itself (S12.2044), one level up in
                // the same probe. sArea is the real screen-space triangle area, already computed;
                // cap it by the bbox so an off-screen triangle cannot be weighted beyond what the
                // scissor allows.
                const double wArea = (sArea < clipArea) ? sArea : clipArea;
                s_px[bi].fetch_add((unsigned long long)wArea, std::memory_order_relaxed);
                // S12.2039: ATTRIBUTE THE MAGNIFIED PIXELS TO A TEXTURE.
                // 91.4% of covered pixels are drawn at >=6 px/texel, but "magnified" is only a
                // DEFECT if the texture had detail to give. A legitimately low-res background
                // would look identical here. Record which tbp0 the magnified pixels come from,
                // weighted by coverage, so the answer is per-texture rather than per-frame.
                if (bi >= 4u)
                {
                    static std::atomic<uint32_t> s_tb[12];
                    static std::atomic<unsigned long long> s_tpx[12];
                    const uint32_t tb = state.context.tex0.tbp0;
                    const double wA = (sArea < clipArea) ? sArea : clipArea;
                    for (unsigned z = 0u; z < 12u; ++z)
                    {
                        uint32_t cur = s_tb[z].load(std::memory_order_relaxed);
                        if (cur == tb)
                        { s_tpx[z].fetch_add((unsigned long long)wA,
                                             std::memory_order_relaxed); break; }
                        if (cur == 0u)
                        {
                            uint32_t expect = 0u;
                            if (s_tb[z].compare_exchange_strong(expect, tb,
                                                                std::memory_order_relaxed))
                            { s_tpx[z].fetch_add((unsigned long long)wA,
                                                 std::memory_order_relaxed); break; }
                        }
                    }
                    static std::atomic<unsigned long long> s_tn{0ull};
                    if ((s_tn.fetch_add(1ull, std::memory_order_relaxed) + 1ull) % 20000ull == 0ull)
                    {
                        std::fprintf(stderr, "[jointdens] MAGNIFIED px by tbp0:");
                        for (unsigned z = 0u; z < 12u; ++z)
                        {
                            const uint32_t tb2 = s_tb[z].load(std::memory_order_relaxed);
                            if (tb2 == 0u) continue;
                            std::fprintf(stderr, " %u:%llu", tb2,
                                         s_tpx[z].load(std::memory_order_relaxed));
                        }
                        std::fprintf(stderr, " | texW=%u texH=%u%c",
                                     (unsigned)state.textureWidth, (unsigned)state.textureHeight, 10);
                        std::fflush(stderr);
                    }
                }
                const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                if ((k % 20000ull) == 0ull)   // S12.2034: triangle-scale period, not texel-scale
                {
                    static const char *kN[6] = {"<0.5", "0.5-1.5", "1.5-3", "3-6", "6-15", ">=15"};
                    unsigned long long tot = 0ull;
                    for (unsigned z = 0u; z < 6u; ++z)
                        tot += s_px[z].load(std::memory_order_relaxed);
                    std::fprintf(stderr, "[jointdens] n=%llu BY-TRIANGLE:", k);
                    for (unsigned z = 0u; z < 6u; ++z)
                        std::fprintf(stderr, " %s:%llu", kN[z], s_b[z].load(std::memory_order_relaxed));
                    std::fprintf(stderr, " | BY-PIXEL(%%):", 0);
                    for (unsigned z = 0u; z < 6u; ++z)
                    {
                        const unsigned long long pv = s_px[z].load(std::memory_order_relaxed);
                        std::fprintf(stderr, " %s:%.1f", kN[z],
                                     tot ? (100.0 * (double)pv / (double)tot) : 0.0);
                    }
                    std::fprintf(stderr,
                                 " | skipped=%llu | now clip=%.0fx%.0f texSpan=%.1f pxSpan=%.1f"
                                 " -> %.2f px/texel (area-based; span-based would be %.2f)%c",
                                 s_skip.load(std::memory_order_relaxed), clipW, clipH,
                                 texSpan, pxSpan,
                                 (pxPerTexelArea > 0.0) ? pxPerTexelArea : (pxSpan / texSpan),
                                 pxSpan / texSpan, 10);
                    std::fflush(stderr);
                }
            }
        }
    }

    float denom = (fy1 - fy2) * (fx0 - fx2) + (fx2 - fx1) * (fy0 - fy2);
    if (std::fabs(denom) < 0.001f)
        return;

    const float winding = (denom < 0.0f) ? -1.0f : 1.0f;
    const float invAbsDenom = 1.0f / std::fabs(denom);
    constexpr float kEdgeEpsilon = 1.0e-4f;

    // 12.2265: clamp this scanline range to the worker band. Single-threaded the band is
    // INT_MIN/INT_MAX and both folds vanish.
    const int bandLo2 = std::max(minY, GSBand::t_bandY0);
    const int bandHi2 = std::min(maxY, GSBand::t_bandY1);
    {   // 12.2293: span-loop timer
    std::chrono::steady_clock::time_point _sp0 = std::chrono::steady_clock::now();
    struct SpanT { std::chrono::steady_clock::time_point &t; ~SpanT() {
        GSInternal::g_spanNs.fetch_add((unsigned long long)
            std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - t).count(), std::memory_order_relaxed); } } _spt{_sp0};
    // 12.2519: the triangle span loop, previously folded into "tri setup".
    GSProf::Marker _gsmTSpan(GSProf::enabled() ? GSProf::kTriSpan : GSProf::kIdle);
    for (int y = bandLo2; y <= bandHi2; ++y)
    {
        static const float s_pixOfs = []() -> float {
            const char *e = std::getenv("PS2X_PIXOFS");
            return e ? static_cast<float>(std::atof(e)) : 0.5f;
        }();
        float py = static_cast<float>(y) + s_pixOfs;
        // 12.2295: clamp to the worker x-band (INT_MIN/INT_MAX when banding by y or N=1).
        const int bx2 = std::max(minX, GSBand::t_bandX0);
        const int bX2 = std::min(maxX, GSBand::t_bandX1);
        for (int x = bx2; x <= bX2; ++x)
        {
            float px = static_cast<float>(x) + s_pixOfs;

            float w0 = (((fy1 - fy2) * (px - fx2) + (fx2 - fx1) * (py - fy2)) * winding) * invAbsDenom;
            float w1 = (((fy2 - fy0) * (px - fx2) + (fx0 - fx2) * (py - fy2)) * winding) * invAbsDenom;
            float w2 = 1.0f - w0 - w1;

            if (w0 < -kEdgeEpsilon || w1 < -kEdgeEpsilon || w2 < -kEdgeEpsilon)
                continue;

            double z = v0.z * w0 + v1.z * w1 + v2.z * w2;

            uint8_t r, g, b, a;
            if (state.prim.iip)
            {
                r = clampU8(static_cast<int>(v0.r * w0 + v1.r * w1 + v2.r * w2));
                g = clampU8(static_cast<int>(v0.g * w0 + v1.g * w1 + v2.g * w2));
                b = clampU8(static_cast<int>(v0.b * w0 + v1.b * w1 + v2.b * w2));
                a = clampU8(static_cast<int>(v0.a * w0 + v1.a * w1 + v2.a * w2));
            }
            else
            {
                r = v2.r;
                g = v2.g;
                b = v2.b;
                a = v2.a;
            }

            if (state.prim.tme)
            {
                float is, it, iq;
                uint16_t iu, iv;
                if (state.prim.fst)
                {
                    iu = static_cast<uint16_t>(v0.u * w0 + v1.u * w1 + v2.u * w2);
                    iv = static_cast<uint16_t>(v0.v * w0 + v1.v * w1 + v2.v * w2);
                    is = 0.0f;
                    it = 0.0f;
                    iq = 1.0f;
                }
                else
                {
                    // The GS DDA interpolates the homogeneous S, T and Q
                    // values. Texel coordinates are calculated from S/Q and
                    // T/Q only after interpolation.
                    is = v0.s * w0 + v1.s * w1 + v2.s * w2;
                    it = v0.t * w0 + v1.t * w1 + v2.t * w2;
                    iq = v0.q * w0 + v1.q * w1 + v2.q * w2;
                    iu = 0;
                    iv = 0;
                }

                uint32_t texel = SampleTexture(state, is, it, iq, iu, iv);
                // S12.1579: DOES THE TEXTURE FETCH ACTUALLY VARY? 99.3% of triangles are textured,
                // filtered, bound to >=128px textures with ~5 texels per pixel and badQ=0, yet the
                // frame has no detail finer than 16 pixels. Either the fetch returns a near-constant
                // (flat GS memory, dead CLUT, quantised address) or the detail is lost later.
                // Measure it directly: how often does the texel CHANGE between adjacent pixels of
                // the same scanline, and what formats are in play.
                {
                    static const bool s_tv = [] {
                        const char *e = std::getenv("PS2X_TEXVAR");
                        return e != nullptr && e[0] != '0';
                    }();
                    if (s_tv)
                    {
                        static unsigned long long s_px = 0ull, s_chg = 0ull;
                        static uint32_t s_prev = 0u;
                        static unsigned long long s_psm[64] = {};
                        static unsigned long long s_cld[8] = {};
                        static unsigned long long s_zero = 0ull;
                        ++s_px;
                        if (texel != s_prev) ++s_chg;
                        if (texel == 0u) ++s_zero;
                        s_prev = texel;
                        ++s_psm[state.context.tex0.psm & 63u];
                        ++s_cld[state.context.tex0.cld & 7u];
                        if ((s_px % 2000000ull) == 0ull)
                        {
                            std::fprintf(stderr,
                                "\n[texvar] pixels=%llu **changedVsPrev=%llu (%.2f%%)** zeroTexels=%llu\n"
                                "[texvar] psm:", s_px, s_chg, 100.0 * (double)s_chg / (double)s_px, s_zero);
                            for (unsigned k = 0u; k < 64u; ++k)
                                if (s_psm[k]) std::fprintf(stderr, " 0x%02X=%llu", k, s_psm[k]);
                            std::fprintf(stderr, " | cld:");
                            for (unsigned k = 0u; k < 8u; ++k)
                                if (s_cld[k]) std::fprintf(stderr, " %u=%llu", k, s_cld[k]);
                            std::fprintf(stderr, "\n");
                            std::fflush(stderr);
                        }
                    }
                }

                uint8_t tr = static_cast<uint8_t>(texel & 0xFF);
                uint8_t tg = static_cast<uint8_t>((texel >> 8) & 0xFF);
                uint8_t tb = static_cast<uint8_t>((texel >> 16) & 0xFF);
                uint8_t ta = static_cast<uint8_t>((texel >> 24) & 0xFF);

                const auto &tex = ctx.tex0;
                const uint8_t shadeR = r;
                const uint8_t shadeG = g;
                const uint8_t shadeB = b;
                const uint8_t shadeA = a;
                const TextureCombineResult color = combineTexture(tex, shadeR, shadeG, shadeB, shadeA, tr, tg, tb, ta);
                // S12.1590: THE LAST UNMEASURED STAGE. Every input to this combine is now measured
                // correct -- texel data, swizzle, CLUT data, CLUT read, coordinates, dimensions,
                // presenter -- and [texvar] measures 27% of adjacent pixels receiving a DIFFERENT
                // texel, while the frame shows a 0.1-0.3% edge rate. So variance is destroyed here
                // or downstream. Compare the variance of the TEXEL against the variance of the
                // FRAGMENT over the same pixels: if the texel moves and the fragment does not,
                // MODULATE is the defect.
                {
                    static const bool s_mv = [] {
                        const char *e = std::getenv("PS2X_MODVAR");
                        return e != nullptr && e[0] != '0';
                    }();
                    if (s_mv)
                    {
                        static unsigned long long s_n = 0ull, s_texChg = 0ull, s_fragChg = 0ull;
                        static unsigned long long s_shadeChg = 0ull, s_texSum = 0ull, s_fragSum = 0ull;
                        static uint32_t s_pTex = 0u, s_pFrag = 0u, s_pShade = 0u;
                        // S12.1599: the render target floors at luma 68 because no scene pass
                        // writes a darker fragment. MODULATE was measured preserving VARIANCE and
                        // never LEVEL. Histogram the three quantities as independent distributions:
                        // texel, shade (vertex colour) and fragment. Whichever floors high is the
                        // one carrying the pedestal.
                        static unsigned s_tLo = 255u, s_sLo = 255u, s_fLo = 255u;
                        static unsigned s_tHi = 0u, s_sHi = 0u, s_fHi = 0u;
                        static unsigned long long s_tSum = 0ull, s_sSum = 0ull, s_fSum = 0ull;
                        static unsigned long long s_tDark = 0ull, s_sDark = 0ull, s_fDark = 0ull;
                        const uint32_t texRGB = (uint32_t)tr | ((uint32_t)tg << 8) | ((uint32_t)tb << 16);
                        const uint32_t fragRGB = (uint32_t)color.r | ((uint32_t)color.g << 8) | ((uint32_t)color.b << 16);
                        const uint32_t shadeRGB = (uint32_t)shadeR | ((uint32_t)shadeG << 8) | ((uint32_t)shadeB << 16);
                        ++s_n;
                        if (texRGB != s_pTex) ++s_texChg;
                        if (fragRGB != s_pFrag) ++s_fragChg;
                        if (shadeRGB != s_pShade) ++s_shadeChg;
                        s_texSum += (unsigned)((tr > s_pTex % 256u) ? tr - (s_pTex % 256u) : (s_pTex % 256u) - tr);
                        s_fragSum += (unsigned)((color.r > s_pFrag % 256u) ? color.r - (s_pFrag % 256u) : (s_pFrag % 256u) - color.r);
                        {
                            const unsigned lt = (299u*tr + 587u*tg + 114u*tb) / 1000u;
                            const unsigned ls = (299u*shadeR + 587u*shadeG + 114u*shadeB) / 1000u;
                            const unsigned lf = (299u*color.r + 587u*color.g + 114u*color.b) / 1000u;
                            if (lt < s_tLo) s_tLo = lt; if (lt > s_tHi) s_tHi = lt; s_tSum += lt;
                            if (ls < s_sLo) s_sLo = ls; if (ls > s_sHi) s_sHi = ls; s_sSum += ls;
                            if (lf < s_fLo) s_fLo = lf; if (lf > s_fHi) s_fHi = lf; s_fSum += lf;
                            if (lt < 32u) ++s_tDark; if (ls < 32u) ++s_sDark; if (lf < 32u) ++s_fDark;
                        }
                        s_pTex = texRGB; s_pFrag = fragRGB; s_pShade = shadeRGB;
                        if ((s_n % 20000000ull) == 0ull)
                        {
                            std::fprintf(stderr,
                                "\n[modvar] px=%llu | **texelChanged=%.2f%%** shadeChanged=%.2f%%"
                                " **fragChanged=%.2f%%** | meanAbsDeltaR: texel=%.3f frag=%.3f | tfx=%u tcc=%u\n",
                                s_n, 100.0*(double)s_texChg/(double)s_n, 100.0*(double)s_shadeChg/(double)s_n,
                                100.0*(double)s_fragChg/(double)s_n,
                                (double)s_texSum/(double)s_n, (double)s_fragSum/(double)s_n,
                                (unsigned)tex.tfx, (unsigned)tex.tcc);
                            std::fprintf(stderr,
                                "[modvar]   **texel  luma[%3u..%3u avg%3llu] dark<32=%.2f%%**\n"
                                "[modvar]   **shade  luma[%3u..%3u avg%3llu] dark<32=%.2f%%**\n"
                                "[modvar]   **frag   luma[%3u..%3u avg%3llu] dark<32=%.2f%%**\n",
                                s_tLo, s_tHi, s_tSum / s_n, 100.0*(double)s_tDark/(double)s_n,
                                s_sLo, s_sHi, s_sSum / s_n, 100.0*(double)s_sDark/(double)s_n,
                                s_fLo, s_fHi, s_fSum / s_n, 100.0*(double)s_fDark/(double)s_n);
                            std::fflush(stderr);
                        }
                    }
                }

                r = color.r;
                g = color.g;
                b = color.b;
                a = color.a;
            }

            const uint8_t fog = clampU8(static_cast<int>(v0.fog * w0 + v1.fog * w1 + v2.fog * w2));
            // ===== PLAN 12.2088: CLAMP INTERPOLATED Z BEFORE THE UNSIGNED CAST. =====
            // z is a double from barycentric interpolation (v0.z*w0 + v1.z*w1 + v2.z*w2). A
            // negative result cast to u32 is UNDEFINED BEHAVIOUR and in practice lands near 2^32:
            // [zwrite] measured maxZ=4,294,967,280 = 0xFFFFFFF0 = -16 reinterpreted, written into a
            // 24-bit PSMZ24 surface whose ceiling is 0xFFFFFF. Such a value wins every GEQUAL
            // comparison and is then stored at near-max, poisoning that pixel permanently.
            const double zc = (z < 0.0) ? 0.0 : ((z > 4294967295.0) ? 4294967295.0 : z);
            // ===== PLAN 12.2105: FLOOR THE DEPTH WRITE, DO NOT ROUND IT. =====
            // PCSX2 2.8 (PR #13795, "GS/HW: Floor depth writes to improve Z testing"):
            //   "On the PlayStation 2, only integer depth is available. On PC GPUs, interpolating
            //    primitives produces a sliding scale of decimal values, which can cause depth
            //    tests to fail when they shouldn't. Flooring the depth write values gets rid of
            //    these false failures and fixes Z-fighting across a ton of games."
            // This code added +0.5, i.e. round-half-up. On two coplanar surfaces the same physical
            // depth can then land one integer apart depending on sub-pixel position, and under
            // ZTST=GEQUAL the later fragment loses. 12.2104 measured 96% rejection on depth-tested
            // material at ~80x overdraw, which is exactly the regime where this bites hardest.
            // static_cast<u32> truncates toward zero, which for a clamped non-negative value IS
            // floor -- so the fix is simply to drop the +0.5.
            WritePixel(state, x, y, static_cast<u32>(zc), r, g, b, a, fog);
        }
    }
    }
}

void GSCpuBackend::DrawLine(const GSPrimitiveBatch &batch)
{
    const GSDrawState &state = batch.state;
    const GSVertex &v0 = batch.vertices[0];
    const GSVertex &v1 = batch.vertices[1];
    const auto &ctx = state.context;

    int ofx = ctx.xyoffset.ofx >> 4;
    int ofy = ctx.xyoffset.ofy >> 4;

    int x0 = static_cast<int>(v0.x) - ofx;
    int y0 = static_cast<int>(v0.y) - ofy;
    int x1 = static_cast<int>(v1.x) - ofx;
    int y1 = static_cast<int>(v1.y) - ofy;

    int dx = std::abs(x1 - x0);
    int dy = -std::abs(y1 - y0);
    int sx = (x0 < x1) ? 1 : -1;
    int sy = (y0 < y1) ? 1 : -1;
    int err = dx + dy;

    int totalSteps = std::max(std::abs(x1 - x0), std::abs(y1 - y0));
    if (totalSteps == 0)
        totalSteps = 1;
    int step = 0;

    for (;;)
    {
        float t = static_cast<float>(step) / static_cast<float>(totalSteps);
        uint8_t r, g, b, a;
        if (state.prim.iip)
        {
            r = clampU8(static_cast<int>(v0.r + (v1.r - v0.r) * t));
            g = clampU8(static_cast<int>(v0.g + (v1.g - v0.g) * t));
            b = clampU8(static_cast<int>(v0.b + (v1.b - v0.b) * t));
            a = clampU8(static_cast<int>(v0.a + (v1.a - v0.a) * t));
        }
        else
        {
            r = v1.r;
            g = v1.g;
            b = v1.b;
            a = v1.a;
        }

        double z = (v0.z + (v1.z - v0.z) * t);
        const uint8_t fog = clampU8(static_cast<int>(v0.fog + (v1.fog - v0.fog) * t));
        // 12.2270: DrawLine walks Bresenham, not a scanline range, so the 12.2265 loop clamps do
        // not reach it. Unclamped, every band worker would write EVERY pixel of the line -- N
        // duplicate writes, and with blending enabled that is N accumulations, not a redundant
        // store. Filter per pixel instead; a line is at most a few hundred pixels so the branch is
        // free relative to WritePixel.
        if (y0 >= GSBand::t_bandY0 && y0 <= GSBand::t_bandY1)
            WritePixel(state, x0, y0, static_cast<u32>(z), r, g, b, a, fog);

        if (x0 == x1 && y0 == y1)
            break;

        int e2 = 2 * err;
        if (e2 >= dy)
        {
            err += dy;
            x0 += sx;
        }
        if (e2 <= dx)
        {
            err += dx;
            y0 += sy;
        }
        ++step;
    }
}

void GSCpuBackend::BeginTransfer(const GSTransferCommand &command)
{
    std::lock_guard<std::mutex> lock(m_mutex);
    m_transfer = command;
    m_transferState.x = command.trxpos.dsax;
    m_transferState.y = command.trxpos.dsay;
    m_transferState.totalPixels = static_cast<uint32_t>(command.trxreg.rrw) * static_cast<uint32_t>(command.trxreg.rrh);
    m_transferState.copiedPixels = 0u;
    m_transferState.direction = command.direction;
    m_transferState.localToHostPendingBytes = 0u;

    // ===== PLAN 12.1900: WHICH TRANSFER DIRECTIONS DOES THE GUEST ACTUALLY REQUEST? =====
    // 12.1899 established l2l == 0 by two independent counters, and the dispatch just below is
    // correct (direction 2 -> PerformLocalToLocalTransfer). So either the guest never issues
    // TRXDIR=2, or direction never arrives here as 2. Census every direction at this single entry
    // point: 0=host->local, 1=local->host, 2=local->local. If 2 never appears, the game is not
    // asking for the display copy and the cause is upstream of the GS entirely.
    {
        static uint64_t s_dir[4] = {};
        static uint64_t s_dirN = 0ull;
        if (command.direction < 4u) ++s_dir[command.direction];
        if (++s_dirN <= 4ull || (s_dirN % 2000ull) == 0ull)
            std::fprintf(stderr, "%c[trxdir] n=%llu  host->local=%llu local->host=%llu"
                         " LOCAL->LOCAL=%llu other=%llu", 10,
                         (unsigned long long)s_dirN, (unsigned long long)s_dir[0],
                         (unsigned long long)s_dir[1], (unsigned long long)s_dir[2],
                         (unsigned long long)s_dir[3]);
    }
    if (command.direction == 2u)
        PerformLocalToLocalTransfer();
    else if (command.direction == 1u)
        PerformLocalToHostTransfer();
}

// 12.1836a: set by whichever route in gs_frontend.cpp reaches processImageData.

static const bool g_upFast = [] {
    const char *e = std::getenv("PS2X_UPFAST");
    return e != nullptr && e[0] != '0';
}();
void GSCpuBackend::UploadImage(const uint8_t *data, uint32_t sizeBytes)
{
    // 12.2522: kTransfer was declared in the GSProf enum and never placed. 12.2519 named exactly
    // this defect ("an enum entry that reads as a measured zero"), fixed three of the five,
    // and left these two -- so their time fell into idle/other, which 12.2519 then read as
    // "everything not GS". The bucket it trusted was the bucket its own omission filled.
    GSProf::Marker _gsm(GSProf::enabled() ? GSProf::kTransfer : GSProf::kIdle);
    GSInternal::WrCatScope wrcat_(GSInternal::WR_UPLOAD); // Ã‚Â§12.1286
    // ===== PLAN 12.1831: IS THE UPLOAD *SOURCE* ALREADY MAGENTA? =====
    // 12.1830 closed the chain: 14560 is populated by UPLOAD (lastProducer=upload x69), the store
    // is lossless (12.1826, 0 mismatches / 1.08e9), the combine is transparent (12.1828, out==texel
    // off by one), so the magenta is present when the upload writes it. The one end never measured
    // is the SOURCE -- the bytes the guest hands to this transfer.
    // Histogram the source buffer here, before any unpacking:
    //   source already magenta  =>  the guest data or the DMA that fetched it is at fault
    //   source sane             =>  the unpack between here and the store corrupts it
    // Interpreted as 32-bit little-endian RGBA, matching the psm=0 (PSMCT32) the census reports
    // for 14560 -- but the raw first bytes are printed too, so the interpretation can be checked.
    if (data != nullptr && sizeBytes >= 16u)
    {
        static const bool s_us = [] {
            const char *e = std::getenv("PS2X_UPSRC");
            return e != nullptr && e[0] != 0x30;
        }();
        if (s_us)
        {
            static uint64_t s_n = 0ull, s_px = 0ull, s_mag = 0ull, s_zero = 0ull;
            // 12.1837: per-route split. Both routes are live, so a global magenta count cannot
            // say which delivers it. Keyed on the tag pointer, which is a string literal per site.
            static uint64_t s_magNat = 0ull, s_pxNat = 0ull, s_magPkt = 0ull, s_pxPkt = 0ull;
            // 12.1840: also split by PACKET SOURCE. 12.1839 showed the magenta follows the data,
            // not the parser, so the route split named the wrong thing; this asks which of the four
            // arbiter feeds carries it. Tension to resolve: pkt=rdram dominates by count, yet 12.1834
            // found FF00FF80 nowhere in guest RAM.
            static uint64_t s_magRd = 0ull, s_pxRd = 0ull, s_magCh = 0ull, s_pxCh = 0ull;
            const uint32_t nPx = sizeBytes / 4u;
            uint64_t magThis = 0ull;
            for (uint32_t q = 0; q < nPx; ++q)
            {
                const uint8_t r = data[q * 4u], g = data[q * 4u + 1u], b = data[q * 4u + 2u];
                if (g == 0u && r > 0u && b > 0u) { ++s_mag; ++magThis; }
                if ((r | g | b) == 0u) ++s_zero;
            }
            s_px += nPx;
            {
                const bool nat = (g_ps2GifRoute != nullptr && g_ps2GifRoute[0] == 0x6E);   // "native-unlocked"
                const bool ch = (g_ps2PktSrc != nullptr && g_ps2PktSrc[0] == 0x63);      // "chaindata-host"
                if (ch) { s_magCh += magThis; s_pxCh += nPx; } else { s_magRd += magThis; s_pxRd += nPx; }
                if (nat) { s_magNat += magThis; s_pxNat += nPx; }
                else      { s_magPkt += magThis; s_pxPkt += nPx; }
            }
            if ((++s_n % 200ull) == 0ull)
            {
                // 12.1835: print the POINTER. 12.1834 showed FF00FF80 does not exist anywhere in
            // guest RAM, so `data` is not pointing into it -- and a host const uint8_t* proves
            // only that bytes exist somewhere. Comparing this against the rdram and scratchpad
            // bases (printed once by [membase]) names the region in one subtraction.
            std::printf("\n[upsrc] route=%s entry=%s pkt=%s src=%p uploads %llu pixels %llu | source-magenta %llu (%.1f%%)"
                            " | source-zero %llu (%.1f%%) | first16 %02X%02X%02X%02X %02X%02X%02X%02X"
                            " %02X%02X%02X%02X %02X%02X%02X%02X",
                            ps2SafeTag(g_ps2GifRoute), ps2SafeTag(g_ps2UpEntry), ps2SafeTag(g_ps2PktSrc),
                            (const void *)data, (unsigned long long)s_n, (unsigned long long)s_px,
                            (unsigned long long)s_mag, 100.0 * s_mag / (double)(s_px ? s_px : 1ull),
                            (unsigned long long)s_zero, 100.0 * s_zero / (double)(s_px ? s_px : 1ull),
                            data[0], data[1], data[2], data[3], data[4], data[5], data[6], data[7],
                            data[8], data[9], data[10], data[11], data[12], data[13], data[14],
                            data[15]);
                std::printf("\n[upsrc]   by route: native-unlocked %.1f%% magenta of %llu px |"
                            " gifpkt-offset %.1f%% of %llu px",
                            100.0 * s_magNat / (double)(s_pxNat ? s_pxNat : 1ull),
                            (unsigned long long)s_pxNat,
                            100.0 * s_magPkt / (double)(s_pxPkt ? s_pxPkt : 1ull),
                            (unsigned long long)s_pxPkt);
                std::printf("\n[upsrc]   by pkt-src: chaindata-host %.1f%% magenta of %llu px |"
                            " rdram %.1f%% of %llu px",
                            100.0 * s_magCh / (double)(s_pxCh ? s_pxCh : 1ull), (unsigned long long)s_pxCh,
                            100.0 * s_magRd / (double)(s_pxRd ? s_pxRd : 1ull), (unsigned long long)s_pxRd);
                std::fflush(stdout);
            }
        }
    }
    std::lock_guard<std::mutex> lock(m_mutex);

    // Ãƒâ€šÃ‚Â§12.1172: WHY DOES TEXTURE DATA NEVER REACH VRAM?
    //
    // Every texture page in the run reads 100.0% black across billions of samples, while the
    // render target (the one surface written by DRAWING rather than by upload) has content. The
    // guest DOES issue host->local transfers to exactly those pages. So the upload path completes
    // without depositing pixels -- and this function has TWO early returns that would do that
    // silently, plus a completion step that sets direction=3 ("deactivated"), which is precisely
    // the TRXDIR=3 seen in the GS history next to `copied=16384/0` (a ZERO total).
    // Report WHICH guard rejects the data instead of inferring it.
    {
        static const bool s_ul = [] {
            const char *e = std::getenv("PS2X_UPLOADWATCH");
            return e != nullptr && e[0] != '0';
        }();
        if (s_ul)
        {
            static std::atomic<uint32_t> s_n{0u}, s_rejDir{0u}, s_rejGeom{0u}, s_ok{0u};
            const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
            const bool badDir = (!data || sizeBytes == 0u || !m_vram || m_transferState.direction != 0u);
            const bool badGeom = !badDir && (m_transfer.trxreg.rrw == 0u || m_transfer.trxreg.rrh == 0u ||
                                             m_transferState.totalPixels == 0u);
            if (badDir) s_rejDir.fetch_add(1u, std::memory_order_relaxed);
            else if (badGeom) s_rejGeom.fetch_add(1u, std::memory_order_relaxed);
            else s_ok.fetch_add(1u, std::memory_order_relaxed);

            // Ã‚Â§12.1175: EXHAUSTIVE per-destination tally. The sampled print below (k<=12 || k%500)
            // is fine for spotting shapes but CANNOT establish "page 15488 is never uploaded" --
            // absence in a sample is not absence in the run, and that mistake has cost this
            // session five retractions. Every accepted upload is counted here, unsampled, so the
            // claim can be settled either way.
            if (!badDir && !badGeom)
            {
                struct DstStat { uint32_t dbp; uint32_t dbw; uint32_t psm; uint64_t calls; uint64_t bytes; };
                static DstStat s_dst[48] = {};
                static uint32_t s_dstCount = 0u;
                DstStat *d = nullptr;
                for (uint32_t i = 0u; i < s_dstCount; ++i)
                    if (s_dst[i].dbp == m_transfer.bitbltbuf.dbp && s_dst[i].dbw == m_transfer.bitbltbuf.dbw)
                    { d = &s_dst[i]; break; }
                if (d == nullptr && s_dstCount < 48u)
                {
                    d = &s_dst[s_dstCount++];
                    d->dbp = m_transfer.bitbltbuf.dbp;
                    d->dbw = m_transfer.bitbltbuf.dbw;
                    d->psm = m_transfer.bitbltbuf.dpsm;
                }
                if (d != nullptr) { ++d->calls; d->bytes += sizeBytes; }
                static uint32_t s_dumpEvery = 0u;
                if ((++s_dumpEvery % 4000u) == 0u)
                {
                    std::fprintf(stderr, "\n[uploaddst] --- EXHAUSTIVE per-destination tally (%u distinct) ---\n",
                                 s_dstCount);
                    for (uint32_t i = 0u; i < s_dstCount; ++i)
                        std::fprintf(stderr, "    dbp=%-6u dbw=%-3u psm=%-3u calls=%-8llu bytes=%llu\n",
                                     s_dst[i].dbp, s_dst[i].dbw, s_dst[i].psm,
                                     (unsigned long long)s_dst[i].calls,
                                     (unsigned long long)s_dst[i].bytes);
                }
            }
            if (k <= 12u || (k % 500u) == 0u)
                std::fprintf(stderr,
                             "\n[upload] k=%u ok=%u rejDir=%u rejGeom=%u | size=%u dir=%u "
                             "rrw=%u rrh=%u total=%u copied=%u dbp=%u dbw=%u dpsm=%u %s\n",
                             k, s_ok.load(), s_rejDir.load(), s_rejGeom.load(),
                             sizeBytes, m_transferState.direction,
                             m_transfer.trxreg.rrw, m_transfer.trxreg.rrh,
                             m_transferState.totalPixels, m_transferState.copiedPixels,
                             m_transfer.bitbltbuf.dbp, m_transfer.bitbltbuf.dbw,
                             m_transfer.bitbltbuf.dpsm,
                             badDir ? "<<< REJECTED (direction/data)" :
                             badGeom ? "<<< REJECTED (geometry/total=0)" : "accepted");
            // ÃƒÂ¢Ã‚Â­Ã‚Â AND IS THE PAYLOAD ITSELF NON-ZERO? 26,748 uploads are ACCEPTED and target exactly
            // the pages that sample 100% black, with addressing that matches the sampler. So either
            // the write misses, or the BYTES ARE ALREADY ZERO when they arrive -- which would move
            // the defect upstream to asset load/decompression, not the GS at all. Counted here so
            // the two are never conflated again.
            if (!badDir && !badGeom && data != nullptr)
            {
                uint32_t nz = 0u;
                const uint32_t look = (sizeBytes < 4096u) ? sizeBytes : 4096u;
                for (uint32_t i = 0u; i < look; ++i)
                    if (data[i] != 0u) ++nz;
                static std::atomic<uint32_t> s_pk{0u}, s_allZero{0u};
                const uint32_t pk = s_pk.fetch_add(1u, std::memory_order_relaxed) + 1u;
                if (nz == 0u) s_allZero.fetch_add(1u, std::memory_order_relaxed);
                if (pk <= 10u || (pk % 500u) == 0u)
                    std::fprintf(stderr,
                                 "    [payload] pk=%u allZeroUploads=%u | first %u bytes: nonZero=%u (%.1f%%) dbp=%u\n",
                                 pk, s_allZero.load(), look, nz,
                                 100.0 * (double)nz / (double)(look ? look : 1u),
                                 m_transfer.bitbltbuf.dbp);
            }
        }
    }

    if (!data || sizeBytes == 0u || !m_vram || m_transferState.direction != 0u)
        return;
    if (m_transfer.trxreg.rrw == 0u || m_transfer.trxreg.rrh == 0u || m_transferState.totalPixels == 0u)
        return;

    // Ã‚Â§12.1193: the UPLOAD side of the same identity check -- log this backend instance and its
    // m_vram. Compared against the [vramid] SAMPLER line, identical pointers kill the
    // "two buffers" hypothesis outright; different pointers explain every measurement since Ã‚Â§12.1172.
    {
        static const bool s_id = [] {
            const char *e = std::getenv("PS2X_VRAMID");
            return e != nullptr && e[0] != '0';
        }();
        if (s_id)
        {
            static std::atomic<uint32_t> s_k{0u};
            if (s_k.fetch_add(1u, std::memory_order_relaxed) < 3u)
                std::fprintf(stderr, "\n[vramid] UPLOADER this=%p m_vram=%p dbp=%u\n",
                             (const void *)this, (const void *)m_vram, m_transfer.bitbltbuf.dbp);
        }
        // Ã‚Â§12.1194: stamp the UPLOAD side of the shared ordering sequence.
        static const bool s_ord = [] {
            const char *e = std::getenv("PS2X_ORDER");
            return e != nullptr && e[0] != '0';
        }();
        if (s_ord)
        {
            const uint64_t seq = GSInternal::g_gsSeq.fetch_add(1ull, std::memory_order_relaxed);
            GSInternal::PageOrder &po = GSInternal::orderSlot(m_transfer.bitbltbuf.dbp);
            if (po.firstUpload == 0ull) po.firstUpload = seq;
            ++po.uploads;
        }
    }


    // ===== PLAN 12.1850: THE RAW dbw, BEFORE THE CLAMP. =====
    // Three independent audits converged on this line. The census reports the CLAMPED width, and
    // `std::max(dbw, 1u)` turns a raw dbw of ZERO into a reported 1. So "the magenta fill has
    // dbw=1" may not describe a 64-texel-wide transfer at all -- it may be an image applied
    // against a BITBLTBUF THAT WAS NEVER SET FOR IT, which is a completely different bug with a
    // completely different fix.
    //   raw dbw == 1  => a real, narrow transfer the guest asked for. Look at the guest.
    //   raw dbw == 0  => a stale/unset transfer descriptor. Look at the VIF1 pending-image state
    //                    (12.1849 audit item D) and at bare-pixel payloads parsed as GIF tags.
    // Printed on TRANSITION of the raw width, so the LAST upload before the switch and the FIRST
    // one after it both appear -- that boundary is the event to explain, because dbw=4 traffic
    // stops permanently there and never resumes.
    if (m_transfer.bitbltbuf.dbp == 14560u)
    {
        static std::atomic<uint64_t> s_ubSeq{0ull};
        static std::atomic<uint32_t> s_ubLast{0xFFFFFFFFu};
        static std::atomic<uint32_t> s_ubShown{0u};
        const uint64_t sq = s_ubSeq.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        const uint32_t raw = m_transfer.bitbltbuf.dbw;
        const uint32_t prev = s_ubLast.exchange(raw, std::memory_order_relaxed);
        static std::atomic<uint64_t> s_ubNarrow{0ull};
        const bool narrow = (raw == 1u);
        const uint64_t nth = narrow ? (s_ubNarrow.fetch_add(1ull, std::memory_order_relaxed) + 1ull) : 0ull;
        // every one of the first 40 narrow uploads, plus every width transition
        const bool show = (raw != prev) || (narrow && nth <= 40ull);
        if (show && s_ubShown.fetch_add(1u, std::memory_order_relaxed) < 64u)
        {
            const char *psrc = g_ps2PktSrc ? g_ps2PktSrc : "(null)";
            const char *prt = g_ps2GifRoute ? g_ps2GifRoute : "(null)";
            std::fprintf(stderr,
                         "%c[upbound] #%llu dbp=14560 RAWdbw=%u (prev %u, clamped %u) dpsm=%u "
                         "rrw=%u rrh=%u dsax=%u dsay=%u totalPix=%u copied=%u path=%u src=%s route=%s srcPhys=0x%08X nth=%llu",
                         10, (unsigned long long)sq, raw, prev,
                         (unsigned)std::max<uint32_t>(raw, 1u),
                         (unsigned)m_transfer.bitbltbuf.dpsm,
                         (unsigned)m_transfer.trxreg.rrw, (unsigned)m_transfer.trxreg.rrh,
                         (unsigned)m_transfer.trxpos.dsax, (unsigned)m_transfer.trxpos.dsay,
                         (unsigned)m_transferState.totalPixels,
                         (unsigned)m_transferState.copiedPixels,
                         (unsigned)g_gifCurrentPath.load(std::memory_order_relaxed), psrc, prt,
                         (unsigned)g_ps2PktSrcPhysCur, (unsigned long long)nth);
            std::fflush(stderr);
        }
    }
    const uint32_t dbp = m_transfer.bitbltbuf.dbp;
    const uint32_t dbw = std::max<uint32_t>(m_transfer.bitbltbuf.dbw, 1u);
    const uint8_t dpsm = m_transfer.bitbltbuf.dpsm;
    const uint32_t rrw = m_transfer.trxreg.rrw;
    const uint32_t dsax = m_transfer.trxpos.dsax;
    uint32_t offset = 0u;

    auto advancePixel = [&](uint32_t count)
    {
        const uint32_t totalPixels = m_transferState.totalPixels;
        m_transferState.copiedPixels =
            std::min<uint32_t>(totalPixels, m_transferState.copiedPixels + count);

        if (m_transferState.copiedPixels >= totalPixels)
        {
            m_transferState.direction = 3u;
            m_transferState.totalPixels = 0u;
            return;
        }

        // ===== PLAN 12.2670: NO INTEGER DIVIDE PER PIXEL =====
        // 12.2668: this lambda runs once per uploaded pixel, ~350,000 times a present, and did a
        // 32-bit DIV and MOD by rrw each time (~20-30 cycles). x/y advance by one pixel with a row
        // wrap, so they can be carried incrementally. Identical results by construction: copiedPixels
        // rose by exactly `count`, and for count==1 that is x+1 with a wrap at rrw.
        if (g_upFast && count == 1u)
        {
            uint32_t nx = m_transferState.x + 1u;
            if (nx >= dsax + rrw)
            {
                nx = dsax;
                ++m_transferState.y;
            }
            m_transferState.x = nx;
        }
        else
        {
            m_transferState.x = dsax + (m_transferState.copiedPixels % rrw);
            m_transferState.y = m_transfer.trxpos.dsay + (m_transferState.copiedPixels / rrw);
        }
    };

    while (offset < sizeBytes && m_transferState.direction == 0u)
    {
        switch (dpsm)
        {
        case GS_PSM_CT32:
        case GS_PSM_Z32:
        {
            if (sizeBytes - offset < 4u)
                return;
            uint32_t value = 0u;
            bool pairDone = false;
            std::memcpy(&value, data + offset, sizeof(value));
            // ===== PLAN 12.2674: BLOCK-BATCHED C32 STORE =====
            // 12.2673 proved addr(x,y) == addr(x&~7,y&~7) + delta[y&7][x&7] for C32 over 147,456
            // addresses. So resolve the block base once per 8x8 and index a 64-entry table, instead
            // of running PageId/BlockId/ColumnId for every pixel.
            if (g_upBlk && dpsm == GS_PSM_CT32 && m_vram != nullptr)
            {
                const uint32_t bx = m_transferState.x & ~7u;
                const uint32_t by = m_transferState.y & ~7u;
                if (bx != s_blkX || by != s_blkY || dbp != s_blkBp || dbw != s_blkBw)
                {
                    if (dbp != s_blkBp || dbw != s_blkBw)
                    {
                        const uint32_t z = GSMem::AddrC32(dbp, dbw, 0u, 0u);
                        for (uint32_t dy = 0u; dy < 8u; ++dy)
                            for (uint32_t dx = 0u; dx < 8u; ++dx)
                                s_blkDelta[dy][dx] = GSMem::AddrC32(dbp, dbw, dx, dy) - z;
                        // 12.2675: pairs of pixels are contiguous in C32 (delta rows read
                        // 0 1 4 5 8 9 12 13), so two can go out as one 8-byte store. VERIFY that
                        // rather than assume it -- if the table ever says otherwise, pairing is off.
                        s_blkPairOk = true;
                        for (uint32_t dy = 0u; dy < 8u; ++dy)
                            for (uint32_t dx = 0u; dx < 8u; dx += 2u)
                                if (s_blkDelta[dy][dx + 1u] != s_blkDelta[dy][dx] + 1u)
                                    s_blkPairOk = false;
                        s_blkBp = dbp; s_blkBw = dbw;
                    }
                    s_blkX = bx; s_blkY = by;
                    s_blkBase = GSMem::AddrC32(dbp, dbw, bx, by);
                }
                const uint32_t pa = s_blkBase + s_blkDelta[m_transferState.y & 7u][m_transferState.x & 7u];
                const uint32_t ba = (pa * 4u) & (GSMem::MEMORY_SIZE - 4u);
                if (s_blkPairOk && (m_transferState.x & 1u) == 0u &&
                    (sizeBytes - offset) >= 8u &&
                    (m_transferState.copiedPixels + 2u) <= m_transferState.totalPixels &&
                    (m_transferState.x + 1u) < (dsax + rrw))
                {
                    std::memcpy(m_vram + ba, data + offset, 8u);   // two pixels, one store
                    offset += 8u;
                    advancePixel(2u);
                    pairDone = true;
                }
                else
                    std::memcpy(m_vram + ba, &value, 4u);
            }
            else
                WriteVramUnlocked(dpsm, dbp, dbw, m_transferState.x, m_transferState.y, value);

            // Ãƒâ€šÃ‚Â§12.1173: READ BACK IMMEDIATELY, SAME COORDINATES.
            //
            // Non-zero texture data is confirmed ARRIVING here (24,500 accepted uploads, payloads
            // ~100% non-zero) at exactly the pages that later sample 100.0% black. The loss is
            // between this write and the sampler's read, and both go through the same
            // Write/ReadVramUnlocked wrappers on the same m_vram. Reading back the pixel just
            // written, with the identical (dpsm, dbp, dbw, x, y), separates the two possibilities
            // without any further theorising:
            //   mismatch -> the write/read addressing pair disagrees (the bug is HERE)
            //   match    -> the data IS in VRAM, and something LATER clears these pages
            {
                static const bool s_rb = [] {
                    const char *e = std::getenv("PS2X_READBACK");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_rb)
                {
                    const uint32_t got = ReadVramUnlocked(dpsm, dbp, dbw,
                                                          m_transferState.x, m_transferState.y);
                    static std::atomic<uint64_t> s_n{0ull}, s_bad{0ull};
                    const uint64_t n = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
                    const bool mismatch = (got != value);
                    if (mismatch) s_bad.fetch_add(1ull, std::memory_order_relaxed);
                    // Ã‚Â§12.1179: SCOPE TO dbp=11968. The 475-million-pixel proof (Ã‚Â§12.1174) logged
                    // only dbp=16325 and 14560 -- this page, which receives 38 MB and still samples
                    // 100.0% black, never appeared in it. Its writes are CT32 so they take the same
                    // arm, but "should take the same arm" is exactly the assumption this session
                    // keeps disproving. Also note the storage traits WRAP rather than clamp
                    // (`byte_addr = (bits/8) & (MEMORY_SIZE - sizeof(PackedT))`), so an
                    // out-of-range address silently lands on a DIFFERENT page instead of being
                    // dropped -- which read-back at the same coordinates would still report as "ok".
                    // Ã‚Â§12.1180: THE STRIDE TEST -- READ THE SAME PIXEL THROUGH BOTH WIDTHS.
                    //
                    // PageId's row term is (y / page_h) * ((bw*64) / page_w), so a write at dbw=4
                    // and a read at tbw=2 address the SAME memory only at y == 0 -- and every
                    // read-back verified so far was at y=0, the one row where the difference cannot
                    // show. Read each written pixel back BOTH ways: through the writer's dbw and
                    // through the sampler's width (2). If they agree at y=0 and diverge for y>0,
                    // the stride divergence is demonstrated end to end rather than inferred.
                    static std::atomic<uint32_t> s_p0{0u}, s_pY{0u};
                    if (dbp == 11968u)
                    {
                        const uint32_t asWriter = got;
                        const uint32_t asSampler = ReadVramUnlocked(dpsm, dbp, 2u,
                                                                    m_transferState.x, m_transferState.y);
                        // Ã‚Â§12.1188: PAGE COVERAGE -- WRITER SIDE.
                        //
                        // The divergence is proven but NOT shown sufficient: a width mismatch
                        // relocates reads WITHIN written memory, and the sampler still returned
                        // real data (0x11111111), not zeros. Black requires the relocated address
                        // to land on pages the uploads never covered. So record the PAGE INDICES
                        // this writer touches, using the same arithmetic as PixelStorageTraits
                        // (PSMCT32 page = 64x32 px):  page = base/32 + (y/32)*((bw*64)/64) + x/64
                        // The sampler records its own set; comparing the two answers sufficiency
                        // by measurement instead of estimation.
                        {
                            static std::atomic<uint32_t> s_wpages[64] = {};
                            const uint32_t pg = (dbp / 32u) + (m_transferState.y / 32u) * ((dbw * 64u) / 64u)
                                              + (m_transferState.x / 64u);
                            const uint32_t basePg = 11968u / 32u;
                            if (pg >= basePg && (pg - basePg) < 64u)
                                s_wpages[pg - basePg].fetch_or(1u, std::memory_order_relaxed);
                            static std::atomic<uint32_t> s_wrep{0u};
                            if ((s_wrep.fetch_add(1u, std::memory_order_relaxed) % 2000000u) == 0u)
                            {
                                std::fprintf(stderr, "\n[wpages] 11968 written page offsets:");
                                for (uint32_t i = 0u; i < 64u; ++i)
                                    if (s_wpages[i].load(std::memory_order_relaxed))
                                        std::fprintf(stderr, " %u", i);
                                std::fprintf(stderr, "\n");
                            }
                        }
                        // Ã¢Å¡Â  SPLIT AT y = 32, NOT y = 0. PSMCT32 pages are 64x32 pixels, so PageId's
                        // row term `(y / 32) * ((bw*64) / 64)` is IDENTICAL for every y < 32 whatever
                        // bw is -- the previous split (y==0 vs y>0) sampled y=0 and y=1 and could
                        // only ever report SAME (Ã‚Â§12.1180, inconclusive by construction).
                        // At y=32: dbw=4 -> page row 4, tbw=2 -> page row 2 -> different pages.
                        const bool y0 = (m_transferState.y < 32u);
                        auto &ctr = y0 ? s_p0 : s_pY;
                        if (ctr.fetch_add(1u, std::memory_order_relaxed) < 6u)
                            std::fprintf(stderr,
                                         "\n[stride] y=%-4u x=%-4u wrote=0x%08X | via dbw=%u -> 0x%08X | via bw=2 -> 0x%08X  %s\n",
                                         m_transferState.y, m_transferState.x, value, dbw, asWriter, asSampler,
                                         (asSampler == value) ? "SAME" : "<<< SAMPLER SEES SOMETHING ELSE");
                    }
                    if (n <= 8ull || (mismatch && (s_bad.load(std::memory_order_relaxed) % 100000ull) == 1ull)
                        || (n % 5000000ull) == 0ull)
                        std::fprintf(stderr,
                                     "\n[readback] n=%llu mismatched=%llu | wrote=0x%08X got=0x%08X "
                                     "dbp=%u dbw=%u dpsm=%u x=%u y=%u %s\n",
                                     (unsigned long long)n,
                                     (unsigned long long)s_bad.load(std::memory_order_relaxed),
                                     value, got, dbp, dbw, dpsm,
                                     m_transferState.x, m_transferState.y,
                                     mismatch ? "<<< WRITE DID NOT LAND" : "ok");
                }
            }
            if (!pairDone)
            {
                offset += 4u;
                advancePixel(1u);
            }
            break;
        }
        case GS_PSM_CT24:
        case GS_PSM_Z24:
        {
            if (sizeBytes - offset < 3u)
                return;
            const uint32_t value = static_cast<uint32_t>(data[offset]) |
                                   (static_cast<uint32_t>(data[offset + 1u]) << 8u) |
                                   (static_cast<uint32_t>(data[offset + 2u]) << 16u);
            WriteVramUnlocked(dpsm, dbp, dbw, m_transferState.x, m_transferState.y, value);
            offset += 3u;
            advancePixel(1u);
            break;
        }
        case GS_PSM_CT16:
        case GS_PSM_CT16S:
        case GS_PSM_Z16:
        case GS_PSM_Z16S:
        {
            if (sizeBytes - offset < 2u)
                return;
            uint16_t value = 0u;
            std::memcpy(&value, data + offset, sizeof(value));
            WriteVramUnlocked(dpsm, dbp, dbw, m_transferState.x, m_transferState.y, value);
            offset += 2u;
            advancePixel(1u);
            break;
        }
        case GS_PSM_T8:
        case GS_PSM_T8H:
            WriteVramUnlocked(dpsm, dbp, dbw, m_transferState.x, m_transferState.y, data[offset++]);
            advancePixel(1u);
            break;
        case GS_PSM_T4:
        case GS_PSM_T4HL:
        case GS_PSM_T4HH:
        {
            const uint8_t packed = data[offset++];
            const uint32_t firstPixel = m_transferState.copiedPixels;
            WriteVramUnlocked(dpsm, dbp, dbw,
                              dsax + (firstPixel % rrw),
                              m_transfer.trxpos.dsay + (firstPixel / rrw),
                              packed & 0x0Fu);
            if (firstPixel + 1u < m_transferState.totalPixels)
            {
                const uint32_t secondPixel = firstPixel + 1u;
                WriteVramUnlocked(dpsm, dbp, dbw,
                                  dsax + (secondPixel % rrw),
                                  m_transfer.trxpos.dsay + (secondPixel / rrw),
                                  (packed >> 4u) & 0x0Fu);
            }
            advancePixel(std::min<uint32_t>(2u, m_transferState.totalPixels - firstPixel));
            break;
        }
        default:
            return;
        }
    }
}

void GSCpuBackend::PerformLocalToLocalTransfer()
{
    // 12.2522: kTransfer (local-to-local) was declared in the GSProf enum and never placed. 12.2519 named exactly
    // this defect ("an enum entry that reads as a measured zero"), fixed three of the five,
    // and left these two -- so their time fell into idle/other, which 12.2519 then read as
    // "everything not GS". The bucket it trusted was the bucket its own omission filled.
    GSProf::Marker _gsm(GSProf::enabled() ? GSProf::kTransfer : GSProf::kIdle);
    GSInternal::WrCatScope wrcat_(GSInternal::WR_L2L); // Ã‚Â§12.1286
    if (!m_vram)
        return;

    const uint32_t rrw = m_transfer.trxreg.rrw;
    const uint32_t rrh = m_transfer.trxreg.rrh;
    const uint32_t total = rrw * rrh;

    // 15488 is the small picture of the after-image: the game fills it by drawing alone, onto itself and from the picture (5984), never by a copy or a load.
    // Ã‚Â§12.1177: THE LAST UNCOUNTED WRITER OF VRAM.
    //
    // Everything else that can put pixels in VRAM has now been tallied: draws (Ã‚Â§12.1167) and
    // host->local uploads (Ã‚Â§12.1176, exhaustive, 48 destinations). dbp=15488 -- the most-sampled
    // texture in the run at 1.35 BILLION reads, 100.0% black -- appears in NEITHER. A VRAM->VRAM
    // copy is the remaining way it could be filled, and this function was never instrumented, so
    // "nothing writes 15488" cannot be claimed until it is. Exhaustive per-(dbp,sbp) tally, no
    // sampling, and it records the SOURCE too: a copy from an empty page yields an empty page, so
    // the source is needed to tell "the copy is broken" from "the copy faithfully moves nothing".
    {
        static const bool s_l2l = [] {
            const char *e = std::getenv("PS2X_L2LWATCH");
            return e != nullptr && e[0] != '0';
        }();
        if (s_l2l)
        {
            struct L2L { uint32_t dbp, dbw, sbp, sbw, psm; uint64_t calls, pixels; };
            static L2L s_tab[32] = {};
            static uint32_t s_cnt = 0u;
            static uint32_t s_seen = 0u;
            L2L *e = nullptr;
            for (uint32_t i = 0u; i < s_cnt; ++i)
                if (s_tab[i].dbp == m_transfer.bitbltbuf.dbp && s_tab[i].sbp == m_transfer.bitbltbuf.sbp)
                { e = &s_tab[i]; break; }
            if (e == nullptr && s_cnt < 32u)
            {
                e = &s_tab[s_cnt++];
                e->dbp = m_transfer.bitbltbuf.dbp; e->dbw = m_transfer.bitbltbuf.dbw;
                e->sbp = m_transfer.bitbltbuf.sbp; e->sbw = m_transfer.bitbltbuf.sbw;
                e->psm = m_transfer.bitbltbuf.dpsm;
            }
            if (e != nullptr) { ++e->calls; e->pixels += total; }
            if ((++s_seen % 200u) == 0u || s_seen <= 3u)
            {
                std::fprintf(stderr, "\n[l2l] --- local->local tally (%u distinct, %u calls) ---\n",
                             s_cnt, s_seen);
                for (uint32_t i = 0u; i < s_cnt; ++i)
                    std::fprintf(stderr,
                                 "    dbp=%-6u dbw=%-3u <- sbp=%-6u sbw=%-3u psm=%-3u calls=%-6llu pixels=%llu%s\n",
                                 s_tab[i].dbp, s_tab[i].dbw, s_tab[i].sbp, s_tab[i].sbw, s_tab[i].psm,
                                 (unsigned long long)s_tab[i].calls,
                                 (unsigned long long)s_tab[i].pixels,
                                 (s_tab[i].dbp == 15488u) ? "   <== FILLS 15488" : "");
            }
        }
    }

    if (total == 0u)
    {
        m_transferState.direction = 3u;
        return;
    }

    for (uint32_t pixel = 0; pixel < total; ++pixel)
    {
        uint32_t x = pixel % rrw;
        uint32_t y = pixel / rrw;
        if ((m_transfer.trxpos.dir & 0x2u) != 0u)
            x = rrw - x - 1u;
        if ((m_transfer.trxpos.dir & 0x1u) != 0u)
            y = rrh - y - 1u;

        const uint32_t value = ReadVramUnlocked(m_transfer.bitbltbuf.spsm,
                                                m_transfer.bitbltbuf.sbp,
                                                std::max<uint32_t>(m_transfer.bitbltbuf.sbw, 1u),
                                                x + m_transfer.trxpos.ssax,
                                                y + m_transfer.trxpos.ssay);
        WriteVramUnlocked(m_transfer.bitbltbuf.dpsm,
                          m_transfer.bitbltbuf.dbp,
                          std::max<uint32_t>(m_transfer.bitbltbuf.dbw, 1u),
                          x + m_transfer.trxpos.dsax,
                          y + m_transfer.trxpos.dsay,
                          value);
    }

    m_transferState.copiedPixels = total;
    m_transferState.direction = 3u;
}

void GSCpuBackend::PerformLocalToHostTransfer()
{
    m_localToHostBuffer.clear();
    m_localToHostReadPos = 0u;
    if (!m_vram)
        return;

    const uint32_t rrw = m_transfer.trxreg.rrw;
    const uint32_t rrh = m_transfer.trxreg.rrh;
    const uint32_t sbw = std::max<uint32_t>(m_transfer.bitbltbuf.sbw, 1u);
    const uint8_t spsm = m_transfer.bitbltbuf.spsm;
    const uint32_t bpp = static_cast<uint32_t>(GSMem::BitsPerPixel(static_cast<GSMem::PixelStorageMode>(spsm)));
    const uint32_t total = rrw * rrh;
    m_localToHostBuffer.reserve((static_cast<size_t>(total) * bpp + 7u) / 8u);

    for (uint32_t pixel = 0u; pixel < total; ++pixel)
    {
        const uint32_t x = pixel % rrw;
        const uint32_t y = pixel / rrw;
        const uint32_t value = ReadVramUnlocked(spsm,
                                                m_transfer.bitbltbuf.sbp,
                                                sbw,
                                                x + m_transfer.trxpos.ssax,
                                                y + m_transfer.trxpos.ssay);
        switch (bpp)
        {
        case 32:
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value));
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value >> 8u));
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value >> 16u));
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value >> 24u));
            break;
        case 24:
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value));
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value >> 8u));
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value >> 16u));
            break;
        case 16:
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value));
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value >> 8u));
            break;
        case 8:
            m_localToHostBuffer.push_back(static_cast<uint8_t>(value));
            break;
        case 4:
        {
            if ((pixel & 1u) != 0u)
                break;
            uint32_t next = 0u;
            if (pixel + 1u < total)
            {
                const uint32_t nextPixel = pixel + 1u;
                const uint32_t nextX = nextPixel % rrw;
                const uint32_t nextY = nextPixel / rrw;
                next = ReadVramUnlocked(spsm, m_transfer.bitbltbuf.sbp, sbw,
                                        nextX + m_transfer.trxpos.ssax,
                                        nextY + m_transfer.trxpos.ssay);
            }
            m_localToHostBuffer.push_back(static_cast<uint8_t>((value & 0x0Fu) | ((next & 0x0Fu) << 4u)));
            break;
        }
        default:
            break;
        }
    }

    m_transferState.copiedPixels = total;
    m_transferState.localToHostPendingBytes = m_localToHostBuffer.size();
}

uint32_t GSCpuBackend::ConsumeLocalToHostBytes(uint8_t *dst, uint32_t maxBytes)
{
    std::lock_guard<std::mutex> lock(m_mutex);
    if (!dst || maxBytes == 0u || m_localToHostReadPos >= m_localToHostBuffer.size())
        return 0u;
    const size_t count = std::min<size_t>(maxBytes, m_localToHostBuffer.size() - m_localToHostReadPos);
    std::memcpy(dst, m_localToHostBuffer.data() + m_localToHostReadPos, count);
    m_localToHostReadPos += count;
    m_transferState.localToHostPendingBytes = m_localToHostBuffer.size() - m_localToHostReadPos;
    return static_cast<uint32_t>(count);
}

bool GSCpuBackend::ClearFramebuffer(const GSContext &context, uint32_t rgba)
{
    GSInternal::WrCatScope wrcat_(GSInternal::WR_CLEAR); // Ã‚Â§12.1286
    std::lock_guard<std::mutex> lock(m_mutex);
    if (!m_vram || context.frame.fbw == 0u)
        return false;

    const uint32_t x0 = context.scissor.x0;
    const uint32_t x1 = std::max<uint32_t>(x0, context.scissor.x1);
    const uint32_t y0 = context.scissor.y0;
    const uint32_t y1 = std::max<uint32_t>(y0, context.scissor.y1);
    uint8_t r = static_cast<uint8_t>(rgba);
    uint8_t g = static_cast<uint8_t>(rgba >> 8u);
    uint8_t b = static_cast<uint8_t>(rgba >> 16u);
    uint8_t a = static_cast<uint8_t>(rgba >> 24u);
    if ((context.fba & 1ull) != 0ull && context.frame.psm != GS_PSM_CT24)
        a |= 0x80u;

    const uint32_t fbp = GSInternal::framePageBaseToBlock(context.frame.fbp);
    const uint32_t fbw = std::max<uint32_t>(context.frame.fbw, 1u);
    if (context.frame.psm == GS_PSM_CT32 || context.frame.psm == GS_PSM_CT24)
    {
        const uint32_t source = static_cast<uint32_t>(r) |
                                (static_cast<uint32_t>(g) << 8u) |
                                (static_cast<uint32_t>(b) << 16u) |
                                (static_cast<uint32_t>(a) << 24u);
        for (uint32_t y = y0; y <= y1; ++y)
            for (uint32_t x = x0; x <= x1; ++x)
            {
                uint32_t pixel = source;
                if (context.frame.fbmsk != 0u)
                {
                    const uint32_t old = ReadVramUnlocked(context.frame.psm, fbp, fbw, x, y);
                    pixel = (pixel & ~context.frame.fbmsk) | (old & context.frame.fbmsk);
                }
                WriteVramUnlocked(context.frame.psm, fbp, fbw, x, y, pixel);
            }
        return true;
    }

    if (context.frame.psm == GS_PSM_CT16 || context.frame.psm == GS_PSM_CT16S)
    {
        const uint16_t source = encodeFramePixelPSMCT16(r, g, b, a);
        const uint16_t mask = static_cast<uint16_t>(context.frame.fbmsk);
        for (uint32_t y = y0; y <= y1; ++y)
            for (uint32_t x = x0; x <= x1; ++x)
            {
                uint16_t pixel = source;
                if (mask != 0u)
                {
                    const uint16_t old = static_cast<uint16_t>(ReadVramUnlocked(context.frame.psm, fbp, fbw, x, y));
                    pixel = static_cast<uint16_t>((pixel & ~mask) | (old & mask));
                }
                WriteVramUnlocked(context.frame.psm, fbp, fbw, x, y, pixel);
            }
        return true;
    }
    return false;
}

bool GSCpuBackend::CopyFrameToHostRgba(const GSFrameReg &frame,
                                       uint32_t width,
                                       uint32_t height,
                                       std::vector<uint8_t> &outPixels,
                                       bool preserveAlpha,
                                       bool useLocalMemoryLayout,
                                       bool frameBaseIsPages,
                                       uint32_t sourceOriginX,
                                       uint32_t sourceOriginY) const
{
    if (!m_vram || m_vramSize == 0u)
        return false;

    outPixels.assign(kHostFrameWidth * kHostFrameHeight * 4u, 0u);
    const uint32_t baseBytes = frameBaseIsPages ? frame.fbp * 8192u : frame.fbp * 256u;
    const uint32_t basePtr = frameBaseIsPages ? GSInternal::framePageBaseToBlock(frame.fbp) : frame.fbp;
    const uint32_t fbw = frame.fbw ? frame.fbw : kHostFrameWidth / 64u;
    const uint32_t bytesPerPixel = (frame.psm == GS_PSM_CT16 || frame.psm == GS_PSM_CT16S) ? 2u : 4u;
    const uint32_t stride = fbw * 64u * bytesPerPixel;

    for (uint32_t y = 0; y < height; ++y)
    {
        uint8_t *dst = outPixels.data() + y * kHostFrameWidth * 4u;
        for (uint32_t x = 0; x < width; ++x)
        {
            const uint32_t sx = sourceOriginX + x;
            const uint32_t sy = sourceOriginY + y;
            if (frame.psm == GS_PSM_CT32 || frame.psm == GS_PSM_CT24)
            {
                uint32_t color = 0u;
                if (useLocalMemoryLayout)
                    color = ReadVramUnlocked(frame.psm, basePtr, fbw, sx, sy);
                else
                {
                    const uint32_t pixelBytes = frame.psm == GS_PSM_CT24 ? 3u : 4u;
                    const uint64_t offset = static_cast<uint64_t>(baseBytes) + static_cast<uint64_t>(sy) * stride + static_cast<uint64_t>(sx) * pixelBytes;
                    if (offset + pixelBytes > m_vramSize)
                        return false;
                    color = m_vram[offset] | (static_cast<uint32_t>(m_vram[offset + 1u]) << 8u) |
                            (static_cast<uint32_t>(m_vram[offset + 2u]) << 16u);
                    if (pixelBytes == 4u)
                        color |= static_cast<uint32_t>(m_vram[offset + 3u]) << 24u;
                }
                dst[x * 4u] = static_cast<uint8_t>(color);
                dst[x * 4u + 1u] = static_cast<uint8_t>(color >> 8u);
                dst[x * 4u + 2u] = static_cast<uint8_t>(color >> 16u);
                dst[x * 4u + 3u] = preserveAlpha && frame.psm != GS_PSM_CT24 ? static_cast<uint8_t>(color >> 24u) : 255u;
            }
            else if (frame.psm == GS_PSM_CT16 || frame.psm == GS_PSM_CT16S)
            {
                uint16_t color = 0u;
                if (useLocalMemoryLayout)
                    color = static_cast<uint16_t>(ReadVramUnlocked(frame.psm, basePtr, fbw, sx, sy));
                else
                {
                    const uint64_t offset = static_cast<uint64_t>(baseBytes) + static_cast<uint64_t>(sy) * stride + static_cast<uint64_t>(sx) * 2u;
                    if (offset + 2u > m_vramSize)
                        return false;
                    std::memcpy(&color, m_vram + offset, sizeof(color));
                }
                const uint32_t r = color & 31u;
                const uint32_t g = (color >> 5u) & 31u;
                const uint32_t b = (color >> 10u) & 31u;
                dst[x * 4u] = static_cast<uint8_t>((r << 3u) | (r >> 2u));
                dst[x * 4u + 1u] = static_cast<uint8_t>((g << 3u) | (g >> 2u));
                dst[x * 4u + 2u] = static_cast<uint8_t>((b << 3u) | (b >> 2u));
                dst[x * 4u + 3u] = preserveAlpha ? ((color & 0x8000u) ? 0x80u : 0u) : 255u;
            }
            else
            {
                outPixels.clear();
                return false;
            }
        }
    }
    return true;
}

PresentationFrame GSCpuBackend::Present(const GSPresentationRequest &request)
{
    { extern void ps2xPresentCheckpoint(int); ps2xPresentCheckpoint(0); }   // 12.3189: bisect
    // 12.2523: kPresent is deliberately NOT marked, and this is why. GSProf has ONE global
    // g_stage. Present runs on the MAIN thread (ps2_runtime.cpp:3191's loop -> UploadFrame) while
    // the guest -- and therefore every GS stage -- runs on gameThread (:3169). Marking Present adds
    // a SECOND WRITER, so Marker's save/restore stops being a stack: the sampler sees kPresent
    // while the game thread is elsewhere, and a restore can write a value captured by the other
    // thread. Measured: adding it moved idle/other 5.4% -> 2.0% and invented present=4.9% -- time
    // stolen from whatever gameThread was actually doing.
    //
    // So the histogram partitions the GAME THREAD's time, not the process's. Main-thread present is
    // concurrent and invisible to it, which is correct: the game thread is the bottleneck, and
    // idle/other is game-thread time outside the GS backend (EE, VIF, VU1, IOP) -- the bucket
    // 12.2495's VU1 figure lives in, and 5.4% accommodates it where 2.0% would not.
    //
    // 12.2217 said this profiler is "invalid for a multithreaded process"; 12.2519 read that as
    // being about the BAND workers and concluded it was valid at RASTER_THREADS=1. The game/main
    // split is a second, independent reason, and it does not go away at one raster thread.
    // ===== [hostfps] PLAN 12.2219 (+12.2221: work per present) =====
    // RSS is flat (160->173 MB) while frame time grows 44x, so it is NOT an accumulating container.
    // The remaining hypotheses are "more work per frame" vs "same work getting slower". Counting
    // primitives and pixels per present separates them in one run.
    // 12.2218: [DD580] is insensitive to host speed (500 us/sprite injected -> -1.7%), so every
    // performance figure in 12.2209-12.2216 was void. THIS is the metric: wall-clock at the present
    // call. It measures the port speed and nothing else, and it is validated the same way -- inject
    // a known cost with PS2X_SLOWDOWN and confirm this moves proportionally.
    {
        using clk = std::chrono::steady_clock;
        static const clk::time_point t0 = clk::now();
        static std::atomic<uint64_t> n{0ull};
        const uint64_t k = n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        { extern void ps2xNotePresent(); ps2xNotePresent(); }   // 12.2680
        // 12.2342a: a REAL present counter, visible outside this function. 12.2342 keyed the
        // [sampcfg] report on g_ps2xPresents, which is incremented only inside maybeDumpPresent()
        // -- i.e. it counts DUMPED frames and is 0 in every normal run. The present-driven report
        // therefore never fired and the run printed "present=0": a fix that could not execute,
        // which is the same defect as 12.2338's teardown reporter and 12.2325's gateside window.
        GSInternal::g_presentTick.store(k, std::memory_order_relaxed);
        // ===== PLAN 12.2384: WORKLOAD-MATCHED RUNS =====
        // 12.2383 found that the port is not run-to-run deterministic -- two runs at different
        // throughput execute the guest differently, so an output-hash A/B is only valid when both
        // runs did the SAME WORK. Under a time cap that is luck. PS2X_EXITAFTER=N ends the run at
        // present N exactly, which makes the precondition hold by construction instead of by
        // coincidence, and is the prerequisite for verifying any GPU path against the CPU one.
        //
        // Exits cleanly rather than aborting, so static destructors run -- which incidentally gives
        // 12.2338's FinalReport a code path that executes, something runlog.ps1's kill never allowed.
        {
            static const uint64_t s_exitAfter = []() -> uint64_t {
                const char *e = std::getenv("PS2X_EXITAFTER");
                if (e == nullptr) return 0ull;
                char *endp = nullptr;
                const long long v = std::strtoll(e, &endp, 10);
                if (endp == e || *endp != 0 || v <= 0) return 0ull;
                return (uint64_t)v;
            }();
            if (s_exitAfter != 0ull && k >= s_exitAfter)
            {
                std::fprintf(stderr, "%c[exitafter] reached present %llu -- exiting cleanly%c",
                             10, (unsigned long long)k, 10);
                std::fflush(stderr);
                std::fflush(stdout);
                std::exit(0);
            }
        }
        if ((k % 100ull) == 0ull)
        {
            const double sec = std::chrono::duration_cast<std::chrono::milliseconds>(clk::now()-t0).count()/1000.0;
            // 12.2221: unbounded growth shows up as a rising working set. Report it beside the
            // rate so the two curves can be compared without guessing which container is at fault.
            size_t rssMB = 0u;
#if defined(_WIN32)
            {
                PROCESS_MEMORY_COUNTERS pmc{};
                if (GetProcessMemoryInfo(GetCurrentProcess(), &pmc, sizeof(pmc)))
                    rssMB = pmc.WorkingSetSize / (1024u * 1024u);
            }
#endif
            const uint64_t prims = GSInternal::g_primCount.exchange(0ull, std::memory_order_relaxed);
            // 12.2306: FlushBatched must precede the exchange. 12.2281 placed it 20 lines
            // LATER, so every window read g_pixCount before the per-thread residuals were
            // folded in and leaked them into the next window. Bounded at 4096 x threads
            // (~0.007% at N=8) so no published figure moves, but 12.2281 claimed "exact at
            // read time" and it was not -- for the counter that is the DENOMINATOR of every
            // ns/px number in this file.
            GSInternal::FlushBatched();
            const uint64_t pix   = GSInternal::g_pixCount.exchange(0ull, std::memory_order_relaxed);
            // 12.2231: VU1 instructions per present. 12.2230 put VU1+raster at 98.7% of frame
            // time; this is the number that says whether VU1 is slow per-op or simply executing an
            // enormous number of ops. Reported on the SAME line as the validated metric, so the two
            // can never be compared across runs (12.2225 borrowed a count from a different run).
            // 12.2235: ticks vs presents decides whether a present IS a vblank -- the
            // denominator of every ratio in 12.2222-12.2233. If ticks > presents the host
            // loop is dropping vblanks and ms/present is not ms/vblank.
            // ===== PLAN 12.2273: FRAMEBUFFER HASH AS THE BANDING CORRECTNESS GATE =====
            // 12.2272 killed "pixels/present must match exactly": two runs of ONE binary differ by
            // 1.3% without threading, so that gate would not have caught 12.2270's duplicate-write
            // bug. A content hash is strictly stronger -- a duplicated blend changes pixel VALUES
            // even when the pixel COUNT is unchanged.
            // FNV-1a over the first 4 MB of VRAM sampled every 64 bytes = 65,536 iterations, once
            // per 100 presents: ~0.13 ms per report (12.2276 -- the first draft said 4 ms, which was
            // guessed rather than computed) against
            // ~40 s of frame time in that window, i.e. 0.01%. Cheap enough to leave unconditional.
            // NOTE it cannot be compared blind across runs -- guest nondeterminism (12.2272) moves
            // what is drawn. It is compared at the SAME present index between two arms whose
            // prims/present agree, which is what makes a mismatch attributable to threading.
            // 12.2306: moved ABOVE the exchange -- see below.
            {
                static double s_lastSec = 0.0;
                const unsigned long long dpNs =
                    GSInternal::g_drawPrimNs.exchange(0ull, std::memory_order_relaxed);
                const double windowSec = sec - s_lastSec;
                s_lastSec = sec;
                if (windowSec > 0.0)
                {
                    const unsigned long long spNs =
                        GSInternal::g_spanNs.exchange(0ull, std::memory_order_relaxed);
                    // 12.2293: spanNs is a SUM over band threads, so at N>1 it can exceed
                    // wall. Report it against DrawPrimitive-wall to expose exactly that:
                    // setup share = 1 - (span CPU / N) / DrawPrimitive wall.
                    std::fprintf(stderr,
                        "[drawprim] %.1f%% of wall in DrawPrimitive; spanCPU=%.1f ms/win, dpWall=%.1f ms/win\n",
                        100.0 * ((double)dpNs / 1e9) / windowSec,
                        (double)spNs / 1e6, (double)dpNs / 1e6);
                }
            }
            // 12.2286: band balance. A perfectly balanced N-band frame shows N equal shares; a
            // frame where geometry clusters in a few rows shows a spike, and THAT is the thing to
            // fix (finer bands, or interleaved row groups), not the fork/join cost.
            if (GSBand::Threads() > 1)
            {
                unsigned long long per[GSBand::kMaxBands] = {};
                unsigned long long tot = 0ull;
                {
                    // 12.2328: delta read, not read-then-zero. The counters are monotonic and
                    // the reporter owns lastSeen, so this never writes a live worker's slot.
                    std::lock_guard<std::mutex> lk(GSBand::BandRegistryMutex());
                    for (GSBand::BandEntry &e : GSBand::BandRegistry())
                        tot += GSBand::FoldBandLocked(e, per);
                    unsigned long long *ret = GSBand::BandRetired();
                    for (int bi = 0; bi < GSBand::kMaxBands; ++bi)
                    {
                        per[bi] += ret[bi];        // tails from threads that exited since last report
                        tot     += ret[bi];
                        ret[bi]  = 0ull;
                    }
                }
                if (tot)
                {
                    std::fprintf(stderr, "[bandbal] n=%d  shares:", GSBand::Threads());
                    for (int bi = 0; bi < GSBand::Threads(); ++bi)
                        std::fprintf(stderr, " %.1f%%", 100.0 * (double)per[bi] / (double)tot);
                    std::fprintf(stderr, "  (perfect = %.1f%% each)\n", 100.0 / GSBand::Threads());
                    std::fflush(stderr);
                }
            }
            // ===== PLAN 12.2378: PRIMITIVE TYPE MIX, ON THE CAPTURED STREAM =====
            // g_primsByType has been incremented unconditionally since 12.1316, but the only
            // reporter is a std::printf inside the [geom] block, which goes to stdout and is gated
            // behind a census path that did not fire in a PS2X_GSCENSUS run. A counter nothing
            // prints is a counter nobody has. SubmitBatch has to know which primitive shape to
            // implement first, so print it where runlog.ps1 actually captures it.
            {
                static const bool s_pc = []() {
                    const char *e = std::getenv("PS2X_PRIMCFG");
                    return e != nullptr && e[0] != '0';
                }();
                if (s_pc)
                {
                    uint64_t tot = 0ull;
                    for (uint32_t t = 0u; t < 8u; ++t) tot += GSInternal::g_primsByType[t];
                    std::fprintf(stderr, "[primcfg] submitted=%llu |",
                                 (unsigned long long)tot);
                    for (uint32_t t = 0u; t < 8u; ++t)
                        if (GSInternal::g_primsByType[t])
                            std::fprintf(stderr, " %s=%llu (%.1f%%)", GSInternal::kPrimName[t],
                                         (unsigned long long)GSInternal::g_primsByType[t],
                                         tot ? 100.0 * (double)GSInternal::g_primsByType[t]
                                                     / (double)tot : 0.0);
                    std::fprintf(stderr, "%c", 10);
                    uint64_t pt = 0ull;
                    for (uint32_t t = 0u; t < 8u; ++t)
                        pt += GSInternal::g_pixByType[t].load(std::memory_order_relaxed);
                    // 12.2533: pixel share by GPU eligibility -- the Phase 3 ceiling.
                    {
                        uint64_t ep = 0ull, en = 0ull;
                        for (uint32_t t = 0u; t < 16u; ++t)
                        {
                            ep += GSInternal::g_pixByElig[t].load(std::memory_order_relaxed);
                            en += GSInternal::g_primByElig[t].load(std::memory_order_relaxed);
                        }
                        if (ep != 0ull)
                        {
                            std::fprintf(stderr, "[eligcfg] pixels=%llu prims=%llu |",
                                         (unsigned long long)ep, (unsigned long long)en);
                            for (uint32_t t = 0u; t < 16u; ++t)
                            {
                                const uint64_t v =
                                    GSInternal::g_pixByElig[t].load(std::memory_order_relaxed);
                                const uint64_t n =
                                    GSInternal::g_primByElig[t].load(std::memory_order_relaxed);
                                if (v || n)
                                    std::fprintf(stderr, " [%s] px=%llu (%.1f%%) prims=%llu;",
                                                 ps2x::gs::GlSpriteRejectName((int)t),
                                                 (unsigned long long)v,
                                                 100.0 * (double)v / (double)ep,
                                                 (unsigned long long)n);
                            }
                            std::fprintf(stderr, "%c", 10);
                        }
                    }
                    std::fprintf(stderr, "[primcfg] pixels=%llu |", (unsigned long long)pt);
                    for (uint32_t t = 0u; t < 8u; ++t)
                    {
                        const uint64_t v = GSInternal::g_pixByType[t].load(std::memory_order_relaxed);
                        if (v) std::fprintf(stderr, " %s=%llu (%.1f%%)", GSInternal::kPrimName[t],
                                            (unsigned long long)v,
                                            pt ? 100.0 * (double)v / (double)pt : 0.0);
                    }
                    std::fprintf(stderr, "%c", 10);
                    std::fflush(stderr);
                }
            }
            uint64_t vramHash = 1469598103934665603ull;
            if (m_vram != nullptr)
            {
                const size_t span = 4u * 1024u * 1024u;
                for (size_t hz = 0; hz < span; hz += 64u)
                {
                    vramHash ^= (uint64_t)m_vram[hz];
                    vramHash *= 1099511628211ull;
                }
            }
            extern uint64_t g_guestCallCount;
            static uint64_t s_lastGuestCalls = 0ull;
            extern uint64_t g_eeCallNs;
            static uint64_t s_lastEeNs = 0ull;
            extern unsigned long long g_dgbCount;
            static unsigned long long s_lastDgb = 0ull;
            extern std::atomic<uint64_t> g_pacingWaitNs;
            extern std::atomic<uint64_t> g_pacingWaitCount;
            extern std::atomic<uint64_t> g_eventWaitNs;
            extern std::atomic<uint64_t> g_eventWaitCount;
            extern std::atomic<uint64_t> g_vu1InstrCount;

            const unsigned long long vuPerPresent =
                (unsigned long long)([]{
                // 12.2873: this reporter used exchange(0), which ZEROED a counter that ProgT
                // subtracts a captured baseline from -- so any VU1 invocation alive across a
                // present boundary computed count - i0 with i0 > count and wrapped. Difference
                // against our own previous value instead, exactly as ps2_runtime.cpp:2013 does.
                // The counter now has no resetter, and therefore no owner to conflict with.
                static unsigned long long prev = 0ull;
                extern std::atomic<uint64_t> g_vu1InstrCount;
                const unsigned long long now =
                    g_vu1InstrCount.load(std::memory_order_relaxed);
                const unsigned long long d = (now >= prev) ? (now - prev) : now;
                prev = now;
                return d;
            }() / 100ull);
            std::fprintf(stderr, "[hostfps] presents=%llu  wall=%.2f s  -> %.2f present/s  (%.1f ms each)  rss=%zu MB  prims/present=%llu  pixels/present=%llu  vu1instr/present=%llu  ticks=%llu  pacingWait=%.2f s/%llu  eventWait=%.2f s/%llu  guestCalls/present=%llu  eeCall=%.2f ms/present  guestBranch/present=%llu  vramHash=%016llx" "\n",
                         (unsigned long long)k, sec, (double)k/(sec>0?sec:1), 1000.0*sec/(double)k, rssMB, (unsigned long long)(prims/100ull), (unsigned long long)(pix/100ull), vuPerPresent,
                         (unsigned long long)GSInternal::g_vsyncTickMirror.load(std::memory_order_relaxed),
                         (double)g_pacingWaitNs.load(std::memory_order_relaxed)/1e9,
                         (unsigned long long)g_pacingWaitCount.load(std::memory_order_relaxed),
                         (double)g_eventWaitNs.load(std::memory_order_relaxed)/1e9,
                         (unsigned long long)g_eventWaitCount.load(std::memory_order_relaxed),
                         (unsigned long long)((g_guestCallCount - s_lastGuestCalls) / 100ull),
                         (double)(g_eeCallNs - s_lastEeNs) / 1.0e6 / 100.0,
                         (unsigned long long)((g_dgbCount - s_lastDgb) / 100ull),
                         (unsigned long long)vramHash);
            s_lastGuestCalls = g_guestCallCount;
            s_lastEeNs = g_eeCallNs;
            s_lastDgb = g_dgbCount;
            { extern unsigned long long g_phVif1Ns, g_phVif1Calls, g_phGifNs, g_phGifCalls;
              static unsigned long long lv=0ull, lvc=0ull, lg=0ull, lgc=0ull;
              std::fprintf(stderr, "[vifphase] processVIF1Data=%.2f ms/present (n=%llu)  gifPath3=%.2f ms/present (n=%llu)\n",
                  (double)(g_phVif1Ns-lv)/1.0e6/100.0, (unsigned long long)((g_phVif1Calls-lvc)/100ull),
                  (double)(g_phGifNs-lg)/1.0e6/100.0, (unsigned long long)((g_phGifCalls-lgc)/100ull));
              lv=g_phVif1Ns; lvc=g_phVif1Calls; lg=g_phGifNs; lgc=g_phGifCalls; }
            { extern unsigned long long g_chainKicks, g_chainBytes;
              static unsigned long long lk=0ull, lb=0ull;
              const unsigned long long dk = (g_chainKicks-lk)/100ull;
              std::fprintf(stderr, "[chain] kicks=%llu/present  bytes=%llu/present  mean=%llu B\n",
                  dk, (unsigned long long)((g_chainBytes-lb)/100ull),
                  dk ? (unsigned long long)((g_chainBytes-lb)/100ull/dk) : 0ull);
              lk=g_chainKicks; lb=g_chainBytes; }
            { extern unsigned long long g_chainSegs, g_chainSeg1, g_chainKicks;
              static unsigned long long ls=0ull, l1=0ull, lkk=0ull;
              const unsigned long long dk = g_chainKicks-lkk;
              std::fprintf(stderr, "[chainseg] segs/kick=%.2f  singleSegKicks=%llu of %llu\n",
                  dk ? (double)(g_chainSegs-ls)/(double)dk : 0.0,
                  (unsigned long long)(g_chainSeg1-l1), dk);
              ls=g_chainSegs; l1=g_chainSeg1; lkk=g_chainKicks; }
            { extern unsigned long long g_phUnpackNs, g_phUnpackCalls;
              static unsigned long long lu=0ull, luc=0ull;
              std::fprintf(stderr, "[unpackphase] unpack=%.2f ms/present (n=%llu)\n",
                  (double)(g_phUnpackNs-lu)/1.0e6/100.0, (unsigned long long)((g_phUnpackCalls-luc)/100ull));
              lu=g_phUnpackNs; luc=g_phUnpackCalls; }
            { extern unsigned long long g_vifCodes;
              static unsigned long long lc=0ull;
              std::fprintf(stderr, "[vifcodes] codes/present=%llu\n",
                  (unsigned long long)((g_vifCodes-lc)/100ull));
              lc=g_vifCodes; }
            { extern void ps2xDumpVifOpTime(); ps2xDumpVifOpTime(); }
            { extern unsigned long long g_directQw, g_directN, g_directNs;
              static unsigned long long lq=0ull, ln=0ull, ls=0ull;
              const unsigned long long dn = g_directN-ln, dq = g_directQw-lq, ds = g_directNs-ls;
              std::fprintf(stderr, "[direct] n=%llu/present  qw=%llu/present  submit=%.2f ms/present  %.0f ns/qw\n",
                  dn/100ull, dq/100ull, (double)ds/1.0e6/100.0,
                  dq ? (double)ds/(double)dq : 0.0);
              lq=g_directQw; ln=g_directN; ls=g_directNs; }
            { extern void ps2xDumpGifFmt(); ps2xDumpGifFmt(); }
            // 12.2699: the VRAM transfer census, reported per 100 presents like every other phase.
            { ps2x::gs::ps2xDumpVramTime(100ull); }
            { static bool s_once = false;
              if (!s_once) { s_once = true; GSMem::ps2xSwizzleSelfTest(); } }
            { extern unsigned long long g_phMscalNs, g_phMscalCalls;
              static unsigned long long lm=0ull, lmc=0ull;
              std::fprintf(stderr, "[mscalms] mscal=%.2f ms/present (n=%llu)\n",
                  (double)(g_phMscalNs-lm)/1.0e6/100.0, (unsigned long long)((g_phMscalCalls-lmc)/100ull));
              lm=g_phMscalNs; lmc=g_phMscalCalls; }
            { extern unsigned long long g_vuFastMoveHits, g_vuLowerCalls;
              static unsigned long long lh=0ull, lc=0ull;
              std::fprintf(stderr, "[fastmove] hits=%llu/present  lowerCalls=%llu/present\n",
                  (unsigned long long)((g_vuFastMoveHits-lh)/100ull),
                  (unsigned long long)((g_vuLowerCalls-lc)/100ull));
              lh=g_vuFastMoveHits; lc=g_vuLowerCalls; }
            { extern void ps2xDumpVuCensus(); ps2xDumpVuCensus(); }
            { extern void ps2xDumpVuOccupancy(); ps2xDumpVuOccupancy(); }
            // ===== PLAN 12.2680: FRAME-TIME DISTRIBUTION =====
            // 12.2679: the last 0.10 ms is a TAIL, not a mean -- work is far below the floor, so the
            // average is lifted by occasional long frames. Every instrument in this file reports
            // means; none reports a distribution. Bucket the per-present interval.
            { extern void ps2xDumpFrameHist(); ps2xDumpFrameHist(); }
            { extern std::atomic<unsigned long long> g_vfdLanes, g_vfdFlagDiff, g_vfdValDiff;
              const unsigned long long ln = g_vfdLanes.load(std::memory_order_relaxed);
              if (ln) std::fprintf(stderr, "[vfd] lanes=%llu flagDiff=%llu (%.6f%%) valDiff=%llu (%.6f%%)\n",
                  ln, (unsigned long long)g_vfdFlagDiff.load(std::memory_order_relaxed),
                  100.0*(double)g_vfdFlagDiff.load(std::memory_order_relaxed)/(double)ln,
                  (unsigned long long)g_vfdValDiff.load(std::memory_order_relaxed),
                  100.0*(double)g_vfdValDiff.load(std::memory_order_relaxed)/(double)ln);
              extern std::atomic<unsigned long long> g_vfdBit[4];
              if (ln) std::fprintf(stderr, "[vfdbits] Z=%llu S=%llu U=%llu O=%llu\n",
                  (unsigned long long)g_vfdBit[0].load(std::memory_order_relaxed),
                  (unsigned long long)g_vfdBit[1].load(std::memory_order_relaxed),
                  (unsigned long long)g_vfdBit[2].load(std::memory_order_relaxed),
                  (unsigned long long)g_vfdBit[3].load(std::memory_order_relaxed)); }
            { extern unsigned long long g_pacingOvershootNs, g_pacingOvershootN, g_pacingEarlyN;
              static unsigned long long lo=0ull, lon=0ull, le=0ull;
              const unsigned long long dn = g_pacingOvershootN - lon;
              std::fprintf(stderr, "[pacingover] waits=%llu early=%llu meanOvershoot=%.3f ms  total=%.2f ms/present\n",
                  dn, (unsigned long long)(g_pacingEarlyN - le),
                  dn ? (double)(g_pacingOvershootNs-lo)/1.0e6/(double)dn : 0.0,
                  (double)(g_pacingOvershootNs-lo)/1.0e6/100.0);
              lo=g_pacingOvershootNs; lon=g_pacingOvershootN; le=g_pacingEarlyN; }
            { extern void ps2xDumpEeProf(); ps2xDumpEeProf(); }
            { extern void ps2xStartSampler(); extern void ps2xDumpSampler(); ps2xStartSampler(); ps2xDumpSampler(); }
            { extern unsigned long long g_resume12C760, g_resume12C740, g_resumeOther;
              static unsigned long long a=0ull, b=0ull, c2=0ull;
              std::fprintf(stderr, "[resume] at0x12C760=%llu/present  at0x12C740=%llu/present  other=%llu/present\n",
                  (unsigned long long)((g_resume12C760-a)/100ull),
                  (unsigned long long)((g_resume12C740-b)/100ull),
                  (unsigned long long)((g_resumeOther-c2)/100ull));
              a=g_resume12C760; b=g_resume12C740; c2=g_resumeOther; }
            { extern unsigned long long g_spinYields;
              static unsigned long long ly=0ull;
              std::fprintf(stderr, "[spinyield] yields=%llu/present\n",
                  (unsigned long long)((g_spinYields-ly)/100ull));
              ly=g_spinYields; }
            std::fflush(stderr);
        }
    }
    { extern void ps2xPresentCheckpoint(int); ps2xPresentCheckpoint(1); }   // 12.3189

    // ===== PLAN 12.2087: CLEAR THE Z BUFFER AT THE FRAME BOUNDARY (DIAGNOSTIC SHIM). =====
    // 12.2083/12.2086: the Z test discards 81.7% of all candidates and avgStoredZ rises
    // monotonically toward the 0xFFFFFF ceiling while incoming avgZ falls -- a Z buffer that
    // accumulates across frames and is never reset. Under ZTST=GEQUAL that is self-locking:
    // once a pixel's stored Z is high, no later frame can beat it, so rejection only ever grows.
    // This zeroes the live Z surface once per present so the NEXT frame starts clean.
    //
    // WARNING -- THIS IS A SHIM, NOT A FIX. Hardware does not clear Z spontaneously; the GAME
    // clears it, and the real defect is that the game's clear is not reaching the depth write
    // ([zwrite] CLEAR counters measure exactly that). If this makes the field render, it proves
    // the missing clear is the blocker WITHOUT proving where the clear was lost. Env-gated so the
    // default tree is unchanged and it can be A/B'd against the same build.
    // Authorised by the standing instruction to alter runtime behaviour to reach a playable state.
    {
        static const bool s_zclear = []() {
            const char *e = std::getenv("PS2X_ZCLEAR");
            const bool v = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[zclear] REGISTERED on=%d%c", v ? 1 : 0, 10);
            std::fflush(stderr);
            return v;
        }();
        if (s_zclear)
        {
            const uint32_t zbp = GSInternal::g_zcZbp.load(std::memory_order_relaxed);
            const uint32_t zpsm = GSInternal::g_zcPsm.load(std::memory_order_relaxed);
            const uint32_t fbw = GSInternal::g_zcFbw.load(std::memory_order_relaxed);
            if (fbw != 0u)
            {
                // 12.2087a: the Z surface is only as tall as the SCISSOR (y=0..415 per the debug
                // panel), not 448. Clearing 448 rows ran 32 rows past the end of a 576x416 PSMZ24
                // surface at zbp=0 -- which ends at 0x0EA000, exactly where display buffer B
                // (fbp=117) begins -- so the shim was zeroing 73,728 bytes of the DISPLAY BUFFER.
                // Bound it by the live scissor instead of a hardcoded height.
                const int w = static_cast<int>(fbw) * 64;
                const int h = static_cast<int>(GSInternal::g_zcHeight.load(std::memory_order_relaxed));
                for (int yy = 0; yy < h; ++yy)
                    for (int xx = 0; xx < w; ++xx)
                        WriteVramUnlocked(zpsm, zbp, fbw, xx, yy, 0u);
                static unsigned long long s_zc = 0ull;
                if ((++s_zc % 60ull) == 1ull)
                    std::fprintf(stderr, "[zclear] cleared zbp=%u zpsm=%u fbw=%u (%dx%d) frame#%llu%c",
                                 zbp, zpsm, fbw, w, h, s_zc, 10);
            }
            else
            {
                static bool s_warned = false;
                if (!s_warned) { s_warned = true;
                    std::fprintf(stderr, "[zclear] NO Z SURFACE SEEN YET -- nothing cleared%c", 10); }
            }
            std::fflush(stderr);
        }
    }
    { extern void ps2xPresentCheckpoint(int); ps2xPresentCheckpoint(2); }   // 12.3189
    // Snapshot local memory under the backend lock, then perform the expensive
    // display conversion without holding the producer-side raster lock.
    thread_local std::vector<uint8_t> snapshot;
    SnapshotVram(snapshot);
    if (snapshot.empty())
        return {};

    // ===== PLAN 12.2450: DUMP VRAM SO IT CAN BE COMPARED WITH A REAL EMULATOR =====
    // Every "bit-exact" figure in 12.2389-12.2449 is the GPU kernel against this port's OWN CPU
    // rasteriser -- a self-consistency check, not a correctness one, and this file has recorded
    // several places where the CPU deliberately differs from hardware. A PCSX2 save state's
    // GS.bin carries the real 4 MB of GS local memory at offset 509, so a dump of ours at a
    // comparable point is directly comparable for the first time.
    {
        static const char *s_out = std::getenv("PS2X_VRAMOUT");
        static const unsigned long long s_at = []() -> unsigned long long {
            const char *e = std::getenv("PS2X_VRAMAT");
            return (e && e[0]) ? (unsigned long long)std::atoll(e) : 250ull;
        }();
        static bool s_done = false;
        if (s_out != nullptr && s_out[0] != 0 && !s_done
            && GSInternal::g_presentTick >= s_at)
        {
            s_done = true;
            if (FILE *f = std::fopen(s_out, "wb"))
            {
                std::fwrite(snapshot.data(), 1, snapshot.size(), f);
                std::fclose(f);
                std::fprintf(stderr, "[vramout] wrote %zu bytes to %s at present %llu%c",
                             snapshot.size(), s_out,
                             (unsigned long long)GSInternal::g_presentTick, 10);
            }
            else
            {
                std::fprintf(stderr, "[vramout] could not open %s%c", s_out, 10);
            }
            std::fflush(stderr);
        }
    }
    { extern void ps2xPresentCheckpoint(int); ps2xPresentCheckpoint(3); }   // 12.3189

    // ===== PLAN 12.2089: WHERE IS THE CONTENT, PHYSICALLY? =====
    // Two instruments disagree irreconcilably. NoteRasterWrite -- counted AT the VRAM store,
    // after FBMSK -- reports 8,031,717 non-zero pixels written into fbp=117 and 7,744,997 into
    // fbp=304 by an unblended (abe=0) copy from tbp0=5984 (= fbp=187). [dispvram] reads those
    // same two buffers back and reports 100.0% zero, luma max 0. One of them is wrong, and
    // arguing about which has already cost ~40 sections (12.2048-12.2088).
    //
    // This settles it WITHOUT trusting either: scan the whole 4 MB snapshot and report, per
    // 8 KB page (= one FBP unit), how many non-zero 32-bit words it holds. Content cannot hide
    // from a full linear scan -- no psm, no bw, no swizzle, no page table is consulted. Whatever
    // page the pixels are actually in will show up, and its index IS the fbp they landed at.
    {
        static const bool s_scan = []() {
            const char *e = std::getenv("PS2X_VRAMSCAN");
            const bool v = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[vramscan] REGISTERED on=%d%c", v ? 1 : 0, 10);
            std::fflush(stderr);
            return v;
        }();
        if (s_scan)
        {
            static unsigned long long s_n = 0ull;
            const unsigned long long n = ++s_n;
            static const unsigned long long s_every = []() {
                const char *e = std::getenv("PS2X_VRAMSCAN_EVERY");
                const unsigned long long v = (e != nullptr) ? std::strtoull(e, nullptr, 10) : 30ull;
                return v ? v : 30ull;
            }();
            // ===== PLAN 12.2094: SCAN EVERY FRAME ONCE THERE IS SOMETHING TO SEE. =====
            // The field does not start rendering until ~frame 1201 of a 900 s run, so a fixed
            // "every 60th frame" cadence yields ONE sample of the only phase that matters --
            // the same coarse-sampling failure as the capped probes in 12.2091/12.2092. Cheap
            // trigger: peek at a single page of the render target; the moment it is non-empty,
            // switch to scanning every frame. Costs one 2 KB peek per frame before that.
            bool rtLive = false;
            {
                const uint32_t *w =
                    reinterpret_cast<const uint32_t *>(snapshot.data() + 187u * 8192u);
                for (size_t i = 0u; i < 512u; ++i) if (w[i] != 0u) { rtLive = true; break; }
            }
            if ((n % s_every) == 1ull || rtLive)
            {
                const size_t bytes = snapshot.size();
                const size_t pages = bytes / 8192u;   // 8 KB = one FBP/ZBP unit
                std::fprintf(stderr, "[vramscan] frame#%llu snapshot=%zu bytes, %zu pages%c",
                             n, bytes, pages, 10);
                size_t totalNZ = 0u, pagesNZ = 0u;
                for (size_t pg = 0u; pg < pages; ++pg)
                {
                    const uint32_t *w =
                        reinterpret_cast<const uint32_t *>(snapshot.data() + pg * 8192u);
                    // ===== PLAN 12.2096: COUNT RGB, NOT JUST "ANY BIT SET". =====
                    // This scan counted w[i] != 0, i.e. ALL 32 BITS INCLUDING ALPHA, while
                    // [texsample]/srcNonZero count (w & 0x00FFFFFF). A pixel of 0x80000000
                    // (RGB black, A=128) is "2048/2048 FULL" here and "100% zero" there -- both
                    // correct, measuring different things. The rastdump rows show fbp=187 taking
                    // whole-screen untextured fills with aMin=aMax=128 and wrNonZero=0, so the
                    // "FULL" render target of 12.2089-12.2092 may be an ALPHA map. Count both.
                    size_t nz = 0u, nzRgb = 0u;
                    for (size_t i = 0u; i < 2048u; ++i)
                    {
                        if (w[i] != 0u) ++nz;
                        if ((w[i] & 0x00FFFFFFu) != 0u) ++nzRgb;
                    }
                    if (nz != 0u)
                    {
                        ++pagesNZ; totalNZ += nz;
                        // Only print pages with real content, and name the known surfaces.
                        if (nz > 0u)
                            std::fprintf(stderr,
                                "[vramscan]   page %4zu (fbp=%4zu, 0x%06zX) nonZero=%4zu/2048 (%5.1f%%) nonZeroRGB=%4zu%s%c",
                                pg, pg, pg * 8192u, nz, 100.0 * (double)nz / 2048.0, nzRgb,
                                (pg >= 187u && pg < 187u + 70u) ? "  <== RENDER-TGT fbp=187"
                                  : (pg >= 304u && pg < 304u + 70u) ? "  <== DISPLAY-A fbp=304"
                                  : (pg >= 117u && pg < 117u + 70u) ? "  <== DISPLAY-B fbp=117"
                                  : (pg < 117u) ? "  <== Z surface (zbp=0)" : "",
                                10);
                    }
                }
                std::fprintf(stderr,
                    "[vramscan] TOTAL non-zero words=%zu across %zu/%zu pages%c",
                    totalNZ, pagesNZ, pages, 10);
                // ===== PLAN 12.2093: SNAPSHOT vs LIVE VRAM, SAME PAGES, SAME INSTANT. =====
                // 12.2092: the copy demonstrably WORKS in the field phase -- per-window rastdump
                // shows fbp=117 and fbp=304 each receiving 94,049 non-zero pixels out of 143,360
                // (= exactly one 640x224 display buffer). Yet this scan reports pages 117..186 and
                // 304..373 as entirely zero. The scan reads `snapshot` (from SnapshotVram); the
                // rasteriser writes `g_ps2xVram`. If those two disagree for the SAME pages at the
                // SAME instant, the snapshot -- not the renderer -- is what blacks out the screen,
                // because Present converts the snapshot. Compare them directly rather than infer.
                if (g_ps2xVram != nullptr)
                {
                    struct R { const char *name; size_t lo, hi; };
                    const R regions[4] = { {"Z/zbp=0", 0u, 116u}, {"DISPLAY-B/fbp=117", 117u, 186u},
                                           {"RENDER-TGT/fbp=187", 187u, 303u},
                                           {"DISPLAY-A/fbp=304", 304u, 373u} };
                    for (const R &rg : regions)
                    {
                        size_t snapNZ = 0u, liveNZ = 0u, differ = 0u, snapRGB = 0u, liveRGB = 0u;
                        for (size_t pg = rg.lo; pg <= rg.hi && pg < pages; ++pg)
                        {
                            const uint32_t *sw =
                                reinterpret_cast<const uint32_t *>(snapshot.data() + pg * 8192u);
                            const uint32_t *lw =
                                reinterpret_cast<const uint32_t *>(g_ps2xVram + pg * 8192u);
                            for (size_t i = 0u; i < 2048u; ++i)
                            {
                                if (sw[i] != 0u) ++snapNZ;
                                if (lw[i] != 0u) ++liveNZ;
                                if ((sw[i] & 0x00FFFFFFu) != 0u) ++snapRGB;
                                if ((lw[i] & 0x00FFFFFFu) != 0u) ++liveRGB;
                                if (sw[i] != lw[i]) ++differ;
                            }
                        }
                        std::fprintf(stderr,
                            "[vramcmp]   %-20s snapNZ=%-8zu snapRGB=%-8zu liveNZ=%-8zu liveRGB=%-8zu differ=%-8zu%s%c",
                            rg.name, snapNZ, snapRGB, liveNZ, liveRGB, differ,
                            (snapNZ > 0u && snapRGB == 0u) ? "   <<< ALPHA ONLY -- NO COLOUR"
                              : (differ != 0u ? "   <<< SNAPSHOT != LIVE" : ""), 10);
                    }
                }
                std::fflush(stderr);
            }
        }
    }
    { extern void ps2xPresentCheckpoint(int); ps2xPresentCheckpoint(4); }   // 12.3189

    // Ã‚Â§12.1384: DUMP A RENDER TARGET'S ACTUAL CONTENTS, at present time, beside the presented frame.
    // Every instrument in this project is a cumulative census (rule dcccxxx) and they all agree that
    // 5984 is 64-68 % non-black across 89 M samples while the screen is ONE flat colour (Ã‚Â§12.1383).
    // Those are only compatible if a late pass covers everything, and no counter can see that. This
    // looks at the buffer. PS2X_DUMP_RT=<fbpBlock>, PS2X_DUMP_RT_BW=<fbw units of 64px, default 9>,
    // PS2X_DUMP_RT_EVERY=<n presents, default 300>, PS2X_DUMP_RT_MAX=<files, default 6>.
    {
        static const uint32_t s_rtBlk = []() -> uint32_t {
            const char *e = std::getenv("PS2X_DUMP_RT");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
        }();
        if (s_rtBlk != 0u && m_vram != nullptr)
        {
            static const uint32_t s_bw = []() -> uint32_t {
                const char *e = std::getenv("PS2X_DUMP_RT_BW");
                return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 9u;
            }();
            static const uint32_t s_every = []() -> uint32_t {
                const char *e = std::getenv("PS2X_DUMP_RT_EVERY");
                return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 300u;
            }();
            static const uint32_t s_max = []() -> uint32_t {
                const char *e = std::getenv("PS2X_DUMP_RT_MAX");
                return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 6u;
            }();
            static uint32_t s_calls = 0u;
            static uint32_t s_written = 0u;
            // ===== PLAN 12.2101: DO NOT SPEND THE DUMP BUDGET ON EMPTY FRAMES. =====
            // The field is not reached until ~frame 1200 of a 1500 s run, so a fixed
            // "every Nth present, stop after MAX files" schedule burns its entire budget on the
            // black boot phase and produces MAX empty images -- which then read as "the surface is
            // empty". That has now cost four runs (12.2091, 12.2092, 12.2098, and the fbp=117
            // dump). Peek at the surface first and skip the write entirely while it is blank, so
            // every file on disk is a frame that actually had content.
            // PS2X_DUMP_RT_ALLOWEMPTY=1 restores the old behaviour.
            bool rtHasContent = true;
            {
                static const bool s_allowEmpty = [] {
                    const char *e = std::getenv("PS2X_DUMP_RT_ALLOWEMPTY");
                    return e != nullptr && e[0] != '0';
                }();
                if (!s_allowEmpty && m_vram != nullptr)
                {
                    rtHasContent = false;
                    const uint32_t w0 = s_bw * 64u;
                    // 12.2207: was `y < 448u`, so the "skip empty frames" gate sampled 448 rows even when
                // PS2X_DUMP_RT_H bounded the dump -- i.e. frame SELECTION was decided by VRAM outside
                // the region being measured (for 5984, that is 9728's territory). Two of six dump slots
                // were burned on frames that are black inside the bounded extent.
                static const uint32_t s_gateH = []() -> uint32_t {
                    const char *e = std::getenv("PS2X_DUMP_RT_H");
                    const uint32_t v = e ? (uint32_t)std::strtoul(e, nullptr, 10) : 448u;
                    return (v == 0u || v > 1024u) ? 448u : v;
                }();
                for (uint32_t y = 0u; y < s_gateH && !rtHasContent; y += 8u)
                        for (uint32_t x = 0u; x < w0; x += 8u)
                        {
                            const uint32_t c = ReadVramUnlocked(GS_PSM_CT32, s_rtBlk,
                                                                s_bw ? s_bw : 1u, x, y);
                            if ((c & 0x00FFFFFFu) != 0u) { rtHasContent = true; break; }
                        }
                }
            }
            if (rtHasContent && (s_calls++ % (s_every ? s_every : 1u)) == 0u && s_written < s_max)
            {
                const uint32_t w = s_bw * 64u;
                // 12.2204: h was hardcoded to 448, making every rt_*/rtA_* dump a MOSAIC. At bw=2 a 32-row
                // band is 2 pages = 64 blocks, so a 448-row dump spans 896 blocks -- and the dumps of blocks
                // 12544 and 12608 (64 blocks apart) overlap by 832 of 896, which is why they gave
                // byte-identical rows one band apart and were mistaken for two corroborating buffers
                // (12.2203c). Every per-buffer claim in 12.2198-12.2203 inherits this defect.
                static const uint32_t s_rtH = []() -> uint32_t {
                    const char *e = std::getenv("PS2X_DUMP_RT_H");
                    const uint32_t v = e ? (uint32_t)std::strtoul(e, nullptr, 10) : 448u;
                    return (v == 0u || v > 1024u) ? 448u : v;
                }();
                const uint32_t h = s_rtH;
                char path[256];
                // ===== PLAN 12.2167: DUMP THE ALPHA PLANE. NOTHING IN THE TREE COULD READ IT. =====
                // Four sections (12.2163-12.2166) have argued about block 5984's alpha from write-side
                // counters and from what the sampler returned, because PS2X_DUMP_RT writes P6 PPM --
                // RGB only -- and drops the alpha byte. The two surviving explanations for the empty
                // after-image differ precisely in what the MEMORY holds:
                //   uniformly 128        -> the 0x80 writes are the last writer; it is fine-grained ordering
                //   contains 0x00/0x26   -> the memory has sub-128 alpha and the FETCH returns 128 anyway
                // A P5 greyscale plane of the alpha byte separates them with no model and no ordering
                // assumption. Written beside the colour dump, same geometry, same instant.
                {
                    char apath[256];
                    std::snprintf(apath, sizeof(apath), "runs/logs/rtA_%u_%03u_%ux%u.pgm",
                                  s_rtBlk, s_written, w, h);
                    if (FILE *af = std::fopen(apath, "wb"))
                    {
                        std::fprintf(af, "P5%c%u %u%c255%c", 10, w, h, 10, 10);
                        std::vector<uint8_t> arow(w);
                        unsigned long long aHist[256] = {};
                        for (uint32_t y = 0u; y < h; ++y)
                        {
                            for (uint32_t x = 0u; x < w; ++x)
                            {
                                const uint32_t c = ReadVramUnlocked(GS_PSM_CT32, s_rtBlk, s_bw, x, y);
                                const uint8_t av = (uint8_t)((c >> 24) & 0xFFu);
                                arow[x] = av; ++aHist[av];
                            }
                            std::fwrite(arow.data(), 1, arow.size(), af);
                        }
                        std::fclose(af);
                        // 12.2171: print the frame's own content measure ON THE SAME LINE. The
                        // 12.2167 chain was built on index 000, which has 89 non-black pixels of
                        // 258,048 -- a blank frame that looked identical to a populated one because
                        // the alpha histogram and the non-black count lived in different probes.
                        unsigned long long nbRGB = 0ull;
                        for (uint32_t yy = 0u; yy < h; ++yy)
                            for (uint32_t xx = 0u; xx < w; ++xx)
                                if ((ReadVramUnlocked(GS_PSM_CT32, s_rtBlk, s_bw, xx, yy) & 0x00FFFFFFu) != 0u)
                                    ++nbRGB;
                        std::fprintf(stderr, "[rtalpha] %s | nonBlackRGB=%llu/%u (%.1f%%)%s | ALPHA byte:",
                                     apath, nbRGB, w * h, 100.0 * (double)nbRGB / (double)(w * h),
                                     (nbRGB * 20ull < (unsigned long long)(w * h))
                                         ? "  <<< BLANK FRAME -- DO NOT QUOTE" : "");
                        unsigned shown = 0u;
                        for (unsigned v = 0u; v < 256u && shown < 10u; ++v)
                            if (aHist[v]) { std::fprintf(stderr, " %u(0x%02X):%llu", v, v,
                                                         (unsigned long long)aHist[v]); ++shown; }
                        unsigned long long lo = 0ull, tot = 0ull;
                        for (unsigned v = 0u; v < 256u; ++v) { tot += aHist[v]; if (v < 128u) lo += aHist[v]; }
                        std::fprintf(stderr, " | alpha<128: %llu of %llu (%.2f%%)%c",
                                     lo, tot, tot ? 100.0 * (double)lo / (double)tot : 0.0, 10);
                        std::fflush(stderr);
                    }
                }
                std::snprintf(path, sizeof(path), "runs/logs/rt_%u_%03u_%ux%u.ppm", s_rtBlk,
                              s_written, w, h);
                if (FILE *f = std::fopen(path, "wb"))
                {
                    std::fprintf(f, "P6\n%u %u\n255\n", w, h);
                    std::vector<uint8_t> row(static_cast<size_t>(w) * 3u);
                    uint64_t nz = 0ull;
                    for (uint32_t y = 0u; y < h; ++y)
                    {
                        for (uint32_t x = 0u; x < w; ++x)
                        {
                            // S12.2075: which INSTANCE and which BUFFER is this dump reading?
                            // [vramid] proves m_vram != g_ps2xVram (two 4MB allocations). The RT
                            // dump reads m_vram, the same member the write path names -- so the
                            // split alone does not explain empty dumps UNLESS this dump runs on a
                            // different GSCpuBackend instance. The write path prints backend=%p for
                            // exactly this comparison; print ours once so they can be matched.
                            {
                                static const int s_once = [this]{
                                    std::fprintf(stderr,
                                        "%c[vramid] RTDUMP path this=%p m_vram=%p global=%p%c",
                                        10, (const void *)this, (const void *)m_vram,
                                        (const void *)g_ps2xVram, 10);
                                    std::fflush(stderr); return 0; }();
                                (void)s_once;
                            }
                            const uint32_t px = GSMem::ReadCT32(m_vram, s_rtBlk, s_bw, x, y);
                            row[x * 3u + 0u] = static_cast<uint8_t>(px & 0xFFu);
                            row[x * 3u + 1u] = static_cast<uint8_t>((px >> 8) & 0xFFu);
                            row[x * 3u + 2u] = static_cast<uint8_t>((px >> 16) & 0xFFu);
                            if ((px & 0x00FFFFFFu) != 0u) ++nz;
                        }
                        std::fwrite(row.data(), 1, row.size(), f);
                    }
                    std::fclose(f);
                    std::printf("\n[dumprt] wrote %s nonBlack=%llu/%u (present call %u)", path,
                                (unsigned long long)nz, w * h, s_calls - 1u);
                    std::fflush(stdout);
                }
                ++s_written;
            }
        }
    }
    { extern void ps2xPresentCheckpoint(int); ps2xPresentCheckpoint(5); }   // 12.3189

    // Ãƒâ€šÃ‚Â§12.1201: complete the [vramid] triangle. SAMPLER and UPLOADER already publish their
    // (this, m_vram); the PRESENTER never did, which is why twenty sections of "writes verify,
    // reads are zero" stayed unreconciled. If this pointer differs from the other two, the
    // presenter is looking at a different 4 MB buffer and every one of those sections collapses
    // into one bug.
    {
        static const bool s_id = [] {
            const char *e = std::getenv("PS2X_VRAMID");
            return e != nullptr && e[0] != '0';
        }();
        if (s_id)
        {
            static std::atomic<uint32_t> s_k{0u};
            if (s_k.fetch_add(1u, std::memory_order_relaxed) < 3u)
                std::fprintf(stderr, "\n[vramid] PRESENTER this=%p m_vram=%p size=%u\n",
                             (const void *)this, (const void *)m_vram, m_vramSize);
        }
    }
    { extern void ps2xPresentCheckpoint(int); ps2xPresentCheckpoint(6); }   // 12.3189
    // Ãƒâ€šÃ‚Â§12.1200: BISECT the all-black present. The rasteriser deposits 1.19e9 non-black pixels
    // (Ãƒâ€šÃ‚Â§12.1196) yet the presenter emits an all-zero 640x448 frame. Exactly one of these is true:
    // the SNAPSHOT is empty of content (the copy or the source VRAM is wrong), or the snapshot has
    // content and the presenter READS THE WRONG PART of it. Reporting the snapshot's own non-zero
    // byte count separates the two without assuming either. Gated by PS2X_PRESRC=<every-n>.
    {
        static const uint32_t s_every = []() -> uint32_t {
            const char *e = std::getenv("PS2X_PRESRC");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
        }();
        static uint32_t s_calls = 0u;
        if (s_every != 0u && (s_calls++ % s_every) == 0u)
        {
            uint64_t nz = 0ull;
            uint64_t firstNz = ~0ull;
            for (size_t i = 0; i < snapshot.size(); ++i)
            {
                if (snapshot[i] != 0u)
                {
                    ++nz;
                    if (firstNz == ~0ull)
                        firstNz = i;
                }
            }
            // Ãƒâ€šÃ‚Â§12.1202: wall-clock (rule dccxl) and the write counters (rule dccxli) travel WITH the
            // emptiness number. "nonZero=0 vramWrites=0" means nothing has drawn yet; "nonZero=0
            // vramWrites=large" means writes are landing somewhere this snapshot cannot see. The
            // two are indistinguishable without this and I published the wrong one once already.
            static const auto s_t0 = std::chrono::steady_clock::now();
            const double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - s_t0).count();
            // Ã‚Â§12.1289: FULL per-destination upload census, to be set against the per-TBP0 texture
            // census. Ã‚Â§12.1288's destination list came from ~12 LOGGED uploads out of ok=2246 -- a
            // throttled sample, not a census, and rules (dcclxxii)/(dcclxxvi) say a throttle is a
            // filter. This counts EVERY accepted upload so "the game never uploads to 15488" can be
            // asserted rather than guessed.
            {
                for (uint32_t s = 0u; s < 3u; ++s)
                {
                    std::printf("\n[order] bp=%u lastProducer=%s", GSInternal::kWatchBp[s],
                                GSInternal::g_lastCatAt[s] < GSInternal::WR_COUNT
                                    ? GSInternal::kWrCatName[GSInternal::g_lastCatAt[s]] : "none");
                    for (uint32_t a = 0u; a < GSInternal::WR_COUNT; ++a)
                        for (uint32_t b = 0u; b < GSInternal::WR_COUNT; ++b)
                            if (GSInternal::g_edge[s][a][b])
                                std::printf(" | %s->%s x%llu", GSInternal::kWrCatName[a],
                                            GSInternal::kWrCatName[b],
                                            (unsigned long long)GSInternal::g_edge[s][a][b]);
                    for (uint32_t a = 0u; a < GSInternal::WR_COUNT; ++a)
                        if (GSInternal::g_maxRun[s][a])
                            std::printf(" | maxRun(%s)=%llu", GSInternal::kWrCatName[a],
                                        (unsigned long long)GSInternal::g_maxRun[s][a]);
                }
                std::printf("\n[uvcensus] distinct=%u", GSInternal::g_uvCount);
                for (uint32_t i = 0u; i < GSInternal::g_uvCount; ++i)
                    std::printf("\n   tgtBlk=%-6u <- tbp0=%-6u fst=%u u=[%.1f..%.1f] v=[%.1f..%.1f] n=%-12llu beyondW=%-12llu",
                                GSInternal::g_uvByEdge[i].fbp << 5, GSInternal::g_uvByEdge[i].tbp0,
                                GSInternal::g_uvByEdge[i].fst,
                                GSInternal::g_uvByEdge[i].uMin, GSInternal::g_uvByEdge[i].uMax,
                                GSInternal::g_uvByEdge[i].vMin, GSInternal::g_uvByEdge[i].vMax,
                                (unsigned long long)GSInternal::g_uvByEdge[i].n,
                                (unsigned long long)GSInternal::g_uvByEdge[i].beyondWidth);
                // Â§12.1316: geometry budget printed alongside the pixel census, so "distinct=13" can
                // be read against how many primitives actually arrived.
                {
                    std::printf("\n[geom] primsSubmitted=%llu |",
                                (unsigned long long)GSInternal::g_primsSubmitted);
                    for (uint32_t t = 0u; t < 8u; ++t)
                        if (GSInternal::g_primsByType[t])
                            std::printf(" %s=%llu", GSInternal::kPrimName[t],
                                        (unsigned long long)GSInternal::g_primsByType[t]);
                }
                // Ã‚Â§12.1383: distinct-colour census of one texture, as SAMPLED.
                if (GSInternal::TexBinWatch() != 0xFFFFFFFFu)
                {
                    uint32_t used = 0u;
                    for (uint32_t b = 0u; b < 512u; ++b)
                        if (GSInternal::g_texBin[b] != 0ull) ++used;
                    std::printf("\n[texbins] tbp0=%u samples=%llu bins=%u/512 top:",
                                GSInternal::TexBinWatch(),
                                (unsigned long long)GSInternal::g_texBinTotal, used);
                    uint32_t pk[8];
                    uint32_t nk = 0u;
                    while (nk < 8u)
                    {
                        uint32_t best = 0xFFFFFFFFu;
                        uint64_t bestN = 0ull;
                        for (uint32_t b = 0u; b < 512u; ++b)
                        {
                            bool taken = false;
                            for (uint32_t j = 0u; j < nk; ++j)
                                if (pk[j] == b) { taken = true; break; }
                            if (taken) continue;
                            if (GSInternal::g_texBin[b] > bestN) { best = b; bestN = GSInternal::g_texBin[b]; }
                        }
                        if (best == 0xFFFFFFFFu) break;
                        pk[nk++] = best;
                        std::printf(" ~%02X%02X%02X:%llu(%.1f%%)",
                                    ((best >> 6) & 7u) * 36u, ((best >> 3) & 7u) * 36u,
                                    (best & 7u) * 36u, (unsigned long long)GSInternal::g_texBin[best],
                                    100.0 * (double)GSInternal::g_texBin[best] /
                                        (double)(GSInternal::g_texBinTotal ? GSInternal::g_texBinTotal : 1ull));
                    }
                }
                // Ã‚Â§12.1380: ordering -- at each sample of the watched block, was its most recent
                // write black or coloured? This is the one question a run total cannot answer.
                if (GSInternal::OrderWatchBlock() != 0u)
                {
                    const unsigned long long afterZero = (unsigned long long)GSInternal::g_ordReadAfterZero;
                    const unsigned long long afterCol = (unsigned long long)GSInternal::g_ordReadAfterColour;
                    const unsigned long long tot = afterZero + afterCol;
                    std::printf("\n[orderwatch] block=%u reads: afterBlackWrite=%llu (%5.1f%%) "
                                "afterColourWrite=%llu (%5.1f%%) beforeAnyWrite=%llu | "
                                "samplesReturningColour=%llu",
                                GSInternal::OrderWatchBlock(), afterZero,
                                100.0 * (double)afterZero / (double)(tot ? tot : 1ull),
                                afterCol,
                                100.0 * (double)afterCol / (double)(tot ? tot : 1ull),
                                (unsigned long long)GSInternal::g_ordReadNoWrite,
                                (unsigned long long)GSInternal::g_ordReadSrcNonZero);
                }
                // Ã‚Â§12.1377: stored-alpha histogram either side of the FBA stamp.
                if (GSInternal::AlphaWatchBlock() != 0u)
                {
                    std::printf("\n[alphahunt] watchBlock=%u writes=%llu fbaApplied=%llu fbaSkipped=%llu",
                                GSInternal::AlphaWatchBlock(),
                                (unsigned long long)GSInternal::g_aTotal,
                                (unsigned long long)GSInternal::g_aFbaOn,
                                (unsigned long long)GSInternal::g_aFbaOff);
                    for (uint32_t phase = 0u; phase < 2u; ++phase)
                    {
                        const uint64_t *tab = (phase == 0u) ? GSInternal::g_aPre : GSInternal::g_aPost;
                        std::printf("\n   %s:", (phase == 0u) ? "preFBA " : "postFBA");
                        uint32_t pk[6];
                        uint32_t nk = 0u;
                        while (nk < 6u)
                        {
                            uint32_t best = 0xFFFFFFFFu;
                            uint64_t bestN = 0ull;
                            for (uint32_t v = 0u; v < 256u; ++v)
                            {
                                bool taken = false;
                                for (uint32_t j = 0u; j < nk; ++j)
                                    if (pk[j] == v) { taken = true; break; }
                                if (taken) continue;
                                if (tab[v] > bestN) { best = v; bestN = tab[v]; }
                            }
                            if (best == 0xFFFFFFFFu) break;
                            pk[nk++] = best;
                            std::printf(" a=%u(0x%02X):%llu", best, best, (unsigned long long)tab[best]);
                        }
                    }
                    // Ã‚Â§12.1378: same alpha, split by the draw that produced it.
                    std::printf("\n   by producer (keys=%u overflow=%llu):",
                                GSInternal::g_aByCount, (unsigned long long)GSInternal::g_aByOverflow);
                    for (uint32_t i = 0u; i < GSInternal::g_aByCount; ++i)
                    {
                        const GSInternal::AlphaEnt &ae = GSInternal::g_aBy[i];
                        std::printf("\n      tbp0=%-6u tme=%u tfx=%u abe=%u n=%-12llu alpha:",
                                    ae.tbp0, ae.tme, ae.tfx, ae.abe, (unsigned long long)ae.n);
                        uint32_t pk[4];
                        uint32_t nk = 0u;
                        while (nk < 4u)
                        {
                            uint32_t best = 0xFFFFFFFFu;
                            uint64_t bestN = 0ull;
                            for (uint32_t v = 0u; v < 256u; ++v)
                            {
                                bool taken = false;
                                for (uint32_t j = 0u; j < nk; ++j)
                                    if (pk[j] == v) { taken = true; break; }
                                if (taken) continue;
                                if (ae.hist[v] > bestN) { best = v; bestN = ae.hist[v]; }
                            }
                            if (best == 0xFFFFFFFFu) break;
                            pk[nk++] = best;
                            std::printf(" 0x%02X:%llu", best, (unsigned long long)ae.hist[best]);
                        }
                    }
                }
                // Ã‚Â§12.1373: colour histogram of the watched framebuffer, most-written first.
                if (GSInternal::FlatWatchBlock() != 0u)
                {
                    std::printf("\n[flathunt] watchBlock=%u writes=%llu exactTableDistinct=%u"
                                " exactTableOverflow=%llu (exact table is FIRST-32, read the BINS)",
                                GSInternal::FlatWatchBlock(),
                                (unsigned long long)GSInternal::g_flatTotal,
                                GSInternal::g_flatCount,
                                (unsigned long long)GSInternal::g_flatOverflow);
                    {
                        uint32_t binsUsed = 0u;
                        for (uint32_t b = 0u; b < 512u; ++b)
                            if (GSInternal::g_flatBin[b] != 0ull) ++binsUsed;
                        std::printf("\n   [bins3] used=%u/512 (cannot overflow) top:", binsUsed);
                        uint32_t pk[8];
                        uint32_t nk = 0u;
                        while (nk < 8u)
                        {
                            uint32_t best = 0xFFFFFFFFu;
                            uint64_t bestN = 0ull;
                            for (uint32_t b = 0u; b < 512u; ++b)
                            {
                                bool taken = false;
                                for (uint32_t j = 0u; j < nk; ++j)
                                    if (pk[j] == b) { taken = true; break; }
                                if (taken) continue;
                                if (GSInternal::g_flatBin[b] > bestN)
                                {
                                    best = b;
                                    bestN = GSInternal::g_flatBin[b];
                                }
                            }
                            if (best == 0xFFFFFFFFu) break;
                            pk[nk++] = best;
                            std::printf("\n      bin r=%u g=%u b=%u (~%02X%02X%02X) n=%-12llu (%5.1f%%)"
                                        " lastWriter tbp0=%-6u tme=%u texPsm=%u tfx=%u",
                                        (best >> 6) & 7u, (best >> 3) & 7u, best & 7u,
                                        (((best >> 6) & 7u) * 36u), (((best >> 3) & 7u) * 36u),
                                        ((best & 7u) * 36u),
                                        (unsigned long long)GSInternal::g_flatBin[best],
                                        100.0 * (double)GSInternal::g_flatBin[best] /
                                            (double)(GSInternal::g_flatTotal ? GSInternal::g_flatTotal : 1ull),
                                        GSInternal::g_flatBinTbp0[best],
                                        (GSInternal::g_flatBinGeom[best] >> 20) & 1u,
                                        GSInternal::g_flatBinGeom[best] & 0x3Fu,
                                        (GSInternal::g_flatBinGeom[best] >> 6) & 0x3u);
                        }
                    }
                    // Top-8 by count WITHOUT mutating the table: this report fires repeatedly and a
                    // "consume by zeroing" pick would corrupt every later one.
                    uint32_t picked[8];
                    uint32_t nPicked = 0u;
                    while (nPicked < 8u)
                    {
                        uint32_t best = 0xFFFFFFFFu;
                        uint64_t bestN = 0ull;
                        for (uint32_t i = 0u; i < GSInternal::g_flatCount; ++i)
                        {
                            bool taken = false;
                            for (uint32_t j = 0u; j < nPicked; ++j)
                                if (picked[j] == i) { taken = true; break; }
                            if (taken) continue;
                            if (GSInternal::g_flat[i].n > bestN)
                            {
                                best = i;
                                bestN = GSInternal::g_flat[i].n;
                            }
                        }
                        if (best == 0xFFFFFFFFu) break;
                        picked[nPicked++] = best;
                        const GSInternal::FlatEnt &fe = GSInternal::g_flat[best];
                        std::printf("\n   rgb=0x%06X n=%-12llu (%5.1f%%) lastWriter: tbp0=%-6u tme=%u"
                                    " texPsm=%-3u tfx=%u alphaLo=0x%03X",
                                    fe.rgb, (unsigned long long)fe.n,
                                    100.0 * (double)fe.n /
                                        (double)(GSInternal::g_flatTotal ? GSInternal::g_flatTotal : 1ull),
                                    fe.tbp0, fe.tme, fe.texGeom & 0x3Fu,
                                    (fe.texGeom >> 6) & 0x3u, (fe.texGeom >> 8) & 0xFFFu);
                    }
                }
                // Ã‚Â§12.1385: COLOUR x PRODUCER, keyed jointly. The `lastWriter` column above cannot
                // support an attribution -- it is overwritten on every hit. This can.
                if (GSInternal::FlatWatchBlock() != 0u)
                {
                    std::printf("\n   [flatjoint] keys=%u overflow=%llu (colour bin x producing draw):",
                                GSInternal::g_fjCount, (unsigned long long)GSInternal::g_fjOverflow);
                    uint32_t pj[10];
                    uint32_t nj = 0u;
                    while (nj < 10u)
                    {
                        uint32_t best = 0xFFFFFFFFu;
                        uint64_t bestN = 0ull;
                        for (uint32_t i = 0u; i < GSInternal::g_fjCount; ++i)
                        {
                            bool taken = false;
                            for (uint32_t j = 0u; j < nj; ++j)
                                if (pj[j] == i) { taken = true; break; }
                            if (taken) continue;
                            if (GSInternal::g_fj[i].n > bestN) { best = i; bestN = GSInternal::g_fj[i].n; }
                        }
                        if (best == 0xFFFFFFFFu) break;
                        pj[nj++] = best;
                        const GSInternal::FlatJoint &fj = GSInternal::g_fj[best];
                        std::printf("\n      ~%02X%02X%02X <- tbp0=%-6u tme=%u tfx=%u abe=%u n=%-12llu (%5.1f%%)",
                                    ((fj.bin >> 6) & 7u) * 36u, ((fj.bin >> 3) & 7u) * 36u,
                                    (fj.bin & 7u) * 36u, fj.tbp0, fj.tme, fj.tfx, fj.abe,
                                    (unsigned long long)fj.n,
                                    100.0 * (double)fj.n /
                                        (double)(GSInternal::g_flatTotal ? GSInternal::g_flatTotal : 1ull));
                    }
                }
                std::printf("\n[rastcensus] distinct=%u overflow=%llu (cand=pre-scissor, wr=at VRAM write)",
                            GSInternal::g_rastCount, (unsigned long long)GSInternal::g_rastOverflow);
                for (uint32_t i = 0u; i < GSInternal::g_rastCount; ++i)
                {
                    // Ã‚Â§12.1300: format string and argument list rewritten as ONE unit. The previous
                    // version added `test=0x%llX` to the format in one edit and the argument in
                    // another; the second never applied, so every column after `alpha` was shifted by
                    // one and the table printed impossible rows. TEST is decoded here rather than
                    // dumped raw so the answer is readable without hand-decoding hex.
                    const GSInternal::RastEnt &e = GSInternal::g_rastByFbp[i];
                    const unsigned ate = static_cast<unsigned>(e.test & 0x1ull);
                    const unsigned atst = static_cast<unsigned>((e.test >> 1) & 0x7ull);
                    const unsigned aref = static_cast<unsigned>((e.test >> 4) & 0xFFull);
                    const unsigned afail = static_cast<unsigned>((e.test >> 12) & 0x3ull);
                    const unsigned zte = static_cast<unsigned>((e.test >> 16) & 0x1ull);
                    const unsigned ztst = static_cast<unsigned>((e.test >> 17) & 0x3ull);
                    // Rule (viii)/(dccc): assert the probe's own premise. Every write is preceded by a
                    // candidate call with the same key, so cand >= wr is an invariant of the
                    // instrument. If it ever trips, the table is misaligned and must not be read.
                    const unsigned tcc = (e.texGeom >> 20) & 0x1u;
                    const unsigned tfx = (e.texGeom >> 21) & 0x3u;
                    const unsigned aLo = (e.aMin == 0xFFFFFFFFu) ? 0u : e.aMin;
                    // Â§12.1304 rule (dcccii): an invariant that ZEROS satisfy is not an invariant.
                    // The previous check was `cand >= wr`, which a misaligned printf satisfies
                    // trivially because the shifted columns read 0 -- it printed "PROBE BROKEN
                    // rows: 0" over a completely corrupt table. Range-check the NARROW fields
                    // instead: those go impossible first and cannot be satisfied by accident.
                    const bool ok = (tfx <= 3u) && (atst <= 7u) && (aref <= 255u) &&
                                    (aLo <= 255u) && (e.aMax <= 255u) && (ate <= 1u) &&
                                    (afail <= 3u) && (e.pixels >= e.written);
                    const char *sane = ok ? "" : "  <<< PROBE BROKEN: field out of range";
                    // Â§12.1306: FBMSK restored. It was measured as 0 in Â§12.1292 but dropped from the
                    // row when TFX was added, so it is UNVERIFIED for the two passes that matter --
                    // the one stamping A=129 into 5984 and the one culled by ATST=LESS/AREF=128.
                    // A FBMSK protecting the alpha byte (0xFF000000) would make the stamp harmless.
                    // Ã‚Â§12.1392: TEX0's PSM/TBW/TW/TH have been IN the key since Ã‚Â§12.1294 and were
                    // never printed. The title's textures are uploaded at `dbw=4 dpsm=20` (PSMT4) and
                    // sampled with srcNZ=0 -- an upload/sample FORMAT or WIDTH mismatch is the
                    // leading explanation and cannot even be stated without these columns.
                    std::printf("\n   tgtBlk=%-6u <- tbp0=%-6u texPsm=%-2u tbw=%-2u tw=%u th=%u"
                                " tcc=%u tme=%u TFX=%u ATE=%u ATST=%u"
                                " AREF=%-3u AFAIL=%u FBMSK=0x%08X | A=[%u..%u] aGE128=%-12llu"
                                " aZero=%-12llu | cand=%-12llu srcNZ=%-12llu wr=%-12llu wrNZ=%-12llu%s",
                                e.fbp << 5,          // tgtBlk
                                e.tbp0,              // tbp0
                                (e.texGeom >> 6) & 0x3Fu,   // TEX0.PSM
                                e.texGeom & 0x3Fu,          // TEX0.TBW
                                (e.texGeom >> 12) & 0xFu,   // TEX0.TW  (log2 width)
                                (e.texGeom >> 16) & 0xFu,   // TEX0.TH  (log2 height)
                                tcc,                 // tcc
                                e.tme,               // tme
                                tfx,                 // TFX
                                ate,                 // ATE
                                atst,                // ATST
                                aref,                // AREF
                                afail,               // AFAIL
                                e.fbmsk,             // FBMSK
                                aLo,                 // A min
                                e.aMax,              // A max
                                (unsigned long long)e.aGE128,
                                (unsigned long long)e.aZero,
                                (unsigned long long)e.pixels,
                                (unsigned long long)e.srcNonZero,
                                (unsigned long long)e.written,
                                (unsigned long long)e.writtenNonZero,
                                sane);
                }
                std::printf("\n[uplcensus] distinct=%u overflow=%llu (cat,dbp,dbw,dpsm -> words,nonZero)",
                            GSInternal::g_uplCount, (unsigned long long)GSInternal::g_uplOverflow);
                for (uint32_t i = 0u; i < GSInternal::g_uplCount; ++i)
                    std::printf("\n   cat=%-8s dbp=%-6u dbw=%-3u dpsm=%-3u words=%-12llu nonZero=%-12llu MAGENTA=%-12llu (%5.1f%%)",
                                GSInternal::kWrCatName[GSInternal::g_uplByDst[i].cat < GSInternal::WR_COUNT
                                                       ? GSInternal::g_uplByDst[i].cat : 0u],
                                GSInternal::g_uplByDst[i].dbp, GSInternal::g_uplByDst[i].dbw,
                                GSInternal::g_uplByDst[i].dpsm,
                                (unsigned long long)GSInternal::g_uplByDst[i].words,
                                (unsigned long long)GSInternal::g_uplByDst[i].nonZeroWords,
                                (unsigned long long)GSInternal::g_uplByDst[i].magWords,
                                100.0 * (double)GSInternal::g_uplByDst[i].magWords /
                                    (double)(GSInternal::g_uplByDst[i].words ? GSInternal::g_uplByDst[i].words : 1ull));
            }
            // Ã‚Â§12.1286: per-producer attribution of the 2.36 M writes/frame, printed as an absolute
            // count AND a per-present delta -- the delta is what answers "what does a frame cost",
            // and Ã‚Â§12.1285 showed cumulative figures silently mix boot with steady state.
            {
                static uint64_t s_prevByCat[GSInternal::WR_COUNT] = {0ull};
                std::printf("\n[wrcat]");
                for (uint32_t c = 0u; c < GSInternal::WR_COUNT; ++c)
                {
                    const uint64_t now = GSInternal::g_wrByCat[c];
                    std::printf(" %s=%llu(+%llu)", GSInternal::kWrCatName[c],
                                (unsigned long long)now,
                                (unsigned long long)(now - s_prevByCat[c]));
                    s_prevByCat[c] = now;
                }
            }
            // 12.1902: the snapshot is 80.065% non-zero and BYTE-IDENTICAL across calls
            // 1380/1400/1420/1440 while vramWrites climbs 100M -- it is frozen. Meanwhile
            // [vramid] proves the rasteriser m_vram and the global are different allocations.
            // Print WHICH backend this snapshot comes from, so "two instances, one drawn into
            // and a different one presented" can be confirmed or killed outright.
            std::printf("%c[presid] backend=%p m_vram=%p size=%u", 10, (const void *)this,
                        (const void *)m_vram, m_vramSize);
            // 12.2316: a STATEMENT before the call. 12.2315 tried to place this by searching
            // backwards for "std::fprintf" -- but this site uses std::printf, so the search kept
            // landing on the gated [vramid] fprintf and, worse, became the body of its `if`,
            // dangling that fprintf outside the conditional. Anchored on the format string now.
            GSInternal::FlushBatched();
            std::printf("\n[presrc] t=%.1fs call=%u snapBytes=%zu nonZero=%llu (%.3f%%) firstNzByte=%lld"
                        " | POSCTL vramWrites=%llu nonZeroWrites=%llu nullDrops=%llu",
                        secs, s_calls - 1u, snapshot.size(), (unsigned long long)nz,
                        snapshot.empty() ? 0.0 : (100.0 * (double)nz / (double)snapshot.size()),
                        (long long)(firstNz == ~0ull ? -1ll : (long long)firstNz),
                        // 12.2306: flush first. These two ARE the rule dccxli positive control
                        // ("is the buffer empty, or was nothing drawn?"), and 12.2271 batched them
                        // into thread_local residuals -- so a run with fewer than 4096 writes per
                        // thread reported ZERO, which is the exact failure the control exists to
                        // exclude. 12.2271's comment claiming they "stay global" was already false
                        // when written.
                        (unsigned long long)GSInternal::g_vramWrites.load(std::memory_order_relaxed),
                        (unsigned long long)GSInternal::g_vramWritesNonZero.load(std::memory_order_relaxed),
                        (unsigned long long)GSInternal::g_vramWriteNullDrops.load(std::memory_order_relaxed));
            std::fflush(stdout);
        }
    }
    thread_local GSCpuBackend snapshotBackend;
    // 12.3191: cp7 ALWAYS executes (unlike 4/5/6, whose braces sit inside conditionals and
    // therefore never fired). It closes the span from the last checkpoint that did fire.
    { extern void ps2xPresentCheckpoint(int); ps2xPresentCheckpoint(7); }
    // 12.3190: Initialize runs on EVERY present with the whole VRAM snapshot. Untimed until now.
    {
        extern unsigned long long g_initNs, g_initN;
        const auto _i0 = std::chrono::steady_clock::now();
        snapshotBackend.Initialize(snapshot.data(), static_cast<uint32_t>(snapshot.size()));
        g_initNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now() - _i0).count();
        ++g_initN;
    }
    // 12.3188: is the 388 ms/present (12.3187) in Present's own 1,200 lines or in the local
    // memory conversion it delegates to? They are different fixes.
    {
        extern unsigned long long g_pflmNs, g_pflmN;
        const auto _p0 = std::chrono::steady_clock::now();
        PresentationFrame pf = snapshotBackend.PresentFromLocalMemory(request);
        g_pflmNs += (unsigned long long)std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now() - _p0).count();
        ++g_pflmN;
        return pf;
    }
}

PresentationFrame GSCpuBackend::PresentFromLocalMemory(const GSPresentationRequest &request)
{
    // ===== PLAN 12.1894: COUNT PRESENT CALLS, WITH VERIFIED SEMANTICS. =====
    // 12.1893 quoted "[wrcat] present +5" as five frames. It is not: WrCatScope attributes VRAM
    // WRITES to a category, and this function mostly READS vram to copy out, so a near-zero write
    // count there is uninformative. This counter increments once per ACTUAL CALL to the present
    // entry point -- nothing else -- so its units are unambiguous.
    // Discriminator: the framebuffer dumper has fired 6 times and only fires on non-black frames.
    //   many calls here + 6 dumps  =>  the game presents, and the frames are BLACK
    //   few calls here             =>  the game genuinely is not presenting
    {
        static std::atomic<uint64_t> s_presN{0ull};
        const uint64_t pn = s_presN.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        if (pn <= 4ull || (pn % 200ull) == 0ull)
        {
            // 12.1895: 1400 present CALLS and only 6 non-black dumps => the game presents
            // constantly and the frames are BLACK, while the rasteriser writes 127M pixels.
            // The classic cause is a target/source mismatch: the GS draws to FBP while the CRTC
            // displays DISPFB. [rastdump] already showed two draw targets (fbp=484, fbp=439).
            // Print the DISPLAY side here; comparing it to those fbp values settles it.
            std::fprintf(stderr,
                         "%c[prescall] calls=%llu dispfb1=0x%08X dispfb2=0x%08X pmode=0x%08X"
                         " -> fbp1=%u fbp2=%u", 10,
                         (unsigned long long)pn,
                         (unsigned)request.dispfb1, (unsigned)request.dispfb2,
                         (unsigned)request.pmode,
                         (unsigned)(request.dispfb1 & 0x1FFu),
                         (unsigned)(request.dispfb2 & 0x1FFu));
        }
    }
    GSInternal::WrCatScope wrcat_(GSInternal::WR_PRESENT); // Ã‚Â§12.1286
    PresentationFrame result{};
    const GSPmodeState pmode = decodePmode(request.pmode);
    const GSSmode2State smode2 = decodeSMode2(request.smode2);
    const bool fieldMode = smode2.interlaced && !smode2.frameMode;
    const bool oddField = (request.vsyncTick & 1ull) != 0ull;
    const GSFrameReg displayFrame1 = decodeDisplayFrame(request.dispfb1);
    const GSFrameReg displayFrame2 = decodeDisplayFrame(request.dispfb2);
    const GSDisplayReadOrigin origin1 = decodeDisplayReadOrigin(request.dispfb1);
    const GSDisplayReadOrigin origin2 = decodeDisplayReadOrigin(request.dispfb2);
    uint32_t width1 = 0u, height1 = 0u, width2 = 0u, height2 = 0u;
    decodeDisplaySize(request.display1, width1, height1);
    decodeDisplaySize(request.display2, width2, height2);
    const bool valid1 = pmode.enableCrt1 && hasDisplaySetup(request.display1, displayFrame1);
    const bool valid2 = pmode.enableCrt2 && hasDisplaySetup(request.display2, displayFrame2);
    // Ãƒâ€šÃ‚Â§12.1146: POSITIVE census of the PRESENTATION gate.
    //
    // Ãƒâ€šÃ‚Â§12.1145 proved the GIF/VIF -> GS path is busy (119,808 starts, zero dropped), so the blank
    // screen is downstream of the transfer. This is the next gate: presentation returns an EMPTY
    // frame unless PMODE enables a CRT *and* DISPLAY/DISPFB are programmed. Ãƒâ€šÃ‚Â§12.59 recorded
    // dispfb1=0x1400 unchanging on an OLDER binary -- re-measure here rather than inherit it
    // (rule xix), and report the DECOMPOSED reason, not just "no frame", so the failing term is
    // named instead of guessed.
    {
        static const bool s_pcensus = [] {
            const char *e = std::getenv("PS2X_PRESENTCENSUS");
            return e != nullptr && e[0] != '0';
        }();
        if (s_pcensus)
        {
            static std::atomic<uint32_t> s_frames{0u};
            static std::atomic<uint32_t> s_empty{0u};
            if (!valid1 && !valid2) s_empty.fetch_add(1u, std::memory_order_relaxed);
            const uint32_t fk = s_frames.fetch_add(1u, std::memory_order_relaxed) + 1u;
            // ÃƒÂ¢Ã…Â¡Ã‚Â  LOG THE **ACTIVE** CIRCUIT. The first cut printed only circuit 1 -- and circuit 1 is
            // DISABLED here (crt1=0, crt2=1), so it reported registers the hardware is not using.
            // That is exactly the trap Ãƒâ€šÃ‚Â§12.59 fell into: it recorded "dispfb1=0x1400, display1
            // unchanged across ticks" as evidence of a frozen display, when those values are
            // constant simply because CRT1 is off. Print BOTH circuits and mark which is live.
            if (fk <= 3u || (fk % 300u) == 0u)
                std::fprintf(stderr,
                             // Ãƒâ€šÃ‚Â§12.1156: report the PROGRESSIVE/INTERLACE decision too. Ãƒâ€šÃ‚Â§12.1146
                             // verified PMODE/DISPFB/DISPLAY but never established which field path
                             // presentation takes -- an independent way to show nothing useful.
                             "\n[present] f=%u empty=%u | crt1=%d crt2=%d valid1=%d valid2=%d  LIVE=%s"
                             " | smode2=0x%llX interlaced=%d frameMode=%d fieldMode=%d oddField=%d\n"
                             "    c1: dispfb=0x%llX display=0x%llX fbp=%u fbw=%u psm=%u %ux%u\n"
                             "    c2: dispfb=0x%llX display=0x%llX fbp=%u fbw=%u psm=%u %ux%u\n",
                             fk, s_empty.load(std::memory_order_relaxed),
                             (int)pmode.enableCrt1, (int)pmode.enableCrt2, (int)valid1, (int)valid2,
                             valid1 ? "CRT1" : (valid2 ? "CRT2" : "NONE"),
                             (unsigned long long)request.smode2, (int)smode2.interlaced,
                             (int)smode2.frameMode, (int)fieldMode, (int)oddField,
                             (unsigned long long)request.dispfb1, (unsigned long long)request.display1,
                             displayFrame1.fbp, displayFrame1.fbw, (unsigned)displayFrame1.psm,
                             width1, height1,
                             (unsigned long long)request.dispfb2, (unsigned long long)request.display2,
                             displayFrame2.fbp, displayFrame2.fbw, (unsigned)displayFrame2.psm,
                             width2, height2);
        }
    }
    if (!valid1 && !valid2)
        return result;

    // Ã¢Â­Â Ãƒâ€šÃ‚Â§12.1211: FIELD-RESOLUTION SOURCE. PS2X_FIELDDOUBLE=1.
    //
    // DISPLAY decodes cleanly to 640x448 (`[dispdecode] dw=639 dh=447 magh=0 magv=0 fellBack=0`),
    // but the guest's VRAM allocation is a perfect tiling of **70-page** blocks -- 640x224 in
    // PSMCT32 at FBW=10:
    //      117..187 display A | 187..257 main RT | 304..374 display B | 374..444 textures
    // Reading 448 scanlines from a 224-line buffer runs off its end into the NEXT allocation, which
    // is exactly the measured picture: clean to a page-row boundary, then the neighbouring render
    // target / texture memory as noise (Ãƒâ€šÃ‚Â§12.1210).
    //
    // SMODE2 = 0x3 => INT=1, FFMD=1. That is the ordinary "render at field resolution and let the
    // CRT line-double to 448" configuration, and MAGV=0 is consistent with it: the doubling comes
    // from interlace, NOT from vertical magnification, which is why the MAGV fix was inert here.
    // The existing `fieldMode = interlaced && !frameMode` is FALSE for this combination, so nothing
    // compensated and the presenter over-read.
    //
    // Ã¢Å“â€¦ Ãƒâ€šÃ‚Â§12.1212 PROVEN AND NOW DEFAULT ON. The A/B settled it with a picture, not an argument:
    // with the source height halved, the very first dumped frame is the **Square Enix logo rendered
    // pixel-perfect** (runs/reference/fd_present_001_640x224.png) -- clean white glyphs, the red E,
    // the TM mark, on black, with zero corruption. The same build reading 448 lines produced
    // page-aligned noise. No register-documentation argument can outweigh that.
    // PS2X_FIELDDOUBLE=0 restores the old (over-reading) behaviour for A/B.
    // Ãƒâ€šÃ‚Â§12.1218 -- corrected after review. THE HALVING IS A *READ* HEIGHT ONLY.
    //
    // The first cut wrote the halved value straight back into height1/height2, so `result.height`
    // became 224 and the downstream scaler in ps2_runtime.cpp (~:2973) computed
    //     scale = min(640/640, 448/224) = 1.0
    // presenting a 224-line image centred in a 448-line window: 112 px of black bar top and bottom
    // and the aspect wrong by 2x. Nothing anywhere line-doubles -- `applyFieldPresentation` is the
    // only vertical resampler and it is not on this path (fieldMode is false for INT=1/FFMD=1).
    // Ã¢â€ºâ€ AND THE ARTIFACT I VALIDATED WITH COULD NOT SEE IT: `maybeDumpPresentPixels` writes the
    // presenter's raw buffer, which is byte-identical for a correct 224-line field read and for a
    // broken half-height presentation. RULE (dcclvi): **an instrument that samples upstream of a
    // defect cannot rule that defect out** -- the logo PNG proved the READ was right and said
    // nothing about the PRESENTATION.
    //
    // So: read `displayReadHeight` scanlines, then expand each source row to two output rows and
    // report the FULL height, which is what the CRT actually scans out.
    static const bool s_fieldDoubleEnabled = []() {
        const char *e = std::getenv("PS2X_FIELDDOUBLE");
        return e == nullptr || e[0] != '0';
    }();
    const bool fieldDouble = s_fieldDoubleEnabled && smode2.interlaced && smode2.frameMode;
    // Ã¢Å¡Â  Only the DISPFB read shrinks. `preferredSource` and `contextFrames` are addressed by
    // TEX0.TBP0/TBW, not by the CRTC, so their height has nothing to do with SMODE2; halving those
    // would silently crop a full-height composite to its top half. Keep the two heights separate.
    const uint32_t displayReadHeight1 = fieldDouble ? (height1 / 2u) : height1;
    const uint32_t displayReadHeight2 = fieldDouble ? (height2 / 2u) : height2;
    if (fieldDouble)
    {
        static std::atomic<uint32_t> s_fd{0u};
        if (s_fd.fetch_add(1u, std::memory_order_relaxed) < 4u)
            std::fprintf(stderr,
                         "\n[fielddouble] ACTIVE smode2=0x%llX -> read %u/%u lines, present %u/%u (row-doubled)\n",
                         (unsigned long long)request.smode2,
                         displayReadHeight1, displayReadHeight2, height1, height2);
    }

    // Ã‚Â§12.1186: POSITIVE CONTROL FOR THE WHOLE PRESENTATION PATH (rule i).
    //
    // Everything from the guest down to VRAM has been verified piecemeal -- DMA arrives, uploads are
    // accepted, writes read back pixel-exact, DISPFB/PMODE/SMODE2 are correct, the double buffer
    // flips, the composite exists -- and the screen is still blank. What has NEVER been tested is
    // the simplest question: **if known pixels are placed in the buffer being scanned out, do they
    // reach the window?**
    //
    // This writes a hard magenta/green checker directly into the ACTIVE display frame right before
    // it is read, using the same (psm, fbp, fbw) the presenter is about to use. It splits the
    // remaining space in one run:
    //     pattern VISIBLE  -> VRAM -> window is fine; the defect is that nothing draws content
    //     pattern ABSENT   -> the defect is downstream of VRAM (readback/upscale/blit/window)
    // Ã¢Å¡Â  This DELIBERATELY CORRUPTS the framebuffer, so it is env-gated and off by default.
    {
        static const bool s_tp = [] {
            const char *e = std::getenv("PS2X_TESTPATTERN");
            return e != nullptr && e[0] != '0';
        }();
        if (s_tp)
        {
            const GSFrameReg &tf = valid1 ? displayFrame1 : displayFrame2;
            const uint32_t tw = valid1 ? width1 : width2;
            const uint32_t th = valid1 ? height1 : height2;
            static std::atomic<uint32_t> s_n{0u};
            const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
            if (k <= 3u)
                std::fprintf(stderr,
                             "\n[testpat] writing %ux%u pattern into fbp=%u fbw=%u psm=%u (frame %u)\n",
                             tw, th, tf.fbp, tf.fbw, tf.psm, k);
            const uint32_t blk = GSInternal::framePageBaseToBlock(tf.fbp);
            for (uint32_t y = 0u; y < th; ++y)
                for (uint32_t x = 0u; x < tw; ++x)
                {
                    const bool cell = (((x >> 5) ^ (y >> 5)) & 1u) != 0u;
                    WriteVramUnlocked(tf.psm, blk, tf.fbw, x, y,
                                      cell ? 0xFFFF00FFu : 0xFF00FF00u);
                }
        }
    }

    auto copySource = [&](const GSFrameReg &displayFrame,
                          const GSDisplayReadOrigin &origin,
                          uint32_t width,
                          uint32_t height,
                          bool allowPreferred,
                          bool preserveAlpha,
                          GSFrameReg &selected,
                          std::vector<uint8_t> &pixels,
                          bool &usedPreferred) -> bool
    {
        selected = displayFrame;
        pixels.clear();
        usedPreferred = false;
        if (allowPreferred && request.hasPreferredSource && request.preferredDestFbp == displayFrame.fbp &&
            (request.preferredSource.fbw != 0u || request.preferredSource.fbp != displayFrame.fbp) &&
            CopyFrameToHostRgba(request.preferredSource, width, height, pixels, preserveAlpha, true, false, 0u, 0u))
        {
            selected = request.preferredSource;
            usedPreferred = true;
        }
        if (pixels.empty() && !CopyFrameToHostRgba(displayFrame, width, height, pixels, preserveAlpha, true, true, origin.x, origin.y))
            return false;

        if (!usedPreferred && displayFrame.fbp == 0u && countNonBlackPixels(pixels, width, height) == 0u)
        {
            for (const GSFrameReg &candidate : request.contextFrames)
            {
                if (candidate.fbp == selected.fbp && candidate.fbw == selected.fbw && candidate.psm == selected.psm)
                    continue;
                std::vector<uint8_t> candidatePixels;
                if (!CopyFrameToHostRgba(candidate, width, height, candidatePixels, preserveAlpha, true, true, 0u, 0u))
                    continue;
                if (countNonBlackPixels(candidatePixels, width, height) == 0u)
                    continue;
                selected = candidate;
                pixels.swap(candidatePixels);
                break;
            }
        }
        return true;
    };

    if (valid1 && valid2)
    {
        GSFrameReg selected1{}, selected2{};
        std::vector<uint8_t> crt1, crt2;
        bool preferred1 = false, preferred2 = false;
        if (copySource(displayFrame1, origin1, width1, height1, false, true, selected1, crt1, preferred1) &&
            copySource(displayFrame2, origin2, width2, height2, false, true, selected2, crt2, preferred2))
        {
            result.width = std::max(width1, width2);
            result.height = std::max(height1, height2);
            result.pixels.assign(kHostFrameWidth * kHostFrameHeight * 4u, 0u);
            const uint8_t bgR = static_cast<uint8_t>(request.bgcolor);
            const uint8_t bgG = static_cast<uint8_t>(request.bgcolor >> 8u);
            const uint8_t bgB = static_cast<uint8_t>(request.bgcolor >> 16u);
            for (uint32_t y = 0; y < result.height; ++y)
                for (uint32_t x = 0; x < result.width; ++x)
                {
                    uint8_t *dst = result.pixels.data() + (y * kHostFrameWidth + x) * 4u;
                    dst[0] = bgR;
                    dst[1] = bgG;
                    dst[2] = bgB;
                    dst[3] = pmode.alp;
                }
            if (!pmode.slbg)
                for (uint32_t y = 0; y < height2; ++y)
                    std::memcpy(result.pixels.data() + y * kHostFrameWidth * 4u, crt2.data() + y * kHostFrameWidth * 4u, width2 * 4u);
            for (uint32_t y = 0; y < height1; ++y)
                for (uint32_t x = 0; x < width1; ++x)
                {
                    const uint8_t *src = crt1.data() + (y * kHostFrameWidth + x) * 4u;
                    uint8_t *dst = result.pixels.data() + (y * kHostFrameWidth + x) * 4u;
                    const uint32_t factor = pmode.mmod ? pmode.alp : std::min<uint32_t>(255u, static_cast<uint32_t>(src[3]) * 2u);
                    dst[0] = blendPresentationChannel(src[0], dst[0], factor);
                    dst[1] = blendPresentationChannel(src[1], dst[1], factor);
                    dst[2] = blendPresentationChannel(src[2], dst[2], factor);
                    dst[3] = pmode.amod ? dst[3] : src[3];
                }
            normalizePresentationAlpha(result.pixels, result.width, result.height);
            if (fieldMode)
                applyFieldPresentation(result.pixels, result.width, result.height, oddField);
            result.displayFbp = displayFrame1.fbp;
            result.sourceFbp = selected1.fbp;
            maybeDumpPresent(result.pixels, result.width, result.height, "merge",
                             displayFrame1.fbp, displayFrame1.fbw, displayFrame1.psm,
                             origin1.x, origin1.y, selected1.fbp);
            maybeDumpPresentPixels(result.pixels, result.width, result.height);
            return result;
        }
    }

    const GSFrameReg &displayFrame = valid1 ? displayFrame1 : displayFrame2;
    const GSDisplayReadOrigin &origin = valid1 ? origin1 : origin2;
    result.width = valid1 ? width1 : width2;
    result.height = valid1 ? height1 : height2;
    const uint32_t readHeight = valid1 ? displayReadHeight1 : displayReadHeight2;
    GSFrameReg selected = displayFrame;
    const bool copyOk = copySource(displayFrame, origin, result.width, readHeight, true, false,
                                   selected, result.pixels, result.usedPreferred);
    // ===== PLAN 12.2098: DOES THE DISPLAY READ RETURN THE COLOUR THAT IS IN VRAM? =====
    // 12.2097: fbp=117 holds 94,049 genuinely coloured pixels (RGB-masked), PMODE=0x66 enables
    // CRT2, DISPFB2 selects fbp=117, valid2=1, and only 3 of 1200 frames are rejected as empty --
    // yet every present dump is 100% black and PS2X_DUMP_FB (which can only write NON-black
    // frames) wrote nothing. So presentation accepts the frame and the conversion blanks it.
    // This counts the pixels copySource actually produced, beside the parameters it was given,
    // so "the read returned nothing" is separable from "the read returned something and a later
    // stage blanked it". readHeight is the prime suspect: a 640x224 buffer displayed as 640x448.
    {
        static const bool s_pc = [] {
            const char *e = std::getenv("PS2X_PRESENTCOPY");
            return e != nullptr && e[0] != '0';
        }();
        if (s_pc)
        {
            static std::atomic<uint32_t> s_n{0u};
            const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
            if (k <= 3u || (k % 300u) == 0u)
            {
                const uint32_t nb = copyOk ? countNonBlackPixels(result.pixels, result.width,
                                                                 readHeight ? readHeight : 1u) : 0u;
                // ===== PLAN 12.2099: WHAT IS IN VRAM AT THAT FBP, AT THIS INSTANT? =====
                // The read returns black; [vramcmp] -- which runs in this same Present call --
                // says the display buffer holds 94,049 coloured pixels in 726 of 806 scans (90%).
                // Count the source region LINEARLY here, in the same breath as the read, so
                // "the read is broken" is separable from "present is reading the OTHER buffer of
                // a double-buffer pair". No psm, no bw, no swizzle: raw bytes at fbp*8192.
                uint32_t vramRGB = 0u, vramNZ = 0u;
                {
                    const size_t base = static_cast<size_t>(displayFrame.fbp) * 8192u;
                    const size_t bytes = 70u * 8192u;   // 640x224 CT32
                    if (m_vram != nullptr && base + bytes <= m_vramSize)
                        for (size_t i = 0u; i < bytes; i += 4u)
                        {
                            uint32_t w;
                            std::memcpy(&w, m_vram + base + i, 4u);
                            if (w != 0u) ++vramNZ;
                            if ((w & 0x00FFFFFFu) != 0u) ++vramRGB;
                        }
                }
                std::fprintf(stderr,
                    "%c[prescopy] f=%u ok=%d | src fbp=%u fbw=%u psm=%u origin=(%u,%u)"
                    " | w=%u readH=%u resultH=%u fieldDouble=%d fieldMode=%d"
                    " | selected fbp=%u usedPreferred=%d | pixels=%zu nonBlackRead=%u"
                    " | VRAM@fbp nz=%u rgb=%u%s%c",
                    10, k, (int)copyOk, displayFrame.fbp, displayFrame.fbw,
                    (unsigned)displayFrame.psm, origin.x, origin.y,
                    result.width, readHeight, result.height, (int)fieldDouble, (int)fieldMode,
                    selected.fbp, (int)result.usedPreferred, result.pixels.size(), nb,
                    vramNZ, vramRGB,
                    (nb == 0u && vramRGB > 0u) ? "   <<< VRAM HAS COLOUR, THE READ RETURNED BLACK"
                      : ((nb == 0u && vramRGB == 0u) ? "   <<< source buffer genuinely empty" : ""), 10);
                std::fflush(stderr);
            }
        }
    }
    if (!copyOk)
        return {};
    // Ãƒâ€šÃ‚Â§12.1218: expand the field to the scanned-out frame. Done IN PLACE and BOTTOM-UP so a source
    // row is never overwritten before it is read. The buffer is allocated at kHostFrameWidth stride
    // for kHostFrameHeight rows, so writing rows [0, 2*readHeight) is in bounds whenever
    // 2*readHeight <= result.height <= kHostFrameHeight, which the assert below pins.
    if (fieldDouble && readHeight != 0u && readHeight * 2u <= result.height)
    {
        const size_t stride = static_cast<size_t>(kHostFrameWidth) * 4u;
        uint8_t *base = result.pixels.data();
        for (uint32_t y = readHeight; y-- > 0u;)
        {
            const uint8_t *src = base + static_cast<size_t>(y) * stride;
            uint8_t *dstA = base + (static_cast<size_t>(y) * 2u) * stride;
            uint8_t *dstB = dstA + stride;
            std::memmove(dstA, src, static_cast<size_t>(result.width) * 4u);
            std::memcpy(dstB, dstA, static_cast<size_t>(result.width) * 4u);
        }
    }
    if (fieldMode)
        applyFieldPresentation(result.pixels, result.width, result.height, oddField);
    normalizePresentationAlpha(result.pixels, result.width, result.height);
    // ===== PLAN 12.2103: GREEN-BAR CENSUS, SOURCE vs OUTPUT, SAME INSTANT. =====
    // Measured across artifacts: the DISPLAY BUFFER (fbp=117, dumped full at 143,360 non-black)
    // has greenExcess mean 12.4 max 19.0 and NO bars; the PRESENTED FRAME has mean 28.7 max 115.8
    // and seven bars at 81 px. But those two came from different runs, and cross-run comparison is
    // exactly what rule mCCcxcv forbids. Compute both here, in one Present call: the source read
    // straight from VRAM with ReadVramUnlocked, the output from result.pixels after conversion,
    // field-double and alpha normalise. If the source is flat and the output has bars, the present
    // path manufactures them and the copy is exonerated -- on a single artifact.
    {
        static const bool s_gb = [] {
            const char *e = std::getenv("PS2X_GREENBAR");
            const bool v = (e != nullptr && e[0] != '0');
            std::fprintf(stderr, "[greenbar] REGISTERED on=%d%c", v ? 1 : 0, 10);
            std::fflush(stderr);
            return v;
        }();
        if (s_gb && result.width >= 64u && readHeight >= 8u)
        {
            auto census = [](auto sample, uint32_t w, uint32_t h, double &mean, double &mx,
                             std::vector<int> &bars) {
                std::vector<double> col(w, 0.0);
                for (uint32_t x = 0u; x < w; ++x)
                {
                    double t = 0.0; uint32_t n = 0u;
                    for (uint32_t y = 0u; y < h; y += 2u)
                    {
                        uint32_t r, g, b; sample(x, y, r, g, b);
                        if (r + g + b > 60u) { t += (double)g - ((double)r + (double)b) * 0.5; ++n; }
                    }
                    col[x] = n ? t / (double)n : 0.0;
                }
                mean = 0.0; for (double v : col) mean += v; mean /= (double)w;
                mx = 0.0; for (double v : col) if (v > mx) mx = v;
                bars.clear();
                for (uint32_t x = 1u; x + 1u < w; ++x)
                    if (col[x] > mean + 25.0 && col[x] >= col[x-1] && col[x] >= col[x+1])
                    { if (bars.empty() || (int)x > bars.back() + 3) bars.push_back((int)x); }
            };
            // ===== PLAN 12.2104: THREE-WAY CENSUS -- RENDER TARGET, DISPLAY BUFFER, OUTPUT. =====
            // 12.2103 proved the bars are ALREADY in the display buffer (source and output both
            // report 7 bars with identical means), refuting 12.2102's "the present path makes
            // them" -- which rested on comparing dumps from two different runs. So the bars come
            // from the copy, or from the render target the copy samples. Census the RT here too,
            // at the same instant, and the three-way answers it outright.
            double rMean = 0, rMax = 0;
            std::vector<int> rBars;
            double sMean = 0, sMax = 0, oMean = 0, oMax = 0;
            std::vector<int> sBars, oBars;
            const uint32_t sbase = GSInternal::framePageBaseToBlock(displayFrame.fbp);
            const uint32_t sbw = displayFrame.fbw ? displayFrame.fbw : 10u;
            census([&](uint32_t x, uint32_t y, uint32_t &r, uint32_t &g, uint32_t &b) {
                       const uint32_t c = ReadVramUnlocked(GS_PSM_CT32, sbase, sbw, x, y);
                       r = c & 0xFFu; g = (c >> 8) & 0xFFu; b = (c >> 16) & 0xFFu;
                   }, result.width, readHeight, sMean, sMax, sBars);
            census([&](uint32_t x, uint32_t y, uint32_t &r, uint32_t &g, uint32_t &b) {
                       const uint8_t *q = result.pixels.data() + ((size_t)y * kHostFrameWidth + x) * 4u;
                       r = q[0]; g = q[1]; b = q[2];
                   }, result.width, result.height, oMean, oMax, oBars);
            // The RENDER TARGET the copy samples: fbp=187 -> block 5984, fbw=9 (576 px wide).
            const uint32_t rbase = GSInternal::framePageBaseToBlock(187u);
            {
                census([&](uint32_t x, uint32_t y, uint32_t &r, uint32_t &g, uint32_t &b) {
                           const uint32_t c = ReadVramUnlocked(GS_PSM_CT32, rbase, 9u, x, y);
                           r = c & 0xFFu; g = (c >> 8) & 0xFFu; b = (c >> 16) & 0xFFu;
                       }, 576u, 416u, rMean, rMax, rBars);
            }
            // ===== PLAN 12.2146: A THRESHOLD-FREE PER-FRAME COMB AMPLITUDE, TO FIND THE ONSET. =====
            // The `bars` count above comes from `col[x] > mean + 25.0` and is printed capped at 12
            // while the header says 16 -- it reports its threshold, not the signal, and 12.2143
            // showed the count is a function of that constant. For finding the SEED of the feedback
            // loop the question is only "in which frame does the comb first exist", so measure the
            // same partition barsrc uses -- the modular grid (x-358) mod 36, bar |dm|<=2 vs
            // neighbour 8<=|dm|<=14, over the band y in [54,391] where the comb lives -- and report
            // the raw green difference. No threshold, no peak detection, no cap.
            double barG = 0.0, nbrG = 0.0, barR = 0.0, nbrR = 0.0, barB = 0.0, nbrB = 0.0;
            unsigned long long barN = 0ull, nbrN = 0ull;
            for (uint32_t y = 54u; y <= 391u; ++y)
                for (uint32_t x = 0u; x < 576u; ++x)
                {
                    int dm = ((int)x - 358) % 36; if (dm < -17) dm += 36; if (dm > 18) dm -= 36;
                    const int ad = dm < 0 ? -dm : dm;
                    const bool onB = (ad <= 2), onN = (ad >= 8 && ad <= 14);
                    if (!onB && !onN) continue;
                    const uint32_t c = ReadVramUnlocked(GS_PSM_CT32, rbase, 9u, x, y);
                    const double rr = c & 0xFFu, gg = (c >> 8) & 0xFFu, bb = (c >> 16) & 0xFFu;
                    if (onB) { barG += gg; barR += rr; barB += bb; ++barN; }
                    else     { nbrG += gg; nbrR += rr; nbrB += bb; ++nbrN; }
                }
            // ===== PLAN 12.2159: A THRESHOLD-FREE, SCALE-INVARIANT COMB METRIC. =====
            // [greenbar]'s bars= count is `col[x] > mean + 25.0`. In the PS2X_BLOOMW=1 leg
            // max-mean = 42.1-20.1 = 22.0 < 25.0, so bars=0 was FORCED by the threshold and proves
            // nothing (12.2159). And the bar/neighbour difference is not comparable across the A/B
            // either, because the override changes which texels are read: barG fell 14 while nbrG
            // ROSE 22, i.e. the whole image moved.
            // The right statistic is the Fourier amplitude of the column profile at the comb's own
            // frequency, normalised by the mean level -- threshold-free, and invariant to overall
            // brightness. k=16 is the comb; k=13,14,18,19 give a local noise floor.
            {
                double gcol[576];
                for (uint32_t x = 0u; x < 576u; ++x)
                {
                    double t = 0.0; uint32_t n2 = 0u;
                    for (uint32_t y = 54u; y <= 391u; y += 2u)
                    {
                        const uint32_t c = ReadVramUnlocked(GS_PSM_CT32, rbase, 9u, x, y);
                        const double rr = c & 0xFFu, gg = (c >> 8) & 0xFFu, bb = (c >> 16) & 0xFFu;
                        if (rr + gg + bb > 30.0) { t += gg - (rr + bb) * 0.5; ++n2; }
                    }
                    gcol[x] = n2 ? t / (double)n2 : 0.0;
                }
                double mean2 = 0.0;
                for (uint32_t x = 0u; x < 576u; ++x) mean2 += gcol[x];
                mean2 /= 576.0;
                auto ampAt = [&](int kk) {
                    double re = 0.0, im = 0.0;
                    for (uint32_t x = 0u; x < 576u; ++x)
                    {
                        const double th = 6.283185307179586 * (double)kk * (double)x / 576.0;
                        re += (gcol[x] - mean2) * std::cos(th);
                        im += (gcol[x] - mean2) * std::sin(th);
                    }
                    return 2.0 * std::sqrt(re * re + im * im) / 576.0;
                };
                const double a16 = ampAt(16);
                const double fl = (ampAt(13) + ampAt(14) + ampAt(18) + ampAt(19)) * 0.25;
                double lvl = 0.0; uint32_t ln = 0u;
                for (uint32_t x = 0u; x < 576u; x += 8u)
                {
                    const uint32_t c = ReadVramUnlocked(GS_PSM_CT32, rbase, 9u, x, 200u);
                    lvl += (double)((c >> 8) & 0xFFu); ++ln;
                }
                lvl = ln ? lvl / ln : 1.0;
                std::fprintf(stderr,
                    "[combfft] k16amp=%7.3f floor(k13,14,18,19)=%7.3f  SNR=%6.2f | meanG=%6.2f k16/meanG=%.4f%c",
                    a16, fl, fl > 0.001 ? a16 / fl : 0.0, lvl, lvl > 0.01 ? a16 / lvl : 0.0, 10);
            }
            const double bG = barN ? barG / (double)barN : 0.0, nG = nbrN ? nbrG / (double)nbrN : 0.0;
            const double bR = barN ? barR / (double)barN : 0.0, nR = nbrN ? nbrR / (double)nbrN : 0.0;
            const double bB = barN ? barB / (double)barN : 0.0, nB = nbrN ? nbrB / (double)nbrN : 0.0;
            static std::atomic<uint32_t> s_n{0u};
            const uint32_t k = s_n.fetch_add(1u, std::memory_order_relaxed) + 1u;
            // 12.2146: print EVERY frame that has any content, so the onset is visible as an
            // ordering rather than inferred. rMean>0 gates out the black pre-field frames only.
            if (rMean != 0.0 || bG != 0.0 || nG != 0.0)
            {
                // 12.2160: dG-(dR+dB)/2 is the CHROMATIC projection only. The BLOOMW override
                // turned a green comb into an achromatic one at the same period and phase, and that
                // projection read it as an 81% "reduction" while the luminance comb barely moved
                // (13.85 -> 12.27). Report luma and RMS too: a comb that rotates in colour cannot
                // hide from them.
                const double dYc = 0.299 * (bR - nR) + 0.587 * (bG - nG) + 0.114 * (bB - nB);
                const double dRc = bR - nR, dGc = bG - nG, dBc = bB - nB;
                const double rmsC = std::sqrt((dRc * dRc + dGc * dGc + dBc * dBc) / 3.0);
                std::fprintf(stderr, "[combamp] f=%u dG=%+7.3f dR=%+7.3f dB=%+7.3f | dY=%+7.3f RMS=%7.3f chroma=%+7.3f | barG=%7.3f nbrG=%7.3f | barN=%llu nbrN=%llu%c",
                             k, bG - nG, bR - nR, bB - nB, dYc, rmsC, dGc - (dRc + dBc) * 0.5, bG, nG,
                             (unsigned long long)barN, (unsigned long long)nbrN, 10);
            }
            if (sMax > 1.0 || oMax > 1.0 || (k % 200u) == 0u)
            {
                std::fprintf(stderr,
                    "%c[greenbar] f=%u RT(187) mean=%.1f max=%.1f bars=%zu | DISP(%u) mean=%.1f "
                    "max=%.1f bars=%zu | OUT mean=%.1f max=%.1f bars=%zu%s%c",
                    10, k, rMean, rMax, rBars.size(),
                    displayFrame.fbp, sMean, sMax, sBars.size(),
                    oMean, oMax, oBars.size(),
                    (rBars.size() == 0u && sBars.size() >= 3u)
                        ? "   <<< THE COPY MANUFACTURES THE BARS"
                        : ((rBars.size() >= 3u) ? "   <<< BARS ALREADY IN THE RENDER TARGET" : ""),
                    10);
                if (rBars.size() >= 2u)
                {
                    std::fprintf(stderr, "[greenbar]   RT bar x:");
                    for (size_t i = 0u; i < rBars.size() && i < 12u; ++i)
                        std::fprintf(stderr, " %d", rBars[i]);
                    std::fprintf(stderr, "%c", 10);
                }
                if (oBars.size() >= 2u)
                {
                    std::fprintf(stderr, "[greenbar]   output bar x:");
                    for (size_t i = 0u; i < oBars.size() && i < 12u; ++i)
                        std::fprintf(stderr, " %d", oBars[i]);
                    std::fprintf(stderr, "%c", 10);
                }
                std::fflush(stderr);
            }
        }
    }
    // 12.2153: BUMP THE FRAME COUNTER UNCONDITIONALLY. 12.2147 put this inside the
    // PS2X_GREENBAR block, so with greenbar off the counter never advanced, [combseq]'s per-frame
    // sequence never reset, and every fragment fell into the last bucket. The runs that produced
    // 12.2149 all had greenbar on, so their data stands -- but a probe must not depend on an
    // unrelated probe being enabled (rule mCCcxlix: do not nest one probe inside another's gate).
    g_frameNo.fetch_add(1u, std::memory_order_relaxed);
    result.displayFbp = displayFrame.fbp;
    result.sourceFbp = selected.fbp;

    // ===== PLAN 12.1817: DUMP THE TEXTURE THAT PAINTS THE FRAME. =====
    // 12.1816 pinned the whole magenta frame to ONE producer: tbp0=5984, tme=1,
    // texPsm=0 (PSMCT32), tfx=0 (MODULATE). With MODULATE and an untinted vertex colour
    // the output IS the texture, so the magenta is what the sampler returns for block
    // 5984. Two readings remain and they need different fixes:
    //   (a) the texture data there is genuinely magenta (never uploaded / uploaded wrong)
    //   (b) the PSMCT32 texel fetch is mis-swizzled and manufactures R==B, G==0
    // Reading the texels straight out of VRAM -- bypassing the sampler entirely -- and
    // rendering them separates the two in one image. If the RAW texels are magenta the
    // upload is at fault; if they are sensible, the sampler is.
    // ⚠ This deliberately does NOT use the texture sampler, because the sampler is one
    // of the two suspects. ReadVramUnlocked is the same primitive CopyFrameToHostRgba
    // uses, and 12.1815 established that path is faithful.
    {
        static const uint32_t s_texBlk = []() -> uint32_t {
            const char *e = std::getenv("PS2X_DUMP_TEX");
            return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 0u;
        }();
        static std::atomic<uint32_t> s_texDone{0u};
        if (s_texBlk != 0u && g_ps2FieldEntered.load(std::memory_order_relaxed) &&
            s_texDone.exchange(1u) == 0u)
        {
            // PLAN 12.1822: the width is NOT guessable. 12.1820 was misled by covering less than two
            // rows of a 576-px-wide buffer, so the window must match the real geometry.
            // PS2X_DUMP_TEX_BW gives TBW in 64-pixel units -- the [texsample] census prints it per
            // texture (tbp0=14560 tbw=1, i.e. 64 px wide).
            static const uint32_t s_texBw = []() -> uint32_t {
                const char *e = std::getenv("PS2X_DUMP_TEX_BW");
                const uint32_t v = e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 10)) : 4u;
                return v == 0u ? 1u : v;
            }();
            const uint32_t tw = s_texBw * 64u;
            const uint32_t th = 256u;
            std::vector<uint8_t> tex(static_cast<size_t>(tw) * th * 4u);
            for (uint32_t y = 0; y < th; ++y)
                for (uint32_t x = 0; x < tw; ++x)
                {
                    const uint32_t c = ReadVramUnlocked(0u /*PSMCT32*/, s_texBlk, s_texBw,
                                                        x, y);
                    uint8_t *d = tex.data() + (static_cast<size_t>(y) * tw + x) * 4u;
                    d[0] = static_cast<uint8_t>(c);
                    d[1] = static_cast<uint8_t>(c >> 8u);
                    d[2] = static_cast<uint8_t>(c >> 16u);
                    d[3] = 255u;
                }
            char nm[96];
            std::snprintf(nm, sizeof(nm), "tex_%u_%ux%u.rgba", s_texBlk, tw, th);
            FILE *tf = std::fopen(nm, "wb");
            if (tf != nullptr)
            {
                std::fwrite(tex.data(), 1u, tex.size(), tf);
                std::fclose(tf);
                uint32_t nz = 0u, magenta = 0u;
                for (size_t q = 0; q < tex.size(); q += 4u)
                {
                    if (tex[q] | tex[q + 1] | tex[q + 2]) ++nz;
                    if (tex[q] == 255u && tex[q + 1] == 0u && tex[q + 2] == 255u) ++magenta;
                }
                // ===== PLAN 12.1818: A STRIDE-FREE CHECK, WITH A POSITIVE CONTROL. =====
                // The swizzled read above needs a buffer width and it was GUESSED as tw/64. A wrong
                // stride reads the wrong place, so "all zeros" from it is NOT yet evidence the texture
                // is absent -- a wrong width/stride has cost this project more than any other mistake.
                // Read the bytes LINEARLY instead (PS2 block = 256 bytes, so block N starts at N*256):
                // no stride assumption at all, so if the upload happened SOMETHING is non-zero. And scan
                // neighbouring blocks as a POSITIVE CONTROL -- all-zero everywhere means the upload never
                // happened; populated neighbours with an empty 5984 means the block number is wrong.
                if (m_vram != nullptr && m_vramSize != 0u)
                {
                    std::printf("\n[vramscan] linear 256B blocks, vram=%u bytes", m_vramSize);
                    for (int d = -4; d <= 4; ++d)
                    {
                        const long blk = static_cast<long>(s_texBlk) + d * 16;
                        if (blk < 0) continue;
                        const size_t off = static_cast<size_t>(blk) * 256u;
                        if (off + 4096u > static_cast<size_t>(m_vramSize)) continue;
                        uint32_t nz = 0u;
                        for (size_t q = off; q < off + 4096u; ++q)
                            if (m_vram[q] != 0u) ++nz;
                        std::printf("\n[vramscan]   block %5ld (%+5d) off=0x%08zX nonZero %4u/4096 %s",
                                    blk, d * 16, off, nz, (d == 0) ? " <<< THE PRODUCER" : "");
                    }
                    std::fflush(stdout);
                }
                std::printf("\n[texdump] block=%u %ux%u nonBlack=%u magenta=%u -> %s",
                            s_texBlk, tw, th, nz, magenta, nm);
                std::fflush(stdout);
            }
        }
    }
    maybeDumpPresent(result.pixels, result.width, result.height, valid1 ? "single1" : "single2",
                     displayFrame.fbp, displayFrame.fbw, displayFrame.psm,
                     origin.x, origin.y, selected.fbp);
    maybeDumpPresentPixels(result.pixels, result.width, result.height);
    return result;
}




// ===== PLAN 12.2345: THE LIVE CSM1 PALETTE INDEX, EXPORTED =====
// 12.2341 wrote, in PLAN and in a code comment, that with csa=0 "the live fetch is exactly
// ReadCT32(cbp, 1, idx & 0xF, idx >> 4)". THAT IS FALSE. resolveClutIndex ends with
//     return swizzleClutIndexCSM1(clutIndex & clutIndexMask);
// and swizzleClutIndexCSM1 SWAPS PALETTE ADDRESS BITS 3 AND 4, unconditionally on the CSM1 branch.
// clutBase being 0 removes the CSA offset; it does not make the function the identity.
//
// Both the shader and the oracle omitted the swizzle, so the 5/5 in 12.2341 was two copies of the
// same error agreeing with each other -- the exact shared-instantiation failure 12.2337 had just
// been corrected for. Exporting the live function removes the possibility: the oracle can no
// longer share a mistake with the shader because it is no longer a separate implementation.
// resolveClutIndex has internal linkage (anonymous namespace at :151), hence this wrapper.
uint32_t Ps2xResolveClutIndexLive(uint32_t index, uint32_t cpsm, uint32_t csm,
                                  uint32_t csa, uint32_t sourcePsm)
{
    return resolveClutIndex(static_cast<uint8_t>(index), static_cast<uint8_t>(cpsm),
                            static_cast<uint8_t>(csm), static_cast<uint8_t>(csa),
                            static_cast<uint8_t>(sourcePsm));
}

// ===== PLAN 12.2347: THE LIVE WRAP AND LERP, EXPORTED =====
// 12.2345 established the rule the hard way: an oracle that RESTATES a live rule can share the
// shader's mistake, and then the test certifies the bug. So the bilinear test does not re-derive
// the wrap modes or the filter arithmetic -- it calls these.
// Both wrapTextureCoordinate and lerpChannel have internal linkage (anonymous namespace at :151).
int Ps2xWrapTexCoordLive(int coordinate, int textureSize, uint32_t mode,
                         uint32_t regionMin, uint32_t regionMax)
{
    return wrapTextureCoordinate(coordinate, textureSize, static_cast<uint8_t>(mode),
                                 static_cast<uint16_t>(regionMin), static_cast<uint16_t>(regionMax));
}

uint32_t Ps2xLerpChannelLive(uint32_t c00, uint32_t c10, uint32_t c01, uint32_t c11,
                             float fx, float fy)
{
    return lerpChannel(static_cast<uint8_t>(c00), static_cast<uint8_t>(c10),
                       static_cast<uint8_t>(c01), static_cast<uint8_t>(c11), fx, fy);
}

// ===== PLAN 12.2349: A CONTROL FOR WHAT THE GL SUITE CANNOT SEE =====
// 12.2345 made the CLUT oracle CALL resolveClutIndex instead of restating it, and 12.2345's text
// then claimed mutant 8 "rebuilds exactly the 12.2341 bug". IT DOES NOT, and the distinction
// matters:
//     12.2341 state : shader WRONG and oracle WRONG   -> 5/5 PASS   (the bug shipped)
//     mutant 8 state: shader WRONG and oracle RIGHT   -> 0/7 FAIL
// Those are different states with opposite outcomes. No GLSL-side mutant can reproduce the first,
// because every kGlMut entry edits the shader string only. So mutant 8 is evidence that the suite
// catches a shader-only defect; it is NOT evidence that the suite would have caught 12.2341.
//
// Worse, calling the live function GUARANTEES the two sides agree on that step -- which is the
// opposite of a differential test for it. The transcription is checked; the rule is not.
//
// PS2X_CPU_MUTATE=1 makes that limit measurable instead of arguable: it breaks the CSM1 swizzle in
// the C++, which both the live path and the oracle use. The EXPECTED result is that the clut arms
// STILL PASS -- documenting precisely the blind spot, rather than leaving it as prose. If they ever
// fail under it, the oracle is not calling the live function after all.
bool Ps2xCpuMutateActive()
{
    static const bool on = []() {
        const char *e = std::getenv("PS2X_CPU_MUTATE");
        const bool v = (e != nullptr && e[0] != '0');
        if (v)
        {
            std::fprintf(stderr,
                "[glgs] CPU MUTANT ACTIVE: swizzleClutIndexCSM1 disabled on BOTH sides.%c"
                "[glgs]   Expected: the clut/bilinear arms still PASS. That is the blind spot,%c"
                "[glgs]   not a success -- an oracle that calls the live rule cannot test it.%c",
                10, 10, 10);
            std::fflush(stderr);
        }
        return v;
    }();
    return on;
}

namespace { bool Ps2xCpuMutateActiveFwd() { return Ps2xCpuMutateActive(); } }

// ===== PLAN 12.2358 =====
// A dedicated backend instance for the harness. It is NOT the rendering backend: it exists so the
// GL fragment test can drive the real WritePixel over a scratch VRAM buffer.
//
// KNOWN SIDE EFFECT, stated rather than discovered later: WritePixel bumps g_pixCount and the band
// tallies and runs whatever censuses are enabled, so a probe run that calls this will add pixels
// the guest never drew. That is acceptable in a PS2X_GPUPROBE run (the self-tests execute once,
// before rendering) and would NOT be acceptable in a timing run. Do not call it from one.
void GSCpuBackend::TestWritePixelLive(uint8_t *vram, uint32_t vramSize, const GSDrawState &state,
                                      int x, int y, int z,
                                      uint8_t r, uint8_t g, uint8_t b, uint8_t a, uint8_t fog)
{
    static GSCpuBackend s_harness;
    s_harness.m_vram = vram;
    s_harness.m_vramSize = vramSize;
    s_harness.WritePixel(state, x, y, z, r, g, b, a, fog);
    s_harness.m_vram = nullptr;
    s_harness.m_vramSize = 0u;
}

// ===== PLAN 12.2488: THE BAND EQUIVALENCE SELF-TEST =====
// The question 12.2487 could not answer: does the banded rasteriser produce the same pixels as the
// single-threaded one? Every previous attempt compared LIVE frames, where the thread count perturbs
// guest timing and the two arms therefore draw different things. This removes the guest.
//
// Deterministic by construction: a fixed seed pattern, a fixed primitive list, no clock, no env
// except the thread count under test. Cross-process A/B -- GSBand::Threads() is a static singleton
// read once from the environment, so the two arms cannot live in one process.
//
// The hash is over the WHOLE scratch buffer, every byte, not a stride sample: 12.2487 found the
// runtime's own vramHash walks hz += 64 and only ever reads byte lane 0, so it cannot see three
// channels of four.
void GSCpuBackend::RunBandEquivalenceTest()
{
    const uint32_t kW = 640u, kH = 448u;
    const uint32_t kBytes = 4u * 1024u * 1024u;
    std::vector<uint8_t> vram(kBytes);
    // A seed that varies in all four lanes, so a defect in any channel shows.
    for (uint32_t i = 0; i < kBytes; ++i)
        vram[i] = (uint8_t)((i * 2654435761u) >> 13);

    // 12.2494: PER-ARM inertness. The guard built in 12.2488 tested `bytesChanged == 0` over the
    // WHOLE buffer, which cannot fire once any arm has written a megabyte -- so 12.2493's
    // self-alias arm changed FORTY bytes inside a two-million-byte total and reported six
    // identical hashes that meant nothing. That is the third appearance of one disease (12.2472
    // sprite suite, 12.2482 fragment suite, here), and each time the fix was the same: measure the
    // thing per arm, not in aggregate.
    auto hashAll = [&]() {
        uint64_t v = 1469598103934665603ull;
        for (uint32_t i = 0; i < kBytes; ++i) { v ^= vram[i]; v *= 1099511628211ull; }
        return v;
    };
    // 12.2496: diff against a snapshot taken IMMEDIATELY BEFORE the arm, not against the seed.
    // The seed-relative count saturates: once any full-screen arm has overwritten all 1,146,880
    // colour bytes, a later arm writing DIFFERENT values there leaves the count unchanged, so a
    // correct full-screen draw and a no-op are indistinguishable. That is what reported the
    // self-alias arm as "moved=40". And the two branches printed different quantities -- a delta in
    // one, a running total in the other -- so "40 against 1-2 million" compared a delta to a
    // cumulative. Both fixed; the guard is now the same number in both branches.
    std::vector<uint8_t> before(kBytes);
    uint64_t prevHash = hashAll();
    unsigned armNo = 0u, inertArms = 0u;
    auto beginArm = [&]() { std::memcpy(before.data(), vram.data(), kBytes); };
    auto endArm = [&](const char *what) {
        const uint64_t now = hashAll();
        uint64_t moved = 0ull;
        for (uint32_t i = 0; i < kBytes; ++i) if (vram[i] != before[i]) ++moved;
        // 12.2494: a THRESHOLD, not a zero test. 12.2493's self-alias arm changed 40 bytes of a
        // 640x448 sprite and passed a `== 0` check. An arm that writes less than a thousandth of
        // what it covers is not discriminating anything either.
        if (now == prevHash || moved < 1024ull)
        {
            ++inertArms;
            std::fprintf(stderr, "[bandtest] arm %u (%s) INERT: changed NOTHING -- it cannot"
                                 " discriminate anything (moved=%llu, floor 1024)%c",
                                 armNo, what, (unsigned long long)moved, 10);
        }
        else
        {
            std::fprintf(stderr, "[bandtest] arm %u (%-10s) ok  moved=%llu%c",
                         armNo, what, (unsigned long long)moved, 10);
        }
        prevHash = now; ++armNo;
    };

    GSPrimitiveBatch b{};
    b.state.context.frame.fbp = 0u;
    b.state.context.frame.fbw = 10u;
    b.state.context.frame.psm = 0u;
    b.state.context.frame.fbmsk = 0u;
    // 12.2491: zbp=2048 PAGES is 16 MB -- far outside the 4 MB buffer -- and ps2_gs_memory.h's
    // Read/Write WRAP out-of-range addresses onto valid pages. That aliases the depth buffer onto
    // the colour buffer and lets two rows in different bands land on one word, which would
    // manufacture the very race this test exists to detect. 640x448 CT32 at fbp=0 occupies 140
    // pages; 256 puts the depth buffer clear of it and inside the buffer (512 pages total).
    b.state.context.zbuf.zbp = 256u;
    b.state.context.zbuf.psm = 49u;
    b.state.context.zbuf.zmask = false;
    // 12.2489: ZTST=ALWAYS, not GEQUAL. The first version used GEQUAL against a RANDOMLY SEEDED
    // depth buffer, so the depth test rejected almost every pixel and the whole test reported
    // bytesChanged=0 -- five identical hashes that agreed only because nothing was drawn. The INERT
    // guard caught it. Band equivalence is a question about WHICH THREAD WRITES WHICH ROW; it does
    // not need a depth comparison, and a depth test that rejects is a way to accidentally write
    // nothing. Depth is still WRITTEN (zmask=false), so the Z buffer is part of the compared state.
    b.state.context.test = (1ull << 16) | (1ull << 17);   // ZTE=1, ZTST=ALWAYS
    b.state.context.scissor.x0 = 0u;  b.state.context.scissor.x1 = kW - 1u;
    b.state.context.scissor.y0 = 0u;  b.state.context.scissor.y1 = kH - 1u;

    // Primitives chosen to cross band boundaries in every way that matters: tall spans that span
    // many bands, a full-height sprite, slivers on band edges, and triangles whose edges land on
    // the seams. A band bug that only shows at a seam is the whole risk here.
    struct P { uint32_t type; float x[3], y[3]; uint32_t z; uint8_t r, g, bl, a; };
    static const P kPrims[] = {
        { GS_PRIM_SPRITE,   {  0.f, 640.f,   0.f }, {   0.f, 448.f,   0.f }, 1000u, 200,  40,  60, 128 },
        { GS_PRIM_SPRITE,   { 31.f,  33.f,   0.f }, {   0.f, 448.f,   0.f }, 2000u,  10, 220,  30, 128 },
        { GS_PRIM_TRIANGLE, {  0.f, 639.f,   0.f }, {   0.f,   0.f, 447.f }, 3000u,  40, 140, 240, 128 },
        { GS_PRIM_TRIANGLE, {639.f,   0.f, 639.f }, { 447.f, 447.f,   0.f }, 1500u, 240, 140,  40, 128 },
        // 12.2494: was {100,540,320}x{63,65,64} -- EXACTLY collinear (440*1 - 220*2 == 0), zero
        // area, zero pixels. It sat in the arm list from 12.2488 contributing nothing, and the
        // per-arm guard found it on its first run. A "band seam sliver" that is actually degenerate
        // is the same defect as a silent arm, wearing the name of a real test.
        { GS_PRIM_TRIANGLE, {100.f, 540.f, 320.f }, {  56.f,  66.f,  64.f }, 2500u,  90, 190,  90, 128 },
        { GS_PRIM_TRIANGLE, {  5.f,  12.f, 630.f }, { 127.f, 129.f, 128.f }, 2200u, 190,  90, 190, 128 },
        { GS_PRIM_SPRITE,   {  0.f, 640.f,   0.f }, { 223.f, 225.f,   0.f },  900u,  60,  60, 200, 128 },
    };
    // 12.2490: the read-modify-write arms. Geometry alone cannot expose a band race -- each pixel
    // is written by exactly one thread whatever the split. A RACE needs two threads touching one
    // storage granule, and the two places that happens are (a) BLENDING, which reads the
    // destination it writes, and (b) the Z16 store, where two rows share a 32-bit word. Both are
    // run as a second pass OVER THE SAME BUFFER the pass above just wrote, so the destinations are
    // non-trivial rather than the flat seed.
    struct Q { uint32_t type; float x[3], y[3]; uint32_t z, abe, zpsm; uint8_t r, g, bl, a; };
    static const Q kRmw[] = {
        { GS_PRIM_SPRITE,   {  0.f, 640.f,   0.f }, {   0.f, 448.f,   0.f }, 1200u, 1u, 49u, 130,  70, 190,  90 },
        { GS_PRIM_TRIANGLE, {  0.f, 639.f,   0.f }, {   0.f,   0.f, 447.f }, 1300u, 1u, 49u,  70, 190, 130, 200 },
        { GS_PRIM_SPRITE,   {  0.f, 640.f,   0.f }, {   0.f, 448.f,   0.f },  700u, 0u, 50u, 180, 120,  60, 128 },
        { GS_PRIM_TRIANGLE, {320.f,   0.f, 639.f }, {   1.f, 446.f, 446.f },  800u, 1u, 50u,  90, 160, 210, 160 },
    };

    for (const P &pr : kPrims)
    {
        b.state.prim.type = static_cast<GSPrimType>(pr.type);
        b.state.prim.tme = 0u; b.state.prim.abe = 0u; b.state.prim.iip = 1u;
        b.vertexCount = (pr.type == GS_PRIM_SPRITE) ? 2u : 3u;
        for (uint32_t v = 0; v < b.vertexCount; ++v)
        {
            b.vertices[v].x = pr.x[v]; b.vertices[v].y = pr.y[v]; b.vertices[v].z = pr.z;
            b.vertices[v].r = (uint8_t)(pr.r + v * 17u); b.vertices[v].g = (uint8_t)(pr.g + v * 29u);
            b.vertices[v].b = (uint8_t)(pr.bl + v * 43u); b.vertices[v].a = pr.a;
        }
        beginArm();
        TestDrawPrimitiveBanded(vram.data(), kBytes, b);
        endArm("geometry");
    }
    // 12.2490: a bitmask so the four RMW arms can be run one at a time. N=8 is non-reproducible
    // with all four on and N=1 is exact, so the race is in one of them; a mask localises it in two
    // runs instead of by argument.
    const unsigned rmwMask = []() -> unsigned {
        const char *e = std::getenv("PS2X_BANDTEST_RMW");
        return e ? (unsigned)std::strtoul(e, nullptr, 0) : 0xFu;
    }();
    unsigned qi = 0u;
    for (const Q &qr : kRmw)
    {
        const unsigned bit = 1u << (qi++);
        if ((rmwMask & bit) == 0u) continue;
        b.state.prim.type = static_cast<GSPrimType>(qr.type);
        b.state.prim.tme = 0u; b.state.prim.abe = qr.abe; b.state.prim.iip = 1u;
        b.state.context.zbuf.psm = (uint8_t)qr.zpsm;
        // (Cs - Cd) * As / 128 + Cd -- reads the destination, so two threads on one granule differ.
        b.state.context.alpha = 0ull | (0ull << 0) | (1ull << 2) | (0ull << 4) | (1ull << 6);
        b.vertexCount = (qr.type == GS_PRIM_SPRITE) ? 2u : 3u;
        for (uint32_t v = 0; v < b.vertexCount; ++v)
        {
            b.vertices[v].x = qr.x[v]; b.vertices[v].y = qr.y[v]; b.vertices[v].z = qr.z;
            b.vertices[v].r = (uint8_t)(qr.r + v * 23u); b.vertices[v].g = (uint8_t)(qr.g + v * 31u);
            b.vertices[v].b = (uint8_t)(qr.bl + v * 47u); b.vertices[v].a = qr.a;
        }
        beginArm();
        TestDrawPrimitiveBanded(vram.data(), kBytes, b);
        endArm("rmw");
    }

    // ===== 12.2493: THE SELF-ALIAS ARM =====
    // The hazard the game actually exhibits and which every arm above is blind to: fbp=187 is
    // sampled with tbp0=5984, and 5984 == 187<<5 -- the render target read as its own texture (the
    // ALPHA=0x44 composite family). Under banding, band j's sampler reads rows band i is
    // concurrently writing, and the texture coordinate bears no relation to the destination row,
    // so NO band alignment can fix it. This is a read-while-write across the whole surface, not a
    // granularity problem.
    //
    // Enabled separately (PS2X_BANDTEST_ALIAS=1) because it is EXPECTED to be non-deterministic:
    // folding it into the default mask would turn a clean pass/fail into a permanent red.
    const bool aliasArm = []() {
        const char *e = std::getenv("PS2X_BANDTEST_ALIAS");
        return e != nullptr && e[0] != '0';
    }();
    // 12.2510: CT24 and FBMSK are the two remaining REACHABLE read-modify-write stages under
    // banding -- CT24 preserves the destination's top byte and FBMSK preserves masked bits, so both
    // read the word they write. (Alpha test and DATE decide WHICH pixels are written, not how, so
    // they cannot create a shared granule; included anyway because they cost one arm each.) These
    // were listed in 12.2509 as "untested rather than unreachable", which is the honest half of the
    // gap the PSM census could not close.
    {
        struct R { uint32_t fpsm, ate, atst, aref, fbmsk; };
        static const R kStage[] = {
            {  1u, 0u, 0u,   0u, 0x00000000u },   // CT24 frame: top-byte preserve is an RMW
            {  0u, 0u, 0u,   0u, 0x00FF00FFu },   // FBMSK: masked bits preserved from the dest
            {  1u, 0u, 0u,   0u, 0xFF00FF00u },   // both at once
            {  0u, 1u, 6u, 100u, 0x00000000u },   // ATE GREATER: changes the written SET
        };
        for (const R &r : kStage)
        {
            beginArm();
            b.state.prim.type = GS_PRIM_SPRITE;
            b.state.prim.tme = 0u; b.state.prim.abe = 1u; b.state.prim.iip = 1u;
            b.state.context.frame.psm = (uint8_t)r.fpsm;
            b.state.context.frame.fbmsk = r.fbmsk;
            b.state.context.zbuf.psm = 49u; b.state.context.zbuf.zmask = false;
            b.state.context.test = (1ull << 16) | (1ull << 17)
                                 | ((uint64_t)(r.ate & 1u) << 0)
                                 | ((uint64_t)(r.atst & 7u) << 1)
                                 | ((uint64_t)(r.aref & 0xFFu) << 4);
            b.state.context.alpha = 0ull | (0ull << 0) | (1ull << 2) | (0ull << 4) | (1ull << 6);
            b.vertexCount = 2u;
            const float qx[2] = { 0.0f, 640.0f }, qy[2] = { 0.0f, 448.0f };
            for (uint32_t v = 0; v < 2u; ++v)
            {
                b.vertices[v].x = qx[v]; b.vertices[v].y = qy[v]; b.vertices[v].z = 1400u;
                b.vertices[v].r = (uint8_t)(70 + v * 37u); b.vertices[v].g = (uint8_t)(150 + v * 19u);
                b.vertices[v].b = (uint8_t)(210 - v * 41u); b.vertices[v].a = (uint8_t)(90 + v * 60u);
            }
            TestDrawPrimitiveBanded(vram.data(), kBytes, b);
            endArm("stage");
        }
        b.state.context.frame.psm = 0u; b.state.context.frame.fbmsk = 0u;
        b.state.context.test = (1ull << 16) | (1ull << 17);
    }

    if (aliasArm)
    {
        b.state.prim.type = GS_PRIM_SPRITE;
        b.state.prim.tme = 1u; b.state.prim.abe = 1u; b.state.prim.iip = 0u;
        b.state.prim.fst = 1u;
        b.state.context.zbuf.psm = 49u;
        b.state.context.zbuf.zmask = true;          // colour only, so the race is unambiguous
        b.state.context.tex0.tbp0 = 0u;             // == fbp 0 <<5 : the target, as its own source
        b.state.context.tex0.tbw = 10u;
        b.state.context.tex0.psm = 0u;
        // 12.2496: state.textureWidth/Height are the DECODED dims and are the only ones the CPU
        // sampler reads (gs_cpu_backend.cpp:6067); tex0.tw/th are dead for addressing here. They
        // are derived once, in gs_frontend.cpp:2244, which a hand-built batch bypasses -- so they
        // stayed at their default of 1, REPEAT wrapped every coordinate to `coord & 0`, and all
        // 286,720 texels read VRAM byte 0. The sprite WAS drawing; it was sampling a 1x1 texture.
        b.state.context.tex0.tw = 10u; b.state.context.tex0.th = 10u;
        b.state.textureWidth = 1024u; b.state.textureHeight = 1024u;
        // 12.2494: TCC=0, so the source alpha is the VERTEX alpha (128) and not the texel's. With
        // TCC=1 the blend (Cs-Cd)*As/128+Cd collapses to Cd wherever the sampled alpha is low, and
        // the arm wrote 40 bytes out of a 640x448 sprite -- non-zero, so the per-arm zero-check
        // passed it, which is why a NEAR-inert arm needs a threshold and not a zero test.
        b.state.context.tex0.tfx = 0u; b.state.context.tex0.tcc = 0u;
        b.state.context.alpha = 0ull | (0ull << 0) | (1ull << 2) | (0ull << 4) | (1ull << 6);
        b.vertexCount = 2u;
        // Sample offset from the destination by 96 rows, so the taps land in other bands.
        const float sx[2] = { 0.0f, 640.0f }, sy[2] = { 0.0f, 448.0f };
        for (uint32_t v = 0; v < 2u; ++v)
        {
            b.vertices[v].x = sx[v]; b.vertices[v].y = sy[v]; b.vertices[v].z = 1100u;
            b.vertices[v].u = (uint16_t)((v == 0) ? 0u : (640u << 4));
            b.vertices[v].v = (uint16_t)(((v == 0) ? 96u : (96u + 448u)) << 4);
            // 12.2496: rgb=96 so MODULATE gives texel*96>>7 = 0.75*texel, which differs from the
            // destination even where the surface is a constant fill -- otherwise the write is
            // idempotent over the region kRmw[2] flattened and moves nothing. Alpha stays 128 so
            // the blend still collapses to Cs and the self-alias read is the whole source.
            b.vertices[v].r = 96; b.vertices[v].g = 96; b.vertices[v].b = 96; b.vertices[v].a = 128;
        }
        beginArm();
        TestDrawPrimitiveBanded(vram.data(), kBytes, b);
        endArm("self-alias");
    }

    uint64_t h = 1469598103934665603ull;
    for (uint32_t i = 0; i < kBytes; ++i) { h ^= vram[i]; h *= 1099511628211ull; }
    uint64_t nz = 0ull;
    for (uint32_t i = 0; i < kBytes; ++i) if (vram[i] != (uint8_t)((i * 2654435761u) >> 13)) ++nz;
    std::fprintf(stderr,
        "[bandtest] threads=%d  prims=%u  rmwMask=0x%X  alias=%d  bytesChanged=%llu  hash=%016llx%c",
        GSBand::Threads(), (unsigned)(sizeof(kPrims) / sizeof(kPrims[0])), rmwMask, (int)aliasArm,
        (unsigned long long)nz, (unsigned long long)h, 10);
    if (nz == 0ull)
        std::fprintf(stderr, "[bandtest] INERT: nothing was drawn -- this test would pass with the"
                             " rasteriser deleted%c", 10);
    if (inertArms != 0u)
        std::fprintf(stderr, "[bandtest] ** %u ARM(S) INERT ** -- the hash above is an agreement"
                             " about arms that did nothing%c", inertArms, 10);
    std::fflush(stderr);
}

// 12.2488: free wrapper. ps2_runtime.cpp does not include gs_cpu_backend.h and forward-declares
// the self-tests as free functions in ps2x::gs (see its head); this keeps that pattern.
namespace ps2x { namespace gs {
void GsBandEquivalenceTest() { ::GSCpuBackend::RunBandEquivalenceTest(); }
} }

// ===== PLAN 12.2488: THE BANDED PATH, UNDER TEST =====
// 12.2487 measured PS2X_RASTER_THREADS=8 at 2.57x and could not verify it was CORRECT: the suites
// bypass the pool (below), and a live cross-thread comparison is invalid because thread count
// changes what the GUEST does. This entry removes the guest from the question entirely -- a fixed
// primitive list, a deterministically seeded scratch VRAM, dispatched through the SAME pool call
// DrawPrimitive uses. Run it at N=1 and N=8; the hashes must be equal.
void GSCpuBackend::TestDrawPrimitiveBanded(uint8_t *vram, uint32_t vramSize,
                                           const GSPrimitiveBatch &batch)
{
    static GSCpuBackend s_bandHarness;
    s_bandHarness.m_vram = vram;
    s_bandHarness.m_vramSize = vramSize;
    const int nBands = GSBand::Threads();
    int taMin = INT_MAX, taMax = INT_MIN, taVMin = INT_MAX, taVMax = INT_MIN;
    for (uint32_t vi = 0; vi < batch.vertexCount && vi < 3u; ++vi)
    {
        const int vy = (int)batch.vertices[vi].y - ((int)batch.state.context.xyoffset.ofy >> 4);
        if (vy < taMin) taMin = vy;
        if (vy > taMax) taMax = vy;
            const int tv = (int)((batch.state.prim.fst ? batch.vertices[vi].v : 0u) >> 4);
        if (tv < taVMin) taVMin = tv;
        if (tv > taVMax) taVMax = tv;
}
    // 12.2504: same exclusive-bottom-edge rule as DrawPrimitive.
    if (batch.state.prim.type == GS_PRIM_SPRITE && taMax > taMin) --taMax;
    if (batch.state.prim.type == GS_PRIM_SPRITE && taVMax > taVMin) --taVMax;   // 12.2505
    // 12.2506: CLAMP THE DESTINATION TO THE SCISSOR. The extent used raw vertex coordinates, so
    // an unclipped triangle at y=[-938,1040] charged the frame 1,978 rows -- 2.4 MB -- which
    // swallowed a bloom buffer at tbp0=12096 that the primitive cannot reach. The guest cannot
    // write outside the scissor, so those rows are not part of the write set.
    {
        const int sy0 = (int)batch.state.context.scissor.y0, sy1 = (int)batch.state.context.scissor.y1;
        if (taMin < sy0) taMin = sy0;
        if (taMax > sy1) taMax = sy1;
    }
    if (nBands > 1 && !GSBandSelfAlias(batch.state, taMin, taMax, taVMin, taVMax))   // 12.2497, one predicate
    {
        const auto &sc = batch.state.context.scissor;
        const int scLo = (int)sc.y0, scHi = (int)sc.y1;
        if (scHi >= scLo)
            GSBand::ThePool().Run([&]() { s_bandHarness.DrawPrimitiveBanded(batch); },
                                  scLo, scHi, (int)sc.x0, (int)sc.x1);
    }
    else
    {
        s_bandHarness.DrawPrimitiveBanded(batch);
    }
    s_bandHarness.m_vram = nullptr;
    s_bandHarness.m_vramSize = 0u;
}

void GSCpuBackend::TestDrawPrimitiveLive(uint8_t *vram, uint32_t vramSize,
                                         const GSPrimitiveBatch &batch)
{
    // DrawPrimitiveBanded, not DrawPrimitive: the latter is 650 lines of env-gated instrumentation
    // plus the band split, and PS2X_NORASTER makes it return before drawing anything.
    static GSCpuBackend s_harness;
    s_harness.m_vram = vram;
    s_harness.m_vramSize = vramSize;
    s_harness.DrawPrimitiveBanded(batch);
    s_harness.m_vram = nullptr;
    s_harness.m_vramSize = 0u;
}

void GSCpuBackend::TestDrawSpriteLive(uint8_t *vram, uint32_t vramSize,
                                      const GSPrimitiveBatch &batch)
{
    // 12.2397: DrawSprite, not DrawPrimitive -- DrawPrimitive is 650 lines of env-gated
    // instrumentation plus the band split, and PS2X_NORASTER (the harness default in
    // lateraster.ps1) makes it return before drawing anything. Calling it here would give a
    // silently empty oracle under the very environment the tests run in.
    static GSCpuBackend s_harness;
    s_harness.m_vram = vram;
    s_harness.m_vramSize = vramSize;
    s_harness.DrawSprite(batch);
    s_harness.m_vram = nullptr;
    s_harness.m_vramSize = 0u;
}
