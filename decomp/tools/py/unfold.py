"""Unfold functions that stand on one line, or whose lines are not indented: one statement per line, blocks indented.

    python tools/py/unfold.py [--write] [FILE ...]      without FILE: everything under src/ and equivalent/

Only white space changes: the result is compared with the source without white space before anything is written, and
the compiler does not see lines, so the machine code stays the same. Functions that are laid out already are left alone.
"""
import re, subprocess, sys

WIDE = 116
TOKEN = re.compile(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|/\*.*?\*/|//[^\n]*', re.S)

def bare(text):
    """the code without any white space outside strings; between two words one blank stays"""
    out = []; last = 0
    for m in list(TOKEN.finditer(text)) + [None]:
        part = text[last:m.start() if m else len(text)]
        out.append(re.sub(r'(?<!\w)\s+|\s+(?!\w)', '', ' '.join(part.split()) if not part[:1].isspace() else ' ' + ' '.join(part.split())))
        if m:
            t = m[0]; out.append(' '.join(t.split()) if t[0] == '/' else t); last = m.end()
    return re.sub(r'\s+', '', ''.join(out)), len(re.findall(r'\w+', ' '.join(out)))

def words(text):
    text = TOKEN.sub(lambda m: ' ' if m[0][0] == '/' else m[0], text)
    return re.findall(r'\w+|[^\w\s]', text)

def blank(text):
    f = lambda m: m[0][0] + re.sub(r'[^\n]', ' ', m[0][1:-1]) + m[0][-1] if m[0][0] in '"\'' else re.sub(r'[^\n]', ' ', m[0])
    text = TOKEN.sub(f, text)
    return re.sub(r'(?m)^[ \t]*#[^\n]*(?:\\\n[^\n]*)*', lambda m: re.sub(r'[^\n]', ' ', m[0]), text)

def close(text, i):
    pair = {'(': ')', '{': '}', '[': ']'}; o = text[i]; c = pair[o]; d = 0
    for k in range(i, len(text)):
        if text[k] == o: d += 1
        elif text[k] == c:
            d -= 1
            if not d: return k
    return None

def wrap(line, pad):
    """break a line that is too long behind a comma or before an operator, outside strings"""
    out = []; rest = line; first = True
    while len(pad) + len(rest) + (0 if first else 8) > WIDE:
        room = WIDE - len(pad) - (0 if first else 8); safe = blank(rest); best = 0
        for m in re.finditer(r', |; | (?=(?:&&|\|\||[-+*/|&?:<>=]=?|<<|>>) )', safe[:room + 1]):
            if m.start() > 20: best = m.end()
        if not best or '//' in rest[:best]: break
        out.append(pad + ('' if first else ' ' * 8) + rest[:best].rstrip()); rest = rest[best:].lstrip(); first = False
    return out + [pad + ('' if first else ' ' * 8) + rest]

ASM = re.compile(r'\b(?:asm|__asm__|__asm)\s*(?:volatile\s*)?\{')
def asm_lines(text):
    safe = blank(text); return [[x.strip() for x in text[m.end():close(safe, m.end() - 1)].split('\n') if x.strip()] for m in ASM.finditer(safe)]

DECL = re.compile(r'(?:(?:const|unsigned|signed|struct|volatile|register) )*\w+\s*\**\s*\w+(?:\[\w+\])*;$')
def lay_out(body):
    """body = '{' ... '}' of a function -> the same, laid out"""
    safe = blank(body); lines = []; cur = ''; stack = []; i = 1; n = len(body) - 1
    def pad(extra=0): return '    ' * (1 + sum(2 if s == 'switch' else 1 for s in stack) + extra)
    def put(text, extra=0):
        text = text.strip()
        if not text: return
        p = pad(extra)
        if lines and DECL.match(text) and not re.match(r'(return|goto|delete|case|else)\b', text) and lines[-1].startswith(p) and all(
                DECL.match(x + ';') for x in lines[-1].strip().rstrip(';').split('; ')) and not lines[-1][len(p):].startswith((' ', 'return', 'goto', 'delete')) and len(lines[-1]) + len(text) < 100:
            lines[-1] += ' ' + text; return
        m = re.match(r'(?:else )?(?:if|for|while) \(|(?:else )?(?:if|for|while)\(', text)
        if m and len(p) + len(text) > WIDE:
            e = close(blank(text), m.end() - 1)
            if e and text[e + 1:].strip() not in ('', '{', ';'):
                lines.extend(wrap(text[:e + 1], p)); put(text[e + 1:], extra + 1); return
        lines.extend(wrap(text, p))
    while i < n:
        m = TOKEN.match(body, i)
        if m and m[0][0] == '/':
            t = m[0]
            if t.startswith('/*'):
                nl = '\n' in body[body.rfind(';', 0, i) + 1 if ';' in body[:i] else 0:i] or not lines
                if cur.strip(): cur += t if len(t.split('\n')) == 1 else ' '.join(t.split())
                elif not nl and lines and '\n' not in t: lines[-1] += ' ' + t
                else:
                    ls = t.split('\n'); p = pad(); lines.append(p + ls[0].strip())
                    for x in ls[1:]: lines.append(p + (' ' if x.strip().startswith('*') else '   ') + x.strip())
            else:
                if cur.strip(): raise ValueError('// inside a statement')
                if '\n' in body[max(body.rfind(c, 0, i) for c in ';{}') + 1:i] or not lines: lines.append(pad() + t.rstrip())
                else: lines[-1] += ' ' + t.rstrip()
            i = m.end(); continue
        if m: cur += m[0]; i = m.end(); continue
        c = body[i]
        if c == '#' and not cur.strip() and body[body.rfind('\n', 0, i) + 1:i].strip() == '':
            e = i
            while True:
                e = body.index('\n', e)
                if body[e - 1] != '\\': break
                e += 1
            lines.append(body[i:e].rstrip()); i = e; continue
        if c in '([': e = close(safe, i); cur += ' '.join(body[i:e + 1].split()) if '"' not in body[i:e] and '/*' not in body[i:e] and "'" not in body[i:e] else re.sub(r'\s*\n\s*', ' ', body[i:e + 1]); i = e + 1; continue
        if c == '{':
            s = cur.strip(); kind = blank(s)
            if ASM.search(kind + '{'):   # in there a line break ends an instruction: copied as it stands
                e = close(safe, i); block = (s + ' ' + body[i:e + 1]).split('\n'); old = [len(x) - len(x.lstrip()) for x in block[1:] if x.strip()]
                shift = len(pad()) + 4 - min(old[:-1] or [0]) if len(block) > 2 else 0
                lines.append(pad() + block[0])
                for x in block[1:-1]: lines.append(' ' * max(0, len(x) - len(x.lstrip()) + shift) + x.strip() if x.strip() else '')
                if len(block) > 1: lines.append(pad() + block[-1].strip())
                cur = ''; i = e + 1; continue
            if re.search(r'[=,]$', kind) or re.match(r'(typedef |static )?(struct|union|class|enum)\b[^()]*$', kind):
                e = close(safe, i); cur += re.sub(r'\s*\n\s*', ' ', body[i:e + 1]); i = e + 1; continue
            put(s + ' {' if s else '{'); stack.append('switch' if re.match(r'(else )?switch\b', kind) else 'block'); cur = ''; i += 1; continue
        if c == '}':
            put(cur); cur = ''; stack.pop(); i += 1; m = re.match(r'\s*(else\b|while\b|;|,)', safe[i:])
            if m and m[1] == 'while':   # only the end of a do
                d = 0; k = len(lines) - 1; p = pad()
                while k >= 0 and not (lines[k].startswith(p) and lines[k][len(p):len(p) + 1] not in (' ', '}', '/', '#')): k -= 1
                if k < 0 or not re.match(r'(.*\W)?do \{$', lines[k][len(p):]): m = None
            if m: cur = '}' + ('' if m[1] in ';,' else ' '); i += m.end() - len(m[1])
            else: put('}')
            continue
        if c == ';': put(cur + ';'); cur = ''; i += 1; continue
        if c == ':' and body[i + 1] != ':' and body[i - 1] != ':' and re.match(r'\s*(case\b[^?]*|default|[A-Za-z_]\w*)\s*$', blank(cur)):
            s = cur.strip(); cur = ''; i += 1
            if re.match(r'case\b|default$', s): lines.append(pad(-1) + s + ':')
            else:
                m = re.match(r'\s*;', safe[i:]); lines.append(s + ':' + (' ;' if m else ''))
                if m: i += m.end()
            continue
        cur += ' ' if c.isspace() and not cur.endswith(' ') else '' if c.isspace() else c; i += 1
    put(cur)
    if stack: raise ValueError('blocks')
    return '{\n' + '\n'.join(lines) + '\n}'

def needs(body):
    safe = blank(body); ls = safe.split('\n'); semi = safe.count(';')
    if semi < 3 and len(body) < 130: return False
    if len(ls) - 1 < semi / 3 or max(map(len, body.split('\n'))) > 220: return True
    d = 0; bad = tot = 0
    for l in ls:
        x = l.strip(); lead = len(l) - len(l.lstrip())
        if x and not x.startswith('}') and d >= 2: tot += 1; bad += lead < d
        d += l.count('{') - l.count('}')
    return tot >= 3 and bad > tot / 2

def convert(text):
    safe = blank(text); out = []; last = 0; n = 0; left = []
    for m in re.finditer(r'\bf_([0-9a-f]{8})\s*\(', safe):
        if m.start() < last: continue
        e = close(safe, m.end() - 1)
        if e is None: continue
        g = re.match(r'\s*(?:throw\(\)\s*)?\{', safe[e + 1:])
        if not g: continue
        b = e + g.end(); z = close(safe, b); line = safe.rfind('\n', 0, m.start()) + 1
        if z is None or safe[line:m.start()].count('{') > safe[line:m.start()].count('}') and 'extern' not in safe[line:m.start()]: continue
        body = text[b:z + 1]
        if not needs(body): continue
        try: new = lay_out(body)
        except (ValueError, IndexError, TypeError) as x: left.append((m[1], str(x))); continue
        if new == body: continue
        if words(new) != words(body) or asm_lines(new) != asm_lines(body) or bare(new)[0] != bare(body)[0]: left.append((m[1], 'not the same code')); continue
        after = text[z + 1:z + 3]
        out.append(text[last:b] + new + ('\n' if after[:1] == '\n' and after[1:2] not in ('\n', '') else '')); last = z + 1; n += 1
    return ''.join(out) + text[last:], n, left

HELPER = re.compile(r'(?m)^(?:static inline|inline|template *<[^>]*> *static inline)\b[^;{}\n]*\)\s*(?:const\s*)?\{|^\w+::~\w+\(\)\s*\{')
def helpers(text):
    """small functions in front of the main one and destructors, when they are wider than the page and have several statements"""
    safe = blank(text); out = []; last = 0; n = 0
    for m in HELPER.finditer(safe):
        b = m.end() - 1; z = close(safe, b)
        if m.start() < last or z is None or safe.count(';', b, z) < 2 or max(map(len, text[m.start():z + 1].split('\n'))) <= WIDE + 24: continue
        body = text[b:z + 1]
        try: new = lay_out(body)
        except (ValueError, IndexError, TypeError): continue
        if new == body or words(new) != words(body) or asm_lines(new) != asm_lines(body) or bare(new)[0] != bare(body)[0]: continue
        out.append(text[last:b] + new); last = z + 1; n += 1
    return ''.join(out) + text[last:], n

def wide(text):
    """what is still too long: one instruction per line in assembly strings, structures and lists of declarations broken"""
    lines = text.split('\n'); out = []; n = 0; inside = False
    for k, line in enumerate(lines):
        macro = line.lstrip().startswith('#') or line.endswith('\\') or k and lines[k - 1].endswith('\\')
        start = inside; safe = re.sub(r'"(?:\\.|[^"\\])*"', '""', line)
        for m in re.finditer(r'/\*|\*/', safe): inside = m[0] == '/*'
        if start or macro or len(line) <= WIDE + 24 or '//' in safe: out.append(line); continue
        lead = line[:len(line) - len(line.lstrip())]; m = re.search(r'\b(?:__asm__|asm)\s*(?:volatile\s*)?\(\s*(?=")', line)
        if m:
            s = re.compile(r'"((?:\\.|[^"\\])*)"').match(line, m.end()); parts = [x for x in re.split(r'(?<=\\n\\t)|(?<=\\n)(?!\\t)', s[1]) if x]
            if len(parts) > 2:
                new = [line[:m.end()].rstrip()] + [lead + '    "' + x + '"' for x in parts]; new[-1] += line[s.end():]
                assert ''.join(parts) == s[1]; out += new; n += 1; continue
        m = re.match(r'\s*(?:typedef |static )?(?:struct|union|class|extern "C")[^{}()=]*\{ ?', line)
        if m and line.rstrip()[-1] in ';}' and close(blank(line), m.end() - 1 if line[m.end() - 1] == '{' else m.end() - 2) is not None:
            b = line.index('{', m.start()); e = close(blank(line), b)
            new = [line[:b + 1]] + fold(line[b + 1:e], lead + '    ') + [lead + line[e:]]
        elif re.match(r'(?:extern|void|int|float|bool|struct)\b[^{}]*;\s*$', line): new = fold(line, lead)
        else: out.append(line); continue
        if words('\n'.join(new)) == words(line) and bare('\n'.join(new))[0] == bare(line)[0]: out += new; n += 1
        else: out.append(line)
    return '\n'.join(out), n

def fold(text, pad):
    """members or declarations, as many in a line as fit; an inner block that is too long stays whole"""
    safe = blank(text); parts = []; d = 0; b = 0
    for i, c in enumerate(safe):
        d += (c in '({[') - (c in ')}]')
        if not d and (c == ';' or c == '}' and not re.match(r'\s*(?:\w[\w\s,\[\]]*)?;', safe[i + 1:])): parts.append(text[b:i + 1].strip()); b = i + 1
    parts.append(text[b:].strip()); out = ['']
    for x in filter(None, parts):
        if x == ';' and out[-1]: out[-1] += x
        elif out[-1] and len(pad) + len(out[-1]) + len(x) + 1 > WIDE: out.append(x)
        else: out[-1] += ' ' * bool(out[-1]) + x
    return [y for x in out for y in wrap(x, pad)]

def main():
    names = [a for a in sys.argv[1:] if not a.startswith('--')] or [p for p in subprocess.run(['git', 'ls-files', 'src', 'equivalent'], capture_output=True, stdin=subprocess.DEVNULL).stdout.decode().split('\n') if re.search(r'\.(c|cpp)$', p)]
    total = long = 0; changed = []
    for p in names:
        raw = open(p, 'rb').read(); crlf = b'\r\n' in raw; text = raw.decode('utf-8', 'surrogateescape').replace('\r\n', '\n')
        new, n, left = convert(text); total += n; new, h = helpers(new); new, w = wide(new); total += h; long += w
        for a, why in left: print(p, a, why)
        if n or h or w:
            changed.append(p)
            if '--write' in sys.argv: open(p, 'wb').write((new.replace('\n', '\r\n') if crlf else new).encode('utf-8', 'surrogateescape'))
    print(total, 'functions and', long, 'long lines in', len(changed), 'files', 'unfolded' if '--write' in sys.argv else 'to unfold (--write does it)')
    return changed

if __name__ == '__main__': main()
