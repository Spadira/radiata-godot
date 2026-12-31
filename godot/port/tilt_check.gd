extends "res://port/rooms_check.gd"
## Who is turned about more than the upright axis: Jack on slanting ladders, persons a scene lays down or bends:  -s port/tilt_check.gd
## Needs place_tilts.json (tools/export_place_tilts.py). RECORDED is Jack in the original, let in at two such places of room 7a: his axes in the room.

const RECORDED := {3: [Vector3(0.8701, -0.0686, -0.4881), Vector3(-0.0559, 0.9702, -0.2359), Vector3(0.4897, 0.2326, 0.8403)],
		4: [Vector3(-0.8701, 0.0701, 0.4878), Vector3(-0.0538, 0.9704, -0.2354), Vector3(-0.4899, -0.2311, -0.8406)]}
const LADDERS := {"7a": [14, 23], "42": [30, 30], "4c": [15, 15], "4d": [15, 15], "72": [0, 0]}      # room -> how far its ladders slant at least and at most, degrees


## All of it.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	if await open("7a", 1):
		_axes()
		await _in_scenes()
		_softly()
	await _comes_in()
	for id: String in LADDERS:
		await _climb(id)
	print("tilt_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## How far from upright the body is drawn, whole degrees.
func _off_upright() -> int:
	var a := field.people.led.actor as PortActor
	return roundi(rad_to_deg(a._is[0].basis.orthonormalized().y.angle_to(Vector3.UP))) if a and a._is else 0


## The three angles of a place make the turn the original has.
func _axes() -> void:
	for n: int in RECORDED:
		var tilt: Vector3 = field.ground.call("tilt", n) if field.ground.has_method("tilt") else Vector3.ZERO
		var b := field.jack.moves.matrices(Vector3.ZERO, field.ground.entry(n)[1], tilt)[0].basis.orthonormalized()
		var most := 0.0
		for i in 3:                                      # here y and z point the other way
			var axis := b[i] * Vector3(1, -1, -1) * (1 if i == 0 else -1)
			most = maxf(most, axis.distance_to(RECORDED[n][i]))
		tell("place %d: his axes are those of the original" % n, most < 0.001, true)


## Command 2d with fixed angles, as 503.1, 658.7 and 701.2 give them to persons: at once, by a fifth of the rest in a round, and upright again with the next turn.
func _in_scenes() -> void:
	var p := field.people.led.actor as PortActor
	var r := PortScripts.open([0, 0, 0], 1, 0, 1)
	var to := func(how: int, x: float) -> void:
		var f := PackedFloat32Array([0, 0, 0, x, 1.0, 0]).to_byte_array().to_int32_array()
		field.people._look(p, 0, PackedInt64Array([how] + Array(f)), r)
	to.call(0x101c8, deg_to_rad(40))
	p.note()
	tell("40 degrees at once", _off_upright(), 40)
	p.turn_to(0, -1)
	p.note()
	tell("a new turn: a fifth of it is gone in the first round", _off_upright(), 32)
	for i in 60:
		p.note()
	tell("and all of it after a second", _off_upright(), 0)
	to.call(0x101d8, deg_to_rad(40))
	p.note()
	tell("by a fifth of the rest", _off_upright(), 8)
	p.turn_to(0, 0)
	p.note()
	tell("turned at once: upright at once", _off_upright(), 0)


## Command 2d about the upright axis in 30 rounds, evenly (way 2) and softly (way 3: slow, fast, slow): how far he is after 6, 15 and 24 rounds, and that both are over in the same round,
## since scripts wait for the end. The same for lying down.
func _softly() -> void:
	var p := field.people.led.actor as PortActor
	var r := PortScripts.open([0, 0, 0], 1, 0, 1)
	for way: int in [2, 3]:
		for lies: bool in [false, true]:
			p.turn_to(0, 0)
			var angle := PackedFloat32Array([deg_to_rad(90)]).to_byte_array().to_int32_array()[0]
			field.people._look(p, 0, PackedInt64Array([30 << 16 | (0x40 if lies else 0x80) | way << 4 | 8, angle]), r)
			var seen := []
			var ends := 0
			for i in 40:
				if lies:
					p._tilt_on()
				else:
					p._swing_on()
				if i + 1 in [6, 15, 24, 30]:
					seen.append(roundi(rad_to_deg(p._tilt.x if lies else p.heading)))
				if not ends and (p._tilt == p._tilt_to if lies else not p.turning()):
					ends = i + 1
			tell("way %d%s: degrees after 6, 15, 24 and 30 rounds" % [way, ", lying down" if lies else ""], seen, [18, 45, 72, 90] if way == 2 else [9, 45, 81, 90])
			tell("way %d%s: over in round" % [way, ", lying down" if lies else ""], ends, 30)
	p.turn_to(0, 0)


## Every ladder of a room from each end: how far he leans while he climbs, and that he stands upright behind it.
func _climb(id: String) -> void:
	if not await open(id, 1):
		return
	var most := []
	var last := []
	for d: Array in JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id)))["doors"]:
		if not int(d[1]) or d[2] and id not in ["4c", "4d"] or d[4] or int(d[1]) >= 100 or most.size() == 6:
			continue
		if field.room.id != id and not await open(id, 1):
			return
		await play(200, at_leisure)
		var from := field.ground.at_door(int(d[0]))
		if from == Vector3.INF:
			continue
		for i in 16:                                     # which way he has to look for it
			field.jack.enter(field.ground, from, i * TAU / 16)
			field.jack.wish_heading = i * TAU / 16
			field.press_talk()
			await play(3)
			if field.state.flags[0x63]:
				break
		if not field.state.flags[0x63]:
			continue
		var far := [0]
		await play(1500, func() -> bool:
			far[0] = maxi(far[0], _off_upright())
			return at_leisure())
		most.append(far[0])
		await play(90)
		last.append(_off_upright())
	tell("%s: how far he leans on %d ways up and down" % [id, most.size()], most.min() if most else -1, LADDERS[id][0])
	tell("%s: at most" % id, most.max() if most else -1, LADDERS[id][1])
	tell("%s: upright afterwards" % id, last.max() if last else -1, 0)


## Let in at a slanting place he leans as it does until the stick moves him; at one that is upside down (a mistake in the files of six rooms) he stands upright.
func _comes_in() -> void:
	if await open("7a", 3, [], 12.0, 20):
		tell("let in at place 3 of 7a he leans", _off_upright(), 14)
		push(0.4)
		await play(12)
		field.hand = Vector2.INF
		tell("and stands upright when he has walked 12 rounds", _off_upright(), 0)
	if await open("23f", 1, [], 12.0, 20):
		tell("let in at place 1 of 23f he stands", _off_upright(), 0)
