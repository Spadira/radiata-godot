"""export_movies.py [FOLDER] [--iso FILE] [-n N ...] -- the films inside scenes (command 7c) from your own disc, picture and sound, as the port plays them: FOLDER/N.ogv and FOLDER/long.json (seconds of each,
to its last picture: with that a film is over, whatever sound is left; Movie_Update).
Film N, 1 to 9, is file N + 7 of the disc. FOLDER is data/films if it is not named; a film that is there already is left as it is. Needs ffmpeg and the image of the disc (--iso or RADIATA_ISO);
game_files/music.py opens the packed sound.

A film on the disc is scrambled (Movie_Unscramble 001aea50). Below that it is a usual MPEG-2 stream. Its sound is a private stream: after ff 90 00 comes the channel, 0 = plain samples (films 1 to 5), 1024 of the
left side and then 1024 of the right, over and over, not in turns as players expect; 1 = packed in the same way as the music (films 6 to 9; Movie_TakeSoundA and B, Stream_PlayFilm). Both have 48000 samples a second, two sides."""
import argparse, json, os, shutil, struct, subprocess, sys, tempfile, wave
from concurrent.futures import ProcessPoolExecutor
import numpy as np
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(HERE, 'tools', 'game_files'))
import disc, disc_key, music, told
# what the eight words of a block are mixed with, on top of the key of the program files
WORDS = [0x432f96439f773428, 0x7726fdc15439f654, 0x35f437939fff7ccd, 0x64327fccdf7ef358, 0x5432678932464312, 0xccdefacd32432146, 0x43299f7658321943, 0x7739fd014df73254]

BLOCK = 1024                                                         # samples of one side that lie together in plain sound


def clear(b):
    """a film as it is on the disc -> an MPEG stream. Blocks of 64 bytes: mixed with the key, then less 57 and less the number of the block, 0 to 31 over and over"""
    d = np.frombuffer(b, '<u8').reshape(-1, 8)
    key = np.resize(np.frombuffer(disc_key.key(), '<u8'), 8) ^ np.array(WORDS, '<u8')
    with np.errstate(over='ignore'):
        return ((d ^ key) - np.uint64(57) - (np.arange(len(d), dtype='<u8') % 32)[:, None]).astype('<u8').tobytes()


def sound(b):
    """the sound of an MPEG stream: samples, two sides"""
    parts, i = {0: [], 1: []}, 0
    while (i := b.find(b'\0\0\1', i)) >= 0 and i + 10 < len(b):
        kind = b[i + 3]
        if kind == 0xba:                                             # head of a pack
            i += 14 + (b[i + 13] & 7)
        elif kind >= 0xbb:                                           # a packet with its length
            size = struct.unpack_from('>H', b, i + 4)[0]
            if kind == 0xbd:
                at = i + 9 + b[i + 8]
                if b[at:at + 3] != b'\xff\x90\0':
                    raise ValueError('an unknown kind of sound')
                parts[b[at + 3]].append(b[at + 4:i + 6 + size])
            i += 6 + size
        else:
            i += 4
    if parts[1]:
        return music.Piece(b''.join(parts[1])).play().astype('<i2')
    plain = b''.join(parts[0])
    whole = len(plain) // (4 * BLOCK) * BLOCK
    return np.frombuffer(plain, '<i2', whole * 2).reshape(-1, 2, BLOCK).transpose(0, 2, 1).reshape(-1, 2)


def film(n, d, to):
    """makes one film; it appears only when it is whole"""
    whole = clear(d.file(n + 7))
    with tempfile.TemporaryDirectory() as t:
        picture, noise, out = os.path.join(t, 'film.mpg'), os.path.join(t, 'film.wav'), os.path.join(to, '%d.tmp.ogv' % n)
        open(picture, 'wb').write(whole)
        with wave.open(noise, 'wb') as w:
            w.setparams((2, 2, 48000, 0, 'NONE', ''))
            w.writeframes(sound(whole).tobytes())
        # every picture whole (-g 1): with others between, ffmpeg's libtheora writes broken blocks
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-threads', '1', '-filter_threads', '1', '-i', picture, '-i', noise, '-map', '0:v', '-map', '1:a', '-vf', 'yadif=0:0:1', '-pix_fmt', 'yuv420p', '-c:v', 'libtheora', '-q:v', '8', '-g', '1', '-c:a', 'libvorbis', '-q:a', '6', '-fflags', '+bitexact', out], stdin=subprocess.DEVNULL, check=True)
    os.replace(out, os.path.join(to, '%d.ogv' % n))


def one(job):
    """one film, for a process of its own"""
    n, iso, to = job
    film(n, disc.Disc(iso), to)


def length(path):
    """seconds to the last picture"""
    return float(subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v', '-show_entries', 'stream=duration', '-of', 'csv=p=0', path], stdin=subprocess.DEVNULL, capture_output=True, text=True, check=True).stdout)


if __name__ == '__main__':
    p = argparse.ArgumentParser(); p.add_argument('folder', nargs='?', default=os.path.join(HERE, 'data', 'films')); p.add_argument('--iso', default=os.environ.get('RADIATA_ISO')); p.add_argument('-n', type=int, nargs='*', default=range(1, 10)); a = p.parse_args()
    if not shutil.which('ffmpeg'):                                       # the rest of SETUP goes on
        print('No ffmpeg: films left out')
        sys.exit()
    os.makedirs(a.folder, exist_ok=True)
    with ProcessPoolExecutor(told.WORKERS) as pool:                       # the encoder uses one processor for each film
        list(pool.map(one, [(n, a.iso, a.folder) for n in a.n if not os.path.exists('%s/%d.ogv' % (a.folder, n))]))
    longs = {n: round(length('%s/%d.ogv' % (a.folder, n)), 3) for n in range(1, 10) if os.path.exists('%s/%d.ogv' % (a.folder, n))}
    json.dump(longs, open(a.folder + '/long.json', 'w', newline='\n'))
    print(longs)
