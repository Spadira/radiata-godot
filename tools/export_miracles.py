"""export_miracles.py -- what the miracles of priests do once they are let go. Writes data/battle/miracles.json:
people   person -> number of the script -> wait (pictures), list (1 his side with himself, 3 the target of his blows, 4 the one his script has in mind),
         figure put on each of the list as a missile of his, its movement or its own script, where above the feet, which blow, and the glow shown at himself
figures  figure -> as in missiles.json        marks  how their parts are coloured, as missile_marks.json
The game starts script N (+c of the attack) of kind 2 for the priest: Script_File looks kind 2 up in piece 2 of the one file loaded for the actor
(Actor_FileEntry), and in a fight that file is plan 20 of the person. export_people.py has these already (scripts/people/N.json, plan 20, kind 2).
All 26 are of one make, so they are read as a pattern, as in export_missiles.py; a command that is not of the pattern is counted in "odd".
Needs RADIATA_DISC and RADIATA_ISO, data/scripts/people of export_people.py and data/battle/spells.json of export_spells.py."""
import json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_missiles as M
DATA = os.path.join(HERE, '..', 'data')
FIGHT = '20'                                                                   # the plan of a person's file that is loaded for a fight
KNOWN = {0x00, 0x01, 0x02, 0x03, 0x05, 0x0f, 0x14, 0x22, 0x2d, 0x32, 0x35}     # jumps, waits, variables, model, turning, colour, leaving: nothing to keep


# what a priest's script orders; 'odd' counts what does not fit the pattern
def miracle(w):
    out = dict(wait=0.0, list=0, figure=0, glow=0, glow_movement=0, offset=[0.0, 0.0, 0.0], movement=1, script=0, solid=0, odd=0)
    listed = False
    for _, op, bits, a in M.rows(w):
        if op == 0x03 and a and a[0] == 1 and not out['wait']:
            out['wait'] = M.real(a[1])
        elif op == 0xd2 and bits >> 2 == 0:
            out['list'], listed = a[-1] & 0xffff, True
        elif op == 0xd2:
            pass
        elif op == 0x20 and bits & 1 and a and 4000 < a[0] & 0xffff < 5000:
            out['figure' if listed else 'glow'] = a[0] & 0xffff
        elif op == 0x30 and bits & 1:
            if listed and bits >> 4 & 1 and len(a) >= 6:
                out['offset'] = [M.real(x) for x in a[3:6]]
        elif op == 0x23 and bits & 1 and len(a) > 2:
            if listed:
                out['movement'] = a[2] & 0x3ffff
            elif a[2] >> 24 == 3:
                out['glow_movement'] = a[2] & 0x3ffff
        elif op == 0xd0 and bits & 1 and listed:
            out.update(M.fighter(bits, a[1:]))
        elif op == 0x2f and bits & 1 and len(a) > 2 and a[1] & M.SOLID:
            out['solid'] = int(bool(a[2] & M.SOLID))
        elif op == 0x04 and bits & 16:
            out['script'] = a[0] & 0xffff
        elif op not in KNOWN:
            out['odd'] += 1
    return out


# every miracle in spells.json, then the figures they use
def main():
    spells = json.load(open(DATA + '/battle/spells.json', encoding='utf8'))['people']
    people, wanted, odd = {}, set(), 0
    for who, p in sorted(spells.items(), key=lambda x: int(x[0])):
        if 'miracles' not in p:
            continue
        own = json.load(open('%s/scripts/people/%s.json' % (DATA, who))).get(FIGHT, {}).get('2', {})
        for move, m in sorted(p.get('miracles', {}).items()):
            w = own.get(str(m['script']))
            if not w:
                print('person %s: no script %d' % (who, m['script']))
                continue
            one = miracle(w)
            odd += one['odd']
            people.setdefault(who, {})[str(m['script'])] = one
            wanted.add(one['figure'])
            print('%s movement %s, script %d: after %d pictures on %s figure %d (%s) at height %d; attack of kind %d for %s, gives %s' % (
                who, move, m['script'], one['wait'], {1: 'all of his side', 3: 'his target', 4: 'the one in mind'}.get(one['list'], one['list']), one['figure'],
                'its script %d' % one['script'] if one['script'] else 'movement %d' % one['movement'], -one['offset'][1], m['kind'], m['whom'], m['hits']))
    figures, marks, more = M.figures_of(wanted | {4175}, os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    with open(os.path.join(DATA, 'battle', 'miracles.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(people=people, figures=figures, marks=marks), f, ensure_ascii=False, separators=(',', ':'))
    print('%d miracles of %d priests, %d figures, %d commands outside the pattern' % (sum(len(p) for p in people.values()), len(people), len(figures), odd + more))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
