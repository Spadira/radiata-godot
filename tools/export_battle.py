"""export_battle.py -- everything the port needs for fights as data (docs/battle-plan.md, step 1): data/battle/
persons.json    what every person begins with            things.json   what weapons, clothes, accessories do when worn
creatures.json  the same for creatures, by variant      attacks/N.json  the attacks of person or creature N, for each kind of weapon
sets.json       the sets of movements for fights: person -> {number of the set: [which kind, for which figure, for which weapon]}
moves/F_3_N.json   the scripts beside the movements of set N of file F: when a blow begins and ends; the movements are in data/moves/F_3_N.json.gz
scripts/*.bin   how fighters decide, as on the disc; scripts.json says which one is whose
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools, and radiata-decomp beside this folder for the letters."""
import gzip, hashlib, json, multiprocessing, os, re, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.environ.get('RADIATA_DECOMP', os.path.join(HERE, '..', '..', 'radiata-decomp')) + '/tools/py')
import disc, texts
del sys.modules['disc'], sys.path[0]                                            # this folder has a disc.py of its own
sys.path.insert(0, HERE)
import export_people as people
S = struct.unpack_from
OUT = os.path.join(HERE, '..', 'data', 'battle')
ATTACKS, PEOPLE, CREATURES, THINGS, NAMES = 183, 18, 19, 23, 24                  # files as the game counts
PART_MOVES, PART_SCRIPT = 3, 8
BUNDLES = range(2426, 4151)                                                    # what a fight or a room needs, once more; some scripts are only here
PERCENT = 0, 25, 50, 100


# one file of data/battle
def write(name, what):
    with open(os.path.join(OUT, name), 'w', encoding='utf8', newline='\n') as f:
        json.dump(what, f, ensure_ascii=False, allow_nan=False, separators=(',', ':'))


def share(x):
    """the value of an effect is a fraction or a whole number, by effect; what makes no sense as a fraction is 0 here"""
    return round(x, 6) if 1e-6 < abs(x) < 1e6 else 0


def record(r):
    """what the records of people and creatures have in common (Fighter_Hp and the methods behind it)"""
    v = dict(zip(('hp', 'hp_most', 'hp_bonus', 'hp_limit'), S('<4i', r, 0)))
    v.update(zip(('atk', 'atk_bonus', 'def', 'def_bonus', 'eva', 'eva_bonus', 'luk', 'luk_bonus'), S('<8h', r, 0x14)))
    v.update(level=r[0x25], element=r[0x10] >> 1 & 7)
    return v


def thing(r):
    """28 bytes. The last word means one thing for weapons and another for what is worn (Stats_FromEquipment)"""
    effect, value, buy, sell, kind, bits, word, last = S('<6xHfIIBBHI', r, 0)
    v = dict(effect=effect, value=share(value), whole=S('<i', r, 8)[0], sort=kind & 15, kind=kind >> 4, bits=bits, word=word, first=r[:6].hex())
    v['weapon'] = dict(element=last & 7, m3=last >> 3 & 255, sort=last >> 7 & 15, strength=last >> 11 & 255, size=last >> 19 & 3)
    v['worn'] = dict(resist=[PERCENT[last >> 2 * i & 3] for i in range(10)], element=last >> 20 & 7, strength=last >> 23 & 255)
    return v


# one hit of an attack (60 bytes): what it does, how far and how high it throws, its effects
def hit(r):
    v = dict(zip(('index', 'm1', 'bits', 'm3', 'm4', 'up', 'radius', 'arc', 'again', 'me', 'damage', 'back', 'power', 'm18', 'm1a'), S('<4B5HBBffHH', r, 0)))
    v['back'], v['power'] = round(v['back'], 6), round(v['power'], 6)
    v['effects'] = [[n, S('<i', r, 0x20 + 8 * i)[0], share(S('<f', r, 0x20 + 8 * i)[0])] for i in range(4) for n in S('<I', r, 0x1c + 8 * i) if n not in (0, 0xffffffff)]
    return v


def attack_sets(b):
    """a file of attacks: one record for each kind of weapon (AttackSet_ReadRecord)"""
    assert b[:4] == b'0CPA' and S('<I', b, 4)[0] >> 8 == 0x20a
    p = 0x40
    for _ in range(S('<H', b, 8)[0]):
        n, end = b[p + 4], p + S('<H', b, p + 10)[0]
        v = dict(key=list(b[p:p + 3]), combo=[-1 if x == 255 else x for x in b[p + 5:p + 10]], attacks={})
        if n:
            v['numbers'] = list(b[p + 12:p + 12 + n])
            v['blend'] = [list(b[p + 12 + n * (i + 1):p + 12 + n * (i + 2)]) for i in range(n)]
        t = p + 12 + (n * (n + 1) + 3 & ~3)
        while t < end:
            motion, hits, element, reach, kind, target, m8, ma = S('<HBBHBBHB', b, t)
            v['attacks'][motion] = dict(element=element, reach=reach, kind=kind, target=target, m8=m8, ma=ma, rest=b[t + 11:t + 16].hex(), hits=[hit(b[t + 16 + 60 * i:t + 76 + 60 * i]) for i in range(hits)])
            t += 16 + 60 * hits
        assert t == end, (hex(p), t, end)
        yield v
        p = end


