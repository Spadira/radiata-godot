"""orders_count.py [--all]
Every order in the scripts beside the movements of fights, and in those of the figures they send off or show: whom it is about, its bits, the bits of its first word, how often it occurs, and
what the port does with it: `acts`, `not here` with the reason, or `silent` = nobody reads it and nothing says why. Prints the silent ones; --all: every group.
RULES below were written by reading the exporters and the port beside the functions of the original. A group is only taken by a rule if it has no bit the rule does not name, so that a bit
nobody has read turns up as silent. Orders whose words are no bits (conditions, variables, noises, strikes ..) are named by what they ask for, each by itself; no rule takes all that may come. Needs data/battle; with RADIATA_ISO and RADIATA_DISC the figures' own scripts are counted as well. Exit 1 if there is a silent one that KNOWN does not name.
Numbers alone (which command, which condition) are counted by coverage.py; the orders of battle scripts, of people and of rooms are there too."""
import collections, glob, json, os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_missiles as X

DATA = os.path.join(HERE, '..', 'data')
BLADE = 4002                       # the way of a blade
# orders whose words are no bits of one meaning: detail() says what they ask for instead
ALONE = {0x00, 0x02, 0x03, 0x04, 0x05, 0x0f, 0x10, 0x14, 0x34, 0x4a, 0x57, 0x58, 0x75, 0x76, 0xa0, 0xd2, 0xd5}
NAMED = {9953: 'himself', 9954: 'target', 9955: 'friend', 9950: 'weapon'}
ANY = 0xffffffff
FIGURE, OTHER = '^(blade|missile|shown)', '^(?!blade|missile|shown|self)'
# (order, whom it is about, bits of the order that are read, bits of its first word that are read or, for an order of ALONE, the pattern of what detail() says, what the port does, where or why)
RULES = [
    (0x00, '', 0, '', 'acts', 'end of a script'), (0x0f, '', 0, '', 'acts', 'pauses: `late`, `waits`'),
    # conditions of a jump
    (0x02, '', 0, 'always', 'acts', 'missile_rows.py, missile_ends.py'), (0x02, '', 0, 'flag 1f41', 'acts', 'figures are shown: always so'),
    (0x02, '', 0, 'variable (1|3e[89a-f]|3f0|3f1) .*', 'acts', 'missile_rows.py, export_own_effects.py; 1 and 3f1 name what was made'), (0x02, '', 0, 'variable 44c =', 'acts', 'the way is over: missile_ends.py'),
    (0x02, '^self', 0, 'near a place', 'acts', '`unless`'), (0x02, '', 0, 'value 0 =', 'acts', 'the target has no HP any more: missile_ends.py `gone`'),
    (0x02, '', 0, 'value 8 >=', 'acts', 'how far it has gone: missile_ends.py `walked`'), (0x02, '', 0, 'value c =', 'acts', 'an ailment of the target: missile_ends.py `gone`, kept.gd'),
    (0x02, '', 0, 'value 36 =', 'acts', 'level of a spell: `levels`'), (0x02, '', 0, 'value 3b =', 'acts', 'which movement comes next: export_own_effects.py, export_shown.py, missile_leaves.py'),
    (0x02, '', 0, 'value 3e =', 'acts', 'a guard calls one of his variant: joins.gd OF_HIS_KIND'), (0x02, '', 0, 'group 7', 'acts', 'is he in the fight: always so'),
    (0x02, '', 0, 'is there', 'acts', 'does a figure exist, a weapon, somebody: missile_rows.py'), (0x02, '', 0, 'a wall ahead', 'acts', 'lasting.gd wall_ahead'),
    (0x02, '', 0, 'height', 'acts', '`floor`'), (0x02, '', 0, 'hits', 'acts', '`hit`; rushes: lasting.gd'),
    (0x03, '', 0x40, 'time', 'acts', '`wait`, `turns`'), (0x03, '', 0x40, 'actor (1|2|3|22)', 'acts', 'its movement or way is over: missile_ends.py `after`, `way`'), (0x03, '', 0, 'actor 81', 'acts', '4099 script 6, a volty blast: movement and particles'),
    (0x04, '', 0x12, 'handed 4 script [1-8]', 'acts', 'which script of its own a figure begins'), (0x04, '', 0x12, 'handed 0 script 3', 'acts', 'he leaves: own_effects.json `leaves`; swords of Nyx: kept.gd'),
    (0x04, '', 0x02, 'handed 1 script [89]', 'acts', 'a thing is used or thrown: thing_show.gd'), (0x04, '', 0x12, 'handed 5 script 8', 'acts', 'somebody else gets up in his place: own_effects.json `joins`'),
    (0x05, '', 0x82, 'variable (3ea|3f1) .*', 'acts', 'kept.gd, missile_rows.py'), (0x05, '', 0x8e, 'is there', 'acts', 'a figure that is not there takes no more orders'),
    # target = value; op 0 to 7
    (0x14, '', 0, '= 1:=1', 'acts', 'own variables'), (0x14, '', 0, '[=+-] 1:=f', 'acts', 'own variables: counted'), (0x14, '', 0, '% 1:=1', 'acts', 'one of them by chance: `each`'),
    (0x14, '', 0, r'= 1:=2\.(1a|32|37)', 'acts', 'himself, his target, the sender: missile_rows.py'), (0x14, '', 0, r'= 1:=2\.(2d|2e|2f|30)', 'acts', 'what a script keeps for him: rings at a staff, swords of Nyx'),
    (0x14, '', 0, r'= 2\.(2d|2e|2f|30):=[1f]', 'acts', 'the same, kept'), (0x14, '', 0, r'= 1:=2\.3[3456]', 'acts', 'the next movement, the spell and its level: export_spells.py, missile_rows.py'),
    (0x14, '', 0, r'= 2\.08:=f', 'acts', 'the way is counted anew: `walked`'), (0x14, '', 0, r'= 2\.00:=2\.01', 'acts', 'who gets up in his place has all HP: joins.gd'),
    # figures
    (0x20, '^(blade|missile|shown)$', 0x40, 0x13, 'acts', 'the figure is made: fight_show.gd, missiles.gd, shown.gd, kept.gd'), (0x20, '^person', 0x40, 0x7, 'acts', 'somebody joins: joins.gd'),
    (0x20, '^self', 0, 0x11, 'acts', 'the light of a healing gets its movements: figures have theirs'), (0x20, '^self', 0, 0x2, 'not here', 'a file is ordered ahead'),
    (0x21, '^(blade|missile|shown) later', 0x80, 1, 'acts', '`gone`'), (0x21, '^self', 0, 1, 'acts', '`gone`'), (0x21, '^person', 0, 1, 'acts', 'one too many is not kept: joins.gd'),
    (0x22, '', 0x40, 0, 'acts', 'every figure is seen as soon as it is made'),
    # movements
    (0x23, '^missile', 0x50, 0xe000f, 'acts', 'missile_begins.json, missile_leaves.json, laid-over movements, `speed`'), (0x23, '^missile$', 0x08, 0x7, 'acts', '`until`'), (0x23, '^(blade|shown)', 0x70, 0xf, 'acts', 'movement, speed, how often'),
    (0x23, '^(?!missile)', 0x70, 0xf, 'acts', 'kept.gd, beside.gd, missile_flight.gd'),
    (0x24, '^self', 0, 0x4, 'acts', 'the time is set: spells.json, own_effects.json `begins`, `skips`, `rushes`, beside_fights.json (8, 11); who holds somebody begins anew: grab.gd'), (0x24, '^shown', 0, 0x1, 'acts', 'speed: the last number in `then`'),
    (0x25, '^self', 0, 0, 'acts', 'missile_flight.gd'), (0x29, '^self', 0x04, 0, 'acts', 'the flight stops'),
    # ways: 3 a throw, 4 with somebody, 5 a push
    (0x2a, FIGURE, 0x40, 0x121f00ff, 'acts', 'it goes with somebody'), (0x2a, '^missile', 0x30, 0, 'not here', 'a throw a pause after its own script has thrown it: Mover_StartArc does nothing while another movement runs'),
    (0x2a, '^self', 0x30, 0, 'acts', '`throw`'), (0x2a, '^self', 0x50, 0xf, 'acts', '`push`: change, least, most, how far'), (0x2a, '^self', 0x40, 0x2150001, 'acts', '`follows`, `hangs`'),
    (0x2a, '^self', 0x40, 0x2950004, 'acts', '4049: `hangs` with a share of the way'), (0x2a, '^himself', 0x40, 0xc400ff, 'acts', 'swords of Nyx: kept.gd'), (0x2a, '^26e[5a]', 0x40, 0x2010001, 'acts', 'beside.gd'), (0x2a, '^himself', 0x40, 0x48400ff, 'acts', 'swords of Nyx: kept.gd'),
    (0x2b, '', 0x40, 0, 'not here', 'memory for a set of movements'),
    # turns
    (0x2d, FIGURE, 0x06, 0xffff31df, 'acts', 'how it is turned (follows_turn, missiles.gd _turn_of)'), (0x2d, '^missile', 0, 0x11008, 'acts', '4105: the figure it leaves is turned as it is'),
    (0x2d, '^self', 0x06, 0xffff11d1, 'acts', '`homes`, `looks`'), (0x2d, '^self', 0, 0x1, 'acts', '`homes` ends'), (0x2d, '^self', 0x02, 0x1e10d1, 'acts', '`homes` for so many pictures'), (0x2d, '^self', 0x06, 0x1e10d1, 'acts', '`homes` for so many pictures'),
    (0x2d, '^self', 0x02, 0x121c9, 'acts', '`like`'), (0x2d, '^self', 0, 0x1309f, 'acts', '`level`, and turning that ends'), (0x2d, '^self', 0, 0x1204f, 'acts', '4042: it looks down'), (0x2d, '^self', 0, 0x1008b, 'acts', 'back to his place: own_effects.json `back`'),
    (0x2d, '^himself', 0x04, 0xffff11d9, 'acts', 'swords of Nyx: kept.gd'), (0x2d, '^26e[5a]', 0, 0x101df, 'acts', 'beside.gd'), (0x2d, '^person', 0x04, 0x101d9, 'acts', 'who joins looks as his caller: joins.gd'),
    # what a body lets happen: 1 bumps, 2 the floor, 10000 it can be struck, c00000 it strikes
    (0x2f, '^(self|missile|blade)', 0, 0xc00000, 'acts', 'its shapes strike: `solid`, `windows`'), (0x2f, '^self', 0, 0x1, 'acts', 'others go through him: own_effects.json `bumps`'), (0x2f, '^self', 0, 0x2, 'acts', 'the floor lets go of him: blows.gd FLOOR'),
    (0x2f, '^self', 0, 0x10003, 'acts', 'the shapes that can be struck: blows.gd BODY'), (0x2f, '^person', 0, 0x3, 'acts', 'who joins above the floor: joins.gd'),
    # places: 10 so far off, 20 at somebody, 60 a place of the room, 2 at a part, 80 its own place; first word 10000 on the floor, others a glide
    (0x30, FIGURE, 0x32, 0x10000, 'acts', '`put`, `node`, `off`, `floor`'), (0x30, FIGURE, 0x60, 0x10000, 'acts', '`place`'), (0x30, '^self', 0x3a, 0x10000, 'acts', '`from`, `floor`'),
    (0x30, '^self', 0x60, 0x10000, 'acts', 'own_effects.json `goes`'), (0x30, '^self', 0x70, 0x20003, 'acts', 'own_glides.json'), (0x30, '^person', 0x0a, 0, 'acts', 'own_effects.json `joins`'), (0x30, '^person', 0x60, 0x10000, 'acts', 'the same, at a place of the room'), (0x30, '^26e[5a]', 0x80, 0x10000, 'acts', 'beside.gd'),
    # colours: bit 1 colour, 6 and 17 how solid, 11 size, 0, 5, 10, 16 from which value on; 3 and 8 which of the three; 7 and 31 also copies, 29 all that hangs on it, 30 all below
    (0x32, '^(blade|missile|shown|26ea)', 0x02, 0xa0000800, 'acts', 'its size: missile_sizes.json, `size`'), (0x32, FIGURE, 0, 0x40000b5a, 'acts', 'its colour: looks.json'), (0x32, FIGURE, 0x02, 0x400, 'acts', 'the ring at a staff shrinks: `grows`'),
    (0x32, FIGURE, 0, 0x800, 'acts', 'the ring at a staff grows: `grows`'), (0x32, '^shown', 0x12, 0x20000c00, 'acts', 'the ball of a spell grows for as long as the spell takes: `grows`'), (0x32, '^(shown|missile|blade|person) later|^26ea', 0, 0xa0000140, 'acts', 'it fades with the movement: `until`, missile_leaves.json, fight_show.gd'), (0x32, '^blade', 0x0a, 0xa0020000, 'acts', 'trail of a blade: fight_show.gd'),
    (0x32, '^self', 0, 0xe000014a, 'acts', 'he fades and grows dark: own_effects.json `fades`; figures: missile_ends.py `fades`'), (0x32, '^self', 0x02, 0xe0030000, 'acts', 'parts of him: beside_fights.json `hides`, parts.json; figures: looks.json'), (0x32, '^26e5', 0, 0x60000800, 'acts', 'size of what he drinks from: beside.gd'),
    # expression, lids, mouth
    (0x34, '^self', 0, '(expression|lids|mouth|, )*', 'acts', 'face.gd'),
    (0x35, FIGURE, 0x10, 0x1a, 'acts', 'when it goes: `over`'), (0x35, '^(26|him|self|person)', 0x10, 0x1a, 'acts', 'the same'), (0x35, '^missile$', 0, 1, 'acts', '4136 of 1538: its movement lasts as long'),
    (0x37, '^self', 0x2a, 0x1010000, 'acts', 'trails.json'), (0x37, '^self', 0, 0x201ffff, 'acts', 'trails.json: it ends'), (0x37, '^self', 0, 0x3ff0000, 'acts', 'feet_off.json'),
    (0x3b, '^26e5', 0, 0, 'acts', 'how long his hair stands still: beside.gd'),
    # the picture shakes
    (0x4a, '', 0, '.*', 'acts', 'figure_noises.gd'), (0x57, '', 0x02, '102|a|152', 'acts', 'figure_noises.gd, shot.gd'), (0x58, '', 0x02, '', 'acts', 'the same'),
    # noises: 40 at somebody, 2 at a part; set 0 for all, f his own, 1e a voice; by whom it can be ended: 0 nobody, 1 script, 3 actor
    (0x75, '', 0, 'set 0 by [013]', 'acts', 'noise_orders.gd'), (0x75, '', 0x42, 'set (0|f|1e) by [013]', 'acts', 'noise_orders.gd'), (0x76, '', 0x10, 'whose 2', 'acts', 'noises of the script end'), (0x76, '', 0x30, 'whose [02]', 'acts', 'noises of an actor end, by a number or all'),
    # strikes and what belongs to them
    (0xa0, '^self', 0x80, 'throw', 'acts', 'throw.gd: how he falls'), (0xa0, '^self', 0x80, 'next', 'acts', 'blows.gd: the next blow of a combo'), (0xa0, '^self', 0x80, 'blow 0', 'acts', 'blows.gd'), (0xa0, '^self', 0x80, 'let through', 'acts', 'blows.gd THROUGH'),
    (0xa0, '^self', 0x80, 'count', 'acts', 'spells.json: a big spell goes on'),
    (0xd0, '^(missile|target|self)', 0x0c, ANY, 'acts', 'whose it is, whom it is for, its attack: fighter() of export_missiles.py'), (0xd0, '^person', 0x10, ANY, 'acts', 'who joins fights: joins.gd'), (0xd1, FIGURE, 0x08, 0, 'acts', 'as large as somebody is: `fits`'), (0xd1, '^self', 0x08, 0, 'acts', '4043 and 4099: light_size.gd'),
    # lists of fighters and places: 0 made, 1 and 3 handed out, 2 a free place
    (0xd2, '', 0x0e, '(list|its|place|entry) .*', 'acts', '`each`, `goes`, `joins`'),
    (0xd5, '^self', 0x80, 'e05d|e04c|e061', 'acts', 'own_effects.json `moves`'),
]
# silent ones that are known and open: (order, bits, first word) -> what is missing
KNOWN = {}


