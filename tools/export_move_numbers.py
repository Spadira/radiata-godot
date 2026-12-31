"""export_move_numbers.py [--disc FOLDER] [--iso FILE] [--out FOLDER]
The numbers movements hold for scripts (kinds 28 and 29 of a track; "is the hand at the cup yet?"), for every set of movements in OUT/moves:
  OUT/moves_numbers.json      set (FILE_PART_NUMBER) -> movement -> node -> [form, before, after, keys]
The story asks for them with command 36, question e. Run it again when there are new movements."""
import argparse, json, os, re, struct
import export_people as E
import export_walk as W
from export_room import HERE

S = struct.unpack_from
HOLDS = 28, 29


# the numbers one movement holds, by node
def numbers(b, holds=HOLDS):
    """node -> [form, before, after, keys] of its tracks of the kinds `holds`; b = the movement as the disc has it"""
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
            if kind in holds and many > 0:
                wide = 16 if size >= 16 + 16 * many else 8
                out[node] = ['curve' if wide == 16 else 'line', before, after, W.keys(b, q + 16, many, W.VIEW, '', wide)]
            q += size
    return out


# which discs and folders are meant
def told():
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    return a.parse_args()


# every set in data/moves
def collect(a, holds=HOLDS):
    """(set -> movement -> node -> [form, before, after, keys], how many of each form, sets that were not found) for the kinds `holds`; a = what told() gives"""
    sets = {}
    for x in os.listdir(a.out + '/moves'):
        m = re.fullmatch(r'(\d+)_(\d+)_(\d+)\.json(\.gz)?', x)
        if m:
            sets.setdefault(int(m[1]), []).append((int(m[2]), int(m[3])))
    d, out, kinds = E.Image(a.iso, a.disc), {}, {}
    for i, (first, last, _) in enumerate(E.RANGES):
        d.index = E.opened(E.piece(d.list, 2 + i))
        for who in range(first, last + 1):
            at = E.number(who)
            if not at or at[2] not in sets:
                continue
            for part, x in sorted(sets.pop(at[2])):
                b, found = d.person(at[1], part, x, at[2]), {}
                for k in range(0, len(E.parts_of(b)) if b else 0, 2):
                    p = E.piece(b, k)
                    held = numbers(p, holds) if p else {}
                    if held:
                        found[k // 2] = held
                        for t in held.values():
                            kinds[t[0]] = kinds.get(t[0], 0) + 1
                if found:
                    out['%d_%d_%d' % (at[2], part, x)] = found
    return out, kinds, sets


# the file for scripts
def main():
    a = told()
    out, kinds, sets = collect(a)
    json.dump(out, open(a.out + '/moves_numbers.json', 'w', newline='\n'), separators=(',', ':'))
    print(len(out), 'sets with numbers,', kinds, 'not found', list(sets)[:9])


if __name__ == '__main__':
    main()
