"""Write C++ classes for constructors, starting from the C draft autogen.py makes.

    python tools/py/ctorgen.py

A constructor's draft is a run of statements ending in `return this`, with a store of a
vtable address into the class's vtable slot after each level of base class has been set up:

    [base(this);] this->vptr = &vtable_of_base; BODY; this->vptr = &vtable; BODY; return this;

Each store closes one class's part. Output: src/gen/ctor_<region>.cpp, one set of classes
per function. Run after dtorgen.py and dtorgen2.py, before autogen.py.
"""
import concurrent.futures
import glob
import os
import re

import autogen
import match
import rs
from dtorgen2 import split, letters

HEAD = re.compile(r'^int f_([0-9a-f]{8})\((int a0(?:, int a\d+)*)\) \{ ((?:[\w ]+ \w+; )*)(.*) return a0; \}$')
VPTR = re.compile(r'^FIELD\(int, a0, (0x[0-9a-f]+|\d+)\) = \(int\)&D_([0-9a-f]{8})$')
BASE = re.compile(r'^(?:r\d+ = )?f_([0-9a-f]{8})\((a0)?\)$')


def body(stmts, decls):
    text = ' '.join(s + (';' if not s.endswith('}') else '') for s in stmts)
    need = [d for d in decls if re.search(r'\b%s\b' % d.split()[-1], text)]
    text = ' '.join(d + ';' for d in need) + (' ' if need else '') + text
    return re.sub(r'\ba0\b', '(int)this', text).strip()


def classes(d, f):
    m = HEAD.match(d.text)
    if not m or d.cpp:
        raise ValueError('not constructor-shaped')
    nargs = m.group(2).count(',')
    decls = [x.strip() for x in m.group(3).split(';') if x.strip()]
    stmts = split(m.group(4))
    base = None
    if stmts and BASE.match(stmts[0]):
        base = int(BASE.match(stmts[0]).group(1), 16)
        stmts = stmts[1:]
    if not stmts or not VPTR.match(stmts[0]):
        raise ValueError('does not start by setting a vtable')
    slot = int(VPTR.match(stmts[0]).group(1), 0)
    parts = []                               # [(vtable, statements after it)] base first
    for st in stmts:
        v = VPTR.match(st)
        if v and int(v.group(1), 0) == slot:
            parts.append((int(v.group(2), 16), []))
        else:
            parts[-1][1].append(st)
    if len({vt for vt, _ in parts}) != len(parts):
        raise ValueError('one vtable stored twice')
    tag = letters(f['addr'])
    pad = 'char pad[%#x]; ' % slot if slot else ''
    params = ', '.join('int a%d' % (i + 1) for i in range(nargs))
    out, alias, parent = [], [], None
    if base is not None:
        parent = 'B%s_%08x' % (tag, base)
        out.append('struct %s { %s%s(); virtual void v(); };' % (parent, pad, parent))
        alias.append('//@ __ct__%d%sFv = f_%08x' % (len(parent), parent, base))
    for i, (vt, st) in enumerate(parts):
        n = 'K%s_%08x' % (tag, vt)
        head = 'struct %s : %s { ' % (n, parent) if parent else 'struct %s { %s' % (n, pad)
        virt = '' if parent else 'virtual void v(); '
        b = body(st, decls)
        if i < len(parts) - 1:
            if re.search(r'\ba[1-7]\b', b):
                raise ValueError('base part uses an argument')
            out.append('%s%s() { %s } %s};' % (head, n, b, virt))
        else:
            out.append('%s%s(%s); %s};' % (head, n, params, virt))
            out.append('%s::%s(%s) { %s }' % (n, n, params, b))
            alias.append('//@ __ct__%d%sF%s = f_%08x' % (len(n), n, 'i' * nargs or 'v', f['addr']))
        parent = n
    text = ' '.join(out)
    ext = ['extern %s D_%08x;' % (t, a) for a, t in sorted(d.externs.items()) if 'D_%08x' % a in text]
    protos = ['extern "C" int %s(...);' % c for c in sorted(set(re.findall(r'\bf_[0-9a-f]{8}\b', text)))]
    return ext, protos, alias + out


def attempt(f):
    """(function, (externs, prototypes, lines) or None, reason) for one function."""
    tmp = os.path.join(rs.ROOT, 'build', '_ctor_%d.cpp' % os.getpid())
    try:
        d = autogen.draft(f['addr'], rs.read(f['addr'], f['size']), plain=True)
        for text in [d.text] + [a[0] for a in d.alts]:
            d.text = text
            try:
                e, p, lines = classes(d, f)
            except ValueError as err:
                last = err
                continue
            open(tmp, 'w').write('#include "auto.h"\n#pragma tailcall off\n' + '\n'.join(e + p + lines) + '\n')
            obj, _ = match.compile_source(tmp)
            res = {addr: status for name, addr, status, code, ref in match.check(obj)} if obj else {}
            last = ValueError('compiles but differs' if obj else 'does not compile')
            if res.get(f['addr']) == 'EXACT':
                return f, (e, p, lines), None
        raise last
    except (autogen.Skip, ValueError) as err:
        return f, None, str(err)


def main():
    for old in glob.glob(os.path.join(rs.ROOT, 'src', 'gen', 'ctor_*.cpp')):
        os.remove(old)                 # or its own last output would count as hand-written
    taken = autogen.hand_written()
    todo = [f for f in rs.functions() if rs.is_game(f['addr']) and f['addr'] not in taken]
    # drafting is Python and one function at a time, so it is spread over processes
    with concurrent.futures.ProcessPoolExecutor(int(os.environ.get('AUTOGEN_JOBS', '10'))) as pool:
        results = list(pool.map(attempt, todo, chunksize=40))
    for p in glob.glob(os.path.join(rs.ROOT, 'build', '_ctor_*')):
        os.remove(p)
    why, total = {}, 0
    for region in [r[0] for r in rs.REGIONS]:
        ext, protos, good = {}, set(), []
        for f, found, reason in results:
            if f['region'] != region:
                continue
            if found is None:
                why[reason] = why.get(reason, 0) + 1
                continue
            for x in found[0]:
                ext.setdefault(x.split()[-1], x)
            protos |= set(found[1])
            good.append('\n'.join(found[2]))
        path = os.path.join(rs.ROOT, 'src', 'gen', 'ctor_%s.cpp' % region)
        if good:
            open(path, 'w').write('/* Generated by tools/py/ctorgen.py: constructors. */\n'
                                  '#include "auto.h"\n#pragma tailcall off\n\n'
                                  + '\n'.join(sorted(ext.values()) + sorted(protos)) + '\n\n' + '\n\n'.join(good) + '\n')
        elif os.path.exists(path):
            os.remove(path)
        print('%s: %d constructors' % (region, len(good)))
        total += len(good)
    print(total, 'kept;', ', '.join('%s (%d)' % kv for kv in sorted(why.items(), key=lambda kv: -kv[1])[:6]))


if __name__ == '__main__':
    main()
