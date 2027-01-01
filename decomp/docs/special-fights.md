# Fights with rules of their own

For whoever rebuilds the game: every creature and every fight that does not simply go on until one side is down.
Read in the scripts of the disc and in the code, not played. Ordinary creatures and fights are not listed: 43 of the creatures 1001 to 1070 and 89 of those up to 1176.
Numbers of persons, creatures and scenes are decimal, rooms hexadecimal; "300/60 s" is a time in the game's unit. How a fight begins and ends: [fight-course.md](fight-course.md). The scripts of fighters: [battle-scripts.md](battle-scripts.md). Effects by number: [effects.md](effects.md). "Variant" is one of several creatures with the same number, "clothes" the kind of model.

**What a port needs more than an ordinary fight**

* The scripts of set 20 in the file of a creature, and command `d5` that gives lasting effects.
* Scripts of motions that make fighters or missiles, also the motion of falling defeated.
* The mark "cannot be hurt" (bit 17, hexadecimal, of the third word of `fight_member`): the numbers are shown, no HP is lost.
* All end conditions, also those of a third result: neither won nor lost, no pose, no money, no experience ([fight-course.md](fight-course.md)).
* The number of the battle script in the order of the fight: the same creature behaves in another way.
* The mark "came with the order": only who has it can leave a thing.

## Creatures

The Archdemon (1089), who cannot be hit: [creatures.md](creatures.md), "A boss one cannot hit". He also has a motion that calls Grim Reapers (1134): attack 4, motion 29, up to two at time 140, each only while fewer than 7 of his side are there. By his script he picks it only when he finds no Crystal Ball any more, so it is hardly ever seen.

### Tsuchinoko (1005), rooms 3f 56 de ee fa 117 132 14d (hex)

*Both sides, not needed.*

It begins the fight poisoned, and poison never ends by itself, so usually it fights like any small creature (777 HP, bite) and loses 3 to 5 HP every 180/60 s. As soon as it has NO ailment (the player cured it, or gave it another ailment that ran out: a new one replaces the poison) and Jack's bag can take one more Tsuchinoko Dumpling (thing 865), it stops fighting, waits until it can act, aims at the fighter the player leads, and shoots a homing figure at time 46 of motion 28 that gives thing 865. Then it plays motion 26: nobody can aim at it and hits pass through from the start, it fades from 25 on in 10/60 s and is taken away at 35. It leaves with HP, so there is no experience and no dagols for it (777 each when beaten); it was alone, so the fight counts as won. With a full bag it stays an ordinary fighter for good. If the throwing motion is broken off before 46, nothing is given and it still leaves.

* **What does it:** file 1516: set 1 piece 2.10 word 62 (fight_member mark 1553 = 611 hex, bits 8-b = 6 poison); battle script "every picture, last of all" (ask 2 = 0, own0) and mode 1 (ask 16, attack 3, attack 1); attack 3 effect 91 value 865 with figure 4099 script 5; motion 26 effect e05d + actor_order 8c; set 20 script 3 actor_away. `Fighter_BodyStart` 203b00b0, `Poison_Damage` 20387f10, `Effect_Start` (new ailment replaces the old), `Reward_FighterDefeated` 203830b0.
* **For a port:** The brought-along ailment, poison without end, replacing of ailments, questions 2 and 16 of the battle script, effects 91 and 93. If the port forgets the poison, it gives the thing and leaves at once; if poison ran out, the same would happen by waiting.

### Metal Tortoise (1049), joins fights of 1164, 1169, 1170

*Shrine, not needed.*

377 HP, DEF 577, 30580 experience; it runs away. Each time it decides: with 70 percent HP or more 5 percent it vanishes, 40 to 69 percent HP 15 percent, below 40 percent HP 25 percent. When hit without guard it answers in 60, 40, 30, 20 percent (1st to 4th hit in a row), and 15 percent of these answers are the vanishing, so 9 to 3 percent of the hits. While vanishing (motion 27) nobody can aim at it and hits pass through from the first moment, it fades from 75 on in 10/60 s and is gone at 85. Gone with HP it gives nothing, but counts as fallen, so the rest of the fight can still be won. It also walks away for 60/60 s in 20, 30, 40 percent of its decisions (more with fewer HP) and spins in its shell: 360 degrees, time 100 to 300, hits again every 60, throws down.

* **What does it:** file 1560: battle script (key 21e248), attack 2 (kind 8, motion 27, effect e05d, actor_order 8c, set 20 script 3 actor_away 1), attack 1; `Fighters_Remove` 20390da0, `Reward_FighterDefeated` 203830b0.
* **For a port:** Attacks of kind 8 are never in the list of moves, only the script names them. Reward only for HP 0, but the count of fallen of the side in every case.

### Mr. Yamagishi (1017 variant 1, level 99, 3333 HP), room 6f set 8

*Never in the game: the goat stands in 6f only in the demo for the E3 fair (flag 1d2..1d4 == 3).*

Known: the 16th kick starts it. New: Jack fights alone (only the leader is entered), Mr. Yamagishi starts with full HP, and NO ailment ever takes hold of him, because his ailment number in the order is 15. The lists hold only "all others gone" (9): neither side can flee, a Flee Ball does nothing. The fight takes place in room 5d, not in 6f; afterwards scene 811 script 5 follows.

* **What does it:** file 1528 set 8: fight_setup 21005dh 0 9 0 1 5032bh 1609 and fight_member mark 8010f11h (bits 8-b = f, bit 1b = HP full); `Ailment_Works` 20387d00 (first test); `FightEnd_AddByNumber` 203bfbc0; `Effect_Start` case 122.
* **For a port:** f in bits 8-b must be kept as "immune", not turned into "none". Else he can be frozen or petrified and beaten easily.

### Never thrown, never knocked down: Tusky Mammoth (1004, 2500 HP), King Serpent (1007, 1000 HP), Killer Queen (1011, 1028 HP), Ogre (1027, 8100 HP), Mount Tortoise (1048, 3371 HP)

*Both sides, not needed; 1007 also scene 425.1.*

Their weight is 0: a hit neither throws them nor knocks them down, they fall only when defeated. So no chain of throws and no blows on one that lies are possible; everything must be done standing. All others of 1001 to 1070 have a weight between 0.7 and 1.5 (heaviest: 1018, 1060, 1065 with 1.5). Weight 0 have also 1085, 1086, 1087, 1089, 1096, 1105, 1127, 1135, 1139, 1146 to 1152, and the persons 159 to 162, 218 and 266.

* **What does it:** value +a bits 6-9 of the RCAD piece in part 0 = 0, table 3f3410 row 0, `Fighter_MindStart` 2039dbb0 sets +2c1 = 1.
* **For a port:** Weight and the mark +2c1 for each figure. If the port divides by 0 or takes 1, bosses fly.

### King Serpent (1007), room 14d (set 2)

*Optional.*

It lies in wait with motion 5; when Jack comes within 350 it rises and starts the fight by itself. If Jack has his back to it at that moment (within 46 degrees), it is a surprise attack: Jack's side begins confused where possible. Jack's side cannot flee: the third list is empty (12, 0, 0), where ordinary fights in the field have 36 (most scene fights have an empty list too: 12, 0, 0 or 12, 5, 0). Up to three Pointura (1153) stand with it, 50 percent each. If Jack is already within 350 when it would appear, it goes away instead.

* **What does it:** file 1518 set 2 scripts 1 and 10, fight_setup 1dffffh ... 12 0; `FightEnd_AddByNumber` 203bfbc0 (only 5, 6 and 36 let side 0 flee; 7, 11, 12, 36 the others); `Effect_Start` case 122.
* **For a port:** Flight must ask +40 to +43 of the end conditions, side by side. The enemies may still flee here (12).

