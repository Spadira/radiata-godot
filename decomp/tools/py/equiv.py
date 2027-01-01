"""Prove that a draft with the same instructions but other registers behaves like retail.

usage: python tools/py/equiv.py draft.cpp [...]

Both listings must have the same length. The two are walked together over the control flow
graph, keeping the set of register pairs (draft, retail) that hold the same value. Every
source operand must be such a pair; opcodes, immediates and branch targets must be equal.
Memory needs no tracking: equal stores happen in the same order at equal addresses.
"SAME" is a proof under those rules; anything else prints the first problem.
"""
import re, subprocess, sys

GPR = ['zero','at','v0','v1','a0','a1','a2','a3','t0','t1','t2','t3','t4','t5','t6','t7',
       's0','s1','s2','s3','s4','s5','s6','s7','t8','t9','k0','k1','gp','sp','fp','ra']
FPR = ['f%d' % i for i in range(32)]
REGS = set(GPR) | set(FPR)
NODEST = {'sb','sh','sw','sd','sq','swc1','swl','swr','sdl','sdr','sqc2','mtc1','ctc1','mthi','mtlo','mthi1','mtlo1',
          'jr','j','jal','jalr','b','nop','sync','break','syscall','cache','pref','qmtc2','ctc2','lqc2','bbit032','bbit132','ei','di'}
COMM = {'addu','daddu','and','or','xor','nor','add.s','mul.s','mult','multu','mult1','multu1','add','dadd'}
HL = {'mult','multu','div','divu','madd','maddu'}
HL1 = {'mult1','multu1','div1','divu1','madd1','maddu1'}
ACC = {'adda.s','mula.s','suba.s','madda.s','msuba.s'}
CLOB = ['at','v0','v1','a0','a1','a2','a3','t0','t1','t2','t3','t4','t5','t6','t7','t8','t9'] + FPR[:20]


def parse(t):
    t = t.strip()
    m, _, r = t.partition(' ')
    ops = [o.strip() for o in r.split(',')] if r.strip() else []
    return m, ops


def regs(op):
    return [r for r in re.findall(r'\$(\w+)', op) if r in REGS]


def shape(op):
    return re.sub(r'\$(\w+)', lambda m: '$' if m.group(1) in REGS else m.group(0), op)


def branch(m):
    return (m[0] == 'b' and not m.startswith(('bbit', 'break'))) or m in ('j',)


def load(path):
    out = subprocess.run([sys.executable, 'tools/py/match.py', '-v', path], capture_output=True, text=True).stdout
    a, b = [], []
    for l in out.split('\n'):
        if '|' not in l or not l.startswith('   '):
            continue
        x, y = l[5:].split('|', 1)
        a.append(parse(x)); b.append(parse(y))
    return out, a, b


def effects(m, ops):
    """(sources, dests, implicit sources, implicit dests); sources and dests are operand registers in order"""
    s, d, si, di = [], [], [], []
    if m in NODEST or branch(m) or m in ACC or m.startswith('c.') or (m[0] == 'v'):
        for o in ops: s += regs(o)
    else:
        d = regs(ops[0]) if ops else []
        for o in ops[1:]: s += regs(o)
        if m in HL | HL1 and len(ops) == 2: s = d + s; d = []
        if m in ('movz', 'movn', 'pinsw', 'lwl', 'lwr', 'ldl', 'ldr'): s = s + d
    if m == 'mtc1': s = regs(ops[0]); d = regs(ops[1])
    if m in HL | HL1: di = ['hi1', 'lo1'] if m in HL1 else ['hi', 'lo']
    if m.startswith('madd') and m in HL | HL1: si = list(di)
    if m in ('mfhi', 'mflo', 'mfhi1', 'mflo1'): si = [m[2:]]
    if m in ('mthi', 'mtlo', 'mthi1', 'mtlo1'): di = [m[2:]]
    if m in ACC: di = ['acc']
    if m in ('madd.s', 'msub.s', 'madda.s', 'msuba.s'): si = si + ['acc']
    if m.startswith('c.'): di = ['fcc']
    if m.startswith('bc1'): si = ['fcc']
    return s, d, si, di


