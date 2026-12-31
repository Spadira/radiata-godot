"""missile_rows.py -- what the pattern reader of export_missiles.py cannot see in a script that sends figures off: whom its variables name, at which level of a big spell a figure is sent,
and where it is put. The script is gone through once for each level, as the game would, with names instead of people: 'me' the sender, 'target' the one his blows are for,
'kept' the one his battle script remembers (a friend who needs help), 'item' one of a list.
follow() gives {place of the command that makes the figure: what is said about it}; keys that say nothing new are left out:
levels  levels of the spell at which it is sent; waits  pictures it comes later, when that depends on the level
each    'own' = one for everybody of the sender's side, 'one' = one for somebody of his side by chance
aims    whom it is for
put     {who, part, off, turned, floor} or {place, off, turned, floor}: where it begins; off along the axes of the room, or turned with whom it is put at; floor = on the ground there
holds   {who, part, off}: with whom it stays
unless  [place, distance] or [place, distance, 1]: not sent when the sender stands so near to that place of the room; 1 = the height between them counts, too
Cmd02_Jump, Cmd14_Set, Cmd20_Actor, Cmd2a_Move, Cmd30_Place, Cmdd0_FighterAct, Cmdd2_FighterList, Script_ReadPoint of the game (docs/story-commands.md of radiata-decomp)."""
import struct

LEVELS = 1, 2, 3
VARIABLES, HUNG, NOTES = range(9953, 9963), 9950, range(1000, 1010)            # as an actor: the one a variable holds; what hangs on the sender; the variables themselves
TARGET, LEVEL, HIMSELF, HANDS_OUT = 0x32, 0x36, 0x1a, (1, 3, 5)                               # questions about a fighter; orders of a list
OWN_SIDE, ENEMIES, HIS_TARGET, REMEMBERED = 1, 2, 3, 4                          # lists
SHOWN, FAR = 0x1f41, 5000                                                       # flag: figures are shown; numbers of figures end here
MOST = 4000                                                                     # commands gone through before it is given up


# a word of the script, read as a float
def real(x):
    return round(struct.unpack('<f', struct.pack('<I', x & 0xffffffff))[0], 6)


# four words as a name of up to 16 letters
def name(words):
    return struct.pack('<4I', *words).split(b'\0')[0].decode('latin1')


# the lower 24 bits of a word as a number that may be below 0
def signed(x):
    return (x & 0xffffff) - ((x & 0x800000) << 1)


