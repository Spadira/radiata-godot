"""export_room.py [--disc FOLDER] [--out FOLDER] [--fog] ROOM ... | all
Turns rooms (hex numbers) of an extracted disc into files Godot and Blender open:
  OUT/rooms/a3/room.gltf + room.bin   every object under its own name from the disc
  OUT/rooms/a3/room.json              walkable floor, doors, camera, counts for the tests
  OUT/rooms/a3/layers.json            only where needed: fur, shine and second pictures (layers.py)
  OUT/rooms/a3/depths.json            only where needed: see-through surfaces that hide what is drawn behind them later
  OUT/textures/<key>.png              each picture once, named after its content
Units: 1 = 100 of the game's, Y up. The disc folder may also come from RADIATA_DISC."""
import argparse, glob, hashlib, json, os, re, struct, sys, time, zlib
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image
import layers
import roomfile as R
from rooms import FILES, file_of
import told

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FLIP = np.diag([.01, -.01, -.01, 1.])           # the game's height grows downwards
BACK = np.linalg.inv(FLIP)


def write(path, what):
    """somebody may be reading it just now: never half written"""
    tmp = '%s.%d' % (path, os.getpid())
    open(tmp, 'wb').write(what if isinstance(what, (bytes, bytearray)) else json.dumps(what, ensure_ascii=False).encode('utf8'))
    for _ in range(100):
        try:
            return os.replace(tmp, path)
        except PermissionError:
            time.sleep(.05)
    os.replace(tmp, path)


def triangles(batch, turn=1):
    """strip lengths -> triangles whose front is the side the normals point to. What is drawn from its front only goes by the turn of the strip alone, as in the vector programs: the normals of a pleated cape point anywhere. turn: -1 if the object is mirrored"""
    p, out, at = batch['pos'], [], 0
    for n in batch['strips']:
        i = np.arange(at, at + n - 2)
        odd = (i - at) % 2 == 1
        out.append(np.stack([i, np.where(odd, i + 2, i + 1), np.where(odd, i + 1, i + 2)], 1))
        at += n
    t = np.concatenate(out) if out else np.zeros((0, 3), int)
    g = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]])
    t, g = t[(g * g).sum(1) > 0], g[(g * g).sum(1) > 0]
    if batch.get('front'):
        t = t if turn > 0 else t[:, [0, 2, 1]]
    elif batch['normal'] is not None and len(t):
        back = (g * batch['normal'][t].sum(1)).sum(1) < 0
        t[back] = t[back][:, [0, 2, 1]]
    return t


# the binary part of a gltf file while it is made
class Buffer:
    # empty
    def __init__(self):
        self.data, self.views, self.acc = bytearray(), [], []

    # a column of numbers; returns the number of its accessor. norm: whole numbers stand for 0 to 1, box: with least and most
    def add(self, a, kind, target, norm=False, box=False):
        a = np.ascontiguousarray(a)
        code = {'f4': 5126, 'u4': 5125, 'u1': 5121}[a.dtype.str[1:]]
        self.data += b'\0' * (-len(self.data) % 4)
        self.views.append(dict(buffer=0, byteOffset=len(self.data), byteLength=a.nbytes, **({'target': target} if target else {})))
        self.data += a.tobytes()
        d = dict(bufferView=len(self.views) - 1, componentType=code, count=len(a), type=kind)
        if norm:
            d['normalized'] = True
        if box:
            d['min'], d['max'] = a.min(0).tolist(), a.max(0).tolist()
        self.acc.append(d)
        return len(self.acc) - 1


