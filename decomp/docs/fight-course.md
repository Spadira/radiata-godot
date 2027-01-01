# The course of a fight

For people who port or mod the game: what happens from the order to fight until the player walks again. Addresses are those of `functions.txt`; numbers are hexadecimal, except where "decimal" stands beside them. "Likely" = not proven. Everything else was read in the code or in the scripts of the disc.

Not repeated here: the fighter's two objects ([fighter.md](fighter.md)), movement and touch ([fighter-parts.md](fighter-parts.md)), the deciding scripts ([battle-scripts.md](battle-scripts.md)), the arithmetic of a hit ([damage.md](damage.md)), effects, commands, links ([effects.md](effects.md)), money and levels ([rewards.md](rewards.md)), figures ([actors.md](actors.md)), camera ([camera.md](camera.md)).

## In short

| Part | Who runs it | Pictures a second |
|---|---|---|
| order | a story script on the field: commands 16, 17, 0a | 60 |
| change of program | `Fight_Enter` 002c3700, from `Time_Step` 002c4fc0 | 60 |
| loading, 13 steps | module 4, `Fight_Update` 203d2d50 | 60 |
| the fight | `Fight_Run` 203d0a40, every round | 30, step 2.0 |
| end, victory pose, pages | module 4, module 5, scene script | 60 |
| way back | script command 0a kind 1, then the field program | 60 |

Two things run side by side all the time: the **fight program** (module 4) and the **scene script** of the fight (file 187 decimal, piece 1.0 is the usual one). They wait for each other through flags 213-214 (one number of two bits) and through the result at 37fb6c. A port that runs only one of them hangs.

## 1. The order

A fight always starts from a script. An enemy met on the field is no exception: the file of a person has a script (mostly piece 2.300 decimal), that of a creature (1001-1176) piece 2.10, which gives the same three commands. In all, 662 commands `begin 2` stand in 580 different scripts.

| Command | Function | Does |
|---|---|---|
| 16 | `Cmd16_FightSetup` 002cbd70 | clears the order at 37fb50 and fills its head |
| 17 | `Cmd17_FightMember` 002cbb80 | adds one fighter, the party too; 25 (decimal) at most |
| 0a kind 2 | `Cmd0a_Begin` 002cd4c0 -> `Program_Begin` 002c2e50 | asks for the fight program |

`Program_Begin` refuses with -1 (a change is under way), -2 (room busy) or -3 (locked by a bit at 37f9c4). When it accepts it sets flag 0, writes the kind to +28 and step 0 to +2c of the time object 37f9d4. Kinds: 1 field, 2 fight, 3 and 4 menu, 5 title, 6 fight without the zoom, `Fight_Enter(.., 1)`.

### The order, 37fb50

| At | Field |
|---|---|
| 37fb50 | number of fighters |
| 37fb54 | room. ffff = the room set for fights (37f9d0, command 4c), 0 = the room at hand (9 when there is none), 1000 (decimal) = room 0. `Fight_Enter` writes the real number in, but leaves 1000 as it is |
| 37fb56 | music: number of the piece, played in place 1 with volume 25000 |
| 37fb58 | bit 0 surprise attack; bit 1 lesson fight: winning it makes Jack a master of the kind of weapon he wears (flag 20b to 20e, second volty attack) |
| 37fb5b | bit 7 lock: while set, 16 and 17 write nothing into the order, with one exception: 16 can still switch bits 0 and 1 of 37fb58 on (it also still writes the scene and script for after the fight, +84c and +84e) |
| 37fb5c, 5d, 5e | numbers of the three lists of end conditions: win, lose, third (section 8) |
| 37fb60, 64, 68 | one value for each |
| 37fb6c | result, cleared here |
| 37fb6e | scene of the fight, 1 in nearly all; 2 = practice fights of scene 800 script 3 |
| 37fb70, 72 | bundle numbers of the enemies' files, ordered by 203d1b20 |
| 37fb7c | note of the field enemy who started it, so he can be marked as beaten |

The scene and script to play **after** the fight go straight into the save block, +84c and +84e.

Fighter entry, 14h bytes: +0 person, +4 copy, +8 (u16) place in the room, +a (s16) number of his battle script (0 = the usual one, -2 = none), +c and +f copied but read by nobody, +e which model of the person, +10 a word of bits: 0-3 side, 4-7 leader, 8-b ailment he brings along (f = none, and no ailment ever takes hold of him), c-f which set of motions, 10-14 variant, 15 is loaded but not set up (does not join in), 16 changes the two sets of motions round, **17 (23 decimal) he cannot be hurt: he loses no HP, the number is shown all the same**, **18 (24 decimal) load his voices**, 19 his blows never miss by chance, **1b (27 decimal) HP filled up at the start**. Side 0 is the party, f is nobody's. A real person (below 131) is taken only once; when a second monster comes with the same number and copy, the one entered EARLIER is given the lowest free copy number and the new one keeps the copy it was ordered with.

