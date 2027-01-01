# The field: walking around, and the lives of the people

Everything outside fights is one program, in swap area 1 (381180 on, source `src/ovl_381180`). The first part, up to 38c000, is the field itself; the rest are its windows ([windows.md](windows.md)). This page is about the first part.

    python tools/py/dayplan.py ISO 4            # the day of person 4 (Rynka), hour by hour
    python tools/py/dayplan.py -at 13 ISO 1f8   # who is in room 1f8 at one o'clock
    python tools/py/dayplan.py -csv ISO         # everybody

## One round

`Field_Step` (00385380), once a picture, unless the game is paused or changes programs:

| step +14 | function | what |
|---|---|---|
| 0 | `Field_Begin` | waits for its files, then goes by how the field was entered (37f9d2): 1 new game (scene 500, script 1), 2 a loaded save, 4 back from a fight |
| 1 | `Field_AfterFight` | plays the scene (saved part +84c) and its script (+84e): the opening of a new game, or what follows a fight. Without one it goes to step 3 |
| 2 | `Field_Walk` | the usual: Jack and the buttons |
| 3 | `Field_RoomChange` | fade out (60/60 s to black), new room, its files; the leader is put on the place in the list of the floor whose number is the entry (1 to 63; 0 = the noted place, saved part +810) and down onto the ground, standing; flag 63 goes off when the first script of the room (kind 3, number 0) is over; the fade in is left to the scripts; see `Room_SwitchUpdate` (271a40) in [functions.txt](functions.txt) for the ten steps of the change itself |
| 4 | `Night_Update` | a night |
| 5 | `Field_WaitForMenu` | a menu is open; afterwards the party's equipment is read again |
| 6 | | ends the field (`Module_EndObject`); 7 = nothing more to do |

After that, in every step: how long Jack has been running, the people (`People_Update`), and who is on stage in a scene (`SceneCast_Update`).

**The change of room in rounds** (60 rounds a second, everything read already, no fade there, first script over at once; n = the round in which `Room_SwitchUpdate` 271a40 does step 1): n fade begins; n + 59 the picture is black, first four people removed (four more in each further round); n + 60 rooms change places; n + 61 people leave; n + 62 new room built; n + 63 `Room_Start`, Jack stands at the way in; n + 64 flag 232 off; n + 65 flag 63 off. In a door change the building (step 6) also waits for Jack's figure, which costs at least one round even when the figure is there already (then n + 63 new room built, n + 64 Room_Start, n + 65 flag 232 off, n + 66 flag 63 off): `Field_RoomChange` holds bit 6 of +14e8 until it is loaded. A port that does one step a round without exception needs two rounds more, and one that builds the room before the figure is there has nobody to put at the way in.

## The clock

The clock of the saved part (+8) counts 5,184,000 for a day: 216,000 an hour, 60 a game second. A real second is a game minute, a day 24 minutes. It runs only while the player is free (`Calendar_Runs` 2775a0). It stands in a scene (flag 0), with flag 63 (hex), while a talk or kick script of anybody runs (bit 0 of +34 of the field), during a change of room, a night and a pause. So reading what somebody says costs no time of day. An open message alone does not stop it: with a script of the room (kind 3) the clock goes on unless that script sets flag 63. A story script can also switch the clock itself off (bits 1c, 1e and 1f (hex) of the settings). The people in the room walk on meanwhile. At one minute to midnight it stands still until the night begins; during a scene or with flag 63 it simply stays there.

Only the first clock is held, and only in step 2 (`Field_Walk`): from 23:59:00 on it is set back to exactly 23:59:00 in every picture. As soon as flags 0 and 63 are both off the night of midnight begins. It writes the waking hour 0:01 (saved part +848 = 0, +849 = 1) over whatever stood there, so this night ends at 0:01 of the next day. Only the command `c5 wake_up` gives another hour.

## Jack

`Jack_Update` (00387e90). Buttons as the game sees them (37fd78): 1000 (triangle) and 0800 (R1) open the pause menu and the map (programs 3 and 4), 2000 (circle) talks, 4000 (cross) kicks; with both, circle counts. The two menus open only when they are allowed (bit 3 of 37f9c6), no colour fade runs, no message is open and he is not falling, thrown or held. 0400 (L1) shows the clock (window 26) while it is held. Flags 37b and 37c forbid talking and kicking, 14e keeps him at a walk.

