"""A random source permuter: hill-climbs a near miss toward retail by small source edits.

    python tools/py/randperm.py ADDR [ADDR ...] [--rounds N] [--batch M] [--seed S]
    python tools/py/randperm.py --list FILE [--jobs J] [--max-start D] ...

--max-start D: only climb from functions whose closest reading is at most D instructions off.

For each function it takes the drafter's closest reading, then repeats: make M variants of
the best few (each one to three random edits), compile them all in one file, score each by
how many instructions differ from retail, keep the best. The edits are the kind that move
MWCC's register choices and scheduling without changing what the code does:

  - declarations in another order
  - the operands of + * & | ^ == != swapped
  - two neighbouring statements that do not touch each other's variables swapped
  - a variable set once and read once replaced by what it was set to
  - a repeated member read moved into a new variable
  - an int variable made unsigned, or the other way

A function that reaches 0 is written to src/gen/rperm_<addr>.c(pp) and checked with match.py.
"""
import concurrent.futures
import difflib
import os
import random
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
os.environ.setdefault('MATCH_TIMEOUT', '240')      # a variant that hangs the compiler is dropped
import autogen
import match
import permute
import rs

OUT = os.path.join(rs.ROOT, 'src', 'gen')
DECLS = re.compile(r'\) \{ ((?:[\w ]+ \*?\w+; )+)')
ATOM = r'(?:FIELD\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)|\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)|\w+(?:->\w+)?)'


def words(code):
    return [code[k:k + 4] for k in range(0, len(code) - 3, 4)]


def score(code, ref):
    """Instructions that differ (inserted, deleted or replaced); 0 is a match."""
    if code is None:
        return None
    if code == ref:
        return 0
    sm = difflib.SequenceMatcher(None, words(code), words(ref), autojunk=False)
    return sum(max(i2 - i1, j2 - j1) for tag, i1, i2, j1, j2 in sm.get_opcodes() if tag != 'equal')


# --- edits ---------------------------------------------------------------------------
def e_decls(text, rnd):
    m = DECLS.search(text)
    if not m:
        return None
    decls = [x.strip() + ';' for x in m.group(1).split(';') if x.strip()]
    if len(decls) < 2:
        return None
    i, j = rnd.sample(range(len(decls)), 2)
    decls[i], decls[j] = decls[j], decls[i]
    return text[:m.start(1)] + ' '.join(decls) + ' ' + text[m.end(1):]


def e_commute(text, rnd):
    pat = re.compile(r'(?<![\w)>])(%s) (\+|\*|&|\||\^|==|!=) (%s)(?![\w(])' % (ATOM, ATOM))
    ms = [m for m in (pat.match(text, i) for i in range(len(text)) if text[i] in '(Fabcdefghijklmnopqrstuvwxyz0123456789') if m]
    ms = [m for m in ms if not text[m.end():m.end() + 2].startswith(' =')]
    if not ms:
        return None
    m = rnd.choice(ms)
    return text[:m.start()] + '%s %s %s' % (m.group(3), m.group(2), m.group(1)) + text[m.end():]


STMT = re.compile(r'(?<=[;{}] )((\w+) = [^;{}]+;) ((\w+) = [^;{}]+;)')


def e_swap(text, rnd):
    ms = list(STMT.finditer(text))
    rnd.shuffle(ms)
    for m in ms:
        a, va, b, vb = m.group(1), m.group(2), m.group(3), m.group(4)
        if va == vb or re.search(r'\b%s\b' % va, b) or re.search(r'\b%s\b' % vb, a):
            continue
        if '(' in a.split('=', 1)[1] and '(' in b.split('=', 1)[1] and ('f_' in a or 'f_' in b or '->v' in a or '->v' in b):
            continue                                       # (two calls: their order is not ours to change)
        return text[:m.start()] + b + ' ' + a + text[m.end():]
    return None


def e_inline(text, rnd):
    names = re.findall(r'\bint ([a-z]\d+);', text)
    rnd.shuffle(names)
    for v in names:
        sets = list(re.finditer(r'(?<=[;{}] )%s = ([^;{}]+); ' % v, text))
        if len(sets) != 1 or len(re.findall(r'\b%s\b' % v, text)) != 3:
            continue
        m = sets[0]
        rest = text[m.end():]
        use = re.search(r'\b%s\b' % v, rest)
        between = rest[:use.start()]
        if re.search(r'[{}]|\bf_|->v|goto|L\w+:', between):
            continue
        out = text[:m.start()] + rest[:use.start()] + '(%s)' % m.group(1) + rest[use.end():]
        return re.sub(r'\bint %s; ' % v, '', out, count=1)
    return None


