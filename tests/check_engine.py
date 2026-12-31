"""check_engine.py [rooms/a3 persons/1083_1 ...] -- exported models, turned back into batches for the real game, must show the triangles of the disc: none missing, none too many.
Needs data/ of these models, RADIATA_DISC and RADIATA_ISO."""
import collections, json, os, struct, sys, tempfile
import numpy as np
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE + '/tools')
import engine_convert as C
import roomfile as R


# the triangles of these batches as a bag, whatever their order and first corner; those too thin to be seen are left out
def soup(raws):
    s = collections.Counter()
    for x in raws:
        q = R.batches(x + bytes(16), 0, len(x), 1)[0]
        p = q['pos'].astype(float) + 0.0137
        for t in C.triangles(q):
            if np.linalg.norm(np.cross(p[t[1]] - p[t[0]], p[t[2]] - p[t[0]])) > .5:            # not those too thin to see
                s[tuple(sorted(map(tuple, (p[t] / max(1, abs(p[t]).max() / 500)).round().tolist())))] += 1
    return s


bad = 0
with tempfile.TemporaryDirectory() as tmp:
    for what in sys.argv[1:] or ['rooms/a3', 'persons/1083_1', 'persons/1178']:
        kind, name = what.split('/')
        src = '%s/data/%s/%s' % (HERE, what, kind[:-1])
        j, b = json.load(open(src + '.gltf', encoding='utf8')), open(src + '.bin', 'rb').read()
        j['buffers'] = [dict(byteLength=len(b))]
        t = json.dumps(j).encode()
        t, b = t + b' ' * (-len(t) % 4), b + bytes(-len(b) % 4)
        os.makedirs('%s/mod/%s' % (tmp, kind), exist_ok=True)
        path = '%s/mod/%s/%s.glb' % (tmp, kind, name)
        with open(path, 'wb') as f:
            f.write(struct.pack('<4s2I', b'glTF', 2, 28 + len(t) + len(b)) + struct.pack('<I4s', len(t), b'JSON') + t + struct.pack('<I4s', len(b), b'BIN\0') + b)
        out, left = C.convert(path)
        a, c = soup(x for x, _ in out), soup(y for _, v in out for y in v)
        a_, c_ = list((a - c).elements()), list((c - a).elements())
        for x in a_[:]:                                    # the same, rounded to the other side
            y = next((y for y in c_ if abs(np.array(sorted(x)) - np.array(sorted(y))).max() <= 1), None)
            if y:
                a_.remove(x)
                c_.remove(y)
        lost, more = len(a_), len(c_)
        bad += bool(lost or more or not a)
        print('%s: %d batches, %d triangles, %d missing, %d too many, not converted: %s' % (what, len(out), sum(a.values()), lost, more, left or 'nothing'))
sys.exit(bool(bad))
