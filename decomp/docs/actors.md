# How a person gets on the screen

An **actor** is anything with a figure: people, enemies, weapons in a hand, dust under a foot. This page is about the actor and its parts, from the order to load it to its end.
Elsewhere: floors, bumping, falling, routes in [walking.md](walking.md); motion files in [motions.md](motions.md); their scripts in [motion-scripts.md](motion-scripts.md); who is where in the town in [field.md](field.md); fighters in [fighter-parts.md](fighter-parts.md); running effects in [effects.md](effects.md).

All numbers are hexadecimal unless they say "decimal". "v13" = 13th (decimal) virtual function, at table + 8 + 4 * 13. "step" = the float at 37f330, 1 = 1/60 second.

## The list of actors

One object, pointer at **37fe88**, made by `Actors_Init` (00283ab0).

| at | what |
|---|---|
| +0 | first part in the list of parts; the list ends at the object itself |
| +10 | highest place in use + 1 |
| +14 | 196 (decimal) actors of 80 bytes |
| +18 | order of updates, one signed byte each |
| +1c, +20 | the actors sorted by that byte, and how many; made anew each round. The sort compares with the unsorted bytes at +18, so with three or more different values the order can be wrong (2, 0, 1 gives 1, 0, 2) |
| +24 | 1 while the parts are being updated |
| +28 to +6c | the 18 (decimal) parts |

The number of an actor's place, (address - [+14]) / 80, is its index in every part.

## One actor, 80 bytes

| at | what | proof |
|---|---|---|
| +0 | person or figure, 16 bits. 0 = place is free | `Actor_Begin` 0028bca0, `Actors_FreePlace` 002810f0 |
| +4 | copy, low byte. Upper bits only for worn things: bits 8-13 the wearer's number, 14-1b the wearer's copy, 1c on the kind of thing | `Worn_MakeFigure` 00297ab0, `Actor_IsLoading` 00281130 |
| +8 byte | kind of model (clothes). Set when it is **ordered**, not when it is there | `Actor_LoadModelKind` 00282370 |
| +9 byte | drawing groups. Anything but 0 stops motions and most parts | `Actor_SetGroups` 0028a430, `Actors_UpdateParts` |
| +a | bits, below | |
| +c | bits, below | |
| +10 | way for this round, 4 floats | `Actor_ApplyWay` |
| +20 | turn **for this round**, quaternion. Not the turn he has | `Actor_SetQuat` 0028b100 |
| +30 | way walked so far, back to 0 at 100,000 (decimal) | `Actor_ApplyWay` |
| +34, +38, +3c | hangs on, first that hangs on him, next one | `Actor_HangOn` 0028a8b0 |
| +40 | name of the part he hangs on, 10 bytes | same |
| +50, +54 | copy of whom; next copy (in the original: first copy) | `Actor_BecomeCopy` 0028a500 |
| +58 | model, a small scene. 0 = none yet | `Actor_LoadModel` 00281d90 |
| +5c | node: +20 place, +30 turn, +90 world matrix, +208 what it hangs on | `Actor_Begin` |
| +60, +64, +68 | collision shapes: piece `RTA`, its file, 1 = file belongs to somebody else | `Shapes_TakeFile` 001b8120 |
| +70 | values of the figure, piece `RCAD`. 0 in a copy: read those of +50 | `Actor_SetFigureValues` 0028b600 |
| +74 | motion player, 3c0 bytes | `Actor_AddParts` 0028bb90 |

+6c, +78 and +7c: no use found.

**Bits of +a**

| bit | what |
|---|---|
| 0 | hidden |
| 1 | the way (+10) is added to the place |
| 2 | the way is meant in his own axes |
| 3 | heights are measured from the ground of the room; without it from height 0. From the values, or command `2f` |
| 4 | the model is tied to the model of the one he hangs on |
| 5 | out of sight, set by part +50 |
| 6 | the turn (+20) is added |

Between two rounds +10 is 0 and +20 is (0, 0, 0, 1): so in all 719 actors of 84 saved states (numbers decimal).

**Bits of +c.** Scripts read the whole word as value 18 of an actor.

