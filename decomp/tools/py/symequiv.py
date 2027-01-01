"""Prove that a draft behaves like retail although its instructions are ordered or laid out differently.

usage: python tools/py/symequiv.py draft.cpp [...]

Both versions run symbolically from one conditional branch to the next, starting from the set
of registers known to be equal there. At every branch, call and return the conditions, the
call targets, the arguments the callee reads, and the memory writes must be equal. Writes may
trade places only if their addresses cannot overlap (same base and separate ranges, or stack
against a fixed address). Unknown instructions stop the proof.
A register that holds the contents of a fixed or register-based address keeps that meaning until something may
have written there.
Registers saved in the prologue are followed by name, so the frames may differ in size; the
save area is assumed to be reached only by the saves and restores themselves.
Assumed: ordinary reads may move past each other (hardware registers read in another order are
not noticed); addition of floats is commutative, multiplication is NOT (PlayStation 2 rounding).
"""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rs, match
from equiv import livein, GPR

M32 = 0xffffffff
def s32(v): v &= M32; return v - (1 << 32) if v >> 31 else v
def s64(v): v &= (1 << 64) - 1; return v - (1 << 64) if v >> 63 else v
def s16(v): v &= 0xffff; return v - 0x10000 if v >> 15 else v

class Stop(Exception): pass

IDS = {}; TERMS = []; FACT = {}
def T(*t):
    """hash-consed term"""
    i = IDS.get(t)
    if i is None: i = IDS[t] = len(TERMS); TERMS.append(t)
    return i
def C(v): return T('c', s64(v))
def isc(t): return TERMS[t][0] == 'c'
def cv(t): return TERMS[t][1]
ZERO = C(0)

def rng(t):
    """(lowest, highest) signed 64-bit value or None"""
    x = TERMS[t]; k = x[0]
    if k == 'c': return x[1], x[1]
    if t in FACT: return FACT[t]
    if k == 'ld':
        return {'lb': (-128, 127), 'lbu': (0, 255), 'lh': (-32768, 32767), 'lhu': (0, 65535), 'lwu': (0, M32), 'lw': (-1 << 31, M32 >> 1)}.get(x[1])
    if k in ('slt', 'sltu', 'fcc', 'ltz', 'lez', 'eq'): return 0, 1
    if k in ('lin', 'w'): return -1 << 31, M32 >> 1
    if k == 'and':
        for o in x[1:]:
            if isc(o) and cv(o) >= 0: return 0, cv(o)
        r = [rng(o) for o in x[1:]]; r = [q for q in r if q and q[0] >= 0]
        if r: return 0, min(q[1] for q in r)
    if k in ('or', 'xor'):
        r = [rng(o) for o in x[1:]]
        if all(r):
            if all(q[0] >= 0 for q in r): return 0, (1 << max(q[1].bit_length() for q in r)) - 1
            if all(-1 << 31 <= q[0] and q[1] < 1 << 31 for q in r): return -1 << 31, M32 >> 1
    if k == 'sel':
        p, q = rng(x[2]), rng(x[3])
        if p and q: return min(p[0], q[0]), max(p[1], q[1])
    if k == 'sext': return -1 << (x[1] - 1), (1 << (x[1] - 1)) - 1
    if k == 'zext': return 0, (1 << x[1]) - 1
    return None
def is32(t):
    r = rng(t); return r is not None and r[0] >= -1 << 31 and r[1] < 1 << 31

def formula(t, home, alive, depth=0):
    """(shape, leaf): t written over one single register; None if it needs more, or reads memory that
    may have changed since"""
    x = TERMS[t]; k = x[0]
    if k == 'c': return ('c', x[1]), None
    if depth > 8: return None
    if k == 'lin': kids = [a for a, c in x[1]]; rest = (tuple(c for a, c in x[1]), x[2])
    elif k in ('sll', 'srl', 'sra', 'dsll', 'dsrl', 'dsra'): kids = [x[1]]; rest = x[2]
    elif k in ('sext', 'zext'): kids = [x[2]]; rest = x[1]
    elif k in ('and', 'or', 'xor', 'eq', 'sel', 'ltz', 'lez', 'slt', 'sltu', 'dadd'): kids = list(x[1:]); rest = None
    elif k == 'ld' and alive(t): kids = [x[2]]; rest = x[1]
    else: return (('#',), t) if t in home else None
    out = []; leaf = None
    for a in kids:
        r = formula(a, home, alive, depth + 1)
        if r is None or (r[1] is not None and leaf is not None and r[1] != leaf): return None
        out.append(r[0]); leaf = r[1] if leaf is None else leaf
    if k in ('and', 'or', 'xor', 'eq', 'dadd'): out.sort(key=repr)
    if k == 'lin': z = sorted(zip(map(repr, out), out, rest[0]), key=lambda q: (q[0], q[2])); out = [q[1] for q in z]; rest = (tuple(q[2] for q in z), rest[1])
    return (k, tuple(out), rest), leaf

def build(f, leaf):
    if f[0] == '#': return leaf
    if f[0] == 'c': return C(f[1])
    k, kids, rest = f; a = [build(q, leaf) for q in kids]
    if k == 'lin':
        t = C(rest[1])
        for q, c in zip(a, rest[0]): t = add32(t, scale(q, c))
        return t
    if k in ('sll', 'srl', 'sra', 'dsll', 'dsrl', 'dsra'): return shift(k, a[0], rest)
    if k in ('sext', 'zext'): return ext(k == 'sext', rest, a[0])
    if k == 'ld': return T('ld', rest, a[0], (), T('mem', 'start'))
    if k == 'and': return and_(*a)
    if k == 'or': return or_(*a)
    if k == 'sel': return select(*a)
    if k in ('xor', 'eq', 'dadd'): return srt(k, *a)
    return less(k, *a) if k in ('slt', 'sltu') else T(k, *a)

