"""bridge.py STATE.rss [--port 5317] [--seconds 5]   sends what a saved state of the game shows, as the running game does it.
The packets (little endian, UDP to this PC only), once per picture, the room last:
  "RDR1" picture, room, figures (u32 each), eye x y z, target x y z, half width and half height of the picture at distance 1,
         light of the room red green blue, fog red green blue, fog curve a b (f32): a colour keeps (a + b / distance) / 255 of itself,
         how far the camera is tilted (radians; more than 0 = the picture leans to the right), 0 (f32), when it was sent (f64, seconds since 1970)
  "RDF1" picture, figure's address, place of its scene tree, CRC-32 of the tree, nodes (u32 each), then 12 floats per node: 3 rows of its matrix in the room,
         of a bone the one the skin hangs on: without the offset of the box that stands for it
         (a changed face: how much of it there is, in percent, and eleven zeros),
         then 4 bytes per node: red, green, blue, opacity its corners are multiplied with, 64 = 1; not in this picture = opacity 0,
         then, only if any of them glows, 1 byte per node: 1 = marked for the soft glow
  "RDS1" picture, figure's address, node, lights (u32 each), then per light x y z and 1 = it stands there or 0 = it shines in this direction (2 more: the body's own opacity counts), the plane the
         shadow ends on (a b c d, points with a x + b y + c z + d = 0), strength (f32)
  "RDU1" picture, figure's address, how many (u32 each), then per object whose picture slides: node (u32), how far across and down in whole pictures (f32): water, light. Node + 80000000: the
         first shift of the object: moves what is marked for it on the disc
  "RDC1" picture, figure's address, how many (u32 each), then per object with a colour that only counts for some of its batches: node (u32), that colour with the object's (4 bytes, 64 = 1)
  "RDO1" picture, how many (u32 each), then for everything see-through in the order it is drawn: figure's address and node (or the carrier's, the trail's address and ffffffff), group (u32 each),
         how far away it counts as (f32; groups 1, 4, 6, 8, 9 are not sorted: less with every one)
  "RDP1" picture, address of the particles' carrier, CRC-32 of their picture or 0 (u32 each), kind, blend (PS2 ALPHA), 1 = lit + 2 = marked for the soft glow, elements per
         particle (u8 each),
         elements (u32), then per element: place x y z, turn (a streak: half its width), two corners x y x y around the place, part of the picture u v u v (f32), red green blue opacity (u8);
         after all elements of kind 6 (leaves) per element how much further away its upper and its lower edge is (f32)
  "RDG1" picture, how many ever smaller copies, colour that is taken away first (u32 each), strength, how much more each smaller copy counts (f32), 1 = only what is
         marked for it glows, 0 = the whole picture (u32): the soft glow
  "RDB1" picture, how many layers (u32 each), depth value = a + b / distance (2 f32), then per layer 12 f32: size of a step of the depth value, blur begins at, focus, blur is full at, until,
         gone at (all in steps), what is nearer than this depth value stays sharp (0 = nothing), width of the small picture, softness of the picture, softness of its mask at 64 wide, how much the
         mask is raised, strength: what lies out of focus is blurred
  "RDT1" picture, address, CRC-32 of its picture or 0 (u32 each), colour of one edge, blend, colour of the other edge, 0 (u8 each), how it is coloured now (4 f32), pieces of a whole one,
         places (u32 each), then per place both edges in the room (6 f32), the newest first: a trail
  "RDM1" picture, address (u32 each), strength, width and height of the copied piece (f32 each), the bits that are kept of a place in it, across and down (u32 each): coarse blocks
  "RDL1" picture, address (u32 each), place, strength (f32 each), colour (u32), how much of the light is seen, size of everything, turn, width and height of a circle, how far ahead
         the middle of the picture lies (f32 each), 1 = it may brighten the whole picture, parts (u32 each), then per part: 0 disc, 1 ring, 2 star, 3 disc in zones (u32), its place on
         the line (0 = the light, 1 = the middle; f32), rays (u32), the part from +10 to +40, per ray of a star 17 f32: the lens flare
  "RDI1" picture, checksum, colours, width, height, bytes in all, place of this piece, checksum of the picture it changes or 0, pieces needed (u32 each), then the piece: first the palette (4 bytes per colour, opacity 128 = 1), then one byte per pixel: a picture of
         text or menus. Two pieces with every picture of the game; whole when it is new and every second, else only the pieces that have changed: the game
         draws letters into it one by one
  "RDX1" picture, how many (u32 each), then per piece: checksum of its picture or 0 (u32), format of the picture (0 none, 24 lower half of each byte, 2c upper half, 1b all of it), which 16 colours, blend, 1 = smooth
         (u8 each), corners (u32), then per corner x y in a picture of 576 x 416, x y in its own picture in pixels (f32), red green blue opacity (u8, 128 = 1); three make a triangle: text, bars, menus.
         More than one packet if they do not fit: in this order
  "RDV1" picture, address of the view (u32 each), 3 rows that take a place in the room to one before its camera (right, down, ahead; 12 f32), left, top, right and bottom edge
         of its picture at distance 1, how near everything in it counts as, the part of the picture it may fill: left, top, right, bottom in 576 x 416 (f32 each), how many figures (u32), their addresses (u32 each): figures with a camera
         of their own, over the picture of the room: the black bars and the large speaking figures
Places are the game's own (heights grow downwards, 100 = 1 m)."""
import argparse, math, socket, struct, time, zlib
import numpy as np
import flat

