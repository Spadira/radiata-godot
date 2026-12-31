"""coverage.py [--decomp FOLDER] [--check]
What of the numbers in the original's scripts this port acts on. Takes every form that occurs on the disc from docs/script-forms.csv and docs/fight-forms.csv of radiata-decomp (they say how often), looks for the
case of that number in the `match` of the function that has to answer it, and writes the tables between the two marks in docs/coverage.md.
A case that is there says only that the number is known; what of it is passed over stands in NOTES below, found by reading. --check: writes nothing, exit 1 if a number that is used
has neither a case nor a note. Needs nothing of the disc."""
import argparse, collections, csv, os, re, sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORT = HERE + '/godot/port/'
BEGIN, END = '<!-- made by tools/coverage.py: begin -->', '<!-- made by tools/coverage.py: end -->'

# what is asked -> functions that answer it, (file of godot/port, function)
ANSWERS = {'command': [('scripts', '_do'), ('people', 'command'), ('scene_show', 'command'), ('layers', 'command'), ('fight_scene', 'command'), ('film', 'command'), ('title_stage', 'command')],
           'condition': [('scripts', '_asks')], 'wait': [('scripts', '_goes_on')],
           'actor value asked': [('people', 'value'), ('fight_scene', 'value'), ('film', 'value')],
           'actor value set': [('people', 'set_value'), ('fight_scene', 'set_value')],
           'state change': [('brain', '_do')], 'battle order': [('brain', '_do')], 'battle question': [('brain', '_answer')], 'battle search': [('brain', '_search')]}
# kinds whose forms begin with a decimal number; all others are hexadecimal
DECIMAL = 'battle question', 'battle search'
# kinds in which every form is a number of its own although the second list adds bits behind it, as "& 10000": those are read by hand
FIGHTS = 'state change', 'battle order', 'battle question', 'battle search'
# lists that are asked beside the cases: values of somebody that are kept as in the original's record
LISTS = {'actor value asked': [('records', 'NUMBERS')], 'actor value set': [('records', 'NUMBERS')]}
# kind -> its heading and the function of the original
TITLES = {'command': ('Commands', 'Script_Run (002c5990) with the table of the functions Cmd.. at 0037fef0'), 'condition': ('Conditions', 'Script_Condition (002ca180)'), 'wait': ('Waits', 'Wait_GoesOn (002f36f0)'),
          'actor value asked': ('Values of somebody, asked', 'the functions ActorValue_.., one for each number'), 'actor value set': ('Values of somebody, set', 'the same functions'),
          'state change': ('Battle scripts: changes of the state', 'BattleScript_Run (203d8e60)'), 'battle order': ('Battle scripts: orders', 'BattleScript_Run (203d8e60)'),
          'battle question': ('Battle scripts: questions', 'BattleScript_Answer (203db010)'), 'battle search': ('Battle scripts: ways to look for somebody', 'BattleScript_Answer (203db010), questions that search')}
