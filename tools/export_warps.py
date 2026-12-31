"""export_warps.py -- what bends the picture behind it: the swirl round a passage of the shrine, tanks and glass vessels of a laboratory.
data/warps.json   room (hex) -> number of the node -> dict
  at       its place in the room, 12 numbers in three rows, in Godot's metres
  round    points round a disc and its rings (the file has them the other way round: Scene_Build hands byte 2 to WarpRipple_SetGrid 001c2b30 as the points); or across, points across and down a rectangle
  waves    how strong, how many, where they begin (1 = one round); of a rectangle twice, sideways and up and down
  twist    degrees, how much the radius grows, how much stronger the waves are at the rim; of a disc only
  size     inner and outer radius of a disc, half width and half height of a rectangle; cm
  colours  red green blue opacity, inside and at the rim of a disc; one for a rectangle
  zoom     how wide and how high a piece of the picture is shown in its place: below 1 it is enlarged round the middle of the picture
  tracks   [only by order?, [[what, track], ..]]: what the movement of the room changes; what = waves, waves.1 (up and down), twist, size.0, size.1, colour, colour.3, rim, rim.3
Scene_Build, node kinds 12 and 13 (hex); Motion_SetValues 002203f0, kinds 217 to 244. Twisted waves, discs without a width and other blending are not on the disc; the tool stops there.
Needs RADIATA_DISC, as the other export tools. RADIATA_OUT = another folder to write into."""
import glob, json, os
import numpy as np
import export_marks_more as M
import export_room_values as V
import export_walk as W
import told

DATA, DISC, S = W.HERE + '/data', os.environ.get('RADIATA_DISC', ''), W.S
FLIP = np.diag([1, -1, -1, 1])                                                # y down, z ahead -> Godot
DISC_, SHEET = 0x12, 0x13
CHANGES = {217: ('waves', 3), 219: ('twist', 3), 221: ('size.0', 1), 223: ('size.1', 1), 225: ('colour', 3), 227: ('colour.3', 1), 229: ('rim', 3), 231: ('rim.3', 1),
           233: ('waves', 3), 235: ('waves.1', 3), 237: ('size.0', 1), 239: ('size.1', 1), 241: ('colour', 3), 243: ('colour.3', 1)}      # the next number is the same with curved keys


def numbers(b, node, called):
    """what the file says about one node of the two kinds"""
    o = node['mesh'] + 16
    f = lambda at, n: [round(x, 5) for x in S('<%df' % n, b, o + at)]
    if node['kind'] == DISC_:
        twists, rings, around, over, blend = b[o:o + 5]
        out = dict(round=[around, rings], waves=f(8, 3), twist=f(0x14, 3), size=f(0x20, 2), colours=[f(0x28, 4), f(0x38, 4)])
        zoom, odd = f(0x48, 2), twists or out['size'][1] - out['size'][0] < .001
    else:
        across, down, over, blend = b[o:o + 4]
        out = dict(across=[across, down], waves=f(4, 3) * 2, size=f(0x1c, 2), colours=[f(0x24, 4)])
        zoom, odd = f(0x34, 2), False
    out['zoom'] = zoom if min(zoom) > 0 else [1, 1]
    if odd or over or blend != 2:
        raise SystemExit('room %s, %s: a way of bending the port does not know' % (called, node['name']))
    return out


def room(called):
    """number of the node -> dict, of this room (hex)"""
    folder = next(iter(glob.glob('%s/kods/%04d_*' % (DISC, W.file_of(int(called, 16))))), '')
    graphics, moves = (next(iter(glob.glob(folder + x)), None) if folder else None for x in ('/0002_*.bin', '/0003_*FAS_.bin'))
    b = open(graphics, 'rb').read() if graphics else b''
    if b'LFVW' not in b and b'LFLB' not in b:
        return {}
    ns = next((W.R.nodes(b, o) for o, t, _ in W.R.chunks(b) if t == 'FSS'), [])
    world, out = W.R.world(ns), {}
    for i, n in enumerate(ns):
        if n['kind'] in (DISC_, SHEET):
            m = FLIP @ world[i][0] @ FLIP
            m[:3, 3] *= .01
            out[str(i)] = dict(at=m[:3].reshape(-1).round(5).tolist(), **numbers(b, n, called), tracks=[0, []])
        n['name'] = W.name(n['name'].encode('latin1'))
    ring = W.R.Ring(n['name'] for n in ns)
    b = open(moves, 'rb').read() if moves else b''
    for node, alone, kind, before, after, many, at in V.tracks(b) if b else ():
        i, first = str(ring.find(node)), kind - (1 - kind % 2)
        if i in out and first in CHANGES and many > 0:
            what, wide = CHANGES[first]
            out[i]['tracks'][0] = alone
            out[i]['tracks'][1].append([what, ['line' if kind == first else 'curve', before, after, M.keys(b, at, many, wide, kind == first)]])
    return out


if __name__ == '__main__':
    told.no_options()
    to = os.environ.get('RADIATA_OUT', DATA)
    out = {r: v for r, v in ((r, room(r)) for r in sorted(os.listdir(DATA + '/rooms'))) if v}
    json.dump(out, open(to + '/warps.json', 'w', newline='\n'), separators=(',', ':'))
    for r, v in out.items():
        print(r, {n: ['disc' if 'round' in x else 'sheet', [t[0] for t in x['tracks'][1]]] for n, x in v.items()})
