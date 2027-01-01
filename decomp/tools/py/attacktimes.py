"""attacktimes.py ISO PERSON... [-csv] | ISO all -csv > FILE -- when a fighter's blows hit (docs/motion-scripts.md): every attack of a person with the times at which each blow begins and ends,
when the next attack of the combo starts and when ordinary hits pass through. 60 = one second. ISO is the disc image. PERSON is the number of the person (1 Jack, 2 Ganz,
1001 on creatures ...). "next" is the earliest moment; when it depends on the attack that follows (only Jack), "next_for" lists every moment with these attacks. A set equal to an earlier one of the
same person is left out and not counted. Reads only."""
import struct, sys
import disc, motions, storyscript

def unpack(d, p, size):
    """SLZ type 3: 16-bit words, a word of marks in front of every 16; copies reach back up to 4095 words"""
    out, bits, left = [], 0, 1
    while len(out) * 2 < size:
        left -= 1; bits >>= 1
        if not left: bits, left = struct.unpack_from('<H', d, p)[0], 16; p += 2
        t = struct.unpack_from('<H', d, p)[0]; p += 2
        if bits & 1: out.append(t); continue
        if not t & 0xfff: break
        for _ in range((t >> 12) + 2): out.append(out[-(t & 0xfff)])
    return struct.pack('<%dH' % len(out), *out)[:size]

def entries(b, at=0):
    """places of the entries of a pack, None where there is none"""
    h = struct.unpack_from('<I', b, at + 4)[0]; n = h & 0xffff; f = h >> 16; z = 2 if h >> 20 & 3 else 4; none = (1 << 8 * z) - 1
    v = [int.from_bytes(b[at + 8 + z * i:at + 8 + z * i + z], 'little') for i in range(n)]; base = at + 8 + z * n * (2 if f & 0x2000 else 1)
    return [None if x == none else base + (x << (f & 15)) for x in v]

def packs(d):
    """every pack of motions in a person's file that comes with scripts, as (bytes, place)"""
    at = d.find(b'Kods')
    while at >= 0:
        if at % 2048 == 0:
            e = entries(d, at)
            for x in e:
                if x and d[x:x + 4] == b'SLZ\3':
                    u = unpack(d, x + 16, struct.unpack_from('<I', d, x + 8)[0])
                    if u[:4] == b'Kods': yield u, 0
            if any(x and d[x:x + 3] == b'EVD' for x in e): yield d, at
        at = d.find(b'Kods', at + 4)

def events(s):
    """(time or None at the end, command word, arguments) in the order of the script; what comes before the first label counts as time 0"""
    t = 0
    for i, _, _, _ in s.lines:
        w = s.w[i]; op = w & 255
        if op == 0xf0:
            k, v = w >> 28 & 7, w >> 8 & 0xfffff
            if k == 7: t = None
            elif k == 3: t = v - (1 << 20) if v >= 1 << 19 else v
        else: yield t, w, s.w[i + 1:i + 1 + (w >> 8 & 255)]

def attack(b, m, s, end):
    """dict(length, blows [[number, from, to]], next, free [[from, to]]) of a motion with its script"""
    h = b.find(b'HFAS', m) if m is not None else -1; r = dict(length=motions.Motion(b, m, h).length if h >= 0 else 0, blows=[], next=None, then=[], free=[])
    for t, w, a in events(storyscript.Script(b, s, end)):
        if w & 255 != 0xa0 or t is None: continue
        k, on = w >> 16 & 63, w >> 23 & 1
        if k == 11 and not a[0] >> 24:
            n = a[0] & 255
            if r['blows'] and r['blows'][-1][2] is None: r['blows'][-1][2] = t
            if n != 255: r['blows'].append([n, t, None])
        elif k == 3:
            if r['next'] is None: r['next'] = t
            r['then'].append((t, a[0] & 255 if a else 255))
        elif k == 12:
            if on: r['free'].append([t, None])
            elif r['free'] and r['free'][-1][1] is None: r['free'][-1][1] = t
    return r

class Disc:
    def __init__(self, iso): self.disc = disc.Disc(iso)
    def person(self, n):
        """[(what each pack holds: attack number -> result)]"""
        out = []; seen = set()
        try: d = self.disc.file(disc.number('person:%d' % n))
        except (KeyError, IndexError): return []
        for b, at in packs(d):
            e = entries(b, at); r = {}; ends = sorted(x for x in e if x) + [len(b)]
            for m in range(len(e) // 2):
                if 25 <= m % 50 < 35 and e[2 * m + 1] is not None: r[m // 50 * 10 + m % 50 - 25] = attack(b, e[2 * m], e[2 * m + 1], next(x for x in ends if x > e[2 * m + 1]))
            if r and str(r) not in seen: seen.add(str(r)); out.append(r)
        return out

if __name__ == '__main__':
    p = [x for x in sys.argv[1:] if x[0] != '-']; d = Disc(p[0]); csv = '-csv' in sys.argv; span = lambda q: '%s-%s' % (q[0], 'end' if q[1] is None else q[1])
    if csv: print('person,set,attack,length,blows (number:from-to),next,untouched,next_for')
    everybody = [n for a, b in ((1, 304), (1001, 1176), (2001, 2248), (3001, 3186), (4001, 4297)) for n in range(a, b + 1)]
    for n in everybody if p[1] == 'all' else map(int, p[1:]):
        for k, r in enumerate(d.person(n)):
            if not csv: print('person %d, set %d' % (n, k))
            for a, x in sorted(r.items()):
                bl, fr = ' '.join('%d:%s' % (q[0], span(q[1:])) for q in x['blows']), ' '.join(map(span, x['free']))
                then = {}
                for t, w in x['then']: then.setdefault(t, []).append(w)
                then = '' if all(w == 255 for _, w in x['then']) else ' / '.join('%d: %s' % (t, ' '.join('any' if w == 255 else str(w) for w in L)) for t, L in sorted(then.items()))
                if csv: print('%d,%d,%d,%g,%s,%s,%s,%s' % (n, k, a, x['length'], bl, '' if x['next'] is None else x['next'], fr, then))
                else: print('  attack %-3d %4g long   blows %-34s next %-5s untouched %s' % (a, x['length'], bl or '-', x['next'], fr or '-'))
