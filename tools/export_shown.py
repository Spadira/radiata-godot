"""export_shown.py -- the figures an attack only shows: the glow in a hand while a spell is made, circles on the ground, clouds, falling stones. They hit nobody
(those that do are missiles, export_missiles.py) and are not the way of a blade (figure 4002, read by fight_show.gd out of the scripts themselves).
  data/battle/shown.json
    sets     "F_3_N" (file and set of movements of a fighter) -> movement -> [figure]:
             t time of the movement at which it is made, late pictures (pauses) later, figure, file, whom 0 the maker, 1 his target, 2 the friend it is for, 3 the thing in his hand, from 10 on: figure 0, 1, .. of this list; node of that one it is put at
             ('' = his place), off [x, y, z] from there, in the axes of that place,
             stays 1 = it goes with that place, left time from which it does so no more, turn [part, [x, y, z], 1, time] how it is turned: as that part of the maker is
             ('' = he himself, MagicPoint = the weapon in his hand), further by these angles; 1 = so in every round, until that time if there is one; angle the y of them, for older readers, movement, speed, again 1 = without end, size [x, y, z],
             over 1 = it goes when its movement is over and its particles are gone, until time of the movement at which it fades (null = when the movement is left), gone 1 = it does not fade then but is taken away, fades = rounds that takes, if not 12,
             grows [node, [three sizes]] of the ball of a spell: from 0 to the size of the spell's level while it is made
             then [[time, movement, again]] what it plays later
    takes    the same set -> movement -> {then, over, until, gone, left} for the figure the movement before has made and handed over
    marks    file -> how its parts are turned and coloured, as in marks.json
    odd      what fits no rule: [set, movement, time, figure, command], for the check
Movements that are not there yet go to data/moves/F_5_1.json, and figures of particles alone get a tree of nodes without meshes in data/persons/F.
Only new files are written, nothing that is there already. Commands: Cmd20_Actor, Cmd30, Cmd2a_Move way 4, Cmd2d_LookAt, Cmd23, Cmd32_ActorColour, Cmd35_LeaveWhen (docs/story-commands.md of
radiata-decomp). Needs RADIATA_DISC and RADIATA_ISO and data/battle/moves of export_battle.py; runs before export_marks_more.py."""
import collections, glob, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import disc
import export_missiles as M
import export_people as P
import export_person as body

DATA = os.path.join(HERE, '..', 'data')
BLADE = 4002                       # the way of a blade
FADES = 12                         # rounds in which such a figure fades (shown.gd)
FIRST = 0x26e1                     # 26e1 to 26ea (hex): the actor whose number is in the script's own variable 0 to 9
LINE = 0x1089                      # the line between two members of a link: no script makes it, link_lines.gd does
V0 = 0x3e8                         # and these variables themselves
WHOM = {9953: 0, 9954: 1, 9955: 2, 9950: 3}      # and those at whom it can be: himself, the target, the friend, the thing in his hand
FADES = 12                         # pictures in which one goes that is told to; all of them have this number
real = M.real


def place(bits, a, k):
    """what stands behind the bits of a command that names a part and a way from it: (node, off), k = first word"""
    node = ''
    if bits & 1:
        node, k = M.name(a[k:k + 4]), k + 4
    return node, ([round(real(x), 4) for x in a[k:k + 3]] if bits & 2 else [0.0] * 3)


def whom(v, own, out):
    """at whom: a figure of the same script (10 + its place in the list), else what a fighter's script begins with: himself, target, friend, weapon"""
    one = own.get(v - FIRST + V0)
    return 10 + out.index(one) if one in out else WHOM[v]


