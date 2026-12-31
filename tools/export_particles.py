"""export_particles.py [--disc FOLDER] [--iso FILE] [--out FOLDER] [--widths]
Fire, smoke, dust, halos, falling leaves: every source of particles in the rooms and figures of the disc (piece LCTP, Particles_Create 00234340; radiata-decomp/docs/particles.md)
  OUT/particles/<room>.json, OUT/particles/f_<figure>.json
      sources: {node, name, marks (+1c of its entry), place: its place with that of its parents (12 numbers, 3 rows), own: without them, up: [[node it hangs on, that one's place], ..], picture: number or null, and the numbers of FIELDS}
      pictures: {key: file in textures/, mode: what follows the last frame (0 the first, 1 backwards, 2 it stays), blend: one a layer (PS2 ALPHA), frames: [[seconds/60, x0 y0 x1 y1, u0 v0 u1 v1, r g b a] a layer] a frame}"""
import argparse, glob, hashlib, json, math, os, zlib
from concurrent.futures import ProcessPoolExecutor
import told

import disc
from PIL import Image
import roomfile as R
from export_person import FIRST, LAST
from export_room import HERE, file_of

S = R.S
# name: (offset, format, how many); the rest is explained in radiata-decomp/tools/py/particles.py
FIELDS = dict(
    death_node=(0x00, 'i', 1), carrier=(0x04, 'i', 1), follow_node=(0x08, 'i', 1), timed_node=(0x0c, 'i', 1), mesh_node=(0x10, 'i', 1), most=(0x18, 'i', 1), pieces=(0x1c, 'B', 1), drawn=(0x1d, 'B', 1), work=(0x1e, 'B', 1),
    ahead=(0x1f, 'B', 1), stretch=(0x24, 'f', 1), width=(0x20, 'f', 1), with_camera=(0x2c, 'B', 1), tail_way=(0x2d, 'B', 1), lit=(0x2e, 'B', 1), blend=(0x2f, 'B', 1), shares=(0x31, 'B', 1), fade_per_piece=(0x34, 'f', 1),
    tail_colour=(0x38, 'f', 4), tail_colour_end=(0x48, 'f', 4), light_share=(0x58, 'f', 1), ahead_s=(0x60, 'f', 1), tail_far=(0x64, 'f', 1), end=(0x68, 'B', 1), pushed=(0x69, 'B', 1), bounces=(0x6a, 'B', 1), follows=(0x6b, 'B', 1),
    far_less=(0x6c, 'B', 1), rests=(0x6d, 'B', 1), layer=(0x6e, 'B', 1), at_death=(0x6f, 'B', 1), death_count=(0x70, 'B', 1), death_gives=(0x71, 'B', 4), shape=(0x75, 'B', 1), circles=(0x76, 'B', 1), at_birth=(0x78, 'B', 1),
    birth_count=(0x79, 'B', 1), birth_gives=(0x7a, 'B', 7), timed=(0x81, 'B', 1), fills_way=(0x87, 'B', 1), spreads=(0x88, 'B', 1), fill=(0x8c, 'f', 1), end_at=(0x98, 'f', 1), far_step=(0x9c, 'f', 1), rest_s=(0xa0, 'f', 1),
    rate=(0xa4, 'f', 1), even=(0xa8, 'f', 1), size_of_shape=(0xac, 'f', 3), towards_middle=(0xb8, 'f', 1), circle=(0xbc, 'f', 2), circle_pm=(0xc4, 'f', 2), radius=(0xcc, 'f', 3), radius_pm=(0xd8, 'f', 3), off_mesh=(0xe4, 'f', 1),
    way=(0xe9, 'B', 1), speed=(0xec, 'f', 3), speed_pm=(0xf8, 'f', 3), way_speed=(0x104, 'f', 1), way_speed_pm=(0x108, 'f', 1), way_far=(0x10c, 'f', 1), circle_speed=(0x110, 'f', 2), circle_speed_pm=(0x118, 'f', 2),
    radius_speed=(0x120, 'f', 3), radius_speed_pm=(0x12c, 'f', 3), takes_speed=(0x138, 'f', 1), room_speed=(0x13c, 'B', 1), takes=(0x13d, 'B', 1), stands=(0x13e, 'B', 1), room_acceleration=(0x13f, 'B', 1), acc_kind=(0x140, 'B', 1),
    colour_kind=(0x143, 'B', 1), acceleration=(0x144, 'f', 3), acceleration_pm=(0x150, 'f', 3), acc_share=(0x15c, 'f', 1), circle_acc=(0x160, 'f', 2), circle_acc_pm=(0x168, 'f', 2), radius_acc=(0x170, 'f', 3),
    radius_acc_pm=(0x17c, 'f', 3), colour=(0x188, 'f', 4), colour_pm=(0x198, 'f', 4), turn_kind=(0x1a8, 'B', 4), turn=(0x1ac, 'f', 2), turn_speed=(0x1b4, 'f', 2), size=(0x1bc, 'f', 2), size_speed=(0x1c4, 'f', 2),
    fade_kind=(0x1cc, 'B', 2), version=(0x1ce, 'B', 1), ends_itself=(0x1cf, 'B', 1), weaker=(0x1d0, 'B', 4), marked_only=(0x1d4, 'B', 1), tail_lies=(0x1d5, 'B', 1), fade=(0x1d8, 'f', 4), fade_pm=(0x1e8, 'f', 4),
    fade_acc=(0x1f8, 'f', 4), emits_s=(0x208, 'f', 1), gone_s=(0x20c, 'f', 1), weaker_at=(0x210, 'f', 1), weaker_angles=(0x214, 'f', 2), tilt=(0x230, 'f', 2), tilt_speed=(0x238, 'f', 2), pushers=(0x242, 'h', 1),
    first_picture=(0x248, 'B', 1), more_pictures=(0x249, 'B', 1), picture_step=(0x24a, 'B', 1), tilt_kind=(0x24b, 'B', 2))
