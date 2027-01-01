# Files of a room

Numbers, sizes and words: [README](README.md). Reader: `tools/formats/rooms.py`.

Heights grow downwards, 100 units = 1 m. f = float.

| format | where |
|---|---|
| `RLF2` floor | piece 5 of every room file (885, 820 different; file = room + 206) |
| `RBAD` marks and doors | piece 1 of every room file (885, 777 different) |
| `RTA` shapes | piece 8 of every room file; persons, weapons, bundles (5,237 in all, 2,031 different) |
| places of the maps | file 206 |

A room file also has the scene (piece 3, [models.md](models.md)), its motions (piece 4, [movement.md](movement.md)), its texts (piece 6, [scripts.md](scripts.md)), its sounds (piece 9, [sound.md](sound.md)) and its scripts (piece 2, a pack: entry n is script n of kind 3, [scripts.md](scripts.md)). Pieces 0 and 7 are missing in every room (7 would be a vibration), 9 in 174, 2 in 3. Numbers of files are decimal.
`RTA` has the common head of a piece, but its `bytes` count the head too. `RLF2` and `RBAD` have heads of their own.

## RLF2: the floor

Loaded by `Room_Load` (00275630). `Floor_Init` (002b4010) makes a list of the pieces, `Floor_FastenToRoom` (002b3dc0) ties them to parts of the room. Read by `Floor_HitPiece` (002b38c0), `Floor_FindWall` (002b3430), `WallEdges_Next` (001b64f0), `Floor_Place` (002b3cc0). What the game does with it: [walking.md](../walking.md).

| offset | type | name | meaning |
|---|---|---|---|
| 0 | 4 letters | tag | `RLF2` |
| 4 | u16 | piece_count | the code reads only the low byte, so at most 255 |
| 6 | u16 | corner_count | how many rows of 16 bytes. Not read by the game |
| 8 | u32 | corners | place of the corners, counted from the start of the file |
| c | u32 | places | place of the list of places, 0 = none (3 files) |

From 10 on the **pieces**, one directly behind the other, without filling. So a piece begins at a multiple of 4 only.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u16 | piece_bits | bits 0-2 the layer: 0 ground, 1 events, 2 camera, 3 zone (not on the disc). 4, 5, 6: event number 1, 2, 3 counts. 8000: switched off |
| 2 | u16 | piece_number | 0 to 99; with the layer it makes the name of the part of the room it is fastened to |
| 4 | u16 | triangle_count | |
| 6 | u16 | wall_count | not 0 only on the ground, and in 113 pieces of the camera layer |
| 8 | f x 3 | middle | all corners of the piece count from it |
| 14 | u32 | room_node | 0; filled at loading |
| 18 | f x 3 | box_low | lowest corner, from the middle |
| 24 | f x 3 | box_high | highest corner. Only x and z are read. Where all corners lie below 0, the file has 0 instead: x in 126 pieces, y in 182, z in 87 (with copies). The box is then larger than the piece, never smaller |
| 30 | 12 bytes x triangle_count | triangles | |
| then | 4 bytes x wall_count | walls | |

Triangle:

| offset | type | name | meaning |
|---|---|---|---|
| 0, 2, 4 | u16 x 3 | corner | numbers of rows in the list of corners |
| 6 | u16 | direction | number of the row with its direction. **Only on the ground.** On the other layers it is 0 and means nothing |
| 8 | u32 | number | by layer, see [walking.md](../walking.md). On the ground byte 0 = kind of ground and "closed", byte 1 = stairs and slope, byte 2 = door, byte 3 = 0 or the place of the piece in the file (0, 1, 2 ...). The game writes byte 3 itself |

**The number on the other layers.** Byte 3 is the same as on the ground: 0 or the place of the piece. Events: bytes 0 to 2 are three script numbers. Camera: byte 0 the rail, byte 2 the time of the change, [camera.md](../camera.md), "Several rails". Camera piece 10 (decimal) is switched off (bit 8000) in 81 of 82 files, it is there for its walls. Its number is 0 (no wish) in 58 files, 1 in 12, ffffff in 7, 808080 in 3. Bits 4 to 6 of `piece_bits` are always set on ground and camera and mean something only for events.

Wall: two u16, numbers of corners. The camera piece with number 10 (decimal) has the walls that stop the eye in a fight (`BattleCamera_Update`, bit 2 of its settings).

