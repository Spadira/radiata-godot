# Radiata Stories from the inside: a map for a port

For somebody who wants to run this game elsewhere: by recompilation, by building `src/`, or in another engine. It holds what we know
from the matched source *and* saw in the running game (`radiata-recomp\engine`). Dates, tests and single findings are in `recomp-engine.md`,
functions in `functions.txt`, file formats of rooms and figures in `radiata-godot/docs/formats.md`. Numbers are hexadecimal unless they are plainly counts.

## 1. Which kind of port

| | recompile the machine code | build `src/` | rewrite in an engine |
|---|---|---|---|
| state | **works: both sides of the story play to the credits** | not tried | **plays from New Game to both endings** in `radiata-godot` (played by a program so far, with known gaps) |
| pointers | memory stays as it is | every struct holds 4-byte pointers and fixed addresses: 32 bits, or new types | free |
| vector code | translated | about 460 files with EE assembly, about 650 with 128-bit integers | rewrite |
| overlays | table of functions per image | needs a loader of its own | none |

**Helpers.** `python tools/py/tidy.py` has taken out what the drafts left behind (`t1 = x; y = t1;`, `v4 = v3`, jumps to the end), one try at a time against the compiler. Where a `t1` or a detour is still there, the original bytes need it; a port may drop it.

**The source with names.** `python tools/py/named.py` writes the whole source once more into the folder `named/`, with names in place of addresses:
`f_0028e750(a0, a1)` becomes `Player_Join(player, leader)`. The files are sorted by program and class
(`named/game/Player/Player_Next.cpp`; small functions that share a source file, `Player_Join` among them, are in `named/game/shared/`). `--check` compiles the result and compares every function with the game.

For a port this is the better place to start from. In `src/` an address from 381180 on means one function in the town,
another in the fight and a third in the title; here every name means one function. Changes belong in `src/` and in the
lists in `docs/`; the folder is written anew each time. Arguments get their names from the brackets at the start of a
description in `docs/functions.txt`, in the order of the source; `-` there means that the function does not use it. Fields get
theirs from `docs/field-names.txt`: `mover->target_point_1e` is the field at +1e. A field that still reads `m74` belongs to
an object whose class the tool cannot tell from the arguments; `tools/py/read.py` and `docs/fields.md` help there.

Helper variables are called after what is put into them, when that is always the same: a field, a known object, or the result of a
function (`docs/result-names.txt`), so `r3 = Actor_Find(...)` reads `actor = Actor_Find(...)`. One that still reads `t1` or `r2` takes
several different things or a sum. A call through a class table carries the name of the method: `part->v15 /* File11 */(...)`. The class of the
object at run time may be a later one, so for numbers most classes fill anew the name is the word the family uses (`Write`, `Leave`), and
`tools/py/classtree.py` lists who really answers.

Bare numbers carry their meaning behind them where it is known (`docs/numbers.txt`, `docs/flags.csv`): `Window_Tell(windows, 9 /* question with
answers */, ...)`, `Widget_Part(list, 0x1f /* arrow up */)`, and at lines of text the English words.

A number beyond the end of a table goes on in the next table of the same class: `v41` of the first table of a widget with calls is number 30
of its second one, because the compiler puts the tables of one class behind each other. The port has to give each class its tables in one
piece, or translate these numbers.

The tool also follows pointers: when `x->m74` is handed to a function that wants a mover, `m74` of that class is a mover in every source
(`tools/py/fieldtypes.py`). A name in the copy therefore rests on a description, not on the compiler: the check proves that the code is the
same, not that a name is right. If one looks wrong, correct it in `docs/objects.txt` or `docs/field-names.txt` and run the tool again; variables have theirs in `docs/locals.txt`, small helper functions in `docs/helpers.txt`.

**The files.** `docs/formats/` describes every format so that a loader can be written from it, and `tools/formats/` holds a short reader for each.

**The objects in one place.** A source declares only the fields it needs. `include/objects.h` has every known object whole: name, type, offset
and meaning of each field, and what its pointers lead to. It is written by `python tools/py/objects_h.py` from the lists in `docs/` and compiled as a
check; `--doubts` lists the places where the sources use another width, `--todo` what is still open. The addresses in it are the 32-bit ones of the
game (`Ptr<T>`), so it can be laid over a memory image, but not over objects of a 64-bit program.

If you rewrite the game in an engine, read [surprises.md](surprises.md) first: the places where usual habits give something else than the original.

