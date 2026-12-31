"""export_seen_ground.py [--disc FOLDER] [--out FOLDER]
Rooms whose seen ground is not where one walks. The original lets feet come down on the seen ground (Steps_Update 00294500, Room_SurfaceHeight 00272ed0),
a grid of heights beside the floor one walks on. In nearly all rooms both lie within a centimetre or two; only those where they do not are written:
  OUT/seen_ground.json   room -> [grid, ..]; an empty list = the room has none, so nobody makes a step there
  grid: {place: 12 numbers, rows of its matrix in the room; step: size of a cell x z; many: how many heights across and down; box: x z x z, its borders; high: the heights, 32767 = none}
Numbers are the game's own: cm, heights grow downwards."""
import argparse, glob, json, os, sys

import numpy as np

import roomfile as R
from export_room import HERE, file_of
from export_walk import ground

NONE = 0x7fff                                               # a height that is not there
NEAR = 3                                                    # cm: farther from the ground than this a foot makes no step
SHARE = 0.25                                                # rooms are written in which at least so much of the floor is farther off


def grids(b):
    """the grids of heights of the graphics b of a room: a node of kind 5 ("Landscape") for each"""
    out = []
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    starts = {o for o, t, _ in R.chunks(b) if t == 'DNAL'}
    for n, w in zip(ns, R.world(ns)):
        if n['kind'] == 5 and n['mesh'] in starts:
            a, c, nx, nz, *box = R.S('<8i', b, n['mesh'] + 16)
            out.append(dict(place=[round(float(x), 5) for x in w[0][:3].reshape(-1)], step=[a, c], many=[nx, nz], box=box, high=list(R.S('<%dh' % (nx * nz), b, n['mesh'] + 48))))
    return out


def height(g, x, z):
    """height of grid g at a place of the room, None = none (GridGround_HeightAt 001d8ec0). The port does the same in seen_ground.gd"""
    m = np.array(g['place']).reshape(3, 4)
    p = np.linalg.solve(m[:, :3], np.array([x, m[1, 3], z]) - m[:, 3])
    x0, z0, x1, z1 = g['box']
    if not (x0 <= p[0] < x1 and z0 <= p[2] < z1):
        return None
    (a, c), (nx, nz) = g['step'], g['many']
    i, j = int((p[0] - x0) / a), int((p[2] - z0) / c)
    at = lambda i, j: g['high'][i + j * nx] if i < nx and j < nz else NONE
    h = [at(i, j), at(i + 1, j), at(i, j + 1), at(i + 1, j + 1)]
    for k, one, two in ((0, 1, 2), (1, 0, 3), (2, 0, 3), (3, 1, 2)):         # a corner without a height takes that of a neighbour
        if h[k] == NONE:
            h[k] = h[one] if h[one] != NONE else h[two]
    if NONE in h:
        return None
    u, v = (p[0] - x0 - i * a) / a, (p[2] - z0 - j * c) / c
    return m[1, 3] + m[1, 1] * ((h[0] * (1 - u) + h[1] * u) * (1 - v) + (h[2] * (1 - u) + h[3] * u) * v)


def places(floor):
    """places on the open floor, about one for each half metre, at most 400 in all: x y z"""
    out = []
    for p in ground(floor)[0]:
        if p['layer'] or p['off']:
            continue
        for t, no in zip(p['tri'], p['no']):
            if no & 0x80:
                continue
            t = np.array(t).reshape(3, 3)
            many = max(1, int(np.linalg.norm(np.cross(t[1] - t[0], t[2] - t[0])) / 2 / 2500))
            for k in range(min(many, 50)):
                u, v = (k + 0.5) / min(many, 50), (k * 0.618034 + 0.3) % 1
                out.append((1 - u ** 0.5) * t[0] + u ** 0.5 * (1 - v) * t[1] + u ** 0.5 * v * t[2])
    return out[::max(1, len(out) // 400)]


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    out, seen = {}, 0
    for number in sorted(int(x, 16) for x in os.listdir(HERE + '/data/rooms')):
        folder = next(iter(glob.glob('%s/kods/%04d_*' % (a.disc, file_of(number)))), '')
        floor, graphics = (next(iter(glob.glob(folder + x)), None) for x in ('/*RLF2.bin', '/0002_*.bin'))
        if not folder or not floor or not graphics:
            continue
        seen += 1
        gs = grids(open(graphics, 'rb').read())
        at = places(open(floor, 'rb').read())
        off = 0
        for p in at:
            h = [y for y in (height(g, p[0], p[2]) for g in gs) if y is not None]
            off += not h or min(abs(y - p[1]) for y in h) > NEAR
        if at and off / len(at) >= SHARE:
            out['%x' % number] = gs
            print('%x: %d grids, %d of %d places off' % (number, len(gs), off, len(at)))
    if not seen:
        sys.exit('No room found: is --disc the unpacked disc?')
    json.dump(out, open(a.out + '/seen_ground.json', 'w'), separators=(',', ':'))
    print('%d of %d rooms' % (len(out), seen))