def shown(w, tones=None):
    """the figures a script of a movement shows, [time, command] pairs for a figure it has taken over from the movement before (the ball of a spell goes on
    in the movement that lets it go), and [time, figure, command] of what is not understood. tones: a list that gets [figure of the first, colour] (export_looks.py)"""
    out, odd, late, before = [], [], 0, None
    own, last = {}, None                                                              # its variables v0 to v9 -> the figure in them; the figure made last
    taken = dict(then=[], over=0, until=None, gone=0, left=None)                              # what is said about the figure of before
    for t, op, bits, a in M.rows(w):
        if t != before:
            late, before = 0, t
        if op == 0x0f:
            late += 1
        if op == 0x14 and len(a) == 3 and a[0] & 0xfff == 0x110:                       # a value is put into a variable: 11 = the figure made last
            own[a[1]] = last if a[2] == 0x11 else own.get(a[2], taken if a[2] == V0 else None)
        if op == 0x20:
            last = None
            if bits & 1 and a and 4000 < a[0] & 0xffff < 5000 and a[0] & 0xffff != BLADE and t is not None and t != 'end':
                last = dict(t=t, late=late, figure=a[0] & 0xffff, whom=0, node='', off=[0.0] * 3, stays=0, angle=0.0, movement=1, speed=1.0, again=0, size=[1.0] * 3, over=0, until=None, gone=0, left=None, grows=None, then=[])
                out.append(last)
            continue
        if not bits & 1 or not a or not FIRST <= a[0] < FIRST + 10:                     # not of one of its variables
            continue
        v = a[0] - FIRST + V0
        one = own.get(v, taken if v == V0 else None)
        if one is None:                                                               # a fighter, or a blade
            continue
        a, now = a[1:], one is not taken and t == one['t']
        name = 'taken' if one is taken else one['figure']
        if op == 0xd0 and M.fighter(bits, a).get('missile'):
            if one in out:
                out.remove(one)
        elif op in (0x30, 0x2a) and not now:                                          # it is put elsewhere later
            if op == 0x2a and a[0] == 0:                                              # it goes with nobody any more
                one['left'] = t
            elif not (op == 0x2a and one is taken):                                   # it stays where it is said to have been anyway
                odd.append([one, t, name, '%02x:%x later' % (op, bits), ['%x' % x for x in a[:9]]])
        elif op == 0x30:                                                              # bits 1-2: a part is named, 4: a way from it follows, 5-6: at whom
            k = 1
            if bits >> 5 == 1:
                one['whom'], k = whom(a[1] & 0xffff, own, out), 2
            elif bits >> 5 == 3:                                                      # a numbered place of the room, no way from it
                one['spot'] = a[1] & 0xffff
                continue
            elif bits >> 5:
                odd.append([one, t, name, '30:%x' % bits, ['%x' % x for x in a[:9]]])
                continue
            one['node'], one['off'] = place((bits >> 1 & 1) | bits >> 3 & 2, a, k)
        elif op == 0x2a and bits >> 4 == 4:                                           # bits of the word: 16-17 with whom, 18-19 a part of his, 20 a way from it
            how, k = a[0] >> 16, 1
            if how & 3:
                one['whom'], k = whom(a[1] & 0xffff, own, out), 2
            one['node'], one['off'] = place((how >> 2 & 1) | (how >> 3 & 2), a, k)
            one['stays'] = 1
        elif op == 0x2d:
            look = M.turn(bits, a) if len(a) > 1 else None
            if now and look and look['at'] == 9:
                one['angle'] = round(look['angles'][1], 4)
                one['turn'] = M.follows_turn(bits, a)
            elif a[0] >> 16 == 0:                                                     # it keeps the turn it has from now on
                if t != 'end' and 'turn' in one and one['turn'][2]:
                    one['turn'][3:] = [t]
                elif one is taken and t != 'end':
                    one['turns_until'] = t
            elif a[0] & 15 not in (9, 15):                               # 15: it looks nowhere any more
                odd.append([one, t, name, '2d', ['%x' % x for x in a[:9]]])
        elif op == 0x23:                                                              # bit 4: how fast, bit 5: how often it is made again, -1 = without end
            k, speed = 2, 1.0
            if bits & 16:
                speed, k = real(a[k]), k + 1
            again = int(bits & 32 > 0 and a[k] == 0xffffffff)
            if now:
                one['movement'], one['speed'], one['again'] = a[1] & 0xffffff, speed, again
            elif t != 'end':
                one['then'].append([t, a[1] & 0xffffff, again])
        elif op == 0x24 and a[0] & 0xff == 1:                                         # how fast its movement runs; 0 = it stands still in it
            if now:
                one['speed'] = real(a[1])
            elif one['then'] and one['then'][-1][0] == t:
                one['then'][-1].append(round(real(a[1]), 4))
            elif real(a[1]) != one['speed']:
                odd.append([one, t, name, '24:%x' % bits, ['%x' % x for x in a[:9]]])
        elif op == 0xd1:                                                              # as large as the maker is
            one['fits'] = 1
        elif op == 0x32:
            size, tone = M.size(bits, a), M.tone(bits, a)
            if tone and now and tones is not None:
                tones.append([one, tone])
            if size and now:
                one['size'] = size
            elif now and bits >> 1 & 3 == 1 and a[0] >> 10 & 3 == 3 and bits & 16:     # over the time in a variable, of a part, from nothing
                one['grows'] = one['grows'] or [M.name(a[2:6]), []]
                one['grows'][1].append(round(real(a[9]), 4))
            elif a[0] in (0xa0000140, 0x140) and t != 'end' and not now:
                one['until'] = t
                if a[1] != FADES:                                                     # it takes another time than all the others
                    one['fades'] = a[1]
            elif a[0] in (0xa0000140, 0x140) and t == 'end' and a[1] != FADES:
                odd.append([one, t, name, '32 end', ['%x' % x for x in a[:9]]])
        elif op == 0x21 and a[0] & 1:
            if t != 'end' and one['until'] is None:
                one['until'], one['gone'] = t, 1
        elif op == 0x35:
            if a[0] & 2:                                                              # its movement is over; 10 (hex) with it: and its particles are gone, which none has where that is missing
                one['over'] = 1
        elif op not in (0x22, 0x2f):
            odd.append([one, t, name, '%02x:%x' % (op, bits), ['%x' % x for x in a[:9]]])
    return out, taken if taken['then'] or taken['over'] or taken['until'] is not None else None, [x[1:] for x in odd if x[0] in out or x[0] is taken]      # of missiles others know


