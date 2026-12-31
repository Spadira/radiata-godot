# The port itself: Godot plays by its own rules

`PLAY.cmd` starts it at the title, `PLAY.cmd ROOM` in a room. **The original program does not run here**; only the data converted from the disc is used.
What is still missing or wrong stands in one place, [known-faults.md](known-faults.md); the sections here say what was built, from what, and how well it fits. Which file does what: [files.md](files.md).

## What works

| Rule | File in `godot/port/` | From the original |
|---|---|---|
| walk, middle pace, run, stop, kick, change of pace, stairs, falling | `jack.gd` | the way over the ground comes out of the movement itself (node MoveBox), pace x1.2 |
| movements of the bones, blending | `moves.gd`, `track.gd` | the figure's own file, 1/60 s |
| floor, walls, places, doors | `ground.gd` | the room's floor file, four layers |
| camera on its rails | `rails.gd` | `Rails_Find`, one round behind Jack |
| colour, sky and fog by the hour; lamps on walls, things and people | `air.gd`, `fog.gd`, `room_lamps.gd` | `Room_Update`, `Particles_SetFog`, `Mesh_SetLight` |
| walls that vanish near the camera | `walls.gd` | `Room_FadeInFront` 002712b0 |
| language of the scripts: jumps, waits, variables, flags, conditions | `scripts.gd` | `Script_Run`, `Script_Start`, `Script_Condition` |
| head, eyes, face | `face.gd` | `Head_Update`, `Eyes_Update`, `Face_Update` |
| music, voices, noises | `sound.gd` | `Sound_Update`, `Music_Play`, `MessageCmd_Wait`, `Sound_Direction` |
| steps | `steps.gd` | `Steps_Update` |
| people come and go by their plan for the day | `people.gd` | `People_Update`, `Person_KeepTime`, `Plan_NextPart` |
| somebody on a route, turning, standing, a movement by order | `actor.gd` | `Mover_WalkRoute`, `Mover_StartRoute`, `Cmd23_Motion` |
| bumping into people, sliding round them | `bodies.gd` | `Body_PushOut`, `Body_PushShapes`: circles and rectangles, 0.2 of air |
| a door that swings leaves room for him | `doors.gd` | `Jack_AvoidDoor`, `Jack_InDoorSwing` |
| talking: who is near enough, he turns, his script picks the line, then goes on with his day | `people.gd` | `Talk_Find`, person steps 20 to 26, command 89 |
| in a fight: menu, links, spells, missiles, things, volty attacks with their films | `fight_menu.gd`, `links.gd`, `spell.gd`, `missiles.gd`, `thing_show.gd`, `film.gd` | _fmenu.md (work notes, not in this repository), _links.md (work notes, not in this repository), _volty.md (work notes, not in this repository), [battle-plan.md](battle-plan.md) |
| the game's own lines, questions with choices | `message.gd` | text format of `texts.md` of radiata-decomp; how it looks: `speech.gd` |
| parts a room shows or hides, with the floor on them | `people.gd`, `show_part` | the start script of the room itself runs |
| a fight: who, where, figure, movements, camera | `fight.gd`, `fight_data.gd`, `fight_values.gd` | `Fight_MakeFighters`, `Figure_ChooseFiles`, `Figure_PlaceAt`, `BattleCamera_Update` |
| blows, combo, target | `blows.gd`, `fighter.gd` | `Movement_ToAttack`, `Fighter_NextInCombo`, `PadBrain_PickTarget` |
| damage, flinching, falling, defeat | `harm.gd`, `throw.gd`, `fighter.gd` | `Fighter_TakeHit`, `Fight_WorkOutHit`, `Throw_Step`, `Defeat_Update` |
| nights, plans for the next day, party, things, what follows a fight | `days.gd` | `Night_Update`, `People_NewDay`, `FlagGroups_...`, `Party_Join`, `Cmd16_FightSetup` |
| clock, flags, variables | `state.gd` | a real second is a minute |
| all together, 60 rounds a second, pictures in between | `field.gd` | |

Turning is the quick one the player asked for, not the original's.

## Compared with the real game

Same stick into both, every picture compared (`port/check.gd`, recordings are not in the repository):

| | Pictures | Place, average / worst | Camera, average / worst |
|---|---|---|---|
| Jack's room: slow, middle, run, walls | 319 | 0.03 / 0.07 cm | 0 / 0 |
| a field: four turns, two walls | 390 | 0.2 / 1.4 cm | about 1 / 2.4 cm |

Exact half-turns: he may swing round the other side for about four pictures. The real game goes one way or the other by tiny differences too.
By eye: Jack's room and the corridor behind its door beside the game's picture, 24 more rooms from the way in.

## People compared with the real game

61 saved moments with 143 people in Jack's room at that time (`port/people_check.gd`). Each was given the plan the story had given them; walkers were put where their own clock says.

| | People |
|---|---|
| in the room, as in the game | 141 of 143 |
| less than 2 cm off | 94 |
| less than 30 cm | 14 |
| less than 2 m, nearly all on the way | 26 |
| farther | 7: four were only being loaded in the game, three do something else in that hour |

Not explained: two people missing, eight that the game did not have in the room.
Not compared: how somebody walks picture by picture. That needs a recording.
Endurance (`port/day_check.gd`): 216 rooms, 200 rounds each, at different hours. No script hangs, nobody gets lost, at most 1.2 ms a round.
By eye: room 1f, the same dwarves at the same places as in the game.

## Talking and bumping

Circle or E / Enter talks. In a question up and down choose.
`port/talk_check.gd` talks once to everybody who is somewhere at one of the hours tried, 272 people: 222 speak and every talk ends, 49 do not answer because their script says so at that hour, one (178) asks for a line that is not in the converted text. `port/thing_talk_check.gd` does the same with what rooms place themselves: creatures, guards, signs.
`port/bump_check.gd` walks straight and at two angles at somebody who stands, in two rooms: Jack never gets nearer than both radii.
**Not compared with the real game yet:** which line somebody says at a given moment. How Jack slides round people and walls: _phys.md (work notes, not in this repository).
A script's first part runs at once, also when the script is then entered in the middle; without that, 98 people stay silent.

## Walls that vanish

A ball (radius 400 or 500) lies 50 above the camera. Marked parts (shape file RTA, bit 80) that it touches go, the others come back; at once or within 12 pictures.
Checked against saved moments of the game: all 92 parts that were gone are touched, all 1,198 that the ball stays 30 or more away from are solid.
82 rooms ask for it, but **78 of them only in a fight** (flag dc). On foot it happens in four: 20b, 2f9, a3, d1.
Other rooms hide walls by their start script, Jack's corridor (a5) for example. The name in the script counts for every part that **begins** so: `EVA_kabe01` also hides `EVA_kabe01x`.

**Doors and moving parts** (not yet compared with a recording of the real game):

* `motion.gd` moves the parts of a room: by themselves (windmill, clouds), by the hour (names WLD_), or when a script orders it (names EVA_). `port/move_check.gd -- ROOM [NUMBER]` says which drawn parts really move.
* Doors run the game's own door scripts. While flag 63 is set the scripts have Jack, not the player. `port/door_check.gd -- 2 0` and `-- 2 1` try every door that has a script and a way behind it, each half under a minute: 441 lead through, 94 are refused with a scene at the start of a story, 28 are refused by script 101 or similar, 17 scripts do not begin (those looked at are shut by the story), and for 8 the test finds no floor to stand on.
* Event numbers of the floor start scripts every round; a kick also starts those 55 cm ahead. `port/kick_check.gd -- 6` tries every sixth room: 536 of 556 things move, 14 stay still and 6 could not be reached; those 20 are not looked into.
* The number of a further set of movements holds two things: part of the person's file (above bit 10) and piece of it.

**Colour, sky and fog by the hour:** `air.gd`. The head of a scene holds the room's colour and its fog (`air` in walk.json), the curves AmbientColor, FogColor, FogNear and FogFar change them over the day (119 = 24 hours). Word 30 (hex) of the room's settings says for a few rooms that the room's own time counts instead (`own_clock`). `port/air_check.gd` compares with saved moments of the real game in about 100 rooms: colour right in 220 of 228, fog colour in 140 of 142, fog depth in 137 of 142. Most of the others show pure white, probably because a menu or map was open; not looked into one by one. `fog.gd` lays that fog also on what the light does not count for (lava, lamps, windows, walls of caves), on particles and on shadows. It is on for everybody; `RADIATA_FOG=0` in the environment turns it off, to compare.

