"""export_carried_lamps.py --out FOLDER [--disc FOLDER] [--iso FILE]
Lamps that people and things carry: they stand in the file of the figure and go into the one list of lamps beside those of the room (Scene_Build 0023a480, kind 2; Lights_Prepare 001e63e0).
  FOLDER/carried_lamps.json
    figures  file of the figure -> its lamps: the numbers of lamps.json (export_lamps.py), and turned (its light comes from its place, not along its own axis), first (counts before all others),
             colour, and place, target and axis as they are in the figure at rest
    moves    set of movements (FILE_PART_PIECE) -> movement -> number of the node -> [["lamp" or "lamp colour", axis or -1, [form, before, after, keys]], ..] (Motion_SetValues 002203f0, kinds 48 to 55)
    rooms    room -> "lit" and "unlit" -> number of the node -> bits: the meshes a carried lamp can reach and room_lights.json does not name. Those are the lit ones of rooms without a lamp of their own, and those that
             are not lit: a lamp worked out for every corner reaches them too (Mesh_SetLight 0020c770)
    people   file of the figure -> number of the node -> bits: the meshes of everybody that are not lit, for the same reason; the lit ones stand in room_lights.json
--moves: only `moves` is made anew, the rest is taken from data/carried_lamps.json as it is.
Port: carried_lamps.gd. Needs RADIATA_DISC and RADIATA_ISO, or the options."""
import argparse
import glob
import json
import os
import struct
from concurrent.futures import ProcessPoolExecutor

import disc
import export_marks_more as M
import export_people as P
import export_walk as W
import roomfile as R
import told
from export_person import FIRST, LAST
from export_room import file_of

S = R.S
# kind of a track -> (what, one axis?, numbers in a key, straight keys?)
KINDS = {48: ('lamp', 0, 1, True), 49: ('lamp', 0, 1, True), 50: ('lamp', 0, 1, False), 51: ('lamp colour', 0, 3, True), 52: ('lamp colour', 0, 3, True), 53: ('lamp colour', 0, 3, False),
         54: ('lamp colour', 1, 1, True), 55: ('lamp colour', 1, 1, False)}


def lamps(b):
    """the lamps in the tree of a figure"""
    tree = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    if tree is None or b'TGIL' not in b:
        return []
    nodes = R.nodes(b, tree)
    world, out = R.world(nodes), []
    for i, n in enumerate(nodes):
        p = n['mesh']
        if n['kind'] != 2 or b[p:p + 4] != b'TGIL':
            continue
        d, looks_at = b[p + 16:p + 0x60], S('<i', b, p + 20)[0]
        f = lambda o: round(S('<f', d, o)[0], 5)
        at = lambda k: [round(float(x), 2) for x in world[k][0][:3, 3]]
        out.append(dict(node=i, name=n['name'], looks_at=looks_at, place=at(i), target=at(looks_at) if 0 < looks_at < len(nodes) else None, axis=[round(float(x), 4) for x in world[i][0][:3, 1]],
                        kind=d[0] & 3, corner=d[0x3b], fades=d[2], fade=d[0x38], strength=f(0x14), half=f(0x20), full=f(0x18), edge=f(0x1c), least=f(0x2c), reach=f(0x30), ends=d[0x3a],
                        who=S('<I', d, 0x34)[0], shadow=d[0x39], dark=f(0x3c), below=d[0x42], turned=d[1], first=d[3], colour=[f(8), f(12), f(16)]))
    return out


def figure(job):
    """(file, its place in the image, the image) -> [(name of the figure, its lamps)]"""
    number, place, iso = job
    try:
        return [(str(number) + ('_%d' % k if k else ''), l) for k, b in enumerate(disc.outfits(iso, place)) for l in [lamps(b)] if l]
    except (struct.error, IndexError):                        # what is no figure
        return []


def unlit(job):
    """(file, its place in the image, the image, bits of the lamps worked out for every corner) -> [(name of the figure, node -> bits)]"""
    number, place, iso, corner = job
    try:
        return [(str(number) + ('_%d' % k if k else ''), of) for k, b in enumerate(disc.outfits(iso, place)) for of in [meshes(b, 0, corner)['unlit']] if of]
    except (struct.error, IndexError):                        # what is no figure
        return []


def meshes(b, every, corner):
    """"lit" and "unlit" -> node -> bits of the meshes the lamps with these bits can reach"""
    kinds, out = list(R.chunks(b)), dict(lit={}, unlit={})
    tree = next((o for o, t, _ in kinds if t == 'FSS'), None)
    if tree is None:
        return out
    known = {o for o, t, _ in kinds if t == 'FPS'}
    for i, n in enumerate(R.nodes(b, tree)):
        p = n['mesh']
        if n['kind'] in (1, 8) and p in known:
            bits = S('<I', b, tree + n['at'] + 0x10)[0]
            lit = b[p + 16 + 0x3e]
            if bits & (every if lit else corner):
                out['lit' if lit else 'unlit'][str(i)] = bits
    return out


