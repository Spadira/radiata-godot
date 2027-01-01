"""The programs of vector unit 1 as readable instructions.

    python tools/py/vu1.py              the fourteen drawing programs of table 329280: where they lie, their size
    python tools/py/vu1.py 0            program 0 (meshes that are clipped), one line per pair of instructions
    python tools/py/vu1.py 0x364200     the part all of them share, loaded once at the start
    python tools/py/vu1.py 0x146b00     the program that unpacks the music

A line is  address  upper instruction | lower instruction.  Addresses count pairs (8 bytes) as branches do; data addresses
count vectors (16 bytes). [E] ends the program after the next pair, [I] means the lower word is a number for register I.
Reads the program images through rs.py; see docs/drawing.md, section 5, for what the programs are for.
"""
import re
import struct
import sys

import rs

TABLE = 0x329280
FIELDS = lambda w: ''.join(c for c, bit in zip('xyzw', (24, 23, 22, 21)) if w >> bit & 1)
UPPER = {0x1c: 'MULq', 0x1d: 'MAXi', 0x1e: 'MULi', 0x1f: 'MINIi', 0x20: 'ADDq', 0x21: 'MADDq', 0x22: 'ADDi', 0x23: 'MADDi',
         0x24: 'SUBq', 0x25: 'MSUBq', 0x26: 'SUBi', 0x27: 'MSUBi', 0x28: 'ADD', 0x29: 'MADD', 0x2a: 'MUL', 0x2b: 'MAX',
         0x2c: 'SUB', 0x2d: 'MSUB', 0x2e: 'OPMSUB', 0x2f: 'MINI'}
BROADCAST = ('ADD', 'SUB', 'MADD', 'MSUB', 'MAX', 'MINI', 'MUL')
UPPER2 = {0x10: 'ITOF0', 0x11: 'ITOF4', 0x12: 'ITOF12', 0x13: 'ITOF15', 0x14: 'FTOI0', 0x15: 'FTOI4', 0x16: 'FTOI12',
          0x17: 'FTOI15', 0x1c: 'MULAq', 0x1d: 'ABS', 0x1e: 'MULAi', 0x1f: 'CLIP', 0x20: 'ADDAq', 0x21: 'MADDAq', 0x22: 'ADDAi',
          0x23: 'MADDAi', 0x24: 'SUBAq', 0x25: 'MSUBAq', 0x26: 'SUBAi', 0x27: 'MSUBAi', 0x28: 'ADDA', 0x29: 'MADDA', 0x2a: 'MULA',
          0x2c: 'SUBA', 0x2d: 'MSUBA', 0x2e: 'OPMULA', 0x2f: 'NOP'}
LOWER = {0x00: 'LQ', 0x01: 'SQ', 0x04: 'ILW', 0x05: 'ISW', 0x08: 'IADDIU', 0x09: 'ISUBIU', 0x10: 'FCEQ', 0x11: 'FCSET', 0x12: 'FCAND',
         0x13: 'FCOR', 0x14: 'FSEQ', 0x15: 'FSSET', 0x16: 'FSAND', 0x17: 'FSOR', 0x18: 'FMEQ', 0x1a: 'FMAND', 0x1b: 'FMOR',
         0x1c: 'FCGET', 0x20: 'B', 0x21: 'BAL', 0x24: 'JR', 0x25: 'JALR', 0x28: 'IBEQ', 0x29: 'IBNE', 0x2c: 'IBLTZ', 0x2d: 'IBGTZ',
         0x2e: 'IBLEZ', 0x2f: 'IBGEZ'}
LOWER2 = {0x30: 'MOVE', 0x31: 'MR32', 0x34: 'LQI', 0x35: 'SQI', 0x36: 'LQD', 0x37: 'SQD', 0x38: 'DIV', 0x39: 'SQRT', 0x3a: 'RSQRT',
          0x3b: 'WAITQ', 0x3c: 'MTIR', 0x3d: 'MFIR', 0x3e: 'ILWR', 0x3f: 'ISWR', 0x40: 'RNEXT', 0x41: 'RGET', 0x42: 'RINIT', 0x43: 'RXOR',
          0x64: 'MFP', 0x68: 'XTOP', 0x69: 'XITOP', 0x6c: 'XGKICK', 0x70: 'ESADD', 0x71: 'ERSADD', 0x72: 'ELENG', 0x73: 'ERLENG',
          0x74: 'EATANxy', 0x75: 'EATANxz', 0x76: 'ESUM', 0x78: 'ESQRT', 0x79: 'ERSQRT', 0x7a: 'ERCPR', 0x7b: 'WAITP', 0x7c: 'ESIN',
          0x7d: 'EATAN', 0x7e: 'EEXP'}


