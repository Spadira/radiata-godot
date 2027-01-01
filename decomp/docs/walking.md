# Walking: floors, walls, bumping into each other, falling

How a wish to move becomes a new place. The code is in 0028b000 to 002b4000; the floors are files of their own (`RLF2`, one for each of the 885 rooms).

    python tools/py/floor.py FILE                 # the pieces of a floor
    python tools/py/floor.py FILE X Y Z           # what is under a point, and how high the ground is there
    python tools/py/floor.py FILE X Z X Z         # is there a wall between two points
    python tools/py/floor.py -obj FILE OUT.obj    # the floor as a model for Blender

**Units.** One unit is a centimetre: gravity is stored as 980.665. Heights grow downwards.

## The floor file

| place | what |
|---|---|
| 0 | `RLF2`, u16 pieces, u16 points, u32 place of the points, u32 place of the list of places (doors) |
| 10 | the pieces, one after the other |
| points | 4 floats each. A corner has w 1. A direction (the normal of a triangle, only on the ground) is not of length 1: its length is the sine of the angle at the first corner; its w is minus the product with that corner, so do not tell the two apart by w |

Piece, 30 bytes, then its triangles, then its walls:

| at | what |
|---|---|
| 0 | u16: bits 0-2 the layer, 4-6 which of the three event numbers count, 8000 = switched off |
| 2 | u16 number of the piece |
| 4, 6 | u16 triangles, u16 walls |
| 8 | 3 floats: middle. All corners are relative to it |
| 14 | in memory: the part of the room it is fastened to. It moves with the place of that part, not with its turn, and is off while the part is hidden or less than half visible |
| 18, 24 | lowest and highest corner |

Triangle, c bytes: three corners, direction, then a 32 bit number. Wall, 4 bytes: two corners.

**Four layers.** The names are the game's own: it looks for parts of the room called `RLF_Normal`, `RLF_Event`, `RLF_Camera`, `RLF_Zone` with a number, and fastens the pieces to them.

| layer | name | what its number means |
|---|---|---|
| 0 | Normal | the ground, see below |
| 1 | Event | up to three script numbers, one in each byte. Stepping on it starts them (script kind 3) |
| 2 | Camera | which camera this area wants |
| 3 | Zone | overrides the event numbers. Not one on the disc |

**Number of the ground**

| bits | what |
|---|---|
| 0-3 | kind of ground, 0 to f: chooses sound, dust and prints of the feet (table 372380, 18 (hex) bytes each; values and sound numbers in [actors.md](actors.md), Footsteps). 7 leaves, 8 spores, 9 sand, a gravel, b slime, e and f water; 0 = no sound of steps |
| 6, 7 | 80 not set = open. 80 = closed. c0 = closed also to those who may enter 80: who is held in the air or let down (bit 5 of +c of the actor) |
| 8-15 | 0 to 4. 1 = stairs (166 rooms): who walks there at the slow or the middle pace (not at a run), within 60 degrees of straight up or down, changes to the motions for going up or down (`Person_WalkOnStairs` 381dc0); the way and the height are worked out as on any slope. 2 = open slope: some actors tilt with it (`Turner_Slope` 29ef70). 3 = nearly always water, 4 = rare; nobody who reads 3 and 4 was found |
| 16-23 | door number; door + 100 (decimal) on the ground right in front of it |
| 24-31 | filled in while playing: the piece |

**Walls are the borders between open and closed ground.** They are written out as a list of edges so that nobody has to search for them.

## Finding the ground

`Floor_Height` (00273000), the method everything uses. It starts 28 above the point given and looks at all pieces:

* the nearest ground below that wins; if there is none, the nearest above, up to 250 above the start, so 278 above the point;
* within a piece the first triangle that lies over the point counts. Exact height on the ground layer; on the others the middle between the lowest and the highest corner;
* events and zones count when they are within 50 of the feet, the camera layer when it is below;

* event numbers of several pieces over the same point are put together by OR, bit by bit, not listed one after the other. For the camera layer the nearest one below the start counts, without a limit;
* a room without a floor file is open and level everywhere;

* no ground: 14e0 of the room is 1.

What was found stays in the room (+1430) and is copied to the actor's body (+10 ground, +14 events, +18 camera).

**Lifts.** A piece fastened to a moving part of the room takes along up and down whoever stands on it, because the height is looked for anew in every picture: up by any amount the search still finds, down by less than 100 per 1/60 s. It takes nobody along sideways: `Body_StepRoom` does not add the way of the part. For that a script has to hang him on the part (command `26`, `Room_AttachActor` 273960).

