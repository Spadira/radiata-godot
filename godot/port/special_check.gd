extends "res://port/rooms_check.gd"
## Things in rooms that answer a step, a button or a kick, each done once the way the player does it, with what came of it written out: texts, parts of the room that moved, pieces of floor that
## went on or off, flags, the room he is in at the end, and whether he is free again. To be read against the list of special rooms: godot --headless -s port/special_check.gd -- FROM TO (or room, room ..)
## Words instead of rooms play what needs more than one act and judge it: stones (dc), totems (11c), mines (lifts of the Dwarf Tunnel), ladders and sand (18a), same (2b4), walls (what script 0 opens), climbs (every ladder inside a room), homes (a knock never lets him in; who is at home answers), answers (99 of the 103 homes, owner out and at home; part=0/6 takes the first of six parts, room=2e3 one room), vault (30b), axe (3d).

const STEP := 0                    # he stands on the area
const PRESS := 1                   # and presses the button for talking
const KICK := 2                    # he kicks from beside it
const KNOWS := 0x1d                # value of somebody: bit 1 = has spoken to him, so a knock at the door is answered
const WAIT := 3                    # nothing but time goes by
const DONE := [                    # room, area, how he does it, facing (degrees; -1 = none), flags on before, hour, times one after the other
	["276", 100, PRESS, 101, [], 12.0, 2], ["276", 101, KICK, -1, [], 12.0, 2], ["275", 0, WAIT, -1, [0x281, 0x282], 12.0, 1], ["275", 0, WAIT, -1, [0x281], 12.0, 1], ["275", 0, WAIT, -1, [], 12.0, 1],
	["292", 101, PRESS, 292, [], 12.0, 1], ["2e4", 114, PRESS, 45, [], 20.0, 1], ["2e4", 114, PRESS, 45, [], 12.0, 1], ["1fa", 102, PRESS, 90, [], 3.0, 1],
	["1f", 202, KICK, -1, [], 12.0, 2], ["89", 208, KICK, -1, [], 12.0, 2], ["8a", 101, PRESS, 79, [], 12.0, 1], ["9a", 0, WAIT, -1, [], 3.0, 1], ["9a", 0, WAIT, -1, [], 5.0, 1],
	["2f2", 103, PRESS, 22, [], 12.0, 1], ["2f2", 102, PRESS, -1, [], 12.0, 1], ["295", 212, KICK, -1, [], 12.0, 1], ["295", 212, KICK, -1, [0x329], 12.0, 1],
	["3d", 102, STEP, -1, [0x41d], 12.0, 1], ["36", 102, STEP, -1, [0x41d], 12.0, 1], ["14c", 100, STEP, -1, [], 12.0, 1], ["14c", 100, STEP, -1, [0x79e, 0x30f], 12.0, 1],
	["254", 218, KICK, -1, [], 12.0, 2], ["311", 202, KICK, -1, [], 12.0, 2], ["a0", 0, WAIT, -1, [], 6.97, 1], ["a0", 0, WAIT, -1, [], 16.97, 1],
	["285", 200, STEP, -1, [], 12.0, 1], ["285", 200, KICK, -1, [], 12.0, 1], ["285", 201, KICK, -1, [], 12.0, 1], ["286", 200, KICK, -1, [], 12.0, 1], ["288", 200, KICK, -1, [], 12.0, 1], ["288", 201, KICK, -1, [], 12.0, 1],
	["27c", 100, STEP, -1, [], 12.0, 1], ["27c", 100, STEP, -1, [], 22.0, 1], ["27c", 100, STEP, -1, [], 6.48, 1], ["27d", 100, STEP, -1, [], 22.0, 1],
	["286", 100, STEP, -1, [], 12.0, 1], ["286", 100, STEP, -1, [], 22.0, 1], ["286", 100, STEP, -1, [], 18.48, 1], ["287", 100, STEP, -1, [], 12.0, 1],
	["2a0", 100, STEP, -1, [], 12.0, 1], ["2a0", 100, STEP, -1, [-939], 12.0, 1], ["284", 100, PRESS, 0, [], 12.0, 1], ["24d", 100, STEP, -1, [], 12.0, 1],
	["266", 100, STEP, -1, [], 12.0, 1], ["266", 100, STEP, -1, [0x659], 12.0, 1], ["27a", 100, STEP, -1, [0x659], 12.0, 1], ["2a1", 101, STEP, -1, [], 12.0, 1], ["2a1", 101, STEP, -1, [0x65a], 12.0, 1], ["2a1", 101, STEP, -1, [0x65a, 0x63e], 12.0, 1],
	["2cd", 100, STEP, -1, [0x65a, 0x63e], 12.0, 1], ["2d9", 100, STEP, -1, [0x65a], 12.0, 1],
	["f9", 202, KICK, -1, [], 12.0, 1], ["f9", 203, KICK, -1, [], 20.0, 1], ["f9", 0, WAIT, -1, [], 18.48, 1], ["4f", 100, STEP, -1, [], 12.0, 1], ["4f", 100, STEP, -1, [0x707], 12.0, 1], ["11b", 100, STEP, -1, [], 12.0, 1], ["11b", 100, STEP, -1, [0x1230], 12.0, 1],
	["d0", 108, PRESS, 169, [], 12.0, 1], ["d0", 212, KICK, -1, [0x3e9], 12.0, 1], ["13a", 100, PRESS, 11, [], 12.0, 1], ["1fc", 100, PRESS, 22, [], 12.0, 1],
	["1f8", 100, PRESS, 0, [], 12.0, 1], ["133", 100, PRESS, 270, [], 12.0, 1], ["133", 101, PRESS, 90, [0x320], 12.0, 1],
	["3da", 100, PRESS, 90, [], 18.0, 1], ["1cb", 0, WAIT, -1, [], 12.0, 1], ["136", 0, WAIT, -1, [], 12.0, 1], ["20", 0, WAIT, -1, [], 12.0, 1]]


