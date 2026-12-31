"""export_miracle_names.py [--out FOLDER]
The title a miracle shows across the picture. The priest's script makes figure 104f (hex) at the origin, half turned, starts its movement 4 and lays a second
movement from place 8 of its sets over it; that one shifts the picture of all names, so that the name of this miracle is seen. Links do the same with place 7 (export_signs.py).
  data/battle/miracle_names.json    priest -> number of the script -> [u, v]: the shift, in widths and heights
Needs RADIATA_DISC and RADIATA_ISO, data/scripts/people of export_people.py and data/battle/miracles.json of export_miracles.py. port/miracle.gd reads it."""
import json, os, sys

import disc
import export_missiles as M
import export_own as O
import export_people as P
import roomfile as R
from export_miracles import FIGHT

TITLE = 0x104f
NAMES = 8                                                                      # place of the movements that choose the name


def shifts(iso, folder):
    """number of a movement in place 8 -> how far it shifts the picture of the names"""
    image = P.Image(iso, folder)
    i, n, file = P.number(TITLE)
    image.index = P.opened(P.piece(image.list, 2 + i))
    body = disc.outfits(iso, disc.sectors(folder)[file])[0]
    nodes = R.nodes(body, next(o for o, t, _ in R.chunks(body) if t == 'FSS'))
    own, out = image.person(n, O.OWN, 1, file), {}
    for k in range(0, len(P.parts_of(own)), 2):
        one = P.piece(own, k)
        found = O.tracks(one, nodes)[1] if one else {}
        if 'logo_name' in found:
            at = [0.0, 0.0]
            for t in found['logo_name']:
                at[t[1]] = t[5][0][1]
            out[k // 2] = at
    return out


def chosen(w):
    """which movement of place 8 a priest's script lays over the title, 0 = none"""
    title = False
    for _, op, bits, a in M.rows(w):
        if op == 0x20 and a:
            title = a[0] & 0xffff == TITLE
        elif op == 0x23 and title and len(a) > 2 and a[2] >> 24 == NAMES:
            return a[2] & 0x3ffff
    return 0


# every miracle of miracles.json
def main():
    out = sys.argv[sys.argv.index('--out') + 1] if '--out' in sys.argv else M.DATA
    at, names, odd = shifts(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']), {}, 0
    with open(M.DATA + '/battle/miracles.json', encoding='utf8') as f:
        people = json.load(f)['people']
    for who in people:
        with open('%s/scripts/people/%s.json' % (M.DATA, who)) as f:
            own = json.load(f)[FIGHT]['2']
        for script in people[who]:
            n = chosen(own[script])
            if n in at:
                names.setdefault(who, {})[script] = at[n]
            else:
                odd += 1
                print('priest %s, script %s: no name (%d)' % (who, script, n))
    os.makedirs(out + '/battle', exist_ok=True)
    with open(out + '/battle/miracle_names.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(names, f, separators=(',', ':'))
    print('%d titles of %d priests, %d without a name' % (sum(len(x) for x in names.values()), len(names), odd))


if __name__ == '__main__':
    main()
