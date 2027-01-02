# The checks

Every `godot/port/*_check.gd` is a small program that plays a piece of the game without a player and says what came of it. They need `data/` and no window, unless the column "Needs" says so.

    godot --headless --path godot -s port/NAME_check.gd -- ARGUMENTS

* **Passed** = `N cases, 0 WRONG` (or the numbers given below) **and** no line with `SCRIPT ERROR`. A check goes on after a script error and may still print 0 WRONG, so always look for both.
* **NO VERDICT** = nothing was tried: a name nobody has, an empty list, no file. It is no pass. A check whose cases depend on its arguments or on a list writes its last line with `godot/port/verdict.gd`, which says how many cases there were; a part that does not exist counts as WRONG.
* The first time after adding a file with a new class: `godot --headless --path godot --import`, else the class is unknown.
* **Needs: window** = without `--headless`, with `--rendering-driver opengl3`. The others draw pictures only if they are given a folder for them, and then need a window as well.
* **Needs: `--fixed-fps 60`** = put it before `-s`; then every picture is one round, and the check runs as fast as the computer can. Without it the check still runs, but takes as long as a player would.
* Square brackets mean: may be left out. Words in capitals before the call (`FIGHTS=1`) are environment variables.
* **About** is the time on an ordinary PC that has other work to do; parts of it are waiting. "Then it stops": the check ends itself after that time and says how far it came.
* Checks that save games use folders of their own, not the player's.
* A fight that is played without a player says nothing about how hard it is while Jack only stands there. He has no script of his own: `brain_for` gives none for him. Lend him the one the auto battle uses (`PortPlayed._jacks_brain`: a teacher with the same kind of weapon), set `alone`, and begin the fight with `leads` 1; with 0 the first in the list is led and stands idle. Without a saved game he has no weapon and no combo either, so no attack at all: put an entry of his own with `worn` into `order`, and set `blows.combo`. Look for "1>" among the hits before you believe a trial. Trials without that are good for errors and for speed only.

## Before every commit

`load` first, then `play`, `save`, `menu`, and whatever belongs to what was changed. After joining two branches also `check_doubled_cases.py`.

| Program | About | What it proves |
|---|---|---|
| `python tests/check_doubled_cases.py [FOLDER]` | 5 s | the same case twice in one `match` and the same function twice in a file. Joining two branches can leave that behind, and Godot says nothing |
| `python tests/check_documented.py [--data FOLDER] [--all]` | 20 s | everything is explained: every function has its line, every file of `data/` stands on a page, every program says what it reads and writes, no link and no name of a file leads nowhere |
| `python tests/check_setup_steps.py` | 10 s | reads `SETUP.cmd`, the exporters and the scripts: exporters that are not called, files the scripts open that no step writes, steps that stand before what they read. Run it after every new exporter |
| `python tools/named_check.py` | some minutes | rooms, figures, movements, noises, voices, music, films and flat pictures that scripts, doors and tables name and that are missing in `data/` |
| `python tests/check_noises.py` | 5 s | the rules by which noises are read from their scores, on small scores of its own; no disc needed |
| `python tests/check_text_codes.py` | 1 s | codes of a text that no line of the disc says, on a text of its own; no disc needed |
| `python tests/check_ring.py` | 1 s | nodes of the same name are taken in turn, on a small tree of its own; no disc needed |
| `python tests/check.py [ROOM ..]` | long for all | the converters: loads every room and figure and counts objects, triangles, pictures and doors. Right: all but four doors ([formats.md](formats.md)) |
| `python tests/check_batches.py [all]` | 1 min | meshes of the disc taken apart and written again are the same to the byte |

`check_models.py` with `make_mod.py` tests mods made in Blender; `check_engine.py`, `check_engine_mods.py` and `texts.py` need the PC version of the original.

## Without a recording

These need `data/` only (a few take saved games of the original as well). All of them end with `0 WRONG`.

