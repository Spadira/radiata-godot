"""export_trade.py -- prices, books, abilities and links for the port's shops and menu: data/scripts/trade.json
things      number -> [price, what one gets for it, its word (record: music; book: command; weapon: points and kind), model of who wears it]
abilities   number -> [effect, value on level 1 to 5], names of effects in docs/effects.md of radiata-decomp      about   number -> what is said of it
points      kind of weapon -> what each of Jack's twelve attacks costs of the weapon's points, 255 = he cannot
links       number -> [name, what is said of it]      shop   the texts of shops and boxes      whom   person -> [race, gender, what is said of them]
books       number of the thing -> its pages          said   thing -> the longer text about it
Needs RADIATA_ISO, and radiata-decomp beside this folder (RADIATA_DECOMP)."""
import json, os, struct, sys
import export_menu as M
T = M.T
FIRST_BOOK, BOOK_TEXTS = 0x2a1, 20                                              # MenuItemUse_Step: text of a book = its number - 2a1
THINGS = 23                                                                    # file of the table


# all of it, see above
def main():
    disc = T.disc.Disc(os.environ['RADIATA_ISO'])
    letters = T.Letters(disc)
    first = lambda n: next(iter(T.disc.pieces(disc.file(n))))[2]
    t = first(THINGS)
    out = dict(things={}, abilities={}, about={}, points={}, links={}, whom={}, books={}, said={})
    kinds = {}
    for n in range(len(t) // 28):
        r = t[28 * n:28 * n + 28]
        model, price, gets, kind, word = struct.unpack_from('<H10xIIB3xH', r)
        kinds[n] = kind >> 4
        if kind >> 4:
            out['things'][n] = [price, gets, word, model]
    texts = {name: M.lines(d, letters) for name, d in T.texts(disc, M.MENUS, letters)}
    out['shop'] = texts['17/0']
    people = texts['70/0']
    for who in range(1, len(people) // 3):
        if any(people[3 * who:3 * who + 3]):
            out['whom'][who] = people[3 * who:3 * who + 3]
    for n, kind in kinds.items():
        pages = [x for x in texts.get('%d/0' % (n - FIRST_BOOK + BOOK_TEXTS), []) if x]
        if kind == 4 and pages:
            out['books'][n] = pages
    texts = {name: M.lines(d, letters) for name, d in T.texts(disc, M.FIGHT, letters)}
    out['about'] = {i + 1: s for i, s in enumerate(texts['6']) if s}
    out['links'] = {i + 1: [s, texts['8'][i]] for i, s in enumerate(texts['7']) if s}
    out['said'] = {i: s for i, s in enumerate(texts['10']) if s}
    pack = next(d for name, _, d in T.disc.pieces(disc.file(M.FIGHT)) if name == '11')
    at = pack.index(struct.pack('<6i', 26, 3, 6, 10, 15, 20))                    # Strength Plus is number 1
    for i in range(39):
        w = struct.unpack_from('<I5i', pack, at + 24 * i)
        out['abilities'][i + 1] = [w[0]] + (list(struct.unpack_from('<5f', pack, at + 24 * i + 4)) if w[0] == 63 else list(w[1:]))
    p = -1
    while (p := pack.find(b'0FDC', p + 1)) >= 0:                                  # attacks each can do, by kind of figure and weapon
        q = p + 16
        for _ in range(struct.unpack_from('<I', pack, p + 8)[0]):
            who, a, b, sort = struct.unpack_from('<HBBB', pack, q)
            if who == 1 and a == b == 0:
                out['points'][sort] = list(pack[q + 10:q + 22])
            q += struct.unpack_from('<H', pack, q + 0x16)[0]
    path = os.path.normpath(os.path.join(M.HERE, '..', 'data', 'scripts', 'trade.json'))
    with open(path, 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    print(path, {k: len(v) for k, v in out.items()})


if __name__ == '__main__':
    import told
    told.no_options()
    main()
