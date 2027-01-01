"""Shared access to the retail images and the function list.

Everything is read from ..\\recomp: input\\ holds the ELF and the decrypted
overlay images (get_input.py takes them from your own disc), ps2recomp\\radiata_functions.csv the validated function list (built from
the game's own .mwcats table at 0x0016A6FC plus a flow walk for frameless leaves).
"""
import csv, os, struct

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
RECOMP = os.path.join(os.path.dirname(ROOT), 'recomp')
INPUT = os.path.join(RECOMP, 'input')

ELF_TEXT = (0x100000, 0x280, 0x7e300)   # vaddr, file offset, size (text + data)
OVERLAYS = (('overlay_1a2380', 0x1a2380, False), ('overlay_381180', 0x381180, True),
            ('overlay_3f5800', 0x3f5800, True))
REGIONS = (('elf', 0x100000, 0x1a2380), ('ovl_1a2380', 0x1a2380, 0x381180),
           ('ovl_381180', 0x381180, 0x3f5800), ('ovl_3f5800', 0x3f5800, 0x41b000),
           ('ovl_381180_a', 0x10381180, 0x103f5800),
           ('ovl_381180_b', 0x20381180, 0x203f5800), ('ovl_3f5800_b', 0x203f5800, 0x2041b000))

# Two address ranges are swap banks: the game loads one of several images into each.
# input\overlays has all of them as SLE files (0x40-byte header: id, load address, text
# size, data size; then text, then data). To give every function one address, an image
# other than the default is addressed with a digit in front:
#     0x0038xxxx / 0x003fxxxx   the default pair (banks 3 and 5; the overlay_*.bin files)
#     0x1038xxxx                bank 2, the small image for 0x381180
#     0x2038xxxx / 0x203fxxxx   the battle pair (banks 4 and 6)
# so f_20381200 is the function at 0x00381200 of the battle image. Only the name of the
# function being defined carries the digit; what it calls is named by its real address.
SWAP = {(0, 0x381180): 'sle_lba856448_v3_260096.bin', (0, 0x3f5800): 'sle_lba856619_v3_153600.bin',
        (1, 0x381180): 'sle_lba856417_v3_111488.bin',
        (2, 0x381180): 'sle_lba856510_v3_475392.bin', (2, 0x3f5800): 'sle_lba856651_v3_48768.bin'}
SWAP_REGION = {(0, 0x381180): 'ovl_381180', (0, 0x3f5800): 'ovl_3f5800', (1, 0x381180): 'ovl_381180_a',
               (2, 0x381180): 'ovl_381180_b', (2, 0x3f5800): 'ovl_3f5800_b'}


def swap_image(which, base):
    key = ('swap', which, base)
    if key not in _cache:
        _cache[key] = open(os.path.join(INPUT, 'overlays', SWAP[which, base]), 'rb').read()
    return _cache[key]


def _s16(v):
    v &= 0xffff
    return v - 0x10000 if v & 0x8000 else v


def sweep(which, base):
    """[(address, size)] of the functions in a swap-bank image, found by walking its text.

    A function runs to the first `jr $ra` that no earlier branch jumps past; padding to the
    next one is skipped; a `j` + `addiu a0` pair on its own is a thunk. Against the validated
    list for bank 5 this finds 752 of 756 starts.
    """
    d = swap_image(which, base)
    text = struct.unpack_from('<I', d, 12)[0]
    out, pos, end = [], 0x40, 0x40 + text
    first, last = struct.unpack_from('<2I', d, 0x18)            # functions to run when the image is started; they lie behind its data
    late = [struct.unpack_from('<I', d, a - base)[0] - base for a in range(first, last, 4)]
    while pos < end or late:
        if pos >= end:
            pos = late.pop(0)
            if any(o[0] == (which << 28) + base + pos for o in out):
                pos = end
                continue
            end = len(d)
        while pos < end and d[pos:pos + 4] == b'\0\0\0\0':
            pos += 4
        if pos + 8 <= end:
            j, add = struct.unpack_from('<2I', d, pos)
            if j >> 26 == 2 and add >> 16 == 0x2484 and add & 0x8000:
                out.append(((which << 28) + base + pos, 8))     # a this-adjusting thunk
                pos += 8
                continue
        far, i, ok = pos, pos, False
        while i < end and i - pos < 0x8000:
            op = struct.unpack_from('<I', d, i)[0]
            top = op >> 26
            if top in (4, 5, 6, 7, 0x14, 0x15, 0x16, 0x17) or (top == 1 and (op >> 16 & 31) in (0, 1, 2, 3, 0x10, 0x11)) \
                    or (top == 0x11 and (op >> 21 & 31) == 8):
                far = max(far, i + 4 + _s16(op) * 4)
            if op == 0x03e00008 and i >= far:
                ok = True
                i += 8
                break
            i += 4
        if not ok:
            if end == len(d):
                break
            pos = end                                           # only padding was left
            continue
        out.append(((which << 28) + base + pos, i - pos))
        pos = i
        if end == len(d):
            pos = end
    return out
# The game's own code in the ELF. Below it are Sony's GCC-built libraries (sd-saved
# registers, syscall stubs, no `lui $at`), which stay as asm; the boundary was read off the
# code style of each function. The gap after it is the MSL runtime and libm; the short tail
# is static-initialisation glue.
ELF_GAME = ((0x123940, 0x142b00), (0x14e110, 0x14e398))

# The first overlay opens with more GCC-built library code (registers saved with `sd`,
# functions not padded to 16 bytes); the game's MWCC code starts after it.
OVL_LIBRARY = (0x1a2380, 0x1acfc0)

# VU microcode and tables in the middle of the first overlay's text; the function list
# counts the first 200 KB of it as code.
OVL_DATA = (0x3272b8, 0x373300)

