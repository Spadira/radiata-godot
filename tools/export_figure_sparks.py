"""What the movements of people and creatures say about the particles of their own bodies: fires that grow with a blow, dust of wings that stops.
data/figure_sparks.json     set of movements (FILE_PART_PIECE) -> movement -> number of the node -> [[what, track], ..], as in battle/marks_more.json (export_marks_more.py)
data/story_sparks.json      the same for the things of the story (figures from 1997 on), which scripts put into a room as somebody: splinters, flashes, dust
For every figure that has a data/particles/f_FIGURE.json, and all its sets on the disc. Port: actor.gd, mark_sparks.gd. RADIATA_ISO and RADIATA_DISC as for the other tools."""
import json
import os
import re

import disc
import export_marks_more as M
import export_people as P
import roomfile as R


# which movements change particles that hang on a figure, into figure_sparks.json and story_sparks.json
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places, out, last = P.Image(iso, folder), disc.sectors(folder), {}, None
    wanted = {int(m[1]) for m in (re.fullmatch(r'f_(\d+)(_\d+)?\.json', x) for x in os.listdir(P.HERE + '/data/particles')) if m and P.FIRST < int(m[1])}
    for first, end, _ in P.RANGES:
        for who in range(first, end + 1):
            at = P.number(who)
            if not at or at[2] not in wanted:
                continue
            i, n, file = at
            if i != last:
                image.index, last = P.opened(P.piece(image.list, 2 + i)), i
            known = {}                                           # name of a node -> its number, of every outfit: the first one counts
            for b in disc.outfits(iso, places[file]):
                o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
                for k, x in enumerate(R.nodes(b, o)) if o is not None else ():
                    known.setdefault(R.name(x['name']) if isinstance(x['name'], bytes) else x['name'], k)
            for part in (1, 2, 3, 5, 6):                         # usual movements, own ones, fights, scenes, what runs with the figure
                table = P.piece(image.index, n * 10 + 1 + part)
                for x in range(len(P.raw(table)[1]) - 1 if table[:4] == b'Kods' else 0):
                    b = image.person(n, part, x, file)
                    for k in range(0, len(P.parts_of(b)) if b else 0, 2):
                        one = P.piece(b, k)
                        found = M.tracks(one, known) if one else {}
                        if found:
                            out.setdefault('%d_%d_%d' % (file, part, x), {})[k // 2] = found
    for name, those in (('figure', lambda n: n < 1997), ('story', lambda n: n >= 1997)):
        json.dump({k: v for k, v in out.items() if those(int(k.split('_')[0]))}, open('%s/data/%s_sparks.json' % (P.HERE, name), 'w', newline='\n'), separators=(',', ':'))
    print(len(wanted), 'figures with particles,', len(out), 'sets of movements that change them')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