| bit | what | proof |
|---|---|---|
| 0 | flies: rises, falls or bounces (state 2 to 6 of the throw) | `Throw_SetState` 002b24d0 |
| 1 | is still turning (1 degree or more to go) | `Turner_Update` 0029f270 |
| 2 | the foot of the kick is there; off again when it has hit something | command `a0` 7, `Kick_Hit` 00387160 |
| 3 | must not be talked to | command `a0` 8, `SceneCast_Apply` 003823a0 |
| 4 | must not be kicked. For people (1 to 304 decimal) either of 3 and 4 stops both | command `a0` 9, `Person_React` 00389d90 |
| 5 | is held in the air or let down (state a to c of the throw); may enter ground closed with 80 | `Throw_SetState`, `Floor_Move` 00272880 |
| 6 | the mover makes a movement: route, curve, swing, arc or push (+14 of the mover is not 0). Scripts wait for it to go off | `Mover_Update` 00299f00 |
| 7 | went more than 0.01 this round | `Actor_ApplyWay` 0028ae60 |
| 8 | touches somebody; in rooms: stood in somebody already before the step | `Body_StepRoom` 002a24f0, `Body_StepFight` 0029fda0 |
| a | follows somebody (+150 of the mover is not 0) | `Mover_SetFollowKind` 002991b0 |
| b | runs away from the fight (brain 103 decimal) | `FleeBrain_BeginMark` 203a10e0, `FleeBrain_EndMark` 203a1080 |

**Values of the figure** (+70), as far as known: +8 bit 3 = heights from the ground, bit 4 = has footsteps; +9 bit 4 = has a head that turns, bit 5 = throws body shadows, bit 6 = kind of turning, bit 7 = has a face; +a bit 0 = has eyes, bits 1-3 how many neck bones, bit 4 = these turn about z, not x, bits 6-9 row in the table of throw values 203f3410 (0 = cannot be thrown), bits b-d kind of footstep sound, bit e = no footstep sounds; +c turn speed (radians per 1/60 s), +10 no walking while the turn still to go, after the turn of this picture, is at least this (radians; the way of the picture becomes 0, the motion runs on), +14 place of the face data, +18 to +5f camera of the talk picture for its three kinds (18 bytes each, hex: place, then turn), +60 bits of the body, +64 share of each neck bone, +80 and +84 head up and down, +88 sideways, +92 to +9a (s16) how near and at what height one can talk to him, and where that spot lies.

## The parts

Each part is one object with a slot for every actor. All have the same table of functions.

| v | at | called with | when |
|---|---|---|---|
| 0 | +8 | | destroy |
| 8 | +28 | index, actor | a new actor (`Actor_Create`) |
| 9 | +2c | index, actor | the actor goes |
| 10 | +30 | index, copy, original | a copy was made |
| 11 | +34 | index, actor, bits | something has come: 1 model, 4 to 200 a set of motions |
| 12 | +38 | index, actor, bits | something is being let go, same bits, 2 = scripts |
| 13 | +3c | index, actor | **update**, once a round. Anything but 0 ends the round for this actor |
| 14 | +40 | | number of the part, for `Actor_FindSystem` (002831f0) |
| 15 | +44 | | place in the order, and who is skipped |
| 16 | +48 | | 1 = also in the general list 37f240 (`UpdateAll`) |

**Who is skipped** (top bits of v15): 40000000 without a model or hidden, 20000000 out of sight, 10000000 stopped (+9), 80000000 never updated; the walk through the parts ends at the first one of these, so a part of your own has to stand before them.

**In the order of the updates.** The same in all 84 saved states looked at for this.

| part | number | table | slot | what it does | skips |
|---|---|---|---|---|---|
| +28 | 3 | 155710 | +20, 8 bytes: +4 what is awaited, +6 single file | loading, `ActorLoads_Update` 002806c0 | nobody |
| +2c | 1 | 155b40 | +20, pointer | removes him when his conditions are met, `ActorEnd_Update` 00298110 | hidden, stopped |
| +48 | c | 155da0 | +20, pointer | worn things, `Worn_Update` 00297280 | same |
| +34 | 7 | 155af0 | +20, pointer | fades, `ObjectFades_Update` 002707e0 | same |
| +3c | 9 | 155a50 | +20, 1f0 bytes | mover: route, following, throw, `Mover_Update` 00299f00 | same |
| +40 | a | 155a00 | +20, 150 bytes | turner, `Turner_Update` 0029f270 | same |
| +30 | 6 | 155d30 | +20 a list, +330 footsteps | dust, prints, sounds of the feet, trails of weapons (command `37`), `Steps_Update` 00294500 | and out of sight |
| +38 | 8 | 155aa0 | +20, pointer | head, face, eyes, `Head_Update` 0029cc30 | hidden, stopped |
| +44 | b | 155e80 | **+1c0**, 110 bytes | body: from wish to place, `Body_Update` 002a2d70 | same |
| +64 | 16 | 155850 | +20, a float | motion runs as fast as he walks, `ActorStride_Update` 00284df0 | same |
| +68 | 17 | 155800 | none | adds way and turn, `Actor_ApplyWay` 0028ae60 | same |
| +6c | 18 | 1557a0 | +20, four ties | parts that follow something (command `3a`), `ActorTies_Update` 00284a40 | and out of sight |
| +50 | 10 | 155c90 | +58, list of meshes | out of sight or not (00291c90); fades him while the camera is inside him (00292160) | and out of sight |
| +5c | 14 | 1558a0 | +20, pointer | nodes turned against the matrix of what they hang on, so they do not turn along with it | hidden, out of sight |
| +4c | d | 1559b0 | +20, table of eight | nodes of the neck; not updated here | all |
| +58 | f | 1558f0 | +20, pointer | what scripts keep for him: five own numbers and a list (command `d2`) | all |
| +60 | 15 | 1564b0 | a list | running effects; updated by `UpdateAll` | all |
| +54 | 11 | 155940 | +20, 305 (decimal) records | the people; in the list only on the field | all |

