"""export_effects.py [--disc FOLDER] [--out FOLDER]
Every picture on the disc, each once: particles (halos, fire, dust, sparks, spells) and trails may show any of them, also one that belongs to a figure.
  OUT/textures/<key>.png   as for rooms and figures, so a mod replaces them the same way
  OUT/effects.json         CRC-32 of the picture as it lies in the game's memory -> key; how the bridge knows it again"""
import argparse, glob, hashlib, json, os, zlib
from concurrent.futures import ProcessPoolExecutor
from PIL import Image
import roomfile as R
from export_room import HERE
import told


# every picture in a file, found by its mark: checksum -> picture, None = cannot be read
def pictures(path):
    b = open(path, 'rb').read()
    out, f = {}, b.find(b'FIS\0')
    while f >= 0:
        size = R.S('<I', b, f + 4)[0] if f + 8 <= len(b) else 0
        if 0x40 < size <= len(b) - f - 16:
            mark = zlib.crc32(b[f + 16:f + 16 + size])
            if mark not in out:
                try:
                    out[mark] = R.picture(b, f)
                except (KeyError, ValueError, IndexError, R.struct.error):      # another make of picture, not used by particles
                    out[mark] = None
        f = b.find(b'FIS\0', f + 16)
    return out


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    files = glob.glob(a.disc + '/kods/*/*.bin')
    if not files:
        raise SystemExit('No extracted disc at %r: set RADIATA_DISC' % a.disc)
    found = {}
    with ProcessPoolExecutor(told.WORKERS) as pool:
        for one in pool.map(pictures, files, chunksize=20):
            found.update(one)
    os.makedirs(a.out + '/textures', exist_ok=True)
    index, strange = {}, 0
    for mark, p in sorted(found.items()):
        if p is None:
            strange += 1
            continue
        key = hashlib.sha1(p.tobytes() + str(p.shape).encode()).hexdigest()[:12]
        index['%08x' % mark] = key
        path = '%s/textures/%s.png' % (a.out, key)
        if not os.path.exists(path):
            Image.fromarray(p, 'RGBA').save(path)
    json.dump(index, open(a.out + '/effects.json', 'w'), indent=0)
    print('%d pictures, %d of another make' % (len(index), strange))
