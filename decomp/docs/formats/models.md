# Model files

Numbers, sizes and words: [README](README.md). Reader: `tools/formats/models.py`.

Rooms (piece 3), figures, things and effects. A model file is a chain of pieces with letters; the last one, `FSS`, is the tree of all its nodes. A file is known by the letters of its first piece, whatever that is. **All are one format:**

| first piece | different files (decimal) | with copies |
|---|---|---|
| FPS | 1468 | 3758 |
| RMAC | 435 | 606 |
| TGIL | 148 | 148 |
| LCTP | 105 | 496 |
| DNAL | 72 | 72 |
| NDNC | 24 | 60 |
| XBDC | 12 | 64 |
| PCDC | 6 | 29 |
| PSFD, WCDC | 1 each | 1 each |
| FSS | 1 | 2 |

100 units = 1 m, y points down, angles are radians unless said otherwise. Turns are quaternions x y z w, stored the inverse way. Without the size of the parent (bits 6-8 of +14 all 0): the product parent x place x turn is made as usual, then its three columns are made length 1 and multiplied by the node's own size without its sign (a negative size does not mirror here). The shift stays as it is, so the place of the child is still moved outwards by the size of the parent.

**Matrix of a node** (column vectors, the shift in the fourth number of each row). The turn gives the rows (1 - 2(yy + zz), 2(xy + wz), 2(xz - wy)), (2(xy - wz), 1 - 2(xx + zz), 2(yz + wx)), (2(xz + wy), 2(yz - wx), 1 - 2(xx + yy)): the usual formula with x, y, z negated. Node = parent x place x turn x size, so size comes first. The mesh itself gets in addition x own_place x own_turn x own_size; children start from the matrix without these three.

Most letters are words backwards: `RMAC` = CAMR, `TGIL` = LIGT, `LCTP` = PTCL, `DNAL` = LAND.

| Loader | what it does |
|---|---|
| `Scene_Build` 0023a480 | makes every object of the file, called for rooms and for models |
| `Scene_PlaceObject` 002328a0 | place, turn, size, parent of a node |
| `Particles_Create` 00234340 | LCTP |
| `Hair_SetData` 00231f70 | NDNC |
| `Skin_ReadData` 00209470, `FaceChange_SetData` 001eed90, `ReflectionA_SetData` 00218720, `ScrollTexture_SetData` 0026bc80, `Tint_SetData` 002198b0 | IDOM, by kind of node |
| `Chunks_Rewind` 00230320, `Chunks_Next` 002301d0 | walk over the pieces of a mesh |
| `Mesh_MakePictureMotions` 0020a680 | sliding pictures, films and palettes of a mesh |
| `PictureStrip_Setup` 0026a4e0, `Particles_SetPicture` 002024a0 | FISA, FISP |

The file is put at an address that can be divided by 80. All data for the graphics unit are used where they lie: the game does not copy meshes, it writes a few numbers into the file (see Traps).

## 1. The chain

| offset | type | name | meaning |
|---|---|---|---|
| 0 | char x 4 | tag | what it is |
| 4 | u32 | bytes | length without this head |
| 8 | u32 | back | distance to the piece before, 0 = this is the first |
| c | u32 | next | distance to the next piece, 0 = the last. Always bytes + 10, except for pictures inside a mesh, where the last has 0 too |

The last piece is always `FSS`, the scene tree, and the file ends with it. The order of the others is the order of the nodes. **No piece says by itself what it belongs to**: only the nodes of the tree point at them.
A reader starts with `FSS`, then goes through the nodes.

| piece | used by node kind | how many on the disc (different files, decimal) | what |
|---|---|---|---|
| FPS | 1, 8 | 39021 | mesh |
| IDOM | 40 to 47 | 7901 | something that changes the mesh of the parent node |
| LCTP | a | 2571 | particles |
| RMAC | 3 | 1910 | camera |
| TGIL | 2 | 1452 | lamp |
| DNAL | 5 | 1404 | grid of heights |
| NDNC | 17 | 684 | hair, cloth |
| XBDC | 1e | 391 | box that keeps hair inside |
| PCDC | 18 | 185 | capsule that keeps hair out |
| LPDC | 1a | 18 | endless plane for hair |
| PLDC | 20 | 14 | rectangle for hair |
| LFVW | 12 | 14 | disc that bends the picture behind it (ripple or twist) |
| LFLB | 13 | 10 | rectangle that makes the picture behind it wavy |
| PLCO | 1f | 12 | rectangle that hides what is behind it |
| PSFD | c | 5 | ball particles bounce off |
| WWDC | 1d | 4 | even wind for hair |
| WCDC | 1b | 4 | wind in a tube |
| FNEL | 16 | 3 | lens flare |
| PRGL | 7 | 2 | group of versions for near and far |
| FSS | - | 2273 | scene tree |

## 2. FSS: the scene tree

From +10 on it is a row of parts. Each begins with a word that says its kind; there is no length. Kind 1 ends the row, then zeros to the next 10. On the disc the order is always 2, 4, a, (6), (9), (7, b), 3, 1.

| kind | bytes after the word | what |
|---|---|---|
| 1 | 0 | end |
| 2 | 8 | +0 u8 bit 0: nodes have names; the three bytes behind it are left over; +4 u32 number of nodes |
| 3 | all nodes | the nodes one after the other, each with its own length |
| 4 | 20 | head of the tree, below |
| 5 | 4 + 10 x n | number n, then n names of 10 letters: nodes of another model that parents below 0 mean (-1 = the first). Not on the disc |
| 6 | 100 | 20 sub-pictures of 8 bytes: u32 node of the camera, u8 size (picture is 40 << n wide), u8 0 camera / 1 mirror, u16 0 |
| 7 | 4 | size of the copy of the screen: 0 as the screen, 1 = 200 x 200, 2 = 200 x 100 |
| 8 | 14 | soft glow, below. Not on the disc |
| 9 | 14 | bright glow, below |
| a | 4 | 1 = further shadow bodies hang on the first one |
| b | 4 | 1 = the copy of the screen is made after layer 4, else after layer 7 |

**Head of the tree (kind 4)**

| offset | type | name | meaning |
|---|---|---|---|
| 0-b | float x 3 | room_colour | light from everywhere, red green blue, 1 = full |
| c | u8 | fog_on | 1 = fog |
| d | u8 | fog_far_value | fog value at the far distance, ff = clear, 0 = only fog |
| e | u8 | fog_near_value | the same at the near distance |
| f | u8 | - | unused, left over |
| 10 | u32 | fog_colour | red in the lowest byte, then green, blue |
| 14 | s32 | fog_near | distance where the fog begins |
| 18 | s32 | fog_far | distance where it is full |
| 1c | u8 | format | must be b. With anything else Scene_Build stops and answers 0 |
| 1d | u8 | says_what_it_takes | 1 = the node says what it takes over from its parent; 0 = it takes over the size in any case |

**30 files have format a** (284, 301, 540-544, 675-694, 887, 947, piece 3; 1362:1_0). The game never builds them. (File numbers, decimal; 1362 is a person.) In them a node has no word +8c, so the name lies at 8c.

**Glow (kinds 8 and 9)**

