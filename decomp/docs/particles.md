# Particles

Fire, smoke, dust, sparks, halos, falling leaves, most of a spell: all of it comes from one system in the engine. Three objects work together:

| object | type | what it does |
|---|---|---|
| emitter | 151620 (158190: one that adds to it) | brings new particles to life, at a place in the scene |
| store | one of 15, see below, or one the program of the scene makes | keeps the living ones and moves them |
| carrier | 157a80 | draws what lies in the store. Several emitters can share one |

How a particle becomes corners on the screen, for every kind: [vu1-particles.md](vu1-particles.md).

## Effects as figures: sparks, spells

Most effects of a fight are figures of their own (persons 4001 to 4299) whose model holds emitters and meshes and whose motion switches them. `Figure_Create` (293550) makes one with place, turn and size and starts its motion. With "stay" 0 it goes by itself as soon as BOTH are true: the motion is over and none of its particles is left. A port that deletes it at the end of the motion cuts the smoke off.

**The spark of a hit** (`Fighter_TakeHit` 2039b5f0) stands at the place of the blow (+320 of the one hit), turned about y by the direction of the blow + half a turn. None when it missed. Which one, the first that fits (table 203f1cb0; figure 4001, motion set 1, motions decimal): the effects of the blow ask for it: figure 4064, motion 1; critical: motion 8; guarded: motion 3; guard broken: motion 4; else the figure and motion of the attack itself (+1e, +20), nothing if one of them is 0. The guard spark is coloured by the guarded hits in a row: 0.3 0.4 1.3 (blue), 1.0 0.55 1.0 (pink), from the third on 1.7 0.4 0.2 (red). Then its four numbered parts are turned about z by chance, once. A volty blast makes no spark either: its hits skip this part.

    python tools/py/particles.py FILE [N]        # what the particles in a file of the disc do, in words
    python tools/py/particles.py -check FOLDER   # reads all below a folder

**Checked:** all 2,561 particle pieces in the files of rooms and persons (the bundles hold 1,563 more, 4,124 in all, decimal) (1,740 different ones, counted by their bytes from +10 on) fit. Of 49 emitters running in 12 saved states 46 have exactly the numbers of a file;
their stores have its size and its rule for the end. For 193 living particles the opacity came out as the rule below says.
The rest is read from the code, which matches the game.

## In the file

A piece `LCTP` (PTCL backwards): tag, size, distance to the one before, distance to the next, then from +10 on the numbers. Their places are the table `FIELDS` in `particles.py`;
`Particles_Create` (234340) hands them out. The scene tree has a node of kind 0a for each, which gives its place.

**Random parts.** "a with b" always means a + b x random - b / 2, random from 0 to 1. So b is the whole width, not half of it. Exception: the pushes (wind and the even push) add the half instead of taking it off, so theirs lie between a + b / 2 and a + 3 b / 2.
**Units.** 100 = 1 m, y points down, seconds, radians, colours up to 255.

## Birth

`Emitter_Update` (1fed00), every picture: `rest += rate x time x (r + (1 - r) x random)`, r = "even" / 100. For each whole number in `rest` one is born. If the store is full, none is. A new one takes the next free place after the one given out last, going round at the end of the store. Drawn is always in the order of the places, never by distance or age; the order counts where particles that mix lie over each other. With +6d of the file set none is born while the carrier is out of view, but only once the first +a0 seconds are over.
Rate 0 = only when somebody asks: a script, or another emitter. Those that find no place in a full store are lost, they are not made up for later; nor is the time an emitter rested unseen. While the game stands still (37f340 = 0) nothing is born and nothing moves. The emitters inside models are of the class 158190: they also rest while they are hidden. A motion switches them on and off by the rate (tracks 91 to 188, [motions.md](motions.md)).

**Where** (+75), half sides or half axes at +ac, +b0, +b4 (x, y, z). With height 0 (+b0) balls and cylinders become a flat disc or ring:

| | | |
|---|---|---|
| 0 | a point | |
| 1 | a box | each side to and fro |
| 2, 4 | a ball | 4: added to the circle |
| 3, 6 | the skin of a ball | +b8 = how thick, as a share of the radius (half of it inside, half outside) |
| 5 | a cone along its own y axis, tip in the emitter | +ac the whole opening angle, +b4 (not +b0) the height; negative = upwards |
| 7, 9 | a cylinder | 9: added to the circle |
| 8, 10 | its wall | +b8 = how thick, as a share of the radius |
| 11 | corners of a mesh | +e4 = how far off it along the normal, then spread in a ball with the half axes +ac; a random corner of a random piece each time (+1d4: only of the marked pieces; the last piece is never chosen unless it is the only one) |

For 1, 2, 4, 5, 7, 9 and 11 +b8 draws them together: share = 1 - e^(-b x random^2); 0 = simply random from 0 to 1. The share counts for each side of a box alone (its sign is a coin), for the distance from the middle in a ball and round a mesh corner, for the radius only in a cylinder (its height is always even), and for the opening ANGLE in a cone (height even from 0 to +b4, radius = height x tan(half of the angle x share)). In a ball that is not even either, there are more near the middle and more near its y axis: the direction is one angle even from 0 to 360 degrees round y and one even from 0 to 180 degrees from the y axis (x = sin t cos r, y = cos t, z = sin t sin r, each times its half axis and the share; but with height 0 (+b0) there is no t: x = cos r, y = 0, z = sin r, times half axis and share, so the flat disc reaches out to share x half axis and the flat ring is a real ring). The same for the skin of a ball and round a mesh corner.

**Speed** (+e9):

| | |
|---|---|
| 0 | fixed |
| 1 | each side with its random part |
| 2 | cone along its own y axis: two whole opening angles, towards x (ec) and towards z (f4), speed f0 with fc. With a = ec x (random - 1/2), b = f4 x (random - 1/2) and v = the speed drawn: x = v sin a, y = v cos a cos b, z = v sin b (not brought to the length v: a = b = 30 degrees and v = 100 give 50, 75, 50). y points down, so upward sprays have a negative f0 |
| 3 | all directions, speed 104 with 108: one angle even from 0 to 360 degrees round y, one even from -90 to +90 degrees up and down; x = v cos up cos round, y = v sin up, z = v cos up sin round. So more fly along the y axis than evenly over a ball |
| 4 | away from the middle, speed 104 with 108; 10c makes it grow with the square of the distance d: times (1 + 0.01 x 10c x d x d) |
| 5 | round the y axis, speed 104 with 108: at the place (x, y, z) from the middle, length 1, the speed is (-z, 0, x) x speed (up and down not 0 but y itself, at most 1 unit a second), so slower for those high above or below the middle |
| 6 | cone round the normal of the corner (only with shape 11): the same numbers as 2; along the normal v cos a cos b, to the two sides v sin a and v sin b. A POSITIVE f0 flies against the normal, into the mesh; away from the surface needs a negative one. |
| 7 | as 4, but the height has a speed of its own (f0, fc). The way to the middle is still measured in all three directions, so those far above or below fly aside more slowly |

Place, speed and acceleration go through the whole matrix of the emitter, its SIZE included (its own and that of the figure it hangs on): in a figure twice as large the particles are born twice as far apart, fly twice as fast and brake twice as hard. The size of the pictures (+1bc) and the width of lines are not scaled by it. +13c (speed) and +13f (acceleration) say "as in the room": then neither turned nor scaled. With shape 11 the matrix of the MESH takes the place of the emitter's for all three; only when another emitter gives the place, the way from the given place is turned and scaled by the emitter's OWN matrix (speed and acceleration still by that of the mesh). A particle is kept in the space of its CARRIER. With +6b = 1 the carrier takes place, turn and size of the emitter each picture and hangs on the same parent, so all living particles move along with the figure or bone. With 0 it stays where the file put it and hangs on nothing: the emitter moves with its bone, the particles stay behind in the room. +13d adds the share +138 of the emitter's own speed. +13e: the particle begins with speed 0; the speed drawn still goes to: the head start (it moves the particle on and lays the tail), the emitter called at its birth, AND an acceleration that is a share of the speed (+140 = 2), so such a particle starts from 0 and is pushed with share x drawn speed. An acceleration would still set it moving, and the emitters called at its death or again and again get this speed, not the one drawn. +88 spreads the new ones along the way the emitter has moved since the last picture. Particle i of n (from 0) gets i / n of the way back from the present place to the last one, without chance; in its first picture the emitter has no way and no speed yet. +87 is something else: it moves all of them on by +8c times the way the EMITTER makes in 1/60 s, not the particle.