def bank(d, i):
    """each of the five ranges of numbers has a list of its own (PersonFile_Find)"""
    d.index = people.opened(people.piece(d.list, 2 + i))
    return d


def radius(figure):
    """how wide a fighter counts: the first shape of the figure that is meant for fights (Body_ReadShape)"""
    shapes = people.opened(people.piece(figure, 2))
    if shapes[:3] != b'RTA':
        return 0
    many, first = S('<H', shapes, 18)[0], S('<I', shapes, 28)[0]
    for e in range(0x40, 0x40 + 32 * many, 32):
        shape = S('<H', shapes, e + 14)[0]
        q = 16 + first + 32 * shape
        if shapes[e + 8] & 0x20 and shape != 0xffff and q + 32 <= len(shapes):
            return round(S('<f', shapes, q + 28 if shapes[q + 12] & 15 else q)[0], 3)
    return 0


def build_of(figure):
    """[class of weight, how far he turns in 1/60 s] (Fighter_MindStart, Body_FigureValues)"""
    head = people.opened(people.piece(figure, 0))
    return [S('<H', head, 10)[0] >> 6 & 15, round(S('<f', head, 12)[0], 5)] if head[:4] == b'RCAD' else None


def shapes_of(figure):
    """the balls and boxes that count in fights: [node, bits (4 strikes, 32 can be hit), 1 = ball, three half sides, middle]"""
    shapes, out = people.opened(people.piece(figure, 2)), []
    if shapes[:3] == b'RTA':
        many, names, first = S('<H', shapes, 18)[0], *S('<II', shapes, 24)
        for e in range(0x40, 0x40 + 32 * many, 32):
            called, shape = S('<HH', shapes, e + 12)
            q = 16 + first + 32 * shape
            while shape != 0xffff and q + 32 <= len(shapes):
                size, middle = S('<3f', shapes, q), S('<4f', shapes, q + 16)
                ball = shapes[q + 12] & 15 != 0
                out.append([shapes[16 + names + 20 * called + 4:][:16].split(b'\0')[0].decode('latin1'), shapes[e + 8], int(ball), *(round(x, 3) for x in ((middle[3],) * 3 if ball else size) + middle[:3])])
                if shapes[q + 12] & 32:
                    break
                q += 32
    return out


