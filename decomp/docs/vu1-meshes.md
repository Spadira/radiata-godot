# The mesh programs of VU1: 0, 1, 2, b, c, d and the shared part 364200
Figures, rooms, everything solid. `python tools/py/vu1.py 0` lists a program. How a mesh gets there: [drawing.md](drawing.md) section 5; where the lights come from: [light.md](light.md);
particles and shadow bodies: [vu1-particles.md](vu1-particles.md). Addresses `047` are instruction pairs (hex) of program 0 unless a program is named.
Rows are rows of 16 bytes in VU1 data memory, **decimal**; `top` = start of the present batch. `x y z w` = the four words of a row.
Marks: no mark = read in the code; **[T]** = also run in an interpreter and compared (section 10); *likely* = a conclusion.

## 1. In short
Corner -> decode -> bones -> (shine, shift of UV) -> light * colour -> screen, fog -> strips -> extra layers.

| program | light from two sides (b-d) | corner outside the clip box |
|---|---|---|
| 0, b | no / yes | **no test at all** (no CLIP instruction in it) |
| 1, c | no / yes | triangle is cut exactly |
| 2, d | no / yes | whole triangle is left out |

Choice (20bb90): byte `+66` of the object = 0 -> 0; else 1 if model data `+3f` is set, else 2. With `+3d7` in the light list: b, c, d.
So `+66` = 1 means "may touch the border". Program 2 is the usual one there; +3f was set on 3 of 9,298 meshes; on the whole disc on 188 of 39,021 (different files).  
Entries: `047` once per mesh; `0cf` sends the registers for loading a picture into graphics memory (50 to 53, 5 rows at 96); `0dc` first batch (also sends FBA and TEST, rows 17, 18);
`0ee` a batch with new material; `110` a batch with the same material.

## 2. Memory
BASE = 96, OFFSET = 98h with bones, e0h without. Two input buffers and two output buffers are used in turn.

**Camera, rows 48-71** (from camera +5c0, written by 1b4a90)

| row | what |
|---|---|
| 48-51 | View: room -> camera, one row of the matrix per row |
| 52-55 | Screen: camera -> screen, **one column per row** |
| 56-59 | Clip: camera -> clip box, columns |
| 60 | x zoom, y 1.414*zoom, w = depth limit for cutting (+3c4) |
| 61-64 | clip box -> screen, columns |
| 65, 66 | ZBUF_1 with and without depth write |
| 67, 69 | GIF tags for 1 and 2 registers |
| 68 | y = minus the roll of the camera (no mesh program reads it); z = fog a (+548), w = fog b (+54c) |
| 70, 71 | CLAMP_1 values for the extra layers |

**Mesh, rows 0-46** (from mesh +220; row i = mesh +220 +10 +16*i; written by 219430, 20c770, 20e820, 20e430, 20cc20)

| row | what |
|---|---|
| 0 | 255 four times: upper limit of a colour |
| 1-4 | lamp j: direction **towards** the lamp, room space, one lamp per row |
| 5-8 | lamp j: colour, already times the object's colour |
| 9-12 | World: object -> room, matrix rows, shift in w |
| 13 | object colour rgb, w = opacity |
| 14 | x = 1: object colour is all ones; y = 1: three point lamps; z = number of spots 0-2; w = 0: only lamps per object, 1: also per corner, 2: only per corner (unlit mesh, +3e = 0); the program itself asks only for not 0 |
| 15 | y = no depth write; w = fog on |
| 16 | x = ALPHA_1 of the projected picture and y = second word of its GIF tag (copied to rows 15.x and 18.y of the batch); z = +1/-1 and w = 0/1: mirrored object |
| 17, 18 | FBA_1 and TEST_1 as (value, register) |
| 19 | ambient light, already times object colour |
| 20-22, 23-25, 27 | point lamps: places, colours, radii (27.x y z) |
| 26 | fourth line of the matrix of lamp colours (rows 23-26), not read |
| 28-29, 30-31, 32-33 | spots: places, axes (from the lit side **towards** the lamp), colours |
| 34-35 | spots: x = c1^2, y = 1/(c0^2-c1^2), z = radius. c0, c1 = cosines of inner and outer cone |
| 36 | x y = the two output buffers (190h/210h with bones, 220h/2d0h without); z = projected picture on; w = its alpha |
| 37 | direction or place of the lamp for the relief layer; 40.w = 1: a place. The setup turns it into object space and writes it back; a PLACE comes out right only when 14.w is not 0 (the branch at 083 jumps over 09b-09d). No file has a relief |
| 38, 39 | xy scale and middle of the screen copy; zw two shifts of UV |
| 40, 41 | xy = texture registers of the projected picture; 40.z = 20h: nothing on corners whose normal looks away from the projector, 0: there too (behind the projector there is never anything); 41.z = 1: mesh is blended |
| 42, 43-46 | projector: place in object space; matrix columns |

