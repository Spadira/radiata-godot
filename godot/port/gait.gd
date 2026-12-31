class_name PortGait
extends RefCounted
## How somebody in the field gets from the movement that runs to the one that is wanted: a first step, the end of a half step, a last step.
## MotionRules_Begin, MotionRules_Step and MotionRules_NextKind1 of the game with its table 34fdc0 (actors.md of radiata-decomp, "The way over").
## Movements are counted in groups of 30. In a group: 1 stands, 2 first step, 3 and 4 the halves of walking, 5 last step behind 4, 6 last step behind 3,
## 8 the kick, 9 is kicked, 10 listens, 11 into the air and down again. Groups: 0 walks, 1 runs, 2 the pace between, 3 and 4 stairs, 5 in the air.

enum {FIRST = 2, LEFT = 3, RIGHT = 4, LAST_RIGHT = 5, LAST_LEFT = 6, IS_KICKED = 9, LISTEN = 10, LIFTS = 11}
const FLIES := 5                   # the group of those in the air
const WAITS := 4                   # only when the running movement is over
const STILL := 2                   # the way of the old movement does not go on during the glide

## The running movement -> for each wish (1 stand, 2 walk, 3 fall, 4 kick, 5 is kicked, 6 listens, 7 air): [movement, bits, rounds of the glide]; 0 = nothing happens now.
const TABLE := [
	[[1, 0, 0], [3, 0, 0], [7, 0, 0], [8, 0, 0], [9, 0, 0], [10, 0, 0], [11, 0, 0]],            # none, or at once
	[[1, 1, 10], [2, 2, 3], [7, 2, 4], [8, 1, 6], [9, 1, 2], [10, 1, 2], [11, 1, 2]],           # 1
	[[1, 2, 10], [3, 1, 4], [7, 2, 4], [8, 1, 6], [9, 1, 10], [10, 1, 10], [11, 1, 10]],
	[[6, 4, 0], [4, 5, 4], [7, 2, 4], [8, 1, 6], [9, 1, 10], [10, 1, 10], [11, 1, 10]],
	[[5, 4, 0], [3, 5, 4], [7, 2, 4], [8, 1, 6], [9, 1, 10], [10, 1, 10], [11, 1, 10]],
	[[0, 0, 0], [0, 0, 0], [7, 2, 4], [8, 1, 6], [9, 1, 10], [10, 1, 10], [11, 1, 10]],         # 5
	[[0, 0, 0], [0, 0, 0], [7, 2, 4], [8, 1, 6], [9, 1, 10], [10, 1, 10], [11, 1, 10]],
	[[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0]],
	[[0, 0, 0], [0, 0, 0], [7, 2, 4], [0, 0, 0], [9, 1, 10], [10, 1, 10], [0, 0, 0]],           # 8
	[[0, 0, 0], [0, 0, 0], [7, 2, 4], [0, 0, 0], [9, 1, 10], [0, 0, 0], [0, 0, 0]],
	[[1, 2, 5], [1, 2, 5], [7, 2, 4], [8, 1, 6], [9, 1, 10], [10, 1, 10], [0, 0, 0]],           # 10
	[[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0]]]


