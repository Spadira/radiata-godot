"""export_facing.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
What the entries of the scene tree say about the camera (+1c of an entry becomes +6c of the object, Models_CullAll 001f3da0, Object_FaceCamera):
  OUT/facing.json   rooms, figures -> [node, what, node whose front counts, its place at first (rooms only: 12 numbers, 3 rows), its own second place (12 numbers, only if it has one)]
                    parts seen from the front only: the place with their own second place, turn and size, as Object_Matrix 001b3e40 gives it (+90, Object_UpdateMatrix 001ceaf0); those that turn to the camera: without
  what: 1 only seen from its front, 800 with that: fades edge-on, 8000 with that: the front of the one it hangs on; 10, 20, 40 turns to the camera round x, y, z; 1000 is marked for the soft glow
  OUT/near_far.json rooms -> [[x, y, z, how many cm deep in the picture the near version is seen at most, [its nodes], [nodes of the far one]]] (piece PRGL, DetailGroup_Update 001e6a30)"""
import argparse, glob, json, os
from concurrent.futures import ProcessPoolExecutor
import told

import numpy as np

import disc
import roomfile as R
from export_person import FIRST, LAST
from export_room import HERE, file_of

BITS = 0x9871                                                 # the marks that are kept


def twelve(m):
    """the three rows of a matrix as 12 numbers"""
    return [round(float(x), 5) for x in m[:3].reshape(-1)]


# the entries of one scene tree that depend on the camera; places: with their matrices
def rows(b, places):
    """the marked nodes of file b with a scene tree, see above; places: also where they are at rest"""
    out = []
    o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    if o is None:
        return out
    ns = R.nodes(b, o)
    world = R.world(ns) if places else None
    for i, n in enumerate(ns):
        what = R.S('<I', b, o + n['at'] + 0x1c)[0] & BITS
        if n['kind'] not in (1, 8) or not what:
            continue
        of = n['parent'] if what & 0x8000 and 0 <= n['parent'] < len(ns) else i
        row = [i, what, of]
        if places:
            second = R.matrix(ns[of]['rot2'], ns[of]['pos2'], ns[of]['scale2'])
            whole = what & 1 and not what & 0x70 and of > 0            # Scene_Build 0023a480 never places the root: it stays where the room is
            row.append(twelve(world[of][1 if whole else 0]))
            if whole and not np.allclose(second, np.eye(4), atol=1e-4):
                row.append(twelve(second))                            # for parts that move: the port knows their first place only
        out.append(row)
    return out


def near_far(b):
    """the things of a room that have a version for near and one for far, see above. The size of a version is 640 / depth; the disc has two groups, both with two versions, the second from 0 on"""
    out = []
    o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    ns = R.nodes(b, o) if o is not None else []
    for i, n in enumerate(ns):
        if n['kind'] != 7:
            continue
        at = n['mesh'] + 16
        many, least = R.S('<I', b, at)[0], R.S('<2f', b, at + 4)
        below = [j for j, x in enumerate(ns) if j and x['parent'] == i]
        if many != 2 or len(below) != 2 or least[1] != 0:
            raise SystemExit('a group of versions of another make: %s' % n['name'])
        out.append([round(float(x), 5) for x in R.world(ns)[i][0][:3, 3]] + [round(640 / least[0], 3), below[:1], below[1:]])
    return out


# one room: its number, its rows and what it has in two versions
def room(job):
    """job = (number, folder of the disc) -> (number in hex, its rows, its things with a near and a far version)"""
    number, folder = job
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file_of(number)))
    b = open(here[0], 'rb').read() if here else b''
    return '%x' % number, rows(b, True) if here else [], near_far(b) if here else []


# all figures of one file
def figure(job):
    """job = (file, its place in the image, the image) -> [(NUMBER or NUMBER_OUTFIT, its rows)]"""
    number, place, iso = job
    out = []
    try:
        for k, b in enumerate(disc.outfits(iso, place)):
            out.append(('%d_%d' % (number, k) if k else str(number), rows(b, False)))
    except Exception as e:                                    # what is no figure
        return []
    return out


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    places = disc.sectors(a.disc)
    with ProcessPoolExecutor(told.WORKERS) as pool:
        found = list(pool.map(room, [(n, a.disc) for n in range(1, 0x400)], chunksize=16))
        rooms = {n: l for n, l, _ in found if l}
        figures = {k: l for x in pool.map(figure, [(n, places[n], a.iso) for n in range(FIRST, LAST + 1) if n in places], chunksize=16) for k, l in x if l}
    with open(a.out + '/facing.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(rooms=rooms, figures=figures), f, separators=(',', ':'))
    with open(a.out + '/near_far.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump({n: l for n, _, l in found if l}, f, separators=(',', ':'))
    count = lambda all, bit: sum(r[1] & bit != 0 for l in all.values() for r in l)
    for name, all in (('rooms', rooms), ('figures', figures)):
        print('%d %s: %d seen from the front only, %d turn to the camera, %d glow' % (len(all), name, count(all, 1), count(all, 0x70), count(all, 0x1000)))
