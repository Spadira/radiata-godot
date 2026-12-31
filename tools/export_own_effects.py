"""export_own_effects.py [--out FOLDER]
What fighters start on themselves, without a hit, a thing or a command: effects of source 14 (command d5 of the story language), and the lasting look that goes with them.
OUT/battle/own_effects.json
  starts  who -> variant ("" = every one) -> [[effect, value]], script 2 of set 20 of his own file, which the original runs once he is shown (FigureEffects_Update)
  looks   who -> variant -> number of the lasting movement of his figure that he has instead of the first (the same scripts)
  half    who -> [first, then]: the two lasting movements one after the other from half of his HP on (script 3 of the same set)
  bumps   set of movements "F_3_N" -> movement -> [[time, 1 others bump into him or 0 they walk through him]] (command 2f, bit 0 of the body)
  fades   the same -> [[time, rounds, how solid he is afterwards from 0 to 1, [movements]]] (command 32); the movements, if any: when one of them comes next it is left out, as while a cloud walks on;
          and a fifth where a colour goes with it: [which of his three colours, 1 = the one that goes for what he holds too, red, green, blue]
  begins  the same -> time at which the movement begins instead of 0 (command 24 kind 4, at the very start)
  back    the same -> time at which he is put back on his place of the fight (command 2d with that place)
  moves   set of movements "F_3_N" -> movement -> [[time in 1/60 s, or "end" = when the movement is left, effect, value, or null = it ends]]
  leaves  the same -> time at which he is taken out of the fight, whole and without a reward (command 04: script 3 of set 20, actor_away)
  goes    the same -> [time, which free place: 1 one of 150 to 169 by chance, 2 one of 240 to 249, 3 one of both, 4 of 160 to 169 the one nearest to his target, time the movement goes back to while none is free or null] (d2)
  rushes  the same -> [[time, goes back to, goes on at, rounds at most]]: the running part of a rush is played again until a hit has landed or a wall is within 200 cm (command 24 kind 4 behind three tests)
  skips   the same -> [[time, time it goes on at]] in the movements with a rush
  joins   the same -> [[time, creature or person, model, how many of the side may live at most before it, or 0 = no limit, free place as in goes, or the part of his figure where the new one stands]] (20 and d0)
  comes   who is called -> [movements he plays before he fights, rounds he fades in] (script 3 of set 20 of his own file)
  figures figure -> number of the lasting movement -> [length in 1/60 s, node -> tracks as in own_moves.json], only those the lists above name
The commands are read as patterns, not run. What script 2 or 3 does besides is counted and printed: it is only seen or lets walls and floor no longer hold somebody.
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools."""
import argparse, collections, glob, json, os, struct
import disc
import export_missiles as M
import export_own as O
import export_people as P
import roomfile as R
from export_room import HERE, write

FIGHTS = 20                                                                    # set of a file's own scripts that is for fights
BEGINS, LATER = 2, 3                                                           # its scripts: once he is shown, and the one that goes on
EFFECT, MOTION, JUMP, BODY, COLOUR, TIME, PLACE, MAKE, LIST, START, PUT = 0xd5, 0x23, 0x02, 0x2f, 0x32, 0x24, 0x2d, 0x20, 0xd2, 0x04, 0x30
WHOLE = 0x40, 0x42, 0x14a, 0xe000014a, 0xe0000040, 0xe0000140, 0x20000042        # kinds of command 32 that change how solid the whole figure is, some its colour with it, and stay behind the movement; the last is that of five whose movement 19, the leave of the defeated, ends so
TO_HIS_PLACE = 0x1008b                                                          # first word of command 2d: to the place of the room a variable names
READ, EQUAL, NEXT = 0x14, 2, 0x34000000                                         # command 14 puts a value into a variable, condition 02 compares it; the value: which movement comes next
HIT_LANDED, WALL_NEAR = 0x13, 0x11                                             # conditions of command 02: one of his hits has landed, a wall lies ahead
RIDER, CALLED = 5, 7                                                           # third word of command 20 for those who fight
FOR_WHOM = range(1, 1177)                                                      # people and creatures; higher numbers are things and lights


def effect(bits, a):
    """command d5 behind its two actor words: [effect without its source, value, or None = it ends]; None = it is about somebody else"""
    if bits & 3:
        return None
    return [a[0] & 0xfff, None if bits & 0x80 else a[1] - (a[1] >> 31 << 32)]


