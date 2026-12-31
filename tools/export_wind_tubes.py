"""Winds in a tube, which things of scenes and of volty films carry (nodes of kind 1b): three figures on the disc have one.
OUT/hair/tubes.json   number of the figure's file -> wind: [strength, random part, radius, reach], place: 3 x 4 numbers, where the node stands in the figure (cm, heights grow downwards; it blows
along its own 0, -1, 0), moves: movement -> [[0 strength, 1 random part or 2 radius, track], ..] (kinds 291 to 296).
Port: wind_tube.gd. RADIATA_ISO and RADIATA_DISC as for the other tools; RADIATA_OUT: another folder than data."""
import json
import os
import struct

import disc
import export_marks_more as M
import export_people as P
import export_room_values as V
import roomfile as R

S = struct.unpack_from
TUBE = 0x1b                                                    # kind of the node
FIRST = 1801                                                   # what comes before are people and creatures


def tube(b):
    """the wind of a figure: name of its node, and what is known of it; None = it has none"""
    o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
    if o is None:
        return None
    ns = R.nodes(b, o)
    for (m, _), n in zip(R.world(ns) if any(n['kind'] == TUBE for n in ns) else [], ns):
        if n['kind'] == TUBE:
            return n['name'], dict(wind=[round(x, 4) for x in S('<4f', b, n['mesh'] + 0x10)], place=[round(float(x), 6) for row in m[:3, :4] for x in row], moves={})
    return None


def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places, out, last = P.Image(iso, folder), disc.sectors(folder), {}, None
    for first, end, _ in P.RANGES:
        for who in range(first, end + 1):
            i, n, file = P.number(who)
            if file < FIRST or file not in places:
                continue
            try:
                found = next((t for t in map(tube, disc.outfits(iso, places[file])) if t), None)
            except (struct.error, IndexError):
                continue
            if not found:
                continue
            if i != last:
                image.index, last = P.opened(P.piece(image.list, 2 + i)), i
            b = image.person(n, 5, 1, file)
            for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                one = P.piece(b, k)
                rows = [[(kind - 291) // 2, ['line' if kind % 2 else 'curve', before, after, M.keys(one, at, many, 1, kind % 2 == 1)]] for node, _, kind, before, after, many, at in (V.tracks(one) if one else ()) if node == found[0] and 291 <= kind <= 296 and many > 0]
                if rows:
                    found[1]['moves'][str(k // 2)] = rows
            out[str(file)] = found[1]
    to = os.environ.get('RADIATA_OUT', P.HERE + '/data')
    os.makedirs(to + '/hair', exist_ok=True)
    json.dump(out, open(to + '/hair/tubes.json', 'w', newline='\n'), separators=(',', ':'))
    print(len(out), 'figures with a wind in a tube:', {k: list(v['moves']) for k, v in out.items()})


if __name__ == '__main__':
    import told
    told.no_options()
    main()
