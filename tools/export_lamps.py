"""export_lamps.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
What the shadows of figures need (docs/light.md of radiata-decomp):
  OUT/lamps.json         room -> its lamps: node, node it looks at, place, place looked at, kind (0 sun, 1 lamp, 2 spot) and the numbers of the piece
  OUT/lamps_first.json   room -> nodes of the lamps that get one of the four places of a figure before all others; --first writes only this
  OUT/shadow_bodies.json figure -> node of each simple body: [pressed flat like a mesh, by strength, weaker with height, how the plane is found, lamps at most, percent, how fast weaker, three lengths]
  OUT/shadow_balls.json  figure -> node of each simple body: [radius, x, y, z of the middle] of the ball round the mesh it is the shadow of, as that mesh counts; --balls writes only this
  OUT/shadow_rises.json  figure -> node of each stretched body: radius in its own head, by which the line of the light begins higher (Shadow_ForLamp 0022ec80); only --rises writes it, and nothing else"""
import argparse, collections, glob, json, os, struct
from concurrent.futures import ProcessPoolExecutor
import told

import disc
import roomfile as R
from export_person import FIRST, LAST
from export_room import HERE, file_of

S = struct.unpack_from


# the lamps of one room
def lamps(job):
    number, folder, out = job
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file_of(number)))
    if not here:
        return number, []
    b, found = open(here[0], 'rb').read(), []
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    world = R.world(ns)
    for i, n in enumerate(ns):
        p = n['mesh']
        if n['kind'] != 2 or b[p:p + 4] != b'TGIL':
            continue
        d, at = b[p + 16:p + 0x60], [[round(float(x), 2) for x in world[k][0][:3, 3]] if 0 <= k < len(ns) else None for k in (i, S('<i', b, p + 20)[0] or -1)]
        f = lambda o: round(S('<f', d, o)[0], 5)
        found.append(dict(node=i, looks_at=S('<i', d, 4)[0], place=at[0], target=at[1], axis=[round(float(x), 4) for x in world[i][0][:3, 1]], kind=d[0] & 3, corner=d[0x3b], fades=d[2], fade=d[0x38], strength=f(0x14), half=f(0x20),
                          full=f(0x18), edge=f(0x1c), least=f(0x2c), reach=f(0x30), ends=d[0x3a], who=S('<I', d, 0x34)[0], shadow=d[0x39], dark=f(0x3c), below=d[0x42]))
    return number, found


def solids(iso, place):
    """for each outfit: do its measures (RCAD) say that the body is stretched away from the light, instead of pressed flat?"""
    out, last = [], False
    with open(iso, 'rb') as f:
        f.seek(place[0] * 2048)
        d = f.read(place[1] * 2048)
    p, after = d.find(b'SLZ\x03'), False
    while p >= 0:
        first = disc.unpack(d, p + 16, 32)
        if after or first[:4] == b'FPS\0':
            out.append(last)
        after = first[:4] == b'RCAD'
        if after:
            last = first[9] & 0x20 != 0
        p = d.find(b'SLZ\x03', p + 16)
    return out


# nodes of the lamps of one room that always count (byte 3 of the piece)
def first(job):
    number, folder = job
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file_of(number)))
    if not here:
        return number, []
    b = open(here[0], 'rb').read()
    ns = next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), [])
    return number, [i for i, n in enumerate(ns) if n['kind'] == 2 and b[n['mesh']:n['mesh'] + 4] == b'TGIL' and b[n['mesh'] + 19]]


# the simple bodies of all figures of one file
def bodies(job):
    number, place, iso = job
    out = {}
    try:
        files, solid = disc.outfits(iso, place), solids(iso, place)
    except (struct.error, IndexError):
        return out
    for k, b in enumerate(files):
        found = {}
        whole = k < len(solid) and solid[k]
        for o, t, _ in R.chunks(b):
            if t != 'FSS':
                continue
            for i, n in enumerate(R.nodes(b, o)):
                q = o + n['at']
                marks = S('<I', b, q + 0x1c)[0]
                if n['kind'] == 1 and marks & 0x4080 and S('<H', b, q)[0] >= 0xc0:
                    f = lambda a: round(S('<f', b, q + a)[0], 4)
                    found[i] = [int(not marks & 0x4000 and not whole), b[q + 0x91], b[q + 0x94], b[q + 0x93], b[q + 0x92], f(0xb8), f(0xbc), f(0xac), f(0xb0), f(0xb4)]
            break
        if found:
            out[str(number) + ('_%d' % k if k else '')] = found
    return out


