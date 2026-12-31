"""The usual movements of other clothes. Each outfit with a figure of its own has its own set in place 0, made for its bones (set 400 + outfit, hexadecimal: part 1 of the person's file,
piece = outfit; Actor_LoadModelKind). data/moves/FILE.json holds those of the first outfit only. Written is what differs from them:
  data/moves/FILE_1_OUTFIT.json      movement -> length and tracks
  data/scripts/usual_moves.json      figure -> name of that set (1244_1: 1244_1_3)
RADIATA_ISO and RADIATA_DISC as for the other tools. Run after export_people.py; then export_move_numbers.py, export_axes.py and pack_moves.py."""
import json
import os
from multiprocessing import Pool

import export_people as P
import export_wild as W

PART = 1                                                         # of a person's file: the usual movements, one piece for each outfit


def person(job):
    """The sets of one person's other outfits; [(figure, name of the set)]"""
    who, outfits = job
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    d = P.Image(iso, folder) if who < 1000 else W.Wild(iso, folder, who)
    out = []
    for outfit, figure in outfits.items():
        file, _, other = figure.partition('_')
        b = d.person(who if who < 1000 else d.n, PART, int(outfit)) if other else b''
        moves = {}
        for i in range(0, len(P.parts_of(b)) if b else 0, 2):    # movement n is piece 2n
            m = P.motion(P.piece(b, i)) if P.piece(b, i) else None
            if m:
                moves[str(i // 2)] = m
        if not moves:                                            # an outfit without movements keeps the first one's in the port
            continue
        first = P.HERE + '/data/moves/%s.json' % file
        first = json.load(open(first, encoding='utf8')) if os.path.exists(first) else {}
        if all(first.get(n) == json.loads(json.dumps(m)) for n, m in moves.items()):
            continue
        name = '%s_%d_%s' % (file, PART, outfit)
        json.dump(moves, open(P.HERE + '/data/moves/%s.json' % name, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
        out.append((figure, name))
    return out


if __name__ == '__main__':
    import told
    told.no_options()
    figures = json.load(open(P.HERE + '/data/scripts/figures.json'))
    with Pool(told.WORKERS) as pool:
        found = dict(x for some in pool.imap(person, [(int(who), x) for who, x in figures.items() if len(x) > 1], 4) for x in some)
    json.dump(found, open(P.HERE + '/data/scripts/usual_moves.json', 'w'), separators=(',', ':'))
    print(len(found), 'outfits with usual movements of their own')