def e_hoist(text, rnd):
    reads = re.findall(r'FIELD\((?:[^()]|\([^()]*\))*\)|\b[a-z]\d+->m[0-9a-f]+\b', text)
    twice = [r for r in set(reads) if reads.count(r) >= 2 and not re.search(re.escape(r) + r' =', text)]
    if not twice:
        return None
    r = rnd.choice(sorted(twice))
    first = text.find(r)
    stmt = max(text.rfind('; ', 0, first), text.rfind('{ ', 0, first), text.rfind('} ', 0, first)) + 2
    if text[stmt - 2:stmt] == '{ ' and DECLS.search(text) and DECLS.search(text).end() > first:
        return None
    n = max([int(x) for x in re.findall(r'\bh(\d+)\b', text)] or [0]) + 1
    name = 'h%d' % n
    typ = re.match(r'FIELD\(([\w ]+),', r)
    typ = typ.group(1) if typ else 'int'
    body = text[:stmt] + '%s = %s; ' % (name, r) + text[stmt:first] + text[first:].replace(r, name)
    m = DECLS.search(body)
    if not m:
        return None
    return body[:m.start(1)] + '%s %s; ' % (typ, name) + body[m.start(1):]


def e_sign(text, rnd):
    """A variable or a FIELD access made unsigned, or the other way (int, char, short)."""
    ms = list(re.finditer(r'\b((?:unsigned )?(?:int|char|short)) (\w+);', text)) + \
        list(re.finditer(r'(?<=FIELD\()((?:volatile )?(?:unsigned )?(?:int|char|short))(?=,)', text))
    ms = [m for m in ms if m.group(1)]
    if not ms:
        return None
    m = rnd.choice(ms)
    typ = m.group(1)
    flip = typ.replace('unsigned ', '') if 'unsigned ' in typ else typ.replace('volatile ', 'volatile unsigned ') if 'volatile ' in typ else 'unsigned ' + typ
    return text[:m.start(1)] + flip + text[m.end(1):]


def e_bool(text, rnd):
    """A variable only ever set to 0, 1 or a compare made a bool: MWCC sets a bool to
    true with daddiu, an int to 1 with addiu."""
    ms = [m for m in re.finditer(r'\b(?:unsigned int|unsigned char|int) ([a-z]\d+);', text)
          if re.search(r'\b%s = 1;' % m.group(1), text)]
    if not ms:
        return None
    m = rnd.choice(ms)
    return text[:m.start()] + 'bool %s;' % m.group(1) + text[m.end():]


def e_test(text, rnd):
    """A zero test spelled another way: x != 0, x, !(x == 0); x == 0, !x, !(x != 0)."""
    ms = list(re.finditer(r'\((%s) (!=|==) 0\)' % ATOM, text)) + \
        list(re.finditer(r'\(!(%s)\)' % ATOM, text))
    if not ms:
        return None
    m = rnd.choice(ms)
    x = m.group(1)
    if m.lastindex == 2:
        opts = ['(%s)' % x, '(!(%s == 0))' % x] if m.group(2) == '!=' else ['(!%s)' % x, '(!(%s != 0))' % x]
    else:
        opts = ['(%s == 0)' % x, '(!(%s != 0))' % x]
    return text[:m.start()] + rnd.choice(opts) + text[m.end():]


def e_widen(text, rnd):
    """A char or short variable (or parameter) made int: retail may never mask it."""
    ms = list(re.finditer(r'(?<=[({;,] )(?:unsigned )?(?:char|short)(?= \w+[;,)])', text)) + \
        list(re.finditer(r'(?<=\()(?:unsigned )?(?:char|short)(?= a\d)', text))
    if not ms:
        return None
    m = rnd.choice(ms)
    return text[:m.start()] + 'int' + text[m.end():]


def e_dropargs(text, rnd):
    """The last argument of a direct call dropped (a callee taking fewer than the draft
    passes leaves an argument register unset)."""
    ms = list(re.finditer(r'\bf_[0-9a-f]{8}\(([^()]*(?:\([^()]*\)[^()]*)*), ([^(),]+)\)(?! \{)', text))
    own = re.match(r'[^(]*\b(f_[0-9a-f]{8})\(', text)
    ms = [m for m in ms if not (own and m.group(0).startswith(own.group(1) + '('))]   # (a call to itself must keep the header's count)
    if not ms:
        return None
    m = rnd.choice(ms)
    return text[:m.start(1)] + m.group(1) + ')' + text[m.end():]


