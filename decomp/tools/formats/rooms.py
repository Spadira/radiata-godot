"""Files of a room: floor (RLF2), settings and doors (RBAD), shapes to hit and to bump into (RTA), places of the maps. Chapter: docs/formats/rooms.md"""
from common import S, at, mark, need

def fields(o, table, name):
    """marks single numbers: table = 'offset:length:name ...', hexadecimal"""
    return [(o + int(a, 16), int(n, 16), name + ' ' + w) for a, n, w in (x.split(':') for x in table.split())]

# ---------------------------------------------------------------- floor
def floor(d):
    """RLF2: head, pieces, corners and directions, places of the room"""
    tag, n, points, at, places = S('<4sHHII', d, 0); need(tag == b'RLF2' and n < 256, 'head'); L = [(0, 16, 'head')]; o = 16
    for i in range(n):
        bits, number, tris, walls = S('<4H', d, o); layer = bits & 7; need(layer < 4 and not bits & 0x7f88 and number < 100, 'piece %d' % i)
        low, high = S('<3f', d, o + 0x18), S('<3f', d, o + 0x24); need(all(a <= b for a, b in zip(low, high)) or not tris, 'box of piece %d' % i)
        L += [(o, 0x14, 'piece: bits, number, counts, middle'), (o + 0x18, 0x18, 'piece: box')]; o += 0x30
        for k in range(tris):
            a, b, c, way, number = S('<4HI', d, o + 12 * k); need(max(a, b, c, way) < points, 'corner'); need(layer == 0 or way == 0, 'direction on layer %d' % layer)
            need(layer or number >> 24 in (0, i), 'piece number in a triangle')
        L.append((o, 12 * tris, 'triangles, 12 bytes')); o += 12 * tris
        need(layer in (0, 2) or not walls, 'walls on layer %d' % layer); need(max(S('<%dH' % (2 * walls), d, o), default=0) < points, 'wall')
        L.append((o, 4 * walls, 'walls, 4 bytes')); o += 4 * walls
    need(at == (o + 15 & ~15), 'corners do not follow the pieces'); L.append((at, 16 * points, 'corners and directions, 16 bytes')); o = at + 16 * points
    if places:
        count, = S('<I', d, places); need(places == o, 'places do not follow the corners'); L.append((o, 4, 'places: count')); o += 8
        L.append((o, 12 * count, 'places, 12 bytes')); o += 12 * count
    need(o == len(d), 'end'); return L

# ---------------------------------------------------------------- settings and doors of a room
def settings(d):
    """RBAD: marks of the room, its doors, and two lists that only test rooms have and nobody reads"""
    tag, _, version, doors, at = S('<4sHHII', d, 0); need(tag == b'RBAD' and version in (2, 3), 'head')
    L = fields(0, '0:4:tag 6:2:version 8:4:doors c:4:place_of_doors 10:8:marks_for_conditions 30:4:bits', 'head'); need(at == (0x80 if doors else 0), 'place of the doors'); o = 0x80
    need(S('<I', d, 0x30)[0] < 16, 'bits'); L.append((o, 40 * doors, 'doors, 40 bytes')); need(o + 40 * doors <= len(d), 'doors'); o += 40 * doors
    figures, others = d[0x22], d[0x23]
    if figures:
        L += [(0x22, 1, 'unused: count of standing places'), (0x24, 4, 'unused: place of that list')]; need(S('<I', d, 0x24)[0] == o, 'standing places')
        L.append((o, 56 * figures, 'unused: standing places, 56 bytes')); o += 56 * figures
    if others:
        L += [(0x23, 1, 'unused: count of the third list'), (0x28, 4, 'unused: place of the third list')]; need(S('<I', d, 0x28)[0] == o, 'third list')
        L.append((o, 8 * others, 'unused: third list, 8 bytes, meaning unknown')); o += 8 * others
    need(o == len(d), 'end'); return L

# ---------------------------------------------------------------- shapes to hit and to bump into
def shapes(d):
    """RTA: tree of bones, their names, boxes and balls; five room files and one figure have a bit map behind the piece"""
    tag, size, back, step = S('<4sIII', d, 0); need(tag == b'RTA\0' and back == step == 0, 'head'); size -= 16; L = [(0, 16, 'head')]; o = 16      # here the size counts the head too
    version, bits, parts, count, names, at = S('<BBHIII', d, o); need(version == 2 and bits < 2, 'version'); need(names == 0x30 + 32 * parts and at == (names + 20 * parts + 15 & ~15), 'places')
    need(o + at + 32 * count == 16 + size, 'size'); L += [(o, 16, 'counts and places')]; L += [(o + 0x1c, 4, 'unused: place of the bit map')] if bits else [(o + 0x10, 32, 'unused: box around all')]; used = [0] * count; sons = [0] * parts
    need(sorted(d[o + at + 14 + 32 * k] for k in range(count)) == list(range(count)), 'numbers of the shapes')
    for i in range(parts):
        q = o + 0x30 + 32 * i; son, node, own, below, mark, group, name, first = S('<IIBBBBhh', d, q); need(node == 0 and name == i and not mark & 0xdf, 'part %d' % i)
        L.append((q, 32, 'bones, 32 bytes')); all_ = own
        while son:                                              # the sons lie side by side, bit 5 of +a at the last
            k = (son - 0x30) // 32; need(son % 32 == 16 and i < k < parts, 'son'); sons[k] += 1; all_ |= d[o + son + 9]
            son = 0 if d[o + son + 10] & 0x20 else son + 32
        need(all_ == below, 'kinds below part %d' % i); k = first
        while k >= 0:                                           # so do the shapes, bit 5 of +c at the last
            s = o + at + 32 * k; need(k < count and d[s + 12] & 0xf < 2 and d[s + 13] == 0 and d[s + 15] == 0x80, 'shape %d' % k); used[k] += 1
            k = -1 if d[s + 12] & 0x20 else k + 1
        p = o + names + 20 * i; L += [(p, 4, 'unused: number before a name (0, 0.68 or 2.85)'), (p + 4, 16, 'names, 16 letters')]
    need(sons == [0] + [1] * (parts - 1), 'every bone but the first has one father')
    for k, n in enumerate(used): L.append((o + at + 32 * k, 32, 'shapes, 32 bytes' if n else 'unused: shape without a bone')); need(n < 2, 'shape twice')
    o = 16 + size
    place, = S('<I', d, 0x2c); need(bool(bits) or o == len(d), 'end')
    if bits and place:                                          # behind the piece, as the size in the head tells; nothing in the game reads it
        need(16 + place == o, 'place of the bit map'); wide, deep = S('<2I', d, o + 8); need(o + 32 + wide * deep // 8 == len(d) and S('<2f', d, o + 24) == (30, 30), 'bit map')
        L += [(o + 8, 24, 'unused: bit map: size, corner, cell'), (o + 32, wide * deep // 8, 'unused: bit map, 1 = something stands in the cell')]
    return L

# ---------------------------------------------------------------- places of the maps
def map_places(d):
    """Pack 8, entries 1, 3, 5: places of the maps"""
    n, = S('<I', d); need(len(d) == 4 + 16 * n, 'count', n)
    for i in range(n): need(d[4 + 16 * i + 10] <= 6, 'sort', i)
    return [(0, 4, 'number of places')] + [(4 + 16 * i, 16, 'MapPlace') for i in range(n)]

READERS = {'RLF2': (mark('RLF2'), floor), 'RBAD': (mark('RBAD'), settings), 'RTA': (mark('RTA'), shapes), 'map places': (at(206, 534, '0 1 3 5'), map_places)}
