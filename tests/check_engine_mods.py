"""check_engine_mods.py MODCHECK.EXE [--disc FOLDER] -- the engine's mod loader (player_mods.cpp in radiata-recomp/engine) against the converter, over all rooms.
Random moves, turns, sizes and hidden objects go through the C++; the placement of every object afterwards must be the one calculated here."""
import argparse, collections, glob, json, os, random, re, struct, subprocess, sys, tempfile
from concurrent.futures import ProcessPoolExecutor
import numpy as np
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, HERE + '/tools')
import roomfile as R, rooms
FLIP = np.diag([.01, -.01, -.01, 1.]); BACK = np.linalg.inv(FLIP)

# a room of the original: nodes, their names (a second of the same name gets _2), parents, places in the room, and where the tree begins
def read(b):
    at = {t: o for o, t, _ in reversed(list(R.chunks(b)))}
    starts = {o for o, t, _ in R.chunks(b) if t == 'FPS'}
    ns = R.nodes(b, at['FSS']); names = {}; count = collections.Counter()
    for i, n in enumerate(ns):
        if n['kind'] in (1, 8) and n['mesh'] in starts:
            k = R.name(n['name']); count[k] += 1
            names[i] = k if count[k] == 1 else '%s_%d' % (k, count[k])
    up = [struct.unpack_from('<i', b, at['FSS'] + n['at'] + 4)[0] if i else -1 for i, n in enumerate(ns)]
    return ns, names, up, [FLIP @ m @ BACK for m, _ in R.world(ns)], at['FSS']

# one batch of rooms with a mod made by chance, through the program: every object must be where the mod puts it. Gives (what is wrong, sums)
def work(job):
    exe, some = job; bad = []; tally = collections.Counter()
    with tempfile.TemporaryDirectory() as tmp:
        lines, plan = [], {}
        for room, f in some:
            b = open(f, 'rb').read(); ns, names, up, w, o = read(b); r = random.Random(room)
            ok = [i for i in names if np.isfinite(w[i]).all()]
            pick = r.sample(ok, min(4, len(ok))); par = [i for i in ok if i in up]; pick += [i for i in par[:1] if i not in pick]
            hide = [names[i] for i in r.sample(list(names), min(2, len(names)))]; move = {}; want = [x.copy() for x in w]
            for i in pick:
                m = dict(by=[round(r.uniform(-3, 3), 2) for _ in range(3)], turn=round(r.uniform(-180, 180), 1), size=round(r.uniform(.3, 4), 2))
                move[names[i]] = m; a = np.radians(m['turn']); c, s = np.cos(a), np.sin(a); p = want[i][:3, 3].copy(); T = np.eye(4)
                T[:3, :3] = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) * m['size']; T[:3, 3] = p + m['by'] - T[:3, :3] @ p
                # whether node k hangs under node i, or is it
                def below(k):
                    while k >= 0 and k != i: k = up[k] if k else -1
                    return k == i
                for k in range(len(ns)):
                    if below(k): want[k] = T @ want[k]
            os.makedirs('%s/m/x/rooms' % tmp, exist_ok=True)
            json.dump(dict(hide=hide, move=move), open('%s/m/x/rooms/%x.json' % (tmp, room), 'w', encoding='utf8'), ensure_ascii=bool(room & 1))
            out = '%s/%x.bin' % (tmp, room); lines.append('\t'.join((f, '%x' % room, tmp + '/m', out))); plan[room] = names, hide, len(move), want, up, out, w, len(b), pick
        p = subprocess.run([exe], input='\n'.join(lines).encode(), capture_output=True).stdout.decode('utf8')
        for part in p.split('ROOM ')[1:]:
            l = part.splitlines(); room = int(l[0], 16); names, hide, n, want, up, out, was, size, pick = plan[room]; tally['rooms'] += 1
            got = [x[2:] for x in l if x[:2] == 'N ']; told = [x for x in l if x[:2] == 'T ']; c = next(x for x in l if x[:2] == 'C ')
            if got != list(names.values()): bad.append('%x names differ: %s' % (room, [x for x in zip(got, names.values()) if x[0] != x[1]][:2])); continue
            if c != 'C %d 0' % (len(hide) + n) or told: bad.append('%x: %s %s' % (room, c, told[:2])); continue
            b = open(out, 'rb').read(); ns, _, _, w, o = read(b); tally['names'] += len(names)
            for i in names:
                if not np.isfinite(want[i]).all(): continue
                e = abs(w[i] - want[i]).max() / max(1, abs(want[i]).max()); tally['objects'] += 1
                if e > 2e-4:
                    k = i; uneven = False
                    while k > 0:
                        s = np.linalg.norm(was[k][:3, :3], axis=0); uneven |= s.max() - s.min() > 1e-3 * s.max(); k = up[k]
                    if uneven: tally['placed differently, under or in an unevenly stretched object'] += 1
                    else: bad.append('%x %s off by %.4g' % (room, names[i], e))
            for i, k in names.items():
                if k in hide and max(ns[i]['scale2']) > 2e-4: bad.append('%x %s not hidden' % (room, k))
            os.remove(out)
    return bad, tally

if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf8'); a = argparse.ArgumentParser(); a.add_argument('exe'); a.add_argument('--disc', default=os.environ.get('RADIATA_DISC')); a = a.parse_args()
    todo = []
    for r in os.listdir(HERE + '/data/rooms'):
        f = glob.glob('%s/kods/%04d_*/0002_*' % (a.disc, rooms.file_of(int(r, 16))))
        if f: todo.append((int(r, 16), f[0]))
    bad, tally = [], collections.Counter()
    with ProcessPoolExecutor(8) as ex:
        for b, t in ex.map(work, [(os.path.abspath(a.exe), todo[i::16]) for i in range(16)]): bad += b; tally += t
    print(dict(tally)); print(len(bad), 'wrong'); print('\n'.join(bad[:25])); sys.exit(bool(bad))
