#!/usr/bin/env python3
"""VU0 macro instructions (COP2) and lqc2/sqc2 as the text the compiler's inline assembler takes.

    python tools/py/vu0.py     check: every distinct such word in the game is written out,
                               assembled again by the compiler, and compared

text(word, base) gives the instruction with `base` standing where the address register of
an lqc2/sqc2 or the general register of a qmfc2/qmtc2/cfc2/ctc2 goes, or None for a word
this table does not cover.
"""
import os, struct, subprocess, sys
import rs

DEST = lambda w: ''.join(c for c, bit in zip('xyzw', (24, 23, 22, 21)) if w >> bit & 1)
BC = 'xyzw'
SPECIAL1 = {0x28: 'vadd', 0x2c: 'vsub', 0x2a: 'vmul', 0x29: 'vmadd', 0x2d: 'vmsub', 0x2b: 'vmax', 0x2f: 'vmini'}
S1_BC = {0x00: 'vadd', 0x04: 'vsub', 0x08: 'vmadd', 0x0c: 'vmsub', 0x10: 'vmax', 0x14: 'vmini', 0x18: 'vmul'}
S1_Q = {0x20: 'vaddq', 0x24: 'vsubq', 0x21: 'vmaddq', 0x25: 'vmsubq', 0x1c: 'vmulq'}
S1_I = {0x22: 'vaddi', 0x26: 'vsubi', 0x23: 'vmaddi', 0x27: 'vmsubi', 0x1e: 'vmuli', 0x1d: 'vmaxi', 0x1f: 'vminii'}
S2_ACC = {0x28: 'vadda', 0x2c: 'vsuba', 0x29: 'vmadda', 0x2d: 'vmsuba', 0x2a: 'vmula'}
S2_ACC_BC = {0x00: 'vadda', 0x04: 'vsuba', 0x08: 'vmadda', 0x0c: 'vmsuba', 0x18: 'vmula'}
S2_UNARY = {0x10: 'vitof0', 0x11: 'vitof4', 0x12: 'vitof12', 0x13: 'vitof15', 0x14: 'vftoi0', 0x15: 'vftoi4',
            0x16: 'vftoi12', 0x17: 'vftoi15', 0x1d: 'vabs', 0x30: 'vmove', 0x31: 'vmr32'}


