"""export_missiles.py -- what attacks send off: arrows, thrown things, magic balls, bursts. Writes data/battle/missiles.json:
sent     "F_3_N" (file and set of movements of a fighter) -> movement -> [what is sent at which time of the movement (below 0 = when it begins, before he has glided into it), and how many pictures (pauses) later;
         whom it is for, where it begins and at which level of a spell it is sent, in the words of missile_rows.py;
         speed, until: how fast its first movement runs and at which time of it that is over, if its sender says so]
names    1 = whom and where are told in those words; a file without it has only the numbers of the script's variables (target, follows, stays)
figures  figure -> file, balls that strike, scripts (how it flies; what ends it, how, and how it turns: missile_ends.py), windows (movement -> [time, strikes or not])
data/battle/missile_sizes.json (those that are not as large as they are made: set -> movement -> place in that list -> [x, y, z])
data/battle/missile_begins.json (with which movement its sender lets it begin, as missile_sizes.json)
and data/battle/missile_marks.json (how their parts are coloured, as marks.json) with the movements data/moves/F_5_1.json of those figures.
The rows of commands are read as patterns (Cmd20_Actor, Cmdd0_FighterAct, Cmd2a_Move, Cmd2d_LookAt, Cmd35_LeaveWhen of the game; docs/story-commands.md of radiata-decomp),
not run by a script machine: what does not fit a pattern is counted in "odd".
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools, and data/battle/moves of export_battle.py.
--sizes writes only missile_sizes.json and missile_begins.json. --into FOLDER writes the four files there instead, --what-is-new prints where a new missiles.json differs from the one in data/."""
import glob, json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_battle as B
import export_fight_show as F
import export_people as P
import disc
import missile_ends as E
import missile_rows as N
S = struct.unpack_from
DATA = os.path.join(HERE, '..', 'data')
EVENTS = P.EVENTS                                                              # part of a figure's file with its own scripts
LAST = 0x26ea                                                                  # the actor a script has made last
EARLY = -999                                                                   # the time of the label at the very start of a script
SOLID = 0xc00000                                                               # bits of the body: its two kinds of striking shapes are on


# 32 bits as a number with a fraction
def real(x):
    return round(struct.unpack('<f', struct.pack('<I', x & 0xffffffff))[0], 6)


# 16 letters in four words
def name(words):
    return struct.pack('<4I', *words).split(b'\0')[0].decode('latin1')


def rows(w):
    """(time or None behind the end label, op, bits, words) of a script; time None before the first label"""
    return ((t, op, bits, a) for _, t, op, bits, a in placed(w))


def placed(w):
    """as rows(), with the place of each command in the script before it"""
    end = w[2] if 0 < w[2] < len(w) else len(w)
    i, t = 3, None
    while i < end:
        op = w[i] & 255
        n = w[i] >> 8 & 255 if op < 0xf0 else 0
        if op == 0xf0:
            kind = w[i] >> 28 & 7
            if kind == 3:
                t = (w[i] >> 8 & 0xfffff) - ((w[i] >> 8 & 0x80000) << 1)
                t = max(t, 0) if t > -100000 else 0
            elif kind == 7:
                t = 'end'
        else:
            yield i, t, op, w[i] >> 16 & 255, [x & 0xffffffff for x in w[i + 1:i + 1 + n]]
        i += 1 + n


FIRST, V0 = 0x26e1, 0x3e8                                                  # the actor whose number is in the script's own variable 0, and that variable itself
WEAPON = 'MagicPoint'                                                          # the node of a staff its magic comes out of
SELF = 9953                                                                    # variable 0 of a fighter's script: he himself


def fighter(bits, a):
    """command d0 behind its actor word: who owns it, the target, parts, blow"""
    a = list(a)
    out = dict(owner=a.pop(0) & 0xffff if bits & 2 else 0, target=a.pop(0) & 0xffff if bits & 8 else 0, add=bits >> 2 & 1)
    parts = struct.pack('<2I', *a[:2])
    out.update(missile=parts[3] == 2, blow=parts[6], brain=parts[7])
    return out