## All that were asked for, by place in the list or by room.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	for word in args:
		if word in ["stones", "totems", "mines", "ladders", "sand", "same", "walls", "climbs", "homes", "answers", "vault", "crest", "axe", "pads", "odd", "music", "job", "back", "up"]:
			await call("_" + word)
	var numbers := args.size() == 2 and args[0].is_valid_int() and args[1].is_valid_int() and int(args[1]) < 100
	for i in DONE.size():
		if not args or (i >= int(args[0]) and i < int(args[1]) if numbers else DONE[i][0] in args):
			await _one_of(DONE[i])
	print(preload("res://port/verdict.gd").line("special_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Puts him on an area, looking this way: as near to its middle as there is open ground, if possible no door, which before a shut door is only a strip. false = the room has none with this number.
func _put_on(n: int, facing: float) -> bool:
	return _put_there(n, facing, false) or _put_there(n, facing, true)


## The same; doors: a place that is a door or a ladder too will do.
func _put_there(n: int, facing: float, doors: bool) -> bool:
	for p: Dictionary in field.ground.pieces:
		if p.layer != 1 or not Array(p.no).any(func(word: int) -> bool: return word & 255 == n or word >> 8 & 255 == n or word >> 16 & 255 == n):
			continue
		var b: PackedFloat32Array = p.box
		var spots := []
		for i in 61:
			for k in 61:
				spots.append(Vector2(i - 30, k - 30) / 30.2)
		spots.sort_custom(func(one: Vector2, other: Vector2) -> bool: return one.length_squared() < other.length_squared())
		for s: Vector2 in spots:
			var at: Vector3 = Vector3((b[0] + b[3]) / 2 + s.x * (b[3] - b[0]) / 2, b[1], (b[2] + b[5]) / 2 + s.y * (b[5] - b[2]) / 2) + p.shift
			var hit := field.ground._hit(p, at.x - p.shift.x, at.z - p.shift.z)
			if hit and on_event(n).call(Vector3(at.x, hit[0] + p.shift.y, at.z)) and field.ground._open() and (doors or not field.ground.word >> 16 & 255):
				field.jack.enter(field.ground, Vector3(at.x, field.ground.y, at.z), facing)
				field.jack.wish_heading = facing
				return true
		for c: PackedFloat32Array in p.tri:              # small ones that lie far from each other
			var at: Vector3 = Vector3(c[0] + c[3] + c[6], c[1] + c[4] + c[7], c[2] + c[5] + c[8]) / 3 + p.shift
			if on_event(n).call(at) and field.ground._open() and (doors or not field.ground.word >> 16 & 255):
				field.jack.enter(field.ground, Vector3(at.x, field.ground.y, at.z), facing)
				field.jack.wish_heading = facing
				return true
	return false


## One line of the list.
func _one_of(d: Array) -> void:
	var flags := (d[4] as Array).filter(func(f: int) -> bool: return f > 0)
	if not await open(d[0], 1, flags, d[5]):
		return
	for f: int in d[4]:
		if f < 0:                                        # a thing he has
			PortBag.add(field.state, data, 1, -f, 1)
	await play(400, at_leisure)
	print("== %s:%d %s, flags %s, %.2f h" % [d[0], d[1], ["he steps there", "he presses there", "he kicks it", "time goes by"][d[2]], d[4].map(func(f: int) -> String: return "%x" % f if f > 0 else "thing %d" % -f), d[5]])
	for turn in int(d[6]):
		var flags_was: PackedByteArray = PackedByteArray(field.state.flags)
		var floor_was := _off_now()
		var there := true
		if d[2] == KICK:
			there = _put_before(d[1])
		elif d[2] != WAIT:
			there = _put_on(d[1], deg_to_rad(d[3] if d[3] >= 0 else rad_to_deg(field.jack.heading)))
		if not there:
			print("       no place for it")
			return
		await play(3)
		if d[2] == PRESS:
			field.press_talk()
		elif d[2] == KICK:
			field._kick = true
		var said := []
		var moved := {}
		var ran := {}
		var fight := false
		for i in 1500:
			await play(1)
			fight = fight or field.fight != null
			if fight:
				break
			for o: PortMotion.Order in field.motion.orders.values():
				if o.rounds != 0xffff or o.begin == o.end:
					moved[field.motion._names[o.node]] = [o.begin, o.end]
			for r: PortScripts.Run in field.people.scripts.runs:
				if r.kind == 3 and r.number:
					ran[r.number] = ran.get(r.number, 0) + 1
			var m := field.people.message
			if m.up and i % 40 == 0:
				var text: String = m._pages[-1]["text"] if m._pages else "?"
				if not said or said[-1] != text:
					said.append(text)
				field._talk = true
		var flags_now := []
		for f in field.state.flags.size():
			if field.state.flags[f] != flags_was[f]:
				flags_now.append("%x=%d" % [f, field.state.flags[f]])
		print("       said %s\n       moved %s\n       floor off %s -> %s\n       flags %s\n       scripts %s\n       ends in %s at %s, free %s, dark %.1f%s" % [said, moved, floor_was, _off_now(), flags_now, ran, field.room.id, field.jack.at.round(), at_leisure(), field.people.dark, ", FIGHT" if fight else ""])


## The pieces of floor that are switched off now, layer:number.
func _off_now() -> Array:
	return field.ground.pieces.filter(func(p: Dictionary) -> bool: return p.off).map(func(p: Dictionary) -> String: return "%d:%d" % [p.layer, p.number])


## Which piece of floor he stands on.
func _stands_on() -> int:
	field.ground.under(field.jack.at)
	return field.ground.pieces[field.ground.piece].number if field.ground.piece >= 0 else -1


## Dichett Region: the four stones sink when nobody has stood on them for five seconds, come up again, and never sink under him.
func _stones() -> void:
	if not await open("dc", 1):
		return
	var began := rounds
	for i in 4:
		field.state.vars[56 + i] = 0
	for i in 4:
		var cap := _cap(11 + i)
		var went := await play(900, func() -> bool: return cap.off)
		await play(110)
		var sunk := went and field.state.flags[0x246 + i] == 1
		var back := await play(900, func() -> bool: return not cap.off)
		tell("stone %d carries nobody, and then does again" % (i + 1), [sunk, back, field.state.flags[0x246 + i]], [true, true, 0])
		var there := _put_on(100 + i, 0)
		var y := field.jack.at.y
		await play(1000)
		tell("stone %d carries him as long as he stands there" % (i + 1), [there, bool(cap.off), absf(field.jack.at.y - y) < 5], [true, false, true])
	print("       %d rounds" % (rounds - began))


## Wind Valley: each totem that is kicked blows him to the island named in the list.
func _totems() -> void:
	var to := {200: 10, 201: 8, 203: 10, 204: 15, 205: 14, 206: 16, 207: 15, 208: 13, 209: 10, 210: 11, 211: 6, 212: 7, 213: 12}
	if not await open("11c", 1):
		return
	for n: int in to:
		await play(300, at_leisure)
		var there := _put_before(n)
		var from := _stands_on()
		var at := field.jack.at
		field._kick = true
		var gust := await play(60, func() -> bool: return field.state.flags[0x15c] == 1)
		await play(60)
		if at.distance_to(field.jack.at) < 200:          # it blows beside him: he goes into it
			there = _put_on(n - 100, 0) and there
			at = field.jack.at
			await play(60)
		var free := await play(1500, at_leisure)
		await play(60)
		tell("totem %d blows him from piece %d" % [n, from], [there, gust, _stands_on(), free, field.state.flags[0x15c]], [true, true, to[n], true, 0])
		print("       %.0f cm far" % at.distance_to(field.jack.at))
		await play(300)


## The lifts of the Dwarf Tunnel: called, up, down, and again.
func _mines() -> void:
	for r: Array in [["1be", 0x299], ["1c0", 0x293], ["1c1", 0x290], ["1c3", 0x28d], ["1cb", 0x28a]]:
		if not await open(r[0], 1):
			continue
		for i in 3:
			await play(400, at_leisure)
			var door := 3 if absf(field.ground.entry(3)[0].y - field.jack.at.y) < absf(field.ground.entry(4)[0].y - field.jack.at.y) else 4
			var from := field.jack.at.y
			var there := await walk(in_door(door))
			var clock := field.state.clock
			var rides := await play(1500, func() -> bool: return at_leisure() and absf(field.jack.at.y - from) > 300)
			for s in 60:                                     # he is free during the ride: up to the end of it
				var y := field.jack.at.y
				await play(10)
				if is_equal_approx(field.jack.at.y, y):
					break
			var goal: Vector3 = field.ground.entry(7 - door)[0]
			tell("%s: from door %d he is carried to the other level" % [r[0], door], [there, rides, absf(field.jack.at.y - goal.y) < 40 and field.state.flag(r[1], 2) == (2 if door == 3 else 1)], [true, true, true])
			print("       at %s, lift at %d, clock went on by %d s" % [field.jack.at.round(), field.state.flag(r[1], 2), (field.state.clock - clock) / 60])
			if not rides:
				break
			await walk(near(field.jack.at + (field.jack.at - Vector3(field.ground.entry(50)[0].x, field.jack.at.y, field.ground.entry(50)[0].z)).normalized() * 200, 60))      # off the zone, or it would take him back


const LADDERS := {32: [0x23d, 4281, 9984, 2531], 33: [0x23e, -411, 9814, 4978], 34: [0x23f, 4989, 10035, 1113], 36: [0x240, -4173, 8544, -1858], 37: [0x241, 2508, 9252, -4170], 38: [0x242, 3784, 8203, -2399],
	40: [0x243, 3426, 7056, 2003], 41: [0x244, 3778, 8202, -2384], 42: [0x245, 3069, 5128, 1178]}      # ladder -> flag, the last place he falls to
const SAND := {150: [870, 8879, 4494], 152: [-4393, 8651, 1186], 154: [-4692, 9541, -1393], 156: [-4309, 10465, -3053], 158: [-2909, 10409, -4376], 160: [333, 7373, -4207], 162: [3432, 6219, -1317], 164: [4526, 9141, -1480],
	166: [5041, 10073, -181], 168: [-3369, 6578, -1888], 170: [1529, 5361, -3107], 172: [2812, 6275, -2498], 174: [4696, 9106, -464], 176: [4205, 9024, 1903], 178: [4271, 8094, 470], 180: [4407, 8116, 61],
	182: [2847, 4257, -914], 184: [823, 7354, -4120], 186: [904, 5391, -3387], 188: [2943, 9236, -3853], 190: [-1620, 7448, -3920], 192: [2024, 6980, 3332], 194: [3227, 7042, 2316], 196: [3400, 6231, -1606]}      # rim -> the last place he falls to


## City of White Nights: the nine ladders without a top throw him down, once each; the block is gone then, also after coming back.
func _ladders() -> void:
	if not await open("18a", 1):
		return
	for n: int in LADDERS:
		await play(400, at_leisure)
		var foot := field.ground.at_door(n)
		var on := false
		for i in 16:                                     # which way he has to look for it
			field.jack.enter(field.ground, foot, i * TAU / 16)
			field.jack.wish_heading = i * TAU / 16
			field.press_talk()
			await play(3)
			on = field.jack.at.distance_to(foot) > 5 or field.people.scripts.running(3, n) != null
			if on:
				break
		await play(100)
		var fell := await play(1500, at_leisure)
		var l: Array = LADDERS[n]
		tell("ladder %d throws him down" % n, [on, fell, field.jack.at.distance_to(Vector3(l[1], l[2], l[3])) < 60], [true, true, true])
		await play(320)
		tell("       and is gone for good", field.state.flags[l[0]], 1)
		print("       he lies at %s" % field.jack.at.round())


## The 24 floors of sand: a step on the rim opens the hole, and who stands in it then falls; with patience the way is free.
func _sand() -> void:
	if not await open("18a", 1):
		return
	for n: int in SAND:
		await play(400, at_leisure)
		var there := _put_on(n, 0)
		await play(5)
		var runs := field.people.scripts.running(3, n) != null
		var falls := false
		for i in 400:
			_put_on(n + 1, 0)
			await play(1)
			if field.state.flags[0]:
				falls = true
				break
		var free := await play(1500, at_leisure)
		var l: Array = SAND[n]
		tell("sand %d: he falls" % n, [there, runs, falls, free, field.jack.at.distance_to(Vector3(l[0], l[1], l[2])) < 60], [true, true, true, true, true])
		print("       he lies at %s" % field.jack.at.round())


## The room whose doors lead into itself: each to its partner, without the picture getting dark.
func _same() -> void:
	for pair: Array in [[2, 13], [13, 2], [3, 5], [5, 3], [4, 11], [11, 4], [6, 10], [10, 6], [7, 12], [12, 7], [8, 1]]:
		if not await open("2b4", pair[0]):
			continue
		await play(300, at_leisure)
		var there := await walk(near(field.ground.entry(pair[0])[0] + Vector3(sin(field.ground.entry(pair[0])[1]), 0, cos(field.ground.entry(pair[0])[1])) * 60, 30))
		there = await walk(in_door(pair[0])) and there
		var dark := 0.0
		for i in 600:
			await play(1)
			dark = maxf(dark, field.people.dark)
			if i > 60 and at_leisure():
				break
		tell("door %d leads to door %d" % pair, [there, field.room.id, field.jack.at.distance_to(field.ground.entry(pair[1])[0]) < 120, dark], [true, "2b4", true, 0.0])


## Walls and barriers that are there or not by a flag, as script 0 of the room leaves them: room, piece of floor, flag that opens.
func _walls() -> void:
	for w: Array in [["285", 200, [], true], ["295", 212, [], false], ["295", 212, [0x329], true]]:
		if await open(w[0], 1, w[2], 12.0):
			await play(90)
			tell("%s area %d flags %s: stand, kick from nearby" % [w[0], w[1], w[2]], [_put_on(w[1], 0), _put_before(w[1])], [false, w[3]])
		else:
			tell("load room %s for kick check" % w[0], false, true)
	for w: Array in [["14", 14, 0x323], ["14", 15, 0x324], ["1b8", 4, 0x323], ["1bd", 4, 0x323], ["1c8", 2, 0x324], ["19b", 2, 0x40b], ["275", 2, 0x281], ["295", 2, -0x329]]:
		var off := []
		for on: bool in [false, true]:
			if await open(w[0], 1, [absi(w[2])] if on else []):
				off.append(bool(_cap(w[1]).get("off", false)))
		tell("%s: piece %d is in the way without flag %x, and not with it" % [w[0], w[1], absi(w[2])] if w[2] > 0 else "%s: piece %d is only there with flag %x" % [w[0], w[1], -w[2]], off, [false, true] if w[2] > 0 else [true, false])


## Every ladder that stays inside its room, from each end: he ends free, on ground, on the other level.
func _climbs() -> void:
	for id in ["42", "4c", "4d", "62", "6a", "71", "72", "73", "74", "75", "77", "7a", "7e", "86", "137", "14c", "153", "190", "196", "19a", "19c", "19e", "1a2", "1a9", "1aa", "1b8", "1bd", "310"]:
		if not await open(id, 1):
			continue
		for d: Array in JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id)))["doors"]:
			var n := int(d[0])
			if not int(d[1]) or d[2] or d[4] or int(d[1]) >= 100:
				continue
			await play(300, at_leisure)
			var from := field.ground.at_door(n)
			if from == Vector3.INF:
				continue
			var began := false
			for i in 16:                                     # which way he has to look for it
				field.jack.enter(field.ground, from, i * TAU / 16)
				field.jack.wish_heading = i * TAU / 16
				field.press_talk()
				await play(3)
				began = field.state.flags[0x63] == 1
				if began:
					break
			var free := await play(1500, at_leisure)
			tell("%s: ladder %d by script %d" % [id, n, d[1]], [began, free, field.room.id, absf(field.jack.at.y - from.y) > 60, field.ground.word >= 0], [true, true, id, true, true])
			if field.room.id != id:
				break


