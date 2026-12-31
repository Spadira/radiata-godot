"""Writes batches of a mesh the way the disc holds them (docs/formats.md, Mesh): the way back from roomfile.batches().

write(...)   one batch, ready for the PS2's vector unit
commands(b)  a batch taken apart: [(place, command, count, address, data)]
"""
import struct
import numpy as np

S = struct.unpack_from
SIZE = {0: 4, 1: 2, 2: 1, 4: 8, 5: 4, 6: 2, 8: 12, 9: 6, 10: 3, 12: 16, 13: 8, 14: 4, 15: 2}
FLAGS = 0x8000                                     # the address counts from the half of the memory that is being filled
# Masks, two bits per channel, 1 = from the row, the same for all corners: opacity only; all but red; everything; opacity, and one number for the three colours
WHOLE, REST, ONE, GREY = 0x50505050, 0x54545454, 0x55555555, 0x40404040


# a batch taken apart, see above; a command of 0 is only filling and is left out
def commands(b):
    out, q = [], 0
    while q + 4 <= len(b):
        c, = S('<I', b, q)
        at, cmd, n = q, c >> 24 & 0x7f, (c >> 16 & 255) or 256
        q += 4
        size = (SIZE[cmd & 15] * n + 3) & ~3 if cmd >= 0x60 else {0x20: 4, 0x30: 16, 0x31: 16}.get(cmd, 0)
        if c:
            out.append((at, cmd, n if cmd >= 0x60 else 0, c & 0xffff, b[q:q + size]))
        q += size
    return out


def write(strips, normal, uv, colour, place, head=None, after=b'', loose=(0, 0, 0, 0), tail=bytes(24)):
    """strips: corners of each. normal, uv, colour, place: (command, data) with the data as the file has it, or ('row', 4 words, command, data, mask)
    if a part of it is the same for all corners; uv may be None. head: the 14 rows of a new picture. after: commands that follow the corners (weights of a skin). loose, tail: numbers of the first head nobody is known to read."""
    n, base, out, at = int(sum(strips)), 21 + len(strips), bytearray(56 + 24), {}
    out[76:] = b''
    if head:
        out += struct.pack('<I', 0x6c000007 | FLAGS | len(head) // 16 << 16) + head
    out += bytes(-(len(out) + 4) % 16)
    first = len(out) + 4
    out += struct.pack('<I', 0x62000015 | 0xc000 | len(strips) << 16) + bytes(strips) + bytes(-len(strips) % 4)

    # one column with the command that brings it, as four numbers of 32 bits begin; what, before: see write
    def put(name, what, address, before=b''):
        if what[0] == 'row':
            _, row, cmd, data, mask = what
            part = struct.pack('<2I', 0x20000000, mask) + struct.pack('<5I', 0x30000000, *row) + struct.pack('<I', cmd << 24 | n << 16 | address)
            end = struct.pack('<2I', 0x20000000, WHOLE) + struct.pack('<5I', 0x30000000, *[0x1000] * 4)
        else:
            cmd, data = what
            part, end = struct.pack('<I', cmd << 24 | n << 16 | address), b''
        part = before + part
        if name == 'uv' or what[0] != 'row' and not (name == 'place' and what[0] in (0x68, 0x69)):
            out.extend(bytes(-(len(out) + len(part)) % 16))
        out.extend(part)
        at[name] = len(out)
        out.extend(data + bytes(-len(data) % 4) + end)

    begin = struct.pack('<I', 0x01000104)
    put('normal', normal, FLAGS | base, begin)
    if uv is not None:
        put('uv', uv, FLAGS | base + 1)
    put('colour', colour, FLAGS | 0x4000 | base + 2)
    put('place', place, FLAGS | base + 3)
    out += struct.pack('<I', 0x01000101) + after
    out += bytes(-len(out) % 16)
    out[:4] = struct.pack('<I', 0x6d070000 | FLAGS)
    out[4:60] = struct.pack('<4H4h', len(out), base, len(strips), 21, *loose) + struct.pack('<8H', bool(head), n, at['place'], at['normal'], at.get('uv', 0), at['colour'], first, len(strips)) + tail
    return bytes(out)
