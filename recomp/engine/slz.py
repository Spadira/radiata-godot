"""slz.py FILE OUTDIR -- unpack a chain of tri-Ace SLZ blocks (byte LZSS: version 1, version 2 with runs)."""
import os, struct, sys
def unpack(p, n, ver):
    out = bytearray(); i = 0; bits = 0; flags = 0
    while len(out) < n:
        if not bits: flags = p[i]; i += 1; bits = 8
        lit = flags & 1; flags >>= 1; bits -= 1
        if lit: out.append(p[i]); i += 1; continue
        a, b = p[i], p[i + 1]; i += 2; c = b >> 4
        if ver == 2 and c == 15:
            if b & 15: out += bytes([a]) * ((b & 15) + 3)
            else: out += bytes([p[i]]) * (a + 19); i += 1
            continue
        d = a | (b & 15) << 8
        assert 0 < d <= len(out), (len(out), d)
        for _ in range(c + 3): out.append(out[-d])
    return bytes(out[:n]), i
if __name__ == '__main__':
    d = open(sys.argv[1], 'rb').read(); os.makedirs(sys.argv[2], exist_ok=True); at = 0; k = 0
    while d[at:at + 3] == b'SLZ':
        enc, dec, nxt = struct.unpack_from('<III', d, at + 4); o, used = unpack(d[at + 16:], dec, d[at + 3])
        name = '%02d%s' % (k, '.irx' if o[:4] == b'\x7fELF' else '.bin'); open(os.path.join(sys.argv[2], name), 'wb').write(o)
        print(name, 'v%d' % d[at + 3], len(o), 'packed', enc, 'read', used); k += 1
        if not nxt: break
        at += nxt
