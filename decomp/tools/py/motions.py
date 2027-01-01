"""motions.py FILE [N]          motion pieces ("FAS") of a file of the disc in words; N: every track of piece number N
motions.py -pose FILE N T    every value of piece N at the time T (60 = one second)
motions.py -check FOLDER...  reads every different motion below the folders and says what does not fit
What the numbers do: docs/motions.md. Read from Motion_ReadHeader (22aaf0), Motion_SetValues (2203f0) and the curves' method 30."""
import concurrent.futures, math, os, struct, sys

SIZES = {'number': 8, 'vector': 16, 'turn': 32, 'number+': 16, 'vector+': 48, 'turn+': 32, 'turn++': 48, 'turn8': 8, 'turn12': 12, 'words': 0}
NAMES = {0: 'place', 7: 'size', 3: 'turn', 10: 'place', 12: 'turn', 14: 'size', 16: 'view', 19: 'aim turn', 22: 'opacity', 25: 'parent', 26: 'parent', 27: 'aims at', 28: 'number for scripts', 30: 'two numbers of a picture', 33: 'picture', 36: 'picture runs', 37: 'colour', 40: 'colour', 42: 'opacity of colour',
         45: 'angle of view', 48: 'lamp strength', 51: 'lamp colour', 54: 'lamp colour', 56: 'lamp inner angle', 59: 'lamp outer angle', 62: 'face change', 65: 'effect 5', 68: 'tint', 71: 'tint', 73: 'tint opacity', 76: 'share of picture layer', 79: 'room colour', 80: 'room colour', 82: 'background colour', 83: 'background colour', 249: 'picture shift across', 252: 'picture shift down', 255: 'second shift across', 258: 'second shift down', 279: 'stiffness of hair'}
V1 = {1, 8, 37, 38, 51, 52, 68, 69, 95, 107, 109, 111, 113, 129, 131, 135, 137, 149, 151, 153, 157, 177, 181, 185, 205, 207, 209, 211, 213, 217, 219, 225, 229, 233, 235, 241, 305, 307, 332, 334}
VP = {0, 2, 7, 9, 39, 53, 70, 79, 82, 96, 108, 110, 112, 114, 130, 132, 136, 138, 150, 152, 154, 158, 178, 182, 186, 206, 208, 210, 212, 214, 218, 220, 226, 230, 234, 236, 242, 306, 308, 333, 335}
N1 = {10, 12, 14, 17, 20, 23, 28, 31, 34, 36, 40, 42, 43, 45, 46, 48, 49, 54, 56, 57, 59, 60, 62, 63, 65, 66, 71, 73, 74, 76, 77, 80, 83, 85, 87, 89, 91, 93} | set(range(97, 106, 2)) | set(range(115, 128, 2)) | {133, 139, 141, 143, 145, 147, 155} | set(range(159, 176, 2)) \
    | {179, 183, 187, 189, 191, 193, 195, 197, 199, 201, 203, 215, 221, 223, 227, 231, 237, 239, 243, 245, 247, 249, 250, 252, 253, 255, 256, 258, 259} | set(range(261, 304, 2)) | set(range(310, 331, 2))


def curve(kind):
    return ('vector' if kind in V1 else 'vector+' if kind in VP else 'number' if kind in N1 else {3: 'turn+', 5: 'turn+', 4: 'turn', 6: 'turn++', 25: 'words', 26: 'words', 27: 'words', 309: 'turn8', 336: 'turn12'}.get(kind, 'number+'))


def name(k):
    if k == 309 or k == 336 or 3 <= k <= 6: return 'turn'
    return NAMES.get(k) or next((NAMES[j] for j in (k - 1, k - 2) if j in NAMES and (k < 85 or k > 248)), 'value %d' % k)


def text(b):
    return b.split(b'\0')[0].decode('cp932', 'replace')


def pieces(b):
    p = b.find(b'HFAS')
    while p >= 0:
        if p + 0x30 <= len(b):
            size, back = struct.unpack_from('<II', b, p + 4); n = struct.unpack_from('<I', b, p + 16)[0]
            if back <= p and b[p - back:p - back + 3] == b'FAS' and p + 0x30 + 4 * n <= len(b): yield p - back, p
        p = b.find(b'HFAS', p + 4)


