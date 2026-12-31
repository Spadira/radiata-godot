"""export_friends.py -- the two orders of the book of friends for the port: data/scripts/friends_order.json
person -> [place in the fixed order (FriendBook_OrderTable), place inside his group (record +57)]; FriendBook_Sort of the game sorts by them.
Needs RADIATA_ISO, RADIATA_DISC and RADIATA_DECOMP. A few seconds."""
import json, os, struct
import export_screens as X

PEOPLE, TEXTS, BOOK = 18, 206, 532                                             # files as the game counts; sectors into the second where the pack of the book lies
RECORD, GROUP, INSIDE = 572, 0x55, 0x57                                        # bytes of one person in the file, and where these two stand


# all of it, see above
def main():
    D = X.game.Disc(os.environ['RADIATA_ISO'])
    people = next(iter(X.game.pieces(D.file(PEOPLE))))[2]
    pack = next(x for at, x in X.game.parts(D.file(TEXTS)) if at == BOOK)
    order = next(b for n, _, b in X.game.pieces(pack) if n == '1')
    out = {}
    for n in range(1, len(order) // 2):
        r = people[RECORD * n:RECORD * n + RECORD]
        if len(r) == RECORD and r[GROUP]:
            out[n] = [struct.unpack_from('<H', order, 2 * n)[0], r[INSIDE]]
    with open(X.DATA + '/scripts/friends_order.json', 'w', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    print(len(out), 'people')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