def turn(bits, a):
    """command 2d behind its actor word: [way of looking, how, extra angles, speed, whom]"""
    a = list(a)
    w = a.pop(0)
    angles = [real(a.pop(0)) if w >> 6 + k & 1 and a else 0.0 for k in range(3)]
    for k in (10, 11):
        if w >> k & 1:
            del a[:3]
    speed = real(a[0]) if w >> 12 & 1 and a else 0.0
    return dict(at=w & 15, how=w >> 4 & 3, angles=angles, speed=speed, whom=a[-1] & 0xffff if bits & 2 and a else 0)


def follows_turn(bits, a):
    """command 2d behind its actor word, kind 9: the turn of somebody is taken over (Turner_FacePerson, Follow_WorkOut). [part of his whose turn it is, '' = he himself; the three angles by which it is
    turned further, in its own axes; 1 = in every round, 0 = once]; None = another kind. A node of the weapon (MagicPoint) counts only when the weapon is the one that is named: a person has no
    such part, and then his own turn counts (Follow_FindMatrix)"""
    w = a[0]
    if w & 15 != 9 or not w >> 16:
        return None
    k = 1 + sum(w >> i & 1 for i in (6, 7, 8)) + 2 * (w >> 12 & 1)
    part = name(a[k:k + 4]) if bits >> 2 & 3 == 1 else ''
    if bits & 2:
        part = WEAPON
    elif part == WEAPON:
        part = ''
    angles = turn(bits, a)['angles'] if w >> 13 & 1 else [0.0, 0.0, 0.0]        # without that bit the original works them out and throws them away
    return [part, [round(x, 4) for x in angles], int(w >> 16 == 0xffff)]


def size(bits, a):
    """command 32 behind its actor word (Cmd32_ActorColour): the size it gives the figure at once, [x, y, z]; None = it says nothing of it"""
    f, k = a[0], 2 + (4 if bits >> 1 & 3 == 1 else 0)                               # which values follow; behind the time and the name of a part
    if a[1] or not f >> 11 & 1 or k == 6 and name(a[2:6]) != 'Root':                  # over a time, or of a part: other figures than missiles
        return None
    k += (3 + 3 * (f & 1) if f >> 1 & 1 else 0) + (1 + (f >> 5 & 1) if f >> 6 & 1 else 0) + (3 if f >> 10 & 1 else 0)
    return [round(real(x), 4) for x in a[k:k + 3]]


def tone(bits, a):
    """command 32 behind its actor word: the colour it gives the whole figure at once, {own: [r, g, b]} = its own colour, which a movement that names one takes back, or {extra: [r, g, b, opacity]} =
    one that is multiplied with it; None = it says nothing of it"""
    f, k = a[0], 2
    if a[1] or not f >> 1 & 1 or f & 0x21 or bits & 6:                          # over a time, from another colour, of a part
        return None
    rgb = [round(real(x), 4) for x in a[k:k + 3]]
    if not f >> 3 & 3:
        return dict(own=rgb)
    return dict(extra=rgb + [round(real(a[k + 3]), 4) if f >> 6 & 1 else 1.0])


def begun(w):
    """the place in a script where its first time from 0 on stands; what lies before it is done when the movement begins"""
    i, end = 3, w[2] if 0 < w[2] < len(w) else len(w)
    while i < end and not (w[i] & 255 == 0xf0 and (w[i] >> 28 & 7 != 3 or not w[i] >> 8 & 0x80000)):
        i += 1 + (w[i] >> 8 & 255 if w[i] & 255 < 0xf0 else 0)
    return i


