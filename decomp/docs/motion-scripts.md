# Scripts of motions

Nearly every motion of the fights has a small script beside it. It says at what moment of the motion something happens: a blow begins, a sound plays, a spell leaves the hand, the next attack may follow. In the packs of motions the entry 2n is the motion n ([motions.md](motions.md)) and 2n + 1 its script, written like every story script ([story-scripts.md](story-scripts.md)).

    python tools/py/attacktimes.py ISO 1            # every attack of person 1 (Jack) with its times
    python tools/py/attacktimes.py ISO all -csv     # everybody: docs/attack-times.csv
    python tools/py/storyscript.py FILE                    # the whole script of a motion

The files of the people hold 11,154 with times (421 files), copies counted; 1,806 of them are different. All can be read.

## Time

`label 3.t` stands for the time t of the motion, 1/60 seconds. Commands behind it are done when the motion gets there. A time below zero (-999 in most) means "at the very start". `label 7` is the end: what stands behind it is done when the motion is left, whether it ran to its end, was broken off or is started anew by an order, so everything that was switched on is switched off there. It is done before the first command of the next motion, and not between two rounds of a motion that repeats. When a motion starts in the middle, or begins a new round, only the last label at or before the new time is done, all earlier ones are left out (`Player_Rewind`); so with a label 0 in the script, what stands behind -999 is not done again in later rounds.

The time is that of the motion, not of the clock. A motion played at half speed hits after twice the time. A label is done in the round in which the time reaches or passes it (time before < label <= time now), so at 30 pictures a label 7 comes at the time 8; none is left out, however large the step. Labels are done before the bones of this round are set. Half speed is what paralysis does to a fighter, and being held in a grab (`Motion_SpeedOf`, 20391a10); only motion 16 (decimal, the fall) keeps its full speed.

## Which motion is what

A person's motions are numbered in blocks of 50; a second block holds a second set of the same (Jack's volty blow is attack 10, the first of the second block).

| number | motion |
|---|---|
| 3 | one half of the walk; 4 is the other half, 2 the first step, 5 and 6 the last step (sure) |
| 5, 6 | the last step of walking. Flinching has the same numbers, but in another set of motions, the one in place 3 of the player; only an order of a battle script begins it, never a hit |
| 8 | guarding |
| 9, 21, 23 | 9: its guard was broken by a hit; 21: hurts from blaze; 23: thrown out of its guard |
| 1, 10, 13, 15, 20 | 1 stands; 10 dodges; 13 prepares a big spell or miracle; 15 uses a thing; 20 rests |
| 14 | the big spell |
| 16, 17 | falls down, lies (sure); for 16 to 18 and 24 the block says to which side it falls |
| 18 | standing up |
| 19 | falls, defeated |
| 24 | flies through the air; also the usual motion of whoever is struck by a hit he did not guard ([damage.md](damage.md)) |
| 25-34 | the attacks 0 to 9 of the menu |

## What only these scripts do

Command `a0`, by its low six bits; the number behind it is how many motions have it.