def read(address, size):
    return rs.read(address, size)


def upper(w):
    d, t, s, r, op = FIELDS(w), w >> 16 & 31, w >> 11 & 31, w >> 6 & 31, w & 63
    if op < 0x1c:
        return '%s%s.%s vf%d, vf%d, vf%d' % (BROADCAST[op >> 2], 'xyzw'[op & 3], d, r, s, t)
    if op < 0x3c:
        name = UPPER.get(op, '?%x' % op)
        last = {'q': 'Q', 'i': 'I'}.get(name[-1], 'vf%d' % t)
        return '%s.%s vf%d, vf%d, %s' % (name, d, r, s, last)
    op = (w >> 6 & 31) << 2 | w & 3
    if op < 0x10:
        return '%s%s.%s ACC, vf%d, vf%d' % (('ADDA', 'SUBA', 'MADDA', 'MSUBA')[op >> 2], 'xyzw'[op & 3], d, s, t)
    if 0x18 <= op < 0x1c:
        return 'MULA%s.%s ACC, vf%d, vf%d' % ('xyzw'[op & 3], d, s, t)
    name = UPPER2.get(op, '?%x' % op)
    if name == 'NOP':
        return 'NOP'
    if name == 'CLIP':
        return 'CLIPw.xyz vf%d, vf%d' % (s, t)
    if name == 'ABS' or name[:4] in ('ITOF', 'FTOI'):
        return '%s.%s vf%d, vf%d' % (name, d, t, s)
    return '%s.%s ACC, vf%d, %s' % (name, d, s, {'q': 'Q', 'i': 'I'}.get(name[-1], 'vf%d' % t))


def signed(v, bits):
    return v - (1 << bits) if v >> bits - 1 & 1 else v


def lower(w, at):
    d, t, s, r, op = FIELDS(w), w >> 16 & 31, w >> 11 & 31, w >> 6 & 31, w >> 25
    if op != 0x40:
        name, i11 = LOWER.get(op, '?%x' % op), signed(w & 0x7ff, 11)
        i15 = (w >> 10 & 0x7800) | w & 0x7ff
        if name == 'LQ': return 'LQ.%s vf%d, %d(vi%d)' % (d, t, i11, s)
        if name == 'SQ': return 'SQ.%s vf%d, %d(vi%d)' % (d, s, i11, t)
        if name in ('ILW', 'ISW'): return '%s.%s vi%d, %d(vi%d)' % (name, d, t, i11, s)
        if name in ('IADDIU', 'ISUBIU'): return '%s vi%d, vi%d, 0x%x' % (name, t, s, i15)
        if name == 'B': return 'B %03x' % (at + 1 + i11)
        if name == 'BAL': return 'BAL vi%d, %03x' % (t, at + 1 + i11)
        if name == 'JR': return 'JR vi%d' % s
        if name == 'JALR': return 'JALR vi%d, vi%d' % (t, s)
        if name in ('IBEQ', 'IBNE'): return '%s vi%d, vi%d, %03x' % (name, t, s, at + 1 + i11)
        if name[:2] == 'IB': return '%s vi%d, %03x' % (name, s, at + 1 + i11)
        if name in ('FCEQ', 'FCAND', 'FCOR'): return '%s vi1, 0x%06x' % (name, w & 0xffffff)
        if name == 'FCSET': return 'FCSET 0x%06x' % (w & 0xffffff)
        if name == 'FCGET': return 'FCGET vi%d' % t
        if name[:2] == 'FM': return '%s vi%d, vi%d' % (name, t, s)
        if name[:2] == 'FS':
            i12 = (w >> 10 & 0x800) | w & 0x7ff
            return 'FSSET 0x%x' % i12 if name == 'FSSET' else '%s vi%d, 0x%x' % (name, t, i12)
        return '%s %08x' % (name, w)
    if w == 0x8000033c:
        return 'NOP'
    low = w & 63
    if low in (0x30, 0x31, 0x34, 0x35):
        return '%s vi%d, vi%d, vi%d' % ({0x30: 'IADD', 0x31: 'ISUB', 0x34: 'IAND', 0x35: 'IOR'}[low], r, s, t)
    if low == 0x32:
        return 'IADDI vi%d, vi%d, %d' % (t, s, signed(r, 5))
    name = LOWER2.get((w >> 6 & 31) << 2 | w & 3, '?%08x' % w)
    fs, ft = 'xyzw'[w >> 21 & 3], 'xyzw'[w >> 23 & 3]
    if name in ('MOVE', 'MR32'): return '%s.%s vf%d, vf%d' % (name, d, t, s)
    if name == 'LQI': return 'LQI.%s vf%d, (vi%d++)' % (d, t, s)
    if name == 'LQD': return 'LQD.%s vf%d, (--vi%d)' % (d, t, s)
    if name == 'SQI': return 'SQI.%s vf%d, (vi%d++)' % (d, s, t)
    if name == 'SQD': return 'SQD.%s vf%d, (--vi%d)' % (d, s, t)
    if name in ('DIV', 'RSQRT'): return '%s Q, vf%d%s, vf%d%s' % (name, s, fs, t, ft)
    if name == 'SQRT': return 'SQRT Q, vf%d%s' % (t, ft)
    if name == 'MTIR': return 'MTIR vi%d, vf%d%s' % (t, s, fs)
    if name == 'MFIR': return 'MFIR.%s vf%d, vi%d' % (d, t, s)
    if name in ('ILWR', 'ISWR'): return '%s.%s vi%d, (vi%d)' % (name, d, t, s)
    if name == 'MFP': return 'MFP.%s vf%d, P' % (d, t)
    if name in ('XTOP', 'XITOP'): return '%s vi%d' % (name, t)
    if name == 'XGKICK': return 'XGKICK vi%d' % s
    if name in ('WAITQ', 'WAITP'): return name
    if name in ('RNEXT', 'RGET'): return '%s.%s vf%d, R' % (name, d, t)
    if name in ('RINIT', 'RXOR'): return '%s R, vf%d%s' % (name, s, fs)
    if name in ('ESQRT', 'ERSQRT', 'ERCPR', 'ESIN', 'EATAN', 'EEXP'): return '%s P, vf%d%s' % (name, s, fs)
    return '%s P, vf%d' % (name, s) if name[0] == 'E' else name


