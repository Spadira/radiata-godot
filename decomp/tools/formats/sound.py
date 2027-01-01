"""Sound sets and voices (SEQW with WAV and LIP), music, films, modules of the sound processor. Chapter: docs/formats/sound.md"""
import binascii, collections, struct
from common import S, disc, need, mark, whole, zeros

# ---------------------------------------------------------------------------------------------------- sound sets: SEQW and WAV

def length(d, p, end):
    """Length in groups of 7 bits, highest first; bit 7 = more follows -> (value, place behind)."""
    v = 0
    while True:
        need(p < end, 'length over the end')
        v, p, more = v << 7 | d[p] & 127, p + 1, d[p] & 128
        if not more:
            return v, p


def events(d, p, end, form, seen):
    """The events of one channel up to b0 7f -> place behind them."""
    while True:
        need(p < end, 'events run out of the sound')
        state = d[p]
        wait, p = length(d, p + 1, end)
        if state < 0x80:                                        # note: length (form 1: it is the wait), velocity
            if form != 1:
                _, p = length(d, p, end)
            need(p < end, 'note over the end')
            p += 1
            continue
        need(state in (0xb0, 0xc0) or state >= 0xe0, 'event %x' % state)
        need(p + 2 <= end, 'event over the end')
        a, b = d[p], d[p + 1]
        p += 2
        if state == 0xc0:
            seen.add(a + b * 128)
        if state == 0xb0 and a == 0x7f:
            return p


def sound(d, at, end, out, seen):
    """One sound: head of 12 bytes, a place for each channel, their events -> place behind it."""
    need(at + 12 <= end, 'sound behind the end')
    size, number, group, importance, channels, beat, form = S('<IHHbBBB', d, at)
    need(size >= 12 + 4 * channels and at + size <= end, 'size of a sound %x' % size)
    out += [(at, 12, 'sound: head'), (at + 12, 4 * channels, 'sound: places of the channels')]
    last = at + 12 + 4 * channels
    for place in sorted(set(S('<%dI' % channels, d, at + 12)) - {0}):
        p = at + 12 + place
        if p < last:
            need(False, 'channels overlap')
        out += zeros(d, last, p)
        last = events(d, p, at + size, form, seen)
        out.append((p, last - p, 'sound: events'))
    out += zeros(d, last, at + size)
    return at + size


def curve(d, at, end, out, loop, name):
    """Words value << 16 | ticks up to ffffffff -> nothing."""
    p = at
    while True:
        need(p + 4 <= end, 'curve over the end')
        w = S('<I', d, p)[0]
        p += 4
        if w == 0xffffffff:
            break
    need(not loop or at <= loop < p, 'loop place of a curve')
    out.append((at, p - at, 'tone: curve of ' + name))


def instruments(d, p, end, out, samples):
    """Instruments up to the end the head names (the loader puts a 0 behind it); each has regions, each region may hold a tone of its own."""
    numbers = set()
    while p < end:
        size = S('<H', d, p)[0]
        need(size >= 8 and p + size <= end, 'size of an instrument %x' % size)
        numbers.add(S('<H', d, p + 2)[0])
        out.append((p, 4, 'instrument: length, number'))
        r = p + 4
        while True:
            need(r + 2 <= p + size, 'regions run over')
            z, back = S('<hh', d, r)
            if z == 0:
                break
            need(z >= 20 and r + z <= p + size, 'size of a region %x' % z)
            out.append((r, 20, 'region'))
            samples.add(S('<I', d, r + 16)[0])
            if back:                                            # the tone lies `back` bytes before the end of the region
                t = r + z - back
                need(r + 20 <= t and t + 24 <= r + z, 'place of a tone')
                out.append((t, 24, 'tone'))
                need(not any(d[t + 9:t + 12]), 'tone +9')
                for o, name in ((12, 'volume'), (16, 'pan'), (20, 'pitch')):
                    c, loop = S('<hh', d, t + o)
                    if c:
                        curve(d, t + c, r + z, out, t + loop if loop else 0, name)
            r += z
        out += zeros(d, r, p + size, 'regions: end (length 0)')
        p += size
    need(p == end, 'end of the instruments')
    return numbers


def sample(d, p, end):
    """Blocks of 16 bytes: filter and shift, flags (bit 0 = last, 1 = repeat, 2 = the loop begins here), 14 bytes of 2 values -> place behind the last"""
    flags = d[p + 1:end:16]
    for k, f in enumerate(flags):
        if f & 1:
            return p + 16 * (k + 1)
    need(False, 'sample without an end at %x' % p)


