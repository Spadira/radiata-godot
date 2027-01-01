# Creatures: which number is which monster, and where it is met

Table: creatures.csv. Made from the disc (USA) and the game's code; behaviour was not watched in a running game.
Level and HP of 19 of them were compared with fights in saved memory images: all the same.
Creature numbers are decimal, rooms, flags and addresses hex, flag groups decimal (as in flags.csv).

## How a number is looked up

| step | where | what happens |
|---|---|---|
| name | PartText_Person 3238d0 | 1-130h: the person's data. 1001-1176: basic table 1 (disc file 19). Any other number has no name. |
| record | Fighter_BodySetUp 203b04a0, Stats_Init 203bbae0 | basic table 1, 6c bytes a record: starts at record number - 1000 and goes up until number (+26) and variant (+10, bits 5-8) fit; none fits = variant 0 |
| variant | Cmd17_FightMember 2cbb80, Fighter_Init 2038a8e0 | bits 16-20 of the third word of the fight order |
| model | PersonFile_Find 2a9b90 | file 511 + number (1001-1176); file number - 312 (2001-2250) |
| window about an enemy | EnemyInfo_Fill 203e2000 | name, level, HP (a mark of the fighter hides it), element of its defence, and what its hits can do (up to 14 effects) |

Record: +0 HP, +4 most HP, +10 bits 1-3 element and 5-8 variant, +14 attack, +18 defence, +1c evasion, +20 luck, +25 level, +26 number, +28 dagols, +2a experience,
+2c name, +50 resistance to ailments 1 to 10 (two bits each: 25, 50, 100 %), +54 five things of 4 bytes (number, how many, mark; the mark is 1 in all 142 entries), +68 chance in percent. Behind the last figure stands the next number: 1017 has two records, 1152 four.

**Drops** (203830b0, 20383b30, 20383c20): each thing in the list is rolled for by itself with the same chance, twice as
often while +248 of the rewards of the fight (module 4, +24) is above 0. Once a creature has been robbed, none of its ordinary things drop any more, whichever was stolen; things that raise a value and records still do.

**Rooms.** Script 99 of kind 2 of the room's file (206 + room) loads and places them. The order that loads a creature names its behaviour set, a number inside part 7 of the creature's own file. Many rooms ask first which side the story is on: while flag 27b is on (second half on the nonhuman side, from 752.6) guards stand in rooms such as 2 to 5, 8, d, 2e, 31, 3c and 3f, while 27c is on (second half on the human side, from 652.1) orcs, goblins and elves stand in rooms such as 71, ec to ef, f8 to fa, 113 to 117, 120, 123 to 128 and 14a to 14d, and then most ordinary creatures of these rooms are left out; both stay on after the end. Not every place whose flag is on is filled. While the script sets the room up it leaves a creature out when Jack stands within 300 of its place at that moment (1313 places; within 500 for 1018 in fa, 1048, 1065 in 71 and 186, 1096); in some rooms 1020 to 1022, 1047, 1084, 1131, 1132, 1145, 1153, 1158, 1162 and 1168 are placed without this question. For some there is a highest number at one time (v8 counts down), in the order of the script: 1001 1 in ee and ef; 1003 1 in f9; 1009 3 in 56, 2 in 59 and 60; 1015 2 in 36, 1 in 37; 1017 3 in 113, 2 in 42; 1019 2 in 113; 1021 2 in 48, 3 in 4d; 1022 2 in 48, 3 in 4d; 1023 1 in 113 and 125, 2 in 3f; 1043 3 in 123, 2 in 116, 120 and 124 to 126; 1052 5 in 4, 2 in 78; 1053 2 in f8 and f9; 1057 2 in ed; 1155 2 in 132 and 139; 1156 2 in 31; 1163 2 in 123; also 1012 1 in 123, 125 and 127 (the larvae), 1056 1 in 6, 136 and 137, 1124 2 in 117, 1132 3 in 56.
v1 picks the line-up of the fight. To read these scripts: `tools/py/storyscript.py ISO 1520` (511 + number of the creature); what their questions mean is in [story-scripts.md](story-scripts.md), conditions 6 (distance) and 9 (direction).

