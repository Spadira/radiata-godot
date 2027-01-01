#!/usr/bin/env python3
"""The classes of the game: which one is built on which, how big, and what its numbered methods are.

    python tools/py/classtree.py Shop_             all classes with this in their name
    python tools/py/classtree.py SquareLinkMember  one class: base classes, size, every method by number
    python tools/py/classtree.py 160140            the same by the address of its class table
    python tools/py/classtree.py SquareLinkMember 3    only method 3, `x->v03()` in the sources, and who calls it
    python tools/py/classtree.py --write           docs/classes.txt, one line for each class table

The sources call methods by number: `((VObjVAt<4>*)w)->v44(a, b)` is method 44 of the table whose address stands at
+4 of w. The table is made of two words 0 and then the methods, so number n lies at table + 8 + 4 * n.

Nothing here is written by hand except the names. A constructor runs the constructor of the base class and then puts
its own table in place; a destructor puts its own table first and then the one of the base. So the order in which the
machine code writes tables to one place tells which class is built on which. The size is what is asked of
operator new in front of the constructor. Where the code does not show it, the entry stays empty.
"""
import bisect
import collections
import os
import re
import struct
import sys

import rs

NEW, NEW_ARRAY, DELETE = 0x124f10, 0x124f50, (0x124f30, 0x124f70, 0x124f90)
SWAPPED = 0x381180
ENDING = re.compile('^(?!.*_Construct).*(?:Destr|Delete|Free(?!ze)|Clear|End|Remove|Release|Close|Drop|Leave|Unload)')


def rows(name, columns):
    for line in open(os.path.join(rs.ROOT, 'docs', name), encoding='utf-8'):
        part = line.rstrip('\n').split(' | ', columns - 1)
        if len(part) == columns and re.fullmatch('[0-9a-f]{8}', part[0]):
            yield int(part[0], 16), part[1:]