# what living particles have born from another source: read from the same piece as FIELDS
TIMED = dict(count=(0x82, '<B'), gives=(0x83, '<4B'), every=(0x90, '<f'), speed=(0x94, '<f'))
# random parts that only count with their kind: kind byte -> field
ONLY = {0x77: ('circle_pm',), 0xe8: ('radius_pm',), 0xea: ('circle_speed_pm',), 0xeb: ('radius_speed_pm',), 0x141: ('circle_acc_pm',), 0x142: ('radius_acc_pm',)}
PUSH = {0xb: 'rectangle', 0xc: 'ball', 0xd: 'gust', 0xe: 'push', 0xf: 'air', 0x10: 'pull', 0x11: 'tube'}
neat = lambda v: round(v, 6) if math.isfinite(v) else 0.0


def made(b, at, palette):
    """key of the picture at `at` in one of its other palettes, written to data/textures if it is not there; None = not understood"""
    img = R.picture(b, at, palette)
    if img is None:
        return None
    key = hashlib.sha1(img.tobytes() + str(img.shape).encode()).hexdigest()[:12]                # as export_effects.py
    path = '%s/data/textures/%s.png' % (HERE, key)
    if not os.path.exists(path):
        Image.fromarray(img, 'RGBA').save('%s.%d.tmp' % (path, os.getpid()), 'PNG')
        try:
            os.replace('%s.%d.tmp' % (path, os.getpid()), path)
        except PermissionError:                                 # another process is saving the same picture right now
            os.remove('%s.%d.tmp' % (path, os.getpid()))
    return key


