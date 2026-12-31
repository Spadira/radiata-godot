"""export_move_hair.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
How strictly hair and cloth follow a movement while it plays (kinds 279 and 280 of a track, Motion_SetValues 002203f0), for every set of movements in OUT/moves:
  OUT/moves_hair.json      set (FILE_PART_NUMBER, or FILE = the usual movements in the figure's own file) -> movement -> node of the hair -> [form, before, after, keys]
0 = quite free, 1 = the movement alone. Files of figures in which every value is 0 are left out: their hair is free anyway. The others are whole, with the zeros,
for a value stays until the next movement gives another. Read by godot/port/moves.gd. Run it again when there are new movements."""
import glob
import json
import os
import re

import export_move_numbers as M
import export_walk as W

FOLLOWS = 279, 280


# the usual movements, which lie in the figure's own file (export_walk.py, figure)
def usual(a):
    """set FILE -> movement -> node -> track, for each data/moves/FILE.json"""
    out = {}
    for file in sorted(int(x[:-5]) for x in os.listdir(a.out + '/moves') if re.fullmatch(r'\d+\.json', x)):
        found, seen = {}, set()
        for p in sorted(glob.glob('%s/kods/%04d_*/*kods/_raw.bin' % (a.disc, file))):
            for number, b in W.pack(open(p, 'rb').read()).items():
                if number not in seen and W.motion(b):               # the first one with this number counts
                    seen.add(number)
                    held = M.numbers(b, FOLLOWS)
                    if held:
                        found[number] = held
        if found:
            out[str(file)] = found
    return out


# the file for hair and cloth
def main():
    a = M.told()
    out, kinds, missing = M.collect(a, FOLLOWS)
    out.update(usual(a))
    strict = lambda sets: sum(any(k[1] for t in held.values() for k in t[3]) for held in sets.values())      # movements with a value that is not 0
    some = {name.split('_')[0] for name, sets in out.items() if strict(sets)}
    out = {name: sets for name, sets in out.items() if name.split('_')[0] in some}
    json.dump(out, open(a.out + '/moves_hair.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d files of figures, %d sets, %d movements that lead hair;' % (len(some), len(out), sum(map(strict, out.values()))), kinds, 'not found', list(missing)[:9])


if __name__ == '__main__':
    main()
