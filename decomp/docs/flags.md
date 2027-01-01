# Story flags and saved variables
For people who change the story or read a saved game. The full lists are `flags.csv` (every flag that is used) and `variables.csv` (every saved variable).
How the commands look: story-commands.md. Where flags lie in a save: save-data.md.

A flag is one bit, numbered 0 to 1fff in hex. Some neighbours are read as one number; "125b (3 bits)" means 125b to 125d, lowest bit first.
Scene numbers are decimal here: `507.8` is scene 507, script 8. Rooms are hex, V numbers and person numbers are decimal.

Every meaning in the lists is marked:

| mark | what it means | flags | variables |
|---|---|---|---|
| sure | the scripts that set and ask it show it directly | 3782 | 64 |
| likely | concluded from who sets it, who asks it, or from its neighbours | 21 | 6 |
| unknown | used, but the meaning was not found | 0 | 0 |

From bb8 to f9f lie 500 numbers of two bits for things that come back every day (3000 to 3999 in decimal). The daily script empties all of them, but only six are used; the other 494 are free, and a mod can take them.
Uses in developer scripts have their own column in the lists (the part behind `v9 = flag 1f40`, room 3e2, scene 802).

The column `program` is not complete: an empty field does not prove that the program leaves the flag alone (213, 1299, 3a0 and 708 are used by it).
Many waits and door marks are left over: where `set` is 0 and no program is named, a "waiting" or "while on" never happens in the finished game. Such are 70, 71, d2, ef, fd-103, 108, 10f, 15d, 165, 1d8-1db, 1dd, 204, 211, 27e, 66f, 677, 67f, 68c, 6d5, 7bb and 1134.

## The areas
| flags | what |
|---|---|
| 0 | a scene is running, everybody else waits |
| 1-1f | door or examine spot of that number is busy; cleared after loading |
| 63, dc | 63: something already answers the player, also set when a change of program (`0a`) was accepted; dc: a fight is on |
| da, db, 11a8, 213 (2 bits), 1299, 1f41 | the fight program and its scene scripts speak to each other: da, db and 11a8 are the three orders at the end of a fight, 213 the hand-over at its start and end, 1299 the end of a volty scene, 1f41 windows open |
| 6b, d2, ef-fe, 114 | places that wait for a scene, chapters 1 to 7 |
| f4, fc, 22c-22f, 2be-303, 314, 330, 331 | mostly old waits of the director, not used in the finished game |
| 1b7-1c2 | six pause menu entries, two bits each |
| 1c6 (5 bits) | how often the story was finished (4 bits), and a mark for a finished one |
| 1f2-203, 63c-65a, 65b-664 | the quest of scene 416 after the end, and its rooms |
| 305 (3 bits) | side: 0 before the choice, 1 human, 2 nonhuman |
| 34c (2 bits) | 2 = a night was slept |
| 3e8-42d; 5dc-600 | story marks (see below); 5dc + n: area n of the world map is known (n = 0 to 36, the number in the names "Area nn": 0 Radiata, 2 Dova, 34 Fire Mountain, 36 desert) |
| 44c-5db | practice fights: 4 weapon kinds, room for 50 each but only 1 to 20 exist, two bits each: 0 closed, 1 open but not listed yet, 2 can be chosen, 3 won |
| 640-657, 1232-1249 | the 14 travel statues (640-64d, 1232-123f): found; refuse for now. The other numbers belong to statues that do not exist |
| 665-6ff | places and waits of the second half, both sides |
| 698 (4 bits) | days still to wait |
| 3b7-3d4, 6a4-6b1 | commands learned; links learned |
| 708-77c, fa0-10d7 | abilities: level (3 bits), points (8 bits) |
| 7d0-bb6 | things hidden in rooms, two bits each, the last pair is bb6..bb7: 0 there, 3 taken |
| bb8-f9f | two bits each, emptied every day; six have a use, each a thing to be kicked up once a day: bc2 (room 125), bea (room a), f78 (2e4), f7a (280), f7c (333), f7e (26c) |
| 10a-10e, 113, 399, 39a, 1258 | what the first script of a room leaves out while a scene has the room: 10a its music, 10b the light back to normal, 10c setting the room up (script 99, area known), 10d letting people in, 10e fade in, 113 nothing (a dead command), 399 and 39a the name of the place, 1258 background noises (script 298) |
| 1130-11ff | waits and places of chapters 7 to 12 and of the side stories |
| 1197 | a side story is running, others do not start |
| 125b (3 bits) | guild jobs still to be reported |
| 12b8-1344, 1b58-1ce8 | names on the maps: on = the name of the place is still secret and not shown. Flag = number of the place + ecf (places 3e9 to 475, towns), + 1b57 (1 to dd, world) or + 1463 (7d1 to 885, floors), all hex. The game itself only ever sets 12ff, for Jack's House. Scene 433 uses 1344 for something else |
| 1388-1b57 | wild creatures (and a few persons) that are there or not: 230 groups, asked by the creature scripts of the rooms; most are shuffled every night |
| 1d4c-1d6f | guild jobs 1 to 18, two bits each |
| 1f40, 1f81 | developers: 1f40 makes a scene prepare itself, 1f81 lets everybody be won |

