"""export_fight_walls.py [--disc FOLDER] [--out FOLDER]
Walls that vanish before the camera in a fight. The start script of a room asks flag dc (a fight is on) and gives another order then than for walking (Room_FadeInFront); walk.json holds the
one for walking. Out of the unpacked disc:
  OUT/battle/walls.json       room -> what "fade" of walk.json is: place beside the camera, radius, time, parts; rooms without such an order are left out
Checked by: godot/port/fight_walls_check.gd."""
import argparse, glob, json, os
from concurrent.futures import ProcessPoolExecutor
import told

import roomfile as R
from export_room import HERE, file_of
from export_walk import S, fading, first_look, name

FIGHT = 0xdc             # flag that is on while a fight is on


def room(job):
    """(room, order for the fight or None): the start script followed with the flag of a fight on, and the parts of the room that are marked for it"""
    number, disc = job
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (disc, file_of(number)))), '')
    graphics = next(iter(glob.glob(folder + '/0002_*.bin')), None) if folder else None
    order = first_look(folder, {FIGHT}) if graphics else None
    if not order:
        return number, None
    b = open(graphics, 'rb').read()
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    for n in ns:
        n['name'] = name(n['name'].encode('latin1'))
    return number, fading(folder, ns, order)


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    ids = [int(x, 16) for x in os.listdir(a.out + '/rooms') if os.path.isdir(a.out + '/rooms/' + x)]
    with ProcessPoolExecutor(told.WORKERS) as pool:
        found = {'%x' % n: f for n, f in pool.map(room, [(i, a.disc) for i in ids], chunksize=8) if f}
    with open(a.out + '/battle/walls.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(found, f, separators=(',', ':'))
    print('%d rooms: %s' % (len(found), {k: [len(f['parts']), f['place'], f['radius'], f['time']] for k, f in found.items()}))
