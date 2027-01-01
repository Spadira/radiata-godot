# Room and figure files on the disc

Found 26 December 2026 with `tools/roomfile.py`. A room is a folder `kods/NNNN_*` of the extracted disc; room number to file number:
`tools/rooms.py` (from radiata-recomp). All numbers little endian. 885 rooms have a file for graphics and a floor; 23 of them hold no mesh.

## 0002: the graphics

Named after its first chunk (RMAC, FPS_, DNAL, TGIL ...). Chunks follow each other: tag, size, distance to the one before,
distance to the next (0 = last). Offsets below count from the chunk's tag.

| Tag | Content |
|---|---|
| `FPS` | one mesh |
| `FSS` | the scene tree |
| `RMAC` | a camera (CAMR backwards): angle of view, node it looks at, near, far, share of the depth |
| `IDOM` | changes the mesh of the node above it; kind of the node: 40 bones, 41 face (both below), 42 mirror, 44 shift of the picture, 45 tint |
| `LCTP` | PTCL backwards: particles, one node of kind 10 each. Its pictures (`FIS`) can also lie outside of it, in a figure's own file, so `export_effects.py` converts every picture on the disc (4,998); the bridge takes them from the running game; how they are born, move and end is known since 27 December: `docs/particles.md` and `tools/py/particles.py` in radiata-decomp |
| `DNAL` | LAND backwards: heights to walk on, nothing that is drawn. 10 and 14 size of a cell, 18 and 1c how many across and down, 20 the corners x z x z, from 30 on one 16-bit height each, 7fff = none |
| `FAS`, `HFAS` | motions: see radiata-decomp `docs/motions.md`; the script beside each one (blows, sounds, combos): `docs/motion-scripts.md` there |
| `TGIL`, others | LIGT backwards: a lamp, sun or spot. Not read by the converter yet; every number is explained in radiata-decomp `docs/light.md`, and `tools/py/lights.py` there puts them into words |

**Mesh (FPS).** 10 offset of the solid part, 14 of the see-through part (0 = none), 18 of the picture entry; 1c centre and radius; 4e is 0 if the room's light does not count for it. The fog does all the same: only mark 4 of the node switches it off, and what is nearer than the fog begins is drawn without it (Mesh_Draw), so the fog bit in recorded drawing commands says little. 4c is something else: skies have 2, but rivers too;
2c lowest and 38 highest corner; 44 the number of batches of both parts together, 50 the number of pictures. From part + 10 on it is a list of VIF commands.
Each batch: strip lengths (8 bit), normals (3 or 4 floats), UV (16 bit, 4096 = 1), colour (4 x 8 bit, or one number, see below), positions (3 or 4
floats); it ends with STCYCL 1,1. Small meshes and figures store places as 16-bit numbers (16 = 1) and normals too (4096 = 1).
**One number per corner** (command 72): STMASK and STROW before it say which channels come from the row, the same for all corners (mask 54 = only red is written out, 40 = red, green and blue
are the same number, opacity from the row). Without the "unsigned" bit 4000 the command is not a colour but a normal, mask 55 = all of it in the row: decimals if the fourth number is 1.0, otherwise whole numbers (4096 = 1).
Before some batches comes a head of 14 rows (address 7). Row 2 starts with the PS2's ALPHA setting for see-through parts: 44 mixed, 48 added (light), 42 subtracted (painted shadows); 46 darkens what is behind by its opacity, 49 brightens it; 9 (one object, room 188) is drawn as mixed. Every batch says this itself: in the solid part of a mesh the last batches can be **layers** with a setting of their own on the same corners (light on water, eyes on a face; 132 meshes in rooms, 34 in figures). Row 8: third number = which picture, fourth = which palette; both hold until the next head. The number is the upper half of 14 in the picture's own entry. While the game runs, the 15 rows it sends behind a batch with a head, and behind the one after it, are these 14 again with the picture's place in graphics memory filled in; the head on the disc has none. The numbers have gaps, and there can be entries no batch uses. Colour 128 = picture unchanged: screen colour = picture x colour / 128, computed in screen colours.

**Head of a batch** (command 6d, 7 rows of four 16-bit numbers, address 0). Row 0: length of the batch in bytes, first row of the corners (21 + number of strips), number of strips, 21. Row 1: middle of the piece x y z and about its radius; the middle is used to sort see-through pieces.
Row 2: 1 = a head with a new picture follows, number of corners, place of the positions. Rows 2 and 3 end with places too: normals, UV (0 = none), colours, strip lengths; then the number of strips again. Places are bytes from the start of the batch.
Row 4 of a skinned batch: the row where the weights begin, first corner row + 4 x corners + 3 (second number: one row per corner, row 5 then holds 8 and 4; first number: one row for all). With a 0 there the figure is not seen.
The corners stand in the vector unit's memory as four rows each: normal, UV, colour, position. `tools/batch.py` writes all of it.