## A step

Whoever wants to move an actor writes the way for this picture into +10 of the actor: motions, routes, a flight, the stick. Then `Body_Update` makes a place of it. **There are two versions**; flag dc (a fight is on) decides. How the stick becomes a wish: see [field.md](field.md), "Jack". The order of the parts in one round: see [actors.md](actors.md), "In the order of the updates".

**In rooms** (`Body_StepRoom`, 002a24f0)

1. Did he stand in somebody already before the step (at the place where he is, with the turn of the last picture)? Then nobody stops him, so that he can get out. Else, if he bumps into somebody: with bit 100 of his body he is put beside them, without it he stays where he is. If beside them he touches another one, he stays too. "He stays" means: x and z of the way become 0; walls, ground and height are still worked out. Who he bumps into is the first one in the order of the places in the list of actors, not the nearest. Two circles: he is put on the line from the other's middle through the wanted place, at the sum of both radii + 0.2. They touch only when their heights overlap too (a body reaches from its place upwards by its height). The one who is bumped into is not moved. After the walls (step 2) it is asked once more: if he touches somebody there, x and z of the way become 0 as well, and he keeps the old ground, door and events. His height (and +64 of the body) is then all the same that of the ground at the place he did not reach; on a slope or stairs he is lifted or lowered by that much.
2. `Floor_Move` (00272880): is the ground at the new place open? Then it is allowed, *and no wall is looked at*. If not, or if there is no ground at all, a wall between the old and the new place is looked for: first among the walls of the piece he stood on, and only when none is found there among those of the piece found at the new place. Other pieces are not asked. The first one in the order of the file is taken, not the nearest. Without a wall he stands still. With one:
   * steeper than 70 degrees against it: he stands still;
   * otherwise, with bit 100 of his body, he slides: from the point where he meets the wall he goes on by the distance from that point to the wanted place, at full length (not only the share along the wall), in the direction of the wall turned 0.15 radians away from it, back to the side he came from. If the ground there is not open he stands still; there is no second try.
3. Height: he follows the ground up without a limit of its own (it is found up to 278 above), and down as long as it lies less than +60 of his body (100, per 1/60 second) deeper. If it is deeper he keeps his height in this picture; the fall itself is begun in the next one by `Throw_Update` (see "Falling and being thrown"). While he flies +60 is 0: then he only stops at the ground, and walls still hold him.
4. Events under him are started. This happens in every picture he stands there, not only on entering. A script that may run only once at a time is refused while it runs (-3) and starts again when it is over and he still stands there.

**In fights** (`Body_StepFight`, 0029fda0)

1. Circles only. Heights do not count: whoever flies over somebody is pushed as well. Who overlaps others is pushed out, three rounds at most (bit 100 of his body). The direction is the sum of the ways from each one he overlaps to himself, not shortened to length 1 first (so the one further off counts more), and only the sum is brought to length 1. First round: he is moved along it by the deepest single overlap + 1. Second and third round, if he still overlaps somebody: w = (direction x way made so far, as a scalar product) - 2 in the second, - 4 in the third round; when w is below 0 he is moved by -w along the direction, so the part of his way that leads into them is taken off and 2 or 4 are added. If he still overlaps after that, he stays there and goes on to the walls. Without bit 100 he keeps his old x and z. Who holds his place (bit 4 of +68 of the body, value 10 hex) and has moved less than about 0.03 is not pushed at all. Fighters of one side pass through each other when one of them has the mark for it (bit value 8 of +ae of the fighter).
2. The walls of all pieces that are on are tested with the circle of the body. Only pieces of the ground layer count. They hold only from the inside: with the wall from its first corner a to its second corner b, inside is where (b.x - a.x) x (z - a.z) - (b.z - a.z) x (x - a.x) is above 0. A wall counts only when he came from its inside, and then when his way crosses it, or when he ends nearer to it than his radius (or exactly at it) and the line of his way (endless, not only the piece walked) meets it or one of its ends lies in the circle. When he moves less than 0.1 the crossing is not asked, and in place of the line of his way the foot of the perpendicular from him to the wall must lie on the wall Sliding: he is put at his radius + 1 in front of the wall, straight out from the wanted place; of several walls the one whose new place is nearest to where he came from, but a place level with its wall goes before one beyond the wall's end. From there he looks again. When the third look still finds a wall, or when the ground at the place found is not open (80 set, or no ground), he keeps the x and z he came from; so at most two slides count. Only when the ground there is not open either is he put back to the last place on open ground (+c0 of the body), its height included. Without bit 100, or while bit value 10 (hex) of +ae of the fighter is set, he does not slide but keeps his old x and z; if a wall touches him there too, or the ground there is not open, he goes back to +c0
3. Height: the ground is looked for from 200 above the place, and `Floor_Height` adds its 28: the nearest ground below a point 228 above him wins, so a bridge less than 228 above his feet lifts him up; if there is none, ground up to 478 above him is taken. He follows it up, and down when it is less than +60 of his body (100) deeper, here in one round, whatever its length.