def sendings(w):
    """what a script makes fighters of: each `actor` of a figure with what is said about it up to the next one"""
    out, one, late, before = [], None, 0, None
    own, last = {}, None                                                       # variables of the script -> the figure in them; the figure made last
    said = N.follow(w)[0]
    for at_, t, op, bits, a in placed(w):
        if t != before:
            late, before = 0, t
        if op == 0x0f:                                                         # a pause: what follows comes a picture later
            late += 1
        if op == 0x14 and len(a) == 3 and a[0] & 0xfff == 0x110:
            own[a[1]] = last if a[2] == 0x11 else own.get(a[2])
        if op == 0x20:
            last = None
        if op == 0x2d and bits & 1 and a[1] >> 16 == 0 and 'turn' in (own.get(a[0] - FIRST + V0) or {}):
            own[a[0] - FIRST + V0]['turn'][3:] = [t]                            # from then on it keeps the turn it has
        if op == 0x23 and bits & 0xd9 == 0x11 and own.get(a[0] - FIRST + V0) and real(a[3]) != 1:      # how fast the movement runs that its sender gives it
            own[a[0] - FIRST + V0]['speed'] = real(a[3])
        if op == 0x23 and bits & 0xcf == 0x09 and own.get(a[0] - FIRST + V0):    # and at which time it is over
            own[a[0] - FIRST + V0]['until'] = real(a[3])
        if op == 0x20 and bits & 1 and a and 4000 < a[0] & 0xffff < 5000:
            last = one = dict(t=t, figure=a[0] & 0xffff, node='', angles=[0.0, 0.0, 0.0], script=0, solid=0, late=late, at=at_)
            sets = [x for k, x in enumerate(a[2 + (a[1] & 1) + (a[1] >> 1 & 1):]) if True] if len(a) > 1 else []
            one['set'] = [[x >> 10 & 63, x & 0x3ff] for x in sets[:1]]
            out.append(one)
        elif one is None or t != one['t']:
            continue
        elif op == 0x30 and bits & 1 and bits >> 1 & 3 == 1 and len(a) >= 5:
            one['node'] = name(a[-4:])
            one['from'] = a[2] & 0xffff if bits >> 5 == 1 and len(a) > 6 else 0
        elif op == 0x2d and bits & 1:
            look = turn(bits, a[1:])
            if look['at'] == 9:
                one['angles'] = look['angles']
            taken = follows_turn(bits, a[1:])
            if taken and late > one['late']:                                   # after a pause: its own script has begun by then, and a throw has its direction
                one['turned'] = taken[1]
            elif taken:
                one['turn'] = taken
        elif op == 0x32 and bits & 1:
            one['size'] = size(bits, a[1:]) or one.get('size')
        elif op == 0x23 and bits & 1 and not bits >> 6 and len(a) > 2 and a[0] == LAST and a[2] >> 24 == 3 and 'begins' not in one:
            one['begins'] = a[2] & 0xffffff                                     # the sender gives it its movement; place 3 is the set of missiles, and with bits 6-7 it would be a second one laid over (`second`)
        elif op == 0xd0 and bits & 1:
            one.update(fighter(bits, a[1:]))
        elif op == 0x2a and bits & 1 and bits >> 4 == 4 and len(a) > 1 and a[1] & 0xff not in (0, 0xff):
            # Cmd2a_Walk, way 4: the figure stays with somebody. Bits 16-17 of the word: 0 the script's own actor (the sender),
            # 1 the actor named next; bits 18-19: a part of his is named; bit 20: an offset follows. Only the plain case is
            # noted, as the actor's number (9953 = the sender himself, 9955 = the friend the help is for).
            how = a[1] >> 16
            if how & 3 < 2 and not how >> 2 & 3 and not any(a[2 + (how & 3):5 + (how & 3)]):
                one['follows'] = a[2] & 0xffff if how & 3 else SELF
            if how & 3 < 2:                                                    # every such row whole: [actor, name of his part or '', offset x y z in his own axes]
                at = 2 + (how & 3)
                part = name(a[at:at + 4]) if how >> 2 & 3 == 1 else ''
                at += 4 if how >> 2 & 3 == 1 else 0
                one['stays'] = [a[2] & 0xffff if how & 3 else SELF, part, [real(x) for x in (a[at:at + 3] + [0, 0, 0])[:3]] if how >> 4 & 1 else [0.0, 0.0, 0.0]]
        elif op == 0x2f and bits & 1 and len(a) > 2 and a[1] & SOLID:
            one['solid'] = int(bool(a[2] & SOLID))
        elif op == 0x04 and bits & 16:
            one['script'] = a[0] & 0xffff
    out = [o for o in out if 'missile' in o]
    for o in out:
        if o['at'] < begun(w):
            o['t'] = EARLY
        if 'turn' in o and not o['turn'][0] and not o['turn'][2] and 'turned' not in o:      # once, and as the sender himself is turned: `angles` says it all
            del o['turn']
        more = said.get(o.pop('at'), {})
        if more.get('waits') == o['late']:
            del more['waits']
        o.update(more)
    return out


