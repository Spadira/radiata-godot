"""Write C++ classes for destructors that do some work of their own.

    python tools/py/dtorgen2.py

dtorgen.py covers destructors that only set vtable pointers. This one starts from the C
draft autogen.py makes of a destructor, which has the shape

    if (this != 0) { this->vptr = &vtable; BODY; [inlined base, same shape | base(this, 0);]
                     if ((short)flag > 0) delete(this); } return this;

and turns it back into a class with that body in its destructor. One vtable slot per
class only: classes with a second base are left alone. Output: src/gen/dtorb_<region>.cpp;
classes are named per function, so one function's guess cannot disturb another's.
"""
import concurrent.futures
import glob
import os
import re
import sys

import autogen
import match
import rs

HEAD = re.compile(r'^int f_([0-9a-f]{8})\(int a0, int a1\) \{ ((?:[\w ]+ \w+; )*)if \(a0 != 0\) \{ (.*) \} return a0; \}$')
VPTR = re.compile(r'^FIELD\(int, a0, (0x[0-9a-f]+|\d+)\) = \(int\)&D_([0-9a-f]{8})$')
BASE = re.compile(r'^(?:r\d+ = )?f_([0-9a-f]{8})\(a0, 0\)$')
DELETE = re.compile(r'^if \(\(\(short\)a1\) > 0\) \{ (?:r\d+ = )?f_00124f90\(.*\); \}$')


def split(text):
    """Top-level statements of a block's text."""
    out, depth, start = [], 0, 0
    i = 0
    while i < len(text):
        ch = text[i]
        if ch in '({':
            depth += 1
        elif ch in ')}':
            depth -= 1
            if ch == '}' and depth == 0 and text[i + 1:i + 6] != ' else':
                out.append(text[start:i + 1].strip())
                start = i + 1
        elif ch == ';' and depth == 0:
            out.append(text[start:i].strip())
            start = i + 1
        i += 1
    if text[start:].strip():
        raise ValueError('unbalanced')
    return [s for s in out if s]


def levels(stmts):
    """[(slot, vtable, body statements)] outermost first, then the base destructor or None."""
    m = VPTR.match(stmts[0]) if stmts else None
    if not m:
        raise ValueError('no vtable store')
    slots, rest = [(int(m.group(1), 0), int(m.group(2), 16))], stmts[1:]
    m = VPTR.match(rest[0]) if rest else None
    if m:                                    # a second base class with a vtable of its own
        slots.append((int(m.group(1), 0), int(m.group(2), 16)))
        rest = rest[1:]
        m = VPTR.match(rest[0]) if rest else None
        if m:                                # and a third, which has no destructor of its own
            slots.append((int(m.group(1), 0), int(m.group(2), 16)))
            rest = rest[1:]
            if rest and VPTR.match(rest[0]):
                raise ValueError('four vtable slots')
    if rest and rest[-1].startswith('if (a0 != 0) { FIELD(int, a0, '):
        inner, base = levels(split(rest[-1][len('if (a0 != 0) { '):-1]))
        return [(slots, rest[:-1])] + inner, base
    b = BASE.match(rest[-1]) if rest else None
    if b:
        return [(slots, rest[:-1])], int(b.group(1), 16)
    return [(slots, rest)], None


def letters(addr):
    return ''.join('abcdefghijklmnop'[int(c, 16)] for c in '%08x' % addr)


def body(stmts, decls):
    text = ' '.join(s + (';' if not s.endswith('}') else '') for s in stmts)
    if re.search(r'\ba1\b', text):
        raise ValueError('body uses the delete flag')
    text = re.sub(r'\br\d+ = (?=f_|\(\()', '', text)
    if re.search(r'\br\d+\b', text):
        raise ValueError('call result used')
    need = [d for d in decls if re.search(r'\b%s\b' % d.split()[-1], text)]
    text = ' '.join(d + ';' for d in need) + (' ' if need else '') + text
    return re.sub(r'\ba0\b', '(int)this', text).strip()


