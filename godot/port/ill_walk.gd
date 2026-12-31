class_name PortIllWalk
extends RefCounted
## How somebody in a fight stands and walks when an ailment is at work on him. A set of movements for fights has groups of 50 numbers: group 0 is the usual one,
## 1 the standing of the poisoned and cursed and the walking of who burns, 2 the walking of the confused, 3 that of the cursed. In each group 1 stands, 2 sets out,
## 3 and 4 are the halves of the step, 5 and 6 come to a halt. The way of a movement is in the movement itself, so a cursed one also gets on more slowly (about a quarter).
## Motion_Walk and Motion_Stand of the game say which group is wanted; MotionRules_Begin, _Replace and _LeaveStop with table 34fc40 say how he gets there.

const GROUP := 50                  # numbers in a group
const GROUPS := 4                  # of them that hold ways of standing and walking
const WALKS := {PortEffects.BLAZING: 1, PortEffects.CONFUSED: 2, PortEffects.CURSED: 3}      # ailment -> group of his walk
const STANDS := {PortEffects.POISONED: 1, PortEffects.CURSED: 1}      # ailment -> group he stands in
const CHANGES := 4.0               # rounds from one half of the step into the other of another group
const STANDS_IN := 10.0            # rounds from one way of standing into another


## The number of a movement within its group, if it is one of standing or walking (1 to 6); any other number as it is. Those of a second set (1000 and more) are never meant.
static func bare(number: int) -> int:
	return number % GROUP if number < GROUPS * GROUP and number % GROUP <= PortFighter.HALT + 1 else number


## The group a movement is in, 0 for all that are not for standing or walking.
static func group(number: int) -> int:
	return number / GROUP if number > GROUP and bare(number) != number else 0


## The group he is to walk in now; 0 also when his set has no walk in the wanted one (Motion_Walk). An ailment counts only from the end of its opening on (Fighter_ActiveAilment).
static func walks(f: PortFighter) -> int:
	var g: int = WALKS.get(f.effects.at_work(), 0)
	return g if f.moves.has(g * GROUP + PortFighter.LEFT) or f.moves.has(g * GROUP + PortFighter.LEFT + 1) else 0


## The group he is to stand in now (Motion_Stand).
static func stands(f: PortFighter) -> int:
	var g: int = STANDS.get(f.effects.at_work(), 0)
	return g if f.moves.has(g * GROUP + PortFighter.STAND) else 0


## Sets out from standing, or from what else runs, into the group he is to walk in. The first step belongs to that group, but whether there is one is asked of the group he
## STANDS in (MotionRules_Replace): a mistake of the game. Where the group he stands in has a first step and the wanted one none, the order is
## refused for want of a movement (Player_Queue), so he does not get off the spot once he stands: 9 sets with one ailment or another (persons 4, 9, 36, 41, 93, 168, 170, 232, 433).
## false = nothing has begun.
static func set_out(f: PortFighter) -> bool:
	var to := walks(f) * GROUP
	if bare(f.moves.now) == PortFighter.STAND and f.moves.has(group(f.moves.now) * GROUP + PortFighter.SET_OUT):
		if not f.moves.has(to + PortFighter.SET_OUT):
			return false
		f.moves.begin(to + PortFighter.SET_OUT)
	else:
		f.moves.begin(to + PortFighter.LEFT, CHANGES)
	return true


## The movement after this half of the step: the other half, in the group he is to walk in now if he goes on. A group with only one of them uses it for both.
static func other_half(f: PortFighter, goes_on: bool) -> int:
	var number := f.moves.now
	var from := group(number)
	var to := walks(f) if goes_on else from
	var next := to * GROUP + (PortFighter.LEFT + 1 if bare(number) == PortFighter.LEFT else PortFighter.LEFT)
	if not f.moves.has(next):
		next = to * GROUP + PortFighter.LEFT if to != from else number
	return next