**When it does nothing.** While a scene runs (flag 0), while something answers the player (flag 63), or with bit 0 of +34 of the field, `Jack_Update` returns at once: no stick, no doors, no kick, no menus. `People_Update` makes this bit anew in every picture, after `Jack_Update`: on while any script of kind 0c or 0d (hex) runs, of a person or a thing, else off. Nobody else has to take it off. His last usual wish and the turn he was given stay, so who does this to a running Jack must also tell him to stand.

**Order in one picture:** menus; then, if the kick runs (motion 8), only the door under him and `Kick_Hit`, nothing else; otherwise the clock, stick and turn, circle, cross (only when nobody was talked to), the wish for the motion, the door under him (not when he begins to talk). Menus, circle and cross wait while a colour fade runs. The field comes after `World_Update`, so turn and motion are carried out in the next picture.

**Stick.** The length goes from 0 to 90. How it comes from the raw values of the pad (dead zone, limits): [platform.md](platform.md), `Pad_ReadSticks`, and [fields.md](fields.md), 22. Up to and including 15 he stands. Up to 50 he walks, the motion at length / 50 of its speed; up to 82 (90 when he has no motion for running) the next pace, above that he runs, both at full speed. Without a motion for the middle pace walking reaches up to that second limit and is divided by it. He wishes for motion 2 in set 0 (walk), 2 (middle) or 1 (run), standing is motion 1. How far he gets is not a number here: the way is in the motion. While a motion still glides in, or none of the walking ones runs yet, the share of the stick is left out (1). With the direction buttons he always runs. With effect 116 he always has the middle pace, and with flag 37a the walking pace becomes standing. Direction is always seen from the camera: up = the way the camera looks, on the ground. Turn 0 looks along +z, and x = sin, z = cos of the turn. His right is x = cos, z = -sin: at turn 0 along +x. He turns at the even speed of his figure (+c of its values, 0.131 radians per 1/60 s for Jack), and only while the stick or a button is held: when it is let go he stops turning at once, where he is. While he falls or is thrown he keeps his turn. As long as what is left to turn, after the turn of this picture, is not below +10 of the values, his way is 0. The way of a picture is made in the direction he had before the turn of that picture.

**Pace.** The speed of the walking motion (all three paces, not standing or kicking) is multiplied by `Jack_Pace` / 100: 100 in a scene, 200 with flag 1fb (nothing was found that sets it), otherwise saved value +4e0, 120 if that is 0, at most 150.

**Talking** (`Talk_Find`). Everybody in the room is looked at. The fields for distance, height and the spot (+92 to +9a of the values): see [fields.md](fields.md), 5c. Somebody can be talked to within a distance and height of their own (with a middle that can lie beside them) and when Jack faces them: 45 degrees to each side, 35 from a distance of 150 on. The nearest one gets script kind 0d. It is number 0 of that kind. Three measures differ: the distance and "the nearest" go by the spot, but the angle, and the 150 at which it becomes narrower, go by the place of the person. The difference in height is Jack's height minus theirs, so above 0 = Jack stands lower. Distance and angle leave the height out. Things can be talked to like people: every figure with a number below 8cb (hex) that is no copy and has an entry 4 in its script file. If the script of the nearest one does not start, or runs to its end at once, nobody else is tried.

**Kicking.** Cross wishes for motion 4 at rank 5 and speed 1. He keeps his turn, and the stick is not asked until the kick is over. After a kick that hits nobody who reacts there is no waiting time. At the end of a person's talk or kick reaction the person sets +24 and +28 of the field to 48: no kick and no talk for 48/60 s. But after a menu `Program_ToMenu` 2c3080 sets +24 of the field to 30: no kick for half a second. +28, the same for talking, is set to 48 together with +24 by Person_Update when a person's talk or kick reaction is over, so that the same press does not begin again. "Over" = the script has ended; the person turns back only after that. Both times are in 1/60 s and are counted down only in `Jack_Update` behind the menus: they stand while the player is held and while the kick motion runs. The kick is a motion; its own script says when the foot is there (order 87, [motion-scripts.md](motion-scripts.md)). In the first picture in which the motion no longer glides in (its time is 0 or more) sound 33 (hex) is played, once for each kick, whether it hits or not. `Kick_Hit` is not asked before that either. In that moment `Kick_Hit` looks, in this order:

1. `Kick_People`: three lines, 75 long, at -14, +14 and +28 beside the middle, against the bodies of everybody who is shown, seen from above. Minus is his left, plus his right; the lines begin at his own place. Left out are copies, those without bit 40 of the body, and those in a motion of set 5; the feet of the other may lie at most 35 above, his head must not lie below a point 5 above Jack's feet. Who is hit gets script kind 0c; the first who reacts ends the search, and steps 2 and 3 are only tried when nobody reacted. "The first" goes by the place in the list of actors, not by the distance; for each one the three lines are tried in the order above. Kind 0c has number 0 here. Things with a number below 8cb (hex) that have such a script react like people; for them nobody asks for bit 4 of +c or whether another such script runs.
2. `Kick_Floor`: a point 55 ahead. The three event numbers there are compared with the three he stands on, each with the one in the same byte. Those that are not 0 and different belong to other areas, and their scripts (kind 3, number = the area) are started: things in the room that react to a kick. Their own actor is the one who kicks. A script that runs already (answer -3) counts as hit too; one that runs to its end inside the start (-1) does not, and then the wall is tried. The mark of the foot (bit 2 of +c of the actor; scripts ask value 18 hex for 4) goes off only after all this. So a script that starts at once (bit 0 of its word 1) still sees it and can tell a kick from a step. A port must not clear the mark first. While a script holds the player, only the wall is tried.
3. `Kick_Wall`: only when a point 10 ahead lies on ground closed to everybody (c0), a wall lies between, and the kick meets it at 50 to 130 degrees. Not in a corner: from 55 to either side, along the wall, no other wall may be met at such an angle on the way to that point.

Hitting a person (1) or a wall (3) shows figure fad at the foot, plays sound 32 (16 with flag 378 or 379) and shakes the pad for a moment. The floor (2) shows nothing by itself. Crates and chests are such areas; what each one gives: [finds.csv](finds.csv). What the script does with it stands in the script, not in the program.

**Doors** (`Doors_Update`). Asked in every picture he stands on ground with a door number; no button is needed, but his body must have bit 10. The floor says which door he stands at. All four conditions of the door must hold. A plain door (script number 0) orders the change of room, sets flag 63, turns him against the direction of place door + 250 (else of place door), and lets him walk on; any other starts script kind 3 with that number. Before either, the room of the record (when it is not 0) is ordered into place 1, and the present room and the entry are written to +84a of the saved part. So the script of a door only has to call `44 room_switch`. At a plain door he turns by a fifth of what is left in each 1/60 s. If he walks or runs already he keeps that pace; only when he stands he gets the wish to walk (3). Nothing is done while a change of room is ordered already. An area number above 64 (hex) belongs to the door 64 less: there the room behind it is only loaded ahead.

**What runs on entering a room.** When the new room is built, the leader is put at the way in, 1 to 63; way in 0 is the saved place and turn (+810, +820). Then script 0 of kind 3 of the room starts, unless a scene waits after a fight (+84c). The people of the room do not come by themselves: that script lets them in with command `41`, those with the plan of most weight first, as long as 280000 (hex) bytes are free. This is for the moment of entering. Later a person whose plan names this room (command `c1`) gets the figure in the same picture, and one whose plan names another room loses it at once, seen or not. When script 0 is over, flags 10a to 10e, 113, 399 and 1258 are cleared, then the file of an ordered scene is waited for, flag 232 goes off, and one picture later flag 63: from then on the player can act.

## The people

304 people have a record of 370 bytes (at +20 of part 11 of the actors, [37fe88] + 54). Each has **plans**: scripts whose labels are hours of the day. File 185 of the disc holds 734 of them for 275 people; file 184 holds the shared scripts (daily script, new-day script, plan choosers). Usually plan 1 is followed; the story switches with command `c0`.

A plan looks like this (`dayplan.py`, the morning of Rynka):

    05:15 -05:45  room 3ac  walks, script 52
    05:45 -06:15  room 26c  walks, script 53
    07:50 -10:20  room 1f5  stays, script 33

**Label of a plan**: kind 1; of its value (bits 8-27 of the word) bits 0-16 are the second of the day and bit 19, the highest, is "exactly" (all decimal) (`!` in the tool): then this part never begins before its hour. For a person in the room of Jack the part before still has to finish its script first; only a part marked with command `c3` (bits 2-3 = 2) is broken off when the hour comes. In other rooms a part before "exactly" changes on the dot. One that may be broken off changes at the hour at the latest, but earlier when the person's own clock gets there first. Any other changes when the person's own clock gets to the hour, a little earlier or later.