**Meeting it.** Script 1 of the set moves it, script 10 (kind 2) starts the fight. Piece 4 answers when it is spoken to, piece 5 when it is kicked (Script_File 2c6010, kinds d and c).

**Beaten, and back again.** Each place has a flag; the room's script places the creature only while it is on. A won fight clears the flag of the one creature that was met (the room's script notes its number with command `e0`, and `Field_Begin` 384ed0 clears it on the way back; nothing in the scripts does it), not of others that joined in; losing or running away oneself leaves it on, but when the enemies all run away it counts as won. The flags lie in groups (flag_groups). At night a group with the shuffle bit first deals the flags that are still on to places at random, as many as before; then the shared new-day script (number 1000, kind b, file 184) sets groups back to the number of flags they start with (+6), at random places. It names 166 groups, but 13 of them (9, 12, 14, 15, 16, 19, 21, 26, 52, 58, 91, 382, 389) are not in file 182; of the 153 that are, 151 are filled every night, group 452 only every 15th day, group 450 (tsuchinokos) every 10th. Creatures of these groups come back, often in other places. The other 77 of the 230 groups are never filled up again, by no script and by no code: what is beaten there is gone until a new game, those left over are only shuffled. The program could also do it by the kind of a group (1 all on, 2 one more), but in file 182 no group has kind 2 and only group 453 has kind 1. The program knows a mark 80 for groups that are dealt at each change of room instead, but no group on the disc has it.

**Beaten once and for all.** Groups with creatures one can fight that are never filled up again. All places of 1004 Tusky Mammoth (48, 326), 1011 Killer Queen (451), 1012 Deathclover (90, 101, 346), 1050 Greek Tortoise (324), 1052 Goblin Elefant (342), 1075 Gold Box Turtle (337), 1076 Lemon Box Turtle (334); some places of 1017 (351), 1019 (310: one of the two in d that fight on a touch), 1023 (322), 1037 (330, 341), 1042 (332, 347), 1043 (332), 1044 (291), 1046 (309), 1047 (327, 470), 1048 (350), 1057 (57), 1065 (329, 349), 1096 (458), 1136 (308), 1157 (95). The Killer Queen also needs flag 1254, which the new-day script draws anew each day with 20 percent. While flag 392 is on (the tsuchinoko effect of a worn thing) the script doubles group 450 each new day, from the number that is on; none on stays none until the 10th day.

## How they behave

- **A, attacks:** sees Jack when he is in front of it (90 degrees to each side; Hellraiser 32, the cells 1146-1151 120, both Robo Dwarfs all round) and near (mostly 500), runs after him and
  gives up when he is too far from its own place (mostly 800). Touch or kick starts the fight.
- **K, peaceful:** the lines for hunting are in the script but are never reached. Only a kick starts the fight.
- **T:** a touch or its own script starts the fight, without a hunt.
- No letter: no fight can start there. Birds fly off when Jack comes near. No creature on foot runs away from him.

**A hunter in full**, after script 1 of set 1 of 1009 (lengths in cm; 1002 and 1015 use the same numbers). It asks all this in every picture:

