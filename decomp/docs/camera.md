# The camera

    python tools/py/cameras.py FOLDER              # the walking cameras of an unpacked room, point by point
    python tools/py/cameras.py FOLDER X Y Z        # where the camera is when Jack stands there
    python tools/py/cameras.py FOLDER X Y Z RAIL   # the same on one rail, as a camera area demands

One object leads it: `[37fe78] + 1514`. It holds a camera (+10, the eye) and a target (+14, what it looks at), both ordinary parts of the scene tree. `Camera_Update` (00278e30) runs once a picture, by the byte +0:

| mode | who leads | function |
|---|---|---|
| 0 | nobody: it stands where a script put it | |
| 1 | the player: fights | `BattleCamera_Update` |
| 2 | a motion of the room, `AnimCam`: scenes | `Camera_StepMotion` |
| 3 | the place Jack stands on, `RailCam`: walking | `Rails_Update` |
| 4 | curves set by script commands 54 and 56 | `Camera_StepCurves` |
| 5 | it is fastened to something | `Camera_StepFastened` |

Script command `51` chooses mode 0, 1, 3 or 5; it refuses 2 and 4, which come with the start of a camera motion and with commands 54 and 56. After that, in every mode, single values can run along curves of their own: +18 and on, one each for eye, target, zoom (two), roll, angle of view, and two for the blur by distance.

