"""export_walk.py [--disc FOLDER] [--out FOLDER]
What walking needs beside the pictures, out of the unpacked disc:
  OUT/rooms/a3/walk.json      the whole floor (four layers, walls, places), the rails of the camera and the walls that fade when it comes near
  OUT/rooms/a3/motion.json    what moves in the room: doors, wheels, water, sky, light over the day; for motion.gd
                              and OUT/rooms/a3/walk.json also holds the list of doors: conditions, own script, where to
  OUT/moves/1083.json         movements of a figure that stand in its own file: number -> length and tracks
Numbers stay the game's own: 1 = a centimetre, heights grow downwards, time in 1/60 seconds. The meaning of everything: docs/walking.md, camera.md and motions.md of radiata-decomp."""
import argparse, glob, json, math, os, struct, sys
from concurrent.futures import ProcessPoolExecutor
import told

import numpy as np
import roomfile as R
from export_room import HERE, file_of

S = struct.unpack_from
PLACE, TURN, SIZE, VIEW, FACE = 'place', 'turn', 'size', 'view', 'face'
# kind of a track -> what it sets, form of its keys, bytes of a key
KINDS = {0: (PLACE, 'curve', 48), 1: (PLACE, 'line', 16), 2: (PLACE, 'curve', 48), 7: (SIZE, 'curve', 48), 8: (SIZE, 'line', 16), 9: (SIZE, 'curve', 48),
         3: (TURN, 'uneven', 32), 4: (TURN, 'arc', 32), 5: (TURN, 'uneven', 32), 6: (TURN, 'double', 48), 309: (TURN, 'short', 8), 336: (TURN, 'middle', 12),
         45: (VIEW, 'line', 8), 46: (VIEW, 'line', 8), 47: (VIEW, 'curve', 16), 62: (FACE, 'line', 8), 63: (FACE, 'line', 8), 64: (FACE, 'curve', 16)}


# a name of the disc, up to its first 0
def name(b):
    return b.split(b'\0')[0].decode('cp932', 'replace')


