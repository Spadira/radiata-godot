"""Reads what the unpacker of the disc left out: a figure's file holds one container ("Kods") per outfit, one behind the other,
and only the first is in the extracted folder. outfits(disc, iso, number) gives the graphics of all of them, in order."""
import glob, json, os, re, struct

S = struct.unpack_from


def unpack(d, p, size):
    """SLZ type 3: 16-bit words, a flag word in front of every 16; copies reach back up to 4095 words"""
    out, bits, left, words = [], 0, 1, size + 1 >> 1
    while len(out) < words:
        left -= 1
        if left:
            bits >>= 1
        else:
            bits, left = S('<H', d, p)[0], 16
            p += 2
        t, = S('<H', d, p)
        p += 2
        if bits & 1:
            out.append(t)
            continue
        far = t & 0xfff
        if not far:
            break
        for _ in range((t >> 12) + 2):
            out.append(out[-far])
    return struct.pack('<%dH' % len(out), *out)[:size]


def sectors(disc):
    """number -> (first sector, sectors) of every file of the disc: from places.json of unpack_disc.py, or else from the names in the extracted folder, if all files are in it"""
    if os.path.exists(disc + '/places.json'):
        return {int(n): tuple(p) for n, p in json.load(open(disc + '/places.json')).items()}
    at = sorted((int(m[2]), int(m[1])) for f in glob.glob(disc + '/*/*_lba*') if (m := re.match(r'(\d+)_lba(\d+)', os.path.basename(f))))
    return {n: (a, b - a) for (a, n), (b, _) in zip(at, at[1:])}


def blocks(iso, place):
    """(number, unpacked) of every packed block in a file"""
    with open(iso, 'rb') as f:
        f.seek(place[0] * 2048)
        d = f.read(place[1] * 2048)
    p, k = d.find(b'SLZ\x03'), 0
    while p >= 0:
        size = S('<I', d, p + 8)[0]
        if 0 < size < 0x2000000:
            try:
                yield k, unpack(d, p + 16, size)
            except (IndexError, struct.error):                   # the letters SLZ by chance
                pass
        k, p = k + 1, d.find(b'SLZ\x03', p + 16)


def outfits(iso, place):
    """[graphics file of each outfit]; place from sectors()"""
    out = []
    with open(iso, 'rb') as f:
        f.seek(place[0] * 2048)
        d = f.read(place[1] * 2048)
    p, after = d.find(b'SLZ\x03'), False
    while p >= 0:
        first = unpack(d, p + 16, 16)[:4]
        if after or first == b'FPS\0':              # the graphics follow the figure's measures (RCAD); some have no such head
            out.append(unpack(d, p + 16, S('<I', d, p + 8)[0]))
        after = first == b'RCAD'
        p = d.find(b'SLZ\x03', p + 16)
    return out
