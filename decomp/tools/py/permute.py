"""Try the near misses again with their local variables declared in other orders.

    python tools/py/permute.py

MWCC hands out registers partly by the order locals are declared in, so a draft that is
the right length with the wrong registers often matches once its declarations are
reordered. For every function no source defines yet, this compiles all of autogen's
readings in one file (as f_<addr>__v<n>), takes the ones that come out the right length,
and compiles their reorderings the same way. Winners go to src/gen/perm_<region>.c[pp].
Run after autogen.py.
"""
import concurrent.futures
import copy
import glob
import itertools
import os
import random
import re
import struct
import sys

import autogen
import match
import rs

DECLS = re.compile(r'\) \{ ((?:[\w ]+ \w+; )+)')
TMP = os.path.join(rs.ROOT, 'build', '_perm')


def defined():
    out = set()
    for p in glob.glob(os.path.join(rs.ROOT, 'src', '**', '*.c*'), recursive=True):
        if re.match(r'permb?_', os.path.basename(p)):
            continue
        text = open(p).read()
        out |= {int(x, 16) for x in re.findall(r'^[A-Za-z_][\w \*]*\bf_([0-9a-f]{8})\s*\([^;{]*\)\s*\{', text, re.M)}
        out |= {int(x, 16) for x in re.findall(r'^[A-Z_]+\(f_([0-9a-f]{8})\b', text, re.M)}
        out |= {int(x, 16) for x in re.findall(r'^//@ (?!__dt__\d+B|__ct__\d+B)\S+ = f_([0-9a-f]{8})', text, re.M)}
    return out


def batch(f, d, texts):
    """Compile texts as variants of f; [(text, code)], code None for those that failed."""
    name = 'f_%08x' % f['addr']
    path = '%s_%08x%s' % (TMP, f['addr'], '.cpp' if d.cpp else '.c')     # its own file: several run at once
    live = list(range(len(texts)))
    out = {}
    for _ in range(6):
        if not live:
            break
        with open(path, 'w') as o:
            o.write('#include "auto.h"\n#pragma tailcall off\n')
            for a, t in sorted(d.externs.items()):
                o.write('extern %s D_%08x;\n' % (t, a))
            for a in sorted(d.callees - {f['addr']}):
                o.write('int f_%08x(%s);\n' % (a, '...' if d.cpp else ''))
            for nm in sorted(getattr(d, 'protos', {})):
                o.write(d.protos[nm] + ';\n')
            o.flush()
            head = open(path).read().count('\n')
            for i in live:
                # (each reading under its own name, and its structs too)
                o.write(re.sub(r'\b([SEA])_%s_' % name[2:], r'\1_%s_v%d_' % (name[2:], i), texts[i])
                        .replace(name + '(', '%s__v%d(' % (name, i), 1) + '\n')
        obj, err = match.compile_source(path)
        if obj is not None:
            for n, addr, code, loose in match.object_functions(obj):
                m = re.match(r'f_[0-9a-f]{8}__v(\d+)', n)
                if m and not loose:
                    out[int(m.group(1))] = code
            break
        # drop the readings the compiler rejected and go again
        # (a reading can be more than one line: find whose line the error is on)
        starts, line = [], head
        for i in live:
            starts.append(line)
            line += texts[i].count('\n') + 1
        bad = set()
        for m in re.finditer(r'^#\s+(\d+):', err, re.M):
            n = int(m.group(1)) - 1
            hit = [live[k] for k, st in enumerate(starts) if st <= n]
            if hit and n >= head:
                bad.add(hit[-1])
        if not bad:
            return None
        live = [i for i in live if i not in bad]
    return [(t, out.get(i)) for i, t in enumerate(texts)]


def reorderings(text, limit=40):
    m = DECLS.search(text)
    if not m:
        return []
    decls = [x.strip() + ';' for x in m.group(1).split(';') if x.strip()]
    if len(decls) < 2:
        return []
    if len(decls) <= 4:
        orders = list(itertools.permutations(decls))[1:]
    else:
        rnd = random.Random(len(text))
        orders = [list(reversed(decls))]
        for _ in range(limit - 1):
            o = decls[:]
            rnd.shuffle(o)
            orders.append(o)
    return [text[:m.start(1)] + ' '.join(o) + ' ' + text[m.end(1):] for o in orders]


def cleanup(f):
    """Remove the files batch() leaves for one function."""
    stem = '%s_%08x' % (os.path.basename(TMP), f['addr'])
    for path in ('%s_%08x.c' % (TMP, f['addr']), '%s_%08x.cpp' % (TMP, f['addr']),
                 os.path.join(rs.ROOT, 'build', stem + '.o'), os.path.join(rs.ROOT, 'build', stem + '.o.alias')):
        if os.path.exists(path):
            os.remove(path)


