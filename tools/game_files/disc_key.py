"""disc_key.py [--again] -- the key of the scrambled files, out of the player's own disc: the title, the menus and the other programs of the game, and its films, are scrambled with it.
It stands in no file of this repository. The game does not carry it in one piece either: when it starts (StartUp of the original) it asks the sound processor for four numbers, which lie turned
over in the program of that processor (disc file 1), and mixes each with two numbers of the start program: number x first + second, with the arithmetic of the PlayStation 2. This does the
same, tries the result on a scrambled file, and keeps it in data/disc_key.bin on this computer. That file is made from the disc like all of data/: do not pass it on.
Needs RADIATA_ISO. --again works it out anew, which it also does when the one that is there does not fit. It never shows the key."""
import importlib.util, os, struct, sys
import rs

HERE = os.path.dirname(os.path.abspath(__file__))
FILE = os.path.join(HERE, '..', '..', 'data', 'disc_key.bin')
SOUND, COMMANDS, ANSWER = 1, 7, 0xd28                                          # file with the programs of the sound processor, which of them takes the commands, where its four numbers lie
MIXER = 0x142b18                                                               # the two numbers for each, in the small program the start program gives to a vector unit
TRIED = 27                                                                     # a scrambled file to try it on: the program of the title
_key = None


def _disc():
    """disc.py of this folder, by its path: tools/ has another one of that name, and some tools use both"""
    spec = importlib.util.spec_from_file_location('disc_for_key', os.path.join(HERE, 'disc.py'))
    disc = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(disc)
    return disc


def _number(word):
    """a word of 32 bits as the number it stands for"""
    return struct.unpack('<f', struct.pack('<I', word))[0]


def _cut(x):
    """a number as a word of 32 bits, what is too fine for it cut off: that machine never rounds up"""
    word, = struct.unpack('<I', struct.pack('<f', x))
    return word - 1 if abs(_number(word)) > abs(x) else word


def _mix(word, first, second):
    """word x first + second. Next to a number that is far larger the other one counts for nothing, not even when it is cut"""
    product = _number(_cut(_number(word) * _number(first)))
    if abs(product) * 2 ** 25 < abs(_number(second)):
        return second
    return _cut(product + _number(second))


def from_disc(iso):
    """the 16 bytes, worked out from the image of the disc"""
    disc = _disc()
    d, at = disc.Disc(iso).file(SOUND), 0
    for _ in range(COMMANDS):                                                  # its programs hang one behind the other
        at += struct.unpack_from('<I', d, at + 12)[0]
    program, words = disc.unpack(d, at), []
    head, size, many = struct.unpack_from('<I', program, 28)[0], *struct.unpack_from('<2H', program, 42)
    for kind, begins, address, _, length in (struct.unpack_from('<5I', program, head + size * i) for i in range(many)):
        if kind == 1 and address <= ANSWER < address + length:
            words = [w ^ 0xffffffff for w in struct.unpack_from('<4I', program, begins + ANSWER - address)]
    pairs = struct.unpack('<16I', rs.read(MIXER, 64, iso))[::2]                 # an instruction stands behind each
    return struct.pack('<4I', *(_mix(w, *pairs[2 * i:2 * i + 2]) for i, w in enumerate(words)))


def fits(key, iso):
    """does a scrambled file open with it? With a wrong one it does not come out at its length, or not at its end"""
    disc = _disc()
    d = disc.Disc(iso).file(TRIED)
    try:
        disc.unpack(d, 0, key, exact=True)
        return d[:3] == b'SLE'
    except (ValueError, IndexError, struct.error):
        return False


def key(again=False):
    """the key: from data/disc_key.bin, or from the disc, and then it is kept there"""
    global _key
    if _key and not again:
        return _key
    iso = os.environ.get('RADIATA_ISO', '')
    if not again and os.path.isfile(FILE):
        with open(FILE, 'rb') as f:
            _key = f.read()
        if len(_key) == 16:
            return _key
    if not os.path.isfile(iso):
        sys.exit('The key of the scrambled files is read from your own disc, and there is no image at RADIATA_ISO: set it in local.cmd.')
    try:
        _key = from_disc(iso)
    except (ValueError, IndexError, struct.error, OverflowError, UnboundLocalError):
        _key = b''
    if not _key or not fits(_key, iso):
        sys.exit('The key of the scrambled files does not come out of this disc image right. Is it a whole, unchanged image of the American edition, SLUS-21262?')
    os.makedirs(os.path.dirname(FILE), exist_ok=True)
    with open(FILE, 'wb') as f:
        f.write(_key)
    return _key


if __name__ == '__main__':
    if set(sys.argv[1:]) - {'--again'}:
        sys.exit(__doc__)
    if not fits(key('--again' in sys.argv), os.environ.get('RADIATA_ISO', '')):
        key(True)
    print('the key of the scrambled files is there: data/disc_key.bin')
