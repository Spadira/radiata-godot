"""export_own_glides.py [--out FOLDER]
Fighters who are moved by the script beside one of their own movements (command 30 without another actor and with a speed): only the head of the Trap Octopus, which sinks while it guards.
OUT/battle/own_glides.json: set of movements "F_3_N" -> movement -> [[time in 1/60 s, or "end" = when the movement is left, cm in 1/60 s, place of the fight, right, down, ahead]]
Reads OUT/battle/moves, as export_battle.py wrote them. The other rows with this command move somebody to a place at once in films and are counted only."""
import argparse, glob, json, os
import export_missiles as M
from export_room import HERE, write

PLACE = 0x30                                                                   # the command
OF_A_PLACE = 3                                                                 # its bits 5 to 7: the point is a place of the room, by its number
WITH_MORE = 1                                                                  # its bits 3 and 4: a distance from it follows
FOR_A_TIME = 4                                                                 # in the upper half of its first word: that word says how long, not how fast


# from the scripts beside the movements of fights: glides to a place, into battle/own_glides.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=HERE + '/data')
    out = a.parse_args().out
    found, rest = {}, 0
    for f in sorted(glob.glob(out + '/battle/moves/*_[34]_*.json')):
        for k, w in json.load(open(f, encoding='utf8')).items():
            for t, op, bits, words in M.rows(w):
                if op != PLACE or bits & 1:
                    continue
                speed, how = words[0] & 0xffff, words[0] >> 16
                if not speed or bits >> 5 & 7 != OF_A_PLACE or how & FOR_A_TIME:
                    rest += 1
                    continue
                more = [M.real(x) for x in words[2:5]] if bits >> 3 & 3 == 2 else [0.0, 0.0, 0.0]
                found.setdefault(os.path.basename(f)[:-5], {}).setdefault(k, []).append([t if t is not None else 0, speed, words[1]] + more)
    write(out + '/battle/own_glides.json', found)
    print(found, '; passed over: %d' % rest)


if __name__ == '__main__':
    main()