S = struct.unpack_from
SCENE = 0x158150                                # type of a loaded figure or room: +14 file, +18 table of nodes, +1c tree + 10, +20 place of the count
RAM = 0x2000000
MESH = 0x157b70, 0x157f60, 0x157e50, 0x152d80   # types of objects with a mesh: only they have a colour
CASTER, FLAT = 0x157f60, 0x157e50                # types of the simple body in a figure that throws its shadow; the second is pressed flat and drawn like a mesh (monsters, animals, some people)
CARRIER = 0x157a80                              # type of what draws particles; layout: docs/formats.md
FACE = 0x150db0                                 # type of a changed face: +18 in use, +40 how much of it, in percent
TRAIL, TRACE = 0x156a60, 0x1582c0              # type of the trail of a spell or weapon and of the record of where it has been: +820 band, +824 record
MOSAIC = 0x15f980                               # type of the coarse blocks over the picture: +24c +250 size of the copy, +260 clamp register, +268 strength, +274 1 = the whole picture
FLARE, PARTS = 0x150540, {0x1504e0: 0, 0x150500: 1, 0x1504c0: 2, 0x150520: 3}      # type of the lens flare and of its parts
GLOW = 0x150a80                                 # type of the soft glow over the picture: +a0 strength, +a4 growth, +a8 colour, +ac copies, +ae only marked things, +af on
SLIDE = 0x155350                                # type of a player that lets a picture slide: +c and +18 on, +40 how far
CLIPPED, CLIP = 0x152880, 0x1528f4
VIEW = 0x14e440                                 # type of a view: +4 its camera
COLOUR = 0x152570                               # type of a player for an object's colour


# do all of these look like addresses of the console's memory?
def ok(*a):
    return all(0x100000 <= x < RAM - 0x1000 for x in a)


