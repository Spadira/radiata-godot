"""floor.py FILE | FILE X Y Z | FILE X Z X Z | -obj FILE OUT.obj | -check FOLDER -- the floor of a room (RLF2, docs/walking.md): its pieces; what is under a point and how high the ground is there; whether a wall lies between
two points; all of it as a model for Blender (heights turned round); whether every floor on the disc fits. FILE is ..._RLF2.bin of an unpacked room. Heights grow downwards, as in the game. Reads only."""
import collections, glob, math, struct, sys

LAYERS = ('ground', 'event', 'camera', 'zone'); STEP, DEEP = 28.0, 250.0

class Piece:
    """kind 0 ground, 1 event, 2 camera, 3 zone; tris (corner, corner, corner, normal, number); walls (corner, corner), on the ground and in some pieces of the camera layer; corners are relative to mid"""

class Floor:
    def __init__(s, b):
        magic, n, m, at, doors = struct.unpack_from('<4sHHII', b); assert magic == b'RLF2'
        s.points = [struct.unpack_from('<4f', b, at + 16 * i) for i in range(m)]; s.pieces = []; o = 16
        for _ in range(n):
            p = Piece(); p.flags, p.id, t, w = struct.unpack_from('<4H', b, o); p.kind = p.flags & 7; p.off = p.flags >> 15; p.mid = struct.unpack_from('<3f', b, o + 8)
            p.low = struct.unpack_from('<3f', b, o + 24); p.high = struct.unpack_from('<3f', b, o + 36); o += 48
            p.tris = [struct.unpack_from('<4HI', b, o + 12 * i) for i in range(t)]; o += 12 * t; p.walls = [struct.unpack_from('<2H', b, o + 4 * i) for i in range(w)]; o += 4 * w; s.pieces.append(p)
        s.end, s.at = o, at
    def corner(s, p, i): q = s.points[i]; return q[0] + p.mid[0], q[1] + p.mid[1], q[2] + p.mid[2]
    def hit(s, p, x, y, z):
        """(height, number, normal) where the piece lies over or under the point, or None; the first triangle counts"""
        x -= p.mid[0]; z -= p.mid[2]
        if p.off or not (p.low[0] <= x <= p.high[0] and p.low[2] <= z <= p.high[2]): return None
        for a, b, c, n, number in p.tris:
            A, B, C = s.points[a], s.points[b], s.points[c]
            if any((z - P[2]) * (Q[0] - P[0]) - (x - P[0]) * (Q[2] - P[2]) < 0 for P, Q in ((A, B), (B, C), (C, A))): continue
            if p.kind: h = (min(A[1], B[1], C[1]) + max(A[1], B[1], C[1])) / 2
            else:
                ux, uy, uz = (B[i] - A[i] for i in range(3)); vx, vy, vz = (C[i] - A[i] for i in range(3)); d = uz * vx - ux * vz or 1.0
                h = A[1] - ((x - A[0]) * (uy * vz - uz * vy) + (z - A[2]) * (ux * vy - uy * vx)) / d if d else A[1]
            return h + p.mid[1], number, s.points[n][:3]
        return None
    def under(s, x, y, z):
        """what the game finds: {'y': height, 'ground': number with the piece in the top byte, 'event': three numbers, 'camera': .., 'zone': ..}; ground missing = no floor"""
        y -= STEP; out = {'y': y}; best = None; top = 3.4e38
        for i, p in enumerate(s.pieces):
            r = s.hit(p, x, y, z)
            if not r: continue
            h, number, normal = r; d = h - y
            if p.kind == 0:
                if d < -DEEP or best is not None and (best < 0 and best >= d or best >= 0 and (d <= 0 or best <= d)): continue
                best = d; out.update(y=h, ground=number & 0xffffff | i << 24, normal=normal)
            elif p.kind == 1:
                if abs(d - STEP) <= 50: out['event'] = out.get('event', 0) | number & sum(255 << 8 * k for k in range(3) if p.flags >> 4 + k & 1)
            elif p.kind == 2:
                if y < h < top: top = h; out['camera'] = number & 0xffffff | i << 24
            elif abs(d - STEP) <= 50: out['zone'] = number
        return out
    def wall(s, i, x, z, X, Z):
        """nearest wall of ground piece i between two points: (distance, corner, corner) or None"""
        p = s.pieces[i]; best = None
        for a, b in p.walls:
            A, B = s.corner(p, a), s.corner(p, b); dx, dz, ex, ez = X - x, Z - z, B[0] - A[0], B[2] - A[2]; d = dx * ez - dz * ex
            if not d: continue
            t = ((A[0] - x) * ez - (A[2] - z) * ex) / d; u = ((A[0] - x) * dz - (A[2] - z) * dx) / d
            if 0 <= t <= 1 and 0 <= u <= 1 and (best is None or t * math.hypot(dx, dz) < best[0]): best = t * math.hypot(dx, dz), A, B
        return best

