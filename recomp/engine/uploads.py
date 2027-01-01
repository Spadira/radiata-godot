"""uploads.py FILE.gs TBP[,TBP...] [OUT.png] -- texture uploads to these addresses (hex) in the first three vsyncs, straight from the packet stream.
4-bit uploads are listed as a 16-level picture and, with a palette upload (32-bit, 8x2) next, through the palette's alpha."""
import struct, sys
import numpy as np
from PIL import Image
d = open(sys.argv[1], 'rb').read(); want = [int(x, 16) for x in sys.argv[2].split(',')]
hs, = struct.unpack_from('<I', d, 4); ss, = struct.unpack_from('<I', d, 12); p = 8 + hs + ss + 8192
B = {}; cur = None; done = []; v = 0; left = 0
def reg(r, a):
    global cur
    B[r] = a
    if r == 0x53: b = B.get(0x50, 0); t = B.get(0x52, 0); cur = [b >> 32 & 0x3fff, b >> 56 & 63, t & 0xfff, t >> 32 & 0xfff, bytearray(), v]; done.append(cur)
while p < len(d) and v < 3:
    t = d[p]; p += 1
    if t == 1: p += 1; v += 1
    elif t == 3: p += 8192
    elif t == 2: p += 4
    elif t == 0:
        s, = struct.unpack_from('<I', d, p + 1); q = p + 5; e = p = q + s
        while q + 16 <= e:
            if left: m = min(left, (e - q) // 16); cur[4] += d[q:q + m * 16]; q += m * 16; left -= m; continue
            lo, hi = struct.unpack_from('<QQ', d, q); q += 16; n = lo & 0x7fff; f = lo >> 58 & 3; nr = lo >> 60 & 15 or 16
            if f == 0:
                for i in range(n * nr):
                    if q + 16 > e: break
                    a, b = struct.unpack_from('<QQ', d, q); q += 16
                    if hi >> 4 * (i % nr) & 15 == 14: reg(b & 255, a)
            elif f == 1: q += (n * nr + 1) // 2 * 16
            else: left = n
for u in done:
    if u[0] in want: print('vsync %d to %04x format %02x size %dx%d bytes %d' % (u[5], u[0], u[1], u[2], u[3], len(u[4])))
K32 = [[0,1,4,5,16,17,20,21],[2,3,6,7,18,19,22,23],[8,9,12,13,24,25,28,29],[10,11,14,15,26,27,30,31]]; C32 = [[0,1,4,5,8,9,12,13],[2,3,6,7,10,11,14,15]]
K16 = [[0,2,8,10],[1,3,9,11],[4,6,12,14],[5,7,13,15],[16,18,24,26],[17,19,25,27],[20,22,28,30],[21,23,29,31]]
C8 = [[0,4,16,20,32,36,48,52],[8,12,24,28,40,44,56,60],[33,37,49,53,1,5,17,21],[41,45,57,61,9,13,25,29]]
def t4page(raw):                                              # a 64x32 upload of 32-bit pixels = one 128x128 page of 4-bit pixels
    s = np.frombuffer(bytes(raw)[:8192], np.uint32).reshape(32, 64); m = np.zeros(2048, np.uint32)
    for y in range(32):
        for x in range(64): m[K32[y >> 3][x >> 3] * 64 + C32[y & 1][x & 7] + ((y & 7) >> 1) * 16] = s[y, x]
    b = m.tobytes(); o = np.zeros((128, 128), np.uint8)
    for y in range(128):
        for x in range(128):
            col = (y & 15) >> 2; k = C8[y & 3][x & 7]; c = (k & ~1) * 2 + (k & 1) + (x & 31) // 8 * 2; c ^= 64 if col & 1 else 0
            a = K16[y >> 4][(x >> 5)] * 512 + col * 128 + c; o[y, x] = b[a >> 1] >> (a & 1) * 4 & 15
    return o
out = []
for n, u in enumerate(done):
    if u[0] != want[0] or (u[2], u[3]) != (64, 32) or u[1]: continue
    im = t4page(u[4]); lv = np.arange(16) * 17
    q = [w for w in done[n + 1:n + 4] if len(want) > 1 and w[0] == want[1]] or [w for w in done[:n] if len(want) > 1 and w[0] == want[1]][-1:]
    if q: c = np.frombuffer(bytes(q[0][4]), np.uint8).reshape(-1, 16, 4)[:2, :8].reshape(16, 4); print('palette rgba', [tuple(map(int, x)) for x in c]); lv = np.minimum(c[:, 3].astype(int) * 2, 255)
    print('middle row, alpha:', [int(x) for x in lv[im[64]]]); out.append(lv[im].astype(np.uint8))
if out and len(sys.argv) > 3: Image.fromarray(np.hstack(out)).resize((len(out) * 512, 512), 0).save(sys.argv[3])