Programs put parts of their own in between. Field: 1598b0 (number e) and 159950 (13) after +6c, 159a10 (2) at the end. Fight: 15e860 (12, the fighters) before all others.

All parts are done for one actor, then all for the next. A weapon has to come after its owner: `Actors_SetOrder` (00280dd0) changes the byte at +18, and a copy gets that of its original + 1.

## One round

`World_Update` (002c4be0). While the game is paused only the loading (part +28 and the files) and films go on; otherwise:

1. Scripts.
2. `Actors_AdvanceMotions` (00280c50): every motion one step on. Way and turn of the motion go to +10 and +20 of the actor.
3. Camera and room.
4. `Actors_UpdateParts` (00283500), as above. Only +68 near its end moves anybody.

So the camera follows the places of the round before. A wish for a motion from a script is used in the same round, one from the people or the fighters in the next.

## From the order to the figure

| step | function | what |
|---|---|---|
| 1 | `Actor_Create` 00282d90 | takes the actor if he exists, else the first free place. Node and motion player are made. 0 = all places taken |
| 2 | `Actor_LoadModelKind` 00282370 | orders the model. 1 = file is there, or this kind was ordered before (then it may still be on its way), 0 = on its way, -1 failed, -2 is a copy |
| 3 | `Actor_LoadMotions` 002821b0 | orders a set of motions for one of eight places |
| 4 | `ActorLoads_Update` 002806c0 | waits, below |
| 5 | `Actor_LoadModel` 00281d90 | builds the figure |
| 6 | `Actor_SetUpParts` 00281810 | what needs the values of the figure |

A story script does step 1 to 3 with command `20` and step 5 with command `22`. `Figure_Create` (00293550) does everything in one call.

**What is awaited** (slot of +28, +4)

| bits | what |
|---|---|
| 1 | model |
| 2 | single file (number in +6) |
| 4 to 200 | motions for place 0 to 7. They wait until bit 1 is gone |
| 800 | build the figure as soon as the file is there. It is built hidden (bit 0 of +a); somebody has to show it, a script with command `22` |

**A trap:** without bit 800 the file comes, bit 1 goes, and still there is no figure. Command `20` never sets it. "Not loading any more" does not mean "has a model": ask +58.

**Unpacking a model** (`PersonModel_Unpack` 002ac110), one state a round, or all at once with bit 0 of the files object:

| state | what |
|---|---|
| 0 | values and collision shapes |
| 3, 1, 2 | motions that came along; 2 waits for the unpacker |
| 4, 5 | the model itself, in the background |
| 6 | done; hands everything over |

Files are counted by users and shared by all with the same person and kind. Before the disc is asked, the bundles are searched ([disc.md](disc.md)).

**Building** (`Actor_LoadModel`), in this order: values, model, collision shapes, player gets the model, motions of the model into place 7. If these hold motion 1, it is laid over everything as second motion, without end. Then v11 with bit 1 for all parts: this is where mover, fades, body and list of meshes are made. Last `Actor_SetUpParts`: turner, footsteps, head.

**Letting go**

| function | what |
|---|---|
| `Actor_Release` 00281300 | (bits) single things: 1 model, 2 scripts, text, vibration and movement, 4 to 200 motions. Calls v12 |
| `Actor_Delete` 002826b0 | his copies first, then off the room, release of everything, v9, place free |
| `Actor_Remove` 002828a0 | with bit 0 first all that hang on him, then `Actor_Delete` |
| `Actors_DeleteSome` 00282600 | from the end of the list; for a change of program |

