"""export_shoes.py [--out FOLDER] -> data/scripts/shoes.json: person -> number of his clothes -> [makes steps, kind of shoe, silent],
only for people whose steps are not the same in all their clothes; everybody else has them in bodies.json. The values stand in the head of each figure (piece RCAD),
and Steps_Update asks the figure somebody wears. Needs RADIATA_DISC and RADIATA_ISO; runs after export_people.py, a few seconds."""
import argparse, json, os
import export_people as P

CLOTHES = 64       # more than anybody has


# people whose kind of step goes by their clothes, into scripts/shoes.json
def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'data'))
    out = a.parse_args().out + '/scripts/'
    d = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    d.index = P.opened(P.piece(d.list, 2))
    usual, found = json.load(open(out + 'bodies.json')), {}
    for who in usual:
        own = {}
        for i in range(CLOTHES):
            figure = d.person(int(who), 0, i)
            v = P.opened(P.piece(figure, 0)) if figure else b''
            if v[:4] == b'RCAD':
                own[i] = [v[8] >> 4 & 1, v[0xb] >> 3 & 7, v[0xb] >> 6 & 1]
        if any(x != usual[who].get('feet') for x in own.values()):
            found[who] = own
    json.dump(found, open(out + 'shoes.json', 'w', newline='\n'), separators=(',', ':'))
    print('shoes: %d people whose steps go by their clothes: %s' % (len(found), ' '.join(found)))


if __name__ == '__main__':
    main()
