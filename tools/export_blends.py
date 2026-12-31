"""export_blends.py -> data/blends.json + data/blends/*.png: pictures of figures whose colours can go over into others (blended palettes; Mesh_MakePictureMotions, PaletteBlend_Write of the game).
figure (as in data/persons) -> node of its tree -> [number of the blend, picture as in data/textures, the same picture with the colours fully gone over, share at the start, number of the picture in the game].
Run it after export_person.py, with the same RADIATA_DISC and RADIATA_ISO."""
import glob, hashlib, json, os, struct, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image
import disc
import roomfile as R
from export_room import HERE
import told

S = R.S


# all blended pictures of one file of figures or of a room: node -> its blends; the pictures go into out/blends
def of_pictures(b, out):
    got = {}
    kinds = {o: t for o, t, _ in R.chunks(b)}
    ns = next((R.nodes(b, o) for o, t in kinds.items() if t == 'FSS'), [])
    for node, n in enumerate(ns):
        o = n['mesh']
        if n['kind'] not in (1, 8) or kinds.get(o) != 'FPS':
            continue
        base = o + 0x10
        at, = S('<I', b, base + 0x4c)
        if not at:
            continue
        e = base + at + 4
        for j in range(S('<I', b, base + at)[0]):
            share, = S('<f', b, e + 12)
            pic, colours, many, _, first, step = S('<4h2I', b, e + 16)
            q = e + first
            ident, number = S('<2I', b, e + 4)
            try:
                f = R.picture_offset(b, o, pic)
            except ValueError:
                f = None
            if f is not None and 0 < colours <= 256:
                plain = np.frombuffer(b, '<f4', colours * 4, q).reshape(-1, 4)
                add = np.frombuffer(b, '<f4', many * 4, q + colours * 16).reshape(-1, 4)
                which = np.frombuffer(b, 'u1', many, q + (colours + many) * 16)
                goal = plain.copy()
                goal[which] += add
                raw = bytearray(b)
                old = b.index(R.uploads(b, f)[0][3], f)
                raw[old:old + colours * 4] = np.clip(goal, 0, 255).astype('u1').tobytes()
                for palette in range(2 if colours == 32 else 1):              # small pictures have two palettes side by side
                    a, z = R.picture(b, f, palette), R.picture(raw, f, palette)
                    if a is None or z is None or (a == z).all():
                        continue
                    name = lambda x: hashlib.sha1(x.tobytes() + str(x.shape).encode()).hexdigest()[:12]
                    path = '%s/blends/%s.png' % (out, name(z))
                    if not os.path.exists(path):
                        Image.fromarray(z).save(path + '.%d' % os.getpid(), 'PNG')
                        try:
                            os.replace(path + '.%d' % os.getpid(), path)
                        except PermissionError:                 # another process is saving the same picture right now
                            os.remove(path + '.%d' % os.getpid())
                    got.setdefault(str(node), []).append([number, name(a), name(z), round(share, 4), ident])
            e += step
    return got


# all blended pictures of one file: figure -> node -> its blends
def one(job):
    file, place, iso, out = job
    got = {}
    for i, b in enumerate(disc.outfits(iso, place)):
        found = of_pictures(b, out)
        if found:
            got['%d%s' % (file, '_%d' % i if i else '')] = found
    return got


if __name__ == '__main__':
    out, iso = HERE + '/data', os.environ['RADIATA_ISO']
    places = disc.sectors(os.environ['RADIATA_DISC'])
    os.makedirs(out + '/blends', exist_ok=True)
    have = sorted({int(os.path.basename(p).split('_')[0]) for p in glob.glob(out + '/persons/1*') + glob.glob(out + '/persons/2*') if os.path.isdir(p)})
    have = [int(x) for x in sys.argv[1:]] or [x for x in have if 1083 <= x <= 2293 and x in places]
    all_ = {}
    with ProcessPoolExecutor(told.WORKERS) as ex:
        for g in ex.map(one, [(n, places[n], iso, out) for n in have]):
            all_.update(g)
    if len(sys.argv) > 1:
        print(json.dumps(all_)[:1500])
    else:
        json.dump(all_, open(out + '/blends.json', 'w'))
        print(len(all_), 'figures')
