extends SceneTree
## A door that swings: the longer its motion has gone on, the wider the place it keeps Jack out of (Jack_AvoidDoor 002a1100, Jack_InDoorSwing 002a17a0). Point 1565.
## Run: --headless -s port/door_swing_check.gd

var wrong := 0                     # faults


## A line of the answer: right, or WRONG and counted.
func _say(what: String, here: Vector3, due: Vector3) -> void:
	var good := here.distance_to(due) < 0.01
	wrong += int(not good)
	print("%s  %s: %s, should be %s" % ["right" if good else "WRONG", what, here, due])


## One door at 0, 0, 0 that looks along z when shut. The limits are those of the original: 74 - (rounds + 20, at most 90) degrees up to 90.
func _init() -> void:
	var motion := PortMotion.new()
	motion._names = ["EVA_DOOR01"]
	motion.parts[0] = PortMotion.Part.new()
	var o := PortMotion.Order.new()
	var way := Vector3(0, 0, 5)
	for x: Array in [[0.0, 60.0, true], [0.0, 50.0, false], [20.0, 50.0, true], [20.0, 30.0, false], [40.0, 30.0, true], [60.0, 0.0, true], [90.0, -10.0, true], [90.0, -20.0, false], [90.0, 95.0, false]]:
		var doors := PortDoors.open(motion)
		motion.orders = {0: o}
		o.time = x[0]
		var a := deg_to_rad(x[1])
		var out := Vector3(sin(a), 0, cos(a))
		var step := out * 0.5
		_say("%.0f rounds, he stands %.0f degrees from the shut door, 100 off" % [x[0], x[1]], doors.step(out * 100, step), Vector3(0, 0, 8) if x[2] else step)
		_say("the same 195 off", PortDoors.open(motion).step(out * 195, step), Vector3(0, 0, 1) if x[2] else step)
	motion.orders = {}
	_say("a door that rests", PortDoors.open(motion).step(Vector3(50, 0, 50), way), way)
	print("%d WRONG" % wrong)
	quit()
