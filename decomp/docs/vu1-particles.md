# Vector unit 1: particles (programs 3-9) and bodies of shadows (program a)

What the last step of drawing calculates, for a shader or plain C. `python tools/py/vu1.py 6` lists a program. Before this step: [particles.md](particles.md), [drawing.md](drawing.md).

Addresses behind "pair" are pair numbers (hex) of the listing of that program; `364200:` = the shared part. Data addresses count
vectors of 16 bytes and are **decimal** unless they carry an `h`. x y z w = the four numbers of a vector. Q = 1/w of the screen matrix.
Colours: 128 (80 hex) = 1.0. "Tested" = section 7. Kind = byte `+aed` of the carrier; program = kind + 3.

| program | kind | one particle gives | GS primitive (101.y) |
|---|---|---|---|
| 3 | 0 points | 1 corner, no size | point |
| 4 | 1 unused | 1 corner for each piece: a line through the pieces | line strip, gouraud |
| 5 | 2 lines | 2 corners for each piece: a band, no picture | triangle strip, gouraud |
| 6 | 3 pictures | 4 corners for each layer: a rectangle turned in the picture plane | strip, texture, blend |
| 7 | 4 streaks | 2 corners for each piece: a band with a picture | strip, gouraud, texture, blend |
| 8 | 5 bending | 4 corners, texture = copy of the screen | strip, texture |
| 9 | 6 leaves | 4 corners, turned and tilted out of the picture plane | strip, texture, blend |
| a | - | each triangle of the body that looks **away** from the lamp (N . l >= 0, l = way of the light): a closed prism, 10 corners | strip, texture |

**Tail:** "pieces" (head z) = 1 + pieces of the tail. Every piece is a full element of the batch. Kinds 1, 2, 4 join the pieces of a
particle, the others draw every piece like a particle of its own. The processor works out place, colour and size of the pieces.

## 1. Data memory

Written by the camera packet (view), by `Particles_SetLight` 201a70 / `Shadow_Packet` 22f350 (object block, `+220`: row = (offset - 10h)/10h)
and by the shared setup `364200:047`, which runs once for each object, before the batches.

| row | what |
|---|---|
| 0 | 255 four times: upper limit of a colour |
| 1-4, 5-8 | directions towards the four lamps, one per row; their colours, one per row (with light from two sides the fourth is that one). The basic light is row 19. Shadow: 5-8 = matrix that presses the body on the ground, x world matrix |
| 9-12 | world matrix (each row = one line of the matrix) |
| 13 | colour of the object x light list (usual case) |
| 14 | x 1 = colour is all 1.0; y 1 = lamps for each particle; z = number of spots; w = 0 none, 1 usual, 2 light for each particle. Shadow: w 1 = lamp is a place, 0 = sun |
| 15 | y 1 = no depth is written; w 1 = fog |
| 17, 18 | registers FBA (4a), TEST (47) |
| 19 | light of the room x colour of the object |
| 20-22, 23-25, 27 | three lamps: places, colours, reach (27.x y z) |
| 28-29, 30-31, 32-33, 34-35 | two spots: places, axes, colours, numbers (see 3) |
| 36 | x, y = the two output buffers: 110h/1f8h (kinds 3 5 6), 1a0h/240h (kinds 0 1 2 4), 190h/210h (shadow with bones), 220h/2d0h (shadow without) |
| 37 | shadow: direction in which the sunlight travels |
| 38, 39 | kind 5: factor and middle for the screen copy. Shadow: 1/1024 and (2047.5 - half the picture)/1024; y with +.5 in one field when interlaced |
| 40, 41 | shadow: register TEX2_1 (16) with palette 0 / palette 1 |
| 47 | empty GIF tag; the setup sends it (364200:0cb) |
| 48-51 | view matrix (lines); 52-55 view -> screen, 56-59 view -> clip (columns) |
| 65, 66 | register ZBUF with depth writing on / off; 68.z .w = fog a, b; 69 GIF tag for 2 registers |
| 77-80 | from the setup: object -> view (columns); 81.w = output buffer now |
| 85-88 | from the setup: object -> clip. Object -> screen stays in vf1-vf4 all the time |
| 96, 97 | material: tag; ALPHA (register 42 in 97.z), 97.y = lit, 97.w = blended |
| 98, 99, 100 | two registers without effect; 100.y = share of the light |
| 101 | GIF tag of the corners (PRIM, registers) |
| 104.. / 260.. | the two input buffers of kinds 0 1 2 4; 104 / 188 of kinds 3 5 6 (BASE 68h, OFFSET 9ch / 54h in front of the program) |
| 96.. / 248.. | input buffers of a shadow with bones, 96 / 320 without (OFFSET 98h / e0h) |
| 656.. (290h) | shadow: bones, 4 columns each |
| 736 | x = layers of the picture, z = rows of one layer (5 x its frames) |
| 737-739 | GIF packet with TEX0; 740 tag, 741 + layer: ALPHA of the layer |
| 745 + z x layer + 5 x frame | frame: {x0,y0} {x1,y1} {u0,v0,1} {u1,v1,1} {tint r g b a} |
| 896-899, 900 | shadow: object -> screen kept; place of the packet, strips left |
| 3b0h.. | packet at the start; 3b2h..: light of each element |

