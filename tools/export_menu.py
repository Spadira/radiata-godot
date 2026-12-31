"""export_menu.py -- the texts of the menu, of the page for saving and of the title for the port: data/scripts/menu.json
captions    the menu (Equipment, Items, ..)        settings   its settings             save     the page for saving and loading
things      number of a thing -> what is said of it   abilities   number -> its name     rooms    room (hex) -> name of the place
beds        the places one can sleep in, as the list of saved games names them, by variable 60 (a small text file inside the program)
Needs RADIATA_ISO, and radiata-decomp beside this folder (RADIATA_DECOMP)."""
import json, os, re, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.environ.get('RADIATA_DECOMP') or os.path.join(HERE, '..', '..', 'radiata-decomp'), 'tools', 'py'))
import texts as T

MENUS, FIGHT, FIRST_ROOM, PROGRAM = 204, 206, 206, 28                                        # files as the game counts


def plain(s):
    """without what only places letters or colours them"""
    return re.sub(r'\{[^}]*\}', '', s).strip()


# all lines of a piece of texts; one that cannot be read is empty
def lines(d, letters):
    try:
        return [plain(l[2]) if l else '' for l in T.Texts(d, letters).lines]
    except (ValueError, struct.error):
        return []


# the names of the places to sleep: the only packed text in the part of the program that runs in the field
def beds(disc, letters):
    for _, _, d in T.disc.pieces(disc.file(PROGRAM)):
        at = d.find(b'SLZ\2')
        while at >= 0:
            text = T.disc.unpack(d[at:])
            if text[:4] == b'RMF1':
                return lines(text, letters)
            at = d.find(b'SLZ\2', at + 1)
    raise SystemExit('export_menu.py: no names of the places to sleep in file %d' % PROGRAM)


# menus, abilities and the names of the rooms
def main():
    disc = T.disc.Disc(os.environ['RADIATA_ISO'])
    letters = T.Letters(disc)
    menus = {name: lines(d, letters) for name, d in T.texts(disc, MENUS, letters) if name in ('3/0', '13/0', '14/0', '19/0')}
    out = dict(captions=menus['14/0'], settings=menus['19/0'], save=menus['13/0'], things={i: s for i, s in enumerate(menus['3/0']) if s}, abilities={}, rooms={}, beds=beds(disc, letters))
    for name, d in T.texts(disc, FIGHT, letters):
        if name == '5':
            out['abilities'] = {i + 1: s for i, s in enumerate(lines(d, letters)) if s}
    for n in disc.numbers():
        if FIRST_ROOM < n < FIRST_ROOM + 1000:
            for name, d in T.texts(disc, n, letters):
                if name == '6':
                    said = lines(d, letters)
                    if said and said[0]:
                        out['rooms']['%x' % (n - FIRST_ROOM)] = re.sub(r'\s+', ' ', said[0])
    path = os.path.normpath(os.path.join(HERE, '..', 'data', 'scripts', 'menu.json'))
    with open(path, 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    print(path, {k: len(v) for k, v in out.items()})


if __name__ == '__main__':
    import told
    told.no_options()
    main()
