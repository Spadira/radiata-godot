"""export_more_moves.py --iso FILE [--disc FOLDER] [--out FOLDER]
The sets of movements that scripts of scenes, rooms and people order and that are not among the exported ones yet: OUT/moves/1083_5_94.json. export_people.py makes them all; this adds what is missing without touching the rest."""
import argparse, glob, json, os
from concurrent.futures import ProcessPoolExecutor
from export_people import HERE, cast, number, ordered
import told


# every script in a file of data/scripts, however deep it lies
def scripts_in(o):
    if isinstance(o, dict):
        for x in o.values():
            yield from scripts_in(x)
    elif isinstance(o, list) and len(o) > 3 and all(isinstance(x, int) for x in o):
        yield o


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a = a.parse_args()
    roles = {}
    for f in [x for y in ('scenes', 'rooms', 'people') for x in glob.glob('%s/scripts/%s/*.json' % (a.out, y))]:
        for s in scripts_in(json.load(open(f, encoding='utf8'))):
            for who, sets in ordered(s).items():
                roles.setdefault(who, set()).update(x for x in sets if not os.path.exists('%s/moves/%d_%d_%d.json' % (a.out, number(who)[2], *x)))
    with ProcessPoolExecutor(told.WORKERS) as pool:
        made = list(pool.map(cast, [(who, sorted(sets), a.iso, a.disc, a.out) for who, sets in roles.items() if sets]))
    print('%d of %d sets of movements added, for %d people' % (sum(x[0] for x in made), sum(x[1] for x in made), len(made)))
