"""export_hair.py [--disc FOLDER] [--iso FILE] [--out FOLDER] [--count] [FILE ...]
Hair and cloth of the figures (skirts, cloaks, tassels, ears, tails): the points, the pieces between them, the bodies they are pushed out of and the
walls they may not pass, as the disc has them (scene nodes of kind 17 to 20 hex). Writes OUT/hair/<figure>.json for every figure that has any, and
OUT/hair/index.json with their names. Without a file: all figures. --count writes nothing and only says what there is. Read by godot/port/hair.gd.
  hairs: node, how strictly it follows the motion, push, the node that can switch it off, 1 = bones are turned late,
         points [node, wall, weight, radius, pull to the motion, brake, pull to the normal turn, 1 = held, bits],
         pieces [from, to, stiffness, radius, 1 = spring, bits, share left out at the start, at the end, shift x y z, size x y z], bodies [nodes]
  bodies: node -> [1 capsule or 2 ball, radius, length, speed lost]     walls: node -> [1 plane, 2 box, 3 rectangle, speed lost, half sides ..]
  winds: node -> [1 tube, strength, random part, radius, reach]
OUT/hair/rooms.json: room -> the winds that blow there on everybody's hair, [strength, random part, direction x y z] each (scene nodes of kind 1d)."""
import argparse, glob, json, os, re, struct, sys
import numpy as np
from concurrent.futures import ProcessPoolExecutor
import disc
import roomfile as R
from export_room import HERE
import told

S = struct.unpack_from
FIRST, LAST = 1083, 2293
NEW = 0x4cf139d0                    # marks the newer form of a wall's piece


def hair(b, at):
    """one node of kind 17: Hair_SetData"""
    stiff, px, py, pz, points, pieces, bodies, late, switch = S('<4f3H2B', b, at)
    q, off = at + 0x18, 0
    if switch:
        off, = S('<I', b, q)
        q += 4
    ps = []
    for _ in range(points):
        node, wall, weight, radius, motion, brake, normal = S('<2I5f', b, q)
        f = b[q + 0x1c:q + 0x24]
        bits = (f[1] != 0) | (f[2] != 0) << 1 | (f[3] != 0) << 2 | (wall != 0) << 3 | (f[4] != 0) << 4 | (f[6] != 0) << 5 | (f[7] != 0) << 6
        ps.append([node, wall, weight, radius, motion, brake, normal, int(f[0] != 0), bits, f[5]])
        q += 0x24
    long_ = b[q + 0x1a] != 0 if q + 0x1b <= len(b) else False
    ls = []
    for _ in range(pieces):
        a, c, k, r, cut0, cut1 = S('<2I4f', b, q)
        bits = int(b[q + 0x19] != 0) | (2 if cut0 or cut1 else 0)
        row = [a, c, k, r, int(b[q + 0x18] != 0), bits, cut0, cut1]
        if long_:
            bits |= (4 if b[q + 0x1b] & 1 else 0) | (8 if b[q + 0x1b] >> 1 else 0)
            row[5] = bits
            row += S('<6f', b, q + 0x1c)
        ls.append(row)
        q += 0x34 if long_ else 0x1c
    # every point takes the pieces that begin at it, in the order of the file: that is the order they are worked in
    order = [j for i in range(points) for j, l in enumerate(ls) if l[0] == i]
    missing = [p[9] for i, p in enumerate(ps)] != [sum(l[0] == i for l in ls) for i in range(points)]
    return dict(stiff=stiff, push=[px, py, pz], off=off, late=late, points=[p[:9] for p in ps], pieces=[ls[j] for j in order], bodies=list(S('<%dI' % bodies, b, q))), missing, long_