# the sets of movements of one person for fights, their scripts, and width, shapes and build of each figure
def fight_moves(job):
    i, n, file, iso, folder = job
    d = bank(people.Image(iso, folder), i)
    wide = {k: (radius(b), shapes_of(b), build_of(b)) for k, b in ((k, d.person(n, 0, k, file)) for k in range(64)) if b}
    table, sets = people.piece(d.index, n * 10 + 1 + PART_MOVES), {}
    if table[:4] != b'Kods':
        return i * 1000 + n, sets, wide
    h = S('<I', table, 4)[0]; count, w = h & 0xffff, 2 if h >> 20 & 3 else 4
    keys = S('<%d%s' % (count, 'H' if w == 2 else 'I'), table, 8 + count * w) if h >> 29 & 1 else [0] * count
    for x in range(1, count):
        b = d.person(n, PART_MOVES, x, file)
        at = people.parts_of(b)
        moves, scripts = {}, {}
        for k in range(len(at)):
            q = people.piece(b, k)
            v = (people.script(q) if k % 2 else people.motion(q)) if q else None
            if v:
                (scripts if k % 2 else moves)[k // 2] = v
        if moves:
            sets[x] = [keys[x] & 63, keys[x] >> 6 & 63, keys[x] >> 12 & 15]
            with gzip.GzipFile(os.path.join(OUT, '..', 'moves', '%d_%d_%d.json.gz' % (file, PART_MOVES, x)), 'wb', 6, mtime=0) as f:
                f.write(json.dumps(moves, ensure_ascii=False, separators=(',', ':')).encode('utf8'))
            write('moves/%d_%d_%d.json' % (file, PART_MOVES, x), scripts)
    return i * 1000 + n, sets, wide


# everything, one table after the other; about a minute
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    for x in ('', 'attacks', 'scripts', 'moves'):
        os.makedirs(os.path.join(OUT, x), exist_ok=True)
    D = disc.Disc(iso); L = texts.Letters(D)
    one = lambda n: next(iter(disc.pieces(D.file(n))))[2]
    say = lambda d, p, n: re.sub(r'\{[^}]*\}', '', texts.show(d, p, L, p + n)[0]).strip()

    b, all_ = one(PEOPLE), {}
    for i in range(1, len(b) // 572):
        r = b[572 * i:572 * i + 572]
        all_[i] = dict(record(r), name=say(b, 572 * i + 0x2c, 36), experience=S('<I', r, 0x50)[0], ability=r[0x58], ability_level=r[0x59],
                       worn=[S('<HBB', r, 0xac + 4 * k) for k in range(5)])
    write('persons.json', all_)

    b, wild = one(CREATURES), {}
    for p in range(0, len(b) - 107, 108):
        r = b[p:p + 108]
        number, dagols, experience = S('<HHH', r, 0x26)
        if number:
            wild.setdefault(number, {})[S('<H', r, 0x10)[0] >> 5 & 15] = dict(record(r), volty=r[0x24], name=say(b, p + 0x2c, 36), dagols=dagols, experience=experience, resist=[PERCENT[S('<I', r, 0x50)[0] >> 2 * i & 3] for i in range(10)],
                leaves=[S('<HBB', r, 0x54 + 4 * k) for k in range(5) if S('<H', r, 0x54 + 4 * k)[0]], leaves_chance=r[0x68])
    write('creatures.json', wild)

    b, names = one(THINGS), one(NAMES)
    things = {i: dict(thing(b[28 * i:28 * i + 28]), name=say(names, 42 * i, 42)) for i in range(1, min(len(b) // 28, len(names) // 42))}
    write('things.json', {k: v for k, v in things.items() if v['name']})

    records, dice = 0, {}
    for number, _, d in disc.pieces(D.file(ATTACKS)):
        v = list(attack_sets(d)); records += len(v); write('attacks/%s.json' % number, v)
        p = S('<I', d, 0x10)[0]                            # what battle scripts roll against after hits (Percents_Take)
        if p:
            dice[number] = list(d[p + 3:p + 16])
    write('percents.json', dice)

    d, whose, seen = people.Image(iso, folder), {}, {}

    # writes a battle script once, though many have the same; its name is what comes back
    def keep(n, i, s):
        h = hashlib.md5(s).hexdigest()
        if h not in seen:
            seen[h] = '%d_%d' % (n, i) + ('' if '%d_%d' % (n, i) not in seen.values() else '_%s' % h[:4])
            with open(os.path.join(OUT, 'scripts', seen[h] + '.bin'), 'wb') as f:
                f.write(s)
        return seen[h]
    jobs = []
    for k, (a, z, shift) in enumerate(people.RANGES):
        bank(d, k)
        for n in range(a, z + 1):
            jobs.append((k, n - 1000 * k, n + shift, iso, folder))
            for i in range(1, 64):
                s = d.person(n - 1000 * k, PART_SCRIPT, i, n + shift)
                if s[:4] == b'1bcb':
                    whose.setdefault(n, {})[i] = keep(n, i, s)
    other = {}
    for f in BUNDLES:
        size = (D.size[f] & 0xffffff) * disc.SECTOR if f < len(D.size) else 0
        b = D.read(D.at[f], 16) if size else b''
        if b[:4] != b'Kods':
            continue
        h = S('<I', b, 4)[0]; n, w = h & 0xffff, 2 if h >> 20 & 3 else 4
        if not h >> 29 & 1:
            continue
        b = D.read(D.at[f], 8 + 2 * n * w if w == 4 else 8 + n * w + 4 * n)
        at, keys = S('<%d%s' % (n, 'H' if w == 2 else 'I'), b, 8), S('<%d%s' % (n, 'H' if w == 2 else 'I'), b, 8 + n * w)
        ends = sorted(set(at)) + [size]
        for x, key in zip(at, keys):
            if key >> 28 == PART_SCRIPT and x != (1 << 8 * w) - 1:
                base = 8 + 2 * n * w
                e = min((base + (y << (h >> 16 & 15)) for y in ends[:-1] if y > x and y != (1 << 8 * w) - 1), default=size)
                s = people.opened(D.read(D.at[f] + (base + (x << (h >> 16 & 15))) // disc.SECTOR, e - (base + (x << (h >> 16 & 15))) + disc.SECTOR)[(base + (x << (h >> 16 & 15))) % disc.SECTOR:][:e - base - (x << (h >> 16 & 15))])
                if s[:4] == b'1bcb':
                    who, i = key & 0xffff, key >> 16 & 0xfff
                    name = keep(who, i, s)
                    if whose.get(who, {}).get(i) != name:
                        other.setdefault(f - 2425, {}).setdefault(who, {})[i] = name
    write('scripts_of_bundles.json', other)
    write('scripts.json', whose)
    with multiprocessing.Pool(told.WORKERS) as pool:
        done = sorted(pool.imap_unordered(fight_moves, jobs, 4))
    sets = {who: x for who, x, _ in done if x}
    write('radius.json', {who: {k: r for k, (r, _, _) in x.items()} for who, _, x in done if any(r for r, _, _ in x.values())})
    write('shapes.json', {who: {k: s for k, (_, s, _) in x.items()} for who, _, x in done if any(s for _, s, _ in x.values())})
    write('build.json', {who: {k: b for k, (_, _, b) in x.items() if b} for who, _, x in done if x})
    write('sets.json', dict(sorted(sets.items())))
    print('%d people, %d creatures in %d variants, %d things, %d sets of attacks, scripts for %d fighters (%d different), others in %d bundles' % (len(all_), len(wild), sum(map(len, wild.values())), len(things), records, len(whose), len(seen), len(other)))
    print('%d sets of movements for %d fighters' % (sum(map(len, sets.values())), len(sets)))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
