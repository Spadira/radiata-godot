# The documents

**For the first look: [START-HERE.md](START-HERE.md)**, one page. After that, in this order:

1. [../README.md](../README.md): what this is, setting up, playing
2. [files.md](files.md): what is in which file, and what happens in one round of walking and of a fight. Start here to change something
3. [port.md](port.md): how the game's own rules were moved over, part by part: which functions of the original they follow, what was compared, how well it fits
4. [battle-plan.md](battle-plan.md): the same for fights
5. [known-faults.md](known-faults.md): what is wrong or missing. Look here before you hunt for a fault
6. [checks.md](checks.md): the test programs, what they prove and what they do not see. Run the first table before every commit

To look things up:

| | |
|---|---|
| [data.md](data.md) | every file of `data/`: who makes it, its shape, who reads it |
| [formats.md](formats.md) | how rooms, figures, pictures, floors and doors are stored on the disc |
| [setup.md](setup.md) | the download for players: a window that makes `data/` from a disc image, without Godot or Python |
| [package.md](package.md) | the port as a program of its own in a folder: how it is made, what lies beside it, what was tried |
| [modding.md](modding.md) | making mods: pictures, objects, models, music, texts, prices |
| [bridge.md](bridge.md) | the other half of the project: Godot draws along with the running original |
| [original-bugs.md](original-bugs.md) | mistakes of the original that a player can see, and whether the port has them too |
| [coverage.md](coverage.md) | every number by which the original reads its data (tracks of movements, commands and questions of scripts), how often it occurs, and whether the port acts on it |

Comments and pages name some files that are only in the workshop, not in the public repository: `differences.md` with its numbered points, `read.txt`, `unread.md`, all whose name begins with `_`, and `PROJECT.md`, `PORT-PLAN.md`, `QUEUE.md`, `PLAYTEST.md`. They are work notes; what matters to others stands in the pages above.

**Words used everywhere.** A *round* is 1/60 s. Lengths are centimetres, heights grow downwards (the game's way); in Godot's scene 1 = 1 m. *(hex)* or `0x` marks hexadecimal numbers; rooms are always hexadecimal, people and figures decimal. "The original" is the game on the disc, "the playtest" an unpublished PC version of it with additions, "radiata-decomp" unpublished notes about its program: names like `Fighter_TakeHit` come from there.
