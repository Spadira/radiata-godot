"""check_documented.py [--data FOLDER] [--all] : what is not explained yet. Reads the programs and docs/ of this copy, writes nothing but its list; ends with 1 if something was found.
  1. functions and classes of godot/ without a line that begins with ## above them (for a class also right below its name)
  2. files of data/ that no table of docs/data.md and no page of docs/formats.md names; needs the folder, else what the exporters write is looked up by the names in their code
  3. programs of tools/ and tests/ without a head, with a head that does not say what they read, write or tell, or with an option (add_argument) the head does not name
  4. links of the docs and of README.md that lead to no file, or to no heading in it
  5. programs and pages that are spoken of (`name.gd`, tools/name.py, docs/name.md) and are not there
  6. programs that docs/files.md leaves out, checks that docs/checks.md leaves out, and pages of docs/ that no list of README.md or docs/README.md leads to
--all shows every place, otherwise 40 of each kind. --data: the folder of the converted game, usually data/ beside godot/."""
import argparse
import ast
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
DOCS = [HERE / 'docs/data.md', HERE / 'docs/formats.md']
FUNCTION = re.compile(r'^(\t*)(?:static )?(?:func (\w+)|class (\w+))')
# pages of the decompilation (radiata-decomp/docs), which ours speak of by their names alone
THEIRS = set('actors argorder battle-data battle-scripts camera creatures damage disc drawing effects field fields fight-course fighter-parts fighter flags hand-match light lock mage-spells mainline menu '
             'motion-scripts motions music-format original-bugs particles picture-rate platform port-traps porting-guide quests recomp-engine recruiting rewards save-data scenes shops sound-processor sound '
             'special-fights models special-rooms story-commands story-scripts surprises systems texts vu vu1-meshes vu1-particles walking widgets windows'.split())
# two folders that are only on GitHub (docs/_github.md)
ONLY_PUBLIC = (HERE / 'decomp', HERE / 'recomp')
# internal pages with names of scratch programs, a program that reads one of another project, and a list in the words of radiata-decomp
NOT_OURS = 'PROJECT.md', 'QUEUE.md', 'PORT-PLAN.md', 'PLAYTEST.md', 'make_setup.py', 'unread.md'
SAYS = re.compile(r'\bwrit|\bmakes?\b|\bmade\b|->|data/|\bprints?\b|\bshows?\b|\blists?\b|\btells?\b|\bfinds?\b|\bchecks?\b|\bcompare|\btak(?:es|ing)\b|\btried\b|\bmust\b|\bchanges?\b|\bturns\b.*\binto\b|\bOUT/|\bgives?\b|\bsays?\b|\breads?\b', re.I)


def without_a_word(path: Path) -> list[str]:
    """Functions and classes of one script nobody explains. A line with @ between the explanation and the function does not count."""
    lines, out = path.read_text(encoding='utf8').splitlines(), []
    where = path.relative_to(HERE / 'godot').as_posix()
    if not any(x.startswith('##') for x in lines[:6]):
        out.append(f'{where}:1 the script itself')
    for n, line in enumerate(lines):
        m = FUNCTION.match(line)
        if not m:
            continue
        above = n - 1
        while above >= 0 and lines[above].strip().startswith('@'):
            above -= 1
        told = above >= 0 and lines[above].strip().startswith('##') and len(lines[above].strip('#\t ')) > 3
        if m[3] and not told and n + 1 < len(lines):
            told = lines[n + 1].strip().startswith('##')
        if not told:
            out.append(f'{where}:{n + 1} {m[2] or "class " + m[3]}')
    return out


def plain(name: str) -> str:
    """The name of a file with everything that differs from one to the next taken out: a3, 1083_1, FILE and %d become *."""
    name = re.sub(r'%0?\d*[dxs]|\{[^}]*\}', '*', name)
    name = re.sub(r'(?<=/)[0-9a-f]{1,3}(?=[./])', '*', '/' + name)[1:]
    name = re.sub(r'(?<![a-z])(?=[0-9a-f]*\d)[0-9a-f]+(?![a-z])|(?<![A-Za-z])[A-Z][A-Z]*(?![a-z])', '*', name)
    return re.sub(r'\*(?:_?\*)*', '*', name)


def told_data() -> tuple[set[str], set[str]]:
    """What docs/data.md and docs/formats.md name: files, and whole folders. A heading such as "Fights: `battle/`" holds for every name below it; `.bin` behind `room.gltf` is another ending of it."""
    files, folders = set(), set()
    for page in DOCS:
        under = ''
        for line in page.read_text(encoding='utf8').splitlines():
            names = re.findall(r'`([^`\s]+)`', line)
            if line.startswith('#'):
                under = next((n for n in names if n.endswith('/')), '') if len(names) == 1 else ''
                continue
            for i, n in enumerate(names):
                if n.startswith('.') and i and not n.startswith('..'):
                    n = names[i - 1].rsplit('.', 1)[0] + n
                n = n.removeprefix('data/')
                for full in {n, under + n, re.sub(r'^[\w/]+/\.\./', '', under + n)}:
                    if n.endswith('/'):
                        folders.add(full)
                    else:
                        files.add(plain(full))
                        files.add(plain(full + '.json'))
                        if '/' in n:
                            files.add(plain(full.removesuffix('(.gz)')))
                if i and '/' in names[0]:               # `flat/fight.json`, `fight_*.png`: the same folder
                    files |= {plain(names[0].rsplit('/', 1)[0] + '/' + n + end) for end in ('', '.json')}
    return files, folders


