class_name PortGuardFlash
extends RefCounted
## A fighter who strikes right after a hit he has guarded flashes twice, with all he holds (Glow_Update, change 1). It stands still with him while a blow halts the fight.

const TAKES := 5.0                 # rounds from one brightness to the next
# Round -> how bright he becomes from then on, 1 = as usual. The original counts 5 up, 4 stay, 5 down, 2 pause, and once more, but in pictures of two rounds: a change of 5 takes
# four of them, its end is seen in the next one, and only then the pause begins.
const TURNS := {0: 2.0, 12: 1.0, 22: 2.0, 34: 1.0}
const ENDS := 42                   # round in which it is over

var _at := -1                      # rounds since it began, -1 = it does not run


## Asks for it; one that runs already goes on.
func begin() -> void:
	if _at < 0:
		_at = 0


## One round. The colours themselves go on with all others (signs.gd, step).
func step(a: PortFighter) -> void:
	if a.returning or a._faint < 0:                      # he fades away or comes back, which has the colour for itself
		_at = -1
	if _at < 0:
		return
	if TURNS.has(_at):
		a.brighten(TURNS[_at], TAKES)
	_at += 1
	if _at >= ENDS:
		_at = -1
