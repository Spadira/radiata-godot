"""Writes include/objects.h: every object of the game that is described somewhere, as one C++ structure with all its fields.

    python tools/py/objects_h.py            writes the header, compiles it and says how much of it is known
    python tools/py/objects_h.py --doubts   also lists the fields whose size in the sources differs from the header
    python tools/py/objects_h.py --todo     lists fields without a type (T), pointers without a goal (P), objects without a good name (N)

A source of the game declares only the fields it needs, so the same object looks different in each file. The header puts together
what docs/fields.md, class-fields.txt, objects.txt, pointers.txt, classes.txt and field-types.txt say about it. Types come from there; where they
name none, the type is the one most sources of the readable copy (named/, made by named.py) use. Do not change the header by hand.
"""
import collections, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import named as N
ROOT = N.ROOT; OUT = os.path.join(ROOT, 'include', 'objects.h')
WIDTH = {'u8': 1, 's8': 1, 'bool8': 1, 'char': 1, 'u16': 2, 's16': 2, 'u32': 4, 's32': 4, 'float': 4, 'u64': 8, 's64': 8, 'Vec4': 16, 'Quat': 16, 'Mtx': 64}
WORDS = {'ptr': 'Ptr<void>', 'bits': 'u32', 'bits16': 'u16', 'bits8': 'u8', 'vec': 'Vec4', 'quat': 'Quat', 'mtx': 'Mtx', 'int': 's32', 'short': 's16', 'unsigned char': 'u8', 'signed char': 's8', 'char': 'u8', 'bool': 'bool8',
         'unsigned short': 'u16', 'unsigned int': 'u32', 'unsigned': 'u32', 'long': 's64', 'unsigned long': 'u64', 'Vector': 'Vec4', 'V': 'Vec4', '__int128': 'Vec4', 'unsigned __int128': 'Vec4', 'Matrix': 'Mtx'}
PLAIN = {'code': 'Code', 'text': 'char', 'file': 'File', 'ptr': 'Ptr<void> '}
size_of = lambda t: 4 if t.startswith('Ptr<') else WIDTH.get(t)

def typed(text):
    """'u8 x 2' -> ('u8', 2); None if the words are no type"""
    m = re.fullmatch(r'(\w+)(?: x ([0-9a-f]+))?', text.strip())
    if not m: return None
    t = WORDS.get(m[1], m[1]); return (t, int(m[2] or '1', 16)) if t in WIDTH or t == 'Ptr<void>' else None

def settled():
    """docs/field-types.txt: class | +offset | type [x number, hex] or - | what it points to or - | why; goes before everything else"""
    kinds, goals, words = {}, {}, {}; path = os.environ.get('FIELD_TYPES') or os.path.join(ROOT, 'docs', 'field-types.txt')
    for l in open(path, encoding='utf-8') if os.path.exists(path) else ():
        q = [x.strip() for x in l.split(' | ')]
        if l[0] == '#' or len(q) < 3: continue
        if q[1] == 'name': words[q[0]] = q[2]; continue
        at = int(q[1][1:], 16)
        if q[2] != '-': kinds[q[0], at] = typed(q[2]) or sys.exit('docs/field-types.txt: no type: ' + l)
        if len(q) > 3 and q[3] != '-': goals[q[0], at] = q[3]
    return kinds, goals, words
KINDS, GOALS, NAMED = settled()

