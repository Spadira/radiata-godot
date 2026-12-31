"""export_parts.py -- parts of people that are only there for a while: the healing stone and star of a mage, food in a hand, wings.
battle/parts.json    {first: figure -> parts that are not there at first (a list also when there are none), turn: figure -> part -> how it turns to the camera (1 round x, 2 y, 4 z),
                      sets: set of movements -> movement -> part -> how solid and coloured it is (as in marks.json)}
battle/parts_more.json   {first of figures that only colour theirs, turn of all, more: the same for parts that are only coloured or more or less clear; what a movement does not name of them stays; also all parts
                      of the things of the story from file 1997 on, that scripts put into a room as somebody: a lamp, a painted ghost with a pen of light}
Goes through the sets of movements that are in moves/. Needs RADIATA_DISC and RADIATA_ISO, as the other export tools, and radiata-decomp beside this folder."""
import collections, json, os, re
import export_fight_show as F
P, R, disc, DATA = F.P, F.R, F.disc, F.DATA
EFFECTS = 1997                                                                  # from this file on: sparks, missiles and things of the story; in fights marks.json has them
AT_REST = {'1', '51'}                                                           # standing, in fights and elsewhere


# every figure whose movements are in data/moves
def main():
    """all sets of movements that people use -> the two files"""
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places, owners, last = P.Image(iso, folder), disc.sectors(folder), {}, None
    for who in range(1, 8000):
        try:
            i, n, file = P.number(who)
        except TypeError:                                                       # no such person
            continue
        owners.setdefault(file, (i, n))
    sets, found = collections.defaultdict(set), re.compile(r'(\d+)_(\d+)_(\d+)\.json(\.gz)?$')
    for f in os.listdir(DATA + '/moves'):
        m = found.match(f)
        if m and int(m[1]) in owners:
            sets[int(m[1])].add((int(m[2]), int(m[3])))
    out = dict(first={}, turn={}, sets={}, more={})
    for file in sorted(sets):
        i, n = owners[file]
        if i != last:
            image.index, last = P.opened(P.piece(image.list, 2 + i)), i
        begins, rests = collections.defaultdict(set), collections.defaultdict(set)
        for part, x in sorted(sets[file]):
            b = image.person(n, part, x, file)
            for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                one = P.piece(b, k)
                parts = {a: v for a, v in F.shown(one).items() if not a.upper().startswith('SHADOW')} if one else {}
                for a, v in parts.items():
                    if 'solid' not in v:                                        # only coloured, or more or less clear: the flags one saves at
                        begins[a].add(True)
                        continue
                    there = v['solid'][3][0][1] > 0
                    begins[a].add(there)
                    if str(k // 2) in AT_REST:
                        rests[a].add(there)
                for where, there in (('sets', True), ('more', False)):
                    some = {a: v for a, v in parts.items() if ('solid' in v and file < EFFECTS) == there}
                    if some:
                        out[where].setdefault('%d_%d_%d' % (file, part, x), {})[k // 2] = some
        gone = [a for a in begins if (rests[a] or begins[a]) == {False}]
        if begins:
            out['first'][file] = gone
            b = disc.outfits(iso, places[file])[0]
            o = next(o for o, t, _ in R.chunks(b) if t == 'FSS')
            turn = {x['name']: b[o + x['at'] + 0x1c] >> 4 & 7 for x in R.nodes(b, o) if x['name'] in begins}
            if any(turn.values()):
                out['turn'][file] = {a: v for a, v in turn.items() if v}
    named = {s.split('_')[0] for s in out['sets']}                               # who has parts that come and go; the others only colour theirs
    split = lambda k, ours: {f: v for f, v in out[k].items() if (str(f) in named) == ours}
    for file, one in (('parts', dict(first=split('first', True), turn=split('turn', True), sets=out['sets'])), ('parts_more', dict(first=split('first', False), turn=out['turn'], more=out['more']))):
        json.dump(one, open('%s/battle/%s.json' % (DATA, file), 'w', newline='\n'), separators=(',', ':'))
    print('%d figures with parts that come and go, %d sets of movements, %d movements' % (len(out['first']), len(out['sets']), sum(map(len, out['sets'].values()))))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