## Story scenes

A scene file (command 06) is a list of scripts of kind 1 with their own texts: `data/scripts/scenes/N.json`. While flag 0 is set the scripts have Jack.

* **Refusals:** a locked door starts a short scene; it speaks, ends and gives Jack back. In a third of all rooms (`door_check.gd -- 3 0`) all 33 do.
* **Camera** (`shot.gd`): commands 50, 51, 52, 54, 55, 56, 59. It stands where it is put; place, target, zoom, roll and angle run along curves with the original's smoothing. The lens is 33.4 degrees, from the room files. **A triangle with one corner nearer than 1/16 of the picture's distance (40 cm to 1 m), or far outside the picture, is left out whole**, as on the console (`drop_near` in surface.gdshaderinc). Scenes rely on it: the camera often stands inside a crate or behind a wall.
* **Cast:** command 20 brings anybody, with their clothes and movements, also people without a day plan and copies. Command 39 says who is on stage; all others are hidden and wait, except 4001 to 4299 (creatures and such) and those that hang on somebody (`SceneCast_Apply`). The numbers of the files behind 1001, 2001, 3001 and 4001 were measured by size (`number` in export_people.py).
* **Rooms:** 40 orders, 44 goes there, 42 starts. The scene goes on in the next room.
* **Movements queue up:** without bit 0 an order waits for the one before. One that repeats for ever does not count as running.
* **Windows:** 9 asks a question or shows a note (also the choice between humans and nonhumans, 516:2), 23 and 24 (new friend, advice) only wait for a button.
* Flag 1f40 makes a scene fetch its room and people first. `walk=a3 scene=430:1 press=0.8` shows one, `scene_check.gd -- 13 8` plays every 13th without a picture.

About 75 different scripts sampled over all files play to their end. Pictures looked at: 500:1 and 430:1. Not compared with the real game. In 516:2 the upper bunk hides Jack's head in one shot; whether it does in the original is not known.

## Heads, eyes and faces

`face.gd` (`Head_Update`, `Head_TurnNeck`, `Eyes_Update`, `Face_Update`), with each figure's own limits and expressions from `data/scripts/heads.json` (462 heads, 395 faces).

* The head looks at a person, a place, a part of the room or by angles, and takes a quarter of a second. The turn is shared among the neck bones.
* The eyes lie still, wander, dart about or go ahead of the head; people blink by chance; scripts and lines of text choose the expression.
* The mouth moves while the letters of his line appear, and by the table that comes with his voice.
* `head_check.gd` turns heads and measures the result: asked and got agree within 0.01 radians for people with a neck of three bones. In the room 90 of 94 people face the way they do in the saved moments of the real game (6 degrees). Expressions have been looked at in pictures of two scenes, not compared with the original.

## Music, voices, noises

`sound.gd` (`Sound_Update`, `Music_Play`), files by `tools/export_sound.py` (`data/sound`, 317 MB): 134 pieces of music with the place where they repeat, 4,214 spoken lines, 4,809 shouts.

* **Music** has three places (room, fight, scene) and one plays; scripts order it, with fading and loudness as in the original. Pieces tied to the clock get quiet at 6:30 and 18:00.
* **Own music:** `mods/<name>/music/<number>.ogg` as in the engine ([modding.md](modding.md)); a second number in the text beside it (where to go back from) is read as there (`_tune`).
* **Voices:** a page that waits for its voice stays until it is over and 42/60 s longer; a button goes on at once. 4,317 of the 4,348 spoken lines in scenes have their file; most of the others belong to scene 653:7, whose script names no group of voices.
* **Checked** in films with sound (`--write-movie FILE.avi --fixed-fps 60`): the right piece from its first moment in two rooms and the opening, at 0.376 of full loudness (0.381 worked out); the first four lines of the opening in order. Not compared with a recording of the original.
* **Noises** (`tools/noises.py`): steps, doors, water and the like are small scores for instruments. They are played into 1,619 files beforehand, by the rules of the sound processor and the sound chip; 144 go on for ever and have a place to go back to. 9,308 numbers in 1,262 sets lead to them (`data/sound/noises.json`): the set that is always there, the room's own, those scripts load.
* **Where a noise comes from** (`Sound_Direction`): full loudness up to 10 m from a point 5 m before the camera, then falling with the square of the way; left and right by the angle. It follows whoever makes it.
* **Steps** (`steps.gd`, `Steps_Update`): boxes under the feet are watched; the sound goes by ground, shoes and speed.
* **Checked against the real game** (`step_check.gd`, two recorded walks, commands to the sound processor logged): 30 of 30 steps in the same picture with the same number. In Jack's room 7 of 12 agree left and right to 0.001, the others are off by up to 0.015. In room 139 the later steps are off by up to 0.2; other people walk there too, so some may be compared with a wrong step.
* **Echo** (command 78), **the limit** how many of one kind sound at once (`data/sound/limits.json`), and **the listener put elsewhere** (command 79) follow the original's rules; the echo itself is Godot's reverb, not the chip's. What the ground does at a landing, in water, in snow: `tread.gd`. More: _sound.md (work notes, not in this repository).

What scenes lay over the picture (sprites, films, blur, colours, portraits): _scenes.md (work notes, not in this repository).

## Fading and shaking

* **Figures fade slowly** (command 32): the colours and the figure as a whole have a number each, multiplied (`actor.gd`, `person.gd`). Seen in a film of 416:27. A figure can also be told to leave when a time, a movement or a fade is over (command 35).
* **The camera shakes** (commands 57 and 58, `Swing_Step`; `shot.gd`): for the place of the camera and for what it looks at, any number at once. In 403:3 it swings by 2 units as ordered; not compared with a recording.

## Things people carry

* A plan of the day can give somebody **two things to have with them** (command c7); they come and go with them (`Person_EnterLeave`). Scripts then put a thing into a hand (command 26), take it off again (27), turn it and lay it down. The same goes for anything a scene hands to somebody.
* What hangs on a part of a figure is worked out after that figure, from its bones in this round (`people.gd`, `_hold`).
* Among them are 221 figures without movements of their own (mugs, books, weapons, boxes).
* Seen in pictures: the musician of room 3ac with the instrument in hand at 19:00. Compared with 20 saved moments of the original: of 47 things and carried items the port puts into a room, 46 are there in the same moment. (Figure 4014, which the original has nearly everywhere, is only the invisible source of the dust of steps.)

## Jobs of the guild

Spoken to across his counter in room 1f8, Thanos first greets, and the second time shows the **open jobs** (window 1, `JobPage_Collect`): the list, the sheet of a job with its client, pay and what is asked, and the question whether to take it (`job_page.gd` holds the rules, `look_job.gd` the pictures). Taking one writes its number into variable 19, as in the original. `port/job_check.gd` tests the page, `port/jobs_run_check.gd` plays the jobs.

## From one day to the next

A new game begins with scene 500. `story=1` begins one at once, without the title (behind the `--` when Godot is started by hand; `PLAY.cmd` takes only a room).

* **Night** (command c5): the clock goes to the hour Jack wakes up, everybody loses their plan, 230 groups of flags are dealt out anew, then the scripts of the night (`data/scripts/nights.json`, 278 of them) give the plans for the new day. The room is made anew.
* **Person 265** is nobody: his scripts wait for a day and an hour and then start a scene. They go with Jack from room to room and through the night.
* **Fights** are played by the original's rules: [battle-plan.md](battle-plan.md). What they bring and what follows them leads the story on.
* **Checked** with a robot (`story_check.gd`) that plays both sides from New Game to the title: how, and what it does not test, in _tale.md (work notes, not in this repository).
* **Talks are counted** (`ActorValue_SpokenTo`): the first one makes 2 of 0. The count begins anew at night only for the few whose scripts ask for it. Before 506.3 Jack has to speak to four people, and Ganz only answers then.
* **Going to bed** is a scene of its own (scene 1, script 1, `_sleeps` in `field.gd`), as step 11 of `Night_Update` shows it.
* **Not there:** the second clock of the calendar. No script of the disc uses it.