End conditions used most (decimal; win, lose, third): 12,0,36 in 358 orders, 12,5,0 in 279, 12,0,0 in 67.

## 2. Change of program: Fight_Enter 002c3700

`Program_StepChange` 002c45c0 first notes the state of the screen, then calls this every round until +28 is 0. In that first round it also makes the world stand still, for every kind of change: bit 3 (8) of +2a41 of the script machine stops all scripts, and room, camera and all actors get the stop mark 8. Windows, texts, fades, sound and loading go on. The last step of the change lets the scripts go on (step 6 here, 4 for the field, 3 for the menu). After a change to the field or a fight the room and the actors with their marks are gone by then; the menu (kinds 3, 4) keeps both and takes their marks off in its step 3 (ScreenState_RestoreActorGroups, ScreenState_RestoreRoomGroup with 0). **The camera keeps its mark** (+1 of the camera lead, +1514 of the room object): only the menu puts it back; after a change to a fight `Fight_StartRoom` 203d29a0 clears it, after one to the field `Field_AfterFight` 00384b90 (when a scene starts) or `Field_RoomChange` 003845d0. A port that leaves these lines out has a camera that never moves again. Step 1 runs in the same round as this. Without the stop, scripts of the old room go on while its actors are being deleted.

| Step | Does | Waits for |
|---|---|---|
| 1 | tells window 19 to close, removes portraits | - |
| 2 | ends all sounds, zoom fade and sound 63 (not kind 6), drops a room that was loaded ahead as the next one. If the field ran: leader's place to save +810/+820, room to +84a, place and direction of each real person who has a plan of the day (copy 0 only) into his record. Ends all modules but 4, orders module 4, sets the lock | window 19 has answered |
| 3 | music, drops menu pictures and texts, drops the scene script, changes the room if it is another, drops the room of the field, sets flags (10a, 10d, 10e on; 10b, 10c, 113, 399, 1258 off) | file of module 4 read (it was ordered with stop value 3, so it is not unpacked yet), zoom begun |
| 4 | people leave, orders bundle 1000 (decimal; what every fight needs) into slot 0 | - |
| 5 | deletes the actors a few at a time | none left |
| 6 | flag 0 off, what was noted of the screen is thrown away, not put back, sets the stop value of module 4 to 0: only now it is unpacked and started, which takes at least four rounds more | bundles loaded |

Loading a module: `Module_Update` 002b4d40, states 1 to 9 of an entry of 2c bytes (eight entries from 37f854). State 4 unpacks the file, flushes the caches and runs the start routine; 6 makes the object and calls method 5 (`Fight_Init`); 5 = in memory; 7 = runs; 9 calls method 6 (`Fight_Free`) until it says 0; then 8 = stopped, the object deleted and the code still in memory. Bit 0 of the stop value holds a module in state 3 (read, not unpacked), bit 1 in state 5. Each place goes one state further in a round at most. The object is put into the list of updates right behind `World_Update`.

## 3. Loading, up to Fight_Begin

The object of module 4 keeps **the step as a pointer to a method** at +58. `Fight_Init` 203d34a0 makes its parts, sets flag dc (a fight runs), puts flags 213-214 on 0 and sets the first step (2038ada0, which does nothing but hand on to number 1 of the list). Each step below sets the next.