## The story director
Many main-line flags are set in one scene and never asked by a room or person. The story director asks them.
It is the script file of "person" 265 (Event): file 1471 of the disc, 74 scripts. It stays in memory.

A script of the director works like this:
1. It looks at its flag. **Is the flag off, the script ends at once**; it does not sleep until somebody sets it. That is why the scene has to restart the director after setting a wait. When the flag goes off later, the script ends too.
2. If it asks for that, it waits until the days in 698 are used up. The daily script takes one off each day.
3. It waits for a time of day, or for the morning after a night in bed (34c = 2). One of them is enough.
4. It waits until Jack is free: no scene, no message, no fight. After a night in bed several scripts skip this.
5. It clears the flag and starts the scene, or it sets a second flag that a room or person asks (7c7, 116a, 1137, 125a themselves stay on then). For 1131, 1164, 1166 and 7cd the scene clears the flag, not the director.

The scripts are in four groups. A scene that sets a wait restarts the director with the group for the current side:
`265 plan 50000h`, then `265 plan 50002h` (before the choice), `50003h` (human) or `50004h` (nonhuman).
So a wait only works on its own side, and a changed scene that sets a wait must restart the director too.

The first group (`50001h`) is old. No script starts it, and in a real save flag 19c ("from 12:00 on: scene 506.8") is still on at 20:34.

## The main line
Stage by stage, with what the player has to do: [mainline.md](mainline.md).
"->" means the next script follows at once or after a fight. In brackets: the flag, then what has to happen.
"Slept" means after a night in bed.

