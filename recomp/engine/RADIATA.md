# Radiata Stories in this engine

`README.md` is the page of PS2Recomp, on which this is built. This page is about what was added for the game: where things are, where we reach
into it, and how to test. How the game works inside: `../../decomp/docs/porting-guide.md`. In fights: `docs/fighter.md` (the numbered methods of a
fighter, named in `player_guest.h`) and `docs/damage.md` there; `docs/effects.md` has the numbers of effects, abilities, commands to companions and links. `docs/battle-scripts.md`: how companions and enemies decide. `docs/fighter-parts.md`: the six parts of a fighter, movement and touch. `docs/windows.md`: shop, map, save, questions, battle display by number. `docs/menu.md`: pages and classes of the big menu. `statepic.py OUT.png RUN ...` shows the picture inside a saved state without starting the game. What was found when: `recomp-engine.md` beside it.

Story scripts (scenes, doors, people): `radiata-decomp/docs/story-scripts.md`; `python tools/py/storyscript.py FILE` there shows any of them as text, also those in a saved state. `docs/save-data.md` there: the saved game; `python tools/py/savefile.py FILE` reads a save in `run/play/mc0` or a saved state.

## From the disc to the window

1. The recompiler (`build_recomp.bat`) turns the machine code into C++, one function each: `ps2xRuntime/src/runner` (made, not in git). Five code
   images; title, field and fight take turns at 381180, the menus and the second part of the fight at 3f5800. `ps2xRuntime/src/runner/bank_switch.cpp` exchanges the functions when the game
   starts an image (0x1418E0). Afterwards `python widepatch.py` puts in the constants for 21:9 again.
2. `ps2_runtime.cpp` runs it: threads, interrupts and time are in `Kernel/EeScheduler.cpp`.
3. The vector units run programs translated ahead of time: `vunative/vutrans.py` -> `vunative/gen`. Unknown ones go to an interpreter and are written to the run's folder.
4. Sound: the game's own driver runs on an interpreted R3000 (`ps2xIOP/src/emu/iop_machine.cpp`), the sound chip is `spu2.cpp`.
5. Picture: packets -> `gssoft/gs_soft_async.h` (own thread) -> `gs_soft.cpp` (reads them, queues) -> processor (`gs_soft_span8.cpp`) or card
   (`gs_gpu.cpp`, `gs_kernels.hlsl`, `gs_vulkan.cpp`, `gs_d3d12.cpp`) -> `gs_window.cpp`.

## Files made for the game

