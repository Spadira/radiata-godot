"""Finds out what the pointers of a source point to, so that named.py can name their fields.

A source knows its objects only as `S* s` or as a number. What they are follows from the descriptions: the arguments of the
function, the arguments of the functions it calls, the great objects such as Room_Object, and the fields that are known to point
to something. If `x->m74` goes to a function that wants a mover, m74 of that class is a mover everywhere. Facts are collected over
all sources first (learn), then each source is worked out with them (work). A type with contradicting facts stays without a name.
"""
import collections, re, bisect

ID = re.compile(r'[A-Za-z_]\w*')
WORDS = set('return if else while for do switch case break continue goto sizeof asm __asm__ volatile'.split())

def back_over(s, i):
    """i = just behind a closing bracket; the place of the opening one"""
    d = 0
    for k in range(i - 1, max(-1, i - 4000), -1):
        if s[k] in ')]}': d += 1
        elif s[k] in '([{':
            d -= 1
            if not d: return k
    return None

def split(s):
    """the arguments between commas at the outermost level"""
    out = []; d = 0; last = 0
    for k, c in enumerate(s):
        if c in '([{': d += 1
        elif c in ')]}': d -= 1
        elif c == ',' and not d: out.append((last, k)); last = k + 1
    return out + [(last, len(s))]

SIZE = {'char': 1, 'bool': 1, 'u8': 1, 's8': 1, 'short': 2, 'u16': 2, 's16': 2, 'int': 4, 'unsigned': 4, 'float': 4, 'u32': 4, 's32': 4, 'long': 8, 'u64': 8, 's64': 8, '__int128': 16, 'u128': 16}

class Struct:
    def __init__(self, name, base, start, end): self.name, self.base, self.start, self.end, self.fields = name, base, start, end, {}; self.real = {}       # real: offsets by the sizes, as far as they are certain

