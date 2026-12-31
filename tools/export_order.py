"""export_order.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
In what order the see-through parts of rooms and figures are drawn (Mesh_ChooseLayer 0020b060, Mesh_Sphere 0020af40, Mesh_SortPieces 0020b3d0, Models_CullAll 001f3da0):
  OUT/room_order.json   room -> [node, drawing layer, middle of the ball round it (3 numbers), its radius]
  OUT/wall_order.json   the same for walls that are only see-through while they fade before the camera
  OUT/figure_order.json  figure -> name of a node -> [drawing layer, middle and radius of the ball, here in the axes of its node]. Layer 0 = solid, unless its opacity is below 1: then 2
A mesh with several mixed surfaces has them listed behind that, in the order in which they are drawn: numbers of its surfaces in the gltf.
Meshes with a see-through part, and the walls that fade before the camera (rooms/N/walk.json, battle/walls.json): while they fade they are mixed too, in layer 2
(Mesh_ChooseLayer: opacity below 1). The ball is in metres and in the axes of the mesh in room.gltf: what export_room.py mirrors is mirrored here too.
A radius of 0 = the mesh has no piece at all; such ones are left out."""
import argparse, collections, glob, json, os, re, struct
from concurrent.futures import ProcessPoolExecutor
import told

import numpy as np

import disc
import export_person
import roomfile as R
from export_room import BACK, FLIP, HERE, file_of, triangles

LAYERS = {2: 1, 3: 3, 4: 6, 5: 8, 6: 11}                      # layer_kind of the mesh (+3c of its head) -> drawing layer; all others 2
GLOWS = 0x1000                                                # mark of an entry (+1c): drawing layer 7


# the drawing layer of a mesh: head = where its head lies, marks = those of its entry in the tree
def layer_of(b, head, marks):
    return 7 if marks & GLOWS else 8 if R.S('<H', b, head + 0x54)[0] & 1 else LAYERS.get(b[head + 0x3c], 2) if R.S('<I', b, head + 4)[0] else 0


# the mixed surfaces of node i's mesh in the order in which they are drawn, [] = fewer than two
def surfaces(b, ns, i, layer):
    """In a drawing layer, and with kind 0 (+3c), Mesh_SortPieces puts the mixed pieces behind the others and turns their order round. All others stay as they lie in the file.
    What a see-through mesh has besides, layers in its solid part, has its turn with it and not before"""
    try:
        parts = R.mesh(b, ns[i]['mesh'])
        filed = {id(x['pos']): k for k, x in enumerate(R.movers(b, ns, i, ns[i]['mesh'], parts))}
        groups = [g for g in R.by_picture(parts) if sum(len(triangles(x, 1)) for x in g[3])]      # as many as the gltf has surfaces (primitive)
    except (ValueError, struct.error, IndexError):
        return []
    back = -1 if layer and not b[ns[i]['mesh'] + 16 + 0x3c] else 1
    found = sorted((min(back * filed[id(x['pos'])] for x in g[3]), k) for k, g in enumerate(groups) if g[0])
    return [k for _, k in found] if len(found) > 1 else []


# all meshes of a figure
def figure(b):
    """b: its graphics -> {name of a node as in person.json: row}. What only throws a shadow is left out"""
    out, chunks = {}, list(R.chunks(b))
    tree = next((o for o, t, _ in chunks if t == 'FSS'), None)
    if tree is None:
        return out
    meshes, ns = {o for o, t, _ in chunks if t == 'FPS'}, R.nodes(b, tree)
    taken = collections.Counter()
    for i, n in enumerate(ns):
        name = R.name(n['name'])
        taken[name] += 1
        if n['kind'] not in (1, 8) or n['mesh'] not in meshes or R.name(n['name']).upper().startswith('SHADOW'):
            continue
        head = n['mesh'] + 16
        ball, own = np.array(R.S('<4f', b, head + 12)), R.matrix(n['rot2'], n['pos2'], n['scale2'])
        if not ball[3] or not np.isfinite(ball).all() or not np.isfinite(own).all():
            continue
        layer = layer_of(b, head, R.S('<I', b, tree + n['at'] + 0x1c)[0])
        middle = own @ [*ball[:3], 1]
        row = [layer] + [round(float(x * f), 4) for x, f in zip(middle, (.01, -.01, -.01))] + [round(float(ball[3] * np.linalg.norm(own[:3, :3], axis=0).max() * .01), 4)]
        out[name if taken[name] == 1 else '%s_%d' % (name, taken[name])] = row + [x for x in [surfaces(b, ns, i, layer)] if x]
    return out


