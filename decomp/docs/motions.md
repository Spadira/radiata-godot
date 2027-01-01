# Motions

Everything that moves by a plan and not by physics is one kind of file: a walk cycle, a cutscene camera, a fading spell, a door, a face. "FAS" pieces, 87,149 on the disc, 28,247 different ones.

    python tools/py/motions.py FILE               # the motions in a file of the disc
    python tools/py/motions.py FILE N             # every track of number N
    python tools/py/motions.py -pose FILE N T     # all values at the time T
    python tools/py/motions.py -check FOLDER...   # reads all below the folders

A motion belongs to no figure. It has names, and what it moves is looked up by name in the scene tree of whatever plays it (`Bip01 L Hand`, a lamp, a camera). A name that isn't there is left out. So motions fit every figure with the same bones.

**Time** counts in 1/60 seconds. Fields of the player and of an order (repeats, begin, end, speed, glide, marks): [fields.md](fields.md), "6. Motion player". Which motion follows a wish such as "walk": [actors.md](actors.md), "Motions".

## The file

The piece `FAS` comes first and holds the nodes; behind it stands `HFAS`, the table of contents. All places are counted from the start of `FAS`.

`HFAS`, from its data (+10h) on:

| offset | meaning |
|---|---|
| 0 | number of nodes |
| 4 | number of tracks, all nodes together |
| 8 | 9. Anything else is refused; 52 different ones on the disc have 8 (in room files 284, 301, 540-544, 675-694, 887, 947, and in the file of person 156), there the places of the nodes begin at +10 |
| c | length, float |
| 10 byte | 1: worked out in full (nearly all). 0: the quick way (`Motion_ApplyQuick`), which ignores the rules for before and after, but only for places, turns and sizes with vector+, turn+, turn++, turn8 and turn12 keys; all other kinds are worked out in full there too, and so is every time below 0 (while it glides in). In the motions of rooms (`Room_Update`) the byte is not looked at |
| 11 byte | 1 in very few (88 of 28,247 different ones). Copied to +70 of the motion. Not 0 = a player that hangs on this one reads the file again for its own figure instead of sharing the tracks (`Player_ShareMotion`, `Player_ShareSecond`) |
| 20 | place of each node |

Node, 20h bytes, its tracks right behind it:

| offset | meaning |
|---|---|
| 0 | name, 16 bytes |
| 10 | marks. The game reads only 10h; the others say which values the tracks have: 1 place, 2 turn, 4 roll, 8 size, 40 hangs on, 80 number for the program, 400 colour of the room, 800 fog, 1000 angle of view, 2000 lamp, 4000 face. 10h: `Motion_Apply` and `Motion_ApplyQuick` leave its tracks out. They are played by those that ask for them one by one (`Motion_ApplyTo`, or a curve asked through `Motion_FindTrack`): doors, turning parts, light and fog of a room. The game also sets and clears the same mark while it runs (`Motion_StopNamed`) |
| 14 half | number of tracks |
| 18 | sum of the letters of the name (signed bytes), to find it faster. 0 in a few: then the game adds them up itself |

Track, 10h bytes:

| offset | meaning |
|---|---|
| 0, 1 bytes | what holds before the first and after the last key, see below |
| 2 | which axis, for the kinds that move only one: 0 x, 1 y, 2 z |
| 3 | which value of the object (hex), used when one track is looked for: 0 place, 1 turn, 2 size, 3 to 5 the same one axis at a time, 6 roll, 7 opacity, 8 what it hangs on, a a number for the program (kinds 28, 29), b shift of a picture, c which picture, d colour, e colour one at a time, f opacity in it, 10 angle of view, 11, 12 strength and colour of a lamp, 16 face change, 17 moved texture, 18 to 1a tint (all, one colour, opacity), 1b palette blend, 1d to 4d particles, 5c to 6b warps, 6e to 71 shift of the pictures, 1c the number at which a particle is over, 74 and 75 first picture of a particle and how many more, 7b stiffness of hair, 81 to 87 winds that blow hair, 89 the box for hair, 90 its flat wall. e0 to ef belong to the scene and need no object: e0 colour of the room, e2 colour of the fog, e4, e5 where it is full and where it begins. From f0 on: the size of a collision shape of the figure (RTA piece), f0 to f3 = its words +0, +4, +8 and +1c |
| 4 half | kind: what is set, and in which form the keys are |
| 6 half | number of keys |
| 8 | distance to the next track |
| c byte | 1: set only once, when the motion starts. While the time is below 0 (gliding in) it is set every time |
| d byte | 1: names instead of keys (kinds 25-27). 2: belongs to a picture or face of the object |