def flight(w):
    """the pattern of a missile's own script: how it moves, what ends it, what it leaves"""
    out = dict(begins=-1, ends_with=-1, hit=0, floor=-1.0, way=0, burst=[], odd=0)
    over, said = False, N.follow(w, lambda level: {1001: level})[0]             # a spell hands its level over in variable 1
    for at_, t, op, bits, a in placed(w):
        own = not bits & 1
        if op == 0x23 and own and len(a) > 1:
            out['ends_with' if over else 'begins'] = a[1] & 0xffffff
        elif op == 0x2a and own and not over and 'push' not in out and 'throw' not in out:
            kind = bits >> 4
            if kind == 5:
                b, v = a[0], [real(x) for x in a[1:]]
                push = dict(speed=v[:3], change=[0, 0, 0], least=[0, 0, 0], most=[0, 0, 0], far=0.0)
                k = 3
                for bit, key in ((0, 'change'), (1, 'least'), (2, 'most')):
                    if b >> bit & 1:
                        push[key] = v[k:k + 3]
                        k += 3
                if b >> 3 & 1 and k < len(v):
                    push['far'] = v[k]
                push['bits'] = b
                out['push'] = push
            elif kind == 3:
                out['throw'] = [real(x) for x in a[:4]]
            elif kind == 4:
                out['follows'] = 1
            else:
                out['odd'] += 1
        elif op == 0x03 and a and a[0] == 1 and 'wait' not in out and 'push' not in out and 'throw' not in out and not out['burst']:
            out['wait'] = real(a[1])                                              # one that stays: so long until it leaves something
        elif op == 0x2d and own and not over:
            look = turn(bits, a)
            if look['at'] == 1 and look['how'] == 1:
                out['homes'] = look['speed']
        elif op == 0x02 and a and a[0] >> 24 & 0x7f == 0x13:
            out['hit'], over = 1, True
        elif op == 0x02 and a and a[0] >> 24 & 0x7f == 0x12:
            out['floor'], over = a[2], True                                    # a whole number: ends when no more than so far above the floor under it
        elif op == 0x02 and a and a[0] >> 24 & 0x7f == 2 and a[1] & 0xfff == 1100:
            out['way'] = 1
        elif op == 0x20 and bits & 1 and a and 4000 < a[0] & 0xffff < 5000:
            out['burst'].append(dict(at=at_, figure=a[0] & 0xffff, **{k: v for k, v in said.get(at_, {}).items() if k in ('levels', 'put', 'waits')}))
        elif op == 0xd0 and bits & 1 and out['burst']:
            out['burst'][-1].update(fighter(bits, a[1:]))
        elif op == 0x04 and bits & 16 and out['burst']:
            out['burst'][-1]['script'] = a[0] & 0xffff
        elif op == 0xd0 and not bits & 1 and bits & 8 and 'back' not in out:
            out['back'] = back(w, at_)
    out['burst'] = [b for b in out['burst'] if b.get('missile')]
    places = [b.pop('at') for b in out['burst']]
    if 'push' in out or 'throw' in out:
        out.update(E.ends(list(placed(w)), places))
    turns = E.turns(list(placed(w)))
    if turns:
        out['turns'] = turns
    waits = {}                                                                 # the first comes at once, the others a pause later each
    for b in out['burst']:
        if 'waits' in b:
            level = str(b.get('levels'))
            b['waits'] -= waits.setdefault(level, b['waits'])
    return out


