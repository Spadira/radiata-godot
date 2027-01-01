"""copies.py FILE.gs -- the copies inside graphics memory in a GS recording: from -> to, format, place, size, how often"""
import collections, struct, sys
d = open(sys.argv[1], 'rb').read(); hs, = struct.unpack_from('<I', d, 4); ss, = struct.unpack_from('<I', d, 12); p = 8 + hs + ss + 8192
B = {}; C = collections.Counter(); v = left = 0
while p < len(d):
    t = d[p]; p += 1
    if t == 1: p += 1; v += 1
    elif t == 3: p += 8192
    elif t == 2: p += 4
    elif t == 0:
        s, = struct.unpack_from('<I', d, p + 1); q = p + 5; e = p = q + s
        while q + 16 <= e:
            if left: m = min(left, (e - q) // 16); q += m * 16; left -= m; continue
            lo, hi = struct.unpack_from('<QQ', d, q); q += 16; n = lo & 0x7fff; f = lo >> 58 & 3; nr = lo >> 60 & 15 or 16
            if f == 1: q += (n * nr + 1) // 2 * 16
            elif f: left = n
            elif 14 not in [hi >> 4 * i & 15 for i in range(nr)]: q += n * nr * 16
            else:
                for i in range(n * nr):
                    if q + 16 > e: break
                    a, b = struct.unpack_from('<QQ', d, q); q += 16
                    if hi >> 4 * (i % nr) & 15 != 14: continue
                    B[b & 255] = a
                    if b & 255 == 0x53 and a & 3 == 2:
                        x, y, z = B[0x50], B[0x51], B[0x52]
                        C['%04x/%d/%02x -> %04x/%d/%02x  %d,%d -> %d,%d dir %d  %dx%d' % (x & 0x3fff, x >> 16 & 63, x >> 24 & 63, x >> 32 & 0x3fff, x >> 48 & 63, x >> 56 & 63, y & 2047, y >> 16 & 2047, y >> 32 & 2047, y >> 48 & 2047, y >> 59 & 3, z & 4095, z >> 32 & 4095)] += 1
print(v, 'pictures')
for k, n in C.most_common(): print(n, k)
