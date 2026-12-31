"""export_volty_films.py -- what the films of the volty attacks need beside the scripts export_people.py and export_blasts.py have written: data/battle/films.json with
films    "PERSON_NUMBER" -> {figure: [sets of movements]} that the film and the attack's own script (F_4_N) order (command 20); PERSON is who strikes, NUMBER his script of kind 2
pictures "NUMBER_NUMBER" (8 digits each, hexadecimal) -> picture in data/textures that a trail beside a movement names by them (command 37)
marks    file of a figure -> how its parts are coloured and which turn to the camera, as in battle/marks.json
Also the movements of those figures, data/moves/F_K_N.json, as far as they are missing, and the scripts beside them, data/battle/moves/F_K_N.json.
Comes after export_blasts.py and before export_marks_more.py (particles). Needs RADIATA_DISC and RADIATA_ISO, as the other export tools."""
import glob, hashlib, json, os, re, struct
from PIL import Image
import disc
import export_battle as battle
import export_fight_show as F
import export_people as P

DATA, BLAST = F.DATA, '12'


def films():
    """(person, number of his film, the words of the film), as attack 12 of his sets names it (Fight_BeginVolty)"""
    for path in glob.glob(DATA + '/battle/attacks/*.json'):
        who = int(os.path.splitext(os.path.basename(path))[0])
        numbers = {r['attacks'][BLAST]['ma'] for r in json.load(open(path, encoding='utf8')) if BLAST in r['attacks']}
        own = '%s/scripts/people/%d.json' % (DATA, who)
        pieces = json.load(open(own, encoding='utf8')).get('20', {}).get('2', {}) if numbers and os.path.exists(own) else {}
        for n in sorted(numbers):
            if str(n) in pieces:
                yield who, n, pieces[str(n)]
            else:
                print('person %d has no film %d on the disc' % (who, n))


def own_scripts(who):
    """the words of the scripts of his volty attack, one for each set of kind 4 (of Jack only the one for this kind of weapon would be needed)"""
    for path in glob.glob('%s/battle/moves/%d_4_*.json' % (DATA, P.number(who)[2])):
        yield from json.load(open(path, encoding='utf8')).values()


def look_of(image, places, file, moves_of):
    """how the parts of a figure are coloured by the movements of a set, and which of its nodes turn to the camera"""
    moves = {k // 2: dict(parts=F.shown(P.piece(moves_of, k)), noises=[]) for k in range(0, len(P.parts_of(moves_of)) if moves_of else 0, 2) if P.piece(moves_of, k)}
    try:
        g = disc.outfits(image[0], places[file])[0]
        o = next(o for o, t, _ in F.R.chunks(g) if t == 'FSS')
        turns = {k: g[o + x['at'] + 0x1c] >> 4 & 7 for k, x in enumerate(F.R.nodes(g, o))}
    except (StopIteration, IndexError, KeyError):              # no figure on the disc, only movements
        turns = {}
    return dict(turn={k: v for k, v in turns.items() if v}, moves=moves)


def trail_pictures(words, iso, sector):
    """{name: key} of the pictures the trails in this script want (command 37, kind 1, order 1), saved in data/textures. A picture carries its two numbers behind its head, +14 and +18"""
    found, i = {}, 3                                           # behind the head
    while i < len(words):
        w = words[i] & 0xffffffff
        n = w >> 8 & 255 if w & 255 < 0xf0 else 0
        if w & 255 == 0x37 and w >> 16 & 0x20 and n > 4 and words[i + 1 + (w >> 16 & 1)] >> 16 & 0xffff == 0x101:
            a, b = (x & 0xffffffff for x in words[i + n - 1:i + n + 1])
            for _, g in disc.blocks(iso, sector):
                at = g.find(struct.pack('<2I', a, b)) - 0x14
                p = F.R.picture(g, at) if at >= 0 and g[at:at + 3] == b'FIS' else None
                if p is not None:
                    key = hashlib.sha1(p.tobytes() + str(p.shape).encode()).hexdigest()[:12]      # as export_person.py names them
                    path = '%s/textures/%s.png' % (DATA, key)
                    if not os.path.exists(path):
                        Image.fromarray(p).save(path)
                    found['%08x_%08x' % (a, b)] = key
                    break
            else:
                print('no picture %08x %08x' % (a, b))
        i += 1 + n
    return found


# figures, movements, scripts and pictures of all volty films, into battle/films.json
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, places = P.Image(iso, folder), disc.sectors(folder)
    out, marks, all_sets, pictures = {}, {}, {}, {}
    for who, n, words in films():
        need = {}
        for w in [words, *own_scripts(who)]:
            for figure, sets in P.ordered(w).items():
                need.setdefault(figure, set()).update(sets)
        need.pop(who, None)
        out['%d_%d' % (who, n)] = {str(f): sorted(s) for f, s in sorted(need.items())}
        for f, s in need.items():
            all_sets.setdefault(f, set()).update(s)
    made = scripts = 0
    for figure, sets in sorted(all_sets.items()):
        i, n, file = P.number(figure)
        missing = [s for s in sets if not os.path.exists('%s/moves/%d_%d_%d.json' % (DATA, file, *s))]
        if missing:
            made += P.cast((figure, missing, iso, folder, DATA))[0]
        image.index = P.opened(P.piece(image.list, 2 + i))
        for part, x in sorted(sets):
            b = image.person(n, part, x, file)
            found = {k // 2: s for k in range(1, len(P.parts_of(b)) if b else 0, 2) for s in [P.script(P.piece(b, k))] if s}
            if found:
                battle.write('moves/%d_%d_%d.json' % (file, part, x), found)
                scripts += 1
                for words in found.values():
                    pictures.update(trail_pictures(words, iso, places[file]))
            if str(file) not in marks and x == 1:
                marks[str(file)] = look_of((iso,), places, file, b)
    battle.write('films.json', dict(films=out, marks=marks, pictures=pictures))
    print('%d films, %d figures, %d sets of movements made, %d with scripts' % (len(out), len(all_sets), made, scripts))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