| file (`ps2xRuntime/src/lib`) | what |
|---|---|
| `player_menu.cpp` | the pause menu: its entry 4 is People and leads to our list (411150, 40ffb0), 6 is Saves; both stay in a fight (4103d0). The settings file, F5 and F8, turbo, notes |
| `player_hooks.cpp` | the table of all hooks: which function of the game calls which of our files, in order. A new hook is one line there |
| `player_away.cpp` | the game pauses (its own pause, `Pause_Set` 2a8de0) when the window goes behind another or the controller in use is gone; setting `away`; hook on `Time_Step` 2c4fc0 |
| `player_fixes.cpp` | slips of the original put right: `DiscQueue_MusicFirst` 1383d0 (endless wait), `GotWindow_AddThing` 397f70 (second line); test `PS2X_TESTFIXES=1`. The voices are in `player_voice.cpp` |
| `include/runtime/safe_file.h` | files of the player are finished beside the old one and then take its name (quick saves, settings, saves of the game in `MemoryCard.cpp`) |
| `player_saves.cpp` | our saves in the game's own page for saves (window 19) and on the title screen: the first question Save or Load, the list, writing and reading a file. Addresses: table at the head of the hook, `playerSavesHook`. Cross on a finished game: the mark in the line steps aside for one picture and the game runs its own function (it plays a sound, which `Guest::call` would not survive) |
| `player_settings.cpp` | our settings as pages of the game's own Settings Menu: made of its classes 164bc0 (list) and 164ef0 (answers), in place of 417a00, 418c50, 418a30, 4197a0, 419730, 419760, 41a590, 419f20, before 418b70 and 419d80. The same lists show People and, in a fight, the saves |
| `player_texts.cpp` | other words for what people say and for the menus: `mods/<mod>/texts/*.txt` |
| `player_items.cpp` | prices and names of things, goods of shops: `mods/<mod>/items.txt`, `shops.txt`; nothing of it gets into saved games |
| `player_music.cpp` | own music: `mods/<mod>/music/<number>.ogg` instead of the game's piece |
| `player_voice.cpp` | a slip of the original put right: the voice of one opponent was read over that of another who still had his from an earlier fight |
| `player_view.cpp` | right-stick camera in fights, looking around while walking, 60 and 120 pictures a second |
| `player_turn.cpp` | who is led goes the new way at once and the figure follows in about four pictures; the moment the stick needs across the middle is bridged (`PS2X_TURN=0` leaves it out, `PS2X_TURNLOG=1` prints it) |
| `player_pace.cpp` | what counts pictures instead of time: trails, eyes, water, camera push, leaps, guard; corrected above the original's rate (`PS2X_PACE=0` leaves it out) |
| `player_battle.cpp` | playing companions, everybody by the computer, Jack's style, support by L3 |
| `player_worn.cpp` | accessories for companions in the game's page Status: fills the list (3fe850), hands things over before the game puts them on (3fea00), free line (3ffeb0), leader's check (400210, 401790) |
| `player_forge.cpp` | the smiths Warc and Vladimir strengthen the weapons of companions: answer "Forge" in their question (2ec180, 2eb180, 2c9ae0), own list in the shop window (2fa840, 2fa1f0, 2fa510, 2f8f00, 2f9180, 2f86a0, 2fb740), its texts (323c50, 324340), "+2" behind the weapon on the page Status (4006f0), value of the weapon (31a320, in a fight 3bb4c0). How many steps each: `forge.py` -> `player_forge.inc` |
| `player_attacks.cpp` | choosing the companions' attacks (CP limits: `cpOf`, `cpLimit`) and abilities (their own one goes into the saved game while another is lent, variables 96 to 197); "CP UP" on the level-up panel of the results (`playerLevelNotice`, in place of 3fb390) |
| `player_charge.cpp` | charging spells (hold Circle), the arrow over who is healed, a played cleric's prayer reaches whom the arrow shows, volty blows of companions |
| `player_spells.cpp` | spells the mages learn |
| `player_buttons.cpp`, `player_window.cpp` | keys and buttons; window, borderless, full screen |
| `player_symbols.cpp` | buttons as the player has them: the twelve signs of the game's letters (cells at [[37fe60]+a2c], from the hook at 2dd580) and the buttons in window pictures (changed on the way to the GS, `gs_frontend.cpp`); choice on the page Buttons. The names "People" and "Saves" in the pause menu are drawn there, too |
| `player_wording.inc` | lines that spoke of the console, by number, and what is shown instead (`player_texts.cpp`, always on) |
| `player_sound.cpp` | sounds of our own, mixed in where the sound goes out (`audioOut`): the smiths' hammer, worked out, not a sample |
| `player_buttons.cpp` | keys and buttons; the controllers are asked every millisecond while the window waits for a picture (`padSample`), so what the game reads is at most 2 ms old. `PS2X_LAGLOG=1` prints how old, `PS2X_OLDPAD=1` = once a picture as before, `PS2X_THUMBS=file` = small pictures to find when a press shows |
| `player_rumble.cpp`, `ps2xIOP/src/modules/dbcman.cpp` | vibration: the game's two motor values, through XInput or straight to a DualSense / DualShock 4 on the cable |
| `player_mods.cpp`, `player_bridge.cpp` | changed rooms; the bridge to Godot (`radiata-godot/docs`) |
| `player_light.cpp`, called every vertical blank from `EeScheduler.cpp` | soft shading, light from lamps, soft edges of shadows and short shadows from the sun (settings `shading`, `lamps`, `shadows`, `sun`): numbers of the camera, the room's light and its sun for the compute programs LAMPS, LIGHT and SOFTEN |
| `player_people.cpp`, called every vertical blank from `EeScheduler.cpp` | list People of the pause menu: where everybody is and the way there; names and doors from `player_places.inc` (made by `placenames.py`) |
| `player_people.cpp`, `readPlan` | list People, Cross: one person's day until midnight. Reads the plan of the day in memory (record +258, +25C, +33C; `radiata-decomp/docs/field.md`), changes nothing. Shows nothing beyond midnight, without a plan (scenes take it away) or behind a question to the story that leads to different rooms; a scene can still change a plan. `PS2X_DAYLOG=<file>` writes it down every ten minutes of the game, to compare with `dayplan.py` |
| `player_models.cpp`, called from the chain walk in `ps2_memory.cpp` | changed models of mods, moving faces included: other batches for the vector unit in place of the disc's (`mods/*/engine/*.rmp`, made by `radiata-godot/tools/engine_convert.py`) |
| `savestate.cpp`, `savepack.cpp` | saved states and their files. What our own variables remember of the running game is forgotten when another state is loaded, in one place for all: `playerStateLoaded` in `player_hooks.cpp` |
| `player_names.inc`, `player_abilities.inc`, `player_spells.inc`, `player_own.inc` | made by `movenames.py`, `spells.py` and `ownabilities.py`; don't edit |
| `hw_watch.cpp` | who writes to this address? |

