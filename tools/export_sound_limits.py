"""export_sound_limits.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
How many noises of one kind sound at once. Every noise of the game carries a group and an importance (docs/sound-processor.md of radiata-decomp, 4.1 and 4.2, "Limit"):
  OUT/sound/limits.json    name of a set (as in noises.json) -> number -> [group, importance, rounds of 1/60 s it counts as sounding; -1 = until it is ended]
                           and for the single files "speech", "voices", "voices2": key -> [group, importance]
A noise whose group is 0 has no limit and is left out. Run it after export_sound.py; it takes about a minute."""
import argparse, collections, glob, json, os, struct
from concurrent.futures import ProcessPoolExecutor
import export_sound as X, noises, rooms
import told
S = struct.unpack_from


def lasts(s, n):
    """rounds until the last channel of noise n has ended, from where the driver counts it no more (Sound_CheckLimit); -1 = it begins again for ever"""
    e = 0x20 + s.table[n]
    size, _, _, _, many, _, form = S('<IHHBBBB', s.b, e)
    end = 0
    for o in S('<%dI' % many, s.b, e + 12):
        if o:
            _, rounds, over = noises.unroll(noises.events(s.b, e + 12 + o, form, min(e + size + 8, s.head)), 3600)
            if rounds:
                return -1
            end = max(end, over)
    return end


def read(job):
    """group, importance and length of every noise of some sets"""
    some, iso, below = job
    out = {}
    for name, place, wanted in some:
        s = noises.Set(X.set_bytes(place, iso), None if name == '0' else X.shared(iso, below))
        x = {}
        for n in wanted:
            group, importance = S('<HB', s.b, 0x20 + s.table[int(n)] + 6)
            if group:
                x[n] = [group, importance, lasts(s, int(n))]
        if x:
            out[name] = x
    return out


def of_voices(d, iso):
    """the same for speech and shouts: kind -> key -> [group, importance]"""
    out = {}
    with open(iso, 'rb') as f:
        for kind, (k, file) in X.VOICES.items():
            x = out[kind] = {}
            for key, at, size in X.index(d, k):
                f.seek(d.at[file][0] * X.SECTOR + at)
                b = f.read(0x40)
                if b[:4] == b'SEQW':
                    e = 0x20 + S('<I', b, 0x24)[0] if S('<I', b, 0x20)[0] == 0xffffffff else 0x20      # with a table, or the sound at once
                    group, importance = S('<HB', b, e + 6)
                    if group:
                        x[key] = [group, importance]
    return out


if __name__ == '__main__':
    import export_people as E
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=X.HERE + '/data')
    a = a.parse_args()
    d = E.Image(a.iso, a.disc)
    known = json.load(open(a.out + '/sound/noises.json'))['sets']
    places = {'0': X.everywhere(d)}
    for room in rooms.FILES:
        for f in glob.glob('%s/kods/%04d_*/*SEQW.bin' % (a.disc, rooms.file_of(room)))[:1]:
            places['r%x' % room] = f
    for letter, (k, file) in X.SETS.items():
        for key, at, size in X.index(d, k):
            places['%s%d' % (letter, key)] = (d.at[file][0] * X.SECTOR + at, size)
    jobs = [(name, places[name], list(x)) for name, x in known.items()]
    out = {}
    with ProcessPoolExecutor(told.WORKERS) as pool:
        for x in pool.map(read, [(jobs[i::60], a.iso, places['0']) for i in range(60)]):
            out.update(x)
    voices = of_voices(d, a.iso)
    print({kind: '%d keys, %d groups' % (len(x), len({v[0] for v in x.values()})) for kind, x in voices.items()})
    out.update(voices)
    json.dump(out, open(a.out + '/sound/limits.json', 'w'), separators=(',', ':'))
    groups = collections.Counter('%x' % v[0] for x in out.values() for v in x.values())
    print('limits: %d sets, %d noises; groups %s' % (len(out), sum(map(len, out.values())), dict(groups.most_common(40))))