**Commands of a plan** A plan is run by the same function as the 48 scripts, first one turn for the head of the plan (a few commands and a `pause`, before the first label), then one turn for each part. What ends the turn is the missing bit 31 of its last command, not the next label; a program that stops at the first label it meets stands still, because every turn after the head begins with one. The word after that turn has to be the label (`f0`) of the next part, its hour is noted; after command `00` there is no next part and the last one lasts until the night.

| command | what |
|---|---|
| `c1` | the room, from now on. With bit 80 (or room 9999) the person comes along into every room: the own room is then always that of Jack (bit 4 of +332), until the next `c1` with a room. The disc has it in two places only, both in file 185 piece 0; for the leader bit 80 means that the room is really changed, without it only the number is noted |
| `c4` | clothes, and which packs of motions (+34a, +34c, +34e, +83) |
| `c7` | somebody or something they have with them, two at most (+350) |
| `04` kind 2 or 4 | the script for this hour, out of the person's own: 2 stays somewhere, 4 walks a route |

**Everybody lives all the time**, but only those in Jack's room have a figure. For the others only the time of their plan runs (+70), and every fourth picture is enough: `People_Update` takes 77 people a round, and those of the room every time. While flag 232 is on nobody is updated. When Jack comes in, a person is put at the right place of the route by percent (`Plan_Percent`).

### The party outside fights

**Nobody walks behind Jack.** The five members of the party (save +834) are numbers and running effects; in a room the program makes no figure for them, and there is no code that lets one follow. Neither `People_Update` nor `Person_EnterLeave` asks whether somebody is in the party: a member keeps the plan of the day he joined on only until the next new day; then he has no plan and his figure is gone. He is nowhere until he has left the party and another new day has begun, unless a story script gives him a plan (the program itself still asks nothing: the plan choosers on the disc do). Figures of the party are made by scenes, which move them with routes, and by the fight.

What looks like following is something else:

* +348 of a person (command `c6`, never used on the disc) only takes over the time of another person's plan, not the way.
* The two companions of a person (command `c7`) are figures that come and go with that person; where they stand is said by the person's script.
* Command `2a` way 4 fastens an actor to another one at a fixed offset (`Mover_UpdateFollow`). It is used for things and in fights and scenes; no use on the disc names the leader (26ac).

**Late and early.** Each person has a time of their own. Who falls behind (because something held them up; during a talk itself both clocks stand) walks faster, up to 1.5 times at 15 game minutes; who is early walks slower, down to 0.8. In other rooms the bare numbers run 1.5 times as fast when more than 15 game minutes late and at HALF speed when more than 15 early, until within one minute. Once the hour of the next part has come and the own clock is not there yet, it runs 1.5 times as fast too, however little is missing. In other rooms the marks "behind" and "ahead" are dropped at every change of part and are only set again beyond 15 minutes: who comes into a new part 6 minutes late runs at the usual speed until the hour of the next one has come. At the change the own clock is set to exactly the hour of the new part, so what it ran too far is lost (only when he left the room of Jack on the last piece of his way, +333 bits 1-2 = 1, it is put a hundredth of the new part behind that hour). One call of `Person_KeepTime` changes at most one part, except when the plan is begun anew (+340 = 0) or has to catch up after the clock was set (+340 = -1): then all parts up to now are run one after the other in this call. The half added or taken off is (time passed) / 2 as a whole number.

**When a part of the day is over.** For a person in the room of Jack it is over when its script (kind 2 or 4) has ended. The next part then begins at once, even before its hour, and the person's own clock is set to that hour; only when the part goes by the exact time does the person wait for it. If the script still runs when the hour comes, it goes on and the person is late. In other rooms, where no script runs, the part is over when the person's own clock reaches the hour of the next one.

**The own clock in the room** (+70) runs with the time as well. It stands only from the making of the figure until the script of the part starts, and while the person is spoken to or kicked. On a walk (kind 4) it is also set anew each time the person begins to walk to another point of the route, from the share of the way that is behind, at least 1 percent. The speed of the motions is 1 + 0.5 x late / 54000, at most 1.5, and when early 1 - 0.2 x early / 54000, at least 0.8 (late and early in 1/60 s of game time). From 54000 (15 game minutes) late on the person also counts as in a hurry (bits 2-3 of +330 = 3) and then answers neither talk nor kick; `Talk_Find` passes over them. This ends when the person is less than 27001 (7.5 minutes) late, or when the script of the part is over. When the next part goes by the exact time, being more than one minute late is enough. A part that may be broken off knows no hurry. Within 3600, one minute, and in a part that is broken off anyway, it is 1.

