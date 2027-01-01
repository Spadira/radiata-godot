"""finds.py ISO [ROOM ...] | ISO -csv FILE | ISO -item WORDS -- everything a kick brings out of the objects of a room: thing or money, the object, how often. Rooms are hex. Reads only.
A find is a script 2.N of the room, started by a kick against the object: it opens window 24 (a thing) or 10 (money) and keeps a two-bit flag: 0 = still there, 2 = it was nothing (never happens, every chance is 100 in 100), 3 = taken.
Flags bb8-f9f are emptied every day, so those finds come back. Where one object holds several things a roll decides (`share`).
What the tool gets wrong, because it does not follow the questions of the scripts, stands corrected in by_hand.csv."""
import collections, csv, os, re, sys
import by_hand
from concurrent.futures import ProcessPoolExecutor
import disc, storyscript, shops

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

def finds(D, room):
    """(script, object, [(thing, count, dagols, roll)], flag) of a room"""
    for name, _, data in disc.pieces(D.file(206 + room)):
        if name[:2] != '2.': continue
        for at in storyscript.scripts(data):
            L = storyscript.Script(data, at).lines; got = []; flag = None; part = None
            for i, x, _, _ in L:
                m = re.match(r'room_motion .*"(EVA_[^"]+)"', x)
                if m and (part is None or 'treasure' in m[1]): part = m[1]
                m = re.match(r'if flag ([0-9a-f]+)\.\.[0-9a-f]+ > 1 goto', x); flag = m[1] if m else flag
                m = re.match(r'window (24|10) order 7 (.+)$', x)
                if m:
                    p = [shops.number(z) for z in m[2].split()]
                    got.append((p[0] & 0xffff, p[0] >> 16) if m[1] == '24' else (0, p[-1]))
            if got: yield name, part or '', got, flag or ''

def of_rooms(a):
    """the finds of some rooms, in a process of their own: unpacking takes the time"""
    path, rooms = a; D = disc.Disc(path); return [(r, *x) for r in rooms for x in finds(D, r)]

def main():
    p = [x for x in sys.argv[1:] if x[0] != '-']
    if not p: sys.exit(__doc__)
    D = disc.Disc(p[0]); out = p.pop(1) if '-csv' in sys.argv else None; word = p.pop(1).lower() if '-item' in sys.argv else None
    rooms = {int(r['room']): r['name'] for r in csv.DictReader(open(os.path.join(ROOT, 'docs', 'rooms.csv'), encoding='utf-8')) if r['room'].isdigit()}
    things = dict(enumerate(shops.Shops(D).name)); rows = []
    want = [int(x, 16) for x in p[1:]] or list(range(1, 1000)); n = 6 if len(want) > 9 else 1
    with ProcessPoolExecutor(n) as pool: found = sorted((x for L in pool.map(of_rooms, [(p[0], want[i::n]) for i in range(n)]) for x in L), key=lambda x: (x[0], x[1]))
    for r, script, part, got, flag in found:
        for (thing, count), k in collections.Counter(got).items():
            rows.append(['%x' % r, rooms.get(r, ''), script, part, thing or '', things.get(thing, '') if thing else 'dagols', count,
                         '%d of %d' % (k, len(got)) if k < len(got) else '', flag, 'every day' if flag and 0xbb8 <= int(flag, 16) < 0xfa0 else 'once'])
    if word: rows = [x for x in rows if word in str(x[5]).lower()]
    head = 'room name script object thing what count share flag comes_back'.split()
    by_hand.correct('finds.csv', head, rows, lambda r: '%s %s %s' % (r[0], r[2], r[4] or r[6]))
    if out:
        with open(out, 'w', encoding='utf-8', newline='') as f: w = csv.writer(f, lineterminator='\n'); w.writerow(head); w.writerows(rows)
    else:
        for x in rows: print(' | '.join(map(str, x)))
    print(len(rows), 'finds')

if __name__ == '__main__': main()
