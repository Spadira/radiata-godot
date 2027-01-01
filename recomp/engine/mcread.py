"""mcread.py CARD.ps2 PREFIX [OUTDIR] -- list the saves on a PCSX2 memory card (only ever read), and copy those starting with PREFIX to OUTDIR"""
import os, struct, sys
raw = open(sys.argv[1], 'rb').read(); pre = sys.argv[2]; out = sys.argv[3] if len(sys.argv) > 3 else None
PL, PPC = struct.unpack_from('<HH', raw, 0x28); step = PL + (16 if len(raw) % 528 == 0 else 0)
def cluster(n): return b''.join(raw[(n * PPC + i) * step:(n * PPC + i) * step + PL] for i in range(PPC))
alloc, = struct.unpack_from('<I', raw, 0x34); root, = struct.unpack_from('<I', raw, 0x3c); ifc = struct.unpack_from('<32I', raw, 0x50); E = PL * PPC // 4
def fat(n):
    ind = struct.unpack_from('<I', cluster(ifc[n // E // E]), n // E % E * 4)[0]
    return struct.unpack_from('<I', cluster(ind), n % E * 4)[0]
def chain(n, size):
    d = b''
    while len(d) < size:
        d += cluster(alloc + n); f = fat(n)
        if f == 0xffffffff or not f & 0x80000000: break
        n = f & 0x7fffffff
    return d[:size]
def entries(first, count):
    d = chain(first, count * 512)
    for o in range(0, len(d), 512):
        mode, = struct.unpack_from('<H', d, o); size, = struct.unpack_from('<I', d, o + 4); cl, = struct.unpack_from('<I', d, o + 16)
        t = d[o + 24:o + 32]; name = d[o + 64:o + 96].split(b'\0')[0].decode('ascii', 'replace')
        if mode & 0x8000 and name not in ('.', '..'): yield mode, size, cl, name, '%04d-%02d-%02d %02d:%02d' % (t[6] | t[7] << 8, t[5], t[4], t[3], t[2])
top = cluster(alloc + root); count, = struct.unpack_from('<I', top, 4)
for mode, size, cl, name, when in entries(root, count):
    if not name.startswith(pre) or not mode & 0x20: continue
    print(name, when)
    for m, s, c, n, w in entries(cl, size):
        d = chain(c, s) if s else b''; print('   %-24s %7d %s' % (n, s, 'ok' if len(d) == s else 'SHORT'))
        if out:
            assert os.path.basename(n) == n and os.path.basename(name) == name
            os.makedirs(os.path.join(out, name), exist_ok=True); open(os.path.join(out, name, n), 'wb').write(d)
