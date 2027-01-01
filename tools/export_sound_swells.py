"""export_sound_swells.py [--out FOLDER] : the noises whose volume or pitch moves while a note sounds (steps that swell, wind, creaking).
Also those whose score is longer than 1200 ticks.
An export made before noises.py followed such controls holds them flat, or, when they begin at volume 0, not at all. This renders just those anew:
  data/sound/swells/KEY.ogg   the waves
  data/sound/swells.json      {'sets': {set: {number: key}} what noises.json lacks, 'noises': {key: [gain, second the loop goes back to or -1, how far left]}}
sound.gd lays both over noises.json. Needs RADIATA_DISC and RADIATA_ISO, and runs after export_sound.py; about a minute."""
import argparse, glob, json, os, shutil
from concurrent.futures import ProcessPoolExecutor
from struct import unpack_from as S
import export_sound as X, noises
import told


def moving(s, n):
    """whether a control moves while a note of number n of set s sounds, or its score is a long one: older exports cut that off and never began it again"""
    e = 0x20 + s.table[n]
    size, _, _, _, many, _, form = S('<IHHBBBB', s.b, e)
    for o in S('<%dI' % many, s.b, e + 12):
        if o:
            score, rounds, end = noises.unroll(noises.events(s.b, e + 12 + o, form, min(e + size + 8, s.head)), 1200)
            if end > 1200 and not rounds or any(v['louds'] or v['keys'] for v in noises.voices(score, s.find)):
                return True
    return False


def read(job):
    """[(name of a set, place)] -> {name: {number: key}} of its moving noises"""
    some, iso, below = job
    out, known = {}, {}
    for name, place in some:
        b = X.set_bytes(place, iso)
        if b[:4] != b'SEQW':
            continue
        s = noises.Set(b, None if name == '0' else X.shared(iso, below))
        usual = max(set(s.table), key=s.table.count) if len(s.table) > 20 else None      # stands for "nothing here", as in export_sound.py
        for n, x in enumerate(s.table):
            if x >= s.head or x == usual and s.table.count(x) > 5:
                continue
            k = s.key(n)
            if k not in known:
                known[k] = moving(s, n)
            if known[k]:
                out.setdefault(name, {})[n] = k
    return out


def main():
    """Finds the moving noises of every set and renders each of them once. --out: the folder data, for a trial another one that has a sound/noises.json"""
    import export_people as E, rooms
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=X.HERE + '/data')
    iso, disc, out = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'], a.parse_args().out + '/sound'
    d = E.Image(iso, disc)
    sets = [('0', X.everywhere(d))]              # the same list as noises_of of export_sound.py
    for room in sorted(rooms.FILES):
        for f in glob.glob('%s/kods/%04d_*/*SEQW.bin' % (disc, rooms.file_of(room)))[:1]:
            sets.append(('r%x' % room, f))
    for letter, (k, file) in X.SETS.items():
        sets += [('%s%d' % (letter, key), (d.at[file][0] * X.SECTOR + at, size)) for key, at, size in X.index(d, k)]
    below, where, names = sets[0][1], dict(sets), {}
    old, work = json.load(open(out + '/noises.json')), out + '/swells_work'
    os.makedirs(work + '/noises', exist_ok=True)
    os.makedirs(out + '/swells', exist_ok=True)
    with ProcessPoolExecutor(told.WORKERS) as pool:
        for x in pool.map(read, [(sets[i::40], iso, below) for i in range(40)]):
            names.update(x)
        first = {}
        for name, _ in sets:
            for n, key in names.get(name, {}).items():
                first.setdefault(key, (name, n))
        rows = {}
        for x in pool.map(X.render, X.by_set(first, where, iso, below, work)):
            rows.update(x)
    rows = {key: rows[key] for key in first if key in rows}
    for key in rows:
        shutil.move('%s/noises/%s.ogg' % (work, key), '%s/swells/%s.ogg' % (out, key))
    os.rmdir(work + '/noises')
    os.rmdir(work)
    lacks = {}
    for name, some in names.items():
        for n, key in some.items():
            if key in rows and str(n) not in old['sets'].get(name, {}):
                lacks.setdefault(name, {})[n] = key
    json.dump({'sets': lacks, 'noises': rows}, open(out + '/swells.json', 'w', newline='\n'), separators=(',', ':'))
    print('moving noises: %d, heard %d, of them new %d; %d numbers in %d sets had none' % (len(first), len(rows), sum(k not in old['noises'] for k in rows), sum(map(len, lacks.values())), len(lacks)))


if __name__ == '__main__':
    main()