def tracks(b, known):
    """node -> what the movement b does to its lamp"""
    h, out = W.table(b), {}
    if h < 0:
        return out
    start = h - S('<I', b, h + 8)[0]
    for o in S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        node, count = known.get(W.name(b[q:q + 16])), S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, axis, _, kind, many, size = S('<BBBBhhi', b, q)
            if node is not None and kind in KINDS and many > 0:
                what, single, wide, straight = KINDS[kind]
                out.setdefault(node, []).append([what, axis if single else -1, ['line' if straight else 'curve', before, after, M.keys(b, q + 16, many, wide, straight)]])
            q += size
    return out


def moves(iso, folder, carriers):
    """set of movements -> movement -> node -> tracks, for everybody whose figure has a lamp"""
    image, out, last = P.Image(iso, folder), {}, None
    for first, end, _ in P.RANGES:
        for who in range(first, end + 1):
            i, n, file = P.number(who)
            known = {l['name']: l['node'] for name, all_ in carriers.items() if int(name.split('_')[0]) == file for l in all_}
            if not known:
                continue
            print('figure %d, file %d: %s' % (who, file, known))
            if i != last:
                image.index, last = P.opened(P.piece(image.list, 2 + i)), i
            for part in (1, 2, 3, 4, 5, 6):                   # usual movements, own ones, fights, volty films, scenes, what runs with the figure
                table = P.piece(image.index, n * 10 + 1 + part)
                for x in range(len(P.raw(table)[1]) - 1 if table[:4] == b'Kods' else 0):
                    b = image.person(n, part, x, file)
                    for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                        one = P.piece(b, k)
                        found = tracks(one, known) if one else {}
                        if found:
                            out.setdefault('%d_%d_%d' % (file, part, x), {})[k // 2] = found
    return out


def room(job):
    """(number, folder of the disc, bits of all carried lamps, bits of those worked out for every corner) -> (it in hex, "lit" and "unlit" -> node -> bits)"""
    number, folder, every, corner = job
    here = glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file_of(number)))
    if not here:
        return '%x' % number, {}
    return '%x' % number, meshes(open(here[0], 'rb').read(), every, corner)


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', required=True)
    a.add_argument('--moves', action='store_true')
    a = a.parse_args()
    if a.moves:
        have = json.load(open(os.path.join(P.HERE, 'data', 'carried_lamps.json'), encoding='utf8'))
        have['moves'] = moves(a.iso, a.disc, have['figures'])
        with open(a.out + '/carried_lamps.json', 'w', encoding='utf8', newline='\n') as f:
            json.dump(have, f, ensure_ascii=False, separators=(',', ':'))
        raise SystemExit('%d sets of movements change a lamp' % len(have['moves']))
    places = disc.sectors(a.disc)
    with ProcessPoolExecutor(told.WORKERS) as pool:
        figures = {k: l for all_ in pool.map(figure, [(n, places[n], a.iso) for n in range(FIRST, LAST + 1) if n in places], chunksize=16) for k, l in all_}
        every = corner = 0
        for l in (l for all_ in figures.values() for l in all_):
            every |= l['who']
            corner |= l['who'] if l['corner'] else 0
        people = {k: of for all_ in pool.map(unlit, [(n, places[n], a.iso, corner) for n in range(FIRST, LAST + 1) if n in places], chunksize=16) for k, of in all_}
        rooms = {k: v for k, v in pool.map(room, [(n, a.disc, every, corner) for n in range(1, 0x400)], chunksize=16) if v}
    lights = os.path.join(P.HERE, 'data', 'room_lights.json')
    known = json.load(open(lights, encoding='utf8')) if os.path.exists(lights) else {}
    rooms = {k: {how: {n: bits for n, bits in of.items() if n not in known.get(k, {}).get('parts', {})} for how, of in v.items()} for k, v in rooms.items()}
    rooms = {k: v for k, v in rooms.items() if any(v.values())}
    changes = moves(a.iso, a.disc, figures)
    with open(a.out + '/carried_lamps.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(figures=figures, moves=changes, rooms=rooms, people=people), f, ensure_ascii=False, separators=(',', ':'))
    print('%d figures with a lamp, %d sets of movements that change them, %d meshes in %d rooms besides those of room_lights.json, unlit meshes on %d figures' % (len(figures), len(changes), sum(len(of) for v in rooms.values() for of in v.values()), len(rooms), len(people)))
