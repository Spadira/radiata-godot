"""export_link_figures.py -- the helper figures of the links: the arrow (108a hex), the wave of power (108d) and the whirl (108e).
No movement sends them, so export_missiles.py does not meet them: Fighter_CreateHelper makes them for the Line, Wide, Arrow and
Square Link. Writes data/battle/link_figures.json (figure -> as in missiles.json) and data/battle/mark_F.json for the file F of
each (how its parts are coloured, as in missile_marks.json), with the movements data/moves/F_5_1.json.
Needs RADIATA_DISC and RADIATA_ISO, as export_missiles.py."""
import json
import os

import export_missiles as M

FIGURES = 0x108a, 0x108d, 0x108e


# the three figures, by the reader of export_missiles.py
def main():
    figures, marks, odd = M.figures_of(set(FIGURES), os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    with open(os.path.join(M.DATA, 'battle', 'link_figures.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(figures, f, ensure_ascii=False, separators=(',', ':'))
    for file, mark in marks.items():
        with open(os.path.join(M.DATA, 'battle', 'mark_%s.json' % file), 'w', encoding='utf8', newline='\n') as f:
            json.dump(mark, f, ensure_ascii=False, separators=(',', ':'))
    print('%d figures, files %s, %d rows that fit no pattern' % (len(figures), sorted(marks), odd))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