Made by the program: 47 empty GIF tag; 72-80, 85-92 products of the setup; 81.w next output buffer; 82-84, 93-95 the last three corners (programs 1, c; elsewhere 93-95 keep the lamp directions during 65c);
380h light per corner (results from 382h), or the cut polygon; 3b0h, 3d8h work area for cutting. Programs 1, c also write over 43.x (place of the strip tag), 44-46 and 76 (registers saved while cutting). Bones: 290h, 4 rows each (columns), room for 60.

**Batch, from `top`**

| row | what |
|---|---|
| 0 | y = first corner row, z = number of strips, w = 21 (row of the strip lengths) |
| 2 | x = 1: new material; y = number of corners |
| 4, 5 | four codes for extra work (row 5; 0 ends the list) and the row of the numbers of each (row 4) |
| 7-10 | GIF tag and registers. 8: x = ALPHA_1, **y = kind of light 0-3**, w = no depth write. **9.w = power n** |
| 11 | shine numbers s: x ambient, y diffuse, z shine |
| 12, 13 | GIF tags for strips and for cut polygons (registers 412h = ST, RGBAQ, XYZF2) |
| 14 | x = sides: 0 front only, 1 both, 2 both, **but front only when 41.z = 1** (14.x + 41.z = 3) |
| 15-19 | registers and tags of the second layer. 15.y (of the batch) height of the relief |
| 20 | x, y: 1 = projected picture / extra layer still to do. The program sets them to 0 |
| 21.. | one length per strip |

Corner = 4 rows: normal, UV, colour, place.

| row | number format |
|---|---|
| normal | float; int /4096 with codes 6, 8 |
| UV | int /4096; z = 4096 = 1 |
| colour | int 0-255. **80h = 1.0** for the texture product and for opacity (GS rule) |
| place | float; int /16 with code 8; w = address of the bone (code 2) |

## 3. Setup, once per mesh (047-0cd) [T]
```
VW   = View * World          M = Screen * VW          C = Clip * VW
Wn   = World 3x3, every ROW made length 1             (04b-066)
L[j] = transpose(Wn) * row(1+j)                       lamp direction in object space
eye  = -transpose(VW 3x3) * VW.shift                  camera in object space
point and spot places p' = transpose(World 3x3, columns made length 1) * p - transpose(World 3x3) * World.shift    (only if 14.w)
```
All light is worked out in **object space**. `eye` and the lamp places are only right when World has no scaling.
A port may work in room space; the pictures differ then only for scaled objects.