## Looks at the usual movement of somebody before his movement goes on, and begins what leads there. While a movement glides in nothing is looked at (MotionWish_Take).
static func wish(a: PortActor) -> void:
	var m := a.moves
	if m.now and m.time < 0:
		return
	var what: int = a._mode
	var group := a._group
	if a._stairs and what == PortJack.WALK and group in [0, 2]:
		group = a._stairs
	a._stairs = 0
	a._next = 0
	var number := m.now % PortMoves.SET % PortJack.GROUP
	var mine := m.now % PortMoves.SET / PortJack.GROUP
	var at_once := a._at_once
	var glide_once := a._glide_once
	a._at_once = false
	a._glide_once = INF
	if m.now < PortMoves.SET and (mine == FLIES) != (group == FLIES) and not (what == PortActor.AIR):      # up into the air and down from it goes by a movement of its own
		what = PortActor.AIR
		group = mine
		if not m.has(group * PortJack.GROUP + LIFTS):    # without that he is there at once
			what = int(a._mode)
			group = a._group
			number = 0
	elif what == PortJack.WALK:
		if number in [FIRST, LEFT, RIGHT, LAST_RIGHT, LAST_LEFT]:
			if group == mine and not at_once:
				return                                   # the walk goes on by itself
			if (mine in [3, 4]) != (group in [3, 4]):
				a._hasty = 1
	var way: Array = TABLE[0 if at_once or not m.now else number if number < TABLE.size() else PortJack.STAND][what - 1]
	var to: int = way[0]
	if not to:
		return
	var bits: int = way[1]
	var glide := float(way[2])
	if not is_inf(glide_once):
		bits = bits & ~STILL | 1 if glide_once >= 0 else bits | STILL
		glide = absf(glide_once)
	if to == FIRST and not m.has(mine * PortJack.GROUP + FIRST):      # no first step (MotionRules_Replace)
		to = LEFT
		glide = 4
		bits = 1
		a._hasty = 2
	elif to == RIGHT and not m.has(group * PortJack.GROUP + RIGHT):
		to = LEFT
	if to in [LAST_RIGHT, LAST_LEFT]:                    # the ways to stop, by what his set holds (MotionRules_LeaveStop)
		var right := m.has(mine * PortJack.GROUP + LAST_RIGHT)
		var left := m.has(mine * PortJack.GROUP + LAST_LEFT)
		if not left:
			bits = STILL
			glide = 10
			to = LAST_RIGHT if right else PortJack.STAND
			group = mine if right or mine == FLIES else 0
		else:
			group = mine
			if not right:
				to = LAST_LEFT
	if a._hasty:
		a._hasty -= 1
		bits &= ~WAITS
	var next := group * PortJack.GROUP + to
	if bits & WAITS:
		a._next = next
		a._glide = glide
		return
	begin(a, next, glide, 0.0, bits & STILL != 0, at_once)


## Begins a movement of his set; standing when he has no such one, first that of the same group. Nothing happens when it runs already, unless anew is set.
static func begin(a: PortActor, number: int, glide: float, over := 0.0, still := false, anew := false) -> void:
	var m := a.moves
	if not m.has(number):
		number = number / PortJack.GROUP * PortJack.GROUP + PortJack.STAND
		if not m.has(number):
			number = PortJack.STAND
	if number == m.now and not anew:
		return
	if number % PortJack.GROUP == PortJack.STAND:
		a._stood_in = number / PortJack.GROUP
	a.takes_way = a._usual_takes
	m.begin(number, glide, over, still)


## A movement has come to its end: the one that waits for it, the other half of the walk, or standing (MotionRules_NextKind1). over: rounds that are over already.
static func go_on(a: PortActor, over: float) -> void:
	if a._next:
		begin(a, a._next, a._glide, over, false, true)
		a._next = 0
		return
	var number := a.moves.now % PortMoves.SET % PortJack.GROUP
	var group := a.moves.now % PortMoves.SET / PortJack.GROUP * PortJack.GROUP
	match number:
		FIRST, RIGHT:
			begin(a, group + LEFT, 0, over, false, true)
		LEFT:
			begin(a, group + (RIGHT if a.moves.has(group + RIGHT) else LEFT), 0, over, false, true)
		LIFTS:
			begin(a, PortJack.STAND if group == FLIES * PortJack.GROUP else FLIES * PortJack.GROUP + PortJack.STAND, 0, over)
		_:
			if number in [PortJack.KICK, IS_KICKED]:     # these are wanted once, then he stands
				a._mode = PortJack.STAND
			begin(a, (FLIES if group == FLIES * PortJack.GROUP else a._stood_in) * PortJack.GROUP + PortJack.STAND, 0, over)
