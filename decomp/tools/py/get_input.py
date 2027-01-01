"""get_input.py ISO -- takes the programs of the game out of your own disc image and writes them where the tools of this folder look for them: ../recomp/input.
They are the game itself: keep them on your computer. The key of the scrambled ones is worked out from the same disc (tools/game_files/disc_key.py of this repository)."""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import disc, rs

# file of the disc, and the name the tools know it by (the numbers in the names are its place and its size)
SWAPPED = ('sle_lba856417_v3_111488.bin', 'sle_lba856448_v3_260096.bin', 'sle_lba856510_v3_475392.bin', 'sle_lba856619_v3_153600.bin', 'sle_lba856651_v3_48768.bin')


def main(iso):
    os.makedirs(os.path.join(rs.INPUT, 'overlays'), exist_ok=True)
    d = disc.Disc(iso)

    def put(name, data):
        with open(os.path.join(rs.INPUT, name), 'wb') as f: f.write(data)
        print('%8d %s' % (len(data), name))

    folder, at = d.read(*struct.unpack_from('<I4xI', d.read(16, 2048), 158)), 0      # the start program is an ordinary file in the first folder
    while folder[at] and not folder[at + 33:].startswith(b'SLUS_212.62'): at += folder[at]
    put('SLUS_212.62', d.read(*struct.unpack_from('<I4xI', folder, at + 2)))
    # the plain names are the images as they lie in memory, with room behind them
    put('overlay_1a2380.bin', disc.unpack(d.file(2)).ljust(1961472, b'\0'))
    part = [disc.unpack(d.file(n)) for n in range(27, 32)]
    for name, data in zip(SWAPPED, part): put('overlays/' + name, data)
    for name, n, size in (('overlay_381180', 1, 476800), ('overlay_381180_battle', 2, 476800), ('overlay_3f5800', 3, 153600), ('overlay_3f5800_battle', 4, 153600)):
        put(name + '.bin', part[n].ljust(size, b'\0'))


if __name__ == '__main__':
    if len(sys.argv) != 2: sys.exit(__doc__)
    main(sys.argv[1])