## Ladders that lead to another room, up or down: he is there, free and on floor. Flag 30d opens the gate of the graveyard before the ladder of 14c. Door 11 of 209 is a door that Theater Vancoor shuts for a part of the story, so it is not here.
func _up() -> void:
	for c: Array in [["209", 1], ["209", 14], ["208", 0], ["190", 0], ["14c", 0], ["153", 0], ["1aa", 0], ["1bd", 0]]:
		for d: Array in JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % c[0])))["doors"]:
			var n := int(d[0])
			if not d[2] or not int(d[1]) or c[1] and n != c[1] or d[4]:
				continue
			if not await open(c[0], 1, [0x30d]):
				break
			await play(300, at_leisure)
			var from := field.ground.at_door(n)
			var began := from == Vector3.INF
			if began:
				print("       %s: no floor has door %d" % [c[0], n])
				continue
			for i in 16:                                     # which way he has to look for it
				field.jack.enter(field.ground, from, i * TAU / 16)
				field.jack.wish_heading = i * TAU / 16
				field.press_talk()
				await play(3)
				began = field.state.flags[0x63] == 1
				if began:
					break
			var here := field.room.id
			await play(2400, func() -> bool: return field.room.id != here)
			var free := await play(1500, at_leisure)
			tell("%s: door %d by script %d" % [c[0], n, d[1]], [began, field.room.id, free, field.ground.word >= 0], [true, d[2], true, true])


