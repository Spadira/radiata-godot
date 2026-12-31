"""export_face_films.py [FILE ...] -> data/face_films.json + data/textures/*.png: lids and mouths of figures that are films of pictures instead of moved corners (most animals and beasts).
figure (as in data/persons) -> number of the shape (5 = lids, 1 to 3 = mouth) -> [node of its tree, pictures as in the names of the materials, length of a round, steps [[lasts, pictures in the order of those before]]].
How far the shape has gone, 0 to 100, is the time in the film. Face_FindShapes, FaceShape_Step and PictureStrip_Choose of the game.
Run it after export_person.py, with the same RADIATA_DISC and RADIATA_ISO."""
import glob, json, os, struct, sys
from concurrent.futures import ProcessPoolExecutor
import told

import disc
import export_moving_pictures as M
import roomfile as R
from export_room import HERE, write

S = R.S
SHAPES = {0x3e8: 5, 0x3f2: 1, 0x3f3: 2, 0x3f4: 3}      # number of the film -> shape whose place it takes


def films(b, o):
    """[(number of the film, number of its picture)] of the mesh at o"""
    base = o + 16
    at, = S('<I', b, base + 0x48)
    return [(S('<I', b, e + 12)[0], S('<I', b, e + 8)[0]) for e in range(base + at + 4, base + at + 4 + 0x10 * S('<I', b, base + at)[0], 0x10)] if at else []


def one(job):
    """all figures of one file: ({figure: its films}, [what could not be read])"""
    file, place, iso, out = job
    got, odd = {}, []
    for i, b in enumerate(disc.outfits(iso, place)):
        name = '%d%s' % (file, '_%d' % i if i else '')
        kinds = {o: t for o, t, _ in R.chunks(b)}
        ns = next((R.nodes(b, o) for o, t in kinds.items() if t == 'FSS'), [])
        for node, n in enumerate(ns):
            o = n['mesh']
            if n['kind'] not in (1, 8) or kinds.get(o) != 'FPS':
                continue
            for number, picture in films(b, o):
                if number not in SHAPES:
                    odd.append('%s node %d: film %x' % (name, node, number))
                    continue
                try:
                    f, palettes = M.shown(b, o, picture)
                    film = M.film(b, f)
                    if not film:
                        raise ValueError('no film behind its picture')
                    keys = [M.key(b, f, p, out) for p in palettes]
                    steps = [[long, [M.key(b, g, p, out) for p in palettes]] for g, long in film[2]]
                    if not keys or None in keys or any(None in s[1] for s in steps):
                        raise ValueError('a picture cannot be read')
                    got.setdefault(name, {})[str(SHAPES[number])] = [node, keys, film[1], steps]
                except (ValueError, struct.error, IndexError, KeyError) as e:
                    odd.append('%s node %d film %x: %s' % (name, node, number, e))
    return got, odd


if __name__ == '__main__':
    out, iso = HERE + '/data', os.environ['RADIATA_ISO']
    places = disc.sectors(os.environ['RADIATA_DISC'])
    have = sorted({int(os.path.basename(p).split('_')[0]) for p in glob.glob(out + '/persons/[12]*') if os.path.isdir(p)})
    have = [int(x) for x in sys.argv[1:]] or [x for x in have if x in places]
    all_ = {}
    with ProcessPoolExecutor(told.WORKERS) as ex:
        for got, odd in ex.map(one, [(n, places[n], iso, out) for n in have]):
            all_.update(got)
            for x in odd:
                print('left out', x)
    if len(sys.argv) > 1:
        print(json.dumps(all_)[:1500])
    else:
        write(out + '/face_films.json', all_)
        print(len(all_), 'figures;', 'shapes', sorted({k for f in all_.values() for k in f}))
