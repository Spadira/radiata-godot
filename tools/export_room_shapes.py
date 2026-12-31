"""export_room_shapes.py -- things of a room that change their shape: stems that shrink under the lift, leaves used as doors, flowers that close at night, steam, grass.
data/room_shapes.json    room (hex) -> dict(meshes, tracks)
  meshes   name of the object in room.gltf -> dict(shapes, surfaces)
    shapes    [[number, strength at the start, least, most], ..], in percent
    surfaces  for every surface of the object: for every shape [how far each corner moves at full strength, the same for its normal], as Godot counts, packed (float32, base64); null = nothing moves
    or dict(like): the same as another object
  tracks   number of the node -> [only by order?, [[place of the shape in the list, [form, before, after, keys]], ..], [names of all objects that show it]]
Several objects may have one mesh. Then its data are in the memory once, and all of them change with the one that owns it (Scene_Build 0023a480, last walk; Mesh_ShareData 00230ac0).
Motion_SetValues 002203f0, kinds 62 to 64; Face_SetStrength 001eec30; block 65 of a mesh (docs/formats.md).
Needs RADIATA_DISC, as the other export tools, and comes after export_room.py. RADIATA_OUT = another folder to write into."""
import base64, glob, json, os, struct
from concurrent.futures import ProcessPoolExecutor
import numpy as np
import export_marks_more as M
import export_walk as W
import told
from export_room import BACK, FLIP, triangles

R, S = W.R, W.S
DATA, DISC = W.HERE + '/data', os.environ.get('RADIATA_DISC', '')
STRAIGHT = {62: True, 63: True, 64: False}                 # strength of a shape: keys without slopes?


