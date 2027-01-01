"""Measure a generator change without the hour-long pipeline.

    python tools/py/trymode.py kept [N]      of N functions src/auto matches now, how many still would
    python tools/py/trymode.py new [N]       of N functions no source defines, how many now match
    python tools/py/trymode.py list N FILE   the same for the addresses listed in FILE

MATCH_FLAGS in the environment changes the compiler flags, to compare settings.

Each function's readings are compiled together in one file, as permute.py does. Nothing is
written to src/.
"""
import concurrent.futures
import glob
import os
import random
import re
import sys

import importlib

import permute
import rs

# TRYMODE_GEN=autogen_new tests a side copy of the drafter instead of the installed one
autogen = importlib.import_module(os.environ.get('TRYMODE_GEN', 'autogen'))
sys.modules['autogen'] = autogen

permute.TMP = os.path.join(rs.ROOT, 'build', '_trym')


def auto_defined():
    out = set()
    for p in glob.glob(os.path.join(rs.ROOT, 'src', 'auto', '*.c*')):
        out |= {int(x, 16) for x in re.findall(r'^[A-Za-z_][\w \*]*\bf_([0-9a-f]{8})\s*\([^;{]*\)\s*\{', open(p).read(), re.M)}
    return out


def matches(f):
    try:
        d = autogen.draft(f['addr'], rs.read(f['addr'], f['size']))
    except Exception:
        return None
    ref = rs.read(f['addr'], f['size'])
    texts = list(dict.fromkeys([d.text] + [a[0] for a in d.alts]))
    try:
        res = permute.batch(f, d, texts)
        if res is None:
            # one reading does not compile: try them one at a time
            res = []
            for t in texts:
                res += permute.batch(f, d, [t]) or []
    finally:
        permute.cleanup(f)
    return any(c == ref for t, c in res)


def main():
    which = sys.argv[1]
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 200
    list_file = sys.argv[3] if len(sys.argv) > 3 else None
    fs = [f for f in rs.functions() if rs.is_game(f['addr']) and f['size'] <= 1600]
    pool = auto_defined() if which == 'kept' else None
    taken = permute.defined() if which == 'new' else set()
    fs = [f for f in fs if (f['addr'] in pool if pool is not None else f['addr'] not in taken)]
    random.Random(1).shuffle(fs)
    if list_file:                         # a fixed list of addresses, to compare settings on
        want = [int(x, 16) for x in open(list_file).read().split()]
        by = {f['addr']: f for f in rs.functions()}
        fs = [by[a] for a in want if a in by]
    hit, drafted, lost = 0, 0, []
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get('AUTOGEN_JOBS', '10'))) as workers:
        results = list(workers.map(matches, fs[:n]))
    for f, r in zip(fs[:n], results):
        if r is None:
            if which == 'kept':
                lost.append(f['addr'])
            continue
        drafted += 1
        if r:
            hit += 1
            if which != 'kept':
                lost.append(f['addr'])
        elif which == 'kept':
            lost.append(f['addr'])
    print('%d sampled, %d drafted, %d match' % (min(n, len(fs)), drafted, hit))
    print(('lost: ' if which == 'kept' else 'gained: ') + ' '.join('%08x' % a for a in lost[:60]))


if __name__ == '__main__':
    main()