**Picture (FIS).** Entry + 10 = place of the next entry in the mesh, 0 = last. Entry + 38 = distance to the FIS block, 0 = the block 40 behind the entry. Meshes share blocks. The block is a ready GS
upload: palette, then pixels. The second of the two words that end the header at 10 + [1c] gives the format (13 = 8 bit, 14 = 4 bit).
Most pixels were uploaded as a 32-bit picture and have to be reordered. Alpha 128 = opaque.
Palettes of 16 colours lie in pairs side by side (16 wide, 2 rows for each pair).

**Copies.** 18 of a node, if not 0, is the number of the node whose mesh it shows too (trees, stones, coins: 397 in rooms, 38 in figures, always an earlier node). Its own offset of the mesh then only says where the next one begins. Kind 8 is an object like kind 1: a far or near version (rooms 14 and 3ac), the running game shows one of them.

**Scene tree (FSS).** The head is a list of pieces (sizes in `HEAD`, roomfile.py) that ends with a 1; piece 3 is the nodes, piece 2 has the number of nodes. Node: 0 u16 length, 2 u16 place of the name (90; c0 with shadow fields; 8c in 30 files of format a, which Scene_Build refuses), 4 the node it hangs on, 8 offset of the mesh, f kind (1 mesh, 3 camera,
6 target, 9 floor, event or bone, 40 weights of the mesh it hangs on, 41 a changed face), 24 rotation (quaternion, **inverse**), 34 position, 44 scale, then the same three for the mesh alone, then the name
(16 bytes, Shift-JIS) and the numbers of the children. Root's scale is 0 = not set.

## Figures: files 1083 to 2293

**Outside those files** lie 38 more things with meshes (stage pieces, objects of scenes, some monsters and people again), packed inside files with other content: `export_person.py others` turns them, named
FILE_BLOCK (`3112_16`). It knows them by a scene tree nobody else has.

`0001` has the same chunks as a room's graphics: people, creatures, things in hands, and effects of spells. 1083 is Jack, 1084 Ganz, 1178 his roommate.
The bones are nodes of the scene tree under the names of 3ds Max (*Bip01 Pelvis*, *Bip01 L Hand* ...). A mesh has a node of kind 40 under it whose
`IDOM` chunk says how it hangs on them:

* 10 number of batches (the same as in the mesh), 14 number of bones, 18 where the weights begin (from 10 on)
* 20 the node number of every bone, then for every bone 12 floats: turn (3 x 3, for row vectors) and place, from the mesh into the bone
* per batch: 0 length, 2 number of corners, 4 number of weights, 8 place of the bone numbers, c place of the weights, 10 per corner how many bones
  follow the first. First bone of a corner = (number / 4) - 4, the next ones as they are. A corner has up to four bones; more than two only where the main processor bends the mesh (byte c of the head is 0).

Most meshes carry the same weights again behind each batch, as addresses in the vector processor: (address - 290) / 4 = the bone.
`SHADOW...` is a coarse copy for the shadow. The pose in the file is only roughly the one the mesh was made in; hair and cloth hang differently.
Kind 41 changes the face of the mesh it hangs on (12 of them for Jack: eyes, mouth, brows). Its IDOM block: 10 number of the face, 14 number of batches (all of the mesh), 24 first, 28 least, 2c full
strength, 30 one bit per batch that moves. From 40 on for each of those: number of corners, 0, length, 0, then per corner 32 bytes: how far it moves, 0, how its normal changes, number of the corner;
all for one percent. `export_person.py` makes shapes of them (`face 0` ...), 422 figures have some.

**Who is it?** Person number n of the game's own table (`Person.id` in radiata-decomp) is file 1082 + n. The table on the disc is file 17: 572 bytes per person, the name at 44
(16 bits per letter: code + 28, capitals + 34, 1 = space). `tools/export_names.py` reads it.

**A figure's file holds one container for every set of clothes, one behind the other.** The first tools unpacked only the first. All of them: `tools/disc.py`, read from the disc image.
1,406 in all, 1,373 with meshes; Jack has 22 (`1083`, `1083_1` ... `1083_21`; in his room at the start of the story he wears `1083_1`), Ganz 9.

## Marks of an entry in the scene tree (1c)

Set up by `f_0023a480` (C++ in radiata-decomp).

| Mark | Meaning | How sure |
|---|---|---|
| 1 | doors, door frames, changed versions of a wall: not shown at first | the ones without 8000 were never drawn in the one state looked at |
| 1 + 8000 | brown masks and wall feet that show where the room was cut open for the camera; drawn | same state |
| 4 | no fog: skies, stars, clouds. Whether the room's light counts is up to 4e of the mesh alone | in running memory the PS2's fog switch (`+59d`, bit 4) is off for all of them: 45 saved states in rooms with fog, 135 meshes. It is on for all others, also for the 208 unlit ones (4e = 0): lava, lamps, windows |

**Which side is drawn** is up to every batch: the first number of row 14 of its head (the row that names its picture). 0 = only from the front, the side its corners' normals point to; 1 and 2 = from both sides. Read in the
vector programs 0, 1 and 2, which agree. Rooms: 8,838 solid batches from both sides, 1,461 from the front (doors for the most part); figures: nearly all from both sides. The converter marks materials with `_front`.
Not carried over: an object can have a setting of its own (`+4c8`, made while the game runs, 0 in about 95 of 100 objects); batch number and setting together 3 = front only.
Until 27 December this said that solid things are only drawn from the front unless marked 4 or on bones. That was wrong: it was read off pictures.

