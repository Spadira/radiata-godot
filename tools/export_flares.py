"""export_flares.py -- lens flares of the rooms (piece FNEL of docs/formats/models.md in radiata-decomp; Flare_Draw 001dbbe0)
flares.json    {room: {node, place [x, y, z] in centimetres, heights downwards, colour (u32), strength, brightens: 1 = may light up the whole picture,
               elements: [[kind 0 disc 1 ring 2 polygon 3 rays, place on the line, how solid, colours .., numbers ..]]}}: 186 and 187 are all there are
Changes no file that is there. Needs RADIATA_DISC, as the other export tools; RADIATA_OUT = another folder to write into."""
import glob, json, os
from concurrent.futures import ProcessPoolExecutor
import roomfile as R
import told
from export_room import HERE, file_of

DISC = os.environ.get('RADIATA_DISC', '')
# kind -> how its numbers follow after how solid it is: I colour or count, f length
NUMBERS = {0: '<4I3f', 1: '<5I5f', 2: '<2I2f', 3: '<4I7f'}


def room(number):
    """number -> (it in hex, what the file has for it or None)"""
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (DISC, file_of(number)))
    if not here:
        return '%x' % number, None
    with open(here[0], 'rb') as f:
        b = f.read()
    tree = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    if tree is None or b'FNEL' not in b:
        return '%x' % number, None
    nodes = R.nodes(b, tree)
    for i, n in enumerate(nodes):
        p = n['mesh']
        if b[p:p + 4] != b'FNEL':
            continue
        p += 16
        colour, strength, many, _, dark = R.S('<IfHBB', b, p + 4)
        parts, p = [], p + 16
        for _ in range(many):
            kind, place, solid = R.S('<I2f', b, p)
            how = NUMBERS[kind]
            parts.append([kind, round(place, 5), round(solid, 5)] + [round(x, 5) for x in R.S(how, b, p + 12)])
            p += 12 + 4 * sum(int(k) for k in how if k.isdigit())
        return '%x' % number, dict(node=i, place=[round(float(x), 2) for x in R.world(nodes)[i][0][:3, 3]], colour=colour, strength=round(strength, 5), brightens=int(not dark), elements=parts)
    return '%x' % number, None


if __name__ == '__main__':
    told.no_options()
    with ProcessPoolExecutor(told.WORKERS) as pool:
        out = {k: v for k, v in pool.map(room, range(1, 0x400), chunksize=16) if v}
    with open(os.environ.get('RADIATA_OUT', HERE + '/data') + '/flares.json', 'w', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    print('%d rooms: %s' % (len(out), {k: len(v['elements']) for k, v in out.items()}))
