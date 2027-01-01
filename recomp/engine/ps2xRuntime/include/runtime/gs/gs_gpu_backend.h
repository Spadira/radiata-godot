// ============================================================================================
//  PLAN 12.2176 -- GPU GS BACKEND: INTERFACE AND SEMANTICS SPEC
// ============================================================================================
//
//  WHY THIS EXISTS
//  ---------------
//  The port renders through gs_cpu_backend.cpp: 8,470 lines of hand-written software GS, every
//  pixel through WritePixel() on the CPU. There is no GPU path in the tree at all -- no Vulkan,
//  no GL, no D3D. Sessions 12.21xx established that essentially every rendering defect chased
//  in this project is a RE-IMPLEMENTATION bug in that file, not a bug in the recompiled game:
//
//      alpha test / AFAIL semantics                    FBA bit-7 forcing, per context
//      PSMCT32 block-column swizzle and page addressing TEXA / CLUT / TBW stride handling
//      GIF arbiter path ordering                       blend-equation operand selection
//
//  A GPU backend retires that whole class. It also fixes throughput: the software path is the
//  frame-budget bottleneck.
//
//  WHAT THIS FILE IS
//  -----------------
//  The API-neutral interface plus the GS semantics the shaders must reproduce. Everything here
//  is identical whether the implementation is OpenGL 4.3 compute (reusing raylib's existing
//  context -- no new SDK) or Vulkan (explicit, but needs the SDK, swapchain, descriptors and an
//  allocator before a single pixel appears). The hard part -- expressing the GS as shaders -- is
//  the same either way, so it is written once, here.
//
//  ⚠ THE SPEC BELOW IS NOT FROM DOCUMENTATION ALONE. Each line marked [n] was established or
//  corrected by measurement in this project, several after multiple wrong answers. A GPU
//  reimplementation that ignores them will reproduce the same bugs on faster hardware.

#pragma once

#include <atomic>
#include <cstdint>
#include <string>
#include "runtime/gs/gs_types.h"