### Twin Horn (1047), set 2 (starts the fight within 512, sets story value of person 152 to 2)

*Part of a request.*

One Twin Horn alone, and again nobody of Jack's side can flee (lists 12, 0, 0). Its set 1 is an ordinary fight.

* **What does it:** file 1558 set 2 scripts 1 and 10.
* **For a port:** as King Serpent.

### Killer Queen (1011), room 58, with six ants 1010

*Optional, needs flag 1254 (20 percent each day).*

She has no motions for falling, flying or lying and weight 0. Attack 0 cannot be guarded: a figure 4127 is put on the place where the target stands at that moment and stays there; it strikes from time 30 to 135 every 10/60 s with power 0.3. So one must leave the spot; it does not follow. Below 29 percent HP she heals herself by 30 percent of her most HP with a chance of 40 percent at each decision. All six ants must be beaten too.

* **What does it:** file 1522: motions list, attack 0 (flags 90 hex, reach 1000, repeat 10), attack 1 (kind 3, effect 23 value 30), battle script state 3.0 (attack 201); figure 4127 piece 3 (body_bits at 30 and 135).
* **For a port:** A shot that belongs to a place, with repeat time; attack flag bit 4 = no guard.

### Deathclover (1012) with clothes 5 and 7

*Both sides, not needed.*

Two kinds in one fight: clothes 5 makes a small blow (1 point in 60 percent), clothes 7 blows a cloud that poisons and confuses. Clothes 7 also lets the same cloud out every time one of its motions of being struck or falling plays (motions 16, 24, 66): no damage, and with strength 0.9 the poison and confusion practically never take hold: the roll 0 to 89, plus 2 for its LUK of 16, must reach 91. So it needs the highest roll and a target with EVA below 10 and LUK below 20.

* **What does it:** file 1523: set 1 piece 2.10 (models 5 5 7 and 50 percent one more 7), part 3 set 2 (clothes 7) of motions 16, 24, 66, figure 4078, attack records by clothes, attacks 41 and 49 (kind 8).
* **For a port:** Attack records and motions are chosen by the model of the fighter; motions of being hit can carry an attack. Without it both kinds are the same harmless plant.

### Grabbers: Bitty Ant (1008), Birdcage Insect (1037), Bitty Hopper (1038), Little Oily (1040) attack 0; Ripple Bat (1019) attack 2

*Both sides, everyday fights.*

A hit takes hold of the target in 50 percent. The holder hangs on him and moves with him; both keep their normal speed. While it holds it strikes again and again without guard: 1 point in 60 percent, once in each round of 90 of the motion; the bat's bite also gives it the HP it takes. A companion is held 120/60 s. The fighter led by the pad is held until 30 units are worked off, and ONLY his shaking counts, not time: each press of cross or circle 1 unit, the left stick 1/90 of the way it moved since the last picture (held still: nothing). It also ends when he is thrown to the ground or defeated. When it lets go the holder is thrown back. While it holds, nobody can aim at the holder and blows pass it by; it loses its own ailment. A guarded hit does not take hold. Person 209 (attack 2, motion 27, 50 percent) grabs too.

* **What does it:** attack effect 83 value 50 (`Effect_Start` case 83), `Grab_Begin` 20394840, `Grab_Update` 20394380, `Grab_End` 20394570, `Fighter_CanBeGrabbed` 203942e0; follow-up = next motion of the attack (`Fighter_Act` with -2), its label 90 sets the motion back to 0; `PadBrain_Update` line for +38; bat attack 3 effect 24 value 100.
* **For a port:** A link holder to held one, the time by kind of brain, and the list of moves must leave out the follow-up. With a plain clock for the player the shaking has no use.

### Help that is called: Militarat (1022) attack 1, Hunterwolf (1023) attack 1, Light Guardsman (1063) attack 2, Heavy Guardsman (1064) attack 3

*1022, 1023 everyday; guardsmen by story.*

A motion without a blow brings more of the same kind: 1022 one at time 30 and one at 50 while its side has fewer than 8; 1023 one at 165 while fewer than 10; 1063 one at 130 and 1064 one at 100 while fewer than 4. The new one stands on a free place of the fight chosen by chance; when none is free it does not come. It fades in within 60/60 s and only then becomes a fighter. If the motion is broken before that time, nobody comes: strike the one who calls. A called one gives experience and dagols, but never a thing. How often: 1022, 1023 and 1051 in 2 percent of the decisions with an enemy nearer than 400 and 5 percent at 400 to 800; the guardsmen in 10 to 20 percent. A called guardsman has the variant of his caller.

* **What does it:** motions 26 (1022, 1023), 27 (1063), 28 (1064): fighter_list 0, 2, 3; actor, set 20 script 3 "self fighter /2 9961 1010102h ff0101h"; `Reward_FighterDefeated` asks bit 0 of +ae (from the order) before things.
* **For a port:** Fight places 150 to 169 (96 to a9 hex, those of the party too; a free one by chance), new fighters in a running fight (they count for the end), and the mark "from the order". Without the mark one can farm things.

### Tawny Rat (1051, level 26, 1288 HP), scenes 510.3 to 510.5

*See scenes.*

It calls three different helpers in one motion: Carnivorat (1020) at 50, Pararat (1021) at 90, Militarat (1022) at 130, each only while its side has fewer than 10. The called Militarats call others themselves. It also spits poison (strength 2, power 0.2) and confuses all around (strength 2, power 0.3).

* **What does it:** file 1562: motion 28, attacks 1, 2, 3.
* **For a port:** as above; the limit counts the whole side, so it must be asked at each of the three times.

### Rush until a hit: Blauniebel (1015) attack 0, Shell Lizard (1016) attack 2, Ivory Goat (1017) attack 2, Twin Horn (1047) attack 0, Goblin Elefant (1052) attack 0

*Both sides, everyday.*

The running part of the motion is played again and again. It ends when a hit has landed (a guarded one counts too), when a wall is within 200 straight ahead, or after 4 rounds; only then comes the braking part. 1015 and 1052 break the guard with it. So step aside, or let it run at a wall. Shemud (1094) and Skullhead (1155) do the same with attack 1 (motion 26); that of the Skullhead breaks the guard and throws down, that of the Shemud does not.

* **What does it:** motion 25 or 27 of each, for example 1047: labels 32 and 33, tests "hits landed by self", "a wall lies within 200", v4 >= 4, motion_values 4 20.
* **For a port:** Setting the time of a motion back from its script, a test for the wall and the count of hits of the running attack. Without it the beast runs once and stops short, or runs for ever.

### Spray Snake (1057)

*Both sides, everyday.*

It plays dead. Thrown down it stays lying up to 300/60 s; it gets up at once when an enemy comes within 300 or when nobody else of its side is left. Its spray blinds (strength 1, again every 20).

* **What does it:** file 1568 battle script (key 29c05a) "when lying" (timer0 = 300, search 13, distance 300), attack 3 effect 8.
* **For a port:** The battle script decides about getting up (get_up); a port that lets everybody rise after a fixed time loses it.

### Cowards: Carnivorat, Pararat, Militarat (1020 to 1022), Goblin Elefant (1052), Bitty Hopper (1038), Giga Hopper (1039)

*Everyday.* (likely)

With 1 to 3 percent HP left, or while cursed, they go over to another mode of their script: with others of their side there they keep about 700 away and strike seldom.

