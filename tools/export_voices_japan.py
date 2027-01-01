"""export_voices_japan.py [--iso FILE] [--out FOLDER] [--lines] -- the Japanese voices, from your own Japanese disc (SLPM-65800), beside the English ones. What is played stays the American game.
Both discs number their voices alike, so each Japanese one is found by the number of the English one:
  FOLDER/sound/japanese/speech, voices, voices2/NUMBER.ogg   lines, cries, volty attacks; only those that differ from the American disc
  FOLDER/sound/japanese/noises/KEY.ogg                       cries that lie in the sets of noises of people and scenes
  FOLDER/sound/japanese.json   {kind: {number: [seconds, loudness, mouth, places it takes, [group, importance]]}, 'sets': {set: {number: KEY}}, 'noises': {KEY: as in noises.json},
                               'limits': {set: {number: [group, importance, rounds]}} where it is not that of limits.json, [] = none}
The list is written last: without it the game offers no Japanese voices. Nothing of the English ones is changed. FOLDER is data/ if it is not named and must have its sound already.
Needs RADIATA_ISO (the American disc), RADIATA_ISO_JAPAN or --iso, and ffmpeg."""
import argparse, glob, json, os, shutil, sys
from concurrent.futures import ProcessPoolExecutor
from struct import unpack_from as S
import export_people as E, export_sound as X, export_sound_limits as L, export_voice_places as P, noises
import told
from unpack_disc import SECTOR, listed, places

PROGRAM = b'SLPM_658.00'                                                       # name of the start program: which disc it is
MISSING = 17                                                                   # the exporters count the files along the American disc, which has none with this number: from there on theirs are one less


class Disc:
    """as much of a disc as the exporters of sound ask for: f, at (number as they count -> first sector, sectors), list (file 5)"""
    def __init__(self, iso, at):
        self.f, self.at = open(iso, 'rb'), at
        self.list = self.read(5)

    def read(self, n):
        """a whole file"""
        self.f.seek(self.at[n][0] * SECTOR)
        return self.f.read(self.at[n][1] * SECTOR)


def wrong_disc(iso):
    """why this is not the disc that is needed, '' = it is"""
    if not iso:
        return 'RADIATA_ISO_JAPAN is not set in local.cmd: the image of your own Japanese disc.'
    if not os.path.isfile(iso):
        return 'There is no image at RADIATA_ISO_JAPAN (%s).' % iso
    with open(iso, 'rb') as f:
        if PROGRAM not in f.read(4 << 20):
            return 'RADIATA_ISO_JAPAN is not an image of Radiata Stories, Japanese edition (SLPM-65800).'
    return ''


def japanese(iso):
    """the Japanese disc; its list of files has the form and the place of the American one"""
    return Disc(iso, {n - (n > MISSING): x for n, x in listed(iso).items() if n != MISSING})


def limit_of(b):
    """[group, importance] of a single voice, as export_sound_limits.of_voices reads it"""
    e = 0x20 + S('<I', b, 0x24)[0] if S('<I', b, 0x20)[0] == 0xffffffff else 0x20
    return list(S('<HB', b, e + 6))


def samples(b):
    """what is heard of a voice, without what the disc has behind it"""
    head, = S('<I', b, 4)
    return b[:head + S('<I', b, head + 4)[0]]


def other_voices(ours, theirs):
    """{kind: [(number, place, size)]} of those that are not the same on both discs"""
    out = {}
    for kind, (k, file) in X.VOICES.items():
        here = {key: (at, size) for key, at, size in X.index(ours, k)}
        for key, at, size in X.index(theirs, k):
            if key not in here:
                told.note('voices only the Japanese disc has', kind)
                continue
            rows = []
            for d, (p, z) in ((ours, here[key]), (theirs, (at, size))):
                d.f.seek(d.at[file][0] * SECTOR + p)
                rows.append(samples(d.f.read(z)))
            if rows[0] != rows[1]:
                out.setdefault(kind, []).append((key, at, size))
    return out


def sets_of(job):
    """{set: {number: (KEY, limit)}} of some sets of one disc"""
    some, iso, below = job
    out = {}
    for name, place in some:
        b = X.set_bytes(place, iso)
        if b[:4] != b'SEQW':
            continue
        s, x = noises.Set(b, X.shared(iso, below)), {}
        for n, at in enumerate(s.table):
            if at < s.head:
                group, importance = S('<HB', b, 0x20 + at + 6)
                x[n] = s.key(n), [group, importance, L.lasts(s, n)] if group else []
        out[name] = x
    return out