### The way of the game: story, saving, days

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| play |  | 20 s |  | title, menus, walking with a made-up controller and keyboard: repeats, dead zone, one press for one page, controllers that come and go, settings that are kept, music that waits in a pause |
| save | [FOLDER with saved games of the original] | 40 s |  | some hours played, saved, loaded in a fresh field; both go on through rooms and nights and stay the same. Damaged files, the bed, the page itself |
| midnight_floor | [night,saved,fought,elsewhere,floors,rides [ROOM or ROOM:CAP ..]] | 60 min; one room of night 3 min |  | the seven mushroom caps of 123 to 126 at three heights and five places: midnight comes, a script orders another hour, he saves and loads, a fight begins; afterwards he stands on a floor and walks away. Waking in another room. `floors`: every floor of all rooms that can move; `rides`: the lifts of the Dwarf Tunnel, sand floors and ladders of 18a, 24d, 2f9 |
| save_beside | [`lifts`, `watch`, `sands`, `met`, `old`, `every` ROOM ..] | 6 min |  | saved every second while a script runs beside the player (lifts of the Dwarf Tunnel, Joaquel's watch, the sand floors of 18a), then loaded: the clock runs, the floors work; older games with half of it done are set right. No creature begins a fight in it, that would be chance; `met`: all creatures touch him from the moment he is put at an entry, none may fight him for 180 rounds, and after a fight that counted as won he can still take a step (1022). `every` (only when asked for, 20 min and more for a room): saved in every round of the ride, loaded twice in a row, the second time with 24 tasks of 40 ms holding up the threads |
| put_down | [ROOM ..] | 15 min |  | saved in a lift's shaft or on a sinking sand floor and loaded; then a fight won, fled or lost, the scene behind a lost duel, midnight, another hour, the room made anew, a fight that cannot begin, or saving once more, each before and after he is put at an entry: he is free, stands on a floor and can take a step (1022) |
| walk_same | [ROOM ..] | 1 min |  | Jack's single step against the original's functions written out line by line: 160 steps by chance in every room, beside walls, people and on moved floors; both end at the same place |
| auto |  | 30 s |  | the autosave: after doors, nights, fights and scenes, and when not; a folder that cannot be written |
| reload | `FROM TO [say]` (places in the list of rooms, 0 to 751) or `ROOM ..` | hours for all; in parts | `--fixed-fps` 60 | every door opens after loading as before it, and everybody is still there |
| by_hand | `[title fight ganz jarvis links bed book won smith trial asks mouse] [buttons stick keys]` | 20 min for all | `--fixed-fps` 60 | a player with real presses only, wherever the game waits for him; see _hunt.md (work notes, not in this repository). `by_hand_wander SEEDS ROUNDS [new, cards, states]`: the same player by chance, looks for dead ends |
| window | `[again] [sizes] [pages] [held] [shakes] [pictures=FOLDER]` | 15 min for all | window, `--position 4000,4000 --resolution 640x480 --fixed-fps 60` | bars come back to their places after ten times of everything, each moment in each shape of the window, controller out, another program in front, turbo, vibration. `window_wander SEEDS ROUNDS [rich, new, cards, states]`: the same by chance; every error counts |
| second_game | `[new, saved, cards] [from=game] [rounds=N]` | 3 min a kind | `--fixed-fps` 60 | a game begun after another one holds the same as in a fresh program; when somebody blinks next is not compared, that is chance |
| (hours) | `HOURS SEED FOLDER` | 20 min an hour | `--fixed-fps` 60; with a window also for what only pictures hold | `hours.gd`: one program for as long as a player plays; numbers.csv tells what grows. It stops below 4 GB of free memory |
| (long_evening) | `HOURS SEED FOLDER [one] [say]` | as long as it says | `--rendering-driver opengl3 --position 4000,4000 --resolution 640x480`, never `--fixed-fps` | `long_evening.gd`: the same at the speed of play: pictures.csv has the time of every picture, minutes.csv how much there is of everything, slow.txt what went on in the late ones |
| film_pace | `[plain] [FILE ..]` or `ends [turbo] [slow] [N ..]` | 12 s a film; `ends`: as long as the films are | a window; not `--fixed-fps` | `ends`: as a scene plays it, a film is seen and heard to the last picture and sound of the disc, also with turbo and with 12 pictures a second (film 3 with turbo in every run). Else: films run evenly when they are read ahead, and 300 orders without rest hold nobody up; `plain`: how they run without. Only a film that Windows does not have in its memory shows a difference |
| folders |  | 10 s |  | files of `data/` that are missing, damaged or come from another folder, and files that cannot be written |
| safe |  | 20 s |  | settings, saved games, mods and tables of `data/` that are cut, empty, wrong or from a later version; two games that write at once; the program stopped while it saves, write-protected files and folders; an hour of sleep in a film; the last controller pulled out |
| after_over |  | 20 s |  | game over, title, Load, the next fight won |
| title_again | [TIMES, 12] | 1 min | `--fixed-fps` 60 | with real keys, over and over in one program: a fight on the road is lost, a fight begun in a scene is lost, a fight is left by the menu; one title, the game before is gone, "Continue" or "New game" plays on, no error, the memory stays |
| over | [`hp`, `auto`, or `FILE:TOPIC ..`] | 60 s |  | a lost fight, a lost duel, HP that stay lost until he sleeps, 808.1 to the title, every topic of the three lessons, and the lessons with "Battle control: Auto" |
| end |  | 40 s |  | the end of both sides, "Continue" and "Strong from Start" |
| scene | `506:5,502:28 fights`, or `EVERY FROM [FIRST FILE]`; `seconds=N` | 30 s; at most 40 s, or N |  | scenes play to their end (`ends`), with `fights` with their fights |
| scene_rules | [POINT ..] | 12 s |  | orders of scenes, each against what the original does with them: points 159 to 175 of differences.md |
| fade | [FOLDER for a picture: needs a window] | 15 s |  | fades begin at the full colour, corners later where a scene says so; where a film lies |
| waits |  | 25 s |  | scripts wait for the right thing; what comes with a message |
| pace |  | 20 s |  | letters of a text one by one, as fast as in the original, and who moves the mouth meanwhile |
| ask |  | 20 s |  | where the hand begins and stops in a question, and in the choice of a talk behind it |
| script_end |  | 10 s |  | a script that is stopped does its last part once; the number by chance that is kept; blind and poisoned outside of fights; HP between two abilities |
| dark | [SECONDS] | 80 s |  | it gets bright again: rooms, doors, loading, a scene that ends dark |
| night | [`DAYS SECONDS`] | 30 s |  | the night that begins by itself at 23:59, and the clock that waits while somebody talks |
| night_plans | [SCENE:SCRIPT, ..] | 90 s |  | a scene orders a plan and a night follows: 21 scenes played to their end; who keeps the plan, who has what his own script of the night gives |
| night_story | [`bed late kept kept4 midnight noon`] | 2 min |  | 502.11, then a night as the player has it (bed at two hours, saved and loaded, awake through midnight, none), then 502.13 and 502.14 |
| nights | [SCENE:SCRIPT:SIDE, ..] | 6 min |  | tells more than it judges: scenes that give a plan just before a night, how many rounds lie between, the plan afterwards |
| week | [DAYS] [STAGE] [`control`] | 5 to 12 min a day |  | where everybody is at 48 times of a day after real nights, against a second game that works the same day out afresh |
| day_after |  | 40 s |  | after a fight won, lost or fled the story director runs again in the same room, and what he waits for by the hour comes, once |
| story_saves | LIST SECONDS SIDE FOLDER [PART OF] | 5 s a save |  | a player who closed the game anywhere in the story can go on: the autosaves of a run of `story_check` (with `SAVES=FOLDER`) are loaded, and the scene that came in the run comes again. `EVERY=1`: all of them, else the last one before each scene |
| fight_pairs | LIST STATE FOLDER SCENE.. | 1 min a scene |  | `FIGHTS=1`: scenes that order a fight with one behind it: the fight and the scene behind come, the game does not save by itself in between, and the autosave from before leads through the same |
| both_buttons |  | 20 s |  | circle and cross in the same round, in both orders, count as circle: he talks or stands, and does not kick |
| job_saves | LIST SECONDS SIDE FOLDER JOB | 1 to 10 min a save |  | `HELP=0 FIGHTS=1`: a player who closed the game in the middle of a job of the guild can finish it: the first, middle and last autosave with the job, and the last before the report, out of a run of `jobs_run` with `SAVES=FOLDER`. `EVERY=1` all, `ONLY=0021,0027` those |
| guides | - 0 [PART ..] | 15 min |  | `FIGHTS=1`: the order of things as the guides of radiata-decomp have it: what Nocturne's letter and the ball wait for, the hours of Thanos' call (116b), which jobs the choice ends, that no job can be given up, door 5 of room 8, who cannot be hurt (Gawain, Cross), and what every shopkeeper has before and after the choice. Parts: letter, hour, choice, guild, door, unhurt, shops |
| day_marks |  | 60 s |  | whoever passes a mark of his day has his own clock set by it; where a way begins that is behind a mark; who leaves the room before Jack is on his way in the next one |
| come_back |  | 40 s |  | where Jack stands when a scene or the end of a fight brings him into a room: every form of command 1c, 706.8 to its end, what everybody does after a night |
| back |  | 30 s |  | after a fight he is in the room it began in, whatever was noted before |
| hours | [FOLDER for pictures: needs a window] | 10 s |  | paper of the pause menu by hours played, the dial, scenes that set the clock |

### People, talks, friends, jobs

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| speaker | [FILE:SCRIPT ..] | 120 s |  | lines said by a second figure of somebody ("2#101"): its own mouth moves and nobody else's, the name is the person's; 501:16, 605:2 and 514:3, others by name: 506:10, 660:3, 760:1; nobody speaks, thoughts, no figure, signs of buttons, sides of the live pictures, larger and coloured letters, notes on paper |
| people_rules |  | 35 s |  | small rules about people, walls and heads, each against what the functions of the original say |
| person_values |  | 20 s |  | what scripts ask of people and their things: women, places in the bag, found things, names in texts, window 7 |
| gait |  | 20 s |  | how people get from standing into walking and back, beside the original's table; talk, kick, their clock |
| talk_clock |  | 60 s |  | somebody's own clock stands while he is spoken to and runs while he turns back after it |
| turn |  | 10 s |  | the turn that lies in a movement goes to the one who makes it, if the order says so |
| way |  | 10 s |  | the way that lies in a movement moves a person only if the order says so |
| route_height |  | 5 min |  | whom the ground does not hold goes up and down with his way, whom it holds passes under or over a point: ways made in the check, every way with heights in the plans of six people, the same people in their rooms, Gil's evening in room f0; when a glide ends, who can be held, walls for people in the air |
| moves_beside |  | 20 s |  | the scripts beside movements outside of fights do each thing in the round the disc says |
| face_clothes | [another heads.json] | 40 s |  | heads and faces outside of fights: each figure's own table, clothes without one, times of turning, the mouth in speech |
| kick_hold |  | 20 s |  | who answers a kick holds Jack until his script is over; a script of the floor that is over at once leaves the wall to his foot |
| recruit | [FIRST LAST, or WHO,WHO ..] [`told`] [`bed` or `awake`] [`load`] | 5 to 8 min |  | everybody who can be asked to come along: the way of each (friend_ways.gd), by the button for talking, until he is a friend. Fights count as won. In parts: `1 45`, `46 96`, `97 185`, `186 304` |
| friends_talk | [`told`] | 30 s |  | talks that give or take something for good, once with what they ask for and once without |
| friends_play | [`scenes,plans,guests,days,night,voice`] | 2 min |  | friends and guests in their own scenes: Ganz and Ridley join, plans that scenes give, ways that end before their hour, the night of Rocky, the voice of Cornelia |
| duel | [FIRST LAST] [`won`] [`lost`] [`fled`] [`agreed`] [`beside`] [`night`] [`load`] [`tomorrow`] [`told`] | 5 to 10 s a fight; 40 persons a part |  | everybody who challenges Jack after two kicks: the kicks by the button (the first is given directly; a case in which the button does not reach him later on is told as "direct" and is none of the cases in the last line), against whom, the words behind the fight, where he stands, whether one more kick is a fight again; `agreed`: the fights agreed in a talk and who is a friend after them |
| party | [FOLDER for pictures: needs a window] | 20 s |  | who comes along: every rule of the list of friends, and the way over the board, a saved game and a fight |
| job | [FOLDER for pictures: needs a window] | 25 s |  | the page of the guild's jobs: order, marks, sheet, both questions, Thanos' own script around it |
| thing_talk | [EVERY FIRST] [`each`] [`kick`] | 35 s a part; all: `6 0` to `6 5` |  | creatures, guards, signs and things that rooms place with a script: spoken to or kicked, each says or does something and ends. `ONLY=1061` takes one |
| talk | [FIRST LAST] [`kick`] | 50 s, then it stops |  | everybody spoken to once: the talks end. 222 of 272 speak |
| answers | [FILE to write all answers to] | 1 min |  | every question of the disc: as many answers as the original counts, the pen before the first line of the chosen one, and the script hears that one |
| clouds | [FOLDER for pictures: needs a window] | 1 min | `--fixed-fps` 60 | the clouds round the answers of a talk: places, order, colours, their side in shops and at a smith, choosing with controller, stick, keyboard and mouse; every question of the disc fits in |
| sides | [FOLDER for a picture: needs a window] | 1 min | `--fixed-fps` 60 | the choice of sides with real presses: the answer read before the pen is the side that comes |

### Rooms

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| rooms | parts, with commas: warp, lifts, caps, finds, chests, fights, doors, shade, ways, kind, time | up to 170 s a part |  | rooms with rules of their own, walked: statue places, lifts, mushrooms, chests, doors for everybody, shade. `time` measures and wants the computer for itself |
| room_script |  | 20 s |  | the start script of a room in a fight (all 80 rooms), one fight there and back, a start script that ends early |
| near_far | [`NEAR_FAR=file`] | 20 s |  | things with a version for near and one for far: one of them is there at a time |
| hand_trail |  | 10 s |  | the dark streak behind the hand of the menus, beside the places of the original in two shops |
| after_pose |  | 1 min |  | poses after a fight and what scripts order beside it; food gone from the hand of who is struck while he eats |
| light_size |  | 1 min |  | lights that heal are as large as who they stand on, and flash once |
| guard_flash |  | 1 min |  | two flashes of who strikes right after a guarded blow; the defeated grow black as they fade |
| room_values | [`look FOLDER`: needs a window] | 10 s |  | lights and the strength of the glow that go by the hour (1465), wind that swells, the skies of the last fight, wings and rings whose picture slides |
| chests | `FROM-TO` (places in its list, 0 to 74) or `ROOM ..` | 20 min for all, 10 chests 2 min |  | every chest kicked open once: what comes out, open and empty after loading and when he comes back |
| chests_back | `[ways=duel,door ..] [ROOM ..]`, or `pictures=FOLDER [copies] ROOM ..` | not timed; begin with a few rooms | for pictures | emptied chests and all else that scripts move, seen again after each way back into the room: a door, a fight, a fight with a person, a night, an order, a loaded game |
| finds | `LIST` (finds.csv of radiata-decomp) `[FROM-TO or ROOM ..]` | 5 min for all 164 rooms |  | everything hidden in crates, trees and pots, without the chests: what a kick brings, nothing at the second, nothing after he has been out, again after a night where the disc says so. He is put beside it, not walked |
| behind_doors | `FROM-TO` (places in the list of rooms with doors) or `ROOM ..` | hours for all; in parts |  | every door gone through once: the room and place its record names, ground, free, room to walk. Doors that refuse, talk or begin a scene are told, not judged |
| door_people | `[ROOM ..]` | 3 min |  | other people at the swinging doors: one who comes and one who goes in ten rooms, the door opens, is heard, shuts, Jack stays free in his room. In 3ac two in a row, Jack in the doorway, Jack through it right behind; a door that is locked for Jack |
| door_rules |  | 10 s |  | every condition of every door true and untrue in all combinations. 95 rooms, 192 doors, 808 cases |
| plate |  | 30 s |  | one press with several things in reach: a name plate goes before the person, the person before the lift; behind both nothing is left on and he is free |
| fight_small |  | 30 s |  | small rules of fights, a case each: whom a blow has met, percents of the reward, the combo behind the menu, a new weapon in a fall, the look of a late figure, abilities shared in a link |
| small |  | 30 s |  | small rules outside of fights: figures and particles used again, time from rail to rail, rooms not entered, who hangs on whom, lost weapons in live pictures, the fifth of the party, a companion's own ability |
| wall |  | 20 s |  | a wall that is examined in full walk holds Jack (room 209); a script that leads him against it gets him through; a game saved behind it goes on at an entry |
| tilt |  | 50 s |  | who is turned about more than the upright axis: Jack on slanting ladders, the turn a scene gives, the axes beside those of the original |
| glow | [ROOM,ROOM ..] | 90 s |  | everything glows that a room has marked for it |
| pictures | [ROOM ..] | 60 s |  | pictures in rooms that slide or are films: each finds its surface, keeps its pace, waits for its order; animals blink through all pictures of their lids |
| stock |  | 20 s | also once with a window | rooms and figures ordered from the reading thread and fetched in the same moment: no two threads wait for each other for ever |
| same |  | 40 s |  | tables read by other threads, the list of who is in the room and the shaders drawn beforehand are the same as without them (_speed.md (work notes, not in this repository)) |
| ahead_near | `[wide] [ROOMS] [SECONDS]`, or `stand MINUTES [wide]` | 20 min for 30 rooms, 5 for `stand 15` | also window | only who comes into this room or behind one of its doors is read ahead: the next room out of the plans is right, nobody comes in unread, memory, longest round and picture. `wide` = as it was before, then the memory is WRONG (_speed.md (work notes, not in this repository), 1023) |
| fight_ahead |  | 60 s | **window** | bodies of a fight are put in behind the old picture, one piece a round; the figures of a spell are built while it is called; whom creatures would call and the scenes a room names are read before, and the rooms of a scene in the order it goes to them; several rounds in one picture draw the display once (_speed.md (work notes, not in this repository)). Without a window only the reading |
| turned |  | 10 s |  | how figures of attacks are turned: as a hand, a weapon or their maker, by three angles, once or in every round; blasts as large as their target; movements that end sooner; fighters that grow dark as they fade; powder and Flee Ball in the hand |
| looks |  | 10 s |  | the colours and laid-over movements an attack gives the figures it sends off, leaves behind and shows; looks and noises of the ball that drains on each way (`battle/looks.json`) |
| mark_store | [FILE,FILE..] | 90 s | **window** | each figure of attacks and spells that is used again is the same as a freshly built one, in every variable, node, material and particle |
| world |  | 20 s |  | small rules of the world, each with made-up scripts or one source of particles |
| track |  | 5 s |  | how a value goes on outside its keys, and the tracks of one axis |
| shade |  | 5 s |  | copies of bodies for the second shadow map are never on a layer the player sees |
| shade_reach |  | 5 s | **window** | sheets of known height drawn into the map of the shadows: height, darkness and lower end read again (2102) |
| coats | none; `rule`, `look OUT FILE ..`, `speed MANY FILE ..`: need a window | 10 s |  | fur, shine and second pictures: every layers.json fits its figure or room; `rule`: the shaders against the console's rules |
| particles | [FOLDER for pictures] | 80 s | **window** | head start and tails of new particles, births on a mesh, colour handed on at death, calls of the living, colour at the first step, thinning far away (1460, 1462, 1463) |
| hidden_sparks |  | 20 s | **window** | a source of particles that a script has hidden gives out nothing, and goes on when it is shown |
| opacity |  | 5 s | **window** | opacity up to 255/128 against the console's rule, added, taken away, laid over |
| mix | [FOLDER for pictures] | not measured | **window** | reads pixels: a creature, Jack with hair and weapon, a companion and a wall at half opacity show no dots, and bodies then only their front |
| even | `ROOM X,Y,Z,DEGREES STICK_X STICK_Y` | not measured | `--fixed-fps` 120, 144 or 60 | Jack glides evenly over the picture when more pictures are drawn than there are rounds |
| special | words (stones, totems, mines, ladders, sand, same, walls, climbs, homes, answers, vault, axe, pads, music, odd, back, up), rooms, or `FROM TO` | up to 5 min a word |  | the list of special rooms of radiata-decomp: words judge, the rest writes out what came of each act |
| switched |  | 20 s |  | parts of rooms and figures that are hidden from the start: shown by their own movement or by a script, whichever came last |
| room_shapes |  | 20 s |  | things of rooms that change their shape: all of the list have theirs, the stem of the lift in 126 stays under its cap, doors go by order, flowers by the hour |
| surface_more | `look OUT ROOM:ENTRY ..`, `figures OUT`, `glow OUT ROOM ..`: need a window | 40 s |  | every room and figure of surface_more.json: its flat triangles have one colour and stand where they stood, its pictures are shifted or marked; pictures on figures that slide in whole texels, after 50 rounds; the glow of a room; the glint against numbers worked out by hand; without the file nothing differs. The engine says `Parameter "material" is null` for some rooms, see _hunt.md |
| after_fight |  | 40 s |  | fights won at once in three rooms, 5 and 75 minutes of the game long: how many sets of movements are read only in the round in which the room comes back (none may be) |
| warps |  | 20 s | window | what bends the picture: lying flat it shows just what lies behind it, bent it does not, and with its opacity at 0 nothing differs |
| skins |  | 20 s | window | the skin of Zerotone and Skypulsar shows what is behind it, the right way up; at opacity 0 the second view sleeps |
| mirror |  | 10 s | window | a mirror shows the point of its picture that the program of the disc works out, for 8 directions |
| wind_tube |  | 60 s |  | winds in a tube blow as far and as strong as the code says; figures with nothing but particles are made; Valkyrie's sword is away until line 17 |

### Pages, shops, input

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| menu | SAVED-GAME-of-the-original [FOLDER for pictures] | 20 s |  | every page of title and menu by its buttons: wearing, throwing away, saving, going on |
| controls |  | 80 s |  | every page by keys, by a controller and by the mouse alone; the names on the page "Controls" do what stands beside them |
| press |  | 7 s |  | which presses a page takes, one by one and in the same picture |
| stuck | [PRESSES SEED] | 60 s |  | no page stays deaf: each is pressed wildly, left alone for three seconds, and then every button has to count |
| pages | [FOLDER for pictures: needs a window] | 15 s |  | rules of the pages by presses, and the plain page where the game's picture is missing: paging, how many, tabs, for whom, status, friends, combo, purse |
| own_hands | [FILE.png: needs a window] | 20 s |  | mouse, keyboard, controller and our own settings where they meet |
| box | [FOLDER for pictures: needs a window] | 20 s |  | window 7 in all its kinds, with many things, one and none; window 24 |
| bag |  | 10 s |  | a full bag and one more thing found: only the piece that lies there goes |
| map |  | 10 s |  | the map opens with its button, knows every area, shows names and floors, takes one from statue to statue |
| sign | [FOLDER for pictures: needs a window] | 15 s |  | the name of a place on entering, notes about the party, noises and held cross of the plates (1285, 1286), noises of the running money (2038) |
| reels | [`chance`] [ROOM ..], or `look FOLDER`: needs a window | 5 min, a room 60 s |  | the lottery: its chance in 400,000 games, a game won and one lost at each of the four sellers |
| extras | [FOLDER for pictures: needs a window] | 40 s |  | what the playtest added: leads that change, auto battle, growing spells, healing, smiths, CP |
| worn |  | 10 s |  | what things worn do outside of fights |
| load |  | 20 s |  | every script can be read. Run it first: a script that a change elsewhere has broken is found by nobody until it is used |
| sound |  | 90 s |  | of music and noises what can be proved without ears |
| music_ways |  | 60 s | `--fixed-fps` 60 | the music on every way: doors, a night, fights (also behind the old picture that dissolves), a scene after a fight, the page for saving, a loaded game and older saved ones, the settings of the title |
| sound_ways |  | 30 s | `--fixed-fps` 60 | what ends sounds and what keeps them: a change of room, the night, a closed message, a voice of the same group, people who are hidden; the noises of pages without a game at every picture rate |
| room_sounds |  | 60 s | `--fixed-fps` 60 | noises without end (wind, water, fire) in six fight rooms, none in a lesson, none left or doubled behind it, the ear at the camera; menu and map silence the room, not the music and not themselves |
| sound_wait | `times=N`, `guarded`, `unguarded`, `fights` | 3 min | with a window and `--audio-driver WASAPI`, never `--fixed-fps` | what the wait of `sound_guard.gd` costs in a town and a fight, with it and without in turn; without a sound it does not say anything |
| sound_rates |  | 2 min | never `--fixed-fps` | noises and music at 30, 60, 120 and all pictures a second and in turbo: each noise once and at once, the music at its own speed |
| left | `rounds=N`, `seed=N`, `quiet`, `unguarded` | 7 min | `--fixed-fps` 60 | a game left at any moment while other threads read: only a run that says how many times it went is a good one |
| by_hand_more | [`title`, `volty`, `things`] [`say`] | long for all | `--fixed-fps` 60 | loading, a damaged game, the title by mouse; volty attacks with every kind of weapon; things on companions and enemies |
| by_hand_pages | [CASE ..] [`buttons`] [`stick`] [`keys`] [`say`] | long for all | `--fixed-fps` 60 | the pages of every day with real presses only: menu, shops, "Equip?", smiths, jobs, map, beds. The cases stand at the head of the file |

### Fights: rules

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| fight_falls |  | 60 s |  | falls without a blow, who is thrown when a link breaks, flyers who are held still, who loses whom from sight, when a guard can be thrown open (1640 to 1646) |
| fight_rules |  | 20 s |  | rules of fights read from the original: speed, second blows, movement 19, ends, gauge, surprise, stealing |
| fight_walks |  | 60 s |  | walking and choosing in fights: height of a place, target without HP, whom confused ones aim at, Guard Link, when the next blow may be asked for (1288 to 1299, 1800, 1802) |
| fight_ways | [FILE: distance of the camera in a recording] | 15 s |  | small rules: the camera in a combo, dropping an attack, the halt of the world, fire, hits in the air, rewards by what is worn |
| fight_bars | [FOLDER for pictures, then with a window] | 60 s |  | the bars of a fight: the flash over the full gauge, most HP, sliding in after the menu, the name of an action, whose bars there are |
| menu_fight |  | 30 s |  | what a fight has added shows in the menu; a gain of 0 HP; each healing thing with a number of its own; an ability chosen in a fight without consequences |
| fog |  | 60 s | window, for the particles | the switch of the fog: off nothing is changed, on everything but what is marked takes it |
| room_lamps | [`all` [FROM TO]], `shots OUT`: needs a window | 10 s |  | lamps on walls, things and people: sums for a few rooms against numbers worked out by hand, never more than four lamps; Jack, his weapon and two figures of spells by the place of each mesh; `shots`: Jack lit by his feet and by his meshes in seven rooms; `all` opens every room that has one |
| lens_flare |  | 10 s |  | the lamp in the lens: which rooms have one, and its numbers (needs data/flares.json) |
| lens_opening |  | 30 s |  | every opening of the lens that a scene orders stays between 0.5 and 44 |
| flare |  | 20 s |  | a part of the lens flare that reaches past what the console can number is left out as a whole |
| fight_end |  | 10 s |  | the rules that end a fight asked one by one, who may flee, the time left, running away |
| mark_again |  | 20 s |  | signs, sparks and traces that are taken again: every movement behind every other gives what a new figure gives |
| lent_moves |  | 10 s |  | movements that mages borrow from others fit their bodies: face and bones stay in place, the arms do what the donor does |
| fight_after |  | 10 s |  | what flies when a fight is decided, who fled is still seen, white or black at the end, who has lost falls to the ground and stays there until it is black |
| ghost |  | 5 s | window, `--fixed-fps 240` | the look of a dream: the shot before melts away as fast as in the original, and nothing of it stays; a page over it is sharp at once, and the look goes on behind it from where it stood |
| skip | `[FILE:SCRIPT,.. or new] [seconds=N] [say]` | 5 min |  | fourteen scenes, each watched and skipped from the same start: the game is the same afterwards, with the same questions and plates on the way |
| fight_orders | [ROUNDS] [ROOM:FOE,FOE ..] | 40 s |  | what movements order besides blows: faces, noises that stop with their movement, nothing left over |
| fight_sounds |  | 10 s |  | the noises a fight orders itself: how loud, from where, when none |
| fight_floor | [ROOM ..] | 25 s |  | floor areas that are off in a fight, and back afterwards |
| fight_walls |  | 40 s |  | walls that vanish before the camera, in every room that has them |
| fight_menu |  | 10 s |  | the menu in a fight: commands, things, Flee Ball, circle, a member of a link (1803, 1806) |
| fight_press |  | 60 s |  | the same in a played fight by the button: the fight stands meanwhile |
| fight_pause | [FOLDER for pictures: needs a window] | 15 s |  | the big menu in the middle of a fight |
| fight_look | [FOLDER for pictures: needs a window] | 25 s |  | every page of the menu in a fight as it is drawn |
| ailments |  | 10 s |  | ailments, death at once, Last Resort, critical hits, what a volty attack leaves out |
| auto_combo |  | 2 min |  | Jack led by auto battle strikes his combo to its end: each kind of weapon, seven combos, blows that meet and blows that miss; and not at somebody without HP |
| japan | `[FOLDER]`, what tools/export_voices_japan.py has written | 10 s; with the folder 1 min |  | Japanese voices: wave, length, mouth, places and limit of their own, cries in the sets of noises, the change in the game, the line in the settings only when the voices are there |
| auto_stand |  | 1 min |  | Jack led by auto battle never stands three seconds: each kind of weapon, combos of one to five, a companion who is well or ill and nearly down, Jack confused, a script that stands for ever |
| blast_holds | `jack` or `ganz` = one part | 3 min |  | Volty attacks by themselves with a full gauge: none while Jack leads the group; with Ganz marked those of companions, none before 30 seconds; Jack in auto battle only with one he has learned |
| menu_in_link |  | 10 s |  | values of all before a link and after it with the big menu closed in between, Jack's style after a change of weapon, a chosen ability on the other side and away from the party, poison of opponents |
| few_threads |  | 15 s | window | with four threads (override.cfg, see its head): figures with fur and files read ahead do not wait for each other for ever |
| ill_walk |  | 50 s |  | how the ill walk, halt and stand; orders of a leader who is out; burning while a thing is used; the number of a healing |
| ill_lesson | [FOLDER] | not measured |  | Jarvis' lesson about ailments (500.7), played to its end twice: by a player who works stick and buttons when he is bound, and by one who does nothing |
| hits |  | 25 s |  | who hears of a hit, and what comes of it |
| gone_and_high |  | 15 s | window for one part | an order about a friend who has left, the way towards somebody higher or lower, the size of the smoke of a Box Link |
| helps |  | 20 s |  | which companion can cure what, and what scripts do with it; the guard thrown open; values a script asks for |
| hp |  | 15 s |  | nobody has more HP than his most |
| minds |  | 15 s |  | how fighters make up their minds |
| script_rules |  | 20 s |  | whom a battle script means, finds and hears of; what it is told between two combos |
| order_ends |  | 15 s |  | orders and commands whose person has left the fight, an order after Play Dead, whom a confused one aims at, healing that begins again, what fire takes |
| known | RECORDING | 10 s |  | a companion obeys only commands he has learned |
| pad_clocks |  | 7 s |  | what becomes of cross and square pressed before or during a flinch; the stick on guard; volty blows in a combo; the length of a halt |
| presses |  | 40 s |  | no press is lost that the original hears: square with cross and R1 while a thing is used or in a link, a very short one, one that has closed a page |
| grab_keys | [FOLDER [`stick`, `buttons`, `turbo` ..]] | 75 s |  | a holder shaken off with real keys in a real field |
| revived |  | 20 s |  | Jack falls while a companion leads and is brought back: the computer leads him again |
| joins |  | 2 min |  | who joins or leaves in the middle of a fight, rushes, guards, vanishing within an attack |
| used |  | 80 s |  | every thing that can be used in a fight, used once |
| shouts |  | 30 s |  | single rules of what is called out, of miracles and of fleeing |
| calls | [FOLDER for pictures: needs a window] | 25 s |  | what is called out: command, answer, who comes first, what cuts a call off |
| head_notes | [FOLDER for pictures: needs a window] | 20 s |  | the sign over a head for what commands and links give |
| signs | [FOLDER for pictures: needs a window] | 15 s |  | every sign at a fighter comes, stays as long as it should, and goes |
| shown |  | 10 s | also once with a window | every figure that an ordinary attack makes is shown and gone afterwards |
| missile_places |  | 30 s |  | whom the figures of an attack are for, where they begin, which a big spell sends at its level, with which movement they begin and whether they strike then |
| boxes |  | 15 s |  | two figures touch; where missiles begin; the original's sums written out |
| hangs | [beginning of a set's name] | 25 s |  | parts that change hands within a movement: on what they hang in every round, and that none leaps |
| figure_films |  | 95 s |  | films on figures that go with their movements |
| link_rules |  | 45 s |  | single rules of the links and of volty attacks, each set up by hand |
| link_deeds |  | 45 s |  | what single links do beyond their formation |
| link_page | [FOLDER for a picture: needs a window] | 20 s |  | the small page of links in a fight |
| lesson_keys |  | 20 s |  | the questions of the lesson about links, answered by presses |
| lesson_shows |  | 40 s |  | the bars are there only while Jack practises; a button the teacher has shut makes the noise for no (1368 to 1370) |
| volty_start |  | 20 s |  | when a volty attack may begin |
| film | [WHO_SET,.. or `all`] [FOLDER for pictures: needs a window] [ROUNDS] | 5 to 10 min for all |  | every volty attack with its film, from the button to the end. A person or set that was asked for and has no film is WRONG |
| practice | [kinds of weapon, 1 to 4], or `fought [KINDS]` | 40 s a kind |  | the book of lessons: all 80 won one after the other, one lost, one left. Won by the button of the tests; `fought`: the first four of each kind really fought |
| zoom |  | 20 s | **window** | as in a played game (`PortTitle.as_played`): a fight, then a lesson, begins in the field: how long the old picture lasts, that nothing moves behind it; where see-through parts are sorted |
| zoom_ways | [FOLDER for pictures] | 60 s to 4 min | **window** | the same, also as in a played game, while the player presses everything, pauses or plays with turbo; two fights in a row, a save right after |
| bands |  | 20 s |  | the bands six missiles draw behind them: how many, from when, how solid, and whether the hit takes them away. `PORT_TRAILS=FILE` tries another list |
| kept |  | 30 s | window for pictures (`PIC=FOLDER`) | figures a fighter keeps beside him and sends off later: the four swords of Nyx; the cloud of a Deathclover that is hit and its ailments; what an attack still sends in the picture in which a hit breaks it off |
| mark_seen |  | 20 s | window for pictures (`PIC=FOLDER`) | parts of thrown figures that no movement names are seen, unless the model file hides them |
| missile_leaves |  | 20 s |  | a fire, beam or arrow still held goes when its sender is broken off; what was let go before flies on |
| laid |  | 20 s | window | the ring of the place where one saves: turns its frame, lets stars go |
| heads |  | 40 s |  | the leader of the party and the one the player leads: whom the story, the enemies and the pictures mean when they are two |
| feet_off |  | 20 s |  | the feet of the arms of the Trap Octopus are off once one has been thrown down, on again while it rises |
| beaten | [NUMBER ..] | 5 min |  | who has a battle script is beaten in the middle of something, and the fight comes to its end. Without a number the bosses of the story |

### Whole fights

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| bosses | `rules`; or `play FILE:SCRIPT [lose] [alone] [trace] [auto] [herbs] [LEVEL] [seed=N]` | 20 s; a fight some minutes |  | bosses with rules of their own; `play`: a fight of the story from its scene to what follows. `PIC=` for pictures needs a window |
| gauge_story | [SCENE:SCRIPT[`:hand`], ..] | 5 min |  | five fights of the story that a volty attack of the enemy ends: the last loss of Jack's side falls into such an attack, and the enemy still has HP |
| fights | [NTH [FIRST]], or `room=158` [`say`] | 5 min | `--fixed-fps` 60 | a fight begins in every room where somebody can be fought |
| ends | [FROM TO], `ROOM:WHO ..`, or `story`; [`say`] [`long`] | 5 min for six rooms | `--fixed-fps` 60 | fights with creatures played to their end and back into the room: nobody stands still for ever, hangs in the air, is nowhere |
| friends | [FROM TO] [`say`] (groups 0 to 58) | 10 min for a few groups | `--fixed-fps` 60 | everybody who can be a friend, three at a time, in a real fight beside Jack |
| freeze | SEED SECONDS [SCENES] [WAYS] | as many SECONDS |  | looks for fights that never end |
| evening | `short`, `turns=N`, or `all` [`from=N`] [`to=N`] | 9 min, short 3, all 12 | with a window, `--fixed-fps` 60 | the last of several equal rounds adds no memory; with `all` it only says how large the stores become |
| leak | [one of the actions] [`times=N`] | 2 min an action | `--fixed-fps` 60 | nothing stays behind when an action is done over and over |

## Against recordings of the original

A recording holds what the original (the PC version in `recomp`) did with the same buttons, round by round. **Recordings are the game's data and not in the repository**, so these run only for somebody who has made them. The names (w1, h2 ..) are those used in the documents. They set `PortFight.recorded_rate`, because the recordings ran 60 pictures a second and the console 30. "A stage only": the room and places of the recording are used, the test is against the rule as it was read.

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| check | a walk (`check.gd`, without `_check`) | 70 s |  | way, camera and bones while walking: 0.03 cm off in Jack's room, 0.2 cm in a field on average |
| step | a walk | 2 min |  | sound of the steps: 30 of 30 in the same picture |
| beside | SAVED-GAMES NUMBER FOLDER "STEP .." [SETTINGS] | as long as the steps |  | does with the port what a recording did with the original, to lay both beside each other |
| hair | RECORDING [PACE] | 10 s |  | how far each bone of hair and cloth is from the original's; the figures are in _hair.md (work notes, not in this repository) |
| hair_moves |  | 6 s |  | how strictly hair follows a movement, against values read out of the original (they stand in the check) |
| stride | w1 w2 w4 walking; b1 b2 b3 blows; g2 g3 guard, dodge; `ANEW=1` | 10 s |  | movement and time in every round: w1 149/149, w2 239/239, w4 129/129, b1 153/169, b2 164/169, b3 149/149, g2 167/169, g3 98/119 |
| harm | h1 h2 | 5 s |  | each hit again by our rules: loss, flinching, falling, getting up. 29 of 29 |
| brain | e1 e2 | 20 s |  | battle scripts stand at the same step: 1144 of 1147, 1094 of 1157 rounds without dice |
| follow | e1 e2 | 50 s |  | enemies and companions, body and script running on by themselves: e1 125 of 127 for the one it is judged by |
| fight_faces | FILE .. | 95 s |  | faces in a fight: 97 of 100 rounds the same, or it is wrong; a shape of the face that is missing here counts as one that never moves |
| blows | list made by `tools/blows_flights.py` | 5 s |  | flights and bounces: 6 of 479 records differ, all in the standstill of a hit. Counted before a turn to the other side began the comparison anew, so there may be fewer |
| volty | brain_v1 | 10 s |  | filling of the gauges, price of a volty blow; ailments and effects by the rule. 56 questions |
| magic | h2 | 35 s |  | a mage's three balls; every kind of missile ends. A recording in which nothing flies is NO VERDICT |
| link_signs | [FOLDER for pictures] | 40 s |  | four links begun and ended by button presses in a played fight, each with its signs over the heads; whether somebody stands where a call would be shown |
| links | h2 | 50 s |  | a recording as a stage only: all ten links, by the rule |
| helpers | h2 | 20 s |  | a recording as a stage only: the figures of commands |
| flight | h2 [FLYER ..] | 20 s |  | a recording as a stage only: flyers, walking up before a spell |
| grab | h2 | 70 s |  | a recording as a stage only: who takes hold of whom |
| miracle | h2 | 50 s |  | a recording as a stage only: every miracle of every priest |

## Against saved moments of the original

Lists made from saved states of the original, or its saved games; not in the repository either.

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| people | MOMENTS.json | 60 s |  | who is where at that hour: 141 of 143 there, 94 within 2 cm |
| wild | `MOMENTS.json 300 214` | 80 s |  | creatures: 214 of 223 shown or hidden as there; fewer than the last number = WRONG |
| air | FILE.json | not measured |  | colour and fog of rooms: colour 220 of 228, fog colour 140 of 142, depth 137 of 142 |
| shadow | MOMENTS.json | not measured |  | lamps, darkness, plane of shadows: darkest lamp 193 of 211 |
| shadow_plane |  | 10 s |  | the level on which the shadow of a stretched body ends, in nine saved moments of the original (2103) |
| shadow_place |  | 15 s |  | the lamps for a shadow are asked from the body and not from the feet, at the door of room 3be |
| place | FILE | 45 s, then it stops |  | places, figures, movements, camera of fights: 933 figures, 134 cameras |
| fight | FILE | 2 min |  | values of fighters: 165 of 181 in attack and defence |
| items | FILE [FOLDER for pictures: needs a window] | 15 s |  | goods and prices of shops, bonuses: 18 of 18 lines, 765 of 765 people; then buying, selling, using |
| reward | FILE | 30 s |  | levels, growth, ends of fights: 534 of 630 levels; the rest are bad images |
| result | FOLDER-of-saved-games NUMBER [FOLDER for pictures: needs a window] | 50 s |  | rules of the page after a fight: presses, order of notices, cards of new levels, exchanging things without room |
| look | FOLDER-of-saved-games [FOLDER] | 45 s |  | all pages of the menu: a picture and a place of the hand for every line |

## Robots that look for trouble, and measurements

They play much and tell what is odd. For most there is no 0 to reach; compare before and after a change.

| Check | Arguments | About | Needs | What it proves |
|---|---|---|---|---|
| story | `LIST SECONDS [SIDE] [FILE]`; `FIGHTS=1`, `WEAK=1`, `RELOAD=1`, `SHOTS=..` | as many SECONDS |  | a whole game from New Game to the title. LIST is `docs/scenes.csv` of radiata-decomp |
| story, `KEYS=1` | the same | as many SECONDS |  | the answers to questions are found with the stick and pressed; "KEYS: .. does not get to" = an answer cannot be reached. "SHUT IN" = Jack was given back where no step is possible at that moment, "WALLED IN" = two and a half seconds later he still cannot move: that is a fault |
| closet |  | 5 min |  | room 209, both ways in: from every place of the closet the player gets out with stick and button |
| keeper_hours | `[WHO ..]` | 5 min |  | the hours of the 28 keepers over whole days with all their plans, beside those read from the original; `shop_hours` asks the same of a played file |
| shop_hours | `LIST SECONDS SIDE FILE [PERSON..]`; `EVERY=3` | 1 min a seller |  | when and where each seller really sells on the day of FILE, spoken to at every hour |
| honest | `LIST SECONDS SIDE FILE`; `FIGHTS=1` | as many SECONDS |  | the same by an honest player: he walks, waits for the hour, sleeps, fights with the strength he has |
| jobs_run | `LIST SECONDS SIDE FILE JOB`; `HELP=0 FIGHTS=1`; `KEEP=FILE` keeps the state | up to 12 min a job |  | one job of the guild from the counter to the reward, on foot |
| chain_run | `LIST SECONDS SIDE FILE STEPS FLAG,FLAG..`; `HELP=0 FIGHTS=1`; `KEEP=FILE` | up to 15 min a chain |  | a chain of jobs and scenes beside the story, on foot; at its end the flags have to be on which friend_ways.gd sets by hand. After each step stands what it has changed: dagols, things, friends, who goes with him. `hear WHO` writes down what somebody says, `is FLAG,FLAG` asks on the way, `from FILE` goes on with another state, `say 1,2` gives the lines of the next answers, `kick AREA` kicks, `quick kick:206,on:201,door:4` does it without a pause (the caps of room 123) |
| friends_run | `LIST SECONDS SIDE FILE WHO,WHO..`; `HELP=0 FIGHTS=1`; `KEEP=FILE`, `LATER=1` | 1 to 5 min a friend |  | friends who take several steps or days, won on foot with days passing by themselves; refused, beaten and too early as well |
| sweep | `RESULTS first or last SECONDS [SCENES] [MARKS]`, again and again | as many SECONDS |  | every script of every scene: does it end, what does it ask for in vain. Read with `tools/sweep_report.py`. Needs `SCENES=../radiata-decomp/docs/scenes.csv` in the environment: the room each scene begins in; without it most begin in the wrong one |
| room | `RESULTS SECONDS [ROOM,..]` | as many SECONDS |  | every room at three hours and all scripts of its floor |
| day | `ROUNDS [EVERY]` | 45 s, then it stops |  | people who get lost, scripts that hang |
| door | `NTH [FIRST]` or `room=1f` | 50 s, then it stops |  | goes through every door with a script |
| kick | `NTH [FIRST]` or `room=1` | 48 s, then it stops |  | what moves when kicked, what moves by itself |
| things | `EVERY FIRST`, `room=ID,ID` or `only=ID:NUMBER,..`; [`each`] | 85 s, then it stops |  | kicks everything a kick starts something with: what answers, what is not over in time |
| move | `ROOM [EVENT]` | 60 s |  | which drawn parts of a room really move |
| touch | `ROOM,.. or all [HOUR]` | 50 s, then it stops |  | does a creature begin a fight, by surprise or not |
| bump | `ROOM HOUR PERSON` | 20 s |  | Jack walks at somebody: never nearer than both radii |
| feet | `EVERY FIRST` or `room=ID,ID` | 85 s, then it stops |  | does anybody float over the ground or sink into it |
| camera | `EVERY FIRST` or `room=ID,ID [at=N]` | 80 s, then it stops |  | the walking camera: leaps, trembling, something solid before him |
| carried | | short | | what people hold and wear in fights, rooms, volty films and beside texts is visible and has pictures; hidden parts of bodies have a reason |
| phys | `walk`, `people`, `lifts`, `doors` with `EVERY FIRST` or `room=ID`; `replay FILE` | 45 s, then it stops |  | Jack in walls, off the floor, leaping, trembling; floors that carry him |
| smooth | `WHAT,.. SECONDS [log=] [only=] [each] ..` | as many SECONDS for each |  | jumps of places, headings and parts from round to round |
| show | `ROOM:FOE,FOE ROUNDS` | 3 min |  | counts numbers, sparks and noises of a fight, and what stays behind |
| head | [FILE ..] | 70 s |  | asked and got angle of the heads of seven figures, beside values taken when they were right to the eye |
| shapes |  | 3 min |  | bodies that are rectangles against exact mathematics. 25 of 90,000 pairs are judged otherwise, as in the original; more = WRONG |
| facing |  | 20 s |  | parts seen from their front only (20b, 325): the front is that of the whole matrix; a part that moves takes its second turn along. `FACING=FILE` tries another facing.json |
| stutter | `[file=WHERE.json] [slow=20]` | 5 min | **window**, without `--fixed-fps` | each picture later than 20 ms on one way through the game, with where its time went. No right or wrong; two states can be compared when the graphics card is equally busy |
| speed | `[title,rooms,fight] [,cold or ,warm] ..` | minutes | window for times between pictures | times. Only with the computer free |
| slow | `[walk,fight] [most=N]` | 2 min | **window** | how many rounds of a fixed walk and one fight are longer than 1/60 s, and the worst of them. Three times, the lowest counts. Only with the computer free |
| speech | FOLDER for pictures | not measured | **window** | five pictures: one line, two, three, questions |
| letters | | short | | every sign in the texts of the game and of our own pages has a picture in the letters, a width, and stands in the font for labels |
| as_original |  | 20 s |  | when the stick is looked at, when a kick or a talk is refused, the middle pace, how the camera of a fight gets going |
| scene_words |  | 20 s |  | sprites with several values, moving pictures that are stopped, command 25, a second movement, colours of single parts, pull, missing places, values 38 and 44, turns of the camera |
| begun_beside |  | 20 s |  | a fight ordered during a change of room or a night, a scene that begins where he wakes, whose script the scene beside a fight is |
| camera_lead |  | 5 s |  | from where the camera measures the angle towards the enemy |
| corner_and_sides |  | 10 s |  | the corner below a spoken line, the live portrait that changes sides, the plate that says how much money one got |
| door_swing |  | 10 s |  | how wide a place a swinging door keeps Jack out of (1565) |
| fight_small |  | 15 s |  | small rules of fights, each with the shortest case that fails without it |
| fight_speeds |  | 15 s |  | how fast things are used, spells let go and blows struck |
| framing |  | 10 s | window | the picture shows 448 of 480 lines (831) |
| gap |  | 10 s |  | two bodies are as far apart as the films are told (1564) |
| looks_up |  | 5 s |  | a body turns up or down towards somebody only with bit 6 (1562) |
| menu_details |  | 30 s |  | small things of the menus, one case for each |
| menu_ways |  | 30 s |  | when a button counts in the menus, and where the hand begins |
| pages_go |  | 20 s |  | how long closed pages stay on the screen, and how long the script waits for them |
| windows_play |  | 40 s |  | the board of the guild, the bed and the menu in a game that runs by itself, with buttons as events: after a page is left its script goes on |
| plate |  | 20 s |  | one press with several things in reach: floor, person, door (761) |
| queue |  | 10 s |  | movements without "at once" wait for the round that runs; what a script waits for; the body of somebody who hangs |
| shadow_tone |  | 10 s |  | the colour of flat shadows |
| small |  | 15 s |  | small rules outside of fights, each with the shortest case that fails without it |
| tones |  | 10 s | window | a surface comes out in the colour it asks for |
| way_missing |  | 10 s |  | a scene lets Jack in by a way the room has not: he stands in its middle |
| (killed_saves) | `python tools/killed_saves.py GODOT godot FOLDER TIMES random` or `aimed` | 200 ends 10 min |  | `killed_saves.gd` saves without end, the tool ends it at any moment or just while files are moved: no game that was reported as saved is lost |
| wishes |  | 20 s |  | the pause while the player is away or the computer has slept, earlier autosaves, what the title tells of damaged files, the setting of the voices |

## Helpers without a verdict

* `shade_colour_check`: in ten streets the shaded ground colours Jack green by day (floor script 201), and he is white again off it, through a door, in the evening and after a night.
* Pictures, with a window; somebody has to look at them: `day_film` (a day in town or anywhere in the world on sheets, orders at the top of the file: ways, talks, kicks, lifts, fights with creatures, errands; pages of shops with `press`; its orders `lying` and `reach` need no window and write how people lie at night, and when and where one gets near enough to speak to everybody who can become a friend; `load` goes on from a saved game, `begin` from another point of the story; `chapter`, without a window and with `every=0`, writes what a night makes of the next day, and `tools/compare_chapters.py DISC-IMAGE FILE..` lays the original's own night scripts, plans, door conditions and shop goods beside it), `people_shots`, `scene_shots`, `page_shots`, `phys_shots`, `thing_shots`, `moving_shots`, `movie_shots`, `moment_shots` (a saved moment through the original's camera), `title_look`, `mark_look`, `hair_look`, `user_film` (plays by key strokes from the title).
* Sound: `sound_fight`, `sound_story`, `sound_states` list what is ordered, `sound_record` records it.
* `hunt.gd` presses buttons by chance from points of the story (`tools/hunt_starts.py`) and `hunt_watch.gd` looks for what goes wrong meanwhile; with `--fixed-fps 60`. `blows_long.gd` (`RECORDING ROUNDS FIRST-LAST FOE ..`) plays long fights with fixed dice and looks for bodies in walls and in each other.
* `links_rec.gd`, `links_deeds_rec.gd`: a link beside its recording. `find.gd`: which movement gives a recorded pose. `memory_look.gd`: what the memory of a room is made of.
* `lesson_robot`, `friend_robot`, `friend_ways`, `walker`, `result_trial`, `page_list` are parts of other checks.

What each file is: [files.md](files.md), "Tests".

## What no check sees

* whether something **looks** right: colours, holes, hair, black lines. Nearly every such fault was found by somebody looking
* how it **sounds**; the checks run without a sound device
* a **real** controller or mouse
* the way between two places of the story: `story` is put beside whoever it has to talk to, sets the clock, and has 9999 HP in fights unless `WEAK=1`; only `honest` walks
* anything that was built from the code alone and never recorded: miracles, big spells, most of the links, buying and selling
* smoothness: rules are checked round by round, not picture by picture (`even` and `smooth` come nearest)
