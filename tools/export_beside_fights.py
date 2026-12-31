"""export_beside_fights.py [--out FOLDER]
What the scripts of fighters order beside a fight, small things no other tool reads:
OUT/battle/beside_fights.json
  poses  set of movements after a fight "F_4_N" -> 5 (won) or 7 (lost) -> [[time in 1/60 s, "to", time the movement is set to] or [time, "face", its two words]]:
         commands 24 and 34 of the script beside the pose; most go back to an earlier time without end
  hides  set of movements in a fight "F_3_N" -> movement -> [parts of the figure that are gone once it is left, however that happens]: food and stones in a hand (command 32 behind the label of the end)
  cloaks file of a fighter -> {wait: [least, more] pictures of 1/30 s between two of them, by chance, looks: [length in 1/60 s, node -> tracks as in own_moves.json] each}:
         lasting movements his own script lays over him in turn, without end (script 3 of set 20): a second skin that shows what is behind them comes and goes
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools."""
import argparse, os, struct
import disc
import export_missiles as M
import export_own as O
import export_own_effects as E
import export_people as P
import roomfile as R
from export_room import HERE, write

FIGHT, AFTER = 3, 4                                                            # kinds of sets: movements in a fight, and those behind it
WON, LOST = 5, 7                                                               # movements of the second kind
SETS = 9                                                                       # a fighter has fewer of each kind
TIME, FACE, LOOK = 0x24, 0x34, 0x32                                            # commands
SETS_TIME = 4                                                                  # kind of the first: the time of the movement
NAMED = 2                                                                      # bits of the last: a part by its name
WHOLE = 0x20000                                                                # and what it changes: how solid the part is
OWN, LATER = 20, 3                                                             # set of a fighter's own scripts for fights, and the one that runs all the time
NUMBER, BY_CHANCE, MORE, LASTING = 0x14, 0xf15, 0xf11, 0x23                    # its commands: a value (one by chance, one added), a lasting movement


def pose(w):
    """rows of the script beside a pose"""
    out = []
    for t, op, bits, a in M.rows(w):
        if t == 'end':
            break
        if op == TIME and a[0] == SETS_TIME:
            out.append([t or 0, 'to', struct.unpack('<f', struct.pack('<I', a[1]))[0]])
        elif op == FACE:
            out.append([t or 0, 'face', a[0], a[1]])
    return out


def hidden(w):
    """names of the parts the end of a script makes invisible"""
    return [E.name(a[2:6]) for t, op, bits, a in M.rows(w) if t == 'end' and op == LOOK and bits & 7 == NAMED and a[0] & 0x7ffff == WHOLE and not a[6]]


def in_turn(w):
    """(least, more, [numbers of lasting movements]) if the script lays them over one after the other with waits by chance, else None"""
    waits, looks = {}, []
    for op, bits, a in P.commands(w):
        if op == NUMBER and a[0] in (BY_CHANCE, MORE):
            waits[a[0]] = a[2]
        elif op == LASTING and E.lasting(bits, a):
            looks.append(E.lasting(bits, a))
    return (waits[MORE], waits[BY_CHANCE], looks) if len(waits) == 2 and len(looks) == 2 else None


# all of it, into battle/beside_fights.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/data')
    out = a.parse_args().out
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places = P.Image(iso, folder), disc.sectors(folder)
    found = dict(poses={}, hides={}, cloaks={})
    for who in E.FOR_WHOM:
        try:
            i, n, file = P.number(who)
        except TypeError:                                                      # no such person
            continue
        image.index = P.opened(P.piece(image.list, 2 + i))
        for x in range(1, SETS):
            for kind, list_, reads in ((AFTER, 'poses', pose), (FIGHT, 'hides', hidden)):
                b = image.person(n, kind, x, file)
                for k in range(1, len(P.parts_of(b)) if b else 0, 2):
                    w = P.script(P.piece(b, k)) if kind == FIGHT or k // 2 in (WON, LOST) else None
                    rows = reads(w) if w else []
                    if rows:
                        found[list_].setdefault('%d_%d_%d' % (file, kind, x), {})[str(k // 2)] = rows
        turn = in_turn(P.scripts(P.piece(image.person(n, P.EVENTS, OWN, file), 2)).get(LATER, [0, 0, 0]))
        if turn:
            g = disc.outfits(iso, places[file])[0]
            ns = R.nodes(g, next(o for o, t, _ in R.chunks(g) if t == 'FSS'))
            b = image.person(n, O.OWN, 1, file)
            found['cloaks'][str(file)] = dict(wait=turn[:2], looks=[O.tracks(P.piece(b, 2 * k), ns, O.SEEN, R.tints(g, ns)) for k in turn[2]])
    os.makedirs(out + '/battle', exist_ok=True)
    write(out + '/battle/beside_fights.json', found)
    print('%d sets with poses, %d with parts that go, %d fighters that hide in turn' % tuple(len(x) for x in found.values()))


if __name__ == '__main__':
    main()
