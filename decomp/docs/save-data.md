# The saved game

Everything the game remembers: calendar, flags, variables, party, people. It lies in memory as one block, and goes to the memory card nearly as it is.
Read from the code that writes and loads it, and checked on six real saves, 15 minutes to 30 hours old: both checksums right each time, and
a file unpacked and packed again is the same byte for byte.

    python tools/py/savefile.py FILE [-people] [-flags]      # a save, or a saved memory image of the game
    python tools/py/savefile.py FILE OUT -plain              # unscrambled, to look at or change
    python tools/py/savefile.py PLAIN OUT -pack              # a valid save again

The tool never writes over a file. A changed save has not been tried in the game yet.

## The file

`BASLUS-21262-NN`, NN = 01 to 36, always 176,896 (2b300) bytes. Function in brackets.

On the card this is a folder with three files: the save under the folder's own name, `icon` (a8ee bytes, hex) and `icon.sys` (3c4 bytes, hex). `icon.sys` is written last, and deleted first when a save is overwritten. When `icon` or `icon.sys` is missing, loading refuses the save as damaged, although the list still shows it as good: the list reads only the first 80 (hex) bytes of the save.

| place | |
|---|---|
| 0 | 40 bytes of random numbers |
| 40 | `52537364`, then the version, 5. Anything else is shown as damaged |
| 48 | when it was saved: 0, second, minute, hour, day, month, then the year in 16 bits |
| 50 | number of the save |
| 54 | time played, seconds |
| 58 | variable 60, 16 bits; below 1a, chooses the title in the list. It goes with the place to sleep, not with the chapter |
| 5a | flags 1c6 to 1c9 in the low bits, 1ca as bit 7 |
| 5b | level of the one who leads |
| 5c | the party for the list, five words: person, top byte the picture (record +83) |
| 70 | start value for the first stretch |
| 74 | checksum of 0 to 73 |
| 78 | 8 random bytes |
| 80 | **the saved part**, 870 bytes, see below |
| 8f0 | start value for the second stretch |
| 8f4 | **people**, 131h (305) times 23c bytes, number 0 stays empty |
| 2b270 | start value for the third stretch |
| 2b274 | checksum of 0 to 2b273 and of 2b278 to 2b297 |
| 2b278 | 80h random bytes; only the first 20h are in the checksum |

- **Scrambling** (`Save_Scramble`, 3b3970): three stretches, 0-6f, 80-8ef, 8f4-2b26f. Each word is xored with a key; the key begins with the start value
  behind the stretch and grows by 4c11db7 with every word: the first word is xored with the start value itself. The start values are not scrambled. The same way in and out.
- **Checksum** (`Save_Checksum`, 3b3430): the usual CRC with 4c11db7, highest bit first, start ffffffff, at the end all 32 bits inverted (xor ffffffff; the order of the bits stays). The one of the head is made first and stands in its place when the one of the whole file is made, which covers it and the three start values. Both before scrambling. Loading checks only the one of the whole file, the mark and the version; the list checks the head.
- The list of saves reads only the first 80h bytes of each file, which is why they have a checksum of their own.

## The saved part

At **[37f9b4]** in memory, at 80 in the file.

| place | |
|---|---|
| 0 | settings: bit 0 vibration, bit 1 16:9, bits 2-3 sound, bits 4-5 voices (0 voice and text, 1 text, 2 voice), bits 6-7 battle camera (0 manual, 2 homing); bit 16 the scene to play after a fight or a loading makes the room itself (bit 15 of the script number in `16 fight_setup`; Field_Begin then leaves out the change of room and clears the bit); bit 28 is 0 in fights and set after them, kept over menus; both calendars only run while it is 1 (`Calendar_Runs` 2775a0); bit 29 which calendar counts, bits 30 and 31 whether the first and the second run |
| 4-6 | red, green, blue of the picture, 80 = unchanged |
| 7 | darker or brighter: all three are multiplied by (100h - this) / 80h: 80h leaves the picture as it is. The difference is kept in 8 bits, so 0 gives a black picture, not double brightness |
| 8, c | two calendars, in 1/60 second of game time: 5,184,000 a day, 216,000 an hour |
| 10 | 8192 flags, bit n & 31 of word n >> 5 |
| 410 | 256 variables, whole numbers of 32 bits |
| 810, 820 | place and turn where the player comes back |
| 830 | who leads |
| 834 | party, five of 4 bytes: person (u16), then bit 0 = the marked one (at most one; script command 18 sets it, the pause menu shows a sign on the card), bit 1 = must stay (`Party_Remove` refuses unless forced). On loading the mark is given back only within the first four places |
| 848, 849 | hour and minute of waking up |
| 84a | room to come back to, 10 bits, and way in, 6 bits |
| 84c, 84e | after a fight: scene to play, and which of its scripts; 0 = none. `16 fight_setup` sets them |
| 850, 852 | music: the place that played when it was saved (0 room, 1 fight, 2 scene, -1 none), and the number of the piece in place 2. On loading the number always goes to place 2 (volume 25000); only when 850 is 2 it is played |
| 854 | directions of the four loudspeakers, radians (45, 135, 220, 320 degrees) |

