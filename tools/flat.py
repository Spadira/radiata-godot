"""Text, bars and menu pictures of the running game: the drawing layers of one object (type 157cf0), read out of its memory (docs/bridge.md, "Text and menus").
Takes the memory as bytes and gives back lists of what is to be drawn, with the pictures; reads and writes no file. Used by bridge.py."""
import struct
import zlib
import numpy as np

S = struct.unpack_from
RAM = 0x2000000
LAYERS = 0x157cf0           # +e0 list of the layers, +e8 32 bytes per place (+18 mark 40 = loaded), +ec upload packets, +f6 how many layers
PART = 16000                # bytes of a picture in one packet


def chain(m, a):
    """the data of a DMA chain, in order"""
    out, back = [], []
    for _ in range(4000):
        a &= 0x1fffff0
        if a + 16 > len(m):
            break
        t, = S('<Q', m, a)
        n, kind, to, here = (t & 0xffff) * 16, t >> 28 & 7, t >> 32 & 0x1fffff0, a + 16
        if kind in (0, 3, 4):
            out.append(m[to:to + n])
            a = here
        else:
            out.append(m[here:here + n])
            a = here + n if kind == 1 else to
            if kind == 5:
                back.append(here + n)
            elif kind == 6 and back:
                a = back.pop()
            elif kind in (6, 7):
                break
        if kind == 0:
            break
    return b''.join(out)


def commands(m, p):
    """what a layer's packet draws: its finished copy (+28), or for one without a copy that is ready (+48; title of the map) the original, blocks with a head of 16 bytes from +20 to +30"""
    if not 0x100000 <= p < RAM - 0x1000:
        return b''
    if S('<I', m, p + 0x28)[0]:
        return chain(m, S('<I', m, p + 0x28)[0])
    a, end = (x & 0x1ffffff for x in (S('<I', m, p + 0x20)[0], S('<I', m, p + 0x30)[0]))
    out = []
    while m[p + 0x48] and 0x100000 <= a < end < RAM and 0 < S('<I', m, a + 4)[0] <= end - a - 16:
        out.append(m[a + 16:a + 16 + S('<I', m, a + 4)[0]])
        a += 16 + len(out[-1])
    return b''.join(out)


def writes(d):
    """(register, value) as the graphics chip gets them; 'picture', bytes for an upload"""
    q = 0
    while q + 16 <= len(d):
        a, g = S('<2Q', d, q)
        q += 16
        n, kind, r = a & 0x7fff, a >> 58 & 3, a >> 60 or 16
        if kind == 0 and a >> 46 & 1 and n:
            yield 0, a >> 47 & 0x7ff
        if q + (n * r * 16 if kind == 0 else n * r * 8 if kind == 1 else n * 16) > len(d):
            return
        if kind == 0:
            for k in range(n * r):
                x, y = S('<2Q', d, q)
                q += 16
                t = g >> 4 * (k % r) & 15
                if t == 14:
                    yield y & 255, x
                elif t == 1:
                    yield 1, x & 255 | (x >> 32 & 255) << 8 | (y & 255) << 16 | (y >> 32 & 255) << 24
                elif t == 3:
                    yield 3, x & 0x3fff | (x >> 32 & 0x3fff) << 16
                elif t in (4, 5):
                    yield t + 8 * (y >> 47 & 1), x & 0xffff | (x >> 32 & 0xffff) << 16
                elif t != 15:
                    yield t, x
        elif kind == 1:
            for k in range(n * r):
                if g >> 4 * (k % r) & 15 not in (14, 15):
                    yield g >> 4 * (k % r) & 15, S('<Q', d, q + 8 * k)[0]
            q += n * r * 8 + 15 & ~15
        else:
            yield 'picture', d[q:q + n * 16]
            q += n * 16


