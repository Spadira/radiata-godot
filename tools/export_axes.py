"""export_axes.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
Movements that set a part one axis at a time (kinds 10 to 15 of a track: place, turn as three angles, size), for every set in OUT/moves:
  OUT/moves_axes/NAME.json    (NAME = FILE_PART_NUMBER, or FILE for what stands in the figure's own file) movement -> node -> [[what, axis 0 x 1 y 2 z, form, before, after, keys], ..]; only where a set has such tracks
Mostly things of spells, rings, sparks and titles. Angles are radians. Keys: time, value, and with curves: in, out (motions.md of radiata-decomp).
port/axes.gd plays them. Run it again when there are new movements."""
import argparse, glob, json, os, re, struct
import export_people as E
import export_walk as W
from export_room import HERE

S = struct.unpack_from
# kind of a track -> what it sets, form of its keys, bytes of a key
AXES = {10: ('place', 'line', 8), 11: ('place', 'curve', 16), 12: ('turn', 'line', 8), 13: ('turn', 'curve', 16), 14: ('size', 'line', 8), 15: ('size', 'curve', 16)}


def axes(b):
    """node -> its tracks of one axis, out of one movement (a FAS piece)"""
    h, out = W.table(b), {}
    if h < 0 or S('<I', b, h + 24)[0] != 9:
        return out
    start = h - S('<I', b, h + 8)[0]
    for o in S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        node, count = W.name(b[q:q + 16]), S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, axis, _, kind, many, size = S('<BBBBhhi', b, q)
            if kind in AXES and many > 0 and axis < 3:
                what, form, wide = AXES[kind]
                out.setdefault(node, []).append([what, axis, form, before, after, W.keys(b, q + 16, many, W.VIEW, form, wide)])
            q += size
    return out


def write(to, name, found):
    """one file: movement -> node -> tracks. Gives how many tracks"""
    with open('%s/%s.json' % (to, name), 'w', encoding='utf8', newline='\n') as f:
        json.dump(found, f, ensure_ascii=False, separators=(',', ':'))
    return sum(len(t) for m in found.values() for t in m.values())


def main():
    """goes through every set in data/moves"""
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    sets = {}                                  # file of the figure -> [(part, number of the set)]
    for x in os.listdir(a.out + '/moves'):
        m = re.fullmatch(r'(\d+)_(\d+)_(\d+)\.json(\.gz)?', x)
        if m:
            sets.setdefault(int(m[1]), set()).add((int(m[2]), int(m[3])))
    to = a.out + '/moves_axes'
    os.makedirs(to, exist_ok=True)
    d, made, tracks = E.Image(a.iso, a.disc), 0, 0
    for i, (first, last, _) in enumerate(E.RANGES):
        d.index = E.opened(E.piece(d.list, 2 + i))
        for who in range(first, last + 1):
            at = E.number(who)
            if not at or at[2] not in sets:
                continue
            for part, x in sorted(sets.pop(at[2])):
                b, found = d.person(at[1], part, x, at[2]), {}
                for k in range(0, len(E.parts_of(b)) if b else 0, 2):      # movement n is piece 2n
                    p = E.piece(b, k)
                    got = axes(p) if p else {}
                    if got:
                        found[k // 2] = got
                if found:
                    made += 1
                    tracks += write(to, '%d_%d_%d' % (at[2], part, x), found)
    for x in os.listdir(a.out + '/moves'):      # movements in the figures' own files, as export_walk.figure finds them
        file, found = x.split('.')[0], {}
        if not file.isdigit():
            continue
        folder = next(iter(glob.glob('%s/kods/%04d_*' % (a.disc, int(file)))), None)
        for p in sorted(glob.glob(folder + '/*kods/_raw.bin')) if folder else ():
            for number, b in W.pack(open(p, 'rb').read()).items():
                if number not in found and W.motion(b):
                    found[number] = axes(b)
        found = {k: v for k, v in found.items() if v}
        if found:
            made += 1
            tracks += write(to, file, found)
    print(made, 'sets with', tracks, 'tracks of one axis; not found', list(sets)[:9])


if __name__ == '__main__':
    main()