def look(b, c, number):
    """the picture a piece shows (Particles_SetPicture 002024a0); None = in other data or not understood"""
    kind, = S('<h', b, c + 4)
    if kind == 1:
        return dict(file=S('<I', b, c + 8)[0], piece=S('<I', b, c + 12)[0], number=number)
    g = c + S('<i', b, c + 0x28)[0] - 0x10 if kind == 4 else c + 0x30
    mark, at = 0, 0
    for _ in range(16):
        if not 0 <= g < len(b) - 16:
            return None
        if b[g:g + 4] == b'FIS\0':
            size, = S('<I', b, g + 4)
            mark, at = zlib.crc32(b[g + 16:g + 16 + size]), g
        if b[g:g + 4] == b'FISP':
            break
        step, = S('<I', b, g + 12)
        if not step:
            return None
        g += step
    else:
        return None
    h = g + 16
    if S('<I', b, h)[0] < number:
        return None
    e = h + S('<I', b, h + 4 + 4 * number)[0]
    frames, layers, _, mode = b[e:e + 4]
    if not frames or e + 0xc0 + 80 * frames * layers > len(b):
        return None
    out = []
    for f in range(frames):
        rows = []
        for l in range(layers):
            a = e + 0xc0 + 80 * (f * layers + l)
            rows.append([neat(x) for x in (S('<f', b, a + 12)[0], *S('<2f', b, a), *S('<2f', b, a + 16), *S('<2f', b, a + 32), *S('<2f', b, a + 48), *S('<4f', b, a + 64))])
        out.append(rows)
    tex0, = S('<Q', b, e + 0x40)
    palette = tex0 >> 56 & 31 if tex0 >> 20 & 63 == 0x14 else 0            # a picture of 16 colours may have several palettes: CSA of its TEX0
    key = '%08x' % mark
    if palette:                                                             # data/effects.json has them with their first
        key = made(b, at, palette)
        if not key:
            return None
    return dict(key=key, mode=mode, blend=[b[e + 0x70 + 16 * l] for l in range(layers)], frames=out)


# every source of one scene tree with what it needs; None = there is none
def sources(b):
    """dict(sources, pictures, pushers) of file b with a scene tree, or None: each source with its numbers (FIELDS), its place and what it hangs on"""
    o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    if o is None:
        return None
    timed = {}
    ns = R.nodes(b, o)
    if not any(n['kind'] == 10 for n in ns):
        return None
    world, out, pictures, pushers = R.world(ns), [], [], {}
    up = {c: i for i, n in enumerate(ns) for c in n['rest'] if c < len(ns)}
    rows = lambda m: [neat(float(x)) for x in m[:3].reshape(-1)]
    for i, n in enumerate(ns):
        if n['kind'] in PUSH:
            q = n['mesh']
            pushers[i] = dict(kind=PUSH[n['kind']], place=rows(world[i][0]), numbers=[neat(x) for x in S('<12f', b, q)] if q + 48 <= len(b) else [])
        if n['kind'] != 10 or b[n['mesh']:n['mesh'] + 4] != b'LCTP':
            continue
        q = n['mesh']
        d = b[q + 16:q + 16 + S('<I', b, q + 4)[0]]
        r = {}
        for k, (at, form, many) in FIELDS.items():
            v = S('<%d%s' % (many, form), d, at)
            v = [neat(x) if form == 'f' else x for x in v]
            r[k] = v[0] if many == 1 else v
        for at, names in ONLY.items():
            for k in names:
                if d[at] != 1:
                    r[k] = [0.0] * len(r[k])
        if r['version'] != 6:
            told.note('versions of sources of particles', r['version'])
            continue
        if r['work'] == 5:
            told.note('ways to work of sources of particles (5: a program of its own)', 5)
        p, = S('<i', d, 0x14)
        r['picture'] = None
        if p and r['drawn'] in (3, 4, 6):
            one = look(b, q + 16 + p, S('<h', d, 0x32)[0])
            if one:
                if one not in pictures:
                    pictures.append(one)
                r['picture'] = pictures.index(one)
        above, j = [], i
        while j in up:
            j = up[j]
            above.append([j, rows(world[j][0])])
        own = R.matrix(n['rot'], n['pos'], n['scale'], -1)
        r['pushed_by'] = list(S('<%di' % r['pushers'], d, S('<i', d, 0x250)[0])) if 0 < r['pushers'] < 32 and 0 < S('<i', d, 0x250)[0] < len(d) - 4 * r['pushers'] else []
        if r['timed'] and r['timed_node']:                    # seconds between two calls of one particle, how many each time, what they get (place, speed, acceleration, colour), share of the speed
            t = {k: S(form, d, at) for k, (at, form) in TIMED.items()}
            timed[i] = dict(node=r['timed_node'], every=neat(t['every'][0]), count=t['count'][0], gives=list(t['gives']), speed=neat(t['speed'][0]))
        out.append(dict(node=i, name=R.name(n['name']), marks=S('<I', b, o + n['at'] + 0x1c)[0], place=rows(world[i][0]), own=rows(own), up=above, **r))
    return dict(sources=out, pictures=pictures, pushers=pushers, timed=timed) if out else None


