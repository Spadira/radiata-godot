"""export_place_tilts.py [--disc FOLDER] [--out FOLDER]
Numbered places of rooms that are not level: the file has three angles for each (Room_GetPlace 002735b0), walk.json only the one round the upright axis.
  OUT/place_tilts.json        room -> place -> [angle round x, angle round z], degrees; only those with 3 of the file's 4096 parts of a turn or more, the rest is rounding
Changes no file that is there. Used by godot/port/ground.gd: slanting ladders have such places at both ends. Checked by: godot/port/tilt_check.gd."""
import argparse, glob, json, os

from export_room import HERE, file_of
from export_walk import S

LEAST = 3                          # parts of 4096; most places have -1 or 0 and mean level


def tilts(b):
    """place -> [x, z] in degrees of one floor file; its head says where the list of places begins, each has x y z and three angles in halfwords"""
    places, = S('<I', b, 12)
    out = {}
    for i in range(S('<I', b, places)[0]) if places and places + 8 <= len(b) else ():
        if places + 20 + 12 * i > len(b):
            break
        x, _, z = S('<3h', b, places + 14 + 12 * i)
        if x & 0x8000 or max(min(a % 4096, -a % 4096) for a in (x, z)) < LEAST:      # with this bit it counts as missing
            continue
        out[i] = [round(((a + 2048) % 4096 - 2048) * 360 / 4096, 3) for a in (x, z)]
    return out


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    found, seen = {}, 0
    for r in sorted(os.listdir(HERE + '/data/rooms')):
        for f in glob.glob('%s/kods/%04d_*/*RLF2.bin' % (a.disc, file_of(int(r, 16)))):
            with open(f, 'rb') as t:
                n = tilts(t.read())
            seen += 1
            if n:
                found[r] = n
    if not seen:                                       # a few rooms alone may well have no such place
        raise SystemExit('no floor of a room found in %s; nothing written' % a.disc)
    with open(a.out + '/place_tilts.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(found, f, separators=(',', ':'))
    print('%d places in %d rooms -> %s/place_tilts.json' % (sum(map(len, found.values())), len(found), a.out))