**Corners** (at +8 of the head, on the next multiple of 10 behind the pieces): rows of 4 f. Corners and directions share the list.

* Corner: x, y, z, 1.
* Direction: x, y, z of the normal, then w = minus the product of normal and first corner, so x X + y Y + z Z + w = 0 on the plane. Of the 111,743 ground triangles with an area w is wrong by more than 1 unit (1 cm) in 3,329, by more than 0.01 in 4,502. Nobody was found who reads w.

**Traps.** The direction is **not of length 1**. Its length is the sine of the angle at the first corner: the makers divided the two sides by their lengths and multiplied them, but did not divide again. Bring it to length 1 before use. It points upwards, that is to negative y (but for 5 slivers in rooms 470, 997 and 999, and 6 triangles that stand upright, in rooms 3, 34 and 417). In 22 ground triangles the row named is a corner, not a direction. 106 triangles have no area.

**Places** (at +c): u32 count, u32 0, then 12 bytes each. They follow directly behind the corners, and the file ends with them.

| offset | type | name | meaning |
|---|---|---|---|
| 0, 2, 4 | s16 x 3 | place | x, y, z in the room, in whole units |
| 6 | s16 | turn_x | 1000 = a full turn. Bit 8000: there is no such place |
| 8 | s16 | turn_y | |
| a | s16 | turn_z | |

The place in the list is the number: n = door n, n + 250 (decimal) = the point at which one comes to stand before it, others belong to the scripts. 33,732 of 40,213 entries are empty: 0 0 0 8000 0 0.

## RBAD: marks and doors of a room

Loaded by `Room_Load`; without the right tag it is thrown away. `Room_Load` turns +c into an address. Read by `Doors_Update` (003872f0), `Camera_StepRoomValues` (0027a520), `Room_Update`, `Party_LoadAhead`, `Cmd4c_RoomValues` (002d5250). The curves for colour and fog are **not** in it; they are motions of the room (piece 4). Their names and their time: see [light.md](../light.md), "By the hour".

| offset | type | name | meaning |
|---|---|---|---|
| 0 | 4 letters | tag | `RBAD` |
| 6 | u16 | version | 2 (52 files) or 3; not read |
| 8 | u32 | door_count | |
| c | u32 | doors | place of the doors: 80, or 0 if there are none |
| 10 | u64 | door_bits | 0 in the file; script command 4c writes a number here |
| 22 | u8 | place_count | not read. Only in rooms 996 (2) and 997 (4) |
| 23 | u8 | third_count | not read. 2 in rooms 501, 524 and 998 |
| 24 | u32 | standing_places | not read. Place of that list |
| 28 | u32 | third_list | not read. Place of that list |
| 30 | u8 | room_bits | bit 0: fog and colour behind everything go by the clock of the room's own motion, not by the hour. Bit 1: the same for the colour of the room. Bit 2: the same for the glow. Bit 3: fights are likely, so the fight data of the whole party is loaded ahead, not only that of the first |
| 80 | 28 bytes x door_count | doors | |

Door:

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u64 x 4 | conditions | values of four conditions |
| 20 | u8 x 4 | condition_kinds | their kinds, as in the scripts; bit 80 turns one round. Kind 0 with value 0 always holds; The kinds: [story-scripts.md](../story-scripts.md), "Conditions". Doors use only 0, 1, 3, 7 and d (hex). |
| 24 | u16 | room | bits 0-9 the room behind, 0 = none; bits 10-15 the entry one comes in by |
| 26 | u8 | door_number | bits 0-5; belongs to the number on the floor |
| 27 | u8 | script_number | script of kind 3 that runs instead of the usual way through, 0 = none |

**Trap:** records with the same number must stay side by side and in their order. The first one whose four conditions hold counts.

The two unread lists: standing places of 38 bytes (u64 x 4 conditions, u8 x 4 kinds, u32 number, f x 3 place, f turn in radians), and records of 8 bytes with an unknown meaning (0 0 / 1 0 1 0 2 0 0 0).

## RTA: shapes for hitting and bumping