## Saving, title, menu

`PLAY.cmd` without a room opens the title (`title=1`); with a room he stands in it at once, at noon, without a story.

**Data:** `python tools/export_menu.py` writes `data/scripts/menu.json` (77 s): the texts of the menu, of the page for saving, explanations of things, names of abilities and rooms. Without that file plain English words stand in.

| What | File in `godot/port/` | From the original |
|---|---|---|
| a game as a file, reading and writing | `save.gd` | `Save_Fill`, `Save_Apply`, `Field_Begin` (case 2) |
| saved games of the original | `save_original.gd` | save-data.md: `Save_Scramble`, `Save_Checksum` |
| the 36 places | `save_page.gd` | window 19: overwriting asks with No first |
| title | `title.gd` | |
| menu | `menu.gd` | `PauseMenu_FillList`, `PauseMenu_EntryState`: two flags for each entry say whether it is there |
| status, equipment | `status_page.gd` | `MenuStatusValues_Write`, `MenuStatusWorn_Pressed` (only the leader, not with flag 212), `MenuWornList_Pressed`, `Status_ExpToNext` |
| items, throwing away | `items_page.gd` | `MenuItemList_Collect`: tabs by kind, important ones apart, variable 68 |
| settings | `settings.gd` | our own, and Battle Camera of the original |
| what all pages share, questions | `page.gd`, `question.gd` | |

**The file:** `user://saves/saveNN.json` with a version number. Everything `PortState` holds goes in by itself, also what is added to it later (records and marks of the fights). Beside it: what is noted of everybody, their plan with its weight and giver, clothes, room, place, heading, the scene's music. It is written beside the old file, read again, then put in its place; the one before stays as `.old` and is taken when the newer one is damaged. A file of a later version, a damaged one or one with an unknown room is refused, and the running game goes on.

**What comes back** follows the original: flags 0 to 61 (hex) are cleared, everybody gets their plan anew and catches up to the hour, value 4a ("a game was just loaded") keeps the counts of talks from beginning anew, the scene behind a fight is played if one is noted.

**Where one can save:** the flags and beds are floor scripts; they only answer in the room that variable 73 names. They play scene 800 script 5: Save, Sleep, Cancel (outside a bedroom only Save, Cancel). That script runs here, window 19 opens the page. Sleeping wakes Jack at 7:00 the next day and orders full HP for the party; script 5 sees to that itself. That is the original's rule; here one can also save from the menu wherever it opens (below, "Saving anywhere").

**Checked** without pictures: `save_check.gd -- FOLDER` (7 s) loads six saves of the original (both checksums; level, money, things and clothes as the save reader of radiata-decomp shows them), plays some hours, saves, loads in a fresh field and lets both go on through rooms, hours and two nights with the same dice: no difference in flags, variables, clock, things, notes and plans, and everybody in the same room at the same part of the day. Variables 0 (chance) and 1 (scrap paper of nearly every script) are left out. One thing is not as if one had not saved, and it is the original's rule: flags 1 to 61 (hex) are off after loading (`Save_Apply`). In a new game flag 3 was on and went off this way; the check clears the same flags in the game that was not saved and compares the rest exactly. 274 people are compared. Without FOLDER it does the same with a new game. Then damaged files, the bed in Jack's room, saving there and sleeping. `menu_check.gd -- FOLDER [FOLDER for pictures]` presses its way through title and menu, with Escape and the pad's buttons as made-up events; `controls_check.gd` does it with keys, a controller and the mouse. A real controller is in none of the checks.

**Saved games of the original** are listed under Load when they lie in `user://card` (files or folders as on the card), or in the folder named by `card=`. They are only read. Two equal things worn at once count as two. Lost: the second calendar, the time of waking up, the settings.

## Shops, things, combo, ability, links, friends

`python tools/export_trade.py` writes `data/scripts/trade.json` (prices, what sells for how much, books, abilities, points of the attacks, texts of the shops). SETUP.cmd calls it.

| File | What | From |
|---|---|---|
| `bag.gd` | places and piles: 100 places, 10 for important things, 99 on a pile; one piece in use or not | Items_Add, Items_Find, Items_RemoveEntry |
| `bonus.gd` | what things worn and the ability add to attack, defence, evasion, luck, HP | Effect_AddAll, EffectOf_StatPlus_Start, EffectOf_AllStats_Start, EffectOf_DayNight_Start |
| `goods.gd` | lines of a shop, why not, buying, selling, putting on; shelf, phonograph, handing over | Shop_FillList, Shop_Trade, Shop_PutOn, BoxPage_Step, Phonograph_Do |
| `use.gd` | using a thing: may one, does it help, what it does; `in_fight` tells what it would do in a fight | MenuItemList_Collect, Item_WouldHelp, MenuItemWhom_Apply, Fighter_LevelRoll |
| `combo.gd` | attacks opened by practice, points of the weapon, keeping, what a new weapon does not carry; abilities | MenuStatusMoves, MenuStatus_CheckMoves, Ability_Choose |
| `shop_page`, `box_page`, `whom_page`, `how_many`, `read_page`, `combo_page`, `ability_page`, `links_page`, `friends_page` | the pages; all draw through `page.gd` | |

**A shop has no list of its own.** It sells what the shopkeeper carries and does not wear, in that order. Buying takes nothing from them and gives them no money. So stock changes only when a script gives the shopkeeper things, and opening hours are the shopkeeper's day and the script of the talk.

**Windows of the script command 1b** done here: 7 (shops, shelf, library, phonograph, handing over a record), 10 (found: put away at once), 24 (only tells). Inns, smiths and doctors have no window of their own: they talk, ask (window 9) and show money (window 2). The map (18) and the notes about party and friends (20, 23): _scenes.md (work notes, not in this repository). 12, the lottery with four reels: `reels.gd`, `reels_page.gd`, `look_reels.gd`. 13, who comes along: `party_page.gd`, `party_choice.gd` (_tale.md (work notes, not in this repository)). 17, practice: `lessons_page.gd`, `practice.gd`. 24 lets him give something away when his bag is full: `swap_page.gd`.

**Bonuses belong to the leader and the party only.** Party_Join starts them, Party_Remove ends them; others get them for a fight. Sums are worked out anew instead of being added and taken away.

**Slips of the original that are kept**
- Taking single things away: each piece in use that is passed over counts as a try.
- After a change of weapon an attack that is thrown out still counts, so all behind it go too.
- No money is asked by the full price, how many one can buy by the lowered one.

**Two equal things worn** are counted (`PortState.worn`: person, thing, how many). Older saves of the port, where `true` stood there, read as one. Loading a save of the original counts them as well.

### Checked
`-s port/items_check.gd -- FILE [FOLDER for pictures]`, FILE made from saved moments of the original.

| What | Result |
|---|---|
| lines of a shop (thing, price, how many one can buy, own, known) | 18 of 18, on the only two shop pages that were recorded unchanged; nine others hold a changed copy's own goods and say nothing |
| bonus of the five values and HP by things worn and ability | 765 of 765 people out of saved moments; only 44 of them have a bonus at all, the others show that nobody else has one |
| buying, no money, no room, equip, selling, worn things refused | our own rules put to the test, through the pages |
| two equal ornaments, saved and loaded | the same |
| healing, ailment, berry, book, combo, ability, links, record, found money, shop out of a script | as the functions say |

States whose party was written into memory by our own tools (tag 0 for everybody) are left out: nobody joined there, so nobody has a bonus. All 16 differences were in such states: 14 members without a bonus, and 2 people who had been taken out and still had theirs.

**Not compared with the running original:** a sale, a thing used, a combo chosen. There is no recording of one. These follow the functions only.

**Armour changes Jack's figure** at once when a page closes (`field.gd` `_dress`). Each figure has bones of its own, so his movements are opened anew for it.

### Good to know
- The order "By Name" follows the original's own table (FriendBook_OrderTable, `data/scripts/friends_order.json`); only without that file it is the alphabet. "By Race" goes by group, as there.
- A bonus that comes only by day or only by night is worked out when a page or a fight begins, not at the stroke of six.

