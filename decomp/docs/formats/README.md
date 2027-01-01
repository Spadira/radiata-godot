# The formats of the files

Every format on the disc, byte by byte. Each has one reader in `tools/formats/`, one module for each chapter here.

    python tools/formats ISO                # reads the whole disc (about a minute), one line for each format
    python tools/formats ISO FAS            # only one format; names as in the lines
    python tools/formats ISO -v             # also failures, places nobody explains, and the largest parts of each format

## All formats

A file is known by its first letters, or, where it has none, by its place. Numbers of files are decimal: different ones, and with copies.

| letters or place | what it is | chapter | different | all | reader |
|---|---|---|---|---|---|
| `Kods`, `SLZ` | pack, packed block | [packs](packs.md) | | | `tools/py/disc.py` |
| file 5 | index: where things begin in other files | [packs](packs.md) | 1 | 1 | `index` |
| `FIS` | picture | [pictures](pictures.md) | 1,006 | 1,006 | `FIS` (counts the 42 of file 199 as one) |
| `PAF1` | flat animation | [pictures](pictures.md) | 646 | 683 | `PAF1` |
| file 26 | letters, their codes, their widths | [pictures](pictures.md) | 7 | 7 | `letters`, `letter codes`, `letter widths` |
| files 6, 7 | icon, pictures, settings for the browser of the console | [pictures](pictures.md) | 6 | 6 | `icon`, `PNG`, `settings` |
| `FPS` `RMAC` `TGIL` `LCTP` `DNAL` `NDNC` `XBDC` `PCDC` `PSFD` `WCDC` `FSS` | model file: rooms, figures, things, effects. **One format** | [models](models.md) | 2,273 | 5,237 | `scene` |
| `FAS` | motion | [movement](movement.md) | 28,247 | 87,149 | `FAS` |
| `RCAD` | values of a figure, its face | [movement](movement.md) | 448 | 4,352 | `RCAD` |
| `RLF2` | floor and walls of a room | [rooms](rooms.md) | 820 | 885 | `RLF2` |
| `RBAD` | marks and doors of a room | [rooms](rooms.md) | 777 | 885 | `RBAD` |
| `RTA` | shapes for hitting and bumping | [rooms](rooms.md) | 2,031 | 5,237 | `RTA` |
| file 206, part 8 | places of the maps | [rooms](rooms.md) | 3 | 4 | `map places` |
| `0CPA` | attacks of a person | [people](people.md) | 298 | 331 | `0CPA` |
| `0TPA` `0IPA` | commands of the leader, attacks with things | [people](people.md) | 2 | 3 | the same |
| `0FDC` | moves of a person | [people](people.md) | 1 (216 persons) | 1 | `0FDC` |
| `0DTH` `0DEP` `0MPA` | practice with weapons; two unused tables | [people](people.md) | 3 | 7 | the same |
| file 206, parts 1, 5, 6, 7 | ranks of things, experience, abilities, growth, order of persons | [people](people.md) | 5 | 7 | `ranks`, `experience`, `abilities`, `growth`, `order` |
| files 18, 19, 21, 23, 24 | persons, creatures, an unused table, things, their names | [people](people.md) | 5 | 5 | `persons`, `creatures`, `table 3`, `things`, `names` |
| `VIB` `RCP` | vibration, groups of flags | [people](people.md) | 2 | 2 | the same |
| `RMF1` | texts | [scripts](scripts.md) | 2,038 | 3,036 | `RMF1` |
| `EVD` | script of the story | [scripts](scripts.md) | 16,845 | 65,981 | `EVD` |
| `1bcb` | script of a fighter | [scripts](scripts.md) | 109 | 1,401 | `1bcb` |
| `SEQW` (`WAV `, `LIP `) | sound set or voice, with the movement of the mouth | [sound](sound.md) | 9,918 | 10,285 | `SEQW` |
| files 42-175 | music | [sound](sound.md) | 133 | 134 | `music` |
| files 8-16 | films | [sound](sound.md) | 9 | 9 | `films` |
| file 1 | programs of the sound processor | [sound](sound.md) | 12 | 12 | `IRX` |

Files 2 and 27 to 41 are programs, not data, and are left out. Files 20 and 22 hold only zeros. Which file is what: [disc.md](../disc.md).

## From the disc to a piece

1. The directory of the disc gives sector and size of each numbered file ([disc.md](../disc.md)).
2. A file holds one or more parts, each at the start of a sector. The game knows the places from file 5.
3. A part is a pack (`Kods`), a packed block (`SLZ`) or a thing by itself. What lies in a pack can be a pack or packed again. Unpack until neither is left.
4. Now the first four letters say what it is. Index, films, music and the sound files 176-180 and 188 are not packs: they are read directly, the sound files by the lists in file 5.

## Words and numbers

- Lowest byte first. Places and sizes in tables are hexadecimal, counts of files are decimal; where it could be mistaken it is said.
- u8, u16, u32 = whole numbers without sign, s8, s16, s32 with sign, float = 4 bytes, `x 3` = three in a row. "Bits 0-2": bit 0 is the lowest.
- Names of fields are those of [objects.txt](../objects.txt), names of functions those of [functions.txt](../functions.txt).
- **Piece** = a part of a file with a head of 10 bytes: 4 letters, u32 `bytes` behind the head, u32 `back` (way to the piece before, 0 = first), u32 `next` (way to the next piece, 0 = last). `FAS`, `FIS`, `RTA` and all pieces of model files have it.
- **Key** of a pack = a number by which an entry is found. **Key** of a motion = a value at a time.
- "Unused" = the code shows that nobody reads it. "Unknown" = it holds something, and no reader was found.

## Common traps

- **Ask what a place is counted from.** Start of the file, start of the piece, behind its head, the record itself: every format has its own way.
- A letter tag says only what comes first. `RMAC` is not a "camera file", it is a model file that begins with a camera.
- Many things have no length anywhere: story scripts without labels, blocks of battle scripts, the attacks in a record, packs whose last entry is missing. They must be walked.
- The game writes into loaded files: places become addresses of 32 bits, marks change. Keep the file as it was, or load it again.
- Filler is not always zero. Tools of the makers left old memory in it.
- Letters are Shift-JIS, and a name that fills its field has no 0 at the end.
- Some files are of an older version that the game refuses (30 model files, 52 motions) or cannot read rightly (4 `RCAD`, 18 `RMF1`).

## How sure this is

The command above reads every different file on the disc. A reader has to name each range of bytes and stops at the first length, count, place, sum or order that does not fit. Result: no failure, no byte that is not 0 without a name, no byte named twice, no file without a reader. Bytes that are 0 and have no name are not reported.

**What this proves:** the layout. Lengths, counts, places and the ways from one part to the next are right for every file of this disc.

A test with damaged copies of a few files of nearly every format (not films, music, `0FDC`): a file cut short is noticed everywhere but in the widths of letters and in one text of settings. 16 wrong bytes put in are noticed in most formats, but often not where the data are plain dots or samples (`FIS`, `SEQW`): any value is allowed there.

**What it does not prove:** the meanings. A reader would run just as well if two floats had each other's names. Meanings come from the functions of the game named in the chapters, a few only from the values; where that is so, it is said. Nothing here was tested by changing a file and playing it. Parts and kinds that no file has are known from the code alone. Other editions of the game were not looked at.