def shape(b, o, filed):
    """one block of a changed shape -> ([number, start, least, most], per batch in the order of the file: shifts of the corners and of their normals, 6 numbers each)"""
    number, count, _, at = S('<4I', b, o + 0x10)            # at: where the shifts begin; one bit per batch stands before them
    if count != len(filed):
        raise ValueError('shape at %x is for %d batches, not %d' % (o, count, len(filed)))
    q, out = o + 0x10 + at, []
    for k, x in enumerate(filed):
        move = np.zeros((len(x['pos']), 6))
        if b[o + 0x30 + k // 8] >> k % 8 & 1:
            n, _, size = S('<3I', b, q)
            row = np.frombuffer(b, '<f4', n * 8, q + 16).reshape(n, 8)      # shift, 0, the same for the normal, number of the corner; for one percent
            move[np.frombuffer(b, '<u4', n * 8, q + 16).reshape(n, 8)[:, 7]] = row[:, [0, 1, 2, 4, 5, 6]] * 100
            q += size
        out.append(move)
    return [number, *(round(x, 4) for x in S('<3f', b, o + 0x24))], out


def packed(a):
    """numbers as float32 in base64, None = all are 0"""
    return base64.b64encode(np.ascontiguousarray(a, '<f4').tobytes()).decode() if np.abs(a).max(initial=0) > 1e-6 else None


def room(called):
    """(number of the room in hex, what changes its shape in it, what could not be read)"""
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (DISC, W.file_of(int(called, 16))))), '')
    graphics, moves = (next(iter(glob.glob(folder + x)), None) if folder else None for x in ('/0002_*.bin', '/0003_*FAS_.bin'))
    if not graphics or not moves:
        return called, {}, []
    b = open(graphics, 'rb').read()
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    if not any(n['kind'] == 65 for n in ns):
        return called, {}, []
    names = {int(i): x['name'] for i, x in json.load(open('%s/rooms/%s/room.json' % (DATA, called), encoding='utf8'))['live'].items()}
    ring = R.Ring(W.name(n['name'].encode('latin1')) for n in ns)
    mine = {}
    for j, n in enumerate(ns):
        if n['kind'] == 65 and n['parent'] in names:
            mine.setdefault(n['parent'], []).append(n['mesh'])
    motion, tracks = open(moves, 'rb').read(), {}
    h = W.table(motion)
    start = h - S('<I', motion, h + 8)[0]
    for o in S('<%dI' % S('<I', motion, h + 16)[0], motion, h + 0x30) if h >= 0 and S('<I', motion, h + 24)[0] == 9 else ():
        q = start + o
        node, alone, count = W.name(motion[q:q + 16]), S('<I', motion, q + 16)[0] & 0x10, S('<h', motion, q + 20)[0]
        i, q = ring.find(node), q + 32
        for _ in range(count):
            before, after, _, _, kind, many, size = S('<BBBBhhi', motion, q)
            if kind in STRAIGHT and many > 0 and i in mine:   # 16 bytes before the keys name the shape
                numbers = [S('<I', b, o_ + 0x10)[0] for o_ in mine[i]]
                number = S('<I', motion, q + 16)[0]
                if number in numbers:
                    row = tracks.setdefault(str(i), [int(bool(alone or node.startswith('EVA_'))), [], []])
                    row[1].append([numbers.index(number), ['line' if STRAIGHT[kind] else 'curve', before, after, M.keys(motion, q + 32, many, 1, STRAIGHT[kind])]])
            q += size
    meshes, bad = {}, []
    whole = R.world(ns)
    for i in mine:
        if str(i) not in tracks:
            continue
        try:
            parts = R.mesh(b, ns[i]['mesh'])
            filed = R.movers(b, ns, i, ns[i]['mesh'], parts)
            shapes = [shape(b, o, filed) for o in mine[i]]
        except (ValueError, struct.error, IndexError) as e:
            bad.append('%s: %s' % (names[i], e))
            del tracks[str(i)]
            continue
        made = {}                                             # (turned over by its place or not, how its surfaces are divided) -> the first object that is so
        for o in [i] + [o for o, n in enumerate(ns) if o != i and o in names and n['kind'] in (1, 8) and n['mesh'] == ns[i]['mesh']]:
            tracks[str(i)][2].append(names[o])
            sign = -1 if np.linalg.det((FLIP @ whole[o][1] @ BACK)[:3, :3]) < 0 else 1
            parts = R.mesh(b, ns[o]['mesh'])                  # what slides or has a colour of its own is a surface for itself, and that is up to each object
            for k, x in enumerate(R.movers(b, ns, o, ns[o]['mesh'], parts)):
                x['shifts'] = [s[k] for _, s in shapes]
            so = sign, tuple(len(q) for _, _, _, q in R.by_picture(parts))
            if so in made:
                meshes[names[o]] = dict(like=made[so])
                continue
            made[so] = names[o]
            turned = np.array([.01, -.01, -.01, 1, -1, -1]) * sign    # as primitive() of export_room.py turns places and normals
            surfaces = []
            for _, _, _, q in R.by_picture(parts):
                if sum(len(triangles(x, sign)) for x in q):   # as many as the object has in room.gltf
                    at = [np.concatenate([x['shifts'][k] for x in q]) * turned for k in range(len(shapes))]
                    surfaces.append([[packed(a[:, :3]), packed(a[:, 3:])] for a in at])
            meshes[names[o]] = dict(shapes=[s for s, _ in shapes], surfaces=surfaces)
    return called, dict(meshes=meshes, tracks=tracks) if meshes else {}, bad


if __name__ == '__main__':
    told.no_options()
    with ProcessPoolExecutor(told.WORKERS) as pool:
        found = list(pool.map(room, sorted(os.listdir(DATA + '/rooms')), chunksize=8))
    out = {r: x for r, x, _ in found if x}
    path = os.environ.get('RADIATA_OUT', DATA) + '/room_shapes.json'
    json.dump(out, open(path, 'w', newline='\n', encoding='utf8'), separators=(',', ':'), ensure_ascii=False)
    for r, _, bad in found:
        if bad:
            print(r, bad)
    print('%d rooms, %d things, %d KB' % (len(out), sum(len(x['meshes']) for x in out.values()), os.path.getsize(path) // 1024))
