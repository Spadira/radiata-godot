# Data for the fight and for the people

Numbers, sizes and words: [README](README.md). Reader: `tools/formats/people.py`.

"Unknown" = the bytes hold something, nobody was found who reads it. "Unused" = the code shows that nobody reads it, or no code asks for the table. "Part" = part of file 206, see [packs.md](packs.md).

## 0CPA: the attacks of a person

File 183 is one packed block (`SLZ`) with a pack in it; the entry is the number of the person or creature, and each entry is an `SLZ` block again. 331 sets, 298 different (decimal). `AttackSet_Load` 203846c0, `AttackSet_ReadRecord` 20385370, `AttackRequest_Take` 203b0e20.

| at | type | name | meaning |
|---|---|---|---|
| 0 | char[4] | | `0CPA` |
| 4 | u32 | version | 20a05. Only the upper 24 bits (20a) are compared |
| 8 | u16 | record_count | |
| a | u16 | | 0 |
| c | u32 | word_place | 0 = none (one file) |
| 10 | u32 | percents_place | |
| 14-3f | | | 0 |
| 40 | | | first record |

A record (`AttackSetRecord`):

| at | type | name | meaning |
|---|---|---|---|
| 0 | u8 | first_key | compared as it is, 0 is no wild card here (see below) |
| 1 | u8 | second_key | kind of model, 0 = all |
| 2 | u8 | third_key | kind of weapon, 0 = all |
| 3 | u8 | motion_count | last motion with an attack + 1 |
| 4 | u8 | combo_size | n, how many motions are in the table of blend times |
| 5 | u8[5] | combo | ff = none |
| a | u16 | length | way to the next record |
| c | u8[n] | link_motions | motion number of each row |
| c + n | u8[n][n] | link_times | time for blending from one to the other |
| then | | | filled with 0 to a multiple of 4 |

Then attacks up to `length`: an `AttackRecord` of 10 bytes, then its hits. The number of attacks stands nowhere: go on until the length is reached. Motions rise.

| at | type | name |
|---|---|---|
| 0 | u16 | motion_number, or the thing in `0IPA` |
| 2 | u8 | hit_count |
| 3 | u8 | element: 0 none, 1 earth, 2 water, 3 fire, 4 wind, 5 as the weapon |
| 4 | u16 | reach, ffff = no limit |
| 6 | u8 | attack_kind: 0 blow, 1 shot, 3 help, 6 miracle that attacks, 7 miracle that helps; 4, 5 and a other attacks, for the scripts one group; 2, 8 and 9 never come into the list of moves a script chooses from (`AiMoves_Build`) |
| 7 | u8 | side, whom it may hit: 0 only the target, 1 only himself, 2 everybody but himself, 3 all other sides, 4 his own side with himself |
| 8 | u16 | helper_person: person it brings along, 0 = none |
| a | u8 | script_number: battle script started with it, 0 = none |
| b-f | | 0 |

`HitRecord`, 3c bytes:

| at | type | name | meaning |
|---|---|---|---|
| 0 | u8 | place_number | which hit, from 0 |
| 1 | u8 | | 0 |
| 2 | u8 | hit_flags | bits |
| 3 | u8 | figure_motion | motion of the figure shown at the hit |
| 4 | u16 | figure_number | figure shown at the hit |
| 6 | u16 | lift_angle | degrees; the sign is turned in memory |
| 8 | u16 | touch_radius | ffff = no limit |
| a | u16 | touch_angle | degrees |
| c | u16 | repeat_time | until it can strike the same one again, 1/60 s. ffff = never |
| e | u8 | striking_parts | which shapes of the figure strike |
| f | u8 | damage_kind | |
| 10 | float | push | at most 10; times 20 (decimal) in memory |
| 14 | float | power | |
| 18 | u16 | sound_number | |
| 1a | u16 | standstill_time | 1/60 s |
| 1c | 4 x 8 bytes | effects | u32 effect (bits 0-11) and value (from bit 12), u32 second value. Effect 0 or -1 = empty, the others move up |