**Shape of a body.** In rooms it comes from the figure's own node `MoveAtr`: a circle or a rectangle, with a height. Its middle can lie beside the actor and turns with him. In a rectangle the file has half the sides and half the height; before the exact test the circle round it (half diagonal + 4) is asked. Without one nobody bumps into it. In rooms only those count who are shown, not out of sight and have bit 1; so nobody bumps into people outside the picture (a figure that has a copy counts there too). The list is made once a round, but whoever has moved in this round already counts at his new place. In fights it is a radius (+104).

**Bits of a body** (+4; `Body_SetBits`)

| bit | what |
|---|---|
| 1 | bumps into others |
| 2 | is held by the ground |
| 4 | is held by walls. Without it everything is open, but in rooms a place without any ground stops him all the same |
| 8 | starts events |
| 10 | goes through doors: without it `Jack_Update` never asks for the door under his feet |
| 40 | can be kicked: without it `Kick_People` passes him over |
| 100 | slides along walls, and is put beside whom he bumps into; without it he stops at both |
| 1000-8000 | switches ground pieces 90 to 93 (decimal) on for him alone. No such piece on the disc |

`Person_Unstick` uses this: who is stuck loses bits 1 and 4 for 29 pictures; afterwards bit 1 is as before, but bit 4 stays off. <br><br>**In fights three more count:** 400000 and 800000 switch the two striking parts of the figure on (shapes of kind 4 and 8), and 10000 the shapes of kind 20 (hex), but only where a missile is tested: without it missiles fly through him, blows still hit. Three motions switch 10000 off for a while, together with effect 93 (nobody can aim at him), and on again afterwards: Quasar (161, motion 27), Aphelion (162, motion 30) and Gobblehope IX (290, motion 27, decimal); one script of the fights (file 187, piece 4.0) does it for person 2. Nobody reads the bits 20, 80, 200 to 800, 20000 to 200000 and 1000000 up; a port can leave them out.

## Falling and being thrown

**How a fall begins.** `Throw_Update` (002b1be0) compares the height of the actor above the ground found in the last step with +60 of his body (100). When it is more, and he stands (state 0) and is held by the ground (bit 2), he gets a speed: 7 up and 5 ahead, in the direction he looks, in units per 1/60 s. So he hops off an edge. This holds for sets of motions of kind 1, Jack's among them; there the motion "falls" is wished for (number 3, rank 8), and the script of that motion lets the throw begin (command `a0` 1). Without that motion it begins at once. Until the script gives that command he does not fall yet: his state stays 0, +60 is already 0, he keeps his height and goes on with his own way in the air. In each of these rounds the wish and the speed are set anew, so the direction is the one in which he looks when the throw really begins. With sets of kind 3 (fights) the speed is the way of his last step instead (+40 of the body, height included, per 1/60 s), its whole length at most 15; with the motion "falls" he waits in state 1 for its command. By the code this does not make him fall from level ground: a speed whose height part is exactly 0 starts no flight (`Throw_Begin` leaves the state as it is), and he slides on at his old height. A port that has such edges in a fight should give a small speed downwards. Who hangs on somebody or follows somebody does not fall. Nor does a figure without a head begin to fall or land: see [actors.md](actors.md), where `Head_Update` calls `Throw_Update`.

**How it ends.** Less than 0.1 above the ground, and coming down: state 0, the speed becomes 0, +60 is 100 again. Only a throw marked "bounces" goes up once more: x, y and z of the speed are halved and y is turned round (state 4, then 5). In the first round after that he still counts as on the ground: every step of 1/60 s in it multiplies x and z by 0.74 and adds no gravity. Throws of fighters by a blow are always marked; the mark goes off when the script of the motion gives no time for one of the four parts.