**Acceleration** (+140): fixed, with random part, or a share of the speed. The share is worked out once at birth and then stays, so a negative one brakes evenly and, if the particle lives longer than 1 / share seconds, sends it back. It is the share of the drawn speed plus the speed given by another emitter; the emitter's own speed (+13d) is in it only together with +13c.

**Colour** (+143) and its **change a second** (+1cc): fixed, with random part, or by the distance from the middle (the second number for each 100 units). The change itself changes: by a number (+1f8), or by a share of itself (+1cd = 1).

With a random part each of the four numbers gets a random number of its own. The colour is not limited at birth, only by the first step. The share (+1cd) is worked out once, from the change drawn at birth.

**Weaker away from the middle** (+1d0 the colour, +1d1 the opacity): times h / (h + d), with +1d2 times h x h / (h x h + d x d); d = distance of the birth place from the middle, h = +210. With +1d3 also by the angle to the emitter's own y axis: times (c x c - o) / (i - o), kept from 0 to 1, c = cosine of that angle (0 when the place lies above the middle, since y points down), o and i = squared cosines of HALF of +218 and of half of +214.

**Circle** (+76): two angles, their speed and acceleration, a radius in three directions, its speed and acceleration. It is added to the way. Place on it, first angle a = up and down, second angle b = round: x = rx x cos a x cos b, y = ry x sin a, z = rz x cos a x sin b. Each picture first the angles and radii go on by their speeds, then the speeds by their accelerations; the difference between the new and the last place on the circle is added to the place. At birth only the shapes 4, 6, 9 and 10 put the whole place on the circle on top; with the others the particle starts where it was born and only takes the differences.

**Turn, size**, their change a second, and the first picture (+248, +249 further ones at random, +24a apart) belong to the ones drawn with pictures. There is one number for the size, for width and height alike; only +1aa = 1 throws the two apart, each with a random number of its own (2 = one for both). Each picture turn += its speed x dt and size += its growth x dt, then it is drawn; nothing limits them, so a size that shrinks below 0 turns the picture inside out and it grows again. The first picture is +248 + +24a x (a random whole number from 0 to +249).

## Life

Each picture, in this order (dt = time of the picture):

    place  += speed x dt + what the circle has moved
    colour += change x dt            (kept from 0 to 255)
    way    += speed x dt             (from birth, for the end)
    speed  += acceleration x dt
    change += its change x dt
    age    += dt

The order counts: after a time t the colour has got change x t + its change x t x (t - dt) / 2. A port that runs at 120 pictures a second gets a little less from it, not enough to see. Emitters are worked out before the stores in the same picture, so a new particle has already made one step when it is drawn for the first time. In each picture come first turn, size and moving picture, then the tail (its first piece takes the place of the particle before the step), then the lines above.

**The end** (+68, number at +98): 0 after so many seconds, 1 so far away from the start (in a straight line; with the circle for the stores that circle), 2 when opacity falls below 1, 3 after so many rounds of its pictures, 4 when it is that deep in the room, 5 when it hits something (never comes: nobody puts in the object that is asked for this). Not every store knows all: those that stand still (work 0) take none of them, those that only move (work 1) not 2, points and lines not 3; then the particle never ends.
2 is by far the most frequent (2,425 of 2,561). The test comes after the step, with "at least" (seconds, distance, depth). Whoever is over is still drawn in this picture and is gone in the next. Rounds (3) are different: they are looked at before the step, a particle goes when it has MORE rounds than the number (cut to a whole one; 0 = after one round), is not drawn any more and calls no other emitter. So the first picture of the next round is still seen for one picture of the game. A picture of a single frame counts no rounds: with it a particle of this kind of end never goes.