Then for some 16 bytes that say which one: kinds 30-36, 62-64 and 76-78 when byte d is 2 (30-36: two marks of the picture; 62-64: the number of the face shape; 76-78: two marks and the number of the palette blend), and all with a value from f0 on (the number of the shape). Then the keys. The tint (68-75) and the moved texture (65-67) have byte d = 2 but no such words; with byte d = 0 a tint track finds nothing to colour and does nothing (1,189 of the 1,649 tracks of kind 68 on the disc).

## Keys

| form | bytes | content | between two keys |
|---|---|---|---|
| number | 8 | time, value | straight |
| vector | 16 | x y z, time | straight |
| turn | 32 | time, -, -, -, quaternion | shortest arc, even speed |
| number+ | 16 | time, value, in, out | curve |
| vector+ | 48 | x y z, time; in; out | curve |
| turn+ | 32 | time, in, out, -, quaternion | shortest arc, uneven speed |
| turn++ | 48 | time, -, -, -, quaternion, second quaternion | arc of arcs |
| turn8 | 8 | x y z, time as 16-bit numbers | as turn. x y z / 32768, w = sqrt(1 - x² - y² - z²), never negative |
| turn12 | 12 | the same with 24 bits, / 8388608 | as turn. None on the disc |

u = share of the way from key a to key b, 0 to 1:

    curve:  a + (b - a)(3u² - 2u³) + a.out · u(1-u)² + b.in · u²(u-1)
    turn+:  the arc at  3u² - 2u³ + a.out · u(1-u)² + b.in · u²(u-1)
    turn++: arc(arc(a, b, u), arc(a2, b2, u), 2u(1-u))

With one key the value never changes (except on the way to it after a glide, rule 6). "Shortest arc": when the product of the two quaternions is below 0, the second is taken negative; less than 0.01 radians apart the four numbers go straight; the result is always made 1 long. turn++ does not look for the shorter way. That is the normal case: most tracks of a figure only say where a bone sits.

**Before and after** the keys: n = the whole number of (time - first key) / (last key - first key), cut towards 0, before the first key one less. n not 0 = outside, and the time is put back by n lengths. So the time of the last key itself counts as outside already (n = 1): with rule 1 it shows the first value, not the last. With rule 3 odd n run backwards.

| number | what |
|---|---|
| 0 | the first or last value stays (nearly all) |
| 1 | from the start again |
| 2 | the same, but the last stretch leads to the first value. In turn+ keys the share of that stretch comes out wrong, below 0 ([original-bugs.md](original-bugs.md)) |
| 3 | back and forth |
| 4 | goes on straight. Straight keys: along the line through the first two or the last two keys. Kinds with curves, turn8 and turn++: from the first keys (with curves: slope out / (time of key 1 - time of key 0)), by a slip also behind the last key ([original-bugs.md](original-bugs.md)) |
| 5 | from the start again, added on top of the last round. For turns the game does it wrongly: turn and turn+ put on the turn of one round 2, 4, 8 ... times (2 to the power of the rounds) instead of 1, 2, 3 times, turn8 and turn++ add the four numbers of the quaternion. Right only when a round ends where it began. 31 turn tracks on the disc have the rule |
| 6 | only before: from the value the object has right now to the first key. This is how one motion glides into the next |

