"""export_turning.py [--out FOLDER] -> data/scripts/turning.json: number of a person, creature or thing -> number of the clothes -> [own speed, limit]
How a figure turns (values of the figure, piece RCAD; Turner_Update and Turner_SetSpeed of radiata-decomp): +c the speed when a script lets it turn at its own, radians in 1/60 s;
+10 (hex) the angle still to turn from which it does not walk on, radians. A script may change both (command 31).
Clothes with the same values as the first are left out. Needs RADIATA_DISC and RADIATA_ISO; about a minute."""
import argparse, collections, json, math, os, struct
import export_people as P

CLOTHES = 64       # more than anybody has


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'data'))
    out = a.parse_args().out + '/scripts/turning.json'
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
                    own[k] = [round(x, 6) for x in struct.unpack_from('<2f', v, 0xc)]
            if own:
                usual = next(iter(own.values()))
                found[who] = {k: v for j, (k, v) in enumerate(own.items()) if not j or v != usual}
    json.dump(found, open(out, 'w', newline='\n'), separators=(',', ':'))
    c = collections.Counter(tuple(round(math.degrees(y)) for y in v) for x in found.values() for v in x.values())
    print(len(found), 'figures; degrees a round, degrees from which it stops: number', dict(c.most_common(12)))


if __name__ == '__main__':
    main()
