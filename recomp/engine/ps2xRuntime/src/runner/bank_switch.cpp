// Written by radiata-decomp tools/py/recomp_switch.py. Do not edit.
#include "ps2_runtime_macros.h"
#include "ps2_runtime.h"
#include "ps2_recompiled_functions.h"
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <vector>
#include "runtime/savestate_io.h"

extern const uint32_t g_ps2RecompiledFunctionTableBase;
extern const uint32_t g_ps2RecompiledFunctionTableSlotCount;
extern PS2Runtime::RecompiledFunction g_ps2RecompiledFunctionTable[];
void ps2RegisterBankVariant_b3();
void ps2RegisterBankVariant_b4();
void ps2RegisterBankVariant_b6();

namespace {
// The startup images as they were after setup, with the hooks installed on them.
std::vector<PS2Runtime::RecompiledFunction> s_startup[2];

PS2Runtime::RecompiledFunction *slots(uint32_t lo, uint32_t hi, size_t &n)
{
    const uint32_t first = (lo - g_ps2RecompiledFunctionTableBase) >> 2, last = (hi - g_ps2RecompiledFunctionTableBase) >> 2;
    n = (last < g_ps2RecompiledFunctionTableSlotCount ? last : g_ps2RecompiledFunctionTableSlotCount) - first;
    return g_ps2RecompiledFunctionTable + first;
}

void restoreStartup(int slot, uint32_t lo, uint32_t hi)
{
    size_t n = 0;
    PS2Runtime::RecompiledFunction *t = slots(lo, hi, n);
    std::copy_n(s_startup[slot].begin(), n, t);
}

uint32_t s_active[2] = {2u, 5u};                                // the base build starts with these
PS2Runtime::RecompiledFunction s_activate = nullptr;

bool selectImage(int slot, uint32_t index)                      // false: not an image for this place
{
    bool known = true;
    if (index != s_active[slot]) switch (index)                // the same image again: its hooks stay
    {
    case 2u: if (slot == 0) restoreStartup(slot, 0x381180u, 0x3f5800u); else known = false; break;
    case 3u: if (slot == 0) ps2RegisterBankVariant_b3(); else known = false; break;
    case 4u: if (slot == 0) ps2RegisterBankVariant_b4(); else known = false; break;
    case 5u: if (slot == 1) restoreStartup(slot, 0x3f5800u, 0x41b000u); else known = false; break;
    case 6u: if (slot == 1) ps2RegisterBankVariant_b6(); else known = false; break;
    default: known = false; break;
    }
    if (known) s_active[slot] = index;
    return known;
}

void activateModule(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
{
    const uint32_t base = GPR_U32(ctx, 4);
    if (base == 0x381180u || base == 0x3f5800u)
    {
        uint16_t index = 0u;
        std::memcpy(&index, rdram + (base & PS2_RAM_MASK) + 4u, sizeof(index));
        const int slot = base == 0x381180u ? 0 : 1;
        const uint32_t before = s_active[slot];
        const bool known = selectImage(slot, index);
        std::fprintf(stderr, "[bank] 0x%08X: image %u -> %u%s\n", base, before, index, known ? "" : "  UNKNOWN IMAGE, code not switched");
        if (known && index == 3u) g_ps2FieldEntered.store(true, std::memory_order_relaxed);
    }
    s_activate(rdram, ctx, runtime);
}

void saveStateBanks(SaveIo &io)                                 // a loaded state brings its images' code back
{
    for (int slot = 0; slot < 2; ++slot)
    {
        uint32_t index = s_active[slot]; io.pod(index);
        if (!selectImage(slot, index)) throw std::runtime_error("save state has an unknown code image");
    }
}
}

// Call once after the runtime and its overrides are set up.
void ps2InstallBankSwitch(PS2Runtime &runtime)
{
    size_t n = 0;
    PS2Runtime::RecompiledFunction *t = slots(0x381180u, 0x3f5800u, n);
    s_startup[0].assign(t, t + n);
    t = slots(0x3f5800u, 0x41b000u, n);
    s_startup[1].assign(t, t + n);
    s_activate = runtime.lookupFunction(0x001418E0u);
    runtime.registerFunction(0x001418E0u, activateModule);
    g_saveStateBanks = saveStateBanks;
}
