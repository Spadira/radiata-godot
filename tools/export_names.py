"""export_names.py -- data/names.json: number of a figure -> the name of the person. Who speaks, the menus and the catalogue read it.
File 17 of the disc, 572 bytes per person, the name at 44; person n is file 1082 + n. Letters: code + 28, capitals + 34, 1 = space. Needs RADIATA_DISC and RADIATA_ISO."""
import json, os, struct
import disc
DATA = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + '/data'


# number of the figure -> name
def names():
    place = disc.sectors(os.environ['RADIATA_DISC'])[17]
    b = next(disc.blocks(os.environ['RADIATA_ISO'], place))[1]
    out = {}
    for n in range(1, (len(b) - 8) // 572 + 1):
        text = ''
        for c in struct.unpack_from('<18H', b, 44 + 572 * n) if 44 + 572 * n + 36 <= len(b) else ():
            if c in (0, 0xffff):
                break
            text += ' ' if c == 1 else chr(c - 34) if 'A' <= chr(max(c - 34, 0)) <= 'Z' else chr(max(c - 28, 32))
        if text:
            out[1082 + n] = text
    return out


if __name__ == '__main__':
    import told
    told.no_options()
    known = names()
    with open(DATA + '/names.json', 'w', encoding='utf8', newline='\n') as f:
        json.dump(known, f, ensure_ascii=False, indent=0)
    print(len(known), 'names')
