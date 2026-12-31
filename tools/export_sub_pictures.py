"""export_sub_pictures.py [--disc FOLDER] [--out FOLDER] -- surfaces in rooms that show what a second camera sees: panes with drifting leaves in the castle, and one mirror.
  OUT/sub_pictures.json   room -> [[width = height of the picture, mirror?, place of its camera, the point it looks at (cm, as the game counts), roll and angle of view (radians),
                          nodes of the surfaces that show it, nodes that are ONLY in it, nodes that are in it as well]]
Part 6 of the scene tree (docs/formats/models.md of radiata-decomp), +50 of a mesh (what it shows), +88 of a node (where it is seen); Scene_Build, Renderer_FillSubPictures and Renderer_OrderAll of the game.
RADIATA_DISC as for the other tools."""
import argparse, glob, os
from concurrent.futures import ProcessPoolExecutor
import told

import roomfile as R
from export_room import HERE, write
from rooms import FILES, file_of

S = R.S
NONE = 0                                                      # node of the camera: no such picture


def pieces(b, o):
    """place of part 6 of the scene tree at o (32 entries of 8 bytes) or None"""
    q = o + 16
    while True:
        t, = S('<I', b, q)
        q += 4
        if t == 6:
            return q
        if t == 2:
            q += 8
        elif t == 5:
            q += 4 + 16 * S('<I', b, q)[0]
        elif t in R.HEAD:
            q += R.HEAD[t]
        else:
            return None


def room(job):
    """one room: (number, [what is told at the top])"""
    n, disc = job
    at = glob.glob('%s/kods/%04d_*/0002_*.bin' % (disc, file_of(n)))
    if not at:
        return n, []
    b = open(at[0], 'rb').read()
    o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    q = pieces(b, o) if o is not None else None
    if q is None:
        return n, []
    ns, out = R.nodes(b, o), []
    world = R.world(ns)
    place = lambda i: [round(float(v), 3) for v in world[i][0][:3, 3]]
    seen = [S('<I', b, o + x['at'] + 0x88)[0] for x in ns]
    for k in range(32):
        node, size, kind = S('<IBB', b, q + 8 * k)
        if node == NONE or node >= len(ns):
            continue
        m = ns[node]['mesh']
        if b[m:m + 4] != b'RMAC':
            out.append([0x40 << size, kind, None, None, 0, 0, [], [], []])
            continue
        angle, target = S('<fI', b, m + 16)
        out.append([0x40 << size, kind, place(node), place(target) if target else None, round(ns[node]['rot'][0], 6), round(angle, 6),
                    [i for i, x in enumerate(ns) if x['kind'] in (1, 8) and b[x['mesh']:x['mesh'] + 4] == b'FPS\0' and S('<I', b, x['mesh'] + 0x60)[0] >> k & 1],
                    [i for i, s in enumerate(seen) if s >> (k + 1) & 1 and not s & 1], [i for i, s in enumerate(seen) if s >> (k + 1) & 1 and s & 1]])
    return n, out


# all rooms in several processes, into sub_pictures.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    if not os.path.isdir(a.disc + '/kods'):
        raise SystemExit('No extracted disc: give --disc FOLDER (the one with "kods" in it) or set RADIATA_DISC')
    with ProcessPoolExecutor(told.WORKERS) as ex:
        all_ = {'%x' % n: x for n, x in ex.map(room, [(n, a.disc) for n in sorted(FILES)], chunksize=8) if x}
    write(a.out + '/sub_pictures.json', all_)
    print(len(all_), 'rooms:', ' '.join(all_))


if __name__ == '__main__':
    main()
