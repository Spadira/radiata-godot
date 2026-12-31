"""export_moving_pictures.py [--disc FOLDER] [--out FOLDER] [ROOM ...] -- pictures in rooms that slide in whole texels or change like a film.
  OUT/moving_pictures.json   room -> [[number of the node, only by order?, pictures as in the names of the materials, what, ...]]
      what 'shift': then width and height of the picture in texels, tracks [axis, form, before, after, keys]: how far it has slid, in texels
      what 'film':  then way at the end (0 again from the start, 1 back, 2 stays), length of a round, steps [[lasts, pictures in the order of the pictures above]],
                    track of the time or null = the time of the movement itself (1/60 s)
  OUT/textures/<key>.png     the pictures of the films
Left out is what never moves: most tracks of this kind have one key, 0. The node and the picture are found as Motion_ReadHeader does it, by name and by the two marks of the picture.
Mesh_MakePictureMotions, PictureScroll_Build, PictureStrip_Setup and PictureStrip_Choose of the game; docs/formats/models.md of radiata-decomp, "Sliding pictures".
RADIATA_DISC as for the other tools. A few seconds."""
import argparse, glob, hashlib, json, math, os
from concurrent.futures import ProcessPoolExecutor
import told

from PIL import Image
import export_walk as W
import roomfile as R
from export_room import HERE, write
from rooms import FILES, file_of

S = R.S


def moving_pictures(b, o):
    """what the mesh at o has of them: [(kind of the list, marks of the picture, number of the picture, rectangle x y width height)]; kind 0 slides, 1 is a film"""
    base, out = o + 16, []
    at, = S('<I', b, base + 0x44)
    for e in range(base + at + 4, base + at + 4 + 0x30 * S('<I', b, base + at)[0], 0x30) if at else ():
        if S('<I', b, e + 0x24)[0] < 2:                       # way 2 follows the camera and takes no track
            out.append((0, S('<2I', b, e), S('<I', b, e + 8)[0], S('<4i', b, e + 12)))
    at, = S('<I', b, base + 0x48)
    for e in range(base + at + 4, base + at + 4 + 0x10 * S('<I', b, base + at)[0], 0x10) if at else ():
        out.append((1, S('<2I', b, e), S('<I', b, e + 8)[0], None))
    return out


def film(b, f):
    """the film whose first picture is the block at f: (way at the end, length of a round, [(place of a block, how long)]) or None"""
    p = f
    while b[p:p + 4] != b'FISA':
        step, = S('<I', b, p + 12)
        if not step:
            return None
        p += step
    n, way, length = S('<HHI', b, p + 16)
    return way, length, [(f + place - 16, long) for place, long in (S('<2I', b, p + 24 + 8 * i) for i in range(n))]


def tracks(b):
    """[(name of the node, only by order?, is it for a film?, axis, marks of the picture, track or None)] of a movement"""
    h = W.table(b)
    if h < 0:
        return
    start = h - S('<I', b, h + 8)[0]
    n, _, version = S('<3I', b, h + 16)
    for o in S('<%dI' % n, b, h + 0x30) if version == 9 else ():
        q = start + o
        node, alone, count = W.name(b[q:q + 16]), S('<I', b, q + 16)[0] & 0x10, S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, axis, _, kind, many, size, _, extra = S('<BBBBhhiBB', b, q)
            if 30 <= kind <= 36 and extra == 2:
                straight = kind in (31, 34)
                k = []
                for i in range(many if kind < 36 else 0):
                    v = S('<2f' if straight else '<4f', b, q + 32 + i * (8 if straight else 16))
                    k.append([round(x, 6) if math.isfinite(x) else 0 for x in v])
                yield node, bool(alone or node.startswith('EVA_')), kind > 32, axis, S('<2I', b, q + 16), ['line' if straight else 'curve', before, after, k] if k else None
            q += size