def detail(op, bits, a):
    """what an order of ALONE asks for, as its function of the original takes its words apart (Cmd02_JumpIf, Script_Condition, Cmd03_Wait, Cmd04_Start, Cmd14_Set, Cmd34_Face, Cmd75_Sound, Cmd76_SoundStop, Cmda0_ActorOrder, Cmdd2_FighterList)"""
    if op in (0x02, 0x05):
        kind, c = (a[0] >> 24 & 0x7f, a[1:]) if op == 0x02 else (bits & 0x7f, a)
        how = ('=', '?', '>=', '>')[c[0] >> 29 & 3] if c and kind else ''
        return {0: 'always', 1: 'flag %x', 2: 'variable %x ' + how, 6: 'near a place', 7: 'value %x ' + how, 8: 'group %x', 14: 'is there', 17: 'a wall ahead', 18: 'height', 19: 'hits'}.get(kind, 'kind %x' % kind).replace(
            '%x', '%x' % (0 if not c else c[0] & 0xffff if kind in (1, 2) else c[0] >> 16 & 0xff if kind == 7 else c[0] >> 24))
    if op == 0x03:
        return {1: 'time', 6: 'actor %x' % (a[0] >> 16)}.get(a[0] & 0xff, 'kind %x' % (a[0] & 0xff))
    if op == 0x04:
        return 'handed %x script %x%s' % (a[0] >> 16 & 0xff, a[0] & 0xffff, ' if %x' % (a[0] >> 24) if a[0] >> 24 else '')
    if op == 0x10:
        return 'flag %x' % (a[0] & 0xffff)
    if op == 0x14:
        side = [('%x' % (a[0] >> n & 15)) + ('.%02x' % (a[k] >> 24) if a[0] >> n & 15 in (2, 4, 5) else '.%x' % (a[k] & 0xffff) if a[0] >> n & 15 == 3 else '') for n, k in ((4, 1), (8, 2))]
        return '%s %s:=%s' % ('=+-*/%&|'[a[0] & 7], *side)
    if op == 0x34:
        return ', '.join(what for what, n in (('expression', 0), ('lids', 8), ('mouth', 16)) if a[-2] >> n & 0xff != 0xff)
    if op == 0x4a:
        return '%x' % a[1] if a[0] else 'ends'
    if op == 0x57:
        return '%x' % a[0]
    if op == 0x75:
        return 'set %x by %x' % (a[0] >> 16 & 31, a[0] >> 21 & 7)
    if op == 0x76:
        return 'whose %x' % (a[0] >> 24)
    if op == 0xa0:
        what = {1: 'throw', 3: 'next', 0x0b: 'blow %x', 0x0c: 'let through', 0x0d: 'count'}.get(bits & 63, 'order %x' % (bits & 63))
        return what.replace('%x', '%x' % (a[0] >> 24 if a else 0))
    if op == 0xd2:
        return '%s %s' % ({0: 'list', 1: 'its', 2: 'place', 3: 'entry'}.get(bits >> 2, 'order %x' % (bits >> 2)), 'in a variable' if bits & 2 else '%x' % (a[-1] & 0xffff))
    return '%x' % a[0] if op == 0xd5 else ''