1. It turns by a random multiple of 15 degrees (15 to 165, to either side), at most 3 degrees per 1/60 second, and walks meanwhile (motion 3), until it has turned; the 400 and walls are not asked in this part. Then it walks on straight ahead for up to 239 pictures more. This second part ends early when it is more than 400 from its own place, when it did not move in the last picture (bit 7 of its word +c off), or when ANY wall of its piece of ground lies straight ahead, however far (the question goes 65535 far): then it stops after one picture.
2. It stands (motion 1) for 0 to 239 pictures. If it is then more than 400 from its own place it walks back until it is within 64. Then from 1 again; after a walk back it first stands once more (0 to 239 pictures).
3. If Jack is within 500 and not more than 90 degrees to either side of where it looks, it runs (motion 4) towards him, turning at most 3 degrees per 1/60 second. A wall is not asked for at this moment, only during the hunt: with a wall between the two it still runs straight at him as long as it moves; only when it is stuck (a wall between and not moved in the last picture) it runs 45 degrees to one side, or, if a wall lies within 50 there, to the other, until no wall is between them.
4. It gives up when Jack is more than 800 from **the creature's own place**, or it is itself, or no way past the wall is free, or effect 126 begins, or a scene or a message begins or Jack is busy (bits 0, 3, 4 of his word +c). How far Jack is from the creature does not matter once it hunts. It walks home until it is within 100; if Jack is within 500 on the way, without a wall between and both within 800 of its place, it turns to him and hunts again.
5. When it is touched (value 3c of `own`), or kicked, at any point of this, script 10 starts the fight. A touch does not count while Jack plays motion 8, a scene or a message is on, or bits 0, 3 or 4 of his word +c are on; a kick is asked for without any of this. Asleep only the kick is asked. While a scene, a message or a change of room is on it neither sees nor starts anything.

The fight is a **surprise** (first bit of `fight_setup`) when at that moment Jack has his back to the creature, but only where script 10 asks for it (115 of the 143 such scripts; the other 28, such as 1017, 1037, 1042, 1043, never give one): the creature lies within 46 degrees to either side of straight behind him. The numbers stand in the script of each creature: 1019 also uses 800 for seeing, and 300 instead of 400 for its walks in some sets. 1017 never hunts (the unused lines in it have 500 and 800 too, one set 300 for walks); its 200, 400 and 600 belong to other scripts: in d and 31 it pulls the cart of person 176: it stands still while Jack is within 200 and less than 30 degrees off its line of sight; when he is farther than 600 away it stops, 176 calls him and the script makes him run back until he is within 400. No scene is started.

- Many sleep: awake 7:00-19:00, or 19:00-7:00 (Crunchy Shell). Asleep they do not hunt; a kick still starts the fight. Each
  one shifts the hour by up to 30 minutes at random. Owls and the bats on a fixed way are there 19:00-7:00, the other birds are gone from 19:00 to midnight. The Fennec Fox in room 230 is there from 16:40 to 22:20.
- Bats (1019) on a fixed way: of 42 places only the two in room d with v0 = 20483 react to a touch, the others never fight.
- Effect 126 (flag 1cb) makes the hunters and birds ignore Jack.
- Goat in room 6f (1017, set 8), only in the demo for the E3 fair (flag 1d2..1d4 == 3), never in the game: kicks are counted in 129c-12a1. The 16th starts a fight with Mr. Yamagishi, level 99.
- Smilodon (1001): variants 1 and 2 carry Smilodon's Fang (60 and 5 percent). Which one comes hangs on flags 29c and 1e7
  and on having two fangs already.

## Columns of creatures.csv

One row for each record, so a number with variants has several. The columns from behaviour to fight_when_met stand only in the
row of variant 0. Empty = nothing found, or not sure.

