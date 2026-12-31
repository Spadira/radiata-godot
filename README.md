# Radiata Stories in Godot

> **WORK IN PROGRESS, and not yet playable by you.** A part it needs for fights, menus, texts and sound is not published ([what works today](#what-you-can-do-with-it-today)). Without it you can set up rooms and people, walk about, and make mods for them.

*Radiata Stories* is a role-playing game for the PlayStation 2 (tri-Ace, 2005). This is an attempt to play it with the [Godot](https://godotengine.org) engine, without the original program: its rules were read and written anew, function by function, and its rooms, figures, texts and sounds are converted from **your own disc**. Beside it stand tools that turn rooms and figures into ordinary files (glTF, PNG, JSON), so that they can be changed.

**No part of the game is in here, and there is no download of it.** No pictures, models, music, texts or program code. What the tools make from your disc stays on your computer in `data/`. Do not pass that folder on, and do not add anything of it to the repository.

This is a fan project, not connected with or approved by tri-Ace or Square Enix. *Radiata Stories* belongs to its owners. No licence has been chosen for this repository yet.

## How far it is

**With everything that is needed** the game runs from "New Game" to both endings: walking, doors, people with their day, story scenes, fights with links and volty attacks, shops, jobs, friends, menus, saving, music, voices, films.

* **That was played through by test robots, not yet by a person.** They see whether the story goes on, not whether a scene looks or sounds right.
* **One crash is not explained.** On 30 December 2026 the program ended without a word at the beginning of a fight, in a test. It has not come again.
* Nobody has tested a real controller thoroughly, or a second computer.
* All known faults and gaps: [docs/known-faults.md](docs/known-faults.md).

### What you can do with it today

Many steps of the setup use a few helper programs of another project, `radiata-decomp`, that is **not published**. Without it the setup leaves those steps out and says so.

| | With this repository and your disc alone |
|---|---|
| Rooms and figures as glTF, their pictures as PNG | yes |
| Walk through the rooms you have converted; people are there and follow their day | yes |
| Mods with other pictures, models and moved objects | yes |
| Fights | no: every fight counts as won |
| Texts and pictures of menus and shops, maps, the title picture | no |
| Music, voices, noises, films | no: it is silent |
| Play the game from beginning to end | **no** |

## What you need

* Windows 10 or 11, 64 bit
* **An image (`.iso`) of your own disc, American edition, SLUS-21262.** No other edition works
* [Python](https://www.python.org/downloads/) 3.10 or newer; tick "Add python.exe to PATH" in its installer. Then, in a command window: `python -m pip install numpy pillow`
* [Godot](https://godotengine.org/download/archive/), the standard version, not .NET. **Only 4.8 dev 7 is tested**; 4.5 is the oldest the project allows
* About 12 GB of free space
* For changing models: [Blender](https://www.blender.org/download/) 5.2 or newer

ffmpeg would be needed for sound and films, but those need the unpublished part as well.

## Setting up

1. **Get this repository**: green button *Code*, *Download ZIP*, and unpack it. Spaces in the path do no harm.
2. **Copy `local.cmd.example` to `local.cmd`** and open the copy in Notepad (right click, *Edit*). Set three paths, without quotation marks:
   * `RADIATA_ISO`: the image of your disc
   * `RADIATA_DISC`: a folder that does not exist yet; the disc is unpacked into it
   * `GODOT`: the Godot program (`Godot_v4.8-dev7_win64.exe`)
3. **Try it with a few rooms first.** Open a command window in the folder (type `cmd` into the address line of the Explorer) and run

       SETUP.cmd a3 b4 1f5

   It begins with what is missing, if anything is; without radiata-decomp a line `left out  No radiata-decomp ...` is right. Then each step writes one line with the time and its name:

       [16:59:21] unpack_disc.py
       [17:00:22] export_room.py

   With three rooms this took ten minutes on a fast PC, one of them for unpacking; all figures of the game are converted as well.
   At the end stands `Done. PLAY.cmd starts the test.` and `Fights, menus and sound were left out: radiata-decomp is not there.`
4. **All rooms**: a double click on `SETUP.cmd`, or `SETUP.cmd` without anything behind it. This takes far longer. It can be stopped with Ctrl+C and started again.

## Playing

`PLAY.cmd a3` puts Jack straight into a room, `PLAY.cmd` starts at the title. Only rooms you have converted can be entered. Rooms have hexadecimal numbers; `a3` is Jack's room. `CATALOG.cmd` makes a page with a picture and the number of every figure and room you have.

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
| `The data of fights and menus is missing, so every fight counts as won` | right without radiata-decomp |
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

`TEXTS.cmd`, `MUSIC.cmd` and `ITEMS.cmd` need radiata-decomp too. `BRIDGE.cmd` and `tests/check_engine*` belong to a PC version of the original, `radiata-recomp`, made with [PS2Recomp](https://github.com/ran-j/PS2Recomp), which is not published either.
