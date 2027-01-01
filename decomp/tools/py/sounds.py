"""sounds.py FILE [-wav FOLDER] | -scripts FOLDER... | -check FOLDER -- music and sounds from the unpacked disc (docs/sound.md). FILE is a piece of music (disc files 41-174) or a sound set
(SEQW, piece 7 of a room): prints what is in it. -wav writes the samples of a set. -scripts: which music and sounds the story scripts below the folders start. -check tests every music
file and every sound set below the unpacked disc."""
import collections, glob, os, re, struct, sys, wave

BLOCK, FRAME, RATE = 0x4e000, 1024, 48000

def crc(b):
    c = 0xffff
    for x in b:
        c ^= x << 8
        for _ in range(8): c = (c << 1 ^ 0x1021 if c & 0x8000 else c << 1) & 0xffff
    return c ^ 0xffff

class Music:
    def __init__(self, b):
        self.b = b; self.table, self.w4, self.loop_frame, self.loop_skip, self.frames, self.last, self.loop_at, self.size, self.joint, _ = struct.unpack_from('<2I4H4I', b)
    def fits(self): return 0x20 <= self.table < BLOCK and self.size % BLOCK == 0 and self.joint < 2 and self.frames > 0
    def samples(self): return (self.frames - 1) * FRAME + self.last + 1
    def loop(self): return (self.loop_frame - 1) * FRAME + self.loop_skip if self.loop_at != self.size else None
    def first(self):
        """the frames begin right behind the table, whose length is not written anywhere: the first place where frame 1 is followed by frame 2"""
        for q in range(self.table, self.table + 0x1000):
            s, n = struct.unpack_from('<2H', self.b, q + 2)
            if n == 1 and q + (s & 0x7fff) + 14 < len(self.b) and struct.unpack_from('<H', self.b, q + (s & 0x7fff) + 12)[0] == 2: return q
    def walk(self):
        """(place, length) of every frame"""
        q, n = self.first(), 1
        while q is not None and n <= self.frames and q + 8 <= len(self.b):
            if struct.unpack_from('<I', self.b, q)[0] == 0xffffffff: q = (q // BLOCK + 1) * BLOCK; continue
            s, k = struct.unpack_from('<2H', self.b, q + 2); z = (s & 0x7fff) + 8
            if k != n: return
            yield q, z
            q += z; n += 1

class Sounds:
    def __init__(self, b):
        self.b = b; self.head, self.used, self.number = struct.unpack_from('<3I', b, 4); w = self.head
        self.size, self.wav_head, _, self.wav_size = struct.unpack_from('<4I', b, w + 4); self.data = w + self.wav_head; self.instruments = []
        t = [x for x in struct.unpack_from('<4I', b, 0x20) if x != 0xffffffff]; n = min(t) // 4 if t else 0
        self.table = struct.unpack_from('<%dI' % n, b, 0x20) if 0x20 + 4 * n <= w else (); q = w + 0x20
        while q + 8 < self.data:
            z, number, at = struct.unpack_from('<3H', b, q)
            if not z: break
            self.instruments.append((number, [struct.unpack_from('<2I', b, q + at + 8 * k) for k in range((z - at) // 8)], struct.unpack_from('<6B2b', b, q + 12))); q += z
    def sample(self, at):
        """one sample as 16-bit numbers: the usual blocks of the PS2, 16 bytes = 28 numbers"""
        out, a, c, q = [], 0, 0, self.data + at
        while q + 16 <= self.data + self.wav_size:
            f, s = self.b[q] >> 4, self.b[q] & 15; k1, k2 = ((0, 0), (60, 0), (115, -52), (98, -55), (122, -60))[min(f, 4)]
            for x in self.b[q + 2:q + 16]:
                for v in (x & 15, x >> 4):
                    v = ((v ^ 8) - 8 << 12 >> min(s, 12)) + (a * k1 + c * k2 + 32 >> 6); v = max(-32768, min(32767, v)); a, c = v, a; out.append(v)
            if self.b[q + 1] & 1: break
            q += 16
        return out

def disc_files(top, a, b):
    for f in sorted(glob.glob(os.path.join(top, 'other', '*'))):
        n = os.path.basename(f)[:4]
        if n.isdigit() and a <= int(n) <= b: yield int(n), f

def main():
    p = [x for x in sys.argv[1:] if x[0] != '-']
    if not p: sys.exit(__doc__)
    if '-check' in sys.argv:
        n = good = sums = sets = starts = wrong = 0
        for k, f in disc_files(p[0], 41, 174):
            m = Music(open(f, 'rb').read()); w = list(m.walk()); n += 1; ok = len(w) == m.frames and m.size == len(m.b); good += ok
            step = max(1, len(w) // 8); s = [crc(m.b[q + 4:q + z]) == struct.unpack_from('<H', m.b, q)[0] for q, z in w[::step]]; sums += all(s)
            if n - good < 6 and not (ok and all(s)): print(f, 'does not fit', len(w), m.frames, s)
        print('%d pieces of music: %d end at the frame the head names, checksums right in %d' % (n, good, sums))
        for f in glob.glob(os.path.join(p[0], 'kods', '*', '*SEQW.bin')):
            s = Sounds(open(f, 'rb').read()); sets += 1
            for _, L, _ in s.instruments:
                for a, _ in L: starts += 1; q = s.data + a; wrong += not (a < s.wav_size and a % 16 == 0 and (a == 0 or s.b[q - 15] & 1 or s.b[q:q + 16] == bytes(16)))
        print('%d sound sets, %d samples, %d do not begin behind the end of another' % (sets, starts, wrong))
    elif '-scripts' in sys.argv:
        import storyscript
        seen = set(); C = collections.Counter(); where = collections.defaultdict(set)
        for top in p:
            for d, _, fs in os.walk(top):
                for f in fs:
                    with open(os.path.join(d, f), 'rb') as h: b = h.read(4); b = b + h.read() if b[:3] == b'EVD' or b.lower() == b'kods' else b''
                    for at in storyscript.scripts(b):
                        s = storyscript.Script(b, at); key = s.w[:s.size]
                        if key in seen: continue
                        seen.add(key)
                        for _, x, _, _ in s.lines:
                            m = re.match(r'(\w+)(?:\S*) (\w+)(?: (\w+))?', x)
                            if m and m[1] in ('music', 'sound', 'sound_set', 'echo'):
                                v = [int(y[:-1], 16) if y and y[-1] == 'h' else int(y) if y and y.isdigit() else 0 for y in m.groups()[1:]]
                                k = ('music %d' % (v[0] & 0xffff), 'volume %d' % (v[0] >> 16)) if m[1] == 'music' else ('sound', 'set %d' % (v[0] >> 16 & 31)) if m[1] == 'sound' else (m[1], str(v[0]))
                                C[k] += 1; where[k].add(os.path.relpath(d, top).split(os.sep)[0])
        print('%d scripts' % len(seen))
        for k, n in sorted(C.items(), key=lambda x: (x[0][0].split()[0], -x[1])): print('%5d  %s, %s  (%s)' % (n, *k, ' '.join(sorted(where[k])[:3])))
    else:
        b = open(p[0], 'rb').read()
        if b[:4] == b'SEQW':
            s = Sounds(b); print('set %d: %d sounds, %d instruments' % (s.number, len({x for x in s.table if x < s.used}), len(s.instruments)))
            for number, L, r in s.instruments:
                for k, (at, more) in enumerate(L):
                    v = s.sample(at); print('  instrument %04x: sample at %x, %d numbers, pitch %+d %+d' % (number, at, len(v), r[6], r[7]))
                    if '-wav' in sys.argv:
                        os.makedirs(p[1], exist_ok=True); w = wave.open(os.path.join(p[1], '%04x_%d.wav' % (number, k)), 'wb'); w.setnchannels(1); w.setsampwidth(2)
                        w.setframerate(max(4000, int(RATE * 2 ** ((r[6] + r[7] / 100) / 12)))); w.writeframes(struct.pack('<%dh' % len(v), *v)); w.close()
        else:
            m = Music(b)
            if not m.fits(): sys.exit('neither music nor a sound set')
            l = m.loop(); print('%.1f s, %d frames, %s%s' % (m.samples() / RATE, m.frames, 'then again from %.3f s' % (l / RATE) if l is not None else 'once', ', left and right as sum and difference' if m.joint else ''))

if __name__ == '__main__': main()