namespace ps2x::gs
{

// ------------------------------------------------------------------------------------------
//  GS SEMANTICS THE SHADERS MUST REPRODUCE
//  Every entry cites the section that established it. Do not "simplify" any of these.
// ------------------------------------------------------------------------------------------
//
//  BLEND      out = ((A - B) * C >> 7) + D
//             A, B, D each select Cs(0) / Cd(1) / 0(2); C selects As(0) / Ad(1) / FIX(2).
//             [12.2163] ALPHA=0x29 decodes A=Cd B=0 C=FIX D=Cs, i.e. out = Cs + FIX/128*Cd --
//             an additive decaying accumulate. Note C=FIX means the blend never reads As at
//             all.
//             [CORRECTED 12.2179] An earlier draft said the fragment alpha then "exists ONLY as
//             the alpha-test key". FALSE. It is ALSO stored to the framebuffer, gates PABE, feeds
//             FBA, and becomes the next draw's Ad / DATE input. A shader that skips storing alpha
//             on FIX-blend draws breaks exactly the FBA chain this spec exists to protect.
//             ⚠ The GS blends RGB only. Alpha is never blended. [12.2170]
//
//  ALPHA TEST ATE b0, ATST b1-3, AREF b4-11, AFAIL b12-13.  [verified vs eestruct.h:1320-1324]
//             ATST 0..7 = NEVER, ALWAYS, LESS, LEQUAL, EQUAL, GEQUAL, GREATER, NOTEQUAL.
//             AFAIL 0..3 = KEEP, FB_ONLY, ZB_ONLY, RGB_ONLY.
//             RGB_ONLY is distinct ONLY for CT32; it degrades to FB_ONLY for CT24/CT16, and the
//             destination alpha must be re-injected. [12.2163]
//
//  FBA        a |= 0x80 when the context's FBA bit is set, and NOT for CT24.
//             ⚠⚠ FBA IS PER-CONTEXT. PRIM.CTXT selects context 1 or 2. [12.2174a] measured
//             ctx.fba set on 26.045% of fragments; the passes writing sub-128 alpha into the
//             render target carry FBA=1, which maps 0->128 and 127->255 and makes the glow
//             extract's ATST=LESS/AREF=128 unsatisfiable. A GPU port MUST carry both contexts
//             and select per draw, or it will reproduce the dead-glow bug exactly.
//
//  DEST ALPHA DATE b14, DATM b15. Tested against the DESTINATION alpha before the write.
//
//  Z TEST     ZTE b16, ZTST b17-18. ZTE=0 means ALWAYS.
//             ⚠ The stored depth is FLOORED, not rounded. [12.2105, from PCSX2 PR #13795]
//
//  FOG        out = (fog * input + (256 - fog) * fogColor) >> 8.
//             ⚠ 256 minus the coefficient, NOT 255. [12.2105, from PCSX2 PR #13844]
//             FOGCOL carries independent R/G/B.
//
//  TFX        0 MODULATE  out = texel * shade >> 7   (identity shade is 128, not 255)
//             1 DECAL     out = texel
//             2 HIGHLIGHT out = texel * shade >> 7 + va
//             3 HIGHLIGHT2 as HIGHLIGHT but alpha = ta when tcc
//             [CORRECTED 12.2179] TCC does NOT simply "select texel vs vertex alpha".
//             For MODULATE the alpha is the PRODUCT (ta*va)>>7; for HIGHLIGHT it is the SUM.
//             TCC=0 means the texture carries no alpha, so out.a = va. MODULATE must CLAMP:
//             255*255>>7 = 508 wraps without it.
//             ⚠ [12.2152] tfx is a TWO-bit field. A one-bit read makes HIGHLIGHT look like
//             MODULATE and silently drops its additive term.
//
//  FBMSK      pixel = (pixel & ~fbmsk) | (destination & fbmsk).   1 = PROTECT.
//             Applied in RGBA8888 BEFORE any 16-bit conversion. [12.2138]
//
//  SWIZZLE    Page 64x32 for PSMCT32. Block 8x8 for CT32/CT24; 16x16 for PSMT8; 32x16 for PSMT4.
//             ⚠ [12.2160] TBW enters the address ONLY through the page index
//             The intra-page block and column tables never see it, so a TBW mismatch CANNOT create
//             structure at block granularity -- it substitutes whole different pages.
//             [CORRECTED 12.2179] The page-row formula is NOT "row = (y/32) * bw" -- that is the
//             32-bit case only. The general form (ps2_gs_memory.h:402) is
//                 row = (y / page.y) * ((bw * 64) / page.x)
//   TRAP (12.2184): that division is INTEGER and it DEGENERATES. For PSMT8 page.x is 128, so at
//   tbw=1 the row multiplier is (1*64)/128 = 0 -- every page row collapses onto row 0. PSMT4 has
//   page.x=128 likewise. The bloom levels this spec cites are sampled as T8/T4 at tbw 1/2/4, i.e.
//   exactly the degenerate case. Decide and state the intended behaviour BEFORE phase 4, or it
//   gets rediscovered as a rendering bug with a much longer trail.
//             giving CT16 (y/64)*bw, PSMT8 (y/64)*(bw/2), PSMT4 (y/128)*(bw/2). The earlier draft
//             was self-contradicting: the bloom levels below are sampled AS T8/T4, the exact
//             formats the 32-bit rule gets wrong.
//             ⚠ One buffer is legitimately read at several (psm, tbw) pairs -- 5984 is sampled
//             as CT32 tbw=9 and the bloom levels as CT32/T8/T4 at tbw 1/2/4. "The buffer" is not
//             well defined without naming the pair. [12.2153]
//
//  TEXA       PSMCT32 texels pass through UNCHANGED. TA0/TA1/AEM apply to 24- and 16-bit only.
//
//  CLUT       ⚠ Known-defective in the CPU path and must NOT be copied: the cache is a single
//             function-static slot shared across backend instances, unguarded, keyed on
//             (cbp,cpsm,csm,csa,sourcePsm), never invalidated when VRAM at CBP is rewritten with
//             the same key. Implement invalidation on any write overlapping CBP.
//
//  DITHER     DIMX/DTHE are decoded and never applied in the CPU path. 16-bit output only.
//
//  ---- ADDED 12.2179: omitted from the first draft. Each is a shipped bug if faithfully copied.
//
//  AFAIL=KEEP MEANS DISCARD. gs_cpu_backend.cpp:342-344 returns {false,false,false}. Read as
//             "keep the pixel", this inverts the most common alpha-test path in the GS.
//  ZTST       NEVER(0) / ALWAYS(1) / GEQUAL(2) / GREATER(3).  libgraph.h:259-262.
//             THERE IS NO LESS. A shader defaulting to GL LESS inverts depth on every draw.
//  COLCLAMP   CLAMP=0 WRAPS, it does not saturate (:3597-3600). And the CPU default is
//             NON-HARDWARE: the fix is off unless PS2X_COLCLAMPFIX is set (:3558-3561).
//  PABE       Per-pixel alpha blending enable (:3533), gated by the fragment alpha.
//  SCANMSK    Decoded and NEVER APPLIED in the CPU path (gs_frontend.cpp:2223).
//  CLAMP      WMS/WMT. REGION_REPEAT is BITWISE, not modular: (coord & MINU) | MAXU  (:257).
//  DATE       Passes iff destAlphaBit == DATM. The bit is 31 for CT32 and 15 for CT16.
//             CT24 always passes.
//  CT24 Ad    The GS supplies 0x80 as destination alpha when blending into RGB24 (:3389).
//  STAGE ORDER  alpha test -> DATE -> Z test -> blend -> FBA -> FBMSK -> format pack.
//             The alpha test sees PRE-FBA alpha; FBMSK can mask away the bit FBA just forced;
//             FBMSK precedes the 16-bit conversion.
//  FOG -- UNRESOLVED DISAGREEMENT. This spec says (f*in + (256-f)*fc) >> 8, one truncation.
//             gs_cpu_backend.cpp:3175-3178 does ((f*in)>>8) + ((invf*fc)>>8), two. Up to 1 LSB per
//             channel. Both cite PCSX2 PR #13844; the SDK is silent. A differential harness against
//             the CPU path WILL show a persistent +-1 fog delta that is not the GPU's fault.
//
//  DISPLAY    The game runs INTERLACED FRAME mode (SMODE2 INT=1 FFMD=1): the framebuffer holds
//             one field's lines and each is scanned twice. Read DH/2 lines and row-double.
//             [12.2161a, verified against the SDK and by a provenance test]

struct GpuGsCaps
{
    bool computeShaders = false;   // GL 4.3 / VK 1.0
    bool storageBuffers = false;   // SSBO / VkBuffer
    bool int64InShader  = false;   // convenient for 64-bit GS regs, not required
    uint32_t maxWorkgroupX = 0;
};

// The GS is a fixed-function unit with a small state vector and a 4 MB local memory. The GPU
// backend mirrors that shape rather than inventing a new one: VRAM is one storage buffer,
// draws are batches, and every per-fragment decision above happens in one shader.
class IGpuGsBackend
{
public:
    virtual ~IGpuGsBackend() = default;

