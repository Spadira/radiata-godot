"""What all readers share, the packs (Kods), and the index of the disc (file 5).

A reader takes the bytes of one piece and returns [(place, length, what)] for all it has understood. It raises an error when a rule of the format does not hold.
READERS of a module: {name: (test, reader)}. test(r) says whether a piece is of this format; r = {file, sector, piece, kind}: number of the file, sector in it, number inside the packs, first letters."""
import os, struct, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'py'))
import disc

S = struct.unpack_from
SECTOR = 2048
def u16(d, p): return S('<H', d, p)[0]
def s16(d, p): return S('<h', d, p)[0]
def u32(d, p): return S('<I', d, p)[0]
def f32(d, p): return S('<f', d, p)[0]

def need(ok, what, *more):
    if not ok: raise ValueError(' '.join([str(what)] + ['%x' % x if isinstance(x, int) else str(x) for x in more]))

def zeros(d, a, b, what='filler: zero'):
    """the bytes from a to b, which have to be 0"""
    need(0 <= a <= b <= len(d) and not any(d[a:b]), what + ' is not zero at', a); return [(a, b - a, what)] if b > a else []

def mark(*kinds): return lambda r: r['kind'] in kinds
def whole(*files): return lambda r: r['file'] in files
def at(file, sector, pieces): return lambda r: (r['file'], r['sector']) == (file, sector) and r['piece'] in pieces.split()

def pack(d, p=0):
    """a Kods pack at p: length of its head and tables, places of its parts counted from p (None = missing), keys (None = it has none)"""
    need(d[p:p + 4] == b'Kods', 'no pack at', p); h = u32(d, p + 4); n, shift, short, keys = h & 0xffff, h >> 16 & 15, h >> 20 & 3, h >> 29 & 1; need(short < 2, 'size of a place')
    t = S('<%d%s' % (n * (1 + keys), 'H' if short else 'I'), d, p + 8); none = 0xffff if short else 0xffffffff; end = 8 + len(t) * (2 if short else 4)
    return end, [None if x == none else end + (x << shift) for x in t[:n]], t[n:] if keys else None

def index(d):
    """File 5: a pack of 32 parts that say where things begin in other files. Parts 2 to 6 are packed: a pack with ten entries for each person"""
    end, parts, _ = pack(d); L = [(0, end, 'head and places')]
    for k, p in enumerate(parts):
        if p is None: continue
        if 2 <= k <= 6:
            x = disc.unpack(d, p); L += [(p, 16, 'head of a packed block'), (p + 16, u32(d, p + 4), 'packed list of the parts of the persons')]; e, inner, _ = pack(x); seen = bytearray(len(x)); seen[:e] = b'\1' * e
            for q in inner[:-1] if inner[-1] == len(x) else inner:
                if q is not None: n = pack(x, q)[0]; need(not any(seen[q:q + n]), 'list twice at', q); seen[q:q + n] = b'\1' * n
            need(not any(b and not s for b, s in zip(x, seen)), 'rest in the list of the persons')
        else: L.append((p, pack(d, p)[0], 'pack of head, places and keys; what it speaks of is in another file'))
    return L

def lists(d):
    """the parts of file 5 that are plain lists: {part: [(place in the other file, length, key)]}. Equal places = nothing there"""
    out = {}
    for k, p in enumerate(pack(d)[1]):
        if p is None or 2 <= k <= 6: continue
        end, places, keys = pack(d, p); known = [(x - end, keys and keys[i]) for i, x in enumerate(places) if x is not None]; out[k] = [(a, b - a, key) for (a, key), (b, _) in zip(known, known[1:]) if b > a]
    return out