### Variables

Scripts and program share them. "saved part + 458" in other places is variable 18, and so on: (place - 410) / 4.

| number | |
|---|---|
| 0 | a new random number at each reading |
| 1, 7, 9 | scratch: 1 is used by nearly every script, 7 by 26 (also for the wind trap of room 11c), 9 by none |
| 17 | result of a command: the actor made or found (20, d3), what did not fit when giving things (19) |
| 18 | answer of a window, -1 when it is closed |
| 19 | the guild job taken; a window of the field shows it and begins anew at 0 |
| 26 | number of the piece of music the record on the phonograph plays, 0 = none |
| 22-25 | practice, one for each kind of weapon; a combo move can be chosen once the number it needs is reached (3fd4d0). Scripts set them to 340, seldom to 999; a second playthrough keeps them |
| 68 | if set: the only item that can be used; -1 = none at all |
| 64 | checksum of the first stretch (place 74) of the save loaded or written last, not the one over the whole file; the list of saves finds its line by it. Written by the program after everything else is loaded |
| 35 | where Jack is on the map: thousands = which map, the rest = place on it. Set by the first script of a room and, before a menu opens, by Jack_NoteMapPlace |
| 56-59 | one counter for each of four places in the room of file 426: how long the leader has been off its floor kind there (100, 101, 102, 103), in rounds of the script; from 300 on the floor part (EVA_ground01 and so on) moves |
| 60 | title of the save in the list; no count of chapters: in all 13 saves looked at it follows variable 73 (a3 gives 5, 12e gives 9, 2f2 gives 18) |
| 73 | room of the place to sleep |
| 75-80 | place and turn to come back to after a scene in another room |
| 81 | its room |
| 73, 89, 90, 94 | also read by the map in the menu for its marks. Two more the program uses: 30 = time limit of the fight, 52 = Jack's walking pace (0 = 120), which is written as 0 into the file |
| 88 | item at which the list of things in a fight opens; BattleMenu_ChooseItem (203e6a30) writes the one chosen last |
| 91, 92 | games on the four reels: how many were begun, how many were won (four equal signs) |
| 95 | a day of the calendar: when person 181 was last won over or sent off (clock / 4f1a00), -1 = none; their new-day script compares it with today |

### Flags

About 2,100 are changed by scripts, about 2,800 are asked, when a range such as 1c6..1ca counts as one; flag by flag it is about 3,500 each. `storyscript.py -find "flag 394" FOLDER` shows where. What the program itself or thousands of scripts use:

| flag | |
|---|---|
| 0 | a scene is running. Everybody else's scripts look at it first and end |
| 1-61 | short-lived: **all cleared after loading** |
| 63 | short-lived: somebody already reacts to the player; also the answer of `begin` (0a) |
| dc | a fight is on. The program asks it in 36 functions |
| 10a-10e, 113, 399, 1258 | what the first script of a room shall leave out (10a music, 10d people coming in, 10e fade, 1258 background noises ...; [flags.md](flags.md)) because the one before has done it. That script clears them all. 39a is asked beside 399 (both leave out window 5), but that script does not clear it, and no story script on the disc sets or clears it |
| 144 | the night has begun |
| 1c6-1ca | 1c6-1c9 how often the story was played to the end, a number up to 10; 1ca the story is finished in this game |
| 20b-20e | second volty attack, one flag for each kind of weapon |
| 37b, 37c | talking, kicking is locked |
| 394 | Jack kicked the door open instead of knocking |
| 6a4 on | 14 flags (6a4 to 6b1) kept in a second playthrough; the loop goes to a 15th (6b2), but the setter refuses it |
| 708 on | 39 times 3 bits: level of each ability, at most 5 |
| fa0 on | 39 times 8 bits: points in each ability, at most a0 |
| 1f41 | set by the program of the fight |

