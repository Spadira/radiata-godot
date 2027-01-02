"""export_parts_own.py --out FOLDER [--disc FOLDER] [--data FOLDER]
Parts that come and go in the movements of a figure's own file (DATA/moves/FILE.json), which export_parts.py leaves out: the wings of a beetle that flies up (kinds 22 to 24 of a track).
  FOLDER/battle/parts_own.json   {figure -> movement -> part -> how solid and coloured it is, the values as in battle/parts.json}. Only figures with such a part. The movement for standing
                                 names each of them, so nothing has to be said about the beginning.
Nothing else is written, and nothing at all without --out. DATA is only read: the project's data/ unless something else is said. port/parts.gd plays it. Run it again when there are new movements."""
import argparse, glob, json, os, struct, sys
import export_fight_show as F
import export_walk as W
from export_hangs import sets_of
from export_room import HERE

EFFECTS = 1997                # from this file on: sparks, missiles and things of the story, which have lists of their own


def movements(folder):
    """number -> movement, out of the folder of a figure; the first of each number counts, as in export_walk.figure"""
    out = {}
    for p in sorted(glob.glob(folder + '/*kods/_raw.bin')):
        for number, b in W.pack(open(p, 'rb').read()).items():
            if number not in out and W.motion(b) and W.table(b) >= 0 and struct.unpack_from('<I', b, W.table(b) + 24)[0] == 9:      # 9: the form of table shown() reads
                out[number] = b
    return out


def main():
    """goes through every figure with movements of its own and writes the one file"""
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--data', default=HERE + '/data')
    a.add_argument('--out', required=True)
    a = a.parse_args()
    print('writes', os.path.abspath(a.out) + '/battle/parts_own.json')
    out = {}
    for file in sets_of(a.data)[1]:
        folder = next(iter(glob.glob('%s/kods/%04d_*' % (a.disc, file))), None)
        if not folder or file >= EFFECTS:
            continue
        for number, b in sorted(movements(folder).items()):
            some = {n: v for n, v in F.shown(b).items() if 'solid' in v and not n.upper().startswith('SHADOW')}
            if some:
                out.setdefault(file, {})[number] = some
    if not glob.glob(a.disc + '/kods/*'):
        sys.exit('No such part was found: is the folder of the disc right?')
    os.makedirs(a.out + '/battle', exist_ok=True)
    with open(a.out + '/battle/parts_own.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    print(len(out), 'figures:', {f: sorted({n for m in v.values() for n in m}) for f, v in out.items()})


if __name__ == '__main__':
    main()