def adpcm(d, start, size, places, out):
    """All samples of a set. Each begins behind the end of another."""
    p, end = start, start + size
    starts = {start + x for x in places}
    need(all(start <= x < end and (x - start) % 16 == 0 for x in starts), 'place of a sample')
    begun = set()
    while p < end:
        if not any(d[p:p + 16]) and p not in starts:            # a silent block between two
            q = p + 16
            while q < end and not any(d[q:q + 16]) and q not in starts:
                q += 16
            out.append((p, q - p, 'samples: silent blocks'))
        else:
            q = sample(d, p, end)
            begun.add(p)
            out.append((p, q - p, 'samples' if p in starts else 'samples that no region names'))
        p = q
    need(starts <= begun, 'sample that begins inside another')


def wav(d, p, out):
    """`WAV `: head, instruments, samples -> place behind."""
    need(d[p:p + 4] == b'WAV ', 'mark WAV')
    size, head, used, room, real, counts, zero = S('<7I', d, p + 4)
    need(p + size <= len(d) and size >= head + room and room >= real and head >= 0x20 + used and not zero, 'head of WAV')
    out += [(p, 4, 'mark'), (p + 4, 0x1c, 'head of the instruments')]
    samples = set()
    numbers = instruments(d, p + 0x20, p + 0x20 + used, out, samples)
    out += zeros(d, p + 0x20 + used, p + head)
    need(counts in (0, len(numbers) | sum(x[2] == 'region' and x[0] > p for x in out) << 16), 'counts of instruments and regions')
    adpcm(d, p + head, real, samples, out)
    out += zeros(d, p + head + real, p + size)
    return p + size


def seqw(d):
    """Sound set or voice: notes, then `WAV `, then `LIP ` if the head says so."""
    need(d[:4] == b'SEQW', 'mark')
    size, used, inst, zero, real = S('<5I', d, 4)
    mouths, zero2, first = d[0x18], d[0x19], S('<H', d, 0x1a)[0]
    need(0x20 + used <= size and not zero and mouths < 2 and not zero2 and not S('<I', d, 0x1c)[0], 'head')
    out = [(0, 4, 'mark'), (4, 0x1c, 'head of the notes')]
    end, seen = 0x20 + used, set()
    if S('<I', d, 0x20)[0] == 0xffffffff:                       # table: number -> place, counted from 20
        places, n = [], 0
        while not places or 4 + 4 * n < min(places):
            places.append(S('<I', d, 0x24 + 4 * n)[0])
            need(places[-1], 'sound 0')
            n += 1
        out += [(0x20, 4, 'table: mark ffffffff'), (0x24, 4 * n, 'table: places of the sounds')]
        p = 0x24 + 4 * n
        for x in sorted(set(places)):
            out += zeros(d, p, 0x20 + x)
            need(p <= 0x20 + x, 'sounds overlap')
            p = sound(d, 0x20 + x, end, out, seen)
    else:                                                       # one behind the other
        p = 0x20
        while p + 4 <= end and S('<I', d, p)[0]:
            p = sound(d, p, end, out, seen)
    q = d.find(b'LIP ', p, size)
    if q >= 0:                                                  # only in set 0: the empty mouth part stands before the instruments
        out += zeros(d, p, q)
        out += lip(d[:size], q)
    else:
        out += zeros(d, p, size)
    w = wav(d, size, out)
    need(S('<I', d, size + 12)[0] == inst and S('<I', d, size + 20)[0] == real, 'the two heads differ')
    if d[w:w + 4] != b'LIP ':                                   # room 521: the head promises a mouth part, but only zeros follow
        return out + zeros(d, w, len(d))
    need(mouths, 'mouth part that the head does not name')
    return out + lip(d, w)


# ---------------------------------------------------------------------------------------------------- mouth tables: LIP

