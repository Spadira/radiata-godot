"""Draft C for simple functions and keep the drafts the compiler reproduces exactly.

    python tools/py/autogen.py [--max-bytes N]     regenerate src/auto/ from scratch
    python tools/py/autogen.py --why 0xADDR        show one function's drafts against retail

Each function is symbolically executed into C: loads, stores, integer arithmetic and
comparisons, direct and virtual calls, saved-register frames, and forward `if` blocks. The
draft is compiled with MWCC and written to src/auto/<region>.c[pp] only if match.py calls
it EXACT. Nothing is guessed into the tree: a draft that does not match is dropped.

Functions already defined by a source outside src/auto are left alone.
"""
import concurrent.futures
import glob, os, re, struct, sys

sys.path.insert(0, os.path.dirname(__file__))
import rs, match, vu0, asmbody, r59dis

HEADER = '/* Machine-drafted by tools/py/autogen.py; every function here is byte-exact.\n' \
         ' * Names and types are placeholders. Move a function out of src/auto when you give\n' \
         ' * it real ones: this file is rewritten on every run. */\n' \
         '#include "auto.h"\n#pragma tailcall off\n\n'
LOAD = {0x23: 'int', 0x21: 'short', 0x25: 'unsigned short', 0x20: 'signed char',
        0x24: 'unsigned char', 0x31: 'float', 0x37: 'long', 0x27: 'unsigned int',
        0x1e: '__int128'}
STORE = {0x2b: 'int', 0x29: 'short', 0x28: 'char', 0x39: 'float', 0x3f: 'long', 0x1f: '__int128'}
BINOP = {0x21: '+', 0x23: '-', 0x24: '&', 0x25: '|', 0x26: '^'}
WIDE = re.compile(r'\((?:unsigned )?long\)|\b1L <<')        # marks of a 64-bit expression
COMPARE = re.compile(r'[=!]=|(?<![<>])[<>](?![<>])|\?')
V0, A0, SP, RA, T9 = 2, 4, 29, 31, 25
GPR = ('zero at v0 v1 a0 a1 a2 a3 t0 t1 t2 t3 t4 t5 t6 t7 s0 s1 s2 s3 s4 s5 s6 s7 t8 t9 k0 k1 gp sp fp ra').split()
REGNAME = re.compile(r'(?:[tsvak]\d|at|gp|sp|fp|ra|zero)$')
SAVED = set(range(16, 24)) | {30}

class Skip(Exception):
    pass

def s16(v):
    v &= 0xffff
    return v - 0x10000 if v & 0x8000 else v

def num(v):
    return str(v) if -10 < v < 10 else ('-0x%x' % -v if v < 0 else '0x%x' % v)

