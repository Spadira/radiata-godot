"""export_trails.py [--out FOLDER]
Coloured bands that figures of attacks draw behind them: the swords of Nyx, thrown blades, the tails of some spells. The figure's own script begins them between two of its parts, or the script beside one
of its movements does (command 37, kind 1, order 1: Trail_BeginOnNodes). Those of the films of volty attacks are ordered by the film itself (export_volty_films.py).
  data/battle/trails.json
    of        figure -> "s2" (its script 2) or "m1" (its movement 1) -> [[number, from part, to part, [four words: form, colour, two numbers of the picture], time of the movement at which it begins,
              how solid the script itself makes the first part (command 32), null = it does not say]]; "off1": the movements with which its script 1 takes all of them away (order 2 for ffff)
    pictures  as in films.json, those it does not have
Needs RADIATA_DISC and RADIATA_ISO and data/battle/films.json; a picture nobody else has needed is added to data/textures, or to FOLDER/textures."""
import argparse, hashlib, json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from PIL import Image
import disc
import export_missiles as M
import export_people as P
import export_volty_films as V

FIGURES = range(4000, 4300)                                                    # all that attacks send off or show
OWN_SCRIPTS, MOVES = 1, 5                                                      # set of a figure's own scripts; kind of file with its movements and the scripts beside them
TRAIL = 0x37
LOOK, OPACITY, PLAYS = 0x32, 0x30000, 0x23                                      # opacity of a whole part, from one value to another; begins a movement
BEGIN, ENDS_ALL, TWO_NAMES = 0x101, 0x201ffff, 0x2a                                                  # high half of the first word: kind 1, order 1; bits: both parts are named, and how it looks


def trails(w):
    """the trails one script begins"""
    solid = {}
    for _, _, op, bits, a in M.placed(w):
        if op == LOOK and bits & 7 == 2 and a[0] & 0x7ffff == OPACITY and not a[1]:      # in no time: what counts is the value it goes to
            solid[M.name(a[2:6])] = round(struct.unpack('<f', struct.pack('<I', a[7] & 0xffffffff))[0], 4)
    return [[a[0] & 0xffff, M.name(a[1:5]), M.name(a[5:9]), [x & 0xffffffff for x in a[9:]], t or 0, solid.get(M.name(a[1:5]))]
            for _, t, op, bits, a in M.placed(w) if op == TRAIL and bits & 0x3f == TWO_NAMES and a[0] >> 16 == BEGIN]


def ends(w):
    """the movements behind whose begin this script takes all trails away"""
    last, out = None, []
    for _, _, op, bits, a in M.placed(w):
        if op == PLAYS and len(a) > 1:
            last = a[1] & 0xffffff
        elif op == TRAIL and a and a[0] & 0xffffffff == ENDS_ALL and last not in out:
            out.append(last)
    return out


def picture(iso, sector, a, b, out):
    """name in textures of the picture with these two numbers (+14 and +18 of its head) in a file; None = it is not there"""
    for _, g in disc.blocks(iso, sector):
        at = g.find(struct.pack('<2I', a, b)) - 0x14
        p = V.F.R.picture(g, at) if at >= 0 and g[at:at + 3] == b'FIS' else None
        if p is not None:
            key = hashlib.sha1(p.tobytes() + str(p.shape).encode()).hexdigest()[:12]      # as export_person.py names them
            if not os.path.exists('%s/../data/textures/%s.png' % (HERE, key)):
                os.makedirs(out + '/textures', exist_ok=True)
                Image.fromarray(p).save('%s/textures/%s.png' % (out, key))
                print('new picture', key)
            return key


# all figures of attacks, into trails.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/../data')
    out = a.parse_args().out
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places, of, pictures = P.Image(iso, folder), disc.sectors(folder), {}, {}
    known = json.load(open(HERE + '/../data/battle/films.json', encoding='utf8'))['pictures']
    for figure in FIGURES:
        try:
            i, n, file = P.number(figure)
        except TypeError:                                                       # no such figure
            continue
        image.index = P.opened(P.piece(image.list, 2 + i))
        b, found = image.person(n, P.EVENTS, OWN_SCRIPTS, file), {}
        for number, w in P.scripts(P.piece(b, 2)).items() if b else ():
            found['s%s' % number] = trails(w)
            if found['s%s' % number]:
                found['off%s' % number] = ends(w)
        b = image.person(n, MOVES, 1, file)
        for k in range(1, len(P.parts_of(b)) if b else 0, 2):
            w = P.script(P.piece(b, k)) if P.piece(b, k) else None
            found['m%d' % (k // 2)] = trails(w) if w else []
        found = {k: v for k, v in found.items() if v}
        if found:
            of[str(figure)] = found
        for words in (x[3] for k, rows in found.items() if k[0] != 'o' for x in rows):
            key = '%08x_%08x' % (words[2], words[3])
            if key not in known and key not in pictures:
                pictures[key] = picture(iso, places[file], words[2], words[3], out)
    lost = [k for k, v in pictures.items() if not v]
    os.makedirs(out + '/battle', exist_ok=True)
    with open(out + '/battle/trails.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(of=of, pictures={k: v for k, v in pictures.items() if v}), f, separators=(',', ':'))
    print('%d figures draw bands: %s; %d more pictures%s' % (len(of), ', '.join(of), len(pictures) - len(lost), ', not found: ' + ', '.join(lost) if lost else ''))


if __name__ == '__main__':
    main()
