# Commands of the story scripts

Every command of the story scripts, 00 to ff, read from its function in the game.
The file format, labels, names of actors and variables, and conditions are in [story-scripts.md](story-scripts.md).
The table of functions is at 37fef0 (filled by 374fe0). `Script_Run` 2c5990 calls them.

## How to read this

- Numbers are hexadecimal. Counts, and the numbers inside examples, are decimal unless they end in `h` (examples are printed by `storyscript.py`).
- **uses / scripts**: counted over the whole disc (USA) with `storyscript.py`: 1150601 commands in 15950 different scripts. Counts of single kinds inside the descriptions and the "x" behind the examples are from an older count without 170 of them, so they can be a little low. A script that is on the disc several times counts once.
- **example**: the most common form, how often it occurs, and one place: `f` file, `s` scene, then the piece, `w` the word in the script (decimal, from 0).
- **b** is the third byte of the command word (bits 10-17). "b0" is its lowest bit, "b4-7" a field of it. In the tool it is the number after the slash: `own /1 3` has b = 1.
- "w0, w1" are the argument words in order. "word 1 low" is its low half.
- "likely" = not proven. "not known" = the place of the value is known, its meaning is not.

### The command word

| bits | |
|---|---|
| 0-7 | number |
| 8-f | how many argument words follow (from f0 on: something else, no words follow) |
| 10-17 | b |
| 31 | (bit 1f in hexadecimal) go on with the next command at once. Without it the script stops here until its waits are over, or until the next picture |

### What a function returns

| value | the script |
|---|---|
| 0 and below | skips the arguments and goes on. **An error (-1, "actor not there") does not stop or repeat anything** |
| 1 | is left now (end; become only in special cases, normally it returns 2) |
| 2 | goes on at the place the command has set, even without bit 31 (jump) |

### Codings used by many commands

| name here | |
|---|---|
| **actor** | one word: low half the person, bits 10-17 the copy. "b0: actor" = with b0 this word comes first; without it the script's own actor is meant |
| **part** | a field of two bits: 0 the whole actor, 1 four words with the name of the part follow, 2 the script's own part |
| **point** | read by `Script_ReadPoint` 2ce100. 0 the own actor, 1 an actor (word), 2 a part of the room (4 words), 3 a number of a place, 4 three floats |
| order of the words | target (actor word, number or three floats), then the name of the part, then the offset. A place that does not exist counts as 0, 0, 0; a missing part does so only in the commands that use Script_ReadPoint (30 and others), in 54 a missing actor or part gives -1 and the camera stays. With three floats as target the offset is never turned |
| **thing** | the numbers 26ac to 26b5 stand for the thing whose number is in own variable 0-9 (`19`, `1a`, value kind 4 of `14`, condition 10) |
| **offset** | 0 none, 1 three floats along the axes of the world, 2 three floats turned with the thing |
| **result** | saved variable 17 (11h) for 19, 20, a0 b, d3. Saved variable 18 (12h) holds the answer of a window |
| time | in pictures of 1/60 second, unless something else is said |

## 03 wait: what can be waited for

w0 low half is the kind, high half says which. A script holds at most 8 waits (12 bytes each, from +80).
b6-7: 0 the script stands still, 1 the wait is noted but does not hold it up, 2 only asks (answer in variable 44d), 3 drops the waits of this kind.
`Wait_GoesOn` 2f36f0 does the tests.

| kind | uses | which |
|---|---|---|
| 1 time | 11951 | next word: a float, 1/60 seconds. Counts with the step 37f330, so it is right at any picture rate |
| 2 loading | 6128 | mask: 1 vibration file, 2 pictures of the message, 4 textures, 8 models, 10 motions, 20 room, 40 sound, 80 files of persons, 100 scene file, 200 flat animations, 400 day plans, 8000 the queue of the disc is empty |
| 3 fade | 2414 | 0 the fade is over (2331 uses). 1 only until the old picture is caught (83). |
| 4 message | 14421 | 0 the message is closed. n = the text has come to a mark (text command 6) with number n or higher, or the message is closed |
| 5 camera | 604 | 1 motion and curves (also for as long as the camera is led by a motion of the room, or on a rail while it changes over), 2 swinging of the camera, 4 swinging of the target |
| 6 actor | 20351 | actor word follows. 1 motion (one that repeats without end does not hold up), 2 the route or any other movement under way (glide of `30`, swing, throw, push), 4 and 8 he has finished turning (same test), 10 fade of the opacity in the colour, 20 fade of the colour, 40 fade of the size, 80 particles of the model gone, 100 blending from one motion to the next |
| 7 script | 1482 | number, kind, place in the list; any = ffff for the number, ff for the two others |
| 8 vibration | 16 | |
| 9 room | 0 | 0 change of room or program, 1 the night is over. No script waits this way; 44 and c5 set this wait themselves |
| a part of the room | 3448 | b0-1: part. 1 motion (8000 with it: also of all parts below), 2 opacity, 4 colour, 8 size: these three ask for any such fade in the whole room, the part is not looked at; 10 the particles of this part (it must be an emitter) are gone |
| b film | 29 | 0 it is over, 1 it has begun, 2 picture n (float) is reached |
| c sprites | 26 | low byte layer, next byte sprite, third byte kind of the animation (6 place in the picture, 7 colour, 8 place, 9 size, a turn); ff = any |
| d music | 29 | 0 nothing plays, 1 the change of volume is done |