## What lives outside, companions, shadows, light

### Wild creatures (`godot/port/wild.gd`, `beast.gd`; data: `tools/export_wild.py`)

Everything about them stands in scripts of the original; the port runs those scripts.

* **Which and when.** Script 99 (kind 3) of a room runs while the room is made. It asks one flag for each group (1388 to 1bff hexadecimal), brings the figure with a set of behaviour (command 20),
  gives it its own place and starts its script. Who has the leader within 3 m of that place is not put there. The flags are dealt out anew every night (`days.gd`).
* **How they live.** Script 1 (kind 2) of the set: walk about within 4 m of their own place, stand, turn by 3 degrees a round. The hour in the script says when they sleep or are away (goats 7:00 to 19:00, up to half an hour off).
  Most see the leader within 5 m and 90 degrees to each side, chase him, and give up 8 m from home or when a wall lies between. Flag 1cb: nobody notices him. Flyers know neither walls nor ground.
* **How they move.** The movement itself carries them the way they look (`Actor_ApplyWay`); they turn towards a goal that is asked every round, by a pace or by a fifth of the rest (`Turner_Update`, `Turner_Target`), then
  other bodies, walls and ground (`Body_StepRoom`).
* **A fight** begins when the two bodies touch, or by a kick (`Kick_People`: three lines of 75 cm beside each other). The script of some kinds (1005, 1020, 1037, 1042, 1043 read) never looks at the touch: with them only a kick begins one. Script 10
  sets flag 0, calls it a **surprise** when the leader has his back to the creature (within 46 degrees), puts up the party and one of several line-ups, each further enemy with a chance of one half. Coming up behind a creature brings nothing.
* **Afterwards.** Won: the flag of the group is cleared, the creature is gone until the next night. Lost or fled: the flag stays, the room is made anew and it stands at home again.
* They need command 24, conditions 6 (somebody within so many cm of) and 11 (a wall between), and the values 5 (surprise) and d (busy) of the game.

Checked:

* `port/wild_check.gd -- MOMENTS.json 300` (about 30 s): 42 saved moments of the original in 26 rooms, 223 creatures. With the same flags and hour 214 are there and shown or hidden as there. Of the 9 others most depend on where the leader stood when
  the room was made, or on birds that had not come back yet. A creature that stands still is on the same spot; those that wander are mostly within 4 m of it.
  Three moments have all or most creatures 60 m to one side (rooms 126 and 1b8); they come from test runs of the recompiled engine. The reason was not found.
* `port/touch_check.gd -- all [HOUR]` (at most 55 s): leader walks into it, stands with his back to it, kicks it. 16 kinds by day: 7, 5 and 13 fights; surprise in all 5 with the back turned and in no other. Three kinds did not answer the kick either: 1012, 1024, 1037 (why was not looked into). The run ends after 50 s, so not every kind of the game was tried. The group's flag is right after won, lost and fled every time.
* Cost: usually 1 to 5 ms a round without pictures, 7 at worst (13 creatures; measured with other programs running).

The goats of room 31 are led by commands 27, 2a kind 4 (`pull.gd`), 3a and 4d, which are all there. Nobody has compared a whole chase with a recording.

### Who is in the party does not walk along

In the original nobody follows Jack outside of fights. `Party_Join` only fills the list; no part of the field program places members. In 1,055 saved states outside of scenes they are absent or left over, hidden, from a scene.
The few that stand exactly where Jack is come from an addition of the recompiled engine. So nothing was built.

### Shadows of people (`godot/port/shadows.gd`; data: `tools/export_lamps.py`)

The original draws them. Rooms hold 1,471 lamps, 1,346 of them throw shadows; most are far too weak to light anything. For everybody up to four lamps count, the darkest first (`Lights_ForObject`, `Shadow_Draw`). A figure whose measures (RCAD, bit 5 of +9)
say so has its body stretched away from the light onto a level plane (`Shadow_ForLamp`), the others are pressed onto the ground through three points (`FloorShadow_Draw`). The drawing is `shade.gd` of the bridge: four lamps in one picture at most, as there.
Lamps that follow the hour move and change with `motion.gd`.

Checked with `port/shadow_check.gd`: 211 shadows in saved moments. All 211 have one here too; the darkest lamp is the same in 193, the darkness within 0.02 in 192, the plane within 5 cm in 174 (of those stretched).
Missing: light so flat that the shadow falls on an upright plane (no sun of the 647 is so flat). The maps are laid round those who throw shadows (30 or 60 m, `shade.gd`), four lamps in one picture, nearest people first; outside a map there is no shadow. A hidden body throws none (`ShadowBody_DrawClipped`). A figure's skeleton goes along with it (`Person.stand`): left behind, Godot takes the body for out of sight and only hair and sword are drawn.

### Light of rooms by the hour

The colour by the hour is right (220 of 228, `air_check.gd`). No room of the disc has a light above 1. One difference is left: the game limits painted colour x light of every corner to 1 **before** the picture comes in (vu1-meshes.md, 5d), we limit only the product. It shows on what has a colour above 1 itself, such as lit windows (up to 3.5), which are brighter here.
`LIMIT_FIRST` in `surface.gdshaderinc` switches the game's rule on. It is **off** until that is decided. It hardly matters: at 20:00 it changes 0.03 to 0.2 percent of the points in three places (rooms 2e4, 1f5, 78), the mean brightness by less than 0.02 of 255.
No picture of the original was laid beside ours for this, so whether anything is still too bright is open.
The glow over bright places is there (`glow.gd`, _eyes.md (work notes, not in this repository)). Lamps light walls, things and people (`room_lamps.gd`, _lamps.md (work notes, not in this repository)) and throw shadows; the lamp in the lens of rooms 186 and 187 is `lens_flare.gd`, and what bends the picture `warp.gd` (_eyes.md (work notes, not in this repository)).

## What the screens look like

Made by `tools/export_screens.py` (in SETUP.cmd behind `export_fight_show.py`; a few seconds) into new files under `data/flat/`: `letters.png/.json` (425 letters of file 26 with their widths and the shades of Text_Palette), `icons.json` (thing -> small picture and palette, PartPicture_SetItem), `common`, `save`, `menu`, `screens` `.json` (moving pictures: packs 6, 3, 5, 8 of file 203) and the sheets of file 189 and 190 they are cut from (`common_KIND_PALETTE.png`, `paper_NUMBER_KIND_PALETTE.png`). A mod replaces any of them as `textures/<name of the file>.png`. Without them the plain drawing stays.

**Where things stand (flat.gd).** The game counts 640 columns and 480 lines, 0,0 in the middle, not 448 lines. The stored places are those of the narrow picture; the key of a moving picture (107) says how far it moves *outwards* in a wide one.

**Bars (fight_show.gd).** They leave (movements 54 and 48) when the fight is decided, with the numbers and the mark: Fight_Over closes windows 8, e, 10 and 15. On the result page of every recorded state they are out.

**Result page (result_page.gd).** ResultExp 64, WonItems 6a, ResultPeople 70 (places), ResultRow 72, LevelNotice 78, AbilityNotice 9c, places e6, SkillNotice 7e, WeaponNotice 104, NewAbility 84, NewLink dc, shine d2. Colours and places all come from the disc. The picture behind is out of focus; how much is set by eye. What is counted and when is still in result_show.gd. Things there was no room for are a notice of their own, with the sound of something refused (ResultPage_StepItems); then he may give something away for them (`exchange_page.gd`).

**Letters (letters.gd).** A font made while running; all labels use it. **Speech (speech.gd)**: no box, lines 40 apart, name 14h in from +300, shadow 3,3 (TextWindow_*, MessageMarks_*). **Questions**: Question_Update line by line: paper as large as the text, 28 lines to an answer, pen, sign, comes in within 20 rounds. The fifth word of the script's order says look, sign, kind (1 note, 2 answers, 3 circle leaves) and first answer, a byte each (Question_SetContents).

**Menus and title**: see "The pages with the original's pictures" and "The title" below.

Checks: `-s port/result_check.gd -- FOLDER-of-saved-games NUMBER [FOLDER for pictures]` and `-s port/speech_check.gd -- FOLDER` make pictures of everything that can stand there.

## Menus and saving anywhere

