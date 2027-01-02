"""export_blend_moves.py -- when the colours of a figure's pictures go over into others by its movements: armour that glows and fades, wood that burns down.
data/blend_moves.json   {own: figure -> [length, {node: tracks}] of the movement it has always (part 6), sets: set of movements -> movement -> {node: tracks}}
tracks: [[number of the blend as in blends.json, [form, before, after, keys in percent]], ..]; only of parts whose share ever changes. Goes through the figures of blends.json and the sets in moves/.
Run it after export_blends.py. Needs RADIATA_DISC and RADIATA_ISO, as the other export tools."""
import json, os, re
import told
from concurrent.futures import ProcessPoolExecutor
import disc
import export_blends as B
import export_walk as W
import export_people as P
from export_room import HERE

S, KINDS, OWN = W.S, {76: ('line', 1), 77: ('line', 1), 78: ('curve', 1)}, 6     # the first of them is a value that is only put in place


def tracks(b):
    """(length, node -> tracks) of one movement"""
    out, h = {}, W.table(b)
    if h < 0:
        return 0, out
    start = h - S('<I', b, h + 8)[0]
    for o in S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        node, count = W.name(b[q:q + 16]), S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, _, _, kind, many, size = S('<BBBBhhi', b, q)
            if kind in KINDS and many > 0:                                      # 16 bytes before the keys name the picture
                form = KINDS[kind][0]
                each = (size - 32) // many if many == 1 else 8 if form == 'line' else 16
                keys = [[round(v, 4) for v in S('<%df' % (2 if form == 'line' else 4), b, q + 32 + k * each)] for k in range(many)]
                out.setdefault(node, []).append([S('<I', b, q + 20)[0], [form, before, after, keys]])
            q += size
    return S('<f', b, h + 28)[0], out


def numbered(found, blends):
    """the same with the number of the blend instead of that of its picture: of several the first counts (Mesh_FindPictureEffect)"""
    out = {}
    for node, ts in found.items():
        named = [[next((x[0] for x in blends.get(node, []) if x[4] == picture), None), t] for picture, t in ts]
        if any(n is not None for n, _ in named):
            out[node] = [x for x in named if x[0] is not None]
    return out


def convert(group):
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    out, image, last = dict(own={}, sets={}), P.Image(iso, folder), None
    places = image.at
    moves = lambda ts: any(len({k[1] for k in t[1][3]}) > 1 for t in ts)
    for file, (i, n), files in group:
        if i != last:
            image.index, last = P.opened(P.piece(image.list, 2 + i)), i
        b = disc.outfits(iso, places[file])[0]
        names = [x['name'] for x in B.R.nodes(b, next(o for o, t, _ in B.R.chunks(b) if t == 'FSS'))]
        blends = {names[int(k)]: v for k, v in B.of_pictures(b, HERE + '/data').items()}
        one = P.piece(image.person(n, OWN, 1, file) or b'', 2)
        if one:
            length, found = tracks(one)
            found = numbered({a: t for a, t in found.items() if moves(t)}, blends)
            if found:
                out['own'][str(file)] = [length, found]
        for f in files:
            m = re.match(r'%d_(\d+)_(\d+)\.json' % file, f)
            if m and int(m[1]) != OWN:
                b = image.person(n, int(m[1]), int(m[2]), file)
                all_ = {str(k // 2): numbered(tracks(P.piece(b, k))[1], blends) for k in range(0, len(P.parts_of(b)) if b else 0, 2) if P.piece(b, k)}
                loud = {a for v in all_.values() for a, t in v.items() if moves(t)}
                some = {k: s for k, v in all_.items() if (s := {a: t for a, t in v.items() if a in loud})}
                if some:
                    out['sets']['%d_%s_%s' % (file, m[1], m[2])] = some
    return out


def main():
    """all figures -> the file"""
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    have = {int(k.split('_')[0]) for k in json.load(open(HERE + '/data/blends.json'))}
    owners, out = {}, dict(own={}, sets={})
    for who in range(1, 8000):
        try:
            i, n, file = P.number(who)
        except TypeError:                                                       # no such person
            continue
        if file in have:
            owners.setdefault(file, (i, n))
    # Index once, keeping each figure's original directory order and stable output order.
    files = {}
    for name in os.listdir(HERE + '/data/moves'):
        files.setdefault(name.partition('_')[0], []).append(name)
    jobs = [(file, where, files.get(str(file), [])) for file, where in sorted(owners.items(), key=lambda x: x[1])]
    if jobs:
        workers = min(6, told.WORKERS, len(jobs))
        size = (len(jobs) + workers - 1) // workers
        with ProcessPoolExecutor(workers) as pool:
            for part in pool.map(convert, [jobs[i:i + size] for i in range(0, len(jobs), size)]):
                for key in out:
                    out[key].update(part[key])
    json.dump(out, open(HERE + '/data/blend_moves.json', 'w', newline='\n'), separators=(',', ':'))
    print({k: v[0] for k, v in out['own'].items()}, {k: {m: list(a) for m, a in v.items()} for k, v in out['sets'].items()})


if __name__ == '__main__':
    main()
