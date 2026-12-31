"""export_wild.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
What wild creatures, guards and things outside need, straight from the image of the disc; run it after export_people.py:
  OUT/scripts/wild/1009.json    set of behaviour -> kind (2 what it does, 12 kicked, 13 talked to, text) -> number -> script. The room orders the set
                                together with the figure: script 99 of the room, command 20
  OUT/scripts/wild_bodies.json  number -> shape to bump into (as in bodies.json), speed: how fast it turns, stops: with this much of a turn left it does not walk
  OUT/moves/1395_1_19.json      sets of movements that rooms and these scripts order for them"""
import argparse, glob, json, os
from concurrent.futures import ProcessPoolExecutor
import export_people as P
from export_people import S, disc, piece, opened, raw, parts_of, script, scripts, commands, text, letters
import told

RANGES = [r for r in P.RANGES if r[0] > 1000]


class Wild(P.Image):
    """like Image, but its people are those of one of the other ranges"""
    # who: number of the creature
    def __init__(self, iso, folder, who):
        super().__init__(iso, folder)
        i, self.n, self.file = P.number(who)
        self.index = opened(piece(self.list, 2 + i))

    # as in export_people.py, for this creature's file
    def person(self, n, part, i, file=None):
        return super().person(n, part, i, file or self.file)


# body, scripts and movements of one creature
def one(job):
    who, wanted, iso, folder, out = job
    d = Wild(iso, folder, who)
    b = next((x for x in (d.person(d.n, 0, i) for i in range(8)) if x), b'')
    values = opened(piece(b, 0)) if b else b''
    shape = P.body(d, d.n) if b else None
    if shape:
        shape['speed'], shape['stops'], shape['bits'] = *(round(x, 5) for x in S('<2f', values, 12)), S('<I', values, 0x60)[0]
    of, sets, wanted = letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR)), {}, set(wanted)
    table = piece(d.index, d.n * 10 + 1 + P.EVENTS)
    for k in range(len(raw(table)[1]) - 1 if table[:4] == b'Kods' else 0):
        b = d.person(d.n, P.EVENTS, k)
        if not b:
            continue
        own = {4: scripts(piece(b, 0)), 2: scripts(piece(b, 2)), 'text': text(opened(piece(b, 1)), of)}
        for kind, i in ((13, 4), (12, 5)):
            s = script(piece(b, i))
            if s:
                own[kind] = {0: s}
        own = {kind: x for kind, x in own.items() if x}
        if own:
            sets[k] = own
        for kind in (2, 4, 12, 13):
            for s in own.get(kind, {}).values():
                for op, bits, a in commands(s):
                    if op == 0x20 and not bits & 1 and bits >> 6 < 2 and a:
                        k_ = 1 + (a[0] & 1) + (a[0] >> 1 & 1)
                        for place in range(8):
                            if a[0] >> 2 + place & 1 and k_ < len(a):
                                wanted.add((a[k_] >> 10 & 63, a[k_] & 0x3ff))
                                k_ += 1
    if sets:
        json.dump(sets, open('%s/scripts/wild/%d.json' % (out, who), 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    made = 0
    for part, x in sorted(wanted):
        name = '%s/moves/%d_%d_%d.json' % (out, d.file, part, x)
        if os.path.exists(name) or os.path.exists(name + '.gz'):
            continue
        b, moves = d.person(d.n, part, x), {}
        for k in range(0, len(parts_of(b)), 2):
            m = P.motion(piece(b, k)) if piece(b, k) else None
            if m:
                moves[k // 2] = m
        if moves:
            made += 1
            json.dump(moves, open(name, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    return who, shape, len(sets), sum(len(x.get(2, {})) for x in sets.values()), made


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=P.HERE + '/data')
    a = a.parse_args()
    os.makedirs(a.out + '/scripts/wild', exist_ok=True)
    roles = {}
    for f in glob.glob(a.out + '/scripts/rooms/*.json'):
        for s in json.load(open(f, encoding='utf8')).values():
            for who, sets in P.ordered(s).items():
                roles.setdefault(who, set()).update(sets)
    with ProcessPoolExecutor(told.WORKERS) as pool:
        found = list(pool.map(one, [(who, sorted(roles.get(who, ())), a.iso, a.disc, a.out) for first, last, _ in RANGES for who in range(first, last + 1)], chunksize=8))
    json.dump({x[0]: x[1] for x in found if x[1]}, open(a.out + '/scripts/wild_bodies.json', 'w'), separators=(',', ':'))
    print('%d figures with %d sets of behaviour, %d scripts; %d shapes; %d further sets of movements' % (sum(x[2] > 0 for x in found), sum(x[2] for x in found), sum(x[3] for x in found), sum(x[1] is not None for x in found), sum(x[4] for x in found)))
