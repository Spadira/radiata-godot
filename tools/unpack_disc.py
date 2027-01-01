"""unpack_disc.py IMAGE.iso FOLDER [NUMBER ...] -- unpacks rooms, figures and effects of your own disc into FOLDER/kods, where the converters look for them (RADIATA_DISC = FOLDER).
Every file of the disc that is a pack ("Kods") becomes a folder NUMBER_lbaSECTOR (NUMBER: the how-manyth file on the disc) with its pieces, packs within packs as folders of their own (with the pack as a whole beside its pieces, _raw.bin). Only American discs (SLUS-21262).
FOLDER/places.json says where every file of the disc lies: number -> first sector, sectors (disc.py reads it).
Program files stay closed: the converters do not need them. With numbers only those files. Folders that are there already are skipped, so it can be stopped and started again."""
import json, multiprocessing, os, re, struct, sys, time
import told
SECTOR, TABLE, MANY = 2048, 0x78d83, 0x1200


def listed(iso):
    """the game's own number -> (first sector, sectors), from the list the game itself uses. The Japanese disc has its list in the same place and form"""
    with open(iso, 'rb') as f:
        f.seek(TABLE * SECTOR); w = struct.unpack('<%dI' % (3 * MANY), f.read(12 * MANY))
    key = k = 0x13578642; m = 0xffffffff; r = {}
    for j in range(MANY):
        at = w[j] ^ k; k = (k ^ k << 1) & m; size = (w[MANY + j] ^ k) & 0xffffff; k = ~k & m ^ key; k = (k ^ k << 2 ^ key) & m
        if j and size: r[j] = (at, size)
    return r


def places(iso):
    """number, counted along the disc -> (first sector, sectors). The game's own list has another order and some files twice"""
    with open(iso, 'rb') as f:
        if b'SLUS_212.62' not in f.read(4 << 20): sys.exit('This is not an image of Radiata Stories, American edition (SLUS-21262).')
    r = listed(iso)
    at = {a: n for a, n in r.values()}; return {i + 1: (a, at[a]) for i, a in enumerate(sorted(at))}


def unpack(d, p):
    """one packed block -> its bytes. Kinds: 0 as it is, 1 bytes, 2 bytes with runs, 3 words of 16 bits"""
    kind, packed, size = d[p + 3], *struct.unpack_from('<2I', d, p + 4); q = p + 16
    if kind == 0: return d[q:q + size]
    if kind != 3: return None                                   # not in rooms and figures
    n = packed // 2; w = struct.unpack_from('<%dH' % n, d, q); out = []; add = out.append; words = (size + 1) // 2; i = have = 0
    while have < words and i < n:
        bits = w[i]; i += 1
        for _ in range(16):
            if i >= n or have >= words: break
            t = w[i]; i += 1
            if bits & 1: add(t); have += 1
            else:
                far = t & 0xfff; many = (t >> 12) + 2
                if far == 0 or far > have: have = words; break
                if far >= many: out += out[have - far:have - far + many]
                else: out += (out[have - far:] * (many // far + 1))[:many]
                have += many
            bits >>= 1
    return struct.pack('<%dH' % len(out), *out)[:size]


# the four letters a piece begins with, 'bin' if they are none
def name(b): return re.sub(rb'[^A-Za-z0-9]', b'_', b[:4]).decode() if re.match(rb'[A-Za-z][A-Za-z0-9_]{1,3}[\0 ]*$', b[:4]) else 'bin'


# writes the pieces of a pack, packs in packs too
def pack(d, to):
    # head: how many places, then bits: 0-3 unit of the places (shift), 4-5 places of 2 bytes instead of 4, 13 a key for each piece follows the places
    many, how = struct.unpack_from('<2H', d, 4); wide = 2 if how >> 4 & 3 else 4; none = (1 << 8 * wide) - 1; at = struct.unpack_from('<%d%s' % (many, 'H' if wide == 2 else 'I'), d, 8); base = 8 + many * wide * (1 + (how >> 13 & 1))
    here = sorted({base + (a << (how & 15)) for a in at if a != none}); os.makedirs(to, exist_ok=True)
    for i, a in enumerate(here):      # i: only pieces that are there are counted
        b = d[a:here[i + 1] if i + 1 < len(here) else len(d)]
        if not b: continue
        what = ''
        if b[:3] == b'SLZ':
            what = 'slz%d_' % b[3]; u = unpack(b, 0)
            if u is None: continue
            b = u
        if b[:4].lower() == b'kods':
            sub = '%s/%04d_%skods' % (to, i, what); pack(b, sub)
            if what:                                            # also whole, as the game has it: movements are read from it by their own numbers (export_walk.py, export_people.py)
                with open(sub + '/_raw.bin', 'wb') as f: f.write(b)
        else:
            with open('%s/%04d_%s%s.bin' % (to, i, what, name(b)), 'wb') as f: f.write(b)


# unpacks one file of the disc; 1 = done, 0 = there already or no pack
def one(job):
    iso, to, n, at, size = job; end = '%s/%04d_lba%d' % (to, n, at)
    if os.path.isdir(end): return 0
    with open(iso, 'rb') as f: f.seek(at * SECTOR); d = f.read(4); d = d + f.read(size * SECTOR - 4) if d.lower() == b'kods' else b''
    if not d: return 0
    pack(d, end + '.part'); os.rename(end + '.part', end); return 1


if __name__ == '__main__':
    if len(sys.argv) < 3: sys.exit(__doc__)
    iso, to = sys.argv[1], sys.argv[2] + '/kods'; os.makedirs(to, exist_ok=True); P = places(iso); json.dump(P, open(sys.argv[2] + '/places.json', 'w')); want = [int(a) for a in sys.argv[3:]] or sorted(P); t = time.time(); done = 0
    with multiprocessing.Pool(told.WORKERS) as pool:
        for k, r in enumerate(pool.imap_unordered(one, [(iso, to, n, *P[n]) for n in want if n in P], 4)):
            done += r
            if k % 100 == 0: print('\r%d of %d' % (k, len(want)), end='', flush=True)
    print('\r%d packs unpacked in %.0f s' % (done, time.time() - t))