def described():
    """(class, offset) -> type, text"""
    types, texts = {}, {}; key = None
    for l in open(os.path.join(ROOT, 'docs', 'class-fields.txt'), encoding='utf-8'):
        h = re.match(r'# ([0-9a-f]{6}) \|', l); m = re.match(r'\+([0-9a-f]+)(?:-[0-9a-f]+)? \| ([^|]+) \| (\w+) \| (.*)', l)
        if h: key = h[1]
        elif m and key: types[key, int(m[1], 16)] = typed(m[2]); texts[key, int(m[1], 16)] = m[4] + (' (likely)' if m[3] == 'likely' else '')
    key = None
    for l in open(os.path.join(ROOT, 'docs', 'fields.md'), encoding='utf-8'):
        h = re.match(r'##+ (\d+[a-z]?|Touch|Movement)\b', l); m = re.match(r'\| \+([0-9a-f]+)(?:-[0-9a-f]+)? \| ([^|]*) \| ([^|]*)', l)
        if h: key = {'Touch': 'Touch touch', 'Movement': 'Movement movement'}.get(h[1], h[1])        # objects.txt calls them so
        elif l[:2] == '##': key = None
        elif m and key: types[key, int(m[1], 16)] = typed(m[2]); texts[key, int(m[1], 16)] = m[3]
    key = None
    for l in open(os.path.join(ROOT, 'docs', 'objects.txt'), encoding='utf-8'):
        if l[:2] == '# ' and ' | ' in l: key = l[2:].split(' | ')[0]; key = key[2:] if re.fullmatch('F [0-9a-zA-Z]+', key) else key
        m = re.match(r'\+([0-9a-f]+)(?:-[0-9a-f]+)? \w+ \| (.*)', l)
        if m and key: texts.setdefault((key, int(m[1], 16)), re.sub(r' -> .+$', '', m[2]))
    return types, texts

MEMBER = re.compile(r'((?:unsigned |signed |struct |const |volatile )*\w+(?: long| int| short| char)?)\s*((?:[*&]\s*)*)(\w+)((?:\s*\[\w+\])*)$')
FIELD_OF = re.compile(r'FIELD\(((?:unsigned |signed |struct |const |volatile )*\w+(?: long| int| short| char)?)\s*(\**), [^;,]{1,60}, (0x[0-9a-f]+) /\* (\w+) \*/')
def used():
    """(class word, offset) -> how often the readable sources give it which type"""
    votes = collections.defaultdict(collections.Counter)
    for d, _, files in os.walk(os.path.join(ROOT, 'named')):
        for f in files:
            s = open(os.path.join(d, f), encoding='utf-8', errors='replace').read(); 
            for m in FIELD_OF.finditer(s):                       # FIELD(int, parts, 0x20 /* people */): the object is not named, but place and name together are enough
                t = re.sub(r'\b(const|volatile|struct) ', '', m[1]).strip(); t = 'Ptr<void>' if m[2] else WORDS.get(t, t)
                if t in WIDTH or t == 'Ptr<void>': votes['.' + m[4], int(m[3], 16)][t, 1] += 1
            s = re.sub(r'/\*.*?\*/|//[^\n]*', '', s, flags=re.S)
            for m in re.finditer(r'\bstruct ([A-Z]\w+)(?: : [\w, ]+)? \{', s):
                i = j = m.end(); deep = 1
                while deep and j < len(s): deep += (s[j] == '{') - (s[j] == '}'); j += 1
                body = s[i:j - 1]
                while re.search(r'\{[^{}]*\}', body): body = re.sub(r'\{[^{}]*\}', ';', body)
                for part in body.split(';'):
                    q = MEMBER.match(part.strip())
                    if not q: continue
                    at = re.search(r'_([0-9a-f]+)$', q[3]) or re.fullmatch(r'[mf]([0-9a-f]+)', q[3])
                    if not at or q[1] == 'char' and q[4]: continue
                    t = re.sub(r'\b(const|volatile|struct) ', '', q[1]).strip(); n = 1
                    for x in re.findall(r'\[(\w+)\]', q[4]):
                        try: n *= int(x, 0)
                        except ValueError: n = 0
                    t = 'Ptr<void>' if q[2] else WORDS.get(t, t)
                    if n and (t in WIDTH or t == 'Ptr<void>'): votes[m[1], int(at[1], 16)][t, n] += 1
    return votes