def partial(m, p):
    """does this colour player only count for some batches of its mesh? +1c how many batches, +24 one bit for each"""
    n, _, at = S('<3I', m, p + 0x1c)
    return 0 < n < 4096 and ok(at) and any(not m[at + k // 8] >> k % 8 & 1 for k in range(n))


def curve(m, o, every=False):
    """colour an object has at this time of day or moment: product of its curve players (sky, stars, shadows).
    every: those that only count for some batches too; None if there are none"""
    c, p, some = [1.0] * 4, S('<I', m, o + 0x5a8)[0], False
    for _ in range(16):
        if not ok(p) or p == o + 0x5a4:
            break
        part = S('<I', m, p)[0] == COLOUR and partial(m, p)
        some |= part
        if S('<I', m, p)[0] == COLOUR and (every or not part):
            c = [x * y for x, y in zip(c, S('<4f', m, p + 0x40))]
        p, = S('<I', m, p + 4)
    return c if some or not every else None


def slide(m, o):
    """how far the picture of an object has slid, or None"""
    p = S('<I', m, o + 0x5a8)[0] if S('<I', m, o)[0] in MESH and not m[o + 0x6c] & 0x59 else 0
    for _ in range(16):
        if not ok(p) or p == o + 0x5a4:
            return None
        if S('<I', m, p)[0] == SLIDE and m[p + 0xd] and m[p + 0x18]:
            return m[p + 0x40:p + 0x48]
        p, = S('<I', m, p + 4)


def drift(m, o):
    """how far a plain object's whole picture has slid, or None (light beams of the title, scenes)"""
    if S('<I', m, o)[0] != MESH[0] or m[o + 0x6c] & 0x59:
        return None
    x, y = S('<2f', m, o + 0x498)
    return m[o + 0x498:o + 0x4a0] if (x or y) and abs(x) < 1e4 and abs(y) < 1e4 else None


def order(m, whose, picture):
    """what is see-through, in the order the game draws it (f_001f1830): group after group; 2, 3, 5, 7 and 10 from far to near, the others as they stand in the list"""
    q = head = S('<I', m, 0x37f250)[0]
    rows = []
    for k in range(5000):
        if not ok(q):
            break
        q, = S('<I', m, q + 8)
        if q == head or not ok(q):
            break
        g = m[q + 0x60]
        if 0 < g < 10 and not m[q + 0x6c] & 0x59 and q in whose:
            rows.append(struct.pack('<3If', *whose[q], g, S('<f', m, q + 0x84)[0] if g in (2, 3, 5, 7) else -k))
    return b'RDO1' + struct.pack('<2I', picture, len(rows)) + b''.join(rows)


def view(m, o):
    """what an object of order 10 is seen with instead of the room's camera: its view (+80, type 14e440; +4 the camera), or 0"""
    v = S('<I', m, o + 0x80)[0] if S('<I', m, o)[0] in MESH and m[o + 0x60] == 10 and not m[o + 0x6c] & 0x59 else 0
    return v if ok(v) and S('<I', m, v)[0] == VIEW and ok(S('<I', m, v + 4)[0]) else 0


def clip(m, o):
    """the part of the picture an object may fill: large speakers in fights are cut off at the edge of their frame (+848: a pass of type 152880 with the edges at +a4)"""
    p, = S('<I', m, o + 0x848)
    if not ok(p) or S('<I', m, p)[0] != CLIPPED or S('<I', m, p + 0x90)[0] != CLIP:
        return None
    left, top, right, bottom = S('<4I', m, p + 0xa4)
    return (left, top, right + 1, bottom + 1) if left <= right < 576 and top <= bottom < 416 else None


# packet RDV1 of one view: its figures, its part of the picture, its camera; None = its camera is not set
def seen(m, v, figures, part, picture):
    e, = S('<I', m, v + 4)
    across, middle, down, level = (S('<f', m, e + a)[0] for a in (0x300, 0x308, 0x314, 0x318))
    if not across or not down:
        return None
    left, top, right, bottom = *S('<2f', m, e + 0x290), *S('<2f', m, e + 0x2a0)
    return b'RDV1' + struct.pack('<2I', picture, v) + m[e + 0x2c0:e + 0x2f0] + struct.pack('<4f', (left - middle) / across, (top - level) / down, (right - middle) / across, (bottom - level) / down) + m[e + 0x328:e + 0x32c] + struct.pack('<4f', *part or (0, 0, 576, 416)) + struct.pack('<%dI' % (1 + len(figures)), len(figures), *figures)


# colour and opacity of an object, 4 bytes, 64 = 1; opacity 0 = the game leaves it out
def tint(m, o):
    if S('<I', m, o)[0] not in MESH:
        return b'\x40' * 4
    if m[o + 0x6c] & 0x59 or m[o + 0x60] >= 10 and not view(m, o):         # left out of the picture (f_001f3da0)
        return bytes(4)
    return colour(m, o, curve(m, o))


# its own colour times that of its curve c, as 4 bytes
def colour(m, o, c):
    return bytes(int(min(max(v, 0), 3.98) * 64 + 0.5) for v in (x * y for x, y in zip(S('<4f', m, o + 0x300), c)))


def own(m, o):
    """colour of the batches that have one of their own, or None"""
    c = curve(m, o, True) if S('<I', m, o)[0] in MESH and not m[o + 0x6c] & 0x59 else None
    return c and colour(m, o, c)


def glows(m, o):
    """marked for the soft glow: the game draws these last, over a picture whose alpha it has set to 0"""
    return S('<I', m, o)[0] in MESH and m[o + 0x60] == 7 and not m[o + 0x6c] & 0x59


def shade(m, o):
    """[(light, plane, strength)] of the shadows a figure's body throws: it is stretched away from the light down to the plane"""
    flat = S('<I', m, o)[0] == FLAT
    lights = S('<I', m, o + (0x838 if flat else 0x830))[0]
    if m[o + 0x6c] & 0x59 or not ok(lights):
        return []
    out = []
    if flat:                                                     # only the strongest light; +2 in the fourth number: the body's own opacity counts too (f_00216b50, f_00216390)
        if m[lights + 0x6c] & 0x59:
            return []
        n = min(S('<I', m, lights + 0x7e0)[0], 4)
        best = max(((S('<f', m, lights + 0x808 + 4 * i)[0], -i) for i in range(n) if m[lights + 0x7e4 + i] and S('<f', m, lights + 0x808 + 4 * i)[0] > 0), default=None)
        e = S('<I', m, lights + 0x7e8 - 4 * best[1])[0] if best else 0
        if not ok(e):
            return []
        point = S('<I', m, e + 0x294)[0] & 3
        return [(*S('<3f', m, e + (0x240 if point else 0x250)), 3.0 if point else 2.0, *S('<4f', m, o + 0x850), S('<f', m, o + 0x56c)[0])]
    for i in range(min(S('<I', m, lights + 0x7e0)[0], 4)):
        e, = S('<I', m, lights + 0x7e8 + 4 * i)
        if ok(e):
            point = S('<I', m, e + 0x294)[0] & 3                 # a lamp in the room; otherwise the sun, everywhere from the same side
            out.append((*S('<3f', m, e + (0x240 if point else 0x250)), 1.0 if point else 0.0, *S('<4f', m, o + 0x820), S('<f', m, o + 0x56c)[0]))
    return out


def trail(m, o, picture):
    """where a spell or weapon has just been (f_003144e0, f_00313a40), or None"""
    W, H = lambda a: S('<I', m, a)[0], lambda a: S('<H', m, a)[0]
    if m[o + 0x6c] & 0x59 or m[o + 0x60] >= 10:
        return None
    band, rec = W(o + 0x820), W(o + 0x824)
    if not ok(band, rec) or W(rec) != TRACE:
        return None
    places, used, n, ring, start = W(rec + 0x30), W(rec + 0x34), W(rec + 0x58), W(rec + 0x5c), H(rec + 0x38)
    head = W(band + 0x28) + 0x60
    if not ok(places, used, head) or not 0 < n < ring <= 256 or start >= ring or W(head) != 0x6d078000:
        return None
    colour = head + H(head + 0x1e)
    if m[colour + 3] != 160:                                                         # the first corner is always this strong
        return None
    M, out = np.array(S('<12f', m, o + 0x90)).reshape(3, 4), []
    for i in range(n + 1):
        k = (start + i) % ring
        if not m[used + k]:
            break
        out += [M[:, :3] @ S('<3f', m, places + 32 * k + 16 * j) + M[:, 3] for j in (0, 1)]
    if len(out) < 4:
        return None
    h, mark = W(band + 0xa4) if W(band + 0x7c) else 0, 0
    if h:
        if not ok(h) or m[h - 16:h - 12] != b'FIS\0':
            return None
        mark = zlib.crc32(m[h:h + W(h - 12)])
    return (b'RDT1' + struct.pack('<3I', picture, o, mark) + m[colour:colour + 3] + m[head + 0x60:head + 0x61] + m[colour + 4:colour + 7] + bytes(1) + m[o + 0x300:o + 0x310]
            + struct.pack('<2I', n, len(out) // 2) + np.array(out, '<f4').tobytes())


def flare(m, o, eye, picture):
    """the lens flare as the game keeps it (f_001dbbe0), or None"""
    q, out = S('<I', m, o + 0x21c)[0], []
    if m[o + 0x6c] & 0x59 or not ok(q):
        return None
    while ok(q) and q != o + 0x214 and len(out) < 64:
        kind = PARTS.get(S('<I', m, q)[0])
        if kind is None:
            return None
        rays, at = (min(S('<I', m, q + 0x1c)[0], 64), S('<I', m, q + 0x44)[0]) if kind == 2 else (0, 0)
        if rays and not ok(at):
            return None
        out.append(struct.pack('<IfI', kind, S('<f', m, q + 0xc)[0], rays) + m[q + 0x10:q + 0x40] + m[at:at + rays * 68])
        q, = S('<I', m, q + 8)
    F, test = lambda a: S('<f', m, a)[0], S('<I', m, o + 0x240)[0]
    return (b'RDL1' + struct.pack('<2I4f', picture, o, F(o + 0x9c), F(o + 0xac), F(o + 0xbc), F(o + 0x22c)) + m[o + 0x230:o + 0x234]
            + struct.pack('<6f2I', F(test + 0x42c) if ok(test) else 1, F(eye + 0x278) / 512, -F(eye + 0x280), (F(eye + 0x2a0) - F(eye + 0x290)) / 640, (F(eye + 0x2a4) - F(eye + 0x294)) / 448,
                          F(eye + 0x244), m[o + 0x23e] != 0, len(out)) + b''.join(out))


def particles(m, c, picture):
    """the particles of one carrier as it hands them to the drawing unit, or None"""
    W = lambda a: S('<I', m, a)[0] if ok(a) else 0
    kind = m[c + 0xaed]
    if m[c + 0x6c] & 0x59 or m[c + 0x60] >= 10 or kind > 6 or kind == 5:             # 5 bends the picture behind it: not carried over
        return None
    of = W(c + 0xad8) if m[c + 0xaf2] else c                                          # one carrier can show the particles of another
    if not ok(of, W(of + 0xa80)):
        return None
    turn = 1 - (m[of + 0xae9] & 1)
    q, blocks = W(of + 0xa90 + 4 * turn) + 0x20, W(of + 0xab0 + 4 * turn)
    frames, mark, r = W(c + 0x618), 0, c + 0x620
    if frames:
        if S('<h', m, r + 4)[0] == 1:
            r = W(r + 0x20)
        h = W(r + 0x28) or r + 0x40
        if not ok(r, h) or m[h - 16:h - 12] != b'FIS\0':
            return None
        mark = zlib.crc32(m[h:h + W(h - 12)])
    M = np.array(S('<12f', m, c + 0x90)).reshape(3, 4)
    out, deep, per, n = [], [], 1, 0
    for _ in range(min(blocks, 64)):
        if not ok(q):
            break
        count, size, per = S('<3I', m, q + 16)
        if not 0 < count <= 48 or size != 2 + 3 * count:
            break
        for p in range(q + 32, q + 32 + 48 * count, 48):
            x, y, z, _, *rgba, angle, w, h = S('<11f', m, p)
            f, = S('<I', m, p + 44)
            corner, uv, k = (0.0,) * 4, (0.0,) * 4, (1.0,) * 4
            if frames and m[frames]:
                a = frames + 0xc0 + f % m[frames] * 80 * m[frames + 1]
                corner = *S('<2f', m, a), *S('<2f', m, a + 16)
                uv, k = (*S('<2f', m, a + 32), *S('<2f', m, a + 48)), S('<4f', m, a + 64)
            if kind == 6:                             # leaves: turned, tilted out of the picture, one size for both ways (vector program at 351680)
                tilt, size6 = w, h
                w, h = size6, size6 * math.cos(tilt)
                deep.append(struct.pack('<2f', corner[1] * math.sin(tilt), corner[3] * math.sin(tilt)))      # the game leaves the size out here
            out.append(struct.pack('<12f', *(M[:, :3] @ (x, y, z) + M[:, 3]), angle, corner[0] * w, corner[1] * h, corner[2] * w, corner[3] * h, *uv)
                       + bytes(int(min(max(v * t, 0), 255)) for v, t in zip(rgba, k)))
        q += size * 16
    if not out:
        return None
    return b'RDP1' + struct.pack('<3I4BI', picture, c, mark, kind, m[c + 0x750] if frames else 0x48, (m[c + 0xaea] != 0) + 2 * (m[c + 0x60] == 7), per & 255, len(out)) + b''.join(out) + b''.join(deep)


NODE = 0x14f970
STILL = struct.pack('<12f', 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0)


def chain(m, o, deep=0):
    """(+d0, +90) of a bone. The game leaves out what only the skin needs (arms and ears of a large speaking figure) and works that out while it draws. From the parent (+208), the bone's
    place (+20), turn (+30) and size (+40); +90 has the offset of the bone's box (+110) on top"""
    a = lambda at: np.array(S('<12f', m, o + at), 'f8').reshape(3, 4)
    up, = S('<I', m, o + 0x208)
    if S('<I', m, o)[0] != NODE or m[o + 0x90:o + 0xc0] != STILL or not ok(up) or deep > 63:
        return a(0xd0), a(0x90)
    above, (x, y, z, w) = chain(m, up, deep + 1)[0], S('<4f', m, o + 0x30)
    turn = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w)], [2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w)], [2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)]])
    on = lambda p, q: np.c_[p[:, :3] @ q[:, :3], p[:, :3] @ q[:, 3] + p[:, 3]]
    own = on(above, np.c_[turn * S('<3f', m, o + 0x40), S('<3f', m, o + 0x20)])
    return own, on(own, a(0x110))