`ps2xRuntime/include/runtime/player_guest.h` holds what is needed to read the game's memory and call its functions.

## Where we reach into the game

### In `dispatchGuestBranch` (`ps2_runtime.cpp`): seen on every call

"answers" = our code can do the work instead of the game's function.

| address | in the game | what for | |
|---|---|---|---|
| 12b780 | `Release_Drain`: gives memory back that the picture before might still have drawn from; the pads are read right behind it | puts the 30-pictures bit back; end of the stretched camera step | looks |
| 141720 | `Packet_Send`: the main loop calls it once a round, behind everything that is updated and just before it looks at that bit and waits for the second blank | hides that bit; whatever happens once a round on the game's thread | looks |
| 2aa320 | hands out a basic table, unpacks it when needed | prices and names of things | run by us, then changed in the table |
| 2fa840 | makes the list of a shop | goods of shops | run by us while the seller carries our goods |
| 2eb180 | address of a line of text | own texts | gives the address of the changed line instead |
| 2dd580, 13ad90 (from 13ac2c) | the sound manager's round; a block of music is finished | own music | looks, writes the block |
| 23a480 | builds a room | changes for rooms; tells the bridge | looks |
| 2a8e90 | asked right after the step is worked out | makes the step a fraction above 60 pictures | looks |
| 278e30, 27a3f0 | the camera's round: begins, both parts are placed | looking around while walking | looks |
| 2c0b20 | the battle camera moves on | its whole steps | looks |
| 388b10 | the battle camera's input | right stick | looks |
| 381680 (battle image) | counts a fight when it is over | gives abilities chosen by us back their place | looks |
| 3ac900 to 3b1500, title 387200 to 38c000 | the page for saves (window 19) and its parts | our list in it, when loading or saving from the menu, and behind "Continue" when something is saved (player_saves.cpp) | mostly instead; beds and flags stay the game's |
| 404db0, 4147f0 | page Status is made (404db0); 4147f0 is asked by every open menu (how long until the line of help comes) | which page is open, redraw after a change, Cross opens our page | looks |
| 40f7f0 to 411150 | pause menu | "People" and "Saves" lead to our lists, both stay in a fight, the picture for a save is taken (player_menu.cpp; only with `PS2X_OWNMENUS`, set by `play.py`) | changes the number of the entry for a moment |
| 417a00 | the game's settings | "Screen" opens our menu (the same) | answers |
| 3a3300, 3a15a0 | brain of the pad, of a script | who is played, orders, Jack's style | answers |
| 3a0cf0 | whom does this fighter remember? For the one the pad leads the game always says nobody | support by L3 | answers |
| 3d5a80, 3d5960 | a script asks for a move; may it go on? | Jack's style and lent attacks | answers |
| 383420 (battle image) | `Reward_CountPractice`: somebody was struck down; a point of practice when it was the leader's blow | while a companion is played only the first player's blows count, also when the computer leads him (wish of the user) | run by us with the first player as leader, else left alone. Not seen yet: a companion led by pressed buttons strikes somebody down (seen: Jack led by the computer counts, a companion who leads while the computer moves everybody does not) |
| 3d0340 | the fight is decided | the player leads the first one again | looks |
| 399d20, 39a620 | use attack n, the big spell | a companion's chosen attacks; spells | answers |
| 304dd0, 28c880, 385180 | entry of a pack, make a motion, the hit of an attack | lent attacks and spells; only while there are any | answers |

