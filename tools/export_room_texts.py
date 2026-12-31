"""What the scripts of the rooms say (signs, locked doors, somebody in passing): piece 6 of each room's file.
data/scripts/room_texts/1f5.json: {line: [speakers, pages]} as in the files of the scenes; line 0 is the name of the room.
export_room_texts.py [--out FOLDER]   (instead of data)      RADIATA_ISO and RADIATA_DISC as for the other tools."""
import argparse
import json
import os

import export_people as P
import told

a = argparse.ArgumentParser()                            # an option it does not know ends it here, before anything is written
a.add_argument('--out', default=P.HERE + '/data')
a = a.parse_args()

iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
out = a.out + '/scripts/room_texts'
os.makedirs(out, exist_ok=True)
d = P.Image(iso, folder)
of = P.letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR))
rooms = lines = 0
for room in P.rooms_of_disc:                             # also those without scenery
    name, n = '%x' % room, P.file_of(room)
    if n not in d.at:
        continue
    try:
        b = P.opened(P.piece(P.opened(d.read(n, 0, d.at[n][1] * P.SECTOR)), 6))
    except Exception:                                    # a room that is only a stub
        continue
    found = P.text(b, of)
    if found:
        json.dump(found, open('%s/%s.json' % (out, name), 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
        rooms, lines = rooms + 1, lines + len(found)
print(rooms, 'rooms,', lines, 'lines')
told.tell()