| offset | type | name | meaning |
|---|---|---|---|
| 0 | float | strength | bright: strength of the glow; soft: share of the blurred copies |
| 4 | float | smaller_weight | extra weight of the smaller copies |
| 8 | u32 | colour | bright: taken off the picture first; soft: tint, 80 = unchanged |
| c | u8 | level | how many smaller copies, 1-4 (soft 1-5) |
| d | u8 | in_16_bits | 1 = work pictures in 16 bits |
| f | u8 | switched_on | 1 = on |
| 10 | u8 | only_marked | 1 = only places marked in the picture's opacity |

**A node**

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u16 | entry_bytes | length of the entry = name_place + 10 + 4 x child_count |
| 2 | u16 | name_place | from here to the name: 90, or c0 with shadow fields |
| 4 | s32 | parent_node | number of the parent, always smaller than its own. The root has 0 here, its own number, and nobody reads it: a reader that takes it as it stands makes the root its own child. Below 0 = a node of another model (part 5 of the tree), not on the disc |
| 8 | u32 | mesh_place | place of its piece, counted from the start of the file. Nodes without a piece of their own have a number too: it must not be used (see below) |
| c | u16 | child_count | number of children |
| e | u8 | node_family | 0 and 2: has a piece; 1: plain carrier or group; 3: root |
| f | u8 | node_kind | see the list of pieces; 0 root, 4 group, 6 target of a camera, 9 bone, floor, event or point |
| 10 | u32 | lamp_bits | mesh: a lamp counts if the two share a bit |
| 14 | u32 | taken_from_parent | bits 6-8 together: size, bit 9: opacity. Others are not tested |
| 18 | u32 | shares_mesh_of | number of an earlier node whose mesh it shows too, 0 = none |
| 1c | u32 | node_marks | see below |
| 20 | float | opacity | only with mark 8 |
| 24-33 | float x 4 | turn | turn |
| 34-3f | float x 3 | place | place |
| 40 | float | place_w | 1 |
| 44-4f | float x 3 | size | size; the root has 0 = not set |
| 50 | float | size_w | 1 |
| 54-63 | float x 4 | own_turn | further turn, for its own mesh only, children do not get it |
| 64-6f | float x 3 | own_place | further shift for its own mesh only |
| 70 | float | own_place_w | 1 |
| 74-7f | float x 3 | own_size | further size for its own mesh only |
| 80 | float | own_size_w | 1 |
| 84 | s32 | name_sum | sum of the letters of the name, as signed bytes, up to the first 0 |
| 88 | u32 | sub_pictures | 0 or 1 = only in the usual picture. Bit 0 on: there, and also in each sub-picture whose bit is on (bit k = sub-picture k). Bit 0 off and not 0: NOT in the usual picture, only in the sub-pictures named (value 2: 10 nodes of the disc) |
| 8c | u32 | entry_marks | bit 0: gets the view of Model_SetView even when not all do, and goes into the last layer. Other bits are not looked at (one node has left-over bits) |

At `name_place`: the name, 10 bytes, cp932, filled with 0. Then one u32 for each child, its number. A child can stand there twice (the CHILD is a node of kind 4, two times of kind 7, in 149 files; its parents are of kinds 0, 1, 4 and 9); the parents in the entries are the safe way to the tree.

**Which nodes have a piece**: family 0 and 2, but not kinds 6 and 9, and not kinds 1 and 8 when `shares_mesh_of` is not 0. Also kind 7 (family 1). In every file each piece is used by exactly these nodes, none is left over. Kinds the code knows but no file of the disc has: b rectangle that particles bounce off, d gusty push, e steady push, f braking air, 10 attracting mass, 11 wind tube (all for particles), 14 projected picture, 15 place with a vector, 19 ball for hair, 1c wind from a point for hair, 21 light from two sides.

| mark (+1c) | meaning |
|---|---|
| 1 | seen only from its front: left out while its z axis points away from the camera (see "Traps with nodes" below) |
| 2 | stays with the camera: x and z of its place are set to those of the camera in every round, y stays its own, and it does not turn with it. No mesh and no particles of the disc have it |
| 4 | no fog |
| 8 | the opacity +20 counts, but only as a switch: below 0.5 the mesh is hidden (asked in every round: own opacity, times that of the parent and so on upwards as long as bit 9 of +14 is set. Only in the moment in which a motion or a script sets the opacity its own counts twice, until the next update of the mesh), from 0.5 on it is drawn in full. Half see-through comes only from the mesh's own colour (+560, +570) and the material |
| 10, 20, 40 | turns to the camera about x, y, z |
| 80 | floor shadow, or shadow body with 4000; the entry has the shadow fields |
| 100 | no effect in the game: it only counts while the after-image is switched off (37f130 = 0), and then gives its dots the top alpha bit. It is always on in the game (Engine_Init gets the sizes 7, 8). Rooms and figures are given the bit right after building by Model_SetAlphaMark(model, 0): every mesh gets it, also one with mark 2000, and floor shadows (type 110, 111) lose it; only shadow bodies keep what the node says. Script command 2c can take it off a figure |
| 200 | pictures are not repeated at their border |
| 400 | drawn only on marked dots |
| 800 | with mark 1: fades where it is seen from the edge (formula under "Traps with nodes"). With or without mark 1: the mesh writes depth even while it is mixed (+210 not 0), as with +3d of the mesh head. 42 meshes of the disc have 800 without 1 |
| 1000 | glows |
| 2000 | particles: leaves its dots unmarked while the after-image is on (one node of the disc, P_HitL in file 2314 decimal). For a mesh it has no effect, because Model_SetAlphaMark sets the bit again after building; no mesh of the disc has the mark |
| 4000 | shadow as a body |
| 8000 | only together with mark 1: z axis AND zero point of the parent (its matrix +90) decide whether it is seen from the front, not its own; without a parent its own |

**Shadow fields**, 30 bytes at 90 (format a: at 8c), only with mark 80:

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u8 | only_marked_pixels | floor shadow: 1 = falls only on dots that are marked |
| 1 | u8 | uses_lamp_strength | 1 = strength of the lamp counts |
| 2 | u8 | most_lamps | with how many lamps it throws a shadow at most |
| 3 | u8 | plane_kind | 0 the plane below, 1 level at the height of the figure, 2 from the height of the ground at three points |
| 4 | u8 | weakens_with_height | 1 = weaker the higher the figure is |
| 5-7 | u8 x 3 | body_colour | colour of a shadow body, red green blue |
| 8 | float | radius_factor | how much larger its ball is than that of the mesh |
| c-1b | float x 4 | plane | plane: normal and distance |
| 1c | float | plane_lift | how far above the ground it is laid |
| 20 | float | side_distance | plane kind 2: distance of the third point to the side |
| 24 | float | start_height | plane kind 2: height of the second point above the figure's place |
| 28 | float | darkness_percent | how dark |
| 2c | float | weakening | how fast it gets weaker with the height |