Those who hang on somebody deleted are let go, not deleted, unless `Actor_Remove` was told so. Model files are freed late, by the queue 37f200.

## Copies

`Actor_MakeCopy` (00282940) makes a second figure from the same model: meshes, values and motions are shared, the player follows the first one (+8 of the player). A copy can not be copied, gets no motions of its own, and dies with the original. Its head is not worked out: the original writes neck and eyes into all its copies.

Two actors with the same person and different numbers at +4 are not copies in this sense. They only share files. Of 1,845 actors in 211 saved states 904 had a number above 0, but only 37 were real copies (decimal).

## Motions

The player is an object of its own (table 156200). `MotionPlayer_Update` (002baf30), each round: speed, wish, `Player_Advance`, wish cleared.

| at | what |
|---|---|
| +0, +8, +c | model; player it follows; next follower |
| +10 | eight places of 10 bytes: +0 file, +4 motions, +8 number of the set, +c how they are made |
| +94, +98 | motion and its time |
| +a0, +2f0, +2f2 | eight motions in line, first, next free |
| +c0 | the order that runs: motion, place, +14 speed |
| +1a0, +1b0 | way and turn of this round |
| +304, +308 | second motion laid over the first, its time |
| +354 | wish for **this round**, with a rank. Cleared each round |
| +35c | usual wish. Stays |
| +36c | orders still to be played; while there are any, wishes wait |

**The set** is part * 400 + variant of the person's files. Seen in play: parts 1, 3 or 5 in place 0, part 2 in place 1, part 5 in place 2, part 5 (seldom 4) in place 3, part 1 in place 4 (seldom), part 6 (came with the model) in place 7.

**Two ways to a motion**

* *Order* (`Motion_Play` 002bb590): this motion now or next.
* *Wish* (`MotionWish_Set` 002bb6c0, `MotionWish_SetUsual` 002bb700): "walk", "stand". Rules look up the way there from the running motion, for example the last step before standing (`MotionRules_Begin` 002bd340); all of them stand below, "From a wish to a number". Rules exist only for sets of part 1 and 3. A wish replaces the one already there when its rank is the same or higher, so of equal ones the last wins; +354 goes before +35c.

**Blending.** A new motion begins at a time below 0. The wish of a round is looked at before the motion moves on, and only while no glide runs (time not below 0): a wish for one round (+354) that comes during a glide is lost, unless it has bit 4: then it waits at +364. The usual wish (+35c) stays and is looked at again after the glide. While orders are left (+36c) only a wish with bit 0 breaks in. Until 0 every bone glides from where it is. A wish that comes meanwhile waits, if it asks to. There is no mixing of two motions with weights; the second motion simply overwrites the nodes it names.

**Speed** is the first of these that is not 0: +378, +37c, the wish (if it has bit 40). Else it stays. A follower adds nothing of its own.

### From a wish to a number

A wish is a kind and a group, not the number of a motion. Number in the file = motion + 30 (decimal) x group in sets of part 1, + 50 x group in sets of part 3. A pack holds two entries for each number: 2n the motion, 2n + 1 its script. All numbers in this section are decimal unless a table address is meant.

Kinds of wish: 1 stand, 2 walk, 3 fall. Only in sets of part 1 also 4 kick (Jack), 5 is kicked, 6 stands and listens, 7 changes between ground and air (group 5). There is no wish for sitting or holding a thing: those are orders with a number, mostly from a script (command `23`).

Motions of a group: 1 stands (without end), 2 first step, 3 and 4 the two halves of the walk (3, 4, 3, 4 ...), 5 last step out of 4, 6 last step out of 3. Single ones, mostly only in group 0: 7 falls, 8 kick, 9 is kicked, 10 listens (without end), 11 into the air and back.

Groups of part 1: 0 walk, 1 run (also another way of standing, number 31), 2 middle pace (63, 64; only Jack and Blackjack), 3 up the stairs, 4 down the stairs, 5 flies (151 to 161; only persons 159, 178 to 186, 235, 266). Usual ways, by the motions of most people: walk 2.33 in 1/60 s (a half is 30 long), run 8.5 (20 long), middle 3.5, stairs 1.67. Groups of part 3 (fights): standing 0 usual, 1 poisoned or cursed; walking 0 usual, 1 blaze, 2 confused, 3 cursed; a group the set lacks becomes 0.