**Others that follow.** One emitter can call another: at each death (+6f, 64 times in the files of rooms and persons), at each birth (+78, 18 times), again and again from every living one (+81, 16 times); one of the 64 and two of the 16 name node 0, that is nobody. The disc only ever passes on the place, twice the colour too, and at four of the births nothing; speed, acceleration and circle never. The place given takes the place of the other emitter's own (its shape is laid round it, turned as that emitter is turned); speed, acceleration and circle are ADDED to its own. They are given in the axes of the room but added BEFORE the called emitter's own matrix is applied, so an emitter that is turned or scaled turns and scales the given speed and acceleration, too (not with its +13c, for the acceleration +13f); the colour is a factor, 255 = unchanged, for the opacity 128. What is not passed on it takes from its own settings, the place too. "Again and again": the first call comes a whole +90 seconds after birth, and after each call the clock is set back to +90, what was over is lost; the speed passed on is times +94. At a death and at a birth it is passed on whole. Order in one step: end test, call at the death, then the call "again and again", which one that has just ended still makes when its clock is at 0. At a birth place and speed are passed on as they are before the head start and without the place on the circle. Bits say what is passed on: 1 place, 2 speed, 4 acceleration, 8 colour (does nothing for "again and again": the colour given is always 0, see original-bugs.md); at a birth also 10 circle, 20 its speed, 40 its acceleration (hexadecimal).

**The emitter's own end** (+1cf): it emits for +208 seconds and is gone after +20c, or, once those seconds are over, as soon as none of its particles was drawn any more.

**Head start** (+1f, number at +60): 1 moves the new particle on by its speed x number / 60 (the speed in the axes of the emitter, NOT turned with it unless +13c) and lays piece k of the tail k steps of 1/60 s back on its way, so lines are there in full length at once; pieces drawn as pictures lie there, too, but still have size 0 and appear one after the other, one in 1/60 s. 2 moves it on just the same, but lays the whole tail at one point, the number (as a distance) out in the direction of the particle's place seen from the ORIGIN OF THE ROOM, turned BACK by the emitter's own turn, counted from the middle of the carrier. Only for an emitter that stands in the origin and is not turned is that the direction from the emitter.

## How they are drawn (+1d)

0 points, 1 and 5 never used on the disc, 2 lines, 3 pictures turned to the camera, 4 streaks, 5 bends what is behind, 6 leaves. 2,361 of 2,561 are pictures. Lines and streaks are bands: HALF their width, in units of the room, is +20 of the file (the same number that is the margin for the test of being seen); every piece has the same. Turn and size of the file do not count for them. The registers and the lists for the drawing unit: `bridge.md` of radiata-godot.
A **tail** (+1c = pieces) repeats a particle where it was before. A particle with a tail is worked out in whole steps of 1/60 s, as many as the picture has, at most 4 (more are lost); only the last is drawn. So piece k lies where the particle was k/60 seconds ago, with the colour it had then; turn, size and picture number are one step newer from piece 2 on (piece 1 has those of 1/60 s ago, piece k from 2 on those of (k - 1)/60 s ago, so pieces 1 and 2 are alike; neither has those of the particle now); with +2d = 2 or 3 its opacity is k x +34 less, not below 0. At birth all pieces lie on the particle, with turn, size and picture number 0. Pictures: after s steps the pieces from s + 2 on still have size 0 and are not seen, so the tail grows by one piece in 1/60 s. Lines and streaks: a piece k has no width before step k (with a head start of 1 they have it at once). In slow motion, and at more than 60 pictures a second, a particle with a tail is too fast: its steps are the whole part of the time that has passed, but at LEAST one, each a full 1/60 s. With game speed 0.5 it flies twice as fast as those without a tail; a port at 120 pictures a second has to step the tails only every second picture.