## Homes: he knocks, somebody answers or nobody, and he stays outside. At noon and at night. Who has never spoken to him (bit 1 of value 1d) lets the door be; who has and is at home says something of their own, not the "..." of an empty house.
func _homes() -> void:
	for h: Array in [["214", 2, 112, false], ["1", 7, 123, false], ["1", 7, 123, true], ["1", 8, 281, true]]:
		for hour: float in [3.0, 12.0]:
			if not await _open_at(h[0], hour):
				continue
			if h[3]:
				field.people.set_value(h[2], KNOWS, field.people.value(h[2], KNOWS) | 1)
			var home: bool = h[3] and field.people.plan_of(h[2]) != 0 and _home_of(h[0], h[1]).get("home") == field.people.room_of(h[2])
			await play(300, at_leisure)
			var way := field.ground.entry(h[1])
			var there := await walk(in_door(h[1]))
			field.jack.wish_heading = way[1] + PI
			await play(20)
			field.press_talk()
			var said := []
			for i in 1500:
				await play(1)
				var m := field.people.message
				if m.up and i % 40 == 0:
					var text: String = m._pages[-1]["text"] if m._pages else "?"
					if not said or said[-1] != text:
						said.append(text)
					field._talk = true
				if i > 200 and at_leisure():
					break
			tell("%s door %d at %d h: he stays outside" % [h[0], h[1], hour], [there, field.room.id, at_leisure(), said.size() > 0], [true, h[0], true, true])
			print("       said %s" % [said])
			tell("%s door %d at %d h: %s" % [h[0], h[1], hour, "%d answers" % h[2] if home else "nobody answers"], said.any(func(t: String) -> bool: return t != "..."), home)
	await _where_creatures_are()


