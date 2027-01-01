"""savefile.py FILE [-people] [-flags] | -plain FILE OUT | -pack PLAIN OUT -- a saved game (BASLUS-21262-NN, docs/save-data.md) as text. FILE may also be a saved memory image of
the game. -plain writes the unscrambled file, -pack makes a valid save of it again (new checksums). OUT must not exist: a save is never written over."""
import os, struct, sys

SIZE, PEOPLE, PERSON = 0x2b300, 0x8f4, 0x23c
POLY = 0x4c11db7
TABLE = []
for n in range(256):
    c = n << 24
    for _ in range(8): c = (c << 1 ^ (POLY if c >> 31 else 0)) & 0xffffffff
    TABLE.append(c)
def crc(*parts):
    c = 0xffffffff
    for p in parts:
        for b in p: c = (c << 8 & 0xffffffff) ^ TABLE[c >> 24 ^ b]
    return ~c & 0xffffffff
def scramble(d):
    """the same way in and out: three stretches, each with its own start value, which is not scrambled itself"""
    d = bytearray(d)
    for start, end in ((0, 0x70), (0x80, 0x8f0), (PEOPLE, 0x2b270)):
        key = struct.unpack_from('<I', d, end)[0]
        for o in range(start, end, 4): struct.pack_into('<I', d, o, struct.unpack_from('<I', d, o)[0] ^ key); key = key + POLY & 0xffffffff
    return bytes(d)
def sums(d): return crc(d[:0x74]), crc(d[:0x2b274], d[0x2b278:0x2b298])

class Save:
    """d: header and people as in the file; g: the saved part"""
    def __init__(self, d):
        self.image = None
        if len(d) == SIZE: self.d = d; self.g = d[0x80:0x8f4]
        else:
            u = lambda a: struct.unpack_from('<I', d, 0x1c + a)[0]; at = u(0x37f9b4); people = u(u(u(0x37fe88) + 0x54) + 0x20); self.image = at
            self.g = d[0x1c + at:0x1c + at + 0x874]; self.d = bytes(0x80) + self.g + b''.join(d[0x1c + people + i * 0x370 + 0xc:][:PERSON] for i in range(0x131)); self.d += bytes(SIZE - len(self.d))
    def u16(self, o): return struct.unpack_from('<H', self.g, o)[0]
    def u32(self, o): return struct.unpack_from('<I', self.g, o)[0]
    def flag(self, n, count=1): return sum((self.u32(0x10 + 4 * (n + i >> 5)) >> (n + i & 31) & 1) << i for i in range(count))
    def var(self, n): return struct.unpack_from('<i', self.g, 0x410 + 4 * n)[0]
    def clock(self, k): t = self.u32(8 + 4 * k); return 'day %d %02d:%02d' % (t // 5184000 + 1, t // 216000 % 24, t // 3600 % 60)
    def person(self, i): return self.d[PEOPLE + i * PERSON:PEOPLE + (i + 1) * PERSON]
    def show(self, people, flags):
        p = lambda o, f='<I': struct.unpack_from(f, self.d, o)[0]
        if self.image is None:
            t = p(0x54); print('save no. %d of %04d-%02d-%02d %02d:%02d, played %d:%02d hours, leader level %d' % (p(0x50), p(0x4e, '<H'), self.d[0x4d], self.d[0x4c], self.d[0x4b], self.d[0x4a], t // 3600, t // 60 % 60, self.d[0x5b]))
        w = self.u32(0); k = w >> 29 & 1; print('calendar %d counts: %s, %s; the other: %s, %s' % (k, self.clock(k), 'runs' if w >> 30 + k & 1 else 'stands', self.clock(1 - k), 'runs' if w >> 31 - k & 1 else 'stands'))
        print('vibration %d, 16:9 %d, sound %d, red green blue dark %s' % (w & 1, w >> 1 & 1, w >> 2 & 3, ' '.join('%x' % x for x in self.g[4:8]))); print('comes back to room %d, way %d; after the fight scene %d, script %d' % (self.u16(0x84a) & 0x3ff, self.u16(0x84a) >> 10, self.u16(0x84c), self.u16(0x84e) & 0x7fff))
        print('leader %d, party %s' % (self.u16(0x830), ' '.join(str(self.u16(0x834 + 4 * i)) for i in range(5)))); print('angles of the four loudspeakers ' + ' '.join('%g' % (struct.unpack_from('<f', self.g, 0x854 + 4 * i)[0] * 57.29578) for i in range(4)))
        print('variables: ' + ' '.join('%d=%d' % (i, self.var(i)) for i in range(256) if self.var(i)))
        if flags:
            on = [i for i in range(8192) if self.flag(i)]; out = []
            for i in on:
                if out and out[-1][1] == i - 1: out[-1][1] = i
                else: out.append([i, i])
            print('%d flags set: ' % len(on) + ' '.join('%x' % a if a == b else '%x-%x' % (a, b) for a, b in out))
        for i in range(1, 0x131) if people else sorted({self.u16(0x834 + 4 * i) for i in range(5)} - {0}):
            r = self.person(i); q = lambda o, f='<h': struct.unpack_from(f, r, o)[0]
            print('%4d level %d HP %d/%d ATK %d DEF %d EVA %d LUK %d exp %d money %d affection %d things %s' % (i, r[0x25], q(0, '<i'), q(4, '<i'), q(0x14), q(0x18), q(0x1c), q(0x20), q(0x50, '<i'), q(0x5c, '<i'), q(0x7a),
                  ' '.join('%d%s%s' % (q(o, '<H'), 'x%d' % r[o + 2] if r[o + 2] > 1 else '', '*' if r[o + 3] & 1 else '') for o in range(0x84, 0x23c, 4) if q(o, '<H'))))

if __name__ == '__main__':
    a = [x for x in sys.argv[1:] if x[0] != '-']; d = open(a[0], 'rb').read()
    if '-plain' in sys.argv or '-pack' in sys.argv:
        if len(d) != SIZE: sys.exit('not a save: %d bytes instead of %d' % (len(d), SIZE))
        if '-pack' in sys.argv: d = bytearray(d); d[0x74:0x78] = struct.pack('<I', crc(d[:0x74])); d[0x2b274:0x2b278] = struct.pack('<I', sums(d)[1])
        with open(a[1], 'xb') as h: h.write(scramble(d))
        sys.exit()
    if len(d) == SIZE:
        d = scramble(d); have = struct.unpack_from('<I', d, 0x74)[0], struct.unpack_from('<I', d, 0x2b274)[0]; ok = [x == y for x, y in zip(have, sums(d))]
        print('mark %s version %d, checksums %s' % (d[0x43:0x3f:-1].decode('latin1'), struct.unpack_from('<I', d, 0x44)[0], 'right' if all(ok) else 'WRONG %s' % ok))
    Save(d).show('-people' in sys.argv, '-flags' in sys.argv)