6 is in none of the 28,247 different motions of the disc. The player sets it (`Motion_GlideFromHere`, 00229b90): the present value of every bone becomes a key at minus the time the change takes, and the motion starts at that time. It does so for kinds 0-24, 30-35, 37-47, 62-72, 76-78, 309 and 336. 189-308 and 310-323 get their own first value as start key, so they stand still until 0; the others keep their rule. Two slips of the game: 12-15 (one axis) start from the roll (+214) instead of the present angle or size, 76-78 from the share 0 to 1 although the keys are percent. The start key has the slopes 0 (`Player_Next` hands over no motion before); the first key keeps its own slope in, taken for the length of the glide. In turn++ the second quaternion of the start key is 0 0 0 0, not the present turn (`CurveTurnSmooth_SetStart`). Values the new motion has no track for stay as they are.

## Kinds

Most values have two or three kinds: the first for a value that is only put in place (its keys have a form of their own: the one with curves in 0, 3, 7, 16, 19, 22, 30, 33, the straight one in 37, 42, 45, 48, 51, 56, 59, 62, 65, 68, 73, 76, 249, 252, 255, 258), then one with straight keys, one with curves. In 79 and 82 all three colours are set by one vector with curves, 80, 81, 83 and 84 set one of them. Pairs are straight, curves. In the table: number of the kinds, what they set, and about how many tracks of the disc do it (some copies counted twice).

| kinds | sets | tracks |
|---|---|---|
| 0, 1, 2 | place (x, y, z) | 1,847,000 |
| 3, 4, 5, 6, 309, 336 | turn | 1,846,000 |
| 7, 8, 9 | size | 4,100 |
| 10-11, 12-13, 14-15 | place, turn (three angles), size, one axis each | 4,400 |
| 16-18 | roll of a camera or lamp around its line of sight (+214) | 300 |
| 19-21 | roll for "looks at" (27) | - |
| 22-24 | opacity of the whole object | 1,800 |
| 25, 26 | what it hangs on, by name; 26 with times: a weapon changes from the back to the hand. In the last 1/60 s before the change the other tracks of the thing are taken at the whole time, without its fraction. A name that the model lacks is looked for in the model it hangs on | few |
| 27 | looks at an object, by name | - |
| 28, 29 | a number for the program to ask for; the motion itself sets nothing with it. Asked by the story script (`Cmd36_ActorAsk`, 002cf910, question 14: the answer is the number + 0.01, cut to a whole number), by `Motion_Freeze` and the talk portraits (node `BustupBase`, nearly always), for the parts of a room by `Cmd45` (its keys are the stops of a door, `Room_PlayPartOne`), and by `Room_Start`: for `WLD_` parts it is how many degrees they turn about y in 1/60 s, for `FocusDepth`, `LFlareStr` and `LGlareStr` the lens values of the room | 30,600 |
| 30-32 | shift of a moving picture (`PictureScroll`), in texels: axis 0 sideways (+2f0), axis 1 downwards (+2f4). Without effect in its mode 2, where the shift comes from the camera | 16,800 |
| 33-35, 36 | which picture; 36: picture = time | 1,100 |
| 37-39, 40-41 | colour of the object | 1,900 |
| 42-44 | opacity in that colour | 3,000 |
| 45-47 | angle of view (camera) | 280 |
| 48-50 | strength of a lamp | 630 |
| 51-53, 54-55 | colour of a lamp | 160 |
| 56-58, 59-61 | angles of a spot, inner and outer | - |
| 62-64 | how much of a face change (percent), see formats.md of radiata-godot, "Kind 41" | 162,800 |
| 65-67 | shift of a moved texture (mesh modifier 5, `ScrollTexture`), in widths and heights of the texture: axis 0 sideways (+40), axis 1 downwards (+44) | 600 |
| 68-70, 71-72, 73-75 | tint of a mesh: colour and opacity | 4,800 |
| 76-78 | share of a palette blend (percent): how far the colours of a picture have gone towards their goals | 11,500 |
| 79-81 | colour of the room | 180 |
| 82-84 | colour of the fog, which is also the colour of the sky (+540 of the camera). Kind 84 can not be used: the loader has no curve for it and refuses the motion | 105 |
| 85-86, 87-88 | fog: where it is full, where it begins (nodes `FogFar`, `FogNear`) | 210 |
| 91-188, 261-278 | particles: values of an emitter (particles.md has the offsets). 261-264 number of drawing kind 5 and its random part, 265-270 first picture, how many more, how far apart, 271-278 the two numbers of kind 6. Kind 263/264: 264 also writes the first picture (a slip) | 4,000 |
| 89, 90 | the number at which a particle is over (+30 of the store, method 44): seconds, rounds, height, or the distance already squared | - |
| 189-216 | what particles bounce off and are pushed by: 189-192 half width and depth of the rectangle, 193, 194 its or the ball's friction, 195, 196 how much of the speed is given back, 197, 198 radius of the ball, 199-202 air (the part that grows with the speed, the constant part), 203, 204 mass of the pull, 205-210 even push and its random part, 211-216 wind in a tube, its random part, its radius | - |
| 217-248 | what bends the picture: 217-232 disc or ring (waves, twist, inner and outer radius, colour and opacity inside and at the rim), 233-244 rectangle with waves (sideways, up and down, half width, half height, colour, opacity); 245-248 a projected picture: where the middle ray hits it, 0 = its middle | few |
| 249-251, 252-254 | shift of the pictures, across and down | 16,000 and 16,500 |
| 255-257, 258-260 | the same for the second shift (+7d8, +7dc), which counts for the corners marked for it | 4,100 and 4,400 |
| 279-280 | how strictly hair and cloth follow the plan instead of the physics (+20: 1 = no physics, 0 = quite free; nodes `SpConDyn..`) | 3,600 |
| 281-323 | 281-290 radius and length of the bodies hair may not enter, 291-304 winds that blow hair (strength, random part, radius of the tube), 305-308 half sides and size of the box, 310-313 half width and height of a rectangle that hides what is behind it, 314-323 flat walls for hair (half sides; +214, which is added to +1c of a point that touches it) | few |
| 324-331 | size of a collision shape (one number each, value f0 to f3 above). For a ball it is the radius, and the test multiplies it by the largest scale of its node in the world | few |
| 332-335 | light from two sides: colour on the side turned against its direction (+370), colour on the opposite side (+380) | - |

