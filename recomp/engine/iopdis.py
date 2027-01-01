"""iopdis.py MODULE.irx [FROM TO] -- R3000 disassembly of an IOP module, imports named. Without a range: a list of functions, exports and import calls."""
import struct, sys, collections
R = 'zero at v0 v1 a0 a1 a2 a3 t0 t1 t2 t3 t4 t5 t6 t7 s0 s1 s2 s3 s4 s5 s6 s7 t8 t9 k0 k1 gp sp fp ra'.split()
class Irx:
    def __init__(s, path):
        d = open(path, 'rb').read(); e = struct.unpack_from('<16sHHIIIIIHHHHHH', d, 0); s.entry = e[4]
        for i in range(e[10]):
            p = struct.unpack_from('<8I', d, e[5] + i * 32)
            if p[0] == 1: s.mem = bytearray(d[p[1]:p[1] + p[4]]); s.size = p[5]
        s.rel = {}; hi = None
        for i in range(e[12]):
            h = struct.unpack_from('<10I', d, e[6] + i * 40)
            if h[1] == 9:
                for j in range(h[4], h[4] + h[5], 8):
                    o, inf = struct.unpack_from('<II', d, j); s.rel[o] = inf & 255
        s.names = {}; s.exports = {}; i = 0
        for i in range(0, len(s.mem) - 20, 4):
            m = s.w(i)
            if m == 0x41e00000:
                n = bytes(s.mem[i + 12:i + 20]).rstrip(b'\0').decode(); j = i + 20
                while s.w(j): s.names[j] = '%s.%d' % (n, s.w(j + 4) & 0xffff); j += 8
            elif m == 0x41c00000:
                n = bytes(s.mem[i + 12:i + 20]).rstrip(b'\0').decode(); j = i + 20; k = 0
                while s.w(j) or (j in s.rel): s.exports[k] = s.w(j); s.names.setdefault(s.w(j), '%s_%d' % (n, k)); j += 4; k += 1
    def w(s, a): return struct.unpack_from('<I', s.mem, a)[0]
    def dis(s, pc):
        i = s.w(pc); op = i >> 26; rs = i >> 21 & 31; rt = i >> 16 & 31; rd = i >> 11 & 31; sh = i >> 6 & 31; fn = i & 63; im = i & 0xffff; si = im - 65536 if im & 32768 else im
        S, T, D = R[rs], R[rt], R[rd]; to = pc + 4 + si * 4
        if i == 0: return 'nop'
        if op == 0:
            if fn < 4: return '%s %s,%s,%d' % ({0: 'sll', 2: 'srl', 3: 'sra'}.get(fn, '?%x' % fn), D, T, sh)
            if fn < 8: return '%s %s,%s,%s' % ({4: 'sllv', 6: 'srlv', 7: 'srav'}.get(fn, '?%x' % fn), D, T, S)
            if fn == 8: return 'jr ' + S
            if fn == 9: return 'jalr ' + S
            if fn in (12, 13): return ['syscall', 'break'][fn - 12]
            if fn in (16, 18): return ['mfhi ', '', 'mflo '][fn - 16] + D
            if fn in (17, 19): return ['mthi ', '', 'mtlo '][fn - 17] + S
            if 24 <= fn < 28: return '%s %s,%s' % (['mult', 'multu', 'div', 'divu'][fn - 24], S, T)
            n = {32: 'add', 33: 'addu', 34: 'sub', 35: 'subu', 36: 'and', 37: 'or', 38: 'xor', 39: 'nor', 42: 'slt', 43: 'sltu'}.get(fn, '?%x' % fn)
            if n in ('addu', 'or') and rt == 0: return 'move %s,%s' % (D, S)
            return '%s %s,%s,%s' % (n, D, S, T)
        if op == 1: return '%s %s,%x' % ({0: 'bltz', 1: 'bgez', 16: 'bltzal', 17: 'bgezal'}.get(rt, '?'), S, to)
        if op in (2, 3): t = (i & 0x3ffffff) * 4; return '%s %x%s' % ('j' if op == 2 else 'jal', t, '  <%s>' % s.names[t] if t in s.names else '')
        if op in (4, 5): return ('b %x' % to) if op == 4 and rs == rt == 0 else '%s %s,%s,%x' % (['beq', 'bne'][op - 4], S, T, to)
        if op in (6, 7): return '%s %s,%x' % (['blez', 'bgtz'][op - 6], S, to)
        if op in (8, 9): return 'li %s,%d' % (T, si) if rs == 0 else 'addiu %s,%s,%d' % (T, S, si) + (' {%x}' % (im) if pc in s.rel else '')
        if op in (10, 11): return '%s %s,%s,%d' % (['slti', 'sltiu'][op - 10], T, S, si)
        if op in (12, 13, 14): return '%s %s,%s,0x%x' % (['andi', 'ori', 'xori'][op - 12], T, S, im)
        if op == 15: return 'lui %s,0x%x%s' % (T, im, ' {rel}' if pc in s.rel else '')
        n = {32: 'lb', 33: 'lh', 34: 'lwl', 35: 'lw', 36: 'lbu', 37: 'lhu', 38: 'lwr', 40: 'sb', 41: 'sh', 42: 'swl', 43: 'sw', 46: 'swr'}.get(op)
        if n: return '%s %s,%d(%s)%s' % (n, T, si, S, ' {%x}' % im if pc in s.rel else '')
        return '.word %08x' % i
    def list(s, a, b):
        for pc in range(a, b, 4): print(('\n%s:\n' % s.names[pc] if pc in s.names and '.' not in s.names[pc] else '') + '%5x  %s' % (pc, s.dis(pc)))
if __name__ == '__main__':
    m = Irx(sys.argv[1])
    if len(sys.argv) > 3: m.list(int(sys.argv[2], 16), int(sys.argv[3], 16))
    else:
        print('entry %x size %x' % (m.entry, m.size)); print('exports', {k: hex(v) for k, v in m.exports.items()}); c = collections.defaultdict(list)
        for pc in range(0, len(m.mem) - 3, 4):
            i = m.w(pc)
            if i >> 26 in (2, 3) and pc in m.rel and (i & 0x3ffffff) * 4 in m.names: c[m.names[(i & 0x3ffffff) * 4]].append('%x' % pc)
        for k in sorted(c): print(' ', k, ' '.join(c[k][:14]))
