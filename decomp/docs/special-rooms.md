# Rooms with rules of their own

For whoever rebuilds the game: every room where more happens than walking, doors, talking, usual finds, usual monsters and the usual light and music.
885 rooms were looked at, 184 have something of this kind; rooms with the same rule share an entry. Read in the scripts, the floors and the code, not played.
Rooms are hexadecimal, persons, things and scenes decimal; "300/60 s" is a time in the game's unit, "room:script" the script of the room's own set. How a room works: [field.md](field.md). The commands: [story-commands.md](story-commands.md). Flags: [flags.csv](flags.csv). Finds: [finds.csv](finds.csv). Fights: [special-fights.md](special-fights.md).

**What a port needs more than an ordinary room**

* Floor pieces that a script switches on and off, always together with the part one sees.
* Areas on the floor of three kinds: stepping on, button, kick. Which one counts is asked by the script, and it matters.
* Questions about "anybody" on an area, not only about Jack.
* Scripts that run all the time beside the others (hours, sinking stones, lifts), and a clock that runs in every room.
* Doors that lead back into the same room, doors without a way back, and exits the script orders instead of the door table.
* Motions that carry a person through the air or on a moving part.

No script of a room in the game lowers HP. Dark rooms and other wind or water that pushes were not met, but not searched for by machine either.

## Towns, castle, homes

### People's homes: knock, but never get in

*All day, optional.*

With the button Jack knocks. If the owner is in the room behind the door (and has a plan for the day), and Jack has met them (own_bits bit 0), they open after 20/60 s, come out to the door, say a line (another one from the second talk on) and go in again. At other hours only the voice is heard. If nobody is there, or the owner is there but Jack has not met them, Jack only says "..." (810.10); with a kick instead of the button not even that. On every one of these ways the script clears flag 63, and the door script then ends: from outside Jack never gets in. That holds for all 103 scripts of this kind on the disc (none sets the flag), so the finds in homes cannot be reached from outside: a4 (Cure Drop, flag b4e) has no other way in at all; b2 (Cooling Spray, b42), 17e (Cure Drop, b34) and bb (Herb Extract, b4c) are entered only by scenes. Hours at which only the voice answers, for some of them: Jarvis 20 3:00-9:00; 111 2:00-7:00; 30 3:00-8:00; 112 2:00-7:00; 116, 125 and 284 0:00-6:00; 113, 60 and 126 0:00-3:00; 69 0:00-4:30; 64 1:00-6:30; 59 1:00-4:40; 67 23:00-5:00; 124 5:00-8:30; 139 5:00-12:20; 121 6:00-9:00; 34 0:00-1:00; 61 0:00-4:00; 68 0:00-7:00. In room 1 person 123 opens from 6:10 to 22:00 and 281 from 6:00 to 23:00; in d from 7:00 to 23:00; in 50 person 300 from 7:00 to 3:00 and 293 from 7:05 to 2:00. 140 (21c) opens at any hour. Some doors test the wrong room and so never open; there Jack always gets only "...": the homes of 127, 77 (362) and 134 (365) are tested against room 0, and the doors of Ridley (ac door 2, to ab) and Ganz (b4 door 2, to b5) against the hall in which Jack stands, not against the room behind the door.

* **What does it:** floor scripts 100 to 111 of the rooms (one for each person), for example 1, d, 50, 96, 9e, a5, ac, b4, bf, d2, 138, 20c, 20e, 214, 219, 21c, 230, 235, 239, 241, 26c; flag 394 = kicked; scene 810.10; the door script waits for it and asks flag 63 (214 script 2, words 268 to 286).
* **For a port:** The person must be taken out of his plan and put at the door while the plan goes on, and his being in another, unloaded room must be known. If a port ignores flag 63 all homes stand open.

### The castle gate, Castle Gate a0 (the pass is never asked)

*Every day; the way into the castle from the town.*

The gate opens at 7:00 and closes at 17:00, seen when Jack stands there, sound 315, 200/60 s; only while guard 270 is in this room. On entering, the clock alone decides. While it is shut door 2 gives a remark and Jack walks back. While it is open door 2 leads straight to ad, unless flag 7a2 is on (Jack is no longer a knight and has no leave to enter): then he only gives a remark ("I'm not a knight anymore...") and stays outside, at any hour. A script in which guards 270 and 271 bar the way and ask for the pass (a0:101) is on the disc, but nothing starts it.

* **What does it:** a0:0 and a0:256 (flag 24a = open, part EVA_DOORC01 marks 1-2, 2-3), a0:106 (shut), a0:107 (flag 7a2), a0:102 (flag d2, scene 506.11); unused a0:101.
* **For a port:** Do not start script 101. If guard 270 is missing the gate keeps its state.

### Radiata Heliforde Gate 223: would shut at night, but nobody comes there

*Never: no city gate shuts in the game. (22:00 to 7:00 in the script.)*

The gate EVA_gaimon shuts at 22:00 and opens at 7:00 before the player's eyes, and is found shut or open on entry by the same hours. While shut, door 1 to the White Town gives an answer instead of the way. But 223 has a door only from room 30, and nothing leads to 30; Jack always comes through the twin 222. The same script lies in 1f4, 1f5, 20c, 222, 224 and 230, but nothing starts it: those gates stand open day and night.

* **What does it:** room 223 scripts 0 (words 75 to 105, start of 256 at word 178), 256 and 100; flag 396.
* **For a port:** Timed parts and doors that ask a flag. If a port starts script 256 in the other rooms as well, or leads Jack to 223 instead of 222, the town is shut at night, which the game does not do.

### Gate of the Blue Town (3aa, 3ac): the opening hours never happen

*Never.*

A script would open the gate EVA_gaimon at 7:00 and shut it at 22:00 (flag 397). Nothing on the disc starts it. In 3ac the gate is set open at each entry.

* **What does it:** 3aa and 3ac script 2.256; both 2.0 start only 257.
* **For a port:** Leave the gate open at night.

### Doors that open by themselves: Earth Valley 14 (two), Dova Region 31, City of Flowers f0 (eight), Private House f2

*Always; not needed as a rule, but people use them.*

The door opens as soon as anybody, not only Jack, steps on the ground before it, and stays open as long as anybody stands on the same number. Then it closes. When the room is entered with somebody already there it starts open. In 14 and 31 the way is closed while the door moves; the doors of f0 only move and block nobody. In 31 flag 703 keeps it shut.

* **What does it:** 14:217 (EVA_DOORA02, floor piece 11) and 218 (EVA_DOORA01), 31:200 (EVA_DOORA01, floor piece 4), sound 287; f0:200 to 203, 205 to 208 and f2:200 (without floor piece and sound).
* **For a port:** Ask for ALL figures on that ground number, once per picture. A test for Jack alone shuts the door on people.

### Doors that slide by themselves (293, 297, 298, 29a, 29b, 3db)

*Always.*

Whoever comes on the area before such a door, Jack or anybody else, opens it (sound 287). The floor in the doorway is closed until the motion is over, then open. It shuts when NOBODY stands on the area any more. In the entrance hall 3db two doors work so (scripts 212 and 214). Its wing-door scripts 101 to 103 with 191 to 196 are left over: nothing starts them and the room has no part EVA_ADOOR. Script 213 has no area on the floor either.

* **What does it:** area scripts from 2.200 on ("anybody.ground3"), parts EVA_DOORA01 to 04; 3db 2.212 and 2.214.
* **For a port:** A question "is anybody on area n" over all actors. If only Jack is asked, doors shut in front of townspeople.

### Wind-Powered Elevator 8f and Royal Family Elevator bd

*8f: halls 8e (floor 1), 9d (2), a8 (3), b9 (4). bd: never in the game. Any hour; a guard refuses at 8e while flag 1262 is on; stairs exist too.*

In front of the door Jack presses a button facing it. He waits 60/60 s, the door opens, he walks in for 90/60 s and the picture goes dark. The car is a room of its own: he walks to the switch, a list with the other floors opens. Each floor takes 200/60 s, shown by a wall that slides past; meanwhile the next hall is loaded. Any other answer leaves him on the floor he came from. Then he walks out by himself and the return place is that hall.  The royal elevator bd (bc floor 4, c9 floor 5) has the same scripts, but the first record of its doors has no condition and leads to script 100: "It's locked." (810.7), always.

