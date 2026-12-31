"""Whose name stands over a page of speech when it is not simply the speaker's: data/scripts/plates.json
{file below data: [[keys that lead to the line .., page, name]]}: name = text, '' = no name, number = which speaker of the line.
A command of the text puts the name plate up (14.e, MessageCmd_Plate): with the name of a speaker, with a line of the same file ("Trio", "Lucian", "Large Man"),
with three question marks, or it takes the plate away. Without the command the plate of the page before stays; a message begins without one. The name of figures from 305 on is never shown by itself
(TextWindow_FromPerson). Port: page_names.gd. --out: the folder with scripts/, whose texts are read and which gets plates.json. RADIATA_ISO and RADIATA_DISC as for the other tools."""
import json
import os
from multiprocessing import Pool

import export_people as P
import export_wild as W

PEOPLE = 0x131                                                   # so many persons have a record with a name
ALL = {}                                                         # one opened disc and its letters for each process


def disc():
    """The image and its letters, opened once in each process"""
    if not ALL:
        d = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
        ALL.update(d=d, of=P.letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR)))
    return ALL['d'], ALL['of']


def odd(lines, keys):
    """The pages of one text file whose plate is not the name of the one who speaks"""
    out = []
    for n, (speakers, pages) in lines.items():
        plate = None
        for i, page in enumerate(pages):
            plate = page.get('plate', plate)
            kind = plate[1] & 7 if plate and len(plate) > 1 else 0
            if kind & 3 == 2:
                name = lines[plate[3]][1][0]['text'] if len(plate) > 3 and plate[3] in lines else ''
            elif not kind & 3 or not 0 < plate[0] <= len(speakers):
                name = ''
            elif kind & 4:
                name = '???'
            elif PEOPLE <= speakers[plate[0] - 1] & 0xffff < 5000:         # the copy, in the upper half, has the name of the person
                name = ''
            elif plate[0] != page['who']:
                name = plate[0]
            else:
                continue
            if name or 0 < page['who'] <= len(speakers):         # without a speaker nothing is shown anyway
                out.append([*keys, str(n), i, name])
    return out


def scenes(n):
    """Scene file n"""
    d, of = disc()
    at = P.S('<%dI' % P.S('<H', P.piece(d.list, 0), 4)[0], P.piece(d.list, 0), 8)
    if n + 1 >= len(at) or at[n] == at[n + 1] or at[n] >= d.at[P.SCENES][1]:
        return 'scripts/scenes/%d.json' % n, []
    end = min([x for x in at if x > at[n]] + [d.at[P.SCENES][1]])
    b, out = P.opened(d.read(P.SCENES, at[n], (end - at[n]) * P.SECTOR)), []
    for i in range(len(P.parts_of(b))):
        p = P.opened(P.piece(b, i))
        if p:
            out += odd(P.text(P.opened(P.piece(p, 1)), of), [str(i), 'text'])
    return 'scripts/scenes/%d.json' % n, out


def room(n):
    """Piece 6 of a room's file"""
    d, of = disc()
    file = P.file_of(n)
    try:
        b = P.opened(P.piece(P.opened(d.read(file, 0, d.at[file][1] * P.SECTOR)), 6))
        return 'scripts/room_texts/%x.json' % n, odd(P.text(b, of), [])
    except Exception:                                            # a room that is only a stub
        return '', []


def person(n):
    """Every plan of a person of the day, or every behaviour of somebody of the other ranges"""
    d, of = disc()
    wild, out = n >= 1000, []
    if wild:
        d = W.Wild(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'], n)
    for k in range(64):
        b = d.person(d.n if wild else n, P.EVENTS, k)
        if b:
            out += odd(P.text(P.opened(P.piece(b, 1)), of), [str(k), 'text'])
    return 'scripts/%s/%d.json' % ('wild' if wild else 'people', n), out


if __name__ == '__main__':
    import argparse
    import told
    a = argparse.ArgumentParser()                                # an option it does not know ends it here
    a.add_argument('--out', default=P.HERE + '/data', help='folder that has scripts/ with the texts, and gets plates.json')
    folder = a.parse_args().out + '/scripts/'
    numbers = lambda sub, base=10: [int(f[:-5], base) for f in os.listdir(folder + sub) if f.endswith('.json')]
    with Pool(told.WORKERS) as pool:
        found = pool.map(scenes, numbers('scenes'), 4) + pool.map(room, numbers('room_texts', 16), 8) + pool.map(person, numbers('people') + numbers('wild'), 8)
    found = {name: pages for name, pages in found if pages}
    json.dump(found, open(folder + 'plates.json', 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    print(len(found), 'files,', sum(map(len, found.values())), 'pages,', sum(1 for x in found.values() for p in x if p[-1]), 'of them with another name')
