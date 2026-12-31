extends SceneTree
## The colour the ground of a street gives in its shade (floor script 201: 0.54, 0.84, 0.84 by day), and that nobody keeps it: -s port/shade_colour_check.gd
## In each street Jack is put on such ground, then on open ground, then he leaves the room from the shade, and at last he stands there while the evening comes and through a night.

const STREETS := ["2a8", "2c6", "2e4", "230", "24e", "26c", "280", "333", "3aa", "3ac"]
const SHADE := Vector3(0.54, 0.84, 0.84)
const SCRIPT := 201
const PLACE := 4                       # which number of the ground names it (V: ground4)
const STEP := 60.0                     # cm between two places looked at

var field: PortField
var robot := PortFriendRobot.new()
var _right := 0
var _wrong := 0


## The tree has to stand first.
func _init() -> void:
	_run.call_deferred()


## All streets, then the two hours at which the shade goes by itself.
func _run() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortPad.for_tests = true
	PortSave.folder = "user://shade_colour_check"
	field = PortField.new()
	root.add_child(field)
	if not field.start(data, Mods.new("", true), PortFriendRobot.HOME, 1):
		print("the game does not start. 1 WRONG")
		quit()
		return
	robot.take(field)
	robot.begin(0, PortFriendWays.LATE, [PortFriendWays.GATE])
	robot.play(10)
	for id: String in STREETS:
		_hour(9)
		field.enter(id, 1)
		robot.play(30)
		var dark := _spot(true)
		var open := _spot(false)
		if not dark.is_finite() or not open.is_finite():
			print("%s: no such ground" % id)
			continue
		_put(dark)
		_is("%s, in the shade" % id, SHADE)
		_put(open)
		_is("%s, out of it" % id, Vector3.ONE)
		_put(dark)
		field.enter("1f8", 1)
		robot.play(20)
		_is("%s, from the shade through a door" % id, Vector3.ONE)
		field.enter(id, 1)
		robot.play(20)
		_put(dark)
		field.state.clock += int(18.4 * PortState.HOUR) - field.state.second()
		robot.play(600)
		_is("%s, at %s in what was the shade" % [id, field.state.hour_text()], Vector3.ONE)
		_hour(9)
		field.enter(id, 1)
		_put(dark)
		robot.night(9)
		_is("%s, in the shade when a night begins, next day in %s" % [id, field.room.id], Vector3.ONE)
	print("%d right, %d WRONG" % [_right, _wrong])
	OS.kill(OS.get_process_id())


## Another hour of this day.
func _hour(h: int) -> void:
	var back := h * PortState.HOUR < field.state.second()
	field.state.clock += h * PortState.HOUR - field.state.second()
	field.people.follow_clock(back)


## A place on ground with the script of the shade, or on open ground with no script at all, a step away from any other; INF = there is none.
func _spot(dark: bool) -> Vector3:
	var g := field.ground
	for ring in range(0, 90):
		for k in maxi(ring * 6, 1):
			var at: Vector3 = field.jack.at + Vector3(STEP * ring, 0, 0).rotated(Vector3.UP, TAU * k / maxi(ring * 6, 1))
			var fits := true
			for by: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK, Vector3.ZERO]:
				g.under(at + by * STEP)
				var there := g.event >> 8 * (PLACE % 3) & 255
				fits = fits and g.word >= 0 and not g.word & 0x80 and g.event & 0xff00ff == 0 and there == (SCRIPT if dark else 0)
			if fits:
				return Vector3(at.x, g.y, at.z)
	return Vector3.INF


## Puts Jack there and lets the colour come or go.
func _put(at: Vector3) -> void:
	field.jack.at = at
	robot.play(80)


## The colour Jack is drawn with.
func _is(what: String, wanted: Vector3) -> void:
	var p: PortPaint = field.jack.paint
	var c := Vector3.ONE
	if p:
		for slot in 3:
			c *= p.value(PortPaint.COLOUR, slot, 0)
	var ok := c.distance_to(wanted) < 0.02
	_right += int(ok)
	_wrong += int(not ok)
	print("%s: %.2v at %.0v, floor script %d%s" % [what, c, field.jack.at, field.people.ground_value(1, PLACE), "" if ok else ", not %.2v  WRONG" % wanted])
