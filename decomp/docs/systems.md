# Map of the program: which system lies where, and its main fields

For finding your way. Single functions: [functions.txt](functions.txt). Everything here was read from the code; where a guide of its own exists, that one goes deeper.
Addresses, offsets, sizes and command numbers are hexadecimal; counts (13 layers, 196 actors, 60 places, 32 entries, 45 methods), method numbers and the kinds 1 to 4 are decimal. "vt" = address of the table of virtual functions, by which an object in memory can be recognised.

## Start program (100000-150000)

| from | what |
|---|---|
| 100008 | entry point |
| 100328-101e18 | disc library (libcdvd): servers 80000592, 593, 595, 597, 59a, 59c |
| 101f00-102f08 | controller sockets (libdbc) |
| 102f30-103760 | DMA library |
| 103778-10b3b0 | C library (newlib) |
| 10b4c0-10d120, 10e480-10f1d8 | 64-bit whole numbers; double numbers in software |
| 10d170-10e320, 10f278-110650 | C++ exceptions. Only the throw when memory runs out is of interest |
| 110808-111cf8 | graphics library |
| 111dc0-112650 | system calls, one after the other |
| 112670-113498 | vertical blank, cache, interrupts, waiting; new row of the table right behind this one: from "1134c0-114f48", what "connection to the console of the developers (Deci2) and its text output; a port leaves it out" |
| 114fc8-116818 | messages and calls to the second processor (SIF); 116128 = the call |
| 116858-11a2b0 | files on the second processor |
| 11a490-11b910 | memory, modules and restart of the second processor |
| 11ba20-11ca38 | code that is copied into the kernel; a port leaves it out |
| 11cb10-11e1f8 | clock and alarms on timer 2 |
| 11e270-124000 | restart calls, float maths, memory card and pad libraries |
| 124000-14c000 | the game's own base layer, below |

Some files of the decompilation begin one or two instructions too early or hold several of these small functions; the description says so.

## Objects of the base layer

| pointer | what | fields |
|---|---|---|
| 37f1d0 | queue of drawing packets (kinds 1-6) | |
| 37f1d8 | memory of the graphics chip | |
| 37f1e8 | queue of disc orders | entries of 2c bytes: +c waiting time, +10 file, +2a kind |
| 37f1f0 | unpacker (SLZ), holds no data | |
| 37f1f8 | pads and vertical blank | +8 play time, +10 blanks since last asked, +260 buttons, +274 sticks, +27c pressure |
| 37f200 | late freeing | rings at +8 (blocks) and +1010 (objects), emptied once a round by 12b780 |
| 37f208 | sound driver | +110 order, +4e4 60 places of 3c bytes |
| 37f210-37f320 | made by `Engine_Init` (1cf6f0), as 37f1d0 and 37f1d8 are; ended by 1cf160, except the screen 37f2b8, which is only handed in, and the ninth store of curves 37f320, which stays. 37f268 is deleted but keeps its old address | |
| 37f240, 37f250 | list of what is updated; renderer | renderer: +4080 view, +4084 lights, +78 list to draw, +43a8 13 layers, +4464 copy of the screen, +447c blur of the lens |
| 37f2b8 | screen | +3c60, +3c64 scale, +3c6c, +3c6e size, +3e6d buffer in use. +3e40 fade and +3e7c soft focus are never used in the game: fades are 37fe58, the blur is the renderer's +447c |

A block that grows with `Heap_Resize` (12bc00) is **not** copied.

## Drawing (1a2380-240000)

| from | what | fields |
|---|---|---|
| 1a2400-1acf18 | Sony's film library (assembly) | |
| 1acf60-1b3150 | films of the game | +c0 decoder, +15e700 pictures, +15e740 sound, +15e794 running |
| 1b3d60 | base of all objects with a place | +20 place, +30 turn, +40 size, +50 changed, +90 world matrix, +200 opacity, +208 parent, +20c what it takes over from it |
| 1b4550, 1b5330 | camera (vt 14e9a0) | +210 target, +244 focus, +278 distance of the picture, +2c0 view, +300 projection, +540 fog |
| 1b5b00 | view (vt 14ea70) | +8c screen, +90 focus meter, +94 camera |
| 1b64f0-1b82d0 | shapes for collisions ("RTA"): boxes and balls in trees, walk along walls | last hit at 37a100 |
| 1b9740-1bd5b0 | hair and cloth: points, three winds, walls, bodies | a point has a0 bytes |
| 1bf8d0-1c4ed0 | bends what is behind an object: ripple, twist, wave | types 18, 19, 1a (hexadecimal; 24, 25, 26 decimal) of `Scene_NewObject`; in a model file node kind 12 (ripple, or twist when its first number is not 0) and 13 (wave). Not to be mixed up with 24 = hair in the row of 237f00 |
| 1c4fa0-1ce020 | blur of the lens, up to 3 layers behind and 2 in front | |
| 1d0000-1f0000 | curves with keys, lens flare (1dbbe0), changes to meshes: bones, face, reflection, tint, water | water: `Waves_Push` 1eef00 |
| 1f1830-1f5310 | order of a picture, test against the view (1f3ab0), what hides what (1f38b0) | |
| 1fe660-1feb10 | what an emitter of particles can be told | [particles.md](particles.md) |
| 237f00 | makes an object from a node: 1 detail, 2 mesh, 4 light, 7 bones, 8 floor shadow, 11 emitter, 12 particles, 1c projected picture, 1e lens flare, 24 hair, 2c shadow body, 2d hider, 2e waves | |