def attempt(f):
    """(draft with the matching text or None, whether it was tried, whether reorderings were)."""
    try:
        d = autogen.draft(f['addr'], rs.read(f['addr'], f['size']))
    except Exception:
        return None, False, False
    ref = rs.read(f['addr'], f['size'])
    texts = list(dict.fromkeys([d.text] + [a[0] for a in d.alts]))[:200]
    near = False
    try:
        res = batch(f, d, texts)
        if res is None:                       # one reading does not compile: try them singly is too slow
            return None, False, False
        hit = next((t for t, c in res if c == ref), None)
        if hit is None:
            close = sorted(((sum(a != b for a, b in zip(c, ref)), t) for t, c in res if c and len(c) == len(ref)))[:3]
            cand = []
            for _, t in close:
                cand += reorderings(t)
                cand += autogen.commuted(t)
            cand = list(dict.fromkeys(cand))[:200]
            if cand:
                near = True
                res2 = batch(f, d, cand)
                hit = next((t for t, c in (res2 or []) if c == ref), None)
        if hit is None:
            # the same readings as C++, with their 0-or-1 variables declared bool
            # (a C++ draft has had the bool variables; what is new for it is the return type)
            cand = [b for t in texts for b in (None if d.cpp else autogen.bools(t), autogen.bools(t, True)) if b]
            # and the readings only C++ has: a cast to a second base class, a byte for a result
            cand += [b for t in texts for b in (autogen.typed(t, False, True) if not d.cpp and '!= 0) { v' in t else None,
                                                autogen.bytes_returned(t)) if b and b not in texts]
            cand = list(dict.fromkeys(cand + [autogen.respell(b, False) for b in cand]))[:300]
            if cand:
                d = copy.copy(d)
                d.cpp = True
                res3 = batch(f, d, cand)
                hit = next((t for t, c in (res3 or []) if c == ref), None)
    finally:
        cleanup(f)
    if hit:
        d.text = hit
        return d, True, near
    return None, True, near


def main():
    taken = defined()
    wins = {}
    tried = near = 0
    if '--keep' in sys.argv:
        # start from what the last run kept: only the functions still unmatched are tried
        for p in glob.glob(os.path.join(rs.ROOT, 'src', 'gen', 'perm[b_]*')):
            m = re.match(r'perm(b?)_(.+?)(\.c|\.cpp)$', os.path.basename(p))
            for f, d in autogen.load_stored(p):
                if f['addr'] in taken:
                    continue                     # since defined by another source
                wins.setdefault((m.group(1), m.group(2), m.group(3)), []).append((f, d))
                taken.add(f['addr'])
    todo = [f for f in rs.functions() if rs.is_game(f['addr']) and f['addr'] not in taken and f['size'] <= 1600]
    # nearly all the time is the compiler's, so threads are enough
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get('AUTOGEN_JOBS', '10'))) as pool:
        for f, (d, was_tried, was_near) in zip(todo, pool.map(attempt, todo)):
            tried += was_tried
            near += was_near
            if d is not None:
                # a function that returns bool or a byte sits apart from the callers that declare it int
                own = re.search(r'^(?:bool|unsigned char) f_', d.text, re.M)
                wins.setdefault(('b' if own else '', f['region'], '.cpp' if d.cpp else '.c'), []).append((f, d))
    for p in glob.glob(os.path.join(rs.ROOT, 'src', 'gen', 'perm[b_]*')):
        os.remove(p)
    total = 0
    for (own, region, ext), ds in sorted(wins.items()):
        path = os.path.join(rs.ROOT, 'src', 'gen', 'perm%s_%s%s' % (own, region, ext))
        for _ in range(8):
            autogen.emit(path, ds)
            obj, err = match.compile_source(path)
            if obj is None:
                bad = autogen.bad_lines(err, path)
                ds = [x for x in ds if x[0]['addr'] not in bad] if bad else []
            else:
                good = {a for n, a, status, code, r in match.check(obj) if status == 'EXACT'}
                if len(good) == len(ds):
                    break
                ds = [x for x in ds if x[0]['addr'] in good]
            if not ds:
                break
        if ds:
            total += len(ds)
        elif os.path.exists(path):
            os.remove(path)
    print('%d functions tried, %d near misses reordered, %d kept' % (tried, near, total))


if __name__ == '__main__':
    main()
