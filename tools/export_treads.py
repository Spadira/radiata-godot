"""export_treads.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
What feet leave on the ground (figure 4014, file 2010 of the disc): prints, ripples, splashes, the ring round who stands in water, and fragments. Steps_Update of the game shows them.
  OUT/battle/mark_2010_1.json   its second body with set 5.2: 1 the ring, 2 a ripple, 3 a splash, 4 a print
  OUT/battle/mark_2010_2.json   its third body with set 5.3: 1 fragments
  OUT/battle/mark_2009.json     what is seen where a kick meets somebody or a wall (figure 4013, Kick_Show): its first body with set 5.1, movement 1
each {turn: which axes of a part follow the camera, moves: movement -> how solid and coloured each part is, set: the file of its movements,
always: {length: rounds, parts: node -> colour and opacity that go round and round beside every movement} or null}
  OUT/moves/2010_5_3.json       the movements of the third body; the others are there already (export_people.py)
  OUT/scripts/leaning.json      who tilts with sloping ground: animals, carts, large ones (bit 6 of +9 of the figure's values, Turner_Slope)
The dust itself is in OUT/particles/f_2010.json (export_particles.py)."""
import argparse, json, os
import disc
import export_fight_show as show
import export_people as E
import roomfile as R
from export_room import HERE

FEET = 4014
PEOPLE = 5000                                                  # numbers to try
KICK = 4013
BODIES = [(FEET, 1, 2), (FEET, 2, 3), (KICK, 0, 1)]              # figure, which of its bodies, its set of movements


def leaning(image):
    """numbers of all figures that tilt with the ground"""
    out, last = [], None
    for who in range(1, PEOPLE):
        try:
            i, n, file = E.number(who)
            if i != last:
                image.index, last = E.opened(E.piece(image.list, 2 + i)), i
            figure = next((b for b in (image.person(n, 0, k, file) for k in range(8)) if b), b'')
            v = E.opened(E.piece(figure, 0)) if figure else b''
        except Exception:                                     # no figure has this number
            continue
        if v[:4] == b'RCAD' and v[9] >> 6 & 1:
            out.append(who)
    return out


# who leans with the ground, and the figures that stay on the ground behind feet
def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    who = leaning(E.Image(a.iso, a.disc))
    with open(a.out + '/scripts/leaning.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(who, f)
    print('%d figures lean with the ground' % len(who))
    i, n, file = E.number(FEET)
    if not os.path.exists('%s/moves/%d_5_3.json' % (a.out, file)):
        E.cast((FEET, [(5, 3)], a.iso, a.disc, a.out))
    image = E.Image(a.iso, a.disc)
    for figure, body, number in BODIES:
        i, n, file = E.number(figure)
        image.index = E.opened(E.piece(image.list, 2 + i))
        b = disc.outfits(a.iso, disc.sectors(a.disc)[file])[body]
        o = next(o for o, t, _ in R.chunks(b) if t == 'FSS')
        turn = {k: b[o + x['at'] + 0x1c] >> 4 & 7 for k, x in enumerate(R.nodes(b, o))}
        b, moves = image.person(n, 5, number, file), {}
        for k in range(0, len(E.parts_of(b)), 2):
            if E.piece(b, k):
                script = E.piece(b, k + 1)
                moves[k // 2] = dict(parts=show.shown(E.piece(b, k)), noises=show.noises(E.script(script)) if script else [])
        # what such a figure does all the time beside its movements (part 6): the two rings glow up and down in 31 rounds. It wins over the movement
        own = image.person(n, 6, number, file)
        own = E.piece(own, 2) if own else b''
        always = {}
        if own:
            for node, x in show.shown(own).items():
                x.pop('solid', None)                             # the movement says that one
                if 'clear' in x:
                    always[node] = x
        with open('%s/battle/mark_%s.json' % (a.out, '%d_%d' % (file, body) if body else file), 'w', encoding='utf8', newline='\n') as f:
            json.dump(dict(turn={k: v for k, v in turn.items() if v}, moves=moves, set='%d_5_%d' % (file, number), always=dict(length=show.W.motion(own)['length'], parts=always) if always else None), f, ensure_ascii=False, separators=(',', ':'))
        print('file %d, body %d: movements %s, turned to the camera %s' % (file, body, sorted(moves), {k: v for k, v in turn.items() if v}))


if __name__ == '__main__':
    main()