## Opens a room at this hour, with everybody where their plan has them then. open() alone begins at noon, and people do not go back in their day by themselves.
func _open_at(id: String, hour: float) -> bool:
	if not await open(id, 1, [], hour, 1):
		return false
	field.people.follow_clock(true)
	field.enter(id, 1)
	await play(90)
	return true


## A creature asks in which room it is (condition 12, the room loaded in the first place). They are all placed as copies (1012#100) and each stands for itself, unlike the copy of a person.
func _where_creatures_are() -> void:
	for w: Array in [["123", 1012], ["136", 1056]]:
		if not await _open_at(w[0], 12.0):
			continue
		var ids: Array = field.people.ones.keys().filter(func(id: int) -> bool: return id & 0xffff == w[1])
		var here := ids.filter(func(id: int) -> bool: return field.people.scripts.holds(12, 0, 0x20000000 | String(w[0]).hex_to_int(), PortScripts.open([0, 0, 0], 13, 0, id)))
		var there := ids.filter(func(id: int) -> bool: return field.people.scripts.holds(12, 0, 0x20000001, PortScripts.open([0, 0, 0], 13, 0, id)))
		tell("creatures %d of room %s, %s, know their room" % [w[1], w[0], ids.map(func(id: int) -> String: return "%d#%d" % [id & 0xffff, id >> 16])], [ids.size() > 0, here.size() == ids.size(), there.size()], [true, true, 0])


## The commands of a script: [number of the command, its words].
func _commands(words: Array) -> Array:
	var out := []
	var pc := 3
	while pc < (int(words[2]) if words[2] else words.size()):
		var word := int(words[pc])
		if word & 255 >= 0xf0:                                # a mark to go to, one word
			pc += 1
			continue
		out.append([word & 255, words.slice(pc + 1, pc + 1 + (word >> 8 & 255)).map(func(x: float) -> int: return int(x) & 0xffffffff)])
		pc += 1 + (word >> 8 & 255)
	return out