def bare(file, places, iso):
    """a figure of particles alone: its nodes for those who ask where they are"""
    if os.path.exists('%s/persons/%s/person.gltf' % (DATA, file)):
        return 0
    b = disc.outfits(iso, places[file])[0]
    return int(body.convert(str(file), b, DATA, bare=True)[1] is not None)


# all movements of attacks into battle/shown.json, and the figures they show
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    sets, takes, odd, many = {}, {}, [], collections.Counter()
    for f in sorted(glob.glob(DATA + '/battle/moves/*_3_*.json')):
        of = os.path.basename(f)[:-5]
        for k, w in json.load(open(f, encoding='utf8')).items():
            rows, taken, strange = shown(w)
            odd += [[of, k, *x] for x in strange]
            if rows:
                sets.setdefault(of, {})[k] = rows
                many.update(r['figure'] for r in rows)
            if taken:
                takes.setdefault(of, {})[k] = taken
    figures, marks, _ = M.figures_of(set(many) | {LINE}, iso, folder)
    for x in sets.values():
        for rows in x.values():
            for r in rows:
                r['file'] = figures[str(r['figure'])]['file']
    places = disc.sectors(folder)
    sent = json.load(open(DATA + '/battle/missiles.json', encoding='utf8'))['figures']
    lights = sum(bare(x, places, iso) for x in sorted({f['file'] for f in list(figures.values()) + list(sent.values())}))      # those of missiles, too
    with open(DATA + '/battle/shown.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(sets=sets, takes=takes, marks=marks, odd=odd), f, ensure_ascii=False, separators=(',', ':'))
    print('%d figures of %d kinds shown in %d sets; %d without a body are new; %d commands not understood: %s' % (
        sum(many.values()), len(many), len(sets), lights, len(odd), dict(collections.Counter(x[4] for x in odd))))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
