"""dayplan.py ISO PERSON [PLAN] | -at HOUR ISO [ROOM] | -csv ISO | -check ISO -- the daily lives of the people (docs/field.md): where somebody is at which hour, and which of their scripts
runs then. PLAN is the number of the plan (1 = the usual one; the story switches to others). -at lists where everybody's plan 1 has them at an hour (10.5 = half past ten); ROOM is hexadecimal. Reads only.
ISO is the disc image. Names come from docs/people.csv."""
import csv, os, struct, sys
import attacktimes, disc, storyscript

# sectors of each person in file 185, person 1 first. The game has this as a table of a loaded file.
SIZES = ('11111111111111111121111111111111111111111111111111111121111111111111111111121211111111111111111111111111111111111111111111111111111111111111111111111111'
         '11101111111111111111111111111111111111111111111111111111111111111111111111111111111101111111001000001100000001111111111111111111111111111111111111111111')
FILE, NOWHERE = 185, 9999

class Step:
    """from, to in seconds of the day; exact: not before this time and at once; room None = unchanged, NOWHERE = out of the world; script (kind, number) or None"""
    def __init__(s, t, exact): s.t, s.exact, s.to, s.room, s.script, s.more = t, exact, 86400, None, None, []

def people(iso):
    d = disc.Disc(iso).file(FILE); at = 0; out = {}
    for n, c in enumerate(SIZES, 1):
        size = int(c, 36) * 2048; b = d[at:at + size]; at += size
        if b[:4] != b'Kods': continue
        e = attacktimes.entries(b); ends = sorted(x for x in e if x) + [len(b)]
        out[n] = {k: storyscript.Script(b, x, next(y for y in ends if y > x)) for k, x in enumerate(e) if x and b[x:x + 3] == b'EVD'}
    return out

def steps(s):
    """what a plan says, hour by hour; jumps inside a plan are not followed, all branches are listed"""
    out = []
    for i, text, _, _ in s.lines:
        w = s.w[i]; op = w & 255; b = w >> 16 & 255; a = s.w[i + 1:i + 1 + (w >> 8 & 255)] if op < 0xf0 else ()
        if op == 0xf0:
            v = w >> 8 & 0xfffff; q = Step(v & 0x1ffff, v >> 19 & 1)
            if out: out[-1].to = q.t
            out.append(q)
        elif out and op == 0xc1:
            v = NOWHERE if b & 0x80 or not b & 2 else a[b & 1] & 0xffff
            if b & 4: out[-1].more.append(text)
            else: out[-1].room = v
        elif out and op == 4: out[-1].script = (b & 15, a[0] & 0xffff)
        elif out and op not in (0, 0xff): out[-1].more.append(text)
    return out[:-1]

def hour(t): return '%02d:%02d' % (t // 3600, t % 3600 // 60)
def where(r): return 'away' if r == NOWHERE else '?' if r is None else 'room %x' % r

if __name__ == '__main__':
    p = [x for x in sys.argv[1:] if x[0] != '-']; at = float(p.pop(0)) if '-at' in sys.argv else None; P = people(p[0]); names = {}
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'docs', 'people.csv')
    if os.path.exists(here): names = {int(r[0]): r[1] for r in csv.reader(open(here, encoding='utf-8')) if r[0].isdigit()}
    if '-check' in sys.argv:
        bad = [(n, k) for n, q in P.items() for k, s in q.items() if s.bad]; ST = [(n, k, steps(s)) for n, q in P.items() for k, s in q.items()]
        print(len(P), 'people,', len(ST), 'plans,', sum(len(x[2]) for x in ST), 'steps; do not fit:', bad[:5]); print('not in order of time:', [(n, k) for n, k, x in ST if any(u.t > v.t for u, v in zip(x, x[1:]))][:12]); sys.exit()
    if '-csv' in sys.argv:
        print('person,name,plan,from,to,room,script,exactly')
        for n, q in P.items():
            for k, s in q.items():
                for x in steps(s): print('%d,%s,%d,%s,%s,%s,%s,%s' % (n, names.get(n, ''), k, hour(x.t), hour(x.to), '' if x.room is None else 'away' if x.room == NOWHERE else '%x' % x.room, '%s %d' % ({2: 'stays', 4: 'walks'}.get(x.script[0], x.script[0]), x.script[1]) if x.script else '', 'x' if x.exact else ''))
    elif at is not None:
        for n, q in P.items():
            r = None
            for x in steps(q[1]) if 1 in q else ():
                if x.t > at * 3600: break
                r = x.room if x.room is not None else r
            if r is not None and (len(p) < 2 or r == int(p[1], 16)): print('%3d %-12s %s' % (n, names.get(n, ''), where(r)))
    else:
        n = int(p[1]); print(n, names.get(n, ''), '- plans', sorted(P.get(n, ())))
        for k in [int(p[2])] if len(p) > 2 else sorted(P.get(n, ())):
            print('plan', k); r = None
            for x in steps(P[n][k]):
                r = x.room if x.room is not None else r
                print('  %s%s-%s  %-9s %-14s %s' % (hour(x.t), '!' if x.exact else ' ', hour(x.to), where(r), '%s, script %d' % ({2: 'stays', 4: 'walks'}.get(x.script[0], x.script[0]), x.script[1]) if x.script else '', '; '.join(x.more)[:110]))