## The home behind a door: script (100 to 109) that answers a knock, owner, home (the room the owner has to be in); {} = none. All of it stands in the scripts of the door.
func _home_of(id: String, door: int) -> Dictionary:
	var scripts: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/rooms/%s.json" % id)))
	for d: Array in field._doors:
		if int(d[0]) != door:
			continue
		for c: Array in _commands(scripts.get(str(int(d[1])), [0, 0, 3])):
			var n: int = c[1][0] & 0xffff if c[0] == 4 and c[1] else 0          # starts a script
			if n < 100 or n > 109 or not scripts.has(str(n)):
				continue
			var owner := 0
			for a: Array in _commands(scripts[str(n)]):
				if a[0] == 0x15 and not owner:                 # makes itself 123#1
					owner = a[1][0] if a[1] else 0
				elif a[0] == 2 and owner >> 16 and a[1][0] >> 24 & 63 == 12:
					return {script = n, owner = owner & 0xffff, home = a[1][2] & 0xffff}
	return {}


## The hours at which the owners of these homes are at home: {door: [hour, ..]}. The clock is put on hour by hour and the plans of the day follow it.
func _hours_at_home(doors: Dictionary) -> Dictionary:
	var out := {}
	for n: int in doors:
		out[n] = []
	for hour in 24:
		field.state.clock = int((hour + 0.5) * PortState.HOUR)
		field.people.follow_clock(hour == 0)
		for n: int in doors:
			if field.people.plan_of(doors[n].owner) and field.people.room_of(doors[n].owner) == doors[n].home:
				out[n].append(hour)
	return out


## Every home whose owner answers a knock and whose script a door starts (99 of 103: not 96.105, which nothing starts, nor b4.104, b4.105 and ba.100, which other scripts start), once while its owner is out and at up to three hours at home (first, middle, last), the owner knowing him: whoever is at home by his plan says something, nobody else does; no text is missing and no script stops short.
func _answers() -> void:
	var part := [0, 1]
	var only := ""
	for word in OS.get_cmdline_user_args():
		if word.begins_with("part="):
			part = Array(word.substr(5).split("/")).map(func(x: String) -> int: return int(x))
		elif word.begins_with("room="):
			only = word.substr(5)
	var rooms := Array(DirAccess.get_files_at(data.path_join("scripts/rooms"))).map(func(f: String) -> String: return f.get_basename())
	var turn := -1
	var count := {homes = 0, knocks = 0, answered = 0}
	for id: String in rooms:
		var own := FileAccess.get_file_as_string(data.path_join("scripts/rooms/%s.json" % id))
		if not range(100, 110).any(func(n: int) -> bool: return own.contains('"%d"' % n)):
			continue
		turn += 1
		if turn % int(part[1]) != part[0] or only and id != only:
			continue
		var doors := {}
		if not await open(id, 1, [], 0.5):
			continue
		for d: Array in field._doors:
			var home := _home_of(id, int(d[0]))
			if home:
				doors[int(d[0])] = home
		var hours := await _hours_at_home(doors)
		for n: int in doors:
			var home: Dictionary = doors[n]
			var at: Array = hours[n]
			var tries := {}
			if at:
				tries = {at[0]: 1, at[at.size() / 2]: 1, at[-1]: 1}
			var out := range(24).filter(func(h: int) -> bool: return not h in at)
			if out:
				tries[out[out.size() / 2]] = 0
			print("       %s door %d: %d is at home at %s" % [id, n, home.owner, at])
			count.homes += 1
			for hour: int in tries:
				if await _open_at(id, hour + 0.5):
					count.knocks += 1
					count.answered += int(await _knock(n, home, "%s door %d (%d) at %d h" % [id, n, home.owner, hour]))
	print("       %s" % count)


