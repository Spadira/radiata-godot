"""Writes what docs/functions.txt says about a function as a comment above it.

    python tools/py/annotate.py            write the comments
    python tools/py/annotate.py --check    only say what would change

A comment looks like  /* Name (address): text */  and is found again by the address, so a changed line in the table
replaces the old comment. The generated files (src/auto, src/gen) lose their comments when they are made anew: run this
afterwards. Nothing but comments may change: every file is compared without them before it is written.
"""
import glob, os, re, sys, textwrap
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def table():
    rows = {}
    for line in open(os.path.join(ROOT, 'docs', 'functions.txt'), encoding='utf-8'):
        if line.startswith('#') or '|' not in line: continue
        address, name, how, text = [x.strip() for x in line.split('|', 3)]
        assert how in ('sure', 'likely'), line
        rows[address] = (name, text if how == 'sure' else 'probably: ' + text)
    return rows


def comment(address, name, text):
    lines = textwrap.wrap('%s (%s): %s' % (name, address, text), 112, break_long_words=False, break_on_hyphens=False)
    return '/* ' + '\n * '.join(lines) + ' */\n'


def bare(text):
    """The file without our comments."""
    return re.sub(r'(?m)^/\* \w+ \([0-9a-f]{8}\): (?:[^*]|\*(?!/))*\*/\n', '', text)


def place(text, address, own):
    """Where the comment goes: above the definition, above the line that names a constructor, or at the top of its own file."""
    m = re.search(r'(?m)^//@ \S+ = f_' + address + r'\b', text)
    if m: return m.start()
    for m in re.finditer(r'(?m)^[A-Za-z_][^\n;#=]*?\b(?:[a-z]+_)?' + address + r'\s*\([^;{}]*\)\s*(?:throw\(\)\s*)?\{', text):
        return m.start()
    return 0 if own else None


def main():
    rows = table(); check = '--check' in sys.argv; done = {}; changed = []
    for path in glob.glob(os.path.join(ROOT, 'src', '**', '*.c*'), recursive=True) + glob.glob(os.path.join(ROOT, 'equivalent', '**', '*.c*'), recursive=True):
        raw = open(path, 'rb').read()
        try: text = raw.decode('utf-8')
        except UnicodeDecodeError: continue
        crlf = '\r\n' in text; old = text.replace('\r\n', '\n'); new = plain = bare(old)
        own = re.search(r'_([0-9a-f]{8})\.', os.path.basename(path)); own = own and own.group(1)
        spots = []
        for address in set(re.findall(r'(?<![0-9a-f])[0-9a-f]{8}(?![0-9a-f])', plain)) | {own}:
            if address in rows and (at := place(plain, address, address == own)) is not None: spots.append((at, address))
        for at, address in sorted(spots, reverse=True):
            new = new[:at] + comment(address, *rows[address]) + new[at:]; done.setdefault(address, path)
        assert bare(new) == plain, path
        if new != old:
            changed.append(path)
            if not check: open(path, 'wb').write((new.replace('\n', '\r\n') if crlf else new).encode('utf-8'))
    print('%d of %d functions found, %d files %s' % (len(done), len(rows), len(changed), 'would change' if check else 'written'))
    print('no C source (assembly or library): ' + ' '.join(sorted(set(rows) - set(done))))


if __name__ == '__main__': main()
