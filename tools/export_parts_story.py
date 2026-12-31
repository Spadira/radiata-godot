"""export_parts_story.py --out FOLDER [--data FOLDER]
How solid, clear and coloured the parts of the effects are that scenes and rooms bring as somebody (persons 4001 to 4999, command 20): the flash of a blow, smoke, a ring of light. The lists for fights
(marks.json and its sisters) are read by mark.gd alone; in a scene such a figure is an ordinary one, and port/parts.gd plays it.
  FOLDER/battle/parts_story.json   sets    set of movements -> movement -> part -> what of it, the values as in battle/marks.json
                                   first   file -> meshes the figure's own file hides until a movement shows them (mark 8 of the node with an opacity below one half)
                                   under   file -> mesh -> what it hangs on, the nearest first, whose opacity counts for it too (bit 9 of +14, and mark 8 of the mesh:
                                           without it no opacity counts for it at all, MeshBase_Update 00219100)
  FOLDER/battle/parts_story_turn.json      file -> mesh -> how it turns to the camera (1 round x, 2 y, 4 z; marks 10, 20 and 40 of the node), also when no movement names it: what hangs on it turns along
Nothing else is written, and nothing at all without --out. DATA is only read: the project's data/ unless something else is said. Needs RADIATA_DISC and RADIATA_ISO."""
import argparse, glob, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import disc
import export_fight_show as F
import export_mark_seen as M
import export_people as P
import roomfile as R

FIRST, LAST = 4001, 4999                                                       # numbers of such figures
HEAD = 0x445645                                                                # the first word of a script, without its highest byte


def scripts(x):
    """every script in what was read from one file of data/scripts"""
    if isinstance(x, dict):
        x = list(x.values())
    if not isinstance(x, list):
        return
    if len(x) > 3 and isinstance(x[0], (int, float)):
        if int(x[0]) & 0xffffff == HEAD:
            yield [int(v) & 0xffffffff for v in x]
        return
    for v in x:
        yield from scripts(v)


def wanted(data):
    """{person: sets of movements} of all such figures in scenes and rooms"""
    out = {}
    for kind in ('scenes', 'rooms'):
        for path in glob.glob('%s/scripts/%s/**/*.json' % (data, kind), recursive=True):
            for w in scripts(json.load(open(path, encoding='utf8'))):
                for who, sets in P.ordered(w).items():
                    if FIRST <= who <= LAST:
                        out.setdefault(who, set()).update(sets)
    return out


def hidden(b):
    """(meshes the file hides, {mesh: names it takes opacity from}) of a figure"""
    seen = M.meshes(b)
    tree = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    every = [n for n in R.nodes(b, tree) if n['kind'] in M.MESHES] if tree is not None else []
    asked = {R.name(n['name']) for n in every if R.S('<I', b, tree + n['at'] + M.MARKS)[0] & M.COUNTS}      # only these look at any opacity (MeshBase_Update)
    return [R.name(n['name']) for n in every if R.name(n['name']) not in seen], {n: up for n, up in seen.items() if up and n in asked}


def turning(b):
    """{mesh: how it turns to the camera} of a figure; only meshes ask for it (Object_FaceCamera 001ce5a0, called by MeshBase_Update)"""
    tree = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    every = {R.name(n['name']): R.S('<I', b, tree + n['at'] + M.MARKS)[0] >> 4 & 7 for n in R.nodes(b, tree) if n['kind'] in M.MESHES} if tree is not None else {}
    return {n: way for n, way in every.items() if way}


def main():
    """goes through the figures and writes the two files"""
    a = argparse.ArgumentParser()
    a.add_argument('--data', default=HERE + '/../data')
    a.add_argument('--out', required=True)
    a = a.parse_args()
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places = P.Image(iso, folder), disc.sectors(folder)
    out, turn = dict(sets={}, first={}, under={}), {}
    for who, sets in sorted(wanted(a.data).items()):
        i, n, file = P.number(who)
        try:
            body = disc.outfits(iso, places[file])[0]
            first, under = hidden(body)
        except (KeyError, IndexError, ValueError):                             # smoke or light without a body
            continue
        image.index = P.opened(P.piece(image.list, 2 + i))
        for part, x in sorted(sets):
            b, moves = image.person(n, part, x, file), {}
            for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                parts = F.shown(P.piece(b, k)) if P.piece(b, k) else {}
                if parts:
                    moves[k // 2] = parts
            if moves:
                out['sets']['%d_%d_%d' % (file, part, x)] = moves
        if first:
            out['first'][file] = first
        if under:
            out['under'][file] = under
        if turning(body):
            turn[file] = turning(body)
    os.makedirs(a.out + '/battle', exist_ok=True)
    with open(a.out + '/battle/parts_story.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    with open(a.out + '/battle/parts_story_turn.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(turn, f, ensure_ascii=False, separators=(',', ':'))
    print('%d sets of movements, %d figures with parts hidden at first' % (len(out['sets']), len(out['first'])))


if __name__ == '__main__':
    main()