def livein(addr, depth=0, seen=None, me=None):
    """registers of the argument set that the retail function at addr may read before writing them"""
    sys.path.insert(0, 'tools/py'); import rs, struct
    args = [4, 5, 6, 7, 8, 9, 10, 11]; ALL = {GPR[r] for r in args} | {'f%d' % r for r in range(12, 20)}
    seen = {} if seen is None else seen
    if addr & 0xfffffff == (me or 0) & 0xfffffff and me: return seen['self', me]
    if addr in seen: return seen[addr]
    seen[addr] = ALL  # reached again through other functions: assume it reads everything
    f = next((f for f in rs.functions() if f['addr'] == addr), None)
    if f is None and addr >> 28 == 2:  # the second overlay calls shared code through the same low address
        return livein(addr & 0xfffffff, depth, seen, me)
    if f is None or depth > 6: return ALL
    w = struct.unpack('<%dI' % (f['size'] // 4), rs.read(addr, f['size'] // 4 * 4)); n = len(w)

    def rw(x):
        op, a, b, c, fn = x >> 26, x >> 21 & 31, x >> 16 & 31, x >> 11 & 31, x & 63
        G = lambda *l: {GPR[r] for r in l}
        if x == 0: return set(), set()
        if op == 0:
            if fn in (0, 2, 3, 0x38, 0x3a, 0x3b, 0x3c, 0x3e, 0x3f): return G(b), G(c)
            if fn in (0xa, 0xb): return G(a, b, c), set()
            if fn in (0xc, 0xd): return set(ALL), set()  # the kernel reads the arguments
            return G(a, b), G(c) if fn not in (8,) else set()
        if op in (2, 3): return set(), set()
        if op in (1, 4, 5, 6, 7, 20, 21, 22, 23): return G(a, b) if op != 1 else G(a), set()
        if 8 <= op <= 15 or op in (24, 25): return G(a) if op != 15 else set(), G(b)
        if op in (0x31,): return G(a), {'f%d' % b}
        if op in (0x39,): return G(a) | {'f%d' % b}, set()
        if op in (0x20, 0x21, 0x23, 0x24, 0x25, 0x27, 0x37, 0x1e): return G(a), G(b)
        if op in (0x28, 0x29, 0x2b, 0x3f, 0x1f, 0x22, 0x26, 0x1a, 0x1b, 0x2a, 0x2e, 0x2c, 0x2d): return G(a, b), set()
        if op == 0x11:
            if a == 0: return {'f%d' % c}, G(b)
            if a == 4: return G(b), {'f%d' % c}
            if a in (16, 20): return {'f%d' % c, 'f%d' % b}, ({'f%d' % (x >> 6 & 31)} if fn < 0x30 else set())
            return G(b), set()
        return G(a, b, c), set()  # vector and multimedia: everything named is a read
    live = [set() for _ in range(n + 1)]
    seen['self', addr] = set()  # direct recursion: least fixed point
    while True:
        ch = False
        for i in range(n - 1, -1, -1):
            x = w[i]; op = x >> 26; r, d = rw(x); nxt = []
            pi = w[i - 1] if i else 0; po = pi >> 26
            isb = lambda y: y >> 26 in (1, 4, 5, 6, 7, 20, 21, 22, 23) or (y >> 26 == 17 and (y >> 21 & 31) == 8)
            if i and isb(pi):
                t = i + ((pi & 0xffff) ^ 0x8000) - 0x8000
                nxt = [i + 1] + ([t] if 0 <= t < n else [])
                if (pi >> 16) == 0x1000: nxt = nxt[1:]
                o = set().union(*[live[k] for k in nxt]) if nxt and all(k <= n for k in nxt) else set()
                if not (0 <= t < n): o = set(ALL)
            elif i and po == 0 and pi & 63 == 8: o = set() if (pi >> 21 & 31) == 31 else set(ALL)
            elif i and po == 0 and pi & 63 == 9: o = set(ALL)
            elif i and po in (2, 3): o = set(livein((pi & 0x3ffffff) << 2, depth + 1, seen, addr)) if po == 3 else set(ALL)
            else: o = live[i + 1]
            v = (r | (o - d)) & ALL
            if v != live[i]: live[i] = v; ch = True
        if live[0] != seen['self', addr]: seen['self', addr] = set(live[0]); ch = True
        if not ch: break
    seen[addr] = live[0]
    return live[0]


def check(path):
    """every function in the file on its own"""
    out, _, _ = load(path); parts = re.split(r'(?m)^(?=\w+ +f_[0-9a-f]{8})', out); r = []
    for t in parts:
        if not re.match(r'\w+ +f_[0-9a-f]{8}', t): continue
        a, b = [], []
        for l in t.split('\n'):
            if '|' in l and l.startswith('   '):
                x, y = l[5:].split('|', 1); a.append(parse(x)); b.append(parse(y))
        r.append(check1((t, a, b)))
    return '; '.join(r) or 'no listing'


def check1(listing):
    out, a, b = listing
    if not a: return 'no listing'
    if any(not x[0] or not y[0] for x, y in zip(a, b)): return 'different length'
    m = re.search(r'f_([0-9a-f]{8})', out)
    base = int(m.group(1), 16); n = len(a)
    for i in range(n):
        if a[i][0] != b[i][0] or [shape(o) for o in a[i][1]] != [shape(o) for o in b[i][1]]:
            return 'other instruction at %d: %s %s | %s %s' % (i, a[i][0], a[i][1], b[i][0], b[i][1])
    start = {(r, r) for r in REGS | {'hi', 'lo', 'hi1', 'lo1', 'acc', 'fcc'}}
    st = {0: start}; work = [0]; calls = set()

    def step(i, P):
        """returns (error, pairs after)"""
        m, oa = a[i]; ob = b[i][1]
        sa, da, si, di = effects(m, oa); sb, db, _, _ = effects(m, ob)
        ok = lambda x, y: (x, y) in P or (x == y == 'zero')
        good = all(ok(x, y) for x, y in zip(sa, sb))
        if not good and m in COMM and len(sa) == 2: good = ok(sa[0], sb[1]) and ok(sa[1], sb[0])
        if not good or any((x, x) not in P for x in si):
            return '%d: %s %s | %s' % (i, m, ', '.join(oa), ', '.join(ob)), P
        Q = set(P)
        if m in ('jal', 'jalr'): return None, Q
        copy = m == 'move'
        srcp = None
        if copy: srcp = (sa[0] if sa else 'zero', sb[0] if sb else 'zero')
        for x, y in zip(da, db):
            if copy:
                eqb = {q for p, q in P if p == srcp[0]} | {srcp[1]}; eqa = {p for p, q in P if q == srcp[1]} | {srcp[0]}
            Q = {(p, q) for p, q in Q if p != x and q != y}
            if copy:
                Q |= {(x, q) for q in eqb if q != y} | {(p, y) for p in eqa if p != x}
            if x != 'zero' and y != 'zero': Q.add((x, y))
        for r in di: Q = {(p, q) for p, q in Q if p != r and q != r} | {(r, r)}
        return None, Q

    def push(t, P):
        if t < 0 or t >= n: return 'leaves at %d' % t
        old = st.get(t); new = set(P) if old is None else old & P
        if new != old: st[t] = new; work.append(t)

    while work:
        i = work.pop(); P = st[i]; m, oa = a[i]
        isb = branch(m) or m in ('jal', 'jalr', 'jr')
        e, Q = step(i, P)
        if e: return 'value differs at ' + e
        if not isb:
            if i + 1 < n: push(i + 1, Q)
            else: return 'runs off the end'
            continue
        e2, D = step(i + 1, Q)
        likely = branch(m) and m.endswith('l') and m not in ('bal',)
        if e2: return 'value differs in slot ' + e2
        if m in ('jal', 'jalr'):
            for r in ['a0', 'a1', 'a2', 'a3', 't0', 't1', 't2', 't3'] + FPR[12:20]:
                if (r, r) not in D and (m == 'jalr' or r in livein(int(oa[-1], 16))): calls.add((i, r))
            R = {(p, q) for p, q in D if p not in CLOB and q not in CLOB and p not in ('hi','lo','hi1','lo1','acc','fcc')}
            # the same callee with the same inputs leaves the same values in every register it uses
            R |= {(r, r) for r in CLOB}
            push(i + 2, R)
        elif m == 'jr':
            if oa != ['$ra']: return 'jump table at %d' % i
            for r in ('v0', 'f0', 'sp') + tuple('s%d' % k for k in range(8)) + ('fp',) + tuple(FPR[20:]):
                if (r, r) not in D: calls.add((i, 'return ' + r))
        else:
            t = (int(oa[-1], 16) - base) // 4
            push(t, D)
            if m not in ('b', 'j'): push(i + 2, Q if likely else D)
    diff = sum(a[i] != b[i] for i in range(n))
    warn = sorted(calls)
    s = 'SAME (%d instructions, %d with other registers)' % (n, diff)
    if warn: s = 'CHECK: same, but these may differ at a call or return: ' + ', '.join('%d %s' % w for w in warn[:12])
    return s


if __name__ == '__main__':
    for p in sys.argv[1:]: print(p, '->', check(p))
