"""Writes the whole source once more with names in place of addresses, into the folder named/ (not kept in git).

    python tools/py/named.py            writes named/ (about a minute)
    python tools/py/named.py --check    writes it, compiles all of it and compares it with the game

`f_0028e750(a0, a1)` becomes `Player_Join(player, leader)`, `D_0037f9b4` becomes the name of the variable, and
`a0->m1e` becomes `mover->target_point_1e` where the class of a0 is known (docs/field-names.txt and
objects.txt; the number is the offset; fieldtypes.py finds the classes). The files are
sorted by program and class: named/game/Player/Player_Join.c. Sources with many functions are in named/PROGRAM/shared/.

This is also the tree to start a port from: here a name means one function. In src/ the same address is one function in
the town, another in the fight and a third in the title. src/ stays the place where things are changed.
"""
import collections, hashlib, os, re, sys, time, csv
sys.path.insert(0, os.path.dirname(__file__))
import fieldtypes
from read import DATA, FUNCTIONS, ROOT, SWAPPED

PLACE = {'elf': 'system', 'ovl_1a2380': 'game', 'ovl_381180': 'town', 'ovl_3f5800': 'menu', 'ovl_381180_a': 'title',
         'ovl_381180_b': 'fight', 'ovl_3f5800_b': 'fight'}