def pretty(t, d=0):
    x = TERMS[t]
    if x[0] == 'c': return hex(x[1])
    if x[0] == 'in': return x[1].replace("'", '')
    if d > 5: return '..'
    if x[0] == 'lin': return '(' + ' + '.join((pretty(a, d + 1) if c == 1 else '%s*%d' % (pretty(a, d + 1), s32(c))) for a, c in x[1]) + (' + %#x' % s32(x[2]) if x[2] else '') + ')'
    if x[0] == 'ld': return '%s[%s%s]' % (x[1], pretty(x[2], d + 1), '; after %d writes' % len(x[3]) if x[3] else '')
    if x[0] in ('sll', 'srl', 'sra', 'dsll', 'dsrl', 'dsra'): return '%s(%s, %d)' % (x[0], pretty(x[1], d + 1), x[2])
    if x[0] in ('sext', 'zext'): return '%s%d(%s)' % (x[0], x[1], pretty(x[2], d + 1))
    n = 1 if x[0] in ('sel', 'and', 'or', 'xor', 'eq', 'nor', 'lez', 'ltz', 'dadd', 'fadd', 'slt', 'sltu') else 2
    return '%s(%s)' % (x[0] + ('' if n == 1 else '.' + str(x[1])), ', '.join(pretty(a, d + 1) if isinstance(a, int) and a < len(TERMS) else str(a) for a in x[n:]))

def lin_parts(t):
    x = TERMS[t]
    if x[0] == 'c': return {}, x[1] & M32
    if x[0] == 'lin': return dict(x[1]), x[2]
    return {t: 1}, 0
def lin(parts, k):
    p = tuple(sorted((a, c & M32) for a, c in parts.items() if c & M32)); k &= M32
    if not p: return C(s32(k))
    if len(p) == 1 and p[0][1] == 1 and k == 0 and is32(p[0][0]): return p[0][0]
    return T('lin', p, k)
def add32(a, b, sign=1):
    p, k = lin_parts(a); p = dict(p); q, m = lin_parts(b)
    for t, c in q.items(): p[t] = p.get(t, 0) + sign * c
    return lin(p, k + sign * m)
def scale(a, n):
    p, k = lin_parts(a); return lin({t: c * n for t, c in p.items()}, k * n)
def srt(k, a, b):
    if isc(a) and isc(b) and k in ('xor', 'nor', 'eq', 'dadd'):
        p, q = cv(a), cv(b); return C({'xor': p ^ q, 'nor': ~(p | q), 'eq': int(p == q), 'dadd': p + q}[k])
    return T(k, *sorted((a, b)))
def and_(a, b):
    if isc(a): a, b = b, a
    if isc(a) and isc(b): return C(cv(a) & cv(b))
    if isc(b):
        m = cv(b)
        if m == 0: return ZERO
        r = rng(a)
        if r and r[0] >= 0 and m >= 0 and (m & (m + 1)) == 0 and r[1] <= m: return a
        x = TERMS[a]
        if x[0] == 'and' and any(isc(o) for o in x[1:]):
            o = [o for o in x[1:] if not isc(o)]; c = [cv(o) for o in x[1:] if isc(o)]
            if len(o) == 1: return and_(o[0], C(c[0] & m))
        if m >= 0 and x[0] in ('sext', 'zext') and m < 1 << (x[1] - 1): return and_(x[2], b)
        if m == 0xff and x[0] == 'ld' and x[1] == 'lb': return T('ld', 'lbu', *x[2:])
        if m == 0xffff and x[0] == 'ld' and x[1] == 'lh': return T('ld', 'lhu', *x[2:])
    return a if a == b else srt('and', a, b)
def or_(a, b):
    if a == ZERO: return b
    if b == ZERO or a == b: return a
    if isc(a) and isc(b): return C(cv(a) | cv(b))
    return srt('or', a, b)
def ext(sign, n, a):
    r = rng(a); lo, hi = (-1 << (n - 1), (1 << (n - 1)) - 1) if sign else (0, (1 << n) - 1)
    if r and lo <= r[0] and r[1] <= hi: return a
    if isc(a): v = cv(a) & ((1 << n) - 1); return C(v - (1 << n) if sign and v >> (n - 1) else v)
    x = TERMS[a]
    if x[0] in ('sext', 'zext') and x[1] >= n: a = x[2]
    if n == 32 and sign: return add32(a, ZERO)
    if not sign and n < 32: return and_(a, C((1 << n) - 1))
    return T('sext' if sign else 'zext', n, a)
def shift(op, a, n):
    if n == 0: return a if op[0] == 'd' else add32(a, ZERO)
    x = TERMS[a]
    if op == 'sll': return scale(a, 1 << n)
    if isc(a):
        v = cv(a)
        return C({'srl': s32((v & M32) >> n), 'sra': s32(v) >> n, 'dsll': v << n, 'dsrl': (v & (1 << 64) - 1) >> n, 'dsra': v >> n}[op])
    if op in ('dsrl', 'dsra') and x[0] == 'dsll' and x[2] == n: return ext(op == 'dsra', 64 - n, x[1])
    if op == 'sra' and x[0] == 'lin' and len(x[1]) == 1 and x[2] == 0 and x[1][0][1] == 1 << n: return ext(True, 32 - n, x[1][0][0])
    if op == 'srl' and x[0] == 'lin' and len(x[1]) == 1 and x[2] == 0 and x[1][0][1] == 1 << n: return ext(False, 32 - n, x[1][0][0])
    r = rng(a)
    if r and r[0] >= 0: op = {'srl': 'dsra', 'sra': 'dsra', 'dsrl': 'dsra'}.get(op, op) if r[1] < 1 << 31 else op
    if op == 'sra' and is32(a): op = 'dsra'
    return T(op, a, n)