class Classes:
    def __init__(self):
        self.text = {a: p for a, p in rows('functions.txt', 4)}
        self.name = {a: p[0] for a, p in self.text.items()}
        self.tables, self.count, self.about = {}, {}, {}
        for a, p in rows('globals.txt', 5):
            if 'class table' in p[2]:
                n = re.search(r'(\d+) method', p[2])
                self.tables[a], self.count[a], self.about[a] = p[0], int(n[1]) if n else 0, p[3]
        starts = set(self.name)
        starts.update(f['addr'] for f in rs.functions() if f['addr'] < SWAPPED)
        for which, base in rs.SWAP:
            starts.update(a if which else a & 0xfffffff for a, _ in rs.sweep(which, base))
        self.starts = sorted(starts)
        self.known = starts
        self.events = {a: self.follow(a) for a in self.starts}
        self.programs = collections.defaultdict(set)
        for a, seen in self.events.items():
            for e in seen:
                if e[0] == 'table':
                    self.programs[e[1]].add(a >> 28)
        self.methods = {t: [self.method(rs.word(t + 8 + 4 * i), self.programs[t]) for i in range(self.count[t])]
                        for t in self.tables}
        self._final = {}
        self.relate()
        self.meaning = {}
        path = os.path.join(rs.ROOT, 'docs', 'methods.txt')
        for line in open(path, encoding='utf-8') if os.path.exists(path) else ():
            part = line.rstrip('\n').split(' | ', 4)
            if len(part) == 5 and line[0] != '#' and part[3] != 'unknown':
                self.meaning[int(part[0], 16), int(part[1])] = '%s: %s' % (part[2], part[4])

    # -- reading machine code ------------------------------------------------------------------------------------

    def code(self, a):
        i = bisect.bisect_right(self.starts, a)
        end = self.starts[i] if i < len(self.starts) else a + 64
        out = []
        for k in range(min((end - a) // 4, 6000)):
            try:
                out.append(struct.unpack('<I', rs.read(a + 4 * k, 4))[0])
            except (KeyError, struct.error):
                break
        return out

    def follow(self, a):
        """What a function does with class tables, in the order of the code:
        ('table', table, object, offset)   a table is written to object + offset
        ('call', target, (object, offset) in a0, number in a0, place of the call)"""
        number, place, version = {0: 0}, {4: ('this', 0)}, collections.Counter()
        seen, pending = [], None
        for k, w in enumerate(self.code(a)):
            op, s, t, d = w >> 26, w >> 21 & 31, w >> 16 & 31, w >> 11 & 31
            low, what = (w & 0xffff ^ 0x8000) - 0x8000, w & 63
            stores = op in (1, 2, 3, 4, 5, 6, 7, 18, 20, 21, 31, 40, 41, 43, 57, 63)
            version[d if op in (0, 28) else 0 if stores else t] += 1
            if w == 0:
                pass
            elif op == 15:                                              # lui
                number[t] = (w & 0xffff) << 16
                place.pop(t, None)
            elif op in (9, 25):                                         # addiu, daddiu
                for have, plus in ((number, lambda x: (x + low) & 0xffffffff), (place, lambda x: (x[0], x[1] + low))):
                    if s in have:
                        have[t] = plus(have[s])
                    else:
                        have.pop(t, None)
            elif op == 13:                                              # ori
                if s in number:
                    number[t] = number[s] | w & 0xffff
                else:
                    number.pop(t, None)
                place.pop(t, None)
            elif op == 43:                                              # sw
                if number.get(t) in self.tables:
                    o = place.get(s, ('r%d.%d' % (s, version[s]), 0))
                    seen.append(('table', number[t], o[0], o[1] + low))
            elif op in (0, 28) and t == 0 and what in (0x21, 0x25, 0x2d):   # move
                for have in (number, place):
                    if s in have:
                        have[d] = have[s]
                    else:
                        have.pop(d, None)
            elif not stores:
                number.pop(d if op in (0, 28) else t, None)
                place.pop(d if op in (0, 28) else t, None)
            number[0] = 0
            if pending is not None:                                     # the delay slot belongs to the call
                seen.append(('call', pending, place.get(4), number.get(4), k))
                pending = None
                for q in list(range(2, 16)) + [24, 25]:
                    number.pop(q, None)
                    place.pop(q, None)
                    version[q] += 1
                place[2] = ('new%d' % k, 0)
            if op == 3:
                pending = (w & 0x3ffffff) << 2
        return seen

    def in_program(self, address, program):
        own = (program << 28) + address
        return own if address >= SWAPPED and program and own in self.known else address

    def method(self, address, programs):
        if address >= SWAPPED:
            for p in sorted(programs, reverse=True):
                if p and (p << 28) + address in self.known:
                    return (p << 28) + address
        return address

    def adapter(self, a):
        """The method behind an adapter: j TARGET with addiu a0, a0, -OFFSET in the delay slot."""
        try:
            jump, add = struct.unpack('<2I', rs.read(a, 8))
        except (KeyError, struct.error):
            return None
        if jump >> 26 == 2 and add >> 16 == 0x2484:
            return self.in_program((jump & 0x3ffffff) << 2, a >> 28), 0x10000 - (add & 0xffff)

    # -- who is built on whom ------------------------------------------------------------------------------------

    def first(self, a, offset, depth=0):
        """The table a destructor writes first at this offset."""
        for e in self.events.get(a, ()):
            if e[0] == 'table' and e[2:] == ('this', offset):
                return e[1]
            if e[0] == 'call' and e[2] == ('this', offset) and depth < 4 and e[1] not in DELETE:
                t = self.first(self.in_program(e[1], a >> 28), 0, depth + 1)
                if t:
                    return t

    def last(self, a, offset, depth=0):
        """The table that stands at this offset when a constructor is done."""
        out = None
        for e in self.events.get(a, ()):
            if e[0] == 'table' and e[2:] == ('this', offset):
                out = e[1]
            if e[0] == 'call' and e[2] and e[2][0] == 'this' and e[2][1] <= offset and depth < 5:
                out = self.last(self.in_program(e[1], a >> 28), offset - e[2][1], depth + 1) or out
        return out

    def final(self, a, depth=0):
        """All tables of an object after its constructor: {offset: table}."""
        if a in self._final:
            return self._final[a]
        out = {}
        if depth < 6 and not ENDING.search(self.name.get(a, '')):
            for e in self.events.get(a, ()):
                if e[0] == 'table' and e[2] == 'this':
                    out[e[3]] = e[1]
                if e[0] == 'call' and e[2] == ('this', 0):
                    out.update(self.final(self.in_program(e[1], a >> 28), depth + 1))
            self._final[a] = out
        return out

    def ends(self, a, i, e):
        """Whether the table is written here to take an object apart."""
        seen, called = self.events[a], lambda g: g[0] == 'call' and g[1]
        if e[2][0] == 'r':
            return any(called(g) in DELETE or 'Destruct' in self.name.get(self.in_program(g[1], a >> 28), '')
                       for g in seen[i + 1:i + 7] if g[0] == 'call')
        return e[2] == 'this' and (bool(ENDING.search(self.name.get(a, ''))) or any(called(g) in DELETE for g in seen)
                                   and not any(called(g) in (NEW, NEW_ARRAY) for g in seen))

    def relate(self):
        own = collections.defaultdict(set)
        for t, ms in self.methods.items():
            for m in ms:
                own[t].add(m)
                behind = self.adapter(m)
                if behind:
                    own[t].add(behind[0])
        count = lambda: collections.defaultdict(collections.Counter)
        apart, built, size, self.offsets = count(), count(), count(), count()
        for a, seen in self.events.items():
            program = a >> 28
            for i, e in enumerate(seen):
                if e[0] != 'table':
                    continue
                t = e[1]
                if e[2] == 'this' or e[2].startswith('new'):
                    self.offsets[t][e[3]] += 1
                destructor = e[2] == 'this' and a in own[t] and self.first(a, e[3]) == t
                if destructor or self.ends(a, i, e):
                    for g in seen[i + 1:]:
                        if g[0] == 'table' and g[2:] == e[2:]:
                            apart[t][g[1]] += 1
                            break
                        if destructor and g[0] == 'call' and g[2] == e[2:]:
                            b = self.first(self.in_program(g[1], program), 0)
                            if b:
                                apart[t][b] += 1
                                break
                else:
                    for g in reversed(seen[:i]):
                        if g[0] == 'table' and g[2:] == e[2:]:
                            built[t][g[1]] += 1
                            break
                        if g[0] == 'call' and g[2] and g[2][0] == e[2] and g[2][1] <= e[3]:
                            b = self.last(self.in_program(g[1], program), e[3] - g[2][1])
                            if b:
                                built[t][b] += 1
                                break
            asked = {'new%d' % e[4]: e[3] for e in seen if e[0] == 'call' and e[1] == NEW and e[3]}
            made = collections.defaultdict(dict)
            for e in seen:
                if e[0] == 'table' and e[2] in asked:
                    made[e[2]][e[3]] = e[1]
                if e[0] == 'call' and e[2] and e[2][0] in asked and e[2][1] == 0:
                    made[e[2][0]].update(self.final(self.in_program(e[1], program)))
            for n, tables in made.items():
                tables = {o: t for o, t in tables.items() if o < asked[n]}
                if tables:                                              # the object's own tables, not those of its parts
                    main = self.stem(tables[min(tables)])
                    for o, t in tables.items():
                        if self.stem(t) == main:
                            size[t][asked[n]] += 1
        self.base, self.size = {}, {}
        for t in self.tables:
            for x in list(built[t]):
                if apart[x][t]:                                         # the other way round when taken apart: not a base
                    del built[t][x]
            for votes in (apart[t], built[t]):
                fit = [(n, x) for x, n in votes.items() if n and x != t and self.count[x] <= self.count[t]]
                if fit:
                    self.base[t] = max(fit)[1]
                    break
            if len(size[t]) == 1:                                       # several sizes: a base class or a pattern of many
                self.size[t] = next(iter(size[t]))

    # -- who calls a method by its number ---------------------------------------------------------------------------

    def callers(self, t, n):
        """Functions that call number n through a class table at the same place in an object as this one. The code does
        not say which class the object has: unrelated classes with their table at the same place are in the list too."""
        if not hasattr(self, '_calls'):
            self._calls = collections.defaultdict(set)
            for a in self.starts:
                table, method = {}, {}                      # register -> place of the class table; -> (place, number)
                for w in self.code(a):
                    op, s, r, d = w >> 26, w >> 21 & 31, w >> 16 & 31, w >> 11 & 31
                    x = (w & 0xffff) - (w << 1 & 0x10000)
                    if op == 0x23:                                                                      # lw
                        found = (table[s], (x - 8) // 4) if s in table and x >= 8 and x % 4 == 0 else None
                        table.pop(r, None), method.pop(r, None)
                        if found:
                            method[r] = found
                        if 0 <= x < 0x400:
                            table[r] = x
                    elif op == 0 and w & 63 == 9:                                                       # jalr
                        if s in method:
                            self._calls[method[s]].add(a)
                    elif op == 0 and d:
                        table.pop(d, None), method.pop(d, None)
                    elif op in (9, 0xc, 0xd, 0xf, 0x20, 0x21, 0x24, 0x25, 0x37):
                        table.pop(r, None), method.pop(r, None)
        return sorted(self._calls.get((self.place(t), n), ()))

    # -- showing -------------------------------------------------------------------------------------------------

    def stem(self, t):
        return re.sub(r'_\w*Methods\d*$', '', self.tables[t])

    def called(self, a):
        behind = self.adapter(a)
        if behind:
            return '%s (object %x bytes further up)' % (self.name.get(behind[0], '%08x' % behind[0]), behind[1])
        return self.name.get(a) or '%08x' % a

    def comes_from(self, t, n):
        """The class a method was written for: the highest base class that has the same one."""
        while self.base.get(t) in self.methods and n < len(self.methods[self.base[t]]) \
                and self.methods[self.base[t]][n] == self.methods[t][n]:
            t = self.base[t]
        return t

    def means(self, t, n):
        """What the number is for, from docs/methods.txt: written once for the base class that brings it in."""
        while t is not None:
            if (t, n) in self.meaning:
                return self.meaning[t, n]
            t = self.base.get(t)

    # tables of small objects that are only made inside a larger one: the code shows the place in the larger one
    INNER = {0x150eb0: 0x10, 0x156040: 0x4c, 0x1561e0: 4}

    def place(self, t):
        if t in self.INNER: return self.INNER[t]
        return self.offsets[t].most_common(1)[0][0] if self.offsets[t] else None

    def show(self, t, only=None):
        line, b = [], t
        while b in self.base and len(line) < 20:
            b = self.base[b]
            line.append(self.tables[b])
        print('%08x %s  %s' % (t, self.tables[t], self.about[t]))
        print('  built on: ' + (' < '.join(line) or 'nothing found'))
        print('  size: %s, table at %s' % ('%x (hex)' % self.size[t] if t in self.size else 'not found',
                                           'not found' if self.place(t) is None else '+%x' % self.place(t)))
        kids = [self.tables[k] for k in sorted(self.base) if self.base[k] == t]
        if kids:
            print('  built on it: ' + ', '.join(kids[:40]) + (' and %d more' % (len(kids) - 40) if len(kids) > 40 else ''))
        for n, m in enumerate(self.methods[t]):
            if only is None or n == only:
                src = self.comes_from(t, n)
                behind = self.adapter(m)
                text = self.text.get(behind[0] if behind else m, ('', '', ''))[2]
                print('  v%02d %08x %-34s %s%s' % (n, m, self.called(m), '' if src == t else '[of %s] ' % self.stem(src), text[:110]))
        if only is not None and only < len(self.methods[t]):
            if self.means(t, only):
                print('  what the number is for: ' + self.means(t, only))
            who = self.callers(t, only)
            print('  number %d is called on objects with their table at the same place by %d functions (some may mean another class):'
                  % (only, len(who)))
            for a in who[:60]:
                print('      %08x %-34s %s' % (a, self.name.get(a, ''), self.text.get(a, ('', '', ''))[2][:100]))

    def write(self):
        path = os.path.join(rs.ROOT, 'docs', 'classes.txt')
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write('# The classes of the game, one line for each class table. Made by tools/py/classtree.py --write from the machine\n'
                    '# code; do not change it here. To look at one class with all its methods: python tools/py/classtree.py NAME\n'
                    '# table | name | built on | size of an object, place of the table in it (hex) | methods of its own by number (decimal);\n'
                    '# those that are missing are the ones of the base class. In the sources method 3 is v03 or v3. "-" = not found.\n'
                    '# A name with a digit at its end is the second, third table of the same class. ">" = goes on to the method of the whole object.\n')
            for t in sorted(self.tables):
                b = self.base.get(t)
                mine = []
                for n, m in enumerate(self.methods[t]):
                    if b is None or n >= len(self.methods[b]) or self.methods[b][n] != m:
                        behind = self.adapter(m)
                        mine.append('%d %s' % (n, '>' + (self.name.get(behind[0]) or '%08x' % behind[0]) if behind
                                               else self.name.get(m) or '%08x' % m))
                at = self.place(t)
                f.write('%08x | %s | %s | %s, %s | %s\n' % (t, self.tables[t], self.tables.get(b, '-'),
                        '%x' % self.size[t] if t in self.size else '-', '-' if at is None else '+%x' % at, ', '.join(mine)))
        print('%d class tables, %d with a base class, %d with a size' % (len(self.tables), len(self.base), len(self.size)))


def main(args):
    if not args:
        return print(__doc__)
    c = Classes()
    if args[0] == '--write':
        return c.write()
    want = args[0]
    if re.fullmatch('(0x)?[0-9a-f]{6,8}', want) and int(want, 16) in c.tables:
        found = [int(want, 16)]
    else:
        found = [t for t in sorted(c.tables) if c.tables[t] == want or c.stem(t) == want] or \
                [t for t in sorted(c.tables) if c.stem(t).rstrip('0123456789') == want]
    if found:
        for t in found:
            c.show(t, int(args[1]) if len(args) > 1 else None)
    else:
        for t in sorted(c.tables):
            if want.lower() in c.tables[t].lower():
                print('%08x %-36s built on %s' % (t, c.tables[t], c.tables.get(c.base.get(t), '-')))


if __name__ == '__main__':
    main(sys.argv[1:])
