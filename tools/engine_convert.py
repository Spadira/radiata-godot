"""engine_convert.py MOD.glb ...    (mods/my-mod/persons/1083_1.glb or .../rooms/a3.glb)
engine_convert.py stale FOLDER    every model of the mods in FOLDER that is newer than what the game has of it; PLAY.bat does this
Turns changed models of a mod into what the real game's picture can show: mods/my-mod/engine/persons_1083_1.rmp. The running game takes it over within a second.
Needs data/ (export_room.py, export_person.py), RADIATA_DISC and, for figures, RADIATA_ISO.
Says in plain words what it had to leave out. As a module: convert(path) -> ([(original batch, [new ones])], [what is left out])."""
import glob, io, json, os, struct, sys, zlib
import numpy as np
from PIL import Image
import engine_model as E
import roomfile as R
from export_room import triangles

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = struct.unpack_from
STIFF, SKIN = (42, 13), (18, 5)                    # corners and strips in one batch: what the disc's own batches keep to
KIND = {5120: 'i1', 5121: 'u1', 5122: 'i2', 5123: 'u2', 5125: 'u4', 5126: 'f4'}
WIDE = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


# a .gltf or .glb file, as far as it is needed here
class Gltf:
    # reads the file and notes for every node what it hangs on
    def __init__(self, path):
        b = open(path, 'rb').read()
        if b[:4] == b'glTF':
            n, = S('<I', b, 12)
            self.j, self.data = json.loads(b[20:20 + n]), [b[28 + n:]]
        else:
            self.j = json.loads(b)
            self.data = [open(os.path.join(os.path.dirname(path), x['uri']), 'rb').read() for x in self.j['buffers']]
        self.up = {c: i for i, n in enumerate(self.j['nodes']) for c in n.get('children', [])}

    # accessor i as rows of numbers; whole numbers that stand for 0 to 1 are turned into that
    def read(self, i):
        a = self.j['accessors'][i]
        if 'sparse' in a:                           # only the changed rows are written down, the others are the base or zero
            x = self.read_base(dict(a, normalized=False)).copy(); s = a['sparse']; part = lambda d, t: self.read_base(dict(d, count=s['count'], componentType=d.get('componentType', a['componentType']), type=t))
            x[part(s['indices'], 'SCALAR')[:, 0]] = part(s['values'], a['type'])
            return x.astype(float) / np.iinfo(x.dtype).max if a.get('normalized') else x
        return self.read_base(a)

    # the numbers of one accessor of the file as rows of floats; normalised whole numbers come back as 0 to 1
    def read_base(self, a):
        if 'bufferView' not in a:                   # nothing written down = all zero: an expression that leaves this mesh alone
            return np.zeros((a['count'], WIDE[a['type']]), np.dtype('<' + KIND[a['componentType']]))
        v = self.j['bufferViews'][a['bufferView']]
        t, w = np.dtype('<' + KIND[a['componentType']]), WIDE[a['type']]
        at, step = v.get('byteOffset', 0) + a.get('byteOffset', 0), v.get('byteStride') or t.itemsize * w
        raw = np.frombuffer(self.data[v['buffer']], 'u1')
        x = np.lib.stride_tricks.as_strided(raw[at:], (a['count'], t.itemsize * w), (step, 1)).copy().view(t).reshape(-1, w)
        return x.astype(float) / np.iinfo(t).max if a.get('normalized') else x

    # matrix of node i in the room, 4 x 4
    def world(self, i):
        m = np.eye(4)
        while i is not None:
            n = self.j['nodes'][i]
            if 'matrix' in n:
                k = np.array(n['matrix'], float).reshape(4, 4).T
            else:
                k = np.eye(4)
                x, y, z, w = n.get('rotation', (0, 0, 0, 1))
                k[:3, :3] = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                                      [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]) * n.get('scale', (1, 1, 1))
                k[:3, 3] = n.get('translation', (0, 0, 0))
            m, i = k @ m, self.up.get(i)
        return m

    def binds(self, node):
        """for each bone of the mesh the matrix that brings the mesh to it. The pose has no part in it: Blender writes the bones down at rest, the disc has them with the
        cloth swung out, and a change measured from pose to pose would pull the cloth back by the difference"""
        s = self.j['skins'][node['skin']]
        return self.read(s['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1).astype(float)

    def skin(self, node):
        """names of the bones, and for each: rest pose x the matrix that brings the mesh to the bone"""
        s = self.j['skins'][node['skin']]
        bind = self.read(s['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
        return [self.j['nodes'][j]['name'] for j in s['joints']], np.stack([self.world(j) @ b for j, b in zip(s['joints'], bind)])


def strips(tri):
    """triangles (corner numbers) -> strips whose first triangle keeps its direction"""
    left, edges = {i: tuple(t) for i, t in enumerate(tri.tolist())}, {}
    for i, t in left.items():
        for k in range(3):
            edges.setdefault((t[k], t[(k + 1) % 3]), []).append(i)

    def take(a, b, gone):
        """a triangle not yet used in which b follows a"""
        for i in edges.get((a, b), ()):
            if i in left and i not in gone:
                t = left[i]
                return i, t[(t.index(a) + 2) % 3]
        return None

    out = []
    while left:
        first = next(iter(left))
        best = None
        for k in range(3):
            t = left[first]
            s, gone = [t[k], t[(k + 1) % 3], t[(k + 2) % 3]], [first]
            while len(s) < 16:
                a, b = (s[-1], s[-2]) if len(s) % 2 else (s[-2], s[-1])      # every second triangle runs the other way round
                n = take(a, b, gone)
                if not n:
                    break
                gone.append(n[0])
                s.append(n[1])
            if not best or len(gone) > len(best[1]):
                best = s, gone
        out.append(best[0])
        for i in best[1]:
            del left[i]
    return out


def bundles(all_, corners, most):
    """strips put together to batches"""
    todo = []
    for s in sorted(all_, key=len, reverse=True):
        while len(s) > corners:                            # an even number of corners off keeps the direction
            todo.append(s[:corners])
            s = s[corners - 2:]
        todo.append(s)
    out = []
    for s in todo:
        for o in out[-12:]:
            if o[0] + len(s) <= corners and len(o[1]) < most:
                o[0] += len(s)
                o[1].append(s)
                break
        else:
            out.append([len(s), [s]])
    return [x[1] for x in out]


def column(old, values, whole):
    """numbers in the form the original batch has them: decimals or whole ones, three or four a corner; the fourth stays what it was"""
    cmd, had = old[:2]
    if len(old) > 2:                                       # one for all corners in the original
        return 0x68, values.astype('<f4').view('u1').reshape(len(values), -1)
    t = '<f4' if cmd in (0x68, 0x6c) else '<i2'
    v = values.astype('<f4') if t == '<f4' else np.clip(np.round(values * whole), -32768, 32767).astype('<i2')
    if cmd in (0x6c, 0x6d):
        v = np.concatenate([v, np.tile(had[:1].copy().view(t).reshape(1, 4)[:, 3:], (len(v), 1))], 1)
    return cmd, np.ascontiguousarray(v).view('u1').reshape(len(v), -1)


def batch(old, new, rows, sizes, head):
    """one batch: old = the original one, apart(); new = columns of the whole mesh; rows = its corners"""
    d = dict(head=old['head'], loose=(0, 0, 0, 0), tail=list(old['tail']), strips=sizes, after=[])
    d['place'] = column(old['place'], new['place'][rows], 16)
    d['normal'] = column(old['normal'], new['normal'][rows], 4096)
    if len(old['normal']) > 2 and old['normal'][2][3] != 0x3f800000:
        d['normal'] = (0x69, np.clip(np.round(new['normal'][rows] * 4096), -4096, 4096).astype('<i2').view('u1').reshape(len(rows), -1))
    if old.get('uv') is not None:
        d['uv'] = 0x75, np.clip(np.round(new['uv'][rows] * 4096), -32768, 32767).astype('<i2').view('u1').reshape(len(rows), -1)
    d['colour'] = 0x6e, new['colour'][rows]
    for cmd, at, data in old['after']:
        if 'bones' in new and len(data) == 16 * len(old['place'][1]):
            w = np.zeros((len(rows), 4), '<u4')
            i, f = new['bones'][rows], new['share'][rows].astype('<f4')
            two = f[:, 1] > 0
            w[:, 0], w[:, 1] = 0x290 + 4 * i[:, 0], f[:, 0].view('<u4')
            w[two, 2], w[two, 3] = 0x290 + 4 * i[two, 1], f[two, 1].view('<u4')
            data = w.tobytes()
        d['after'].append((cmd, at, data))
    b = E.together(d, head=head)
    if 'follow' not in new:
        return b
    b, (cmd, data) = E.Moving(b), d['place']
    at, t, f = b.find(data.tobytes()), '<f4' if cmd in (0x68, 0x6c) else '<i2', new['follow'][rows]
    where, rest = new.corners
    own = data.copy().view(t).reshape(len(rows), -1)[:, :3].astype(float)
    base = own - np.einsum('ij,ijk->ik', f[:, 3:], rest[f[:, :3].astype(int)])
    b.moves = np.dtype(t).itemsize, [(at + i * data.shape[1], where[f[i, :3].astype(int)], f[i, 3:], base[i]) for i in range(len(rows))]
    return b


# the columns of a mesh: name -> rows
class Columns(dict):
    corners = None                                         # of the original face: where each stands in the file, and its numbers there


def follow(c, was, old_node, new, p, filed, raw, at, o):
    """for every corner of a changed face three corners of the original that it follows, and how much"""
    where, rest, size = [], [], None
    for x, d in enumerate(filed):
        cmd, data = d['place'][:2]
        begin, t = raw[o][x].find(data.tobytes()), '<f4' if cmd in (0x68, 0x6c) else '<i2'
        where.append(at[o, x] + begin + np.arange(len(data)) * data.shape[1])
        rest.append(np.ascontiguousarray(data).view(t).reshape(len(data), -1)[:, :3].astype(float) * (1 if t == '<f4' else 1 / 16))
        size = 1 if t == '<f4' else 16
    where, rest = np.concatenate(where), np.concatenate(rest)
    # what a corner is known by: its place in the original head, and how it moves in every face (lips lie on each other when the mouth is shut)
    prim = was.j['meshes'][old_node['mesh']]['primitives']
    look = lambda g, q: np.concatenate([g.read(q['attributes']['POSITION'])] + [g.read(y['POSITION']) * 3 for y in q.get('targets', [])], 1).astype(float)
    theirs = np.concatenate([look(was, q) for q in prim])
    mine = look(new, p)
    if mine.shape[1] != theirs.shape[1]:                   # the shapes are gone: the place alone has to do
        mine, theirs = mine[:, :3], theirs[:, :3]
    place = np.concatenate([was.read(q['attributes']['POSITION']) for q in prim]).astype(float)
    moved = place * [100, -100, -100]
    to = np.empty(len(place), int)
    for i in range(0, len(place), 512):
        to[i:i + 512] = ((moved[i:i + 512, None] - rest[None]) ** 2).sum(2).argmin(1)
    if np.abs(rest[to] - moved).max() > .1:
        return None
    out = np.zeros((len(mine), 6))
    for i in range(0, len(mine), 256):
        d = ((mine[i:i + 256, None] - theirs[None]) ** 2).sum(2)
        near = np.argsort(d, 1)[:, :3]
        s = 1 / (np.take_along_axis(d, near, 1) + 1e-10)
        out[i:i + 256] = np.c_[to[near], s / s.sum(1, keepdims=True)]
    c = Columns(c, follow=out)
    c.corners = where, rest * size
    return c


def nothing(old):
    """a batch nobody sees: one triangle without area"""
    d = dict(old, strips=[3], after=[(c, a, x[:16] * 3 if len(x) > 16 else x) for c, a, x in old['after']])
    for k in ('place', 'normal', 'uv', 'colour'):
        if d.get(k) is not None:
            d[k] = (d[k][0], np.repeat(d[k][1][:1], 3, 0), *d[k][2:])
    return E.together(d)


def between(old, new):
    """the matrix that brings a corner from its new object into the space of the old mesh"""
    if np.allclose(old, new, atol=1e-5):
        return np.eye(4)
    return np.linalg.inv(old) @ new if abs(np.linalg.det(old[:3, :3])) > 1e-9 else None


def surface(new, p, k, flip, more=None, tint=None):
    """columns and triangles of one primitive in the space of an original mesh; k: matrix, or one for every corner; tint: (colour 0..255, place in the picture) for a plain material"""
    a = p['attributes']
    v, nor = new.read(a['POSITION']).astype(float), new.read(a['NORMAL']).astype(float) if 'NORMAL' in a else None
    t = (new.read(p['indices']).reshape(-1, 3) if 'indices' in p else np.arange(len(v)).reshape(-1, 3)).astype(int)
    if nor is None:
        nor = np.zeros_like(v)
        np.add.at(nor, t.reshape(-1), np.repeat(np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]), 3, 0))
    k = np.tile(k, (len(v), 1, 1)) if k.ndim == 2 else k
    c = dict(more or {})
    nor = np.einsum('nij,nj->ni', np.linalg.inv(k[:, :3, :3]).transpose(0, 2, 1), nor)
    if len(k) and np.linalg.det(k[0, :3, :3]) < 0:
        t = t[:, ::-1]
    # a mirrored object runs the other way round on the disc too, and the exported file has that already: nothing to turn
    c['place'] = (np.einsum('nij,nj->ni', k[:, :3, :3], v) + k[:, :3, 3]) * flip * 100
    c['normal'] = nor * flip / np.maximum(np.linalg.norm(nor, axis=1, keepdims=True), 1e-9)
    c['uv'] = new.read(a['TEXCOORD_0']).astype(float) if 'TEXCOORD_0' in a else np.zeros((len(v), 2))
    q = new.read(a['COLOR_0']).astype(float) if 'COLOR_0' in a else np.full((len(v), 4), 128 / 255)
    q = np.concatenate([q, np.ones((len(v), 1))], 1) if q.shape[1] == 3 else q
    if tint:
        colours, dot, at = tint
        q = q.copy()
        q[:, :3] *= colours / np.maximum(dot, 1)
        c['uv'] = np.tile(at, (len(v), 1))
    if len(v) and np.abs(c['uv']).max() > 8:
        c['uv'] -= np.round(c['uv'].mean(0))
    c['colour'] = np.clip(np.round(q * [255, 255, 255, 128]), 0, 255).astype('u1')
    return c, t


def pieces(old, c, t, limits, first, own=None):
    """batches of one surface; own: number of a picture of the mod's own"""
    if own is not None:
        h = bytearray(old['head'])
        for r in range(16, len(h), 16):                    # it stands in the registers that name the picture, where the console's chip does not look
            if S('<I', h, r + 8)[0] == 6:
                struct.pack_into('<2I', h, r + 8, 0x524D5006, own)
        old = dict(old, head=bytes(h))
    _, one, same = np.unique(np.concatenate([c[k].astype('f4') for k in c], 1), axis=0, return_index=True, return_inverse=True)
    t = same.reshape(-1)[t]
    t = t[(t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])]
    return [batch(old, c, one[np.concatenate(x)], [len(s) for s in x], first and i == 0) for i, x in enumerate(bundles(strips(t), *limits))]


def again(old):
    """back to the game's picture. Two, because the vector unit works in two halves and each has to be told"""
    return [nothing(old), nothing(dict(old, head=None))]


def light_dot(g, material, folder):
    """the lightest even spot of a picture of the game: (how light, its colour, where). A plain colour is drawn with it."""
    t = g.j['materials'][material].get('pbrMetallicRoughness', {}).get('baseColorTexture')
    if not t:
        return 255., np.full(3, 255.), (.5, .5)
    p = np.asarray(Image.open(os.path.join(folder, g.j['images'][g.j['textures'][t['index']]['source']]['uri'])).convert('RGBA')).astype(float)
    if min(p.shape[:2]) < 6:
        return 0., np.ones(3), (.5, .5)
    low = np.where(p[..., 3] < 250, 0, p[..., :3].min(2))
    around = np.lib.stride_tricks.sliding_window_view(low, (5, 5)).min((2, 3))
    y, x = np.unravel_index(around.argmax(), around.shape)
    return around[y, x], p[y:y + 5, x:x + 5, :3].mean((0, 1)), ((x + 2.5) / p.shape[1], (y + 2.5) / p.shape[0])


def paint(g, material):
    """(colour 0..255 of a material that is not the game's, its picture or None)"""
    m = g.j['materials'][material].get('pbrMetallicRoughness', {}) if material is not None else {}
    f = np.array(m.get('baseColorFactor', (1, 1, 1, 1))[:3], float)
    f = np.where(f <= .0031308, f * 12.92, 1.055 * np.maximum(f, 1e-9) ** (1 / 2.4) - .055) * 255
    if 'baseColorTexture' not in m:
        return f, None
    v = g.j['images'][g.j['textures'][m['baseColorTexture']['index']]['source']]
    if 'bufferView' not in v:
        return f, None
    v = g.j['bufferViews'][v['bufferView']]
    at = v.get('byteOffset', 0)
    p = np.asarray(Image.open(io.BytesIO(g.data[v['buffer']][at:at + v['byteLength']])).convert('RGBA')).copy()
    p[..., :3] = (p[..., :3] * (f / 255)).round()
    if g.j['materials'][material].get('alphaMode', 'OPAQUE') == 'OPAQUE':
        p[..., 3] = 255
    return f, p


def keep(p, stem, kept):
    """writes a picture for the engine; -> its number"""
    n = zlib.crc32(p.tobytes() + repr(p.shape).encode()) or 1
    path = '%s-%08x.png' % (stem, n)
    if path not in kept:
        kept.append(path)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if not os.path.exists(path):
            Image.fromarray(p).save(path + '.new', 'PNG')
            os.replace(path + '.new', path)
    return n


# one model of a mod: compares it with the original and writes what is changed; the head of this file tells how
def convert(path):
    kind, file = path.replace('\\', '/').split('/')[-2:]
    name = file.rsplit('.', 1)[0]
    b = E.graphics('%s/%s' % (kind, name), os.environ.get('RADIATA_DISC', ''), os.environ.get('RADIATA_ISO', ''))
    here = '%s/data/%s/%s/%s' % (HERE, kind, name, kind[:-1])
    info, was, new = json.load(open(here + '.json', encoding='utf8')), Gltf(here + '.gltf'), Gltf(path)
    ns = next(R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS')
    numbers = {v['name']: int(k) for k, v in info['live'].items()} if kind == 'rooms' else {n: i for i, n in enumerate(info['nodes'])}
    mod, kept = os.path.dirname(os.path.dirname(os.path.abspath(path))).replace('\\', '/'), []
    stem = '%s/engine/%s_%s' % (mod, kind, name)
    raw, at = {}, {}
    for o, _, q, size in E.places(b):
        at[o, len(raw.setdefault(o, []))] = q
        raw[o].append(b[q:q + size])
    says = new.j['scenes'][0].get('extras', {})
    only, out, left, added, done = says.get('radiata_only'), {}, [], [], {}

    def groups(o, node, old_node):
        """[(name of the material, the batches it is drawn with)] of an original mesh"""
        parts = R.mesh(b, o)
        filed = R.movers(b, ns, node, o, parts)
        where = {id(x['pos']): i for i, x in enumerate(filed)}
        called = iter(was.j['materials'][p['material']]['name'] for p in was.j['meshes'][old_node['mesh']]['primitives'])
        return [(next(called), [where[id(x['pos'])] for x in q]) for _, _, _, q in R.by_picture(parts) if sum(len(triangles(x)) for x in q)]

    # signs between the axes of the game and those of the file, for this object
    def turned(number):
        return np.array([1, -1, -1]) * (-1 if kind == 'rooms' and mirrored(ns, number) else 1)

    old_nodes = {n['name']: i for i, n in enumerate(was.j['nodes']) if 'mesh' in n}
    for i, n in enumerate(new.j['nodes']):
        if 'mesh' not in n or only is not None and n['name'] not in only:
            continue
        plain = n['name'][:-5] if n['name'].endswith(' mesh') else n['name']
        if n['name'] not in old_nodes or plain not in numbers:
            added.append(i)
            continue
        w = old_nodes[n['name']]
        old_node, number = was.j['nodes'][w], numbers[plain]
        o = ns[number]['mesh']
        if o in done:
            left.append("'%s' and '%s' are one mesh on the disc; the game shows the change of the first in both places" % (done[o], n['name']))
            continue
        done[o] = n['name']
        old = [E.apart(x) for x in raw[o]]
        there = groups(o, number, old_node)
        skinned = 'skin' in old_node
        if skinned:
            if any(not any(len(x) == 16 * len(q['place'][1]) for _, _, x in q['after']) for q in old):
                left.append("'%s' is bent by the processor, not by the vector unit; not possible yet" % n['name'])
                continue
            if 'skin' not in n:
                left.append("'%s' has lost its bones" % n['name'])
                continue
            names, old_names, rest, old_rest = new.skin(n)[0], was.skin(old_node)[0], new.binds(n), was.binds(old_node)
        face = False
        if was.j['meshes'][old_node['mesh']]['primitives'][0].get('targets'):
            face = True
        fresh, k = {}, 0
        for p in new.j['meshes'][n['mesh']]['primitives']:
            m = new.j['materials'][p['material']]['name'] if 'material' in p else ''
            g, own = next((k for k, (x, _) in enumerate(there) if x == m), None), None
            if g is None:                                      # not the game's: it takes the place of one that is gone
                names_now = {new.j['materials'][q['material']]['name'] for q in new.j['meshes'][n['mesh']]['primitives'] if 'material' in q}
                mine = next((k for k, (x, _) in enumerate(there) if m == 'new-' + x and x not in names_now), None)      # the game's with a repainted picture: its own place
                g = next((k for k, (x, _) in enumerate(there) if x not in names_now), 0) if mine is None else mine
                g = g if old[there[g][1][0]]['head'] else next((k for k, (_, x) in enumerate(there) if old[x[0]]['head']), g)
                if old[there[g][1][0]]['head']:
                    colour, picture = paint(new, p.get('material'))
                    own = keep(np.full((8, 8, 4), [*colour.round(), 255]).astype('u1') if picture is None else picture, stem, kept)
                else:
                    left.append("'%s': the picture of material '%s' shows in Godot only, the game takes the one of the original" % (n['name'], m))
            a, c = p['attributes'], {}
            if skinned:
                j, s = new.read(a['JOINTS_0']).astype(int), new.read(a['WEIGHTS_0']).astype(float)
                order = np.argsort(-s, 1)[:, :2]
                j, s = np.take_along_axis(j, order, 1), np.take_along_axis(s, order, 1)
                s /= np.maximum(s.sum(1, keepdims=True), 1e-9)
                to = np.array([old_names.index(x) if x in old_names else -1 for x in names])
                strange = to[j[:, 0]] < 0
                if strange.any():
                    left.append("'%s': %d corners hang on bones the original mesh does not know" % (n['name'], strange.sum()))
                c['bones'], c['share'] = np.maximum(to[j], 0), s
                k = np.einsum('nij,njk->nik', np.linalg.inv(old_rest)[c['bones'][:, 0]], rest[j[:, 0]])
            else:
                k = between(was.world(w), new.world(i))
                if k is None:
                    left.append("'%s' is squeezed to nothing at rest, so its new place cannot be worked out" % n['name'])
                    break
            c, t = surface(new, p, k, turned(number), c)
            if face:
                moving = follow(c, was, old_node, new, p, old, raw, at, o)
                c = c if moving is None else moving
                if moving is None:
                    left.append("'%s' moves its face; the changed one keeps still" % n['name'])
            fresh.setdefault(g, []).append((c, t, own))
        if k is None:
            continue
        for g, (m, which) in enumerate(there):
            made = []
            parts, owned = fresh.get(g, []), any(x[2] is not None for x in fresh.get(g, []))
            for c, t, own in parts:
                made += pieces(old[which[0]], c, t, SKIN if skinned else STIFF, not made or owned, own)
            if owned:
                made += again(old[which[0]])                   # what follows without a head has the game's picture again
            for k, x in enumerate(which):
                out[o, x] = (made or [nothing(old[x])]) if k == 0 else [nothing(old[x])]
    gone = {x[:-5] if x.endswith(' mesh') else x for x in says.get('radiata_hide', [])}
    if added:
        add(new, was, added, kind, os.path.dirname(here), ns, numbers, gone | set(info.get('hidden', [])), old_nodes, groups, turned, raw, out, left, lambda p: keep(p, stem, kept))
    for n in says.get('radiata_hide', []):
        plain = n[:-5] if n.endswith(' mesh') else n
        if plain in numbers:
            o = ns[numbers[plain]]['mesh']
            others = [k for k, i in numbers.items() if k != plain and i < len(ns) and ns[i]['kind'] in (1, 8) and ns[i]['mesh'] == o and k not in gone]
            if others:
                left.append("'%s' stays in the game: '%s' is the same mesh" % (n, others[0]))
                continue
            for k, x in enumerate(raw.get(o, [])):
                out[o, k] = [nothing(E.apart(x))]
    E.save(stem + '.rmp', b, [(at[k], v) for k, v in out.items()])
    for f in glob.glob(glob.escape(stem) + '-????????.png'):       # what this program made of an earlier version
        if f.replace('\\', '/') not in kept:
            os.remove(f)
    return [(raw[o][x], v) for (o, x), v in out.items()], left


def add(new, was, added, kind, folder, ns, numbers, gone, old_nodes, groups, turned, raw, out, left, keep):
    """New objects ride on a mesh of the game: their batches are sent behind its own. On a figure it is one that is bent by the bone the object hangs on, in a room a solid one around it or near it."""
    called = {n['name']: i for i, n in enumerate(was.j['nodes'])}
    hosts = []
    for name, w in old_nodes.items():
        plain = name[:-5] if name.endswith(' mesh') else name
        node = was.j['nodes'][w]
        prim = was.j['meshes'][node['mesh']]['primitives']
        if plain in gone or plain not in numbers or ns[numbers[plain]]['kind'] != 1 or prim[0].get('targets') or 'SHADOW' in plain.upper():
            continue
        o = ns[numbers[plain]]['mesh']
        if any(E.apart(x)['after'] == [] for x in raw[o]) and 'skin' in node:
            continue
        box = np.array([[was.j['accessors'][p['attributes']['POSITION']][k] for k in ('min', 'max')] for p in prim])
        m = was.world(w)
        edge = np.array([(m @ [*(box[:, a, 0].min() if not a else box[:, a, 0].max(), box[:, b, 1].min() if not b else box[:, b, 1].max(), box[:, c, 2].min() if not c else box[:, c, 2].max()), 1])[:3]
                         for a in (0, 1) for b in (0, 1) for c in (0, 1)])
        for g, (material, which) in enumerate(groups(o, numbers[plain], node)):
            if material.split('_')[0] == material.replace('_front', '') and E.apart(raw[o][which[0]]).get('uv') is not None and E.apart(raw[o][which[0]])['head']:
                index = next(p['material'] for p in prim if was.j['materials'][p['material']]['name'] == material)
                if was.j['materials'][index]['alphaMode'] == 'BLEND' or 'kage' in plain:           # painted shadows and light
                    continue
                if 'skin' not in node and abs(np.linalg.det(m[:3, :3])) < 1e-9:
                    continue
                hosts.append(dict(name=plain, w=w, node=node, o=o, number=numbers[plain], material=material, which=which, low=edge.min(0), high=edge.max(0), dot=light_dot(was, index, folder)))
    for i in added:
        n, up, hung = new.j['nodes'][i], new.up.get(i), None
        while up is not None and hung is None:                 # what it hangs on, if the original has that too
            hung = up if new.j['nodes'][up]['name'] in called else None
            up = new.up.get(up)
        world = was.world(called[new.j['nodes'][hung]['name']]) @ np.linalg.inv(new.world(hung)) @ new.world(i) if hung is not None else new.world(i)
        if 'skin' in n:
            left.append("'%s' is new and bent by bones of its own; hang it on one bone, or join it with a mesh of the figure" % n['name'])
            continue
        for p in new.j['meshes'][n['mesh']]['primitives']:
            m = new.j['materials'][p['material']] if 'material' in p else {}
            choice = []
            for h in hosts:
                bone = None
                if 'skin' in h['node']:
                    joints = was.skin(h['node'])[0]
                    at = called[new.j['nodes'][hung]['name']] if hung is not None else None
                    while at is not None and was.j['nodes'][at]['name'] not in joints:
                        at = was.up.get(at)
                    if at is None:
                        continue
                    bone = joints.index(was.j['nodes'][at]['name'])
                elif kind == 'persons' and (hung is None or was.up.get(h['w']) != called[new.j['nodes'][hung]['name']]):
                    continue
                here = world[:3, 3]
                far = np.linalg.norm(np.maximum(np.maximum(h['low'] - here, here - h['high']), 0))
                same = h['material'] == m.get('name')
                choice.append((not same, h['dot'][0] < 100, round(far, 1), bool(m.get('doubleSided')) == h['material'].endswith('_front'), -np.linalg.norm(h['high'] - h['low']), h['name'], h, bone))
            if not choice:
                left.append("'%s' is new and hangs on nothing the game draws" % n['name'])
                continue
            best = min(choice, key=lambda x: x[:6])
            h, bone, tint = best[6], best[7], None
            of, own = E.apart(raw[h['o']][h['which'][0]]), None
            if best[0]:
                colour, picture = paint(new, p.get('material'))
                if picture is None:
                    tint = colour, h['dot'][1], h['dot'][2]
                else:
                    own = keep(picture)
                if m.get('alphaMode') == 'BLEND':
                    left.append("'%s' is solid in the game, not see-through" % n['name'])
            more, flip = {}, turned(h['number'])
            if bone is None:
                k = between(was.world(h['w']), world)
            else:
                k, count = np.linalg.inv(was.skin(h['node'])[1][bone]) @ world, new.j['accessors'][p['attributes']['POSITION']]['count']
                more = dict(bones=np.full((count, 2), bone), share=np.tile([1., 0.], (count, 1)))
            c, t = surface(new, p, k, flip, more, tint)
            key = h['o'], h['which'][0]
            out[key] = out.get(key, [raw[key[0]][key[1]]]) + pieces(of, c, t, STIFF if bone is None else SKIN, own is not None, own) + (again(of) if own is not None else [])
            if os.environ.get('ENGINE_CONVERT_TELL'):
                print("  '%s' is drawn with '%s', light %d" % (n['name'], h['name'], h['dot'][0]))


# does the matrix of this object turn right into left?
def mirrored(ns, i):
    from export_room import BACK, FLIP
    return np.linalg.det((FLIP @ R.world(ns)[i][1] @ BACK)[:3, :3]) < 0


# the models whose .rmp is missing or older than they or this program
def stale(folder):
    out = []
    mine = max(os.path.getmtime('%s/tools/%s.py' % (HERE, x)) for x in ('engine_convert', 'engine_model'))      # made by an older version of this program: again
    for mod in sorted(os.scandir(folder), key=lambda x: x.name) if os.path.isdir(folder) else []:
        for kind in ('persons', 'rooms') if mod.is_dir() and not mod.name.startswith('off-') else ():
            made = '%s/engine/%s_' % (mod.path, kind)
            here = {f[:-4]: '%s/%s/%s' % (mod.path, kind, f) for f in (os.listdir('%s/%s' % (mod.path, kind)) if os.path.isdir('%s/%s' % (mod.path, kind)) else []) if f.endswith('.glb')}
            for name, f in here.items():
                if not os.path.exists(made + name + '.rmp') or os.path.getmtime(made + name + '.rmp') < max(os.path.getmtime(f), mine):
                    out.append(f)
            for f in os.listdir(mod.path + '/engine') if os.path.isdir(mod.path + '/engine') else []:
                if f.startswith(kind + '_') and f.endswith('.rmp') and f[len(kind) + 1:-4] not in here:
                    print('%s/engine/%s: its model is not in the mod; it still shows in the game until the file is taken away' % (mod.path, f))
    return out


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf8')
    todo = sys.argv[1:] or sys.exit(__doc__)
    bad = 0
    for p in stale(todo[1]) if todo[0] == 'stale' else todo:
        try:
            out, left = convert(p)
        except (OSError, KeyError, ValueError, IndexError, StopIteration, struct.error) as e:
            print('%s: not converted, %r' % (p, e))
            bad = 1
            continue
        print('%s: %d batches of the game become %d' % (p, len(out), sum(len(v) for _, v in out)))
        for x in dict.fromkeys(left):
            print('  ' + x)
    sys.exit(bad)
