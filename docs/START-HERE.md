# Start here

**What it is.** *Radiata Stories*, a role-playing game for the PlayStation 2 from 2005, played by the Godot engine. The original program does not run in it: its rules were read and written anew, function by function, and its rooms, figures, texts and sounds are converted from **your own disc**. Nothing of the game is in this repository.

**How far it is.** The story can be played from "New Game" to both endings, with fights, shops, jobs, friends, menus, saving, music and voices. Test robots have done so; no person has played it through yet. A few things of our own can be switched off, such as leading companions in a fight and saving anywhere.

## Run it

1. Get what [README](../README.md) lists: Windows, Python 3 with numpy and Pillow, Godot, ffmpeg, an image of the American disc. Without ffmpeg there is no sound and no film.
2. Copy `local.cmd.example` to `local.cmd` and set the paths in it.
3. Run `SETUP.cmd` once and let it work: it converts the whole disc, and says first what is missing. How long that takes from a fresh copy has not been measured.
4. `PLAY.cmd` starts the game at its title. The keys are in the README and in the game under Settings, "Controls".

While working on the port a few rooms are enough: `SETUP.cmd a3 b4 142 1f5` converts Jack's room, two more and the ground of a fight, in about half an hour, and `PLAY.cmd a3` goes straight into one.

## Where things are

| Folder | What |
|---|---|
| `godot/port/` | the game. `field.gd` holds everything together, `people.gd` the people and their scripts, `fight.gd` and `fighter.gd` the fights |
| `godot/` | loading of rooms and figures, and a second program that draws along with the running original |
| `tools/` | makes `data/` from the disc |
| `data/` | what was converted. It is the game's own, so git ignores it, and it stays on your computer |
| `mods/` | your changes: pictures, models, music, texts |
| `docs/` | all explanations; [their list](README.md) |

Which file does what: [files.md](files.md). It also tells what happens in one round of walking and of a fight. Every file says at its top what it is for, and every function has a line above it. A name like `Fighter_TakeHit` in a comment is the function of the original that the rule was read from.

Three words come up everywhere: a **round** is 1/60 of a second, lengths are **centimetres**, and heights grow **downwards**. Rooms have hexadecimal numbers, people decimal ones.

## Test it

A check is a small program that plays a piece of the game by itself:

    godot --headless --path godot --import                               once, and after every new file with a class
    godot --headless --path godot -s port/load_check.gd                  can every script be read?
    godot --headless --path godot -s port/play_check.gd                  title, menus, walking

It is right if it says `0 WRONG` **and** no line has `SCRIPT ERROR`. All of them, with what they need and how long they take: [checks.md](checks.md). None of them sees whether something looks right; for that somebody has to look.

## Change something

1. Find the file with [files.md](files.md); the last table there is "Where do I change ...".
2. The original decides. Where the port does something else on purpose, the comment says so.
3. Write above a function what it does and why, and correct the comment when the code changes.
4. Run the checks that belong to it. Add no file of the game: no picture, text, sound or model.

## What is open

* What is wrong or missing: [known-faults.md](known-faults.md)
* What was found by reading the original, point by point: differences.md (work notes, not in this repository)
* A real controller, how it all sounds, and long play by people are hardly tested
