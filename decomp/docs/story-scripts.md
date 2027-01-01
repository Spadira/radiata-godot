# The story scripts

Scenes, doors, chests, people, the calendar: everything in the story is a script from the disc. This page is their language, with a tool that turns
into text. **All 15,950 different scripts the tool finds on the disc (1,150,601 commands) can be read, and nothing in them is left over that does not fit.** Until 28 December it missed 170 of them, 72 of the 74 scripts of the story director (file 1471) among them, so counts of uses in these guides that were taken before are slightly low.
What single commands do beyond this page stands at each one in [functions.txt](functions.txt) (`Cmd` and the number).

    python tools/py/storyscript.py ISO scene:800   # straight from the disc: scene:N, room:N, person:N or the number of a file
    python tools/py/storyscript.py -find "scene 516" ISO     # looks through the whole disc; 0 8 behind it = the first of eight shares
    python tools/py/storyscript.py FILE            # an unpacked file of the disc or a memory image, all scripts in it
    python tools/py/storyscript.py FILE -list      # only where they are
    python tools/py/storyscript.py FILE 3          # only number 3
    python tools/py/storyscript.py -check FOLDER   # decode everything below, count what does not fit
    python tools/py/storyscript.py -find "set flag 394" FOLDER   # every line that fits, with file and place

A door, as the tool shows it:

        9  if not self leads goto 122
       16  end if not self faces place 50 (0 deg, +-46)
       31  end if not all of buttons 0+4 pressed
      246  self motion 7.2, blend 1, from -4
      250  wait self: motion   ..

The number in front is the word in the file, `:` behind it means something jumps there, `..` means the script stops there until the next picture.

**Every command with its arguments, how often it is used and an example: [story-commands.md](story-commands.md).**

## The file

Words of 4 bytes.

| word | |
|---|---|
| 0 | `EVD` and version 1 |
| 1 | bit 0 starts at once, not in the next round; bits 1-2 only one at a time (1 of this kind and number, 2 of this actor, 3 of both) |
| 2 | where the table of labels is, 0 = none |
| 3 ... | commands |
| table | low half = how many labels, then their places |

A command is one word and its arguments:

| bits | |
|---|---|
| 0-7 | number of the command |
| 8-15 | how many argument words follow (from f0 on: none, the bits belong to the command) |
| 16-23 | bits of the command. Very often bit 0 = "an actor comes first"; without it the script's own actor is meant |
| 31 | go on at once. **Missing = stop here** until all waits are over, at least until the next picture |

So `03 wait` alone does not wait. It puts a wait on the script's list (eight places) and the next command without bit 31 stops.
A port that treats 03 as "stop here" gets the order of things wrong.

## Running

- 48 places for scripts, e0 bytes each, all run once per picture (`Script_Run`, 2c5990).
- A script with a mark at +2 (its actor is there but hidden, +9 of the actor not 0, for instance; only kind 2, unless bit 3 of word 1 of the file is set) is passed over whole: its waits do not count down either. An actor who does not exist does not stop it: the mark then keeps its last value.
- Order of a round: place 0 to 2f. A new script takes the lowest free place. For each script first all its waits are counted down and tested; if none holds it, it runs until a wait, `pause` or `end`. The scripts come before the motions, the camera and the room, and after the clock.
- A script is known by **kind and number**: kind 1 the scene's, 2 and 4 the actor's, 3 the room's, b shared, c and d a person's own (`Script_File`, 2c6010). Kind f is the running plan of a person's day (`Person_LoadPlan`); it is not one of the 48, it lies in the person's record at +250.
- It has an own actor (+10), an own part (+14, 16 letters), ten own variables (+34), an own place (+60) and waits (+80).
- `04 start` starts another one beside it, `01` puts another in its place, `0b` stops one, `00` ends.
- A script started with `04` by one of the 48 in its ordinary turn has its first turn in the same picture (the exceptions stand two points below; a script of kind 1 that is put off waits for its file): if its place lies behind that of the starter, the round comes to it; if it lies before, the command runs it once at once.
- A script whose word 1 has bit 0 runs its first part inside the start already, and then gets a **second turn** in the same picture when `04` started it. In a place behind the starter the round comes to it: its waits are tested, and a time wait loses its first step there (a wait of 4 ends three pictures later, not four). In a place before the starter `04` runs it straight on **without testing its waits**: it goes past its first stop at once; the wait it noted stays on the list and holds it at the next stop. `01 become` goes on in the same way after such a first part.
- A script started by the program itself (talk, kick, door: the field comes after the scripts), by `04` in a plan of the day or in the script of a motion (these are not among the 48), or by a script while its part behind label 7 runs because it was stopped, has its first turn when the round next comes to its place; only with bit 0 of word 1 at once.
- When a script is stopped from outside, its part behind the label of kind 7 still runs to the end, all of it inside the command that stops it: waits and `pause` in this part do not hold it up. That is where cleaning up stands.
- The first label of kind 7 in the table counts. A script that has passed it already is not sent there again: it ends on the spot, and what was left of its cleaning up is not done. A script that ends by itself (`00`, `05`, `01`) does not jump there.

