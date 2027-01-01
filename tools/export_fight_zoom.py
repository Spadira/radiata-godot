"""export_fight_zoom.py -- the mask through which the room shows at the start of a fight. Writes data/battle/zoom_mask.png: grey, 255 = 80 (hex) of the original's opacity.
The original has it in its main program (003294e0) and gives the 256 opacities of its palette new values in every picture (ZoomFadeDraw_MaskPalette); port/fight_zoom.gd does that in its shader.
Needs RADIATA_ISO; game_files/disc.py unpacks the program. Leaves a file alone that is there already."""
import os
import sys

from PIL import Image

import roomfile as R

PROGRAM, BEGINS, MASK = 2, 0x1a2380, 0x3294e0                                  # file of the main program, where it lies in the memory, and the mask in it


def program():
    """the main program, unpacked"""
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'game_files'))      # its disc.py, not the one of this folder
    import disc
    return bytes(disc.unpack(disc.Disc(os.environ['RADIATA_ISO']).file(PROGRAM)))


# writes the mask, if it is not there yet
def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(here, '..', 'data', 'battle', 'zoom_mask.png')
    if os.path.exists(out):
        return
    b = program()
    if b[MASK - BEGINS:MASK - BEGINS + 4] != b'FIS\0':
        raise SystemExit('export_fight_zoom.py: the mask is not where it should be')
    Image.fromarray(R.picture(b, MASK - BEGINS)[..., 3]).save(out)
    print('zoom_mask.png')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
