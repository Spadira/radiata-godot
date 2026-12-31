"""check.py [ROOM ...] -- Godot without a window: every converted room and figure (or only the rooms named) must load with exactly the
objects, triangles and pictures the converter wrote, and every door must be within walking reach. GODOT = path of the program."""
import os, subprocess, sys
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
godot = os.environ.get('GODOT', 'godot')
good = True
for what, folder, names in (('test', 'rooms', sys.argv[1:]), ('people', 'persons', [])):
    if len(sys.argv) > 1 and not names:
        continue
    names = names or sorted(os.listdir('%s/data/%s' % (HERE, folder)))
    r = subprocess.run([godot, '--headless', '--path', HERE + '/godot', '--', '%s=%s' % (what, ','.join(names))], capture_output=True, text=True, encoding='utf8', errors='replace', timeout=600)
    out = r.stdout + r.stderr
    print('\n'.join(x for x in out.splitlines() if x.startswith(('FAIL', 'ok')) or ' ok' in x[-12:] or 'ERROR' in x or 'WARNING' in x))
    good &= '%d of %d %s ok' % (len(names), len(names), {'test': 'rooms', 'people': 'figures'}[what]) in out and 'SCRIPT ERROR' not in out
sys.exit(not good)