## The stores

One class for each case, chosen by `Particles_CreateStore` (2329f0). All have the same 47 methods, `Particles<case>_...` in `functions.txt`:

| does (+1e) | points and lines | pictures |
|---|---|---|
| 0 stands still | 154540 151890 1543a0 | 154130, streaks 153f90 |
| 1 moves | 153d20 | 153ab0 |
| 2 and changes colour | 153840 | 1535d0 |
| 3 and circles | 153360 | 1546e0 |
| 4 as 2, and is pushed and bounces off things | 1531c0 | 153020 |
| 5 has a program | 152f50 | 151d20 |
| 6 special | 1546e0 | 1546e0 |

The store: +c most, +10 pieces, +14 the particles, +1c bit map of the used ones, +20 tails, +30 number for the end (for kind 1, distance, its square; for particles with a program the age from which on every wait of the program counts as over; the program itself ends them), +4c kind of end (1 more than in the file), +48 +50 emitters to call.
A particle: +10 place, +20 colour, +30 speed, +40 acceleration, +50 way and age, +60 change of colour, +70 its change, +80 to +e0 the circle.

## Programs

Kind 5 gives each particle a list of commands, 14h bytes each: number, then four decimals. 42 commands: set speed, acceleration, circle or colour, wait for a time, a distance, a bounce, the ground, call another emitter, end; the names are in `particles.py`.
**The disc uses it once**, with four commands. It is there and works, so a mod could use it.

## Trails of weapons

A band between two nodes of a model (edge a, for example the hilt, and edge b, the point), not made of particles. Only script command 37 begins one (24 times on the disc, in 9 scripts, all of effect figures 4034 to 4270, none of a fighter); a blow has none unless its effect figure brings one. Usual look when none is given (380fa0, start-up): 4 pieces of 8 steps, no picture, adds (blend 1), colour 808080 along edge a, 404040 along edge b. **All 24 of the disc bring a look of their own:** a picture, blend 1, the SAME colour along both edges, and (pieces x steps, decimal) 4034 6 x 1, 4069 18 x 1, 4110 30 x 1, 4182 8 x 3, 4194 17 x 1, 4256 28 x 1, 4259, 4264 and 4270 26 x 2. It stands in the command's number behind the two names: low byte pieces, next byte steps, upper half blend, bit 40000000 (hex) = layer 7.
* Each picture both places are added as the newest pair, relative to the figure's place; when the figure moves, the old pairs stay where they are in the room.
* The pairs lie as many points apart as a piece has steps (usual look 8, on the disc 1 to 3; with 1 there is nothing in between and the curve does nothing). Through the last four pairs goes a curve for each edge, with equal times. Slope at an inner pair = half the difference of its neighbours, at the newest nearly (-3 p0 + 4 p1 - p2) / 2; exactly (-1.4286 p0 + 1.8571 p1 - 0.4286 p2), and at the second pair -0.4762 p0 - 0.0476 p1 + 0.5238 p2 instead of half the difference. The points between are worked out for the newest TWO stretches, so a stretch is corrected once and then stays.
* Opacity falls evenly from 160 at the weapon (128 = full) to 160 / (pieces x steps) at the end, times the opacity of node a.
* A pair is marked as seen while node a is shown and its opacity is above 0; a section is drawn only when both its ends are marked. When the marks stop the trail runs out in as many pictures as it has pieces (4 with the usual look, 6 to 30 on the disc). With "leaves by itself" it is removed at once instead, as soon as that opacity is below 0.001.
* It is drawn from both sides, without light, in layer 7 (usual look, and 4034, 4182, 4194: 12 of the 24); the other 12 go into the layer for blended things.

