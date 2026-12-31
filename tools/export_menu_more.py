"""export_menu_more.py -- the rest the pages of the menu need: data/scripts/menu_more.json
rank      number of a thing -> its place in the order SELECT sorts by (entry 9 of the menu's pack)
places    link -> for each of the four of the party [first flag, how many flags]: where that one stands in the link, 0 to 3, 7 = nowhere
picture   number of a thing -> which large picture shows it
and data/flat/thing_1.png and so on, those large pictures; 4 stands for all commands.
Needs RADIATA_DISC, RADIATA_ISO and RADIATA_DECOMP. A minute."""
import json, os, struct
from PIL import Image
import export_screens as X

THINGS, TEXTS = 23, 206                                                        # files as the game counts
LARGE, WHERE = 191, 13                                                         # file with the large pictures; piece of the lists that says at which sector each begins
PROGRAM, BASE = 2, 0x1a2380                                                    # the part of the program that is always there
PLACES, LINKS = 0x3726b0, 10                                                   # LinkPlaces_Flags


# all of it, see above
def main():
    D = X.game.Disc(os.environ['RADIATA_ISO'])
    order = next(b for n, _, b in X.game.pieces(D.file(TEXTS)) if n == '9')
    things = next(iter(X.game.pieces(D.file(THINGS))))[2]
    out = dict(rank=list(struct.unpack('<%dH' % (len(order) // 2), order)), places={}, picture={n: struct.unpack_from('<H', things, 28 * n + 2)[0] for n in range(1, len(things) // 28)})
    table = X.game.unpack(D.file(PROGRAM))[PLACES - BASE:]
    for k in range(LINKS):
        w = struct.unpack_from('<8H', table, 16 * k)
        out['places'][k + 1] = [[w[2 * i], w[2 * i + 1]] for i in range(4)]
    lists, b = D.file(X.LISTS), D.file(LARGE)
    p, size = next((p, n) for i, _, p, n in X.game.pack(lists) if i == WHERE)
    at, count = X.S('<%dI' % (size // 4 - 2), lists, p + 8), 0
    for n in sorted(set(out['picture'].values()) | {4}):
        if 0 < n < len(at) and at[n] * 2048 < len(b):
            try:
                Image.fromarray(X.R.picture(X.F.opened(b[at[n] * 2048:]), 0)).save(X.DATA + '/flat/thing_%d.png' % n)
                count += 1
            except Exception as e:
                print('left out', n, e)
    json.dump(out, open(X.DATA + '/scripts/menu_more.json', 'w', newline='\n'), separators=(',', ':'))
    print(count, 'large pictures,', len(out['places']), 'links')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