## Labels

`f0` is only a mark: kind in bits 28-30, value in bits 8-27.

| kind | |
|---|---|
| 0 | for `0d jump_table`: go to the label with this value |
| 1 | a second of the day. `0d` with the clock as its source goes to the last label that is not later than now: a script that does something else by the hour |
| 3 | in the script of a motion: a time of the motion ([motion-scripts.md](motion-scripts.md)); `0d` never asks for it |
| 2 | how much of this part of the day plan is over, in hundredths of a percent (0 to 10000), for scripts started in the middle |
| 7 | here goes the script when it is stopped |

Nearly all labels of kind 1 (6,773 of 6,895) stand in the daily plans, there too as a time of day: [field.md](field.md). The rest are places for `0d` in scripts of rooms and people.

## Names for actors, places, variables

An actor is a number and, 16 bits higher, a copy. Special numbers:

| number | |
|---|---|
| 0 | the script's own actor |
| 26ac | who leads |
| 26ad-26b1 | the five places of the party |
| 26b2 | who is speaking in the open message, 0-9 of its list at +190 of the message object; stays 26b2 when nobody is |
| 26b3-26b7 | the party, sorted by level (+63 of the record), lowest first |
| 26de-26e0 | what hangs on the own actor: 26de the figure of his weapon (worn kind 1), 26e0 of the thing of worn kind 3; 26df, and the two others when nothing is worn there: the actor whose +4 says it is thing 1, 2 or 3 of this wearer |
| 26e1-26ea | the actor whose number (and copy, bits 16-23) is in own variable 0-9 |
| 26f2, 26f3 | the first and second companion of the own person (record +350, +354; command `c7`), 0 = none |
| copy c8 and up | a copy this script has made. Its real number is kept in the bytes of the own variables, from the end backwards: c8 to cb are the four bytes of variable 9 from the highest down, cc to cf those of variable 8. A script that uses such copies must leave these variables alone |

| place | |
|---|---|
| below 1000 | a place of the room |
| 1000-1009 | number in own variable 0-9 |
| 1010 | the door the own actor stands at: third ground number n under him, first place 250 + n (decimal), if the room has none place n |
| 1011 | the script's own place (1013: place and turn exchanged, so it stands for the own turn; 1012: the place of the fighter in a fight). Only 1011 and 1013 can be written with `14 set`; 1013 takes whole degrees and is read back in radians, cut to a whole number |