### Replaced or watched functions

`ps2xRuntime/src/overrides/radiata_overrides.cpp` comes from the older port. `python overrides.py` lists what it hooks and which of the hooks replace
a function or write its memory. The ones that matter: 12b480 (unpacker, must return 1), 1af330 and 1a8578 (film), 11d090, 11ded0, 113258 (library).

### Our places in the game's memory

Fixed addresses our code writes to. The game leaves all of them alone. Look here before you take a new one.

| from, to | whose |
|---|---|
| 14000 to 140ff | `player_spells.cpp`: which effects of spells we have loaded (`kSignAt`, `kMade`) |
| 14100 to 74000, 84000 to 9f000, a2000 to ff000 | the same, room for them (`kRooms`), filled from the first on. The last two also cover places the engine itself hands out: 90000 to 9ffff packets of remote calls (only another game's module asks for them), b0000 to bffff memory of threads, c0000 to c0fff start values. The most seen was 142 KB, and the first room has 383 |
| a0000 to a1fff | servers of remote calls, 80h each |
| fffe0, ffff0 | where a call of ours comes back to: `player_items.cpp`, `Guest::call` |
| below 1fc0000 | stacks for interrupts (`EeScheduler.cpp`) |
| 1fe0000 to 1fe7fff | stack of `Guest::call`, downwards from `kStack` = 1fe8000 |
| 1fe8100 to 1fe841f | list of the party (`player_battle.cpp`) |
| 1fe8500 to 1fe851f | key of a set of attacks (`player_spells.cpp`) |
| 1fe8700 to 1fe873f | the line "CP UP" (`player_attacks.cpp`) |
| 1fe8740 | the smith's question has our answer; it was chosen (`player_forge.cpp`) |
| 1fe87e0 to 1fe8bff | what moves need and cost (`player_moves.cpp`, from 1fe8800); a test of `player_fixes.cpp` borrows 1fe8800 to 1fe8bff and gives it back |
| 1fea000 to 1feafc3 | what a charged spell had before (`player_charge.cpp`, `kKept`) |
| 1feb000 to 1ff7fff | lines of text we have made (`player_texts.cpp`, `kPool`) |
| 1ff8000 to 1ffffff | the game's own stack, which uses 15 KB of it |

In the saved game, variables of the story (`saved() + 410 + 4 n`), where nothing on the disc uses 96 to 246: 96 to 197 `player_attacks.cpp` (own abilities), 200 to 238 `player_forge.cpp`.

### Constants

`widepatch.py` (21:9) changes numbers in the generated code.

## Building

`build.bat` (Ninja, MSVC 14.34, four at a time; the result is in `build.log`, and an exe of a few MB means it failed). `build_obj.bat` compiles while the game
runs. After a change to `gs_kernels.hlsl`: `gssoft/kernels.bat`. After a new vector program: `vunative/vutrans.py`, then `vunative/check.bat`.

## Testing

| | |
|---|---|
| `bash coldstart.sh` | from nothing to the title; after every change |
| `python drive.py SECONDS TAG [NAME=VALUE]` | a run without a window, its output in `run/TAG` |
| `python walk.py STATE TAG "steps"` | plays by Jack's position: walk, doors, fights, talk |
| `python wintest.py TAG STATE "steps" --aside` | the real window beside the screens, with keys sent only to it |
| `gssoft/gsreplay.exe` | draws a recording; same checksum = same picture memory |
| `bash vucheck.sh RUN` | translated vector programs against recorded runs |

The first line of every script says what it does; `python -c "print(open('NAME.py').read()[:600])"` is the quickest help.
Tests stay silent (`PS2X_MUTE=1`) and never use `run/play`, which belongs to the player.

## Switches (environment)

Only the ones worth knowing; the engine reads several hundred, most of them left from old searches.

| | |
|---|---|
| `PS2X_LOADSTATE`, `PS2X_SAVESTATE`, `PS2X_SAVEREQ` | saved states |
| `PS2X_SETTINGS`, `PS2X_SAVES`, `PS2X_TEXTURES`, `PS2X_MODS` | the player's file and folders |
| `PS2X_RENDERER`, `PS2X_SCALE`, `PS2X_GLWINDOW`, `PS2X_HDR`, `PS2X_WIDE` | picture |
| `PS2X_SPEED`, `PS2X_TURBO`, `PS2X_FASTLOAD`, `PS2X_QUICKSTART` | time |
| `PS2X_SOFTSHOT_EVERY`, `PS2X_GSDUMP`, `PS2X_AUDIODUMP`, `PS2X_POSFILE` | pictures, recordings, sound and position of a run |
| `PS2X_CALLS=LO,HI,WORD,COUNT` (`PS2X_CALLSFROM`) | logs calls into a range of addresses with their arguments: the best first look at an unknown function |
| `PS2X_HWWATCH=ADDRESS,PRESENT` | names whoever writes there (`hwwatch.py`) |
| `PS2X_VIFTRACE`, `PS2X_VU1LOG`, `PS2X_VU1TRACE`, `PS2X_IOPTRACE` | what goes to the vector unit and the sound processor |
| `PS2X_VUNATIVE=0`, `PS2X_VU0NATIVE`, `PS2X_SOFTSCALAR`, `PS2X_IOPEMU=0` | the slow or old way, to compare |
| `PS2X_TESTHP`, `PS2X_TESTHIT`, `PS2X_TESTPEACE`, `PS2X_TESTFRIENDS`, `PS2X_TESTLEVEL`, `PS2X_TESTSPELLS` | cheats for tests; say so in the result |
| `PS2X_TESTHURT` (1 = all, else a person in hex), `PS2X_TESTGAUGE`, `PS2X_BATTLELOG`, `PS2X_JACKWEAPON`, `PS2X_JACKCOMBO` | fights |

## Rules that cost something to learn

- Nothing of ours in the game's memory above 0x100000. Free places in the first megabyte are taken by the runtime and by `player_spells.cpp` (`kRooms`).
- Battle addresses mean something else in the field. Look at 0x381184 first: 2 title, 3 field, 4 fight.
- A changed layout of the engine's own data makes saved states and the player's saves unreadable. They are refused, not misread.
- Leaving out VU1 for pictures that aren't drawn loses textures and music. Only a loop known to be harmless may be skipped.
- The three pixel loops (`gs_soft.cpp`, `gs_soft_span8.cpp`, `gs_kernels.hlsl`) have to stay equal.
- After a change to the recompiler run `build_recomp.bat` first, or an old one brings old faults back.

**Turbo.** The sound processor keeps real time (`EeScheduler.cpp`, VBlankStart), so music and voices keep their speed. One of N pictures is drawn, N so that the chosen 60 or 120 a second come out; which one is decided once a round
(`GsSoftAsync::nextUnseen`, asked before Screen_Present 1271a0), and the others are not built: their list is emptied before Renderer_Frame 1f4dd0. Both must go by the same answer, else an empty picture is shown now and then. The pace falls
to what the computer can keep up. `PS2X_PICLOG=FILE` writes when each picture came, `PS2X_BUILDALL=1` builds all, `PS2X_OLDTURBO=1` the old way of counting, `PS2X_SOUNDLOG=1` how much sound waits. Setting `vsync` (1): mailbox, else immediate.
