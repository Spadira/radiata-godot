"""export_women.py -- which people of the game are women: data/friends/women.json, a list of their numbers.
Two of them, 49 and 103, only join when a woman is in the party (value 38 (hex) of the scripts, ActorValue_IsWoman).
Needs RADIATA_ISO and RADIATA_DISC. A few seconds."""
import json, os
import export_screens as X

PEOPLE, RECORD = 18, 572                                                       # file as the game counts, bytes of one person in it
KIND, WOMAN = 0x10, 1                                                          # the byte whose lowest bit says it; bit 4 of the same byte: a friend from the start


# all of it, see above
def main():
    people = next(iter(X.game.pieces(X.game.Disc(os.environ['RADIATA_ISO']).file(PEOPLE))))[2]
    women = [n for n in range(1, len(people) // RECORD) if people[RECORD * n + KIND] & WOMAN]
    os.makedirs(X.DATA + '/friends', exist_ok=True)
    with open(X.DATA + '/friends/women.json', 'w', newline='\n') as f:
        json.dump(women, f, separators=(',', ':'))
    print(len(women), 'women among', len(people) // RECORD - 1)


if __name__ == '__main__':
    import told
    told.no_options()
    main()
