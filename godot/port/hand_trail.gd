class_name PortHandTrail
extends RefCounted
## The thin dark streak behind the hand of the menus (HandTrail_Update 00319550, HandTrail_AddPoint 002fd370, HandTrail_Fade 002fd290).

const MOST := 19                   # places it remembers: a ring of 20, of which one stays free
const FRESH := 38                  # opacity of a new place, 128 = whole
const LESS := 2                    # what every place loses in a round
const HALF := 1.0                  # half as wide as the streak, in columns or lines

var places: Array[Vector2] = []    # where the hand has been, the oldest first, in columns and lines from the middle
var clear: Array[int] = []         # how solid each of them still is, 128 = whole
var _last := Vector2.INF           # where the hand was in the round before; INF = nowhere yet


## The hand is gone, or the page is: nothing is left of the streak.
func end() -> void:
	places.clear()
	clear.clear()
	_last = Vector2.INF


## One round behind the pen of a question: its place is added in every round, then all fade (Question_Update).
func follow(at: Vector2) -> void:
	_add(at)
	_fade()


## Every place loses a little; the oldest goes when nothing of it is left (HandTrail_Fade).
func _fade() -> void:
	for i in clear.size():
		clear[i] = maxi(clear[i] - LESS, 0)
	if clear and clear[0] == 0 and (clear.size() == 1 or clear[1] == 0):      # both ends of the oldest piece
		places.pop_front()
		clear.pop_front()


## One place more; the oldest gives way when all are used (HandTrail_AddPoint).
func _add(at: Vector2) -> void:
	if places.size() == MOST:
		places.pop_front()
		clear.pop_front()
	places.append(at)
	clear.append(FRESH)


## One round, 1/60 s: every place fades, and where the hand has moved to is added. While it stands still one place at least stays, so that the next streak begins there. at: the hand's place.
func step(at: Vector2) -> void:
	_fade()
	if _last == Vector2.INF:                             # the first round only notes the place
		_last = at
		return
	if at != _last or places.is_empty():
		_add(at)
	_last = at


## The pieces from one place to the next: [four corners, opacity at the older place, at the newer one, 0 to 1]. Broad to the side where the way is steep, else up and down.
func pieces() -> Array:
	var out := []
	for i in places.size() - 1:
		var a := places[i]
		var b := places[i + 1]
		if a == b:                                       # nothing to be seen
			continue
		var aside := Vector2(HALF, 0) if absf(b.x - a.x) < absf(b.y - a.y) else Vector2(0, HALF)
		out.append([[a - aside, a + aside, b + aside, b - aside], clear[i] / 128.0, clear[i + 1] / 128.0])
	return out
