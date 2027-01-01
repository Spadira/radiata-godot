"""Read retail code.

    python tools/py/look.py 0x001d56e0            list the function containing the address
    python tools/py/look.py calls 0x00137830      every jal/j to the address, by caller
    python tools/py/look.py refs 0x0037fe30       every lui+lo pair that forms the address
    python tools/py/look.py asm                   write asm/<region>/f_XXXXXXXX.s for all

Listings name call targets f_<addr> and resolved data addresses D_<addr>, the same names
match.py resolves, so a listing can be read straight into source.
"""
import os, struct, sys

sys.path.insert(0, os.path.dirname(__file__))
import rs
from r59dis import dis, GPR

def _s16(v):
    v &= 0xffff
    return v - 0x10000 if v & 0x8000 else v

def annotate(addr, code):
    """[(addr, word, text, note)] with lui+lo pairs and jump targets resolved."""
    hi, out = {}, []
    for a, op, m, ops in dis(code, addr):
        top, rs_, rt = op >> 26, op >> 21 & 31, op >> 16 & 31
        note = ''
        if top in (2, 3):
            tgt = (op & 0x3ffffff) << 2
            ops, note = 'f_%08x' % tgt, ''
        elif top == 0x0f:
            hi[rt] = (op & 0xffff) << 16
        elif rs_ in hi and (top == 0x09 or top == 0x0d or 0x20 <= top <= 0x3f):
            full = (hi[rs_] + (_s16(op) if top != 0x0d else op & 0xffff)) & 0xffffffff
            note = 'D_%08x' % full
            if top in (0x09, 0x0d):
                hi.pop(rt, None) if rt != rs_ else None
        if top not in (0x0f,) and not (0x28 <= top <= 0x3f and top not in (0x31, 0x37, 0x1e)):
            # a register written by anything but lui stops being a pending high half
            dst = rt if top else op >> 11 & 31
            if top != 0x0f and dst in hi and not note:
                hi.pop(dst, None)
        out.append((a, op, f'{m} {ops}'.strip(), note))
    return out

def listing(f):
    lines = ['# f_%08x  %s  %d instructions' % (f['addr'], f['region'], f['size'] // 4)]
    for a, op, text, note in annotate(f['addr'], rs.read(f['addr'], f['size'])):
        lines.append('%08x  %08x  %-36s%s' % (a, op, text, ('# ' + note) if note else ''))
    return '\n'.join(lines)

def all_code():
    for f in rs.functions():
        yield f, struct.unpack('<%dI' % (f['size'] // 4), rs.read(f['addr'], f['size'] & ~3))

def calls(target):
    for f, words in all_code():
        for i, op in enumerate(words):
            if op >> 26 in (2, 3) and (op & 0x3ffffff) << 2 == target:
                print('%08x  in f_%08x  %s' % (f['addr'] + 4 * i, f['addr'], 'jal' if op >> 26 == 3 else 'j'))

def refs(target):
    for f, words in all_code():
        hi = {}
        for i, op in enumerate(words):
            top, rs_, rt = op >> 26, op >> 21 & 31, op >> 16 & 31
            if top == 0x0f:
                hi[rt] = (op & 0xffff) << 16
            elif rs_ in hi and (top in (0x09, 0x0d) or top >= 0x20):
                full = (hi[rs_] + (_s16(op) if top != 0x0d else op & 0xffff)) & 0xffffffff
                if full == target:
                    kind = 'addr' if top in (0x09, 0x0d) else 'store' if top >= 0x28 and top not in (0x31, 0x37, 0x1e) else 'load'
                    print('%08x  in f_%08x  %s' % (f['addr'] + 4 * i, f['addr'], kind))

def main():
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    if a[0] == 'calls':
        calls(int(a[1], 16))
    elif a[0] == 'refs':
        refs(int(a[1], 16))
    elif a[0] == 'asm':
        for f in rs.functions():
            d = os.path.join(rs.ROOT, 'asm', f['region'])
            os.makedirs(d, exist_ok=True)
            open(os.path.join(d, 'f_%08x.s' % f['addr']), 'w').write(listing(f) + '\n')
        print(len(rs.functions()), 'listings written to asm/')
    else:
        for x in a:
            f = rs.function_at(int(x, 16))
            print(listing(f) if f else '%s is in no known function' % x)

if __name__ == '__main__':
    main()