def keys(b, p, n, what, form, size):
    """each key: time, value ..., then what its form needs beside it (curve: in, out; uneven: in, out; double: the second turn)"""
    out = []
    for o in range(p, p + n * size, size):
        if form in ('short', 'middle'):
            v = S('<4h', b, o) if form == 'short' else [int.from_bytes(b[o + 3 * j:o + 3 * j + 3], 'little', signed=True) for j in range(4)]
            x = [c / (32768 if form == 'short' else 8388608) for c in v[:3]]
            out.append([v[3], *x, math.sqrt(max(0, 1 - sum(c * c for c in x)))])
            continue
        f = S('<%df' % (size // 4), b, o)
        if what == TURN:
            out.append([f[0], *f[4:8]] + (list(f[1:3]) if form == 'uneven' else list(f[8:12]) if form == 'double' else []))
        elif size in (8, 16) and what in (VIEW, FACE):
            out.append(list(f))
        else:
            out.append([f[3], *f[:3]] + ([*f[4:7], *f[8:11]] if form == 'curve' else []))
    return [[round(x, 6) if math.isfinite(x) else 0 for x in k] for k in out]


def table(b):
    """place of the table of contents of a FAS piece, or -1"""
    h = b.find(b'HFAS')
    while h >= 0 and not (h + 0x30 <= len(b) and S('<I', b, h + 8)[0] <= h and b[h - S('<I', b, h + 8)[0]:][:3] == b'FAS'):
        h = b.find(b'HFAS', h + 4)
    return h


# in rooms: kind -> what, is it one of three axes, numbers in a key, straight?
ROOM = {}
for first, what, single, wide in ((0, PLACE, 0, 3), (7, SIZE, 0, 3), (22, 'opacity', 0, 1), (37, 'colour', 0, 3), (42, 'colour a', 0, 1), (48, 'lamp', 0, 1), (51, 'lamp colour', 0, 3), (65, 'slide', 1, 1),
                                  (68, 'tint', 0, 3), (73, 'tint a', 0, 1), (249, 'drift', 0, 1), (252, 'drift', 0, 1), (255, 'stream', 0, 1), (258, 'stream', 0, 1)):
    for i in range(3):                                                       # the first of three is a value only put in place; in some its keys have the form with curves
        ROOM[first + i] = what, single, wide, i == 1 or i == 0 and first not in (0, 7, 22)
for first, what, wide in ((10, PLACE, 1), (12, TURN, 1), (14, SIZE, 1), (40, 'colour', 1), (54, 'lamp colour', 1), (71, 'tint', 1), (80, 'colour', 1), (83, 'colour', 1), (85, 'number', 1), (87, 'number', 1), (28, 'mark', 1), (91, 'rate', 1)):
    ROOM[first], ROOM[first + 1] = (what, 1, wide, True), (what, 1, wide, False)
ROOM[79] = ROOM[82] = 'colour', 0, 3, False


def moving(b, ns):
    """What moves in a room (motion.gd). dict(length, nodes, free):
    nodes  every node that moves or hangs on one that does: [number, the one above, matrix of that one if it stands still, turn, place, size, only by order?, tracks]
    free   the same tracks for names that are no node: colour of the room, of the fog and so on
    a track: [what, axis or -1, form of its keys, before, after, keys]"""
    h = table(b)
    if h < 0 or not ns:
        return None
    start = h - S('<I', b, h + 8)[0]
    n, _, version, length = S('<IIIf', b, h + 16)
    ring, found, free = R.Ring(x['name'] for x in ns), {}, {}
    for o in S('<%dI' % n, b, h + 0x30) if version == 9 else ():
        q = start + o
        node, alone, count = name(b[q:q + 16]), S('<I', b, q + 16)[0] & 0x10, S('<h', b, q + 20)[0]
        here = ring.find(node) if b[q + 0x23] < 0xe0 else None
        q += 32
        out = []
        for _ in range(count):
            before, after, axis, target, kind, many, size, _, extra = S('<BBBBhhiBB', b, q)
            if 65 <= kind <= 75 and extra != 2:                  # names no tint and no moved texture of the mesh, so the game finds nothing to set: most such tracks
                pass
            elif many > 0 and kind in ROOM:
                what, single, wide, straight = ROOM[kind]
                each = (size - 16) // many if many == 1 else (8 if wide == 1 else 16) if straight else (16 if wide == 1 else 48)      # a single one is filled up
                k = []
                for p in range(q + 16, q + 16 + many * each, each):
                    f = S('<%df' % (each // 4), b, p)
                    v = [f[0], f[1]] + ([] if straight else list(f[2:4])) if wide == 1 else [f[3], *f[:3]] + ([] if straight else [*f[4:7], *f[8:11]])
                    k.append([round(x, 6) if math.isfinite(x) else 0 for x in v])
                out.append([what, (kind - 249) // 3 % 2 if what in ('drift', 'stream') else axis if single else -1, 'line' if straight else 'curve', before, after, k])
            elif many > 0 and KINDS.get(kind, ('',))[0] == TURN:
                out.append([TURN, -1, KINDS[kind][1], before, after, keys(b, q + 16, many, *KINDS[kind])])
            q += size
        if not out or node.startswith(('RailCam', 'AnimCam', 'BttlCam')):
            continue
        if here is not None:
            by_order = alone or node.startswith('EVA_')                      # the motion of the room leaves these out (Room_Start)
            found[here] = [int(bool(by_order)), out]
        else:
            free[node] = out
    up = {c: i for i, x in enumerate(ns) for c in x['rest'] if c < len(ns)}
    world, nodes = None, []
    for i, x in enumerate(ns):
        k, moves = i, False
        while k is not None:
            moves = moves or k in found and any(t[0] in (PLACE, TURN, SIZE) for t in found[k][1])
            k = up.get(k)
        if not moves and i not in found:
            continue
        world = world or R.world(ns)
        above = up.get(i, -1)
        nodes.append([i, above, np.nan_to_num(world[above][0][:3]).reshape(-1).round(5).tolist() if above >= 0 else [], *([round(v, 6) if math.isfinite(v) else 0 for v in x[w]] for w in ('rot', 'pos', 'scale')), *found.get(i, [1, []])])
    return dict(length=length, nodes=nodes, free=free) if nodes or free else None


def doors(b):
    """[number, own script (0 = just leads there), room, way in, [[kind of condition, two words]]]; of several with one number the first whose conditions hold counts (Doors_Update)"""
    out = []
    for o in range(0x80, 0x80 + 0x28 * (S('<I', b, 8)[0] if len(b) > 0x80 else 0), 0x28):
        if o + 0x28 <= len(b):
            to, number, script = S('<HBB', b, o + 0x24)
            out.append([number & 63, script, '%x' % (to & 0x3ff) if to & 0x3ff else '', to >> 10, [[b[o + 0x20 + i], *S('<2I', b, o + 8 * i)] for i in range(4) if b[o + 0x20 + i]]])
    return out


def air(b):
    """Head of the scene: colour of the room, then None or the fog [colour of the fog 0 to 1 (3), value far, value near (255 = clear), near, far]. motion.json can change all this by the hour"""
    for o, t, size in R.chunks(b):
        q = o + 0x10
        while t == 'FSS' and q + 40 <= o + 0x10 + size:
            kind, = S('<I', b, q)
            if kind == 4:
                r, g, h, on, far, near, _, c, begin, end, _ = S('<3f4BI2iI', b, q + 4)
                return [r, g, h, [(c & 255) / 255, (c >> 8 & 255) / 255, (c >> 16 & 255) / 255, far, near, begin, end] if on else None, [(c >> k & 255) / 255 for k in (0, 8, 16)]]
            q += 12 if kind == 2 else 8 + 16 * S('<I', b, q + 4)[0] if kind == 5 else 4 + R.HEAD.get(kind, 1 << 30)
    return None


def motion(b):
    """dict(length, tracks=[[node, what, form, before, after, keys, number of the face]]) of a FAS piece, or None"""
    h = table(b)
    if h < 0:
        return None
    start = h - S('<I', b, h + 8)[0]
    n, _, version, length = S('<IIIf', b, h + 16)
    tracks = []
    for o in S('<%dI' % n, b, h + 0x30) if version == 9 else ():
        q = start + o
        node, count = name(b[q:q + 16]), S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, _, target, kind, many, size, _, extra = S('<BBBBhhiBB', b, q)
            p, face = q + 16, 0
            if extra == 2 and (30 <= kind <= 36 or 62 <= kind <= 64 or 76 <= kind <= 78) or extra != 2 and target >= 0xf0:
                face = S('<i', b, p)[0]
                p += 16
            if kind not in told.TRACKS:
                told.note('tracks of movements', kind)
            if kind in KINDS and many > 0:
                tracks.append([node, KINDS[kind][0], KINDS[kind][1], before, after, keys(b, p, many, *KINDS[kind]), face])
            q += size
    return dict(length=length, tracks=tracks)


def pack(b):
    """number -> piece; entry 2n is movement n, 2n + 1 its script"""
    n = S('<H', b, 4)[0]
    at = S('<%di' % n, b, 8)
    base = 8 + 4 * n
    return {i // 2: b[base + a * 16:] for i, a in enumerate(at) if a >= 0 and i % 2 == 0} if b[:4] == b'Kods' else {}


def ground(b):
    """[layer, number, off, which event bytes count, low and high corner in the room, triangles (9 numbers each), their numbers, walls (x z x z)]; and the places: number -> x y z angle"""
    pieces, _, points, places = S('<HHII', b, 4)
    out, o = [], 16
    corner = lambda i, m: [round(x + y, 3) for x, y in zip(S('<3f', b, points + 16 * i), m)]
    for _ in range(pieces):
        marks, number, nt, nw = S('<4H', b, o)
        middle = S('<3f', b, o + 8)
        low, high = S('<3f', b, o + 24), S('<3f', b, o + 36)
        o += 48
        tri, no, walls = [], [], []
        for i in range(nt):
            t = S('<4HI', b, o + 12 * i)
            tri.append(sum((corner(j, middle) for j in t[:3]), []))
            no.append(t[4] & 0xffffff)
        o += 12 * nt
        for i in range(nw):
            p, q = (corner(j, middle) for j in S('<2H', b, o + 4 * i))
            walls.append([p[0], p[2], q[0], q[2]])
        o += 4 * nw
        box = [x + y for x, y in zip(low, middle)] + [x + y for x, y in zip(high, middle)]
        out.append(dict(layer=marks & 7, number=number, off=marks >> 15, bytes=marks >> 4 & 7, box=box, tri=tri, no=no, walls=walls))
    spots = {}
    if places and places + 8 <= len(b):
        for i in range(S('<I', b, places)[0]):
            if places + 20 + 12 * i <= len(b):
                x, y, z, marks, angle = S('<3hHh', b, places + 8 + 12 * i)
                if not marks & 0x8000:
                    spots[i] = [x, y, z, angle * 360 / 4096]
    return out, spots


def rails(graphics, moves):
    """[dict(number, eye, target, view)]: each keys of a track [form, before, after, keys] or a fixed place"""
    ns = next((R.nodes(graphics, o) for o, t, _ in R.chunks(graphics) if t == 'FSS'), [])
    fixed = {n['name']: list(n['pos']) for n in ns if n['name'].startswith('RailCam')}
    tracks = {}
    for t in (moves or dict(tracks=[]))['tracks']:
        tracks.setdefault((t[0], t[1]), t[2:6])
    out = []
    for number in sorted({int(n[7:9]) for n in fixed if n[7:9].isdigit()}):
        n = 'RailCam%02d' % number
        far = (n + 'Target')
        eye, target = tracks.get((n, PLACE), fixed.get(n)), tracks.get((far[:15], PLACE), fixed.get(far))
        if eye and target:
            out.append(dict(number=number, eye=eye, target=target, view=tracks.get((n, VIEW))))
    return out


def first_look(folder, on=()):
    """The order for walls that fade in the start script of a room, or None. The script is followed word by word with all flags 0 but those in `on`; whatever else it asks for counts as "no"."""
    fade = None
    p = next(iter(glob.glob(folder + '/0001_*kods/0000_bin.bin')), None)
    b = open(p, 'rb').read() if p else b''
    if b[:3] != b'EVD':
        return None
    w = S('<%dI' % (len(b) // 4), b)
    i, steps = 3, 0
    while i < len(w) and steps < 5000:
        steps += 1
        op, n, bits = w[i] & 255, w[i] >> 8 & 255 if w[i] & 255 < 0xf0 else 0, w[i] >> 16 & 255
        a = w[i + 1:i + 1 + n]
        i += 1 + n
        if op == 0:
            break
        if op == 2:
            kind, way = a[0] >> 24, (a[0] & 0xffffff) - ((a[0] & 0x800000) << 1)
            go = kind == 0
            if kind & 0x7f == 1:                                             # a flag against a number
                x = S('<i', struct.pack('<I', a[2]))[0]
                now = sum((a[1] + k & 0xffff in on) << k for k in range((a[1] >> 16 & 15) + 1))      # the number in these flags
                go = {0: now == x, 2: now >= x, 3: now > x}.get(a[1] >> 29 & 3, False) != bool(kind & 0x80) if not a[1] >> 31 else False
            if go:
                i += way
        elif op == 0x4f and bits == 0x22:                                    # round a point beside the camera, with an offset
            fade = struct.unpack('<5f', struct.pack('<5I', *a[1:6]))
    return fade


def below(ns, node):
    """the node and all that hangs on it"""
    out, k = [node], 0
    while k < len(out):
        out += [c for c in ns[out[k]]['rest'] if c < len(ns) and c not in out]
        k += 1
    return out


def fading(folder, ns, order):
    """dict(place, radius, time, parts=[[nodes, shapes]]) for a room whose walls fade near the camera, or None.
    A shape: kind (0 box, 1 ball), centre, half size, matrix of its node (12 numbers, row by row)."""
    file = next(iter(glob.glob(folder + '/*RTA_.bin')), None)
    if not order or not file or not ns:
        return None
    b = open(file, 'rb').read()
    many, names, shapes = S('<H', b, 18)[0], *S('<II', b, 24)
    known, world = {}, R.world(ns)
    for i, n in enumerate(ns):
        known.setdefault(n['name'], i)
    where = R.world(ns)
    parts = []
    for i in range(many):
        e = 0x40 + 32 * i
        if not b[e + 8] & 0x80:                                              # bit 80: made for this
            continue
        called, shape = S('<HH', b, e + 12)
        node = known.get(name(b[16 + names + 20 * called + 4:][:16]))
        if node is None:
            continue
        found = []
        for q in range(16 + shapes + 32 * shape, len(b) - 31, 32):
            kind = b[q + 12]
            if not kind & 0x10:
                size, middle = S('<3f', b, q), S('<4f', b, q + 16)
                found.append([kind & 15, *middle[:3], *([middle[3]] * 3 if kind & 15 == 1 else size), *where[node][0][:3].reshape(-1).round(5).tolist()])
            if kind & 0x20:                                                  # the last of this node
                break
        parts.append([below(ns, node), found])
    return dict(place=order[2:5], radius=order[1], time=round(order[0] * 60, 3), parts=parts) if parts else None


# walk.json and motion.json of one room
def room(job):
    number, disc, out = job
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (disc, file_of(number)))), '')
    floor, graphics, moves = (next(iter(glob.glob(folder + x)), None) for x in ('/*RLF2.bin', '/0002_*.bin', '/0003_*FAS_.bin'))
    here = '%s/rooms/%x' % (out, number)
    if not folder or not floor or not graphics or not os.path.isdir(here):
        return number, None
    pieces, spots = ground(open(floor, 'rb').read())
    way = rails(open(graphics, 'rb').read(), motion(open(moves, 'rb').read()) if moves else None)
    b = open(graphics, 'rb').read()
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    for n in ns:                                                             # as the movements name them: many are Japanese
        n['name'] = name(n['name'].encode('latin1'))
    known, world = {}, R.world(ns)
    for i, n in enumerate(ns):
        known.setdefault(n['name'], i)
    order = first_look(folder)
    up = {c: i for i, n in enumerate(ns) for c in n['rest'] if c < len(ns)}
    fade = fading(folder, ns, order)
    parts = {n: np.nan_to_num(w[:3]).reshape(-1).round(5).tolist() for n, i in known.items() for w in [world[i][0]] if n}      # also those without a mesh: people hang on them
    f = folder + '/0000_slz3_RBAD.bin'
    own = open(f, 'rb').read() if os.path.exists(f) else b''
    ways = doors(own)
    clock = S('<I', own, 0x30)[0] & 7 if len(own) > 0x34 else 0          # bit 0: fog, bit 1: colour go by the room's own motion, not by the hour
    plan = moving(open(moves, 'rb').read(), ns) if moves else None
    if plan:
        json.dump(plan, open(here + '/motion.json', 'w'), separators=(',', ':'))
    json.dump(dict(air=air(b), own_clock=clock, doors=ways, floor=pieces, spots=spots, rails=way, fade=fade, tree=[[n['name'], up.get(i, -1)] for i, n in enumerate(ns)], parts=parts), open(here + '/walk.json', 'w'), separators=(',', ':'))
    return number, (len(way), fade is not None)


# the movements of one file of figures: number -> movement
def figure(job):
    file, disc, out = job
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (disc, file))), None)
    found = {}
    for p in sorted(glob.glob(folder + '/*kods/_raw.bin')) if folder else ():
        for number, b in pack(open(p, 'rb').read()).items():
            m = motion(b)
            if m and number not in found:
                found[number] = m
    if found:
        os.makedirs(out + '/moves', exist_ok=True)
        json.dump(found, open('%s/moves/%d.json' % (out, file), 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    return file, len(found)


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--out', default=HERE + '/data')
    a.add_argument('rooms', nargs='*', help='only these, without the movements')
    a = a.parse_args()
    ids = [int(x, 16) for x in a.rooms or os.listdir(a.out + '/rooms')]
    with ProcessPoolExecutor(told.WORKERS) as pool:
        done = [n for _, n in told.spread(pool, room, [(i, a.disc, a.out) for i in ids], chunksize=8)]
        some = [n for _, n in told.spread(pool, figure, [(f, a.disc, a.out) for f in (() if a.rooms else range(1083, 2302))], chunksize=16)]
    print('%d of %d rooms, %d rails, %d with walls that fade; %d figures with movements of their own, %d movements' % (sum(n is not None for n in done), len(ids), sum(n[0] for n in done if n), sum(n[1] for n in done if n), sum(n > 0 for n in some), sum(some)))
    told.tell()
    if some and not any(some):
        sys.exit('No figure has movements: the unpacked disc is not complete (_raw.bin is missing). Delete its folder kods and unpack it again.')
