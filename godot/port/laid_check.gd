extends SceneTree
## The ring where one saves (thing 2219, figure 1781) has only movements of its own, laid over nothing. Needs a picture:
##   Godot --rendering-driver opengl3 --path godot -s port/laid_check.gd
## Movement 2 turns its frame 4.8 times in 118 rounds and lets 13 large and 20 small stars a second go, all round the ring; movement 3 begins with 100 and 50.

var _wrong := 0


## Begins; the rest has to wait for pictures.
func _init() -> void:
	_go.call_deferred()


## One line for each question.
func _tell(what: String, here: Variant, there: Variant) -> void:
	_wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## Both movements, round by round.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var moves := PortMoves.open(data, "1781")
	var sparks := PortMarkSparks.of_body(data, Mods.new("", true), "1781")
	root.add_child(sparks)
	_tell("without an order the frame stands", _turned(moves), 0.0)
	moves.own_laid.play(2)
	var quarters := {}
	for i in 118:
		moves.own_laid.step(1)
		var at := _step(moves, sparks)
		quarters[int(floorf(at.angle() / (PI / 2)))] = true
		if i == 28:
			_tell("after 29 rounds, turned by 30.37 x 29 / 118 in radians, as degrees beyond a full turn", _turned(moves), 68.0)
	_tell("stars a second, large and small", [sparks._rates.get(5), sparks._rates.get(6)], [13.0, 20.0])
	_tell("quarters of the ring the small ones come from", quarters.size(), 4)
	moves.own_laid.play(3)
	_step(moves, sparks)
	_tell("when he steps in", [sparks._rates.get(5), sparks._rates.get(6)], [100.0, 50.0])
	print("laid_check: %d WRONG" % _wrong)
	quit()


## How far its frame (node 4) is turned away from where it began, 0 to 180 in whole degrees.
func _turned(moves: PortMoves) -> float:
	moves.pose()
	var a := rad_to_deg(moves.turn[4].get_angle())
	return roundf(minf(a, 360 - a))


## One round of the particles. Where the small stars come from, seen from the middle.
func _step(moves: PortMoves, sparks: PortMarkSparks) -> Vector2:
	moves.pose()
	var at := moves.matrices(Vector3.ZERO, 0)
	sparks.body_step(moves, 0, at, true)
	return Vector2(at[6].origin.x, at[6].origin.z)
