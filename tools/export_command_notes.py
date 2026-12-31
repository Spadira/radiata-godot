"""export_command_notes.py -- the short line with which the menu in a fight explains a command: data/battle/command_notes.json
number of the command -> what is said of it (text file 26 of the page, piece 7 of the pack of fights; the long texts of command_names.json belong to the pause menu)
Needs RADIATA_ISO, and radiata-decomp beside this folder (RADIATA_DECOMP)."""
import json, os
import export_menu as M                                                         # finds the tools of radiata-decomp
import texts as T


# writes the file, see above
def main():
    disc = T.disc.Disc(os.environ['RADIATA_ISO'])
    letters = T.Letters(disc)
    said = [M.lines(d, letters) for name, d in T.texts(disc, M.FIGHT, letters) if name == '207/7'][0]
    out = {i: s for i, s in enumerate(said) if s}
    path = os.path.normpath(os.path.join(M.HERE, '..', 'data', 'battle', 'command_notes.json'))
    with open(path, 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    print(path, len(out))


if __name__ == '__main__':
    import told
    told.no_options()
    main()
