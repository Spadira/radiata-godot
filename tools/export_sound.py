"""export_sound.py [--disc FOLDER] [--iso FILE] [--out FOLDER] [music | voices | speech | noises ...]
Turns the game's music, voices and noises into OGG files Godot plays (docs/sound.md and docs/music-format.md of radiata-decomp explain both formats):
  OUT/sound/music/9.ogg         piece 9, up to the place where it begins again
  OUT/sound/speech/KEY.ogg      a line of a scene: group x 1000 + line (command 74 of the scripts names the group)
  OUT/sound/voices/KEY.ogg, OUT/sound/voices2/KEY.ogg     shouts: number x 10000 + person, two files on the disc
  OUT/sound/noises/NAME.ogg     steps, doors, weapons, water; one file for all sets that hold the same (noises.py)
  OUT/sound/noises.json         sets: name of a set -> number -> file ("0" always there, "r163" of a room, "a10001" "b1" "c650030" by command 74, slots 1-6, 7, 9)
                                noises: file -> loudness, second to go back to (-1 = ends), loudness when it has no place
  OUT/sound/sound.json          music: seconds, where the loop begins (-1 = once); voices: seconds, loudness, when the mouth opens and shuts (1/60 s)
Needs ffmpeg; game_files/music.py unpacks the music."""
import argparse, json, os, struct, subprocess, sys, tempfile
from concurrent.futures import ProcessPoolExecutor
import told
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S, SECTOR = struct.unpack_from, 2048
SETS = {'a': (0x1b, 177), 'b': (0x1a, 178), 'c': (0x1f, 187)}      # sets that scripts load
VOICES = {'speech': (0x1e, 179), 'voices': (0x1d, 175), 'voices2': (0x1c, 176)}      # list in file 5, file with the sounds


# makes an OGG file with ffmpeg; it appears only when it is whole. how: what the data are
def ogg(path, how, data, quality):
    tmp = path[:-4] + '.tmp.ogg'
    subprocess.run(['ffmpeg', '-v', 'error', '-y', *how, '-i', '-', '-c:a', 'libvorbis', '-q:a', str(quality), '-fflags', '+bitexact', tmp], input=data, check=True)
    os.replace(tmp, path)


def oggs(rows):
    """several OGG files with one start of ffmpeg, which takes longer than a short voice does: rows of what ogg() takes. The bytes are the same as one by one"""
    if not rows:
        return
    with tempfile.TemporaryDirectory() as t:
        how, to = [], []
        for i, (path, form, data, quality) in enumerate(rows):
            with open('%s/%d' % (t, i), 'wb') as f:
                f.write(data)
            how += [*form, '-i', '%s/%d' % (t, i)]
            to += ['-map', '%d:a' % i, '-c:a', 'libvorbis', '-q:a', str(quality), '-fflags', '+bitexact', path[:-4] + '.tmp.ogg']
        subprocess.run(['ffmpeg', '-v', 'error', '-y', *how, *to], stdin=subprocess.DEVNULL, check=True)
    for path, *_ in rows:
        os.replace(path[:-4] + '.tmp.ogg', path)


# plays piece n into a file: its length and where it begins again, seconds, -1 = never
def music(job):
    n, iso, out = job
    sys.path[:0] = [os.path.join(HERE, 'tools', 'game_files')]
    import disc, music as M
    p = M.Piece(disc.Disc(iso).file(n + M.FIRST_FILE))
    wave, loop = p.play(), p.head.loop()
    ogg('%s/music/%d.ogg' % (out, n), ['-f', 's16le', '-ar', '48000', '-ac', '2'], wave.astype('<i2').tobytes(), 5)
    return n, [round(len(wave) / 48000, 5), -1 if loop is None else round(loop / 48000, 5)]


