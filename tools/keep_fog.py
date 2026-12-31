"""keep_fog.py NEW OLD OUT ROOM ... : rooms of the folder NEW with the fog marks of those in OLD, written to OUT.
NEW, OLD and OUT are folders with rooms/ in them, as export_room.py makes them. For rooms that need a new export while the older ones around them stay: whether fog counts for an unlit surface
is written differently by now (marks() of roomfile.py), and one room alone would look unlike its neighbours. What OLD does not have takes the mark that OLD gives to surfaces of its kind:
an unlit one has no fog there."""
import json, os, shutil, sys


def surfaces(g):
    """{(object, number of its surface): material} of a room.gltf"""
    return {(n['name'], k): p['material'] for n in g['nodes'] if 'mesh' in n for k, p in enumerate(g['meshes'][n['mesh']]['primitives'])}


def keep(new, old):
    """gives the surfaces of new the fog marks of old, with materials of their own where one would need two; returns how many changed"""
    before = {at: old['materials'][m]['name'] for at, m in surfaces(old).items()}
    made, count = {m['name']: i for i, m in enumerate(new['materials'])}, 0
    for n in new['nodes']:
        for k, p in enumerate(new['meshes'][n['mesh']]['primitives'] if 'mesh' in n else []):
            m = new['materials'][p['material']]
            name = before.get((n['name'], k)) or (m['name'].replace('_unlit', '_unlit_nofog') if '_unlit' in m['name'] and '_nofog' not in m['name'] else m['name'])
            if name.replace('_nofog', '') != m['name'].replace('_nofog', ''):
                raise SystemExit('%s, surface %d: %s is not %s, not the same room' % (n['name'], k, name, m['name']))
            if name != m['name']:
                if name not in made:
                    made[name] = len(new['materials'])
                    new['materials'].append(dict(m, name=name))
                p['material'] = made[name]
                count += 1
    return count


if __name__ == '__main__':
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    fresh, there, out = sys.argv[1:4]
    if os.path.realpath(out) in (os.path.realpath(fresh), os.path.realpath(there)):
        sys.exit('OUT has to be a folder of its own')
    for r in sys.argv[4:]:
        a, b, c = (f + '/rooms/' + r for f in (fresh, there, out))
        new, old = (json.load(open(f + '/room.gltf', encoding='utf8')) for f in (a, b))
        n = keep(new, old)
        os.makedirs(c, exist_ok=True)
        for f in os.listdir(a):
            if f != 'room.gltf':
                shutil.copyfile(a + '/' + f, c + '/' + f)
        with open(c + '/room.gltf', 'w', encoding='utf8', newline='\n') as f:
            json.dump(new, f)
        print('%s: %d surfaces keep their older fog mark' % (r, n))
