"""export_shape_sizes.py -- how large the striking shapes of missiles, blasts and lights are while their movements play, and which movements those are. Writes data/battle/shape_sizes.json:
sizes    file of the figure -> movement -> [[which of its striking shapes, as they stand in `balls` of missiles.json, which number (0 to 2 half sides, 3 radius), track as in export_fight_show.shown], ..]
trees    file of the figure -> the parts of the piece RTA in their order, as the game goes through them (Shapes_HitShapes): [name, kinds of its own shapes, kinds here and below, [places of its children in this list],
         [[1 = ball, 0 = box, three half sides or the radius three times, middle x y z], ..], radius and middle x y z of the ball round everything here and below]
people   person -> kind of figure, "" = all of them -> the same
second   figures whose sizes stand in a movement that is laid over the first one: set or figure -> movement or script -> place of the row in `sent` or `burst` of missiles.json -> that movement
acts     figure -> its script -> [from which step on it flies, [[movement (0 = the one before goes on), pictures (-1 = to its end, -2 = until something ends it), 1 or 0 = its shapes strike from now on or not, null = as before, [places in `burst` of what it leaves]], ..]], for scripts with more than one step
Kinds 324 to 331 of the tracks (Motion_SetValues of the game) and the piece RTA; docs/motions.md and docs/formats/rooms.md of radiata-decomp.
For all figures of battle/missiles.json, link_figures.json and used_things.json. Needs RADIATA_DISC and RADIATA_ISO, as the other export tools.
--into FOLDER writes the file there instead, --list prints one line for each figure."""
import glob, json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_battle as B
import export_missiles as M
import export_people as P
import export_walk as W
S = struct.unpack_from
DATA = os.path.join(HERE, '..', 'data')
SIZES = range(324, 332)                                                        # each number has two kinds: keys on a line, keys with curves
NUMBERS = 0xf0                                                                 # which number of the shape, from here on


def tracks(b):
    """the tracks of a movement that set the size of a shape: [part, which shape, which number, [form, before, after, keys]]"""
    h, out = W.table(b), []
    start = h - S('<I', b, h + 8)[0]
    for o in S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        part, count = W.name(b[q:q + 16]), S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, _, number, kind, many, size = S('<BBBBhhi', b, q)
            if kind in SIZES and many > 0:
                form, wide = ('curve', 16) if kind & 1 else ('line', 8)
                out.append([part, S('<i', b, q + 16)[0], number - NUMBERS, [form, before, after, W.keys(b, q + 32, many, W.VIEW, form, wide)]])
            q += size
    return out


def tree(figure):
    """the parts with shapes of a figure, as they hang together"""
    b, out = P.opened(P.piece(figure, 2)) if figure else b'', []
    if b[:3] == b'RTA':
        many, names, first = S('<H', b, 18)[0], *S('<II', b, 24)
        for e in range(0x40, 0x40 + 32 * many, 32):
            child, called, shape = S('<I', b, e)[0], *S('<Hh', b, e + 12)
            children, shapes = [], []
            q = (child - 0x30) // 32                                           # counted from the head of the piece, 16 bytes in
            while child and q < many:
                children.append(q)
                if b[0x40 + 32 * q + 10] & 32:
                    break
                q += 1
            q = 16 + first + 32 * shape
            while shape >= 0 and q + 32 <= len(b):
                size, middle = S('<3f', b, q), S('<4f', b, q + 16)
                ball = b[q + 12] & 15 != 0
                shapes.append([int(ball), *(round(x, 3) for x in ((middle[3],) * 3 if ball else size) + middle[:3])])
                if b[q + 12] & 32:
                    break
                q += 32
            x, y, z, r = S('<4f', b, e + 16)
            out.append([b[16 + names + 20 * called + 4:][:16].split(b'\0')[0].decode('latin1'), b[e + 8], b[e + 9], children, shapes, [round(v, 3) for v in (r, x, y, z)]])
    return out


