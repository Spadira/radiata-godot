"""export_signs.py -- the figures that show something at a fighter: his ailment, healing, the flash of a just guard, a full gauge, and all of a link
(its name on the screen, the flash at its end, the box, the barrier, running, leaping).
  data/battle/signs.json
    marks    file -> how its parts are turned and coloured, as in marks.json
    names    number of a link (1 to 10) -> [u, v]: how far the picture of the names is shifted, in widths and heights, so that this one is seen
Movements that are not there yet go to data/moves/F_5_1.json, and figures of particles alone get a tree of nodes without meshes in data/persons/F.
Only new files are written, nothing that is there already. Runs before export_marks_more.py, which reads the list.
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools. Which figure belongs to what: the classes named FigureSign in radiata-decomp, Link_Update, Ailment_Show."""
import json, os

import disc
import export_axes as A
import export_missiles as M
import export_own as O
import export_people as P
import export_walk as W
import roomfile as R
from export_shown import bare

NAME = 0x104f                                                                  # the names of links; its picture of all names is shifted by the movements b (hex) + number of part 6
BOX = 0x10c5                                                                   # the box between the members: no movement of its own, port/signs.gd moves its corners
FIGURES = [0xfa3 + i for i in range(9)] + [0xfae, 0xfcb, 0xfd6, 0xfe7, 0x1030, 0x1088, 0x108b, 0x108c, 0x10a3]


def names(iso, folder):
    """number of a link -> shift of the picture of names"""
    image = P.Image(iso, folder)
    i, n, file = P.number(NAME)
    image.index = P.opened(P.piece(image.list, 2 + i))
    b = disc.outfits(iso, disc.sectors(folder)[file])[0]
    ns = R.nodes(b, next(o for o, t, _ in R.chunks(b) if t == 'FSS'))
    own, out = image.person(n, O.OWN, 1, file), {}
    for link in range(1, 11):
        length, found = O.tracks(P.piece(own, 2 * (0xb + link)), ns)
        at = [0.0, 0.0]
        for t in found['logo_name']:
            at[t[1]] = t[5][0][1]
        out[link] = at
    return out


def one_axis(iso, folder, files):
    """movements of these figures that turn or shift a part about one axis at a time, as export_axes.py writes them for all; only what is missing"""
    image, to = P.Image(iso, folder), '%s/moves_axes' % M.DATA
    os.makedirs(to, exist_ok=True)
    for figure in FIGURES + [NAME]:
        i, n, file = P.number(figure)
        name = '%d_5_1' % file
        if file not in files or os.path.exists('%s/%s.json' % (to, name)):
            continue
        image.index = P.opened(P.piece(image.list, 2 + i))
        b, found = image.person(n, 5, 1, file), {}
        for k in range(0, len(P.parts_of(b)) if b else 0, 2):
            one = P.piece(b, k)
            got = A.axes(one) if one else {}
            if got:
                found[k // 2] = got
        if found:
            A.write(to, name, found)


# figures of the signs and the names of the links into battle/signs.json
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    figures, marks, odd = M.figures_of(set(FIGURES), iso, folder)
    places = disc.sectors(folder)
    for file in sorted({f['file'] for f in figures.values()}):
        if not os.path.exists('%s/persons/%d/person.gltf' % (M.DATA, file)):
            bare(file, places, iso)
    one_axis(iso, folder, {f['file'] for f in figures.values()})
    file = P.number(BOX)[2]
    marks[file] = dict(turn={}, moves={1: dict(parts={'Plane02': dict(solid=['line', 0, 0, [[0.0, 1.0]]])}, noises=[])})
    path = '%s/moves/%d_5_1.json' % (M.DATA, file)
    if not os.path.exists(path):
        with open(path, 'w', encoding='utf8', newline='\n') as f:
            json.dump({'1': dict(length=1.0, tracks=[])}, f)
    with open('%s/battle/signs.json' % M.DATA, 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(marks=marks, names=names(iso, folder)), f, ensure_ascii=False, separators=(',', ':'))
    print('%d figures, names of %d links' % (len(marks), 10))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
