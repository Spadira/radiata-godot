// Runs a VU0 program (vcallms) through its translation (vunative/gen/vu0_*.cpp, written by vunative/vutrans.py --vu0).
// PS2X_VU0NATIVE=0 turns it off. PS2X_VU0NATIVE=check runs the interpreter as well and reports every difference.
#include "ps2_runtime.h"
#include "runtime/ps2_memory.h"
#include "../../../../vunative/vu1_native.h"
#include <cstdio>
#include <cstdlib>

#define VU0_IMAGE(n, k) bool vu0_##n(Vu1Native &); extern const uint16_t vu0_##n##_starts[];
#include "../../../../vunative/gen/vu0_table.inc"
#undef VU0_IMAGE
struct Vu0Image { uint64_t key; Vu1Function run; const uint16_t *starts; bool at[512]; };
#define VU0_IMAGE(n, k) {k, vu0_##n, vu0_##n##_starts, {}},
static Vu0Image s_images[] = {
#include "../../../../vunative/gen/vu0_table.inc"
};

// VU0's R register: one for the machine, not one per thread. Any start value but 0x3F800000 will do (that one never changes).
uint32_t g_ps2VuRandom = 0x3FAA3F17u;

int vu0NativeMode()
{
    static const int s_mode = [] { const char *e = std::getenv("PS2X_VU0NATIVE"); return e == nullptr ? 1 : e[0] == '0' ? 0 : e[0] == 'c' ? 2 : 1; }();
    return s_mode;
}

// false: no translation for this program, the interpreter has to run it
bool vu0RunNative(R5900Context *ctx, PS2Memory &memory, uint32_t start)
{
    static uint64_t s_generation = ~0ull; static const Vu0Image *s_image = nullptr;
    if (memory.getVU0CodeGeneration() != s_generation)
    {
        s_generation = memory.getVU0CodeGeneration(); const uint8_t *code = memory.getVU0Code(); uint64_t h = 0xcbf29ce484222325ull;
        for (uint32_t at = 0; at < 4096u; at += 8u) { uint64_t x; std::memcpy(&x, code + at, 8); h = (h ^ x) * 0x100000001b3ull; h ^= h >> 29; }
        static const bool s_ready = [] { for (Vu0Image &i : s_images) for (const uint16_t *s = i.starts; *s != 0xffffu; ++s) i.at[*s >> 3] = true; return true; }(); (void)s_ready;
        s_image = nullptr; for (const Vu0Image &i : s_images) if (i.key == h) s_image = &i;
        static unsigned s_loads = 0;
        if (s_image == nullptr && s_loads < 16u)
        {
            ++s_loads; char name[64]; std::snprintf(name, sizeof name, "vu0code_%016llx.bin", (unsigned long long)h); std::fprintf(stderr, "[vu0native] no translation for %s\n", name);
            if (std::FILE *f = std::fopen(name, "wb")) { std::fwrite(code, 1, 4096, f); std::fclose(f); }
        }
    }
    if (s_image == nullptr) return false;
    if (!s_image->at[(start >> 3) & 511u])
    {
        static bool s_told[512];
        if (!s_told[(start >> 3) & 511u]) { s_told[(start >> 3) & 511u] = true; std::fprintf(stderr, "[vu0native] program %u is interpreted\n", start); }
        return false;
    }

    int32_t vi[16]; for (int n = 0; n < 16; ++n) vi[n] = (int16_t)ctx->vi[n];
    vi[0] = 0; ctx->vu0_vf[0] = _mm_set_ps(1.0f, 0.0f, 0.0f, 0.0f);
    Vu1Native c{reinterpret_cast<float(*)[4]>(ctx->vu0_vf), vi, reinterpret_cast<float *>(&ctx->vu0_acc), ctx->vu0_q, ctx->vu0_p, ctx->vu0_i,
                g_ps2VuRandom, start, ctx->vu0_mac_flags, ctx->vu0_clip_flags, 0u, ctx->vu0_itop,
                memory.getVU0Data(), nullptr, nullptr};
    const unsigned mode = _mm_getcsr(), wanted = 0x1f80u | 0x6000u | 0x8040u;
    if (mode != wanted) _mm_setcsr(wanted);
    s_image->run(c);                                     // only complete programs are entries, so it always gets to the end
    if (mode != wanted) _mm_setcsr(mode);
    for (int n = 1; n < 16; ++n) ctx->vi[n] = (uint16_t)vi[n];
    ctx->vi[0] = 0; ctx->vu0_vf[0] = _mm_set_ps(1.0f, 0.0f, 0.0f, 0.0f);
    ctx->vu0_q = c.q; ctx->vu0_p = c.p; ctx->vu0_i = c.i; g_ps2VuRandom = c.r;
    ctx->vu0_clip_flags = ctx->vu0_clip_flags2 = c.clip; ctx->vu0_pc = ctx->vu0_tpc = c.pc; ctx->vu0_vpu_stat &= 0xFF00u; ctx->vu0_vpu_stat2 = 0;
    return true;
}

// The interpreter has just run the same program on ctx; other and data are the results of the translation.
void vu0Compare(const R5900Context *ctx, const R5900Context *other, const uint8_t *memory, const uint8_t *data, uint32_t start)
{
    static unsigned long long s_calls = 0, s_bad = 0, s_perStart[512]; ++s_calls; ++s_perStart[(start >> 3) & 511u]; char what[96] = "";
    for (int n = 1; n < 32 && !*what; ++n) if (std::memcmp(&ctx->vu0_vf[n], &other->vu0_vf[n], 16)) std::snprintf(what, sizeof what, "vf%d", n);
    for (int n = 1; n < 16 && !*what; ++n) if (ctx->vi[n] != other->vi[n]) std::snprintf(what, sizeof what, "vi%d %d not %d", n, other->vi[n], ctx->vi[n]);
    if (!*what && std::memcmp(&ctx->vu0_acc, &other->vu0_acc, 16)) std::snprintf(what, sizeof what, "acc");
    if (!*what && std::memcmp(&ctx->vu0_q, &other->vu0_q, 4)) std::snprintf(what, sizeof what, "q");
    if (!*what && ctx->vu0_clip_flags != other->vu0_clip_flags) std::snprintf(what, sizeof what, "clip");
    if (!*what && std::memcmp(memory, data, 4096)) std::snprintf(what, sizeof what, "memory");
    if (*what && ++s_bad <= 40) std::fprintf(stderr, "[vu0check] %03x differs: %s\n", start, what);
    if (s_calls % 20000 == 0)
    {
        std::fprintf(stderr, "[vu0check] %llu calls, %llu different; programs:", s_calls, s_bad);
        for (int n = 0; n < 512; ++n) if (s_perStart[n]) std::fprintf(stderr, " %d:%llu", n * 8, s_perStart[n]);
        std::fprintf(stderr, "\n"); std::fflush(stderr);
    }
}