### Autosave

**Damaged saved games.** `save.gd:_values` looks at every kept value before anything of a running game is changed: its kind, how many flags and variables, four numbers for each plan, the book and the days. If one is wrong, the file counts as damaged and the one before it (`.old`) is taken. In saving, a damaged file never pushes out the last good `.old`; it is laid aside as `.damaged`. If the autosave cannot be written, it is tried again after ten seconds (`auto.gd:AGAIN`), and the player is told once. Checked by `save_check.gd:_damage` (one value damaged at a time) and `auto_check.gd` (a folder that cannot be made).

- After every change of room, and after a night, a fight or a scene in the same room, the game is saved by itself (`auto.gd`), into a place of its own: `user://saves/autosave.json`, beside the 36 of the player, which it never touches. The one before stays as `.old`. The original has no such thing.
- It waits for the first round in which the menu could open. So it never holds the middle of a scene, a talk, a night or a fight; a fight that ends in the same room makes no new one, nor does a game that was just loaded.
- Load shows it first, as "Autosave"; Save does not offer it. "Continue" on the title takes whatever is newest, the autosave included.
- The state is copied between two rounds, another thread writes it. If writing fails, a line on the screen says so.
- Only games begun from the title save themselves: neither checks nor `PLAY.cmd ROOM` write over anything.
- Checked by `auto_check.gd`.

### Saving anywhere

- "Save" in the menu can be chosen whenever the menu opens. Where a scene or a script keeps the menu shut, saving is not possible either. Beds and flags ask as before, with sleeping.
- Flags 1 to 61 (hexadecimal) are forgotten at every loading, as the original does: they are marks of doors in use (1 to 1f) and knocked at (32 to 47). Kept, they do harm: if somebody is just going through a door when the game is saved, that door is dead in every room after loading. An older file that holds them is cured by loading it. `save.gd` writes `by_bed`, too: whether it was saved at a bed. Variable 73 is not touched by saving from the menu.
- After loading no creature begins a fight for 180 rounds, nor for 180 rounds after he was put at an entry because he was shut in (`field.gd` CALM, `wild.gd` calm, asked in `people.gd` where a touch begins a fight). This rule is ours: the original saves only where no creature is.
- `save_check.gd`: indoors, outdoors, three rooms with creatures (all creatures put onto him, no fight in three seconds), right before and right after the scene of room 502, script 27 (hexadecimal), a bed. Place, heading, hour, flags and variables compared through the written file: no difference. Creatures and people are set up anew by the room, not kept where they stood.

### The pages with the original's pictures

A page (`PortPage`) keeps its rules and its plain rows. `_picture()` gives it a `PortLook`, which draws over it from `data/flat/` and hides the rows. Without the data the plain rows stay.

| file | page | from |
|---|---|---|
| look.gd | what all share: moving pictures in and out, hand, scroll bar, letters, digits, portraits | widgets.md, texts.md of radiata-decomp |
| look_menu.gd | ground, light of the hour, clock, entries, party | PauseMenu_FillList, MenuPersonCard_Write |
| look_status.gd, look_combo.gd, look_ability.gd | values, equipment, attacks, lists | MenuStatusValues_Write, MenuStatusWorn_Load, MenuStatusMoves_Write |
| look_items.gd, look_whom.gd, look_many.gd, look_ask.gd | items, for whom, how many, questions | MenuItemList, MenuItemHeal, MenuHowMany, MenuItemUse |
| look_links.gd, look_friends.gd | links, book of friends | MenuLink, FriendBookList |
| look_shop.gd, look_save.gd | buying and selling, saved games | ShopList, SaveList |
| look_lines.gd | our own pages (settings, controls): sheet of the combo's list, caption, value at the right. A page asks for it with `framed` and names itself with `title` | ours |

Our entries: Save, Load, Settings, Quit. With eight entries they stand 46 apart from -146 (the original: six, 54 apart). Save has the picture of Load turned round, Quit an open lock.

The noises (move, choose, back, refuse) are numbers 0 to 3 of the common set at loudness 70 (hexadecimal).

`tools/export_sheets.py` makes `data/flat/sheet_*.png`: `export_screens.py` reads the colours of the menu's paper with palettes 16 in a row, but that paper brings 32 in a row. `PortFlat.sheet` takes `sheet_*` where there is one. A positive turn of a piece (`flat.gd`) is against the clock.

### Checks

`look_check.gd SAVES [FOLDER]` goes through all pages, wants a picture and a place of the hand for every line, and writes picture and parts of each page. The parts were compared with those in the memory of the original while it showed the same page.

In a picture 16:9 the original's paper of the ground ends short of the edges: each half lies there once more, mirrored, at the outer side; only the soft light of the hour is drawn broader. Everything else keeps its size and moves outwards as the original's movements say.

The large pictures of people in the book of friends and its cover (`data/flat/friend_*.png`) are from file 192, list 14 of file 5 (FriendPortrait_Step, FriendCard_Step); `tools/export_sheets.py` makes them.

### What differs from the original

- Saved games: the list has no memory card, so nothing stands at the upper right; ours are named "Original 01" and so on when they come from the original's card.
- No recording of the original's menus at 4:3; ours were looked at in 1200x900.

## Playing it: speed, smooth pictures, controller, settings

### Read once, read ahead
* `tools/pack_moves.py` (in SETUP.cmd) writes `data/moves_packed/NAME.moves`, the movements of `data/moves` as plain numbers. `moves.gd` takes them if they are not older than the text, else the text. A figure's movements: about 30 ms before, 2.5 ms now, and each movement is only opened when it begins.
* `stock.gd` (PortStock) reads every figure once and hands out copies; figures and rooms can be ordered from other threads. `ahead.gd` (PortAhead) orders them: the room behind a door as soon as he goes for it, the room a scene has named, everybody who is there at that hour or whom the scripts of the room bring, and the figures of a fight as it is described.
* A thread that reads a mesh or a picture back (`surface_get_arrays`, `get_image` of a texture) needs the main thread: only that one lets the picture server answer. Whoever waits for such a thread must let the picture server work meanwhile (`RenderingServer.force_sync()` in a loop, as in `PortStock._done`), never wait plainly with `wait_for_task_completion`: both would stand still for ever. It shows only when the thread is not done yet, so rarely at a door and always when ordered and fetched at once; checks with `Room.bare` do not see it. The other waits (`known.gd`, `moves.gd`, `sound.gd`, `auto.gd`, `bridge.gd`) are for threads that read or write files or listen, and may stay plain. `port/stock_check.gd`, headless and in a window.
* Music is read by another thread while the piece before it fades (`sound.gd`).
* `track.gd` keeps the two keys the time lies between and the value of tracks with one key (82 of 100). `ground.gd` looks only at the triangles of the square one stands on. Both give exactly what looking at everything gives: 104,016 values and 4,200 places compared, none different.

### Smooth at any rate
The rules run 60 times a second, pictures lie between the last two rounds. What this needs:
* Godot's own correction of the clock is off (`physics_jitter_fix`), at most three rounds are made up for in one picture.
* While a blow holds the world still, and while the picture grows dark at a door, there is no new round to go to: everybody stands, instead of swinging between the last two in every picture above 60 a second.
* Sparks and the mark under the target move between rounds as well (`mark.gd`).

### Controller (pad.gd)
From Pad_Read, Pad_ReadSticks, Pad_ClearState, Vibration_Once, Pause_Set, Message_Update, BattleCamera_Input.
* Buttons by the names of the original. Any controller, keyboard at the same time; they may come and go. `PortPad.pressed(event)` says which button an event has pressed, `down(name)` whether it is held.
* Stick: 32 of 128 is taken off each axis, 90 beyond that is all the way, the length is cut at 90; an axis that swings to the other side counts as 0 for one round.
* Menus: directions, L2 and R2 again in the 13th round, then in every 4th, keys too; the stick counts from 60 of 90 on. What is held when a page opens is no press, and what is held when it closes does not count behind it.
* If a program shows one controller as two, a press that comes from the second within 80 ms is dropped.
* Cross goes on in a conversation and picks an answer, as in the original; circle does too, here only.
* Start: everything stands. L1 held: the dial with the hour (`clock.gd`).
* In a fight (as in the original; what the playtest added took L3 and R3, see below): L3 behind him towards the enemy, R3 behind him; while R1 holds the target the camera stays behind him towards it (`fight_camera.gd`). Homing of the original's setting Battle Camera is there too.
* Vibration: a kick that meets something, and commands 82 and 83 of the scripts. Command 81 (lists of vibrations in files) occurs in no script.
* Keyboard: W A S D or arrows, E or Enter circle, Space cross, V square, T or Escape triangle, C L1, Tab R1, Q and G the triggers, R L3, F6 turbo (R3 on a controller), F camera behind him, B Select (X in menus), I J K L the right stick, P start. F11 or Alt+Enter full screen, F3 the notes for tests.

