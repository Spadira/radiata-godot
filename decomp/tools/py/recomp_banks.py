"""Recompiler input for every code image: python tools/py/recomp_banks.py [OUTDIR]

Writes one directory per build, each with the synthesised ELF, the function list, the interior entry
points and the PS2Recomp config:
    base     ELF + main overlay + banks 2 and 5 (what the game boots with)
    b3       field image for 0x381180
    b4, b6   battle images for 0x381180 and 0x3f5800
Default OUTDIR: ..\\radiata-recomp\\ps2recomp\\banks (nothing outside it is touched).

An interior entry is an address inside a function that something in memory points at: a jump
table target or an exception landing pad. Every aligned word of the images is looked at, so the list can
hold a few numbers that only look like addresses; those cost an unused label, a missing one a crash.
"""
import bisect, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rs

LO, HI = (0x381180, 0x3f5800), (0x3f5800, 0x41b000)
# name: (suffix, {base: image selector of rs.SWAP}, ranges that are this build's own)
BUILDS = {'base': ('', {0x381180: 1, 0x3f5800: 0}, (LO, HI)),
          'b3': ('_b3', {0x381180: 0, 0x3f5800: 0}, (LO,)),
          'b4': ('_b4', {0x381180: 2, 0x3f5800: 2}, (LO,)),
          'b6': ('_b6', {0x381180: 2, 0x3f5800: 2}, (HI,))}
STUBS = ['ret0@0x0011C448', 'ret1@0x00114FF8', 'sceSifBindRpc@0x00115F48', 'sceSifCallRpc@0x00116128', 'sceSifAddCmdHandler@0x00115328']

def memory(sel):
    out = [(b, d) for b, d, n in rs.images() if n in ('elf', 'overlay_1a2380')]
    return out + [(b, rs.swap_image(w, b)) for b, w in sel.items()]

def funcs(sel):
    """[(address, size)] as the machine sees them with these banks loaded"""
    out = [(f['addr'], f['size']) for f in rs.functions() if f['addr'] < 0x381180
           and not rs.OVL_DATA[0] <= f['addr'] < rs.OVL_DATA[1]]
    for base, which in sel.items():
        reg = rs.SWAP_REGION[which, base]
        out += [(f['addr'] & 0x0fffffff, f['size']) for f in rs.functions() if f['region'] == reg]
    out.sort(); fixed = []
    for i, (a, n) in enumerate(out):
        if i and a < rs.OVL_DATA[0]:
            # Library functions that load a register before `addiu sp` are listed one or
            # two instructions late (0x10d118 as 0x10d120). Longer pieces are left alone: 0x112b70 is
            # called at its listed start.
            p = sum(out[i - 1]); gap = [struct.unpack('<I', rs.read(x, 4))[0] for x in range(p, a, 4)] if a - p <= 32 else []
            k = next((j for j, w in enumerate(gap) if w), None)
            if k is not None and len(gap) - k <= 2: a, n = p + 4 * k, n + a - p - 4 * k
        fixed.append((a, n))
    return fixed

def check(mem, F, ranges):
    """call targets inside this memory picture that are no function start: [(target, caller)]"""
    st = {a for a, n in F}; out = []
    for base, d in mem:
        for a, n in F:
            if not base <= a < base + len(d): continue
            for i, w in enumerate(struct.unpack_from('<%dI' % (min(n, base + len(d) - a) // 4), d, a - base)):
                t = (w & 0x3ffffff) << 2
                if w >> 26 != 3 or t in st or t < 0x100000: continue
                # the main code calls into banks that are not loaded in this picture
                if a < LO[0] and t >= LO[0] or a >= LO[0] and t >= LO[0] and (a >= HI[0]) != (t >= HI[0]): continue
                out.append((t, a + 4 * i))
    return out

def interior(mem, F):
    st = [a for a, n in F]; own = {}
    for base, d in mem:
        for v in struct.unpack('<%dI' % (len(d) // 4), d[:len(d) & ~3]):
            if v & 3 or not 0x100000 <= v < 0x41b000: continue
            i = bisect.bisect_right(st, v) - 1
            if i >= 0 and st[i] < v < st[i] + F[i][1]: own[v] = F[i]
    return own

def elf(mem):
    pos = 0x34 + 32 * len(mem); pos = (pos + 15) & ~15; ph = b''; body = b''
    for base, d in mem:
        d = d + b'\0' * (-len(d) % 16)
        ph += struct.pack('<8I', 1, pos + len(body), base, base, len(d), len(d), 7, 16); body += d
    h = b'\x7fELF\x01\x01\x01' + b'\0' * 9 + struct.pack('<HHIIIIIHHHHHH', 2, 8, 1, 0x100008, 0x34, 0, 0x20924001, 0x34, 32, len(mem), 40, 0, 0)
    return (h + ph).ljust(pos, b'\0') + body

def main(out):
    q = lambda p: p.replace('/', '\\').replace('\\', '\\\\')
    for name, (suffix, sel, ranges) in BUILDS.items():
        d = os.path.join(out, name); os.makedirs(d, exist_ok=True); mem = memory(sel); F = funcs(sel); own = interior(mem, F)
        open(os.path.join(d, 'radiata_combined.elf'), 'wb').write(elf(mem))
        with open(os.path.join(d, 'functions.csv'), 'w', newline='\n') as f:
            f.write('Name,Start,End,Size\n')
            for a, n in F: f.write('%s,0x%08X,0x%08X,%d\n' % ('_start' if a == 0x100008 else 'func_%08X' % a, a, a + n, n))
        with open(os.path.join(d, 'interior.txt'), 'w', newline='\n') as f:
            f.write('# region,address,owner_start,owner_end\n')
            for v, (a, n) in sorted(own.items()): f.write('%s,0x%08X,0x%08X,0x%08X\n' % (rs.region(v), v, a, a + n))
        with open(os.path.join(d, 'config.toml'), 'w', newline='\n') as f:
            f.write('# written by radiata-decomp tools/py/recomp_banks.py\nstubs = [%s]\n\n[general]\n' % ', '.join('"%s"' % s for s in STUBS))
            for k, v in (('input', 'radiata_combined.elf'), ('ghidra_output', 'functions.csv'), ('extra_entry_points_file', 'interior.txt'), ('output', 'generated')):
                f.write('%s = "%s"\n' % (k, q(os.path.join(d, v))))
            f.write('bank_ranges = [%s]\n' % ', '.join('"0x%08X-0x%08X"' % r for r in ranges))
            if suffix: f.write('variant_suffix = "%s"\n' % suffix)
            f.write('single_file_output = false\npatch_syscalls = false\npatch_cop0 = true\npatch_cache = true\n')
        n = sum(any(lo <= a < hi for lo, hi in ranges) for a, _ in F)
        bad = check(mem, F, ranges)
        print('%-5s %5d functions, %4d in its own ranges, %4d interior entries, %d calls to unknown places %s'
              % (name, len(F), n, len(own), len(bad), [(hex(t), hex(c)) for t, c in bad[:4]]))

if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(rs.RECOMP, 'ps2recomp', 'banks'))
