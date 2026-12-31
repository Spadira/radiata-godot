# Battle in Godot: how it was built

Part of stage 6 of PORT-PLAN.md. Written as a plan, kept as the record of what was built, from which functions of the original, and how it was compared. **All ten steps are done in their main parts.**
The sections stand in the order in which they were built; where a later one changes an earlier one, the earlier one says so. What is still missing: [known-faults.md](known-faults.md). Which file does what, and what happens in one round: [files.md](files.md). Time bases and throws: "Physics of fights" below. Links, flyers, helper figures: _links.md (work notes, not in this repository). The menu in a fight: _fmenu.md (work notes, not in this repository).

The rules are known: `fight-course.md`, `fighter.md`, `fighter-parts.md`, `battle-scripts.md`, `damage.md`, `effects.md`, `rewards.md` and `motion-scripts.md` of radiata-decomp.

## How it is made

As the rest of the port: the original's C is read, the rule is written anew under a name of its own. No addresses, no pointers. What the game keeps as data stays data and is exported: battle scripts (103 different ones), scripts of movements (when a blow can hit), attacks, spells, ailments, equipment, creatures.

One round of a fight in the port is 1/60 s; pictures in between are worked out, as while walking. The console shows 30 pictures a second in fights and moves everything by 2 rounds in each; what it counts by pictures (the thinking of the computer's fighters) is done in every second round here (`PortFight.picture`). The recordings the checks compare with ran 60 pictures a second.

## Steps

Each ends with something that can be played or measured. The next one begins when its test has passed.

| # | What | Test |
|---|---|---|
| 1 ✓ | **Data.** Values of people and creatures, weapons, attacks, battle scripts into `data/battle` | the numbers of all fighters in saved fights of the original are the same |
| 2 ✓ | **The place.** A fight begins from the script's order, everybody stands where the original puts them, camera of the fight, end by hand | places, figures and camera against saved fights |
| 3 ✓ | **Jack alone.** Walking in a fight, turning to the enemy, the blows of his weapon with combos and CP, guard, dodge | same buttons into both: place, movement and its time in every round |
| 4 ✓ | **Hits.** Touch, does it hit, damage, critical, guard, being thrown back, falling, death, numbers | the 45 recorded hits of `damage.md`, then a recorded fight with the same dice |
| 5 ✓ | **Enemies think.** The language of the battle scripts, targets, distance | one enemy, recorded: the same orders in the same rounds while the dice are the same |
| 6 ✓ | **A whole small fight**: win, lose, run away; dagols, experience, levels, things; the scene behind it follows the real result | won and lost fights of the prologue lead to the right scenes |
| 7 ✓ | **Companions**, their commands, changing the person led; links | a recorded fight with three |
| 8 ✓ | **Volty blows, volty attacks, spells, ailments, things used** | list of all, each once, against recordings of some |
| 9 ✓ | **The look:** bars, names, plates, trails, sparks | pictures side by side |
| 10 ✓ | **What the playtest adds:** mages who learn, CP for companions, smiths, charged spells, turbo | as in the playtest, each can be switched where it can there |

The tests of the steps 7 and 8 against recordings were only possible in part: links, volty attacks, big spells and miracles were never recorded.

## Step 1: what there is

`tools/export_battle.py` (half a minute) writes `data/battle`: 304 people, 176 creatures in 205 variants, 1,023 things, 355 sets of attacks, 107 different battle scripts. `fight_data.gd` reads it, `fight_values.gd` works out attack, defence, resistances and elements from it.

* **Attacks** are file 183 of the disc: one pack, a piece for each person, a record for each kind of weapon.
* **Battle scripts** of people lie in their own files (part 8), those of creatures only in the bundles for fights. `scripts_of_bundles.json` says which bundle has which. All 107 can be read by `battlescript.py` of radiata-decomp.
* **Checked** (`fight_check.gd`) with 181 different fighters out of 177 saved fights: resistances, elements, weapon size and all attacks with all hits are equal for every one, the records for all 50 creatures. Attack and defence are equal for 165. The other 16: ten have the smiths' bonus, which only our playtest knows (step 10); six went up a level at the end of the fight, and the original works out the new values later.
* The scripts of movements, which say when a blow can hit, come with step 3, where they are needed.


## Step 2: what there is

`fight.gd`: who takes part, where they stand, which figure and movements they get, and the camera. `field.gd` leads into the fight's room and back. To try one: `PLAY.cmd` with `fight=142:1018,1023,1023 with=2,47,30`.

* **Order.** Command 16 names the room (`ffff` = the one set for this part of the field by command 4c, 0 = where one stands), 17 adds one fighter each. The party stands at the places 150 and on, unless the order names them.
* **Figure.** In fights everybody has the number of their outfit plus one, or the outfit itself when the disc has no such figure.
* **Movements** are part 3 of the person's file: Jack has a set for each kind of weapon, for all others the set says for which figure and weapon it is. 378 sets, 85 MB packed (`data/moves/*_3_*.json.gz`), with their scripts in `data/battle/moves`.
* **Camera.** 1307.67 away, 600 over the room's zero, 36.2 degrees across, at first behind the one who is led. The border of floor piece 10 stops the eye. L2, R2 (Q, R) turn it, R3 (F) puts it behind them.
* **Checked** (`place_check.gd`) with 177 saved fights: figure and movements equal for all 933 fighters, the camera in all 134 in which it leads, the first angle in the 9 taken early enough. Places: 525 of 525 of those who had not left theirs. Whoever had walked away cannot be compared, so this proves the rule, not each fighter.
* **Found by it:** outfits were counted wrongly in the port, in scenes as well. The disc has mostly odd numbers (Jack 1, 3, 5 ...), our folders count through. `data/scripts/figures.json` says which is which.

Not there: the opening flight of the camera, "surprise", floor pieces that are hidden in fights, how much the eye comes down at a wall in some rooms (a script sets it).

## Step 3, first part: walking in a fight

`godot/port/fighter.gd`. Per 1/60 s, from the code (`Fighter_WalkBy`, `Motion_UpdateFight`, `Body_StepFight`, `Fight_SlideStep`, `Fight_PushCircles`, `Pad_Read`) and three recordings:

* The stick turns him at once, 7.5 degrees a round; the step begins one round later. More than 45 degrees off he turns on the spot, then he walks along his present direction.
* Speed 1.2 (the one who is led, without effect 57) times the length of the stick, which counts as 0.7 at least.
* From standing to walking in 4 rounds, to standing in 10. While he glides to a halt he turns, but a new walk waits.
* An axis of the stick that changes sides counts as 0 for one round: turning straight round makes him stop first.
* Others are circles (`data/battle/radius.json`, first shape for fights in the figure). He is pushed out by the overlap and one unit more, then put beside the walls, three tries, else back to the last good place.
* **In play** the user's quick turning holds instead (as on foot): he goes the new way at once, without stopping. `PortFighter.quick = false` gives the original's; the check uses that.

**Checked** (`stride_check.gd`) with the same stick in 517 rounds of the original, two rooms, along walls and into others: movement and time equal in all but the last round of one recording; place 0.01 to 0.6 units off on average when every round begins at the original's place, all of it from a few ties at exactly 45 or 180 degrees. Not checked: other figures than Jack, slopes, other rooms.

## Step 3, second part: Jack's blows

`blows.gd` (attacks, combo, scripts of the movements, shapes that strike and are struck) and `fighter.gd`. From `PadBrain_PickTarget`, `Movement_ToAttack`, `Movement_SteerOthers`, `Fighter_NextInCombo` and three recordings:

* **Target:** the nearest enemy within 1500 he looks at, the farther away the straighter; if there is none, he keeps the old one. It changes at most every 10 rounds and not during a blow.
* **Circle:** he walks up to the target, around others who stand in the way, until his striking shape would reach it or a wall is right before him. Then he turns to it (15 degrees a round) and strikes two rounds after he faces it. Without a target he strikes where he stands.
* **Combo:** a blow opens and closes the time for asking; pressed in it, the next attack follows with its own blend time. CP cost nothing in a fight, they only limit what the menu puts together.
* **A new game** first runs script 2 of scene 800, as the original does: everybody gets their things and puts them on (command 1a, `days.wear`), Jack gets the first two attacks of each kind of weapon.

## Step 3, third part: contact, standstill, guard, dodge

From `PadBrain_Update`, `Touch_HitAll`, `Fighter_TakeHit` (its last lines), `Fighter_Guard`, `Fighter_BeginDodge` and the tables of `Motion_MayBegin` and `Motion_BlendTime`:

* **Contact:** while a blow is open, its shapes are held against the bodies of the others in every round, within half the angle of the blow. Each body once, or again after the time the blow names.
* **Standstill:** when Jack strikes or is struck, the whole world stands still for the time the blow names (5 or 8 rounds, the round of the blow counts). What is pressed in it is lost, as in the original.
* **Guard:** cross held, after 4 rounds, only from standing: with the stick pushed he keeps running. The stick turns him while he guards. It ends the walk up to somebody and takes back the wish for the next blow.
* **Dodge:** cross twice within 18 rounds. He turns to the target (15 degrees a round), then jumps back; blows pass through.

**Checked** with the same buttons (`stride_check.gd`, every round begins at the original's place), movement and time equal: blows 150 of 169, 162 of 169, 147 of 149; guard and dodge 148 of 149, 165 of 169, 97 of 119; walking as before. All of Jack's blows in them land in the right round. Most of the rest is the first round of a movement, or a phase of the steps 0.02 off after running. The slides of 8 to 15 units are blows of the enemy that push Jack: they come with a standstill and belong to the next step. The check takes standstills from blows of others from the recording.

## Step 4, first part: blows that hurt

`harm.gd` (miss, damage, critical hit), `throw.gd` (sliding, flying, landing, bouncing once) and `fighter.gd` (`take`, `suffer`, `slide`). From `Fighter_TakeHit`, `Fight_WorkOutHit`, `Throw_*`, `Motion_Fly`, `Motion_FallDown`, `Defeat_Update`:

* **How they take it:** a hit under 5 percent of all their HP only pushes. More makes them flinch, shorter with each hit in a row, and from the 8th on not at all. A blow that throws down, or any that would make somebody flinch who is in the air, makes them fall. Those of weight class 0 (`data/battle/build.json`) fall only when defeated.
* **Push:** 20 times the number in the blow, by its angle, divided by the weight. On the ground each round leaves 74 percent of it. In the air gravity 980.7, and the movement runs just so fast that it ends with the flight.
* **Order:** the push begins in the round of the hit, the movement one round later; the ground is noticed one round after it was reached.
* **Lying and getting up:** blows pass through. The defeated lie 10 rounds and fade in 30. When all of the other side are gone the fight is won and the story goes on.

**Checked** (`harm_check.gd`): 29 hits in two recordings of the original (210 rounds each, blows of Jack, companions and enemies), each done again by our rules alone. In 28 the loss lies within what the formula allows, and every round until they are well has the same movement at the same time (up to 57 rounds, within 15 cm; where people were between two recorded rounds is a guess). The 29th is a defeat by a missile: equal until a second missile hits the falling one.

**Not there:** motion 19 of some defeated, blows on somebody defeated in the air.

## Step 5: enemies and companions think

`brain.gd` reads the battle scripts (the language is in `battle-scripts.md` of radiata-decomp) and gives wishes: walk to, turn to, guard, dodge, attack. `fighter.gd` carries them out (`act`). In a round each fighter does everything before the next one begins: brain, body, movement, touch.

**Checked** with two recordings of the original (240 rounds each, five others beside Jack):

* `brain_check.gd`, every round begins with the original's variables: the script stands at the same step in 1144 of 1147 and 1094 of 1157 rounds without dice, 45 of 48 and 21 of 28 with dice (a fitting roll is looked for).
* `follow_check.gd`, body and script run on by themselves, only the place is taken over each round: movement and time equal in 360 of 367 rounds of the first recording. In the second most differences are guards that begin two rounds too early out of walking, and one enemy that ends up in another movement.

## Minds: guards, commands, walls (second part of step 5)

### What was changed

- **Orders to the movement are taken at the end of the round** (fighter.gd `_take_wish`, now called behind `_round` in `lead` and `act`). The original's player takes a new movement behind the step of the round, so it shows the new one at time 0 (or minus the glide) one round before it first moves. Times afterwards are unchanged. From Motion_UpdateFight (20391ab0) and the recordings.
- **Guard of script-led fighters** (fighter.gd `act`, `_guard_in`, `state`). Fighter_Guard (2039aaf0) with Motion_Guard (20392b20) may only begin when the running wish is stand or guard: row 2 of the table Motion_MayBegin (203f1d20) has 0 for walk. Out of standing it is allowed in the round the script asks (state 5 at once), the movement begins behind the next round with a glide of 5. Out of walking the wish to stand needs two rounds first, he walks on meanwhile and glides out of the walk during the guard's glide (no more standing still at once).
- **A walk wished for while he glides into a movement is kept** (fighter.gd `_meant`, in the walk up to a target only): the way notes its wish every round, the motion part takes it when the glide is over. Before, the wish was dropped and came one round late.
- **One walking movement for both halves of the step** (fighter.gd `_round`): who has no movement 4 goes on with 3 from its beginning (the enemies 1159). Before, the time ran on past the end.
- follow_check.gd: `TOLD=n` in the environment prints more than 9 lines for each fighter.

### Checked

| check | before | now |
|---|---|---|
| `fol.sh e2` 3#0 | 59 of 211 | 138 of 211 |
| `fol.sh e2` 8#0 | 95 of 99 | 97 of 99 |
| `fol.sh e2` 2#0 | 135 of 139 | 136 of 139 |
| `fol.sh e2` 1159#0 | 25 of 45, place off 85 | 45 of 45, place off 0.00 |
| `fol.sh e1` 1023#2 | 44 of 45 | 45 of 45 |
| `stride.sh` b1, b2, b3, g2, g3 | 150, 162, 147, 165, 97 | 153, 164, 149, 167, 98 |
| `stride.sh` w1 w2 w4 | all | all |
| `brn.sh e1 e2` | 1144/1147, 1094/1157 | the same |
| `harm.sh h1 h2` | 28 of 29 | 28 of 29 |
| scene_check 506:5,502:28 fights | ends | ends |

### What the remaining differences are

- **e2 2#0, rounds 29 to 48 (stays in 8.5)**: state 8.5 asks question 25 of `ask`, "is giving a command", and starts again when the answer is 0. Ridley is giving a command there. Not a mistake of the scripts: commands are missing (below). These are 20 of the 63 rounds `brn.sh e2` still has wrong; the other 2#0 rounds behind them follow from it.
- **e2 3#0 round 1 (mode 8 against 7)**: the mode comes from `order_of` and `mode_for_order`; he has an order of Ridley. Same cause. e1 round 116 2#0 (handed 3 = 66559 = copy 1 of 1023, from `order_of` r1) as well.
- **e2 3#0 rounds 97 and 131, 8#0 145 and 228, 1159#0 219 to 222, e1 3#0 35**: the follow check finds no roll among 300 when the script rolls three to five dice in one round. A limit of the check, not looked at further; brain_check with 4000 rolls has these right except where a command is involved. Not proven for each of them one by one.
- **e2 3#0 from round 168 on (one round early into the blow)**: his plan reaches step 3 one round before the original's (round 167: 3 against 2). The target's place between two recorded rounds is only a middle value here, so this may be the check; not settled.
- **Movement shown at its end**: the original shows a movement that has ended for one more round at its full length (2 at 6.0) where we show the next at 0.0 (e2 3#0 round 17). Times before and after are the same. Left as it is.

### Commands and orders (orders.gd, class PortOrders)

Every fighter has one (`orders`, made in fight.gd `begin`, one `tick` each round behind his script in `step`), and a `gauge` (volty, 0 to 100).

- **Giving**: `start(command, to, about, all)` = Fighter_StartCommand (203969a0): only when Fighter_CanCommand (203968f0: nobody in the fight is giving one, he is not in the states 7 to 12), the whole price in the gauge; then 120 rounds, then it works. The original first waits for the remark to be heard: 1 round here (`REMARK`), measured once in e2.
- **Taking hold**: `_works` = Fighter_CommandWorks (20395ff0): one or all of his side, each `take` = Fighter_Order (203ae8c0; refusals for Cure Friend without a move that heals, Use Volty without one or without a full gauge, Last Resort at 30 % HP or less). Goblin Song only persons ca to e7, Black Magic Song not the leader.
- **Orders**: two lists as Orders_Add (203d4dc0): without an end, at most 2, the newest is the one at hand; with a time, 1. Attack Enemy ends when that one is defeated (TargetOrder_Update 203d4820). `done` = Fighter_OrderDone (203ae810). A changed order at hand is told to the script in the next round (block +20 of the file, event0 = the order).
- **Scripts** (brain.gd): 0015 choose_command (block +34, variables put aside, r0 = is commanding), 2020 order_of, 2021 give_command (only leaders, else a fault), 2022 order_done, ask 8, 20, 25, search 17.
- **For the player**: a function for each command of the menu (`attack_enemy` .. `everyone_go_nuts`, `to_all(number)`), `can_command`, `asks_whom`.
- data/battle/commands.json, made by `tools/export_commands.py` (file 206 of the disc, table 0TPA): price, whom, time, forbidding ailments, hits with effects.

Measured: Ganz's Circle Song in e2. The recording does not hold how many HP they can have (the saved game has them at a higher level), and his script chooses by HP in percent; the recording brain_e2m is e2 with `most` for Jack, Ganz and Ridley (150, 280, 190, from what the song gave them: 30, 56, 38 = 20 %). Both checks read `most` and set the gauge to 100, since it is not recorded either. `brn.sh brain_e2m`: 1154 of 1156 without dice, 23 of 29 with (e2 as recorded stays 1094 of 1157, since there his HP are above 100 %); all rounds of 2#0 are right, the end of the command included.

Not there, said plainly:
- Black Magic Song has no figure: its effect comes 55 rounds after the command took hold (`HELPER`). The other commands: "Volty, ailments and effects" below and _links.md (work notes, not in this repository).
- whether a companion knows a command (bits +4c of his body) is not asked.
- what the orders make the PLAYER's fighter hear (Order_Update's doubts) and the end of Cure Friend and Backup when that one is gone.
- `fol.sh e2` 2#0 now loses the script once (round 101): the check does not know how long ago the last command was and lets him give one. Movement and time are unchanged (136 of 139).

### Ways around walls

fighter.gd `_around_walls`, `_walls_between` = Movement_SteerWalls (203ab650) and Room_CrossWall (203cdaf0), before the way around others as in Movement_Steer (203abed0). Only for walks of scripts whose bits have 2 (walk_to, walk_to_point, walk_forward now hand their bits on). Not for the walk up to an attack: which bits that walk has was not read. No recording has a wall in the way: checked only that nothing else changed (fol, brn, stride as before). When he comes exactly square to the wall the original gets a huge number, here the way along the wall is 0.

## What is seen and heard of a fight

Step 9 of the battle plan. All of it is made from the files of the disc by `tools/export_fight_show.py` (into new files: `data/battle/held.json`, `data/battle/marks.json`, `data/flat/`, movements of four figures in `data/moves/`); run it once with `RADIATA_DISC`, `RADIATA_ISO` and `RADIATA_DECOMP` set.

| what | file | rules from |
|---|---|---|
| Weapons and shields in the hands | `port/weapons.gd` | `Worn_Switch`, `Worn_Attach` |
| Moving flat pictures: bars, digits, words | `port/flat.gd` | `Animation_Step`, `Animation_Advance`, `Sprite_Write`, `PartBar_Set`, `PartNumber_Set` |
| Bars, numbers, sparks, noises, the way of a blade | `port/fight_show.gd` | `PlayerBar_*`, `PartyBar_*`, `Fight_ShowNumber`, `Fighter_LoseHp`, the end of `Fighter_TakeHit`, `HitSpark_Make`, the scripts of the movements |
| Figures that only show something: the mark on the target, sparks | `port/mark.gd` | `Figure_Create`, `TargetMark_*`, `Object_FaceCamera`, `RandomSpin_Update` |
| R1 holds the target | `fighter.gd`, `pick` | `PadBrain_Update`, `PadBrain_PickTarget` |

**Weapons.** A weapon is a figure of its own (3001 to 3186). It hangs without turn or shift on the node "Weapon", "Shield" or "Acceso" with two digits: the kind of weapon, and the top two bits of the thing's last word (a second weapon of the same kind: Requiem hangs on `Weapon11`). In 1,038 saved fighters of the original every weapon hung where this rule says.

**Bars.** The original shows HP and volty of the one who is led, and portraits with a thin bar for the others of the party. **It has no bar and no name for enemies.** Below 30 percent HP the bar blinks. Places count from the middle, 448 lines high, laid out for 16:9; on a narrower picture both groups move inwards. The digits come from the same sheet.

**Numbers.** White for what enemies lose, red for the party, the word Miss for a miss. They stand for 31 rounds, Miss for 38.

**Mark on the target.** Yellow on the ground while the game picks the target, red while it is held. R1 (Tab on the keyboard) holds the target or lets it go; it is let go by itself when the target is defeated or another one was picked.

**Blows.** Spark and noise by what became of the hit: miss 11, guarded 43, guard broken 45 (hexadecimal), else what the attack brings. Three guarded hits in a row give a blue, pink and red spark. A critical hit makes the picture brighter for 5 rounds.

**Noises of the movements.** Command 75 in their scripts: the swing of the weapon and the voices, from the person's own set. The way of a blade is figure 4002, called by 576 attacks and always by the same row of commands, so it is read as one pattern and not by the script machine.

### Checked

`port/show_check.gd -- 142:1023,1023,1020 1500` lets a fight go by itself and counts numbers, sparks and noises. Bars, mark, numbers and sparks were laid beside pictures of the original's fight.

The checks of walking, hits, minds and scenes give the same numbers as before.

### Missing

* Trails between two nodes (command 37, 6 movements only), what a script stops (76).
* Ailment signs, the display of hits in a row. (Calls and the mark of a command: _fmenu.md (work notes, not in this repository).)

### Taken as likely, not proven

* While the world stands still for a blow bars, numbers and sparks wait; only the time until a number appears runs on (Time_DrawStandstill, HitNumbers_Update).
* The brighter picture of a critical hit is even for 5 rounds; whether the original fades it was not read.
* Names 26e1 to 26ea in command 75 are taken as the fighter himself.
* Steps of fighters sound as those of people outside.

## Step 6: how a fight ends and what it brings

- `fight_end.gd`: the end rules of command 16 (FightEnd_Test, EndByNumber_Test, EndByRule_Test): won, lost, third, and the player's own fighter defeated, asked in this order. The result (100h, 200h, 300h, 400h + number of the rule, 8000h by flight) goes to `days.win()` and is what the scripts ask for. Time left is variable 30. `flee(fight, side)` lets a side run for the nearest wall (Room_NearestEdge) for a second; the Flee Ball calls it.
- `records.gd`: everybody's own HP, level, experience, money, ability, affection in `state.records` (whole numbers and names; made at the first use). Fighters use it directly, so HP stay after a fight. Scripts read and set it (values 0-3, 6, 7, 9, c, d, 14, 16, 17, 43, 44, 48).
- `rewards.gd`: Reward_FighterDefeated and Fight_CountUp. `state.marks`: things people may leave (command 19, bit 5).
- `result_show.gd`: the winners cheer, one of the three cameras of the scene script comes round whoever made the last defeat, then the page: experience runs into the bars, levels, abilities, link, attacks, what did not fit. How it looks: `result_page.gd`.
- `field.gd`, `_game_over()`: the one place for the game over; it ends at the title.
- Data: `tools/export_rewards.py` writes battle/rewards.json, battle/attack_names.json and moves/N_4_*.json.gz.

Checked with `reward_check.gd -- FILE` (records of people out of saved games of the original):
level by experience 534 of 630; 93 of the others are one memory image in which all records are still 0, 3 come from images taken for experiments with levels. Numbers after levels 199 of 211: 5 of the rest are Jack with 50 HP and 6 of each value more, 7 are in the images of those experiments; not explained further. All 98 steps to level 99 for persons 1, 2, 3. Made-up fights: won, leader down, game over, time limits as in 502.14 (304h after 1800 rounds) and 502.30 (204h), a companion falling, flight of both sides.

Missing: effects 64-69 and 117 on rewards (variables are there, nothing sets them); choosing what to throw away when the bag is full (it is only told); the cross-fade before the cheers. The rewards themselves were compared with the code, not with a recorded fight of the original.

## Volty, ailments and effects, the menu in a fight

### Volty (volty.gd, blast.gd)

From Fight_WorkOutHit, Fighter_AddGauge, Fighter_ShareGauge, Fight_AskForBlast, Fight_CanBlast, Fight_BeginVolty, Fight_WaitVolty and PadBrain_*.

- One gauge from 0 to 100 for a side: Jack's side fills his, others that of their leader. Hits given and taken fill it; parts of a point are kept. It stays in the record (`volty`) for the next fight; fights without consequences begin with 50.
- Square in a combo: the volty blow (attack 10, movement 75) for 10 points. Square with cross: the volty attack (attack 12) when the gauge is full, Jack only with the one he has learned for his kind of weapon. Keys: V; V with space.
- The volty attack: everybody stands still, the movement of set kind 4 is played, the hits come at the times of its script (tools/export_blasts.py: 35 files `F_4_N.json` in data/battle/moves), then the gauge is empty. The original shows a scene in a place of its own with cameras and doubles: missing.
- Script-led: `can_volty`, the command Use Volty.

### Ailments and effects (effects.gd)

From Ailment_*, Fighter_TakeHit, Effect_Start and Effects_Update. Nine ailments with chance, resistance, length, what they forbid (attack, guard, command, things), what ends them; poison and fire take HP, paralysis and freezing hold, confusion turns the stick and the target. Effects with a time, once, from hits, worn things, abilities, things and commands. What is asked for and not there is counted in `PortEffects.unknown`.
Abilities are read from data/scripts/trade.json (tools/export_trade.py). What worn things add for good to the values belongs to the record's `_bonus` (bonus.gd).

Commands work through the same effects: Power Injection, Fast Speed, Endurance, Last Resort, Heaven's Gate, the songs, Stop; Earthquake with a helper figure (_links.md (work notes, not in this repository)).

### The menu (fight_menu.gd, fight_thing.gd)

From BattleMenu_*, PeopleList_Fill, CommandList_Fill, Fighter_UseItem and Motion_UseThing.

- L1 (C on the keyboard), only while the leader stands or walks. The fight stands while it is open. Commands if flag 13f is on and he leads, else things; L1 goes on from the commands to the things; things only with flags 1b9 and 1ba off.
- To whom (last line: all), which command (known by flag 3b6 + number, grey when the gauge is too low), about whom. Things: which, on whom (his side and the enemy aimed at) or at once for all.
- The thing is gone when he begins. He plays movement 15, or 65 when it is thrown, after turning to the target; a hit makes him lose it.
- Flee Ball: 90 percent, 100 from six levels above; then `fight_end.flee`.
- Names of the commands: data/battle/command_names.json (tools/export_command_names.py).
- Triangle opens the big menu. `press_talk()` ends a fight as won, for tests only.

Not as measured in the original: when the effect of a thing arrives (55 rounds as the helper of a command, or the end of the throw). Missing: the damage of thrown things, what the companions say.

### Checks

- `volty_check.gd -- brain_v1.json`: 56 questions, none wrong. Against a recording of the original 15 of 15 hits fill both gauges alike; buttons, ailments, commands, the volty attack with the four kinds of weapon only against the rules as read.
- Recording brain_v1 with stride_check: the volty blow begins in the same round (68) and for the same price; the same movement and time until an enemy hits him in round 94, which that check does not play (82 of 239 rounds the same over the whole).
- `fight_menu_check.gd`: every page of the menu in a fight without pictures. `fight_press_check.gd`: in a played fight with companions and enemies acting, by the controller's button; the fight stands while the menu is open.
- As before the change: strides (w1 w2 w4 b3 all, b1 153, b2 164, g2 167, g3 98), hits 28 of 29, minds 1144/1147, 1094/1157, 1154/1156, scenes 506:5 and 502:28 with their fights, saving, menu.
- Not compared with the original: ailments, effects of commands and things, the menu, the volty attack.

## What comes behind a fight, the game over, the lessons, the story with real fights

### From the code
- Beside every fight runs script 1 of a scene of file 187. The last word but one of command 16 says which scene: 0 or 1 every usual fight, 2 the practice fights of 800.3, 3 (404.2, 424.5, 811.2) the same with another camera, 4 (660.3, 708.7, 760.11) the same and a star in the room that breaks by the HP of person 162, 5 to 7 the three lessons (500.7, 506.14, 513.8).
- Script 1 of the usual scene: result 100 the victory; **400 script 10, the game over**; everything else (2xx lost by a rule, 3xx, 8000 fled) the music goes, 30 rounds to black (e0e0e0 when somebody fled), then the field. No pose, no page.
- **205 is no game over.** The rules (12)(5)(0) belong to duels: scene 805.1 asks for "last fight 200", lets Jack say that he has lost and goes on. Against creatures the rules are (12)(0)(36), without a rule for losing: Jack's fall is 400. FightEnd_Test (203bf700) goes through the lists win, lose, third and only then asks for 400. Story fights without a rule for losing end the game as well; those with one (10, 3, 5, 14, 37 ..) go on to their scene, which asks for the result.
- Condition f (Cond_LastFight 2c84c0): 8000 alone asks whether somebody fled, however it ended; else bit 15 counts only when it is asked for. The port did not know the first case.
- Window 9, order 7: byte 2 of its fourth word is the kind (1 a note, 2 and 3 a question), byte 3 the row the hand begins at. The port took bit 0 of byte 3 for "has answers".
- Usual motions from 1e (hex) on are those of the sets for fights (table 34fe78, MotionWish_Split).
- docs/ of the decomp say that 107 scripts of rooms start the game over themselves; those are script 10 of their own scene files.

### What there is
- `tools/export_fight_scenes.py` (in SETUP.cmd) writes `data/battle/scenes.json` (all seven scenes with their lines), `data/battle/mark_2171.json` (how solid the parts of the big words are) and the movements that were missing (`1083_1_3`, `1102_1_1`).
- `port/fight_scene.gd` (PortFightScene, a PortPeople of its own beside the fight): commands 0a, 52, 67, d0 (brain and mind), d6 (message 1), the values 0, 1, 0a, 0b, 3e, 3f of fighters, somebody who joins in the middle (`PortFight.enlist`).
- Game over: figure 4175 with movements 15 and 16, music 22h, the camera 8 m above Jack turning round him, 120 rounds, a button, 90 rounds to black, title. Size and place of the words are measured in one recording of the original, as is the slow turn; the code of their own view is not read.
- Lessons: all topics play, that of the links too (_fmenu.md (work notes, not in this repository)).
- `result_show.gd`: 30 rounds without a pose for a lost fight, near white when somebody fled.
- The test fight (`fight=`) has the rules of creatures now, so it ends in the game over.

### Hooks in shared files
field.gd (`_play_beside`, `_game_over`, `to_title`, signal `ended`, the block in `_fight_round`), fight.gd (`scripted`, `forbidden`, `everybody`, `enlist`, `brain_for`), fighter.gd (`stays`), fight_show.gd (`_orders_of` reads who has joined), mark.gd (`show_before`, `mark_FILE.json`), people.gd (`to_title`, window 9, copies have the figure of their person), message.gd (`first`), days.gd (`fight.scene`), scripts.gd (condition f), actor.gd (`USUAL` 31 to 36), moves.gd (`add` keeps the movement that runs), fight_end.gd (`WILD`), main.gd.

### Checked
- `port/over_check.gd` (`-- hp` for the first part only, `-- 500:1 506:0 ..` for single topics of the lessons): a fight against creatures lost, title 302 rounds later; a duel lost with 205, scene 805 speaks and gives him back with 1 HP; HP after a won fight stay (33 of 89) and scripts read them; after a night (800.5) 89 of 89; the last scene 808.1 ends at the title; lessons 500.7, 506.14 and 513.8 begin, their topics end, 500.8, 506.18 and 513.9 follow. 0 WRONG. The lessons are begun by the order of their scene alone, not by playing the scene.
- The story robot (`FIGHTS=1`), human side, from a kept state behind 650.7 to 808.1, the last scene, with real fights: Cepheid, Cepheid and Gil (651), Gawain (652.2), Parsec (654.9), Gawain (659.1), Aphelion (660.3, ended by the third list, 30c). Each began, ended and led to the right scene. The robot's side has full HP and 900 attack in every round, so this says nothing about how hard they are. Both sides from the beginning: _tale.md (work notes, not in this repository).
- Unchanged: stride w1 149/149, b1 150, b2 162, b3 147, g2 165, g3 97; harm 28 of 29; brains 1144/1147 and 1094/1157; save_check and menu_check 0 WRONG; scene_check 506:5, 502:28 with fights.

### Found on the way, needed by the story
- The robot had to talk to Jasne: she is person 89 (decimal). She sets 119e.
- `tools/export_move_numbers.py` (in SETUP.cmd) writes `data/moves_numbers.json`: numbers that movements hold for scripts (track kinds 28 and 29, Player_AskNumber). 366 places in the scripts ask for them (command 36, question e: is the hand at the cup yet?); the port answered 0, and 656.2 stood still for ever.
- Room_SwitchUpdate (271a40): people a scene has brought come along into the next room; with bit 1 creatures, things and copies that hang on nobody go. The list of who is on stage stays as well. The port sent everybody away, so later shots of long scenes lacked people.
- A usual movement without bit 0 waits until the ordered ones are over (MotionWish_Take). The port broke them off.
- Scene 656.2 keeps the clock in v0 and puts it back from v9, which holds "wide picture" by then: the day becomes 0. That is how the script reads; whether the original shows it was not looked at.

### Missing, or not known
- Fight scene 3 plays as scene 1: only its camera at the end is different. The cameras of the victory of scene 1 are not those of the original.
- What the lesson does with HP is in port.md, "The lessons".
- Of the messages of d6 the 3 (slow stands) and the 7 (a link begins) do nothing; 2 (no shouts): _fmenu.md (work notes, not in this repository).

## Missiles (missiles.gd, class PortMissiles)

Missiles, and the casting of big spells and miracles. What the first version lacked (miracles, the launch from the staff) is in "Miracles, the mage's three balls" below.

### What the original does

From Cmd20_Actor, Cmdd0_FighterAct (002dc9c0), MissileBody_SetUp (203ad600), Missile_GetHit (203ad400), MissileTouch_Update (2039fda0), MissileTouch_HitAll (2039fa20), Fighters_KeepTouchedByMissile (203b6800), and the scripts themselves.

- The script beside the movement of an attack calls a figure (4001 to 4299) at a set time, puts it at a node of the sender (`MagicPoint` of the weapon in his hand, a hand, a `DummyBox`, or his feet), turns it the way he looks plus extra angles (a mage's three balls: 0, +45, -45 degrees), and makes it a missile with command d0: body 402 and touch 602 in place of a fighter's. Then it starts script n of kind 2 of the figure's own file.
- The missile has no values of its own. It takes over from the one who shot: the attack he is playing, his values, his gauge, his target, and whether he is confused. Its hit is blow n of that attack (byte 6 of d0; with bit 2 counted on from the blow the owner strikes just now). So damage, element, push and effects come from the same table as a blow, and the hit goes through Fighter_TakeHit in the name of the one who shot.
- Whom it may hit is the attack's own rule (0 the target, 1 the shooter, 2 all but himself, 3 the other sides, 4 his side); of those, whoever a striking shape of the missile's figure touches. Unlike a blow there is no test of the angle. The shapes strike while bits 22 and 23 of its body are on: set by the sender (`body_bits`), or by the script of the figure's movement at set times (a burst strikes from 10 to 150, a healing stone from 55).
- Its own script is always of one make: a movement, one `move` (way 5, a push along its own axes by so much a picture, with change, least, most and length of the way; or way 3, a throw with speed and gravity by the second, an angle upwards and a bounce), sometimes a `look_at` that turns it towards the target by so much a picture, then a loop until a hit has landed (guarded ones count), until it is 10 or less over the floor, or until the way is over. Then its last movement, what it leaves behind (a burst: a missile of its own at the same place, 17 scripts), and it goes when that movement is over.

### What is built

- `tools/export_missiles.py` reads these rows as patterns and writes `data/battle/missiles.json` (sent: set of movements -> movement -> rows; figures: file, striking balls, scripts, striking times) and `data/battle/missile_marks.json` (colours of their parts, in the form of marks.json); movements of figures that were missing go to `data/moves/F_5_1.json`. It needs RADIATA_DISC, RADIATA_ISO and data/battle/moves of export_battle.py. On the disc: 1,575 calls of figures in 413 sets; 500 of them are missiles, in 264 movements (attacks 25 to 34, the big spell 14, the volty blow 75 and others); 100 figures. 10 scripts have a `move` of another way than 3 or 5 (way 4, follows somebody, in the ones looked at); they are kept as figures that stay where they were put.
- `missiles.gd`: `watch` sends what a fighter's movement calls between the time of the round before and now, `step` moves each by pictures (two a round), turns it, tests its balls against the shapes that can be hit (the same test as blows.gd), lets the victim `take` the hit from the owner, ends it as its script says and makes the bursts. Numbers, sparks, the gauge and defeats follow by themselves, since it is the same `take`.
- Hooks in shared files: fight.gd (a variable, made in `begin`, `missiles.watch(f)` behind `a.note()`, `missiles.step()` behind the sliding, `missiles.show_between(u)`); mark.gd reads missile_marks.json beside marks.json.

### Checked

`magic_check.gd -- h2.json` (well under a minute; not timed):

- **Against the recording h2** (the only one with a missile: Genius, person 8, attack 0, three balls of figure 4069 at time 62 of the movement, 30 a picture, turning 2 degrees a picture). Sent in round 173 from where he stood, with the standstills of the recording: the enemy 1159#1 is hit in round **186 for 39; the original 186 for 38**. The second enemy (1159#0, hit by a side ball in round 185 in the original) is hit in round 187 here: 2 rounds late, counted WRONG by the check. Here two of the three balls reach 1159#1 in the same round; the original took HP only once. Not explained: the balls here are placed at his right hand and not at the `MagicPoint` of the staff, and the box of the figure (60 x 105 x 30) is taken as a ball of 60.
- **A fight by itself** with the minds on, 900 rounds: 22 sent, 1 to 4 hits by Genius on enemies, in one run 4 healings of himself (attack 1, figure 4043): his script chooses shots and help without anything new in brain.gd.
- **Every row of the file** sent once: 500 rows, 538 missiles with what they leave (204 pushed, 194 that stay, 102 thrown); all are gone in the end, the last ones only by the limit of 1,200 pictures (pushes without a length of way that hit nobody).
- As before: `harm.sh h1 h2` 28 of 29, `brn.sh e1 e2` 1144/1147 and 1094/1157, `stride.sh` g3 98 of 119 (w1, b1, b2 ran, their lines were not read), scene_check 506:5,502:28 with its fight ends. **Not run again:** fol.sh to its end, stride b3 g2 w2 w4, save_check, menu_check.

### Not as the original, said plainly

- The floor is the height of the sender's feet, not the ground under the missile; one that begins on the ground is not ended by the floor rule (in the original these scripts ask the same question; why they do not end at once there was not read).
- The missile's shapes are balls around its place, without the pose of its figure. Attacks only for those on the ground (bit 5), the place of the spark on the body (MissileBody_SetHitPlace), the standstill of the world for a hit, sounds of the figures' own scripts, trails (`actor_effect`), the bounce of a throw: missing.
- `move` way 4 (10 scripts) and what a missile's script does besides the pattern (waits before it flies, second pushes after the end) are left out.
### Settled since

- **"Basis must be normalized"** in actor.gd `show_between`: also on main without this work (2,608 times in the same fight). A part of a figure shrunk to nothing has no turn to glide between; such a part now takes the new pose at once. Gone in the film run.
- **Why the original took HP once when two balls arrived**: not by a rule. Fighter_IgnoresHit (203978a0) and the hit memory (HitMemory_Has/Set, 20393dc0/20393e10) are kept for each attacker, and each missile is an attacker of its own; Fighter_TakeHit writes `HitMemory_Set(victim, again time of the hit, the missile)`. So two balls may both hit. The difference must be where the balls are: they start at `MagicPoint` of the staff and look the way THAT node looks, plus 0 and +-45 degrees, not the way the mage looks. Here they start at the hand and take his heading. The launch from there is built (below).

### Spells and miracles (spell.gd, class PortSpell)

From Fighter_BigSpell (2039a620), Fighter_Miracle (2039a3f0), Spell_Time (2039a5b0), Motion_PrepareSpell (20391fd0), Motion_BigSpell (20391f20), the spell part of Fighter_MindUpdate (20398590), BattleScript_Attack (203deea0), AiMove_FromHit (203862d0).

- **Who has what** is in the attacks already: attack 14 of a set is the big spell of a staff (20 people: 33 to 50, 1088, 1138), attacks of kind 6 and 7 are miracles that attack and that help (13 priests, 53 to 69, 26 miracles; theirs stand at movement 14, 33 and 34). `tools/export_spells.py` writes `data/battle/spells.json`: people (element, whom, hits and effects, number of the miracle's script) and, for each set, from which time of movement 13 the preparing counts (its order 0d) and where that movement is put back (command 24): mages count from 1 and go round 60 -> 1, priests jump 32 -> 72, count from 73 and go round 112 -> 73.
- **Scripts** (brain.gd): `attack` with a sort that leads to -2 begins the big spell with the level of `spell_level` (202a, new), -3 the miracle of the movement chosen; sorts 104 and 105 and ask 10 leave miracles out during the pause. The list of moves was there; it now also keeps the movement.
- **Casting**: level by LUK (2 from 71, 3 from 161; 0 = by chance up to it), time 0, 60, 120 pictures less effect 59, a miracle 120 less effect 60. Movement 13 until its order, then the time counts while he turns to the target; he lets go with movement 14 when the time is over and he faces the target, or 600 later. After a miracle 210 pictures of pause. A hit drops it (`_drop_all`). `state()` says 14/15 and 16/17, so `doing` answers 7 and 6 as the scripts expect.
- **Effect of the big spell**: what the script of movement 14 sends goes through missiles.gd (20 sets have such rows) and hits by attack 14 of the caster.
- **Effect of a miracle**: `miracle.gd`, below.
- Hooks: fighter.gd (`spell` variable, `spell.tick` at the start of `act`, `drop` in `_drop_all`, `state`, `can_attack`), brain.gd (`_attack`, `moves_of`, 202a, ask 10), fight.gd (`PortSpell.set_up` beside the blows).

Checked, `magic_check.gd` part 4: a mage and a priest in the places of two companions of h2, 1,500 rounds by their own scripts: in two runs mage 34 casts 5 and 6 big spells, its figure 4136 hits 13 and 14 times; mage 39 casts 7, figure 4012 hits 35 and 9 times; priests 54 and 60 let go 1 to 4 miracles. **No cast of the original was recorded**: nothing here is measured against the original; times and levels are as the code reads.

Rows of a script that depend on the level of the spell: `missile_names.gd`, check `missile_places_check.gd`.

## Miracles, the mage's three balls, where a staff lets go (miracle.gd, missiles.gd)

### Where the game finds the script of a miracle

`Fighter_MindUpdate` starts "script N, kind 2" for the priest when he lets go; N is +c of the attack (byte `ma` of our attacks, 10 to 12). `Script_Start` (002c6390) asks `Script_File` (002c6010); for kind 2 that is `Actor_FileEntry(person, copy, 2)` (00283360): piece 2 of the one file that is loaded for the actor (`PersonFile_Data`, the person's file part 7, the piece named in +26 of his entry), and in it entry N (`Pack_Entry`). In a fight the loaded piece is plan 20. So the miracles are the scripts 10, 11, 12 of kind 2 in plan 20 of the priest's own file. `export_people.py` had them all along: `data/scripts/people/N.json`, "20" -> "2". (Script 1 there loads the figures, 15 is the volty scene. That plan 20 is the one of a fight was not read in the code that sets +26; it is the only plan that holds these numbers, for all 13 priests.)

### What the scripts do

All 26 are of one make (0 commands outside the pattern):

1. wait 60 pictures; end if he no longer plays movement 14;
2. figure 4175 at himself, movement 4 (a glow, only seen);
3. `fighter_list` (Cmdd2_FighterList, 002db810): 1 = his side with himself, 3 = the target of his blows, 4 = the one his battle script has in mind; only people and creatures who live;
4. for each of the list, one each picture, from the last to the first: a figure is put on him (two of them 180 and 250 above the feet) and made a missile of the priest with that one as target, blow 0, striking shapes off; then its movement 1, or its own script.

The figures: 4080 to 4083 stay and strike by the script of their movement (a ball of 300 around the target, from picture 35 or 70 to 180 .. 280): the attacking miracles, whose attack hits the other sides. 4058 and 4063 stay with the target (`move` way 4), wait 60 pictures and leave figure 4043 there, which strikes from picture 55 of its movement: the helping ones, whose attack hits only the target. The hit is blow 0 of the miracle's attack in the name of the priest, through `take` as every missile.

So from letting go: 30 rounds until the figures come; damage 18 or 36 rounds later (4082/4083, 4080/4081); help 59 rounds later.

| priest | movement | script | for whom | figure | what the hit gives |
|---|---|---|---|---|---|
| 53 | 14 | 10 | his side | 4058 | 35 % HP |
| 54 | 14 | 10 | target | 4082 | damage, ailment 3 |
| 54 | 34 | 11 | in mind | 4058 | 70 % HP |
| 55 | 14 | 10 | target | 4080 | damage, ailment 2 |
| 55 | 33 | 11 | target | 4082 | damage, ailment 3 |
| 55 | 34 | 12 | in mind | 4058 | 70 % HP |
| 56 | 14 | 10 | target | 4081 | damage, ailment 6 |
| 56 | 34 | 11 | in mind | 4058 | 40 % HP |
| 57 | 14 | 10 | his side | 4058 | 20 % HP |
| 59 | 14 | 10 | his side | 4063, 250 up | cure |
| 59 | 34 | 11 | in mind | 4058 | 70 % HP |
| 60 | 14 | 10 | target | 4083 | damage, ailment 9 |
| 60 | 33 | 11 | target | 4080 | damage, ailment 2 |
| 60 | 34 | 12 | in mind | 4058 | 40 % HP |
| 64 | 14 | 10 | target | 4081 | damage, ailment 6 |
| 64 | 34 | 11 | in mind | 4058 | 40 % HP |
| 65 | 14 | 10 | target | 4081 | damage, ailment 6 |
| 65 | 33 | 11 | target | 4080 | damage, ailment 2 |
| 65 | 34 | 12 | in mind | 4058 | 40 % HP |
| 66 | 14 | 10 | his side | 4058 | 20 % HP |
| 66 | 34 | 11 | in mind | 4063 | cure |
| 67 | 14 | 11 | in mind | 4058 | 40 % HP |
| 67 | 34 | 10 | in mind | 4063, 180 up | cure |
| 68 | 14 | 10 | in mind | 4058 | 40 % HP |
| 69 | 14 | 10 | target | 4083 | damage, ailment 9 |
| 69 | 34 | 11 | in mind | 4058 | 40 % HP |

All 26 do it here: `miracle_check.gd -- h2.json` puts each priest in the place of a companion, makes him pray and compares with the attack's own numbers: **26 miracles, 0 WRONG** (HP in percent of the most for everybody of the list and nobody else, the cure takes a poison away, the attacking ones take HP from the target; the ailment comes by its chance). Against the rules as read, not against a recording: no miracle of the original was recorded.

### Built

- `tools/export_miracles.py` -> `data/battle/miracles.json` (people: the pattern of each script; figures and marks as in missiles.json, for the 8 figures of miracles). It has to run after export_spells.py; SETUP.cmd does so.
- `port/miracle.gd` (PortMiracle): `watch` sees a priest let go, `step` counts the 60 pictures, makes the list and puts the figures. Held by PortMissiles; no hook of its own in fight.gd.
- `missiles.gd`: `put` (a figure on somebody as a missile of another), a figure that stays with its target (`follows`), one that leaves something in the middle of its movement (`wait`), `waits` (pictures until it begins).
- **A mistake of missiles.gd found on the way:** a missile only had a movement when `data/moves/FILE.json` existed, which is so for 2 of the figures. All others were over at once: the 194 "that stay" never struck (healing stones, bursts). Missiles now count their movement themselves from the lengths in `moves/FILE_5_1.json`; figures without a body (4080, 4081: only lights) work too. In `magic_check` part 4 the priests now heal (HP gained 241 and 137; before 0).
- `export_missiles.py`: `figures_of` (shared with export_miracles), and three more things in the pattern: `follows`, `wait`, `late`. **missiles.json itself was not written anew** (others read it); until SETUP runs again, miracle.gd lays its own newer figures over those of missiles.json, and rows of one moment are taken a picture apart in their order.
- Hooks in shared files: mark.gd (reads the marks of miracles.json; and the line `_moves.time = now` that the merge had left in `_paint`, where `now` does not exist, is back at the end of `show_between`: without it nothing of the port compiled).

### The three balls of h2: the cause

The recording does not say whom the mage aims at. `magic_check` took the LAST one hit (1159#1) as his target. With the FIRST one hit (1159#0) it is as the original: the middle ball reaches 1159#0 in round 185 (original 185) and defeats it, one side ball passes 1159#1 on its way and hits it once, in round 185 (original 186), the third finds nobody. With the other target (`AIM=1`) the old result comes back: 187, and two balls on 1159#1. So nothing was wrong with the rule that two missiles may hit one enemy; the check aimed him wrongly. `magic_check` part 1 now also counts how often each one is hit: **0 WRONG**.

Read on the way and built:
- The three rows stand behind each other with a `pause` between: the balls are made at pictures 62, 63, 64 (37 such groups on the disc).
- They are put at node `MagicPoint` of the staff, which is a figure of its own on the hand (`Weapon70`). `tools/export_magic_points.py` -> `data/battle/magic_points.json` (21 staffs; 54 to 109 along the staff). missiles.gd puts the missile there.
- `look_at` way 9 names the part "MagicPoint" but no actor, so it asks the MAGE for that part (Cmd2d_LookAt, Follow_FindMatrix, Scene_FindByName). His figure has no such node (it is in the staff). As read, the turner then gives up and the ball keeps the turn it has. Here it gets his heading plus 0 and +-45 degrees, as before; with that the recording fits. What turn a new figure really has was not read.

Left: 1159#1 one round early (185 for 186).

### Not done

- No cast of the original recorded (big spell or miracle): times of casting are as the code reads.
- Of a miracle: the calls d6/d7, part_scale of the figures by the target's size, the sound, the glow's second layer (movement n.8).

### Marks in a fight: the star cut by the ground, the pink area

**The star.** The original tests the depth for marks like for everything else. `Mesh_WriteTests` (20e820) copies the screen's TEST into every mesh; only bit 2 of mesh `+798` ("always drawn") lets the test pass always, and no code in the whole disassembly sets that bit (`Mesh_Init` clears it; the other seven users of `+798` touch bits 0 and 1). The parts of a mark that are see-through do not write depth (batch row 8.w = 1 in the files of 1997, 1998, 2039, 2065), as here (`depth_draw_never`). So nothing about the depth was changed.

The fault was the place. `Fighter_TakeHit` makes the spark at `+320` of the one who is hit. `Touch_HitAll` sets it to the point of his body nearest to the striking shape of the attacker; `MissileTouch_HitAll` (2039fa20) to the point nearest to **the missile**. Here a missile's hit took the feet of the one who shot: from far away that gives a point low on the body's ball (measured 9 to 14 above the ground on Hunterwolves), so the star stood in the ground and lost its lower half. Now `missiles.gd` hands the missile's place on (`d.from`) and `fight_show.gd` uses it. Measured in a film of fight 142 with a mage: sparks of spell hits before at heights 10 to 15, after at 73 to 75; blows of weapons 61 to 71 before and after.

Not settled: a star at chest height still dips into the ground with its lowest points, here and, by the code, in the original. Whether the picture of the original shows the same was not compared point by point.

**The pink area.** Not Jack's swing: `port/mark_look.gd` draws every movement of a mark (rounds 2, 5, 9, 14); all 15 of figure 1998 (the way of a blade) come out yellow with their picture. The only pink thing found is the Stone Javelin of the mage (figure 2018, node `StoneJavelin`): its movement 4 colours it 1.2, 1.2, 1.8 over a brown stone picture, which is what its file says. The flat, strong pink of the film could not be made again in four films of the same fight (0 pink pixels), so its cause is **not found**; the javelin is a suspicion only.

    godot -s port/mark_look.gd -- FILE OUT.png [MOVEMENT..]

### Other
- Jack has no spells in the original: his four sets of attacks hold attacks 12, 25 to 34 and 75, kinds 0 and 2, and he is not in spells.json.

## Physics of fights: time bases, throws, long fights

### The time base, and what the recordings are

* The original counts time with a step (1 = 1/60 s). A fight proper runs at 30 pictures with step 2 (`fight-course.md`, "30 or 60"); opening, menu and result at 60 with step 1.
* Our recordings are of the engine running every round with step 1.0, 60 rounds a second; a record is two rounds. Proof: movements go on by 1 in some records, which step 2 cannot give.
* So everything the original counts with the step fits a round of 1/60 s in the port. What it counts **per picture** runs in the recordings, and in the port, twice as fast as on a PS2.

| What | In the port | The original | Verdict |
|---|---|---|---|
| Gravity, drag, grip 0.74 of a throw (`throw.gd`) | each round | whole steps of 1/60 (`Throw_Step`, `Throw_Slow`) | same |
| Landing and bounce (`Throw_Update`) | looked at each round | once a picture | same at step 1; on a PS2 up to 1/60 later, and the braked bounce round is two steps long |
| Hits in a row 75, guarded 45, just guard 60, through 30, up again 20 (`fighter.gd`) | rounds | less the step (`Fighter_MindUpdate`: Dn, Tick) | same |
| "Again" time of a blow (`_struck`), of a missile (`Missile.struck`) | once a round | less the step (`HitMemory_Update`) | same |
| Standstill of a hit (`still`) | rounds | 1/60 s (+18 of the hit) | same |
| Flinch times (table 3f3200), glide times | rounds of the movement | times of the movement | same |
| Cross twice 18, guard delay 4, square 6, veer every 90 (`PadBrain_Update`) | rounds | less the step | same |
| Target kept 10 (`PadBrain_PickTarget`), detour 180, turn to target 2 | rounds | less the step | same |
| Lies 10, fades 30 (`Defeat_Update`) | rounds | 1/60 s | same |
| Camera by hand (push, limit, loss), `CLIMB` 10 of a flyer | each 60th | times the step | same |
| Missiles, miracles, helpers, preparing a spell | 1 a round (since the 28th) | times the step | same |
| Wish to guard of one led by a script (`_guard_in` 2 or 4) | rounds | **pictures** (+2c5, "counts rounds, not time") | PS2: twice as long |
| A wish of the movement gets through one round later (`_coming`, `_later`, `_wait`, dodge 0-1-2) | rounds | **pictures** (order of the calls) | PS2: twice as long |
| An axis of the stick that changes sides counts 0 for one round; stick pushed by 40 of 90 in one round breaks the walk up | rounds | **pictures** | PS2: twice as long |
| Guard time and marked time of a battle script (`brain.gd` `_guard_wait`, `_marks`) | rounds | **pictures** (+40, +37 of `BattleScript_Update`) | PS2: enemies guard twice as long |
| Spin of a leap into a link (`links.gd` `LEAP_SPIN` PI/3) | each round | **each picture** (`+= 1.0471976`), while the leap itself goes by the step | PS2: half as fast; for `prayer` |
| Shaking of the led figure (`PadBrain_UpdateShake`) | not ported | a sum per picture | - |
| Fight +56 (room loaded early after the result) | - | pictures | - |

**Decided and built: as on the PS2 for the computer's fighters.** `PortFight.picture()` is true in the first of the two rounds of a picture. In it the battle scripts think (`brain.think(2.0)`: their times go on by two, guard time and marked time count pictures, dice are rolled 30 times a second, not 60); the wish to guard of a scripted fighter lasts 4 or 8 rounds. The one led by hand is read every round as before (wishes, axis flip). `PortFight.recorded_rate = true` gives the pace of the recordings back; `brain_check`, `stride_check`, `harm_check` and `follow_check` set it, their numbers are unchanged. Still at the recordings' pace: the spin of the link leap (`links.gd`, for `prayer`: PI/3 a picture = PI/6 a round unless `recorded_rate`).

What that changes, measured with `blows_long.gd` (room ff, the party of four led by their scripts against three foes, 1800 rounds, seeds 1 to 10; what one fighter does in a minute):

| | attacks begun | blows with combos | guards | dodges |
|---|---|---|---|---|
| grunts 1023, the recordings' pace | 33.3 | 33.3 | 0 | 0 |
| grunts 1023, the PS2's pace | 31.3 | 31.3 | 0 | 0 |
| 1159, the recordings' pace | 16.6 | 16.6 | 0 | 0 |
| 1159, the PS2's pace | 16.1 | 16.1 | 0 | 0 |
| the party against 1023, recordings / PS2 | 18.0 / 16.5 | 32.3 / 29.8 | 8.1 / 8.2 | 6.1 / 4.9 |
| the party against 1159, recordings / PS2 | 11.7 / 11.2 | 22.9 / 21.7 | 6.6 / 5.5 | 6.1 / 6.5 |

So enemies attack 3 to 6 percent less often, companions 4 to 8 percent; guards and dodges move by up to a fifth either way, within what ten fights scatter. These two foes never guard or dodge.

### Throws (`throw.gd`), measured with `blows_check.gd`

`tools/blows_flights.py` takes every flight out of all recordings: 20 flights, 505 records (13 with a bounce; grunts, weight 0.9 and 1.0, the party thrown by a link). `blows_check.gd -- run/blows_flights.json` plays each with `PortThrow` and compares speed, state and height record by record.

| | before | after |
|---|---|---|
| records not the same | 135 of 467 | 6 of 479 |
| height in the bounce, mean / worst | 4.83 / 12.86 | 0.00 / 0.00 |

1. **The round of the bounce.** `Throw_Step` brakes a round in which he has landed like one on the ground: x and z times 0.74 and no gravity. The port let him rise with gravity at once: the bounce was 3.5 units lower, one round shorter and went a third farther sideways.
2. **A hit in the air** (`Fighter_BrakeFlight` with flies = 1): the flight goes on with half of the *new* push along the ground; the port halved the old speed and kept its direction. h2, record 187: (9.49, 0.58) becomes (2.58, -3.47) = half of 10 x 0.9 / 0.9 x cos 30.
3. The 6 records left are a flight during the standstill of a hit (half speed for three records): right in the fight, the check does not model it.
4. Five flights end beside a wall or a body; there only speed and height are compared.
5. `harm` h2, hit 185 was the one of 29 that failed. The list of hits, worked out from the recording, names as striker whoever stands best in line with the push; this push (0.5, 30 degrees) was the missile of 3#0, not the blow of 2#0. `harm_check.gd` now tries, when a hit does not fit the one named, everybody of another side who is sending a missile, with the missile's way taken from where the hit one went; and it stops comparing a defeated one when his way turns by more than 30 degrees (hit again in the air, which no HP show). 29 of 29.
6. **The first turn of a fall** found by that hit: one who is thrown down turns to the blow by 9 degrees in each of his own rounds. The port turned him once at the hit itself as well, which is right only when the striker comes before him in the round. A missile, or a striker who comes after him, hits when his round is over: one turn less (h2 186: -2.366 in the original, the port had -2.21, now -2.37). `fight.gd` notes for each fighter the round he has had (`done_at`).
7. **Standing firm** (effect 77, `knk` of `Fighter_TakeHit`): the push of the hit is dropped altogether (`Fighter_BrakeFlight` with "only drop"), not only the fall; in a volty attack only when he flinches. The port still pushed him.
8. **The heaviest** (weight class 0): `BodyRule_StandsFirm`: while they do not move they are not pushed out of others, a touch is only noted. Built into `_step`. That it holds all through a fight is from the code: the bit is copied by `Touch_Update` whenever +38 of the touch is 4, and +38 has two writers only, `Touch_Start` (2, made) and `Touch_Begin` (4, ready); it is the step of the set-up that `Fighter_ReadyStep` asks for (`Touch_Step`), a fighter takes part only when all six parts say 4, and `Touch_End` does not change it. No recording can show it: the fighters in all recordings have weight classes 3 to 8, none 0.

Not built: walking off an edge deeper than 100 (`Throw_Update` begins a fall with the way 0, -7, 5); states a to c (held in the air and let down) other than for flyers; `Throw_MotionSpeed` looks at the ground under the whole flight, `hurry` only at the height where he is (differs on slopes). On the ground the original adds the push to his own way and steps once; the port steps twice.

### Long fights (`blows_long.gd`)

`blows_long.gd -- RECORDING ROUNDS FOE..`: the party of four against three of each FOE, nobody led, the first half without loss of HP. Each round it notes: no number, leaps over 60, below or above the floor, outside the floor, in a wall (from its front, deeper than 3), in another body (deeper than 12), trembling (5 turns in 12 rounds), flights over 300 rounds, lying over 900.

Found, about 4500 rounds each (runs differ, the dice are not fixed):

| Room, foes | Found |
|---|---|
| ff, 1159 | in a wall 98 rounds (1159 thrown, 25.6 of 100); one leap of 69; in each other 32 of 140 for 2 rounds |
| ff, 1023 | in a wall 18 to 156 rounds (person 8 dodging, 34 of 60); trembling 190 to 300 rounds (dodging or striking at a wall); leaps of 78 to 84; once a flight that did not end (throw state 2, speed unchanged for 300 rounds; not seen again) |
| 45, 1135 (flyers) | trembling 131 rounds while striking; height held |
| 45, 1004 and 1018 (radius 325 and 340) | the room is too small for three of them: they begin in walls and in each other, tremble for most of the fight |

Never: no number, outside the floor, below or above the floor, lying without end.

With fixed dice (`-- RECORDING ROUNDS FIRST-LAST [recorded] [watch=ROUND] FOE..`; the same seed is the same fight), room ff against 1023, 3000 rounds, seeds 1-2: at the recordings' pace trembling 370, in a wall 100, leaps 2; at the PS2's pace trembling 307, in a wall 109, leaps 3, in each other 1.

**What of this is the original's own** (`tools/blows_walls.py`: the same measures on 17,222 fighter-records of 15 recordings):
* **In a wall:** 40 records, worst Jack 39.3 of his 50 (w2, records 104 to 120: he walks at a flat angle past the end of a wall and sinks 2.2 deeper each record, then is put out again, 42 in one record). `Fight_SlideOnce` only counts a wall whose segment the *line* of his way crosses, or whose end lies in his circle; when it then counts, he is put a radius and 1 in front of it at once. The port has the same rule (`_beside_wall`; stride w1, w2, w4 all rounds the same). So sinking and the leap out are the original's; for a radius of 125 the leap is up to 126 (seed 2, round 869: 121).
* **In each other:** 342 records, worst 120.5 of 155 (h2, a grunt and Ridley). More than the port shows.
* **Trembling in a blow:** 1023 in its attack 25 turns its way 3 times in 6 records for 11 records (brain_v1): the movement itself.
* A thrown body in a corner between a wall and a body flips between two places 7 apart each round (seed 1 at the PS2's pace, rounds 2216 to 2222). By the original's order it does so too: `Body_StepFight` pushes out of the circles first (three tries), then puts the circle beside the walls (`Fight_SlideStep`, three tries), and takes what comes of it without looking at the circles again; from either of the two places the same rules give the other. The port runs the same two steps in the same order. No recording of the original shows it; it is counted with the original's oddities.
* The flight without end was a standstill: a volty attack or the sign of a link holds the fight, the check now only counts rounds in which the clock goes on. Not seen in 10 seeds since.
* Giants in room 45 are no fight of the game; dropped.

Nothing was mended here: by the rule and by w2 it is the original's own fault, to be copied.

### The original's own faults (copied)

* Bodies sink into walls past a wall's end and leap out by a radius (above).
* Bodies stand deep in each other after a push: only the mover is pushed out, three tries.
* `Throw_Step` works out x + 0 - x on a place never cleared (harmless on the PS2).
* The bounce round is braked like ground; the guard wish, the scripts' guard and marked times and the link leap's spin count pictures, not time.

## What was hard

* **Dice.** The original draws random numbers in a fixed order. Only when the port draws them in the same order can two fights be compared round by round. So the order is copied from the start, also where nothing would show.
* **Timing.** When a blow hits stands in the scripts of the movements. They are read by a small language of their own (`blows.gd`).
* **Rules the player asked to keep:** a combo is dropped when the weapon changes; companions have CP limits only while the player leads them.