### Settings and notes
* `settings.gd`: display mode, V-Sync, render scale, four volumes (all, music, sound effects, voices), vibration, battle camera, camera control, battle control, turbo speed; a page with the controls (`controls.gd`, `look_controls.gd`, follows what is in use) and "Restore defaults". Kept in `user://settings.json`.
* The text at the top left is only there for starts with arguments, or by F3. What the windows 23 and 24 of the original would say (a new friend, a thing obtained) stands for four seconds at the top in the menu's paper (`tell.gd`).

### Checks
* `port/play_check.gd` plays from the title on with a made-up controller: 0 WRONG.
* `port/speed_check.gd` measures; `-- rooms rooms=1f5,2` or `-- fight foes=1020,1018` for parts of it.

### Measured
With a picture (opengl3, 1280x720), ms, before and after. Other programs were running, so single numbers swing by about a third.

| | before | after |
| --- | --- | --- |
| title | 36 | 31 to 35 |
| New game until its first picture | 366 | 316 to 335 |
| longest gap between pictures in the four seconds after it | 271 | 115 to 181 |
| rooms a5, 1f5, 142, 2, 1b6: the picture stands for (first time) | 57 to 421, 182, 106, 241, 354 | 5, 16 to 49, 3 to 7, 28 to 78, 4 to 6 |
| first fight until it stands, second one | 720, 374 | 153 to 286, 100 to 200 |
| a round in the first fight: middle, 99 of 100, worst | 4.5, 9.0, 28.5 | 2.2 to 3.2, 5.5 to 7.0, 11.6 to 21.9 |
| between pictures in it: 99 of 100, worst | 12.0, 34.0 | 14.2 to 16.0, 21.5 to 31.8 |

The two columns for rooms do not measure the same: after, the room is ordered when the door is taken, and read in other threads while the picture grows dark, as in play. That time is not in the number; the longest gap between pictures in it was 11 to 14 in one run, 123 in the other, before the threads were made to pause between textures.

The first fight and the first seconds of a new game stood still once for 0.1 to 0.3 s when this was measured. The check begins its fight without warning; how long it is after a story scene that announces it was not measured. Shaders are warmed up while the title stands (`warm.gd`, _fmenu.md (work notes, not in this repository)).

## Title, leftovers of the menus, first fight, small faults

### The title
`title.gd` (what is chosen) over `title_stage.gd` (what is seen and heard). Room 3de with script 100 (hexadecimal) is played by the usual script machine: the poem with its pictures, the name of the game, the pen; before it the firm's name (Title_ShowLogo: 30 rounds in, 120, 30 out), and after half a minute without a button the film. A button shortens each of them.
The original has pictures for two lines, New game and Continue. Ours are five, so they are smaller (0.82) and closer together; Load, Settings and Quit are written in the game's letters.
Data: `data/title/`, made by `tools/export_title.py`.

### Menus
* `commands_page.gd`, `volty_page.gd`: the last two boxes of the status page (MenuStatusCommands_Write, MenuStatusVolty_Write). L1 and R1 change the person, or between the commands for one and for all.
* `big_page.gd`: Square shows a thing, a command or a link large (MenuItemPicture_Write, MenuCommandHelp_Write, MenuLinkHelp_Write).
* `more.gd`: order of things (Select), places of a link. The original looks at orders of its own for each tab but reads them wrongly and always uses the same one; copied.
* Links: after choosing one its places are chosen; cross takes a place up, the second cross exchanges, circle lets go. What they do in a fight: _links.md (work notes, not in this repository).
* Friends: up and down go from friend to friend while one is open. How they are ordered: see "Good to know" above.
* The line of help comes after 300 rounds without a button. The clock dial (`clock.gd`) is there while L1 is held outside.
* Data: `data/scripts/menu_more.json`, `data/flat/thing_*.png`, made by `tools/export_menu_more.py`.
* Command 81 (lists for the vibration) is in none of the 1.5 million words of the scripts. Nothing to do.

