"""The bank switch for the recompiled game: python tools/py/recomp_switch.py [BANKSDIR]

Run after ps2_recomp has generated base, b3, b4 and b6 (recomp_banks.py). Writes BANKSDIR/bank_switch.cpp.

The game activates every loaded code image in one place, f_001418e0(base, size), called by both
boot loaders (f_00124290, f_00124330) and by the module manager (f_002b4d40, state 4): the image is
complete in memory, f_001418e0 clears its bss and runs its constructors. The switch replaces the
dispatch table entries on entry to that function, so the constructors already find the right code.
Which image it is stands in the image's own header: {0, index, base, text size, data size, bss size}.
"""
import os, re, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rs, recomp_banks as B

# bank index: (range, how its entries are registered)
BANKS = {2: (B.LO, 'base'), 3: (B.LO, '_b3'), 4: (B.LO, '_b4'), 5: (B.HI, 'base'), 6: (B.HI, '_b6')}

def main(d):
    for (which, base), name in rs.SWAP.items():             # the headers really say so
        z, idx, b = struct.unpack_from('<3I', rs.swap_image(which, base)); assert (z, b) == (0, base) and BANKS[idx][0][0] == base
    o = ['// Written by radiata-decomp tools/py/recomp_switch.py. Do not edit.', '#include "ps2_runtime_macros.h"', '#include "ps2_runtime.h"', '#include "ps2_recompiled_functions.h"',
         '#include <algorithm>', '#include <atomic>', '#include <cstdio>', '#include <cstring>', '#include <vector>', '#include "runtime/savestate_io.h"', '', 'extern const uint32_t g_ps2RecompiledFunctionTableBase;',
         'extern const uint32_t g_ps2RecompiledFunctionTableSlotCount;', 'extern PS2Runtime::RecompiledFunction g_ps2RecompiledFunctionTable[];']
    o += ['void ps2RegisterBankVariant%s();' % s for _, s in BANKS.values() if s != 'base'] + ['', 'namespace {']
    o.append('''// The startup images as they were after setup, with the hooks installed on them.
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
    {''')
    for idx, (r, s) in BANKS.items():
        call = 'restoreStartup(slot, 0x%xu, 0x%xu)' % r if s == 'base' else 'ps2RegisterBankVariant%s()' % s
        o.append('    case %du: if (slot == %d) %s; else known = false; break;' % (idx, r is B.HI, call))
    o.append('''    default: known = false; break;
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
        std::fprintf(stderr, "[bank] 0x%08X: image %u -> %u%s\\n", base, before, index, known ? "" : "  UNKNOWN IMAGE, code not switched");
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
''')
    h = open(os.path.join(d, 'base', 'generated', 'ps2_recompiled_functions.h')).read(); more = []
    for _, sfx in BANKS.values():                           # one header with the functions of all images
        if sfx != 'base':
            more += [l for l in open(os.path.join(d, sfx[1:], 'generated', 'ps2_recompiled_functions.h')).read().splitlines() if re.search(r'\w%s\(' % sfx, l)]
    os.makedirs(os.path.join(d, 'include'), exist_ok=True)
    open(os.path.join(d, 'include', 'ps2_recompiled_functions.h'), 'w', newline='\n').write(h + '\n// functions of the other images\n' + '\n'.join(more) + '\n')
    p = os.path.join(d, 'bank_switch.cpp'); open(p, 'w', newline='\n').write('\n'.join(o)); print(p)

if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(rs.RECOMP, 'ps2recomp', 'banks'))