# (what is asked, number) -> (state, note). A number in brackets is a point of docs/differences.md
NOTES = {
    ('command', 0x1e): ('quiet', 'loads a bundle of files; here all are there at once'),
    ('command', 0x22): ('part', 'bit 1, rests while he is out of the picture: 3 uses, only saves work (311)'),
    ('command', 0x2c): ('quiet', 'nothing to be seen of it'),
    ('command', 0x2e): ('quiet', 'nothing to be seen of it'),
    ('command', 0x30): ('done', 'bit 17 of the word would be a smooth curve, but the original lets it through nowhere: a straight line there too (310)'),
    ('command', 0x31): ('part', 'turning speed and "does not walk while more than this is left to turn": 389 uses, all give the leader the values he has anyway'),
    ('command', 0x37): ('elsewhere', 'trails and feet beside movements: film.gd, missiles.gd, lasting.gd (85); the flat patch is never ordered'),
    ('command', 0x3a): ('elsewhere', 'ties missiles and figures of films to each other: only in scripts beside movements (film.gd, tools/export_missiles.py)'),
    ('command', 0x41): ('quiet', 'people of the plan come in; here they are there at once'),
    ('command', 0x47): ('done', 'bits 4 and 5, shadows of the lamps off: the three uses name no lamp, nothing happens there either (309)'),
    ('command', 0x4f): ('elsewhere', 'walls before the camera in fights: walls.gd takes them from data/battle/walls.json (119)'),
    ('command', 0x67): ('done', 'kind 2, picture that grows through a mask: the one use, in room 81, only tells it that the new room is there (312)'),
    ('command', 0x8e): ('quiet', 'text of the developers on the screen; no place found where the game shows it'),
    ('command', 0x8f): ('quiet', 'the same'),
    ('command', 0xc3): ('quiet', 'how he takes being spoken to; people.gd asks it for those of a scene'),
    ('command', 0xd1): ('elsewhere', 'size of a part, only in scripts beside movements of fights and films'),
    ('command', 0xf0): ('done', 'a label: nothing to do when it is reached'),
    ('condition', 0x12): ('elsewhere', 'height above the ground: only in scripts of missiles and spells'),
    ('condition', 0x13): ('elsewhere', 'hits landed: the same'),
    ('actor value asked', 8): ('elsewhere', 'way walked: only thrown things that turn back (6 uses)'),
    ('actor value asked', 0x2c): ('quiet', 'always 0 in the original too'),
    ('actor value asked', 0x32): ('elsewhere', 'target: only in scripts of attacks'),
    ('actor value asked', 0x33): ('elsewhere', 'time of the big spell: only in scripts of attacks'),
    ('actor value asked', 0x35): ('elsewhere', 'movement that waits: the same'),
    ('actor value asked', 0x36): ('elsewhere', 'level of the spell: the same (missile_names.gd)'),
    ('actor value asked', 0x37): ('elsewhere', 'whose missile it is: the same'),
    ('actor value asked', 0x39): ('elsewhere', 'thing he is using: only in scripts of attacks'),
    ('actor value asked', 0x3a): ('elsewhere', 'row of throwing: only when friends throw each other (film.gd)'),
    ('actor value asked', 0x3b): ('elsewhere', 'was thrown down: only in scripts of attacks'),
    ('actor value asked', 0x41): ('quiet', 'not on the list of the scene: always 0 here, and scripts of those stand still, so nobody asks'),
    ('actor value asked', 0x42): ('elsewhere', 'what was stolen from him: for the call of who lost it (148)'),
}
# values the port keeps as they are written and gives back (people.gd `_book`): spoken to, kicked, what he does now, the free numbers and so on
KEPT = 8, 0xf, 0x10, 0x11, 0x12, 0x1d, 0x1e, 0x22, 0x23, 0x2d, 0x2e, 0x2f, 0x30, 0x4a
STATES = {'done': 'has a case', 'part': 'has a case, passes over:', 'skipped': '**skipped:**', 'quiet': 'nothing to do:', 'elsewhere': 'elsewhere:', 'kept': 'kept as written'}


def cases(file, function):
    """number -> line of its case, of the outermost `match` in this function"""
    out, inside, deep = {}, False, None
    for n, line in enumerate(open(PORT + file + '.gd', encoding='utf8'), 1):
        if re.match(r'(static )?func ', line):
            inside, deep = re.match(r'(?:static )?func (\w+)', line)[1] == function, None
        if not inside:
            continue
        tabs = len(line) - len(line.lstrip('\t'))
        if deep is None:
            if re.match(r'\t+match ', line):
                deep = tabs + 1
        elif tabs == deep and re.match(r'(0x[0-9a-f]+|\d+)( *, *(0x[0-9a-f]+|\d+))* *(when .*)?:', line.strip()):
            for x in re.findall(r'0x[0-9a-f]+|\d+', line.strip().split(':')[0].split(' when ')[0]):
                out.setdefault(int(x, 0), n)
        elif line.strip() and tabs < deep - 1:
            deep = None                                        # that match is over, a second one of the function counts as well
    return out