def less(k, a, b):
    if isc(a) and isc(b):
        u = (1 << 64) - 1; return C(int(cv(a) < cv(b) if k == 'slt' else cv(a) & u < cv(b) & u))
    return T(k, a, b)

def select(t, yes, no):
    """yes if t is not zero, else no"""
    while True:
        x = TERMS[t]
        if x[0] == 'xor' and any(isc(z) and cv(z) == 1 for z in x[1:]):
            z = [z for z in x[1:] if not isc(z)]
            if z and rng(z[0]) == (0, 1): t = z[0]; yes, no = no, yes; continue
        if x[0] == 'sltu' and x[1] == ZERO: t = x[2]; continue
        if x[0] == 'sltu' and x[2] == C(1): t = x[1]; yes, no = no, yes; continue
        break
    r = rng(t)
    if yes == no: return yes
    if isc(t): return yes if cv(t) else no
    if r and (r[0] > 0 or r[1] < 0): return yes
    return T('sel', t, yes, no)

SIZE = {'sb': 1, 'lb': 1, 'lbu': 1, 'sh': 2, 'lh': 2, 'lhu': 2, 'sw': 4, 'lw': 4, 'lwu': 4, 'sd': 8, 'ld': 8, 'sq': 16, 'lq': 16}
LOADS = {0x1e: 'lq', 0x20: 'lb', 0x21: 'lh', 0x23: 'lw', 0x24: 'lbu', 0x25: 'lhu', 0x27: 'lwu', 0x31: 'lw', 0x36: 'lq', 0x37: 'ld'}
STORES = {0x1f: 'sq', 0x28: 'sb', 0x29: 'sh', 0x2b: 'sw', 0x39: 'sw', 0x3e: 'sq', 0x3f: 'sd'}
UNAL = {0x22: 'lwl', 0x26: 'lwr', 0x1a: 'ldl', 0x1b: 'ldr'}
UNAS = {0x2a: 'swl', 0x2e: 'swr', 0x2c: 'sdl', 0x2d: 'sdr'}

def save_slots(words):
    """{(register, offset)} the prologue saves: first straight run of code, untouched callee-saved registers"""
    r = {}; dirty = set(); n = 0
    for w in words:
        op, a, b = w >> 26, w >> 21 & 31, w >> 16 & 31
        if op == 9 and a == b == 29: n += 1
        key = ('f%d' % b) if op == 0x39 else b
        if a == 29 and n == 1 and (op == 0x3f and b == 31 or op == 0x1f and b in (16, 17, 18, 19, 20, 21, 22, 23, 30) or op == 0x39 and b >= 20) and key not in dirty:
            if key not in r: r[key] = s16(w)
        elif op in (0, 28): dirty.add(w >> 11 & 31)
        elif 8 <= op <= 15 or op in LOADS and op not in (0x31, 0x36) or op in (24, 25): dirty.add(b)
        elif op == 0x31: dirty.add('f%d' % b)
        elif op == 17 and w >> 21 & 31 in (16, 20): dirty.add('f%d' % (w >> 6 & 31))
        elif op == 17 and a == 4: dirty.add('f%d' % (w >> 11 & 31))
        if op in (2, 3, 4, 5, 6, 7, 1, 20, 21, 22, 23) or op == 0 and w & 63 in (8, 9) or op == 17 and a == 8: break
    return r

