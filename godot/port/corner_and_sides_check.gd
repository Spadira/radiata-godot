extends SceneTree
## What goes with a spoken line: the corner below it, the live portrait that changes sides, and the plate that says how much money one got: `--headless -s port/corner_and_sides_check.gd`

const CORNER := 2                  # moving picture of the sheet of speech: a button goes on
const CLIMBS := [0, 0, 0, 0, 0, -2, -2, -2, -2, -2, -4, -4, -4, -4, -4, -6, -6, -6, -6, -6, -8, -8, -8, -8, -8, -10, -10, -10, -10, -12]      # its height in each round, in lines; then the same again

var wrong := 0                     # how many lines differ


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## All parts.
func _run() -> void:
	_corner()
	_changes_sides()
	_amount()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One comparison; says it when the two differ.
func tell(what: String, is_: Variant, should: Variant) -> void:
	wrong += int(is_ != should)
	print("%s  %s%s" % ["ok   " if is_ == should else "WRONG", what, "" if is_ == should else ": %s, should be %s" % [is_, should]])


## Three times up, each time down again within one round (Animation_Step, _Advance and _Rewind of the original, worked out round by round).
func _corner() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var flat := PortFlat.open(data, "speech")
	var thing := flat.make(CORNER)
	thing.begin(CORNER)
	var heights := []
	for i in 3 * CLIMBS.size():
		heights.append(int(thing.part(1).at.y))
		thing.step()
	tell("the corner climbs in 30 rounds and drops at once", heights, CLIMBS + CLIMBS + CLIMBS)
	flat.free()


## Somebody who has been seen for ten rounds at the left is ordered to the right: the same picture, no older and no younger; whoever was there goes.
func _changes_sides() -> void:
	var busts := PortBusts.new()
	var people := {1: _somebody(), 2: _somebody()}
	var actor_of := func(who: int) -> PortActor: return people.get(who)
	busts.show_of(1, 0, 0, actor_of)
	busts.show_of(2, 1, 0, actor_of)
	for i in 10:
		busts.step(null, actor_of, Vector3.ZERO, Vector3.FORWARD)
	busts.show_of(1, 1, 0, actor_of)
	tell("he stands at the right", busts.at_right(1), true)
	tell("and has been seen as long as before", busts._all[1].age, 10.0)
	tell("his own picture knows its side", busts._all[1].side, 1)
	tell("nobody is left at the left, nor the one who stood at the right", [busts._all[0] == null, busts.shows(2)], [true, false])
	busts.free()


## Between the words of the plate and the first digit that is seen lies room for one digit: the last of the hidden zeros in front counts as seen
## (PartNumber_WidthShown). An amount that fills all eight places has no zero to hide. How far the first digit stands from the words, in digits.
func _amount() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var plate := PortPlate.ready_for(data, null)
	for x: Array in [[300, 1], [1, 1], [9999999, 1], [12345678, 0]]:
		plate.money(x[0])
		var t := plate._plate
		var one: float = PortPlate.THIN[2].x * t.part(3).scale.x
		var first := t.part(3).at.x + one * (8 - str(x[0]).length())
		tell("%d dagols: room of %d digit before them" % x, roundf((first - t.part(6).at.x - plate._wide(t.part(6))) / one), float(x[1]))
	plate.free()


## A figure of which there can be a picture.
func _somebody() -> PortActor:
	var a := PortActor.new()
	a.moves = PortMoves.new()
	a.moves._file = "1"
	return a