def is_game(addr):
    if OVL_LIBRARY[0] <= addr < OVL_LIBRARY[1]:
        return False
    if addr >= 0x1a2380:
        return True
    return any(lo <= addr < hi for lo, hi in ELF_GAME)

_cache = {}

def images(overlay_set=''):
    """[(base, bytes, name)] for the ELF and the three overlay ranges."""
    if overlay_set not in _cache:
        elf = open(os.path.join(INPUT, 'SLUS_212.62'), 'rb').read()
        out = [(ELF_TEXT[0], elf[ELF_TEXT[1]:ELF_TEXT[1] + ELF_TEXT[2]], 'elf')]
        for name, base, has_set in OVERLAYS:
            fn = name + (overlay_set if has_set else '') + '.bin'
            out.append((base, open(os.path.join(INPUT, fn), 'rb').read(), name))
        _cache[overlay_set] = out
    return _cache[overlay_set]

def read(addr, size, overlay_set=''):
    if addr >> 28:
        which, real = addr >> 28, addr & 0x0fffffff
        base = 0x3f5800 if real >= 0x3f5800 else 0x381180
        data = swap_image(which, base)
        if not base <= real < base + len(data):
            raise KeyError(f'0x{addr:08x} is in no loaded image')
        return data[real - base:real - base + size]
    for base, data, _ in images(overlay_set):
        if base <= addr < base + len(data):
            return data[addr - base:addr - base + size]
    raise KeyError(f'0x{addr:08x} is in no loaded image')

def word(addr, overlay_set=''):
    return struct.unpack('<I', read(addr, 4, overlay_set))[0]

def region(addr):
    for name, lo, hi in REGIONS:
        if lo <= addr < hi:
            return name
    return '?'

def _trim(addr, size):
    """size without the alignment padding the list counts after the last instruction."""
    try:
        w = struct.unpack('<%dI' % (size // 4), read(addr, size & ~3))
    except KeyError:
        return size
    n = len(w)
    while n and w[n - 1] == 0:
        n -= 1
    # a nop in the delay slot of the closing jump is code, not padding
    if n and n < len(w) and (w[n - 1] == 0x03e00008 or w[n - 1] >> 26 in (2, 3) or w[n - 1] >> 16 == 0x1000):
        n += 1
    return n * 4 if n else size

def bounded(f):
    """True if f starts after a return and ends in one, in the default images.

    The list for the swap bank at 0x381180 is the union of several images loaded at the
    same address, so most of its rows are not functions in the image read here.
    """
    try:
        w = struct.unpack('<%dI' % (f['size'] // 4), read(f['addr'], f['size'] & ~3))
        a = f['addr']
        if 0x03e00008 not in w[-2:]:
            return False
        if a == 0x381180:
            return True
        if word(a - 8) == 0x03e00008:
            return True
        while word(a - 4) == 0:
            a -= 4
        prev = word(a - 8)
        return prev == 0x03e00008 or prev >> 26 == 2 or prev >> 16 == 0x1000
    except (KeyError, struct.error):
        return False

def functions():
    """[{addr, size, region}] sorted by address, for every known function."""
    if 'funcs' not in _cache:
        out = []
        with open(os.path.join(RECOMP, 'ps2recomp', 'radiata_functions.csv')) as f:
            rows = [(int(r['Start'], 16), int(r['Size'])) for r in csv.DictReader(f)]
        rows = sorted(r for r in rows if r[0] < 0x381180)   # the list mixes the swap banks' images together
        i = 0
        while i < len(rows):
            a, n = rows[i]
            # the list cuts a function longer than 8192 bytes into pieces of that size
            while n % 8192 == 0 and i + 1 < len(rows) and rows[i + 1][0] == a + n:
                i += 1
                n += rows[i][1]
            if a == OVL_DATA[0] - 8:
                n = 8                            # a thunk; the pieces after it are the data block
            while n > 8:
                # a this-adjusting thunk (`j f; addiu a0, a0, -N`) the list glued to what follows
                try:
                    j, add = struct.unpack('<2I', read(a, 8))
                except KeyError:
                    break
                if not (j >> 26 == 2 and add >> 16 == 0x2484 and add & 0x8000):
                    break
                out.append(dict(addr=a, size=8, region=region(a)))
                a, n = a + 8, n - 8
                while n > 0 and read(a, 4) == b'\0\0\0\0':
                    a, n = a + 4, n - 4
            if n > 0:
                out.append(dict(addr=a, size=_trim(a, n), region=region(a)))
            i += 1
        for k in range(len(out) - 2, -1, -1):
            # A piece that ends on a conditional branch is cut before the branch's delay slot: 0x2d79f0
            # was listed as 3 instructions, its `addiu $sp` as the start of the next function.
            f, g = out[k], out[k + 1]
            if f['addr'] + f['size'] == g['addr'] and f['region'] == g['region']:
                w = struct.unpack('<I', read(g['addr'] - 4, 4))[0]
                if w >> 26 in (4, 5, 6, 7, 0x14, 0x15, 0x16, 0x17) and not (w >> 26 in (4, 0x14) and not w >> 16 & 0x3ff):
                    f['size'] += g['size']
                    del out[k + 1]
        for (which, base), name in SWAP_REGION.items():
            out.extend(dict(addr=a, size=n, region=name) for a, n in sweep(which, base))
        out.sort(key=lambda r: r['addr'])
        _cache['funcs'] = out
    return _cache['funcs']

def function_at(addr):
    """The function whose body contains addr, or None."""
    import bisect
    fs = functions()
    i = bisect.bisect_right([f['addr'] for f in fs], addr) - 1
    if i >= 0 and fs[i]['addr'] <= addr < fs[i]['addr'] + fs[i]['size']:
        return fs[i]
    return None