**Pictures that move** hang on a mesh as entries of their own. Kind 68: the picture slides (water, wind, auras; 94 files). From + 10 on: number of batches, number of those that slide, how far they have slid at first (two floats, + 18), a factor and the way (+ 20, + 24), and from + 30 on one bit per batch.
Kind 66: a mirror (40 on the disc): four numbers, the first how many batches, from + 20 on one bit per batch. Its picture shows everything around, and the game works out for every corner where the look is thrown back to (`f_00218240`).
The converter writes both into the second set of picture coordinates: x = 1 slides, + 2 goes with the first shift of the object, + 4 with the second; y = 1 mirrors. Kind 69: a colour that changes (time of day, ghostly glow), head and bits as in kind 68: only the batches with a 1 take it. If that is not all of them, the converter marks their material with `_own` (6 rooms, 38 figures).
**Changed faces (kind 65).** The fourth number of the head says where the shifts begin, counted from + 10: 48, or 64 if the mesh has more than 128 batches, because one bit per batch stands before them (2,029 blocks checked). The running game moves the corners in two copies of the whole mesh in its memory, in turn; `engine_convert.py` and `player_models.cpp` rely on that (end of the `.rmp`, `MOVE`).
Kinds 18 and 19 in the light files: 19 is the coarse blocks (`15f980`), 18 a filter with waves (rooms 27a to 288, 3da, 3e7; in no saved scene).

## 0004: the floor (RLF2), 0000: the doors (RBAD)

As in `docs/recomp-engine.md` of radiata-decomp. New here: triangles with door + 100 far away from the door are script spots with the same
number, so take the one nearest to the door; pieces may lie over each other, and a door under a doorstep still counts.

Heights grow downwards. The converter turns that round and divides by 100. One unit is a centimetre, so that gives metres.

The pairs of points after the triangles are the **walls**: the borders between open and closed ground. Layers, meaning of every number, and the rules for a step: `docs/walking.md` of radiata-decomp; `tools/py/floor.py` there reads the file.

**Where a file is on the disc**: `docs/disc.md` of radiata-decomp (directory, rooms = 206 + number, persons, bundles that repeat figures). `tools/game_files/disc.py` unpacks straight from the ISO.

**Shops and things**: `docs/shops.md` of radiata-decomp; `tools/game_files/shops.py` gives goods, prices and the table of all things as CSV.

**Texts** (`RMF1`): `docs/texts.md` of radiata-decomp; `tools/game_files/texts.py` shows, searches and changes them, `docs/rooms.csv` has the name of every room.

**Music and sound sets** (`SEQW`, piece 7 of a room): `docs/sound.md` of radiata-decomp. vgmstream names the music format (TAC), so Godot can get ordinary sound files with loop points.

**Walking cameras** are parts of the scene tree (`RailCam01`, `RailCam01Target`) with tracks in 0003: the target's track is a line through the room, the point nearest to Jack gives the time, and eye, target and angle of view are read at that time. `docs/camera.md` of radiata-decomp; `tools/py/cameras.py` there works it out.

## How sure

| Check, all rooms | Result |
|---|---|
| lowest and highest corner of a mesh = those in its head (1 unit) | 32,955 of 33,061 meshes |
| strip lengths add up to the number of corners | 240,110 of 240,110 batches |
| pictures understood | 11,523 of 11,523 |
| inverse rotation: size of the room, 14 rooms | never larger than with the stored one, smaller in 12; b5: 481 high instead of 1280 |
| Jack's room beside a picture of the running game | same layout and colours, compared by eye |
| every converted room loaded in Godot: objects, triangles, pictures, doors within reach | 858 of 862 rooms |
| every figure loaded in Godot, all clothes: meshes, triangles, bones, pictures | 1,373 of 1,373 |
| first clothes read from the image = the unpacked files | 1,042 of 1,042, every byte |
| batches in skin and mesh: same number | 886 of 886 skins |
| weights in skin and mesh: same bones, same shares | 633,105 of 633,105 corners |
| number of pictures = length of the chain of entries | all 263,000 batches |
| the roommate beside a picture of the running game | same clothes and face, compared by eye |
| the engine's mod loader (C++) places objects as calculated here, random mods | 34,432 objects right, 15 slightly different (inside unevenly stretched ones), 862 rooms; names 34,445 of 34,445 |

## Open

* One door each in rooms 1c3, 4d, 86 (door 8) and fa cannot be reached from where the test program lets one arrive.
* 13 objects have a placement that is not a number; the converter names and leaves them out.
* The light of lamps. (Particles, moving objects and changing colours have files of their own: [data.md](data.md).)
* The front walls the game fades out in front of its own camera are visible when one walks through a room without the game; with the bridge they fade.
* Figures: animations. The files are fully explained now: radiata-decomp `docs/motions.md`; `tools/py/motions.py` there reads all of them and gives the pose at any time. `tools/export_walk.py` and others write them into `data/moves`; the port plays them (`moves.gd`), the `.gltf` files do not hold them.
