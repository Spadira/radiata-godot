"""export_missile_leaves.py [--out FOLDER]
What the script that has sent off a missile still says about it: how it goes when the movement is left, whether that came to its end or somebody has broken it off (the end part, label 7), and what it is
told to do at a later moment of the movement. Fire, beams and arrows that are still held go with the one who made them; what has been let go before is not named there any more and flies on.
  data/battle/missile_leaves.json
    left   "F_3_N" -> movement -> [[place in the list of missiles.json, from, until, what]]: left at a time from `from` on and before `until` (null = to the end) the figure does what:
           fades (rounds until it is gone; its shapes strike until then), gone (at once), play (this movement, and goes when that is over)
    later  the same -> [[place, time, what]]: play, free (it does not stay with anybody from then on)
Cmd21_ActorRemove, Cmd23_Motion, Cmd2a_Walk, Cmd32_ActorColour, Cmd35_LeaveWhen of the game.
Needs data/battle/moves of export_battle.py and the missiles.json of this version (PORT_MISSILES names another); runs behind export_missiles.py."""
import argparse, glob, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_missiles as M
import missile_rows as N

REMOVE, MOTION, FOLLOW, COLOUR, LEAVE_WHEN = 0x21, 0x23, 0x2a, 0x32, 0x35
OPACITY = 0x40


class Said(N.Walk):
    """the walk that notes what is said about its figures"""

    # as Walk; orders: [figure, time, in the end part?, what]
    def __init__(self, *a, **k):
        super().__init__(*a, **k)
        self.orders, self.new = [], set()

    def said(self, figure, op, bits, a):
        what = None
        if op == REMOVE and a and a[0] & 1:
            what = dict(gone=1)
        elif op == MOTION and len(a) > 1 and a[1] >> 24:
            what = dict(play=a[1] & 0xffffff)
        elif op == COLOUR and a[0] & OPACITY and len(a) > 2 and not a[2]:
            what = dict(fades=a[1])
        elif op == FOLLOW and bits >> 4 == 4 and not a[0] & 0xff:
            what = dict(free=1)
        if what:
            self.orders.append([figure, self.t, self.ending, what])


def places(w):
    """where in the script the figures of the list of missiles.json are made, in the order of that list"""
    out, one = [], None
    for at, t, op, bits, a in M.placed(w):
        if op == 0x20 and bits & 1 and a and 4000 < a[0] & 0xffff < 5000:
            one = [at, t, 0]
            out.append(one)
        elif one and t == one[1] and op == 0xd0 and bits & 1:
            one[2] = 1
    return [x[0] for x in out if x[2]]


def leaves(w, level):
    """rows of `left` and `later` for this level of a spell, with the figures' places in the script"""
    times = sorted({t for _, t, *_ in M.placed(w) if isinstance(t, (int, float))} | {0})
    left, later = {}, []
    for k, t in enumerate(times):
        walk = Said(w, level, left=t).go()
        made = {}
        for figure, _, ending, what in walk.orders:
            if ending:
                made.setdefault(figure, {}).update(what)
        for figure, what in made.items():
            rows = left.setdefault(figure, [])
            if rows and rows[-1][1] == t and rows[-1][2] == what:
                rows[-1][1] = times[k + 1] if k + 1 < len(times) else None
            else:
                rows.append([t, times[k + 1] if k + 1 < len(times) else None, what])
        if k == len(times) - 1:
            for figure, at, ending, what in walk.orders:
                began = next((t for i, t, *_ in M.placed(w) if i == figure), None)
                if not ending and at != began:
                    if later and later[-1][:2] == [figure, at]:
                        later[-1][2].update(what)
                    else:
                        later.append([figure, at, what])
    return [[f] + r for f, rows in left.items() for r in rows], later


# all movements that send something off, into missile_leaves.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/../data')
    out = a.parse_args().out
    sent = json.load(open(os.environ.get('PORT_MISSILES') or HERE + '/../data/battle/missiles.json', encoding='utf8'))['sent']
    found = dict(left={}, later={})
    for name, movements in sent.items():
        moves = json.load(open(HERE + '/../data/battle/moves/%s.json' % name, encoding='utf8'))
        for k, list_ in movements.items():
            at = places(moves[k])
            if len(at) != len(list_):
                sys.exit('%s %s: missiles.json is of another version' % (name, k))
            rows = [[], []]
            for level in N.LEVELS:
                for n, more in enumerate(leaves(moves[k], level)):
                    for r in more:
                        if r[0] in at and [at.index(r[0])] + r[1:] not in rows[n]:
                            rows[n].append([at.index(r[0])] + r[1:])
            for n, key in enumerate(('left', 'later')):
                if rows[n]:
                    found[key].setdefault(name, {})[k] = sorted(rows[n], key=lambda r: r[:2])
    os.makedirs(out + '/battle', exist_ok=True)
    with open(out + '/battle/missile_leaves.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(found, f, separators=(',', ':'))
    print('; '.join('%s: %d movements of %d sets' % (k, sum(len(x) for x in v.values()), len(v)) for k, v in found.items()))


if __name__ == '__main__':
    main()
