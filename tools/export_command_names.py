"""export_command_names.py -- what the menu in a fight says of the leader's commands: data/battle/command_names.json
number of the command -> [name, what is said of it]
Needs RADIATA_ISO, and radiata-decomp beside this folder (RADIATA_DECOMP)."""
import json, os
import export_menu as M                                                         # finds the tools of radiata-decomp
import texts as T


# finds both lists by what stands in them and writes the file
def main():
    disc = T.disc.Disc(os.environ['RADIATA_ISO'])
    letters = T.Letters(disc)
    said = {name: M.lines(d, letters) for name, d in T.texts(disc, M.FIGHT, letters)}
    names, about = [v for v in said.values() if 'Attack Enemy' in v][0], [v for v in said.values() if any('VP Use' in s for s in v)][0]
    out = {i: [s, about[i] if i < len(about) else ''] for i, s in enumerate(names) if s}
    path = os.path.normpath(os.path.join(M.HERE, '..', 'data', 'battle', 'command_names.json'))
    with open(path, 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    print(path, len(out))
    print({k: v[0] for k, v in out.items()})


if __name__ == '__main__':
    import told
    told.no_options()
    main()
