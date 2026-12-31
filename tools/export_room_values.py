"""export_room_values.py -- what the own movement of a room changes beside places, turns, sizes and colours (export_walk.py): its particles, its wind and pictures whose colours go over.
data/room_values.json    room (hex) -> dict(sources, winds, blends), each only if it has some
  sources  number of the node -> [only by order?, [[what, track], ..]]: values of a source of particles, called as in battle/marks_more.json; only what differs from particles/ROOM.json
  winds    number of the wind as in hair/rooms.json -> [[0 strength or 1 random part, track], ..]
  blends   number of the node -> [only by order?, [[picture, the same with the colours gone over, share at the start, track (percent) or null], ..]]; the pictures lie with those of data/blends.json
  track    [form, before, after, keys] as in marks.json
Motion_SetValues 002203f0, kinds 93 to 188 and 265 to 278, 301 to 304, 76 to 78.
Needs RADIATA_DISC, as the other export tools, and comes after export_particles.py. RADIATA_OUT = another folder to write into. Writes only new files."""
import glob, json, os
import export_blends as B
import export_marks_more as M
import export_walk as W
import told

DATA, DISC, S = W.HERE + '/data', os.environ.get('RADIATA_DISC', ''), W.S
PERCENT = {76: True, 77: True, 78: False}                                     # share of a palette blend: straight keys?
WIND = {300: (0, True), 301: (0, True), 302: (0, False), 303: (1, True), 304: (1, False)}


def same(what, keys, row):
    """does the track say all the time what its source says anyway?"""
    field, _, which = what.partition('.')
    if field not in row:
        return False
    here = row[field]
    if which.isdigit():
        here = here[int(which)]
    wide = 3 if isinstance(here, list) else 1
    here = (here if isinstance(here, list) else [here])[:3]
    return all(abs(a - b) < 0.002 * max(1, abs(b)) for k in keys for a, b in zip(k[1:1 + wide], here))


def tracks(b):
    """every track of the movement b: name of its node, only by order?, kind, before, after, how many keys, where they begin"""
    h = W.table(b)
    if h < 0 or S('<I', b, h + 24)[0] != 9:
        return
    start = h - S('<I', b, h + 8)[0]
    for o in S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        node, alone, count = W.name(b[q:q + 16]), S('<I', b, q + 16)[0] & 0x10, S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, _, _, kind, many, size = S('<BBBBhhi', b, q)
            yield node, int(bool(alone or node.startswith('EVA_'))), kind, before, after, many, q + 16
            q += size


def room(called):
    """what the movement of this room (hex) changes, {} = nothing of these"""
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (DISC, W.file_of(int(called, 16))))), '')
    graphics, moves = (next(iter(glob.glob(folder + x)), None) if folder else None for x in ('/0002_*.bin', '/0003_*FAS_.bin'))
    if not graphics or not moves:
        return {}
    b = open(graphics, 'rb').read()
    ns = next((W.R.nodes(b, o) for o, t, _ in W.R.chunks(b) if t == 'FSS'), [])
    winds = []
    for i, n in enumerate(ns):
        n['name'] = W.name(n['name'].encode('latin1'))
        if n['kind'] == 0x1d:
            winds.append(i)
    source = '%s/particles/%s.json' % (DATA, called)
    rows = {r['node']: r for r in json.load(open(source, encoding='utf8'))['sources']} if os.path.exists(source) else {}
    b, out, blends = open(moves, 'rb').read(), {}, None
    ring = W.R.Ring(n['name'] for n in ns)
    for node, alone, kind, before, after, many, at in tracks(b):
        i, how = ring.find(node), M.meaning(kind)
        if i is None or many <= 0:
            continue
        if kind in PERCENT:
            blends = blends if blends is not None else B.of_pictures(open(graphics, 'rb').read(), DATA)
            if str(i) in blends:
                mine = out.setdefault('blends', {}).setdefault(str(i), [alone, [[*x[1:4], None, x[4]] for x in blends[str(i)]]])
                for x in mine[1]:                                              # 16 bytes before the keys name the picture
                    if x[4] == S('<I', b, at + 4)[0]:
                        x[3] = ['line' if PERCENT[kind] else 'curve', before, after, M.keys(b, at + 16, many, 1, PERCENT[kind])]
        elif kind in WIND and i in winds:
            which, straight = WIND[kind]
            out.setdefault('winds', {}).setdefault(str(winds.index(i)), []).append([which, ['line' if straight else 'curve', before, after, M.keys(b, at, many, 1, straight)]])
        elif how and kind > 92 and not 249 <= kind <= 254 and i in rows:
            k = M.keys(b, at, many, *how[1:])
            if not same(how[0], k, rows[i]):
                out.setdefault('sources', {}).setdefault(str(i), [alone, []])[1].append([how[0], ['line' if how[2] else 'curve', before, after, k]])
    for alone, mine in out.get('blends', {}).values():
        for x in mine:
            del x[4]
    return out


if __name__ == '__main__':
    told.no_options()
    to = os.environ.get('RADIATA_OUT', DATA)
    out = {r: v for r, v in ((r, room(r)) for r in sorted(os.listdir(DATA + '/rooms'))) if v}
    json.dump(out, open(to + '/room_values.json', 'w', newline='\n'), separators=(',', ':'))
    for r, v in out.items():
        print(r, {k: {n: [t[0] for t in x[1]] if k == 'sources' else [t[0] for t in x] if k == 'winds' else len(x[1]) for n, x in w.items()} for k, w in v.items()})
