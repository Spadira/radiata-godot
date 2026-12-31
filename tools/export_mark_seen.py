"""export_mark_seen.py [--out FOLDER]
Which meshes of the figures of attacks are seen though no movement says how solid they are. A node begins with opacity 1 (Object_Construct 001ceff0); the model file gives another one where
mark 8 of the node is set, and below 0.5 the mesh is then hidden. A movement only changes what it names.
Where the entry of a node says so (bit 9 of +14, and mark 8: without it no opacity counts for it, MeshBase_Update 00219100) the opacity of what it hangs on counts too; those are named behind it when a movement or the file may hide them.
  data/battle/mark_seen.json    file -> movement -> [[name of a mesh it does not name and the file does not hide, names it hangs on ..], ..]
Needs RADIATA_DISC and RADIATA_ISO and the figures in data/battle; runs behind all exports that write marks (export_missiles, _miracles, _volty_films, _signs, _shown)."""
import argparse, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import disc
import roomfile as R

MESHES = 1, 8                                                                  # kinds of nodes with a mesh
TAKES, MARKS, OPACITY = 0x14, 0x1c, 0x20                                                    # places in the entry of a node
COUNTS, HALF = 8, 0.5                                                          # the mark with which the opacity counts, and what is seen from there on
FROM_ABOVE = 1 << 9                                                            # of +14: the opacity of what it hangs on counts for it
FILES = ('marks', None), ('missile_marks', None), ('miracles', 'marks'), ('films', 'marks'), ('signs', 'marks'), ('shown', 'marks')      # in the order of mark.gd


def figures(folder):
    """file -> what mark.gd reads of it; the first that has it counts"""
    out = {}
    for name, key in FILES:
        path = '%s/battle/%s.json' % (folder, name)
        if os.path.exists(path):
            d = json.load(open(path, encoding='utf8'))
            for k, v in (d[key] if key else d).items():
                out.setdefault(k, v)
    return out


def meshes(b):
    """name of each mesh the file itself does not hide -> names of those it takes opacity from, the nearest first"""
    tree = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    if tree is None:
        return {}
    ns = R.nodes(b, tree)

    def above(n):
        out = []
        if not R.S('<I', b, tree + n['at'] + MARKS)[0] & COUNTS:
            return out
        while R.S('<I', b, tree + n['at'] + TAKES)[0] & FROM_ABOVE and (n['parent'] or 0) > 0:
            n = ns[n['parent']]
            out.append(R.name(n['name']))
        return out
    return {R.name(n['name']): above(n) for n in ns if n['kind'] in MESHES
            and not (R.S('<I', b, tree + n['at'] + MARKS)[0] & COUNTS and R.S('<f', b, tree + n['at'] + OPACITY)[0] < HALF)}


# all figures, into mark_seen.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/../data')
    out = a.parse_args().out
    places, iso, found = disc.sectors(os.environ['RADIATA_DISC']), os.environ['RADIATA_ISO'], {}
    for key, v in figures(HERE + '/../data').items():
        file, _, suit = key.partition('_')
        always = (v.get('always') or {}).get('parts', {})
        try:
            names = meshes(disc.outfits(iso, places[int(file)])[int(suit or 0)])
        except (KeyError, IndexError, ValueError):
            continue
        for movement, x in v['moves'].items():
            left = [[n] + [k for k in up if 'solid' in x['parts'].get(k, {})] for n, up in names.items() if n not in x['parts'] and n not in always]
            if left:
                found.setdefault(key, {})[movement] = left
    os.makedirs(out + '/battle', exist_ok=True)
    with open(out + '/battle/mark_seen.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(found, f, separators=(',', ':'))
    print('%d meshes of %d figures are seen though a movement does not name them' % (sum(len(n) for x in found.values() for n in x.values()), len(found)))


if __name__ == '__main__':
    main()
