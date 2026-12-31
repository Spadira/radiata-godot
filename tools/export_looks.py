"""export_looks.py [--out FOLDER]
How the figures an attack sends off or shows look otherwise than their files have them: a colour their maker gives them (command 32) and a movement laid over the one that runs
(command 23 with bits 6-7, Player_StartSecond), most of which only colour the figure: the same ball is orange, violet or red, the same beam has four colours.
OUT/battle/looks.json
  laid    file of a figure -> number of a movement of its own (part 6 of its file) -> [length in 1/60 s, node -> tracks as in own_moves.json]
  sent    set of movements "F_3_N" -> movement -> place of the row in `sent` of missiles.json -> look
  shown   the same for the rows of shown.json
  bursts  figure -> script of its own -> place in `burst` of missiles.json -> look
  own     figure -> script of its own -> look it gives itself when it begins
look: own [r, g, b] its own colour: a movement that names a colour for a part takes it back; extra [r, g, b, opacity] multiplied with whatever it has; over the movement laid over
Orders for movements a figure does not have are printed and left out: Motions_FindPlace finds nothing then, and the original shows nothing either.
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools, and battle/moves, missiles.json and shown.json."""
import argparse, glob, json, os
import disc
import export_missiles as M
import export_own as O
import export_people as P
import export_shown as S
import roomfile as R
from export_room import HERE, write

OWN = 8                                                                        # place of a figure's own movements, as command 23 counts
ACTOR, MOTION, COLOUR, FIGHTER = 0x20, 0x23, 0x32, 0xd0


def looks(w):
    """[figure, look] of each missile a script makes, in the order of missiles.json"""
    out, one = [], None
    for _, op, bits, a in M.rows(w):
        if op == ACTOR and bits & 1 and a:
            one = [a[0] & 0xffff, {}, False] if 4000 < a[0] & 0xffff < 5000 else None
            out += [one] if one else []
        elif not one or not bits & 1 or len(a) < 3:
            continue
        elif op == FIGHTER and 'missile' in M.fighter(bits, a[1:]):
            one[2] = True
        elif op == COLOUR and a[0] == M.LAST:
            one[1].update(M.tone(bits, a[1:]) or {})
        elif op == MOTION and bits >> 6 and a[0] == M.LAST:
            one[1]['over'] = [a[2] >> 24, a[2] & 0xffffff]
    return [o[:2] for o in out if o[2]]


def himself(w):
    """the look the script of a figure gives the figure itself before it first waits"""
    for _, op, bits, a in M.rows(w):
        if op == 0x0f:
            break
        if op == MOTION and bits >> 6 and not bits & 1 and a[1] >> 24 == OWN:
            return dict(over=[OWN, a[1] & 0xffffff])
    return {}


class Laid:
    """the movements figures have of their own, read when somebody asks for one"""

    def __init__(self, iso, folder):
        self.iso, self.image, self.places, self.of = iso, P.Image(iso, folder), disc.sectors(folder), {}

    def has(self, figure):
        """(file, number -> [length, tracks])"""
        if figure not in self.of:
            i, n, file = P.number(figure)
            self.image.index = P.opened(P.piece(self.image.list, 2 + i))
            b, out = self.image.person(n, O.OWN, 1, file), {}
            body = disc.outfits(self.iso, self.places[file])[0]
            ns = R.nodes(body, next(o for o, t, _ in R.chunks(body) if t == 'FSS'))
            for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                if P.piece(b, k):
                    out[k // 2] = list(O.tracks(P.piece(b, k), ns, O.SEEN, R.tints(body, ns)))
            self.of[figure] = str(file), out
        return self.of[figure]


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    have = Laid(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    out = dict(laid={}, sent={}, shown={}, bursts={}, own={})

    # puts one look into its place, with the movement it names
    def keep(what, name, k, i, figure, look):
        if 'over' in look:
            at, n = look['over']
            file, mine = have.has(figure)
            if at != OWN or n not in mine:
                print('%s %s %s: figure %d has no movement %d in place %d' % (what, name, k, figure, n, at))
                look = {x: y for x, y in look.items() if x != 'over'}
            else:
                look['over'] = n
                out['laid'].setdefault(file, {})[str(n)] = mine[n]
        if look:
            to = out[what].setdefault(name, {})
            if i is None:
                to[k] = look
            else:
                to.setdefault(k, {})[str(i)] = look

    known = json.load(open(HERE + '/data/battle/missiles.json', encoding='utf8'))
    for f in sorted(glob.glob(HERE + '/data/battle/moves/*_3_*.json')):
        name = os.path.basename(f)[:-5]
        for k, w in json.load(open(f, encoding='utf8')).items():
            sent = looks(w)
            rows = known['sent'].get(name, {}).get(k, [])
            assert [r['figure'] for r in rows] == [x[0] for x in sent], (name, k)
            for i, (figure, look) in enumerate(sent):
                keep('sent', name, k, i, figure, look)
            tones = []
            rows = S.shown(w, tones)[0]
            for one, look in tones:
                i = next((i for i, r in enumerate(rows) if r is one), -1)
                if i >= 0:
                    keep('shown', name, k, i, one['figure'], look)
    for who in sorted({int(x) for x in known['figures']} | {4134}):              # 4134: the helper of Black Magic Song (helpers.gd)
        i, n, file = P.number(who)
        have.image.index = P.opened(P.piece(have.image.list, 2 + i))
        for s, w in P.scripts(P.piece(have.image.person(n, M.EVENTS, 1, file), 2)).items():
            keep('own', str(who), s, None, who, himself(w))
            left = M.flight(w)['burst']
            sent = looks(w)
            if any(x[1] for x in sent):
                assert [b['figure'] for b in left] == [x[0] for x in sent], (who, s)
                for i, (figure, look) in enumerate(sent):
                    keep('bursts', str(who), s, i, figure, look)
    have.has(4134)
    out['laid'].setdefault(have.of[4134][0], {}).update({str(n): m for n, m in have.of[4134][1].items()})      # the second for its way back
    write(a.out + '/battle/looks.json', out)
    print({k: sum(len(y) if k in ('sent', 'shown', 'bursts') else 1 for x in v.values() for y in x.values()) for k, v in out.items()})


if __name__ == '__main__':
    main()
