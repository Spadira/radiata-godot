# How a picture is drawn

For people who put the game on another renderer. From the end of `World_Update` to the screen: who orders, who sends, in which order, and what one step
leaves behind for the next. Read from the code; settings called "sampled" come from 40 saved states of the running game. **Likely** = not proven.
Numbers are hexadecimal, sizes in bytes, words and pages too. Decimal are only: pixels, lines, bits, picture sizes such as 576 x 416, and numbers of pictures. `+60` = field of the object in question.

Not repeated here: what the sums of light are ([light.md](light.md)), lens and walls ([camera.md](camera.md)), particles ([particles.md](particles.md)),
figures ([actors.md](actors.md)), letters ([texts.md](texts.md)), arithmetic of the processor ([porting-guide.md](porting-guide.md) 8). The packets as
seen from outside, pixel colour, fog and glow in numbers: `radiata-godot/docs/bridge.md`. Shadows as drawing steps: [recomp-engine.md](recomp-engine.md), "Soft shadows of figures".

## 1. In one minute

1. The world is updated. Objects only change their fields.
2. `Renderer_Update` 1f15a0 throws out what is not seen. `Renderer_OrderAll` 1f3290 writes **one list of pointers**, already in drawing order.
3. One round later `Renderer_Frame` 1f4dd0 goes through that list: each object writes its packet and puts it into a queue. There is no other sorting.
4. Meshes, particles and effects go through VIF1 (one queue). Flat pictures and text go through another queue, which is held back until the first is finished.
5. The finished picture (576 x 416) is shrunk into the picture for the television. The new picture is begun by wiping.

## 2. One round (`MainLoop` 2b5320)

The full order of the calls, with the modules and the reset, is in [platform.md](platform.md), section 12.

| step | what |
|---|---|
| 1 | `Screen_Present` 1271a0: queue "copy the finished picture to the television's", then "wipe and begin the new one" |
| 2 | if asked for (+174 bit 4): room colour (room +1460) to the light list 37f260 +310, never below 0 |
| 3 | `Renderer_Frame` 1f4dd0: draws the list **ordered in the round before** |
| 4 | `UpdateAll` 139f60 on 37f240: the world, then culling, then a new list |
| 5 | in fights: wait on a timer, so that the next blank is missed (30 pictures) |
| 6 | free memory late (12b780), read the pads |
| 7 | `Screen_WaitPicture` 126a80: vertical blank |

**Delay:** list made in round N, drawn in N+1, copied to the television's picture at the start of N+2. The packets are written
at step 3, before the world moves on, so list and places belong together. The drawing itself then runs beside the update of N+1.

Step 4 goes through groups by `+c` of each object, small first (sorted by 13a190; seen in a saved state):
2 time, actors, effects, flat drawing; 3 `World_Update` and all scene objects; 4-5 hair and cloth, wind, cross-overs; 6 emitters; 7 particles; 8 lights, views; 9 camera links, projectors, trails of weapons; a `Renderer_Update`;
b modifiers of meshes; c films; d `RenderStep_Update` 26cbf0; e focus of the camera; 10 tests of the lens flare and 37f2b0, which changes its +14 between 0 and 1. Group d orders the picture and then waits (1f46b0, 12c5b0) until the *running* drawing is done.
Modifiers run after culling, so they skip what is not seen.

## 3. From all objects to one list

The renderer is 37f250 (table 151030 at +10, built by 1f5310; +0 to +f is the list of objects).

* **Culling** 1f3da0, 1f3ab0, 1f38b0: marks `+6c & 49` = out. `+6c & 400` = always in (effects, flat). Then the ball round the object against the view (its own view when it has one), then its turned box (`+40d0`), then hidden behind occluders (`+40d8`).
  Result: mark 10 = not in the picture, candidates at `+7c` (at most 800). The ball is tested against six planes: the four borders of the 576 x 416 picture, nearest and farthest distance; wholly outside one of them = out. `+66` = 1 when it touches the nearest or farthest plane or one of the four planes of the drawing area (2040 pixels, decimal, to each side of the middle). `+67` = 1 when its farthest point (depth of the middle + radius) reaches the begin of the fog.
* Objects with a view of their own (`+80`) are tested with their ball only, neither with the box nor against occluders. Occluders are only a saving of time; a port can leave them out.
* **Layer** `+60`, chosen each time by method 17 of the object. For meshes `Mesh_ChooseLayer` 20b060, for particles 202260:

| layer | sorted by distance | who (method or sampled) |
|---|---|---|
| 0 | no | solid meshes, shadows, flat shadows, cover 158230 (see 8) |
| 1 | no | sky (see-through data with +3c = 2); particles with +aec = 0 that also have +aee set (without +aee they go to layer 2 when they are blended, else to 0) |
| 2 | far to near | see-through meshes, particles with +aec = 2 (trails of weapons lie in 7; story command 37 can put them here) |
| 3 | far to near | see-through data with +3c = 3; particles with +aec = 3 |
| 4 | no | nobody found |
| 5 | far to near | most particles |
| 6 | no | see-through data with +3c = 4 |
| 7 | far to near | mark `+6c & 1000`: what glows |
| 8 | no | what reads the copy of the screen: warps 1bf8c0, coarse blocks 1579e0, data +54 bit 0 or +3c = 5, particles of kind 5, meshes with a picture layer of their own that is seen (+844, Mesh_ChooseLayerClipped 307f70), the mosaic of the blind (203b5a10) |
| 9 | no | lens flare 150540 |
| a | far to near | objects with a view of their own: black bars, large heads |
| b | no | flat pictures and text 157cf0; see-through data with +3c = 6 |
| c | no | cross-over 1578d0, zoom fade 155530, meshes and particles with a window of their own whose mark is set (20e bit 0; Model_SetView 311c40 sets it when the node's record +8c has bit 0) |

* Distance is `+84`, of the **object**, not of a triangle. Unsorted layers keep the order of the renderer's list.
* Order of that list: new objects go to the end, the nodes of a file in the order of the file. Only the shadows of figures are put in behind the last object of the room (+14bc of the room; shadow bodies before its cover, when there is one). So layer 0 is: room, shadows, figures.
* How a mesh gets its layer, first that fits: mark 1000 gives 7; `+59d` bit 4 gives a; data `+54` bit 0 gives 8; data with a see-through part (`+4` of the head not 0) gives the layer of `+3c`; kind of blending `+210` not 0 gives 2; everything else 0. (`+59d` bit 4 and all after it only while bit 3 is set)
* `+84` is the depth of the NEAREST point of the object's ball: depth of its middle along the direction of view minus the radius, not the straight distance to the camera. So a large see-through thing is drawn later than a small one at the same place. Example (decimal): middle 1200, radius 424 gives 776 and is drawn after middle 1000, radius 14, which gives 986. With mark 400 in `+6c` it is the third number of its place instead. The sort is a quicksort: with more than 10 (decimal) objects in a layer the order of equal depths is not fixed.
* 13 arrays lie on the scratchpad and have fixed sizes: 400, 180, 200, 100, c0, 200, 100, e0, f0, 20, 40, 80, 80 (table 328d90).

**Order inside a picture**, `Renderer_OrderPicture` 1f1830, with the switches as in all sampled states (`+40cc` = 1, `+40cd` = 0):

0, 1, 2, 3 -> after-image `+4478` -> 4, 5, 6 -> soft glow `+4470` -> wipe the alpha `+446c` -> 7 -> bright glow `+4474` -> copy of the screen `+4464` -> 8 -> marker `+4468`
-> lens blur `+447c` -> 9 -> a, b, c.

* The wipe comes only if a glow is on and wants marks (`+ae`). A soft glow with marks comes after layer 7, and only if 7 is not empty.
* With `+40cd` = 1 the copy, 8 and the marker come right after 4. With `+40cc` = 0 the after-image comes after 6. `+40cd` is switched on by piece b of the settings in a scene file (Scene_Build 23a480), `+40cc` is 1 since Screen_SetUsualFeedback 2b5a40. Neither other way was seen in a saved state.
* Consequence: the lens blur also blurs warps, but not flares, bars, heads or text.

**Two passes.** `+65` = 0: drawn through VIF1. `+65` = 1: drawn after *all* of pass 0, whatever the layer is. Pass 1 is flat drawing, some fades and jobs that read memory back.

**Sub-pictures** (mirrors, screens in a room; 37ef30 has a bit for each of 32). Right before the first object that uses one, the list gets: begin (1f0e30: takes memory,
square, 16-bit colour and depth), its own objects in the same layers but without screen effects, end (1f0cd0). None was in use in the sampled states.

## 4. Sending

| queue | channel | carries |
|---|---|---|
| 37f238 | 1, VIF1 | every packet of pass 0, in order |
| 37f1d0 | 2, straight to the GS | pass 1, copies for the television, single uploads |
| 37f230 | 0, VIF0 | programs and data of VU0 |
| 37f220 / 37f228 | 8 / 9, scratchpad | corners of meshes that are being changed |

37f238, 37f230, 37f220 and 37f228 are rings of 400 jobs (141300); when one is done, the interrupt starts the next. 37f1d0 has 400 entries of 10 bytes, by kind:
1 upload, 2 packet, 3 chain, 4 packet with a GIF tag, 5 fetch *music* from VU1, 6 a job for VIF1 that has to wait its turn here: a piece of graphics memory (depth or picture) is read back (DepthProbe).

* `BuildPackets` 1f48e0: per object method 21 (build), then method 4 (queue). When the view changes, that view's matrices and the fog colour are sent first.
* `SendSecond` 1f4740: stops channel 2, queues pass 1. The last object of pass 0 lets it run (`Object_Sent` 1f0170). The last object of pass 1 sets screen `+3e6a`: picture finished.
* Drawing runs while the next world is computed. So there are two of everything that changes: chains, corners (`+74`, `+78` of the modifier list), lists. A port that
  draws at once needs one, but must not free anything earlier: memory that may still be drawn from goes through the list 37f200 (12b780).

## 5. A mesh becomes a packet (`Mesh_Draw` 20cc20)

1. Light for this object (20c770), see light.md. The mode goes to `+fc` of the block: 0 = no lamp of the second way in the list, the usual light alone (or none, if the data have +3e = 0); 1 = the usual light and the second way; 2 = only the second way. The vector program only asks "0 or not": not 0 = lamps for every corner as well.
2. A block of 310 bytes at `+220`: matrix, lamps, colour, tests, fog switch, second light, start addresses in the program.
3. Pictures: `Mesh_LoadAllPictures` 20d0c0. Missing ones are uploaded **inside this object's own chain**.
4. Pieces: 20b3d0 puts solid pieces first, see-through ones behind (only if the layer is not 0 and data +3c = 0; else the order of the file). It works out the depth of the middle of each piece and means to sort the see-through ones far to near, but by a slip of the original compares a piece with itself: they are **never sorted** and come in the reverse order of the file. Never by triangle.
5. `Mesh_BuildPieceList` 20bb90 writes the chain: program if needed, uploads, bones, block, pieces by reference.

**Programs of VU1** (table 329280, loaded only when another one is needed):

| number | for |
|---|---|
| 0 | meshes wholly inside the drawing area: no test at the edge |
| 1, 2 | meshes that may touch the edge (`+66`): 2, the usual one, leaves out every triangle with a corner outside; 1, if data +3f is set, cuts it exactly |
| 3-9 | particles by kind (`+aed`) 0-6: points, thin lines (never used on the disc), bands, pictures, bands with a picture (streaks), bending, leaves |
| a | bodies of shadows |
| b, c, d | like 0, 1, 2, when the light list has `+3d7`: light from two opposite sides |

What they calculate, step by step: [vu1-meshes.md](vu1-meshes.md) (0 to 2, b to d), [vu1-particles.md](vu1-particles.md) (3 to a). `python tools/py/vu1.py N` lists a program.

**Matrices.** The camera sends (1b4a90) view, clip and screen matrices once per view; the object sends its world matrix. With bones their matrices go to VU1 at 290;
if something else changes the corners too, the processor does the bones instead (section 6). The scene file decides it, not the program: byte +c of the head of the bone data. Set = Scene_Build switches the bone modifier off (+d = 0), allows one copy of the corners and notes the bones at +638 of the mesh; then Mesh_RunModifiers only has the matrices made (Skin_BoneMatrices) and the drawing turns the corners. Clear = the modifier stays on and Mesh_RunModifiers runs Skin_Piece on the scratchpad with the others. A mirrored object says so by a sign at `+118` of its block (the block begins at +220 of the mesh).

**Clipping** works against a border of about the whole 4096 drawing area, not the edge of the picture. The scissor does the rest.

**Fog.** Only if the mesh wants it (`+59d` bit 2) *and* it is far enough (`+67`). Factor and colour come from the camera (`+548`, `+54c`, colour per view). Fog value of a corner = a + b / w, cut to 0 to 255 and to a whole number; 255 = clear, 0 = only fog colour. With n and f the distances where it begins and is full, N and F the values there: b = f n (N - F) / (f - n), a = N - b / n. n = near + share of `FogNear` x (far - near), f in the same way with `FogFar`. "Far enough" only saves work: nearer than n the value is cut to 255 anyway, and if N is below 255 every mesh counts as far enough. So a port can reckon it for every mesh that wants fog. It is on only when the scene file says so (fog_on), and off for nodes with mark 4. A view of its own has its own fog.

**State of a mesh**

| field | meaning |
|---|---|
| `+210` | kind of blending, table of ALPHA values 329220: number 0 none, 1 = 48 add, 2 = 44 mix, 3 = 42 subtract, 4 = 49, 5 = 46, 6 = 09, 7 = 06, 8 = 54, 9 = 58, a = 52 (values hexadecimal). 8, 9, a = mix, add, subtract by the alpha that is already in the picture |
| `+59c` | tests against the alpha of the picture (DATE, DATM) |
| `+59d` bit 1 | FBA: every pixel gets the top bit of alpha. Set for nearly all of a room |
| `+59d` bits 3, 4 | bit 3 = the layer has to be chosen anew (it is cleared when that is done); bit 4 = layer a, only looked at while bit 3 is set |
| `+498` | shift of the texture places of the mesh, across and down (from `+7d0`; moves the pupils of the eyes). Only with data `+54` bit 2 |
| data `+54` | bit 0 texture is the screen, bit 1 projected picture, bit 2 the two shifts of the texture places count: `+7d0`, and `+7d8` for corners marked for it (moved by motion kinds 255 to 260, decimal: rivers and ponds) |

Without FBA the opacity of the OBJECT is held at 0.993 at most while the after-image is on (37f130), before it is multiplied with that of the corner: a corner of 80 gives 7f, so the pixel stays "unmarked". A corner of ff still gives fd and marks.

**Textures.** Smoothed (linear) both when enlarged and when made smaller, no smaller versions (mip levels), repeated at the border. Held at the border instead with mark 200 of the node or when the texture is the copy of the screen. Pictures of 16 and 24 bits have opacity 80, but a quite black dot (0, 0, 0) has opacity 0 and is therefore not drawn (16 bits: only if its own alpha bit is 0); they are multiplied with the corner colour.

**Tests and depth writing.** Pixels with an opacity of 0 are thrown away and write neither colour nor depth; every other pixel, however faint, is drawn. A mesh writes no depth when `+210` is not 0, unless its data have `+3d` or it has mark 800 in `+6c`. A material can switch depth writing off by itself (`+2c`). A mesh with see-through pieces but `+210` = 0 does write depth, unless the material says no.

**Which blending counts.** A piece is see-through when its strip tag says so (bit 21, decimal, of the second word of strip_tag) or when `+210` is not 0. `+210` replaces ALPHA only in materials that were solid; see-through materials keep the ALPHA of the file. When `+210` goes back to 0 the solid ones become solid again. Setting the opacity of a mesh below 1 sets `+210` to 2 (mix), 1 or more sets it to 0.

**Depth** = a + b / distance, 24 bits. **Larger is nearer**, test "greater or equal". With n and f the nearest and farthest distance of the camera and Zn, Zf their depth values: a = (Zf f - Zn n) / (f - n), b = f n (Zn - Zf) / (f - n). Usual camera: Zn = efffff, Zf = 0, f = 16,770,000 (decimal), n = distance to the picture plane / 16 (decimal). The two portraits of a talk use f01000 to fbffff, so they always lie in front of the room.

## 6. What changes a mesh

A list at `+5a4` / `+5a8` of the mesh, base 1ec100, kind in `+f`, on in `+d`. `Mesh_RunModifiers` 1ec910 runs at most 15 (decimal) that are on (with 16 or more it gives up and none is run), **in the order of the list**, piece by piece on the scratchpad,
with VU0 program 1, and writes into the copy that is not being drawn.

| kind | what | table |
|---|---|---|
| 1 | bones | 151bc0 |
| 2 | face, shapes added up | 150db0 |
| 3, 4 | reflection: texture coordinates from the normals | 1523e0, 152420 |
| 5 | texture motion | 155350 |
| 6 | tint, per piece | 152570 |
| 7 | water, grid | 1553b0 |
| 8 | water, waves of the normals only, so light and reflection move and the surface stays flat; kind 7 moves the heights (a further row is missing after this one: kind 80, hexadecimal = trail of a weapon, table 1582c0) | 150df0 |

* Bones alone do not come here: their matrices go to VU1.
* So faces and other modifiers work on the corners at rest, and bones on VU1 come after them. Several faces add up one after the other in the order of the list, which is the order of the nodes in the file.
* Objects outside the picture are skipped. Their time runs on, their corners do not.
* Moving pictures are another list, `+79c`, worked through while pictures are loaded: strip of frames 155310, mixed palettes 1552f0, shifted picture 155330.
  The last one copies *inside* graphics memory: the texture there is no longer what the file holds.

## 7. Memory of the graphics chip

In pages of 800 words, measured for the usual mode. One saved state had other numbers (likely progressive scan), so read them from the screen object.

| page | what |
|---|---|
| 0-74 | depth, 24 bits. The unused top byte holds **pictures of the flat drawing** |
| 75 | picture for the television, view 0 |
| bb | the picture that is drawn, 32 bits |
| 130 | picture for the television, view 1 |
| 176 (`+3c78`) | picture memory for textures, 35000 words |
| 1e0 | 20 palettes of 100 words |
| 1e4 | small picture of the after-image, 128 x 256 pixels, 32 bits |
| 1f4 on | pictures and palettes of the flat drawing (37f1d8) |

**Textures of meshes** (37f290): `Cache_Get` 26c1c0 looks for file and piece. Not there: first gap that fits, else the ones longest unused are thrown out. Answer 0 = is there (only when the 7th argument is 0; with 1, as all screen effects call it, the address comes back also when it is there), 1 = no room,
else the address to upload to. Pictures that were loaded often but hardly used are thrown out first (score `+2c`).

* A mark protects what is in use. `Mesh_LoadAllPictures` ends with `Blocks_NewPicture` 20dd60, so **the protection ends after each mesh**, not after each picture.
  Two meshes of one picture can use the same address for different textures. Uploads and drawing have to stay in one order, or textures must be known by their name, not by address.
* Mark 2 is stronger: sub-pictures and the copy of the screen, until 26c180 takes it away.
* Room for the glows, the blur and the copy comes from the same memory and throws textures out.
* Keys that are no files: `4674404c` copy of the screen, `4c694067` glow, `48644066` blur, `52645067` cross-over, `4d6c5073` sub-picture, `54655873` own copy of a picture that is shifted, `50734074` second picture of the after-image. `52645067` is also the strip of the old picture in the zoom fade.

## 8. Screen effects

All of them draw rectangles in strips and set FRAME, ZBUF, XYOFFSET, SCISSOR and TEST back afterwards from `Screen_DrawWord` 1255a0. Other registers (ALPHA, TEXA, TEX1, CLAMP, PABE)
are *not* set back in general; each drawer sets what it needs.

| what | does | leaves |
|---|---|---|
| wipe (in `Screen_Present`) | colour 0, alpha 81, depth 0 always; colour and alpha are those of the last Screen_SetClearColour: 0 and 81 from Screen_Create and Game_Reset, the sky colour of the room with 80, the colour of a scene with 7f, 0 with 80 in the pause menu, the map and the settings | everything counts as marked |
| cover 158230, 313440 | in layer 0: alpha of the whole picture to 80, colour untouched | shadow counting is gone, everything drawn so far is marked |
| shadow bodies 22d770 | count in the alpha, then a dark rectangle where the top bit is set | alpha of the picture used up |
| after-image `+4478`, 207420 | old small picture, moved, enlarged, times a colour; plus all pixels with alpha **below 80**; the result is laid over the **marked** pixels | small picture for next time |
| soft glow `+4470`, 1e2780 | shrinks and mixes (ALPHA 44; only the bright glow adds). Off in all sampled states | takes picture memory, throws textures out |
| wipe the alpha `+446c`, 1e3e20 | alpha 0 everywhere | only layer 7 is marked after this |
| bright glow `+4474`, 1e0210 | first a colour is taken off (`+a8`, f0f0f0 at the start: only what is brighter glows), then halved from 256 down to 64, 32 or 16 (`+ac`), the small ones added (at level 1 none, at 2 one, at 3 two, at 4 four) and laid over the largest, which is itself added to the picture, so level 1 glows too, only without the wide blur. On in 39 of 40, but only what is marked | takes picture memory, throws textures out |
| copy `+4464`, 1c3080 | the picture so far, 512 x 512 at 16 bits (`+9d` = 1; 0 = as large as the screen, 2 = 512 x 256 at 32 bits, set by piece 7 of the settings of a scene file), **only when someone asked** this round (`+9c`) | mapping in 37ed40, 37ed50, texture in 37ed60 |
| warps 1c4ab0 | triangles that show the copy at another place | normal depth test again (1c49e0) |
| lens blur `+447c`, 1cd740 | small pictures by depth; the depth is read as a palette number | |

* **One copy for all of layer 8.** Two warps one over the other do not see each other. The copy lacks flares, bars and text.
* **What a warp bends:** each corner is drawn at the bent place and carries the piece of the picture that lies at its unbent place. So a radius that grows pushes the picture outwards.
* Ripple 1c12d0 in numbers: n rings, k = 1 to n, step = (outer - inner radius) / (n - 1), share = k / n. Picture taken at r = inner + k x step; drawn at r + growth x share + (strength + outer strength x (k - 1) / (n - 1)) x sin(start + 2 pi x waves x share), turned by twist x share. Colour and opacity go from inside to outside with the same share. Without a width it is a disc: a fan from the middle to ring 1. With a width the hole has the inner radius in the picture and is drawn one step inside ring 1.
* Twist 1c0170: the same rings and shares, the drawn radius stays r, the angle is moved by twist x share + (strength + outer strength x (k - 1) / (n - 1)) x sin(...), all in radians.
* Wave 1bf8d0, column i from 0, row r from 0 at the top, x to the right: sideways + strength x sin(start + 2 pi x waves x r / rows), with the sign + - + - from column to column; up and down strength x sin(start + 2 pi x waves x (i + 1) / columns), with the sign - + + - + - from row to row. Columns lie width / (columns - 1) apart.
* Lengths are units of the room, in the axes of the node. The drawing itself moves nothing: start, strength and the rest stay as they are until someone sets them anew.
* The after-image is on everywhere, but shows only for things drawn without FBA (`Model_SetAlphaMark` 311d50). It is no motion blur of the picture; that one exists too, in the copy for the television (section 10).
* Values of the after-image: start values from `Screen_SetUsualFeedback` 2b5a40 (called by Screen_Create 2b5b00 and Game_Construct 2b5f10, so changing the video mode loses what a scene had set); scenes change them with script command 68, bit 1 of its switches. Its packet is built anew in every picture, so a changed value counts at once.
* The after-image in three steps, each picture. 1. The old small picture (128 x 256 pixels) is drawn back enlarged over the unmoved old one, mixed with it by its own opacity (ALPHA 44: colour = moved x o + unmoved x (1 - o), opacity = o), its edges moved left by 0.2, up by 0.92, right by 0.2 and down by 0 pixels of the small picture; colour and opacity times `+b0` / 80 (start 7c808080: opacity 97 percent, colour unchanged). 2. The scene is shrunk onto it, only pixels with alpha below 80: new x `+b4` / 80 + old x `+11c` (start 80808080 and 0.18). Where no new pixel lands, the old one is not weakened by `+11c`. A new pixel brings its own alpha as opacity (below 80, times the top byte of `+b4` / 80), so a pixel with alpha 0 leaves its colour but is not laid on in step 3. 3. The small picture is laid over the marked pixels of the screen, mixed with its opacity x `+d8` (start 0.8).
* The blur gets its settings from the camera each round (`View_Update` 1b5b00).
* The bright glow in numbers: the picture is shrunk to 256 x 256, the colour `+a8` is taken off (not below 0) and the rest doubled. Each halving multiplies by 1 + e / 128, e = (largest part of `+a8` - 200) / 3, not below 0 (f0 gives 1.10). Small copies are added to the largest with the weight 1 / (level + 1), each further one x (1 + `+a4`). In the end about 2 x `+a0` x the result is added to the picture. Start: `+a0` 0.5, `+a4` 0, level 3, `+a8` f0f0f0 (numbers of this item decimal except the colours). When the room of place 0 (the one the player is in) is taken out, both glows are switched off (Room_TakeOut); taking out a room in places 1 to 3 leaves them alone. So a room whose file has no glow piece does not keep the glow of the room before, only its other numbers.
* The lens blur is on only when the camera asks for it (`+3e0`). In front of the sharp distance something is blurred only with `+3e1`; without it only the background is. `+3d4` = 0 to 3 chooses the layers: behind one, one, two, three; in front one, then two. A port with a blur per pixel needs only the size given in the next item.
* Size of the lens blur at depth d, in points of a small picture 128 wide: F x F x (1 / s - 1 / d) x 18.3 / N, without sign (nearly exact while d and s are much larger than F). s = distance that is sharp (camera `+244`, at least 1), N = `+250`, F = 3.5 x D / 576, D = distance to the picture plane (`+278`); all decimal. Example: D 972, s 1000, N 2.8 gives 0.23 points for the far background, about 1 pixel of the picture. At most 25 points behind; in front at most 12, with one layer 6. Below 1.2 points the blurred picture is mixed in with the share size / 1.2.
* The object 37f2d0 (`SoftFocusDraw_*`, 14f370, pass 1) sends an old "soft focus" of the screen (127d80); it draws no ribbons. It was off in all sampled states.

**Fades** are flat rectangles in layer b (37fe58), not a register. The screen has a fade of its own (1266d0, `+3e48`), but it is never used: its packet `+3e34` is always 0.

A colour fade (`FadeColour_Draw` 2b0ea0) goes evenly from the first colour to the second, opacity included, mixed by opacity (80 hex = full). Each corner starts after its own delay = time given x a number of the table 32e130; the whole lasts the time plus the longest delay. The first call draws the first colour, but a fade started by a script is drawn again in the same round, one step on: the first picture that is seen already stands at time 1 step (at 30 rounds a second 2 sixtieths). Rows of the table, corners upper left, upper right, lower left, lower right:

* pattern 0: 0, 0, 0, 0
* pattern 1: 0, 0, 0.5, 0.5
* pattern 2: 0.5, 0, 0.7, 0.5
* pattern 3: 0.5, 0, 0.5, 0
* pattern 4: 0.7, 0.5, 0.5, 0
* pattern 5: 0.5, 0.5, 0, 0
* pattern 6: 0.5, 0.7, 0, 0.5
* pattern 7: 0, 0.5, 0, 0.5
* pattern 8: 0, 0.5, 0.5, 0.7
* pattern 9: 0.5, 0, 0, 0.5
* pattern 10: 0, 0.5, 0.5, 0

**Cross-over** 303150: the old picture is read back into main memory in columns of 64 pixels (303c50), then laid over the new one from there, one column after the other through *one* place in picture memory.
**Zoom fade** 27e8d0: keeps the new scene in the memory of the depth buffer. After it the depth is worthless until the next wipe.

The zoom fade in numbers (`ZoomFade_Step` 27b150; colours hex, the rest decimal; opacity 128 = full). Each picture: the picture shown last, times the colour 858585 (80 = unchanged), then the picture just drawn once more, enlarged by the growth factor and laid on at HALF opacity (64 of 128) with colour 828282, then through a mask the old picture (later the new scene), at last a tint over everything: red b1, green 97, blue 7e with opacity 03.

* Growth factor: starts at 0.925, + 0.000611 in each 1/60 s, at most 1.125 (reached after 327 sixtieths). It goes on through all steps.
* Mask: turned once by a random angle; its middle starts at 0.5, 0.5 and wanders 0.00333 of its size per *picture* in one random direction, round from 1 to 0.
* 15 sixtieths: opacity in the middle of the mask 64, at the rim 0, upper border 128. Then in 90 sixtieths, evenly: middle 64 to 27, upper border 128 to 190.
* It waits there until it is told to end (command 67, kind 2, with bit 10 or 11 (hex) set). A sign given earlier counts only here, so nothing of the new scene shows before 105 sixtieths.
* Then the new scene comes through the mask: 24 sixtieths with mask size 0.5, middle 56, rim 8, both borders 0, colour 838383, growing around the middle of the picture; then in 15 sixtieths, evenly, middle 56 to 128 and rim 8 to 128. Then it is gone.

## 9. Flat pictures and text

One object, 37fe48 (table 157cf0), layer b, pass 1. `Draw_Update` 30c6b0, `Draw_BuildPacket` 30c4f0. Lists, orders and windows: [windows.md](windows.md).

* It holds its own layers. For each shown one (`+f` bit 7): texture place if it changed, settings, drawing. The order is a key, and also the depth value.
* It uses the **second context** of the GS (ALPHA_2, TEST_2, CLAMP_2, TEX1_2), so it does not disturb the meshes.
* `Texture_Prepare` 30b950: a texture without a place of its own is laid into the top byte of the depth buffer, two pictures of 4 bits side by side, or one of 8. Meshes leave the byte alone because depth has 24 bits.
* Letters are rectangles from such pictures (`Text_Draw` 2b8d30). A mark over a head: `Draw_WorldToScreen` 30b0f0.
* Black bars and speaking heads are **not** flat: they are meshes in layer a with a view of their own.

## 10. To the television

`Screen_Create` 2b5b00 asks for 640 x 224 and scales: it draws 576 x 416. `Screen_WriteCopy` 1282f0 shrinks that in strips of 32 pixels into 224 lines; every second field starts
half an output line lower. If the main loop is late, the interrupt `Screen_VBlank` 126ea0 copies the *last* picture again for the new field.
A port shows the picture before this copy and drops the half line, **but has to keep one effect of the copy**: with screen `+3e6c` = 1 it is mixed with what the television's picture of that field held before (two pictures ago); `+3e70` = share of the new picture (0.1 = nearly all old, a strong smear over everything, text too). Script command 68 with bit 0 sets both (value 0 = off); scenes 500 and 502 use 0.1.

## 11. Objects worth knowing

| object | where, table | fields |
|---|---|---|
| Renderer | 37f250, 151030 | `+8` all drawables, `+78` list being drawn, `+80` two lists of 800, `+4098` / `+409c` their lengths, `+40d1` which is written, `+4080` view, `+4084` lights, `+4088` screen, `+4464`-`+447c` effects |
| Screen | 37f2b8 | `+150` begin of a picture, `+3c6c` / `+3c6e` size drawn, `+3c76` scaled, `+3e6a` finished, `+3e6b` waiting |
| Drawable, base | | `+60` layer, `+62` sent, `+63` has a packet, `+64` on its way, `+65` pass, `+66` may touch the edge, `+67` fog, `+69` sub-picture, `+6c` marks, `+6e` type, `+80` own view, `+84` distance, `+90` matrix |
| Mesh | 151c00, tinted 157b70 | `+210` blend, `+220` block (310), `+59c` / `+59d`, `+5a4` modifiers, `+634` data, `+638` bones, `+700` / `+704` chains |
| Methods | | 3 update, 4 queue, 17 layer, 21 packet, 22 matrix, 25 copy for a sub-picture, 31 blending, 34 sets the colour, 35 gives its address, 36 fog (decimal, from 0) |
| Picture memory | 37f290, 2910 bytes | `+28f0` mark now given |
| Flat drawing | 37fe48, 157cf0 | `+e0` layers, `+f6` how many |
| Depth probe | 1551d0 | two orders in turn, `+97` answer is there |

## 12. Pitfalls

* **80 is 1.0** for opacity and for colours of corners. ff is about 2. A picture's alpha of 80 must become 1, not .5.
* **The alpha of the picture is not opacity.** It is a notebook: bit 7 = marked, the bits above 3 count shadows. An 8-bit target that clamps at 1.0 = 80 loses it. Keep marks in a separate target.
* **Depth is reversed**: larger is nearer, wipe to 0, "greater or equal". It is not linear.
* **Half a pixel.** The offset (1255a0) has no half pixel. Shrinking steps add 8 (half a pixel in sixteenths) on purpose. At a higher resolution both have to be scaled, or glow and copy drift.
* **Order is state.** Layers, FBA, the cover and the wipe of the alpha only work in this order. Sorting by material breaks shadows, glow and after-image.
* **The colour of a shadow** is laid on in layer 0, before what stands behind it in the list. That is why only the room gets darker (bridge.md).
* **What reads graphics memory back**: light flare (16 x 16 depths, 1d93f0), focus of the camera (1b3b00), cross-over and zoom fade, saved pictures (268bf0). The answer comes at least
  a picture later. If a port cannot answer, return "nothing in front" for the flare.
* **What reads graphics memory as a texture**: shadows (own alpha), blur (depth), glows, after-image, copy. Each needs a real copy on a modern card if source and target are the same.
* **Skipping what is unseen** is part of the game: hidden meshes do not run their modifiers. Drawing with a wider camera shows meshes the game has thrown out; widen the culling too.
* **Never skip VU1** for speed: channel 1 and entry kind 5 also carry the music.

**What hangs on the number of pictures.** This is only what concerns drawing; the whole list, with the right form of each, is in [picture-rate.md](picture-rate.md). Going from 60 to 120 changes these if the whole step is repeated:

| what | why |
|---|---|
| after-image | faded and moved once per picture; no need to follow the time step, see below |
| strips of frames | no change needed: the time `+48` of 155310 is set anew by whoever plays it (face, projector, motion), in 1/60 s and with the time step |
| counters 2 and 3 in meshes and modifiers | "write both copies": count packets, not time |
| fights | wait on purpose for the second blank |
| answers from graphics memory | come one picture later |

The recompilation (`player_view.cpp`, setting `fps` above 60) repeats the whole step with a smaller time step, so by the code the after-image fades faster there. It cannot be seen: with the values the story sets (+b0 = 5dc88180, +11c = 0.2) where a new unmarked pixel lands, about 20 percent of the old colour are added to it (+11c alone; blue a little more, because c8 is above 80); where nothing new lands, the old one keeps its place and its opacity falls to 5d / 80 = 73 percent per picture, and a version that followed the time step changed no pixel in 400 pictures of the same fight.
Safe way: draw twice from one list with matrices in between, and let effects with a memory run only once per game step.

## 13. Order of work for a port

1. Take the list at `+78` of the renderer after `Renderer_OrderAll`, not the scene tree. It is complete and in order.
2. Layer 0 with matrix, colour, fog. 3. Layers 1-7. 4. Flat drawing. 5. Shadows by a method of your own. 6. Marks and glow. 7. Copy and warps. 8. Blur. 9. Cross-overs.

## 14. How sure this is

Read in the code: everything with an address. Measured in saved states: groups, switches, effects that are on, memory layout. Not looked at closely: sub-pictures in use, progressive scan,
`+40cd` = 1. Layer 4: no method 17 writes it; only shadow bodies (+83c), clip windows (+b4) and depth probes (+94) take a number given to them. The object 37f2b0 (1d04d0, group 10) turns its +14 between 0 and 1 each round, for motions that are worked out only every second time (the modifiers of a mesh have such a switch too, +89, but the game never sets it). Nothing here was tested by a change in the running game.
