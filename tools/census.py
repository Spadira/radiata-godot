"""census.py [--out FILE] -- counts what every field of the original's model files says, in rooms and in figures apart, so that what an exporter leaves out in silence is seen.
The fields are those the loaders of the original read (docs/formats/models.md and light.md of radiata-decomp). Only what is not at rest is told: "piece.field: value x how often (where)".
Writes nothing but FILE (json: field -> place -> value -> [how often, up to five examples]). Needs RADIATA_DISC and RADIATA_ISO, as the exporters do."""
import collections, glob, json, math, os, struct, sys
from concurrent.futures import ProcessPoolExecutor
import disc
import roomfile as R
import told
from export_person import FIRST, LAST
from rooms import FILES

S = struct.unpack_from
# piece -> [(offset from its data, form, name)]; a letter with a number = so many of them
LAMP = [(0, 'B', 'kind'), (1, 'B', 'way from lamp to object'), (2, 'B', 'fades'), (3, 'B', 'always counts'), (0x2c, 'f', 'least'), (0x34, 'I', 'bits'), (0x38, 'B', 'kind of fading'), (0x39, 'B', 'shadow'), (0x3a, 'B', 'ends at reach'),
        (0x3b, 'B', 'per corner'), (0x40, 'B', '+40'), (0x41, 'B', '+41'), (0x42, 'B', 'only below')]
CAMERA = [(0x10, 'f', 'share of depth'), (0x14, 'I', 'near and far'), (0x1c, 'f', '+1c')]
PARTICLE = [(0x18, 'i', 'most'), (0x1d, 'B', 'drawn'), (0x1e, 'B', 'work'), (0x1f, 'B', 'ahead'), (0x2c, 'B', 'with camera'), (0x2d, 'B', 'tail colour'), (0x2e, 'B', 'lit'), (0x2f, 'B', 'blend'), (0x31, 'B', 'shares'), (0x68, 'B', 'end'),
            (0x69, 'B', 'pushed'), (0x6a, 'B', 'bounces'), (0x6b, 'B', 'follows'), (0x6c, 'B', 'thinned'), (0x6d, 'B', 'rests'), (0x6e, 'B', 'layer'), (0x6f, 'B', 'at death'), (0x75, 'B', 'shape'), (0x76, 'B', 'circles'), (0x77, 'B', 'angle kind'),
            (0x78, 'B', 'at birth'), (0x81, 'B', 'timed'), (0x87, 'B', 'moved on'), (0x88, 'B', 'along way'), (0xe8, 'B', 'radii kind'), (0xe9, 'B', 'speed kind'), (0xea, 'B', 'angle speed kind'), (0xeb, 'B', 'radii speed kind'),
            (0x13c, 'B', 'speed as room'), (0x13d, 'B', 'takes speed'), (0x13e, 'B', 'stands'), (0x13f, 'B', 'acceleration as room'), (0x140, 'B', 'acceleration kind'), (0x143, 'B', 'colour kind'), (0x1a8, 'B', 'turn kind'),
            (0x1a9, 'B', 'turn speed kind'), (0x1aa, 'B', 'size kind'), (0x1ab, 'B', 'size speed kind'), (0x1cc, 'B', 'fade kind'), (0x1cd, 'B', 'fade change kind'), (0x1cf, 'B', 'ends itself'), (0x1d0, 'B', 'dims colour'), (0x1d1, 'B', 'dims opacity'),
            (0x1d2, 'B', 'dim squared'), (0x1d3, 'B', 'dims by angle'), (0x1d4, 'B', 'marked pieces'), (0x1d5, 'B', 'tail way'), (0x1d6, 'B', 'screen number kind'), (0x240, 'H', 'commands'), (0x242, 'h', 'bodies'), (0x249, 'B', 'more pictures'),
            (0x24b, 'B', 'leaf first kind'), (0x24c, 'B', 'leaf second kind')]
HEAD = [(0x3c, 'B', 'layer kind'), (0x3d, 'B', 'writes depth'), (0x3e, 'B', 'lit'), (0x3f, 'B', 'exact cut'), (0x50, 'I', 'sub-pictures'), (0x54, 'H', 'surface flags'), (0x56, 'B', 'extra layers')]
MATERIAL = [(0x20, 'B', 'blend'), (0x24, 'I', 'light kind'), (0x2c, 'I', 'no depth'), (0x3c, 'I', 'light power'), (0x50, '3f', 'shine'), (0x80, 'I', 'sides'), (0x84, 'I', 'second'), (0x90, 'B', 'second blend'), (0x94, 'f', 'relief'),
            (0x9c, 'I', 'second no depth'), (0xe0, 'I', 'projected'), (0xe4, 'I', 'extra layer')]