`damage_kind`: 0 none, 1 usual, 3 one point, 4 the power itself, 5 without the defence. `striking_parts`: 4 the first striking part (usual), 8 the other one. `hit_flags`: as +23 of the hit in memory ([objects.txt](../objects.txt)).

Behind the records: at word_place a u32, the commands this companion knows: bit = 1 << command. It is copied to +4c of the body, and `Fighter_Order` (203ae8c0) answers -2 (does not know it) for a command whose bit is missing. With word_place 0 he knows none. At percents_place 10 bytes: 0, 1, 0 (not read), then 13 percents: 5 for being guarded, 4 for a hit, 4 for a hit on a guard (`Percents_Take` 203ae640). Battle scripts ask for them (questions 22 to 24, decimal).

**Traps**

- A motion without a record has no attack. A hit without a record stays empty: compare the number in the hit with the running number, do not simply count.
- first_key is compared as it is, 0 is not a wild card there. Records with 10 or 20 (persons 20 and 1127, decimal) are only taken for a key with that value.
- Several records can fit, and each that is taken replaces the attacks of the one before. A record with 0 for the model (or the weapon) is passed over once one with the exact model (or weapon) has been taken. So the exact one wins, before or behind the 0; among equals the last one wins.
- Persons 1 and 264 (decimal) take the combo from story flags, not from here.
- Loaded sets are shared and count their users.

## 0TPA: commands of the leader. `Commands_LoadTable` 20384390, `Command_ReadDisc` 20385c00
Head: mark, u32 version 10504 (105 is compared), u16 count (30), u16 0. From c on each command has 18 bytes, then its hits (`HitRecord`).
The 18 bytes are an `AttackRecord`, whose first number is the number of the command (1 to 30, decimal), then:

| at | type | name | meaning |
|---|---|---|---|
| 10 | u8 | gauge_cost | |
| 11 | u8 | for_all | |
| 12 | u8 | choice_kind | |
| 13 | u8 | | 0 |
| 14 | u16 | duration | seconds, ffff = without end |
| 16 | u16 | forbidding_ailments | bits |

## 0IPA: attacks made with things. `ItemAttacks_Load` 20384080, `ItemAttack_ReadDisc` 20385b20

Head as in `0TPA`, version 10205 (102 is compared), 46 records (decimal). Each is an `AttackRecord` whose first number is the thing, then its hits. In memory the effect of the thing itself (table 5, +6 and +8) takes the place of the effects of every hit whose first effect word is not 0 here; on the disc it is ffffffff in 55 of 56 hits, which counts as not 0.

## 0DTH: practice with weapons. `Fight_CountUp` 20381680, `MenuStatusMoves_Load` 003fcc20

Mark, u32 version 10001, u16[4 kinds of weapon][11 limits]. 60 bytes.
The numbers (decimal), limit 0 to 10; both copies on the disc are equal:
- one hand: 0, 0, 15, 40, 75, 120, 165, 210, 255, 300, 350
- two hands, and the same for axes: 0, 0, 10, 30, 60, 100, 140, 180, 220, 260, 310
- spear: 0, 0, 20, 50, 90, 140, 190, 240, 290, 340, 390

Move n of the combo (0 to 9) can be chosen once the practice with that kind of weapon is at least limit n, so moves 0 and 1 are free from the start. Limit 10 makes one a master. Practice does nothing else: it does not change the damage.

## 0DEP
Mark, u32 version 10000, s8[16][16]: values 80, 40, 20, -5, -15, -30, 0 (decimal). 108 bytes. No code asks for it. Its meaning is unknown.

## Ranks of things (part 1, entry 9). `PackFile_Entry9` 0031bc30, `ItemSort_Run` 003f6fa0
u16[1024], by number of the thing. Low comes first in the sorted bag. Equal ranks occur.

## Experience (part 5, entry 1). `Level_GiveExperience` 002add90, `Status_ExpTable` 003194b0

