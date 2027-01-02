extends SceneTree
## Checks how a value goes on outside its keys (port/track.gd) and the tracks of one axis (port/axes.gd): numbers worked out by hand from
## CurveNumberLine_Value, CurveNumberCurve_Value and CurveTurnLine_Value of the original, then every file of data/moves_axes and every room.
## Godot -s port/track_check.gd

var _wrong := 0  # lines that are not as expected


## One line of the report.
func _say(right: bool, what: String) -> void:
	if not right:
		_wrong += 1
	print("right  " if right else "WRONG  ", what)


## A track of single numbers against what is expected at several times: [time, value], ..
func _numbers(what: String, from: Array, expected: Array) -> void:
	var t := PortTrack.open(from)
	for x: Array in expected + expected:                 # twice: what was looked up last must not matter
		var got := t.number(x[0])
		if absf(got - x[1]) > 0.0001:
			_say(false, "%s at %s: %s, expected %s" % [what, x[0], got, x[1]])
			return
	_say(true, what)


## The angle about y of a part of a room in round `rounds` beyond its keys: it must reach `value` (radians) somewhere in that round, `long` being its length.
func _room_track(room: String, node: int, rounds: int, value: float, long: float) -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data/rooms/%s/motion.json" % room)
	for n: Array in JSON.parse_string(FileAccess.get_file_as_string(data))["nodes"]:
		if int(n[0]) == node:
			var t := PortTrack.open((n[7][1] as Array).slice(2))
			var a := t.number(rounds * long + 0.01)
			var b := t.number((rounds + 1) * long - 0.01)
			_say(value <= maxf(a, b) + 0.001 and value >= minf(a, b) - 0.001, "room %s, part %d, round %d: %.3f to %.3f, the original has %.3f" % [room, node, rounds, a, b, value])


## Every rule with numbers worked out by hand, single tracks of rooms against the original, then all files of single axes.
func _init() -> void:
	var empty := PortTrack.open(["curve", 0, 0, []])
	_say(empty.number(1) == 0 and empty.number_in(1, 0.5) == 0, "empty number curve")
	_say(empty.place(1) == Vector3.ZERO and empty.place_in(Vector3.ONE, 0.5) == Vector3.ZERO, "empty vector curve")
	var mixed := PortTrack.open(["line", 4, 4, [[0, 0], [8, 8], [2, 102], [9, 109], [10, 110]]])
	mixed.number(11)
	_say(mixed.number(5) == 105, "extrapolation from the end moves the cursor to the last pair")
	mixed.number(-1)
	_say(mixed.number(5) == 5, "extrapolation before the start resets the cursor")
	mixed.number(11)
	mixed.forget()
	_say(mixed.number(5) == 5, "forget starts a fresh search")
	var line := [[10, 0.0], [20, 5.0], [30, 2.0]]
	_numbers("rule 0 holds the ends", ["line", 0, 0, line], [[0, 0.0], [15, 2.5], [30, 2.0], [99, 2.0]])
	_numbers("rule 1 begins anew", ["line", 1, 1, line], [[5, 3.5], [30, 0.0], [35, 2.5], [59, 4.5]])
	_numbers("rule 2 leads to the first value", ["line", 2, 2, line], [[15, 2.5], [25, 2.5], [35, 2.5], [45, 2.5]])
	_numbers("rule 3 goes to and fro", ["line", 3, 3, line], [[35, 3.5], [45, 2.5], [55, 2.5]])
	_numbers("rule 4 goes on straight", ["line", 4, 4, line], [[0, -5.0], [40, -1.0]])
	_numbers("rule 5 goes on from the end", ["line", 5, 5, line], [[5, 1.5], [35, 4.5], [55, 6.5]])
	_numbers("rule 4 with curves takes the first slope at both ends", ["curve", 4, 4, [[0, 1.0, 0.0, 3.0], [10, 2.0, 7.0, 0.0]]], [[-10, -2.0], [20, 7.0]])
	# Clouds and the flicker of a lamp's shadow, with values out of the memory of the original
	_room_track("11f", 24, 615, -108.5873, 50.0)
	_room_track("11f", 25, 1025, -180.3505, 30.0)
	_room_track("11d", 26, 16, -4.1422, 30.0)
	var turn := PortTrack.open(["arc", 5, 5, [[0, 0, 0, 0, 1], [60, 0, 0.707107, 0, 0.707107], [120, 0, 1, 0, 0], [180, 0, 0.707107, 0, -0.707107], [240, 0, 0, 0, -1]]])
	_say(turn.turn(300).is_equal_approx(turn.turn(60)) or turn.turn(300).is_equal_approx(-turn.turn(60)), "a part with rule 5 keeps turning in the second round")
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	# a second turn per key, whose numbers lie more than a quarter apart: the direct way, not the short one
	var long := PortTrack.open(["double", 0, 0, [[0, 0, 0, 0, 1, 0, 0, 0, 1], [60, 0, 0.866025, 0, -0.5, 0, 0.866025, 0, -0.5]]])
	_say(rad_to_deg(long.turn(30).angle_to(Quaternion(0, 0.866025, 0, 0.5))) < 0.1, "a turn with a second turn per key goes the direct way round")
	for form: String in ["short", "double"]:
		var frames := []
		for key: Array in [[0, 0, 0, 0, 1], [10, 0, 0, 0, 1], [20, 0, 1, 0, 0]]:
			frames.append(key + key.slice(1) if form == "double" else key)
		var straight := PortTrack.open([form, 4, 4, frames])
		_say(straight.turn(25).is_equal_approx(Quaternion.IDENTITY), form + " extends the first interval safely")
		_say(straight.turn(15).y > 0.7, form + " returns to the last interval")
		var cycle := PortTrack.open([form, 5, 5, frames])
		_say(cycle.turn(45).is_equal_approx(Quaternion(0, 2, 0, -1)), form + " adds two component deltas")
		_say(cycle.turn(-15).is_equal_approx(Quaternion(0, -1, 0, 2)), form + " subtracts a component delta")
	var files := 0
	var sets := 0
	var odd := []
	for f in DirAccess.get_files_at(data.path_join("moves_axes")):
		files += 1
		var from: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("moves_axes").path_join(f)))
		var numbers := {}
		for k: String in from:
			for node: String in from[k]:
				numbers.get_or_add(node, numbers.size())
		var all := PortMoves._set_of(data, f.get_basename(), numbers)
		for k: String in from:
			if not all.has(int(k)):
				odd.append(f + " " + k)
				continue
			var m: PortMoves.Move = all[int(k)]
			m.open()
			sets += 1
			for which: Dictionary in [m.places, m.turns, m.sizes]:
				for i: int in which:
					if which[i] is PortAxes:
						for x: float in [0.0, m.length * 0.37, m.length]:
							if which == m.turns and not (which[i].turn(x) as Quaternion).is_normalized() or which != m.turns and not (which[i].place(x) as Vector3).is_finite():
								odd.append("%s %s node %d" % [f, k, i])
	_say(files > 100 and not odd, "%d files with %d movements of single axes; odd: %s" % [files, sets, odd.slice(0, 5)])
	print("track_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())
