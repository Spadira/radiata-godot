extends SceneTree
## The dark streak behind the hand of the menus (hand_trail.gd), beside what stood in the original's memory in two shops while the hand was on its way.
## godot --headless -s port/hand_trail_check.gd

const SELLS := [[106, 327], [80, 306], [48, 279], [4, 244], [-56, 194], [-144, 122], [-232, 51]]      # places of the hand in a shop, one round after the other
const BUYS := [[106, 327], [80, 294], [48, 252], [4, 196], [-56, 117], [-144, 4], [-232, -108]]

var wrong := 0


## Everything; needs no data.
func _initialize() -> void:
	_shop("selling", SELLS, 6, [0, 16, 18, 20, 22, 24, 26])
	_shop("buying", BUYS, 10, [0, 8, 10, 12, 14, 16, 18])
	_rests()
	_many()
	_pen()
	print("hand_trail_check: %d WRONG" % wrong)
	quit()


## Says it if a and b are not alike.
func _tell(what: String, a: Variant, b: Variant) -> void:
	print("%s: %s" % [what, a])
	if a != b:
		wrong += 1
		print("  WRONG, should be %s" % [b])


## The hand has stood at the first place, goes along the others and then stands for `rest` rounds: how solid every place still is.
func _shop(what: String, way: Array, rest: int, should: Array) -> void:
	var t := PortHandTrail.new()
	for i in 14:                                         # the first round notes the place, the second lays it down
		t.step(Vector2(way[0][0], way[0][1]))
	for p: Array in way.slice(1):
		t.step(Vector2(p[0], p[1]))
	for i in rest:
		t.step(Vector2(way[-1][0], way[-1][1]))
	_tell(what, t.clear, should)
	_tell(what + ", places", t.places.map(func(v: Vector2) -> Array: return [int(v.x), int(v.y)]), way)


## Behind the pen of a question every round leaves a place: at rest nothing is drawn, and one round after a move one piece.
func _pen() -> void:
	var t := PortHandTrail.new()
	for i in 40:
		t.follow(Vector2(5, 5))
	_tell("pen at rest: places, pieces", [t.places.size(), t.pieces().size()], [19, 0])
	t.follow(Vector2(5, 10))
	_tell("it moves: pieces, opacity at the pen", [t.pieces().size(), t.clear[-1]], [1, 36])
	for i in 18:
		t.follow(Vector2(5, 10))
	_tell("nineteen rounds later", t.pieces().size(), 0)


## A hand that stands still keeps one place and draws nothing; one that is away has none.
func _rests() -> void:
	var t := PortHandTrail.new()
	var fewest := 9
	var most := 0
	for i in 100:
		t.step(Vector2(5, 5))
		if i > 1:
			fewest = mini(fewest, t.places.size())
			most = maxi(most, t.places.size())
	_tell("at rest, fewest and most places", [fewest, most], [1, 1])
	_tell("at rest, pieces", t.pieces().size(), 0)
	t.end()
	_tell("away, places", t.places.size(), 0)


## A hand that never stops has 19 places at most, and the streak is two wide, across its way.
func _many() -> void:
	var t := PortHandTrail.new()
	for i in 100:
		t.step(Vector2(0, i * 9))
	_tell("on its way, places", t.places.size(), 19)
	var piece: Array = t.pieces()[-1]
	_tell("width across a steep way", (piece[0][1] - piece[0][0]).abs(), Vector2(2, 0))
	_tell("opacity at the hand", piece[2], 38 / 128.0)
	for i in 10:
		t.step(Vector2(i * 9, 0))
	_tell("width across a level way", (t.pieces()[-1][0][1] - t.pieces()[-1][0][0]).abs(), Vector2(0, 2))