Found by `Shapes_TakeFile` (001b8120) or `Shapes_UseFile` (001b81c0), prepared by `Shapes_Connect` (001b8020), tested by `Shapes_HitBall` (001b6990) and `Shapes_HitShapes` (001b7780), walked by `TouchShapes_Next` (0030f3e0). Places count from the data, that is from 10 bytes behind the start of the piece.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u8 | version | 2; not read |
| 1 | u8 | file_bits | bit 0: a bit map may follow, see below. Bit 7 is set in memory: places are addresses now |
| 2 | u16 | bone_count | |
| 4 | u32 | shape_count | not read |
| 8 | u32 | bone_names | place of the names: always 30 + 20 x bone_count |
| c | u32 | shapes | place of the shapes, on the next multiple of 10 behind the names |
| 10 | f x 4 | box_low | smallest corner of the box around the whole thing, 1. Not read. 3.4e38 when there is nothing |
| 20 | f x 4 | box_high | largest corner, 1. Not read. It is not the box of the shapes: 1,143 files without any shape have one too, and 6 files with shapes have the empty box (3.4e38, -3.4e38) |
| 30 | 20 bytes x bone_count | bones | |

Bone:

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | first_child | place of the first child, 0 = none. The children lie side by side |
| 4 | u32 | scene_node | 0; becomes the node of the model with this name |
| 8 | u8 | own_kinds | what its shapes are for, one bit each |
| 9 | u8 | branch_kinds | own_kinds or-ed with those of all below |
| a | u8 | bone_bits | bit 5 = last child of its parent |
| b | u8 | group | 0, 1, 2, 9 or a; 9 only in creature 1083, bones M01a to M19a. `Body_ReadShape` takes only bones with 0; no other reader was found |
| c | s16 | name_number | always its own number |
| e | s16 | first_shape | number of its first shape, -1 = none |
| 10 | f x 4 | enclosing_ball | middle and radius of a ball round everything here and below |

Kinds: 4 and 8 strike, 10 outline for walking (part `MoveAtr`), 20 body in a fight, 40 area of the map (`MapPos` and a number, rooms), 80 part of the room that fades when it stands before the camera. 1 and 2 are on every root and on about a third of the other bones; no reader asks for them.

Name, 14 bytes: f that nobody reads (0, 0.68 or 2.85), then 16 letters (Shift-JIS). A name of 16 letters has no 0 at its end.

Shape, 20 bytes:

| offset | type | name | meaning |
|---|---|---|---|
| 0 | f x 3 | size | box: half its sides. Ball: the radius, the same number in all three |
| c | u8 | shape_bits | bits 0-3: 0 box, 1 ball. Bit 4 = switched off. Bit 5 = last shape of its bone |
| e | u8 | shape_number | every number from 0 to shape_count - 1 comes once, not always in order. Not read |
| f | u8 | | 80 always. Not read |
| 10 | f x 3 | middle | from the bone |
| 1c | f | radius | ball: the radius. Box: 1 |

A few files have one shape that no bone names.

**Bit map.** With bit 0 of +1 the box is missing, and +1c is the place of a map of what stands in the way (0 = none). It lies behind the piece, so the size in the head does not count it. Rooms 135, 388, 538, 997, 999 and file 1791 have one. **No code reads it.** Head of 20 bytes: +8, +c u32 how many cells along x and z; +10, +14 f x and z of the first corner; +18, +1c f size of a cell (30.0, decimal). Then one bit per cell, row by row along x, lowest bit first. 1 = something is there.

**Traps.** The node is looked for by name after every loading, also when the file is shared by several figures. The table of bones has room for 4-byte addresses only. If one of the kinds asked for is in a branch but not in a bone's own kinds, the children of this bone are left out when it has shapes itself.

## Places of the maps

File 206, part 8, entries 1, 3, 5 (town, world, floors). `MapPlaces_First` 004149d0, `MapPlaces_Count` 00414900. u32 count (126, 204, 164), then `MapPlace` records of 10 bytes. The first record is empty.

| at | type | name |
|---|---|---|
| 0 | u16 | place_number |
| 2, 4 | s16 | map_x, map_y |
| 6 | u16 | near_radius |
| 8 | s16 | room_turn, degrees |
| a | u8 | place_sort |
| b | u8 | region_number |
| c | s8 | floor |
| d | u8 | has_arrow |
| e | u16 | goal_number |

`place_sort`: 1 a spot, 2 a region, 3 a place that is always named, 4 to 6 goals; many have 0. `goal_number`: for spots the number of their flag, for goals the number the saved goal is compared with. `region_number`: for sort 2, flag 5dc + this number = the name is known.