# finds the object with the drawing layers in the memory; 0 = none
def manager(m):
    w = np.frombuffer(m, '<u4')
    for o in np.nonzero(w[:(RAM - 0x1000) // 4] == LAYERS)[0] * 4:
        o = int(o)
        if o >= 0x400000 and all(0x100000 <= x < RAM - 0x1000 for x in S('<I', m, o + 0xe0) + S('<2I', m, o + 0xe8)):
            return o
    return 0


def place(m, o, k):
    """(checksum, palette in the order of its numbers, pixels) of a place, or None: a packet uploads both before the layers of the place are drawn"""
    entries, base = S('<2I', m, o + 0xe8)
    if not m[entries + 32 * k + 0x18] & 0x40:
        return None
    r, palette, pixels = {}, None, None
    for a, v in writes(chain(m, (base + 127 & ~127) + k * 0x180 + 0x100)):
        if a != 'picture':
            r[a] = v
            continue
        wide, high, kind = r[0x52] & 0xfff, r[0x52] >> 32 & 0xfff, r[0x50] >> 56 & 63
        if kind == 0:
            palette = np.frombuffer(v, 'u1', wide * high * 4).reshape(high, wide, 4)
        elif kind == 0x1b:
            pixels = np.frombuffer(v, 'u1', wide * high).reshape(high, wide)
        elif kind in (0x24, 0x2c):                          # half a byte per pixel, for the lower or the upper half of what is there
            two = np.frombuffer(v, 'u1', wide * high // 2)
            half = np.stack([two & 15, two >> 4], 1).reshape(high, wide) << (4 if kind == 0x2c else 0)
            pixels = half if pixels is None or pixels.shape != half.shape else pixels & (15 if kind == 0x2c else 240) | half
    if palette is None or pixels is None:
        return None
    palette = palette[:16, :16]                             # menus have some of 32 x 16; what is drawn takes its colours from the left half
    n = np.arange(palette.shape[0] * palette.shape[1])
    palette = palette[n >> 5 << 1 | n >> 3 & 1, n & 7 | n >> 1 & 8]
    return zlib.crc32(pixels.tobytes(), zlib.crc32(palette.tobytes())), palette, pixels


def layers(m, o, seen=None):
    """[(place whose picture is used or 255, settings, corners)] in the order they are drawn, three corners per triangle, places in the picture of 576 x 416.
    settings: (format of the picture or 0, which 16 colours, blend, 1 = smooth, x0 x1 y0 y1 that is drawn at all). seen: a set that gets (kind of thing, value) for everything met"""
    out, last = [], 255
    entries, = S('<I', m, o + 0xe8)
    for i in range(S('<H', m, o + 0xf6)[0]):
        e, = S('<I', m, S('<I', m, o + 0xe0)[0] + 4 * i)
        if not m[e + 0xf] >> 7:
            continue
        k = m[e + 0xc]
        last = k if k != 255 and m[entries + 32 * k + 0x18] & 0x40 else last                 # without a loaded one of its own a layer draws with what was uploaded last
        r = {}
        for p in S('<2I', m, e + 4):
            v = []
            for a, x in writes(commands(m, p)):
                if a not in (4, 5, 12, 13):
                    r[a] = x
                    if a == 0:
                        v = []
                    if seen is not None and a not in (1, 3):
                        seen.add(('register', a))
                    continue
                how = r.get(0, 0)
                c, kind = how >> 9 & 1, how & 7
                v.append(((x & 0xffff) / 16 - 1760, (x >> 16 & 0xffff) / 16 - 1840, (r.get(3, 0) & 0x3fff) / 16, (r.get(3, 0) >> 16 & 0x3fff) / 16, r.get(1, 0x80808080) & 0xffffffff))
                if kind == 6 and len(v) == 2:
                    (x0, y0, u0, w0, _), (x1, y1, u1, w1, tone) = v
                    q = [(x0, y0, u0, w0, tone), (x1, y0, u1, w0, tone), (x0, y1, u0, w1, tone), (x1, y1, u1, w1, tone)]
                    new, v = [q[j] for j in (0, 1, 2, 2, 1, 3)], []
                elif kind in (3, 4, 5) and len(v) == 3:
                    new = list(v)
                    v = [] if kind == 3 else v[1:] if kind == 4 else [v[0], v[2]]
                else:
                    new = []
                    if seen is not None and kind not in (3, 4, 5, 6):
                        seen.add(('kind', kind))
                if not new or a > 5:
                    continue
                if not how >> 3 & 1:
                    new = [q[:4] + (new[-1][4],) for q in new]              # one colour for all: the last corner's
                t, area = r.get(6 + c, 0), r.get(0x40 + c)
                area = tuple(area >> j & 0x7ff for j in (0, 16, 32, 48)) if area is not None else (0, 575, 0, 415)
                how = ((t >> 20 & 63 if how >> 4 & 1 else 0), t >> 56 & 31, r.get(0x42 + c, 0x44) & 255 if how >> 6 & 1 else 0, r.get(0x14 + c, 0) >> 5 & 1, *area, t >> 35 & 3)
                if seen is not None:
                    seen |= {('format', how[0]), ('blend', how[2]), ('smooth', how[3]), ('area', area), ('function', how[8]), ('q', r.get(0, 0) >> 8 & 1), ('texture at', t & 0x3fff), ('test', r.get(0x47 + c)), ('clamp', r.get(8 + c)), ('offset', r.get(0x18 + c))}
                if out and out[-1][:2] == (last, how[:8]):
                    out[-1][2].extend(new)
                else:
                    out.append((last, how[:8], new))
    return out


def packets(m, picture):
    """(pictures, drawing): the first only have to be sent when they change, the second with every picture of the game"""
    o = manager(m)
    if not o:
        return [], []
    known, images, body = {255: 0}, [], []
    for k, how, corners in layers(m, o):
        if k not in known:
            p = place(m, o, k)
            known[k] = p[0] if p else 0
            if p:
                data = p[1].tobytes() + p[2].tobytes()
                images += [b'RDI1' + struct.pack('<9I', picture, p[0], len(p[1]), p[2].shape[1], p[2].shape[0], len(data), i, 0, -(-len(data) // PART)) + data[i:i + PART] for i in range(0, len(data), PART)]
        for i in range(0, len(corners), 2400):
            one = corners[i:i + 2400]
            body.append(struct.pack('<I4BI', known[k] if how[0] else 0, how[0], how[1], how[2], how[3], len(one)) + b''.join(struct.pack('<4fI', *q) for q in one))
    out, row, n = [], b'', 0
    for x in body + [None]:
        if x is None or len(row) + len(x) > 60000:
            if n:
                out.append(b'RDX1' + struct.pack('<2I', picture, n) + row)
            row, n = b'', 0
        if x:
            row, n = row + x, n + 1
    return images, out