class Side:
    def __init__(self, base, words, loose, stack):
        self.base, self.w, self.loose, self.stack = base, words, loose, stack
        self.saves = save_slots(words)

    def split(self, a):
        x = TERMS[a]
        if x[0] == 'c': return (), s32(x[1])
        if x[0] == 'lin': return x[1], s32(x[2])
        return ((a, 1),), 0
    def apart(self, e, f):
        """can the two accesses (kind, address, size) not overlap?"""
        if e[0] == 'op' or f[0] == 'op': return False
        (p, j), (q, k) = self.split(e[1]), self.split(f[1])
        if p == q: return j + e[2] <= k or k + f[2] <= j
        sp = lambda z: len(z) == 1 and z[0] == (self.stack, 1)
        return (sp(p) and q == ()) or (sp(q) and p == ())
    def canon(self, log):
        todo = list(log); out = []
        while todo:
            free = [i for i, e in enumerate(todo) if all(self.apart(e, todo[j]) for j in range(i))]
            i = min(free, key=lambda i: repr(todo[i])); out.append(todo.pop(i))
        return tuple(out)
    def load(self, op, a, log, mem):
        n = SIZE[op]; me = ('ld', a, n); deps = []
        for e in reversed(log):
            if self.apart(e, me): continue
            if not deps and e[0] == 'st' and e[1] == a and e[2] == n:
                v = e[3]
                if op == 'lq' or op == 'ld': return v
                if op == 'lw': return add32(v, ZERO)
                return ext(op in ('lb', 'lh'), 8 * n, v)
            deps.append(e)
        return T('ld', op, a, self.canon(deps[::-1]), mem)

    def run(self, pc, R, mem):
        """execute to the next conditional branch or return"""
        log = []; calls = []; seen = set(); R = dict(R)
        while True:
            if pc in seen: return ('at', pc, None, None), R, log, calls, mem
            i = (pc - self.base) // 4
            if not 0 <= i < len(self.w) - 1: raise Stop('leaves the function at %x' % pc)
            w = self.w[i]; op = w >> 26; rsx = w >> 21 & 31; rt = w >> 16 & 31; fn = w & 63
            tgt = pc + 4 + 4 * s16(w); cond = None; likely = False; g = lambda r: R[r] if r else ZERO
            eq = lambda a, b: T('eq', *sorted((a, b)))   # decided below
            if op in (4, 20): cond = (eq(g(rsx), g(rt)), True)
            elif op in (5, 21): cond = (eq(g(rsx), g(rt)), False)
            elif op in (6, 22): cond = (T('lez', g(rsx)), True)
            elif op in (7, 23): cond = (T('lez', g(rsx)), False)
            elif op == 1 and rt in (0, 2): cond = (T('ltz', g(rsx)), True)
            elif op == 1 and rt in (1, 3): cond = (T('ltz', g(rsx)), False)
            elif op == 17 and rsx == 8: cond = (R['fcc'], bool(rt & 1))
            likely = op in (20, 21, 22, 23) or (op == 1 and rt in (2, 3)) or (op == 17 and rsx == 8 and rt & 2)
            if cond:
                seen.add(pc); t, want = cond; x = TERMS[t]; val = None
                if x[0] == 'eq':
                    if x[1] == x[2]: val = True
                    elif isc(x[1]) and isc(x[2]): val = False
                    elif x[1] == ZERO or x[2] == ZERO:   # a flag compared with zero
                        o = x[2] if x[1] == ZERO else x[1]; y = TERMS[o]; r = rng(o)
                        if r and (r[0] > 0 or r[1] < 0): val = False
                        elif y[0] == 'sltu' and y[1] == ZERO: t = T('eq', *sorted((ZERO, y[2])))    # (0 < x) == 0 is x == 0: same sense
                        elif y[0] == 'xor' and any(isc(z) and cv(z) == 1 for z in y[1:]):
                            z = [z for z in y[1:] if not isc(z)][0]
                            if rng(z) == (0, 1): t = T('eq', *sorted((ZERO, z))); want = not want
                        elif y[0] == 'sel' and isc(y[2]) and isc(y[3]) and (cv(y[2]) == 0) != (cv(y[3]) == 0):
                            t = T('eq', *sorted((ZERO, y[1])))      # 0-or-something chosen by a value: test that value
                            if cv(y[2]) == 0: want = not want
                elif isc(x[1]): val = cv(x[1]) <= 0 if x[0] == 'lez' else cv(x[1]) < 0
                if val is not None:
                    take = val == want
                    if take or not likely: self.ex(i + 1, R, log, mem)
                    pc = tgt if take else pc + 8; continue
                skip = (tgt - pc) // 4 - 2                 # instructions jumped over, after the slot
                if not likely and 1 <= skip <= 4 and all(self.pure(i + 2 + q) for q in range(skip)):
                    self.ex(i + 1, R, log, mem); Z = dict(R)
                    for q in range(skip): self.ex(i + 2 + q, Z, log, mem)
                    for l in R:
                        if R[l] != Z[l]: R[l] = select(t, R[l], Z[l]) if want else select(t, Z[l], R[l])
                    seen.discard(pc); pc = tgt; continue
                if likely: raise Stop('undecided likely branch at %x' % pc)
                self.ex(i + 1, R, log, mem)
                yes, no = (tgt, pc + 8) if want else (pc + 8, tgt)
                return ('if', t, yes, no), R, log, calls, mem
            if op == 0 and fn == 8:
                t = g(rsx); self.ex(i + 1, R, log, mem)
                if rsx != 31:
                    x = TERMS[t]
                    if x[0] != 'ld' or x[1] != 'lw': raise Stop('computed jump at %x' % pc)
                    p, k0 = lin_parts(x[2]); return ('sw', T('idx', tuple(sorted(p.items()))), k0, pc), R, log, calls, mem
                return ('ret', t, None, None), R, log, calls, mem
            if op == 2: seen.add(pc); self.ex(i + 1, R, log, mem); pc = (w & 0x3ffffff) << 2 | pc & 0xf0000000; continue
            if op == 3 or (op == 0 and fn == 9):
                if i * 4 in self.loose: raise Stop('call to an unknown name at %x' % pc)
                t = C((w & 0x3ffffff) << 2 | pc & 0xf0000000) if op == 3 else g(rsx)
                self.ex(i + 1, R, log, mem); k = len(calls)
                calls.append((t, {r: R[r] for r in list(range(4, 12)) + ['f%d' % q for q in range(12, 20)]}, self.canon(log), R['V'], mem, pc))
                for r in list(range(1, 16)) + [24, 25, 31, 'hi', 'lo', 'hi1', 'lo1', 'acc', 'fcc', 'V'] + ['f%d' % q for q in range(20)]:
                    R[r] = T('ret', k, r)
                mem = T('mem', k); log.clear(); pc += 8; continue
            self.ex(i, R, log, mem); pc += 4

    def pure(self, i):
        w = self.w[i]; op, fn = w >> 26, w & 63
        return i * 4 not in self.loose and (op in (8, 9, 10, 11, 12, 13, 14, 15, 24, 25) or op == 0 and (fn < 8 or fn in (0xa, 0xb) or 0x14 <= fn < 0x18 or 0x20 <= fn < 0x30 or fn >= 0x38))

    def ex(self, i, R, log, mem):
        w = self.w[i]
        if w == 0: return
        if i * 4 in self.loose: raise Stop('unresolved name at word %d' % i)
        op = w >> 26; a = w >> 21 & 31; b = w >> 16 & 31; c = w >> 11 & 31; sa = w >> 6 & 31; fn = w & 63
        g = lambda r: R[r] if r else ZERO; imm = s16(w)
        def put(r, v):
            if r != 0: R[r] = v
        if op == 0:
            if fn in (0, 2, 3): return put(c, shift({0: 'sll', 2: 'srl', 3: 'sra'}[fn], g(b), sa))
            if fn in (0x38, 0x3a, 0x3b, 0x3c, 0x3e, 0x3f): return put(c, shift({0: 'dsll', 2: 'dsrl', 3: 'dsra'}[fn & 3], g(b), sa + (32 if fn & 4 else 0)))
            if fn in (4, 6, 7, 0x14, 0x16, 0x17): return put(c, T('shv', fn, g(b), g(a)))
            if fn in (0xa, 0xb): return put(c, select(g(b), g(c), g(a)) if fn == 0xa else select(g(b), g(a), g(c)))
            if fn in (0x20, 0x21): return put(c, add32(g(a), g(b)))
            if fn in (0x22, 0x23): return put(c, add32(g(a), g(b), -1))
            if fn == 0x24: return put(c, and_(g(a), g(b)))
            if fn == 0x25: return put(c, or_(g(a), g(b)))
            if fn == 0x26: return put(c, ZERO if g(a) == g(b) else srt('xor', g(a), g(b)))
            if fn == 0x27: return put(c, srt('nor', g(a), g(b)))
            if fn in (0x2a, 0x2b): return put(c, less('slt' if fn == 0x2a else 'sltu', g(a), g(b)))
            if fn in (0x2c, 0x2d, 0x2e, 0x2f):
                if fn < 0x2e and ZERO in (g(a), g(b)): return put(c, g(b) if g(a) == ZERO else g(a))
                return put(c, srt('dadd', g(a), g(b)) if fn < 0x2e else T('dsub', g(a), g(b)))
            if fn in (0x18, 0x19):
                p = srt('mult%d' % (fn & 1), g(a), g(b)); lo, hi = T('w', 'lo', p), T('w', 'hi', p); R['hi'], R['lo'] = hi, lo; return put(c, lo)
            if fn in (0x1a, 0x1b): p = T('div%d' % (fn & 1), g(a), g(b)); R['lo'], R['hi'] = T('w', 'lo', p), T('w', 'hi', p); return
            if fn == 0x10: return put(c, R['hi'])
            if fn == 0x12: return put(c, R['lo'])
            if fn == 0x11: R['hi'] = g(a); return
            if fn == 0x13: R['lo'] = g(a); return
            if fn in (0xc, 0xd, 0xf): log.append(('op', w)); return
        elif op in (8, 9): return put(b, add32(g(a), C(imm)))
        elif op in (10, 11): return put(b, less('slt' if op == 10 else 'sltu', g(a), C(imm)))
        elif op == 12: return put(b, and_(g(a), C(w & 0xffff)))
        elif op == 13: return put(b, or_(g(a), C(w & 0xffff)))
        elif op == 14: return put(b, srt('xor', g(a), C(w & 0xffff)))
        elif op == 15: return put(b, C(s32((w & 0xffff) << 16)))
        elif op in (24, 25): return put(b, C(imm) if g(a) == ZERO else g(a) if imm == 0 else srt('dadd', g(a), C(imm)))
        elif a == 29 and op in (0x31, 0x37, 0x1e) and self.saves.get('f%d' % b if op == 0x31 else b) == imm:
            k = 'f%d' % b if op == 0x31 else b; R[k] = R['save %s' % k]; return
        elif a == 29 and op in (0x39, 0x3f, 0x1f) and self.saves.get('f%d' % b if op == 0x39 else b) == imm:
            k = 'f%d' % b if op == 0x39 else b; R['save %s' % k] = R[k]; return
        elif op in LOADS:
            v = self.load(LOADS[op], add32(g(a), C(imm)), log, mem)
            if op == 0x31: R['f%d' % b] = v; return
            if op == 0x36: R['V'] = T('vl', b, v, R['V']); return
            return put(b, v)
        elif op in STORES:
            v = R['f%d' % b] if op == 0x39 else T('vs', b, R['V']) if op == 0x3e else g(b); k = STORES[op]
            if k in ('sb', 'sh'):   # only the low bits count
                n = 8 * SIZE[k]; x = TERMS[v]
                while x[0] in ('sext', 'zext') and x[1] >= n or x[0] == 'and' and any(isc(o) and cv(o) & ((1 << n) - 1) == (1 << n) - 1 for o in x[1:]):
                    v = x[2] if x[0] != 'and' else [o for o in x[1:] if not isc(o)][0]; x = TERMS[v]
            elif k == 'sw': v = add32(v, ZERO)
            log.append(('st', add32(g(a), C(imm)), SIZE[k], v)); return
        elif op in UNAL:
            ad = add32(g(a), C(imm)); deps = [e for e in log if not self.apart(e, ('ld', add32(ad, C(-7)), 15))]
            return put(b, T(UNAL[op], g(b), ad, self.canon(deps), mem))
        elif op in UNAS:
            log.append(('st', add32(add32(g(a), C(imm)), C(-7)), 15, T(UNAS[op], g(b)))); return
        elif op == 17:
            F = lambda r: R['f%d' % r]
            if a == 0: return put(b, add32(F(c), ZERO))
            if a == 4: R['f%d' % c] = add32(g(b), ZERO); return
            if a in (2, 6): log.append(('op', w, g(b))); put(b, T('cfc1', w & 0xffff)) if a == 2 else None; return
            if a in (16, 20):
                if fn >= 0x30: R['fcc'] = ZERO if fn == 0x30 else T('fcc', fn, F(c), F(b)); return
                if a == 16 and fn == 6: R['f%d' % sa] = F(c); return
                if a == 16 and fn in (0x18, 0x19, 0x1a, 0x1e, 0x1f): R['acc'] = T('fa', fn, F(c), F(b), R['acc'] if fn >= 0x1e else ZERO); return
                if a == 16 and fn in (0x1c, 0x1d): R['f%d' % sa] = T('fm', fn, F(c), F(b), R['acc']); return
                one = (a == 16 and fn in (5, 7, 0x24)) or a == 20
                if a == 16 and fn == 4: R['f%d' % sa] = T('sqrt', F(b)); return
                if one: R['f%d' % sa] = T('f1', a, fn, F(c)); return
                if fn in (0, 1, 2, 3, 0x16, 0x28, 0x29):
                    R['f%d' % sa] = srt('fadd', F(c), F(b)) if fn == 0 else T('f2', fn, F(c), F(b)); return
        elif op == 18:
            if a in (1, 2): return put(b, T('vm', w & ~(31 << 16), R['V']))
            R['V'] = T('v', w & ~(31 << 16) if a in (5, 6) else w, R['V'], g(b) if a in (5, 6) else ZERO); return
        elif op == 28:
            sub = sa
            if fn in (0x18, 0x19): p = srt('mult%d' % (fn & 1), g(a), g(b)); R['lo1'], R['hi1'] = T('w', 'lo', p), T('w', 'hi', p); return put(c, R['lo1'])
            if fn in (0x1a, 0x1b): p = T('div%d' % (fn & 1), g(a), g(b)); R['lo1'], R['hi1'] = T('w', 'lo', p), T('w', 'hi', p); return
            if fn == 0x10: return put(c, R['hi1'])
            if fn == 0x12: return put(c, R['lo1'])
            if fn in (0, 1, 0x20, 0x21):
                h, l = ('hi', 'lo') if fn < 2 else ('hi1', 'lo1'); p = T('madd', fn & 1, *sorted((g(a), g(b))), R[h], R[l])
                R[l], R[h] = T('w', 'lo', p), T('w', 'hi', p); return put(c, R[l])
            if fn == 0x29 and sub == 0x12 and 0 in (a, b): return put(c, g(a) if b == 0 else g(b))
            pure = fn == 8 or (fn == 0x28 and sub != 0x1b) or (fn == 9 and sub in (2, 3, 0xa, 0xe, 0x12, 0x13, 0x1a, 0x1b, 0x1e, 0x1f)) \
                or (fn == 0x29 and sub in (3, 0xa, 0xe, 0x12, 0x13, 0x1a, 0x1b, 0x1e)) or fn in (4, 0x34, 0x36, 0x37, 0x3c, 0x3e, 0x3f)
            if pure: return put(c, T('mmi', fn, sub, g(a), g(b)))
        elif op == 0x33: return                     # prefetch: a hint without an effect
        elif op == 16 or op == 0x2f:
            log.append(('op', w & ~(31 << 16) if op == 16 and a == 0 else w, g(a) if op != 16 else ZERO, g(b) if op == 16 and a != 0 else ZERO))
            if op == 16 and a == 0: put(b, T('mfc0', w & 0xffff, len(log), self.canon(log), mem))
            return
        raise Stop('instruction %08x at word %d' % (w, i))