SKIP = re.compile(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|/\*.*?\*/|//(?!@)[^\n]*', re.S)
PLAIN = os.path.join(ROOT, 'tools', 'py', 'named-plain.txt')       # sources that do not compile with named fields
RESERVED = set('''asm auto bool break case catch char class const continue default delete do double else enum extern false float for
friend goto if inline int long namespace new operator private protected public register return short signed sizeof static struct
switch template this throw true try typedef typename union unsigned using virtual void volatile while near far pascal
not and or xor bitand bitor compl not_eq and_eq or_eq xor_eq'''.split())

twice = [n for n, c in collections.Counter([v[0] for v in FUNCTIONS.values()] + [v[0] for v in DATA.values()]).items() if c > 1]
def unique(address, name): return name + '_' + address if name in twice else name

def program(path):
    m = re.search(r'_([ab])(?:_\d)?(?:/|\.\w+$)', path) or re.search(r'/f_([12])[0-9a-f]{7}\.', path)
    return {'a': '1', 'b': '2'}.get(m[1], m[1]) if m else '0'

def name_of(table, address, prog):
    """the name of an address as a source of this program means it"""
    if address[0] == '0' and int(address, 16) >= SWAPPED and prog != '0':
        own = prog + address[1:]
        if own in table: return unique(own, table[own][0]) if table[own][0] != '-' else None
        if table is FUNCTIONS: return None
    if address in table and table[address][0] != '-': return unique(address, table[address][0])
    if address[0] == '0' and int(address, 16) >= SWAPPED and address not in table:      # always loaded code calls into the fight or the title: when only one of them has something there
        own = [p + address[1:] for p in '123' if p + address[1:] in table]
        if len(own) == 1 and table[own[0]][0] != '-': return unique(own[0], table[own[0]][0])

def outside(text, change):
    """apply change to everything but comments and strings"""
    out = []; last = 0
    for m in SKIP.finditer(text): out += [change(text[last:m.start()]), m[0]]; last = m.end()
    return ''.join(out) + change(text[last:])

def close(text, i):
    d = 0
    for k in range(i, len(text)):
        if text[k] in '({': d += 1
        elif text[k] in ')}':
            d -= 1
            if not d: return k

def as_name(w):
    """'list of the fighters' -> 'list', 'person index' -> 'personIndex'; and of how many words it is made"""
    w = re.sub(r'^\s*1 = (?:with |also )?', '', w)              # a flag is called by what it means when set
    w = re.split(r'\bor\b|\d|[+=:;/]|\bin\b|\bof\b|\bfor\b|\bto\b|\bfrom\b(?=.)|\bas\b|\bthat\b|\bwho\b|\bwhose\b', w.strip().replace('-', ' ').replace("'", ''))[0].split() or w.split()
    w = [x for x in w if x.lower() not in ('the', 'a', 'an', 'its', 'his', 'their', 'one', 'new')]
    new = ''.join(x if i == 0 else x[:1].upper() + x[1:] for i, x in enumerate(w)); new = new[:1].lower() + new[1:]
    return new + '_' if new in RESERVED else new, len(w)

def parameters(text, seen):
    """a0, a1 -> what the description calls them, when it lists as many as there are, in the order of the source"""
    safe = SKIP.sub(lambda m: re.sub(r'[^\n]', ' ', m[0]), text); edits = []
    for m in re.finditer(r'/\* (\w+) \(([0-9a-f]{8})\): \(([^()]*)\)', text):
        g = re.compile(r'\b(?:f_' + m[2] + '|' + re.escape(m[1]) + r')\s*\(').search(safe, m.end())
        if not g or safe.count('{', m.end(), g.start()) > 1: continue
        e = close(safe, g.end() - 1)
        if e is None or safe[e + 1:e + 12].lstrip()[:1] != '{': continue
        b = safe.index('{', e); z = close(safe, b); have = [x.strip() for x in safe[g.end():e].split(',')]; want = m[3].split(',')
        if z is None or len(have) != len(want): continue
        body = safe[g.end():z]; macros = ' '.join(re.findall(r'(?m)^[ \t]*#[ \t]*define((?:.*\\\n)*.*)', safe)); words = set(re.findall(r'\w+', body)) | seen; taken = set()
        for h, w in zip(have, want):
            old = re.search(r'[\s*&]([a-z]\d{0,2})$', h)
            new, size = as_name(w)
            if not old or re.search(r'\b' + old[1] + r'\b', macros) or size > 3 or not re.fullmatch(r'[a-z]\w*', new) or new in words or new in taken: continue
            taken.add(new)
            for k in re.finditer(r'(?<![\w.])(?<!->)' + old[1] + r'\b', body): edits.append((g.end() + k.start(), g.end() + k.end(), new))
    for i, j, x in sorted(set(edits), reverse=True): text = text[:i] + x + text[j:]
    return text, len(edits)

# what an argument is called in the descriptions -> its section of docs/fields.md (in the fight, a body is the fighter's)
SECTION = {'actors': '4a', 'actor': '4b', 'node': '5a', 'model': '5b', 'player': '6', 'motion player': '6', 'mover': '7b', 'body': '7c', 'fighter': '8a', 'mind': '8c',
           'attack notes': '9', 'fight': '10', 'room': '11', 'camera lead': '12a', 'camera': '12b', 'lamp': '13a', 'light list': '13b', 'renderer': '14a',
           'view': '14b', 'screen': '15', 'windows': '16', 'window': '16b', 'page': '17', 'widget': '18', 'list': '18c', 'menu': '19', 'scripts': '20a',
           'person': '21b', 'pads': '22', 'manager': '24a', 'driver': '24b', 'touch': 'Touch', 'movement': 'Movement', 'values': '8e'}
ONLY = {'list': 'List', 'body': 'Body', 'node': 'Node', 'values': 'Stats', 'player': 'Player', 'manager': 'Sound', 'page': None, 'widget': None}   # these words mean more than one thing
BASE = {'158bd0': '18', '158a10': '18b', '158910': '18c'}      # Widget_Methods, WidgetFull_Methods, MenuList_Methods: described in fields.md
seen_numbers = [0]                                          # bare numbers with a remark
seen_methods = [0, 0]                                       # calls through a class table: named, all
seen_fields = collections.defaultdict(lambda: [0, 0])      # (class or section): offsets with a name, without one

def load_fields():
    names, up, same, by_name, now = {}, {}, {}, collections.defaultdict(list), None
    for l in open(os.path.join(ROOT, 'docs', 'field-names.txt'), encoding='utf-8'):
        if re.match(r'# ([0-9a-f]{6}|\d+[a-z]?|Touch|Movement) ', l): now = names.setdefault(l.split()[1].split('_')[0], [])
        elif re.match(r'# \w+_\w+ ', l): now = []                # an object that docs/objects.txt describes better
        elif l[0] == '+':
            at, name = l.split(); at = [int(x, 16) for x in at[1:].split('-')]
            if name != '-': now.append((at[0], at[-1], name))
    for l in open(os.path.join(ROOT, 'docs', 'class-fields.txt'), encoding='utf-8'):
        h = re.match(r'# ([0-9a-f]+) \| (\w+) \| \S+ \| (.+)', l); s = re.match(r'# same as ([0-9a-f]+)', l)
        if h: table = h[1]; up[table] = re.findall('[0-9a-f]{5,8}', h[3]); by_name[h[2]].append(table)
        elif s: same[table] = s[1]
    owner = collections.defaultdict(set)
    for l in open(os.path.join(ROOT, 'docs', 'classes.txt'), encoding='utf-8'):
        if ' | ' in l:
            for m in re.finditer(r'[0-9a-f]+ >?(\w+)', l.split(' | ')[-1]): owner[m[1]].add('%x' % int(l[:8], 16)) if re.match('[0-9a-f]{8}', l) else 0
    return names, up, same, by_name, owner
AXES = collections.defaultdict(list)                       # used where no list has a name of its own for the place
def load_parts(names):
    """the single numbers of vectors, turns and world matrices: place at +20 -> place_y at +24"""
    where = [('class-fields.txt', r'# ([0-9a-f]{6}) \|', r'\+([0-9a-f]+) \| (vec|quat) \| \w+ \| (.*)'), ('fields.md', r'##+ (\d+[a-z]?|Touch|Movement)\b', r'\| \+([0-9a-f]+)(?:-[0-9a-f]+)? \| (vec|quat|mtx) \| (.*)')]
    for file, head, line in where:
        key = None
        for l in open(os.path.join(ROOT, 'docs', file), encoding='utf-8'):
            h = re.match(head, l); m = re.match(line, l)
            if h: key = h[1]
            if not m or key not in names: continue
            at, kind, text = int(m[1], 16), m[2], m[3]; own = names[key]; name = next((n for a, b, n in own if a == at), None)
            if not name or 'left, top' in text: continue
            if kind == 'mtx': parts = [(at + 12 + 16 * i, '_place_' + 'xyz'[i]) for i in range(3)] if name.endswith('world_matrix') else []
            else: parts = [(at + 4 * i, '_' + ('rgba' if 'colour' in name + text.split('|')[0] else 'xyzw')[i]) for i in range(1, 4) if i < 3 or at % 16 == 0]
            AXES[key] += [(x, name + end) for x, end in parts if '+%x' % x not in text and not any(a <= x + 3 and x <= b for a, b, n in own if a != at)]
NAMES, UP, SAME, BY_NAME, OWNER = load_fields()
for x in SAME: NAMES.setdefault(x, [])                        # laid out the same, but a class with methods of its own
load_parts(NAMES)

def load_unused(names):
    """fields the game only writes: unused_18"""
    key = None
    for l in open(os.path.join(ROOT, 'docs', 'class-fields.txt'), encoding='utf-8'):
        h = re.match(r'# ([0-9a-f]{6}) \|', l); m = re.match(r'\+([0-9a-f]+)(?:-[0-9a-f]+)? \| \S+(?: x \w+)? \| sure \| (.*)', l)
        if h: key = h[1]
        elif m and key and re.search('(nobody|nothing|never) (else )?(reads?|uses?d?|sends)|not used|never used', m[2]) and not any(a <= int(m[1], 16) <= b for a, b, n in names.get(key, ())): AXES[key].append((int(m[1], 16), 'unused'))
load_unused(NAMES)

LIKE = {}
def load_objects():
    """docs/objects.txt: `# Disc disc | what it is` (the first argument, called disc, of the functions Disc_*), `# * out` (an argument
    with that name anywhere else), `# F 18` (more fields of a known class), `# F 17 Shop` (fields only the page Shop has)"""
    same = {}; now = None; path = os.path.join(ROOT, 'docs', 'objects.txt')
    for l in open(path, encoding='utf-8') if os.path.exists(path) else ():
        l = l.rstrip()
        if l[:2] == '# ' and ' | ' in l:
            key, text = l[2:].split(' | ', 1); m = re.match('same: (.+)', text); now = key
            if key[:2] == '= ' and text[:8] == 'fields: ': LIKE[key[2:]] = text[8:].strip(); now = None; continue        # `# = 14fa30 | fields: 14fa20`: laid out like that one, but with methods of its own
            if key[:2] == '= ': UP.setdefault(key[2:], []).append(text[6:].strip()); now = None; continue       # `# = Follow follow | also: 7b`: has the fields of that one too
            if key[:2] == '@ ':                                  # `# @ 0021f4d0 room | same: 11`, `# @ HandTrail trail | none`: one function, one class
                EXCEPT[key[2:]] = m[1].strip() if m else None; now = None
            elif m: same[key] = m[1].strip(); now = None
            elif re.fullmatch(r'F [0-9a-z]+', key): now = key[2:] if key[2:] in NAMES or not re.fullmatch('[0-9a-f]{6}', key[2:]) else key[2:]
        elif l[:1] == '+' and now:
            m = re.match(r'\+([0-9a-f]+)(?:-([0-9a-f]+))? (\w+) \| (.*)', l)
            NAMES.setdefault(now, []).append((int(m[1], 16), int(m[2] or m[1], 16), m[3])); r = re.search(r' -> (.+)$', m[4])
            if r: AIMS.append((now, int(m[1], 16), r[1].strip()))
    return same
AIMS = []; EXCEPT = {}; ALSO = load_objects()

def family(key, low=0):
    """the lists of names of a class and of all it is built on"""
    return list(dict.fromkeys((y, low) for x in [key] + UP.get(key, []) + [z for k in UP.get(key, []) if k not in SAME for z in UP.get(k, [])] for y in (x, SAME.get(x), BASE.get(x)) if y in NAMES))

def known(key):
    """the lists of names for a class, a section or an object of docs/objects.txt"""
    for _ in range(4): key = ALSO.get(key, key)
    return family(key) or list(BARE.get(key, ()))
BARE = {}

def load_pointers():
    """docs/pointers.txt: class | +offset of a pointer, or &offset of an object that lies inside | what is there; X+c = the pointer goes to +c of an X"""
    path = os.path.join(ROOT, 'docs', 'pointers.txt'); out = {}; base = {}; tables = {}
    for l in open(os.path.join(ROOT, 'docs', 'classes.txt'), encoding='utf-8'):
        q = l.split(' | ')
        if re.fullmatch('[0-9a-f]{8}', q[0]): tables[q[1]] = q[0][-6:]; base[q[0][-6:]] = q[2]
    for x in base:                                           # classes nobody has described: they have at least the fields of their bases
        if x in UP or x in SAME or x in ALSO: continue
        l = []; y = tables.get(base[x])
        while y and y not in l: l.append(y); y = tables.get(base[y])
        NAMES.setdefault(x, []); BARE[x] = [(x, 0)] + [(z, 0) for y in l for z in (y, SAME.get(y), BASE.get(y)) if z in NAMES]
    for l in open(path, encoding='utf-8') if os.path.exists(path) else ():
        m = re.match(r'([^#|][^|]*?) \| ([-+&vn]|)([0-9a-f]*) \| ([^|]+)', l)
        if not m: continue
        aim = re.fullmatch(r'(.+?)(?:\+([0-9a-f]+))?', m[4].strip()); own = known(m[1]) or (m[1][:1] in '@&' or m[2] == 'n') and [(m[1], 0)]; L = known(aim[1])
        if not L or not own: print('docs/pointers.txt: unknown name in', l.strip()); continue
        if aim[2]:                                           # an object of its own that begins there: the same fields, counted from that place
            new = L[0][0] + '+' + aim[2]; off = int(aim[2], 16)
            NAMES[new] = [(max(a - off, 0), z - off, name) for k, _ in L for a, z, name in NAMES[k] if z >= off]; L = [(new, 0)]
        if m[1][0] in '@&': out['@', m[1].lstrip('@').replace('D_', ''), 0] = tuple(L)              # @D_0037fe78 a global pointer, &D_0037fe78 the object itself
        elif m[2] == 'n': out['n', m[1], int(m[3], 16)] = tuple(L)                                  # what the function with this address gives back when its last argument is this number
        elif m[2] == 'v': out['v', own[0][0], int(m[3])] = tuple(L)                                 # what a method gives back
        else: out[m[2] == '&' and '&' or '', own[0][0], int(m[3], 16)] = tuple(L)
    return out

def words_of_classes():
    """what the methods in the tables call their object: {class name: words}, and {word: table} for words only one class uses"""
    said = collections.defaultdict(set); where = collections.defaultdict(collections.Counter)
    for name, _, text in {v[0]: v for v in FUNCTIONS.values()}.values():
        m = re.match(r'\(([^(),]+)', text)
        if not m: continue
        for table in OWNER.get(name, ()):
            if table in UP: said[name.split('_')[0]].add(m[1].strip()); where[m[1].strip()][table] += 1
    for stem in BY_NAME: said[stem].add(re.findall('[A-Z][a-z0-9]*', stem)[-1].lower() if re.search('[A-Z]', stem) else stem)
    alone = {w: BY_NAME[c][0] for w, c in {'film': 'Movie', 'layer': 'Layer', 'drawing': 'Draw', 'game': 'Game', 'lens blur': 'Dof'}.items() if BY_NAME.get(c)}
    title = {x: re.findall('[A-Z][a-z0-9]*', stem)[-1].lower() for stem, tables in BY_NAME.items() if re.search('[A-Z]', stem) for x in tables}
    for word, tables in where.items():
        base = min(tables, key=lambda x: len(UP[x]))
        if word in alone or word in SECTION or word == '-' or sum(tables.values()) < 2: continue
        if all(x == base or base in UP[x] for x in tables) and any(title.get(x) == word.split()[-1] for x in tables): alone[word] = base
    return said, alone
SAID, ALONE = words_of_classes()
ALONE.pop('animation', None)                     # elsewhere mostly the number of one
OTHER = {'-', 'out', 'number', 'from', 'to', 'place', 'where', 'person', 'actor', 'fighter', 'room', 'scene', 'answer', 'port', 'screen', 'player', 'item', 'who', 'target'}      # never the object of the class itself

POINTS = {(key, at): tuple(known(aim)) for key, at, aim in AIMS if known(aim)}      # (class, offset): what docs/objects.txt says it points to
POINTERS = load_pointers(); POINTS.update({k[1:]: v for k, v in POINTERS.items() if not k[0]})
INSIDE = {k[1:] if k[0] == '&' else k: v for k, v in POINTERS.items() if k[0] in ('&', 'v', 'n')}

def class_of(name, word, first, address):
    """the lists of names that hold for an argument called `word` of the function `name`, the nearest one first, each with
    the offset from which it holds: a page has its own fields only from +29c on, and FriendNote_* may take the page or its widget"""
    out = []; stem = name.split('_')[0]; low = 0
    for x in (address + ' ' + word, stem + ' ' + word):
        if x in EXCEPT: return known(EXCEPT[x]) if EXCEPT[x] else []
    if not first and word in ('other', 'source') and re.search(r'_(Copy|Clone)', name):      # copies from another one of its kind
        q = re.match(r'\(([^(),]+)', FUNCTIONS[address][2]) if address in FUNCTIONS else None
        return class_of(name, q[1].strip(), True, address) if q else []
    if first:
        tables = sorted(t for t in OWNER[name] if t in UP) or (BY_NAME.get(stem, []) if word in SAID[stem] or word not in ALONE and word not in OTHER else [])
        if not tables and word == 'page': tables = BY_NAME.get(stem + 'Page', []); low = 0x29c
        if len(tables) == 1 or OWNER[name]:
            for t in tables: out += [x for x in family(t, low) if x not in out]
    key = '8d' if word == 'body' and (stem == 'Fighter' or address[0] == '2') else '12a' if stem == 'Camera' and 0x278960 <= int(address, 16) <= 0x27ada0 else SECTION.get(word)
    if word in ONLY and key not in ('8d', '7c') and stem != ONLY[word] and not (ONLY[word] is None and first): key = None
    if key in NAMES:
        if key == '17' and low == 0x29c: out = [x for x in out if x[0] != '17']
        own = 'F %s %s' % (key, stem); own = ALSO.get(own, own)
        if key in ('17', '18') and own in NAMES: out.insert(0, (own, 0x298 if key == '17' else 0))
        if (key, 0) not in out: out.append((key, 0x298 if key == '17' else 0))
    if not out and first and stem + ' ' + word in NAMES and ALONE.get(word) not in BY_NAME.get(stem, ()): out = known(stem + ' ' + word)      # described in docs/objects.txt: goes before what the word alone would mean
    if not out and word in ALONE and (word != 'order' or address[0] == '2'): out = family(ALONE[word])
    if not out: out = known(stem + ' ' + word if first else '* ' + word)
    if not out and first:
        tables = [t for t in OWNER[name] if t in BARE] or (BY_NAME.get(stem, []) if word in SAID[stem] else [])
        if len(tables) == 1: out = list(BARE.get(tables[0], ()))
    return out

def field_name(lists, at):
    for key, low in lists:
        fit = [(b - a, name) for a, b, name in NAMES[key] if a <= at <= b and at >= low]
        if fit: return min(fit, key=lambda x: x[0])[1]           # the entry for this very place goes before one for a whole range
    name = next((name for key, low in lists for x, name in AXES.get(key, ()) if x == at and at >= low), None)
    if name or not lists: return name
    if lists[0][0] in LIKE:
        name = next((name for key, low in family(LIKE[lists[0][0]]) for a, b, name in NAMES[key] if a <= at <= b), None)
        if name: return name
    whole = whole_object[0]                                  # a constructor or a destructor: it has the whole object, whatever table its structure is called after
    if whole and lists[0][0] in TWIN:
        name = next((name for x in TWIN[lists[0][0]] for key, low in family(x) for a, b, name in NAMES[key] if a <= at <= b), None)
        if name: return name
    said = {}                                               # what the classes built on this one say, when they all agree
    for k in KIDS.get(lists[0][0], ()):
        n = next((name for a, b, name in NAMES.get(k, ()) if a <= at <= b), None)
        if n: said.setdefault(n, []).append(k)
    size = SIZE.get(lists[0][0])
    return next(iter(said)) if len(said) == 1 and (whole or (at < size if size else len(*said.values()) > 1)) else None

whole_object = [False]; TABLE_NAME = {}
def load_kin():
    """KIDS: class -> the classes built on it; TWIN: second, third table of a class -> its first; SIZE: size of an object"""
    TABLE_NAME.clear(); rows = {}; by = collections.defaultdict(list); kids = collections.defaultdict(list); twin = {}; size = {}
    for l in open(os.path.join(ROOT, 'docs', 'classes.txt'), encoding='utf-8'):
        q = [x.strip() for x in l.split(' | ')]
        if len(q) > 3 and re.fullmatch('[0-9a-f]{8}', q[0]): t = '%x' % int(q[0], 16); rows[t] = q; by[q[1]].append(t); TABLE_NAME[t.zfill(6)] = q[1]
    section = {t: k for k, t in WITH_TABLE.items()}
    for t, q in rows.items():
        s, at = q[3].split(', ')
        if s != '-': size[t] = int(s, 16)
        fieldtypes.PLACE[t] = int(at[1:], 16) if at[0] == '+' else None
        up = q[2]; seen = set()
        while up in by and up not in seen:
            seen.add(up)
            for b in by[up]: kids[b] += [t] + ([section[t]] if t in section else [])
            up = rows[by[up][0]][2]
        m = re.fullmatch(r'(\w+_(?:Base)?Methods)\d[a-z]?', q[1])
        if m and at != '+0': twin[t] = [x for y in by.get(m[1], ()) for x in (y, section.get(y)) if x in NAMES]
    for k, t in WITH_TABLE.items():
        for a in (kids, twin, size):
            if t in a: a.setdefault(k, a[t])
    return kids, twin, size

blank = lambda s: SKIP.sub(lambda m: m[0] if m[0].startswith('//@') else re.sub(r'[^\n]', ' ', m[0]), s)
facts = fieldtypes.Facts()
TABLES = {k: tuple(family(k)) for k in UP}; fieldtypes.WEAK |= {k for k in BARE if not TABLES.get(k)}; TABLES.update({k: tuple(l) for k, l in BARE.items() if not TABLES.get(k)})      # by the table in the name of a structure: K..._0014e720
TABLES = {k: v for k, v in TABLES.items() if v}

TOLD = {(k.split()[0], k.split()[2]): tuple(known(v)) if v else () for k, v in EXCEPT.items() if re.fullmatch(r'[0-9a-f]{8} struct \w+', k)}; TOLD.update({(k[:8], k[9:]): tuple(known(v)) if v else () for k, v in EXCEPT.items() if re.fullmatch(r'[0-9a-f]{8} var \w+', k)})      # what a structure of one function stands for

def work(text, prog):
    src = fieldtypes.Source(blank(text), FUNCTIONS, close); src.raw = text
    return fieldtypes.Work(src, facts, class_of, FUNCTIONS, prog, TABLES, INSIDE, TOLD)

def learn(sources, rounds=3):
    """goes over all sources until no new facts turn up: what the fields, the great objects and the results of functions point to"""
    known = [(fieldtypes.Source(blank(text), FUNCTIONS, close), prog) for prog, text in sources if re.search(r'->|FIELD', text)]
    for _ in range(rounds):
        found = fieldtypes.Facts()
        for src, prog in known:
            for table, key, L in fieldtypes.Work(src, facts, class_of, FUNCTIONS, prog, TABLES, INSIDE, TOLD).new: getattr(found, table)[key][L] += 1
        for k, target in POINTERS.items():
            if k[0] == '@': found.globals[k[1]] = collections.Counter({target: 1})
        for a, target in GIVES.items(): found.results[a] = collections.Counter({target: 1})
        for (key, at), target in POINTS.items(): found.points[key, at] = collections.Counter({target: 1})        # said in docs/objects.txt
        size = sum(map(len, (facts.points, facts.globals, facts.results)))
        facts.points, facts.globals, facts.results = found.points, found.globals, found.results
        if sum(map(len, (facts.points, facts.globals, facts.results))) == size: break

def load_results():
    """docs/result-names.txt: address | word for what the function gives back | the object it points to"""
    path = os.path.join(ROOT, 'docs', 'result-names.txt'); words = {}
    for l in open(path, encoding='utf-8') if os.path.exists(path) else ():
        m = re.match(r'([0-9a-f]{8}) \| (\S+) \| (.+)', l)
        if m and m[2] != '-': words[m[1]] = m[2]
        if m and m[3].strip() != '-' and known(m[3].strip()): GIVES[m[1]] = tuple(known(m[3].strip()))
    for a, v in FUNCTIONS.items():                            # a constructor gives back the object
        if v[0].endswith('_Construct') and words.get(a) is None:
            stem = v[0].split('_')[0]; words[a] = stem[:1].lower() + stem[1:]
            if BY_NAME.get(stem): GIVES[a] = tuple(family(BY_NAME[stem][0]))
    return words
GIVES = {}; RESULT = load_results()

def load_methods():
    """the class tables: {table: (name of the class, base table, place in the object, {number: method})}, and the short names of docs/methods.txt"""
    tables, by_name, short = {}, {}, {}
    for l in open(os.path.join(ROOT, 'docs', 'classes.txt'), encoding='utf-8'):
        q = l.rstrip().split(' | ')
        if len(q) == 4 and q[3].endswith(' |'): q[3] = q[3][:-2]; q.append('')
        if len(q) < 5 or not re.fullmatch('[0-9a-f]{8}', q[0]): continue
        at = re.search(r'\+([0-9a-f]+)$', q[3]); own = {int(m[1]): m[2] for m in re.finditer(r'(\d+) >?(\w+)', q[4]) if not re.fullmatch('0+', m[2])}
        tables[q[0][-6:]] = (re.sub(r'_(?:Base)?Methods\w*$', '', q[1]), q[2], int(at[1], 16) if at else None, own); by_name[q[1]] = q[0][-6:]
    for l in open(os.path.join(ROOT, 'docs', 'methods.txt'), encoding='utf-8'):
        q = l.split(' | ')
        if len(q) > 3 and q[1].isdigit() and q[2] != '-': short[q[0][-6:], int(q[1])] = q[2]
    parts = collections.defaultdict(list)
    for x, v in tables.items(): parts[v[0]].append(x)
    return tables, by_name, short, parts
CLASS, TABLE_OF, SHORT, PARTS = load_methods()
WITH_TABLE = {'8e': '15fd28', '8d': '15f680', '8c': '15e960', '16b': '158310', '19': '158b30', '17': '158430', '5a': '14f970', '5b': '152cb0', '16': '155fe0', '12a': '1554d0', '15': '14e3f0', '13b': '150c30', '12b': '14e9a0', '10': '160560', '11': '1554c0',
              '6': '156200', '14a': '151030', '14b': '14eaa8', 'Touch': '15ed70', 'Movement': '15f1d0', **{s: x for x, s in BASE.items()}}        # sections of fields.md whose object has a class table

for x in CLASS:
    l = [x]
    while CLASS[l[-1]][1] in TABLE_OF and TABLE_OF[CLASS[l[-1]][1]] not in l: l.append(TABLE_OF[CLASS[l[-1]][1]])
    fieldtypes.ABOVE[x] = l[1:]
KIDS, TWIN, SIZE = load_kin()
for x, t in WITH_TABLE.items():
    if x in NAMES and (t not in TABLES or t in BARE): TABLES[t] = tuple(family(x)); fieldtypes.WEAK.add(t)
for x in WITH_TABLE: fieldtypes.ABOVE[x] = [WITH_TABLE[x]] + fieldtypes.ABOVE[WITH_TABLE[x]]

def common_words():
    """{(table, number): what most classes built on this one call the method}: number 5 of the widgets is Write in nearly all, though the empty one of the base is not called so"""
    said = collections.defaultdict(collections.Counter)
    for x in CLASS:
        for n, f in CLASS[x][3].items():
            y = x
            for _ in range(12):
                said[y, n][f.split('_', 1)[-1]] += 1
                if CLASS[y][1] not in TABLE_OF: break
                y = TABLE_OF[CLASS[y][1]]
    return {k: c.most_common(1)[0][0] for k, c in said.items() if sum(c.values()) > 2 and 2 * c.most_common(1)[0][1] > sum(c.values())}
COMMON = common_words()

def table_place(src, a, b, name=None):
    """where the pointer to the class table lies in the object: VObjVAt<4> as a cast or as the base of the type, VCLASSAT(name, 4, ...); None = not said"""
    known_ = r'VObjV?At<\s*(0x[0-9a-f]+|\d+)'; c = re.match(r'\(*\s*(?:struct\s+)?' + known_, src.s[a:b])
    if c: return int(c[1], 0)
    if not name:
        t = src.type(a, b)
        if not t: return None
        name = t[0]
    for _ in range(6):
        name = src.alias.get(name, name); c = re.match(known_, name)
        if c: return int(c[1], 0)
        c = re.search(r'\bVCLASSAT\(\s*' + re.escape(name) + r'\s*,\s*(0x[0-9a-f]+|\d+)', src.s)
        if c: return int(c[1], 0)
        st = src.struct(name)
        if not st or not st.base: return 0 if name in ('VObjV', 'VObj') or re.search(r'\bVCLASS\(\s*' + re.escape(name) + r'\s*,', src.s) else None
        name = st.base

def receiver(w, a, b):
    """(class, place of the class table in the object) for what stands before ->v5(...)"""
    s = w.src.s; h = re.match(r'\(*(\w+)\(', s[a:b])
    if h and h[1][:2] != 'f_' and close(s, a + h.end() - 1) in (b - 1, b - 2):      # VO(x), Me(x): helpers that are nothing but a cast of x, some with + 0xd0
        x, y = a + h.end(), close(s, a + h.end() - 1); cast = r'\(\s*(\w+)(?:<\s*(\w+)\s*>)?\s*\*\)\s*'
        d = re.search(r'#define[ \t]+' + h[1] + r'\((\w+)\)[ \t]+\(' + cast + r'\(\1\)\)', s) or re.search(r'\binline\s[^;{}]*\b' + h[1] + r'\([^(),]*?(\w+)\)\s*\{\s*return\s+' + cast + r'\(?(?:\(\s*char\s*\*\)\s*)?(?:&\s*\1->m([0-9a-f]+)|\1(?:\s*\+\s*(\w+))?)\)?\s*;', s)
        if d:
            q = d.groups() + (None, None); at = int(q[2], 0) if q[2] else table_place(w.src, 0, 0, d[2]); L = w.of(x, y); off = int(q[3], 16) if q[3] else int(q[4], 0) if q[4] else 0
            if not L or not off: return L, at
            for key, _ in L:
                if (key, off) in w.inside: return w.inside[key, off], at
            return L, off + (at or 0)
    at = table_place(w.src, a, b); L = w.of(a, b)
    if L: return L, at
    i = w.part(a, b)                                         # x + 0xd0: a further class table of x itself
    return (i[0], i[1] + (at or 0)) if i else (None, at)

def next_table(x, number):
    """a method number beyond the end of a table goes on in the next table of the same class: 41 of the first one of a widget with calls is 30 of the second"""
    for y in sorted(PARTS[CLASS[x][0]], key=lambda y: -int(y, 16)):
        gap = (int(y, 16) - int(x, 16)) // 4
        if 0 < gap <= number and CLASS[y][2] is not None and CLASS[x][2] is not None and CLASS[y][2] > CLASS[x][2]: return y, number - gap
    return x, number

def method_name(L, at, number):
    """what method `number` of the table at offset `at` is called for an object of these classes"""
    for key, _ in L:
        if '+' in key: key, off = key.split('+'); at = (at or 0) + int(off, 16)
        x = WITH_TABLE.get(key, key); stem = key.split()[-1] if key[:2] == 'F ' else key.split()[0]
        for x in [x] + [y for y in PARTS.get(CLASS[x][0], ()) if y != x] if x in CLASS else PARTS.get(stem, ()):
            if at is not None and CLASS[x][2] != at and (at or len(PARTS.get(CLASS[x][0], '12')) > 1 or CLASS[x][2] == 4): continue
            here = number; x, number = next_table(x, number); first = x
            own = CLASS[x][3].get(number); word = COMMON.get((x, number))
            for _ in range(12):                           # up through the classes it is built on: the general word comes from the class that brings the method in
                if (x, number) in SHORT: return SHORT[x, number]
                if number in CLASS[x][3]: own = own or CLASS[x][3][number]; word = COMMON.get((x, number))
                if CLASS[x][1] not in TABLE_OF: break
                x = TABLE_OF[CLASS[x][1]]
            if own or word: return own if own in CLASS[first][3].values() and (first, number) not in COMMON else word or own
            number = here
OWN_NUMS = set()
def load_numbers():
    """docs/numbers.txt: what bare numbers mean. num | FUNCTION | word of the argument (or its place) | number or before/number | meaning;
    part | CLASS | number or from-to | name of the part; text | FUNCTION in which it stands | line | the words"""
    path = os.path.join(ROOT, 'docs', 'numbers.txt'); nums, parts, texts = {}, {}, {}
    for l in open(path, encoding='utf-8') if os.path.exists(path) else ():
        q = [x.strip() for x in l.rstrip('\n').split(' | ')]
        if q[0] == 'num' and len(q) == 5: nums[q[1], q[2], q[3].lower()] = q[4]
        elif q[0] == 'text' and len(q) == 4: texts[q[1], int(q[2], 16)] = q[3]
        elif q[0] == 'part' and len(q) == 4:
            own = known(q[1]); lo, _, hi = q[2].partition('-')
            if not own: print('docs/numbers.txt: unknown class', q[1]); continue
            for n in range(int(lo, 16), int(hi or lo, 16) + 1): parts.setdefault((own[0][0], n), q[3])
    OWN_NUMS.update(nums)
    path = os.path.join(ROOT, 'docs', 'flags.csv')
    for q in csv.DictReader(open(path, encoding='utf-8')) if os.path.exists(path) else ():
        text = re.split(r'[;:(]|, (?=and|set|asked|so|which)', q['meaning'])[0].strip().replace('*/', '')
        if q['sure'] == 'sure' and 0 < len(text) < 70:
            for name in ('GetFlag', 'SetFlag'): nums.setdefault((name, 'n', q['flag'].lower()), text)
    for word, file in (('person', 'people.csv'), ('room', 'rooms.csv')):
        path = os.path.join(ROOT, 'docs', file)
        for q in csv.reader(open(path, encoding='utf-8')) if os.path.exists(path) else ():
            if q[0] != word and q[0] != '0' and len(q) > 1 and q[1]: nums.setdefault(('*', word, q[0].lower()), q[1].strip())
    return nums, parts, texts
class Noted(dict):
    """a dictionary that remembers what was taken from it, to find lines of numbers.txt that no place uses"""
    def __init__(self, d): dict.__init__(self, d); self.used = set()
    def __getitem__(self, k): self.used.add(k); return dict.__getitem__(self, k)
NUMS, PARTS_OF, TEXTS = map(Noted, load_numbers())
LITERAL = re.compile(r'-?(?:0x[0-9a-f]+|\d+)$')
value = lambda s: LITERAL.match(s.strip()) and ('%x' % int(s.strip(), 0))

def part_name(w, x, y, number):
    """the name of part `number` of the widget between x and y"""
    for key, _ in fieldtypes.above(w.of(x, y) or ()):
        if (key, number) in PARTS_OF: return PARTS_OF[key, number]

def said(text, word):
    """a bare yes or no needs the question"""
    return '%s: %s' % (word, text) if text in ('yes', 'no') and word not in ('', '-') else text

def numbers(w):
    """remarks behind bare numbers: {place: text}"""
    s = w.src.s; out = {}; macros = [m.span() for m in re.finditer(r'(?m)^[ \t]*#[ \t]*define(?:.*\\\n)*.*', s)]
    def remark(at, text):
        if text and not any(x <= at < y for x, y in macros): out[at, at] = ' /* %s */' % text
    def look(name, words, A, first):
        last = ''
        for i, (x, y) in enumerate(A):
            v = value(s[first + x:first + y])
            if v is not None and any((f, z, k) in NUMS for f in (name, '*') for z in {words[i] if words and i < len(words) else '', str(i)} for k in (v, last + '/' + v)):
                remark(first + x + len(s[first + x:first + y].rstrip()),
                       said(next(NUMS[f, z, k] for f in (name, '*') for z in (words[i] if words and i < len(words) else '', str(i)) for k in (last + '/' + v, v) if (f, z, k) in NUMS), words[i] if words and i < len(words) else ''))
            last = v or ''
    for m in re.finditer(r'\bf_([0-9a-f]{8})\s*\(', s):
        e = close(s, m.end() - 1); a = w.address(m[1])
        if not e or not a or re.match(r'\s*(?:const\s*)?\{', s[e + 1:e + 20]): continue
        A = fieldtypes.split(s[m.end():e]); name = FUNCTIONS[a][0]
        look(name, w.words(a, len(A)), A, m.end())
        if name in ('Widget_Part', 'Widget_PartSprite') and len(A) == 2:
            v = value(s[m.end() + A[1][0]:e])
            if v is not None: remark(e - (len(s[m.end():e]) - len(s[m.end():e].rstrip())), part_name(w, m.end() + A[0][0], m.end() + A[0][1], int(v, 16)))
    for m in re.finditer(r'->\s*v(\d+)\s*\(', s):
        a = w.src.start(m.start()); e = close(s, m.end() - 1)
        if a is None or not e: continue
        L, at = receiver(w, a, m.start()); name = method_name(L, at, int(m[1])) if L else None
        if not name: continue
        A = fieldtypes.split(s[m.end():e]); look(name, None, A, m.end())
        i = {'File11': 1, 'Line21': 1, 'Line': 2}.get(name); host = next((FUNCTIONS[h[2]][0] for h in w.src.bodies if h[0] <= a < h[1] and h[2] in FUNCTIONS), None)
        if i and len(A) > i:
            x, y = A[i]; v = value(s[m.end() + x:m.end() + y])
            if v is not None and (host, int(v, 16)) in TEXTS: remark(m.end() + x + len(s[m.end() + x:m.end() + y].rstrip()), '"%s"' % TEXTS[host, int(v, 16)].strip('"'))
    return out

KIND = {k: as_name(w)[0] for w, k in SECTION.items()}; KIND.update({x: stem[:1].lower() + stem[1:] for stem, tables in BY_NAME.items() for x in tables})

def class_word(key):
    """'NodeEntry entry' -> NodeEntry, '156e50' -> TalkPortrait, '4b' -> Actor"""
    if key[:2] == 'F ': key = key.split(' ')[-1]
    elif ' ' in key: key = as_name(key.split(' ', 1)[1])[0] if key[0] == '*' else key.split(' ')[0]
    else: key = KIND.get(key) or re.sub(r'_(Base)?Methods\w*$', '', TABLE_NAME.get(key, ''))
    return key[:1].upper() + key[1:]

def structures(w):
    """struct E -> struct NodeEntry, where the class is known: the word is changed everywhere in the file.
    A name with the address of a class table stays: the comparison reads from it which table the compiler means"""
    src = w.src; s = src.s; edits = {}; every = set(re.findall(r'\w+', s)); notes = ' '.join(re.findall(r'//@[^\n]*|#[ \t]*define[^\n]*##[^\n]*', s))
    every |= {q[1] for x in src.bodies for q in LOCALS.get(x[2], ()) if len(q) == 2}                        # given by hand
    for name in src.structs:
        if not (re.fullmatch(r'[A-Z]\w?|[A-Z][A-Za-z0-9]{0,3}_[0-9a-f]{8}(_\w+)?|[A-Z][a-z]?\d', name)) or name in src.twice or name[-6:] in TABLE_NAME or '%d%s' % (len(name), name) in notes or re.search(r'##\s*' + name + r'\b|\b' + name + r'\s*##', notes): continue
        L = w.of_type(name); word = class_word(L[0][0]) if L else ''
        if not re.fullmatch(r'[A-Z][A-Za-z0-9]{2,}', word) or L[0][1]: continue
        if word in ('Quaternion', 'Plane', 'Matrix') and not re.search(r'\[\s*(?:16|12|0x10|0xc|4\s*\]\s*\[\s*4|3)\s*\]|(?:__int128|[A-Z]\w*)\s+\w+\s*\[\s*4\s*\]|[A-Z]\w* \w, \w, \w, \w;|(?:.*?__int128){3}|(?:.*?float[^;]*;){4}', s[src.structs[name].start:src.structs[name].end], re.S): word = 'Vector'      # four numbers: a place as well as a turn
        new = word; n = 1
        while new in every: n += 1; new = '%s%d' % (word, n)
        every.add(new)
        calls = methods_called(s, name)
        for m in re.finditer(r'\b' + name + r'\b', s):
            if m.span() not in calls: edits[m.span()] = new
    return edits

HELPERS = {}
def load_helpers():
    """docs/helpers.txt: the small functions at the head of the files, each kind once: number | Name(first, second) answer | its text"""
    path = os.path.join(ROOT, 'docs', 'helpers.txt')
    for l in open(path, encoding='utf-8') if os.path.exists(path) else ():
        q = l.split(' | ')
        if len(q) > 1 and re.fullmatch('[0-9a-f]{10}', q[0]): HELPERS[q[0]] = q[1].split()

def load_locals():
    """docs/locals.txt: `001dcd40 | v=point t2=distance k@2=lampIndex Cnt=CountEffects`, `00245870 | same: 002451f0`"""
    path = os.path.join(ROOT, 'docs', 'locals.txt'); out = {}
    for l in open(path, encoding='utf-8') if os.path.exists(path) else ():
        q = [x.strip() for x in l.split(' | ')]
        if len(q) > 1 and q[1][:6] == 'same: ': TWINS.add(q[0])
        if len(q) > 1 and re.fullmatch('[0-9a-f]{8}', q[0]): out.setdefault(q[0], []).extend([x for x in out.get(q[1][6:], ()) if not re.search('_[0-9a-f]{8}', x[0])] if q[1][:6] == 'same: ' else [x.split('=') for x in q[1].split()])
    return out
load_helpers(); TWINS = set(); LOCALS = load_locals(); COMPLAINTS = []

def methods_called(s, name):
    """struct S and void S(float a): the places where S is a method, not the type"""
    return {m.span(1) for m in re.finditer(r'\b(?!new\b|return\b|else\b|explicit\b|inline\b|virtual\b|case\b)[A-Za-z_]\w*[\s*&]+(' + name + r')(?=\s*\([^;{}()]*\)\s*(?:const\s*)?[{;])', s)} | {m.span(1) for m in re.finditer(r'(?:->|\.)\s*(' + name + r')(?=\s*\()', s)}

def by_hand(w):
    """the names of docs/locals.txt: places to change, and the variables that are settled"""
    src = w.src; s = src.s; edits = {}; settled = set(); every = set(re.findall(r'\w+', s)); used = collections.defaultdict(set)
    token = lambda x: re.compile(r'(?<![\w.])(?<!->)' + x + r'\b'); heads = [x for x in src.bodies if x[2] in LOCALS]
    macros = [m for m in re.finditer(r'(?m)^[ \t]*#[ \t]*define[ \t]+\w+(?:\(([^()]*)\))?((?:.*\\\n)*.*)', s)] if len({x[2] for x in src.bodies if x[2]}) == 1 else []
    for b, z, address, params in heads:
        start = max(s.rfind(c, 0, s.rfind('(', 0, b)) for c in ';}\n') + 1; mine = [v for v in src.vars if b <= v[0] and v[1] <= z]; told = {}
        for q in LOCALS[address]:
            if q[0][:1] == '/': continue                          # for the remarks: see remarks()
            g = re.fullmatch(r'(\w+):([0-9a-f]+)', q[0]) if len(q) == 2 and re.fullmatch(r'[a-z]\w*', q[1]) else None
            if g:                                                 # x:24=wait_time: FIELD(int, x, 0x24) gets the remark wait_time
                done = 0
                for m in re.compile(r'\b(?:BITF0?|FIELD)\(').finditer(s, b, z):
                    e = close(s, m.end() - 1); l = fieldtypes.split(s[m.end():e]) if e else []
                    if len(l) < 3: continue
                    x = re.sub(r'^\(\s*(\w+)\s*\)$', r'\1', re.sub(r'^(?:\(\s*(?:\w+\s+)*\w+\s*\**\s*\)\s*)+(?=[\w(])', '', s[m.end() + l[1][0]:m.end() + l[1][1]].strip())); o = s[m.end() + l[2][0]:m.end() + l[2][1]].strip()
                    if re.sub(r'^&\s*', '', x) == g[1] and re.fullmatch(r'0x[0-9a-f]+|\d+', o) and int(o, 0) == int(g[2], 16): done += 1; k = m.end() + l[2][1]; edits[k, k] = ' /* %s */' % q[1]
                if not done: COMPLAINTS.append((address, q[0], 'not found'))
                continue
            g = re.fullmatch(r'(\w+)\(\)\.(\w+)', q[0]) if len(q) == 2 and re.fullmatch(r'[a-z]\w*', q[1]) else None
            if g:                                                 # Cnt().a=first: a variable of the helper Cnt
                spans = [(m.start(), x[0], x[1]) for m in re.finditer(r'(?<![\w.])(?<!->)' + g[1] + r'\s*\((?=[^;{}]*\)\s*(?:const\s*)?(?::[^;{}]*)?\{)', s) for x in src.bodies if x[0] == s.find('{', m.end())]
                done = 0
                for at, x, y in spans:
                    l = [v for v in src.vars if v[2] == g[2] and x <= v[0] and v[1] <= y]
                    if not l: continue
                    if q[1] in re.findall(r'\w+', s[at:y]) or q[1] in RESERVED or re.search(r'\basm\b[^;{]*\{[^}]*(?<![\w.])' + g[2] + r'\b', s[x:y]): COMPLAINTS.append((address, q[0], q[1] + ' is there already, or used in assembly')); break
                    done += 1; settled |= set(l)
                    for m in token(g[2]).finditer(s, at, y):
                        if m.start() < x or src.variable(g[2], m.start()) in l: edits[m.span()] = q[1]
                    for v in l: used[v[:2]].add(q[1])
                if not done: COMPLAINTS.append((address, q[0], 'not found'))
                continue
            if len(q) == 2 and re.fullmatch(r'\*\w+', q[0]) and re.fullmatch(r'[A-Za-z]\w*', q[1]):      # everywhere in the file: declared by a macro, or used in assembly
                name = q[0][1:]; k = [m.span() for m in token(name).finditer(s)]; asm = re.search(r'\basm\b[^;{]*\{[^}]*(?<![\w.])' + name + r'\b', s)
                if not k or len({x[2] for x in src.bodies if x[2]}) != 1 or q[1] in every or q[1] in RESERVED or asm and re.fullmatch(r'[astvk][01]?\d|[gsf]p|ra|at|v?f\d+|[xyzwqpi]', name): COMPLAINTS.append((address, q[0], 'not found, taken, a register or not the only function')); continue
                for x in k: edits[x] = q[1]
                every.add(q[1]); settled |= {v for v in src.vars if v[2] == name}; continue
            if len(q) == 2 and re.fullmatch(r'\w+\.\w+', q[0]) and re.fullmatch(r'[a-z]\w*', q[1]):      # a bit or another field without an offset in its name: Q.f0=worn
                kind, f = q[0].split('.'); q = [q[0], q[1] + '_' + f[1:]] if re.fullmatch(r'm[0-9a-f]+', f) and not q[1].endswith('_' + f[1:]) else q; st = src.structs.get(kind); d = st and re.search(r'\b' + f + r'\b(?=\s*[:;,\[])', s[st.start:st.end])
                if not d or re.search(r'\b' + q[1] + r'\b', s[st.start:st.end]): COMPLAINTS.append((address, q[0], 'not found or taken')); continue
                uses = []; unclear = 0; others = [x for x in src.structs.values() if x is not st and re.search(r'\b' + f + r'\b(?=\s*[:;,\[])', s[x.start:x.end])]
                for m in re.finditer(r'(->|\.)\s*(' + f + r')\b', s):
                    a = src.start(m.start()); t = src.type(a, m.start()) if a is not None else None; x = src.struct(t[0]) if t else None
                    if x and x is not st:                         # inherited: from the first base, or from another one
                        o = src.field(t[0], f)
                        if o and o[0] == st.name or not o and re.search(r'\b' + st.name + r'\b', s[s.rfind('struct', 0, x.start):x.start]): x = st
                    if x is st or not others: uses.append(m.span(2))
                    elif x is None: unclear += 1
                if unclear: COMPLAINTS.append((address, q[0], '%d uses cannot be told apart' % unclear)); continue
                for m in re.finditer(r'(?<![\w.])(?<!->)' + f + r'\b(?!\s*:\s*\w+\s*[;,])', s[st.start:st.end]): uses.append((st.start + m.start(), st.start + m.end()))
                for x in uses + [(st.start + d.start(), st.start + d.end())]: edits[x] = q[1]
                continue
            if len(q) != 2 or not re.fullmatch(r'\w+(@\d+)?', q[0]) or not re.fullmatch(r'[A-Za-z]\w*', q[1]) or q[1] in RESERVED: COMPLAINTS.append((address, '='.join(q), 'not understood')); continue
            told[q[0]] = q[1]
        for old, new in told.items():
            name, _, number = old.partition('@'); l = sorted({v for v in mine if v[2] == name}, key=lambda v: (v in src.late, v[5]))
            if not l and (name[0].isupper() or re.search(r'\b' + name + r'\s*\([^;{}]*\)\s*\{', s) or name in src.structs):      # a type or a helper of this file: everywhere
                if ('%d%s' % (len(name), name)) in ' '.join(re.findall(r'//@[^\n]*', s)) or name[-6:] in TABLE_NAME or re.match(r'[fDg]\w*_[0-9a-f]{8}$', name): COMPLAINTS.append((address, old, 'must keep its name')); continue
                if new in every: COMPLAINTS.append((address, old, new + ' is there already')); continue
                k = [m.span() for m in token(name).finditer(s)] + [m.span(1) for m in re.finditer(r'(?:->|\.)\s*(' + name + r')(?=\s*\()', s)]; every.add(new); settled.add(name)
                if name in src.structs: k = [x for x in k if x not in methods_called(s, name)]
                if not k: COMPLAINTS.append((address, old, 'not found'))
                for x in k: edits[x] = new
                continue
            if number: l = l[int(number) - 1:int(number)]
            else: l = [v for i, v in enumerate(l) if '%s@%d' % (name, i + 1) not in told and (v not in src.late or all(x in src.late for x in l))]
            if not l and len({x[2] for x in src.bodies if x[2]}) == 1: l = [v for v in src.vars if v[2] == name and any(x[2] is None and x[0] <= v[0] and v[1] <= x[1] for x in src.bodies)]      # of a helper in front
            if not l: COMPLAINTS.append((address, old, 'not found')); continue
            if new in set(re.findall(r'\w+', s[start:z])) - set(told) or any(new in used[v[:2]] or any(new in used[u] for u in used if u[0] <= v[0] < u[1] or v[0] <= u[0] < v[1]) for v in l): COMPLAINTS.append((address, old, new + ' is there already')); continue
            if re.search(r'\basm\b[^;{]*\{[^}]*(?<![\w.])' + name + r'\b', s[b:z]): COMPLAINTS.append((address, old, 'used in assembly')); continue
            for v in l: used[v[:2]].add(new); settled.add(v)
            for m in token(name).finditer(s, b, z):
                if src.variable(name, m.start()) in l: edits[m.span()] = new
            for v in l:
                if v[6]:
                    m = list(token(name).finditer(s, start, b))
                    if m: edits[m[-1].span()] = new
            for m in macros:                                     # a macro of the only function speaks of its variables
                if name not in re.findall(r'\w+', m[1] or '') and len({x[2] for x in mine if x[2] == name}) == 1 and not number:
                    for k in token(name).finditer(s, m.start(2), m.end(2)): edits[k.span()] = new
    return edits, settled, {b[2]: {x for v in src.vars if b[0] <= v[0] and v[1] <= b[1] for x in used.get(v[:2], ())} for b in heads}

def helper_kinds(src):
    """(number of its kind, name, start of the head, start and end of the body, its variables in their order, inside a structure) for each small function"""
    s = src.s; out = []; kinds = set(src.structs) | set(src.alias) | src.twice
    for b, z, address, params in src.bodies:
        if address or any(b < x[0] and x[1] < z for x in src.bodies): continue
        n = close_back(s, b)
        if n is None: continue
        start = max(s.rfind(c, 0, n[0]) for c in ';}{\n') + 1; name = n[1]; l = []
        for v in sorted({v for v in src.vars if b <= v[0] and v[1] <= z and v[2] != 'this'}, key=lambda v: (not v[6], v[5], params.index(v[2]) if v[6] and v[2] in params else 0)):
            if v[2] not in l and not v[2][0].isdigit(): l.append(v[2])
        inner = any(x[0] <= b < x[1] for x in src.inside)
        if not inner and not re.search(r'\w', s[start:n[0]]) or not s[start:n[0]].strip() and not (inner and name in kinds): continue        # a macro with a block behind it
        seen = []
        def one(m):
            x = m[0]
            if x[0] in '"/': return x if x[0] == '"' else ' '
            if x == name: return 'F'
            if x in l and s[start + m.start() - 1] != '.' and s[start + m.start() - 2:start + m.start()] != '->': return '$%d' % l.index(x)
            if x in kinds:
                if x not in seen: seen.append(x)
                return 'T%d' % seen.index(x)
            return re.sub(r'^([fD]_)00([0-9a-f]{6})$', r'\1\2', x)
        key = re.sub(r'"(?:\\.|[^"\\\n])*"|/\*.*?\*/|//[^\n]*|[A-Za-z_]\w*', one, src.raw[start:z + 1], flags=re.S); key = re.sub(r'\b(?:static|inline|const|struct|extern)\b|"C"', ' ', key)
        out.append((hashlib.md5(re.sub(r'\s+', '', key).encode('utf-8', 'surrogateescape')).hexdigest()[:10], name, start, b, z, l, inner))
    return out

def close_back(s, b):
    """(place, name) of the function whose body begins at b"""
    e = s.rfind(')', 0, b); m = re.search(r'\)\s*:[^{};]*$', s[max(0, b - 300):b])
    if m: e = max(0, b - 300) + m.start()
    if e < 0: return None
    i = fieldtypes.back_over(s, e + 1); m = re.search(r'([\w~]+)\s*$', s[max(0, i - 80):i]) if i is not None else None
    return (max(0, i - 80) + m.start(), m[1]) if m else None

def helper_names(src, edits, settled):
    """the names of docs/helpers.txt, where docs/locals.txt has given none"""
    s = src.s; every = set(re.findall(r'\w+', s)) | set(edits.values()); more = {}; given = {}
    done = {i for i, _ in edits}
    for key, name, start, b, z, l, inside in helper_kinds(src):
        q = HELPERS.get(key)
        if not q: continue
        have = set(re.findall(r'\w+', s[start:z + 1])) | {x for (i, j), x in edits.items() if start <= i < z}
        for old, new in zip(l, q[1:]):
            if new == '-' or new == old or new in have or new in RESERVED or new in src.structs: continue
            v = [v for v in src.vars if b <= v[0] and v[1] <= z and v[2] == old]
            if any(x in settled for x in v): continue
            if re.search(r'\basm\b[^;{]*\{', s[b:z]) and re.fullmatch(r'[astvk][01]?\d|[gsf]p|ra|at|v?f\d+|[xyzwqpi]', old): continue
            k = [m.span() for m in re.finditer(r'(?<![\w.])(?<!->)' + old + r'\b', s[:z + 1]) if m.start() >= start]
            if any(x[0] in done for x in k): continue
            for x in k: more[x] = new
            have.add(new); settled |= set(v); given.setdefault((b, z), set()).add(new)
        if q[0] in ('-', name) or inside or name in settled or q[0] in RESERVED or name in src.structs: continue
        new = q[0]; n = 1
        while new in every: n += 1; new = q[0] + str(n)                     # a second one of that name in this file
        own = [x for x in src.inside if any(x[0] <= i < x[1] for i, _ in methods_called(s, name))]      # structures with a method of that name: theirs stays
        free = lambda i: not any(x[0] <= i < x[1] for x in own)
        k = [m.span() for m in re.finditer(r'(?<![\w.~:])(?<!->)' + name + r'(?=\s*\()', s) if free(m.start())]
        if sum(free(m.start()) for m in re.finditer(r'(?<![\w.~:])(?<!->)' + name + r'\b', s)) != len(k) or any(x[0] in done for x in k): continue
        for x in k: more[x] = new
        every.add(new); settled.add(name)
    edits.update(more); seen_helpers[0] += len(more); return given
seen_unused = [0]; seen_helpers = [0]

def remarks(text, src):
    """`/pt=normal` in docs/locals.txt: the remarks of that function call the variable by its new name too"""
    edits = {}; one = len({x[2] for x in src.bodies if x[2]}) == 1
    for b, z, address, params in src.bodies:
        words = {q[0][1:]: q[1] for q in LOCALS.get(address, ()) if len(q) == 2 and q[0][:1] == '/'}
        if not words: continue
        start = 0 if one else max(text.rfind('}', 0, text.rfind('/* ', 0, b)), 0); found = set()
        for c in re.finditer(r'/\*.*?\*/|//(?!@)[^\n]*', text[start:len(text) if one else z], re.S):
            for m in re.finditer(r'(?<![\w.])(?<!->)(?:' + '|'.join(map(re.escape, words)) + r')\b', c[0]): found.add(m[0]); edits[start + c.start() + m.start(), start + c.start() + m.end()] = words[m[0]]
        for x in sorted(set(words) - found if address not in TWINS else ()): COMPLAINTS.append((address, '/' + x, 'not in the remarks'))
    return edits

UNCLEAR = re.compile(r'[A-Z][a-z]?\w?|[A-Z][A-Za-z0-9]{0,3}_[0-9a-f]{8}(_\w+)?')
DULL = {'object', 'entry', 'memory', 'next', 'last', 'first', 'result', 'answer', 'out', 'base', 'block', 'data', 'copy', 'owner', 'other', 'from', 'to', 'source', 'target', 'goal', 'user', 'what', 'own', 'class', 'part', 'current', 'place', 'value', 'arguments', 'number', 'this'}

def type_words(text):
    """struct S_00291a40 -> struct Page where the variables that point to it are called page: for types nothing else is known of"""
    if not re.search(r'\b(?:struct|union)\s+(?:' + UNCLEAR.pattern + r')\s*[:{]|\}\s*(?:' + UNCLEAR.pattern + r')\s*;', text): return text
    src = fieldtypes.Source(blank(text), FUNCTIONS, close); s = src.s; every = set(re.findall(r'\w+', s)); notes = ' '.join(re.findall(r'//@[^\n]*', text)); edits = {}
    pasted = ' '.join(re.findall(r'\w+[ \t]*##[ \t]*\w*|##[ \t]*\w+', text))
    for name in list(src.structs) + [a for a in src.alias if a not in src.structs]:
        if not UNCLEAR.fullmatch(name) or name in src.twice or name[-6:] in TABLE_NAME or '%d%s' % (len(name), name) in notes or re.search(r'\b' + name + r'\b', pasted): continue
        votes = collections.Counter()
        for v in src.vars:
            if v[3] != name or v[4] > 1 or v[2] == 'this': continue
            word = re.sub(r'\d+$', '', v[2])
            if len(word) < 3 or not re.fullmatch(r'[a-z][A-Za-z]+', word) or word in RESERVED: continue
            votes[word] += 4 if v[6] else 2 if v[4] else 1
        for st in src.structs.values():                          # or the field that leads to it: room->doors_24
            for f, (kind, stars, _) in st.fields.items():
                m = re.fullmatch(r'([a-z][a-z_]*[a-z])_[0-9a-f]+', f)
                if kind == name and stars <= 1 and m and len(m[1]) > 2: votes[re.sub(r'_(\w)', lambda x: x[1].upper(), m[1])] += 1
        st = src.struct(name); inside = re.sub(r'\s+', ' ', re.sub(r'\([^()]*\)[^{};]*(?:\{[^{}]*\}|;)', ' ', s[st.start:st.end])) if st else ''
        if st and not st.base and re.fullmatch(r'(?: |\bunion\b|\bstruct\b|[{};,]|\b(?:float|__int128|int|unsigned|V|\w*Vec\w*)\b|\b[a-z]\w?\b|\b[fiqu]\[[34]\]|\[4\]\[4\]|\b[a-z]\[4\]\[4\]|\b\w{1,2}\[4\]|~?' + name + ')+', inside) and re.search(r'__int128|float (?:x|\w\[4\])', inside):      # four numbers, or four times four
            votes = collections.Counter({'matrix' if re.search(r'\[4\]\[4\]|__int128 \w+\[4\]|[A-Z]\w* \w+\[4\]', inside) else 'vector': 1})
        good = [w for w, _ in votes.most_common() if w not in DULL] or [w for w, _ in votes.most_common()]
        if not good or len(votes) > 1 and 2 * votes[good[0]] <= sum(votes.values()): continue      # variables that disagree: a general type, better no word
        word = good[0][:1].upper() + good[0][1:]; new = word; n = 1
        while new in every: n += 1; new = '%s%d' % (word, n)
        every.add(new)
        calls = methods_called(s, name)
        for m in re.finditer(r'\b' + name + r'\b', s):
            if m.span() not in calls: edits[m.span()] = new
    for (i, j), x in sorted(edits.items(), reverse=True): text = text[:i] + x + text[j:]
    seen_types[0] += len({x for x in edits.values()}); return text
seen_types = [0]

def helpers(w, prog):
    """names for variables such as t1 and r2: what is put into them, when that is always the same kind of thing"""
    src = w.src; s = src.s; edits = {}; macros = [m.span() for m in re.finditer(r'(?m)^[ \t]*#[ \t]*define(?:.*\\\n)*.*', s)]
    put = collections.defaultdict(list); times = collections.Counter((v[0], v[1], v[2]) for v in src.vars)
    for name, at, a, b in w.sets:
        if not re.fullmatch(r'[a-z]\d{0,2}', name): continue
        v = src.variable(name, at)
        if v and not v[6] and times[v[0], v[1], name] == 1 and any(x[0] <= v[0] and v[1] <= x[1] for x in src.bodies): put[v].append((a, b))
    for v in src.vars:                                           # an object that is not set anywhere we can see: its class says what it is
        if not v[6] and re.fullmatch(r'[a-z]\d{0,2}', v[2]) and times[v[0], v[1], v[2]] == 1 and any(x[0] <= v[0] and v[1] <= x[1] for x in src.bodies) and w.of_var(v): put[v]
    every = set(re.findall(r'\w+', s)); heads = {x[:2]: x for x in src.bodies}; taken = collections.defaultdict(set); hand, settled, given = by_hand(w); edits.update(hand)
    for x, l in helper_names(src, edits, settled).items(): taken[x] |= l
    for x in src.bodies: taken[x[:2]] |= given.get(x[2], set())
    for v, l in sorted(put.items(), key=lambda x: x[0][5]):
        name = v[2]; want = set(); objects = w.of_var(v)
        if v in settled: continue
        if any(x is not v and x != v and x[2] == name and v[0] <= x[0] and x[1] <= v[1] for x in src.vars): continue      # hidden by another one further in
        body = next(x[:2] for x in src.bodies if x[0] <= v[0] and v[1] <= x[1]); k = re.search(r'(?<![\w.])(?<!->)' + name + r'\b', s[v[0]:v[1]])
        if v[:2] != body and k and v[0] + k.start() < v[5] - 1: continue
        for a, b in l:
            a, b = w.strip(a, b); e = s[a:b]
            if re.fullmatch(r'-?(0x[0-9a-f]+|\d+)[uUlL]*|-?[\d.]+f?', e) or re.search(r'(?<![\w.>])' + name + r'\b', e): continue
            c = re.match(r'f_([0-9a-f]{8})\s*\(', e); i = w.inner(a, b); word = None
            if c and close(s, a + c.end() - 1) == b - 1:
                word = RESULT.get(w.address(c[1])); A = fieldtypes.split(s[a + c.end():b - 1])
                nr = value(s[a + c.end() + A[1][0]:b - 1]) if len(A) == 2 and FUNCTIONS.get(w.address(c[1]), ('',))[0] == 'Widget_Part' else None
                own = part_name(w, a + c.end() + A[0][0], a + c.end() + A[0][1], int(nr, 16)) if nr else None        # the price among the parts: pricePart
                own = own and as_name(own.split(' of the ')[0])
                if own and own[1] < 4 and re.fullmatch('[a-zA-Z]+', own[0]): word = own[0] + ('' if own[0].lower().endswith('part') else 'Part')
            elif i and e[-1] != ']': word = field_name(*i); word = word and as_name(word.replace('_', ' '))[0]
            want.add(word)
        word = want.pop() if len(want) == 1 else None
        if len(name) == 1 and word in ('memory', 'number', 'value', 'data', 'failure', 'result'): word = None      # says less than the line itself
        if name in ('i', 'j', 'k', 'n'): word = word if objects else None         # counters stay
        if not word and objects:
            key = objects[0][0]; word = KIND.get(key) or (as_name(key.split(' ', 2 if key[:2] == 'F ' else 1)[-1])[0] if ' ' in key and key[0] != '*' else None)
        if not word or not re.fullmatch(r'[a-z][A-Za-z]+_?', word): continue
        if any(re.search(r'\b' + name + r'\b', s[a:b]) for a, b in macros) or re.search(r'\basm\b[^;{]*\{[^}]*\b' + name + r'\b', s[v[0]:v[1]]): continue
        head = heads[body]; q = FUNCTIONS.get(head[2]); q = re.match(r'\(([^()]*)\)', q[2]) if q else None; own = {as_name(x)[0] for x in q[1].split(',') if x.strip() not in ('', '-')} if q else set()
        new = word; n = 1
        while new in every or new in own or new in taken[body] or new in RESERVED: n += 1; new = word.rstrip('_') + str(n)
        taken[body].add(new)
        for m in re.finditer(r'(?<![\w.])(?<!->)' + name + r'\b', s[v[0]:v[1]]): edits[v[0] + m.start(), v[0] + m.end()] = new
    unused(src, edits, every)
    return edits

def unused(src, edits, every):
    """parameters such as a1 that a function never looks at are called unused"""
    s = src.s; text = getattr(src, 'raw', s)
    for b in src.bodies:
        z = len(s[:b[0]].rstrip())
        if not b[2] or s[z - 1:z] != ')': continue
        a = z - 1; n = 1
        while a and n: a -= 1; n += (s[a] == ')') - (s[a] == '(')
        n = 0; q = re.match(r'\(([^()]*)\)', FUNCTIONS.get(b[2], ('', '', ''))[2]); told = [x.strip() for x in q[1].split(',')] if q else []
        for nr, (i, j) in enumerate(fieldtypes.split(s[a + 1:z - 1])):
            m = re.search(r'[\s*&](a\d|[a-z]\d?)\s*$', s[a + 1 + i:a + 1 + j])
            if not m or m[1] in 'xyzwijk' or nr < len(told) and told[nr] not in ('-', '') or re.search(r'\b' + m[1] + r'\b', text[b[0]:b[1]]): continue
            k = a + 1 + i + m.start(1); n += 1
            while 'unused' + str(n) * (n > 1) in every: n += 1
            if (k, k + len(m[1])) not in edits: edits[k, k + len(m[1])] = 'unused' + str(n) * (n > 1); seen_unused[0] += 1

def fields(text, prog):
    """a0->m24 -> a0->time_24 and FIELD(float, a0, 0x24) -> FIELD(float, a0, 0x24 /* time */) where the class of a0 is known"""
    if not re.search(r'\bm[0-9a-f]+\b|\bFIELD\(|\bBITF|->\s*v\d+\s*\(', text) and not any(a in LOCALS for a in re.findall(r'\bf_([0-9a-f]{8})\b', text)): return text, 0
    w = work(text, prog); src = w.src; safe = src.s; edits = {}; count = 0
    whole_object[0] = bool(re.match(r'/\* Generated by tools/py/[cd]torgen', text))
    def name_at(L, at):
        name = field_name(L, at); seen_fields[L[0][0]][0 if name else 1] += 1; return name
    for m in re.finditer(r'\b(?:BITF0?|FIELD)\(', safe):
        e = close(safe, m.end() - 1)
        if e is None: continue
        p = fieldtypes.split(safe[m.end():e])
        if len(p) < 3: continue
        i, j = m.end() + p[2][0], m.end() + p[2][1]
        if not re.fullmatch(r'\s*(0x[0-9a-f]+|\d+)\s*', safe[i:j]): continue
        L = w.of(m.end() + p[1][0], m.end() + p[1][1]); name = name_at(L, int(safe[i:j].strip(), 0)) if L else None
        t = None if name else re.match(r'\)?\s*=\s*\(int\)\s*&(?:D_00([0-9a-f]{6})\b|(\w+_(?:Base)?Methods)\w*)', safe[e:e + 80])       # the class table of an object that lies inside
        if t: t = TABLE_NAME.get(t[1], '') if t[1] else t[2]; name = re.sub(r'(?<=[a-z0-9])(?=[A-Z])', '_', re.sub(r'\d\w?$', '', t)).lower()
        if not name and safe[m.end() + p[0][0]:m.end() + p[0][1]].strip() == 'float':                 # four numbers on the stack: x, y, z, w
            v = re.fullmatch(r'\s*(?:\(int\)\s*)?&\s*(\w+)\s*', safe[m.end() + p[1][0]:m.end() + p[1][1]]); nr = int(safe[i:j].strip(), 0)
            b = v and nr in (0, 4, 8, 12) and next((x for x in src.bodies if x[0] <= m.start() < x[1]), None)
            if b and re.search(r'\b(?:(?:__int128\s+(?:[\w\s\[\],]*,\s*)?%s\s*(?:\[1\])?|(?:int|float)\s+(?:[\w\s\[\],]*,\s*)?%s\s*\[4\]|(?:Vector|Vec4|V4)\s+(?:[\w\s,]*,\s*)?%s)\s*[,;=])' % ((v[1],) * 3), safe[b[0]:m.start()]): name = ('rgba' if any(q[0].partition('@')[0] == v[1] and 'olour' in q[1] for q in LOCALS.get(b[2], ()) if len(q) == 2) else 'xyzw')[nr // 4]
        if name and '/*' not in text[i:j]: edits[j, j] = ' /* %s */' % name; count += 1
    owners = collections.defaultdict(list); lost = collections.defaultdict(list); bare = set(); places = {(p, f) for s in src.structs.values() for f, (_, _, p) in s.fields.items()}
    declared = collections.Counter(f for _, f in places)
    for m in re.finditer(r'\bm[0-9a-f]+\b', safe):
        f = m[0]; k = m.start()
        if (k, f) in places: continue
        while k and safe[k - 1].isspace(): k -= 1
        n = 1 if safe[k - 2:k] == '->' else 0 if safe[k - 1:k] == '.' and not re.search(r'(?<![A-Za-z_0-9])[0-9]+$', safe[max(0, k - 40):k - 1]) else None
        if n is None:                                            # in a method, or handed to a macro
            v = src.variable('this', m.start()); own = src.field(v[3], f) if v else None
            if own: owners[own[0], f].append(m.span())
            else: bare.add(f)
            continue
        z = k - 1 - n; a = src.start(z); t = src.type(a, z) if a is not None else None
        own = src.field(t[0], f) if t and t[1] == n else None
        if own: owners[own[0], f].append(m.span())
        else: lost[f].append(m.span())
    for s in src.structs.values():
        L = w.of_type(s.name)
        if not L: continue
        for f, (_, _, place) in s.fields.items():
            if not re.fullmatch(r'm[0-9a-f]+', f) or f in bare: continue
            uses = owners[s.name, f] + (lost[f] if declared[f] == 1 and not src.twice else [])
            if lost[f] and (declared[f] > 1 or src.twice) or not uses: continue
            at = s.real.get(f, int(f[1:], 16)); name = name_at(L, at)             # some are called by the last digits of their offset only
            if not name: continue
            for u in uses + [(place, place + len(f))]: edits[u] = '%s_%x' % (name, at)
            count += len(uses)
    for m in re.finditer(r'->\s*v(\d+)(?=\s*\()', safe):
        a = src.start(m.start()); seen_methods[1] += 1
        if a is None: continue
        L, at = receiver(w, a, m.start()); name = method_name(L, at, int(m[1])) if L else None
        if name:
            seen_methods[0] += 1
            if not re.match(r'\s*/\*', text[m.end():m.end() + 4]): edits[m.end(), m.end()] = ' /* %s */' % name                # a remark by hand wins
    told = numbers(w); seen_numbers[0] += len(told); edits.update(told); local = helpers(w, prog); edits.update(structures(w)); edits.update(local); edits.update(remarks(text, src))
    for (i, j), x in sorted(edits.items(), reverse=True): text = text[:i] + x + text[j:]
    return text, count

def convert(path, text, plain=False):
    prog = program(path); back = {}; words = set(re.findall(r'\w+', SKIP.sub(' ', text))); clash = []
    types = set(re.findall(r'\b(?:struct|class|union)\s+(D_[0-9a-f]{8})\b|\}\s*(D_[0-9a-f]{8})\s*;', text)); types = {x for y in types for x in y if x}
    types |= set(re.findall(r'\bVCLASS\w*\(\s*((?:f_|D_)[0-9a-f]{8})', text))            # the name of a class made by a macro
    glued = tuple(re.findall(r'\b([fD]_[0-9a-f]+)##', text)); forms = {}                   # D_0015##a: stays as it is
    def change(part):
        def sub(m):
            kind, address = m[1], m[2]; table = DATA if kind == 'D_' else FUNCTIONS
            if kind != 'D_' and address[0] != '0' or kind == 'D_' and address[0] != '0': new = unique(address, table[address][0]) if address in table and table[address][0] != '-' else None
            else: new = name_of(table, address, prog)
            if not new and kind == 'D_': new = name_of(FUNCTIONS, address, prog)       # the address of a function
            if new and kind not in ('f_', 'D_'): new += '__' + kind[:-1]
            if not new or m[0] in types or glued and m[0].startswith(glued): return m[0]
            if new in words: clash.append(new); return m[0]
            if forms.setdefault(new, m[0]) != m[0]: new += '__untyped'       # the same thing declared in another way
            back.setdefault(new, set()).add(m[0]); return new
        return re.sub(r'(?<![\w])(f_|D_|g[a-z]+_(?:f_)?)([0-9a-f]{8})\b', sub, part)
    text, k = (text, 0) if plain else fields(text, prog)
    text, n = parameters(text, set())
    if not plain: text = type_words(text)
    keep = []                                  # the notes for match.py keep the address they speak of
    text = re.sub(r'(?m)(?<= )(?:=|at) (?:[A-Za-z]+_)?[0-9a-f]{8}[ \t]*$', lambda m: keep.append(m[0]) or '\x01%d\x01' % (len(keep) - 1), text) if '//@' in text else text
    text = re.sub('\x01(\\d+)\x01', lambda m: keep[int(m[1])], outside(text, change)) if keep else outside(text, change)
    return text, back, clash, n, k

HOSTS = {f for f, _ in TEXTS}; NUMBER = r'(0x[0-9a-f]+|\d+)\b(?![.\w])(?!\s*(?:/\*|\*|\+|<|-))'
def menu_words(text):
    """the words of a menu line behind its number, where the number first goes into a variable or to a helper that shows it"""
    out = []; heads = [m for m in re.finditer(r'(?m)^/\* (\w+) \([0-9a-f]{8}\):', text)]; at = 0
    for m, end in zip(heads, [h.start() for h in heads[1:]] + [len(text)]):
        if m[1] not in HOSTS: continue
        def words(x):
            before = x.string[:x.start(2)]
            if before.rfind('/*') > before.rfind('*/'): return x[0]                # in a comment
            n = (m[1], int(x[2], 0)); line = text[text.rfind('\n', 0, m.start() + x.start()) + 1:text.find('\n', m.start() + x.end())]
            return x[0] + ' /* "%s" */' % TEXTS[n].strip('"') if n in TEXTS and line[-1:] != '\\' and line.lstrip()[:1] not in ('#', '*') else x[0]
        b = text[m.start():end]
        b = re.sub(r'(\w*(?:[tT]ext|[tT]itle|[qQ]uestion|[lL]ine|[cC]aption|[mM]essage|[wW]ords?)\w*(?: \*/\))? = (?:[^;=\n]{1,60} [?:] )?)' + NUMBER, words, b)
        b = re.sub(r'(\b\w*(?:SetText|ShowMessage|Explain|AskText|ShowHelp|ShowText)\w*(?: \*/ ?)?\((?:[^;\n]*?[,(] ?)?)' + NUMBER, words, b)
        b = re.sub(r'(\breturn |[?:] )' + NUMBER, words, b) if m[1].endswith('_AskText') else b
        out += [text[at:m.start()], b]; at = end
    return ''.join(out) + text[at:]

def patient(what, *with_):
    """Windows refuses while somebody reads the file: wait a little and try again."""
    for k in range(20):
        try: return what(*with_)
        except PermissionError:
            if k == 19: raise
            time.sleep(.25)

def write(path, data):
    """Only files that changed, so the folder can be read while it is made anew."""
    if os.path.exists(path) and open(path, 'rb').read() == data: return
    with patient(open, path, 'wb') as f: f.write(data)

def main():
    if [x for x in sys.argv[1:] if x != '--check']: sys.exit('python tools/py/named.py [--check]     writes named/ anew; --check also compiles it and compares it with the game')
    out = os.environ.get('NAMED_OUT') or os.path.join(ROOT, 'named')
    if os.path.isdir(out):
        if not os.path.exists(os.path.join(out, 'README.txt')): sys.exit('named/ was not made by this tool: left alone')
    os.makedirs(out, exist_ok=True); open(os.path.join(out, 'README.txt'), 'w').close()       # the mark that this folder is ours
    made = []; total = 0; par = 0; put = 0; plain = set(open(PLAIN).read().split()) if os.path.exists(PLAIN) else set(); classes = collections.Counter(); used = set()
    import subprocess
    paths = [p for p in subprocess.run(['git', '-C', ROOT, 'ls-files', 'src', 'equivalent'], capture_output=True, stdin=subprocess.DEVNULL).stdout.decode().split() if re.search(r'\.(c|cpp)$', p)]
    texts = {p: open(os.path.join(ROOT, p), 'rb').read().decode('utf-8', 'surrogateescape').replace('\r\n', '\n') for p in paths}
    learn([(program(p), texts[p]) for p in paths])
    for path in paths:
        raw = texts[path]
        text, back, clash, n, k = convert(path, raw, path in plain); par += n; put += k; total += len(back)
        text = menu_words(text)
        base = os.path.basename(path); m = re.match(r'(?:r?perm_|f_)([0-9a-f]{8})\.(\w+)$', base); folder = path.split('/')[1]
        if m and m[1] in FUNCTIONS:
            name = unique(m[1], FUNCTIONS[m[1]][0]); a = m[1]
            where = ('fight' if a[0] == '2' else 'title' if a[0] == '1' else PLACE.get(folder) or ('system' if int(a, 16) < 0x1a2380 else 'game' if int(a, 16) < SWAPPED else 'town' if int(a, 16) < 0x3f5800 else 'menu'))
            group = name.split('_')[0]; target = f'{where}/{group}/{name}.{m[2]}'; classes[where, group] += 1
        else:
            region = re.search(r'(elf|ovl_[0-9a-f]{6}(?:_[ab](?![a-z]))?)', base); where = PLACE.get(region[1] if region else folder, 'game'); target = f'{where}/shared/{base}'
        if target.lower() in used: target = re.sub(r'(\.\w+)$', '_' + folder + r'\1', target)
        used.add(target.lower()); full = os.path.join(out, target); os.makedirs(os.path.dirname(full), exist_ok=True)
        write(full, text.encode('utf-8', 'surrogateescape')); made.append((path, target, back, clash))
    for folder, _, names in os.walk(out, topdown=False):                        # what has another name now, or is gone
        for n in names:
            full = os.path.join(folder, n)
            if folder != out and os.path.relpath(full, out).replace(os.sep, '/').lower() not in used: patient(os.remove, full)
        if folder != out and not os.listdir(folder): patient(os.rmdir, folder)
    with open(os.path.join(out, 'README.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('Made by tools/py/named.py from src/ and equivalent/. Changes belong there; this folder is written anew each time.\n\n'
                'system = the main program (start-up, disc, sound, threads); game = always loaded; town, title, fight, menu = loaded by turns.\n'
                'Prototypes with an ending such as __giif or __untyped are the same function declared with other types.\n\n')
        for (where, group), k in sorted(classes.items()): f.write(f'{where}/{group}: {k}\n')
    left = sorted({c for x in made for c in x[3]})
    print(len(made), 'files,', total, 'names put in,', par, 'places with a named argument,', put, 'with a named field,', '%d of %d calls through a class table with the name of the method,' % tuple(seen_methods), '%d numbers explained, %d types called after their variables, %d places in small helper functions,' % (seen_numbers[0], seen_types[0], seen_helpers[0]), len(left), 'names already in use in their file', left[:8])
    for x in COMPLAINTS: print('locals.txt:', *x)
    for what, d in (('num', NUMS), ('text', TEXTS)):
        idle = [k for k in d if k not in d.used and (d is TEXTS or k in OWN_NUMS)]
        if idle: print('numbers.txt: %d of %d "%s" lines are used nowhere: %s' % (len(idle), len(OWN_NUMS) if d is NUMS else len(d), what, ', '.join(' '.join(map(str, k)) for k in idle[:200])))
    if '--check' in sys.argv: sys.exit(check(out, made))

def check(out, made):
    """compile the named tree; each name stands for its address again when the result is compared"""
    import match, rs, struct
    from concurrent.futures import ThreadPoolExecutor
    where = os.path.join(ROOT, 'build', 'named'); os.makedirs(where, exist_ok=True)
    def build(x):
        path, target, back, _ = x; obj = os.path.join(where, target.replace('/', '_') + '.o')
        if os.path.exists(obj): os.remove(obj)
        o, err = match.compile_source(os.path.join(out, target), obj=obj)
        if o:
            d = open(o, 'rb').read(); shoff = struct.unpack_from('<I', d, 32)[0]; sh = [struct.unpack_from('<10I', d, shoff + i * 40) for i in range(struct.unpack_from('<H', d, 48)[0])]
            sym = next(s for s in sh if s[1] == 2); st = sh[sym[6]][4]; lines = []
            for k in range(sym[4], sym[4] + sym[5], 16):
                nm, _, _, _, _, shn = struct.unpack_from('<IIIBBH', d, k); s = d[st + nm:d.index(b'\0', st + nm)].decode(); plain = s if s in back else re.sub(r'__[FQ0-9C].*$', '', s)
                if plain in back:
                    all_ = sorted(re.search(r'[0-9a-f]{8}$', b)[0] for b in back[plain]); lines.append(f'{s} {all_[-1] if shn else all_[0]}\n')
            own = re.search(r'f_([0-9a-f]{8})\.', path)            # a start-up routine is named after its file
            if own: lines.append(f'__sinit_{os.path.basename(target)} {own[1]}\n')
            open(o + '.alias', 'a').write(''.join(lines))
        return x, o, err
    good = total = 0; bad = []
    with ThreadPoolExecutor(int(os.environ.get('CHECK_JOBS', '6'))) as pool:
        for (path, target, _, _), o, err in pool.map(build, [m for m in made if m[0].startswith('src/')]):
            if not o: bad.append(f'{target} | does not compile: ' + ' '.join(err.split())[:170]); continue
            res = match.check(o); total += len(res); good += sum(r[2] == 'EXACT' for r in res)
            if not res: bad.append(target + ' | no function found')
            bad += [f'{target} | {r[2]} {r[0]} {len(r[3]) // 4} ins' for r in res if r[2] != 'EXACT']
    print(*bad[:400], sep='\n'); print(f'{good} of {total} functions exact in the named tree, {len(bad)} to look at'); return 1 if bad else 0

if __name__ == '__main__': main()