**One number for both** (`MotionWish_SetUsual`, command `23` with top byte 0, points of a route), kind.group, tables 34fe50 and 34fe78:

    0 none   1 1.0 stand    2 1.1    3 2.0 walk    4 2.1 run    5 2.2 middle   6 4.0 kick   7 5.0 kicked
    8 6.0 listens   9 2.3 up the stairs   10 2.4 down the stairs   11 1.5 hovers   12 2.5 flies
    13 4.5   14 5.5   15 6.5   16 2.6          sets of part 3:  30 none   31 1.0   32 2.0   33 2.1   34 2.2   35 2.3   36 1.1

**The way over.** The row is the motion that runs, the column the wish. Tables 34fdc0 (part 1) and 34fc40 (part 3). "g4" = glides for 4/60 s, "s4" = the same, but with bit 1 in the wish the old way does not go on meanwhile, "w" = only when the running motion is over, "-" = nothing happens now, "again" = also if it is the same motion.

    part 1   1 stand  2 walk   3 fall  4 kick  5 kicked  6 listens  7 air    when it is over
    0 none   1        3        7       8       9         10         11       -
    1        1 g10    2 s3     7 s4    8 g6    9 g2      10 g2      11 g2    goes on for ever
    2        1 s10    3 g4     7 s4    8 g6    9 g10     10 g10     11 g10   3, same group
    3        6 w      4 w g4   7 s4    8 g6    9 g10     10 g10     11 g10   4, same group
    4        5 w      3 w g4   7 s4    8 g6    9 g10     10 g10     11 g10   3, same group
    5, 6     -        -        7 s4    8 g6    9 g10     10 g10     11 g10   1
    7, 11    -        -        -       -       -         -          -        1 (after 11 in the other of the groups 0 and 5)
    8        -        -        7 s4    -       9 g10     10 g10     -        1, and the usual wish becomes 1
    9        -        -        7 s4    -       9 g10     -          -        1, and the usual wish becomes 1
    10       1 s5     1 s5     7 s4    8 g6    9 g10     10 g10     -        goes on for ever

    part 3   1 stand  2 walk   3 fall          when it is over
    0 none   1        3        7 g10           -
    1        1 g10    2        7 s10           goes on for ever
    2        1 s10    2 g4     7 s10           3, same group
    3        6 w      4 w g4   7 s10           4, same group
    4        5 w      3 w g4   7 s10           3, same group
    5, 6     -        -        7 s10           1
    7        -        -        7 s10 again     1

One round (`MotionRules_Begin`, then `MotionRules_Step`):

1. With bit 0 in the wish ("at once") row 0 counts, and the motion starts even if it is the one that runs.
2. Part 1 only: a wish for group 5 while another group runs becomes wish 7.0 (motion 11), a wish for another group while 5 runs becomes 7.5 (161).
3. While 2, 3, 4, 5 or 6 runs and "walk" in the same group is wished, nothing is looked up: the walk goes on by the last column.
4. A glide given for this one change (+374) replaces the one of the table.
5. The set lacks number 2: 3 with a glide of 4, and for two rounds "w" is not obeyed. It has no 4 but a 3: 3 again. Jack has no 2.
6. The set lacks 5 and 6: he does not wait for the end of the half step but stands at once, "s10". This is how Jack stops. It has only 5: 5 with s10, also in place of 6. It has only 6: 6 after the end, also in place of 5.
7. "w": nothing starts in this round. The wish must be there again in every round until the motion is over; the same row is then used.
8. The speed is that of the wish if it is not 0, else that of the running motion. It is started only if it differs from the running one (number or place of the set).

When a motion is over and 1 of group 0 is next, he stands in the group in which he stood last (+380). In group 5 he stays in group 5. In sets of part 1 no wish starts anything while his mover throws him and motion 1 runs.
Counted: 187 of the 304 people have the motions for stairs, 273 one for being kicked, 281 one for listening.

## Head, eyes, mouth, face

All in part +38, made only when the values say there is a head (+9 bit 4). It runs after the motion and overwrites it.