The full list with every offset is `Motion_SetValues` (002203f0), the longest function of the game.

## Curves in memory

Each track gets an object that works out its value. All kinds share the methods 0 to 30 (14eba0 in methods.txt). From 31 on every kind goes its own way, so the same number means different things:

| curve | 31 | 32 | 33 | 34 | 35 | 36 | 37 | 38 |
|---|---|---|---|---|---|---|---|---|
| number | add a key (plain numbers) | change | insert | start key | back to the pool | | | |
| number+ | add a key | change | insert | start key | add a key (plain numbers) | change | insert | start key |
| vector | back to the pool | | | | | | | |
| vector+ | add a key | change | insert | start key | back to the pool | | | |
| turn+ | back to the pool | | | | | | | |
| turn++ | add a key | change | insert | start key | | | | |
| turn8 | add a key | change | insert | | | | | |

turn: 31 back to the pool. turn12: 31 to 33 as with turn8. A port that only plays needs none of these but the start key.

## Playing

`Player_Advance` (0028cbb0) once a round: time += (+9c) x (+d4, the speed of the order that runs) x step (37f330, 1 = 1/60 second), then `Motion_Apply` (or the quick way, see byte 10) for every track. The player object: +94 the motion, +98 time, +9c speed, +a0 the motions waiting, +304 a second motion laid over the first. What happens when the time reaches the end (>=) is below. Along with it runs a script (+218) that says when blows, sounds and the like happen: [motion-scripts.md](motion-scripts.md).

One round, in this order:

