"""export_magic_points.py -- where on a staff its magic comes out. Writes data/battle/magic_points.json:
thing -> [part of the body the thing hangs on, x, y, z of the node "MagicPoint" in the thing's own figure, as the game counts (y down)]
The scripts of attacks put what they send at that node of the weapon (Cmd30_Place with the actor "what hangs on him").
Needs RADIATA_DISC and RADIATA_ISO and data/battle/held.json of export_fight_show.py."""
import json, os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import export_missiles as M
DATA = os.path.join(HERE, '..', 'data')
NODE = 'MagicPoint'


# v turned by the quaternion q (x y z w)
def turned(q, v):
    x, y, z, w = q
    u = np.array([x, y, z])
    return v + 2 * np.cross(u, np.cross(u, v) + w * v)


# every thing that is held and has such a node
def main():
    iso, places = os.environ['RADIATA_ISO'], M.disc.sectors(os.environ['RADIATA_DISC'])
    held, out, seen = json.load(open(DATA + '/battle/held.json')), {}, {}
    for thing, (figure, _, part) in sorted(held.items(), key=lambda x: int(x[0])):
        if not figure:
            continue
        if figure not in seen:
            seen[figure] = None
            try:
                g = M.disc.outfits(iso, places[M.P.number(figure)[2]])[0]
                o = next(o for o, t, _ in M.F.R.chunks(g) if t == 'FSS')
                nodes = M.F.R.nodes(g, o)
            except (StopIteration, IndexError, KeyError):
                continue
            k = next((k for k, n in enumerate(nodes) if n['name'] == NODE), -1)
            if k >= 0:
                at = np.zeros(3)
                while True:                                                    # up to the root; the root itself lies on the hand
                    n = nodes[k]
                    at = np.array(n['pos']) + turned(n['rot'], at * np.array(n['scale'] if any(n['scale']) else (1, 1, 1)))
                    if n['parent'] == k or n['parent'] < 0 or k == 0:
                        break
                    k = n['parent']
                seen[figure] = [round(float(x), 3) for x in at]
        if seen[figure]:
            out[thing] = [part] + seen[figure]
    with open(DATA + '/battle/magic_points.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    print('%d things with a %s, of %d figures looked at' % (len(out), NODE, len(seen)))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
