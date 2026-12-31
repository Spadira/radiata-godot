"""export_spells.py -- the big spells of staffs and the miracles of priests. Writes data/battle/spells.json:
people    person -> big: element, whom, kind of the spell (attack 14); miracles: movement -> kind (6 attacks, 7 helps), whom, number of its script, what the hit gives
prepare   "F_3_N" (set of movements) -> from which time of movement 13 the time of preparing counts (order 0d) and where the movement goes round [at, back to]
The script a miracle starts when it is let go (number `script`, +c of the attack) is read by export_miracles.py, which comes after this one.
The scripts are read as patterns, as in export_missiles.py. Needs only data/battle of export_battle.py."""
import glob, json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_missiles as M
DATA = os.path.join(HERE, '..', 'data')
PREPARE, LET_GO = 13, 14


# from when preparing counts, and where the movement repeats
def prepare(w):
    count, loops = None, []
    for t, op, bits, a in M.rows(w):
        if not isinstance(t, int):
            continue
        if op == 0xa0 and bits & 63 == 0x0d and count is None:
            count = t
        elif op == 0x24 and not bits & 1 and a and a[0] & 4 and len(a) > 1:
            loops.append([t, M.real(a[1])])
    return dict(count=count if count is not None else 0, loops=loops)


# every set of movements and every list of attacks in data/battle
def main():
    people, ready = {}, {}
    for f in sorted(glob.glob(DATA + '/battle/moves/*_3_*.json')):
        w = json.load(open(f, encoding='utf8')).get(str(PREPARE))
        if w:
            ready[os.path.basename(f)[:-5]] = prepare(w)
    for f in sorted(glob.glob(DATA + '/battle/attacks/*.json'), key=lambda x: int(os.path.basename(x)[:-5])):
        who, one = int(os.path.basename(f)[:-5]), {}
        for s in json.load(open(f, encoding='utf8')):
            for k, a in s['attacks'].items():
                give = [[h['index'], h['damage'], h['power'], h['effects']] for h in a['hits']]
                if a['kind'] in (6, 7):
                    one.setdefault('miracles', {})[k] = dict(kind=a['kind'], whom=a['target'], element=a['element'], script=a['ma'], hits=give)
                elif k == str(LET_GO):
                    one['big'] = dict(kind=a['kind'], whom=a['target'], element=a['element'], script=a['ma'], hits=give)
        if not one:
            continue
        people[who] = one
    with open(os.path.join(DATA, 'battle', 'spells.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(dict(people=people, prepare=ready), f, ensure_ascii=False, separators=(',', ':'))
    print('%d with a big spell, %d with miracles (%d miracles), %d sets with movement 13' % (
        sum('big' in p for p in people.values()), sum('miracles' in p for p in people.values()), sum(len(p.get('miracles', {})) for p in people.values()), len(ready)))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