* **Head.** `Head_LookAt` (0029d280) sets whom. `Head_FindAngles` works out the angles from the node `LOOK`, within the limits of the values; more than 160 degrees (decimal) aside and nothing changes. The way there takes 15/60 s, evenly, whatever the number of rounds; at step 1 or 2 it stops 1/15 of the way short. `Head_TurnNeck` spreads the turn over the bones above `LOOK`. `HeadBones_GiveTurns` (0029dbe0) puts the turns of the motion back at the start of the next round (group 2 of `UpdateAll`, before `World_Update` in group 3), so nothing adds up. Hair (group 5) and the picture still see the turned head.

  * The neck turns only with mark 3 on (`Actor_Mark` 0028a150, bit 0 of +4 of the head). Without it the angles are 0. Command 2d sets it.
  * Direction = place of the head - goal. Up = atan2(-y, level distance), side = atan2(x, z) + pi - heading of the body, within +-pi. The 160 degrees count for the side alone. Then the extra angles (+28, +2c) are added, then come the limits. What the limits cut off goes to the eyes in mode 3.
  * A new glide starts from the present angle whenever the goal is more than 0.01 radians from the end of the running one, and its first picture does not move. So while the goal moves faster than that in every picture, the head stands still, and turns only when the goal rests.
  * When the time (+5c) is over the head stays as it is. It turns back only when told to look straight ahead (person 0), or when the one it looks at is gone before the time is over.
  * Each neck bone: turn of the motion x added turn. First up and down, whole on the first bone, about its own y axis. Then sideways, about the x axis of its parent (with bit 4 of +a: z). The first bone is the one right above `LOOK`; its share is the first number at +64 (number j at +64 + 4 x j). A bone whose share has the value 0.0 is left out, for up and down too. Both turns come after the bone's own, in the axes of its parent: up and down by MINUS the angle about the bone's y axis as it lies there, sideways by MINUS angle x share about x, but with bit 4 by PLUS angle x share about z. (A turn by a about x: y' = y cos a - z sin a, z' = y sin a + z cos a. "Motion x added" holds for the quaternions as the game stores them, the inverse way; with usual ones it is added x motion.)

* **Eyes** move the texture of the node `MorphObject` (+7d0, +7d4). Modes: 0 still, 1 wander, 2 dart, 3 ahead of the head.

  * The texture is 128 x 128 (decimal) with four pictures of the eye. Shift across = (pupil in texels + 64 with bit 0 of the picture) / 128, down = (pupil + 64 with bit 1) / 128.
  * Wander: up to 30 percent on both axes, speed 10 percent a picture. Dart: each axis 50 to 99 percent with random sign, speed 10, the next one as soon as it has arrived.
  * With the head: goal across = what is left of the side angle / 30 degrees, up and down = - what is left of the up angle / 15 degrees (1 = 100 percent), each cut to -1 to 1 first, speed 25 percent a picture.
  * The way is compared in texels. The axis with the longer way goes at full speed, the other at its full speed x shorter way / longer way. Full speed is 6 texels across but 3 up and down for each 100 percent, so they do NOT arrive together: across always needs half the time of up and down.

* **Face.** 16 (decimal) shapes, 1c bytes each: changes of the mesh or times in a film. An expression sets several. Lids close by chance, times from the figure's file.

  * Every shape goes to its goal at its speed, is cut there, waits, and goes back to its rest at the same speed. A new expression sends the shapes of the old one to 0 and its own to their strength, at 20 (decimal) percent in each 1/60 s.

  * A face with films instead of shapes: the film 3e8 (hex) takes the place of shape 5 (the lids), 3f2, 3f3 and 3f4 (hex) those of 1 to 3 (the mouth). Everything runs as with shapes, but the strength is then the TIME in the film: its whole part in 1/60 s says which picture is shown, and after the end the last picture stays (mode 2, set when the face is made). It is not a number of a picture.

  * A blink: 5/60 s down to lid_closing 100, no wait, 5/60 s up. The time until the next one runs only while the lids are at rest, so it starts when they are open again.

* **Mouth.** Opens one of the allowed shapes by chance. With a voice only while it is loud enough (`Face_StepMouth` 002af6b0).

  * It needs bit 5 of the expression. Each time: wait = shortest (9) + random part (0 to 4) in 1/60 s, all decimal. One allowed shape by chance opens to 40 to 99 percent at a speed of 1.6 x percent / wait, and closes at once at the same speed. So it is open after 0.63 and shut after 1.25 of the wait, and two shapes overlap. If the shape drawn still moves, none opens this time.
  * With a voice the table is asked 6 pictures ahead, and `Sound_MouthAt` adds 3 more. Not 0 = one opening is allowed, and this stays until a wait is over, even when the voice falls silent before. The wait runs down only while one is allowed. When it is over the leave is used up, also if the shape drawn was still moving. When the sound has ended no new leave is given. When the voice falls silent a shape that has begun ends as usual.