* **What does it:** battle scripts d0cb04 and 97d4de, "on (re)start" (ask 0 less than 4, ask 2 bit 100 hex) to mode 1, state 1.1 with 700.
* **For a port:** Modes of the battle script and question 0 (HP in percent).

### Ogre (1027, level 58, 8100 HP), rooms 283 2a0, with up to two 1161

*Optional.*

It has its own death: no throw, no last words; at 88 of motion 19 it is faded out by its script. Attacks 0 and 1 both break a guard and throw down, the fire of attack 3 throws down, hits again every 20 and sets on fire with strength 2: guarding is no way to win, stay behind it or far off.

* **What does it:** file 1538: motion 19 (label 88 script 3, 104 held), attacks 0 and 1 flags 03, attack 3 flags 81 effect 4; set 20 script 3.
* **For a port:** A figure with a motion 19 of its own skips the usual fall and fade.

### Trap Octopus 1127 (variant 0 = body, variant 1 = tentacle), scene 408.1

*Before the choice of sides, needed (step 42 of mainline.md, guild job 7).*

One body (3065 HP, leader of side 1) and six tentacles (388 HP each, not leaders). The body guards without end while 4 or more tentacles are up, and while it guards no blow that can be guarded does damage or breaks the guard, from any side. A volty blast and blows that cannot be guarded (flag bit 4) still hurt it. A tentacle always keeps 1 HP: at 1 percent or less (7 HP or fewer) it throws itself down, counts as down, waits 1800 (30 s), gets up when its place is free, is healed to 100 percent and counts as up again. While it lies it cannot be aimed at and hits pass through it. With at least three of the six down at once the body drops its guard, 60 later it acts: every 60, with 40 percent, it attacks somebody within 600; it looks at the count again only at the start of each such 60. Its death ends the fight even if tentacles live. The fight is in room 5c, nobody can flee, and scene 408 script 2 follows.

* **What does it:** file 1638: set 20 part 305 piece 2.2 (body: body_bits 2 0, effects 76 and 78 with 100; tentacle: effect 96); battle script 1 at sector 306, script 2 at sector 307 (shared variable 0 = tentacles that are up); tentacle motion 16 (piece 33: effect 93 on, body bit 1 off, fade 30) and 18 (piece 37: from time 160 or 110, back at its place, fade in 30, effect 93 off); fight order of 408.1 with win condition 8.
* **For a port:** Shared variables of a side, effects 76, 78, 93, 96, the way_point question and win condition 8. Without the shared count the body never opens or is always open; without 96 the tentacles die and the fight becomes easy; with win condition 12 it would never end, as tentacles cannot be defeated.

### Tentacles of the Trap Octopus (1127 variant 1), scene 408.1

*Main story, needed.*

A tentacle never leaves its place (places a1 to a6, hex). It only strikes at an enemy inside a wedge of 90 degrees round the direction of its place and within 900. Each decision: 25, 20, 20, 15 percent for attacks 0 to 3, 20 percent nothing. Before every decision it waits 0 to 59, and 60 more after one in which it did not strike. When it is hit it may strike back at whoever hit it (attack 0 or 1), turning at most 45 degrees from the direction of its place. When the body is gone or has 0 HP they all go down as if beaten.

* **What does it:** file 1638 sector 307 (battle script 2), motion sets 0, 1, 2, 0, 1, 2 by the fight order; pieces 51 to 57 of parts 253, 270, 287.
* **For a port:** The three motion sets for one creature number, and fight places with a direction. Without the wedge test arms strike through the walls behind them.

### Mud Ponbabar 1105 with 5 Mud Pawns 1090, scene 405.1

*Guild job 3: before the choice, afterwards only on the human side; not needed.*

He (3150 HP) starts with five Mud Pawns (190 HP). With attack motion 29 he makes a new one at time 150, but only if fewer than 4 of his side are alive, himself included. It appears at a random free place out of 150 to 169 (none free: it is taken away again), plays its entrance and then fights. There is no limit to the total. He picks this in 10 percent of his decisions with an enemy nearer than 400, in 20 percent at 400 to 800. Everybody must be beaten (win condition 12), so clear him first or keep 3 pawns alive. Jack's side cannot flee (12, 0, 0); scene 405 script 4 follows. As the count includes him, he calls nobody until at least three of the first five pawns are down.

* **What does it:** file 1616 part 279 piece 59 (fighter_list 3ee0001h, 3ef0001h, 1090 actor, fighter -1 -1, script 3 kind 2); entrance: set 20 script 3 of 1090, file 1601 part 123 piece 2.3; choice: sort 103 in battle script 0e7104.
* **For a port:** fighter_list with both counts, making fighters during a fight, set 20 script 3. Without the count test pawns pile up until the fighter list is full; without the free place test they stand inside each other.

### Hellraiser 1133, calls Darksoul 1135; room dd script 202, room 11c script 215

*Field creature, not needed.*

He (999 HP) hovers at height 100. With attack motion 28 he calls a Darksoul (298 HP) at time 44, if fewer than 6 of his side are alive, himself included. It comes out of his body 80 beyond the part LOOK, fades in over 60, plays motions 32 and 31 and then fights; until then it cannot be hit. He picks this in 2 percent of his decisions with an enemy nearer than 400, 5 percent at 400 to 800. No limit to the total.

* **What does it:** file 1644 part 160 piece 57; file 1646 part 184 piece 2.3; battle script b09c5f, sort 103.
* **For a port:** As for 1105. Called creatures must join the side of their caller and be asked by the end condition, else the fight ends while they still stand.

### Green Orc on his mount 1128 variant 1 and Blood Orc on his mount 1132 variant 1; field, 1132 also with persons 247 253 254

*Not needed as far as seen.*

Two fights in one. When the mounted orc (759 or 856 HP) is defeated, his falling motion makes a second orc of the same number at the part ChangeBox at time 259 (1128) or 287 (1132). It gets off with motion 31 and joins as a new fighter of variant 0 with its own HP (1081 or 1354), more than the pair had. The old figure is now only the mount: the part RideBox is hidden, it fades over 30 and goes. Because the rider joins before the mount is gone the fight does not end in between.

* **What does it:** motion 19: file 1639 part 981 piece 39, file 1643 part 889 piece 39 (fighter 1010102h ff0101h); set 20 script 8 (file 1639 part 1165 piece 2.8); variant 0 because `Cmdd0_FighterAct` 2dc9c0 clears the order and has no last word here.
* **For a port:** Falling motions must run their script, and fighter must be able to make a full fighter with side and brain. Without it the player gets half the fight; if the mount is removed before the rider joins the fight is won too early.

### Creatures that join later pay less: 1090, 1135, riders of 1128 and 1132

*General.*

A creature called for help or got off its mount pays its dagols and experience, but never leaves a thing. Only fighters of the fight order leave things. For a mounted orc the thing therefore comes from the mounted one only.

* **What does it:** `Reward_FighterDefeated` 203830b0 asks bit 0 of +ae; only `Fight_MakeFighters` sets it; counted by `Fighters_Remove` 20390da0.
* **For a port:** The mark "comes from the order". Without it endless calling gives endless things; experience from calling is endless in the original too.

### Phantom 1162; field, rooms 154 to 15c with 1021 and 1022

*Not needed.*

Attack motion 26 grabs the one it hits with 50 percent. The Phantom then clings to him and motion 27 repeats: its script has a blow of power 0.1 at 41 that cannot be guarded and carries ailment 9. But the motion is only 40 long, so by the code that place is never reached and the hold does no damage (read, not tried). The hold lasts 120 (2 s) on a fighter led by the computer, 30 on the one led by the pad. For him the time does not run by the clock: it goes down only by moving the stick to and fro (how far it moved since the last picture, divided by 90; a stick held still counts nothing) and by presses of cross and circle (1 each). At the end the Phantom is thrown back (speed 10, 50 degrees up). While it holds, people who aimed at it lose their target. A lying or falling fighter cannot be grabbed.