class Source:
    def __init__(self, safe, functions, close):
        safe = safe.replace('operator()', 'operator__')                     # as long as before; now its argument is found like any other
        self.s = safe; self.close = close; self.gives = collections.defaultdict(set); self.structs = {}; self.alias = {}; twice = set()
        for m in re.finditer(r'\b(?:struct|class)\s*(\w*)\s*(?::\s*(?:public\s+|virtual\s+)*(\w+(?:<[^<>]*>)?)[^{};()]*)?\{', safe):
            e = close(safe, m.end() - 1)
            if e is None: continue
            t = re.match(r'(?:\s*__attribute__\s*\(\(.*?\)\)\s*\)?)?\s*(\w+)\s*;', safe[e + 1:e + 90]) if re.search(r'typedef\s*$', safe[max(0, m.start() - 12):m.start()]) else None
            name = m[1] or (t[1] if t else '')
            if not name: continue
            if name in self.structs: twice.add(name)
            self.structs[name] = Struct(name, m[2], m.end(), e)
            if t and t[1] != name: self.alias[t[1]] = name
        for m in re.finditer(r'\btypedef\s+(?:struct\s+)?(\w+(?:<[^<>]*>)?)\s+(\w+)\s*;', safe): self.alias.setdefault(m[2], m[1])
        for n in twice: del self.structs[n]
        self.twice = twice
        for st in self.structs.values():
            body = list(safe[st.start:st.end]); d = 0
            for m in re.finditer(r'\b(?:union|struct)\s*\{', safe[st.start:st.end]):
                e = close(safe, st.start + m.end() - 1)
                if e is None: continue
                n = re.match(r'\s*(\**)\s*(\w+)\s*((?:\[[^\]]*\])*)\s*;', safe[e + 1:e + 60])
                if n: st.fields[n[2]] = ('?', len(n[1]) + n[3].count('['), e + 1 + n.start(2))
                elif re.match(r'\s*;', safe[e + 1:e + 20]):             # without a name: its fields belong to the outer one
                    for k in range(m.start(), m.end()): body[k] = ' '
                    body[e - st.start] = ' '
            for k, c in enumerate(body):
                if c == '{': d += 1
                if d and c != '\n': body[k] = ' '
                if c == '}':
                    d -= 1
                    if not d: body[k] = ';'
            body = ''.join(body)
            body = re.sub(r'\*\s*volatile\b', lambda m: '*' + ' ' * (len(m[0]) - 1), body)
            body = re.sub(r'\(\*(\w+)\)(?=\s*\[)', lambda m: ' *' + m[1] + ' ', body)          # a pointer to rows
            at = None if st.base or re.search(r'\bvirtual\b', body) else 0
            for m in re.finditer(r'[^;]+', body):
                q = m[0]
                if '{' in safe[st.start + m.start():st.start + m.end()] or '__attribute__' in q: at = None
                h = re.match(r'\s*(?:(?:const|volatile|mutable|struct|union|class|unsigned|signed|public|private|protected|:)\s*)*([\w:]+(?:<[^<>]*>)?)\s*', q)
                if h and h.end() == len(q.rstrip()) and h.end(1) == len(q.rstrip()) and h.start(1) > len(q) - len(q.lstrip()): h = re.match(r'\s*(\w+)\s+', q)
                elif h and re.match(r'\s*[,:\[]', q[h.end():]): h = re.match(r'\s*(?:const\s+|volatile\s+)*(\w+)\s+', q)
                if not h or '(' in re.sub(r'__attribute__\s*\(\(.*?\)\)', '', q):
                    if q.strip(): at = None
                    continue
                for i, j in split(q[h.end():]) if h.end() < len(q) else []:
                    f = re.match(r'\s*(\**)\s*(\w+)\s*((?:\[[^\]]*\])*)', q[h.end():][i:j])
                    if not f: at = None; continue
                    st.fields[f[2]] = (h[1], len(f[1]) + f[3].count('['), st.start + m.start() + h.end() + i + f.start(2))
                    n = 4 if f[1] else SIZE.get(h[1]); rest = q[h.end():][i:j][f.end():].strip(); k = 1
                    for x in re.findall(r'\[([^\]]*)\]', f[3]):
                        k = k * int(eval(x, {'__builtins__': {}})) if k and re.fullmatch(r'[0-9a-fxA-F+\-* ()]+', x) else None
                    if at is None or not n or k is None or rest: at = None; continue
                    at = (at + n - 1) // n * n; 
                    if re.fullmatch(r'm[0-9a-f]+', f[2]) and at > int(f[2][1:], 16): st.real[f[2]] = at      # a larger name counts from the object around it
                    at += n * k
        self.vars = []                       # (start, end, name, type, stars, place, from the head of a function)
        self.bodies = []                     # (start, end, address or None, [parameter names])
        self.returns = {}
        self.inside = sorted((x.start, x.end, x.name) for x in self.structs.values())
        renamed = dict(re.findall(r'(?m)^#define (\w+) f_([0-9a-f]{8})\s*$', safe))      # the source has a name of its own for the function
        methods = {int(m.start()): m[1] for m in re.finditer(r'//@[^\n]*= f_([0-9a-f]{8})', safe)}
        for m in re.finditer(r'\b([\w~]+)\s*\(', safe):
            if m[1] in WORDS or m[1] == '__attribute__': continue
            e = close(safe, m.end() - 1)
            if e is None: continue
            t = re.match(r'\s*(?:const\s*)?(?::[^{};]*)?\{', safe[e + 1:e + 400]); before = safe[max(0, m.start() - 80):m.start()]
            head = re.search(r'(?:^|[;{}\n(])\s*(?:(?:extern|static|inline|const|struct|unsigned|virtual|"C"|" ")\s*)*(\w+)\s*(\**)\s*(?:\w+::)?$', before)
            if head and head[1] not in WORDS: self.returns[m[1]] = (head[1], len(head[2])); self.gives[m[1]].add(self.returns[m[1]])
            if not t: continue
            b = e + t.end(); z = close(safe, b)
            if z is None: continue
            a = re.fullmatch(r'f_([0-9a-f]{8})', m[1]); address = a[1] if a else renamed.get(m[1]); params = []
            own = re.search(r'(\w+)::~?$', safe[max(0, m.start() - 60):m.start()]); down = safe[m.start() - 1] == '~'
            if own:
                near = [x for p, x in methods.items() if p < m.start()]
                kind = '__dt' if down or m[1][0] == '~' else '__ct' if m[1] == own[1] else m[1]; said = re.search(r'//@ %s__%d%sF\S* = f_([0-9a-f]{8})' % (kind, len(own[1]), own[1]), safe)
                address = said[1] if said else near[-1] if near else None; self.vars.append((b, z, 'this', own[1], 1, b, False)); params.append('this')
            for i, j in split(safe[m.end():e]):
                h = re.search(r'(\w+)(?:<[^<>]*>)?\s*([*&]*)\s*(\w+)\s*((?:\[[^\]]*\])*)\s*$', safe[m.end() + i:m.end() + j])
                if h and h[2].count('*') + bool(h[4]) + 1: self.vars.append((b, z, h[3], h[1], h[2].count('*') + h[4].count('['), b, True)); params.append(h[3])
                elif safe[m.end() + i:m.end() + j].strip() not in ('', 'void', '...'): params.append(None)
            self.bodies.append((b, z, address, params))
        for a, b, name in self.inside: self.vars.append((a, b, 'this', name, 1, a, False))
        spans = [(b[0], b[1]) for b in self.bodies]; names = set(self.structs) | set(self.alias) | set(re.findall(r'\bVCLASS(?:AT)?\(\s*(\w+)', safe)) - {''}
        if True:                                                  # also what is declared as nothing but a thing with a class table
            for m in re.finditer(r'(?<![\w.>:~])(' + '|'.join(['VObjV?(?:At<[^<>]*>)?'] + list(map(re.escape, sorted(names)))) + r')(?!\w)\s*(\**)\s*(\w+)\s*(?=[=;,)\[(:])', safe):
                if any(a <= m.start() < b for a, b, _ in self.inside) and not any(a <= m.start() < b for a, b in spans): continue
                hold = [x for x in spans if x[0] <= m.start() < x[1]]; a, b = min(hold, key=lambda x: x[1] - x[0]) if hold else (0, len(safe))
                self.vars.append((a, b, m[3], m[1], len(m[2]) + (safe[m.end():m.end() + 1] == '['), m.start(), False)); k = m.end(); d = 0
                while k < len(safe) and safe[k] != ';' and d >= 0:                  # further names of the same declaration
                    c = safe[k]; d += c in '([{'; d -= c in ')]}'
                    if c == ',' and d == 0:
                        g = re.match(r',\s*(\**)\s*(\w+)\s*(?=[=;,\[])(\[)?', safe[k:k + 80])
                        if not g: break
                        self.vars.append((a, b, g[2], m[1], len(g[1]) + bool(g[3]), k, False))
                    k += 1
        for q in re.finditer(r'(?m)^[ \t]*#[ \t]*define[ \t]+(\w+)\(\s*(\w+)\s*,\s*(\w+)[^()]*\)((?:.*\\\n)*.*)', safe):      # NEW(Hair, x, 0x26): a macro that declares x
            if not re.search(r'\b%s\s*\*\s*%s\s*[=;]' % (q[2], q[3]), q[4]): continue
            for m in re.finditer(r'(?<!\w)' + q[1] + r'\(\s*(\w+)\s*(,)\s*(\w+)', safe):
                hold = [x for x in spans if x[0] <= m.start() < x[1]]
                if hold and m[1] in names: a, b = min(hold, key=lambda x: x[1] - x[0]); self.vars.append((a, b, m[3], m[1], 1, m.start(2), False))
        for m in re.finditer(r'(?m)(?<![\w.>])(?:int|unsigned|char|void|float|short|long|u8|u32|s32|bool)\s*(\**)\s*(?!(?:int|char|short|long|unsigned|float)\b)(\w+)\s*(?=[=;,\[])', safe):
            hold = [x for x in spans if x[0] <= m.start() < x[1]]
            if not hold: continue
            a, b = min(hold, key=lambda x: x[1] - x[0]); self.vars.append((a, b, m[2], None, 0, m.start(), False)); k = m.end(); d = 0
            while k < len(safe) and safe[k] != ';' and d >= 0:
                c = safe[k]; d += c in '([{'; d -= c in ')]}'
                if c == ',' and d == 0:
                    g = re.match(r',\s*(\**)\s*(\w+)\s*(?=[=;,\[])', safe[k:k + 80])
                    if not g: break
                    self.vars.append((a, b, g[2], None, 0, k, False))
                k += 1
        # What the two searches above miss: u64* p, __int128 t, union U u, V v(1.0f), int n(3). In docs/locals.txt they are counted after the others.
        self.late = set(); have = {v[5] for v in self.vars}; seen = {(v[0], v[1], v[2]) for v in self.vars}
        kinds = names | set(re.findall(r'\bunion\s+(\w+)\s*\{', safe)) | set(re.findall(r'\btypedef\b[^;{}]*?(\w+)\s*;', safe)) | {'int', 'unsigned', 'char', 'void', 'float', 'double', 'short', 'long', 'bool', 'size_t', '__int128'} | {a + b for a in 'us' for b in ('8', '16', '32', '64', '128')}
        for m in re.finditer(r'\btypedef\s+(?:union|struct)\s*\w*\s*\{', safe):
            e = close(safe, m.end() - 1); t = e and re.match(r'\s*(\w+)\s*;', safe[e + 1:e + 60])
            if t: kinds.add(t[1])
        for b, z in sorted(set(spans)):
            for m in re.finditer(r'(?<![\w.>~:])(\w+)\s*([*&]*)\s*\b([a-z]\w*)\s*(?=[=;,\[(])', safe[b:z]):
                if m[1] not in kinds or m[3] in kinds or m[3] in WORDS or min((x for x in spans if x[0] <= b + m.start() < x[1]), key=lambda x: x[1] - x[0]) != (b, z): continue
                k = b + m.start(); l = [(k, m[2], m[3], b + m.end())]; e = b + m.end(); d = 0
                while e < z and safe[e] != ';' and d >= 0:
                    c = safe[e]; d += c in '([{'; d -= c in ')]}'
                    if c == ',' and d == 0:
                        g = re.match(r',\s*([*&]*)\s*(\w+)\s*(?=[=;,\[(])', safe[e:e + 80])
                        if not g: break
                        l.append((e, g[1], g[2], e + g.end()))
                    e += 1
                for at, stars, name, end in l:
                    if safe[end] == '(':                                # a value in brackets, not the arguments of a function declared here
                        q = close(safe, end); inner = safe[end + 1:q].strip() if q else ''
                        if not q or not inner or re.match(r'(?:const\s+|struct\s+)*(\w+)\b\s*(?:[*&,]|$|\w)', inner) and re.match(r'(?:const\s+|struct\s+)*(\w+)', inner)[1] in kinds: continue
                    if at in have or any(abs(at - h) < 12 and (b, z, name) in seen for h in have if abs(at - h) < 12): continue
                    v = (b, z, name, m[1] if m[1] in names else None, len(stars.replace('&', '')) + (safe[end] == '['), at, False); self.vars.append(v); self.late.add(v)
        blocks = []; open_ = []                                  # a variable holds in the block it is declared in
        for k, c in enumerate(safe):
            if c == '{': open_.append(k)
            elif c == '}' and open_: blocks.append((open_.pop() + 1, k))
        blocks.sort(); starts = [x[0] for x in blocks]
        def narrow(v):
            if v[6] or v[2] == 'this' or not any(v[:2] == x for x in spans): return v
            i = bisect.bisect_right(starts, v[5]) - 1
            while i >= 0 and blocks[i][1] <= v[5]: i -= 1
            return blocks[i] + v[2:] if i >= 0 and v[0] <= blocks[i][0] and blocks[i][1] <= v[1] else v
        self.late = {narrow(v) for v in self.late}; self.vars = [narrow(v) for v in self.vars]
        self.by_name = collections.defaultdict(list)
        for v in self.vars: self.by_name[v[2]].append(v)

    def variable(self, name, at):
        """the declaration that holds for a name at this place: the innermost, there the last one before it"""
        best = None
        for v in self.by_name.get(name, ()):
            if v[0] <= at < v[1] and v[5] <= at and (best is None or (v[1] - v[0], -v[5]) < (best[1] - best[0], -best[5])): best = v
        if best is None:                                          # in a macro: when all of that name are alike
            all_ = self.by_name.get(name, ())
            if all_ and len({x[3:5] for x in all_}) == 1 and not any(a <= at < b and self.member(c, name) for a, b, c in self.inside): return all_[0]
        return best

    def member(self, name, f):
        """whether a structure (or what it is built on) declares something of this name"""
        st = self.struct(name)
        while st:
            if re.search(r'\b%s\b\s*(?:\[[^\]]*\])*\s*[;,]' % re.escape(f), self.s[st.start:st.end]): return True
            st = self.struct(st.base) if st.base else None
        return False

    def struct(self, name):
        for _ in range(5):
            if name in self.structs: return self.structs[name]
            if name not in self.alias: return None
            name = self.alias[name]

    def field(self, name, f):
        """(struct that has it, type, stars, place) of a field, looked for in the base types too"""
        st = self.struct(name)
        for _ in range(8):
            if st is None: return None
            if f in st.fields: return (st.name,) + st.fields[f]
            st = self.struct(st.base) if st.base else None

    def start(self, i):
        """i = behind an expression such as a->m4[2].m8 or f(x) or ((S*)a): the place where it begins"""
        s = self.s
        while True:
            while i > 0 and s[i - 1].isspace(): i -= 1
            if i and s[i - 1] in ')]':
                j = back_over(s, i)
                if j is None: return None
                was = s[i - 1]; i = j
                if was == ']': continue
                k = i
                while k > 0 and (s[k - 1].isalnum() or s[k - 1] == '_'): k -= 1
                if k == i or s[k:i] in WORDS: return i
                i = k
            else:
                k = i
                while k > 0 and (s[k - 1].isalnum() or s[k - 1] == '_'): k -= 1
                if k == i: return None
                i = k
            k = i
            while k > 0 and s[k - 1].isspace(): k -= 1
            if s[k - 2:k] == '->': i = k - 2
            elif s[k - 1:k] == '.': i = k - 1
            else: return i

    def type(self, a, b, deep=0):
        """(type, stars) of the expression between a and b, None when it is not clear"""
        s = self.s
        while a < b and s[a].isspace(): a += 1
        while b > a and s[b - 1].isspace(): b -= 1
        if a >= b or deep > 12: return None
        if s[a] == '&': t = self.type(a + 1, b, deep + 1); return t and (t[0], t[1] + 1)
        if s[a] == '*': t = self.type(a + 1, b, deep + 1); return t and (t[0], t[1] - 1)
        if s[a] == '(':
            e = self.close(s, a)
            if e is None: return None
            c = re.fullmatch(r'\(\s*(?:const\s+|struct\s+)*(\w+)(?:<[^<>]*>)?\s*(\**)\s*\)', s[a:e + 1])
            if c and e + 1 < b and (c[2] or c[1] in ('int', 'unsigned', 'char')) and re.match(r'\s*[\w(&*]', s[e + 1:b]): return (c[1], len(c[2])) if c[2] else self.type(e + 1, b, deep + 1)
            if e == b - 1: return self.type(a + 1, b - 1, deep + 1)
        x = self.start(b)
        if x != a: return None
        if s[b - 1] == ']':
            j = back_over(s, b); t = self.type(a, j, deep + 1); return t and (t[0], t[1] - 1)
        if s[b - 1] == ')':
            j = back_over(s, b); w = re.search(r'(\w+)\s*$', s[a:j])
            if w and w.start() and re.search(r'(?:->|\.)\s*$', s[a:a + w.start()]): return next(iter(self.gives[w[1]])) if len(self.gives.get(w[1], ())) == 1 else None      # list.At(i): a method written out in this source
            return self.returns.get(w[1]) if w and w.start() == 0 else None
        w = re.search(r'\w+$', s[a:b])
        if not w: return None
        k = a + w.start()
        while k > a and s[k - 1].isspace(): k -= 1
        if k > a:
            if s[k - 2:k] == '->': t = self.type(a, k - 2, deep + 1); n = 1
            elif s[k - 1] == '.': t = self.type(a, k - 1, deep + 1); n = 0
            else: return None
            f = self.field(t[0], w[0]) if t and t[1] == n else None
            return f and (f[1], f[2])
        v = self.variable(w[0], a)
        return (v[3], v[4]) if v and v[3] else None