`Head_Update` also calls `Throw_Update` (002b1be0), and nobody else does. So a figure without a head never begins to fall by itself and never lands (read, not seen). The same holds for a copy, as `Head_Update` returns at once for it, and for whoever is hidden or stopped. One who hangs on another or follows somebody does not fall either.

## Hanging one on another

`Actor_Attach` (00290680): (list, actor, parent, name of a part or 0, bits). Then his place and turn count in the axes of that part.

| bit | hanging on | letting go (`Actor_Detach` 002904f0) |
|---|---|---|
| 1 | keeps his place in the world | same |
| 2 | node is not tied | node stays tied |
| 4 | model is not tied | model stays tied. 2 and 4 together: nothing is done at all, and the answer is 0 as if it had worked |

Hanging on a part of the **room** is something else: `Room_AttachActor` (00273960). It leaves +34 at 0.

**Weapons** are actors: figure bb9 to c72, hung on `Weapon..`, `Shield..` or `Acceso..` with two digits (`Worn_Attach` 00297c30). They appear when their file is there, not with the person.

They are hung on again every round, at place 0 and turn 0 0 0 1 in the axes of the part. Hidden or not is taken from the wearer only once, when the model of the weapon is built (hidden also if the wearer has no model then); later only Actor_HideAll hides both. They have no ground and bump into nobody. When the model lacks the part, the weapon is taken away and not tried again (`Worn_Update` 00297280).

**Footsteps** (`Steps_Update` 00294500). For each `FootBox` node the ground under it is looked for, at most 10 (decimal) away, or the fall of this round if that is more. None there = this foot is in the air. A step is a foot that was in the air and is now less than 3 away, up or down, from the height ground - 1. y points down, so that is 1 above the ground: the step comes as soon as the foot is less than 4 above it. So a foot has to rise more than 10 first. Speed = way / step, at most 15. While he rises, falls or bounces in a throw (states 2 to 6 of the throw) no foot is looked at and all count as on the ground, so after landing a foot must rise first. The kind of ground is that of the piece under his body, for all feet, not that under each foot. No foot is looked at either when bit 3 of +a (heights from the ground) or bit 2 of the body is off; in a room without a floor plan nothing here happens at all.

* Sound: set 8, number = kind of footstep (values +a, bits b-d) + 12 x (kind of ground - 1), + 6 at speed 8 or more; all decimal. At the foot, volume 32 (decimal, of 127), no fade, pitch 0; it belongs to kind 4 (`Sound_StopKind`). None on ground 0 or with bit e.
* Dust: s = 0.5 + 0.5 x speed / 8. Pieces = least + whole part of (most - least) x y of dust_size x s; 1 becomes 2. Size x and z times s, y times s but at most 2.
* Sizes come from the box of the foot (size of the node, +40 across, +48 along): dust_size x = 0.02 x width, z = 0.02 x length, y = their mean, so 1 is a foot of 50. Print: x = width / 15, z = length / 35. Ripple: x and z both the larger of these two, turned by chance. b, the same for the body: 0.04 x radius of its circle, or 0.04 x its half sides with the mean for y; 1 without a body.
* Print: figure fae (hex), motion set 2, motion 4, laid along the slope. Ripple: the same set, motion 2. Feet stay wet for 180/60 s after the last round on water (bit 8), with or without a step.
* Landing (the round AFTER the one in which he touched the ground, state 3 or 5 of the throw; also when he only bounces up again, so a throw that bounces makes it twice): the second emitter under the middle of his body, whole part of (pieces x b y) pieces, size 0.7 + 0.3 x b on each axis; and sound 48 (hex) of set 0, + 1 for each whole 100 of the height of his body shape, not of the fall (at most + 3), at his root, volume 32 (decimal), not in water and not with bit e.
* Splash: only on water (bit 8) whose ground piece hangs on a part with a parent; the height of that part is the surface. It comes when he sinks through it by a way of at least 2 in this round and the ground is more than 30 below him, when he rises through it by at least 2, or when he lands from a throw under it; then not again until a round without any of these (all decimal). Motion 3 of the same set and sound 12c (hex) of set 8, at his root, volume 32 (decimal), not with bit e.
* Rings in water, only while his root is below the surface. Bit 10: figure fae (hex), set 2, motion 1 follows him at 1 above the surface as long as he is in it. Bit 20: at speed 1 or more a ring (motion 2) and drops of the first emitter, then a counter of 50 (decimal) runs down in each round by the step and by the speed, and by 2 x step more while he turns (bit 1 of +c); at 0 the next ring comes. Ring: x and z = b + 0.1 x speed, + 0.1 while he turns. Drops: least + whole part of (most - least) x speed / 8.

