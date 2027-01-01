"""Pictures (FIS), flat animations (PAF1), letters, and what the browser of the console shows (files 6 and 7). Chapter: docs/formats/pictures.md"""
import zlib
from common import S, SECTOR, u16, u32, need, zeros, at, mark

# ---------------------------------------------------------------- FIS

def send(d, t, wide, high, size, what):
    """The ready transfer (SendTags) at t for the graphics chip, 80 bytes, then the dots or colours. Gives the list and the register BITBLTBUF"""
    need(not any(d[t:t + 16]), 'first row is not zero', t)
    tag, names = S('<2Q', d, t + 0x10); need(tag == 0x1000000000008004 and names == 0xe, 'GIF tag for four registers', t)   # 4 rows of (value, register), last packet, A+D
    (buf, r0), (pos, r1), (reg, r2), (way, r3) = (S('<2Q', d, t + 0x20 + 16 * i) for i in range(4))
    need((r0, r1, r2, r3) == (0x50, 0x51, 0x52, 0x53) and pos == 0 and way == 0, 'registers 50 to 53', t)
    need(reg == wide | high << 32, 'size in register 52', t, reg); need(buf & 0xffffffff == 0 and buf >> 32 & 0x3fff == 0, 'place must be empty', t)
    n = size // 16; need(size % 16 == 0 and size > 0, 'size', size)
    need(S('<4I', d, t + 0x60) == (0, 0, 0x11000000, 0x51000000 + n + 1), 'VIF commands FLUSHA, DIRECT', t)
    need(S('<2Q', d, t + 0x70) == (0x0800000000008000 | n, 0), 'GIF tag for the picture', t)
    return [(t, 16, 'SendTags: free row'), (t + 16, 16, 'SendTags: GIF tag, 4 registers'), (t + 32, 64, 'SendTags: registers 50 51 52 53'), (t + 96, 16, 'SendTags: VIF FLUSHA, DIRECT'), (t + 112, 16, 'SendTags: GIF tag, image'),
            (t + 128, size, what)], buf

BITS = {0: 32, 1: 24, 2: 16, 10: 16, 0x13: 8, 0x1b: 8, 0x14: 4, 0x24: 4, 0x2c: 4}

