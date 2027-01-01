# How fighters decide: the battle scripts

Everybody the computer leads in a fight, enemy or companion, follows a small program from the disc. When in the round the scripts run, and that one fighter is done completely before the next: [fight-course.md](fight-course.md), "One round, in order of calls". This page is its format, complete:

**all 1,401 scripts on the disc can be read with it, without an unknown instruction.** Most are copies in other bundles: only 109 are different (215,204 instructions), and no byte of them is left over.

    python tools/py/battlescript.py FILE            # FILE: kods/NNNN/..._1bcb.bin, or a memory image
    python tools/py/battlescript.py FILE 0 -list

Changing a number in such a file changes how an enemy fights; nothing in the program has to be touched for it.

## Who leads a fighter

`Fighter_SetPart` (203a4650) gives a fighter its parts. The number says which part and which kind:

| number | part | kinds |
|---|---|---|
| 1xx | brain, +28 | 101 the pad, 102 a script, 103 flees, 104 a member of a link |
| 2xx | figure, +40 | 201; [fighter-parts.md](fighter-parts.md) |
| 3xx | mind, +58 | [fighter.md](fighter.md) |
| 4xx | body, +70 | 401 fighters, 402 missiles; [fighter.md](fighter.md) |
| 5xx | movement, +88 | 501 walks, 502 flies; [fighter-parts.md](fighter-parts.md) |
| 6xx | touch, +a0 | 601 fighters, 602 missiles; [fighter-parts.md](fighter-parts.md) |

A person can have several scripts (`other_script`); 1 is the usual one. The number comes from the fight order (fighter +a). 0: script 0 of the person is loaded first, one that only chooses; its block at +10 names the real one with `other_script`, and if it names none the fighter has no script. If the person has no script 0, script 1 is taken. -2 is none, and so is any other number whose file is missing: such a fighter only gets up when it lies.

An order of its leader does not stop the script: the block at +20 runs when it is this fighter's turn next (still in the same picture when the giver stands before him in the list of actors), and the script itself carries the order out (`order_of`, `mode_for_order`, and `order_done` when it is finished). The script stands still only while something forbids it to act: a link that is being carried out, a message of a motion's script (command `d6`), or the moment in which the fighter is revived. Then the fighter only gets up when it lies. When the first of these comes or the last one goes, the script begins anew without a target. With 0 HP the script does not run at all, although the fighter stays in the fight until he is removed.

## The file

Words of 4 bytes; places are counted from the start of the file, 0 = no such block.

