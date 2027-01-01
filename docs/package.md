# The port as a program of its own

Today `PLAY.cmd` starts the project folder with the editor's program. Here stands how it becomes a folder that anybody can start by a double click:

    RadiataStories-Godot.exe    Godot's own player for finished games (a template), under our name
    RadiataStories-Godot.pck    the port: scripts, shaders, our signs of the buttons; about 2 MB
    README.txt, LICENSES.txt, version.txt
    data\                       what SETUP.cmd has made from the player's disc, about 4 GB; or data.txt, which names another place
    mods\                       what the player changes; may be missing

Settings and saved games lie in `%APPDATA%\Radiata Stories Port` (1386).

**To make or renew it:** `python tools/make_program.py FOLDER --data FOLDER_OF_DATA` (1385).

Nothing of the original game lies in the program or its pack. `data\` is made from the player's own disc and must not be passed on.

## 1384 What hung on the project folder

| Place | What it asked for | Now |
|---|---|---|
| `main.gd` | `data/` and `mods/` beside `godot/` | `port/home.gd`: in the project as before, in the finished program beside the program, whatever folder it is started from. `data=` and `mods=` still go before |
| `main.gd` | `title=1`, which `PLAY.cmd` passes; without it Jack walks in room a3 | the finished program begins with the title by itself; `-- walk=ROOM` still works |
| `port/button_signs.gd` | the picture of our signs, by its path on the disc | by its path in the project, which is also found in a pack |
| `port/pictures/.gdignore` | kept the folder out of the project, so also out of the pack | gone; `button_signs.png.import` says "keep as it is". `tools/make_button_signs.py` writes it |
| `port/known.gd` | "Run SETUP.cmd first" when there is no data | the finished program says that the folder `data` is missing beside it |
| `port/title.gd` | "New game" could be chosen without any data, and the program ended with an access violation | without data only "Settings" and "Quit" can be chosen, in the project too |
| `mods.gd` | two lines of errors in the log when `mods/` is not there | asks first |

- How it knows: the project file `project.godot` lies on the disc as a plain file only in the project.
- Needs nothing: everything of `data/` was always read by its path on the disc, never as part of the project. The parts of shaders (`.gdshaderinc`) are packed by themselves, also those that are only named in texts put together while playing.
- Only for tests, left alone: `RADIATA_FOG` (`fog.gd`), `PORT_NAME` (`known.gd`), and the paths in checks and makers of pictures.
- State: done.

## 1385 The preset

`godot/export_presets.cfg`, name "Windows".

- Into the pack: all scripts, shaders, scenes, and `port/pictures/*.png`. Not the checks (`*_check.gd`); no class of theirs is used by the game.
- Beside it: `data/`, `mods/`.
- No console window. The pack stays a file of its own beside the program, so a new version of the port replaces 2 MB.
- Icon `port/pictures/program.ico`, drawn by `tools/make_icon.py`. Name and version are in the properties of the file.
- `boot_splash` without Godot's picture: the first thing seen is black.
- The templates are looked for in `build/templates/` (not in the repository): `windows_release_x86_64.exe` and `windows_debug_x86_64.exe` out of `Godot_v4.8-dev7_export_templates.tpz` (1,437 MB, from Godot's releases). The version must be that of the editor. That is a path in the preset ("custom template"), so nothing goes into Godot's own folder.
- **The name.** The program must not be called `Radiata.exe` or `RadiataGame.exe`, nor end so: those are the programs of the translated original, and on this computer they are the sign that somebody plays it, upon which no test is started.

`tools/make_program.py FOLDER [--data FOLDER]` does all of it, with Godot's folders of its own in `build/godot`:

1. compares the version in `port/program.gd` with the preset (raise both together);
2. writes `port/needed.json`: the tables of `data/` that the scripts name and that are there today (134), also those named without their folder `battle/` or `sound/`. Those the game runs without stand in `SPARED` of `make_program.py`, each with its reason; put a new one there only if its absence is asked for in the scripts and changes nothing but the look;
3. imports, exports, writes the licences of Godot, `version.txt` with the commit, and the README from `program/README.txt`;
4. puts the five files into FOLDER. The program and pack of before go to `before/`. `data`, `data.txt`, `mods` and saved games are never touched. While the game runs it stops and changes nothing.

- State: done; exported and played (1389).

## 1386 Settings and saved games

The finished program: `%APPDATA%\Radiata Stories Port\` with `settings.json`, `saves\`, `card\` (memory cards of the original), `logs\` (the last five runs) and Godot's shader cache.
The project (`PLAY.cmd`): `%APPDATA%\Godot\app_userdata\Radiata room test\`, after `config/name`, as before; all tests rely on it.
The first start of the finished program copies `card`, `saves` and `settings.json` from there, once, if it has none itself (`PortProgram._take_over`, mark `taken_over`). From then on both keep their own.
Set by `config/use_custom_user_dir.template` in `project.godot`: only a program made from a template follows it.

- State: done.

## 1387 What of data/ and tools/ a player needs

- `tools/`: nothing. They make `data/` (Python, numpy, Pillow, ffmpeg). Without them somebody else cannot make his own `data/`: a setup for others is a task of its own.
- `data/`: not needed are `catalog` (20 MB), `hunt` (10), `jack-test` (5), `texts.txt` (2), `items.txt`, `shops.txt`, `music.txt`. Found by looking for their names in the code, not tried without them.
- `data/moves` (1,045 MB) looks like a double of `data/moves_packed`, but it is not free to go: `missiles.gd`, `missile_shapes.gd` and `played.gd` read it themselves.
- State: open whether to leave anything out; everything together works.

## 1388 The first start

`warm.gd` draws every kind of shader once while the title stands (77 pictures). Godot keeps the result in `user://shader_cache`, the graphics driver in a cache of its own.

| | Title after | Longest single picture while the shaders are made |
|---|---|---|
| Finished program, known shaders, three times | 2.6 / 3.9 / 21 s | 0.4 / 0.3 / 3.7 s |
| As `PLAY.cmd` starts it, in turn with those | 9.7 / 15 / 32 s | 0.4 / 0.4 / 0.5 s |
| Finished program, empty folder of the user | 3.0 s | 9 s, all of them 30 s |

- The computer was full of other tests: 23 Godots, 159,000 pages of memory moved a second, 19 requests waiting for the disc. So the numbers scatter widely. The fastest of each kind says most: about 3 s against 10 s.
- Bad on a first start: the title and its opening stutter until the shaders are done. The same happens with `PLAY.cmd` after each new version of Godot or of the driver.
- State: not measured on a quiet computer, nor on one that has never seen the shaders in its driver.

Size: program 112 MB, pack 2 MB. With `PLAY.cmd`: the editor 182 MB, `godot/` 7 MB with its import. `data/` is the same for both.

## 1389 What was tried with the finished program

In a folder of its own, window outside of the screen, without sound, settings and saved games in folders of its own, started from `C:\Windows` on purpose. `data` there was a junction to the real data: whoever tries it like that must take the junction away before he deletes the folder, or the data go with it.
Everything by presses of buttons, by a script beside the program (`override.cfg`, only for the trial; it does not belong into a package).

| | |
|---|---|
| Title | there, with its opening; "Continue" and "Load" only with a saved game |
| Settings | music from 10 to 8, written to `settings.json` at once, back to the title |
| New game | from the first scene through twelve changes of room to the trainee's room, where Jack is free to walk; he walks out of the door (33,500 rounds, texts and films shortened by presses) |
| Saving and loading | the game from there copied into another folder of the user, "Load", Jack walks through the door; "Continue" too, with the editor's program and the pack |
| Fight | against one Carnivorat in room 142, won by blows, its result, back in the room |
| Mod | `off-example-big-duck` renamed without "off-": the duck is large and the bag is gone |
| Quit | ends by itself 1.4 s after the press (1 s with `PLAY.cmd`). Pressed 2 s after the title came it took 10 s, once: probably the tables that other threads were still reading; not looked into |
| Without `data/` | the title is a plain page with the word that `data` is missing; only settings and the way out |

- Not tried: with sound, full screen, with a real controller, on another computer, with Windows' warning for programs from the net (the program is not signed).
- State: done; nothing is published.

## What the program tells the player itself

`port/program.gd`, only in the finished program; the title shows each as a note once its menu is there.

| What happened | How it is known | What is said |
|---|---|---|
| `data` is not there | Jack's figure is missing | where it belongs; only Settings and Quit can be chosen |
| `data` older than the program, or incomplete | a table of `port/needed.json` is missing, or `data/form.json` has a lower number than `DATA_FORM` | which one, how many more, make it again |
| a table of `SPARED` is missing | the second list in `port/needed.json` | nothing; one line in the log |
| `data` newer | `form.json` has a higher number | get the newer program |
| the run before broke off | `user://running.json` is still there and its process is gone | Continue goes on from the newest save; where the report lies |
| shaders are being made | `user://graphics_ready` names another version, card or driver, and it takes over 1.5 s | "Preparing the graphics: 40 %" at the lower edge |
| no OpenGL 3.3 | Godot | goes on with DirectX 11 (ANGLE) by itself; without that Godot's own message box about the driver |
| the pack is missing | Godot | "Couldn't load project data at path" |

- **When the form of `data/` changes** so that old data no longer serves though every file is there: raise `DATA_FORM`, make the data, `python tools/stamp_data.py --out data`. `SETUP.cmd` stamps at its end. Data without `form.json` counts as form 1.
- Notes longer than 46 letters in a line ran out of the paper on both sides; `PortQuestion.folded()` breaks them, also those of `PLAY.cmd`.
- The first line of each log names version, Windows, graphics card, driver, data and folder of the saved games.
- Not tried: a computer without OpenGL 3.3 (only `--rendering-driver opengl3_angle`), a real crash inside the driver, another computer.