## 4. Decode and bones
Codes run in the order of row 5 before anything is drawn (4f2-509, table at 488).
```
code 6  (7a2)  N = int/4096
code 8  (7ca)  N = int/4096, P = int/16                                             [T]
code 2  (75d)  B = bone(P.w)                                                        [T]
code 4  (781)  B = bone(a1)*w1 + bone(a2)*w2      row per corner {a1, w1, a2, w2}   [T]
               P = B * (P, 1)      N = B3x3 * N
```
Bone number = (address - 290h) / 4. **N is not made length 1 afterwards**, so a blend of two bones gives slightly darker light. Weights are used as
they are; the program does not make their sum 1. Bones give places in object space; World follows. Files usually have `8 4` or `8 2`.

## 5. Light (50a-5bc; tables 551 and 539) [T]
Notation: `N`, `P` corner; `V = unit(eye - P)`; `p(x) = x^(2^n)`, done by squaring n times; `A` = row 19; `Lc[j]` = rows 5-8.

**5a. Lamps per object, j = 0..3**
```
kind 0   light = object colour (row 13).  With 14.x = 1 and 14.w = 0 colours are not touched at all, opacity neither
kind 1   light = A + sum Lc[j] * max(0, N.L[j])
kind 2   light = A + sum Lc[j] * p(max(0, N.L[j]))
kind 3   light = A*s.x + sum Lc[j] * ( max(0, s.y * N.L[j]) + p(s.z * N.(L[j] + V)) )
```
Kind 3: `L + V` is not made length 1, and the shine is not cut at 0 before the power. n is at least 1 here and in kind 2: the loops square first and count afterwards (5dd, 5f7), a 0 would turn 65,536 times. A lamp behind the corner can therefore shine too.  
**5b. Programs b, c, d: lamp 3 is the light from two opposite sides of the light list (+360, +3a0).** Its cosine is **signed**: it takes light away on the far side. Never a power, no shine.
In kind 3 its factor is `s.x` instead of `s.y`.  
**5c. Lamps per corner, only if 14.w is not 0; added to 5a** (kind 0: added to the object colour)
```
point lamp i = 0..2, if 14.y (632, 65c):   U = (p - P) * r / |p - P|^2              so |U| = r / distance
   kinds 0,1,2   + Pc * p(max(0, N.U))                                              the power n counts for 0 and 1 too
   kind 3        + Pc * ( max(0, s.y * N.U) + p(max(0, s.z * N.(U + V))) )
spot i < 14.z (6a2, 6c7, 6ec):   u = unit(p - P)   c = axis.u   f = r / |p - P|
   cone = 0 if c <= 0, else clamp((c*c - c1^2) * k, 0, 1)                           k = row 34/35 .y
   kinds 0,1     + Sc * max(0, N.u * f * cone)
   kind 2        + Sc * p(max(0, N.u)) * f * cone
   kind 3        + Sc * ( max(0, N.u * f * cone) * s.y + p(max(0, s.z * N.(u + V))) * f * cone )
```
`r / distance` has no upper limit: nearer than r a lamp is stronger than 1. No end of reach either.  
**5d. Colour**
```
rgb = trunc(clamp(corner.rgb * light, 0, 255))        a = trunc(clamp(corner.a * opacity, 0, 255))
```
Clamped **once, at the end**, after the sum of all lamps. Light may be above 1. No rounding up. The texture product comes after that in the GS.

## 6. Screen, fog, output (127-1e4) [T]
```
s = M * (P, 1)      q = 1 / s.w
X = trunc(s.x*q * 16)   Y = trunc(s.y*q * 16)         12.4 fixed point, middle of the picture = 2048, y grows downwards
Z = trunc(s.z*q)                                      24 bits, LARGER = NEARER
F = fog on ? trunc(clamp(a + b*q, 0, 255)) : 255      255 = no fog, 0 = only fog colour
S,T,Q = (u, v, 1) * q                                 floats; the GS divides by Q
```
Fog goes with 1/w (not with depth in a straight line) and per corner. The GS then mixes: F parts colour, 255-F parts fog colour.  
Row to the GS: `X | Y | Z << 4 | F << 4, bit 15 = ADC`. ADC = "do not draw the triangle that ends here". The program adds 2048 to F, or writes 8ff0h.
Order per corner: ST, RGBAQ, XYZF2. One GIF packet per strip (program 0 may join all strips; the first two corners then carry ADC).  
There is no test for `w <= 0` in program 0: such corners give nonsense. It relies on `+66`.  
**Example** (state Al3): zoom 960; `X = 2048 + 960*x/w`, `Y = 2048 + 990.5*y/w`, `Z = -56.3 + 943721600/w`, near 60, fog a 87.7, b 645614.