s32[3 columns][99 levels] (decimal): the experience needed from level 1 on. The 99 numbers of a column stand one behind the other (it begins 0, 63, 207, 450). Which column a person has: bits 9-10 of +10 of his values. Entries 0 and 1 are equal, the game reads 1.

## Abilities (part 5, entry 2). `Effect_FromSkill` 002df830

50 rows of 18 bytes: s32 effect, s32[5] value on level 1 to 5. Ability numbers begin at 1, so row = number - 1. For the effects 54 and 63 (decimal) the values are floats.

## Growth (part 6). `Level_GiveExperience` 002add90

u8[350 persons][99 levels][5] (decimal): what highest HP, attack, defence, evasion and luck gain **on reaching** that level. Then zeros. Persons begin at 0 (305 to 349 are empty, and so are 73 of the persons 1 to 304, who gain nothing), row = level - 1; all rows up to the level a person starts with are 0.

## Order of people (part 7, entry 1). `PartyList_Sort` 003a1230
u16[306]: place of each person in the fixed order. Every place occurs once.

## 0FDC: the moves of a person (parts 9 to 224)

Each file begins at a sector.

| at | type | name | meaning |
|---|---|---|---|
| 0 | char[4] | | `0FDC` |
| 4 | u32 | version | 10102 |
| 8 | u16 | piece_count | |
| a | 6 bytes | | 0 |
| 10 | | | first piece |

A piece:

| at | type | name | meaning |
|---|---|---|---|
| 0 | u16 | person | |
| 2 | u8 | first_condition | 0 fits everything |
| 3 | u8 | second_condition | kind of model |
| 4 | u8 | third_condition | kind of weapon |
| 5 | u8[5] | usual_moves | ff = none |
| a | u8[12] | move_points | what each move costs, ff = he cannot |
| 16 | u16 | piece_length | way to the next piece |
| 18 | | | SLZ block, kind 3: `RMF1` with 24 lines, name and words of 12 moves |

Trap: the **first** piece that fits wins. Person 20 has a second piece for condition 10. The first piece already fits everything, so the second is never used.

## The basic tables: files 18 to 25

`Archive_Load` 2aa490 orders table n = file 18 + n (decimal), `Archive_Get` 2aa320 gives it. They have no head: the size of a record is fixed in the code. On the disc each of the eight is one packed block (`SLZ`). The game only asks for 0, 1, 5 and 6.

### 0: persons (file 18)
305 records of 23c bytes; record = number of the person, record 0 is empty. A new game copies them to +c of the person in memory (`NewGame_Start` 10382de0), so a place here + c = place in memory. The same bytes are what the game saves (save-data.md).

| at | type | meaning |
|---|---|---|
| 0, 4 | u32 | HP, highest HP |
| c | u32 | how high the highest HP can go |
| 10 | u32 | bits: 0 a woman; 1-3 which dragon; 9-10 which column of the experience he uses |
| 14, 18, 1c, 20 | u16 | attack, defence, evasion, luck |
| 25 | u8 | level |
| 26 | u16 | number |
| 28, 2a | u16 | dagols and experience for the winner |
| 2c | 18 x u16 | name, letters as in the names of things, ended by 0 |
| 50 | u32 | experience |
| 55 | u8 | group, 0 = none |
| 57 | u8 | place in the group, from 1 on: up to 20, in group 8 up to 32. Taken from the values: they are all different within a group, but for group 8 |
| 58, 59, 5a | u8 | ability, its level, its points |
| 77 | u8 | kind of model |
| 7a | s16 | affection |

All else is 0 in the file and filled by the game, the 110 places for things too.

### 1: creatures (file 19)

206 records of 6c bytes. The first 50 bytes are laid out as for persons; 10: bits 1-3 element, 5-8 variant. 24: u8, the volty gauge (0 to 100) the creature brings into a fight; it only counts when the creature leads its side, all others of the side use the gauge of their leader: 1 for 25 creatures, 0 for the others. 50: 3 bytes, resistance to ailments 1 to 10, two bits each. 54: five things of 4 bytes (u16 number, u8 how many, u8 mark). 68: u8 chance in percent.

