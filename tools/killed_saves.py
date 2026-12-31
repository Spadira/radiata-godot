"""killed_saves.py GODOT PROJECT FOLDER TIMES random|aimed [SEED]: ends a program that saves, and looks whether a saved game was lost.
Starts port/killed_saves.gd, ends that very process by the handle it got from starting it, and starts it again, TIMES times. After each end: is the last game reported as finished at its
place still there and whole, or a newer one?  random: at any moment, one in eight while it looks and mends;  aimed: just when a new file appears or the old one is away.
FOLDER must be new or empty. A folder of saves serves for 25 ends, then a fresh one begins."""
import json, os, random, shutil, subprocess, sys, time

godot, project, home, times, how = sys.argv[1], sys.argv[2], os.path.abspath(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
dice = random.Random(int(sys.argv[6]) if len(sys.argv) > 6 else 1)
EACH, AUTO = 25, '0'
os.makedirs(home, exist_ok=True)
if os.listdir(home): sys.exit('the folder is not empty')
errors = open(os.path.join(home, 'output.txt'), 'ab')
count = dict(ends=0, in_a_save=0, while_looking=0, looks=0, places_seen=0, same=0, newer=0, lost=0, broken=0, rests_lost=0, told=0, finished=0, failed=0, wrong_process=0, stuck=0)
moments, wrongs, number = {}, [], 1


def lines(path):
    """The whole lines of a file; one that was cut off does not count."""
    try: text = open(path, encoding='utf8').read()
    except OSError: return []
    return text.split('\n')[:-1]


def whole(path):
    """Number of the saved game in this file by our own reading: 0 = no file, -1 = not whole."""
    try: d = json.load(open(path, encoding='utf8'))
    except FileNotFoundError: return 0
    except Exception: return -1
    return int(d['a_number']) if isinstance(d, dict) and d.get('a_number') == d.get('zz_number') else -1


def file_of(folder, place):
    return os.path.join(folder, 'saves', 'autosave.json' if place == AUTO else 'save%02d.json' % int(place))


def moment(path):
    """What the end has left at a place that was just written."""
    say = {0: 'none', -1: 'cut'}
    return ', '.join('%s %s' % (n, say.get(whole(path + e), 'whole')) for n, e in (('file', ''), ('new', '.new'), ('old', '.old')))


def start(folder, seed):
    return subprocess.Popen([godot, '--headless', '--path', project, '--audio-driver', 'Dummy', '-s', 'port/killed_saves.gd', '--', folder.replace('\\', '/'), str(number)] + (['seed'] if seed else []),
                            stdin=subprocess.DEVNULL, stdout=errors, stderr=errors, creationflags=subprocess.CREATE_NO_WINDOW)


def wait_for(what, p, most=90):
    until = time.perf_counter() + most
    while time.perf_counter() < until and p.poll() is None:
        got = what()
        if got: return got
        time.sleep(0.001)
    return None


def judge(folder, saw, due, begun, nth):
    """Compares what the program found with what had been reported. due: (place or game of the autosave) -> number of the last finished one."""
    count['looks'] += 1
    count['told'] += len(saw['told'])
    for told in saw['told']: wrongs.append('end %d: told: %s' % (nth, told.replace('\n', ' ')))
    for when in ('before', 'after'):
        here = {}
        for place, (n, game) in saw[when].items():
            if n < 0:
                count['broken'] += 1; wrongs.append('end %d, %s mending: place %s is not whole' % (nth, when, place))
            key = place if int(place) > 0 else game
            here[key] = max(here.get(key, 0), n)
        for key, n in due.items():
            got = here.get(key, 0)
            if when == 'before':
                count['places_seen'] += 1
                count['same' if got == n else 'newer' if got > n else 'lost'] += 1
            if got < n:
                count['rests_lost'] += key in ('20', '21', 'rests')
                wrongs.append('end %d, %s mending: %s had %d, now %d' % (nth, when, key, n, got))
                keep = os.path.join(home, 'lost_%d' % nth)
                if not os.path.exists(keep): shutil.copytree(folder, keep)
            if got > begun: wrongs.append('end %d: %s has %d, which nobody has begun' % (nth, key, got))
    for key, n in due.items():                           # an unfinished one that is there may not be lost any more either
        for place, (m, game) in saw['after'].items():
            if (place if int(place) > 0 else game) == key: due[key] = max(due[key], m)


def notes(folder, name, since):
    """New lines of a file of notes: [[what, number, place, game]], and how many there are now."""
    all_ = lines(os.path.join(folder, name))
    return [l.split(' ', 4) for l in all_[since:]], len(all_)


began, folder, due, last = time.time(), None, {}, None
for nth in range(times + times // EACH + 2):
    if folder and (nth_in == EACH or count['ends'] >= times):      # the last look at this folder: it is started once more
        final = True
    else: final = False
    if folder is None:
        folder = os.path.join(home, 'saves_%d' % (count['ends'] // EACH)); os.makedirs(folder)
        due, nth_in, seen, at = {}, 0, 0, {'hand.txt': 0, 'auto.txt': 0}
    p = start(folder, nth_in == 0)
    looks = os.path.join(folder, 'look.txt')
    ok = wait_for(lambda: len(lines(looks)) > seen and lines(looks)[seen:], p)
    if not ok:
        count['stuck'] += 1; wrongs.append('end %d: the program did not begin' % count['ends']); p.kill(); p.wait(); break
    if ok[0].split()[1] != str(p.pid): count['wrong_process'] += 1
    looking = not final and nth_in and (dice.random() < 1 / 8)
    if not looking:
        said = wait_for(lambda: next((l for l in lines(looks)[seen:] if l.startswith('saw ')), None), p)
        if not said:
            count['stuck'] += 1; wrongs.append('end %d: the program did not finish looking' % count['ends']); p.kill(); p.wait(); break
        if nth_in: judge(folder, json.loads(said[4:]), due, number, count['ends'])
        if final:
            p.kill(); p.wait(); folder = None
            for name in at:
                for l in lines(os.path.join(home, 'saves_%d' % ((count['ends'] - 1) // EACH), name)): number = max(number, int(l.split()[1]) + 3)
            if count['ends'] >= times: break
            continue
        if nth_in == 0: wait_for(lambda: len(lines(os.path.join(folder, 'hand.txt'))) > 6, p)
        time.sleep(dice.uniform(0, 0.8))
        if how == 'aimed':
            place = dice.choice(['0', '1', '2', '3', '4', '5', '6'])
            path = file_of(folder, place)
            away = dice.random() < 0.6
            until = time.perf_counter() + 3
            while time.perf_counter() < until:           # as fast as it goes: the old file is away for a fraction of a thousandth of a second
                if (not os.path.exists(path)) if away else os.path.exists(path + '.new'): break
            if not away: time.sleep(dice.uniform(0, 0.004))
    else: time.sleep(dice.uniform(0, 0.12))
    p.kill(); p.wait()
    count['ends'] += 1; count['while_looking'] += bool(looking); nth_in += 1
    seen = len(lines(looks))
    busy = set()
    for name in at:
        new, at[name] = notes(folder, name, at[name])
        text = open(os.path.join(folder, name), 'rb').read()
        if text and not text.endswith(b'\n'):             # a line that was cut off: it counts as not written
            with open(os.path.join(folder, name), 'ab') as f: f.write(b'\n')
            at[name] += 1
        open_ = None
        for l in new:
            what, n, place, game = l[0], int(l[1]), l[2], l[3]
            number = max(number, n + 1)
            key = game if place == AUTO else place
            if what == 'begins': open_ = place
            else:
                open_ = None; count[what] += 1
                if what == 'finished': due[key] = n
                else: wrongs.append('end %d: number %d was not saved: %s' % (count['ends'], n, ' '.join(l[4:])))
        if open_: busy.add(open_)
    number += 3                                          # what was begun without a line of its own
    count['in_a_save'] += bool(busy)
    for place in busy:
        m = ('autosave: ' if place == AUTO else 'by hand: ') + moment(file_of(folder, place))
        moments[m] = moments.get(m, 0) + 1
    if count['ends'] % 20 == 0: print(count['ends'], 'ends,', round(time.time() - began), 's,', len(wrongs), 'remarks', flush=True)
print(json.dumps(count, indent=1))
for m, n in sorted(moments.items(), key=lambda x: -x[1]): print('%4d  %s' % (n, m))
print('\n'.join(wrongs[:60]))
print('killed_saves: %d ends, %d LOST, %d not whole, %.0f s' % (count['ends'], count['lost'], count['broken'], time.time() - began))
