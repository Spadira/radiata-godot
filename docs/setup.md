# The download for players

One zip for somebody with Windows and his own disc, who has neither Godot nor Python nor ffmpeg:

    Radiata Stories Setup.exe      the window: which disc images, where to, how far it is, Play
    RadiataStories-Godot.exe/.pck  the finished program (package.md)
    README.txt, LICENSE.txt, LICENSES.txt, version.txt, mods\
    setup\                         work.py (does the work), SETUP.cmd, tools\, python\, ffmpeg\, licenses\, SHA256SUMS.txt

**To make it:**

    python tools/make_program.py FOLDER_A --godot GODOT.EXE
    python setup/make.py FOLDER_B --program FOLDER_A

`make_program.py` needs `data/` for the list of tables that must be there. Nothing of `data/` goes in. `python setup/check.py FOLDER_B/NAME.zip` looks through every file of the zip, packed ones too, for anything of the game, a key or a path of this computer.

## How it works

- **The steps are those of `SETUP.cmd`.** `setup/batch.py` reads them out of it. Whoever adds a step writes it there and nowhere else. A kind of line it does not know stops `make.py`.
- **Side by side.** `setup/order.json` says what each step needs before it. It is measured: `setup/trace.py` notes what each step reads, writes, lists and asks for, `setup/measure.py` turns that into the order. A step that is not in the list waits for all before it, so nothing breaks when a new one comes; it is only slower. `make.py` names such steps.
- **Measuring again:** make the package with `--no-window`, copy `setup/trace.py` under the name `sitecustomize` into `setup/python/packages`, add the line `import site` to `python313._pth`, set `RADIATA_TRACE` to PLACE\making, run `setup/work.py make --place PLACE --iso IMAGE --japan IMAGE --serial --stay --workers 6`, then `setup/measure.py PLACE/making`.
- **How many at once:** on a full progressive install Setup reserves at least two logical processors where available, up to a maximum of 20 used. Background work uses at most 16. Individual exporters share these CPUs. The ending films and optional dialogue have separate jobs within the same CPU affinity mask. Before every start the free memory is asked: what the step needs for each process is measured, and about an eighth of all memory stays free. Fewer processes then, or the step waits. A step that runs out of memory all the same is tried again with half as many. On a hard disk at most half as many steps as processes. Below normal priority.
- **Folders.** Side by side a step may come before the one that used to make its folder; `order.json` names those folders and `setup/work.py` makes them.
- **For tests:** `RADIATA_SETUP_ROOMS`, `RADIATA_SETUP_WORKERS`, `RADIATA_SETUP_MEMORY` (as if the computer had so many GB) and `RADIATA_SETUP_WATCH` (a file: a row a second with processor time, memory, steps) in the environment, also for the window.
- **Breaking off.** Everything is made in PLACE\making; `state.json` there holds the finished steps. Files a step was just writing are looked at when it goes on, and taken away if they are not whole. Only when all is there that the game needs does `making\data` become `data`.
- **Play while the rest is built.** The movement cache, the optional Japanese voices and the ending films may finish while the game runs. The data is put in its place first, and the button says "Play now". The rest is made in the live folder with the lowest priority, and only on half the processors as long as the game runs that was started from the window. Each file gets its name when it is whole. The game looks for a packed movement each time it reads one, and for Japanese voices once in its life, so they can be chosen from the next start on. `making\background.pending` stands for "not finished" and is the last thing that goes. After a break, what was written in the minute before it is made again: Windows writes behind, and after a power cut such a file may be empty inside. Boxes of Setup wait until the game is closed.
- **If the tools have changed** since an unfinished start, its steps are done again.
- **The place of the program cannot be written to:** the program is copied beside the data and started there. Otherwise `data.txt` beside it names the data.
- **Python is not packed into one file.** Programs that unpack a Python inside themselves are what virus scanners distrust most. Here `python.exe` is the one of python.org with its signature, and our tools can be read.

Without the window: `setup\python\python.exe -X utf8 setup\work.py make --place FOLDER --iso IMAGE`; `--rooms a3 b4` for a test.

## Progressive installation in 0.55

The room queue starts with the trial and first outing from scripts 500 and 501. The game still needs the complete room index, character tables, scripts and English sound before it can safely accept a save from anywhere in the story. Films 7, 6 and 5 lead the first film batch. Films 8 and 9 use a separate staging folder. On machines with enough CPU and free memory, Setup starts both endings and, if selected, Japanese dialogue alongside the other exporters. Setup can move the main data directory without moving files that a worker has open.

A pending marker in the films directory tells a scene to wait for an unavailable ending. Setup publishes the duration table before moving completed films into place. Resume Setup if interrupted. The marker goes away after both films are available. Movement files have their ordinary JSON fallback. Restart the game to select newly installed Japanese audio.

Compatible installations still use the existing data directly. When rebuilding from a verified US ISO, Setup can also reuse older film files individually. It checks a staged copy against the expected SHA-256 of that film before use. Refresh the expected hashes after verifying a change to the encoder. A cache miss runs the standard conversion.

Run `python setup/check_film_cache.py DATA` for cache validation and `python setup/check_progressive.py ZIP --reference DATA --iso IMAGE` for the installer handoff and interrupted publication test. DATA is a complete reference data folder. Use Godot headless with `--path godot --script ../tests/progressive_film_check.gd` to simulate a scene requesting a late film.
