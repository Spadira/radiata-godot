"""export_pause_word.py -- the word PAUSE four times side by side, 128 dots each, into data/flat/sign_pause.png (Time_DrawStandstill 002c4710).
It lies in the program itself, not among the pictures.
Run it after export_fight_show.py, with the same RADIATA_DISC, RADIATA_ISO and RADIATA_DECOMP. Some seconds."""
import os
from PIL import Image
import export_screens as X

PROGRAM = 2                                                # file with the main part of the program, packed and scrambled ("SLE")
SIGNS = 0x32e280 - 0x1a2380                                # where in it the sheet with the signs begins
PAUSE = 3                                                  # its palette for the word


# the sheet with the signs, out of the program
def signs(D):
    part = X.game.unpack(D.file(PROGRAM))[SIGNS:]
    return part if part[:3] == b'FIS' else None


# cuts the word out of the program's signs
def main():
    D = X.game.Disc(os.environ['RADIATA_ISO'])
    sheet = signs(D)
    if sheet is None:
        print('left out: the signs were not found in the program')
    else:
        Image.fromarray(X.F.sheet(sheet, 0x24, PAUSE)[64:128]).save(X.DATA + '/flat/sign_pause.png')
        print('the word PAUSE')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
