"""export_surface_more.py -- what the files of rooms and figures say about their surfaces and room.gltf and person.gltf leave out. Changes no file that is there.
data/surface_more.json    {"rooms": {number of the room, hex: what}, "figures": {file and clothes, such as 1701 or 1097_2: what}}
  shift   {node: [across, down]}      how far the picture has slid at first, in whole pictures (block 68, +18 and +1c; ScrollTexture_SetData 0026bc80 copies them to +40 and +44 of the modifier)
  shine   {node: [[key, factor, width, height], ..]}   pictures whose shift goes by the way to the camera, mirrored in the thing (way 2 of a sliding picture; PictureScroll_Build 0026a920). key: as in data/textures
  flat    {name of the object: {surface: [[first triangle, triangles], ..]}}   triangles of one colour, that of their last corner (PRIM of the material without bit 3, IIP)
  glow    [strength, weight, [red, green, blue], level, 1 = on]   how what is marked glows in this room, where it is not as nearly everywhere (piece 9 of the tree; Scene_Build 0023a480 gives it to
          the renderer, BrightGlow_Draw 001e0210 uses it): level = 1 to 4, how small the copies get; each further one counts 1 + weight times more; the colour is taken off first, 0 to 255
  texels  {length, own: set of the movement it makes all the time, of: {name of the picture: [node, [key, ..], width, height]}, sets: {FILE_PART_NUMBER: {movement: {name of the picture: [[axis, form, before, after, keys], ..]}}}}   pictures on figures that
          their movements shift in whole texels (tracks 30 to 32 of Motion_SetValues 002203f0, PictureScroll_Build 0026a920); length: of the movement a figure makes all the time, movement 1 of part 6. Named
          as in figure_films.json: node and number of the picture's second mark. Only pictures that some movement really shifts; for rooms this is in moving_pictures.json
Rooms and figures without any of it are left out. Shadows are, too: they have no picture and one colour.
--out FOLDER: it writes FOLDER/surface_more.json and nothing else; without it, the project's data/. --jobs N: so many files at a time, 4 without it. Needs RADIATA_DISC and RADIATA_ISO, and rooms and figures that are converted."""
import argparse, glob, hashlib, json, os, struct
from concurrent.futures import ProcessPoolExecutor
import numpy as np
import disc
import export_moving_pictures as M
import export_people as P
import export_walk as W
from export_room import BACK, FLIP, triangles
from rooms import FILES

R, S = W.R, W.S
DISC, ISO, DATA = os.environ.get('RADIATA_DISC', ''), os.environ.get('RADIATA_ISO', ''), W.HERE + '/data'
SMOOTH = 8                                              # bit 3 of PRIM: colours go over from corner to corner
USUAL_GLOW = [0.3, 0.5, [140, 140, 140], 4, 1]            # of 853 rooms, and what glow.gd takes without a word
OWN, MOST = 6, 40                                       # part of a person's file with what the figure does all the time; sets of a part that are tried
FIRST, LAST = 1083, 2293                                # files with figures


def prims(b, o):
    """PRIM of each batch of the mesh at o, in the order of the file; it stands with the first batch of a material and holds for those after it"""
    h = o + 16
    q, out, now = h + 0x60, [], SMOOTH
    for _ in range(S('<I', b, h + 0x34)[0]):
        size, = S('<H', b, q + 4)
        if not size:
            break
        if S('<H', b, q + 0x14)[0] & 1:
            now = S('<I', b, q + 0xa4)[0] >> 15 & 0x7ff
        out.append(now)
        q += size
    return out


def shines(b, o, parts):
    """[[key of the picture, factor, width, height], ..] of the mesh at o. Two that write the same place: the later one is seen"""
    h, out = o + 16, {}
    p, = S('<I', b, h + 0x44)
    for k in range(S('<I', b, h + p)[0] if p else 0):
        e = h + p + 4 + 48 * k
        number, _, _, wide, high = S('<I4i', b, e + 8)
        if S('<I', b, e + 0x24)[0] != 2:
            continue
        for which in sorted({x['picture'] for _, q in parts for x in q if x['picture'][0] == number}):
            f = R.picture_offset(b, o, number)
            picture = R.picture(b, f, which[1]) if f is not None else None
            if picture is not None:
                out[hashlib.sha1(picture.tobytes() + str(picture.shape).encode()).hexdigest()[:12]] = [round(S('<f', b, e + 0x2c)[0], 4), wide, high]
    return [[key, *of] for key, of in out.items() if of[0]]