def back(w, begins):
    """one that has hit and now takes its sender for its target (4134): how it goes back to him, from the place `begins` of its script on; moves: its movements from the hit to the end"""
    out, last = dict(moves=[], up=0.0, speed=0.0, homes=0.0, holds=0), 0
    for at_, t, op, bits, a in placed(w):
        if op == 0x23 and not bits & 1 and a[1] >> 24 == 3:
            if at_ > begins:
                out['moves'].append(a[1] & 0xffffff)
            else:
                last = a[1] & 0xffffff
        elif at_ < begins or bits & 1:
            continue
        elif op == 0x30 and bits >> 3 & 3:
            out['up'] = -real(a[2])
        elif op == 0x2a and bits >> 4 == 5:
            out['speed'] = real(a[3])
        elif op == 0x2d and turn(bits, a)['at'] == 1 and turn(bits, a)['how'] == 1:
            out['homes'] = turn(bits, a)['speed']
        elif op == 0x03 and a and a[0] == 1:
            out['holds'] = int(real(a[1]))                                      # the last wait of all: so long it stays with him before it gives
    # two of the ways out of its flight end in the same movement: the one that counts is followed by the last of all
    moves = out['moves']
    out['moves'] = [last] + moves[:2] + moves[-2:]
    return out


def windows(w):
    """[time, 1 or 0] of the script of a figure's movement: from when its shapes strike"""
    return [[t if isinstance(t, int) else 99999, int(bool(a[1] & SOLID))] for t, op, bits, a in rows(w) if op == 0x2f and not bits & 1 and len(a) > 1 and a[0] & SOLID and t is not None]


