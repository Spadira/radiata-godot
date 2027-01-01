"""Motions (FAS) and the values of a figure (RCAD). Chapter: docs/formats/movement.md"""
from common import S, f32, mark, need, s16, u32

def pieces(d):
    """The chain of pieces (FilePiece): +0 four letters, +4 length of the data, +8 way back to the piece before, +c way to the next one (0 = last). The data begin at +10. Gives (place, letters, length)."""
    p = back = 0
    while 1:
        size, b, n = S('<3I', d, p + 4)
        need(b == back, 'way back %x at %x' % (b, p)); need(n in (0, size + 16), 'next %x at %x' % (n, p)); need(p + 16 + size <= len(d), 'piece at %x too long' % p)
        yield p, d[p:p + 4], size
        if not n: return
        p += n; back = n

# ---------------------------------------------------------------- motions
KEYS = {'number': 8, 'vector': 16, 'turn': 32, 'number+': 16, 'vector+': 48, 'turn+': 32, 'turn++': 48, 'turn8': 8, 'turn12': 12}
TIME = {'number': 0, 'number+': 0, 'vector': 12, 'vector+': 12, 'turn': 0, 'turn+': 0, 'turn++': 0}      # where in a key its time stands
def odd(a, b): return set(range(a, b, 2))
VECTOR = {1, 8, 37, 38, 51, 52, 68, 69, 95, 129, 131, 135, 137, 157, 177, 181, 185, 217, 219, 225, 229, 233, 235, 241, 305, 307, 332, 334} | odd(107, 114) | odd(149, 154) | odd(205, 214)
VECTOR_PLUS = {0, 2, 7, 9, 39, 53, 70, 79, 82, 96, 130, 132, 136, 138, 158, 178, 182, 186, 218, 220, 226, 230, 234, 236, 242, 306, 308, 333, 335} | odd(108, 115) | odd(150, 155) | odd(206, 215)
NUMBER = {10, 12, 14, 17, 20, 23, 28, 31, 34, 36, 40, 42, 43, 45, 46, 48, 49, 54, 56, 57, 59, 60, 62, 63, 65, 66, 71, 73, 74, 76, 77, 80, 83, 85, 87, 89, 91, 93, 133, 155, 179, 183, 187, 215, 221, 223, 227, 231, 237, 239, 243, 245, 247, 249, 250, 252, 253, 255, 256, 258, 259} \
    | odd(97, 106) | odd(115, 128) | odd(139, 148) | odd(159, 176) | odd(189, 204) | odd(261, 304) | odd(310, 331)
TURNS = {3: 'turn+', 5: 'turn+', 4: 'turn', 6: 'turn++', 309: 'turn8', 336: 'turn12'}
def key_form(kind):
    """Which form the keys of a track have (switch in Motion_ReadHeader, 0022aaf0)."""
    need(0 <= kind <= 336, 'kind %d' % kind)
    return TURNS.get(kind) or ('vector' if kind in VECTOR else 'vector+' if kind in VECTOR_PLUS else 'number' if kind in NUMBER else 'number+')

def read_fas(d):
    """Motion: piece FAS (nodes, tracks, keys) and piece HFAS (table of contents)."""
    out = []; P = list(pieces(d)); need([x[1] for x in P] == [b'FAS\0', b'HFAS'], 'pieces'); h = P[1][0]; end = P[0][2] + 16
    out += [(0, 16, 'piece head'), (h, 16, 'piece head')]
    nodes, tracks, version = S('<3I', d, h + 16); need(version in (8, 9), 'version')
    room = (4 * tracks + 15) // 16 * 16; first = h + 48
    if version == 8: room = (4 * nodes + 15) // 16 * 16; first = h + 32                 # the older version, which the game refuses: no marks, the places at +10
    need(P[1][2] == first - h - 16 + room, 'length of HFAS')
    out += [(h + 16, 12, 'motion head: nodes, tracks, version'), (h + 28, 4, 'motion head: length'), (h + 32, 2 * (version - 8), 'motion head: marks'), (first, 4 * nodes, 'places of the nodes'), (first + 4 * nodes, room - 4 * nodes, 'unused: room for as many places as there are tracks')]
    seen = 0; at = 16
    for n in range(nodes):
        q = u32(d, first + 4 * n); need(q == at, 'node %d at %x, not %x' % (n, q, at)); count = s16(d, q + 20)
        out += [(q, 16, 'node: name'), (q + 16, 4, 'node: marks'), (q + 20, 2, 'node: tracks'), (q + 22, 2, 'unused: upper half of the number of tracks'), (q + 24, 4, 'node: sum of letters'), (q + 28, 4, 'unused: address in the memory of the tool')]
        marks = u32(d, q + 16); q += 32; values = set()
        for _ in range(count): values.add(d[q + 3]); q = track(d, q, end, out); seen += 1
        if version == 9: need(all((not marks >> b & 1) == values.isdisjoint(v) for b, v in MARKS.items()), 'marks %x do not go with the values' % marks)
        at = q
    need(seen == tracks, '%d tracks, head says %d' % (seen, tracks)); need(at == end, 'nodes end at %x, not %x' % (at, end))
    e = h + 16 + P[1][2]; out.append((e, len(d) - e, 'unused: remains of an older, longer file behind the last piece'))
    return out

MARKS = {0: {0, 3}, 1: {1, 4}, 2: {6}, 3: {2, 5}, 6: {8}, 7: {10}, 10: {0xe0}, 11: {0xe2, 0xe4, 0xe5}, 12: {0x10}, 13: {0x11, 0x12}, 14: {0x16}}    # bits of the marks of a node (+10) and the values its tracks have then