def unnamed_data(folder: Path) -> list[str]:
    """Kinds of files in data/ no page names."""
    files, folders = told_data()
    seen: dict[str, int] = {}
    for p in folder.rglob('*'):
        name = p.relative_to(folder).as_posix()
        if p.is_file() and not any(name.startswith(f) for f in folders):
            seen[plain(name)] = seen.get(plain(name), 0) + 1
    return [f'data/{k}' + (f' ({many})' if many > 1 else '') for k, many in sorted(seen.items()) if k not in files and k.removesuffix('.gz') not in files]


def heads() -> list[str]:
    """Programs that do not say what they are for."""
    out = []
    for path in sorted([*(HERE / 'tools').glob('*.py'), *(HERE / 'tests').glob('*.py')]):
        head = ast.get_docstring(ast.parse(path.read_text(encoding='utf8'))) or ''
        name = f'{path.parent.name}/{path.name}'
        if not head:
            out.append(f'{name} has no head')
        elif len(head) < 60 or not SAYS.search(head):
            out.append(f'{name} does not say what it makes: {head[:90]!r}')
        out += [f'{name} does not name its option {x}' for x in re.findall(r'''add_argument\(\s*['"](--[\w-]+)''', path.read_text(encoding='utf8')) if x not in head]
    return out


def anchor(heading: str) -> str:
    """The name a heading has in a link."""
    return re.sub(r'[^\w\- ]', '', heading.strip('# \n').lower()).replace(' ', '-')


def dead_links() -> list[str]:
    """Links between the pages that lead nowhere. Words in `code` are left alone."""
    out = []
    for page in [HERE / 'README.md', *sorted((HERE / 'docs').glob('*.md')), *sorted((HERE / 'playtest').glob('*.md'))]:
        for n, line in enumerate(page.read_text(encoding='utf8').splitlines(), 1):
            for to in re.findall(r'\]\(([^)\s]+)\)', re.sub(r'`[^`]*`', '', line)):
                if re.match(r'[a-z]+:', to):
                    continue
                file, _, part = to.partition('#')
                goal = (page.parent / file) if file else page
                if not goal.exists() and any(goal.resolve().is_relative_to(x) for x in ONLY_PUBLIC):
                    continue
                if not goal.exists():
                    out.append(f'{page.name}:{n} {to}')
                elif part and goal.suffix == '.md' and part not in {anchor(x) for x in goal.read_text(encoding='utf8').splitlines() if x.startswith('#')}:
                    out.append(f'{page.name}:{n} {to} (no such heading)')
    return out


def gone_names() -> list[str]:
    """Names of our own files in docs and comments that no file has. What another project owns is not ours: names behind radiata-recomp, radiata-decomp or a folder src/ are left alone."""
    git = [p for d in ('godot', 'tools', 'tests', 'docs', 'playtest', 'mods', 'setup') for p in (HERE / d).rglob('*') if p.is_file() and '.godot' not in p.parts]
    there = {p.name for p in git} | {p.name for p in HERE.glob('*')}
    out = []
    for path in git:
        if path.suffix not in ('.gd', '.py', '.md', '.gdshader', '.gdshaderinc') or path.name in NOT_OURS:
            continue
        for n, line in enumerate(path.read_text(encoding='utf8').splitlines(), 1):
            if re.search(r'radiata-(?:recomp|decomp)|ps2x|src/', line):
                continue
            words = line if path.suffix == '.md' or '"""' in line else line.partition('#')[2]
            for w in re.findall(r'(?<![\w%*{}-])(_?[a-z][\w-]*\.(?:gd|py|md|gdshader|gdshaderinc))\b', words):
                if w not in there and w.removesuffix('.md') not in THEIRS and not re.search('[A-Z]', w):
                    out.append(f'{path.relative_to(HERE).as_posix()}:{n} {w}')
    return out


def unlisted() -> list[str]:
    """Files somebody who reads only the lists would never hear of. checks.md calls a check by its name without _check, several robots only in the running text."""
    read = lambda name: (HERE / name).read_text(encoding='utf8')
    files, checks, pages = read('docs/files.md'), read('docs/checks.md'), read('README.md') + read('docs/README.md')
    rows = set(re.findall(r'^\| `?(?:godot/|port/)?([\w.]+)', files, re.M))
    out = [f'files.md: {p.relative_to(HERE).as_posix()}' for d in ('godot', 'godot/port', 'tools', 'tests', 'setup') for p in sorted((HERE / d).glob('*')) if p.suffix in ('.gd', '.py') and not {p.name, p.stem} & rows]
    out += [f'checks.md: {p.stem}' for p in sorted((HERE / 'godot/port').glob('*_check.gd')) if not re.search(rf'(?<!\w){p.stem.removesuffix("_check")}(?:_check)?(?!\w)', checks)]
    return out + [f'README: {p.name}' for p in sorted((HERE / 'docs').iterdir()) if p.suffix in ('.md', '.txt') and p.name not in pages]


def main() -> int:
    """Looks through all six and says how many of each were found."""
    ask = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ask.add_argument('--data', type=Path, default=HERE / 'data')
    ask.add_argument('--all', action='store_true')
    a = ask.parse_args()
    kinds = {'without a line that explains them': [x for p in sorted((HERE / 'godot').rglob('*.gd')) if '.godot' not in p.parts for x in without_a_word(p)], 'programs without a head': heads(), 'links that lead nowhere': dead_links(),
             'names of files that are not there': gone_names(), 'files no list has': unlisted()}
    if a.data.is_dir():
        kinds['files of data/ no page names'] = unnamed_data(a.data)
    for what, found in kinds.items():
        for x in found if a.all else found[:40]:
            print(x)
        print(f'{len(found)} {what}\n')
    return int(any(kinds.values()))


if __name__ == '__main__':
    sys.exit(main())
