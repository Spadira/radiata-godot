"""export_fight_show.py -- what is seen of a fight besides rooms and people:
battle/held.json     weapon or shield -> [figure, figure, name of the part of the body it is hung on] (Worn_Switch, Worn_Attach)
flat/fight.json      the moving pictures of the bars, numbers and words: per number its length, what comes at its end, how many pieces, keys (PAF1, widgets.md of radiata-decomp)
flat/fight_24_1.png  the sheet they are cut from, once for each way its colours are read
battle/marks.json    figures that only show something, as the mark on the target and the sparks of hits: file -> which nodes turn to the camera (1 round x, 2 y, 4 z), and per movement how solid and coloured each part is and what it sounds like;
moves/2031_5_1.json  their movements
flat/faces/N.png     the small portraits, N = person + 2000 for every two outfits from the 3rd on
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools, and radiata-decomp beside this folder."""
import glob, json, os, struct, sys
import numpy as np
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.environ.get('RADIATA_DECOMP', os.path.join(HERE, '..', '..', 'radiata-decomp')) + '/tools/py')
import disc as game
del sys.modules['disc'], sys.path[0]                                            # this folder has a disc.py of its own
sys.path.insert(0, HERE)
import disc, roomfile as R
import export_people as P
import export_walk as W
S = struct.unpack_from
DATA = os.path.join(HERE, '..', 'data')
THINGS, SHEETS, MOVING, PORTRAITS = 23, 195, 203, 205                           # files as the game counts
MARK, SPARK, THEFT, SWING = 4035, 4001, 4064, 4002                             # the figure below the target; those of table HitSpark_Table; the way of a blade, called by the scripts of attacks
SHEET, PACK = 1, 4                                                             # the ones of fights (Fight_Begin)
ON = {1: 'Weapon', 2: 'Shield', 3: 'Acceso'}
WORDS = 2, 1, 1, 1, 1, 1, 2, 1, 1, 1, 4, 1, 1                                    # of each kind of change


def kods(b):
    """{number: (where, key)} of a pack"""
    head, = S('<I', b, 4)
    n, two, shift, keys = head & 0xffff, head >> 20 & 1, head >> 16 & 15, head >> 29 & 1
    wide = 2 if two else 4
    at = S('<%d%s' % (n, 'H' if two else 'I'), b, 8)
    key = S('<%d%s' % (n, 'h' if two else 'i'), b, 8 + n * wide) if keys else (0,) * n
    base = 8 + n * wide * (1 + keys)
    return {i: (base + (a << shift), key[i]) for i, a in enumerate(at) if a != (1 << 8 * wide) - 1}


# unpacked, if it is packed
def opened(b):
    return game.unpack(b) if b[:3] == b'SLZ' else b


def block(d, n):
    """the nth packed piece of a file whose pieces begin at sectors, counted from 1"""
    return d[[p for p in range(0, len(d), 2048) if d[p:p + 3] == b'SLZ'][n - 1]:]


