"""export_voice_places.py -- how much of the sound processor's memory a voice takes: it keeps single voices in four places of 64 KB, a longer one takes
two or three beside each other (DiscVoice_ChooseSlot, DiscVoice_SlotsNeeded). Writes FOLDER/sound/voice_places.json:
kind (speech, voices, voices2) -> key as in sound.json -> places; only those that need more than one. 9 = 256 KB and more, the game does not play it.
    python export_voice_places.py --out FOLDER        FOLDER/sound must be there; without --out nothing is written
Needs RADIATA_DISC and RADIATA_ISO."""
import json, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_people as P
import export_sound as X

PLACE = 0x10000                                                                # bytes
MOST = 0x40000                                                                 # so many bytes and more are refused


def places_of(b):
    """places one voice needs, from the length of its samples in the head of its instruments (word 5 of "WAV ", DiscVoice_Add)"""
    head = struct.unpack_from('<I', b, 4)[0] if b[:4] == b'SEQW' else 0
    if b[head:head + 4] != b'WAV ':
        return 0
    size, = struct.unpack_from('<I', b, head + 20)
    return 9 if size >= MOST else (size + PLACE - 1) // PLACE


def main(folder):
    """reads the heads of all voices and writes the file"""
    disc = P.Image(os.environ['RADIATA_ISO'], os.environ['RADIATA_DISC'])
    out = {}
    with open(os.environ['RADIATA_ISO'], 'rb') as f:
        for kind, (number, file) in X.VOICES.items():
            for key, at, size in X.index(disc, number):
                f.seek(disc.at[file][0] * X.SECTOR + at)
                n = places_of(f.read(min(size, 0x400)))
                if n > 1:
                    out.setdefault(kind, {})[key] = n
    with open(os.path.join(folder, 'sound', 'voice_places.json'), 'w', encoding='utf8', newline='\n') as f:
        json.dump(out, f, separators=(',', ':'))
    for kind, x in out.items():
        print(kind, {n: list(x.values()).count(n) for n in sorted(set(x.values()))})


if __name__ == '__main__':
    if len(sys.argv) != 3 or sys.argv[1] != '--out' or not os.path.isdir(os.path.join(sys.argv[2], 'sound')):
        sys.exit('usage: export_voice_places.py --out FOLDER   (FOLDER/sound must be there)')
    main(sys.argv[2])