| order | what it does | motions |
|---|---|---|
| 0b n | the blow n begins. n is `HitDisc.index`: strength, element, how far it throws come from that entry of the attack. From now on the striking parts of the figure hit whoever they touch, once each. For the player this also opens the window for the next attack | 665 |
| 0b ff | the blow ends; the next one can hit the same people again | |
| 0b n with bit 26 (decimal) | no blow in the air: one certain target is hit at once, whom the command names when bit 25 is set, else the owner of the script. The damage, or -1, goes to variable 11 (hex) of the script. Bit 24: somebody else than the owner of the script strikes. The volty blast does it so | few |
| 03 ff | now the next attack of the combo begins, in this same round, if it was asked for. With a number in place of ff only if that attack is the one that comes next, else nothing happens. Afterwards it cannot be asked for any more | 182 |
| 0c with bit 7 | ordinary hits pass through from now on. In falling and lying (16, 17), standing up (18), dodging (10) and the defeat (19, 20 motions); in very few attacks | 2,077 |
| 0c | they hit again | |
| 0d | motion 13 only: from now on the time of preparing a big spell counts (sure). It is let go later, with motion 14 | 33 |
| 01 times | the throw that the hit has set begins now; the four times are those of the motion at which rising, falling, bouncing up and bouncing down end, and the motion is played faster or slower to fit the flight (sure). Nearly only in motion 16 (616; motion 7 three times, 17 twice) | 621 |
| 04, 05 | motion 11 only: 04 takes off, held in the air, from now on moves like one who flies (502); 05 time: comes down again so that it lands when that long a piece of the motion is over, then walks (501) (sure). 04 and 05 in 33 motions each | 33 |
| 07, with and without bit 7 | the foot of the kick is out / is in again (bit 2 of +c of the actor). Hardly ever in these scripts; 08 and 09 do the same with "no talking" and "no kicking" (bits 3, 4) and stand only in story scripts | few |

The rest are ordinary commands: `34` blinking, `75` sounds, `35` when a weapon or a missile goes away by itself, `20` to `30` for a weapon or a missile that is a figure of its own, `24` another speed for a while.

**Asking for the next attack.** The player can only do it between the first blow and `03`, up to five attacks in a row (`Fighter_CanChain`). Whether the blow met anybody is not asked there, but when the target guards it no further attack follows (`Fighter_StopCombo`). So the first blow of an attack opens the window, and `03` closes it and starts the next one. For everybody else the window is open from the start.

Every command and bit in the scripts of the fights with its uses: [fight-forms.csv](fight-forms.csv), kinds "motion ..." and "own ..." (scripts of missiles and set 20). 04, 05, 07, 08 and 09 of `a0` never stand in the sets of motions for fights (part 3 of a person), only in the motions of the figure (part 0) and in part 1 (04, 05 and 07 there); 08 and 09 in story scripts.

## Attack times

[attack-times.csv](attack-times.csv): 944 attacks: 632 of 200 people from 1 to 304, and 312 of 112 creatures and figures from 1001 on. The column "next" is the FIRST `03` of the script. For Jack (nobody else) that is the earliest of several, each for certain following attacks; "next_for" lists them all (`21: 3 9 / 24: 6` = after 21 the attacks 3 and 9 may follow, after 24 attack 6). Jack's first weapon set:

| attack | long | blow | next attack |
|---|---|---|---|
| 0 | 34 | 7-15 | 21 |
| 1 | 34 | 6-15 | 22 |
| 2 | 72 | 24-40 | 59 |
| 3 | 53 | 17-25 | 30 |
| 9 | 92 | 28-33 | 54 |

Attacks without a blow are shots, spells and help; what they do is done by the missile or the spell. The sets are in the order of the file; a set that is equal to an earlier one of the same person is left out and not counted (persons 2, 3, 216). Jack: sets 0 to 3 = kind of weapon 1 to 4, set 4 = his figures (models) 3 and 4 with any weapon. All others: the key of the pack (part 3 of the person) says it: bits 0-5 which set (+ 10 for each kind of set the fight asks for), bits 6-11 for which model (the odd one of a pair), bits 12-15 for which kind of weapon, 0 = any.

To change an attack as a mod, change the times in its labels: same length, nothing moves (not tried yet).

## How sure this is

* **What the orders do** is read from the code of `Cmda0_ActorOrder` (002d9c60) and the methods of the fighter it calls.
* **The numbers of the blows:** of 518 blows, 516 were found in the attack data. The attack that did not fit is number 6 of person 264: its blows 1 and 2 have no entry. There the game takes the set's own default.
* **The times:** 196 fighters in the middle of an attack in 3,107 saved states: in all of them the number of the blow in use was the one the tool gives for that moment (61 of them after a blow had begun). "May follow" was right in all 59 where it could be compared, "hits pass through" in all, but only 3 were inside such a time.
* Marked (likely): understood from where it is used, not watched.