def key(b, f, palette, out):
    """name of the picture at f as the rooms call it; it is saved if nobody has done so"""
    p = R.picture(b, f, palette)
    if p is None:
        return None
    name = hashlib.sha1(p.tobytes() + str(p.shape).encode()).hexdigest()[:12]
    path = '%s/textures/%s.png' % (out, name)
    if out and not os.path.exists(path):
        tmp = '%s.%d' % (path, os.getpid())
        Image.fromarray(p).save(tmp, 'PNG')
        try:
            os.replace(tmp, path)
        except PermissionError:                               # another room is saving the same one
            os.remove(tmp)
    return name


def shown(b, o, number):
    """(place of the block, palettes the mesh at o uses it with)"""
    return R.picture_offset(b, o, R.materials(b, o).index(number)), sorted({x['picture'][1] for _, q in R.mesh(b, o) for x in q if x['picture'][0] == R.materials(b, o).index(number)})


def room(job):
    """one room: [what is told at the top]"""
    n, disc, out = job
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (disc, file_of(n)))), '')
    graphics, moves = (next(iter(glob.glob(folder + x)), None) for x in ('/0002_*.bin', '/0003_*FAS_.bin'))
    if not folder or not graphics:
        return n, [], []
    b = open(graphics, 'rb').read()
    kinds = {o: t for o, t, _ in R.chunks(b)}
    ns = next((R.nodes(b, o) for o, t in kinds.items() if t == 'FSS'), [])
    ring, got, odd = R.Ring(W.name(x['name'].encode('latin1')) for x in ns), [], []
    told = [(ring.find(t[0]), t) for t in tracks(open(moves, 'rb').read())] if moves else []
    for i, x in enumerate(ns):
        if x['kind'] not in (1, 8) or kinds.get(x['mesh']) != 'FPS':
            continue
        for kind, marks, number, box in moving_pictures(b, x['mesh']):
            mine = [t for at, t in told if at == i and t[2] == bool(kind) and t[4] == marks]
            alone = any(t[1] for t in mine)
            try:
                f, palettes = shown(b, x['mesh'], number)
            except ValueError:                                # no piece draws with it
                continue
            keys = [k for k in (key(b, f, p, out) for p in palettes) if k] if f else []
            if not keys:
                continue
            if kind == 0:
                ways = [[t[3], *t[5]] for t in mine if t[5] and any(k[1:] != [0] * (len(k) - 1) for k in t[5][3])]
                w, h = R.picture(b, f).shape[1::-1]
                if ways and (box[:2] != (0, 0) or box[2:] != (w, h)):      # none on the disc: then only a part of the picture would slide
                    odd.append('%x %s: rectangle %s of %d x %d' % (n, x['name'], box, w, h))
                if ways:
                    got.append([i, int(alone), keys, 'shift', w, h, ways])
            else:
                all_ = film(b, f)
                if all_:
                    steps = [[long, [key(b, g, p, out) for p in palettes]] for g, long in all_[2]]
                    time = mine[0][5] if mine else None
                    if mine and (time is None or len(time[3]) > 1) or steps[0][1] != keys:      # one key: the film stands still, at its first picture
                        got.append([i, int(alone or not mine), keys, 'film', all_[0], all_[1], steps, time])
    return n, got, odd


# all rooms, or those named, in several processes; writes moving_pictures.json and the pictures
def main():
    a = argparse.ArgumentParser()
    a.add_argument('rooms', nargs='*')
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    if not os.path.isdir(a.disc + '/kods'):
        raise SystemExit('No extracted disc: give --disc FOLDER (the one with "kods" in it) or set RADIATA_DISC')
    os.makedirs(a.out + '/textures', exist_ok=True)
    all_ = {}
    with ProcessPoolExecutor(told.WORKERS) as ex:
        for n, got, odd in ex.map(room, [(n, a.disc, a.out) for n in ([int(x, 16) for x in a.rooms] or sorted(FILES))]):
            if got:
                all_['%x' % n] = got
            for x in odd:
                print('NOT RIGHT', x)
    write(a.out + '/moving_pictures.json', all_)
    for what in ('shift', 'film'):
        print(what, sum(x[3] == what for r in all_.values() for x in r), 'surfaces in', sum(any(x[3] == what for x in r) for r in all_.values()), 'rooms:', ' '.join(r for r in all_ if any(x[3] == what for x in all_[r])))


if __name__ == '__main__':
    main()
