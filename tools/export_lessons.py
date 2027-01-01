"""data/scripts/lessons.json: what the book of lessons of window 17 says, from the texts of script 3 of scene 800:
[[caption, headline for each of the four kinds of weapon], [[what to do, column of the time, time] .. 20 for each kind]]
RADIATA_ISO and RADIATA_DISC as for the other tools."""
import json
import os
import re
import struct
import sys

import told

told.no_options()
import export_menu as M                                  # its disc.py is that of game_files, the next one's the one beside this file

own = sys.modules.pop('disc')
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_people as P

SCENE, SCRIPT, HEADS = 800, 3, 5
S = struct.unpack_from
d = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
all_ = P.piece(d.list, 0)
at = S('<%dI' % S('<H', all_, 4)[0], all_, 8)
end = min([x for x in at if x > at[SCENE]] + [d.at[P.SCENES][1]])
scene = P.opened(d.read(P.SCENES, at[SCENE], (end - at[SCENE]) * P.SECTOR))
text = P.opened(P.piece(P.opened(P.piece(scene, SCRIPT)), 1))
lines = [x[2] if x else '' for x in M.T.Texts(text, M.T.Letters(own.Disc(os.environ['RADIATA_ISO']))).lines]
out = []
for line in lines[HEADS:]:
    m = re.match(r'(.*)\{4\.0 (\w{4})\w{4}\}(.*)', line)
    out.append([m[1], S('<h', bytes.fromhex(m[2]))[0], m[3]] if m else [line, 0, ''])
json.dump([lines[:HEADS], out], open(P.HERE + '/data/scripts/lessons.json', 'w', encoding='utf8', newline='\n'), ensure_ascii=False, separators=(',', ':'))
print(len(out), 'lessons')
