"""export_speech_mark.py -> data/flat/speech.json, speech_2c_0.png: the white corner that says "a button goes on" below what is spoken
(MessageMarks_SetHand, animation 2 of picture pack 2), the cloud an answer stands in and the bubble that rises to it (MessageMarks_MakeBoxes, animations 3 and 4). Needs RADIATA_DISC and RADIATA_ISO, as the other export tools, and radiata-decomp beside this folder. Seconds."""
import json, os
from PIL import Image
import export_fight_show as F
import export_screens as E

PACK, MARKS, PICTURE = 2, (2, 3, 4), 1     # in file 203; the moving pictures: corner, cloud, bubble; among the large pictures
FORM, PALETTE = 0x2c, 0                    # how its dots and colours are read


def main():
    """The movements, and the sheet all three are cut from."""
    D = F.game.Disc(os.environ['RADIATA_ISO'])
    pack = F.opened(F.block(D.file(F.MOVING), PACK))
    kods = F.kods(pack)
    json.dump({**{str(n): F.moving(pack, kods[n][0]) + [kods[n][1]] for n in MARKS}, 'sheets': {}}, open(F.DATA + '/flat/speech.json', 'w', newline='\n'), separators=(',', ':'))
    Image.fromarray(E.sheet(E.picture(D, PICTURE), FORM, PALETTE)).save('%s/flat/speech_%x_%d.png' % (F.DATA, FORM, PALETTE))
    print('corner, clouds and bubbles of speech')


if __name__ == '__main__':
    import told
    told.no_options()
    main()