    // Lifecycle. `existingContext` is non-null when the host already owns a GL context
    // (raylib does), in which case the backend must NOT create one.
    virtual bool Initialise(void *existingContext, GpuGsCaps &outCaps) = 0;
    virtual void Shutdown() = 0;

    // GS local memory: 4 MB, resident on the GPU. ReadBack is for probes and the present path;
    // it is expected to be slow and must never be on the per-draw path.
    virtual void UploadVram(const uint8_t *src, uint32_t byteOffset, uint32_t byteCount) = 0;
    virtual void ReadBackVram(uint8_t *dst, uint32_t byteOffset, uint32_t byteCount) = 0;

    // One batch = one PRIM with its full context snapshot. The state MUST carry BOTH contexts'
    // FBA (see the FBA note above) -- gs_types.h gained fbaCtx0/fbaCtx1 for exactly this.
    virtual void SubmitBatch(const GSPrimitiveBatch &batch) = 0;
    virtual void Flush() = 0;

    // Present: honours PMODE/DISPFB/DISPLAY and the interlace rules above.
    virtual void Present(uint32_t displayFbp, uint32_t displayFbw, uint32_t width,
                         uint32_t height, bool fieldDouble) = 0;

    // ⚠ OBSERVABILITY IS A REQUIREMENT, NOT A NICE-TO-HAVE.
    // The CPU backend's per-fragment probes are what isolated every bug this project has fixed.
    // A GPU backend that cannot answer "what alpha did this state sample, and where" would have
    // made the last several investigations impossible. Each implementation must provide at least
    // a fragment-level counter buffer keyed by (fbp, tbp0, psm, tbw) -- cheap on GPU, and the
    // direct analogue of [rastdump]/[alphahunt].
    // ⚠ And every such census MUST carry an overflow counter. Eight capped probes in one session
    // each produced confident wrong answers before anything counted what they dropped.
    virtual void BeginCensus() {}
    virtual void EndCensus(void *outStats) { (void)outStats; }
};

// Factory. Returns nullptr if the platform cannot support the backend, in which case the caller
// must fall back to the CPU path -- which stays as the reference implementation, but is NOT a
// blanket oracle (12.2179/12.2184). It is a CHANGE DETECTOR with a known-divergence list:
// COLCLAMP, SCANMSK, fog +/-1, CLUT invalidation. Outside that list it IS usable as ground
// truth -- and 12.2184 shows the converse error is just as costly: refusing ps2_gs_memory.cpp
// (not on the list) left the swizzle unverified for three sections behind a test that six wrong
// address functions passed identically. Distrust the listed parts, not the whole file.
// for differential testing (see gs_gpu_backend_notes.md).
IGpuGsBackend *CreateGlComputeGsBackend();

// 12.2394: does a compute dispatch through SSBO binding 0 see UploadVram's bytes?
bool GlGsVramVisibleToShader(IGpuGsBackend *backend);

// 12.2406: 0 = the GPU sprite kernel can take this batch; non-zero = why not.
int GlSpriteEligibility(const GSPrimitiveBatch &batch);
// 12.2424: texture overlaps framebuffer -- snapshot it, do not refuse it.
bool GlSpriteAliases(const GSPrimitiveBatch &batch);
// 12.2590: the byte range an aliasing sprite READS (texture, plus CLUT for indexed formats), so
// the snapshot can copy that instead of all 4 MB. False = copy everything; it is NOT "no snapshot
// needed".
bool GsSpriteReadExtent(const GSPrimitiveBatch &batch, uint32_t &loOut, uint32_t &hiOut);
const char *GlSpriteRejectName(int reason);

// 12.2409: dispatch one eligible sprite into the GL backend's VRAM mirror.
// 12.2435: tri-state, so a fully-scissored sprite cannot be counted as a dispatch.
enum { kGlSprRefused = 0, kGlSprDispatched = 1, kGlSprNoWork = 2 };
int GlSpriteDispatch(IGpuGsBackend *backend, const GSPrimitiveBatch &batch);
extern unsigned long long g_glSpriteScissored, g_glSpriteDispatched, g_glSpriteWraps;
// 12.2549: frame-level sync, so the amortised (batched) GPU cost can be priced without building
// batching. GsGlFinish blocks until the GPU is idle; the px/dispatch counters accumulate while
// PS2X_GLSYNC_FRAME suppresses the per-dispatch sync.
void GsGlFinish();

// 12.2555: how many times the LIVE path has handed a batch to the GL backend. The hybrid
// teardown line used to print a hardcoded "gpu=0 ... (100.0% still CPU)"; this is the
// measurement that line was pretending to be.
unsigned long long GsGlSubmitBatchCalls();

// 12.2559: PS2X_GLONEDISP defers every sprite dispatch and issues ONE grid of the summed
// workgroup count at frame end. Timing probe: it renders garbage by design, and is only
// ever compared against another PS2X_GLNOARGS arm computing the same function.
void GsGlFlushMergedDispatch();
unsigned long long GsGlMergeFlushes();
unsigned long long GsGlMergeGroups();
extern std::atomic<unsigned long long> g_glFramePx, g_glFrameDisp;
// 12.2576: THE sprite kernel text, for whichever backend is compiling it. `vulkanDialect`
// selects #version 450 + explicit `set = 0` on the bindings and changes nothing else. Both
// backends compile this one function's output: the swizzle block/column tables inside it are
// transcribed hardware permutations, not derivable from a formula, so a second copy is a copy
// that drifts.
// 12.2577: the sprite's scissor-clipped rect. `ux0/uy0` are the UNCLIPPED origin: texcoords
// interpolate from there, so clipping a sprite must not slide its texture.
struct GsSpriteRect
{
    bool draws = false;
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0;   // inclusive, already scissor-clipped
    int ux0 = 0, uy0 = 0;
    int spanX = 1, spanY = 1;
};

// Packs the 39 draw parameters the sprite kernel reads from binding 1, for whichever backend is
// dispatching. `argsOut` must have room for 39 int32_t. Returns false when the sprite is fully
// scissored -- correct to draw nothing, but NOT a dispatch, and counting it as one inflated every
// "N sprites rasterised by the GPU kernel" figure in 12.2418-12.2426.
bool GsPackSpriteArgs(const GSPrimitiveBatch &batch, int32_t *argsOut, GsSpriteRect &rectOut);

std::string GsSpriteKernelSource(bool vulkanDialect);

// 12.2598: the TRIANGLE kernel's text, same contract. ⚠ Its binding 2 is Fargs (floats), not Tex,
// so it needs its own descriptor set layout -- the two kernels are not interchangeable. And it is
// INCOMPLETE per 12.2592: coverage + Gouraud + CT32 + Z, with no ROP tail and no indexed formats.
std::string GsTriangleKernelSource(bool vulkanDialect);

// 12.2600: 0 = the CURRENT triangle kernel can take this batch; non-zero = why not. Every non-zero
// reason is a real capability gap (no blend/ATE/FBMSK/FBA/DATE/fog/indexed formats), so the census
// of these reasons over live batches sizes the ROP merge.
// 12.2601: the triangle rect, and the 35 int + 20 float draw parameters the triangle kernel
// reads. NEW code rather than an extraction -- the packing in the self-test reads a fixture, not
// GS state (12.2599). False = degenerate or fully scissored: correct to draw nothing, NOT a
// dispatch.
struct GsTriRect
{
    bool draws = false;
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    float fx[3] = {0, 0, 0}, fy[3] = {0, 0, 0};
};
bool GsPackTriangleArgs(const GSPrimitiveBatch &batch, int32_t *argsOut, float *fargsOut,
                        GsTriRect &rectOut);

int GsTriangleEligibility(const GSPrimitiveBatch &batch);
const char *GsTriangleRejectName(int reason);

IGpuGsBackend *CreateVulkanGsBackend();

// Vulkan Phase 0/1 self-tests. PS2X_VKVALIDATE=1 arms validation and proves the channel audible
// before any conclusion is drawn from its silence.
bool VkGsPhase0SelfTest();
bool VkGsCompileSpriteKernel();
// Phase 2: the LIVE SubmitBatch against GSCpuBackend::TestDrawSpriteLive, headless. The CPU is a
// CHANGE DETECTOR with a known-divergence list (COLCLAMP, SCANMSK, fog, CLUT); the arms are chosen
// to stay off it, so a disagreement is a real defect.
bool VkGsSpritePhase2();
// Phase 3: throughput at sustained load, ORDERED vs UNORDERED. The unordered arm is incorrect by
// construction and exists only to price the GS's in-order requirement.
bool VkGsSaturationBench();
bool VkGsCompileTriangleKernel();

// 12.2586: the Vulkan twin of GlSpriteDispatch, same tri-state contract (kGlSprRefused /
// kGlSprDispatched / kGlSprNoWork), so the live and replay loops can drive either backend.
int VkSpriteDispatch(IGpuGsBackend *backend, const GSPrimitiveBatch &batch);
int VkTriangleDispatch(IGpuGsBackend *backend, const GSPrimitiveBatch &batch);
void VkGsSpriteCounters(unsigned long long &dispatched, unsigned long long &refused,
                        unsigned long long &noWork, unsigned long long &aliased);

} // namespace ps2x::gs