* **What does it:** effect 83 in `Effect_Start`; `Fighter_Grab` 2039ece0, `Grab_Begin` 20394840, `Grab_Update` 20394380, `Grab_End` 20394570, `PadBrain_ShakeAmount` 203a24c0; file 1673 part 87 pieces 53 and 55.
* **For a port:** The follow path of the holder, the shaking and the attack on the held one (Act with -2). If the time runs by the clock for the player, shaking has no use; if it never runs he hangs for ever.

### Rushes that go on until a hit: 1128 on its mount (motion 26), 1132 on its mount (motion 25), Bubu 1136 (motion 25)

*Field, not needed.*

The running part of the attack repeats until one hit has landed (a guarded one counts too), a wall lies within 200 straight ahead, or 4 rounds are over. One round is time 20 to 60 for 1128, 120 to 132 for 1132, 66 to 82 for Bubu. The hit breaks a guard. So guarding does not help; step aside or let it run to a wall.

* **What does it:** file 1639 part 981 piece 53, file 1643 part 889 piece 51, file 1647 part 135 piece 51 (motion_values 4 sets the time back); hit bit 2 in the attack table.
* **For a port:** Questions "hits landed by self" and "a wall lies within", and setting the time of a motion back. Without them the rush is one short step or never ends.

### Treeman 1139 as practice figure, scenes 500.7 506.14 513.8 800.3

*Lessons of the main story.*

130 HP, defence 0. It never attacks: it waits 120, walks 120 in a random direction and begins again (battle script 1). A second script, with which it would fight like an ordinary creature, is on the disc, but no order asks for it. In the lessons it cannot be hurt, is immune to ailments and starts with full HP; in some practice fights of 800.3 it can be beaten. The lessons in 500.7, 506.14 and 513.8 have no win or lose condition.

* **What does it:** file 1650, script 1 at sector 145, script 2 at sector 146 (unused); number 0 in fight_member = script 1, as this person has no script 0.
* **For a port:** Number 0 of the battle script means: script 0 if the person has one, else script 1. A port that takes script 2 lets the practice figure hit back.

## Story fights, scenes 400 to 599

### Ridley 3, scene 500 script 2 (the selection trial)

*Before the choice, needed; cannot be won.*