if __name__ == '__main__':
    a = [x for x in sys.argv[1:] if x not in ('-obj', '-check')]
    if '-check' in sys.argv:
        C = collections.Counter(); bad = []
        for f in glob.glob(a[0] + '/*/*RLF2.bin'):
            b = open(f, 'rb').read()
            try: F = Floor(b)
            except Exception as e: bad.append((f[-40:], repr(e))); continue
            C['files'] += 1; C['pieces end where the points begin'] += 0 <= F.at - F.end < 16
            for p in F.pieces:
                C[LAYERS[p.kind] if p.kind < 4 else p.kind] += 1; C['flags %x' % p.flags] += 1
                if p.kind and p.walls: C['walls on other layers'] += 1
                if p.kind: continue
                key = lambda i: tuple(round(v, 1) for v in F.points[i][:3]); E = collections.Counter(frozenset((key(t[i]), key(t[(i + 1) % 3]))) for t in p.tris for i in range(3)); W = {frozenset((key(q), key(r))) for q, r in p.walls}; out = {e for e, n in E.items() if n == 1}
                C['walls'] += len(W); C['walls that are outer edges'] += len(W & out); C['outer edges'] += len(out); C['walls inside'] += len(W & set(E) - out)
        print(dict(C), bad[:4]); sys.exit()
    F = Floor(open(a[0], 'rb').read())
    if '-obj' in sys.argv:
        n = 1
        with open(a[1], 'w') as o:
            for i, p in enumerate(F.pieces):
                o.write('o %s_%d_%02d\n' % (LAYERS[p.kind], i, p.id))
                for t in p.tris:
                    for c in t[:3]: v = F.corner(p, c); o.write('v %.3f %.3f %.3f\n' % (v[0] / 100, -v[1] / 100, -v[2] / 100))
                    o.write('f %d %d %d\n' % (n, n + 1, n + 2)); n += 3
    elif len(a) == 5:
        x, z, X, Z = map(float, a[1:]); r = [(i, F.wall(i, x, z, X, Z)) for i, p in enumerate(F.pieces) if p.kind == 0]; print(*['piece %d: wall after %.1f, from %.0f %.0f to %.0f %.0f' % (i, w[0], w[1][0], w[1][2], w[2][0], w[2][2]) for i, w in r if w] or ['nothing in between'], sep='\n')
    elif len(a) == 4: print(*['%-7s %s' % (k, '%.2f' % v if k == 'y' else '%08x' % v if isinstance(v, int) else '%.2f %.2f %.2f' % v) for k, v in F.under(*map(float, a[1:])).items()], sep='\n')
    else:
        for i, p in enumerate(F.pieces): print('%3d %-6s %-3s id %3d  %4d triangles %4d walls  middle %.0f %.0f %.0f' % (i, LAYERS[p.kind], 'off' if p.off else '', p.id, len(p.tris), len(p.walls), *p.mid))
