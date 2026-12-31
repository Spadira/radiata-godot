"""export_body_bits.py [--out FOLDER] -> data/scripts/body_bits.json: number of a person, creature or thing -> number of the clothes -> [bits of the body, heights count from the ground]
How a figure takes part in the room before a script says otherwise (Actor_SetUpParts; piece RCAD of the figure, +60 and bit 3 of +8; walking.md of radiata-decomp, "Bits of a body"):
1 bumps into others, 2 the ground holds it, 4 walls hold it, 40 can be kicked, 100 slides along what it bumps into (hex). Things of the story have none of them: they stay at the height where a script puts them.
Clothes with the same values as the first are left out. Needs RADIATA_DISC and RADIATA_ISO; about a minute."""
import argparse, collections, json, os
import export_people as P

CLOTHES = 64       # more than anybody has


# bits of the body and one more bit for each person and outfit, only where they differ from the first outfit
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'data'))
    out = a.parse_args().out + '/scripts/body_bits.json'
    d = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    found, last = {}, None
    for first, end, _ in P.RANGES:
        for who in range(first, end + 1):
            at = P.number(who)
            if not at:
                continue
            i, n, file = at
            if i != last:
                d.index, last = P.opened(P.piece(d.list, 2 + i)), i
            own = {}
            for k in range(CLOTHES):
                try:
                    figure = d.person(n, 0, k, file)
                except (IndexError, KeyError):
                    figure = None
                v = P.opened(P.piece(figure, 0)) if figure else b''
                if v[:4] == b'RCAD':
                    own[k] = [int.from_bytes(v[0x60:0x64], 'little'), v[8] >> 3 & 1]
            if own:
                usual = next(iter(own.values()))
                found[who] = {k: v for j, (k, v) in enumerate(own.items()) if not j or v != usual}
    json.dump(found, open(out, 'w', newline='\n'), separators=(',', ':'))
    for low, high in ((1, 999), (1000, 1999), (2000, 2999), (3000, 3999), (4000, 9999)):
        c = collections.Counter(('%x' % v[0], v[1]) for w, x in found.items() if low <= w <= high for v in x.values())
        print(low, '-', high, dict(c))


if __name__ == '__main__':
    main()