def convert(name, b):
    """one figure: its name, its hair, walls and bodies (None = it has no hair), and how often each rare thing was met"""
    kinds = {o: t for o, t, _ in R.chunks(b)}
    tree = next((o for o, t in kinds.items() if t == 'FSS'), None)
    if tree is None:
        return name, None, {}
    ns = R.nodes(b, tree)
    out, seen = dict(hairs=[], bodies={}, walls={}, winds={}), {}
    for i, n in enumerate(ns):
        k, at = n['kind'], n['mesh'] + 0x10
        seen[k] = seen.get(k, 0) + 1 if 0x17 <= k <= 0x20 else 0
        if k == 0x17:
            h, odd, long_ = hair(b, at)
            h['node'] = i
            out['hairs'].append(h)
            seen['odd'] = seen.get('odd', 0) + odd
            seen['long'] = seen.get('long', 0) + long_
            seen['late'] = seen.get('late', 0) + h['late']
            seen['off'] = seen.get('off', 0) + (h['off'] != 0)
            seen['stiff'] = seen.get('stiff', 0) + (h['stiff'] != 0)
            seen['push'] = seen.get('push', 0) + any(h['push'])
            for p in h['points']:
                for bit in range(7):
                    if p[8] >> bit & 1:
                        seen['p%d' % bit] = seen.get('p%d' % bit, 0) + 1
            for l in h['pieces']:
                for bit in range(4):
                    if l[5] >> bit & 1:
                        seen['l%d' % bit] = seen.get('l%d' % bit, 0) + 1
                seen['spring'] = seen.get('spring', 0) + l[4]
        elif k == 0x18:
            r, long, lost = S('<3f', b, at)
            out['bodies'][i] = [1, r, long, lost]
        elif k == 0x19:
            r, lost = S('<2f', b, at)
            out['bodies'][i] = [2, r, 0.0, lost]
        elif k == 0x1b:
            out['winds'][i] = [1, *S('<4f', b, at)]
        elif k == 0x1a:
            new = S('<I', b, at)[0] == NEW
            out['walls'][i] = [1, S('<f', b, at + 4)[0] if new else None]
        elif k == 0x1e:
            if S('<I', b, at)[0] == NEW:
                x, z, y, lost = S('<4f', b, at + 4)
            else:
                (x, z, y), lost = S('<3f', b, at), None
            out['walls'][i] = [2, lost, x, y, z]
        elif k == 0x20:
            new = S('<I', b, at)[0] == NEW
            out['walls'][i] = [3, *(S('<3f', b, at + 4) if new else (None, None, None))]
            seen['oldrect'] = seen.get('oldrect', 0) + (not new)
        if k in (0x1a, 0x1e):
            seen['oldwall'] = seen.get('oldwall', 0) + (out['walls'][i][1] is None)
    return name, out if out['hairs'] else None, {k: v for k, v in seen.items() if v}


def room_winds(folder):
    """room -> even winds; the wind blows along the node's own 0, -1, 0"""
    from rooms import room_of
    out = {}
    for f in glob.glob(folder + '/kods/*/0002_*.bin'):
        room = room_of(int(re.search(r'(\d+)_[^\\/]*[\\/]0002_', f)[1]))
        if room < 0:
            continue
        b = open(f, 'rb').read()
        for o, t, _ in R.chunks(b):
            if t != 'FSS':
                continue
            ns = R.nodes(b, o)
            for (m, _), n in zip(R.world(ns) if any(n['kind'] == 0x1d for n in ns) else [], ns):
                if n['kind'] == 0x1d:
                    out.setdefault('%x' % room, []).append([*S('<2f', b, n['mesh'] + 0x10), *(m[:3, :3] @ np.array([0, -1.0, 0])).tolist()])
    return out


def export(job):
    """all outfits of one figure file; for a process of its own"""
    number, place, iso = job
    try:
        files = disc.outfits(iso, place)
    except (struct.error, IndexError):
        return []
    return [convert(str(number) + ('_%d' % i if i else ''), b) for i, b in enumerate(files)]


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf8')
    a = argparse.ArgumentParser()
    a.add_argument('files', nargs='*')
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a.add_argument('--count', action='store_true', help='only say what there is')
    a = a.parse_args()
    if not os.path.isdir(a.disc + '/kods') or not os.path.isfile(a.iso):
        sys.exit('Set RADIATA_DISC (the extracted disc, the folder with "kods" in it) and RADIATA_ISO (its image), or give --disc and --iso')
    places = disc.sectors(a.disc)
    files = [n for n in (map(int, a.files) if a.files else range(FIRST, LAST + 1)) if n in places]
    os.makedirs(a.out + '/hair', exist_ok=True)
    names, all_ = [], {}
    with ProcessPoolExecutor(told.WORKERS) as ex:
        for name, h, seen in (x for one in ex.map(export, [(n, places[n], a.iso) for n in files]) for x in one):
            for k, v in seen.items():
                all_[k] = all_.get(k, 0) + v
            if h:
                names.append(name)
                if not a.count:
                    json.dump(h, open('%s/hair/%s.json' % (a.out, name), 'w', encoding='utf8', newline='\n'), separators=(',', ':'))
    if not a.files and not a.count:
        json.dump(room_winds(a.disc), open(a.out + '/hair/rooms.json', 'w', encoding='utf8', newline='\n'))
        json.dump(names, open(a.out + '/hair/index.json', 'w', encoding='utf8', newline='\n'))
    print(len(names), 'figures with hair or cloth;', all_)
