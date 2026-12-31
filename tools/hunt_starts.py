"""Points of the story for godot/port/hunt.gd to start from: python tools/hunt_starts.py CARD STATE.json ..

CARD is a folder with saved games of the original (BASLUS-21262-01 and so on), each STATE a file that the story robot
keeps (godot/port/story_check.gd). They are copied to data/hunt, which is not part of the repository, so that the seeds
of the random player mean the same game for as long as nobody runs this again. States that cannot be read, and two of
the same moment, are left out.

python tools/hunt_starts.py who      whom the scripts send into fights (command 17) and let join (18): data/hunt/who/who.json.
The disc also has records of nobody, with 0 HP, and creatures that were never used."""
import json
import os
import shutil
import sys

to = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'data', 'hunt')
if sys.argv[1:] == ['who']:
    import glob
    from named_check import commands, scripts
    who = {0x17: set(), 0x18: set()}
    for path in glob.glob(os.path.dirname(to) + '/scripts/**/*.json', recursive=True):
        try:
            all_ = json.load(open(path, encoding='utf8'))
        except ValueError:
            continue
        for _, words in scripts(all_):
            for op, bits, w in commands(words):
                if op in who and w and (op == 0x17 or bits & 3 == 1):
                    who[op].add(w[0] & 0xffff)
    os.makedirs(to + '/who', exist_ok=True)
    out = {'fight': sorted(n for n in who[0x17] if 1 < n < 9000), 'party': sorted(n for n in who[0x18] if 1 < n <= 304)}
    json.dump(out, open(to + '/who/who.json', 'w', newline='\n'))
    print('%d in fights, %d in the party' % (len(out['fight']), len(out['party'])))
    sys.exit()
os.makedirs(os.path.join(to, 'card'), exist_ok=True)
for name in sorted(os.listdir(sys.argv[1])):
    if name.startswith('BASLUS-21262'):
        old, new = os.path.join(sys.argv[1], name), os.path.join(to, 'card', name)
        if os.path.isdir(old):                           # as on the card: a folder of the same name with icon and list
            shutil.copytree(old, new, dirs_exist_ok=True)
        else:
            shutil.copy2(old, new)
seen = set()
for path in sys.argv[2:]:
    try:
        state = json.load(open(path, encoding='utf8'))
        moment = (state['room'], state['clock'] // 216000, str(state.get('playing')))      # the same room in the same hour with the same scene
    except (ValueError, KeyError, OSError):
        continue
    if moment not in seen:
        seen.add(moment)
        shutil.copy2(path, os.path.join(to, '%02d_%s' % (len(seen), os.path.basename(path))))
print('%d states, in %s' % (len(seen), to))
