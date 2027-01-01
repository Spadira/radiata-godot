"""Data for the fight and for the people: attacks, basic tables, experience and growth, flags, vibration. Chapter: docs/formats/people.md"""
from common import S, SECTOR, at, disc, mark, need, u16, u32, whole, zeros

# ---------------------------------------------------------------- attacks: 0CPA, 0TPA, 0IPA

def hits(d, p, n):
    """n HitRecords of 3c bytes"""
    L = []
    for i in range(n):
        need(d[p + 1] == 0 and d[p] < n, 'hit', p); L += [(p, 0x1c, 'HitRecord'), (p + 0x1c, 0x20, 'HitRecord: 4 effects of 8 bytes')]; p += 0x3c
    return L, p

def CPA(d):
    """Attacks of one person: head, records at 40 (each: head c, blend times, attacks with hits), one word, percents"""
    need(d[:4] == b'0CPA' and S('<I', d, 4)[0] >> 8 == 0x20a, 'version'); count, z, word, percents = S('<HHII', d, 8); need(z == 0, 'head')
    L = [(0, 20, 'head')] + zeros(d, 20, 64, 'head: free'); q = 64
    for _ in range(count):
        n = d[q + 4]; end = q + S('<H', d, q + 10)[0]; L.append((q, 12, 'AttackSetRecord')); p = q + 12; motions = []
        if n: L += [(p, n, 'blend times: motion numbers'), (p + n, n * n, 'blend times')]
        p += n * (n + 1); r = q + 12 + (n * (n + 1) + 3 & -4); L += zeros(d, p, r, 'blend times: filler'); p = r
        while p < end:
            motions.append(S('<H', d, p)[0]); need(not any(d[p + 11:p + 16]), 'attack', p); L.append((p, 16, 'AttackRecord')); a, p = hits(d, p + 16, d[p + 2]); L += a
        need(p == end, 'length of the record', q); need(d[q + 3] == (motions[-1] + 1 if motions else 0) and motions == sorted(motions), 'motions', q); q = end
    if word: need(word == q, 'word', word); L.append((q, 4, 'unused: word that is copied and never asked for')); q += 4
    if percents: need(percents == q and d[q] == 0 and d[q + 1] == 1 and d[q + 2] == 0, 'percents', percents); L += [(q, 3, 'unused: 0, 1, 0 before the percents'), (q + 3, 13, 'percents for scripts')]; q += 16
    need(q == len(d), 'end', q); return L

def attack_table(d, mark, version, head, what):
    """0TPA and 0IPA: count at 8, records from c on, each followed by its hits"""
    need(d[:4] == mark and S('<I', d, 4)[0] >> 8 == version, 'version'); n, z = S('<HH', d, 8); need(z == 0, 'head'); L = [(0, 12, 'head')]; p = 12
    for _ in range(n): L.append((p, head, what)); a, p = hits(d, p + head, d[p + 2]); L += a
    need(p == len(d), 'end', p); return L
TPA = lambda d: attack_table(d, b'0TPA', 0x105, 24, 'CommandRecord')
IPA = lambda d: attack_table(d, b'0IPA', 0x102, 16, 'AttackRecord of a thing')

# ---------------------------------------------------------------- tables of file 206

def DTH(d):
    """Practice with weapons: 4 kinds of weapon, 11 limits each, rising"""
    need(d[:4] == b'0DTH' and S('<I', d, 4)[0] == 0x10001 and len(d) == 96, 'head')
    for i in range(4): v = S('<11H', d, 8 + 22 * i); need(list(v) == sorted(v), 'limits', i)
    return [(0, 8, 'head')] + [(8 + 22 * i, 22, 'limits of practice') for i in range(4)]

def DEP(d):
    """16 rows of 16 signed bytes; no code asks for it"""
    need(d[:4] == b'0DEP' and S('<I', d, 4)[0] == 0x10000 and len(d) == 264, 'head'); return [(0, 8, 'head'), (8, 256, 'unknown: 16 x 16 percents (signed bytes), not read by the game')]