| variable | |
|---|---|
| 0 | a new random number at each reading, 0 to 7fffffff (hex), never below 0; each picture draws one more |
| 1-ff | saved with the game |
| 3e8-3f1 | the script's own ten (`v0`-`v9` in the tool, saved ones are `V`) |
| 44d | the answer of a wait that only asks: 1 = it still goes on (03 would hold the script up), 0 = over |
| 44c | only to read: what the last test of the waits gave: 2 held up, 1 only waits that do not hold up, 0 none |
| 44e | only to read: 1 = it was asked to start again while it ran (only for scripts that may run once at a time). Cleared whenever the round comes to its place, also when a wait holds it up, but not while a mark at +2 stops it: a script whose wait is not over when the round reaches it never sees the 1 |
| others | read 0, writing does nothing |

Flags: 8192, 0 to 1fff. Up to 16 neighbours can be read or written as one number, with `14 set` up to 32.

## Conditions

In `02`, `01`, `04`, `0b` the kind is the top byte of the first argument, in `05` it is the byte of bits. Bit 7 turns the answer round. Two words follow.

| kind | asks |
|---|---|
| 0 | always |
| 1 | flags as a number |
| 2 | a variable |
| 3 | buttons: first word bit 16 (decimal) set = all of them, clear = one is enough, bit 17 set = just pressed, clear = held; the bits of the second word add buttons by function (0 confirm, 2 talk, 3 kick). During a fade the four face buttons count as not pressed. With flag 37b talk and with 37c kick are left out of the question; when nothing is left, "all" is true and "one" false |
| 4 | calendar: any choice of second, minute, hour, day (bits 0-3; bits 4-5 which clock, 0 = the one in use). The number is the sum of the chosen parts in 1/60 s: a second is 60, a minute 3600, an hour 216000, a day 5184000 (decimal). The single 1/60 s below a second never count; with hour and minute chosen 6:59:30 gives the number of 6:59:00 |
| 5 | the answer picked in a choice of the message (1 = the first, 0 = left or time over; while the choice is still open one less), or with bit 0 of the first word how long the choice has been open, in 1/60 s (a wait of the text only sets it to 0 and does not count it) |
| 6 | two actors, or an actor and a place, within a distance (up to 16383 units, the limit itself counts), with or without the height. Somebody who is not there: false |
| 7 | a value of an actor, see below |
| 8 | leads, is in the party, is a person, is in a range of numbers, or (7) takes part in the fight (actor system 12 hex) |
| 9 | looks in a direction, towards an actor or towards a place, within so many degrees to each side; the direction counts in steps of 11.25 degrees, the width in steps of 2. Two at the same spot: true. With bit 31 of the second word (792 of 3,144 uses) it asks something else: whether he looks **the same way as** that actor or place is turned, wherever it lies. |
| a | a script runs, or exists. First word: bits 0-15 person, 16-23 copy, 24-31 kind of the script. Second word: bits 0-15 its number; bit 28 asks whether it exists instead of whether it runs, bit 29 the number is that of a variable, bit 30 the actor counts (else anybody's), bit 31 the kind counts (else any). The script that asks never counts itself |
| b | what lies under an actor: ground (3 numbers), event (3), camera area; with bit 28 of the first word it is enough that it fits one of all actors (do not turn that round: see [original-bugs.md](original-bugs.md)). [walking.md](walking.md) |
| c | is in this room by his record (+84). With 1 to 4 in the three highest bits of the second word: this room is loaded in place 0 to 3, nobody is asked about |
| d | which plan for the day a person has: number in record +7c, with bit 31 of the second word +7e, the plan of the day before |
| e | is there, has its model and is not hidden (and, for the person himself, not a copy, bit 6 of +331 of the record is clear) |
| f | how the last fight went (37fb6c, hex): 100 won, 200 lost, 300 a third end that the order for the fight names, 400 the player's own fighter is defeated. With a number in the low byte also by which rule. Bit 8000 = by fleeing; without it in the question fleeing is not looked at, 8000 alone = fled, however it ended |
| 10 | how many of an item somebody has (0 = how many places are taken in both lists of things, not the sum of pieces) |
| 11 | a wall lies between two people, or (bit 31 of the second word) between one and a point so many units away (low half) in a direction (bits 16-30, degrees from where he looks) |
| 12 | height of an actor over the ground (above 0 = over it), with bit 28 of the first word that of a place |
| 13 | how many hits of the present attack a fighter has landed; those that were guarded count too unless bit 28 of the first word is set. Only in a fight |

Bits 29-30 of the first word compare: 0 equal, 2 at least, 3 greater (1 never holds); with bit 7 of the kind unequal, less, at most. Both sides are whole numbers of 32 bits with sign. Of flags read as a number the first flag is the lowest bit. Bit 31: the second word is a variable, not a number.

## `14 set`

First word: bits 0-2 what to do (`=` `+` `-` `*` `/` rest, and, or), bits 4-7 kind of the target, 8-11 kind of the value. Dividing by 0 gives 0. All in whole numbers.

| kind | word |
|---|---|
| 0 | flags: number, bits 16-23 how many more |
| 1 | variable |
| 2 | value of an actor: actor, top byte which |
| 3 | value of the game: 0 the wide picture is on (4,969 uses), 1 picture mode, 2 always 131 (hex), 3 sound output, 4 play time, 5 the fight began with a surprise, 6 people in the party, 7 to a sticks of the pad (left across, left up and down, right the same), b 30 pictures a second, c number of the running program, d the room is being changed or it is night. 0, 1 and b can be set |
| 4 | value of an item, only to read; top byte: 0 its kind (1 weapon, 2 armour), 1 bit 3 of +16, 2 it can be used now, 3 bit 7 of +15, 4 it is a thing of the story, 5 sort of weapon (-1 = no weapon), 6 the number itself |
| 5 | place: top byte 0-3 = x, y, z, w |
| f | a plain number |

### Values of an actor

75 functions, table at **37f460** (12 bytes each), one for reading and writing. 63 of the numbers occur. Only to read, writing does nothing: c, e, 16-1a, 1f-21, 24-2c, 32-37, 39, 3b-3e, 40-43, 45-47, 4a. 1, 3 and 7 are read with the bonus and set without it; 1 cannot be set in a fight. f and 10, set from 0 to something that is not 0, become one more than asked, at most ff. 44 can only rise. Outside a fight 32 is the leader and 36 is 1. "Fight" = only answered in a fight:

| number | | number | |
|---|---|---|---|
| 0, 1 | HP, highest HP | 24-2a | what lies under the actor: ground, events, camera area ([walking.md](walking.md)) |
| 3, 7 | EVA, LUK | 2b | how many things |
| 6 | money | 2c | is he in a hurry (then his script plays the motions at speed 2); asked 793 times, but no code sets the bit (+332 bit 7), so always 0 |
| 9, d | affection, -1000 to 1000; d: a friend now, can be called into the party (1961 uses). That he was won over once is value 48 | 2d-31 | five numbers free for scripts |
| f, 10 | how often he was spoken to (record +88), how often he was kicked (+89) | 32 | target in a fight |
| 11 | what he is doing now (record +8a); his talk scripts choose the text by it | 3c | he bumped into the leader (or the leader into him) since the last round |
| 12, 1d | how far his own story is (record +8d), bits of the scripts (+8e): bit 0 spoken to or kicked once, bit 7 (128) beaten by Jack in a duel | 3d | percent of the route |
| 19 | room | 3f | volty gauge |
| 1a | number and copy | 43, 44 | level, experience |
| 1f | motion | 45 | frame of the motion |
| 2 | how high the highest HP can go | 34, 35 | motion that waits next in line (0 = none), its kind |
| 8 | way walked; setting it always means 0 | 33, 36 | fight: time the big spell must be prepared in all (1/60 s), its level |
| a, b | fight: hits taken, guarded and unguarded | 37 | fight: the fighter itself; for helpers and missiles whose they are |
| c | ailment, in a fight the fighter's | 38 | 1 = a woman (bit 0 of record +1c) |
| e | number of the piece of ground he stands on | 39, 42 | fight: item he is using; first thing stolen |
| 13, 14 | second amount like money (record +6c), group (+61); no script uses them | 3a | row of the throw values of his figure, 0 = cannot be thrown |
| 16, 17 | weapon and armour in use, 0 = none | 3b, 3e | fight: lies because a script threw him down; variant of the creature (which of those with this number) |
| 18 | the word +c of the actor, bits: 0 he is being thrown, 1 still turning, 2 the foot of his kick is there, 3 and 4 nobody can talk to him or kick him, 7 moved this round. Scripts mostly ask 19h (0, 3, 4: he is busy, 2,628 times) or 4 (kicked against, 1,273 times) | 40, 41 | kind of model; 1 = not in the list of the scene (command `39`) |
| 20 | kind of the motion | 46, 47 | fight: his lasting order; the link running at his leader |
| 21 | percent of the present part of his day that is over | 48 | 1 = was won over once, stays when he leaves (record +1d, bits 3-4) |
| 22, 23 | his flag in the groups of creatures (there or not); the counts of talks and kicks begin at 0 again every night (record +332 bit 6) | 4a | a save was loaded and he has got no new plan or value 11 since (record +8 bit 6) |

Values 1b, 1c and 1e are bytes of their own too (record +8b, +8c, +8f); no script was found that uses the first two. **1e is how the last duel with this person ended: 0 Jack lost, 1 he did not.** Scene 805 script 1 runs after the fight, sets it by "last fight was 200" on the person in V65 and starts that person's script 299, which chooses sound and text by it; a few kick scripts refuse another duel while it is 1. All these places count from the start of the record in memory; in its saved part they are +7c to +83.

## Waits (`03`)

First word: low half kind, high half which. Bits 6-7 of the command: 0 stands still, 1 noted but does not hold up, 2 only asks (answer in 44d), 3 no longer waits.

| kind | for |
|---|---|
| 1 | time in 1/60 seconds, a float. Counts with the step at 37f330, so it is right at any picture rate. At the start of each later turn of the script the step is taken off first; at 0 or below the wait is over and the script goes on in the same picture. With a step of 1 a wait of 4 goes on four pictures later |
| 2 | loading, a bit for each thing |
| 3 | fade: 0 until it is over, 1 only until the old picture is caught |
| 4 | message: 0 until it is closed, n until the text comes to a mark (text command 6) with number n or higher, or is closed |
| 5 | camera: 1 its movement, 2 swinging of the camera, 4 swinging of the target |
| 6 | an actor: 1 motion (one that repeats without end does not hold up), 2 route or any other movement (glide of `30`, swing, throw, push), 4 and 8 **until he has finished turning** (less than 1 degree left; both the same test, not the model), 10h fade of the opacity, 20h of the colour, 40h of the size, 80h particles of the model gone, 100h blending of motions |
| 7 | another script |
| 8 | vibration |
| 9 | change of room; 1 the night is over. No script waits this way, `44` and `c5` set the wait themselves |
| a | a part of the room: 1 its motion; 2, 4, 8 a fade of opacity, colour, size anywhere in the room; 10h its particles |
| b | film: 0 it is over, 1 it has begun, 2 a picture is reached |
| c | sprites |
| d | music |

## Fights

`16` begins the description of a fight, `17` adds one fighter each, of either side, `0a` with 2 starts it (662 uses). With 1 it goes back to the field, at the end of a fight. The whole way: [fight-course.md](fight-course.md). When it worked flags 0 and 63 are set; when it was refused flag 0 is cleared and flag 63 stays as it was.

## Used and not used

- Never on the disc: 0e, 1f, 2c, 2e, 38, 49, 80, 81, 88, a1, c2, c6, ff.
- d2, d3, d4, 7a and 4b look unused when only the rooms are searched. They stand in the scripts of the big spells.
- 295 different scripts have commands behind their end that nothing jumps to (1,922 commands).

## Changing one

Numbers, flags, and texts can be changed in place. When words are added, three things move: the jumps of `02` over that spot, the table of labels, word 2.
This follows from the format; a changed script has not been tried in the game yet.
