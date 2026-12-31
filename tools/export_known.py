"""data/battle/known.json: the commands every fighter knows, {number of his file of attacks: word of bits}.
Bit n set = he obeys command n when somebody else gives it (Fighter_Order answers -2 otherwise). The word is the first
one of the block at +c of the file (AttackRequest_Take); files without that block know none and are left out.
Needs RADIATA_ISO and RADIATA_DECOMP as tools/export_battle.py does."""
import json, os, struct, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.environ.get('RADIATA_DECOMP', os.path.join(HERE, '..', '..', 'radiata-decomp')) + '/tools/py')
import disc
ATTACKS = 183                                                                   # the file as the game counts


# Reads the word of every file of attacks and writes the one list.
def main():
    D = disc.Disc(os.environ['RADIATA_ISO'])
    known = {}
    for number, _, d in disc.pieces(D.file(ATTACKS)):
        at = struct.unpack_from('<I', d, 0xc)[0]
        if at:
            known[number] = struct.unpack_from('<I', d, at)[0]
    with open(os.path.join(HERE, '..', 'data', 'battle', 'known.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(known, f, separators=(',', ':'))
    print(len(known), 'files')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
