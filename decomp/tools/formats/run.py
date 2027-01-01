"""Goes over the disc with all readers, in several processes. Started by __main__.py; the workers need it as a module of its own."""
import collections, hashlib, multiprocessing, sys
from common import disc, index, lists, need, whole
import models, movement, people, pictures, rooms, scripts, sound

READERS = {'index': (whole(5), index)}
for m in (scripts, models, movement, rooms, pictures, people, sound): READERS.update(m.READERS)
PROGRAMS = {2, *range(27, 42)}                                           # not data: left out
WHOLE = {5, *range(8, 17), *range(42, 176)}                              # index, films, music: no packs inside
WORKERS, ROOM = 6, 1 << 19

def begin(iso, table, only_):
    global D, seen, only; D = disc.Disc(iso); seen = table; only = only_

def first(name, d):
    """True when this thing has not been seen before by any of the workers. The table holds 8 bytes of its md5"""
    h = int.from_bytes(hashlib.md5(name.encode() + d).digest()[:8], 'little') | 1; i = h % ROOM
    with seen.get_lock():
        t = seen.get_obj()
        while t[i]:
            if t[i] == h: return False
            i = (i + 1) % ROOM
        t[i] = h; return True

def read(name, d):
    """runs a reader: (bytes named, failure or None, places without a name, bytes named twice, {what: bytes})"""
    try:
        c = bytearray(len(d)); what = collections.Counter(); twice = 0
        for p, n, w in READERS[name][1](d):
            need(0 <= p and 0 <= n and p + n <= len(d), 'outside of the file: %s at' % w, p); twice += c.count(1, p, p + n); c[p:p + n] = b'\1' * n; what[w] += n
    except Exception as e: return repr(e)[:150], [], 0, {}
    left = []; p = 0
    while (p := c.find(0, p)) >= 0:
        q = c.find(1, p); q = len(d) if q < 0 else q
        if any(d[p:q]): left.append((p, len(d[p:q]) - d[p:q].count(0)))
        p = q
    return None, left, twice, dict(what)

def one(job):
    """a file of the disc, or some entries of a file with sound: [(format or None, where, size, answer of read)]"""
    file, entries = job; out = []
    def take(r, d):
        if not d: return
        if not any(d): name = 'only zeros'
        else: name = next((k for k, (test, _) in READERS.items() if test(r)), None)
        if only and name != only or not first(name or '', d): return
        out.append((name, '%d@%s:%s' % (file, r['sector'], r['piece']), len(d), read(name, d) if name in READERS else (None, [], 0, {})))
    if entries is not None:
        for at, size, key in entries:
            d = D.read(D.at[file] + at // 2048, size); take(dict(file=file, sector=at // 2048, piece='%x' % key, kind=disc.kind(d)), d)
    elif file in WHOLE: take(dict(file=file, sector=0, piece='0', kind=''), D.file(file))
    else:
        for sector, x in disc.parts(D.file(file)):
            for piece, kind, d in disc.pieces(x): take(dict(file=file, sector=sector, piece=piece, kind='EVD' if d[:4] == b'EVD\1' else kind), d)
    return out

def main(usage):
    a = [x for x in sys.argv[1:] if x[0] != '-']
    if not a: sys.exit(usage)
    if len(a) > 1 and a[1] not in READERS: sys.exit('formats: ' + ', '.join(READERS))
    only = a[1] if len(a) > 1 else None; D = disc.Disc(a[0]); of = lists(D.file(5)); jobs = []; gaps = []
    for part, file in sound.LISTS.items():                               # sound sets and voices: place and length stand in file 5
        end = 0
        for at, size, key in of[part]:
            if at > end: gaps.append((file, at, any(D.read(D.at[file] + end // 2048, at - end))))
            end = at + size
        rest = (D.size[file] & 0xffffff) * 2048 - end
        if rest: gaps.append((file, end, any(D.read(D.at[file] + end // 2048, rest))))
        jobs += [(file, of[part][i:i + 100]) for i in range(0, len(of[part]), 100)]
    jobs += [(n, None) for n in D.numbers() if n not in PROGRAMS and n not in sound.LISTS.values()]
    if only in ('music', 'films', 'index'): jobs = [j for j in jobs if j[0] in WHOLE]
    jobs.sort(key=lambda j: -(D.size[j[0]] & 0xffffff) if j[1] is None else -0x4000)
    C = collections.defaultdict(lambda: [0, 0, 0, 0, 0, 0, collections.Counter()]); show = collections.Counter(); bare = []
    with multiprocessing.Pool(WORKERS, begin, (a[0], multiprocessing.Array('Q', ROOM), only)) as pool:
        for found in pool.imap_unordered(one, jobs):
            for name, where, size, (failure, left, twice, what) in found:
                if name is None: bare.append((where, size)); continue
                s = C[name]; n = sum(x[1] for x in left); s[0] += 1; s[1] += size; s[2] += not failure and not left; s[3] += bool(failure); s[4] += n; s[5] += twice; s[6].update(what)
                if '-v' in sys.argv and (failure or left or twice) and show[name] < 12: show[name] += 1; print(name, where, '%x' % size, failure or ' '.join('%x+%x' % x for x in left[:6]), 'twice %x' % twice if twice else '')
    print('%-14s %6s %9s %7s %5s %14s %6s' % ('format', 'files', 'MB', 'whole', 'fail', 'not explained', 'twice'))
    for name in [*READERS, 'only zeros']:
        if name in C: s = C[name]; print('%-14s %6d %9.1f %7d %5d %14d %6d%s' % (name, s[0], s[1] / 1e6, *s[2:6], '   ' + ', '.join('%s %d' % x for x in s[6].most_common(6)) if '-v' in sys.argv else ''))
    print('%-14s %6d %9.1f %7d %5d %14d %6d' % ('all', *(sum(s[i] for s in C.values()) / (1e6 if i == 1 else 1) for i in range(6))))
    if not only:
        print('no reader: %d%s' % (len(bare), ''.join('\n  %s, %d bytes' % x for x in sorted(bare)))); print('between the entries of the sound files: %d places, not zero %d' % (len(gaps), sum(x[2] for x in gaps)))
        print('left out: programs, files %s' % ', '.join(map(str, sorted(PROGRAMS))))
