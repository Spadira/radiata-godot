"""export_fighter_feet.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
How creatures stand on the ground: whether they make steps, the kind of their shoes, whether they are silent, and the body that says how large
the rings, splashes and clouds round them are (Steps_Update). The same values export_people.py writes into scripts/bodies.json, which has people only.
  OUT/battle/feet.json   number of the creature -> {feet: [makes steps, kind of shoe, silent], kind, x, z, wide, deep, high, radius, talk}
Needs OUT/battle/creatures.json (export_battle.py) for the numbers."""
import argparse, collections, json, os
import export_people as P
from export_room import HERE


class Figure:
    """gives export_people.body the pieces of one figure out of its own file"""
    # image: the disc; n: number within its range; file: number of its file
    def __init__(self, image, n, file):
        self.image, self.n, self.file = image, n, file

    # a piece of this figure; the number asked for is passed over, because P.body asks as for people of the first range
    def person(self, _, part, which):
        return self.image.person(self.n, part, which, self.file)


# body and feet of all creatures into battle/feet.json
def main():
    p = argparse.ArgumentParser()
    p.add_argument('--disc', default=os.environ.get('RADIATA_DISC'))
    p.add_argument('--iso', default=os.environ.get('RADIATA_ISO'))
    p.add_argument('--out', default=os.path.join(HERE, 'data'))
    a = p.parse_args()
    image, out = P.Image(a.iso, a.disc), {}
    for who in sorted(map(int, json.load(open(a.out + '/battle/creatures.json', encoding='utf8')))):
        i, n, file = P.number(who)
        image.index = P.opened(P.piece(image.list, 2 + i))
        b = P.body(Figure(image, n, file), n)
        if b:
            out[who] = b
    with open(a.out + '/battle/feet.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    print('%d creatures, (steps, shoe, silent): %s' % (len(out), dict(collections.Counter(tuple(b['feet']) for b in out.values()))))
    print('with steps but without a body: %s' % [w for w, b in out.items() if b['feet'][0] and 'kind' not in b])


if __name__ == '__main__':
    main()
