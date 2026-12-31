"""export_busts.py -> data/scripts/busts.json: the live pictures of those who speak (14.0, 14.1 of the texts; TalkPortrait_* of the game).
figures: file of a person -> where the camera stands: place x, y, z and turn x, y, z, as in the game (cm, radians)
lines: "FILE:SCRIPT" of a scene, also of one beside a fight, "rROOM" (hexadecimal) of a room or "pWHO:PLAN" of what a person, creature or guard says himself -> line -> for every page, in the order of the pages in data/scripts, how the one who speaks is shown:
       -1 as before, 0 on the side where he stands, 1 not at all, 2 at the left, 3 at the right; behind it what else is ordered on that page: [speaker, 0 away, 1 on his side, 2 left, 3 right],
       or [speaker, -1, rounds]: how long it stays after his turn, 65535 = until it is taken away (14.d).
       Only lines with a picture; in all others nobody is shown.
export_busts.py [--out FOLDER]   (instead of data)   Run it after export_people.py, with the same RADIATA_DISC and RADIATA_ISO."""
import argparse, collections, glob, json, os, sys
from concurrent.futures import ProcessPoolExecutor
import export_people as P
import export_wild as W
from export_people import S, piece, opened, parts_of
import told


def pages(b, p, end, of):
    """the same walk as P.pages; the pages that are left out there are left out here"""
    out, more = [], 0
    while p + 1 < end:
        a, c = b[p], b[p + 1]
        words = S('<%dH' % (c >> 4), b, p + 2) if a < 16 and p + 2 + (c >> 4) * 2 <= end else ()
        p += 2 + len(words) * 2
        if a == 0:
            if more <= 0:
                break
            more -= 1
            continue
        if a == 15 and c & 15 == 5 or not out:
            out.append([-1, [], '', a == 15])
        now = out[-1]
        if a >= 16:
            now[2] += of.get((a, c), '?')
        elif a == 14 and c & 15 == 0 and len(words) > 1:
            now[0] = words[1] & 3
        elif a == 14 and c & 15 == 1 and len(words) > 1:
            now[1].append([words[0], words[1] & 255])
        elif a == 14 and c & 15 == 13 and len(words) > 1:
            now[1].append([words[0], -1, words[1]])
        elif a == 15 and c & 15 in (2, 4) and len(words) > 1:
            more = (words[1] & 0x7f) - 1
        elif a == 15 and c & 15 == 6 and len(words) > 1:
            now[2] += '{'
    return [[x[0], *x[1]] for x in out if x[2] or x[3]]


# the orders about pictures in a piece of texts: line -> pages
def shown(b, of):
    if b[:4] != b'RMF1' or S('<I', b, 4)[0] < 206:
        return {}
    own, n = S('<2I', b, 12)
    at = S('<%dI' % n, b, 24)
    real, found = sorted(x for x in at if x not in (0, 0xffffffff)) + [own], {}
    for i, o in enumerate(at):
        if o not in (0, 0xffffffff) and S('<I', b, o + 4)[0] <= 10:
            say = pages(b, o + 8 + 4 * S('<I', b, o + 4)[0], min(x for x in real if x > o), of)
            if say:
                found[i] = say
    return found


# all scripts of scene file n: 'n:script' -> lines
def scene(job):
    n, iso, folder = job
    d = P.Image(iso, folder)
    t = piece(d.list, 0)
    at = S('<%dI' % S('<H', t, 4)[0], t, 8)
    of = P.letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR))
    end = min([x for x in at if x > at[n]] + [d.at[P.SCENES][1]])
    b, found = opened(d.read(P.SCENES, at[n], (end - at[n]) * P.SECTOR)), {}
    for i in range(len(parts_of(b))):
        p = opened(piece(b, i))
        if p:
            found['%d:%d' % (n, i)] = shown(opened(piece(p, 1)), of)
    return found


# the same for a person's own texts, by plan of the day
def person(job):
    n, iso, folder = job
    d = W.Wild(iso, folder, n) if n >= 1000 else P.Image(iso, folder)
    of = P.letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR))
    return {'p%d:%d' % (n, plan): shown(opened(piece(b, 1)), of) for plan in range(64) for b in [d.person(d.n if n >= 1000 else n, P.EVENTS, plan)] if b}


# what the scripts of a room say
def room(job):
    n, iso, folder = job
    d = P.Image(iso, folder)
    of, file = P.letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR)), P.file_of(n)
    try:
        return {'r%x' % n: shown(opened(piece(opened(d.read(file, 0, d.at[file][1] * P.SECTOR)), 6)), of)}
    except Exception:                                                                           # only a stub, or none
        return {}


# the scenes beside fights
def fights(iso, folder):
    import export_fight_scenes as F
    d = P.Image(iso, folder)
    of = P.letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR))
    at, size, found = P.raw(piece(d.list, F.PLACES))[1], d.at[F.FIGHTS][1], {}
    for n, first in enumerate(at):
        if first < size and not (n + 1 < len(at) and at[n + 1] == first):
            b = d.read(F.FIGHTS, first, (min([x for x in at if x > first] + [size]) - first) * P.SECTOR)
            found.update({'%d:%d' % (n, i): shown(opened(piece(p, 1)), of) for i in range(len(parts_of(b))) for p in [opened(piece(b, i))] if p and piece(p, 1)})
    return found


# the camera that looks at one figure, None = it has none
def bust(job):
    i, n, file, iso, folder = job
    d = P.Image(iso, folder)
    d.index = opened(piece(d.list, 2 + i))
    figure = next((b for b in (d.person(n, 0, k, file) for k in range(8)) if b), b'')
    v = opened(piece(figure, 0))
    return file, [round(x, 4) for x in S('<6f', v, 0x18)] if v[:4] == b'RCAD' else None


# scenes, people, figures, then writes the file and counts
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + '/data', help='has scripts/scenes, gets scripts/busts.json')
    data = a.parse_args().out
    files = [int(os.path.basename(f)[:-5]) for f in glob.glob(data + '/scripts/scenes/*.json')]
    out, count = dict(figures={}, lines={}), collections.Counter()
    with ProcessPoolExecutor(told.WORKERS) as pool:
        for found in list(pool.map(scene, [(n, iso, folder) for n in sorted(files)], chunksize=8)) + list(pool.map(person, [(n, iso, folder) for n in [*range(1, 305), *(who for first, last, _ in W.RANGES for who in range(first, last + 1))]], chunksize=8)) \
                + list(pool.map(room, [(n, iso, folder) for n in P.rooms_of_disc], chunksize=16)) + [fights(iso, folder)]:
            for key, lines in found.items():
                for line in lines.values():
                    count.update('side %d' % p[0] for p in line)
                    count.update('order %d' % o[1] for p in line for o in p[1:])
                keep = {k: v for k, v in lines.items() if any(p not in ([1], [-1]) for p in v)}
                if keep:
                    out['lines'][key] = keep
        for file, v in pool.map(bust, [(i, who - i * 1000, who + base, iso, folder) for i, (first, last, base) in enumerate(P.RANGES) for who in range(first, last + 1)], chunksize=16):
            if v:
                out['figures'][file] = v
    json.dump(out, open(data + '/scripts/busts.json', 'w', newline='\n'), separators=(',', ':'))
    print(len(out['figures']), 'figures,', len(out['lines']), 'scripts with orders,', dict(count))


if __name__ == '__main__':
    main()