| column | meaning |
|---|---|
| kind | fighter; animal = record with 1 HP (birds, fish, beetles), never in a fight; thing = 2001-2248 |
| name | as the game shows it, (m) (f) for its signs. For things: names of the nodes inside the model, not a name of the game |
| variant, record | which record; its place in basic table 1 |
| element | bits 1-3 of +10: 1 earth, 2 water, 3 fire, 4 wind |
| experience, dagols, drop_chance, drops | see above |
| behaviour, hours | [room:places] behind each when it is not the same everywhere |
| rooms | room:places. A place is one line-up in the script; flags decide whether it is filled |
| flag_groups | group (on at the start of a day, of how many flags). More on than flags = all on |
| conditions | other things that keep it away. Left out: flags 283 and dc, which nearly all ask. N.own_story = how far the own story of person N is (script value 12, record +8d); V73 = the room Jack sleeps in (754 = Jack's Place) |
| fight_when_met | members. 1009 = variant 0, 1062v1 = variant 1; (50%) = comes with that chance |
| joins_fights_of | whose fights when met it takes part in as well |
| story_fights | fights begun by a scene, a person's file or a room's script; * = scene not marked as used in scenes.csv |
| scenes | scenes.csv names it, with or without a fight |

## Numbers above 2000

Not creatures but things: files of 4 to 50 KB (18 of the 248 are larger, 2044 has 1.3 MB) with a shape, a picture and a body to bump into, no motions. 2045 knife, 2103 crate,
2212 barrel, 2213 cloth, 2215 warp point, 2219 magic circle, 2220 letter, 2224 bucket, 2227 sack. 2128-2203 are signs and stones.
2249 and 2250 have no file. They have no record; the battle code treats 2000 and up as things (203b8520).

## By area

Letters behind the number: A, K, T as above. Both = it depends on the place. Rooms by their name in rooms.csv.

| area | rooms | creatures |
|---|---|---|
| Nuevo Village | 1 | 1024 Rooster |
| Septem Region-Adien Region | 2 | 1009A Giga Ant, 1020K Carnivorat, 1037K Birdcage Insect, 1042K Rolly Polly, 1055 Fennec Fox, 1061A Female Knight, 1063A Light Guardsman |
| Dova Region-Adien Region | 3 | 1009A Giga Ant, 1019 Ripple Bat, 1037K Birdcage Insect, 1042K Rolly Polly, 1063A Light Guardsman, 1120 Beetle, 1136AK Bubu |
| Dorse Region-Adien Region | 4 7 | 1009A Giga Ant, 1020K Carnivorat, 1037K Birdcage Insect, 1042K Rolly Polly, 1052K Goblin Elefant, 1061A Female Knight, 1063A Light Guardsman, 1136A Bubu, 1143A Green Goblin |
| Ocho Region-Adien Region | 5 | 1009A Giga Ant, 1037K Birdcage Insect, 1042K Rolly Polly, 1061A Female Knight, 1063A Light Guardsman, 1130A Green Orc |
| Adele's Residence | 6 | 1056 Buta |
| Adien Region | 8 a | 1009A Giga Ant, 1019A Ripple Bat, 1020K Carnivorat, 1042K Rolly Polly, 1061A Female Knight, 1063A Light Guardsman, 1136A Bubu |
| Dova Region | d 2e-31 | 1009A Giga Ant, 1017 Ivory Goat, 1019T Ripple Bat, 1030 Owl, 1031 Red Crow, 1046A Tall Beast, 1047T Twin Horn, 1057A Spray Snake, 1062A Male Knight, 1063 Light Guardsman, 1064A Heavy Guardsman, 1120 Beetle, 1136AK Bubu, 1156A Burglar |
| Earth Valley | 14 | 1140 Dwarf |
| Cuatour Region | 36 37 3c 3f | 1005K Tsuchinoko, 1015A Blauniebel, 1019A Ripple Bat, 1023AK Hunterwolf, 1030 Owl, 1036 Sparrow, 1063 Light Guardsman, 1079A Round Knight, 1117 Butterflyfish, 1119 Water Strider, 1124 Butterfly, 1125 Dragonfly |
| Tria Village | 3d 3e 40 | 1024 Rooster, 1029 White Cat, 1030 Owl, 1080A Round Knight, 1088A Apprentice |
| Nowem Region-Cuatour Region | 42 | 1015 Blauniebel, 1017K Ivory Goat, 1019 Ripple Bat, 1023K Hunterwolf, 1037 Birdcage Insect, 1124 Butterfly, 1142A Dark Elf |
| Elf Region-Cuatour Region | 43 | 1015 Blauniebel, 1023K Hunterwolf, 1037K Birdcage Insect, 1125 Dragonfly |
| Livingrooms (48 Elder, 4a Tarkin) | 48 4a | 1021A Pararat, 1022A Militarat |
| Barn | 4c 4d | 1021A Pararat, 1022A Militarat, 1104 Bison |
| Dysett Region-Septem Region | 4f | 1064 Heavy Guardsman |
| Septem Region | 50 56 59 60 | 1002A Smilodon(f), 1004K Tusky Mammoth, 1005K Tsuchinoko, 1009A Giga Ant, 1015A Blauniebel, 1019A Ripple Bat, 1033 Leaping Crow, 1050K Greek Tortoise, 1055 Fennec Fox, 1132 Blood Orc, 1166A Hollywoody |
| Septem Cave | 51-55 57 58 | 1009A Giga Ant, 1011K Killer Queen, 1013A Poisonous Lizard, 1014A Ice Lizard, 1019A Ripple Bat, 1037K Birdcage Insect, 1039A Giga Hopper, 1054A Mist Frogger, 1154A Iceburg |
| Algandars Castle | 62-6f 7e e6-e9 | 1133A Hellraiser, 1134A Grim Reaper, 1135A Darksoul, 1138 Subordinate Mage |
| Desneuf Region | 71 | 1016K Shell Lizard, 1047K Twin Horn, 1065A Therosaurus, 1131A Blood Orc, 1132A Blood Orc |
| Borgandiazo | 72-77 | 1129 Green Orc, 1131A Blood Orc, 1132A Blood Orc |
| Dorse Region | 78 79 14a-14d | 1005K Tsuchinoko, 1007T King Serpent, 1012K Deathclover, 1019A Ripple Bat, 1031 Red Crow, 1032 Blue Crow, 1033 Leaping Crow, 1052K Goblin Elefant, 1058K Dagol Tortoise, 1074A Zerotone, 1120 Beetle, 1122 Stag Beetle, 1123 Gold Beetle, 1143A Green Goblin, 1153A Pointura, 1157A Trent |
| Shangri La | 7a | 1126 Goblin Elefant |
| Radiata Castle, all halls | 8c-8e 90 91 94 96 9a 9b 9d 9e a5 a8 a9 ac b4 b8 bc be c9 cb ce da 182 | 1061 Female Knight, 1062 Male Knight, 1064 Heavy Guardsman |
| Training Facility | d0 | 1063 Light Guardsman |
| Dichett Region | dc | 1010A Flame Ant, 1044A Flame Lizard, 1131A Blood Orc |
| Fire Mountain | dd | 1010A Flame Ant, 1044A Flame Lizard, 1131A Blood Orc, 1132A Blood Orc |
| Parsec's Chamber | de | 1005K Tsuchinoko |
| Summoning Room | ea | 1152 Crystal Ball |
| Desneuf Region-Ocho Region | ec | 1128A Green Orc, 1129A Green Orc, 1155A Skullhead |
| Ocho Region | ed-ef | 1001A Smilodon(m), 1004K Tusky Mammoth, 1005K Tsuchinoko, 1033 Leaping Crow, 1047K Twin Horn, 1057A Spray Snake, 1064 Heavy Guardsman, 1065A Therosaurus, 1128A Green Orc, 1129A Green Orc, 1130A Green Orc, 1155A Skullhead |
| City of Flowers | f0 | 1141 Light Elf |
| Elf Region | f8-fa | 1003A Colossalizard, 1005K Tsuchinoko, 1018A Crocogator, 1031 Red Crow, 1037K Birdcage Insect, 1053A Bubble Frogger, 1059A Whip Turtle, 1060A Crunchy Shell, 1075K Gold Box Turtle, 1106 Tree Frog, 1107 Common Toad, 1114 Goldfish, 1117 Butterflyfish, 1118 Bichir, 1119 Water Strider, 1125 Dragonfly, 1141A Light Elf, 1159A Gobpakken |
| Dichett Region-Dorse Region | fe | 1044A Flame Lizard, 1120 Beetle, 1143A Green Goblin |
| Storeroom | 112 | 1046 Tall Beast |
| Nowem Region | 113-117 120 | 1005K Tsuchinoko, 1006A Big Jaws, 1017K Ivory Goat, 1019 Ripple Bat, 1023A Hunterwolf, 1030 Owl, 1031 Red Crow, 1032 Blue Crow, 1037K Birdcage Insect, 1042K Rolly Polly, 1043K Speckled Bug, 1076K Lemon Box Turtle, 1108 Gecko, 1112 Char, 1113 Ghar, 1124 Butterfly, 1137 Copperfish, 1141 Light Elf, 1142A Dark Elf, 1153A Pointura, 1157A Trent |
| Sediche Region-Nowem Region | 11b | 1006A Big Jaws, 1043K Speckled Bug, 1069 Wolf, 1124 Butterfly, 1142 Dark Elf |
| Wind Valley | 11c | 1063 Light Guardsman, 1064 Heavy Guardsman, 1145K Living Totem, 1158A Skypulsar, 1168A Thunderwolf |
| Sediche Region | 123-128 | 1012K Deathclover, 1023AK Hunterwolf, 1042K Rolly Polly, 1043K Speckled Bug, 1144A Black Goblin, 1163A Matango |
| Nowem Region-Tria Region | 131 | 1019A Ripple Bat, 1036 Sparrow, 1124 Butterfly, 1125 Dragonfly, 1153A Pointura |
| Tria Region | 132 136 137 139 | 1005K Tsuchinoko, 1016 Shell Lizard, 1019 Ripple Bat, 1030 Owl, 1033 Leaping Crow, 1036 Sparrow, 1056 Buta, 1080A Round Knight, 1124 Butterfly, 1125 Dragonfly, 1155A Skullhead, 1165A Willow |
| Solieu Village | 138 | 1029 White Cat, 1030 Owl, 1036 Sparrow, 1056 Buta, 1080A Round Knight, 1138A Subordinate Mage |
| Fort Helencia | 13a-13c 13f | 1019 Ripple Bat, 1021A Pararat, 1022A Militarat, 1036 Sparrow, 1063 Light Guardsman, 1124 Butterfly, 1125 Dragonfly |
| Goblin Cemetery | 153-15c | 1019A Ripple Bat, 1021A Pararat, 1022A Militarat, 1037K Birdcage Insect, 1039A Giga Hopper, 1084A Bone Goblin, 1153A Pointura, 1162A Phantom |
| Coliseum Locker Room | 180 | nobody (1064 waits for flag 74, which only the unused scene 504.1 sets) |
| Dysett Region | 186 187 | 1033 Leaping Crow, 1048K Mount Tortoise, 1065A Therosaurus, 1166A Hollywoody |
| City of White Nights | 18a | 1146A Fire Cell, 1147A Aqua Cell, 1148A Wind Cell, 1149A Earth Cell, 1150A Dark Cell, 1151A Flash Cell |
| Path of the Spider | 190-1a4 1a8-1b2 | 1022K Militarat, 1041K Oily Bug, 1090A Mud Pawn, 1091A Mud Fighter, 1092A Mud Mage, 1093A Hemud, 1094A Shemud, 1095A Mud Bone, 1096T Mud Dile |
| Dwarf Tunnel | 1b8-1bb 1bd-1d2 | 1020K Carnivorat, 1022A Militarat, 1072A Robo Dwarf B, 1073A Robo Dwarf R, 1167A Flash Monkey |
| Radiata Lupus Gate Entrance | 1f4 | 1009A Giga Ant, 1042K Rolly Polly, 1129 Green Orc, 1141 Light Elf, 1142 Dark Elf, 1143 Green Goblin |
| Yellow Town of the Sun and Glory | 1f5 | 1063 Light Guardsman |
| Radiata Heliforde Gate Entrance | 222 | 1009A Giga Ant |
| Radiata Echidna Gate Entrance | 224 | 1165A Willow |
| Distortion Corridor | 226-22f 249 24b 265 268 278 | 1160A Black Tiger, 1161A Whirlwind, 1164A Holy Quetzal, 1169A Crystaria, 1170A Shrine Knight |
| White Town of Stars and Faith | 230 | 1055 Fennec Fox |
| Waldo General Store | 239 | 1001 Smilodon(m), 1026 Chick, 1031 Red Crow |
| Path of Insanity and Fanaticism | 26c | 1028 Black Cat |
| Shrine of Fray | 27a-27f 282 283 285-287 289 2a0 | 1027A Ogre, 1160A Black Tiger, 1161A Whirlwind, 1164A Holy Quetzal, 1169A Crystaria, 1170A Shrine Knight |
| Path to the Beast Pit | 280 | 1028 Black Cat |
| Cafeteria | 293 | 1020K Carnivorat, 1021AK Pararat, 1022AK Militarat |
| Dragon Lair Cave | 2a7 2b2 2b3 2c2 2c4 2c5 2cc 2d2 2d5-2d7 2de-2e1 2f3 2f4 | 1146A Fire Cell, 1147A Aqua Cell, 1148A Wind Cell, 1149A Earth Cell, 1160A Black Tiger, 1161A Whirlwind |
| Lyle's Mansion | 2e3 | 1045 Cute Dog |
| Path of Swords and Wisdom | 2e4 | 1029 White Cat |
| Void Community Torture Room | 310 | 1020 Carnivorat |
| Black Town of Night and Lust | 333 | 1029 White Cat |

## A boss one cannot hit: the Archdemon

In the scenes 404.2, 424.5 and 811.2 he stands with eight Crystal Balls (1152, two of each variant 0 to 3 = fire, water, earth, wind). Hitting him is not possible; one beats him by breaking the balls:

* Script 2 of set 20 in his own file (started by `FigureEffects_Update` 203a5140 once he is shown) gives him effect 93, so nobody can aim at him, and effect 94 with the value 9: only an attack of kind 9 works on him.
* The only attack of kind 9 on the disc belongs to the Crystal Ball, for motion 19 (decimal), and that is the motion of falling defeated. The script of this motion makes figure 4136 as a missile of the ball with the Archdemon as its target (`d0 fighter`). It takes the attack of the motion that plays: power 666, damage kind 4 (the power itself), only the target.
* 8 x 666 = 5328, and that is exactly his HP. All eight must fall, and then he does too. After the fourth ball (2664 HP, 50 percent) he changes: script 3 of his set 20 lays another motion over his own for good, and from then on his battle script, each time it chooses an attack, takes attack 3 (motion 28, decimal) in 40 of 100 cases before it looks at the distance.

A port needs all four parts together: set 20, the two effects, the script of the falling motion and the attack that belongs to it. With only the effects he can never be beaten.

## Open

- 22 named creatures stand in no room, no fight and no scene that was found: 1025, 1066, 1067, 1070, 1071, 1077, 1078, 1081, 1082,
  1097-1103, 1109-1111, 1115, 1116, 1121. 1171-1176 have records without a name. Whether they are leftovers is not proven. 1035 (Crow) stands in the scripts of rooms 1, 4 and 5, but they jump over it: it is met nowhere either.
- Behaviour set 20 is the set for fights, not a behaviour in the field. Its scripts: **1** loads what the fighter needs (helper figures from 4001 on, or a second creature it calls) and waits for it; **2** runs once the figure is shown (lasting effects, idle motions, a pose by state, effects at half HP); **3** is the entrance of a creature called for help: it appears, plays a motion and joins with `fighter` (in 1074, 1089 and 1158 the idle loop); **8** (1128, 1132) lets the mount vanish when the rider gets off. 67 creatures have scripts but no such set; 25 more (nameless ones, 1066-1068, 1077, 1081, 1082, 1097-1099, 1101-1103, 1109-1111, 1115, 1116, 1121, 1139) have no part 7 at all.
- Bits 24 to 27 of the third word of a fight member: 24 = load the voices of this enemy (sound set 10000 + person, two places), 25 = never misses by chance, 26 = the fight has no consequences for him (only in the practice fights of scene 800), 27 = HP filled up at the start.
- 1063 and 1064 in room 11c have a fight in their sets (1063: 2, 3; 1064: 30, 31) that nothing starts: none of their own scripts does, and no script of the disc starts script 10 of another actor.
- 1012 set 3 (rooms 123, 125, 127) are the three larvae Polpo (231) asks for: spoken to, one fades away, clears its flag (1a4a, 1a4b, 1a49) and counts up his own story; at 4 he has all three.
- Behaviour comes from reading scripts by program. The check of 20 random rows (20 right) covered records, drops, model,
  rooms, groups and members of the fight, not behaviour, hours, chances, conditions or story fights.
