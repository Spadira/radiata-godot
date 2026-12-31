"""export_hangs.py --out FOLDER [--disc FOLDER] [--iso FILE] [--data FOLDER]
What the parts of a figure hang on while a movement runs (kinds 25 and 26 of a track: a hat goes from the head to the hand and onto the table), for every set in DATA/moves:
  FOLDER/moves_hangs.json     set (FILE_PART_NUMBER, or FILE for what stands in the figure's own file) -> movement -> node -> [before, after, [[time, name of the node it hangs on], ..]]
Only where a set has such tracks. Times are rounds; before and after are the rules outside the keys (motions.md of radiata-decomp). Nothing else is written, and nothing at all without --out.
DATA is only read: the project's data/ unless something else is said. port/hangs.gd plays the tracks. Run it again when there are new movements."""
import argparse, collections, glob, json, os, re, struct, sys
import export_people as E
import export_walk as W
from export_room import HERE

S = struct.unpack_from
ONE, BY_TIME = 25, 26      # one name; a name for each time


def hangs(b):
    """node -> [before, after, keys] out of one movement (a FAS piece). The time of a single name is 0, as Motion_ReadHeader has it"""
    h, out = W.table(b), {}
    if h < 0 or S('<I', b, h + 24)[0] != 9:
        return out
    start = h - S('<I', b, h + 8)[0]
    for o in S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        node, count = W.name(b[q:q + 16]), S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, _, _, kind, many, size = S('<BBBBhhi', b, q)
            p = q + 16
            if kind == ONE and many > 0:
                out[node] = [before, after, [[0, W.name(b[p:p + 16])]]]
            elif kind == BY_TIME and many > 0:
                out[node] = [before, after, [[round(S('<f', b, i)[0], 6), W.name(b[i + 4:i + 20])] for i in range(p, p + many * 20, 20)]]
            q += size
    return out


def sets_of(data):
    """what lies in DATA/moves: file -> its sets (part, number), and the files that are a figure's own"""
    sets, own = {}, []
    for x in os.listdir(data + '/moves'):
        m = re.fullmatch(r'(\d+)_(\d+)_(\d+)\.json(\.gz)?', x)
        if m:
            sets.setdefault(int(m[1]), set()).add((int(m[2]), int(m[3])))
        elif re.fullmatch(r'\d+\.json(\.gz)?', x):
            own.append(int(x.split('.')[0]))
    return sets, sorted(own)


def main():
    """goes through every set and writes the one file"""
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--data', default=HERE + '/data')
    a.add_argument('--out', required=True)
    a = a.parse_args()
    print('writes', os.path.abspath(a.out) + '/moves_hangs.json')
    os.makedirs(a.out, exist_ok=True)
    sets, own = sets_of(a.data)
    d, all_ = E.Image(a.iso, a.disc), {}
    for i, (first, last, _) in enumerate(E.RANGES):
        d.index = E.opened(E.piece(d.list, 2 + i))
        for who in range(first, last + 1):
            at = E.number(who)
            if not at or at[2] not in sets:
                continue
            for part, x in sorted(sets.pop(at[2])):
                b, found = d.person(at[1], part, x, at[2]), {}
                for k in range(0, len(E.parts_of(b)) if b else 0, 2):      # movement n is piece 2n
                    p = E.piece(b, k)
                    got = hangs(p) if p else {}
                    if got:
                        found[k // 2] = got
                if found:
                    all_['%d_%d_%d' % (at[2], part, x)] = found
    for file in own:                                                      # as export_walk.figure finds them: the first of each number counts
        folder, seen, found = next(iter(glob.glob('%s/kods/%04d_*' % (a.disc, file))), None), set(), {}
        for p in sorted(glob.glob(folder + '/*kods/_raw.bin')) if folder else ():
            for number, b in W.pack(open(p, 'rb').read()).items():
                if number not in seen and W.motion(b):
                    seen.add(number)
                    got = hangs(b)
                    if got:
                        found[number] = got
        if found:
            all_[str(file)] = found
    if not all_:
        sys.exit('No such track was found: is the folder of the disc right?')
    with open(a.out + '/moves_hangs.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(all_, f, ensure_ascii=False, separators=(',', ':'))
    print(len(all_), 'sets,', sum(len(m) for m in all_.values()), 'movements,', sum(len(n) for m in all_.values() for n in m.values()), 'tracks; sets without a file on the disc', list(sets)[:9])


if __name__ == '__main__':
    main()