def layout(key, types, texts, votes, word, size):
    """the fields of one object in order, without overlaps: (offset, type, number, name, text); and what fell out"""
    lists = N.known(key); found = {}; out = []; lost = []
    for k, low in lists:
        for a, b, name in N.NAMES.get(k, ()):
            if a < low or size and a >= size: continue
            plain = k.split('+')[0]; own = a + (int(k.split('+')[1], 16) if '+' in k else 0)
            if a not in found: found[a] = [b, name, types.get((plain, own)), texts.get((plain, own), ''), k]
    for a in sorted(found):
        b, name, kind, text, k = found[a]; span = b - a + 1 if b > a else 0
        best = votes.get((word, a)) or votes.get((N.class_word(k), a)) or votes.get(('.' + name, a))
        if not kind and best:
            kind = max(best, key=lambda x: (best[x] * (3 if x[0] != 's32' else 1), x))
        if kind and span and size_of(kind[0]) * kind[1] != span: kind = (kind[0], span // size_of(kind[0])) if span % size_of(kind[0]) == 0 and span > size_of(kind[0]) else None
        if not kind: kind = {0: ('s32', 1), 2: ('s16', 1), 4: ('s32', 1), 8: ('s32', 2)}.get(span) or ('u8', span)
        put = KINDS.get((k, a))
        if put: kind = put
        elif name == 'methods' or re.match(r'methods_\w+$|\w+_methods$', name) and kind == ('s32', 1): kind = ('Ptr<void>', 1)
        sure = bool(put or found[a][2] or best or span) or kind[0] == 'Ptr<void>'
        if not put and kind[1] == 1 and a % min(size_of(kind[0]), 16) and kind[0] in ('s32', 'u32'):      # no width known, or bits in the middle of a word
            kind = ('u8' if a % 2 else 's16' if kind[0] == 's32' else 'u16', 1)
        aim = next((N.POINTS[x, a - y][0][0] for x, y in [(k, 0)] + lists if (x, a - y) in N.POINTS and N.POINTS[x, a - y]), None) if kind[0] == 'Ptr<void>' or kind == ('s32', 1) else None
        goal = GOALS.get((k, a))
        if goal: kind = ('Ptr<void>', kind[1]); aim = goal
        out.append([a, kind[0], kind[1], name, text, aim, sure, k])
    final = []; end = 0
    for i, x in enumerate(out):
        a, t, n = x[:3]; w = size_of(t)
        if a < end: lost.append((x, 'inside ' + final[-1][3])); continue
        nxt = next((y[0] for y in out[i + 1:]), None)
        if a % min(w, 16): x[1:3] = ['u8', w * n] if w * n > 1 else ['u8', 1]; lost.append((x, 'not aligned for ' + t))
        elif nxt is not None and n == 1 and w < 16 and a + w > nxt:      # another field begins inside a single number: it is narrower than said
            if x[6] and (x[7], a) not in KINDS: lost.append((x[:], 'wider than its room: +%x begins inside' % nxt))
            x[1:3] = [{1: 'u8', 2: 's16', 3: 'u8'}.get(nxt - a, 's32'), 1]
        end = a + size_of(x[1]) * x[2]
        if size and end > size: lost.append((x, 'reaches over the end')); end = a; continue
        final.append(x)
    return final, lost

def places(s):
    """the fields that a compiler would not put where their name says"""
    align = {'u8': 1, 's8': 1, 'bool8': 1, 'u16': 2, 's16': 2, 'u64': 8, 's64': 8}; wrong = []
    for m in re.finditer(r'\nstruct (\w+) \{\n(.*?)\n\};', s, re.S):
        at = 0
        for l in m[2].split('\n'):
            q = re.match(r'    (\S.*?) \w+?_([0-9a-f]+)(?:\[0x(\w+)\])?;', l); w = align.get(q[1], 4); at = (at + w - 1) // w * w
            if at != int(q[2], 16): wrong.append('%s: %s would lie at +%x' % (m[1], l.split(';')[0].strip(), at)); break
            at += size_of(q[1]) * int(q[3] or '1', 16)
    return wrong

HEAD = '''// The objects of Radiata Stories (SLUS-21262), each with all the fields that are known.
// Written by tools/py/objects_h.py from docs/fields.md, class-fields.txt, objects.txt, pointers.txt and classes.txt: change those, not this file.
//
// The layout is that of the game in memory: 32-bit addresses, the lowest byte first. Each name ends with its offset (hexadecimal).
// "gap_X" = bytes nobody has described; an object whose size is not known ends with its last described field.
// "type open" = no source shows how the field is read; it stands as s32. A field marked "(likely)" is concluded, not proven.
// For a port that keeps the memory of the game: lay these structures over it. One with objects of its own takes them as a list of what to keep.
#ifndef RADIATA_OBJECTS_H
#define RADIATA_OBJECTS_H
#ifndef RADIATA_TYPES
#define RADIATA_TYPES
typedef unsigned char u8; typedef signed char s8; typedef unsigned short u16; typedef short s16; typedef unsigned int u32; typedef int s32;
typedef unsigned long long u64; typedef long long s64;
#endif
typedef u8 bool8;                                    // 0 or 1
template <class T> struct Ptr { u32 address; };      // an address in the memory of the game, 0 = nothing there
struct Code; struct File;                            // Ptr<Code>: a function; Ptr<File>: a loaded file
struct Vec4 { float x, y, z, w; };
struct Quat { float x, y, z, w; };                   // a turn
struct Mtx { Vec4 row[4]; };                         // row 3 = the place, in world matrices
#define RADIATA_AT(S, F, A) typedef char S##_##F##_ok[(u32)(&((S*)16)->F) - 16 == A ? 1 : -1]
#define RADIATA_SIZE(S, A) typedef char S##_size_ok[sizeof(S) == A ? 1 : -1]

'''

def main():
    types, texts = described(); votes = used(); names = {}; order = []; said = set(); stats = collections.Counter(); doubts = []; todo = {}
    keys = [k for k in N.NAMES if k[0] not in '*@&' and '+' not in k and k[:2] != 'F ' and (N.NAMES[k] or N.known(k))]
    title = {}
    for l in open(os.path.join(ROOT, 'docs', 'objects.txt'), encoding='utf-8'):
        if l[:2] == '# ' and ' | ' in l: a, b = l[2:].rstrip().split(' | ', 1); title.setdefault(a, b)
    rows = {}
    for l in open(os.path.join(ROOT, 'docs', 'classes.txt'), encoding='utf-8'):
        q = l.rstrip().split(' | ')
        if re.fullmatch('[0-9a-f]{8}', q[0]): rows[q[0][-6:]] = q
    for l in open(os.path.join(ROOT, 'docs', 'class-fields.txt'), encoding='utf-8'):
        h = re.match(r'# ([0-9a-f]{6}) \| \w+ \| (\S+) \| (.+)', l)
    for l in open(os.path.join(ROOT, 'docs', 'fields.md'), encoding='utf-8'):
        h = re.match(r'##+ (\d+[a-z]?|Touch|Movement)\b[. ]*(.*)', l)
        if h: title.setdefault(h[1], h[2].strip())
    table_of = {k: t for k, t in N.WITH_TABLE.items()}; covered = {t: k for k, t in table_of.items()}
    for k in keys:
        if k in covered or N.ALSO.get(k): continue                      # described as a section of fields.md, or the same as another
        t = table_of.get(k, k); row = rows.get(t)
        if row and row[3].split(', ')[1] not in ('+0', '-') and re.search(r'Methods\d', row[1]): continue      # a second table inside an object that stands here already
        w = N.class_word(k) if ' ' not in k else ''.join(x[:1].upper() + x[1:] for x in k.split()) if len([1 for x in keys if N.class_word(x) == N.class_word(k)]) > 1 else N.class_word(k)
        w = NAMED.get(k) or re.sub(r'\W', '', w) or 'Object_' + k
        if w[0].isdigit(): w = 'Object_' + w
        while w in said: w += '_' + (t if re.fullmatch('[0-9a-f]{6}', t) else 'b')
        said.add(w); names[k] = w; order.append(k)
    for k in list(covered): names.setdefault(k, names.get(covered[k], ''))
    text = [HEAD]; text.append('\n'.join('struct %s;' % names[k] for k in sorted(order, key=lambda k: names[k])) + '\n\n')
    for k in sorted(order, key=lambda k: names[k].lower()):
        w = names[k]; t = table_of.get(k, k); size = N.SIZE.get(k) or N.SIZE.get(t); row = rows.get(t)
        fields, lost = layout(k, types, texts, votes, N.class_word(k), size)
        if not fields: names[k] = w; stats['without fields'] += 1; text.append('struct %s { u8 bytes[0x%x]; };%s\n\n' % (w, size or 4, '      // nothing described' + (', class table %s' % t if row else ''))); continue
        stats['objects'] += 1; stats['fields'] += len(fields)
        note = title.get(k, ''); note = '' if note[:6] in ('same: ', 'fields') else note
        about = '; '.join(x for x in (note, 'class table %s' % t if row else '', 'built on ' + re.sub(r'_(Base)?Methods\w*$', '', row[2]) if row and row[2] != '-' else '', 'size %x' % size if size else 'size not known') if x)
        body = ['// %s\nstruct %s {\n' % (about, w)]; at = 0; tests = []
        for a, ty, n, name, tx, aim, sure, src in fields:
            if a > at: body.append('    u8 gap_%x[0x%x];\n' % (at, a - at)); stats['gap bytes'] += a - at
            if ty == 'Ptr<void>' or aim and ty in ('s32', 'u32'):
                g = (names.get(N.ALSO.get(aim, aim)) or PLAIN.get(aim) or (aim if aim in said or aim in WIDTH else None)) if aim else None
                if ty == 'Ptr<void>' and not g and name != 'methods' and '--todo' in sys.argv: todo[src, a] = 'P | %s | +%x | %s | %s | %s' % (src, a, name, w, tx.strip())
                if g: ty = 'Ptr<%s>' % g; stats['pointers with a goal'] += 1
                elif ty == 'Ptr<void>': stats['pointers without'] += 1
            f = '%s_%x' % (name, a); d = '    %s %s%s;' % (ty, f, '[0x%x]' % n if n > 1 else ''); tx = tx.strip().replace('*/', '').replace('\\', '/')
            if not sure:
                stats['type open'] += 1; todo[src, a] = 'T | %s | +%x | %s | %s | %s' % (src, a, name, w, tx.strip())
            body.append(d + (' ' * max(1, 52 - len(d)) + '// ' + tx + ('' if sure else ' [type open]') if tx or not sure else '') + '\n'); tests.append((f, a)); at = a + size_of(ty) * n; stats['bytes'] += size_of(ty) * n
            v = votes.get((N.class_word(k), a)) or votes.get(('.' + name, a))
            if v:
                wide = collections.Counter()
                for (vt, vn), c in v.items(): wide[size_of(vt)] += c
                same = ty in ('Vec4', 'Quat', 'Mtx') and any(vt in ('float', 'Vec4', 'Quat', 'Mtx') for vt, vn in v)      # a vector or its single numbers
                if size_of(ty) not in wide and not same and (src, a) not in KINDS: doubts.append('%s | %s +%x %s | %s x %d, from %s | sources: %s' % (k, w, a, name, ty, n, src, ', '.join('%s x %d: %d' % (*x, c) for x, c in v.most_common(3))))
        if size and at < size: body.append('    u8 gap_%x[0x%x];\n' % (at, size - at)); stats['gap bytes'] += size - at
        body.append('};\n' + ''.join('RADIATA_AT(%s, %s, 0x%x);\n' % (w, *x) for x in tests[-1:]) + ('RADIATA_SIZE(%s, 0x%x);\n' % (w, size) if size else ''))
        for x, why in lost:
            if why.startswith('inside'): stats['parts of a larger field'] += 1
            else: stats[why.split(' for')[0].split(':')[0]] += 1; doubts.append('%s | %s +%x %s | %s x %s | %s' % (k, w, x[0], x[3], x[1], x[2], why))
        text.append(''.join(body) + '\n')
    text.append('#endif\n'); open(OUT, 'w', encoding='utf-8', newline='\n').write(re.sub(r'[ \t]+\n', '\n', ''.join(text)))
    print(dict(stats)); print(len(doubts), 'doubts')
    if '--doubts' in sys.argv: print(*doubts, sep='\n')
    if '--todo' in sys.argv: print(*todo.values(), sep='\n')
    if '--todo' in sys.argv: print(*('N | %s | %s | %s' % (k, names[k], title.get(k, '')) for k in order if re.search(r'^Object_|_b$|_[0-9a-f]{6}$', names[k])), sep='\n')
    wrong = places(''.join(text)); print(*wrong, sep='\n')
    import match
    test = os.path.join(ROOT, 'build', 'objects_test.cpp'); open(test, 'w').write('#include "../include/objects.h"\nint objects_test() { return sizeof(Vec4); }\n')
    o, err = match.compile_source(test); print('compiles, every size and last field in its place' if o else 'does not compile: ' + err[:3000]); return 0 if o and not wrong else 1

if __name__ == '__main__': sys.exit(main())
