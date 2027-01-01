"""disc.py ISO | ISO FILE [FOLDER] [-raw] | ISO -check [PART PARTS] -- the files of the disc by the game's own numbers (docs/disc.md). FILE is a number, or room:31, person:12, music:16, scripts:5.
Alone it lists what is where. With FILE it shows what is inside, packs within packs too; with FOLDER it writes every piece there, unpacked (-raw: as it is on the disc). -check unpacks every file."""
import os, struct, sys

SECTOR, TABLE = 2048, 0x78d83
_key = None

def key(path=''):
    """the 16 bytes that open the scrambled files, 19e9f0 in memory. They stand nowhere here: tools/game_files/disc_key.py of this repository works them out from your own disc"""
    global _key
    if _key is None:
        if path: os.environ['RADIATA_ISO'] = os.path.abspath(path)
        import importlib.util
        folder = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'tools', 'game_files'))
        # its module rs has the name of one here: it gets its own for the moment
        ours, sys.path[:] = {n: sys.modules.pop(n, None) for n in ('rs', 'disc_key')}, [folder] + sys.path
        spec = importlib.util.spec_from_file_location('disc_key', os.path.join(folder, 'disc_key.py')); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
        _key = m.key(); sys.path.remove(folder)
        for n, old in ours.items():
            sys.modules.pop(n, None)
            if old: sys.modules[n] = old
    return _key
PEOPLE = ((1, 304, 1206), (1001, 1176, 1511), (2001, 2250, 1688), (3001, 3186, 1939), (4001, 4299, 2126))
WHAT = ((1, 1, 'programs for the sound processor'), (2, 2, 'main program'), (3, 3, 'sounds that are always there'), (4, 4, 'letters of the debug text'), (5, 5, 'index: small packs and the lists for other files'),
        (6, 7, 'left over from a hard-disk version'), (8, 16, 'films'), (18, 25, 'basic tables'), (26, 26, 'letters'), (27, 31, 'programs: title, field, fight and their parts'),
        (32, 41, 'empty programs'), (42, 175, 'music'), (176, 180, 'sounds and speech'), (181, 181, 'vibration'), (182, 187, 'packs: fights, plans, figures'), (188, 188, 'sounds'), (189, 201, 'pictures by list'),
        (203, 203, 'flat pictures'), (204, 204, 'texts of the menus'), (205, 205, 'small portraits of people'), (206, 1205, 'rooms'), (1206, 2425, 'persons'), (2426, 4425, 'files for script and fight'))

def number(s):
    k, _, n = s.rpartition(':'); n = int(n)
    if k == 'person':
        for a, b, base in PEOPLE:
            if a <= n <= b: return base + n - a + 1
        sys.exit('no person has this number')
    return n + {'': 0, 'room': 206, 'music': 41, 'scripts': 2425}[k]

class Disc:
    def __init__(self, path):
        self.f = open(path, 'rb'); os.environ.setdefault('RADIATA_ISO', os.path.abspath(path)); w = list(struct.unpack('<13824I', self.read(TABLE, 0xd800))); self.at, self.size, self.hdd = w[:0x1200], w[0x1200:0x2400], w[0x2400:]; k = key = 0x13578642; m = 0xffffffff
        for j in range(0x1200):
            self.at[j] ^= k; k = (k ^ k << 1) & m; self.size[j] ^= k; k = ~k & m ^ key; self.hdd[j] ^= k; k = (k ^ k << 2 ^ key) & m
        self.at[0] = TABLE
    def read(self, sector, size): self.f.seek(sector * SECTOR); return self.f.read(size)
    def file(self, n): return self.read(self.at[n], (self.size[n] & 0xffffff) * SECTOR)
    def numbers(self): return [n for n in range(1, 0x1200) if self.size[n] & 0xffffff]