If you build `src/`, know what the exact bytes do not promise (where such places are: [port-traps.md](port-traps.md); `tools/py/callcheck.py short` and `kinds` see only calls whose declaration names its arguments, not methods):

- **Order of arguments.** The console counts whole numbers (a0-a3, t0-t3) and decimals (f12-f19) each on their own, so a file may declare them in another order than the function and still be exact. On 64-bit Windows every place counts: such a call passes rubbish. Nearly all of them agree since 12-28.
- **Arguments left out.** What already lay in its register was not always written down. Over 700 calls were completed on 12-28. The same goes for results: 57 functions were `void` although others wait for their answer. Most are the lists of fighters (203b6640 to 203b6f80, names with Keep or Sort): each narrows or sorts the list and also returns the first fighter left, or 0.
- **`f_003879e0` is not always 003879e0.** The title and the fight load their own image to the addresses from 381180 on. In files of `ovl_381180_a` such a name means 103879e0, in `ovl_381180_b` and `ovl_3f5800_b` 203879e0. Linked by name alone, a fight calls functions of the town. The same goes for `D_` names from 381180 on.
- **`D_` names that are functions.** Constructors and destructors handed to `Array_NewConstruct` 141e20 and `ConstructArray` 141c30 are written as `D_002b7320` and so on; they mean `f_002b7320`.
- **`long` is 64 bits**, and an `int` in 128-bit registers is sometimes a whole vector (`SLE_DescrambleBlock` 12b420: the key).
- **A `float` handed to a function declared `()` or `(...)`** travels as a double on a PC. Give the full declaration.

A mixture works well: run the recompiled game and replace one function after the other with a version of your own, written from `src/`. <br><br>**An order that works for a new program**, each step with its page: 1. files of the disc ([disc.md](disc.md), [formats/](formats/README.md)); 2. a room and a figure on the screen ([drawing.md](drawing.md), [light.md](light.md), [actors.md](actors.md), [motions.md](motions.md)); 3. walking, doors, camera ([walking.md](walking.md), [field.md](field.md), [camera.md](camera.md)); 4. story scripts ([story-scripts.md](story-scripts.md); [script-forms.csv](script-forms.csv) shows what is really used); 5. windows and saving ([widgets.md](widgets.md), [save-data.md](save-data.md)); 6. fights ([fight-course.md](fight-course.md), [damage.md](damage.md), [battle-scripts.md](battle-scripts.md)); 7. only then the exceptions ([special-rooms.md](special-rooms.md), [special-fights.md](special-fights.md)). Who builds `src/` begins with "Before the first picture" in [port-traps.md](port-traps.md).

## 2. Memory

| address | what |
|---|---|
| 00100000 | main program (`src/elf`), then the large image from 001a2380 on (`src/ovl_1a2380`), always there |
| 00381180 | swap area 1: title side (`_a`), field, or battle (`_b`). Word 381184 = image number: 2 title, 3 field, 4 battle |
| 003f5800 | swap area 2: menus of the field, or the second part of battle (`_b`) |
| up to 01f1.... | heap. The game uses it nearly to the end: a runtime must not keep anything of its own there |
| 70000000 | scratchpad, 16 KB. The stack goes there in every round while the world is updated (`World_Update` 2c4be0; `UpdateAll` 139f60 for objects that ask for it) |

An image is loaded, unpacked and then started by **1418e0(base, size)**, every one through the same function. That is the only place where a
recompiler has to exchange functions. The battle image also has a start routine *behind its data* (3f3e00, named by header words 6 and 7).

## 3. Global objects

Pointers at fixed addresses; the objects live on the heap.

| pointer | object |
|---|---|
| 37f850 (object itself) | the game: modules, +164 = what a save holds |
| 37f9b4 | the saved part: +8 calendar, +10 flags, +410 variables, +830 who leads, +834 party (five of 4 bytes) |
| 37fe30 | music and sound |
| 37fe40 | files: basic tables, packs of persons |
| 37fe48 / 37fe50 | flat drawing: layers, textures, sprites / player of the flat animations |
| 37fe58 / 37fe60 | fade of the whole screen / text that is drawn on it |
| 37fe68 | runner of the story scripts |
| 37fe78 | the room: +4 number (low 10 bits), +1514 camera |
| 37fe80 | messages |
| 37fe88 | actors: +54 table of persons, +60 effects |
| 37fe38 | films that run inside a scene |
| 37fe70 | vibration of the controller |
| 37fe98 | live portraits of those who speak: two places, each with its own camera |
| 37fea0 / 37fea8 | windows / memory card |