**Order in one round:** 1. the target follows whom command 55 named (`Camera_StepTarget`, in every mode, also 0): place = followed place + share +f0 x (the target's own place - followed place), then its y is kept between +f8 and +fc, in every round, also when nobody is followed. "Own place" is the one of the round before, so with a share of 0.8 a fifth of the way that is left is made in each round. 2. The mode of the table. 3. The curves of zoom, roll, angle and blur. 4. The shape of the picture (16:9). 5. The shaking, added to eye and target. 6. The matrices. 7. Fog, sky colour and focus by the hour. While +1 is not 0 only 7 is done. Mode 3 needs somebody who is followed (+48): it is his place that is looked for on the rail; without him the camera stays where it is.

**Names.** The cameras are parts of the room's model with a two-digit number: `RailCam01`, `AnimCam00`, `BttlCam01`, `MirrCam00` (mirrors), each with a second part `...Target`.

## Walking: rails

No room has a camera that follows Jack by a formula. Each has a finished camera flight, and **Jack's place chooses the moment**.

1. The room's movement file has a track for `RailCam01Target`: a line through the room, about where people walk.
2. The game looks for the point of that line nearest to Jack. That gives a time.
3. At this time it reads eye, target and angle of view of the same flight and puts the camera there.

So he can run back and forth, and the camera runs its flight back and forth with him. It has no memory and no delay.

**The search** (`Rails_Find`): the nearest key first; then ten points at even steps of time from the key before it to the key behind it (the two ends and eight between), again from the left to the right neighbour of the best (at an end from the end itself), until the piece is shorter than 0.08 of a 60th and its two ends lie less than 0.4 (4 mm) apart. A line that ends where it began is a ring. "Where it began" means within 0.01 in x, y and z; then the piece round the first key begins at the last key but one, and times past the end go on from 0. All distances are in space, height included. With several rails each is searched to the end and the smallest distance counts; at a tie the first in the list. This finds the nearest point near the nearest *key*, which is not always the nearest of all. A port should search in the same way.

**Without a line** the camera stands still. If the camera has no track but the target has, it only turns.

**Several rails.** 98 rooms have more than one. The nearest counts, unless a camera area of the floor ([walking.md](walking.md), layer 2) demands one. A rail without a line takes part with one point, the place of its target. Bytes of its number:

| byte | what |
|---|---|
| 0 | number of the rail. 0 = no wish. The last wish stays until another comes; a number the room has no rail for changes nothing |
| 2 | how long a change from rail to rail takes, in 1/60 s. 0 = 60, ff = at once. Only read in the first round after mode 3 has begun and then kept: an area entered later changes the rail, not the length. The very first change has its own length, from command 51 |

During a change the camera moves from the old place to the new one, slow at both ends (`Rails_Blend`). The new end is not fixed: in every round it is the place on the new rail for where Jack is now. With u = time / length and s = 3u² - 2u³: place = old + (new - old) x s for eye and target; the angle of view goes to its value at the start of the change, by 3s² - 2s³. The time is added after the place was set, so the first round shows the old place. If the rail changes again meanwhile, a new change begins from where the camera is.

## Fights

`BattleCamera_Update` (002c0b20). The eye goes round the target: an angle (+4), a distance (+20) and a height (+3c). Usual values: 1308 away, 600 above, that is 14.4 m, angle of view 36.2 degrees. Eye = target + (sin angle x distance, height, cos angle x distance); a height below 0 is above, so -600. With bit value 1 of +0 the height counts from the root of the room. With bit value 2 of +0 it stops at a wall of camera piece 10 (decimal) that is in between, so it comes nearer. The share +58 says how much lower it gets then (1 = in step with the distance, 0 = it keeps its height; 0 in most saved states of fights). The way from target to eye is tested from above, without height; the eye stands exactly on the nearest wall that is crossed, with no gap. Height = height x (1 - share x (1 - new distance / distance)). Distance +20 itself stays.

It TURNS in **whole steps of a 60th**, by speeds and not by curves (distance and height are different: they run along curves, by the time of the round, slow at both ends (3u² - 2u³) when command 52 gives a time, and they move before the turn): +10 the speed, +14 and +18 its limits, +1c what it loses in each step.

One step of 1/60 s, with an angle wanted (+8, -100 = none; +61 set): r = what is left the shorter way, b = speed² / (2 x loss), how far it still rolls.
1. r > b: if r is smaller than the push +c, it stands on the goal at once with speed 0; else the push, but at most r - b, is added to the speed, which is cut to the limits.
2. Else: speed = root of (2 x r x loss) towards the goal, and no more pushes (+61 = 0).
3. Angle += speed. When this reaches or passes the goal: angle = goal, speed 0.
4. The loss is taken off, not below 0, unless there was a push since the last step.

The pushes of point 1 count here too. If the loss brings the speed to 0 while an angle is still wanted, the camera is put on it.

Example to check with: angle 0, L3, goal 270 degrees, steps of 2: after each round 359.7, 359.0, 357.9, 356.4, 354.5, 352.2 ... 272.446, 271.457, 270.629, 270 after 36 rounds. R2 held for 4 rounds, then let go: 1.0, 2.8, 5.4, 8.8, 11.9, 14.6, 16.9, 18.8, 20.3, 21.4, 22.1, 22.4.

An order to turn is ignored when the goal is no further away than the push.

`BattleCamera_Input` (20388b10):

| what | does |
|---|---|
| L2, R2 | turn it |
| L3 | behind the fighter, seen towards their enemy |
| R3 | behind the fighter, the way they look |
| setting Battle Camera | 0 by hand; 1 comes round behind the fighter by itself, 2 behind them towards the enemy. It begins at once when the camera is between 25 and 160 degrees off, above 160 after 2 seconds, and not at all below 25 (unless it is turning already). After the player turned it, it waits 2 seconds, or until the left stick is moved clearly (its length changes by more than 20 decimal in one picture) |
| target locked (R1) | (not held: R1 switches the target lock on and off, and this goes on as long as the lock is on) the camera stays behind the fighter towards the enemy, before everything else in this table. Nearer than 0.75 degrees it is put there at once |

The input sets the limits anew each time. Degrees for each 1/60 s:

| case | push | greatest speed | loss |
|---|---|---|---|
| target locked (R1) | 0.75 | 8 | 0.15 |
| L3, R3 | 0.1 | 3 | 0.04 |
| by itself, up to 50 degrees off | 0.02 | 1 | 0.04 |
| by itself, above 50 | 0.04 | 1 (1.009 at 120) | 0.04 |
| by itself, above 120 | 0.04 | 1.5 | 0.04 |
| R2 (+), L2 (-) held | 0.5, each picture | 2 | 0.1 |

R2 makes the angle larger, L2 smaller; both together do nothing, nor do L3 and R3 together. L3 and R3 count when pressed, L2 and R2 while held, and these win over L3, R3 and the turning by itself in the same round. With a locked target L2, R2, L3 and R3 do nothing at all, even when there is no enemy to turn to. All this is worked out after the camera of the round (it belongs to the brain of the fighter), so a press moves the camera one round later. A push against the present turn first sets the speed to 0 (only L2, R2). L2 and R2 drop the wanted angle; L3, R3, L2 and R2 begin the wait of 2 seconds. L3 and R3 do so only when there is an angle to turn to. One counter does both waits: it starts at -120 (1/60 s, decimal) and the camera does not turn by itself while it is below 0; above 160 degrees off it counts on from 0 to 120. It only runs while there is a goal (with setting 2: an enemy). It goes back to 0 only when the camera is less than 25 degrees off, not between 25 and 160. "Turning already" means that the speed is not 0, whatever started it; then the order is given anew in every round, with the values for the angle that is left. The page of the settings writes only 0 (Manual) or 2 (Homing); 1 is never chosen there. "Behind towards the enemy" is measured from the camera's target to the enemy, plus half a turn; without an enemy, or nearer than 1, nothing happens. The right stick is built in (bit 80000000 of +0) but no script of the disc switches it on.

In a chain of blows it zooms in (value 254, not the distance): factor 1, 1.08, 1.24, 1.56, 2.1 for step 1 to 5, one step for each blow that was met unguarded, each in 12/60 second, and moves the target forwards, the way the followed one looks: the third number of the offset from him (+60 of the object that leads the camera, not of the camera) goes to 0, 15, 40, 70, 120 in the same time, but slow at both ends (3u² - 2u³). When a new chain begins before the camera is back, the step goes on from the number of the blow. 18/60 second after the count of begun blows went back to 0 (the combo has ended) it goes back in 24/60 (`BattleCamera_Chain`; all decimal). The zoom goes evenly, from the value of now. From the sixth blow on nothing changes.

## Shaking

Command 57 adds a swing to the eye, to the target or to both; all swings of a list are added up (`Swings_Update` 002be3c0, `Swing_Step` 002be610). The words are in [story-commands.md](story-commands.md), 57 and 2a. One round with the step dt (1/60 s), beginning with angle 0:
1. angle += speed x dt.
2. When the angle is above a whole wave (2 pi, with bit 3 pi) it goes on from the rest, and one wave is over: speed and strength change if bits 4 and 5 say "once a wave", and a length in waves goes down by 1.
3. Without these bits speed and strength change by their number x dt. A length in time goes down by dt. With bit 6 the length becomes 0 when the strength changes its sign.
4. Value = sine of the angle (bit 7: cosine) x the strength from BEFORE steps 2 and 3, on the axes chosen. When the length is exactly 0 now, the value is 0. Chance: with the given likelihood in each round a random part, 0 up to the given most, is added to the sine, the next time taken off.
5. In the next round after the end the swing is deleted and its share is 0.

The sum is a shift of its own (+1d0) beside the place, so it never adds up in the place. It counts in the axes of the node, not in those of the picture: the direction of view is worked out afterwards from the shifted eye to the shifted target. In fights the eye also takes over the shift the target had in the round before. Example, `57 /3 338 2 0.628319 -0.0523599 10 -0.3 0 0` (338 decimal: axis y, speed once a wave, ends at strength 0, length in waves), dt = 2: 9.51, 5.53, -5.17, -7.80, 0, 6.39, 4.76, -1.79, -5.17, -2.30, 0.

## The lens

| place in the camera | what |
|---|---|
| 260 | angle of view **across**, in radians. 40 degrees unless something else is said; walking 33.4 in most rooms (28.8 to 48.5 in others) |
| 254, 258 | two factors for zoom |
| 214 | roll |
| 244, 250 | distance that is sharp, and opening of the lens (0.5 to 44). As with the number on a real lens: the LARGER, the less blur |
| 278 | distance to the picture plane: half the width x zoom / tan(half the angle) |

**16:9** (`Camera_SetShape`): the angle across becomes 1.333 times as wide, so more is seen at the sides and nothing is lost above. The same formula works for any other shape.

It is the ANGLE that is multiplied, not its tangent; +260 keeps the old value and the second zoom (+258) is made smaller by tan(half) / tan(1.333 x half).

**The formula.** D (+278) = +254 x +258 x 288 / tan(half the angle); 288 is half of the 576 dots of the picture. With x to the right, y down and w forward from the camera: across = 288 + D x / w, down = 208 + D s y / w, picture 576 x 416. s (+27c) = 1.3333 x 1.0714 x 416 / 576 = 1.03175; at 16:9 it is 1.3333 times that. Angles up and down that follow, for a renderer that wants them: walking 33 across = 23.4 down (16:9: 44 and 23.95), fights 36.2 = 25.8 (48.3 and 26.5), 40 = 28.6 (53.3 and 29.5). So at 16:9 a little more is seen above and below too. The nearest distance is D / 16 (61 when walking), the farthest 16,770,000.

**Axes and roll.** Forward = from eye to target, right = forward x (0, -1, 0), down = forward x right, all of length 1. When forward is within 0.001 of straight up or down, (0, 0, forward.y) takes the place of (0, -1, 0): +z when looking down, -z when looking up. A roll r (radians) then gives right' = right cos r - down sin r, down' = right sin r + down cos r: above 0 the right edge of the camera goes up and the picture turns clockwise.

## Walls in front of the camera

`Room_FadeInFront` (002712b0): parts of the room marked for it (bit 7 of +8 of their collision shape) are tested with a BALL round a person, or round a place that hangs on the camera; there is no line. The radius comes from the command (+150c; 400 or 500 in saved states, decimal). A part the ball touches goes to opacity 0, every other marked part to 1, evenly and in the time of the command (0.2 seconds in most uses), from the opacity it has now. **A fade that runs is finished first**, only then the part is tested again: it does not turn round half way. After a jump of the camera (commands 50, 51, 52) the first test sets the opacity at once and ends what runs. The offset from the camera counts in the axes of the camera and turns with it (x to the right, y down, z forward in the picture): the usual 0 -50 0 puts the middle of the ball 50 from the eye towards the upper edge of the picture, 0 -50 450 also 450 forward. It is the eye of this round (the room comes after the camera). The opacity is that of colour 2 of the part, and the parts below it fade as well. Script command `4f` says for whom. This is why front walls vanish.

## People in front of the camera

Nobody fades because he stands between the camera and Jack. An actor fades only while **the camera is inside him** (`CameraFade_Update`, 00292160), in rooms and in fights, the one the player leads as well. The camera counts as an upright cylinder of radius 50 (decimal) and height 100 with the eye in its middle; the actor with his shape for walking, circle or rectangle, and its full height (`Shape_Touches`, 002a3250). Touching: opacity to 0, else to 1, evenly in 6/60 s, with all that hangs on him. A fade of the opacity in his colour 2 that runs already (kind 1, colour number 2; also one of a script) is finished first. Fades of the colour itself, of the opacity in another colour and of the opacity of the whole object do not hold it up. Left out are copies, those who hang on somebody, and those without a shape. After commands 50 and 51 and after a jump by 52 the first test sets it at once. It comes after camera and room in the round, so it uses the new eye.

## For a port

* Rail cameras need only the motion reader and the search above. `cameras.py` is both, in about 40 lines.
* The angle is horizontal. Godot's is vertical unless `keep_aspect` is set to keep the width.
* Any number of pictures a second works for rails. In fights keep the steps of a 60th or rewrite the speeds.
* A free camera when walking shows what was never built: rooms are open towards the rail.

* Curves of commands 54, 56 and 59: smooth means 3u² - 2u³ between two keys. With three keys or more a key in the middle gets the slope (a² + b²) / (a + b), a and b the steps of the value before and behind it, 0 if one of them is 0; the first and last key have slope 0 unless the bits for "no gentle start" and "no gentle end" are set. A change that runs ends when a new one for the same value comes; the last value stays. A curve for the target ends the following of command 55. A target put somewhere at once (time 0) does not: the next round takes it back to the followed one.
* Choosing another camera (command 50, also each change of rail) sets zoom +254 to 1 and roll to 0 and ends their curves.

## How sure this is

* **Rails:** `cameras.py` against 1,076 saved states in which Jack walks: the number of the rail, the camera and its target (within 20 cm) and the angle of view right in every one. The camera is within 1 cm in 1,051.
* **Files:** all 885 rooms can be read. 878 have rails, 1,118 in all; 778 with a moving camera. 4 targets were not found. 26 camera areas ask for a rail the room does not have; the game then keeps the one before.
* **Fights:** distance, height and angle were looked up in 60 saved states; 56 have the values above. The rest is read from the code.
