"""export_marks_more.py -- what the movements of the figures that only show something (marks, sparks of blows, missiles, miracles) say about their particles and sliding pictures.
battle/marks_more.json   file -> movement -> number of the node -> [[what, track], ..]
  what: "drift.0" or ".1": how far its pictures are shifted, across and down. Anything else is a value of a source of particles as particles/f_FILE.json calls it (".N": the Nth number of it), from
        which on new particles are born with it (Motion_SetValues 002203f0, kinds 91 to 188 and 261 to 278).
  track: [form, before, after, keys] as in marks.json
Goes through the figures of battle/marks.json, missile_marks.json, miracles.json and mark_N.json, so it comes after their exporters. Needs RADIATA_DISC and RADIATA_ISO, as the other export tools."""
import glob, json, math, os, re
import disc
import export_people as P
import export_walk as W
import roomfile as R
S, DATA = R.S, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'data')
# first kind of a pair (odd: straight keys, even: with curves) -> value, numbers in a key
KINDS = {91: ('rate', 1), 93: ('even', 1), 95: ('size_of_shape', 3), 97: ('towards_middle', 1), 99: ('circle.0', 1), 101: ('circle.1', 1), 103: ('circle_pm.0', 1), 105: ('circle_pm.1', 1),
         107: ('radius', 3), 109: ('radius_pm', 3), 111: ('speed', 3), 113: ('speed_pm', 3), 115: ('speed.0', 1), 117: ('speed_pm.0', 1), 119: ('speed.2', 1), 121: ('circle_speed.0', 1),
         123: ('circle_speed.1', 1), 125: ('circle_speed_pm.0', 1), 127: ('circle_speed_pm.1', 1), 129: ('radius_speed', 3), 131: ('radius_speed_pm', 3), 133: ('takes_speed', 1),
         135: ('acceleration', 3), 137: ('acceleration_pm', 3), 139: ('acceleration.all', 1), 141: ('circle_acc.0', 1), 143: ('circle_acc.1', 1), 145: ('circle_acc_pm.0', 1), 147: ('circle_acc_pm.1', 1),
         149: ('radius_acc', 3), 151: ('radius_acc_pm', 3), 153: ('colour', 3), 155: ('colour.3', 1), 157: ('colour_pm', 3), 159: ('colour_pm.3', 1), 161: ('turn.0', 1), 163: ('turn.1', 1),
         165: ('turn_speed.0', 1), 167: ('turn_speed.1', 1), 169: ('size.0', 1), 171: ('size.1', 1), 173: ('size_speed.0', 1), 175: ('size_speed.1', 1), 177: ('fade', 3), 179: ('fade.3', 1),
         181: ('fade_pm', 3), 183: ('fade_pm.3', 1), 185: ('fade_acc', 3), 187: ('fade_acc.3', 1), 265: ('first_picture', 1), 267: ('more_pictures', 1), 269: ('picture_step', 1),
         271: ('tilt.0', 1), 273: ('tilt.1', 1), 275: ('tilt_speed.0', 1), 277: ('tilt_speed.1', 1)}


def meaning(kind):
    """kind of a track -> (what, numbers in a key, straight?), or None"""
    if 249 <= kind <= 254:                                                      # the first of three is only put in place, its keys are straight
        return 'drift.%d' % ((kind - 249) // 3), 1, (kind - 249) % 3 < 2
    first = kind - (1 - kind % 2)
    return (*KINDS[first], kind == first) if first in KINDS else None


def keys(b, q, many, wide, straight):
    """the keys at q: [time, value, (slope in, slope out)], a value has one or three numbers"""
    each, out = (8 if wide == 1 else 16) if straight else (16 if wide == 1 else 48), []
    for p in range(q, q + many * each, each):
        f = S('<%df' % (each // 4), b, p)
        v = list(f[:2 if straight else 4]) if wide == 1 else [f[3], *f[:3]] + ([] if straight else [*f[4:7], *f[8:11]])
        out.append([round(x, 6) if math.isfinite(x) else 0 for x in v])
    return out


def tracks(b, known):
    """node -> [[what, track], ..] of the movement b, in the order of the file; known: name of a node -> its number"""
    h, out = W.table(b), {}
    if h < 0:
        return out
    start = h - S('<I', b, h + 8)[0]
    for o in S('<%dI' % S('<I', b, h + 16)[0], b, h + 0x30):
        q = start + o
        node, count = known.get(W.name(b[q:q + 16])), S('<h', b, q + 20)[0]
        q += 32
        for _ in range(count):
            before, after, _, _, kind, many, size = S('<BBBBhhi', b, q)
            how = meaning(kind)
            if node is not None and how and many > 0:
                out.setdefault(node, []).append([how[0], ['line' if how[2] else 'curve', before, after, keys(b, q + 16, many, *how[1:])]])
            q += size
    return out


def main():
    """all figures of the lists above -> battle/marks_more.json; those only the volty attacks show -> battle/marks_films.json"""
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    read = lambda f: json.load(open(f, encoding='utf8'))
    wanted = set(read(DATA + '/battle/marks.json')) | {re.search(r'mark_(\d+)', f)[1] for f in glob.glob(DATA + '/battle/mark_[0-9]*.json')}
    for f, inner in (('missile_marks', None), ('miracles', 'marks'), ('shown', 'marks'), ('signs', 'marks')):
        if os.path.exists('%s/battle/%s.json' % (DATA, f)):
            one = read('%s/battle/%s.json' % (DATA, f))
            wanted |= set(one[inner] if inner else one)
    image, places, owner, out, last = P.Image(iso, folder), disc.sectors(folder), {}, {}, None
    for who in range(4001, 4400):
        try:
            i, n, file = P.number(who)
        except (TypeError, KeyError, IndexError):                              # no such figure
            continue
        owner.setdefault(str(file), (i, n, file))
    films = '%s/battle/films.json' % DATA                                       # the figures of the volty attacks, tools/export_volty_films.py: into a file of their own
    of_films = set(read(films)['marks']) - wanted if os.path.exists(films) else set()
    wanted |= of_films
    for name in sorted(wanted & set(owner), key=int):
        i, n, file = owner[name]
        b = disc.outfits(iso, places[file])[0]
        o = next((o for o, t, _ in R.chunks(b) if t == 'FSS'), None)
        if o is None:
            continue
        known = {}
        for k, x in enumerate(R.nodes(b, o)):
            known.setdefault(R.name(x['name']) if isinstance(x['name'], bytes) else x['name'], k)
        if i != last:
            image.index, last = P.opened(P.piece(image.list, 2 + i)), i
        b = image.person(n, 5, 1, file)
        for k in range(0, len(P.parts_of(b)) if b else 0, 2):
            one = P.piece(b, k)
            found = tracks(one, known) if one else {}
            if found:
                out.setdefault(name, {})[k // 2] = found
    for name, those in (('marks_more', wanted - of_films), ('marks_films', of_films)):
        with open('%s/battle/%s.json' % (DATA, name), 'w', encoding='utf8', newline='\n') as f:
            json.dump({k: v for k, v in out.items() if k in those}, f, separators=(',', ':'))
    print('%d of %d figures, %d movements; not found: %s' % (len(out), len(wanted), sum(map(len, out.values())), sorted(wanted - set(owner))))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
