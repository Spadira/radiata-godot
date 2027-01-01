# Where to find what

The C code rebuilt from the game (`src/`, `equivalent/`, `helpers.txt`, `objects.h`, `classes.h`) is not in this repository; the guides still name it.

All guides of this folder, sorted by what you want to do. (Tables without a guide of their own in the lists: `people.csv`, `rooms.csv`, `labels.csv`, `attack-times.csv`, `mage_spells.csv`, `sound-processor-functions.txt`.) The descriptions of single functions are in `functions.txt` and stand above each function in the source; the variables, tables and constants (`D_...` in the source) are in `globals.txt`.
Most of it was read from the code; every guide says what was measured, and "likely" marks what is not proven. Addresses and field numbers are hexadecimal; small sizes in running text (12 or 16 bytes) are decimal unless a guide says otherwise.

## Start here

| Guide | For |
|---|---|
| [porting-guide.md](porting-guide.md) | the map of the game: memory, main loop, global objects, arithmetic, traps |
| [surprises.md](surprises.md) | for whoever writes the game anew in an engine: 99 places where usual habits give something else than the original, and what one notices |
| [port-traps.md](port-traps.md) | the places where a PC port stumbles, one by one ([port-traps.csv](port-traps.csv)): address 0, pointers, NaN, registers, threads, assembly |
| [systems.md](systems.md) | which system lies at which address, its classes and main fields |
| [picture-rate.md](picture-rate.md) | what counts pictures instead of time, and so goes wrong at 60 or 120 pictures a second, with the right form of each |
| [original-bugs.md](original-bugs.md) | bugs of the original game, where they are and what was meant: what a port has to put right, what it should keep |
| [guide-for-other-decomps.md](guide-for-other-decomps.md) | what the next decompilation can learn from this one |

Names in a debugger or in Ghidra: `python tools/py/symbols.py FOLDER` writes symbol files for the title, the field and the battle.

To read a function with names instead of addresses, or to see who uses a variable: `python tools/py/read.py NAME` (or an address).

The sources call methods of objects by number (`x->v44()`). `classes.txt` has every class: what it is built on, its size, its methods by number. `python tools/py/classtree.py ShopList` shows one with all its methods, also the inherited ones. `python tools/py/classtree.py ShopList 5` shows method 5, what the number is for and every function that calls it. `methods.txt` has 951 such numbers (0 of them still unknown): "returns 0" of a small method says nothing until one knows the question.

After renaming a function: `python tools/py/checknames.py` finds old names in the guides and comments, and dead links. <br><br>Tools that read the disc take the path of its image as ISO. When a tool stops with UnicodeEncodeError on Windows (output into a file or a pipe), set `PYTHONUTF8=1` first.

## I want to port it

| Guide | For |
|---|---|
| [platform.md](platform.md) | everything the game asks of the console, and the smallest set to replace |
| [drawing.md](drawing.md) | how a picture is drawn, from the list of objects to the screen |
| [light.md](light.md), [particles.md](particles.md), [camera.md](camera.md) | parts of the picture in detail |
| [vu1-meshes.md](vu1-meshes.md), [vu1-particles.md](vu1-particles.md) | the last step of drawing as formulas for a shader: figures and rooms (bones, light, fog, clipping, shine), particles and shadow bodies |
| [sound.md](sound.md), [music-format.md](music-format.md), [sound-processor.md](sound-processor.md) | music, sounds, voices; how the music is packed and unpacked; what the sound processor does: commands, sound sets, volume, pitch, echo |
| [disc.md](disc.md) | which file is what, packs, the order queue |
| [not-functions.md](not-functions.md) | addresses that look like functions and are none |
| [recomp-engine.md](recomp-engine.md) | how the running recompilation does it, and what went wrong on the way |

## I want to change something in the game

