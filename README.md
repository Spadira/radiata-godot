# Radiata Stories in Godot

**Play *Radiata Stories* on your PC, made from your own disc.** This is the role-playing game for the PlayStation 2 (tri-Ace, 2005), rebuilt so that it runs in the free [Godot](https://godotengine.org) engine, without an emulator.

1. **You bring the disc:** an image (`.iso`) of your own copy, American edition.
2. **Run `SETUP.cmd` once.** It takes rooms, figures, texts, music and films from your disc and converts them. Let it work; it needs nobody.
3. **Run `PLAY.cmd`** and play the whole game, from "New Game" to the end.

What to install first, and the three lines to fill in: [Setting up](#setting-up).

WIP: Game has been tested, and seems to work from beginning to end; however, no extensive player QA has occured.

**No part of the game is in here, and there is no download of it.** 

You must provide your own US Radiata Stories Disk or ISO. JP Game is a WIP.

The rules of the game were read in the original program and written anew; the original program itself does not run here. Modding Tools are available with the game which should allow you to change its rooms and figures, which become ordinary files (glTF, PNG, JSON).

This is a fan project, not connected with or approved by tri-Ace or Square Enix. *Radiata Stories* belongs to its owners.

What you need to play

* Windows 10 or 11, 64 bit
* **An image (`.iso`) of your own disc, American edition, SLUS-21262.** No other edition works yet.

For Mod Tools:

* [Python](https://www.python.org/downloads/) 3.10 or newer; tick "Add python.exe to PATH" in its installer. Then, in a command window: `python -m pip install numpy pillow`
* [Godot](https://godotengine.org/download/archive/), the standard version, not .NET. **Only 4.8 dev 7 is tested**; 4.5 is the oldest the project allows
* About 12 GB of free space
* [ffmpeg](https://ffmpeg.org/download.html) with `ffmpeg` and `ffprobe` in the PATH, for music, voices, noises and films. Without it the game is silent and the films are left out; everything else works
* For changing models: [Blender](https://www.blender.org/download/) 5.2 or newer

## Setting up

For Windows, download the latest ZIP from [Releases](https://github.com/Spadira/radiata-godot/releases/latest), unzip it and run **Radiata Stories Setup.exe** with your own US disc image. Choose **Play now** when available and keep Setup open until it finishes.

To run from source, follow these steps.

1. **Get this repository**: green button *Code*, *Download ZIP*, and unpack it. Spaces in the path do no harm.
2. **Say where things are.** Copy `local.cmd.example` to `local.cmd` and open the copy in Notepad (right click, *Edit*). Set three paths, without quotation marks:
   * `RADIATA_ISO`: the image of your disc
   * `RADIATA_DISC`: a folder that does not exist yet; the disc is unpacked into it
   * `GODOT`: the Godot program (`Godot_v4.8-dev7_win64.exe`)
3. **Double click `SETUP.cmd` and let it work.** It begins with what is missing, if anything is. Then each step writes a line with the time and its name. At the end stands `Done. Start the game with PLAY.cmd.`

This is done once. After it you only need `PLAY.cmd`. It may take a while depending on your setup because it has to extract and compile and find the disc key; this is a consequence of having to provide your own disc.

**Japanese voices**, if you like: with your own Japanese disc as well (SLPM-65800), set `RADIATA_ISO_JAPAN` in `local.cmd` to its image before `SETUP.cmd`, or run `VOICES.cmd` afterwards.
Then choose them under Settings, "Voice language". Text stays English, and the American disc is needed in any case.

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

## Making a mod

A mod is a folder in `mods/`. Nothing is overwritten, and `off-` before its name switches it off. To see one, rename `mods/off-example-big-duck` to `mods/example-big-duck` and run `PLAY.cmd a3`: the duck in Jack's room is large, the bag is gone, and the bed linen is red. The duck and the bag take one small text file, `rooms/a3.json`; the picture of the linen was made from your disc by `SETUP.cmd`:

    {
        "move": {"EVA_ahiru-chan": {"size": 4.0}},
        "hide": ["EVA_bag_c01"]
    }

* **Gameplay** — [Configure rules, auto battle, the pause menu, input and cameras](docs/modding.md#gameplay-settings) in a mod folder. Run [SCENE-MAP.cmd](SCENE-MAP.cmd) to follow the story in game order, explore both routes and build dialogue sequences.
* **Game content** — Rename `mods/off-example-content` to `mods/example-content` and run `PLAY.cmd a3`. Talk to the traveller and show them Village Tea. See [content mods](docs/modding.md#godot-content-mods) for dialogue, menus, items, shops, sounds, movements, walkable areas, characters, quests and scenes.
* **Pictures:** `mods/NAME/textures/KEY.png` replaces `data/textures/KEY.png` everywhere.
* **Objects:** `mods/NAME/rooms/ROOM.json`, as above.
* **Models:** `MODEL.cmd rooms/a3 my-mod` opens a room in Blender and saves what you change.

## Where to go on

* One page for the first look into the code: [docs/START-HERE.md](docs/START-HERE.md)
* Changing something in the port: [docs/files.md](docs/files.md), then [docs/checks.md](docs/checks.md)
* All documents in order: [docs/README.md](docs/README.md)

## Decompilation and recompilation

The work on the original program that this game was made from is in here too, with its notes and comments. You do not need it to play.

* **[decomp](decomp/README.md):** the tools for reading the original program, and how it was done. The program itself, also as C code rebuilt from it, is not in here.
* **[decomp/docs](decomp/docs/README.md):** the notes: how fights, story scripts, people, sound and pictures work, all file formats, lists of functions, flags, quests and friends, and the bugs of the original.
* **[recomp](recomp/README.md):** the original program translated to run on a PC, built on [PS2Recomp](https://github.com/ran-j/PS2Recomp). It is for programmers: you have to build it yourself.

Both need your own disc as well. The machine code of the game and the key of its scrambled files are left out.

`TEXTS.cmd`, `MUSIC.cmd` and `ITEMS.cmd` write lists of all texts, pieces of music, things and shops, for mods. `BRIDGE.cmd` and `tests/check_engine*` belong to the recompilation. Where a comment or a page says `radiata-recomp` it means the folder [recomp](recomp/README.md), and `radiata-decomp` means [decomp](decomp/README.md); the game needs neither, only some of the checks do.

## Licence

**MIT License with Non-Commercial condition**, see [LICENSE](LICENSE): you may use, change and pass on what is in this repository, also changed, as long as the license stays with it and nobody makes a business of it. Not allowed to sell it, to use it in a paid product or service, or to use it mainly to earn money. Because of that condition it is **not an open source license in the strict sense**, and not the plain MIT license.

It covers our code, tools, notes and pictures only, **not the folder `recomp/engine`**: that is built on PS2Recomp and stands under the [GNU GPL version 3](recomp/engine/LICENSE). **It does not cover the game**, nor anything the tools make from your disc.

Of others only PS2Recomp is in this repository, but you need or meet

* [Godot](https://godotengine.org/license), under the MIT licence, with parts of others that have their own. It is not in here; `tools/make_program.py` writes all their licences beside a finished program, where they must stay
* Python, NumPy, Pillow, FFmpeg and Blender: programs you install yourself, each under its own licence
* PS2Recomp: for the recomp on which the game was based; its code is in `recomp/engine`, under the GNU GPL version 3

There are no fonts in here. The three files that are not text (the signs of the buttons, the icon and a hat for an example mod) were drawn by our own tools.
