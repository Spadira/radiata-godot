"""export_person.py [--disc FOLDER] [--iso FILE] [--out FOLDER] [--fog: as export_room.py has it] FILE ... | all | others
Turns figures (people, creatures, things they hold; disc files 1083 and up) into files Godot and Blender open:
  OUT/persons/1083/person.gltf + person.bin   skeleton under the disc's own bone names, skinned meshes, pictures
  OUT/persons/1083/person.json                what is in it, and what was left out
  OUT/persons/1083/sides.json, layers.json, depths.json    only where needed: surfaces that change sides while fading; those that are see-through and yet hide what is drawn behind them later; fur, shine and second pictures (layers.py)
"others": things outside those files (objects of scenes, of the title, of menus), named FILE_BLOCK; the rooms must have been turned before.
1083 is Jack, 1084 Ganz; 1083_1, 1083_2 ... are further outfits of the same person. Standing pose = the one stored in the file. Units and pictures as in export_room.py."""
import argparse, collections, glob, hashlib, json, os, struct, sys, zlib
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image
import disc
import layers
import roomfile as R
from export_room import BACK, FLIP, HERE, Buffer, primitive, triangles, write
import told

FIRST, LAST = 1083, 2293


def trs(n):
    """an entry's placement for glTF: the file keeps the inverse rotation, and height grows downwards"""
    q = np.array(n['rot']) * [-1, 1, 1, 1]
    size = np.linalg.norm(q)
    q = q / size if size > 1e-6 else np.array([0, 0, 0, 1.])
    if not np.isfinite([*q, *n['pos'], *n['scale']]).all():
        return {}
    return dict(translation=(np.array(n['pos']) * [.01, -.01, -.01]).tolist(), rotation=q.tolist(), scale=list(n['scale']))


def box(n):
    """a bone's box, moved and turned against the bone. A skin hangs on the box, not on the bone (+90 of the running game); None = no difference"""
    m = R.matrix(n['rot2'], n['pos2'], n['scale2'])
    return None if n['kind'] in (1, 8) or not np.isfinite(m).all() or abs(np.linalg.det(m)) < 1e-9 or np.allclose(m, np.eye(4), atol=1e-4) else FLIP @ m @ BACK


def export(job):
    """all outfits of one file: [(name, info or None, why not)]"""
    number, place, iso, out = job
    try:
        files = disc.outfits(iso, place)
    except (struct.error, IndexError) as e:
        return [(str(number), None, 'packed data damaged: %s' % e)]
    return [convert(str(number) + ('_%d' % i if i else ''), b, out) for i, b in enumerate(files)]


def trees(job):
    """[(block, checksum of a scene tree in it)] of one file"""
    number, place, iso = job
    out = []
    for k, b in disc.blocks(iso, place):
        p = b.find(b'FSS\0')
        while p >= 0:
            size = struct.unpack_from('<I', b, p + 4)[0] + 16 if p + 8 <= len(b) else 0
            if 16 < size < 0x100000 and p + size <= len(b):
                out.append((k, '%08x' % zlib.crc32(b[p:p + size])))
            p = b.find(b'FSS\0', p + 4)
    return number, out


# the wanted figures out of one file
def export_blocks(job):
    number, place, wanted, iso, out = job
    done = []
    for k, b in disc.blocks(iso, place):
        if k in wanted:
            try:
                done.append(convert('%d_%d' % (number, k), b, out))
            except (struct.error, IndexError, KeyError, ValueError) as e:
                done.append(('%d_%d' % (number, k), None, repr(e)))
    return done


