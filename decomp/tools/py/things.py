"""things.py ISO [WORDS] | ISO -csv FILE -- where each of the 1,024 things can be had: from the start, given by a script, in a shop, kicked out of an object, left by a beaten creature, carried by a person who may lose it when beaten, or to be stolen (what somebody has and does not wear); `worn_by` = who wears it at the start. Reads only.
Gifts are the script command `items` for Jack. What stands in the developers' part of a scene (behind the question on flag 1f40) is left out, and so are scenes that nothing starts (docs/scenes.csv).
So is the developers' room 3e2. Finds and drops come from docs/finds.csv and docs/creatures.csv, shops and pockets from shops.py. Read from the disc, not tried in play.
The tool does not see everything: the rooms of figures and creatures that hand something over, things 895 and 920 (given, taken back, given again) and 865 (from a creature that is healed) were added to docs/things.csv by hand. Compare before the table is made anew."""
import collections, csv, os, re, struct, sys
from concurrent.futures import ProcessPoolExecutor
import by_hand, disc, storyscript, shops

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
def table(name): return list(csv.DictReader(open(os.path.join(ROOT, 'docs', name + '.csv'), encoding='utf-8')))

def played(L):
    """the commands without the part for the developers: from the question on flag 1f40 to the word where play goes on"""
    asked = skip = None
    for i, x, _, _ in L:
        if x == 'v9 = flag 1f40': asked = True
        m = re.match(r'if v9 == 0 goto (\d+)', x)
        if asked and m and int(m[1]) > i: skip = int(m[1]); asked = None; continue
        if skip is not None and i < skip: continue
        skip = None; yield i, x

def gifts(data, at, window=True):
    """(thing, how many) that a script puts into Jack's bag, less what it takes out again, or shows in the window "Obtained ..." """
    got = collections.Counter(); shown = {}; jack = False
    for _, x in played(storyscript.Script(data, at).lines):
        m = re.match(r'own /1 (\S+)$', x)
        if m: jack = shops.number(m[1]) & 0xffff == 1
        m = re.match(r'window 24 order 7 ([0-9a-f]+h?)$', x)
        if m and window: v = shops.number(m[1]); shown[v & 0xffff] = v >> 16
        m = re.match(r'(leader|self) items (?:/(\w+) )?([0-9a-f]+h?)(?: |$)', x)
        if not m or m[1] == 'self' and not jack: continue
        how = int(m[2] or '0', 16); v = shops.number(m[3])
        if how & 0xc0 or how & 6 > 2: continue                              # out of a variable, a question, everything
        got[v & 0xffff] += -(v >> 16) if how & 2 else v >> 16
    return [(i, n) for i, n in {**shown, **got}.items() if n > 0]

def owner(n):
    """file number -> whose file it is (docs/disc.md)"""
    for a, b, way in ((1, 304, -1206), (1001, 1176, -511), (2001, 2250, 312), (3001, 3186, 1061), (4001, 4299, 1874)):
        if a <= n + way <= b: return n + way

