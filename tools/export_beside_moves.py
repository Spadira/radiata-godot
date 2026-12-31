"""export_beside_moves.py -- the scripts that stand beside the movements of people and figures outside of fights: the noises of their work, sparks,
the shaking of the controller, a jump in the time. Writes FOLDER/orders/beside_moves.json:
"FILE_PART_NUMBER" (as in data/moves) -> number of the movement -> the words of its script, as on the disc.
Only part 2 (movements of work) and part 5 (of scenes and figures). Those of part 1, the usual movements, hold nothing but how the feet touch the
ground (command a0), which comes out of the ground's own data; those of parts 3 and 4 are in battle/moves already.
    python export_beside_moves.py --out FOLDER        FOLDER/orders must be there; without --out nothing is written
Needs RADIATA_DISC and RADIATA_ISO, and data/moves to know which figures there are."""
import json, os, sys
from concurrent.futures import ProcessPoolExecutor
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_people as P

DATA = os.path.join(HERE, '..', 'data')
PARTS = 2, 5                                                                   # kinds of movements whose scripts are kept
SETS = 120                                                                     # sets a figure can have of one kind, more than any has


def scripts_of(file):
    """all such scripts of one figure: {name of the set: {movement: words}}"""
    disc = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    for i, (first, last, base) in enumerate(P.RANGES):
        if first <= file - base <= last:
            number = file - base - i * 1000
            break
    else:
        return {}
    disc.index = P.opened(P.piece(disc.list, 2 + i))
    out = {}
    for part in PARTS:
        for x in range(SETS):
            pack = disc.person(number, part, x, file)
            pieces = len(P.parts_of(pack)) if pack else 0
            for k in range(1, pieces, 2):                                      # movement n is piece 2n, its script piece 2n + 1
                raw = P.piece(pack, k)
                words = P.script(raw) if raw else None
                if words:
                    out.setdefault('%d_%d_%d' % (file, part, x), {})[k // 2] = words
    return out


def main(folder):
    """reads all figures of data/moves and writes the one file"""
    names = [f.split('_')[0] for f in os.listdir(os.path.join(DATA, 'moves'))]
    files = sorted({int(n) for n in (f.split('.')[0] for f in names) if n.isdigit()})
    out = {}
    with ProcessPoolExecutor(6) as pool:
        for found in pool.map(scripts_of, files, chunksize=8):
            out.update(found)
    path = os.path.join(folder, 'orders', 'beside_moves.json')
    with open(path, 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    print('%d figures looked through, %d sets with %d scripts -> %s' % (len(files), len(out), sum(map(len, out.values())), path))


if __name__ == '__main__':
    if len(sys.argv) != 3 or sys.argv[1] != '--out' or not os.path.isdir(os.path.join(sys.argv[2], 'orders')):
        sys.exit('usage: export_beside_moves.py --out FOLDER   (FOLDER/orders must be there)')
    main(sys.argv[2])