**Trap:** the record is not the number. Start at number - 1000 (decimal) and go up until number and variant fit; none fits = take variant 0.

### 2 and 4 (files 20, 22)
100 bytes of zeros each. Unused.

### 3 (file 21)
187 records of 1c bytes, only the first byte is not 0 (10 to 80, decimal). Unused: the title orders it, nobody asks for it.

### 5: things (file 23)
1,024 records of 1c bytes; record = number of the thing.

| at | type | meaning |
|---|---|---|
| 0, 2 | u16 | figures of the thing for the two sides |
| 4 | u8 | unknown. Weapons 0 to 26, armour 32 to 35 or 1 (30 of 259), ornaments 38 to 50 or 1 (20 of 95), things of the story mostly 93 or 100 (decimal) |
| 6 | u16 | bits 0-11 effect, 12-15 its group |
| 8 | 4 bytes | value of the effect |
| c, 10 | s32 | price, price when sold |
| 14 | u8 | bits 0-3 sort, 4-7 kind |
| 15, 16 | u8 | where, on whom it can be used; what can be done with it (shops.md) |
| 18 | u32 | by kind: weapon, armour, ornament: values in bits; book: its flag; record: its music (shops.md) |

### 6: names of things (file 24)

1,024 names of 2a bytes: 21 letters of 2 bytes, ended by 0. Name 894 (decimal) fills all 21 and has no 0. 1 = space. The rest in decimal numbers: small letters = ASCII + 28, capitals = ASCII + 34, digits = ASCII + 41. Other signs: place in the list of file 26, piece 10 (from 0), + 16; from place 240 on see [texts.md](../texts.md), "Letters".

### 7 (file 25, 0MPA)
Unused: no code asks for table 7 or for these letters. Head: letters, version 103 in the upper 24 bits, u16 5 groups, u16 1c, u32 0, a byte for each group (4, 7, 6, 6, 4), 3 bytes 0. From 18 on 5 x 6 + 1c records of 44 bytes: u32, u32 a, 4 bytes, two floats (1 and 30), 3 x 0, u32 kind, 0, 4 x u32 ff, u16 number, u16 0, three u16 numbers, u16 0. What they were for is unknown.

## Vibration (VIB, file 181)

`Vibration_PlayEntry` 315830, `Vibration_Update` 3154b0. No script on the disc uses it.

| at | type | meaning |
|---|---|---|
| 0 | 4 bytes | `VIB`, 0 |
| 4 | u32 | size of the steps |
| 8 | u32 | 0 |
| c | u32 | way to the next list, 0 = the last |
| 10 | steps | |

**Step**, u32: byte 0 strength of the big motor; bit 8 small motor on; bits 16-30 time; bit 31: orders follow. **Order**, u32: bits 0-27 value, 28-30 kind (0 repeat: 0 = stop, fffffff = for ever; 1 speed in 1/4096; 2 value), bit 31: the last order.

## Groups of flags (RCP, file 182)

`FlagGroups_File` 381a40, `FlagGroup_Find` 381b50. 0: `RCP`, 0; 4: version 0, 1, 1, 1 (hex word 10101); 8: u32 count (230, decimal). From c on:

| at | type | meaning |
|---|---|---|
| 0 | u16 | number of the group |
| 2 | u8 | bit 0: shuffle, as many stay on as were on |
| 3 | u8 | bits 0-6: 1 all on, 2 one more at random; bit 7: after a change of room, else at night |
| 4 | u16 | how many flags |
| 6 | u16 | how many are on at the start |
| 8 | u16 each | numbers of the flags |

Then up to a multiple of 4. **Trap:** "on at the start" can be more than there are flags: then all are on. The groups are searched by number, they are no array.