## People

Record of 23c bytes; in memory each has 370 bytes and this part begins at +c, so `include/battle_data.h` counts c more.

| place | |
|---|---|
| 0, 4 | HP, highest HP |
| 8 | bonus on the highest HP (highest = 4 plus this, at most c); 0 in the file |
| c | how high the highest HP can go |
| 10 | bit 0: a woman; bits 1-3: 1 to 4 for the four dragons; bit 4: a friend now, can be called into the party; the story clears it for those who leave |
| 11 | bits 3-4: 1 = was won over once; stays when he leaves. In the six saves 1, 1, 5, 5, 29 and 30 people have it |
| 14, 18, 1c, 20 | ATK, DEF, EVA, LUK, 16 bits each; the bonus behind each is written as 0 and worked out again |
| 24, 25 | volty gauge, level |
| 26 | number |
| 2c | name, 16 bits a letter (decimal): small letters ASCII + 28, capitals + 34, digits + 41; 1 = space |
| 50 | experience |
| 54, 55 | ailment outside of fights, group |
| 58, 59, 5a | ability, its level, its points |
| 5b | won fights in which this companion was in a link, counted up to 100 (decimal); at 15 Jack learns the ability |
| 5c | money |
| 60 | second amount like money, at most 99,999,999; use open |
| 64 | time of day his plan is at |
| 68 | 4 x 16 bits: place and turn where his figure is put next, used once; only 0 was found written |
| 70 | number of the day plan, 0 = no plan: nothing runs for him, and after a night that leaves him without one his figure goes and his room becomes 0; 1 = the usual life, the story gives the others. Written by Person_SetPlan 389060 |
| 72 | the plan of the day before |
| 74, 76, 77 | who gave the plan; its weight: a lighter one is refused; kind of his model, which is also the picture of him in the list of saves |
| 78 | room, low 10 bits |
| 7a | affection, -1000 to 1000 |
| 7c, 7d | how often spoken to, how often kicked, counted by the scripts |
| 7e | what he is doing now, set by each part of his day |
| 7f, 80 | script values 1b, 1c; no script uses them |
| 81, 82 | how far his own story is; bits of the scripts |
| 83 | how the last duel with this person ended: 0 Jack lost, 1 he did not |
| 84 | 10 places for things of the story, 4 bytes each: number, how many, bits |
| ac | 100 places for all other things, the same way; bit 0 of the last byte = in use or worn |

## Loading, and a second playthrough

`Save_Apply` (title program, 10385380) copies it all back when a save is loaded.

The order: settings, scene after a fight, picture, both clocks and which one runs, waking hour, room, loudspeakers, flags, variables, leader, place and turn. Then the party is emptied, the music is set, the 304 people are copied, and the members of the party join one by one, which starts the effects of what they wear. Last come time played, variable 64 and the clearing of flags 1 to 61 (hex; 97 decimal).

The field then does the rest (`Field_Begin`): it orders the room of 84a and sets flag 0 to 0; with bit 16 of the settings on it orders no room and sets flag 0 to 1 (a scene is running), because the scene makes the room. Then it gives everybody who has a plan the same plan again, with the same weight and giver. Their own clock begins at 0 and the plan is run from midnight to the present time, so the time of the plan in the save (place 64 of a person) has no effect.

When a finished game is started anew (37f9d2 = 6) only this comes over:

- settings and picture,
- abilities (708, fa0) and the flags 6a4, 20b-20e, 128f,
- variables 22 to 25,
- who was won over once (bits 3-4 of place 11). Who is a friend now (bit 4 of place 10) does **not** come over,
- Jack's money, and his things of kind 5 and 7 and the two numbers 26e and 283; those of kind 5 go to person 104h, who also keeps those he had himself,
- how often it was finished.

The calendar goes back to the start: both clocks 0, both run, the first counts. Also copied, as in any loading: time played, hour of waking up, room to come back to, scene after a fight, directions of the loudspeakers, variable 64. Flags 1 to 61 (hex) are cleared here, too. Everything else is new.

## For a port or a mod

- Flags and variables are the whole state of the story. Copy these two blocks and the calendar, and the story stands where it stood.
- Keep numbers and order; scripts name flags and variables by number.
- A port need not scramble, but reading old saves is cheap: about 20 lines, see `savefile.py`.
- Not in the save: what lies in the room, where people stand. Scripts build that again from flags and time of day.
