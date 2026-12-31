"""export_kept_figures.py [--out FOLDER]
Figures a fighter keeps beside him from the beginning of a fight and sends off later: the four swords of Nyx (71). A script of his own that runs through the whole fight makes one whenever a place is
empty, hangs it at a part of his body and notes it in one of his own numbers (own0 to own4); the scripts beside his movements take it from there: they hang it elsewhere, let it go, or make a missile of it.
export_missiles.py knows only figures that a movement makes and sends itself.
  data/battle/kept_figures.json
    of       number of the person -> [{own: which number, figure, part it hangs at, begins: [[movement, time in it], [movement]] the last one again and again,
             pull: share of the way it catches up in each picture (30 a second), turns: radians a round (1/60 s)}]
    moves    "F_3_N" (file and set of movements) -> movement -> [{own, t: time, null = when the movement is left, ill: only with this ailment (10 defeated), and one or more of
             part, pull, change: how much the pull grows in a round (missing = at once), turns, sent: {script, blow} it becomes a missile, goes: number of its script that ends it, empty: the place is free again}]
    figures  as in missiles.json
  data/battle/mark_F.json   how the parts of such a figure are turned and coloured, as in marks.json
Cmd20_Actor, Cmd14_Set (values 2d to 31 hex of an actor), Cmd2a_Walk way 4 with Mover_UpdateFollow, Cmd2d_LookAt, Cmd23_Motion, Cmdd0_FighterAct of the game.
Needs RADIATA_DISC and RADIATA_ISO and data/battle/moves of export_battle.py; runs behind export_missiles.py."""
import argparse, glob, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import disc
import export_missiles as M
import export_own_effects as O
import export_people as P

OWN = 0x2d                                                                      # the first of five numbers an actor keeps for scripts, as a value of his
MADE = 17                                                                       # variable that holds the actor made last
BY_VARIABLE, VARIABLE = 9953, 1000                                              # the actor whose number is in variable 0; that variable itself
NOT_ILL = 0x87                                                                  # a jump when a value of an actor is not so
AILMENT, BEATEN = 0x0c, 10                                                      # the value of an actor that is his ailment; 10 = defeated
JUMP, START, SET, MAKE, MOTION, FOLLOW, LOOK, FIGHTER = 0x02, 0x04, 0x14, 0x20, 0x23, 0x2a, 0x2d, 0xd0
real, name = M.real, M.name


def follows(a):
    """command 2a, way 4: what its word says, {part, pull, change}"""
    w, a, out = a[0], list(a[1:]), {}
    if not w & 0xff:                                                            # follows nobody any more
        return dict(free=1)
    has = w >> 16
    if w & 0xff != 0xff and has & 3 == 1:
        a.pop(0)
    if has >> 2 & 3 == 1:
        out['part'], a = name(a[:4]), a[4:]
    if has >> 4 & 1:
        out['off'], a = [real(x) for x in a[:3]], a[3:]
    for bit in (5, 6):                                                          # how far it may hang to the side and up or down
        if has >> bit & 1:
            a.pop(0)
    for bit, key in ((7, 'pull'), (10, 'change')):
        if has >> bit & 1:
            out[key] = real(a.pop(0))
    if not any(out.get('off', [])):
        out.pop('off', 0)
    return out


def orders(w):
    """every command of a script that is about a figure its fighter keeps: (own number, time, ailment it needs, what)"""
    slot, ill, until, t0 = {}, 0, -1, None
    for at, t, op, bits, a in M.placed(w):
        if at >= until:
            ill = 0
        t = 0 if t is None else None if t == 'end' else t
        if op == JUMP and len(a) == 3 and a[0] >> 24 == NOT_ILL and a[1] >> 16 & 255 == AILMENT and a[2] == BEATEN:
            ill, until = BEATEN, at + 4 + (a[0] & 0xffffff)
        elif op == SET and a[0] & 7 == 0 and a[0] >> 4 & 15 == 1 and a[0] >> 8 & 15 == 2 and not a[2] & 0xffffff and OWN <= a[2] >> 24 < OWN + 5:
            slot[a[1] & 0xffff] = (a[2] >> 24) - OWN
        elif op == SET and a[0] & 7 == 0 and a[0] >> 4 & 15 == 2 and not a[1] & 0xffffff and OWN <= a[1] >> 24 < OWN + 5:
            own = (a[1] >> 24) - OWN
            yield own, t, ill, dict(noted=1) if a[0] >> 8 & 15 == 1 and a[2] & 0xffff == MADE else dict(empty=1)
        elif op == START and bits & 16 and a[-1] & 0xffff in range(BY_VARIABLE, BY_VARIABLE + 10):
            own = slot.get(a[-1] - BY_VARIABLE + VARIABLE)
            if own is not None:
                yield own, t, ill, dict(goes=a[0] & 0xffff)
        elif op in (MOTION, FOLLOW, LOOK, FIGHTER) and bits & 1 and a[0] & 0xffff in range(BY_VARIABLE, BY_VARIABLE + 10):
            own, a = slot.get(a[0] - BY_VARIABLE + VARIABLE), a[1:]
            if own is None:
                continue
            if op == FIGHTER:
                x = M.fighter(bits, a)
                yield own, t, ill, dict(sent=dict(blow=x['blow'], add=x['add'])) if x['missile'] else dict(odd='d0')
            elif op == FOLLOW and bits >> 4 == 4:
                yield own, t, ill, follows(a)
            elif op == LOOK:
                x = M.turn(bits, a)
                yield own, t, ill, dict(at_once=1) if not x['how'] else dict(turns=x['speed'])
            elif op == MOTION:
                yield own, t, ill, dict(plays=[a[1] & 0xffffff] + ([real(a[2 + (bits >> 1 & 1)])] if bits & 4 else []))


