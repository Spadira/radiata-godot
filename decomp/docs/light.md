# Light

Three things make an object as bright as it is: the colour of its corners, one colour for the whole room (`room +1460`), and the lamps of the room. The first two do most of it. Most lamps are there for something else: they throw the shadows.

    python tools/py/lights.py FILE...            # the lights in files of the disc, in words
    python tools/py/lights.py -check FOLDER...   # reads all below the folders

On the disc: 1,492 pieces "LIGT" (written `TGIL`), all of the same size, all read by the tool. Of the 1,489 in the unpacked room and model files 651 are suns (a direction), 119 lamps (a point) and 719 spots (a cone). 1,357 throw a shadow, and those are nearly all very weak: half of them have a strength below 0.015, only 8 reach 0.1. Of the other 132, 125 do: these are the ones that visibly light something.

## The sum

For every corner:

    light  = room colour + sum over the lamps of max(0, cosine between normal and lamp) x colour of the lamp x its strength for this object
    colour = corner's colour x object's own colour x light

The strength is worked out once per object, at the zero point of its node in the room (+9c, +ac, +bc; not the middle of its ball), not per corner (`Lights_ForObject`, 001e55b0):

    strength x cone x fading
    cone (spots):   (c² - c1²) / (c0² - c1²), cut to 0..1; c = cosine between the spot's axis and the object, c0 and c1 those of half the angles +18 and +1c
    fading, kind 1: r / sqrt(r + d²)          kind 2: r² / (r² + d²)          r = +20, d = distance
    a sun with fading (none on the disc has it): kind 1: r / (t + r), kind 2: r² / (r² + t²), t = distance along its direction
When at most four lamps are on, none of them has a fading that counts, the direction from its place (+1), or +40 or +41, and there is no light from two sides, the game makes the sum once for all objects that have one of the bits which ALL these lamps have in common (lamps 1 and 3, object 1: yes; lamps 1 and 2, object 3: no, it gets a sum of its own) (`Lights_Prepare`, 001e63e0). Then a spot counts with its full strength everywhere, also outside its cone.

With kind 2 half is left at the distance r. Fog: see [drawing.md](drawing.md), section 5, and the fields of the scene file in [formats/models.md](formats/models.md), section 2. The room's colour is what the game calls ambient: `room +1460` is copied to `+310` of the light list (37f260) at the start of a round, when it was asked for (`+174` bit 4 of the main object; `MainLoop` 2b5320).
Two more factors are 1 as a rule: the camera multiplies the colours of all lamps (its +264, +268, +26c), the light list the colour of every object (+340 = +320 x +330).

**Which lamp counts for which object.** Lamp and object each carry a number (lamp: +34 of the piece; object: +10 of its node in the scene file, in memory +590). A lamp counts if the two share a bit. In the rooms looked at, the parts of the room had mostly 2, and weak suns and spots have 1: they don't light the room at all, only throw the figures' shadows onto it. An object with 0 gets the room's colour alone. A mesh whose head has 0 at +3e takes no part, not even in the room's colour; only lamps of the second way (below) still reach it.

**At most four** per object, the strongest. Lamps with +3 set take places first, in the order of the list. The choice among the others is only made when more lamps are on in the whole list than there are places; it goes by strength x cone x fading without its sign, the colour is not looked at. There the fading counts even when +2 is 0 (kind 0 is reckoned as kind 1), though the lamp then shines without it. As soon as the weakest chosen one has 1 or more, the rest of the list is not looked at. A lamp with strength 0 (below 0.0001) is off and not counted. Three if the light from two opposite sides is on (`+3d7`, node 21, hexadecimal, of the scene file): it takes the fourth place for every object of the list and replaces the room's colour (`+390`).

**A second way** (+3b of the piece, 7 lights in the files of rooms and persons, 3 more in the bundles): three lamps and two spots per object, worked out for every corner by the vector unit, fading with `r / distance`. For lights close to something big.

## The piece