SHADOW = [(0, 'B', 'only marked'), (1, 'B', 'strength'), (2, 'B', 'most lamps'), (3, 'B', 'plane'), (4, 'B', 'weakens'), (5, '3B', 'colour'), (8, 'f', 'radius factor'), (0x1c, 'f', 'lift'), (0x28, 'f', 'percent')]
FLARE = [(4, 'I', 'colour'), (0xc, 'H', 'elements'), (0xe, 'B', 'scene mark'), (0xf, 'B', 'not brighter')]
KINDS = {'TGIL': ('lamp', LAMP), 'RMAC': ('camera', CAMERA), 'LCTP': ('particles', PARTICLE), 'FNEL': ('flare', FLARE)}
MARKS = 1, 2, 4, 8, 0x10, 0x20, 0x40, 0x80, 0x100, 0x200, 0x400, 0x800, 0x1000, 0x2000, 0x4000, 0x8000


def fields(add, b, at, piece, rows, who):
    """tells every field of `rows` in the data at `at`"""
    for o, form, name in rows:
        v = S('<' + form, b, at + o)
        v = [round(x, 3) if isinstance(x, float) and math.isfinite(x) else str(x) if isinstance(x, float) else x for x in v]
        add('%s.%s' % (piece, name), v[0] if len(v) == 1 else tuple(v), who)


def mesh(add, b, o, who):
    """a mesh with its pieces and materials"""
    h = o + 16
    fields(add, b, h, 'mesh', HEAD, who)
    solid, clear, _ = S('<3I', b, h)
    left, = S('<I', b, h + 0x34)
    add('mesh.order of its parts', 'clear first' if clear and solid > clear else 'solid first' if clear else '', who)
    for name, at in (('scrolls', 0x44), ('strips', 0x48), ('palette blends', 0x4c)):
        p, = S('<I', b, h + at)
        many = S('<I', b, h + p)[0] if p else 0
        add('mesh.' + name, many, who)
        for k in range(many if name == 'scrolls' else 0):
            add('mesh.scroll way', S('<I', b, h + p + 4 + 0x30 * k + 0x24)[0], who)
    q, kind = h + 0x60, None
    for _ in range(left):
        size, = S('<H', b, q + 4)
        if not size:
            break
        flags, = S('<H', b, q + 0x14)
        for bit in (4, 8, 0x10, 0x20):
            if flags & bit:
                add('piece.flag %x' % bit, 1, who)
        for c in S('<4H', b, q + 0x2c):
            if c:
                add('piece.code', '%x' % c, who)
        if flags & 1:
            m = q + 0x40
            fields(add, b, m, 'material', MATERIAL, who)
            prim = S('<I', b, m + 0x64)[0] >> 15 & 0x7ff
            add('material.prim', '%x' % prim, who)
            t, = S('<Q', b, m + 0x40)
            add('material.TCC TFX', (t >> 34 & 1, t >> 35 & 3) if prim & 0x10 else '', who)
            add('material.mixed though solid', (bool(prim & 0x40), '%02x' % b[m + 0x20], 'clear' if clear and q >= h + clear and clear > solid or clear and not solid else 'solid') if prim & 0x40 or b[m + 0x20] else '', who)
            add('material.palette', S('<I', b, m + 0x8c)[0], who)
            if S('<I', b, m + 0x84)[0]:
                t, = S('<Q', b, m + 0xb0)
                add('material.second TCC TFX', (t >> 34 & 1, t >> 35 & 3), who)
        q += size