def balls(job):
    """the balls round the meshes whose shadows the simple bodies of one file are (Mesh_Init: numbers c to 18 of the head)"""
    number, place, iso = job
    out = {}
    try:
        files = disc.outfits(iso, place)
    except (struct.error, IndexError):
        return out
    for k, b in enumerate(files):
        o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
        if o is None:
            continue
        ns, found = R.nodes(b, o), {}
        for i, n in enumerate(ns):
            q = o + n['at']
            if n['kind'] != 1 or not S('<I', b, q + 0x1c)[0] & 0x4080 or S('<H', b, q)[0] < 0xc0 or not 0 <= n['parent'] < len(ns):
                continue
            m = ns[n['parent']]
            if m['kind'] == 1 and b[m['mesh']:m['mesh'] + 4] == b'FPS\0':
                x, y, z, r = S('<4f', b, m['mesh'] + 16 + 0xc)
                found[i] = [round(v, 2) for v in (r, x, y, z)]
        if found:
            out[str(number) + ('_%d' % k if k else '')] = found
    return out


def rises(job):
    """the radius in the head of each simple body of one file itself (+18), as Shadow_ForLamp reads it"""
    number, place, iso = job
    out = {}
    try:
        files = disc.outfits(iso, place)
    except (struct.error, IndexError):
        return out
    for k, b in enumerate(files):
        o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
        found = {}
        for i, n in enumerate(R.nodes(b, o) if o is not None else []):
            q = o + n['at']
            if n['kind'] == 1 and S('<I', b, q + 0x1c)[0] & 0x4080 and S('<H', b, q)[0] >= 0xc0 and b[n['mesh']:n['mesh'] + 4] == b'FPS\0':
                found[i] = round(S('<f', b, n['mesh'] + 16 + 0x18)[0], 2)
        if found:
            out[str(number) + ('_%d' % k if k else '')] = found
    return out


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a.add_argument('--first', action='store_true')
    a.add_argument('--balls', action='store_true')
    a.add_argument('--rises', action='store_true')
    a = a.parse_args()
    if a.rises:
        places, all_ = disc.sectors(a.disc), {}
        with ProcessPoolExecutor(told.WORKERS) as pool:
            for x in pool.map(rises, [(n, places[n], a.iso) for n in range(FIRST, LAST + 1) if n in places], chunksize=16):
                all_.update(x)
        with open('%s/shadow_rises.json' % a.out, 'w', encoding='utf8', newline='\n') as f:
            json.dump(all_, f, separators=(',', ':'))
        print('%d figures with the radius of a simple body' % len(all_))
        raise SystemExit
    if a.balls or not a.first:
        places, round_ = disc.sectors(a.disc), {}
        with ProcessPoolExecutor(told.WORKERS) as pool:
            for x in pool.map(balls, [(n, places[n], a.iso) for n in range(FIRST, LAST + 1) if n in places], chunksize=16):
                round_.update(x)
        with open('%s/shadow_balls.json' % a.out, 'w', encoding='utf8', newline='\n') as f:
            json.dump(round_, f, separators=(',', ':'))
        print('%d figures with the ball of a mesh that has a shadow' % len(round_))
    if a.balls:
        raise SystemExit
    with ProcessPoolExecutor(told.WORKERS) as pool:
        before = {'%x' % n: l for n, l in pool.map(first, [(n, a.disc) for n in range(1, 0x400)], chunksize=16) if l}
    with open('%s/lamps_first.json' % a.out, 'w', encoding='utf8', newline='\n') as f:
        json.dump(before, f, separators=(',', ':'))
    print('%d rooms with %d lamps that count before others' % (len(before), sum(map(len, before.values()))))
    if a.first:
        raise SystemExit
    with ProcessPoolExecutor(told.WORKERS) as pool:
        rooms = {'%x' % n: l for n, l in pool.map(lamps, [(n, a.disc, a.out) for n in range(1, 0x400)], chunksize=16) if l}
        figures = {}
        for x in pool.map(bodies, [(n, places[n], a.iso) for n in range(FIRST, LAST + 1) if n in places], chunksize=16):
            figures.update(x)
    for name, x in (('lamps', rooms), ('shadow_bodies', figures)):
        with open('%s/%s.json' % (a.out, name), 'w', encoding='utf8', newline='\n') as f:
            json.dump(x, f, separators=(',', ':'))
    print('%d rooms with %d lamps, %d throw shadows; %d figures with bodies' % (len(rooms), sum(map(len, rooms.values())), sum(l['shadow'] for r in rooms.values() for l in r), len(figures)), collections.Counter(tuple(v) for f in figures.values() for v in f.values()).most_common(4))