| Guide | For |
|---|---|
| [story-scripts.md](story-scripts.md), [story-commands.md](story-commands.md) | scenes, talks, events: the format, and every command. Every form the scripts really use, with its meaning, how often and an example: [script-forms.csv](script-forms.csv) |
| [texts.md](texts.md) | every word people say and every word in the menus |
| [shops.md](shops.md), [rewards.md](rewards.md) | prices and stock; money, experience and things after a fight |
| [battle-data.md](battle-data.md), [mage-spells.md](mage-spells.md) | people, skills, spells |
| [battle-scripts.md](battle-scripts.md) | how fighters decide. Every form the scripts and records of the fights use, with its meaning, how often and an example: [fight-forms.csv](fight-forms.csv) |
| [save-data.md](save-data.md) | every part of a saved game |
| [flags.md](flags.md), [flags.csv](flags.csv), [variables.csv](variables.csv) | story flags and variables: what each means, the way through the story, who can be won and when |
| [creatures.md](creatures.md), [creatures.csv](creatures.csv) | all monsters, soldiers and animals: level, HP, drops, where they stand, how they behave, whom they fight with |
| [scenes.md](scenes.md), [scenes.csv](scenes.csv) | all scenes of the story: title, place, people, what starts them and what follows |
| [fields.md](fields.md) | the main objects in memory, field by field: for porting and for watching memory |
| [class-fields.txt](class-fields.txt) | the same for 471 smaller classes (menus, effects, particles, curves, links); `python tools/py/read.py FUNCTION` shows the fields a function uses |
| [field-names.txt](field-names.txt) | short names for 5,700 fields of these and of the main objects; `python tools/py/named.py` puts them, the names of the functions and of the arguments into a copy of the whole source (`named/`) |
| [objects.txt](objects.txt) | what the objects without a class table hold (disc, sound voices, particles, saves, motions, ...), field by field, and the fields only one page or widget has; also which field points to what |
| [formats/](formats/README.md) | **every file format of the disc**: pictures, models, movement, rooms, people and fight, scripts, sound. `python tools/formats ISO` reads all files and shows that no byte is left over |
| ../include/objects.h | **all of that as one C++ header**: every known object with its fields, types and offsets, checked by the compiler; made by `tools/py/objects_h.py`, do not change it by hand |
| [field-types.txt](field-types.txt) | types of fields and goals of pointers that the other lists leave open, each with its proof; read by `objects_h.py` |
| [result-names.txt](result-names.txt) | a word for what each of 800 functions gives back, and the object it points to; the helper variables in `named/` are called after it |
| `helpers.txt` | names for the small helper functions at the head of the source files and their variables, each kind once: 3,800 kinds, used in named/ wherever the same text stands |
| [locals.txt](locals.txt) | names for the variables, helper functions and types inside 4,600 functions, given by reading each one; its head explains the forms |
| [pointers.txt](pointers.txt) | which class of object 750 fields lead to; with it `named/` writes the name of the method at most calls through a class table |
| [numbers.txt](numbers.txt) | what bare numbers mean: the parts of each widget, sounds, windows and their orders, kinds, and the English words of text lines shown by number |
| [mainline.csv](mainline.csv) | the main story in 82 stages: what starts each, what to do, fights, waiting, what closes for good ([mainline.md](mainline.md)) |
| [quests.csv](quests.csv) | the 18 guild jobs and the side stories step by step: from when, how, how they fail, what one gets ([quests.md](quests.md)) |
| [recruiting.csv](recruiting.csv) | how each of the 174 companions is won, with the place in the scripts ([recruiting.md](recruiting.md)) |
| [things.csv](things.csv) | the 761 things with a name and where each can be had: given by scripts, shops, finds, creatures, people who lose it or can be robbed; who wears it at the start (`tools/py/things.py`) |
| [finds.csv](finds.csv) | the 375 things and sums of money hidden in crates, trees and chests, nearly all brought out by a kick (the Dwarf Liquor in room 1e is taken with the button): room, object, flag, once or every day (`tools/py/finds.py`) |

## I want to understand one part

| Part | Guides |
|---|---|
| fights | [fight-course.md](fight-course.md) first, then [fighter.md](fighter.md), [fighter-parts.md](fighter-parts.md), [damage.md](damage.md), [effects.md](effects.md); fights with rules of their own: [special-fights.md](special-fights.md) |
| walking around | [field.md](field.md), [walking.md](walking.md); rooms with rules of their own: [special-rooms.md](special-rooms.md) |
| people | [actors.md](actors.md), [motions.md](motions.md), [motion-scripts.md](motion-scripts.md) |
| menus and windows | [widgets.md](widgets.md) (how they work), [windows.md](windows.md) (which there are), [menu.md](menu.md) (the big menu) |

## I want to match functions

[hand-match.md](hand-match.md), [vu.md](vu.md), [lock.md](lock.md), [argorder.md](argorder.md), [sregs.md](sregs.md): notes on what the compiler does.