# batches of one material as one mesh. sign, turn: -1 for what the game mirrors; None = nothing to see
def primitive(buf, batches, sign, material, turn=0):
    pos, nor, uv, col, tri, n, moves = [], [], [], [], [], 0, []
    for x in batches:
        k = len(x['pos'])
        f = np.array([1, -1, -1]) * sign
        t = triangles(x, turn or sign)
        pos.append(x['pos'] * f * .01)
        a = x['normal'] if x['normal'] is not None else np.tile([0, -1., 0], (k, 1))
        a = a * f
        nor.append(a / np.maximum(np.linalg.norm(a, axis=1, keepdims=True), 1e-6))
        uv.append(x.get('uv', np.zeros((k, 2))))
        slides, mirrors = x.get('moves', (0, 0))
        moves.append(np.tile(np.array([slides + 2 * x.get('shift', 0), mirrors], '<f4'), (k, 1)))      # shift 1: + 2, shift 2: + 4
        rgba = x.get('rgba', np.full((k, 4), 128, 'u1'))
        if x.get('bare'):                                        # the chip takes 128 as 1 only where it multiplies with a picture; without one 255 is full
            rgba = np.concatenate([np.round(rgba[:, :3] * (128 / 255)).astype('u1'), rgba[:, 3:]], 1)
        col.append(rgba)
        tri.append((t[:, ::-1] if sign < 0 else t) + n)          # a mirrored mesh turns its triangles over
        n += k
    t = np.concatenate(tri)
    if not len(t):
        return None
    c = np.concatenate(col).copy()
    c[:, 3] = np.minimum(c[:, 3].astype(int) * 2, 255)
    return dict(attributes=dict(POSITION=buf.add(np.concatenate(pos).astype('<f4'), 'VEC3', 34962, box=True),
                                NORMAL=buf.add(np.concatenate(nor).astype('<f4'), 'VEC3', 34962),
                                TEXCOORD_0=buf.add(np.concatenate(uv).astype('<f4'), 'VEC2', 34962),
                                **(dict(TEXCOORD_1=buf.add(np.concatenate(moves), 'VEC2', 34962)) if any(x.any() for x in moves) else {}),       # what moves: surface.gdshaderinc
                                COLOR_0=buf.add(c, 'VEC4', 34962, norm=True)),
                indices=buf.add(t.reshape(-1).astype('<u4'), 'SCALAR', 34963), material=material)


def doors(folder, floor_file):
    """number -> where it leads and where it stands"""
    out = {}
    f = folder + '/0000_slz3_RBAD.bin'
    if os.path.exists(f):
        b = open(f, 'rb').read()
        for i in range(R.S('<I', b, 8)[0] if len(b) > 0x80 else 0):
            if 0x80 + i * 0x28 + 0x28 > len(b):
                break
            to, no = R.S('<HB', b, 0x80 + i * 0x28 + 0x24)
            if to & 0x3ff:
                out.setdefault(no & 0x3f, dict(room='%x' % (to & 0x3ff), entry=to >> 10))
    b = floor_file
    at, = R.S('<I', b, 12)
    if at and at + 8 <= len(b):
        for i in range(R.S('<I', b, at)[0]):
            if at + 8 + 12 * i + 12 > len(b):
                break
            x, y, z, flags, angle = R.S('<3hHh', b, at + 8 + 12 * i)
            if not flags & 0x8000:
                out.setdefault(i, {}).update(pos=[x * .01, -y * .01, -z * .01], angle=angle * 360 / 4096)
    return out


