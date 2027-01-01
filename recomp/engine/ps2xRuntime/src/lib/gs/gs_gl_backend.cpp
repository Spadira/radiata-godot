// ============================================================================================
//  PLAN 12.2181 -- GL 4.3 COMPUTE GS BACKEND: PHASE 1/2 SKELETON + VRAM SSBO + SWIZZLE
// ============================================================================================
//
//  Phase 0 (12.2180a) proved a compute dispatch actually writes on this machine:
//      rlGetVersion()=4 (RL_OPENGL_43), program!=0, ssbo!=0, 256/256 words correct.
//  That mattered because the project had been building GRAPHICS_API_OPENGL_33, under which
//  rlComputeShaderDispatch is a SILENT EMPTY FUNCTION -- compute code links and renders nothing.
//
//  This file starts Phase 1 (skeleton) and Phase 2 (VRAM as one SSBO + the swizzle in shader).
//
//  WHY THE SWIZZLE IS FIRST, AND WHY IT NEEDS NO ORACLE
//  ----------------------------------------------------
//  The CPU path is NOT a correctness oracle -- 12.2179 records four places where it is known
//  wrong (COLCLAMP saturates where hardware wraps; SCANMSK decoded but never applied; fog differs
//  from the spec by 1 LSB; the CLUT cache never invalidates). Agreement with it can be a FALSE
//  PASS that certifies a bug into the shader.
//  The swizzle, by contrast, has a property that needs no reference at all: address(x,y) must be
//  a BIJECTION over the page. Round-tripping a known pattern through write-then-read, and
//  separately checking that every address in a page is hit exactly once, are self-validating.
//  That is the only kind of test worth building first.
//
//  ⚠ GLSL is written with RAW STRING LITERALS. This session lost time five times to backslash-n
//  being mangled between the editor and the file; R"GLSL(...)GLSL" removes escapes entirely.

#include "runtime/gs/gs_gpu_backend.h"
#include "runtime/gs/gs_cpu_backend.h"   // 12.2358: the live fragment oracle
#include <chrono>   // 12.2536: timing the GL dispatch
#include "runtime/gs/ps2_gs_memory.h"   // 12.2184: ReadCT32 -- the positional oracle

#include <cmath>      // 12.2347: std::floor in the bilinear oracle
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <string>

#include "raylib.h"
#include "rlgl.h"

// 12.2185: the real memory barrier. Both prior call sites were undefined behaviour that happened to
// work on this NVIDIA driver -- and for the raster test that UB had a FALSE-PASS channel, not just a
// false-fail one: the only words both dispatches touch are the shared diagonal, exactly where the
// `doubled` counter must fire, so a lost atomicOr there turns a genuine double-cover into a clean PASS.
extern "C" { extern void (*glad_glMemoryBarrier)(unsigned int); }
// 12.2538: glFinish, declared the same way. glMemoryBarrier ORDERS memory access; it does not
// block the CPU until the shader completes, which is why 12.2537's timer read 0.002 s for 40,000
// dispatches -- it measured ENQUEUE. Only a completion sync makes a CPU-side clock meaningful.
extern "C" { extern void (*glad_glFinish)(void); }

namespace {
constexpr unsigned int kSsboBarrierBits = 0x00002000u   // GL_SHADER_STORAGE_BARRIER_BIT
                                        | 0x00000200u;  // GL_BUFFER_UPDATE_BARRIER_BIT
// ===== PLAN 12.2549: A FRAME-LEVEL SYNC, SO BATCHING CAN BE PRICED WITHOUT BUILDING IT =====
// 12.2538 measured 3.6 ns/px marginal with a glFinish after EVERY sprite and ~one workgroup per
// SM. 12.2540's buckets show no sprite in this scene exceeds 100k px, so there is no data point at
// high occupancy and "batching fixes it" is an inference, not a measurement. Moving the sync from
// per-dispatch to per-FRAME is exactly what batching would achieve for the sync term, and mode 5
// already dispatches GPU sprites with no CPU work interleaved -- so one glFinish around its whole
// loop prices the amortised cost directly, with no batching code written.
void GsGlBarrier()
{
    if (glad_glMemoryBarrier != nullptr) glad_glMemoryBarrier(kSsboBarrierBits);
    else
    {
        static bool warned = false;
        if (!warned) { warned = true;
            std::fprintf(stderr, "[glgs] WARNING: glMemoryBarrier unavailable -- results are UB\n"); }
    }
}


} // namespace

// 12.2345: the LIVE CSM1 palette index (swizzleClutIndexCSM1 swaps address bits 3 and 4).
// Defined at global scope in gs_cpu_backend.cpp because resolveClutIndex has internal linkage.
uint32_t Ps2xResolveClutIndexLive(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
// 12.2347: the LIVE wrap and filter primitives (anonymous namespace in gs_cpu_backend.cpp).
int      Ps2xWrapTexCoordLive(int, int, uint32_t, uint32_t, uint32_t);
uint32_t Ps2xLerpChannelLive(uint32_t, uint32_t, uint32_t, uint32_t, float, float);

namespace ps2x::gs
{

// 12.2351: forward declarations -- the mutant helpers are defined below, next to the table, but
// GlGsSelfTestSwizzle comes first in this file and now needs a negative control too.
static bool ApplyGlMutant(std::string &src, int mode, const char *fnName, const char *label);
static int  GlMutantMode();
// ===== PLAN 12.2555: A COUNT, WHERE A HARDCODED ASSERTION USED TO BE =====
// The hybrid teardown printed "gpu=0 cpu=%llu (100.0%% still CPU)" with both args the same
// total -- gpu=0 and 100.0% were LITERAL TEXT. It could not print anything else, and it was
// quoted as evidence that the live path drops GPU batches. It does not: SubmitBatch warns on
// its FIRST call and that warning is in no log, so it has never been called once.
//
// Defined HERE, at ps2x::gs scope above the file-local anonymous namespace: below it the
// symbol gets internal linkage (LNK2019, the same trap GsGlFinish hit in 12.2549), and a
// forward declaration at ps2x::gs scope plus a definition inside the anonymous namespace is
// C2872 ambiguous. One definition, one scope, visible to everything after it.
std::atomic<unsigned long long> g_glSubmitBatchCalls{0ull};
unsigned long long GsGlSubmitBatchCalls()
{
    return g_glSubmitBatchCalls.load(std::memory_order_relaxed);
}

namespace
{

// GS local memory is 4 MB. One SSBO, addressed as 32-bit words, exactly as the hardware sees it.
constexpr uint32_t kVramBytes = 4u * 1024u * 1024u;

// ===== PLAN 12.2453: SEED THE ARMS FROM REAL VRAM =====
// Every arm so far seeds VRAM with a Knuth multiplicative hash. That is the right choice for an
// ADDRESSING test -- every byte differs from its neighbours, so a write landing at the wrong
// address is visible -- and it is the wrong choice for everything else: real texels have runs of
// equal bytes, real palettes have structure, real framebuffers have alpha that is 0x80 or 0x00
// far more often than uniformly random. A shader can be wrong in a way that only shows on data
// with structure.
//
// PCSX2's save state carries the GS's actual 4 MB (12.2450), so PS2X_VRAMSEED=<file> substitutes
// it. The pattern remains the default because the addressing arms depend on it; this is a second
// population, not a replacement.
//
// Loud on failure: a seed file that cannot be read must NOT silently fall back to the pattern,
// because then a run that believes it tested real data tests the old data instead -- the exact
// shape of the stale-artefact error 12.2451 recorded.

// ===== PLAN 12.2464: THE "REAL VRAM" POPULATION WAS SAMPLING NOTHING =====
// 12.2453 substituted PCSX2's 4 MB for the hash pattern and called it a second population. It was
// not. Measured from the seed file itself:
//     tbp0 = 0x1000 (every textured arm)  ->  32,768 bytes, ALL ZERO, 1 distinct word
//     cbp  = 0x2000 (every indexed arm)   ->  1,024 bytes, 256 copies of one constant
//     tbp  = 8192   (the bind2 arms)      ->  1 distinct word
// So every textured arm sampled texel 0x00000000, and with MODULATE that is `outv = 0` for every
// pixel regardless of the weights. The sampler, the bilinear taps, both wrap modes, the 1/16
// quantisation, MODULATE, TCC, the CSM1 index swizzle and the T4 nibble select were ALL
// unobservable -- bilinear between four identical zero texels is zero however you weight it.
// "Real VRAM 54/54" was very nearly a statement about memset.
//
// The seed is a title-screen capture; its textures live elsewhere. A scan for populated, VARIED
// 32 KB regions finds block 13184 with 8,006 distinct words in 32 KB, and several more. So the
// fix is not a different seed, it is pointing the arms at where the data is.
//
// Overridable rather than hardcoded, because the two seeds want different bases: the hash pattern
// fills all of VRAM so 0x1000 is fine there, and moving it would invalidate the addressing arms
// that depend on the existing layout.
static uint32_t GlArmTbp()
{
    static const uint32_t v = []() -> uint32_t {
        const char *e = std::getenv("PS2X_ARMTBP");
        return (e && e[0]) ? (uint32_t)std::strtoul(e, nullptr, 0) : 0x1000u;
    }();
    return v;
}
static uint32_t GlArmCbp()
{
    static const uint32_t v = []() -> uint32_t {
        const char *e = std::getenv("PS2X_ARMCBP");
        return (e && e[0]) ? (uint32_t)std::strtoul(e, nullptr, 0) : 0x2000u;
    }();
    return v;
}

static bool GlSeedVram(std::vector<uint8_t> &seed)
{
    seed.resize(kVramBytes);
    static const char *s_path = std::getenv("PS2X_VRAMSEED");
    static int s_state = -1;                 // -1 untried, 0 pattern, 1 file
    static std::vector<uint8_t> s_file;
    if (s_state == -1)
    {
        s_state = 0;
        if (s_path != nullptr && s_path[0] != 0)
        {
            if (FILE *f = std::fopen(s_path, "rb"))
            {
                s_file.resize(kVramBytes);
                const size_t got = std::fread(s_file.data(), 1, kVramBytes, f);
                std::fclose(f);
                if (got == (size_t)kVramBytes)
                {
                    uint64_t nz = 0ull;
                    for (uint32_t i = 0u; i < kVramBytes; ++i) if (s_file[i]) ++nz;
                    // 12.2464: a right-sized file was accepted silently, and the recipe in 12.2450
                    // makes an off-by-509 extraction produce exactly 4,194,304 bytes of SHIFTED
                    // VRAM -- the same class of error as the stale artefact that motivated the
                    // loader. A byte-frequency check will not prove it is this game's VRAM, but it
                    // rejects an all-zero, all-one, or near-uniform file, which is what a bad
                    // extraction usually looks like.
                    uint64_t hist[256] = {};
                    for (uint32_t i = 0u; i < kVramBytes; ++i) ++hist[s_file[i]];
                    uint64_t top = 0ull; unsigned distinct = 0u;
                    for (int b = 0; b < 256; ++b)
                    { if (hist[b] > top) top = hist[b]; if (hist[b]) ++distinct; }
                    if (distinct < 16u || top > (uint64_t)kVramBytes * 15ull / 16ull)
                    {
                        std::fprintf(stderr,
                            "[glseed] REFUSING %s: %u distinct byte values, most common is %.1f%%"
                            " -- this does not look like VRAM%c",
                            s_path, distinct, 100.0 * (double)top / (double)kVramBytes, 10);
                        std::fflush(stderr);
                        s_state = 2;
                        return false;
                    }
                    s_state = 1;
                    std::fprintf(stderr,
                        "[glseed] REAL VRAM from %s: %u bytes, %.1f%% non-zero%c",
                        s_path, kVramBytes, 100.0 * (double)nz / (double)kVramBytes, 10);
                }
                else
                {
                    std::fprintf(stderr,
                        "[glseed] REFUSING: %s is %zu bytes, need %u -- arms will NOT run%c",
                        s_path, got, kVramBytes, 10);
                    s_state = 2;
                }
            }
            else
            {
                std::fprintf(stderr,
                    "[glseed] REFUSING: cannot open %s -- arms will NOT run%c", s_path, 10);
                s_state = 2;
            }
            std::fflush(stderr);
        }
    }
    if (s_state == 2) return false;          // asked for real VRAM and did not get it
    if (s_state == 1) { std::memcpy(seed.data(), s_file.data(), kVramBytes); return true; }
    for (uint32_t i = 0u; i < kVramBytes; ++i)
        seed[i] = (uint8_t)((i * 2654435761u) >> 13);
    return true;
}

constexpr uint32_t kVramWords = kVramBytes / 4u;

// ------------------------------------------------------------------------------------------
//  The PSMCT32 address function, in GLSL, mirroring ps2_gs_memory.h.
//
//  Page 64x32, block 8x8, column 8x2. The block and column tables are the GS's own permutation
//  and are NOT derivable from a formula -- they must be transcribed. They are the same tables
//  the CPU path uses (ps2_gs_memory.cpp:45-51 and :130-140), NOT SDK-confirmed -- the SDK on disk has no swizzle tables; verified positionally instead.
//
//  ⚠ 12.2179: TBW enters ONLY through the page index, and the general page-row form is
//      row = (y / page.y) * ((bw * 64) / page.x)
//  which for CT32 is (y/32)*bw. The 32-bit special case is written out here deliberately; the
//  other formats get their own entry points rather than a shared "bw" fudge, because conflating
//  them is exactly the error 12.2179 corrected in the spec.
// ------------------------------------------------------------------------------------------
const char *kSwizzleGlsl = R"GLSL(
const uint blockTable32[32] = uint[32](
     0u,  1u,  4u,  5u, 16u, 17u, 20u, 21u,
     2u,  3u,  6u,  7u, 18u, 19u, 22u, 23u,
     8u,  9u, 12u, 13u, 24u, 25u, 28u, 29u,
    10u, 11u, 14u, 15u, 26u, 27u, 30u, 31u
);
const uint columnTable32[16] = uint[16](
     0u,  1u,  4u,  5u,  8u,  9u, 12u, 13u,
     2u,  3u,  6u,  7u, 10u, 11u, 14u, 15u
);

// Word address of pixel (x,y) in a PSMCT32 surface based at block `base`, stride `bw` (64-px units).
uint addrCT32(uint base, uint bw, uint x, uint y)
{
    uint pageX = x >> 6u;              // page is 64 wide
    uint pageY = y >> 5u;              // page is 32 tall
    uint page  = (base >> 5u) + pageY * bw + pageX;   // 12.2179: bw enters ONLY here

    uint px = x & 63u;
    uint py = y & 31u;

    uint blockIdx = (base & 31u) + blockTable32[(py >> 3u) * 8u + (px >> 3u)];
    uint bx = px & 7u;
    uint by = py & 7u;
    uint colIdx = columnTable32[(by & 1u) * 8u + bx];

    // 12.2185: the CPU wraps mod 4 MB (ps2_gs_memory.h:530, `& (MEMORY_SIZE - sizeof(PackedT))`),
    // matching GS hardware. Without this the GLSL writes OUT OF BOUNDS: base=16383, bw=1, (x=0,y=32)
    // indexes word 1,050,560, which is 1,985 words past the end of the 4 MB SSBO. BP is 14 bits, so
    // that base is reachable guest state.
    return (page * 2048u + blockIdx * 64u + (by >> 1u) * 16u + colIdx) & 0xFFFFFu;
}
)GLSL";

// ===== PLAN 12.2356: PSMZ24 ADDRESSING =====
// 12.2355 measured the depth buffer as PSMZ24 (49) and PSMZ16 (50) -- neither validated. Z24 is a
// 32-bit surface with CT32's page/column geometry, so this is addrCT32 with ONE substitution:
// BlockTableZ32, which is NOT BlockTableC32 (verified: the two tables differ). Reusing addrCT32
// unchanged for Z24 would have been the obvious move and would have been wrong.
// Table GENERATED from ps2_gs_memory.cpp, the file the live path feeds to InitPageLookupTable.
const char *kSwizzleZ24Glsl = R"GLSL(
const uint blockTableZ32[32] = uint[32](
     24u,  25u,  28u,  29u,   8u,   9u,  12u,  13u,
     26u,  27u,  30u,  31u,  10u,  11u,  14u,  15u,
     16u,  17u,  20u,  21u,   0u,   1u,   4u,   5u,
     18u,  19u,  22u,  23u,   2u,   3u,   6u,   7u
);
uint addrZ24(uint base, uint bw, uint x, uint y)
{
    uint pageX = x >> 6u;
    uint pageY = y >> 5u;
    uint page  = (base >> 5u) + pageY * bw + pageX;
    uint px = x & 63u;
    uint py = y & 31u;
    uint blockIdx = (base & 31u) + blockTableZ32[(py >> 3u) * 8u + (px >> 3u)];
    uint bx = px & 7u;
    uint by = py & 7u;
    uint colIdx = columnTable32[(by & 1u) * 8u + bx];
    return (page * 2048u + blockIdx * 64u + (by >> 1u) * 16u + colIdx) & 0xFFFFFu;
}
)GLSL";

// ===== PLAN 12.2356: PSMZ16 ADDRESSING =====
// Derived from PixelStorageTraits<Z16>::Address, not guessed:
//   PageExtent {64,64}  ColumnExtent {16,8}  =>  BlockExtent {4,8}, 32 blocks
//   PixelsPerBlock = 64*64/32 = 128     PixelsPerPage = 4096
//   PageId = base/32 + (y/64)*((bw*64)/64) + x/64   ->  (y>>6)*bw + (x>>6), NO clamp (12.2326)
// Returns a 16-BIT PIXEL address. Read computes bits = addr*16, so the caller does
//   byte = (addr*2) & (MEMORY_SIZE - sizeof(u16)); masking here uses the pixel-domain 0x1FFFFF.
// Tables GENERATED from ps2_gs_memory.cpp -- the file the live path feeds InitPageLookupTable.
const char *kSwizzleZ16Glsl = R"GLSL(
const uint blockTableZ16[32] = uint[32](
     24u,  26u,  16u,  18u,
     25u,  27u,  17u,  19u,
     28u,  30u,  20u,  22u,
     29u,  31u,  21u,  23u,
      8u,  10u,   0u,   2u,
      9u,  11u,   1u,   3u,
     12u,  14u,   4u,   6u,
     13u,  15u,   5u,   7u
);
const uint columnTableZ16[128] = uint[128](
       0u,    2u,    8u,   10u,   16u,   18u,   24u,   26u,    1u,    3u,    9u,   11u,   17u,   19u,   25u,   27u,
       4u,    6u,   12u,   14u,   20u,   22u,   28u,   30u,    5u,    7u,   13u,   15u,   21u,   23u,   29u,   31u,
      32u,   34u,   40u,   42u,   48u,   50u,   56u,   58u,   33u,   35u,   41u,   43u,   49u,   51u,   57u,   59u,
      36u,   38u,   44u,   46u,   52u,   54u,   60u,   62u,   37u,   39u,   45u,   47u,   53u,   55u,   61u,   63u,
      64u,   66u,   72u,   74u,   80u,   82u,   88u,   90u,   65u,   67u,   73u,   75u,   81u,   83u,   89u,   91u,
      68u,   70u,   76u,   78u,   84u,   86u,   92u,   94u,   69u,   71u,   77u,   79u,   85u,   87u,   93u,   95u,
      96u,   98u,  104u,  106u,  112u,  114u,  120u,  122u,   97u,   99u,  105u,  107u,  113u,  115u,  121u,  123u,
     100u,  102u,  108u,  110u,  116u,  118u,  124u,  126u,  101u,  103u,  109u,  111u,  117u,  119u,  125u,  127u
);
uint addrZ16(uint base, uint bw, uint x, uint y)
{
    // 12.2360: SPELLED TO MATCH THE MUTANT HOOKS. The first version wrote (y >> 6u) * bw and
    // + (x >> 6u) and (blockId >> 5u) * 4096u, none of which any kGlMut entry matches -- so four
    // of five mutants printed FAILED TO APPLY and PSMZ16's maximum achievable evidence was ONE
    // address term. A function that is correct but unreachable by the controls is a function with
    // no demonstrated sensitivity, which is the failure this file has now recorded five times.
    uint pageX = x >> 6u;              // page is 64 wide for a 16-bit surface
    uint pageY = y >> 6u;              // and 64 tall
    uint page  = (base >> 5u) + pageY * bw + pageX;
    uint blockId = (base & 31u) + blockTableZ16[((y >> 3u) & 7u) * 4u + ((x >> 4u) & 3u)];
    uint pageOff = (blockId >> 5u) << 12u;      // 4096 pixels per page, as a shift for mutant 3
    uint local   = blockId & 31u;
    uint col     = columnTableZ16[(y & 7u) * 16u + (x & 15u)];
    return (page * 4096u + pageOff + local * 128u + col) & 0x1FFFFFu;
}
)GLSL";

// ===== PLAN 12.2323: PSMT8 SOURCE ADDRESSING IN GLSL =====
// 12.2322 specified the Phase-3 target: one shader for {PSMT8, PSMT4} x {abe 0,1}, MODULATE,
// TCC=1, dest PSMCT32 -- ~39% of rasterised pixels in this scene. The destination side reuses
// addrCT32, already verified against the CPU path (12.2179/12.2185). This is the SOURCE side.
//
// The tables below are GENERATED from ps2_gs_psmt8.h at edit time, not retyped: 12.2185 records
// that a hand-copied permutation table produced a shader that passed a count-based test while
// being wrong, and a transcription slip here is exactly that failure again.
const char *kSwizzleP8Glsl = R"GLSL(
const uint blockTable8[32] = uint[32](
      0u,   1u,   4u,   5u,  16u,  17u,  20u,  21u,
      2u,   3u,   6u,   7u,  18u,  19u,  22u,  23u,
      8u,   9u,  12u,  13u,  24u,  25u,  28u,  29u,
     10u,  11u,  14u,  15u,  26u,  27u,  30u,  31u
);
const uint columnTable8[256] = uint[256](
      0u,   4u,  16u,  20u,  32u,  36u,  48u,  52u,   2u,   6u,  18u,  22u,  34u,  38u,  50u,  54u,
      8u,  12u,  24u,  28u,  40u,  44u,  56u,  60u,  10u,  14u,  26u,  30u,  42u,  46u,  58u,  62u,
     33u,  37u,  49u,  53u,   1u,   5u,  17u,  21u,  35u,  39u,  51u,  55u,   3u,   7u,  19u,  23u,
     41u,  45u,  57u,  61u,   9u,  13u,  25u,  29u,  43u,  47u,  59u,  63u,  11u,  15u,  27u,  31u,
     96u, 100u, 112u, 116u,  64u,  68u,  80u,  84u,  98u, 102u, 114u, 118u,  66u,  70u,  82u,  86u,
    104u, 108u, 120u, 124u,  72u,  76u,  88u,  92u, 106u, 110u, 122u, 126u,  74u,  78u,  90u,  94u,
     65u,  69u,  81u,  85u,  97u, 101u, 113u, 117u,  67u,  71u,  83u,  87u,  99u, 103u, 115u, 119u,
     73u,  77u,  89u,  93u, 105u, 109u, 121u, 125u,  75u,  79u,  91u,  95u, 107u, 111u, 123u, 127u,
    128u, 132u, 144u, 148u, 160u, 164u, 176u, 180u, 130u, 134u, 146u, 150u, 162u, 166u, 178u, 182u,
    136u, 140u, 152u, 156u, 168u, 172u, 184u, 188u, 138u, 142u, 154u, 158u, 170u, 174u, 186u, 190u,
    161u, 165u, 177u, 181u, 129u, 133u, 145u, 149u, 163u, 167u, 179u, 183u, 131u, 135u, 147u, 151u,
    169u, 173u, 185u, 189u, 137u, 141u, 153u, 157u, 171u, 175u, 187u, 191u, 139u, 143u, 155u, 159u,
    224u, 228u, 240u, 244u, 192u, 196u, 208u, 212u, 226u, 230u, 242u, 246u, 194u, 198u, 210u, 214u,
    232u, 236u, 248u, 252u, 200u, 204u, 216u, 220u, 234u, 238u, 250u, 254u, 202u, 206u, 218u, 222u,
    193u, 197u, 209u, 213u, 225u, 229u, 241u, 245u, 195u, 199u, 211u, 215u, 227u, 231u, 243u, 247u,
    201u, 205u, 217u, 221u, 233u, 237u, 249u, 253u, 203u, 207u, 219u, 223u, 235u, 239u, 251u, 255u
);

// Byte address of texel (x,y) in a PSMT8 surface based at block `base`, stride `bw`.
// Mirrors PixelStorageTraits<P8>::Address (ps2_gs_memory.h:459) -- the LIVE path. It does NOT
// mirror ps2_gs_psmt8.h::addrPSMT8, which 12.2323 wrongly used as the reference and which has no
// callers; see 12.2326 for the bw<2 divergence that mistake introduced.
uint addrP8(uint base, uint bw, uint x, uint y)
{
    // 12.2326: NO max(...,1) CLAMP. The live path is PixelStorageTraits<P8>::Address, whose
    // PageId() computes row = (y / peY) * ((bw * 64) / peX) with peX=128 -- i.e. exactly bw>>1,
    // and ZERO when bw<2. 12.2323 transcribed the clamp from GSPSMT8::addrPSMT8 in the header,
    // which has no callers anywhere in the tree. Verified divergence at bw in {0,1}: one 8192-byte
    // page per 64 rows. Agreement for bw>=2 over 40,572 comparisons.
    uint pagesPerRow = bw >> 1u;
    uint page    = (base >> 5u) + (y >> 6u) * pagesPerRow + (x >> 7u);
    uint blockId = (base & 31u) + blockTable8[((y >> 4u) & 3u) * 8u + ((x >> 4u) & 7u)];
    uint pageOff = (blockId >> 5u) << 13u;
    uint local   = blockId & 31u;
    uint col     = columnTable8[(y & 15u) * 16u + (x & 15u)];
    // 12.2185: wrap mod 4 MB as the CPU does; BP is 14 bits so an out-of-range base is
    // reachable guest state and would index past the SSBO.
    return ((page << 13u) + pageOff + local * 256u + col) & 0x3FFFFFu;
}
)GLSL";

// ===== PLAN 12.2326: PSMT4 SWIZZLE =====
// Tables GENERATED by parsing BlockTableP4 / ColumnTable4 out of ps2_gs_memory.cpp -- the tables the
// LIVE path actually feeds to InitPageLookupTable -- not retyped, and not taken from
// ps2_gs_psmt4.h::addrPSMT4, which has zero callers in the tree. (They happen to be numerically
// identical, but 12.2326 established that reference and live can diverge in the surrounding
// arithmetic even when the tables agree, so provenance is the live file.)
const char *kSwizzleP4Glsl = R"GLSL(
const uint blockTable4[32] = uint[32](
      0u,   2u,   8u,  10u,
      1u,   3u,   9u,  11u,
      4u,   6u,  12u,  14u,
      5u,   7u,  13u,  15u,
     16u,  18u,  24u,  26u,
     17u,  19u,  25u,  27u,
     20u,  22u,  28u,  30u,
     21u,  23u,  29u,  31u
);
const uint columnTable4[512] = uint[512](
       0u,    8u,   32u,   40u,   64u,   72u,   96u,  104u,    2u,   10u,   34u,   42u,   66u,   74u,   98u,  106u,    4u,   12u,   36u,   44u,   68u,   76u,  100u,  108u,    6u,   14u,   38u,   46u,   70u,   78u,  102u,  110u,
      16u,   24u,   48u,   56u,   80u,   88u,  112u,  120u,   18u,   26u,   50u,   58u,   82u,   90u,  114u,  122u,   20u,   28u,   52u,   60u,   84u,   92u,  116u,  124u,   22u,   30u,   54u,   62u,   86u,   94u,  118u,  126u,
      65u,   73u,   97u,  105u,    1u,    9u,   33u,   41u,   67u,   75u,   99u,  107u,    3u,   11u,   35u,   43u,   69u,   77u,  101u,  109u,    5u,   13u,   37u,   45u,   71u,   79u,  103u,  111u,    7u,   15u,   39u,   47u,
      81u,   89u,  113u,  121u,   17u,   25u,   49u,   57u,   83u,   91u,  115u,  123u,   19u,   27u,   51u,   59u,   85u,   93u,  117u,  125u,   21u,   29u,   53u,   61u,   87u,   95u,  119u,  127u,   23u,   31u,   55u,   63u,
     192u,  200u,  224u,  232u,  128u,  136u,  160u,  168u,  194u,  202u,  226u,  234u,  130u,  138u,  162u,  170u,  196u,  204u,  228u,  236u,  132u,  140u,  164u,  172u,  198u,  206u,  230u,  238u,  134u,  142u,  166u,  174u,
     208u,  216u,  240u,  248u,  144u,  152u,  176u,  184u,  210u,  218u,  242u,  250u,  146u,  154u,  178u,  186u,  212u,  220u,  244u,  252u,  148u,  156u,  180u,  188u,  214u,  222u,  246u,  254u,  150u,  158u,  182u,  190u,
     129u,  137u,  161u,  169u,  193u,  201u,  225u,  233u,  131u,  139u,  163u,  171u,  195u,  203u,  227u,  235u,  133u,  141u,  165u,  173u,  197u,  205u,  229u,  237u,  135u,  143u,  167u,  175u,  199u,  207u,  231u,  239u,
     145u,  153u,  177u,  185u,  209u,  217u,  241u,  249u,  147u,  155u,  179u,  187u,  211u,  219u,  243u,  251u,  149u,  157u,  181u,  189u,  213u,  221u,  245u,  253u,  151u,  159u,  183u,  191u,  215u,  223u,  247u,  255u,
     256u,  264u,  288u,  296u,  320u,  328u,  352u,  360u,  258u,  266u,  290u,  298u,  322u,  330u,  354u,  362u,  260u,  268u,  292u,  300u,  324u,  332u,  356u,  364u,  262u,  270u,  294u,  302u,  326u,  334u,  358u,  366u,
     272u,  280u,  304u,  312u,  336u,  344u,  368u,  376u,  274u,  282u,  306u,  314u,  338u,  346u,  370u,  378u,  276u,  284u,  308u,  316u,  340u,  348u,  372u,  380u,  278u,  286u,  310u,  318u,  342u,  350u,  374u,  382u,
     321u,  329u,  353u,  361u,  257u,  265u,  289u,  297u,  323u,  331u,  355u,  363u,  259u,  267u,  291u,  299u,  325u,  333u,  357u,  365u,  261u,  269u,  293u,  301u,  327u,  335u,  359u,  367u,  263u,  271u,  295u,  303u,
     337u,  345u,  369u,  377u,  273u,  281u,  305u,  313u,  339u,  347u,  371u,  379u,  275u,  283u,  307u,  315u,  341u,  349u,  373u,  381u,  277u,  285u,  309u,  317u,  343u,  351u,  375u,  383u,  279u,  287u,  311u,  319u,
     448u,  456u,  480u,  488u,  384u,  392u,  416u,  424u,  450u,  458u,  482u,  490u,  386u,  394u,  418u,  426u,  452u,  460u,  484u,  492u,  388u,  396u,  420u,  428u,  454u,  462u,  486u,  494u,  390u,  398u,  422u,  430u,
     464u,  472u,  496u,  504u,  400u,  408u,  432u,  440u,  466u,  474u,  498u,  506u,  402u,  410u,  434u,  442u,  468u,  476u,  500u,  508u,  404u,  412u,  436u,  444u,  470u,  478u,  502u,  510u,  406u,  414u,  438u,  446u,
     385u,  393u,  417u,  425u,  449u,  457u,  481u,  489u,  387u,  395u,  419u,  427u,  451u,  459u,  483u,  491u,  389u,  397u,  421u,  429u,  453u,  461u,  485u,  493u,  391u,  399u,  423u,  431u,  455u,  463u,  487u,  495u,
     401u,  409u,  433u,  441u,  465u,  473u,  497u,  505u,  403u,  411u,  435u,  443u,  467u,  475u,  499u,  507u,  405u,  413u,  437u,  445u,  469u,  477u,  501u,  509u,  407u,  415u,  439u,  447u,  471u,  479u,  503u,  511u
);

// NIBBLE address of texel (x,y) in a PSMT4 surface based at block `base`, stride `bw`.
// NOT a byte address -- PSMT4 packs two texels per byte. The caller must do
//     byte  = (addr >> 1u) & 0x3FFFFFu;      // == (addr*4/8) & (MEMORY_SIZE - sizeof(u8))
//     shift = (addr & 1u) * 4u;
// which is exactly what PixelStorageTraits<P4>::Read does with UnpackedBitWidth(P4)=4,
// BitOffset()=0 (ps2_gs_memory.h). Masking the NIBBLE address here instead would be wrong.
//
// Derived from PixelStorageTraits<P4>::Address, not the header reference:
//   peX=128 peY=128  PixelsPerPage=16384  PixelsPerBlock=512  colExt 32x16  blkExt 4x8
//   page = base/32 + (y/128)*((bw*64)/128) + (x/128)      <- (bw*64)/128 == bw>>1, NO clamp
uint addrP4(uint base, uint bw, uint x, uint y)
{
    uint page    = (base >> 5u) + (y >> 7u) * (bw >> 1u) + (x >> 7u);
    uint blockId = (base & 31u) + blockTable4[((y >> 4u) & 7u) * 4u + ((x >> 5u) & 3u)];
    uint pageOff = (blockId >> 5u) << 14u;
    uint local   = blockId & 31u;
    uint col     = columnTable4[(y & 15u) * 32u + (x & 31u)];
    // 12.2331: MASKED, like addrCT32 (&0xFFFFF, word) and addrP8 (&0x3FFFFF, byte). 12.2326 left
    // this unmasked and justified it with "masking the nibble address here would be wrong" -- which
    // is false. Only the specific constant 0x3FFFFF would be wrong. Masking the NIBBLE address with
    // 0x7FFFFF is algebraically identical to the caller doing (addr >> 1) & 0x3FFFFF, because
    // clearing nibble bit 23 clears byte bit 22, and both forms keep exactly bits 1..22.
    // It is also necessary: BP is 14 bits, so base=16383 is reachable guest state, and measured
    // over the sweep 13.5% of cases exceed a 4 MB buffer. Three sibling functions returning
    // word/byte/nibble in masked/masked/UNMASKED forms was a trap for the first caller.
    return ((page << 14u) + pageOff + local * 512u + col) & 0x7FFFFFu;
}
)GLSL";

// Phase 2 self-test: write a known pattern through the swizzle, then read it back through the
// same function. A bijection round-trips; a broken permutation does not.
const char *kRoundTripGlsl = R"GLSL(
#version 430
layout(local_size_x = 8, local_size_y = 8) in;
layout(std430, binding = 0) buffer Vram { uint word[]; };
layout(std430, binding = 1) buffer Hits { uint hit[]; };
uniform uint uBase;
uniform uint uBw;
uniform uint uWidth;
uniform uint uHeight;
uniform uint uMode;   // 0 = write pattern, 1 = verify + count address hits
)GLSL";

struct GlGsBackend final : IGpuGsBackend
{
    bool Initialise(void *existingContext, GpuGsCaps &outCaps) override
    {
        // raylib owns the context (Phase 0). Creating another would be wrong.
        (void)existingContext;
        m_haveContext = (rlGetVersion() == RL_OPENGL_43);
        outCaps.computeShaders = m_haveContext;
        outCaps.storageBuffers = m_haveContext;
        outCaps.int64InShader  = false;
        outCaps.maxWorkgroupX  = 1024u;
        if (!m_haveContext)
        {
            // 12.2180: this is the SILENT failure. Say so loudly rather than returning a
            // backend whose dispatches do nothing.
            std::fprintf(stderr,
                         "[glgs] REFUSING: rlGetVersion()=%d, need RL_OPENGL_43=%d. Under GL 3.3 "
                         "every rlgl compute/SSBO call is a no-op and this backend would render "
                         "nothing with no error.%c",
                         rlGetVersion(), (int)RL_OPENGL_43, 10);
            std::fflush(stderr);
            return false;
        }

        m_vram = rlLoadShaderBuffer(kVramBytes, nullptr, RL_DYNAMIC_COPY);
        if (m_vram == 0u)
        {
            std::fprintf(stderr, "[glgs] REFUSING: rlLoadShaderBuffer(4 MB) returned 0%c", 10);
            std::fflush(stderr);
            return false;
        }
        std::fprintf(stderr, "[glgs] initialised: GL 4.3 context, VRAM ssbo=%u (%u bytes)%c",
                     m_vram, kVramBytes, 10);
        std::fflush(stderr);
        return true;
    }

    void Shutdown() override
    {
        if (m_vram != 0u) { rlUnloadShaderBuffer(m_vram); m_vram = 0u; }
    }

    void UploadVram(const uint8_t *src, uint32_t byteOffset, uint32_t byteCount) override
    {
        if (m_vram == 0u || src == nullptr) return;
        rlUpdateShaderBuffer(m_vram, src, byteCount, byteOffset);
    }

    void ReadBackVram(uint8_t *dst, uint32_t byteOffset, uint32_t byteCount) override
    {
        if (m_vram == 0u || dst == nullptr) return;
        // 12.2394: THE BARRIER THIS METHOD DID NOT HAVE. Every other readback in this file
        // calls GsGlBarrier() first, and the comment above the first of them explains why:
        // glGetBufferSubData orders the command stream but does not flush incoherent
        // shader-storage writes. (12.2396: this comment used to cite seven line numbers, every
        // one of them stale by ~85 lines after later edits. Line numbers in comments rot; the
        // grep that finds them does not.) Harmless while SubmitBatch is a stub; a
        // stale-readback bug attributed to the shader the moment it is not.
        GsGlBarrier();
        rlReadShaderBuffer(m_vram, dst, byteCount, byteOffset);
    }

    void SubmitBatch(const GSPrimitiveBatch &batch) override
    {
        // Phase 3. Deliberately not stubbed silently: a batch that vanishes is exactly the
        // failure mode Phase 0 was built to prevent.
        (void)batch;
        ++m_droppedBatches;
        ++g_glSubmitBatchCalls;   // 12.2555
        if (m_droppedBatches == 1ull)
        {
            std::fprintf(stderr, "[glgs] SubmitBatch is not implemented yet (Phase 3). "
                                 "Batches are being DROPPED, not rendered.%c", 10);
            std::fflush(stderr);
        }
    }

    void Flush() override {}

    void Present(uint32_t displayFbp, uint32_t displayFbw, uint32_t width, uint32_t height,
                 bool fieldDouble) override
    {
        (void)displayFbp; (void)displayFbw; (void)width; (void)height; (void)fieldDouble;
    }

    unsigned int m_vram = 0u;
    bool m_haveContext = false;
    unsigned long long m_droppedBatches = 0ull;
};

} // namespace


// ===== PLAN 12.2397: SPRITE COVERAGE -- THE FIRST GLSL FOR THE FRONT HALF OF A DRAW =====
// Everything the GL backend has is the ROP TAIL: address swizzle, CLUT, bilinear, alpha/Z/DATE/
// blend/FBA/FBMSK/pack. The front half of a sprite draw -- rect coverage from two corners, the
// +0.5 texcoord interpolation, TEXA, TFX modulate with vertex colour, fog -- has no GLSL at all,
// and none of the existing pieces have ever been composed into one program.
//
// Start with the piece that has no dependencies and that SubmitBatch cannot dispatch without:
// the rectangle. This is deliberately the UNTEXTURED flat sprite, because the coverage rule is
// then the only thing that can be wrong.
//
// The rect is computed HOST-side, and that is not a shortcut -- a compute dispatch needs the
// extent before it can launch, so the host rect IS the port of the coverage rule and is the thing
// under test. The oracle is not a restatement of it: it is GSCpuBackend::DrawSprite itself, via
// TestDrawSpriteLive (12.2397), which is the same discipline 12.2358 used for the fragment stage
// after 12.2345 cost a session to an oracle that shared the shader's mistake.
struct GlSpriteRect
{
    bool draws = false;
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0;   // inclusive, already scissor-clipped
    int ux0 = 0, uy0 = 0;                 // UNCLIPPED origin -- texcoords interpolate from here
    int spanX = 1, spanY = 1;
};

// Transcribed from gs_cpu_backend.cpp:6841-6870. Traps preserved deliberately:
//  * static_cast<int> on a float that the FRONTEND already divided by 16 -- the 4 sub-pixel bits
//    are gone before the rasteriser sees them, so there is no 12.4 arithmetic to reproduce;
//  * OFX is truncated INDEPENDENTLY (ofx >> 4), so the port computes floor(X/16) - floor(OFX/16)
//    where hardware computes floor((X - OFX)/16). Those differ by one whenever OFX has a
//    fractional part. Reproduced, because the oracle is the CPU backend, not the hardware;
//  * span = x1 - x0 with a max(1, .) floor, so a degenerate sprite draws ONE column here and
//    nothing on hardware. Also reproduced, and also a divergence from the console.
static GlSpriteRect GlSpriteRectOf(const GSPrimitiveBatch &batch)
{
    GlSpriteRect r;
    const GSDrawState &state = batch.state;
    const GSContext &ctx = state.context;
    const GSVertex &v0 = batch.vertices[0];
    const GSVertex &v1 = batch.vertices[1];

    const int ofx = static_cast<int>(ctx.xyoffset.ofx) >> 4;
    const int ofy = static_cast<int>(ctx.xyoffset.ofy) >> 4;
    int x0 = static_cast<int>(v0.x) - ofx;
    int y0 = static_cast<int>(v0.y) - ofy;
    int x1 = static_cast<int>(v1.x) - ofx;
    int y1 = static_cast<int>(v1.y) - ofy;
    if (x0 > x1) { const int t = x0; x0 = x1; x1 = t; }
    if (y0 > y1) { const int t = y0; y0 = y1; y1 = t; }

    r.ux0 = x0;
    r.uy0 = y0;
    r.spanX = (x1 - x0) > 1 ? (x1 - x0) : 1;
    r.spanY = (y1 - y0) > 1 ? (y1 - y0) : 1;
    const int ux1 = x0 + r.spanX - 1;
    const int uy1 = y0 + r.spanY - 1;

    const int sx0 = static_cast<int>(ctx.scissor.x0), sx1 = static_cast<int>(ctx.scissor.x1);
    const int sy0 = static_cast<int>(ctx.scissor.y0), sy1 = static_cast<int>(ctx.scissor.y1);
    if (ux1 < sx0 || x0 > sx1 || uy1 < sy0 || y0 > sy1) return r;   // fully outside: draws nothing

    auto cl = [](int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); };
    r.x0 = cl(x0, sx0, sx1);  r.y0 = cl(y0, sy0, sy1);
    r.x1 = cl(ux1, sx0, sx1); r.y1 = cl(uy1, sy0, sy1);
    r.draws = true;
    return r;
}

bool GlGsSelfTestSprite()
{
    if (rlGetVersion() != RL_OPENGL_43) return false;

    const std::string src = std::string("#version 430") + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        "layout(std430, binding = 0) buffer Vram { uint word[]; };" + char(10) +
        kSwizzleGlsl + char(10) +
        "uniform int uX0; uniform int uY0; uniform int uX1; uniform int uY1;" + char(10) +
        "uniform int uFbI; uniform int uBwI; uniform int uColI; uniform int uFpsmI;" + char(10) +
        "void main() {" + char(10) +
        "  int x = uX0 + int(gl_GlobalInvocationID.x);" + char(10) +
        "  int y = uY0 + int(gl_GlobalInvocationID.y);" + char(10) +
        // the dispatch is rounded up to whole 8x8 groups, so the tail must reject itself
        "  if (x > uX1 || y > uY1) return;" + char(10) +
        "  uint a = addrCT32(uint(uFbI), uint(uBwI), uint(x), uint(y));" + char(10) +
        "  uint outv = uint(uColI);" + char(10) +
        // PSMCT24 is a read-modify-write: the destination's top byte survives
        // (ps2_gs_memory.h, `value = (old & 0xFF000000) | (value & 0x00FFFFFF)`).
        "  if (uFpsmI == 1) outv = (word[a] & 0xFF000000u) | (outv & 0x00FFFFFFu);" + char(10) +
        "  word[a] = outv;" + char(10) +
        "}" + char(10);

    // ===== PLAN 12.2398: THIS ARM NEEDS ITS OWN MUTANTS =====
    // The 24 modes in ApplyGlMutant target spellings from the FRAGMENT shader; none of them occur
    // in a nine-line sprite kernel, so every one would report "did not apply" and the arm would
    // have no negative control at all. A test that has never been seen to fail is not evidence --
    // recorded seven times in this file, most recently at 12.2396 where the control was a
    // tautology. So: mutations written against this kernel, selected by PS2X_SPRITEMUT.
    static const struct { const char *nm, *from, *to; } kSprMut[] = {
        { "one column too wide", "if (x > uX1 || y > uY1) return;",
                                 "if (x > uX1 + 1 || y > uY1) return;" },
        { "one row too tall",    "if (x > uX1 || y > uY1) return;",
                                 "if (x > uX1 || y > uY1 + 1) return;" },
        { "x/y transposed",      "addrCT32(uint(uFbI), uint(uBwI), uint(x), uint(y))",
                                 "addrCT32(uint(uFbI), uint(uBwI), uint(y), uint(x))" },
        { "origin off by one",   "int x = uX0 + int(gl_GlobalInvocationID.x);",
                                 "int x = uX0 + 1 + int(gl_GlobalInvocationID.x);" },
        { "colour perturbed",    "uint outv = uint(uColI);",
                                 "uint outv = uint(uColI) ^ 0x00010000u;" },
        { "CT24 preserve lost",  "if (uFpsmI == 1) outv = (word[a] & 0xFF000000u) | (outv & 0x00FFFFFFu);",
                                 "if (uFpsmI == 2) outv = (word[a] & 0xFF000000u) | (outv & 0x00FFFFFFu);" },
        // 12.2398: PERTURB uBwI, do not DELETE it. Writing `10u` here removed the only
        // reference, the driver eliminated the uniform, and the arm reported
        // "uniform uBwI missing -- VACUOUS". That is the self-deleting mutant this session has
        // now built three times (12.2361, 12.2366, here); the VACUOUS guard caught it, which is
        // the only reason it is a note and not a false PASS.
        { "fbw off by one",      "addrCT32(uint(uFbI), uint(uBwI), uint(x), uint(y))",
                                 "addrCT32(uint(uFbI), uint(uBwI) + 1u, uint(x), uint(y))" },
    };
    const int sprMut = []() -> int {
        const char *e = std::getenv("PS2X_SPRITEMUT");
        if (e == nullptr || e[0] == 0 || e[0] == '0') return 0;
        return std::atoi(e);
    }();
    std::string mutSrc = src;
    if (sprMut != 0)
    {
        const int n = (int)(sizeof(kSprMut) / sizeof(kSprMut[0]));
        if (sprMut < 1 || sprMut > n)
        {
            std::fprintf(stderr,
                "[glgs] sprite INVALID: PS2X_SPRITEMUT=%d is not in 1..%d%c", sprMut, n, 10);
            std::fflush(stderr);
            return false;
        }
        const auto &m = kSprMut[sprMut - 1];
        if (mutSrc.find(m.from) == std::string::npos)
        {
            std::fprintf(stderr,
                "[glgs] sprite INVALID: mutant %d (%s) did not apply -- NO INFORMATION%c",
                sprMut, m.nm, 10);
            std::fflush(stderr);
            return false;
        }
        mutSrc.replace(mutSrc.find(m.from), std::strlen(m.from), m.to);
        std::fprintf(stderr,
            // 12.2398: "at least one", not "every". A mutation is only observable by the arms
            // whose geometry can see it -- the CT24 preserve is invisible to the 14 CT32 arms,
            // and a one-column overrun is invisible unless the 8-aligned dispatch tail reaches
            // that column. Demanding that every arm fail would make a correct mutant look broken
            // and invite "fixing" the arms until it did.
            "[glgs] sprite MUTANT %d ACTIVE: %s -- at least one non-silent arm MUST fail%c",
            sprMut, m.nm, 10);
    }

    const unsigned int prog =
        rlLoadComputeShaderProgram(rlCompileShader(mutSrc.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glgs] sprite FAILED: shader would not compile/link%c", 10);
        std::fflush(stderr);
        return false;
    }

    // ---- the arms. Each is a rectangle placed against the scissor in a different way. ----
    // 12.2398: `silent` is the arm's INTENT, declared here, not inferred from the rect the code
    // under test computed. 12.2397 derived it as `!rect.draws` and the xyoffset arm promptly
    // passed with both sides writing nothing: its offset pushed the rect off-screen, the inertness
    // gate saw "this arm was meant to be silent" -- from the very computation being tested -- and
    // waved it through. A gate whose expectation comes from the thing it is gating is not a gate.
    struct Arm { const char *nm; float x0, y0, x1, y1; int sx0, sy0, sx1, sy1; int ofx, ofy;
                 uint32_t fbw, fpsm; bool silent; };
    static const Arm kArms[] = {
        { "inside",        40, 20, 72, 44,   0, 0, 639, 447,   0,   0, 10, 0, false },
        { "clip-left",    -16, 20, 40, 44,   8, 8, 639, 447,   0,   0, 10, 0, false },
        { "clip-right",   600, 20, 700, 44,  0, 0, 639, 447,   0,   0, 10, 0, false },
        { "clip-top",      40, -9, 72, 20,   0, 4, 639, 447,   0,   0, 10, 0, false },
        { "clip-bottom",   40, 430, 72, 470, 0, 0, 639, 447,   0,   0, 10, 0, false },
        { "outside",      700, 500, 720, 520, 0, 0, 639, 447,  0,   0, 10, 0, true  },
        { "reversed",      72, 44, 40, 20,   0, 0, 639, 447,   0,   0, 10, 0, false },
        { "degenerate-x",  40, 20, 40, 44,   0, 0, 639, 447,   0,   0, 10, 0, false },
        { "degenerate-y",  40, 20, 72, 20,   0, 0, 639, 447,   0,   0, 10, 0, false },
        // 12.2398: ofx/ofy = 256 -> 16 px. 12.2397 used 2048 (128 px), which put the whole rect
        // at negative y and made the arm a second copy of "outside".
        { "xyoffset",     140, 60, 172, 84, 0, 0, 639, 447, 256, 256, 10, 0, false },
        // 12.2404: this was ofx=264, and 264 >> 4 == 256 >> 4 == 16 -- a byte-identical duplicate
        // of the arm above it, passing and failing together under all 7 mutants. It was added to
        // exercise a FRACTIONAL OFX, which a CPU-oracle differential cannot see at all: both sides
        // truncate identically, so the divergence from hardware that 12.2397 recorded is invisible
        // here by construction. 272 at least gives a distinct ofx.
        { "xyoffset-odd", 140, 60, 172, 84, 0, 0, 639, 447, 272, 272, 10, 0, false },
        { "odd-fbw",       40, 20, 72, 44,   0, 0, 639, 447,   0,   0,  7, 0, false },
        { "ct24",          40, 20, 72, 44,   0, 0, 639, 447,   0,   0, 10, 1, false },
        { "tight-scissor", 40, 20, 72, 44,  48, 24,  55,  31,  0,   0, 10, 0, false },
        { "one-pixel",     40, 20, 41, 21,   0, 0, 639, 447,   0,   0, 10, 0, false },
    };

    unsigned int passed = 0u, ran = 0u, inert = 0u;
    for (const Arm &arm : kArms)
    {
        GSPrimitiveBatch batch{};
        batch.vertexCount = 2u;
        batch.state.prim.type = GS_PRIM_SPRITE;
        batch.state.prim.tme = false;      // untextured: coverage is the only variable
        batch.state.prim.abe = false;
        batch.state.prim.fge = false;
        batch.state.context.frame.fbp = 0u;
        batch.state.context.frame.fbw = arm.fbw;
        batch.state.context.frame.psm = static_cast<uint8_t>(arm.fpsm);
        batch.state.context.frame.fbmsk = 0u;
        batch.state.context.scissor.x0 = static_cast<uint16_t>(arm.sx0);
        batch.state.context.scissor.x1 = static_cast<uint16_t>(arm.sx1);
        batch.state.context.scissor.y0 = static_cast<uint16_t>(arm.sy0);
        batch.state.context.scissor.y1 = static_cast<uint16_t>(arm.sy1);
        batch.state.context.xyoffset.ofx = static_cast<uint16_t>(arm.ofx);
        batch.state.context.xyoffset.ofy = static_cast<uint16_t>(arm.ofy);
        // ===== PLAN 12.2403: THE Z BUFFER MUST NOT ALIAS THE FRAMEBUFFER =====
        // zbp was 0x400 pages. WritePixel computes zbp << 5 = 32768 BLOCKS = 8 MB, which wraps in
        // a 4 MB VRAM to exactly 0 -- the framebuffer base. The depth buffer and the colour
        // buffer were therefore the same memory.
        //
        // That is not a race. It is a deterministic semantic difference, and it is worth stating
        // precisely because it is the first place the GPU port CANNOT match the CPU by being
        // correct: the CPU rasterises pixel by pixel, so pixel N's depth READ can observe pixel
        // N-1's colour WRITE. A compute dispatch has no ordering between invocations and reads
        // the pre-dispatch state. With the buffers overlapping, the two are different algorithms,
        // not two implementations of one.
        //
        // 160 pages = 5120 blocks = 1,310,720 bytes, clear of a 640x448 CT32 framebuffer
        // (1,146,880 bytes), and the Z16/Z24 surfaces fit below 4 MB from there.
        //
        // Recorded as a constraint on SubmitBatch, not just on this test: a live draw whose ZBP
        // overlaps its FBP cannot be replayed as a single parallel dispatch and must be detected
        // and refused rather than rendered wrongly.
        batch.state.context.zbuf.zbp = 160u;
        batch.state.context.zbuf.psm = 49u;
        batch.state.context.zbuf.zmask = true;    // no depth write: this arm is about coverage
        batch.state.context.test = 0u;            // ATE=0, ZTE=0 (which the CPU reads as ALWAYS)
        batch.state.context.alpha = 0u;
        batch.state.context.fba = 0u;
        batch.vertices[0].x = arm.x0;  batch.vertices[0].y = arm.y0;
        batch.vertices[1].x = arm.x1;  batch.vertices[1].y = arm.y1;
        batch.vertices[1].r = 0x21u; batch.vertices[1].g = 0x43u;
        batch.vertices[1].b = 0x65u; batch.vertices[1].a = 0x87u;
        // 12.2397: the sprite is FLAT SHADED FROM VERTEX 1 (gs_cpu_backend.cpp:6876
        // `uint8_t r = v1.r, ...`). Seed vertex 0 with a DIFFERENT colour so that reading the
        // wrong corner is a failure rather than a silent tie -- the trap that made 12.2364's
        // DATE arm pass while rejecting every pixel.
        batch.vertices[0].r = 0xFEu; batch.vertices[0].g = 0xDCu;
        batch.vertices[0].b = 0xBAu; batch.vertices[0].a = 0x98u;

        // seeded VRAM: address-dependent, so a write landing at the wrong address is visible
        std::vector<uint8_t> seeded;
        if (!GlSeedVram(seeded)) { rlUnloadShaderProgram(prog); return false; }

        std::vector<uint8_t> want(seeded);
        GSCpuBackend::TestDrawSpriteLive(want.data(), kVramBytes, batch);

        const GlSpriteRect rect = GlSpriteRectOf(batch);
        std::vector<uint8_t> got(seeded);
        const unsigned int vbuf = rlLoadShaderBuffer(kVramBytes, (void *)seeded.data(),
                                                     RL_DYNAMIC_COPY);
        if (vbuf == 0u) { rlUnloadShaderProgram(prog); return false; }

        if (rect.draws)
        {
            const uint32_t col = (uint32_t)batch.vertices[1].r
                               | ((uint32_t)batch.vertices[1].g << 8)
                               | ((uint32_t)batch.vertices[1].b << 16)
                               | ((uint32_t)batch.vertices[1].a << 24);
            const uint32_t fbBase = batch.state.context.frame.fbp << 5;
            const uint32_t fbw = batch.state.context.frame.fbw != 0u
                               ? batch.state.context.frame.fbw : 1u;
            struct U { const char *nm; const int32_t *v; };
            const int32_t ux0 = rect.x0, uy0 = rect.y0, ux1 = rect.x1, uy1 = rect.y1;
            const int32_t fb = (int32_t)fbBase, bw = (int32_t)fbw;
            const int32_t ci = (int32_t)col, fp = (int32_t)arm.fpsm;
            const U us[] = { { "uX0", &ux0 }, { "uY0", &uy0 }, { "uX1", &ux1 }, { "uY1", &uy1 },
                             { "uFbI", &fb }, { "uBwI", &bw }, { "uColI", &ci },
                             { "uFpsmI", &fp } };
            rlEnableShader(prog);
            bool ok = true;
            for (const U &u : us)
            {
                const int loc = rlGetLocationUniform(prog, u.nm);
                if (loc < 0)
                {
                    std::fprintf(stderr,
                        "[glgs] sprite FATAL: uniform %s missing -- VACUOUS%c", u.nm, 10);
                    ok = false;
                    break;
                }
                rlSetUniform(loc, (void *)u.v, RL_SHADER_UNIFORM_INT, 1);
            }
            if (!ok)
            {
                rlDisableShader(); rlUnloadShaderBuffer(vbuf); rlUnloadShaderProgram(prog);
                std::fflush(stderr);
                return false;
            }
            rlBindShaderBuffer(vbuf, 0);
            rlComputeShaderDispatch((uint32_t)(rect.x1 - rect.x0 + 8) / 8u,
                                    (uint32_t)(rect.y1 - rect.y0 + 8) / 8u, 1u);
            rlDisableShader();
            GsGlBarrier();
        }
        rlReadShaderBuffer(vbuf, got.data(), kVramBytes, 0);
        rlUnloadShaderBuffer(vbuf);

        // ---- the INERTNESS gate, before the comparison ----
        // An arm whose oracle wrote nothing compares seed against seed and passes with the whole
        // shader deleted. "outside" is the one arm where writing nothing IS the assertion, so it
        // is the only one allowed to be silent -- and for it, a GL result that DID write is the
        // failure.
        uint64_t oracleWrote = 0ull;
        for (uint32_t i = 0u; i < kVramBytes; ++i) if (want[i] != seeded[i]) ++oracleWrote;
        if (oracleWrote != 0ull && arm.silent)
        {
            std::fprintf(stderr,
                "[glgs] sprite arm %-14s FAIL declared silent but the oracle wrote %llu bytes --"
                " the reject rule is wrong on the CPU side, not the GPU side%c",
                arm.nm, (unsigned long long)oracleWrote, 10);
            ++ran;
            continue;
        }
        if (oracleWrote == 0ull && !arm.silent)
        {
            std::fprintf(stderr,
                "[glgs] sprite arm INERT: %-14s the CPU oracle wrote 0 bytes though the arm is"
                " declared non-silent -- it would pass with the shader deleted%c", arm.nm, 10);
            ++inert;
            continue;
        }

        uint64_t bad = 0ull; uint32_t firstAt = 0xFFFFFFFFu;
        for (uint32_t i = 0u; i < kVramBytes; ++i)
            if (got[i] != want[i]) { if (firstAt == 0xFFFFFFFFu) firstAt = i; ++bad; }

        ++ran;
        if (bad == 0ull)
        {
            ++passed;
            std::fprintf(stderr,
                "[glgs] sprite arm %-14s OK   rect=[%d,%d]..[%d,%d] span=%dx%d"
                "  oracle wrote %llu B%c",
                arm.nm, rect.x0, rect.y0, rect.x1, rect.y1, rect.spanX, rect.spanY,
                (unsigned long long)oracleWrote, 10);
        }
        else
        {
            std::fprintf(stderr,
                "[glgs] sprite arm %-14s FAIL %llu bytes differ, first at VRAM 0x%06X"
                "  (rect=[%d,%d]..[%d,%d], oracle wrote %llu B)%c",
                arm.nm, (unsigned long long)bad, firstAt,
                rect.x0, rect.y0, rect.x1, rect.y1, (unsigned long long)oracleWrote, 10);
        }
    }

    rlUnloadShaderProgram(prog);
    const bool allOk = (ran > 0u) && (passed == ran) && (inert == 0u);
    std::fprintf(stderr,
        "[glgs] sprite coverage: %u/%u arms match the live DrawSprite%s%s%c",
        passed, ran, inert ? "  ** SOME ARMS WERE INERT **" : "",
        (sprMut != 0 && ran > 0u && passed == ran)
            ? "  ** MUTANT ACTIVE AND NO ARM FAILED -- THE TEST IS BLIND **" : "", 10);
    std::fflush(stderr);
    return allOk;
}
// ===== PLAN 12.2471: THE ROP TAIL, SHARED BY BOTH KERNELS =====
// The sprite kernel carries a validated ROP -- fog, alpha test with all eight ATST and all four
// AFAIL modes, DATE, the Z test and clamp, blend, FBA, FBMSK, RGB_ONLY, the CT24 read-modify-write,
// the colour store and the atomic 16-bit depth store. The triangle kernel needs exactly that and
// nothing about it is primitive-specific.
//
// Copying it would create a second spelling of one rule, which is the mistake this file has spent
// two hundred sections not making: two copies drift, and the drift shows up as a rendering
// difference between sprites and triangles that neither suite can attribute. So it moves into a
// shared string, and each kernel supplies the inputs by NAME -- `orr/ogg/obb/oaa` for the post-TFX
// colour, `zc` for the clamped depth, `x`/`y`, and the uAlphaI/uBlendI/... defines pointing at
// whatever arg slots that kernel happens to use.
//
// The sprite suite's 62 arms and 17 mutants are the regression test for the move: if the extraction
// changed a character of behaviour, they say so immediately.
static const std::string kRopGlsl = std::string() +
        "  int fr = orr, fg = ogg, fb2 = obb;" + char(10) +
        // FOG (:4193): TWO independent >>8 shifts summed, and 256 - fog, not 255 - fog.
        // Truncating, no rounding. RGB ONLY -- alpha is not fogged.
        "  if ((uFogI & 1) == 1) {" + char(10) +
        "    int fv = (uFogI >> 1) & 255;" + char(10) +
        "    int cr = int(uint(uFogColI) & 255u), cg = int((uint(uFogColI) >> 8u) & 255u);" +
        char(10) +
        "    int cb = int((uint(uFogColI) >> 16u) & 255u);" + char(10) +
        "    fr = ((fv * fr) >> 8) + (((256 - fv) * cr) >> 8);" + char(10) +
        "    fg = ((fv * fg) >> 8) + (((256 - fv) * cg) >> 8);" + char(10) +
        "    fb2 = ((fv * fb2) >> 8) + (((256 - fv) * cb) >> 8);" + char(10) +
        "  }" + char(10) +
        "  uint sa = uint(oaa);" + char(10) +
        // ALPHA TEST (:289-318). All eight ATST values, not the three the census measured -- an
        // arm set built only from measured rows is how 12.2369's Z16 comparison stayed broken.
        "  uint ate = uint(uAlphaI) & 1u;" + char(10) +
        "  uint atst = (uint(uAlphaI) >> 1u) & 7u;" + char(10) +
        "  uint aref = (uint(uAlphaI) >> 4u) & 255u;" + char(10) +
        "  uint afail = (uint(uAlphaI) >> 12u) & 3u;" + char(10) +
        "  bool apass = true;" + char(10) +
        "  if (ate == 1u) {" + char(10) +
        "    if (atst == 0u) apass = false;" + char(10) +
        "    else if (atst == 1u) apass = true;" + char(10) +
        "    else if (atst == 2u) apass = (sa < aref);" + char(10) +
        "    else if (atst == 3u) apass = (sa <= aref);" + char(10) +
        "    else if (atst == 4u) apass = (sa == aref);" + char(10) +
        "    else if (atst == 5u) apass = (sa >= aref);" + char(10) +
        "    else if (atst == 6u) apass = (sa > aref);" + char(10) +
        "    else apass = (sa != aref);" + char(10) +
        "  }" + char(10) +
        // AFAIL (:320-372): KEEP(0) writes nothing; FB_ONLY(1) writes colour but not depth;
        // ZB_ONLY(2) writes depth only; RGB_ONLY(3) writes colour but PRESERVES destination
        // alpha, and degrades to FB_ONLY on any destination that is not CT32.
        "  bool wRgb = true, wAlpha = true, wDepth = true;" + char(10) +
        "  if (!apass) {" + char(10) +
        "    if (afail == 0u) { wRgb = false; wAlpha = false; wDepth = false; }" + char(10) +
        "    else if (afail == 1u) { wDepth = false; }" + char(10) +
        "    else if (afail == 2u) { wRgb = false; wAlpha = false; }" + char(10) +
        "    else if (uFpsmI == 0) { wAlpha = false; wDepth = false; }" + char(10) +
        "    else { wDepth = false; }" + char(10) +
        "  }" + char(10) +
        "  uint fa = addrCT32(uint(uFbI), uint(uBwI), uint(x), uint(y));" + char(10) +
        "  uint dst = word[fa];" + char(10) +
        // ===== PLAN 12.2411: 0x80, NOT 0xFF =====
        // gs_cpu_backend.cpp:4422-4425, with its own comment: "The GS supplies 0x80 as destination
        // alpha for RGB24 blending." The shader said 0xFF -- and the comment that said so cited
        // the exact line range containing the 0x80. Reading a line number is not reading the line.
        //
        // No arm could see it: Ad reaches the output only through cAlpha when C=Ad, and the two
        // CT24 arms had abe=0 and C=As respectively. The one combination that escapes -- CT24
        // destination x C=Ad -- was exactly the one missing.
        "  if (uFpsmI == 1) dst = (dst & 0x00FFFFFFu) | 0x80000000u;" + char(10) +
        // DATE (:4429): tests the DESTINATION alpha MSB against DATM; CT24 always passes.
        "  bool dpass = true;" + char(10) +
        "  if ((uDateI & 1) == 1 && uFpsmI == 0)" + char(10) +
        "    dpass = (((dst >> 31u) & 1u) == uint((uDateI >> 1) & 1));" + char(10) +
        // Z (:4440-4530). The compare uses the CLAMPED z: negative -> 0, then masked (NOT
        // saturated) to the zpsm width. ZTE=0 reads as ALWAYS, not NEVER.
        "  uint za = (uZpsmI == 50) ? addrZ16(uint(uZbI), uint(uBwI), uint(x), uint(y))" + char(10) +
        "                           : addrZ24(uint(uZbI), uint(uBwI), uint(x), uint(y));" + char(10) +
        "  uint zsh = (uZpsmI == 50) ? ((za & 1u) * 16u) : 0u;" + char(10) +
        "  uint zwi = (uZpsmI == 50) ? (za >> 1u) : za;" + char(10) +
        "  uint zmaskBits = (uZpsmI == 50) ? 0xFFFFu : 0x00FFFFFFu;" + char(10) +
        "  uint storedZ = (word[zwi] >> zsh) & zmaskBits;" + char(10) +
        // 12.2411: the CLAMP, described in the comment above and absent from the code.
        // gs_cpu_backend.cpp:4440 is `zClamped = (z < 0) ? 0u : (uint32_t)z;` and only THEN
        // `&= zLimit`. Masking alone turns z = -1 into 0x00FFFFFF -- the FARTHEST depth, where the
        // CPU sees the nearest. v1.z is a double cast to u32 by DrawSprite, so this is reachable.
        // 12.2604: the SPRITE path is flat-shaded in depth, so this block derives zc from a single
        // uZvalI. A TRIANGLE interpolates depth per pixel, and a straight merge would hand every
        // pixel of every triangle the same depth -- a wrong picture that still passes any arm whose
        // triangle happens to be planar in z. Guarded so a caller that has already computed zc
        // says so; with the macro undefined the emitted text is byte-identical to before, which is
        // what keeps the 34 sprite arms a valid regression test of this change.
        // 12.2606 CORRECTS 12.2604's guard. That version had the caller declare `zc` itself, which
        // cannot work: masking it needs `zmaskBits`, and this block declares zmaskBits (and za,
        // zsh, zwi, storedZ, outv) -- so a caller computing zc first would either redeclare them or
        // use them before they exist. The caller now supplies the UNMASKED depth in
        // `zrawProvided` and this block does the masking, so every one of those names stays
        // declared exactly once, here.
        "#ifdef ROP_ZC_PROVIDED" + char(10) +
        "  uint zc = zrawProvided & zmaskBits;" + char(10) +
        "#else" + char(10) +
        "  uint zc = (uZvalI < 0) ? 0u : (uint(uZvalI) & zmaskBits);" + char(10) +
        "#endif" + char(10) +
        // 12.2472: the ZTE fold belongs HERE. gs_cpu_backend.cpp:4349 reads ZTE=0 as ALWAYS, not
        // as NEVER, and the harness was forcing ZTE=1 on every arm with a comment citing the trap
        // -- so the trap was avoided in the TEST and left live in the KERNEL. A ZTE=0/ZTST=NEVER
        // batch would draw everything on the CPU and nothing on the GPU.
        "  int zt = (uZteI == 0) ? 1 : uZtstI;" + char(10) +
        "  bool zpass = true;" + char(10) +
        "  if (zt == 0) zpass = false;" + char(10) +
        "  else if (zt == 2) zpass = (zc >= storedZ);" + char(10) +
        "  else if (zt == 3) zpass = (zc > storedZ);" + char(10) +
        "  bool writeFb = dpass && zpass && (wRgb || wAlpha);" + char(10) +
        "  bool writeZ = dpass && zpass && wDepth && (uZmskI == 0);" + char(10) +
        // BLEND (:4611-4775). >>7 not >>8, on SIGNED ints -- (A-B) can be negative and the shift
        // must be arithmetic. cAlpha uses the PRE-FBA fragment alpha. Alpha is NOT blended.
        // 12.2405: MASK, do not clamp. The CPU has already clamped at the modulate and truncated
        // through uint8_t at the fog; a second clamp here is not the CPU's behaviour and it made
        // the "modulate unclamped" mutant equivalent -- 48/48 under a mutation that should have
        // been visible on the saturating arm.
        "  uint outv = (uint(fr) & 255u) | ((uint(fg) & 255u) << 8u)" + char(10) +
        "            | ((uint(fb2) & 255u) << 16u) | (sa << 24u);" + char(10) +
        "  if ((uBlendI & 1) == 1) {" + char(10) +
        "    uint bA = uint(uBlendI >> 1) & 3u, bB = uint(uBlendI >> 3) & 3u;" + char(10) +
        "    uint bC = uint(uBlendI >> 5) & 3u, bD = uint(uBlendI >> 7) & 3u;" + char(10) +
        "    int bFix = (uBlendI >> 9) & 255;" + char(10) +
        "    int rs = int(uint(fr) & 255u), gs = int(uint(fg) & 255u);" + char(10) +
        "    int bs = int(uint(fb2) & 255u);" + char(10) +
        "    int rd = int(dst & 255u), gd = int((dst >> 8u) & 255u), bd = int((dst >> 16u) & 255u);" +
        char(10) +
        "    int da = int((dst >> 24u) & 255u);" + char(10) +
        "    int cA = (bC == 0u) ? int(sa) : ((bC == 1u) ? da : bFix);" + char(10) +
        "    int rr = clamp(((pickC(bA, rs, rd) - pickC(bB, rs, rd)) * cA >> 7)" + char(10) +
        "                   + pickC(bD, rs, rd), 0, 255);" + char(10) +
        "    int gg2 = clamp(((pickC(bA, gs, gd) - pickC(bB, gs, gd)) * cA >> 7)" + char(10) +
        "                   + pickC(bD, gs, gd), 0, 255);" + char(10) +
        "    int bb2 = clamp(((pickC(bA, bs, bd) - pickC(bB, bs, bd)) * cA >> 7)" + char(10) +
        "                   + pickC(bD, bs, bd), 0, 255);" + char(10) +
        "    outv = uint(rr) | (uint(gg2) << 8u) | (uint(bb2) << 16u) | (sa << 24u);" + char(10) +
        "  }" + char(10) +
        // FBA (:4845): after blending, before pack. Sets alpha bit 7 on the WRITTEN alpha only --
        // not the blend coefficient, not the alpha test. Suppressed for a CT24 destination.
        "  if (uFbaI == 1 && wAlpha && uFpsmI != 1) outv = outv | 0x80000000u;" + char(10) +
        // FBMSK (:4859): a SET bit is preserved FROM THE DESTINATION. Per-bit on the packed
        // RGBA8888 value, before any 16-bit conversion.
        "  uint fbm = uint(uFbmskI);" + char(10) +
        "  if (fbm != 0u) outv = (outv & ~fbm) | (dst & fbm);" + char(10) +
        // RGB_ONLY keeps the destination alpha (:4864).
        "  if (wRgb && !wAlpha) outv = (outv & 0x00FFFFFFu) | (dst & 0xFF000000u);" + char(10) +
        // CT24 is a read-modify-write: the destination top byte survives.
        "  if (uFpsmI == 1) outv = (word[fa] & 0xFF000000u) | (outv & 0x00FFFFFFu);" + char(10) +
        "  if (writeFb) word[fa] = outv;" + char(10) +
        // depth LAST, after the colour write (:5516)
        // ===== PLAN 12.2455: A 16-BIT DEPTH WRITE IS A RACE WITHOUT ATOMICS =====
        // In PSMZ16 two pixels share one 32-bit word. A read-modify-write per invocation means
        // the two neighbours read the same `zold`, each merges its own half, and whichever stores
        // last discards the other's. The CPU is serial and never loses one.
        //
        // Measured before the fix: 384 bytes wrong every run -- a constant 25% of the 768 depth
        // values -- while WHICH halves lost varied between runs (96/96/96/96 twice,
        // 128/128/64/64 once). A constant magnitude with a varying distribution is a race, and it
        // was invisible under the synthetic seed because random stored depths made GEQUAL reject
        // three quarters of the pixels before they ever reached the store (12.2454).
        //
        // atomicAnd then atomicOr: each is an atomic read-modify-write of the WHOLE word, so a
        // neighbour updating the other half is never lost. The pair is not itself atomic, but it
        // does not need to be -- the two halves are disjoint bit ranges and each operation
        // preserves everything outside its own mask.
        //
        // 12.2457: WHY THE NON-ATOMIC PAIR IS SUFFICIENT, stated because it is the obvious
        // objection. atomicAnd clears only OUR half (`~(0xFFFF << zsh)` leaves every bit outside
        // it set), and atomicOr sets only OUR half. Neither touches the neighbour's bits at any
        // point, so a concurrent invocation reading `(word[zwi] >> zsh_other) & 0xFFFF` for its
        // own depth test always sees its own half intact -- there is no window in which the word
        // is "half cleared" from the neighbour's point of view. And no two invocations cover the
        // same pixel, so nothing else writes OUR half. The pair therefore does not need to be
        // atomic as a unit; each operation is atomic over exactly the bits it owns.
        //
        // The 32-bit path keeps the plain store: one invocation owns the whole word, so there is
        // no sharing to race on. CT24's read-modify-write of the colour word has the same shape as
        // Z16 and is NOT fixed here -- recorded, because two pixels never share a CT24 word.
        "  if (writeZ) {" + char(10) +
        "    if (uZpsmI == 50) {" + char(10) +
        "      atomicAnd(word[zwi], ~(0xFFFFu << zsh));" + char(10) +
        "      atomicOr(word[zwi], (zc & 0xFFFFu) << zsh);" + char(10) +
        "    } else {" + char(10) +
        "      uint zold = word[zwi];" + char(10) +
        "      word[zwi] = (zold & 0xFF000000u) | zc;" + char(10) +
        "    }" + char(10) +
        "  }" + char(10);




// ===== PLAN 12.2408: ONE KERNEL, TWO CALLERS =====
// The self-test and SubmitBatch must run THE SAME TEXT. If the dispatch path carried its own copy,
// the 49 arms would be certifying a shader the game never executes -- which is the same class of
// mistake as an oracle that restates the rule it is checking (12.2345), one level up.
// ===== PLAN 12.2546: THE SAMPLER, SHARED RATHER THAN COPIED =====
// 12.2408 made the ROP one text with two callers so the arms would certify the shader the game
// runs. The sampler was left inline in GlSpriteKernelSrc, which means a triangle kernel could only
// have a COPY -- and two copies of one rule drift, with the drift showing up as a rendering
// difference between sprites and triangles that neither suite can attribute. That is exactly the
// argument 12.2471 made for kRopGlsl, and it applies here unchanged.
//
// Everything below is primitive-agnostic: wrapU/wrapV, the CSM1 CLUT lookup, the four-format texel
// tap (CT32 / T8 / T4 / T8H) and the bilinear channel lerp depend only on the texture registers,
// never on sprite geometry. The caller supplies uWrapUI/uThI/uTwI/uPsmI/uTbpI/uTbwI/uCbpI by name,
// exactly as kRopGlsl takes orr/ogg/obb/oaa.
//
// The text is byte-identical to what shipped inline, and the 62-arm TEXTURED suite plus the 15
// coverage arms and BINDING-2 are the regression test for the move -- as the sprite suite was for
// 12.2471.
static const std::string kSamplerGlsl = std::string() +
        // ---- wrapTextureCoordinate (gs_cpu_backend.cpp:268-286), REPEAT and CLAMP.
        // REPEAT is a bitwise AND on the UNSIGNED reinterpretation of a possibly-negative int --
        // bilinear produces u0 = -1 at the left edge, and int(uint(-1) & (sz-1)) = sz-1 is the
        // wrap the CPU performs. Writing it as a signed modulo would be wrong there and nowhere
        // else, which is exactly the kind of edge a whole-VRAM diff catches and a spot check does
        // not.
        "int wrapU(int c) {" + char(10) +
        "  if (uWrapUI == 0) return int(uint(c) & uint(uTwI - 1));" + char(10) +
        "  return clamp(c, 0, uTwI - 1);" + char(10) +
        "}" + char(10) +
        "int wrapV(int c) {" + char(10) +
        "  if (uWrapVI == 0) return int(uint(c) & uint(uThI - 1));" + char(10) +
        "  return clamp(c, 0, uThI - 1);" + char(10) +
        "}" + char(10) +
        // ===== PLAN 12.2401: INDEXED TEXTURES IN THE SPRITE KERNEL =====
        // T8 (34.4% of live texels), T4 (12.5%) and T8H (0.6%) are ~47% together -- the majority
        // of what remains once CT32's 52.3% is accounted for. The address GLSL (kSwizzleP8Glsl,
        // kSwizzleP4Glsl) and the CSM1 index swizzle are already validated by GlGsSelfTestIndexed
        // and GlGsSelfTestBilinear; this COMPOSES them rather than re-deriving them, which is the
        // whole reason they were written as reusable strings.
        //
        // The CSM1 bit-3/4 swap is applied for EVERY index, INCLUDING CSA=0. "csa=0 makes the
        // swizzle the identity" is false -- clutBase and the swizzle are independent, and omitting
        // the swap was a real bug the CLUT arms caught once already.
        "uint clutOf(uint ix) {" + char(10) +
        "  uint si = (ix & ~0x18u) | ((ix & 0x08u) << 1u) | ((ix & 0x10u) >> 1u);" + char(10) +
        "  return texWord[addrCT32(uint(uCbpI), 1u, si & 15u, si >> 4u)];" + char(10) +
        "}" + char(10) +
        "uint tap(int cx, int cy) {" + char(10) +
        "  uint wx = uint(wrapU(cx)), wy = uint(wrapV(cy));" + char(10) +
        "  if (uPsmI == 19) {" + char(10) +
        "    uint a = addrP8(uint(uTbpI), uint(uTbwI), wx, wy);" + char(10) +
        "    return clutOf((texWord[a >> 2u] >> ((a & 3u) * 8u)) & 0xFFu);" + char(10) +
        "  }" + char(10) +
        "  if (uPsmI == 20) {" + char(10) +
        "    uint a = addrP4(uint(uTbpI), uint(uTbwI), wx, wy);" + char(10) +
        "    uint b = (a >> 1u) & 0x3FFFFFu;" + char(10) +
        "    return clutOf((texWord[b >> 2u] >> (((b & 3u) * 8u) + ((a & 1u) * 4u))) & 0x0Fu);" +
        char(10) +
        "  }" + char(10) +
        "  if (uPsmI == 27) {" + char(10) +
        "    uint a = addrCT32(uint(uTbpI), uint(uTbwI), wx, wy);" + char(10) +
        "    return clutOf((texWord[a] >> 24u) & 0xFFu);" + char(10) +
        "  }" + char(10) +
        // 12.3268: PSMT4HL (36) and PSMT4HH (44). Identical addressing to PSMT8H -- one CT32
        // word per texel -- differing only in which nibble of the top byte holds the index.
        // CSA selects the 16-entry CLUT block, which is why these carry csa != 0 (12.3266).
        "  if (uPsmI == 36) {" + char(10) +
        "    uint a = addrCT32(uint(uTbpI), uint(uTbwI), wx, wy);" + char(10) +
        "    return clutOf(uint(uCsaI) * 16u + ((texWord[a] >> 24u) & 0x0Fu));" + char(10) +
        "  }" + char(10) +
        "  if (uPsmI == 44) {" + char(10) +
        "    uint a = addrCT32(uint(uTbpI), uint(uTbwI), wx, wy);" + char(10) +
        "    return clutOf(uint(uCsaI) * 16u + ((texWord[a] >> 28u) & 0x0Fu));" + char(10) +
        "  }" + char(10) +
        "  return texWord[addrCT32(uint(uTbpI), uint(uTbwI), wx, wy)];" + char(10) +
        "}" + char(10) +
        "uint lerp4(uint c00, uint c10, uint c01, uint c11, float fx, float fy, uint sh) {" +
        char(10) +
        "  float a = float((c00 >> sh) & 0xFFu);  float b = float((c10 >> sh) & 0xFFu);" + char(10) +
        "  float c = float((c01 >> sh) & 0xFFu);  float d = float((c11 >> sh) & 0xFFu);" + char(10) +
        "  precise float top = a + (b - a) * fx;  precise float bot = c + (d - c) * fx;" + char(10) +
        // floor(x+0.5) == lround(x) for x >= 0; GLSL round() may break .5 either way.
        "  return uint(clamp(floor(top + (bot - top) * fy + 0.5), 0.0, 255.0)) << sh;" + char(10) +
        "}" + char(10) +
        "";

// 12.2576: `vulkan` selects the DIALECT, nothing else. The kernel body below is the single
// source of truth for both backends -- the block/column swizzle tables in it are transcribed
// hardware permutations that are not derivable from a formula, so a second copy is a copy that
// will silently drift. Two differences, and only two:
//   * #version 450 -- Vulkan GLSL. 430 constructs used here are all still valid at 450.
//   * explicit `set = 0` on every binding. GL has no descriptor sets; Vulkan defaults to set 0
//     anyway, but writing it means the shader and the VkDescriptorSetLayout state the same thing
//     in the same words rather than agreeing by convention.
std::string GlSpriteKernelSrc(bool vulkan)
{
    const char *ver = vulkan ? "#version 450" : "#version 430";
    const char *b0 = vulkan ? "layout(std430, set = 0, binding = 0) buffer Vram { uint word[]; };"
                            : "layout(std430, binding = 0) buffer Vram { uint word[]; };";
    const char *b1 = vulkan ? "layout(std430, set = 0, binding = 1) buffer Args { int arg[]; };"
                            : "layout(std430, binding = 1) buffer Args { int arg[]; };";
    const char *b2 = vulkan ? "layout(std430, set = 0, binding = 2) buffer Tex  { uint texWord[]; };"
                            : "layout(std430, binding = 2) buffer Tex  { uint texWord[]; };";
    return std::string(ver) + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        b0 + char(10) +
        kSwizzleGlsl + char(10) + kSwizzleP8Glsl + char(10) + kSwizzleP4Glsl + char(10) +
        kSwizzleZ24Glsl + char(10) + kSwizzleZ16Glsl + char(10) +
        // ===== PLAN 12.2400: DRAW PARAMETERS IN AN SSBO, NOT IN 24 UNIFORMS =====
        // Mutant 1 replaced the only reference to uUx0 and the driver eliminated the uniform, so
        // the arm reported "uniform uUx0 missing -- VACUOUS" instead of failing. That is the
        // FOURTH self-deleting mutant this session (12.2361, 12.2366, 12.2398, here), and the
        // pattern is now clear enough to fix structurally rather than one mutant at a time: a
        // std430 buffer member cannot be optimised out of existence the way an unreferenced
        // uniform can, so the whole failure mode disappears. It is also what SubmitBatch needs --
        // 24 rlSetUniform calls per primitive is not a dispatch path.
        b1 + char(10) +
        // 12.2424: texels come from here. When the texture does not alias the framebuffer this is
        // bound to the SAME buffer as `word`, so the common case costs nothing.
        b2 + char(10) +
        "#define uX0 arg[0]" + char(10) +
        "#define uY0 arg[1]" + char(10) +
        "#define uX1 arg[2]" + char(10) +
        "#define uY1 arg[3]" + char(10) +
        "#define uUx0 arg[4]" + char(10) +
        "#define uUy0 arg[5]" + char(10) +
        "#define uSpanX arg[6]" + char(10) +
        "#define uSpanY arg[7]" + char(10) +
        "#define uU0 arg[8]" + char(10) +
        "#define uV0 arg[9]" + char(10) +
        "#define uU1 arg[10]" + char(10) +
        "#define uV1 arg[11]" + char(10) +
        "#define uFbI arg[12]" + char(10) +
        "#define uBwI arg[13]" + char(10) +
        "#define uFpsmI arg[14]" + char(10) +
        "#define uTbpI arg[15]" + char(10) +
        "#define uTbwI arg[16]" + char(10) +
        "#define uTwI arg[17]" + char(10) +
        "#define uThI arg[18]" + char(10) +
        "#define uWrapUI arg[19]" + char(10) +
        "#define uWrapVI arg[20]" + char(10) +
        "#define uLinI arg[21]" + char(10) +
        "#define uColI arg[22]" + char(10) +
        "#define uTccI arg[23]" + char(10) +
        // 12.2472: kRopGlsl is shared, and it now folds ZTE itself. The sprite path already
        // resolves ZTE host-side in GlSpriteDispatch (12.2409) before packing uZtstI, so here the
        // fold must be a no-op -- defining uZteI as 1 says exactly that, and says it in one place
        // rather than leaving the shared string to guess which caller it is serving.
        "#define uZteI 1" + char(10) +
        "#define uPsmI arg[24]" + char(10) +
        "#define uCbpI arg[25]" + char(10) +
        // 12.2402: the ROP tail's parameters, in the same packings the fragment self-test uses --
        // TEST and ALPHA are bitfields on hardware and every census in this file keys on the
        // packed value, so unpacking them here would create a second spelling of the same state.
        "#define uAlphaI arg[26]" + char(10) +
        "#define uZtstI  arg[27]" + char(10) +
        "#define uZmskI  arg[28]" + char(10) +
        "#define uZbI    arg[29]" + char(10) +
        "#define uZpsmI  arg[30]" + char(10) +
        "#define uDateI  arg[31]" + char(10) +
        "#define uBlendI arg[32]" + char(10) +
        "#define uFbaI   arg[33]" + char(10) +
        "#define uFbmskI arg[34]" + char(10) +
        "#define uZvalI  arg[35]" + char(10) +
        "#define uFogI   arg[36]" + char(10) +
        "#define uFogColI arg[37]" + char(10) +
        // 12.2408: TME. The 49 arms are all textured because the untextured case is covered by
        // GlGsSelfTestSprite's 15 -- but SubmitBatch sees both, and a kernel that always samples
        // would read a texture register the guest never set.
        "#define uTmeI   arg[38]" + char(10) +
        // 12.3271: the SHARED sampler reads uCsaI for PSMT4HL/HH. Defining it here as a real
        // arg rather than a constant 0 keeps the two kernels' samplers identical, which is
        // the property that let 12.3268 break this one silently.
        "#define uCsaI   arg[39]" + char(10) +
        "int pickC(uint sel, int cs, int cd) {" + char(10) +
        "  return (sel == 0u) ? cs : ((sel == 1u) ? cd : 0);" + char(10) +
        "}" + char(10) +
        kSamplerGlsl + char(10) +
        "void main() {" + char(10) +
        "  int x = uX0 + int(gl_GlobalInvocationID.x);" + char(10) +
        "  int y = uY0 + int(gl_GlobalInvocationID.y);" + char(10) +
        "  if (x > uX1 || y > uY1) return;" + char(10) +
        // ---- texcoord interpolation (gs_cpu_backend.cpp:6902-6934) ----
        // Two things here are load-bearing and neither is obvious:
        //  * the divisor is spanX = x1 - x0, the EXCLUSIVE width, so at the last covered column
        //    tx = (spanX - 0.5)/spanX < 1 and the far edge texel is never quite reached;
        //  * the origin is the UNCLIPPED x0, not the scissor-clipped one, so clipping a sprite
        //    does not slide its texture. Using the clipped origin would look right on every
        //    unclipped arm and be wrong on exactly the four clip arms.
        "  precise float tx = (float(x - uUx0) + 0.5) / float(uSpanX);" + char(10) +
        "  precise float ty = (float(y - uUy0) + 0.5) / float(uSpanY);" + char(10) +
        "  precise float texUf = float(uU0) + (float(uU1) - float(uU0)) * tx;" + char(10) +
        "  precise float texVf = float(uV0) + (float(uV1) - float(uV0)) * ty;" + char(10) +
        // ---- the fixed-point round trip (gs_cpu_backend.cpp:6938-6941, then :6106) ----
        // DrawSprite converts the interpolated float to 12.4 with int(v*16 + 0.5), clamps to
        // [0,0xFFFF], and SampleTexture immediately divides by 16 again. The value the sampler
        // sees is therefore QUANTISED TO 1/16 TEXEL. Skipping the round trip gives a shader that
        // is more accurate than the thing it must match, which is still a diff.
        "  float qU = float(clamp(int(texUf * 16.0 + 0.5), 0, 65535)) / 16.0;" + char(10) +
        "  float qV = float(clamp(int(texVf * 16.0 + 0.5), 0, 65535)) / 16.0;" + char(10) +
        "  uint texel = 0u;" + char(10) +
        "  if (uTmeI == 0) { texel = 0u; }" + char(10) +
        "  else if (uLinI == 0) {" + char(10) +
        // nearest uses int() -- truncate toward zero -- while bilinear uses floor(). They differ
        // for negative coords, which is why both are written out rather than shared.
        "    texel = tap(int(qU), int(qV));" + char(10) +
        "  } else {" + char(10) +
        "    float sU = qU - 0.5;  float sV = qV - 0.5;" + char(10) +
        "    int u0 = int(floor(sU));  int v0 = int(floor(sV));" + char(10) +
        "    float fx = sU - float(u0);  float fy = sV - float(v0);" + char(10) +
        "    uint c00 = tap(u0, v0);  uint c10 = tap(u0 + 1, v0);" + char(10) +
        "    uint c01 = tap(u0, v0 + 1);  uint c11 = tap(u0 + 1, v0 + 1);" + char(10) +
        "    texel = lerp4(c00, c10, c01, c11, fx, fy, 0u)" + char(10) +
        "          | lerp4(c00, c10, c01, c11, fx, fy, 8u)" + char(10) +
        "          | lerp4(c00, c10, c01, c11, fx, fy, 16u)" + char(10) +
        "          | lerp4(c00, c10, c01, c11, fx, fy, 24u);" + char(10) +
        "  }" + char(10) +
        // ---- TFX = MODULATE (gs_cpu_backend.cpp:635-652) ----
        // (t * v) >> 7 and it CLAMPS -- it is a product, not a select, and 255*255>>7 = 507.
        // Alpha takes the texture's only when TCC=1; otherwise the vertex alpha passes through
        // unmodulated.
        "  int tr = int(texel & 255u), tg = int((texel >> 8u) & 255u);" + char(10) +
        "  int tb = int((texel >> 16u) & 255u), ta = int((texel >> 24u) & 255u);" + char(10) +
        "  int vr = int(uint(uColI) & 255u), vg = int((uint(uColI) >> 8u) & 255u);" + char(10) +
        "  int vb = int((uint(uColI) >> 16u) & 255u), va = int((uint(uColI) >> 24u) & 255u);" +
        char(10) +
        // 12.2408: an untextured sprite does not go through combineTexture at all -- DrawSprite
        // hands the vertex colour straight to WritePixel (gs_cpu_backend.cpp:7042). Modulating by
        // a zero texel would give black; passing 0xFF would give a rounding difference of one on
        // every channel, because (255 * v) >> 7 is 2v-1, not v.
        "  int orr = (uTmeI == 0) ? vr : clamp((tr * vr) >> 7, 0, 255);" + char(10) +
        "  int ogg = (uTmeI == 0) ? vg : clamp((tg * vg) >> 7, 0, 255);" + char(10) +
        "  int obb = (uTmeI == 0) ? vb : clamp((tb * vb) >> 7, 0, 255);" + char(10) +
        "  int oaa = (uTmeI == 0) ? va : ((uTccI != 0) ? clamp((ta * va) >> 7, 0, 255) : va);" +
        char(10) +
        // ===== PLAN 12.2402: THE ROP TAIL, COMPOSED RATHER THAN REWRITTEN =====
        // Every stage below already exists, validated, in GlGsSelfTestFragment's shader against
        // GSCpuBackend::TestWritePixelLive across 47 arms. This is a transcription of THAT text,
        // not a fresh derivation from the CPU source -- the whole reason 12.2358 exposed
        // WritePixel was so this arithmetic would be written and checked once.
        //
        // ORDER MATTERS and is not the order the registers are usually listed in
        // (gs_cpu_backend.cpp:4193 onward): fog, then alpha test, then DATE, then Z, then blend,
        // then FBA, then FBMSK, then the CT24 read-modify-write, then colour, then depth.
        kRopGlsl + char(10) +
        "}" + char(10);
}

// ===== PLAN 12.2399: THE TEXTURED SPRITE -- TEXCOORD, SAMPLE, TFX =====
// 12.2398 established rect coverage against the live DrawSprite. This adds the three stages that
// sit between coverage and the ROP tail, and that had no GLSL anywhere: texcoord interpolation,
// the texel fetch, and TFX modulate with the vertex colour.
//
// A SEPARATE function from GlGsSelfTestSprite rather than an extra branch in it. The 15 coverage
// arms are validated and their 7 mutants are calibrated against them; adding a uTme branch would
// re-open all of that to no purpose.
//
// PSMCT32 direct only, for now. The [sampcfg] census makes CT32 52.3% of all texels, and the
// [sprites] census shows the sprite population specifically is dominated by CT32
// render-target-to-render-target copies -- so this is the largest single live case and the one a
// replay would exercise first. T8/T4/T8H reuse kSwizzleP8Glsl/kSwizzleP4Glsl and the CLUT path
// that GlGsSelfTestBilinear already validates; they are the next increment, not this one.
bool GlGsSelfTestSpriteTex()
{
    if (rlGetVersion() != RL_OPENGL_43) return false;

    const std::string src = GlSpriteKernelSrc(false);

    static const struct { const char *nm, *from, *to; } kMut[] = {
        // 12.2400: this is the mutation that self-deleted a uniform under the old binding. With
        // the parameters in an SSBO it applies cleanly, and only the clip arms can see it -- which
        // is the point: it asserts that clipping a sprite does not slide its texture.
        { "texcoord origin clipped", "float tx = (float(x - uUx0) + 0.5) / float(uSpanX);",
                                     "float tx = (float(x - uX0) + 0.5) / float(uSpanX);" },
        { "half-texel offset lost",  "float tx = (float(x - uUx0) + 0.5) / float(uSpanX);",
                                     "float tx = (float(x - uUx0)) / float(uSpanX);" },
        // 12.2404: the ty line had NO mutant at all -- mutant 1 only ever touched tx, so the Y
        // origin rule had neither an arm nor a mutant behind it.
        { "ty origin clipped",       "float ty = (float(y - uUy0) + 0.5) / float(uSpanY);",
                                     "float ty = (float(y - uY0) + 0.5) / float(uSpanY);" },
        { "ty half-texel lost",      "float ty = (float(y - uUy0) + 0.5) / float(uSpanY);",
                                     "float ty = (float(y - uUy0)) / float(uSpanY);" },
        { "span inclusive",          "float ty = (float(y - uUy0) + 0.5) / float(uSpanY);",
                                     "float ty = (float(y - uUy0) + 0.5) / float(uSpanY + 1);" },
        { "1/16 quantisation lost",  "float qU = float(clamp(int(texUf * 16.0 + 0.5), 0, 65535)) / 16.0;",
                                     "float qU = texUf + 0.0;" },
        { "bilinear bias lost",      "float sU = qU - 0.5;  float sV = qV - 0.5;",
                                     "float sU = qU - 0.0;  float sV = qV - 0.5;" },
        { "modulate shift wrong",    "clamp((tr * vr) >> 7, 0, 255)",
                                     "clamp((tr * vr) >> 8, 0, 255)" },
        { "modulate unclamped",      "clamp((tg * vg) >> 7, 0, 255)",
                                     "((tg * vg) >> 7)" },
        { "TCC ignored",             "(uTccI != 0) ? clamp((ta * va) >> 7, 0, 255) : va",
                                     "(uTccI == 0) ? clamp((ta * va) >> 7, 0, 255) : va" },
        // 12.2401: retargeted. The old spelling addressed the single-line CT32 tap, which the
        // indexed rewrite replaced -- the mutant then reported "did not apply -- NO INFORMATION"
        // rather than silently passing, which is the guard doing its job, but a mutant that
        // cannot apply is a mutant that is not testing anything. This spelling sits above the
        // format branch, so it transposes for CT32, T8, T4 and T8H alike.
        { "u/v transposed in tap",   "uint wx = uint(wrapU(cx)), wy = uint(wrapV(cy));",
                                     "uint wx = uint(wrapV(cy)), wy = uint(wrapU(cx));" },
        // 12.2401: two mutants only the indexed arms can see.
        { "CSM1 swizzle lost",
          "uint si = (ix & ~0x18u) | ((ix & 0x08u) << 1u) | ((ix & 0x10u) >> 1u);",
          "uint si = ix | 0u;" },
        { "T4 nibble half lost", "(((b & 3u) * 8u) + ((a & 1u) * 4u))", "(((b & 3u) * 8u) + 0u)" },
        // 12.2404: the mutant the REPEAT comment demanded and did not have. wrapU is written as a
        // bitwise AND on the UNSIGNED reinterpretation specifically so that bilinear's u0 = -1 at
        // the left edge wraps to sz-1; a SIGNED modulo agrees on every non-negative coordinate and
        // differs only there. Until `repeat neg u` existed, no arm produced a negative coordinate,
        // so this mutation would have passed everything -- the implementation choice was justified
        // in a comment and tested by nothing.
        { "REPEAT neg clamps",   "if (uWrapUI == 0) return int(uint(c) & uint(uTwI - 1));",
                                 "if (uWrapUI == 0) return (c < 0) ? 0 : int(uint(c) & uint(uTwI - 1));" },
        // 12.2412: the mutation that was live in the shipped shader until 12.2411. `CT24 blend
        // Ad` is the only arm on which Ad reaches the output, and with Ad = 0x80 the equation
        // (Cs-Cd)*Ad>>7 + Cd collapses to Cs exactly -- so the arm's byte count matches the
        // unblended CT24 arm and looks unremarkable. Under 0xFF it becomes 2Cs-Cd, which is why
        // this mutant must kill exactly that one arm and nothing else.
        { "CT24 dest alpha FF",  "if (uFpsmI == 1) dst = (dst & 0x00FFFFFFu) | 0x80000000u;",
                                 "if (uFpsmI == 1) dst = (dst & 0x00FFFFFFu) | 0xFF000000u;" },
        // 12.2412: the negative-Z clamp, also absent until 12.2411.
        { "negative z unclamped","uint zc = (uZvalI < 0) ? 0u : (uint(uZvalI) & zmaskBits);",
                                 "uint zc = uint(uZvalI) & zmaskBits;" },
        // (a ZTE mutant would have to mutate HOST code, not the shader string, so the ZTE=0
        //  fold is covered by the `ZTE off` arm alone -- recorded rather than faked.)
        { "wrap always clamp",       "if (uWrapUI == 0) return int(uint(c) & uint(uTwI - 1));",
                                     "if (uWrapUI == 2) return int(uint(c) & uint(uTwI - 1));" },
    };
    const int mut = []() -> int {
        const char *e = std::getenv("PS2X_SPRTEXMUT");
        if (e == nullptr || e[0] == 0 || e[0] == '0') return 0;
        return std::atoi(e);
    }();
    std::string mutSrc = src;
    if (mut != 0)
    {
        const int n = (int)(sizeof(kMut) / sizeof(kMut[0]));
        if (mut < 1 || mut > n)
        {
            std::fprintf(stderr, "[glgs] spritetex INVALID: PS2X_SPRTEXMUT=%d not in 1..%d%c",
                         mut, n, 10);
            std::fflush(stderr);
            return false;
        }
        if (mutSrc.find(kMut[mut - 1].from) == std::string::npos)
        {
            std::fprintf(stderr,
                "[glgs] spritetex INVALID: mutant %d (%s) did not apply -- NO INFORMATION%c",
                mut, kMut[mut - 1].nm, 10);
            std::fflush(stderr);
            return false;
        }
        mutSrc.replace(mutSrc.find(kMut[mut - 1].from), std::strlen(kMut[mut - 1].from),
                       kMut[mut - 1].to);
        std::fprintf(stderr,
            "[glgs] spritetex MUTANT %d ACTIVE: %s -- at least one arm MUST fail%c",
            mut, kMut[mut - 1].nm, 10);
    }

    const unsigned int prog =
        rlLoadComputeShaderProgram(rlCompileShader(mutSrc.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glgs] spritetex FAILED: shader would not compile/link%c", 10);
        std::fflush(stderr);
        return false;
    }

    // 12.2400: `col` is per-arm. Every arm used vertex colour 0x70C06090, whose largest channel
    // is 0xC0 -- and (255 * 0xC0) >> 7 = 382 saturates, but 0x60 and 0x90 do not, and the arms
    // that mattered never reached the clamp. Mutant 7 ("modulate unclamped") therefore passed on
    // all 12 arms and the run printed THE TEST IS BLIND. A parameter every arm shares is a
    // parameter no arm tests.
    struct Arm { const char *nm; float x0, y0, x1, y1; int sx0, sy0, sx1, sy1;
                 int u0, v0, u1, v1; uint32_t tw, th, wms, wmt, lin, tcc; uint32_t col;
                 uint32_t psm; uint32_t cbp;
                 // 12.2402: the ROP state. Everything before this was held at 0 by every arm --
                 // ATE=0, ZTE=0, ABE=0, FBMSK=0, FBA=0, FGE=0 -- which 12.2401 listed honestly as
                 // "asserted by construction". These fields turn that list into arms.
                 uint32_t ate, atst, aref, afail;
                 uint32_t ztst, zmsk, zval;
                 uint32_t date, datm;
                 uint32_t abe, bA, bB, bC, bD, bFix;
                 uint32_t fba, fbmsk;
                 uint32_t fge, fogv, fogcol;
                 uint32_t fpsm;
                 // 12.2411: DECLARED, not inferred. zbuf.psm used to be a conditional on zval and
                 // ztst -- "value <= 0xFFFF means the arm wanted Z16" -- which happened to give
                 // every arm what it intended and would silently hand Z24 to any future arm with
                 // ztst != ALWAYS and zval == 0. And ZTE had no field at all: the harness forced
                 // it on for every arm, so the CPU's ZTE=0 -> ALWAYS fold (gs_cpu_backend.cpp:4349)
                 // was claimed as covered while being neither composed nor tested.
                 uint32_t zte, zpsm;
                 // 12.2412: 12.2398 established that an inertness gate must read its expectation
                 // from a DECLARATION, not from the code under test -- and then that lesson was
                 // applied only to the coverage table. Two of the new ROP arms assert that the
                 // draw writes NOTHING (ATST=NEVER with AFAIL=KEEP, and ZTST=NEVER), which is the
                 // whole point of them; without a declaration the harness calls that INERT.
                 bool silent; };
    static const Arm kArms[] = {
        //                  rect                 scissor              UV (12.4)        tex    wrap  lin tcc
        { "1:1 clamp",     40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "1:1 nearest",   40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 0, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "magnify",       40, 20, 104, 68, 0, 0, 639, 447,   0,   0, 128, 128,  8,  8, 1, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "minify",        40, 20, 56, 32,  0, 0, 639, 447,   0,   0,1024,1024, 64, 64, 1, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "repeat neg u",  40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 256, 256, 16, 16, 0, 0, 1, 1, 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "repeat wrap",   40, 20, 72, 44,  0, 0, 639, 447,   0,   0,2048,1536, 16, 16, 0, 0, 1, 1, 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "clip-left",    -16, 20, 40, 44,  8, 8, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // 12.2404: `clip-top` is the arm without which rect.uy0 == rect.y0 on EVERY textured arm,
        // so the Y half of the unclipped-origin rule was asserted, never tested -- and no mutant
        // touched the ty line either. clip-bottom does not help: clipping the far edge leaves the
        // origin alone.
        { "clip-top",      40, -9, 72, 20,   0, 4, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1, 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "clip-bottom",   40, 430, 72, 470,0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "uv reversed",   40, 20, 72, 44,  0, 0, 639, 447, 512, 384,   0,   0, 32, 24, 1, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "uv offset",     40, 20, 72, 44,  0, 0, 639, 447, 137,  91, 649, 475, 32, 24, 1, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "tcc off",       40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 0 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "nonsq tex",     40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 128, 32,  8, 1, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "mixed wrap",    40, 20, 72, 44,  0, 0, 639, 447,   0,   0,2048, 384, 16, 24, 0, 1, 1, 1 , 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // 12.2400: vertex colour 0xFF on every channel, so (texel * 255) >> 7 = texel*1.99
        // saturates on any texel above 128 and the MODULATE clamp becomes observable. Without
        // this arm, mutant 7 ("modulate unclamped") passed on all 12 and the run printed
        // THE TEST IS BLIND -- every arm shared one vertex colour whose largest channel was 0xC0,
        // and 255*0xC0>>7 = 382 saturates only for texels the arms did not reach.
        { "saturating",    40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1, 0xFFFFFFFFu, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "dark shade",    40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1, 0x01020304u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // 12.2401: indexed. tbw for P8/P4 is in 64-pixel units as for CT32, but the page extents
        // differ (128x64 and 128x128), and addrP8 computes pagesPerRow as bw>>1 with NO clamp --
        // so bw<2 folds the whole surface onto one page row. tbw=16 keeps clear of that; the bw<2
        // case is a known trap carried from the CPU side, not an arm.
        { "T8 clamp",      40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1, 0x70C06090u, 19u, 0x2000u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "T8 repeat",     40, 20, 72, 44,  0, 0, 639, 447,   0,   0,2048,1536, 16, 16, 0, 0, 1, 1, 0x70C06090u, 19u, 0x2000u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "T8 nearest",    40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 0, 1, 0x70C06090u, 19u, 0x2000u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "T8 magnify",    40, 20, 104, 68, 0, 0, 639, 447,   0,   0, 128, 128,  8,  8, 1, 1, 1, 1, 0x70C06090u, 19u, 0x2000u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "T4 clamp",      40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1, 0x70C06090u, 20u, 0x2000u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "T4 repeat",     40, 20, 72, 44,  0, 0, 639, 447,   0,   0,2048,1536, 16, 16, 0, 0, 1, 1, 0x70C06090u, 20u, 0x2000u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // 12.2404: nearest had exactly one arm, `1:1 nearest`, and at 1:1 scale
        // int(k + 0.5) == int(k), so it is structurally blind to the pixel-centre offset -- which
        // is why it was the sole survivor of the "half-texel offset lost" mutant and the plan
        // could not explain it. These reach nearest away from 1:1 and through REPEAT.
        { "near magnify",  40, 20, 104, 68, 0, 0, 639, 447,   0,   0, 128, 128,  8,  8, 1, 1, 0, 1, 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // ===== 12.2405: the nearest arms are arithmetically blind to the +0.5 =====
        // Every nearest arm so far had a DYADIC texel-per-pixel ratio, and under nearest a
        // half-texel shift then never crosses an integer boundary. For `near magnify` (8 texels
        // over 64 px) the sampled index is floor((2i+1)/16) with the offset and floor(2i/16)
        // without, and 2i is even, so the two are equal for every i. Same for `near repeat`.
        // That is why all four nearest arms survived the "half-texel offset lost" mutant with no
        // explanation in the table -- not a hole in the shader, a hole in the arm set.
        // 32 texels over a 24-pixel span is 4/3 texels per pixel, which is not dyadic, so the
        // shifted and unshifted mappings land on different texels.
        { "near odd ratio", 40, 20, 64, 44, 0, 0, 639, 447, 0, 0, 512, 384, 32, 24, 1, 1, 0, 1, 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "near repeat",   40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 256, 256, 16, 16, 0, 0, 0, 1, 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // 12.2404: tbp0 = 0x1001 has base&31 != 0. Every arm so far used fbp=0 and tbp0=0x1000,
        // both block-aligned, so the (base % 32) term of addrCT32 was zero in all of them -- the
        // exact term 12.2184 found DISCARDED and measured 100% wrong once it was exercised.
        { "tex base&31",   40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1, 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // 12.2404: the real GS sprite flip -- XY corners reversed while UV is NOT. `reversed` in
        // the coverage table is untextured and `uv reversed` swaps the texcoords too, so the case
        // where std::swap fires on x/y alone never occurred.
        { "xy flip tex",   72, 44, 40, 20,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1, 0x70C06090u, 0u, 0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "T8H clamp",     40, 20, 72, 44,  0, 0, 639, 447,   0,   0, 512, 384, 32, 24, 1, 1, 1, 1, 0x70C06090u, 27u, 0x2000u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // ===== 12.2402: the ROP arms. tex is CT32 1:1 CLAMP bilinear throughout so that the
        // only variable is the tail; the sampler is already covered by the 21 arms above.
        //                 rect                 scissor          UV          tex  wr lin tcc  colour      psm cbp   ate atst aref afail  ztst zmsk zval  date datm  abe A B C D fix   fba fbmsk    fge fog fogcol   fpsm
        { "ATE GEQUAL",    40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  1,5,0x60,1,  1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ATE LESS keep",  40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 1,2,0x60,0,  1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ATE rgb-only",  40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  1,2,0x60,3,  1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ATE zb-only",   40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  1,2,0x60,2,  2,0,0x800000, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ZTST GEQUAL",   40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     2,1,0x400000, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ZTST + zwrite", 40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     2,0,0x400000, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ZTST GREATER",  40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     3,0,0x400000, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "DATE 0",        40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 1,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "DATE 1",        40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 1,1, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "blend Cs-Cd*As",40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 1,0,1,0,1,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "blend Cs*As+Cd",40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 1,0,2,0,1,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "blend FIX",     40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 1,0,2,2,1,0x50, 0,0, 0,0,0, 0, 1, 49, false },
        { "blend Ad",      40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 1,0,1,1,1,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "FBA",           40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 0,0,0,0,0,0, 1,0, 0,0,0, 0, 1, 49, false },
        { "FBMSK green",   40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 0,0,0,0,0,0, 0,0x0000FF00u, 0,0,0, 0, 1, 49, false },
        { "FBMSK alpha",   40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 0,0,0,0,0,0, 0,0xFF000000u, 0,0,0, 0, 1, 49, false },
        { "fog half",      40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 1,0x80,0x203040u, 0, 1, 49, false },
        { "fog + blend",   40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 1,0,1,0,1,0, 0,0, 1,0x30,0xA0B0C0u, 0, 1, 49, false },
        { "CT24 dest",     40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 0,0,0,0,0,0, 1,0, 0,0,0, 1, 1, 49, false },
        { "CT24 + blend",  40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     1,1,0, 0,0, 1,0,1,0,1,0, 0,0, 0,0,0, 1, 1, 49, false },
        { "Z16 depth",     40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u,  0,0,0,0,     2,0,0x4321, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 50, false },
        // ===== PLAN 12.2411: the arms that were missing, inert, or undiscriminated =====
        // `ATE GEQUAL` had afail=1 (FB_ONLY) with zmsk=1, so the failing branch still wrote RGB
        // AND alpha and only cleared writeDepth -- which zmsk already suppressed. The ATST=5
        // comparison had ZERO observable effect: the arm wrote 3066 bytes, byte-identical to
        // `1:1 clamp`, and matched it digit-for-digit under all 15 mutants. An INERT guard that
        // only checks "the oracle wrote nothing" cannot catch "the oracle wrote exactly what a
        // trivial arm writes". afail=0 (KEEP) makes the comparison decide whether the pixel
        // lands at all.
        { "ATE GEQ keep",  40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 1,5,0x60,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // ATST 0,1,3,4,6,7 had no arm at all. Only LESS was ever discriminated.
        // 12.2412: afail=0 (KEEP), so NEVER means the pixel does not land. With afail=1 (FB_ONLY)
        // the failing branch still wrote RGB and alpha and only cleared writeDepth -- which
        // zmsk=1 already suppressed -- so the arm wrote 3066 bytes, byte-identical to `1:1 clamp`,
        // and tested nothing. That is the same defect as `ATE GEQUAL`, in the arm added to fix it.
        { "ATE NEVER",     40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 1,0,0x60,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, true },
        { "ATE ALWAYS",    40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 1,1,0x60,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ATE LEQUAL",    40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 1,3,0x60,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ATE EQUAL",     40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 1,4,0x62,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ATE GREATER",   40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 1,6,0x60,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        { "ATE NOTEQUAL",  40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 1,7,0x62,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // ZTST 0 (NEVER) had no arm, and it is the one value a mutant could turn into ALWAYS
        // without any arm noticing.
        { "ZTST NEVER",    40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 0,0,0,0, 0,1,0x400000, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, true },
        // 12.2411: ZTE=0 must read as ALWAYS, not NEVER. Paired with ZTST=NEVER so that reading
        // ZTE the other way would blank the sprite -- the loudest possible failure.
        { "ZTE off",       40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 0,0,0,0, 0,1,0x400000, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 0, 49, false },
        // `ZTST GREATER` and `ZTST + zwrite` both wrote 1371 bytes: > and >= differ only where
        // storedZ == zval exactly, and against a hashed seed that is ~768/2^24 of pixels. A
        // mutant swapping the operators would pass every arm. A 16-bit depth with a 16-bit zval
        // makes exact equality common enough to discriminate: ~1 pixel in 65536 per row is still
        // nothing, so instead the Z16 arm below uses a zval that the seed hits often.
        { "ZTST GE vs GT", 40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 0,0,0,0, 3,1,0x4321, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 50, false },
        // 12.2411: the combination that would have caught the 0xFF/0x80 CT24 destination-alpha
        // bug -- a CT24 destination with C = Ad, the only path on which Ad reaches the output.
        { "CT24 blend Ad", 40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 0,0,0,0, 1,1,0, 0,0, 1,0,1,1,1,0, 0,0, 0,0,0, 1, 1, 49, false },
        // 12.2411: `uv offset` cannot witness the 1/16 quantisation -- the sprite path takes
        // u >> 4, so 137 and 649 become 8 and 40 and the interpolation is exact. A span that does
        // not divide the UV range is what produces sub-1/16 fractions.
        // 12.2413: zval = 0xFFABCDEF is NEGATIVE as an int32, which is what both sides see --
        // DrawSprite does `u32 z1 = (u32)v1.z` and hands it to WritePixel's `int z` parameter.
        // Without this arm the negative-Z clamp added in 12.2411 killed no arm at all, so the fix
        // and the bug were indistinguishable.
        { "negative z",    40, 20, 72, 44, 0,0,639,447, 0,0,512,384, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 0,0,0,0, 1,0,0xFFABCDEFu, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
        // ===== PLAN 12.2456: THIS ARM'S "SILENT" WAS A PROPERTY OF THE SEED =====
        // 12.2413 declared it silent because z clamps to 0 and GEQUAL against a hashed 24-bit
        // seed rejects every pixel. That is true of the HASH PATTERN and false of real VRAM,
        // whose depth region is zeros -- there 0 >= 0 passes, the draw lands, and the arm failed
        // its own declaration the first time it saw the game's memory (12.2453).
        //
        // A declaration that depends on the seed is not a declaration about the rule. Rebuilt so
        // the arm cannot care: ZTST=ALWAYS and ZMSK=0, so the depth write happens unconditionally
        // under any seed, and what is being asserted is purely the CLAMP -- the stored value must
        // be 0, not 0xABCDEF. The "negative z unclamped" mutant remains its witness.
        { "uv nondivisor", 40, 20, 69, 44, 0,0,639,447, 0,0, 528, 400, 32,24, 1,1,1,1, 0x70C06090u, 0u,0u, 0,0,0,0, 1,1,0, 0,0, 0,0,0,0,0,0, 0,0, 0,0,0, 0, 1, 49, false },
    };

    unsigned int passed = 0u, ran = 0u, inert = 0u;
    for (const Arm &arm : kArms)
    {
        GSPrimitiveBatch batch{};
        batch.vertexCount = 2u;
        batch.state.prim.type = GS_PRIM_SPRITE;
        batch.state.prim.tme = true;
        batch.state.prim.fst = true;          // UV, which the census makes 99.88% of live texels
        batch.state.prim.abe = false;
        batch.state.prim.fge = false;
        batch.state.context.frame.fbp = 0u;
        batch.state.context.frame.fbw = 10u;
        batch.state.context.frame.psm = (uint8_t)arm.fpsm;
        batch.state.context.scissor.x0 = (uint16_t)arm.sx0;
        batch.state.context.scissor.x1 = (uint16_t)arm.sx1;
        batch.state.context.scissor.y0 = (uint16_t)arm.sy0;
        batch.state.context.scissor.y1 = (uint16_t)arm.sy1;
        // ===== PLAN 12.2403: THE Z BUFFER MUST NOT ALIAS THE FRAMEBUFFER =====
        // zbp was 0x400 pages. WritePixel computes zbp << 5 = 32768 BLOCKS = 8 MB, which wraps in
        // a 4 MB VRAM to exactly 0 -- the framebuffer base. The depth buffer and the colour
        // buffer were therefore the same memory.
        //
        // That is not a race. It is a deterministic semantic difference, and it is worth stating
        // precisely because it is the first place the GPU port CANNOT match the CPU by being
        // correct: the CPU rasterises pixel by pixel, so pixel N's depth READ can observe pixel
        // N-1's colour WRITE. A compute dispatch has no ordering between invocations and reads
        // the pre-dispatch state. With the buffers overlapping, the two are different algorithms,
        // not two implementations of one.
        //
        // 160 pages = 5120 blocks = 1,310,720 bytes, clear of a 640x448 CT32 framebuffer
        // (1,146,880 bytes), and the Z16/Z24 surfaces fit below 4 MB from there.
        //
        // Recorded as a constraint on SubmitBatch, not just on this test: a live draw whose ZBP
        // overlaps its FBP cannot be replayed as a single parallel dispatch and must be detected
        // and refused rather than rendered wrongly.
        batch.state.context.zbuf.zbp = 160u;
        // Z16 is PSMZ16 = 50; everything else here uses PSMZ24 = 49.
        batch.state.context.zbuf.psm = (uint8_t)arm.zpsm;
        batch.state.context.zbuf.zmask = (arm.zmsk != 0u);
        // TEST: ATE b0, ATST b1-3, AREF b4-11, AFAIL b12-13, DATE b14, DATM b15, ZTE b16,
        // ZTST b17-18. ZTE is forced on whenever a ZTST other than ALWAYS is asked for --
        // gs_cpu_backend.cpp:4349 reads ZTE=0 as ALWAYS, so leaving it clear would silently
        // neutralise every Z arm.
        batch.state.context.test = (uint64_t)(arm.ate & 1u)
                                 | ((uint64_t)(arm.atst & 7u) << 1)
                                 | ((uint64_t)(arm.aref & 0xFFu) << 4)
                                 | ((uint64_t)(arm.afail & 3u) << 12)
                                 | ((uint64_t)(arm.date & 1u) << 14)
                                 | ((uint64_t)(arm.datm & 1u) << 15)
                                 | ((uint64_t)(arm.zte & 1u) << 16)
                                 | ((uint64_t)(arm.ztst & 3u) << 17);
        batch.state.context.alpha = (uint64_t)(arm.bA & 3u)
                                  | ((uint64_t)(arm.bB & 3u) << 2)
                                  | ((uint64_t)(arm.bC & 3u) << 4)
                                  | ((uint64_t)(arm.bD & 3u) << 6)
                                  | ((uint64_t)(arm.bFix & 0xFFu) << 32);
        batch.state.prim.abe = (arm.abe != 0u);
        batch.state.prim.fge = (arm.fge != 0u);
        batch.state.context.fba = (uint64_t)(arm.fba & 1u);
        batch.state.context.frame.fbmsk = arm.fbmsk;
        batch.state.fogR = (uint8_t)(arm.fogcol & 0xFFu);
        batch.state.fogG = (uint8_t)((arm.fogcol >> 8) & 0xFFu);
        batch.state.fogB = (uint8_t)((arm.fogcol >> 16) & 0xFFu);
        batch.vertices[1].z = (double)arm.zval;
        batch.vertices[1].fog = (uint8_t)arm.fogv;
        // TEX0: tbp0 in blocks, tbw in 64-pixel units, psm CT32, tfx MODULATE, tcc per arm
        // 12.2404: one arm needs a base whose low 5 bits are non-zero.
        batch.state.context.tex0.tbp0 = (arm.nm[0] == 't' && arm.nm[4] == 'b')
                                      ? (GlArmTbp() | 1u) : GlArmTbp();
        batch.state.context.tex0.tbw = 16u;
        batch.state.context.tex0.cbp = arm.cbp ? GlArmCbp() : 0u;
        batch.state.context.tex0.cpsm = 0u;    // census: CPSM = CT32 for 100% of live lookups
        batch.state.context.tex0.csm = 0u;     // census: CSM1 for 100%
        batch.state.context.tex0.csa = 0u;     // census: CSA = 0 for 100%
        batch.state.context.tex0.psm = (uint8_t)arm.psm;
        batch.state.context.tex0.tfx = 0u;
        batch.state.context.tex0.tcc = (uint8_t)arm.tcc;
        batch.state.textureWidth = (uint16_t)arm.tw;
        batch.state.textureHeight = (uint16_t)arm.th;
        batch.state.linearFilter = (arm.lin != 0u);
        batch.state.context.clamp = (uint64_t)arm.wms | ((uint64_t)arm.wmt << 2);
        batch.vertices[0].x = arm.x0;  batch.vertices[0].y = arm.y0;
        batch.vertices[1].x = arm.x1;  batch.vertices[1].y = arm.y1;
        batch.vertices[0].u = (uint16_t)arm.u0;  batch.vertices[0].v = (uint16_t)arm.v0;
        batch.vertices[1].u = (uint16_t)arm.u1;  batch.vertices[1].v = (uint16_t)arm.v1;
        batch.vertices[1].r = (uint8_t)(arm.col & 0xFFu);
        batch.vertices[1].g = (uint8_t)((arm.col >> 8) & 0xFFu);
        batch.vertices[1].b = (uint8_t)((arm.col >> 16) & 0xFFu);
        batch.vertices[1].a = (uint8_t)((arm.col >> 24) & 0xFFu);
        batch.vertices[0].r = 0x11u; batch.vertices[0].g = 0x22u;
        batch.vertices[0].b = 0x33u; batch.vertices[0].a = 0x44u;

        std::vector<uint8_t> seeded;
        if (!GlSeedVram(seeded)) { rlUnloadShaderProgram(prog); return false; }

        std::vector<uint8_t> want(seeded);
        GSCpuBackend::TestDrawSpriteLive(want.data(), kVramBytes, batch);

        const GlSpriteRect rect = GlSpriteRectOf(batch);
        std::vector<uint8_t> got(seeded);
        const unsigned int vbuf = rlLoadShaderBuffer(kVramBytes, (void *)seeded.data(),
                                                     RL_DYNAMIC_COPY);
        if (vbuf == 0u) { rlUnloadShaderProgram(prog); return false; }

        if (rect.draws)
        {
            const int32_t col = (int32_t)((uint32_t)batch.vertices[1].r
                              | ((uint32_t)batch.vertices[1].g << 8)
                              | ((uint32_t)batch.vertices[1].b << 16)
                              | ((uint32_t)batch.vertices[1].a << 24));
            // 12.2399: the UV corners are the 12.4 registers SHIFTED DOWN BY 4 -- the sprite path
            // discards the four fractional bits (gs_cpu_backend.cpp:6887-6890) before it
            // interpolates. The triangle path does not, so this is not a general rule.
            const int32_t u0 = arm.u0 >> 4, v0 = arm.v0 >> 4;
            const int32_t u1 = arm.u1 >> 4, v1 = arm.v1 >> 4;
            const int32_t X0 = rect.x0, Y0 = rect.y0, X1 = rect.x1, Y1 = rect.y1;
            const int32_t UX0 = rect.ux0, UY0 = rect.uy0;
            const int32_t SX = rect.spanX, SY = rect.spanY;
            const int32_t fb = 0, bw = 10, fp = (int32_t)arm.fpsm;
            // tbp0 is already in BLOCKS -- ReadVramUnlocked(tex.psm, tex.tbp0, ...) passes it straight
            // through as `base`, and addrCT32 divides base by 32 to get the page. FBP is in PAGES
            // and needs <<5; TBP0 does not. Shifting it would be the 12.2184 base&31 bug inverted.
            const int32_t tbp = (int32_t)batch.state.context.tex0.tbp0;
            const int32_t tbw = (int32_t)batch.state.context.tex0.tbw;
            const int32_t tw = (int32_t)arm.tw, th = (int32_t)arm.th;
            const int32_t wu = (int32_t)arm.wms, wv = (int32_t)arm.wmt;
            const int32_t li = (int32_t)arm.lin, tc = (int32_t)arm.tcc;
            // 12.2465: read the CLUT base from the BATCH, not from the arm row. 12.2464 made the
            // batch's cbp overridable and left this line reading arm.cbp, so the CPU sampled the
            // new palette and the GPU sampled the old one -- 7 indexed arms failed and the shader
            // was innocent. A value that two sides derive independently will diverge the moment
            // one of them is made configurable; there should be one source for it.
            const int32_t ps = (int32_t)arm.psm;
            const int32_t cb = (int32_t)batch.state.context.tex0.cbp;
            const int32_t alphaPack = (int32_t)((arm.ate & 1u) | ((arm.atst & 7u) << 1)
                                    | ((arm.aref & 0xFFu) << 4) | ((arm.afail & 3u) << 12));
            const int32_t blendPack = (int32_t)((arm.abe & 1u) | ((arm.bA & 3u) << 1)
                                    | ((arm.bB & 3u) << 3) | ((arm.bC & 3u) << 5)
                                    | ((arm.bD & 3u) << 7) | ((arm.bFix & 0xFFu) << 9));
            const int32_t datePack = (int32_t)((arm.date & 1u) | ((arm.datm & 1u) << 1));
            const int32_t fogPack  = (int32_t)((arm.fge & 1u) | ((arm.fogv & 0xFFu) << 1));
            const int32_t zb   = (int32_t)(batch.state.context.zbuf.zbp << 5);
            const int32_t zpsm = (int32_t)batch.state.context.zbuf.psm;
            // 12.2411: the SAME fold GlSpriteDispatch performs -- ZTE=0 reads as ALWAYS on the
            // CPU, not as NEVER. Writing it here rather than in the shader keeps one spelling of
            // the rule, and the `zte off` arm makes it a tested one.
            const int32_t zt = (arm.zte == 0u) ? 1 : (int32_t)arm.ztst;
            const int32_t zm = (int32_t)arm.zmsk;
            const int32_t zv = (int32_t)arm.zval, fbaI = (int32_t)arm.fba;
            const int32_t fbmk = (int32_t)arm.fbmsk, fgc = (int32_t)arm.fogcol;
            const int32_t tme = 1;   // every textured arm has TME on by construction
            const int32_t args[40] = { X0, Y0, X1, Y1, UX0, UY0, SX, SY,   // 12.3271: +CSA
                                       u0, v0, u1, v1, fb, bw, fp, tbp, tbw, tw, th,
                                       wu, wv, li, col, tc, ps, cb,
                                       alphaPack, zt, zm, zb, zpsm, datePack, blendPack,
                                       fbaI, fbmk, zv, fogPack, fgc, tme, 0 };
            const unsigned int abuf = rlLoadShaderBuffer(sizeof(args), (void *)args,
                                                         RL_DYNAMIC_COPY);
            if (abuf == 0u)
            {
                rlUnloadShaderBuffer(vbuf); rlUnloadShaderProgram(prog);
                std::fprintf(stderr, "[glgs] spritetex FAILED: args SSBO alloc returned 0%c", 10);
                return false;
            }
            rlEnableShader(prog);
            rlBindShaderBuffer(abuf, 1);
            rlBindShaderBuffer(vbuf, 0);
            // 12.2424: no aliasing in any arm, so texels read the same buffer they always did --
            // the 62 arms keep validating the non-aliasing path unchanged.
            rlBindShaderBuffer(vbuf, 2);
            rlComputeShaderDispatch((uint32_t)(rect.x1 - rect.x0 + 8) / 8u,
                                    (uint32_t)(rect.y1 - rect.y0 + 8) / 8u, 1u);
            rlDisableShader();
            GsGlBarrier();
            rlUnloadShaderBuffer(abuf);
        }
        rlReadShaderBuffer(vbuf, got.data(), kVramBytes, 0);
        rlUnloadShaderBuffer(vbuf);

        uint64_t oracleWrote = 0ull;
        for (uint32_t i = 0u; i < kVramBytes; ++i) if (want[i] != seeded[i]) ++oracleWrote;
        if (oracleWrote != 0ull && arm.silent)
        {
            std::fprintf(stderr,
                "[glgs] spritetex arm %-14s FAIL declared silent but the oracle wrote %llu bytes"
                " -- the reject rule is wrong on the CPU side%c",
                arm.nm, (unsigned long long)oracleWrote, 10);
            ++ran;
            continue;
        }
        if (oracleWrote == 0ull && !arm.silent)
        {
            std::fprintf(stderr,
                "[glgs] spritetex arm INERT: %-14s the CPU oracle wrote 0 bytes though the arm is"
                " declared non-silent -- it would pass with the shader deleted%c", arm.nm, 10);
            ++inert;
            continue;
        }

        uint64_t bad = 0ull; uint32_t firstAt = 0xFFFFFFFFu;
        for (uint32_t i = 0u; i < kVramBytes; ++i)
            if (got[i] != want[i]) { if (firstAt == 0xFFFFFFFFu) firstAt = i; ++bad; }

        ++ran;
        if (bad == 0ull)
        {
            ++passed;
            std::fprintf(stderr,
                "[glgs] spritetex arm %-12s OK   rect=%dx%d tex=%ux%u psm=%-2u wrap=%u/%u lin=%u"
                " tcc=%u  oracle wrote %llu B%c",
                arm.nm, rect.x1 - rect.x0 + 1, rect.y1 - rect.y0 + 1, arm.tw, arm.th, arm.psm,
                arm.wms, arm.wmt, arm.lin, arm.tcc, (unsigned long long)oracleWrote, 10);
        }
        else
        {
            std::fprintf(stderr,
                "[glgs] spritetex arm %-12s FAIL %llu of %llu written bytes differ,"
                " first at VRAM 0x%06X%c",
                arm.nm, (unsigned long long)bad, (unsigned long long)oracleWrote, firstAt, 10);
            // 12.2454: a byte count names nothing. Print the first few (address, want, got) and
            // the parity histogram -- for a 16-bit format the half-word a value lands in is the
            // first thing to suspect, and it is one line of output rather than a build cycle.
            {
                uint64_t byPar[4] = {0,0,0,0};
                unsigned shown = 0u;
                for (uint32_t i = 0u; i < kVramBytes; ++i)
                {
                    if (got[i] == want[i]) continue;
                    ++byPar[i & 3u];
                    if (shown < 6u)
                    {
                        ++shown;
                        std::fprintf(stderr,
                            "[glgs]     diff @0x%06X seed=%02X want=%02X got=%02X%c",
                            i, seeded[i], want[i], got[i], 10);
                    }
                }
                std::fprintf(stderr,
                    "[glgs]     diff bytes by word alignment: b0=%llu b1=%llu b2=%llu b3=%llu%c",
                    byPar[0], byPar[1], byPar[2], byPar[3], 10);
                std::fflush(stderr);
            }
        }
    }

    rlUnloadShaderProgram(prog);
    const bool allOk = (ran > 0u) && (passed == ran) && (inert == 0u);
    std::fprintf(stderr,
        "[glgs] sprite TEXTURED: %u/%u arms match the live DrawSprite%s%s%c",
        passed, ran, inert ? "  ** SOME ARMS WERE INERT **" : "",
        (mut != 0 && ran > 0u && passed == ran)
            ? "  ** MUTANT ACTIVE AND NO ARM FAILED -- THE TEST IS BLIND **" : "", 10);
    std::fflush(stderr);
    return allOk;
}


// 12.2406: why a batch cannot go down the GPU sprite path. Ordered so the FIRST reason a batch
// hits is the one reported -- a batch with three problems is counted once, under the first.
enum GlSpriteReject
{
    kSprOk = 0,
    kSprNotSprite, kSprNoVerts, kSprNotFst, kSprNotModulate, kSprTexPsm, kSprWrap,
    kSprFbPsm, kSprZPsm, kSprClut, kSprAliasZ, kSprAliasTex, kSprPabe, kSprColclamp, kSprCount
};

const char *GlSpriteRejectName(int r)
{
    static const char *k[kSprCount] = {
        "accepted", "not a sprite", "no vertices", "STQ (FST=0)", "TFX != MODULATE",
        "texture PSM unsupported", "REGION wrap", "frame PSM unsupported", "depth PSM unsupported",
        "CLUT not CSM1/CT32/CSA0", "depth overlaps frame", "texture overlaps frame",
        "PABE=1 (blend suppressed per-pixel)", "COLCLAMP=0 (blend wraps, not saturates)"
    };
    return (r >= 0 && r < kSprCount) ? k[r] : "?";
}

// The byte extent a surface occupies, for the overlap test. Deliberately coarse: it uses the
// PAGE-aligned span implied by bw and the drawn height, which OVER-estimates. An over-estimate
// refuses some drawable batches; an under-estimate would render them wrongly. 12.2403 is the
// section that explains why this is the direction to err in.
// ===== PLAN 12.2407: THE EXTENT TEST WAS COARSE IN THE WRONG PLACE =====
// 12.2406 measured 36.7% of sprite batches refused for "buffers overlap" -- by far the largest
// refusal, and the only one that is not a format gap. But the extent it computed for the frame
// and depth surfaces was rows [0, h) of the SURFACE, where h was the sprite's height. That is
// neither the surface nor the region the sprite touches: it starts at the surface base no matter
// where the sprite is. A sprite drawn at y = 400 was tested against the surface's first 24 rows.
//
// The overlap that actually matters is between the bytes this draw WRITES and the bytes it READS.
// So: rows [y0, y1] for the frame and depth, and the whole texture for the source.
//
// Still deliberately conservative on the X axis -- whole rows, not the sprite's columns -- because
// the swizzle interleaves columns within a page and a column-exact extent would have to model it.
// Over-refusing costs throughput; under-refusing renders wrongly (12.2403).
// ===== PLAN 12.2432: THE EXTENTS DID NOT WRAP, AND THE ADDRESSES DO =====
// addrCT32 masks & 0xFFFFF, so a VRAM address wraps at 4 MB -- which matches hardware and which
// 12.2403 demonstrated concretely: zbp = 0x400 gives zbp<<5 = 8 MB, wrapping to exactly 0, the
// framebuffer base. That section said such a case "must be detected and refused", and the
// detector written in response computes UNWRAPPED linear offsets, so it cannot see it. 12.2403
// was worked around by moving the test's zbp, not by fixing the predicate.
//
// A surface whose extent runs past 4 MB occupies two disjoint intervals after wrapping, and
// interval intersection on the unwrapped pair gives the wrong answer for both. Rather than model
// two intervals, report the wrap and let the callers treat it as "overlaps" -- conservative in
// the direction 12.2403 argues for: over-refusing costs throughput, under-refusing renders
// wrongly.
static bool GlExtentWraps(uint64_t lo, uint64_t hi)
{
    return hi > (uint64_t)kVramBytes || lo >= (uint64_t)kVramBytes;
}

static void GlRowExtent(uint32_t baseBlocks, uint32_t bw, uint32_t bpp,
                        uint32_t y0, uint32_t y1, uint64_t &lo, uint64_t &hi)
{
    const uint64_t base = (uint64_t)baseBlocks * 256ull;              // 256 bytes per block
    const uint64_t rowBytes = (uint64_t)(bw != 0u ? bw : 1u) * 64ull * (uint64_t)bpp / 8ull;
    lo = base + rowBytes * (uint64_t)y0;
    hi = base + rowBytes * (uint64_t)(y1 + 1u);
}

// 12.2590: WHAT DOES THIS SPRITE ACTUALLY READ?
//
// The snapshot for an aliasing sprite exists so the sampler sees VRAM as it was BEFORE this
// primitive. Copying all 4 MB to achieve that is correct and enormously wasteful: the sprite reads
// its texture, and for an indexed format its CLUT, and nothing else. Both extents are already
// computed by GlSpriteAliases below -- this returns their union so a caller can copy only that.
//
// Returns false when the caller must copy EVERYTHING:
//   * not textured (nothing to snapshot, but the caller may still have its own reason);
//   * either extent WRAPS the 4 MB (GlExtentWraps) -- a wrapped range is two disjoint intervals
//     and 12.2432/12.2435 already treat wrapping as the case not to be clever about.
// A false return must therefore never be read as "no snapshot needed".
bool GsSpriteReadExtent(const GSPrimitiveBatch &batch, uint32_t &loOut, uint32_t &hiOut)
{
    const GSDrawState &st = batch.state;
    const GSContext &ctx = st.context;
    if (!st.prim.tme) return false;

    const uint32_t bpp = (ctx.tex0.psm == 19u) ? 8u : ((ctx.tex0.psm == 20u) ? 4u : 32u);
    uint64_t tLo, tHi;
    GlRowExtent(ctx.tex0.tbp0, ctx.tex0.tbw, bpp, 0u,
                (uint32_t)(st.textureHeight != 0u ? st.textureHeight - 1u : 0u), tLo, tHi);
    if (GlExtentWraps(tLo, tHi)) return false;

    uint64_t lo = tLo, hi = tHi;
    if (ctx.tex0.psm == 19u || ctx.tex0.psm == 20u || ctx.tex0.psm == 27u)
    {
        // The palette counts. 12.2430 records an indexed sprite whose texels cleared the
        // framebuffer while its CLUT sat inside the written rows -- omitting it here would
        // reproduce that bug in the snapshot instead of the predicate.
        uint64_t cLo, cHi;
        GlRowExtent(ctx.tex0.cbp, 1u, 32u, 0u, 15u, cLo, cHi);
        if (GlExtentWraps(cLo, cHi)) return false;
        if (cLo < lo) lo = cLo;
        if (cHi > hi) hi = cHi;
    }

    const uint64_t kVram = 4ull * 1024ull * 1024ull;
    if (hi > kVram) hi = kVram;
    if (lo >= hi) return false;
    loOut = (uint32_t)lo;
    hiOut = (uint32_t)hi;
    return true;
}

// 12.2424: does this batch's texture overlap its framebuffer? Same extents as the eligibility
// test, exposed separately because it is no longer a reason to refuse -- it is a reason to
// snapshot.
bool GlSpriteAliases(const GSPrimitiveBatch &batch)
{
    const GSDrawState &st = batch.state;
    const GSContext &ctx = st.context;
    if (!st.prim.tme) return false;
    int yA = (int)batch.vertices[0].y - ((int)ctx.xyoffset.ofy >> 4);
    int yB = (int)batch.vertices[1].y - ((int)ctx.xyoffset.ofy >> 4);
    if (yA > yB) { const int t = yA; yA = yB; yB = t; }
    if (yA < 0) yA = 0;
    if (yB < yA) yB = yA;
    uint64_t fLo, fHi, tLo, tHi;
    GlRowExtent(ctx.frame.fbp << 5, ctx.frame.fbw, 32u, (uint32_t)yA, (uint32_t)yB, fLo, fHi);
    const uint32_t bpp = (ctx.tex0.psm == 19u) ? 8u : ((ctx.tex0.psm == 20u) ? 4u : 32u);
    GlRowExtent(ctx.tex0.tbp0, ctx.tex0.tbw, bpp, 0u,
                (uint32_t)(st.textureHeight != 0u ? st.textureHeight - 1u : 0u), tLo, tHi);
    if (GlExtentWraps(fLo, fHi) || GlExtentWraps(tLo, tHi))
    { ++g_glSpriteWraps; return true; }                                    // 12.2432 / 12.2435
    if (fLo < tHi && tLo < fHi) return true;
    // 12.2430: THE CLUT COUNTS TOO. clutOf reads binding 2, but neither predicate looked at cbp,
    // so an indexed sprite whose TEXELS clear the framebuffer while its PALETTE sits inside the
    // rows being written raced in both configurations -- including the shipped default, where
    // binding 2 is the framebuffer itself. A CSM1 palette is 16x16 CT32 read at bw=1, i.e. one
    // block, so the extent is small and exact rather than conservative.
    if (ctx.tex0.psm == 19u || ctx.tex0.psm == 20u || ctx.tex0.psm == 27u)
    {
        uint64_t cLo = 0ull, cHi = 0ull;
        GlRowExtent(ctx.tex0.cbp, 1u, 32u, 0u, 15u, cLo, cHi);
        if (GlExtentWraps(cLo, cHi)) { ++g_glSpriteWraps; return true; }   // 12.2432 / 12.2435
        if (fLo < cHi && cLo < fHi) return true;
    }
    return false;
}

int GlSpriteEligibility(const GSPrimitiveBatch &batch)
{
    const GSDrawState &st = batch.state;
    const GSContext &ctx = st.context;
    if (st.prim.type != GS_PRIM_SPRITE) return kSprNotSprite;
    if (batch.vertexCount < 2u) return kSprNoVerts;
    if (ctx.frame.psm != 0u && ctx.frame.psm != 1u) return kSprFbPsm;
    if (ctx.zbuf.psm != 49u && ctx.zbuf.psm != 50u) return kSprZPsm;
    // 12.2478: PABE. gs_cpu_backend.cpp:4609 SKIPS the blend entirely when PABE=1 and the source
    // alpha MSB is clear -- `if (!(state.pabe && (a & 0x80u) == 0u))` -- and reverts r/g/b to the
    // pre-blend source. No GPU kernel implements it; the string "pabe" did not occur anywhere in
    // this file. So a live sprite with PABE=1, ABE=1 and source alpha < 0x80 was dispatched and
    // blended where the CPU does not. Not a latent trap in a test kernel: this is the shipping
    // path, unguarded, and eligibility never looked at st.pabe.
    //
    // Refused rather than implemented, which is this file's rule for an unvalidated stage (the
    // ztst gate in GlGsSelfTestFragment). Refusing also MEASURES it: the reject census now says
    // how many real sprites carry PABE, which is the number that decides whether implementing it
    // is worth an arm.
    if (st.pabe) return kSprPabe;
    // 12.2485: COLCLAMP. The CPU wraps the blend result instead of saturating when COLCLAMP=0
    // (gs_cpu_backend.cpp:4682, `outClamp = doMask ? (v & 0xFF) : clampU8(v)`), and 260 wrapping to
    // 4 is not a rounding difference. No GPU kernel implements it -- the string "colclamp" does not
    // occur in this file. 12.2487: the first version of this comment said "GSDrawState::colclamp
    // DEFAULTS TO 0, so every draw is nominally in wrap mode". That is FALSE and S12.2062 had
    // already refuted it: the gs_types.h default of 0 is dead because GS::reset() sets
    // `m_colclamp = s_forceMask ? 0 : 1` (gs_frontend.cpp:188) and every batch is stamped from it
    // (:2240). COLCLAMP is 1 (SATURATE) from construction unless PS2X_FORCEMASK is set, and
    // S12.2062 measured 0 of 1.3 BILLION blended fragments in MASK mode. So this refusal is a
    // zero-cost guard on a genuinely unreachable state, NOT a bug fix -- and it stays because
    // PS2X_FORCEMASK and PS2X_COLCLAMPFIX can both reach it and no Arm struct can express it.
    //
    // No Arm struct in any of the three harnesses has a colclamp field, so no test can ever fail on
    // this. Refused for the same reason PABE is: an unimplementable-to-test stage must not be
    // silently dispatched. PS2X_CCCENSUS already exists to count COLCLAMP=0, which means it was
    // anticipated and then shipped without a gate.
    if (st.colclamp == 0u && st.prim.abe) return kSprColclamp;

    if (st.prim.tme)
    {
        if (!st.prim.fst) return kSprNotFst;
        if (ctx.tex0.tfx != 0u) return kSprNotModulate;
        const uint32_t tp = ctx.tex0.psm;
        if (tp != 0u && tp != 19u && tp != 20u && tp != 27u) return kSprTexPsm;
        const uint32_t wms = (uint32_t)(ctx.clamp & 3ull);
        const uint32_t wmt = (uint32_t)((ctx.clamp >> 2) & 3ull);
        if (wms > 1u || wmt > 1u) return kSprWrap;
        if (tp == 19u || tp == 20u || tp == 27u)
            if (ctx.tex0.cpsm != 0u || ctx.tex0.csm != 0u || ctx.tex0.csa != 0u) return kSprClut;
    }

    // ---- 12.2403's constraint, as a refusal ----
    const GSVertex &v0 = batch.vertices[0];
    const GSVertex &v1 = batch.vertices[1];
    int yA = (int)v0.y - ((int)ctx.xyoffset.ofy >> 4);
    int yB = (int)v1.y - ((int)ctx.xyoffset.ofy >> 4);
    if (yA > yB) { const int t = yA; yA = yB; yB = t; }
    if (yA < 0) yA = 0;
    if (yB < yA) yB = yA;
    uint64_t fLo, fHi, zLo, zHi, tLo, tHi;
    GlRowExtent(ctx.frame.fbp << 5, ctx.frame.fbw, 32u, (uint32_t)yA, (uint32_t)yB, fLo, fHi);
    // A depth buffer only aliases if it is LIVE. ZTE off and ZMSK on together mean the depth
    // surface is neither read nor written, and a great many 2D sprite draws are exactly that.
    const bool zTested = (((ctx.test >> 16) & 1ull) != 0ull)
                      && (((ctx.test >> 17) & 3ull) != 1ull);
    const bool zLive = zTested || !ctx.zbuf.zmask;
    // 12.2424: only the DEPTH overlap is still a refusal. A depth buffer that aliases the frame
    // cannot be snapshotted the same way, because the primitive both reads and writes it within
    // the same dispatch -- there is no "before" to sample. The texture overlap is now handled.
    if (zLive)
    {
        GlRowExtent(ctx.zbuf.zbp << 5, ctx.frame.fbw, (ctx.zbuf.psm == 50u) ? 16u : 32u,
                    (uint32_t)yA, (uint32_t)yB, zLo, zHi);
        // 12.2432: a wrapping depth or frame extent is refused outright. Unlike the texture,
        // depth is both read and written inside the same dispatch, so there is no "before" to
        // snapshot -- refusing is the only correct answer.
        if (GlExtentWraps(fLo, fHi) || GlExtentWraps(zLo, zHi))
        { ++g_glSpriteWraps; return kSprAliasZ; }
        if (fLo < zHi && zLo < fHi) return kSprAliasZ;
    }
    if (st.prim.tme)
    {
        const uint32_t bpp = (ctx.tex0.psm == 19u) ? 8u : ((ctx.tex0.psm == 20u) ? 4u : 32u);
        GlRowExtent(ctx.tex0.tbp0, ctx.tex0.tbw, bpp, 0u,
                    (uint32_t)(st.textureHeight != 0u ? st.textureHeight - 1u : 0u), tLo, tHi);
        // 12.2425: PS2X_SPRALIAS=0 restores the refusal, so the alias path can be switched off
        // without switching off the GPU. Without this control, "267/270 clean with aliasing on"
        // and "269/270 with it off" are two numbers from two different code paths and nothing
        // attributes the difference to the path rather than to the run.
        // 12.2425: DEFAULT OFF. The control attributes the difference cleanly -- alias off is
        // 270/270 clean with 23,184 GPU sprites, alias on is 268/270 with 34,128 (+47%) -- so the
        // path buys a great deal of GPU coverage and costs two frames in 270.
        //
        // It is off by default because I have established that it DIFFERS, not that it is RIGHT.
        // The leading explanation is that a GS sprite samples its texture as of the primitive's
        // start while this port's CPU rasteriser, being serial, lets pixel N read pixel N-1's
        // write within the same primitive -- in which case the GPU is closer to hardware and the
        // CPU is the outlier. That is a hypothesis about a console I cannot currently measure, and
        // shipping a known divergence on the strength of it is exactly the move this file spends
        // 200 sections regretting. PS2X_SPRALIAS=1 turns it on as a one-variable change.
        static const bool s_aliasOn = [] {
            const char *e = std::getenv("PS2X_SPRALIAS");
            return e != nullptr && e[0] != 0 && e[0] != '0';
        }();
        // 12.2435: refuse on the SAME predicate the dispatch uses. 12.2430 added `cbp` and
        // 12.2432 added the wrap test to GlSpriteAliases, but this refusal kept its own inline
        // texture-only interval test -- so with PS2X_SPRALIAS=0 a sprite whose PALETTE overlapped
        // the framebuffer, or whose extent wrapped, was accepted here and then silently routed
        // through the snapshot machinery by GlSpriteDispatch. The flag stopped being a
        // one-variable control the moment the two predicates diverged.
        if (!s_aliasOn && GlSpriteAliases(batch)) return kSprAliasTex;
    }
    return kSprOk;
}


// ===== PLAN 12.2409: DISPATCH ONE SPRITE INTO THE GPU's VRAM MIRROR =====
// Runs GlSpriteKernelSrc() -- the same text the 49 arms validate, not a copy of it. Returns false
// if the batch is ineligible or degenerate, so the caller can count it rather than lose it.
unsigned long long g_glSpriteScissored = 0ull;   // 12.2430
unsigned long long g_glSpriteDispatched = 0ull;
// 12.2435: 12.2432 claimed "no live draw in this game wraps" from the census being unchanged.
// The census never calls GlSpriteAliases, so it could not have seen a texture or CLUT wrap. This
// counts them, and the claim now rests on a number rather than on an absence.
unsigned long long g_glSpriteWraps = 0ull;
// 12.2549: frame-level dispatch accounting, read by the hybrid replay's frame timer.
std::atomic<unsigned long long> g_glFramePx{0ull};
std::atomic<unsigned long long> g_glFrameDisp{0ull};

// 12.2549: EXTERNAL linkage, in ps2x::gs. The first version sat beside GsGlBarrier, which lives
// in the file-local anonymous namespace at :51 -- so it compiled and then failed to link from the
// hybrid backend. A helper meant for another translation unit cannot share a home with one that
// is deliberately private.
// 12.2559: merged-dispatch state. One dispatch per frame of the SUMMED workgroup count, using
// whatever bind state the last sprite left. Timing probe only -- it renders garbage by design.
std::atomic<unsigned long long> g_glMergeGx{0ull};
unsigned int g_glMergeProg = 0u, g_glMergeVram = 0u, g_glMergeArgs = 0u, g_glMergeTex = 0u;
unsigned long long g_glMergeFlushes = 0ull, g_glMergeGroups = 0ull;

void GsGlFlushMergedDispatch()
{
    const unsigned long long w = g_glMergeGx.exchange(0ull, std::memory_order_relaxed);
    if (w == 0ull || g_glMergeProg == 0u) return;
    // One grid, same total workgroup count. 65535 is the conservative GL minimum for
    // GL_MAX_COMPUTE_WORK_GROUP_COUNT, so fold the overflow into y rather than exceeding it.
    unsigned int gx = (unsigned int)(w > 65535ull ? 65535ull : w);
    unsigned int gy = (unsigned int)((w + (unsigned long long)gx - 1ull) / (unsigned long long)gx);
    rlEnableShader(g_glMergeProg);
    rlBindShaderBuffer(g_glMergeVram, 0);
    rlBindShaderBuffer(g_glMergeArgs, 1);
    rlBindShaderBuffer(g_glMergeTex, 2);
    rlComputeShaderDispatch(gx, gy, 1u);
    rlDisableShader();
    GsGlBarrier();
    ++g_glMergeFlushes;
    g_glMergeGroups += w;
}

unsigned long long GsGlMergeFlushes() { return g_glMergeFlushes; }
unsigned long long GsGlMergeGroups()  { return g_glMergeGroups; }

void GsGlFinish()
{
    if (glad_glFinish != nullptr) glad_glFinish();
}

extern std::atomic<unsigned long long> g_glMergeGx;
extern unsigned int g_glMergeProg, g_glMergeVram, g_glMergeArgs, g_glMergeTex;
// ============================================================================================
//  12.2577: THE SPRITE DRAW PARAMETERS, PACKED ONCE FOR BOTH BACKENDS.
//
//  Pure host-side logic over `batch` -- no GL in it -- so the Vulkan backend calls exactly this
//  rather than keeping a copy. The reason is the reason the kernel text got one builder: these
//  packings are not obvious and several were corrected the hard way.
//    * UV is `v.u >> 4` for SPRITES only; the triangle path keeps the fractional bits (12.2399).
//    * ZTE=0 reads as ALWAYS, not NEVER (gs_cpu_backend.cpp:4349).
//    * TEST and ALPHA stay PACKED because every census in this file keys on the packed value;
//      unpacking here would create a second spelling of the same state (12.2402).
//
//  Returns false when the sprite is fully scissored -- "drawing nothing is the correct result, but
//  it is NOT a dispatch" (12.2430); the caller must not count it as one.
// ============================================================================================
bool GsPackSpriteArgs(const GSPrimitiveBatch &batch, int32_t *argsOut, GsSpriteRect &rectOut)
{
    // 12.3247: 12.3246 localised M2's divergence to the ALPHA lane alone, always 0x00 -> 0x81.
    // The kernel's write-back applies FBA then FBMSK then the RGB_ONLY/CT24 alpha-preserving
    // rules, in the right order -- so the suspect is the STATE it is given, not the code. Print
    // the three registers that decide whether alpha is written, for real sprites, once each.
    {
        static const bool s_on = [] { const char *e = std::getenv("PS2X_ALPHACFG");
                                      return e != nullptr && e[0] != '0'; }();
        if (s_on)
        {
            static unsigned long long s_seen = 0ull;
            static uint64_t s_last = ~0ull;
            const GSContext &c0 = batch.state.context;
            // 12.3248: key on the DESTINATION too. The divergent range 0x176000..0x260000 is
            // page-aligned (0x176000 / 8192 = 187 exactly), so the question is which fbp/psm pair
            // owns it -- a CT32 draw into a page a CT24 draw also targets would explain an alpha
            // byte written by one and preserved by the other.
            const uint64_t key = ((uint64_t)c0.frame.psm << 40) ^ ((uint64_t)c0.frame.fbmsk << 8)
                               ^ (uint64_t)(c0.fba & 1ull)
                               ^ ((uint64_t)c0.frame.fbp << 20) ^ ((uint64_t)c0.frame.fbw << 12);
            if (key != s_last && s_seen < 40ull)
            {
                s_last = key; ++s_seen;
                std::fprintf(stderr, "[alphacfg] #%llu fpsm=%u fbp=%u (0x%06X) fbw=%u"
                                     " fbmsk=0x%08X fba=%u ate=%u abe=%u%c",
                             s_seen, (unsigned)c0.frame.psm, (unsigned)c0.frame.fbp,
                             (unsigned)c0.frame.fbp * 8192u, (unsigned)c0.frame.fbw,
                             (unsigned)c0.frame.fbmsk, (unsigned)(c0.fba & 1ull),
                             (unsigned)(c0.test & 1ull), (unsigned)batch.state.prim.abe, 10);
            }
        }
    }
    if (argsOut == nullptr) return false;
    const GlSpriteRect rect = GlSpriteRectOf(batch);
    rectOut.draws = rect.draws;
    rectOut.x0 = rect.x0; rectOut.y0 = rect.y0;
    rectOut.x1 = rect.x1; rectOut.y1 = rect.y1;
    rectOut.ux0 = rect.ux0; rectOut.uy0 = rect.uy0;
    rectOut.spanX = rect.spanX; rectOut.spanY = rect.spanY;
    if (!rect.draws) return false;

    const GSDrawState &st = batch.state;
    const GSContext &ctx = st.context;
    const GSVertex &v1 = batch.vertices[1];

    const int32_t col = (int32_t)((uint32_t)v1.r | ((uint32_t)v1.g << 8)
                                | ((uint32_t)v1.b << 16) | ((uint32_t)v1.a << 24));
    // 12.2399: the sprite path takes UV as v.u >> 4 -- the four fractional bits are discarded
    // before interpolation. The triangle path does not, so this is not a general rule.
    const int32_t u0 = (int32_t)(batch.vertices[0].u >> 4);
    const int32_t v0i = (int32_t)(batch.vertices[0].v >> 4);
    const int32_t u1 = (int32_t)(v1.u >> 4);
    const int32_t v1i = (int32_t)(v1.v >> 4);

    const uint64_t test = ctx.test;
    const int32_t alphaPack = (int32_t)((uint32_t)(test & 1ull)
                            | ((uint32_t)((test >> 1) & 7ull) << 1)
                            | ((uint32_t)((test >> 4) & 0xFFull) << 4)
                            | ((uint32_t)((test >> 12) & 3ull) << 12));
    const uint64_t al = ctx.alpha;
    const int32_t blendPack = (int32_t)((st.prim.abe ? 1u : 0u)
                            | ((uint32_t)(al & 3ull) << 1)
                            | ((uint32_t)((al >> 2) & 3ull) << 3)
                            | ((uint32_t)((al >> 4) & 3ull) << 5)
                            | ((uint32_t)((al >> 6) & 3ull) << 7)
                            | ((uint32_t)((al >> 32) & 0xFFull) << 9));
    const int32_t datePack = (int32_t)((uint32_t)((test >> 14) & 1ull)
                            | ((uint32_t)((test >> 15) & 1ull) << 1));
    // ZTE=0 reads as ALWAYS on the CPU (gs_cpu_backend.cpp:4349), not as NEVER.
    const int32_t ztst = (((test >> 16) & 1ull) == 0ull) ? 1 : (int32_t)((test >> 17) & 3ull);
    const int32_t fogPack = (int32_t)((st.prim.fge ? 1u : 0u) | ((uint32_t)v1.fog << 1));
    const int32_t fogCol  = (int32_t)((uint32_t)st.fogR | ((uint32_t)st.fogG << 8)
                                    | ((uint32_t)st.fogB << 16));

    const int32_t packed[40] = {   // 12.3271: +1 for CSA
        rect.x0, rect.y0, rect.x1, rect.y1, rect.ux0, rect.uy0, rect.spanX, rect.spanY,
        u0, v0i, u1, v1i,
        (int32_t)(ctx.frame.fbp << 5), (int32_t)(ctx.frame.fbw != 0u ? ctx.frame.fbw : 1u),
        (int32_t)ctx.frame.psm,
        (int32_t)ctx.tex0.tbp0, (int32_t)ctx.tex0.tbw,
        (int32_t)st.textureWidth, (int32_t)st.textureHeight,
        (int32_t)(ctx.clamp & 3ull), (int32_t)((ctx.clamp >> 2) & 3ull),
        st.linearFilter ? 1 : 0, col, (int32_t)ctx.tex0.tcc,
        (int32_t)ctx.tex0.psm, (int32_t)ctx.tex0.cbp,
        alphaPack, ztst, ctx.zbuf.zmask ? 1 : 0,
        (int32_t)(ctx.zbuf.zbp << 5), (int32_t)ctx.zbuf.psm,
        datePack, blendPack, (int32_t)(ctx.fba & 1ull), (int32_t)ctx.frame.fbmsk,
        (int32_t)(uint32_t)v1.z, fogPack, fogCol,
        st.prim.tme ? 1 : 0,
        (int32_t)ctx.tex0.csa   // 12.3271: arg[39]
    };
    for (int i = 0; i < 40; ++i) argsOut[i] = packed[i];
    return true;
}

int GlSpriteDispatch(IGpuGsBackend *backend, const GSPrimitiveBatch &batch)
{
    GlGsBackend *g = static_cast<GlGsBackend *>(backend);
    if (g == nullptr || g->m_vram == 0u) return kGlSprRefused;
    if (GlSpriteEligibility(batch) != kSprOk) return kGlSprRefused;

    const GlSpriteRect rect = GlSpriteRectOf(batch);
    // 12.2430: fully scissored -- drawing nothing IS the correct result, but it is NOT a
    // dispatch, and counting it as one inflated every "N sprites rasterised by the GPU kernel"
    // figure in 12.2418-12.2426. Reported through a distinct return so the caller can tell
    // "handled, nothing to do" from "handled, work issued".
    if (!rect.draws) { ++g_glSpriteScissored; return kGlSprNoWork; }

    static unsigned int s_prog = 0u;
    static unsigned int s_args = 0u;
    static unsigned int s_scratch = 0u;
    static unsigned long long s_aliasDispatches = 0ull;
    if (s_prog == 0u)
    {
        const std::string src = GlSpriteKernelSrc(false);
        s_prog = rlLoadComputeShaderProgram(rlCompileShader(src.c_str(), RL_COMPUTE_SHADER));
        if (s_prog == 0u)
        {
            std::fprintf(stderr, "[glspr] REFUSING: sprite kernel would not compile%c", 10);
            std::fflush(stderr);
            return kGlSprRefused;
        }
        s_args = rlLoadShaderBuffer(40u * 4u, nullptr, RL_DYNAMIC_COPY);   // 12.3271: +CSA
        if (s_args == 0u)
        {
            std::fprintf(stderr, "[glspr] REFUSING: args SSBO alloc returned 0%c", 10);
            std::fflush(stderr);
            return kGlSprRefused;
        }
        std::fprintf(stderr, "[glspr] sprite kernel live: prog=%u args=%u%c", s_prog, s_args, 10);
        std::fflush(stderr);
    }

    int32_t args[40];   // 12.3271: +CSA
    {
        // 12.2577: one packing, shared with the Vulkan backend. rect is recomputed inside; the
        // early-out above already handled the scissored case, so a false here cannot happen and
        // is treated as a refusal rather than ignored.
        GsSpriteRect shared{};
        if (!GsPackSpriteArgs(batch, args, shared)) { ++g_glSpriteScissored; return kGlSprNoWork; }
    }
    // ===== PLAN 12.2553: A SUBTRACTIVE KNOB MEASURED THE WRONG THING =====
    // 12.2552 claimed PS2X_GLNOARGS was "timing only" because "neither knob changes the dispatch
    // GRID". The grid is not the work. The kernel derives its pixel from the args it reads --
    //     int x = uX0 + int(gl_GlobalInvocationID.x);  if (x > uX1 || y > uY1) return;
    // (see GlSpriteKernelSrc) -- so with stale args the invocations test against the PREVIOUS
    // sprite's rect and a large, unknown fraction of them return immediately. NOARGS removes the
    // upload AND an unmeasured amount of kernel work, so its 21.1 us delta is an UPPER BOUND on
    // the upload, not the upload. That is 12.2530's NOLERP disease, committed again in a section
    // that cites 12.2530 by name as the reason it could not happen.
    //
    // The fix is to stop subtracting. ADD a redundant, identical copy of the step: correctness is
    // untouched, the kernel computes exactly the same thing, and the marginal cost of the
    // duplicate IS the cost of the original.
    //
    // > When removing a step changes what is computed, measure it by adding a second copy instead.
    static const bool s_noArgs = []() {
        const char *e = std::getenv("PS2X_GLNOARGS");
        return e != nullptr && e[0] != '0';
    }();
    static const bool s_argsX2 = []() {
        const char *e = std::getenv("PS2X_GLARGSX2");
        return e != nullptr && e[0] != '0';
    }();
    if (!s_noArgs) rlUpdateShaderBuffer(s_args, args, sizeof(args), 0);
    if (s_argsX2)  rlUpdateShaderBuffer(s_args, args, sizeof(args), 0);

    // ===== PLAN 12.2424: BREAK THE ALIASING BEFORE DISPATCHING =====
    // If the texture overlaps the framebuffer, the sampler must read a snapshot taken before this
    // primitive rather than the buffer the primitive is writing. The copy is GPU-side
    // (glCopyBufferSubData) and covers the whole 4 MB, which is one buffer copy per aliasing
    // sprite -- measurable, and the alternative is refusing 36.7% of the game's sprites.
    unsigned int texBuf = g->m_vram;
    if (GlSpriteAliases(batch))
    {
        if (s_scratch == 0u)
        {
            s_scratch = rlLoadShaderBuffer(kVramBytes, nullptr, RL_DYNAMIC_COPY);
            if (s_scratch == 0u)
            {
                std::fprintf(stderr, "[glspr] REFUSING: scratch SSBO alloc returned 0%c", 10);
                std::fflush(stderr);
                return kGlSprRefused;
            }
            std::fprintf(stderr, "[glspr] alias scratch buffer=%u%c", s_scratch, 10);
            std::fflush(stderr);
        }
        GsGlBarrier();
        rlCopyShaderBuffer(s_scratch, g->m_vram, 0u, 0u, kVramBytes);
        GsGlBarrier();
        texBuf = s_scratch;
        ++s_aliasDispatches;
    }

    // ===== PLAN 12.2536: HOW FAST IS THE GPU PATH? NOBODY HAS EVER ASKED. =====
    // The whole strategy -- 12.2489's table puts a GPU backend at 17x, the single largest lever in
    // the project -- assumes this kernel is much faster than the CPU rasteriser's 122 ns/px. That
    // has never been measured. A grep of the 144k-line PLAN finds no ns/px figure for any GL path.
    //
    // 12.2540: the original text here asserted that the barrier serialised the dispatch, which
    // 12.2538 refuted 34 lines below. A refuted claim left standing in the file is what the next
    // section greps and quotes, so it is deleted rather than annotated.
    // Synchronisation is glFinish (below), which is maximally pessimistic: it serialises the whole
    // pipeline per sprite, which a real renderer never does. Useful direction for a go/no-go.
    // Pixels are the dispatch RECT area, which over-counts scissored-away and alpha-rejected
    // fragments exactly as the CPU's own g_pixCount does, so the two ns/px are comparable.
    static const bool s_glTime = []() {
        const char *e = std::getenv("PS2X_GLTIME");
        return e != nullptr && e[0] != '0';
    }();
    const std::chrono::steady_clock::time_point t0 =
        s_glTime ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};

    // 12.2553: the same additive trick for the bind path. This repeats enable + three binds +
    // disable and issues NO second dispatch, so the GPU does identical work and the delta is the
    // CPU-side cost of one bind sequence.
    static const bool s_bindX2 = []() {
        const char *e = std::getenv("PS2X_GLBINDX2");
        return e != nullptr && e[0] != '0';
    }();
    if (s_bindX2)
    {
        rlEnableShader(s_prog);
        rlBindShaderBuffer(g->m_vram, 0);
        rlBindShaderBuffer(s_args, 1);
        rlBindShaderBuffer(texBuf, 2);
        rlDisableShader();
    }
    const unsigned int gx = (unsigned int)(rect.x1 - rect.x0 + 8) / 8u;
    const unsigned int gy = (unsigned int)(rect.y1 - rect.y0 + 8) / 8u;

    // ===== PLAN 12.2559: IS THE 39 us PER DISPATCH CALL, OR PER WORKGROUP GRID? =====
    // 12.2558 established a 43.6 us per-dispatch constant of which ~90% survives removing the args
    // upload and the bind sequence, and concluded the sprite path must become ONE dispatch. That
    // conclusion is only valid if the constant is per CALL. If it scales with the number of
    // workgroups launched, merging N dispatches into one grid of the same total size saves
    // nothing, and the whole redesign is wasted work.
    //
    // The two arms are compared to EACH OTHER, never to the control, and both are run with
    // PS2X_GLNOARGS=1 so that every invocation in both arms reads the SAME stale args and
    // therefore computes the SAME function. That is the point: NOARGS is a confounded probe
    // against the control (12.2553) and a perfectly clean one against another NOARGS arm.
    //   arm A  PS2X_GLNOARGS=1                    -- N dispatches, total W workgroups
    //   arm B  PS2X_GLNOARGS=1 PS2X_GLONEDISP=1   -- 1 dispatch,  total W workgroups
    // Both render garbage. Only ms/frame is admissible, and clean%/vramHash are meaningless.
    static const bool s_oneDisp = []() {
        const char *e = std::getenv("PS2X_GLONEDISP");
        return e != nullptr && e[0] != '0';
    }();
    if (s_oneDisp)
    {
        // Defer: accumulate the grid and let the frame flush issue one dispatch. The bind state
        // is left exactly as the last sprite set it, which is what the flush will use.
        g_glMergeGx.fetch_add((unsigned long long)gx * (unsigned long long)gy,
                              std::memory_order_relaxed);
        g_glMergeProg = s_prog;
        g_glMergeVram = g->m_vram;
        g_glMergeArgs = s_args;
        g_glMergeTex  = texBuf;
        ++g_glSpriteDispatched;
        if (s_glTime)
        {
            g_glFramePx.fetch_add(
                (unsigned long long)(rect.x1 - rect.x0 + 1) * (unsigned long long)(rect.y1 - rect.y0 + 1),
                std::memory_order_relaxed);
            g_glFrameDisp.fetch_add(1ull, std::memory_order_relaxed);
        }
        return kGlSprDispatched;
    }

    rlEnableShader(s_prog);
    rlBindShaderBuffer(g->m_vram, 0);
    rlBindShaderBuffer(s_args, 1);
    rlBindShaderBuffer(texBuf, 2);
    rlComputeShaderDispatch(gx, gy, 1u);
    rlDisableShader();
    ++g_glSpriteDispatched;
    // Sprites overlap. Without a barrier between consecutive dispatches the next one may read
    // this one's destination before it lands, which is the whole reason ReadBackVram grew a
    // barrier in 12.2394 -- the same hazard, one level earlier.
    //
    // ===== PLAN 12.2550: TWO TIMING KNOBS THAT DELIBERATELY BREAK CORRECTNESS =====
    // 12.2549 measured a ~75 us/dispatch FIXED cost that is IDENTICAL with per-dispatch glFinish
    // and with one sync per frame. Removing 99.6% of the syncs moved the fixed cost by ~0%, so it
    // is not sync latency. Two candidates remain, and they need different fixes:
    //   (a) this barrier serialises the GPU, so no two sprite dispatches ever overlap and a frame
    //       of 85 dispatches costs 85 drain-refills. Fix = hazard-aware barrier batching.
    //   (b) the per-dispatch CPU-side work -- a 156-byte glBufferSubData into an SSBO the GPU may
    //       still be reading, plus shader enable + 3 SSBO binds + disable. Fix = one args ARRAY
    //       uploaded once per frame and a single dispatch indexed by sprite.
    // NOLERP taught the lesson these knobs are built to obey: a probe that also changes what is
    // COMPUTED cannot be quoted as a cost. Both of these change what is computed -- NOBARRIER
    // races, NOARGS renders with stale args -- so the ONLY admissible reading is the timing, and
    // any clean%/vramHash from a run with either knob set is meaningless by construction.
    static const bool s_noBarrier = []() {
        const char *e = std::getenv("PS2X_GLNOBARRIER");
        return e != nullptr && e[0] != '0';
    }();
    if (!s_noBarrier) GsGlBarrier();

    if (s_glTime)
    {
        // ===== PLAN 12.2538: THE BARRIER IS NOT A SYNC =====
        // 12.2537 timed this window and read 0.0 ns/px at 0.1 us/dispatch across 40,000
        // dispatches -- 0.002 s of wall for 410 MILLION rect pixels. That is not a fast GPU, it is
        // a clock measuring how long glDispatchCompute takes to ENQUEUE. GsGlBarrier is
        // glMemoryBarrier (:50-52), which orders subsequent access to the SSBO and returns
        // immediately; rlComputeShaderDispatch is glDispatchCompute "and NOTHING ELSE" (:3277).
        // Nothing in the window ever waited for the GPU.
        //
        // glFinish blocks until every issued command completes. That makes the measurement
        // maximally pessimistic -- it serialises the pipeline per sprite, which a real renderer
        // never would -- and that is the point: it is a go/no-go upper bound.
        // 12.2540: a null glad_glFinish must not silently revert to ENQUEUE timing while printing
        // the same plausible format -- that is how 12.2537's 0.0 ns/px happened. glFinish is GL 1.0
        // and on Windows wglGetProcAddress returns NULL for 1.0/1.1 entry points, so this is a real
        // possibility that depends on the loader's opengl32.dll fallback. Refuse, loudly.
        // 12.2549: when the frame-level timer owns the sync, a per-dispatch glFinish would
        // destroy the very overlap being measured.
        static const bool s_frameSync = []() {
            const char *e = std::getenv("PS2X_GLSYNC_FRAME");
            return e != nullptr && e[0] != '0';
        }();
        if (s_frameSync)
        {
            // Accumulate only the work; the caller times the frame and syncs once.
            g_glFramePx.fetch_add(
                (unsigned long long)(rect.x1 - rect.x0 + 1) * (unsigned long long)(rect.y1 - rect.y0 + 1),
                std::memory_order_relaxed);
            g_glFrameDisp.fetch_add(1ull, std::memory_order_relaxed);
            return kGlSprDispatched;
        }
        if (glad_glFinish == nullptr)
        {
            static bool told = false;
            if (!told)
            {
                told = true;
                std::fprintf(stderr, "[gltime] FATAL: glad_glFinish is NULL -- no synchronisation is"
                                     " possible, so every figure below would be ENQUEUE time."
                                     " PS2X_GLTIME is disabled for this run.%c", 10);
                std::fflush(stderr);
            }
            return kGlSprDispatched;
        }
        glad_glFinish();
        static std::atomic<unsigned long long> s_ns{0ull}, s_px{0ull}, s_n{0ull};
        static std::atomic<unsigned long long> s_wns{0ull}, s_wpx{0ull};   // 12.2540: per window
        static std::atomic<unsigned long long> s_minNs{~0ull}, s_alias{0ull};
        // 12.2540: four rect-area buckets. If us/dispatch is FLAT across them the figure is pure
        // synchronisation latency and says nothing per-pixel; if it RISES, the rasteriser is
        // showing through and the marginal cost is the slope between the top buckets.
        static std::atomic<unsigned long long> s_bn[4] = {}, s_bns[4] = {}, s_bpx[4] = {};

        const unsigned long long dns = (unsigned long long)
            std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - t0).count();
        // 12.2540: GlSpriteRect is INCLUSIVE (:577, built at :622) and this dropped the +1 on both
        // axes. That undercounts every sprite by ~2-8%, and worse, a single-scanline sprite
        // (y1==y0) contributed ZERO pixels while contributing a full glFinish window to the
        // numerator -- inflating ns/px with no floor. The CPU's g_pixCount bumps once per
        // WritePixel over the inclusive rect, so +1 is also what makes the two denominators the
        // same quantity; [eligcfg] and the harness both already use (|dx|+1)*(|dy|+1).
        const unsigned long long dpx =
            (unsigned long long)(rect.x1 - rect.x0 + 1) * (unsigned long long)(rect.y1 - rect.y0 + 1);
        s_ns.fetch_add(dns, std::memory_order_relaxed);
        s_px.fetch_add(dpx, std::memory_order_relaxed);
        s_wns.fetch_add(dns, std::memory_order_relaxed);
        s_wpx.fetch_add(dpx, std::memory_order_relaxed);
        // 12.2540: an aliasing dispatch first does a 4 MB rlCopyShaderBuffer (:2190). That is
        // enqueued BEFORE t0, but glFinish drains everything outstanding, so its cost lands inside
        // THIS window. Counted so such runs are reported as a separate population rather than
        // averaged in. Dormant while PS2X_SPRALIAS ships off, live the moment it is turned on.
        if (texBuf != g->m_vram) s_alias.fetch_add(1ull, std::memory_order_relaxed);
        { unsigned long long m = s_minNs.load(std::memory_order_relaxed);
          while (dns < m && !s_minNs.compare_exchange_weak(m, dns, std::memory_order_relaxed)) {} }
        const unsigned b = (dpx < 1000ull) ? 0u : (dpx < 10000ull) ? 1u
                         : (dpx < 100000ull) ? 2u : 3u;
        s_bn[b].fetch_add(1ull, std::memory_order_relaxed);
        s_bns[b].fetch_add(dns, std::memory_order_relaxed);
        s_bpx[b].fetch_add(dpx, std::memory_order_relaxed);

        const unsigned long long k = s_n.fetch_add(1ull, std::memory_order_relaxed) + 1ull;
        if ((k % 2000ull) == 0ull)
        {
            // 12.2540: WINDOW first, lifetime second. The previous form re-divided the cumulative
            // sum on every line, so warm-up was folded into every subsequent report and
            // convergence was invisible -- 12.1190's trap, quoted verbatim in
            // gs_cpu_backend.cpp:6851 and still in the project memory as a standing rule.
            const unsigned long long wns = s_wns.exchange(0ull, std::memory_order_relaxed);
            const unsigned long long wpx = s_wpx.exchange(0ull, std::memory_order_relaxed);
            const unsigned long long ns = s_ns.load(), px = s_px.load();
            const unsigned long long mn = s_minNs.load();
            // "inWindow", NOT "wall": this is the SUM of per-dispatch windows. It excludes every
            // CPU primitive and every 4 MB handover, so comparing it to a frame time is a 100x
            // error. It answers "is the KERNEL fast enough to justify a GPU backend", nothing else.
            std::fprintf(stderr,
                "[gltime] disp=%llu alias=%llu | WINDOW %.1f ns/px %.1f us/disp | LIFETIME %.1f ns/px"
                " %.1f us/disp inWindow=%.3f s | min=%.1f us/disp  (glFinish-serialised per sprite)%c",
                k, (unsigned long long)s_alias.load(),
                wpx ? (double)wns / (double)wpx : 0.0, (double)wns / 2000.0 / 1000.0,
                px ? (double)ns / (double)px : 0.0, (double)ns / (double)k / 1000.0,
                (double)ns / 1e9, (double)mn / 1000.0, 10);
            std::fprintf(stderr, "[gltime] buckets(px):");
            static const char *kB[4] = {"<1k", "1k-10k", "10k-100k", ">100k"};
            for (unsigned i = 0u; i < 4u; ++i)
            {
                const unsigned long long bn = s_bn[i].load(), bns = s_bns[i].load(),
                                         bpx = s_bpx[i].load();
                if (bn) std::fprintf(stderr, "  %s: n=%llu %.1f us/disp %.2f ns/px", kB[i],
                                     bn, (double)bns / (double)bn / 1000.0,
                                     bpx ? (double)bns / (double)bpx : 0.0);
            }
            std::fprintf(stderr, "%c", 10);
            std::fflush(stderr);
        }
    }
    return kGlSprDispatched;
}


// ===== PLAN 12.2431: PROVING BINDING 2 IS LOAD-BEARING =====
// 12.2424 added a third SSBO so an aliasing sprite could sample a snapshot instead of the buffer
// it writes, and 12.2429 recorded the hole: all 62 textured arms bind buffer 2 to the SAME buffer
// as binding 0, and no mutant targets `texWord`. A mutation rewriting `texWord` -> `word` is
// undetectable by construction in every existing arm, and the only runs that exercise the feature
// (aOn, al1) both diverge. The feature has zero positive evidence.
//
// The construction that fixes it: make the two buffers DIFFER in the texture region.
//
//   A = the ordinary seed.
//   B = A with the texture and palette region overwritten by a different pattern.
//   want = CPU DrawSprite run on B      -- so the oracle samples B's texels
//          ...then B's texture region restored to A's bytes, because the sprite never writes
//          there and that is the only region where the two seeds were made to differ.
//   got  = GPU dispatch with binding 0 = A and binding 2 = B.
//
// A shader that samples binding 2 produces `want`. A shader that samples binding 0 samples A,
// gets different texels, and fails. The comparison stays a whole-4 MB byte compare -- nothing is
// masked out, because the restore makes the two expectations identical everywhere the sprite did
// not write.
//
// The texture base is placed at 2 MB, clear of any framebuffer row this test draws, so these arms
// are NOT aliasing arms -- they test the plumbing, not the semantics. The semantics of a genuinely
// self-referential copy remain untested against any oracle, which is why PS2X_SPRALIAS still ships
// off (12.2425).
bool GlGsSelfTestSpriteBind2()
{
    if (rlGetVersion() != RL_OPENGL_43) return false;

    static const struct { const char *nm, *from, *to; } kMut[] = {
        { "CT32 tap reads binding 0",
          "  return texWord[addrCT32(uint(uTbpI), uint(uTbwI), wx, wy)];",
          "  return word[addrCT32(uint(uTbpI), uint(uTbwI), wx, wy)];" },
        { "CLUT reads binding 0",
          "  return texWord[addrCT32(uint(uCbpI), 1u, si & 15u, si >> 4u)];",
          "  return word[addrCT32(uint(uCbpI), 1u, si & 15u, si >> 4u)];" },
        { "T8 index reads binding 0",
          "    return clutOf((texWord[a >> 2u] >> ((a & 3u) * 8u)) & 0xFFu);",
          "    return clutOf((word[a >> 2u] >> ((a & 3u) * 8u)) & 0xFFu);" },
    };
    const int mut = []() -> int {
        const char *e = std::getenv("PS2X_BIND2MUT");
        if (e == nullptr || e[0] == 0 || e[0] == '0') return 0;
        return std::atoi(e);
    }();

    std::string src = GlSpriteKernelSrc(false);
    if (mut != 0)
    {
        const int n = (int)(sizeof(kMut) / sizeof(kMut[0]));
        if (mut < 1 || mut > n)
        { std::fprintf(stderr, "[glgs] bind2 INVALID: PS2X_BIND2MUT=%d not in 1..%d%c", mut, n, 10);
          std::fflush(stderr); return false; }
        if (src.find(kMut[mut - 1].from) == std::string::npos)
        { std::fprintf(stderr,
              "[glgs] bind2 INVALID: mutant %d (%s) did not apply -- NO INFORMATION%c",
              mut, kMut[mut - 1].nm, 10); std::fflush(stderr); return false; }
        src.replace(src.find(kMut[mut - 1].from), std::strlen(kMut[mut - 1].from), kMut[mut - 1].to);
        std::fprintf(stderr,
            "[glgs] bind2 MUTANT %d ACTIVE: %s -- at least one arm MUST fail%c",
            mut, kMut[mut - 1].nm, 10);
    }

    const unsigned int prog =
        rlLoadComputeShaderProgram(rlCompileShader(src.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    { std::fprintf(stderr, "[glgs] bind2 FAILED: kernel would not compile%c", 10);
      std::fflush(stderr); return false; }

    // texture at 2 MB (block 8192), palette just above it; a 640x448 CT32 framebuffer at FBP 0
    // ends at 1,146,880 bytes, so nothing this test draws reaches either.
    const uint32_t kTbp = 8192u, kCbp = 8704u;
    const uint32_t kRegionLo = 2u * 1024u * 1024u;
    const uint32_t kRegionHi = 3u * 1024u * 1024u;

    struct Arm { const char *nm; uint32_t psm, tw, th, lin; };
    static const Arm kArms[] = {
        { "CT32 bilinear", 0u,  32u, 24u, 1u },
        { "CT32 nearest",  0u,  32u, 24u, 0u },
        { "T8 bilinear",  19u,  32u, 24u, 1u },
        { "T4 bilinear",  20u,  32u, 24u, 1u },
        { "T8H bilinear", 27u,  32u, 24u, 1u },
    };

    unsigned int passed = 0u, ran = 0u, inert = 0u;
    for (const Arm &arm : kArms)
    {
        GSPrimitiveBatch batch{};
        batch.vertexCount = 2u;
        batch.state.prim.type = GS_PRIM_SPRITE;
        batch.state.prim.tme = true;
        batch.state.prim.fst = true;
        batch.state.context.frame.fbw = 10u;
        batch.state.context.scissor.x1 = 639u;
        batch.state.context.scissor.y1 = 447u;
        batch.state.context.zbuf.zbp = 160u;
        batch.state.context.zbuf.psm = 49u;
        batch.state.context.zbuf.zmask = true;
        batch.state.context.tex0.tbp0 = kTbp;
        batch.state.context.tex0.tbw = 16u;
        batch.state.context.tex0.psm = (uint8_t)arm.psm;
        batch.state.context.tex0.tcc = 1u;
        batch.state.context.tex0.cbp = kCbp;
        batch.state.textureWidth = (uint16_t)arm.tw;
        batch.state.textureHeight = (uint16_t)arm.th;
        batch.state.linearFilter = (arm.lin != 0u);
        batch.state.context.clamp = 1ull | (1ull << 2);          // CLAMP / CLAMP
        batch.vertices[0].x = 40.0f; batch.vertices[0].y = 20.0f;
        batch.vertices[1].x = 72.0f; batch.vertices[1].y = 44.0f;
        batch.vertices[1].u = 512u; batch.vertices[1].v = 384u;
        batch.vertices[1].r = 0x90u; batch.vertices[1].g = 0x60u;
        batch.vertices[1].b = 0xC0u; batch.vertices[1].a = 0x70u;

        std::vector<uint8_t> seedA, seedB(kVramBytes);
        if (!GlSeedVram(seedA)) { rlUnloadShaderProgram(prog); return false; }
        seedB = seedA;
        // B differs from A ONLY in the texture/palette region
        for (uint32_t i = kRegionLo; i < kRegionHi; ++i)
            seedB[i] = (uint8_t)((i * 40503u) >> 5) ^ 0x5Au;

        std::vector<uint8_t> want(seedB);
        GSCpuBackend::TestDrawSpriteLive(want.data(), kVramBytes, batch);
        // the sprite never writes the texture region, so restoring it to A's bytes makes `want`
        // and the GPU's buffer agree everywhere except where the draw landed
        std::memcpy(want.data() + kRegionLo, seedA.data() + kRegionLo, kRegionHi - kRegionLo);

        const GlSpriteRect rect = GlSpriteRectOf(batch);
        if (!rect.draws) { ++inert; continue; }

        const unsigned int vbuf = rlLoadShaderBuffer(kVramBytes, (void *)seedA.data(),
                                                    RL_DYNAMIC_COPY);
        const unsigned int tbuf = rlLoadShaderBuffer(kVramBytes, (void *)seedB.data(),
                                                    RL_DYNAMIC_COPY);
        if (vbuf == 0u || tbuf == 0u) { rlUnloadShaderProgram(prog); return false; }

        const int32_t col = (int32_t)((uint32_t)batch.vertices[1].r
                          | ((uint32_t)batch.vertices[1].g << 8)
                          | ((uint32_t)batch.vertices[1].b << 16)
                          | ((uint32_t)batch.vertices[1].a << 24));
        const int32_t args[40] = {   // 12.3271: +CSA
            rect.x0, rect.y0, rect.x1, rect.y1, rect.ux0, rect.uy0, rect.spanX, rect.spanY,
            0, 0, 32, 24,
            0, 10, 0, (int32_t)kTbp, 16, (int32_t)arm.tw, (int32_t)arm.th,
            1, 1, (int32_t)arm.lin, col, 1, (int32_t)arm.psm, (int32_t)kCbp,
            0, 1, 1, (int32_t)(160u << 5), 49, 0, 0, 0, 0, 0, 0, 0, 1, 0 };
        const unsigned int abuf = rlLoadShaderBuffer(sizeof(args), (void *)args, RL_DYNAMIC_COPY);

        rlEnableShader(prog);
        rlBindShaderBuffer(vbuf, 0);
        rlBindShaderBuffer(abuf, 1);
        rlBindShaderBuffer(tbuf, 2);          // <-- the point of the whole arm
        rlComputeShaderDispatch((unsigned int)(rect.x1 - rect.x0 + 8) / 8u,
                                (unsigned int)(rect.y1 - rect.y0 + 8) / 8u, 1u);
        rlDisableShader();
        GsGlBarrier();

        std::vector<uint8_t> got(kVramBytes);
        rlReadShaderBuffer(vbuf, got.data(), kVramBytes, 0);
        rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(tbuf); rlUnloadShaderBuffer(abuf);

        uint64_t oracleWrote = 0ull;
        for (uint32_t i = 0u; i < kVramBytes; ++i) if (want[i] != seedA[i]) ++oracleWrote;
        if (oracleWrote == 0ull)
        {
            std::fprintf(stderr,
                "[glgs] bind2 arm INERT: %-14s oracle wrote 0 bytes%c", arm.nm, 10);
            ++inert; continue;
        }

        uint64_t bad = 0ull; uint32_t firstAt = 0xFFFFFFFFu;
        for (uint32_t i = 0u; i < kVramBytes; ++i)
            if (got[i] != want[i]) { if (firstAt == 0xFFFFFFFFu) firstAt = i; ++bad; }
        ++ran;
        if (bad == 0ull)
        {
            ++passed;
            std::fprintf(stderr,
                "[glgs] bind2 arm %-14s OK   psm=%-2u lin=%u  oracle wrote %llu B"
                "  (texels came from binding 2)%c",
                arm.nm, arm.psm, arm.lin, (unsigned long long)oracleWrote, 10);
        }
        else
        {
            std::fprintf(stderr,
                "[glgs] bind2 arm %-14s FAIL %llu of %llu bytes, first at 0x%06X%c",
                arm.nm, (unsigned long long)bad, (unsigned long long)oracleWrote, firstAt, 10);
        }
    }

    rlUnloadShaderProgram(prog);
    const bool ok = (ran > 0u) && (passed == ran) && (inert == 0u);
    std::fprintf(stderr,
        "[glgs] sprite BINDING-2: %u/%u arms sample the texture buffer, not the framebuffer%s%s%c",
        passed, ran, inert ? "  ** SOME ARMS WERE INERT **" : "",
        (mut != 0 && ran > 0u && passed == ran)
            ? "  ** MUTANT ACTIVE AND NO ARM FAILED -- THE TEST IS BLIND **" : "", 10);
    std::fflush(stderr);
    return ok;
}



// ===== PLAN 12.2458: THE TRIANGLE COVERAGE RULE -- NOT kRasterGlsl's =====
// Tristrips are 2.6% of batches and 43.4% of field-scene pixels, and every triangle this game
// draws is a TRISTRIP (no TRIANGLE, no TRIFAN in any census).
//
// The obvious move is to reuse kRasterGlsl, which GlGsSelfTestRaster validates 8 ways. It would be
// wrong. kRasterGlsl implements the GS TOP-LEFT rule -- exactly-zero edges included only on top and
// left edges, watertight, no double coverage -- and evaluates at integer lattice points. The CPU
// does neither (gs_cpu_backend.cpp:7593-7612): it computes NORMALISED barycentrics in float at the
// pixel centre (x+0.5, y+0.5) and accepts when all three are >= -1e-4. Consequences that must be
// reproduced rather than improved on:
//   * no top-left rule, so a shared edge is covered TWICE -- and with ABE=1 on nearly every
//     triangle class in this game, that is double-blending, not just redundancy;
//   * the epsilon is applied to the NORMALISED weight, so it dilates the triangle outward by
//     1e-4 * (2*area)/edge_length -- negligible for large triangles, relatively large for slivers,
//     and [jointdens] says ~69% of this game's triangles clip to a 1x1 bbox;
//   * w2 is derived as 1 - w0 - w1, not from a third edge function, so its rounding differs;
//   * degeneracy is a BAND (|2*area| < 0.001), not an exact zero.
// Transcribing kRasterGlsl would change what the port renders. This transcribes the CPU.
//
// Vertices keep their 1/16 fraction here, unlike the sprite path which truncates to int -- the
// frontend already divided by 16 into a float, and DrawTriangle never truncates it.
struct GlTriRect
{
    bool draws = false;
    int x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    float fx[3] = {0, 0, 0}, fy[3] = {0, 0, 0};
};

static GlTriRect GlTriRectOf(const GSPrimitiveBatch &batch)
{
    GlTriRect r;
    const GSContext &ctx = batch.state.context;
    const int ofx = (int)ctx.xyoffset.ofx >> 4;
    const int ofy = (int)ctx.xyoffset.ofy >> 4;
    for (int i = 0; i < 3; ++i)
    {
        r.fx[i] = batch.vertices[i].x - (float)ofx;
        r.fy[i] = batch.vertices[i].y - (float)ofy;
    }
    const float denom = (r.fy[1] - r.fy[2]) * (r.fx[0] - r.fx[2])
                      + (r.fx[2] - r.fx[1]) * (r.fy[0] - r.fy[2]);
    if (std::fabs(denom) < 0.001f) return r;          // degenerate BAND, not an exact zero

    float mnx = r.fx[0], mxx = r.fx[0], mny = r.fy[0], mxy = r.fy[0];
    for (int i = 1; i < 3; ++i)
    {
        if (r.fx[i] < mnx) mnx = r.fx[i];
        if (r.fx[i] > mxx) mxx = r.fx[i];
        if (r.fy[i] < mny) mny = r.fy[i];
        if (r.fy[i] > mxy) mxy = r.fy[i];
    }
    int minX = (int)std::floor(mnx), maxX = (int)std::ceil(mxx);
    int minY = (int)std::floor(mny), maxY = (int)std::ceil(mxy);
    auto cl = [](int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); };
    const int sx0 = (int)ctx.scissor.x0, sx1 = (int)ctx.scissor.x1;
    const int sy0 = (int)ctx.scissor.y0, sy1 = (int)ctx.scissor.y1;
    // 12.2458: the CPU clamps each bound INDEPENDENTLY and has NO fully-off-screen early-out, so a
    // triangle entirely left of the scissor collapses to a one-column run that the edge test then
    // rejects. Reproduced -- an early-out here would be a behaviour change, not an optimisation.
    r.x0 = cl(minX, sx0, sx1); r.x1 = cl(maxX, sx0, sx1);
    r.y0 = cl(minY, sy0, sy1); r.y1 = cl(maxY, sy0, sy1);
    r.draws = true;
    return r;
}

// 12.2598: THE TRIANGLE KERNEL, behind one builder -- the same move 12.2576 made for sprites and
// for the same reason: the swizzle tables inside it are transcribed hardware permutations and a
// second copy is a copy that drifts. `vulkan` selects the dialect and nothing else.
//
// ⚠ Binding 2 is Fargs (FLOATS) here, not Tex as in the sprite kernel, so the two kernels do NOT
// share a descriptor set layout. That is a fact about the kernels, not an oversight to unify away.
//
// ⚠ AND THIS KERNEL IS INCOMPLETE, per 12.2592: no ROP tail (no blend -- one live state covers
// 4,314,240 px with abe=1 -- no alpha test, FBMSK, FBA, DATE, fog) and no indexed texture formats.
// It covers coverage + Gouraud + CT32 texture + Z. Extending it is 12.2597's top priority, since
// CPU tri-strip rasterisation is 98%% of the measured frame.
std::string GlTriKernelSrc(bool vulkan)
{
    const char *ver = vulkan ? "#version 450" : "#version 430";
    const char *b0 = vulkan ? "layout(std430, set = 0, binding = 0) buffer Vram { uint word[]; };"
                            : "layout(std430, binding = 0) buffer Vram { uint word[]; };";
    const char *b1 = vulkan ? "layout(std430, set = 0, binding = 1) buffer Args { int arg[]; };"
                            : "layout(std430, binding = 1) buffer Args { int arg[]; };";
    const char *b2 = vulkan ? "layout(std430, set = 0, binding = 2) buffer Fargs { float farg[]; };"
                            : "layout(std430, binding = 2) buffer Fargs { float farg[]; };";
    return std::string(ver) + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        b0 + char(10) +
        b1 + char(10) +
        b2 + char(10) +
        // 12.2711: the indexed address helpers, composed rather than re-derived -- the same
        // validated strings the sprite kernel uses (GlGsSelfTestIndexed covers them).
        kSwizzleGlsl + char(10) + kSwizzleZ24Glsl + char(10) + kSwizzleZ16Glsl + char(10) +
        kSwizzleP8Glsl + char(10) + kSwizzleP4Glsl + char(10) +
        "#define uX0 arg[0]" + char(10) + "#define uY0 arg[1]" + char(10) +
        "#define uX1 arg[2]" + char(10) + "#define uY1 arg[3]" + char(10) +
        "#define uFbI arg[4]" + char(10) + "#define uBwI arg[5]" + char(10) +
        "#define uColI arg[6]" + char(10) + "#define uFpsmI arg[7]" + char(10) +
        "#define uIipI arg[8]" + char(10) +
        "#define uR0 arg[9]"  + char(10) + "#define uG0 arg[10]" + char(10) +
        "#define uB0 arg[11]" + char(10) + "#define uA0 arg[12]" + char(10) +
        "#define uR1 arg[13]" + char(10) + "#define uG1 arg[14]" + char(10) +
        "#define uB1 arg[15]" + char(10) + "#define uA1 arg[16]" + char(10) +
        "#define uR2 arg[17]" + char(10) + "#define uG2 arg[18]" + char(10) +
        "#define uB2 arg[19]" + char(10) + "#define uA2 arg[20]" + char(10) +
        "#define uZbI   arg[21]" + char(10) + "#define uZpsmI arg[22]" + char(10) +
        "#define uZmskI arg[23]" + char(10) + "#define uZtstI arg[24]" + char(10) +
        "#define uTmeI  arg[25]" + char(10) + "#define uFstI  arg[26]" + char(10) +
        "#define uTbpI  arg[27]" + char(10) + "#define uTbwI  arg[28]" + char(10) +
        "#define uTwI   arg[29]" + char(10) + "#define uThI   arg[30]" + char(10) +
        "#define uWrapUI arg[31]" + char(10) + "#define uWrapVI arg[32]" + char(10) +
        "#define uTccI  arg[33]" + char(10) + "#define uZteI arg[34]" + char(10) +
        // 12.2606: the ten uniforms kRopGlsl reads that this kernel never had. Appended at
        // arg[35..44] so every existing slot keeps its index -- the packer's 35 entries and the
        // self-test's args[35] array both address by position.
        "#define uAlphaI  arg[35]" + char(10) +
        "#define uBlendI  arg[36]" + char(10) +
        "#define uFbmskI  arg[37]" + char(10) +
        "#define uFbaI    arg[38]" + char(10) +
        "#define uDateI   arg[39]" + char(10) +
        "#define uFogI    arg[40]" + char(10) +
        "#define uFogColI arg[41]" + char(10) +
        "#define uZvalI   arg[42]" + char(10) +
        "#define uPsmI    arg[43]" + char(10) +
        "#define uCbpI    arg[44]" + char(10) +
        "#define uCsaI    arg[45]" + char(10) +   // 12.3268

        "#define ROP_ZC_PROVIDED 1" + char(10) +
                // 12.2606a: kRopGlsl calls pickC() for the blend operand selectors, and only the SPRITE
        // kernel defined it -- 15 compile errors from one missing function, the float/int ones
        // cascading from the unresolved call rather than being separate faults. Defined here in
        // the same words rather than moved into kRopGlsl, because moving it would change the
        // sprite kernel's text and cost the 34 arms their status as an unchanged regression test
        // of this merge.
        "int pickC(uint sel, int cs, int cd) {" + char(10) +
        "  return (sel == 0u) ? cs : ((sel == 1u) ? cd : 0);" + char(10) +
        "}" + char(10) +
        "void main() {" + char(10) +
        "  int x = uX0 + int(gl_GlobalInvocationID.x);" + char(10) +
        "  int y = uY0 + int(gl_GlobalInvocationID.y);" + char(10) +
        "  if (x > uX1 || y > uY1) return;" + char(10) +
        "  float fx0 = farg[0], fy0 = farg[1];" + char(10) +
        "  float fx1 = farg[2], fy1 = farg[3];" + char(10) +
        "  float fx2 = farg[4], fy2 = farg[5];" + char(10) +
        "  float winding = farg[6], invAbs = farg[7];" + char(10) +
        "  float z0 = farg[8], z1 = farg[9], z2 = farg[10];" + char(10) +
        "  float u0 = farg[11], v0t = farg[12];" + char(10) +
        "  float u1 = farg[13], v1t = farg[14];" + char(10) +
        "  float u2 = farg[15], v2t = farg[16];" + char(10) +
        "  float q0 = farg[17], q1 = farg[18], q2 = farg[19];" + char(10) +
        // the CPU's expression, term for term and in the same association order -- a reassociated
        // float expression is a different function
        "  float px = float(x) + 0.5;" + char(10) +
        "  float py = float(y) + 0.5;" + char(10) +
        // ===== PLAN 12.2461: `precise`, OR THE COMPILER WRITES A DIFFERENT FUNCTION =====
        // The coverage arms passed and the Gouraud arms failed on ~0.4% of pixels. Coverage
        // compares against -1e-4 and tolerates a unit in the last place; colour multiplies a
        // weight by up to 255 and TRUNCATES, so one ULP flips whichever pixels sit against a
        // truncation boundary -- which is exactly a fraction of a percent.
        //
        // GLSL permits the compiler to contract `a*b + c*d` into an FMA and to reassociate; MSVC
        // under the default /fp:precise does neither. Same source text, different function. The
        // `precise` qualifier forbids both, and it has to be on every variable whose value the CPU
        // computes in a fixed order -- marking only the last one leaves the intermediates free.
        "  precise float w0 = (((fy1 - fy2) * (px - fx2) + (fx2 - fx1) * (py - fy2)) * winding) * invAbs;" +
        char(10) +
        "  precise float w1 = (((fy2 - fy0) * (px - fx2) + (fx0 - fx2) * (py - fy2)) * winding) * invAbs;" +
        char(10) +
        "  precise float w2 = 1.0 - w0 - w1;" + char(10) +
        "  if (w0 < -1.0e-4 || w1 < -1.0e-4 || w2 < -1.0e-4) return;" + char(10) +
        // ===== PLAN 12.2460: GOURAUD =====
        // gs_cpu_backend.cpp:7619-7622. The products are uint8 -> float times a float weight,
        // summed in float, then `static_cast<int>` -- which TRUNCATES TOWARD ZERO, with no +0.5 --
        // and only then clamped to 0..255. Rounding instead of truncating is a plausible-looking
        // off-by-one on a large fraction of pixels, and it is the difference between a port and an
        // improvement. GLSL `int()` truncates toward zero too, so the spelling carries over.
        //
        // IIP=0 takes vertices[2]'s colour whole (:7624-7630) -- the LAST vertex, which for a
        // TRISTRIP is the newest one, matching the GS provoking vertex.
        // ===== PLAN 12.2469: TEXCOORDS, BOTH PATHS =====
        // Sprites divide S by Q ONCE PER VERTEX and interpolate the result. A triangle does not:
        // S, T and Q are each interpolated linearly in screen space and the divide happens PER
        // PIXEL inside SampleTexture (gs_cpu_backend.cpp:7649-7651 then :6111-6113). That is what
        // makes triangle texturing perspective-correct and sprite texturing affine, and it is the
        // one place the two primitives genuinely differ rather than merely being spelled
        // differently.
        //
        // FST=1 interpolates the raw 12.4 UV registers in float and truncates to uint16 -- so
        // sub-texel precision survives and a negative result WRAPS rather than clamping
        // (:7638-7639). The sprite path shifts >>4 first and loses the fraction; the triangle path
        // does not. Both are implemented because the censuses disagree about which this game uses
        // and never ran in the same process (12.2459).
        //
        // fabsQ (:162-165) returns q unchanged when |q| > 1e-8 and 1.0 otherwise -- it is a divide
        // guard, NOT an absolute value, and it preserves sign. Reading the name instead of the
        // body would silently mirror every perspective-corrected texture.
        "  uint texel = 0u;" + char(10) +
        "  if (uTmeI == 1) {" + char(10) +
        // 12.2729: `is`/`it`/`iq` are `precise`, but the expression that CONSUMES them is not --
        // so the GPU compiler is free to contract or reassociate `is * invQ * float(uTwI)` even
        // though every input was computed exactly. The CPU side was tested at /fp:precise with no
        // change (12.2727), which leaves the GPU's own contraction as the last asymmetry. One
        // qualifier is the whole test.
        "    float tuf, tvf;" + char(10) +
        "    if (uFstI == 1) {" + char(10) +
        "      precise float iu = float(u0) * w0 + float(u1) * w1 + float(u2) * w2;" + char(10) +
        "      precise float iv = float(v0t) * w0 + float(v1t) * w1 + float(v2t) * w2;" + char(10) +
        "      tuf = float(uint(int(iu)) & 0xFFFFu) / 16.0;" + char(10) +
        "      tvf = float(uint(int(iv)) & 0xFFFFu) / 16.0;" + char(10) +
        "    } else {" + char(10) +
        // ===== 12.2721: DOUBLE WAS TESTED HERE AND IS WORSE =====
        // Moving is/it/iq and the divide to double took the four STQ arms from 13/19/13/17
        // diverging bytes to 61/78/88/78 -- i.e. AWAY from the CPU. The CPU sampler is float
        // (`gs_cpu_backend.cpp:6571`: `const float invQ = 1.0f / fabsQ(q);` then
        // `s * invQ * texW`), so float here is the closer match and the residual difference is
        // NOT precision in the divide. Kept in float, deliberately, with the experiment recorded
        // so nobody repeats it.
        "      precise float is = u0 * w0 + u1 * w1 + u2 * w2;" + char(10) +
        "      precise float it = v0t * w0 + v1t * w1 + v2t * w2;" + char(10) +
        "      precise float iq = q0 * w0 + q1 * w1 + q2 * w2;" + char(10) +
        "      float qg = (abs(iq) > 1.0e-8) ? iq : 1.0;" + char(10) +
        "      float invQ = 1.0 / qg;" + char(10) +
        "      tuf = is * invQ * float(uTwI);" + char(10) +
        "      tvf = it * invQ * float(uThI);" + char(10) +
        "    }" + char(10) +
        "    int tx = int(tuf), ty = int(tvf);" + char(10) +
        "    int wx = (uWrapUI == 0) ? int(uint(tx) & uint(uTwI - 1)) : clamp(tx, 0, uTwI - 1);" +
        char(10) +
        "    int wy = (uWrapVI == 0) ? int(uint(ty) & uint(uThI - 1)) : clamp(ty, 0, uThI - 1);" +
        char(10) +
        // ===== 12.2711: INDEXED TEXTURE FORMATS IN THE TRIANGLE KERNEL =====
        // arg[43] (tex0.psm) and arg[44] (tex0.cbp) have been packed by GsPackTriangleArgs and
        // DECLARED by this kernel since it was written, and never read -- the sampler always did
        // addrCT32. 12.2708/12.2710 measured 99.4% of field triangles refused for exactly this.
        // Ported from the sprite kernel's tap() rather than re-derived; the CSM1 bit-3/4 swap is
        // applied for EVERY index including CSA=0, which its own comment records as a real bug
        // caught once. This kernel binds VRAM at binding 0 as `word`; the sprite kernel has
        // `texWord` for the same buffer.
        "    if (uPsmI == 19) {" + char(10) +
        "      uint ia = addrP8(uint(uTbpI), uint(uTbwI), uint(wx), uint(wy));" + char(10) +
        "      uint ix = (word[ia >> 2u] >> ((ia & 3u) * 8u)) & 0xFFu;" + char(10) +
        "      uint si = (ix & ~0x18u) | ((ix & 0x08u) << 1u) | ((ix & 0x10u) >> 1u);" + char(10) +
        "      texel = word[addrCT32(uint(uCbpI), 1u, si & 15u, si >> 4u)];" + char(10) +
        "    } else if (uPsmI == 20) {" + char(10) +
        "      uint ia = addrP4(uint(uTbpI), uint(uTbwI), uint(wx), uint(wy));" + char(10) +
        "      uint ib = (ia >> 1u) & 0x3FFFFFu;" + char(10) +
        "      uint ix = (word[ib >> 2u] >> (((ib & 3u) * 8u) + ((ia & 1u) * 4u))) & 0x0Fu;" + char(10) +
        "      uint si = (ix & ~0x18u) | ((ix & 0x08u) << 1u) | ((ix & 0x10u) >> 1u);" + char(10) +
        "      texel = word[addrCT32(uint(uCbpI), 1u, si & 15u, si >> 4u)];" + char(10) +
        "    } else if (uPsmI == 27) {" + char(10) +
        "      uint ia = addrCT32(uint(uTbpI), uint(uTbwI), uint(wx), uint(wy));" + char(10) +
        "      uint ix = (word[ia] >> 24u) & 0xFFu;" + char(10) +
        "      uint si = (ix & ~0x18u) | ((ix & 0x08u) << 1u) | ((ix & 0x10u) >> 1u);" + char(10) +
        "      texel = word[addrCT32(uint(uCbpI), 1u, si & 15u, si >> 4u)];" + char(10) +
        "    } else {" + char(10) +
        "      texel = word[addrCT32(uint(uTbpI), uint(uTbwI), uint(wx), uint(wy))];" + char(10) +
        "    }" + char(10) +
        "  }" + char(10) +
        "  int rr, gg, bb, aa;" + char(10) +
        "  if (uIipI == 1) {" + char(10) +
        "    precise float frr = float(uR0) * w0 + float(uR1) * w1 + float(uR2) * w2;" + char(10) +
        "    rr = clamp(int(frr), 0, 255);" +
        char(10) +
        "    precise float fgg = float(uG0) * w0 + float(uG1) * w1 + float(uG2) * w2;" + char(10) +
        "    gg = clamp(int(fgg), 0, 255);" +
        char(10) +
        "    precise float fbb = float(uB0) * w0 + float(uB1) * w1 + float(uB2) * w2;" + char(10) +
        "    bb = clamp(int(fbb), 0, 255);" +
        char(10) +
        "    precise float faa = float(uA0) * w0 + float(uA1) * w1 + float(uA2) * w2;" + char(10) +
        "    aa = clamp(int(faa), 0, 255);" +
        char(10) +
        "  } else {" + char(10) +
        "    rr = uR2; gg = uG2; bb = uB2; aa = uA2;" + char(10) +
        "  }" + char(10) +
        // TFX=MODULATE, exactly as the sprite kernel: (t*v)>>7 and it CLAMPS.
        "  if (uTmeI == 1) {" + char(10) +
        "    int tr = int(texel & 255u), tg = int((texel >> 8u) & 255u);" + char(10) +
        "    int tb = int((texel >> 16u) & 255u), ta = int((texel >> 24u) & 255u);" + char(10) +
        "    int nr = clamp((tr * rr) >> 7, 0, 255);" + char(10) +
        "    int ng = clamp((tg * gg) >> 7, 0, 255);" + char(10) +
        "    int nb = clamp((tb * bb) >> 7, 0, 255);" + char(10) +
        "    int na = (uTccI != 0) ? clamp((ta * aa) >> 7, 0, 255) : aa;" + char(10) +
        "    rr = nr; gg = ng; bb = nb; aa = na;" + char(10) +
        "  }" + char(10) +
        // ===== PLAN 12.2463: DEPTH, WHICH SPRITES NEVER NEEDED =====
        // A sprite carries ONE depth, flat from vertices[1]. A triangle interpolates it, and the
        // CPU accumulates in DOUBLE (gs_cpu_backend.cpp:7614) even though the incoming values are
        // already float-rounded by the frontend -- so the sum has more precision than its terms
        // and a float accumulation here would differ. Then clamp to [0, 2^32-1] and
        // `static_cast<u32>`, which for a non-negative double is floor; :7788-7799 records that a
        // previous `+0.5` round-half-up was removed deliberately.
        "  precise double zi = double(z0) * double(w0) + double(z1) * double(w1)" + char(10) +
        "                    + double(z2) * double(w2);" + char(10) +
        "  double zcd = (zi < 0.0lf) ? 0.0lf : ((zi > 4294967295.0lf) ? 4294967295.0lf : zi);" +
        char(10) +
        "  uint zraw = uint(zcd);" + char(10) +
        // ===== 12.2606: THE SHARED ROP TAIL =====
        // Everything from here down used to be this kernel's own: zmaskBits, the Z address, the Z
        // test, the framebuffer store and the Z write. kRopGlsl declares and does all of it, and
        // adds the two stages 12.2600 measured as 100% of live refusals -- alpha test (78.5%) and
        // blend (21.5%) -- plus FBMSK, FBA, DATE and fog.
        //
        // Only `zrawProvided` crosses the boundary: this kernel interpolates depth in DOUBLE
        // precision, and kRopGlsl masks it. 12.2604 established that letting the shared block
        // derive depth from the flat uZvalI would be wrong here and invisible to a planar arm;
        // 12.2605 built the arm that proves it.
        "  uint zrawProvided = uint(zcd);" + char(10) +
        "  int orr = int(rr), ogg = int(gg), obb = int(bb), oaa = int(aa);" + char(10) +
        kRopGlsl + char(10) +
        "}" + char(10);
}

bool GlGsSelfTestTriangle()
{
    if (rlGetVersion() != RL_OPENGL_43) return false;

    const std::string src = GlTriKernelSrc(false);

    static const struct { const char *nm, *from, *to; } kMut[] = {
        { "top-left rule instead", "if (w0 < -1.0e-4 || w1 < -1.0e-4 || w2 < -1.0e-4) return;",
                                   "if (w0 < 0.0 || w1 < 0.0 || w2 < 0.0) return;" },
        { "sample at pixel corner", "float px = float(x) + 0.5;", "float px = float(x) + 0.0;" },
        // 12.2459: the first spelling was `w2 + 1.0e-3`, and it scored 7/7 -- a nudge three
        // orders of magnitude below a pixel changes coverage on no arm, so the mutant tested
        // nothing. Dropping the w2 clause entirely is the mutation that asks the question the
        // name intended: does the third barycentric participate in coverage at all?
        { "w2 not tested",          "|| w2 < -1.0e-4) return;", ") return;" },
        { "winding ignored",        "* winding) * invAbs;", "* 1.0) * invAbs;" },
        // 12.2460: `int()` truncates toward zero; rounding is the plausible-looking alternative
        // and differs on most interpolated pixels. Only the Gouraud arms can observe it.
        // 12.2462: retargeted -- 12.2461 split this line in two when it added `precise`, and the
        // mutant went stale and reported NO INFORMATION. Third time a mutation string has rotted
        // under an edit to the code it names; the guard catches it every time and the only real
        // defence is running every mutant after every change.
        { "colour rounded not truncated",
          "    rr = clamp(int(frr), 0, 255);", "    rr = clamp(int(frr + 0.5), 0, 255);" },
        { "IIP ignored, always flat", "if (uIipI == 1) {", "if (uIipI == 2) {" },
        // 12.2463: depth mutants. Accumulating in float instead of double is the one a reasonable
        // person would write, and it is wrong -- the CPU's sum carries more precision than its
        // terms.
        // 12.2468: the first spelling left an unbalanced paren and the shader would not compile,
        // so the mutant produced no output at all -- not a pass, not a FAIL, a silent nothing.
        // A mutation that breaks the build is indistinguishable in the log from one that was never
        // run. Rewritten to stay syntactically whole: accumulate the products in float and only
        // then widen, which is the accumulation a reasonable person would write and which the CPU
        // does not do.
        { "z accumulated in float",
          "  precise double zi = double(z0) * double(w0) + double(z1) * double(w1)",
          "  precise double zi = double(z0 * w0 + z1 * w1 + z2 * w2) + 0.0lf * double(w1)" },
        { "z rounded not floored", "uint zraw = uint(zcd);", "uint zraw = uint(zcd + 0.5lf);" },
        // 12.2468: "unclamped" scored 18/18. GLSL leaves uint(negative double) undefined and this
        // driver yields 0 -- the same value the clamp produces -- so removing the clamp changed
        // nothing observable. Clamping to 1 instead of 0 is defined, differs by exactly one depth
        // unit, and is therefore a mutation the arm can actually see.
        { "negative z clamps to 1", "(zi < 0.0lf) ? 0.0lf :", "(zi < 0.0lf) ? 1.0lf :" },
        // 12.2469: texcoord mutants. The perspective divide is the one only `stq persp` can see.
        { "perspective divide dropped", "tuf = is * invQ * float(uTwI);",
                                        "tuf = is * float(uTwI);" },
        // 12.2470: the first spelling was an EQUIVALENT MUTANT, not a blind test. `int(x/16.0)`
        // and `x>>4` are both floor(x/16) for non-negative x, and under point sampling the
        // fractional texel is discarded anyway -- so the mutation could not change a single pixel
        // and 24/24 was the correct answer. Under BILINEAR the fraction becomes the tap weights
        // and the two differ; this kernel point-samples deliberately (the sampler is validated in
        // the sprite suite), so the FST fraction is unobservable HERE by construction. Recorded
        // rather than papered over: it needs a bilinear arm, which needs the full sampler composed
        // into this kernel.
        //
        // What is observable is whether the 12.4 scale is applied at all.
        { "FST scale wrong",      "tuf = float(uint(int(iu)) & 0xFFFFu) / 16.0;",
                                  "tuf = float(uint(int(iu)) & 0xFFFFu) / 8.0;" },
        { "fabsQ takes abs",      "float qg = (abs(iq) > 1.0e-8) ? iq : 1.0;",
                                  "float qg = (abs(iq) > 1.0e-8) ? abs(iq) : 1.0;" },
        // 12.2475: the fold added above. Removing it reproduces exactly the bug 12.2472 believed
        // it had fixed, so the two zte0 arms below MUST fail under this mutant.
        { "ZTE fold removed",     "int zt = (uZteI == 0) ? 1 : uZtstI;", "int zt = uZtstI;" },
        // 12.2479: the NEVER branch itself, which mutant 13 does NOT cover -- 13 removes the
        // fold, which only makes this branch execute in the MUTATED build. `zte1 never` is the
        // first arm that reaches it in the clean one, and this mutant must kill that arm.
        { "NEVER passes instead",  "if (zt == 0) zpass = false;", "if (zt == 0) zpass = true;" },
        // 12.2479: PREDICTED TO SURVIVE, and recorded as a prediction before it was run. z24
        // gequal and z24 greater write an IDENTICAL 8297 bytes, which is direct evidence that no
        // pixel in any arm ever ties zc == storedZ -- and >= and > differ only on a tie. A
        // surviving mutant here converts that inference into a measurement of the coverage hole.
        // It cannot be closed by choosing z values: a tie needs a KNOWN stored depth, the two
        // seeds disagree about what is stored, and `silent` is a static per-arm declaration.
        { "GEQUAL becomes GREATER", "else if (zt == 2) zpass = (zc >= storedZ);",
                                    "else if (zt == 2) zpass = (zc > storedZ);" },
    };
    const int mut = []() -> int {
        const char *e = std::getenv("PS2X_TRIMUT");
        if (e == nullptr || e[0] == 0 || e[0] == '0') return 0;
        return std::atoi(e);
    }();
    std::string mutSrc = src;
    if (mut != 0)
    {
        const int n = (int)(sizeof(kMut) / sizeof(kMut[0]));
        if (mut < 1 || mut > n)
        { std::fprintf(stderr, "[glgs] tri INVALID: PS2X_TRIMUT=%d not in 1..%d%c", mut, n, 10);
          std::fflush(stderr); return false; }
        if (mutSrc.find(kMut[mut - 1].from) == std::string::npos)
        { std::fprintf(stderr, "[glgs] tri INVALID: mutant %d (%s) did not apply -- NO INFORMATION%c",
                       mut, kMut[mut - 1].nm, 10); std::fflush(stderr); return false; }
        mutSrc.replace(mutSrc.find(kMut[mut - 1].from), std::strlen(kMut[mut - 1].from),
                       kMut[mut - 1].to);
        std::fprintf(stderr, "[glgs] tri MUTANT %d ACTIVE: %s -- at least one arm MUST fail%c",
                     mut, kMut[mut - 1].nm, 10);
    }

    const unsigned int prog =
        rlLoadComputeShaderProgram(rlCompileShader(mutSrc.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    { std::fprintf(stderr, "[glgs] tri FAILED: kernel would not compile%c", 10);
      std::fflush(stderr); return false; }

    struct Arm { const char *nm; float x[3], y[3]; int sx0, sy0, sx1, sy1; uint32_t iip; float z[3]; uint32_t zpsm, zmsk, ztst, zte;
                 uint32_t tme, fst, tw, th, wms, wmt, tcc;
                 float u[3], v[3], q[3];
                 // 12.2472: declared intent, not inferred from the code under test (12.2398).
                 bool silent; };
    static const Arm kArms[] = {
        { "ccw",         {40, 100,  40}, {20,  20,  80},   0, 0, 639, 447, 0 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "cw",          {40,  40, 100}, {20,  80,  20},   0, 0, 639, 447, 0 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "subpixel",    {40.5f, 100.25f, 40.75f}, {20.5f, 20.125f, 80.0625f}, 0, 0, 639, 447, 0 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "sliver",      {40, 200,  41}, {20,  21,  22},   0, 0, 639, 447, 0 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "clipped",     {-30, 60, -30}, {20,  20,  90},   0, 0, 639, 447, 0 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "tiny",        {40,  41,  40}, {20,  20,  21},   0, 0, 639, 447, 0 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "offscreen",   {900, 960, 900}, {500, 500, 560}, 0, 0, 639, 447, 0 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, true },
        { "tight sciss", {40, 200,  40}, {20,  20, 200},  60, 40, 90, 70, 0 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        // 12.2460: the Gouraud arms. IIP=1 carries ~93% of this game's triangle fragments, so the
        // flat path the coverage arms use is the minority case.
        { "gouraud",     {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "gouraud cw",  {40,  40, 140}, {20, 120,  20},   0, 0, 639, 447, 1 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "gouraud thin",{40, 200,  41}, {20,  22,  60},   0, 0, 639, 447, 1 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "gouraud clip",{-40, 90, -40}, {20,  20, 140},   0, 0, 639, 447, 1 , {0,0,0}, 49, 1, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        // 12.2473: these rows are written out in full, every field explicit. They were two-line
        // rows and every subsequent single-line field regex skipped them, so C++ zero-filled the
        // additions -- including zte, and ZTE=0 reads as ALWAYS, which disabled the depth
        // COMPARISON on the four arms that exist to test the depth comparison. They passed because
        // both sides did ALWAYS. A partially-initialised arm row is a test that quietly changes
        // what it tests every time the struct grows.
        // ===== PLAN 12.2467: the depth arms, which 12.2463 wrote the shader for and then failed
        // to add -- a silent str.replace against an anchor with a stray space. The depth code has
        // been in the kernel and exercised by NOTHING since, while the suite reported 11/11.
        // Every arm above has zmsk=1 and ztst=ALWAYS, so not one of them writes or tests a depth.
        // Three vertex depths far apart, so a collapsed or swapped interpolation fails loudly.
        { "z24 always",   {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {1000.0f, 8000000.0f, 4000000.0f}, 49, 0, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "z24 gequal",   {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {1000.0f, 8000000.0f, 4000000.0f}, 49, 0, 2, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "z24 greater",  {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {1000.0f, 8000000.0f, 4000000.0f}, 49, 0, 3, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "z24 nowrite",  {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {1000.0f, 8000000.0f, 4000000.0f}, 49, 1, 2, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "z16 always",   {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {100.0f, 60000.0f, 30000.0f}, 50, 0, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "z16 gequal",   {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {100.0f, 60000.0f, 30000.0f}, 50, 0, 2, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "z negative",   {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {-500000.0f, 900000.0f, 400000.0f}, 49, 0, 1, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        // 12.2475: ZTE=0. The CPU folds it to ALWAYS regardless of ZTST, so both arms must draw
        // the full triangle. Without the fold the GPU obeys ZTST: `never` writes nothing at all
        // and `gequal` writes a subset -- which is what made 12.2473's four arms fail, and which
        // 12.2473 mis-attributed to both sides doing ALWAYS (they cannot both have; they would
        // have agreed). These two arms are the first in the suite that read uZteI.
        { "zte0 never",   {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {1000.0f, 8000000.0f, 4000000.0f}, 49, 0, 0, 0, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        { "zte0 gequal",  {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {1000.0f, 8000000.0f, 4000000.0f}, 49, 0, 2, 0, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, false },
        // 12.2479: ZTE=1, ZTST=NEVER. Both zte0 arms above set zte=0, so the fold rewrites zt to
        // ALWAYS *before* the NEVER test and `if (zt == 0) zpass = false;` never executed in the
        // clean build on any of the 27 arms -- a kernel with `zpass = true` on that line scored
        // 27/27. The one line 12.2472 said the whole ZTE effort existed to protect was the one
        // line nothing reached. Declared silent: writing nothing IS the assertion (12.2398), and
        // a kernel that treats NEVER as ALWAYS writes 35205 bytes against an oracle that writes
        // 0, which the byte compare catches.
        { "zte1 never",   {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1,
          {1000.0f, 8000000.0f, 4000000.0f}, 49, 0, 0, 1, 0,0,0,0,0,0,0, {0,0,0},{0,0,0},{0,0,0}, true },
        // 12.2469: the texcoord arms. FST interpolates raw 12.4 UV; STQ interpolates S, T and Q
        // and divides PER PIXEL. `stq persp` gives the three vertices different Q so the divide
        // actually varies across the triangle -- with equal Q the perspective path degenerates
        // into the affine one and would pass with the divide deleted.
        { "fst uv",      {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1, {0,0,0}, 49, 1, 1, 1,
          1, 1, 32, 24, 1, 1, 1, {0.0f, 512.0f, 0.0f}, {0.0f, 0.0f, 384.0f}, {1,1,1}, false },
        { "fst repeat",  {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1, {0,0,0}, 49, 1, 1, 1,
          1, 1, 16, 16, 0, 0, 1, {0.0f, 2048.0f, 0.0f}, {0.0f, 0.0f, 1536.0f}, {1,1,1}, false },
        { "stq affine",  {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1, {0,0,0}, 49, 1, 1, 1,
          1, 0, 32, 24, 1, 1, 1, {0.0f, 1.0f, 0.0f}, {0.0f, 0.0f, 1.0f}, {1.0f, 1.0f, 1.0f}, false },
        { "stq persp",   {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1, {0,0,0}, 49, 1, 1, 1,
          1, 0, 32, 24, 1, 1, 1, {0.0f, 4.0f, 0.0f}, {0.0f, 0.0f, 3.0f}, {1.0f, 4.0f, 3.0f}, false },
        { "stq negq",    {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1, {0,0,0}, 49, 1, 1, 1,
          1, 0, 32, 24, 1, 1, 1, {0.0f, 2.0f, 0.0f}, {0.0f, 0.0f, 2.0f}, {-1.0f, -2.0f, -2.0f}, false },
        { "fst tcc off", {40, 140,  40}, {20,  20, 120},   0, 0, 639, 447, 1, {0,0,0}, 49, 1, 1, 1,
          1, 1, 32, 24, 1, 1, 0, {0.0f, 512.0f, 0.0f}, {0.0f, 0.0f, 384.0f}, {1,1,1}, false },
        // 12.2468: -5000 was not negative ENOUGH. At the corner pixel (40.5,20.5) the weights are
        // about (0.99, 0.005, 0.005), so z interpolates to +1550 and not one pixel in the arm ever
        // reached the clamp -- the arm named "z negative" contained no negative z. -500000 gives
        // -488500 there, which does. A boundary arm has to be checked against the value the
        // boundary actually sees, not against the value at the vertex.
    };

    unsigned int passed = 0u, ran = 0u, inert = 0u;
    for (const Arm &arm : kArms)
    {
        GSPrimitiveBatch batch{};
        batch.vertexCount = 3u;
        batch.state.prim.type = GS_PRIM_TRIANGLE;
        batch.state.prim.iip = (arm.iip != 0u);
        batch.state.prim.tme = (arm.tme != 0u);
        batch.state.prim.fst = (arm.fst != 0u);
        batch.state.context.tex0.tbp0 = GlArmTbp();
        batch.state.context.tex0.tbw = 16u;
        batch.state.context.tex0.psm = 0u;
        batch.state.context.tex0.tfx = 0u;
        batch.state.context.tex0.tcc = (uint8_t)arm.tcc;
        batch.state.textureWidth = (uint16_t)(arm.tw ? arm.tw : 1u);
        batch.state.textureHeight = (uint16_t)(arm.th ? arm.th : 1u);
        batch.state.linearFilter = false;   // point sampling: the sampler is validated elsewhere
        batch.state.context.clamp = (uint64_t)arm.wms | ((uint64_t)arm.wmt << 2);
        for (int i = 0; i < 3; ++i)
        {
            batch.vertices[i].u = (uint16_t)arm.u[i];
            batch.vertices[i].v = (uint16_t)arm.v[i];
            batch.vertices[i].s = arm.u[i];
            batch.vertices[i].t = arm.v[i];
            batch.vertices[i].q = arm.q[i];
        }
        batch.state.context.frame.fbw = 10u;
        batch.state.context.scissor.x0 = (uint16_t)arm.sx0;
        batch.state.context.scissor.x1 = (uint16_t)arm.sx1;
        batch.state.context.scissor.y0 = (uint16_t)arm.sy0;
        batch.state.context.scissor.y1 = (uint16_t)arm.sy1;
        batch.state.context.zbuf.zbp = 160u;
        batch.state.context.zbuf.psm = (uint8_t)arm.zpsm;
        batch.state.context.zbuf.zmask = (arm.zmsk != 0u);
        // 12.2479: this comment used to say "ZTE forced on", directly above a line that packs
        // arm.zte -- which is 0 for three arms since 12.2475/12.2479. It was the comment 12.2472
        // cited as proof the trap was understood. (the trap 12.2411 recorded for sprites).
        batch.state.context.test = ((uint64_t)(arm.zte & 1u) << 16)
                                 | ((uint64_t)(arm.ztst & 3u) << 17);
        for (int i = 0; i < 3; ++i) batch.vertices[i].z = (double)arm.z[i];
        for (int i = 0; i < 3; ++i)
        { batch.vertices[i].x = arm.x[i]; batch.vertices[i].y = arm.y[i]; }
        // 12.2458: flat shading takes vertices[2] (gs_cpu_backend.cpp:7624-7630). The other two
        // carry different colours so reading the wrong one is a failure, not a tie.
        // 12.2460: three well-separated colours, so an interpolation that collapses to one
        // vertex, or swaps two, is a failure rather than a near-miss.
        batch.vertices[0].r = 0xF0u; batch.vertices[0].g = 0x10u; batch.vertices[0].b = 0x20u;
        batch.vertices[0].a = 0x30u;
        batch.vertices[1].r = 0x10u; batch.vertices[1].g = 0xE0u; batch.vertices[1].b = 0x40u;
        batch.vertices[1].a = 0x50u;
        batch.vertices[2].r = 0x20u; batch.vertices[2].g = 0x30u; batch.vertices[2].b = 0xD0u;
        batch.vertices[2].a = 0x70u;

        std::vector<uint8_t> seeded;
        if (!GlSeedVram(seeded)) { rlUnloadShaderProgram(prog); return false; }
        std::vector<uint8_t> want(seeded);
        GSCpuBackend::TestDrawPrimitiveLive(want.data(), kVramBytes, batch);

        const GlTriRect rect = GlTriRectOf(batch);
        std::vector<uint8_t> got(seeded);
        const unsigned int vbuf = rlLoadShaderBuffer(kVramBytes, (void *)seeded.data(),
                                                    RL_DYNAMIC_COPY);
        if (vbuf == 0u) { rlUnloadShaderProgram(prog); return false; }

        if (rect.draws)
        {
            const float denom = (rect.fy[1] - rect.fy[2]) * (rect.fx[0] - rect.fx[2])
                              + (rect.fx[2] - rect.fx[1]) * (rect.fy[0] - rect.fy[2]);
            const float fargs[20] = { rect.fx[0], rect.fy[0], rect.fx[1], rect.fy[1],
                                      rect.fx[2], rect.fy[2],
                                      (denom < 0.0f) ? -1.0f : 1.0f, 1.0f / std::fabs(denom),
                                      arm.z[0], arm.z[1], arm.z[2],
                                      arm.u[0], arm.v[0], arm.u[1], arm.v[1],
                                      arm.u[2], arm.v[2],
                                      arm.q[0], arm.q[1], arm.q[2] };
            const int32_t col = (int32_t)((uint32_t)batch.vertices[2].r
                              | ((uint32_t)batch.vertices[2].g << 8)
                              | ((uint32_t)batch.vertices[2].b << 16)
                              | ((uint32_t)batch.vertices[2].a << 24));
            const int32_t args[46] = {   // 12.3271: was 45; shader reads arg[45]
                rect.x0, rect.y0, rect.x1, rect.y1, 0, 10, col, 0, (int32_t)arm.iip,
                (int32_t)batch.vertices[0].r, (int32_t)batch.vertices[0].g,
                (int32_t)batch.vertices[0].b, (int32_t)batch.vertices[0].a,
                (int32_t)batch.vertices[1].r, (int32_t)batch.vertices[1].g,
                (int32_t)batch.vertices[1].b, (int32_t)batch.vertices[1].a,
                (int32_t)batch.vertices[2].r, (int32_t)batch.vertices[2].g,
                (int32_t)batch.vertices[2].b, (int32_t)batch.vertices[2].a,
                (int32_t)(batch.state.context.zbuf.zbp << 5), (int32_t)arm.zpsm,
                (int32_t)arm.zmsk, (int32_t)arm.ztst,
                (int32_t)arm.tme, (int32_t)arm.fst,
                (int32_t)GlArmTbp(), 16, (int32_t)(arm.tw ? arm.tw : 1u),
                (int32_t)(arm.th ? arm.th : 1u),
                (int32_t)arm.wms, (int32_t)arm.wmt, (int32_t)arm.tcc,
                (int32_t)arm.zte,
                // 12.2606: arg[35..44]. The kernel now reads these; an args[35] array would leave
                // it reading past the end of the SSBO, which GLSL does not define and which would
                // have been a silent wrong answer rather than a fault. All no-ops -- ATE off,
                // ABE off, FBMSK 0, FBA 0, DATE 0, fog off -- so these 28 arms keep exactly the
                // meaning they had before the ROP tail arrived.
                0, 0, 0, 0, 0, 0, 0,
                // 12.3271: arg[45] = CSA. The kernel indexes it (uCsaI) since 12.3268; a 45-int
                // SSBO left this self-test reading past the end -- undefined, and silent.
                (int32_t)arm.z[2], 0, 0, 0 };
            const unsigned int abuf = rlLoadShaderBuffer(sizeof(args), (void *)args, RL_DYNAMIC_COPY);
            const unsigned int fbuf = rlLoadShaderBuffer(sizeof(fargs), (void *)fargs, RL_DYNAMIC_COPY);
            rlEnableShader(prog);
            rlBindShaderBuffer(vbuf, 0); rlBindShaderBuffer(abuf, 1); rlBindShaderBuffer(fbuf, 2);
            rlComputeShaderDispatch((unsigned int)(rect.x1 - rect.x0 + 8) / 8u,
                                    (unsigned int)(rect.y1 - rect.y0 + 8) / 8u, 1u);
            rlDisableShader();
            GsGlBarrier();
            rlUnloadShaderBuffer(abuf); rlUnloadShaderBuffer(fbuf);
        }
        rlReadShaderBuffer(vbuf, got.data(), kVramBytes, 0);
        rlUnloadShaderBuffer(vbuf);

        uint64_t oracleWrote = 0ull;
        for (uint32_t i = 0u; i < kVramBytes; ++i) if (want[i] != seeded[i]) ++oracleWrote;
        uint64_t bad = 0ull; uint32_t firstAt = 0xFFFFFFFFu;
        for (uint32_t i = 0u; i < kVramBytes; ++i)
            if (got[i] != want[i]) { if (firstAt == 0xFFFFFFFFu) firstAt = i; ++bad; }

        if (oracleWrote != 0ull && arm.silent)
        {
            std::fprintf(stderr,
                "[glgs] tri arm %-13s FAIL declared silent but the oracle wrote %llu bytes%c",
                arm.nm, (unsigned long long)oracleWrote, 10);
            ++ran; continue;
        }
        if (oracleWrote == 0ull && !arm.silent)
        {
            std::fprintf(stderr,
                "[glgs] tri arm INERT: %-13s oracle wrote 0 bytes though the arm is declared"
                " non-silent -- it would pass with the shader deleted%c", arm.nm, 10);
            ++inert; continue;
        }
        ++ran;
        if (bad == 0ull)
        {
            ++passed;
            std::fprintf(stderr,
                "[glgs] tri arm %-13s OK   bbox=[%d,%d]..[%d,%d]  oracle wrote %llu B%c",
                arm.nm, rect.x0, rect.y0, rect.x1, rect.y1,
                (unsigned long long)oracleWrote, 10);
        }
        else
        {
            std::fprintf(stderr,
                "[glgs] tri arm %-13s FAIL %llu of %llu bytes, first at 0x%06X%c",
                arm.nm, (unsigned long long)bad, (unsigned long long)oracleWrote, firstAt, 10);
        }
    }

    rlUnloadShaderProgram(prog);
    const bool ok = (ran > 0u) && (passed == ran) && (inert == 0u);
    std::fprintf(stderr,
        "[glgs] TRIANGLE coverage: %u/%u arms match the live DrawTriangle%s%s%c",
        passed, ran, inert ? "  ** SOME ARMS WERE INERT **" : "",
        (mut != 0 && ran > 0u && passed == ran)
            ? "  ** MUTANT ACTIVE AND NO ARM FAILED -- THE TEST IS BLIND **" : "", 10);
    std::fflush(stderr);
    return ok;
}

// ===== PLAN 12.2394: IS THE VRAM SSBO VISIBLE TO A COMPUTE SHADER? =====
// The question 12.2390's round-trip could not answer. Returns true only if a dispatch through
// binding point 0 both READ what UploadVram wrote and WROTE something ReadBackVram can see.
bool GlGsVramVisibleToShader(IGpuGsBackend *backend)
{
    GlGsBackend *g = static_cast<GlGsBackend *>(backend);
    if (g == nullptr || g->m_vram == 0u)
    {
        std::fprintf(stderr, "[glvis] no VRAM ssbo -- cannot test shader visibility%c", 10);
        return false;
    }

    const uint32_t words = kVramBytes / 4u;
    const std::string src = std::string("#version 430") + char(10) +
        "layout(local_size_x = 256) in;" + char(10) +
        "layout(std430, binding = 0) buffer Vram { uint word[]; };" + char(10) +
        // word count baked in rather than passed as a uniform: rlSetUniform has no unsigned form,
        // and a uint uniform fed through glUniform1iv is a type mismatch that would fail for a
        // reason unrelated to what this arm is testing.
        "void main() {" + char(10) +
        "  uint i = gl_GlobalInvocationID.x;" + char(10) +
        "  if (i < " + std::to_string(words) + "u) word[i] = word[i] ^ 0xA5A5A5A5u;" + char(10) +
        "}" + char(10);

    const unsigned int sh = rlCompileShader(src.c_str(), RL_COMPUTE_SHADER);
    const unsigned int prog = (sh != 0u) ? rlLoadComputeShaderProgram(sh) : 0u;
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glvis] REFUSING: compute program failed to build%c", 10);
        return false;
    }

    std::vector<uint32_t> pat(words), got(words, 0u), dec(words, 0u);
    // (i * odd) ^ K is a bijection on uint32, so the pattern repeats no value
    for (uint32_t i = 0u; i < words; ++i) pat[i] = (i * 2654435761u) ^ 0x5A5A0000u;

    const uint32_t groups = (words + 255u) / 256u;
    auto dispatch = [&](unsigned int bindTarget, unsigned int index) {
        rlEnableShader(prog);
        rlBindShaderBuffer(bindTarget, index);
        rlComputeShaderDispatch(groups, 1u, 1u);
        rlDisableShader();
        GsGlBarrier();
    };

    // ===== 12.2396: THE NEGATIVE CONTROL, REBUILT =====
    // 12.2394's control compared the PRE-dispatch readback against the post-xor expectation and
    // reported "0 already-correct BEFORE it" as strong evidence. It was a tautology. pat[] is a
    // bijection, so `pat[i] == pat[i] ^ K` is false for every word by arithmetic when transport
    // works, and `0 == pat[i] ^ K` can hold for at most ONE word when it does not: preMatch is in
    // {0,1} under every hypothesis, the VACUOUS branch guarding it was dead code, and the number
    // carried zero bits. Calling it "the strongest form the negative control can take" inverted
    // the truth -- it was the weakest, which is the same inertness defect this file has recorded
    // six times.
    //
    // A control that can actually fail: dispatch the SAME program with a DECOY buffer bound at
    // point 0. If the dispatch's effect is directed by the binding, the decoy must be xored and
    // the VRAM ssbo must be untouched. A no-op dispatch fails this (decoy stays zero); a
    // dispatch that ignores the binding fails it (VRAM changes anyway).
    const unsigned int decoy = rlLoadShaderBuffer(kVramBytes, nullptr, RL_DYNAMIC_COPY);
    uint64_t decoyWrong = 0ull, vramTouched = 0ull;
    if (decoy != 0u)
    {
        std::vector<uint32_t> zero(words, 0u);
        rlUpdateShaderBuffer(decoy, zero.data(), kVramBytes, 0);
        rlUpdateShaderBuffer(g->m_vram, pat.data(), kVramBytes, 0);
        dispatch(decoy, 0u);
        rlReadShaderBuffer(decoy, dec.data(), kVramBytes, 0);
        for (uint32_t i = 0u; i < words; ++i) if (dec[i] != 0xA5A5A5A5u) ++decoyWrong;
        rlReadShaderBuffer(g->m_vram, got.data(), kVramBytes, 0);
        for (uint32_t i = 0u; i < words; ++i) if (got[i] != pat[i]) ++vramTouched;
        rlUnloadShaderBuffer(decoy);
    }

    // ---- the positive arm ----
    rlUpdateShaderBuffer(g->m_vram, pat.data(), kVramBytes, 0);
    std::fill(got.begin(), got.end(), 0u);
    dispatch(g->m_vram, 0u);
    rlReadShaderBuffer(g->m_vram, got.data(), kVramBytes, 0);
    uint64_t bad = 0ull; uint32_t firstAt = 0xFFFFFFFFu;
    for (uint32_t i = 0u; i < words; ++i)
        if (got[i] != (pat[i] ^ 0xA5A5A5A5u))
        { if (firstAt == 0xFFFFFFFFu) firstAt = i; ++bad; }

    rlUnloadShaderProgram(prog);

    const bool ctlOk = (decoy != 0u) && (decoyWrong == 0ull) && (vramTouched == 0ull);
    const bool ok    = (bad == 0ull) && ctlOk;

    std::fprintf(stderr,
        "[glvis] over %u words:%c"
        "[glvis]   POSITIVE  bind VRAM at 0, dispatch : %llu wrong   (want 0)%c"
        "[glvis]   CONTROL   bind DECOY at 0, dispatch: decoy %llu wrong, VRAM %llu bytes moved"
        "   (want 0 and 0)%c",
        words, 10, (unsigned long long)bad, 10,
        (unsigned long long)decoyWrong, (unsigned long long)vramTouched, 10);
    if (decoy == 0u)
        std::fprintf(stderr,
            "[glvis]   CONTROL DID NOT RUN (decoy alloc failed) -- the positive arm alone cannot"
            " distinguish a dispatch from a coincidence%c", 10);
    else if (decoyWrong != 0ull)
        std::fprintf(stderr,
            "[glvis]   CONTROL FAILED: the decoy was not written, so the positive arm's PASS is"
            " not evidence that the dispatch did anything%c", 10);
    else if (vramTouched != 0ull)
        std::fprintf(stderr,
            "[glvis]   CONTROL FAILED: VRAM changed while the DECOY was bound -- the dispatch is"
            " not directed by the binding point%c", 10);
    if (bad != 0ull)
        std::fprintf(stderr,
            "[glvis]   FAIL: first wrong word %u -- the SSBO the shader binds is NOT the buffer"
            " UploadVram writes, or the barrier is insufficient%c", firstAt, 10);
    else if (ok)
        std::fprintf(stderr,
            "[glvis]   PASS: a compute dispatch through binding 0 read UploadVram's bytes and"
            " wrote bytes ReadBackVram sees, and it followed the binding%c", 10);
    std::fflush(stderr);
    return ok;
}

// 12.2576: the Vulkan backend compiles THIS text, not a copy of it. Defined at ps2x::gs scope
// (the pattern this file already uses at :95-103) so gs_vk_backend.cpp can reach a builder that
// lives in the file-local anonymous namespace. If the sprite kernel is ever edited, both backends
// change together or neither does.
// ============================================================================================
//  12.2600: TRIANGLE ELIGIBILITY -- a filter written against what the kernel CAN DO, not against
//  what a triangle IS.
//
//  The point is not the gate, it is the CENSUS. 12.2406 refused PABE and COLCLAMP rather than
//  implement them unvalidated, and 12.2535 then measured that only ONE of thirteen reasons ever
//  fires in this scene -- which is how "implementing it would buy nothing here" became a
//  measurement instead of an opinion. The same question is open for triangles and much larger:
//  12.2597 measured CPU tri-strip rasterisation at 15.65 of a 15.93 ms frame, so what fraction of
//  that work the CURRENT kernel could take is the number that sizes the ROP merge.
//
//  ⚠ Every refusal below is a REAL capability gap in the kernel (12.2592/12.2598), not caution:
//  it has no blend, no alpha test, no FBMSK, no FBA, no DATE, no fog and no indexed formats.
//  Refusing them is the only honest option until the ROP merge lands.
// ============================================================================================
enum
{
    kTriOk = 0,
    kTriNotTriangle, kTriNoVerts, kTriFbPsm, kTriZPsm,
    kTriBlend, kTriAlphaTest, kTriFbmsk, kTriFba, kTriDate, kTriFog,
    kTriNotFst, kTriNotModulate, kTriTexPsm, kTriWrap, kTriColclamp, kTriAliasTex,
    kTriReasonCount
};

const char *GsTriangleRejectName(int reason)
{
    switch (reason)
    {
        case kTriOk:           return "ok";
        case kTriNotTriangle:  return "not a triangle";
        case kTriNoVerts:      return "fewer than 3 vertices";
        case kTriFbPsm:        return "frame PSM not CT32/CT24";
        case kTriZPsm:         return "Z PSM not Z24/Z16";
        case kTriBlend:        return "ABE=1 (kernel has NO blend)";
        case kTriAlphaTest:    return "ATE=1 (kernel has NO alpha test)";
        case kTriFbmsk:        return "FBMSK != 0 (kernel ignores it)";
        case kTriFba:          return "FBA=1 (kernel ignores it)";
        case kTriDate:         return "DATE=1 (kernel ignores it)";
        case kTriFog:          return "FGE=1 (kernel has NO fog)";
        case kTriAliasTex:     return "texture overlaps frame";
        case kTriNotFst:       return "TME without FST";
        case kTriNotModulate:  return "TFX != MODULATE";
        case kTriTexPsm:       return "texture PSM not CT32 (no indexed formats)";
        case kTriWrap:         return "wrap mode > CLAMP";
        case kTriColclamp:     return "COLCLAMP=0 (blend wraps)";
        default:               return "unknown";
    }
}

int GsTriangleEligibility(const GSPrimitiveBatch &batch)
{
    const GSDrawState &st = batch.state;
    const GSContext &ctx = st.context;

    if (st.prim.type != GS_PRIM_TRIANGLE && st.prim.type != GS_PRIM_TRISTRIP
        && st.prim.type != GS_PRIM_TRIFAN) return kTriNotTriangle;
    if (batch.vertexCount < 3u) return kTriNoVerts;
    if (ctx.frame.psm != 0u && ctx.frame.psm != 1u) return kTriFbPsm;
    if (ctx.zbuf.psm != 49u && ctx.zbuf.psm != 50u) return kTriZPsm;

    // ---- the ROP gaps, each a real missing stage -------------------------------------------
    // 12.2606: ABE, ATE, FBMSK, FBA, DATE and fog all came in with the shared ROP tail, so the
    // six refusals that stood here are gone. 12.2600 measured ATE (78.5%) and ABE (21.5%) as
    // 100% of live refusals, which is why this is the change that matters.
    if (st.colclamp == 0u && st.prim.abe) return kTriColclamp;
    if (st.prim.tme)
    {
        // 12.2709: PS2X_TRISTQ=1 admits perspective-correct triangles now that the packer
        // feeds them s/t rather than u/v. DEFAULT OFF -- 99.4% of field triangles take this
        // branch (12.2708), so it is the largest single change to what the GPU draws that this
        // project has made, and it must be adjudicated by the differential, not by a frame.
        static const bool s_triStq = [] {
            const char *e = std::getenv("PS2X_TRISTQ");
            return e != nullptr && e[0] != '0';
        }();
        if (!st.prim.fst && !s_triStq) return kTriNotFst;
        if (ctx.tex0.tfx != 0u) return kTriNotModulate;
        // CT32 only -- the kernel carries no CLUT and no PSMT8/PSMT4 addressing (12.2592).
        // ⚠ 12.2710: PS2X_TRIPSM=1 is a CENSUS PROBE ONLY. The kernel has no CLUT and no
        // PSMT8/PSMT4 addressing (12.2592), so admitting an indexed texture makes it sample
        // index bytes as CT32 and RENDER WRONG PIXELS. It exists to answer one question --
        // whether anything refuses these triangles BEHIND the format test -- because a
        // short-circuiting filter reports only its first reason (12.2709). Never ship on.
        static const bool s_triPsm = [] {
            const char *e = std::getenv("PS2X_TRIPSM");
            return e != nullptr && e[0] != '0';
        }();
        // 12.2711: the kernel now carries PSMT8 (19), PSMT4 (20) and PSMT8H (27). CLUT must be
        // CSM1 with a CT32 palette and CSA=0 -- the constraint the sprite path already enforces --
        // because clutOf assumes that layout. Anything else still refuses.
        // 12.2712: DEFAULT OFF. Mode 3 against the host replay reports 25.5% clean with triangles
        // on the GPU against **100.0% clean, 0 bytes diverged** with them on the CPU -- so this
        // path is not correct yet and must not change what ships. Without this gate, FST triangles
        // with indexed textures (previously refused by the psm test) would silently start taking
        // the new path.
        static const bool s_triClut = [] {
            const char *e = std::getenv("PS2X_TRICLUT");
            return e != nullptr && e[0] != '0';
        }();
        // 12.3268: PSMT4HL (36) and PSMT4HH (44) join the indexed set, and they carry a
        // NON-ZERO CSA by nature -- it picks which 16-entry CLUT block the 4-bit index lands in,
        // and the kernel now applies it. csa is still required to be 0 for the formats whose
        // sampler ignores it, because admitting those would silently read the wrong palette.
        // 12.3271: PS2X_PSM4H gates ONLY the admission of 36/44. The sampler code and the CSA
        // plumbing stay compiled in either way, so PSM4H=0 vs 1 isolates "admitting these
        // formats" from "carrying one more arg" in a SINGLE build. Default 0 = pre-12.3268
        // behaviour, because 12.3268 regressed the GPU frame ~100x and is not shippable.
        static const bool s_psm4h = [] { const char *e = std::getenv("PS2X_PSM4H");
                                         const bool on = (e != nullptr && *e == '1');
                                         // CLAUDE.md: a gate with no banner cannot be attributed
                                         // to an arm after the fact. Announce it once.
                                         std::fprintf(stderr,
                                             "[diag] watch PS2X_PSM4H=%s ARMED (psm 36/44 %s)\n",
                                             e ? e : "(unset)",
                                             on ? "ADMITTED" : "REFUSED");
                                         return on; }();
        const bool psm4h = s_psm4h && (ctx.tex0.psm == 36u || ctx.tex0.psm == 44u);
        const bool indexedOk = s_triClut
                            && (ctx.tex0.psm == 19u || ctx.tex0.psm == 20u
                             || ctx.tex0.psm == 27u || psm4h)
                            && ctx.tex0.csm == 0u && ctx.tex0.cpsm == 0u
                            && (psm4h || ctx.tex0.csa == 0u);
        // 12.3266: WHICH of the four conditions refuses these. 12.3265 measured 4.4% of GAMEPLAY
        // triangles refused as kTriTexPsm -- and in the tail, ALL of them -- while PS2X_TRICLUT was
        // already on. So they fail psm-not-in-{19,20,27}, or csm/cpsm/csa != 0, and the four have
        // very different fixes. Counted here, at the only site that knows.
        if (ctx.tex0.psm != 0u && !indexedOk && !s_triPsm)
        {
            static const bool s_on = [] { const char *e = std::getenv("PS2X_TRIPSMWHY");
                                          return e != nullptr && e[0] != '0'; }();
            if (s_on)
            {
                static unsigned long long s_n = 0ull, s_psm = 0ull, s_csm = 0ull,
                                          s_cpsm = 0ull, s_csa = 0ull, s_noclut = 0ull;
                static unsigned long long s_byPsm[64] = {};
                ++s_n;
                const bool psmOk = (ctx.tex0.psm == 19u || ctx.tex0.psm == 20u
                                 || ctx.tex0.psm == 27u);
                if (!s_triClut)              ++s_noclut;
                if (!psmOk)                  ++s_psm;
                if (ctx.tex0.csm  != 0u)     ++s_csm;
                if (ctx.tex0.cpsm != 0u)     ++s_cpsm;
                if (ctx.tex0.csa  != 0u)     ++s_csa;
                if (ctx.tex0.psm < 64u)      ++s_byPsm[ctx.tex0.psm];
                if ((s_n % 500ull) == 1ull)   // 12.3266: only ~7,400 refusals occur per run
                {
                    std::fprintf(stderr,
                        "%c[tripsmwhy] refused=%llu | noTriClut=%llu psmNotIndexed=%llu"
                        " csm!=0=%llu cpsm!=0=%llu csa!=0=%llu%c[tripsmwhy]   by tex psm:",
                        10, s_n, s_noclut, s_psm, s_csm, s_cpsm, s_csa, 10);
                    for (unsigned t = 0; t < 64u; ++t)
                        if (s_byPsm[t]) std::fprintf(stderr, " psm%u=%llu", t, s_byPsm[t]);
                    std::fprintf(stderr, "%c", 10);
                    std::fflush(stderr);
                }
            }
            return kTriTexPsm;
        }
        const uint32_t wms = (uint32_t)(ctx.clamp & 3ull);
        const uint32_t wmt = (uint32_t)((ctx.clamp >> 2) & 3ull);
        if (wms > 1u || wmt > 1u) return kTriWrap;
        // ===== 12.2716: THE ALIAS TEST TRIANGLES NEVER HAD =====
        // Sprites refuse `texture overlaps frame` (kSprAliasTex) and, when PS2X_SPRALIAS is on,
        // sample a SNAPSHOT through binding 2 instead. The triangle filter has never had either:
        // no refusal, and binding 2 is Fargs (12.2598), so there is no snapshot to sample. An
        // aliasing triangle therefore reads live VRAM while the CPU reference reads its own
        // progressive buffer -- a divergence by construction.
        //
        // GlSpriteAliases reads ONLY vertices[0].y, vertices[1].y and state, so a triangle can
        // reuse the exact predicate -- including its CLUT-overlap and wrap handling (12.2432,
        // 12.2435) -- by handing it the triangle's y extent. Duplicating the predicate is what
        // 12.2435 records going wrong on the sprite side.
        static const bool s_triAliasOn = [] {
            const char *e = std::getenv("PS2X_TRIALIAS");
            return e != nullptr && e[0] != '0';
        }();
        if (!s_triAliasOn)
        {
            GSPrimitiveBatch probe = batch;
            float ymin = batch.vertices[0].y, ymax = batch.vertices[0].y;
            for (int i = 1; i < 3; ++i)
            {
                if (batch.vertices[i].y < ymin) ymin = batch.vertices[i].y;
                if (batch.vertices[i].y > ymax) ymax = batch.vertices[i].y;
            }
            probe.vertices[0].y = ymin;
            probe.vertices[1].y = ymax;
            if (GlSpriteAliases(probe)) return kTriAliasTex;
        }
    }
    return kTriOk;
}

// ============================================================================================
//  12.2601: THE TRIANGLE DRAW PARAMETERS, PACKED FROM A LIVE BATCH.
//
//  ⚠ This is NEW code, not an extraction. 12.2599 found that the packing inside
//  GlGsSelfTestTriangle reads an `Arm` fixture -- `arm.tw`, `arm.wms`, `arm.ztst`, `GlArmTbp()` --
//  so there was nothing live to share, unlike the sprite path where GsPackSpriteArgs already
//  existed. What IS shared is `GlTriRectOf`, which already takes a GSPrimitiveBatch.
//
//  The layouts are the kernel's, transcribed from its own #define block: 35 ints in `arg[]` and
//  20 floats in `farg[]`. ⚠ Binding 2 is Fargs here, NOT Tex -- the triangle and sprite kernels do
//  not share a descriptor set layout (12.2598).
//
//  Returns false for a degenerate or fully-scissored triangle: drawing nothing is correct, and it
//  is NOT a dispatch (12.2430's rule, which cost every GPU-primitive figure in 12.2418-12.2426).
// ============================================================================================
static const bool s_triFlatZ = []() {
    const char *e = std::getenv("PS2X_TRIFLATZ");
    const bool on = e != nullptr && e[0] != 0 && e[0] != '0';
    if (on) { std::fprintf(stderr, "[triflatz] NEGATIVE CONTROL ARMED: vertex depths forced flat%c", 10); std::fflush(stderr); }
    return on;
}();

bool GsPackTriangleArgs(const GSPrimitiveBatch &batch, int32_t *argsOut, float *fargsOut,
                        GsTriRect &rectOut)
{
    if (argsOut == nullptr || fargsOut == nullptr) return false;
    const GlTriRect rect = GlTriRectOf(batch);
    rectOut.draws = rect.draws;
    rectOut.x0 = rect.x0; rectOut.y0 = rect.y0;
    rectOut.x1 = rect.x1; rectOut.y1 = rect.y1;
    for (int i = 0; i < 3; ++i) { rectOut.fx[i] = rect.fx[i]; rectOut.fy[i] = rect.fy[i]; }
    if (!rect.draws) return false;

    const GSDrawState &st = batch.state;
    const GSContext &ctx = st.context;

    // The denominator, recomputed exactly as GlTriRectOf does -- same expression, same order, so
    // the two cannot drift apart in floating point.
    const float denom = (rect.fy[1] - rect.fy[2]) * (rect.fx[0] - rect.fx[2])
                      + (rect.fx[2] - rect.fx[1]) * (rect.fy[0] - rect.fy[2]);
    if (std::fabs(denom) < 0.001f) return false;

    const float fargs[20] = {
        rect.fx[0], rect.fy[0], rect.fx[1], rect.fy[1], rect.fx[2], rect.fy[2],
        (denom < 0.0f) ? -1.0f : 1.0f, 1.0f / std::fabs(denom),
        // 12.2605 NEGATIVE CONTROL: PS2X_TRIFLATZ=1 forces all three vertex depths to vertex 2's,
        // i.e. it INTRODUCES exactly the flat-depth bug 12.2604 predicts the ROP merge would cause.
        // An arm suite that still passes under this cannot protect the merge. Ships off; it is a
        // deliberately-wrong knob, in the spirit of 12.2552.
        s_triFlatZ ? (float)batch.vertices[2].z : (float)batch.vertices[0].z,
        s_triFlatZ ? (float)batch.vertices[2].z : (float)batch.vertices[1].z,
        (float)batch.vertices[2].z,
        // 12.2399 records that the SPRITE path takes UV as v.u >> 4 and the triangle path does
        // NOT -- it keeps the fractional bits. Hence /16.0f rather than >>4.
        // ===== 12.2709: FEED THE STQ BRANCH ITS OWN OPERANDS =====
        // The kernel implements BOTH paths (12.2469) and its FST=0 branch reads slots 11-16 as
        // s and t. This packer always wrote u/16 and v/16 into them -- the FIXED-POINT UV
        // registers -- so the perspective branch has always been fed the affine operands. That is
        // very likely why eligibility refuses !fst: the shader was correct and the data was not.
        // GSVertex carries s/t as floats alongside u/v, so the fix is to pick the right pair.
        // ===== 12.2715: THE FST PATH DIVIDED BY 16 TWICE =====
        // `tri tex-ct32` -- the first textured triangle arm this project has ever had -- FAILS
        // with the host dividing here AND the kernel doing `float(uint(int(iu)) & 0xFFFFu) / 16.0`
        // on the result. The mask is over a 16-bit FIXED-POINT value, so the kernel wants the RAW
        // 12.4 register; dividing first makes every triangle sample 1/16 of the way into its
        // texture. The `/16.0f rather than >>4` comment was right that the fraction must survive
        // and wrong about WHERE the scaling happens. `tri tex-stq` passes, so the STQ operands
        // (also 12.2709) are correct as they stand.
        batch.state.prim.fst ? (float)batch.vertices[0].u : batch.vertices[0].s,
        batch.state.prim.fst ? (float)batch.vertices[0].v : batch.vertices[0].t,
        batch.state.prim.fst ? (float)batch.vertices[1].u : batch.vertices[1].s,
        batch.state.prim.fst ? (float)batch.vertices[1].v : batch.vertices[1].t,
        batch.state.prim.fst ? (float)batch.vertices[2].u : batch.vertices[2].s,
        batch.state.prim.fst ? (float)batch.vertices[2].v : batch.vertices[2].t,
        batch.vertices[0].q, batch.vertices[1].q, batch.vertices[2].q
    };

    // Flat shading takes the LAST vertex (12.2397 records the sprite equivalent taking vertex 1);
    // uColI is that colour, and the per-vertex slots feed the Gouraud path when uIipI is set.
    const int32_t col = (int32_t)((uint32_t)batch.vertices[2].r
                      | ((uint32_t)batch.vertices[2].g << 8)
                      | ((uint32_t)batch.vertices[2].b << 16)
                      | ((uint32_t)batch.vertices[2].a << 24));
    // ZTE=0 reads as ALWAYS, not NEVER (gs_cpu_backend.cpp:4349) -- the same fold the sprite
    // packer applies, and the kernel folds it again from uZteI.
    const int32_t zte  = (int32_t)((ctx.test >> 16) & 1ull);
    const int32_t ztst = (int32_t)((ctx.test >> 17) & 3ull);

    // 12.2606: the ROP packings, in the SAME layout GsPackSpriteArgs uses -- TEST and ALPHA stay
    // packed because every census in this file keys on the packed value (12.2402), and unpacking
    // here would create a second spelling of one state.
    const uint64_t test = ctx.test;
    const int32_t alphaPack = (int32_t)((uint32_t)(test & 1ull)
                            | ((uint32_t)((test >> 1) & 7ull) << 1)
                            | ((uint32_t)((test >> 4) & 0xFFull) << 4)
                            | ((uint32_t)((test >> 12) & 3ull) << 12));
    const uint64_t al = ctx.alpha;
    const int32_t blendPack = (int32_t)((st.prim.abe ? 1u : 0u)
                            | ((uint32_t)(al & 3ull) << 1)
                            | ((uint32_t)((al >> 2) & 3ull) << 3)
                            | ((uint32_t)((al >> 4) & 3ull) << 5)
                            | ((uint32_t)((al >> 6) & 3ull) << 7)
                            | ((uint32_t)((al >> 32) & 0xFFull) << 9));
    const int32_t datePack = (int32_t)((uint32_t)((test >> 14) & 1ull)
                            | ((uint32_t)((test >> 15) & 1ull) << 1));
    const int32_t fogPack = (int32_t)((st.prim.fge ? 1u : 0u)
                            | ((uint32_t)batch.vertices[2].fog << 1));
    const int32_t fogCol  = (int32_t)((uint32_t)st.fogR | ((uint32_t)st.fogG << 8)
                                    | ((uint32_t)st.fogB << 16));

    const int32_t packed[46] = {
        rect.x0, rect.y0, rect.x1, rect.y1,
        (int32_t)(ctx.frame.fbp << 5), (int32_t)(ctx.frame.fbw != 0u ? ctx.frame.fbw : 1u),
        col, (int32_t)ctx.frame.psm, st.prim.iip ? 1 : 0,
        (int32_t)batch.vertices[0].r, (int32_t)batch.vertices[0].g,
        (int32_t)batch.vertices[0].b, (int32_t)batch.vertices[0].a,
        (int32_t)batch.vertices[1].r, (int32_t)batch.vertices[1].g,
        (int32_t)batch.vertices[1].b, (int32_t)batch.vertices[1].a,
        (int32_t)batch.vertices[2].r, (int32_t)batch.vertices[2].g,
        (int32_t)batch.vertices[2].b, (int32_t)batch.vertices[2].a,
        (int32_t)(ctx.zbuf.zbp << 5), (int32_t)ctx.zbuf.psm,
        ctx.zbuf.zmask ? 1 : 0, ztst,
        st.prim.tme ? 1 : 0, st.prim.fst ? 1 : 0,
        (int32_t)ctx.tex0.tbp0, (int32_t)(ctx.tex0.tbw != 0u ? ctx.tex0.tbw : 1u),
        (int32_t)(st.textureWidth ? st.textureWidth : 1u),
        (int32_t)(st.textureHeight ? st.textureHeight : 1u),
        (int32_t)(ctx.clamp & 3ull), (int32_t)((ctx.clamp >> 2) & 3ull),
        (int32_t)ctx.tex0.tcc, zte,
        // arg[35..44]
        alphaPack, blendPack, (int32_t)ctx.frame.fbmsk, (int32_t)(ctx.fba & 1ull),
        datePack, fogPack, fogCol,
        // uZvalI is unused when ROP_ZC_PROVIDED is defined -- this kernel supplies its own
        // interpolated depth. Passed as vertex 2's z so the slot is never a stale value if the
        // guard is ever removed.
        (int32_t)(uint32_t)batch.vertices[2].z,
        (int32_t)ctx.tex0.psm, (int32_t)ctx.tex0.cbp,
        (int32_t)ctx.tex0.csa   // 12.3268: PSMT4HL/HH select their 16-entry CLUT block with CSA
    };

    for (int i = 0; i < 46; ++i) argsOut[i] = packed[i];
    for (int i = 0; i < 20; ++i) fargsOut[i] = fargs[i];
    return true;
}

std::string GsTriangleKernelSource(bool vulkanDialect)
{
    return GlTriKernelSrc(vulkanDialect);
}

std::string GsSpriteKernelSource(bool vulkanDialect)
{
    return GlSpriteKernelSrc(vulkanDialect);
}

IGpuGsBackend *CreateGlComputeGsBackend()
{
    static GlGsBackend s_backend;
    return &s_backend;
}

// CreateVulkanGsBackend() MOVED to gs_vk_backend.cpp. It used to return nullptr here with the
// comment "the GL path was chosen because the Vulkan SDK is not installed". That condition no
// longer holds, and the deciding argument was a different one anyway: PCSX2's GS renderer is
// Vulkan, and PCSX2 is this project's practical GS specification because no GS User's Manual
// exists on this machine. Leaving a nullptr stub here would now be a SILENT wrong answer.

// --------------------------------------------------------------------------------------------
//  Phase 2 self-validation. Two properties, neither of which consults the CPU backend (12.2179):
//
//    BIJECTION  every (x,y) in the surface must map to a DISTINCT word address, and the set of
//               addresses must be exactly the surface's footprint. Checked by having each thread
//               atomically increment a hit counter at its own address; afterwards every touched
//               slot must read exactly 1. A permutation error shows up as a 0 and a 2.
//    ROUND TRIP a known pattern written through addrCT32 and read back through addrCT32 must
//               return what was written.
//
//  A bijection failure is decisive on its own: no reference implementation is needed to know that
//  two pixels writing the same word is wrong.
// --------------------------------------------------------------------------------------------
bool GlGsSelfTestSwizzle(uint32_t bw, uint32_t width, uint32_t height, uint32_t base)
{
    if (rlGetVersion() != RL_OPENGL_43)
    {
        std::fprintf(stderr, "[glgs] swizzle self-test SKIPPED: not a 4.3 context%c", 10);
        return false;
    }

    std::string src = std::string("#version 430") + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        "layout(std430, binding = 0) buffer Vram { uint word[]; };" + char(10) +
        "layout(std430, binding = 1) buffer Hits { uint hit[]; };" + char(10) +
        "uniform int uBwI; uniform int uWI; uniform int uHI; uniform int uModeI; uniform int uAccI;"
        "uniform int uBaseI;" + char(10) +
        "// 12.2181a: raylib RL_SHADER_UNIFORM_INT calls glUniform1iv. A GLSL `uniform uint` is a" + char(10) +
        "// type mismatch GL silently ignores, leaving it 0 -- which made every thread take the" + char(10) +
        "// early-out and produced an all-zero result that the self-test correctly called FAIL." + char(10) +
        "#define uBw uint(uBwI)" + char(10) +
        "#define uW uint(uWI)" + char(10) +
        "#define uH uint(uHI)" + char(10) +
        "#define uMode uint(uModeI)" + char(10) +
        "#define uAcc uint(uAccI)" + char(10) +
        kSwizzleGlsl + char(10) +
        "void main() {" + char(10) +
        "  uint x = gl_GlobalInvocationID.x; uint y = gl_GlobalInvocationID.y;" + char(10) +
        "  if (x >= uW || y >= uH) return;" + char(10) +
        "  uint a = addrCT32(uint(uBaseI), uBw, x, y);" + char(10) +
        "  if (uMode == 0u) { atomicAdd(hit[a], 1u); word[a] = 0xA5000000u | (y << 12) | x; }" + char(10) +
        "  else { uint want = 0xA5000000u | (y << 12) | x;" + char(10) +
        "         if (word[a] != want) atomicAdd(hit[uAcc], 1u); }" + char(10) +
        "}" + char(10);

    // 12.2351: this suite had no negative control. Modes 1-5 reach addrCT32; anything else
    // cannot apply here and now INVALIDATES the arm rather than printing a hollow PASS.
    const int mutMode = GlMutantMode();
    if (mutMode != 0 && !ApplyGlMutant(src, mutMode, "uint addrCT32(", "swizzleCT32"))
    {
        std::fprintf(stderr,
            "[glgs] swizzle arm INVALID: mutant %d did not apply, result carries no information%c",
            mutMode, 10);
        std::fflush(stderr);
        return false;
    }

    unsigned int prog = rlLoadComputeShaderProgram(rlCompileShader(src.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glgs] swizzle self-test FAILED: shader would not compile/link%c", 10);
        std::fflush(stderr);
        return false;
    }

    const uint32_t words = kVramWords;
    unsigned int vram = rlLoadShaderBuffer(words * 4u, nullptr, RL_DYNAMIC_COPY);
    unsigned int hits = rlLoadShaderBuffer(words * 4u, nullptr, RL_DYNAMIC_COPY);
    if (vram == 0u || hits == 0u)
    {
        std::fprintf(stderr, "[glgs] swizzle self-test FAILED: SSBO allocation returned 0%c", 10);
        rlUnloadShaderProgram(prog);
        return false;
    }

    const int locBw = rlGetLocationUniform(prog, "uBwI");
    const int locW  = rlGetLocationUniform(prog, "uWI");
    const int locH  = rlGetLocationUniform(prog, "uHI");
    const int locM  = rlGetLocationUniform(prog, "uModeI");
    const int locA  = rlGetLocationUniform(prog, "uAccI");
    const int locB  = rlGetLocationUniform(prog, "uBaseI");

    std::fprintf(stderr, "[glgs] uniform locations: bw=%d w=%d h=%d mode=%d (-1 means NOT FOUND)%c",
                 locBw, locW, locH, locM, 10); (void)locA;
    // 12.2184: a uniform that is DECLARED and USED but never UPLOADED stays 0 and makes the
    // base test silently vacuous -- the half-wired-probe trap, 4th occurrence. Assert it.
    if (locB < 0)
        std::fprintf(stderr, "[glgs] FATAL: uBaseI location=-1, base test would be VACUOUS%c", 10);
    auto dispatch = [&](unsigned int mode) {
        rlEnableShader(prog);
        rlSetUniform(locBw, &bw, RL_SHADER_UNIFORM_INT, 1);
        rlSetUniform(locW,  &width,  RL_SHADER_UNIFORM_INT, 1);
        rlSetUniform(locH,  &height, RL_SHADER_UNIFORM_INT, 1);
        rlSetUniform(locM,  &mode,   RL_SHADER_UNIFORM_INT, 1);
        const unsigned int accU = kVramWords - 1u;
        rlSetUniform(locA,  &accU,   RL_SHADER_UNIFORM_INT, 1);
        rlSetUniform(locB,  &base,   RL_SHADER_UNIFORM_INT, 1);
        rlBindShaderBuffer(vram, 0);
        rlBindShaderBuffer(hits, 1);
        rlComputeShaderDispatch((width + 7u) / 8u, (height + 7u) / 8u, 1u);
        rlDisableShader();
    };

    // ===== PLAN 12.2182: THE TWO DISPATCHES NEED A BARRIER BETWEEN THEM. =====
    // rlComputeShaderDispatch (rlgl.h:4464-4468) calls glDispatchCompute and NOTHING ELSE -- there
    // is no glMemoryBarrier, and rlgl exposes no wrapper for one (grep returns nothing). So mode 1
    // reading what mode 0 wrote is undefined behaviour; it happened to work on this NVIDIA driver,
    // which is exactly how such a bug survives to bite elsewhere.
    // 12.2184 CORRECTION: calling glGetBufferSubData a "portable barrier" was WRONG. It orders
    // the command stream; it does NOT flush incoherent shader-storage writes. Per GL 4.3 7.12.2
    // this needs glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT|GL_BUFFER_UPDATE_BARRIER_BIT).
    // 12.2186 FIXED: GsGlBarrier() below is that call. This comment is retained for the history,
    // not as a live defect -- it said "STILL UB" for one section after it stopped being true.
    // (The final results were already sound for this reason: every number reported comes back
    // through glGetBufferSubData, not through a CPU-side shadow copy.)
    dispatch(0u);            // write pattern + count address hits
    GsGlBarrier();
    dispatch(1u);            // read back through the same address function and compare
    GsGlBarrier();

    std::vector<unsigned int> hitBuf(words, 0u);
    rlReadShaderBuffer(hits, hitBuf.data(), words * 4u, 0);

    // ===== PLAN 12.2183: EXACT EQUALITY, AND THE ACCUMULATOR OUT OF THE SURFACE. =====
    // 12.2181 reported distinct = expected - 1 and explained it as "word 0 is the mismatch
    // accumulator". That was arithmetic, not isolation -- an off-by-one in the address function
    // would have produced the same number. The accumulator now lives in the LAST word of the 4 MB
    // buffer, which no CT32 surface under test can reach, so `distinct` must equal `expected`
    // EXACTLY. And the predicate is equality rather than the old `>=` inequality, which could admit
    // a permutation error that merely covered enough slots.
    const uint32_t accSlot = words - 1u;
    unsigned long long touched = 0ull, collisions = 0ull;
    for (uint32_t i = 0u; i < words; ++i)
    {
        if (i == accSlot) continue;
        if (hitBuf[i] == 1u) ++touched;
        else if (hitBuf[i] > 1u) ++collisions;
    }
    const unsigned long long expected = (unsigned long long)width * height;
    const unsigned long long mismatches = hitBuf[accSlot];

    const bool bijection = (collisions == 0ull) && (touched == expected);
    const bool roundTrip = (mismatches == 0ull);

    // ===== PLAN 12.2184: THE BIJECTION TEST HAS ZERO DISCRIMINATING POWER. =====
    // A critic ran six DIFFERENT address functions through the 12.2183 predicate -- including a
    // plain un-swizzled y*W+x, a transposed x*H+y, the Z32 block table, and one ignoring TBW
    // entirely -- and every one printed distinct=239616, collisions=0, mismatches=0 [PASS].
    // Of course it did: EVERY injective function is a bijection onto its image. The test could
    // never have distinguished the GS swizzle from any other permutation, so 12.2183's "Phase 2
    // verified the swizzle" was FALSE. It verified only that the function is injective.
    //
    // The missing property is POSITIONAL: not "how many addresses" but "WHICH address". That
    // needs an oracle, and refusing one here was the error. ps2_gs_memory.cpp is NOT on the
    // known-divergence list (COLCLAMP, SCANMSK, fog, CLUT) -- the swizzle is the one part of the
    // CPU path with no outstanding suspicion against it, and GPU_BACKEND_PLAN.md:85 already named
    // it as Phase 2's acceptance criterion. So: read the VRAM the shader wrote, and ask the CPU's
    // OWN ReadCT32 to fetch (x,y). If the GPU put the payload where the CPU looks for it, the two
    // address functions agree pixel-for-pixel. Every one of the six impostors fails this instantly.
    std::vector<unsigned int> vramBuf(words, 0u);
    rlReadShaderBuffer(vram, vramBuf.data(), words * 4u, 0);
    unsigned long long oracleBad = 0ull;
    unsigned int firstBadX = 0u, firstBadY = 0u, firstGot = 0u, firstWant = 0u;
    for (uint32_t y = 0u; y < height; ++y)
        for (uint32_t x = 0u; x < width; ++x)
        {
            const unsigned int want = 0xA5000000u | (y << 12) | x;
            const unsigned int got  = GSMem::ReadCT32(reinterpret_cast<uint8_t *>(vramBuf.data()), base, bw, x, y);
            if (got != want)
            {
                if (oracleBad == 0ull) { firstBadX = x; firstBadY = y; firstGot = got; firstWant = want; }
                ++oracleBad;
            }
        }
    const bool positional = (oracleBad == 0ull);
    std::fprintf(stderr,
                 "[glgs] swizzle CT32 bw=%u base=%u %ux%u : POSITIONAL vs CPU ReadCT32 -- disagreements="
                 "%llu of %llu%s [%s]%c",
                 bw, base, width, height, oracleBad, expected,
                 positional ? "" : " (first at x=?,y=? see next line)",
                 positional ? "PASS" : "FAIL", 10);
    if (!positional)
        std::fprintf(stderr, "[glgs]   first disagreement x=%u y=%u got=0x%08X want=0x%08X%c",
                     firstBadX, firstBadY, firstGot, firstWant, 10);

    std::fprintf(stderr,
                 "[glgs] swizzle CT32 bw=%u %ux%u : distinct addresses=%llu of %llu expected, "
                 "collisions=%llu, round-trip mismatches=%llu  [%s]%c",
                 bw, width, height, touched, expected, collisions, mismatches,
                 (bijection && roundTrip) ? "PASS" : "FAIL", 10);
    std::fflush(stderr);

    rlUnloadShaderBuffer(hits);
    rlUnloadShaderBuffer(vram);
    rlUnloadShaderProgram(prog);
    return bijection && roundTrip && positional;
}


// ============================================================================================
//  PLAN 12.2184 -- PHASE 3: TRIANGLE RASTERISATION IN COMPUTE, AND A TEST THAT IS NOT
//  AREA-INVARIANT.
// ============================================================================================
//
//  Rule mCCcxlix says: ask what the test would do if the code were WRONG. The obvious Phase 3 test
//  -- "covered pixel count vs analytic triangle area" -- fails that question badly. Area is
//  preserved under a transposed x/y, under a half-pixel offset, and under ANY fill rule, so it is
//  blind to the three errors a rasteriser is most likely to have.
//
//  WATERTIGHTNESS is not area-invariant. Split a rectangle along its diagonal into two triangles
//  and rasterise both: every pixel of the rectangle must be covered EXACTLY ONCE.
//      a fill rule that includes both shared edges  -> pixels covered TWICE along the diagonal
//      a fill rule that excludes both               -> pixels covered ZERO times (a seam)
//      a half-pixel offset                          -> the covered bbox moves
//      a transposed x/y                             -> the covered bbox transposes
//  None of those change the total area. All of them change this test. And it needs no oracle: the
//  correct answer is "exactly once", derivable from the geometry alone.
//
//  The GS rasterises in 12.4 fixed point with a top-left fill rule. This first cut works at integer
//  pixel centres and implements top-left explicitly; sub-pixel precision is Phase 3b, and sprites
//  are axis-aligned rectangles rather than two triangles (see GPU_BACKEND_PLAN) and are separate.

// ===== PLAN 12.2344: THE MUTANT IS NOW SHARED, BECAUSE THE CLUT TEST HAD NONE =====
// 12.2341 added GlGsSelfTestClut and reported 5/5. The mutants lived inside GlGsSelfTestIndexed and
// patched only ITS shader string, so no mutant ever touched the clut shader: five arms with ZERO
// demonstrated sensitivity, reported as a result. That is the fourth time this session a check has
// been published without evidence it can fail (12.2325 gateside, 12.2332 the P4 mutant that did not
// apply, 12.2337 the P8H arms, this). Lifting it to a shared helper makes the default "both tests
// are covered" rather than "whichever test I remembered".
//
// PS2X_GLGS_MUTATE=N selects the term to break:
//   1 page stride clamped   2 x-page term deleted   3 page-offset carry deleted
//   4 mask narrowed         5 base&31 deleted
//   6 CLUT x mask wrong     7 CLUT y shift wrong        (6/7 target the palette lookup in main())
    //   ... 14 Z compare  15 alpha GREATER  16 alpha LESS  17 alpha GEQUAL
    //   18 FBMSK polarity  19 FBA wrong bit  20 blend A/B swapped
    // 12.2365a: modes 16-19 were INSERTED BEFORE the blend row, so the blend mutant moved from 16
    // to 20. The first run mislabelled every result in this range -- "MUT 19" printed the FBA
    // spelling. Numbers assigned by table position are not stable under insertion; the ACTIVE line
    // printing the actual spelling is what made the shift visible.
struct GlMutSpelling { const char *from; const char *to; };
// 12.2360: FOUR spellings per mode, not three. The slots were P8 / P4 / CT32; PSMZ16 spells its
// page carry "(blockId >> 5u) << 12u" (4096 pixels per page) which matches none of them, so mutant 3
// printed FAILED TO APPLY on every Z16 arm. A fourth slot is the general fix -- a format whose
// spelling no slot matches has no control, and that is how PSMZ16 shipped with one.
// 12.2366a: EVERY MODE IS NAMED. Twice now an insertion has renumbered the modes after it --
// 12.2365 moved blend 16 -> 20, and 12.2366's "APPENDED, not inserted" comment was itself wrong
// because the blend row was already last, so the new rows went in BEFORE it and shifted it again.
// Position-derived identity is the defect. The name travels with the row, so the log says what was
// actually mutated regardless of where the row sits.
static const char *kGlMutName[26] = {
    "page-stride clamp", "x-page term", "page-offset carry", "address mask", "base&31",
    "CLUT x mask", "CLUT y shift", "CSM1 swizzle removed", "bilinear fx/fy swapped",
    "raster edge sign", "raster top-left rule", "tap corner duplicated", "texel-centre offset",
    "Z comparison", "alpha GREATER", "alpha LESS", "alpha GEQUAL", "FBMSK polarity",
    "FBA wrong bit", "DATE polarity", "depth write inverted", "blend A/B swapped",
    "CT24 preserve mask", "AFAIL depth suppression",
    // 12.2487: 48/48 was reported with ZERO mutants run, and the two mutations that would prove the
    // new C=Ad arms discriminate were not expressible -- no row in this table touched `da` or `cA`.
    "CT24 dest-alpha injection", "blend C=Ad selector"
};
static const GlMutSpelling kGlMut[26][4] = {
    { { "bw >> 1u;",   "max(bw >> 1u, 1u);"   }, { "(bw >> 1u)", "(max(bw >> 1u, 1u))" },
      { "pageY * bw",  "pageY * max(bw, 2u)"  }, { "pageY * bw", "pageY * max(bw, 2u)" } },
    { { "+ (x >> 7u)", "+ 0u"                 }, { "+ (x >> 7u)", "+ 0u"               },
      { "+ pageX;",    "+ 0u;"                }, { "+ pageX;",   "+ 0u;"                } },
    { { "(blockId >> 5u) << 13u", "0u"        }, { "(blockId >> 5u) << 14u", "0u"      },
      { "(by >> 1u) * 16u",       "0u"        },
      { "(blockId >> 5u) << 12u", "0u"        } },   // 12.2360: PSMZ16
    // 12.2360: Z16 alternatives. kGlMut's three slots are P8 / P4 / CT32; the Z formats reuse the
    // CT32 slot where the spelling matches and need their own where it does not.
    { { "& 0x3FFFFFu", "& 0x1FFFFFu"          }, { "& 0x1FFFFFu", "& 0xFFFFFu"         },
      { "& 0xFFFFFu",  "& 0x7FFFFu"           }, { "& 0x1FFFFFu", "& 0xFFFFFu"         } },
    { { "(base & 31u)", "(0u)"                }, { "(base & 31u)", "(0u)"              },
      { "(base & 31u)", "(0u)"                }, { "(base & 31u)", "(0u)"               } },
    { { "si & 15u",    "si & 7u"              }, { "si & 15u",    "si & 7u"            },
      { "si & 15u",    "si & 7u"              }, { "si & 15u", "si & 7u" } },
    { { "si >> 4u",    "si >> 3u"             }, { "si >> 4u",    "si >> 3u"           },
      { "si >> 4u",    "si >> 3u"             }, { "si >> 4u", "si >> 3u" } },
    // 12.2345: mode 8 REPRODUCES THE 12.2341 BUG -- it deletes the CSM1 bit3/bit4 swizzle from the
    // shader only, leaving the oracle correct. The clut arms MUST fail under it. If they pass, the
    // test still cannot see the defect it was just corrected for, and 5/5 means nothing.
    { { "(idx & ~0x18u) | ((idx & 0x08u) << 1u) | ((idx & 0x10u) >> 1u)", "idx" },
      { "(ix & ~0x18u) | ((ix & 0x08u) << 1u) | ((ix & 0x10u) >> 1u)",    "ix"  },
      { "(idx & ~0x18u) | ((idx & 0x08u) << 1u) | ((idx & 0x10u) >> 1u)", "idx" } },
    // 12.2347: mode 9 swaps fx and fy -- a COMPOSITION error. Every primitive stays live and
    // correct; only the order they are combined in is wrong. The bilinear oracle calls live
    // wrap/clut/lerp but ASSERTS the composition, so this is the one class of defect it cannot
    // get for free, and therefore the one that most needs a control.
    { { "fx, fy, 0u",  "fy, fx, 0u"           }, { "fx, fy, 0u",  "fy, fx, 0u"         },
      { "fx, fy, 0u",  "fy, fx, 0u"           }, { "fx, fy, 0u", "fy, fx, 0u" } },
    // 12.2351: raster-suite mutants. GlGsSelfTestSwizzle and GlGsSelfTestRaster had NO negative
    // control at all -- ten arms printing [PASS] in every run with zero demonstrated sensitivity,
    // while 12.2344 claimed covering a new test was "the default". Mode 10 flips the edge-function
    // sign (winding); mode 11 breaks the GS top-left fill rule, which 12.2185 records as a defect
    // that once rendered every clockwise triangle empty.
    { { "double(b.y - a.y) * double(p.x - a.x)", "double(b.y - a.y) * double(p.x - a.x) * 0.0" },
      { "double(b.y - a.y) * double(p.x - a.x)", "double(b.y - a.y) * double(p.x - a.x) * 0.0" },
      { "double(b.y - a.y) * double(p.x - a.x)", "double(b.y - a.y) * double(p.x - a.x) * 0.0" } },
    { { "(a.y == b.y && b.x > a.x) || (b.y < a.y)", "(a.y == b.y && b.x < a.x) || (b.y > a.y)" },
      { "(a.y == b.y && b.x > a.x) || (b.y < a.y)", "(a.y == b.y && b.x < a.x) || (b.y > a.y)" },
      { "(a.y == b.y && b.x > a.x) || (b.y < a.y)", "(a.y == b.y && b.x < a.x) || (b.y > a.y)" } },
    // 12.2353: the two composition defects 12.2347's comment NAMED as covered and were not.
    // Mode 12 transposes the tap corners (c10 and c01 swap); mode 13 drops the -0.5 texel-centre
    // offset. Both leave every primitive live and correct.
    { { "tap(u0, v0 + 1);", "tap(u0 + 1, v0);" }, { "tap(u0, v0 + 1);", "tap(u0 + 1, v0);" },
      { "tap(u0, v0 + 1);", "tap(u0 + 1, v0);" }, { "tap(u0, v0 + 1);", "tap(u0 + 1, v0);" } },
    { { "texUf - 0.5;", "texUf;" }, { "texUf - 0.5;", "texUf;" }, { "texUf - 0.5;", "texUf;" } },
    // 12.2358: mode 14 inverts the Z comparison, the only new term this increment adds.
    { { "(z >= storedZ)", "(z < storedZ)" }, { "(z >= storedZ)", "(z < storedZ)" },
      { "(z >= storedZ)", "(z < storedZ)" }, { "(z >= storedZ)", "(z < storedZ)" } },
    // 12.2363: mode 15 inverts the alpha comparison. 12.2364 gives it all three live ATST
    // branches -- the first version spelled only GREATER, so LESS and GEQUAL had no control and
    // the arms testing them reported INERT.
    { { "(sa > uAref)",  "(sa <= uAref)" }, { "(sa > uAref)",  "(sa <= uAref)" },
      { "(sa > uAref)",  "(sa <= uAref)" }, { "(sa > uAref)",  "(sa <= uAref)" } },
    // 12.2365: modes 17 and 18 exist because mutant 15 CANNOT reach the LESS and GEQUAL branches.
    // ApplyGlMutant tries the four spellings in order and takes the first that matches; the shader
    // contains all three ATST branches at once, so slot 0 always wins and only GREATER is ever
    // patched. Adding more spellings to one mode does not help -- it needs separate modes. This is
    // the correction to the comment 12.2364 shipped.
    { { "(sa < uAref)",  "(sa >= uAref)" }, { "(sa < uAref)",  "(sa >= uAref)" },
      { "(sa < uAref)",  "(sa >= uAref)" }, { "(sa < uAref)",  "(sa >= uAref)" } },
    { { "(sa >= uAref)", "(sa < uAref)"  }, { "(sa >= uAref)", "(sa < uAref)"  },
      { "(sa >= uAref)", "(sa < uAref)"  }, { "(sa >= uAref)", "(sa < uAref)"  } },
    // 12.2365: mode 19 inverts the FBMSK polarity -- a set bit must come from the DESTINATION.
    { { "(outv & ~fbm) | (dst & fbm)", "(outv & fbm) | (dst & ~fbm)" },
      { "(outv & ~fbm) | (dst & fbm)", "(outv & fbm) | (dst & ~fbm)" },
      { "(outv & ~fbm) | (dst & fbm)", "(outv & fbm) | (dst & ~fbm)" },
      { "(outv & ~fbm) | (dst & fbm)", "(outv & fbm) | (dst & ~fbm)" } },
    // 12.2365: mode 20 drops FBA.
    // 12.2365a: FBA sets the WRONG BIT rather than no bit. Replacing it with `|= 0u` made the
    // whole statement a no-op, the driver eliminated uFbaI, rlGetLocationUniform returned -1 and
    // the harness refused the arm as VACUOUS -- correctly, but it meant the mutant tested nothing.
    // A mutant must change behaviour without deleting the thing that carries it.
    { { "outv |= 0x80000000u", "outv |= 0x40000000u" },
      { "outv |= 0x80000000u", "outv |= 0x40000000u" },
      { "outv |= 0x80000000u", "outv |= 0x40000000u" },
      { "outv |= 0x80000000u", "outv |= 0x40000000u" } },
    // 12.2366: APPENDED, not inserted. 12.2365 inserted four modes before the blend row and
    // silently renumbered it 16 -> 20, mislabelling a whole matrix. New modes go at the end.
    // 21 inverts the DATE polarity; 22 suppresses the depth write.
    { { "== uDatm", "!= uDatm" }, { "== uDatm", "!= uDatm" },
      { "== uDatm", "!= uDatm" }, { "== uDatm", "!= uDatm" } },
    // 12.2366a: INVERT the depth write, do not delete it. Replacing the whole expression with
    // `zold` made `writeZ` dead, which made `uZmskI` dead, which the driver eliminated -- and the
    // arm reported FATAL: uniform missing. Identical to the FBA mutant defect 12.2365 fixed one
    // section earlier. A mutant must change behaviour without deleting the thing that carries it,
    // and I reproduced the violation immediately after writing that sentence down.
    { { "writeZ ? znew : zold", "writeZ ? zold : znew" },
      { "writeZ ? znew : zold", "writeZ ? zold : znew" },
      { "writeZ ? znew : zold", "writeZ ? zold : znew" },
      { "writeZ ? znew : zold", "writeZ ? zold : znew" } },
    // 12.2364: mode 16 inverts the blend's A/B operand order, turning (A-B) into (B-A).
    { { "pickC(uBa, rs, rd) - pickC(uBb, rs, rd)", "pickC(uBb, rs, rd) - pickC(uBa, rs, rd)" },
      { "pickC(uBa, rs, rd) - pickC(uBb, rs, rd)", "pickC(uBb, rs, rd) - pickC(uBa, rs, rd)" },
      { "pickC(uBa, rs, rd) - pickC(uBb, rs, rd)", "pickC(uBb, rs, rd) - pickC(uBa, rs, rd)" },
      { "pickC(uBa, rs, rd) - pickC(uBb, rs, rd)", "pickC(uBb, rs, rd) - pickC(uBa, rs, rd)" } },
    // 12.2367: mode 23 inverts the CT24 preserve mask -- the destination byte it must keep.
    // Placed after the LAST existing row, verified by the "};" that follows. 12.2366 asserted the
    // same thing and was wrong, so this time the name in kGlMutName is what the log reports.
    { { "(dst & 0xFF000000u) | (outv & 0x00FFFFFFu)", "(outv & 0xFF000000u) | (dst & 0x00FFFFFFu)" },
      { "(dst & 0xFF000000u) | (outv & 0x00FFFFFFu)", "(outv & 0xFF000000u) | (dst & 0x00FFFFFFu)" },
      { "(dst & 0xFF000000u) | (outv & 0x00FFFFFFu)", "(outv & 0xFF000000u) | (dst & 0x00FFFFFFu)" },
      { "(dst & 0xFF000000u) | (outv & 0x00FFFFFFu)", "(outv & 0xFF000000u) | (dst & 0x00FFFFFFu)" } },
    // 12.2369: mode 24 drops the AFAIL=FB_ONLY depth suppression -- the `apass` term in writeZ,
    // which NO mutant reached and NO arm exercised (every arm had afail=0 or zmsk=1).
    { { "zpass && apass && (uZmskI == 0)", "zpass && (uZmskI == 0)" },
      { "zpass && apass && (uZmskI == 0)", "zpass && (uZmskI == 0)" },
      { "zpass && apass && (uZmskI == 0)", "zpass && (uZmskI == 0)" },
      { "zpass && apass && (uZmskI == 0)", "zpass && (uZmskI == 0)" } },
    // 12.2487: mode 25 removes 12.2483's CT24 dest-alpha injection. The `CT24 blend Ad` arm is the
    // only one on which that constant reaches the output, so this must kill exactly it.
    { { "int da = int((uFpsmI == 1) ? 128u : ((dst >> 24u) & 255u));", "int da = int((dst >> 24u) & 255u);" }, { "int da = int((uFpsmI == 1) ? 128u : ((dst >> 24u) & 255u));", "int da = int((dst >> 24u) & 255u);" }, { "int da = int((uFpsmI == 1) ? 128u : ((dst >> 24u) & 255u));", "int da = int((dst >> 24u) & 255u);" }, { "int da = int((uFpsmI == 1) ? 128u : ((dst >> 24u) & 255u));", "int da = int((dst >> 24u) & 255u);" } },
    // 12.2487: mode 26 makes the C=Ad selector read SOURCE alpha instead. Nothing in this table
    // touched cA, so "C=Ad is wired to Ad at all" had no control on this kernel.
    { { "(uBc == 1u) ? da", "(uBc == 1u) ? int(sa)" }, { "(uBc == 1u) ? da", "(uBc == 1u) ? int(sa)" }, { "(uBc == 1u) ? da", "(uBc == 1u) ? int(sa)" }, { "(uBc == 1u) ? da", "(uBc == 1u) ? int(sa)" } },
};

// Apply the selected mutant inside ONE named function of `src`. Returns true if it landed.
// `fnName` is the signature prefix to search from, e.g. "uint addrP8(" or "void main(".
static bool ApplyGlMutant(std::string &src, int mode, const char *fnName, const char *label)
{
    if (mode < 1 || mode > 26) return false;
    const std::size_t fnAt = src.find(fnName);
    if (fnAt == std::string::npos)
    {
        std::fprintf(stderr, "[glgs] %s MUTANT %d: function '%s' not in this shader%c",
                     label, mode, fnName, 10);
        return false;
    }
    // 12.2343: bound at the function's closing brace AND skip hits inside comments. 12.2339 bounded
    // only the start; addrP4's own body contains "(&0x3FFFFF, byte)" in a comment, one missing 'u'
    // away from making mutant 4 patch prose, print MUTANT ACTIVE, and let every arm PASS.
    const std::size_t fnEnd = src.find(std::string(1, char(10)) + "}", fnAt);
    auto inComment = [&src](std::size_t hit) {
        const std::size_t ls = src.rfind(char(10), hit);
        const std::size_t from = (ls == std::string::npos) ? 0u : ls + 1u;
        const std::size_t sl = src.find("//", from);
        return sl != std::string::npos && sl < hit;
    };
    for (int i = 0; i < 4; ++i)
    {
        std::size_t hit = src.find(kGlMut[mode - 1][i].from, fnAt);
        while (hit != std::string::npos && (fnEnd == std::string::npos || hit < fnEnd)
               && inComment(hit))
            hit = src.find(kGlMut[mode - 1][i].from, hit + 1u);
        if (hit != std::string::npos && (fnEnd == std::string::npos || hit < fnEnd))
        {
            // 12.2352: replace EVERY occurrence in the function, not the first. Mode 9's spelling
            // "fx, fy, 0u" appears once per channel; replacing only the first mutated RED alone,
            // so the composition control covered one of four lerp calls. Proven by the log: the
            // first mismatch was gpu=0xD6136D4C cpu=0xD6136D65 -- only byte 0 differs.
            const std::size_t flen = std::strlen(kGlMut[mode - 1][i].from);
            const std::size_t tlen = std::strlen(kGlMut[mode - 1][i].to);
            std::size_t at2 = hit;
            std::size_t end2 = fnEnd;
            int nrep = 0;
            while (at2 != std::string::npos && (end2 == std::string::npos || at2 < end2))
            {
                if (!inComment(at2))
                {
                    src.replace(at2, flen, kGlMut[mode - 1][i].to);
                    ++nrep;
                    if (end2 != std::string::npos) end2 += tlen - flen;
                    at2 = src.find(kGlMut[mode - 1][i].from, at2 + tlen);
                }
                else
                {
                    at2 = src.find(kGlMut[mode - 1][i].from, at2 + 1u);
                }
            }
            std::fprintf(stderr,
                "[glgs] %s MUTANT %d [%s] ACTIVE in %s: \"%s\" -> \"%s\" x%d (first at +%zu)%c",
                label, mode, kGlMutName[mode - 1], fnName,
                kGlMut[mode - 1][i].from, kGlMut[mode - 1][i].to, nrep, hit - fnAt, 10);
            std::fflush(stderr);
            return nrep > 0;
        }
    }
    std::fprintf(stderr, "[glgs] %s MUTANT %d FAILED TO APPLY in %s%c", label, mode, fnName, 10);
    std::fflush(stderr);
    return false;
}

// Read the mutant selection once. Presence-only would mean PS2X_GLGS_MUTATE=0 ENABLES it (12.2334).
static int GlMutantMode()
{
    static const int mode = []() {
        // 12.2357: an unparseable value used to mean "run mutant 1". PS2X_GLGS_MUTATE=off, =true
        // and =99 all silently produced a plausible matrix under the wrong label -- 12.2334's own
        // bug, one branch over. Refuse instead of guessing.
        const char *e = std::getenv("PS2X_GLGS_MUTATE");
        if (e == nullptr || e[0] == '0') return 0;
        char *endp = nullptr;
        const long v = std::strtol(e, &endp, 10);
        if (endp == e || *endp != 0 || v < 1 || v > 26)
        {
            std::fprintf(stderr,
                "[glgs] PS2X_GLGS_MUTATE=\"%s\" is not a mode in 1..26 -- REFUSING to guess%c",
                e, 10);
            std::fflush(stderr);
            return 0;
        }
        return (int)v;
    }();
    return mode;
}



// ===== PLAN 12.2354: A SIMPLER, UNIVERSAL INERTNESS RULE =====
// 12.2353 detected an inert mutant by running the clean and mutated shaders and comparing outputs.
// That works, but it needs a second dispatch and it only fits the two suites whose SSBO layout the
// helper knows. The same fact is available for free in EVERY suite:
//
//     under a mutant, a PASS means the mutation changed nothing observable.
//
// If the clean shader agrees with the oracle (which a clean run establishes) then
// "mutated == oracle" is equivalent to "mutated == clean". So a passing arm in a mutated run is by
// definition an inert arm. No second run, no per-suite plumbing, and it applies to the address,
// swizzle and raster suites whose harnesses the 12.2353 helper could not reach.
//
// The one assumption is that the clean run passed. That is checked by running clean first, which is
// the first row of every matrix in this file anyway. Stated so it is not silently relied on.
// ===== PLAN 12.2357: the 12.2353 two-dispatch helpers are DELETED =====
// RunGlProgram / MutantChangedAnything became unreferenced when 12.2354 replaced them with the
// universal rule. ~90 lines with no caller, in a build with no /W4 so MSVC C4505 never fires --
// it would have rotted silently, and it already did not fit the PSMZ24 path added afterwards.

bool GlGsSelfTestIndexed(uint32_t psm, uint32_t bw, uint32_t width, uint32_t height, uint32_t base)
{
    // 12.2337: three formats. PSMT8H reuses addrCT32 -- already validated by the CT32 arms
    // (12.2179/12.2185) -- because a T8H texel IS a CT32 word whose alpha lane holds the index.
    const bool isP8  = (psm == 19u);
    const bool isP4  = (psm == 20u);
    const bool isP8H = (psm == 27u);
    const bool isZ24 = (psm == 49u);   // 12.2356: depth, measured live by 12.2355
    const bool isZ16 = (psm == 50u);
    const char *name = isZ16 ? "PSMZ16" : isZ24 ? "PSMZ24"
                     : (isP8H ? "PSMT8H" : (isP8 ? "PSMT8" : "PSMT4"));
    (void)isP4;
    if (rlGetVersion() != RL_OPENGL_43)
    {
        std::fprintf(stderr, "[glgs] %s addr self-test SKIPPED: not a 4.3 context%c", name, 10);
        return false;
    }
    if (width == 0u || height == 0u) return false;

    std::string src = std::string("#version 430") + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        "layout(std430, binding = 0) buffer Out { uint outAddr[]; };" + char(10) +
        // 12.2181a: RL_SHADER_UNIFORM_INT calls glUniform1iv; a GLSL `uniform uint` is a type
        // mismatch GL silently ignores, leaving it 0. Declare int, alias to uint.
        // 12.2334: uPsmI removed -- declared, never queried, never uploaded, never referenced.
        "uniform int uBwI; uniform int uWI; uniform int uHI; uniform int uBaseI;"
        + char(10) +
        "#define uBw uint(uBwI)" + char(10) +
        "#define uW uint(uWI)" + char(10) +
        "#define uH uint(uHI)" + char(10) +
        "#define uBase uint(uBaseI)" + char(10) +
        (isZ16 ? std::string(kSwizzleZ16Glsl)
               : isZ24 ? (std::string(kSwizzleGlsl) + char(10) + kSwizzleZ24Glsl)
               : (isP8H ? std::string(kSwizzleGlsl)
                        : std::string(isP8 ? kSwizzleP8Glsl : kSwizzleP4Glsl))) + char(10) +
        "void main() {" + char(10) +
        "  uint x = gl_GlobalInvocationID.x; uint y = gl_GlobalInvocationID.y;" + char(10) +
        "  if (x >= uW || y >= uH) return;" + char(10) +
        (isZ16 ? "  uint a = addrZ16(uBase, uBw, x, y);"
               : isZ24 ? "  uint a = addrZ24(uBase, uBw, x, y);"
               : (isP8H ? "  uint a = addrCT32(uBase, uBw, x, y);"
                        : (isP8 ? "  uint a = addrP8(uBase, uBw, x, y);"
                                : "  uint a = addrP4(uBase, uBw, x, y);")))
        + char(10) +
        "  outAddr[y * uW + x] = a;" + char(10) +
        "}" + char(10);

    // ===== NEGATIVE CONTROL (12.2332) =====
    // A test that has never failed is not evidence. 12.2325 (gateside.py) and 12.2329 (the runlog
    // guard) were both tools that returned "clean" on the very case they existed to catch, and
    // neither was caught until someone tried to make them fail. So this test carries its own
    // mutant: PS2X_GLGS_MUTATE=1 reintroduces EXACTLY the 12.2326 defect -- the max(...,1) clamp on
    // the page stride -- which must make the bw=1 arms FAIL and leave bw>=2 passing. If a mutated
    // run passes, the test is vacuous and nothing it reports can be believed.
    // 12.2334: was `!= nullptr`, so PS2X_GLGS_MUTATE=0 -- the obvious way to DISABLE the control
    // -- silently enabled it, and the mutant's failure line was word-for-word identical to a real
    // regression. A run script carrying =0 would have produced a genuine-looking **FAIL** and sent
    // the next session hunting a shader that was correct. Project convention is e[0] != '0'.
    // 12.2348: A MUTANT THAT DID NOT APPLY INVALIDATES THE ARM. Previously the return was
    // discarded and the PASS line was keyed on the REQUESTED mode, so mutants 6-8 printed
    // "PASS (MUTANT)" on all 15 address arms after 15 "FAILED TO APPLY" lines, and the matrix
    // recorded 15/15 as if it were coverage. 12.2332's own invariant is that a mutated run which
    // passes is vacuous -- so a non-applying mutant must not be allowed to report a pass.
    const int mutMode = GlMutantMode();
    if (mutMode != 0
        && !ApplyGlMutant(src, mutMode,
                          isZ16 ? "uint addrZ16(" : isZ24 ? "uint addrZ24("
                                : (isP8H ? "uint addrCT32("
                                         : (isP8 ? "uint addrP8(" : "uint addrP4(")), name))
    {
        std::fprintf(stderr,
            "[glgs] %s addr arm INVALID: mutant %d did not apply, result carries no information%c",
            name, mutMode, 10);
        std::fflush(stderr);
        return false;
    }

    unsigned int prog = rlLoadComputeShaderProgram(rlCompileShader(src.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glgs] %s addr self-test FAILED: shader would not compile/link%c",
                     name, 10);
        std::fflush(stderr);
        return false;
    }

    const uint32_t n = width * height;
    unsigned int outBuf = rlLoadShaderBuffer(n * 4u, nullptr, RL_DYNAMIC_COPY);
    if (outBuf == 0u)
    {
        std::fprintf(stderr, "[glgs] %s addr self-test FAILED: SSBO allocation returned 0%c",
                     name, 10);
        rlUnloadShaderProgram(prog);
        return false;
    }

    const int locBw = rlGetLocationUniform(prog, "uBwI");
    const int locW  = rlGetLocationUniform(prog, "uWI");
    const int locH  = rlGetLocationUniform(prog, "uHI");
    const int locB  = rlGetLocationUniform(prog, "uBaseI");
    // 12.2184: a uniform DECLARED and USED but never UPLOADED stays 0 and makes the test silently
    // vacuous -- the half-wired-probe trap. Assert every one of them, not just the base.
    if (locBw < 0 || locW < 0 || locH < 0 || locB < 0)
    {
        std::fprintf(stderr,
            "[glgs] %s FATAL: uniform not found (bw=%d w=%d h=%d base=%d) -- test would be VACUOUS%c",
            name, locBw, locW, locH, locB, 10);
        std::fflush(stderr);
        rlUnloadShaderBuffer(outBuf);
        rlUnloadShaderProgram(prog);
        return false;
    }

    rlEnableShader(prog);
    rlSetUniform(locBw, &bw,     RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(locW,  &width,  RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(locH,  &height, RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(locB,  &base,   RL_SHADER_UNIFORM_INT, 1);
    rlBindShaderBuffer(outBuf, 0);
    rlComputeShaderDispatch((width + 7u) / 8u, (height + 7u) / 8u, 1u);
    rlDisableShader();
    GsGlBarrier();

    std::vector<unsigned int> got(n, 0xFFFFFFFFu);
    rlReadShaderBuffer(outBuf, got.data(), n * 4u, 0);

    // The GLSL masks internally (P8 &0x3FFFFF byte, P4 &0x7FFFFF nibble, 12.2331), so mask the
    // oracle identically -- otherwise every wrapped texel reads as a mismatch.
    // 12.2362: derived from MEMORY_SIZE / sizeof(PackedT) / UnpackedBitWidth in ps2_gs_memory.cpp,
    // not a literal typed here to match the one in the shader. See that function for why the
    // sub-byte case is spelled out rather than folded into a formula.
    const uint32_t mask = GSMem::AddrDomainWrapMask(psm);
    uint64_t bad = 0ull;
    // 12.2334: COUNT THE TEXELS THE MASK ACTUALLY AFFECTS. Measured across the original 7 arms:
    // zero. Both sides masked, so a wrong mask constant in the GLSL would have passed every arm --
    // the one change 12.2331 made in this area that the test could not see. Now it is reported.
    uint64_t masked = 0ull;
    uint32_t fx = 0u, fy = 0u, fgot = 0u, fwant = 0u;
    for (uint32_t y = 0u; y < height; ++y)
    {
        for (uint32_t x = 0u; x < width; ++x)
        {
            const uint32_t raw  = isZ16 ? GSMem::AddrZ16(base, bw, x, y)
                                        : isZ24 ? GSMem::AddrZ24(base, bw, x, y)
                                        : (isP8H ? GSMem::AddrP8H(base, bw, x, y)
                                                 : (isP8 ? GSMem::AddrP8(base, bw, x, y)
                                                         : GSMem::AddrP4(base, bw, x, y)));
            if (raw > mask) ++masked;
            const uint32_t want = raw & mask;
            const uint32_t g = got[y * width + x];
            if (g != want)
            {
                if (bad == 0ull) { fx = x; fy = y; fgot = g; fwant = want; }
                ++bad;
            }
        }
    }

    // 12.2357: THE MASK IS TWO-SIDED-INERT ON MOST ARMS AND NOTHING SAID SO.
    // 12.2334 added `masked` precisely because a wrong mask constant would pass every arm, and
    // 12.2352(4) established the rule for the clut suite: if the term under test is inert on BOTH
    // sides, a PASS carries no information. That rule was never applied here. Measured on a clean
    // run: 12 of 15 arms report maskFired=0. Those twelve cannot see a wrong mask, and the suite
    // reported them as "real passes".
    // Reported, not fatal: unlike `discrim` the mask is one term among five, and the arm still
    // covers the others. Silence was the defect, not the pass.
    if (masked == 0ull)
    {
        std::fprintf(stderr,
            "[glgs] %s addr arm NOTE: bw=%u %ux%u base=%u -- mask inert (0 texels above 0x%X),"
            " so this arm cannot detect a wrong mask constant%c",
            name, bw, width, height, base, mask, 10);
    }
    if (mutMode != 0 && bad == 0ull)   // 12.2354: a pass under a mutant is an INERT arm
    {
        // 12.2357: identify the arm. The INERT line printed only the format and the mode, so a
        // mutant run produced eleven indistinguishable lines and 12.2354's claim that blindness is
        // "printed per arm rather than inferred" was false -- the arms had to be recovered by
        // assuming call order.
        std::fprintf(stderr,
            "[glgs] %s addr arm INERT: bw=%u %ux%u base=%u -- mutant %d applied but the arm still"
            " matches the oracle%c",
            name, bw, width, height, base, mutMode, 10);
        std::fflush(stderr);
        rlUnloadShaderBuffer(outBuf);
        rlUnloadShaderProgram(prog);
        return false;
    }
    if (bad == 0ull)
    {
        std::fprintf(stderr,
            "[glgs] %s addr self-test PASS%s: bw=%u %ux%u base=%u -- %u texels, GPU == live CPU"
            "  (maskFired=%llu)%c",
            name, mutMode ? " (MUTANT)" : "", bw, width, height, base, n,
            (unsigned long long)masked, 10);
    }
    else
    {
        std::fprintf(stderr,
            "[glgs] %s addr self-test **FAIL**%s: bw=%u %ux%u base=%u -- %llu/%u mismatched;"
            " first at (%u,%u) gpu=%u cpu=%u%c",
            name, mutMode ? " (MUTANT -- EXPECTED, this is the negative control)" : "",
            bw, width, height, base, (unsigned long long)bad, n, fx, fy, fgot, fwant, 10);
    }
    std::fflush(stderr);
    rlUnloadShaderBuffer(outBuf);
    rlUnloadShaderProgram(prog);
    return bad == 0ull;
}

// ===== PLAN 12.2341: INDEX -> PALETTE -> COLOUR, COMPOSED, ON THE DRIVER =====
// Every arm so far compared an ADDRESS. This composes the whole indexed fetch: swizzled index read,
// sub-byte extraction, the CSM1 palette mapping, and the CT32 palette read -- and compares the
// resulting 32-bit COLOUR against the live CPU path.
//
// The CPU reference is exact rather than a reimplementation, because 12.2340 measured the sampler
// configuration and it collapses the live code to one expression:
//   * cpsm=0 (PSMCT32) for 100% of 1.02e9 lookups, and applyTexa RETURNS THE TEXEL UNCHANGED for
//     GS_PSM_CT32 (gs_cpu_backend.cpp, applyTexa first line) -- so TEXA cannot participate.
//   * csm=0 (CSM1) for 100%, so TEXCLUT (CBW/COU/COV) is not read and clutWidth is 1.
//   * csa=0 for 100%, so resolveClutIndex's clutBase is 0.
// 12.2345 CORRECTION: clutBase=0 does NOT make resolveClutIndex the identity. It ends with
// swizzleClutIndexCSM1, which SWAPS PALETTE ADDRESS BITS 3 AND 4 unconditionally on the CSM1
// branch. 12.2341 omitted that in BOTH the shader and the oracle, so the two agreed while both
// were wrong. The oracle now calls the live resolveClutIndex through Ps2xResolveClutIndexLive
// and the shader applies the swizzle explicitly.
bool GlGsSelfTestClut(uint32_t psm, uint32_t bw, uint32_t width, uint32_t height,
                      uint32_t tbp, uint32_t cbp)
{
    const bool isP8  = (psm == 19u);
    const bool isP4  = (psm == 20u);
    const bool isP8H = (psm == 27u);
    const char *name = isP8H ? "PSMT8H" : (isP8 ? "PSMT8" : "PSMT4");
    if (rlGetVersion() != RL_OPENGL_43)
    {
        std::fprintf(stderr, "[glgs] %s clut self-test SKIPPED: not a 4.3 context%c", name, 10);
        return false;
    }

    // --- build a VRAM image on the CPU through the LIVE writers ---
    std::vector<uint8_t> vram(kVramBytes, 0u);
    const uint32_t nIdx = isP4 ? 16u : 256u;
    // 12.2345: the CSM1 swizzle maps T4's 0..15 onto 0..23, so a 16-entry palette would leave
    // half the swizzled targets as untouched VRAM. Always write the full 256.
    const uint32_t nPal = 256u;
    for (uint32_t i = 0u; i < nPal; ++i)
    {
        // Distinct in all four channels per index, and never 0, so a read of untouched VRAM
        // cannot masquerade as a correct answer.
        // 12.2345a: EACH LANE MASKED. The previous form was (0x40+i) | ((0x11+i*3)<<16) | ...,
        // and (0x40+i) exceeds 0xFF for i>=192 while (0x11+i*3) exceeds 0xFF for i>=82 -- 176 of
        // 256 entries had a term overflow into the next byte. The comment claimed "distinct in all
        // four channels"; measured, green had 224 distinct values and alpha 167. The 32-bit words
        // stayed injective so the test still discriminated, but the stated property was false.
        const uint32_t col = ((0x40u + i) & 0xFFu)
                           | (((0x80u ^ i) & 0xFFu) << 8)
                           | (((0x11u + i * 3u) & 0xFFu) << 16)
                           | (((0xFFu - i) & 0xFFu) << 24);
        GSMem::WriteCT32(vram.data(), cbp, 1u, i & 0x0Fu, i >> 4, col);
    }
    for (uint32_t y = 0u; y < height; ++y)
        for (uint32_t x = 0u; x < width; ++x)
        {
            // 12.2345a: a hash, not (7x + 13y) % nIdx. With nIdx=16 both 7*16 and 13*16 are
            // 0 mod 16, so ANY address error translating the sample by a multiple of 16 in x or y
            // was invisible on both PSMT4 arms -- and 16 is exactly P4's block granularity, where
            // a swizzle slip is most likely.
            uint32_t hsh = x * 2654435761u + y * 2246822519u;
            hsh ^= hsh >> 13;  hsh *= 2654435761u;  hsh ^= hsh >> 16;
            const uint32_t idx = hsh % nIdx;
            if (isP4)       GSMem::WriteP4(vram.data(), tbp, bw, x, y, idx);
            else if (isP8)  GSMem::WriteP8(vram.data(), tbp, bw, x, y, idx);
            else            GSMem::WriteP8H(vram.data(), tbp, bw, x, y, idx);
        }

    std::string fetch;
    if (isP8)
        fetch = std::string("  uint a = addrP8(uTbp, uBw, x, y);")
              + "  uint idx = (word[a >> 2u] >> ((a & 3u) * 8u)) & 0xFFu;";
    else if (isP4)
        fetch = std::string("  uint a = addrP4(uTbp, uBw, x, y);  uint b = (a >> 1u) & 0x3FFFFFu;")
              + "  uint sh = ((b & 3u) * 8u) + ((a & 1u) * 4u);"
              + "  uint idx = (word[b >> 2u] >> sh) & 0x0Fu;";
    else
        fetch = std::string("  uint a = addrCT32(uTbp, uBw, x, y);")
              + "  uint idx = (word[a] >> 24u) & 0xFFu;";

    std::string src = std::string("#version 430") + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        "layout(std430, binding = 0) buffer Vram { uint word[]; };" + char(10) +
        "layout(std430, binding = 1) buffer Out  { uint outCol[]; };" + char(10) +
        "uniform int uBwI; uniform int uWI; uniform int uHI; uniform int uTbpI; uniform int uCbpI;"
        + char(10) +
        "#define uBw uint(uBwI)" + char(10) +
        "#define uW uint(uWI)" + char(10) +
        "#define uH uint(uHI)" + char(10) +
        "#define uTbp uint(uTbpI)" + char(10) +
        "#define uCbp uint(uCbpI)" + char(10) +
        kSwizzleGlsl + char(10) +
        (isP8 ? kSwizzleP8Glsl : (isP4 ? kSwizzleP4Glsl : "")) + char(10) +
        "void main() {" + char(10) +
        "  uint x = gl_GlobalInvocationID.x; uint y = gl_GlobalInvocationID.y;" + char(10) +
        "  if (x >= uW || y >= uH) return;" + char(10) +
        fetch + char(10) +
        // CSM1, cpsm=CT32, csa=0 -- the only configuration 12.2340 observed.
        // 12.2345: CSM1 swaps palette address bits 3 and 4 (swizzleClutIndexCSM1).
        "  uint si = (idx & ~0x18u) | ((idx & 0x08u) << 1u) | ((idx & 0x10u) >> 1u);" + char(10) +
        "  uint c = addrCT32(uCbp, 1u, si & 15u, si >> 4u);" + char(10) +
        "  outCol[y * uW + x] = word[c];" + char(10) +
        "}" + char(10);

    // 12.2344: the clut test gets the SAME negative control. Modes 1-5 break the address
    // function this format uses; modes 6-7 break the palette lookup in main(). Without this the
    // 5/5 in 12.2341 had no demonstrated sensitivity at all.
    const int mutMode = GlMutantMode();
    if (mutMode != 0)
    {
        const char *fn = (mutMode >= 6) ? "void main("
                                        : (isP8H ? "uint addrCT32("
                                                 : (isP8 ? "uint addrP8(" : "uint addrP4("));
        if (!ApplyGlMutant(src, mutMode, fn, name))   // 12.2348: non-applying mutant invalidates
        {
            std::fprintf(stderr,
                "[glgs] %s clut arm INVALID: mutant %d did not apply, result carries no information%c",
                name, mutMode, 10);
            std::fflush(stderr);
            return false;
        }
    }

    unsigned int prog = rlLoadComputeShaderProgram(rlCompileShader(src.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glgs] %s clut self-test FAILED: shader would not compile/link%c",
                     name, 10);
        std::fflush(stderr);
        return false;
    }

    const uint32_t n = width * height;
    unsigned int vbuf = rlLoadShaderBuffer(kVramBytes, vram.data(), RL_DYNAMIC_COPY);
    unsigned int obuf = rlLoadShaderBuffer(n * 4u, nullptr, RL_DYNAMIC_COPY);
    if (vbuf == 0u || obuf == 0u)
    {
        std::fprintf(stderr, "[glgs] %s clut self-test FAILED: SSBO allocation returned 0%c",
                     name, 10);
        rlUnloadShaderProgram(prog);
        return false;
    }
    const int lBw = rlGetLocationUniform(prog, "uBwI");
    const int lW  = rlGetLocationUniform(prog, "uWI");
    const int lH  = rlGetLocationUniform(prog, "uHI");
    const int lT  = rlGetLocationUniform(prog, "uTbpI");
    const int lC  = rlGetLocationUniform(prog, "uCbpI");
    if (lBw < 0 || lW < 0 || lH < 0 || lT < 0 || lC < 0)
    {
        std::fprintf(stderr, "[glgs] %s clut FATAL: uniform missing -- test would be VACUOUS%c",
                     name, 10);
        std::fflush(stderr);
        rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
        return false;
    }
    rlEnableShader(prog);
    rlSetUniform(lBw, &bw, RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lW,  &width, RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lH,  &height, RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lT,  &tbp, RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lC,  &cbp, RL_SHADER_UNIFORM_INT, 1);
    rlBindShaderBuffer(vbuf, 0);
    rlBindShaderBuffer(obuf, 1);
    rlComputeShaderDispatch((width + 7u) / 8u, (height + 7u) / 8u, 1u);
    rlDisableShader();
    GsGlBarrier();

    std::vector<unsigned int> got(n, 0xDEADBEEFu);
    rlReadShaderBuffer(obuf, got.data(), n * 4u, 0);

    uint64_t bad = 0ull, discrim = 0ull;
    uint32_t fx = 0u, fy = 0u, fg = 0u, fw = 0u;
    for (uint32_t y = 0u; y < height; ++y)
        for (uint32_t x = 0u; x < width; ++x)
        {
            const uint32_t idx = isP4 ? GSMem::ReadP4(vram.data(), tbp, bw, x, y)
                               : (isP8 ? GSMem::ReadP8(vram.data(), tbp, bw, x, y)
                                       : GSMem::ReadP8H(vram.data(), tbp, bw, x, y));
            // the live fetch, per 12.2340's measured configuration (see header comment)
            // 12.2345: through the LIVE resolveClutIndex, not a local restatement of it.
            const uint32_t ci = ::Ps2xResolveClutIndexLive(idx, 0u, 0u, 0u, psm);
            const uint32_t want = GSMem::ReadCT32(vram.data(), cbp, 1u, ci & 0x0Fu, ci >> 4);
            const uint32_t g = got[y * width + x];
            if (g != want) { if (bad == 0ull) { fx = x; fy = y; fg = g; fw = want; } ++bad; }
            // 12.2345a: zeroReads was a TAUTOLOGY -- every palette entry is non-zero, so bad==0
            // forces zeroReads==0 and the counter could never report anything on a passing arm.
            // Replaced with a real discrimination metric: how many texels would a shader WITHOUT
            // the CSM1 swizzle have got wrong? That is the 12.2341 defect, and it says how much
            // of this arm's evidence actually bears on the thing 12.2345 fixed.
            const uint32_t naive = GSMem::ReadCT32(vram.data(), cbp, 1u, idx & 0x0Fu, idx >> 4);
            if (naive != want) ++discrim;
        }

    // 12.2352: discrim == 0 MEANS THE SWIZZLE IS INERT ON BOTH SIDES. 12.2349 called the
    // two-sided state "not catchable by any test whose oracle shares an implementation". That was
    // wrong -- the harness already computed the detector and simply did not consult it. Under
    // PS2X_CPU_MUTATE=1 + GLGS_MUTATE=8 every arm reports discrim 8229 -> 0. Consulting it turns
    // the documented blind spot into a caught one.
    if (mutMode != 0 && bad == 0ull)   // 12.2354: a pass under a mutant is an INERT arm
    {
        std::fprintf(stderr,
            "[glgs] %s clut arm INERT: bw=%u %ux%u tbp=%u cbp=%u -- mutant %d applied but the arm"
            " still matches the oracle%c", name, bw, width, height, tbp, cbp, mutMode, 10);
        std::fflush(stderr);
        rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
        return false;
    }
    if (bad == 0ull && discrim == 0ull)
    {
        std::fprintf(stderr,
            "[glgs] %s clut INVALID: 0 texels discriminate the CSM1 swizzle -- the rule is inert on"
            " BOTH sides, so this PASS carries no information%c", name, 10);
        std::fflush(stderr);
        rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
        return false;
    }
    if (bad == 0ull)
        std::fprintf(stderr,
            "[glgs] %s clut PASS%s: bw=%u %ux%u tbp=%u cbp=%u -- %u texels, GPU colour == live CPU"
            "  (%llu/%u texels discriminate the CSM1 swizzle)%c",
            name, mutMode ? " (MUTANT)" : "", bw, width, height, tbp, cbp, n,
            (unsigned long long)discrim, n, 10);
    else
        std::fprintf(stderr,
            "[glgs] %s clut **FAIL**%s: bw=%u %ux%u tbp=%u cbp=%u -- %llu/%u wrong;"
            " first (%u,%u) gpu=0x%08X cpu=0x%08X%c",
            name, mutMode ? " (MUTANT -- EXPECTED)" : "",
            bw, width, height, tbp, cbp, (unsigned long long)bad, n, fx, fy, fg, fw, 10);
    std::fflush(stderr);
    rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
    return bad == 0ull;
}

// ===== PLAN 12.2347: THE FULL BILINEAR INDEXED SAMPLE, ON THE DRIVER =====
// The last piece of the sampler 12.2340 specified: wrap -> 4 swizzled index reads -> 4 CLUT
// fetches -> per-channel lerp. Compared against the live CPU primitives, not restatements of them:
//   wrap   -> Ps2xWrapTexCoordLive   (wrapTextureCoordinate)
//   index  -> GSMem::ReadP8/ReadP4/ReadP8H
//   clut   -> Ps2xResolveClutIndexLive + GSMem::ReadCT32
//   filter -> Ps2xLerpChannelLive     (lerpChannel)
//
// HONEST LIMIT: the four primitives are live, but the ORDER they are composed in is asserted from
// reading SampleTexture (gs_cpu_backend.cpp, the block after the s_noFilter early-out), not called.
// A composition error -- swapped fx/fy, taps at the wrong corners, the -0.5 offset dropped -- would
// not be caught by the primitives being right. Mutant 9 exists for exactly that: it swaps fx and fy
// in the shader, and the arms must fail.
//
// ROUNDING: lerpChannel ends in std::lround. GLSL round() is explicitly allowed to break .5 either
// way, so the shader uses floor(x + 0.5), which equals lround for x >= 0 -- and every value here is
// a channel in [0,255] interpolated with weights in [0,1], so it cannot go negative. Mismatches are
// reported split into "off by 1" (a rounding or float-precision difference) and "off by more"
// (a logic error), because collapsing them would let a real defect hide behind a tolerance.
bool GlGsSelfTestBilinear(uint32_t psm, uint32_t bw, uint32_t texW, uint32_t texH,
                          uint32_t tbp, uint32_t cbp, uint32_t wrapMode)
{
    const bool isP8  = (psm == 19u);
    const bool isP4  = (psm == 20u);
    const bool isP8H = (psm == 27u);
    const char *name = isP8H ? "PSMT8H" : (isP8 ? "PSMT8" : "PSMT4");
    const char *wname = (wrapMode == 0u) ? "REPEAT" : "CLAMP";
    if (rlGetVersion() != RL_OPENGL_43)
    {
        std::fprintf(stderr, "[glgs] %s bilinear SKIPPED: not a 4.3 context%c", name, 10);
        return false;
    }
    // 12.2340 measured only REPEAT and CLAMP live; refuse anything else rather than mis-render it.
    if (wrapMode > 1u)
    {
        std::fprintf(stderr, "[glgs] %s bilinear REFUSED: wrap mode %u never observed live%c",
                     name, wrapMode, 10);
        return false;
    }

    std::vector<uint8_t> vram(kVramBytes, 0u);
    const uint32_t nIdx = isP4 ? 16u : 256u;
    for (uint32_t i = 0u; i < 256u; ++i)
    {
        const uint32_t col = ((0x40u + i) & 0xFFu) | (((0x80u ^ i) & 0xFFu) << 8)
                           | (((0x11u + i * 3u) & 0xFFu) << 16) | (((0xFFu - i) & 0xFFu) << 24);
        GSMem::WriteCT32(vram.data(), cbp, 1u, i & 0x0Fu, i >> 4, col);
    }
    for (uint32_t y = 0u; y < texH; ++y)
        for (uint32_t x = 0u; x < texW; ++x)
        {
            uint32_t h = x * 2654435761u + y * 2246822519u;
            h ^= h >> 13;  h *= 2654435761u;  h ^= h >> 16;
            const uint32_t idx = h % nIdx;
            if (isP4)       GSMem::WriteP4(vram.data(), tbp, bw, x, y, idx);
            else if (isP8)  GSMem::WriteP8(vram.data(), tbp, bw, x, y, idx);
            else            GSMem::WriteP8H(vram.data(), tbp, bw, x, y, idx);
        }

    std::string fetch;
    if (isP8)
        fetch = "  uint a = addrP8(uTbp, uBw, uint(wx), uint(wy));"
                "  uint ix = (word[a >> 2u] >> ((a & 3u) * 8u)) & 0xFFu;";
    else if (isP4)
        fetch = "  uint a = addrP4(uTbp, uBw, uint(wx), uint(wy));  uint b = (a >> 1u) & 0x3FFFFFu;"
                "  uint ix = (word[b >> 2u] >> (((b & 3u) * 8u) + ((a & 1u) * 4u))) & 0x0Fu;";
    else
        fetch = "  uint a = addrCT32(uTbp, uBw, uint(wx), uint(wy));"
                "  uint ix = (word[a] >> 24u) & 0xFFu;";

    std::string src = std::string("#version 430") + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        "layout(std430, binding = 0) buffer Vram { uint word[]; };" + char(10) +
        "layout(std430, binding = 1) buffer Out  { uint outCol[]; };" + char(10) +
        "uniform int uBwI; uniform int uWI; uniform int uHI; uniform int uTbpI; uniform int uCbpI;"
        "uniform int uWrapI;" + char(10) +
        "#define uBw uint(uBwI)" + char(10) +
        "#define uW uint(uWI)" + char(10) +
        "#define uH uint(uHI)" + char(10) +
        "#define uTbp uint(uTbpI)" + char(10) +
        "#define uCbp uint(uCbpI)" + char(10) +
        kSwizzleGlsl + char(10) +
        (isP8 ? kSwizzleP8Glsl : (isP4 ? kSwizzleP4Glsl : "")) + char(10) +
        // wrapTextureCoordinate, REPEAT(0) and CLAMP(1) only -- the modes 12.2340 measured.
        "int wrapC(int c, int sz) {" + char(10) +
        "  if (uWrapI == 0) return int(uint(c) & uint(sz - 1));" + char(10) +
        "  return clamp(c, 0, sz - 1);" + char(10) +
        "}" + char(10) +
        "uint tap(int cx, int cy) {" + char(10) +
        "  int wx = wrapC(cx, int(uW));  int wy = wrapC(cy, int(uH));" + char(10) +
        fetch + char(10) +
        "  uint si = (ix & ~0x18u) | ((ix & 0x08u) << 1u) | ((ix & 0x10u) >> 1u);" + char(10) +
        "  return word[addrCT32(uCbp, 1u, si & 15u, si >> 4u)];" + char(10) +
        "}" + char(10) +
        "uint lerp4(uint c00, uint c10, uint c01, uint c11, float fx, float fy, uint sh) {" +
        char(10) +
        "  float a = float((c00 >> sh) & 0xFFu);  float b = float((c10 >> sh) & 0xFFu);" + char(10) +
        "  float c = float((c01 >> sh) & 0xFFu);  float d = float((c11 >> sh) & 0xFFu);" + char(10) +
        "  float top = a + (b - a) * fx;  float bot = c + (d - c) * fx;" + char(10) +
        // floor(x+0.5) == lround(x) for x >= 0; GLSL round() may break .5 either way.
        "  return uint(clamp(floor(top + (bot - top) * fy + 0.5), 0.0, 255.0)) << sh;" + char(10) +
        "}" + char(10) +
        "void main() {" + char(10) +
        "  uint px = gl_GlobalInvocationID.x; uint py = gl_GlobalInvocationID.y;" + char(10) +
        "  if (px >= uW || py >= uH) return;" + char(10) +
        // the same UVs the CPU side uses; the fractions exercise both fx and fy
        // 12.2352: the fractions VARY per pixel. They were fixed at +0.375/+0.625, so fx was
        // 0.875 and fy 0.125 for all 65,536 test pixels -- both exact dyadics, every intermediate
        // exactly representable in binary32, so "off-by-1: 0" was arithmetically forced and said
        // nothing about float determinism. It also meant the filter was tested at ONE weight pair.
        "  float texUf = float(px) + float((px * 5u + py * 3u) & 7u) * 0.125 + 0.0625;" + char(10) +
        "  float texVf = float(py) + float((px * 3u + py * 7u) & 7u) * 0.125 + 0.03125;" + char(10) +
        "  float sU = texUf - 0.5;  float sV = texVf - 0.5;" + char(10) +
        "  int u0 = int(floor(sU));  int v0 = int(floor(sV));" + char(10) +
        "  float fx = sU - float(u0);  float fy = sV - float(v0);" + char(10) +
        "  uint c00 = tap(u0, v0);  uint c10 = tap(u0 + 1, v0);" + char(10) +
        "  uint c01 = tap(u0, v0 + 1);  uint c11 = tap(u0 + 1, v0 + 1);" + char(10) +
        "  uint r = lerp4(c00, c10, c01, c11, fx, fy, 0u)" + char(10) +
        "         | lerp4(c00, c10, c01, c11, fx, fy, 8u)" + char(10) +
        "         | lerp4(c00, c10, c01, c11, fx, fy, 16u)" + char(10) +
        "         | lerp4(c00, c10, c01, c11, fx, fy, 24u);" + char(10) +
        "  outCol[py * uW + px] = r;" + char(10) +
        "}" + char(10);

    const int mutMode = GlMutantMode();
    if (mutMode != 0)
    {
        const char *fn = (mutMode >= 6) ? "uint tap("
                                        : (isP8H ? "uint addrCT32("
                                                 : (isP8 ? "uint addrP8(" : "uint addrP4("));
        if (mutMode == 9 || mutMode == 12 || mutMode == 13) fn = "void main(";
        if (!ApplyGlMutant(src, mutMode, fn, name))   // 12.2348: non-applying mutant invalidates
        {
            std::fprintf(stderr,
                "[glgs] %s bilinear arm INVALID: mutant %d did not apply, no information%c",
                name, mutMode, 10);
            std::fflush(stderr);
            return false;
        }
    }

    unsigned int prog = rlLoadComputeShaderProgram(rlCompileShader(src.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glgs] %s bilinear FAILED: shader would not compile/link%c", name, 10);
        std::fflush(stderr);
        return false;
    }

    const uint32_t n = texW * texH;
    unsigned int vbuf = rlLoadShaderBuffer(kVramBytes, vram.data(), RL_DYNAMIC_COPY);
    unsigned int obuf = rlLoadShaderBuffer(n * 4u, nullptr, RL_DYNAMIC_COPY);
    if (vbuf == 0u || obuf == 0u)
    {
        std::fprintf(stderr, "[glgs] %s bilinear FAILED: SSBO allocation returned 0%c", name, 10);
        rlUnloadShaderProgram(prog);
        return false;
    }
    const int lBw = rlGetLocationUniform(prog, "uBwI");
    const int lW  = rlGetLocationUniform(prog, "uWI");
    const int lH  = rlGetLocationUniform(prog, "uHI");
    const int lT  = rlGetLocationUniform(prog, "uTbpI");
    const int lC  = rlGetLocationUniform(prog, "uCbpI");
    const int lWr = rlGetLocationUniform(prog, "uWrapI");
    if (lBw < 0 || lW < 0 || lH < 0 || lT < 0 || lC < 0 || lWr < 0)
    {
        std::fprintf(stderr, "[glgs] %s bilinear FATAL: uniform missing -- test VACUOUS%c", name, 10);
        std::fflush(stderr);
        rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
        return false;
    }
    rlEnableShader(prog);
    rlSetUniform(lBw, &bw,   RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lW,  &texW, RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lH,  &texH, RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lT,  &tbp,  RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lC,  &cbp,  RL_SHADER_UNIFORM_INT, 1);
    rlSetUniform(lWr, &wrapMode, RL_SHADER_UNIFORM_INT, 1);
    rlBindShaderBuffer(vbuf, 0);
    rlBindShaderBuffer(obuf, 1);
    rlComputeShaderDispatch((texW + 7u) / 8u, (texH + 7u) / 8u, 1u);
    rlDisableShader();
    GsGlBarrier();

    std::vector<unsigned int> got(n, 0xDEADBEEFu);
    rlReadShaderBuffer(obuf, got.data(), n * 4u, 0);

    auto cpuTap = [&](int cx, int cy) -> uint32_t {
        const int wx = ::Ps2xWrapTexCoordLive(cx, (int)texW, wrapMode, 0u, 0u);
        const int wy = ::Ps2xWrapTexCoordLive(cy, (int)texH, wrapMode, 0u, 0u);
        const uint32_t ix = isP4 ? GSMem::ReadP4(vram.data(), tbp, bw, (uint32_t)wx, (uint32_t)wy)
                          : (isP8 ? GSMem::ReadP8(vram.data(), tbp, bw, (uint32_t)wx, (uint32_t)wy)
                                  : GSMem::ReadP8H(vram.data(), tbp, bw, (uint32_t)wx, (uint32_t)wy));
        const uint32_t ci = ::Ps2xResolveClutIndexLive(ix, 0u, 0u, 0u, psm);
        return GSMem::ReadCT32(vram.data(), cbp, 1u, ci & 0x0Fu, ci >> 4);
    };

    uint64_t bad = 0ull, off1 = 0ull;
    uint32_t fx0 = 0u, fy0 = 0u, fg = 0u, fw = 0u;
    for (uint32_t py = 0u; py < texH; ++py)
        for (uint32_t px = 0u; px < texW; ++px)
        {
            const float texUf = (float)px + (float)((px * 5u + py * 3u) & 7u) * 0.125f + 0.0625f;
            const float texVf = (float)py + (float)((px * 3u + py * 7u) & 7u) * 0.125f + 0.03125f;
            const float sU = texUf - 0.5f, sV = texVf - 0.5f;
            const int u0 = (int)std::floor(sU), v0 = (int)std::floor(sV);
            const float fxw = sU - (float)u0, fyw = sV - (float)v0;
            const uint32_t c00 = cpuTap(u0, v0),     c10 = cpuTap(u0 + 1, v0);
            const uint32_t c01 = cpuTap(u0, v0 + 1), c11 = cpuTap(u0 + 1, v0 + 1);
            uint32_t want = 0u;
            for (uint32_t sh = 0u; sh < 32u; sh += 8u)
                want |= (::Ps2xLerpChannelLive((c00 >> sh) & 0xFFu, (c10 >> sh) & 0xFFu,
                                               (c01 >> sh) & 0xFFu, (c11 >> sh) & 0xFFu,
                                               fxw, fyw) & 0xFFu) << sh;
            const uint32_t g = got[py * texW + px];
            if (g != want)
            {
                bool all1 = true;
                for (uint32_t sh = 0u; sh < 32u; sh += 8u)
                {
                    const int dg = (int)((g >> sh) & 0xFFu) - (int)((want >> sh) & 0xFFu);
                    if (dg > 1 || dg < -1) all1 = false;
                }
                if (all1) ++off1;
                else { if (bad == 0ull) { fx0 = px; fy0 = py; fg = g; fw = want; } ++bad; }
            }
        }

    // 12.2352: off-by-1 counts toward the VERDICT. It was routed to `off1` and excluded from
    // `ok`, so an arm wrong by 1 in all four channels on all 16,384 pixels printed PASS -- and the
    // comment above claimed the split existed "so a real defect cannot hide behind a tolerance".
    // The split was the tolerance. A driver contracting a+(b-a)*fx into an FMA, or an 8-bit fixed
    // point lerp, is a <=1 delta and would have passed. Reported separately, judged together.
    const bool ok = (bad == 0ull && off1 == 0ull);
    if (mutMode != 0 && ok)            // 12.2354: a pass under a mutant is an INERT arm
    {
        std::fprintf(stderr,
            "[glgs] %s bilinear arm INERT: bw=%u %ux%u tbp=%u cbp=%u -- mutant %d applied but the"
            " arm still matches the oracle%c", name, bw, texW, texH, tbp, cbp, mutMode, 10);
        std::fflush(stderr);
        rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
        return false;
    }
    if (ok)
        std::fprintf(stderr,
            "[glgs] %s bilinear PASS%s: %s bw=%u %ux%u -- %u px, GPU == live CPU"
            "  (off-by-1 channels: %llu)%c",
            name, mutMode ? " (MUTANT)" : "", wname, bw, texW, texH, n,
            (unsigned long long)off1, 10);
    else
        std::fprintf(stderr,
            "[glgs] %s bilinear **FAIL**%s: %s bw=%u %ux%u -- %llu/%u wrong by >1;"
            " off-by-1 %llu; first (%u,%u) gpu=0x%08X cpu=0x%08X%c",
            name, mutMode ? " (MUTANT)" : "", wname, bw, texW, texH,
            (unsigned long long)bad, n, (unsigned long long)off1, fx0, fy0, fg, fw, 10);
    std::fflush(stderr);
    rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
    return ok;
}

// ===== PLAN 12.2358: THE FRAGMENT STAGE, INCREMENT 1 -- Z READ + Z COMPARE + COLOUR WRITE =====
// 12.2355 enumerated the 16 live framebuffer configurations. This is the first of them to get a
// GLSL form and a differential test, chosen because it is live (5.1% of pixels) and minimal:
//     ztst=2 (GEQUAL)  ate=0  date=0  abe=0  fpsm=0 (CT32)  zpsm=49 (Z24)  zmsk=1  fbmsk=0  fba=0
// It exercises the Z read through addrZ24, the GEQUAL comparison, and the colour write through
// addrCT32 -- without alpha test, blend, DATE, FBA or FBMSK, which land in later increments.
//
// The oracle is GSCpuBackend::TestWritePixelLive, i.e. THE LIVE WritePixel driven over a scratch
// VRAM buffer. 12.2345 established why that matters: an oracle that restates a live rule can share
// the shader's mistake and certify the bug. Here the CPU side is not a model of WritePixel, it IS
// WritePixel, so the only thing this test can be wrong about is the GLSL.
bool GlGsSelfTestFragment(uint32_t w, uint32_t h, uint32_t fbp, uint32_t fbw,
                          uint32_t zbp, uint32_t ztst,
                          uint32_t ate, uint32_t atst, uint32_t aref, uint32_t afail,
                          uint32_t abe, uint32_t bA, uint32_t bB, uint32_t bC, uint32_t bD,
                          uint32_t bFix, uint32_t fba, uint32_t fbmsk,
                          uint32_t date, uint32_t datm, uint32_t zmsk, uint32_t fpsm,
                          uint32_t zpsm)
{
    if (rlGetVersion() != RL_OPENGL_43)
    {
        std::fprintf(stderr, "[glgs] fragment SKIPPED: not a 4.3 context%c", 10);
        return false;
    }
    if (ztst != 1u && ztst != 2u)
    {
        // 12.2355 measured ZTST as only ever 1 (ALWAYS) or 2 (GEQUAL). Refuse the dead paths
        // rather than implement them speculatively.
        std::fprintf(stderr, "[glgs] fragment REFUSED: ztst=%u never observed live%c", ztst, 10);
        return false;
    }
    // 12.2363: ATST is only ever 2 (LESS), 5 (GEQUAL) or 6 (GREATER), and AFAIL only 0 (KEEP) or
    // 1 (FB_ONLY) -- 12.2355 / 12.2359. Refuse the dead paths rather than implement them blind.
    if (ate != 0u && atst != 2u && atst != 5u && atst != 6u)
    {
        std::fprintf(stderr, "[glgs] fragment REFUSED: atst=%u never observed live%c", atst, 10);
        return false;
    }
    if (afail > 1u)
    {
        std::fprintf(stderr, "[glgs] fragment REFUSED: afail=%u never observed live%c", afail, 10);
        return false;
    }
    // 12.2367: the destination is PSMCT32 (~95%) or PSMCT24 (5.1%). No 16-bit framebuffer occurs.
    if (fpsm != 0u && fpsm != 1u)
    {
        std::fprintf(stderr, "[glgs] fragment REFUSED: fpsm=%u never observed live%c", fpsm, 10);
        return false;
    }
    // 12.2368: depth is PSMZ24 (49) or PSMZ16 (50). No PSMZ32 occurs (12.2355).
    if (zpsm != 49u && zpsm != 50u)
    {
        std::fprintf(stderr, "[glgs] fragment REFUSED: zpsm=%u never observed live%c", zpsm, 10);
        return false;
    }

    std::vector<uint8_t> vram(kVramBytes, 0u);
    const uint32_t fbBase = fbp << 5;   // framePageBaseToBlock: FBP is in pages, addr wants blocks
    const uint32_t zBase  = zbp << 5;

    // Seed the destination and the depth buffer with values that vary per pixel, so a Z compare
    // that is stuck on one branch cannot pass by accident.
    for (uint32_t y = 0u; y < h; ++y)
        for (uint32_t x = 0u; x < w; ++x)
        {
            uint32_t d = x * 2654435761u + y * 2246822519u;
            d ^= d >> 13; d *= 2654435761u; d ^= d >> 16;
            if (fpsm == 1u) GSMem::WriteCT24(vram.data(), fbBase, fbw, x, y, d);
            // 12.2369: the DESTINATION ALPHA MUST VARY. It was seeded `d | 0xFF000000`, so the
            // MSB was 1 on every pixel: a datm=1 DATE arm passed everywhere (rejecting nothing) and
            // a datm=0 arm passed nowhere -- the latter wrote NOTHING and compared seed against
            // seed, a null arm that would have passed with blend, FBA, FBMSK, alpha and Z all
            // broken. 12.2364's claim that "the seeded destination varies it" described the source
            // alpha, not the destination.
            else            GSMem::WriteCT32(vram.data(), fbBase, fbw, x, y,
                                             (d & 0x00FFFFFFu) | ((d & 0x40u) ? 0xFF000000u
                                                                             : 0x30000000u));
            if (zpsm == 50u) GSMem::WriteZ16(vram.data(), zBase, fbw, x, y, (d >> 8) & 0xFFFFu);
            else             GSMem::WriteZ24(vram.data(), zBase, fbw, x, y, (d >> 8) & 0x00FFFFFFu);
        }
    const std::vector<uint8_t> seeded = vram;   // the GPU must start from the same VRAM

    // --- the live CPU fragment stage ---
    GSDrawState st{};
    st.context.frame.fbp = fbp;
    st.context.frame.fbw = fbw;
    st.context.frame.psm = static_cast<uint8_t>(fpsm);   // 12.2367: 0 = CT32, 1 = CT24
    st.context.frame.fbmsk = fbmsk;   // 12.2365
    st.context.zbuf.zbp = zbp;
    st.context.zbuf.psm = static_cast<uint8_t>(zpsm);   // 12.2368: 49 = Z24, 50 = Z16
    st.context.zbuf.zmask = (zmsk != 0u);   // 12.2366: the Z WRITE path
    // TEST layout (gs_cpu_backend.cpp:2126): ATE b0, ATST b1-3, AREF b4-11, AFAIL b12-13,
    // DATE b14, DATM b15, ZTE b16, ZTST b17-18. 12.2359 corrected a DATE/DATM mixup here.
    st.context.test = (1ull << 16) | (static_cast<uint64_t>(ztst) << 17)
                    | (static_cast<uint64_t>(ate & 1u))
                    | (static_cast<uint64_t>(atst & 7u) << 1)
                    | (static_cast<uint64_t>(aref & 0xFFu) << 4)
                    | (static_cast<uint64_t>(afail & 3u) << 12)
                    | (static_cast<uint64_t>(date & 1u) << 14)    // 12.2366: DATE is b14 (12.2359)
                    | (static_cast<uint64_t>(datm & 1u) << 15);   // DATM is b15
    st.context.fba = static_cast<uint64_t>(fba & 1u);   // 12.2365
    // 12.2364: ALPHA layout A b0-1, B b2-3, C b4-5, D b6-7, FIX b32-39 (12.2361).
    st.prim.abe = (abe != 0u);
    st.context.alpha = static_cast<uint64_t>(bA & 3u)
                     | (static_cast<uint64_t>(bB & 3u) << 2)
                     | (static_cast<uint64_t>(bC & 3u) << 4)
                     | (static_cast<uint64_t>(bD & 3u) << 6)
                     | (static_cast<uint64_t>(bFix & 0xFFu) << 32);
    st.context.scissor.x0 = 0u; st.context.scissor.y0 = 0u;
    st.context.scissor.x1 = w - 1u; st.context.scissor.y1 = h - 1u;

    auto srcOf = [&](uint32_t x, uint32_t y, uint32_t &z) {
        uint32_t v = x * 374761393u + y * 668265263u;
        v ^= v >> 15; v *= 2246822519u; v ^= v >> 13;
        z = (v >> 4) & 0x00FFFFFFu;     // spans both sides of the seeded depth
        return v;
    };
    for (uint32_t y = 0u; y < h; ++y)
        for (uint32_t x = 0u; x < w; ++x)
        {
            uint32_t z = 0u;
            const uint32_t v = srcOf(x, y, z);
            GSCpuBackend::TestWritePixelLive(vram.data(), kVramBytes, st, (int)x, (int)y, (int)z,
                                             (uint8_t)(v & 0xFFu), (uint8_t)((v >> 8) & 0xFFu),
                                             (uint8_t)((v >> 16) & 0xFFu),
                                             (uint8_t)((v >> 24) & 0xFFu), 0u);
        }

    // --- the same thing in GLSL, starting from the same seeded VRAM ---
    std::string src = std::string("#version 430") + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        "layout(std430, binding = 0) buffer Vram { uint word[]; };" + char(10) +
        "layout(std430, binding = 1) buffer Out  { uint outCol[]; };" + char(10) +
        "uniform int uBwI; uniform int uWI; uniform int uHI; uniform int uTbpI; uniform int uCbpI;"
        "uniform int uWrapI; uniform int uAlphaI; uniform int uBlendI;" + char(10) +
        "uniform int uFbaI; uniform int uFbmskI; uniform int uDateI; uniform int uZmskI;"
        "uniform int uFpsmI; uniform int uZpsmI;"
        + char(10) +
        "#define uDate ((uint(uDateI) >> 0u) & 1u)" + char(10) +
        "#define uDatm ((uint(uDateI) >> 1u) & 1u)" + char(10) +
        "#define uBw uint(uBwI)" + char(10) +
        "#define uW uint(uWI)" + char(10) +
        "#define uH uint(uHI)" + char(10) +
        "#define uFb uint(uTbpI)" + char(10) +   // reuse the harness uniform slots
        "#define uZb uint(uCbpI)" + char(10) +
        "#define uZtst uint(uWrapI)" + char(10) +
        // Packed exactly like TEST, so the shader and the register cannot drift apart in the way
        // 12.2359 found: ate b0, atst b1-3, aref b4-11, afail b12-13.
        "#define uAte   (uint(uAlphaI) & 1u)" + char(10) +
        "#define uAtst  ((uint(uAlphaI) >> 1u) & 7u)" + char(10) +
        "#define uAref  ((uint(uAlphaI) >> 4u) & 255u)" + char(10) +
        "#define uAfail ((uint(uAlphaI) >> 12u) & 3u)" + char(10) +
        // 12.2364: abe b0, A b1-2, B b3-4, C b5-6, D b7-8, FIX b9-16.
        "#define uAbe  (uint(uBlendI) & 1u)" + char(10) +
        "#define uBa   ((uint(uBlendI) >> 1u) & 3u)" + char(10) +
        "#define uBb   ((uint(uBlendI) >> 3u) & 3u)" + char(10) +
        "#define uBc   ((uint(uBlendI) >> 5u) & 3u)" + char(10) +
        "#define uBd   ((uint(uBlendI) >> 7u) & 3u)" + char(10) +
        "#define uBfix ((uint(uBlendI) >> 9u) & 255u)" + char(10) +
        // The live form (gs_cpu_backend.cpp, WritePixel):
        //   out = clampU8(((pick(A) - pick(B)) * cAlpha >> 7) + pick(D))
        // pick: 0 = source, 1 = dest, 2 = zero.  cAlpha: 0 = As, 1 = Ad, 2 = FIX.
        // ALPHA IS NOT BLENDED -- only R, G and B pass through the equation. Getting that wrong
        // would be invisible on any arm whose destination alpha equals its source alpha, which is
        // why the seeded destination varies it.
        "int pickC(uint sel, int cs, int cd) {" + char(10) +
        "  return (sel == 0u) ? cs : ((sel == 1u) ? cd : 0);" + char(10) +
        "}" + char(10) +
        kSwizzleGlsl + char(10) + kSwizzleZ24Glsl + char(10) + kSwizzleZ16Glsl + char(10) +
        "void main() {" + char(10) +
        "  uint x = gl_GlobalInvocationID.x; uint y = gl_GlobalInvocationID.y;" + char(10) +
        "  if (x >= uW || y >= uH) return;" + char(10) +
        "  uint v = x * 374761393u + y * 668265263u;" + char(10) +
        "  v ^= v >> 15u; v *= 2246822519u; v ^= v >> 13u;" + char(10) +
        "  uint z = (v >> 4u) & 0x00FFFFFFu;" + char(10) +
        "  uint fa = addrCT32(uFb, uBw, x, y);" + char(10) +
        // 12.2368: Z24 occupies a whole 32-bit slot; Z16 is a HALF-WORD inside one, so the byte
        // address decides which half. Getting the half wrong reads a neighbouring depth value,
        // which is a plausible-looking wrong answer rather than an obvious one.
        "  uint za = (uZpsmI == 50) ? addrZ16(uZb, uBw, x, y) : addrZ24(uZb, uBw, x, y);" + char(10) +
        "  uint zsh = (uZpsmI == 50) ? ((za & 1u) * 16u) : 0u;" + char(10) +
        "  uint zwi = (uZpsmI == 50) ? (za >> 1u) : za;" + char(10) +
        "  uint zmaskBits = (uZpsmI == 50) ? 0xFFFFu : 0x00FFFFFFu;" + char(10) +
        "  uint storedZ = (word[zwi] >> zsh) & zmaskBits;" + char(10) +
        // ZTST: 1 = ALWAYS, 2 = GEQUAL. 12.2355 measured no other value.
        // 12.2369: COMPARE THE CLAMPED z. The CPU does not compare the incoming z -- it compares
        // zUse, which is z masked to the zpsm width (gs_cpu_backend.cpp:4429-4445: 0x00FFFFFF for
        // Z24, 0xFFFF for Z16). The shader masked only the WRITE. For Z24 the seeded z is already
        // 24-bit so the two agree by construction; for Z16 a 24-bit z against a 16-bit storedZ
        // makes GEQUAL true on ~99.6% of pixels where the CPU says false. No arm caught it because
        // every Z16 row 12.2355 measured is ztst=1 (ALWAYS), so an arm set built from the measured
        // rows passes while the comparison is wrong -- a defect the measurement itself concealed.
        "  uint zc = z & zmaskBits;" + char(10) +
        "  bool zpass = (uZtst == 1u) ? true : (zc >= storedZ);" + char(10) +
        // 12.2363: alpha test. 2=LESS 5=GEQUAL 6=GREATER are the only live ATST values.
        "  uint sa = (v >> 24u) & 0xFFu;" + char(10) +
        "  bool apass = true;" + char(10) +
        "  if (uAte == 1u) {" + char(10) +
        "    if (uAtst == 2u) apass = (sa < uAref);" + char(10) +
        "    else if (uAtst == 5u) apass = (sa >= uAref);" + char(10) +
        "    else apass = (sa > uAref);" + char(10) +
        "  }" + char(10) +
        // AFAIL 0 = KEEP (write nothing), 1 = FB_ONLY (write colour, not Z). zmsk=1 means no Z is
        // written either way, so the two differ exactly in whether the colour lands.
        "  uint dst = word[fa];" + char(10) +
        // 12.2366: DATE compares the DESTINATION alpha MSB against DATM. CT32 destination only --
        // CT24 has no destination alpha and DATE always passes there (gs_cpu_backend.cpp:383).
        "  bool dpass = true;" + char(10) +
        // 12.2367: CT24 has no destination alpha, so DATE always passes there
        // (gs_cpu_backend.cpp:383). Modelling that is the difference between the two formats here.
        "  if (uDate == 1u && uFpsmI == 0) dpass = (((dst >> 31u) & 1u) == uDatm);" + char(10) +
        "  bool writeFb = dpass && zpass && (apass || uAfail == 1u);" + char(10) +
        // AFAIL=FB_ONLY suppresses the DEPTH write on alpha failure; KEEP suppresses both.
        "  bool writeZ = dpass && zpass && apass && (uZmskI == 0);" + char(10) +
        "  uint outv = v;" + char(10) +
        "  if (uAbe == 1u) {" + char(10) +
        "    int rs = int(v & 255u), gs = int((v >> 8u) & 255u), bs = int((v >> 16u) & 255u);" + char(10) +
        "    int rd = int(dst & 255u), gd = int((dst >> 8u) & 255u), bd = int((dst >> 16u) & 255u);" + char(10) +
        // 12.2483: PSMCT24 has no stored alpha, so the CPU reads the destination alpha as a
        // constant 0x80 (gs_cpu_backend.cpp:4425) and blends against that. This kernel read the
        // raw top byte, which for CT24 is whatever happened to be in VRAM. 12.2411 recorded the
        // fix; it went into kRopGlsl (:990, `dst = (dst & 0x00FFFFFF) | 0x80000000`) and NOT here,
        // and no arm could see it because none used C=Ad on a CT24 destination until 12.2482.
        // Measured before the fix: 16383 of 16384 pixels mismatched.
        //
        // 12.2487 RETRACTS the rationale that stood here. It said `da`-only was chosen
        // "deliberately" because `dst` feeds FBMSK preservation "and all three must see the byte
        // actually in memory". FALSE: the CPU injects at gs_cpu_backend.cpp:4434, BEFORE :4870's
        // `pixel = (pixel & ~fbmsk) | (fbrgba & fbmsk)`, so the CPU's FBMSK sees the INJECTED byte
        // and kRopGlsl's wholesale spelling is the one that matches. It is unobservable either way
        // -- cmpMask masks the CT24 top byte out of the comparison entirely -- so both forms give
        // the same result for different reasons, and only kRopGlsl's is right about FBMSK.
        "    int da = int((uFpsmI == 1) ? 128u : ((dst >> 24u) & 255u));" + char(10) +
        "    int cA = (uBc == 0u) ? int(sa) : ((uBc == 1u) ? da : int(uBfix));" + char(10) +
        "    int rr = clamp(((pickC(uBa, rs, rd) - pickC(uBb, rs, rd)) * cA >> 7)" + char(10) +
        "                   + pickC(uBd, rs, rd), 0, 255);" + char(10) +
        "    int gg = clamp(((pickC(uBa, gs, gd) - pickC(uBb, gs, gd)) * cA >> 7)" + char(10) +
        "                   + pickC(uBd, gs, gd), 0, 255);" + char(10) +
        "    int bb = clamp(((pickC(uBa, bs, bd) - pickC(uBb, bs, bd)) * cA >> 7)" + char(10) +
        "                   + pickC(uBd, bs, bd), 0, 255);" + char(10) +
        "    outv = uint(rr) | (uint(gg) << 8u) | (uint(bb) << 16u) | (sa << 24u);" + char(10) +
        "  }" + char(10) +
        // 12.2365: FBA then FBMSK, in the live order (gs_cpu_backend.cpp:4827 then :4841).
        // FBA sets alpha bit 7 and is suppressed for a PSMCT24 destination -- this arm is CT32,
        // so the suppression is asserted by construction here and is NOT tested. Recorded.
        // FBA is suppressed for a CT24 destination (gs_cpu_backend.cpp:4827-4828).
        "  if (uFbaI == 1 && uFpsmI == 0) outv |= 0x80000000u;" + char(10) +
        // FBMSK: a set bit is PRESERVED FROM THE DESTINATION, not from the source. Getting the
        // polarity backwards is the obvious slip and is exactly what mutant 19 checks.
        "  uint fbm = uint(uFbmskI);" + char(10) +
        "  if (fbm != 0u) outv = (outv & ~fbm) | (dst & fbm);" + char(10) +
        // 12.2367: PSMCT24 is a read-modify-write -- the destination's top byte is PRESERVED
        // (ps2_gs_memory.h:518, `value = (old & 0xFF000000) | (value & 0x00FFFFFF)`). The address
        // is CT32's, so only the store differs.
        "  if (uFpsmI == 1) outv = (dst & 0xFF000000u) | (outv & 0x00FFFFFFu);" + char(10) +
        "  outCol[y * uW + x] = writeFb ? outv : dst;" + char(10) +
        // Z24 is a read-modify-write: the top byte of the 32-bit slot is PRESERVED.
        "  uint zold = word[zwi];" + char(10) +
        "  uint znew = (uZpsmI == 50)" + char(10) +
        "            ? ((zold & ~(0xFFFFu << zsh)) | (zc << zsh))" + char(10) +
        "            : ((zold & 0xFF000000u) | zc);" + char(10) +
        "  outCol[uW * uH + y * uW + x] = writeZ ? znew : zold;" + char(10) +
        "}" + char(10);

    const int mutMode = GlMutantMode();
    if (mutMode != 0 && !ApplyGlMutant(src, mutMode, "void main(", "fragment"))
    {
        std::fprintf(stderr,
            "[glgs] fragment arm INVALID: mutant %d did not apply, no information%c", mutMode, 10);
        std::fflush(stderr);
        return false;
    }

    unsigned int prog = rlLoadComputeShaderProgram(rlCompileShader(src.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glgs] fragment FAILED: shader would not compile/link%c", 10);
        std::fflush(stderr);
        return false;
    }
    const uint32_t n = w * h;
    unsigned int vbuf = rlLoadShaderBuffer(kVramBytes, (void *)seeded.data(), RL_DYNAMIC_COPY);
    unsigned int obuf = rlLoadShaderBuffer(n * 8u, nullptr, RL_DYNAMIC_COPY);
    if (vbuf == 0u || obuf == 0u)
    {
        std::fprintf(stderr, "[glgs] fragment FAILED: SSBO allocation returned 0%c", 10);
        rlUnloadShaderProgram(prog);
        return false;
    }
    struct U { const char *nm; const uint32_t *v; };
    const uint32_t alphaPack = (ate & 1u) | ((atst & 7u) << 1) | ((aref & 0xFFu) << 4)
                             | ((afail & 3u) << 12);
    const uint32_t datePack = (date & 1u) | ((datm & 1u) << 1);
    const uint32_t blendPack = (abe & 1u) | ((bA & 3u) << 1) | ((bB & 3u) << 3)
                             | ((bC & 3u) << 5) | ((bD & 3u) << 7) | ((bFix & 0xFFu) << 9);
    const U us[] = { { "uBwI", &fbw }, { "uWI", &w }, { "uHI", &h },
                     { "uTbpI", &fbBase }, { "uCbpI", &zBase }, { "uWrapI", &ztst },
                     { "uAlphaI", &alphaPack }, { "uBlendI", &blendPack },
                     { "uFbaI", &fba }, { "uFbmskI", &fbmsk },
                     { "uDateI", &datePack }, { "uZmskI", &zmsk }, { "uFpsmI", &fpsm },
                     { "uZpsmI", &zpsm } };
    rlEnableShader(prog);
    for (const U &u : us)
    {
        const int loc = rlGetLocationUniform(prog, u.nm);
        if (loc < 0)
        {
            std::fprintf(stderr, "[glgs] fragment FATAL: uniform %s missing -- VACUOUS%c", u.nm, 10);
            std::fflush(stderr);
            rlDisableShader();
            rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
            return false;
        }
        rlSetUniform(loc, (void *)u.v, RL_SHADER_UNIFORM_INT, 1);
    }
    rlBindShaderBuffer(vbuf, 0);
    rlBindShaderBuffer(obuf, 1);
    rlComputeShaderDispatch((w + 7u) / 8u, (h + 7u) / 8u, 1u);
    rlDisableShader();
    GsGlBarrier();

    std::vector<unsigned int> got(n * 2u, 0xDEADBEEFu);
    rlReadShaderBuffer(obuf, got.data(), n * 8u, 0);

    uint64_t bad = 0ull, zkill = 0ull, akill = 0ull, zwrote = 0ull, zbadn = 0ull,
             dkill = 0ull;
    uint32_t fx = 0u, fy = 0u, fg = 0u, fw2 = 0u;
    for (uint32_t y = 0u; y < h; ++y)
        for (uint32_t x = 0u; x < w; ++x)
        {
            // What the LIVE stage left in the framebuffer.
            // 12.2367: read through the reader that matches the destination format. ReadCT24
            // returns the low 24 bits, so comparing a CT24 arm with ReadCT32 would compare a byte
            // the format does not own -- and the shader preserves it, so they would disagree.
            const uint32_t want = (fpsm == 1u)
                                ? GSMem::ReadCT24(vram.data(), fbBase, fbw, x, y)
                                : GSMem::ReadCT32(vram.data(), fbBase, fbw, x, y);
            if (fpsm == 1u) { /* compare only the 24 bits CT24 owns */ }
            // How many pixels the Z test actually rejected -- if this is 0 or n, the arm cannot
            // discriminate a broken comparison and the result carries no information (12.2352(4)).
            uint32_t z = 0u;
            const uint32_t v = srcOf(x, y, z);
            // 12.2369: read the stored depth through the reader that matches zpsm, and compare
            // the CLAMPED z. Using ReadZ24 for a Z16 arm read the wrong value at the wrong width,
            // so the discrimination counter -- the thing that decides whether the arm is INERT --
            // was itself miscomputed for the format 12.2368 had just added.
            const uint32_t zw = (zpsm == 50u) ? 0xFFFFu : 0x00FFFFFFu;
            const uint32_t sz = ((zpsm == 50u)
                    ? GSMem::ReadZ16(const_cast<uint8_t *>(seeded.data()), zBase, fbw, x, y)
                    : GSMem::ReadZ24(const_cast<uint8_t *>(seeded.data()), zBase, fbw, x, y)) & zw;
            if (!(ztst == 1u || (z & zw) >= sz)) ++zkill;
            if (ate != 0u)
            {
                const uint32_t sa = (v >> 24) & 0xFFu;
                const bool ap = (atst == 2u) ? (sa < aref)
                              : (atst == 5u) ? (sa >= aref) : (sa > aref);
                if (!ap) ++akill;
            }
            (void)v;
            if (date != 0u && fpsm == 0u)
            {
                uint32_t dseed = GSMem::ReadCT32(const_cast<uint8_t *>(seeded.data()),
                                                 fbBase, fbw, x, y);
                if ((((dseed >> 31) & 1u) != 0u) != (datm != 0u)) ++dkill;
            }
            const uint32_t cmpMask = (fpsm == 1u) ? 0x00FFFFFFu : 0xFFFFFFFFu;
            const uint32_t g = got[y * w + x] & cmpMask;
            if (g != (want & cmpMask))
            { if (bad == 0ull) { fx = x; fy = y; fg = g; fw2 = want & cmpMask; } ++bad; }
            // 12.2366: the DEPTH word, read RAW from the Z24 address so the preserved top byte is
            // compared too -- ReadZ24 would return only the low 24 bits and hide a lost byte.
            const uint32_t zaddr = (zpsm == 50u)
                                 ? (GSMem::AddrZ16(zBase, fbw, x, y) & GSMem::AddrDomainWrapMask(50u))
                                 : (GSMem::AddrZ24(zBase, fbw, x, y) & GSMem::AddrDomainWrapMask(49u));
            // the containing 32-bit slot, whichever half the format lives in
            const size_t zbyte = (zpsm == 50u) ? ((size_t)zaddr * 2u) : ((size_t)zaddr * 4u);
            const size_t zslot = (zbyte & ~(size_t)3u);
            uint32_t zwant = 0u, zseed = 0u;
            std::memcpy(&zwant, &vram[zslot], 4u);
            std::memcpy(&zseed, &seeded[zslot], 4u);
            const uint32_t zgot = got[n + y * w + x];
            if (zgot != zwant) ++zbadn;
            if (zwant != zseed) ++zwrote;
        }

    // 12.2363: BOTH gates must discriminate. An arm whose alpha test rejects nothing proves
    // nothing about the alpha test, however well the Z test is exercised.
    // 12.2366: if zmsk=0 the depth write must actually change something, or the arm cannot see a
    // broken Z write.
    const bool zwDisc = (zmsk != 0u) || (zwrote != 0ull);
    const bool zDisc = ((ztst == 1u) || (zkill != 0ull && zkill != (uint64_t)n)) && zwDisc;
    const bool aDisc = (ate == 0u) || (akill != 0ull && akill != (uint64_t)n);
    // 12.2369: DATE gets the same rule. 12.2366 claimed "the same rule as every other gate" while
    // DATE, FBA, FBMSK and blend had no rule at all -- which is precisely how a DATE arm that
    // rejected 100% of pixels was reported as a pass.
    const bool dDisc = (date == 0u) || (dkill != 0ull && dkill != (uint64_t)n);
    const bool discriminates = zDisc && aDisc && dDisc;
    bool ok = (bad == 0ull && zbadn == 0ull);
    // 12.2483: a MISMATCHING arm printed NOTHING. Every branch below is guarded by `ok`, so an arm
    // with bad != 0 fell through all of them and contributed only to the "46/47 ... ** SOME FAILED
    // **" tally -- no arm identity, no counts, no first offset. The suite could report a failure
    // while withholding every fact about it, which is how the CT24 DATE arm (12.2482) stayed
    // unattributed AND how any real divergence would have stayed invisible. Same signature as the
    // PASS line so the three outcomes are directly comparable.
    if (!ok)
        std::fprintf(stderr,
            "[glgs] fragment FAIL: ztst=%u ate=%u atst=%u aref=%u afail=%u abe=%u"
            " (A%uB%uC%uD%u FIX=%u) fba=%u fbmsk=0x%08X date=%u/%u zmsk=%u fpsm=%u zpsm=%u %ux%u"
            " -- %u px, colour mismatched %llu, depth mismatched %llu"
            "  (Z rejected %llu, alpha %llu, DATE %llu, depth written %llu)%c",
            ztst, ate, atst, aref, afail, abe, bA, bB, bC, bD, bFix, fba, fbmsk, date, datm, zmsk,
            fpsm, zpsm, w, h, n, (unsigned long long)bad, (unsigned long long)zbadn,
            (unsigned long long)zkill, (unsigned long long)akill,
            (unsigned long long)dkill, (unsigned long long)zwrote, 10);
    if (ok && !discriminates)
    {
        // 12.2482: this message named no arm. The fragment suite has been printing
        // "46/47 arms passed ** SOME FAILED **" for an unknown number of sections and the report
        // did not say WHICH of the 47, so the only way to find it was to re-derive the arm table
        // by hand -- which is how it stayed unfixed while 12.2477 quoted the 46 as the strongest
        // evidence in the project. An unattributable failure is a defect in the report, not just
        // in the arm. Same fields as the PASS line, plus the three discrimination terms.
        std::fprintf(stderr,
            "[glgs] fragment arm INERT: ztst=%u ate=%u atst=%u aref=%u afail=%u abe=%u"
            " (A%uB%uC%uD%u FIX=%u) fba=%u fbmsk=0x%08X date=%u/%u zmsk=%u fpsm=%u zpsm=%u %ux%u"
            " -- %u px, Z rejected %llu, alpha %llu, DATE %llu, depth written %llu"
            "  [zDisc=%u aDisc=%u dDisc=%u]"
            " -- a gate rejecting none or all cannot discriminate a broken comparison%c",
            ztst, ate, atst, aref, afail, abe, bA, bB, bC, bD, bFix, fba, fbmsk, date, datm, zmsk,
            fpsm, zpsm, w, h, n,
            (unsigned long long)zkill, (unsigned long long)akill,
            (unsigned long long)dkill, (unsigned long long)zwrote,
            (unsigned)zDisc, (unsigned)aDisc, (unsigned)dDisc, 10);
        ok = false;
    }
    else if (mutMode != 0 && ok)
    {
        std::fprintf(stderr,
            "[glgs] fragment arm INERT: mutant %d applied but the arm still matches the oracle%c",
            mutMode, 10);
        ok = false;
    }
    else if (ok)
        std::fprintf(stderr,
            "[glgs] fragment PASS: ztst=%u ate=%u atst=%u aref=%u afail=%u abe=%u"
            " (A%uB%uC%uD%u FIX=%u) fba=%u fbmsk=0x%08X date=%u/%u zmsk=%u fpsm=%u zpsm=%u %ux%u -- %u px,"
            " GPU == LIVE WritePixel  (Z rejected %llu, alpha %llu, DATE %llu, depth written %llu)%c",
            ztst, ate, atst, aref, afail, abe, bA, bB, bC, bD, bFix, fba, fbmsk, date, datm, zmsk,
            fpsm, zpsm, w, h, n, (unsigned long long)zkill, (unsigned long long)akill,
            (unsigned long long)dkill, (unsigned long long)zwrote, 10);
    else if (bad != 0ull || zbadn != 0ull)
        std::fprintf(stderr,
            "[glgs] fragment **FAIL**%s: ztst=%u %ux%u -- colour %llu/%u wrong, depth %llu wrong;"
            " first (%u,%u) gpu=0x%08X cpu=0x%08X%c",
            mutMode ? " (MUTANT -- EXPECTED)" : "", ztst, w, h,
            (unsigned long long)bad, n, (unsigned long long)zbadn, fx, fy, fg, fw2, 10);
    std::fflush(stderr);
    rlUnloadShaderBuffer(vbuf); rlUnloadShaderBuffer(obuf); rlUnloadShaderProgram(prog);
    return ok;
}

namespace {

const char *kRasterGlsl = R"GLSL(
// ===== 12.2185: THE EDGE FUNCTION MUST BE 64-BIT-EXACT, AND IT MUST NOT CARE ABOUT WINDING. =====
//
// (a) OVERFLOW. Vertices arrive as 12.4 fixed point over the FULL 16-bit range -- gs_frontend.cpp:1178
//     reads x,y as uint16_t, and ps2xApplyXyBias (:414-427) adds 0x8000 with wraparound. They are NOT
//     pre-clipped to the screen: gs_frontend.cpp:382 records that only 26 of 8,520 TRI_STRIP draws lie
//     wholly inside the viewport. Worst case |(b.x-a.x)(p.y-a.y) - (b.y-a.y)(p.x-a.x)| is 8,589,672,450,
//     which overflows int32 at a span of 2048 px -- and this title is already known for a 2048 px VU1
//     displacement. GpuGsCaps::int64InShader is false, so we use `double`: the DIFFERENCES fit in int
//     (<= 65535) and their products are exact in a 53-bit mantissa.
//
// (b) WINDING. The first version required e0>0 && e1>0 && e2>0, which renders every CLOCKWISE triangle
//     EMPTY -- measured 0 px against 1,056 for the same triangle wound the other way. The GS does not
//     cull, and the CPU backend handles both (gs_cpu_backend.cpp:6138, `winding = (denom<0) ? -1 : 1`).
//     Worse, gs_frontend.cpp:2126-2129 emits TRISTRIP as (v0,v1,v2),(v1,v2,v3),... with no winding
//     correction, so consecutive strip triangles ALTERNATE winding: about half of the triangles that
//     actually reach Submit would have silently vanished. 12.2187: that is ~half of ~2,420 submitted
//     triangles, not half of all geometry -- the population is dominated by sprites, which are
//     axis-aligned and unaffected. The watertightness test could never see it -- both of its triangles
//     are CCW. We normalise to CCW by swapping v1/v2, which keeps the top-left rule coherent.
double edge(ivec2 a, ivec2 b, ivec2 p)
{
    return double(b.x - a.x) * double(p.y - a.y) - double(b.y - a.y) * double(p.x - a.x);
}

// GS top-left fill rule. With edge() positive inside and y increasing DOWNWARD, a horizontal edge has
// its interior below it, so it is a TOP edge iff b.x > a.x; a vertical edge has its interior to the
// right, so it is a LEFT edge iff b.y < a.y. (The first version had the horizontal test inverted,
// which dropped the entire top row -- caught by watertightness, invisible to an area test.)
bool topLeft(ivec2 a, ivec2 b)
{
    return (a.y == b.y && b.x > a.x) || (b.y < a.y);
}

bool coveredWound(ivec2 v0, ivec2 v1, ivec2 v2, ivec2 p)
{
    double e0 = edge(v1, v2, p);
    double e1 = edge(v2, v0, p);
    double e2 = edge(v0, v1, p);
    bool i0 = (e0 > 0.0lf) || (e0 == 0.0lf && topLeft(v1, v2));
    bool i1 = (e1 > 0.0lf) || (e1 == 0.0lf && topLeft(v2, v0));
    bool i2 = (e2 > 0.0lf) || (e2 == 0.0lf && topLeft(v0, v1));
    return i0 && i1 && i2;
}

bool covered(ivec2 v0, ivec2 v1, ivec2 v2, ivec2 p)
{
    // Zero-area triangles cover nothing, in either winding.
    double area2 = edge(v0, v1, v2);
    if (area2 == 0.0lf) return false;
    if (area2 < 0.0lf) return coveredWound(v0, v2, v1, p);   // CW -> swap to CCW
    return coveredWound(v0, v1, v2, p);
}
)GLSL";

} // namespace

bool GlGsSelfTestRaster(uint32_t bw, uint32_t w, uint32_t h, uint32_t cw)
{
    if (rlGetVersion() != RL_OPENGL_43) return false;

    std::string src = std::string("#version 430") + char(10) +
        "layout(local_size_x = 8, local_size_y = 8) in;" + char(10) +
        "layout(std430, binding = 0) buffer Vram { uint word[]; };" + char(10) +
        "layout(std430, binding = 1) buffer Hits { uint hit[]; };" + char(10) +
        "uniform int uBwI; uniform int uWI; uniform int uHI; uniform int uTriI; uniform int uCwI;"
        "uniform int uLeakI;" + char(10) +
        "#define uBw uint(uBwI)" + char(10) +
        kSwizzleGlsl + char(10) + kRasterGlsl + char(10) +
        "void main() {" + char(10) +
        "  int x = int(gl_GlobalInvocationID.x); int y = int(gl_GlobalInvocationID.y);" + char(10) +
        "  if (x >= uWI + 8 || y >= uHI + 8) return;"   // 12.2185: margin, so strays are reachable + char(10) +
        "  int lk = uLeakI;"   // 12.2186 positive control: dilate the geometry to force a leak
        "  ivec2 a = ivec2(-lk, -lk); ivec2 b = ivec2(uWI + lk, -lk);" + char(10) +
        "  ivec2 c = ivec2(uWI + lk, uHI + lk); ivec2 d = ivec2(-lk, uHI + lk);" + char(10) +
        "  bool cw = (uCwI != 0);"
        "  bool hitTri = (uTriI == 0) ? (cw ? covered(a, c, b, ivec2(x, y))"
        "                                  : covered(a, b, c, ivec2(x, y)))" + char(10) +
        "                             : (cw ? covered(a, d, c, ivec2(x, y))"
        "                                  : covered(a, c, d, ivec2(x, y)));" + char(10) +
        "  if (!hitTri) return;" + char(10) +
        "  uint addr = addrCT32(0u, uBw, uint(x), uint(y));" + char(10) +
        "  atomicOr(hit[addr], 1u << uint(uTriI));" + char(10) +
        "  word[addr] = 0x5A000000u | (uint(y) << 12) | uint(x);" + char(10) +
        "}" + char(10);

    // 12.2351: the raster suite had no negative control either -- six arms printing [PASS] in
    // every run. Modes 10/11 break the edge function's sign term and the GS top-left fill rule;
    // 12.2185 records the top-left rule as a defect that once rendered every CW triangle empty.
    // Modes 1-9 target functions this shader does not contain, so they INVALIDATE rather than
    // silently pass.
    const int mutMode = GlMutantMode();
    if (mutMode != 0)
    {
        const char *fn = (mutMode == 11) ? "bool topLeft(" : "double edge(";
        if (!ApplyGlMutant(src, mutMode, fn, "raster"))
        {
            std::fprintf(stderr,
                "[glgs] raster arm INVALID: mutant %d did not apply, no information%c", mutMode, 10);
            std::fflush(stderr);
            return false;
        }
    }

    unsigned int prog = rlLoadComputeShaderProgram(rlCompileShader(src.c_str(), RL_COMPUTE_SHADER));
    if (prog == 0u)
    {
        std::fprintf(stderr, "[glgs] raster self-test FAILED: shader would not compile%c", 10);
        std::fflush(stderr);
        return false;
    }
    const uint32_t words = kVramWords;
    unsigned int vram = rlLoadShaderBuffer(words * 4u, nullptr, RL_DYNAMIC_COPY);
    unsigned int hits = rlLoadShaderBuffer(words * 4u, nullptr, RL_DYNAMIC_COPY);
    if (vram == 0u || hits == 0u) { rlUnloadShaderProgram(prog); return false; }

    const int lBw = rlGetLocationUniform(prog, "uBwI");
    const int lW  = rlGetLocationUniform(prog, "uWI");
    const int lH  = rlGetLocationUniform(prog, "uHI");
    const int lT  = rlGetLocationUniform(prog, "uTriI");
    const int lC  = rlGetLocationUniform(prog, "uCwI");
    const int lL  = rlGetLocationUniform(prog, "uLeakI");
    const unsigned int leak = (std::getenv("PS2X_GLGS_LEAK") != nullptr) ? 3u : 0u;
    // 12.2190: PS2X_GLGS_BWIMP=<n> feeds the SHADER a wrong bw while the CPU checker keeps the true
    // one. This is the actual impostor test; 12.2187 added the 64x40 case and then verified only that
    // the CORRECT shader still passes -- a vacuous-pass claim inside a section about vacuous passes.
    const unsigned int bwImp = (std::getenv("PS2X_GLGS_BWIMP") != nullptr)
                             ? static_cast<unsigned int>(std::strtoul(std::getenv("PS2X_GLGS_BWIMP"), nullptr, 10))
                             : bw;
    if (bwImp != bw)
        std::fprintf(stderr, "[glgs] BW-IMPOSTOR ACTIVE: shader bw=%u, checker bw=%u (expect FAIL)\n", bwImp, bw);
    if (lL < 0) std::fprintf(stderr, "[glgs] FATAL: uLeakI location=-1, leak control VACUOUS\n");
    if (lC < 0) std::fprintf(stderr, "[glgs] FATAL: uCwI location=-1, winding test VACUOUS\n");

    for (unsigned int tri = 0u; tri < 2u; ++tri)
    {
        rlEnableShader(prog);
        rlSetUniform(lBw, &bwImp, RL_SHADER_UNIFORM_INT, 1);   // 12.2190: shader-side only
        rlSetUniform(lW,  &w,   RL_SHADER_UNIFORM_INT, 1);
        rlSetUniform(lH,  &h,   RL_SHADER_UNIFORM_INT, 1);
        rlSetUniform(lT,  &tri, RL_SHADER_UNIFORM_INT, 1);
        rlSetUniform(lC,  &cw,  RL_SHADER_UNIFORM_INT, 1);
        rlSetUniform(lL,  &leak, RL_SHADER_UNIFORM_INT, 1);
        rlBindShaderBuffer(vram, 0);
        rlBindShaderBuffer(hits, 1);
        // 12.2186: the domain must actually BE w+8 x h+8. Widening only the shader guard (12.2185)
        // left the dispatch at (w+7)/8 x (h+7)/8 -- exactly 64x32 invocations for a 64x32 rect, i.e.
        // ZERO margin -- so `stray` could never fire and a leaking rasteriser passed. Same hole
        // 12.2184 pre-registered and 12.2185 claimed to close.
        rlComputeShaderDispatch((w + 8u + 7u) / 8u, (h + 8u + 7u) / 8u, 1u);
        rlDisableShader();
        // 12.2186: a REAL barrier, and this is the site that needed it. 12.2185 added GsGlBarrier()
        // to the swizzle test -- whose incoherence modes all yield a false FAIL -- and left the fake
        // one here, in the test whose `doubled` counter has a false-PASS channel.
        GsGlBarrier();
    }

    std::vector<unsigned int> hitBuf(words, 0u);
    rlReadShaderBuffer(hits, hitBuf.data(), words * 4u, 0);

    // ===== 12.2185: A COUNT CANNOT SAY *WHICH* TRIANGLE COVERED A PIXEL. =====
    // The previous check summed coverage and required exactly 1. A critic measured what that
    // licenses: "tri0 fills the whole domain, tri1 covers nothing", "the two triangles' outputs
    // SWAPPED", and "an arbitrary 2-way split with no edge function at all" ALL print
    // once=2048 twice=0 never=0 [PASS]. Any partition of the domain passes. That is rule mCCcl
    // reappearing one phase later: a counting test cannot validate a mapping.
    //
    // The shader now records IDENTITY, not count: atomicOr(hit[addr], 1u << tri). So 1 = tri0 only,
    // 2 = tri1 only, 3 = BOTH (double coverage), 0 = neither (a seam). And the expected value is
    // derived analytically per pixel rather than merely summed:
    //   tri0 = (0,0),(w,0),(w,h) and tri1 = (0,0),(w,h),(0,h) share the diagonal (0,0)-(w,h).
    //   The shared edge appears as c->a in tri0 (a LEFT edge under the top-left rule, so included)
    //   and as a->c in tri1 (neither top nor left, so excluded). Substituting into the edge
    //   function gives e = h*x - w*y, hence: tri0 owns h*x - w*y >= 0, tri1 owns the rest.
    static const uint32_t blk[32] = {0,1,4,5,16,17,20,21, 2,3,6,7,18,19,22,23,
                                     8,9,12,13,24,25,28,29, 10,11,14,15,26,27,30,31};
    static const uint32_t col[16] = {0,1,4,5,8,9,12,13, 2,3,6,7,10,11,14,15};
    auto addrCpu = [&](uint32_t x, uint32_t y) -> uint32_t {
        const uint32_t page = (y >> 5u) * bw + (x >> 6u);
        const uint32_t px = x & 63u, py = y & 31u;
        return (page * 2048u + blk[(py >> 3u) * 8u + (px >> 3u)] * 64u
                + ((py & 7u) >> 1u) * 16u + col[((py & 1u) * 8u) + (px & 7u)]) & 0xFFFFFu;
    };

    unsigned long long correct = 0ull, wrongTri = 0ull, doubled = 0ull, seam = 0ull;
    unsigned long long insideSet = 0ull;
    int minX = 1 << 30, minY = 1 << 30, maxX = -1, maxY = -1;
    for (uint32_t y = 0u; y < h; ++y)
        for (uint32_t x = 0u; x < w; ++x)
        {
            const unsigned int got = hitBuf[addrCpu(x, y)];
            const long long side = (long long)h * (long long)x - (long long)w * (long long)y;
            const unsigned int want = (side >= 0) ? 1u : 2u;
            if (got == 3u) { ++doubled; ++insideSet; }   // 12.2186: was omitted from insideSet,
                                                        // so each double-cover also inflated `stray`
            else if (got == 0u) ++seam;
            else if (got == want) { ++correct; ++insideSet; }
            else { ++wrongTri; ++insideSet; }
            if (got != 0u)
            {
                if ((int)x < minX) minX = (int)x;
                if ((int)x > maxX) maxX = (int)x;
                if ((int)y < minY) minY = (int)y;
                if ((int)y > maxY) maxY = (int)y;
            }
        }

    // STRAY: any set word anywhere in the 4 MB buffer that the rectangle does not account for.
    // The dispatch domain is now w+8 x h+8, so pixels outside the rect ARE evaluated and a
    // rasteriser that leaks past its own geometry has somewhere to show up.
    unsigned long long totalSet = 0ull;
    for (uint32_t i = 0u; i < words; ++i) if (hitBuf[i] != 0u) ++totalSet;
    const unsigned long long stray = (totalSet > insideSet) ? (totalSet - insideSet) : 0ull;

    const unsigned long long total = (unsigned long long)w * h;
    const bool ok = (correct == total) && (wrongTri == 0ull) && (doubled == 0ull)
                    && (seam == 0ull) && (stray == 0ull) && (total > 0ull);
    const bool bbox = (minX == 0) && (minY == 0) && (maxX == (int)w - 1) && (maxY == (int)h - 1);

    std::fprintf(stderr,
                 "[glgs] raster %ux%u %s%s POSITIONAL (per-tri identity): correctTri=%llu/%llu  "
                 "wrongTri=%llu  doubled=%llu  seam=%llu  stray=%llu | bbox=[%d..%d]x[%d..%d]  [%s]\n",
                 w, h, cw ? "CW " : "CCW", leak ? " LEAK-CONTROL" : "", correct, total, wrongTri, doubled, seam, stray,
                 minX, maxX, minY, maxY, (ok && bbox) ? "PASS" : "FAIL");
    std::fflush(stderr);

    rlUnloadShaderBuffer(hits);
    rlUnloadShaderBuffer(vram);
    rlUnloadShaderProgram(prog);
    return ok && bbox;
}

} // namespace ps2x::gs

