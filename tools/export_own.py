"""export_own.py [--out FOLDER]
Movements that belong to the figure itself: wings that shimmer, water that runs over a body, rings that turn. They run without end over everything else it does (part 6 of a person's file, movement 1; Actor_LoadModel 00281d90, Player_StartSecond).
OUT/own_moves.json   {own: figure -> [length, node -> [[what, axis or -1, form, before, after, keys]]],
                      tints: set of movements -> movement -> node -> the same, only of figures whose movements tint a part of a mesh in another colour than its own,
                      first: figure -> node -> its tint before any movement, rooms: room -> number of the node -> the same (all that have one)}
what: place, turn, size, colour, colour a, opacity (of the whole object), tint, tint a (of the batches marked own), slide, drift, stream (of its picture)
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools. Particles, face shapes and mixed palettes of these movements are left out."""
import argparse, collections, json, os
from concurrent.futures import ProcessPoolExecutor
from functools import lru_cache
import disc, glob
import export_people as P
import export_walk as W
import roomfile as R
from export_room import HERE, write
import told

SEEN = {'place', 'turn', 'size', 'colour', 'colour a', 'opacity', 'tint', 'tint a', 'slide', 'drift', 'stream'}
TINT = {'tint', 'tint a'}
MOST = 40                                                                      # sets of clothes and of movements that are tried
OWN = 6


def has_tint(b, h):
    """Whether this movement has any usable tint keys (see export_walk.moving)."""
    start = h - P.S('<I', b, h + 8)[0]
    for o in P.S('<%dI' % P.S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        count, q = P.S('<h', b, q + 20)[0], q + 32
        for _ in range(count):
            _, _, _, _, kind, count_keys, size = P.S('<BBBBhhi', b, q)
            # W.moving already ignores tint tracks with extra != 2. For a tint-only
            # pass, avoid building a skeleton and decoding unrelated animation keys.
            if 68 <= kind <= 75 and count_keys > 0 and b[q + 13] == 2:
                return True
            q += size
    return False


def tracks(b, ns, only=SEEN, tinted=()):
    """(length, node -> tracks) of one movement"""
    h = W.table(b) if len(b) >= 64 else -1
    if h < 0 or only == TINT and not has_tint(b, h):
        return 0, {}
    m = W.moving(b, ns)
    out = {}
    for n in m['nodes'] if m else ():
        some = [t for t in n[7] if t[0] in only and (t[0] not in ('tint', 'tint a') or n[0] in tinted)]      # without batches of its own a tint finds nothing (Tint_Piece)
        if some:
            out[ns[n[0]]['name']] = some
    return (m['length'] if m else 0), out


# whether nothing in these tracks changes anything: single keys, all 1
def plain(found):
    return all(len(t[5]) == 1 and all(abs(v - 1) < .001 for v in (t[5][0][1:4] if t[0] == 'tint' else t[5][0][1:2])) for ts in found.values() for t in ts)


# Each worker reads a single disc. Keep its handle and the decoded range tables
# local to the worker instead of reopening the disc and unpacking them per figure.
@lru_cache(maxsize=1)
def source(iso, folder):
    image = P.Image(iso, folder)
    return image, {0: image.index}


# one figure: its movement without end for each outfit, the colours other movements give, and those the mesh has from the start
def figure(job):
    who, iso, folder = job
    image, indexes = source(iso, folder)
    i, n, file = P.number(who)
    if i not in indexes:
        indexes[i] = P.opened(P.piece(image.list, 2 + i))
    image.index = indexes[i]
    own, tints, ns, first, may = {}, {}, None, {}, {}

    # the trees of all outfits; notes on the way which of them have marked surfaces
    def nodes():
        for x, b in enumerate(disc.outfits(iso, image.at[file])):
            ns_ = R.nodes(b, next(o for o, t, _ in R.chunks(b) if t == 'FSS'))
            may[x] = R.tints(b, ns_)
            if any(v != [1, 1, 1, 1] for v in may[x].values()):
                first[str(file) if not x else '%d_%d' % (file, x)] = {ns_[i]['name']: v for i, v in may[x].items()}
            trees.append(ns_)
        return trees[0]

    trees = []
    try:
        ns = nodes()
        for x in range(1, MOST):
            b = image.person(n, OWN, x, file)
            one = P.piece(b, 2) if b else b''
            if one:
                y = min(x, len(trees)) - 1
                length, found = tracks(one, trees[y], SEEN, may[y])
                if found:
                    own[str(file) if x == 1 else '%d_%d' % (file, x - 1)] = [length, found]
        tinted = set().union(*may.values())
        if not tinted:
            return own, {}, first
        loud = False
        for part in range(1, OWN):
            for x in range(1, MOST):
                b = image.person(n, part, x, file)
                for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                    one = P.piece(b, k)
                    found = tracks(one, ns, TINT, tinted)[1]
                    if found:
                        loud = loud or not plain(found)
                        tints.setdefault('%d_%d_%d' % (file, part, x), {})[str(k // 2)] = found
        return own, tints if loud else {}, first
    except (StopIteration, IndexError, KeyError):                               # no figure
        return own, {}, first


# colours of the marked surfaces of one room; {} = it has none
def room(job):
    number, folder = job
    f = next(iter(glob.glob('%s/kods/%04d_*/0002_*.bin' % (folder, W.file_of(number)))), None)
    if not f:
        return number, {}
    b = open(f, 'rb').read()
    return number, R.tints(b, next((R.nodes(b, o) for o, t, _ in R.chunks(b) if t == 'FSS'), []))


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    first = {}
    for who in range(1, 8000):
        try:
            first.setdefault(P.number(who)[2], who)
        except TypeError:                                                       # no such person
            pass
    out = dict(own={}, tints={}, first={}, rooms={})
    with ProcessPoolExecutor(told.WORKERS) as ex:
        for own, tints, begins in ex.map(figure, [(w, iso, folder) for w in first.values()], chunksize=8):
            out['own'].update(own)
            out['tints'].update(tints)
            out['first'].update(begins)
        for number, found in ex.map(room, [(int(r, 16), folder) for r in os.listdir(a.out + '/rooms')], chunksize=16):
            if found:
                out['rooms']['%x' % number] = found
    write(a.out + '/own_moves.json', out)
    print('%d figures with a movement of their own, %d sets of movements that tint' % (len(out['own']), len(out['tints'])), dict(collections.Counter(t[0] for _, f in out['own'].values() for ts in f.values() for t in ts)))
