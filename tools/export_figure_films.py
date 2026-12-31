"""export_figure_films.py [--out FOLDER] [PERSON ...] -- pictures on figures that are films and are moved by the figure's movements: the little men over somebody confused, a writhing picture on a monster.
  OUT/orders/figure_films.json   {films: figure and clothes -> name of the film -> [number of the node, pictures as in the names of the materials, way at the end (0 again from the start, 1 back, 2 stays), length of a round, steps [[lasts, pictures in the order of the pictures above]], for each picture above: -1, or which of several materials with that name,
                                          is it one the face takes for itself (lids, mouth)?]],
                                 sets: set of movements (FILE_PART_NUMBER, or FILE for what stands in the figure's own file) -> movement -> name of the film -> track of its time [form, before, after, keys], or null = the time of the movement itself (1/60 s),
                                 own: figure and clothes -> length of the movement it makes all the time (part 6 of its file), only where that one moves a film}
  OUT/textures/<key>.png        the pictures of the films, those that are not there yet
The name of a film is the name of its node and the number of its picture. Lids and mouths that go with the face alone are in face_films.json (export_face_films.py).
Motion_ReadHeader, Motion_SetValues (kinds 33 to 36), PictureStrip_Setup and PictureStrip_Choose of the game.
RADIATA_DISC and RADIATA_ISO as for the other tools. port/figure_films.gd plays them."""
import argparse, glob, os, struct
from concurrent.futures import ProcessPoolExecutor
import told

import disc
import export_face_films as F
import export_moving_pictures as M
import export_people as P
import export_walk as W
import roomfile as R
from export_room import HERE, write

PARTS = range(1, 7)      # of a person's file
OWN = 6                  # the one with what the figure does all the time, in movement 1
MOST = 40                # sets of a part that are tried


def times(b):
    """[(name of the node, marks of the picture, track of the time or None)] of one movement"""
    return [(t[0], t[4], t[5]) for t in M.tracks(b) if t[2]] if len(b) >= 64 else []


def alike_before(b, o, number, palettes, keys):
    """for each palette: -1 if nothing else at the mesh o looks like this picture, else how many others that look the same are drawn with before it. The materials of the figure bear the name of the picture alone"""
    all_, out = R.materials(b, o), []
    mine = all_.index(number)
    used = sorted({x['picture'] for _, q in R.mesh(b, o) for x in q if x['picture'][0] < len(all_)})
    for p, key in zip(palettes, keys):
        same = [u for u in used if u == (mine, p) or M.key(b, R.picture_offset(b, o, u[0]), u[1], None) == key]
        out.append(same.index((mine, p)) if len(same) > 1 else -1)
    return out


def films(b, out, odd, who):
    """(name of the node, marks) -> [node, pictures, way, length, steps] of one suit of clothes"""
    got, kinds = {}, {o: t for o, t, _ in R.chunks(b)}
    for i, n in enumerate(next((R.nodes(b, o) for o, t in kinds.items() if t == 'FSS'), [])):
        if n['kind'] not in (1, 8) or kinds.get(n['mesh']) != 'FPS':
            continue
        lids = {picture: film in F.SHAPES for film, picture in F.films(b, n['mesh'])}
        for kind, marks, number, _ in M.moving_pictures(b, n['mesh']):
            if not kind:
                continue
            try:
                f, palettes = M.shown(b, n['mesh'], number)
                film = M.film(b, f)
                keys = [M.key(b, f, p, out) for p in palettes]
                steps = [[long, [M.key(b, g, p, out) for p in palettes]] for g, long in film[2]]
                if not keys or None in keys or any(None in s[1] for s in steps):
                    raise ValueError('a picture cannot be read')
                alike = alike_before(b, n['mesh'], number, palettes, keys)
                got.setdefault((W.name(n['name'].encode('latin1')), marks), [i, keys, film[0], film[1], steps, alike, int(lids[number])])
            except (ValueError, struct.error, IndexError, KeyError, TypeError) as e:
                odd.append('%s node %d %s film %x: %s' % (who, i, n['name'], number, e))
    return got


