class_name PortReels
extends RefCounted
## The rules of the lottery with four reels (window 12: Reels_Build, Reels_Step). A sign is drawn when its reel is stopped, so nobody can aim.

const GAMES := 91                  # variable of the story: how often he has played
const WINS := 92                   # and how often he has won
const MOST := 0x7fffffff           # they count no further
const SIGNS := 4                   # different signs there are
const REELS := 4                   # side by side
const NARROW := 8                  # after three equal signs the last is drawn from so many, one of them the right one
const LUCKY := 113                 # effect of a thing worn: one of the signs is left out
const LOST := 1                    # the answer for the script; a win is 2 and more

var signs: Array[int] = []         # those in play
var drawn: Array[int] = []         # what the stopped reels show, as a place in `signs`
var answer := 0                    # for the script: 0 it still runs, 1 lost, 2 + place of the sign when all are equal
var chance: RandomNumberGenerator  # draws


## A game begins and is counted. lucky: whoever leads wears something with the effect that leaves one sign out. with: draws the numbers, for tests; null = by chance.
static func begin(state: PortState, lucky: bool, with: RandomNumberGenerator = null) -> PortReels:
	var g := PortReels.new()
	g.chance = with if with else RandomNumberGenerator.new()
	var out := g._draw(SIGNS) if lucky else -1
	for i in SIGNS:
		if i != out:
			g.signs.append(i)
	_count(state, GAMES)
	return g


## Whether whoever leads wears a thing with that effect.
static func is_lucky(state: PortState, data: String) -> bool:
	return PortBonus.effects(data, state.worn_by(state.leads)).any(func(e: Array) -> bool: return e[0] == LUCKY)


## 0 to below many.
func _draw(many: int) -> int:
	return chance.randi_range(0, many - 1)


## Stops the next reel: which sign it shows. After three equal ones it is the same only once in eight times, not once in four.
func stop() -> int:
	var n := _draw(signs.size())
	if drawn.size() == REELS - 1 and _equal():
		var row: Array[int] = [drawn[0]]
		for i in NARROW - 1:
			var other := _draw(signs.size() - 1)         # any but the right one: the last sign stands in for it
			row.append(other if other != drawn[0] else signs.size() - 1)
		n = row[_draw(NARROW)]
	drawn.append(n)
	return signs[n]


## All reels stand: has he won?
func finish(state: PortState) -> bool:
	answer = 2 + drawn[0] if _equal() else LOST
	if answer != LOST:
		_count(state, WINS)
	return answer != LOST


## The whole game at once, where nobody can be shown it: the answer.
func all_at_once(state: PortState) -> int:
	while drawn.size() < REELS:
		stop()
	finish(state)
	return answer


## Do all that stand show the same?
func _equal() -> bool:
	return drawn.all(func(n: int) -> bool: return n == drawn[0])


## One more in a variable of the story.
static func _count(state: PortState, which: int) -> void:
	state.vars[which] = mini(state.vars[which] + 1, MOST)
