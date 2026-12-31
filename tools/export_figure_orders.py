"""export_figure_orders.py -- what the figures of a fight (missiles, lights, helpers, clouds) order besides flying: noises (75), their end (76),
shaking of the camera (57, 58) and of the room (4a). Writes data/orders/figure_orders.json:
own    figure -> number of its own script -> phase -> [[pictures of 1/60 s since the phase began, command, its byte of bits, words]]
       phases: "start" from the first order until it waits for a hit, the ground or the end of its way; "hit1", "hit2" when it has met somebody so many
       times; "end" when it ends without a hit
moves  file of the figure -> movement -> [[time in the movement, 1/60 s, -1 = when the movement is left, command, bits, words]]
A figure's own script is walked through once for each phase, with the answers that phase gives to its questions; the strength of a spell counts as 1
(only the barrel 4057 asks for it, and it sounds the same at every strength).
Needs RADIATA_DISC and RADIATA_ISO and data/moves of the figures (export_missiles.py, export_shown.py)."""
import json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_people as P

DATA = os.path.join(HERE, '..', 'data')
ORDERS = 0x75, 0x76, 0x57, 0x58, 0x4a                                          # what is kept
FIRST, LAST = 4001, 5000                                                       # numbers of such figures
LONGEST = 3600                                                                 # pictures; a wait without an end is cut here, nothing comes behind it


def real(x):
    """32 bits as a number with a fraction"""
    return struct.unpack('<f', struct.pack('<I', x & 0xffffffff))[0]


def signed(x):
    """18 bits of a jump, in words"""
    return (x & 0xffffff) - ((x & 0x800000) << 1)


def beside(w):
    """rows of the script beside a movement: [time, command, bits, words], time -1 behind the label of the end"""
    out, i, t = [], 3, 0
    end = w[2] if 0 < w[2] < len(w) else len(w)
    while i < end:
        op, n = w[i] & 255, w[i] >> 8 & 255
        if op >= 0xf0:
            kind = w[i] >> 28 & 7
            if op == 0xf0 and kind == 7:
                t = -1
            elif op == 0xf0 and kind == 3:
                t = max((w[i] >> 8 & 0xfffff) - ((w[i] >> 8 & 0x80000) << 1), 0)
            i += 1
            continue
        if op in ORDERS:
            out.append([t, op, w[i] >> 16 & 255, [x & 0xffffffff for x in w[i + 1:i + 1 + n]]])
        i += 1 + n
    return out