LOCS = list(range(1, 32)) + ['f%d' % i for i in range(32)] + ['hi', 'lo', 'hi1', 'lo1', 'acc', 'fcc', 'V', 'sp0'] \
    + ['save %s' % r for r in [16, 17, 18, 19, 20, 21, 22, 23, 30, 31] + ['f%d' % i for i in range(20, 32)]]

def seeds(state, key):
    """starting registers of both sides: equal ones share a symbol, facts carry over"""
    pairs, fact, mems = state; root = {}
    def find(x):
        while root.setdefault(x, x) != x: x = root[x]
        return x
    for p, q in pairs: root[find(('a', p))] = find(('b', q))
    A, B = {}, {}
    sym = {}
    late = []
    for side, D in (('a', A), ('b', B)):
        for l in LOCS:
            f = fact.get((side, l)); r = find((side, l))
            if f and f[0] == f[1]: D[l] = C(f[0]); continue
            if (side, l) in mems and mems[side, l][0] != 'rel': op, ad = mems[side, l]; D[l] = T('ld', op, C(ad), (), T('mem', 'start')); continue
            t = T('in', repr(r)); D[l] = t
            if (side, l) in mems: late.append((D, l, mems[side, l][1]))
            sym.setdefault(t, []).append(f)
    done = {(id(D), l) for D, l, _ in late}
    for D, l, rels in late:                        # a multiple of another register, on either side
        for s2, l2, shape in sorted(rels, key=repr):
            if s2 == '': D[l] = build(shape, None); break
            E = A if s2 == 'a' else B
            if (id(E), l2) not in done and TERMS[E[l2]][0] == 'in': D[l] = build(shape, E[l2]); break
    for t, fs in sym.items():
        fs = [f for f in fs if f]; FACT.pop(t, None)
        if fs: FACT[t] = max(f[0] for f in fs), min(f[1] for f in fs)
    for D in (A, B): FACT[D['sp0']] = (0, M32 >> 1)       # a stack address
    return A, B

