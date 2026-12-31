"""export_title.py -- the title of the game, into data/title/: its room (3de) with movement and pictures, and the firm's name before it.
Needs RADIATA_DISC, RADIATA_ISO and RADIATA_DECOMP like export_screens.py; some seconds."""
import os
from PIL import Image
import export_room, export_walk
import roomfile as R
from export_fight_show import game, DATA

ROOM = 0x3de
PROGRAM = 27                     # file of the title's program
LOGO, BASE = 0x390580, 0x381180  # where the packed picture lies in it (Title_ShowLogo)
WIDE, HIGH = 398, 62


# room, rails, the firm's name
def main():
    to = DATA + '/title'
    disc = os.environ['RADIATA_DISC']
    print(export_room.export((ROOM, disc, to))[2] or 'room')
    print('rails and what fades:', export_walk.room((ROOM, disc, to))[1])
    program = game.unpack(game.Disc(os.environ['RADIATA_ISO']).file(PROGRAM))
    Image.fromarray(R.picture(game.unpack(program, LOGO - BASE), 0)[:HIGH, :WIDE]).save(to + '/logo.png')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