# what a key of a moving picture says, by its kind: two numbers, a size, a turn, a colour ..
def value(kind, b):
    if kind in (2, 4):
        return list(S('<hh', b))
    if kind in (3, 5):
        return list(S('<HH', b))
    if kind == 6:
        return [round(x, 5) for x in S('<ff', b)]
    if kind == 9:
        return round(S('<f', b)[0], 5)
    v = S('<%dI' % (len(b) // 4), b)
    return list(v) if len(v) > 1 else v[0]


def moving(b, p):
    """[length, end, pieces, keys]; key: [time, [[piece, [[kind, added, value] ..]] ..]]"""
    assert b[p:p + 4] == b'PAF1'
    flags, _, length, pieces = S('<HHHH', b, p + 4)
    q, keys = p + 16, []
    while True:
        time, many, _, on = S('<HHII', b, q)
        c, all_ = q + 12, []
        for _ in range(many):
            piece, mask = S('<HxxI', b, c)
            c += 8
            what = []
            for kind, words in enumerate(WORDS):
                how = mask >> 2 * kind & 3
                if how:
                    what.append([kind, how - 1, value(kind, b[c:c + 4 * words])])
                    c += 4 * words
            all_.append([piece, what])
        keys.append([time, all_])
        if not on:
            return [length, flags >> 14, pieces, keys]
        q += 4 * on


def sheet(b, kind, palette):
    """a sheet holds two pictures, one in each half of its bytes (kinds 24 and 2c, hexadecimal), with palettes of 16"""
    (_, _, _, colours), (_, wide, high, raw) = R.uploads(b, 0)
    colours, i = np.frombuffer(colours, 'u1').reshape(-1, 4), np.arange(16)
    bytes_ = np.frombuffer(raw, 'u1').reshape(high, wide)
    out = colours[(palette // 2 * 32 + palette % 2 * 8 + i % 8 + i // 8 * 16) % len(colours)][bytes_ & 15 if kind == 0x24 else bytes_ >> 4].copy()
    out[..., 3] = np.minimum(out[..., 3].astype(int) * 255 // 128, 255)
    return out


SEEN = {22: ('solid', 'curve', 16), 23: ('solid', 'line', 8), 24: ('solid', 'curve', 16), 37: ('colour', 'line', 16), 38: ('colour', 'line', 16), 39: ('colour', 'curve', 48),
        42: ('clear', 'line', 8), 43: ('clear', 'line', 8), 44: ('clear', 'curve', 16)}


def shown(b):
    """node -> value -> [form, before, after, keys] of a movement: what export_walk.motion leaves out"""
    h, out = W.table(b), {}
    start = h - S('<I', b, h + 8)[0]
    for o in S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        node, count = W.name(b[q:q + 16]), S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, _, _, kind, many, size = S('<BBBBhhi', b, q)
            if kind in SEEN and many > 0:
                what, form, wide = SEEN[kind]
                out.setdefault(node, {})[what] = [form, before, after, W.keys(b, q + 16, many, W.VIEW if wide < 48 and what != 'colour' else None, form, wide)]
            q += size
    return out


def noises(w):
    """[time, set, number, loudness] of the script of a movement"""
    out, i, t = [], 3, 0
    while w and i < len(w):
        op, n = w[i] & 255, w[i] >> 8 & 255
        if op >= 0xf0:
            if op == 0xf0 and w[i] >> 28 & 7 == 7:
                break
            if op == 0xf0 and w[i] >> 28 & 7 == 3:
                t = (w[i] >> 8 & 0xfffff) - ((w[i] >> 8 & 0x80000) << 1)
            i += 1
            continue
        if op == 0x75:
            out.append([max(t, 0), w[i + 1] >> 16 & 31, w[i + 2] & 0xffffffff, w[i + 3] & 0xffff])
        i += 1 + n
    return out


# mark on the target, sparks, blades: their movements, noises and how they turn to the camera, into marks.json
def marks():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places, out = P.Image(iso, folder), disc.sectors(folder), {}
    wanted = {MARK, SPARK, THEFT, SWING} | {h['m4'] for f in glob.glob(DATA + '/battle/attacks/*.json') for r in json.load(open(f, encoding='utf8')) for a in r['attacks'].values() for h in a['hits']}
    for who in sorted(w for w in wanted if w > 4000):
        i, n, file = P.number(who)
        P.cast((who, [(5, 1)], iso, folder, DATA))
        b = disc.outfits(iso, places[file])[0]
        o = next(o for o, t, _ in R.chunks(b) if t == 'FSS')
        turn = {k: b[o + x['at'] + 0x1c] >> 4 & 7 for k, x in enumerate(R.nodes(b, o))}
        image.index = P.opened(P.piece(image.list, 2 + i))
        b, moves = image.person(n, 5, 1, file), {}
        for k in range(0, len(P.parts_of(b)), 2):
            if P.piece(b, k):
                moves[k // 2] = dict(parts=shown(P.piece(b, k)), noises=noises(P.script(P.piece(b, k + 1))))
        out[file] = dict(turn={k: v for k, v in turn.items() if v}, moves=moves)
    json.dump(out, open(DATA + '/battle/marks.json', 'w', newline='\n'), separators=(',', ':'))
    return len(out)


# things in hands, moving pictures, sheets, faces and marks
def main():
    D = game.Disc(os.environ['RADIATA_ISO'])
    for x in ('battle', 'flat/faces'):
        os.makedirs(os.path.join(DATA, x), exist_ok=True)
    one = lambda n: next(iter(game.pieces(D.file(n))))[2]
    b, held = one(THINGS), {}
    for i in range(1, len(b) // 28):
        figures, kind, last = S('<2H', b, 28 * i), b[28 * i + 0x14] >> 4, S('<I', b, 28 * i + 0x18)[0]
        figures = [f if 3000 < f < 3187 else 0 for f in figures]
        if any(figures) and kind in ON:
            held[i] = figures + ['%s%d%d' % (ON[kind], (last >> 7 & 15) % 10, last >> 30)]
    json.dump(held, open(DATA + '/battle/held.json', 'w', newline='\n'), separators=(',', ':'))

    pack = opened(block(D.file(MOVING), PACK))
    moves = {n: moving(pack, p) + [key] for n, (p, key) in kods(pack).items()}
    json.dump(moves, open(DATA + '/flat/fight.json', 'w', newline='\n'), separators=(',', ':'))
    picture = opened(block(D.file(SHEETS), SHEET))
    used = {(v >> 8 & 255, v >> 20) for m in moves.values() for _, all_ in m[3] for _, what in all_ for kind, _, v in what if kind == 8 and v & 255 in (0x18, 255) and v >> 8 & 255 != 255}
    used |= {(0x24, 1), (0x2c, 4)}
    for kind, palette in used:
        Image.fromarray(sheet(picture, kind, palette)).save('%s/flat/fight_%x_%d.png' % (DATA, kind, palette))
    faces = 0
    d = D.file(PORTRAITS)
    for _, key, p, size in game.pack(d):
        f = opened(d[p:p + size])
        if f[:3] == b'FIS':
            picture = R.picture(f, 0)
            if picture is not None:
                Image.fromarray(picture).save('%s/flat/faces/%d.png' % (DATA, key))
                faces += 1
    print('%d things to hold, %d moving pictures, %d ways to read the sheet, %d portraits, %d figures for marks and sparks' % (len(held), len(moves), len(used), faces, marks()))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
