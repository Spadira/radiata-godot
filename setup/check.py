"""check.py DOWNLOAD.zip --data DATA --iso IMAGE --godot GODOT.EXE [--japan IMAGE] [--word WORD ..] -- looks through every file of the download, also inside zips, the finished program's pack and compiled Python:
  1. nothing private: the name of this user and computer, this folder, the e-mail of git, the folders of IMAGE and GODOT; --word: more of them
  2. no key: that of DATA/disc_key.bin in any usual way of writing it
  3. nothing of the game: no piece of the disc images or of DATA
Says what kinds of files there are, and ends with 1 if something is found."""
import argparse, base64, collections, getpass, io, os, pathlib, socket, struct, subprocess, sys, tempfile, zipfile
from concurrent.futures import ThreadPoolExecutor
import numpy as np
HERE = pathlib.Path(__file__).resolve().parent


def files(path, godot):
    """(name, content) of everything in a zip, zips in it opened too, and packs"""
    with zipfile.ZipFile(path) as z:
        for n in z.namelist():
            b = z.read(n)
            yield n, b
            if b[:4] == b'PK\3\4':
                for m, c in files(io.BytesIO(b), godot):
                    yield n + '/' + m, c
            if n.endswith('.pck'):
                with tempfile.TemporaryDirectory() as t:
                    pack, out = pathlib.Path(t, 'a.pck'), pathlib.Path(t, 'open')
                    pack.write_bytes(b)
                    r = subprocess.run([godot, '--headless', '--path', t, '-s', str(HERE / 'check_pack.gd'), '--', str(pack), str(out)], capture_output=True, stdin=subprocess.DEVNULL, env=dict(os.environ, APPDATA=t, LOCALAPPDATA=t))
                    if b'LAID OPEN' not in r.stdout:
                        raise SystemExit('the pack could not be opened: ' + (r.stdout + r.stderr).decode('utf8', 'replace')[-800:])
                    for p in sorted(out.rglob('*')):
                        if p.is_file():
                            yield n + '/' + p.relative_to(out).as_posix(), p.read_bytes()


def private(words, folders):
    """what must not be found: word -> the forms of it, in small letters"""
    git = [subprocess.run(['git', '-C', str(HERE), 'config', 'user.email'], capture_output=True, text=True).stdout.strip()]
    homes = [str(pathlib.Path.home()), str(HERE.parent.parent), *folders]
    out = {}
    for w in [getpass.getuser(), socket.gethostname(), *git, *homes, *words]:
        if len(w) > 3:
            forms = {w, w.replace('\\', '/'), w.replace('\\', '\\\\')}
            out[w] = [x for f in forms for x in (f.lower().encode('utf8'), f.lower().encode('utf-16-le'), f.lower().encode('utf-32-le'))]
    return out


def key_forms(key):
    """the key as it may be written"""
    words = struct.unpack('<%dI' % (len(key) // 4), key)
    turned = struct.pack('>%dI' % len(words), *words)
    out = [key, key[::-1], turned, base64.b64encode(key)[:20]]
    for k in (key, key[::-1], turned):
        out += [k.hex().encode(), ' '.join('%02x' % c for c in k).encode(), ', '.join('0x%02x' % c for c in k).encode(), ','.join(map(str, k)).encode(), ', '.join(map(str, k)).encode()]
    return out + [b'%08x' % w for w in words] + [b'%d' % w for w in words]


class Pieces:
    """finds pieces of 24 bytes, taken every 512 bytes out of the game's files, at any place of other files"""
    def __init__(self):
        self.all = []

    def add(self, b):
        """takes the pieces of one block"""
        a = np.frombuffer(b[:len(b) // 512 * 512], 'u1').reshape(-1, 512)[:, 64:88] if len(b) >= 512 else np.zeros((0, 24), 'u1')
        if len(a):
            a = a[(np.diff(np.sort(a, 1), axis=1) != 0).sum(1) > 15]             # those with at least 17 different bytes: no empty or even places
            self.all.append(a.copy())

    def ready(self):
        """sorts them"""
        a = np.unique(np.concatenate(self.all).copy().view([('a', '<u8'), ('b', '<u8'), ('c', '<u8')]).ravel(), axis=0)
        self.first, self.rows = a['a'].copy(), a
        self.mark = np.zeros(1 << 27, bool)
        self.mark[self.first & 0x7ffffff] = True

    def inside(self, b):
        """how many of them are in b"""
        found = 0
        for turn in range(8):
            n = (len(b) - turn) // 8
            if n < 3:
                continue
            a = np.frombuffer(b, '<u8', n, turn)
            at = np.nonzero(self.mark[a[:-2] & 0x7ffffff])[0]
            i = np.searchsorted(self.first, a[at])
            i[i == len(self.first)] = 0
            good = (self.first[i] == a[at]) & (self.rows['b'][i] == a[at + 1]) & (self.rows['c'][i] == a[at + 2])
            found += int(good.sum())
        return found


def main():
    """the three tests"""
    p = argparse.ArgumentParser(); p.add_argument('zip'); p.add_argument('--data', required=True); p.add_argument('--iso', required=True); p.add_argument('--japan'); p.add_argument('--godot', required=True); p.add_argument('--word', nargs='*', default=[]); a = p.parse_args()
    names, keys = private(a.word, [os.path.dirname(a.iso), os.path.dirname(a.godot)]), key_forms(open(a.data + '/disc_key.bin', 'rb').read()[:16])
    pieces = Pieces()
    for image in filter(None, (a.iso, a.japan)):
        with open(image, 'rb') as f:
            while b := f.read(64 << 20):
                pieces.add(b)
    # Overlap small-file reads on Windows, with a bounded queue. Read large
    # files separately to avoid retaining several full movies at once.
    paths = [pathlib.Path(at, f) for at, _, names in os.walk(a.data) for f in names]
    with ThreadPoolExecutor(max_workers=12) as pool:
        for start in range(0, len(paths), 64):
            batch = paths[start:start + 64]
            small = []
            for path in batch:
                if path.stat().st_size > 1 << 20:
                    pieces.add(path.read_bytes())
                else:
                    small.append(path)
            for block in pool.map(pathlib.Path.read_bytes, small):
                pieces.add(block)
    pieces.ready()
    print('%d pieces of the game to look for' % len(pieces.first))
    # the test itself is tried: a file of the data must be found
    # figures.json is mostly numeric IDs and has no eligible high-diversity
    # blocks. Use the item table, which also contains names and descriptions.
    some = pathlib.Path(a.data, 'battle', 'things.json').read_bytes()
    if not pieces.inside(b'xyz' + some):
        raise SystemExit('check.py does not find what it should')
    kinds, wrong, many, size = collections.Counter(), [], 0, 0
    for name, b in files(a.zip, a.godot):
        many, size, small = many + 1, size + len(b), b.lower()
        kinds[pathlib.PurePath(name).suffix.lower()] += 1
        wrong += ['%s: holds "%s"' % (name, w) for w, forms in names.items() if any(f in small for f in forms) or w.lower() in name.lower()]
        wrong += ['%s: holds the key' % name for k in keys if k in b or k in small][:1]
        if n := pieces.inside(b):
            wrong.append('%s: %d pieces of the game' % (name, n))
    print('%d files, %.0f MB: %s' % (many, size / 1e6, ', '.join('%s %d' % x for x in kinds.most_common())))
    print('\n'.join(wrong) or 'nothing of the game, no key, nothing private')
    sys.exit(bool(wrong))


if __name__ == '__main__':
    main()