## 0x Flow of the script

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 00 end | 2ce030 | 19848 / 15950 | Ends the script. A scene script (kind 1) also frees its text and vibration file. Returns 1. | `end` x19646, f220/2.0 w147 |
| 01 become_if | 2cdd50 | 275 / 274 | Turns into another script if a condition holds. w0: low half number, top byte kind of condition; then its two words. b0-3 kind of the new script, b4 actor word: only used to find and start the new script, afterwards it belongs to the actor of the old one. Variables, part and place are kept. Returns 2 when it has changed (the new script goes on at once); 1 only when the old one had passed a label of kind 7 or the start gave -1; 0 when the new one is put off; -1 on an error. All uses have b = 1. | `become script 2 kind 1` x38, s406/1.0 w665 |
| 02 jump | 2cdc90 | 233760 / 14486 | Jumps if a condition holds. w0: bits 0-17 distance in words, with sign, counted from behind the command; top byte condition (0 = always, then no more words). Returns 2. | `if self has a model goto 15` x2945, f1214.3243/0.51 w8 |
| 03 wait | 2cd970 | 60899 / 12118 | See the table above. | `wait message` x10404, f236/2.102 w102 |
| 04 start | 2cd630 | 17402 / 4621 | Starts another script. w0: low half number; bits 10-13 hand over actor, part, variables, place; top byte condition. b0-3 kind, b4 actor word, b7 notes a wait (kind 7) until it is done. No such script: -1. Order: first word, the two words of the condition, actor word. An actor that is handed over (bit 10) replaces the one of b4. b7 notes its wait only when a new script was started and is still there after the start: if it runs already and may run only once, `04` with b7 does **not** wait for it. The wait is for that place of the 48 with that kind and number. If the new file starts at once (bit 0 of its word 1), what is handed over reaches it only after its first turn. When the file allows it only once (bits 1-2 of its word 1) and it runs already, no second one starts, the running one is only marked as asked for again (variable 44e); without that rule a second one starts. No place free: nothing happens. The answer is 0. | `start script 1 kind 2 +actor +part +variables +place` x2129, f252/2.99 w517 |
| 05 end_if | 2cd580 | 12294 / 3524 | Ends the script if the condition in b holds. Two words. | `end if not self leads` x1596, f236/2.102 w10 |
| 06 scene | 2cd540 | 791 / 623 | Orders a scene file. w0: bits 0-e number. b0: into the second place for scenes (never set on the disc). The order is only noted; a `04` for kind 1 behind it is put off until the file is there. After the round of the 48 scripts all running scripts of the old scene are stopped (their parts behind label 7 run), also the one that gave the order, and the file is ordered; when the same file is loaded already in the first place and that is the one in use, nothing that runs is stopped and nothing is loaded anew; if the second place was in use (a fight sets it), the first becomes the current one and the scene scripts are stopped all the same, without reading the file again. Scripts that were put off before the `06` are dropped by it at once in every case. In a later picture, when it has come, each put-off script gets the lowest free place, not the one it was noted in. | `scene 809` x156, f348/2.100 w109 |
| 0a begin | 2cd4c0 | 682 / 594 | Starts another program (2c2e50). b0-5: 1 the field, at the end of a fight (11 uses), 2 a fight (662), 5 back to the title (3), 6 a fight, entered another way (6); 3 and 4 menus (no uses). It worked: flags 0 and 63 are set. Refused: flag 0 is **cleared**, flag 63 stays as it was. | `begin the fight (flag 63 = started)` x662, f1214.3243/2.300 w53 |
| 0b stop | 2cd340 | 1532 / 1204 | Stops another script, the first that fits; never one of its own kind and number, whoever the actor is. w0 as in 01. b0-3 kind, b4 actor word: only looked at for kinds 2 and 4 (without b4 the own actor's script is meant); for all other kinds the script of anybody is stopped. A script that has a part with label 7 runs that part first. | `stop script 298 kind 3` x1392, f268/2.1 w382 |
| 0d jump_table | 2cd0e0 | 495 / 412 | Jumps by a table of labels. b0-2 where the number comes from: 0 the word, 1 flags (low half first, high half how many more), 2 a variable, 3 the second of the day. b3 only an exact label; without it the last label that is not above. b5-7 kind of label. Returns 2 if it jumped. Without b3 it always does: when no label is at or below the number, to behind the command. 0 only with b3 and no match, or for a number below 0. The labels must be sorted. | `jump_table v1, labels of kind 0` x186, f1374.1277/2.10 w57 |
| 0e event | 2cd090 | never | Tells the one who listens to the script (+2c) a number. Never on the disc. | - |
| 0f pause | 2cd080 | 67601 / 12862 | Does nothing. Without bit 31 it makes the script stop for one picture or for its waits; that is what it is for. | `pause` x66991, f220/2.0 w151 |

07, 08, 09 and 0c have no function.

## 1x Values, party, fights, windows

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 10 flags | 2ccfe0 | 52090 / 4417 | Sets flags. Low half first flag, high half the value. b0-3 how many more flags take part (0 = one flag). | `set flag 0` x2524, f236/2.102 w86 |
| 11 screen_state | 2cccb0 | 92 / 32 | b0 clear: notes the state of the picture and may change it; b0 set: puts it back. w0 what: 1 switches and clocks, 2 drawing groups of the room and stop mark of the camera (while it is on the camera stands still), 4 colour of the room, 8 glow, 10 groups of actors, 20 hidden actors, 40 room hidden, 80 camera, 100 windows. w1 (only when noting) says for each what to do at once: bits 0-1 switches, 2-3 stop mark of the camera (1 off, 2 on), 4-5 groups of the room, 6-7 soft glow, 8-9 bright glow, a-11 new groups of the actors and 12-19 which of them count, 1a-1b actors 1 show 2 hide, 1c-1d the same for the room, 1e-1f windows 1 hide and hold. Used by the big spells. | `screen_state 16 202000h` x28, f1438.861/5 w3 |
| 12 clock | 2cc8d0 | 2448 / 699 | Clock. b0-1 which (0 the one in use, 1 and 2 the two clocks). b2-3: 0 set from the word (bits 0-5 picture, 6-b second, c-11 minute, 12-16 hour, 17-1f day; a field of all ones stays), 1 clock into a variable, 2 variable into the clock. b4 the plans of the people catch up: with a later time of the same day they go on to it, with an earlier one or the same every plan is begun anew; another day gives -1, but the clock is changed. With b4 the day in the word is not used. Not while clock 2 is in use. | `V1 = clock0` x1061, f1214.3243/4 w16 |
| 13 clock_switch | 2cc820 | 67 / 53 | b0-1 which clock, b5 use this one, b6-7: 1 stop, 2 run. | `clock_switch /40` x40, f654/2.100 w245 |
| 14 set | 2cc180 | 168063 / 14113 | Works on a value: see `story-scripts.md`. Kinds: = 131795 uses, `and` 13103, `or` 5232, + 4024, - 3950, rest 3866, / 3087, * 1028. Place 1011 is the script's own place, 1013 its own turn: written in degrees, but read back in radians cut to a whole number. Dividing by 0 gives 0. | `v6 = 0` x7652, f252/2.99 w543 |
| 15 own | 2cc0c0 | 4597 / 1981 | Changes who the script belongs to (not for scripts of kind 2 and 4, there only the part changes). b0 actor word, b7 the number comes from a variable; b1 four words with a part (0 = none). | `own /1 3` x614, s400/1.0 w414 |
| 16 fight_setup | 2cbd70 | 855 / 580 | Begins the description of a fight. w0 low the room of the fight, 37fb54 (nearly always ffff = the room set by 4c; 0 = where one stands), high 37fb56 (music: number of the piece, played with volume 25000). w1 two bits: bit 0 surprise attack, bit 1 a lesson: a win makes Jack master of the kind of his weapon. w2 three bytes: kinds of end conditions (37fb5c-5e); one word follows for each that is not 0. Then a word for 37fb6e, the scene of the fight (1 in nearly all, 2 the practice fights of scene 800; 3 to 7, 25 and 95 in a few, 0 in six), a word with the scene (low) and script (bits 10-1e) that follow, and a word with two halves for 37fb70 and 37fb72 (bundles of the enemies' files, see fight-course.md). | `fight_setup 1cffffh 0 1292 0 0 1 66341 a00096h` x176, f1214.3243/2.300 w23 |
| 17 fight_member | 2cbb80 | 4613 / 580 | Adds one fighter, of either side: the party is entered with it too. b0 actor. w0 low half place in the room, high half number of the battle script (0 the usual one, fffe = none); w1 low half 14h as a rule (nobody reads it), byte 2 which model of the person (0 the usual one); w2: bits 0-3 side (0 party, f nobody's), 4-7 leader, 8-b ailment brought along (0 none; f none, and no ailment ever takes hold of him), c-f set of motions, 10-14 variant of a creature, 16 the two motion sets change places, 17 cannot be hurt (numbers are shown, no HP is lost), 18 its voices are loaded, 19 blows never miss by chance, 1a no consequences for this person (HP, gauge, ailment and affection are put aside; only used in the practice fights of scene 800), 1b HP full at the start. At most 25 fighters; a real person only once. | `leader fight_member 150 20 16` x379, f1214.3243/2.300 w32 |
| 18 party | 2cba40 | 1836 / 229 | b0-1: 0 leaves the party (925), 1 joins (453), 2 leads (152), 3 becomes the marked one (whoever stands on the first four of the five places of the party loses the mark, a fifth would keep it; it is not the mark "must stay"): a sign on the card in the pause menu, no more was found (306). b7: on joining, also must stay; on leaving, even if they must stay. | `into the party: 1` x152, f1200/2.195 w79 |
| 19 items | 2cb700 | 8346 / 468 | Things of a person. b0 actor, b1-2: 0 give, 1 take, 2 which thing is the n-th (n = high half; the number goes into the variable in the low half, b6 is not looked at), 3 take all. Then low half thing, high half how many. b5 one more word (only when giving; bit 0 sets bits 1-2 of the last byte of the thing's entry to 1: not for sale, and it may be left behind when he is beaten), b6 the thing comes from a variable, b7 the count does. Result (not for 2, except -2, and 0 for 3): how many were given or taken; -1 no such person, -2 no such thing. Taking passes over things in use that are kept singly. The n-th counts from 0: the ten story things first, then the others. | `self items 65748` x333, s400/1.0 w428 |
| 1a wear | 2cb4a0 | 5170 / 645 | A thing in or out of use, or its figure. b0 actor. w: low half thing, bits 10-17 0 out of use, 1 in use (what is in use of the same group is taken off first), more than 1 in use without taking anything off; top byte group, 0 = any. b1 put it in or out of use. b6-7 the figure worn: 1 off for good, 2 shown, 3 hidden. For a person (below 131h) b6-7 always count for everything he has in use of the group, with or without b1; for all others only for this one thing, and b1 does nothing there. | `leader wear /40 1000000h` x389, f847/2.104 w236 |
| 1b window | 2ca710 | 8096 / 1333 | Sends an order to a window. Low half window, high half order. With b0 and order 7 a block of data follows, and each window has its own (below). Other orders are sent without data. With order 7 the windows 5, 6, 9, a and 17 open and come in by themselves, 7 and e only open, 4, 12, 14, 18 and 1b only get the order. | `window 24 order 5` x1185, f236/2.102 w200 |
| 1c come_back | 2ca520 | 700 / 509 | Where the player comes back to later. b0 room (low half), b1 way in (high half, 0 to 3f; 3f3 to 3f5 = the special places 1011 to 1013 decimal, whose place and turn are kept instead), b2 place (3 floats), b3 turn (3 floats). If only one of place and turn is given the other becomes 0. Slip of the original: 3e8 to 3f2 are worked out, but the low 6 bits of the number itself are stored. | `come_back /2 65536` x572, f366/2.101 w156 |
| 1d game_speed | 2ca500 | 37 / 32 | Speed of the whole game: a float to 37f9bc, by which every step of time is multiplied. On the disc 1, 0.65, 0.85. | `game_speed 1` x33, f1438.425/313 w1591 |
| 1e bundle | 2ca4a0 | 342 / 342 | A bundle of loaded files. b0 drop it, b4-6 which place, low half number. The disc only uses `/11`: drop place 1. | `bundle /11` x342, f236/2.99 w39 |
| 1f standstill | 2ca450 | never | The whole game stands still for so many 1/60 seconds (float to 37f9c8), if it may be paused. | - |

Blocks of order 7 for `1b` with b0, by window: 5 and 6 text (w0: bit 0 actor, 4-6 where the text comes from; then two words). 7 shop (two actors). 9 question (text file, lines, places: 8 words). a kind and thing. e actor and a number or variable. 12 one word. 14 actor and three bits. 4 and 17 actor. 18 thing and count. 1b a number or a variable.

## 2x Actors: model, motion, movement

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 20 actor | 2d4090 | 11015 / 3629 | Makes an actor. b0 actor. b6-7: 0 make it if it is missing, 1 always a new copy, 2 make nobody, only order or give back files. w: bit 0 model, 1 file with scripts, 2-9 sets of motions for the eight places, a brain (only with 2). Then: model word (low byte clothes, ff = from the record), file word, then **one word for each** motion set, number in the low half (the high half, nearly always 1, is not read). Outside a fight the file with scripts is refused (-1) for the first copy of a person who has a day plan, and the words behind it are not carried out. With b6-7 = 2 the high half is a count (8000h for good; below 0 gives that many back; 0 takes back only the mark "for good"). Result, only when a new one was made: person and copy. -1 = something failed. | `4013#9 actor 33 65537 70657` x1006, f236/2.202 w24 |
| 21 actor_away | 2d3fd0 | 2678 / 834 | Takes an actor away. b0 actor. w bit 0: remove it (b7: with all that hangs on it). Without: bits 1 and up say what to give back: model, scripts and movement, then the eight places for motions. | `leader actor_away 64` x454, f847/2.104 w249 |
| 22 model | 2d3df0 | 28986 / 11020 | Shows or hides. b0 actor, b7 hide, b6 with all that hangs on it. Makes the model if there is none. b1: he is watched: while he is out of the picture he is not drawn and his scripts rest (CameraFade_UpdateSight); without b1 not. b2 clears bit 1 of +a of the actor, set without it: the way he makes in a round is added to his place. With b2 neither his motion nor a push moves him on. (Not what wait kind 6 asks.) | `self model` x6904, f236/2.1 w131 |
| 23 motion | 2d3aa0 | 40215 / 8767 | Plays a motion. b0 actor. w0: low half bits of the order (for the usual motion only the low byte), bits 11-13 hand part, variables, place to the script of the motion. w1: bits 0-17 number; top byte 0 = the usual motion (stand, walk), else place of the set + 1. Then floats: b1 length of the blending, b2 start time (cancels the blending), b3 end time, b4 speed; b5 a word: how often it is repeated (n = played n + 1 times). b6-7 lay it over the running motion. For the usual motion only b1 and b4 count. If the top byte is not 0 and b6-7 are 0 the usual motion is taken away (a motion laid over the running one leaves it), so at the end he stays in the last picture of this one until another is ordered. Does not wait: use `03` kind 6. | `self motion 1.0, blend 4` x3617, f236/2.1 w132 |
| 24 motion_values | 2d3860 | 5783 / 5329 | Values of the running motion. b0 actor. w bits 0-1: 1 speed (float), 2 length of a step (float): the motion then runs as fast as he gets on, so that the feet do not slide (0 = off); bit 2 place in the motion (float); bits 3-4 and 5-6 whether he takes over the way (3-4) and the turn (5-6) that lie in the motion, 1 no, 2 yes. 5305 of 5783 uses are the plain word 8: the motion does not move him on. The speed is set only 7 times. b6-7: the speed is meant for the motion laid over, the place in the motion is then skipped, all else still counts for the running one. | `self motion_values 8` x5159, f236/2.1 w307 |
| 25 motion_stop | 2d37a0 | 2267 / 508 | Stops the motion. b0 actor, b6-7 the motion laid over. | `leader motion_stop` x302, s404/2.0 w1422 |
| 26 attach | 2d3480 | 2871 / 1555 | Hangs an actor on something. b0 actor, b1 on whom (word; without it the script's own actor), b2-3 its part, b4 a part of the room instead (b1 is not read then), b5 it keeps its place in the world, b6 the node is not tied, b7 the model is not tied (both: nothing happens). While he hangs his body rests: he does not bump, is not held by ground or walls and starts no events. His body bits are kept (+8) and put back by `27`; a `2f` in between is written into the kept ones too (Body_SetBits), so it holds after he is let go. | `slot0 attach /4 "HandBox_R"` x344, f1230.875/2.31 w88 |
| 27 detach | 2d3310 | 5920 / 1647 | Takes it off again. b0 actor, b4 it keeps its place, b6 the node stays tied, b7 the model does (both: nothing happens). | `self detach /10` x1018, f1230.875/2.3 w14 |
| 28 route | 2d3100 | 6449 / 4622 | Begins a route. b0 actor, b1 distances without the height, b2 no turning on the way, b3 the speeds of the points count and not the way of the motion, b4 he also tilts up and down. Three words a point: x and y; z, or with bit 10 the number of a place in x; then low half **speed of the walking motion x 1000**, bits 10-17 how near counts as reached, 18-1d usual motion (walk, run), 1e-1f a mark by which the script of a day plan begins at this point. | `leader route (place 51, speed 1)` x15, f654/2.100 w208 |
| 29 route_stop | 2d3060 | 11461 / 4820 | b0 actor, b1-2: 0 the movement goes on, 1 it is held, 2 it ends. | `self route_stop /2` x4327, f1214.3243/0.51 w51 |
| 2a move | 2d24b0 | 8412 / 5548 | Moves an actor in one of eight ways, by b4-7. See below. b0 actor. | `self move 2` x4027, f1214.3243/0.51 w28 |
| 2b motion_place | 2d2410 | 12509 / 8157 | Motion places 0-7 of an actor. b0 actor, word the place. b6-7: 1 makes the motion objects without their curves, 2 also reads every motion and joins its curves to the bones, 0 frees them. A motion of this place that is playing is stopped, unless the place is in that state already. | `self motion_place /40 0` x9036, f508/2.99 w56 |
| 2c alpha_mark | 2d22e0 | never | Drawing with the alpha mark of the graphics chip on or off (b7 off, b6 with all that hangs on it). | - |
| 2d look_at | 2d15e0 | 39638 / 8651 | Where a body or a head looks. See below. | `self look_at 65992 0 0 0 0 0 0` x1037, f252/2.99 w2264 |
| 2e nothing | 2d15d0 | never | Does nothing. | - |
| 2f body_bits | 2d1500 | 18254 / 9457 | Bits of the body (list in [walking.md](walking.md)): mask, value. 1 bumps into others, 2 held by the ground, 4 held by walls, 8 starts events. b0 actor, without b1 his height counts from the ground of the room (bit 3 of +a of the actor), with b1 not. | `self body_bits 4 0` (walls no longer hold him) x5232, f1214.3243/0.51 w15 |

`2a` by b4-7:

| b4-7 | uses | |
|---|---|---|
| 0 | 6414 | walk the route. w bits 0-1: 0 begin at so many percent (high half; from 1 on he is put there at once, with 0 he walks there from where he is), 1 percent from a variable, 2 where the day plan says (only in scripts of kind 4) |
| 2 | 0 | swing: bits (0-2 along x y z, 3 half waves, 4 and 5 speed and size change only once a wave, 6 ends when the size changes its sign, 7 begins at the full swing, 8-9 what the length counts: 0 time in 1/60 s, 1 waves, else for ever, 1e stands still), length, speed, its change, strength, its change, two values for chance |
| 3 | 85 | throw: speed, angle, gravity, bounce |
| 4 | 1707 | follow. Low byte how (0 end, 1 fixed distance, 2 at most that distance, 3 on a spring, 4 a part of the way each time, ff only change the values). Bits 10-11 whom: 0 own actor, 1 actor, 2 part of the room, 3 camera; 12-13 part. Bits 14-1b: values that follow (14 offset, 15 greatest angle to the side, 16 up and down, 17 the pull, 1a its change, 18 the braking, 1b its change, 19 where he hangs, 3 floats; they stand in this order: 14, 15, 16, 17, 1a, 18, 1b, 19). 1c-1d turning: 1 off, 2 face it. 1e-1f: 1 off, 2 the way of his own motion counts too |
| 5 | 92 | push: bits, speed; then change (bit 0), lowest (1), highest (2), distance (3) |
| 6 | 61 | throw that ends at a place: bits (0: the speed is meant along the ground, else upwards), speed, gravity, a word nobody reads, x y z |
| 7 | 52 | a throw added to the movement: bits (value 2 he bounces when he lands, value 4 begins at once), then the speed as x y z, **always** seen from the actor, y below 0 is up |
| 8 | 1 | towards the camera or away: time, speed, nearest, farthest |

`2d`: b0 actor, b1 whom to look at (word), b2-3 its part. The words stand in this order: actor, the word below, extra angles (bits 6-8, one float each), speed and its time (bit c), then the target. For the targets 1, 2, 9 and a that is the name of the part, the offset (bit a, 3 floats), the actor word (b1); for 3 and b the number, then the offset; for 0 three floats and no offset; for 8 the angles, once more one float for each of bits 6-8. The word:

| bits | |
|---|---|
| 0-3 | at what: 0 a place (3 floats), 1 somebody, 2 a part of the room, 3 a number of a place, 6 as the stick says, 7 along its own way, 8 angles, 9 the way somebody looks, a as a part of the room lies, b as a place lies, f the turn it has and the extra angles on top (without angles nothing but the end of a running turn); the head: straight ahead, whatever bits 4-5 say. The head knows only 0, 1, 2, 8 and f |
| 4-5 | how it turns, for the body: 0 at once, 1 turning, 2 along a line in so many pictures, 3 along a curve. The head: even = at once, odd = glides there in 15 (decimal) / 60 s |
| 6-8 | extra angles x, y, z follow. They also say about which axes it turns at all: without 6 not up and down, without 7 not sideways |
| 9 | the head (7373 uses), else the body (32265) |
| a, b | an offset follows; turned with the thing |
| d | the extra angles are put before the turn that was found, not behind it (body only) |
| c | speed (radians in 1/60 s, at most pi, below 0 = the figure's own) and the time in which the speed changes follow (floats). Without c it turns by a fifth of the rest every 1/60 s |
| 10-1f | time in 1/60 s for which it keeps looking or facing there (for the ways 2 and 3 also the length of the turn). 0 ends the turning or looking, for the body too; the target is not read then (at once is bits 4-5 = 0). ffff: **without end** |

A slip in the original: for the head the bit "turned with the thing" is looked for in bit b of the third byte, which has only eight. It is always off. A port that wants the same picture must keep this.

## 3x Actors: place, look, face, ties

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 30 place | 2d1270 | 23384 / 7078 | Puts an actor somewhere or lets it glide there. b0 actor, b1-2 part of the target, b3-4 offset, b5-7 point (one that is not found counts as 0, 0, 0). His turn is not changed. w low half 0 = at once. Else it is the **speed** in units a picture; only with bit 12 it is the time in pictures. Bit 10 height of the ground, bit 11 way of the curve. | `4013#9 place /32 0 9900 "FootBox_R1" 0 0 1` x956, f236/2.202 w31 |
| 31 figure_values | 2d0e30 | 1976 / 1229 | Values of the figure (+70), not only collision. b0 actor. w: 1 number and shares of the neck bones, 2, 4, 8 how far the head turns up, down, sideways, 10 a value nobody reads (+8c), 20 speed of turning (radians in 1/60 s), 40 no walking while the turn left is at least this (radians), 80 shortest pause between two blinks, 100 one word that is skipped, 200 three words for **talking to him**: how near one must be (high half of the first), smallest and largest difference in height, x and z of the spot where one must stand in his own axes, bits a-b footstep sounds: 1 on, 2 off, 1000 two words: half sides x and z of the body and its radius, in hundredths (radius 0 = its own shape again; 4 uses). | `leader figure_values 1024` x392, f847/2.104 w239 |
| 32 colour | 2d0760 | 10644 / 2290 | Colour, opacity, size over a time. See below. | `*v9 colour /2 a0000800h 0 "Root" 1 1 1` x1038, f1214.1095/51 w172 |
| 33 eyes | 2d0590 | 6227 / 676 | Eyes. b0 actor. b1: which picture (bits 0-1). b2: way of looking in the second byte: 0 still, 1 wander, 2 dart, 3 at x, y in percent (bytes 2 and 3, with sign), then a word speed, 4 with the head, 5 back. | `leader eyes /4 1280` x728, f847/2.104 w242 |
| 34 face | 2d0430 | 10835 / 3372 | Face. b0 actor. w0: byte 0 expression, 1 lids (0 open, 1-3 closed in three ways, 4 no blinking by chance, 5 blinking again, 6 blink now, 7 as usual), 2 order for the face, 0-22 decimal (0 lets the shapes go, 1-3 hold one shape, 4-10 and 15-21 which shapes the mouth uses: 1; 2; 3; 1 and 2; 1 and 3; 2 and 3; all three, 11 usual, 12 mouth free, 13 mouth held, 14 it opens now, 22 everything back). w1: bytes 0 and 1 time of the mouth between two shapes, shortest and random part (1/60 s), 2 twice the speed of the lids in a blink (0 = usual speed 20 decimal, larger = faster; only read when the lids byte is not ff). ff leaves a value as it is. | `self face 160702h 65535` x878, f1214.1095/3 w5 |
| 35 leave_when | 2cfce0 | 3640 / 1835 | The actor goes away by itself. b0 actor. w: 1 after a time (word follows), 2 a motion is over, 4 a fade of the colour, 8 a fade of the opacity, 10 particles are gone; for each of the last four an actor word follows (0 = itself). b4 when all are met, else any. w = 0 takes the conditions back. | `*v9 leave_when /10 18 0 0` x1149, f1214.1095/17 w80 |
| 36 actor_value | 2cf910 | 1034 / 634 | A value of an actor or part into a variable. b0 actor, b1-2 part, b2-4 how the variable is set (as in 14; it shares b2 with the part, so with the own part, b1-2 = 2, only the odd ways are possible: +, *, rest, or; without it only the even ones: set, -, /, and). w low half variable, byte 2: 0 is it hidden (also when its opacity is below a half), 1-3 place in the world, 4-6 own place, 7-9 turn in the world, a-c own turn, e a number that the running motion holds for scripts at this moment, for this part (0 = none; not the number of the motion). Place and turn are also written to the script's own place. Places are cut to whole units, turns are whole degrees. When the actor or part is missing (-1) the variable keeps its old value. | `self actor_value /2 e0001h "HandBox_R"` x366, f1214.3243/2.32 w189 |
| 37 actor_effect | 2ceee0 | 29 / 12 | Effects that belong to the model. b0 actor. w low half number, byte 2: 1 trail between two parts (b1-2 and b3-4; then 0 values, 1 begin, 2 remove, 3 again), 2 a flat patch, ff his footsteps object: 1 on, 2 off. | `self actor_effect 201ffffh` x2, f3866/16_70010fe5.2.1 w66  b5: two more values follow the colour of the trail (set in all 24 uses that begin one). |
| 38 actor_emitter | 2ced50 | never | A named source of particles in the model gives off n particles. | - |
| 39 actor_list | 2cebb0 | 2500 / 573 | Who is on stage: everybody not in this list is hidden and his scripts wait while a scene runs (field system 13h). b0-4 how many words follow; b7 take them off (0 words = drop the list). b5-6: 1 the others go at once, 2 they fade. Words: actors. | `actor_list /1 9900` x274, s404/4.0 w1380 |
| 3a actor_tie | 2ce610 | 4 / 4 | Ties a part of an actor to another one. b0 actor, b1-2 part, b3 target (word), b4-5 its part. The word before the actor: byte 0 which of the four ties, byte 1 way (1 = end), then bits for what follows: 13 an offset (3 floats), 14 turned with the target, 15 a turn (3 floats), 1a is meant to put place and turn back at the end, but the order to end notes them anew first, so the part stays where it is. | `2083 actor_tie 0 way 0 /12 "kura" "ExtLink01" 0 15 30` x4, f2474/27_700403f9.2.1 w52 |
| 3b hair_damping | 2ce580 | 15832 / 4326 | A float to +50 of all nodes of kind 17, which are hair and cloth. While this time runs down, their movement is damped (by .95, 302790). It does not scale the actor. b0 actor. | `self hair_damping 8` x6817, f236/2.99 w64 |

`32`: b0 actor, b1-2 part, b3 all but that part, b4 the time comes from a variable. Two words, then the values. Order of the values: part, colour, opacity, size, layer, opacity of the whole. `4d` has the same layout for things of the room, without bits 1d and 1f. Each "mark" (2, 7, c, f, 12) means: along a smooth curve, else evenly. **The size counts in fights too:** it is set on the nodes themselves (+40), and `Ball_HitsBall` (001b7520) multiplies the radius of every collision ball by the largest of the three scales of its node's world matrix. So a figure made larger strikes and is struck over a larger space.

| bits of the first word | |
|---|---|
| 1 / 0 | a colour follows / also the one to begin with |
| 2, 3-4 | a mark; which of the colours of the model |
| 6 / 5 | an opacity in the colour follows / also the first one |
| 7, 8-9 | a mark; which colour |
| b / a | a size follows / also the first one; c a mark |
| e / d, f | the same for a share of a blend of palettes (then its number); a mark |
| 11 / 10, 12 | opacity of the whole object; a mark |
| 1c | again and again |
| 1d | also all that hangs on it |
| 1e | also all below the part |
| 1f | also its copies |

Second word: pictures. 0 at once. The values follow in the order of the bits, the first one always before its goal. Below 0 ends fades of the whole actor or room, whatever part is named, chosen by the "also the first one" bits 0, 5, a, d, 10, and 0 and 5 are swapped: bit 0 ends the opacity, bit 5 the colour.

3c to 3f have no function.

## 4x Rooms

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 40 room_order | 2d5af0 | 1243 / 638 | **Orders** the file of a room into a place (b0-1). It does not go there: 44 does. b7 the number comes from a variable. | `order room 160, place 1` x32, s500/8.0 w196 |
| 41 people_enter | 2d5ab0 | 469 / 469 | The people of this room come in. | `people_enter` x469, f220/2.0 w81 |
| 42 room_start | 2d5a10 | 236 / 234 | Starts the room (274430). b0 the leader goes to the way in, b1 script 0 of kind 3 starts, b3 not if it has been started already, b2 nothing. Notes a wait for that script. | `room_start /3` x188, s401/1.0 w174 |
| 43 room_drop | 2d59e0 | 11 / 10 | Drops the room in place b0-1. | `room_drop` x5, s508/4.0 w2075 |
| 44 room_switch | 2d5920 | 1320 / 1104 | Changes to the ordered room. b0 the old one is dropped, else it stays in place 1. b1 actors from number 1000 on and copies go too, unless they hang on something. b2 fades to black first (60 decimal, 1/60 s). In any case all sounds of scripts and actors stop. b4-7 as b0-3 of 42. Flags 63 and 232 are set until it is over. Notes a wait of kind 9. -1 = nothing is loaded. | `room_switch /33` x1295, f268/2.1 w390 |
| 45 room_motion | 2d5770 | 4133 / 2031 | A motion of a part of the room (doors, wheels). b0 from (float), b1 to (else up to the next key or the end), b2 speed, or with bit f of w an actor who drives it, b3-4 part (every part whose name begins with these letters moves), b5 actor word. w: bit 1 also what is below, bit 2 with bit 1: those below use the times found for this part, bit 3 begins again when it already moves, bit 4 the numbers are not times but **values** in the part's curve of marks (the times of the keys with these values are taken); high half how often again, ffff for ever. Without a part: only the moment of the motion of the whole room is set (b0, else 0); b1 and b2 do nothing. | `room_motion /b 16 "EVA_OR_min01" 1 2` x145, f252/2.203 w84 |
| 46 room_part_stop | 2d5700 | 15 / 9 | Ends it. b0-1 part, b4 only after the present round, b5 also what is below. | `room_part_stop /21 "EVA_DOOR13"` x6, s503/1.0 w1492 |
| 47 room_hide | 2d5600 | 2195 / 864 | b0 **hides**, 0 shows. b1 with all below (only with a part). b6-7 part. b4-5 shadows thrown by the lights: 1 off, 2 on (the lights themselves stay). Without a part: the whole room. | `room_hide` x615, f220/2.0 w99 |
| 48 floor | 2d54c0 | 334 / 56 | A piece of the floor (what is walked on). b0-1 layer, b7 off, word the piece. | `floor /80 3` x23, f879/2.100 w23 |
| 49 floor_move | 2d5430 | never | Moves a piece of the floor. b0-1 layer, w0 low byte the piece, then x y z. | - |
| 4a room_shake | 2d5370 | 5 / 3 | The whole room swings: length, bits (as in 2a 2), speed, its change, strength, its change, two values for chance. 0 ends it. | `room_shake 1 266 0.261799 0 10 0 0 0` x2, s757/1.0 w1792 |
| 4b room_speed | 2d52f0 | 42 / 7 | Speed of the motion of a part of the room, or without a part of the whole room (+724): a float. b0-1 part, b4-7 bits as in 46. All 42 uses are `/22`: the script's own part. | `room_speed /22 0.2` x7, f516/2.200 w32 |
| 4c room_values | 2d5250 | 1416 / 472 | w: 2 two words, 64 bits for doors; 4 a number (x 120) to +9c, by which another set of light and colours is chosen: a day is 119 long (decimal) in these curves, so the hour stays the same; 0 nearly everywhere; 1 only in scene 400 script 1 and room 21a script 256; 8 the room to be used for fights; 1 does nothing (469 uses). | `room_values 4 0` x473, f220/2.0 w34 |
| 4d object_fade | 2d4d10 | 100 / 46 | Colour, opacity and size of a thing of the room, see `32`. b1-2 part, b3 all but that part, b4 the time comes from a variable. | `object_fade 14 30 0 0 0` x28, f1438.861/5 w175 |
| 4e room_ask | 2d4940 | 4 / 1 | As 36, for a part of the room. b0-2 how the variable is set, b3-4 part. d in byte 2 = time, e = the number its motion holds for scripts at this moment. Angles are whole degrees plus 180, so 0 to 360. | `room_ask /8 e0001h "SignalDummy"` x4, f1196/2.256 w48 |
| 4f fade_walls_for | 2d4770 | 57 / 57 | Walls between camera and somebody go clear. b5-7: 0 for an actor (b0: actor word), 1 for a point that hangs on the camera of the room (50 uses), 5 no wall fades any more, 6 they may again (7 uses), 7 end. Words: bits, time (seconds), radius, and with b1 three floats: the offset from the actor or from the camera (else 0). No use on the disc is for an actor; a slip in the original takes person 2 (Ganz) then, whoever is named. | `fade_walls_for /22 0 0.2 400 0 -50 0` x34, f300/2.0 w152 |

## 5x Camera

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 50 camera_use | 2d7760 | 5039 / 697 | Which camera and target. Low half camera, high half target, ffff leaves it. b0-1 and b2-3 kind of each (0 AnimCam, 1 RailCam, 2 BttlCam, 3 MirrCam). | `camera_use 65537` x4487, f1197/2.256 w34 |
| 51 camera_mode | 2d74b0 | 5307 / 746 | How the camera moves. b0-3: 0 nobody leads it, 1 the camera of fights, 3 the rails of the room (walking), 5 fastened to what it follows, 6 nothing, 2 and 4 give -1, e the camera hangs on the target, f no more. With 1: b4 the height counts from the root of the room and not from the target, b5 comes closer at walls, b6 the stick turns it, b7 angle, distance and height are not taken from where the camera stands now but stay as they were. With 3: b4 the target too; a float with the time of the change (0 = at once). | `camera_mode` x4647, f815/2.101 w96 |
| 52 camera_place | 2d6f10 | 6996 / 628 | Puts the camera. b0-1: 1 the eye at x y z; 2 around the target (w: 1 angle in radians, 2 seen from where the target looks, 4 distance, 8 height, 10 whole distance; high half the time for 4, 8 and 10. For the angle it is no time: 0 at once, ffff pushed with that speed, else half a degree a step). b2 target at x y z. b3 a float: how much lower it gets when a wall brings it closer (0-1), b4 three floats: greatest turning speed, greatest the other way, loss of speed in each 1/60 s. | `camera_place /4 0 0 0` x32, f335/2.350 w42 |
| 53 camera_motion | 2d6e90 | 13 / 13 | Plays a motion of the camera. b0 from, b1 to, b2 speed (floats), b5 over and over again, b6 for the target, b7 for the camera. | `camera_motion /c0` x13, f490/2.100 w62 |
| 54 camera_move | 2d6860 | 846 / 240 | Moves the eye, with b0 the target. b1 straight and even, else along a smoothed curve. b2-3 offset (3 floats, before the goal): 1 along the axes of the world, 2 turned with the goal. b5-7 where to: 0 where a camera of the room stands (low half number, high half kind, as in 50), 1 the target of such a camera, 2 three floats, 3 an actor, 4 a part of the room, 5 a place. First word: the time (float, 1/60 s, 0 = at once); then the offset, then the goal. An actor as goal begins with a word of bits (bit 0 an actor word follows, bits 1-2 part), then the actor word, then the name; a part of the room begins with a word whose bits 0-1 are the part. The goal is cut to whole units. The goal is looked up once; it is not followed. | `camera_move /40 60 -141 -149 -112` x6, s416/16.0 w3194 |
| 55 camera_look | 2d63e0 | 721 / 462 | What the camera follows. w bit 0 clear: **how long** it follows (float, 1/60 s, below 0 without end, 0 nobody) and, if not 0, who; 1 offset (2 turned with it), 3 turn, 4 how much the followed one counts against the target's own place, in hundredths (low half), and the time in which that changes (high half, 1/60 s), 5 two floats: smallest and largest y of the target. b0 actor, b1-2 part. | `camera_look /1 0 -1 9900` x488, f815/2.101 w121  b5: the turn of w bit 3 is put before the own turn of the one followed, else behind it (no script sets it). |
| 56 camera_path | 2d63a0 | 836 / 238 | A curve for one value. b4-7 which value (see 59), b1 straight from key to key, else smoothed; only when smoothed: b2 no gentle start, b3 no gentle end. Keys follow: x y z time for places, value and time for numbers; two words a key, the time (1/60 s) in the last half word. If the first key has a time above 0, it begins at the value of now. | `camera_path /50 0.78233 0` x15, f3478/9_70140035.2.15 w371 |
| 57 camera_shake | 2d5fb0 | 69 / 32 | Shakes. b0 camera, b1 target. Words as in 4a, but bits first, then length. Several can run together; each call adds one. | `camera_shake /3 338 2 0.628319 -0.0523599 10 -0.3 0 0` x19, f1438.425/313 w378 |
| 58 camera_shake_end | 2d5ef0 | 15 / 13 | Ends it. b0 camera, b1 target. | `camera_shake_end /3` x14, s403/3.0 w639 |
| 59 camera_track | 2d5bc0 | 27437 / 707 | Changes one value. b4-7: 0 place, 1 target, 2 zoom +258 (0.8 as a rule), 3 zoom +254, 4 roll, 5 angle of view +260, 6 opening of the lens, 7 distance of focus, e colour of the sky, f colour of the light all round. b3 the first value is given (then also no gentle end); for numbers one below 0 counts as not given. b1 evenly, else with a gentle start and end, b2 no gentle start. Colours are one word each, red lowest, ff = full. Then value and time (1/60 s; 0 at once, below 0 ends it). | `camera_track /40 0 0` x5749, f847/2.104 w259 |
| 5a camera_focus | 2d5b50 | 5736 / 596 | No words. Three switches: b0 blur by distance on, b1 the stronger kind of it, b2 the focus follows the distance of the target (+3de). b3 is set in some uses and is not read. | `camera_focus /3` x3355, s409/1.0 w3039 |

5b to 5f have no function.

## 6x Pictures, sprites, fades

There are three layers of 50 sprites (32h each). Colours are 80 = as painted.

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 60 picture_load | 2d8910 | 58 / 13 | Orders a flat picture. Low half number (0 frees), byte 2 kind (file 189 + kind, decimal). b0-4 the place. | `picture_load /5 65537` x2, s501/5.0 w452 |
| 61 picture_order | 2d88c0 | 4 / 2 | Orders a file of flat animations into place b0-4. | `picture_order /5 7` x2, s501/5.0 w454 |
| 62 sprite | 2d8450 | 4492 / 656 | Sets a sprite. b0-1 layer. w top byte: sprite 0-31h. Bits 0-b say which words follow, in this order: 0 the flags of the sprite (80000000 not seen, 40000000 blended, 10000000 with a picture), 1 order of drawing, 2 place x y, 3 colours of the picture (low byte number of the palette, bits 8-b format: 0 as in the file, 1 = 8 bit, 2 and 3 = 4 bit; the picture itself comes from the texture place of the layer, `69`), 4 place in the picture, 5 middle, 6 size, 7 colour, 8 scale (2 floats), 9 turn (float), a blending and b smoothing when enlarged, byte 2 (both in one word: low byte 0 mix, 1 add, 2 take away). | `sprite /2 310000c7h 2 2 ff10fec0h 1e00280h 6e180000h 0` x619, s400/1.0 w49 |
| 63 sprite_clear | 2d8310 | 997 / 659 | Clears sprites. b0-2 layer. Low half first, high half how many (0 = to the end). They are only hidden. b6 also stop their animations, b7 all. | `sprite_clear /2 3002fh` x867, s400/1.0 w501 |
| 64 flat_animation | 2d80b0 | 8 / 2 | Starts a flat animation. b0-1 layer, b2-6 place of the file. Low half number, high half first sprite. b7 one more word, its low half a shift, the same for x and y. | `flat_animation /14 1` x2, s501/5.0 w467 |
| 65 flat_animation_stop | 2d8050 | 4 / 2 | Stops it; the sprites stay. b2-6 place of the file, low half number (0, or a number that is not in the file, or a file that is not loaded yet: the animations of **all** files stop; a number that is in the file but not running stops nothing). | `flat_animation_stop 2` x2, s501/5.0 w481 |
| 66 layer_order | 2d8010 | 16 / 9 | Order of drawing of layer b0-1. Key = 37f360 minus the number. | `layer_order 100` x10, f1407.1083/4 w632 |
| 67 fade | 2d7d90 | 4278 / 2073 | b4-7: 0 fade: low half pictures, bit 10 1 out 0 in, bit 11 the colour stays at the end (without it a screen faded out is bright again at once), bit 12 a colour follows, 18-1b row of delays, 1c-1f colour (0 black, 1 near white e8e8e8 (hex), f the last one). 1 cross over from the old picture (84 uses): low half time, with bit 10 one more word: how long to wait first, ffff for ever. 2 zoom into it (5): bits 10 and 11 clear begin, else let it end. | `fade 13003ch` x969, f268/2.1 w384 |
| 68 screen_look | 2d79f0 | 90 / 49 | The effect that mixes the last picture into the new one. b0: a float, how much of the NEW picture counts (1 = only the new one, 0.1 = nearly all old; 0 = off) and a word nobody reads. b1: the after-image. A word of bits, then the values it names. Switches, 1 off 2 on: 0-1 all of it, 2-3 new pixels come in, 4-5 the old ones are treated again; 6-7 = 1 no movement. Values in this order: 8 opacity (float), 9 share that is kept (float), a colour for the new picture (+b4), b colour for the old one (+b0), c movement of the four edges (4 floats); top four bits: how many times it is laid over (up to 15 decimal can be given, but there is room for 8 only), each with colour, x, y. Used by the big spells. | `screen_look /2 10001faah 1 0.2 80508282h 5dc88180h -1.5 0 1.5 1.5 808080h 0 0` x35, f1438.861/5 w421 |
| 69 layer_mode | 2d79d0 | 56 / 13 | No words. b0-2 layer, b3-7 value of the byte +c: the texture place its sprites take their picture from. | `layer_mode /28` x20, s501/5.0 w458 |
| 6a sprite_move | 2d7820 | 155 / 25 | Changes a sprite over a time. b0-1 layer, b4-7: 0 place in the picture, 1 colour, 2 place, 3 scale, 4 turn. w0 low half sprite, high half bits: 0-1 which part (x or y; red, green, blue, opacity), c along a smooth curve, d backwards, e-f at the end 0 stop, 1 again, 2 back and forth; then time, change (floats), and steps and repeats (ffff = for ever) in the halves of the last word. | `sprite_move /10 sprite 0 bits 4003 40 128 1` x10, s561/4.0 w1259 |

6b to 6f have no function.

## 7x Music, sound, film

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 70 music | 2d9490 | 1485 / 861 | Plays music in place b0-1. w0 low half number, bits 10-1e volume. w1 low half fade-out of the old piece, high half fade-in of the new one. b6 the piece is played from memory, not from the disc, b7 the piece goes with the time of day. | `music /2 61a80000h 0` x489, s400/1.0 w581 |
| 71 music_back_to | 2d9460 | 1878 / 1054 | No words. Back to the piece noted for place b0-1. | `music_back_to /2` x962, s400/1.0 w584 |
| 72 music_clear | 2d9400 | 1283 / 741 | Silence in place b0-1 in so many pictures. b7 notes the old piece for 71. | `music_clear /2 15` x1166, f847/2.104 w195 |
| 73 music_volume | 2d93c0 | 97 / 73 | Volume of place b0-1. Low half volume (0-7fff), high half pictures: 3c0000h = down to 0 in 60 pictures. | `music_volume /2 3c0000h` x20, s411/1.0 w891 |
| 74 sound_set | 2d9330 | 759 / 369 | Loads a set of sounds. b0-4: 1-7 the place, 9 one set for all, 1f only notes which scene's speech is meant (number x 1000 decimal to +74), 0 nothing. | `sound_set /1f 0` x175, s416/23.0 w2923 |
| 75 sound | 2d8ed0 | 13307 / 4470 | Plays a sound. w0: low half pitch, 10-14 set (f the person's own, 1d-1f speech), 15-17 whose it is (1 the script's, 3 the actor's), top byte a number to stop it by. w1: number. w2: low half volume (127 = full), high half fade-in in pictures. b6-7: 0 flat, a word for the side; 1 at an actor (b0 actor, b1-2 part); 2 at a part of the room. -1 = the actor or part is missing, nothing is heard. The side is 40h in the middle. Sets 1d and 1e at an actor: the line w1 x 10000 (decimal) + number of the person, heard flat. | `sound /40 3d0000h 1 127` x1102, f783/2.100 w211 |
| 76 sound_stop | 2d8ca0 | 2273 / 1441 | Stops sounds. b4-7 which: 1 the script's, 3 the actor's, 4 and 5 kinds, f all. b0 the number must fit too (slip of the original: for the sounds of one other script, top byte 1, only number 0 is stopped then). w: low half pictures, byte 2 the number. Top byte for 1 and 3: 2 = its own, 0 = of all scripts or actors, 1 = of the one in the next word. | `sound_stop /40 0` x792, f847/2.104 w264 |
| 78 echo | 2d8c80 | 930 / 469 | No words. Echo b0-3, a row of the table 146960. | `echo` x594, f220/2.0 w40 |
| 79 listener | 2d8a40 | 886 / 564 | From where sounds are heard. b0-2: 1 the own actor, 2 an actor, 3 a part of the room, 4 the camera, 5 a place. b3-4 part. b5 two floats: how far in front of that place the ear is, and up to which distance sounds have full strength. b6 only once: the place is taken now and then stays; without it the listener follows. | `listener /44` x477, s400/1.0 w974 |
| 7a sound_mute | 2d89f0 | 58 / 29 | No words. b0 clear: all sounds that play are muted; set: they are heard again. Nothing is paused. | `sound_mute` x29, f1438.861/5 w15 |
| 7c film | 2d89a0 | 12 / 12 | Plays a film as a flat picture. Low half number; x and y; order of drawing. | `film 3 0 100001h` x2, s660/4.0 w589 |
| 7d film_end | 2d8970 | 2 / 2 | Ends it. | `film_end` x2, s502/15.0 w5339 |

77, 7b, 7e and 7f have no function.

## 8x Vibration, message, text

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| 80 vibration_load | 2d9c20 | never | Orders a file of vibrations. | - |
| 81 vibration_play | 2d9a70 | never | Plays entry n of such a list. b0-2 whose: 0 the actor's, 1 the room's, 2 the script's, 3 the file of 80. | - |
| 82 vibration_stop | 2d9a40 | 5 / 4 | Stops the vibration. | `vibration_stop` x5, s429/2.0 w676 |
| 83 vibrate | 2d9a00 | 1120 / 968 | High half pictures, low byte strength of the big motor, byte 1 the small one. | `vibrate 10 pictures, big 200 small 0` x956, f236/2.202 w82 |
| 88 message_load | 2d99d0 | never | Orders a text file into place 1. | - |
| 89 message | 2d98e0 | 15375 / 1853 | Starts line n (low half) for a speaker. It does not wait: a `03` with kind 4 has to follow. b0 actor (word): only says whose text file is meant with b1-2 = 1; speaker 0 of the line is always the script's own actor. b1-2 text from: 0 as usual, 1 that actor's, 2 the packs of the scene, 3 the room's. b6 opens the black bars, b7 sends them out when the message ends; without b7 they stay. An open message is closed first. -1 = no such text. | `message /4 0` x600, s400/1.0 w1014 |
| 8a black_bars | 2d97e0 | 3756 / 2138 | No words. b0 the bars slide in, clear: out. b7 at once. The byte 2 alone: the other way round than now. | `black_bars` x1724, f236/2.102 w239 |
| 8b portrait | 2d96e0 | 111 / 107 | Live portrait of an actor. b0 actor. b6-7: 0 hide, 1 show, 2 leave. b1 which of the two places, b2 length of the fading when it leaves (float, 1/60 s, else 5), b4-5 which kind of picture (0-2, each has its own camera in the figure's file). | `self portrait` x103, f364/2.101 w242 |
| 8e text_place | 2d9660 | 9422 / 633 | Place, colour and order for 8f. Three words. | `text_place ffd8ff60h 80808080h 0` x828, s403/1.0 w682 |
| 8f text | 2d9520 | 11759 / 636 | Letters straight on the screen. b5-7: 0 the words are a text, 1 a variable as a number (low half variable, byte 2 digits), 7 removes all of it. Mostly menus of the developers. | `text /e0` x2304, f1470.1116/4 w113 |

84 to 87, 8c, 8d and 90 to 9f have no function.

## ax Orders in motions and fights

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| a0 actor_order | 2d9c60 | 5975 / 1810 | An order to the own actor, by b. See below. | `actor_order /8` x1392, f236/2.1 w125 |
| a1 nothing | 2d9c50 | never | Does nothing. | - |

| b of `a0` | uses | |
|---|---|---|
| 1 | 221 | the throw that was set begins, with its times |
| 3 | 539 | the next blow of a chain begins if it was asked for; if not, the chain is over |
| 4 | 8 | is held in the air; only then can 5 let him down |
| 5 | 14 | is let down; the number is the length of that motion, the speed follows from it |
| 7 | 2 | with b7 the foot of the kick is there, without it no longer (bit 2 of +c of the actor); the kick meets something only while it is on |
| 8 | 2088 | with b7 (`/88`) nobody can talk to them, **without b7 (`/8`) one can again**. For people (1 to 304 decimal) either of the marks of 8 and 9 stops both talking and kicking (`Person_React`) |
| 9 | 255 | with b7 (`/89`) nobody can kick them, **without b7 (`/9`) one can again** |
| b | 2251 | a blow begins (n) or ends (ff). Bit 18: an actor word follows, 19: another one, 1a: no blow begins, the second actor is hit at once by blow n of attack 12 (decimal) of the first, without numbers on the screen; the damage is the result |
| c | 525 | blows go through, or not |
| d | 72 | the time for preparing the big spell begins to count |

For 7, 8, 9 and c bit 7 of the third byte says on or off, so the tool shows /88 and /8.
a2 to bf have no function.

## cx People and their day

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| c0 plan | 2daff0 | 3090 / 905 | Another day plan. b0 actor. Low half plan, byte 2 weight: refused when the plan he has weighs more (during the night and waking up also when it weighs the same). 0 = no plan. | `3 plan 50000h` x209, f1200/2.302 w386 |
| c1 room_of | 2dad90 | 3785 / 763 | The room a person is in. b0 actor, b1 a room follows (else it is 0), b2 the number is a variable, b7 for the leader: changes the room of the game, with fading, and notes a wait of kind 9; for others with b7 (or room 9999): comes along into every room Jack enters. Without b7 only the record changes, for the leader too. | `self is in room 24e` x88, f185.4/0 w127 |
| c2 nothing | 2dad80 | never | Does nothing. | - |
| c3 reaction | 2dac50 | 11320 / 8054 | How somebody takes a kick. b0 actor (never set on the disc, so all uses are for the own actor and have no words), b6-7 way (3 = not at all), b2-3 (his part of the day is broken off when its time is over) and b4-5 (a second mark at +331, bit 4) two marks: 0 leave, 1 off, 2 on. | `reaction /24` x4374, f1214.3243/0.51 w7 |
| c4 motion_packs | 2daac0 | 1132 / 408 | Clothes and sets of motions. b0 actor. Low and high half of w0 and low half of w1: sets for the motion places 0, 1 and 3, ffff leaves one; w1 byte 2 the clothes (0 leaves them). b7 his model is not loaded. Taken over when he next comes in; not for copies. | `self motion_packs affffh 65535` x196, f185.3/0 w226 |
| c5 wake_up | 2da8a0 | 992 / 645 | The night passes and Jack wakes. Byte 0 minute, byte 1 hour (ff as it is), high half the day on which he wakes, counted from 0 (0 = the next day, ffff = today). b0-1: 0 without the scene of going to bed (800) and waking, 1 with it and with a fade of 15/60 s before and after, 2 with it and without a fade (to bits 2-3 of 37f9c4 as 1, 3, 2). Notes a wait of kind 9. | `wake_up -1` x392, s401/1.0 w195 |
| c6 follow | 2da6f0 | never | One person follows another (+348). b0 who, b1 whom, b2 nobody. The game sets the field itself. | - |
| c7 companion | 2da5b0 | 204 / 73 | A figure that goes with a person, two at most. b0 person. b1 the figure is given: a word figure, a word clothes and motions. b6-7 which of the two. Without b1 it is taken away. | `companion` x90, f185.5/0 w176 |

c8 to cf have no function.

## dx Fighters

`d1` to `d4` stand only in the scripts of big spells and a few scenes; they are missed when only rooms are searched.

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| d0 fighter | 2dc9c0 | 706 / 342 | Makes or changes a fighter. b0 actor, b1 to whom it belongs (word; it gets his side; only counts when a new fighter is made), b2 the number of the blow the owner is striking at this moment is added (for one who is a fighter already: its own), b3 a target (word), b4 a last word: side, leader and marks as w2 of 17. Bytes 0-5 of the two words: the six parts of the fighter, ff leaves one; byte 6 number of the blow (ff = none: then it touches, but nothing happens), byte 7 number of the battle script (ff = none). The attack is not given here: a missile takes the one the owner is playing when it is made. | `*v9 fighter 2ffffffh ff0002ffh` x431, f1214.1095/51 w183 |
| d1 part_scale | 2dc720 | 31 / 25 | Gives a part the size of another actor, so that a held thing fits: the size of a node of his with a fixed name (372d00), else a value of his body (+10 of its shape) / 30 decimal. b0 actor, b1-2 part, b3 whose size (word). If the part is given by name, b3 reads the first word of the name; the disc never has both. | `self part_scale /8 9953` x15, f3478/0_70010fda.2.1 w21 |
| d2 fighter_list | 2db810 | 188 / 76 | A list of fighters or places. b2-7: 0 make it (1 the own side with himself, 2 all enemies, 3 the target of his blows, 4 the one his brain remembers, 5 as the thing he is using says; only living people and creatures, numbers below 2000 decimal; outside a fight the list has one entry, person 1 = Jack), 1, 3 and 5 the n-th of it, 2 one free place (1 by chance among 96-a9, 2 among f0-f9, 3 both, 4 among a0-a9 the one nearest to the target), 4 what hangs on it. b0 actor, b1 "which" is a variable. High half: the variable for the result (for 0, 2 and 4 how many). | `fighter_list 3f10003h` x28, f1438.861/5 w42 |
| d3 actor_copy | 2db730 | 56 / 28 | No words but the actor (b0). Makes a copy; its number is the result (-1 when copying fails; when the actor is not there the variable keeps its old value). | `self actor_copy` x28, f1438.861/5 w19 |
| d4 gap_to_place | 2db580 | 28 / 28 | **Waits for nothing.** Two actors and a distance: how far apart their middles must be so that their bodies are that distance apart (203bed90) goes into z of the script's own place. Outside a fight the distance itself does. b0 the first actor is named, b1 the second. The `*v1 motion` that follows uses it. | `gap_to_place /3 9953 9954 600` x4, f1438.861/5 w255 |
| d5 effect | 2db3b0 | 1479 / 665 | Effect. w0 the number of the effect; then b0 by whom, b1 on whom; last word strength. b7 ends it: then the first actor is the one who has the effect, the second is not used and no strength follows. | `start effect 9013 by self on self 0` x178, f1214.3243/4 w531 |
| d6 brain_order | 2db130 | 91 / 11 | Tells the brain of an actor something. b0 actor, b7 only the part in use, without it also those that rest; then the message (top byte which of the six parts, 0 = all, byte 2 which kind of part, low half number) and a value; message 4 has two actor words. | `brain_order /1 1 3000002h 1` x13, f187.6/1.0 w41 |

d7 to df have no function.

## ex and fx Notes, flag groups, labels

| command | address | uses / scripts | what it does | example |
|---|---|---|---|---|
| e0 actor_note | 2dd1b0 | 1518 / 224 | Notes a number for an actor (system 2). b0 actor. Low half the number: that of the flag which says that this creature stands there. Script value 22 (hex) reads and writes this flag; a won fight clears it (`Field_Begin` 384ed0). | `self actor_note 6877` x2, f654/2.99 w341 |
| e1 flag_group_ask | 2dd0b0 | 337 / 2 | About flag group (high half) into a variable (low half). b0-1: 0 how many flags it has, 1 how many are on, 2 how many are on at the start. | `flag_group_ask /1 10c03e8h` x2, f184/1000 w467 |
| e2 flag_group_set | 2dd010 | 168 / 1 | So many flags of the group (high half) are set as the variable (low half) says. | `flag_group_set 10c03e8h` x2, f184/1000 w475 |
| f0 label | 2dd280 | 34736 / 7589 | A label. Bits 8-1b number, 1c-1e kind; nothing follows. Passing one of kind 2 sets the percent of the day plan of the own person; one of kind 7 sets a mark of the script; the others do nothing. Uses by kind: 3 14070, 2 8212, 1 6895, 7 2821, 0 2738. | `label 2.0` x3430, f1214.3243/2.32 w10 |
| ff nothing | 2dd270 | never | Does nothing. | - |

e3 to ef and f1 to fe have no function. All numbers without one lead to 2c55d0, which returns -1.

## Never on the disc

These have a function but no script uses them: 0e, 1f, 2c, 2e, 38, 49, 80, 81, 88, a1, c2, c6, ff.
2e, a1, c2 and ff do nothing at all. The others have real code and could be used by mods; none of them has been tried in the game.
Parts of used commands that never occur: `0a` with 3 and 4, `06` with b0, `2a` with 2, `03` with kind 9.  Also `36` and `4e` with any way but "set", `27` with b6 or b7, `51` with 5, 6 and f, `89` with b1-2 = 0, `c1` with b2, `d2` with 4 and 5. All forms with their uses, also those with 0: [script-forms.csv](script-forms.csv), made by tools/py/scriptforms.py.
