"""export_rewards.py -- what the port needs when a fight is over (docs/rewards.md of radiata-decomp), into data/battle/
rewards.json        curves of experience, growth of every person by level, limits of practice, what people begin with, which things pile up,
                    the words of the page with the results, the ways of the camera round the winner
attack_names.json   person -> "figure_weapon" -> the names of his attacks, 0 on (0 = fits every figure or weapon)
data/moves/F_4_N    the movements after a fight for the set N of person file F: 5 won, 7 lost
Run it after export_battle.py, with the same RADIATA_DISC and RADIATA_ISO. A few seconds."""
import gzip, json, multiprocessing, os, re, struct
import export_battle as battle
from export_battle import S, disc, texts, people

PEOPLE, THINGS, LETTERS, SCRIPTS, RESULTS = 18, 23, 26, 187, 206                # files as the game counts
PRACTICE, CURVES, GROWTH, NAMES = 207, 445, 447, 538                             # sectors within the file of the fight and its results
PART_AFTER = 4
POSES = 1, 5, 7                                                                # stands again, won, lost
CAMERA_PATH, END = 0x80000c56, 0x102


def at(b, sector, i):
    """piece i of the pack that begins at this sector"""
    b = b[2048 * sector:]
    return next(b[p:p + size] for n, _, p, size in disc.pack(b) if n == i)


# all lines of a piece of texts, without the orders in them
def lines(d, L):
    return [re.sub(r'\{[^}]*\}', '', x[2]).strip() if x else '' for x in texts.Texts(d, L).lines]


def names_of_attacks(b, L):
    """records one behind the other: person, 0, figure, weapon .., at 16 their length, at 24 the packed texts"""
    found, p = {}, 2048 * NAMES
    while (p := b.find(b'SLZ', p + 1)) > 0:
        r = p - 24
        who, never, figure, weapon = S('<HBBB', b, r)
        if p % 4 or not 0 < who < 305 or never or not 24 < S('<H', b, r + 22)[0] < 0x2000:
            continue
        d = disc.unpack(b, p)
        if d[:4] == b'RMF1':
            found.setdefault(who, {}).setdefault('%d_%d' % (figure, weapon), lines(d, L))
    return found


def after(job):
    """the movements of part 4: only the two poses are taken"""
    n, iso, folder = job
    d = battle.bank(people.Image(iso, folder), 0)
    file, made = n + people.RANGES[0][2], []
    for x in range(1, 64):
        b = d.person(n, PART_AFTER, x, file)
        if not b:
            continue
        k, moves = len(people.parts_of(b)), {}
        for m in POSES:
            q = people.piece(b, 2 * m) if 2 * m < k else None
            v = people.motion(q) if q else None
            if v:
                moves[m] = v
        if moves:
            with gzip.GzipFile(os.path.join(battle.OUT, '..', 'moves', '%d_%d_%d.json.gz' % (file, PART_AFTER, x)), 'wb', 6, mtime=0) as f:
                f.write(json.dumps(moves, ensure_ascii=False, separators=(',', ':')).encode('utf8'))
            made.append(sorted(moves))
    return n, made


# all of it, see above
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    D = disc.Disc(iso); L = texts.Letters(D)
    one = lambda n: next(iter(disc.pieces(D.file(n))))[2]
    b, r = D.file(RESULTS), {}
    r['curves'] = [list(S('<99i', at(b, CURVES, 1), 396 * k)) for k in range(3)]
    grown = b[2048 * GROWTH:2048 * GROWTH + 350 * 99 * 5]
    r['growth'] = {n: list(grown[495 * n:495 * n + 495]) for n in range(1, 305) if any(grown[495 * n:495 * n + 495])}
    d = at(b, PRACTICE, 4)
    assert d[:4] == b'0DTH'
    r['practice'] = [list(S('<11h', d, 8 + 22 * k)) for k in range(4)]
    d = one(PEOPLE)
    r['people'] = {i: dict(curve=x[0x11] >> 1 & 3, ability=x[0x58], ability_level=x[0x59], ability_points=x[0x5a], links=x[0x5b],
                     volty=x[0x24], friend=x[0x10] >> 4 & 1, won_over=x[0x11] >> 3 & 3, group=x[0x55], ailment=x[0x54], money=S('<i', x, 0x5c)[0], affection=S('<h', x, 0x7a)[0], pays=list(S('<2H', x, 0x28))) for i in range(1, len(d) // 572) for x in [d[572 * i:572 * i + 572]]}
    d = one(THINGS)
    r['by_piece'] = [i for i in range(1, len(d) // 28) for x in [d[28 * i:28 * i + 28]] if x[0x15] >> 3 & 7 == 1 and x[0x14] >> 4 != 6 or x[0x14] >> 4 == 5]
    r['own_place'] = [i for i in range(1, len(d) // 28) if d[28 * i + 0x16] >> 4 & 1]
    r['words'], r['links'] = lines(at(b, PRACTICE, 5), L), lines(at(b, PRACTICE, 6), L)
    r['abilities'] = lines(at(b, 0, 5), L)
    w = [x & 0xffffffff for x in people.script(next(x for n, _, x in disc.pieces(D.file(SCRIPTS)) if x[:3] == b'EVD'))]
    r['cameras'] = []                                                           # x y z and time, seen from the winner
    for i, x in enumerate(w):
        if x == CAMERA_PATH and not w[i + 2] >> 16:
            n = next(k for k in range(i + 1, len(w), 2) if w[k] == END)
            r['cameras'].append([list(S('<3hH', struct.pack('<2I', *w[k:k + 2]))) for k in range(i + 1, n, 2)])
    battle.write('rewards.json', r)
    names = names_of_attacks(b, L)
    battle.write('attack_names.json', names)
    with multiprocessing.Pool(told.WORKERS) as pool:
        made = [x for x in pool.imap_unordered(after, [(n, iso, folder) for n in range(1, 305)], 8) if x[1]]
    print('%d people grow, %d things by the piece, %d with places of their own, names of attacks for %d people, movements after a fight for %d: %s' % (len(r['growth']), len(r['by_piece']), len(r['own_place']), len(names), len(made), sorted(made)[:3]))
    print(r['practice'], r['words'][:21], r['abilities'][:3], names[1].keys(), list(names[1].values())[0], r['cameras'], r['people'][2])


if __name__ == '__main__':
    import told
    told.no_options()
    main()