def private_tables(obj, addr, code, loose, retail=()):
    """jump tables that match.py could not place get an address of their own: (code, loose, {address: targets})"""
    d = open(obj, 'rb').read(); u = struct.unpack_from
    shoff, shnum = u('<I', d, 0x20)[0], u('<H', d, 0x30)[0]
    sh = [u('<10I', d, shoff + i * 40) for i in range(shnum)]
    st = next(x for x in sh if x[1] == 2); so = sh[st[6]][4]; syms = []
    for o in range(st[4], st[4] + st[5], 16):
        nm, val, sz, info, _, shn = u('<IIIBBH', d, o); syms.append((d[so + nm:d.index(b'\0', so + nm)].decode(), val, sz, shn))
    rel = {x[7]: x for x in sh if x[1] == 9}; code = bytearray(code); loose = set(loose); tabs = {}
    me = next((x for x in syms if x[0].startswith('f_%08x' % addr) and x[2]), None)
    if me is None or me[3] not in rel: return bytes(code), loose, tabs
    rows = lambda x: [(lambda o, i: (o, i & 255, syms[i >> 8]))(*u('<II', d, o)) for o in range(x[4], x[4] + x[5], 8)]
    place = {}
    for off, typ, sy in rows(rel[me[3]]):
        off -= me[1]
        if off not in loose or typ not in (5, 6) or not sy[0].startswith('@') or not sy[2]: continue
        if sy[3] not in rel:                       # constant data: the retail address with the same bytes
            if sy[0] not in place:
                sec = sh[sy[3]]; mine = d[sec[4] + sy[1]:sec[4] + sy[1] + sy[2]]; hit = []
                if sec[1] == 8: continue
                for i, x in enumerate(retail):
                    if x >> 26 != 15: continue
                    for y in retail[i + 1:i + 14]:
                        if y >> 21 & 31 == x >> 16 & 31 and y >> 26 in (9, 0x23, 0x31, 0x37, 0x1e, 0x36, 0x21, 0x24):
                            q = ((x & 0xffff) << 16) + s16(y)
                            try:
                                if rs.read(q, sy[2]) == mine and q not in hit: hit.append(q)
                            except Exception: pass
                if len(hit) != 1: continue
                place[sy[0]] = hit[0]
            at = place[sy[0]]; w = u('<I', code, off)[0]
            if w & 0xffff: continue
            struct.pack_into('<I', code, off, w | (((at + 0x8000) >> 16 & 0xffff) if typ == 5 else at & 0xffff)); loose.discard(off); continue
        if sy[0] not in place:
            e = {}
            for o, t, tg in rows(rel[sy[3]]):
                if sy[1] <= o < sy[1] + sy[2] and t == 2 and tg[0] == me[0]: e[o - sy[1]] = (addr + u('<I', d, sh[sy[3]][4] + o)[0]) & 0xffffffff
            if len(e) * 4 != sy[2]: continue
            place[sy[0]] = 0x70000000 + 0x4000 * len(place); tabs[place[sy[0]]] = [e[4 * i] for i in range(len(e))]
        at = place[sy[0]]; w = u('<I', code, off)[0]
        if w & 0xffff: continue
        struct.pack_into('<I', code, off, w | (at >> 16 if typ == 5 else at & 0xffff)); loose.discard(off)
    return bytes(code), loose, tabs

