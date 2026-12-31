"""export_sound_borrowed.py [--out FOLDER] : noises of the set that is always there which play on instruments of the room's set.
The sound program looks for an instrument in every set it holds, so these sound only in rooms whose set brings them; read by itself, set 0 has none for them.
  data/sound/borrowed/KEY.ogg   the waves
  data/sound/borrowed.json      {'rooms': {number: [rooms, hex]}, 'files': {number: key}, 'limits': {number: [group, importance, rounds]}, 'noises': {key: [gain, second the loop goes back to or -1, how far left]}}
sound.gd takes these in those rooms and noises.json elsewhere, where some sound with half their instruments. Needs RADIATA_DISC, RADIATA_ISO and ffmpeg; a few seconds. It only writes files of its own."""
import argparse, glob, json, os
import numpy as np
import export_people as E
import export_sound as X, export_sound_limits as L, noises, rooms


def lend(shared, room):
    """set 0 finds instruments in its own set first, then in the room's"""
    shared.bank_of = lambda i: shared.bank if i in shared.bank.of else room.bank


def main():
    """Finds the numbers set 0 cannot play alone, who lends them their instruments, and renders each once"""
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=X.HERE + '/data')
    out, disc = a.parse_args().out + '/sound', os.environ['RADIATA_DISC']
    iso = os.environ['RADIATA_ISO']
    s = noises.Set(X.set_bytes(X.everywhere(E.Image(iso, disc)), iso))
    short = []                                                       # numbers that lack an instrument
    for n, x in enumerate(s.table):
        if x < s.head:
            s.missing = set()
            s.key(n)
            if s.missing:
                short.append(n)
    os.makedirs(out + '/borrowed', exist_ok=True)
    where, names, rows, limits = {}, {}, {}, {}
    for room in sorted(rooms.FILES):
        for f in glob.glob('%s/kods/%04d_*/*SEQW.bin' % (disc, rooms.file_of(room)))[:1]:
            lend(s, noises.Set(X.set_bytes(f, None), s))
            for n in short:
                s.missing = set()
                key = s.key(n)
                if s.missing:
                    continue
                if names.setdefault(n, key) != key:
                    raise SystemExit('number %d sounds different in room %x' % (n, room))
                where.setdefault(n, []).append('%x' % room)
                if key in rows:
                    continue
                wave, back, left = s.play(n)
                group, importance = X.S('<HB', s.b, 0x20 + s.table[n] + 6)
                if group:
                    limits[n] = [group, importance, L.lasts(s, n)]
                top = float(np.abs(wave).max())
                X.ogg('%s/borrowed/%s.ogg' % (out, key), ['-f', 's16le', '-ar', '48000', '-ac', '1'], np.round(wave * (30000 / top)).astype('<i2').tobytes(), 5)
                rows[key] = [round(top / 30000, 5), round(back / 48000, 5) if back >= 0 else -1, round(63 * left / 64 * 128 / 16383, 4)]      # as render of export_sound.py
    json.dump({'rooms': where, 'files': names, 'limits': limits, 'noises': rows}, open(out + '/borrowed.json', 'w', newline='\n'), separators=(',', ':'))
    print('borrowed noises: %d of %d that lack an instrument, %d waves' % (len(names), len(short), len(rows)))


if __name__ == '__main__':
    main()
