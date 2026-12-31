"""The three maps of the original (world, towns, buildings with floors), beside their pictures in data/flat (export_screens.py):
data/scripts/maps.json    {world: [[number, x, y, radius, degrees, sort, region, floor, arrow, number of the goal or statue] ..], town: .., floors: .., names: {world: [..] ..}}
data/flat/letters_edge.png the letters with dark edges, as only the maps have them; laid out like letters.png
data/scripts/areas.json   {room: [[number of the place, shape ..]]}: where in a room which place of the map is; a shape as in walk.json (kind, middle, half size, its node)
RADIATA_ISO, RADIATA_DISC and RADIATA_DECOMP as for the other tools."""
import glob
import json
import os
import shutil
import struct
import tempfile

import export_menu as M
import export_screens as E
import export_walk as W
R = W.R

S = struct.unpack_from
FILE, SECTOR = 206, 534                                  # the texts and lists of the maps lie in one pack there
MAPS = dict(town=0, world=1, floors=2)
AREA = 0x40                                              # a shape made for this


# places and names of the three maps
def maps():
    disc = M.T.disc
    d = disc.Disc(os.environ['RADIATA_ISO'])
    letters = M.T.Letters(d)
    pack = next(x for at, x in disc.parts(d.file(FILE)) if at == SECTOR)
    piece = {name: b for name, _, b in disc.pieces(pack)}
    out = dict(names={})
    for name, k in MAPS.items():
        b = piece[str(2 * k + 1)]
        out[name] = [[n, x, y, far, turn, sort, region, floor, arrow, goal] for n, x, y, far, turn, sort, region, floor, arrow, goal in (S('<HhhHhBBbBH', b, 4 + 16 * i) for i in range(S('<I', b, 0)[0])) if n]
        out['names'][name] = M.lines(piece[str(2 * k + 2)], letters)
    return out


def edged(disc):
    """The sheet of export_screens.letters in the colours of the maps (Text_Palette, colours 8 to 15 and 24 to 31)."""
    E.SHADES = [0] + [0x50] * 8 + [0x5b, 0x76, 0x91, 0xac, 0xc7, 0xe2, 0xff]
    E.FULL = [0] + [0x10 * i for i in range(1, 9)] + [0x80] * 7
    with tempfile.TemporaryDirectory() as t:
        os.mkdir(t + '/flat')
        real, E.DATA = E.DATA, t
        E.letters(disc)
        shutil.move(t + '/flat/letters.png', real + '/flat/letters_edge.png')


# the pieces of floor of one room that stand for a place of the map
def areas(folder):
    file, graphics = (next(iter(glob.glob(folder + x)), None) for x in ('/*RTA_.bin', '/0002_*.bin'))
    if not file or not graphics:
        return []
    b, g = open(file, 'rb').read(), open(graphics, 'rb').read()
    ns = next((R.nodes(g, o) for o, t, _ in R.chunks(g) if t == 'FSS'), [])
    where, known = R.world(ns), {}
    for i, n in enumerate(ns):
        known.setdefault(n['name'], i)
    many, names, shapes = S('<H', b, 18)[0], *S('<II', b, 24)
    out = []
    for i in range(many):
        e = 0x40 + 32 * i
        if not b[e + 8] & AREA:
            continue
        called, shape = S('<HH', b, e + 12)
        name = W.name(b[16 + names + 20 * called + 4:][:16])
        node = known.get(name)
        if node is None or shape == 0xffff or not name[6:].isdigit():
            print('left out', folder, name)
            continue
        found = []
        for q in range(16 + shapes + 32 * shape, len(b) - 31, 32):
            kind = b[q + 12]
            size, middle = S('<3f', b, q), S('<4f', b, q + 16)
            found.append([kind & 15, *middle[:3], *([middle[3]] * 3 if kind & 15 == 1 else size), *where[node][0][:3].reshape(-1).round(5).tolist()])
            if kind & 0x20:
                break
        out.append([int(name[6:]), *found])
    return out


if __name__ == '__main__':
    import told
    told.no_options()
    here = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data")
    found = maps()
    edged(M.T.disc.Disc(os.environ['RADIATA_ISO']))
    json.dump(found, open(here + '/scripts/maps.json', 'w', encoding='utf8', newline='\n'), ensure_ascii=False, separators=(',', ':'))
    rooms = {}
    for name in os.listdir(here + '/rooms'):
        folder = next(iter(glob.glob('%s/kods/%04d_*' % (os.environ['RADIATA_DISC'], W.file_of(int(name, 16))))), None)
        of = areas(folder) if folder else []
        if of:
            rooms[name] = of
    json.dump(rooms, open(here + '/scripts/areas.json', 'w', newline='\n'), separators=(',', ':'))
    print({k: len(v) for k, v in found.items()}, len(rooms), 'rooms with areas,', sum(map(len, rooms.values())))