def classes(d, f):
    m = HEAD.match(d.text)
    if not m or d.cpp:
        raise ValueError('not destructor-shaped')
    decls = [x.strip() for x in m.group(2).split(';') if x.strip() and not re.match(r'int r\d+$', x.strip())]
    stmts = split(m.group(3))
    if not stmts or not DELETE.match(stmts[-1]):
        raise ValueError('no delete at the end')
    lv, base = levels(stmts[:-1])
    # The outer classes set two vtable pointers and the inner ones one: a second base that
    # joins part-way down. Nothing destroys it, so like a third base it has virtual
    # functions and no destructor. Where its vtable sits says how many virtual functions
    # the first base has by then.
    late, late_off, root_virtuals, steps = None, 0, 0, []
    counts = [len(slots) for slots, _ in lv]
    if counts[0] == 2 and counts[-1] == 1 and counts == sorted(counts, reverse=True) \
            and len({slots[0][0] for slots, _ in lv}) == 1:
        late = counts.index(1) - 1
        late_off = lv[0][0][1][0]
        gaps = [slots[1][1] - slots[0][1] for slots, _ in lv[:late + 1]]
        if any(g < 12 or g % 4 for g in gaps) or any(a < b for a, b in zip(gaps, gaps[1:])) \
                or late_off < lv[0][0][0][0] + 4 or len({slots[1][0] for slots, _ in lv[:late + 1]}) != 1:
            raise ValueError('a second vtable slot that does not fit a late base')
        steps = [(a - b) // 4 for a, b in zip(gaps, gaps[1:])]
        root_virtuals = (gaps[-1] - 8) // 4 - 1
        lv = [([slots[0]], st) for slots, st in lv]
    member = None                            # the level from which the stores are a member object's
    if len({tuple(off for off, _ in slots) for slots, _ in lv}) != 1:
        # The outer classes store at one offset and the inner ones at 0: the inner ones are
        # the classes of a member object at the start, destroyed after the body, and the
        # outer class keeps its own vtable pointer right behind that member.
        seq = [slots[0][0] for slots, _ in lv]
        if any(len(slots) != 1 for slots, _ in lv) or seq[0] < 4:
            raise ValueError('vtable slot moves between levels')
        member = next(i for i, x in enumerate(seq) if x != seq[0])
        if any(x != seq[0] for x in seq[:member]) or any(x != 0 for x in seq[member:]):
            raise ValueError('vtable slot moves between levels')
    tag, off = letters(f['addr']), lv[0][0][0][0]
    behind = off                             # where the outer vtable pointer is
    if member is not None:
        off = 0
    name = lambda vt: 'K%s_%08x' % (tag, vt)
    out, alias = [], []
    parent = None
    extra = [0] * len(lv)                    # virtual functions each level adds to the first base
    third = None
    if any(len(slots) != len(lv[0][0]) for slots, _ in lv):
        raise ValueError('levels with different numbers of vtable slots')
    if len(lv[0][0]) >= 2:
        # The second vtable is the tail of the first: it starts 8 + 4 * (virtuals of the first
        # base) bytes in, which says how many virtual functions each class has.
        off2 = lv[0][0][1][0]
        gaps = [slots[1][1] - slots[0][1] for slots, _ in lv]
        if base is None or off2 < off + 4 or any(g < 12 or g % 4 for g in gaps) \
                or any(a < b for a, b in zip(gaps, gaps[1:])):
            raise ValueError('two vtable slots that do not fit a second base')
        extra = [(a - b) // 4 for a, b in zip(gaps, gaps[1:] + [gaps[-1]])]
        dummies = ''.join(' virtual void v%d();' % i for i in range((gaps[-1] - 8) // 4 - 1))
        pad = 'char pad[%#x]; ' % off if off else ''
        out.append('struct P%s { %svirtual ~P%s();%s };' % (tag, pad, tag, dummies))
        if off2 > off + 4:
            out.append('struct Q%s : P%s { char gap[%#x]; };' % (tag, tag, off2 - off - 4))
        more, room = '', ''
        if len(lv[0][0]) == 3:
            # The third vtable follows the second base's part of the table, which says how
            # many virtual functions the second base has. The third base is only ever given
            # its vtable pointer here: it has virtual functions and no destructor, and it
            # joins at the innermost class whose destructor is written out in this function.
            off3 = lv[0][0][2][0]
            gaps2 = {slots[2][1] - slots[1][1] for slots, _ in lv}
            if len(gaps2) != 1 or min(gaps2) < 12 or min(gaps2) % 4 or off3 < off2 + 4:
                raise ValueError('three vtable slots that do not fit a third base')
            more = ''.join(' virtual void s%d();' % i for i in range((min(gaps2) - 8) // 4 - 1))
            room = ' char room[%#x];' % (off3 - off2 - 4) if off3 > off2 + 4 else ''
            third = 'T%s' % tag
            out.append('struct %s { virtual void t0(); };' % third)
        out.append('struct S%s { virtual ~S%s();%s };' % (tag, tag, more))
        parent = 'B%s_%08x' % (tag, base)
        out.append('struct %s : %s%s, S%s { virtual ~%s();%s };'
                   % (parent, 'Q' if off2 > off + 4 else 'P', tag, tag, parent, room))
        alias.append('//@ __dt__%d%sFv = f_%08x' % (len(parent), parent, base))
    elif base is not None:
        parent = 'B%s_%08x' % (tag, base)
        pad = 'char pad[%#x]; ' % off if off else ''
        dummies = ''.join(' virtual void v%d();' % i for i in range(root_virtuals))
        out.append('struct %s { %svirtual ~%s();%s };' % (parent, pad, parent, dummies))
        alias.append('//@ __dt__%d%sFv = f_%08x' % (len(parent), parent, base))
    join = len(lv) - 1                       # the level a base without a destructor joins at
    if late is not None:
        if member is not None:
            raise ValueError('a late base and a member object')
        third, join = 'T%s' % tag, late
        out.append('struct %s { virtual void t0(); };' % third)
        for i, n in enumerate(steps):
            extra[i] = n
        if base is None:
            extra[-1] += root_virtuals
    for i, (slots, st) in reversed(list(enumerate(lv))):
        n = name(slots[0][1])
        if member is not None and i == member - 1:
            head = 'struct %s { %s m; ' % (n, parent)
        else:
            head = 'struct %s : %s%s { ' % (n, parent, ', ' + third if third and i == join else '') if parent else \
                'struct %s { %s' % (n, 'char pad[%#x]; ' % off if off else '')
        head += ''.join('virtual void w%d_%d(); ' % (i, k) for k in range(extra[i]))
        b = body(st, decls)
        fill = ' char fill[%#x];' % (behind - 4) if member is not None and i == len(lv) - 1 and behind > 4 else ''
        if late is not None and i == late + 1 and late_off > off + 4:
            fill = ' char room[%#x];' % (late_off - off - 4)
        if i:
            out.append('%svirtual ~%s() { %s }%s };' % (head, n, b, fill))
        else:
            out.append('%svirtual ~%s(); };' % (head, n))
            out.append('%s::~%s() { %s }' % (n, n, b))
            alias.append('//@ __dt__%d%sFv = f_%08x' % (len(n), n, f['addr']))
        parent = n
    ext = ['extern %s D_%08x;' % (t, a) for a, t in sorted(d.externs.items())
           if re.search(r'D_%08x' % a, ' '.join(out))]
    calls = sorted(set(re.findall(r'\bf_[0-9a-f]{8}\b', ' '.join(out))))
    protos = ['extern "C" int %s(...);' % c for c in calls]
    return ext, protos, alias + out


def attempt(f):
    """(function, (externs, prototypes, lines) or None, reason) for one function.

    The first draft is tried, then the plain one and its other readings: the class
    layout is read off the draft, and a typed or rearranged draft can hide it."""
    tmp = os.path.join(rs.ROOT, 'build', '_dtor_%d.cpp' % os.getpid())
    code = rs.read(f['addr'], f['size'])
    last = None
    try:
        drafts = [autogen.draft(f['addr'], code, first=True)]
    except autogen.Skip as err:
        return f, None, str(err)
    try:
        plain = autogen.draft(f['addr'], code, plain=True)
        drafts.append(plain)
    except autogen.Skip:
        plain = None
    texts = []
    for d in drafts:
        for t in [d.text] + [a[0] for a in d.alts][:12]:
            if t not in texts:
                texts.append(t)
    d = drafts[0]
    for t in texts:
        d.text = t
        try:
            e, p, lines = classes(d, f)
        except (autogen.Skip, ValueError) as err:
            last = last or str(err)
            continue
        open(tmp, 'w').write('#include "auto.h"\n#pragma tailcall off\n' + '\n'.join(e + p + lines) + '\n')
        obj, err = match.compile_source(tmp)
        res = {addr: status for name, addr, status, code_, ref in match.check(obj)} if obj else {}
        if res.get(f['addr']) == 'EXACT':
            return f, (e, p, lines), None
        last = 'compiles but differs' if obj else 'does not compile'
    return f, None, last or 'no reading'


def main():
    for region in [r[0] for r in rs.REGIONS]:       # start over: this run replaces the last
        old = os.path.join(rs.ROOT, 'src', 'gen', 'dtorb_%s.cpp' % region)
        if os.path.exists(old):
            os.remove(old)
    taken = autogen.hand_written()
    todo = [f for f in rs.functions() if rs.is_game(f['addr']) and f['addr'] not in taken]
    with concurrent.futures.ProcessPoolExecutor(int(os.environ.get('AUTOGEN_JOBS', '10'))) as pool:
        results = list(pool.map(attempt, todo, chunksize=40))
    for p in glob.glob(os.path.join(rs.ROOT, 'build', '_dtor_*')):
        os.remove(p)
    why, total = {}, 0
    for region in [r[0] for r in rs.REGIONS]:
        path = os.path.join(rs.ROOT, 'src', 'gen', 'dtorb_%s.cpp' % region)
        ext, protos, good = set(), set(), []
        for f, found, reason in results:
            if f['region'] != region:
                continue
            if found is None:
                why[reason] = why.get(reason, 0) + 1
                continue
            ext |= set(found[0]); protos |= set(found[1]); good.append('\n'.join(found[2]))
        if good:
            types = {}
            for e in sorted(ext):                 # one declaration per global: first type wins
                types.setdefault(e.split()[-1], e)
            open(path, 'w').write('/* Generated by tools/py/dtorgen2.py: destructors with a body. */\n'
                                  '#include "auto.h"\n#pragma tailcall off\n\n'
                                  + '\n'.join(sorted(types.values()) + sorted(protos)) + '\n\n' + '\n\n'.join(good) + '\n')
        print('%s: %d destructors' % (region, len(good)))
        total += len(good)
    print(total, 'kept;', ', '.join('%s (%d)' % kv for kv in sorted(why.items(), key=lambda kv: -kv[1])[:8]))


if __name__ == '__main__':
    main()