| | |
|---|---|
| +0 | "1bcb" |
| +4 | version, 116 (hexadecimal) in the upper three bytes. The word behind it, +8, has marks: bit 0 = a script that only chooses another one, bit 1 = 8 bytes stand before every instruction and are passed over |
| +a | number of modes, 16 bits |
| +10 | every picture, last of all |
| +14, +18 | on (re)start; once, right after loading |
| +1c | when its target is lost, was changed by somebody else or cannot be fought now (lying, holding somebody); after the block it has no target |
| +20 | when the order of its leader changed; event0 = the new order, 0 = none |
| +24 | when it changed to its other set of motions |
| +28 | every picture while it is lying, but not after `throw_self_down`; event0 = how long, in 1/60 seconds |
| +2c | not used by the program |
| +30 | when it was hit; for the leader of a link also when another member was hit (then event1 and event2 are those of the member's hit, event0 and event4 stay those of its own last one); event0 damage, event1 by whom, event2 kind (as `last_hit_taken`), event3 time since (0), event4 how many hits it has taken |
| +34, +38 | asked by `choose_command` and `choose_link` |
| +40 | the modes, 16 bytes each: number of states (upper half), their place, block on entry, block every picture |

A state has 20 bytes: number of steps (upper half), place of the list of steps, block on entry, every picture, on leaving. After `start_again` the mode that was left is remembered: its block on entry does not run when the script comes into it again, also not on later returns, until the script is interrupted (next lines) or another mode is left with `start_again`. Entering a mode whose block on entry is due also forgets all watches and the level of the big spell. A step is one block, run every picture. `start_again` and a watch that starts again keep the timer, its own twelve variables (those of the mode are cleared), the target and the one remembered; an attack that is running goes on. `start_again` also ends walk and turning; a watch that starts again does NOT, he walks on. Both take the guard down (three pictures later) and set the chance to go on to 0. When the script is interrupted (state 0, holding somebody, forbidden to act) more is lost: the remembered one, the watches, the level of the spell, the clocks since the last hits, the guard at once (not after three pictures) and, except while holding, the target. An impossible argument is a fault. The instruction does nothing or takes a substitute, the blocks of this picture still run to their end, then the script is thrown away for good, and the fighter from then on only gets up again when it lies. Faults are also: asking `distance`, `doing`, `ask`, `last_hit_taken`, `last_hit_done`, `get_target`, `get_leader`, `place_of`, `facing_of`, `side_of`, `direction`, `angle_front`, `angle_back`, `order_of`, `heal_percent`, `cure` about nobody (`is_same` and `is_same_side` only say 0); `distance`, `direction`, `angle_front`, `angle_back` to itself; `last_hit_taken` of somebody who was never hit; `add`, `sub`, `mul`, `div` on a variable that holds single bits; a number too large in `counter` or `story_flag`; `walk_to` nobody; dividing by 0; reading a variable that was never set in a sum or comparison; `shared` before `shared_table`.
Every picture (`BattleScript_Update`, 3d70d0) the events come first, then what is due on entry, then step, state, mode and the whole.

Exactly, once a picture:

1. While it holds somebody or its state is 0 (`Fighter_State`) everything is dropped, the script begins anew later, and nothing else happens; only while holding it keeps target and action. The timer stands still in such a picture; the clocks since the last hits and since the last command are set to "never", and a hit from this time is not reported later.
2. The watches, then the events in this order: hit, lying, target lost, order changed, other set of motions (event0 = 1). Each that is due runs, also when one before it has chosen another state.
3. "On (re)start" if it begins anew. If that chose no state, it is in mode 0, state 0, step 0.
4. The mode's block on entry if the mode is new, the state's block on entry if the state is new, the step, the state's block, the mode's block. Mode, state and step are looked up once, before the first of these. `state` ends the row: when it was used in this picture (in an event, too), the first of "mode on entry", "state on entry" and "step" that has a block still runs, and what stands behind it does not: a block on entry or a step waits for the next picture, the blocks of state and mode are left out. (After "on (re)start" everything runs.) Used in the state's own block it still lets the mode's block run. `step` and `next_step` end nothing; the new step runs in the next picture.
5. The block for the whole script, always, also after a `state`.
6. Then the wait, the timer and the clocks since the last hits move on by the step; the delay for taking down the guard (+40, 3) counts pictures, 1 each, whatever the step. So a timer set to 30 in this picture is 28 in the next.

## Instructions

A word: number (16 bits), how many words follow (7 bits; the 8th says that another word with more marks follows), marks. Two marks for each argument that can be a constant or a variable: 1 = a constant, 2 = with a fraction. They are counted over these arguments only, from bit 0 up: a word that is always a number as it stands (the place of `jump_if`, the first mode of `state_by`) or always a variable (the goal of `set` to `or`, goal and left side of `compare`) has no marks. So in all of these the value has bits 0 and 1, in `state_by` the state has bits 2 and 3. The extra word brings bits 8 to 23. In `state`,
`step`, `random` and the place of `jump_if` the numbers stand there as they are.

A variable is a word, too: kind, number, bit (ff = the whole); in `compare` the last byte is the comparison. Each variable also knows whether it holds a whole number or a fraction. `set` takes the kind of the value; `add`, `sub`, `mul`, `div` stay whole only when both sides are whole (`div` then drops the rest), else the variable becomes a fraction; `and`, `or` cut both and give a whole number. An instruction that needs a whole number cuts a fraction. Variables "own" and "state" begin as whole 0, the timer is a fraction after the first picture. Event, r and kept exist once for all scripts, so nothing in them lasts until the next picture.

| kind | | |
|---|---|---|
| 0 | own | 12, kept as long as the script runs |
| 1 | state | 8, cleared with another mode; used to hand something to a state |
| 2 | timer | counts down by itself in 1/60 seconds, so 2 each picture of a fight, and on below 0; only number 0 does; stands still during a wait |
| 3 | shared | 8, of the table chosen with `shared_table`, one for each side; only two tables can exist in one fight |
| 4 | event | what an event brings, and free for use |
| 5 | r | answers of the instructions |
| 6 | kept | for sums and comparisons; When one bit of a variable is set or compared, the variable becomes a third kind, a row of bits, and sums with it are a fault from then on. `and` and `or` on a single bit go wrong in the original (docs/original-bugs.md); on whole variables they are right. |

Whom: a person as number (copy * 10000 + person, hexadecimal), or 0 the fighter of the party's leader, -1 nobody, -2 itself, -3 its target, -4 the one of `remember`, -5 another leader of its own side (the first in the list; nobody if there is none).

| | name | |
|---|---|---|
| 0000 | `end` | The block is over. |
| 0001 | `start_again` | Leaves the state and ends its walk and its turning (an attack that runs goes on); then "on (re)start" runs: in the same picture when this stands in an event block, else in the next one (the blocks of the old state and mode that are still due run before). |
| 0002 | `next_step` | The next step of this state, from the next picture on. |
| 0003 | `step` | (n) Goes to step n. |
| 0004 | `state` | (mode.state) Another state, step 0. One word: mode in the LOWER half, state in the upper half. The block "on leaving" of the old state runs at once, inside this instruction, and the guard is taken down. The variables "state" are cleared when the mode changes. |
| 0005 | `state_by` | (mode, + value . value) The same with numbers worked out: mode = first word + first value, state = second value. Below 0 becomes 0, too large becomes the last mode or state there is, but both are also a fault, so the script is thrown away at the end of this picture. |
| 0006 | `random` | (from, to) r0 = a random number, "to" not included. |
| 0007 | `counter` | (n) r0 = one of the 256 counters of the saved game. |
| 0008 | `story_flag` | (n) r0 = a story flag. |
| 0009 | `fight_number` | r0 = number of the scene of the fight (37fb6e, 1 in nearly all). |
| 000a | `fight_time` | Time of the fight: r0 in 1/60 seconds, r1 hours, r2 minutes, r3 seconds; each is the WHOLE time in that unit, not the rest (90 seconds = r2 1, r3 90). |
| 000b | `state_time` | The same since the script began. |
| 000c | `clock` | The clock of the game: r0 day, r1 hour, r2 minute, r3 second. |
| 000d | `other_script` | (n) Only for a chooser file (bit 0 of +8): which script of this person is loaded. In an ordinary script it only ends the block. No script on the disc uses it. |
| 000e | `is_at` | (mode, state, step) r0 = whether it is there now; ffff = any, for state and step only, not for the mode. |
| 000f | `wait` | (1/60 seconds) The block itself goes on at once. For so long, by the marks of the word >> 2: 1 = no step and no "on entry" of a state, 2 = no start, mode, state or "every picture", events still come, 3 = no events either (hit, lying, target lost, order changed, other set of motions); the watches go on even then. 0 ends it. Not used on the disc. |
| 0010 | `keep_event` | Meant to put the events aside, but steps in 12 bytes through entries of 28 (a fault of the game): only event0 and event3 whole. |
| 0011 | `recall_event` | Brings back event0 and event3; of event1 only the lowest byte of the value, of event2 only the mark "is a float". |
| 0012 | `shared_table` | (n) Uses table n which all of its side share. |
| 0013 | `which_attack` | (sort) Chooses nothing: r0 = the sort itself, for 200 and 201 the sort that fits (102 or 105); r1 = 0 if there is none (looked at only for 200 and 201, or without a set of attacks). |
| 0014 | `mode_for_order` | (order) Which mode belongs to an order of the leader: r0 = 3 for order 1, 1 for 2, 2 for 3, 4 for 4, 5 for 5, 6 for 6, 7 for 8; 0 for none, 7 and 9; -1 for all from 10 (decimal) on. The scripts ask `order_of` itself first and, when r0 is above 0, go to mode r0 - 1, state 0. |
| 0015 | `choose_command` | Runs the block "which command to give"; r0 = whether one is being given. |
| 0016 | `choose_link` | Runs the block "which link"; r0 = whether there is a link now. |
| 1000 | `set` | Variable = value. One bit of a variable can be set, too. |
| 1001 | `add` | Variable += value. |
| 1002 | `sub` | Variable -= value. |
| 1003 | `mul` | Variable *= value. |
| 1004 | `div` | Variable /= value. |
| 1005 | `and` | Variable &= value. |
| 1006 | `or` | Variable \|= value. |
| 1007 | `compare` | (goal, variable, value) Goal = 1 or 0: is "variable OP value" true? Three words: the goal, whose last byte is OP (0 ==, 1 !=, 2 <=, 3 <, 4 >=, 5 >), then the left side, always a variable, then the right side. Goal and left side can be different variables. If one side has a fraction, both are compared as fractions; the goal becomes a whole number. |
| 1008 | `set_point` | (x, y, z) The point for walk_to_point. |
| 1009 | `jump_if` | (where, value) Jumps when the value is not 0; "not" turns it round. "where" is a place in the file. Marks: bits 0 and 1 belong to the value, bit 2 is "not". |
| 100a | `abs` | (value) r0 = without its sign. |
| 100b | `angle_between` | (a, b) In degrees: r0 without, r1 with sign. |
| 2000 | `stop` | Ends the way that was prepared, its walk and its turning. An attack that runs goes on. |
| 2001 | `walk_to` | (way of walking 0-4, speed, angle, whom, bits) Walks to somebody. The way of walking is only checked and kept (+58), nothing reads it. Bits, for all four kinds of walking: 1 goes round other fighters, 2 round walls, 8 only round enemies (set by itself for members of a link). |
| 2002 | `walk_to_point` | (way, speed, angle, place of the room or 0 = the point, bits) Walks to a place. |
| 2003 | `walk_way` | (way, speed, bits) Walks along the way that was prepared. |
| 2004 | `walk_forward` | (way, speed, angle, bits) Walks in a direction of the room. |
| 2005 | `attack` | (attack or sort, a number that is only checked) Attacks its target. r0 = 1 when it began. |
| 2006 | `turn_to` | (degrees, whom) Turns to somebody, with nobody to an angle. |
| 2007 | `rest` | Ends its walk and its turning and rests, if the motion at hand allows it: motion 20 (decimal), which changes to its other set of motions. |
| 2008 | `get_up` | Gets up when it is lying. |
| 2009 | `act114` | Ends its walk and its turning and begins to dodge (motion 10 decimal, hits pass through); does nothing while it attacks or uses a thing. |
| 200a | `throw_self_down` | (0 = backwards) Lets itself fall down. |
| 200b | `set_target` | (whom) Takes somebody as target if one can fight that one; r0 = 1 if so. With -1 (nobody) the target is dropped, r0 = 1 too. Somebody whom one cannot fight leaves the old target as it is, r0 = 0. A confused fighter gets somebody at random. While one of its watches with "start again" holds, an enemy whose script marks a time (2028) is taken instead. |
| 200c | `get_target` | (whom) r0 = the target of that fighter, -1 = none. |
| 200d | `remember` | (whom) Keeps somebody for "remembered". When that one leaves the fight, a random living fighter of HIS side takes the place, nobody if there is none (not for missiles and helpers). |
| 200e | `get_leader` | (whom) r0 = the one whom that fighter's own script remembers (set by 200d), -1 = nobody or no script. Not a leader, whatever the name says. |
| 200f | `guard` | (1 or 0) Guards from now on or stops; stopping takes three pictures. |
| 2010 | `is_guarding` | r0 = whether it wants to guard. |
| 2011 | `nothing` | Does nothing. |
| 2012 | `nothing` | Does nothing. |
| 2013 | `place_of` | (whom, distance, angle) The point = where that one stands, or a place so far from it; the angle is a direction of the room, not of its look. |
| 2014 | `facing_of` | (whom) r0 = where it looks, in degrees. |
| 2015 | `doing` | (whom) r0 = what it is doing (below), r1 = which of its two sets of motions is in use (0 or 1; turns over with each rest, motion 20 decimal), r2 = could begin an attack (0 while it prepares a big spell). |
| 2016 | `ask` | (question, whom) r0 (and r1) = the answer, see below. |
| 2017 | `ask_average` | (question) The average of the answers of all in the list of the last search. |
| 2018 | `side_of` | (whom) r0 = side, r1 = leads a group, r2 = how many are on that side, r4 = the first leader in the list of all fighters, not always its own. r3 is not touched. |
| 2019 | `last_hit_done` | (whom) Its last attack: r0 damage (-1 = none), r1 on whom (-1 = met nobody), r2 kind (as below, 0 = met nobody), r3 time since it began in 1/60 seconds, r4 how many attacks so far. |
| 201a | `last_hit_taken` | (whom) The last hit it took: r0 damage, r1 by whom, r2 kind (1 guarded, 2 its guard was broken, 3 hit, 4 thrown or knocked down, 5 defeated), r3 time since then in 1/60 seconds, r4 how many hits it has taken so far. |
| 201b | `distance` | (whom) r0 = distance between the two bodies: from middle to middle on the ground, less half of each body. |
| 201c | `direction` | (whom) r0 = in which direction it stands, degrees. |
| 201d | `angle_front` | (whom) How far it would have to turn to look at it: r0 without, r1 with sign. |
| 201e | `angle_back` | (whom) The same for its back. |
| 201f | `search` | (kind and bits, a, b) Makes or narrows a list of fighters; r0 to r15 = the first of them, -1 = no more. See below. |
| 2020 | `order_of` | (whom) r0 = the order it has from its leader, r1 = whom that is about. |
| 2021 | `give_command` | (command, on whom, against whom) Gives a command (docs/effects.md); only leaders. r0 = 1 when it began. |
| 2022 | `order_done` | (command) That order is carried out. |
| 2023 | `link` | (0 to 10) Which link it wants, 0 ends the one that runs; only leaders, in the block "which link". |
| 2024 | `fly_height` | (height) How high it flies; no effect on those who walk. |
| 2025 | `move19` | (value) Kept in the movement at +7c, where nothing reads it. |
| 2026 | `watch` | (what, then, a, b) Watches for something by itself, up to four things: 1 was hit from behind (a = how many degrees wide the part behind it is), 2 was hit by an enemy who stands within a, with at least b enemies within a, 3 so many of its side fell, 4 an enemy whose script marked a time (2028). What = 0 forgets all watches; a fifth is not taken. "Start again" acts once, and again only after a picture in which no such watch held. Then: 0 nothing, 1 confuses itself and 2 binds itself, both only at 30 percent HP or less, 3 start again. On the disc: 48 of the 109 different scripts start 4, 15 start 2 (500, 3), none starts 1 or 3. 1 and 2 never come true in the original (docs/original-bugs.md). |
| 2027 | `watch_result` | (what) r0 = it is so now, r1 = it was so once. |
| 2028 | `mark_time` | Notes the time while it is called again and again. |
| 2029 | `chance_to_go_on` | (percent) Chance to follow up the hit with the next attack: rolled when the motion of the attack says that the next blow may follow (order 3 of command `a0`), whether the blow has met anybody or not, a random number 0 to 99 below it = yes. A smaller number does not lower one already given; `attack`, `start_again` and a roll that says yes set it to 0, a roll that says no leaves it. |
| 202a | `spell_level` | (0 to 3) Which big spell; 0 = any it can. |
| 202b | `heal_percent` | (percent, whom) Gives HP in percent of the most. |
| 202c | `near_enough` | (distance) How close counts as arrived when it walks to somebody or to a point; 50 for every fighter once his battle script is loaded, 0 for members of a link: see fighter-parts.md, "Up to somebody and the blow". |
| 202d | `cure` | (whom) Heals its ailment. |
| 3000 | `way_point` | (n) The point = place n of the room; r0 = its direction. |
| 3001 | `free_place` | r0 = whether its body has room at the point; the way there is not looked at. |
| 3002 | `room` | r0 = number of the room. |
| 3003 | `nearest_edge` | r0 = distance of the nearest wall or edge, less half its own body (2147483648 = there is none), r1 = its direction. |
| e000 | `nothing` | Does nothing. |
| e001 | `is_same` | (whom, whom) r0 = both are the same. |
| e002 | `is_same_side` | (whom, whom) r0 = both are on one side. |

Sorts of attacks (`attack`, `which_attack`): `attack` first ends its walk and its turning, also when no attack fits then (r0 = 0). Without a target it is no fault: the attack begins at once where the fighter stands, r0 = 1. r0 = 0 when he cannot attack now (flinches, lies, dodges, uses an item, an attack is already planned, an ailment forbids it, the motion is missing). r0 = 1 comes at once, when the plan is made: walking up to the target and turning to it is done by the mind afterwards, `doing` says 6 meanwhile. 100 a blow, 101 a shot, 102 help, 103 an attack of kind 4, 5 or a (hexadecimal, +a of the attack), 104 a miracle that attacks (kind 6), 105 a miracle that helps (kind 7) (102 and 105 asked for directly go by the ailment noted at the last 200 or 201, none noted = a move that gives HP; when none fits, the number 102 or 105 itself is handed on as the attack), 106 asks for the volty blast, 107 thrown out of its guard, 108 a blow or a shot, 200 what helps the remembered one (102 or 105), 201 what heals (102 or 105); below 100 the attack itself. Several that fit: one at random; but of help (102, 105, 200, 201) the first that fits in the list of its moves, and only when somebody is remembered, else it is a fault of the script and nothing happens. 104 and 105 are left out for 210/60 second after a miracle. 200 when the remembered one has no ailment does nothing, r0 = 0. But 200 when none of its moves cures that ailment, and 201 when none heals, is a fault, in `which_attack` too: the script is thrown away. So ask questions 12 to 15 first. Which moves are in the list: only attacks numbered 25 to 34 in the fighter's set of attacks, and 14, the big spell (decimal); kinds 2, 8 and 9 never, and none that stands in its combo behind the first blow. Behind an attack with effect 83 (53 hexadecimal, he grabs the target) the next one of the set of attacks is passed over too. During a combo 100, 101 and 108 go on with it.

What `doing` says: 0 lying or standing up, 1 standing, walking or hurting from blaze, 2 guarding, 3 dodging, 4 flying or falling, 5 its guard was broken (motion 9), 6 attacking (also walking up to it, and letting a big spell go), 7 preparing a big spell (also walking up), 8 changing its set of motions (rest), 9 flinching, defeated or using an item.

### Search

Lower 16 bits: what is done. 10000 goes on with the list at hand (otherwise everybody one can fight), 20000 turns it round, 40000 seen from event0, 80000 also those one cannot fight now. A new list holds both sides and the asker itself: ready, may be aimed at, not lying and not holding somebody (80000: these two as well). Somebody already beaten is not found any more, but who has him as target keeps him until he lies or is gone; only then the block at +1c runs. It is narrowed or sorted by one kind only, so "the nearest enemy" takes two instructions: 15, then 10000 + 0. With 20000 a kind that narrows keeps the others (not kinds 16 and 20, which ignore it), one that sorts sorts the other way. The list is one for all scripts.

| | |
|---|---|
| 0, 6 | nearest first |
| 1 | lowest HP in percent first |
| 2 | those with ailments (bits in a), worst first |
| 3 | mixed |
| 4 | highest defence first |
| 5 | by person number |
| 7 | lowest HP first |
| 10 | person a, copy b |
| 11 | those who aim at it |
| 13, 14 | its own side without itself; with itself |
| 15 | **the enemies** |
| 16 | those the fewest are aiming at |
| 17 | those with order a |
| 18 | without ailments that stop them |
| 19 | those who watch for a |
| 20 | those who can help the one it is seen from |
| 21 | the one the player leads |
| 22 | those in the direction a (degrees, counted from where he looks), b degrees wide |
| 23 | those in a link |
| 24 | those whose figure has the kind of model a (byte +8 of the actor) |

### Questions of `ask`

| | |
|---|---|
| 0 | HP in percent |
| 1 | person, copy |
| 2 | its ailment as a bit |
| 3, 4 | gauge in percent, 0 when no volty blast may begin (his set of motions has none, or an enemy's 300/60 s after the full gauge still run; ailment 2; in a link); gauge |
| 5 | what its attack at hand has done so far: 0 met nobody, else the kind as in `last_hit_taken`; 0 too when it is not attacking, and while an attack that `chance_to_go_on` let follow has not yet met anybody unguarded. Whoever has no notes about moves (missiles) answers 0 to every question |
| 6, 7, 10 | its moves: 6 = 0 only blows, 1 only shots (a miracle that attacks counts as one), 2 both, 3 neither; 7 = 1 when it has one of sort 103; 10 = 1 when it has one of sort 104 that it may use now |
| 12 to 15 | 12 = has a move that heals; 13 = ailments its moves can cure, bit n - 1 for ailment n; 14, 15 = the same two, only moves that can be used on others (the player's own fighter: always all). For 210/60 second after a miracle those of sort 105 do not count |
| 8, 9 | can give a command; can make a link |
| 11 | may guard |
| 17 | how long it has been lying, in 1/60 seconds (method 51 of the mind) |
| 18 | is walking |
| 19 | 1 when it is more than 10 away from the height it should have, else 0 |
| 20 | time since the asker's own block "which command to give" last ran (1/60 seconds), whether or not a command was given; 7fffffff = never. "Whom" is not looked at |
| 21 | how many attacks of the combo it has made |
| 22 to 24 | percent for the script's own dice; when he leads a link the hits of all members are added up (a member that does not lead gets only its own). The percentages are the usual ones, the file of attacks of a person can bring others. 22 by the hits just taken in a row (1 to 4: 40 60 70 80), 0 when it cannot guard; 23 by the same (60 40 30 20); 24 by the hits just guarded in a row (1 to 5: 20 70 80 90 95) |
| 25, 27, 28 | is giving a command; the link it leads (0 = leads none); time of that link |
| 26 | its place in the room as the order of the fight gave it (+8 of the fighter: 96 to 99 the party, from a0 on enemies, hexadecimal). Also there: 16 = special, only for three persons: 9f prepares the way for walk_way, 3ed answers 1 when the player's bag can take one more of thing 361 (hexadecimal), 441 (the Archdemon) answers 1 once half his HP are gone: script 3 of his set 20 waits until they are below 51 percent and then lays motion 3 over his motions for good, in place of number 2, and the question looks at that number (+310 of the motion player); 29 = direction in degrees away from the places of the other link members, -1 = none |

## Instructions nobody uses

Counted over the 109 different scripts of the disc (215,204 instructions, 2,970 of them never reached). These 26 work in the program but no script has them, so a port or a tool for mods can leave them for last:

0007 `counter`, 0008 `story_flag`, 0009 `fight_number`, 000b `state_time`, 000c `clock`, 000d `other_script`, 000e `is_at`, 000f `wait`, 0010 `keep_event`, 0011 `recall_event`, 1004 `div`, 1008 `set_point`, 100a `abs`, 2007 `rest`, 200e `get_leader`, 2010 `is_guarding`, 2011 and 2012 `nothing`, 2013 `place_of`, 2019 `last_hit_done`, 201c `direction`, 201e `angle_back`, 2025 `move19`, 202a `spell_level`, 3002 `room`, e000 `nothing`. Six more stand in one script alone, the second of person 1127 (file 1638): 100b, 2014, 202b, 202d, 3000, 3001.

`state` and `state_by` were counted together.

All questions, searches, sorts, watches and orders with their uses, also those with 0: [fight-forms.csv](fight-forms.csv), made by `tools/py/fightforms.py`. `-where "battle question 16" ISO` shows every place.

## An example

From one of the two scripts in the saved fight `evc7` (b278f0), the choice in state 0.0, written shorter:

    nearest enemy closer than 400:   10 % wait up to 2 seconds, 70 % take it as target and attack, 20 % use a help if it has one
    400 to 800:                      30 % wait, 50 % attack, 20 % use a help if it has one
    in every state: when just hit, not guarded, by somebody of another side: with 90 % turn on the one who hit