### Before the choice (305 = 0)
| scenes | how the next one starts |
|---|---|
| 500.1-500.5 | [6b] room 182 (Radiata Castle 3rd Floor Hall) |
| 500.7-501.1 | [f1] and [f2] room 31 (Dova Region); [f0] room 14 (Earth Valley); [f3] room 16 (Elder's Residence 2nd Floor) |
| 501.4 | [1150] 2 days, then from 6:00; with one day left a night in bed is enough |
| 501.5, 501.16 | [f5] room 29 (Map Name); [f6] room 222 (Radiata Heliforde Gate Entrance); [f8] room a9 (Radiata Castle 4th Floor Hall) |
| 501.24 | [1161] slept (days are not asked then), or 2 days, then 7:00-21:00 and [f7] room a3 (Trainee's Room) |
| 502.1-502.8 | [696] room 3c (Cuatour Region); [1180] room f8 (Elf Region); [1181] room f9 (Elf Region); [1182] room 43 (Elf Region-Cuatour Region); [1183] room 114 (Nowem Region) |
| 502.9, 502.10 | [1184] talk to Mikey (201); [1185] room 110 (Forest Metropolis 3rd Floor) |
| 502.11 | [11e1] slept, or from 12:00 |
| 502.13-503.1 | [1187] room 84 (Dungeon Stairs) for 503.1; after it [7bd] slept |
| 554.1, 554.2 | [67e] slept 7:00-10:00, or 10:00-18:00 and [67d] room a3 (Trainee's Room) |
| 505, 506.2, 506.12 | [116c] talk to Herz (76), Giske (110), Yuri (111) and Jasmine (115): each takes 1 off the number; Ganz (2) goes on when it is 0 |
| 506.3-506.5 | [1146] room 1fb (Theater Vancoor 2nd Floor); [1147] room 1ff (Theater Vancoor 3rd Floor); [1148] room 201 (Theater Vancoor 4th Floor) |
| 506.6-506.9 | [1155] room 1f8 (Theater Vancoor 1st Floor); [1152] room 204 (Theater Vancoor Basement 1st Floor); [116f] room 1fc (Training Facility) |
| 506.18 (Warrior Guild), 401.1 | [1153] 1 day, then from 7:00 and [1154] room 206 (The Hecton Squad Locker Room), or slept, or from 12:00 |
| 508.1 (Crocogator) | [115d] room fa (Elf Region); [115e] room 25c (Mortal Tree Hallway) |
| 508.3 | [115f] 1 day, then slept or from 16:00 |
| 508.6, 508.7 | [122a] slept or from 19:00; [122b] slept or from 22:00 |
| 508.8 | [1166] slept 7:00-20:00, or 9:00-20:00 and [1167] room 2f2 (Jack's Place) |
| 507.1-507.8 (Sheila) | [116a] two guild jobs reported, 7:00-15:00, then [116b] talk to Thanos (32) |
| 513.1-513.9 | [1179] room 3ac (Blue Town of Water and Wisdom); [117b] room 277 (Abandoned Building Basement); [117d] room 310 (Void Community Torture Room); [7c6] room 2a8 (Vancoor Square) |
| 561.1-561.8 | [7c7] 3 days, 7:00-21:00, Jack not at home, then [7c8] room 2f2 (Jack's Place) |
| 512.1-512.4 | [7cc] room e1 (Ballroom); [7cd] slept, or from 15:00 |
| 512.5, 512.6 | guild job 7 is offered; its last scene 408.4 starts 514.2 |
| 514.2, 514.3, 514.4, 514.1 | [1131] 1 day, then slept, or from 18:00, for 514.4; after 514.1 [1133] slept |
| 515.1-515.7, 516.3 | [1136] room 31 (Dova Region); [1137] 7:00-11:59, then [1138] room 2f2 (Jack's Place), for 516.3; after it [1164] slept, or from 19:00 |
| 516.1, 516.5, 516.6, 516.2 | the choice: 650.1 (human) or 750.1 (nonhuman) |

The scene sets the number of days in 698 itself, so it can be changed there.

### Human side (305 = 1)
| scenes | how the next one starts |
|---|---|
| 650.1 | [686] room be (Radiata Castle 5th Floor Hall) |
| 650.2-650.7 | talk to Jasne (89), who sets [119e]; then slept |
| 650.8-651.1 | [700] room 11d (Wind Valley) |
| 651.2-652.6 | [119c] 1 day, then slept |
| 653.1-653.10 | [681] room a9 (Radiata Castle 4th Floor Hall) on the way; then [685] 1 day, slept |
| 654.1, 654.2 | [69d] slept, or 1 day and from 1:00 |
| 654.3-654.6 | [6fe] room dc (Dichett Region); [6ff] room dd (Fire Mountain) |
| 654.11 | guild job 16 is offered; taking it sets [1198] room 19b (Path of the Spider) |
| 655.1, 655.2 | [119a] 1 day, Jack not at home, then [687] room 2f2 (Jack's Place) |
| 656.1-656.5 | [688] 1 day, then slept. Beside it: [308] room 2e4 (Path of Swords and Wisdom) |
| 657.1-658.7 | [68f] room 187 (Dysett Region) |
| 659.1, 659.2 | [691] room 18c (Dysett Region); [693] and [695] room 189 (Gold Dragon Castle) |
| 660.3-660.7 | the end: 808.1 |

### Nonhuman side (305 = 2)
| scenes | how the next one starts |
|---|---|
| 750.1-750.5 | [665] room 131 (Nowem Region-Tria Region); [666] room 42 (Nowem Region-Cuatour Region); [667] room f9 (Elf Region) |
| 750.6-750.10 | [668] room 13a (Fort Helencia Entrance) |
| 751.1-751.8 | [66e] room f6 (Elder's Residence) |
| 751.9-752.6 | talk to Coco (197) and say yes |
| 752.8 | [672] room 126 (Sediche Region); [679] room 129 (Goblin Haven) |
| 753.4 | [1171] talk to Mikey (201); [1172] room 6f (Algandars Castle); [1173] room 6d (Algandars Castle); [1174] room 6b (Algandars Castle); [1175] room ea (Summoning Room); [1176] room 13d (Fort Helencia Entrance) |
| 424.7, 754.1-754.6 | [7ad] slept, for 754.1; after 754.6 [1286] room fe (Dichett Region-Dorse Region) |
| 436.1, 755.1 | [66c] room dd (Fire Mountain) |
| 755.2-756.10 | [1169] talk to Gawain (10) |
| 417.1-757.1 | [7ac] slept, for 757.1; after it [66d] room 3c (Cuatour Region) |
| 757.2-757.5 | [7ae] when 13 talks are done (counted down in 7b5) |
| 757.6-758.4 | after 758.1 [680] slept, or from 20:00; after 758.4 [69f] slept |
| 759.1-759.8 | [674] room 18c (Dysett Region); [67a] room 18a (City of White Nights); [67b] and [67c] room 189 (Gold Dragon Castle) |
| 760.3-760.7 | the end: 808.1 |

### Scenes nothing starts
For 504, 511, 600 to 606 and 700 to 708 most starts found are developer jumps and the old group of the director. Scripts of 25 rooms hold starts too (room ce script 100: scene 504; room 113 script 100: scene 601); what switches these places on was not followed. Another one: a set of talks of Zane (file 1383, part 1395) starts 708.1; that set belongs to his plan 2, which needs flag 303, set only in 707.1: never picked. All scenes with titles: [scenes.md](scenes.md).
They look like earlier versions; the game uses 650 to 660 and 750 to 760 for the second half. 65 flags are set only in them.

## Story marks 3e8-42d
A mark is set when a scene is reached and stays on. Later scenes set the earlier ones again, so a jump leaves no gap.
The numbers are not in story order: 3f8, 3f9 and 415 (scene 508) come before 3f6 and 3f7 (scene 507). Real saves show the same.

| mark | reached in | mark | reached in |
|---|---|---|---|
| 3e8 | 500.13 | 412, 417, 413 | 512.1, 512.6 |
| 3e9-3eb | 501.1, 501.24 | 3fe, 3ff | 514.2, 514.1 |
| 3ec, 3ed | 502.1, 502.17 | 400, 401 | 515.1, 515.7 |
| 3ee, 3ef | 503.1 | 402 | 516.1 |
| 3f2-3f4 | 505.2, 505.1, 506.2 | 403 | 516.2 |
| 3f5 | 506.18: Jack is in the guild | 418, 414, 42c, 42d | 650.7, 652.1, 653.10, 658.7 |
| 3f8, 415, 3f9 | 508.1, 508.3, 508.8 | 419, 416, 422 | 751.8, 752.8, 754.1 |
| 3f6, 3f7 | 507.1, 507.8 | 3fc, 3fd | 513.1, 513.8 |

3f0, 3f1, 3fa, 3fb, 404-411 and 41a-42a began in the scenes nothing starts. Later scenes still set many of them.

## Recruiting

How each of the 174 companions is won is in [recruiting.md](recruiting.md) and, person by person, in [recruiting.csv](recruiting.csv).
The mark "a friend now" is bit 4 of byte 1c of the record (value d, `ActorValue_IsFriend`); scripts set it in 189 places and take it away in 345, most of them in scene 516.2.

## Guild jobs
Step by step: [quests.md](quests.md).
Job n has its number at 1d4c + 2(n - 1): 0 not offered, 1 offered or running, 2 done, 3 failed or passed by the story.
V19 = the job taken, V20 = the job to report to Thanos, V21 = a job failed, V61 = the pay. Reporting a job lowers 125b.

## Day and time
- The daily script (shared script 0) takes 1 from 698 and empties bb8-f9f. V37 is the day it last ran.
- Every night the program shuffles 1388-1b57 (FlagGroups_Shuffle 381300: groups with bit 0, as many on as before; 187 of the 230), then switches on all 13 flags of group 1c5 (FlagGroups_NewDay 381200); then the new-day script (shared script 1000) sets for many groups how many are on. The groups are in file 182 of the disc: number, flags, how many are on at the start. Command `e1` asks about a group, `e2` sets how many are on.
- Hidden things (7d0-bb6) do not come back, except seven that scene 416 script 26 puts back. Their scripts still hold a part that would refill them, but nothing reaches it.
- V73 is the room Jack sleeps in: 754 is 2f2, his house. V75-V81 are a place to come back to, used when 7bc is on.
- V60 chooses the title of the save in the list: the name of the place, 1 to 21. The save point writes it while Jack stands at it (0 when he leaves), the bed takes it from V73. It is not a count of chapters: in every save looked at it goes with V73: room a3 gives 5, 12e gives 9, 2f2 gives 18.

## Jumping to a point in the story
The developers' way: set flag 1f40, then `scene N` and `start script K kind 1`. The scene sets the marks, clears other waits and places people.
Scene 802 is their chapter menu. By hand, these parts belong together:
- the marks up to that point, and 305 for the side,
- one main wait or place flag from the tables above, the other ones off,
- 698 (days), 125b (jobs), V73 (bed); V19 to V21 = 0; 0, 283 and 1197 off,
- the director's group for the side (see above).

Example, Sheila next: marks 3e8-3f5, 3f8, 3f9, 415; 1166 on; V73 = 754. A real save stands exactly there. Changing a save by hand was not tried.