## 4. Time

- **37f330** is the step of this round as a float: 1 = 1/60 second. Nearly everything moves by it, so 120 pictures a second work with 0.5. Exceptions
  count pictures: some 55 places, single effects and waits, among them some in scenes; the turn of the camera in battle goes in whole steps of 1/60 s; waits of the story scripts go by the step: [picture-rate.md](picture-rate.md).
- **Bugs of the original**, among them more than 70 places that divide by 0, read memory never set or never end, harmless only on the console: [original-bugs.md](original-bugs.md).
- Battles ask for 30 pictures (bit 20 of 37f9c7). The scene script of the fight sets it (`game.mark177`), only for the fight itself: opening, results and menu run at 60. Hiding that bit from the main loop gives 60, at the right speed.
- **Calendar**: 60 ticks for a second of the calendar, 216000 an hour, 5184000 a day (all decimal). It runs 60 times as fast as real time: 60 ticks are added for each 1/60 second. There are two such clocks, +8 and +c of the saved part. One hour of the town takes a minute.
- 12c740 waits for the picture by spinning. Sleep there.
- It waits for the NEXT blank; one that passed during the round does not count. A round of 1.1 blanks therefore lasts 2, and the step after it is 2. Nothing is caught up by extra rounds.

## 5. People

One record of 370 bytes (hexadecimal) for each person, at `[[[37fe88] + 54] + 20]`, the number is the index. Jack is 1.

| offset | |
|---|---|
| +c, +10 | health now, most |
| +31 | level |
| +32 | number of the person, 16 bits |
| +38 | name, 16-bit letters (28 above ASCII, capitals 6 more, both decimal) |
| +67 | won fights in which this companion was in a link; at 15 the leader learns their ability (`Fight_CountUp`) |
| +64, +65 | ability and its level |

Files come in five ranges of numbers (decimal), each with an archive of its own (`PersonFile_Find`, 2a9b90): 1-304 people, 1001-1176, 2001-2250, 3001-3186 and 4001-4299. The battle code treats everything from 2000 up as not being a person (`Fighters_KeepNonPeople`).

Numbers from 26ac on are placeholders. `ResolvePerson` (2a88f0) turns 26ac to 26b7 into persons: 26ac who leads, 26ad to 26b1 the places of the party (0 = empty), 26b2 who speaks in the open message, 26b3 to 26b7 the party sorted upwards by level. From 26de on they mean actors that only a script knows (`Script_ResolveActor` 2c7840, table in [story-scripts.md](story-scripts.md)). None of them is a target.

**Effects.** What equipment, abilities and ailments *do* is not read from the record. It is a list of running effects at `[37fe88] + 60`, started once: for the party
when somebody joins, for enemies when the fight begins. To change something later: end the old one (2e4970), start the new one (2df980 for the ability in the record, `Effect_Start` 2e02f0 for any other). This one cost us a wrong
turn: the page Status showed the new ability at once, and nothing had changed.

## 6. Story

Everything is scripts: scenes, doors, people, chests, the calendar. A script begins with `EVD`. A command is one word: number, count of argument words, a byte of bits.
The table of handlers is at **34fe88**, 16 bytes each: 0, -1, the handler (so the first handler is at 34fe90), one word unused. At the start the first 12 bytes of each are copied to 37fef0, and that copy is what runs. There are 138 different handlers and an empty one for the 118 numbers left over, all
described in the source and in `functions.txt` (names beginning with `Cmd` and the number). Roughly:

