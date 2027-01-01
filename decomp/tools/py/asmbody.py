"""A whole function body as one inline-assembly block with its registers written out.

Retail wrote its vector routines this way: a C function whose body is an `asm { }` block
naming registers directly, sometimes followed by a C `return` that the compiler puts in the
branch delay slot. Only frameless leaf functions with no branches qualify, and only those
that use vector or 128-bit instructions (the rest are C, and are drafted as C).

texts(addr, code) -> [source text, ...] (the readings worth compiling), or [].
"""
import re, struct
import r59dis, vu0

GPR = r59dis.GPR


def line(addr, w):
    top = w >> 26
    if top in (0x36, 0x3e):
        return vu0.text(w, GPR[w >> 21 & 31])
    if top == 0x12:
        return vu0.text(w, GPR[w >> 16 & 31])
    (a, ww, mn, ops), = r59dis.dis(struct.pack('<I', w), addr)
    ops = re.sub(r'(^|, )\(', r'\g<1>0(', ops.replace('$', ''))   # `(a0)` is written `0(a0)`
    return ('%s %s' % (mn, ops)).strip()


def texts(addr, code):
    words = struct.unpack('<%dI' % (len(code) // 4), code)
    if len(words) < 3 or words[-2] != 0x03e00008:
        return []
    body, slot = words[:-2], words[-1]
    vec = False
    for w in body + (slot,):
        top, fn = w >> 26, w & 63
        if top in (1, 2, 3, 4, 5, 6, 7, 0x14, 0x15, 0x16, 0x17) or (top == 0 and fn in (8, 9, 0xc, 0xd)):
            return []                            # a branch, jump, call or trap
        if top == 0x12 or top in (0x36, 0x3e) or (top == 0x1c and fn in (8, 9, 0x28, 0x29)):
            vec = True
        if top == 0x1e or top == 0x1f:
            vec = True                           # lq / sq
        if (w >> 21 & 31) == 29 or (w >> 16 & 31) == 29:
            return []                            # touches the stack
    if not vec:
        return []
    lines = []
    for i, w in enumerate(body):
        t = line(addr + 4 * i, w)
        if t is None:
            return []
        lines.append(t)
    name = 'f_%08x' % addr
    params = 'int a0, int a1, int a2, int a3'
    block = 'asm { %s }' % '; '.join(lines)
    out = []
    s = line(addr + 4 * len(words) - 4, slot)
    if slot == 0:
        out.append('void %s(%s) { %s }' % (name, params, block))
    else:
        out.append('void %s(%s) { %s }' % (name, params, block[:-2] + '; ' + s + ' }'))
    m = re.match(r'(addiu|addu|or|daddu|move|lw|lui|ori) v0, (.*)$', s or '')
    if m:
        ops = [x.strip() for x in m.group(2).split(',')]
        expr = None
        if m.group(1) == 'addiu' and len(ops) == 2:
            expr = ops[1] if ops[0] == 'zero' else '%s + %s' % (ops[0], ops[1])
        elif m.group(1) in ('addu', 'or', 'daddu') and len(ops) == 2 and 'zero' in ops:
            expr = [x for x in ops if x != 'zero'][0]
        elif m.group(1) == 'move':
            expr = ops[0]
        elif m.group(1) == 'lw':
            mm = re.match(r'(-?\w+)\((\w+)\)', ops[0])
            if mm:
                expr = 'FIELD(int, %s, %s)' % (mm.group(2), mm.group(1))
        if expr and re.match(r'^[a-z0-9_ +(),x-]+$', expr) and not re.search(r'\b(?![a][0-3]\b)[vtsk][0-9]\b', expr):
            out.append('int %s(%s) { %s return %s; }' % (name, params, block, expr))
    return out
