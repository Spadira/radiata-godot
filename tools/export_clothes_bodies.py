"""export_clothes_bodies.py [--out FOLDER] [--bodies FILE: a bodies.json that lies elsewhere] -> data/scripts/clothes_bodies.json: person -> number of the clothes -> body, as in bodies.json,
only for clothes whose body is another one than that of the first. The shape somebody is bumped into with, and from where one can talk to him, stand in the file of the figure
he wears (Actor_SetUpParts of radiata-decomp), not with the person: Parsec takes up 2 by 4 metres on his horse, and as much as anybody on foot.
Needs RADIATA_DISC and RADIATA_ISO; runs after export_people.py, about a minute."""
import argparse, json, os
import export_people as P


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'data'))
    a.add_argument('--bodies', help='bodies.json to compare with, where it does not lie in --out')
    a = a.parse_args()
    out = a.out + '/scripts/'
    d = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    d.index = P.opened(P.piece(d.list, 2))
    usual, found = json.load(open(a.bodies or out + 'bodies.json')), {}
    for who in usual:
        own = {}
        for i in range(P.CLOTHES):
            figure = d.person(int(who), 0, i)
            body = json.loads(json.dumps(P.body_of(figure))) if figure else None      # as it comes back from the file
            if body and body != usual[who]:
                own[i] = body
        if own:
            found[who] = own
    json.dump(found, open(out + 'clothes_bodies.json', 'w', newline='\n'), separators=(',', ':'))
    print('bodies by clothes: %d people, %d clothes' % (len(found), sum(map(len, found.values()))))


if __name__ == '__main__':
    main()