## 7. Which triangles are drawn
**7a. Side** [T]. Tested when 14.x = 0 or 14.x + 41.z = 3. Triangle i (i >= 2) of a strip has corners a, b, c on the screen:
```
k = ((b-a).x * (c-b).y - (b-a).y * (c-b).x) * (-1)^i * (mirrored ? -1 : 1)
drawn if k < 0                      (y downwards; k = 0 is not drawn)
```
**7b. Border.** Clip box `|x|, |y|, |z| <= |w|` of `c = C * (P,1)`. Its x and y borders are about the **whole 4096 drawing area** (+-2045), not the picture;
the scissor does the rest. With a modern card: let the card clip, all of 7b falls away, and 7c is the only visible difference.  
Programs 2, d (140-1eb of program 2) [T]: one corner of three outside -> triangle not drawn.  
Programs 1, c (145-179, 391-4a7 of program 1) [T]:
```
one corner of three outside:
  mark the triangle ADC in the strip
  if screen z of all three <= row 60.w: done               (16c-174: far away, simply left out)
  polygon = 3 corners {clip place, (u,v,1,F), colour}
  cut against z = -w, x = -w, x = +w, y = -w, y = +w       in this order; there is no cut at z = +w
      t = |da| / (|da - db|)   new = a + (b - a)*t         all numbers in a straight line in clip space
  each corner: screen = rows 61-64 * place, q = 1/w, ST = uv*q, colour and XYZ cut off to int
  send as its own packet with tag row 13 (PRIM 5 = triangle fan), BEFORE the strips of the batch
```
Fog of a corner with w < 0 counts as 255 (164-16b; in program 2 at 189-1b2 and 1ca-1e8). F was made before cutting, so it runs in a straight line in clip space.
Front-only here is **raw 14.x = 0** (42f, 441); the case "2 and blended" is then not tested for cut polygons.  
**7c. What the original does visibly**
* Program 2 leaves holes: big triangles close to the camera vanish as a whole.
* Program 1 leaves out far ones that touch the border (row 60.w).
* A flaw in program 1, front only, fog on [T]: a fan corner that gets the ADC mark carries the fog **of the next corner** (462 loads the next
  row before 464 uses it). The first two corners get that mark by chance, from numbers left over. Do not copy.

## 8. Extra work: the codes
Files hold them in row 5. "Before" = changes the corners in place, then normal drawing. "After" = a further layer, drawn over the first
(1e5, table at 4ba) with the registers of rows 15-19. `E` = V, `R = 2N(N.E) - E` turned to room space with Wn.

