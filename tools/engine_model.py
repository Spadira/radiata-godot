"""Models of mods for the engine's own picture: MOD/engine/*.rmp, read by player_models.cpp in the engine.

originals(b)     every batch of a graphics file: (mesh, see-through, bytes)
apart(batch)     its columns; together(columns, rows) writes them again, also only some of the corners
pack(b, entries)  the file: [(offset of the original batch in b, [new batches])]
"""
import os, struct
import numpy as np
import batch as W
import disc
import roomfile as R
from rooms import file_of

FIRST, LAST = 1083, 2293                              # the files of figures

S = struct.unpack_from


def graphics(name, folder, iso):
    """the graphics file of rooms/a3 or persons/1083_1"""
    import glob
    kind, n = name.split('/')
    if kind == 'rooms':
        return open(glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file_of(int(n, 16))))[0], 'rb').read()
    n = [int(x) for x in n.split('_')] + [0]
    place = disc.sectors(folder)[n[0]]
    return disc.outfits(iso, place)[n[1]] if FIRST <= n[0] <= LAST else next(x for k, x in disc.blocks(iso, place) if k == n[1])      # loose objects: a block of any file


# as told above
def originals(b):
    for o, clear, q, size in places(b):
        yield o, clear, b[q:q + size]


def places(b):
    """every batch: (mesh, see-through, offset, length)"""
    for o, tag, _ in R.chunks(b):
        if tag != 'FPS' or not S('<I', b, o + 0x44)[0]:
            continue
        parts, left = S('<2I', b, o + 16), S('<I', b, o + 0x44)[0]
        ends = sorted([p for p in parts if p]) + [S('<I', b, o + 4)[0] + 16]
        for p, end in zip(ends, ends[1:]):
            q = o + p + 16
            while left and q + 64 <= o + end and S('<I', b, q)[0] == 0x6d078000:
                size = S('<H', b, q + 4)[0]
                yield o, p == parts[1], q, size
                q, left = q + size, left - 1
        if left:
            raise ValueError('%d batches missing at %x' % (left, o))


# as told above; a column is (command, rows) or, if a part is the same for all corners, (command, rows, that part, mask)
def apart(b):
    c = W.commands(b)
    d, i = dict(head=None, loose=S('<4h', b, 12), tail=S('<12H', b, 36)), 1
    if c[1][1] == 0x6c and c[1][3] == 0x8007:
        d['head'], i = c[1][4], 2
    d['strips'], base = list(c[i][4][:c[i][2]]), 21 + c[i][2]
    n, i, names = sum(d['strips']), i + 2, ('normal', 'uv', 'colour', 'place')
    while c[i][1] != 1:
        x, row = c[i], None
        if x[1] == 0x20:
            mask, row, x, i = S('<I', x[4])[0], S('<4I', c[i + 1][4]), c[i + 2], i + 4
        size = W.SIZE[x[1] & 15]
        d[names[(x[3] & 0x3ff) - base]] = x[1], np.frombuffer(x[4][:size * n], 'u1').reshape(n, size), *([row, mask] if row else [])
        i += 1
    d['after'] = [(x[1], (x[3] & 0x3ff) - base - 4 * n, x[4]) for x in c[i + 1:]]
    return d


def together(d, strips=None, head=True):
    """strips: which of them, all if None"""
    begin = np.concatenate([[0], np.cumsum(d['strips'])])
    which = range(len(d['strips'])) if strips is None else strips
    rows = np.concatenate([np.arange(begin[k], begin[k + 1]) for k in which])
    n, base = len(rows), 21 + len(which)

    # the chosen corners of a column, as batch.write takes them; None = the batch has no such column
    def column(name):
        x = d.get(name)
        if x is None:
            return None
        data = x[1][rows].tobytes()
        return ('row', x[2], x[0], data, x[3]) if len(x) > 2 else (x[0], data)

    after, tail = b'', list(d['tail'])
    for k in (0, 1):                                      # the row where the weights begin: 1 = one for each corner, 0 = the same for all
        if tail[k]:
            tail[k] = base + 4 * n + 3
    for cmd, at, data in d['after']:
        if len(data) == 16 * len(d['place'][1]):
            data = np.frombuffer(data, 'u1').reshape(-1, 16)[rows].tobytes()
        after += struct.pack('<I', cmd << 24 | len(data) // 16 << 16 | 0x8000 | base + 4 * n + at) + data
    return W.write([d['strips'][k] for k in which], column('normal'), column('uv'), column('colour'), column('place'), d['head'] if head else None, after, d['loose'], struct.pack('<12H', *tail))


# a checksum of 64 bits (FNV-1a), as the engine makes it
def total(b):
    h = 14695981039346656037
    for x in b:
        h = (h ^ x) * 1099511628211 & 0xffffffffffffffff
    return h


def sign(b, q):
    """what a batch is known by: its head, and the picture places, or the colours of a batch without. Not normals and positions: a moving face changes them"""
    uv, colour, n = S('<H', b, q + 28)[0], S('<H', b, q + 30)[0], S('<H', b, q + 22)[0]
    a = uv or colour
    return a, a + (4 * n if uv else n)


class Moving(bytes):
    """a batch of a face that moves. moves: (4 = decimals, 2 = whole numbers; per corner: its place in this batch, 3 places of corners in the file it follows, how much of each, what is added)"""
    moves = None


def pack(b, entries):
    """entries: [(offset of the original in b, [new batches])]"""
    all_, twins = [q for _, _, q, _ in places(b)], {}
    key = {}
    for q in all_:
        a, z = sign(b, q)
        key[q] = b[q:q + 64] + b[q + a:q + z]
        twins.setdefault(key[q], []).append(q)
    out = bytearray(b'RMP2' + struct.pack('<I', len(entries)))
    for q, new in entries:
        near, others = 0, [x - q for x in twins[key[q]] if x != q]
        if others:                                         # the same batch in another mesh (doors, wheels): a batch near by tells them apart
            near = next((p - q for p in sorted(all_, key=lambda p: abs(p - q)) if p != q and all(b[p + d:p + d + 64] != b[p:p + 64] for d in others)), 0)
        a, z = sign(b, q)
        out += b[q:q + 64] + struct.pack('<2IQi', a, z, total(b[q + a:q + z]), near) + (b[q + near:q + near + 64] if near else bytes(64)) + struct.pack('<I', len(new))
        out += b''.join(struct.pack('<I', len(x)) + x for x in new)
    moving = [(i, k, q, x.moves) for i, (q, new) in enumerate(entries) for k, x in enumerate(new) if getattr(x, 'moves', None)]
    if moving:                                             # the game moves the corners of a face in its memory; those of the new batches follow them
        out += b'MOVE' + struct.pack('<I', len(moving))
        for i, k, q, (size, corners) in moving:
            out += struct.pack('<4I', i, k, size, len(corners))
            out += b''.join(struct.pack('<I3i6f', at, *(int(s) - q for s in sources), *share, *base) for at, sources, share, base in corners)
    return bytes(out)


# writes the file for the engine; it appears only when it is whole
def save(path, b, entries):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path + '.new', 'wb').write(pack(b, entries))
    os.replace(path + '.new', path)                    # the running game never sees half a file