1. The time moves on. If the step is 0 nothing at all is done.
2. Over is a motion when its time is at or past its end (+d0), or when the next order says "at once" (bit 0 of its +4). An order that does not say so waits until the running motion has no repeats left (+c8 = 0) or is one without end (-1), and then for the end of the present round of it. +c8 = n: played n + 1 times.
3. Every label of the motion script with time before < label <= time now is done, at most up to the end. A label can itself ask for the next motion: `Player_Queue` marks that (bit 5 of +c6; for an order "at once", or when none was waiting), and `Player_Advance` looks at the mark right after the label. Only an order that says "at once" (bit 0 of its +4) is then taken in the same round. One without that bit (ring was empty) is not taken now: the motion runs on and the order waits for its end as in step 2; but the mark still ends the reading of labels in this round, and WhenEnded is called once: the labels behind this one are left out, and so is what the round had left over up to the time now; only when the motion had reached its end in this very round (and no order "at once" waited before the label) the time past the end is kept and added: time = -glide + (time - end). So order 03 of command a0 at label 21, done at time 22 in a fight, shows the next attack at minus its glide in that very round, not one round later.
4. Over, and an order waits: `Player_Next` takes it. The rest of the time is dropped, so the first picture of a glide shows exactly the old pose. Over, and no order waits, but a wish chooses the next motion only now (`MotionPlayer_WhenEnded`: the two halves of the walk in turn, standing after an attack): the rest is kept, time = begin - glide + rest. A port that drops it here too walks too slowly. Over, and repeats are left: time = begin (+cc) + the rest that was too much. Over, and nothing follows: the last pose is set once more, then the player is empty (`Player_Stop`), and the figure stays as it is.
5. If a new motion or round has begun, 2 to 4 again for it, in the same round. The second motion (+304) comes after the bones of the first, also when no first one runs: it is set at the time it had before this round, and only then moved on. So it is one round behind the first.
6. The bones.

The end of an order: 0 or more than the length = the length; a motion of length 0 counts as 1 long. An order with a begin that is not 0 never glides (`Player_Queue`). A glide of g starts the time at -g and leads to the FIRST key, then the motion runs from 0. It runs by the speed of the new motion: at speed 2 it takes g / 2. The ring holds eight orders; "at once" empties it first.

A value that something else also sets (hair and cloth by physics, a head that looks at someone) is overwritten afterwards.

**The way over the ground.** The node `MoveBox` of a motion is not a bone. Its place and turn go to a node of the player (+140), and what counts is the difference from round to round:

    way of the round  = (place now - place before), turned about y by minus the angle MoveBox has now
    turn of the round = inverse(turn before) x turn now

They stand at +1a0 and +1b0 and are handed to the actor when the bits 0 and 1 of +91 are set; the way is meant in the axes of the figure. The speed is in it already, as the time ran by it. When a motion starts or begins again the place before is forgotten: the way up to the end and the way from the beginning on are added, the jump back does not count. A `MoveBox` with a track of kind 0 (place) or 3 (turn) has no way or turn at all, only the kinds with keys that change count.
During a glide (time below 0) the way comes from a speed: from the way of the last round / step at the begin of the glide straight to a speed of the new motion, read at the time the OLD motion had reached, not at the start time of the new one (slip, original-bugs.md) (0 without a way); each round adds the mean of the two speeds at both ends of the round x the time that passed. A glide length below 0 means: glide just as long, but stand still.

## How sure this is

* **Form of the file:** all 69,085 whole motions read; every track ends exactly where the next begins, and the number of tracks agrees with the head. In 325 different motions (1,649 tracks) three lists of keys stand one behind the other, each from the start on; they are not copies, some times differ. In 113 more tracks the last key lies before the one ahead of it.
* **Values between keys:** 25 saved states with running motions, every bone of place and turn compared with the tool's result at the player's time. Of about 120 players 101 agree in every bone. In the others 1 to 4 bones differ, mostly hair, cloth and heads, and in one that was just changing from one motion to the next, 27. Compared like this: vector+, turn+ and turn8 with more than one key. The other forms are read from the code only.
* **Kinds:** what they set is read from the code and compared with the fields of the classes; which node names carry them, with the disc.
