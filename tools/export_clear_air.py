"""export_clear_air.py -- parts of rooms and people on which the fog of the room never lies: mark 4 of their node (+1c; Scene_SetEachDrawn 00238eb0): sky, stars, clouds.
clear_air.json    {room: [nodes]}: meshes. "figures" beside the rooms: {file of the figure: [names]}.
fog.gd needs it, as long as the models themselves say "nofog" of everything the light does not count for (roomfile.fog_on_unlit).
Changes no file that is there. Needs RADIATA_DISC and RADIATA_ISO, as the other export tools; RADIATA_OUT = another folder to write into."""
import glob, json, os, struct
from concurrent.futures import ProcessPoolExecutor
import disc
import export_walk as W
import told
from export_person import FIRST, LAST

DATA = W.HERE + '/data'
DISC = os.environ.get('RADIATA_DISC', '')
ISO = os.environ.get('RADIATA_ISO', '')
CLEAR = 4             # mark of a node: no fog
DRAWN = 1, 8          # kinds of nodes with meshes, those in two sizes too; sources of particles have the mark in data/particles


def clear(b):
    """{node: its name} of what has clear air in this graphics file"""
    tree = next((o for o, t, _ in W.R.chunks(b) if t == 'FSS'), None)
    if tree is None:
        return {}
    return {i: n['name'] for i, n in enumerate(W.R.nodes(b, tree)) if n['kind'] in DRAWN and W.R.S('<I', b, tree + n['at'] + 0x1c)[0] & CLEAR}


def figure(job):
    """(number of a file, its place on the disc) -> {name of the figure: [names of its parts with clear air]}"""
    number, place = job
    try:
        files = [clear(b) for b in disc.outfits(ISO, place)]
    except (struct.error, IndexError):
        return {}
    return {str(number) + ('_%d' % k if k else ''): sorted(set(x.values())) for k, x in enumerate(files) if x}


def room(called):
    """called = number in hex -> (the same, its nodes with clear air)"""
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (DISC, W.file_of(int(called, 16))))
    if not here:
        return called, []
    with open(here[0], 'rb') as f:
        return called, sorted(clear(f.read()))


if __name__ == '__main__':
    told.no_options()
    with ProcessPoolExecutor(told.WORKERS) as pool:
        out = {r: n for r, n in pool.map(room, sorted(os.listdir(DATA + '/rooms')), chunksize=8) if n}
        rooms, places, figures = len(out), disc.sectors(DISC), {}
        for x in pool.map(figure, [(n, places[n]) for n in range(FIRST, LAST + 1) if n in places], chunksize=16):
            figures.update(x)
    parts = sum(map(len, out.values()))
    out['figures'] = figures
    with open(os.environ.get('RADIATA_OUT', DATA) + '/clear_air.json', 'w', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    print('%d rooms, %d parts, %d figures' % (rooms, parts, len(figures)))
