"""missile_ends.py -- what ends a missile, how it ends and how it turns, read from the figure's own script. For flight() of export_missiles.py; not started by itself.
asks   what its script asks once a picture while it flies, in this order: [what, number, which of `ends`]. what: hit (at least so many), floor (not higher above it),
       way (its push or throw is over), walked (so far), gone (the one it is for is no longer there, has no HP or this ailment)
ends   each end as the script has it, only what it says:
       play movement; stops pictures until its push or throw is thrown away, without it it flies on; push a second one; off its shapes strike no more; fades pictures until it is gone;
       floor it is put on the floor; hangs it stays with the one it is for: [part of his, share of the way each picture]; leaves which of `burst`; after they come only when the movement is over; gone it goes then
late   1 = it asks only when its push or throw is over
turns  homes: turns towards the one it is for: [speed at first, speed then, pictures until then, round y only, part of his, pictures it waits, how many it does so (-1 = always), how many waits of its script come first];
       speeds in radians a picture
       like: at the beginning it is turned as "me" (the sender) or "target" is, and [x, y, z] more; level: it is set level at the beginning
       from: it begins at the "target" or at the "leader" the player leads, so far off; looks: turned with the way from its sender to him, and then it looks at him
A picture is 1/60 s here."""
import struct

SOLID = 0xc00000                                                               # bits of the body: its two kinds of striking shapes
TARGET, SENDER, WHO = 0x32, 0x37, 0x1a                                          # values of an actor: whom he aims at, whose missile it is, he himself
LEADER = 9900
OWN = 9953                                                                     # persons 9953 to 9962 stand for the variables 1000 to 1009
WAY_OVER = 1100                                                                # variable: 0 = none of the waits that were only noted goes on
PICTURE = 2                                                                    # a picture of the original lasts two of 1/60 s


# a word of the script, read as a float
def real(x):
    return round(struct.unpack('<f', struct.pack('<I', x & 0xffffffff))[0], 6)


# four words as a name of up to 16 letters
def name(words):
    return struct.pack('<4I', *words).split(b'\0')[0].decode('latin1')


class Script:
    """rows of a figure's script by their place, without the part for being taken away"""

    # rows: [place, moment, command, bits, words]; notes which variables name the target, the sender or the leader
    def __init__(self, rows):
        self.rows = [r for r in rows if r[1] != 'end']
        self.at = {r[0]: i for i, r in enumerate(self.rows)}
        self.v = {}                                                            # variables that name somebody
        for _, _, op, bits, a in self.rows:
            if op == 0x14 and len(a) == 3 and a[0] == 0x210:
                self.v[a[1] - 1000 + OWN] = {(TARGET, 0): 'target', (SENDER, 0): 'me', (WHO, LEADER): 'leader'}.get((a[2] >> 24, a[2] & 0xffff))

    def who(self, x):
        """whom a number names; the two variables hold target and sender when the script does not say otherwise"""
        return self.v.get(x & 0xffff, {OWN: 'target', OWN + 1: 'me'}.get(x & 0xffff))

    def jump(self, i):
        """index of the row a jump leads to"""
        at, _, _, _, a = self.rows[i]
        far = a[0] & 0xffffff
        return self.at.get(at + 1 + len(a) + (far - 0x1000000 if far & 0x800000 else far))


def asked(a, s):
    """what a condition asks: (what, number, whether it jumps when that is so) or None"""
    kind, no, how = a[0] >> 24 & 0x7f, a[0] >> 31, a[1] >> 29 & 3
    if kind == 0x13:
        return 'hit', a[2] + (how == 3), not no
    if kind == 0x12:                                                           # "higher than" turned round
        return 'floor', a[2], bool(no)
    if kind == 2 and a[1] & 0xfff == WAY_OVER:
        return 'way', 0, not no
    if kind == 7 and a[1] >> 16 & 0xff == 8 and how == 2:
        return 'walked', a[2], not no
    if kind == 7 and s.who(a[1]) == 'target' and a[1] >> 16 & 0xff in (0, 0xc):
        return 'gone', a[2], not no
    return None


