"""Unmatched functions whose code equals an already-matched function's: reuse that source.

    python tools/py/twins.py [--install]

The same routine often sits in several overlays, or is a template stamped out for several
types. Each function is reduced to a shape: its instruction words with call and jump targets,
lui immediates and the low halves of global addresses masked. An unmatched function whose
shape equals a function matched in its own file src/<module>/f_<addr>.c* is a candidate; the
source is copied under the new name and kept only if match.py calls it exact. Without
--install the candidates are listed and nothing is written.

The matched set comes from the objects the last pipeline run left in build/.
"""
import collections
import glob
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rs
import match


def shape(f):
    code = rs.read(f['addr'], f['size'])
    words = [int.from_bytes(code[i:i + 4], 'little') for i in range(0, len(code) - 3, 4)]
    hi = set()                      # registers holding a lui value
    out = []
    for w in words:
        op, rs_, rt = w >> 26, (w >> 21) & 31, (w >> 16) & 31
        if op in (2, 3):            # j / jal
            w &= 0xfc000000
        elif op == 0x0f:            # lui
            w &= 0xffff0000
            hi.add(rt)
        elif op >= 8 and rs_ in hi | {1, 28}:
            w &= 0xffff0000         # low half of a global address
        elif rt in hi and op >= 8:
            hi.discard(rt)
        out.append(w)
    return tuple(out)


def matched():
    done = {}
    for src in glob.glob(os.path.join(rs.ROOT, 'src', '*', 'f_*.c*')):
        rel = os.path.relpath(src, rs.ROOT).replace('\\', '/')
        obj = os.path.join(rs.ROOT, 'build', rel.replace('/', '_') + '.o')
        if not os.path.exists(obj):
            continue
        for name, addr, status, _, _ in match.check(obj):
            if status == 'EXACT':
                done[addr] = src
    exact = set(done)
    for obj in glob.glob(os.path.join(rs.ROOT, 'build', 'src_*.o')):
        for name, addr, status, _, _ in match.check(obj):
            if status == 'EXACT':
                exact.add(addr)
    return done, exact


def main():
    install = '--install' in sys.argv
    funcs = [f for f in rs.functions() if rs.is_game(f['addr']) and f['size'] >= 16]
    own, exact = matched()
    by_shape = collections.defaultdict(list)
    for f in funcs:
        if f['addr'] in own:
            by_shape[shape(f)].append(f['addr'])
    tried = got = 0
    for f in funcs:
        if f['addr'] in exact:
            continue
        srcs = by_shape.get(shape(f))
        if not srcs:
            continue
        a = f['addr']
        if glob.glob(os.path.join(rs.ROOT, 'src', '*', 'f_%08x.*' % a)):
            continue
        src = own[srcs[0]]
        tried += 1
        if not install:
            print('%08x  %5d  <- %s' % (a, f['size'], os.path.relpath(src, rs.ROOT)))
            continue
        module = subprocess.run([sys.executable, os.path.join(rs.ROOT, 'tools', 'py', 'look.py'), '0x%08x' % a],
                                capture_output=True, text=True).stdout.split('\n')[0].split()[2]
        text = open(src).read().replace('%08x' % srcs[0], '%08x' % a)
        dst = os.path.join(rs.ROOT, 'src', module, 'f_%08x%s' % (a, os.path.splitext(src)[1]))
        open(dst, 'w').write(text)
        res = subprocess.run([sys.executable, os.path.join(rs.ROOT, 'tools', 'py', 'match.py'), dst],
                             capture_output=True, text=True).stdout.strip().split('\n')[-1]
        if res == '1/1 exact':
            got += 1
            print('exact %08x <- %s' % (a, os.path.relpath(src, rs.ROOT)))
        else:
            os.remove(dst)
    print('%d candidates, %d exact' % (tried, got))


if __name__ == '__main__':
    main()