**Setup** (364200:047-0cd): V = view x world -> 77; screen x V -> vf1-4; clip x V -> 85. If 14.w is not 0, lamps and spots are carried from
the world into the object's own space (083-0ab); the direction 37 always (07f-084).

**Input buffers and the material overlap** (material 96-109, batch from 104 on). Harmless: rows 102-109 are not read by these programs.

## 2. Input of a batch

Start: first batch of an object at 0dc, all others at 103. Output buffers take turns (0eb-0ee, 107-10c).
Batch: one head row and three rows for each element. At most 48 points and pieces of kind 1, 24 of kinds 2 and 4, 18 of kinds 3 5 6 (`Particles_AllocatePackets`).

| row | content |
|---|---|
| head | x = elements, all pieces counted; z = pieces of each particle |
| +0 | place x y z in the object's space |
| +1 | colour r g b a as decimals, 128 = 1.0 |
| +2 | kinds 3: turn, width, height, frame (whole number). Kind 6: turn, tilt, size, frame. Kinds 2, 4: x = half the width; kind 4 frame in w. Kinds 0, 1: not read. Kind 5: see 4 |

Head of an object (0dc-102), the same in all seven: packet 1 = FBA, TEST. Packet 2 = ALPHA and ZBUF: row 66 (no depth) if 15.y **or** 97.w, else 65.

## 3. Colour, the same in all seven programs (pairs of program 3)

```
if 97.y (lit), once for each object (1e7-1f7):
    row13.rgb = row19 + 100.y * (row5 + row6 + row7 + row8)       a particle has no normal: all lights count full
    14.x = 0
if 14.w != 2 (183-1b0):   14.x != 0 -> colour stays as it is, NOT limited (186)
                          else colour = clamp(colour * row13, 0, 255), all four numbers
if 14.w == 2 (1dd, 1f8, 222, 1b1):
    L = row13                                                       alpha of L is that of row 13
    if 14.y:  for the 3 lamps      L.rgb += lampcolour * reach / |lamp - p|
    for each of the 14.z spots:    d = |spot - p|;  c = max(0, axis . (spot - p) / d)
              L.rgb += spotcolour * max(0, (c*c - n.x) * n.y * n.z / d)     n = row 34 / 35
    colour = clamp(colour * L, 0, 255)
```

There is no "facing" term and no end of the reach: a lamp falls off with 1/distance only. The EE decides which lamps get in.
Kinds 3, 4, 6 then: `colour = min(colour * tint of the frame, 255)` (6: 16c, 170; 7: 13d, 141; 9: 18f). Kinds 0 1 2 5 have no tint.
Last: FTOI0, cut off (not rounded) to whole numbers.

## 4. The corners

