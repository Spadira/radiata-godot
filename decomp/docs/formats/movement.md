# Movement and the values of figures

Numbers, sizes and words: [README](README.md). Reader: `tools/formats/movement.py`.

28,247 different motions (decimal), 87,149 with copies: in persons, rooms and bundles.

## FAS: a motion

Used for all that moves by a plan: figures, faces, cameras of scenes, doors, lamps, fog, particles. Loaded by `Motion_ReadHeader` (0022aaf0), or `Motion_UseData` (0022b990) when no curves are needed yet; played by `Motion_Apply` / `Motion_SetValues` (002203f0). What each kind of track sets, the rules before and after the keys and the way of reckoning between two keys are in [motions.md](../motions.md). Here: the bytes.

Two pieces: `FAS` with the nodes, tracks and keys, then `HFAS`, the table of contents. **All places are counted from the first byte of the piece head of `FAS`**, so the first node is at 10.

### HFAS (offsets from its data, 10 behind its tag)

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | node_count | |
| 4 | u32 | track_count | of all nodes together |
| 8 | u32 | version | 9. The game refuses everything else |
| c | float | length | in 1/60 s |
| 10 | u8 | applied_in_full | 1: with the rules before and after the keys. 0: the quick way |
| 11 | u8 | file_mark | 1: a second figure reads the file again instead of sharing the tracks |
| 12-1f | | | 0 |
| 20 | u32 x node_count | node_places | place of each node |
| behind | | unused | the tool made room for track_count places, filled up to 10. What is not needed for nodes is left-over memory: any values |

**Version 8** (52 different files: piece 4 of the room files 284, 301, 540-544, 675-694, 887, 947, that is room = file - 206, and pieces of person 156, file 1362, which the index does not list and the game therefore cannot load): the list of places stands at 10 at once, bytes 10-1f of version 9 are missing. Nodes and tracks are the same. The list has room for node_count places only, filled up to 10, not for track_count. The game refuses them (`Motion_ReadHeader` answers 0), so by the code these rooms have no motion. A port has to refuse them too if it wants to be the same; it can read them without trouble if it does not.

### Node, 20 bytes, its tracks right behind it

| offset | type | name | meaning |
|---|---|---|---|
| 0 | 16 letters | node_name | object that is moved; zeros behind the name |
| 10 | u32 | node_marks | see below |
| 14 | s16 | track_count | |
| 16 | u16 | unused | any value |
| 18 | s32 | name_sum | sum of the letters as signed bytes (right in every file) |
| 1c | u32 | unused | an address in the memory of the maker's tool |

The nodes follow each other without a gap in the order of node_places, and the last ends where `FAS` ends.

Marks. The game looks only at 10. The others say what the tracks are; in all motions of version 9 they agree with them:

| bit | set when the node has a track with value (+3 of the track) |
|---|---|
| 1 | 0 or 3, place |
| 2 | 1 or 4, turn |
| 4 | 6, roll |
| 8 | 2 or 5, size |
| 10 | (not from the values) its tracks are played only when somebody asks for them one by one |
| 40 | 8, what it hangs on |
| 80 | a, a number for the program |
| 100 | the object is a mesh, as it seems from the values: always with values b-f, 16-1b and 6e-71, never with those of cameras, lamps, particles and hair |
| 400 | e0, colour of the room |
| 800 | e2, e4 or e5, fog |
| 1000 | 10, angle of view |
| 2000 | 11 or 12, strength or colour of a lamp |
| 4000 | 16, face change |

### Track

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u8 | rule_before | 0-5, before the first key (6 is only set by the game) |
| 1 | u8 | rule_after | 0-5, behind the last key |
| 2 | u8 | axis | 0 x, 1 y, 2 z, for kinds that move only one |
| 3 | u8 | value_kind | which value of the object |
| 4 | s16 | track_kind | what is set, and which form the keys have |
| 6 | s16 | key_count | at least 1 in every file |
| 8 | s32 | track_bytes | distance to the next track: head, extra row and keys, filled up to 10 |
| c | u8 | only_at_start | 1: set once |
| d | u8 | key_target | 1: names instead of keys. 2: belongs to a picture or modifier of the mesh |
| e | u16 | | 0 |