def FDC(d):
    """What each person can do in a fight, one PersonPieces per person, each at the start of a sector"""
    L, p = [], 0
    while p < len(d):
        need(d[p:p + 4] == b'0FDC' and S('<I', d, p + 4)[0] == 0x10102, 'head', p); n, z, z2 = S('<HHI', d, p + 8); need(n and z == z2 == 0, 'count', p); L.append((p, 16, 'PersonPieces')); q = p + 16; who = S('<H', d, q)[0]
        for _ in range(n):
            need(S('<H', d, q)[0] == who, 'person', q); size = S('<H', d, q + 22)[0]; L.append((q, 24, 'PersonPiece / CombatData')); t = disc.unpack(d, q + 24); e = q + 40 + u32(d, q + 28); need(d[q + 27] == 3 and u16(d, e - 2) & 0xfff == 0, 'end mark', q)
            need(t[:4] == b'RMF1' and S('<2I', t, 4) == (206, 0) and S('<I', t, 16)[0] == 24, 'text inside', q)                       # 24 lines: name and words for 12 moves
            L += [(q + 24, 16, 'SLZ head'), (q + 40, e - q - 40, 'SLZ data: RMF1 with 24 lines')]
            need(q + size - e in (0, 2) and d[e:q + size] == b'\xcd' * (q + size - e), 'filler', e); q += size
            if q > e: L.append((e, q - e, 'unused: cd cd, fills up to 4, behind the end mark'))
        p = -(-q // SECTOR) * SECTOR
        if p >= len(d): p = len(d)
        L += zeros(d, q, p, 'free up to the sector')
    return L

def ITEM_RANK(d):
    """Pack 1, entry 9: place of every thing in the sorted bag"""
    need(len(d) == 2048, 'size'); return [(0, 2048, 'rank of a thing, 1024 x u16')]

def experience(d):
    """three columns of 99 sums of experience, one for each level"""
    need(len(d) == 0x4a4, 'size')
    for c in range(3): need(all(u32(d, 396 * c + 4 * i) < u32(d, 396 * c + 4 * i + 4) for i in range(98)), 'does not rise')
    return [(396 * c, 396, 'experience needed for levels 1 to 99') for c in range(3)]

def abilities(d):
    """50 abilities, 24 bytes each: number of the effect and its value at level 1 to 5"""
    need(len(d) == 50 * 24, 'size'); return [x for i in range(0, len(d), 24) if any(d[i:i + 24]) for x in ((i, 4, 'number of the effect'), (i + 4, 20, 'value at level 1 to 5, a whole number or a float'))]

def growth(d):
    """for each person from 0 on 99 levels of 5 bytes: what highest HP, attack, defence, evasion, luck gain on reaching the level. Room for 350 persons"""
    need(len(d) == 0x2a800, 'size'); n = 350 * 495
    for i in range(0, n, 495): need(not any(d[i:i + 5]), 'gain at level 1 of', i // 495)
    return [(i, 495, 'growth of a person, 99 levels') for i in range(0, n, 495)] + zeros(d, n, len(d))

def ORDER(d):
    """Pack 7, entry 1: place of each person in the fixed order of the lists"""
    v = S('<306H', d); need(len(d) == 612 and sorted(v) == list(range(306)), 'order'); return [(0, 612, 'place of a person in the list, 306 x u16')]

# ---------------------------------------------------------------- tables without a head

def table(size, count, fields):
    """reader of a table of count records of size bytes. fields: (place, length, what); what no field names has to be 0 in every record"""
    def read(d):
        """a table of records, no head"""
        need(len(d) == size * count, 'size'); L = []; named = bytearray(size)
        for p, n, _ in fields: need(not any(named[p:p + n]), 'field twice'); named[p:p + n] = b'\1' * n
        for i in range(0, len(d), size):
            L += [(i + p, n, what) for p, n, what in fields]
            for x in range(size): need(named[x] or not d[i + x], 'byte %x of a record is not 0' % x)
        return L
    return read

VALUES = [(0, 4, 'HP'), (4, 4, 'highest HP'), (12, 4, 'limit of the highest HP'), (16, 4, 'bits of the person'), (20, 2, 'attack'), (24, 2, 'defence'), (28, 2, 'evasion'), (32, 2, 'luck'), (37, 1, 'level'), (38, 2, 'number'),
          (40, 2, 'dagols for the winner'), (42, 2, 'experience for the winner'), (44, 36, 'name, 18 letters')]
people = table(0x23c, 305, VALUES + [(0x50, 4, 'experience'), (0x55, 1, 'group'), (0x57, 1, 'place in the group'), (0x58, 3, 'ability, its level, its points'), (0x77, 1, 'kind of the model'), (0x7a, 2, 'affection')])
creatures = table(0x6c, 206, VALUES + [(36, 1, 'unknown: 1 for 25 creatures, volty gauge in the table of persons'), (0x50, 3, 'resistance to ailments'), (0x54, 20, 'five things: number, how many, mark'), (0x68, 1, 'chance of the things')])
things = table(0x1c, 1024, [(0, 4, 'two figures'), (4, 1, 'unknown: byte 4'), (6, 2, 'effect'), (8, 4, 'value of the effect'), (12, 3, 'price'), (16, 3, 'price when sold'), (20, 3, 'kind and use'), (24, 4, 'value by the kind')])
table3 = table(0x1c, 187, [(0, 1, 'unused: a number, 10 to 80 (decimal). No code asks for this table')])

def names(d):
    """1024 names of 21 letters of 2 bytes, ended by 0"""
    need(len(d) == 0xa800, 'size'); return [(i, 42, 'name of thing') for i in range(0, len(d), 42)]

# ---------------------------------------------------------------- small files

def vibration(d):
    """VIB: lists of vibrations of the controller"""
    p = 0; L = []
    while 1:
        need(d[p:p + 4] == b'VIB\0', 'letters'); n, far = u32(d, p + 4), u32(d, p + 12); need(not u32(d, p + 8), 'word 2'); L += [(p, 8, 'letters, size'), (p + 8, 4, 'unused: always 0'), (p + 12, 4, 'how far the next list is')]; q = p + 16
        while q < p + 16 + n:
            h = u32(d, q); L.append((q, 4, 'step: two motors, time')); q += 4
            while h >> 31:
                o = u32(d, q); L.append((q, 4, 'order: repeat, speed or value')); q += 4
                if o >> 31: break
        need(q == p + 16 + n, 'size of the list')
        if not far: return L
        p += far

def flag_groups(d):
    """RCP: groups of story flags"""
    need(d[:8] == b'RCP\0\1\1\1\0', 'version'); L = [(0, 12, 'letters, version, number of groups')]; p = 12
    for _ in range(u32(d, 8)):
        n = u16(d, p + 4); L += [(p, 8, 'group: number, marks, kind, count, on at the start'), (p + 8, 2 * n, 'numbers of the flags')]; p += 8 + 2 * n + 3 & ~3
    return L

def omap(d):
    """0MPA, version 103: 30 + 28 records of 44 bytes (hex). No code asks for it"""
    need(d[:4] == b'0MPA' and u32(d, 4) >> 8 == 0x103, 'version'); groups, more = u16(d, 8), u16(d, 10); n = 6 * groups + more; need(len(d) == 24 + 68 * n, 'size')
    L = [(0, 12, 'unused: letters, version, number of groups of 6 records, number of records behind them'), (16, groups, 'unused: a number for each group')]
    for p in range(24, len(d), 68):
        need(all(u32(d, p + x) == 0xff for x in (40, 44, 48, 52)) and not any(d[p + 20:p + 32]) and not any(d[p + 36:p + 40]), 'record')
        L += [(p, 20, 'unused: record: two numbers, marks, two floats'), (p + 32, 4, 'unused: record: kind'), (p + 40, 16, 'unused: record: four numbers, ff = none'), (p + 56, 12, 'unused: record: a number, then up to three numbers fb3 to fbd (hex)')]
    return L

READERS = {'0CPA': (mark('0CPA'), CPA), '0TPA': (mark('0TPA'), TPA), '0IPA': (mark('0IPA'), IPA), '0DTH': (mark('0DTH'), DTH), '0DEP': (mark('0DEP'), DEP), '0FDC': (mark('0FDC'), FDC),
           'ranks': (at(206, 0, '9'), ITEM_RANK), 'experience': (at(206, 445, '0 1'), experience), 'abilities': (at(206, 445, '2'), abilities), 'growth': (at(206, 447, '0'), growth), 'order': (at(206, 532, '0 1'), ORDER),
           'persons': (whole(18), people), 'creatures': (whole(19), creatures), 'table 3': (whole(21), table3), 'things': (whole(23), things), 'names': (whole(24), names), '0MPA': (mark('0MPA'), omap),
           'VIB': (mark('VIB'), vibration), 'RCP': (mark('RCP'), flag_groups)}
