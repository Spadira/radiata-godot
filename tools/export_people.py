"""export_people.py [--disc FOLDER] [--iso FILE] [--out FOLDER] [--nights: only plans, nights, groups and jobs]
Scripts and daily plans of the people, straight from the image of the disc:
  OUT/scripts/plans.json        person -> number of the plan -> the plan, a script whose labels are hours of the day
  OUT/scripts/nights.json       number -> script of the night (kind 11): 0 and 1000 for everybody, else what the person with this number does the next day
  OUT/scripts/groups.json       [number, dealt again each night, 1 all or 2 one more each night (80h: at each door), on at the start, flags]
  OUT/scripts/people/4.json     a person's own scripts for each plan: plan -> kind (4 walks a way, 2 stays somewhere, 13 talked to, 12 kicked, text what they say) -> number -> script
  OUT/scripts/rooms/a3.json     the scripts of a room (kind 3)
  OUT/scripts/bodies.json       person -> how much room they take, from where they can be talked to, and how their steps sound
  OUT/moves/1086_2_10.json      further sets of movements the plans and scripts name: file, part, set
A script is a list of whole numbers, the words of the file. Their language: docs/story-scripts.md of radiata-decomp."""
import argparse, glob, hashlib, json, os, struct
from concurrent.futures import ProcessPoolExecutor
import disc
import roomfile as R
from export_room import HERE, file_of
from rooms import FILES as rooms_of_disc                                    # also those without scenery, which are no folder of data/rooms: doors and plans name them
from export_walk import motion
import told

S = struct.unpack_from
SECTOR = 2048
LETTERS = 25
MENUS = 195                                                         # texts of the menus; the jobs come first
SCENES = 185                                                     # all scenes, one behind the other
PLANS = 184                                                      # the file with everybody's plans, as the unpacker counts
NIGHT = 183                                                      # what is run every night: 0 and 1000 for everybody, n who follows which plan
GROUPS = 181                                                     # flags that stand for creatures and people who are there or not
FIRST = 1082                                                     # person n is file FIRST + n, also of the figures
PEOPLE = range(1, 305)
LEADER = 9900                                                    # who leads, in scripts: Jack
EVENTS = 7                                                       # part of a person's file: one piece for each plan


def parts_of(b):
    """places of all parts of a pack, counted from its beginning; None = missing"""
    if b[:4] != b'Kods':
        return []
    h = S('<I', b, 4)[0]
    n, step, short, double = h & 0xffff, h >> 16 & 15, h >> 20 & 3, h >> 29 & 1
    t = S('<%d%s' % (n, 'H' if short else 'I'), b, 8)
    base = 8 + n * (2 if short else 4) * (2 if double else 1)
    return [None if x == (0xffff if short else 0xffffffff) else base + (x << step) for x in t]


def raw(b):
    """as they stand in an index: (what the numbers count in steps of, the numbers)"""
    h = S('<I', b, 4)[0]
    return h >> 16 & 15, S('<%d%s' % (h & 0xffff, 'H' if h >> 20 & 3 else 'I'), b, 8)


# piece i of a pack, b'' = not there
def piece(b, i):
    at = parts_of(b)
    if i >= len(at) or at[i] is None:
        return b''
    return b[at[i]:min([x for x in at if x is not None and x > at[i]] + [len(b)])]