Table 372380 (kind and bits hex, pieces decimal; bits as in globals.txt):

| kind | step | least, most | landing | pieces | bits |
|---|---|---|---|---|---|
| 0 | - | - | - | 12 | 0 |
| 1-6, d | - | 2, 8 | P_smoke01 | 12 | 4 |
| 7 | P_leaf01 | 2, 4 | P_leaf01 | 9 | 85 |
| 8 | P_spore01 | 2, 8 | P_spore01 | 12 | 87 |
| 9 | P_sand01 | 2, 8 | P_sand01 | 12 | 87 |
| a | P_gravel01 | 2, 8 | P_gravel01 | 12 | 85 |
| b | P_slime01 | 2, 8 | P_slime01 | 12 | 85 |
| c | - | - | - | - | 100 |
| e | P_splash01 | 2, 8 | P_splash01 | 12 | d9 |
| f | P_splash01 | 0, 5 | P_splash01 | 12 | 39 |

Hiding with `Actor_HideAll` (0028ad10) takes along all that hang on him. Setting bit 0 of +a alone does not.

## Shadows

The actor has no field for them. The shadow is a node of the model: a floor shadow (kind 8, 00216390) or a coarse shadow body (kind 2c, 0022f790). It has no picture when the mesh of the figure is hidden. The lamps decide the rest: [light.md](light.md). In a list of a figure's meshes leave out types 110, 111, 120, 121, as the game does (00291e80).

## What the 196 places hold

211 saved states, 1,845 actors (all numbers decimal):

| figure | share | what |
|---|---|---|
| 1-304 | 40 % | people |
| 1001-1176 | 22 % | creatures, soldiers and animals: [creatures.md](creatures.md) |
| 4001-4299 | 20 % | effects and things; 4014 = dust and prints of the feet, the most frequent of all |
| 2001-2248 | 12 % | things: crates, barrels, signs, warp points; no record |
| 3001-3186 | 6 % | weapons, shields, things worn |

At most 31 at once in two samples of 211 states. Person 265, "Event", has a place but no figure.

## For a port

**Depends on 60 pictures a second** (no 37f330 in the code)

* Eyes: all of it. Pupils move a fixed way each round, and "wander" throws its dice, 1 in 50 (decimal), each round.
* Part +64 divides the way of one round by a length and gives that as speed, which is then multiplied with the step again. Right only at step 1. Rare: person 823 in 3 of 1,845 actors.
* Sight, worn things, loading and unpacking go one step a round.

Turning, head, face, routes and motions use the step. At step 0 a motion does not move, but its way is not cleared either (`Player_Advance` returns at once). The bodies divide by the step (`Body_StepRoom`, `Body_StepFight`): with step 0 the way for each 1/60 s is no number any more. Leave the update out in such a round.

**Memory that is used again**

* A place is given to the next actor at once. Keep person and copy, not the address. The game does so too (`Room_DetachActor` 00273850).
* While the parts are updated, actors come and go. The sorted list gets a 0 there; a new actor takes such a gap and may still be updated in this round.
* Model files and motions belong to all users of a file. Changing them for one changes them for all. The values (+70) and the collision shapes (+60) do not: every actor gets his own copy when the model is built; only real copies (+50) use those of their original.
* `Head_TurnNeck` itself writes into the values when a neck bone is missing (his own and those of his copies).

**Values that are not set**

* `Throw_Step` (002b22a0) reads a place that is never cleared. On the console harmless, on a PC it can be NaN, and he never moves again.
* A new body has the height -10,000,000 (decimal) at +64: "never stood anywhere". After a jump to another place call `Actor_ForgetGround` (00290110), or he falls from the old height.
* A place that is cleared (0028bd50) keeps +60 to +6c and +78, +7c.

**When you replace a figure:** nodes are found by name. Needed are `LOOK`, `MorphObject`, `MoveAtr`, `FootBox_L1`, `R1`, `L2`, `R2` and the weapon parts. What is missing is left out without a message: no head turns, no face, nobody bumps into him.

## How sure this is

* **Fields and tables:** read from the code. Order, slots, way and turn, hanging and copies were compared with saved states (84 to 211 of them, taken evenly from about 5,300).
* **Likely:** part +5c, the passers-by.
* **Not watched in play:** falling without a head, part +64 at other speeds.
