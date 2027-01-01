# Radiata Stories in Godot

**Play *Radiata Stories* on your PC, made from your own disc.** This is the role-playing game for the PlayStation 2 (tri-Ace, 2005), rebuilt so that it runs in the free [Godot](https://godotengine.org) engine, without an emulator.

1. **You bring the disc:** an image (`.iso`) of your own copy, American edition.
2. **Run `SETUP.cmd` once.** It takes rooms, figures, texts, music and films from your disc and converts them. Let it work; it needs nobody.
3. **Run `PLAY.cmd`** and play the whole game, from "New Game" to the end.

What to install first, and the three lines to fill in: [Setting up](#setting-up).

> **WORK IN PROGRESS.** The game can be played with your own disc, but not all of it is proven:
> * Test robots have played the story to both endings. **No person has yet**, so expect scenes that look or sound wrong.
> * All that has been done on one PC. **The setup of the whole game from a fresh download has not been tried yet**, only [a small part of it](#a-quick-test-first-if-you-like), which worked, fights and menus included.

**No part of the game is in here, and there is no download of it.** No pictures, models, music, texts or program code, and no key: some files of the disc are scrambled, and the setup reads what opens them from your own disc. What the tools make from your disc stays on your computer in `data/`. Do not pass that folder on, and do not add anything of it to the repository.

The rules of the game were read in the original program and written anew; the original program itself does not run here. Beside the game stand tools for changing its rooms and figures, which become ordinary files (glTF, PNG, JSON).

This is a fan project, not connected with or approved by tri-Ace or Square Enix. *Radiata Stories* belongs to its owners.

## How far it is

From "New Game" to both endings there are: walking, doors, people with their day, story scenes, fights with links and volty attacks, shops, jobs, friends, menus, saving, music, voices, films.

* **That was played through by test robots, not yet by a person.** They see whether the story goes on, not whether a scene looks or sounds right.
* **One crash is not explained.** On 30 December 2026 the program ended without a word at the beginning of a fight, in a test. It has not come again.
* Nobody has tested a real controller thoroughly, or a second computer.
* All known faults and gaps: [docs/known-faults.md](docs/known-faults.md).

## What you need

* Windows 10 or 11, 64 bit
* **An image (`.iso`) of your own disc, American edition, SLUS-21262.** No other edition works
* [Python](https://www.python.org/downloads/) 3.10 or newer; tick "Add python.exe to PATH" in its installer. Then, in a command window: `python -m pip install numpy pillow`
* [Godot](https://godotengine.org/download/archive/), the standard version, not .NET. **Only 4.8 dev 7 is tested**; 4.5 is the oldest the project allows
* About 12 GB of free space
* [ffmpeg](https://ffmpeg.org/download.html) with `ffmpeg` and `ffprobe` in the PATH, for music, voices, noises and films. Without it the game is silent and the films are left out; everything else works
* For changing models: [Blender](https://www.blender.org/download/) 5.2 or newer

## Setting up

1. **Get this repository**: green button *Code*, *Download ZIP*, and unpack it. Spaces in the path do no harm.
2. **Say where things are.** Copy `local.cmd.example` to `local.cmd` and open the copy in Notepad (right click, *Edit*). Set three paths, without quotation marks:
   * `RADIATA_ISO`: the image of your disc
   * `RADIATA_DISC`: a folder that does not exist yet; the disc is unpacked into it
   * `GODOT`: the Godot program (`Godot_v4.8-dev7_win64.exe`)
3. **Double click `SETUP.cmd` and let it work.** It begins with what is missing, if anything is. Then each step writes a line with the time and its name. At the end stands `Done. Start the game with PLAY.cmd.`

**How long?** Not known: the whole run from a fresh download has not been timed. Let it run while you do something else, and tell us how long it took. Unpacking the disc took one minute on a fast PC, the films three and the sound nine; the rooms and figures are the larger part. It can be stopped with Ctrl+C and started again; films and sound that are finished are not made twice.

This is done once. After it you only need `PLAY.cmd`.

### A quick test first, if you like

You do not need this. It shows in about half an hour (measured on a fast PC) whether everything works on yours, before the long run. Open a command window in the folder (type `cmd` into the address line of the Explorer) and run

    SETUP.cmd a3 b4 142 1f5

The four words are the numbers of rooms: only these are converted, with all figures, sound and films. `a3` is Jack's room, `142` the ground of a fight. Then `PLAY.cmd a3` puts Jack into his room; doors to other rooms lead nowhere yet, and the story cannot be played. For the whole game run `SETUP.cmd` alone afterwards.

This part was tried in a fresh copy of this repository, by test programs without a picture: Jack walks, a fight begins and its menu works, the title starts. The sound files and lists are the same as where the port was made; nobody listened to them there.

## Playing

`PLAY.cmd` starts the game at its title. For trying things out, `PLAY.cmd a3` puts Jack straight into a room; rooms have hexadecimal numbers. `CATALOG.cmd` makes a page with a picture and the number of every figure and room you have.

| | Controller (Xbox) | Keyboard |
|---|---|---|
| walk | left stick | W A S D or arrows |
| talk, look, open; strike in a fight | B | E or Enter |
| kick, go on in a talk; guard, twice: dodge | A | Space |
| menu | Y | T or Escape |
| volty blow in a combo; with guard and a full gauge: volty attack | X | V |
| map; in a fight hold the target | RB | Tab |
| hour of the day (hold); in a fight commands and things | LB | C |
| in a fight: lead another of the party | LT, RT | Q, G |
| in a fight: healing and support of a companion | left stick pressed | R |
| in a fight: links | direction buttons | X, then a direction |
| in a fight: auto battle (hold) | View | B |
| turn the camera in a fight | right stick | I J K L |
| camera behind you | - | F |
| turbo | right stick pressed | F6 |
| pause | Menu | P |
| in a pause during a story scene or a film: skip it | Y | T |
| full screen | | F11 |

In the game they stand under Settings, "Controls".

**Saved games.** One can save anywhere from the menu, into 36 places. The port also saves by itself after every room, night, fight and scene; "Continue" takes the newest. The files lie in

    %APPDATA%\Godot\app_userdata\Radiata room test\saves

(paste that into the address line of the Explorer). `SETUP.cmd` never touches them. Saved games of the original are listed under Load when they lie in a folder `card` beside `saves`.

**Not the original's:** leading companions, their combos and healing, spells learned by mages, growing spells, smiths, auto battle, turbo, saving anywhere. Most have a switch in `godot/port/extras.gd`.

## If something fails

| What you see | What to do |
|---|---|
| `Copy local.cmd.example to local.cmd ...` | step 2 above |
| `Python is missing` | install it with "Add to PATH", then open a new command window |
| `MISSING   ...` | the line says what and how to mend it; nothing was converted yet |
| `RADIATA_ISO is not an image of ... SLUS-21262` | another edition, or the image is packed (`.7z`, `.chd`): unpack it to `.iso` |
| `export_....py did not finish` | the lines above say why. Mend that and run `SETUP.cmd` again |
| `The game's data is missing` over the title | `SETUP.cmd` has not run to its end |
| `The key of the scrambled files does not come out ...` | the image is not whole or was changed: make it anew from your disc |
| `The data of fights and menus is missing, so every fight counts as won` | `SETUP.cmd` has not run to its end; start it again |
| no sound, no films | ffmpeg was not found: install it, open a new command window, run `SETUP.cmd` again |
| slow | Settings, "Render scale": 75 or 50 |

To begin anew, delete the folder `data`, or for one room `data\rooms\NUMBER`, and run `SETUP.cmd` again.

## Reporting a fault

Look into [docs/known-faults.md](docs/known-faults.md) first. Then open an *Issue* on the page of this repository, with

* what you did, what you saw and what you expected
* the number of the room, or the line somebody was saying
* for a fault of the setup: the last twenty lines in the window, as text
* for a crash: the newest file in `%APPDATA%\Godot\app_userdata\Radiata room test\logs`. **Look through it first: it may contain paths with your name**
* your graphics card, and the version of Godot

**Never attach files of the game:** no disc image, nothing out of `data/`.

## Making a mod

A mod is a folder in `mods/`. Nothing is overwritten, and `off-` before its name switches it off. To see one, rename `mods/off-example-big-duck` to `mods/example-big-duck` and run `PLAY.cmd a3`: the duck in Jack's room is large, the bag is gone, and the bed linen is red. The duck and the bag take one small text file, `rooms/a3.json`; the picture of the linen was made from your disc by `SETUP.cmd`:

    {
        "move": {"EVA_ahiru-chan": {"size": 4.0}},
        "hide": ["EVA_bag_c01"]
    }

* **Pictures:** `mods/NAME/textures/KEY.png` replaces `data/textures/KEY.png` everywhere.
* **Objects:** `mods/NAME/rooms/ROOM.json`, as above.
* **Models:** `MODEL.cmd rooms/a3 my-mod` opens a room in Blender and saves what you change.

All of it, step by step: [docs/modding.md](docs/modding.md). Do not share mods that contain models, pictures or music of the game.

## Where to go on

* One page for the first look into the code: [docs/START-HERE.md](docs/START-HERE.md)
* Changing something in the port: [docs/files.md](docs/files.md), then [docs/checks.md](docs/checks.md)
* All documents in order: [docs/README.md](docs/README.md)

`TEXTS.cmd`, `MUSIC.cmd` and `ITEMS.cmd` write lists of all texts, pieces of music, things and shops, for mods. `BRIDGE.cmd` and `tests/check_engine*` belong to a PC version of the original, `radiata-recomp`, made with [PS2Recomp](https://github.com/ran-j/PS2Recomp), which is not published. Where a comment names a page of `radiata-decomp`, that is our work on the original program, which is not published either; nothing here needs it, except some of the checks.

## Licence

**MIT License with Non-Commercial condition**, see [LICENSE](LICENSE): you may use, change and pass on what is in this repository, also changed, as long as the licence stays with it and nobody makes a business of it. Not allowed is to sell it, to use it in a paid product or service, or to use it mainly to earn money. Because of that condition it is **not an open source licence in the strict sense**, and not the plain MIT licence.

It covers our code, tools, notes and pictures only. **It does not cover the game**, nor anything the tools make from your disc.

Of others there is nothing in this repository, but you need or meet

* [Godot](https://godotengine.org/license), under the MIT licence, with parts of others that have their own. It is not in here; `tools/make_program.py` writes all their licences beside a finished program, where they must stay
* Python, NumPy, Pillow, FFmpeg and Blender: programs you install yourself, each under its own licence
* PS2Recomp: only named in the notes; none of its code is in here

There are no fonts in here. The three files that are not text (the signs of the buttons, the icon and a hat for an example mod) were drawn by our own tools.
