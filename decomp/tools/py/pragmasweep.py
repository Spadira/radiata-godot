"""Recompile the permuter's saved near-miss drafts under combinations of optimiser pragmas.

    python tools/py/pragmasweep.py [--jobs N] [--install]

Each draft in build/_rpdump/<addr>.txt (first paragraph = the closest text found) is compiled
under every combination in COMBOS. Retail files set these per file (docs/sregs.md: IRO lifetime
splitting is the usual cause of saved registers in the wrong order). With --install an exact
result is written to src/<module>/f_<addr>.c(pp) and kept only if match.py calls it exact.
Scratch: build/_psw_* (keep logs elsewhere).
"""
import concurrent.futures
import glob
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rs
import autogen
import permute
import randperm

permute.TMP = os.path.join(rs.ROOT, 'build', '_psw_')

COMBOS = [
    [('opt_lifetimes', 'off')],
    [('opt_lifetimes', 'off'), ('opt_propagation', 'off')],
    [('opt_lifetimes', 'off'), ('opt_common_subs', 'off')],
    [('opt_lifetimes', 'off'), ('opt_rotateloops', 'on')],
    [('opt_lifetimes', 'off'), ('opt_loop_invariants', 'off')],
    [('opt_lifetimes', 'off'), ('opt_propagation', 'off'), ('opt_common_subs', 'off')],
    [('opt_rotateloops', 'on'), ('opt_loop_invariants', 'off')],
    [('opt_rotateloops', 'on'), ('opt_propagation', 'off')],
    [('opt_loop_invariants', 'off'), ('opt_propagation', 'off')],
    [('opt_arithtransformation', 'off'), ('opt_lifetimes', 'off')],
]


def wrap(text, combo):
    return ''.join('#pragma %s %s\n' % p for p in combo) + text + '\n' + \
        ''.join('#pragma %s reset\n' % p[0] for p in reversed(combo))


def header(f, d):
    out = ['#include "auto.h"', '#pragma tailcall off']
    out += ['extern %s D_%08x;' % (t, a) for a, t in sorted(d.externs.items())]
    out += ['int f_%08x(%s);' % (a, '...' if d.cpp else '') for a in sorted(d.callees - {f['addr']})]
    out += [d.protos[nm] + ';' for nm in sorted(getattr(d, 'protos', {}))]
    return '\n'.join(out) + '\n'


def one(f, install):
    a = f['addr']
    try:
        text = open(os.path.join(rs.ROOT, 'build', '_rpdump', '%08x.txt' % a)).read().split('\n\n')[0]
        ref = rs.read(a, f['size'])
        d = autogen.draft(a, ref)
        texts = [wrap(text, c) for c in COMBOS]
        res = permute.batch(f, d, texts) or []
    except Exception as e:
        return a, None, 'error %s' % type(e).__name__
    for t, c in res:
        if c is not None and randperm.score(c, ref) == 0:
            if not install:
                return a, t, 'score 0'
            module = subprocess.run([sys.executable, os.path.join(rs.ROOT, 'tools', 'py', 'look.py'), '0x%08x' % a],
                                    capture_output=True, text=True).stdout.split('\n')[0].split()[2]
            dst = os.path.join(rs.ROOT, 'src', module, 'f_%08x%s' % (a, '.cpp' if d.cpp else '.c'))
            if os.path.exists(dst):
                return a, None, 'exists'
            open(dst, 'w').write(header(f, d) + t + '\n')
            r = subprocess.run([sys.executable, os.path.join(rs.ROOT, 'tools', 'py', 'match.py'), dst],
                               capture_output=True, text=True).stdout.strip().split('\n')[-1]
            if r == '1/1 exact':
                return a, t, 'exact'
            os.remove(dst)
            return a, None, 'score 0 but ' + r
    return a, None, None


def main():
    install = '--install' in sys.argv
    jobs = int(sys.argv[sys.argv.index('--jobs') + 1]) if '--jobs' in sys.argv else 4
    have = {int(re.search(r'f_([0-9a-f]{8})', p).group(1), 16) for p in glob.glob(os.path.join(rs.ROOT, 'src', '*', 'f_*.c*'))}
    want = {int(os.path.basename(p)[:8], 16) for p in glob.glob(os.path.join(rs.ROOT, 'build', '_rpdump', '*.txt'))}
    done = randperm.all_defined() | have
    funcs = [f for f in rs.functions() if f['addr'] in want and f['addr'] not in done]
    print('%d drafts' % len(funcs), flush=True)
    got = 0
    with concurrent.futures.ThreadPoolExecutor(jobs) as ex:
        for a, t, why in ex.map(lambda f: one(f, install), funcs):
            if why:
                print('%08x %s' % (a, why), flush=True)
            if why == 'exact' or (why == 'score 0' and not install):
                got += 1
    for p in glob.glob(permute.TMP + '*'):
        os.remove(p)
    print('%d found' % got)


if __name__ == '__main__':
    main()