class Track:
    def __init__(t, b, q, node):
        t.node = node; t.at = q; t.before, t.after, t.axis, t.target, t.kind, t.count, t.length, t.once, t.form = struct.unpack_from('<BBBBhhiBB', b, q); t.curve = curve(t.kind); t.link = None; p = q + 16
        if t.form == 2 and (30 <= t.kind <= 36 or 62 <= t.kind <= 64 or 76 <= t.kind <= 78) or t.form != 2 and t.target >= 0xf0: t.link = struct.unpack_from('<4i', b, p); p += 16
        t.keys = []; t.words = []; size = SIZES[t.curve]
        if t.curve == 'words':
            if t.kind == 26: t.words = [(struct.unpack_from('<f', b, p + 20 * i)[0], text(b[p + 20 * i + 4:p + 20 * i + 20])) for i in range(t.count)]
            else: t.words = [(0., text(b[p:p + 16]))]
            return
        t.end = p + size * t.count
        for i in range(t.count):
            o = p + size * i
            if t.curve == 'turn8': x, y, z, s = struct.unpack_from('<4h', b, o); v = [x / 32768, y / 32768, z / 32768]; k = (float(s), v + [math.sqrt(max(0, 1 - sum(c * c for c in v)))])
            elif t.curve == 'turn12': x, y, z, s = (int.from_bytes(b[o + 3 * j:o + 3 * j + 3], 'little', signed=True) for j in range(4)); v = [c * 1.1920930e-7 for c in (x, y, z)]; k = (float(s), v + [math.sqrt(max(0, 1 - sum(c * c for c in v)))])
            else:
                f = struct.unpack_from('<%df' % (size // 4), b, o)
                k = {'number': lambda: (f[0], [f[1]]), 'number+': lambda: (f[0], [f[1]], [f[2]], [f[3]]), 'vector': lambda: (f[3], list(f[:3])), 'vector+': lambda: (f[3], list(f[:3]), list(f[4:7]), list(f[8:11])), 'turn': lambda: (f[0], list(f[4:8])),
                     'turn+': lambda: (f[0], list(f[4:8]), f[1], f[2]), 'turn++': lambda: (f[0], list(f[4:8]), list(f[8:12]))}[t.curve]()
            t.keys.append(k)

    def value(t, x):
        K = t.keys
        if not K: return None
        if len(K) == 1: return K[0][1]
        first, last = K[0][0], K[-1][0]; span = last - first; n = 0; base = x
        if span > 0:
            q = (x - first) / span - (1 if x < first else 0); n = int(q)
        way = t.before if n < 0 else t.after
        if n:
            if way == 0: return K[0 if n < 0 else -1][1]
            if way != 4:
                x -= n * span
                if way == 3 and n & 1: x = first + last - x
        i = max(0, min(len(K) - 2, sum(k[0] <= x for k in K) - 1)); a, b = K[i], K[i + 1]
        if way == 2 and n and i == len(K) - 2: b = (b[0],) + K[0][1:]
        u = (x - a[0]) / (b[0] - a[0]) if b[0] != a[0] else 0.
        if t.curve.startswith('turn'):
            if t.curve == 'turn+': u = u * u * (3 - 2 * u) + (1 - u) ** 2 * u * a[3] + (u - 1) * u * u * b[2]
            r = slerp(slerp(a[1], b[1], u), slerp(a[2], b[2], u), 2 * u * (1 - u)) if t.curve == 'turn++' else slerp(a[1], b[1], u)
            if way != 5 or not n: return r
            if t.curve in ('turn8', 'turn++'): return [c + n * (e - s) for c, e, s in zip(r, K[-1][1], K[0][1])]
            c = product(K[-1][1], inverse(K[0][1])); c = inverse(c) if n < 0 else c                 # rule 5 as the game has it (21e820, 21cd90): the turn of
            for _ in range(min(abs(n), 64)): c = product(c, c)                                      # one round is doubled each time, 2, 4, 8 ..., not added up
            r = product(r, c); l = math.sqrt(sum(x * x for x in r)) or 1; return [x / l for x in r]
        if t.curve.endswith('+'):
            h = u * u * (3 - 2 * u); r = [p + (q - p) * h + (1 - u) ** 2 * u * o + (u - 1) * u * u * j for p, q, o, j in zip(a[1], b[1], a[3], b[2])]
        else: r = [p + (q - p) * u for p, q in zip(a[1], b[1])]
        return [c + n * (e - s) for c, e, s in zip(r, K[-1][1], K[0][1])] if way == 5 and n else r


def inverse(q): return [-q[0], -q[1], -q[2], q[3]]
def product(s, c): return [s[1] * c[2] - s[2] * c[1] + s[3] * c[0] + c[3] * s[0], s[2] * c[0] - s[0] * c[2] + s[3] * c[1] + c[3] * s[1],
                           s[0] * c[1] - s[1] * c[0] + s[3] * c[2] + c[3] * s[2], s[3] * c[3] - s[0] * c[0] - s[1] * c[1] - s[2] * c[2]]


def slerp(a, b, u):
    d = sum(x * y for x, y in zip(a, b)); s = -1 if d < 0 else 1; h = math.acos(min(1, abs(d)))
    p, q = (1 - u, u) if h < .01 else (math.sin(h * (1 - u)), math.sin(h * u))
    r = [p * x + s * q * y for x, y in zip(a, b)]; l = math.sqrt(sum(x * x for x in r)) or 1
    return [x / l for x in r]


class Motion:
    def __init__(m, b, start, head):
        n, m.count, m.version, m.length, m.f10, m.f11 = struct.unpack_from('<IIIfBB', b, head + 16); m.tracks = []; m.nodes = []; m.wrong = []
        for o in struct.unpack_from('<%dI' % n, b, head + 0x30):
            q = start + o; node = text(b[q:q + 16]); flags, c = struct.unpack_from('<Ih', b, q + 16); m.nodes.append((node, flags)); q += 32
            for _ in range(c):
                t = Track(b, q, node); m.tracks.append(t)
                if t.curve != 'words' and not 0 <= q + t.length - t.end < 16: m.wrong.append('%s kind %d: %d bytes left' % (node, t.kind, q + t.length - t.end))
                if any(x[0] > y[0] for x, y in zip(t.keys, t.keys[1:])): m.wrong.append('%s kind %d: times not in order' % (node, t.kind))
                q += t.length
        if len(m.tracks) != m.count: m.wrong.append('%d tracks, head says %d' % (len(m.tracks), m.count))
        if m.version != 9: m.wrong.append('version %d' % m.version)


def show(v): return ' '.join('%.3f' % c for c in v)


if __name__ == '__main__':
    a = sys.argv[1:]
    if not a: raise SystemExit(__doc__)
    if a[0] == '-check':
        names = [os.path.join(f, x) for top in a[1:] for f, _, l in os.walk(top) for x in l]; seen = set(); total = 0; bad = 0; kinds = {}
        def one(n):
            b = open(n, 'rb').read(); return n, [(s, b[s:h + 0x30 + 4 * struct.unpack_from('<I', b, h + 16)[0]]) for s, h in pieces(b)]
        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            for i in range(0, len(names), 2000):
                for n, l in pool.map(one, names[i:i + 2000]):
                    for s, d in l:
                        total += 1; k = hash(d)
                        if k in seen: continue
                        seen.add(k)
                        try: m = Motion(d, 0, next(pieces(d))[1]); w = m.wrong
                        except Exception as e: w = [repr(e)]
                        else:
                            for t in m.tracks: kinds[t.kind] = kinds.get(t.kind, 0) + 1
                        if w: bad += 1; print('  %s %x: %s' % (n, s, '; '.join(w[:3]))) if bad < 20 else None
        print('%d motions, %d different, %d with something that does not fit' % (total, len(seen), bad)); print(' '.join('%d:%d' % x for x in sorted(kinds.items())))
    else:
        pose = a[0] == '-pose'; b = open(a[pose], 'rb').read(); P = list(pieces(b)); which = int(a[pose + 1]) if len(a) > pose + 1 else None
        for i, (s, h) in enumerate(P):
            if which is not None and which != i: continue
            m = Motion(b, s, h); print('%d at %x: %.1f = %.2f seconds, %d nodes, %d tracks' % (i, s, m.length, m.length / 60, len(m.nodes), len(m.tracks)))
            for t in m.tracks if which is not None else []:
                w = 'xyzw'[t.axis & 3] if t.kind in (*range(10, 16), 40, 41, 54, 55, 65, 66, 67, 71, 72, 80, 81, 83, 84) else ''
                print('  %-16s %s %s%s' % (t.node, name(t.kind), w, ': ' + (show(t.value(float(a[3]))) if pose and t.keys else ', '.join('%s from %g' % (x[1], x[0]) for x in t.words) if t.words else '%d keys, %g to %g, %s' % (len(t.keys), t.keys[0][0], t.keys[-1][0], show(t.keys[0][1])) if t.keys else 'empty')))