def text(w, base='BASE'):
    op = w >> 26
    rs_, rt, rd, sa, fn = w >> 21 & 31, w >> 16 & 31, w >> 11 & 31, w >> 6 & 31, w & 63
    off = w & 0xffff
    off -= (off & 0x8000) << 1
    if op == 0x36:
        return 'lqc2 vf%d, %d(%s)' % (rt, off, base)
    if op == 0x3e:
        return 'sqc2 vf%d, %d(%s)' % (rt, off, base)
    if op != 0x12:
        return None
    if not w >> 25 & 1:
        if w & 0x7fe:
            return None
        name = {1: 'qmfc2', 5: 'qmtc2', 2: 'cfc2', 6: 'ctc2'}.get(rs_)
        if name is None:
            return None
        if w & 1:
            name += '.i'
        return '%s %s, %s%d' % (name, base, 'vf' if rs_ in (1, 5) else 'vi', rd)
    d, ft, fs, fd = DEST(w), rt, rd, sa
    dot = '.' + d if d else ''
    if fn < 0x3c:
        if fn in SPECIAL1:
            return '%s%s vf%d, vf%d, vf%d' % (SPECIAL1[fn], dot, fd, fs, ft)
        if fn & 0x3c in S1_BC and fn < 0x1c:
            return '%s%s%s vf%d, vf%d, vf%d' % (S1_BC[fn & 0x3c], BC[fn & 3], dot, fd, fs, ft)
        if fn in S1_Q:
            return '%s%s vf%d, vf%d, Q' % (S1_Q[fn], dot, fd, fs)
        if fn in S1_I:
            return '%s%s vf%d, vf%d, I' % (S1_I[fn], dot, fd, fs)
        if fn == 0x2e:
            return 'vopmsub%s vf%d, vf%d, vf%d' % (dot, fd, fs, ft)
        if fn in (0x30, 0x31, 0x34, 0x35):
            return '%s vi%d, vi%d, vi%d' % ({0x30: 'viadd', 0x31: 'visub', 0x34: 'viand', 0x35: 'vior'}[fn], fd, fs, ft)
        if fn == 0x32:
            imm = sa - ((sa & 0x10) << 1)
            return 'viaddi vi%d, vi%d, %d' % (ft, fs, imm)
        if fn == 0x38:
            return 'vcallms %d' % ((w >> 6 & 0x7fff) * 8)
        if fn == 0x39:
            return 'vcallmsr vi27'
        return None
    idx = (sa << 2) | (fn & 3)
    fsf, ftf = BC[w >> 21 & 3], BC[w >> 23 & 3]
    if idx in S2_ACC:
        if idx in (0x28, 0x2d):                  # this assembler takes vadda's and vmsuba's operands the other way round
            fs, ft = ft, fs
        return '%s%s ACC, vf%d, vf%d' % (S2_ACC[idx], dot, fs, ft)
    if idx & 0x7c in S2_ACC_BC and idx < 0x1c and (idx & 0x7c) != 0x10:
        return '%s%s%s ACC, vf%d, vf%d' % (S2_ACC_BC[idx & 0x7c], BC[idx & 3], dot, fs, ft)
    if idx in S2_UNARY:
        return '%s%s vf%d, vf%d' % (S2_UNARY[idx], dot, ft, fs)
    if idx == 0x2e:
        return 'vopmula%s ACC, vf%d, vf%d' % (dot, fs, ft)
    if idx == 0x2f:
        return 'vnop'
    if idx == 0x1f:
        return 'vclipw.xyz vf%d, vf%d' % (fs, ft)
    if idx in (0x20, 0x24, 0x21, 0x25, 0x1c):
        return '%s%s ACC, vf%d, Q' % ({0x20: 'vaddaq', 0x24: 'vsubaq', 0x21: 'vmaddaq', 0x25: 'vmsubaq', 0x1c: 'vmulaq'}[idx], dot, fs)
    if idx in (0x22, 0x26, 0x23, 0x27, 0x1e):
        return '%s%s ACC, vf%d, I' % ({0x22: 'vaddai', 0x26: 'vsubai', 0x23: 'vmaddai', 0x27: 'vmsubai', 0x1e: 'vmulai'}[idx], dot, fs)
    if idx == 0x38:
        return 'vdiv Q, vf%d%s, vf%d%s' % (fs, fsf, ft, ftf)
    if idx == 0x39:
        return 'vsqrt Q, vf%d%s' % (ft, ftf)
    if idx == 0x3a:
        return 'vrsqrt Q, vf%d%s, vf%d%s' % (fs, fsf, ft, ftf)
    if idx == 0x3b:
        return 'vwaitq'
    if idx == 0x34:
        return 'vlqi%s vf%d, (vi%d++)' % (dot, ft, fs)
    if idx == 0x35:
        return 'vsqi%s vf%d, (vi%d++)' % (dot, fs, ft)
    if idx == 0x36:
        return 'vlqd%s vf%d, (--vi%d)' % (dot, ft, fs)
    if idx == 0x37:
        return 'vsqd%s vf%d, (--vi%d)' % (dot, fs, ft)
    if idx == 0x3c:
        return 'vmtir vi%d, vf%d%s' % (ft, fs, fsf)
    if idx == 0x3d:
        return 'vmfir%s vf%d, vi%d' % (dot, ft, fs)
    if idx == 0x3e:
        return 'vilwr%s vi%d, (vi%d)' % (dot, ft, fs)
    if idx == 0x3f:
        return 'viswr%s vi%d, (vi%d)' % (dot, ft, fs)
    if idx in (0x40, 0x41, 0x42, 0x43):
        return {0x40: 'vrnext%s vf%d, R' % (dot, ft), 0x41: 'vrget%s vf%d, R' % (dot, ft),
                0x42: 'vrinit R, vf%d%s' % (fs, fsf), 0x43: 'vrxor R, vf%d%s' % (fs, fsf)}[idx]
    return None


def main():
    import match
    words = set()
    for f in rs.functions():
        if rs.is_game(f['addr']) and not f['addr'] >> 28:
            data = rs.read(f['addr'], f['size'])
            for w in struct.unpack('<%dI' % (len(data) // 4), data):
                if w >> 26 in (0x12, 0x36, 0x3e):
                    words.add(w)
    words = sorted(words)
    known = [(w, text(w, 'a0')) for w in words]
    todo = [(w, t) for w, t in known if t]
    print('%d distinct words, %d written out' % (len(words), len(todo)))
    for w, t in known:
        if not t:
            print('  not covered: %08x' % w)
    bad = 0
    tmp = os.path.join(rs.ROOT, 'build', '_vu0.c')
    for i in range(0, len(todo), 200):
        part = todo[i:i + 200]
        open(tmp, 'w').write('void f_00100000(int a0) { asm {\n' + '\n'.join(' ' + t for w, t in part) + '\n nop\n nop\n} }\n')
        obj, err = match.compile_source(tmp)
        if obj is None:
            # find the lines the assembler refuses, one at a time
            for w, t in part:
                open(tmp, 'w').write('void f_00100000(int a0) { asm {\n ' + t + '\n} }\n')
                if match.compile_source(tmp)[0] is None:
                    print('  refused: %08x  %s' % (w, t)); bad += 1
            continue
        code = [c for n, ad, c, loose in match.object_functions(obj)][0]
        got = struct.unpack('<%dI' % (len(code) // 4), code)
        for (w, t), g in zip(part, got):
            # the address register assembles as a0 (4); put the retail one in before comparing
            want = w
            if w >> 26 in (0x36, 0x3e):
                want = w & ~(31 << 21) | 4 << 21
            elif not w >> 25 & 1:
                want = w & ~(31 << 16) | 4 << 16
            if g != want:
                print('  differs: %08x -> %08x  %s' % (want, g, t)); bad += 1
    print('%d wrong' % bad)


if __name__ == '__main__':
    main()
