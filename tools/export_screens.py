"""export_screens.py -- what the screens over the picture are made of, into data/flat/ (widgets.md, texts.md and drawing.md of radiata-decomp):
letters.png, letters.json    the game's own letters, 16 in a row, 32 dots each, how wide each is
icons.json                   which small picture of paper_24 belongs to a thing, and its palette
common, save, menu, screens .json    moving pictures: what is up everywhere (speech, questions, the hand), the page for saving, the big menu, all other windows
common_24_3.png ..           the sheets they are cut from, once for each way their colours are read; 'place' in the json says which sheet a piece lies on
paper_1f_24_3.png ..         sheets that several of them share
Run it after export_fight_show.py, with the same RADIATA_DISC, RADIATA_ISO and RADIATA_DECOMP. A minute."""
import json, os, struct
import numpy as np
from PIL import Image
import export_fight_show as F
import export_people as E
from export_fight_show import game, S, R, DATA

LETTERS, LISTS, PICTURES, COMMON, THINGS = 26, 5, 189, 190, 23                 # files as the game counts
# how bright and how full each of the sixteen steps of a letter is (Text_Palette, colours 32 to 39 and 48 to 55)
SHADES = 0, 0x46, 0x4b, 0x50, 0x55, 0x5a, 0x69, 0x78, 0x87, 0x96, 0xa5, 0xb4, 0xc3, 0xd2, 0xe2, 0xff
FULL = 0, 0, 0, 1, 3, 5, 0xb, 0xf, 0x14, 0x28, 0x32, 0x50, 0x64, 0x73, 0x80, 0x80
OWN_AT, OWN_ROOMS, OWN_PEOPLE = (416, 16), (0x91, 0x3df), (144, 200)             # texts with letters of their own, one for each: scene and script, rooms, people
PLACES = 11                                                                    # piece of the lists: at which sector each picture begins
PACKS = dict(save=3, menu=5, common=6, screens=8)                              # numbers in file 203
# texture places the pieces name, and what the pages put there (their OrderFiles): 'common' or the number of a picture
HOLDS = dict(common={0: 'common', 1: 'common'}, save={0: 0x1f, 1: 'common', 0x11: 0x1f, 0x12: 0x23}, menu={0: 0x1f, 1: 'common', 0xa: 0x1f, 0xb: 0x23, 0xc: 0x24, 0xd: 0x2b, 0xe: 0x2c, 0xf: 0x2d, 0x13: 0x2a},
             screens={0: 0x1f, 1: 'common', 0xe: 0x1f, 0x29: 0x23, 0x16: 0x29, 0x14: 0x28})
MAPS = {0x20: 0x35, 0x21: 0x36, 0x22: 0x37, 0x1d: 0x32, 0x1e: 0x33, 0x1f: 0x34, 0x1a: 0x38, 0x1b: 0x39, 0x1c: 0x3a, 0x24: 0x2e, 0x25: 0x2f}
WHOLE, FOUR = 0x1b, 0x14                                                       # one byte a dot, two dots a byte
ICONS = 0x24                                                                   # small pictures of things
MENU_FRAMES = 0x1f, 0x20, 0x21, 0x22                                           # the paper of the menu gets older with the hours played


# letters that only single texts bring along, dash, note and so on (export_people.OWN): [letter, its picture, its width]
def own_letters():
    d, found = E.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']), {}
    t = E.piece(d.list, 0)
    at = S('<%dI' % S('<H', t, 4)[0], t, 8)
    scene = E.opened(d.read(E.SCENES, at[OWN_AT[0]], (min(x for x in at if x > at[OWN_AT[0]]) - at[OWN_AT[0]]) * E.SECTOR))
    texts = [E.piece(E.opened(E.piece(scene, OWN_AT[1])), 1)]
    for room in OWN_ROOMS:
        n = E.file_of(room)
        texts.append(E.piece(E.opened(d.read(n, 0, d.at[n][1] * E.SECTOR)), 6))
    texts += [E.piece(d.person(n, E.EVENTS, 1), 1) for n in OWN_PEOPLE]
    for b in texts:
        for letter, dots, wide in E.own_letters(E.opened(b)).values():
            if letter:
                found.setdefault(letter, [letter, dots, wide])
    assert set(found) == set(E.OWN.values())
    return list(found.values())


