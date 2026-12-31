"""export_commands.py -- the leader's commands as data: data/battle/commands.json
number -> cost of the gauge, whom it is about (0, 3 nobody to choose, 1, 2 somebody; 2 = the leader himself, 3 = his target when none is named),
time in 1/60 s (-1 = without an end, 0 = at once), ailments that forbid it (a bit each), and its hits with their effects (Commands_LoadTable, Command_ReadDisc).
Needs RADIATA_ISO and radiata-decomp beside this folder, as export_battle.py."""
import json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.environ.get('RADIATA_DECOMP', os.path.join(HERE, '..', '..', 'radiata-decomp')) + '/tools/py')
import disc
del sys.modules['disc'], sys.path[0]
sys.path.insert(0, HERE)
import export_battle as battle
S = struct.unpack_from
FILE, ENTRY = 206, '1'


# finds the table in its file, reads at most 31 commands and writes them
def main():
    D = disc.Disc(os.environ['RADIATA_ISO'])
    b = None
    for _, x in disc.parts(D.file(FILE)):
        for name, _, d in disc.pieces(x):
            if d[:4] == b'0TPA' and name == ENTRY:
                b = d
    assert b and S('<I', b, 4)[0] >> 8 == 0x105
    out, p = {}, 12
    for _ in range(min(S('<H', b, 8)[0], 31)):
        number, hits = S('<HB', b, p)
        seconds = S('<H', b, p + 0x14)[0]
        out[number] = dict(cost=b[p + 0x10], m19=b[p + 0x11], whom=b[p + 0x12], time=-1 if seconds == 0xffff else seconds * 60,
                           forbids=S('<H', b, p + 0x16)[0] | 0x400, head=b[p + 3:p + 0x10].hex(),
                           hits=[battle.hit(b[p + 0x18 + 60 * i:p + 0x18 + 60 * i + 60]) for i in range(hits)])
        p += 0x18 + 60 * hits
    with open(os.path.join(battle.OUT, 'commands.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    print(len(out), 'commands')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