def convert(number, b, out, bare=False):
    """b: a figure's graphics, from the disc or out of the running game; bare: one without meshes is written, too, as a tree of nodes on which particles can hang"""
    kinds = {o: t for o, t, _ in R.chunks(b)}
    ns = next((R.nodes(b, o) for o, t in kinds.items() if t == 'FSS'), [])
    if not ns:
        return number, None, 'no scene tree'
    os.makedirs(out + '/textures', exist_ok=True)
    buf, G = Buffer(), dict(asset=dict(version='2.0', generator='radiata-godot'), scene=0, scenes=[dict(nodes=[0])],
                            nodes=[], meshes=[], materials=[], textures=[], images=[], skins=[])
    seen, taken, skipped, used, mats = {}, collections.Counter(), [], {}, {}

    tree = next((o for o, t in kinds.items() if t == 'FSS'), None)
    # key of the picture and the ending of the material's name (R.marks); saves the picture once
    def named(o, which, clear, blend, layer, front, air, own, over):
        f = R.picture_offset(b, o, which[0])
        at = f, which[1]
        if f is not None and at not in seen:
            p = R.picture(b, *at)
            seen[at] = p is not None and hashlib.sha1(p.tobytes() + str(p.shape).encode()).hexdigest()[:12]
            if seen[at]:
                used[seen[at]] = [p.shape[1], p.shape[0]]
                path = '%s/textures/%s.png' % (out, seen[at])
                if not os.path.exists(path):
                    tmp = '%s.%d' % (path, os.getpid())
                    Image.fromarray(p).save(tmp, 'PNG')
                    try:
                        os.replace(tmp, path)
                    except PermissionError:                 # another figure is saving the same picture right now
                        os.remove(tmp)
        key = seen.get(at) or None
        how = R.marks(b, o, clear, blend, layer, front, air, False) + ('_over' if over else '') + ('_own' if own else '')
        return key, how

    # number of the material for this picture and way of drawing
    def material(o, which, clear, *more):
        key, how = named(o, which, clear, *more)
        if (key, how) not in mats:
            m = dict(name='%s%s' % (key or 'plain', how), doubleSided='_front' not in how, pbrMetallicRoughness=dict(metallicFactor=0, roughnessFactor=1), alphaMode='BLEND' if clear else 'MASK')
            if key:
                G['images'].append(dict(uri='../../textures/%s.png' % key))
                G['textures'].append(dict(source=len(G['images']) - 1))
                m['pbrMetallicRoughness']['baseColorTexture'] = dict(index=len(G['textures']) - 1)
            mats[key, how] = len(G['materials'])
            G['materials'].append(m)
        return mats[key, how]

    for i, n in enumerate(ns):
        name = R.name(n['name'])
        taken[name] += 1
        g = dict(name=name if taken[name] == 1 else '%s_%d' % (name, taken[name]))
        G['nodes'].append(g if i == 0 else {**g, **trs(n)})
        if i and 0 <= n['parent'] < i:
            G['nodes'][n['parent']].setdefault('children', []).append(i)
        elif i:
            skipped.append('%s: hangs on nothing' % name)
    again = {}                                  # mesh -> surface -> what is drawn over it again (layers.py)
    sides = {}                                  # node of a mesh -> its materials that are drawn from their front only while the mesh is partly there (Room.front_mixed)
    depths = {}                                 # node of a mesh -> its see-through materials that write their depth (Room.writes_depth)
    faces = {}                                  # node of a changed face -> [node of the mesh, which of its shapes]
    skins = {n['parent']: n['mesh'] for n in ns if n['kind'] == 64}
    boxes = {j: box(n) for j, n in enumerate(ns)}
    boxes = {j: m for j, m in boxes.items() if m is not None}
    whole = R.world(ns)
    held = set()                                # bones with a box that a skin hangs on
    for i, n in enumerate(ns):
        if n['kind'] not in (1, 8) or kinds.get(n['mesh']) != 'FPS':
            continue
        name = G['nodes'][i]['name']
        try:
            parts, bones = R.mesh(b, n['mesh']), None
            filed = R.movers(b, ns, i, n['mesh'], parts)
            mine = [j for j, f in enumerate(ns) if f['kind'] == 65 and f['parent'] == i]
            moves = [R.face(b, ns[j]['mesh'], filed) for j in mine]
            for k, x in enumerate(filed):
                x['faces'] = [m[k] for _, m in moves]
            if i in skins:
                bones, m, per = R.skin(b, skins[i])
                for x, w in zip(filed, per):                # the skin block knows the bones of every batch; some meshes carry no copy
                    x['joints'] = np.zeros((len(w), 4), 'u1')
                    x['share'] = np.zeros((len(w), 4), '<f4')
                    for v, (ids, part) in enumerate(w):
                        x['joints'][v, :len(ids)], x['share'][v, :len(ids)] = ids, part
        except (ValueError, struct.error, IndexError) as e:
            skipped.append('%s: %s' % (name, e))
            continue
        prim, turning, deep = [], [], []
        for clear, layer, k, q in R.by_picture(parts):
            # opacity above 1 (128) in the corners: these are written as shares of the largest, 255 / 128, and the material is marked "over" (Room.paint)
            over = q[0]['blend'] in (0x42, 0x44, 0x48) and not name.upper().startswith('SHADOW') and any('rgba' in x and x['rgba'][:, 3].max() > 128 for x in q)
            if over:
                for x in q:
                    x['rgba'] = x.get('rgba', np.full((len(x['pos']), 4), 128, 'u1')).copy()
                    x['rgba'][:, 3] = np.round(x['rgba'][:, 3] * (128 / 255))
            p = primitive(buf, q, 1, material(n['mesh'], k, clear, q[0]['blend'], layer, q[0]['front'], struct.unpack_from('<I', b, tree + n['at'] + 0x1c)[0] & 4 != 0, q[0].get('own', False), over), -1 if np.linalg.det(whole[i][1][:3, :3]) < 0 else 1)
            if p and bones:
                share = np.concatenate([x['share'] for x in q])
                p['attributes'].update(JOINTS_0=buf.add(np.concatenate([x['joints'] for x in q]), 'VEC4', 34962),
                                       WEIGHTS_0=buf.add(share / np.maximum(share.sum(1, keepdims=True), 1e-6), 'VEC4', 34962))
            if p and mine:
                p['targets'] = [dict(POSITION=buf.add((np.concatenate([x['faces'][k] for x in q]) * [.01, -.01, -.01]).astype('<f4'), 'VEC3', 34962, box=True)) for k in range(len(mine))]
            if p:
                more = layers.of_surface(q, -1 if np.linalg.det(whole[i][1][:3, :3]) < 0 else 1, triangles, lambda x: '%s%s' % (lambda key, how: (key or 'plain', how))(*named(
                    n['mesh'], x['second'][1:3], x['second'][3], x['second'][0], True, x['front'], struct.unpack_from('<I', b, tree + n['at'] + 0x1c)[0] & 4 != 0, x.get('own', False), over)), over, struct.unpack_from('<I', b, tree + n['at'] + 0x1c)[0] & 0x200 != 0)
                if more:
                    again.setdefault(name + ' mesh', {})[len(prim)] = more
                prim.append(p)
                if any(x['deep'] for x in q):
                    deep.append(G['materials'][p['material']]['name'])
                if all(x['side'] == 2 for x in q):      # 22 of 8,109 parts mix 1 and 2; they stay as they are
                    turning.append(G['materials'][p['material']]['name'])
        if not prim:
            continue
        if turning:
            sides[i] = turning
        if deep:
            depths[i] = deep
        g = dict(name=name + ' mesh', mesh=len(G['meshes']))
        G['meshes'].append(dict(name=name, primitives=prim))
        if mine:
            G['meshes'][-1].update(weights=[0] * len(mine), extras=dict(targetNames=['face %d' % f for f, _ in moves]))
            faces.update({j: [i, k] for k, j in enumerate(mine)})
        if bones:
            bind = np.stack([((boxes[j] if j in boxes else np.eye(4)) @ FLIP @ x @ BACK).T for j, x in zip(bones, m)]).reshape(-1, 16).astype('<f4')
            held |= boxes.keys() & set(bones)
            g['skin'] = len(G['skins'])
            G['skins'].append(dict(joints=list(bones), inverseBindMatrices=buf.add(bind, 'MAT4', None)))
        else:
            g.update(trs(dict(rot=n['rot2'], pos=n['pos2'], scale=n['scale2'])))
        G['nodes'].append(g)
        if bones:
            G['scenes'][0]['nodes'].append(len(G['nodes']) - 1)
        else:
            G['nodes'][i].setdefault('children', []).append(len(G['nodes']) - 1)
    if not G['meshes'] and not bare:
        return number, None, 'no meshes%s' % (': %s' % skipped if skipped else '')
    G['buffers'] = [dict(uri='person.bin', byteLength=len(buf.data))]
    G['bufferViews'], G['accessors'] = buf.views, buf.acc
    for k in ('images', 'textures', 'skins') + (() if G['meshes'] else ('meshes', 'materials', 'buffers', 'bufferViews', 'accessors')):
        if not G[k] or not len(buf.data):                          # an empty buffer is not allowed in the file
            del G[k]
    mark = '%x_%08x' % (tree, zlib.crc32(b[tree:tree + 16 + struct.unpack_from('<I', b, tree + 4)[0]]))      # how the bridge knows the figure again in the running game
    info = dict(file=number, mark=mark, faces=faces, nodes=[g['name'] for g in G['nodes'][:len(ns)]], meshes=[x['name'] for x in G.get('meshes', [])], bones=len({j for s in G.get('skins', []) for j in s['joints']}), textures=used, skipped=skipped,
                triangles=sum(buf.acc[p['indices']]['count'] // 3 for x in G.get('meshes', []) for p in x['primitives']))
    here = '%s/persons/%s' % (out, number)
    os.makedirs(here, exist_ok=True)
    if held:                                    # for the bridge, which gets the places of the boxes: 12 numbers each, the first three rows
        info['boxes'] = {j: [round(float(v), 6) for v in boxes[j][:3].reshape(-1)] for j in sorted(held)}
    if len(buf.data):
        write(here + '/person.bin', buf.data)
    write(here + '/person.gltf', G)
    write(here + '/person.json', info)
    if again:
        write(here + '/layers.json', again)
    if sides:
        write(here + '/sides.json', sides)
    if depths:
        write(here + '/depths.json', depths)
    return number, info, ''


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf8')
    a = argparse.ArgumentParser()
    a.add_argument('files', nargs='+')
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a.add_argument('--fog', action='store_true', help='fog on what is not lit too, as export_room.py has it')
    a = a.parse_args()
    if a.fog:
        R.fog_on_unlit(True)
    if not os.path.isdir(a.disc + '/kods') or not os.path.isfile(a.iso):
        sys.exit('Set RADIATA_DISC (the extracted disc, the folder with "kods" in it) and RADIATA_ISO (its image), or give --disc and --iso')
    places = disc.sectors(a.disc)
    others = 'others' in a.files                    # things outside the figures: objects of scenes, of the title, of menus
    a.files = [f for f in a.files if f != 'others']
    files = [n for n in (range(FIRST, LAST + 1) if a.files == ['all'] else map(int, a.files)) if n in places]
    good, marks, index = 0, {}, a.out + '/persons/index.json'
    if a.files not in (['all'], ['all', 'others']) and os.path.exists(index):
        marks = json.load(open(index))
    with ProcessPoolExecutor(told.WORKERS) as ex:
        for n, i, why in (x for one in told.spread(ex, export, [(n, places[n], a.iso, a.out) for n in files]) for x in one):
            good += i is not None
            if i:
                marks.setdefault(i['mark'], n)
            print(n, why or '%s; %d triangles, %d bones, %d pictures%s' % (', '.join(i['meshes']), i['triangles'], i['bones'], len(i['textures']), ', left out: %s' % i['skipped'] if i['skipped'] else ''))
        if others:
            known = {m.split('_')[1] for m in marks} | {json.load(open(f, encoding='utf8')).get('mark', '_').split('_')[-1] for f in glob.glob(a.out + '/rooms/*/room.json')}
            new = collections.defaultdict(set)
            for n, found in ex.map(trees, [(n, p, a.iso) for n, p in places.items() if p[1] < 40000 and not FIRST <= n <= LAST], chunksize=4):       # what is larger is music and films
                for k, m in found:
                    if m not in known:
                        known.add(m)
                        new[n].add(k)
            for n, i, why in (x for one in told.spread(ex, export_blocks, [(n, places[n], k, a.iso, a.out) for n, k in new.items()]) for x in one):
                if why != 'no meshes':                    # cameras and lights
                    good += i is not None
                    print(n, why or '%s; %d triangles' % (', '.join(i['meshes']), i['triangles']))
                if i:
                    marks.setdefault(i['mark'], n)
    json.dump(marks, open(index, 'w'), indent=0)
    print(good, 'figures,', len(marks), 'different')
    told.tell()
    sys.exit(not good)