def mouth(b, q):
    """[opens, shuts, opens ...] in 1/60 s, from the table that lies behind a voice"""
    end = len(b)
    while q + 16 <= end and b[q:q + 4].strip(b'\0'):
        size, = S('<I', b, q + 4)
        at = b.find(b'VSC ', q, q + 64) if b[q:q + 4] == b'LIP ' else -1
        if at >= 0:
            _, n, times, values = S('<4I', b, at + 16)
            t, v = S('<%dH' % n, b, at + 16 + times), b[at + 16 + values:at + 16 + values + n]
            out, on = [], False
            for j in range(1, n):
                if bool(v[j - 1]) != on:                        # value j - 1 holds from time j - 1 to time j
                    out.append(t[j - 1])
                    on = not on
            if on:
                out.append(t[n - 1])
            return out
        if not size:
            break
        q += size
    return []


# lines or shouts: number -> length in seconds, loudness, how the mouth moves
# Only the low bit of byte one in each complete 16-byte frame marks the end.
_FLAGS = bytes(i & 1 for i in range(256))


def voice_end(pcm):
    flags = pcm[1:len(pcm) // 16 * 16:16].translate(_FLAGS)
    stop = flags.find(b'\x01')
    return 16 * (stop + 1 if stop >= 0 else len(flags))


def voice(job):
    kind, items, iso, start, out = job
    done, files = {}, []
    with open(iso, 'rb') as f:
        for key, at, size in items:
            f.seek(start * SECTOR + at)
            b = f.read(size)
            head, = S('<I', b, 4)
            if b[:4] != b'SEQW' or b[head:head + 4] != b'WAV ':
                continue
            total, first = S('<2I', b, head + 4)
            region = head + 32 + 4                               # one instrument with one region
            left, trans, fine, place = b[region + 12], *S('<2b', b, region + 14), S('<I', b, region + 16)[0]
            pcm = b[head + first + place:head + total]
            end = voice_end(pcm)
            rate = round(24012 * 2 ** ((60 + trans + fine / 64 - 47.21875) / 12))
            vag = struct.pack('>4s4I12x16s', b'VAGp', 0x20, 0, end, rate, b'voice') + pcm[:end]
            files.append(('%s/%s/%d.ogg' % (out, kind, key), ['-f', 'vag'], vag, 4))
            done[key] = [round(end / 16 * 28 / rate, 3), left, mouth(b, head + total)]
    oggs(files)
    return kind, done


def set_bytes(place, iso):
    """a sound set: of a room (a file) or from the disc (where, how long)"""
    if isinstance(place, str):
        return open(place, 'rb').read()
    with open(iso, 'rb') as f:
        f.seek(place[0])
        return f.read(place[1])


def everywhere(d):
    """where set 0 lies, which is always there: file 3 of the disc, read from the image"""
    return d.at[3][0] * SECTOR, d.at[3][1] * SECTOR


# set 0, whose instruments all others use too; read once in each process
def shared(iso, below, _have={}):
    import noises
    if below not in _have:
        _have[below] = noises.Set(set_bytes(below, iso))
    return _have[below]


def read_sets(job):
    """which file every number of some sets means"""
    import noises
    some, iso, below = job
    out = {}
    for name, place in some:
        b = set_bytes(place, iso)
        if b[:4] != b'SEQW':
            continue
        s = noises.Set(b, None if name == '0' else shared(iso, below))
        usual = max(set(s.table), key=s.table.count) if len(s.table) > 20 else None      # what stands for "nothing here": a tone nobody hears
        usual = usual if usual is not None and s.table.count(usual) > 5 else None
        out[name] = {n: s.key(n) for n, x in enumerate(s.table) if x != usual and x < s.head}
    return out


# plays noises of one set: name -> loudness, where it repeats (seconds, -1 = never), how loud its instrument is
def render(job):
    import noises
    import numpy as np
    name, place, wanted, iso, below, out = job
    s = noises.Set(set_bytes(place, iso), None if name == '0' else shared(iso, below))
    done, files = {}, []
    for n, key in wanted:
        r = s.play(n)
        if not r or np.abs(r[0]).max() < 8:
            continue
        wave, back, left = r
        top = float(np.abs(wave).max())
        files.append(('%s/noises/%s.ogg' % (out, key), ['-f', 's16le', '-ar', '48000', '-ac', '1'], np.round(wave * (30000 / top)).astype('<i2').tobytes(), 5))
        done[key] = [round(top / 30000, 5), round(back / 48000, 5) if back >= 0 else -1, round(63 * left / 64 * 128 / 16383, 4)]
    oggs(files)
    return done


def by_set(first, where, iso, below, out):
    """jobs for render out of {key: (set, number)}: up to 12 numbers of one set together"""
    sets = {}
    for key, (name, n) in first.items():
        sets.setdefault(name, []).append((n, key))
    return [(name, where[name], some[i:i + 12], iso, below, out) for name, some in sets.items() for i in range(0, len(some), 12)]


# every set of noises; what is the same in several sets becomes one file
def noises_of(d, iso, folder, out, pool):
    import glob, rooms
    sets = [('0', everywhere(d))]
    for room in sorted(rooms.FILES):
        for f in glob.glob('%s/kods/%04d_*/*SEQW.bin' % (folder, rooms.file_of(room)))[:1]:
            sets.append(('r%x' % room, f))
    for letter, (k, file) in SETS.items():
        sets += [('%s%d' % (letter, key), (d.at[file][0] * SECTOR + at, size)) for key, at, size in index(d, k)]
    below, names = sets[0][1], {}
    for x in pool.map(read_sets, [(sets[i::60], iso, below) for i in range(60)]):
        names.update(x)
    first = {}
    for name, _ in sets:
        for n, key in names.get(name, {}).items():
            first.setdefault(key, (name, n))
    where, done = dict(sets), {}
    for x in told.spread(pool, render, by_set(first, where, iso, below, out)):
        done.update(x)
    names = {name: {n: key for n, key in x.items() if key in done} for name, x in names.items()}
    json.dump({'sets': {k: v for k, v in names.items() if v}, 'noises': done}, open(out + '/noises.json', 'w'), separators=(',', ':'))
    print('noises: %d sets, %d numbers, %d different, %d heard, %d go on for ever' % (len(names), sum(map(len, names.values())), len(first), len(done), sum(v[1] >= 0 for v in done.values())))


def index(d, k):
    """[(key, place, size)] of a list with keys"""
    import export_people as E
    b = E.piece(d.list, k)
    h, = S('<I', b, 4)
    n, step = h & 0xffff, h >> 16 & 15
    places, keys = S('<%dI' % n, b, 8), S('<%dI' % (n - 1), b, 8 + 4 * n)
    return [(keys[i], places[i] << step, places[i + 1] - places[i] << step) for i in range(n - 1) if places[i + 1] > places[i]]


if __name__ == '__main__':
    import export_people as E
    a = argparse.ArgumentParser()
    a.add_argument('what', nargs='*')
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    out = a.out + '/sound'
    d = E.Image(a.iso, a.disc)
    what = a.what or ['music', *VOICES, 'noises']
    for x in what:
        os.makedirs(out + '/' + x, exist_ok=True)
    found = json.load(open(out + '/sound.json')) if os.path.exists(out + '/sound.json') else {}
    with ProcessPoolExecutor(told.WORKERS) as pool:
        tunes = pool.map(music, [(n, a.iso, out) for n in range(1, 135)]) if 'music' in what else []
        jobs = []
        for kind in what:
            if kind in VOICES:
                k, file = VOICES[kind]
                items = index(d, k)
                jobs += [(kind, items[i:i + 40], a.iso, d.at[file][0], out) for i in range(0, len(items), 40)]
                found[kind] = {}
        for kind, some in pool.map(voice, jobs):
            found[kind].update(some)
        if 'music' in what:
            found['music'] = dict(tunes)
        if 'noises' in what:
            noises_of(d, a.iso, a.disc, out, pool)
    json.dump(found, open(out + '/sound.json', 'w'), separators=(',', ':'))
    told.tell()
    for kind, x in found.items():
        print('%s: %d, %.0f minutes%s' % (kind, len(x), sum(v[0] for v in x.values()) / 60, '' if kind == 'music' else ', %d with a mouth table' % sum(bool(v[2]) for v in x.values())))
