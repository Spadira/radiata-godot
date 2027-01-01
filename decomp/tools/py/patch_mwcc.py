"""Make the patched compiler copies under tools/mwcc from stock build 3.0b38.

    python tools/py/patch_mwcc.py

Retail's compiler build lies between our 2.4.1 and 3.0b38 and we do not have it. The one
compiler-wide difference found so far is the optimiser pass IRO_PropagateSelfAssignments
(0x522a00), which folds pointer steps into addressing offsets:

    *p = a; p++; *p = b; p++;   ->   p[0] = a; p[1] = b; p += 2;

Stock 2.4.1 and 3.0b38 fold every chain completely. Retail folds less:

  * a `p++`/`p--` step and a `p += N` step never fold into each other. Two `p++` merge into
    one `p += 2`, which then cannot take the next `p++`: an unrolled loop of `*d++ = *s++`
    comes out stepped in PAIRS;
  * a `p += N` step is not folded into a use that already carries an offset (`p[1]`,
    `p->m4`); a `p++` step is. Written `p += 2` steps whose uses are plain `*p` fold fully.

Two copies are made:

  3.0b38-fold    the pass with those two rules (three patches, one of them a small code
                 cave in the zero padding at the end of .text). match.py's default.
  3.0b38-noself  the pass skipped altogether (the two `je` guarding its calls become
                 `jmp`). The earlier approximation, kept for comparison.

MATCH_MWCC=3.0b38 selects the stock build. tools/mwcc is not in git; this script recreates
the copies. Evidence: the unrolled loops of f_0030e3a0 (one pointer fully folded, one in
pairs), f_00137930 and f_002b0410 (plain `for` loops, pairs), f_00200750 (a lone `p += 2`
left alone before offset uses).
"""
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(__file__))
import rs

SRC = os.path.join(rs.ROOT, 'tools', 'mwcc', '3.0b38')

# (va, old bytes, new bytes)
NOSELF = ((0x4d477a, '74', 'eb'), (0x4d4b10, '74', 'eb'))
FOLD = (
    # in the use-check loop: call the cave; reject the fold when it says so
    (0x5225f6, '8b4d088b410283e004742c56e84993fdff59',
               'e8c3ad0100e305e954010000742990909090'),
    # cave: ecx = 1 when the use's parent is an add/subtract of a constant AND the step is
    # a `+=`/`-=` (not inc/dec); then the original test of the use's "assigned" flag
    (0x53d3be, '00' * 48,
               '56e88ce5fbff598bf033c985c0741980380375148a500180ea0f80fa0177098b5308'
               '803a037501418b5508f6420204c3'),
    # a use that is itself a step must be the same kind of step (inc/dec or +=)
    (0x522608, '89c685f60f844401000056e828f1ffff5984c00f84350100008b460283e0020f8529010000',
               '8bf085f6741a56e82cf1ffff5984c0740ff646020275098b4b088a063a017405e929010000'),
)

# jump-table lowering: the range subtraction `x - min` uses subu (-> addiu) instead of sub (-> addi)
SWITCH = ((0x4cfd7a, '52', '53'),)


def make(name, patches):
    import pefile
    dst = os.path.join(rs.ROOT, 'tools', 'mwcc', name)
    if not os.path.isdir(dst):
        shutil.copytree(SRC, dst)
    path = os.path.join(dst, 'mwccps2.exe')
    shutil.copyfile(os.path.join(SRC, 'mwccps2.exe'), path)
    pe = pefile.PE(path)
    base = pe.OPTIONAL_HEADER.ImageBase
    offs = [pe.get_offset_from_rva(va - base) for va, _, _ in patches]
    pe.close()
    data = bytearray(open(path, 'rb').read())
    for o, (va, old, new) in zip(offs, patches):
        old, new = bytes.fromhex(old), bytes.fromhex(new)
        if data[o:o + len(old)] != old:
            sys.exit('unexpected bytes at %x: not build 3.0b38?' % va)
        data[o:o + len(new)] = new
    open(path, 'wb').write(data)
    print('patched', path)


def main():
    make('3.0b38-noself', NOSELF)
    make('3.0b38-fold', FOLD)
    make('3.0b38-switch', FOLD + SWITCH)


if __name__ == '__main__':
    main()