def lip(d, p):
    """`LIP `: LIPT (table for each sound) and VSC (when the mouth is open). The last thing in d."""
    need(d[p:p + 4] == b'LIP ', 'mark')
    size, used, zero = S('<3I', d, p + 4)
    need(not zero and used + 16 <= size and p + size <= len(d), 'head of LIP')
    out = [(p, 4, 'mark'), (p + 4, 12, 'head of the mouth tables')]
    q, end = p + 16, p + 16 + used
    while q + 4 <= end and S('<I', d, q)[0]:
        z = S('<I', d, q + 4)[0]
        need(z >= 16 and q + z <= end, 'size of a block %x' % z)
        if d[q:q + 4] == b'LIPT':
            n = (z - 16) // 4
            need(S('<2I', d, q + 8) == (0, 0), 'head of LIPT')
            out += [(q, 16, 'LIPT: head'), (q + 16, 4 * n, 'LIPT: table of each sound')]
            out += zeros(d, q + 16 + 4 * n, q + z)
        elif d[q:q + 4] == b'VSC ':
            number, zero, size2, n, times, values = S('<6I', d, q + 8)
            need(size2 == z - 16 and not zero and times == 16 and values >= times + 2 * n and values + n <= size2, 'VSC')
            t = S('<%dH' % n, d, q + 16 + times)
            need(list(t) == sorted(t), 'times do not rise')
            out += [(q, 32, 'VSC: head'), (q + 32, 2 * n, 'VSC: times'), (q + 16 + values, n, 'VSC: open or shut')]
            out += zeros(d, q + 32 + 2 * n, q + 16 + values)
            out += zeros(d, q + 16 + values + n, q + z)
        else:
            need(False, 'block ' + d[q:q + 4].hex())
        q += z
    return out + zeros(d, q, p + size) + zeros(d, p + size, len(d))


# ---------------------------------------------------------------------------------------------------- modules of the sound processor: ELF

def irx(d):
    """Relocatable program for the IOP: ELF head, program heads, sections by their kind."""
    need(d[:7] == b'\x7fELF\1\1\1', 'mark')
    kind, machine, _, _, ph, sh, _, ehs, phs, phn, shs, shn, names = S('<HHIIIIIHHHHHH', d, 16)
    need(machine == 8 and ehs == 52 and shs == 40 and (phs == 32 or not phn), 'head')
    out = [(0, 52, 'ELF head'), (ph, 32 * phn, 'program heads'), (sh, 40 * shn, 'section heads')]
    sections = [S('<10I', d, sh + 40 * i) for i in range(shn)]
    text = sections[names]
    for name, t, _, _, at, size, *_ in sections:
        if t in (0, 8) or not size:                             # empty, or memory that begins as zero
            continue
        n = d[text[4] + name:].split(b'\0')[0].decode()
        what = {2: 'symbols', 3: 'names', 9: 'relocations'}.get(t, n)
        out.append((at, size, 'section ' + what))
    return out


# ---------------------------------------------------------------------------------------------------- music and packed film sound

BLOCK = 0x4e000


def frequencies(d, p):
    """256 frequencies, 7 bits or 15 -> place behind."""
    total = 0
    for _ in range(256):
        v = d[p]
        p += 1
        if v >= 0x80:
            v = v & 0x7f | d[p] << 7
            p += 1
        total += v
    need(total == 16383, 'sum of the frequencies %d' % total)
    return p


