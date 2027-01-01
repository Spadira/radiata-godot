"""cameras.py FOLDER | FOLDER X Y Z [RAIL] | -check FOLDER -- the walking cameras of a room (docs/camera.md): the rails it has; where the camera stands and looks when Jack is at X Y Z; whether every room on the disc can be read.
FOLDER is an unpacked room, with 0003 (movements) and 0002 (model). RAIL = only this one, as a camera area on the floor demands. Heights grow downwards, angles in degrees. Reads only."""
import glob, math, os, struct, sys
import motions

def dist(a, b): return math.sqrt(sum((x - y) ** 2 for x, y in zip(a, b)))

class Rail:
    """number; camera, target, view: a track of motions.py or a fixed value"""
    def __init__(s, number, tracks, places):
        n = 'RailCam%02d' % number; s.number = number
        of = lambda node, name, else_: next((t for t in tracks if t.node == node[:15] and motions.name(t.kind) == name), else_)
        s.camera = of(n, 'place', places.get(n)); s.target = of(n + 'Target', 'place', places.get(n + 'Target')); s.view = of(n, 'angle of view', None)
    @staticmethod
    def at(x, t): return x.value(t) if isinstance(x, motions.Track) else x
    def nearest(s, p):
        """(distance, time): the moment at which the target is nearest to p, by the game's own search: nearest key, then ten points between its neighbours, again and again"""
        T = s.target
        if not isinstance(T, motions.Track) or len(T.keys) < 2: return dist(s.at(T, 0), p), 0.0
        k = T.keys; e = k[-1][0]; j = min(range(len(k)), key=lambda i: dist(k[i][1], p)); ring = dist(k[0][1], k[-1][1]) < .017
        if ring and j == len(k) - 1: j = 0
        lo = k[-2][0] if j == 0 and ring else k[max(j - 1, 0)][0]; hi = k[min(j + 1, len(k) - 1)][0]
        while True:
            d = hi - lo if lo < hi else hi + e - lo; q = [lo] + [(lo + d * i / 9) - (e if lo + d * i / 9 >= e and i < 9 else 0) for i in range(1, 9)] + [hi]; r = [dist(T.value(t), p) for t in q]; i = min(range(10), key=lambda i: r[i])
            if d < .08: return r[i], q[i]
            lo, hi = q[max(i - 1, 0)], q[min(i + 1, 9)]

class Cameras:
    def __init__(s, folder):
        a = open(glob.glob(folder + '/0*_FAS_.bin')[0], 'rb').read(); m = b''.join(open(f, 'rb').read() for f in glob.glob(folder + '/0002_*.bin')); s.tracks = [t for x, h in motions.pieces(a) for t in motions.Motion(a, x, h).tracks]
        s.places = {}; p = m.find(b'RailCam')
        while p >= 0:
            n = motions.text(m[p:p + 24]); back = next((q for q in (0x90, 0x8c) if struct.unpack_from('<H', m, p - q + 2)[0] == q), 0)
            if back and n[7:9].isdigit(): s.places.setdefault(n, list(struct.unpack_from('<3f', m, p - back + 0x34)))
            p = m.find(b'RailCam', p + 7)
        s.rails = [Rail(n, s.tracks, s.places) for n in sorted({int(n[7:9]) for n in s.places})]
    def look(s, p, only=None):
        """(rail, time, camera, target, angle of view in degrees or None = 40)"""
        d, t, r = min(((*r.nearest(p), r) for r in s.rails if only in (None, r.number)), key=lambda x: x[0]); v = r.at(r.view, t) if r.view else None
        return r.number, t, r.at(r.camera, t), r.at(r.target, t), math.degrees(v[0]) if v else None

if __name__ == '__main__':
    a = [x for x in sys.argv[1:] if x != '-check']; xyz = lambda v: '%8.1f %8.1f %8.1f' % tuple(v)
    if '-check' in sys.argv:
        n = {}; bad = []
        for f in glob.glob(a[0] + '/*'):
            if not glob.glob(f + '/0*_FAS_.bin') or not glob.glob(f + '/*RLF2.bin'): continue
            try: C = Cameras(f)
            except Exception as e: bad.append((os.path.basename(f), repr(e))); continue
            n['rooms'] = n.get('rooms', 0) + 1; n['with rails'] = n.get('with rails', 0) + bool(C.rails)
            for r in C.rails:
                n['rails'] = n.get('rails', 0) + 1
                for w in ('camera', 'target'): k = w + (' moves' if isinstance(getattr(r, w), motions.Track) else ' stands' if getattr(r, w) else ' MISSING'); n[k] = n.get(k, 0) + 1
                n['view changes'] = n.get('view changes', 0) + bool(r.view and len(r.view.keys) > 1)
        print(n, len(bad), 'not read', bad[:3])
    else:
        C = Cameras(a[0])
        if len(a) > 3: n, t, c, g, v = C.look(tuple(map(float, a[1:4])), int(a[4]) if len(a) > 4 else None); print('rail %d at %.1f (60 = a second of its motion)\ncamera %s\nlooks at %s\nangle of view %s' % (n, t, xyz(c), xyz(g), '%.2f' % v if v else 'as it was'))
        for r in C.rails if len(a) < 4 else ():
            T = r.target; print('rail %d: %s' % (r.number, '%d points, %.0f to %.0f' % (len(T.keys), T.keys[0][0], T.keys[-1][0]) if isinstance(T, motions.Track) else 'stands'))
            for t in [k[0] for k in T.keys] if isinstance(T, motions.Track) else [0]: v = r.at(r.view, t) if r.view else None; print('  %6.1f  target %s   camera %s   %s' % (t, xyz(r.at(T, t)), xyz(r.at(r.camera, t)), '%.1f' % math.degrees(v[0]) if v else ''))