## People (260000-2c0000)

**Actors** (37fe88): +14 the 196 actors of 80 bytes, +54 the records of all people, and one object per task, most with a slot for every actor at +20 (the body at +1c0) ([actors.md](actors.md)):
+28 loading, +30 footsteps, +34 fades, +38 head and face, +3c moving, +40 turning, +44 body, +48 worn things, +60 effects, +6c things that follow.

**One actor**: +0 person, +4 copy (0 = the person), +8 kind of model, +10 way and +20 turn of this round, +34, +38, +3c parent, child, next, +58 model, +5c its object in the scene, +60 collision shapes, +70 values of the figure, +74 motions.

**Files** (37fe40): +34 models, +38 motions, +40 scripts of fights, +44 plans, +48 and +4c files 184 and 185, +1d8 eight bundles.

**The motion an actor should make** stands in its motion player. The usual one: +35c what, +35d set, +360 speed, +35f bits (`MotionWish_Note`). A wish for this round only lies in front of it at +354, same form with a rank at +356.

## Windows (300000-330000, 381180-3c0000, 3f5800 on)

See [windows.md](windows.md) for the numbers.

| class | vt | fields |
|---|---|---|
| widget, base of all | 158bd0 | +34 sixteen animations, +74 queue, +a0 parts, +b4 how many, +b8 flags, +c0 sprites, +c4 page, +cc fades |
| widget with callbacks | 158a10 | +d0 table of the sounds, +dc scroll bar, +e0 highlight |
| list | 158910 | +e8 first line, +ec entries, +f0 lines |
| menu | 158b30 | +d4 32 entries: widget, part, up, down, left, right, number; +458 chosen |
| part: plain, picture, text, number, highlight, bar | 158fc0, 158f00, 158e40, 158d80, 158cc0, 158c00 | 45 methods (a number has 46), 5-35 choose line and text file |
| page | 158430 | +29c texts, +2a0 window, +2a4 menu |
| window | 158310 | +28 step: make, load, run |

How they work together: [widgets.md](widgets.md). Methods of a widget: 0 destroy, 1 build from an animation, 2 leave, 4 the build of the class itself (calls 1), 5 write, 6 every picture, 7 redraw, 8 show. The flat animations (file `PAF1`) are played by 37fe50.
The memory card orders are at 304fc0-305ff0: 2 format, 3 read, 4 write, 5 delete, 6 list.

## Fight (203xxxxx)

**The fight** (module 4): +14 fighters, +18 conditions for the end, +1c calls (what fighters shout), +20 attacks, +24 reward, +4c time, +58 the step it is in, +64 where the room of the fight is (4 bytes: 0 = the room of the field is used, 2 = another room, loaded into place 2); the number of the room is 37fb54.

Steps of the start, in order: 203d2b90 (`Fight_ChangeRoom`), 203d29a0, 203d2730, 203d2190, 203d20b0, 203d1e50, 203d1d80, 203d1b20, 203d1650, 203d1480, 203d12c0, 203d0f30, 203d0bb0 (`Fight_Begin`). Then 203d0a40 (`Fight_Run`) while it runs, 203d0340 (`Fight_Over`) when it is over, 203d0190, 203cf9b0. In memory they lie without the leading 20.

**Conditions for the end**: 1 a side is gone (defeated, or all fled), 2 time, 3 a rule of the lessons, 4 a person has less than so many percent of HP. The result stands at 37fb6c: bits 8-14 1 won, 2 lost, 3 a third end that the order names, 4 the player's own fighter is defeated; bit 15 somebody fled (+54 of the fight; with 1, 2 and 3, never with 4); low byte the number of the rule from the order for the fight (0 to 37 decimal, table in [fight-course.md](fight-course.md)), not the kind 1 to 4; 0 with 4.

**Member of a link**: +0 fighter, +8 speed, +14 link, +18 place, +34 ten step objects (0 = the link has none), +5c the step that runs, +5d the one wanted next, +78 what blocks it (0 nothing, 1 a wall, 2 an enemy), +7a done. One class for each link, tables 160100-160420.