def figure(job):
    """one person: (films, sets, lengths of what it does all the time, [what could not be read])"""
    who, iso, folder, out = job
    i, n, file = P.number(who)
    odd, have, sets, own = [], {}, {}, {}
    image, place = P.Image(iso, folder), disc.sectors(folder).get(file)
    if not place:
        return have, sets, own, odd
    for x, b in enumerate(disc.outfits(iso, place)):
        found = films(b, None, odd, '%d outfit %d' % (file, x))
        if found:
            have['%d%s' % (file, '_%d' % x if x else '')] = found
    if not have:
        return have, sets, own, []
    image.index = P.opened(P.piece(image.list, 2 + i))
    known, moved = {k for f in have.values() for k in f}, set()

    # puts the tracks of one movement (set name, number) into `sets`, as far as they belong to films of this figure
    def note(name, number, b):
        for node, marks, track in times(b):
            if (node, marks) in known:
                if track is None or len(track[3]) > 1 or track[3][0][1]:      # one key, 0: it stands at its first picture; that counts only for a film others move
                    moved.add((node, marks))
                sets.setdefault(name, {}).setdefault(str(number), {})['%s %x' % (node, marks[1])] = track

    for part in PARTS:
        for x in range(1, MOST):
            try:
                b = image.person(n, part, x, file)
            except (IndexError, struct.error):
                continue
            for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                note('%d_%d_%d' % (file, part, x), k // 2, P.piece(b, k) or b'')
    for p in sorted(glob.glob('%s/kods/%04d_*/*kods/_raw.bin' % (folder, file))):
        for number, b in W.pack(open(p, 'rb').read()).items():
            note(str(file), number, b)
    if not moved:
        return {}, {}, {}, []
    for s in sets.values():
        for m in s.values():
            for k in [k for k in m if k not in {'%s %x' % (a, b[1]) for a, b in moved}]:
                del m[k]
    sets = {k: {n: m for n, m in s.items() if m} for k, s in sets.items() if any(s.values())}
    for x in range(1, MOST):
        if '1' in sets.get('%d_%d_%d' % (file, OWN, x), {}):
            b = P.piece(image.person(n, OWN, x, file), 2)
            own[str(file) if x == 1 else '%d_%d' % (file, x - 1)] = struct.unpack_from('<f', b, W.table(b) + 28)[0]
    odd, have = [], {}
    for x, b in enumerate(disc.outfits(iso, place)):          # once more, now with the pictures
        found = {'%s %x' % (k[0], k[1][1]): v for k, v in films(b, out, odd, '%d outfit %d' % (file, x)).items() if k in moved}
        if found:
            have['%d%s' % (file, '_%d' % x if x else '')] = found
    return have, sets, own, odd


# every file of a figure once, in several processes; writes orders/figure_films.json and the pictures
def main():
    a = argparse.ArgumentParser()
    a.add_argument('persons', nargs='*', type=int)
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    iso, folder, to = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'], a.out + '/orders'
    for x in (to, a.out + '/textures'):
        os.makedirs(x, exist_ok=True)
    first = {}                                                # a file only once
    for who in a.persons or range(1, 8000):
        if P.number(who):
            first.setdefault(P.number(who)[2], who)
    all_ = dict(films={}, sets={}, own={})
    with ProcessPoolExecutor(told.WORKERS) as ex:
        for got, sets, own, odd in ex.map(figure, [(w, iso, folder, a.out) for w in first.values()], chunksize=8):
            all_['films'].update(got)
            all_['sets'].update(sets)
            all_['own'].update(own)
            for x in odd:
                print('left out', x)
    write(to + '/figure_films.json', all_)
    print(len(all_['films']), 'figures:', ' '.join(all_['films']))
    print(sum(len(m) for m in all_['sets'].values()), 'movements in', len(all_['sets']), 'sets:', ' '.join(all_['sets']))


if __name__ == '__main__':
    main()