Jack alone against Ridley. She cannot be hurt: numbers are shown, no HP is lost. Her HP are set to 40 percent and her gauge to 90 percent. The win rule (all not on Jack's side gone) can therefore never come true; the fight ends when Jack is down or becomes the target of her volty blast (lose 37). Result 200, no Game Over, 500.3 follows. The low HP and high gauge are there for her battle script: an enemy starts a blast only with a full gauge and at 75 percent of the HP or less, then with 81 in 100 at each choice. The player can only shorten or lengthen it; the blast itself takes a fixed 92 HP (damage kind 4).

* **What does it:** scene 500 piece 2.0 words 1790 to 1826: 3.volty_percent = 90, 3.hp = max * 4 / 10, fight_setup word 9481 (win 9, lose 37), member 1800001h (bit 17h = cannot be hurt); battle script of person 3 at 5ef4 to 6090 (ask 3 full, ask 0 not above 75, random not above 80, attack 106); `Fighter_LoseHp` 203aefd0; attack set of person 3, model 3, motion 12.
* **For a port:** The bit "cannot be hurt", the condition 37 and the order win, lose, third before 400. Without the bit the player can win a fight the story takes as lost; without 37 the blast is only a hit and the fight goes on. 500.3 sets her gauge to 0 and fills both HP.

### Gerald 13, scene 506 script 5 (second examiner)

*Before the choice, needed; cannot be won.*

Jack (leader) alone. Gerald cannot be hurt; HP set to 1000 of 1384 (72 percent, so under the 75 percent his blast needs), gauge 50 percent. Ends when Jack is down or is the target of the blast (lose 37); result 200, no Game Over, 506.13 follows, which has no branch for a win. His blast takes a fixed 987 HP.

* **What does it:** scene 506 piece 5.0 words 1825 to 1843: word 9481, member 1800011h, 13.volty_percent = 50, 13.hp = 1000; battle script of 13 (file 2572) at 5540 to 55d0; attack set of 13, motion 12, damage kind 4, power 987.
* **For a port:** As for Ridley.

### Blood Orc 1131 variant 1, scene 502 scripts 14 and 30

*Before the choice, needed; cannot be won.*

Two fights in a row by the clock. The orc cannot be hurt in both. First fight: no win and no lose rule, only third 4 with 1800: after 30 seconds it ends with result 300, 502.30 plays (Ridley falls) and orders the fight again with a new orc and without its leader mark; there the same 1800 stands as the lose rule: result 200, then 502.6. The party has to stay alive for twice 30 seconds; Jack's (the player's fighter's) defeat before that is result 400, Game Over.

* **What does it:** scene 502 piece 14.0 word 4207 (conditions 40000h 1800), member 1810011h; piece 30.0 word 2636 (1024 1800), member 1810001h.
* **For a port:** The time rule in 1/60 s of the fight clock, result 200 and 300 without Game Over and without victory pages, "cannot be hurt". If a loss by rule is treated as a defeat, the story ends here.

### Elmo 85 and Joaquel 83, scene 513 scripts 4 and 16

*Before the choice, needed.*

First fight: both cannot be hurt and no win or lose rule exists, only third 4 with 900: after 15 seconds result 300 and 513.16. It orders the same two again, HP full, now they can be hurt, win 9 (all not on Jack's side gone), then 513.5. In both the defeat of the player's fighter is Game Over.

* **What does it:** scene 513 piece 4.0 word 2919 (40000h 900), members 9800011h and 9800001h; piece 16.0 word 808 (win 9), members 9000011h and 9000001h (bit 1bh = HP full, no bit 17h).
* **For a port:** Same as above; the only thing that tells the two fights apart is bit 17h and the rule.

### Jarvis 20, scene 506 script 2 (drunk, at the pub door)

*Before the choice, needed; may be lost.*

Jack alone. Jarvis is healed and then set to a tenth of his HP. Win 9, lose 3: result 100 or 200, both go to 506.12, which has other lines for each. No Game Over. He uses his other set of motions in this fight (drunk).

* **What does it:** scene 506 piece 2.0 words 3315 to 3329 (20.hp /= 10; 777 = win 9, lose 3); piece 12.0 words 673 and 677 ask "last fight was 100 / 200".
* **For a port:** The result must stay readable for the scene that follows.

### Daniel 28, scene 506 script 10

*Before the choice, needed.*

Jack alone, ordinary win 12, but no lose rule: Jack's defeat is Game Over, unlike the other examiners.

* **What does it:** scene 506 piece 10.0 word 1764.
* **For a port:** Do not give all examiners the same rule.

### Lessons with Ganz (500.7), Jarvis (506.14), Gerald, Jarvis and Daniel (513.8), Treeman 1139 as the dummy

*Before the choice, needed; neither won nor lost.*

These fights have no win, lose or third rule at all; everybody in them has the marks "cannot be hurt", "blows never miss" and "no ailment" (f). They have fight scenes of their own (5, 6, 7 = parts 6, 14, 17 of file 187) that forbid single buttons, count what the player does, fill gauge or HP, and leave the fight by a script. Ganz: hit the dummy within 1200/60 s; guard one blow; give order 1 (no time limit for giving it), after which Ganz must hit the first dummy within 1200/60 s, and it starts again when Jack hits a dummy himself or Ganz hits the other one; the item lesson gives Jack one thing 823 to keep and puts Jack's HP back to half each round (Ganz's only once), 600/60 s; ailments are shown with a negative strength, 840/60 s. Links lesson: link 2 must be chosen, the three companions must attack within 120/60 s and the dummy be hit 4 times; after 3 failures the script asks whether to go on.

* **What does it:** scenes 500 piece 7.0 word 4794, 506 piece 14.0 word 2526, 513 piece 8.0 word 4310 (rules 0); members 2800f10h and alike; file 187 parts 6, 14, 17.
* **For a port:** A fight without conditions must run on until a script ends it. The teachers of 506.14 and 513.8 stand on Jack's side (side 0), the dummy on side 1. A missing notice "was hit" or "guarded" locks the player in.

### Duels: Gawain 10 (417.1), Rocky 9 (422.1), Vitas 62, Alvin 61, Miranda 66, Achilles 58 (427.1, .3, .4, .6), also Elwen 12 (418.4) and Rocky (502.28), which nothing starts

*417 nonhuman main line; 422 guild job 13; 427 guild job 17.*

Jack alone against one. Win 12, lose 10 (leaders of Jack's side gone): a lost duel is result 200, no Game Over. Rocky's and Elwen's scenes and those of the Olacion Order then have other lines; Gawain's (417.2) does not ask for the result and is the same both ways. The first three of the Olacion Order (Vitas, Alvin, Miranda) follow each other, winning or losing; Achilles is only fought when none of the three was lost, else the job ends with a smaller reward; before each Jack's HP are filled and the enemy starts with full HP. A counter goes up for every one not lost; Miranda's scene has a line of its own for 1, 2 and 3.

* **What does it:** scene 427 pieces 1.0, 3.0, 4.0, 6.0: word 2572 = win 12, lose 10; "last fight was 200" is asked in 3.0 at words 1787 and 1871, in 4.0 at 774 and 859, in 5.0 at 782 and 883, in 7.0 at 763 and 907; V82 += 1 in 3.0 at 1875, 4.0 at 863, 5.0 at 887, asked there at 974 to 982.
* **For a port:** The result per duel and the counter in the variable V82, which must live over several fights.

### Jarvis 20 and Daniel 28 (435.1), Elwen 12 (436.1), Gerald 13 (437.1)

*Nonhuman side, on the way of the main story (steps 9, 11 and 17); may be lost.*

Jack with up to three companions. Win 9, lose 3 (the player's fighter gone): when Jack falls it is a loss at once even if companions stand, result 200, no Game Over: script 2 of the scene turns into script 3, another ending. The story marks at the end of 436 and 437 are the same both ways.

* **What does it:** scenes 435, 436, 437 piece 1.0 (777), piece 2.0 "become script 3 kind 1 if last fight was 200" at words 1451, 1232, 1226.
* **For a port:** Result 200 kept; both ways out.

### Jarvis 20, scene 414 script 1 (where to have lunch)

*Side story, not needed.*

Jack alone. Three ends: win 9, lose 3, third 7 (Jarvis has fled). Losing goes on as 414.3, winning as 414.2. Fight scene number is 0.

* **What does it:** scene 414 piece 1.0 word 1880 (rules 9, 3, 7); piece 2.0 word 197.
* **For a port:** Fight scene 0 must be taken as 1 (`Fight_ChangeRoom` 203d2b90 does so), also in 410.1 and 411.1.

### Melissa 1086 (410.1) and Melissa II 1087 (411.1)

*Guild jobs 10 and 11, not needed.*

Only Jack (party0) is entered, companions stay out. Win 2 (side 1 gone), no lose rule: defeat is Game Over.

* **What does it:** scene 410 piece 1.0 words 3040 to 3053, scene 411 piece 1.0 words 1322 to 1335: a single fight_member for the party.
* **For a port:** Enter only those named by fight_member.

### Five Burglars 1156, scene 428 script 1

*Guild job 18, not needed.*

Jack alone against five copies (100 to 104) at once; win 2, defeat is Game Over.

* **What does it:** scene 428 piece 1.0 words 3687 to 3720.
* **For a port:** As above.

### Cepheid 159, scene 416 scripts 8 and 27 (the dungeon after the end)

*After the end, both sides, not needed; the same rules as in the story.*

First fight, flying: no win and no lose rule, only third 35 with 25: when his HP are below 25 percent it ends with result 300, without victory pages. 416.27 then orders the second fight: Cepheid on the ground with full HP again and battle script 2, win 12, next 416.9. Defeat of the player's fighter is Game Over in both.

* **What does it:** scene 416 piece 8.0 words 2387 to 2415 (230000h 25; model 3), piece 27.0 words 688 to 721 (12; place b4 with battle script 2; 8000011h).
* **For a port:** A fight that ends by HP of one certain person; HP filled by bit 1bh.

### Cepheid 159 flying: how high 5000 is (room 2b9)

*As above.*

His flying height of 5000, 4950 or 4900 is measured from the floor under him, and the floor under his way is the bottom of the pit at y = 5000. The platform of the party lies at y = -1. So at 5000 he is level with the party, and he stoops by 50 for attack 0 and by 100 for attack 1. He climbs or sinks step by step and strikes when the height is right within 10.

* **What does it:** Flight_HoldHeight 203a7bd0: goal = height of the floor - height; first battle script of 159 at 138, 408, 428: fly_height 5000, 4950, 4900; floor of room 2b9 (RLF2) asked with tools/py/floor.py: y 5000 at -1667 814, y -1 at 0 0.
* **For a port:** The floor of the pit must be kept in the collision data. If it is left out, or the platform is taken as the floor, he flies 50 m above the fight and nobody reaches him.

### Gobblehope IX 290 with five Bone Goblins 1084, scenes 403 script 2 and 420 script 2

*403 guild job 4 (both sides), 420 nonhuman side story; not needed.*

He calls new goblins. In attack 1 (motion 26), at 60/60 s of the motion, a new copy of 1084 comes up at a free place of the room, unless his side already counts 7 or no place is free. So beaten goblins come back as long as he lives; all must be gone to win (12). Attack 2 (motion 27): he fades out in 30/60 s, blows pass through him and nobody can aim at him, at 90 he stands at another free place and fades in again. He takes attack 1 when his target is 400 or more away; nearer, attack 2 at 60 and attack 0 at 40 percent. Staying close to him stops the calling. When he is hit he does attack 2 at once in 20 percent.

* **What does it:** file of 290, part 145 pieces 53 (calls) and 55 (vanishes: actor_order /8c, effect 93, body_bits), battle script state 0.0 and the block "when hit"; the entrance of the new one is script 3 of kind 2, set 20, of 1084.
* **For a port:** Fighters made in the middle of a fight, who count for the win rule at once; the limit of 7 on his side. When the vanishing is broken off, effect 93 and the passing blows must be undone (label 7), else he can never be hit again.

### Galvados 247, scene 430 script 3

*Nonhuman side story, not needed for the end.*

He must be beaten twice. He begins on his mount (model 3). When the mount motion of defeat reaches 325 the script makes a second Galvados at the same place, turns him into a fighter of side 1 with full HP (3900 again), and lets the mount vanish in 30/60 s. The second one stands on his feet with other blows. Only when he is gone too is the fight won (12). His volty blast ends with a fixed 444.

* **What does it:** file of 247, part 1238 piece 39 (motion 19): words 11 to 57, "*v0 fighter 1010102h", "*v0.hp = *v0.max_hp"; part 1562 pieces 2.1 (loads him a second time) and 2.8; attack set of 247, motion 12.
* **For a port:** The new fighter must exist before the old one counts as gone, else the fight is won after the first half. His HP must be a second record: one shared by number would be 0.

### Gob 202 and Ricky 216 on their mounts (street fights from their own files)

*Side, not needed.*

The same script as Galvados: in the fights started by a talk with them they ride (model 3) and after the defeat of the mount fight on foot with full HP. Gob is with Gabe 212 and, in half of the cases, Gobblehope IX as a third (random 0 to 99 below 50); Ricky with Doppio 219, a 1144 and at the same chance a second one. In the story fight 501.6 Gob is on foot and is beaten once. Gob has one more fight in his file, with Aesop and Monki against the whole party: win 12, no lose rule, so defeat is game over.

* **What does it:** file of 202 part 1020 piece 39 and part 1405 piece 2.10; file of 216 part 1191 piece 39 and part 1667 piece 2.10.
* **For a port:** As Galvados.

### Quasar 161, scene 416 script 18

*After the end, both sides, not needed.*

20000 HP. Attack 2: he leaves the ground at 10/60 s, fades from 110, at 120 he goes to a free place among f0 to f9; from 120 to 330 nobody can aim at him and blows pass through. Attack 3 strikes five times at the place of the target, at 60, 70, 80, 90 and 100. He goes for the one with the highest HP percentage. At 50 percent of his HP or less he uses attack 2, 3 and 0 with 40, 40 and 20 percent; after attack 3 he uses it again while somebody has 70 percent or more. Above 50 percent of his HP: target within 500, attacks 0, 1, 3 with 40, 40, 20 percent; farther away 0, 1, 2, 3 with 20, 40, 20, 20.

* **What does it:** file of 161: motion scripts 27 (piece 55) and 28, battle script state 0.0.
* **For a port:** Free places f0 to f3 of room 2b5; effect 93 and passing blows ended at 330 and also when broken off.

### Lezard 239, scene 416 script 21

*After the end, both sides, not needed.*

16000 HP. Attack 4 (motion 29): at 100/60 s he calls a Shrine Knight 1170 (1000 HP) to a free place, but only while he is alone on his side; so there is never more than one, and a beaten one is replaced. All must be gone (12). He chooses it, at 60 percent, only when his target is more than 500 away.

* **What does it:** file of 239, part 208 piece 59; battle script state 0.0.
* **For a port:** As with Gobblehope: fighters made in the fight, counted for the win rule.

### Ethereal Queen 241 (416.25), Gabriel Celesta 244 (416.23), Lezard 239, Cairn 242 (416.14): the counter

*After the end, both sides, not needed.*

They stand guarding for up to 180/60 s. When their target is within 400 and attacks, they answer with an attack at 90 percent (Cairn 70 percent); the Queen with attack 0 or 2, half each. Attack 0 of the Queen has a power of 4.0. Ordinary persons have the same stance with 50 percent. Pay heed: hit them when they do not guard, or from more than 400 away.

* **What does it:** battle scripts: 241, 244, 239 and 242 state 0.2, step 0 (r0 below 90, 70).
* **For a port:** The question "is my target attacking" must be asked every picture.

### Gabriel Celesta 244, scene 416 script 23

*After the end, both sides, not needed.*

Always begins as a surprise attack against the party (bit 0 of the order is written in the script), and a fifth companion is not entered. 33333 HP.

* **What does it:** scene 416 piece 23.0 words 2940 to 2968: marks word 1, four party lines.
* **For a port:** Bit 0 of 37fb58.

### Kelvin 243 (416.4), attack 3

*After the end, both sides, not needed.* (likely)

The hit carries effect 84 for 60/60 s: the one hit moves at half speed. When beaten, his figure fades to black and is put away by script 3; nothing comes after.

* **What does it:** attack set of 243, motion 28 (effect 84, value 60); part 326 piece 39, part 450 piece 2.3.
* **For a port:** Effect 84 from a hit, not only from a grab.

### Goblin trio 202, 210, 211 (501.6)

*Before the choice, needed.*

Ordinary, but Gob begins with his gauge at 50 percent and all three with full HP.

* **What does it:** scene 501 piece 6.0 words 7727 to 7776.
* **For a port:** Gauge of an enemy must be settable before the fight.

### Rats, scene 510 scripts 3 and 4

*Guild job 1: before the choice, afterwards only on the human side; not needed as such (two of the jobs 1, 2, 14 and 15 must be done before 513.1).*

Two fights without a rest between them: three 1021 and three 1022, then in another room Tawny Rat 1051 with three 1021 and six 1022, ten enemies at once. Only Daniel 28 has his HP filled between them; the others keep the HP the first fight left.

* **What does it:** scene 510 piece 3.0 word 1137, piece 4.0 words 1343 (28.hp = max) and 1351.
* **For a port:** Ten enemies and the party in one fight.

### Thieves: Rynka 4, Flau 5, Ortoroz 72, Sonata 73, Nocturne 75, Herz 76, Alba 77, Jared 79, Pinky 80, Solo 82, Joaquel 83, Eon 84, Ben 209

*Side, also Joaquel in 513.16.*

One blow of each steals (effect 21): as enemies only from the leader, a thing that is not worn, once from each. The blow itself is weak (power 0.2).

* **What does it:** attack sets of file 183: motion 26 to 29 of these persons, effect 21; Joaquel motion 26.
* **For a port:** Effect 21; the thing is noted as first_stolen of the person.

### Ben 209

*Side, not needed.*

The only person of 1 to 304 who grabs: attack 2 has no damage of its own but takes hold with a chance of 50 percent; while he holds, a further attack (damage kind 3) takes 0 or 1 HP at a time.

* **What does it:** attack set of 209, motions 27 (effect 83, value 50) and 28 (damage kind 3).
* **For a port:** Holding between two persons, freeing oneself as with creatures.

## Story fights, scenes 600 to 820

### Gawain 10, scene 652 script 2

*Human side, needed; the fight at the fort.* (sure (that the 350 HP are meant for this: likely))

Jack alone against Gawain. Gawain is set to 350 HP and gauge 80 percent and cannot be hurt: numbers are shown but he loses no HP. There is no winning condition. It ends when Jack is gone or becomes the target of Gawain's volty blast; this is a result 2xx, not a game over, and the story goes on with 652.3. The low HP is there for his battle script: as an enemy he starts the blast only with a full gauge and at 75 percent of his HP or less, then with a chance of 81 in 100 each time he chooses; 350 of 1350 is 26 percent.

* **What does it:** scene 652 piece 2.0 words 5953 to 5985: fight_setup word 2 = 72500h (lose 37, third 7 = he fled), fight_member word 2 = 1800011h, bit 17h (23 decimal); `Fighter_Init` copies it, `Fighter_LoseHp` 203aefd0 makes the loss 0; battle script 0 of person 10 at 51e4 to 5274; `EndByRule_Test` 203bf090, case 7; `Fight_BeginVolty` 203cf420 sets the note.
* **For a port:** The bit "cannot be hurt" that still shows numbers, condition 37, and result 2xx asked before 400. Without the bit he dies and nothing ends the fight as planned; without the order of asking the story stops with game over; with full HP he never uses the blast.

### Gawain 10, scene 753 script 2

*Nonhuman side, needed.*

The same with 350 HP and gauge 75 percent, Jack alone. The only condition is lose 37: Jack gone or target of a volty blast. Then 753.3, no game over.

* **What does it:** scene 753 piece 2.0 words 4270 to 4291: word 2 = 9472 (lose 37), member 1800011h.
* **For a port:** As above.

### Gawain 10, scene 753 script 4 (order in his own file)

*Nonhuman side; must be won to go on.*

Jack alone against Gawain, full rules, he can be hurt. Win: all enemies gone. If Jack is gone it is a loss without game over: a short talk, Jack is free again and can ask for the fight as often as he likes.

* **What does it:** file 1216 part 2787 piece 2.300: word 2 = 2572 (win 12, lose 10); scene 753 piece 4.0 word 895 "last fight was 100" goes to 1085, else falls through to the talk.
* **For a port:** Three-way result kept until the scene has asked for it. Else one defeat is a game over, or the story goes on after a defeat.

### Cross 262, scene 755 script 3

*Nonhuman side, needed; cannot be won.*

Follows 755.2 at once, with Jack and up to three companions (a fifth fighter, who was in 755.2, is not entered). Cross gets at least 230000 experience, 30 percent of his HP, gauge 80 percent and cannot be hurt; four Male Knights 1062 variant 2 stand by him and can be beaten. Beating them ends nothing. His battle script 2 is only for this fight: as soon as his gauge is full he aims his volty blast at the fighter the player leads, whatever his own HP. The fight ends when that fighter is gone or is the target of the blast, then 755.4, no game over.

* **What does it:** scene 755 piece 3.0 words 2486 to 2548: word 2 = 9472, member place word 200a0h (battle script 2), word 2 = 1800011h; battle script 2 of 262: 8d8 own8.4 = 1, 5fec search kind 21 then attack 106.
* **For a port:** As for Gawain, and the numbered battle script. With his usual script he would wait 1 in 5 times and pick his target otherwise.

### Cepheid 159 (flying), scene 651 script 2

*Human side, needed.*

The party against the wind dragon. Dynas joins as fourth if there is room. The only condition is his HP below 25 percent of the highest: it counts as neither won nor lost (result 323h), so no victory pose, no pages, money or experience; next 651.6. Jack's defeat is game over. He flies at height 5000 along a closed way made of the places 160 to 179 of the room, comes to 4950 or 4900 for attacks 0 and 1, and waits at least 180/60 s, longer while his height is still more than 10 off. With somebody within 600 and the average HP of his enemies at 50 percent or less: attack 0 at 40, attack 1 at 60 percent; else attacks 0, 1, 2 at 20, 30, 50 percent. Hit, he answers only by chance (questions 23 and 24), then with attack 0 or 1, half and half.

* **What does it:** scene 651 piece 2.0 word 6451: fight_setup 230000h, third 35 with value 25; member words a0h and 30014h (usual battle script, model 3); first battle script of file 1365 (fly_height, walk_way, question 16); `RoundWay_Prepare` 203e0900.
* **For a port:** Condition 35, results 3xx without rewards, flying height, the way round the room from its places. Without the way he hangs in one place; with an ordinary win condition the fight goes on to 0 HP and pays.

### Cepheid 159 on the ground with Gil 179, scene 651 script 6

*Human side, needed.*

Straight after the first fight, without Dynas. Cepheid comes back with full HP, Gil too, now on the ground (height 0) with battle script 2: nearest target, attack 3 or 4, half and half. Ordinary win, defeat is game over.

* **What does it:** scene 651 piece 6.0 words 1572 to 1610: win 12, member place word 200b4h, 8000011h (bit 1bh = HP full); second battle script of file 1365.
* **For a port:** The same person with another battle script, HP filled again.

### Aphelion 162, scene 660 script 3 and scene 760 script 11

*Last fight of both sides, needed.* (sure (question 0 gives whole percent; the state is chosen when his script starts again))

18000 HP. When he is gone the result is a third one (30ch), not a win: no pose, no pages, no money, no experience, the film scene (660.4, 760.4) begins. Jack's defeat is game over. The star in the sky of the room changes: frames 1 to 2 in a loop, below 70 percent of his HP it plays 2 to 3 and loops 3 to 4, below 40 percent 4 to 5 and loops 5 to 6. His own ways of fighting change at 70 and 40 percent too (three states: from 70 up, 40 to 69, below 40).

* **What does it:** fight_setup word 2 with win 0, lose 0, third 12, fight scene 4 (file 187 part 5 piece 2.0, object EVA_star01); battle script 1 of 162 at 54c (ask 0: states 0, 1, 2).
* **For a port:** Third condition alone; the sky animation by HP in the fight scene script; states by HP. Without the third result the victory pages come before the ending.

### Aphelion 162, guard and vanishing (scenes 660, 760)

*As above.*

In the attack with motion 26 he guards by himself from time 10 to 120, against blows from every side, also from behind, and this guard cannot be broken; then he shoots two missiles 4109. In attack 5 (motion 30) he fades out from time 20 to 70: blows pass through him and nobody can aim at him; he moves to a free place near his target and comes back. The player can only wait; going behind him does not help.

* **What does it:** file 1368 part 718 piece 53 (effects 97 and 76 with value 100) and piece 61 (order 0c, effect 93, body bit off, place 1000 from the list of places).
* **For a port:** Effects 97, 76, 93 and hits that pass through, each with its end. If an end is lost he stays out of reach and the last fight cannot be ended.

### Parsec 266, scene 654 script 9

*Human side, needed.*

The dragon with 7780 HP against Jack and his own party of up to five; the scene puts nobody in or out (55, 71 and 238 only join when the developers start the scene with flag 1f40). Ordinary end. At or below 50 percent of his own HP he uses attack 3 with 40 percent chance; else attack 1 with 40 percent on targets within 500, attack 2 if his enemies have 50 percent HP or less on average, else attack 0.

* **What does it:** scene 654 piece 9.0 word 2270 (win 12) and 2278 to 2298 (party0 to party4); words 23 to 570 run only for the developers (flag 1f40); battle script 0 of 266.
* **For a port:** Choice by own HP and by the average of the enemies; leave the player's party as it is.

### Gawain 10, scene 659 script 1

*Human side, needed.*

The real duel: Jack alone, Gawain with full HP and gauge 10 percent, he can be hurt. Ordinary win; defeat is game over.

* **What does it:** scene 659 piece 1.0, member with bit 1bh.
* **For a port:** Same person, without bit 17h.

### Fights in a row: 658.4 then 658.5, 751.3 then 751.6, 755.2 then 755.3, 757.2 then 757.3

*Human 658, nonhuman 751 to 757, needed.* (sure (when exactly the helping block runs: likely))

The second fight comes without a way out between them. 658: Galvados 247, Drago 253, Bull 254, then Zane 177 with three Light Elves 1141. 751: Jack and whoever is in his party (750.10 leaves him alone) against Natalie 93 and Leonard 96, then the same two with full HP and three Heavy Guardsmen 1064; before it Gil 179, Row 182 and Pitt 183 are healed and join the party. 757: five guards, then Cross 262 with four knights. Nothing fills the party's HP between the two fights: the block that raises Jack's experience and fills HP runs only when the developers start the scene (flag 1f40). Only those named are healed: Natalie and Leonard, Gil, Row and Pitt, Cross.

* **What does it:** scenes 658, 751, 757: fight_setup with win 12 and the next script named in it (751.3 names 751.4; 751.4 and 751.5 are talk and lead to 751.6).
* **For a port:** The next script of fight_setup, enemies re-entered with HP full.

## Practice

### Practice fights, scene 800 script 3, rooms d0, 1fc (Training Facility) and 13a (Fort Helencia Entrance)

*Not needed; before the choice and on both sides, wherever one of the three rooms is open; 80 fights, 20 for each of four kinds of weapon.*

Jack alone, no game over; afterwards 800.7. Goals: beat all in 600, 1800, 3600 or 5940; a combo of 4 or 5 hits on figures that cannot be hurt (600 to 1200); use only one certain attack (1800; another attack loses at once); 5, 6 or 7 hits right after a just guard (2400 or 3000); break 2 or 3 guards (2400 or 3000); begin a volty blast (3600); stay 1800 (or 2400) without losing HP; beat all in 5400 without one blow into the air. A win opens the next one.

* **What does it:** scene 800 piece 3.0 words 1362 to 4366, conditions 4, 9, 14 to 26; member bits 17h, 1ah, 1bh; fight scene 2 (file 187 part 1); flags from 44c, 4b0, 514, 578, two bits each, 0 shut, 1 open, 2 seen, 3 won.
* **For a port:** The notes on the player's fighter (+b0) and all these conditions, a clock, persons whose HP is put back afterwards (bit 1ah).

### Practice "do not lose HP", scene 800 script 3 words 1636, 2365, 3223, 3977

*Not needed.*

Win: time 1800 (last one 2400) is over. Lose: Jack has lost HP, or all enemies are gone. So beating them is a defeat; one must only guard and dodge. The goals "combo", "just guard", "break guards" and "begin a volty blast" are lost in the same way when all enemies are gone first, where lose 15 is set.

* **What does it:** win 4 with 1800 or 2400, lose 16.
* **For a port:** Condition 16 must hold both.

### Practice that teaches the second volty blow, scene 800 script 3 words 1550, 2264, 3142, 3800

*Not needed.*

One of the 20 fights of each weapon kind has the lesson bit: one-handed no. 7 (break 3 guards in 3000), kind 2 no. 6 (6 hits after a just guard in 3000), kind 3 no. 8 (no blow into the air, 5400), kind 4 no. 5 (combo of 5 in 1200). A win makes Jack master of the kind (flags 20b to 20e).

* **What does it:** fight_setup bit 1 (value 2).
* **For a port:** The bit in the setup and the flags; else the second volty blow must come from use alone.

## Duels, meetings, chests

### Duels with persons (piece 2.300 of the person files)

*Either side, not needed; 287 fight orders.* (sure (that a maximum was meant: likely))

Jack alone. Win: all enemies gone. Lose: Jack gone or fled, and that is no game over. Afterwards scene 805.1 sets person.duel_not_lost, unless the result was a loss (200), and the person's script 299 speaks; with V65 = 0 there is only a line of text. Many persons bring guards: ten (persons 86, 87, 88), eight (89, 90), six (55). Persons 86 to 90 do not fight themselves then, only their guards do. Sixteen orders set a limit to the person's gauge (70, 60 or 50) by a bit-and, so 80 and 70 give 64, not 70.

* **What does it:** fight_setup word 2 = 1292 (win 12, lose 5), next 805.1; "volty_percent &= 70" and so on.
* **For a port:** Loss 5 before 400; the bit-and exactly as written. Else each lost duel ends the game.

### Duels of three persons who may meet the whole party: 76, 204, 226

*Not needed.*

Persons 204 and 226: with flag 208 set Jack fights alone as in any duel; with flag 208 clear and one more test passed (204: 123.own_story = 2; 226: his own doing_now = 2) party1 to party4 are entered too. Person 76: Jack alone while its own_story is 0, afterwards with the party, in room 689, 684 or 742 (decimal), each time in other clothes. Person 75 has a fight of its own besides the duel (piece 2.10): Jack alone, win 12, lose 5, no game over, then 406.1, which has other lines after a win.

* **What does it:** files 1282, 1410, 1432 piece 2.300; in 1410 and 1432 word 11 asks flag 208, party from word 67 on.
* **For a port:** Party entered by the duel's own order.

### Persons of the other side met on the way (piece 2.10 of the person files)

*After the choice of sides, not needed; 109 orders.*

The person with up to five others against the party. Ends with a win when all enemies are gone or all have fled, or as a third result when Jack's side has fled. These are 55 fights: nearly each has two orders in the same script, a surprise attack (bit 0) when Jack has his back turned to the person, and an ordinary one otherwise.

* **What does it:** fight_setup win 12, third 36; both orders in the same piece.
* **For a port:** Condition 36 behind 12, so the flight of the enemies counts as a win.

### Kicked treasure chests, rooms 20h, ddh, 11ch, 18ah

*Not needed.*

The first kick starts a fight instead of opening the chest: six Carnivorats 1020 (20h), a Hellraiser 1133 (ddh and 11ch), two Flash Cells 1151 with two Dark Cells 1150 (18ah). Only a won fight gives the thing; after any other end the chest is shut again and can be tried once more. Defeat is game over.

* **What does it:** files 238 (piece 2.206), 427 (2.202), 490 (2.215), 600 (2.204); chest flags 81a, 816, 7d8, 7fc: 0 shut, 1 fighting, 3 empty; win 12.
* **For a port:** The room script started again after the fight, with the result still known. Else the thing is lost after a flight.

## Orders nobody can reach

### Orders nobody can reach: scenes 601.2, 601.6, 601.15, 602.18, 606.1, 606.4, 606.5, 701.1, 701.2, 703.2, 708.7 and room 3e2

*Leftovers and the developers' menu.* (likely (no way to them was found))

Older forms: Cepheid ends at 40 percent, Gawain at 50 percent (third 33), Quasar 161 ends as a third result, Gawain in 703.2 cannot be hurt and only Jack's defeat ends it. Room 3e2 has 17 copies of story fights and lessons. Person 32 has a fight with fight scene 95, which does not exist.

* **What does it:** fight_setup in those scripts; file 1200 pieces 2.195, 2.301 to 2.314; file 1238 piece 2.301.
* **For a port:** Nothing; do not take their numbers for the real ones.

## Open

- Killer Queen, last moment: she has no motion 16, 17 or 19; what one sees when she is defeated was not followed in the code.
- Bitty Hopper (1038) sets 2 and 3: a fight order in room 5d, three hoppers, won when 120/60 s are over (kinds 4, 1); nobody was found who starts it, probably a left-over test. Set 2 brings only Jack.
- Buta (1056) set 1 and 1070 set 1: a fight order in room eb against a 1001 where persons 1 and 2 get clothes; no start found.
- Empty moves: 1002 attack 2, 1017 attack 3 and 1005 attack 2 are attacks without a hit; 1002's and 1017's can be chosen, whether they show a gesture was not looked at.
- Phantom: which other holds or ailments the same shaking shortens, and the exact scale of the stick speed (factor 1/90), were not looked into.
- 20 numbers without any script (1077 1081 1082 1097-1099 1101-1103 1109 1111 1115 1116 1121 1171-1176): nothing to fight with was found; leftovers or not is not proven.
- Cepheid flying: whether a blow from the edge of the platform reaches him between his attacks was not worked out (his way runs over places a0 to ad and is not the line of the edge).
- Baade 160 in 413.2, Elwen 12 in 418.1, 418.2 and 418.4, Rocky in 502.28: nothing starts these scenes; in 418.1 and 418.2 Elwen cannot be hurt (9800011h) with win 9, lose 3: left over.
- Rooms given as ffff in the order: the room rules were only looked at for the fights that name a room; none of those rooms has a rule of its own.
- Practice word 3701: win 9 with an unused value 4; words 3786 and 3791 put two creatures on the same place a3: slips in the script or meant, unknown.
- Person 32, piece 2.301, fight scene 95: who starts it was not found.