def lasting(bits, a):
    """command 23 for the actor himself: number of the lasting movement (place 8 of the original's numbers = the figure's own), None = another kind"""
    return a[1] & 0x3ffff if not bits & 1 and a[1] >> 24 == 8 else None


def real(word):
    """the float a word of a script stands for"""
    return round(struct.unpack('<f', struct.pack('<I', word))[0], 4)


def by_variant(w):
    """(variant or '', op, bits, words) of script 2: commands behind "if self.variant != n goto" count for variant n until the place it jumps to"""
    end = w[2] if 0 < w[2] < len(w) else len(w)
    i, only, until = 3, '', 0
    while i < end:
        op, n = w[i] & 255, w[i] >> 8 & 255 if w[i] & 255 < 0xf0 else 0
        a = w[i + 1:i + 1 + n]
        if i >= until:
            only = ''
        if op == JUMP and len(a) == 3 and a[0] >> 24:
            only, until = str(a[2]), i + 1 + n + (a[0] & 0xffffff)
        else:
            yield only, op, w[i] >> 16 & 255, a
        i += 1 + n


def unless(rows, i):
    """for which next movements the script jumps over row i: "if the next is n goto behind it", as asked in the rows before it at the same time"""
    found, asks = [], {}
    for t, op, bits, a in rows[:i]:
        if t != rows[i][0]:
            asks = {}
        elif op == READ and len(a) == 3:
            asks[a[1]] = a[2]
        elif op == JUMP and a[0] >> 24 == EQUAL and asks.get(a[1]) == NEXT:
            found.append(a[2])
    return found


def fades_of(w):
    """[time, pictures it takes, how solid, for which next movements it does not count, and with a colour besides: [which of the three, red, green, blue]] for each command 32 of that kind"""
    out, own = [], list(M.rows(w))
    for i, (t, op, bits, a) in enumerate(own):
        if op == COLOUR and not bits & 3 and a[0] in WHOLE:
            row, but = [t if t is not None else 0, a[1], real(a[-1])], unless(own, i)
            if a[0] & 2:                                                       # with bit 29 also on what he holds: the colour that goes for that is the second
                row += [but, [1 if a[0] >> 29 & 1 else a[0] >> 3 & 3] + [real(x) for x in a[2:5]]]
            elif but:
                row.append(but)
            out.append(row)
    return out


def name(words):
    """letters packed into words"""
    return struct.pack('<%dI' % len(words), *words).split(b'\0')[0].decode('ascii')


def in_time(rows):
    """what the script of one movement does to the course of the fight: {list of the file: rows}"""
    out = collections.defaultdict(list)
    limit, tests = 0, None
    for i, (t, op, bits, a) in enumerate(rows):
        same = [r for r in rows[i + 1:i + 16] if r[0] == t]
        if op == START and bits == 2 and a == [3]:
            out['leaves'] = t
        elif op == JUMP and a[0] >> 24 == HIT_LANDED:
            tests = t
        elif op == JUMP and a[0] >> 24 == 2:
            limit = a[2]
        elif op == TIME and not bits & 3 and a[0] == 4 and t != 'end':
            if tests != t:
                out['skips'].append([t, real(a[1])])
            elif not out['rushes'] or out['rushes'][-1][0] != t:
                out['rushes'].append([t, real(a[1]), None, limit])
            else:
                out['rushes'][-1][2] = real(a[1])
        elif op == LIST and bits == 8:
            back = [real(r[3][1]) for r in same if r[1] == TIME]
            out['goes'] = [t, a[0] & 0xffff, back[0] if back else None]
        elif op == MAKE and bits & 1 and a[0] < 2000:
            where = [r[3][1] & 0xffff for r in same if r[1] == LIST and r[2] == 9] or [name(r[3][2:5] if r[2] == 3 else r[3][2:4]) for r in same if r[1] == PUT]
            out['joins'].append([t, a[0], a[2] & 0xffff, limit if a[1] == CALLED else 0, where[0]])
    if 'rushes' not in out:
        out.pop('skips', 0)
    if 'goes' in out and out['goes'][2] is not None:
        out.pop('skips', 0)
    return out


