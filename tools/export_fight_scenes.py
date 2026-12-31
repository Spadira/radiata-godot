"""export_fight_scenes.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
The scene scripts that run beside a fight (file 187 of the disc), into a new file:
  OUT/battle/scenes.json        number of the scene (command 16; 0 is taken for 1) -> script -> {"": its words, "text": its lines}
1 is every usual fight and its script 10 the game over, 2 the practice fights, 5 to 7 the three lessons of the story.
  OUT/battle/mark_2171.json     the big words "Game Over" (figure 4175), one entry as in battle/marks.json: how solid and coloured each part is
  OUT/battle/mark_2170.json     the same for the time left in a practice fight (figure 4174, window 15); its movement goes to OUT/moves/2170_5_1.json
  OUT/battle/mark_2133.json     the same for the mark under whom an order is about (figure 4137), when somebody else than the player leads the party
Also the movements they name and that are not there yet, into OUT/moves."""
import argparse, json, os
import export_people as E
from export_room import HERE

FIGHTS = 186                                                     # the file, as the unpacker counts
PLACES = 9                                                       # of the lists of file 5
LETTERS = 4175
CLOCK = 4174
ORDER = 4137


# a figure that hangs before the camera, the large words or the clock: how its parts turn to the camera, and its movements
def letters(iso, folder, out, who=LETTERS):
    import disc, export_fight_show as show, roomfile as R
    image, places = E.Image(iso, folder), disc.sectors(folder)
    i, n, file = E.number(who)
    b = disc.outfits(iso, places[file])[0]
    o = next(o for o, t, _ in R.chunks(b) if t == 'FSS')
    turn = {k: b[o + x['at'] + 0x1c] >> 4 & 7 for k, x in enumerate(R.nodes(b, o))}
    image.index = E.opened(E.piece(image.list, 2 + i))
    b = image.person(n, 5, 1, file)
    moves = {k // 2: dict(parts=show.shown(E.piece(b, k)), noises=show.noises(E.script(E.piece(b, k + 1)))) for k in range(0, len(E.parts_of(b)), 2) if E.piece(b, k)}
    json.dump(dict(turn={k: v for k, v in turn.items() if v}, moves=moves), open('%s/battle/mark_%s.json' % (out, file), 'w', newline='\n'), separators=(',', ':'))
    return file, sorted(moves)


# every scene file of fights, with the movements its scripts ask for
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    print('letters', letters(a.iso, a.disc, a.out))
    print('clock', letters(a.iso, a.disc, a.out, CLOCK), E.cast((CLOCK, [(5, 1)], a.iso, a.disc, a.out)))
    print('mark of an order', letters(a.iso, a.disc, a.out, ORDER), E.cast((ORDER, [(5, 1)], a.iso, a.disc, a.out)))
    d = E.Image(a.iso, a.disc)
    of = E.letters(d.read(E.LETTERS, 0, d.at[E.LETTERS][1] * E.SECTOR))
    _, at = E.raw(E.piece(d.list, PLACES))
    size = d.at[FIGHTS][1]
    out, roles = {}, {}
    for n, first in enumerate(at):
        if first >= size or n + 1 < len(at) and at[n + 1] == first:
            continue
        end = min([x for x in at if x > first] + [size])
        b, found = d.read(FIGHTS, first, (end - first) * E.SECTOR), {}
        for i in range(len(E.parts_of(b))):
            p = E.opened(E.piece(b, i))
            w = E.script(E.piece(p, 0)) if p else None
            if w:
                found[i] = {'': w, 'text': E.text(E.opened(E.piece(p, 1)), of)}
                for who, sets in E.ordered(w).items():
                    roles.setdefault(who, set()).update(sets)
        if found:
            out[n] = found
    json.dump(out, open(a.out + '/battle/scenes.json', 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    print({n: (sorted(x), sum(len(s['text']) for s in x.values())) for n, x in out.items()})
    for who, sets in roles.items():
        new = [x for x in sorted(sets) if not os.path.exists('%s/moves/%d_%d_%d.json' % (a.out, E.number(who)[2], *x))]
        print(who, sorted(sets), E.cast((who, new, a.iso, a.disc, a.out)) if new else 'is there')


if __name__ == '__main__':
    main()
