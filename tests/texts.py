"""texts.py -- own texts, tested without the game: builds the engine's player_texts.cpp alone (needs Visual Studio) and gives it every line of the disc.
1. number and shown words are those of tools/text_list.py   2. an unchanged line stays as it is   3. set out anew, an unchanged line is what the game has
4. longer words, too many rows, accents: the new line is well formed, every row fits, the letters are counted right"""
import os, re, struct, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, '..', 'tools')); import text_list as TL; T = TL.T
W = os.path.join(HERE, '..', 'build'); os.makedirs(W, exist_ok=True); SRC = os.path.join(HERE, '..', '..', 'radiata-recomp', 'engine', 'ps2xRuntime', 'src', 'lib', 'player_texts.cpp')
VC = r'C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat'; EXE = os.path.join(W, 'texts.exe')
bat = os.path.join(W, 'texts.bat'); open(bat, 'w').write('@call "%s" >nul\n@cl /nologo /std:c++20 /EHsc /O2 /W3 /DTEXTS_ALONE /Fo"%s" /Fe"%s" "%s"\n' % (VC, os.path.join(W, 'texts.obj'), EXE, SRC))
if '-built' not in sys.argv:                                # texts.py PART PARTS [-built]: a part of the lines; -built = the program is there already
    r = subprocess.run(['cmd', '/c', bat], capture_output=True)
    if r.returncode: sys.exit(r.stdout.decode('cp1252', 'replace'))
D = T.disc.Disc(os.environ['RADIATA_ISO']); L = T.Letters(D); P = {n: d for n, k, d in T.disc.pieces(D.file(26))}; S = lambda b: struct.pack('<I', len(b)) + b
LONG = 'Now this is a much, much longer line than the one before, and it goes on for quite a while so that it needs more than one page to be said. Überraschung, "naïve" Señor!'
part, parts = (int(x) for x in sys.argv[1:3]) if len(sys.argv) > 2 else (0, 1); A = [x for k, x in enumerate(TL.lines(D, L)) if k % parts == part]; jobs = []
for n, name, i, s, b, q in A:
    t = TL.shown(s); jobs += [(0, b, t), (1, b, t)]; p = t.split('\n---\n'); jobs.append((0, b, '\n---\n'.join([LONG] + p[1:]) if '{15.' not in p[0] else t))
f = os.path.join(W, 'texts%d' % part); open(f + '.in', 'wb').write(S(P['10']) + S(P['22']) + S(P['11']) + S(P.get('23', b'')) + b''.join(struct.pack('<I', m) + S(b) + S(t.encode()) for m, b, t in jobs)); subprocess.run([EXE, f + '.in', f + '.out'], check=True)
d = open(f + '.out', 'rb').read(); at = 0
# the next piece of the file: four bytes length, then that many
def take():
    global at
    n, = struct.unpack_from('<I', d, at); at += 4 + n; return d[at - n:at]
# how wide a line is drawn, in points of the game: letters by the table, a blank 12, signs in braces of more than six characters take no room
def width(s): return sum(0xb33 * (12 if t == ' ' else 0 if len(t) > 6 else L.wide[L.to[t][0] - 16 + (L.to[t][1] & 63) * 240] if t in L.to and L.to[t][1] < 64 else 32) >> 12 for t in re.findall(r'\{[^}]*\}|.', s))
c = dict(lines=0, number=0, shown=0, changed=0, exact=0, near=0, other=0, refused=0, long=0, long_refused=0, bad=0); why = {}; first = {}
for k in range(0, len(jobs), 3):
    n, name, i, s, b, q = A[k // 3]; c['lines'] += 1; w = (n, name, i)
    a = [[take() for _ in range(5)] for _ in range(3)]; c['number'] += a[0][0].decode() == TL.key(b)
    if a[0][1].decode() == jobs[k][2]: c['shown'] += 1
    else: first.setdefault('shown', (w, a[0][1].decode(), jobs[k][2]))
    if a[0][2] or a[0][3]: c['changed'] += 1; first.setdefault('changed', (w, a[0][3].decode()))
    if a[1][3]: c['refused'] += 1; first.setdefault('refused', (w, a[1][3].decode(), s))
    elif a[1][2] + b'\0\0' == b: c['exact'] += 1
    else:
        x, y = T.show(a[1][2] + b'\0\0', 0, L, 1 << 30)[0], s; g = lambda s: neat(re.sub(r'\{(4\.0) \w{4}', r'{\1 x', re.sub(r'\{15\.5 \w+', '{15.5', s))); neat = lambda s: re.sub(r' +(\n|\{15\.0)', r'\1', s)
        if g(x) == g(y): c['near'] += 1
        else: c['other'] += 1; first.setdefault('other', (w, x, y))
    if jobs[k + 2][2] == jobs[k][2]: continue
    if a[2][3]: c['long_refused'] += 1; why[a[2][3].decode()[:50]] = why.get(a[2][3].decode()[:50], 0) + 1; continue
    c['long'] += 1; e = a[2][2] + b'\0\0'; x, end = T.show(e, 0, L, len(e)); ok = end == len(e) and int(a[2][4]) == T.count(e)
    if x.startswith('{15.5'):
        for p in re.split(r'(?=\{15\.5)', x):
            if p and 'Now this' in p: 
                for row in re.findall(r'\{4\.0 \w+\}((?:(?!\{4\.0|\{15\.0|\n).)*)', p): ok &= width(row) <= 490
    if not ok: c['bad'] += 1; first.setdefault('bad', (w, x))
print(c); print(why)
for k, v in first.items(): print(k, str(v)[:900])
sys.exit(c['number'] != c['lines'] or c['shown'] != c['lines'] or c['changed'] or c['bad'] or 0)
