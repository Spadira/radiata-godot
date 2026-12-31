"""export_blasts.py -- when a volty attack strikes: data/battle/moves/F_4_N.json, the scripts beside the movements of kind 4 (Fight_LoadMotions).
Movement 1 of such a set is the volty attack, the others belong to the victory; the movements themselves are in data/moves/F_4_N.json.gz.
Only for those who have attack 12. Needs RADIATA_DISC and RADIATA_ISO, and data/battle/attacks from export_battle.py."""
import glob, json, os, struct
import export_battle as battle
people = battle.people
KIND, BLAST = 4, '12'


# every person and creature that has the attack
def main():
    iso, folder = os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC']
    image, done = people.Image(iso, folder), 0
    for path in glob.glob(os.path.join(battle.OUT, 'attacks', '*.json')):
        who = int(os.path.splitext(os.path.basename(path))[0])
        with open(path, encoding='utf8') as f:
            if not any(BLAST in r['attacks'] for r in json.load(f)):
                continue
        i, shift = next((i, s) for i, (a, z, s) in enumerate(people.RANGES) if a <= who <= z)
        n, file = who - 1000 * i, who + shift
        d = battle.bank(image, i)
        table = people.piece(d.index, n * 10 + 1 + KIND)
        if table[:4] != b'Kods':
            continue
        for x in range(1, struct.unpack_from('<I', table, 4)[0] & 0xffff):
            b = d.person(n, KIND, x, file)
            q = people.piece(b, 3) if b else None              # odd pieces are scripts, two for each movement
            if q and people.script(q):
                battle.write('moves/%d_%d_%d.json' % (file, KIND, x), {1: people.script(q)})
                done += 1
    print(done, 'scripts of volty attacks')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