def acts(w, lengths):
    """the steps of a figure's own script until it waits for a hit or the ground: (first step of the flight, steps). lengths: of its movements"""
    steps, flies, said = [], None, []                                          # said: a place for each figure it leaves, None until it proves to be a missile
    new, before = True, 0
    for at, op, bits, a in M.rows(w):
        if at == 'end':                                                        # what is done when it is taken away
            break
        own = not bits & 1
        if op == 0x02 and a and a[0] >> 24 & 0x7f in (0x12, 0x13):
            break
        if new and (op == 0x23 and own or op == 0x2f and own or op == 0x20 or op == 0x2a and own or op == 0x03):
            steps.append([0, -2, None, []])
            new = False
        if op == 0x23 and own and a[1] >> 24 == 3:
            if steps[-1][0] and not a[0] & 1:                                  # bit 0 of an order: at once; else it waits for the end of the one before
                steps[-1][1] = -1
                before = lengths[str(steps[-1][0])]
                steps.append([0, -2, None, []])
            steps[-1][0] = a[1] & 0xffffff
        elif op == 0x2f and own and len(a) > 1 and a[0] & M.SOLID:
            steps[-1][2] = int(bool(a[1] & M.SOLID))
        elif op == 0x2a and own and flies is None:
            flies = len(steps) - 1
        elif op == 0x20 and bits & 1 and a and 4000 < a[0] & 0xffff < 5000:
            said.append(None)
        elif op == 0xd0 and bits & 1 and said and said[-1] is None:
            said[-1] = 1
            steps[-1][3].append(sum(1 for x in said if x) - 1)
        elif op == 0x03 and a:
            if a[0] & 0xffff == 6 and a[0] >> 16 & 1:                         # to the end of the movement, or until something happens to it
                steps[-1][1] = -1
            elif a[0] == 1:
                steps[-1][1] = M.real(a[1]) - before
                before = 0
            else:
                break
            new = True
    return flies or 0, steps


def seconds(laid, wanted, image):
    """who begins a movement of these figures over the first one"""
    out = {}

    # movements that a script lays over figures it sends: {place among the listed ones: movement}
    def note(name, movement, w, listed):
        rows, now = [], None                                                   # of these figures, in the order of the script: [figure, second movement]
        for _, op, bits, a in M.rows(w):
            if op == 0x20 and bits & 1 and a:
                now = [a[0] & 0xffff, 0]
            elif op == 0xd0 and bits & 1 and now and now[0] in laid and now not in rows[-1:]:      # only missiles are in the lists
                rows.append(now)
            elif op == 0x23 and bits & 1 and now and a[2] >> 24 == 8:
                now[1] = a[2] & 0xffffff
        places = [i for i, o in enumerate(listed(w)) if o['figure'] in laid] if rows else []
        assert len(places) == len(rows), (name, movement)
        for i, (_, m) in zip(places, rows):
            if m:
                out.setdefault(name, {}).setdefault(movement, {})[i] = m
    for f in sorted(glob.glob(DATA + '/battle/moves/*_[34]_*.json')):
        for k, w in json.load(open(f, encoding='utf8')).items():
            note(os.path.basename(f)[:-5], k, w, M.sendings)
    for who in wanted:
        at = P.number(int(who))
        if at:
            image.index = P.opened(P.piece(image.list, 2 + at[0]))
            for s, w in P.scripts(P.piece(image.person(at[1], M.EVENTS, 1, at[2]), 2)).items():
                note(who, s, w, lambda w: M.flight(w)['burst'])
    return out