class Walk:
    """one way through a script. level: of the spell; hand: variables it is handed, number -> what they hold"""

    # words: the script; level: of the spell; hand: what its variables hold at the beginning
    # left: the movement is left at this time, so what stands later does not come and its end part is gone through as well; None = only what comes before the end part
    def __init__(self, words, level, hand=None, left=None):
        self.left, self.ending = left, 0
        self.w, self.level, self.v = [x & 0xffffffff for x in words], level, dict(hand or {})
        self.rows, self.unknown, self.guard, self.late, self.before, self.t = {}, [], [], 0, None, None
        self.each = None

    def who(self, x):
        """whom a word of a command names"""
        n = x & 0xffff
        if n == 0:
            return 'me'
        if n in VARIABLES:
            return self.v.get(1000 + n - VARIABLES[0], 0)
        return 'hung' if n == HUNG else n

    def value(self, kind, x):
        """what a side of command 14 stands for"""
        if kind == 15:
            return x
        if kind == 1:
            return 'chance' if x & 0xffff == 0 else self.v.get(x & 0xffff, 0)
        if kind == 2 and self.who(x & 0xffffff) == 'me':
            return {TARGET: 'target', LEVEL: self.level, HIMSELF: 'me'}.get(x >> 24, 0)
        return 0

    def set(self, a):
        """command 14"""
        k, to = a[0], a[1] & 0xffff
        if k >> 4 & 15 != 1:
            return
        x, old = self.value(k >> 8 & 15, a[2]), self.v.get(to, 0)
        how = k & 7
        if how == 0:
            self.v[to] = x
        elif isinstance(old, tuple) and old[0] == 'count' and how == 2:         # counted down: the number of one of them
            self.v[to] = ('number', old[1])
        elif old == 'chance' and how == 5 and isinstance(x, tuple):
            self.v[to] = ('any', x[1])
        elif isinstance(old, int) and isinstance(x, int) and how in (1, 2):
            self.v[to] = old + x if how == 1 else old - x

    def list(self, bits, a):
        """command d2"""
        a = list(a)
        if bits & 1:
            a.pop(0)
        order, which, to = bits >> 2, a[0] & 0xffff, a[0] >> 16
        if bits & 2:
            which = self.v.get(which, 0)
        if order == 0:
            self.v['list'] = which
            self.v[to] = ('count', which)
        elif order in HANDS_OUT:
            made = self.v.get('list')
            if made == HIS_TARGET:
                self.v[to] = 'target'
            elif made == REMEMBERED:
                self.v[to] = 'kept'
            else:
                self.v[to] = 'item'
                self.each = 'one' if isinstance(which, tuple) and which[0] == 'any' else {OWN_SIDE: 'own', ENEMIES: 'enemies'}.get(made)
        else:
            self.v[to] = 0

    def holds(self, a):
        """does the condition of a jump hold? None = not known"""
        k, no = a[0] >> 24 & 0x7f, a[0] >> 31
        if k == 0:
            yes = True
        elif k == 1:
            x, yes = 1 if a[1] & 0xffff == SHOWN else 0, None
            yes = self.compare(x, a)
        elif k == 2:
            yes = self.compare(self.v.get(a[1] & 0xfff, 0), a)
        elif k == 7:
            who, what = self.who(a[1] & 0xffff), a[1] >> 16 & 255
            yes = self.compare(self.level, a) if who == 'me' and what == LEVEL else None
        elif k == 14:
            yes = True
        elif k == 6 and a[2] >> 30 & 1 and self.who(a[1]) == 'me':              # near a place: the figure behind it is not sent
            self.guard.append([[(a[1] >> 24 | a[2] << 8) & 0xffff, a[2] >> 16 & 0x3fff] + [1] * (not a[2] >> 31)])
            return False
        else:
            yes = None
        if yes is None:
            self.unknown.append((k, hex(a[1]), hex(a[2])))
            return False
        return yes != bool(no)

    # asks a condition of a jump: x is what is known of the value, a its words. None = it cannot be said
    def compare(self, x, a):
        y, how = a[2], a[1] >> 29 & 3
        if a[1] >> 31:
            y = self.v.get(y & 0xffff, 0)
        if isinstance(x, tuple):
            x = {'count': 1, 'number': 0}.get(x[0], 1)
        elif isinstance(x, str):
            x = 1
        if not isinstance(y, int):
            return None
        return x == y if how == 0 else x >= y if how == 2 else x > y

    def point(self, bits, a, floor):
        """Script_ReadPoint: where command 30 puts something"""
        way, part, off = bits >> 5 & 7, bits >> 1 & 3, bits >> 3 & 3
        out, a = {}, list(a)
        if way in (0, 1):
            out['who'] = self.who(a.pop(0)) if way else 'me'
            if part == 1:
                out['part'], a = name(a[:4]), a[4:]
        elif way == 3:
            n = a.pop(0)
            out['place'] = self.v.get(n, 0) if n in NOTES else n
        elif way == 4:
            out['point'], a = [real(x) for x in a[:3]], a[3:]
        else:
            return None
        if off:
            out.update(off=[real(x) for x in a[:3]], turned=int(off == 2))
        if floor:
            out['floor'] = 1
        return out

    # follows the script from its beginning and notes each figure it sends off in rows
    def go(self):
        w = self.w
        end, i, made = w[2] if 0 < w[2] < len(w) else len(w), 3, 0
        for _ in range(MOST):
            if i >= end:
                break
            op, bits = w[i] & 255, w[i] >> 16 & 255
            n = w[i] >> 8 & 255 if op < 0xf0 else 0
            a, here = w[i + 1:i + 1 + n], i
            i += 1 + n
            if op == 0xf0:
                kind = w[here] >> 28 & 7
                if kind == 7:
                    if self.left is None:
                        break
                    self.ending = 1
                if kind == 3:
                    t = (w[here] >> 8 & 0xfffff) - ((w[here] >> 8 & 0x80000) << 1)
                    self.t = max(t, 0) if t > -100000 else 0
                    if self.left is not None and self.t > self.left and not self.ending:
                        while i < end and not (w[i] & 255 == 0xf0 and w[i] >> 28 & 7 == 7):
                            i += 1 + (w[i] >> 8 & 255 if w[i] & 255 < 0xf0 else 0)
                    if self.t != self.before:
                        self.late, self.before = 0, self.t
            elif op == 0:
                break
            elif op == 0x0f:
                self.late += 1
            elif op == 2:
                jumps = 2 if a[0] >> 24 else 0
                if jumps:
                    a = w[here + 1:here + 4]
                    jump = self.holds(a)
                else:
                    jump = True
                self.guard = [g for g in self.guard if g[-1] != 'done']
                if jump:
                    i = here + 2 + jumps + signed(a[0])
                elif a[0] >> 24 & 0x7f == 6 and self.guard:
                    self.guard[-1] = [self.guard[-1][0], here + 2 + jumps + signed(a[0])]
            elif op == 5 and self.compare(self.v.get(a[0] & 0xfff, 0), [0] + list(a)) and bits & 0x7f == 2:
                break
            elif op == 0x14:
                self.set(a)
            elif op == 0xd2:
                self.list(bits, a)
            elif op == 0x20 and bits & 1 and a and not 4000 < a[0] & 0xffff < FAR:
                self.v[17] = 'other'                                            # somebody who is called for help
            elif op == 0x20 and bits & 1 and a:
                row = dict(late=self.late)
                near = [g[0] for g in self.guard if len(g) > 1 and here < g[1]]
                if near:
                    row['unless'] = near[-1]
                self.rows.setdefault(here, row)
                made = ('figure', here)
                self.v[17] = made
            elif op in (0x30, 0x2a, 0xd0, 0xd1) and bits & 1:
                it = self.who(a[0])
                if not (isinstance(it, tuple) and it[0] == 'figure'):
                    continue
                row, a = self.rows[it[1]], a[1:]
                if op == 0x30:
                    row['put'] = self.point(bits, a[1:], a[0] >> 16 & 1) or row.get('put')
                elif op == 0xd1:                                               # as large as somebody is (Cmdd1_PartScale)
                    if bits & 8:
                        row['fits'] = self.who(a[0])
                elif op == 0xd0:
                    if bits & 2:
                        a = a[1:]
                    row['missile'] = struct.pack('<2I', *a[1 if bits & 8 else 0:][:2])[3] == 2
                    row['aims'] = self.who(a[0]) if bits & 8 else 'target'
                    if row['aims'] == 'item' or row.get('put', {}).get('who') == 'item':
                        row['each'] = self.each
                elif bits >> 4 == 4 and a and a[0] & 0xff not in (0, 0xff):
                    how = a[0] >> 16                                            # bits 0-1: 0 the script's own actor, 1 one named next; 2-3: a part is named; 4: an offset
                    if how & 3 < 2:
                        k, stay = 1, dict(who='me')
                        if how & 3:
                            stay['who'], k = self.who(a[1]), 2
                        if how >> 2 & 3 == 1:
                            stay['part'], k = name(a[k:k + 4]), k + 4
                        if how >> 4 & 1:
                            stay['off'] = [real(x) for x in a[k:k + 3]]
                        row['holds'] = stay
            if bits & 1 and a and op not in (0x02, 0x20):
                it = self.who(w[here + 1])
                if isinstance(it, tuple) and it[0] == 'figure':
                    self.said(it[1], op, bits, w[here + 2:here + 1 + n])
        else:
            self.unknown.append(('endless', 0, 0))
        for row in self.rows.values():
            for key in ('put', 'holds'):
                self.settle(row.get(key))
        return self

    def said(self, figure, op, bits, a):
        """one command about a figure this script has made; for those who want more of it (export_missile_leaves.py)"""

    def settle(self, spot):
        """what hangs on the sender is a part of his; one put at another figure is put where that one is held"""
        if spot and spot.get('who') == 'hung':
            spot['who'] = 'me'
        elif spot and isinstance(spot.get('who'), tuple):
            other = self.rows[spot['who'][1]]
            by = dict(other.get('holds') or other.get('put') or dict(who='me'))
            self.settle(by)
            spot.pop('part', None)
            spot.update(who=by['who'], off=[round(x + y, 6) for x, y in zip(by.get('off', [0, 0, 0]), spot.get('off', [0, 0, 0]))], turned=1)
            if 'part' in by:
                spot['part'] = by['part']


def follow(words, hand=None):
    """what the file's head says. hand: what the variables hold when the script begins, by level. Also what could not be judged: [number of the condition, its words]"""
    out, odd = {}, []
    for level in LEVELS:
        walk = Walk(words, level, hand(level) if hand else None).go()
        odd += walk.unknown
        for at, row in walk.rows.items():
            if not row.pop('missile', 0):
                continue
            one = out.setdefault(at, dict(row, levels=[], lates=[]))
            one['levels'].append(level)
            one['lates'].append(row['late'])
    for row in out.values():
        row.pop('late')
        lates = row.pop('lates')
        row['waits'] = lates[0] if len(set(lates)) == 1 else dict(zip(map(str, row['levels']), lates))
        if row['levels'] == list(LEVELS):
            del row['levels']
        if row.get('aims') == 'target':
            del row['aims']
        put = row.get('put')
        if put and put.get('who') == 'me' and not put.keys() & {'off', 'floor'}:       # at his feet or a part of his: 'node' of the row
            del row['put']
    return out, odd
