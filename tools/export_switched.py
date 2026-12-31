"""export_switched.py -- parts of rooms that are not to be seen at first: their node has mark 8 (its opacity counts, as a switch at one half) and an opacity below one half (docs/formats/models.md of radiata-decomp, node entry +1c and +20).
switched.json    {room: {node: opacity}}: only nodes with a mesh. The light and the false wall behind the covers in the shrine, winds that only a switch lets blow, a second sky.
"figures" beside the rooms: {file of the
figure: [names]}, the same for people up to file 1996: food in a hand, stones of a healing. What comes after is sparks and missiles, whose lists say it (marks.json).
Changes no file that is there. Needs RADIATA_DISC and RADIATA_ISO, as the other export tools; RADIATA_OUT = another folder to write into."""
import glob, json, os, struct
from concurrent.futures import ProcessPoolExecutor
import disc
import export_walk as W
import told
from export_person import FIRST

DATA = W.HERE + '/data'
DISC = os.environ.get('RADIATA_DISC', '')
ISO = os.environ.get('RADIATA_ISO', '')
SWITCHED = 8          # mark of a node: its opacity counts
EFFECTS = 1997        # from this file on: sparks, missiles and things of the story


def hidden(b):
    """{node: (its name, opacity)} of what is hidden at first in this graphics file"""
    kinds = list(W.R.chunks(b))
    tree = next((o for o, t, _ in kinds if t == 'FSS'), None)
    if tree is None:
        return {}
    meshes = {o for o, t, _ in kinds if t == 'FPS'}
    out = {}
    for i, n in enumerate(W.R.nodes(b, tree)):
        marks, opacity = W.R.S('<If', b, tree + n['at'] + 0x1c)
        if n['mesh'] in meshes and n['kind'] in (1, 8) and marks & SWITCHED and opacity < 0.5:
            out[str(i)] = n['name'], round(opacity, 4)
    return out


def figure(job):
    """(number of a file, its place on the disc) -> {name of the figure: [names of parts hidden at first]}"""
    number, place = job
    try:
        files = [hidden(b) for b in disc.outfits(ISO, place)]
    except (struct.error, IndexError):
        return {}
    return {str(number) + ('_%d' % k if k else ''): [name for name, _ in x.values()] for k, x in enumerate(files) if x}


def room(called):
    """called = number in hex -> (the same, {node: opacity} of what is hidden at first)"""
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (DISC, W.file_of(int(called, 16))))), '')
    graphics = next(iter(glob.glob(folder + '/0002_*.bin')), None) if folder else None
    if not graphics:
        return called, {}
    with open(graphics, 'rb') as f:
        return called, {i: opacity for i, (_, opacity) in hidden(f.read()).items()}


if __name__ == '__main__':
    told.no_options()
    with ProcessPoolExecutor(told.WORKERS) as pool:
        out = {r: n for r, n in pool.map(room, sorted(os.listdir(DATA + '/rooms')), chunksize=8) if n}
        rooms, places, figures = len(out), disc.sectors(DISC), {}
        for x in pool.map(figure, [(n, places[n]) for n in range(FIRST, EFFECTS) if n in places], chunksize=16):
            figures.update(x)
    parts = sum(map(len, out.values()))
    out['figures'] = figures
    json.dump(out, open(os.environ.get('RADIATA_OUT', DATA) + '/switched.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d rooms, %d parts, %d figures' % (rooms, parts, len(figures)))
