# The disc: which file is what

    python tools/py/disc.py ISO                      # what is where
    python tools/py/disc.py ISO room:31              # what is in one file (also person:12, music:16, scripts:5, or a number)
    python tools/py/disc.py ISO person:12 FOLDER     # writes every piece there, unpacked
    python tools/py/disc.py ISO -check 0 100         # unpacks every hundredth file

The disc's own list names only three files (`SYSTEM.CNF`, the start program, the image for the sound processor). Everything else is 3,118 files **with numbers, without names**.

## The directory

54 KB at sector 494979 (78d83), read by `Disc_LoadDirectory` (00137930): three tables of 4,608 words, first sector, sectors, and place on a hard disk. The words are scrambled:

    k = key          (a constant in Disc_LoadDirectory, see tools/py/disc.py; the three tables lie one behind the other, 1200 hex words of 32 bits each; afterwards sector[0] is set to 78d83, the directory itself; of size[i] only the lower 24 bits are the number of sectors)
    for each i:  sector[i] ^= k;  k ^= k << 1;  size[i] ^= k;  k = ~k ^ key;  harddisk[i] ^= k;  k ^= (k << 2) ^ key

The files lie one behind the other without a gap. An empty number is a file that does not exist.

**The third table is not needed to play.** It belongs to an installation on a hard disk. The code for it is still in the program (132860-134a10, partition `PP.SLPM-65800`, file `pfs0:radiata.bin`), called from 10381ce0 of the title program. Files 6 and 7 come from it as well: boot settings for `SLPM_654.38` and the logo of **Star Ocean: Till the End of Time, Director's Cut**, the game this program was made from.

## What is where

| number | what | |
|---|---|---|
| 1 | programs for the sound processor | |
| 2 | main program | 001a2380 |
| 3 | sounds that are always there | [sound.md](sound.md) |
| 4 | letters of the debug text (`DebugText_LoadLetters`) | |
| 5 | **index**: many small packs, and the lists that say where things begin in files 176-204 | |
| 8-16 | films, scrambled | |
| 18-25 | the eight basic tables (`Archive_Get`; 5 = the things: items, weapons, clothes) | |
| 26 | **the letters**: 2 and 3 pictures, 10 and 11 which letter is which, 22 widths | [texts.md](texts.md) |
| 27-41 | the other programs: 27 title, 28 field, 29 fight, 30 menu and 31 pages after a fight (both at 003f5800); 32-41 are ten empty ones, all the same (2 KB each) | 00381180, 003f5800 |
| 42-175 | music, 41 + number | |
| 176-180, 188 | sounds and speech | |
| 181 | vibrations by list | |
| 182 | flag groups: which wild creatures are there | [flags.md](flags.md) |
| 184 | shared scripts: every day, new day, who follows which plan | [flags.md](flags.md) |
| 185 | people's plans | [people.csv](people.csv) |
| 186 | events with speech, one pack for each | [texts.md](texts.md) |
| 187 | the scene script that runs beside every ordinary fight (piece 1) and Game Over (piece 10) | [fight-course.md](fight-course.md) |
| 189-201 | pictures by list, thirteen kinds (`LoadTexture`), of which only 189-192, 195 and 199 are on the disc | |
| 203 | flat pictures (`Texture_OrderPicture`) | |
| 204 | texts of the menus | [texts.md](texts.md) |
| 205 | small portraits of people, 231 of them (1,026 places, 795 marked as missing); key = person + 2000 (decimal) for every two numbers of clothes from 3 on (`PictureSheet_Add` 3168b0) | |
| **206-1205** | **rooms, 206 + number** | |
| **1207-2425** | **persons** | |
| **2426-4150** | **bundles, 2425 + number** | |

Persons:

| person | file |
|---|---|
| 1-304 | 1206 + number |
| 1001-1176 | 511 + number |
| 2001-2250 | number - 312 |
| 3001-3186 | number - 1061 |
| 4001-4299 | number - 1874 |

Without a file: persons 2249, 2250, 4298 and 4299. Of the numbers outside of rooms, persons and bundles 17, 193, 194, 196 to 198, 200 to 202 and 1206 do not exist (decimal). Of the 1,000 room numbers 885 are there; number 0 is file 206, which is no room but tables ([formats/packs.md](formats/packs.md)). The last file is 4150.

Where a file holds many things one behind the other, each begins at a sector, and the game reads only the one it wants. The place comes from index 5.

## Bundles: the trap for mods