**Step of a person** (+2), `Person_Update`:

| step | what |
|---|---|
| 1 | figure and motions are loading |
| 2, 3 | starts the script of the hour at the right percent |
| 10 | normal life |
| 20-22 | is being talked to or was kicked; 20 for those who take it calmly, 21, 22 by their manner (+330). Only at 20 do they turn round to Jack and their route waits; at 21 only the head turns, at 22 nothing |
| 25, 26 | 25 turns back (only after 20), 26 goes on (after 21 at once); 22 goes straight to 10. All steps here are hexadecimal |

In detail (steps in hex, times in pictures or 1/60 s): at 20 the turn he had is noted, his route is held, his script of the day stands (mark 8), he turns to Jack by a fifth of what is left in each 1/60 s, and at a talk who was walking or standing by a wish gets motion wish 8 (listens; 1 without it). The talk script does not wait for the turn. At 20 and 21 the head follows the leader for 20/60 s (the turn itself takes 15/60 s), then keeps the direction it has until the script is over. The talk is broken off (message closed, script stopped, black bars away) when bit 3 or 4 of +c comes on, and at 20 also when his manner or hurry is no longer 0. When the script is over he turns back (25); once less than 1 degree is left, script and route go on (26), and 10 becomes the step again when more than 10 pictures have passed since the script ended.

**Stuck.** Who does not get on, that is comes less than 1 nearer to the next point, for 30 pictures (7 without a point to walk to; only while his mover moves him and he can be talked to and kicked) walks through people for about half a second (+334, `Person_Unstick`).

**A new day** (`People_NewDay`, called by the night): everybody loses their plan, then flags in groups are shuffled and dealt out again, then script 3e8 of kind 0b, script 0 of kind 0b (its end is waited for), and each person's own script of kind 0b choose the new plans (`FlagGroups_...`): "one more of these each day" (2), "all" (1). Groups marked 80 are not dealt at night but each time Jack goes through a plain door.

The scripts of the persons take the places from 18 (hex) on, several at the same time. During the night a plan is refused when the person already has one of the same weight or more; at other times one of the same weight replaces it. If a plan given by somebody else is replaced in the night, the new-day script of that giver runs once more.

## Who is on stage

While a scene runs (flag 0), everybody who is not on the list of the scene is hidden and their scripts wait; with an empty list nobody is hidden. The figures 4001 to 4299 (decimal) and actors with a copy number above ff are left alone. Command `39` puts people on the list. Afterwards they come back (`SceneCast_...`, 00382120 to 00382cf0).

## A night, step by step

`Night_Update` counts in +18 of the field:

- Step 1: the message is closed, flag 144 = 0, the two files of day plans (184, 185) are ordered. Kind 1 goes on to 4; kind 3 fades to black in 15/60 s; scene 800 is ordered
- Step 2: after the fade script 1 of scene 800 is started (if it cannot be started: on to step 4). Step 3 waits only until it is running; it then runs on beside steps 4 to 10. Its end is waited for only in step 11
- Step 4: the room to wake in is the one in the record of the leader (+84). It is ordered, the people are stopped, and everybody loses their plan
- Step 5: when the plan files are there: the first clock is set to the waking hour (+848, +849) of the same day, second 0, then one day is added. After 365 days it begins again at 0
- Step 6: the new plans are chosen, over several pictures. The scripts already see the new day
- Step 7: flags 10e and 399 on (no fade in, no sign with the name of the place); the change of room begins and is held before it builds the room
- Step 8, 9: the figure of Jack, then the room may be built
- Step 10: waits until everything is loaded; flag 144 = 1, not for kind 1
- Step 11: waits for the end of the scene script, flag 144 = 0
- Step 12: kind 3 fades in, 15/60 s. Back to step 2 of the field; the night is over for waits of kind 9

## How sure this is

* **The plans:** all 734 can be read, the hours are in order in every one. Compared with 18,748 people in 1,798 saved states: the end of the current stretch was in their plan every time. The room was right for all but person 265, "Event", who is no person: it stands for the room Jack is in, 636 times.
* The rest is read from the code. Not watched for this page: the speeds of late people, the three parts of a kick one by one.
* The tool lists what stands in a plan and does not work out conditions. A few hours that depend on the story can therefore differ.
