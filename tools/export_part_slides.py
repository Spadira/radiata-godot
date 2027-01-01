"""export_part_slides.py -- parts of figures whose picture slides or of whose colour a movement changes one axis only: wings, rings of wind.
battle/part_slides.json   {set of movements -> movement -> part -> [[what, axis, track], ..]}; what: slide (of the picture), stream (second shift of the object), colour; the first shift is in figure_sparks.json (export_marks_more.py)
Values that stay the same in every movement are left out: the part's own file has them. Goes through the sets in moves/; needs RADIATA_DISC and RADIATA_ISO, as the other export tools."""
import collections, json, os, re
import export_fight_show as F
import export_walk as W
P, disc, DATA, S = F.P, F.disc, F.DATA, W.S


# Most body movements contain only joint transforms. Check the track headers
# before decoding all keys and constructing world matrices in W.moving.
WANTED = {kind for kind, (what, single, _, _) in W.ROOM.items()
          if what in ('slide', 'stream') or what == 'colour' and single}


def relevant(b, start, offsets):
    for offset in offsets:
        node = start + offset
        q = node + 32
        for _ in range(S('<h', b, node + 20)[0]):
            kind, many, size = S('<hhi', b, q + 4)
            if kind in WANTED and many > 0 and (not 65 <= kind <= 75 or b[q + 13] == 2):
                return True
            q += size
    return False


def slides(b):
    """part -> its tracks of these kinds in one movement"""
    scene, names, h = {}, [], W.table(b)
    start = h - S('<I', b, h + 8)[0]
    offsets = S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30)
    if not relevant(b, start, offsets):
        return {}
    for o in offsets:
        names.append(W.name(b[start + o:start + o + 16]))
    names = list(dict.fromkeys(names))
    got = W.moving(b, [dict(name=n, rest=[], rot=[0, 0, 0, 1], pos=[0] * 3, scale=[1] * 3, rot2=[0, 0, 0, 1], pos2=[0] * 3, scale2=[1] * 3) for n in names]) if names else None
    for i, *_, tracks in got['nodes'] if got else ():
        mine = [[t[0], t[1], t[2:]] for t in tracks if t[0] in ('slide', 'stream') or t[0] == 'colour' and t[1] >= 0]
        if mine:
            scene[names[i]] = mine
    return scene


def main():
    """all sets of movements -> the file"""
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, owners, last, out = P.Image(iso, folder), {}, None, {}
    for who in range(1, 8000):
        try:
            i, n, file = P.number(who)
        except TypeError:                                                       # no such person
            continue
        owners.setdefault(file, (i, n))
    found, sets = re.compile(r'(\d+)_(\d+)_(\d+)\.json(\.gz)?$'), collections.defaultdict(set)
    for f in os.listdir(DATA + '/moves'):
        m = found.match(f)
        if m and int(m[1]) in owners:
            sets[int(m[1])].add((int(m[2]), int(m[3])))
    for file in sorted(sets, key=lambda f: owners[f]):
        i, n = owners[file]
        if i != last:
            image.index, last = P.opened(P.piece(image.list, 2 + i)), i
        for part, x in sorted(sets[file]):
            b = image.person(n, part, x, file)
            all_ = {k // 2: slides(one) for k in range(0, len(P.parts_of(b)) if b else 0, 2) if (one := P.piece(b, k))}
            useful = {(a, t[0], t[1]) for v in all_.values() for a, ts in v.items() for t in ts if len({k[1] for k in t[2][3]}) > 1}
            some = {k: s for k, v in all_.items() if (s := {a: m for a, ts in v.items() if (m := [t for t in ts if (a, t[0], t[1]) in useful])})}
            if some:
                out['%d_%d_%d' % (file, part, x)] = some
                print(file, part, x, {k: {a: [t[:2] for t in ts] for a, ts in v.items()} for k, v in some.items()} if len(str(some)) < 3000 else len(some), flush=True)
    json.dump(out, open(DATA + '/battle/part_slides.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d sets of movements' % len(out))


if __name__ == '__main__':
    main()