def unpack(d, p=0):
    """one SLZ or SLE block -> bytes. Types: 0 stored, 1 bytes, 2 bytes with runs, 3 words of 16 bits"""
    kind, packed, size = d[p + 3], *struct.unpack_from('<2I', d, p + 4); q = p + 16
    if d[p:p + 3] == b'SLE': k = key(); d = bytes((x - (3 + 3 * i) & 255) ^ k[i & 15] for i, x in enumerate(d[q:q + packed])); q = 0
    if kind == 0: return d[q:q + size]
    out = bytearray(); bits = left = 0
    if kind == 3:
        while len(out) < size:
            if not left: bits, left = d[q] | d[q + 1] << 8, 16; q += 2
            t = d[q:q + 2]; q += 2; lit = bits & 1; bits >>= 1; left -= 1
            if lit: out += t; continue
            v = t[0] | t[1] << 8; far = (v & 0xfff) * 2; n = ((v >> 12) + 2) * 2
            if not far: break
            if far > len(out): raise ValueError('copy from before the beginning')
            out += out[-far:][:n] if far >= n else (bytes(out[-far:]) * (n // far + 1))[:n]
        return bytes(out[:size])
    while len(out) < size:
        if not left: bits, left = d[q], 8; q += 1
        lit = bits & 1; bits >>= 1; left -= 1
        if lit: out.append(d[q]); q += 1; continue
        a, b = d[q], d[q + 1]; q += 2; n = b >> 4
        if kind == 2 and n == 15:
            if b & 15: out += bytes([a]) * ((b & 15) + 3)
            else: out += bytes([d[q]]) * (a + 19); q += 1
            continue
        far = a | (b & 15) << 8
        if not 0 < far <= len(out): raise ValueError('copy from before the beginning')
        for _ in range(n + 3): out.append(out[-far])
    return bytes(out[:size])

def pack(d):
    """(number, key or None, place, size) of each piece of a Kods pack; the pieces it leaves out are skipped"""
    h, = struct.unpack_from('<I', d, 4); n, shift, short, keys = h & 0xffff, h >> 16 & 15, h >> 20 & 3, h >> 29 & 1
    t = struct.unpack_from('<%d%s' % (n * (1 + keys), 'H' if short else 'I'), d, 8); start = 8 + len(t) * (2 if short else 4); none = 0xffff if short else 0xffffffff
    p = [None if x == none else start + (x << shift) for x in t[:n]]
    places = sorted({x for x in p if x is not None})
    for i in range(n):
        if p[i] is None: continue
        end = next((x for x in places if x > p[i]), len(d))
        if i < n - 1 and end > p[i] or any(d[p[i]:end]): yield i, t[n + i] if keys else None, p[i], end - p[i]   # the last entry is mostly the end, sometimes a piece

def kind(d):
    if d[:4] == b'Kods': return 'pack'
    if d[:2] == b'SL' and d[2:3] in b'ZE' and d[3] < 4: return d[:3].decode() + str(d[3])
    s = d[:4].rstrip(b'\0'); return s.decode() if len(s) > 1 and all(48 <= c < 123 for c in s) else 'data'

def extent(d, p):
    """how long the pack or packed block at p is, 0 = it is neither"""
    k = kind(d[p:p + 16])
    if k == 'pack':
        h, = struct.unpack_from('<I', d, p + 4); n, short, keys = h & 0xffff, h >> 20 & 3, h >> 29 & 1; w = 2 if short else 4
        end = int.from_bytes(d[p + 8 + (n - 1) * w:p + 8 + n * w], 'little'); return 0 if end == (1 << 8 * w) - 1 else 8 + n * (1 + keys) * w + (end << (h >> 16 & 15))
    if k[:2] == 'SL':
        q = p
        while step := struct.unpack_from('<I', d, q + 12)[0]:
            q += step
            if q + 16 > len(d): return 0                    # only looked like one, as in a film
        return q - p + 16 + struct.unpack_from('<I', d, q + 4)[0]
    if k == 'SEQW': w = struct.unpack_from('<I', d, p + 4)[0]; return w + struct.unpack_from('<I', d, p + w + 4)[0] if d[p + w:p + w + 4] == b'WAV ' else 0
    return 0

def parts(d):
    """(sector, bytes): a file is one thing, or many one behind the other, each at the start of a sector. Then a list in another file says where each is"""
    p = 0
    while p < len(d):
        n = extent(d, p)
        if not n:                                           # no length in it: up to the next sector where something known begins
            q = p + SECTOR
            if kind(d[p:p + 16]) == 'pack':                 # its last entry is marked as missing: it goes on to the next pack behind its last piece
                q = p + max((x[2] for x in pack(d[p:])), default=0); q += max(extent(d, q), 1); q = -(-q // SECTOR) * SECTOR
            n = next((x for x in range(q, len(d), SECTOR) if extent(d, x) or kind(d[x:x + 16]) == 'pack'), len(d)) - p
        end = p + n
        if kind(d[p:p + 16]) == 'pack' and any(d[end:-(-end // SECTOR) * SECTOR]):                  # the last entry is a piece as well
            n = next((q for q in range(-(-end // SECTOR) * SECTOR, len(d), SECTOR) if extent(d, q) or kind(d[q:q + 16]) == 'pack'), len(d)) - p
        yield p // SECTOR, d[p:p + n]; p = -(-(p + n) // SECTOR) * SECTOR
        while p < len(d) and not any(d[p:p + SECTOR]): p += SECTOR     # a table may begin with zeros

def pieces(d, name='', raw=False):
    """(name, kind, bytes) of everything in a file, down to what is no pack any more"""
    k = kind(d)
    if k == 'pack':
        for i, key, p, z in pack(d): yield from pieces(d[p:p + z], '%s%d%s' % (name and name + '.', i, '' if key is None else '_%x' % key), raw)
    elif k[:2] == 'SL' and not raw:
        p, i = 0, 0; chain = struct.unpack_from('<I', d, 12)[0]
        while True:
            yield from pieces(unpack(d, p), name + ('-%d' % i if chain else ''), raw); step, = struct.unpack_from('<I', d, p + 12); p += step; i += 1
            if not step or kind(d[p:p + 4]) == 'data': break
    else: yield name or '0', k, d

def main():
    p = [x for x in sys.argv[1:] if x[0] != '-']
    if not p: sys.exit(__doc__)
    D = Disc(p[0]); N = D.numbers()
    if '-check' in sys.argv:
        part, of = (int(p[1]), int(p[2])) if len(p) > 2 else (0, 1); files = got = 0; bad = []
        for n in N[part::of]:
            files += 1
            try:
                for _, x in parts(D.file(n)):
                    for _ in pieces(x): got += 1
            except Exception as e: bad.append((n, repr(e)[:60]))
        print('%d files, %d pieces, %d files with trouble %s' % (files, got, len(bad), bad[:12]))
    elif len(p) == 1:
        for a, b, what in WHAT:
            L = [n for n in N if a <= n <= b]; s = sum(D.size[n] & 0xffffff for n in L) * SECTOR; print('%4d-%-4d %5d files %8.1f MB  %s' % (a, b, len(L), s / 1048576, what))
    else:
        n = number(p[1])
        if n not in N: sys.exit('file %d is empty' % n)
        print('file %d: sector %d, %d bytes' % (n, D.at[n], (D.size[n] & 0xffffff) * SECTOR))
        for at, x in parts(D.file(n)):
            if at: print('  -- at sector %d' % at)
            for name, k, d in pieces(x, raw='-raw' in sys.argv):
                print('  %-16s %-5s %d' % (name, k, len(d)))
                if len(p) > 2: os.makedirs(p[2], exist_ok=True); open(os.path.join(p[2], '%04d_%s%s_%s.bin' % (n, '%d_' % at if at else '', name, k)), 'wb').write(d)

if __name__ == '__main__': main()