def figures_of(todo, iso, folder):
    """the figures of these numbers and of what they leave behind: (figures, how their parts are coloured, rows that fit no pattern)"""
    image, places, figures, marks, todo, odd = P.Image(iso, folder), disc.sectors(folder), {}, {}, sorted(todo), 0
    while todo:
        who = todo.pop(0)
        if str(who) in figures:
            continue
        i, n, file = P.number(who)
        image.index = P.opened(P.piece(image.list, 2 + i))
        own = P.scripts(P.piece(image.person(n, EVENTS, 1, file), 2))
        one = dict(file=file, scripts={k: flight(w) for k, w in own.items()}, windows={}, balls=[])
        for s in one['scripts'].values():
            odd += s['odd']
            todo += [b['figure'] for b in s['burst']]
        for k in range(64):
            b = image.person(n, 0, k, file)
            if b:
                one['balls'] = [s for s in B.shapes_of(b) if s[1] & 12]
                break
        if not os.path.exists('%s/moves/%d_5_1.json' % (DATA, file)):
            P.cast((who, [(5, 1)], iso, folder, DATA))
        b, moves = image.person(n, 5, 1, file), {}
        for k in range(0, len(P.parts_of(b)), 2):
            if P.piece(b, k):
                script = P.script(P.piece(b, k + 1))
                moves[k // 2] = dict(parts=F.shown(P.piece(b, k)), noises=F.noises(script))
                if script and windows(script):
                    one['windows'][k // 2] = windows(script)
        try:
            g = disc.outfits(iso, places[file])[0]
            o = next(o for o, t, _ in F.R.chunks(g) if t == 'FSS')
            turns = {k: g[o + x['at'] + 0x1c] >> 4 & 7 for k, x in enumerate(F.R.nodes(g, o))}
        except (StopIteration, IndexError, KeyError):
            turns = {}
        marks[file] = dict(turn={k: v for k, v in turns.items() if v}, moves=moves)
        figures[str(who)] = one
    return figures, marks, odd


# every set of movements for fights, then the figures that are sent
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    sent, calls, wanted, sizes, begins = {}, 0, set(), {}, {}
    for f in sorted(glob.glob(DATA + '/battle/moves/*_[34]_*.json')):
        found = {}
        for k, w in json.load(open(f, encoding='utf8')).items():
            calls += sum(1 for _, op, bits, a in rows(w) if op == 0x20 and bits & 1 and a and 4000 < a[0] & 0xffff < 5000)
            s = sendings(w)
            for i, o in enumerate(s):
                own, first = o.pop('size', None), o.pop('begins', 0)
                if first:
                    begins.setdefault(os.path.basename(f)[:-5], {}).setdefault(k, {})[i] = first
                if own and own != [1.0, 1.0, 1.0]:
                    sizes.setdefault(os.path.basename(f)[:-5], {}).setdefault(k, {})[i] = own
            if s:
                found[k] = s
                wanted.update(o['figure'] for o in s)
        if found:
            sent[os.path.basename(f)[:-5]] = found
    into = sys.argv[sys.argv.index('--into') + 1] if '--into' in sys.argv else os.path.join(DATA, 'battle')
    with open(os.path.join(into, 'missile_sizes.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(sizes, f, separators=(',', ':'))
    print('%d missiles of another size than they are made' % sum(len(x) for v in sizes.values() for x in v.values()))
    with open(os.path.join(into, 'missile_begins.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(begins, f, separators=(',', ':'))
    print('%d missiles whose sender gives them their movement, %d of them another than 1' % (sum(len(x) for v in begins.values() for x in v.values()), sum(n != 1 for v in begins.values() for x in v.values() for n in x.values())))
    if '--sizes' in sys.argv:
        return
    figures, marks, odd = figures_of(wanted, iso, folder)
    for name_, what in (('missiles.json', dict(names=1, sent=sent, figures=figures)), ('missile_marks.json', marks)):
        with open(os.path.join(into, name_), 'w', encoding='utf8', newline='\n') as f:
            json.dump(what, f, ensure_ascii=False, separators=(',', ':'))
    print('%d calls of figures in %d sets, %d of them missiles in %d movements; %d figures, %d rows that fit no pattern' % (
        calls, len(glob.glob(DATA + '/battle/moves/*_[34]_*.json')), sum(len(s) for v in sent.values() for s in v.values()), sum(len(v) for v in sent.values()), len(figures), odd))


def what_is_new(file):
    """prints which rows of this missiles.json say more than, or something else than, those of the one in data/"""
    old, new = (json.load(open(f, encoding='utf8')) for f in (os.path.join(DATA, 'battle', 'missiles.json'), file))
    for name_ in sorted(set(old['sent']) | set(new['sent'])):
        for k in sorted(set(old['sent'].get(name_, {})) | set(new['sent'].get(name_, {})), key=int):
            a, b = old['sent'].get(name_, {}).get(k, []), new['sent'].get(name_, {}).get(k, [])
            if len(a) != len(b):
                print('%s %s: %d rows, were %d' % (name_, k, len(b), len(a)))
            for i, (x, y) in enumerate(zip(a, b)):
                more = {key: y.get(key) for key in set(x) | set(y) if x.get(key) != y.get(key)}
                if more:
                    print('%s %s row %d, figure %d: %s' % (name_, k, i, y['figure'], json.dumps(more, sort_keys=True)))
    for name_, y in new['figures'].items():
        x = old['figures'].get(name_)
        for k in y['scripts']:
            if x and x['scripts'].get(k) != y['scripts'][k]:
                print('figure %s script %s: %s' % (name_, k, json.dumps({key: v for key, v in y['scripts'][k].items() if v != x['scripts'].get(k, {}).get(key)}, sort_keys=True)))
        if not x or {a: b for a, b in x.items() if a != 'scripts'} != {a: b for a, b in y.items() if a != 'scripts'}:
            print('figure %s: %s' % (name_, 'other shapes, windows or file' if x else 'new'))


if __name__ == '__main__':
    strange = [a for i, a in enumerate(sys.argv[1:]) if a not in ('--sizes', '--into', '--what-is-new') and sys.argv[i] not in ('--into', '--what-is-new')]
    if strange or sys.argv[-1] in ('--into', '--what-is-new'):                  # a wrong word must not write over the files the game reads
        sys.exit('not known or not whole: %s\n%s' % (' '.join(strange) or sys.argv[-1], __doc__))
    if '--what-is-new' in sys.argv:
        what_is_new(sys.argv[sys.argv.index('--what-is-new') + 1])
    else:
        main()