Traps with nodes:
* In 23 nodes (19 different files, for example the boxes `DummyBox` of room 275 and some meshes; 14 times the place, 9 times the size) the place or size is not a number (NaN). Catch it before it spreads to children and bounding boxes.
* A lamp or camera with a target does not have a quaternion at +24: the first number is the roll round the line of sight, the other three mean nothing. Do not bring it to length 1.
* Two nodes have the shadow fields although only mark 4000 is set, not 80. `name_place` says whether they are there.
* The turn of 75 nodes is not of length 1: 0, 0, 0, 0.707, three times 0, 0, 0, 0 (3419:5, 3425:34, 1814:37). Both mean no turn. Whoever brings turns to length 1 must catch the zero ones.
* Seen from the front (mark 1): c = cosine between the z axis of the matrix of the mesh (+90, WITH own_turn, own_place and own_size) and the direction from the eye to the zero point of that matrix. c above 0 = not drawn. With mark 800 the opacity of its own colour is -c / 0.25, at most 1, so it fades over the last 14.5 degrees; below 1 it is mixed (`+210` = 2) and goes to the layer for that.
* Turned to the camera (marks 10, 20, 40), worked out in every round: the own turn is taken apart into angles; x becomes minus the x angle of the camera (10), y the y angle of the camera (20), z minus its z angle (40), the others stay. Then half a turn is added to y. It is the turn of the CAMERA, not the direction to its place: all such things stand parallel to the picture. The result is the turn relative to the parent; the turn of the parent is not taken off. On the disc 20 is always among the marks.

## 3. FPS: a mesh

At +10 of the piece lies the head. **All places in a mesh are counted from the head**, not from the piece. One mesh (file 2410, head at 1ce90, node `yuka01`) has a material with the TME bit and picture 0, but `picture_count` 0: the picture asked for does not exist. Take it as a mesh without a picture instead of reading past the list.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | solid_part | place of the first solid piece: 60, 0 = none |
| 4 | u32 | clear_part | place of the first see-through piece, 0 = none; 60 if there is no solid part. Not 0 = the whole mesh is drawn in a layer for see-through things, its solid pieces too |
| 8 | u32 | pictures | place of the first entry of a picture, 0 = none |
| c-17 | float x 3 | middle | middle of the ball round it |
| 18 | float | radius | radius of that ball |
| 1c-27 | float x 3 | lowest_corner | smallest x y z |
| 28-33 | float x 3 | highest_corner | largest x y z |
| 34 | u32 | piece_count | pieces of both parts together |
| 38 | u32 | materials | place of the list of materials, 0 = none |
| 3c | u8 | layer_kind | chooses the layer only when clear_part is not 0 (and +54 bit 0 is off). Layer: 2 gives 1, 3 gives 3, 4 gives 6, 5 gives 8, 6 gives b, all others (0 too) give 2. 0 also = solid pieces are drawn before see-through ones, and the see-through ones in the REVERSE order of the file; else the order of the file |
| 3d | u8 | writes_depth | not 0 = writes depth even when blended |
| 3e | u8 | lit | 1 = room colour and lamps count; 0 = no room colour and no usual lamps: the light is 1, only the object's own colour counts, plus lamps of the second way (+3b of the lamp, per corner), which still reach it (all such materials of the disc have light_kind 0). Fog does not ask for it: an unlit mesh is fogged like any other, unless its node has mark 4 |
| 3f | u8 | exact_cut | 1 = triangles at the border of the picture are cut, 0 = left out |
| 40 | u32 | picture_count | number of entries of pictures |
| 44 | u32 | picture_scrolls | place of the list of sliding pictures, 0 = none |
| 48 | u32 | picture_strips | place of the list of films, 0 = none |
| 4c | u32 | palette_blends | place of the list of palette changes, 0 = none |
| 50 | u32 | wanted_pictures | bits: which sub-pictures it shows |
| 54 | u16 | surface_flags | 1 shows the copy of the screen, 2 a projected picture may fall on it, 4 its texture places can be shifted |
| 56 | u8 | extra_layer_count | largest number of extra codes (+2c) in one piece, whatever they do |

The rest up to 60 is 0. From 60 on: all pieces one after the other, solid ones first (in 4 meshes the see-through ones come first: `clear_part` is 60 and `solid_part` a later piece); then 14 bytes of 0 (a piece of length 0 = end); then the lists; then the entries of the pictures, each at a multiple of 10.
787 meshes have no piece at all, only the end. In 748 of them the box is turned inside out (smallest corner 1e10, largest -1e10) with radius and middle 0; in 21 the box is all 0 too; 18 have a box, middle and ball of real size (for example files 259 and 737, piece 3). So ask `piece_count` = 0, not the box, and leave them out of any reckoning with boxes.

**A piece of a mesh** is a packet for vector unit 1, sent as it lies there. It begins with an UNPACK command, 7 rows of four 16-bit numbers to row 0:

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | unpack_head | VIF 6d078000 |
| 4 | u16 | piece_bytes | length of the piece, a multiple of 10; 0 = end |
| 6 | u16 | first_corner_row | 15 + strip_count |
| 8 | u16 | strip_count | number of strips |
| a | u16 | strip_lengths_row | 15 |
| c-11 | s16 x 3 | middle | middle of the piece, for sorting |
| 12 | s16 | radius | about the largest distance of a corner from there; no reader is known |
| 14 | u16 | piece_flags | 1 a material follows at 40; 4 particles may come from it; 8 the material before is sent again |
| 16 | u16 | corner_count | number of corners |
| 18 | u16 | places_start | byte in the piece where the places of the corners begin |
| 1a | u16 | normals_start | the same for the normals |
| 1c | u16 | texture_places_start | the same for texture places, 0 = none |
| 1e | u16 | colours_start | the same for the colours |
| 20 | u16 | strip_lengths_start | the same for the lengths of the strips |
| 22 | u16 | strip_length_bytes | strip_count again |
| 24-2b | u16 x 4 | extra_rows | row where the numbers of each extra code lie, 0 = it has none |
| 2c-33 | u16 x 4 | extra_codes | extra work of the vector program, 0 ends the list |

+34 to +3f are 0. Then:

1. With flag 1 the **material** at 40, f0 bytes: three empty words, UNPACK `6c0e8007` (14 rows of four words to row 7), the rows. Every mesh begins with a material; it holds until the next one.
2. VIF commands until `piece_bytes` is used up. Every UNPACK is followed by its data, filled up to 4 bytes (with left-over bytes, not 0):

| command | data |
|---|---|
| UNPACK V1-8 to row 15, unsigned | length of each strip; their sum is corner_count |
| STCYCL 0104 | from here on each element goes four rows further |
| UNPACK to first_corner_row + 0 | normals: V3-32 or V4-32 floats, V3-16 or V4-16 (1000 = 1) |
| UNPACK V2-16 to + 1 | texture places, 1000 = 1. Always with the mask bit (command 75): the third and fourth number come from the row, 1000 each. The mask 50505050 and the row 1000, 1000, 1000, 1000 come from the GAME, not from the file: every vector program is loaded by a chain that sets both. A reader begins each mesh with these values. A piece that changes them for its colours or normals sets them back |
| UNPACK to + 2, unsigned | colours: V4-8 red green blue opacity, or V1-8 one number for several channels. 80 = 1 |
| UNPACK to + 3 | places: V3-32 or V4-32 floats, V3-16 or V4-16 (10 = 1). With extra code 2 the fourth number is the row of the bone |
| UNPACK to first_corner_row + 4 x corner_count and up | numbers of the extra codes |
| STMASK, STROW | before a V1-8 colour or normal: a mask of 2 bits per channel (0 = from the data, 1 = from the row) and the four numbers of the row |
| STCYCL 0101, empty words | end |

A normal can also come as V1-8 with mask 55: then all corners have the normal in the row, and the bytes mean nothing.

**Strips.** The corners of all strips stand one after the other. Each strip is an ordinary strip of triangles.

**Extra codes** that occur, and their numbers (V4-32 rows):