**Many figures and motions are on the disc more than once.** A bundle holds everything a room or a fight needs, so that it can be read in one go:

| bundle | for |
|---|---|
| below 1000 | the room of that number |
| 1000 | every fight |
| 1000 + person | this person in a fight, slots 4-7 |
| above 1304 | the enemies of a fight, up to two bundles, slots 2 and 3. The numbers are the last word of script command 16 (`fight_setup`). A few fights name a number below 1000 (96 hex). Script command 1e could order one, but the disc only uses it to empty slot 1 |

Up to eight are loaded. Before the game reads a person's own file it looks in them (`Bundle_Find`). **Whoever changes a figure in the person's file sees no change in rooms where a bundle has it.** Either change all of them, or exchange the data after loading, as the engine here does.
A number is looked up in all eight places, in order. Place 0 holds the bundle of all fights, 1 the room, 2 and 3 the enemies, 4 to 7 the party.

The key of a piece: bits 0-15 person, 16-27 which clothes or variant, 28-31 which part of the person:

| part | what |
|---|---|
| 0 | figure: measures (RCAD), graphics (FPS), collision shapes (RTA), some motions |
| 1, 2, 3 | motions |
| 5 | motions for fights |
| 7 | events: which script runs when |
| 8 | script for fights ([battle-scripts.md](battle-scripts.md)) |

## Packs

`Kods`, then one word: bits 0-15 number of entries, 16-19 shift, 20 = entries of 2 bytes instead of 4, 29 = keys follow. Then the places (all ones = missing), then the keys. Data begins right behind; place << shift counts from there. The last entry is missing in most packs (16,523 of 23,354), in every fourth a piece of its own begins there, in 1,120 it is only the end: look whether anything but zeros follows. It can also be missing; then the pack does not tell its length, and the next pack begins at one of the next sectors. 567 last pieces of person files hide packs in this way, with 135 MB of motions. Entries need not stand in order of their places.

## Packed blocks

`SLZ` and type, packed size, size, distance to the next block (0 = last), then at 10 the data. A flag bit 1 = copy one unit, 0 = repeat something from before.

| type | unit |
|---|---|
| 0 | stored as it is |
| 1 | bytes; repeats of 3-18 bytes, up to 4,095 back |
| 2 | the same, and long runs of one byte (length 15) |
| 3 | words of 2 bytes; repeats of 2-17 words |

`SLE` is the same, scrambled with a 16-byte key: only the programs.

## Reading, for a port

* Everything goes through `Request_Start` (file, size, sector within the file) and `Request_State`. A port can put a folder of ordinary files behind these two.
* A request is under way while state & 3 is not 0, and its data are there when state & 54 (hex) is not 0. Every step of the game that loads asks once a round and goes on in the round in which the answer is yes. If a port reads at once, set the state to 4 and leave the asking as it is.
* The waiting times decide who is next. `Request_Start` gives 60 blanks to every ordinary file, `Request_State` the same when it orders again. A piece of music gets the time its voice can still wait, so it goes ahead when it is short of sound. The first letters, the sound driver's own files and the installation get an hour (34bc0 hex) and come last. The place is found once, when the order is put in, behind all that wait as long or shorter (only while a film reads, the first order of music is taken to the front each time and the film is paused for it): ordinary files come in the order in which they were asked for. The running order is never broken off for another.
* A room is about 650 KB, so nothing has to be read ahead on a PC. The reading thread, its order of importance and the films' buffer can go.
* Numbers in other tools may differ: some leave out empty files and count on. Up to 16 they agree. After that they are lower.

## How sure this is

* **Directory:** 3,118 pairs of neighbours (the directory as number 0 counted), all without a gap. Sizes compared with the game's table in memory and with files unpacked earlier: 141 of 141.
* **Rooms, persons:** the arithmetic is in the code (`Room_FindFile`, `PersonFile_Find`).
* **Bundles:** all 825 read. 8,104 of 8,308 pieces are found byte for byte in the file of the person the key names (counted without the pieces behind a last entry). Of the other 204, 149 are in the bundles 4141 to 4150, 12 in 2869; the rest in 13 more: other versions, not looked into. The last ten bundles, 1716 to 1725 (files 4141 to 4150), are never loaded.
* **Unpacking:** all 3,118 files without films and music: 228,724 pieces, 70,108 different ones, all unpack.
* 183 = attacks of each person (0CPA), 199 = 42 pictures of kind 10; both in the chapter on pictures the first word of the directory (34829314).