* **What does it:** door scripts 8e:7, 9d:5, a8:9, b9:9 (flag 39b..39d = floor, set as soon as he stands at the door, even without a button), bc:5, c9 (flag 39e..39f = 1, 2); parts EVA_DOORE01/02, sound 314; ride 8f:100 and bd:100, window 9, part EVA_kabe01, marks 1 to 7 and 1 to 4, sound 199, rooms 142, 157, 168, 185 and 188, 201 (decimal).
* **For a port:** The car has one door record (to 8e, to bc): the real exit is ordered by the script. A port that uses the door table always lets him out on the lowest floor.

### Moving ways of the Vareth Institute (29d, 29e)

*Whenever one may walk there.*

Jack steps on and is carried: he stands still in his idle motion and slides 2 a picture straight ahead. After 180 the picture fades in 60 and the room changes. One cannot turn back or stop. 29d (Star Tower): stepping on at place 2 leads to 297 entry 3, from the other end to the President's Office 291 entry 2. 29e (Moon Tower): place 2 leads to 298 entry 3, the other end to 291 entry 1.

* **What does it:** 29d and 29e script 2.100, "within 32 of place 2", order of room 657, 663 or 664 (decimal), flag 0 on meanwhile.
* **For a port:** The end is told by where he stands, so he must be put on his entry place before the script asks. The clock stands (flag 0).

### Guards who stop Jack: 4f (1064), 11b (1142), f0 (1141, eight doors)

*4f: from the opening until 658.7 or 759.1. 11b: until flag 1230, set on the nonhuman side. f0: only while flag 670 is on (from 751.8).*

In 4f and 11b a ground area before the guard starts the guard's own talk, whatever Jack does; no button. In f0 and 13d it is the door record that starts it, when Jack goes for the door. The guard sends him back. The way is free once the flag has changed.

* **What does it:** 4f:100 (flag 707, copy 100), 11b:100 (flag 1230 = free), f0:104 (flag 670, copies 100 to 103 for doors 2 to 5, copy 100 also for 7 and 10; doors 8 and 9: script 102, scene 751.12); each starts script 2 of the creature and waits. 13d:102 does the same with script 100 of person 197 while flag 671 is on. In 11b, with flag 1231 on, the guard greets Coco (197), sets 1230 and lets Jack pass.
* **For a port:** The area must be tested for the leader only and not during scenes (flag 0). Creature must be loaded, or the script waits for ever.

### Cells one can talk through: Dungeon Passage 82 and 83

*By chapter: flag 3f7 from 507.8, flag 3f1 from 554.2; person 19 own_story 1 (83).*

At a cell door Jack faces it (within 50 deg) and presses a button: he knocks and somebody answers through the door. What is said changes with the flags; before them many doors only say "It's locked." (810.7): 82:5 and 9 and 83:7, 9, 15 until 3f7, 83:11, 13, 19 until 3f1. In 83 door 8 has a talk of its own while own_story of 19 is 1; it is then set to 2 and comes only once.

* **What does it:** 82:5, 7, 9; 83:7, 9, 11, 13, 15, 17, 19, 107. (82:13 and 83:5 are ordinary doors.) 83:107 wants 11.25 deg within 50.
* **For a port:** The cell doors 3, 4 and 5 of 82 lead to room 0: do not build a passage there.

### Boards for choosing the party: Theater Vancoor 1f8, Fort Helencia Courtyard 133

*1f8 once Jack is in the guild, 133 on the nonhuman side; both only while flag 320 is off.*

At the board (two in 133, one in 1f8) Jack faces it (within 50 deg) and presses a button: he chooses his party from a list. Everyone sent away loses 50 affection. Everyone new gains 40 and gets full HP. Who was in before and stays changes nothing.

* **What does it:** 133:100 (facing 270 deg) and 133:101 (90 deg), window 13, flag 320 = board shut. Unless answer 2 comes, 40 small flag groups (205..207, 351..353 and on) are filled with the numbers 0 to 3 first. 1f8: script 100 (facing 0 deg), the same window; V18 = 2 means given up.
* **For a port:** Compare the five places before and after by person. Do not take 50 from somebody who only changed his place.

### Training Facilities d0 and 1fc, Fort Helencia Entrance 13a

*D0 from chapter 2 (flag 3e9, scene 501.1) on; 13a at any time.*

A button before the training place, or a kick on it, starts practice fights (scene 800.3), with the exercises for the kind of weapon in hand; without a weapon nothing happens. In d0 before chapter 2 Jack says that he has no time (810.11).

* **What does it:** d0:108 (facing 168.75 deg within 50), d0:212 (kick), 13a:100 (11.25 deg), 13a:209 (kick), 1fc:100 (22.5 deg), 1fc:101 (123.75 deg), 1fc:202 and 203 (kicks; in 1fc scene 809.77 comes instead of the fight while person 17 is there doing 2).
* **For a port:** The fight and the way back are in scenes 800.3 and 800.7.

### Anastasia's Room (254): secret door to the treasury 262

*Optional, once Jack may be in the room.*

A kick against the piece EVA_OR_max08 (zone x -2043 to -1979, z 2871 to 2948) opens the wall EVA_DOOR01, another kick shuts it; but only if Anastasia (55) is a friend at that moment, else the piece just shakes. A kick while it moves does nothing, and none counts while Anastasia has opened it herself (flag 12b6). It opens slowly and the barrier goes only when it is quite open; when it shuts the barrier is there at once. On every entry it is shut again, unless Jack comes out of it (stands on floor piece 2). If he is caught inside the wall when it shuts he is put to (-1997, 0, 2816).

* **What does it:** room 254 script 218 (kick, order in 12b4: 1 open, 2 shut, 3 by Anastasia), 257 (always running, state in 12b2: 0 shut, 1 opening, 2 open, 3 shutting), 256 (the rescue: floor piece 3 and floor kind 64 or more).
* **For a port:** A script that always runs and obeys orders by flag; floor pieces that can be switched while people stand on them. Without script 256 Jack can be stuck in the wall.

### Mortal Tree Hallway (25c): door of Anastasia's Room

*Flags 70 and 71 on and 73 off.* (likely)

With 70 and 71 a special answer comes at door 2: when Anastasia (55) and 60 are both in room 254 scene 508.2 plays, otherwise 508.5. By docs/flags.csv nothing sets 70 or 71, so this answer never comes in the finished game. With flag 115e on (the hide of the crocogator) door 2 plays 508.2, and that does happen. With guild job 2 (flag 1e8) door 3, Dwight's Room 256, asks for the fang: scene 509.1 while flag 1de is off, 509.2 with 2 or more of thing 907, otherwise Dwight (64) comes out and sends Jack off with a hint.

* **What does it:** room 25c scripts 100, 101, 104.
* **For a port:** Conditions on doors that are asked before the door opens.

### Void Community Hall (311), secret door

*After Ortoroz (72) is a friend; it is the only way to the Abyss (30e).*

Kick a small thing (EVA_OR_mmin01): it moves in any case, but only if person 72 is a friend at this moment a hidden door opens; a second kick shuts it. While it moves, kicks do nothing, and Jack cannot walk. When Ortoroz has opened it himself (12b1) Jack's kick does nothing. Who comes up through it finds it open.

* **What does it:** 311 2.202 orders by 12af (1 open, 2 shut), 2.256 does it and keeps the state in 12ad (0 shut, 1 opening, 2 open, 3 closing); EVA_HDOOR03, ground piece 3, sound 203.
* **For a port:** The passage opens only after the motion and is closed before it.

### Void Community Basement (30b): the vault that is open only while Jack stands guard

*After the duel at the gate (11e0), human side, Joaquel (83) at his post 17:00 to 9:00; not needed.*

The door to the vault (30c: Evasion Berry, Luck Berry, Analysis Ball) refuses Jack. If Joaquel is there and doing 2 he turns round and says "You don't go in!"; if not, the text is "It's locked." (500.11). It opens only while own_story of person 83 is exactly 1. That is so from the moment Jack agrees to stand guard for him until he is back. He goes off, the clock is stopped by its own switch, and he returns after 1200/60 s (20 seconds), as soon as Jack is free; then he becomes a friend and own_story is 2, and the vault is shut again.

* **What does it:** 30b door 3: script 2.3 starts 2.100 and goes on only when flag 63 is still on (word 197); person 83 piece 2.100 words 6, 95-105, 306.
* **For a port:** The door asks for the value 1, not "1 or more". The script of the person must go on counting while Jack is free to walk. If the script is stopped because Jack leaves the room, own_story becomes 2 without friendship; at the next talk Joaquel scolds him, sets it to 0, and can be asked again.