# the letters as one white picture with opacity, and their list
def letters(D):
    P = {n: d for n, k, d in game.pieces(D.file(LETTERS))}
    sets = [P['2'], P['3']]
    wide, names = [P['22'], P['23']], []
    many = [len(P['10']) // 2, len(P['11']) // 2]
    k, more = 0, own_letters()
    out = np.zeros(((sum(many) + len(more) + 15) // 16 * 32, 512, 4), 'u1')
    out[..., :3] = 255
    for s in (0, 1, 2):
        table = P[('10', '11')[s]] if s < 2 else None
        for i in range(many[s] if s < 2 else len(more)):
            b = np.frombuffer(sets[s][512 * i:512 * i + 512] if s < 2 else more[i][1], 'u1')
            dots = np.stack([b & 15, b >> 4], 1).reshape(32, 32)
            y, x = k // 16 * 32, k % 16 * 32
            out[y:y + 32, x:x + 32, :3] = np.array(SHADES)[dots][..., None]
            out[y:y + 32, x:x + 32, 3] = np.minimum(np.array(FULL)[dots] * 2, 255)
            k += 1
            if s == 2:
                names.append([more[i][0], more[i][2]])
                continue
            u = ord(table[2 * i:2 * i + 2].decode('cp932', 'replace')[0])
            names.append([chr(u - 0xfee0) if 0xff01 <= u <= 0xff5e else {0x2019: "'", 0xffe5: '\\'}.get(u, chr(u)), wide[s][i] if i < len(wide[s]) else 32])
    Image.fromarray(out).save(DATA + '/flat/letters.png')
    json.dump(names, open(DATA + '/flat/letters.json', 'w', encoding='utf8', newline='\n'), ensure_ascii=False, separators=(',', ':'))
    return len(names)


def icons(D):
    """Thing -> [which small picture, its palette] (PartPicture_SetItem): the quality of a weapon or armour, 1 to 4, is the palette."""
    d = next(iter(game.pieces(D.file(THINGS))))[2]
    out = {}
    for n in range(1, len(d) // 28):
        b = d[28 * n:28 * n + 28]
        kind = b[0x14] >> 4
        quality = b[0x18] & 7 if kind == 1 else b[0x1a] >> 4 & 7 if kind == 2 else 0
        out[n] = [b[4] | b[5] << 8, quality if quality < 5 else 0]
    json.dump(out, open(DATA + '/flat/icons.json', 'w', newline='\n'), separators=(',', ':'))
    return len(out)


# picture n of the menus' file, unpacked
def picture(D, n):
    d = D.file(LISTS)
    p = next(p for i, _, p, _ in game.pack(d) if i == PLACES)
    b = D.file(PICTURES)[2048 * S('<I', d, p + 8 + 4 * n)[0]:]
    return F.opened(b)


# a sheet of paper with this palette, in colours; kind: how its dots are stored
def sheet(b, kind, palette):
    if kind == WHOLE:
        return R.picture(b, 0)
    if kind != FOUR:
        return F.sheet(b, kind, palette)
    (_, _, _, colours), (_, wide, high, raw) = R.uploads(b, 0)
    colours, i = np.frombuffer(colours, 'u1').reshape(-1, 4), np.arange(16)
    b = np.frombuffer(raw, 'u1').reshape(high, wide // 2)
    out = colours[(palette // 2 * 32 + palette % 2 * 8 + i % 8 + i // 8 * 16) % len(colours)][np.stack([b & 15, b >> 4], 2).reshape(high, wide)].copy()
    out[..., 3] = np.minimum(out[..., 3].astype(int) * 255 // 128, 255)
    return out


# letters, icons, moving pictures and the sheets they use
def main():
    D = game.Disc(os.environ['RADIATA_ISO'])
    made, sheets = {}, {}
    print(letters(D), 'letters,', icons(D), 'icons')
    common = F.opened(D.file(COMMON))
    open_ = lambda n: common if n == 'common' else sheets.setdefault(n, picture(D, n))
    wanted = {}
    for name, n in PACKS.items():
        pack = F.opened(F.block(D.file(F.MOVING), n))
        moves = {i: F.moving(pack, p) + [key] for i, (p, key) in F.kods(pack).items()}
        holds = HOLDS[name] | (MAPS if name in ('menu', 'screens') else {})
        json.dump(dict(moves, sheets={k: 'common' if v == 'common' else 'paper_%x' % v for k, v in holds.items()}), open('%s/flat/%s.json' % (DATA, name), 'w', newline='\n'), separators=(',', ':'))
        made[name] = len(moves)
        for m in moves.values():
            state = {}
            for _, all_ in m[3]:
                for piece, what in all_:
                    for kind, _, v in what:
                        if kind == 8:
                            place, form = v & 255, v >> 8 & 255
                            was = state.get(piece, (0, 0x2c, 0))
                            state[piece] = (was[0] if place == 255 else place, (was[1] if place == 255 else WHOLE) if form == 255 else form, v >> 20)
                            place, form, palette = state[piece]
                            if place in holds:
                                wanted.setdefault(holds[place], set()).add((form, palette))
    for n in MENU_FRAMES[1:]:
        wanted[n] = wanted[MENU_FRAMES[0]]
    wanted.setdefault(ICONS, set()).update((FOUR, p) for p in range(6))
    wanted['common'] |= {(0x24, p) for p in range(16)} | {(0x2c, p) for p in range(16)}
    count = 0
    for n, ways in wanted.items():
        for form, palette in ways:
            try:
                Image.fromarray(sheet(open_(n), form, palette)).save('%s/flat/%s_%x_%d.png' % (DATA, 'common' if n == 'common' else 'paper_%x' % n, form, palette))
                count += 1
            except (IndexError, ValueError, KeyError) as e:
                print('left out', n, form, palette, e)
    print(made, count, 'ways to read a sheet')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
