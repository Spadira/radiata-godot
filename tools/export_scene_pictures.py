"""export_scene_pictures.py -- what story scenes put over their picture:
data/flat/scene_KIND_NUMBER.png    pictures scripts load (command 60): kind and number as in the command
data/flat/scene_moves_N.json       moving pictures they start (61, 64), as in flat/fight.json
Run it after export_screens.py, with the same RADIATA_DISC and RADIATA_ISO. The films are export_movies.py's."""
import glob, json, os
from PIL import Image
import export_fight_show as F
import export_people as P
import export_screens as E
from export_fight_show import game, S, R, DATA

FIRST = 189                                                                    # pictures of kind K lie in file 189 + K
LISTED = {1: E.PLACES, 10: 21}                                                 # and their sectors in this list of file 5


def orders(op):
    """(bits, words) of every command of this number in the scenes; read command by command, since the last one of a step lacks the top bit"""
    for f in glob.glob(DATA + '/scripts/scenes/*.json'):
        for s in json.load(open(f, encoding='utf8')).values():
            for op_, bits, words in P.commands([int(x) for x in s.get('', [])]):
                if op_ == op:
                    yield bits, words


def wanted():
    """[(kind, number)] of the pictures the scenes load"""
    return sorted({(w[0] >> 16, w[0] & 0xffff) for _, w in orders(0x60) if w and 0 < w[0] & 0xffff < 200 and w[0] >> 16 in LISTED})


def ordered():
    """numbers of the moving pictures the scenes order"""
    return sorted({w[0] & 0xffff for _, w in orders(0x61) if w and 0 < w[0] & 0xffff < 100})


def places(D):
    """for every kind the list with the sectors of its pictures"""
    d = D.file(E.LISTS)
    return {i: (d, p, n) for i, _, p, n in game.pack(d)}


# pictures, moving pictures, their sheets
def main():
    D = game.Disc(os.environ['RADIATA_ISO'])
    lists = places(D)
    done = 0
    for kind, n in wanted():
        d, p, _ = lists[LISTED[kind]]
        b = D.file(FIRST + kind)[2048 * S('<I', d, p + 8 + 4 * n)[0]:]
        b = F.opened(b)
        try:
            img = R.picture(b, 0) if b[:3] == b'FIS' else None
        except IndexError:                                                     # a sheet with many small palettes
            img = None
        if img is None:
            print('left out', kind, n)
            continue
        Image.fromarray(img).save('%s/flat/scene_%d_%d.png' % (DATA, kind, n))
        done += 1
    print(done, 'pictures')
    ways = set()                                                               # how the pieces of moving pictures read their colours
    for n in ordered():
        pack = F.opened(F.block(D.file(F.MOVING), n))
        json.dump({k: F.moving(pack, q) + [key] for k, (q, key) in F.kods(pack).items()}, open('%s/flat/scene_moves_%d.json' % (DATA, n), 'w', newline='\n'), separators=(',', ':'))
        ways |= {(v >> 8 & 255, v >> 20) for q, _ in F.kods(pack).values() for _, all_ in F.moving(pack, q)[3] for _, what in all_ for kind, _, v in what if kind == 8 and v >> 8 & 255 in (0x24, 0x2c)}
    d, p, _ = lists[LISTED[1]]
    b = F.opened(D.file(FIRST + 1)[2048 * S('<I', d, p + 8 + 4)[0]:])          # the one picture they are cut from
    for kind, palette in ways:
        Image.fromarray(F.sheet(b, kind, palette)).save('%s/flat/scene_1_1_%x_%d.png' % (DATA, kind, palette))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