# what the scripts of fighters and their movements order by themselves, into battle/own_effects.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/data')
    out = a.parse_args().out
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places = P.Image(iso, folder), disc.sectors(folder)
    found = dict(starts={}, looks={}, half={}, moves={}, bumps={}, fades={}, begins={}, back={}, leaves={}, goes={}, rushes={}, skips={}, joins={}, comes={}, figures={})
    rest, wanted = collections.Counter(), collections.defaultdict(set)
    for who in FOR_WHOM:
        try:
            i, n, file = P.number(who)
        except TypeError:                                                      # no such person
            continue
        image.index = P.opened(P.piece(image.list, 2 + i))
        own = P.scripts(P.piece(image.person(n, P.EVENTS, FIGHTS, file), 2))
        for variant, op, bits, words in by_variant(own[BEGINS]) if BEGINS in own else ():
            if op == EFFECT and effect(bits, words):
                found['starts'].setdefault(str(who), {}).setdefault(variant, []).append(effect(bits, words))
            elif op == MOTION and lasting(bits, words):
                found['looks'].setdefault(str(who), {})[variant] = lasting(bits, words)
                wanted[who].add(lasting(bits, words))
            elif op not in (0x00, 0x04, 0x0f):                                  # end, start, pause
                rest['%d: %02x' % (who, op)] += 1
        if str(who) in found['starts'] and LATER in own:
            later = [lasting(bits, words) for op, bits, words in P.commands(own[LATER]) if op == MOTION]
            if len(later) == 2 and all(later):
                found['half'][str(who)] = later
                wanted[who].update(later)
    for f in sorted(glob.glob(out + '/battle/moves/*_[34]_*.json')):
        for k, w in json.load(open(f, encoding='utf8')).items():
            rows = [[t if t is not None else 0] + effect(bits, words) for t, op, bits, words in M.rows(w) if op == EFFECT and effect(bits, words)]
            if rows:
                found['moves'].setdefault(os.path.basename(f)[:-5], {})[k] = rows
            rows = [[t if t is not None else 0, words[1] & 1] for t, op, bits, words in M.rows(w) if op == BODY and not bits & 1 and words[0] & 1]
            if rows:
                found['bumps'].setdefault(os.path.basename(f)[:-5], {})[k] = rows
            rows = fades_of(w)
            if rows:
                found['fades'].setdefault(os.path.basename(f)[:-5], {})[k] = rows
            for what, rows in () if int(k) % 50 < 19 else in_time([[t if t is not None else 0, op, bits, words] for t, op, bits, words in M.rows(w)]).items():
                if rows or rows == 0:
                    found[what].setdefault(os.path.basename(f)[:-5], {})[k] = rows
            for t, op, bits, words in M.rows(w):
                if op == TIME and not bits & 3 and words[0] == 4 and not t:
                    found['begins'].setdefault(os.path.basename(f)[:-5], {})[k] = real(words[1])
                elif op == PLACE and not bits & 3 and words[0] == TO_HIS_PLACE:
                    found['back'].setdefault(os.path.basename(f)[:-5], {})[k] = t
    for who in sorted({r[1] for x in found['joins'].values() for y in x.values() for r in y if r[3]}):
        i, n, file = P.number(who)
        image.index = P.opened(P.piece(image.list, 2 + i))
        own = P.scripts(P.piece(image.person(n, P.EVENTS, FIGHTS, file), 2)).get(LATER, [0, 0, 0])
        rows = list(P.commands(own))
        fades = [a[1] for op, bits, a in rows if op == COLOUR and a[0] == 0x60]
        found['comes'][str(who)] = [[a[1] & 0xffff for op, bits, a in rows if op == MOTION], fades[0] if fades else 0]
    for who, numbers in wanted.items():
        i, n, file = P.number(who)
        image.index = P.opened(P.piece(image.list, 2 + i))
        g = disc.outfits(iso, places[file])[0]
        ns = R.nodes(g, next(o for o, t, _ in R.chunks(g) if t == 'FSS'))
        b = image.person(n, O.OWN, 1, file)
        for k in sorted(numbers):
            found['figures'].setdefault(str(file), {})[str(k)] = O.tracks(P.piece(b, 2 * k), ns, O.SEEN, R.tints(g, ns))
    write(out + '/battle/own_effects.json', found)
    print('%d with effects from the start, %d with another look, %d sets with effects in %d movements' % (len(found['starts']), len(found['looks']), len(found['moves']), sum(len(x) for x in found['moves'].values())))
    print('passed over in the first scripts:', dict(rest))


if __name__ == '__main__':
    main()
