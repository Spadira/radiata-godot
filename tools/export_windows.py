"""export_windows.py -> data/scripts/windows.json: the words of the windows of the story by number: "Obtained", "added to Friend List", the lines about money and things given.
Needs RADIATA_ISO, and radiata-decomp beside this folder (RADIATA_DECOMP)."""
import json, os, re
import export_menu as M

if __name__ == '__main__':
    import told
    told.no_options()
    disc = M.T.disc.Disc(os.environ['RADIATA_ISO'])
    letters = M.T.Letters(disc)
    d = next(d for name, d in M.T.texts(disc, M.MENUS, letters) if name == '17/0')
    said = [re.sub(r'\{[^}]*\}', '', l[2]) if l else '' for l in M.T.Texts(d, letters).lines]
    path = os.path.normpath(os.path.join(M.HERE, '..', 'data', 'scripts', 'windows.json'))
    json.dump(said, open(path, 'w', encoding='utf8', newline='\n'), ensure_ascii=False, separators=(',', ':'))
    print(path, len(said))