| code | what | numbers |
|---|---|---|
| 2 | one bone for each corner | none, row in the fourth number of the place |
| 4 | two bones for each corner | {row, weight, row, weight} for each corner |
| 6, 8 | 6: normals are whole numbers; 8: normals and places are whole numbers | none |
| c | shells | {step, how many, 0, 0}, {change of red, green, blue, opacity} |
| e | shaking shells | {step, how many, shake, start of the random numbers (0 = go on)}, {change of colour as above} |
| 10, 12 | second layer; 12 with texture places of its own | 12: V2-16 for each corner, 1000 = 1 |
| 14, 16, 1a, 1c | mirror ball, first or second layer | none |
| 28 | copy of the screen | {shift u, shift v, share of the normal, 0}, {size u, size v, 0, 0} |
| 2c | edge opacity | {opacity, 0, 0, added towards the edge} |
| 30, 32 | shift of the texture places, first or second layer | {0 or 1: which of the mesh's two shifts} |

Row of a bone = 290 + 4 x number of the bone in the skin. What the codes calculate: [vu1-meshes.md](../vu1-meshes.md), section 8.

**The material**, counted from 40 of the piece: A material without a picture has `picture_number` 0, which can also be a real number. Whether it has one says bit 4 (TME) of the PRIM field in `strip_tag`.

| offset | type | name | meaning |
|---|---|---|---|
| c | u32 | unpack | VIF 6c0e8007 |
| 10-1f | u32 x 4 | register_tag | GIF tag for the registers |
| 20 | u32 | blend_register | ALPHA_1: how the first layer is blended |
| 24 | u32 | light_kind | 0 to 3 |
| 28 | u32 | blend_register_number | 42 |
| 2c | u32 | no_depth_write | 1 = writes no depth |
| 30-37 | u32 x 2 | palette_load | TEX0_1 that only loads the palette (written before the picture's own TEX0_1); the game writes it whole. The number at +38 is 6 in every file, so it is not register 16 (TEX2_1) |
| 38 | u32 | palette_load_number | number of that register |
| 3c | u32 | light_power | light kinds 2, 3: how often it is squared |
| 40-47 | u32 x 2 | picture_register | TEX0_1, the game fills in the address |
| 48 | u32 | picture_register_number | number of that register. +4c is left over |
| 50-5b | float x 3 | shine | factors: light from everywhere, lamps, inside the power |
| 5c | u32 | own_material_number | 0 in the file; the game writes 1, 2, 3 ... here |
| 60-6f | u32 x 4 | strip_tag | GIF tag of the strips |
| 70-7f | u32 x 4 | fan_tag | GIF tag of cut triangles |
| 80 | u32 | drawn_sides | 0 = front only, 1 = both, 2 = both, but front only while the whole mesh is blended (`+210` not 0). 2 stands in 2,867 of 41,122 materials |
| 84 | u32 | has_second_layer | 1 = there is a second layer |
| 88 | u32 | picture_number | number of the picture (picture_number of an entry) |
| 8c | u32 | palette_number | which palette of the **same** picture, 0 = the first 16 colours. Counts only with 4 bits a dot; the game writes it to the CSA field of TEX0_1. With 8 bits it means nothing |
| 90 | u32 | second_blend_register | the same for the second layer |
| 94 | float | relief_height | height of the relief |
| 98 | u32 | second_blend_register_number | 42 |
| 9c | u32 | second_no_depth_write | the same for the second layer |
| a0-ab | u32 x 3 | second_palette_load | register and number |
| b0-bb | u32 x 3 | second_picture_register | register and number. +bc is left over |
| c0-cf | u32 x 4 | second_strip_tag | GIF tag |
| d0-df | u32 x 4 | second_fan_tag | GIF tag |
| e0 | u32 | projected_layer_wanted | 1 = a projected picture is still to be drawn |
| e4 | u32 | extra_layer_wanted | 1 = an extra layer is still to be drawn |
| e8 | u32 | second_picture_number | picture of the second layer |
| ec | u32 | second_palette_number | the same for the second layer |

**List of materials**: u32 how many, then for each the place / 10. A mesh without pictures has no list although it has materials (1,831 meshes), and a few lists leave materials out: do not use it to find them, walk over the pieces.

**Sliding pictures** (`picture_scrolls`): u32 how many, then 30 bytes each. The file has no speed for them: they are moved by the tracks 30 to 32 of a motion, in texels ([motions.md](../motions.md)), and copied by `PictureScroll_Build` 26a920. **Films** (`picture_strips`): u32 how many, then 10 bytes each. **Palette changes** (`palette_blends`): u32 how many, then entries of different length.

| list | offset | type | meaning |
|---|---|---|---|
| sliding | 8 | u32 | number of the picture |
| | c | s32 x 4 | rectangle that is copied: x y width height |
| | 1c | s32 x 2 | where to: x y |
| | 24 | u32 | 0 shifted and wrapped, 1 one copy, 2 shift from the way of the camera |
| | 28 | u32 | number by which a motion finds it |
| | 2c | float | factor for way 2 |
| film | 8 | u32 | number of the picture |
| | c | u32 | number by which it is found, 3e8 = eyes |
| palette | 8 | u32 | number by which it is found |
| | c | float | share of the goals at first |
| | 10 | s16 | number of the picture |
| | 12 | s16 | n = colours of the palette |
| | 14 | s16 | m = colours that change |
| | 16 | s16 | number by which a motion finds it |
| | 18 | u32 | place of the colours, counted from this entry |
| | 1c | u32 | length of this entry |
| | at +18 | | n x 4 floats plain colours, m x 4 floats goals, m x u8 numbers of the colours that change |
| all three | 0 | u32 x 2 | the two keys of the picture, as in the picture itself (`file_key`, `piece_key`). Not read by the game |

**Entries of pictures**: 30 bytes each, a chain. In a mesh `file_key` and `piece_key` are filled in only for kind 1; with kinds 0 and 4 they are 0, and the keys stand in the head of the picture. In particles they are always the keys of the picture.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | next_entry | place of the next entry, counted from the head of the mesh, 0 = last |
| 4 | s16 | entry_kind | 0 the picture follows at +30; 1 it lies in another file, found by the two numbers below; 4 it lies elsewhere in this file, at +28 |
| 6 | s16 | picture_number | number the materials use. The numbers have gaps |
| 8 | u32 | file_key | first number a picture is known by |
| c | u32 | piece_key | second number |
| 28 | s32 | picture_data | kind 4: distance from this entry to the HEAD of the picture (10 behind its tag). On the disc always below 0 (24,600 entries): the picture stands earlier in the file, often in another piece |

## 4. Pictures

A picture is a small chain of pieces (`FIS`, `FISA`, `FISP`) with heads as in section 1: [pictures.md](pictures.md).
Trap: the distance back in the head of `FISP` is wrong in every file (it leaves out the palette and its tags). Nobody reads it.

## 5. IDOM: what changes a mesh

The kind of the **node** says what is in it. The node hangs under the mesh it changes. All places are counted from +10 of the piece. The pieces of the data are the pieces of the mesh, in the same order.

**Kind 40, bones**

Matrix of a bone for a corner = inverse of the mesh's world matrix x world matrix of the bone's node x rest matrix; the result is in the space of the mesh. The world matrix of the mesh is then applied as for any mesh. The inverse is made for turn and shift only, so it is right only when the mesh has size 1.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | piece_count | as in the mesh |
| 4 | u32 | bone_count | n |
| 8 | u32 | first_piece | place of the first piece |
| c | u8 | has_matrix_buffers | 0: the main processor bends the corners (up to four bones); 1: the vector unit, one bone for each corner (code 2); 2: the vector unit, two bones (code 4) |
| 10 | u32 x n | bone_nodes | number of the node of each bone |
| 10+4n | float x c x n | rest_matrices | from the mesh into the bone, column after column: x y z of the first column, ... , shift |

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u16 | entry_bytes | length of this piece |
| 2 | u16 | corner_count | c, as in the mesh |
| 4 | u16 | weight_count | w = c + all further bones |
| 6 | u8 | one_bone_each | 1 = no corner has a second bone |
| 7 | u8 | - | unused, left over |
| 8 | u32 | bone_numbers_place | counted from here |
| c | u32 | weights_place | counted from here |
| 10 | u8 x c | further_bones | for each corner: bones after the first, 0 to 3 |
| at | 8 u8 x w | bone_numbers | for each corner the first bone as (number + 4) x 4, then the further ones as plain numbers |
| at | c float x w | weights | in the same order; 1 together for each corner |

**Kind 41, a changed face**

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | face_number | number a motion finds it by |
| 4 | u32 | piece_count | as in the mesh |
| 8 | u32 | changing_count | pieces that change |
| c | u32 | first_piece | place of the first list: 20 + the bits in whole rows of 10, one row for each 128 (decimal) pieces, so 30, or 40 with more than 128 (decimal) pieces. The same with kinds 42, 44 and 45 below |
| 10 | u8 | face_marks | unknown: always 1, no reader found |
| 14 | float | strength | percent at first |
| 18 | float | least_strength | smallest percent |
| 1c | float | most_strength | largest percent |
| 20 | bits | piece_bits | one bit for each piece, lowest first, in words: 1 = it changes |

Then for each piece that changes: u32 corners k, u32 number of the piece (not read), u32 length with this head (10 + 20 x k), u32 0, then k x 20 bytes: way of the place (3 floats), 0, way of the normal (3 floats), u32 number of the corner. The ways are for **1 percent**: multiply by the strength. The strength is held between least_strength and most_strength. The normal is made length 1 again after each face; after bones on the main processor it is not.

**Kinds 42 mirror, 44 shift of the texture places, 45 tint**

| kind | head | bits at | list of a piece |
|---|---|---|---|
| 42 | u32 pieces, u32 pieces that change, u32 first list, u32 1 = axes exchanged | 10 | {u8 corner, u8 key} |
| 44 | u16 pieces, u16 pieces that change, u32 first list, float x 2 speed of the shift, float factor (way 2), u32 way (2 = from the camera's mirror; on the disc always 1), 0, 0 | 20 | u8 corner |
| 45 | u16 pieces, u16 pieces that change, u32 first list, float x 4 factors red green blue opacity, 0, 0 | 20 | u8 corner |

Each list: u32 corners k, u32 number of the piece (not read), u32 length with this head, u32 0, then the bytes, filled up to 10. Key of kind 42: corners with the same key belong to one patch, inside it the texture place must not jump from one side of the picture to the other.
Kinds 43 (other mirror), 46 (water as a grid) and 47 (waves) exist in the code, not on the disc.

## 6. LCTP: particles

250 bytes of numbers from +10 on, then the numbers of nodes or a program, zeros, and the picture. `Particles_Create` (00234340) hands out the numbers. What they do: [particles.md](../particles.md). `_pm` = whole width of the random part, half of it to each side.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | s32 | death_node | node of the source that is called at each death |
| 4 | s32 | carrier_node | with +31: the source whose carrier is shared |
| 8 | s32 | follow_node | node of the source that is called at each birth |
| c | s32 | timed_node | source called again and again |
| 10 | s32 | mesh_node | shape b: the mesh |
| 14 | u32 | picture | place of the entry of the picture, 0 = none |
| 18 | s32 | most_particles | how many can live at once |
| 1c | u8 | pieces_each | 1 + pieces of the tail |
| 1d | u8 | drawing_kind | 0 points, 1 line, 2 lines, 3 pictures, 4 streaks, 5 bends the screen, 6 leaves |
| 1e | u8 | store_kind | what they do, 0 to 6 |
| 1f | u8 | head_start_kind | head start at birth: 0 none, 1 moved on along the way, 2 tail laid from a point ahead |
| 20 | float | margin | room round the box of the test for being seen; for lines and streaks also HALF the width of the band |
| 24 | float | stretch | length of the tail, 1 = as flown |
| 28 | s32 | special_number | with store kind 6 |
| 2c | u8 | stays_with_camera | 1 = sets bit 4 of the drawing marks of the source: stays with the camera. 0 on the disc |
| 2d | u8 | tail_colour_kind | 1, 3: each piece has a colour of its own; 2, 3: the tail gets weaker |
| 2e | u8 | in_light | the light of the room counts |
| 2f | u8 | blend_kind | way of blending for what has no picture (points, lines, kind 5): place in the table Gs_BlendModes 329220, 0 = solid. With a picture (kinds 3, 4, 6) the blending of its layers (`FISP` +c, +70) counts instead |
| 31 | u8 | shares_carrier | 1 = no store and carrier of its own |
| 32 | s16 | picture_number | which layout of the `FISP` |
| 34 | float | tail_fade | how much weaker each piece of the tail is |
| 38-47 | float x 4 | tail_colour | with +2d = 1 or 3: piece k (from 1) of n = +1c has tail_colour + k x (tail_colour_end - tail_colour) / n, so the last one does not quite reach the end |
| 48-57 | float x 4 | tail_colour_end |  |
| 58 | float | light_share |  |
| 5c | u32 | lamp_bits | for which lamps it counts |
| 60 | float | head_start | time in 1/60 s (kind 1) or distance (kind 2) |
| 64 | float | tail_far | with +1d5 = 2 |
| 68 | u8 | end_kind | 0 seconds, 1 distance, 2 invisible, 3 rounds, 4 depth, 5 hit |
| 69 | u8 | takes_pushers | the list at 250 names bodies that push (nodes of kinds d to 11) |
| 6a | u8 | takes_walls | the list at 250 names bodies they bounce off (kinds b, c) |
| 6b | u8 | carrier_follows | 1 = the carrier follows the source |
| 6c | u8 | thinned_far | far away fewer are drawn, from +9c on |
| 6d | u8 | rests_unseen | stands still while unseen, once +a0 seconds are over |
| 6e | u8 | layer | drawing layer when blended |
| 6f | u8 | at_death |  |
| 70 | u8 | death_count |  |
| 71-74 | u8 x 4 | death_gives | place, speed, acceleration, colour |
| 75 | u8 | birth_shape | where they are born, 0 to b |
| 76 | u8 | circles |  |
| 77 | u8 | angle_kind | 1 = +c4 counts |
| 78 | u8 | at_birth |  |
| 79 | u8 | birth_count |  |
| 7a-80 | u8 x 7 | birth_gives | place, speed, acceleration, colour, circle, its speed, its acceleration |
| 81 | u8 | timed |  |
| 82 | u8 | timed_count |  |
| 83-86 | u8 x 4 | timed_gives | as death_gives |
| 87 | u8 | moved_on | 1 = all new ones are moved by +8c times the way of 1/60 s |
| 88 | u8 | along_way | 1 = the new ones are spread along the way the source has moved since the last picture |
| 8c | float | moved_on_time | see +87 |
| 90 | float | timed_every | seconds |
| 94 | float | timed_speed | speed |
| 98 | float | end_number | number for the end |
| 9c | float | thinning_distance | distance from which on fewer are drawn |
| a0 | float | unseen_time | see +6d, seconds |
| a4 | float | rate | new ones a second |
| a8 | float | evenness | 100 = no chance in it |
| ac-b7 | float x 3 | shape_sides | half sides; cone: angle, -, height |
| b8 | float | shape_number | towards the middle (cone: towards its axis), or how thick the skin is |
| bc-c3 | float x 2 | angles | two angles |
| c4-cb | float x 2 | angles_pm | random part |
| cc-d7 | float x 3 | radii |  |
| d8-e3 | float x 3 | radii_pm |  |
| e4 | float | off_mesh | distance from the mesh |
| e8 | u8 | radii_kind | 1 = +d8 counts |
| e9 | u8 | speed_kind | 0 to 7 |
| ea | u8 | angle_speed_kind | 1 = +118 counts |
| eb | u8 | radii_speed_kind | 1 = +12c counts |
| ec-f7 | float x 3 | speed | cone: two angles at ec and f4, speed at f0 with fc |
| f8-103 | float x 3 | speed_pm | cone: two angles at ec and f4, speed at f0 with fc |
| 104-10f | float x 3 | speed_from_middle | speed kinds 3, 4, 5, 7 |
| 110-117 | float x 2 | angle_speed |  |
| 118-11f | float x 2 | angle_speed_pm |  |
| 120-12b | float x 3 | radii_speed |  |
| 12c-137 | float x 3 | radii_speed_pm |  |
| 138 | float | own_speed_share | share of the speed of the source |
| 13c | u8 | speed_as_room | 1 = in the axes of the room |
| 13d | u8 | takes_own_speed | 1 = adds the share +138 of the speed of the source |
| 13e | u8 | stands_still | 1 = the particle itself stands still, its speed only goes to the tail and to those that follow |
| 13f | u8 | acceleration_as_room | 1 = in the axes of the room |
| 140 | u8 | acceleration_kind | 0 fixed, 1 random, 2 share of the speed |
| 141 | u8 | angle_acceleration_kind | 1 = +168 counts |
| 142 | u8 | radii_acceleration_kind | 1 = +17c counts |
| 143 | u8 | colour_kind | 0 fixed, 1 random, 2 by the distance |
| 144-14f | float x 3 | acceleration |  |
| 150-15b | float x 3 | acceleration_pm |  |
| 15c | float | acceleration_share | share of the speed, acceleration kind 2 |
| 160-167 | float x 2 | angle_acceleration |  |
| 168-16f | float x 2 | angle_acceleration_pm |  |
| 170-17b | float x 3 | radii_acceleration |  |
| 17c-187 | float x 3 | radii_acceleration_pm |  |
| 188-197 | float x 4 | colour | up to 255 |
| 198-1a7 | float x 4 | colour_pm | random part |
| 1a8 | u8 | turn_kind | 1 = there is a random part |
| 1a9 | u8 | turn_speed_kind | 1 = there is a random part |
| 1aa | u8 | size_kind | random part: 0 no, 1 one for width and one for height, 2 the same for both |
| 1ab | u8 | size_speed_kind | the same for its speed |
| 1ac-1b3 | float x 2 | turn | value, random part |
| 1b4-1bb | float x 2 | turn_speed | value, random part |
| 1bc-1c3 | float x 2 | size | value, random part |
| 1c4-1cb | float x 2 | size_speed | value, random part |
| 1cc | u8 | fade_kind | change of colour: 0 fixed, 1 random, 2 by the distance |
| 1cd | u8 | fade_change_kind | growth: 0 a number, 1 a share |
| 1ce | u8 | version | must be 6 |
| 1cf | u8 | ends_itself | 1 = +208 and +20c count. 0 on the disc |
| 1d0 | u8 | dims_colour | weaker away from the middle: the colour |
| 1d1 | u8 | dims_opacity | weaker away from the middle: the opacity |
| 1d2 | u8 | dim_kind | 1 = squared |
| 1d3 | u8 | dims_by_angle | 1 = +214 counts |
| 1d4 | u8 | only_marked_pieces | shape b: only marked pieces of the mesh |
| 1d5 | u8 | tail_way | how the tail lies, 0 to 2 |
| 1d6 | u8 | screen_number_kind | 1 = the random part of +21c counts |
| 1d8-1e7 | float x 4 | fade | change of colour a second |
| 1e8-1f7 | float x 4 | fade_pm | random part |
| 1f8-207 | float x 4 | fade_change | change of that change |
| 208 | float | emits_for | seconds |
| 20c | float | gone_after | seconds |
| 210 | float | dim_number | distance at which half is left |
| 214-21b | float x 2 | dim_angles | inner and outer angle |
| 21c-223 | float x 2 | screen_number | drawing kind 5 |
| 224 | float | screen_stretch | drawing kind 5 |
| 228-22f | float x 2 | screen_shift | x y |
| 230-237 | float x 2 | leaf_first | drawing kind 6 |
| 238-23f | float x 2 | leaf_second | drawing kind 6 |
| 240 | u16 | command_count | number of commands, store kind 5 |
| 242 | s16 | body_count | number of nodes at +250 |
| 244 | u32 | commands_place | place of the commands |
| 248 | u8 | first_picture | picture it begins with |
| 249 | u8 | more_pictures | how many further ones there are to choose from at random |
| 24a | u8 | picture_step | how far apart these are |
| 24b | u8 | leaf_first_kind | drawing kind 6: 1 = the random part of `leaf_first` counts |
| 24c | u8 | leaf_second_kind | drawing kind 6: the same for `leaf_second` |

The entry of the picture has the form of section 3 and is counted from +10 of the piece. At 250: `body_count` numbers of nodes. Names that are not of the right kind are passed over. On the disc that is nearly always so: 52 of 54 lists hold only node 0, the root; real ones, balls, have files 2344 and 4062. In +0, +8 and +c node 0 also means none, even with the switch set. At `commands_place`: `command_count` x 14 bytes: u32 command (0 to 29), 4 floats. No piece has both. `version` is 6 in every file.
Of 2,571 pieces (decimal) 1,112 have the picture themselves, 796 lend one that lies elsewhere in the file (entry kind 4), 663 have none. A lent one also takes the `FISP` behind that picture. Zeros before the entry bring the picture to a multiple of 80 in the file.

## 7. The small pieces

All from +10 of the piece on.

**TGIL**, a lamp, 50 bytes: table in [light.md](../light.md). +24 and +28 follow from the angles at +18 and +1c; a port that changes the angles must work them out again. When both angles are equal +28 is infinite (83 lamps, 82 of them points, which have no cone). **DNAL**, a grid of heights:

| offset | type | name | meaning |
|---|---|---|---|
| 0 | s32 | cell_width | width of a cell along x |
| 4 | s32 | cell_depth | along z |
| 8 | s32 | columns | heights in a row |
| c | s32 | rows | rows |
| 10 | s32 | low_x | smallest x |
| 14 | s32 | low_z | smallest z |
| 18 | s32 | high_x | largest x |
| 1c | s32 | high_z | largest z |
| 20 | s16 x columns x rows | heights | row after row, 7fff = nothing there. Then zeros up to a multiple of 10 |

Cells are 50 (decimal) wide everywhere. columns = (high_x - low_x) / cell_width, rounded up, + 1; rows alike. The grid is the height of what is **seen**; the floor one walks on is `RLF2` ([rooms.md](rooms.md)). `GridGround_HeightAt` (001d8ec0) multiplies the height by the size of the node (y) and adds the height of the node. A corner without height takes the one beside it, in the order (0,0), (1,0), (0,1), (1,1), and one filled this way can fill the next.  29 rooms have no such grid: 5f, 14e, 14f, 150, 151, 152, 1d5 to 1e8, 2a9, 2e5, 3de; of these only 14e to 152 were found to be reached by doors. There `Room_SurfaceHeight` finds nothing, so nobody has steps, dust or prints. In the others grid and floor lie within 1 in 92 percent of the places, over 10 apart in 1 percent; only in 2b4 almost everywhere (99 percent by more than 3).

**RMAC**, a camera:

| offset | type | name | meaning |
|---|---|---|---|
| 0 | float | view_angle | angle of view, radians |
| 4 | u32 | target_node | node it looks at, 0 = none. Then its roll is the first number of the turn of the node |
| 8 | float | near | only with +14. 100 (decimal) in every file |
| c | float | far | only with +14. 16,700,000 (decimal) in every file |
| 10 | float | depth_share | share of the distance of the picture whose depth is noted, .5 as a rule |
| 14 | u32 | has_near_and_far | 1 = +8 and +c count; 0 in every file, so the lens in use keeps its own |
| 1c | float | - | unknown: 0 or 1; nobody reads it |

**PRGL**, versions for near and far: the children of the node are the versions.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | level_count | at most 7 |
| 4-23 | float x 8 | level_from | smallest size of each version; size = 280 / depth |
| 24-43 | float x 8 | level_to | largest size |

**NDNC**, hair and cloth. Head 18 bytes; with `has_switch_node` a u32 number of a node follows; then points, links and numbers of bodies without gaps.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | float | stiffness | stiffness |
| 4-f | float x 3 | push | steady push |
| 10 | s16 | point_count | points |
| 12 | s16 | link_count | links |
| 14 | s16 | body_count | bodies it is kept from |
| 16 | u8 | turns_after_push | 1 = ends turn after the push |
| 17 | u8 | has_switch_node | 1 = one more word follows at 18: node that switches it |

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | bone_index | node it is tied to |
| 4 | u32 | wall_index | node that is its own wall, 0 = none |
| 8 | float | weight | weight |
| c | float | radius | radius |
| 10 | float | motion_pull | pull to the turn the motion gives |
| 14 | float | air_brake | brake of the air: share of the speed lost in every round, whatever its length |
| 18 | float | turn_pull | pull to its normal turn |
| 1c | u8 | fixed | 1 = stands still |
| 1d | u8 | falls | 1 = has weight |
| 1e | u8 | braked | 1 = the air brakes it |
| 1f | u8 | pulled | 1 = turn_pull counts |
| 20 | u8 | stops_at_floor | 1 = the floor stops it |
| 21 | u8 | link_count | links that begin here |
| 22 | u8 | begins_normal | 1 = its bone begins each round from the normal turn |
| 23 | u8 | takes_push | 1 = the steady push counts |

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u32 | first_point | where it begins |
| 4 | u32 | other_point | where it ends |
| 8 | float | stiffness | stiffness |
| c | float | radius | radius |
| 10 | float | start_share | share by which it is shortened at its start, for hits |
| 14 | float | end_share | the same at its end |
| 18 | u8 | elastic | 1 = a spring, 0 = stiff |
| 19 | u8 | hits_bodies | 1 = capsules and balls push it out |
| 1a | u8 | long_form | 1 = the fields below exist. The game asks only the FIRST link and takes its answer for all; on the disc 1 everywhere |
| 1b | u8 | body_bits | bit 0: the body is shifted, bits 1-7: it is scaled |
| 1c-27 | float x 3 | body_shift | shift |
| 28-33 | float x 3 | body_size | size |

**Bodies and winds for hair, and the rest**

| piece | bytes | from +10 on |
|---|---|---|
| PCDC capsule | 10 | float radius, float length (from the place of the node along -y in its own axes; 0 = a ball), float speed_loss |
| LPDC plane | 10 | u32 4cf139d0 (mark of the newer form; without it nothing is set), float speed_loss |
| XBDC box | 20 | u32 4cf139d0, float x 3 half sides **x, z, y**, float speed_loss. Older form without the mark: the three half sides at once. All on the disc have the mark |
| PLDC rectangle | 10 | u32 4cf139d0, float speed_loss, float x 2 half sides |
| WCDC wind in a tube | 10 | float strength, random part, radius, reach |
| WWDC even wind | 10 | float strength, random part |
| PSFD ball for particles | 10 | float radius, float friction (share of the speed lost at each touch), float bounce (share given back) |
| PLCO rectangle that hides | 10 | float half width, half height, u8 1 = only seen from the front |

speed_loss = share of the speed a point loses when it touches the body; above 1 it bounces back.

Plane and rectangle face -y of their node, winds blow along -y of theirs. The half sides of the rectangle lie along x and z; a point is stopped only when it is inside with its whole radius. Even wind: push = strength + random part x (0 to 1), added, not taken half and half. Tube: that x reach x reach / (reach x reach + d x d), d = distance from the place of the node; 0 farther than radius from the axis. The tube has no ends, so it blows behind its node too.

**One round of hair** (`Hair_Update` 001bb940), t = seconds of this round, y down:

1. At t = 0 nothing at all. With the switch object hidden (+6c & 59 hex) every point sits at its bone. With stiffness 0.9999 or more too, but a speed is noted: (place - place before) / t. The "place before" is NOT renewed in this case. It is still that of the last round with physics, or of the building; only `Hair_Shift` moves it along. So after a walk of 300 units the noted speed is 300 / t, and when the physics takes over (a motion lowers the stiffness, or command `3b` sets 0.95 for a while) the free points are thrown by that whole way in the first round. A port should set the place before to the old place here.
2. If the motion has turned a bone since the end of the last round, that turn becomes the goal of its point (only with stiffness above 0 and motion_pull above 0).
3. Every bone gets back the turn it had at the end of the last round. Fixed points go to their bone. Free ones: place += speed x t x (1 - air_brake) + 980 (decimal) x t x t + push x t. Gravity has no 1/2.
4. Every wind, asked anew for each point: place += force x t / weight (weight 0 counts as 1).
5. The links, once, in the order of the points: stiff ones exactly to their length; springs by (length - rest length) x strength x t. Each end goes the way x weight of the OTHER end / sum of both weights, so the heavier one moves less. A fixed end stays and the other goes the whole way; with both weights 0 each goes half. The next link already uses the moved places.
6. With turns_after_push = 0 the bones are taken one after the other in the order of the points and links (only stiff links to a direct child): each is turned to its point and at once drawn, before the next one is looked at, to the normal turn by turn_pull x t and to the turn of the motion by stiffness x motion_pull x t (each at most 1). Both pulls take the shortest way (`Quat_Slerp`). Then the bone of every free point at which no link ends is moved to its point. Last all free points take the places their bones have now. So a point at which only springs end, or whose bone is no direct child of the bone where the link begins, goes back to its bone in the same round. The last bone of a strand has no link of its own: it keeps the turn it had when the physics began: that of the building, or that of the motion in the last round without physics (stiffness 0.9999 or more, or switch object hidden). While the physics runs the motion does not change it.
7. Out of the bodies (each link as a capsule), then the wall, then the floor. Depth = radius of the body + radius of the link - distance; w = where on the link it was hit, 0 at its start, 1 at its end. Both ends free: the start goes depth / 2 x (1 - w) outwards, the end depth / 2 x w, so the link comes out only bit by bit, over several rounds. Start fixed: the end goes depth / 2 / w (below w = 0.01: depth / 2 x 100). End fixed: see `HairLink_PushOut` in [original-bugs.md](../original-bugs.md). Each of the two ends gets HALF the speed_loss of the body, from the wall and the floor a point gets the whole. Wall and floor keep the point its own radius away. Floor: the ground is looked for from 50 (decimal) above the lowest spot of the point (y + radius); when it lies higher than that spot, y = ground - radius and the loss is 0.5. Only strands that were hit are turned to their points once more, without the pulls. With turns_after_push = 1 the whole step 6 comes here instead.
8. Speed = (place - place before) / t x (1 - losses of this round, at most 1.9; with turns_after_push = 1 there are no losses), and the turn of the bone is noted.

So push and wind add their whole number to the speed in every round, and air_brake takes its share in every round, whatever t is.

The numbers of bodies at the end of `NDNC` name the capsules and balls this hair may not enter. Without them none acts on it. The links in the file are not always in the order of their points (282 of 684 pieces; in 21 pieces the links of one point do not even stand together). A reader gathers for each point all links with its number as `first_point`, in the order of the file; that is also the order of step 5. The first table below is **LFVW**, the second **LFLB**.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u8 | twists | 0 ripple, 1 twist |
| 1 | u8 | points_round | points round the disc |
| 2 | u8 | rings | rings |
| 3 | u8 | over_everything | 1 = no depth test |
| 4 | u8 | blend_kind | number in the table 329220: 0 solid, 1 adds, 2 mixes, 3 subtracts; NOT as `layer_blends` of `FISP` |
| 8 | float | wave_strength | height of the waves; with twists = 1 it is an angle, degrees |
| c | float | wave_count | number of waves |
| 10 | float | wave_start | where they begin, 1 = one round |
| 14 | float | twist | fixed twist, degrees |
| 18 | float | radius_growth | growth of the drawn radius up to the edge; the picture inside is taken at the radius without it, so above 0 pushes the picture outwards |
| 1c | float | outer_strength | added to the strength up to the edge; with twists = 1 in degrees |
| 20 | float | inner_radius | above 0 = a ring |
| 24 | float | outer_radius | radius |
| 28-37 | float x 4 | inner_colour | red green blue opacity, 1 = full |
| 38-47 | float x 4 | outer_colour | the same at the edge |
| 48-4f | float x 2 | zoom | zoom across and down, only if both are above 0 |

| offset | type | name | meaning |
|---|---|---|---|
| 0 | u8 | cells_across | points of the net across |
| 1 | u8 | cells_down | points down |
| 2 | u8 | over_everything | 1 = no depth test |
| 3 | u8 | blend_kind | number in the table 329220: 0 solid, 1 adds, 2 mixes, 3 subtracts; NOT as `layer_blends` of `FISP` |
| 4 | float | wave_strength | used for both directions |
| 8 | float | wave_count | used for both directions |
| c | float | wave_start | used for both directions, 1 = one round |
| 1c-23 | float x 2 | half_sides | half width, half height |
| 24-33 | float x 4 | colour | red green blue opacity |
| 34-3b | float x 2 | zoom | as in LFVW |

**FNEL**, lens flare: +0 not read, +4 u32 colour, +8 float strength, +c u16 number of elements, +e u8 scene mark, +f u8 1 = does not brighten the picture. Sizes of the elements: length x D / 512 (D = distance to the picture plane, camera +278) x 0.9 across and x 0.9286 down gives points of the 576 x 416 picture. Turned by minus the roll of the camera (+280). Everything is added to the picture, without depth test. Brightening of the whole picture: opacity of the flare's colour = (cosine to the 16th power - 0.5) x visible share, so at most half (all decimal). Elements from +10 on, each begins with u32 kind, float place t on the line from the light to the point straight ahead of the camera at the sharp distance s (camera +244), float opacity. The line lies in the room and each element is projected from there, so t is not even on the screen: offset from the middle of the picture = (1 - t) x offset of the light x w / (w + t x (s - w)), w = depth of the light. t = 1 is the middle; t = 2 lies on the other side, but as far only when w = s:

| kind | bytes | from +c on |
|---|---|---|
| 0 disc | 28 | +c u32 middle_colour, +10 u32 inner_colour, +14 u32 band_colour, +18 u32 rim_colour, +1c float inner_radius, +20 float band_width, +24 float rim_width |
| 1 ring | 34 | +c u32 x 5 colours, +20 float hole_radius, +24 float x 4 widths |
| 2 polygon | 1c | +c u32 colour, +10 u32 corner_count, +14 float radius, +18 float rim_width |
| 3 rays | 38 | +c u32 second_colour, +10 u32 first_colour, +14 u32 ray_count, +18 u32 points_per_ray, +1c float least_length, +20 float most_length, +24 float extra_length, +28 float least_notch, +2c float most_notch, +30 float extra_radius, +34 float point_angle |

## 8. What is not in these files

No curves and no keys. Everything that moves by keys is in the motion files (FAS). Bones, lamps, cameras and faces are found from there by the name of the node or by a number.

## 9. Traps for a port

* **Places are counted from different points**: nodes from the start of the file; meshes and IDOM from +10 of the piece; bytes of a piece of a mesh from its own start; palette changes from their entry; kind 4 pictures from their entry to the picture's HEAD; pictures from their head; FISA from the first tag.
* `mesh_place` of a node without a piece points at the next piece. Look at family, kind and `shares_mesh_of` first.
* Pictures are shared: several entries, also of different meshes, mean the same picture. Load each once.
* A material holds until the next one, also from the solid into the clear part. The head's `clear_part` is a piece in the middle of the row, there is no end mark before it.
* A strip's turn (front or back) begins anew with each strip. `drawn_sides` decides whether it matters.
* Numbers the game writes into the loaded file: node numbers of the parent, of sharers and children become addresses; `own_material_number`; addresses in TEX0 (both words of a material), BITBLTBUF; fog bits in the GIF tags of the materials (`MeshData_SetFog` 00230760); kind 4 of a picture becomes 5 and its distance an address. So a file must not be read a second time after it was built.
* Left-over bytes that are not 0: byte f of the tree's head, three bytes of the tree's flags, fill bytes behind UNPACK data, in skins and palette changes, +7 of a skin's piece, d-f of a skin's head, the third word behind register numbers in a material, the last two words of a camera. Do not check them for 0.
* Files of format a must be refused (or their names read from 8c).
* The first bone number of a corner is (number + 4) x 4, the others are plain.
* Two forms of links in hair, and a word between head and points only if the head says so.

Unknown: byte 10 of a changed face (always 1). Parts and kinds that are not on the disc are known from the code only.