def places_of_sets(d):
    """{set: (where, how long)} of the sets that scripts load; those of rooms hold no voices"""
    return {'%s%d' % (letter, key): (d.at[file][0] * SECTOR + at, size) for letter, (k, file) in X.SETS.items() for key, at, size in X.index(d, k)}


def main():
    """reads both discs, renders what differs, writes the list last"""
    a = argparse.ArgumentParser()
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO_JAPAN', ''))
    a.add_argument('--out', default=X.HERE + '/data')
    a.add_argument('--lines', action='store_true', help='only what is spoken, which needs nothing of the English sound; the next call without it does the rest')
    a = a.parse_args()
    lines = a.out + '/sound/japanese_lines.json'
    ours_iso = os.environ.get('RADIATA_ISO', '')
    wrong = wrong_disc(a.iso) or ('' if shutil.which('ffmpeg') else 'ffmpeg is not in the PATH (ffmpeg.org).') \
        or ('' if a.lines or os.path.exists(a.out + '/sound/sound.json') else 'The English voices are not there yet: run SETUP.cmd with the American disc first.')
    if wrong:
        sys.exit('No Japanese voices: %s The game works without them.' % wrong)
    ours, theirs = Disc(ours_iso, places(ours_iso)), japanese(a.iso)
    out = a.out + '/sound/japanese'
    for x in (*X.VOICES, 'noises'):
        os.makedirs(out + '/' + x, exist_ok=True)
    found = {kind: {} for kind in X.VOICES}
    with ProcessPoolExecutor(told.WORKERS) as pool:
        if os.path.exists(lines) and not a.lines:                           # made before, by a call with --lines
            found, jobs = json.load(open(lines)), []
        else:
            jobs = [(kind, items[i:i + 40], a.iso, theirs.at[X.VOICES[kind][1]][0], out) for kind, items in other_voices(ours, theirs).items() for i in range(0, len(items), 40)]
        for (kind, items, *_), (_, some) in zip(jobs, pool.map(X.voice, jobs)):
            for key, at, size in items:
                if key in some:
                    theirs.f.seek(theirs.at[X.VOICES[kind][1]][0] * SECTOR + at)
                    b = theirs.f.read(min(size, 0x400))
                    found[kind][key] = some[key] + [P.places_of(b), limit_of(b)]
        if a.lines:
            with open(lines + '.new', 'w', newline='\n') as f:
                json.dump(found, f, separators=(',', ':'))
            os.replace(lines + '.new', lines)
            return
        rows = []
        for d, iso in ((ours, ours_iso), (theirs, a.iso)):
            items, x = list(places_of_sets(d).items()), {}
            for some in pool.map(sets_of, [(items[i::40], iso, X.everywhere(d)) for i in range(40)]):
                x.update(some)
            rows.append(x)
        here, there = rows
        sets, limits, first = {}, {}, {}
        for name, x in there.items():
            for n, (key, limit) in x.items():
                if n not in here.get(name, {}):
                    continue
                if key != here[name][n][0]:
                    sets.setdefault(name, {})[n] = key
                    first.setdefault(key, (name, n))
                if limit != here[name][n][1]:
                    limits.setdefault(name, {})[n] = limit
        usual = {key for name in ('noises', 'swells') if os.path.exists('%s/sound/%s.json' % (a.out, name)) for key in json.load(open('%s/sound/%s.json' % (a.out, name)))['noises']}
        where, done = places_of_sets(theirs), {}
        for x in pool.map(X.render, X.by_set({key: x for key, x in first.items() if key not in usual}, where, a.iso, X.everywhere(theirs), out)):
            done.update(x)
        done = {key: done[key] for key in first if key in done}
    found |= {'sets': {name: {n: key for n, key in x.items() if key in done or key in usual} for name, x in sets.items()}, 'noises': done, 'limits': limits}
    fresh = a.out + '/sound/japanese.json.new'
    with open(fresh, 'w', newline='\n') as f:
        json.dump(found, f, separators=(',', ':'))
    os.replace(fresh, a.out + '/sound/japanese.json')
    if os.path.exists(lines):
        os.remove(lines)
    told.tell()
    for kind in X.VOICES:
        print('%s: %d, %.0f minutes' % (kind, len(found[kind]), sum(v[0] for v in found[kind].values()) / 60))
    print('cries in noises: %d numbers in %d sets, %d waves' % (sum(map(len, sets.values())), len(sets), len(done)))


if __name__ == '__main__':
    main()