def left(D):
    """{record: numbers of the things} of the creatures, file 19: a creature leaves a number, and other things can have the same name"""
    d = disc.unpack(D.file(19)); return {i: [struct.unpack_from('<H', d, i * 0x6c + 0x54 + 4 * j)[0] for j in range(5)] for i in range(len(d) // 0x6c)}

def of_files(a):
    path, files, scenes = a; D = disc.Disc(path); out = []; S = shops.Shops(D)
    for n in files:
        try: F = D.file(n)
        except (KeyError, IndexError): continue
        for _, part in disc.parts(F):
            for name, _, d in disc.pieces(part):
                for at in storyscript.scripts(d): out += [(n, name, i, k) for i, k in gifts(d, at, not 206 < n < 1206)]                 # in rooms the window belongs to the finds
    for s in scenes:
        at = S.at[s]; end = min(x for x in S.at if x > at)
        for name, _, d in disc.pieces(S.events[at << 11:end << 11]):
            if name[-2:] == '.0' and int(name[:-2]) in scenes[s]: out += [('scene', '%d.%s' % (s, name[:-2]), i, k) for i, k in gifts(d, 0)]
    return out

def main():
    if len(sys.argv) < 2: sys.exit(__doc__)
    path = sys.argv[1]; out = sys.argv[3] if '-csv' in sys.argv else None; word = ' '.join(sys.argv[2:]).lower() if not out else ''
    S = shops.Shops(disc.Disc(path)); G = collections.defaultdict(lambda: collections.defaultdict(list))
    name_of = lambda k: k < len(S.who) and S.who[k] or 'person %d' % k
    rooms = {int(r['room']): r['name'] for r in table('rooms') if r['room'].isdigit()}
    scenes = collections.defaultdict(list)
    for r in table('scenes'):
        if '[never]' not in r['starts'] and 'developer' not in r.values() and r['scene'].isdigit() and r['script'].isdigit(): scenes[int(r['scene'])].append(int(r['script']))
    files = [187] + [206 + n for n in rooms if n < 994] + list(range(1207, 2426)); n = 6
    jobs = [(path, files[i::n], {s: scenes[s] for s in sorted(scenes)[i::n]}) for i in range(n)]
    with ProcessPoolExecutor(n) as pool: found = sorted({x for L in pool.map(of_files, jobs) for x in L}, key=str)
    for f, name, i, k in found:
        many = ' x%d' % k if k > 1 else ''
        who = 'scene ' + name if f == 'scene' else 'general script ' + name if f == 187 else '%s (room %x)' % (rooms[f - 206], f - 206) if f < 1206 else name_of(owner(f)) if owner(f) < 1000 else '%s %d' % ('creature' if owner(f) < 2000 else 'figure', owner(f))
        if who + many not in G[i]['given']: G[i]['given'].append(who + many)
    stages = S.stages()
    for k in S.keepers():
        before, after = ({i for i in shops.goods(have.get(k, {})) if S.items[i]['buy']} for _, have in stages[:2])
        for i in sorted(before | after):
            when = [] if i in before and i in after else ['until scene 516'] if i in before else ['from scene 516 on', shops.side(k)]
            if k == 214: when.append('only to a friend')
            when = ', '.join(filter(None, when)); G[i]['shops'].append(name_of(k) + (when and ' (%s)' % when))
    for r in table('finds'):
        if r['thing'] and not r['comes_back'].startswith('never'): G[int(r['thing'])]['finds'].append('%s (room %s)%s%s' % (r['name'], r['room'], ', ' + r['share'] if r['share'] else '', '' if r['comes_back'] == 'once' else ', ' + r['comes_back'] if r['comes_back'].startswith(('as long', 'once in')) else ', every day'))
    names = collections.defaultdict(list)
    for i, x in enumerate(S.name): names[x].append(i)
    k = None                                                                                     # what people have at the start of the game: script 2 of scene 800
    for _, x, _, _ in S.script(800, 2).lines:
        if m := re.match(r'own /1 (\S+)$', x): k = shops.number(m[1]) & 0xffff                      # the high half is a part of a file
        elif k and (m := re.match(r'self wear /2 (\S+)$', x)): G[shops.number(m[1]) & 0xffff]['worn_by'].append(name_of(k))
        elif k and (m := re.match(r'self items /20 (\S+) 1$', x)): G[shops.number(m[1]) & 0xffff]['carried_by'].append(name_of(k))
    for k, have in stages[0][1].items():
        for i in have:
            marked = name_of(k) in G[i]['carried_by']
            if S.items[i]['flags'] & 2 and k != 1 and (marked or not have[i][1]): G[i]['stolen_from'].append(name_of(k))
    drops = left(disc.Disc(path))
    for r in table('creatures'):
        for x in filter(None, r['drops'].split(' + ')):
            t = '%s, level %s%s' % (r['name'], r['level'], ', %s%%' % r['drop_chance'] if r['drop_chance'] != '100' else '')
            for i in names.get(x, []):
                if i in drops[int(r['record'])] and t not in G[i]['left_by']: G[i]['left_by'].append(t)
    KIND = ['', 'weapon', 'armour', 'ornament', 'book to read', 'record', 'book', 'used up', 'found', 'story']; rows = []
    for i, x in enumerate(S.name):
        if i and x: rows.append([i, x, KIND[S.items[i]['kind']] if S.items[i]['kind'] < 10 else S.items[i]['kind'], S.items[i]['buy'], *(' / '.join(G[i][c]) for c in ('given', 'shops', 'finds', 'left_by', 'carried_by', 'stolen_from', 'worn_by'))])
    head = 'thing name kind price given shops finds left_by carried_by stolen_from worn_by'.split()
    by_hand.correct('things.csv', head, rows, lambda r: str(r[0]))
    if out:
        with open(out, 'w', encoding='utf-8', newline='') as f: w = csv.writer(f, lineterminator='\n'); w.writerow(head); w.writerows(rows)
        print(len(rows), 'things,', sum(any(r[4:10]) for r in rows), 'that Jack can get')
    else:
        for r in rows:
            if word in r[1].lower(): print(' | '.join('%s: %s' % z if z[0] in head[4:] else str(z[1]) for z in zip(head, r) if z[1]))

if __name__ == '__main__': main()