# sizes of the shapes missiles strike with, by movement, into the files of battle/
def main():
    strange = [a for i, a in enumerate(sys.argv[1:]) if a not in ('--into', '--list') and sys.argv[i] != '--into']
    if strange or sys.argv[-1] == '--into':
        sys.exit('not known or not whole: %s\n%s' % (' '.join(strange) or sys.argv[-1], __doc__))
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, wanted = P.Image(iso, folder), {}
    for name, what in (('missiles', 'figures'), ('link_figures', None), ('used_things', 'figures')):
        path = '%s/battle/%s.json' % (DATA, name)
        if os.path.exists(path):
            d = json.load(open(path, encoding='utf8'))
            wanted.update(d[what] if what else d)
    sizes, balls, steps, laid = {}, {}, {}, set()
    for who in sorted(wanted, key=int):
        at = P.number(int(who))
        if not at:                                                             # a number of link_figures.json that is no figure of the disc
            continue
        i, n, file = at
        image.index = P.opened(P.piece(image.list, 2 + i))
        found, both = {}, []
        for part in (6, 5):                                                    # 6: movements to lay over those of 5
            b = image.person(n, part, 1, file)
            for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                t = tracks(P.piece(b, k)) if P.piece(b, k) else []
                if t:
                    found[k // 2] = t
                    both += [part]
        moves = '%s/moves/%s_5_1.json' % (DATA, file)
        moves = json.load(open(moves, encoding='utf8')) if os.path.exists(moves) else {}
        for s, w in P.scripts(P.piece(image.person(n, M.EVENTS, 1, file), 2)).items():
            flies, own = acts(w, {k: v['length'] for k, v in moves.items()})
            begins = M.flight(w)['begins']
            if len(own) > 1 or own and (own[0][0] and own[0][0] != begins or own[0][2] is not None):
                steps.setdefault(who, {})[s] = [flies, own]
        figure = next((b for b in (image.person(n, 0, k, file) for k in range(64)) if b), None)
        if figure and any(s[1] & 12 for s in B.shapes_of(figure)):
            balls[file] = tree(figure)
        if not found:
            continue
        if 6 in both and 5 not in both:
            laid.add(int(who))
        places, count = {}, {}
        for s in B.shapes_of(figure):                                          # the n-th shape of a part -> its place among the striking ones
            count[s[0]] = count.get(s[0], -1) + 1
            if s[1] & 12:
                places[s[0], count[s[0]]] = len(places)
        sizes[file] = {m: [[places[t[0], t[1]], *t[2:]] for t in x if (t[0], t[1]) in places] for m, x in found.items()}
        if '--list' in sys.argv:
            print(who, file, 'shapes', [[s[0], s[1]] + s[2:6] for s in B.shapes_of(figure) if s[1] & 12], 'parts', [[x[0], x[5]] for x in balls[file]])
            for m, x in sizes[file].items():
                print('     movement', m, [[t[0], t[1], [k[:2] for k in t[2][3]]] for t in x])
    bodies = {}
    for who, kinds in json.load(open(DATA + '/battle/shapes.json', encoding='utf8')).items():
        i, n, file = P.number(int(who))
        image.index = P.opened(P.piece(image.list, 2 + i))
        all_ = {k: tree(image.person(n, 0, int(k), file)) for k in kinds}
        first = next(iter(all_.values()))
        bodies[who] = {'': first} if all(x == first for x in all_.values()) else all_
    second = seconds(laid, wanted, image)
    into = sys.argv[sys.argv.index('--into') + 1] if '--into' in sys.argv else os.path.join(DATA, 'battle')
    with open(os.path.join(into, 'shape_sizes.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(sizes=sizes, trees=balls, people=bodies, second=second, acts=steps), f, separators=(',', ':'))
    if '--list' in sys.argv:
        print('laid over:', second)
        for who, x in steps.items():
            print(who, x)
    print('%d figures whose striking shapes change their size, in %d movements' % (len(sizes), sum(len(x) for x in sizes.values())))


if __name__ == '__main__':
    import told
    into = sys.argv.index('--into') if '--into' in sys.argv else 0
    if into and (into + 1 == len(sys.argv) or sys.argv[into + 1].startswith('--')):      # without a folder it must not write over the file the game reads
        sys.exit('--into needs a folder; nothing written')
    told.no_options('--into', '--list', *(sys.argv[into + 1:into + 2] if into else []))
    main()