**One picture of it:** first the place moves by the speed, then the speed changes: gravity, then the drag, worked out from the new speed and applied to all three axes.

**Order in one round:** the mover makes the way of the flight; then `Throw_Update` (from the head) compares the place BEFORE this way with the ground of the last round; then the body carries the way out and stops him at the ground. So he touches the ground in one round and is in state 0 in the next, and a fall that begins at an edge moves him only from the next round on. "Rises" becomes "falls" at the end of `Throw_Step`, as soon as the speed on y is 0 or more. Only a falling one (state 3 or 5) can land.

To check a port (weight 1, drag 1, 60 rounds a second): from an edge 200 high with 7 up and 5 ahead he stands after 46 rounds, 215.11 further on.

`Throw_Step` once per picture at 60 pictures a second:

* speed down grows by 0.545 per picture. That is **twice** real gravity (2 x 980.665 / 3600);
* air slows by 1 - 0.19 x drag x speed² / 3600;
* on the ground the speed sideways is multiplied by 0.74, and below 0.05 it is over.

A blow sets speed and direction, divided by the weight (+7c of the thrown object, which is +1dc of the mover). With speed v, angle a (below 0 = up) and direction t, both in radians: x = v cos a sin t, y = v sin a, z = v cos a cos t, in the axes of the room. A throw whose y is 0 is no flight: the state stays 0, +60 stays 100, and he slides along the ground on top of his own way. The length of the motions "rises" and "falls" is fitted to the flight: the game works the flight out in advance, picture by picture, and changes the speed of the motion.

## Routes

A route is a list of points of c bytes: place (3 x s16), length from the point before (u16; 0 in the first), speed in thousandths (u16), how near is near enough (u8), number of the motion (bits 0-5 of a u8; the upper two are a mark by which the search for the point to begin at can pass over points). The speed is that of the motion, which then makes the way; with 4 in the bits of the route (+1c of the mover) it is the way itself in units per 1/60 s. At each point he turns towards the next one: in 15 to 30 sixtieths of a second, the more the longer; in 6 when the turn is 90 degrees or more, or when he stands. Above a speed of 5 the 15 to 30 are divided by the speed, and what comes out below 1 turns him at once. With 2 in the same bits he does not turn.

The mover (+14) also has: a curve to a place (2), a swing to and fro (3), an arc (4, 6), a push that grows until he is far enough (5).

## Doors that swing

While no scene runs, `Jack_AvoidDoor` looks for parts of the room called `EVA_DOOR01` to `50` and keeps Jack 200 away from the hinge, on the side to which it swings; who stands in its way is pushed along the direction of the shut door. This comes once a round, before anybody's step, and changes his way for this picture. The first door whose hinge is within 250 counts, and only if it has a motion. In the way is who stands within 200 of the hinge and between a and 90 degrees from the direction of the door; a = 74 - (opening of the door in degrees + 20, at most 90). The push replaces his own way: 1 per picture, 8 when nearer than 192 to the hinge; 16 on top of his own way when he has not moved since the last picture. Who would only walk into the way from outside is put on a circle of 201 round the hinge. Not while somebody answers him (flag 63).

## For a port

* The test of a step looks only at the place it ends. With a longer step (fewer pictures a second, or a faster walk) it can cross a narrow closed strip. More pictures a second are harmless for this test, but not for the height: he follows the ground down while difference / step is below 100, but a fall begins only when the ground lies more than 100 below, whatever the step. At a step of 0.5 (120 pictures a second) an edge 50 to 100 high does neither, and he walks on in the air. Above 60 pictures a second compare the difference itself with +60, without dividing it by the step.
* Falling goes in whole steps of 1/60 second, whatever the frame rate.
* `floor.py -obj` gives the same triangles the game walks on.

## How sure this is

* **The file:** all 885 floors on the disc can be read, and the pieces end where the points begin in every one.
* **Walls:** of the edges with open ground on one side and closed on the other, 43,326 are in the list and 18 are not. At the rim of a floor, where nothing is on the other side, 3,373 open edges have a wall and 657 have none.
* **Finding the ground:** `floor.py` against 6,289 actors in 1,749 saved states: number of the ground, height, events and camera all four right for 6,084 (97 %). Of the 205 others 188 stand still, and 5 are fastened to something. Those standing could have an old value; that was not followed further.
* The steps, bumping, falling and routes are read from the code. Not measured in play.