An **extra row** of 10 bytes comes before the keys in these cases:

| when | content |
|---|---|
| key_target 2, kind 30-36 | u32 first mark, u32 second mark of the moving picture |
| key_target 2, kind 62-64 | u32 number of the face shape |
| key_target 2, kind 76-78 | u32, u32 the two marks of the picture, u32 number of the palette blend |
| key_target not 2, value f0 or more | u32 number of the collision shape |

Kinds 65-75 have **no** extra row, although their key_target is 2. Kind 68 has key_target 0 in 825 of 1,094 tracks (decimal, different motions); such a tint finds nothing to colour.

### Keys

| form | bytes | content | kinds (decimal) |
|---|---|---|---|
| number | 8 | float time, float value | 10 12 14 17 20 23 28 31 34 36 40 42 43 45 46 48 49 54 56 57 59 60 62 63 65 66 71 73 74 76 77 80 83 85 87 89 91 93; 97-105 odd; 115-127 odd; 133; 139-147 odd; 155; 159-175 odd; 179 183 187; 189-203 odd; 215 221 223 227 231 237 239 243 245 247 249 250 252 253 255 256 258 259; 261-303 odd; 310-330 even |
| vector | 10 | float x y z, float time | 1 8 37 38 51 52 68 69 95; 107-113 odd; 129 131 135 137; 149-153 odd; 157 177 181 185; 205-213 odd; 217 219 225 229 233 235 241 305 307 332 334 |
| vector+ | 30 | float x y z, float time; float x y z slope in, 1.0; float x y z slope out, 1.0 | 0 2 7 9 39 53 70 79 82 96; 108-114 even; 130 132 136 138; 150-154 even; 158 178 182 186; 206-214 even; 218 220 226 230 234 236 242 306 308 333 335 |
| turn | 20 | float time, 0, 0, 0; quaternion x y z w | 4 |
| turn+ | 20 | float time, slope in, slope out, 0; quaternion | 3 5 |
| turn++ | 30 | float time, 0, 0, 0; quaternion; second quaternion | 6 |
| turn8 | 8 | s16 x y z, s16 time | 309 |
| turn12 | c | s24 x y z, s24 time | 336 (none on the disc) |
| name | 10 | 16 letters, one only, without a time | 25 27 |
| time and name | 14 | float time, 16 letters | 26 |
| number+ | 10 | float time, value, slope in, slope out | all others up to 331. **84 is missing in the game's list**: a motion with it is refused. None on the disc |

The fourth number of the slopes is always 1.0 and has no effect. Kind 27 is on no motion of the disc. By the code its key is 18 bytes (hex): the 16 letters, then two words, which become the values at the times 0 and 1. `turn8` has times in whole 1/60 s and no w: w = sqrt(1 - x² - y² - z²).

### Traps

* **Keys are not always in order.** 1,720 tracks in 368 different motions hold *three* lists of keys one behind the other, each from the start to the end (as if the tool had joined the lists for x, y and z). key_count is the number of all. The lists are not copies: some times differ. The game looks from the last pair it found, so it stays in the first list as long as the time runs forward and stays below the last time of that list. Do not sort the keys and do not search them by halving. In 113 other tracks the last key lies a little before the one ahead of it (.. 150, 149): the length is last minus first, so the key before the last one is hardly ever reached.
* The head does not say where the file ends. Behind `HFAS` there may be the remains of an older, longer motion (103 different files). Follow `next`, do not search for `HFAS` by its letters.
* A motion can be empty: 0 nodes. 25 different ones (decimal) are, and 19 of them have a length all the same (494 to 1310, all in file 2261).
* The length is not the time of the last key. In 12,383 different motions (decimal) a key lies behind the length, in 499 all keys end before it. Do not work out one from the other.
* Behind the 0 of a name used as a key old letters can follow (39 tracks). Compare only up to the 0.
* Tracks and nodes lie at multiples of 10 of the file. The game reads keys where they lie; the file must stay in memory as long as the motion.
* If a node is not found in the scene, its tracks are left out but keep their places in the list, except for values from e0 on.

