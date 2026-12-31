# The bridge: Godot draws the running game

The recompiled game runs as always. Once per vertical blank it sends out what is in its memory (room, camera, and the pose of every figure), and Godot draws the same moment
with its own pictures and meshes, mods included. Nothing goes back; the game does not notice.

    game (engine, player_bridge.cpp)  --UDP, 127.0.0.1:5317-->  godot/bridge.gd  -->  room.gd, person.gd

## Trying it

1. `BRIDGE.cmd` opens Godot and waits.
2. Start the game with the environment variable `PS2X_BRIDGE=5317` (`BRIDGE.cmd` starts it like that itself).

Without a running game: `python tools/bridge.py STATE.rss` sends a saved state of the engine in the same format. It is the shorter of the two senders: read that one first.

## Where it is in the game's memory

| What | Where |
|---|---|
| the room | `[37fe78]`; its number: low 10 bits of `+4` |
| the camera | `[room + 1514]`: `+10` the eye's node, `+14` the target's node |
| lens | eye node `+300` and `+314`: scale across and down; `+290`, `+294`, `+2a0`, `+2a4`: edges of the picture. Half height at distance 1 = (bottom - top) / 2 / scale |
| every loaded figure and room | objects of type `158150`: `+14` file, `+18` table of nodes (16 bytes each, `+8` the node's object), `+1c` scene tree + 10, `+20` four bytes before the number of nodes |
| a node | `+d0`: its finished matrix in the room, 3 rows of 4 floats; the offset of its mesh comes on top. **Bones:** the skin hangs on `+90`, which is `+d0` with the offset (`+110`) of the box that stands for the bone on top. Bones nothing but a skin needs are never calculated (`+90` stays 1 0 0 0 …: arms and ears of large speaking figures); they follow from the parent (`+208`), place (`+20`), turn (`+30`, conjugated) and size (`+40`): right for 8,446 of 8,951 calculated ones, the others are moved by something else. The two differ only where hair, skirts and cloaks swing |
| a node with a mesh (type `157b70` or `157f60`) | `+300`: red, green, blue, opacity its corners are multiplied with; `+60`: when it is drawn; `+6c`: marks; `+5a8`: list of its curve players |
| a curve player (`+4` the next one) | type `152570`: colour and opacity of an object over the time of day, now at `+40`. Type `150db0` moves the shape of a face, see below |
| light | `room + 1460`: red, green, blue. Every lit colour is multiplied with it (plus the lamps that count for the object, weak in most rooms: radiata-decomp `docs/light.md`): Jack's room .71 .68 .60, city by day .84 .82 .77, night .33 .40 .73 |
| particles | carriers, objects of type `157a80`: placed like a node (`+90`: its matrix, 3 rows), `+6c` marks as below. `+a80` the store of its particles, `+a90` two lists of what is drawn, used in turns (`+ae9`: the next one), `+ab0` how many blocks each has. A block: `+10` elements, `+14` size in 16 bytes, `+18` elements per particle (a trail has several), from `+20` on per element place, colour (128 = 1), and turn, width, height, number of the frame |
| how they are drawn | carrier `+618` the frames: `+0` how many, from `+c0` on 80 bytes each: two corners, two corners in the picture, tint; `+620` the picture; `+750` the PS2's ALPHA (44 mixed, 48 added); `+aea` 1 = the room's light and the fog count; `+aed` 0 points, 2 lines, 3 pictures turned to the camera, 4 streaks, 5 bends what is behind it, 6 leaves (only at the title): turn, then tilt out of the picture, then one size for both ways; both turn against the clock of screen coordinates |
| fog | eye node `+540`: colour (3 bytes), `+544` on or off, `+548` and `+54c`: a and b |

* **Which file is it?** A figure is recognised by the CRC-32 of its scene tree and the tree's place in the file (`data/persons/index.json`); a room by the CRC-32 alone (`data/rooms.json`).
* **Colours for a part of a mesh** (packet RDC1): a curve player (type `152570`) has a list of batches, `+1c` how many, `+24` one bit for each. If only some are marked, the colour is theirs alone; in 26 of 363 players looked at.
* **Pictures that slide as a whole**: `+498` of a plain object (type `157b70`), two numbers, across and down: light beams and clouds of the title, things in scenes; 150 objects in 286 saved states. Independent of the
  player that moves only what is marked for it (packet RDU1, there node + 80000000).
* **The room the game names is the one it draws.** It once looked otherwise (3de named and 3dd drawn, 16c and 16e named and 16d and 16f drawn): our numbers were one off there, before `tools/rooms.py` had the table of the game (file = room + 206). `data/rooms/3dd`, `b` and `171` are left from that time; 3dd and 3de, b and c have the same tree. The bridge shows the scenery whose tree arrives, and hides the room while none does.
* **Order** (`+60`): 0 solid, 1 to 9 see-through ones, one group after the other, from 10 on flat on the screen: 10 are the black bars of a cutscene.
  It does not say how something is mixed with what is behind it. That stands in the mesh on the disc (`formats.md`).
* **Colour of a pixel**: picture x corner x 2 x colour of the object (`+300` x curve) x light, unless the mesh is unlit; then fog: it keeps (a + b / distance) / 255 of itself
  (at most 1; distance in the game's units, 100 = 1 m), the rest is fog colour.
* **Day and night**: the sky is always there, in front of it a dome with stars. The dome's curve is 0 by day and about .5 at night; sky and clouds have curves for their colour.
  Lit windows are ordinary objects with a colour of up to 3.5.
* **Not in this picture**: `+6c & 59`. The game's own `f_001f3da0` builds the list of what is drawn: it leaves out everything with a mark of `49`, gives the rest the mark `10`,
  and takes that away again from whatever it does draw. Bit 2 (entry flag 1 on the disc) is something else: brown masks have it and are drawn.
* **Walls in front of the camera** are faded with the opacity at `+300`, the object itself stays.

* **Shadows under figures.** Every figure holds a coarse body `SHADOW...`, in memory an object of type `157f60`. Its lights are listed at `+830` (there `+7e0` how many, `+7e8` which); of a light
  `+240` is the place, `+250` the direction, and `+294 & 3` says that the place counts (a lamp) instead of the direction (the sun). `+820` is the plane the shadow ends on, `+56c` its strength;
  no lights, no shadow (the street at night). `f_0022ec80` and `f_0022f350` prepare it. The game stretches the body away from the light down to the plane, counts in the alpha of the picture
  which points lie inside, and mixes them with the colour 13 33 2b, at strength .8 with 40 percent. Only the room is darkened, figures are not.
  Godot does it differently (`shade.gd`): the bodies are drawn from above into a map of 30 x 30 metres, one per light and two at most, and `room.gdshader` looks up every point of the room.
  Where one body stands above another only the higher one counts.
* **The second kind of shadow** (type `157e50`: monsters, animals, some people). The game presses the body itself flat and draws it like a mesh, with its own colour (the same 13 33 2b) and opacity
  times `+56c` (`f_00216b50`, `f_00216390`). `+838` is the figure's mesh that has the lights (`+7e0` how many, `+7e4` on or off, `+7e8` which, `+808` how strong), `+850` the plane. Only the strongest
  light is sent. The packet is the same, with 2 added to the number that says what kind of light it is. In Godot they go into the same map.

* **Tilt.** A special attack tilts the camera by about ten degrees. The camera's own axes are the rows of the matrix at `+2c0` of the eye. In 552 other saved scenes it is level.
* **Changing faces.** The node of a changed face (kind 41 on the disc) is an object of type `150db0`: `+18` in use, `+40` how much of it, 0 to 100. Several can be on at once, they add up.
  In the packet this number stands where other nodes have their matrix. In Godot they are the shapes of the head's mesh (`person.gd`).
* **Soft glow.** An object of type `150a80`: `+a0` strength, `+a4` how much more each smaller copy counts, `+a8` the colour taken away first (8c 8c 8c), `+ac` how many copies, `+af` on.
  `f_001e0210` draws it: the picture at 256 x 256, less the colour, doubled; halved four times down to 16 x 16; the copies added with 1/5, 1.5 times more each time; that doubled, times the strength,
  added to the picture. **But** with `+ae` set (so in every saved scene where it is on, about 5,000) only what is marked in the alpha of the picture takes part, and right before it the game sets
  the alpha to 0 everywhere. So in the shop, the street at night and a story scene it adds nothing. Marked is whatever is drawn after that: objects of
  order 7 (`+60`), which also have `10` at `+6d`: fireballs, flashes, sparks of a hit. In one moment of a battle the glow changes 10% of the picture. `glow.gd` puts them on a layer of their own,
  draws the scene once more without them, and lets glow what differs. That second picture is only drawn while something marked is there.

* **Lens flare** (type `150540`, order 9, rooms 186 and 187; drawing `f_001dbbe0`): place `+90`, strength `+22c`, colour `+230`, may brighten the whole picture `+23e`, how much of the light is seen
  in `+42c` of the object at `+240`. Its parts hang on `+21c` (next `+8`, end = the address of `+214`): disc, ring, star, disc in zones, each with a place on the line from the light through the middle of
  the picture. The bridge sends the parts as they are, `flare.gd` works them out like the game.
* **Coarse blocks** (type `15f980`, order 8; drawing `f_00306080`): something clouds the player's sight, in room 5c while a sea monster spits ink. A copy of the picture, 512 x 512, is laid over the picture with a
  clamp register that drops the lowest three bits of every place: blocks of 8 x 8. `+24c` `+250` 0.97 = the piece shown, `+260` the register, `+268` strength, `+274` shape (1 = everything; the round one, 0, was in no scene and
  is not carried over). `mosaic.gd`. When it ends, tiles fly off: ordinary particles.
* **Trails** of spells (type `156a60`, order 2; built by `f_003144e0`): `+820` the finished band (colour, blend, `+a4` picture), `+824` the record of places: `+30` a ring of pairs, one for each edge, `+34` which are in use, `+38` the newest,
  `+58` pieces, `+5c` size of the ring. The newest piece has strength 160 of 128, the last one 0. `trail.gd`. The arc of a sword is not one of these but an ordinary figure.

* **Sliding pictures** (player `155350` on the list at `+5a8`, `+d` and `+18` on): `+40` `+44` how far, in whole pictures; `f_0026b800` adds it to the corners of the marked batches. Checked against the copy of the mesh the game draws: exact.
  Mirrors (`1523e0`) need nothing from the bridge.
* **Order of what is see-through** (`f_001f1830`): group (`+60`) after group. Only 2, 3, 5, 7 and 10 are sorted, by `+84` from far to near; 1, 4, 6, 8 and 9 stay as they stand in the draw list (head at `[37f250]`, next `+8`).
  A mesh in one of these groups is drawn there with everything it has, layers in its solid part included (the wings of the dragon in room 11f).
  Group 1 is the sky: stars, fog, clouds, wind. Godot alone sorts by the middle of each object, and the clouds covered fog and wind. The bridge sends group and distance, `Room.sort` sets `sorting_offset`.

* **Text and menus** (packets RDI1 and RDX1, `tools/flat.py`, `godot/flat.gd`): one object of type `157cf0`, order 11, holds all drawing layers of text, bars and menu pictures. `+e0` list of layers, `+f6` how many (u16), in the order they are drawn.
  A layer: `+4` packet with settings, `+8` packet with the drawing, `+c` place of its picture (ff = none), `+f` bit 7 = shown, `+10` key of the order. A packet: `+28` address of its DMA chain. In the chain stand plain drawing commands:
  corners, colours, places in the picture; screen place = value / 16, less 1760 and 1840. `f_0030c4f0` strings the shown ones together.
  The pictures: `+ec` (rounded up to 128) + 180 x place is a packet that uploads palette and picture of a place before its layers are drawn; its chain starts at + 100. Palette 16 x 4, 8 or 16 colours (numbers as in every PS2 palette of 256),
  picture 512 wide, one byte per pixel, unscrambled. TEX0 says how a layer reads it: format 24 = lower half of each byte, 2c = upper half (two pictures in one), 1b = all of it; bits 56 to 60 = which 16 colours. Only loaded places count:
  Menus also upload pictures with half a byte per pixel (formats 24 and 2c: item icons) and palettes of 32 x 16, of which the left 16 x 16 are used. A layer that gives its corners to register c or d is not drawn. A packet without a finished copy (`+28` = 0) that is ready (`+48`) is drawn from the original: blocks with a head of 16 bytes, `+20` to `+30` (title of the map).
  `+e8` + 20 x place, mark 40 at `+18`. Checked by drawing the layers of four scenes with nothing else: health bar, captions, names and portraits in fights come out as in the game's picture.
  The game draws letters into a picture one by one, so a picture is sent whole only once a second and otherwise just the pieces of 16,000 bytes that have changed. All settings in 328 saved scenes: blend 44 only, nothing cut off, formats 24, 2c, 1b and none.
  Not in it: meshes of order 10, see the next point.
* **Views of their own** (packet RDV1, `godot/seats.gd`): a mesh names at `+80` what it is seen with. 0 = the camera of the room; every mesh of order 10 in 4,945 saved scenes has a view (type `14e440`, `+4` its camera, type `14e9a0`: `+290` edges of the picture, `+2c0` the way from the room to the camera, `+300` focal lengths and middle, `+328` nearness). These are the black bars (figure `2010_3`) and the large speaking figures, who stand at the origin and have one of two seats (`67fb90` left, `680990` right). There is no fog in them, and they always lie in front of the room.
  A large figure has no objects for its changed faces: it shows those of the same person in the room, who has the same file (`+14`). In fights it is cut off at the edge of its frame: `+848` of the mesh, a pass of type `152880` with left, top, right, bottom at `+a4` (always 14, 253, 174, 403).
  Godot takes packets in on a thread of its own: Windows keeps only some 64 KB for whoever is not listening at the moment.

## The packets

They are described at the top of `tools/bridge.py`: one per figure, one per figure that throws shadows, one per carrier of particles, trail, lens flare, soft glow and blur, then one for the room, which completes the picture.

## Tried (26 December 2026)

The real game and Godot at the same time: Jack leaves room a5 through the door, arrives in his room, walks to his roommate. Godot changes the room by itself; places agree with the
game's own numbers, and the two pictures show the same poses, camera and faded wall. From the game's vertical blank to the finished picture in Godot: about 10 ms, at worst 74 while a room loads.
Not tried: city, battle, story scenes; `BRIDGE.cmd` itself (the tests start both programs their own way).

## Compared (27 December 2026)

Eight saved moments beside the game's own picture of the same moment: Jack's room, shop, village, city by day, street at night, story scene at night, field, battle.
Camera, people, poses, light, sky, fog, lit windows, glowing signs and painted shadows agree. A battle also ran live in both programs (700 pictures, about 14 ms behind, at worst 39).
How see-through objects are mixed was read from recordings of the game's drawing commands.

Particles: lamp halos in the shop, the street at night and Jack's room look like the game's. In the battle fire and flashes were only looked at, the two pictures are of different moments.
Engine and `tools/bridge.py` send the same numbers for the same picture. **Streaks** (kind 4) are compared with recorded drawing commands: two elements are the ends, the fourth number is half the width
(not a turn), the side is across line and view. Lines (kind 2) occur in one of 799 saved scenes (room 190); they are drawn the same way, by reasoning, and not compared yet. Leaves (kind 6) are tilted pictures, no streaks. What the game calculates for each kind stands in `radiata-decomp/docs/vu1-particles.md`. One difference to it is left in `effect.gd`: between two sections of a streak the game takes the middle of both directions, so the band bends without a gap; here every section has a side of its own.

Fights in motion: a saved state comes too late for a fast moment, so the packets of the running game are recorded together with its pictures and put together by the clock. Compared like this, 27 December:
the sea monster (ink, blocks, tiles, flash, splash) and a fight with two trails; place, shape and colour agree. The lens flare in room 187 agrees too, in two moments.

Shadows under figures: shop, Jack's room and battle show them in the same place, shape and colour; the number of shadows agrees with the three recordings.

## Not carried over yet

The 4:3 picture of the save page. Particles that bend what is behind them (kind 5) need no work: no file uses them, and the game's own program most likely gives them no size (`radiata-decomp/docs/vu1-particles.md`).

**One known difference in the colours.** The game limits colour x light to 255 for every corner and multiplies with the picture afterwards (`radiata-decomp/docs/vu1-meshes.md`, section 5d). `room*.gdshader` limit only the end product. Where the light is so strong that colour x light passes 255, a dark spot of the picture comes out brighter here. Exact would be `min(COLOR.rgb * tint.rgb * light, 1.0)` before the picture and the 255 / 128. Not changed yet: it has to be compared with pictures of the game.

## What is out of focus

Story scenes and the result screen blur what lies behind the focus, before it, or both. The object has type `14f8e0`; it works when `+9c`, `+ac` and one of `+4c8` (behind) and `+4cc` (before) are set. `f_001cbcc0` works out up to five layers (`+4d0`, 38 bytes each), `f_001c91c0` draws them: the picture shrunk to 64 to 128 across, softened, and laid over the sharp one as strongly as a small softened picture of the depths says.

The depth value is a + b / distance, with a and b at `+328` of the camera. Everything the layers need goes over in the packet RDB1. In Godot (`godot/glow.gd`) a second camera sees only depths, and only while something is blurred. Text and menus lie on top and stay sharp.

Compared: result screen, two story scenes with blur on both sides, one more a moment apart, and a page without blur. What the second camera costs in time has not been measured.
