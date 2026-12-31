"""export_room_lights.py -- lamps that light the things of a room (Mesh_SetLight 0020c770, Lights_ForObject 001e55b0, docs/light.md of radiata-decomp); lamps.json and particle_lamps.json have the rest of what is known of a lamp.
room_lights.json    {room: {"lamps": {node: takes its direction from its place (+1)}, "parts": {node: bits}}}: every lamp of the room, and the meshes that share a bit with one of them (+10 of the node) and are lit at all (+3e of the head)
Rooms without a lamp are left out. "figures" beside the rooms: {file of the figure: {node: bits}} for the lit meshes of everybody. Changes no file that is there. Needs RADIATA_DISC and RADIATA_ISO, as the other export tools; RADIATA_OUT = another folder to write into."""
import glob, json, os, struct
from concurrent.futures import ProcessPoolExecutor
import disc
import roomfile as R
import told
from export_person import FIRST, LAST
from export_room import HERE, file_of

DISC = os.environ.get('RADIATA_DISC', '')
ISO = os.environ.get('RADIATA_ISO', '')


def room(number):
    """number -> (it in hex, what the file has for it)"""
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (DISC, file_of(number)))
    if not here:
        return '%x' % number, None
    b = open(here[0], 'rb').read()
    kinds = list(R.chunks(b))
    tree = next((o for o, t, _ in kinds if t == 'FSS'), None)
    if tree is None:
        return '%x' % number, None
    meshes = {o for o, t, _ in kinds if t == 'FPS'}
    lamps, parts, every, corner = {}, {}, 0, 0
    nodes = R.nodes(b, tree)
    for i, n in enumerate(nodes):
        p = n['mesh']
        if n['kind'] == 2 and b[p:p + 4] == b'TGIL':
            bits = R.S('<I', b, p + 16 + 0x34)[0]
            lamps[str(i)] = b[p + 16 + 1]
            every |= bits
            corner |= bits if b[p + 16 + 0x3b] else 0
    for i, n in enumerate(nodes):
        p = n['mesh']
        if n['kind'] in (1, 8) and p in meshes:
            bits = R.S('<I', b, tree + n['at'] + 0x10)[0]
            if bits & (every if b[p + 16 + 0x3e] else corner):
                parts[str(i)] = bits
    return '%x' % number, dict(lamps=lamps, parts=parts) if lamps else None


def figure(job):
    """(number, place on the disc) of a file with people -> {name of the figure: {node: bits of its lit mesh}}"""
    number, place = job
    out = {}
    try:
        files = disc.outfits(ISO, place)
    except (struct.error, IndexError):
        return out
    for k, b in enumerate(files):
        kinds = list(R.chunks(b))
        meshes = {o for o, t, _ in kinds if t == 'FPS'}
        tree = next((o for o, t, _ in kinds if t == 'FSS'), None)
        if tree is None:
            continue
        found = {}
        for i, n in enumerate(R.nodes(b, tree)):
            p = n['mesh']
            if n['kind'] in (1, 8) and p in meshes and b[p + 16 + 0x3e]:
                bits = R.S('<I', b, tree + n['at'] + 0x10)[0]
                if bits:
                    found[str(i)] = bits
        if found:
            out[str(number) + ('_%d' % k if k else '')] = found
    return out


if __name__ == '__main__':
    told.no_options()
    with ProcessPoolExecutor(told.WORKERS) as pool:
        out = {k: v for k, v in pool.map(room, range(1, 0x400), chunksize=16) if v}
        rooms, places = len(out), disc.sectors(DISC)
        figures = {}
        for x in pool.map(figure, [(n, places[n]) for n in range(FIRST, LAST + 1) if n in places], chunksize=16):
            figures.update(x)
    out['figures'] = figures
    json.dump(out, open(os.environ.get('RADIATA_OUT', HERE + '/data') + '/room_lights.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d rooms, %d parts, %d figures' % (rooms, sum(len(v['parts']) for k, v in out.items() if k != 'figures'), len(figures)))