class Way:
    """walks through a figure's own script; lengths: number of a movement -> pictures"""

    # w: the words of a script; lengths: movement -> its length
    def __init__(self, w, lengths):
        self.w, self.lengths = w, lengths
        self.end = w[2] if 0 < w[2] < len(w) else len(w)

    def holds(self, kind, a, b, hits, over):
        """the answer to a question in a phase: hits so far, over = its way has ended. None = the figure waits here for a hit or the end"""
        k, turned = kind & 0x7f, kind >> 7
        sign = a >> 29 & 3
        ask = lambda x, y: {0: x == y, 2: x >= y, 3: x > y}.get(sign, False)
        if k == 0x13:
            yes = ask(hits, b)
        elif k == 0x12:                                                        # height over the ground: that of the end without a hit
            yes = ask(0 if over else 1000, b)
        elif k == 2 and a & 0xfff == 1100:                                     # the way goes on
            yes = ask(0 if over else 1, b)
        elif k == 2:                                                           # own variables: 1 = strength of the spell, everything else is somebody who is there
            yes = ask(1 if a & 0xfff == 1001 else 9, b)
        elif k == 1:                                                           # flag 1f41 (hex): figures may be made
            yes = ask(1, b)
        elif k == 7:                                                           # a value of an actor: nobody is defeated
            yes = ask(100, b)
        else:
            yes = True
        return yes != bool(turned)

    def walk(self, i, hits, over):
        """from word i on: (rows with their time, the word at which it begins to wait for the next hit or the end, None = the script ends)"""
        out, t, waits, plays, seen, asked = [], 0, 0, 0, {}, False
        w = self.w
        while i < self.end:
            op, n, bits = w[i] & 255, w[i] >> 8 & 255 if w[i] & 255 < 0xf0 else 0, w[i] >> 16 & 255
            a, on = w[i + 1:i + 1 + n], w[i] >> 31
            here = i
            i += 1 + n
            if op == 0:
                return out, None
            if op == 0x02:
                kind = a[0] >> 24
                if not kind or self.holds(kind, a[1], a[2], hits, over):
                    i += signed(a[0])
                    if i <= here:                                              # it goes round: this is where it waits
                        if asked:
                            return out, i
                        return out, None
                elif kind & 0x7f in (0x13, 0x12) or kind & 0x7f == 2 and a[1] & 0xfff == 1100:
                    asked = True
            elif op == 0x05 and self.holds(bits, a[0], a[1], hits, over):
                return out, None
            elif op in ORDERS:
                out.append([t, op, bits, [x & 0xffffffff for x in a]])
            elif op == 0x23 and not bits & 1 and len(a) > 1 and not bits >> 6:
                plays = t + self.lengths.get(a[1] & 0xffffff, 0) if not bits & 2 or a[-1] != 0xffffffff else LONGEST
            elif op == 0x03 and a:
                if a[0] & 0xffff == 1:
                    waits = max(waits, real(a[1]))
                elif a[0] & 0xffff == 6 and a[0] >> 16 & 1:
                    waits = max(waits, plays - t)
            if not on:
                t += max(1, round(waits))
                waits = 0
                if t >= LONGEST:
                    return out, None
        return out, None

    def phases(self):
        """phase -> rows"""
        out = {}
        rows, at = self.walk(3, 0, False)
        out['start'] = rows
        hits = 1
        first = at
        while at is not None and hits < 5:
            rows, then = self.walk(at, hits, False)
            out['hit%d' % hits] = rows
            at, hits = then, hits + 1
        if first is not None:
            out['end'], _ = self.walk(first, 0, True)
        return {k: v for k, v in out.items() if v}


def lengths_of(file):
    """movement -> how long, pictures: those of the figure's own file and over them its set 5.1"""
    out = {}
    for name in ('%d' % file, '%d_5_1' % file):
        path = '%s/moves/%s.json' % (DATA, name)
        if os.path.exists(path):
            out.update({int(k): v['length'] for k, v in json.load(open(path, encoding='utf8')).items()})
    return out


# orders in the scripts of all figures and beside their movements into orders/figure_orders.json
def main():
    image, own, moves = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']), {}, {}
    for who in range(FIRST, LAST):
        try:
            i, n, file = P.number(who)
            image.index = P.opened(P.piece(image.list, 2 + i))
            scripts, beside_ = P.scripts(P.piece(image.person(n, P.EVENTS, 1, file), 2)), image.person(n, 5, 1, file)
        except (IndexError, KeyError, TypeError, struct.error):
            continue                                                           # there is no figure of this number
        lengths = lengths_of(file)
        for k, w in scripts.items():
            found = Way(w, lengths).phases()
            if found:
                own.setdefault(str(who), {})[k] = found
        for k in range(1, len(P.parts_of(beside_)) if beside_ else 0, 2):
            w = P.script(P.piece(beside_, k))
            rows = beside(w) if w else []
            if rows:
                moves.setdefault(str(file), {})[k // 2] = rows
    os.makedirs(os.path.join(DATA, 'orders'), exist_ok=True)
    with open(os.path.join(DATA, 'orders', 'figure_orders.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(own=own, moves=moves), f, separators=(',', ':'))
    print('%d figures with orders in their own scripts, %d with orders beside their movements' % (len(own), len(moves)))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
