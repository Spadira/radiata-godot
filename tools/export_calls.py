"""export_calls.py -> data/flat/calls.json, calls_2c_2.png: the frame round the live picture of somebody who calls out in a fight (MessageMarks_ShowFrame), and
"eyes": file of a person -> where the camera of that picture stands, x, y, z (TalkPortrait_FigureValues, the second kind; the first is in data/scripts/busts.json).
Needs RADIATA_DISC and RADIATA_ISO, as the other export tools, and radiata-decomp beside this folder. A few seconds."""
import json, os
from concurrent.futures import ProcessPoolExecutor
from PIL import Image
import export_fight_show as F
import export_people as P
import export_screens as E
from export_people import S, opened, piece
import told

PACK, FRAME, PICTURE = 2, 5, 1             # in file 203; the moving picture; among the large pictures
FORM, PALETTE = 0x2c, 2


def eye(job):
    """One person: (number of his figure's file, [x, y, z] of the camera), None without a figure. The numbers stand in the head of the file, 24 bytes for each kind of picture."""
    i, n, file, iso, folder = job
    d = P.Image(iso, folder)
    d.index = opened(piece(d.list, 2 + i))
    figure = next((b for b in (d.person(n, 0, k, file) for k in range(8)) if b), b'')
    v = opened(piece(figure, 0))
    return file, [round(x, 4) for x in S('<3f', v, 0x18 + 24)] if v[:4] == b'RCAD' else None


def main():
    """The frame, then the cameras of everybody, eight people at a time."""
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    D = F.game.Disc(iso)
    pack = F.opened(F.block(D.file(F.MOVING), PACK))
    where, key = F.kods(pack)[FRAME]
    out = {str(FRAME): F.moving(pack, where) + [key], 'sheets': {}, 'eyes': {}}
    with ProcessPoolExecutor(told.WORKERS) as pool:
        for file, v in pool.map(eye, [(i, who - i * 1000, who + base, iso, folder) for i, (first, last, base) in enumerate(P.RANGES[:2]) for who in range(first, last + 1)], chunksize=16):
            if v:
                out['eyes'][file] = v
    json.dump(out, open(F.DATA + '/flat/calls.json', 'w', newline='\n'), separators=(',', ':'))
    Image.fromarray(E.sheet(E.picture(D, PICTURE), FORM, PALETTE)).save('%s/flat/calls_%x_%d.png' % (F.DATA, FORM, PALETTE))
    print(len(out['eyes']), 'figures', out['eyes'].get(1083))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