def e_late(text, rnd):
    """A constant in a compare moved into a local set at the top: MWCC learns its value late
    and tests through $at (slti $at / sltu $at) as retail does."""
    ms = list(re.finditer(r'(?<= )(<|<=|>|>=|==|!=) (-?(?:0x[0-9a-f]+|\d+))(?=\))', text))
    m0 = DECLS.search(text)
    if not ms or not m0:
        return None
    m = rnd.choice(ms)
    n = max([int(x) for x in re.findall(r'\bk(\d+)\b', text)] or [0]) + 1
    name = 'k%d' % n
    body = text[:m.start(2)] + name + text[m.end(2):]
    m0 = DECLS.search(body)
    typ = 'unsigned int' if re.search(r'\(unsigned\)\s*\w+ %s %s' % (re.escape(m.group(1)), name), body) else 'int'
    return body[:m0.start(1)] + '%s %s; ' % (typ, name) + body[m0.start(1):m0.end(1)] + \
        '%s = %s; ' % (name, m.group(2)) + body[m0.end(1):]


PRAGMAS = [('opt_common_subs', 'off'), ('opt_loop_invariants', 'off'), ('opt_dead_assignments', 'off'),
           ('opt_arithtransformation', 'off'), ('opt_propagation', 'off'), ('opt_dead_code', 'off'),
           ('opt_strength_reduction', 'off'), ('opt_foldconstants', 'off'), ('opt_lifetimes', 'off'),
           ('opt_rotateloops', 'on')]
PRAGMA = re.compile(r'^#pragma (\w+) (on|off)\n(.*)\n#pragma \1 reset$', re.S)


def with_pragma(text, name, state):
    """text compiled with one optimiser setting changed (retail's settings differed by file)."""
    m = PRAGMA.match(text)
    if m:
        text = m.group(3)
    return '#pragma %s %s\n%s\n#pragma %s reset' % (name, state, text, name)


def e_pragma(text, rnd):
    m = PRAGMA.match(text)
    if m and rnd.random() < 0.3:
        return m.group(3)
    return with_pragma(text, *rnd.choice(PRAGMAS))


EDITS = [e_pragma, e_bool, e_late, e_late,e_test, e_test, e_widen, e_dropargs, e_decls, e_decls, e_commute, e_commute, e_swap, e_swap, e_inline, e_hoist, e_sign]


def mutate(text, rnd):
    out = text
    for _ in range(rnd.choice((1, 1, 2, 3))):
        for _ in range(6):
            try:
                t = rnd.choice(EDITS)(out, rnd)
            except (AttributeError, IndexError, ValueError):
                t = None                      # (an edit met a text it has no pattern for)
            if t and t != out:
                out = t
                break
    return out if out != text else None


# --- search -----------------------------------------------------------------------------
def climb(addr, rounds=40, size=60, seed=1, keep=4, max_start=None):
    f = [x for x in rs.functions() if x['addr'] == addr][0]
    ref = rs.read(addr, f['size'])
    d = autogen.draft(addr, ref)
    texts = list(dict.fromkeys([d.text] + [a[0] for a in d.alts]))
    saved = os.path.join(os.environ.get('RANDPERM_SEED', ''), '%08x.txt' % addr)
    if os.environ.get('RANDPERM_SEED') and os.path.exists(saved):
        # the closest text an earlier run saved (RANDPERM_DUMP): start from it as well
        texts.insert(0, open(saved).read().split('\n\n')[0])
    rnd = random.Random(seed ^ addr)
    best = []
    try:
        for i in range(0, len(texts), 150):
            for t, c in permute.batch(f, d, texts[i:i + 150]) or []:
                s = score(c, ref)
                if s is not None:
                    best.append((s, t))
        if not best:
            return addr, None, None
        best.sort(key=lambda x: x[0])
        # the closest reading under each optimiser setting too
        for t, c in permute.batch(f, d, [with_pragma(best[0][1], n, st) for n, st in PRAGMAS]) or []:
            sc = score(c, ref)
            if sc is not None:
                best.append((sc, t))
        best.sort(key=lambda x: x[0])
        best = best[:keep]
        start = best[0][0]
        if max_start is not None and start > max_start:
            return addr, start, start            # too far off to climb
        seen = {t for s, t in best}
        for _ in range(rounds):
            if best[0][0] == 0:
                break
            kids = []
            for _ in range(size * 3):
                parent = best[min(int(rnd.expovariate(1.0)), len(best) - 1)][1]
                k = mutate(parent, rnd)
                if k and k not in seen:
                    seen.add(k)
                    kids.append(k)
                if len(kids) >= size:
                    break
            if not kids:
                break
            for t, c in permute.batch(f, d, kids) or []:
                s = score(c, ref)
                if s is not None:
                    best.append((s, t))
            best.sort(key=lambda x: x[0])
            best = best[:keep]
    finally:
        permute.cleanup(f)
    if best[0][0] == 0:
        write(f, d, best[0][1])
    elif os.environ.get('RANDPERM_DUMP'):
        # the closest text and where it still parts from retail, for finding new edits
        dump(f, d, best[0][1], ref)
    return addr, start, best[0][0]