Only the particles with a program (kind 5) and kind 4 are also pushed and bounced, by nodes of their own in the scene tree: Order for kind 4: all pushes are asked with the place and speed from BEFORE the step; then the lines of "Life", with speed += (acceleration + pushes asked for each particle) x dt. A push that is the same everywhere (+210 = 0) is different: acceleration += push x dt, and it stays in the acceleration, so it grows from picture to picture; bounces come last, one body after the other, each with the place the one before left. What a bounce does to place and speed stands below the table.

| node | |
|---|---|
| 0b, 0c | bounce off a rectangle, off a ball |
| 0d, 0e | the same push everywhere, with or without a random part |
| 0f | air: a brake, each axis on its own: - speed x (a + b x amount of the speed) |
| 10 | pull towards a point, weaker with the square of the distance; the number is a mass, times 6.6725903e-7 (the digits of the real constant, but 10,000 times as large); 25 is added to the squared distance |
| 11 | wind in a round tube |

**Bounce.** n = direction out of the body, f = friction, b = share given back, v = speed: new speed = (v - (1 + b) x (v . n) x n) x (1 - f). The friction takes from the whole speed, not only along the surface. Rectangle: n = its own y axis turned round (up). It is touched when the old place was at most 1 behind the plane, the new one is on it or behind it, and the new place laid straight onto the plane is within the half sides; there the particle is put. When the rectangle has moved since the last picture and the old place fails this test, it is tested once more against the plane of the last picture (the new place always against that of now). Ball: touched when the new place is inside; n = direction from its middle to the point halfway between old and new place, and the particle is put on the skin in that direction. Nobody asks whether it was on its way out already. A body that moves adds its own speed along n x (1 + b) x (1 + b), before the x (1 - f). **On the disc** the scene trees hold no rectangle and no push at all (no node of kinds 0b, 0d to 11), only four balls: one in file 1538 (decimal; node 17 lists it; a copy in 4062) and three in file 2344 (node 3). So pushing is never seen, bouncing hardly ever; the 52 pieces of kind 4 mostly have an empty list.

## For a port

- The kinds 0 to 4 are 99.9% of all. Birth, the six lines above and the rules for the end are enough; one shader can do it.
- +14 points to an entry of 30 bytes (hex), form of a material: kind 0 = the "FIS" piece follows, kind 4 = an earlier picture of the same file (+28 = way to its data), kind 1 = looked for by two numbers. Behind the picture stands "FISP" with the frames.
- Tails: +56 of the store (+1d5 of the file) says how they lie: 0 along the way the particle came, 1 where the points were put at birth, 2 straight: all further points lie at one place, in the direction of the particle seen from the middle, +44 (+64 of the file) from the middle. +24 of the file stretches the tail, 1 = as flown: only in what is drawn, after the step, piece k is put at (drawn place of piece k - 1) + (kept place of k - kept place of k - 1) x +24, piece 0 = the particle after its step. +2d of the file (0 to 3) goes to +4d of the store; with 1 each piece has colour AND opacity of its own (from +38 to +48) and does not get weaker, with 3 only red, green and blue are its own; with 2 and 3 the opacity is that of the particle, less +34 for each piece. In rooms and persons 0 stands 3 times, 1 211, 2 2,207, 3 140 times.
- +5c: for which lamps it counts (+590 of the carrier, light.md). +6d with +a0: after so many seconds nothing is worked out any more while nobody sees it. +6e goes to +aec of the carrier as it is: 0, 1, 2, 3 = drawing layer 1, 5, 2, 3 when it is blended. +6c with +9c: far from the camera fewer are drawn (all are still moved; the distance is the depth of the carrier's place in front of the camera, not of each particle); from the distance +9c on every 2nd, from twice that every 4th, from four times every 8th, from eight times every 16th. Counted are the living ones in the order of their places, the first is always drawn; whole particles with their tails are left out. When one in front dies, others are drawn than before. +58: share of the light. Special ones (6) move like kind 3: the scene gives them an ordinary emitter and the store that circles, whatever +1d and +28 say. The disc has none.
