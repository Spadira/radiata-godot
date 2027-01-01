"""ownabilities.py ISO -- the ability each person has from the start, and its level (player_own.inc), from the table of people on the disc (file 18, +58 and +59). Needs radiata-decomp beside radiata-recomp.
player_attacks.cpp gives somebody their own ability back with it when a save no longer knows it: the game itself never changes the ability of anybody but Jack, only its level."""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); D = os.path.join(HERE, '..', '..', 'decomp'); sys.path.insert(0, os.path.join(D, 'tools', 'py')); os.chdir(D)
import disc
P = next(iter(disc.pieces(disc.Disc(sys.argv[1]).file(18))))[2]
out = ['// made by ownabilities.py: ability and level each person starts with, 0 to 130h']
for k in range(0, 305, 16): out.append(' '.join('{%d, %d},' % (P[572 * p + 0x58], P[572 * p + 0x59]) for p in range(k, min(305, k + 16))))
open(os.path.join(HERE, 'ps2xRuntime/src/lib/player_own.inc'), 'w', newline='\n').write('\n'.join(out) + '\n'); print(len(P) // 572, 'people')