# one room; returns its number, what was made and what went wrong
def export(job):
    room, disc, out = job
    folder = glob.glob('%s/kods/%04d_*' % (disc, file_of(room)))
    files = {f[-8:-4]: f for f in sorted(glob.glob(folder[0] + '/*.bin'))} if folder else {}
    g = next(iter(glob.glob(folder[0] + '/0002_*.bin')), None) if folder else None      # named after its first chunk, so any name
    if not g or 'RLF2' not in files:
        return '%x' % room, None, 'no graphics or floor on the disc'
    b, fl = open(g, 'rb').read(), open(files['RLF2'], 'rb').read()
    here = '%s/rooms/%x' % (out, room)
    os.makedirs(out + '/textures', exist_ok=True)
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    starts = {o for o, t, _ in R.chunks(b) if t == 'FPS'}
    buf, G = Buffer(), dict(asset=dict(version='2.0', generator='radiata-godot'), scene=0, nodes=[], meshes=[], materials=[], textures=[], images=[])
    keys, mats, skipped, used = {}, {}, [], {}
    empty = []                                                  # meshes without a single batch: 777 in the rooms of the disc, they are told so that one that is only read wrongly is seen
    depths = {}                                                 # mesh -> its see-through materials that write their depth (Room.writes_depth)
    names, prims, again = {}, 0, {}                             # again: mesh -> surface -> what is drawn over it again (layers.py)

    # name of the picture of a mesh, saved once; None = it has none
    def texture(o, which):
        f = R.picture_offset(b, o, which[0])
        if f is None:
            return None
        at = f, which[1]
        if at not in keys:
            p = R.picture(b, *at)
            if p is None:
                keys[at] = None
            else:
                key = hashlib.sha1(p.tobytes() + str(p.shape).encode()).hexdigest()[:12]
                keys[at] = key
                path = '%s/textures/%s.png' % (out, key)
                if not os.path.exists(path):
                    tmp = '%s.%d' % (path, os.getpid())
                    Image.fromarray(p).save(tmp, 'PNG')
                    try:
                        os.replace(tmp, path)
                    except PermissionError:                 # another room is saving the same picture right now
                        os.remove(tmp)
                used[key] = [p.shape[1], p.shape[0], bool((p[..., 3] < 250).any())]
        return keys[at]

    # number of the material for this picture and way of drawing
    def material(key, clear, how):
        if (key, how) not in mats:
            m = dict(name='%s%s' % (key or 'plain', how), doubleSided='_front' not in how, pbrMetallicRoughness=dict(metallicFactor=0, roughnessFactor=1))
            if key:
                G['images'].append(dict(uri='../../textures/%s.png' % key))
                G['textures'].append(dict(source=len(G['images']) - 1))
                m['pbrMetallicRoughness']['baseColorTexture'] = dict(index=len(G['textures']) - 1)
            m['alphaMode'] = 'BLEND' if clear else 'MASK'
            mats[key, how] = len(G['materials'])
            G['materials'].append(m)
        return mats[key, how]

    tree = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    called, pivot, on = {}, {}, {}                              # for the mods: about what an object turns, and what it hangs on
    for i, (n, (own, m)) in enumerate(zip(ns, R.world(ns))):
        if n['kind'] not in (1, 8) or n['mesh'] not in starts:         # 8: far and near version of the same thing, the game shows one of them
            continue
        name = R.name(n['name'])
        names[name] = names.get(name, 0) + 1
        if names[name] > 1:
            name += '_%d' % names[name]
        called[i] = name
        k = n['parent']
        while k > 0 and k not in called:
            k = ns[k]['parent']
        if k > 0:
            on[name] = called[k]
        if np.isfinite(own).all():
            pivot[name] = (FLIP @ own[:, 3])[:3].round(5).tolist()
        try:
            parts = R.mesh(b, n['mesh'])
            R.movers(b, ns, i, n['mesh'], parts)
        except (ValueError, struct.error) as e:
            skipped.append('%s: %s' % (name, e))
            continue
        if not any(len(q) for _, q in parts):
            empty.append(name)
            continue
        w = FLIP @ m @ BACK
        if not np.isfinite(w).all():
            skipped.append('%s: placement is not a number' % name)
            continue
        sign = -1 if np.linalg.det(w[:3, :3]) < 0 else 1
        w[:3, :3] *= sign
        bits = R.S('<I', b, tree + n['at'] + 0x1c)[0]
        air = bits & 4 != 0
        prim, more = [], {}
        for clear, layer, k, q in R.by_picture(parts):
            p = primitive(buf, q, sign, material(texture(n['mesh'], k), clear, R.marks(b, n['mesh'], clear, q[0]['blend'], layer, q[0]['front'], air, q[0].get('own', False))))
            if p:
                extra = layers.of_surface(q, sign, triangles, lambda x: (texture(n['mesh'], x['second'][1:3]) or 'plain') + R.marks(b, n['mesh'], x['second'][3], x['second'][0], True, x['front'], air, x.get('own', False)), held=bits & 0x200 != 0)
                if extra:
                    more[len(prim)] = extra
                prim.append(p)
                if any(x['deep'] for x in q):
                    depths.setdefault(name, []).append(G['materials'][p['material']]['name'])
        if more:
            again[name] = more
        if prim:
            prims += 1
            G['nodes'].append(dict(name=name, mesh=len(G['meshes']), matrix=w.T.reshape(-1).tolist()))
            G['meshes'].append(dict(name=name, primitives=prim))
    if not prims:
        return '%x' % room, None, 'no meshes in its scene'
    G['scenes'] = [dict(nodes=list(range(len(G['nodes']))))]
    G['buffers'] = [dict(uri='room.bin', byteLength=len(buf.data))]
    G['bufferViews'], G['accessors'] = buf.views, buf.acc
    for k in ('images', 'textures'):
        if not G[k]:
            del G[k]
    tri, flags, kind = R.floor(fl)
    cam = {n['name']: (np.array([*n['pos'], 1]) @ FLIP.T)[:3].tolist() for n in ns if n['kind'] in (3, 6)}
    mark = '%x_%08x' % (tree, zlib.crc32(b[tree:tree + 16 + R.S('<I', b, tree + 4)[0]])) if tree is not None else ''
    made = {n['name'] for n in G['nodes']}
    live = {i: dict(name=called[i], at=w[:3].reshape(-1).round(5).tolist()) for i, (w, _) in enumerate(R.world(ns)) if called.get(i) in made}      # for the bridge
    for i in live:
        if abs(np.linalg.det(np.array(live[i]['at']).reshape(3, 4)[:, :3])) < 1e-9:              # squeezed to nothing at first: the mesh's own place cannot be worked out from the two matrices
            live[i]['own'] = R.matrix(ns[i]['rot2'], ns[i]['pos2'], ns[i]['scale2'])[:3].reshape(-1).round(5).tolist()
    hidden = [called[i] for i in live if R.S('<I', b, tree + ns[i]['at'] + 0x1c)[0] & 0x8001 == 1]        # the game does not show these at first: doors and their frames
    info = dict(mark=mark, live=live, hidden=hidden, room='%x' % room, objects=len(G['nodes']), triangles=sum(buf.acc[p['indices']]['count'] // 3 for x in G['meshes'] for p in x['primitives']),
                textures=used, skipped=skipped, doors=doors(folder[0], fl), cameras=cam, pivot=pivot, on=on,
                floor=(tri.reshape(-1, 3) * [.01, -.01, -.01]).round(4).tolist(), floor_flags=flags, floor_kind=kind)
    os.makedirs(here, exist_ok=True)
    write(here + '/room.bin', buf.data)
    write(here + '/room.gltf', G)
    write(here + '/room.json', info)
    if again:
        write(here + '/layers.json', again)
    if depths:
        write(here + '/depths.json', depths)
    return '%x' % room, dict(info, empty=empty), ''


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf8')         # object names are partly Japanese
    a = argparse.ArgumentParser()
    a.add_argument('rooms', nargs='+')
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--out', default=HERE + '/data')
    a.add_argument('--fog', action='store_true', help='fog on what is not lit too (lava, lamps, windows, walls of caves), as in the original; without it such surfaces stay clear')
    a = a.parse_args()
    if a.fog:
        R.fog_on_unlit(True)
    if not os.path.isdir(a.disc + '/kods'):
        sys.exit('No extracted disc: give --disc FOLDER (the one with "kods" in it) or set RADIATA_DISC')
    rooms = sorted(FILES) if a.rooms == ['all'] else [int(r, 16) for r in a.rooms]
    if a.rooms == ['all']:
        # First room requests in the trial and the first outing (scripts 500 and 501).
        early = [0x180, 0x87, 0xa5, 0xa3, 0x182, 0xb6, 0xa0, 0x1f5, 0x1f4, 0x31, 0x14, 0x15]
        rooms.sort(key=lambda r: early.index(r) if r in early else len(early))
    bad = 0
    with ProcessPoolExecutor(told.WORKERS) as ex:
        for r, i, why in told.spread(ex, export, [(r, a.disc, a.out) for r in rooms]):
            bad += i is None
            print(r, why or '%d objects, %d triangles, %d textures, %d doors%s' % (i['objects'], i['triangles'], len(i['textures']), len(i['doors']), (', left out: %s' % i['skipped'] if i['skipped'] else '') + (', without a corner on the disc: %s' % ', '.join(i['empty']) if i['empty'] else '')))
    marks = {}                                        # which room a scenery belongs to: the title and some scenes draw another room than the one they name
    for f in sorted(glob.glob(a.out + '/rooms/*/room.json')):
        marks[os.path.basename(os.path.dirname(f))] = json.load(open(f, encoding='utf8')).get('mark', '')
    json.dump(marks, open(a.out + '/rooms.json', 'w'), indent=0)
    told.tell()
    sys.exit(bad == len(rooms))