def prove(base, wa, la, wb, tabs={}):
    start = ({(l, l) for l in LOCS} | {(29, 'sp0'), ('sp0', 29)}, {}, {}); st = {(base, base): start}; work = [(base, base)]; soft = set(); n = 0
    def push(k, S):
        o = st.get(k)
        if o:
            f = {x: (min(o[1][x][0], S[1][x][0]), max(o[1][x][1], S[1][x][1])) for x in o[1] if x in S[1]}
            f = {x: v if v == o[1][x] else widen(v) for x, v in f.items()}; f = {x: v for x, v in f.items() if v}
            S = (o[0] & S[0], f, meet(o[2], S[2]))
            if S == o: return
        st[k] = S
        if k not in work: work.append(k)
    def meet(p, q):
        r = {}
        for x, v in p.items():
            w = q.get(x)
            if w == v: r[x] = v
            elif w and v[0] == w[0] == 'rel' and v[1] & w[1]: r[x] = ('rel', v[1] & w[1])
        return r
    def widen(v):
        for lo, hi in ((0, 1), (0, 255), (0, 65535), (-32768, 32767), (-1 << 31, M32 >> 1)):
            if lo <= v[0] and v[1] <= hi: return lo, hi
        return None
    while work:
        k = work.pop(); n += 1
        if n > 6000: raise Stop('too many steps')
        IDS.clear(); TERMS.clear(); FACT.clear(); T('c', 0)
        A, B = seeds(st[k], k); m0 = T('mem', 'start')
        x = Side(base, wa, la, A['sp0']); y = Side(base, wb, set(), B['sp0'])
        ea, A, loga, ca, ma = x.run(k[0], A, m0); eb, B, logb, cb, mb = y.run(k[1], B, m0)
        at = 'between %x and %s' % (k[1], '%x' % eb[2] if eb[2] else 'the end')
        for j, (p, q) in enumerate(zip(ca, cb)):
            if p[0] != q[0]: raise Stop('call %x: other target' % q[5])
            if p[2] != q[2]: raise Stop('call %x: other memory writes' % q[5])
            if p[3] != q[3] and TERMS[p[0]][0] != 'c': soft.add('%x vector state' % q[5])
            need = livein(cv(p[0])) if isc(p[0]) else None
            for r in p[1]:
                nm = GPR[r] if isinstance(r, int) else r
                if p[1][r] != q[1][r]:
                    if need is None: soft.add('%x %s' % (q[5], nm))
                    elif nm in need: soft.add('%x %s' % (q[5], nm))
        if len(ca) != len(cb): raise Stop('other number of calls ' + at)
        if x.canon(loga) != y.canon(logb):
            if os.environ.get('SHOW'):
                a, b = x.canon(loga), y.canon(logb)
                for z in a:
                    if z not in b: print('  draft ', *((z[2], pretty(z[1]), '=', pretty(z[3])) if z[0] == 'st' else z))
                for z in b:
                    if z not in a: print('  retail', *((z[2], pretty(z[1]), '=', pretty(z[3])) if z[0] == 'st' else z))
            raise Stop('other memory writes ' + at)
        if ea[0] != eb[0]: raise Stop('other flow ' + at)
        ida = {}
        for l in LOCS: ida.setdefault(A[l], []).append(l)
        pairs = {(p, q) for q in LOCS for p in ida.get(B[q], [])}
        fact = {}
        for s, D in (('a', A), ('b', B)):
            for l in LOCS:
                r = rng(D[l])
                if r: fact[s, l] = r
        mems = {}                                  # registers that still hold what a fixed address contains
        for sd, D, z, lg, me in (('a', A, x, loga, ma), ('b', B, y, logb, mb)):
            for l in LOCS:
                v = TERMS[D[l]]
                if v[0] == 'ld' and isc(v[2]) and not v[3] and D[l] == z.load(v[1], v[2], lg, me): mems[sd, l] = (v[1], cv(v[2]))
        home = {}
        for sd, D in (('a', A), ('b', B)):
            for l in LOCS: home.setdefault(D[l], []).append((sd, l))
        for sd, D, z, lg, me in (('a', A, x, loga, ma), ('b', B, y, logb, mb)):
            alive = lambda t: z.load(TERMS[t][1], TERMS[t][2], lg, me) == t
            for l in LOCS:
                if (sd, l) in mems or TERMS[D[l]][0] in ('c', 'in'): continue
                r = formula(D[l], home, alive)
                if r and r[1] is None: mems[sd, l] = ('rel', frozenset([('', '', r[0])]))
                if r and r[1] is not None and r[1] != D[l]: mems[sd, l] = ('rel', frozenset((a, b, r[0]) for a, b in home[r[1]]))
        S = (pairs, fact, mems)
        if ea[0] == 'ret':
            for r in [16, 17, 18, 19, 20, 21, 22, 23, 28, 29, 30] + ['f%d' % i for i in range(20, 32)]:
                if (r, r) not in pairs: raise Stop('saved register %s differs at return' % (GPR[r] if isinstance(r, int) else r))
            if ea[1] != eb[1]: raise Stop('return address differs')
            for r in (2, 'f0', 'V'):
                if (r, r) not in pairs: soft.add('return %s' % (GPR[r] if isinstance(r, int) else r))
        elif ea[0] == 'at': push((ea[1], eb[1]), S)
        elif ea[0] == 'sw':
            if ea[1] != eb[1]: raise Stop('other switch value ' + at)
            hi = base & 0xf0000000; end = base + 4 * len(wb); tb = []
            while True:   # retail: every entry that points into the function (possibly more than the switch uses)
                try: v = struct.unpack('<I', rs.read(hi | eb[2] + 4 * len(tb), 4))[0] | hi
                except Exception: break
                if not base <= v < end or v & 3: break
                tb.append(v)
            ta = tabs.get(ea[2])
            if ta is None:
                if ea[2] != eb[2]: raise Stop('other jump table ' + at)
                ta = tb                            # match.py has compared the contents
            if not ta or len(ta) > len(tb): raise Stop('jump table of %d against %d entries ' % (len(ta), len(tb)) + at)
            for v, u in zip(ta, tb): push((v, u), S)
        else:
            if ea[1] != eb[1]: raise Stop('other condition ' + at + ': %s | %s' % (pretty(ea[1]), pretty(eb[1])))
            push((ea[2], eb[2]), S); push((ea[3], eb[3]), S)
    return n, soft

def check(path):
    obj, err = match.compile_source(path)
    if obj is None: return 'does not compile'
    out = []
    for name, addr, status, code, ref in match.check(obj):
        loose = next(l for n2, a2, c2, l in match.object_functions(obj) if a2 == addr)
        ref = rs.read(addr, max(f['size'] for f in rs.functions() if f['addr'] == addr))
        U = lambda d: struct.unpack('<%dI' % (len(d) // 4), d[:len(d) // 4 * 4])
        try:
            code, loose, tabs = private_tables(obj, addr, code, loose, U(ref))
            n, soft = prove(addr, U(code), loose, U(ref), tabs)
            out.append('SAME (%d steps)' % n if not soft else 'CHECK, same but may differ: ' + ', '.join(sorted(soft)[:14]))
        except Stop as e: out.append('NOT PROVEN: %s' % e)
    return '; '.join(out)

if __name__ == '__main__':
    sys.setrecursionlimit(10000)
    for p in sys.argv[1:]: print(os.path.basename(p), '->', check(p), flush=True)