def end(s, i, cause, bursts):
    """one end, from row i on"""
    out, pauses, seen, todo = {}, 0, set(), [i]
    while todo:                                                                # what it leaves: every way through its jumps
        k = todo.pop()
        if k is None or k in seen or k >= len(s.rows) or s.rows[k][2] == 0:
            continue
        seen.add(k)
        op, a = s.rows[k][2], s.rows[k][4]
        if op == 2:
            todo.append(s.jump(k))
        if op != 2 or a[0] >> 24:
            todo.append(k + 1)
    for k in range(i, len(s.rows)):
        at, _, op, bits, a = s.rows[k]
        own = not bits & 1
        if op == 0 or op == 0xd0 and own and bits & 8:                         # over, or it takes somebody else for its target: back() has the rest
            break
        if op == 0x0f:
            pauses += 1
        elif op == 0x23 and own and a[1] >> 24 in (1, 3):                      # its movements lie in place 2; those of the sword 4034 in place 0
            out.setdefault('play', a[1] & 0xffffff)
        elif op == 0x29 and own and bits >> 1 & 3 == 2:
            out.setdefault('stops', pauses * PICTURE)
            out.pop('push', None)
        elif op == 0x2a and own and bits >> 4 == 5 and cause == 'way':         # while another movement runs it is not taken
            v = [real(x) for x in a[1:]]
            out['push'] = dict(speed=v[:3], far=v[3] if a[0] == 8 else 0.0)
        elif op == 0x2a and own and bits >> 4 == 4 and a[0] & 0xff and s.who(a[1]) == 'target':
            how, part, k2 = a[0] >> 16, '', 2
            if how >> 2 & 3 == 1:
                part, k2 = name(a[2:6]), 6
            k2 += 3 * (how >> 4 & 1) + (how >> 5 & 1) + (how >> 6 & 1)
            out['hangs'] = [part, real(a[k2]) if a[0] & 0xff == 4 and how >> 7 & 1 else 1.0]
        elif op == 0x2f and own and a[0] & SOLID and not a[1] & SOLID:
            out['off'] = 1
        elif op == 0x32 and own and a[0] & 0x40 and not a[2]:
            out['fades'] = int(a[1])
        elif op == 0x30 and own and bits >> 5 == 0 and a[0] >> 16 & 1:
            out['floor'] = 1
        elif op == 0x03 and a[0] == 0x10006 and not bits >> 6 and 'leaves' not in out:
            out['after'] = 1
        elif op == 0x21 and own:
            out['gone'] = 1
        elif at in bursts:
            out.setdefault('leaves', [])
    out.pop('leaves', None)
    left = [n for n, at in enumerate(bursts) if s.at[at] in seen]
    if left:
        out['leaves'] = left
    else:
        out.pop('after', None)
    return out


def ends(rows, bursts):
    """asks, ends, late of this script. bursts: places in the script where it makes what it leaves"""
    s, out, asks, k, waits = Script(rows), [], [], 0, False
    while k < len(s.rows) and not (s.rows[k][2] == 0x2a and not s.rows[k][3] & 1 and s.rows[k][3] >> 4 in (3, 5)):
        k += 1
    while k < len(s.rows) and s.rows[k][2] != 0x0f and not (s.rows[k][2] == 0x02 and s.rows[k][4][0] >> 24 and asked(s.rows[k][4], s)):      # the sword 4034 asks before its first pause
        waits |= s.rows[k][2] == 0x03 and not s.rows[k][3] >> 6 and s.rows[k][4][0] & 0xffff == 6 and s.rows[k][4][0] >> 17 & 1
        k += 1
    while k < len(s.rows) and s.rows[k][2] in (0x0f, 0x02):
        a = s.rows[k][4]
        if s.rows[k][2] == 0x02 and a[0] >> 24:
            q, back = asked(a, s), a[0] >> 23 & 1
            if q:
                e = end(s, s.jump(k) if q[2] else k + 1, q[0], bursts)
                if e not in out:
                    out.append(e)
                asks.append([q[0], q[1], out.index(e)])
            if back:
                break
        k += 1
    return dict(asks=asks, ends=out, **(dict(late=1) if waits and asks else {}))


def turns(rows):
    """how it is turned by its own script, and the place it takes, before it begins to ask; as if there is one it is for"""
    s, out, speed, waited, waits, k = Script(rows), {}, 0.0, 0, 0, 0
    while k is not None and k < len(s.rows):
        at, _, op, bits, a = s.rows[k]
        k += 1
        if op == 0x0f:
            break
        if op == 0x02 and not a[0] >> 24:
            k = s.jump(k - 1)
        elif op == 0x03 and not bits >> 6:
            waits += 1
            waited += a[0] == 1 and -int(-real(a[1]) // PICTURE) * PICTURE
        elif op == 0x30 and not bits & 1:
            if bits >> 5 == 1 and s.who(a[1]) in ('target', 'leader'):
                out['from'] = [s.who(a[1]), [0.0, 0.0, 0.0]]
            elif bits >> 5 == 0 and bits >> 3 & 3 and 'from' in out:           # so far from where it is now, along its own axes
                out['from'][1] = [x + real(y) for x, y in zip(out['from'][1], a[1:4])]
        elif op == 0x2d and not bits & 1:
            w, p, angles = a[0], 1, []
            axes = [w >> 6 + n & 1 for n in range(3)]
            for x in axes:
                angles.append(real(a[p]) if x else 0.0)
                p += x
            before, glide = speed, 0.0
            if w >> 12 & 1:
                speed, glide = real(a[p]), real(a[p + 1])
                p += 2
            what, how, part = w & 15, w >> 4 & 3, name(a[p:p + 4]) if bits >> 2 & 3 == 1 else ''
            if what == 15 and axes == [0, 1, 0] and how == 0:
                out['level'] = 1
            elif what == 9 and how == 0 and axes == [1, 1, 1]:
                out['like'] = [s.who(a[-1]), angles]
            elif what == 1 and how == 0 and 'from' in out:
                out['looks'] = 1
            elif what == 1 and how == 1:
                lasts = w >> 16
                out['homes'] = [before if glide > 0 else speed, speed, glide, int(not axes[0]), part, waited, -1 if lasts == 0xffff else lasts, waits]
    return out
