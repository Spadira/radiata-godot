"""forge.py ISO -- how often the smith can strengthen the weapon of each companion (player_forge.inc). Needs radiata-decomp beside radiata-recomp. The companions' weapons all have attack 0 in the
game, so the person decides: what is missing at level 70 to Jack with the weapon he has by then (his 181 + 120), 12 a step. Strong people get few steps, weak ones up to ten, nobody fewer than two."""
import os, re, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__)); D = os.path.join(HERE, '..', '..', 'decomp'); sys.path.insert(0, os.path.join(D, 'tools', 'py')); os.chdir(D)
import disc
GROWTH, LEVEL, JACK, STEP = 915456, 70, 181 + 120, 12        # GROWTH: in file 206, 350 people x 99 levels x (HP, ATK, DEF, EVA, LUK); gains on reaching a level
iso = disc.Disc(sys.argv[1]); F = iso.file(206); P = next(iter(disc.pieces(iso.file(18))))[2]
first = [int(x) for l in open(os.path.join(HERE, 'ps2xRuntime/src/lib/player_levels.inc')) if not l.startswith('//') for x in re.findall(r'\d+', l)]
def attack(p, level): return struct.unpack_from('<h', P, 572 * p + 0x14)[0] + sum(F[GROWTH + (p * 99 + l - 1) * 5 + 1] for l in range(first[p] + 1, level + 1))
steps = [0, 0] + [min(10, max(2, round((JACK - attack(p, LEVEL)) / STEP))) for p in range(2, 305)]
out = ['// made by forge.py: how often the smith can strengthen the weapon of each person, 0 to 130h']
for k in range(0, 305, 32): out.append(' '.join('%d,' % s for s in steps[k:k + 32]))
open(os.path.join(HERE, 'ps2xRuntime/src/lib/player_forge.inc'), 'w').write('\n'.join(out) + '\n'); print({n: steps.count(n) for n in sorted(set(steps))}, [(p, steps[p], attack(p, LEVEL)) for p in (2, 3, 4, 5, 6, 7, 8, 10, 12, 20, 30, 33, 47, 68)])
