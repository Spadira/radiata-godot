"""export_feet_off.py [--out FOLDER]
Fighters whose feet leave no prints and make no sound for a while, by the script beside one of their movements (command 37 of kind ff, Cmd37_Effect):
OUT/battle/feet_off.json: set of movements "F_3_N" -> movement -> [[time in 1/60 s, or "end" = when the movement is left, 1 = from now on they do, 0 = they do not]]
On the disc only the arms of the Trap Octopus (1127): off once one has been thrown down, on again while it rises. Reads OUT/battle/moves, as export_battle.py wrote them."""
import argparse, glob, json, os
import export_missiles as M
from export_room import HERE, write

EFFECT, FEET = 0x37, 0xff                                                      # the command, and what it is about: second byte of its first word behind the actor
BEGIN, END = 1, 2                                                              # its order: the top byte


# from the scripts beside the movements of fights: feet switched on and off, into battle/feet_off.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/data')
    out = a.parse_args().out
    found = {}
    for f in sorted(glob.glob(out + '/battle/moves/*_3_*.json')):
        for k, w in json.load(open(f, encoding='utf8')).items():
            rows = [[t if t is not None else 0, int(words[0] >> 24 & 255 == BEGIN)] for t, op, bits, words in M.rows(w)
                    if op == EFFECT and not bits & 1 and words and words[0] >> 16 & 255 == FEET and words[0] >> 24 & 255 in (BEGIN, END)]
            if rows:
                found.setdefault(os.path.basename(f)[:-5], {})[k] = rows
    write(out + '/battle/feet_off.json', found)
    print(found)


if __name__ == '__main__':
    main()
