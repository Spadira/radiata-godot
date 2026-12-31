"""export_laid_moves.py -- the movements that belong to a figure itself (part 6 of a person's file): wandering pictures, glows, rings that turn.
For what a SCRIPT orders of them (laid_moves.gd). Number 1, which runs by itself, is also written by export_own.py, for all that holds and wears things as well.
scripts/laid_moves.json    {figure, as in persons/: {number: {length in 1/60 s, nodes: {number of the node: [track, ..]}}}}
                          a track: [what, axis or -1 for all, form of its keys, before, after, keys], as in motion.json of a room (export_walk.py)
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools, and radiata-decomp beside this folder. Run after export_people.py, whose scripts/figures.json says which figure is which outfit of a person."""
import json, os
import export_people as P, export_walk as W, roomfile as R

DATA = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + '/data'
OWN = 6                                                                         # the part of a person's file that holds them
LAST_LOOK = 64                                                                  # an outfit's number is below this


TINTS, SHIFTS = 69, 68                                                          # kinds of the nodes that change the mesh above them: tint of some pieces, moved texture


def nodes_of(image, n, look, file):
    """The nodes of the figure a person has in this outfit, in the order of its file; none = there is no such figure"""
    b = image.person(n, 0, look, file)
    model = P.opened(P.piece(b, 1)) if b else b''
    return next((R.nodes(model, o) for o, kind, _ in R.chunks(model) if kind == 'FSS'), []) if model else []


def laid_moves(image, n, look, file):
    """{number: {length, nodes}} of one outfit. The even pieces of the set are the movements, the odd ones their scripts"""
    b, out = image.person(n, OWN, look, file), {}
    nodes = nodes_of(image, n, look, file)
    has = {(x['parent'], x['kind']) for x in nodes}
    for k in range(2, len(P.parts_of(b)) if b and nodes else 0, 2):
        one = P.piece(b, k)
        moves = W.moving(P.opened(one), nodes) if one else None
        tracks = {}
        for x in moves['nodes'] if moves else ():
            # a tint or a shift for a mesh that has no such node finds nothing to set (Motion_ReadHeader)
            some = [t for t in x[7] if (x[0], {'tint': TINTS, 'tint a': TINTS, 'slide': SHIFTS}.get(t[0], 0)) in has or t[0] not in ('tint', 'tint a', 'slide')]
            if some:
                tracks[x[0]] = sorted(some, key=lambda t: len(t[5]) > 1)
        # what has one key is put in place once when it begins; it comes first, so that it does not undo what moves
        if tracks:
            out[k // 2] = dict(length=moves['length'], nodes=tracks)
    return out


# the movements of all figures and outfits into scripts/laid_moves.json
def main():
    image, out = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']), {}
    figures = json.load(open(DATA + '/scripts/figures.json'))
    for i, (first, last, base) in enumerate(P.RANGES):
        image.index = P.opened(P.piece(image.list, 2 + i))
        for who in range(first, last + 1):
            for look, figure in figures.get(str(who), {}).items():
                moves = laid_moves(image, who - i * 1000, int(look), who + base) if int(look) < LAST_LOOK else {}
                if moves:
                    out[figure] = moves
    json.dump(out, open(DATA + '/scripts/laid_moves.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d figures with movements of their own, %d of them with one that runs without end' % (len(out), sum(1 in x for x in out.values())))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
