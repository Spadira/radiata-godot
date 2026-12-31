"""export_text_marks.py [--out FOLDER] -> data/scripts/text_marks.json: marks inside the texts that scripts wait for (text command 6, MessageCmd_Note; wait 4 with a number).
"FILE:SCRIPT" of a scene, "pWHO:PLAN" of a person's own texts, "rROOM" (hexadecimal) of a room; for creatures and guards PLAN is their set of behaviour -> line -> [[page, waits of that page before it, letters before it, number], ..]
OUT/text_firm.json: the same shape, for the places from which on the button does not hurry a text (1) and does again (0) (text command 15.3, MessageCmd_Fast).
OUT/text_answers.json: the same names and lines -> page -> how many lines each answer has, for questions with an answer over several lines (text command 15.4, Message_MakeChoices).
--firm and --answers write only that file. Pages, waits and letters are counted as in the texts of export_people.py, which do not hold the marks. Needs RADIATA_DISC and RADIATA_ISO."""
import argparse, glob, json, os
from concurrent.futures import ProcessPoolExecutor
import export_people as P
import export_wild as W
from export_people import S, opened, parts_of, piece
import told

ANSWERS = -100                                           # in place of a mark's number: how many lines the answers of a page have


def marks(b, of):
    """line -> marks, of a piece of texts"""
    found = {}
    P.text(b, of, found, answers := {})
    for line, pages in answers.items():
        found.setdefault(line, []).extend([page, 0, 0, ANSWERS, lines] for page, lines in pages.items())
    return found


def begin(iso, folder):
    """the disc and its letters"""
    d = P.Image(iso, folder)
    return d, P.letters(d.read(P.LETTERS, 0, d.at[P.LETTERS][1] * P.SECTOR))


def scene(job):
    """all scripts of one scene file"""
    n, iso, folder = job
    d, of = begin(iso, folder)
    t = piece(d.list, 0)
    at = S('<%dI' % S('<H', t, 4)[0], t, 8)
    end = min([x for x in at if x > at[n]] + [d.at[P.SCENES][1]])
    b, found = opened(d.read(P.SCENES, at[n], (end - at[n]) * P.SECTOR)), {}
    for i in range(len(parts_of(b))):
        p = opened(piece(b, i))
        if p:
            found['%d:%d' % (n, i)] = marks(opened(piece(p, 1)), of)
    return found


def person(job):
    """what somebody says by himself, by plan of the day or set of behaviour"""
    n, iso, folder = job
    d, of = begin(iso, folder)
    if n >= 1000:
        d = W.Wild(iso, folder, n)
    return {'p%d:%d' % (n, plan): marks(opened(piece(b, 1)), of) for plan in range(int(n < 1000), 64) for b in [d.person(d.n if n >= 1000 else n, P.EVENTS, plan)] if b}


def room(job):
    """what the scripts of one room say"""
    number, iso, folder = job
    d, of = begin(iso, folder)
    n = P.file_of(number)
    if n not in d.at:
        return {}
    try:
        b = opened(piece(opened(d.read(n, 0, d.at[n][1] * P.SECTOR)), 6))
    except Exception:                                    # a room that is only a stub
        return {}
    return {'r%x' % number: marks(b, of)}


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=P.HERE + '/data/scripts')
    a.add_argument('--firm', action='store_true', help='write only text_firm.json')
    a.add_argument('--answers', action='store_true', help='write only text_answers.json')
    a = a.parse_args()
    disc = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    files = sorted(int(os.path.basename(f)[:-5]) for f in glob.glob(P.HERE + '/data/scripts/scenes/*.json'))
    out = {}
    with ProcessPoolExecutor(told.WORKERS) as pool:
        for work, some in (scene, files), (person, [*P.PEOPLE, *(n for first, last, _ in W.RANGES for n in range(first, last + 1))]), (room, P.rooms_of_disc):
            for found in pool.map(work, [(n, *disc) for n in some], chunksize=8):
                out.update({k: v for k, v in found.items() if v})
    rows = {k: {i: {q[0]: q[4] for q in m if q[3] == ANSWERS} for i, m in v.items() if any(q[3] == ANSWERS for q in m)} for k, v in out.items()}
    rows = {k: v for k, v in rows.items() if v}
    if not a.firm:
        json.dump(rows, open(a.out + '/text_answers.json', 'w', newline='\n'), separators=(',', ':'))
        print('%d questions with an answer over several lines' % sum(map(len, rows.values())))
    if a.answers:
        raise SystemExit
    out = {k: {i: [q for q in m if q[3] != ANSWERS] for i, m in v.items()} for k, v in out.items()}
    firm = {k: {i: [[*q[:3], int(q[3] == P.FIRM)] for q in m if q[3] < 0] for i, m in v.items() if any(q[3] < 0 for q in m)} for k, v in out.items()}
    firm = {k: v for k, v in firm.items() if v}
    json.dump(firm, open(a.out + '/text_firm.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d lines that cannot be hurried' % sum(map(len, firm.values())))
    out = {k: {i: [q for q in m if q[3] >= 0] for i, m in v.items() if any(q[3] >= 0 for q in m)} for k, v in out.items()}
    out = {k: v for k, v in out.items() if v}
    if a.firm:
        raise SystemExit
    json.dump(out, open(a.out + '/text_marks.json', 'w', newline='\n'), separators=(',', ':'))
    print('%d scripts, %d lines, %d marks' % (len(out), sum(map(len, out.values())), sum(len(m) for v in out.values() for m in v.values())))
