"""doors.py ISO [ROOM ...] | ISO -to ROOM ... | ISO -check -- every door of the game: number on the floor, the room behind it, by which entry one comes in, and what must hold.
Rooms are hex. -to lists the doors that lead to these rooms. Records with one number stand side by side: the first whose four conditions all hold counts (Doors_Update).
`script n` = the door runs the room's own script 2.n of kind 3 instead of the usual way through; room 0 = it leads nowhere by itself. Reads only."""
import csv, os, struct, sys
import disc, storyscript

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); ROOMS = range(1, 1000)

def doors(D, room):
    """(number, room behind, entry, script, [(kind, a, b)]) of a room; None without a table"""
    for name, kind, d in disc.pieces(D.file(206 + room)):
        if kind != 'RBAD': continue
        count, at = struct.unpack_from('<II', d, 8); assert at + 40 * count <= len(d), 'room %x' % room
        for i in range(count):
            o = at + 40 * i; w = struct.unpack_from('<8I', d, o); k = d[o + 32:o + 36]; to, = struct.unpack_from('<H', d, o + 36)
            yield d[o + 38] & 63, to & 1023, to >> 10, d[o + 39], [(k[j], w[2 * j], w[2 * j + 1]) for j in range(4)]

def said(c):
    """the conditions in words; one that always holds is left out"""
    out = [storyscript.condition(*x) for x in c if x != (0, 0, 0)]
    return ' and '.join(out) or 'always'

def main():
    if len(sys.argv) < 2: sys.exit(__doc__)
    D = disc.Disc(sys.argv[1]); a = sys.argv[2:]
    names = {int(r['room']): r['name'] for r in csv.DictReader(open(os.path.join(ROOT, 'docs', 'rooms.csv'), encoding='utf-8')) if r['room'].isdigit()}
    call = lambda r: '%x %s' % (r, names.get(r, '')) if r else '0'
    want = {int(x, 16) for x in a if x[0] != '-'}; n = rooms = 0
    for r in ROOMS:
        if want and '-to' not in a and r not in want: continue
        L = list(doors(D, r)); n += len(L); rooms += bool(L)
        if '-check' in a: [said(x[4]) for x in L]; continue
        L = [x for x in L if '-to' not in a or x[1] in want]
        if L: print(call(r))
        for number, to, entry, script, c in L: print('  door %-2d -> %s, entry %d%s: %s' % (number, call(to), entry, ', script %d' % script if script else '', said(c)))
    if '-check' in a: print(n, 'doors in', rooms, 'rooms, all read')

if __name__ == '__main__': main()