| code | when | what | test |
|---|---|---|---|
| a / 18 | before / after | glow (25a): `rgb + p(max(0, E.G)) * strength * G.w * colour * tint`, G = own normal per corner, p with a count of its own. That count is at least 1. Code a adds it **before** the light is multiplied. Code 18 only changes the colours, it draws nothing itself: a code that draws (10, 12, 16, ...) must follow | [T] |
| c | after | shells (28e): places + step*N, colour + change (0..255), `count` steps, but only **count/2 drawings, rounded up**: after its step code c runs on into code e (no jump at 2ae), which makes a second step if the count is not used up. So one sees steps 2, 4, ... and the last | [T] real data  (and moves the UV by chance as e does, by z of the first row) |
| e | after | as c, UV also moved by chance each time, by -z/2 to +z/2 of its first row (2af); one step for each drawing, so `count` drawings | read |
| 10 / 12 | after | second layer, same UV (2e1) / own UV per corner (30b) | read |
| 14 / 16 | before / after | mirror ball (1f9), E = unit(eye) for the whole object: `q = sqrt(8(1-Ry))`, `ST = (Rx + q/2, Rz + q/2)/q` | [T] |
| 1a / 1c | before / after | the same with E per corner (22e) | [T] |
| 1e | both | double paraboloid (71d): `q = 1+Rz`, `ST = (-.46Rx + q/2, .46Ry + q/2)/q`; back half (338) the same with `q = 1-Rz`. **Overwrites N by (-Rx, Ry, Rz)**, so the light that follows is wrong or unused | front [T] |
| 20, 22 | after | relief (374, 372): UV moved along the lamp of row 37, by 15.y of the batch. 20 with the registers of the first layer (rows 7-10), 22 with those of rows 15-17; both are added (ALPHA_1 = 48h) without depth write, once (counter 16.w) | *likely* |
| 24 / 26 | before / after | mirror ball in camera space (3e3): `r = VW*R`, `q = sqrt(8(1-rz))`, `ST = (-rx + q/2, ry + q/2)/q` | [T] |
| 28 | before | copy of the screen (416): `c = C*(P + N*a.z)`, `uv = c.xy/c.w * row38.xy*b.xy + row39.xy + a.xy` | [T] |
| 2a | after | as 28, but the jump goes to 417 and **misses the load of row 38** (416): the scale is a leftover. A flaw | seen in test |
| 2c | before | edge opacity (746): `a = a.x + a.w * min(1, 1 + Nz)^2`, Nz = z of N in camera space | [T] |
| 2e | after | projected picture (441): `STQ = rows 43-46 * P`, alpha 36.w, 0 behind the projector (Q < 0) and, if 40.z = 20h, where N looks away from it | read |
| 30 / 32 | before / after | UV + 38.zw or 39.zw, chosen by its number 0/1 (476) | [T] |
| 34, 36 | after | UV + a shift per corner (3cb, 3c9), int/4096; 34 with the registers of the first layer, 36 with those of rows 15-17; added without depth write, once, as 20 and 22 | read |

No depth write (row 66 instead of 65) if mesh row 15.y or batch row 8.w is set (103-10b); for a second layer batch row 15.w counts instead of 8.w (2ee-2fa). Each layer has a counter so that it is drawn once: 20.x projected picture, 20.y extra layer, 16.w codes 20, 22, 34, 36; c and e count in .y of their first row.

**Programs 1 and c lack codes 24, 26, 28, 2a, 2e, 30 and 32**: their tables jump to an empty return (38f). A mesh drawn with them has no moving UV (30), no screen copy, no projected picture. A port should run the codes for every mesh.  It happens: 21 of the 188 meshes with +3f carry 30 (files 2264, 2295, 2309, 2314, 2336, 2341, 2347, 2351, 2391, decimal), so their UV stand still while they touch the border.

**In the files** (3 samples of the extracted disc, about 55,000 batches): none, `8 4`, `4`, `30`, `2`, `8 2`, `8`, `4 30 2c`, `8 4 30`, `4 14`, `16 30 2c`,
`8 4 16`, `8 4 10`, `4 c`, `8 30`, `6 30`, `30 2c`, `8 4 1c`, `c`, `10 2c`, `8 4 c`, `8 4 12`, `1c 30`, `12`, `10`, `6`, `1a`, `14`, `e`.

