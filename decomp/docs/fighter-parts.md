# The parts of a fighter

A fighter (+0 person, +4 copy, +10 low half its side, +a4 its actor; the object the lists in [fighter.md](fighter.md) hold. It has no class table of its own at +0) is a frame with six exchangeable parts. `Fighter_SetPart` (203a4650) puts each of them in; the first digit of the kind says which. Kinds are hexadecimal.

| at | part | kinds | what it does |
|---|---|---|---|
| +28 | brain | 101 pad, 102 script, 103 flees to the edge of the room (one second: 60 in units of 1/60, so 30 pictures of a fight), 104 member of a link | decides; [battle-scripts.md](battle-scripts.md) |
| +40 | figure | 201 | loads model, animations and effects, puts it at its place |
| +58 | mind | 301 | states: standing, attacking, flinching, lying; [fighter.md](fighter.md) |
| +70 | body | 401, missiles 402 | values, ailments, damage; [fighter.md](fighter.md), [damage.md](damage.md) |
| +88 | movement | 501 walks, 502 flies | where to go and how to get around things |
| +a0 | touch | 601, missiles 602 | whom a blow touches |

So a companion becomes the player's by one exchange of the brain; nothing else about them changes. That is also how the engine's button for changing the leader works.

## Movement

One way of moving at a time: begin, step and end routine at +80, +8c, +98 (502: +8c, +98, +a4). Each step hands a vector to `Fighter_WalkBy`, which turns the figure and walks as fast as the vector is long, but at least 0.7.

| method | | |
|---|---|---|
| 20 | to somebody, for an attack | ends when the attack reaches, or when he slides along a wall that stands right before him, between him and the target |
| 21 | to somebody | ends when near enough, +74 |
| 22 | to a point | ends when near enough |
| 23 | ahead | does not end |
| 24 | stop | |
| 25 | is it moving? | |
| 26 | result | -1 on the way, 0 arrived, 1 target gone, 2 target holds somebody |
| 27 | what it avoided | bit 0 somebody, bit 1 a wall |

At the start near enough is 0 and +78, how far the steering looks ahead, 500. As soon as the battle script is loaded, `BattleScript_Prepare` (203d7cd0) sets near enough to 50 for every fighter, which is what the saved fight `evc7` shows.

**Who flies:** fighters with the sets of animations 3 and 5 (+1d of the figure) get movement 502, all others 501. 502 also holds a height above the ground (+80) and goes up or down at most (+84) * step each picture.
The step is the float at 37f330, 1 = 1/60 second (2 in a fight, which runs at 30 pictures). So this needs no change at higher picture rates.

### Up to somebody and the blow

`Fighter_Act` only makes the plan. He walks with the usual motion (speed 1.0; the fighter the player leads 1.2 when he has no bonus) and is steered anew in every round, towards the point of the target's body that is nearest to him.

**Near enough** is asked every round while he walks, always seen from above, heights do not count. Smaller than the reach (u16 of the `AttackRecord`), not smaller or equal:

* Blow (kind 0): the gap between two surfaces. From the target's shapes with bit 20 (hex) the point nearest to his own place; then from his striking parts (shapes with bit 4) the one nearest to that point. Gap = distance from the middle of that part to the point, less the distance from the middle to its surface. The part has the size of blow 0 for this (touch radius of the hit, + `Fighter_WeaponExtra` if bit 2 of its flags is set, at least 0), set when the walk begins. The pose is that of the walk in this round, not that of the blow.
* Shot (kind 1): from his own place, the middle of the figure, to that point of the target.

**Reach 0 is the usual case**: 542 of the 772 blows in file 183 have it, 18 have more than 550 and 8 have 20, the rest 50 to 550. It means that the striking part must already overlap the target, so a port that measures from middle to middle never arrives. Shots: 150 to 5000, mostly 550 to 1000. There is no lower limit: who stands too close does not step back.
All other kinds begin at once, whatever their reach.

It counts as near enough, too, when he slid along a wall in the last step, exactly one wall lies on the line between both places, no farther than his radius + 10, and the line meets it within about 45 degrees (cosine 0.7) of square. He then strikes at the wall.

**Rounds.** Brain, mind and movement of one fighter run in this order in one round:

1. The brain calls `Fighter_Act`, the movement measures for the first time in the same round and stops if it is near enough.
2. The mind sees that he has stopped and goes over to turning.
3. The mind asks for the angle, from middle to middle: below 5 degrees the motion of the attack starts, else the turning goes on, without an end.

So even who stands close and looks at the target strikes two rounds after the button (4/60 s in a fight). The distance is not looked at again after step 1: if the target walks away while he turns, he strikes the air.

**The plan is dropped** (no blow, the walk and the turning end):

* while he walks: he has another target by now or none; a planned volty blow and less than 10 on the gauge; the target has no HP or is gone; the target holds somebody. The last one only counts while he walks: in step 3 it makes him strike without looking at the angle;
* 180/60 s in which somebody stood in his way in every round (walls do not count; one free round sets the time to 0). Not for the player's own fighter, and there is no limit for the length of the walk itself;
* step 3 when the motion may not begin.

**Steering** (`Movement_Steer`), with 500 = how far he looks ahead (+78, from the constructor):

1. Walls: only when two or more lie on the line to the goal. The new goal is off the first wall by 250 and along it, to the side he is facing, as far as the goal was away. It counts wholly when the wall is nearer than 250, not at all from 500 on, mixed in between. If the share is 0.9 or more (first wall nearer than about 275) and a wall lies within 100 in that direction, the old goal stays.
2. Others: everybody (for the leader of a link only enemies) nearer than 500 and nearer than the goal, whose middle is off the line by no more than both radii. Not himself, not the target of a blow, nobody who holds somebody, no missiles and helpers. He goes to the side where fewer are: wholly sideways when the nearest is within 250, not at all at 500. If a wall lies within 100 there, he goes straight on and bumps into them. When he would have to go nearly sideways (share 0.9 or more), more than one is in the way and somebody within 100 stands in the new direction too, he walks the way he is facing instead.

`Fighter_WalkBy` turns him at the usual speed of his figure. As long as he has to turn by more than his figure allows (+10 of its values) he does not get on.
Near enough of the other walks (+74, from middle to middle, seen from above) is 0 at the start: with 0 he never arrives. The 0 is only that of the constructor: `BattleScript_Prepare` sets 50 for every fighter when his battle script is loaded; 0 comes back only for members of a link. A script may give another value.

## Touch

There is no table of "active pictures" here: `Touch_Update` runs every picture while the fighter takes part (step 4), but it hits only while the animation has a striking part of the figure switched on (bits ffc00000 of the figure).
It notes the place of now and of the picture before (+50, +40), but the test itself looks only at the shapes as they stand in this picture, so a fast blow can jump over somebody. Whoever is touched by a blow (not by a missile) must also lie within half the angle of the touch (method 13) to either side of where the striker looks. Then, by the attack (byte +b of its data):

| | who can be hit |
|---|---|
| 0 | only the target, also when confused |
| 1 | only itself; for a missile the one who shot |
| 2 | everybody but itself; 3 and 4 become this too when confused or with effect 25 |
| 3 | the other sides |
| 4 | its own side, itself included; one who belongs to nobody (side f) reaches only itself |

Attacks with bit 5 in their data reach only those who stand on the ground. Whoever holds somebody at the moment is taken out as well. Those left who are really touched get `Fighter_TakeHitNow`. Whether that is a hit, a miss or a guard is decided there ([damage.md](damage.md)).