| # | Step | Does | Waits for |
|---|---|---|---|
| 1 | 203d2b90 | starts the scene script, changes the room | - |
| 2 | 203d29a0 | common fight files, file bundles for up to four of the party (slots 4-7) | bundles, scene, room |
| 3 | 203d2730 | shows the room, switches off the pieces 0 to 62 of layers 1 and 3 of the floor (not drawn and no ground any more) | room built, its own script ended |
| 4 | 203d2190 | makes all fighters (function 390f60): mind 301, body 401, touch 601; picks leaders (if the order marks nobody of side 0, the member of the party marked in save +834; after that each side that has none gets its first fighter); party gets figure 201, brain, movement 501 or 502 | bundles |
| 5 | 203d20b0 | - | files of the party |
| 6 | 203d1e50 | `Fighter_Setup` 2038a6b0 for the party; may call the surprise off by a roll: chance in percent = the sum of values +4e of the party | - |
| 7 | 203d1d80 | - | party ready |
| 8 | 203d1b20 | orders the enemies' bundles (slots 2, 3); flags 213-214 = 1 | - |
| 9 | 203d1650 | figures, brains, movement of the other sides; voices of the party and of up to two enemies with bit 18 (hex) of their order; the two marks | bundles, sound |
| 10 | 203d1480 | opens windows 8, e, 10, 15 | files of the enemies |
| 11 | 203d12c0 | sets the enemies up, loads the leader's commands (magic 0TPA) and the attacks made with things (0IPA) | - |
| 12 | 203d0f30 | prepares the end conditions (nothing asks them before step `Fight_Run`); flags 213-214 = 2 | enemies, marks, windows |
| 13 | 203d0bb0 `Fight_Begin` | attack sets, starts the script brains, shows the marks, starts the reward count, loads the menu's pictures and texts | flags 213-214 = 0 |