# the figures of one file of the disc
def figures(job):
    """job = (file, its place, blocks or None, image of the disc, names wanted) -> [(name, its rows)]"""
    number, place, blocks, iso, wanted = job
    try:
        every = [('%d%s' % (number, '_%d' % k if k else ''), b) for k, b in enumerate(disc.outfits(iso, place))] if blocks is None else [('%d_%d' % (number, k), b) for k, b in disc.blocks(iso, place) if k in blocks]
    except (struct.error, IndexError):
        return []
    return [(name, figure(b)) for name, b in every if name in wanted]


# one room: its number and its rows
def room(job):
    """job = (number, folder of the disc, nodes that fade) -> (number in hex, its rows; the last thing in a row: only see-through while it fades)"""
    number, folder, fades = job
    here, out = glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file_of(number))), []
    if not here:
        return '%x' % number, out
    b = open(here[0], 'rb').read()
    chunks = list(R.chunks(b))
    tree = next((o for o, t, _ in chunks if t == 'FSS'), None)
    if tree is None:
        return '%x' % number, out
    meshes = {o for o, t, _ in chunks if t == 'FPS'}
    ns = R.nodes(b, tree)
    for i, (n, (_, m)) in enumerate(zip(ns, R.world(ns))):
        if n['kind'] not in (1, 8) or n['mesh'] not in meshes or not np.isfinite(m).all():
            continue
        head = n['mesh'] + 16
        ball = R.S('<4f', b, head + 12)
        clear = R.S('<I', b, head + 4)[0]                     # where its see-through part lies, 0 = none
        if not clear and i not in fades or not ball[3] or not np.isfinite(ball).all():
            continue
        sign = -1 if np.linalg.det((FLIP @ m @ BACK)[:3, :3]) < 0 else 1
        layer = layer_of(b, head, R.S('<I', b, tree + n['at'] + 0x1c)[0]) if clear else 2
        order = surfaces(b, ns, i, layer) if clear else []
        out.append([i, layer] + [round(x * f * sign * .01, 4) for x, f in zip(ball, (1, -1, -1))] + [round(ball[3] * .01, 4)] + ([order] if order else []) + [not clear])
    return '%x' % number, out


# the walls that fade
def fading(data):
    """data = folder of the converted data -> room in hex -> set of nodes that vanish before the camera, walking or fighting; empty where the files are missing"""
    found = {}
    fights = data + '/battle/walls.json'
    every = [(k, f) for k, f in json.load(open(fights, encoding='utf8')).items()] if os.path.exists(fights) else []
    for p in glob.glob(data + '/rooms/*/walk.json'):
        every.append((os.path.basename(os.path.dirname(p)), json.load(open(p, encoding='utf8')).get('fade')))
    for k, f in every:
        if f:
            found.setdefault(k, set()).update(int(n) for part in f['parts'] for n in part[0])
    return found


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    fades = fading(a.out)
    with ProcessPoolExecutor(told.WORKERS) as pool:
        rooms = {n: l for n, l in pool.map(room, [(n, a.disc, fades.get('%x' % n, set())) for n in range(1, 0x400)], chunksize=16) if l}
    # what is solid as long as it does not fade goes into a file of its own
    files = {'room_order': {}, 'wall_order': {}}
    for n, rows in rooms.items():
        for r in rows:
            files['wall_order' if r[-1] else 'room_order'].setdefault(n, []).append(r[:-1])
    for name, of in files.items():
        with open(a.out + '/%s.json' % name, 'w', encoding='utf8', newline='\n') as f:
            json.dump(of, f, separators=(',', ':'))
        print('%s: %d rooms, %d parts, at most %d in one room' % (name, len(of), sum(map(len, of.values())), max(map(len, of.values()), default=0)))
    # the figures that were made before
    if os.path.isfile(a.iso) and os.path.isdir(a.out + '/persons'):
        places, wanted, blocks = disc.sectors(a.disc), set(os.listdir(a.out + '/persons')), collections.defaultdict(set)
        for n in wanted:
            m = re.fullmatch(r'(\d+)(?:_(\d+))?', n)
            if m and export_person.FIRST <= int(m[1]) <= export_person.LAST:
                blocks[int(m[1])] = None
            elif m and m[2]:
                blocks[int(m[1])].add(int(m[2]))
        with ProcessPoolExecutor(told.WORKERS) as pool:
            all_ = {n: rows for l in pool.map(figures, [(n, places[n], k, a.iso, wanted) for n, k in sorted(blocks.items()) if n in places], chunksize=4) for n, rows in l if rows}
        with open(a.out + '/figure_order.json', 'w', encoding='utf8', newline='\n') as f:
            json.dump(all_, f, separators=(',', ':'))
        print('figure_order: %d figures, %d parts, %d of them see-through' % (len(all_), sum(map(len, all_.values())), sum(r[0] > 0 for x in all_.values() for r in x.values())))