def program(place):
    """{pair address: (upper, lower)} of what is loaded at this place.

    The drawing programs are one block, and the table holds the address of the block; the tag with its length lies just
    before it. The music programs are a chain that begins with a tag."""
    before, first = struct.unpack('<2I', read(place - 16, 8)), struct.unpack('<2I', read(place, 8))
    blocks = []
    if before[0] >> 28 == 3 and before[1] == place:
        blocks.append(read(place, (before[0] & 0xffff) * 16))
    else:
        at, back = place, []
        for _ in range(100):
            count, kind, where = first[0] & 0xffff, first[0] >> 28 & 7, first[1]
            blocks.append(read(at + 8, 8) + (read(where if kind in (0, 3, 4) else at + 16, count * 16) if count else b''))
            after = at + 16 + count * 16
            if kind == 5: back.append(after)
            if kind in (0, 7) or kind == 6 and not back: break
            at = {1: after, 2: where, 5: where, 6: back.pop() if kind == 6 else 0}.get(kind, at + 16)
            first = struct.unpack('<2I', read(at, 8))
    out = {}
    for block in blocks:
        words, i = struct.unpack('<%dI' % (len(block) // 4), block), 0
        while i < len(words):
            word = words[i]
            code, number = word >> 24 & 0x7f, word >> 16 & 0xff or 256
            i += 1
            if code == 0x4a:                                    # MPG: code for the unit
                for n in range(number):
                    out[(word & 0xffff) + n] = words[i + 2 * n + 1], words[i + 2 * n]
                i += number * 2
            elif code == 0x20: i += 1                           # STMASK
            elif code in (0x30, 0x31): i += 4                   # STROW, STCOL
            elif code in (0x50, 0x51): i += (word & 0xffff or 65536) * 4
            elif code & 0x60 == 0x60:                           # UNPACK: data
                i += ((32 >> (code & 3)) * ((code >> 2 & 3) + 1) * number + 31) // 32
    return out


def main():
    table = struct.unpack('<14I', read(TABLE, 56))
    if len(sys.argv) < 2:
        for n, chain in enumerate(table):
            code = program(chain)
            print('%x  chain %x  %d pairs, %03x to %03x' % (n, chain, len(code), min(code), max(code)))
        return
    what = int(sys.argv[1], 16)
    code = program(table[what] if what < len(table) else what)
    targets = set()
    for at, (u, l) in code.items():
        m = re.match(r'(?:B|BAL|IB\w+) .*?\b([0-9a-f]{3})$', lower(l, at)) if not u >> 31 else None
        if m: targets.add(int(m[1], 16))
    for at in sorted(code):
        u, l = code[at]
        flags = ''.join(' [%s]' % c for c, bit in zip('EMDT', (30, 29, 28, 27)) if u >> bit & 1)
        low = '[I] %g' % struct.unpack('<f', struct.pack('<I', l)) if u >> 31 else lower(l, at)
        print('%s%03x  %-34s| %s%s' % ('>' if at in targets else ' ', at, upper(u), low, flags))


if __name__ == '__main__':
    main()