```
corner(v):  s = Screen * v ;  c = Clip * v ;  Q = 1 / s.w                       v in view space, w = 1
    XYZF.x y = trunc(s.xy * Q * 16)    12.4 bits, middle of the picture near 2048
    XYZF.z   = trunc(s.z * Q * 16)     24 bits from bit 4 on, so z itself; NEAR = LARGE
    fog 15.w == 0:  F = 255
        15.w != 0:  F = clamp(a + b * Q, 0, 255)       a, b = 68.z, 68.w;  255 = no fog.   + 2048 sets bit 15 = ADC
    out(c)   = |c.x|, |c.y| or |c.z| greater than |c.w|
ADC (bit 15 of word 4 = "this corner closes no triangle"):  point: out. Line: first of a strip, or one of the last 2 out.
    Triangle strip: the first two of a strip, or one of the last 3 corners out.
```
Nothing is cut at the edge: a triangle with one corner outside is **left out as a whole**. ST is sent times Q: S = u*Q, T = v*Q, Q (GS divides for each pixel).

### Points (3) and line through the pieces (4)
`corner(object -> view * place)`, done in one step with vf1-4 and 85-88 (119-135; fog 13a-15e). Registers RGBA, XYZF. Kind 1: FCSET ffffff marks the start of a strip (11b, 133).

### Lines (5) and streaks (7): a band
```
p[i] = View * place of piece i
D = first: p0 - p1 ;  last: p[n-2] - p[n-1] ;  between: .5*(p[i-1]-p[i]) + .5*(p[i]-p[i+1])     only x and y, z = 0
D = D / |D| * halfwidth[i]                          halfwidth = row +2 .x of the piece itself; EFU ERLENG = 1/length
A = p + ( D.y, -D.x, 0) ;  B = p + (-D.y,  D.x, 0)          then corner(A), corner(B)
```
7: 143-156 first, 176-1af between, 1b0.. last. So the side is square to the line **as seen in x, y of the view space** (depth of the line is not used).
The band keeps its width in space, its ends are cut straight. Corner A and B of a piece share w.
Picture (7 only, 127-142, 16e): u = u0 at A, u1 at B; v = v0 + (v1 - v0) * i / (pieces - 1). Frame and tint of the **first** piece count for the whole band.
Each piece has its own colour (gouraud), so a tail fades smoothly. Only layer 0 of the picture is drawn. One piece alone is not allowed: 1 / (pieces - 1) divides by 0, and the counter of the middle pieces starts at -1, so the loop runs 65,535 times and writes over the memory of the unit. The disc has one such streak: file 1538 (decimal), fourth particle piece (at byte 829024 of its block; a copy in 4062). It has no picture either (+14 = 0), so it looks like a leftover.

### Pictures (6)
```
p = View * place ;  t, w, h, f = row +2 ;  frame f of layer L
for (X,U) , (Y,V) in the order (x0,y0) (x1,y0) (x0,y1) (x1,y1):                 (155-166)
    x' = p.x + cos t * w * X + sin t * h * Y
    y' = p.y - sin t * w * X + cos t * h * Y                                     z, w as p   (15e-174)
    corner(x', y', p.z) ;  u = u0 or u1 as X,  v = v0 or v1 as Y
```
x0 y0 x1 y1 of the frame are places round the middle, so a picture need not lie in the centre. w and h stand at the picture's own axes (first scale, then turn).
The turn: cos t = sin(pi/2 - t); both angles are brought to -pi/2..pi/2 (11d-131, 150-165) because ESIN is only right there. A port takes sin and cos.
`736.x` layers: the whole batch is sent again for each, with the frames of that layer and its own ALPHA (133-137; vi4, the layer, goes up by 1, vi3, its first frame, by 736.z).

### Leaves (9)
```
t, a, g, f = row +2 = turn, tilt, size, frame                                   (15a-18c)
x' = p.x + g * ( cos t * X + sin t * cos a * Y)
y' = p.y + g * (-sin t * X + cos t * cos a * Y)
z' = p.z + sin a * Y                                          the size g is NOT in the depth (17a: only turned part is scaled)
```
Like kind 6 otherwise, with layers and tint. Upper and lower edge have different w, so perspective comes out right.

