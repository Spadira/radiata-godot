"""placenames.py DISC.iso SECTORS -- the names of all rooms and the doors between them, read from the disc: writes ps2xRuntime/src/lib/player_places.inc for the page People.
A room's file has a block RMF1 with its texts; the first is the name the game shows on entering. SECTORS is the folder of the unpacked disc (its names say where a file begins, its RBAD files hold the doors).
Many rooms share a name (Room 202): they get the nearest place with a name of its own behind it."""
import collections, os, re, struct, sys
from concurrent.futures import ProcessPoolExecutor
from rooms import FILES
SIGN = {1: ' ', 0x15: ',', 0x17: '?', 0x21: "'", 0x24: '(', 0x25: ')', 0x37: '-', 0x45: '&'}
def unpack(d, p, size):                                          # SLZ type 3
    out, bits, left = [], 0, 1
    while len(out) * 2 < size:
        left -= 1; bits >>= 1
        if not left: bits, left = struct.unpack_from('<H', d, p)[0], 16; p += 2
        t = struct.unpack_from('<H', d, p)[0]; p += 2
        if bits & 1: out.append(t); continue
        if not t & 0xfff: break
        for _ in range((t >> 12) + 2): out.append(out[-(t & 0xfff)])
    return struct.pack('<%dH' % len(out), *out)[:size]
def text(b, q):
    r = ''
    while q + 1 < len(b):
        c = b[q] | b[q + 1] << 8; q += 2
        if c == 0: break
        v = c - 28; r += SIGN[c] if c in SIGN else chr(v - 6 if 71 <= v <= 96 else v - 13 if 61 <= v <= 70 else v) if 61 <= v < 127 else '?'
    return r.strip()
def name(a):
    iso, room, place = a
    with open(iso, 'rb') as f: f.seek(place[0] * 2048); d = f.read(place[1] * 2048)
    p = d.find(b'SLZ\x03')
    while p >= 0:
        n = struct.unpack_from('<I', d, p + 8)[0]
        try:
            if 0 < n < 0x100000 and unpack(d, p + 16, 6)[:5] == b'RMF1\xce':
                b = unpack(d, p + 16, n)
                return room, text(b, struct.unpack_from('<I', b, 0x18)[0] + 8) if struct.unpack_from('<I', b, 0x10)[0] else ''
        except (IndexError, struct.error): pass
        p = d.find(b'SLZ\x03', p + 16)
    return room, ''
if __name__ == '__main__':
    iso, folder = sys.argv[1:3]; at = sorted((int(m[2]), int(m[1])) for k in os.listdir(folder) if os.path.isdir(folder + '/' + k) for f in os.listdir(folder + '/' + k) if (m := re.match(r'(\d+)_lba(\d+)', f)))
    S = {n: (a, b - a) for (a, n), (b, _) in zip(at, at[1:])}
    with ProcessPoolExecutor(8) as x: N = dict(x.map(name, [(iso, r, S[f]) for r, f in FILES.items() if f in S], chunksize=8))
    for r in N:
        if N[r] == 'Map Name' or N[r].startswith('MAP '): N[r] = ''
        N[r] = re.sub(r'\s+', ' ', N[r].replace(' - ', '-').replace('-', ' - ') if 'Region' in N[r] else N[r])
    import doormap; G = {r: list(dict.fromkeys(t for _, t, _, _ in v)) for r, v in doormap.G.items()}
    two = lambda a: [t for t in G.get(a, ()) if a in G.get(t, ())] or G.get(a, ())
    many = collections.Counter(N.values()); plain = re.compile(r'^(Room|Private House|Storeroom|Cell|Treasury|Waiting Room|Shed|Dormitory|Kitchen|.*\bFloor( Hall)?$|Hall|Elevator|.*Passage|.*Bedroom|.*Anteroom)', re.I)
    own = lambda r: N.get(r) and not (N[r].startswith('Room') or many[N[r]] > 1 and plain.match(N[r]))
    F = {}
    for r in N:
        F[r] = N[r]
        if N[r] and own(r): continue
        seen, q = {r}, collections.deque([(r, 0)])
        while q:
            a, k = q.popleft()
            if a != r and own(a): F[r] = '%s (by %s)' % (N[r], N[a]) if N[r] else 'near ' + N[a]; break
            if k < 4:
                for t in two(a):
                    if t not in seen: seen.add(t); q.append((t, k + 1))
    top = max(N) + 1; doors = [(a, t) for a in sorted(G) for t in G[a] if a < top and t < top]
    pairs = set(doors); both = [x for x in doors if x[::-1] in pairs]; doors = both + [x for x in doors if x[::-1] not in pairs]      # some lead only one way; a few of those are leftovers (castle -> a house in Nuevo Village)
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'ps2xRuntime/src/lib/player_places.inc'), 'w', encoding='ascii', errors='replace', newline='\n') as f:
        f.write('// made by placenames.py from the disc\nstatic const char *const kRoomNames[] = {\n' + ''.join('"%s",%s' % (F.get(r, '').replace('"', "'").replace('??', '?'), '\n' if r % 6 == 5 else ' ') for r in range(top)) + '};\n')
        f.write('constexpr unsigned kBothWays = %d;                             // the first ones lead there and back\n' % len(both))
        f.write('static const unsigned short kDoors[][2] = {\n' + ''.join('{%d,%d},%s' % (a, t, '\n' if i % 16 == 15 else ' ') for i, (a, t) in enumerate(doors)) + '};\n')
    print(len(N), 'rooms,', sum(1 for r in N if N[r]), 'with a name,', sum(1 for r in N if not F[r]), 'without anything,', len(doors), 'doors,', len(both), 'there and back')