def tac(d):
    """Piece of music: head, table of frequencies, frames; every checksum is tested."""
    table, rate, loop_frame, loop_sample, frames, last, loop_at, size, joint, zero = S('<2I4H4I', d)
    need(0x20 <= table < BLOCK and loop_at <= size and joint < 2 and not zero, 'head')
    out = [(0, 0x20, 'head')]
    out += zeros(d, 0x20, table)
    p = frequencies(d, table)
    out.append((table, p - table, 'frequencies'))
    frequencies_end, loop = p, None
    n = 0
    while n < frames:
        if d[p:p + 4] == b'\xff' * 4:
            q = (p // BLOCK + 1) * BLOCK
            out.append((p, 4, 'mark: goes on in the next block'))
            rest = d[p + 4:q]
            out.append((p + 4, q - p - 4, 'filler: zero' if not any(rest) else 'filler: ff' if rest == b'\xff' * len(rest) else 'x'))
            need(out[-1][2] != 'x', 'filler of a block at %x' % p)
            p = q
            continue
        check, length, number, count = S('<4H', d, p)
        z = (length & 0x7fff) + 8
        n += 1
        need(number == n and p // BLOCK == (p + z - 1) // BLOCK and (count - 56) % 32 == 0 and count <= 56 + 2 * 864, 'frame %d at %x' % (n, p))
        need(binascii.crc_hqx(d[p + 4:p + z], 0xffff) ^ 0xffff == check, 'checksum of frame %d' % n)
        if n == 1 or n == loop_frame:
            need(not length >> 15, 'frame %d needs the one before' % n)
        if n == loop_frame:
            loop = p
            need(p == loop_at or p == loop_at + frequencies_end and not loop_at, 'block of the loop')
        out += [(p, 8, 'frame: head'), (p + 8, z - 8, 'frame: packed numbers')]
        p += z
    need((loop is None) == (loop_at == size), 'loop')
    if loop is not None:                                        # the last block is filled up with the first frames of the loop
        q = p
        while d[q:q + 4] not in (b'\xff' * 4, b'\0' * 4) and q + 8 <= len(d):
            q += (S('<H', d, q + 2)[0] & 0x7fff) + 8
        need(d[p:q] == d[loop:loop + q - p], 'frames behind the last one')
        out.append((p, q - p, 'first frames of the loop once more'))
        p = q
    rest = d[p:]
    need(not any(rest.strip(b'\xff')), 'behind the last frame')
    ff = len(rest) - len(rest.lstrip(b'\xff'))
    out.append((p, ff, 'filler: ff'))
    out += zeros(d, p + ff, len(d))
    return out


# ---------------------------------------------------------------------------------------------------- films

FILM_KEYS = (0x432f96439f773428, 0x7726fdc15439f654, 0x35f437939fff7ccd, 0x64327fccdf7ef358, 0x5432678932464312, 0xccdefacd32432146, 0x43299f7658321943, 0x7739fd014df73254)


def unscramble(d, key):
    """Every 8 bytes: xor (key half ^ constant), then minus (57 + number of the block of 64 bytes, 0-31). In columns, so that it is quick without other libraries."""
    halves = S('<2Q', key)
    out = bytearray(len(d))
    for column in range(256):                                   # a round is 32 blocks of 8 words
        k, less = FILM_KEYS[column & 7] ^ halves[column & 1], 57 + (column >> 3)
        words = [(w ^ k) - less & 0xffffffffffffffff for w in memoryview(d)[column * 8:].cast('B').cast('Q')[::256]]
        for i, w in enumerate(words):
            struct.pack_into('<Q', out, column * 8 + 2048 * i, w)
    return bytes(out)


def film(raw):
    """Film: scrambled MPEG-2 program stream with pictures and one channel of sound: plain, or a piece of music."""
    d = unscramble(raw, disc.key())
    out, p, picture, sound = [], 0, bytearray(), collections.defaultdict(bytearray)
    while True:
        need(d[p:p + 3] == b'\0\0\1', 'no start code at %x' % p)
        kind = d[p + 3]
        if kind == 0xb9:
            out.append((p, 4, 'end mark'))
            need(p % 2048 == 0 and len(d) - p == 2048 and not any(raw[p + 64:]), 'behind the end')
            out.append((p + 4, 60, 'filler: zero'))
            out.append((p + 64, 2048 - 64, 'filler: zero'))
            break
        if kind == 0xba:
            need(p % 2048 == 0 and d[p + 4] >> 6 == 1 and not d[p + 13] & 7, 'pack')
            out.append((p, 14, 'pack head: time and rate'))
            p += 14
            continue
        size = 6 + (d[p + 4] << 8 | d[p + 5])
        need(p + size <= len(d), 'piece over the end')
        if kind == 0xbb:
            out.append((p, size, 'system head'))
        elif kind == 0xbe:
            need(d[p + 6:p + size] == b'\xff' * (size - 6), 'filler')
            out.append((p, size, 'filler piece'))
        else:
            need(kind in (0xe0, 0xbd) and d[p + 6] >> 6 == 2, 'piece %x' % kind)
            head = 9 + d[p + 8]
            out.append((p, head, 'piece head: length, times'))
            if kind == 0xe0:
                picture += d[p + head:p + size]
                out.append((p + head, size - head, 'picture stream'))
            else:
                need(d[p + head:p + head + 3] == b'\xff\x90\0' and d[p + head + 3] < 2, 'sound channel')
                sound[d[p + head + 3]] += d[p + head + 4:p + size]
                out += [(p + head, 4, 'sound: channel'), (p + head + 4, size - head - 4, 'sound stream')]
        p += size
    picture_stream(bytes(picture))
    for channel, x in sound.items():
        if channel:
            tac(bytes(x))
        else:
            need(len(x) % 0x1000 == 0, 'plain sound: blocks of 1024 values left, 1024 right')
    return out


def picture_stream(d):
    """MPEG-2 video (ISO 13818-2): every start code has to be one of those the standard names."""
    p = 0
    need(d[:4] == b'\0\0\1\xb3', 'picture stream')
    while p >= 0:
        need(d[p + 3] < 0xb0 or d[p + 3] in (0xb2, 0xb3, 0xb5, 0xb7, 0xb8), 'start code %x' % d[p + 3])
        p = d.find(b'\0\0\1', p + 4)


LISTS = {26: 179, 27: 178, 28: 177, 29: 176, 30: 180, 31: 188}      # part of file 5 -> file with sound sets or voices (Sound_FindFile, 2a9080)
READERS = {'SEQW': (mark('SEQW'), seqw), 'music': (whole(*range(42, 176)), tac), 'films': (whole(*range(8, 17)), film), 'IRX': (whole(1), irx)}