**Not in the samples:** a, 18, 1e, 20-2a, 2e, 32-36. In all 328,543 batches of the disc (each different file once): not a, 18, 1e, 20-26, 2a, 2e, 34, 36; but `4 28` in 184 of them, 32 in 32, and `2c` alone in 16. Also `4 e` (390), `4 10`, `4 30`, `c 30`, `c 2c`, `10 30`, `12 30`, `8 c`, `8 2c`, `8 10`, `8 30 2c` and `8 4 12 30` (2e and 1e may be put in by the game; not looked for).
Kind of light on the whole disc: 1 in 33,403 of 41,122 materials (81 %, 89 % of the batches), 0 in 7,711, 2 in eight (n = 10; piece 3 of files 286, 292 and 295); kind 3 never.

## 9. What a port must take care of
1. Order: bones -> light -> clamp to 255 and cut off -> texture. The texture product uses `colour / 128`, so up to 2 times brighter.
2. Clamp the light only at the end. Clamping per lamp gives wrong bright places.
3. Light is per corner. Per pixel looks smoother but is another picture (N not length 1).
4. Own light of a figure (b-d) is signed. A shader with `max(0, ..)` for it is wrong.
5. Lamp directions point **to** the lamp; spot axes too.
6. Fog from `1/w` per corner, F = 255 clear. To be exact, let the card interpolate F without perspective.
7. Front side depends on the number of the triangle in its strip and on mirrored; without strips turn every second triangle. "Sides = 2" is front only for a blended mesh. But the game never sets mirrored for a mesh (bit 0 of +797 is only cleared): the sign is always +1, also with a negative size. So the front is judged on the screen, from the turn the corners have there. An engine that turns the front round by itself for a matrix with a negative determinant shows the wrong side; about 600 (decimal) one-sided meshes of the disc are mirrored. Their corners are turned round in the file already (588 of the 589 that could be tested; the exception is `hanamizu01` in file 2212), so the original shows them from the right side.
8. Depth: larger is nearer, clear to 0, test "greater or equal" (see drawing.md).
9. Clip on the card instead of programs 1 and 2; leave out the holes and the fog flaw.
10. Shells and layers draw the same corners again: first the base, then each layer, batch by batch, not mesh by mesh.

## 10. What was tested
An interpreter of my own (stalls, delay of Q, flags) ran the real programs on memory built from saved states of the engine; plain Python formulas ran beside it.
It is not the hardware, and nothing was compared with a picture.

| test | result |
|---|---|
| Real batches, states Al3, Ap530: programs 0, 2; codes 2, 4, 8, 30; kinds 0, 1; fog; sides. 43,363 corners, 24,397 triangles | colours and fog equal; X, Y within 1/16; Z 2e-7 of the range; ST 1e-5; every draw mark equal |
| Real corners, made-up numbers: kinds 0-3, n 0-3, 3 point lamps, 1-2 spots, light from two sides, mirrored (programs 0, b) | colours within 1, marks equal |
| Programs 1, 2, c, d forced on Al3 | strip corners and marks equal |
| Cut polygons of programs 1, c (42 in Al3) and 1 (53 in Ap530) | number of polygons, number of corners, X Y Z ST colour equal; fog equal but for the flaw in 7c, which explains every difference |
| Codes a, 14, 16, 18, 1a, 1c, 1e, 24, 26, 28, 2c, 30, 32 put in by hand, about 300-400 corners each | equal within 1/4000 (colours within 1) |
| Code c in real data (Ew2, evx9), 108 batches | last place and alpha as the formula |

Corners with w < 1 were left out of the comparison of X, Y, Z, ST. The interpreter stopped on 3 meshes with broken chains (Ew2 two, evx9 one).

## 11. Open
Open: relief 20/22 in detail; codes e, 10, 12, 2e, 34, 36 only read. +25c is nothing but the opacity of the projected picture, 128 = full.
Lamps per corner, light from two sides, kinds 2 and 3, projected picture and mirrored objects did not occur in 102 states (9,298 meshes): what section 10 says of them comes from made-up numbers, the projected picture was only read.

The mark `+66`: in 7 states 48 of 60 seen meshes with 1 crossed the border of the box, and 17 of 174 with 0. Those 17 are not explained.
