"""Shops: who sells what, for how much, and how that changes with the story. Everything is read from the disc.

    python tools/game_files/shops.py ISO                    # all shops at the start of the game
    python tools/game_files/shops.py ISO 112                # one shopkeeper through the whole story
    python tools/game_files/shops.py ISO -item "steel"      # where something is sold, and from when
    python tools/game_files/shops.py ISO -items             # the table of all things as CSV"""
import re, struct, sys
import disc, storyscript, texts

# name, scene, script. Scene 516 brings the one great change of stock, on both sides. Script 8 of scene 800 would give part of it earlier, but nothing starts it.
STEPS = (('new game', 800, 2), ('scene 516', 516, 4), ('unused?', 807, 9))

def number(s): return int(s[:-1], 16) if s.endswith('h') else int(s)

class Shops:
    def __init__(self, D):
        self.D = D; L = texts.Letters(D); one = lambda n: next(iter(disc.pieces(D.file(n))))[2]
        t, names, people = one(23), one(24), one(18); say = lambda d, p, n: re.sub(r'\{[^}]*\}', '', texts.show(d, p, L, p + n)[0]).strip()
        self.items = [dict(zip(('effect', 'buy', 'sell', 'sort', 'kind', 'flags', 'word'), (e, b, s, k & 15, k >> 4, f, w))) for e, b, s, k, _, f, w in (struct.unpack_from('<6xH4xIIBBHH', t, i) for i in range(0, len(t) - 27, 28))]
        self.name = [say(names, 42 * i, 42) for i in range(len(names) // 42)]
        self.who = [say(people, 572 * i + 0x2c, 36) for i in range(len(people) // 572)]
        b = D.file(5); T = next(b[p:p + z] for i, _, p, z in disc.pack(b) if i == 0); self.at = struct.unpack_from('<%dI' % (struct.unpack_from('<H', T, 4)[0]), T, 8)
        self.events = D.file(186)

    def script(self, scene, n):
        at = self.at[scene]; end = min(x for x in self.at if x > at)
        d = next(d for name, _, d in disc.pieces(self.events[at << 11:end << 11]) if name == '%d.0' % n)
        return storyscript.Script(d, 0)

    def hand_out(self, scene, n, have=None):
        """follows a script that gives things to people. have = {person: {item: [how many, not for sale]}}"""
        have = {} if have is None else {p: {i: list(x) for i, x in g.items()} for p, g in have.items()}
        s = self.script(scene, n); place = {l[0]: j for j, l in enumerate(s.lines)}; j = 0; g = None; seen = set()
        while j < len(s.lines) and j not in seen:
            seen.add(j); t = s.lines[j][1]; j += 1
            if m := re.match(r'own /1 (\S+)$', t): g = have.setdefault(number(m[1]) & 0xffff, {})
            elif m := re.match(r'goto (\d+)$', t): j = place[int(m[1])]
            elif g is not None and (m := re.match(r'self wear /2 (\S+)$', t)):
                if number(m[1]) & 0xffff in g: g[number(m[1]) & 0xffff][1] = True                    # worn
            elif g is not None and (m := re.match(r'self items (?:/(\w+) )?(\S+)(?: (\S+))?$', t)):
                how, v = int(m[1] or '0', 16), number(m[2]); i, k = v & 0xffff, v >> 16; x = g.setdefault(i, [0, False])
                x[0] += -k if how & 6 == 2 else k; x[1] |= bool(how & 0x20 and number(m[3]) & 1)
                if x[0] <= 0: del g[i]
        return have

    def stages(self):
        a = self.hand_out(800, 2); b = self.hand_out(516, 4, a); c = self.hand_out(807, 9, b)
        return list(zip([s[0] for s in STEPS], (a, b, c)))

    def keepers(self):
        """people with a script that opens the shop's window with themselves as the seller"""
        out = []
        for n in range(1206 + 1, 1206 + 305):
            try: F = self.D.file(n)
            except (KeyError, IndexError): continue
            if any(t == 'window 7 order 7 34 1' for _, x in disc.parts(F) for _, _, d in disc.pieces(x) for a in storyscript.scripts(d) for _, t, _, _ in storyscript.Script(d, a).lines): out.append(n - 1206)
        return out

def side(k):
    """the side on which keeper k still sells after the choice of scene 516; the others get no plan for the day any more (file 184)"""
    return 'human side' if k <= 136 or k in (295, 299, 304) else 'nonhuman side' if 165 <= k <= 224 else ''

def goods(g): return sorted(i for i, x in g.items() if not x[1])

def main():
    if len(sys.argv) < 2: sys.exit(__doc__)
    S = Shops(disc.Disc(sys.argv[1])); a = sys.argv[2:]; line = lambda i: '%4d %-22s %7d %7d' % (i, S.name[i], S.items[i]['buy'], S.items[i]['sell'])
    if a[:1] == ['-items']:
        print('item,name,effect,buy,sell,sort,kind,flags,word')
        for i, x in enumerate(S.items): print('%d,"%s",%s' % (i, S.name[i], ','.join(str(x[k]) for k in ('effect', 'buy', 'sell', 'sort', 'kind', 'flags', 'word'))))
        return
    G = S.stages()
    if a[:1] == ['-item']:
        w = ' '.join(a[1:]).lower(); K = S.keepers()
        for i, name in enumerate(S.name):
            if w in name.lower() and name:
                print(line(i))
                for p in K:
                    at = [s for s, g in G if i in goods(g.get(p, {}))]
                    if at: print('       %3d %-12s %s' % (p, S.who[p], ', '.join(at)))
    elif a:
        p = int(a[0]); old = None; print(p, S.who[p])
        for s, g in G:
            new = goods(g.get(p, {})); print('\n%s: %d things' % (s, len(new)))
            for i in new: print((' ' if old is None or i in old else '+') + line(i))
            for i in sorted(set(old or ()) - set(new)): print('-' + line(i))
            old = new
    else:
        for p in S.keepers(): print('%d %s: %s' % (p, S.who[p], ', '.join('%s %d' % (S.name[i], S.items[i]['buy']) for i in goods(G[0][1].get(p, {})))))

if __name__ == '__main__': main()