def divisor(m, shift, add, unsigned):
    """The constant d for which the multiply-high sequence (m, shift, add) is x / d, or None.

    MWCC divides by a constant with the usual reciprocal multiply: the high word of x * m,
    plus x when m is negative as a signed word, shifted right, plus 1 for a negative x.
    """
    if unsigned:
        if not m or add:
            return None
        d = round(2.0 ** (32 + shift) / m)
        ok = d > 1 and all((x * m >> 32) >> shift == x // d for x in
                           (0, 1, d - 1, d, d + 1, 1000, 123456789, 0x7fffffff, 0x80000000, 0xfffffffe, 0xffffffff))
        return d if ok else None
    ms = m - (1 << 32) if m & 0x80000000 else m
    eff = ms + (1 << 32) if add else ms
    if eff <= 0:
        return None
    d = round(2.0 ** (32 + shift) / eff)
    def quo(x):
        q = (x * ms >> 32) + (x if add else 0)
        return (q >> shift) + (1 if x < 0 else 0)
    ok = d > 1 and all(quo(x) == (abs(x) // d) * (1 if x >= 0 else -1) for x in
                       (0, 1, -1, d - 1, d, d + 1, -d, -d - 1, 1 - d, 1000, -1000, 123456789, -123456789,
                        0x7fffffff, -0x80000000))
    return d if ok else None


def fnum(bits):
    f = struct.unpack('<f', struct.pack('<I', bits & 0xffffffff))[0]
    if f != f or f in (float('inf'), float('-inf')):
        raise Skip('float constant is not finite')
    s = repr(f)
    for digits in range(1, 10):
        t = '%.*g' % (digits, f)
        try:
            same = struct.pack('<f', float(t)) == struct.pack('<f', f)
        except OverflowError:
            same = False
        if same:
            s = t
            break
    if 'e' not in s and '.' not in s:
        s += '.0'
    return s + 'f'

def negated(c):
    """The condition c turned round, written the way a person would."""
    def whole(t):
        depth = 0
        for k, ch in enumerate(t):
            depth += ch == '('
            depth -= ch == ')'
            if depth == 0 and k < len(t) - 1:
                return False
        return t.startswith('(')
    for a, b in ((' == 0', ' != 0'), (' != 0', ' == 0')):
        if c.endswith(a) and (whole(c[:-len(a)]) or re.fullmatch(r'[\w>.-]+', c[:-len(a)])):
            inner = c[:-len(a)]
            if a == ' == 0' and whole(inner) and re.search(r' (?:[!=<>]=|[<>]) ', inner):
                return inner[1:-1] if whole(inner) else inner
            return inner + b
    return '!(%s)' % c


class Asm(str):
    """A statement of inline assembly; .clock is when its instruction ran."""


class Draft:
    def __init__(self, addr, code, eager=True):
        self.eager = eager
        self.vargs = False
        self.reuse = False
        self.hoist = False
        self.targs = False
        self.argtype = {}
        self.ustore = False
        self.member = False
        self.index = False
        self.argloop = False
        self.reread = False
        self.while_loops = False
        self.fret = False
        self.pin = False
        self.wrap = False
        self.loopvars = {}
        self.inloop = set()
        self.fcc = None
        self.inline_calls = False
        self.pending = {}
        self.slots = {}          # stack offset -> variable name, None until known
        self.outgoing = {}       # stack offset -> text of a call argument passed on the stack
        self.dead = False
        self.labels = False
        self.mul = True
        self.ptradd = False
        self.addr, self.w = addr, struct.unpack('<%dI' % (len(code) // 4), code)
        self.reg = {0: ('const', 0), SP: ('sp',)}
        for i in range(8):
            self.reg[A0 + i] = ('arg', i)
        self.freg = {12 + i: ('farg', i) for i in range(8)}
        self.fcalls = False      # pass and return floats in calls
        self.acc = None          # the float accumulator
        self.protos = {}         # typed second names for callees: name -> declaration
        self.floatrefs = set()   # calls whose result was read from $f0
        self.used, self.fused = set(), set()
        self.externs, self.callees = {}, set()
        self.cpp = False
        self.ncall = 0           # calls made so far
        self.moved = set()       # argument registers a move has written since the last call
        self.nname = 0           # variables named so far
        self.padd = False
        self.frame = next((0x10000 - (op & 0xffff) for op in self.w[:6] if op >> 16 == 0x27bd and op & 0x8000), 0)
        self.agg = False         # read stack locals as arrays (see agg_base)
        self.aggs = None
        self.filled_at = None
        self._asm_runs = None
        self.aggext, self.aggtyp = {}, {}
        self.temps = []
        self.ntemp = 0
        self.nvec = 0
        self.born = {}
        self.clock = 0
        self.fnptr = False
        self.hilo = None
        self.bits = False
        self.delay_done = False
        self.top = []
        self.body = self.top
        self.last_call = None
        self.ret = None

    # --- values -------------------------------------------------------------------
    def val(self, r):
        v = self.reg.get(r)
        if v is None:
            raise Skip('reads an unset register')
        if v[0] == 'asmout':
            raise Skip('C reads a register an assembly block wrote')
        if v[0] == 'shl32':                      # never paired: a plain 64-bit shift
            return self.expr('(long)%s << %d' % (self.c(v[2], True), 32 + (v[1] >> 6 & 31)))
        return v

    def c(self, v, atom=False):
        k = v[0]
        if k == 'arg':
            self.used.add(v[1])
            return 'a%d' % v[1]
        if k == 'farg':
            self.fused.add(v[1])
            return 'f%d' % v[1]
        if k == 'sp':
            self.slots.setdefault(0, None)       # the frame's first variable, by address
            return '&@0@'
        if k == 'const':
            return num(v[1]) if v[1] >= 0 or not atom else '(%s)' % num(v[1])
        if k == 'fconst':
            return fnum(v[1])
        if k == 'hi':                            # a `lui` nothing completed: a constant by itself
            return num(v[1]) if v[1] < 0x80000000 else '(int)%s' % num(v[1])
        if k == 'far':
            return '%s%s + %s%s' % ('(' if atom else '', self.c(v[1], True), num(v[2]), ')' if atom else '')
        if k == 'addr':
            self.externs.setdefault(v[1], 'char')
            return '(int)&D_%08x' % v[1]
        if k == 'expr':
            return '(%s)' % v[1] if atom and v[2] else v[1]
        if k == 'call':
            ref = v[1]
            if id(ref) in self.floatrefs:
                raise Skip('call result used as int and as float')
            if self.inline_calls and not ref[3]:
                if ref[2] is not None:
                    raise Skip('call result used twice')
                ref[2] = '#'
                text, ref[0][ref[1]] = ref[0][ref[1]], ''
                return text
            if ref[2] is None:
                if ref[3]:
                    # drafted as returning nothing, and now its result is wanted
                    _, obj, slot, at, args, fargs = ref[5]
                    ref[0][ref[1]] = '((VObjV%s*)%s)->v%02d(%s)' % ('' if at == 0 else 'At<%s>' % num(at), obj, slot,
                                                                 ', '.join(args))
                    ref[3] = False
                ref[2] = 'r%d' % ref[4]
                ref[0][ref[1]] = '%s = %s' % (ref[2], ref[0][ref[1]])
                self.temps.append(('int', ref[2]))
            return ref[2]
        if k == 'fcall':
            ref = v[1]
            if ref[2] is None:
                text = self.calltext(ref[5], 'float')
                self.floatrefs.add(id(ref))
                if self.inline_calls:
                    ref[2] = '#'
                    ref[0][ref[1]] = ''
                    return text
                ref[2] = 'r%d' % ref[4]
                ref[0][ref[1]] = '%s = %s' % (ref[2], text)
                self.temps.append(('float', ref[2]))
            elif ref[2] == '#':
                raise Skip('call result used twice')
            return ref[2]
        raise Skip('unusable value ' + k)

    def glob(self, addr, typ):
        first = self.externs.setdefault(addr, typ)
        return 'D_%08x' % addr if first == typ else '(*(%s*)&D_%08x)' % (typ, addr)

    def mem(self, base, off, typ):
        b = self.val(base)
        if b[0] in ('hi', 'addr'):
            return self.glob((b[1] + off) & 0xffffffff, typ)
        if b[0] == 'far':
            return 'FIELD(%s, %s, %s)' % (typ, self.c(b[1]), num(b[2] + off))
        if b[0] == 'sp' and off >= self.frame and (off - self.frame) % 8 == 0 and off - self.frame < 0x100 \
                and typ in ('int', 'unsigned int', 'long'):
            self.used.add(8 + (off - self.frame) // 8)       # the ninth argument on: passed on the stack
            return 'a%d' % (8 + (off - self.frame) // 8)
        if b[0] == 'sp' and self.agg_base(off) is not None:
            return self.aggref(self.agg_base(off), off, typ)
        if b[0] == 'sp':
            whole = self.filled(off)
            if whole is not None:
                return self.aggref(whole, off, typ)
            if self.slots.get(off) is None:
                if off not in self.slots:
                    raise Skip('stack variable')
                self.local(off, typ)             # address passed out first: the callee filled it in
            return self.slots[off]
        if self.padd and b[0] == 'expr' and b[3] and b[3][0] == 'sum':
            idx = self.c(b[3][2], off != 0)
            base = self.c(b[3][1])
            if base.startswith('(int)&D_'):
                base = base[5:]                  # the cast would make it integer arithmetic again
            return 'FIELD(%s, %s, %s)' % (typ, base, idx if off == 0 else '%s + %s' % (idx, num(off)))
        return '%sFIELD(%s, %s, %s)' % ('S' if self.member and off > 0 else '', typ, self.c(b), num(off))

    def bitwrite(self, base, off, v, pre):
        """Storing (old & ~mask) | constant back where old came from: a bitfield assignment."""
        if self.cpp or pre[0] != 'expr':
            return False
        m = re.match(r'^\(?FIELD\((int|unsigned int|unsigned char|unsigned short), (.*), (0x[0-9a-f]+|\d+)\) & '
                     r'\(?(-?0x[0-9a-f]+|-?\d+)\)?\)? \| (0x[0-9a-f]+|\d+)$', pre[1])
        b = self.val(base)
        if not m:
            return self.bitwrite_value(b, off, pre[1])
        if b[0] in ('hi', 'addr') or m.group(2) != self.c(b) or int(m.group(3), 0) != off:
            return False
        bits = {'int': 32, 'unsigned int': 32, 'unsigned char': 8, 'unsigned short': 16}[m.group(1)]
        mask = ~int(m.group(4), 0) & ((1 << bits) - 1)
        k = int(m.group(5), 0)
        if not mask or k & ~mask:
            return False
        lo = (mask & -mask).bit_length() - 1
        w = (mask >> lo).bit_length()
        if mask != ((1 << w) - 1) << lo:
            return False
        typ = 'unsigned ' + m.group(1) if m.group(1) == 'int' else m.group(1)
        name = 'BITF(%s, %s, %s, %d, %d)' % (typ, m.group(2), num(off), lo, w) if lo else \
            'BITF0(%s, %s, %s, %d)' % (typ, m.group(2), num(off), w)
        self.body.append('%s = %s' % (name, num(k >> lo)))
        self.bits = True
        return True

    def bitwrite_value(self, b, off, text):
        """The same with a value that is not a constant: (old & ~mask) | ((x & ones) << lo)."""
        if b[0] in ('hi', 'addr', 'sp', 'far'):
            return False
        m = re.match(r'^\((FIELD\([\w ]+, .*?, (?:0x[0-9a-f]+|\d+)\)|t\d+) & \(?(-0x[0-9a-f]+|-\d+)\)?\) \| (.+)$', text)
        if not m:
            return False
        old, new = m.group(1), m.group(3)
        if re.fullmatch(r't\d+', old):
            # the old value went into a variable first: find what it read
            for st in reversed(self.body):
                if isinstance(st, str) and st.startswith(old + ' = '):
                    old = st.split(' = ', 1)[1]
                    break
        mm = re.fullmatch(r'FIELD\(([\w ]+), (.*), (0x[0-9a-f]+|\d+)\)', old)
        sizes = {'int': 32, 'unsigned int': 32, 'unsigned char': 8, 'signed char': 8, 'char': 8,
                 'unsigned short': 16, 'short': 16}
        if not mm or mm.group(1) not in sizes or mm.group(2) != self.c(b) or int(mm.group(3), 0) != off:
            return False
        mask = ~int(m.group(2), 0) & ((1 << sizes[mm.group(1)]) - 1)
        if not mask:
            return False
        lo = (mask & -mask).bit_length() - 1
        w = (mask >> lo).bit_length()
        if mask != ((1 << w) - 1) << lo:
            return False
        def bare(t):
            while t.startswith('(') and t.endswith(')'):
                depth = 0
                for i, ch in enumerate(t):
                    depth += ch == '('
                    depth -= ch == ')'
                    if depth == 0 and i < len(t) - 1:
                        return t
                t = t[1:-1]
            return t
        new = bare(new)
        if lo:
            sh = re.fullmatch(r'(.+) << (\d+|0x[0-9a-f]+)', new)
            if not sh or int(sh.group(2), 0) != lo:
                return False
            new = bare(sh.group(1))
        an = re.fullmatch(r'(.+) & (\d+|0x[0-9a-f]+)', new)
        if an and int(an.group(2), 0) == (1 << w) - 1:
            new = bare(an.group(1))
        elif re.fullmatch(r'0x[0-9a-f]+|\d+', new) and int(new, 0) < (1 << w):
            pass                                 # a constant that fits
        elif not (w == 1 and re.search(r'[!=<>]=| [<>] ', new)):
            return False
        typ = {'int': 'unsigned int', 'char': 'signed char', 'short': 'short'}.get(mm.group(1), mm.group(1))
        name = 'BITF(%s, %s, %s, %d, %d)' % (typ, mm.group(2), num(off), lo, w) if lo else \
            'BITF0(%s, %s, %s, %d)' % (typ, mm.group(2), num(off), w)
        self.body.append('%s = %s' % (name, new))
        self.bits = True
        return True

    def agg_base(self, off):
        """The stack array a frame offset falls in, or None.

        A local whose address is taken, or that is read or written 128 bits at a time, is a
        vector, matrix or struct; the stores around it fill its members. Each one runs
        from its own offset to the next one's.
        """
        if not self.agg:
            return None
        if self.aggs is None:
            starts = set()
            for op in self.w:
                top, rs_, rt, imm = op >> 26, op >> 21 & 31, op >> 16 & 31, op & 0xffff
                if rs_ != SP or imm & 0x8000:
                    continue
                if (top == 0x09 and rt != SP and imm) or (top in (0x1e, 0x1f) and rt not in SAVED) \
                        or top in (0x36, 0x3e):
                    starts.add(imm)
            # an address `addiu r, sp, 0` handed to vector code is a vector too
            for k, op in enumerate(self.w[:-2]):
                top, rs_, rt, imm = op >> 26, op >> 21 & 31, op >> 16 & 31, op & 0xffff
                if top == 0x09 and rs_ == SP and rt != SP and imm == 0 and any(
                        o >> 26 in (0x36, 0x3e) and o >> 21 & 31 == rt for o in self.w[k + 1:k + 4]):
                    starts.add(0)
            self.aggs = sorted(starts)
        base = None
        for x in self.aggs:
            if x <= off:
                base = x
        return base

    def asm_runs(self):
        """{start: end} for each run of 128-bit and vector instructions that holds at least
        one MMI instruction (pextlw, pcpyld, ...): code retail wrote as an assembly block."""
        if self._asm_runs is None:
            def asmish(op):
                top = op >> 26
                if top == 0x1c:
                    return True
                if top in (0x1e, 0x1f):
                    return op >> 21 & 31 != SP
                return top in (0x12, 0x36, 0x3e)
            self._asm_runs, i, w = {}, 0, self.w
            while i < len(w):
                if asmish(w[i]):
                    j = i
                    while j < len(w) and asmish(w[j]):
                        j += 1
                    if any(w[k] >> 26 == 0x1c for k in range(i, j)):
                        self._asm_runs[i] = j
                    i = j
                else:
                    i += 1
        return self._asm_runs

    def asm_run(self, i, end):
        """Draft instructions i..end-1 as one assembly block; return end.

        A register the block reads before writing is a C value, named by a variable; a register
        it writes is the block's own (written `$t4`), and C code may not read it afterwards.
        """
        self.flush()
        written, names, lines = set(), {}, []
        for k in range(i, end):
            op = self.w[k]
            top = op >> 26
            if top in (0x1c, 0x1e, 0x1f):
                srcs = [op >> 21 & 31] + ([op >> 16 & 31] if top == 0x1c or top == 0x1f else [])
                dst = op >> 11 & 31 if top == 0x1c else (op >> 16 & 31 if top == 0x1e else None)
            elif top in (0x36, 0x3e):
                srcs, dst = [op >> 21 & 31], None
            elif top == 0x12 and not op >> 25 & 1:
                r, rs_ = op >> 16 & 31, op >> 21 & 31
                srcs, dst = ([r], None) if rs_ in (5, 6) else ([], r)
            else:
                srcs, dst = [], None
            for r in srcs:
                if r == 0 or r in written or r in names:
                    continue
                v = self.val(r)
                if v[0] in ('hi', 'sp', 'shl32', 'asmout'):
                    raise Skip('assembly reads an unusable value')
                name = self.c(v)
                if not re.match(r'[A-Za-z_]\w*$', name) or REGNAME.match(name):
                    self.nvec += 1
                    q = 'q%d' % self.nvec
                    typ = v[4][2] if v[0] == 'expr' and v[4] and len(v[4]) > 2 and v[4][2] in ('__int128', 'long') else 'int'
                    self.temps.append((typ, q))
                    self.body.append('%s = %s' % (q, ('(int)' + name) if name.startswith('&') else name))
                    name = q
                names[r] = name
            def reg(r):
                return names[r] if r in names and r not in written else '$' + GPR[r]
            if top in (0x36, 0x3e):
                text = vu0.text(op, reg(op >> 21 & 31))
            elif top == 0x12:
                text = vu0.text(op, reg(op >> 16 & 31))
            else:
                (_, _, mn, ops), = r59dis.dis(struct.pack('<I', op), 0)
                ops = re.sub(r'\$(\w+)', lambda m: reg(GPR.index(m.group(1))) if m.group(1) in GPR else m.group(0), ops)
                ops = re.sub(r'(^|, )\(', r'\g<1>0(', ops)
                text = '%s %s' % (mn, ops)
            if text is None:
                raise Skip('instruction outside the simple set: %08x' % op)
            lines.append(text)
            if dst:
                written.add(dst)
        stmt = Asm('asm { %s }' % '; '.join(lines))
        stmt.clock = self.clock + 1
        self.body.append(stmt)
        for r in written:
            self.reg[r] = ('asmout', r)
        self.clock += 1
        return end

    def filled(self, off):
        """The local a frame offset is a member of, when that local's address is handed out
        (`addiu a3, sp, 0x4a0`) and the code reads or writes inside it: a vector or struct a
        callee fills in. None otherwise."""
        if self.filled_at is None:
            taken, touched, quad = set(), set(), set()
            for op in self.w:
                top, rs_, rt, imm = op >> 26, op >> 21 & 31, op >> 16 & 31, op & 0xffff
                if rs_ != SP or imm & 0x8000:
                    continue
                if top == 0x09 and rt != SP:
                    taken.add(imm)               # its address handed out
                elif top in (0x1e, 0x1f) and rt not in SAVED and rt != RA:
                    quad.add(imm)                # or copied 128 bits at once
                if top == 0x09:
                    pass
                elif top in LOAD or top in STORE or top in (0x31, 0x39, 0x36, 0x3e):
                    touched.add(imm)
            taken |= {q for q in quad if not any(x < q < x + 0x40 for x in taken)}
            self.filled_at = {}
            for x in sorted(taken):
                inner = [y for y in touched if x < y < x + 0x40 and not any(x < t <= y for t in taken)]
                if inner:
                    for y in [x] + inner:
                        self.filled_at[y] = x
        return self.filled_at.get(off)

    def aggref(self, base, off, typ):
        size = {'__int128': 16, 'long': 8, 'short': 2, 'unsigned short': 2, 'char': 1, 'signed char': 1,
                'unsigned char': 1}.get(typ, 4)
        self.aggext[base] = max(self.aggext.get(base, 0), off - base + size)
        self.aggtyp.setdefault(base, set()).add(typ)
        self.slots.setdefault(base, None)
        return 'FIELD(%s, &@%x@, %s)' % (typ, base, num(off - base))

    def local(self, off, typ):
        name = 's%x' % off
        self.slots[off] = name
        self.temps.append((typ, name))
        return name

    def stack_store(self, top, off, v):
        """A store to the frame: an argument passed on the stack, or a local variable."""
        if top == 0x3f and off not in self.slots:
            self.outgoing[off] = self.c(v)
            return
        if self.agg_base(off) is not None:
            self.body.append('%s = %s' % (self.aggref(self.agg_base(off), off, STORE[top]), self.c(v)))
            return
        if self.slots.get(off) is None:
            bound = set(self.slots.values())
            if not self.ncall and ((top == 0x39 and v[0] == 'farg') or (top == 0x2b and v[0] == 'arg')) \
                    and self.c(v) not in bound and not self.wrap:
                self.slots[off] = self.c(v)      # a parameter whose address is taken
                return
            self.local(off, STORE[top])
        self.body.append('%s = %s' % (self.slots[off], self.c(v)))

    def expr(self, s, compound=True, meta=None):
        return ('expr', s, compound, meta, None)

    def keep_old(self, base, imm, source):
        """Before a store: a register still holding what was read from that place gets a variable.

        Without it the draft would read the place again after the store and see the new value.
        """
        b = self.val(base)
        if b[0] == 'sp':
            return
        if b[0] == 'addr':
            key = ('&D_%08x' % ((b[1] + imm) & 0xffffffff), 0)
        elif b[0] == 'far':
            key = (self.c(b[1]), b[2] + imm)
        else:
            key = (self.c(b), imm)
        done = {}
        for regs, is_f in ((self.reg, False), (self.freg, True)):
            for r, v in list(regs.items()):
                if v[0] != 'expr' or not v[4] or tuple(v[4][:2]) != key or (not is_f and r == source):
                    continue
                if not re.match(r'^S?FIELD\(', v[1]) and not re.match(r'^D_[0-9a-f]{8}$', v[1]):
                    continue
                if v[1] not in done:
                    self.ntemp += 1
                    name = 't%d' % self.ntemp
                    self.temps.append((v[4][2] if not v[2] else 'float' if is_f else 'int', name))
                    self.body.append('%s = %s' % (name, v[1]))
                    done[v[1]] = ('expr', name, False, None, None)
                regs[r] = done[v[1]]

    def flush(self, keep=()):
        """Give every value read from memory a variable of its own, in load order.

        Called before anything that could change memory or decide a branch, so that a value
        loaded once in retail is loaded once in the draft.
        """
        if not self.eager:
            return
        pend = []
        for regs, is_f in ((self.reg, False), (self.freg, True)):
            for r, v in regs.items():
                # (a word read from an object may be its vtable pointer and stays as it is for the
                # call that follows - unless it sits in a saved register: that one is a local)
                # (pin: so is any word not in $t9 - retail read it before the store that follows,
                # as the arguments of an inlined setter are read before it stores any of them)
                held = not is_f and (16 <= r <= 23 or r == 30 or (self.pin and r != T9)) \
                    and v[0] == 'expr' and v[3] and v[3][0] == 'vtbl'
                if (not is_f and r in keep) or v[0] != 'expr' or \
                        (v[3] and v[3][0] != 'lin' and v[3][-1] != 'deep' and not held):
                    continue
                if 'FIELD(' in v[1] or 'D_' in v[1] or 'BITF' in v[1]:
                    pend.append((self.born.get((is_f, r), 0), is_f, r, v))
        done = {}
        for _, is_f, r, v in sorted(pend, key=lambda x: x[0]):
            v = (self.freg if is_f else self.reg)[r]
            if 'FIELD(' not in v[1] and 'D_' not in v[1] and 'BITF' not in v[1]:
                continue                     # an earlier temp already covers what it read
            if v[1] not in done:
                self.ntemp += 1
                name = 't%d' % self.ntemp
                typ = v[4][2] if v[4] and not v[2] and 'BITF' not in v[1] else 'float' if is_f else 'int'
                self.temps.append((typ, name))
                self.body.append('%s = %s' % (name, v[1]))
                done[v[1]] = ('expr', name, False, v[3] if v[3] and v[3][0] == 'vtbl' and v[3][-1] != 'deep' else None, None)
                if not self.reread:
                    # values computed from this one use the variable, not a second read
                    for regs in (self.reg, self.freg):
                        for o, ov in list(regs.items()):
                            if ov[0] == 'expr' and ov != v and (not ov[3] or ov[3][-1] == 'deep') and v[1] in ov[1]:
                                regs[o] = ('expr', ov[1].replace(v[1], name), ov[2], None, None)
            (self.freg if is_f else self.reg)[r] = done[v[1]]

    def step(self, op):
        """Execute one instruction, remembering the order registers were written in."""
        a, b = dict(self.reg), dict(self.freg)
        self._step(op)
        for r, name in self.loopvars.items():
            v = self.reg.get(r)
            if v is not None and v != ('expr', name, False, None, None) and a.get(r) is not v:
                # a register the loop carries round was written: that is an assignment
                for o, ov in list(self.reg.items()):
                    if o != r and ov[0] == 'expr' and re.search(r'\b%s\b' % name, ov[1]):
                        self.ntemp += 1
                        t = 't%d' % self.ntemp
                        self.temps.append(('int', t))
                        self.body.append('%s = %s' % (t, ov[1]))
                        self.reg[o] = ('expr', t, False, None, None)
                self.body.append('%s = %s' % (name, self.c(v)))
                self.reg[r] = ('expr', name, False, None, None)
        self.clock += 1
        for r, v in self.reg.items():
            if a.get(r) is not v:
                self.born[(False, r)] = self.clock
        for r, v in self.freg.items():
            if b.get(r) is not v:
                self.born[(True, r)] = self.clock

    def lin(self, v):
        """(base value, coefficient) if v is base * constant, built from shifts and adds."""
        if v[0] == 'expr' and v[3] and v[3][0] == 'lin':
            return v[3][1], v[3][2]
        if v[0] in ('arg', 'call') or (v[0] == 'expr' and not v[3]):
            return v, 1
        return None

    def scaled(self, base, coef):
        if coef == 1:
            return base
        text = '%s * %s' % (self.c(base, True), num(coef))
        return ('expr', text, True, ('lin', base, coef), None)

    def bitfield(self, left, right, v=None):
        """dsll32 + dsrl32/dsra32 on a freshly loaded value: a bitfield read."""
        src, dst = left >> 16 & 31, right >> 11 & 31
        v = v or self.val(src)
        if (left >> 11 & 31) != (right >> 16 & 31):
            raise Skip('64-bit shift pair that is not a bitfield read')
        if v[0] != 'expr' or not v[4]:
            # not straight from memory: a narrowing cast
            sl, sr, signed = left >> 6 & 31, right >> 6 & 31, right & 63 == 0x3f
            cast = {(24, True): 'signed char', (24, False): 'unsigned char', (16, True): 'short',
                    (16, False): 'unsigned short', (0, False): 'unsigned int', (0, True): 'int'}.get((sl, signed))
            if v[0] in ('hi', 'sp'):
                raise Skip('64-bit shift pair that is not a bitfield read')
            if sl != sr or cast is None:
                # neither: two 64-bit shifts in a row, written out as that
                self.reg[dst] = self.expr('(%slong)((long)%s << %d) >> %d' % (
                    '' if signed else 'unsigned ', self.c(v, True), 32 + sl, 32 + sr))
                return
            self.reg[dst] = self.expr('(%s)%s' % (cast, self.c(v, True)))
            return
        ptr, off, typ = v[4]
        if typ not in ('int', 'unsigned int', 'unsigned char', 'unsigned short', 'short', 'signed char'):
            raise Skip('bitfield in an odd storage type')
        hi = 31 - (left >> 6 & 31)
        width = 32 - (right >> 6 & 31)
        lo = hi - width + 1
        if lo < 0:
            raise Skip('64-bit shift pair that is not a bitfield read')
        base = typ.replace('unsigned ', '').replace('signed ', '')
        typ = ('unsigned ' if right & 63 == 0x3e else 'signed ' if base == 'char' else '') + base
        self.bits = True
        if lo:
            self.reg[dst] = self.expr('BITF(%s, %s, %s, %d, %d)' % (typ, ptr, num(off), lo, width), False)
        else:
            self.reg[dst] = self.expr('BITF0(%s, %s, %s, %d)' % (typ, ptr, num(off), width), False)

    # --- one instruction ----------------------------------------------------------
    def _step(self, op):
        top, rs_, rt, rd, sa, fn = op >> 26, op >> 21 & 31, op >> 16 & 31, op >> 11 & 31, op >> 6 & 31, op & 63
        imm = s16(op)
        if op == 0:
            return
        if top == 0x0f:
            self.reg[rt] = ('hi', (op & 0xffff) << 16)
        elif top == 0x09:
            s = self.val(rs_)
            if s[0] == 'sp':
                self.slots.setdefault(imm, None)
                self.reg[rt] = ('expr', '&@%x@' % imm, False, None, None)
                return
            if s[0] == 'hi':
                self.reg[rt] = ('addr', (s[1] + imm) & 0xffffffff)
            elif s[0] == 'const':
                self.reg[rt] = ('const', s[1] + imm)
            elif s[0] == 'far':
                self.reg[rt] = self.expr('%s + %s' % (self.c(s[1], True), num(s[2] + imm)))
            else:
                self.reg[rt] = self.expr('%s %s %s' % (self.c(s, True), '+' if imm >= 0 else '-', num(abs(imm))))
        elif top == 0x0d:
            s = self.val(rs_)
            if s[0] == 'const':
                self.reg[rt] = ('const', s[1] | op & 0xffff)
            elif s[0] == 'hi':
                self.reg[rt] = ('const', s[1] | op & 0xffff)
            else:
                self.reg[rt] = self.expr('%s | %s' % (self.c(s, True), num(op & 0xffff)))
        elif top == 0x19 and rs_ == 0:                             # daddiu from zero: a constant
            self.reg[rt] = ('const', imm)
        elif top == 0 and fn in (0x0a, 0x0b):
            # movz/movn: `c ? a : b` puts a in the register, then moves b over it when c fails
            old, new, cond = self.val(rd), self.val(rs_), self.val(rt)
            if 'hi' in (old[0], new[0], cond[0]):
                raise Skip('conditional move of half an address')
            test = self.c(cond, True) + (' == 0' if fn == 0x0b else '')
            self.reg[rd] = self.expr('%s ? %s : %s' % (test, self.c(old, True), self.c(new, True)))
        elif top == 0 and fn == 0x3c and rs_ == 0:                 # dsll32 parted from its pair
            self.reg[rd] = ('shl32', op, self.val(rt))   # the value now: rt may be reused before the pair
        elif top == 0x0c and self.targs and (op & 0xffff) in (0xff, 0xffff) \
                and self.val(rs_)[0] == 'arg' and self.argtype.get(self.val(rs_)[1], op & 0xffff) == op & 0xffff:
            # masking an argument to its own width: the parameter is declared that narrow
            self.argtype[self.val(rs_)[1]] = op & 0xffff
            self.reg[rt] = self.expr(self.c(self.val(rs_)), False)
        elif top == 0x0c:
            self.reg[rt] = self.expr('%s & %s' % (self.c(self.val(rs_), True), num(op & 0xffff)))
        elif top == 0x0e:
            self.reg[rt] = self.expr('%s ^ %s' % (self.c(self.val(rs_), True), num(op & 0xffff)))
        elif top == 0x0a:
            self.reg[rt] = self.expr('%s < %s' % (self.c(self.val(rs_), True), num(imm)))
        elif top == 0x0b:
            a = self.c(self.val(rs_), True)
            self.reg[rt] = self.expr('%s == 0' % a if imm == 1 else '(unsigned)%s < %s' % (a, num(imm)))
        elif top in LOAD:
            typ = LOAD[top]
            b = self.reg.get(rs_)
            meta = None
            if top == 0x23 and b is not None and b[0] in ('arg', 'expr', 'call'):
                # Either this reads the vtable pointer of the object b, or b is a vtable
                # pointer and this reads a slot of it. A word loaded from an object can be
                # both (a member object's vtable sits past offset 8 too), so a slot read
                # keeps the other reading for the load that follows.
                m = b[3] if b[0] == 'expr' else None
                table = m if m and m[0] == 'vtbl' else m[4] if m and m[0] == 'vslot' else None
                asvptr = ('vtbl', b, imm) if imm % 4 == 0 and 0 <= imm < 0x2000 \
                    and not (m and m[0] not in ('lin', 'vtbl', 'vslot')) else None
                if asvptr and m and m[0] in ('vtbl', 'vslot'):
                    asvptr += ('deep',)          # read through a loaded pointer: still gets a variable
                if table and imm >= 8 and imm % 4 == 0 and (imm < 408 or imm < 808 and rt == T9):
                    meta = ('vslot', table[1], (imm - 8) // 4, table[2], asvptr)
                else:
                    meta = asvptr
            text = self.mem(rs_, imm, typ)
            if b is not None and b[0] in ('hi', 'addr'):
                part = ('&D_%08x' % ((b[1] + imm) & 0xffffffff), 0, typ)
            elif b is not None and b[0] == 'far':
                part = (self.c(b[1]), b[2] + imm, typ)
            elif b is not None and b[0] == 'sp':
                part = None                      # naming the frame here would claim its first slot
            else:
                part = (self.c(b), imm, typ)
            e = ('expr', text, False, meta, part)
            if top != 0x31 and rt == rs_ and b == ('arg', rt - A0) and self.reuse:
                # retail loads over the argument it read through: the parameter is reassigned
                self.flush()
                self.body.append('a%d = %s' % (rt - A0, text))
                return
            if top == 0x31:
                self.freg[rt] = e
            else:
                self.reg[rt] = e
        elif top in STORE:
            typ = STORE[top]
            if self.ustore and top in (0x28, 0x29):
                typ = 'unsigned ' + typ          # 0x80 stored as 0x80, not -0x80
            v = self.freg.get(rt) if top == 0x39 else self.val(rt)
            if v is not None and v[0] == 'hi' and top == 0x2b \
                    and (self.val(rs_)[0] != 'sp' or self.agg_base(imm) is not None):
                # the upper half of a constant on its own: a float written as its bits
                self.flush()
                self.body.append('%s = %s' % (self.mem(rs_, imm, 'float'), fnum(v[1])))
                return
            if v is None or v[0] == 'hi':
                raise Skip('stores an unusable value')
            pre = v
            self.flush()
            self.keep_old(rs_, imm, None if top == 0x39 else rt)
            v = self.freg.get(rt) if top == 0x39 else self.val(rt)
            if self.val(rs_)[0] == 'sp':
                self.stack_store(top, imm, v)
                return
            if self.bitwrite(rs_, imm, v, pre):
                # the old value the store was built from is the compiler's own temporary:
                # an argument register still holding it is not an argument
                lv = self.mem(rs_, imm, 'unsigned char')[len('FIELD(unsigned char'):]
                for r in range(A0, A0 + 8):
                    o = self.reg.get(r)
                    if o is not None and o[0] == 'expr' and r != rs_:
                        src = o[1]
                        if re.fullmatch(r't\d+', src):
                            src = next((st.split(' = ', 1)[1] for st in reversed(self.body)
                                        if isinstance(st, str) and st.startswith(src + ' = ')), src)
                        if re.fullmatch(r'FIELD\([\w ]+' + re.escape(lv), src):
                            del self.reg[r]
                return
            self.body.append('%s = %s' % (self.mem(rs_, imm, typ), self.c(v)))
        elif top == 0 and fn in (0x21, 0x2d, 0x25) and (rt == 0 or rs_ == 0):
            self.reg[rd] = self.val(rs_ if rt == 0 else rt)
            if A0 <= rd < A0 + 8:
                self.moved.add(rd - A0)
        elif top == 0 and fn in BINOP:
            a, b = self.val(rs_), self.val(rt)
            for p_, q_ in ((a, b), (b, a)):
                m = p_[3] if p_[0] == 'expr' and p_[3] and p_[3][0] == 'mulhi' and not p_[3][5] else None
                if not m:
                    continue
                if fn == 0x21 and q_ == m[1] and not m[3] and not m[4]:
                    # x added to the high word: the multiplier was negative as a signed word
                    self.reg[rd] = ('expr', '%s + %s' % (self.c(p_, True), self.c(q_, True)), True,
                                    m[:4] + (True,) + m[5:], None)
                    return
                sign = re.match(r'^\(unsigned\)(.+) >> (?:31|0x1f)$', q_[1]) if q_[0] == 'expr' else None
                neg = re.match(r'^(.+) >> (?:31|0x1f)$', q_[1]) if q_[0] == 'expr' and not sign else None
                d = divisor(m[2], m[3], m[4], False)
                if d and ((fn == 0x21 and sign) or (fn == 0x23 and neg and p_ is a)):
                    self.reg[rd] = self.expr('%s / %s' % (self.c(m[1], True), num(d)))
                    return
            if fn == 0x21 and (a[0] == 'hi') != (b[0] == 'hi') and (a[0] if b[0] == 'hi' else b[0]) in ('arg', 'expr', 'call'):
                # lui + addu: a member more than 32K into its object; the load or store adds the rest
                self.reg[rd] = ('far', a if b[0] == 'hi' else b, (b if b[0] == 'hi' else a)[1])
                return
            la, lb = self.lin(a), self.lin(b)
            if self.mul and fn in (0x21, 0x23) and la and lb and la[0] == lb[0] and (la[1] != 1 or lb[1] != 1):
                coef = la[1] + lb[1] if fn == 0x21 else la[1] - lb[1]
                if coef > 1:
                    self.reg[rd] = self.scaled(la[0], coef)
                    return
            if self.ptradd and fn == 0x21 and 'const' in (a[0], b[0]):
                p_, k = (b, a) if a[0] == 'const' else (a, b)
                self.reg[rd] = self.expr('(int)((char*)%s + %s)' % (self.c(p_, True), num(k[1])))
            elif self.padd and fn == 0x21 and 'const' not in (a[0], b[0]):
                # base + index, kept apart so a read through it is written as pointer arithmetic
                if b[0] == 'addr':
                    a, b = b, a
                self.reg[rd] = self.expr('%s + %s' % (self.c(a, True), self.c(b, True)), True, ('sum', a, b))
            else:
                self.reg[rd] = self.expr('%s %s %s' % (self.c(a, True), BINOP[fn], self.c(b, True)))
        elif top == 0 and fn in (0x2a, 0x2b):
            a, b = self.val(rs_), self.val(rt)
            if fn == 0x2b and rs_ == 0 and rd == 1:
                # `sltu $at, $zero, x` before a branch: retail compared x with a zero the
                # compiler only learned late, such as an inlined accessor's index
                # (`i < count ? slot[i] : 0` called with i = 0). Against a literal 0 the
                # test folds to a plain bnez, so the draft compares with a local zero.
                self.reg[rd] = self.expr('z0 < (unsigned)%s' % self.c(b, True))
            elif fn == 0x2b and rs_ == 0:
                self.reg[rd] = self.expr('%s != 0' % self.c(b, True))
            elif fn == 0x2b:
                self.reg[rd] = self.expr('(unsigned)%s < (unsigned)%s' % (self.c(a, True), self.c(b, True)))
            else:
                self.reg[rd] = self.expr('%s < %s' % (self.c(a, True), self.c(b, True)))
        elif top == 0 and fn in (0, 2, 3) and rs_ == 0:
            v = self.val(rt)
            m = v[3] if v[0] == 'expr' and v[3] and v[3][0] == 'mulhi' else None
            if m and fn == 3 and not m[5] and not m[3]:
                # the shift of a division by a constant; the sign fix-up completes it
                self.reg[rd] = ('expr', '%s >> %d' % (self.c(v, True), sa), True, m[:3] + (sa,) + m[4:], None)
                return
            if m and fn == 2 and m[5] and divisor(m[2], sa, False, True):
                self.reg[rd] = self.expr('(unsigned)%s / %s' % (self.c(m[1], True), num(divisor(m[2], sa, False, True))))
                return
            l = self.lin(v) if self.mul and fn == 0 else None
            if l and (l[1] != 1 or v[0] != 'expr'):
                # keep the shift spelled as a shift until an add shows it is a multiply
                self.reg[rd] = ('expr', '%s << %d' % (self.c(v, True), sa), True, ('lin', l[0], l[1] << sa), None)
                return
            a = self.c(v, True)
            self.reg[rd] = self.expr({0: '%s << %d', 2: '(unsigned)%s >> %d', 3: '%s >> %d'}[fn] % (a, sa))
        elif top == 0 and fn in (0x18, 0x19, 0x1a, 0x1b):          # mult(u) / div(u)
            a, b = self.c(self.val(rs_), True), self.c(self.val(rt), True)
            # (rendered only if the upper word is asked for: rendering a call's result uses it up)
            high = (self.val(rs_), self.val(rt), 'u' if fn & 1 else '')
            if fn & 1:
                a, b = '(unsigned)' + a, '(unsigned)' + b
            x, m = self.val(rs_), self.val(rt)
            if x[0] in ('const', 'hi'):
                x, m = m, x
            self.hilo = (a, b, fn >= 0x1a, high, ('mulhi', x, m[1] & 0xffffffff, 0, False, fn & 1)
                         if m[0] in ('const', 'hi') and x[0] not in ('const', 'hi') else None)
            if fn < 0x1a and rd:
                self.reg[rd] = self.expr('%s * %s' % (a, b))
        elif top == 0 and fn in (0x10, 0x12) and self.hilo:        # mfhi / mflo
            a, b, division, high, magic = self.hilo
            if division:
                self.reg[rd] = self.expr('%s %s %s' % (a, '%' if fn == 0x10 else '/', b))
            elif fn == 0x12:
                self.reg[rd] = self.expr('%s * %s' % (a, b))
            else:
                # the upper word: MWCC's own intrinsic for it (division by a constant is made of this)
                self.reg[rd] = ('expr', '__mulhi%s(%s, %s)' % (high[2], self.c(high[0]), self.c(high[1])),
                                False, magic, None)
        elif top == 0x11 and rs_ == 0x10 and fn in (0, 1, 2, 3):   # add.s sub.s mul.s div.s
            a, b = self.freg.get(rd), self.freg.get(rt)
            if a is None or b is None:
                raise Skip('float arithmetic on an unset register')
            self.freg[sa] = self.expr('%s %s %s' % (self.c(a, True), '+-*/'[fn], self.c(b, True)))
        elif top == 0x11 and rs_ == 0x10 and fn in (0x18, 0x19, 0x1a):   # adda.s suba.s mula.s
            # the EE's float accumulator: a sum of products is kept in it, a term at a time
            a, b = self.freg.get(rd), self.freg.get(rt)
            if a is None or b is None:
                raise Skip('float arithmetic on an unset register')
            self.acc = self.expr('%s %s %s' % (self.c(a, True), '+-*'[fn - 0x18], self.c(b, fn != 0x18)))
        elif top == 0x11 and rs_ == 0x10 and fn in (0x1c, 0x1d, 0x1e, 0x1f):   # madd.s msub.s madda.s msuba.s
            a, b = self.freg.get(rd), self.freg.get(rt)
            if a is None or b is None or self.acc is None:
                raise Skip('float arithmetic on an unset register')
            e = self.expr('%s %s %s * %s' % (self.c(self.acc), '+' if fn in (0x1c, 0x1e) else '-',
                                             self.c(a, True), self.c(b, True)))
            if fn in (0x1c, 0x1d):
                self.freg[sa] = e
            else:
                self.acc = e
        elif top == 0x11 and rs_ == 0x10 and fn == 4 and rd == 0:        # sqrt.s (takes $ft)
            a = self.freg.get(rt)
            if a is None:
                raise Skip('float arithmetic on an unset register')
            self.freg[sa] = self.expr('sqrtf(%s)' % self.c(a), False)
        elif top == 0x11 and rs_ == 0x10 and fn in (5, 7):         # abs.s neg.s
            a = self.freg.get(rd)
            if a is None:
                raise Skip('float arithmetic on an unset register')
            self.freg[sa] = self.expr('__s_abs(%s)' % self.c(a), False) if fn == 5 else \
                self.expr('-%s' % self.c(a, True))
        elif top == 0x11 and rs_ == 0x10 and fn in (0x28, 0x29):   # max.s min.s
            a, b = self.freg.get(rd), self.freg.get(rt)
            if a is None or b is None:
                raise Skip('float arithmetic on an unset register')
            self.freg[sa] = self.expr('%s(%s, %s)' % ('FMax' if fn == 0x28 else 'FMin', self.c(a), self.c(b)), False)
        elif top == 0x11 and rs_ == 0x10 and fn == 0x16:           # rsqrt.s: fs / sqrt(ft)
            a, b = self.freg.get(rd), self.freg.get(rt)
            if a is None or b is None:
                raise Skip('float arithmetic on an unset register')
            self.freg[sa] = self.expr('__rsqrt(%s, %s)' % (self.c(a), self.c(b)), False)
        elif top == 0x11 and rs_ == 0x10 and fn in (0x32, 0x34, 0x36):   # c.eq.s c.olt.s c.ole.s
            a, b = self.freg.get(rd), self.freg.get(rt)
            if a is None or b is None:
                raise Skip('float compare on an unset register')
            self.fcc = '%s %s %s' % (self.c(a, True), {0x32: '==', 0x34: '<', 0x36: '<='}[fn], self.c(b, True))
        elif top == 0x11 and rs_ == 0x14 and fn == 0x20:           # cvt.s.w
            a = self.freg.get(rd)
            if a is None or a[0] != 'ibits':
                raise Skip('int-to-float of an unknown value')
            self.freg[sa] = self.expr('(float)%s' % self.c(a[1], True))
        elif top == 0x11 and rs_ == 0x10 and fn == 0x24:           # cvt.w.s
            a = self.freg.get(rd)
            if a is None:
                raise Skip('float arithmetic on an unset register')
            self.freg[sa] = ('fint', self.c(a, True))
        elif top == 0x11 and rs_ == 0:                             # mfc1
            a = self.freg.get(rd)
            if a is None or a[0] != 'fint':
                raise Skip('raw float bits')
            self.reg[rt] = self.expr('(int)%s' % a[1])
        elif top == 0 and fn == 0x27 and rt == 0:                  # not
            self.reg[rd] = self.expr('~%s' % self.c(self.val(rs_), True))
        elif top == 0 and fn in (0x14, 0x16, 0x17):                # dsllv dsrlv dsrav
            v, n = self.val(rt), self.c(self.val(rs_), True)
            if v[0] == 'hi':
                raise Skip('64-bit shift of half an address')
            what = '1L' if v == ('const', 1) and fn == 0x14 else \
                '(%s)%s' % ('unsigned long' if fn == 0x16 else 'long', self.c(v, True))
            self.reg[rd] = self.expr('%s %s %s' % (what, '<<' if fn == 0x14 else '>>', n))
        elif top == 0 and fn in (0x38, 0x3a, 0x3b, 0x3e, 0x3f) and rs_ == 0:   # dsll dsrl dsra dsrl32 dsra32
            v = self.val(rt)
            if v[0] == 'hi':
                raise Skip('64-bit shift of half an address')
            n = sa + (32 if fn in (0x3e, 0x3f) else 0)
            self.reg[rd] = self.expr('(%s)%s %s %d' % ('unsigned long' if fn in (0x3a, 0x3e) else 'long',
                                                      self.c(v, True), '<<' if fn == 0x38 else '>>', n))
        elif top == 0 and fn in (0x2d, 0x2f) and rs_ and rt:        # daddu dsubu
            a, b = self.val(rs_), self.val(rt)
            if 'hi' in (a[0], b[0]):
                raise Skip('arithmetic on half an address')
            self.reg[rd] = self.expr('(long)%s %s %s' % (self.c(a, True), '+' if fn == 0x2d else '-', self.c(b, True)))
        elif top == 0 and fn in (4, 6, 7):                         # sllv srlv srav
            a, b = self.c(self.val(rt), True), self.c(self.val(rs_), True)
            self.reg[rd] = self.expr({4: '%s << %s', 6: '(unsigned)%s >> %s', 7: '%s >> %s'}[fn] % (a, b))
        elif top == 0x11 and rs_ == 0x10 and fn == 6:              # mov.s
            v = self.freg.get(rd)
            if v is None:
                raise Skip('mov.s of an unset register')
            self.freg[sa] = v
        elif top == 0x11 and rs_ == 4:                             # mtc1
            v = self.val(rt)
            if v[0] in ('const', 'hi'):
                self.freg[rd] = ('fconst', v[1])
            elif v[0] == 'sp':
                raise Skip('mtc1 of a computed value')
            else:
                self.freg[rd] = ('ibits', v)
        elif top == 0x33:
            # pref: a cache prefetch, which retail wrote as inline assembly too
            v = self.val(rs_)
            if v[0] in ('hi', 'sp', 'shl32'):
                raise Skip('vector instruction through an unusable value')
            self.flush()
            v = self.val(rs_)
            name = self.c(v)
            if not re.match(r'[A-Za-z_]\w*$', name) or \
                    (REGNAME.match(name) and not (v[0] == 'arg' and name == 'a%d' % (rs_ - 4))):
                self.nvec += 1
                q = 'q%d' % self.nvec
                self.temps.append(('int', q))
                if name.startswith('&'):
                    name = '(int)' + name
                self.body.append('%s = %s' % (q, name))
                self.reg[rs_] = ('expr', q, False, None, None)
                name = q
            stmt = Asm('asm { pref %d, %d(%s) }' % (rt, s16(op), name))
            stmt.clock = self.clock + 1
            self.body.append(stmt)
        elif top in (0x36, 0x3e) or top == 0x12:
            # Vector code: retail wrote it as inline assembly, and so does the draft, one
            # block per instruction. A general register it uses is a variable by name.
            if vu0.text(op) is None:
                raise Skip('instruction outside the simple set: %08x' % op)
            macro = top == 0x12 and op >> 25 & 1
            writes = top == 0x12 and not macro and rs_ in (1, 2)
            name = None
            if not macro:
                r = rt if top == 0x12 else rs_
                if not writes:
                    v = self.val(r)
                    if v[0] in ('hi', 'sp', 'shl32'):
                        raise Skip('vector instruction through an unusable value')
                    self.flush()
                    v = self.val(r)
                    name = self.c(v)
                    # (the assembler reads `t1` or `a1` as that register, so the variable must
                    # not be called after one - except an argument still in its own register)
                    if not re.match(r'[A-Za-z_]\w*$', name) or \
                            (REGNAME.match(name) and not (v[0] == 'arg' and name == 'a%d' % (r - 4))):
                        self.nvec += 1
                        q = 'q%d' % self.nvec
                        self.temps.append(('int', q))
                        if name.startswith('&'):
                            name = '(int)' + name
                        # the address goes where retail worked it out: before the vector
                        # instructions that came after the register was written
                        born, at = self.born.get((False, r), 0), len(self.body)
                        while at and isinstance(self.body[at - 1], Asm) and self.body[at - 1].clock > born:
                            at -= 1
                        self.body.insert(at, '%s = %s' % (q, name))
                        self.reg[r] = ('expr', q, False, None, None)
                        name = q
                else:
                    self.nvec += 1
                    name = 'q%d' % self.nvec
                    self.temps.append(('int', name))
                    self.reg[r] = ('expr', name, False, None, None)
            elif top != 0x12:
                self.flush()
            stmt = Asm('asm { %s }' % vu0.text(op, name))
            stmt.clock = self.clock + 1
            self.body.append(stmt)
        else:
            raise Skip('instruction outside the simple set: %08x' % op)

    # --- calls --------------------------------------------------------------------
    def call_args(self, first=0):
        last = -1
        for i in range(8):
            v = self.reg.get(A0 + i)
            # (its own incoming value, put back in place by a move, is being passed on)
            if v is not None and (v != ('arg', i) or self.ncall or i in self.moved):
                last = i
        for i in range(first, last + 1):
            if self.reg.get(A0 + i) is None:
                # a hole: what lies past it is left over in its register, not passed
                last = i - 1
                while last >= 0 and self.reg.get(A0 + last) == ('arg', last) and not self.ncall \
                        and last not in self.moved:
                    last -= 1
                break
        args = [self.c(self.val(A0 + i)) for i in range(first, last + 1)]
        if self.outgoing:
            if sorted(self.outgoing) != [8 * i for i in range(len(self.outgoing))]:
                raise Skip('stack arguments with a gap')
            args = [self.c(self.val(A0 + i)) for i in range(first, 8)] + \
                [self.outgoing[k] for k in sorted(self.outgoing)]
            self.outgoing = {}
        return args

    def call(self, op, delay):
        top = op >> 26
        virtual = top == 0
        pointer = valued = False
        direct = None
        if virtual:
            tgt = self.reg.get(op >> 21 & 31)
            if not tgt or tgt[0] not in ('expr', 'call', 'arg'):
                raise Skip('indirect call through an unusable value')
        if not self.frame_op(delay):
            self.step(delay)
        inner = None
        if virtual and tgt[0] == 'expr' and tgt[3] and tgt[3][0] == 'vslot' and self.reg.get(A0) is not None \
                and self.reg.get(A0) != tgt[3][1] and self.reg[A0][0] == 'expr':
            # the object is a member of the one the vtable pointer was read through:
            # `this + k` is passed, and its vtable pointer sits at `at - k` inside it
            mm = re.fullmatch(re.escape(self.c(tgt[3][1], True)) + r' \+ (0x[0-9a-f]+|\d+)', self.c(self.reg[A0]))
            if mm and 0 <= tgt[3][3] - int(mm.group(1), 0) < 0x100:
                inner = ('(%s)' % self.c(self.reg[A0]), tgt[3][3] - int(mm.group(1), 0))
        if virtual and tgt[0] == 'expr' and tgt[3] and tgt[3][0] == 'vslot' and (inner or self.reg.get(A0) == tgt[3][1]):
            obj, slot, at = tgt[3][1], tgt[3][2], tgt[3][3]
            objtext = self.c(obj)
            if inner:
                objtext, at = inner
            args = self.call_args(1)
            cast = ('VObjV' if self.vargs or args else 'VObj') + ('' if at == 0 else 'At<%s>' % num(at))
            text = '((%s*)%s)->v%02d(%s)' % (cast, objtext, slot, ', '.join(args))
            self.cpp = True
            valued = 'VObjV' in cast
            direct = ('virtual', objtext, slot, at, args, self.float_args() if self.fcalls else [])
            if direct[5]:
                text, valued = self.calltext(direct, 'int'), True
        elif virtual:
            pointer = True
            text = '((int (*)(%s))%s)(%s)' % ('%s', self.c(tgt, True), ', '.join(self.call_args()))
        else:
            target = (op & 0x3ffffff) << 2      # the real address: see rs.SWAP
            self.callees.add(target)
            direct = ('direct', target, self.call_args(), self.float_args() if self.fcalls else [])
            text = self.calltext(direct, 'int')
        if pointer:
            self.fnptr = True
        self.flush(keep=(4, 5, 6, 7, 8, 9, 10, 11, T9))
        self.body.append(text)
        self.ncall += 1
        self.moved = set()
        ref = [self.body, len(self.body) - 1, None, virtual and not pointer and not valued, self.ncall,
               direct]
        for r in list(self.reg):
            if r not in (0, SP, RA) and r not in SAVED:
                del self.reg[r]
        self.freg = {r: v for r, v in self.freg.items() if r >= 20}
        self.reg[V0] = ('call', ref)
        if self.fcalls and direct:
            self.freg[0] = ('fcall', ref)        # a float result comes back in $f0
        else:
            ref[5] = direct if direct and direct[0] == 'virtual' else None
        self.last_call = ref

    def float_args(self):
        """The float arguments of the call about to be made: $f12 up, as far as one was set."""
        last = -1
        for i in range(8):
            v = self.freg.get(12 + i)
            if v is not None and (v != ('farg', i) or self.ncall):
                last = i
        if any(12 + i not in self.freg for i in range(last + 1)):
            raise Skip('float arguments with a gap')
        return [self.c(self.freg[12 + i]) for i in range(last + 1)]

    def calltext(self, direct, ret):
        """A direct call. With floats in it the callee needs its real type, so it is cast to
        one: unprototyped, a float argument would be widened to double."""
        proto = ', '.join(['int'] * len(direct[-2]) + ['float'] * len(direct[-1])) or 'void'
        if direct[0] == 'virtual':
            # a virtual call with floats in it: a class whose hundred slots all have that type
            _, obj, slot, at, args, fargs = direct
            name = 'V%s%s%s_%x' % (ret[0], 'i' * len(args), 'f' * len(fargs), at)
            self.protos[name] = 'VCLASS%s(%s, %s%s, (%s))' % ('AT' if at else '', name, '%d, ' % at if at else '', ret, proto)
            self.cpp = True
            args = ['(int)' + a if a.startswith('&') else a for a in args]
            return '((%s*)%s)->v%02d(%s)' % (name, obj, slot, ', '.join(args + fargs))
        _, target, args, fargs = direct
        if not fargs and ret == 'int':
            return 'f_%08x(%s)' % (target, ', '.join(args))
        # (a cast of f_<addr> would do, but the compiler then calls through a register; so the
        # callee gets a second name that says its type, and match.py reads the address off it)
        name = 'g%s%s%s_%08x' % (ret[0], 'i' * len(args), 'f' * len(fargs), target)
        self.protos[name] = '%s %s(%s)' % (ret, name, proto)
        args = ['(int)' + a if a.startswith('&') else a for a in args]
        return '%s(%s)' % (name, ', '.join(args + fargs))

    # --- control flow -------------------------------------------------------------
    def frame_op(self, op):
        """True for the prologue/epilogue instructions, which have no C of their own."""
        top, rs_, rt = op >> 26, op >> 21 & 31, op >> 16 & 31
        if top == 0x09 and rs_ == SP and rt == SP:
            return True
        if rs_ == SP and ((top in (0x3f, 0x37) and rt == RA) or (top in (0x1f, 0x1e) and rt in SAVED)):
            return True
        if rs_ == SP and rt >= 20 and (top == 0x31 or (top == 0x39 and rt not in self.freg)):
            return True                          # $f20 and up are saved by the callee
        return False

    def cond(self, op):
        top, rs_, rt = op >> 26, op >> 21 & 31, op >> 16 & 31
        if top == 0x11:
            if self.fcc is None:
                raise Skip('float branch without a compare')
            return self.fcc, '!(%s)' % self.fcc, not rt & 1
        a = self.c(self.val(rs_), True)
        if top in (4, 5):
            b = self.val(rt)
            rhs = '0' if b == ('const', 0) else self.c(b, True)
            # the block runs when the branch is NOT taken
            return '%s != %s' % (a, rhs), '%s == %s' % (a, rhs), top == 4
        if top in (6, 7):
            return '%s > 0' % a, '%s <= 0' % a, top == 6
        if top == 1 and rt in (0, 1):
            return '%s >= 0' % a, '%s < 0' % a, rt == 0
        raise Skip('branch kind')

    @staticmethod
    def touches(op):
        """(registers read, registers written) by an instruction; integer registers only."""
        top, rs_, rt, rd = op >> 26, op >> 21 & 31, op >> 16 & 31, op >> 11 & 31
        if op == 0:
            return (), ()
        if top == 0:
            return (rs_, rt), (rd,)
        if top == 3:
            return (), (2, 3) + tuple(range(4, 16)) + (24, 25)
        if top in (4, 5, 0x14, 0x15):
            return (rs_, rt), ()
        if top in (1, 6, 7):
            return (rs_,), ()
        if 8 <= top <= 0xe or 0x20 <= top <= 0x27 or top == 0x37 or top in (0x18, 0x19):
            return (rs_,), (rt,)
        if top == 0xf:
            return (), (rt,)
        if 0x28 <= top <= 0x2b or top == 0x3f:
            return (rs_, rt), ()
        if top in (0x31, 0x39):
            return (rs_,), ()
        if top == 0x11 and rs_ == 4:
            return (rt,), ()
        if top == 0x11 and rs_ == 0:
            return (), (rt,)
        return (), ()

    def loop(self, h, j, test=None):
        """A loop: instructions h..j-1, closed by the backward branch at j.

        Entered at h it is `do ... while`; entered at its test (instruction `test`) it is
        `while`, and then the test may not need statements of its own.
        """
        w = self.w
        written, live = set(), set()
        for k in range(h, j + 2):
            reads, writes = self.touches(w[k])
            live |= {r for r in reads if r not in written}
            written |= set(writes)
        carried = sorted((r for r in written & live if r and r in self.reg and r not in (SP, RA)),
                         key=lambda r: (self.born.get((False, r), 0), r))
        self.flush()
        saved = dict(self.loopvars)
        for r in carried:
            v = self.reg[r]
            own = 'a%d' % (r - A0)
            if v[0] == 'arg' and not any(o != r and ov == v for o, ov in self.reg.items()):
                name = self.c(v)
            elif self.argloop and A0 <= r < A0 + 8 and not any(
                    o != r and re.search(r'\b%s\b' % own, self.c(ov)) for o, ov in self.reg.items()
                    if ov[0] in ('arg', 'expr')):
                # retail keeps this variable in the register its argument came in: reuse the argument
                name = own
                self.body.append('%s = %s' % (name, self.c(v)))
            else:
                self.nname += 1
                name = 'l%d' % self.nname
                self.temps.append(('int', name))
                self.body.append('%s = %s' % (name, self.c(v)))
            self.loopvars[r] = name
            self.reg[r] = ('expr', name, False, None, None)
        outer, self.body = self.body, []
        self.inloop.add(h)
        also = []
        if test is None:
            self.block(h, j)
        else:
            self.block(h, test)
            if self.dead or test in self.pending:
                raise Skip('loop body jumps to its test')
            size = len(self.body)
            self.block(test, j)
            # tests in front of the last one that leave the loop: `while (a && b)`
            out = j + 2
            while out < self.end and w[out] == 0:
                out += 1
            extra = self.body[size:]
            if extra and all(isinstance(st, list) and st[1] and st[1][0] != '@' and not st[2]
                             and any(p[2] is st for p in self.pending.get(out, [])) for st in extra):
                del self.body[size:]
                self.pending[out] = [p for p in self.pending[out] if not any(p[2] is st for st in extra)]
                if not self.pending[out]:
                    del self.pending[out]
                also = [negated(st[1]) for st in extra]
        if self.dead:
            raise Skip('loop body never reaches its test')
        self.flush()
        if w[j] >> 16 == 0x1000:
            # closed by a plain `b`: a loop with no test of its own, left only from inside
            if test is not None:
                raise Skip('endless loop entered at a test')
            if not self.frame_op(w[j + 1]):
                self.step(w[j + 1])
            self.flush()
            body, self.body = self.body, outer
            self.body.append(('while', body, '1'))
            self.loopvars = saved
            self.last_call = None
            self.dead = True
            return
        pos, neg, runs_on_pos = self.cond(w[j])
        again = neg if runs_on_pos else pos            # the loop repeats when the branch is taken
        before = len(self.body)
        if not self.frame_op(w[j + 1]):
            self.step(w[j + 1])
        for st in self.body[before:]:
            m = re.match(r'(\w+) = ', st) if isinstance(st, str) else None
            if m and re.search(r'\b%s\b' % m.group(1), again):
                raise Skip('delay slot changes the loop test')
        if test is not None and len(self.body) != size:
            raise Skip('loop test with statements')
        if also:
            again = ' && '.join(also + ['(%s)' % again])
        body, self.body = self.body, outer
        self.body.append(('do' if test is None else 'while', body, again))
        self.loopvars = saved
        self.last_call = None

    def enter_loop(self, h, end):
        """Unreachable code that is a loop body: `if (c) goto test; ...; return;` then the loop.

        That is an early exit followed by a top-tested loop; the jump to the test was the
        loop's own entry, folded into the branch before it. Rewritten as `if (!c) { ... }`
        and the loop, entered in the state the branch left.
        """
        if h not in self.heads or h in self.inloop or self.heads[h] + 2 > end:
            return False
        tests = [t for t in self.pending if h < t <= self.heads[h]]
        if len(tests) != 1 or len(self.pending[tests[0]]) != 1:
            return False
        regs, fregs, stmt = self.pending[tests[0]][0]
        at = next((k for k, st in enumerate(self.body) if st is stmt), None)
        if at is None or not stmt[1] or stmt[2]:
            return False
        del self.pending[tests[0]]
        tail = self.body[at + 1:]
        del self.body[at:]
        self.body.append(('if', '!(%s)' % stmt[1], tail, None, stmt[1]))
        self.reg, self.freg, self.dead = dict(regs), dict(fregs), False
        self.loop(h, self.heads[h], tests[0])
        return True

    def jump(self, target, cond):
        """A branch that structured C cannot express: goto, with the state it leaves in."""
        stmt = ['goto', cond, [], 'L%x' % (self.addr + 4 * target)]
        self.body.append(stmt)
        self.pending.setdefault(target, []).append((dict(self.reg), dict(self.freg), stmt))
        self.labels = True

    def switch(self, i):
        """Read the jump-table switch at instruction i into the body, if that is what it is.

        `sltiu at, x, n; beqz at, default; lui; sll; addiu; addu; lw; jr; nop`, with the n
        targets in a table. Each case is a goto to where its code starts: that compiles
        the same as the code written inside the case.
        """
        w = self.w
        op, b, lui, sll, addiu, addu, lw, jr, pad = w[i:i + 9]
        slot, used = None, 9
        if lui >> 21 != 0x1e0 or sll >> 26 or sll & 0x7ff != 0x80:
            # something else rides in the branch's delay slot and the table code follows it
            slot, used = lui, 10
            lui, sll, addiu, addu, lw, jr, pad = w[i + 3:i + 10]
        n, rx = op & 0xffff, op >> 21 & 31
        ri, rv = sll >> 11 & 31, lui >> 16 & 31
        if b >> 16 != 0x1020 or lui >> 21 != 0x1e0 or sll != (rx << 16 | ri << 11 | 2 << 6) \
                or addiu != (9 << 26 | rv << 21 | rv << 16 | addiu & 0xffff) \
                or addu not in (ri << 21 | rv << 16 | ri << 11 | 0x21, rv << 21 | ri << 16 | ri << 11 | 0x21) \
                or lw != (0x23 << 26 | ri << 21 | ri << 16) or jr != (ri << 21 | 8) or pad or not 0 < n <= 512:
            return False
        default = i + 2 + s16(b)
        at = ((lui & 0xffff) << 16) + s16(addiu)
        try:
            table = struct.unpack('<%dI' % n, rs.read(at, 4 * n))
        except Exception:
            return False
        targets = [(t - self.addr) // 4 for t in table]
        if any(t % 4 or not i + used <= k <= self.end for t, k in zip(table, targets)) \
                or not i + used <= default <= self.end:
            return False
        if slot is not None and not self.frame_op(slot):
            self.step(slot)
        self.flush()
        x = self.c(self.val(rx))
        for r in (1, ri, rv):
            self.reg.pop(r, None)
        self.body.append('switch (%s) {' % x)
        order = []
        for k, t in enumerate(targets):
            if t != default and t not in order:
                order.append(t)
        for t in order + [default]:
            head = 'default:' if t == default else ' '.join('case %d:' % k for k, u in enumerate(targets) if u == t)
            stmt = ['goto', '@' + head, [], 'L%x' % (self.addr + 4 * t)]
            self.body.append(stmt)
            self.pending.setdefault(t, []).append((dict(self.reg), dict(self.freg), stmt))
        self.body.append('}')
        self.labels = True
        self.dead = True
        return used

    def label(self, t):
        """Join the paths arriving at instruction t; values that differ get a variable."""
        preds = self.pending.pop(t)
        states = [(p[0], p[2][2]) for p in preds]
        if not self.dead:
            states.append((self.reg, None))
        merged = {}
        for r in set().union(*[set(st[0]) for st in states]):
            vals = [st[0].get(r) for st in states]
            if all(v == vals[0] for v in vals):
                merged[r] = vals[0]
            elif any(v is not None and v[0] in ('hi', 'sp') for v in vals) \
                    or (any(v is None for v in vals) and r not in SAVED):
                continue
            elif r == V0 or r == 3 or r in SAVED or 4 <= r <= 11:
                # (a saved register some paths never set is a variable they leave unset)
                self.nname += 1
                name = 'v%d' % self.nname
                self.temps.append(('int', name))
                for (regs, assigns), v in zip(states, vals):
                    if v is not None:
                        (self.body if assigns is None else assigns).append('%s = %s' % (name, self.c(v)))
                merged[r] = self.expr(name, False)
        fstates = [(p[1], p[2][2]) for p in preds] + ([] if self.dead else [(self.freg, None)])
        fmerged = {}
        for r in set.intersection(*[set(st[0]) for st in fstates]):
            vals = [st[0][r] for st in fstates]
            if all(v == vals[0] for v in vals):
                fmerged[r] = vals[0]
            elif r < 20 and not any(v[0] in ('ibits', 'fint', 'fcall') for v in vals):
                # a float set on each way here: one variable
                self.nname += 1
                name = 'w%d' % self.nname
                self.temps.append(('float', name))
                for (regs, assigns), v in zip(fstates, vals):
                    (self.body if assigns is None else assigns).append('%s = %s' % (name, self.c(v)))
                fmerged[r] = self.expr(name, False)
        self.freg = fmerged
        self.reg = merged
        self.dead = False
        self.last_call = None
        self.body.append(('label', 'L%x' % (self.addr + 4 * t)))

    def block(self, i, end):
        w = self.w
        while i < end:
            if i in self.pending:
                self.label(i)
            elif self.dead:
                if w[i] == 0:          # padding in front of an aligned branch target
                    i += 1
                    continue
                if self.enter_loop(i, end):
                    i = self.heads[i] + 2
                    continue
                raise Skip('code no path reaches')
            if i in self.heads and i not in self.inloop:
                j = self.heads[i]
                if j + 2 > end:
                    raise Skip('loop crosses a block')
                self.loop(i, j)
                i = j + 2
                continue
            op = w[i]
            top = op >> 26
            if i in self.continues:
                if op >> 16 == 0x1000:
                    if not self.frame_op(w[i + 1]):
                        self.step(w[i + 1])
                    self.flush()
                    self.body.append('continue')
                    self.dead = True
                else:
                    self.flush()
                    pos, neg, runs_on_pos = self.cond(op)
                    if not self.frame_op(w[i + 1]):
                        self.step(w[i + 1])
                    self.flush()
                    self.body.append(('if', neg if runs_on_pos else pos, ['continue'], None, None))
                i += 2
                continue
            if op >> 16 == 0x1000:                       # b: unconditional
                t = i + 1 + s16(op)
                if not i + 2 <= t <= self.end:
                    raise Skip('branch is not a forward skip')
                if not self.frame_op(w[i + 1]):
                    self.step(w[i + 1])
                h = i + 2
                while h < t and w[h] == 0:
                    h += 1
                if h in self.heads and h not in self.inloop and h < t <= self.heads[h] < end - 1:
                    # a jump over the body to the test at its foot: a loop tested at the top
                    self.loop(h, self.heads[h], t)
                    i = self.heads[h] + 2
                    continue
                self.jump(t, None)
                self.dead = True
                i += 2
                continue
            if op == 0x03e00008:
                raise Skip('return in the middle')
            if i in self.asm_runs() and not (set(range(i + 1, self.asm_runs()[i])) & set(self.pending)):
                i = self.asm_run(i, self.asm_runs()[i])
                continue
            if self.frame_op(op):
                i += 1
                continue
            if top == 0 and op & 63 in (0x3e, 0x3f) and op >> 21 == 0 \
                    and self.reg.get(op >> 16 & 31, ('',))[0] == 'shl32':
                try:
                    self.bitfield(self.reg[op >> 16 & 31][1], op, self.reg[op >> 16 & 31][2])
                except Skip:
                    self.step(op)                # not a pair after all: a 64-bit shift of its own
                i += 1
                continue
            if top == 0 and op & 63 == 0x3c and op >> 21 == 0:
                j = i + 1 if i + 1 < self.end else (self.end + 1 if i + 1 == self.end and end == self.end else None)
                if j is None or j >= len(w) or w[j] >> 26 or w[j] & 63 not in (0x3e, 0x3f):
                    self.step(op)                # its pair comes later
                    i += 1
                    continue
                try:
                    self.bitfield(op, w[j])
                except Skip:
                    self.step(op)
                    i += 1
                    continue
                if j > self.end:
                    self.delay_done = True
                i += 2 if j == i + 1 else 1
                continue
            if top == 3 or (top == 0 and op & 0xfc1fffff == 0x0000f809):
                self.call(op, w[i + 1])
                i += 2
                continue
            if top in (4, 5, 6, 7) or (top == 1 and (op >> 16 & 31) in (0, 1)) \
                    or (top == 0x11 and (op >> 21 & 31) == 8 and (op >> 16 & 31) in (0, 1)):
                t = i + 1 + s16(op)
                if not i + 2 <= t <= self.end:
                    raise Skip('branch is not a forward skip')
                self.flush()
                pos, neg, runs_on_pos = self.cond(op)
                run, skip = (pos, neg) if runs_on_pos else (neg, pos)   # block runs when not taken
                if not self.frame_op(w[i + 1]):
                    self.step(w[i + 1])
                inner = [h for h, j in self.heads.items()
                         if i + 2 < h < t <= j and j + 2 <= end and h not in self.inloop]
                if len(inner) == 1 and t not in self.pending:
                    # the branch goes to the test of a loop further on: what it skips is an
                    # early exit, and the loop's own jump to its test was folded into it
                    h = inner[0]
                    state = dict(self.reg), dict(self.freg)
                    outer, self.body = self.body, []
                    self.block(i + 2, h)
                    if not self.dead:
                        raise Skip('early exit runs into the loop')
                    guard, self.body = self.body, outer
                    self.body.append(('if', run, guard, None, skip))
                    (self.reg, self.freg), self.dead = state, False
                    self.loop(h, self.heads[h], t)
                    i = self.heads[h] + 2
                    continue
                if t > end or any(i + 2 <= p < t and any(i + 2 > q for q in [p]) for p in ()) \
                        or any(i + 2 < p < t for p in self.pending):
                    # leaves the enclosing block, or a label sits inside the would-be block
                    self.jump(t, skip)
                    i += 2
                    continue
                before, fbefore = dict(self.reg), dict(self.freg)
                outer = self.body
                # `b` closing the block means there is an else branch behind it
                t2 = None
                bpos = t - 2
                if w[t - 1] == 0 and t - 3 >= i + 2 and w[t - 3] >> 16 == 0x1000:
                    bpos = t - 3       # `b`, its delay slot, then alignment padding
                if bpos >= i + 2 and w[bpos] >> 16 == 0x1000:
                    t2 = bpos + 1 + s16(w[bpos])
                    if t2 < t and bpos in self.heads.values():
                        t2 = None      # the closing `b` is a loop's way back, not the end of an arm
                    elif t2 > self.end or t2 < t:
                        raise Skip('branch is not a forward skip')
                    if t2 is not None and t2 > end:
                        t2 = None      # the closing `b` leaves the block: it becomes a goto
                self.body = a_body = []
                self.block(i + 2, bpos if t2 is not None else t)
                if t2 is not None and not self.frame_op(w[bpos + 1]):
                    self.step(w[bpos + 1])
                a_reg, a_freg, a_dead = self.reg, self.freg, self.dead
                self.dead = False
                b_body = []
                self.reg, self.freg = dict(before), dict(fbefore)
                if t2 is not None:
                    self.body = b_body
                    self.block(t, t2)
                b_reg, b_freg = self.reg, self.freg
                self.body = outer
                if a_dead and self.dead:
                    raise Skip('both arms leave')
                if a_dead or self.dead:
                    # only one arm falls through: its state simply continues
                    self.reg, self.freg = (b_reg, b_freg) if a_dead else (a_reg, a_freg)
                    self.dead = False
                    if a_body and b_body:
                        outer.append(('if', run, a_body, b_body, skip))
                    elif a_body:
                        outer.append(('if', run, a_body, None, skip))
                    elif b_body:
                        outer.append(('if', skip, b_body, None, run))
                    self.last_call = None
                    i = t2 if t2 is not None else t
                    continue
                merged = {}
                pre = []
                for r in set(a_reg) | set(b_reg):
                    va, vb = a_reg.get(r), b_reg.get(r)
                    if va == vb:
                        merged[r] = va
                    elif (va is not None and va[0] in ('hi', 'sp', 'shl32')) or (vb is not None and vb[0] in ('hi', 'sp', 'shl32')):
                        continue
                    elif va is None or vb is None:
                        if r not in SAVED:
                            continue
                        # a saved register one arm never set: a variable that arm leaves unset
                        self.nname += 1
                        name = 'v%d' % self.nname
                        self.temps.append(('int', name))
                        (a_body if vb is None else b_body if t2 is not None else pre).append(
                            '%s = %s' % (name, self.c(va if vb is None else vb)))
                        merged[r] = self.expr(name, False)
                    elif (t2 is None and vb[0] == 'arg'
                          and not any(o != r and b_reg.get(o) == vb for o in b_reg)):
                        a_body.append('a%d = %s' % (vb[1], self.c(va)))
                        self.c(vb)
                        merged[r] = vb
                    elif 2 <= r <= 25:
                        self.nname += 1
                        name = 'v%d' % self.nname
                        self.temps.append(('int', name))
                        # hoist: a value an arm leaves alone was set before the test
                        a_to = pre if self.hoist and va is before.get(r) else a_body
                        b_to = pre if t2 is None or (self.hoist and vb is before.get(r)) else b_body
                        if a_to is pre and b_to is pre:
                            b_to = b_body
                        a_to.append('%s = %s' % (name, self.c(va)))
                        b_to.append('%s = %s' % (name, self.c(vb)))
                        merged[r] = self.expr(name, False)
                self.reg = merged
                fmerged = {r: v for r, v in a_freg.items() if b_freg.get(r) == v}
                for r in set(a_freg) & set(b_freg):
                    va, vb = a_freg[r], b_freg[r]
                    if va == vb or va[0] in ('ibits', 'fint') or vb[0] in ('ibits', 'fint'):
                        continue
                    self.nname += 1          # a float both arms set: one variable
                    name = 'w%d' % self.nname
                    self.temps.append(('float', name))
                    a_to = pre if self.hoist and va is fbefore.get(r) else a_body
                    b_to = pre if t2 is None or (self.hoist and vb is fbefore.get(r)) else b_body
                    if a_to is pre and b_to is pre:
                        b_to = b_body
                    a_to.append('%s = %s' % (name, self.c(va)))
                    b_to.append('%s = %s' % (name, self.c(vb)))
                    fmerged[r] = self.expr(name, False)
                self.freg = fmerged
                outer.extend(pre)
                if a_body and b_body:
                    outer.append(('if', run, a_body, b_body, skip))
                elif a_body:
                    outer.append(('if', run, a_body, None, skip))
                elif b_body:
                    outer.append(('if', skip, b_body, None, run))
                else:
                    raise Skip('empty conditional block')
                self.last_call = None
                i = t2 if t2 is not None else t
                continue
            if top == 0x0b and (op >> 16 & 31) == 1 and i + 10 <= self.end:
                used = self.switch(i)
                if used:
                    i += used
                    continue
            if top in (2, 0x14, 0x15, 0x16, 0x17) or (top == 0 and op & 63 == 8):
                raise Skip('jump')
            self.step(op)
            i += 1

    def run(self):
        w = self.w
        if len(w) < 2 or w[-2] != 0x03e00008:
            raise Skip('does not end in jr ra')
        self.end = len(w) - 2
        self.heads = {}
        self.continues = set()
        for k, op in enumerate(w[:self.end]):
            top = op >> 26
            if (top in (4, 5, 6, 7) or (top == 1 and (op >> 16 & 31) in (0, 1))
                    or (top == 0x11 and (op >> 21 & 31) == 8)) and s16(op) < 0:
                h = k + 1 + s16(op)
                if h < 0:
                    raise Skip('loop with two back edges')
                if h in self.heads:
                    self.continues.add(self.heads[h])     # an earlier way back to the top: `continue`
                self.heads[h] = k
        for k in self.continues:
            if w[self.heads[k + 1 + s16(w[k])]] >> 16 != 0x1000:
                # in a loop with a test at its foot, `continue` would go to the test
                raise Skip('loop with two back edges')
        self.block(0, self.end)
        if self.end in self.pending:
            self.label(self.end)
        if self.pending or self.dead:
            raise Skip('branch into the epilogue')
        if not self.frame_op(w[-1]) and not self.delay_done:
            self.step(w[-1])
        v = self.reg.get(V0)
        if v is not None and v[0] == 'call' and id(v[1]) in self.floatrefs:
            v = None                             # that call returned a float, not this
        if v is not None and not (v[0] == 'call' and (v[1][0] is not self.top or (
                v[1] is self.last_call and v[1][1] == len(self.top) - 1))):
            # (a result left over from a call inside a loop or branch is not the return value)
            if v[0] == 'hi' and 0 in self.freg and not self.ncall:
                self.ret = ('float', self.c(self.freg[0]))
            elif v[0] == 'hi' and 0x00100000 <= v[1] < 0x00420000:
                raise Skip('returns half an address')
            else:
                self.ret = ('int', self.c(v))
        elif v is None and not self.ncall and 0 in self.freg:
            self.ret = ('float', self.c(self.freg[0]))
        elif self.fcalls and self.ncall and self.freg.get(0, ('',))[0] == 'expr':
            self.ret = ('float', self.c(self.freg[0]))   # computed after the last call: the result
        if self.fret:
            # the reading where $f0, which every path here set, is the result and $v0 a leftover
            f0 = self.freg.get(0)
            if self.ncall or f0 is None or f0[0] != 'expr' or (self.ret and self.ret[0] == 'float'):
                raise Skip('no float result beside the int one')
            name = self.c(f0)
            if not re.fullmatch(r'w\d+', name):
                raise Skip('no float result beside the int one')
            self.ret = ('float', name)
        def clean(lst):
            out = []
            for it in lst:
                if it == '':
                    continue
                if isinstance(it, tuple) and it[0] == 'if':
                    it = ('if', it[1], clean(it[2]), clean(it[3]) if it[3] else None, it[4])
                    if not it[2] and not it[3]:
                        continue
                    if not it[2]:
                        if not it[4]:
                            raise Skip('empty conditional block')
                        it = ('if', it[4], it[3], None, it[1])
                out.append(it)
            return out
        self.top = self.tidy(self.top)
        if self.index:
            self.top = self.indexify(self.top)
        if self.while_loops:
            if not self.heads:
                raise Skip('no loop to rewrite')
            self.top = self.whileify(self.top)
        if self.inline_calls:
            if self.labels or self.heads:
                raise Skip('inlined calls with gotos or loops')
            self.top = clean(self.top)
        self.text = self.render()
        self.alts = []
        if self.ret and self.ret[0] == 'int' and re.fullmatch(r'v\d+', self.ret[1]):
            for flip in (False, True, 'else'):
                alt = self.returns(self.top, self.ret[1], flip)
                if alt is not None:
                    text = self.render(alt, ret=False)
                    if text != self.text and text not in [a[0] for a in self.alts]:
                        self.alts.append((text, self.proto))
            # the simplest shape of all: one condition choosing between two values
            if len(self.top) >= 2 and isinstance(self.top[-1], tuple) and self.top[-1][0] == 'if' \
                    and not self.top[-1][3] and len(self.top[-1][2]) == 1 and isinstance(self.top[-2], str) \
                    and isinstance(self.top[-1][2][0], str) \
                    and self.top[-2].startswith(self.ret[1] + ' = ') and self.top[-1][2][0].startswith(self.ret[1] + ' = '):
                a = self.top[-1][2][0].split(' = ', 1)[1]
                b = self.top[-2].split(' = ', 1)[1]
                text = self.render(self.top[:-2] + ['return (%s) ? %s : %s' % (self.top[-1][1], a, b)], ret=False)
                self.alts.append((text, self.proto))
        if self.ret and self.ret[0] == 'int' and self.top and not re.fullmatch(r'v\d+|-?\w+', self.ret[1]):
            keep, self.ret = self.ret, None      # v0 may just be a leftover, not a result
            self.alts.append((self.render(), self.proto))
            self.ret = keep
            self.render()
        if self.ret and self.ret[0] == 'float' and self.top:
            keep, self.ret = self.ret, None      # f0 may just be a leftover, not a result
            self.alts.append((self.render(), self.proto))
            self.ret = keep
            self.render()
        if self.eager and self.top:
            alt = self.copyify(self.top)
            if alt is not None:
                # several members loaded, then stored in the same order: one struct assigned
                for ret in ((self.ret, None) if self.ret else (None,)):
                    keep, kept = self.ret, self.proto
                    self.ret = ret
                    text = self.render(alt)
                    if not any(re.search(r'\b%s\b' % t, text.split('{', 1)[1].replace('float %s;' % t, '')
                                         .replace('int %s;' % t, '')) for t in self.copied):
                        self.alts.append((text, self.proto))
                    self.ret, self.proto = keep, kept
        return self

    def copyify(self, top):
        """top with runs of `t = member; ... ; member = t; ...` as struct assignments, or None."""
        self.copied = set()
        def loc(text):
            m = re.fullmatch(r'FIELD\((float|int), (.*), (0x[0-9a-f]+|\d+)\)', text)
            if m:
                return m.group(1), m.group(2), int(m.group(3), 0)
            m = re.fullmatch(r'D_([0-9a-f]{8})', text)
            if m and self.externs.get(int(m.group(1), 16)) in ('float', 'int'):
                return self.externs[int(m.group(1), 16)], None, int(m.group(1), 16)
            return None
        def run(locs):
            return all(l[0] == locs[0][0] and l[1] == locs[0][1] and l[2] == locs[0][2] + 4 * i
                       for i, l in enumerate(locs))
        def place(l, n):
            base, off = ('&D_%08x' % l[2], 0) if l[1] is None else (l[1], l[2])
            return 'FIELD(struct V%s%d, %s, %s)' % ('F' if l[0] == 'float' else 'I', n, base, num(off))
        def fn(lst):
            out, i = [], 0
            while i < len(lst):
                loads = []
                while i + len(loads) < len(lst) and isinstance(lst[i + len(loads)], str):
                    m = re.fullmatch(r'(t\d+) = (.+)', lst[i + len(loads)])
                    l = loc(m.group(2)) if m else None
                    if not l:
                        break
                    loads.append((m.group(1), l))
                n, done = len(loads), False
                for k in range(min(n, 4), 1, -1):
                    grp, stores = loads[n - k:], []
                    for j in range(k):
                        st = lst[i + n + j] if i + n + j < len(lst) else None
                        m = re.fullmatch(r'(.+) = (t\d+)', st) if isinstance(st, str) else None
                        l = loc(m.group(1)) if m else None
                        if not l or m.group(2) != grp[j][0]:
                            break
                        stores.append(l)
                    if len(stores) == k and run([g[1] for g in grp]) and run(stores) and stores[0][0] == grp[0][1][0]:
                        out.extend(lst[i:i + n - k])
                        out.append('%s = %s' % (place(stores[0], k), place(grp[0][1], k)))
                        self.copied |= {g[0] for g in grp}
                        i += n + k
                        done = True
                        break
                if not done:
                    out.append(lst[i])
                    i += 1
            return out
        new = self.walk(top, fn)
        return new if self.copied else None

    def walk(self, lst, fn):
        """lst with fn applied to every statement list in the tree, innermost first."""
        out = []
        for it in lst:
            if isinstance(it, tuple) and it[0] == 'if':
                it = ('if', it[1], self.walk(it[2], fn), self.walk(it[3], fn) if it[3] else None, it[4])
            elif isinstance(it, tuple) and it[0] in ('do', 'while'):
                it = (it[0], self.walk(it[1], fn), it[2])
            out.append(it)
        return fn(out)

    def texts(self, lst, acc):
        for it in lst:
            if isinstance(it, str):
                acc.append(it)
            elif isinstance(it, list):
                acc.extend(it[2])
                acc.append(it[1] or '')
            elif it[0] == 'if':
                acc.append(it[1])
                self.texts(it[2], acc)
                if it[3]:
                    self.texts(it[3], acc)
            elif it[0] in ('do', 'while'):
                acc.append(it[2])
                self.texts(it[1], acc)
        return acc

    def tidy(self, top):
        """Drop variables that are written and never read, and assignments of x to x."""
        for _ in range(8):
            all_text = self.texts(top, []) + ([self.ret[1]] if self.ret else [])
            dead = set()
            for typ, name in self.temps:
                if name[0] in 'rs':
                    continue
                uses = sum(len(re.findall(r'\b%s\b' % name, t)) for t in all_text)
                writes = sum(1 for t in all_text if t.startswith(name + ' = '))
                if writes and uses == writes:
                    dead.add(name)
            def fn(lst):
                out = []
                for it in lst:
                    if isinstance(it, str):
                        m = re.match(r'(\w+) = (.*)$', it)
                        if m and (m.group(1) in dead or m.group(1) == m.group(2)):
                            if 'f_' in m.group(2) or '->v' in m.group(2) or '(*)' in m.group(2):
                                out.append(m.group(2))
                            continue
                    elif isinstance(it, list):
                        it[2][:] = [a for a in it[2] if a.split(' = ')[0] not in dead
                                    and a.split(' = ')[0] != a.split(' = ', 1)[1]]
                    elif it[0] == 'if' and not it[2] and not it[3]:
                        continue
                    out.append(it)
                return out
            new = self.walk(top, fn)
            if new == top and not dead:
                break
            top = new
        return top

    def subst(self, lst, pat, new):
        """lst with every whole-word pat replaced by new, in statements and conditions."""
        f = lambda t: re.sub(r'\b%s\b' % pat, lambda m: new, t) if isinstance(t, str) else t
        out = []
        for it in lst:
            if isinstance(it, str):
                out.append(f(it))
            elif isinstance(it, list):
                out.append([it[0], f(it[1]), [f(a) for a in it[2]]] + it[3:])
            elif it[0] == 'if':
                out.append(('if', f(it[1]), self.subst(it[2], pat, new),
                            self.subst(it[3], pat, new) if it[3] else None, it[4]))
            elif it[0] in ('do', 'while'):
                out.append((it[0], self.subst(it[1], pat, new), f(it[2])))
            elif it[0] == 'seq':
                out.append(('seq', self.subst(it[1], pat, new)))
            else:
                out.append(it)
        return out

    def indexify(self, top):
        """A pointer stepped alongside a counter becomes base + counter * stride."""
        hit = []
        def fn(lst):
            for k, it in enumerate(lst):
                if not (isinstance(it, tuple) and it[0] == 'do'):
                    continue
                body = it[1]
                steps = {}
                for st in body:
                    m = re.match(r'(\w+) = (\w+) \+ (0x[0-9a-f]+|\d+)$', st) if isinstance(st, str) else None
                    if m and m.group(1) == m.group(2):
                        steps[m.group(1)] = int(m.group(3), 0)
                inits = {}
                for st in lst[:k]:
                    m = re.match(r'(\w+) = (.*)$', st) if isinstance(st, str) else None
                    if m:
                        inits[m.group(1)] = m.group(2)
                ctr = [v for v, n in steps.items() if n == 1 and inits.get(v) == '0']
                ptrs = [v for v, n in steps.items() if n != 1 and v in inits and v[0] == 'l']
                if len(ctr) != 1 or not ptrs:
                    continue
                for ptr in ptrs:
                    if re.search(r'\b%s\b' % ptr, inits[ptr]) or re.search(r'\b%s\b' % ptr, it[2]):
                        continue
                    drop = lambda st: isinstance(st, str) and (
                        st.startswith(ptr + ' = ') or re.match(r'\w+ = %s$' % ptr, st))
                    body = [st for st in body if not drop(st)]
                    body = self.subst(body, ptr, '(%s + %s * %s)' % (inits[ptr], ctr[0], hex(steps[ptr])))
                    lst = [st for st in lst[:k] if not drop(st)] + [('do', body, it[2])] \
                        + [st for st in lst[k + 1:] if not drop(st)]
                    hit.append(ptr)
                    return fn(lst)
            return lst
        top = self.walk(top, fn)
        if not hit:
            raise Skip('no stepped pointer')
        gone = lambda st: isinstance(st, str) and any(re.match(r'\w+ = %s$' % p, st) for p in hit)
        top = self.walk(top, lambda lst: [st for st in lst if not gone(st)])
        if any(re.search(r'\b%s\b' % p, t) for p in hit for t in self.texts(top, [])):
            raise Skip('stepped pointer used outside its loop')
        self.temps = [t for t in self.temps if t[1] not in hit]
        return top

    def whileify(self, top):
        """if (guard) { init; do { body } while (c); }  ->  init; if (c) { do { body } while (c); }

        This is what a `for` or `while` loop looks like once the compiler has rotated it:
        the guard is the loop's own test, on the loop variable. Rotation is off in the
        flags (most of retail's loops jump to a test at the foot instead), so the rotated
        form is spelled out here; it compiles the same whichever way that option is set.
        """
        def fn(lst):
            out = []
            for it in lst:
                if isinstance(it, tuple) and it[0] == 'if' and not it[3] and it[2] \
                        and isinstance(it[2][-1], tuple) and it[2][-1][0] == 'do' \
                        and all(isinstance(x, str) for x in it[2][:-1]):
                    out.extend(it[2][:-1])
                    out.append(('if', it[2][-1][2], [it[2][-1]], None, None))
                else:
                    out.append(it)
            return out
        return self.walk(top, fn)

    def returns(self, lst, var, flip):
        """lst rewritten so that each path returns instead of assigning var, or None."""
        if not lst:
            return None
        last = lst[-1]
        m = re.match(r'(\w+) = (.*)$', last) if isinstance(last, str) else None
        if m and m.group(1) == var:
            if re.fullmatch(r'v\d+', m.group(2)):
                inner = self.returns(lst[:-1], m.group(2), flip)
                if inner is not None:
                    return inner
            return lst[:-1] + ['return ' + m.group(2)]
        if isinstance(last, tuple) and last[0] == 'label' and len(lst) >= 2:
            # every goto to the final label carrying an assignment becomes a return
            fall = lst[-2]
            m = re.match(r'(\w+) = (.*)$', fall) if isinstance(fall, str) else None
            if not m or m.group(1) != var:
                return None
            def fix(items):
                out = []
                for it in items:
                    if isinstance(it, list) and it[3] == last[1]:
                        vals = [a.split(' = ', 1)[1] for a in it[2] if a.startswith(var + ' = ')]
                        if len(vals) != 1:
                            raise Skip('goto without the result')
                        rest = [a for a in it[2] if not a.startswith(var + ' = ')]
                        if it[1] and it[1][0] == '@':
                            rest = rest + ['return ' + vals[0]]
                            out.append(('seq', ['%s %s' % (it[1][1:], rest[0])] + rest[1:]))
                            continue
                        out.append(('if', it[1], rest + ['return ' + vals[0]], None, None) if it[1]
                                   else ('seq', rest + ['return ' + vals[0]]))
                    elif isinstance(it, tuple) and it[0] == 'if':
                        out.append(('if', it[1], fix(it[2]), fix(it[3]) if it[3] else None, it[4]))
                    elif isinstance(it, tuple) and it[0] in ('do', 'while'):
                        out.append((it[0], fix(it[1]), it[2]))
                    else:
                        out.append(it)
                return out
            try:
                return fix(lst[:-2]) + ['return ' + m.group(2)]
            except Skip:
                return None
        if isinstance(last, tuple) and last[0] == 'if':
            a = self.returns(last[2], var, flip)
            if a is None:
                return None
            if last[3]:
                b = self.returns(last[3], var, flip)
                if b is None:
                    return None
                if flip == 'else':
                    return lst[:-1] + [('if', last[1], a, b, last[4])]
                if flip and last[4]:
                    return lst[:-1] + [('if', last[4], b, None, last[1])] + a
                return lst[:-1] + [('if', last[1], a, None, last[4])] + b
            pre = lst[-2] if len(lst) >= 2 else None
            m = re.match(r'(\w+) = (.*)$', pre) if isinstance(pre, str) else None
            if m and m.group(1) == var:
                if flip and last[4]:
                    return lst[:-2] + [('if', last[4], ['return ' + m.group(2)], None, last[1])] + a
                return lst[:-2] + [('if', last[1], a, None, last[4]), 'return ' + m.group(2)]
        return None

    def render(self, top=None, ret=True):
        if top is None:
            top = self.top
        def stmts(lst):
            out = []
            for s in lst:
                if isinstance(s, str):
                    if s:
                        out.append(s if s == '}' or s.startswith('switch (') else s + ';')
                elif isinstance(s, list):
                    inner = ' '.join(a + ';' for a in s[2]) + (' ' if s[2] else '') + 'goto %s;' % s[3]
                    out.append('%s %s' % (s[1][1:], inner) if s[1] and s[1][0] == '@' else
                               'if (%s) { %s }' % (s[1], inner) if s[1] else inner)
                elif s[0] == 'do':
                    out.append('do { %s } while (%s);' % (' '.join(stmts(s[1])), s[2]))
                elif s[0] == 'while':
                    out.append('while (%s) { %s }' % (s[2], ' '.join(stmts(s[1]))))
                elif s[0] == 'seq':
                    out.extend(a + ';' for a in s[1])
                elif s[0] == 'label':
                    out.append('%s: ;' % s[1])
                elif isinstance(s, tuple):
                    out.append('if (%s) { %s }' % (s[1], ' '.join(stmts(s[2]))) +
                               (' else { %s }' % ' '.join(stmts(s[3])) if s[3] else ''))
                else:
                    out.append(s + ';')
            return out
        body = stmts(top)
        for off, name in list(self.slots.items()):
            if name is None and self.agg_base(off) == off:
                # an array as long as what was touched; untouched, as far as the next one
                after = [x for x in self.aggs if x > off]
                ext = self.aggext.get(off) or ((after[0] - off) if after else 16)
                types = self.aggtyp.get(off, set())
                elem, n = ('__int128', 16) if '__int128' in types else ('float', 4) if types == {'float'} else ('int', 4)
                self.slots[off] = 's%x' % off
                self.temps.append((elem, 's%x[%d]' % (off, (ext + n - 1) // n)))
            elif name is None:
                self.local(off, 'int')
        body = [re.sub(r'@([0-9a-f]+)@', lambda m: self.slots[int(m.group(1), 16)], b) for b in body]
        if self.outgoing:
            raise Skip('stack store no call uses')
        if self.temps:
            used = ' '.join(body)
            if WIDE.search(used):
                # a variable given a 64-bit value is 64 bits wide, and so is what is computed from it
                wide, grew = set(), True
                assigns = re.findall(r'\b([a-z]\d+) = ([^;]*);', used)
                while grew:
                    grew = False
                    for name, e in assigns:
                        if name not in wide and (WIDE.search(e) or (wide and not COMPARE.search(e) and
                                                 re.search(r'\b(%s)\b' % '|'.join(wide), e))):
                            wide.add(name)
                            grew = True
                self.temps = [('long' if n in wide and t == 'int' else t, n) for t, n in self.temps]
            decl = ['%s %s;' % t for t in self.temps if re.search(r'\b%s\b' % t[1].split('[')[0], used)]
            if decl:
                body.insert(0, ' '.join(decl))
        if self.ret and ret:
            body.append('return %s;' % self.ret[1])
        nargs = max(self.used) + 1 if self.used else 0
        params = ['%s a%d' % ({0xff: 'unsigned char', 0xffff: 'unsigned short'}.get(self.argtype.get(i), 'int'), i)
                  for i in range(nargs)]
        params += ['float f%d' % i for i in range(max(self.fused) + 1 if self.fused else 0)]
        sig = '%s f_%08x(%s)' % (self.ret[0] if self.ret else 'void', self.addr, ', '.join(params) or 'void')
        self.proto = sig + ';'
        text = '%s { %s }' % (sig, ' '.join(body))
        if not self.ret:
            # it calls itself and returns nothing: the call has no result to keep
            me = 'f_%08x(' % self.addr
            for m in set(re.findall(r'\b(r\d+) = %s' % re.escape(me), text)):
                if len(re.findall(r'\b%s\b' % m, text)) == 2:
                    text = text.replace('int %s; ' % m, '', 1).replace('%s = %s' % (m, me), me, 1)
        if self.fnptr:
            text = text.replace('(*)(%s)', '(*)(...)' if self.cpp else '(*)()')
        return text

def hand_written():
    """Addresses already defined by a source outside src/auto; those are left alone."""
    out = set()
    for p in glob.glob(os.path.join(rs.ROOT, 'src', '**', '*.c*'), recursive=True):
        if os.sep + 'auto' + os.sep in p:
            continue
        text = open(p).read()
        for m in re.finditer(r'^[A-Za-z_][\w \*]*\bf_([0-9a-fA-F]{8})\s*\([^;{]*\)\s*\{', text, re.M):
            out.add(int(m.group(1), 16))
        # C++ names tied to an address; a B... class is a base that is only declared there
        for m in re.finditer(r'^//@ (?!__dt__\d+B)\S+ = f_([0-9a-fA-F]{8})', text, re.M):
            out.add(int(m.group(1), 16))
        for m in re.finditer(r'^[A-Z_]+\(f_([0-9a-fA-F]{8})\b', text, re.M):   # one-line macro definitions
            out.add(int(m.group(1), 16))
    return out

SIZES = {'char': 1, 'signed char': 1, 'unsigned char': 1, 'short': 2, 'unsigned short': 2, 'int': 4,
         'unsigned int': 4, 'float': 4, 'long': 8, '__int128': 16}
HEADER_LINE = re.compile(r'^([\w ]+?) (f_[0-9a-f]{8})\(([^)]*)\) \{', re.M)


def typed(text, locals_too=False, bases=False):
    """The same draft with each pointer given a struct of its own, or None.

    `FIELD(T, a0, off)` says where a member is but not that two accesses are the same
    member of one object, and the compiler treats the two differently (it keeps the
    address of a FIELD it uses twice in a register; a member's it does not). Here every
    offset read or written through a parameter becomes a member of `struct S_<fn>_<name>`,
    and with locals_too the same is done for local variables used as pointers.
    """
    m = HEADER_LINE.search(text)
    if not m:
        return None
    head = text[:m.start()]                      # structs an earlier pass put in front
    params = [p.strip() for p in m.group(3).split(',')]
    body = text[m.end():]
    names = [(k, p.split()[-1]) for k, p in enumerate(params) if re.match(r'int a\d$', p)]
    if m.group(2) + '(' in body:
        names = []                               # it calls itself: the parameters keep the type the call passes
    if locals_too:
        names += [(None, n) for n in re.findall(r'\bint ([ltrv]\d+);', body)]
    structs = []
    for k, name in names:
        access = r'(?<![A-Z])FIELD\(([\w ]+), %s, (0x[0-9a-f]+|\d+)\)' % name
        members = {}
        for typ, off in re.findall(access, body):
            off = int(off, 0)
            if typ in SIZES and off % min(SIZES[typ], 4) == 0:
                old = members.get(off)
                if old is None or (SIZES[old] == SIZES[typ] and typ.startswith('unsigned')):
                    members[off] = typ
        if not members:
            continue
        tag = 'S_%s_%s' % (m.group(2)[2:], name)
        decl, end = [], 0
        for off in sorted(members):
            typ = members[off]
            if off < end:
                del members[off]                 # overlaps the one before: stays a FIELD
                continue
            if off > end:
                decl.append('char p%x[%d];' % (end, off - end))
            decl.append('%s m%x;' % (typ, off))
            end = off + SIZES[typ]
        def member(mm):
            typ, off = mm.group(1), int(mm.group(2), 0)
            store = body[mm.end():mm.end() + 3] == ' = ' and body[mm.end():mm.end() + 4] != ' == '
            if off in members and (typ == members[off] or (store and SIZES.get(typ) == SIZES[members[off]] and 'float' not in (typ, members[off]))):
                return '%s->m%x' % (name, off)
            return mm.group(0)
        body = re.sub(access, member, body)
        # what is assigned to it is cast to the struct; every other use of it is as a number
        body = re.sub(r'\b%s = ([^;]*);' % name, lambda a: '%s @= (%s);' % (name, a.group(1)), body)
        body = re.sub(r'\b%s\b(?!->| @=)' % name, '(int)%s' % name, body)
        body = body.replace('%s @= (' % name, '%s = (struct %s*)(' % (name, tag))
        if k is None:
            body = body.replace('int (int)%s;' % name, 'struct %s* %s;' % (tag, name), 1)
        else:
            params[k] = 'struct %s* %s' % (tag, name)
        # v = p; if (p != 0) { v = p + K; }  is a cast to the base class that sits at K:
        # the struct is cut there into two bases, and the cast is written as one
        cast = re.search(r'\b(\w+) = \(int\)%s; if \(\(int\)%s != 0\) \{ \1 = \(int\)%s \+ (0x[0-9a-f]+|\d+); \}'
                         % (name, name, name), body)
        cut = int(cast.group(2), 0) if cast else 0
        if bases and cast and cut % 4 == 0 and cut > 0 and not any(o < cut < o + SIZES[t] for o, t in members.items()):
            halves = []
            for lo, hi in ((0, cut), (cut, None)):
                part, end = [], lo
                for off in sorted(members):
                    if off < lo or (hi is not None and off >= hi):
                        continue
                    if off > end:
                        part.append('char p%x[%d];' % (end, off - end))
                    part.append('%s m%x;' % (members[off], off))
                    end = off + SIZES[members[off]]
                if hi is not None and end < hi:
                    part.append('char p%x[%d];' % (end, hi - end))
                halves.append(' '.join(part) or 'char p%x;' % lo)
            body = body.replace(cast.group(0), '%s = (int)(struct %s_B*)%s;' % (cast.group(1), tag, name))
            structs.append('struct %s_A { %s }; struct %s_B { %s }; struct %s : %s_A, %s_B {};'
                           % (tag, halves[0], tag, halves[1], tag, tag, tag))
            continue
        structs.append('struct %s { %s };' % (tag, ' '.join(decl)))
    if not structs:
        return None
    return head + '\n'.join(structs) + '\n%s %s(%s) {' % (m.group(1), m.group(2), ', '.join(params)) + body


def respell(text, fields):
    """The draft with `(x ^ K) == 0` written `x == K`, and with fields low bitfield reads.

    Retail compares a bitfield with a constant by `xori; sltiu`, which is what `x == K`
    compiles to; the literal reading `(x ^ K) == 0` costs an instruction more. With
    fields, a byte masked with 2^w - 1 is read as the bitfield in its low w bits.
    """
    # the same between two variables: `(a ^ b) == 0` is `a == b`, kept as a value where it is tested again
    text = re.sub(r'\(\((\w+) \^ (\w+)\) == 0\) == 0', lambda m: '\x03%s == %s\x04' % m.groups(), text)
    # v = A; if (A == 0) { v = B; }  is  v = A || B  (and with != 0, A && B), for conditions
    def logic(m):
        if not re.search(r'[!=<>]=| [<>] ', m.group(2)) or not re.search(r'[!=<>]=| [<>] ', m.group(4)):
            return m.group(0)
        return '%s = (%s) %s (%s);' % (m.group(1), m.group(2), '||' if m.group(3) == '==' else '&&', m.group(4))
    text = re.sub(r'\b(v\d+) = ([^;{}]+); if \(\(\2\) (==|!=) 0\) \{ \1 = ([^;{}]+); \}', logic, text)
    # t = a < b; if (t != 0)  is  if (a < b): the compare went straight into the branch
    def direct(m):
        if not re.search(r'[!=<>]=| [<>] ', m.group(2)) or len(re.findall(r'\b%s\b' % m.group(1), text)) != 3:
            return m.group(0)
        return 'if ((%s) %s 0)' % (m.group(2), m.group(3))
    text = re.sub(r'\b(t\d+) = ([^;{}]+); if \(\1 (==|!=) 0\)', direct, text)
    # (a < b) != 0  is  a < b: tested as a value, the compare is first made in a register
    def plain(m):
        if not re.search(r' (?:[!=<>]=|[<>]) ', m.group(1)) or re.search(r' (?:&&|\|\|) ', m.group(1)):
            return m.group(0)
        return '(%s)' % m.group(1) if m.group(2) == '!=' else '(!(%s))' % m.group(1)
    text = re.sub(r'\(\(((?:[^()]|\((?:[^()]|\([^()]*\))*\))+)\) (==|!=) 0\)', plain, text)
    if fields:
        def low(m):
            k = int(m.group(3), 0)
            if k & (k + 1) or not 0 < k < 0xff:
                return m.group(0)
            return 'BITF0(unsigned char, %s, %s, %d)' % (m.group(1), m.group(2), k.bit_length())
        text = re.sub(r'\(FIELD\(unsigned char, ([^()]*), (0x[0-9a-f]+|\d+)\) & (0x[0-9a-f]+|\d+)\)', low, text)
    text = re.sub(r'\(((?:[^()]|\((?:[^()]|\([^()]*\))*\))+) \^ (0x[0-9a-f]+|\d+)\) (==|!=) 0', r'(\1 \3 \2)', text)
    return text.replace('\x03', '((').replace('\x04', ') == 0)')


def compound(text):
    """The draft with `t = x + y; x = t;` written `x += y;`, or None.

    Written out, the sum of a short member and a value is made in the other operand
    order; later readers of t read the member.
    """
    def one(m):
        t, lv, op, rhs = m.groups()
        if re.search(r'\b%s\b' % t, rhs):
            return m.group(0)
        return '%s %s= %s;' % (lv, op, rhs)
    out = re.sub(r'\b(t\d+) = ((?:FIELD\(%s\)|\w+->m[0-9a-f]+)) ([-+|&]) ([^;{}]+); \2 = \1;' % _nest(3), one, text)
    if out == text:
        return None
    for t, lv in re.findall(r'\b(t\d+) = ((?:FIELD\(%s\)|\w+->m[0-9a-f]+)) [-+|&] [^;{}]+; \2 = \1;' % _nest(3), text):
        if not re.search(r'\b%s = ' % t, out):
            out = re.sub(r'\(\((?:unsigned )?(?:short|char|int)\)%s\)|\b%s\b(?!;)' % (t, t), lv, out)
            if not re.search(r'\b%s\b(?!;)' % t, out):
                out = re.sub(r'\b[\w ]+ %s; ' % t, '', out, count=1)
    return out


def compound_cast(text):
    """compound() after two rewrites it can't see past: a byte or halfword read as unsigned
    and stored back signed (the same member), and a masked operand `(v & 0xff)` written as
    the cast `(unsigned char)v` that makes it. None when nothing changes.

    FIELD(unsigned char, p, 0x17) += (unsigned char)t1 adds in the order retail does;
    with the mask the operands come out swapped.
    """
    def same(m):
        return 't%s = FIELD(%s, %s) %s' % (m.group(1), m.group(2), m.group(3), m.group(4))
    pat = r'\b(t\d+) = FIELD\(unsigned (char|short), (%s)\) ([-+|&]) ([^;{}]+); FIELD\(\2, \3\) = \1;' % _nest(3)
    def fix(m):
        t, typ, where, op, rhs = m.groups()
        rhs = re.sub(r'^\((\w+) & 0x(ff|ffff)\)$', lambda k: '(unsigned %s)%s' % ('char' if k.group(2) == 'ff' else 'short', k.group(1)), rhs)
        return '%s = FIELD(unsigned %s, %s) %s %s; FIELD(unsigned %s, %s) = %s;' % (t, typ, where, op, rhs, typ, where, t)
    out = re.sub(pat, fix, text)
    if out == text:
        return None
    return compound(out)


def _nest(depth):
    """A regex for text with balanced parentheses nested up to depth levels."""
    inner = r'[^()]*'
    for _ in range(depth):
        inner = r'(?:[^()]|\(%s\))*' % inner
    return inner


_MUL_X = r'(\w+(?:\(%s\))?|\(%s\))' % (_nest(3), _nest(5))   # a name, a call like FIELD(...), or (...)


def mulify(text):
    """The draft with shift-and-add chains written as one multiplication, or None.

    `((i << 2) + i) << 2` is how the compiler multiplies by 20; written as `i * 20` the
    sum it belongs to comes out in retail's operand order.
    """
    out = text
    for _ in range(12):
        new = re.sub(r'\(%s << (\d+)\) ([-+]) \1(?![\w(])' % _MUL_X,
                     lambda m: '%s * %d' % (m.group(1), (1 << int(m.group(2))) + (1 if m.group(3) == '+' else -1)), out)
        new = re.sub(r'\(%s \* (\d+)\) << (\d+)' % _MUL_X,
                     lambda m: '%s * %d' % (m.group(1), int(m.group(2)) << int(m.group(3))), new)
        new = re.sub(r'\(%s \* (\d+)\) ([-+]) \1(?![\w(])' % _MUL_X,
                     lambda m: '%s * %d' % (m.group(1), int(m.group(2)) + (1 if m.group(3) == '+' else -1)), new)
        if new == out:
            break
        out = new
    return out if out != text else None


def ptrargs(text, protos=None):
    """The draft with addresses passed to calls as pointers, not ints, or None.

    `f(a0, a0 + 0x2b4)` sets up its arguments in the other order from
    `f(a0, (char*)a0 + 0x2b4)`: retail passed the address of a member, a pointer.
    """
    out = text
    calls = r'(?:\bf_[0-9a-f]{8}|->v\d+|\bg[if][ifp]*_[0-9a-f]{8})\('
    for m in reversed(list(re.finditer(calls, text))):
        try:
            args, end = _split_args(out, m.end())
        except Exception:
            continue
        if args is None:
            continue
        new = []
        for a in args:
            a = a.strip()
            a = re.sub(r'^\(?(\(int\))?([a-z]\d+) \+ (0x[0-9a-f]+|\d+)\)?$', r'(char*)\2 + \3', a)
            a = re.sub(r'^\(int\)&(D_[0-9a-f]{8}|s[0-9a-f]+)$', r'(char*)&\1', a)
            new.append(a)
        if new == [a.strip() for a in args]:
            continue
        # a callee with a type of its own (it takes floats) needs that type changed too
        head = out[:m.end()]
        typed = re.search(r'\(\((V[if][ifp]*_[0-9a-f]+)\*\)[^()]*(?:\([^()]*\))?[^()]*\)->v\d+\($', head) \
            if m.group(0).startswith('->') else re.search(r'\b(g[if][ifp]*_[0-9a-f]{8})\($', head)
        if m.group(0).startswith('->') and not typed and not re.search(r'\(\(VObj\w*(?:<\w+>)?\*\)', head[-80:]):
            continue
        if typed:
            old = typed.group(1)
            if protos is None or old not in protos:
                continue
            letters = list(old[2:old.index('_')])
            for k, a in enumerate(new):
                if a.startswith('(char*)') and k < len(letters) and letters[k] == 'i':
                    letters[k] = 'p'
            name = old[:2] + ''.join(letters) + old[old.index('_'):]
            decl = protos[old].replace(old, name)
            at = decl.rindex('(') if not decl.startswith('VCLASS') else decl.index('(', decl.index(',') + 1) \
                if False else decl.rindex('(', 0, decl.rindex(')'))
            types = decl[at + 1:decl.index(')', at)].split(', ')
            for k, l in enumerate(letters):
                if l == 'p' and k < len(types):
                    types[k] = 'char*'
            protos[name] = decl[:at + 1] + ', '.join(types) + decl[decl.index(')', at):]
            head = head[:typed.start(1)] + name + head[typed.end(1):]
        out = head + ', '.join(new) + out[end - 1:]
    return out if out != text else None


def elemptr(text):
    """The draft with the address `(base) + K` it works through kept in a pointer, or None.

    Retail takes the address of an array element or member object once and then reads
    and writes through it (`p = &obj->items[i]; if (p->h) { free(p->h); p->h = 0; }`).
    The pointer here is an int local; typed() then gives it a struct.
    """
    m = HEADER_LINE.search(text)
    if not m:
        return None
    start = m.end()
    body = text[start:]
    uses = re.findall(r'(\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)) \+ (0x[0-9a-f]+|\d+)(?=[,)])', body)
    if not uses:
        return None
    count = {}
    for u in uses:
        count[u] = count.get(u, 0) + 1
    (base, k), _ = max(count.items(), key=lambda kv: kv[1])
    whole, inner, K = '%s + %s' % (base, k), base[1:-1], int(k, 0)
    name = 't%d' % (max([int(n) for n in re.findall(r'\bt(\d+)\b', text)] or [0]) + 1)
    first = [None]

    def note(mm):
        if first[0] is None or mm.start() < first[0]:
            first[0] = mm.start()

    def near(mm):
        off = int(mm.group(2), 0) - K
        if not 0 <= off < 0x400:
            return mm.group(0)
        note(mm)
        return 'FIELD(%s, %s, %s)' % (mm.group(1), name, num(off))
    marked = body.replace(whole, '\x01')
    for mm in re.finditer('\x01', marked):
        note(mm)
    marked = re.sub(r'FIELD\(([\w ]+), %s, (0x[0-9a-f]+|\d+)\)' % re.escape(inner), near, marked)
    if first[0] is None or marked.count('\x01') + marked.count(name) < 2:
        return None
    at = max(marked.rfind(tok, 0, first[0]) for tok in ('; ', '{ ', '} '))
    at = at + 2 if at >= 0 else 1
    marked = marked[:at] + '%s = %s + %s; ' % (name, inner, k) + marked[at:]
    return text[:start] + ' int %s;' % name + marked.replace('\x01', name)


def _statements(body):
    """The statements of a block's text, each whole: `x = 1;`, `if (c) { ... } else { ... }`."""
    out, depth, par, start = [], 0, 0, 0
    i = 0
    while i < len(body):
        ch = body[i]
        if ch == '(':
            par += 1
        elif ch == ')':
            par -= 1
        elif ch == '{':
            depth += 1
        elif ch == '}':
            depth -= 1
            if depth == 0 and par == 0:
                rest = body[i + 1:].lstrip()
                if not (rest.startswith('else') or rest.startswith('while (')):
                    out.append(body[start:i + 1].strip())
                    start = i + 1
        elif ch == ';' and depth == 0 and par == 0:
            out.append(body[start:i + 1].strip())
            start = i + 1
        i += 1
    if body[start:].strip():
        return None
    return out


def _negated_text(cond):
    m = re.fullmatch(r'\((.*)\) == 0', cond)
    if m and _balanced(m.group(1)):
        return m.group(1)
    m = re.fullmatch(r'!\((.*)\)', cond)
    if m and _balanced(m.group(1)):
        return m.group(1)
    m = re.fullmatch(r'([^&|<>=!]+) (==|!=) ([^&|<>=!]+)', cond)
    if m:
        return '%s %s %s' % (m.group(1), '!=' if m.group(2) == '==' else '==', m.group(3))
    return '(%s) == 0' % cond


def _balanced(t):
    depth = 0
    for ch in t:
        depth += ch == '('
        depth -= ch == ')'
        if depth < 0:
            return False
    return depth == 0


def single_exit(text):
    """The draft with its early `return 0;`s as one result variable set to 0 at the top, or None.

    `if (a) return 0; if (b) return 0; return x;` and `r = 0; if (!a) { if (!b) { r = x; } }
    return r;` do the same, but retail's keeps r in a register from the first instruction on.
    """
    m = HEADER_LINE.search(text)
    if not m or m.group(1) != 'int' or not text.rstrip().endswith('}'):
        return None
    body = text[m.end():text.rstrip().rindex('}')]
    stmts = _statements(body)
    if not stmts or not re.fullmatch(r'return [^;]+;', stmts[-1]):
        return None
    early = [k for k, st in enumerate(stmts) if re.fullmatch(r'if \((.*)\) \{ return 0; \}', st)]
    if not early or sum(st.count('return ') for st in stmts) != len(early) + 1 or 'goto ' in body:
        return None
    name = 'v%d' % (max([int(n) for n in re.findall(r'\bv(\d+)\b', text)] or [0]) + 1)
    first = next(k for k, st in enumerate(stmts) if not re.fullmatch(r'[\w ]+ \*?\w+(?:\[\d+\])?;', st))
    if early[0] < first:
        return None
    value = stmts[-1][len('return '):-1]
    out = stmts[:first] + ['int %s;' % name, '%s = 0;' % name]
    closing = 0
    for k in range(first, len(stmts) - 1):
        if k in early:
            cond = re.fullmatch(r'if \((.*)\) \{ return 0; \}', stmts[k]).group(1)
            out.append('if (%s) {' % _negated_text(cond))
            closing += 1
        else:
            out.append(stmts[k])
    if value != '0':
        out.append('%s = %s;' % (name, value))
    out.append(' '.join('}' * closing))
    out.append('return %s;' % name)
    return text[:m.end()] + ' ' + ' '.join(out) + ' }' + text[text.rstrip().rindex('}') + 1:]


def straight(text):
    """The draft with a call's result assigned straight to the variable it is copied into, or None.

    `r = f(); if (r != 0) { l = r; ...` tests the result register and then copies it;
    retail copies first and tests the copy, which is `l = f(); if (l != 0) { ...`.
    """
    out = text
    for _ in range(8):
        m = re.search(r'\b(r\d+) = ([^;]+); if \(\1 (!=|==) 0\) \{ ([lv]\d+) = \1; ', out)
        if m and len(re.findall(r'\b%s\b' % m.group(1), out)) == 4:
            out = out.replace(m.group(0), '%s = %s; if (%s %s 0) { ' % (m.group(4), m.group(2), m.group(4), m.group(3)), 1)
            out = out.replace(' int %s;' % m.group(1), '', 1)
            continue
        # r = f(); v = r; ... r ...   up to where v is next set, r and v are one variable
        done = False
        for m in re.finditer(r'\b(r\d+) = ([^;]+); ([lv]\d+) = \1; ', out):
            r, v = m.group(1), m.group(3)
            tail = out[m.end():]
            nxt = re.search(r'\b%s = ' % v, tail)
            cut = nxt.start() if nxt else len(tail)
            if re.search(r'\b%s\b' % r, tail[cut:]) or re.search(r'\b%s\b' % r, m.group(2)):
                continue
            out = (out[:m.start()] + '%s = %s; ' % (v, m.group(2))
                   + re.sub(r'\b%s\b' % r, v, tail[:cut]) + tail[cut:])
            out = out.replace(' int %s;' % r, '', 1)
            done = True
            break
        if not done:
            break
    return out if out != text else None


def commuted(text, limit=8):
    """The draft with one of its sums written the other way round: a reading for each sum.

    `a + b` and `b + a` compile to `addu` with the operands in that order, and nothing in
    retail's code says which the source had.
    """
    sums = r'(?:(?<=\()|(?<=, ))(\([^()]*\)|[a-z]\w*) \+ (\([^()]*\)|[a-z]\w*)(?=[,)])'
    out = []
    for m in re.finditer(sums, text):
        if m.group(1) == m.group(2):
            continue
        swap = '%s + %s' % (m.group(2), m.group(1))
        # (the same sum read and then written is two additions, and each has an order of its own)
        out.append(text[:m.start()] + swap + text[m.end():])
        out.append(text.replace(m.group(0), swap))
    return list(dict.fromkeys(out))[:limit]


def maskcall(text, only_first=False):
    """The draft with byte results masked where the call returns, or None.

    `r = f(); ... (r & 0xff)` masks at the use; retail's `andi $s0, $v0, 0xff` straight
    after the call is `r = f() & 0xff`, a byte result kept in an int.
    """
    out = text
    for r in re.findall(r'\bint (r\d+);', text):
        uses = len(re.findall(r'\b%s\b' % r, out))
        masked = len(re.findall(r'\(%s & 0xff\)' % r, out))
        m = re.search(r'\b%s = ([^;]+\));' % r, out)
        if not masked or uses != masked + 2 or not m:
            continue
        out = out.replace(m.group(0), '%s = %s & 0xff;' % (r, m.group(1)), 1)
        out = out.replace('(%s & 0xff)' % r, r)
        if only_first:
            break
    return out if out != text else None


def storefirst(text):
    """The draft with `i = i + 1; a[i] = x;` at a loop's foot as `a[i] = x; i = i + 1;`, or None.

    The index reading of a loop that walks a pointer names the element by the counter, and
    retail bumps the counter before the store that still goes through the old pointer.
    """
    out = re.sub(r'\b(l\d+) = \1 \+ 1; (FIELD\([^;]*\b\1\b[^;]*\) = [^;]+;)', r'\2 \1 = \1 + 1;', text)
    return out if out != text else None


def vectorcopy(text):
    """The draft with two to four constants stored to neighbouring members as one vector assigned, or None.

    `t1 = D_x; t2 = D_x+4; t3 = D_x+8; p->a = t1; p->b = t2; p->c = t3;` loads each
    constant by its own address; retail takes the constant's address once, which is
    `p->v = K` for a three-float struct.
    """
    out = text
    for _ in range(4):
        hit = None
        for m in re.finditer(r'FIELD\((float|int), ([^;]*?), (0x[0-9a-f]+|\d+)\) = (t\d+);', out):
            typ, base, off = m.group(1), m.group(2), int(m.group(3), 0)
            run, pos = [], m.start()
            while len(run) < 4:
                mm = re.compile(r'FIELD\(%s, %s, %s\) = (t\d+); ?' % (typ, re.escape(base), num(off + 4 * len(run)))).match(out, pos)
                if not mm:
                    break
                src = re.findall(r'\b%s = D_([0-9a-f]{8});' % mm.group(1), out)
                if len(src) != 1 or len(re.findall(r'\b%s\b' % mm.group(1), out)) != 3:
                    break
                if run and int(src[0], 16) != run[0][1] + 4 * len(run):
                    break
                run.append((mm.group(1), int(src[0], 16), mm.end()))
                pos = mm.end()
            if len(run) >= 2:
                hit = (m.start(), typ, base, off, run)
                break
        if not hit:
            break
        start, typ, base, off, run = hit
        kind = 'struct V%s%d' % ('F' if typ == 'float' else 'I', len(run))
        out = out[:start] + 'FIELD(%s, %s, %s) = FIELD(%s, &D_%08x, 0); ' % (kind, base, num(off), kind, run[0][1]) + out[run[-1][2]:]
        for tmp, addr, _ in run:
            out = out.replace(' %s %s;' % (typ, tmp), '', 1)
            out = out.replace(' %s = D_%08x;' % (tmp, addr), '', 1)
    return out if out != text else None


def volglobal(text):
    """The draft with a global that is read again straight after being written made volatile, or None.

    `D = x; t = D;` reads back what was just stored; the compiler would use x. Retail's
    second load says the global is volatile.
    """
    m = HEADER_LINE.search(text)
    if not m:
        return None
    head, body = text[:m.end()], text[m.end():]
    done = False
    for g, tmp in set(re.findall(r'(?<![&\w])(D_[0-9a-f]{8}) = [^;]+; (t\d+) = \1;', body)):
        typ = re.search(r'\b((?:unsigned |signed )?(?:char|short|int|long|float)) %s;' % tmp, body)
        if not typ:
            continue
        body = re.sub(r'(?<![&\w])%s\b' % g, '(*(volatile %s*)&%s)' % (typ.group(1), g), body)
        done = True
    return head + body if done else None


def narrowparam(text):
    """The draft with a parameter that is masked at two or more uses declared as the narrow type, or None.

    `(a3 & 0xffff) & 0x4000 ... (a3 & 0xffff) & 0x2000` masks at each use; retail masks
    once (`andi $a1, $a3, 0xffff`) and tests the copy, which is an `unsigned short`
    parameter.
    """
    m = HEADER_LINE.search(text)
    if not m or m.group(2) + '(' in text[m.end():]:
        return None
    params, body = m.group(3), text[m.end():]
    done = False
    for name in re.findall(r'\bint (a\d)\b', params):
        for mask, typ in (('0xffff', 'unsigned short'), ('0xff', 'unsigned char')):
            if len(re.findall(r'\(%s & %s\)' % (name, mask), body)) >= 2 and not re.search(r'\b%s = ' % name, body):
                params = re.sub(r'\bint %s\b' % name, '%s %s' % (typ, name), params)
                body = body.replace('(%s & %s)' % (name, mask), name)
                # (passed on unmasked in its own register, it was a leftover there, not an argument)
                body = re.sub(r', %s(?:, a\d)*\)' % name, ')', body)
                done = True
                break
    if not done:
        return None
    return text[:m.start(3)] + params + text[m.end(3):m.end()] + body


def hoisted(text):
    """The draft with each address used by vector code worked out before the run of vector
    code it sits in, or None. Retail does one or the other, depending on whether the
    addresses were arguments of an inline function."""
    pat = re.compile(r'((?:asm \{ [^}]* \}; )+)(q\d+ = [^;]*; )')
    out = text
    while True:
        new = pat.sub(lambda m: m.group(2) + m.group(1), out)
        if new == out:
            break
        out = new
    return out if out != text else None


def coalesced(text):
    """The draft with a variable that only feeds one copy (`v3 = v2;`) merged into the
    variable it is copied to, or None. Retail had one variable where the draft has two
    joined at a branch, and the copy changes which register each arm uses."""
    out = text
    for m in re.finditer(r'\b(v\d+) = (v\d+); ', text):
        dst, src = m.group(1), m.group(2)
        uses = re.findall(r'\b%s\b' % src, out)
        sets = re.findall(r'\b%s = ' % src, out)
        # src: declared once, set somewhere, read only by this copy
        if len(uses) - len(sets) != 2:
            continue
        new = out.replace('%s = %s; ' % (dst, src), '', 1)
        new = re.sub(r' int %s;' % src, '', new, count=1)
        new = re.sub(r'\b%s\b' % src, dst, new)
        out = new
    return out if out != text else None


def lastcase(text):
    """The draft with the last test of an if-else chain written positively, or None.

    `else { if (x != 2) { v = 0; goto L; } k = 5; }` is retail's `else if (x == 2) k = 5;
    else return 0;`: the compiler lays the two out in the order they are written."""
    pat = re.compile(r'else \{ if \(([^{}]+?) != ([^{}()]+?)\) \{ ([^{}]*goto L\w+; )\} ([^{}]+?)\} ')
    out = pat.sub(lambda m: 'else { if (%s == %s) { %s} else { %s} } ' % (m.group(1), m.group(2), m.group(4), m.group(3)), text)
    return out if out != text else None


def assigntest(text, only_first=False):
    """The draft with a result assigned inside the test that follows it, or None.

    `r1 = f(); if (r1 != 0)` keeps r1 in a saved register and tests that;
    `if ((r1 = f()) != 0)` tests the result as it comes back and copies it in the branch's
    delay slot, which is what an inlined `new` compiles to."""
    pat = r'\b([rv]\d+) = ([^;{}]+); if \(\1 (!=|==) 0\) \{'
    out = re.sub(pat, lambda m: 'if ((%s = %s) %s 0) {' % (m.group(1), m.group(2), m.group(3)), text,
                 count=1 if only_first else 0)
    return out if out != text else None


def together(text):
    """coalesced, lastcase and assigntest applied together as one reading, or None.
    One reading rather than one each: every reading added here is multiplied by the
    passes that follow."""
    out = text
    for f in (coalesced, lastcase, assigntest):
        out = f(out) or out
    return out if out != text else None


def together2(text):
    """together without the merged copies (some chains keep two variables)."""
    out = lastcase(text) or text
    out = assigntest(out) or out
    return out if out != text and out != together(text) else None


def notted(text, vol=False):
    """The draft with `(x != 0) ^ 1` written `!x`, or None: the `sltu; xori` pair is
    retail's `!` on a value it reads (a volatile flag, a bool argument).
    vol: a member read in it is volatile as well (a flag another thread sets)."""
    pat = r'\((%s|\w+) != 0\) \^ 1' % (r'FIELD\(%s\)' % _nest(3))
    def one(m):
        x = m.group(1)
        if vol and x.startswith('FIELD(') and 'volatile' not in x:
            x = 'FIELD(volatile ' + x[len('FIELD('):]
        return '!%s' % x
    out = re.sub(pat, one, text)
    return out if out != text else None


def clamped(text):
    """The draft with a value held between two constants written as Clamp(x, lo, hi), or None."""
    def one(m):
        x, lo, result, top, hi = m.group(1), int(m.group(2), 0), m.group(3), int(m.group(4), 0), int(m.group(6), 0)
        if hi != top - 1 or lo > hi:
            return m.group(0)
        return '%s = Clamp(%s, %s, %s);' % (result, x, num(lo), num(hi))
    k = r'(-?(?:0x[0-9a-f]+|\d+))'
    out = re.sub(r'if \((\w+) < %s\) \{ (v\d+) = \2; \} else \{ if \(\(\1 < %s\) == 0\) \{ (v\d+) = %s; \} else \{ \5 = \1; \} \3 = \5; \}' % (k, k, k),
                 one, text)
    if out == text:
        return None
    for v in set(re.findall(r'\bint (v\d+);', out)):
        if len(re.findall(r'\b%s\b' % v, out)) == 1:
            out = out.replace(' int %s;' % v, '', 1)
    return out


def byvalue(text):
    """The draft with a local that is stored and then passed on as a one-member struct by value, or None.

    `sw $a1, 0x1c($sp); jal f; lw $a1, 0x1c($sp)`: the value goes through the frame on its
    way into the argument register, which is what passing a small struct by value does
    (a handle or id class wrapped round one int or one byte).
    """
    m = HEADER_LINE.search(text)
    if not m:
        return None
    fn, out, head = m.group(2)[2:], text, ''
    for typ, var in re.findall(r'\b((?:unsigned )?(?:char|short|int)) (s[0-9a-f]+);', text):
        if '&' + var in out or not re.search(r'[(,] ?%s[,)]' % var, out):
            continue
        # (only a local that is set and handed on: nothing reads it or reaches through it)
        uses = len(re.findall(r'\b%s\b' % var, out))
        sets = len(re.findall(r'(?<![\w.>])%s = ' % var, out))
        passed = len(re.findall(r'(?<=[(,]) ?%s(?=[,)])' % var, out))
        if uses != 1 + sets + passed or re.search(r'(?:FIELD|BITF0?)\([^;]*\b%s\b' % var, out):
            continue
        tag = 'S_%s_%s' % (fn, var)
        out = out.replace('%s %s;' % (typ, var), 'struct %s %s;' % (tag, var), 1)
        out = re.sub(r'\b%s\b(?! ?[,)])(?!;)' % var, var + '.v', out)
        out = re.sub(r'(?<![(,] )(?<![(,])\b%s(?= ?[,)])' % var, var + '.v', out)
        head += 'struct %s { %s v; };\n' % (tag, typ)
    if not head:
        return None
    at = HEADER_LINE.search(out).start()
    return out[:at] + head + out[at:]


def structcopy(text, typed=False):
    """The draft with a local filled piece by piece from constant data read as one struct copy, or None.

    `t1 = D_x; t2 = D_x+4; FIELD(float, &s28, 0) = t1; FIELD(short, &s28, 4) = t2;` is
    `s28 = <the 6 bytes at D_x>`: retail takes both addresses and copies through them.
    The constant is declared a second time, as the struct, under a name of this
    function's own (any `<letters>_<address>` names that address).
    """
    m = HEADER_LINE.search(text)
    if not m:
        return None
    fn = m.group(2)[2:]
    stores = {}
    for typ, var, off, tmp in re.findall(r'FIELD\(([\w ]+), &(s[0-9a-f]+), (0x[0-9a-f]+|\d+)\) = (t\d+);', text):
        src = re.findall(r'\b%s = D_([0-9a-f]{8});' % tmp, text)
        # (the piece still in an argument register at the next call is a leftover, not an argument)
        uses = len(re.findall(r'\b%s\b' % tmp, text)) - len(re.findall(r', %s\)' % tmp, text))
        if len(src) != 1 or typ not in SIZES or uses != 3:
            continue
        stores.setdefault(var, []).append((int(off, 0), SIZES[typ], typ, tmp, int(src[0], 16)))
    for var, parts in stores.items():
        parts.sort()
        base = parts[0][4]
        end = 0
        for off, size, typ, tmp, addr in parts:
            if off != end or addr - off != base:
                break
            end = off + size
        else:
            if (end <= 4 and not typed) or not re.search(r'\bint %s(?:\[\d+\])?;' % var, text):
                continue
            tag = 'S_%s_%s' % (fn, var)
            alias = 'K%s_%08x' % (''.join(chr(ord('a') + int(c, 16)) for c in fn), base)
            out = text
            for k, (off, size, typ, tmp, addr) in enumerate(parts):
                out = out.replace(' %s %s;' % (typ, tmp), '', 1)
                out = out.replace(' %s = D_%08x;' % (tmp, addr), '', 1)
                store = ' FIELD(%s, &%s, %s) = %s;' % (typ, var, num(off), tmp)
                if store not in out:
                    break
                out = out.replace(store, ' %s = %s;' % (var, alias) if k == 0 else '', 1)
                out = out.replace(', %s)' % tmp, ')')
            else:
                out = re.sub(r'\bint %s(?:\[\d+\])?;' % var, 'struct %s %s;' % (tag, var), out, count=1)
                at = HEADER_LINE.search(out).start()
                # typed: the struct has the pieces' own types, so it is as aligned as they are
                # (a quadword copy is one lq/sq); one-element arrays, since a struct of one plain
                # member is copied as that member, without the two addresses
                elem = '; '.join('%s m%x[1]' % (p[2], p[0]) for p in parts) if typed else 'char b[%d]' % end
                return out[:at] + 'struct %s { %s; }; extern struct %s %s;\n' % (tag, elem, tag, alias) + out[at:]
    return None


def roomier(text):
    """The draft with its one stack array 16 bytes longer, or None.

    The array is as long as what the function touches; the object it stands for is
    often bigger, and then retail's frame is 16 bytes deeper.
    """
    found = re.findall(r'\b(int|float|__int128) (s[0-9a-f]+)\[(\d+)\];', text)
    if len(found) != 1:
        return None
    typ, name, n = found[0]
    return text.replace('%s %s[%s];' % (typ, name, n), '%s %s[%d];' % (typ, name, int(n) + 16 // SIZES[typ]), 1)


def bools(text, returned=False):
    """The draft with its 0-or-1 variables declared bool (C++ only), or None.

    Retail sets such a variable to 1 with `daddiu`, which the compiler only does for
    the C++ bool type. With returned, the function itself returns bool; without, what
    an int function returns stays an int.
    """
    if 'BITF' in text or '(*)(' in text:
        return None
    cand = set(re.findall(r'\bint (v\d+);', text))
    if re.search(r'^int f_', text, re.M):
        rets = set(re.findall(r'\breturn ([^;]+);', text))
        if not returned:
            cand -= rets
        elif not rets or not all(r in cand or r in ('0', '1') for r in rets):
            return None
        else:
            text = re.sub(r'^int f_', 'bool f_', text, 1, re.M)
    elif returned:
        return None
    while True:
        bad = set()
        for v in cand:
            for rhs in re.findall(r'\b%s = ([^;]+);' % v, text):
                if rhs in ('0', '1') or rhs in cand or re.fullmatch(r'\(?[^&|+*]*(?:[!=<>]=| [<>] )[^&|+*]*\)?', rhs):
                    continue
                bad.add(v)
        if not bad:
            break
        cand -= bad
    if not cand:
        return None
    for v in cand:
        text = text.replace('int %s;' % v, 'bool %s;' % v, 1)
        text = re.sub(r'\(%s & 0xff\)' % v, v, text)
    # a value handed from one of them to the next (`v2 = v1;`) was one variable all along
    for _ in range(8):
        m = re.search(r'\b(v\d+) = (v\d+);', text)
        if not m or m.group(1) not in cand or m.group(2) not in cand or m.group(1) == m.group(2):
            break
        text = text.replace('bool %s; ' % m.group(2), '', 1)
        text = re.sub(r'\b%s\b' % m.group(2), m.group(1), text)
        text = text.replace('%s = %s; ' % (m.group(1), m.group(1)), '')
    return text


def bytes_returned(text):
    """The draft as a function returning unsigned char, or None.

    A function ending `return r & 0xff` where r is a call's result: retail masks r as soon
    as the call returns and hands it back untouched, which is a byte variable returned by
    a function whose own type is a byte.
    """
    if not re.search(r'^int f_', text, re.M):
        return None
    rets = set(re.findall(r'\breturn ([^;]+);', text))
    if len(rets) != 1:
        return None
    m = re.fullmatch(r'\(?(r\d+) & 0xff\)?', rets.pop())
    if not m or 'int %s;' % m.group(1) not in text:
        return None
    v = m.group(1)
    text = re.sub(r'^int f_', 'unsigned char f_', text, 1, re.M)
    text = text.replace('int %s;' % v, 'unsigned char %s;' % v, 1)
    return re.sub(r'\breturn \(?%s & 0xff\)?;' % v, 'return %s;' % v, text)


def _split_args(text, start):
    """The arguments of the call whose '(' is at start - 1, and the index after its ')'."""
    depth, args, last = 0, [], start
    for i in range(start, len(text)):
        ch = text[i]
        if ch == '(':
            depth += 1
        elif ch == ')':
            if depth == 0:
                args.append(text[last:i].strip())
                return args, i + 1
            depth -= 1
        elif ch == ',' and depth == 0:
            args.append(text[last:i].strip())
            last = i + 1
    return None, start


def typed_exprs(text):
    """typed() for the pointers that are not variables: a global, a member, any expression.

    Every FIELD whose base is the same text is taken as a member of one struct, and the
    base is cast to it: `FIELD(short, FIELD(int, t1, 8), 0x6c)` becomes
    `((struct S_x2*)(((struct S_x1*)(t1))->m8))->m6c`. Returns None when nothing changes.
    """
    m = re.search(r'^([\w ]+?) (f_[0-9a-f]{8})\(', text, re.M)
    if not m:
        return None
    head, body = text[:m.start()], text[m.start():]
    fn, structs, count = m.group(2)[2:], [], 0
    for _ in range(6):
        found = []                               # (start, end, type, base, offset) of the innermost ones
        for mm in re.finditer(r'(?<![A-Z_])FIELD\(', body):
            args, end = _split_args(body, mm.end())
            if not args or len(args) != 3 or 'FIELD(' in body[mm.end():end]:
                continue
            found.append((mm.start(), end, args[0], args[1], args[2]))
        if not found:
            break
        bases = {}
        for st, end, typ, base, off in found:
            ok = typ in SIZES and re.match(r'^(0x[0-9a-f]+|\d+)$', off) and not base.startswith('&') \
                and int(off, 0) % min(SIZES[typ], 4) == 0
            if ok:
                old = bases.setdefault(base, {}).get(int(off, 0))
                if old is None or (SIZES[old] == SIZES[typ] and typ.startswith('unsigned')):
                    bases[base][int(off, 0)] = typ
        tags = {}
        for base, members in bases.items():
            count += 1
            tag = 'S_%s_x%d' % (fn, count)
            decl, end = [], 0
            for off in sorted(members):
                typ = members[off]
                if off < end:
                    del members[off]
                    continue
                if off > end:
                    decl.append('char p%x[%d];' % (end, off - end))
                decl.append('%s m%x;' % (typ, off))
                end = off + SIZES[typ]
            tags[base] = tag
            structs.append('struct %s { %s };' % (tag, ' '.join(decl)))
        out, pos = [], 0
        for st, end, typ, base, off in found:
            out.append(body[pos:st])
            members = bases.get(base, {})
            o = int(off, 0) if re.match(r'^(0x[0-9a-f]+|\d+)$', off) else None
            store = body[end:end + 3] == ' = ' and body[end:end + 4] != ' == '
            if o in members and (typ == members[o] or (store and SIZES.get(typ) == SIZES[members[o]] and 'float' not in (typ, members[o]))):
                out.append('((struct %s*)(%s))->m%x' % (tags[base], base, o))
            else:
                out.append('F\x01ELD(' + body[st + 6:end])      # stays as it is; hidden from the next round
            pos = end
        body = ''.join(out) + body[pos:]
    if not structs:
        return None
    return head + '\n'.join(structs) + '\n' + body.replace('F\x01ELD(', 'FIELD(')


ELEMENT = (re.compile(r'^\((.+) << (\d)\) \+ FIELD\(int, (\w+), (0x[0-9a-f]+|\d+)\)$'),
           re.compile(r'^FIELD\(int, (\w+), (0x[0-9a-f]+|\d+)\) \+ \((.+) << (\d)\)$'))


def typed_arrays(text):
    """The draft with `p->array[i].member` for members of an array's elements, or None.

    `FIELD(T, (i << 3) + FIELD(int, p, 4), off)` adds up the right address, but retail
    loads the array pointer before it scales the index, which the compiler only does
    for a real subscript on a pointer member. The object gets a struct with that one
    pointer member, and the elements a struct of the size the shift gives.
    """
    m = re.search(r'^([\w ]+?) (f_[0-9a-f]{8})\(', text, re.M)
    if not m:
        return None
    head, body = text[:m.start()], text[m.start():]
    fn = m.group(2)[2:]
    found, arrays = [], {}
    for mm in re.finditer(r'(?<![A-Z_])FIELD\(', body):
        args, end = _split_args(body, mm.end())
        if not args or len(args) != 3 or args[0] not in SIZES or not re.match(r'^(0x[0-9a-f]+|\d+)$', args[2]):
            continue
        a = ELEMENT[0].match(args[1])
        b = ELEMENT[1].match(args[1])
        if a:
            index, shift, obj, at = a.group(1), int(a.group(2)), a.group(3), int(a.group(4), 0)
        elif b:
            obj, at, index, shift = b.group(1), int(b.group(2), 0), b.group(3), int(b.group(4))
        else:
            continue
        off = int(args[2], 0)
        if 'FIELD(' in index or off % min(SIZES[args[0]], 4) or off + SIZES[args[0]] > (1 << shift):
            continue
        members = arrays.setdefault((obj, at, shift), {})
        if members.setdefault(off, args[0]) != args[0]:
            if SIZES[members[off]] != SIZES[args[0]] or 'float' in (members[off], args[0]):
                continue
            store = body[end:end + 3] == ' = ' and body[end:end + 4] != ' == '
            if not store:
                members[off] = args[0]
        found.append((mm.start(), end, (obj, at, shift), index, off, args[0]))
    if not found:
        return None
    structs, names = [], {}
    for n, (key, members) in enumerate(sorted(arrays.items())):
        obj, at, shift = key
        decl, end = [], 0
        for off in sorted(members):
            if off < end:
                del members[off]
                continue
            if off > end:
                decl.append('char p%x[%d];' % (end, off - end))
            decl.append('%s m%x;' % (members[off], off))
            end = off + SIZES[members[off]]
        if end < (1 << shift):
            decl.append('char p%x[%d];' % (end, (1 << shift) - end))
        names[key] = 'A_%s_%d' % (fn, n)
        structs.append('struct E_%s_%d { %s };' % (fn, n, ' '.join(decl)))
        structs.append('struct A_%s_%d { %sstruct E_%s_%d* m%x; };'
                       % (fn, n, 'char p0[%d]; ' % at if at else '', fn, n, at))
    out, pos = [], 0
    for st, end, key, index, off, typ in found:
        members = arrays[key]
        store = body[end:end + 3] == ' = ' and body[end:end + 4] != ' == '
        if off not in members or not (members[off] == typ or (store and SIZES[typ] == SIZES[members[off]]
                                                             and 'float' not in (typ, members[off]))):
            continue
        out.append(body[pos:st])
        out.append('((struct %s*)%s)->m%x[%s].m%x' % (names[key], key[0], key[1], index, off))
        pos = end
    if not out:
        return None
    return head + '\n'.join(structs) + '\n' + ''.join(out) + body[pos:]


def draft(addr, code, first=False, plain=False):
    """The best draft for a function, with the other readings queued as alternatives.

    first: stop at the first reading (the class generators that only look at that one).
    plain: leave out the respelled and typed variants of each reading.
    """
    tries = []
    for kw in (dict(eager=True), dict(eager=False), dict(eager=True, vargs=True),
               dict(eager=True, reuse=True), dict(eager=False, reuse=True), dict(eager=True, ptradd=True),
               dict(eager=True, mul=False), dict(eager=False, mul=False),
               dict(eager=True, inline_calls=True), dict(eager=False, inline_calls=True),
               dict(eager=True, inline_calls=True, reuse=True),
               dict(eager=True, while_loops=True), dict(eager=False, while_loops=True),
               dict(eager=True, reread=True), dict(eager=True, reread=True, argloop=True),
               dict(eager=True, ustore=True), dict(eager=False, ustore=True),
               dict(eager=True, ustore=True, reuse=True),
               dict(eager=True, hoist=True), dict(eager=False, hoist=True),
               dict(eager=True, targs=True), dict(eager=False, targs=True), dict(eager=True, targs=True, hoist=True),
               dict(eager=True, argloop=True), dict(eager=False, argloop=True),
               dict(eager=True, index=True, while_loops=True), dict(eager=True, index=True),
               dict(eager=False, index=True, while_loops=True), dict(eager=False, index=True),
               dict(eager=True, index=True, while_loops=True, argloop=True),
               dict(eager=True, argloop=True, while_loops=True),
               dict(eager=False, argloop=True, while_loops=True),
               dict(eager=True, padd=True), dict(eager=False, padd=True), dict(eager=True, padd=True, targs=True),
               dict(eager=True, member=True), dict(eager=False, member=True),
               dict(eager=True, agg=True), dict(eager=False, agg=True),
               dict(eager=True, fcalls=True), dict(eager=False, fcalls=True),
               dict(eager=True, fcalls=True, agg=True), dict(eager=False, fcalls=True, agg=True),
               dict(eager=True, fcalls=True, inline_calls=True),
               dict(eager=True, fret=True), dict(eager=False, fret=True),
               dict(eager=True, pin=True), dict(eager=True, wrap=True)):
        try:
            d = Draft(addr, code, kw['eager'])
            d.vargs = kw.get('vargs', False)
            d.reuse = kw.get('reuse', False)
            d.ptradd = kw.get('ptradd', False)
            d.mul = kw.get('mul', True)
            d.inline_calls = kw.get('inline_calls', False)
            d.while_loops = kw.get('while_loops', False)
            d.argloop = kw.get('argloop', False)
            d.hoist = kw.get('hoist', False)
            d.targs = kw.get('targs', False)
            d.ustore = kw.get('ustore', False)
            d.member = kw.get('member', False)
            d.index = kw.get('index', False)
            d.reread = kw.get('reread', False)
            d.padd = kw.get('padd', False)
            d.agg = kw.get('agg', False)
            d.fcalls = kw.get('fcalls', False)
            d.fret = kw.get('fret', False)
            d.pin = kw.get('pin', False)
            d.wrap = kw.get('wrap', False)
            tries.append(d.run())
            if first:
                return tries[0]
        except Skip as e:
            err = e
    if not tries:
        raise err
    d = tries[0]
    seen = {d.text} | {a[0] for a in d.alts}
    for o in tries[1:]:
        for text, proto, cpp in [(o.text, o.proto, o.cpp)] + [(a[0], a[1], o.cpp) for a in o.alts]:
            if text not in seen and cpp == d.cpp:
                seen.add(text)
                d.alts.append((text, proto))
                d.externs.update({k: v for k, v in o.externs.items() if k not in d.externs})
                d.callees |= o.callees
                d.protos.update(o.protos)
    if d.heads and not d.cpp:
        # a loop that re-reads a field nothing in it writes: the field is volatile
        for text, proto in [(d.text, d.proto)] + list(d.alts):
            if len(d.alts) >= MAX_READINGS:
                break
            vol = re.sub(r'FIELD\((?!volatile )', 'FIELD(volatile ', text)
            if vol not in seen:
                seen.add(vol)
                d.alts.append((vol, proto))
    if plain:
        return d
    for text, proto in [(d.text, d.proto)] + list(d.alts):
        if len(d.alts) >= MAX_READINGS:
            break
        for t in (respell(text, False), respell(text, True) if not d.cpp else None):
            if t and t not in seen:
                seen.add(t)
                d.alts.append((t, proto))
                d.bits = d.bits or 'BITF' in t
    for text, proto in [(d.text, d.proto)] + list(d.alts):
        if len(d.alts) >= MAX_READINGS:
            break
        for t in (roomier(text), compound(text), compound_cast(text), mulify(text), ptrargs(text, d.protos)):
            if t and t not in seen:
                seen.add(t)
                d.alts.append((t, proto))
    # (a pass of their own, so that they also apply to the readings the pass above added)
    for text, proto in [(d.text, d.proto)] + list(d.alts):
        if len(d.alts) >= MAX_READINGS:
            break
        for t in (structcopy(text), structcopy(text, True), single_exit(text), straight(text), byvalue(text), maskcall(text), maskcall(text, True), storefirst(text), vectorcopy(text), volglobal(text), narrowparam(text), clamped(text), hoisted(text), together(text), together2(text), notted(text), notted(text, True)):
            if t and t not in seen:
                seen.add(t)
                d.alts.append((t, proto))
    for text, proto in [(d.text, d.proto)] + list(d.alts):
        if len(d.alts) >= MAX_READINGS:
            break
        e = elemptr(text)
        for t in ((e, typed(e, True)) if e else ()):
            if t and t not in seen:
                seen.add(t)
                d.alts.append((t, proto))
    for text, proto in [(d.text, d.proto)] + list(d.alts):
        if len(d.alts) >= MAX_READINGS:
            break
        t = typed_arrays(text)
        if t and t not in seen:
            seen.add(t)
            d.alts.append((t, proto))
    for text, proto in [(d.text, d.proto)] + list(d.alts):
        if len(d.alts) >= MAX_READINGS:
            break
        both = typed(text, True)
        try:
            deep = typed_exprs(both or text)
        except (ValueError, IndexError):
            deep = None
        for t in (typed(text), both, deep, typed(text, False, True) if d.cpp and '!= 0) { v' in text else None):
            if t and t not in seen:
                seen.add(t)
                d.alts.append((t, proto))
    d.text = withzero(d.text)
    # (the passes multiply each other's readings: a few functions reach ten thousand, and
    # their file is then compiled once per reading. The earlier readings are the likelier.)
    d.alts = [(withzero(t), p) for t, p in d.alts[:MAX_READINGS]]
    return d


MAX_READINGS = int(os.environ.get('AUTOGEN_MAX_READINGS', '1000'))


def withzero(text):
    """text with `unsigned z0 = 0;` declared at the top of the function if it compares with z0."""
    if not re.search(r'\bz0 < ', text) or re.search(r'\bunsigned z0 = 0;', text):
        return text
    m = HEADER_LINE.search(text)
    return text[:m.end()] + ' unsigned z0 = 0;' + text[m.end():] if m else text

class Kept:
    """What the rest of the run needs of a draft; small enough to hand between processes."""
    def __init__(self, d):
        self.text, self.proto, self.alts = d.text, d.proto, list(d.alts)
        self.externs, self.callees, self.protos = dict(d.externs), set(d.callees), dict(d.protos)
        self.cpp, self.bits, self.heads = d.cpp, d.bits, bool(d.heads)


def _draft_one(f):
    try:
        d = Kept(draft(f['addr'], rs.read(f['addr'], f['size'])))
        # vector code may have been one assembly block in retail: those readings go last
        d.alts = list(d.alts) + [(t, t.split(' {', 1)[0] + ';') for t in asmbody.texts(f['addr'], rs.read(f['addr'], f['size']))]
        return f, d, None
    except Skip as e:
        texts = asmbody.texts(f['addr'], rs.read(f['addr'], f['size']))
        if texts:
            d = Stored(texts[0], False, {}, {})
            d.stored = False
            d.alts = [(t, t.split(' {', 1)[0] + ';') for t in texts[1:]]
            return f, d, None
        return f, None, str(e).split(':')[0]


class Stored:
    """A function read back from a generated file: what emit() needs to write it again."""
    def __init__(self, text, cpp, externs, protos):
        self.text, self.cpp, self.alts, self.stored = text, cpp, [], True
        self.proto = text[text.rfind('\n') + 1:].split(' {', 1)[0] + ';'
        body = text[HEADER_LINE.search(text).end():]
        self.callees = {int(x, 16) for x in re.findall(r'\bf_([0-9a-f]{8})\(', body)}
        self.externs = {a: t for a, t in externs.items() if 'D_%08x' % a in text}
        self.protos = {n: line for n, line in protos.items() if n in text}
        self.bits, self.heads = 'BITF' in text, False


def load_stored(path):
    """[(function, Stored)] for a file emit() wrote.

    These are the matches of an earlier run. A run with --keep starts from them, drafts
    only the functions no source defines yet, and compiles each file to check that what
    it kept still matches.
    """
    by_addr = {f['addr']: f for f in rs.functions()}
    externs, protos, out, pending = {}, {}, [], []
    for line in open(path).read().split('\n'):
        m = re.match(r'extern (.+) D_([0-9a-f]{8});$', line)
        if m and not pending:
            externs[int(m.group(2), 16)] = m.group(1)
            continue
        m = re.match(r'(?:VCLASS(?:AT)?\((\w+),.*|[\w \*]+ (g\w*_[0-9a-f]{8})\(.*\));$', line)
        if m and not pending:
            protos[m.group(1) or m.group(2)] = line[:-1]
            continue
        m = HEADER_LINE.match(line)
        if m and line.rstrip().endswith('}'):
            addr = int(m.group(2)[2:], 16)
            if addr in by_addr:
                out.append((by_addr[addr], Stored('\n'.join(pending + [line]), path.endswith('.cpp'), externs, protos)))
            pending = []
        elif line.startswith('struct ') or pending:
            pending.append(line)
    return out


def draft_all(max_bytes, skip=()):
    """Every function's draft. Drafting is all Python, so it is spread over processes."""
    drafts, why = [], {}
    mine = hand_written() | set(skip)
    todo = [f for f in rs.functions()
            if f['addr'] not in mine and rs.is_game(f['addr']) and 8 <= f['size'] <= max_bytes]
    jobs = int(os.environ.get('AUTOGEN_JOBS', '10'))
    with concurrent.futures.ProcessPoolExecutor(jobs) as pool:
        for f, d, skip in pool.map(_draft_one, todo, chunksize=16):
            if d is not None:
                drafts.append((f, d))
            else:
                why[skip] = why.get(skip, 0) + 1
    return drafts, why

def first_match(item):
    """The draft with the first of its readings that matches put in front, or None if none does.

    A function has a hundred readings on average and some have thousands. Settling a file
    moves each function on by one reading per compile, so the readings are first compiled
    here together, a function at a time under names of their own, and the file starts
    from the one that matched. A few of the rest stay behind it in case the file's other
    declarations change what it compiles to.
    """
    import permute
    f, d = item
    texts = list(dict.fromkeys([(d.text, d.proto)] + list(d.alts)))
    if len(texts) < 3:
        return item, True
    ref = rs.read(f['addr'], f['size'])
    try:
        for i in range(0, len(texts), 120):
            chunk = texts[i:i + 120]
            try:
                res = permute.batch(f, d, [t for t, _ in chunk])
            except Exception:
                res = None
            if res is None:
                return item, True                 # cannot tell here: the file decides
            for k, (_, code) in enumerate(res):
                if code == ref:
                    d.text, d.proto = chunk[k]
                    d.alts = [x for x in texts if x != chunk[k]][:30]
                    return item, True
    finally:
        permute.cleanup(f)
    return item, False


def emit(path, drafts):
    cpp = path.endswith('.cpp')
    externs, lines = {}, []
    own = {f['addr'] for f, _ in drafts}
    called = set()
    protos = {}
    for f, d in drafts:
        protos.update(d.protos)
        src = d.text
        for a, t in d.externs.items():
            if externs.setdefault(a, t) != t:
                src = re.sub(r'(?<![&\w])D_%08x' % a, '(*(%s*)&D_%08x)' % (t, a), src)
        called |= d.callees
        lines.append(src)
    with open(path, 'w') as o:
        o.write(HEADER)
        for a in sorted(externs):
            o.write('extern %s D_%08x;\n' % (externs[a], a))
        for a in sorted(called - own if not cpp else called):
            o.write('int f_%08x(%s);\n' % (a, '...' if cpp else ''))
        for name in sorted(protos):
            o.write(protos[name] + ';\n')
        o.write('\n' + '\n'.join(lines) + '\n')

def bad_lines(err, path):
    """Addresses of the functions the compiler complained about."""
    src = open(path).read().split('\n')
    bad = set()
    for m in re.finditer(r'^#\s+(\d+):', err, re.M):
        n = int(m.group(1)) - 1
        if 0 <= n < len(src):
            mm = re.search(r'f_([0-9a-f]{8})\(', src[n]) or re.search(r'struct S_([0-9a-f]{8})_', src[n])
            if mm:
                bad.add(int(mm.group(1), 16))
    # an error inside a header names the function that brought it on
    for m in re.finditer(r"point of instantiation: 'f_([0-9a-f]{8})", err):
        bad.add(int(m.group(1), 16))
    return bad

def explain(addr):
    """Show the drafts for one function and how each compares with retail."""
    f = rs.function_at(addr)
    d = draft(f['addr'], rs.read(f['addr'], f['size']))
    for text, proto in [(d.text, d.proto)] + d.alts:
        path = os.path.join(rs.ROOT, 'build', '_try' + ('.cpp' if d.cpp else '.c'))
        with open(path, 'w') as o:
            o.write('#include "auto.h"\n#pragma tailcall off\n')
            for a, t in sorted(d.externs.items()):
                o.write('extern %s D_%08x;\n' % (t, a))
            for a in sorted(d.callees - {f['addr']}):
                o.write('int f_%08x(%s);\n' % (a, '...' if d.cpp else ''))
            for name in sorted(d.protos):
                o.write(d.protos[name] + ';\n')
            o.write(text + '\n')
        print(text)
        obj, err = match.compile_source(path)
        if obj is None:
            print(err)
            continue
        for name, a, status, code, ref in match.check(obj):
            print(status)
            if status != 'EXACT':
                match.show(code, rs.read(a, max(len(code), f['size'])), a)

def main():
    if '--why' in sys.argv:
        return explain(int(sys.argv[sys.argv.index('--why') + 1], 16))
    max_bytes = int(sys.argv[sys.argv.index('--max-bytes') + 1]) if '--max-bytes' in sys.argv else 1600
    out = os.path.join(rs.ROOT, 'src', 'auto')
    stored = {}                                  # address -> ((file stem, extension), function, Stored)
    if '--keep' in sys.argv:
        for path in glob.glob(os.path.join(out, '*.c*')):
            stem, ext = os.path.splitext(os.path.basename(path))
            for f, d in load_stored(path):
                stored[f['addr']] = ((stem, ext), f, d)
    for a in hand_written() & set(stored):       # since defined by another source
        del stored[a]
    drafts, why = draft_all(max_bytes, set(stored))
    # A stored C function that calls one drafted now would sit in a file before its callee's
    # declaration is known: it is drafted again with the rest.
    while True:
        fresh = {f['addr'] for f, d in drafts if not d.cpp}
        again = [a for a, (key, f, d) in stored.items() if key[1] == '.c' and d.callees & fresh]
        if not again:
            break
        for a in again:
            f, d, skip = _draft_one(stored.pop(a)[1])
            if d is not None:
                drafts.append((f, d))
    import permute
    permute.TMP = os.path.join(rs.ROOT, 'build', '_first')
    total = len(drafts)
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get('AUTOGEN_JOBS', '10'))) as pool:
        tried = list(pool.map(first_match, drafts))
    drafts = [item for item, ok in tried if ok]
    os.makedirs(out, exist_ok=True)
    for old in glob.glob(os.path.join(out, '*.c*')):
        os.remove(old)
    # A C file cannot both define a function and call it through an old-style declaration
    # with other arguments, so callers go in a later file than the drafts they call.
    cdraft = {f['addr']: d for f, d in drafts if not d.cpp}
    level = {}
    for a, (key, f, d) in stored.items():        # a stored function stays in the file it is in
        m = re.search(r'_(\d)$', key[0])
        if key[1] == '.c':
            level[a] = int(m.group(1)) if m else 0
    def depth(a, seen=()):
        if a not in level:
            if a in seen:
                return 0
            level[a] = 1 + max([depth(c, seen + (a,)) for c in cdraft[a].callees
                                if (c in cdraft or c in level) and c != a] or [-1])
        return level[a]
    groups = {}
    for f, d in drafts:
        if d.cpp and d.bits:                 # anonymous structs in casts (BITF) are C only
            continue
        if d.cpp:
            key = (f['region'], '.cpp')
        else:
            n = min(depth(f['addr']), 3)
            key = (f['region'] + ('_%d' % n if n else ''), '.c')
        groups.setdefault(key, []).append((f, d))
    for a, (key, f, d) in stored.items():
        groups.setdefault(key, []).append((f, d))
    total += len(stored)
    def settle(item):
        """Compile one file again and again, each function moving to its next reading until it matches."""
        (region, ext), all_ds = item
        path = os.path.join(out, region + ext)
        ds = all_ds
        while True:
            emit(path, ds)
            # (x.c and x.cpp would share an object file, and they compile at the same time)
            obj, err = match.compile_source(path, obj=os.path.join(rs.ROOT, 'build', '_auto_%s_%s.o' % (region, ext[1:])))
            if obj is None:
                bad = bad_lines(err, path)
                if not bad:
                    raise RuntimeError('%s: %s' % (path, err))
                nxt = []
                for x in ds:
                    if x[0]['addr'] not in bad:
                        nxt.append(x)
                    elif x[1].alts:            # this reading does not compile: try the next
                        x[1].text, x[1].proto = x[1].alts.pop(0)
                        nxt.append(x)
                ds = nxt
                continue
            res = {r[1]: r[2] for r in match.check(obj)}
            good, retry = [], False
            for x in ds:
                if res.get(x[0]['addr']) == 'EXACT':
                    good.append(x)
                elif x[1].alts:
                    x[1].text, x[1].proto = x[1].alts.pop(0)
                    good.append(x)
                    retry = True
                elif getattr(x[1], 'stored', False):
                    # what an earlier run kept no longer matches here: draft it afresh
                    f, d, skip = _draft_one(x[0])
                    if d is not None:
                        good.append((f, d))
                        retry = True
            if len(good) == len(ds) and not retry:
                break
            ds = good
        return '%-22s %4d drafted, %4d exact' % (os.path.basename(path), len(all_ds), len(ds)), len(ds)

    # the files are independent and nearly all the time is the compiler's, so threads do
    kept = 0
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get('AUTOGEN_JOBS', '10'))) as pool:
        for line, n in pool.map(settle, sorted(groups.items())):
            kept += n
            print(line, flush=True)
    print('%d/%d drafts kept' % (kept, total))
    print('not drafted:', ', '.join('%s (%d)' % kv for kv in sorted(why.items(), key=lambda kv: -kv[1])))

if __name__ == '__main__':
    main()