# one room: its number and its sources
def room(job):
    """job = (number, folder of the disc) -> (number in hex, sources of the room or None)"""
    number, folder = job
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file_of(number)))
    return '%x' % number, sources(open(here[0], 'rb').read()) if here else None


# all figures of one file
def figure(job):
    """job = (file, its place in the image, the image) -> [(f_NUMBER or f_NUMBER_OUTFIT, sources or None)]"""
    number, place, iso = job
    out = []
    try:
        for k, b in enumerate(disc.outfits(iso, place)):
            out.append(('f_%d_%d' % (number, k) if k else 'f_%d' % number, sources(b)))
    except Exception:                                         # what is no figure
        return []
    return out


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a.add_argument('--widths', action='store_true', help='write only particles_widths.json, how wide lines and streaks are, and particles_timed.json, which particles have others born all the time; leave the other files as they are')
    a = a.parse_args()
    places = disc.sectors(a.disc)
    keys = json.load(open(a.out + '/effects.json'))
    os.makedirs(a.out + '/particles', exist_ok=True)
    count, missing = [0, 0], 0
    widths = {}                                                # file -> node -> half the width of a line or streak, cm
    timed = {}                                                 # file -> node -> what its living particles have born
    with ProcessPoolExecutor(told.WORKERS) as pool:
        rooms = told.spread(pool, room, [(n, a.disc) for n in range(1, 0x400)], chunksize=16)
        figures = (x for l in told.spread(pool, figure, [(n, places[n], a.iso) for n in range(FIRST, LAST + 1) if n in places], chunksize=16) for x in l)
        for k, l in (*rooms, *figures):
            if not l:
                continue
            for p in l['pictures']:
                if len(p.get('key', '')) == 8:                    # a checksum still; one with another palette has its key already
                    p['key'] = keys.get(p['key'], '')
                    missing += not p['key']
            bands = {r['node']: r['width'] for r in l['sources'] if r['drawn'] in (2, 4)}
            if bands:
                widths[k] = bands
            timed_here = l.pop('timed')
            if timed_here:
                timed[k] = timed_here
            if a.widths:
                continue
            count[k.startswith('f_')] += len(l['sources'])
            json.dump(l, open('%s/particles/%s.json' % (a.out, k), 'w', newline='\n'), separators=(',', ':'))
    json.dump(widths, open(a.out + '/particles_widths.json', 'w', newline='\n'), separators=(',', ':'), sort_keys=True)
    json.dump(timed, open(a.out + '/particles_timed.json', 'w', newline='\n'), separators=(',', ':'), sort_keys=True)
    print('%d files with particles that have others born' % len(timed))
    print('%d files with lines or streaks' % len(widths))
    if not a.widths:
        print('%d sources of particles in rooms, %d in figures, %d pictures not found' % (*count, missing))
    told.tell()
