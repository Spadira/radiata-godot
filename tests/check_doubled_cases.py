"""check_doubled_cases.py [FOLDER] : finds what joining two branches can leave behind and Godot does not report: the same case twice in one `match` (the second is never reached),
and the same function twice in a file. The last line says how many; 0 = good.
Such a case is quiet: with question 16 of the battle scripts twice in brain.gd the dragon Cepheid does not find his way round the room."""
import re
import sys
from pathlib import Path

LITERAL = re.compile(r'''^(?:-?\d+|0x[0-9a-fA-F]+|"[^"]*"|'[^']*'|[A-Z][A-Za-z_0-9.]*)$''')


def parts(head: str) -> list[str]:
    """The patterns of one case, `1, 2, "a":` as a list; [] if it has a condition of its own, for then two may stand side by side."""
    return [] if ' when ' in head else [p.strip() for p in head.split(',')]


def value(p: str) -> str:
    """16 and 0x10 are the same case."""
    return str(int(p, 0)) if re.fullmatch(r'-?\d+|0x[0-9a-fA-F]+', p) else p


def look(path: Path) -> list[str]:
    """All faults of one file."""
    found, open_, functions = [], [], {}
    for n, line in enumerate(path.read_text(encoding='utf8').splitlines(), 1):
        bare = line.split('#')[0].rstrip() if '"' not in line else line.rstrip()
        if not bare.strip():
            continue
        depth = len(bare) - len(bare.lstrip('\t'))
        while open_ and depth <= open_[-1][0]:
            open_.pop()
        m = re.match(r'(?:static )?func (\w+)', bare)
        if m:
            if m[1] in functions:
                found.append(f'{path.name}:{n} function {m[1]} stands already in line {functions[m[1]]}')
            functions[m[1]] = n
        if open_ and depth == open_[-1][0] + 1:
            head = re.match(r'\t*((?:"[^"]*"|[^":])+):', bare)
            for p in parts(head[1]) if head else []:
                if LITERAL.match(p):
                    if value(p) in open_[-1][1]:
                        found.append(f'{path.name}:{n} case {p} stands already in line {open_[-1][1][value(p)]}')
                    open_[-1][1].setdefault(value(p), n)
        if re.match(r'\t*match .*:\s*(#.*)?$', line):
            open_.append((depth, {}))
    return found


if __name__ == '__main__':
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1] / 'godot'
    files = [p for p in root.rglob('*.gd') if '.godot' not in p.parts]
    faults = [f for p in files for f in look(p)]
    print('\n'.join(faults + [f'{len(files)} scripts, {len(faults)} doubled']))
    sys.exit(bool(faults))