def groups(where, words, kind, into):
    """the orders of one script, into[(kind, order, whom, bits, first word)] -> places"""
    rows, own, last, sent, at_ = list(X.placed(words)), {}, None, set(), None
    for at, _, op, bits, a in rows:                                            # which of its figures become missiles
        if op == 0x20 and bits & 1 and a:
            at_ = at
        if op == 0xd0 and at_ is not None and bits & 1 and X.fighter(bits, a[1:]).get('missile'):
            sent.add(at_)
    for at, t, op, bits, a in rows:
        who, b = 'self', a
        if op == 0x20 and bits & 1 and a:
            f = a[0] & 0xffff
            who, b = 'blade' if f == BLADE else 'missile' if at in sent else 'shown' if 4000 < f < 5000 else 'person', a[1:]
            last = who, t
        elif op == 0x14 and len(a) == 3 and a[0] & 0xfff == 0x110:
            own[a[1]] = last if a[2] == 0x11 else own.get(a[2])
        elif op not in ALONE and bits & 1 and a:
            v, b = a[0] & 0xffff, a[1:]
            it = last if v == X.LAST else own.get(v - X.FIRST + X.V0)
            who = it[0] + (' later' if it[1] != t else '') if it else NAMED.get(v, '%x' % v)
        word = detail(op, bits, a) if op in ALONE else b[0] if b and not (op == 0x2a and bits >> 4 == 3 or op == 0x3b or op == 0xd1) else 0      # three that begin with a number or a name
        some = bits & (0x80 if op == 0xa0 else 0x80 if op == 0x05 else 0xf2 if op == 0x04 else 0xfe)      # the rest of the bits is in the word of these
        into[(kind, op, who, some, word)].append('%s@%s' % (where, t))