### Abandoned Building (275, 276): lever upstairs, wall downstairs

*Any time the building can be entered; opens the way to the basement 277 (scene 513.4 waits there).*

The lever stands in 276 at (545, 0, 1364). With the button Jack must look towards 101.25 degrees, give or take 50; he walks to it, pulls, and after 65/60 s it is on. Pulled again it goes off after 40/60 s. A kick against it also turns it on at once, but a kick never turns it off: it only shakes the pad. In 275 the wall EVA_kabe01 opens before Jack's eyes on the first entry after the pull (marks 1 to 2), later it simply stands open and piece 2 of the floor (a barrier at x -80 to 80, z 2209 to 2295) is off; with the lever off it is shut.

* **What does it:** room 276 scripts 100 (button) and 101 (kick), part EVA_switch01; room 275 script 0; flag 281 = on, flag 282 = not yet seen opening.
* **For a port:** A floor barrier that a flag switches, and state kept between two rooms. Without it Jack cannot reach door 3 of 275.

### Moon Tower Laboratory (3da), three looks at the tank

*Own_story of Claudia (41) is 3 or more (after the gift of the horn), 17:10 to 19:00.*

Each day one look at the tank counts (bit 64 of his own bits, gone the next day). On each she says that she saw or heard him move; on the third counted day she thanks Jack and becomes a friend. Without her or her story there is only the sign "Danger: Do Not Touch"; once she is a friend Jack says her name instead.

* **What does it:** 3da script 2.100: bit 32 of her own bits = she is there in these hours (17:10 to 19:00 by her day plan), own_story 3, 4, 5, then friend_now = 1, window 23, affection + 30; facing 90 degrees within 50.
* **For a port:** The bit must be cleared by the change of day, else it stops at 4.

### Observatory (292), the telescope

*Any hour, not needed.*

Not while person 5 is at it (doing 14); while person 33 is in the room he forbids it. Else four directions can be chosen. The first only opens the window and looks. For the other three the whole roof turns first with a rumble in the pad (60 or 120), then the view comes with a text of its own (messages 2 to 5), then it turns back.

* **What does it:** 292 script 2.101; parts EVA_window01, EVA_scope01 to 03, EVA_roof01; facing 292.5 degrees within 50.
* **For a port:** Motions of the room that the script waits for, one after the other.

### Path of Swords and Wisdom (2e4), looking at the stars

*After 19:00 until midnight, not needed.*

At one place, facing 45 degrees within 50, the camera moves up in 120, a text comes, and it returns in 120. Up to 19:00 the same press shows only the black bars for a moment. After midnight it does nothing either, because only "later than 19:00" is asked.

* **What does it:** 2e4 script 2.114 (clock 3e9f40), camera to -3230 -533 -709.
* **For a port:** Keep the simple comparison.

### Toilet of Theater Vancoor 1fa: the mirror

*Once, optional.*

Button at the mirror, looking to 90 degrees, give or take 50. Only when Thanos (32), 27, 22 and 29 are not there, Thanos is not in 1fa and neither he nor 44 is in the party: the reflection laughs at Jack (docs/flags.csv, 31e), Thanos appears, talks and goes. Eight messages in all, once only.

* **What does it:** room 1fa script 102, flag 31e.
* **For a port:** Conditions on where people are by their plans.

### Things that answer a kick or a look: 1f, 89, 8a, 90, fe, 122

*Any time; 90 once; 122 never; none needed.*