## RCAD: values of a figure

First thing in the figure's file (part 0 of a person). Kept at +70 of the actor by `Actor_SetFigureValues` (0028b600). It is no chain: the piece begins with its own small head. The game changes values in it (script command 31, `Cmd31_FigureValues` 002d0e30; `Head_TurnNeck`; in fights +10), so each figure that is loaded needs a copy of its own; copies of an actor share it.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | 4 letters | | `RCAD` |
| 4 | u16 | version | 4 (also 3 and 2, see below). **The game does not look at it** |
| 6 | u16 | words | length of the whole in words of 4 bytes |
| 8 | bits | step_flags | 0-2: unknown, 1, 2, 4, 5 or 6 in the files, nobody was found to read them. 3: heights count from the ground of the room. 4: has footsteps |
| 9 | bits | head_flags | 4: head turns, 5: throws body shadows, 6: kind of turning, 7: has a face |
| a | bits16 | eye_neck_flags | 0: eyes move. 1-3: how many neck parts share the turn. 4: they turn about z. 5: set in one figure, no reader known. 6-9: row in the table of throw values. a: set in 6 different ones, no reader known. b-d: kind of footstep. e: no footsteps |
| c | float | turn_speed | radians in 1/60 s |
| 10 | float | walk_max_angle | he does not walk while more than this is left to turn |
| 14 | u32 | face_offset | place of the face data from the start of the piece, 9c; 0 = none, then the piece ends at 9c |
| 18 | 3 x 18 bytes | talk_cameras | camera of the talk picture for its three kinds: float x y z place, float x y z turn |
| 60 | bits | body_flags | [walking.md](../walking.md) |
| 64 | float x 7 | neck_shares | share of each neck part |
| 80 84 88 | float | head_min_pitch, head_max_pitch, head_max_side | radians |
| 8c | float | unknown | command 31 can write it, nobody reads it. 0 |
| 90 | s16 | unknown | 0, nobody reads it |
| 92 | s16 x 5 | talk_distances | how near; smallest and largest difference in height; x and z of the spot in his own axes |

**Face data**, at face_offset. All places in it are counted **from the start of the face data**. Read by `Face_FindShapes` (002b0160), `Face_Update` (002afd20), `Face_StepBlink` (002afaf0), `Face_StepMouth` (002af6b0).

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u16 | least_pause | shortest time between two blinks, 1/60 s. 0 = never |
| 2 | u16 | random_pause | up to this much more |
| 4 | s32 | expression_count | 16 (decimal) nearly always, up to 26 |
| 8 | u32 x count | expression_places | place of each expression |

An expression: 4 bytes, then 4 bytes for each shape.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | bits | | 4: blinks. 5: the mouth moves when he talks. 0-3 and 6: unknown, nobody reads them |
| 1 | u8 | lid_closing | how far the lids close in a blink, percent |
| 2 | u8 | | 0 |
| 3 | u8 | shape_count | |
| 4 | shape_count x (u8 shape, u8 strength, u16 0) | | face shape 1 to 15 and its strength in percent. Shape n is the one with the number n - 1 in the mesh `MorphObject` |

A number of an expression that is too large counts as 0.

**Older forms.** Version 3 (3 different): one ends at 9c; the others have old face data: u16 least pause, u16, u16, u16, then a byte of bits for each of 16 expressions. Version 2 (one, person 156, whom the game cannot load, see [packs.md](packs.md)): +c place of the camera (3 floats), +18 turn_speed, +1c walk_max_angle, +20 face_offset, +44 body_flags, +48 neck_shares, +64 head angles, +74 the talk distances from the word at +90 of version 4 on. The game reads both as if they were version 4 and gets nonsense for what lies elsewhere. What keeps it from doing harm was not looked into (a figure without face shapes is passed over by `Face_Update`). A port should not build a face from them: +4 of old face data is no count.