def fis(d, p=0):
    """One FIS piece at p: head 10, PictureHead 20, filler, palette with its transfer, PictureDots 10, filler, dots with their transfer"""
    need(d[p:p + 4] == b'FIS\0', 'no FIS', p); length, back, following = S('<3I', d, p + 4); end = p + 16 + length; need(end <= len(d), 'longer than the file', end)
    h = p + 16; flags, colours, name, number, dots, psize, ptags, pform, z1, z2 = S('<HH5IHHI', d, h); need(z1 == z2 == 0, 'end of the head', h)
    L = [(p, 16, 'piece head'), (h, 32, 'PictureHead')]; q = h + 32
    def filler(q):                                                    # the first byte says how long it is
        n = d[q]; need(n and n % 16 == 0 and q + n <= end, 'filler', q, n); need(not any(d[q + 1:q + n]), 'filler is not empty', q); return [(q, n, 'filler')], q + n
    if colours:
        need(flags & 0x8000 and psize == 4 * colours and pform == 0, 'palette', flags, psize)
        a, q = filler(q); L += a; need(q == h + ptags, 'transfer of the palette', q)
        wide = 16 if colours <= 256 else 32 if colours <= 1024 else 48 if colours <= 1280 else 64
        a, buf = send(d, q, wide, colours // wide, psize, 'palette, 4 bytes a colour'); need(buf == 1 << 48, 'palette register', buf); L += a; q += 128 + psize
    else: need(not flags & 0x8000 and psize == 0 and ptags == 0, 'no palette', flags)
    if dots == 0: need(q == end, 'only a palette', q); return L, dict(end=end, next=following, back=back)
    need(q == h + dots, 'PictureDots', q); w, hi, size, tags, form, wb, hb = S('<HHIIHBB', d, q); L.append((q, 16, 'PictureDots')); q += 16
    a, q = filler(q); L += a; need(q == h + tags, 'transfer of the dots', q); need((q - p) % 128 == 0 or p % 128, 'dots not on 80', q)
    packed = flags & 0x2000; need(flags & 0x5fff in (0x1000, 0x1001, 0x1002, 0x1003, 0x1004, 0x3000, 0x3001, 0x3002), 'flags', flags)
    bits = BITS[form]; tw, th = (w * 2, hi * (32 // bits) // 2) if packed and bits < 16 else (w, hi * 2) if packed else (w, hi)
    need(size == tw * th * bits // 8, 'size of the dots', size, tw, th, bits); need(flags & 7 == {32: 4, 24: 3, 16: 2, 8: 1, 4: 0}[bits], 'kind in the flags', flags, form)
    need(1 << wb >= tw and 1 << hb >= th and (1 << wb - 1 < tw or wb == 1) and (1 << hb - 1 < th or hb == 1), 'powers of two', wb, hb, tw, th)
    a, buf = send(d, q, w, hi, size, 'dots, %d bit' % bits); need(buf >> 56 == (0 if packed else form), 'format in register 50', buf >> 56); need(buf >> 48 & 63 == max(1, (w + 63) // 64), 'width in register 50', buf >> 48 & 63, w)
    L += a; q += 128 + size; need(q == end, 'end', q, end)
    return L, dict(end=end, next=following, back=back, wide=tw, high=th, format=form, packed=packed, colours=colours, flags=flags)

def FIS(d):
    """Files 4, 189-192, 195, 205: one picture; 199: many, each at the start of a sector. Behind it the unpacker's piece can be longer than the picture"""
    L, p = [], 0
    while True:
        a, m = fis(d, p); L += a; need(m['next'] == 0, 'a piece follows', p); q = m['end']; p = -(-q // SECTOR) * SECTOR
        if p >= len(d) or d[p:p + 4] != b'FIS\0': break
        L += zeros(d, q, p, 'free up to the sector')
    if len(d) > q: L.append((q, len(d) - q, 'unused: left over behind the picture'))
    return L

# ---------------------------------------------------------------- PAF1

KINDS = (('flags', 2), ('order', 1), ('place', 1), ('texture place', 1), ('middle', 1), ('size', 1), ('scale', 2), ('colour', 1), ('texture', 1), ('turn', 1), ('corner colours', 4), ('blending', 1), ('filter', 1))

def PAF1(d):
    """Flat animation: AnimationHead 10, then keys, each with changes of sprites"""
    need(d[:4] == b'PAF1', 'no PAF1'); flags, z1, length, sprites, last, z2 = S('<6H', d, 4); need(z1 == z2 == 0 and not flags & 0x1fff and flags >> 14 < 3, 'head', flags); need(sprites, 'no sprites')
    L = [(0, 16, 'AnimationHead')]; q = 16; before = 0; time = -1
    while True:
        t, count, back, on = S('<HHII', d, q); need(back == before and time <= t <= length, 'key', q); L.append((q, 12, 'key head')); e = q + 12; time = t
        for _ in range(count):
            n, z, mask = S('<HHI', d, e); need(n < sprites and z == 0 and mask < 1 << 26, 'change', e); L.append((e, 8, 'change: sprite, mask')); e += 8
            for k, (name, words) in enumerate(KINDS):
                how = mask >> 2 * k & 3; need(how < 3, 'mask', e)
                if how: L.append((e, 4 * words, name + (' added' if how == 2 else ''))); e += 4 * words
        if not on: break
        need(q + 4 * on == e, 'way to the next key', q); before = on; q = e
    need(4 * last == q - 16, 'place of the last key', last); need(e == len(d), 'end', e); return L

# ---------------------------------------------------------------- letters (file 26)

def LETTERS(d):
    """Entries 0, 2, 3: letters of 32 x 32 dots, 4 bit, lower half of a byte first"""
    need(len(d) % 512 == 0, 'size'); return [(i, 512, 'letter, 32 x 32 dots of 4 bit') for i in range(0, len(d), 512)]
def LETTER_CODES(d):
    """Entries 10, 11: which letter is which, Shift-JIS, first byte first"""
    L = []
    for i in range(0, len(d), 2): d[i:i + 2].decode('cp932'); need(d[i] >= 0x81, 'letter', i); L.append((i, 2, 'Shift-JIS code of a letter'))
    return L
def WIDTHS(d):
    """Entries 22, 23: width of each letter in dots"""
    need(all(0 < x <= 32 for x in d), 'width'); return [(0, len(d), 'width of a letter, u8')]

# ---------------------------------------------------------------- files 6 and 7

def PNG(d):
    """File 7: pictures for the browser of the console"""
    need(d[:8] == b'\x89PNG\r\n\x1a\n', 'no PNG'); L = [(0, 8, 'PNG mark')]; p = 8; z = b''
    while True:
        n, = S('>I', d, p); t = d[p + 4:p + 8]; need(zlib.crc32(d[p + 4:p + 8 + n]) == S('>I', d, p + 8 + n)[0], 'checksum', p); L.append((p, 12 + n, 'PNG ' + t.decode())); p += 12 + n
        if t == b'IHDR': w, h, bits, kind = S('>IIBB', d, 16)
        if t == b'IDAT': z += d[p - 4 - n:p - 4]
        if t == b'IEND': break
    need(len(zlib.decompress(z)) == h * (1 + (w * bits * {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[kind] + 7) // 8), 'dots'); return L + zeros(d, p, len(d), 'free')
def SETTINGS(d):
    """Files 6 and 7: text with name = value lines, UTF-8. One of them has a line with letters alone in front"""
    p, L = 0, []
    for line in d.split(b'\r\n'):
        if line: need(b' = ' in line or p == 0 and line == b'PS2X', 'line', p); line.decode('utf-8'); L.append((p, min(len(line) + 2, len(d) - p), 'setting'))
        p += len(line) + 2
    return L

def ICON(d):
    """File 6: icon of a save as the browser of the console wants it: head, corners, motion, packed picture of 128 x 128 dots of 16 bit"""
    version, shapes, kind, one, corners = S('<3IfI', d); need(version == 0x10000 and kind & 8 and one == 1 and corners % 3 == 0, 'head'); L = [(0, 20, 'icon head')]; n = 8 * shapes + 16; p = 20 + n * corners
    L += [(20 + n * i, n, 'corner: place in each shape, direction, texture place, colour') for i in range(corners)]
    mark, length, speed, start, frames = S('<IIfII', d, p); need(mark == 1, 'motion'); L.append((p, 20, 'motion: length, speed, start, frames')); p += 20
    for _ in range(frames): shape, keys = S('<2I', d, p); need(shape < shapes, 'shape'); L.append((p, 8 + 8 * keys, 'frame: shape, keys of time and share')); p += 8 + 8 * keys
    size = u32(d, p); L.append((p, 4, 'picture: packed length')); p += 4; end = p + size; dots = 0; need(end == len(d), 'end', end)
    while p < end:
        n = u16(d, p); lone = 0x10000 - n if n >= 0xff00 else 1; dots += lone if n >= 0xff00 else n; L += [(p, 2, 'picture: how many'), (p + 2, 2 * lone, 'picture: dots')]; p += 2 + 2 * lone
    need(dots == 128 * 128, 'dots', dots); return L

READERS = {'FIS': (mark('FIS'), FIS), 'PAF1': (mark('PAF1'), PAF1), 'letters': (at(26, 0, '0 2 3'), LETTERS), 'letter codes': (at(26, 0, '10 11'), LETTER_CODES), 'letter widths': (at(26, 0, '22 23'), WIDTHS),
           'PNG': (at(7, 0, '-0 -1'), PNG), 'settings': (lambda r: r['file'] == 7 and r['piece'] == '-2' or r['file'] == 6 and r['piece'] in ('-0', '-1'), SETTINGS), 'icon': (at(6, 0, '-2'), ICON)}
