"""python tests/check_setup_steps.py -- finds gaps in SETUP.cmd by reading, without converting anything:
  1. exporters (tools/export_*.py) SETUP.cmd does not call, and calls of tools that are not there
  2. files of data/ a script of godot/ opens that no tool called by SETUP.cmd names
  3. exporters that read a file which is only written by a later step
With a data folder that is there: names without a number in them which are missing in it. Names are compared by their last part, %d and the like stand for anything. Ends with 1 if something was found."""
import ast, glob, os, re, sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KIND = r'\.(?:json|png|ogg|ogv|gltf|moves|bin|txt)(?:\.gz)?'
# opened by scripts but not made by SETUP.cmd, and why that is right
KNOWN = {'mod.json': 'of a mod', 'japanese.json': 'only with the Japanese disc as well', 'settings.json': "the player's", '_settings.json': "a hunt's own", 'save*.json': "the player's", 'autosave.json': "written by the game", 'autosave-*.json': "one that was set aside"}


def read(path):
    """a text file as a whole"""
    return open(path, encoding='utf8').read()


def last(name):
    """the last part of a path with every %d, %s, %04x, {} as *"""
    return re.sub(r'%[-+0-9.]*[a-z]|\{[^}]*\}', '*', name.replace('\\', '/').split('/')[-1])


def meets(a, b):
    """may two names with * in them mean the same file?"""
    as_rule = lambda x: '.*'.join(map(re.escape, x.split('*'))) + '$'
    return bool(re.match(as_rule(a), b) or re.match(as_rule(b), a))


def names_in(path):
    """[(name, is it written there)] of the files a tool names in its code, its descriptions left out"""
    tree, text = ast.parse(read(path)), read(path).split('\n')
    told = {id(n.body[0].value) for n in ast.walk(tree) if isinstance(n, (ast.Module, ast.FunctionDef)) and n.body and isinstance(n.body[0], ast.Expr)}
    out = []
    for n in ast.walk(tree):
        if isinstance(n, ast.Constant) and isinstance(n.value, str) and id(n) not in told and re.search(KIND + '$', n.value):
            line = text[n.lineno - 1]
            out.append((last(n.value), not re.search(r'json\.load|read\(|exists\(|glob\(', line) or bool(re.search(r"'w'|\"w\"|\.save\(", line))))
    return out


def opened():
    """name -> the first script that opens it: strings of godot/ that end like a file of data/"""
    out = {}
    for f in sorted(glob.glob(HERE + '/godot/*.gd') + glob.glob(HERE + '/godot/port/*.gd')):
        if re.search(r'_(check|look|shots?)\.gd$', f):                         # checks bring their own files
            continue
        for number, line in enumerate(read(f).split('\n'), 1):
            for name in re.findall(r'"([^"]*%s)"' % KIND, line.split('#')[0]):
                if '://' not in name and not last(name).startswith('.'):
                    out.setdefault(name, '%s:%d' % (os.path.basename(f), number))
    return out


def main():
    """the three tests; prints what is found"""
    steps = re.findall(r'^(?!rem).*?:run (\w+)\.py', read(HERE + '/SETUP.cmd'), re.M)
    tools = {os.path.basename(f)[:-3] for f in glob.glob(HERE + '/tools/*.py')}
    wrong = ['SETUP.cmd does not call tools/%s.py' % t for t in sorted(tools) if t.startswith('export_') and t not in steps]
    wrong += ['SETUP.cmd calls tools/%s.py, which is not there' % t for t in steps if t not in tools]
    named = {t: names_in('%s/tools/%s.py' % (HERE, t)) for t in dict.fromkeys(steps) if t in tools}
    made = {n for x in named.values() for n, writes in x if writes}
    loops = [read('%s/tools/%s.py' % (HERE, t)) for t, x in named.items() if any(n.startswith('*.') for n, _ in x)]      # tools that write several files in a loop: their names stand somewhere in the text
    for name, where in sorted(opened().items()):
        stem = last(name).split('.')[0]
        if last(name) not in KNOWN and not any(meets(last(name), m) for m in made if not m.startswith('*.')) and not any(re.search(r'\b%s\b' % re.escape(stem), text) for text in loops):
            wrong.append('%s opens %s: no step of SETUP.cmd writes it' % (where, name))
        if os.path.isdir(HERE + '/data/rooms') and '%' not in name and '/' in name and last(name) not in KNOWN and not os.path.exists(HERE + '/data/' + name.lstrip('/')):
            wrong.append('%s opens %s: not in data/' % (where, name))
    first = {}                                                                 # name -> the first step that writes it
    for i, t in enumerate(steps):
        for n, writes in named.get(t, []):
            if writes:
                first.setdefault(n, i)
    for i, t in enumerate(steps):
        for n, writes in named.get(t, []):
            if not writes and '*' not in n and first.get(n, -1) > i:
                wrong.append('%s reads %s, which %s writes later' % (t, n, steps[first[n]]))
    print('\n'.join(dict.fromkeys(wrong)))
    print('%d steps, %d files opened by scripts, %d found' % (len(steps), len(opened()), len(set(wrong))))
    sys.exit(bool(wrong))


if __name__ == '__main__':
    main()