## Puts him at a door and lets him knock until all is over; judges who answers. true = somebody has.
func _knock(n: int, home: Dictionary, what: String) -> bool:
	var people := field.people
	people.set_value(home.owner, KNOWS, people.value(home.owner, KNOWS) | 1)
	await play(300, at_leisure)
	var spots: Array[Vector3] = []
	var way: float = field.ground.entry(n)[1] + PI if field.ground.entry(n) else 0.0
	for p: Dictionary in field.ground.pieces:
		for t: PackedFloat32Array in p.tri:
			var at: Vector3 = Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3 + p.shift
			if in_door(n).call(at) and field.ground._open():
				spots.append(Vector3(at.x, field.ground.y, at.z))
	if spots.is_empty():
		tell(what + ": a place to stand at the door", false, true)
		return false
	field.jack.enter(field.ground, spots[0], way)
	field.jack.wish_heading = way
	var attempt := 0
	people.lacks.clear()
	var at_home: bool = people.plan_of(home.owner) != 0 and people.room_of(home.owner) == home.home
	var said := []
	var empty := false
	var ran := false
	var nobody := false                                   # scene 810 script 10 says the "..." of an empty house; some owners have no more to say than that either
	for i in 2400:
		# A passerby can push Jack outside the trigger before the first knock.
		if not ran and i > 0 and i % 120 == 0 and at_leisure() and field.jack.door != n and field.room.id == seen_rooms[0]:
			attempt = (attempt + 1) % spots.size()
			field.jack.enter(field.ground, spots[attempt], way)
			field.jack.wish_heading = way
		if not ran and i % 20 == 0:
			field.press_talk()
			if i >= 100 and at_leisure() and field.state.flags[0x63] == 0:                                      # not this way: he turns on by an eighth until the door hears him
				field.jack.heading = way + i / 40 * TAU / 8
				field.jack.wish_heading = field.jack.heading
		await play(1)
		if not ran:                                           # who is at home counts at the moment of the knock: a plan goes on meanwhile
			at_home = people.plan_of(home.owner) != 0 and people.room_of(home.owner) == home.home
			ran = people.scripts.runs.any(func(r: PortScripts.Run) -> bool: return r.kind == 3 and r.number == home.script)
		var m := people.message
		nobody = nobody or people.scene == 810
		if m.up and i % 40 == 0:
			var text: String = m._pages[-1]["text"] if m._pages else ""
			empty = empty or not text
			if not said or said[-1] != text:
				said.append(text)
			field._talk = true
		if (ran or i > 1500) and i > 200 and at_leisure() and field.state.flags[0] == 0:
			break
	var answered := ran and not nobody and said.size() > 0
	if not ran and not at_home and field.room.id != seen_rooms[0]:
		tell(what + ": open, he goes in to " + field.room.id, at_leisure(), true)      # a shop or hall by day
		return false
	tell(what, [ran, answered, empty, people.lacks.keys().any(func(x: String) -> bool: return x.begins_with("line")), at_leisure(), field.room.id], [true, at_home, false, false, true, seen_rooms[0]])
	print("       %s, lacks %s, said %s" % ["at home" if at_home else "in room %x by plan %d" % [people.room_of(home.owner), people.plan_of(home.owner)], people.lacks, said])
	return answered


## The vault of the Void Community: shut unless the guard's story is at exactly 1.
func _vault() -> void:
	for story in [0, 1, 2]:
		if not await open("30b", 1, [], 20.0):
			return
		field.people.set_value(83, 0x12, story)
		await play(300, at_leisure)
		var from := field.ground.at_door(3)
		field.jack.enter(field.ground, from, PI / 2)
		field.jack.wish_heading = PI / 2
		field.press_talk()
		await play(3)
		var there: bool = from != Vector3.INF and field.state.flags[0x63] == 1
		await play(700, func() -> bool:
			field._talk = field.people.message.up
			return field.room.id != "30b")
		tell("vault with the guard's story at %d" % story, [there, field.room.id], [true, "30c" if story == 1 else "30b"])


## Shrine of Fray: he walks at the crest door, without the crest and with it.
func _crest() -> void:
	for has: bool in [false, true]:
		if not await open("2a0", 1):
			return
		if has:
			PortBag.add(field.state, data, 1, 939, 1)
		await play(400, at_leisure)
		push(PI / 2)
		await play(1200, func() -> bool: return field.room.id != "2a0")
		field.hand = Vector2.ZERO
		tell("crest door %s the crest" % ("with" if has else "without"), field.room.id, "2a1" if has else "2a0")
		print("       at %s" % field.jack.at.round())


## The golden axe: the tale runs to its end and lets him go.
func _axe() -> void:
	if not await open("3d", 1, [0x41d]):
		return
	await play(300, at_leisure)
	var there := _put_on(102, 0)
	await play(60)
	var began := field.state.flags[0]
	for i in 12000:
		await play(1)
		field._talk = field.people.message.up and i % 40 == 0
		if at_leisure() and not field.state.flags[0]:
			break
	tell("the golden axe", [there, began, at_leisure(), field.state.flags[0x2d9]], [true, 1, true, 1])


const LIFTS := [["123", 3, 757, -401, -851], ["123", 6, -1506, -645, -1142], ["123", 7, -2314, -361, -2612], ["123", 4, -3583, -381, -2588], ["124", 3, -4338, 22, -3368], ["125", 4, -9736, -417, -3367], ["126", 3, 748, -402, -842]]      # room, piece of floor that rises, where he is put back


## A fight met on a lift: afterwards he stands where it starts, not in the air; beside it he stands where he was. A place to come back to from an older order does not count.
func _back() -> void:
	no_creatures = true
	for l: Array in LIFTS:
		for on: bool in [true, false]:
			if not await open(l[0], 1):
				return
			await play(300, at_leisure)
			if on:
				for p: Dictionary in field.ground.pieces:
					if p.layer == 0 and int(p.get("number", -1)) == l[1]:
						var t: PackedFloat32Array = p.tri[0]
						field.jack.enter(field.ground, Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3 + p.shift, 1.0)
				field._round_done()
			var piece := field.people.ground_piece(1)
			var at := field.jack.at
			var way := field.jack.heading
			var days := field.people.days
			days.back = 0x8e
			days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = PortFightEnd.WILD}
			days.against(180, 0, PackedInt64Array([180, 20, 1]))
			days.fighting = true
			field.fights = true
			var began := await play(300, func() -> bool: return field.fight != null)
			if began:
				field._leave_fight()
				field._between(PortFightEnd.WON)
				await play(30)
			var goal := Vector3(l[2], l[3], l[4]) if on else at
			var off := Vector2(field.jack.at.x - goal.x, field.jack.at.z - goal.z).length()
			print("       stood on piece %d at %s, is at %s in %s" % [piece, at.round(), field.jack.at.round(), field.room.id])
			tell("%s: after a fight %s lift %d he is where he should be" % [l[0], "on" if on else "beside", l[1]], [began, piece == l[1], field.room.id, off < 5, is_equal_approx(field.jack.heading, 0.0 if on else way)], [true, on, l[0], true, true])