def model(name, b):
    """(name, field -> value -> [how often, examples]) of one file with a scene tree"""
    out = collections.defaultdict(dict)

    def add(field, value, who):
        """one value of one field"""
        if value in (0, '', None, False):
            return
        x = out[field].setdefault(str(value), [0, []])
        x[0] += 1
        if len(x[1]) < 3:
            x[1].append(name + ':' + who)
    chunks = {o: (t, s) for o, t, s in R.chunks(b)}
    tree = next((o for o, (t, _) in chunks.items() if t == 'FSS'), None)
    if tree is None:
        return name, None
    q = tree + 16
    while q + 4 <= len(b):                                    # head of the tree
        k, = S('<I', b, q)
        if k in (3, 1):
            break
        if k == 4:
            add('tree.fog', S('<3B', b, q + 16) if b[q + 16] else 0, '')
            add('tree.takes', b[q + 4 + 0x1d], '')
            add('tree.format', b[q + 4 + 0x1c], '')
        elif k == 5:
            q += 4 + 16 * S('<I', b, q + 4)[0]
        elif k == 9:
            v = S('<2fI5B', b, q + 4)
            add('tree.bright glow', tuple(round(x, 3) if isinstance(x, float) else x for x in v), '')
        elif k == 6:
            for j in range(20):
                add('tree.sub-picture', S('<IBB', b, q + 4 + 8 * j) if any(b[q + 4 + 8 * j:q + 12 + 8 * j]) else 0, '')
        elif k in (7, 10, 11):
            add('tree.part %x' % k, S('<I', b, q + 4)[0], '')
        q += 4 + (0 if k == 5 else R.HEAD.get(k, 8 if k == 2 else 1 << 30))
    ns, done = R.nodes(b, tree), set()
    for i, n in enumerate(ns):
        p, who = tree + n['at'], R.name(n['name']) + '#%d' % i
        add('node.kind', '%x' % n['kind'], who)
        marks, seen = S('<If', b, p + 0x1c)
        for bit in MARKS:
            if marks & bit:
                add('node.mark %x (kind %x)' % (bit, n['kind']), 1, who)
        if marks & 8:
            add('node.opacity with mark 8 (kind %x)' % n['kind'], round(seen, 3), who)
        elif seen != 1:
            add('node.opacity without mark 8 (kind %x)' % n['kind'], round(seen, 3), who)
        add('node.lamp bits (kind %x)' % n['kind'], '%x' % S('<I', b, p + 0x10)[0] if n['kind'] in (1, 8, 10) else 0, who)
        add('node.taken', '%x' % S('<I', b, p + 0x14)[0], who)
        add('node.sub-pictures', S('<I', b, p + 0x88)[0], who)
        add('node.entry marks', S('<I', b, p + 0x8c)[0] & 1, who)
        if S('<H', b, p + 2)[0] >= 0xc0:
            fields(add, b, p + 0x90, 'shadow', SHADOW, who)
        o = n['mesh']
        t = chunks.get(o, ('', 0))[0]
        if o in done or not t or n['kind'] in (6, 9) or n['kind'] != 7 and b[p + 14] not in (0, 2) or n['kind'] in (1, 8) and S('<I', b, p + 0x18)[0]:      # nodes without a piece have a number too
            continue
        done.add(o)
        if t == 'FPS':
            mesh(add, b, o, who)
        elif t in KINDS:
            fields(add, b, o + 16, *KINDS[t], who)
        elif t == 'IDOM':
            k = n['kind']
            if k == 0x41:
                v = S('<3f', b, o + 0x24)
                add('face.strength at first', round(v[0], 3), who)
                add('face.least and most', (round(v[1], 3), round(v[2], 3)), who)
            elif k == 0x44:
                h = S('<2H I 2f f I', b, o + 16)
                add('shift.speed', tuple(round(x, 4) for x in h[3:5]) if any(h[3:5]) else 0, who)
                add('shift.way', h[6], who)
            elif k == 0x42:
                add('mirror.axes exchanged', S('<I', b, o + 28)[0], who)
            elif k == 0x45:
                add('tint.colour', tuple(round(x, 3) for x in S('<4f', b, o + 24)), who)
            elif k == 0x40:
                add('skin.way', b[o + 28] + 10, who)
        else:
            add('piece of another kind', t, who)
    return name, out


def room(job):
    """a graphics file of a room: job = (its number, path)"""
    number, path = job
    try:
        return 'rooms', [model('%x' % number, open(path, 'rb').read())]
    except (struct.error, IndexError) as e:
        return 'rooms', [(path + repr(e), None)]


def figure(job):
    """all models of one file of a figure"""
    number, iso, place = job
    out = []
    for k, b in enumerate(disc.outfits(iso, place)):
        try:
            out.append(model('%d%s' % (number, '_%d' % k if k else ''), b))
        except (struct.error, IndexError) as e:
            out.append(('%d_%d %r' % (number, k, e), None))
    return 'figures', out


def main():
    """goes through the disc and tells what it found"""
    folder, iso = os.environ['RADIATA_DISC'], os.environ['RADIATA_ISO']
    total, bad = collections.defaultdict(lambda: collections.defaultdict(dict)), []
    files = [(n, f) for n, file in FILES.items() for f in glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, file))]
    places = disc.sectors(folder)
    with ProcessPoolExecutor(told.WORKERS) as pool:
        for part in (pool.map(room, files, chunksize=16), pool.map(figure, [(n, iso, places[n]) for n in range(FIRST, LAST + 1) if n in places], chunksize=8)):
            for place, models in part:
                for name, found in models:
                    if found is None:
                        bad.append(name)
                    for field, values in (found or {}).items():
                        for v, (many, where) in values.items():
                            x = total[field][place].setdefault(v, [0, 0, []])
                            x[0] += many
                            x[1] += 1
                            x[2] += where[:max(0, 5 - len(x[2]))]
    if '--out' in sys.argv:
        json.dump(total, open(sys.argv[sys.argv.index('--out') + 1], 'w', encoding='utf8', newline='\n'), ensure_ascii=False, indent=0)
    for field in sorted(total):
        for place, values in sorted(total[field].items()):
            rows = sorted(values.items(), key=lambda x: -x[1][0])
            print('%s | %s | %s%s' % (field, place, '; '.join('%s x%d in %d (%s)' % (v, x[0], x[1], x[2][0]) for v, x in rows[:7]), '; +%d more' % (len(rows) - 7) if len(rows) > 7 else ''))
    print('not read:', len(bad), bad[:5])


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf8')
    main()