def track(d, q, end, out):
    """One track: head of 10h bytes, for some 16 bytes that say which part, then the keys. Gives the place of the next one."""
    before, after, axis, value, kind, count, length, once, target = S('<4BhhiBB', d, q)
    need(before < 7 and after < 6 and once < 2 and target < 3, 'track %x' % q); need(length >= 16 and q + length <= end, 'track length %x' % q)
    out += [(q, 14, 'track head')]; p = q + 16
    if target == 2 and (30 <= kind <= 36 or 62 <= kind <= 64 or 76 <= kind <= 78): out.append((p, 8 if kind < 62 else 4 if kind < 65 else 12, 'track: which part')); p += 16
    elif target != 2 and value >= 0xf0: out.append((p, 4, 'track: which shape')); p += 16
    if 25 <= kind <= 27:
        need(target == 1, 'names without mark')
        if kind == 26: out.append((p, 20 * count, 'keys: time and name')); p += 20 * count
        else: out.append((p, 16, 'keys: name')); p += 16
    else:
        form = key_form(kind); size = KEYS[form]
        if form == 'turn':
            for i in range(count): out += [(p + 32 * i, 4, 'keys turn'), (p + 32 * i + 16, 16, 'keys turn')]
        elif form == 'turn+':
            for i in range(count): out += [(p + 32 * i, 12, 'keys turn+'), (p + 32 * i + 16, 16, 'keys turn+')]
        elif form == 'turn++':
            for i in range(count): out += [(p + 48 * i, 4, 'keys turn++'), (p + 48 * i + 16, 32, 'keys turn++')]
        elif form == 'vector+':
            for i in range(count): out += [(p + 48 * i, 28, 'keys vector+'), (p + 48 * i + 28, 4, 'unused: fourth number of a slope, 1'), (p + 48 * i + 32, 12, 'keys vector+'), (p + 48 * i + 44, 4, 'unused: fourth number of a slope, 1')]
        else: out.append((p, size * count, 'keys ' + form))
        if form in TIME: t = [f32(d, p + TIME[form] + size * i) for i in range(count)]
        elif form == 'turn8': t = [s16(d, p + 6 + 8 * i) for i in range(count)]
        else: t = []
        if any(a > b for a, b in zip(t, t[1:])):                             # three lists in a row (by the tool, one for each axis it seems), each from the start; or the last key stands before the one ahead of it
            cut = [i for i in range(1, count) if t[i] < t[i - 1]]; three = len(cut) == 2 and t[cut[0]] == t[cut[1]] == t[0]
            need(three or t[:-1] == sorted(t[:-1]), 'times not in order %x' % q)
        p += size * count
    need(0 <= q + length - p < 16, 'track %x kind %d: %x bytes left' % (q, kind, q + length - p))
    return q + length

# ---------------------------------------------------------------- values of a figure
def read_rcad(d):
    """RCAD: values of a figure (FigureValues), then the data of its face with its expressions. Versions 2 and 3 are older; the game does not look at the number and reads all as version 4."""
    version, words = S('<HH', d, 4); need(d[:4] == b'RCAD' and version in (2, 3, 4), 'version'); need(len(d) in (4 * words, 4 * words + 2), 'length')
    out = [(0, 8, 'head: letters, version, length in words'), (8, 4, 'bits')]
    if version == 2:                                   # one figure only (person 155); the same things in another order
        need(u32(d, 0x20) == 0x80 and len(d) == 0x98, 'old form')
        return out + [(0x0c, 12, 'cameras of the talk picture'), (0x18, 8, 'turning'), (0x20, 4, 'place of the face data'), (0x44, 4, 'bits of the body'), (0x48, 28, 'shares of the neck parts'), (0x64, 12, 'how far the head turns'), (0x74, 12, 'talking to him'), (0x80, 24, 'face, old form')]
    out += [(0x0c, 8, 'turning'), (0x14, 4, 'place of the face data'), (0x18, 72, 'cameras of the talk picture'), (0x60, 4, 'bits of the body'), (0x64, 28, 'shares of the neck parts'), (0x80, 12, 'how far the head turns'),
            (0x8c, 4, 'unknown: number, written by script command 31, read by nobody'), (0x90, 2, 'unknown: read by nobody'), (0x92, 10, 'talking to him')]
    face = u32(d, 0x14)
    if not face: need(len(d) == 0x9c, 'no face, but %x' % len(d)); return out
    need(face == 0x9c, 'face at %x' % face)
    if version == 3: out.append((face, 24, 'face, old form')); need(len(d) == 0xb4, 'old face'); return out
    count = u32(d, face + 4); out += [(face, 8, 'face: pauses between blinks, number of expressions'), (face + 8, 4 * count, 'face: places of the expressions')]; at = 8 + 4 * count
    for i in range(count):
        o = u32(d, face + 8 + 4 * i); need(o == at, 'expression %d' % i); n = d[face + o + 3]
        out += [(face + o, 4, 'expression'), (face + o + 4, 4 * n, 'expression: shapes and strengths')]; at = o + 4 + 4 * n
        need(all(d[face + o + 4 + 4 * k] < 16 and d[face + o + 5 + 4 * k] <= 100 for k in range(n)), 'shape of expression %d' % i)
    need(face + at == len(d), 'end of the face'); return out

READERS = {'FAS': (mark('FAS'), read_fas), 'RCAD': (mark('RCAD'), read_rcad)}