def row(m, o):
    """12 numbers of a node: its matrix, or how much of a changed face there is"""
    if not o:
        return bytes(48)
    if S('<I', m, o)[0] == FACE:
        return m[o + 0x40:o + 0x44] + bytes(44) if m[o + 0x18] else bytes(48)
    if S('<I', m, o)[0] == NODE and m[o + 0x90:o + 0xc0] == STILL:
        own = chain(m, o)[1]
        return own.astype('<f4').tobytes() if np.isfinite(own).all() else STILL
    at = 0xd0 if S('<I', m, o)[0] in MESH else 0x90        # +d0 = the node (its mesh has an offset of its own on top); a skin hangs on +90, the same with the offset of the bone's box
    return m[o + at:o + at + 0x30]


FOCUS = 0x14f8e0


def blur(m, picture, w):
    """depth of field (f_001cd740, f_001cbcc0, f_001c91c0): layers 0 to 2 lie behind the focus, 3 and 4 before it"""
    for o in map(int, np.nonzero(w[:(RAM - 0x1000) // 4] == FOCUS)[0] * 4):
        if o < 0x400000 or not m[o + 0x9c] or not m[o + 0xac]:
            continue
        camera = S('<I', m, o + 0x5e8)[0] or S('<I', m, S('<I', m, 0x37f268)[0] + 0x94)[0]
        modes, rows = S('<2I', m, o + 0x4c8), []
        for i in range(5):
            at = o + 0x4d0 + 0x38 * i
            if not modes[i > 2] or not S('<I', m, at)[0] or not S('<H', m, at + 0x18)[0]:
                continue
            _, start, full, hold, end = S('<5f', m, at + 4)
            far = i < 3
            rows.append(struct.pack('<12f', S('<f', m, o + (0x6d8 if far else 0x6d4))[0], start, S('<f', m, o + (0x6dc if far else 0x4b0))[0], full, hold, end, S('<I', m, at + 0x34)[0] if far else 0,
                                    S('<H', m, at + 0x18)[0], *S('<2f', m, at + 0x24), m[at + 0x1d] / 64, m[at + 0x1f] / 128))
        if rows and ok(camera):
            return [b'RDB1' + struct.pack('<2I', picture, len(rows)) + m[camera + 0x328:camera + 0x330] + b''.join(rows)]
    return []


# all packets of the picture that lies in the memory m, in the order they have to be sent
def packets(m, picture=0):
    w = np.frombuffer(m, '<u4')
    room, = S('<I', m, 0x37fe78)
    camera, = S('<I', m, room + 0x1514)
    views, parts, faces = {}, {}, {}
    out, whose = [], {int(c) * 4: (int(c) * 4, 0xffffffff) for t in (CARRIER, TRAIL) for c in np.nonzero(w[:(RAM - 0x1000) // 4] == t)[0]}
    for s in np.nonzero(w == SCENE)[0] * 4:                                             # a large speaking figure has no objects for its changed faces: it shows those of the same person in the room, who has the same file
        base, table, tree, p = S('<4I', m, int(s) + 0x14)
        if ok(base, table, tree, p) and m[tree - 16:tree - 12] == b'FSS\0' and 0 < S('<I', m, p + 4)[0] < 1200:
            for i in range(S('<I', m, p + 4)[0]):
                o, = S('<I', m, table + 16 * i + 8)
                if ok(o) and S('<I', m, o)[0] == FACE:
                    faces.setdefault((base, i), o)
    for s in np.nonzero(w == SCENE)[0] * 4:
        base, table, tree, p = S('<4I', m, int(s) + 0x14)
        if not ok(base, table, tree, p) or m[tree - 16:tree - 12] != b'FSS\0':
            continue
        n, = S('<I', m, p + 4)
        objs = np.frombuffer(m, '<u4', n * 4, table)[2::4]
        if not 0 < n < 1200 or not ok(*(int(o) for o in objs if o)):                  # large speaking figures have no objects for some changed faces
            continue
        tree -= 16
        size = S('<I', m, tree + 4)[0] + 16
        marks = [glows(m, o) for o in map(int, objs)]
        out.append(b'RDF1' + struct.pack('<5I', picture, int(s), tree - base, zlib.crc32(m[tree:tree + size]), n) + b''.join(row(m, o or faces.get((base, i), 0)) for i, o in enumerate(map(int, objs))) + b''.join(tint(m, o) for o in map(int, objs)) + (bytes(marks) if any(marks) else b''))
        whose.update({o: (int(s), i) for i, o in enumerate(map(int, objs))})
        for v, o in [(view(m, o), o) for o in map(int, objs)]:
            if v:
                views.setdefault(v, {})[int(s)] = 1
                parts[v] = parts.get(v) or clip(m, o)
        slid = [struct.pack('<I', i) + v for i, o in enumerate(map(int, objs)) for v in [slide(m, o)] if v] + [struct.pack('<I', i | 0x80000000) + v for i, o in enumerate(map(int, objs)) for v in [drift(m, o)] if v]
        if slid:
            out.append(b'RDU1' + struct.pack('<3I', picture, int(s), len(slid)) + b''.join(slid))
        alone = [struct.pack('<I', i) + v for i, o in enumerate(map(int, objs)) for v in [own(m, o)] if v]
        if alone:
            out.append(b'RDC1' + struct.pack('<3I', picture, int(s), len(alone)) + b''.join(alone))
        for i, o in enumerate(map(int, objs)):
            rows = shade(m, o) if S('<I', m, o)[0] in (CASTER, FLAT) else []
            if rows:
                out.append(b'RDS1' + struct.pack('<4I', picture, int(s), i, len(rows)) + b''.join(struct.pack('<9f', *r) for r in rows))
    out += [p for c in np.nonzero(w[:(RAM - 0x1000) // 4] == CARRIER)[0] * 4 for p in [particles(m, int(c), picture)] if p]
    eye, target = S('<2I', m, camera + 0x10)
    place = lambda o: S('<f', m, o + 0xdc) + S('<f', m, o + 0xec) + S('<f', m, o + 0xfc)
    across, down = S('<f', m, eye + 0x300)[0], S('<f', m, eye + 0x314)[0]
    left, top, right, bottom = *S('<2f', m, eye + 0x290), *S('<2f', m, eye + 0x2a0)
    half = (right - left) / 2 / across, (bottom - top) / 2 / down
    way = np.subtract(place(target), place(eye))
    level = np.cross((0, 1, 0), way)
    right, below = (np.dot(S('<3f', m, eye + a), level) for a in (0x2c0, 0x2d0))       # the camera's own axes: only special attacks tilt it
    fog = *(x / 255 for x in m[eye + 0x540:eye + 0x543]), *(S('<2f', m, eye + 0x548) if m[eye + 0x544] else (255, 0))
    head = b'RDR1' + struct.pack('<3I18f', picture, S('<I', m, room + 4)[0] & 0x3ff, sum(p[:4] == b'RDF1' for p in out), *place(eye), *place(target), *half, *S('<3f', m, room + 0x1460), *fog, np.nan_to_num(np.arctan2(below, right)), 0)
    for g in map(int, np.nonzero(w == GLOW)[0] * 4):
        if ok(g, S('<I', m, g + 0x94)[0], S('<I', m, g + 0x98)[0]) and m[g + 0xaf]:
            out.append(b'RDG1' + struct.pack('<3I', picture, m[g + 0xac], S('<I', m, g + 0xa8)[0]) + m[g + 0xa0:g + 0xa8] + struct.pack('<I', m[g + 0xae]))
    out += blur(m, picture, w)
    out += [p for o in np.nonzero(w[:(RAM - 0x1000) // 4] == TRAIL)[0] * 4 for p in [trail(m, int(o), picture)] if p]
    for o in map(int, np.nonzero(w[:(RAM - 0x1000) // 4] == MOSAIC)[0] * 4):
        if o >= 0x400000 and ok(S('<I', m, o + 0x230)[0]) and not m[o + 0x6c] & 0x59 and m[o + 0x274] == 1:
            clamp, = S('<Q', m, o + 0x260)
            out.append(b'RDM1' + struct.pack('<2I', picture, o) + m[o + 0x268:o + 0x26c] + m[o + 0x24c:o + 0x254] + struct.pack('<2I', clamp >> 4 & 0x3ff, clamp >> 24 & 0x3ff))
    out += [p for o in np.nonzero(w[:(RAM - 0x1000) // 4] == FLARE)[0] * 4 for p in [flare(m, int(o), eye, picture)] if p]
    out += [p for v in sorted(views) for p in [seen(m, v, views[v], parts[v], picture)] if p]
    images, text = flat.packets(m, picture)
    return images + out + text + [order(m, whose, picture), head]


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('state')
    a.add_argument('--port', type=int, default=5317)
    a.add_argument('--seconds', type=float, default=5)
    a = a.parse_args()
    m = open(a.state, 'rb').read(0x1c + RAM)[0x1c:]
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    every = packets(m)
    images, every = [p for p in every if p[:4] == b'RDI1'], [p for p in every if p[:4] != b'RDI1']
    print(S('<3I16f', every[-1], 4), [(p[:4].decode(), hex(S('<I', p, 12)[0]) if len(p) >= 16 else '-', S('<I', p, 20)[0] if len(p) >= 24 else 0) for p in every[:-1]])
    for k in range(int(a.seconds * 60)):
        for p in [images[i % len(images)] for i in (2 * k, 2 * k + 1) if images] + every:           # pictures of the menus a few pieces at a time: all at once is more than Windows keeps for the listener
            s.sendto(p[:4] + struct.pack('<I', k) + p[8:] + (struct.pack('<d', time.time()) if p is every[-1] else b''), ('127.0.0.1', a.port))
        time.sleep(1 / 60)