Offsets from the start of the data (the piece's head of 16 bytes comes before). "Object" = place in the running light, type 150600.

| offset | object | meaning |
|---|---|---|
| 0 byte | 294, bits 0-1 | 0 sun, 1 lamp, 2 spot |
| 1 | 288 | 1: the direction is taken from the lamp to the object, 0: the lamp's own |
| 2 | 289 | 1: the fading counts |
| 3 | 28a | 1: always counts: gets one of the four places before all others, however weak it is |
| 4 | 210 | number of the node it looks at, 0 none |
| 8, c, 10 | 220 | red, green, blue |
| 14 | 22c | strength |
| 18 | 260 | spot: full angle in degrees inside which it is fully bright (-1: none) |
| 1c | 278 | spot: full angle at which it ends |
| 20 | 268 | r of the fading |
| 24, 28 | 26c, 270 | worked out from the angles: c1² and 1 / (c0² - c1²) |
| 2c | 274 | for a spot the cone's share must reach it; for the strength of any lamp it is only asked when more lamps are on in the whole list than an object has places |
| 30 | 27c | how far it reaches |
| 34 | 298 | for which objects (bits) |
| 38 | 28b | kind of fading: 0 none, 1, 2 |
| 39 | 28c | 1: throws a shadow |
| 3a | 28d | 1: nothing beyond the reach |
| 3b | 294, bit 2 | 1: the second way, per corner |
| 3c | 284 | how dark the shadow is: times the lamp's strength for the figure, 1 = full |
| 40, 41 | 28e, 290 | 40: a lamp of the second way reaches objects with bit 0 in the ordinary way; 41: the strongest such lamp gives the object one more direction (list +350). 0 in every file |
| 42 | 291 | 1: only figures below the lamp throw a shadow |
| 44-4f | | 0 |

Place and turning stand in the node of the scene file, as for every object. A spot gives nothing where its cosine c is 0 or less (beside or behind it). A lamp shines along the second axis (y) of its node: not turned, straight down. The "lamp" in the cosine above is the opposite, from the object towards the light. A lamp that looks at a node is turned towards it anew in each round. This own direction also counts for points and spots, unless +1 of the piece is set. Heights grow downwards.

**Shadows.** A figure asks for the list of lamps that count for it (`+790`) and gets them back at `+7e0` with the darkness of each. Of those with +39 set, a darkness above 0 and (with +42) standing higher than the figure, the darkest always gets a shadow (strength times +3c, not strength alone), further ones up to the limit of the figure (+835, usually 4) and of the game (329208, 4). A lamp with darkness below 0 makes all shadows of the figure weaker (`Shadow_Draw`, 0022f790).

**Where it falls** (plane_kind of a shadow body above 0). A level plane at the height of the ground: asked under the figure and again where the shadow of its middle lands; the lower of the two counts. The plane then lies ground_shift (+844 of the shadow, 10 decimal) deeper than that. Is the light flatter than a limit (y of its direction below +84c of the shadow), the plane stands behind the figure instead, square to the light.

**How dark.** Strength = darkness of the lamp for the figure x what lamps below 0 have left x darkness_percent / 100, at most 1; 0.001 or less = no shadow. With weakens_with_height a floor shadow is divided by h x weakening / 1000 once that is above 1, h = height over the plane; a shadow body whose plane comes from the ground is not weakened this way, because its plane is turned the other way round; only with the flat light (plane square to the light) it is, h = distance to that plane. A shadow body lays its colour over the picture with half of that strength as opacity: new = old x (1 - s / 2) + colour x s / 2. So even the darkest leaves half of the picture. In fog its colour first goes over to the fog colour.

**By the hour.** Colour of the room, sky, fog, glow and focus are tracks in the motions of the room (piece 4), asked for by name once when the room starts:

| track | value | what |
|---|---|---|
| `AmbientColor` | e0 | colour of the room |
| `FogColor` | e2 | colour of sky and fog, 0 to 1; the picture is also wiped with it |
| `FogNear`, `FogFar` | e5, e4 | where the fog begins and is full, as shares of the way from fog_near to fog_far of the scene file; 0 and 1 without a track |
| `LFlareStr`, `LGlareStr` | a | strength of the bright and of the soft glow, 0 = off |
| `FocusDepth` | a | distance that is sharp |

Time in these curves = clock of the day (0 to 5,184,000) / 43,563, as a float: a day is 119 long, noon 59.5. Command 4c adds 120 x n: another stretch of the same curves. With the bits of the room's settings ([formats/rooms.md](formats/rooms.md), +30) the time of the room's own motion is taken instead: bit 0 for colour of sky and fog, FogNear and FogFar, bit 1 for the colour of the room, bit 2 for both glows; FocusDepth always goes by the hour: it begins at 0 and grows by 1 each 1/60 s. All this is worked out anew in every round; there are no steps between hours. Parts below 0 count as 0. Without a track the value of the scene file stays.

A sky colour set by script (command 59, e) goes before the track, also after its time is over, until a command with a time below 0 ends it. For the colour of the room (59, f) the disc has only such endings (28); with a time above 0 the original would stand still at the first colour, since nobody moves that curve on.

## What scripts change

The room's colour is noted before some changes and put back later (002c2970, 002c2840). Story command 4d is **not** about lamps, though it was called "light" here until 27 December: it fades the *objects* of the room (nodes of kind 1 and 8, and a (hexadecimal) = particles; the group for the palette blend only 1 and 8), one, all, or all but one:

| bits of the first word | what |
|---|---|
| 0-4 | colour: red, green, blue. Bits 3-4: which one, 0 the own colour, 1 and 2 the extra tints of classes that have them |
| 5-9 | the fourth number of that colour: opacity. Bits 8-9: which colour, as above |
| 10-12 | size |
| 13-15 | share of a palette blend: how far the colours of one of its pictures have gone towards their goals |
| 16-18 | opacity of the whole object (+200) |

The lower bit of each group: a start value is given too, otherwise it begins at the present one. The upper bit of each group of three (2, 7, 12, 15, 18): along a smooth curve, otherwise evenly. Then the time in 1/60 s, the name of the node (only when the command asks for one), the values. A negative time stops fades of ALL objects (the name is not looked at), for the groups whose LOWER bit is set. By a slip of the original bits 0 and 5 are exchanged there: bit 0 stops the fades of opacity, bit 5 those of colour (10 size, 13 palette blend, 16 opacity of the object; bit numbers decimal).

## How sure this is

* The piece: every light on the disc has the angles' cosines (24, 28) that follow from the angles, and allowed values everywhere else. 11 running lights in 6 saved states carry exactly the numbers of a file.
* The sum per object: worked out again for 427 objects in 12 saved states and compared with what the game had put into the drawing packet. 416 agree. The 11 others all belong to one state (a battle scene) and are off by a factor between 0.6 and 1.2; why was not looked into. 230 more objects had another room colour than the list at that moment and were left out.
* Object numbers: 472 of 472 meshes in 6 states have the number of their node.
* The sum per corner is read from the vector programs (vu1-meshes.md, section 5). The formulas of the second way and of the light from two sides were compared with the running vector program on made-up numbers (vu1-meshes.md section 10); in a saved scene neither was seen. The four places being full was read only.
* The light from two sides has a sign: on the side away from it it takes light away.