def dump(f, d, text, ref):
    """Write the best text and its first differing instructions to RANDPERM_DUMP/<addr>.txt."""
    out = os.environ['RANDPERM_DUMP']
    os.makedirs(out, exist_ok=True)
    res = permute.batch(f, d, [text]) or [(text, None)]
    permute.cleanup(f)
    code = res[0][1]
    lines = [text, '']
    if code is not None:
        a, b = words(code), words(ref)
        sm = difflib.SequenceMatcher(None, a, b, autojunk=False)
        for tag, i1, i2, j1, j2 in sm.get_opcodes():
            if tag != 'equal':
                lines.append('%s ours %s | retail %s' % (tag, ' '.join(x[::-1].hex() for x in a[i1:i2]),
                                                       ' '.join(x[::-1].hex() for x in b[j1:j2])))
    with open(os.path.join(out, '%08x.txt' % f['addr']), 'w') as o:
        o.write('\n'.join(lines) + '\n')


def write(f, d, text):
    path = os.path.join(OUT, 'rperm_%08x%s' % (f['addr'], '.cpp' if d.cpp else '.c'))
    with open(path, 'w') as o:
        o.write('/* Found by tools/py/randperm.py from the drafter\'s closest reading. */\n')
        o.write('#include "auto.h"\n#pragma tailcall off\n')
        for a, t in sorted(d.externs.items()):
            o.write('extern %s D_%08x;\n' % (t, a))
        for a in sorted(d.callees - {f['addr']}):
            o.write('int f_%08x(%s);\n' % (a, '...' if d.cpp else ''))
        for nm in sorted(getattr(d, 'protos', {})):
            o.write(d.protos[nm] + ';\n')
        o.write(text + '\n')
    obj = match.compile_source(path)[0]
    res = [r for r in match.check(obj) if r[1] == f['addr']] if obj else []
    if not res or res[0][2] != 'EXACT':
        os.remove(path)                       # (a header clash: leave it to the next run)


def all_defined():
    """Every function some source file defines (permute.defined() leaves out the
    permuter's own files, which it rewrites; here they count)."""
    import glob
    out = set()
    for p in glob.glob(os.path.join(rs.ROOT, 'src', '**', '*.c*'), recursive=True):
        out |= {int(x, 16) for x in re.findall(r'^[A-Za-z_][\w \*]*\bf_([0-9a-f]{8})\s*\([^;{]*\)\s*\{',
                                                open(p, errors='replace').read(), re.M)}
    return out


def main():
    args = sys.argv[1:]
    opt = lambda name, default: type(default)(args[args.index(name) + 1]) if name in args else default
    rounds, size, seed, jobs = opt('--rounds', 40), opt('--batch', 60), opt('--seed', 1), opt('--jobs', 10)
    max_start = opt('--max-start', 0) or None
    if '--list' in args:
        addrs = [int(x, 16) for x in open(args[args.index('--list') + 1]).read().split()]
    else:
        addrs = [int(a, 16) for a in args if re.fullmatch(r'(0x)?[0-9a-fA-F]{6,8}', a)]
    taken = all_defined() | permute.defined()
    addrs = [a for a in addrs if a not in taken]
    won = 0
    with concurrent.futures.ProcessPoolExecutor(jobs) as pool:
        futs = [pool.submit(climb, a, rounds, size, seed, 4, max_start) for a in addrs]
        for fut in concurrent.futures.as_completed(futs):
            try:
                a, start, end = fut.result()
            except Exception as e:
                print('error', e, flush=True)
                continue
            won += end == 0
            print('%08x  %s -> %s%s' % (a, start, end, '  MATCH' if end == 0 else ''), flush=True)
    print('%d of %d matched' % (won, len(addrs)))


if __name__ == '__main__':
    main()
