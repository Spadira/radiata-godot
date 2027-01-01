"""Shows a function or a piece of data with names in place of addresses.

    python tools/py/read.py 2039b5f0            the function's source; what it calls and uses by name, its fields
    python tools/py/read.py Fighter_TakeHit     the same, found by name
    python tools/py/read.py 37f330              a variable or table: its line of docs/globals.txt and who uses it
    python tools/py/read.py Time_Now            the same, found by name

The names come from docs/functions.txt and docs/globals.txt. In the source everything keeps its address, so that
the compiler and the checks have firm ground; this is only for reading.

Addresses with a digit in front (2039b5f0) lie in the battle program (2) or the title program (1). Both are
loaded at the address without the digit, over the field program, and their sources name things by that address:
this tool looks in the program of the function first and then in the usual one.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SWAPPED = 0x381180                      # from here on the address alone does not say which program is meant


def rows(name, columns):
    out = {}
    path = os.path.join(ROOT, 'docs', name)
    if os.path.exists(path):
        for line in open(path, encoding='utf-8'):
            part = [x.strip() for x in line.rstrip('\n').split(' | ', columns - 1)]
            if len(part) == columns and re.fullmatch('[0-9a-f]{8}', part[0]):
                out[part[0]] = part[1:]
    return out


FUNCTIONS = rows('functions.txt', 4)    # address: name, sure/likely, text
DATA = rows('globals.txt', 5)           # address: name, sure/likely, type, text


def class_fields(name):
    """{offset: (last offset, type, meaning)} for the class that a function name begins with, base classes included."""
    path = os.path.join(ROOT, 'docs', 'class-fields.txt')
    classes, now, stem = {}, None, name.split('_')[0]
    for line in open(path, encoding='utf-8') if os.path.exists(path) else ():
        head = re.match(r'# ([0-9a-f]+) \| (\w+) \| \S+ \| (.+)', line)
        same = re.match(r'# same as ([0-9a-f]+)', line)
        if head:
            now = classes[head[1]] = {'name': head[2], 'up': re.findall('[0-9a-f]{5,8}', head[3]), 'fields': {}}
        elif same and now:
            now['same'] = same[1]
        elif line[0] == '+' and now:
            at, kind, how, text = line.rstrip('\n').split(' | ', 3)
            ends = [int(x, 16) for x in at[1:].split('-')]
            now['fields'][ends[0]] = (ends[-1], kind, text + ('' if how == 'sure' else ' (%s)' % how))
    path = os.path.join(ROOT, 'docs', 'classes.txt')
    owners = set()                      # classes that have the function as a method of their own, whatever it is called
    for line in open(path, encoding='utf-8') if os.path.exists(path) else ():
        if re.search(r'[ >]%s(,|$)' % re.escape(name), line.rstrip('\n')):
            owners.add('%x' % int(line[:8], 16))
    out = {}
    for table in sorted(owners & set(classes)):
        for t in reversed([table] + classes[table]['up']):
            if t in classes:
                out.update(classes.get(classes[t].get('same'), {'fields': {}})['fields'])
                out.update(classes[t]['fields'])
    if out:
        return out
    # FriendBook_Pressed may take the widget or the page around it: the page's own fields begin at +29c, where no widget reaches
    for wanted in (stem + 'Page', stem):
        for table, c in classes.items():
            for t in reversed([table] + c['up']) if c['name'] == wanted else ():
                if t in classes:
                    out.update(classes.get(classes[t].get('same'), {'fields': {}})['fields'])
                    out.update(classes[t]['fields'])
    return out


def show_fields(name, body):
    """The fields of its own object that a function uses. The object is the first parameter."""
    known = class_fields(name)
    first = re.search(r'\bf_[0-9a-f]{8}\s*\([^,)]*?(\w+)\s*[,)]', re.sub(r'(?s)/\*.*?\*/', '', body))
    if not known or not first:
        return
    used = re.findall(r'\b%s->m([0-9a-f]+)\b' % first[1], body)
    used += re.findall(r'\bFIELD\([^,()]+, %s, (?:0x)?([0-9a-fA-F]+)\)' % first[1], body)
    lines = {}
    for at in sorted({int(x, 16) for x in used}):
        for start in sorted(known, reverse=True):
            last, kind, text = known[start]
            if start <= at <= last:
                lines[start] = '//   +%x%s %s: %s' % (start, '-%x' % last if last > start else '', kind, text)
                break
    if lines:
        print('\n// fields:\n' + '\n'.join(lines.values()))


def find(table, address, program):
    """The entry for an address as a source of this program (0, 1, 2) writes it."""
    if int(address, 16) >= SWAPPED and program:
        own = '%x%s' % (program, address[1:])
        if own in table:
            return own
    return address if address in table else None


def sources():
    """Every source with functions in it, as (path, text)."""
    names = subprocess.run(['git', 'ls-files', 'src', 'equivalent'], cwd=ROOT, capture_output=True, text=True).stdout
    for path in names.split():
        if path.endswith(('.c', '.cpp')):
            yield path, open(os.path.join(ROOT, path), encoding='utf-8', errors='replace').read()


def functions_of(path, text):
    """(address, text) for each function of a file; most files hold one."""
    only = re.search(r'f_([0-9a-f]{8})\.c', path)
    if only:
        return [(only[1], text)]
    starts = [(m.start(), m[1]) for m in re.finditer(r'(?m)^/\* \S+ \(([0-9a-f]{8})\):', text)]
    if not starts:
        starts = [(m.start(), m[1]) for m in re.finditer(r'(?m)^\S[^;{}\n]*\bf_([0-9a-f]{8})\([^;{}]*\)\s*\{', text)]
    return [(a, text[s:starts[i + 1][0] if i + 1 < len(starts) else None]) for i, (s, a) in enumerate(starts)]


def named(text, program):
    """The source with names; a name that is not known stays an address."""
    def swap(m):
        table = FUNCTIONS if m[1] == 'f_' else DATA
        key = find(table, m[2], program)
        return table[key][0] if key and table[key][0] != '-' else m[0]
    return re.sub(r'\b(f_|D_)([0-9a-f]{8})\b', swap, text)


def show_function(address):
    for path, text in sources():
        if address not in text and address not in path:
            continue
        for a, body in functions_of(path, text):
            if a == address:
                program = int(address[0], 16) if int(address, 16) >= 0x10000000 else 0
                print('// %s\n%s' % (path, named(body, program).strip()))
                used = sorted({k for x in re.findall(r'\bD_([0-9a-f]{8})\b', body) for k in [find(DATA, x, program)] if k})
                if used:
                    print('\n// data:')
                for k in used:
                    print('//   %s %s (%s): %s' % (k, DATA[k][0], DATA[k][2], DATA[k][3]))
                show_fields(FUNCTIONS.get(address, ['-'])[0], body)
                return
    print('No C for %s (%s). Library functions are only there as assembly: asm/*/f_%s.s'
          % (address, FUNCTIONS.get(address, ['no name'])[0], address))


def show_data(address):
    name, how, kind, text = DATA.get(address, ['-', 'not described', '?', ''])
    print('%s %s (%s, %s)\n  %s' % (address, name, kind, how, text))
    plain = address if int(address, 16) < 0x10000000 else '0' + address[1:]
    program = int(address[0], 16)
    users = {}
    for path, text in sources():
        if 'D_' + plain not in text:
            continue
        for a, body in functions_of(path, text):
            if int(plain, 16) >= SWAPPED and find(DATA, plain, int(a[0], 16)) not in (address, None):
                continue
            body = re.sub(r'(?s)/\*.*?\*/|\bextern\b[^;]*;', '', body)
            hits = re.findall(r'\bD_%s\b\s*(?:\[[^]]*\])?\s*(=(?!=)|\+\+|--|[-+|&^]=)?' % plain, body)
            if hits:
                users[a] = any(hits)
    for a in sorted(users):
        print('  %s %s %s' % ('writes' if users[a] else 'reads ', a, FUNCTIONS.get(a, ['-'])[0]))
    if not users:
        print('  no C source uses it by this address')


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sys.stdout.reconfigure(encoding='utf-8')
    what = sys.argv[1]
    if re.fullmatch('(0x|[fD]_)?[0-9a-f]{5,8}', what):
        address = re.sub('^(0x|[fD]_)', '', what).zfill(8)
        if address not in FUNCTIONS and address not in DATA and int(address, 16) >= SWAPPED:
            for program in '21':        # written as the sources write it: take the program that has it
                if program + address[1:] in DATA or program + address[1:] in FUNCTIONS:
                    address = program + address[1:]
                    break
        if address in FUNCTIONS and address not in DATA:
            return show_function(address)
        if address in DATA:
            return show_data(address)
        return show_function(address) if os.popen('git -C "%s" ls-files "*f_%s.*"' % (ROOT, address)).read() else show_data(address)
    for table, show in ((FUNCTIONS, show_function), (DATA, show_data)):
        for address, row in table.items():
            if row[0] == what:
                return show(address)
    near = [r[0] for t in (FUNCTIONS, DATA) for r in t.values() if what.lower() in r[0].lower()][:20]
    sys.exit('Nothing is called %s.%s' % (what, ' Near: ' + ', '.join(near) if near else ''))


if __name__ == '__main__':
    main()