Step 13 waits for the **scene script**: that plays the opening camera (one of four paths, or the room's own script 350 decimal, kind 3), fades in, shows "surprise" if bit 0 is still set, waits for 2, writes 0, and then sets `game.mark177` to 1. Until then every script brain is made in state 1, which does nothing.

### Object of module 4, as far as proven

| At | Field |
|---|---|
| +14 | list of fighters |
| +18 | end conditions. +40 to +43: which side may end the fight by fleeing; +44 bit 6 is set by step 12 and cleared by step 13, but nobody reads it: the conditions wait only because `FightEnd_Test` is called from `Fight_Run` alone |
| +1c | calls (short remarks) |
| +20 | battle data |
| +24 | rewards |
| +28, +2c | mark on the target, mark of an order |
| +30, +34 | person and copy who asked for a volty blast, 0 = nobody |
| +38 .. +44 | flash after a critical hit: colour 20808080, 1 = asked for, length 5, then the time (20, in 1/60 s) in which no new one may be asked for. There is no delay: it starts in the next picture |
| +48 | saved screen state during a menu or a volty blast |
| +4c | time of the fight, in 60ths |
| +50 | who of Jack's side made the last defeat of an enemy |
| +54 | 1 = fled |
| +55 | step of `Fight_Free` |
| +56 | countdown to loading the field room early |
| +58 | current step, pointer to method |
| +64 | what `ChangeRoom` had to do: 0 same room, 2 other |

## 4. One round, in order of calls

`UpdateAll` 00139f60 runs groups of objects. For a fight:

1. `Time_Step` 002c4fc0: the step 37f330 (1.0 or 2.0), pauses, change of program.
2. `World_Update` 002c4be0:
   1. story scripts, also the blow scripts and volty blasts;
   2. motions (`Actors_AdvanceMotions`); motion scripts open and close the blows here;
   3. camera (`BattleCamera_Update` 002c0b20) and room;
   4. `Actors_UpdateParts` 00283500. Fighters come before all other parts. **One fighter is done completely before the next**: brain, figure, mind, body, movement, touch, then mover, turner and place;
   5. windows, messages, fades, sound.
3. `Fight_Update` 203d2d50: the two marks, the current step (`Fight_Run`), calls, the delayed fade. Not in a pause.
4. Drawing, then the pads for the next round (`Pad_Read` 002bde20).

So a hit found by fighter 1 changes fighter 2 in the same round, before fighter 2 has thought. The order of the list matters for exact results. The order is that of the actors' places (0 to 195, decimal). A new missile takes a free place, so it may have its turn before or after the one who shot it.

`Fight_Run` itself is small: if not paused and not held, it adds the step to +4c, asks `FightEnd_Test` 203bf700, and otherwise lets a volty blast begin if one was asked for and is possible (203ceef0). If it is not possible now, the screen state is put back, but the wish (+30) stays and is tried again every round.

`Fight_IsHeld` 203cec20 is true while the step is one of the menu (203cf880, 203cf840, 203cf740) or of a volty blast (203cf420, 203cf240, 203cf0e0), while a small menu of window 15 or the window about an enemy (4) is open, or while the sign of a beginning link is shown (3f52f0 = 1, for 75/60 second). Called with 1 it is also true as soon as a volty blast has been asked for.

### 30 or 60

`MainLoop` 002b5320 waits twice as long while bit 20 of 37f9c7 is set. That bit is `game.mark177`. **The scene script sets it, not the fight program**: on at the end of the opening, off at the result. The menu clears it and it comes back with the screen state. So only the fight proper runs at 30, with step 2.0; opening, menu, results run at 60. Times in the fight are counted in 60ths by adding the step. A few counters count rounds instead: two of a battle script (+37, a byte, and +40, 16 bits, in `BattleScript_Update` 203d70d0) and +56 of the fight go down by one a round.

## 5. Choosing a target

| Who | How |
|---|---|
| player | `PadBrain_PickTarget` 203a2560: every 10 (decimal) units of time (1/60 s), only while standing, walking or guarding, within 1500 (decimal), narrower the farther away. Not while locked. If the old target is gone and nobody stands in front: the nearest, in any state and also when locked |
| player, confused | at random, 203a30d0 |
| others | their battle script, or an order of the leader |

R1 locks the target. `Fighter_CanBeTarget` 203afb70 says no for effect 93 (decimal) and for the hidden. `Fighter_SetHidden` 203afa50 also takes the target away from everybody who had it.

## 6. An attack, from the button to the hit

Buttons, `PadBrain` 203a3300 (kind 101; bits at +6c forbid single ones):

| Button | Does |
|---|---|
| Circle | `Fighter_Act(-1)`: next attack of the combo |
| Square | `Fighter_Act(-3)`: attack 10 (decimal), the **volty blow**, costs 10 of the gauge. Begins when the button is let go, or after 6 at the latest |
| Square + Cross within 6 | asks for the **volty blast** (section 7): full gauge, and his set of motions has a blast (whatever he is doing at the moment). Jack must also be a master of the kind of weapon he wears (flags 20b to 20e) |
| Cross held | guard |
| Cross twice within 18 (decimal) | dodge: method 114, motion 10 (decimal), hits pass through |
| L1 | small menu of window 21 (15 hex; order 3ea) |
| direction button | the other small menu of window 21, the links (order 3eb) |
| Triangle | menu, only when standing or walking, without leading a link, and with no ailment that forbids things |
| R1 | target lock |

Only one action a round, the first of: dodge, break off, guard, volty blast, volty blow, circle, L1, direction button, triangle.

- **Break off:** while he walks up or turns for an attack, a push of the stick by more than 40 of 90 within one round drops the attack and he walks. This counts rounds: at 60 pictures halve the 40.
- **Guard:** for the first 4/60 s after cross the guard is only noted; that counts as guarding already, but the motion (8) comes after it. A fresh cross in a combo also takes back the wish for the next blow.
- **Just guard:** within 45/60 s after a hit he guarded, asking for an attack makes him pass through all hits for 30/60 s and marks his blows for 60/60 s. It is given when the button is taken, not when the blow begins, so also when he still has to walk up.

A battle script comes in at the same place, `Fighter_Act` 20399d20. From there:

1. Attack n becomes motion 25 + n % 10 (decimal) of motion block n / 10. Ailment and state are checked.
2. Already attacking: the attack is only noted as the next of the combo.
3. Too far: mind +283 = 1, the movement walks him there; on arrival 2, he turns, twice as fast as his figure usually does (18 degrees per 1/60 s when it has no speed of its own); facing the target within 5 degrees he begins and goes on turning for 2/60 s. If he is stuck for 180 (decimal, 1/60 s) he gives up, but the player's own fighter never does. At once begins: an attack without target or on himself, everything that is no blow or shot (attack kinds other than 0 and 1), and any attack while mind +2c8 is 2 (set by some links). How near is near enough, the rounds and all reasons to give up: see fighter-parts.md, "Up to somebody and the blow".
4. `Motion_Attack` 203929f0 plays the motion. The **motion script** opens the blow (command a0, order 0b): it sets the attack's values and makes the touch part active. Order 3 of a0 opens the way to the next of the combo. Every attack glides in without going on with the old way: `Motion_Attack` hands the glide over below 0, so he stands still on the ground for 4/60 s before the first attack, and before each further one for the blend time of the combo (at attack speed 1). In a combo nobody walks up again. He turns while the next attack begins, for that blend time instead of 2/60 s, and only if his target is still the one the first attack was planned for; otherwise he does not turn at all.
5. `Touch_Update` 203a06d0 -> `Touch_HitAll` 203a0150: everybody touched, each once a swing, only fighters that are ready.
6. `Fighter_TakeHit` 2039b5f0: in this order: untouchable? barrier; direction; stands firm? guard (a guarded hit ends the attacker's wish for a next blow, even if it then misses); `Fight_WorkOutHit` 20387fe0; critical; ailment by touch; perfect guard, element; the 5 % limit; ailments the hit ends; effects of the hit (attack, then HP drain 24, then weapon, 16 at most; not when guarded); loss of HP; throw and motion. A miss leaves out all from the 5 % limit on, a barrier all from `Fight_WorkOutHit` on. Then for every hit, missed ones too: the attacker is noted for the time +8 of the hit and cannot hit him again so long; sound (a miss has its own, 11 hex); and if it did not miss: spark; gauge of the attacker, of the target; the counts of hits in a row; the stop of the world.

Without motion scripts nobody ever hits anybody: the moment of the blow is in the motion data. What the struck one does then, and how he is pushed: [damage.md](damage.md), "What else a hit does".

**Missiles and helpers.** A missile is a fighter with only a body (402) and a touch (602); its other four parts are the empty ones. The script of the shooter's motion makes it as an actor and turns it into a fighter with command `d0` (spells mostly this way), or `Fighter_CreateHelper` 20395d50 does.

* When it is made it takes from the shooter: his side, his target, the number of the attack he is playing at that moment (one made by `Fighter_CreateHelper` gets its attack number from the caller instead and begins with blow 0; one made with `d0` while he uses a thing gets the attack of the thing), and whether he is confused (then it hits all but its own). Values, gauge and set of attacks are not copied but shared, so ATK is read at the moment of the hit.
* It has no movement part. Its own script (kind 2) moves it, usually with a push along its look (`2a`, way 5) and a turn towards the target (`2d`).
* It hits only while a striking shape of its figure is switched on and touches a body, with the shapes as they stand in this picture: no angle, no sweep. The script switches the shapes on and off with `2f`, mask c00000 (hex).
* It hits the same one again only after the repeat time of the hit (+8 of its data). Each missile remembers this for itself.
* The direction for guard and throw is counted from the missile's place. What the hit adds to the gauge goes to the shooter. His note "last hit given" is not written.
* The program never removes it after a hit. Its script asks how many hits it has landed, stops, fades and leaves with `35`. A port that lacks this gets missiles that fly on through everybody.
* If the shooter goes, it flies on and belongs to the owner of the shooter (when a missile shot it), else to nobody; then it never misses.

Two patterns from the disc:

* **Straight shot** (person 4069, script 1): push with speed 30 **per 1/60 s** (so 60 units in each round of a fight, 1800 in a second), until 1000 units are reached: the way is tested before each step, so it ends at 1020. It turns towards the target by at most 2 degrees per 1/60 s, only sideways. It ends at the first hit (a guarded one counts), 10 units or less above the floor, or when the push is over.
* **Homing shot** (person 4099, script 1): push with speed 15 that grows by 0.02 up to 20 (all per 1/60 s: two steps in each round of a fight), without a greatest distance. For the first 10/60 s it is turned by an extra 85 degrees about x (it flies steeply), only then it turns to the target. After 10/60 s its striking shapes come on and it turns towards the part "MoveBox" of the target by at most 6 degrees per 1/60 s, up and down too. It ends at the first hit; if the target is gone or defeated or the fight is over, it fades in 30/60 s.

### Which wish may interrupt which

`Motion_MayBegin` 203918d0 asks, in this order; the first that fits decides (offsets of the motion part of the fighter):

1. +29 = 1, the motions were set back in this round: no.
2. +f, a wish begun in this same round (ff = none): a new one with a smaller number: no.
3. +13 not 0, he is held still: no.
4. The figure has set of motions 0: no. Set 1: only stand (1) and walk (3) go on to the table, all others no.
5. The table 3f1d20 of the battle program: 19 x 19 bytes, row = new wish, column = what runs. What runs is +10, or +d when that is ff.

All numbers of wishes are decimal. x = may begin:

| new wish | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 | 17 | 18 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 none | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x |
| 1 stand | x | x | x | x | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - |
| 2 guard | x | x | x | - | - | - | - | - | - | - | x | - | - | - | - | - | - | - | - |
| 3 walk | x | x | x | x | - | - | - | - | - | - | x | - | - | - | - | - | - | - | - |
| 4 attack | x | x | - | x | x | - | - | - | - | - | x | - | - | - | - | - | - | - | - |
| 5 flinch | x | x | - | x | - | - | - | - | - | - | x | - | - | - | - | - | - | - | - |
| 6 dodge | x | x | x | x | - | - | - | - | - | - | x | - | - | - | - | - | - | - | - |
| 7 hurt by blaze | x | x | x | x | x | x | x | - | - | - | x | x | x | x | x | - | - | - | - |
| 8 rest | x | x | - | x | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - |
| 9 prepare a big spell | x | x | - | x | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - |
| 10 prepare a miracle | x | x | - | x | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - |
| 11 let go the spell | x | x | - | x | - | - | - | - | - | x | x | - | - | - | - | - | - | - | - |
| 12 item | x | x | - | x | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - |
| 13 guard broken | x | x | x | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - |
| 14 stand up | x | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - | x | - |
| 15 fly | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | - | - | - |
| 16 fall | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | - |
| 17 lie | x | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - | - | x | - |
| 18 defeated | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | x | - |

### Orders and links

* Order of the leader: `Fighter_StartCommand` 203969a0 takes the gauge and waits for the shout or 120 (decimal); `Fighter_CommandWorks` 20395ff0 then asks each member through `Fighter_Order` 203ae8c0. Answers are calls: cc yes; ca cannot (does not have this command); da nothing to do it with (order 2 without a healing move, order 8 while no volty blast may begin); cb not now (an ailment, gauge not full for order 8, HP 30 percent or less for order 18 (decimal, 12 hex: Last Resort)). Only one of them says it, never the leader: they are asked in random order, and a refusal (da, cb) goes before "does not have it" (ca), that before yes (cc); among equals the first counts, and only one who can call at this moment.
* Link: `Fighter_SetLink` 20395520 makes one of ten objects and gives each member but the leader brain 104. `Fighter_CanLink` 20395030 asks for a leader who stands or walks, no ailment, at least 10 (decimal) on the gauge and at least three members who fit, the leader counted, on every side (in the party they also need a place in this link). `Link_Update` 203c5490 waits until all have come, announces, takes them in; from then on every hit with damage that a member TAKES costs the leader 2 of the gauge, a guarded one 1 (0 in some links), less values +46 percent. It ends with an ailment of a member or an empty gauge.
* **Price.** The gauge must hold the full price of the table, without the saving; what is taken when the order is given is only `ceil(price * (100 - saving) / 100)` (decimal). If the leader then gets into the states 7 to 12 (decimal), gets an ailment that forbids it or a link begins, the order is lost and nothing comes back. The 120 only begin when the call begins to be heard; without a call they begin at once, so the order works after 120 all the same.
* **Two lists for each companion.** Orders without an end (1 to 9): at most 2. Orders with a time: at most 1. When a list is full the oldest goes. The newest is at work; when it ends the older one comes back. Only the list without an end has the "current order" that battle scripts ask for, so Power Injection does not end Backup. A time of 0.1 or less is over at once.
* **Orders for all** reach every companion of the side and the leader himself; but 23 (decimal) does not reach the leader, and 27 only goblins (persons ca to e7, hex). Whoever answers with a refusal (does not know it, nothing to do it with, not now) is taken off the list and gets neither the order nor the helper with its effect; the price stays paid. The leader is not asked whether he knows the command, but his ailment and his HP (Last Resort) are looked at like everybody's. The commands 29 (Earthquake) and 30 (Stop) work whatever the answers are. The orders 13, 15, 16, 18 and 20 to 27 (decimal) make one helper for each who receives, aimed at him; its touch brings the effect. Order 23 makes it 100 units above the leader.

## 7. Big spells and volty blasts

**Big spell**, `Fighter_BigSpell` 2039a620. Only its owner is busy; the fight goes on. Mind fields:

| At | Field |
|---|---|
| +2d2 | 0 none, 1 walks up, 2 begins to prepare (motion 13, decimal), 3 until that motion gives its mark, 4 the time counts; when it is over he lets go as soon as he faces the target, or 600 (decimal) later in any case, 5 gone off (motion 14, decimal) |
| +2d4 | level |
| +2d8, +2dc | time prepared, time needed (`Spell_Time` 2039a5b0: a table less a value of the caster, never below 0) |

Asked with level 0 it picks one at random up to the best the caster can do.

**Volty blast**. Everybody else stops:

| Step | Does |
|---|---|
| 203cf020 | asks whether it is possible: full gauge, a motion that can be broken off, no ailment that forbids attacks, not in a link, a living target; an enemy must also wait 300 (decimal, 5 seconds) after its gauge became full. Then notes who (+30), saves the screen state and puts **all actors into drawing group 8** |
| 203cf420 `Fight_BeginVolty` | frees menu pictures and texts for memory, loads his motions, starts the script named by attack 12 (decimal) of his set |
| 203cf240 | waits for the script. When it sets flag 1299 the gauge falls by 100 (decimal), less what effect 112 (decimal) saves |
| 203cf0e0 | loads the menu files again -> `Fight_Run` |

In the example read (file 1438 part 861, piece 5) the script itself hides the room, fades the objects, opens window 1b (e gets order a), places the two figures, sets flag 1299, and at the end puts everything back: closes 1b and has windows 8, 10 and 15 come in again (orders a and b). It does not close those three itself. A port that skips such a script must still set flag 1299 and undo the screen state.

**Damage of the blast.** Each `actor_order` b whose word has bit 1a (hex; value 4000000) hits at once the actor named in the command (bit 19; without it the script's own actor) with blow n (low byte) of attack 12 (decimal) of the first actor (bit 18). No shape has to touch. Such a hit counts as coming from straight in front and cannot be guarded. Barrier, miss, critical and the rule of 5 percent work as usual, only the critical flash is missing. It brings no ailments, no spark, no sound and no numbers, gives nobody gauge, is not kept in the memory of blows and does not count for hits in a row (hits from before still raise it). Being thrown down and defeat follow as usual.

Order at the end: `Fight_WaitVolty` looks at flag 1299 each round. When it is 1, it takes `(int)(0.99 + 100 - saving)` (decimal) from the gauge and clears the flag. It goes on when the script (kind 2, number = +c of attack 12 (decimal), the same one that was started) is over. While somebody's wish stands in +30 no other wish is taken and no link is announced. If the blast then cannot begin, only the screen state is given back and everybody moves again; the gauge stays full.

The 300 (decimal) an enemy waits are counted from the moment the sign of the full gauge appears over him. The sign goes and the 300 begin anew whenever his motion has no mark "may be broken off", when he is cursed or defeated, and in the states 0, 9, 10, 11 and 12 (decimal). So an enemy who is hit again and again never gets to his blast. Side 0 has no such wait.

## 8. Defeat and the end

1. HP 0: `Fighter_TakeHit` plays motion 19 (decimal), +50 of the fight notes who did it (only for an enemy defeated by Jack's side), a call. A figure without motion 19 falls (16, then 17) with the throw of the blow. Lost HP by poison or blaze: the same, but without a throw; only one who is held in the air, or is off the ground without a flight of his own, is thrown backwards (speed 5, 55 degrees up); a flight already under way is not disturbed. Whoever is found standing with 0 HP gets a throw with speed 0 (its angle of 45 degrees up does nothing), so he falls where he stands.
2. `Defeat_Update` 20393f90: once he lies, last words, a short wait (10/60 second and the end of the call), fade with sound 65 in 30/60 second. One with a motion 19 (decimal) of his own does none of this: he is removed as soon as that motion is over. The player's own fighter says nothing, does not fade and is not removed.
3. Then he is removed (`Fighters_Remove` 20390da0), and only there `Reward_FighterDefeated` 203830b0 counts him.

Until then he can still be struck. Such a hit shows its number, but takes nothing and is no second defeat.

`FightEnd_Test` 203bf700 goes through four lists and takes the first that is fulfilled. One true entry is enough: a list of several is an "or". (An entry could be marked as needed at +8, but every one is made with 0 there.)

"Gone" is not "HP 0": everybody asked about must have come to the last step of his defeat (faded out; the player's own fighter: lies and has waited), or be removed already. So a fight goes on for a while after the last blow: at least 40/60 second after the last one lies (10/60 for the player's own fighter, who does not fade), or until his motion 19 (decimal) is over. A side with nobody in it counts as gone, but never as fled. Only persons with numbers below 2000 (decimal) are asked, no missiles and helpers.

| Result (37fb6c) | List |
|---|---|
| 100 + number | win |
| 200 + number | lose |
| 300 + number | third |
| 400 | the player's own fighter is defeated; always there when he is in the fight. It is asked last, so a list before it that is fulfilled in the same round wins |
| + 8000 | the end was a flight (not with 400) |

Condition numbers (decimal), built by 203bfbc0:

| No. | True when | No. | True when |
|---|---|---|---|
| 1 | side 0 gone | 9 | everybody who is not on Jack's side gone |
| 2 | side 1 gone | 10 | leaders of side 0 gone |
| 3 | player's fighter gone | 11 | leaders of side 1 gone or fled |
| 4 | time is up | 12 | everybody not on Jack's side gone, or all of them fled (usual) |
| 5 | leaders of side 0 gone, or side 0 fled | 13, 14, 15 | time or 9; time or player; all three |
| 6, 7 | side 0 fled; side 1 fled | 16-31, 37 | about the player's fighter (203bf090), v = the value of the order: 16 lost HP, or 9; 17 began a volty blast; 18 broke v guards; 19 v hits right after a just guard; 20 v hits of the combo in a row; 21 time, or a blow hit nobody, or 3; 22-31 time, or used another attack than number (no. - 22) or anything with volty, or 3; 37 is 3, or was the target of a volty blast |
| 8 | leaders of side 1 gone | 32-35 | HP of a certain person below v percent: 32 Jack (1), 33 person a, 34 person a1, 35 person 9f (hexadecimal) |
| | | 36 | 6 or 7 as separate entries |

Flight is brain 103, `FleeBrain_Update` 203a0d50: he runs to the nearest edge of the room (straight ahead when there is none) for 60 (decimal), in 60ths; then he counts as fled. Which sides may flee stands at +40..+43 of the conditions.

### After the result

| Step | Does |
|---|---|
| 203d0340 `Fight_Over` | orders, links, the ailments confuse, freeze, blaze, petrify and bind and the effects of the fight end; brains become 100 (nothing; not after a flight), touch 600; windows close. Result 1 or 2: party's victory motions and **module 5** (pages) are ordered |
| 203d0190 | `Fight_CountUp` 20381680 adds money, things, experience, after a win only (else it throws them away). Already orders the **field** program. Flags 213-214 = 1 |
| 203cf9b0 `Fight_AfterScene` | flag da: everybody of another side, helpers and the defeated are taken away (after result 400 all but the player's fighter); flag db: party plays motion 5 (won) or 7 (lost) (decimal); a remark after a win; flag 11a8: loads the field room three pictures later, while the pages are up. When no scene script of kind 1 runs any more: `Program_Begin(1)` |

The scene script does the visible part. Won: music, a still of the old picture, flags da and db, victory camera, 11a8, 105 (decimal) pictures, then until the camera path ends or a button is pressed, window 3 with the pages, wait, `begin 1`.

**Game over** is script 10 (decimal) of the same file: result 400 leads there, and 107 room scripts start it themselves. It brings in person 4175 (decimal), a figure with motions 15 and 16, waits for a button, fades and gives `begin 5`, the title.

## 9. Back to the field

`Program_ToField` 002c42c0 is the change to the field: fade, end all modules, start module 2, delete actors, drop the room, reset the camera. `Fight_Free` 203d2de0 runs inside it, five actors a round.

`Field_Begin` 00384ed0 sees that a fight was last: it goes to the room in save +84a, clears the flag whose number stands in 37fb7c if the fight was won (result 100 + number): that is the flag which says that this creature stands in its room, so it is gone until the flag is dealt out again. The number comes from command `e0`, which the room's script gives each creature when it places it. After a lost fight (also when Jack's side fled) and with -1 no flag changes; when all enemies fled that is a won fight (8100 + number) and clears the flag too, and `Field_AfterFight` 00384b90 plays the scene +84c and script +84e if there are any.

| Kept | Lost |
|---|---|
| HP and ailments, in the persons' records | effects of the fight, orders, links |
| the defeated: 1 HP, no ailment (`Fight_Free`) | all actors; the field makes new ones |
| leader's place, room, places of real persons | enemies' HP |
| experience, money, things, practice | the order; the next command 16 clears it |

## Pitfalls for a port

1. **Do not tie 30 pictures to "a fight runs".** Use bit 20 of 37f9c7. Else the opening and the results run at half speed.
2. At a higher rate, divide the step, and look for counters per round (section 4). They are the ones that go wrong.
3. Keep the order brain, figure, mind, body, movement, touch, place **per fighter**. All brains first gives other fights.
4. The fight and the scene script wait for each other. If the start hangs on a dark picture, look at flags 213-214 first.
5. The step is a pointer to a method, and `Fight_IsHeld` compares it with addresses. Give steps numbers in a port, and keep the six "held" ones together.
6. Module files share memory. The file of the fight must have run its start routine before any table of it is used.
7. Module 2 is ordered while the fight still stands. It must not start until the fight program is freed.
8. The lock 37fb5b bit 7 must come off at the end (`Fight_Free`), or the next order is silently ignored.
9. A mod that adds enemies has 25 (decimal) places in the order.
10. Skipping the fade of a defeated enemy also skips his reward: it is given when he is removed.
11. A volty blast frees the menu's pictures. Do not open the menu until 203cf0e0 is through.

## What is not known

Whether anybody was meant to use +c and +f of a fighter entry. (What stops the others in a volty blast is known: the drawing group alone. An actor whose +9 is not 0 gets no motion in `Actors_AdvanceMotions` and is skipped by the fighters in `Actors_UpdateParts`; the step is not `Fight_Run`, so the time of the fight stands still too.)