def script(b):
    """the words of a script without what lies behind it, or None"""
    if b[:3] != b'EVD' or len(b) < 16:
        return None
    w = list(S('<%dI' % (len(b) // 4), b))
    if 0 < w[2] < len(w):                                        # a table of labels ends it
        return w[:w[2] + 1 + (w[w[2]] & 0xffff)]
    i = far = 3
    while i < len(w):
        op, n = w[i] & 255, w[i] >> 8 & 255 if w[i] & 255 < 0xf0 else 0
        if op == 2 and n:
            way = (w[i + 1] & 0xffffff) - ((w[i + 1] & 0x800000) << 1)
            far = max(far, i + 1 + n + way)
        i += 1 + n
        if op == 0 and i > far:
            break
    return w[:i]


# number -> script, of a pack that holds nothing else
def scripts(b):
    return {i: s for i in range(len(parts_of(b))) for s in [script(piece(b, i))] if s}


# the commands of a script: number, byte of bits, arguments
def commands(w):
    end = w[2] if 0 < w[2] < len(w) else len(w)
    i = 3
    while i < end:
        op, n = w[i] & 255, w[i] >> 8 & 255 if w[i] & 255 < 0xf0 else 0
        yield op, w[i] >> 16 & 255, w[i + 1:i + 1 + n]
        i += 1 + n


# unpacked, if it is packed (SLZ)
def opened(b):
    if b[:3] != b'SLZ':
        return b
    size = S('<I', b, 8)[0]
    return disc.unpack(b, 16, size) if b[3] else b[16:16 + size]     # 0 = lies there as it is


def letters(b):
    """(first, second byte) -> letter, from two lists on the disc"""
    found = {}
    for page, k in enumerate((10, 11)):
        d = opened(piece(b, k))
        for j in range(len(d) // 2):
            c = d[2 * j:2 * j + 2].decode('cp932', 'replace')
            c = chr(ord(c) - 0xfee0) if '\uff01' <= c <= '\uff5e' else {'\u2019': "'", '\u201d': '"', '\u201c': '"'}.get(c, c)
            found[j % 240 + 16, j // 240 | page << 6] = c
    found.update({(16 + i, 0xc0): chr(SIGNS + i) for i in range(8)})
    return found


SIGNS = 0xe000                                                   # the third set, signs of buttons: circle, cross, square, triangle, R1, R2, L1, L2; one letter each, the port writes the button of the player's hand (text_words.gd)
# letters a text file brings along, the second set: known by their picture, since each file numbers its own. Those of lines the developers left in Japanese are not here
OWN = {'cfe8fccc9528d93b35abe353450c4bd3': '\u2014', '0a56efe7777b9b67a2ebdbc4e726294a': '\u2014', 'd8978c21c2af8016dd8db87485325e38': '\u266a', '7ac000fe37bd41dbeef478b1b07adc32': '\xae', 'f8525778fc3cc67a69fee33f43e4bd00': '\u03b1',
       '9d1a2cffdb3d3143956cc6007218ff85': '\u03b2', 'cb7fc1cda8967198fe03e4ef8676ada5': '\u03b3', 'f317470e066756dd1db98cbe9c1604cc': '\u22bf', 'fa384c03352b62cf68e78e73298de09f': '\u266f'}


def own_letters(b):
    """The letters a text file brings along (Message_Start gives them to the drawer): (first, second byte) -> (letter or None, its picture of 512 bytes, its width)"""
    size, pictures, _, widths = S('<4I', b, 8)
    out = {}
    for i in range(size // 512):
        dots = b[pictures + 512 * i:pictures + 512 * i + 512]
        out[i % 240 + 16, i // 240 | 0x80] = OWN.get(hashlib.md5(dots).hexdigest()), dots, b[widths + i] if widths else 32
    return out


FIRST_PACE = 0x800                                               # time of each letter before a line says anything about it (Message_SetStyle)
USUAL_PACE = 0x300                                               # what nearly all lines say


def kept(t):
    """for each letter of a text 1, or 0 for the spaces at the ends of its lines and the empty lines at its end: those are left out"""
    lines = t.rstrip().split('\n')
    return ([k for x in lines for k in [1] * len(x.rstrip()) + [0] * (len(x) - len(x.rstrip())) + [1]][:-1] + [0] * len(t))[:len(t)]


def signed(n):
    """16 bits as a number that may be below 0"""
    return n - 0x10000 if n & 0x8000 else n


def beside(hands, lines):
    """Command 15.2 comes after the text and gives only a place for the hand for each answer (MessageCmd_ChoiceAt): how many lines each answer has. An answer goes from the line at the height of its hand to the next hand.
    hands: their heights as they stand in the command; lines: heights of the page's lines, from the first on"""
    places = [signed(y) for y in hands]
    return [sum(1 for y in lines if a <= y < b) for a, b in zip(places, places[1:] + [1 << 16])]


FIRM, LOOSE = -1, -2                                              # from here on the button does not hurry the text; it does again (15.3 with 1 and 0, MessageCmd_Fast 002f2040)
ELSEWHERE = 0xe0, 0xe1, 0xe4, 0xee, 0xf0, 0xf2, 0xf4, 0xf5, 0xf6, 0xf8      # commands in texts that are followed, here or by export_busts.py


SIZE, INKS = (0xb33, 0x1666), (0x805f696a, 0x80070c14)        # what speech and notes on paper have by themselves: the size of the letters (1000h = 32 dots), and their colours
LOW = 190, 208, 216                                               # lower edge of the last line of a page with one, two, and three or more lines; 40 from line to line


def pages(b, p, end, of):
    """What one line says: a list of pages, {who: number in the list of speakers, 0 = nobody (nobody has spoken before the first command 14.0), shut: his mouth does not move, he only thinks (bit 2 of it), text, wait: 1/60 s (-1 = until a button), key: does a button go on, and for a question choices, leave}.
    pace: only where it is not USUAL_PACE from the first letter to the last: [[letters before it, time of each letter from there on, 256 = 1/60 s, 0 = all at once], ..] (command 7; Text_Draw).
    rests: waits inside the page, [letters before it, wait, key, till]. A face ordered inside the page has the letters before it as third number, and on a page without letters the waits before it as fourth.
    A page without letters counts if it begins with the command for a new page: the name and the live picture are seen as long as it waits (Message_Start). Without a wait of its own it is over at once.
    looks: only where letters are larger, smaller or coloured (commands 3.0 and 2.0): [[letters before it, width, height (1 = 32 dots), colour], ..], 0 = as usual; low: lower edge of each line where it is not the usual one (4.0), and high: upper edge of the name's strip then (third word of 14.e).
    marks: what the scripts wait for (command 6), [waits before it, letters before it, number], and FIRM or LOOSE for command 15.3; they do not go into the texts, see text()
    lines: of a question with an answer over several lines, how many each answer has; it does not go into the texts either."""
    out, more, pace, heights, height, follow = [], 0, FIRST_PACE, {}, 0, False        # heights: (page, line of it) -> height it is written at
    while p + 1 < end:
        a, c = b[p], b[p + 1]
        words = S('<%dH' % (c >> 4), b, p + 2) if a < 16 and p + 2 + (c >> 4) * 2 <= end else ()
        p += 2 + (len(words) * 2)
        if a == 0:                                               # the choices of a question stand behind one another, each with its own end
            if more <= 0:
                break
            more -= 1
            out[-1]['text'] += '\n'
            if follow:
                out[-1]['lines'].append(1)
            continue
        if a == 15 and c & 15 == 5 or not out:
            out.append(dict(who=out[-1]['who'] if out else 0, text='', wait=-1, key=True, pace=[[0, pace]], rests=[]))
            if len(out) > 1 and out[-2].get('shut'):
                out[-1]['shut'] = True
            look, rows, placed = [0, 0, 0], {}, a == 15          # what stands on a window of its own has no page command, and its places are not those of speech
            out[-1]['looks'], out[-1]['low'], out[-1]['begun'] = [], rows, placed
        now = out[-1]
        if a >= 16:
            now['text'] += of.get((a, c), '?')
            heights.setdefault((len(out), now['text'].count('\n')), height)
        elif a == 1:
            now['text'] += ' '
        elif a in (2, 3) and c & 15 == 0 and len(words) > 1:
            if a == 2:
                look = look[:2] + [0 if words[0] | words[1] << 16 in INKS else words[0] | words[1] << 16]
            else:
                look = ([0, 0] if words[:2] == SIZE else [round(w / 4096, 3) for w in words[:2]]) + look[2:]
            now['looks'] = [x for x in now['looks'] if x[0] < len(now['text'])] + [[len(now['text']), *look]]
        elif a == 4 and len(words) > 1:
            height = signed(words[1])
            if c & 15 == 0 and placed:
                rows[now['text'].count('\n')] = height
        elif a == 6 and words:
            now.setdefault('marks', []).append([len(now['rests']), len(now['text']), words[0]])
        elif a == 15 and c & 15 == 3 and words:
            now.setdefault('marks', []).append([len(now['rests']), len(now['text']), FIRM if words[0] else LOOSE])
        elif a == 7 and words:
            pace = words[0]
            now['pace'] = [x for x in now['pace'] if x[0] < len(now['text'])] + [[len(now['text']), pace]]
        elif a == 10:
            now['text'] += '\n'
            if 'lines' in now:
                now['lines'][-1] += 1
        elif a == 14 and c & 15 == 0 and words:
            now['who'] = words[0]
            now.pop('shut', 0)
            if len(words) > 1 and words[1] & 4:
                now['shut'] = True
        elif a == 14 and c & 15 == 14 and words:
            if len(words) > 2:
                now['high'] = words[2] - (words[2] >> 15 << 16)
            now['plate'] = words                                 # who, what stands on it, height, line of the same file (MessageCmd_Plate); export_plates.py keeps those that are not simply the speaker's name
        elif a == 14 and c & 15 == 4 and len(words) > 1:
            now.setdefault('faces', []).append([*words[:2], len(now['text']), len(now['rests'])])
        elif a == 14 and c & 15 == 12 and len(words) > 1:            # picture of the eyes (MessageCmd_EyePicture)
            now.setdefault('faces', []).append([words[0], 0xc00 | words[1] & 255, len(now['text']), len(now['rests'])])
        elif a == 15 and c & 15 == 0 and words:
            now['rests'].append([len(now['text']), -1 if words[0] == 0xffff else words[0], bool(words[1] & 1), bool(words[1] & 2)])
            now['wait'], now['key'] = -1 if words[0] == 0xffff else words[0], bool(words[1] & 1)
            if words[1] & 2:
                now['till'] = True                               # the end of the voice goes on
        elif a == 15 and c & 15 == 8 and len(words) > 1:
            if words[0] == 0x1f:
                now['voice'] = words[1]
            else:
                now.setdefault('sounds', []).append(words[:2])
        elif a == 15 and c & 15 in (2, 4) and len(words) > 1:
            now['choices'], now['leave'], now['mark'] = words[1] & 0x7f, bool(words[1] & 0x80), len(now['text'])
            more = now['choices'] - 1
            follow = c & 15 == 4                                 # else the answers stand before the command
            now['lines'] = [1] if follow else beside(words[3::2], [y for (page, _), y in sorted(heights.items()) if page == len(out)])
            if words[0] not in (0, 0xffff):
                now['choice_limit'] = words[0]
            if not follow:
                now['choice_at'] = True
        elif a == 15 and c & 15 == 6 and len(words) > 1:
            now['text'] += '{%d %d}' % (words[0], words[1])
        elif a in (14, 15) and (a << 4 | c & 15) not in ELSEWHERE:
            told.note('commands in texts', '%d.%x' % (a, c & 15))
    left = []                                                    # marks of a page that is left out: they come with the next
    for x in out:
        whole, stays = x['text'], kept(x['text'])
        if x.get('lines') and whole[x['mark']:].strip():           # empty lines behind the last answer are left out with the rest
            x['lines'][-1] -= whole[x['mark']:].count('\n') - whole[x['mark']:].rstrip().count('\n')
        x['text'] = ''.join(c for c, k in zip(whole, stays) if k)
        at = lambda n: sum(stays[:n])                            # the same place in what is left
        x['pace'] = [[at(n), t] for n, t in x['pace']]
        if len(x['pace']) == 1 and x['pace'][0][1] == USUAL_PACE:
            del x['pace']
        looks = []
        for q in x['looks']:
            q = [at(q[0]), *q[1:]]
            looks = [y for y in looks if y[0] < q[0]]
            if q[0] < len(x['text']) and q[1:] != (looks[-1][1:] if looks else [0, 0, 0]):
                looks.append(q)
        x['looks'] = looks
        n = x['text'].count('\n') + 1
        usual = [LOW[min(n, 3) - 1] - 40 * (n - 1 - i) for i in range(n)]
        x['low'] = [x['low'].get(i, usual[i]) for i in range(n)]
        if x['low'] == usual or 'choices' in x:                  # answers have places of their own on the paper
            del x['low']
            x.pop('high', 0)
        if not looks:
            del x['looks']
        shows = x.pop('begun') and not x['text']
        if shows:
            if not x['rests']:
                x['wait'], x['key'] = 0, False
            x['rests'] = [[0, *q[1:]] for q in x['rests'][:-1]]
        else:
            x['rests'] = [[at(q[0]), *q[1:]] for q in x['rests'] if whole[q[0]:].strip()]
        if not x['rests']:
            del x['rests']
        if 'faces' in x:
            x['faces'] = [[*q[:2], 0, q[3]] if shows and q[3] else [*q[:2], at(q[2])] if at(q[2]) and whole[:q[2]].strip() else q[:2] for q in x['faces']]
        x['shows'] = shows or bool(x['text'])
        x['marks'] = left + [[min(q[0], len(x.get('rests', [])) + 1), at(q[1]), q[2]] for q in x.get('marks', [])]
        left = [] if x['shows'] else [[0, 0, q[2]] for q in x['marks']]
    out = [x for x in out if x.pop('shows')]
    if left and out:
        last = out[-1]
        last['marks'] += [[len(last.get('rests', [])) + 1, len(last['text']), q[2]] for q in left]
    return out


def text(b, of, marks=None, answers=None):
    """number of a line -> [speakers, pages]. A speaker is person | copy << 16, as the scripts name their actors: exactly that figure speaks (Message_Start).
    marks: a dictionary that gets, for each line that has any, [page, waits before it, letters before it, number] ..
    answers: one that gets, for each line with a question whose answers are not all of one line, {page: [lines of each answer]}"""
    if b[:4] != b'RMF1' or S('<I', b, 4)[0] < 206:
        return {}
    own, n = S('<2I', b, 12)
    of = {**of, **{k: x[0] for k, x in own_letters(b).items() if x[0]}}
    at = S('<%dI' % n, b, 24)
    real, found = sorted(x for x in at if x not in (0, 0xffffffff)) + [own], {}
    for i, o in enumerate(at):
        if o in (0, 0xffffffff):
            continue
        q = S('<I', b, o + 4)[0]
        if q <= 10:
            say = pages(b, o + 8 + 4 * q, min(x for x in real if x > o), of)
            if say:
                there = [[k, *q] for k, x in enumerate(say) for q in x.pop('marks')]
                rows = {k: x.pop('lines') for k, x in enumerate(say) if 'lines' in x}
                rows = {k: v for k, v in rows.items() if max(v) > 1}
                if rows and answers is not None:
                    answers[i] = rows
                if there and marks is not None:
                    marks[i] = there
                found[i] = [[a | c << 16 for a, c in (S('<2H', b, o + 8 + 4 * j) for j in range(q))], say]
    return found


def body(d, n):
    """The shape of a person in the first clothes there are, see body_of."""
    return body_of(next((b for b in (d.person(n, 0, i) for i in range(8)) if b), b''))


def body_of(figure):
    """The body in the file of a figure (its bytes): dict(kind 0 box or 1 round, x, z the middle beside him, radius, wide, deep, high; talk: distance, lowest, highest, x, z), or None"""
    values, model, shapes = (opened(piece(figure, k)) for k in range(3))
    if values[:4] != b'RCAD':
        return None
    out = dict(talk=S('<5h', values, 0x92), feet=[values[8] >> 4 & 1, values[0xb] >> 3 & 7, values[0xb] >> 6 & 1])      # makes steps, kind of shoe, silent
    if shapes[:3] != b'RTA' or not model:
        return out
    ns = next((R.nodes(model, o) for o, t, _ in R.chunks(model) if t == 'FSS'), [])
    name = lambda b: b.split(b'\0')[0]
    many, names, first = S('<H', shapes, 18)[0], *S('<II', shapes, 24)
    for i in range(many):
        e = 0x40 + 32 * i
        called, shape = S('<HH', shapes, e + 12)
        if not shapes[e + 8] & 0x10 or shape == 0xffff or name(shapes[16 + names + 20 * called + 4:][:16]) != b'MoveAtr':
            continue
        for q in range(16 + first + 32 * shape, len(shapes) - 31, 32):
            size, kind, middle = S('<3f', shapes, q), shapes[q + 12], S('<4f', shapes, q + 16)
            if kind & 15 < 2:
                node = next((w for x, (w, _) in zip(ns, R.world(ns)) if x['name'] == 'MoveAtr'), None)
                out.update(kind=kind & 15, x=int(middle[0]), z=int(middle[2]), wide=size[0], deep=size[2])
                if kind & 15:
                    out.update(radius=middle[3], high=middle[3] + abs((node[1][3] if node is not None else 0) + middle[1]))
                else:
                    out.update(radius=4 + (size[0] ** 2 + size[2] ** 2) ** 0.5, high=2 * size[1])
                return out
            if kind & 0x20:
                break
    return out


CLOTHES = 64      # numbers of clothes that are tried; Jack has up to 43


def head(job):
    """[(figure and clothes, what its head, its eyes and its face can do)] of one person: his first figure, and of the other clothes those that differ from it ({} = no head that turns)"""
    i, n, file, iso, folder = job
    d = Image(iso, folder)
    d.index = opened(piece(d.list, 2 + i))
    all_ = [head_of(b) for b in (d.person(n, 0, k, file) for k in range(CLOTHES)) if b] or [None]      # in the order of the folders in data/persons
    return [(str(file), all_[0])] * (all_[0] is not None) + [('%d_%d' % (file, k), x or {}) for k, x in enumerate(all_) if x != all_[0]]


def head_of(figure):
    """the values of one figure (piece RCAD; fields.md 5c), or None"""
    v = opened(piece(figure, 0))
    if v[:4] != b'RCAD' or not v[9] & 0x10:
        return None
    bits = S('<H', v, 10)[0]
    up, down, side = S('<3f', v, 0x80)
    out = dict(neck=S('<%df' % (bits >> 1 & 7), v, 0x64), about_z=bits >> 4 & 1, up=up, down=down, side=side, eyes=bits & 1, face=[], pause=0, more=0)
    f = S('<I', v, 0x14)[0]
    if v[9] & 0x80 and f:
        out['pause'], out['more'], many = S('<HHi', v, f)
        for at in S('<%di' % many, v, f + 8):                     # an expression: bits (4 blinks, 5 may talk), how far the lids close, shapes with their strength
            a = f + at
            out['face'].append([v[a], v[a + 1], [[v[a + 4 + 4 * k], v[a + 5 + 4 * k]] for k in range(v[a + 3])]])
    return out


# the image of the disc and the list of what belongs to whom
class Image:
    # folder: the unpacked disc, for the places of the files
    def __init__(self, iso, folder):
        self.f, self.at = open(iso, 'rb'), disc.sectors(folder)
        self.list = self.read(5, 0, self.at[5][1] * SECTOR)
        self.index = opened(piece(self.list, 2))

    # size bytes of a file, from this sector of it on
    def read(self, number, sector, size):
        self.f.seek((self.at[number][0] + sector) * SECTOR)
        return self.f.read(size)

    def person(self, n, part, i, file=None):
        """piece i of a part of a person's file (PersonFile_Where), unpacked; b'' = there is none"""
        try:
            head, table = piece(self.index, n * 10), piece(self.index, n * 10 + 1 + part)
            if not head or not table:
                return b''
            (step, starts), (small, places) = raw(head), raw(table)
            if i + 1 >= len(places) or places[i] == 0xffff or part >= len(starts) or starts[part] == 0xffff:
                return b''
            size = places[i + 1] - places[i] << small
            if size <= 0:
                return b''
            return opened(self.read(file or FIRST + n, (starts[part] << step) // SECTOR + (places[i] << small) // SECTOR, size))
        except (IndexError, struct.error):
            return b''


# plans, scripts, texts and sets of movements of one person
def person(job):
    n, iso, folder, out, plans = job
    d = Image(iso, folder)
    of = letters(d.read(LETTERS, 0, d.at[LETTERS][1] * SECTOR))
    found, wanted = {}, set()
    for plan in range(1, 64):
        b = d.person(n, EVENTS, plan)
        if not b:
            continue
        own = {4: scripts(piece(b, 0)), 2: scripts(piece(b, 2))}
        for kind, i in ((13, 4), (12, 5)):
            s = script(piece(b, i))
            if s:
                own[kind] = {0: s}
        found[plan] = own
        own['text'] = text(opened(piece(b, 1)), of)
        for s in list(own[4].values()) + list(own[2].values()):
            for op, bits, a in commands(s):
                if op == 0x20 and not bits & 1 and a:             # orders sets of movements for himself
                    k = 1 + (a[0] & 1) + (a[0] >> 1 & 1)
                    for place in range(8):
                        if a[0] >> 2 + place & 1 and k < len(a):
                            wanted.add((a[k] >> 10 & 63, a[k] & 0x3ff))       # part of his file and piece of it
                            k += 1
    for s in plans.values():
        for op, bits, a in commands(s):
            if op == 0xc4 and not bits & 1 and len(a) > 1:
                wanted |= {({0: 1, 1: 2, 3: 5}[place], x) for place, x in ((0, a[0] & 0xffff), (1, a[0] >> 16), (3, a[1] & 0xffff)) if x not in (0, 0xffff)}
    if found:
        json.dump(found, open('%s/scripts/people/%d.json' % (out, n), 'w'), separators=(',', ':'))
    sets = 0
    if n == 1:
        wanted |= {(2, 1), (2, 3)}                                # the start scripts of the rooms give him these: opening doors
    for part, x in wanted:
        b, moves = d.person(n, part, x), {}
        for i in range(0, len(parts_of(b)), 2):
            m = motion(piece(b, i)) if piece(b, i) else None
            if m:
                moves[i // 2] = m
        if moves:
            sets += 1
            json.dump(moves, open('%s/moves/%d_%d_%d.json' % (out, FIRST + n, part, x), 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    return len(found), sets, len(wanted), n, body(d, n), sum(len(x['text']) for x in found.values())


RANGES = (1, 304, FIRST), (1001, 1176, 386), (2001, 2250, -438), (3001, 3186, -1190), (4001, 4299, -2004)


# runs head() for everybody in all five ranges
def pool_heads(iso, folder):
    with ProcessPoolExecutor(told.WORKERS) as pool:
        return [x for all_ in pool.map(head, [(i, who - i * 1000, who + base, iso, folder) for i, (first, last, base) in enumerate(RANGES) for who in range(first, last + 1)], chunksize=16) for x in all_]


def number(who):
    """the number of a person's files among those of this tool: five ranges (PersonFile_Find), a list of its own for each"""
    who &= 0xffff
    for i, (first, last, base) in enumerate(RANGES):
        if first <= who <= last:
            return i, who - i * 1000, who + base


def cast(job):
    """the sets of movements a scene orders for its people"""
    who, sets, iso, folder, out = job
    d, (i, n, file), made = Image(iso, folder), number(who), 0
    d.index = opened(piece(d.list, 2 + i))
    for part, x in sets:
        name, moves = '%s/moves/%d_%d_%d.json' % (out, file, part, x), {}
        b = d.person(n, part, x, file)
        for k in range(0, len(parts_of(b)), 2):
            m = motion(piece(b, k)) if piece(b, k) else None
            if m:
                moves[k // 2] = m
        if moves:
            made += 1
            json.dump(moves, open(name, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    return made, len(sets), who


def ordered(words):
    """{person: sets of movements} of the commands 20 that name somebody"""
    found = {}
    for op, bits, a in commands(words):
        if a and a[0] & 0xffff == LEADER:
            a = [1] + a[1:]
        if op == 0x20 and bits & 1 and bits >> 6 < 2 and len(a) > 1 and number(a[0]):
            k = 2 + (a[1] & 1) + (a[1] >> 1 & 1)
            for place in range(8):
                if a[1] >> 2 + place & 1 and k < len(a):
                    found.setdefault(a[0] & 0xffff, set()).add((a[k] >> 10 & 63, a[k] & 0x3ff))
                    k += 1
    return found


def figures(iso, folder, out):
    """the numbers of everybody's figures: outfits mostly have odd ones only, the folders of data/persons are counted through"""
    d, found, odd = Image(iso, folder), {}, []
    there = {}
    for x in os.listdir(out + '/persons'):
        file, _, k = x.partition('_')
        if file.isdigit() and (not k or k.isdigit()):
            there.setdefault(int(file), []).append(int(k or 0))
    for i, (first, last, base) in enumerate(RANGES):
        d.index = opened(piece(d.list, 2 + i))
        for who in range(first, last + 1):
            n, file = who - i * 1000, who + base
            table = piece(d.index, n * 10 + 1)
            have = [k for k in range(len(parts_of(table))) if d.person(n, 0, k, file)] if table[:4] == b'Kods' else []
            folders = sorted(there.get(file, []))
            if not have or not folders:
                continue
            if len(have) != len(folders):
                odd.append((who, have, folders))
            found[who] = {k: str(file) + ('_%d' % f if f else '') for k, f in (zip(have, folders) if len(have) == len(folders) else [(have[f], f) for f in folders if f < len(have)])}
    json.dump(found, open(out + '/scripts/figures.json', 'w'), separators=(',', ':'))
    print('%d people with %d figures%s' % (len(found), sum(map(len, found.values())), ', not all there: %s' % odd if odd else ''))


# the scripts of one room; how many there are
def room(job):
    name, folder, out = job
    p = next(iter(glob.glob('%s/kods/%04d_*/0001_*kods/_raw.bin' % (folder, file_of(int(name, 16))))), None)
    found = scripts(open(p, 'rb').read()) if p else {}
    if found:
        json.dump(found, open('%s/scripts/rooms/%s.json' % (out, name), 'w'), separators=(',', ':'))
    return len(found)


def scene(job):
    """OUT/scripts/scenes/N.json: {script: {"": its words, "text": its lines}}. Scene N lies at the sector that list 0 of file 5 names; piece N.0 is the script, N.1 its text"""
    n, iso, folder, out = job
    d = Image(iso, folder)
    t = piece(d.list, 0)
    at = S('<%dI' % S('<H', t, 4)[0], t, 8)
    if n + 1 < len(at) and at[n] == at[n + 1] or at[n] >= d.at[SCENES][1]:                  # scenes without anything share the place of the next one
        return n, 0, 0
    of = letters(d.read(LETTERS, 0, d.at[LETTERS][1] * SECTOR))
    end = min([x for x in at if x > at[n]] + [d.at[SCENES][1]])
    b, found = opened(d.read(SCENES, at[n], (end - at[n]) * SECTOR)), {}
    for i in range(len(parts_of(b))):
        p = opened(piece(b, i))
        w = script(piece(p, 0)) if p else None
        if w:
            found[i] = {'': w, 'text': text(opened(piece(p, 1)), of)}
    if found:
        json.dump(found, open('%s/scripts/scenes/%d.json' % (out, n), 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    return n, len(found), sum(len(x['text']) for x in found.values())


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--disc', default=os.environ.get('RADIATA_DISC', ''))
    a.add_argument('--iso', default=os.environ.get('RADIATA_ISO', ''))
    a.add_argument('--out', default=HERE + '/data')
    a.add_argument('--nights', action='store_true', help='only plans, nights, groups and jobs')
    a = a.parse_args()
    for x in ('scripts/people', 'scripts/rooms', 'scripts/scenes', 'moves'):
        os.makedirs('%s/%s' % (a.out, x), exist_ok=True)
    d = Image(a.iso, a.disc)
    step, places = raw(piece(d.list, 7))
    plans = {}
    for n in PEOPLE:
        size = places[n + 1] - places[n] << step
        found = scripts(d.read(PLANS, places[n] << step >> 11, size)) if size > 0 else {}
        if found:
            plans[n] = found
    json.dump(plans, open(a.out + '/scripts/plans.json', 'w'), separators=(',', ':'))
    size = d.at[NIGHT][1] * SECTOR
    b = opened(d.read(NIGHT, 0, size))
    nights = {i: script(piece(b, i)) for i in range(len(parts_of(b)))}
    json.dump({i: s for i, s in nights.items() if s}, open(a.out + '/scripts/nights.json', 'w'), separators=(',', ':'))
    b, groups, at = opened(d.read(GROUPS, 0, d.at[GROUPS][1] * SECTOR)), [], 12
    for i in range(S('<I', b, 8)[0]):
        number_, shuffled, kind, many, first = S('<HBBHH', b, at)
        groups.append([number_, shuffled & 1, kind, first, list(S('<%dH' % many, b, at + 8))])
        at += 8 + (many + 1 & ~1) * 2
    json.dump(groups, open(a.out + '/scripts/groups.json', 'w'), separators=(',', ':'))
    print('%d scripts of the night, %d groups of flags' % (sum(bool(s) for s in nights.values()), len(groups)))
    b = opened(d.read(LETTERS, 0, d.at[LETTERS][1] * SECTOR))
    said = text(opened(d.read(MENUS, 0, 4096)), letters(b))                     # the jobs of the guild, four lines each: name, client, pay, what it is about
    jobs = {n + 1: [said[4 * n + i][1][0]['text'] if 4 * n + i in said else '' for i in range(4)] for n in range(50) if 4 * n in said}
    json.dump(jobs, open(a.out + '/scripts/jobs.json', 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    print('%d jobs' % len(jobs))
    figures(a.iso, a.disc, a.out)
    if a.nights:
        raise SystemExit
    with ProcessPoolExecutor(told.WORKERS) as pool:
        own = list(told.spread(pool, person, [(n, a.iso, a.disc, a.out, plans.get(n, {})) for n in PEOPLE], chunksize=8))
        rooms = list(told.spread(pool, room, [('%x' % x, a.disc, a.out) for x in rooms_of_disc], chunksize=16))
        acts = list(told.spread(pool, scene, [(n, a.iso, a.disc, a.out) for n in range(S('<H', piece(d.list, 0), 4)[0])], chunksize=8))
        roles = {}
        for f in glob.glob(a.out + '/scripts/scenes/*.json') + glob.glob(a.out + '/scripts/rooms/*.json'):
            for s in json.load(open(f, encoding='utf8')).values():
                for who, sets in ordered(s[''] if isinstance(s, dict) else s).items():
                    roles.setdefault(who, set()).update(sets)
        played = list(pool.map(cast, [(who, sorted(sets), a.iso, a.disc, a.out) for who, sets in roles.items()], chunksize=4))
    heads = dict(pool_heads(a.iso, a.disc))
    json.dump(heads, open(a.out + '/scripts/heads.json', 'w'), separators=(',', ':'))
    print('%d heads that turn, %d faces' % (len(heads), sum(bool(x.get('face')) for x in heads.values())))
    print('%d people in scenes, %d of %d sets of movements for them' % (len(played), sum(x[0] for x in played), sum(x[1] for x in played)))
    print('%d scenes, %d scripts, %d lines' % (sum(x[1] > 0 for x in acts), sum(x[1] for x in acts), sum(x[2] for x in acts)))
    json.dump({x[3]: x[4] for x in own if x[4]}, open(a.out + '/scripts/bodies.json', 'w'), separators=(',', ':'))
    print('%d lines said, %d bodies' % (sum(x[5] for x in own), sum(x[4] is not None for x in own)))
    print('%d people with %d plans; %d with scripts of their own for %d plans, %d of %d further sets of movements; %d scripts of %d rooms' % (
        len(plans), sum(map(len, plans.values())), sum(x[0] > 0 for x in own), sum(x[0] for x in own), sum(x[1] for x in own), sum(x[2] for x in own), sum(rooms), sum(x > 0 for x in rooms)))
    told.tell()
