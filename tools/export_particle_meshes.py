"""export_particle_meshes.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
The meshes particles are born on (sources of shape 11; Emitter_Emit 001f9220):
  OUT/particle_meshes.json   room or f_FIGURE -> node of the mesh -> {place, up: as in particles/*.json, pieces: [[flags, places, normals], ..]}
Places and normals: three numbers a corner, one after the other, in the axes of the mesh, cm. flags: 4 = particles may come from it when a source asks for marked pieces only.
Run after export_particles.py."""
import argparse, glob, json, os

import numpy as np

import disc
import roomfile as R
from export_particles import neat
from export_room import HERE, file_of


# one mesh, piece after piece
def pieces(b, head):
    """[[flags, places, normals], ..] of the mesh whose head lies at `head`; the original reads both as four floats a corner (piece +18 and +1a)"""
    q, out = head + 0x60, []
    while True:
        size, = R.S('<H', b, q + 4)
        if not size:
            return out
        flags, count, places, normals = R.S('<4H', b, q + 0x14)
        for start in (places, normals):
            if b[q + start - 1] & 0x6f != 0x6c:                    # the command before them: UNPACK V4-32
                raise ValueError('corners at %x are no floats' % (q + start))
        read = lambda start, digits: [round(neat(float(x)), digits) for x in np.frombuffer(b, '<f4', count * 4, q + start).reshape(count, 4)[:, :3].reshape(-1)]
        out.append([flags, read(places, 1), read(normals, 3)])
        q += size


# the meshes of one file that sources name
def meshes(b, wanted):
    """{node: its mesh} for the nodes `wanted` of file b with a scene tree"""
    o = next(o for o, t, _ in R.chunks(b) if t == 'FSS')
    ns = R.nodes(b, o)
    world, out = R.world(ns), {}
    up = {c: i for i, n in enumerate(ns) for c in n['rest'] if c < len(ns)}
    rows = lambda m: [neat(float(x)) for x in m[:3].reshape(-1)]
    for i in wanted:
        above, j = [], i
        while j in up:
            j = up[j]
            above.append([j, rows(world[j][0])])
        out[i] = dict(place=rows(world[i][0]), up=above, pieces=pieces(b, ns[i]['mesh'] + 16))
    return out


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    at, out = disc.sectors(a.disc), {}
    for f in sorted(glob.glob(a.out + '/particles/*.json')):
        wanted = sorted({r['mesh_node'] for r in json.load(open(f))['sources'] if r['shape'] == 11})
        if not wanted:
            continue
        name = os.path.basename(f)[:-5]
        if name.startswith('f_'):
            number, _, outfit = name[2:].partition('_')
            b = list(disc.outfits(a.iso, at[int(number)]))[int(outfit or 0)]
        else:
            b = open(glob.glob('%s/kods/%04d_*/0002_*.bin' % (a.disc, file_of(int(name, 16))))[0], 'rb').read()
        out[name] = meshes(b, wanted)
    json.dump(out, open(a.out + '/particle_meshes.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d meshes in %d files that particles are born on' % (sum(map(len, out.values())), len(out)))