### Messages and camera
* Only cross goes on. Circle is an answer only in question windows that allow leaving (third byte of the window's kind is 3); it is then the first answer. The first 18 rounds of a question hear nothing.
* Battle camera: Manual, Behind, Homing. The original's settings offer only the first and the last and have words for those; "Behind" exists in its code alone, so its line is ours.

### First fight
`known.gd` reads the tables of fights once, by another thread, as soon as a game begins; things that people wear and the movements' tables are kept as well. Sheets of the fight are shared (`flat.gd`). Bars, numbers and the fading of walls (`walls.gd`) are worked out for each picture between two rounds.

Measured with `speed_check.gd -- fight` (opponents named 0.3 s before): first fight until it stands 382 ms without, 124 ms with all this; second 119 and 56. A line on the console took 15 ms, so a played game writes none about hits and fights (`PortField.told_of`). The worst first picture is 18 to 28 ms.

### Small things
* What a line of the settings is about stands on a note beside the last lines.
* A key's sign in the line of help is one key.
* What cannot be chosen on the title is pale.
* All pages share one shader, so none compiles its own when it opens.

### Checked
menu_check, look_check (16:9 and 4:3), items_check, fight_menu_check, save_check, play_check: 0 WRONG; the comparisons with recordings: [checks.md](checks.md). `user_film.gd` plays by key strokes from the title: new game with the first scene, and a loaded game with menu, things, clock and a fight.

Shops with two lines both called "Total" have those words from the original.

## The story from end to end, the lessons, the end of the game

### The end (again.gd, save_page.gd, title.gd)

Scene 808 stands at the end of both sides. It shows no names and no film of its own: those belong to the scenes before it (660.4, 660.7, 760.4, 760.7; films 3, 8, 9). It sets the flags back so that the story stands before the last battle, asks whether the finished game shall be saved, counts it (flags 1c6 to 1c9, at most 10; 1ca marks it as finished), opens the page for saving with Jack in his room of that side (754 or 328, decimal), and goes to the title.

A finished game asks when it is loaded (Save_Apply, texts 34 to 38 of the page for saving):

- "Continue": before the last battle, in Jack's room. 660.1 begins again on the human side, 760.3 on the other.
- "Strong from Start": a new game that keeps money, abilities, links, practice, level of ability and points, the records of the game, who was once won over (not that they are friends now), and variables 22 to 25.

In a later round the three lessons skip themselves.

### The lessons (fight_scene.gd, fighter.gd, fight_notes.gd, fight_end.gd)

- Bit 23 of the order of a fight: he loses no HP at all; the numbers are shown (Fighter_LoseHp). It is no rule of the lessons: Ridley in 500.2 and others in the story have it. Bit 25: his blows never miss by chance.
- PadBrain_Update asks a word of bits before every action: 1 attack, 2 volty blow, 4 volty attack, 8 walk, 10 guard, 20 dodge, 40 another target, 80 hold it, 200 the menu of a fight (L1), 400 triangle, 800 the cross of links (hexadecimal). The lessons unlock one button after the other with it.
- Just guard (Fighter_JustGuard): an attack begun within 45 rounds of a guarded hit lets everything pass through for 30 rounds; its first hit within 60 rounds counts for the lesson. For 20 rounds after he has got up nothing hits the one the player leads.
- What the player's fighter does is noted (PortFightNotes, Fighter_FightNotes), and the ends 16 to 31 and 37 ask for it (EndByRule_Test). 500.2 ends with 37: Ridley's volty attack.
- Orders of a scene to a fighter (command d6): 1 what he may not do, 2 he says nothing by himself, 4 give a command, 5 which hits count (2 only after a just guard, 3 only volty blows), 6 an order is done. 3 (slow standing) and 7 (a link begins) do nothing here.
- L1 opens the menu of a fight, triangle the big menu (_fmenu.md (work notes, not in this repository)).
- The lesson about links (513.8) runs in all its topics.

### Whoever has no model is not hidden (people.gd, `stands_still`)

SceneCast_Apply leaves alone whoever has no model yet, so the script of such a figure still runs during a scene and brings him, and what comes with him. 501.7 and 501.16 wait for the crate on the wagon of the creature 1017 (figure 176, copy 1): the wagon's own script makes it. 

### The clock of 656.2

The scene keeps the clock in variable 0 and sets it from variable 9 at its end (Cmd12_Clock); 9 was last used for the camera and is 0. The original really does that: the calendar goes back to day 0, 00:00. The port does the same.

### A morning away from home

515.7 waits for a morning: between 7:00 and 11:59 the story director sets flag 1138 when Jack is not in his room (2f2), and a night takes it back. Entering his room afterwards begins 516.3.

### Movements carry people (actor.gd)

Actor_ApplyWay adds the way of the movement to everybody's place, with a route or without (bit 1 of +a, set for all of them). Whoever a script lets walk by a movement alone needs it. An example is Dova Region (501.6): the goat calls the leader back when he has gone too far ahead, and he walks towards it without a route.

### Sets of movements for the leader (tools/export_people.py, tools/export_more_moves.py)

Scripts call whoever leads 9900; export_people.py takes that for Jack. 126 sets of movements that scenes order (gestures of the main scenes, his walk in 750.6) come only this way. For data made without it `python tools/export_more_moves.py --iso FILE --disc FOLDER` adds only what is missing, then tools/pack_moves.py packs it.

### Questions of a person's own script (people.gd, window 9)

Order 7 of the window names where its texts are: 2 the scene, 1 the person whose script it is (Question_SetContents). Coco's "Are you ready?" before 752.8 is of the second kind.

### What was played (story_check.gd with real fights, scene changes and talk by the robot)

The robot jumps to places instead of walking, presses the talk button every 5 rounds, aims for the player in lessons, may be stronger than a player, and counts most jobs of the guild as done.

- Both sides from New Game to the title: _tale.md (work notes, not in this repository).
- end_check.gd: the end of both sides, saving, Continue and Strong from Start: 0 wrong.
- over_check.gd: all three lessons with every topic, the one about links (513.8) too, Game Over, a lost duel, the title after 808.1: 0 wrong, in several runs.
- after_over_check.gd: a lost fight, title, Load, walking, the next fight won: 0 wrong.
- save_check and fight_menu_check 0 wrong.
- Movement against the original, rounds with the same movement and time: w1 149/149, w2 239/239, w4 129/129, b1 153/169, b2 164/169, b3 149/149, g2 167/169, g3 98/119; hits 29 of 29; battle scripts 1144/1147 and 1094/1157.

## What the playtest added, in the port

Not the original's. The source is the engine of the translated game (`player_battle.cpp`, `player_charge.cpp`, `player_spells.cpp`, `player_attacks.cpp`, `player_worn.cpp`, `player_moves.cpp`, `player_forge.cpp`, `player_sound.cpp`) and the decisions about them. The numbers are the same. Each part has a switch in `extras.gd` or is a line of the settings.

Everything in fights hangs on `PortFight.played`, which only the field makes. The checks that compare with recordings build a fight without it, so for them the fight is the original's.

| What | Where | Switch |
|---|---|---|
| The lead goes on with L2/R2, in fights only | `played.gd` `hand`, `_next` | `lead_others` |
| Auto battle: SELECT (B) held 48 rounds, or the setting | `played.gd` `set_auto` | setting "Battle control" |
| Camera with the right stick (I J K L) | `fight.gd` `turn_by_stick`, `pad.gd` `second` | setting "Camera control" |
| A spell grows while circle is held, 120 rounds to 1.5 times | `played.gd` `_grow`, `_scale` | `charge` |
| Healing and support on L3 (R), arrow, left/right for another one | `played.gd` `_help`, `lead_show.gd` | `help` |
| Volty blow for companions (twice their strongest attack); a mage's next spell at once | `played.gd` `_blow`, `_cast_next` | with `lead_others` |
| 36 mages learn spells with their level | `spell_list.gd`, `played.gd` `_lend` | `spells` |
| Attacks with CP, support, ability, ornaments of companions | `companion.gd`, `companion_page.gd`, the page Status | `pages` |
| "CP UP" after a fight, on the bar that tells an ability has risen, beside each of them at once | `result_show.gd` `_more_cp`, `result_page.gd` `note` | `pages` |
| Who is led now, auto battle on or off: on the bar of the results that tells something learned | `lead_news.gd` | with `lead_others` |
| Warc and Vladimir raise weapons | `forge.gd`, `forge_page.gd`, `look_forge.gd` | `forge` |
| Turbo: R3, or F6 (held: only as long) | `turbo.gd`, `sound.gd` `step` | `turbo`, setting "Turbo speed" |

### How it works

- **Who leads.** The old one gets his battle script back, the new one loses his. Jack has none on the disc: somebody with the same kind of weapon lends him one, and `brain.style` says how often he goes on and ends with a volty blow. If the one who is led falls, Jack takes over; if Jack falls while led by hand, the game is over as before. At the end of the fight Jack leads again, before anything is handed out.
- **Lent movements.** A learned spell is the movement 225 + k: the donor's movement, orders and missiles, a copy of his attack with the mage's strength. `PortFighter.lent` says where they come from.
- **CP.** A companion begins with what the disc's own combo costs and comes to 15 at level 99. The computer keeps the disc's combo; a chosen one counts only while he is led.
- **Turbo.** More rounds in a second, not longer ones. The sound's own step only runs once in a 60th of a real second.
- **Forge.** Steps stand in the variables 200 and on, four bits a person, as in the engine.
- **Saved.** `PortState.chosen` and `lent` are saved by themselves; a game without them begins with none.

### Parts that are only there for a while

The figure of Genius carries a healing stone and a star of four parts (`healstone`, `healstone1` to `4`), and every movement of the original says how solid they are. Standing says 0; only his healing (movement 26) lets them be seen, up to its 70th round. `tools/export_parts.py` writes `data/battle/parts.json` for the 41 figures with such parts (food in the hand, Gawain's bowgun, wings, a book), `parts.gd` shows them, in fights and in rooms. A part a movement does not name stays as it was. That it is hidden at first if its movements begin so is our reading; the original's starting value was not looked up. In the poses after a fight they are hidden again (ours).

### Checked

`extras_check.gd` (headless, well under a minute): 0 WRONG. It plays four fights and goes to both smiths: leads that change and fall, auto battle, each press the next spell, a charge of 1.5 on the hit itself, L3 and the arrow, volty blows, the computer's Genius casting what he learned, "Forge" through the smiths' own scripts, prices, the added strength in a fight, chosen things in the saved game, turbo. With a folder behind `--` it takes pictures of the new pages instead (needs a window).

Outside the check: attacks, helps, combos and forge steps computed from `data/battle` equal the engine's tables `player_attacks.inc` and `player_forge.inc` (230 records, 0 different; one start level differs, person 68).

The other checks give with these additions what they give without. `play_check` sets "Camera control" to L2/R2 and switches the help off where it looks at the original's camera buttons.

### Not checked


- Not tried: a real controller, how the hammer and turbo sound, "CP UP" and "has learned" in a story played normally, turbo above 3 times, most of the 36 mages (Genius and Rika were), Ridley's other figures.
- R3 is turbo on a controller, so "camera behind you" is only on the key F (decided); "towards the enemy" (L3 of the original) is there only with `help` off.

## Wagons: who drives behind whom

The wagon is two people: the goat (1017), who walks a way, and the cart (2083), which the goat's script places and leads; crate and dust are hung on the cart. All wagons of the game are this pair. The rules, none of them special to wagons:

* **Place of a point, kind 0** (`Script_ReadPoint`): the one whose script it is, not the one who is moved. "2083, stand at (0, 0, -200)" in the goat's script means 200 behind the goat, not behind the cart's own place.
* **Follow, kind 4** (`Mover_Follow`): a quarter of the way to that place each round. Followers are moved after the one they follow.
* **Looking, kind 7**: endlessly along one's own way, 4 degrees a round at most.
* **Step length** (`motion_values 2`): the movement runs with the way made (1.365 cm a picture for the cart), so the wheels stand when the cart stands.
* **Tie** (command 3a): the cart's shaft part `kura` is held at the goat's part `ExtLink01`.
* **Rectangles**: goat and cart are rectangles and are pushed apart as such. Who already touches somebody may leave him, so the cart must start in touch with the goat.
* A leap of more than 1.5 m in one round is not drawn as a flight between two rounds.

`port/smooth_check.gd -- d 60 log=1017,2083 dir=FOLDER` logs place, heading and movement each round and lists jumps.

Room d, one minute, against recordings of the original while the wagon drives:

| | without these rules | with them | original |
|---|---|---|---|
| cart behind goat, cm | 194 to 458 | 197 to 206 | 200 to 206 |
| cart sideways of the goat's line, at most | 220 cm | 21 cm | - |
| headings apart, at most | 13.9 | 5.9 | 5.6 |
| leaps over 40 cm in a round after the first placing | 16 | 0 | - |

Where the pair is (all scripts read): rooms d (day plans 5 and 6) and 31 (plan 4), scenes 501:6, 7, 8, 9 and 16. In rooms 42, 113, 117 and 6f the goat is there without a cart (plans 1 to 3 and 8), and in 811 as well. In rooms 13a, 3ac, 83, ef, scenes 606, 652, 660, 759 and the people files 1017 and 2083 are flags or places, not figures; 501:4 and 22 have none on the way. Room 29 only clears it away and starts it for 501.

Leaps in 501:8, 9 and 16 (82 to 818 cm) are the scene's own: goat and cart are placed anew in the same round as the camera cuts, every time. When room d is entered the cart is shown at the middle of the room for one to four rounds before its script places it; the script itself waits there.

Who else is placed by kind 0 in somebody else's script:

| who | whose script | seen |
|---|---|---|
| 4091, the figure 1084 brings out when Jack comes near | 1084, rooms 156 to 15b | yes: on 1084, not 485 cm off in the middle of the room |
| 4043, the thing given to 1069 | 1069, talk (room 11b) | no |
| 4034 four times, at float01 to float04 | person 71 in a fight | no |
| 4099 and others at "HandBox_L" | persons 1 and 264, a thing used in a fight | no |
| a copy of the fighter | 25 persons, fight script 15 | no |
| what bursts from a missile | 4012, 4028, 4029, 4042, 4056, 4057, 4088, 4105 | no |

The last four rows are fight scripts; the port does those with classes of its own, and in the fights tried (helpers, links) the command did not come up.

`smooth_check.gd -- 501:8 60 only=1017,2083 each` prints every leap and every cut of the camera. Scenes with a way of their own for the developers are played twice, first to make the room ready.

## Figures laid beside their pictures in the game

`godot -s port/people_shots.gd -- OUT WHO,WHO,.. [save=FILE] [pose=NUMBER|fight]` puts figures alone on plain ground: front, half from the side, half from behind, with the weapon they have on in a saved game. All 177 people that have a picture in the game were laid beside it.

### How figures are converted, and why so

**Hair, coats and skirts hang on boxes.** A skin hangs on the place of the bone's *box*: `+90` of a node = `+d0` with the box's own offset (`+110`, on disc the second turn, place and size of the node). 591 of 628 figures with a skin have such bones (6,112 of them, nearly all `DummyBox..` of hair and cloth); tied to the bare bone they sit 7 to 13 cm too high. The offset is in the bind matrices (`box()` in `tools/export_person.py`).
Checked: the figures of Jack (1083_1) and Leonard (1178) in the memory of the running original are byte for byte those of the disc, and their nodes stand as in the file.
The bridge gets `+90` from the running game, so the offset would count twice there: `person.json` says it under `boxes`, and `Person.pose` takes it out again. `Person.stand` (the port) needs nothing. The bridge was not run with this.

**Which side of a face is its front.** Faces drawn from the front only go by the turn of their strip in the vector programs (`vu1-meshes.md`, 7a), never by the normals. Those of a pleated cape point anywhere: going by them turns 190 of 464 triangles of Nyx (1153) and 120 of 296 of Gio (1168) over and leaves holes. `triangles()` in `tools/export_room.py` goes by the strip, the other way round for mirrored objects. In nearly all other figures and rooms both ways agree (24 figures and 25 rooms differ).

**Movements a figure has of its own: wings, mud, glows.** Every figure can have a movement of its own that runs without end over all others: part 6 of its file, taken into place 7 when the model is loaded (`Actor_LoadModel` 00281d90, `Player_StartSecond` 0028de00). 158 figures have one: the wings of the fairies go from blue over green (round 47) to blue, mud runs down the mud people, rings turn, blades shimmer. `tools/export_own.py` writes `data/own_moves.json`, `own.gd` plays it for people, creatures and what they hold. A second movement of a script takes its place for good, as in the original.
A mesh can also have a tint for some of its batches from the start (modifier 69, `Tint_SetData` 002198b0): the white layer of the chameleon (1460) for example has opacity 0. 50 figures and the meshes of 537 rooms have such a tint; in the rooms nearly all get another from the hour or a movement, 91 meshes in 14 rooms only had this one. A tint finds nothing on a mesh without the modifier (Aphelion would be purple all over).

**Pictures that move by themselves (pictures.gd, sub_pictures.gd).** Beside the shifts of picture coordinates the game has three more ways: the picture itself is copied shifted by whole texels (river edges, waterfalls, chains), it is a film (lava, rings in water, lids of animals), or it is what a second camera sees (leaves behind the windows of the castle). `PortMotion` tells `PortPictures` the time: that of the room, the hour for things named WLD_, or that of an order. For lids the strength of the shape is the time in the film. Many tracks of films lead nowhere: the fountains of Vancoor Square and the lava of rooms dc and dd have no film behind their picture and stand still in the original as well. `moving_shots.gd` takes pictures of single things from close by.

**Pictures that slide, where only a part should.** The codes 30 and 32 of a batch say whether its picture is moved, and by which of the two shifts of the object (`vu1-meshes.md`, 8). The converter writes that into the second picture coordinates (2 = first shift, 4 = second). Rivers and mud people (movements 255 to 260) need both.

**Surfaces without a picture.** The chip takes 128 as 1 only where a colour is multiplied with a picture; without one (TME of the tag is 0) 255 is full. The converter halves those colours, and drops the picture such a batch names all the same (1286, 1323, 1448_5, 1448_6, 2248, 2273, 2274, room 20). This follows from how the chip works; no such surface was found standing free in a picture of the original.

### Looked at
* Figures without a portrait: all of 1083 to 1699 (creatures, townspeople, story figures, all clothes) from two sides, and the things and weapons 1700 to 2006. The effects from 2007 on were only counted, not looked at.
* Weapons: all 169 of the first four kinds in Jack's hand in his fighting stance, the other kinds and pairs on 21 people who have them on in a saved game. All in the right hand and the right way round. What looked like second hammers are pairs: fist weapons (270 and 302) and bottles (284 and 304) with a figure for each hand.

### Not faults
* A face that is missing in such a picture (1086_1, 1158_1, 1158_3): the standing movement of the first clothes puts the face where it belongs in those. Herz has sets of his own for those clothes, and in his fighting stance all his heads are right. No use of 1086_1 was found, nor looked for in the scripts.
* The drawn man who shouts (1327 to 1347): a stand-in of the makers, on the disc in place of figures that do not exist.
* Things that are only in the pictures: baskets, bats, mounts, mugs, the brown piece behind Star's arm. They are not in the people's files.
* `motion_more.json` holds whole nodes and wins over `motion.json`: after any new `motion.json`, run `tools/export_motion_more.py`.
* Lava and lamps pulse (room dc: from bright to dark in 200 rounds): pictures of a moment differ by when they were taken.
* Yack's catapult is in his second set of clothes (1379_1), Elef's pipe is in his mouth in 1219 and in his hand in 1219_1.

## Missing

In one list for everything: [known-faults.md](known-faults.md).
