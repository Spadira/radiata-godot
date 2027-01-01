"""Why the drafter refuses each unmatched function, ranked by the bytes each reason blocks.

python tools/py/refusals.py [module]     (module: a drafter side copy, default autogen)
Writes build/_refusals.txt: reason, functions, bytes, and the largest functions for each.
Drafts only (nothing is compiled); a function that takes over 60 s is reported as slow.
"""
import collections
import concurrent.futures
import importlib
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import permute
import rs

GEN = sys.argv[1] if len(sys.argv) > 1 else 'autogen'


def why(f):
    g = importlib.import_module(GEN)
    try:
        g.draft(f['addr'], rs.read(f['addr'], f['size']), first=True)
        return f['addr'], f['size'], 'drafted'
    except Exception as e:
        return f['addr'], f['size'], str(e).split(':')[0][:80] or type(e).__name__


def main():
    taken = permute.defined()
    fs = [f for f in rs.functions() if rs.is_game(f['addr']) and f['addr'] not in taken]
    out = []
    with concurrent.futures.ProcessPoolExecutor(10) as pool:
        futs = {pool.submit(why, f): f for f in fs}
        for fut in concurrent.futures.as_completed(futs):
            f = futs[fut]
            try:
                out.append(fut.result(timeout=60))
            except Exception:
                out.append((f['addr'], f['size'], 'slow or crashed'))
    by = collections.defaultdict(list)
    for a, n, r in out:
        by[r].append((n, a))
    lines = []
    for r, l in sorted(by.items(), key=lambda kv: -sum(n for n, a in kv[1])):
        l.sort(reverse=True)
        lines.append('%-60s %5d fns %8d bytes   %s' % (r, len(l), sum(n for n, a in l),
                                                     ' '.join('%x(%d)' % (a, n) for n, a in l[:6])))
    open(os.path.join(rs.ROOT, 'build', '_refusals.txt'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines[:30]))


if __name__ == '__main__':
    main()