def listed(file, name):
    """number -> line, of a constant that is a list or a dictionary of numbers"""
    out, inside = {}, False
    for n, line in enumerate(open(PORT + file + '.gd', encoding='utf8'), 1):
        begins = re.match(r'const %s :?= *[\[{]' % name, line)
        inside = inside or bool(begins)
        if inside:
            code = (line[begins.end():] if begins else line).split('#')[0]
            for x in re.findall(r'(?:^|[,{\[\s])(0x[0-9a-f]+|\d+)(?= *[:,\]])', code):
                out.setdefault(int(x, 0), n)
            if re.search(r'[\]}]\s*$', code.rstrip()) and (code.strip() in ']}' or begins):
                break
    return out


def number(form, base=16):
    """the number a form begins with; -1 = it begins with none (bits of another number, read by hand)"""
    m = re.match(r'(not )?([0-9a-f]+)', form)
    return int(m[2], base) if m else -1


# counts the forms of all commands, looks for each in the port, and writes the tables into docs/coverage.md; with --check it only prints. Gives how many have neither a case nor a note
def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--decomp', default=os.environ.get('RADIATA_DECOMP', HERE + '/../radiata-decomp'))
    a.add_argument('--check', action='store_true')
    a = a.parse_args()
    used = {k: collections.defaultdict(lambda: [0, 0, 0, collections.Counter()]) for k in ANSWERS}      # number -> uses, forms used, forms there are, names
    rows = [r for name in ('script-forms', 'fight-forms') for r in csv.DictReader(open('%s/docs/%s.csv' % (a.decomp, name), encoding='utf8')) if (r['kind'] in FIGHTS) == (name == 'fight-forms')]
    for r in rows:
        n = number(r['form'], 10 if r['kind'] in DECIMAL else 16) if r['kind'] in used else -1
        if n >= 0:
            x, uses = used[r['kind']][n], int(r['uses'] or 0)
            x[0] += uses
            x[1] += uses > 0
            x[2] += 1
            x[3][r['name']] += uses + 1
    missing, tables = 0, []
    for kind, rows in used.items():
        known = [(f, cases(f, g)) for f, g in ANSWERS[kind]] + [(f, listed(f, g)) for f, g in LISTS.get(kind, [])]
        title, original = TITLES[kind]
        never = sorted(n for n, x in rows.items() if not x[0])
        lines = ['', '### ' + title, '', 'Original: %s.' % original, '', '| number | name | forms used | uses | port | state |', '| --- | --- | --- | --- | --- | --- |']
        for n, (uses, forms, _, names) in sorted(rows.items()):
            if not uses:
                continue
            at = ['%s:%d' % (f, c[n]) for f, c in known if n in c]
            state, note = NOTES.get((kind, n), ('done' if at else 'kept' if 'value' in kind and n in KEPT else '', ''))
            if not state:
                missing += 1
                print('%s %x (%s), %d uses: no case and no note' % (kind, n, names.most_common(1)[0][0], uses))
                state, note = 'skipped', 'not looked at yet'
            lines.append('| %x | %s | %d | %d | %s | %s |' % (n, names.most_common(1)[0][0].replace('|', '/'), forms, uses, ', '.join(at) or '-', (STATES[state] + ' ' + note).strip()))
        if never:
            lines += ['', 'Never used on the disc: %s.' % ', '.join('%x' % n for n in never)]
        tables += lines
    if not a.check:
        path = HERE + '/docs/coverage.md'
        text = open(path, encoding='utf8').read()
        text = text[:text.index(BEGIN) + len(BEGIN)] + '\n' + '\n'.join(tables) + '\n\n' + text[text.index(END):]
        open(path, 'w', encoding='utf8', newline='\n').write(text)
        print('docs/coverage.md written, %d numbers without a case or a note' % missing)
    return missing


if __name__ == '__main__':
    sys.exit(1 if main() else 0)