| numbers | for |
|---|---|
| 00-0f | flow: jump, wait, start and end scripts, play a scene, change to a fight or back (0a) |
| 10-1f | flags, variables, calendar, party, who is in a fight, things, windows (1b), speed of the game |
| 20-3b | actors: make, move, motion, face, look, effects |
| 40-4f | the room: change it, parts, floor, light, shaking |
| 50-5a | camera ([camera.md](camera.md)) |
| 60-6a | flat pictures, fades |
| 70-7d | music and sound ([sound.md](sound.md)); 7c, 7d films inside a scene |
| 80-83 | vibration of the controller |
| 88-8f | messages, black bars, portraits of the speakers (8b), text straight on the screen (the developers' test menus) |
| a0, a1 | an order to an actor; a1 does nothing |
| c0-c7 | actors on the field, wake-up, daily routine |
| d0-e2 | in fights and others |
| f0, ff | f0 is a label inside a script (in a plan: the hour); ff does nothing |

- A port does not need all of them at once: 13 are never used (0e, 1f, 2c, 2e, 38, 49, 80, 81, 88, a1, c2, c6, ff), and 3a, 4a, 4e, 61, 64, 65, 7d, 82, e1 and e2 occur in four scripts or fewer, 37, 43, 46, 4b, 53, 58, 66, 7c and d6 in about a dozen or fewer. Every form with its count: [script-forms.csv](script-forms.csv).
- **The whole language, with a tool that shows any script as text: [story-scripts.md](story-scripts.md).**
- Bit 31 of a command means "go on at once". Without it the script stops there until its waits are over. The command 03 only notes a wait.
- **8192 flags**, neighbouring ones often read as one number (condition kind 1).
- Variables 0 to ff are saved; 3e8 to 3f1 belong to the script itself.
- **What is saved, the file on the card, known flags and variables: [save-data.md](save-data.md)**, with a tool that reads saves. Every flag and variable: [flags.md](flags.md).
- **The smaller classes, field by field: [class-fields.txt](class-fields.txt)**, shown by `read.py` below each function
- **The main objects, field by field: [fields.md](fields.md)**
- Conditions: `Script_Condition` (2ca180), bit 7 turns the answer round.
- A master script, always in memory, looks at the time and sets the flags that make scenes possible. <br>**Rooms with rules of their own** (lifts, sinking stones, guards, doors that lead back): [special-rooms.md](special-rooms.md); 184 of 885 rooms have something of the kind.

## 7. Fights

- A fighter is led by a **brain**: kind 101 the pad, 102 a script, 103 runs away, 104 member of a link. `Fighter_SetPart` (203a4650) changes it, camera and display follow. That is all it takes to play a companion.
- Attacks come in sets per person (`AttackSet_Load`), by number (decimal): 0 to 9 the plain ones (most people have only a few), 10 the volty blow, 12 the volty blast, 14 the big spell; and a combo of up to five of them. For Jack (and person 264, decimal) the combo comes from story flags instead.
- **The big menu** (status, items, links, maps, settings): `docs/menu.md`, how a page is made and which class is which.
- **Windows** (shop, map, save, questions, battle display): `docs/windows.md`, their numbers and the orders they take.
- **What a fighter is made of**, how it moves and whom a blow touches: `docs/fighter-parts.md`.
- **How enemies and companions decide**: `docs/battle-scripts.md`, the complete format of their scripts, with a reader (`tools/py/battlescript.py`).
- **What one gets for a fight, experience and levels**: `docs/rewards.md`.
- **Effects, abilities, commands and links** with their numbers, values and names: `docs/effects.md`.
- **The two objects of a fighter** and what their numbered methods do (`m70->v17(...)` is "loses HP"): `docs/fighter.md`.
- **The damage formula** with all chances: `docs/damage.md`. It is one function, `Fight_WorkOutHit` (20387fe0). <br>**Fights with rules of their own** (cannot be hurt, end without a winner, helpers that are called): [special-fights.md](special-fights.md).
- What a hit does is read by `AttackSet_GetHitOrDefault` (20385180), and only there.
- Scripts ask for moves by *sort* (blow, shot, help, miracles). A sort that is missing can end a script for good.
- 196 places for actors; `Fighters_OfSide` lists those of one side.

## 8. The machine: what has to be exact

Each of these was a visible fault, and most looked like something else.

| what | how it looked |
|---|---|
| **No NaN, no infinity.** Exponent 255 is an ordinary large number | Jack never walked in; different from run to run |
| Conversion to integer truncates, always; division and roots round toward zero | blue things by firelight, wrong disc key |
| `rsqrt.s` = fs / sqrt(ft); `sqrt.s` reads ft | camera garbage; nobody moved in fights |
| `vsqi`/`vlqi` go to VU0 data memory | faces, sword and hills vanish |
| `lwu` must not sign-extend | save flags never lit up |
| packed instructions (`pinteh`) | hard edges on flames |
| VU: ESIN, EATAN, EEXP, ERSQRT codes; sticky flags; branch in a delay slot | glow fills the screen; wrong light |
| store in the pair after XGKICK still belongs to the packet | broken polygons |
| VIF1 also runs backwards (picture memory to main memory) | memory filled with garbage |
| Interrupt handlers need stacks of their own | crash after minutes |
| Two functions return the address of a local variable: 22cd30 and 313380 (a bounding ball, radius 1e30). It works on the PS2 because nobody uses the stack before the ball is read | a modern compiler may return 0 or rubbish: the clip window or the screen cover vanishes. Give them a static ball |

**VU1 is not only graphics**: the music is decoded there. An engine that skips VU1 when it draws nothing goes silent, or loses pictures for good (some programs load
textures the game sends once). What every program calculates stands as formulas in [vu1-meshes.md](vu1-meshes.md), [vu1-particles.md](vu1-particles.md)
and [music-format.md](music-format.md): a port that draws with shaders of its own needs none of the programs. `tools/py/vu1.py` lists them.

**Music and sound files** are explained in [sound.md](sound.md): formats, sets, echo, script commands. `python tools/py/music.py ISO 9 piece.wav` unpacks a piece of music; [music-format.md](music-format.md) describes every step. `tools/py/sounds.py` reads both.

**Texts**: [texts.md](texts.md): where every line is, the letters, the commands inside a text. `tools/py/texts.py` shows, searches and changes them. Room names: [rooms.csv](rooms.csv).
**Files that are data or the middle of a function**: [not-functions.md](not-functions.md).
**How a person gets on the screen**, the actor and its parts: [actors.md](actors.md).
**Windows, pages, widgets and menus**: [widgets.md](widgets.md).
**The course of a fight**, from the order to the way back: [fight-course.md](fight-course.md).
**Everything the game asks of the console, and the smallest set to replace**: [platform.md](platform.md).
**All commands of the story scripts**: [story-commands.md](story-commands.md).
**Which system lies where**, with the main fields of its objects: [systems.md](systems.md).
**Shops**: [shops.md](shops.md): goods are what the shopkeeper carries, prices, the scripts that hand everything out at New Game. `tools/py/shops.py` lists them.
**The disc** is explained in [disc.md](disc.md): the directory, what every number is, rooms = 206 + number, and the bundles, because of which a changed figure may not show up. `tools/py/disc.py` reads the ISO itself and needs no other unpacker.

**Sound** needs the other processor. The game's own sound driver is on the disc and runs in a small R3000 interpreter; answering for it by hand failed at voices and at
lost blocks. Its answers must not come *too early*.

**Drawing.** The game draws 576 x 416 and copies that to a field of 224 lines, moved by a fraction of a line each time. Show the picture *before* the copy and it stands still.
It reads its own picture back as a texture with a palette: shadows counted in the alpha bits (some 300 times a picture), soft focus. How a picture is drawn from beginning to end: [drawing.md](drawing.md). Those need the console's order of drawing.
Drawing bigger than 576 x 416 is not only a matter of the buffer: some sizes are given in its dots and go to the chip as they are. Scale the two rings of the soft focus (`Screen_SetSoftFocus` 1267b0, +3e80 and +3e84 of the screen) and the window round a shadow (`MeshShadow_SetClip` 30f9c0). The copy for cross-overs refuses more than 960 dots (`FadeCopy_Allocate` 303c50).
The opacity of an object (+200) is no fade but a switch: from 0.5 on it is drawn whole, below that not at all. What really fades goes through the alpha of the colour (`Mesh_SetOpacity`).

Real textures have palettes of 4 or 8 bits and are loaded in one piece; everything else is something drawn.

**Loading.** The disc can answer at once. What remains at a door is one piece per round behind a black picture: let the clock run free there.

**What was on the screen.** Before a fight, a menu or some scenes the game notes camera, light, fog, hidden actors and open windows in one object and puts them back afterwards
(`ScreenState_...`, 2c1930 to 2c2d70). Whatever a port adds to the screen has to go through the same door, or it is lost or stays behind.

**Particles** (fire, dust, sparks, spells): how they are born, move and end is in [particles.md](particles.md), with a tool that puts every particle file of the disc into words.

**Light**: the room's colour, lamps, cones, which lamp counts for which object, and who throws shadows is in [light.md](light.md), with a tool that puts every light of the disc into words. Read it before writing a lit shader: most lamps are only there for the shadows.

**Motions**: the file that moves bones, cameras, lamps, faces and colours, with the formulas between its keys, is in [motions.md](motions.md). `tools/py/motions.py` reads every one of them and works out the pose at any time.

**When a blow hits** is not in the code: each motion has a script with the moments at which blows begin and end, sounds play and the next attack may follow. [motion-scripts.md](motion-scripts.md) explains it, [attack-times.csv](attack-times.csv) lists the times of 944 attacks: 632 of people, 312 of creatures and figures.

**The camera**: every room has a finished flight, and Jack's place chooses the moment in it. That, the camera of fights, the lens, 16:9 and the walls that fade are in [camera.md](camera.md). `tools/py/cameras.py` works out the camera for any place.

**Walking**: floors, walls, bumping into each other, falling and routes are in [walking.md](walking.md). One unit is a centimetre. `tools/py/doors.py` prints all 2,293 doors with their conditions and the room behind them; `tools/py/floor.py` reads the floor of any room and turns it into a model.

**The town**: how the field runs, talking, kicking, and how 275 people live by the clock, is in [field.md](field.md). `tools/py/dayplan.py` says who is where at which hour; [people.csv](people.csv) has the names.

## 9. How to find faults

1. Compare with the console's behaviour (PCSX2), not with an idea of it.
2. Wrong picture: record the stream to the graphics chip and play it in PCSX2. Right there means the renderer is at fault, wrong there means the program.
3. Two versions of the same thing (translated and interpreted) prove nothing when both came from the same table.
4. "Different every time" is leftover memory: look for NaN first.
5. A function replaced by hand must return what the original returned. Two of the worst faults were a helpful replacement that answered 0.
6. Save states, a memory watch that names the writer, and a program that plays by position (`walk.py`) found nearly everything else.

**Compare function by function, not topic by topic.** A port that had been compared by subject many times (damage, rewards, links ...) still differed in 44 places when each original function was laid beside it and every branch was looked for. What gets lost is nearly always one of these:

- an early return: the same ailment again does nothing (`Effect_Start`), who joined in the middle pays only money (`Reward_FighterDefeated`)
- where a test stands: behind a switch it is asked in every step, inside a case only there (`LinkWide_Update`)
- whose turn it is: the player's own fighter and all others have different rules (`Fighter_MotionChanged`)
- when something is counted: at the last HP or when the figure is taken away (`Fighters_Remove`)
- what the new one ends: a command, a plan of the day, an ornament (`Orders_Add`, `Person_SetPlan`, `Items_EndEffect`)
- which byte of a table a mark is in: +15 and +16 of a thing both have a bit 1 (`Thief_PickItem`)
- what is set back to 0 afterwards

A check written from the port's own idea of the rule passes with the same mistake in it. Take the expected values from the original.

## 10. Good places for changes

| wish | place |
|---|---|
| something once a round, on the game's thread | before 141720 |
| 16:9 | 276f30, the game's own setting; wider needs other constants (`widepatch.py`) |
| free camera in fights | before 20388b10 |
| changed rooms | before 23a480 |
| own menu | 40ffb0 (pause), 417a00 (settings), 404db0 (Status is built), 4030e0 (Status, each picture) |
| who is played, combos, spells | 203a3300, 203a15a0, 20399d20, 2039a620, 304dd0, 28c880, 20385180 |

The full list of what our engine hooks is in `radiata-recomp\engine\RADIATA.md`.

## 11. Not known yet

**How far to trust `functions.txt`**: every line was read against the code a second time by somebody who had not written it; about one in ten to fifteen was wrong or misleading and was put right.
A few mistakes will be left: that second reading was not repeated for most lines. `globals.txt` (variables and tables) was read a second time as well: about one line in thirty was wrong. `classes.txt` is made by a program from the machine code: which class is built on which agrees with all the cases that had been found by hand.
Typical ones: a test of a bit told the wrong way round, an output pointer or a decimal argument missing from the list, a function that does something else during a fight. "sure" means read from the code, not seen at work. Before building on a line, read its function.

Marked "probably" in the comments: read from the code, not seen at work. Bit 9 of the actor (+c) is of no use: nothing sets or asks it. Still open: in a person's record what +6c, +8b and +8c were meant for (scripts could ask them, none does). All else of both is in [actors.md](actors.md) and [fields.md](fields.md).

**What nothing reaches:** a search of all seven program images for calls and addresses leaves 264 functions that the game cannot get to (without the pieces from 145000 on, which are copied into the kernel and run there). Nearly all are Sony library code (memory card, film decoder, system calls, exceptions); many of their lines say that nobody calls them. Of the code written for the game almost everything is reachable. That a method stands in a class table does not mean that somebody calls it; where that is known, [methods.txt](methods.txt) says so.

**How many functions have a line:** all of them, Sony's library code too. About 2,300 of the lines are for functions of one to a few instructions ("returns 0", "empty", adapters, plain constructors): a program wrote them from the machine code, and a second program compared constants, offsets, tables and jump targets. They say what the function does, not what the answer means to the caller; the number of the method and the class are there to look that up.
