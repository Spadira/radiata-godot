#!/usr/bin/env python3
"""Draft a function with m2c (tools/m2c, github.com/matt-kempster/m2c) as a starting point.

    python tools/py/m2cin.py 0x125680          the C m2c writes for one function
    python tools/py/m2cin.py 0x125680 --asm    the assembly it is given

m2c is a decompiler: what it writes reads well but is not byte-exact, and nothing here
checks it. It is for the functions tools/py/autogen.py refuses (`python tools/py/undrafted.py`
lists them): a person starts from its text and works it into a match with tools/py/match.py.

The assembly is written the way m2c's tests are: labels for branch targets, `f_<addr>` for
calls and `D_<addr>` (with %hi/%lo) for an address built from a lui and an addiu/ori pair.
"""
import os, re, struct, subprocess, sys
import rs, r59dis

BRANCH = re.compile(r'^(b\w*|j|bc[12][ft]l?)$')
HERE = os.path.dirname(os.path.abspath(__file__))


def assembly(addr):
    f = rs.function_at(addr)
    code = rs.read(f['addr'], f['size'])
    ins = r59dis.dis(code, f['addr'])
    targets = set()
    for a, w, mn, ops in ins:
        if BRANCH.match(mn):
            m = re.search(r'0x([0-9a-f]+)$', ops)
            if m and f['addr'] <= int(m.group(1), 16) < f['addr'] + f['size']:
                targets.add(int(m.group(1), 16))
    # lui + addiu/ori with the same register: an address in the data
    hi = {}
    names = {}
    for i, (a, w, mn, ops) in enumerate(ins):
        top, rs_, rt = w >> 26, w >> 21 & 31, w >> 16 & 31
        if top == 0x0f:
            hi[rt] = (i, (w & 0xffff) << 16)
        elif top in (0x09, 0x0d) and rs_ in hi:
            j, base = hi.pop(rs_)
            lo = w & 0xffff
            full = (base + (lo - 0x10000 if top == 0x09 and lo & 0x8000 else lo)) & 0xffffffff
            if 0x100000 <= full < 0x2000000:
                names[j] = ('hi', full)
                names[i] = ('lo', full)
        elif top in (0x20, 0x21, 0x23, 0x24, 0x25, 0x27, 0x28, 0x29, 0x2b, 0x31, 0x37, 0x39, 0x3f, 0x1e, 0x1f) and rs_ in hi:
            j, base = hi[rs_]
            off = w & 0xffff
            full = (base + (off - 0x10000 if off & 0x8000 else off)) & 0xffffffff
            if 0x100000 <= full < 0x2000000:
                names[j] = ('hi', full)
                names[i] = ('lo', full)
        if top == 0x0f or rt in hi and top not in (0x0f,) and rt != rs_:
            pass
    out = ['.set noat', '.set noreorder', '', 'glabel f_%08x' % f['addr']]
    prev_branch = False
    for i, (a, w, mn, ops) in enumerate(ins):
        if a in targets:
            out.append('.L%08X:' % a)
        if BRANCH.match(mn) or mn in ('jal', 'jr', 'jalr'):
            m = re.search(r'0x([0-9a-f]+)$', ops)
            if m:
                t = int(m.group(1), 16)
                inside = f['addr'] <= t < f['addr'] + f['size']
                if mn in ('b', 'j') and not inside:
                    mn, ops = 'j', 'f_%08x' % t        # a jump out of the function: a tail call
                else:
                    ops = ops[:m.start()] + ('f_%08x' % t if mn == 'jal' else '.L%08X' % t)
        ops = re.sub(r'\bf_([0-9a-f]{8})', r'f_\1', ops)
        if i in names:
            kind, full = names[i]
            sym = 'D_%08x' % full
            if kind == 'hi':
                ops = re.sub(r', [^,]+$', ', %%hi(%s)' % sym, ops)
            elif re.search(r'-?0x[0-9a-f]+\(\$\w+\)$|^-?\d+\(\$\w+\)', ops.split(', ')[-1]):
                ops = re.sub(r'(-?0x[0-9a-f]+|-?\d+)?\((\$\w+)\)$', r'%%lo(%s)(\2)' % sym, ops)
            else:
                ops = re.sub(r', [^,]+$', ', %%lo(%s)' % sym, ops)
        if w >> 26 == 0x10 and (w >> 21 & 31) in (0, 4):     # mfc0 / mtc0: a COP0 register by number
            ops = '$%s, $%d' % (r59dis.GPR[w >> 16 & 31], w >> 11 & 31)
        out.append('/* %06X %08X %08X */  %s%-7s %s' % (a - f['addr'], a, w, ' ' if prev_branch else '', mn, ops))
        prev_branch = bool(BRANCH.match(mn) or mn in ('jal', 'jr', 'jalr'))
    return '\n'.join(out) + '\n'


def main():
    addr = int(sys.argv[1], 0)
    text = assembly(addr)
    if '--asm' in sys.argv:
        print(text, end='')
        return
    tmp = os.path.join(rs.ROOT, 'build', '_m2c_%08x.s' % addr)
    open(tmp, 'w').write(text)
    res = subprocess.run([sys.executable, os.path.join(rs.ROOT, 'tools', 'm2c', 'm2c.py'),
                          '-t', 'mipsee-mwcc-c', tmp], capture_output=True, text=True)
    print(res.stdout + res.stderr, end='')


if __name__ == '__main__':
    main()