WEAK = set()                        # tables that say something about a structure only when nothing else does (set by named.py)
PLACE = {}                          # table -> where in the object it stands (docs/classes.txt)
ABOVE = {}                          # class: the tables of the classes it is built on, from docs/classes.txt (set by named.py)
def above(L):
    """the classes of a list and everything they are built on"""
    out = list(L)
    for key, low in L: out += [(x, 0) for x in ABOVE.get(key, ()) if (x, 0) not in out]
    return out

class Facts:
    """what is known over all sources: which class a field, a global object and the result of a function points to"""
    def __init__(self): self.points = collections.defaultdict(collections.Counter); self.globals = collections.defaultdict(collections.Counter); self.results = collections.defaultdict(collections.Counter)
    def best(self, table, key):
        c = table.get(key)
        return agree(c) if c else None

def agree(votes):
    """the class all votes fit to: the nearest one of a family, or one with nine tenths of the votes"""
    keys = sorted(votes, key=lambda k: -len(k))
    top = keys[0]; have = {k for k, _ in top}
    if all(k[0][0] in have for k in keys): return top
    n = sum(votes.values()); big = max(votes, key=votes.get)
    return big if votes[big] >= .9 * n and votes[big] >= 5 else None

class Work:
    """one source with the facts: self.of_type and self.of_var tell the classes"""
    def __init__(self, src, facts, class_of, functions, prog, tables, inside=None, told=None):
        self.told = {name: told[address, name] for _, _, address, _ in src.bodies for name in src.structs if (address, name) in told} if told else {}      # said in docs/objects.txt: `# @ 001bb940 struct L | same: ...`
        here = {b[2] for b in src.bodies}; self.told_vars = {k[1][4:]: L for k, L in (told or {}).items() if k[0] in here and k[1][:4] == 'var '}      # `# @ 20387fe0 var p | same: 8d`
        self.inside = inside or {}; self.src, self.facts, self.class_of, self.functions, self.prog, self.tables = src, facts, class_of, functions, prog, tables
        self.types = collections.defaultdict(collections.Counter); self.varv = collections.defaultdict(collections.Counter); self.own = collections.defaultdict(collections.Counter); self.direct = collections.defaultdict(collections.Counter); self.open = set(); self.params = {}
        self.new = []; self.started = False                       # facts found here
        s = src.s; self.by_name = {}
        for name in src.structs:                                  # the generated destructors carry the table in the name of the type
            m = re.search(r'_00([0-9a-f]{6})$', name)
            if m and m[1] in tables and self.at_head(name, m[1]):
                if m[1] in WEAK: self.by_name[name] = tables[m[1]]
                else: self.types[name][tables[m[1]]] += 5
        for m in re.finditer(r'//@ __[cd]t__\d+(\w+?)Fv = f_([0-9a-f]{8})', s):      # a constructor by itself: its description says what it makes
            q = re.match(r'\(([^(),]+)\)', functions[m[2]][2]) if m[2] in functions and m[1] in src.structs else None
            L = class_of(functions[m[2]][0], q[1].strip(), True, m[2]) if q else None
            if L and not self.types.get(m[1]) and m[1] not in self.by_name: self.by_name[m[1]] = tuple(L)
        for b, z, address, params in src.bodies:
            words = self.words(address, len(params))
            for i, p in enumerate(params):
                L = class_of(functions[address][0], words[i], i == 0, address) if words and p else None
                v = src.variable(p, b) if p else None
                if not L or not v: continue
                self.params[v] = tuple(L); self.vote(v, tuple(L)); st = src.struct(v[3]) if v[3] and v[4] == 1 else None
                if st: self.own[st.name][tuple(L)] += 1; self.direct[st.name][tuple(L)] += 1
        self.calls = []
        for m in re.finditer(r'\bf_([0-9a-f]{8})\s*\(', s):
            e = src.close(s, m.end() - 1)
            if e is None or re.match(r'\s*(?:const\s*)?\{', s[e + 1:e + 20]): continue
            a = self.address(m[1]); parts = split(s[m.end():e]) if s[m.end():e].strip() else []; words = self.words(a, len(parts))
            if not words: continue
            for i, (x, y) in enumerate(parts):
                L = class_of(functions[a][0], words[i], i == 0, a)
                if L: self.calls.append((m.end() + x, m.end() + y, tuple(L)))
        self.sets = []
        for m in re.finditer(r'(?<![\w.>])(\w+)\s*=(?!=)\s*', s):
            b = m.end(); d = 0; k = b
            while k < len(s) and s[k] not in ';':
                if s[k] in '([{': d += 1
                elif s[k] in ')]}': d -= 1
                if d < 0 or s[k] == ',' and d == 0: break
                k += 1
            self.sets.append((m[1], m.start(1), b, k))
        self.back = []
        for b, z, address, _ in src.bodies:
            if address: self.back += [(address, b + m.end(), b + m.end(1)) for m in re.finditer(r'\breturn\b\s*(?=([^;]*);)', s[b:z])]
        for _ in range(4):
            if not self.round(): break

    def address(self, a):
        own = self.prog + a[1:]
        if self.prog != '0' and own in self.functions: return own
        if a in self.functions: return a
        l = [p + a[1:] for p in '12' if p + a[1:] in self.functions] if self.prog == '0' else []
        return l[0] if len(l) == 1 else None                      # called from the part that is always loaded, there only in the fight or the title
    def at_head(self, name, table):
        """whether a generated class IS the class of its table, or only has such an object inside: `char pad[0x408]` puts the table at +408"""
        st = self.src.structs[name]; text = self.src.s[st.start:st.end]
        while st.base in self.src.structs: st = self.src.structs[st.base]; text += self.src.s[st.start:st.end]
        m = re.search(r'^\s*char pad\[(0x[0-9a-f]+|\d+)\]', self.src.s[st.start:st.end])
        if not m and re.search(r'\b[amp][0-9a-f]+\b', text): return True      # one written by hand, with its fields
        return PLACE.get(table) is None or PLACE[table] == (int(m[1], 0) if m else 0)

    def words(self, address, n):
        if not address or address not in self.functions: return None
        q = re.match(r'\(([^()]*)\)', self.functions[address][2]); w = [x.strip() for x in q[1].split(',')] if q else []
        return w if len(w) == n else None

    def vote(self, v, L):
        """a fact about a variable is one about its type too"""
        done = self.varv[v][L] == 0; self.varv[v][L] += 1
        if v[3] and v[4] == 1:
            st = self.src.struct(v[3])
            if st: self.types[st.name][L] += 1
        return done
    def of_type(self, name):
        st = self.src.struct(name)
        if not st: return None
        if st.name in self.told: return self.told[st.name] or None
        return self.own.get(st.name) and agree(self.own[st.name]) or (agree(self.types[st.name]) if self.types.get(st.name) else None) or self.by_name.get(st.name)      # what the function's own description says comes first
    def of_var(self, v):
        if v[2] in self.told_vars: return self.told_vars[v[2]] or None
        if v in self.params: return self.params[v]
        if v in self.open: return None
        if v[3] and v[4] == 1:
            L = self.of_type(v[3])
            if L: return L
        return agree(self.varv[v]) if self.varv.get(v) else None

    def inner(self, a, b):
        """(class, offset) when the expression is a field of a known object"""
        s = self.src.s; step = 0
        if s[b - 1:b] == ']':                                     # one of a row of pointers: x->me8[i] counts as the first one, x->me8[2] as +f0
            j = back_over(s, b); t = self.src.type(a, b)
            if t and t[1] == 1: 
                n = s[j + 1:b - 1].strip(); known = re.fullmatch(r'0x[0-9a-f]+|\d+', n); step = 4 * int(n, 0) if known else 0; b = j
                L = None if known else self.inner(a, b)
                if L and self.point(L[0], L[1] + 4) not in (None, self.point(*L)): return None      # different things in one row
        m = re.search(r'(?:->|\.)\s*m([0-9a-f]+)\s*$', s[a:b])
        if m:
            L = self.of(a, a + m.start(), s[a + m.start()] == '.')
            if not L: return None
            t = self.src.type(a, a + m.start()); o = self.src.field(t[0], 'm' + m[1]) if t else None
            return L, step + (self.src.structs[o[0]].real.get('m' + m[1], int(m[1], 16)) if o else int(m[1], 16))
        m = re.match(r'FIELD\(', s[a:b])
        if m and self.src.close(s, a + 5) == b - 1:
            p = split(s[a + 6:b - 1])
            if len(p) == 3 and re.fullmatch(r'\s*(0x[0-9a-f]+|\d+)\s*', s[a + 6 + p[2][0]:a + 6 + p[2][1]]):
                L = self.of(a + 6 + p[1][0], a + 6 + p[1][1])
                return (L, int(s[a + 6 + p[2][0]:a + 6 + p[2][1]].strip(), 0)) if L else None

    def strip(self, a, b):
        s = self.src.s
        while True:
            while a < b and s[a].isspace(): a += 1
            while b > a and s[b - 1].isspace(): b -= 1
            if a < b and s[a] == '(':
                e = self.src.close(s, a)
                if e == b - 1: a += 1; b -= 1; continue
                if e and e < b and re.fullmatch(r'\(\s*(?:const\s+|struct\s+)*[A-Za-z_]\w*(?:<[^<>]*>)?\s*(\*|)\s*\)', s[a:e + 1]) and re.match(r'\s*[\w(&*]', s[e + 1:b]): a = e + 1; continue
            return a, b

    def of(self, a, b, whole=False):
        """the class of the object an expression points to; whole = the expression is the object itself"""
        s = self.src.s; t = self.src.type(a, b) if self.told else None; st = self.src.struct(t[0]) if t and t[1] == (0 if whole else 1) else None
        if st and st.name in self.told: return self.told[st.name] or None       # a cast to a structure that is explained
        a, b = self.strip(a, b)
        if a >= b: return None
        c = re.match(r'new\s*(?:\(\s*\w+\s*\)\s*)?(\w+)\s*(?:\(|$)', s[a:b])
        if c: return self.of_type(c[1])
        i = self.part(a, b, whole)
        if i:
            for key, low in above(i[0]):
                if (key, i[1]) in self.inside: return self.inside[key, i[1]]
        if s[a] == '&' and not whole: return self.of(a + 1, b, True)
        g = re.fullmatch(r'D_([0-9a-f]{8})', s[a:b])
        if g: return self.facts.best(self.facts.globals, ('&' if whole else '') + g[1])
        t = self.src.type(a, b)
        if t and t[1] == (0 if whole else 1):
            L = self.of_type(t[0])
            if L: return L
        if whole: return None
        v = self.src.variable(s[a:b], a) if ID.fullmatch(s[a:b]) else None
        if v: return self.of_var(v)
        i = self.inner(a, b)
        if i: return self.point(*i)
        if s[b - 1] == ')':                                       # what a method gives back
            j = back_over(s, b); m = re.search(r'->\s*v(\d+)\s*$', s[a:j]); L = self.of(a, a + m.start()) if m else None
            for key, _ in above(L or ()):
                if ('v', key, int(m[1])) in self.inside: return self.inside['v', key, int(m[1])]
        c = re.match(r'f_([0-9a-f]{8})\s*\(', s[a:b])
        if c and self.src.close(s, a + c.end() - 1) == b - 1:
            n = re.search(r'[,(]\s*(0x[0-9a-f]+|\d+)\s*\)$', s[a:b])      # the part with this number
            if n and ('n', self.address(c[1]), int(n[1], 0)) in self.inside: return self.inside['n', self.address(c[1]), int(n[1], 0)]
            return self.facts.best(self.facts.results, self.address(c[1]))

    def part(self, a, b, whole=False):
        """(class, offset) for the address of something inside a known object: x + 0xd0, &x->md0"""
        s = self.src.s; a, b = self.strip(a, b)
        if whole or s[a:a + 1] == '&': return self.inner(a + (not whole), b)
        m = re.search(r'\+\s*(0x[0-9a-f]+|\d+)\s*$', s[a:b])
        if not m or s[a:a + m.start()].count('(') != s[a:a + m.start()].count(')'): return None
        x, y = self.strip(a, a + m.start()); t = self.src.type(a, a + m.start())
        if t and t[1] and t[0] != 'char' and not re.search(r'\((?:int|unsigned|char\s*\*)\)\s*$', s[max(0, a - 20):a]): return None       # counted in objects, not in bytes
        if re.search(r'[-+*/]\s', re.sub(r'\([^()]*\)|->', '', s[x:y])): return None
        L = self.of(x, y)
        return (L, int(m[1], 0)) if L else None

    def point(self, L, off):
        for key, low in above(L):
            if off >= low:
                x = self.facts.best(self.facts.points, (key, off))
                if x: return x

    def round(self):
        src = self.src; s = src.s; more = 0; self.new = []; first = not self.started; self.started = True
        def take(a, b, L):
            nonlocal more
            a, b = self.strip(a, b)
            if a >= b: return
            if s[a] == '&': 
                t = src.type(a + 1, b)
                if t and t[1] == 0 and src.struct(t[0]): n = src.struct(t[0]).name; more += not self.types[n][L]; self.types[n][L] += 1
                g = re.fullmatch(r'&\s*D_([0-9a-f]{8})', s[a:b])
                if g: self.new.append(('globals', '&' + g[1], L))
                return
            g = re.fullmatch(r'D_([0-9a-f]{8})', s[a:b])
            if g: self.new.append(('globals', g[1], L))
            v = src.variable(s[a:b], a) if ID.fullmatch(s[a:b]) else None
            if v:
                st = src.struct(v[3]) if v[3] and v[4] == 1 else None
                if st and first: self.direct[st.name][L] += 1
                more += self.vote(v, L); return
            t = src.type(a, b)
            if t and t[1] == 1 and src.struct(t[0]): n = src.struct(t[0]).name; more += not self.types[n][L]; self.types[n][L] += 1; self.direct[n][L] += first
            i = self.inner(a, b)
            if i: self.new.append(('points', (i[0][0][0], i[1]), L))
        for a, b, L in self.calls: take(a, b, L)
        clear = collections.defaultdict(list)
        for name, at, a, b in self.sets:
            v = src.variable(name, at)
            if not v or v in self.params: continue
            x, y = self.strip(a, b)
            if re.fullmatch(r'0|0x0|false', s[x:y]): continue
            L = self.of(a, b); clear[v].append(L)
            if L: more += self.vote(v, L)
        for v, l in clear.items():          # a number, or a type made for one variable, may hold other things in turn
            loose = not v[3] or re.fullmatch(r'S_[0-9a-f]{8}_\w+', v[3])
            if loose and len(l) > 1 and any(x is None for x in l): self.open.add(v)
            else: self.open.discard(v)
        for st in src.structs.values():
            L = self.of_type(st.name)
            if not L: continue
            for f, (t, stars, _) in st.fields.items():
                m = re.fullmatch(r'm([0-9a-f]+)', f); o = src.struct(t)
                if not m or not o or stars > 1: continue
                if stars == 1:
                    x = self.point(L, st.real.get(f, int(m[1], 16)))
                    if x and not self.types[o.name][x]: self.types[o.name][x] += 1; more += 1
                    y = agree(self.direct[o.name]) if self.direct.get(o.name) else None       # not what was itself concluded from this field
                    if y: self.new.append(('points', (L[0][0], st.real.get(f, int(m[1], 16))), y))
        for address, a, b in self.back:
            L = self.of(a, b)
            if L: self.new.append(('results', address, L))
        return more