def glow(b):
    """the settings of the glow in the head of the tree, None = the usual ones"""
    q = next((o + 16 for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    while q is not None and q + 4 <= len(b):
        k, = S('<I', b, q)
        if k in (1, 3) or k != 2 and k != 5 and k not in R.HEAD and k != 9:      # the nodes begin, or something unknown
            return None
        if k == 9:
            strength, weight = S('<2f', b, q + 4)
            found = [round(strength, 4), round(weight, 4), list(b[q + 12:q + 15]), b[q + 16], int(b[q + 19] != 0)]
            return None if found == USUAL_GLOW else found
        q += 4 + (4 + 16 * S('<I', b, q + 4)[0] if k == 5 else R.HEAD.get(k, 8))


def look(b, names, room):
    """what one file says. names: node -> name of its object in the gltf; room: the triangles are turned as export_room.py does it, else as export_person.py"""
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    out = dict(shift={}, shine={}, flat={}, glow=glow(b) if room else None)
    for n in ns:
        if n['kind'] == 68 and any(S('<2f', b, n['mesh'] + 0x18)):
            out['shift'][n['parent']] = [round(x, 4) for x in S('<2f', b, n['mesh'] + 0x18)]
    for i, (n, (_, m)) in enumerate(zip(ns, R.world(ns))):
        if n['kind'] not in (1, 8) or i not in names or b[n['mesh']:n['mesh'] + 3] != b'FPS':
            continue
        parts = R.mesh(b, n['mesh'])
        filed = R.movers(b, ns, i, n['mesh'], parts)
        shine = shines(b, n['mesh'], parts)
        if shine:
            out['shine'][i] = shine
        how = prims(b, n['mesh'])
        if all(p & SMOOTH for p in how) or len(how) != len(filed) or R.name(n['name']).upper().startswith('SHADOW'):
            continue
        for x, p in zip(filed, how):
            x['flat'] = not p & SMOOTH
        turn = -1 if np.linalg.det((FLIP @ m @ BACK if room else m)[:3, :3]) < 0 else 1
        surface, found = 0, {}
        for *_, q in R.by_picture(parts):
            at, spans = 0, []
            for x in q:
                many = len(triangles(x, turn))
                if x['flat'] and many:
                    if spans and sum(spans[-1]) == at:
                        spans[-1][1] += many
                    else:
                        spans.append([at, many])
                at += many
            if spans:
                found[surface] = spans
            surface += at > 0                           # a material without a triangle makes no surface
        if found:
            out['flat'][names[i]] = found
    return {k: v for k, v in out.items() if v}


def room(number):
    """(the room in hex, what its file says)"""
    called = '%x' % number
    folder, info = glob.glob('%s/kods/%04d_*/0002_*.bin' % (DISC, FILES[number])), '%s/rooms/%s/room.json' % (DATA, called)
    if not folder or not os.path.exists(info):
        return called, {}
    names = {int(i): x['name'] for i, x in json.load(open(info, encoding='utf8'))['live'].items()}
    return called, look(open(folder[0], 'rb').read(), names, True)


def coats(file, k):
    """what is laid over outfit k of a figure, as text"""
    path = '%s/persons/%s/layers.json' % (DATA, '%d_%d' % (file, k) if k else file)
    return open(path, encoding='utf8').read() if os.path.exists(path) else ''


def seconds(b, f, laid):
    """[key] of the picture at f with the palette by which `laid` names it, [] = it is not laid over anything"""
    for p in range(16):
        try:
            y = M.key(b, f, p, None)
        except (IndexError, ValueError, struct.error):          # it has no more palettes
            break
        if y and '"material": "%s_' % y in laid:
            return [y]
    return []


def shifts(who, clothes):
    """what the movements of a person shift: clothes -> the row `texels`. clothes: number of the outfit -> its graphics"""
    (i, n, file), of, sets, lengths = P.number(who), {}, {}, {}
    for k, b in clothes.items():
        kinds = {o: t for o, t, _ in R.chunks(b)}
        for at, x in enumerate(next((R.nodes(b, o) for o, t in kinds.items() if t == 'FSS'), [])):
            for kind, marks, number, box in M.moving_pictures(b, x['mesh']) if x['kind'] in (1, 8) and kinds.get(x['mesh']) == 'FPS' else ():
                if kind:
                    continue
                try:
                    f, palettes = M.shown(b, x['mesh'], number)
                except ValueError:                      # the mesh does not have it
                    continue
                keys = [y for y in (M.key(b, f, p, None) for p in palettes) if y] if f else []
                if f and not keys:                      # no piece draws with it first, but as a second picture (layers.py)
                    keys = seconds(b, f, coats(file, k))
                if keys:
                    high, wide = R.picture(b, f).shape[:2]
                    if tuple(box) != (0, 0, wide, high):
                        print('NOT RIGHT: only %s of %s x %s slides at %d_%d %s' % (box, wide, high, file, k, x['name']))
                    of.setdefault(k, {})['%s %x' % (W.name(x['name'].encode('latin1')), marks[1])] = [at, keys, wide, high]
    if not of:
        return {}
    image = P.Image(ISO, DISC)
    image.index = P.opened(P.piece(image.list, 2 + i))
    worn = json.load(open(DATA + '/scripts/figures.json', encoding='utf8')).get(str(who), {})
    worn = {(int(f.split('_')[1]) if '_' in f else 0): int(x) for x, f in worn.items()}      # numbers of clothes can have gaps: 1, 3, 5
    names, live = {y for x in of.values() for y in x}, set()
    for part in range(1, OWN + 1):
        for x in range(1, MOST):
            try:
                b = image.person(n, part, x, file)
            except (IndexError, struct.error):
                continue
            for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                one = P.piece(b, k) or b''
                for node, _, film, axis, marks, track in M.tracks(one) if len(one) >= 64 else ():
                    name = '%s %x' % (node, marks[1])
                    if not film and track and name in names:
                        sets.setdefault('%d_%d_%d' % (file, part, x), {}).setdefault(str(k // 2), {}).setdefault(name, []).append([axis, *track])
                        if any(abs(y) >= .5 for key in track[3] for y in key[1:2]):
                            live.add(name)
                if part == OWN and k == 2 and len(one) >= 64:
                    lengths[x] = S('<f', one, W.table(one) + 28)[0]
    sets = {s: m for s, ms in sets.items() if (m := {k: v for k, x in ms.items() if (v := {y: t for y, t in x.items() if y in live})})}
    return {k: dict(length=lengths.get(worn.get(k, k + 1), 0), own='%d_%d_%d' % (file, OWN, worn.get(k, k + 1)), of=x, sets=sets) for k, y in of.items() if (x := {a: v for a, v in y.items() if a in live}) and sets}


def figure(job):
    """[(file and clothes, what the file says), ..] of everything that wears this number. job: number of the file, its place on the disc and a person who has it"""
    number, place, who = job
    out, clothes = [], dict(enumerate(disc.outfits(ISO, place)))
    try:
        shifted = shifts(who, {k: b for k, b in clothes.items() if b}) if who else {}
    except (StopIteration, IndexError, KeyError, TypeError, struct.error) as e:
        print('not read', number, repr(e))
        shifted = {}
    for k, b in clothes.items():
        called = '%d_%d' % (number, k) if k else str(number)
        info = '%s/persons/%s/person.json' % (DATA, called)
        if b and os.path.exists(info):
            names = {i: x + ' mesh' for i, x in enumerate(json.load(open(info, encoding='utf8'))['nodes'])}
            out.append((called, look(b, names, False) | (dict(texels=shifted[k]) if k in shifted else {})))
    return out


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=os.environ.get('RADIATA_OUT') or DATA, help='folder for surface_more.json')
    a.add_argument('--jobs', type=int, default=4)
    args = a.parse_args()
    where = disc.sectors(DISC)
    whose = {}
    for who in range(1, 8000):
        if P.number(who):
            whose.setdefault(P.number(who)[2], who)
    with ProcessPoolExecutor(args.jobs) as pool:
        rooms = {k: v for k, v in pool.map(room, sorted(FILES), chunksize=8) if v}
        figures = {k: v for those in pool.map(figure, [(n, where[n], whose.get(n)) for n in range(FIRST, LAST + 1) if n in where], chunksize=8) for k, v in those if v}
    os.makedirs(args.out, exist_ok=True)
    with open(args.out + '/surface_more.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(rooms=rooms, figures=figures), f, ensure_ascii=False, separators=(',', ':'))
    print('texels', *(k for k, x in figures.items() if 'texels' in x))
    print('glow', 'in %d rooms' % sum('glow' in x for x in rooms.values()))
    for what in ('shift', 'shine', 'flat'):
        print(what, *('%d in %d %s' % (sum(len(x.get(what, ())) for x in those.values()), sum(what in x for x in those.values()), called) for called, those in (('rooms', rooms), ('figures', figures))))