### Bending (8)
Like pictures, but X, Y = -r, r with r = row +2 .w **as a decimal** (14d-161), no frame, no tint, no layers, no fog (F always 255).
```
S = 38.x * width  * c.x + 39.x * c.w ;   T = 38.y * height * c.y + 39.y * c.w ;   Q = c.w        c = clip place of the corner (180, 18a, 199, 1ab)
```
So the GS reads the screen copy at `middle + factor * size * place on the screen (-1..1)`: the picture behind, pulled from the middle of the **screen** by the particle's size.
r = the extra number of the file (+21c, with a random part from +220), which `Emitter_Emit` puts into the fourth number of each new particle. `Particles_SetScreenCopy` 2023b0 tells the store "one picture that stays" (+57 = 1), and that branch of `..._StepPictures` passes the fourth number on unchanged; only a moving picture writes a frame number there. So kind 5 works in the code: a square with half side r x size. Two traps: pieces of a tail get 0 there and are not seen; the store with a program (151d20) needs its second version (2154c0). The disc never uses the kind.

## 5. Faults of these programs (a port should not copy them; none was seen in a picture so far)

| where | what happens |
|---|---|
| 3 pair 142, 4 pair 14e | with fog the first corner of a batch gets a colour that was never loaded (first load: 143 / 14f) |
| 4 pair 166, 171 | with fog FCSET comes after the CLIP of the next strip: from the second strip on two corners get ADC, so the first section is missing |
| 5 pair 170 before 177-17a (fog 238) | pieces in the middle of a line take x, y of the **next** piece with their own z. Lines with 3 or more pieces are bent. 7 does it right |
| 9 pair 274 before 275 | with fog the first corner of every leaf gets the fog of the second, not limited, and **no ADC**: a stray triangle from the leaf before to this one (tested: 60 corners without ADC in place of 40) |

## 6. Bodies of shadows (a)

**Idea:** every triangle that looks along the light is made into a closed prism down to the ground. Its faces count in the top 4 bits of the picture's alpha:
+1 for a face towards the camera, -1 for one away, only where the depth test (GREATER) passes. A point on the ground inside a prism passes only the near faces. The count begins at 7; 8 and more = shadow.

Start 0dc (first batch), 0de (others). Setup 1e7-21d: rows 5-8 := View x pressed, times screen; 1-4 := the same times clip; 896-899 := object -> screen;
37 := row 20 (the lamp's place in the object's space) if 14.w = 1.

**Head of a batch** (the format of meshes): 0.y = where the corners start, 0.z = strips, 0.w = where the lengths of the strips are, 2.y = corners.
Row 5 = up to four steps, one after the other, row 4 = a table for each (281-296, jump to 249 + number):

| number | step |
|---|---|
| 0 | nothing (seen in animals and things without bones) |
| 2 (298) | one bone: p = B[0] p.x + B[1] p.y + B[2] p.z + B[3]; the bone's address (290h..) stands in w of the place |
| 4 (2bc) | two bones: B = B1 * y + B2 * w of the table row {address 1, share 1, address 2, share 2} for each corner |
| 6 (2dd) | normals are whole numbers / 4096 (not used here) |
| 8 (305) | places are whole numbers / 16, normals / 4096 |

A corner = 4 rows, the place is row 3; picture place and normal are not read.

**For each triangle i of a strip** (0eb-0fb first, 0fc-1dc loop; the lengths are corners, two less = triangles):
```
i even: A, B, C = s[i], s[i+1], s[i+2]        i odd: A, B, C = s[i+1], s[i], s[i+2]        (11e-124)
N = (B - A) x (C - A) ;   l = row 37 (sun, way of the light)  or  A - row 37 (lamp)
draw it only if N . l >= 0                                       (108-114, FSAND 2 = sign, 4 pairs later)
```
A' B' C' = the three pressed on the ground (matrix 5-8). One strip of 10 corners: **A B C C' A A' B B' C' A'**

| corner | closes | stands for | left out (ADC) if | palette 1 (-1) if, else 0 (+1) |
|---|---|---|---|---|
| 2 C | A B C | the face itself | never | n < 0 |
| 3 C' | B C C' | side BC | next triangle also drawn, i even | n >= 0 |
| 4 A, 5 A' | C C' A, C' A A' | side CA | next also drawn, i odd | n < 0; 5 = as 4 |
| 6 B, 7 B' | A A' B, A' B B' | side AB | the one before also drawn | n < 0; 7 = as 6 |
| 8 C' | B B' C' | side BC | as 3 | n < 0 |
| 9 A' | B' C' A' | the bottom | never | n >= 0 |