def kept(w):
    """what a script that runs beside the fight keeps: rows of `of`"""
    made, out = None, {}
    for at, t, op, bits, a in M.placed(w):
        if op == MAKE and bits & 1 and 4000 < a[0] & 0xffff < 5000:
            made = a[0] & 0xffff
        elif op == SET and a[0] & 0xf7 == 0x20 and a[0] >> 8 & 15 == 1 and a[2] & 0xffff == MADE and made and OWN <= a[1] >> 24 < OWN + 5:
            out[(a[1] >> 24) - OWN] = dict(own=(a[1] >> 24) - OWN, figure=made, begins=[])
    for own, t, ill, what in orders(w):
        if own in out:
            if 'plays' in what:
                out[own]['begins'].append(what['plays'])
            else:
                out[own].update({k: v for k, v in what.items() if k in ('part', 'off', 'pull', 'turns')})
    return [out[k] for k in sorted(out)]


def in_moves(w):
    """rows of `moves`: what is said at one time about one figure is one row"""
    out = []
    for own, t, ill, what in orders(w):
        last = next((r for r in out if r['own'] == own and r['t'] == t and r.get('ill', 0) == ill), None)
        if last is None:
            last = dict(own=own, t=t, **({'ill': ill} if ill else {}))
            out.append(last)
        if 'goes' in what and 'sent' in last:
            last['sent']['script'] = what['goes']
        else:
            last.update(what)
    return out


# all people and creatures and all their movements, into kept_figures.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/../data')
    out = a.parse_args().out
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, found, wanted = P.Image(iso, folder), dict(of={}, moves={}, figures={}), set()
    for who in O.FOR_WHOM:
        try:
            i, n, file = P.number(who)
        except TypeError:                                                       # no such person
            continue
        image.index = P.opened(P.piece(image.list, 2 + i))
        for number, w in P.scripts(P.piece(image.person(n, P.EVENTS, O.FIGHTS, file), 2)).items():
            rows = kept(w)
            if rows:
                found['of'].setdefault(str(who), []).extend(rows)
                wanted.update(r['figure'] for r in rows)
    for f in sorted(glob.glob(HERE + '/../data/battle/moves/*_[34]_*.json')):
        for k, w in json.load(open(f, encoding='utf8')).items():
            rows = in_moves(w)
            if rows:
                found['moves'].setdefault(os.path.basename(f)[:-5], {})[k] = rows
    has = {'%d_3_' % P.number(int(who))[2] for who in found['of']}               # own numbers mean something else to everybody else: the ball of a spell, for one
    found['moves'] = {k: v for k, v in found['moves'].items() if any(k.startswith(x) for x in has)}
    found['figures'], marks, odd = M.figures_of(wanted, iso, folder)
    os.makedirs(out + '/battle', exist_ok=True)
    for name_, what in [('kept_figures', found)] + [('mark_%s' % k, v) for k, v in marks.items()]:
        with open(out + '/battle/%s.json' % name_, 'w', encoding='utf8', newline='\n') as f:
            json.dump(what, f, ensure_ascii=False, separators=(',', ':'))
    print('%s keep %d figures; %d movements of %s say something about them; %d rows that fit no pattern' % (
        ', '.join(found['of']) or 'nobody', sum(len(x) for x in found['of'].values()), sum(len(x) for x in found['moves'].values()), ', '.join(found['moves']), odd))


if __name__ == '__main__':
    main()