1f: a kick opens the cooler, the next shuts it; Oleg (167), if he is there and free, scolds with two texts. 89: a kick opens a locker, three texts. 8a: button at the flowers, one of four love letters by chance, each equally likely, then a last text. 90: going for door 5 (the ladies' room) plays Margaret (101) and Charlie (95), once (flag 2c0), not if 95 is in the party or one of the two has a figure in the room; otherwise and ever after Jack says "Whoa, wrong door." and walks back. fe: if Jack kicks standing within 4 of 1265 0 -158 and facing 180 deg within 6, the picture flashes twice, 30/60 s later he is embarrassed; one step off and nothing happens. 122: a lying wolf (1069) that would speak is on the disc only: nothing starts its script.

* **What does it:** 1f:202 (EVA_ref01), 89:208 (EVA_locker_d01, 02), 8a:101 (V13), 90:101, fe:209, 122:256.
* **For a port:** fe needs places as exact as the original; with a body pushed off by other edges the spot is never met. 1f keeps the script running between the two kicks.

### The picture that hops, Banquet Hall 9a

*Only from 2:00 to 4:00 at night, any story; for fun.*

One of the pictures on the wall jerks up and down by 14 lengths twice within 45/60 s, then hangs still; this repeats every 500/60 s. At 4:00 the round under way is finished and it stops. Nothing follows from it.

* **What does it:** 9a:256, lasting, part EVA_kaiga04 mark 1 to the end; hours d2f00h and 69744h in units of 1/60 s.
* **For a port:** Nothing depends on it, but it is lost if hours are taken as whole numbers of a 12 hour clock.

### Jack's Place (2f2): phonograph and bookcase

*Once he lives there, not needed.*

The phonograph (facing 22.5 degrees within 50) offers play, put a record in, take one out; the records in it are the bag of person 260. The playing one is V26, the record part is seen while V26 is not 0. Entering the room sets V26 to 0, so music never goes on after leaving. The bookcase shows as many books as person 261 has things to read, 30 at most, but it cannot be used: its script begins with "end". Room 148 has a phonograph with the same lines (2.101).

* **What does it:** 2f2 2.103 and 2.0; bookcase 2.102, parts EVA_book01 to 30; window 7 with 25, 22 and 17 and person 260.
* **For a port:** Leave the bookcase dead, or make it work on purpose: the rest of its script is complete.

### Storeroom (295), a chest that comes later

*After guild job 11; human side only.*

The chest with thing 333 (Absolute Guard) is hidden and its floor pieces are off until flag 329 is on. The choice of the nonhuman side (516.4) clears 329, but guild job 11 is only offered on the human side, from scene 651.1 on: the chest is never there before the choice, and it cannot be missed later.

* **What does it:** 295 2.0 (EVA_treasure02x, ground piece 2, event piece 4), chest 2.212.
* **For a port:** Part, ground piece and event piece together, else one kicks an unseen chest.

## Country, mines, White Nights

### Mushroom lifts, Sediche Region 123 (four), 124, 125, 126 (one each)

*Whenever Jack is there, both sides, any hour; needed to change the level, except number 3 in 123, which is only a short cut: its two grounds also join by a slope.*

A big mushroom carries whoever stands on its cap between two levels, 290 lengths apart (386 in 125). At rest it wobbles for 29/60 s and stands still for 60/60 s, in turn. Once in each turn, at the moment the wobble ends, it looks whether Jack stands on it (a kick is remembered at any time). If he does it moves to the other level in 100/60 s and waits 60/60 s. If he is still on it then it carries him back (first 50/60 s nothing moves, then 80/60 s); if he steps off it goes back empty. 123/1, 123/2, 124, 125 and 126 rest at the UPPER level: from above step on, from below kick the ring round the stem, the empty cap comes down, and after it has landed there are 60/60 s to step on before it goes up again. 123/3 and 123/4 rest at the LOWER level and have no kick script, so nobody can call them from above. While it moves the edges of the cap are closed. If the room is left on the way, the return place is the upper end.

* **What does it:** script 256 of each room (123: 256 to 259 for EVA_kinokoev01 to 04), started by script 0; kick scripts 123:206 (first), 123:207 (second), 124:206, 125:207, 126:208 start it once more, which only sets own_b3. Cap = floor piece 3, 6, 7, 4 (123), 3 (124), 4 (125), 3 (126); event number 201, 212, 210, 211 (123), 201, 201, 209 (126). Marks 10-20 wobble, 20-30 there, 30-40 back; sound 272. Upper ends 757 -401 -851, -1506 -645 -1142, -2314 -361 -2612, -3583 -381 -2588 (123), -4338 22 -3368 (124), -9736 -417 -3367 (125), 748 -402 -842 (126), also put into V75 to V77. In 123: number 1 joins the first ground and the middle level, 2 the middle and the level of door 4, 3 the far ground (door 2) and the middle, 4 the far ground and the level of door 3.
* **For a port:** A floor piece that moves with a part and carries the figure, floor pieces (closed edges) switched on and off, and the rule that starting a running script again only sets a mark in it. Without the mark the kick does nothing and Jack stays below; without the closed edges he can walk off the moving cap.

### Four stones that sink, Dichett Region dc

*Always, anew at each entry; stone 4 lies on the only way found from door 1 to door 2 (Fire Mountain).*

Stone 1 is the only way to the ground with the Life Berry (chest 226, flag 7fe), stone 3 the only way to the chest with the Scale Armor (227, flag 800), stone 2 is only a short cut. Each of four stones counts for itself how long Jack has NOT been on it. After 300/60 s it can no longer be walked on and sinks in 100/60 s: 231 lengths, stone 4 359. After 300/60 s more it rises in 100/60 s and only then carries again. While Jack stands on it the count stays 0, so it never sinks under him. Only the leader counts, not his companions. There is nothing to switch: wait for it.

* **What does it:** scripts 256 to 259, started by script 0; parts EVA_ground01 to 04, flags 246 to 249 (1 = sunk), counters V56 to V59, event numbers 100 to 103, floor pieces 11 to 14, event pieces 1, 2, 3, 5; sound 282.
* **For a port:** The counters must run once per picture of 1/60 s, the floor piece must go BEFORE the stone moves and come back AFTER it. Counting while Jack stands on it drops him.

### Totems that blow Jack from island to island, Wind Valley 11c

*Always, both sides; needed: islands have no bridge between them, and door 2 is reached only this way.*

A kick on one of 13 totems starts a gust on its other side: 18/60 s to rise, three times 62/60 s, 36/60 s to fade, about 240/60 s in all. Only one gust at a time; kicks on other totems do nothing until it is over. If Jack steps into the gust of that totem he glides to a point 100 before it (4 a picture), turned with the wind and carried to another island by one motion, with a camera of its own; then he is free and the camera glides back in 60/60 s. The moment it takes him flag 15c falls, so another totem can be kicked; the gust one sees blows on to its end. Where they lead (floor piece, from the straight line of each wind): 200 to 10, 201 to 8, 203 to 10, 204 to 15, 205 to 14, 206 to 16, 207 to 15, 208 to 13, 209 to 10, 210 to 11, 211 to 6, 212 to 7, 213 to 12. The way from door 1 to door 2 is 201, 204, 205, 208. The eight Living Totems (1145) that can stand between them look alike: a kick there is a fight.

* **What does it:** kick scripts 200, 201, 203 to 213 (flag 15c, V7 = script number - 100, parts EVA_windA01 to 13, marks 1-2, 2-3 three times, 3-4, sound 223); floor scripts 100, 101, 103 to 113 (leader, ground5 = V7; places totem01, 29, 30, 34, 31, 32, 33, 37, 38, 35, 39, 36, 40; motion 51 or 52 of place 2; cameras 2 to 14).
* **For a port:** The motion must move the body itself through the air over the gap with the floor test off (body mark 1), and flag 15c must fall when he is taken or when the script is stopped. Else no totem works any more.

### Windmills with changing wind, Tria Region 136

*Always, for the eye.*

Seven wheels turn for ever, each for itself. Every 180/60 s each may go one step faster, stay, or go one step slower, by chance: speeds 0.2, 0.4, 0.6, 0.8, 1.0, 1.2, first 0.6.

* **What does it:** 136:200, 201, 214 to 218, parts EVA_Pole01 and on, started by script 0. They push nobody.
* **For a port:** The speed must change without the motion beginning again, else the wheels jump.

### Plants that sleep and bow, Elf Region f9

*One state from 6:24, the other from 18:30.*

Two plants fold and unfold by the clock. A kick makes one bow, and the first may give what is hidden in it.

* **What does it:** f9:256 (parts EVA_OR_ha_o01, 02; marks 1 day, 4 night), kick scripts f9:202 (flag 8e0..8e1) and 203.
* **For a port:** While the bow runs the script by hour must hold its hands off the part, then return to the right state.

### The golden axe, lake of Tria Village 3d

*Once, after flag 41d (scene 752.6, nonhuman side), Fan (181) not in the party; not needed.*

Jack steps on the ground at the lake. No button. Fan rises from the water and plays the fairy tale, then swims off. Flag 2d9 says it is done.

* **What does it:** 3d:102. The copy in the Cuatour Region (36:102) jumps to its end at once and never plays.
* **For a port:** Only a leader who is free sets it off; not in scenes.

### Dwarf Tunnel lifts (1be, 1c0, 1c1, 1c3, 1cb)

*When the mine is open (1be to 1c8: guild job 12, flag 324, on the nonhuman side shut again from the choice until 755.2; 1cb: by door 17 of Earth Valley and 1c9, without flag 323 or 324, refused only while 11ba is on); needed to go down.*

A lift EVA_elv01 (EVA_elv02 in 1c0) between two zones, the door places 3 and 4 of the door table, which start scripts 100 and 101 (in 1c0 101 and 100). Step on the zone: if the lift is at the other end it comes, and takes him as soon as it has arrived if he still stands there; a ride lasts 299/60 s; if it is there he walks onto it by himself, the clock of the world stands still while it runs, and at the other end he walks off by himself. While it moves (value 0) nothing answers. Where it stands is remembered when the room is left. No button is needed.

* **What does it:** scripts 100 and 101; place in 3 bits: 1be flag 299, 1c0 293, 1c1 290, 1c3 28d, 1cb 28a: 1 up, 2 down, 0 moving; script 0 puts it back; clock_switch /40 and /80; walking places 50, 51, 3, 4. In 1c0 the two zones have changed parts.
* **For a port:** The part must carry the person standing on it, and its end has to be reported to the script. If the room is left or the script stopped with 0 written, script 0 sets it to 1 (up), in 1c0 to 2 (down).

### Dwarf Tunnel 1cc: a lift nobody can use

*From 1ca door 3.*

The same two scripts as 1cb and even the same flag (28a), but script 0 always shows the lift at mark 3 and does not look at the flag. But it cannot be used: the door table starts only script 100 (door 4), and that place lies on the lower ground (y 606). The upper ground, where one comes in, has the ground number 3 but no door record for it, nothing starts 101, and without the lift nobody gets down. So the flag never matters here.

* **What does it:** room 1cc scripts 0, 100, 101.
* **For a port:** Nothing more than the lifts; do not repair the picture without the flag.

### Ways the story opens: 14, 1b8, 1bd, 1c8 (barriers and walls), 19b (hidden passage), 14c (cemetery gate)

*See the rule.*

1b8 and 1bd: the wall EVA_kabe01X and its barrier (floor piece 4 in both) are gone while flag 323 is on (second half). 1c8: the same with flag 324 and piece 2 (guild job 12; the choice of the nonhuman side, 516.4, clears it and 755.2 sets it again). 19b in the Path of the Spider: the hidden wall EVA_kakusi01 stands open and piece 2 is off from flag 40b on; behind it are the passage 1b4 and the hidden room 1b3. Until then nothing in the room opens it, whatever is kicked. 14c, Dorse Region: the gate EVA_DOOR01 to the Goblin Cemetery opens in a scene when Jack steps on zone 100 (x -7594 to -7349, z -2564 to -2191) with flag 79e on: 403.3 when 30e = 2 (guild job 4), or 420.5 on the nonhuman side with flag 1268; after that flag 30d keeps it open.  14, Earth Valley, the other end of these ways: the wooden barrier EVA_wood01X and piece 14 before door 15 (to 1b8) are gone with flag 323, EVA_wood02x and piece 15 before door 13 (to 1be) with flag 324.

* **What does it:** script 0 of each room; 14c script 100.
* **For a port:** Floor pieces switched by script 0 on entry. Without it a wall is seen open but still stops Jack, or the other way about.

### Goblin Cemetery 15c: the treasure of guild job 4

*Guild job 4.*

The chest EVA_treasure07 is opened by a kick like any other (thing 337), but when 30e = 3 scene 403.5 follows at once. While job 4 is taken (V19 = 4 on entering) a script waits for thing 337 in Jack's bag and then marks the job done.

* **What does it:** room 15c scripts 205 (flag 828) and 100 (V19 = 4, then 1d52 = 2, V20 = 4, V19 = 0, V61 = 3000).
* **For a port:** The waiting script must run beside the others.

### City of White Nights (18a): false ladders

*Second half of the story, both sides, any hour; one of them, 38, is the short way on; there is a longer one over the sand floors.*

Ladders 32, 33, 34, 36, 37, 38, 40, 41 and 42 look like any other but have no top. Jack presses the button at the foot and climbs; 120/60 s after the climbing motion has begun the block moves (marks 10 to 20, then 20 to 30) and he falls. He falls to fixed places, one to five rings of the spiral (levels about 975 apart), with speed 0 and gravity 980.665, the time comes from the height, about 85/60 s for one ring and 120/60 s for two; no damage. 300/60 s later the block is hidden and its flag is set: every false ladder works once and stays gone for good. The way through the maze: ladders 7, 15, 19, then false ladder 38, whose fall ends at (3784, 8203, -2399) on the ring with ladder 35, then 35, 20, 23, 26, 28, 30 and door 2. Without 38: after 19 sand floor 188 throws him to (2943, 9236, -3853), and the true ladders 10 and 11 lead from there up to the ring of ladder 35.

* **What does it:** room 18a scripts 32, 33, 34, 36, 37, 38, 40, 41, 42; parts EVA_bl08, 09, 05, 01, 02, 03, 07, 04, 06; flags 23d, 23e, 23f, 240 to 245; script 0 hides the blocks whose flag is on; true ladders are script 1 (nearest of place v0 and v0+50 within 100 decides up or down). The order of the way was found by playing.
* **For a port:** Ladder numbers with one end only, throws to given places from a script, the block hidden for good. If a port makes 38 a true ladder or lets nobody start a ladder without a top, only the longer way over sand floor 188 is left.

### City of White Nights (18a): 24 sand floors

*As above; hinders, not needed.*

Two zones each: an even number 150 to 196 = rim, the odd number after it = hole, parts EVA_qs01 to EVA_qs24. A step on the rim starts it: marks 10-19 and 20-29 once, then the hole flag goes ON, the part runs 20-29, 30-40 repeated and 41-50, then 51-60 with the hole flag OFF, back to mark 1. After 240/60 s the rim flag goes off; if Jack still stands on the rim or the hole it starts again. While the hole flag is on and Jack stands in the hole zone he is led to the start place and falls to fixed places one to five rings lower, the camera following (it goes back in 60/60 s). The player steps on the rim, steps back, waits until the floor is shut again (about 5 s in play) and crosses within the rest. All 24 stand in the table below.

* **What does it:** room 18a scripts 150 to 197; rim flags 109, 24c to 25e, 260 to 263; hole flags 107, 264 to 27a; flag 63 or flag 0 on = no start.
* **For a port:** Zones by number, two flags for each floor (needed because falls overlap), motion of the part with loops, throws. Without the pause of 240/60 s it can never be crossed; without the hole flag it is a hole for ever.

### Chests with a fight inside: Treasury 20, Fire Mountain dd, Wind Valley 11c, City of White Nights 18a

*Once each, never needed.*

The first kick opens the lid and begins a fight instead of giving the thing. 20: six of 1020, then Mystery Berry (850). dd: one 1133, then Efreet (107). 11c: one 1133, then Jinn (86). 18a: 1151, 1150, 1151, 1150, music 1d, then thing 106. After a win the thing comes by itself, 60/60 s after the picture is back. After any other end the lid shuts and all is as before.

* **What does it:** 20:206 (flag 81a..81b), dd:202 (816..817), 11c:215 (7d8..7d9): 18a:204 (7fc..7fd): 0 untouched, 1 fight on, 3 taken; script 0 of the room starts the same script after the fight (flag 63 = just back). Scene script of the fight 1509 (20), 1510 (dd, 11c), 1511 (18a).
* **For a port:** The state 1 must live through the fight and the reload of the room. Forgotten = the fight begins again; not set back = an empty chest.

### City of White Nights (18a): all places

The false ladders:

| script | flag | part | falls to (x y z) |
|---|---|---|---|
| 32 | 23d | `EVA_bl08` | 4055 9010 2389; 4281 9984 2531 |
| 33 | 23e | `EVA_bl09` | -362 8840 4572; -411 9814 4978 |
| 34 | 23f | `EVA_bl05` | 4277 8084 914; 4667 9060 1017; 4989 10035 1113 |
| 36 | 240 | `EVA_bl01` | -3578 6594 -1590; -4173 8544 -1858 |
| 37 | 241 | `EVA_bl02` | 1991 6325 -3326; 2177 7299 -3628; 2508 9252 -4170 |
| 38 | 242 | `EVA_bl03` | 3217 6252 -2067; 3784 8203 -2399 |
| 40 | 243 | `EVA_bl07` | 2860 5107 1631; 3174 6080 1831; 3426 7056 2003 |
| 41 | 244 | `EVA_bl04` | 2296 3325 -1519; 2620 4299 -1713; 2921 5280 -1878; 3215 6251 -2064; 3778 8202 -2384 |
| 42 | 245 | `EVA_bl06` | 2467 3176 913; 3069 5128 1178 |

The 24 sand floors:

| rim, hole | rim flag, hole flag | part | from (x y z) | falls to |
|---|---|---|---|---|
| 150, 151 | 109, 107 | `EVA_qs01` | 820 7902 4262 | 870 8879 4494 |
| 152, 153 | 24c, 264 | `EVA_qs02` | -4176 7676 1127 | -4393 8651 1186 |
| 154, 155 | 24d, 265 | `EVA_qs03` | -4500 8563 -1344 | -4692 9541 -1393 |
| 156, 157 | 24e, 266 | `EVA_qs04` | -4125 9489 -2936 | -4309 10465 -3053 |
| 158, 159 | 24f, 267 | `EVA_qs05` | -2820 9436 -4220 | -2909 10409 -4376 |
| 160, 161 | 250, 268 | `EVA_qs06` | 319 6397 -3979 | 333 7373 -4207 |
| 162, 163 | 251, 269 | `EVA_qs07` | 3286 5242 -1255 | 3432 6219 -1317 |
| 164, 165 | 252, 26a | `EVA_qs08` | 4325 8163 -1439 | 4526 9141 -1480 |
| 166, 167 | 253, 26b | `EVA_qs09` | 4886 9097 -176 | 5041 10073 -181 |
| 168, 169 | 254, 26c | `EVA_qs10` | -2881 4626 -1622 | -3369 6578 -1888 |
| 170, 171 | 255, 26d | `EVA_qs11` | 1277 3408 -2616 | 1529 5361 -3107 |
| 172, 173 | 256, 26e | `EVA_qs12` | 2384 4324 -2154 | 2812 6275 -2498 |
| 174, 175 | 257, 26f | `EVA_qs13` | 3103 4231 -364 | 3402 5202 -387; 4103 7157 -430; 4696 9106 -464 |
| 176, 177 | 258, 270 | `EVA_qs14` | 3735 7073 1692 | 4205 9024 1903 |
| 178, 179 | 259, 271 | `EVA_qs15` | 3782 6142 408 | 4055 7122 439; 4271 8094 470 |
| 180, 181 | 25a, 272 | `EVA_qs16` | 2766 3235 -55 | 3047 4212 -39; 3376 5187 -9; 4090 7139 47; 4407 8116 61 |
| 182, 183 | 25b, 273 | `EVA_qs17` | 2321 2304 -797 | 2592 3284 -861; 2847 4257 -914 |
| 184, 185 | 25c, 274 | `EVA_qs18` | 684 5404 -3580 | 740 6384 -3838; 823 7354 -4120 |
| 186, 187 | 25d, 275 | `EVA_qs19` | 661 2462 -2503 | 904 5391 -3387 |
| 188, 189 | 25e, 276 | `EVA_qs20` | 2348 6308 -3161 | 2943 9236 -3853 |
| 190, 191 | 260, 277 | `EVA_qs21` | -1149 3546 -2714 | -1620 7448 -3920 |
| 192, 193 | 261, 278 | `EVA_qs22` | 1201 2102 1937 | 2024 6980 3332 |
| 194, 195 | 262, 279 | `EVA_qs23` | 2173 3137 1547 | 2689 5089 1908; 2962 6066 2114; 3227 7042 2316 |
| 196, 197 | 263, 27a | `EVA_qs24` | 2206 2330 -1155 | 2485 3311 -1261; 2828 4284 -1404; 3153 5260 -1522; 3400 6231 -1606 |

## The dungeon after the end

### Dragon Lair Cave, centre (2f9): the way that four victories open, and the warp

*After the end, both sides, not needed.*

The way north (door 6 to 2f4 and on to 2fe, Radian) is filled by a piece of floor of its own. It is taken away only when all four dragons are beaten: flags 1f5 (Baade, 2fd), 1f3 (Kelvin, 2fb), 1f4 (Parsec, 2fc), 1f2 (Cepheid, 2fa), in any order. Each flag lights one frame in the centre. The last victory shows the opening in a short scene (416.10). The statue place asks: travel, or cancel. From flag 1fc on (Radian beaten) there is a line between them: proceed, the warp to the Distortion Corridor (226). Cancel walks Jack back.

* **What does it:** room 2f9 script 2.0 words 85-200, 2.100; scenes 416.3, 416.5, 416.7, 416.9 set the flags, 416.10 opens, 416.12 sets 1fc. Parts waku05, waku03, waku02, waku04 (one a dragon in the order above), waku01 and chinryu01 (open), EVA_kabe01 (wall), EVA_hikari01 and 02; ground piece 2.
* **For a port:** Wall part and floor piece must change together: with the wall hidden and piece 2 still on Jack is stopped by nothing visible. The state is made anew from the flags at each entry.

### Warps behind the dungeon after the end (2f9, 226, 266, 27a, 2a1, 2cd, 2d9)

*After the end; the only way into 226, 27a, 2cd and 2d9.*

One scene takes Jack to a room that depends on the room he is in: 2f9 to 226 and back, 266 to 27a (at 100 0 -100) and back (at 100 0 1100, turned round), 2a1 to 2cd while flag 63e is on (Gabriel waits), else to 2d9; from 2cd and 2d9 back to 2a1 (at -3500 0 -100). The warp in 2a1 is hidden and does nothing without flag 65a. The picture fades in 60/60 s between 2f9 and 226, on all other ways in 90/60 s. The warp in 266 is dead until flag 659 is on (Valkyrie or Quasar beaten). In each round the first use from 2f9 plays 416.13 (flag 63c). Flag 659 is never cleared: in later rounds the warp in 266 works from the start.

* **What does it:** scene 416 script 28; room 2a1 2.0 and 2.101, rooms 2cd and 2d9 2.100, room 2f9 2.100; part EVA_ex_warp01.
* **For a port:** The target must be chosen from room and flag, not stored in the warp. A later round has 65a on from the start (flag 1281).

### Distortion Corridor: wrong doors lead back to the start (226 to 22f, 249 to 24d, 264 to 26d, 278, 279)

*After the end; needed.*

A maze by doors that all look like ways on. First part, from 226: the right way is 226 door 2, 229 door 3, 22a door 3, 22b door 2, 22c door 3 to 2b4. A wrong door (227/2, 228/3, 229/2, 22a/2, 22c/2) puts Jack back at entry 1 of 226. Dead ends with a find: 227 door 3, 228 door 2 to 22d; 22b door 3 to 22e. Second part: 22f, 249 door 3, 24c, 24d (gliding floor), 264, 267 door 3, 268 door 4, 269 door 3, 26a door 4, 26b door 4, 26d door 1, 278 door 4, 265, 266. Every wrong door there leads to entry 1 of 24d, before the gliding floor, so the ride has to be made again. Side ways: 24a and 24b, and 279.

* **What does it:** door table of the rooms (tools/py/doors.py); the doors have no condition.
* **For a port:** Doors whose way back is another door than the one used: a port must not make a return door by itself.

### Distortion Corridor 24d: the gliding floor

*After the end; needed.*

Step on zone 100 (x 1304 to 1462, z 4 to 203): Jack walks to (1298, 0, 93), the floor plate EVA_move_g01 starts 50/60 s later and carries him to (-1496, 0, 102) at 8 a picture. Seven lamps EVA_L01 to EVA_L07 light up one after the other, 50/60 s apart, and the camera flies along (350 pictures). Then he walks to (-1700, 0, 102) and the plate goes back empty. The controls are off all the time. No script takes him back: from the far side there is no ride.

* **What does it:** room 24d script 100, words 20 to 260.
* **For a port:** Plate and man are moved by two separate orders that must stay in step; a port with another picture rate has to scale the 8 a picture and the 350.

### Distortion Corridor (2b4): eleven doors that lead into the same room

*After the end, both sides.*

Only door 1 (to 22c entry 3) and door 9 (to 22f entry 1) leave the room. The others put Jack at another door of the same room, without a fade: 2 and 13 lead to each other, so do 3 and 5, 4 and 11, 6 and 10, 7 and 12; door 8 comes out at door 1, but door 1 is a real exit. The room is two separate floors. On the first are doors 1 to 5 and 11 to 13, on the second 6 to 10. So coming from 22c only door 12 leads over to the second floor and to exit 9; coming from 22f door 7 or door 8 leads back.

* **What does it:** room 2b4 scripts 2.2 to 2.8 and 2.10 to 2.13: walk to place 50+n, be put at place 50+m, walk to place m. Script 2.1 (to door 8) is not started by any door. Two pieces of ground (doors 1 to 5 and 11 to 13; doors 6 to 10).
* **For a port:** A door with room 0 and a script number, and a jump inside the room without a fade; the walk before and after it is done by the script (flag 0 on).

### Shrine of Fray, covers in front of doors (285, 286, 288)

*After the end, each round.*

A cover stands before some doors. Jack must KICK it; stepping there does nothing. It moves away with sound 321, the filter part vanishes, and when the motion is over a flag is set; only then the door works. 285: cover 01 before door 2 (to 286, flag 65e), cover 02 before door 3 (to 27e, flag 65f). 286: cover before door 2 (to 288, flag 662). 288: cover 01 before door 2 (to 2a0, flag 664), cover 02 before door 3 (to 289, flag 663). They stay away until Ethereal is beaten (416.26). Rooms 27a, 27b, 27c, 27e, 27f have the same (65b, 65c, 65d, 660, 661).

* **What does it:** rooms 285 2.200, 2.201; 286 2.200; 288 2.200, 2.201: "end if not actor_bits and 4" = the foot of the kick; doors 285 2.4, 2.6; 286 2.3; 288 2.4, 2.6 begin with "end if flag == 0"; parts EVA_cover01, 02, SpWaveFilter01, 02; 2.0 hides them when the flag is on.
* **For a port:** Event areas that answer a kick only. Before the flag the door does nothing at all, no text and no rattle. Without the filter in front of the cover the hint is gone; without the kick the dungeon ends in 27a.

### Shrine of Fray 27c and 27d: the door of light

*After the end; from 6:30 to 18:30 only.*

Floor zone 100 lies before a wall of light, EVA_tobira01 (x -857 to -716, z 1950 to 2586). By day it fades out in 30/60 s when Jack steps on the zone and the barrier is off at once; when he leaves the zone, and is not in the doorway itself, it comes back in 60/60 s. At night it stays shut; whoever stands there at 6:30 sees it open. A second light, tobira01_L, shows by day and fades in at exactly 6:30 and out at exactly 18:30, in 60/60 s. From the other side (27d) the same door has no hours. Whoever comes in through it finds it open. The treasure behind (chest in 27d) can thus only be had by day.  Whoever stands there at 18:30 keeps it open until he steps off.

* **What does it:** room 27c scripts 100, 256 and 0 (floor piece 3); room 27d script 100.
* **For a port:** Clock to the second against zone scripts, floor piece on and off with a fade. If the pass through 6:30 is skipped by a jump of the clock the light stays wrong until the room is entered again, since script 256 asks for equality.

### Shrine of Fray, the door that opens only at night (286 to 287)

*After the end; from 18:30 to 6:30.*

Door 3 of 286 is a wall by day. By night a second light, tobira01_L, lies on it: it fades in at 18:30 and out at 6:30, in 60 (in 27c it is the other way about). While it is night and Jack stands on the area before it, the wall fades in 30 and its floor piece goes off; it closes in 60 as soon as he has left the area and the threshold. If he is waiting there when 18:30 comes it opens then. From inside (287) it opens at any hour, so nobody is shut in. Behind it are only chests, it is not needed.

* **What does it:** 286 2.100 (area 100), 2.256 (hours 156c60 and 3cf960), 2.0 lets out whoever enters standing on piece 3; 287 2.100; parts EVA_tobira01, tobira01_L; ground piece 3 in both rooms.
* **For a port:** The clock must run in the dungeon, and 2.256 asks for exactly this minute: a clock that jumps over 6:30 or 18:30 leaves the wrong look until the room is entered again. The rule itself asks "before" and "after" and stays right.

### Shrine of Fray, crest door (2a0 to 2a1) and its hint (284)

*After the end, needed to reach Lezard or the warp.*

Door 2 of 2a0 opens (fade 30) only while Jack has the Boundary Crest, thing 939; it closes again behind him (fade 60). There is no text without it. The crest lies in the chest of 283. An inscription in 284 (stand before it, face 0 degrees, talk or confirm) shows a picture of the place with one text, scene 416.20. At the end of a round the crest is taken away and the chest is full again.

* **What does it:** 2a0 2.100 (area 100, piece 3, EVA_tobira01); 283 2.202 (flags 852 and 853); 284 2.100; 416.26 takes the thing and clears 852.
* **For a port:** The door asks the bag of the leader each time, not a flag. Without the reset at the end the second round cannot be the same.

### Dungeon after the end: what is put back after a round (2db, 2f2 or 148)

*After Ethereal is beaten.*

Jack wakes at home: Jack's Place 2f2, on the nonhuman side (305 = 2) in room 148. All covers, the four dragons, 1fc and seven chests are reset, the crest is taken, 393 starts a new round at the next entry of 2f9. The first time he learns the ability of flag 77a (level 1, a window tells it). From then on 1281 is on: 416.1 no longer sets the waits for Cairn, Valkyrie and Lezard, but the one for Quasar (658) and the warp of 2a1 (65a).

* **What does it:** scene 416.26 words 844-881 and 416.1 words 1337-1369.
* **For a port:** A reset of exactly these flags: 65b to 65f, 660 to 664, 1fc, 1f2 to 1f5, 1298 off; 393, 1281 on; finds 83c 83e 842 846 848 84a 852 = 0.

## In many rooms

### Doors with a condition: 95 rooms (not counted as special in the sum)

*By story.*

A door record can have conditions. The first that is true wins; here the record mostly leads to no room (0) but to a floor script (11 records in 8, 63, 6f, 91, 96, 133, 13d, 13e, 140 lead to another room). That script plays a remark, turns Jack round and walks him back, or it starts the next scene of the story. Several of these flags are set by nothing in the finished game (74, 1cd..1cf, 1f7, 1fa, 230): old chapters 504, 600, 601 and 704.

* **What does it:** list with tools/py/doors.py: 8, a, 14, 15, 31, 36, 3c, 40, 42, 44, 50, 59, 60, 63, 6f, 77, 78, 83, 86, 8c, 8e, 90, 91, 94, 95, 96, 9c, a0, a2, a3, a5, a6, a9, ac, ad, b8, be, bf, cb, ce, d1, dd, ed, ef, f0, f8, f9, fe, 105, 113, 115, 116, 11c, 120, 122, 123, 125, 126, 129, 130, 131, 133, 139, 13a, 13d, 13e, 140, 181, 182, 183, 18a, 196, 1a1, 1f4, 1f5, 1f8, 1fb, 1ff, 201, 204, 209, 20c, 222, 223, 224, 230, 25c, 26c, 2a8, 2b1, 2e4, 333, 3aa, 3ac, 3df.
* **For a port:** Keep the order of the records of one door. Door 5 of room 8 (flag 3fa: to 4, else 7), door 2 of 13d (flag 29e: to 133, else 13b) and door 3 of 133 (flag 11a1: to 13e) lead to different copies of a place by story.  A first record without condition hides all later ones: 90 door 7, a8 door 4, bc door 2, c9 doors 2 and 5 are always locked.

### Ladders, first 15 rooms (32 have scripts, see the next two entries): 42, 4c, 4d, 62, 6a, 71, 72, 73, 74, 75, 77, 7a, 7e, 86, 137

*Always; mostly the only way between two levels.*

Jack faces the ladder (within 90 deg; in 71 to 77 any direction) and presses a button; in 42 stepping there is enough. The number of the ladder goes into one counter for the whole room. A part of the script lets the others wait at a waiting place until it is 0, but a goto without condition right before it jumps over it: nobody ever waits, companions climb behind Jack as they arrive. Then get on, climb (the middle motion is repeated 0 to 12 times by the length of the ladder; three ladders of 7a have none), get off, walk to a fixed place. People in a hurry do it at speed 2. In 4c, 4d, 6a, 71, 73, 7e and 137 a ladder leads to another room: the picture goes dark in 120/60 s during the climb.

* **What does it:** door scripts with flag d3..d8 (6 bits; set in all of them, 42: b, 72: b and d, but in effect asked by nobody); motions 8, 9, 10 and 11, 12, 13 of place 2 (14, 15, 16 the other way); waiting place = the place 50 and up named in the script.
* **For a port:** Do not add the waiting: the original does not do it. A companion without a model is simply put there.

### Ladders between two levels: 14c, 153, 190, 196, 19a, 19c, 19e, 1a2, 1a9, 1aa, 1b8, 1bd, 1d5, 1d7, 1e7, 209

*Always.*

Button at the foot or top within 90 degrees (1d5, 1d7, 1e7: any direction, but nothing leads into these three rooms). The part that lets others wait is jumped over here too. In 14c, 153, 190 (script 9), 1aa (1), 1bd (1) and 209 it leads to another room with a fade of 120/60 s.

* **What does it:** door scripts of the rooms; flag d3 (6 bits) = number of the ladder in use, asked by nobody in effect.
* **For a port:** No lock: in the original several people may be on one ladder.

### Torture Room (310), climbing

*Always.* (likely)

At places 253 and 254 Jack climbs by talk or confirm (motions 8, 9, 10 up and 11, 12, 13 the other way). The second one ends with a fade of 120 and the change of room.

* **What does it:** 310 scripts 2.1 and 2.2.
* **For a port:** A door that is a climb; the companions follow by the same script.

### Places to save by story: 122, 139, 13a, 188, 1a1, 1f4, 1f8, 272, ad, f0 (and unused d, 31, 3c)

*Only where V73 has the number of the room; 188 from flag 12aa on. V73 never gets the numbers of d, 31 and 3c, so those three never work.*

The flag pole stands in the room only when it is the one the story has put up; button at it, facing it within 90 deg, starts scene 800 script 5. In 1a1 a piece of floor (RLF_Normal04) is hidden unless V73 = 417. 148 also has a phonograph with a list of pieces (window 7).

* **What does it:** scripts 122 102, 139 106, 13a 106, 1a1 102, 1f4 104, 1f8 111, 272 101, ad 104, f0 103, 188 100 (d 103, 31 108, 3c 106 unused); phonograph 148 script 101, V26 = the piece playing.
* **For a port:** V73 kept in the save.

### Beds: save and sleep in 2f2, 148, 1d, a3, 12e; only save in 2a8, 2b1, 3ac

*Only the bed of the room in V73.*

The save figure at the bed works only if V73 is this room: 754 = 2f2, 328 = 148, 29 = 1d, 163 = a3, 302 = 12e, 680 = 2a8, 689 = 2b1, 940 = 3ac. V73 is never set to 940: the figure of 3ac never works. In 2b1 even the floor to it is off otherwise. "Sleep" is offered only in rooms 754, 163, 29, 328, 6, 75 and 302 (decimal), elsewhere only "Save"; 6 and 75 have no save figure, and the scene has no waking up for them. Sleeping needs a yes, fills the HP of the leader and three companions, and always ends at 7:00: of the same day when it is before 7:00, else of the next. The hour cannot be chosen; a text "Sleep for how many hours?" with one to six hours is still in the room and unused. With flag 7c2 on the clock does not move and the night does not count.

* **What does it:** scene 800 script 5; rooms 2f2 2.101, 148 2.100, 1d 2.100 and 2.101 (two beds), a3 2.101, 12e 2.100, 2a8 2.113, 2b1 2.102 and 2.0, 3ac 2.112; person 2126; 34c = 2 for the 60 before the clock is set, then 0.
* **For a port:** 34c must be 2 for exactly this moment and after the start of script 1 of person 265: the scenes that wait for "slept" see it only there.

### Travel statues (14 rooms, person 2215)

*Before and after the choice; they work only while flag 1279 is on and 313 is 0.*

Within 200 of a statue it lights up and counts as awake. Being in the room is enough to have found it (640 to 64d, set as soon as its script runs), it need not be touched. Talking or kicking opens the map with the statues found; there is no price and no hour. A statue whose refusal flag (1232 to 123f) is on stays dark and says "Huh? It's not working!". While 1279 is off nothing happens at all and nothing is said. While 313 is on (and 1279 too) it stays dark and says the same "Huh? It's not working!". The clock stands meanwhile (flag 0).

* **What does it:** person 2215 pieces 2.1, 2.2, 4, 5; scene 800 script 4 (window 18, answer - 2 = statue); 2f9 has no figure but an area (2.100, v0 = 7): it asks by window 9 as soon as Jack steps on it and does not look at 1279 or 313; with flag 1fc a third answer starts scene 416.28.
* **For a port:** The three states apart: silent (1279 off), refusing (313 on or own flag), awake.

### Music by place or by who is there: 58, 79, 10a

*79: Donkey from 19:00 to 5:00. 10a: Martinez, Santos, Rika in the evening, about 18:00 to 21:50.*

58: while the camera is in its area 2 music 56, else 5. 79: within 2000 of the place where Donkey plays music 28, beyond 3000 music 14 again; between the two what plays goes on. 10a: with any of the three at the evening place music 45, else 71 before 7:00 and after 18:30, 11 by day.

* **What does it:** script 297 of the rooms; flag 1270 and place 1538 704 -2001 (79); flags 1271..1272, 128d, 128e (10a).
* **For a port:** The two distances of 79 are there so that the music does not flicker at the border.

### Rooms where music follows a person (324, 3ac)

*Party Room by the hours of Cornelia and Pinky, Blue Town 14:45 to 21:30.*

324: music 49; 50 while Pinky is at her place (14:10 to 16:50), 134 while Cornelia is (20:15 to 22:51). 3ac: music 48 begins when Jack is within 2000 of -4508 0 4445 while Ernest is there, and ends only beyond 3000 or when he leaves; else 68 before 7:00 and after 18:30, 8 by day

* **What does it:** 324 2.297 (126d and 126e, 128c), 3ac 2.297 (1273).
* **For a port:** Two distances, or the music flips at the border.

## Small games

### Lottery with four reels (Sheila 2a8, Startis 333, Maddock 230, Hyann 106)

*At the hours the seller stands there, any day.*

A ticket is bought by talking. Cross stops the reels one after the other; the sign is drawn at that moment, so skill does not help. Four equal signs win, all other results nothing. Sheila, Vancoor Square 7:40 to 22:00, and Hyann, Forest Metropolis 13:00 to 17:00: 10 for a prize of 1,000. Maddock, White Town 6:45 to 19:00: 50 for 5,000. Startis, Black Town 9:30 to 1:00: 100 for 10,000. The chance is 1 in 128: after three equal signs the fourth is right only 1 in 8. If Jack wears a thing with effect 113 one sign is missing and the chance is 1 in 72; then the lottery pays more than it costs (about 139 for each 100).  When all four stand, cross once more gives the result. After it the seller asks again.

* **What does it:** files 1320, 1338, 1490, 1396 piece 4 (window 12: 2 and more = won, 1 = lost, -1 = gone); Reels_Step 00391c00, Reels_Build 00392070; V91 games, V92 wins.
* **For a port:** The rule for the fourth reel. With four free draws one wins twice as often (1 in 64).

### Odd or even with Hyann (106)

*9:00 to 12:55, only while Jack is in the guild (3f5: before the choice from 506.18 on, after it only on the nonhuman side), with Jack at most 5 levels below Hyann, and until he is a friend.*

Stakes 10, 100, 1,000, 10,000, one after the other within one talk; Jack must have each stake in hand, or it ends. The number is drawn by the program after the guess: 1 of 2. A win brings back double the stake. A loss or stopping ends it, and the next talk begins at 10. After the fourth win Hyann cannot pay and asks until Jack agrees, returns the last stake (10,000) only, and becomes a friend.

* **What does it:** file 1396 piece 4 words 558 to 1550 (person 190, own_story counts the throws).
* **For a port:** The doubled last prize is never paid; the count must fall to 0 at the start of a new talk.

## On the disc, not in the game

### NOT IN THE GAME: lifts and ladders in 2a, 2c, 2d, 35; arena scripts 5f:300 and 301; lock in Algandars Castle 63; noise in cf

*Never: no door of a room with a name on the map leads to 2a, 2c, 2d or 35 (only 32 and 33 lead to 2a); the rest waits for flags nothing sets.*

2a, 2c and 35 have lifts that ask, ride and let others wait (flags 357, 2f3, 2f5, 359, 35b). 5f:300 waits for flag d9, which nothing sets. The left statue of 63 has a lock to kick only when flag 1d2..1d4 is 3, which is the demo for the E3 fair; in the game a kick only shakes it. cf:101 plays only after flag 34a, which the unused scene 504.1 sets, and cf:0 while flag 74 of the same old scene is on.

* **What does it:** as named; 63:202 and 63:5 (flag 1297).
* **For a port:** Leave them out, or keep them shut. In the game 63 door 5 opens for scene 424 (flag 1175) or the job of Ardoph (flag 30a..30b = 2), else Jack refuses.

### Dragon Lair rooms nobody comes to (2a2, 2be, 2d1)

*Never.* (likely)

These three look like the first rooms of three arms and have a way out to 2f9, but 2f9 leads to 2a7, 2c2 and 2d2 instead. The only doors to them are in the rooms behind them, and no script orders them.

* **What does it:** door lists of all rooms; no "order room 674, 702 or 721" in any script.
* **For a port:** Do not wonder at them; not a missing door of the port.

## Open

- Wind Valley 11c: where each wind sets Jack down is worked out from the direction of totem and gust and the islands behind it (all 13 fit one island); the exact landing point is in the person motions 51 and 52, not measured.
- Dichett Region dc: what happens to a companion standing on a sinking stone is not known.
- Sediche Region 125: door 1 leads to a low piece of ground of its own (y 408) with only chest 208 (Life Berry, flag 7d2); the rest is entered by doors 2, 3 and 4. From the floor data, not tried.
- Ladders, repeats of the climbing motion: 42 2; 4c, 4d 7; 62 6; 6a, 7e 3; 71 0; 72 12, 7; 73 7 (script 6: 0); 74, 75 7; 77 11, 7; 7a 3, 1, none (scripts 5 to 10), 0 (11 to 18), 1; 86 4; 137 1; 14c, 153, 1b8, 1bd 6; 190 0 (scripts 9, 10: 1); 196, 19a, 19c, 19e, 1a2, 1a9, 310 0; 1aa 7; 209 1. 1d5, 1d7, 1e7 use other motions.
- Rooms 2a to 2d, 32 to 35, 5f: old kind of text file; their questions were not read.
- 18a, false ladder 38: It works only once, but nobody is shut in: the falls of 41 end on the same ring at (3778, 8202, -2384), and sand floor 188 with ladder 10 or 11 leads there as often as one likes. From the floor data, not tried.
- Doors that nothing leads back to: 1d5 door 1 to 22a, 1d7 door 2 and 1d9 door 2 to 22d, 1df door 4 to 261, 1e3 door 3 to 277, 1e5 door 3 to 1d3, 1b0 door 2 to 1ad, 1b1 door 2 to 1b2: left over. Nothing leads into the nameless rooms 1d5 to 1e5, no door and no order by number in any script; and in 1b0 and 1b1 no ground has the number of door 2, so it cannot be used.
- Locks 75 to 90, 17f, 180, 1b1: The doors of Theater Vancoor, the inns and the shops ask these flags, but by flags.csv nothing sets them (8d and 8e only by 209 script 100, which nothing starts, 8e also by scene 605.4, which nothing starts either): never locked in the game.
- 27c at 6:30 and 18:30: Whether a jump of the clock (bed, scene) can step over the one minute was not tried.
- Persons who lead Jack on foot: not searched through; those named in quests.csv (Achilles to 281, the cafeteria job, 510) are scenes. Command follow (c6) is never used on the disc.
- Records for Ernest (48) and Martinez (198): Settled in recruiting.csv: Ernest is lent any of 743 to 772 but 750, brings it back the next day and joins; Martinez wants 723 to 738, 741, 742 or 750 and joins on a later day; after any other both only ask again.
- Text of 416.20: "The wall has collapsed. All is as it should be. The next world beckons." It does not name the crest.
- Delivery of the hide with Jarvis (280, 281, 2a8, 2c6, 2e4, 333, 3aa, 3ac): he calls Jack back at wrong turns; it starts only with flag 71, which no command on the disc sets by itself, so it never starts.