def judged(op, who, bits, word):
    """what the port does with it: (state, where or why)"""
    for o, whom, some, flags, state, note in RULES:
        if o == op and re.search(whom, who) and not bits & ~some and (re.fullmatch(flags, word) if op in ALONE else not word & ~flags & ANY):
            return state, note
    return 'silent', KNOWN.get((op, bits, word), 'NEW')


def main():
    into = collections.defaultdict(list)
    for f in sorted(glob.glob(DATA + '/battle/moves/*_3_*.json')):
        for k, w in json.load(open(f, encoding='utf8')).items():
            groups('%s:%s' % (os.path.basename(f)[:-5], k), w, 'movement', into)
    if 'RADIATA_ISO' in os.environ and 'RADIATA_DISC' in os.environ:
        P = X.P
        wanted = set(json.load(open(DATA + '/battle/missiles.json', encoding='utf8'))['figures'])
        for s in json.load(open(DATA + '/battle/shown.json', encoding='utf8'))['sets'].values():
            wanted |= {str(r['figure']) for rows in s.values() for r in rows}
        image = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
        for who in sorted(map(int, wanted)):
            i, n, file = P.number(who)
            image.index = P.opened(P.piece(image.list, 2 + i))
            for k, w in P.scripts(P.piece(image.person(n, X.EVENTS, 1, file), 2)).items():
                groups('%d script %s' % (who, k), w, 'figure', into)
    many, new = collections.Counter(), 0
    for key, places in sorted(into.items(), key=lambda x: -len(x[1])):
        kind, op, who, bits, word = key
        state, note = judged(op, who, bits, word)
        many[state] += len(places)
        new += note == 'NEW'
        if state == 'silent' or '--all' in sys.argv:
            print('%-9s %-8s %02x %-15s bits %02x word %-22s %5d  %s   %s' % (state, kind, op, who, bits, word if isinstance(word, str) else '%x' % word, len(places), note, ', '.join(places[:3])))
    print('%d groups: %s; %d silent ones are new' % (len(into), ', '.join('%d %s' % (n, s) for s, n in many.most_common()), new))
    return new > 0


if __name__ == '__main__':
    if [a for a in sys.argv[1:] if a != '--all']:
        sys.exit(__doc__)
    sys.exit(main())
