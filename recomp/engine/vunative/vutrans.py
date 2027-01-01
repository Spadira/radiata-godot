"""VU1 microcode -> C++:  python vunative/vutrans.py IMAGE.bin ...   writes vunative/gen/vu1_<md5>.cpp and gen/table.inc

An image is the 16 KB of VU1 code memory. Each stretch of code is translated once per pipeline state it is entered with
(which results are still on their way, and for how many cycles), so stalls, the four cycles until a flag can be read and
the latency of Q and P cost nothing at run time. Entry points and the possible targets of jr/jalr (whatever follows
an unconditional jump) start with an empty pipeline.
python vunative/vutrans.py --vu0 IMAGE ...   does the same for the 4 KB images of VU0 (vunative/gen/vu0_<md5>.cpp, vu0_table.inc). Give all images.
Entries are the operands of vcallms (VU0_STARTS) and every place nothing falls into. A program that needs an instruction this file does not
know is left out whole, the interpreter runs it.
A jump to an address without a label returns to the interpreter, which goes on from there and reports it (entries.txt).
"""
import collections, hashlib, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__)); X = 'xyzw'; MASK = 0x3fff
s11 = lambda v: (v & 0x7ff) - ((v & 0x400) << 1)
lanes = lambda d: [i for i in range(4) if d & (8 >> i)]                      # dest bits are x=8 .. w=1
blend = lambda d: sum(1 << i for i in lanes(d))
class Unknown(Exception): pass
TAIL = 0x3f90   # the programs leave the code memory from here on empty; battle effects load a small routine there, under whatever program is resident
VU0_STARTS = [0, 208, 392, 432, 496, 592, 720, 832, 944, 1456, 1648, 1824, 1832, 1984, 2032, 2096, 2200, 2480, 2720, 2792, 2912, 3208, 3416]
def key(img):                                                                # the same sum as vu1CodeKey in the engine
    h = 0xcbf29ce484222325
    for x in struct.unpack('<%dQ' % (len(img) // 8), img): h = ((h ^ x) * 0x100000001b3) & 0xffffffffffffffff; h ^= h >> 29
    return h

class Pair: pass
def decode(img, pc):
    p = Pair(); p.pc = pc; p.lo, p.hi = struct.unpack_from('<II', img, pc); p.i, p.e = p.hi >> 31, p.hi >> 30 & 1
    w = p.hi; p.d, p.t, p.s, p.f = w >> 21 & 15, w >> 16 & 31, w >> 11 & 31, w >> 6 & 31; o = w & 63
    p.k = (w >> 6 & 31) << 2 | (o & 3) if o >= 60 else None; p.o = o
    w = p.lo; p.ld, p.lt, p.ls, p.lf = w >> 21 & 15, w >> 16 & 31, w >> 11 & 31, w >> 6 & 31
    op = w >> 25; p.lop = None
    if not p.i and w not in (0, 0x8000033c):
        p.lop = op if op != 64 else 0x100 | (w & 63) if (w & 63) < 60 else 0x200 | ((w >> 6 & 31) << 2 | (w & 3))
    return p

ADD, SUB = '_mm_add_ps(%s, %s)', '_mm_sub_ps(%s, %s)'
EXACT = {'96aad8e6'}        # images whose sums have to be the hardware's to the last bit: the disc key

def upper(p):
    """-> dict(kind, expr(N), reads {reg: lanes}, acc read, dest reg or 'acc' or None, flags)"""
    o, k = p.o, p.k; A = lambda: 'N(v[%d])' % p.s
    V = lambda r, d: ('v', r, d)
    if k is not None:
        if k in (0x2f, 0x30): return None
        if 0x10 <= k <= 0x17:
            sc = (0, 4, 12, 15)[k & 3]; return dict(dst=p.t, reads={p.s: p.d}, fl=0, dirty=k >= 0x14, ex='%s(%s, %d)' % ('ITOF' if k < 0x14 else 'FTOI', 'v[%d]' % p.s if k < 0x14 else '@%d,%d@' % (p.s, p.d), 1 << sc))
        if k == 0x1d: return dict(dst=p.t, reads={p.s: p.d}, fl=0, ex='VABS(@%d,%d@)' % (p.s, p.d))
        if k == 0x1f: return dict(dst=None, clip=1, reads={p.s: 14, **({p.t: 1} if p.t != p.s else {p.s: 15})}, fl=0, ex='CLIP(v[%d], v[%d])' % (p.s, p.t))
        table = k; dst = 'acc'
    else: table = o; dst = p.f
    fs = '@%d,%d@' % (p.s, p.d); acc = False; reads = {p.s: p.d}
    def rd(r, l): reads[r] = reads.get(r, 0) | l
    if table <= 0x1b or table in (0x1c, 0x1d, 0x1e, 0x1f) or 0x20 <= table <= 0x27:
        if table <= 0x1b: c = table & 3; rd(p.t, 8 >> c); b = 'BC(@%d,%d@, %d)' % (p.t, 8 >> c, c)
        elif table in (0x1c, 0x20, 0x21, 0x24, 0x25): b = 'S1(q)'
        else: b = 'S1(i)'
        g = table >> 2
        kind = {0: 'add', 1: 'sub', 2: 'madd', 3: 'msub', 4: 'max', 5: 'min', 6: 'mul'}.get(g) if table <= 0x1b else {0x1c: 'mul', 0x1d: 'max', 0x1e: 'mul', 0x1f: 'min', 0x20: 'add', 0x21: 'madd', 0x22: 'add', 0x23: 'madd', 0x24: 'sub', 0x25: 'msub', 0x26: 'sub', 0x27: 'msub'}[table]
        if dst == 'acc' and kind in ('max', 'min'): raise Unknown('upper %x' % k)
    elif table in (0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2f) and not (dst == 'acc' and table in (0x2b, 0x2f)):
        kind = {0x28: 'add', 0x29: 'madd', 0x2a: 'mul', 0x2b: 'max', 0x2c: 'sub', 0x2d: 'msub', 0x2f: 'min'}[table]; rd(p.t, p.d); b = '@%d,%d@' % (p.t, p.d)
    elif table == 0x2e:
        reads = {p.s: 14}; rd(p.t, 14); x = 'CROSS(@%d,14@, @%d,14@)' % (p.s, p.t)
        return dict(dst=dst, reads=reads, fl=1, acc=dst != 'acc', ex=x if dst == 'acc' else 'XYZ0(_mm_sub_ps(acc, %s))' % x)
    else: raise Unknown('upper %x/%s' % (o, k))
    ex = {'add': ADD, 'sub': SUB, 'mul': '_mm_mul_ps(%s, %s)', 'max': '_mm_max_ps(%s, %s)', 'min': '_mm_min_ps(%s, %s)',
          'madd': '_mm_add_ps(acc, _mm_mul_ps(%s, %s))', 'msub': '_mm_sub_ps(acc, _mm_mul_ps(%s, %s))'}[kind] % (fs, b)
    return dict(dst=dst, reads=reads, fl=kind not in ('max', 'min'), acc=kind in ('madd', 'msub'), ex=ex)

EFU = {0x70: ('ESADD', 11, 14), 0x71: ('ERSADD', 18, 14), 0x72: ('ELENG', 18, 14), 0x73: ('ERLENG', 24, 14), 0x74: ('EATANXY', 54, 12), 0x75: ('EATANXZ', 54, 10), 0x76: ('ESUM', 12, 15),
       0x79: ('ERSQRT', 18, 0), 0x78: ('ESQRT', 12, 0), 0x7c: ('ESIN', 29, 0), 0x7a: ('ERCPR', 12, 0), 0x7d: ('EATAN', 54, 0), 0x7e: ('EEXP', 44, 0)}
VI = lambda r: 'vi%d' % r if r else '0'
def lower(p):
    """-> dict(rv {vf: lanes}, ri [vi], wv (reg, lanes, expr, latency), wi (reg, expr, latency), bk = next branch still sees the old value, ...)"""
    op = p.lop
    if op is None: return {}
    w, d, t, s, f = p.lo, p.ld, p.lt, p.ls, p.lf; ft, fs, fd = t & 15, s & 15, f & 15; imm = s11(w); ad = lambda r: 'AT(%s + %d)' % (VI(r), imm); fsf, ftf = d & 3, d >> 2
    i15 = (w >> 10 & 0x7800) | (w & 0x7ff); i24 = w & 0xffffff; comp = lanes(d)[0] if d else 3
    if op == 0x00: return dict(ri=[fs], wv=(t, d, 'LD(%s)' % ad(fs), 4, 1))
    if op == 0x01: return dict(ri=[ft], rv={s: d}, st='ST(%s, v[%d], %d);' % (ad(ft), s, blend(d)))
    if op == 0x04: return dict(ri=[fs], wi=(ft, 'LW(%s, %d)' % (ad(fs), comp), 4))
    if op == 0x05: return dict(ri=[fs, ft], st='SW(%s, %s, %d);' % (ad(fs), VI(ft), blend(d)))
    if op in (0x08, 0x09): return dict(ri=[fs], wi=(ft, '(int16_t)(%s %s %d)' % (VI(fs), '+-'[op & 1], i15 if i15 < 32768 else i15 - 65536), 1), bk=1)
    if op == 0x10: return dict(clipr=1, wi=(1, '(clip == 0x%xu)' % i24, 1))
    if op == 0x11: return dict(fcset=i24)
    if op == 0x12: return dict(clipr=1, wi=(1, '((clip & 0x%xu) != 0u)' % i24, 1))
    if op == 0x13: return dict(clipr=1, wi=(1, '((clip | 0x%xu) == 0xffffffu)' % i24, 1))
    if op == 0x1c: return dict(clipr=1, wi=(ft, '(int32_t)(clip & 0xfffu)', 1))
    if op == 0x16:
        m = (w >> 21 & 1) << 11 | (w & 0x7ff)
        if m & 0xc30: raise Unknown('fsand reads division flags')
        if m & 0x3c0: return dict(macr=1, sticky=1, wi=(ft, '(int32_t)((STATUS(mac) | st) & 0x%xu)' % m, 1))
        return dict(macr=1, wi=(ft, '(int32_t)(STATUS(mac) & 0x%xu)' % m, 1))
    if op == 0x15: return dict(fsset=((w >> 21 & 1) << 11 | (w & 0x7ff)) & 0x3c0)
    if op in (0x18, 0x1a, 0x1b): return dict(macr=1, ri=[fs], wi=(ft, {0x18: '(mac == (uint16_t)%s)', 0x1a: '(int32_t)(mac & (uint16_t)%s)', 0x1b: '(int32_t)(mac | (uint16_t)%s)'}[op] % VI(fs), 1))
    tgt = p.pc + 8 + imm * 8 & MASK; link = (p.pc + 16) // 8
    if op == 0x20: return dict(br='b', to=tgt)
    if op == 0x21: return dict(br='b', to=tgt, wi=(ft, '%d' % link, 1), link=1)
    if op == 0x24: return dict(br='j', ri=[fs], cond='((uint32_t)(uint16_t)%s * 8u) & 0x3fffu' % VI(fs))
    if op == 0x25: return dict(br='j', ri=[fs], cond='((uint32_t)(uint16_t)%s * 8u) & 0x3fffu' % VI(fs), wi=(ft, '%d' % link, 1), link=1)
    if op in (0x28, 0x29): return dict(br='c', to=tgt, ri=[fs, ft], cond='(int16_t)$%d$ %s (int16_t)$%d$' % (fs, '==' if op == 0x28 else '!=', ft))
    if op in (0x2c, 0x2d, 0x2e, 0x2f): return dict(br='c', to=tgt, ri=[fs], cond='(int16_t)$%d$ %s 0' % (fs, {0x2c: '<', 0x2d: '>', 0x2e: '<=', 0x2f: '>='}[op]))
    if op in (0x130, 0x131): return dict(ri=[fs, ft], wi=(fd, '(int16_t)(%s %s %s)' % (VI(fs), '+-'[op & 1], VI(ft)), 1), bk=1)
    if op == 0x132: return dict(ri=[fs], wi=(ft, '(int16_t)(%s + %d)' % (VI(fs), f - 32 if f & 16 else f), 1), bk=1)
    if op in (0x134, 0x135): return dict(ri=[fs, ft], wi=(fd, '%s %s %s' % (VI(fs), '&|'[op & 1], VI(ft)), 1), bk=1)
    k = op & 0xff
    if op & 0x200:
        if k == 0x30: return dict(rv={s: d}, wv=(t, d, 'v[%d]' % s, 4, 1))
        if k == 0x31: return dict(rv={s: 15}, wv=(t, d, 'MR32(v[%d])' % s, 4, 1))
        if k == 0x34: return dict(ri=[fs], wv=(t, d, 'LD(AT(%s))' % VI(fs), 4, 1), wi=(fs, '(int16_t)(%s + 1)' % VI(fs), 1), bk=1)
        if k == 0x36: return dict(ri=[fs], wv=(t, d, 'LD(AT(%s - 1))' % VI(fs), 4, 1), wi=(fs, '(int16_t)(%s - 1)' % VI(fs), 1), bk=1)
        if k == 0x35: return dict(ri=[ft], rv={s: d}, st='ST(AT(%s), v[%d], %d);' % (VI(ft), s, blend(d)), wi=(ft, '(int16_t)(%s + 1)' % VI(ft), 1), bk=1)
        if k == 0x37: return dict(ri=[ft], rv={s: d}, st='ST(AT(%s - 1), v[%d], %d);' % (VI(ft), s, blend(d)), wi=(ft, '(int16_t)(%s - 1)' % VI(ft), 1), bk=1)
        if k == 0x38: return dict(rv={s: 8 >> fsf, **({t: 8 >> ftf} if t != s else {s: 8 >> fsf | 8 >> ftf})}, q=('DIV(L(@%d,15@, %d), L(@%d,15@, %d))' % (s, fsf, t, ftf), 7))
        if k == 0x39: return dict(rv={t: 8 >> ftf}, q=('SQRT(L(@%d,15@, %d))' % (t, ftf), 7))
        if k == 0x3a: return dict(rv={s: 8 >> fsf, **({t: 8 >> ftf} if t != s else {s: 8 >> fsf | 8 >> ftf})}, q=('RSQRT(L(@%d,15@, %d), L(@%d,15@, %d))' % (s, fsf, t, ftf), 13))
        if k == 0x3b: return dict(waitq=1)
        if k == 0x3c: return dict(rv={s: 8 >> fsf}, wi=(ft, '(int16_t)LI(v[%d], %d)' % (s, fsf), 1), bk=1)
        if k == 0x3d: return dict(ri=[fs], wv=(t, d, '_mm_castsi128_ps(_mm_set1_epi32((int16_t)%s))' % VI(fs), 4, 1))
        if k == 0x3e: return dict(ri=[fs], wi=(ft, 'LW(AT(%s), %d)' % (VI(fs), comp), 4))
        if k == 0x3f: return dict(ri=[fs, ft], st='SW(AT(%s), %s, %d);' % (VI(fs), VI(ft), blend(d)))
        if k == 0x40: return dict(pre='r = RNEXT(r);', wv=(t, d, '_mm_castsi128_ps(_mm_set1_epi32((int)r))', 4, 0))
        if k == 0x41: return dict(wv=(t, d, '_mm_castsi128_ps(_mm_set1_epi32((int)r))', 4, 0))
        if k in (0x42, 0x43): return dict(rv={s: 8 >> fsf}, pre='r = 0x3f800000u | ((%s(uint32_t)LI(v[%d], %d)) & 0x7fffffu);' % ('r ^ ' if k == 0x43 else '', s, fsf))
        if k == 0x64: return dict(wv=(t, d, 'S1(p)', 4, 0))
        if k == 0x68: return dict(wi=(ft, '(int32_t)c.top', 1))
        if k == 0x69: return dict(wi=(ft, '(int32_t)c.itop', 1))
        if k == 0x6c: return dict(ri=[fs], kick='(uint32_t)(uint16_t)%s' % VI(fs))
        if k == 0x7b: return dict(waitp=1)
        if k in EFU: n, lat, l = EFU[k]; return dict(rv={s: l or 8 >> fsf}, efu=('%s(%s)' % (n, '@%d,15@' % s if l else 'L(@%d,15@, %d)' % (s, fsf)), lat))
    raise Unknown('lower %x at %04x' % (op, p.pc))

# pipeline state: (vf ready, vi ready, flags on their way, Q, P results, EFU busy, VI whose old value the next branch sees, E bit seen,
# sticky flags followed: from an FSSET to the first FSAND that asks for them)
EMPTY = ((), (), (), 0, (), 0, 0, 0, 0)
class Image:
    def __init__(self, img, entries):
        self.img = img; self.P = [decode(img, pc) for pc in range(0, len(img), 8)]; self.name = hashlib.md5(img).hexdigest()[:8]
        self.lead = set(); links = set()
        for p in self.P:
            if p.lo == p.hi == 0: continue
            try: l = lower(p)
            except Unknown: continue
            if l.get('br') in ('b', 'c'): self.lead.add(l['to'])
            if l.get('br'): self.lead.add(p.pc + 16 & MASK)
            if l.get('link'): links.add(p.pc + 16 & MASK)
            if l.get('br') in ('b', 'j') or p.e: links.add(p.pc + 16 & MASK)               # nothing falls into this place: a jump table entry or a routine
        self.dyn = sorted({e & MASK & ~7 for e in entries} | links); self.lead |= set(self.dyn); self.missing = {}

    def complete(self, pc):
        """Can everything the program at pc reaches be translated?"""
        todo = [(pc, EMPTY)]; seen = set()
        while todo:
            x = todo.pop()
            if x in seen: continue
            seen.add(x)
            try: self.walk(x)
            except (Unknown, AssertionError): return False
            if self.w[3] is not False: return False                                      # jr: goes who knows where
            todo += [s for s, _ in self.w[0]]
        return True

    def walk(self, inst, need=None):
        """One stretch of code. Without need: (successors [(inst, slots)], flag reads, end slots); with need: C++ text.
        Flag values are followed by name: 'mac' or 'm0'.. as they came in, or the pc of the instruction that made them."""
        pc, S = inst; vfr, vir, fl, qr, pr, efu, bk, ebit, sticky = S; vfr, vir, fl, pr = dict(vfr), dict(vir), list(fl), list(pr); out = []; e = out.append
        slots = ['mac'] + ['m%d' % i for i, (r, k) in enumerate(fl) if k == 'm']           # who made the current and the coming MAC values
        names = ['m%d' % i for i in range(len(fl))]; pn = ['pp%d' % i for i in range(len(pr))]; qn = 'qp'; reads = set(); clean = {0: 15}; first = True; jump = None; n = 0
        def N(x):                                                                          # @reg,lanes@ -> operand, clamped unless known to be an ordinary number
            while '@' in x: a, m, b = x.split('@', 2); r, l = map(int, m.split(',')); x = a + ('v[%d]' % r if not l & ~clean.get(r, 0) else 'N(v[%d])' % r) + b
            return x
        def commit(by):
            nonlocal qr, efu, vfr, vir, fl, names, pr, pn, sticky
            vfr = {k: r - by for k, r in vfr.items() if r > by}; vir = {k: r - by for k, r in vir.items() if r > by}; efu = max(0, efu - by)
            while fl and fl[0][0] <= by:
                k = fl.pop(0)[1]; nm = names.pop(0)
                if k == 'm':
                    slots.pop(0); e('mac = %s;' % nm)
                    if sticky: reads.add(slots[0]); e('st |= STATUS(mac) << 6;')
                elif k == 's': sticky = 1; e('st = %s;' % nm)
                else: e('clip = %s;' % nm)
            fl = [(r - by, k) for r, k in fl]
            if qr: 
                if qr <= by: e('q = %s;' % qn); qr = 0
                else: qr -= by
            while pr and pr[0] <= by: pr.pop(0); e('p = %s;' % pn.pop(0))
            pr = [r - by for r in pr]
        def state(eb=0): return (tuple(sorted(vfr.items())), tuple(sorted(vir.items())), tuple(fl), qr, tuple(pr), efu, bk, eb, sticky)
        def leave():                                                                       # the values on their way get their places
            for i, nm in enumerate(names):
                if nm != 'm%d' % i: e('const uint32_t x%d = %s;' % (i, nm))
            for i, nm in enumerate(names):
                if nm != 'm%d' % i: e('m%d = x%d;' % (i, i))
            if qr and qn != 'qp': e('qp = %s;' % qn)
            for i, nm in enumerate(pn):
                if nm != 'pp%d' % i: e('const float y%d = %s;' % (i, nm))
            for i, nm in enumerate(pn):
                if nm != 'pp%d' % i: e('pp%d = y%d;' % (i, i))
        def drain():
            commit(1000)
        succ = []; ends = []; dynj = False; kicked = None
        while True:
            p = self.P[pc // 8]; u = upper(p); l = lower(p); n += 1
            stall = 0
            for r, m in list((u or {}).get('reads', {}).items()) + list(l.get('rv', {}).items()):
                for i in lanes(m): stall = max(stall, vfr.get((r, i), 0))
            for r in l.get('ri', ()): stall = max(stall, vir.get(r, 0))
            if 'q' in l or 'waitq' in l: stall = max(stall, qr)
            if 'efu' in l or 'waitp' in l: stall = max(stall, efu)
            if 'waitp' in l: stall = max([stall] + pr)
            e('// %04x%s' % (pc, ' +%d' % stall if stall else '')); commit(stall)
            if l.get('macr'): reads.add(slots[0])
            if l.get('sticky'):
                if not sticky: raise Unknown('sticky flags from an unknown time')
                sticky = 0
            t = 't%d' % n
            if u:
                if u.get('clip'): e('wclip = (wclip << 6 | %s) & 0xffffffu; const uint32_t %sc = wclip;' % (u['ex'], t))
                else: e('const __m128 %s = %s;' % (t, N(u['ex'])))
                if u['fl'] and p.d and (need is None or pc in need): e('const uint32_t %sm = MAC(%s, %d);' % (t, t, blend(p.d)))
            if 'fcset' in l: e('wclip = 0x%xu; const uint32_t %sc = wclip;' % (l['fcset'], t))
            br = l.get('br'); first = jump if br else None; assert not first or (first[0] == 'b' and br != 'j'), 'branch in a delay slot at %04x' % pc
            if br:
                cond = l.get('cond', '')
                while '$' in cond: a, r, b = cond.split('$', 2); cond = a + ('vb' if bk and int(r) == bk else VI(int(r))) + b
                jump = (br, l.get('to'))
                if br == 'c': e('const bool jc = %s;' % cond)
                if br == 'j': e('const uint32_t jt = %s;' % cond)
            if 'pre' in l: e(l['pre'])
            wv = l.get('wv'); wi = l.get('wi')
            if wv: e('const __m128 %sl = %s;' % (t, wv[2]))
            if wi and wi[0]: e('const int32_t %si = %s;' % (t, wi[1]))
            if 'st' in l: e(l['st'])
            if kicked: e('c.kick(c.owner, %s);' % kicked); kicked = None                    # the transfer takes time: a store in the pair after XGKICK is still in the packet
            if 'kick' in l: e('const uint32_t %sk = %s;' % (t, l['kick'])); kicked = t + 'k'
            if 'q' in l: e('const float %sq = %s;' % (t, N(l['q'][0]))); qn = t + 'q'; qr = l['q'][1]
            if 'efu' in l: e('const float %sp = %s;' % (t, N(l['efu'][0]))); pn.append(t + 'p'); pr.append(l['efu'][1]); efu = l['efu'][1] - 1
            clv = {r: clean.get(r, 0) for r in clean}
            if wv and wv[0]:
                r, d, _, lat, dirty = wv; e(('v[%d] = %sl;' % (r, t)) if d == 15 else 'v[%d] = _mm_blend_ps(v[%d], %sl, %d);' % (r, r, t, blend(d)))
                src = p.ls if p.lop == 0x230 else None
                good = d if not dirty else d & clv.get(src, 0) if src is not None else 0; clean[r] = clean.get(r, 0) & ~d | good
                for i in lanes(d): vfr[r, i] = lat
            if u and u.get('dst') is not None and not u.get('clip'):                               # vf0 cannot be written
                r = u['dst']; to = 'acc' if r == 'acc' else 'v[%d]' % r
                if p.d and r: e(('%s = %s;' % (to, t)) if p.d == 15 else '%s = _mm_blend_ps(%s, %s, %d);' % (to, to, t, blend(p.d)))
                if r != 'acc' and r:
                    clean[r] = clean.get(r, 0) & ~p.d | (0 if u.get('dirty') else p.d)
                    for i in lanes(p.d): vfr[r, i] = 4
            if u and u.get('fl') and p.d and u.get('acc'):                                         # the product's own flags stick too, and MAC lacks them: not followed any further
                if any(k == 's' for _, k in fl): raise Unknown('sticky flags of a product-sum')
                sticky = 0
            if u and u.get('fl') and p.d: fl.append((4, 'm')); names.append(t + 'm' if need is None or pc in need else '0u'); slots.append(pc)
            if (u and u.get('clip')) or 'fcset' in l: fl.append((4, 'c')); names.append(t + 'c')
            if 'fsset' in l: fl.append((4, 's')); names.append('0x%xu' % l['fsset'])
            nbk = 0
            if wi and wi[0]:
                if l.get('bk'): e('vb = vi%d;' % wi[0]); nbk = wi[0]
                e('vi%d = %si;' % (wi[0], t)); vir[wi[0]] = wi[2]
            if p.i: e('i = NI(0x%08xu);' % p.lo)
            bk = nbk; commit(1); pc = pc + 8 & MASK
            if br and not ebit:                                                            # its delay slot comes first
                if p.e: ebit = 1
                if first: pc = first[1]                                                    # a branch in a delay slot: one pair at the first target, then the second jump
                continue
            if kicked and (ebit or jump or (not p.e and (pc in self.lead or n >= 400))): e('c.kick(c.owner, %s);' % kicked); kicked = None
            def go(to, eb):
                if eb == 2: leave_end(to)
                else:
                    if to in self.lead or True: succ.append(((to, state(eb)), list(slots))); e('goto @%d@;' % (len(succ) - 1))
            def leave_end(to): e('pc = 0x%xu; goto end;' % to)
            done = ebit                                                                    # this was the pair after the one with the E bit
            if done or (p.e and False): 
                ends.append(None); drain(); ends[-1] = slots[0]; leave_end_pc = pc
                if jump is None: e('pc = 0x%xu; goto end;' % pc)
                elif jump[0] == 'b': e('pc = 0x%xu; goto end;' % jump[1])
                elif jump[0] == 'c': e('pc = jc ? 0x%xu : 0x%xu; goto end;' % (jump[1], pc))
                else: e('pc = jt; goto end;')
                break
            eb = 1 if p.e else 0
            if jump:
                if jump[0] == 'j':
                    if eb: raise Unknown('E bit after a jump')
                    drain(); e('pc = jt; goto dispatch;'); dynj = slots[0]; break
                leave()
                if jump[0] == 'c':
                    succ.append(((jump[1], state(eb)), list(slots))); e('if (jc) goto @0@;'); succ.append(((pc, state(eb)), list(slots))); e('goto @1@;')
                else: succ.append(((jump[1], state(eb)), list(slots))); e('goto @0@;')
                break
            if eb: ebit = 1; continue
            if pc in self.lead or n >= 400: leave(); succ.append(((pc, state()), list(slots))); e('goto @0@;'); break
        self.w = (succ, reads, ends, dynj); return out

    def build(self):
        todo = [(pc, EMPTY) for pc in self.dyn]; info = {}; bad = {}
        while todo:
            x = todo.pop()
            if x in info or x in bad: continue
            try: self.walk(x)
            except (Unknown, AssertionError) as ex: bad[x] = str(ex); continue
            info[x] = self.w; todo += [s for s, _ in self.w[0]]
            if len(info) > 40000: raise SystemExit('too many pipeline states')
        # which MAC values are ever read?  backwards over (stretch, slot)
        need = {(x, s) for x, w in info.items() for s in w[1]}                       # the last MAC value of a program is not kept
        more = True
        while more:
            more = False; anydyn = any(((pc, EMPTY), 'mac') in need for pc in self.dyn)
            for x, (succ, _, _, dynj) in info.items():
                if dynj is not False and anydyn and (x, dynj) not in need: need.add((x, dynj)); more = True
                for y, sl in succ:
                    if y not in info: continue
                    ms = ['mac'] + ['m%d' % i for i, (r, k) in enumerate(y[1][2]) if k == 'm']
                    for a, b in zip(sl, ms):
                        if (y, b) in need and (x, a) not in need: need.add((x, a)); more = True
        ids = {x: i for i, x in enumerate(sorted(info, key=lambda x: (x[0], x[1] != EMPTY, x[1])))}; body = []; flagged = 0; pairs = 0
        for x in ids:
            nd = {s for y, s in need if y == x and isinstance(s, int)} if False else self.byx(need).get(x, set()); flagged += len(nd)
            t = self.walk(x, nd); succ = self.w[0]; pairs += sum(l.startswith('//') for l in t)
            t = [l if '@' not in l else self.link(l, succ, ids, bad) for l in t]
            body.append('L%d: {\n    %s\n}' % (ids[x], '\n    '.join(t)))
        cases = '\n'.join('case 0x%x: goto L%d;' % (pc, ids[pc, EMPTY]) for pc in self.dyn if (pc, EMPTY) in ids)
        print('%s: %d entries, %d stretches, %d pairs, %d with flags, %d not translated %s' % (self.name, len(self.dyn), len(ids), pairs, flagged, len(bad), sorted(set(bad.values()))[:4]))
        return '''// Written by vunative/vutrans.py. Do not edit.
%s#include "../vu1_native.h"
bool %s(Vu1Native &c)
{
    VU1_LOAD
dispatch:
    if (--budget < 0) { full = false; goto end; }
    switch (pc) {
%s
    default: full = false; goto end; }
%s
end:
    VU1_SAVE
    return full;
}
''' % ((('#define VU_MEM 0xff0u\n', 'vu0_' + self.name) if MASK == 0xfff else ('', 'vu1_' + self.name)) + (cases, '\n'.join(body)))
    def byx(self, need):
        if getattr(self, '_n', None) is None or self._n[0] != len(need):
            m = collections.defaultdict(set)
            for y, s in need:
                if isinstance(s, int): m[y].add(s)
            self._n = (len(need), m)
        return self._n[1]
    def link(self, l, succ, ids, bad):
        a, k, b = l.split('@'); y = succ[int(k)][0]
        return a + ('L%d' % ids[y]) + b if y in ids else l.replace('goto @%s@' % k, '{ pc = 0x%xu; full = false; goto end; }' % y[0])

if __name__ == '__main__':
    gen = os.path.join(HERE, 'gen'); os.makedirs(gen, exist_ok=True); ent = os.path.join(HERE, 'entries.txt')
    E = {int(x, 16) for x in open(ent).read().split()} if os.path.exists(ent) else {0}
    if sys.argv[1] == '--vu0':
        MASK = 0xfff; rows = []
        for f in sys.argv[2:]:
            img = open(f, 'rb').read(); m = Image(img, VU0_STARTS); m.dyn = [e for e in m.dyn if any(img[e:e + 16]) and m.complete(e)]      # every place nothing falls into may be a program
            if m.name in [r[0] for r in rows]: continue
            ADD, SUB = ('VADD(%s, %s)', 'VSUB(%s, %s)') if m.name in EXACT else ('_mm_add_ps(%s, %s)', '_mm_sub_ps(%s, %s)')
            open(os.path.join(gen, 'vu0_%s.cpp' % m.name), 'w', newline='\n').write(m.build() + 'extern const uint16_t vu0_%s_starts[] = {%s, 0xffff};\n' % (m.name, ', '.join(map(str, m.dyn))))
            open(os.path.join(gen, 'vu0_%s.img' % m.name), 'wb').write(img); rows.append((m.name, key(img)))
        open(os.path.join(gen, 'vu0_table.inc'), 'w', newline='\n').write(''.join('VU0_IMAGE(%s, 0x%016xull)\n' % r for r in rows)); raise SystemExit
    names = []; tails = []
    for f in sys.argv[1:]:
        img = open(f, 'rb').read(); base = img[:TAIL] + bytes(0x4000 - TAIL)
        if img[TAIL:] != base[TAIL:]:                                            # the routine in the tail, on its own
            m = Image(bytes(TAIL) + img[TAIL:], {TAIL}); m.dyn = [TAIL]; src = m.build()
            if m.name not in [n for n, _ in tails]:
                tails.append((m.name, key(bytes(TAIL) + img[TAIL:]))); open(os.path.join(gen, 'vu1_%s.cpp' % m.name), 'w', newline='\n').write(src)
                open(os.path.join(gen, m.name + '.bin'), 'wb').write(bytes(TAIL) + img[TAIL:])
            if not any(img[:TAIL]): continue
            img = base
        m = Image(img, E); m.dyn = [e for e in m.dyn if any(img[e:])]             # a jump into the empty tail goes back to vu1Run
        if m.name in [n for n, _ in names]: continue
        names.append((m.name, key(img))); src = m.build(); p = os.path.join(gen, 'vu1_%s.cpp' % m.name)
        if not os.path.exists(p) or open(p).read() != src: open(p, 'w', newline='\n').write(src)
        open(os.path.join(gen, m.name + '.bin'), 'wb').write(img)
    open(os.path.join(gen, 'table.inc'), 'w', newline='\n').write(''.join('VU1_IMAGE(%s, 0x%016xull)\n' % n for n in names))
    open(os.path.join(gen, 'tails.inc'), 'w', newline='\n').write(''.join('VU1_IMAGE(%s, 0x%016xull)\n' % n for n in tails))