## The pads of 254 and 311: with the friend a kick opens the hidden door and the next one shuts it, without him nothing opens. A kick while it moves counts for nothing.
func _pads() -> void:
	no_creatures = true
	for p: Array in [["254", 218, 55, 0x12b2, 2], ["311", 202, 72, 0x12ad, 3]]:
		for friend in 2:
			if not await open(p[0], 1):
				continue
			field.people.set_value(p[2], 0x0d, friend)
			await play(300, at_leisure)
			var was := []
			for i in 2:
				var there := _put_before(p[1])
				field._kick = true
				await play(60)
				field._kick = true                           # while it moves
				await play(900, at_leisure)
				await play(200)
				was.append([there, field.state.flag(p[3], 1), bool(_cap(p[4]).get("off", false))])
			tell("%s: the hidden door, friend %d: open, then shut" % [p[0], friend], was, [[true, 2, true], [true, 0, false]] if friend else [[true, 0, false], [true, 0, false]])


## Odd or even with Hyann at 10:00 on the nonhuman side: what one talk brings or costs, whoever wins four throws gets him as a friend.
func _odd() -> void:
	var ends := {-10: 0, -90: 0, -890: 0, -8890: 0, 1110: 0}      # lost at the first throw, the second .., all won
	for n in 40:
		if ends.values().all(func(k: int) -> bool: return k > 0):
			break
		if not await open("106", 1, [0x3f5], 10.0):
			return
		seed(n)
		PortRecords.set_value(field.state, data, field.state.leads, 6, 20000)
		field.people.set_value(190, 0x1d, field.people.value(190, 0x1d) | 1)      # they have met
		PortRecords.of(field.state, data, field.state.leads)["level"] = 60
		var one: PortPeople.One = field.people.ones[190]
		await play(900, func() -> bool: return stand_before(one))
		var before := PortRecords.value(field.state, data, field.state.leads, 6)
		field.press_talk()
		await play(30)
		var rest := 0
		for i in 6000:                                       # always the first answer: he plays, says odd, goes on
			await play(1)
			field._talk = field.people.message.up and i % 15 == 0
			if field._talk and "words" in OS.get_cmdline_user_args():
				print("         %d: %s" % [i, str(field.people.message._pages[-1]["text"]).left(70)])
			rest = rest + 1 if at_leisure() else 0
			if rest > 240:                               # between two texts he is free for a moment too
				break
		var by := PortRecords.value(field.state, data, field.state.leads, 6) - before
		var won: int = field.people.value(190, 0x0d)
		print("       own bits %d, level %d of %d, doing %d, talks %d, clock %.2f, money %d" % [field.people.value(190, 0x1d), PortRecords.value(field.state, data, 1, 0x43), PortRecords.value(field.state, data, 190, 0x43), field.people.value(190, 0x11), field.people.value(190, 0x0f), field.state.clock / float(PortState.HOUR), before])
		tell("odd or even, talk %d: %d dagols" % [n, by], [ends.has(by), won], [true, 1 if by == 1110 else 0])
		if not ends.has(by):
			break
		ends[by] += 1
	print("       %s" % ends)


## Music that asks where he is (79), who is there (10a) or both (3ac): which piece plays.
func _music() -> void:
	for m: Array in [["79", 0x1270, Vector3(1538, 704, -2001), 28, 14, 14, 20.0], ["3ac", 0x1273, Vector3(-4508, 0, 4445), 48, 8, 8, 16.0]]:
		if not await open(m[0], 1, [], m[6]):
			continue
		await play(300, at_leisure)
		var got := []
		for step: Array in [[0, 1000], [1, 1000], [1, 2500], [1, 3300], [1, 2500], [1, 1000], [0, 1000]]:      # is he there, how far from him
			field.state.flags[m[1]] = step[0]
			for i in 60:
				field.jack.at = m[2] + Vector3(step[1], 0, 0)
				field.state.flags[m[1]] = step[0]
				await play(1)
			got.append(field.people.sound.piece)
		tell("%s: music by the distance" % m[0], got, [m[4], m[3], m[4], m[4], m[4], m[3], m[4]])
	for h: Array in [[6.0, 71], [12.0, 11], [19.0, 71]]:
		if await open("10a", 1, [], h[0]):
			for f: int in [0x1271, 0x1272, 0x128d, 0x128e]:
				field.state.flags[f] = 0
			await play(30)
			tell("10a at %d h" % h[0], field.people.sound.piece, h[1])


## Goblin Cemetery with guild job 4: with thing 337 in the bag the job is done.
func _job() -> void:
	if not await open("15c", 1):
		return
	field.state.vars[19] = 4
	field.state.flags[0x1d52] = 1
	field.state.flags[0x1d53] = 0
	field.enter("15c", 1)
	await play(400, at_leisure)
	var before := [field.state.vars[19], field.state.flag(0x1d52, 1)]
	PortBag.add(field.state, data, 1, 337, 1)
	await play(60)
	tell("job 4 is done with thing 337", [before, field.state.vars[19], field.state.vars[20], field.state.vars[61], field.state.flag(0x1d52, 1)], [[4, 1], 0, 4, 3000, 2])
