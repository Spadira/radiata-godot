"""texts.py ISO FILE | ISO -rooms | ISO -find WORDS | ISO -check [PART PARTS] | ISO FILE -set PIECE LINE TEXT OUT -- everything people say and every text of the menus (docs/texts.md). FILE as in disc.py: 204, room:31, scripts:75.
-find looks through the whole disc. -check takes every text apart and puts it together again. -set writes the changed text file (not packed) to OUT; in TEXT, \\n is a new line and commands stay as they are shown, {15.0 ffff0300}. Lines of speech are centred again."""
import re, struct, sys
import disc

class Letters:
    """number of a letter <-> letter, from the lists in file 26. Wide letters are shown as plain ones"""
    def __init__(self, D):
        P = {n: d for n, k, d in disc.pieces(D.file(26))}; self.wide = P['22'] + P.get('23', b''); self.of, self.to = {}, {' ': b'\1\0'}
        for page, name in enumerate(('10', '11')):
            d = P[name]
            for j in range(len(d) // 2):
                c = d[2 * j:2 * j + 2].decode('cp932', 'replace'); u = ord(c); c = chr(u - 0xfee0) if 0xff01 <= u <= 0xff5e else "'" if c == '\u2019' else c
                n = struct.pack('<BB', j % 240 + 16, j // 240 | page << 6)
                if c not in self.to and c not in '{}\\\ufffd': self.of[n] = c; self.to[c] = n

def show(d, p, L, end):
    """one line from place p -> (text, place behind it)"""
    s = ''
    while p + 1 < end:
        a, b = d[p], d[p + 1]; n = 2 + (b >> 4) * 2 if a < 16 else 2; w = d[p:p + n]; p += n
        if a >= 16: s += L.of.get(w) or '{%s}' % w.hex()
        elif w == b'\1\0': s += ' '
        elif w == b'\n\0': s += '\n'
        elif w == b'\0\0': return s, p
        else: s += '{%d.%x%s}' % (a, b & 15, ' ' + w[2:].hex() if n > 2 else '')
    return s + '{end}', p                                    # some old files leave the end out; only the number of letters stops them

def make(s, L):
    if s.endswith('{end}'): return make(s[:-5], L)[:-2]
    out = b''
    for t in re.findall(r'\{[^}]*\}|.', s, re.S):
        if t == '\n': out += b'\n\0'
        elif t[0] != '{' or len(t) == 1:
            if t not in L.to: sys.exit('the game has no letter ' + t)
            out += L.to[t]
        elif '.' in t: m = re.match(r'\{(\d+)\.(\w)(?: (\w+))?\}', t); x = bytes.fromhex(m[3] or ''); out += bytes((int(m[1]), len(x) // 2 << 4 | int(m[2], 16))) + x
        else: out += bytes.fromhex(t[1:-1])
    return out + b'\0\0'

def count(b):
    n = p = 0
    while p < len(b): n += b[p] >= 16; p += 2 + (b[p + 1] >> 4) * 2 if b[p] < 16 else 2
    return n

def centre(s, L):
    """puts the start {4.0 x y} of each line of speech where its middle is the middle of the screen, as in the game's own texts"""
    def one(m):
        w = 0
        for t in re.findall(r'\{[^}]*\}|.', m[3].rstrip()):
            if t == ' ': w += 0xb33 * 12 >> 12
            elif t in L.to: b = L.to[t]; j = b[0] - 16 + (b[1] & 63) * 240; w += 0xb33 * (L.wide[j] if b[1] < 64 else 32) >> 12
        return '{4.0 %s%s}%s' % (struct.pack('<h', -(w >> 1)).hex(), m[2], m[3])
    return re.sub(r'\{4\.0 (\w{4})(\w{4})\}((?:(?!\{4\.0|\{15\.0|\n).)*)', one, s)

class Texts:
    """one RMF1 file. lines[i] = None or [letters, speakers, text, bytes behind it]"""
    def __init__(self, d, L):
        self.L = L; self.version, self.own, own, n, self.widths = struct.unpack_from('<5I', d, 4); at = struct.unpack_from('<%dI' % n, d, 24)
        real = sorted(x for x in at if x not in (0, 0xffffffff)); self.lines, self.order = [None] * n, sorted((i for i in range(n) if at[i] not in (0, 0xffffffff)), key=lambda i: at[i]); self.none = [x for x in at if x in (0, 0xffffffff)][:1] or [0]
        if len(set(real)) != len(real): raise ValueError('two numbers for one line')
        self.rest = d[own:] if own < len(d) else b''; self.gap = d[24 + 4 * n:real[0] if real else own]; self.jumps = False; self.wide = self.widths - own
        for k, i in enumerate(self.order):
            o = at[i]; letters, q = struct.unpack_from('<2I', d, o)
            if q > 10: raise ValueError('an old kind of file')
            end = real[k + 1] if k + 1 < len(real) else own; s, p = show(d, o + 8 + 4 * q, L, end); self.jumps |= '{15.7' in s
            self.lines[i] = [letters, [struct.unpack_from('<2H', d, o + 8 + 4 * j) for j in range(q)], s, d[p:end]]
    def build(self, changed=None):
        n = len(self.lines); at = [self.none[0]] * n; o = 24 + 4 * n + len(self.gap); body = b''
        for i in self.order:
            letters, who, s, tail = self.lines[i]; b = make(s, self.L)
            if i == changed: letters = count(b); tail = bytes(-(8 + 4 * len(who) + len(b)) % 4)
            at[i] = o + len(body); body += struct.pack('<2I', letters, len(who)) + b''.join(struct.pack('<2H', *w) for w in who) + b + tail
        own = o + len(body)
        return b'RMF1' + struct.pack('<5I', self.version, self.own, own, n, own + self.wide) + struct.pack('<%dI' % n, *at) + self.gap + body + self.rest

def texts(D, n, L):
    for at, x in disc.parts(D.file(n)):
        for name, k, d in disc.pieces(x):
            if k == 'RMF1': yield ('%d/' % at if at else '') + name, d

def where(n): return 'room %d' % (n - 206) if 206 <= n < 1206 else 'scripts %d' % (n - 2425) if n > 2425 else 'file %d' % n

def main():
    p = [x for x in sys.argv[1:] if x not in ('-find', '-check', '-set', '-rooms')]
    if len(sys.argv) < 3: sys.exit(__doc__)
    D = disc.Disc(p[0]); L = Letters(D); N = [n for n in D.numbers() if n in (186, 204) or 206 <= n < 1206 or n > 2425]
    plain = lambda s: re.sub(r'\{[^}]*\}', '', s)
    if '-check' in sys.argv:
        a, b = (int(p[1]), int(p[2])) if len(p) > 2 else (0, 1); files = lines = same = letters = jumps = own = 0; bad = []
        for n in N[a::b]:
            for name, d in texts(D, n, L):
                files += 1
                try: T = Texts(d, L); ok = T.build() == d
                except (ValueError, struct.error) as e: bad.append((n, name, str(e)[:40])); continue
                same += ok; jumps += T.jumps; own += T.own > 0
                if not ok: bad.append((n, name, 'not the same'))
                for x in T.lines:
                    if x: lines += 1; letters += x[0] == count(make(x[2], L))
        print('%d text files, %d the same after rebuilding, %d lines, %d with the right number of letters, %d files with jumps, %d with letters of their own %s' % (files, same, lines, letters, jumps, own, bad[:6]))
    elif '-rooms' in sys.argv:
        for n in N:
            for name, d in texts(D, n, L) if 206 < n < 1206 else ():
                try: x = Texts(d, L).lines[0]
                except (ValueError, IndexError): continue
                if name == '6' and x: print(n - 206, plain(x[2]).strip())
    elif '-find' in sys.argv:
        w = ' '.join(p[1:]).lower()
        for n in N:
            for name, d in texts(D, n, L):
                try: T = Texts(d, L)
                except (ValueError, struct.error): continue
                for i, x in enumerate(T.lines):
                    if x and w in plain(x[2]).replace('\n', ' ').lower(): print('%s, piece %s, line %d %s: %s' % (where(n), name, i, x[1][:1], plain(x[2]).replace('\n', ' ')))
    elif '-set' in sys.argv:
        n = disc.number(p[1]); d = dict(texts(D, n, L))[p[2]]; T = Texts(d, L); i = int(p[3]); T.lines[i][2] = centre(p[4].replace('\\n', '\n'), L); new = T.build(i)
        if T.jumps and len(new) != len(d): sys.exit('this file has jumps with places in it: the new text must be as long as the old one')
        open(p[5], 'wb').write(new); print('%d bytes, was %d' % (len(new), len(d)))
    else:
        for name, d in texts(D, disc.number(p[1]), L):
            T = Texts(d, L); print('piece %s: %d lines, version %d' % (name, len(T.lines), T.version))
            for i, x in enumerate(T.lines):
                if x: print('  %d %s %s' % (i, ' '.join('%d%s' % (a, '/%d' % b if b else '') for a, b in x[1]), x[2].replace('\n', '\\n')))

if __name__ == '__main__': main()
