"""text_list.py [ROOM or WORDS ...] -- writes data/texts.txt: every line people say and every text of the menus, in the form that mods/<mod>/texts/*.txt has.
With words: only the lines that contain them, on the screen. Needs the disc image (RADIATA_ISO) and radiata-decomp beside this folder (RADIATA_DECOMP). See docs/modding.md, "Texts".
The number of a line and what is shown of it must be the same as in the engine's player_texts.cpp; tests/texts.py checks that."""
import os, re, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__)); DECOMP = os.environ.get('RADIATA_DECOMP') or os.path.join(HERE, '..', '..', 'radiata-decomp'); sys.path.insert(0, os.path.join(DECOMP, 'tools', 'py'))
import texts as T

HIGH = {1: ['be00'], 2: ['a800', 'd000'], 3: ['8800', 'b000', 'd800']}; PLATE = {1: '7600', 2: '6000', 3: '4000'}

# the name of a line: a checksum of its bytes, as the engine makes it
def key(b):
    h = 0xCBF29CE484222325
    for c in b: h = (h ^ c) * 0x100000001B3 & 0xffffffffffffffff
    return '%012x' % (h >> 16)

# without blanks at the ends of the lines
def neat(s): return re.sub(r' +\n', '\n', s).rstrip(' \n')

def page(s):
    """a page as texts.py shows it -> what the player sees of it"""
    m = re.match(r'(?:\{(?!14\.e|15\.[^58])[^}]*\})*(\{14\.e \w{4}\w{4}(\w{4})\w*\})?', s); plate = m[2]; p = m.end()
    if plate:
        while (q := re.match(r'\{(?:14\.d|7\.0)[^}]*\}', s[p:])): p += q.end()
    head, rest = s[:p], s[p:]; high = re.findall(r'\{4\.0 \w{4}(\w{4})\}', head)
    m = re.search(r'\{15\.[04] ?\w*\}', rest); own, tail = (rest[:m.start()], rest[m.start():]) if m else (rest, ''); choice = tail.startswith('{15.4')
    rows = own.split('\n'); more = [re.match(r'\{4\.0 \w{4}(\w{4})\}', r) for r in rows[1:]]
    if plate and len(high) == 1 and all(more) and len(rows) < 4 and (choice or tail == (m[0] if m else '')):
        seen = '\n'.join([rows[0]] + [r[q.end():] for r, q in zip(rows[1:], more)]); high += [q[1] for q in more]
        if not re.search(r'\{(?:4\.|15\.[^6])', seen) and (choice and not own or high == HIGH[len(rows)] and plate == PLATE[len(rows)]): return neat(seen + (tail if choice else ''))
    return neat(rest)

# a line as people may write it, its pages with --- between
def shown(s): return '\n---\n'.join(page(p) for p in re.split(r'(?=\{15\.5[ }])', s) if p) if s.startswith('{15.5') else neat(s)

def lines(D, L, only=None):
    """(where, number, text as texts.py shows it, its bytes, how many speakers)"""
    for n in D.numbers():
        if not (n in (186, 204) or 206 <= n < 1206 or n > 2425) or only is not None and n != only: continue
        for name, d in T.texts(D, n, L):
            try: x = T.Texts(d, L)
            except (ValueError, struct.error): continue
            for i, l in enumerate(x.lines):
                if l and '{end}' not in l[2] and '{0.' not in l[2]: yield n, name, i, l[2], T.make(l[2], L), len(l[1])

# collects every line once and writes or searches them
def main():
    sys.stdout.reconfigure(encoding='utf8'); D = T.disc.Disc(os.environ['RADIATA_ISO']); L = T.Letters(D); words = ' '.join(sys.argv[1:]).lower(); names, seen, out = {}, {}, []
    for n, name, i, s, b, _ in lines(D, L):
        t = shown(s); room = n - 206 if 206 <= n < 1206 else None
        if room is not None and name == '6' and i == 0: names[n] = 'room %x %s' % (room, t.split('\n')[0])
        if not re.sub(r'\{[^}]*\}', '', t).strip(): continue
        k = key(b); w = names.get(n) or ('room %x' % room if room is not None else 'menus' if n == 204 else 'event %d' % (n - 2425) if n > 2425 else 'events')
        if k in seen: seen[k][1].append(w); continue
        seen[k] = [t, [w]]; out.append(k)
    # a line with its name and where it is said
    def entry(k): t, w = seen[k]; u = list(dict.fromkeys(w)); return '[%s] %s%s\n%s\n' % (k, u[0], ' and %d more' % (len(u) - 1) if len(u) > 1 else '', t)
    if words:
        for k in out:
            if words in re.sub(r'\{[^}]*\}', '', seen[k][0]).replace('\n', ' ').lower(): print(entry(k))
        return
    os.makedirs(os.path.join(HERE, '..', 'data'), exist_ok=True); p = os.path.normpath(os.path.join(HERE, '..', 'data', 'texts.txt'))
    with open(p, 'w', encoding='utf8') as f: f.write('# Every text of the game. Copy an entry, with its [number], into mods/<your mod>/texts/<any name>.txt and change the words there.\n\n' + '\n'.join(map(entry, out)))
    print(len(out), 'texts ->', p)
if __name__ == '__main__': main()