n = z of (second - first) x (third - first) of these three corners on the screen (17a-182 and so on, FMAND 20h). Because the side between two drawn neighbours is left out, one strip gives one body.
ADC as well when one of the last 3 corners is outside, or x or y of the 4th last (mask 3fffff, 17c). When clipped this way, palette 0 is sent.

**Each corner sends** (tag row 12, registers 42eeh): TEX2_1 = row 40 (palette 0) or 41 (palette 1); TEXFLUSH; ST; XYZF.
Corners 5 and 7 send register 62h (LABEL, no effect) instead. ST = (x * 38.x - 39.x, y * 38.y - 39.y), Q = 1, x y = screen place: the pixel reads **itself**.
The texture is the picture as T4HH = the top 4 bits of alpha. Palettes (328e00, `GsMemory_LoadPalette1e`): palette 0 gives n + 1, palette 1 gives n - 1, modulo 16; colour is shut off by the mask 00ffffff.
No RGBA, no fog, no vertex colour. Before and after: `ShadowBody_BuildPacket` 22d770 (alpha to 70h; then a dark rectangle where bit 7 is set).

## 7. What was tested

A small interpreter of the unit (delays of vf, Q, P, flags, delay slots) ran the original code with memory of saved states of our engine; the formulas of this page in plain decimals next to it.

| what | result |
|---|---|
| real carriers of 20 states: 27 of kind 3, 4 of kind 4, 2 of kind 6; 1,860 corners | place within 1/16 (cut off), z within 2e-5, colour equal, ADC equal, fog within 1. The leaves lay outside the picture: only ST, colour, ADC compared |
| kinds 0-6 forced on 3 real batches with invented sizes, 2, 3 and 5 pieces, each plain / fog / lamps + spots / lit / lit + lamps | equal, after the faults of section 5 were put into the formula. One left-out corner behind the camera differs in fog |
| shadow: 8 bodies of figures and animals, 402 prisms, all 10 corners | place within 1/16, ST, ADC, palette: no difference (one body lay outside: ADC, palette only); bones within 1e-5 |
| the same body with a lamp, with two bones, with whole numbers | equal |
| 1,270 points inside prisms | nearest face always +1, farthest always -1, sum 0 |

Not tested: a picture with more than one layer; numbers as a real console gives them (interpreter rounds like a PC). Real batches of kinds 0, 1, 2, 5: none usable in the states.
A branch right behind FCAND / FMAND / FSAND sees the new value (behind an integer instruction it sees the old one): with the old value the prisms get senseless holes, and the translator of our engine does the same.

## 8. For a port

1. Work in view space: corner = View * place + offset in x, y. Kinds 3 and 6 fit one instanced quad; 2 and 4 need the place of the piece before and after.
2. Order: object light -> limit to 255 -> times tint -> limit to 255 -> cut to whole numbers -> texture x colour / 128 -> fog -> blend. The two limits matter for bright fire.
3. Alpha 128 = 1.0, up to 255 = nearly 2; an 8-bit colour with 255 = 1.0 must be doubled, and limited only after the texture.
4. x y of the view space: the turn is counted with the signs above (a growing t turns against the clock on the screen, for y points down; `radiata-godot/docs/bridge.md` found the same).
5. Triangles near the edge vanish as a whole on the console once a corner leaves the clip box. The box is larger than the picture (drawing.md 5), so real clipping looks nearly the same.
6. Nearer = larger z. F 255 = clear.
7. Shadow: a stencil buffer does it: +1 front faces, -1 back faces where the depth test passes, start 0, shadow where > 0. No normals needed; only the triangle's own plane. The 4 bits overflow at 9 layers; a stencil does not.
   Camera inside a prism breaks the count (true on the console too, by the same reasoning: likely).
8. Lamps in the per-particle mode have no end of reach: take the EE's choice of lamps with them.

## 9. Open

- Why rows 98, 99 send a harmless PRIM.
- Row 14.w = 0 differs from 1 only in the setup (lamps are not carried over).
- 40.w in the shared part (364200:08f, 09b) can make row 37 a place; for meshes 20c770 writes it from the light list (+3d4: 1 set by 1e4b40, 0 by 1e55b0). Particles and shadows never set it.
- A line (kind 2) with 3 or more pieces is never made from the files of the disc (all 17 have 2 pieces), so the bent band is never seen.
