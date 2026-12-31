extends "res://port/chests_check.gd"
## Every thing and sum of money that is hidden in crates, trees, pots and grass (chests_check.gd has the chests) is kicked out once:  --headless -s port/finds_check.gd -- LIST [FROM-TO | ROOM ..]
## LIST = docs/finds.csv of radiata-decomp, made from the scripts of the disc; FROM-TO = places among its rooms. He is put beside each of them: whether one can walk there is another question.
## What comes, how much of it and how many kicks it took; that another kick brings nothing, not even after he has left the room; what comes back every day does so after a night.

const KICKS := 5                   # at most, until something comes

var _near: Array = []              # who stood beside him at the last first kick
var _of := {}                      # room -> {number of the script: [[thing, how many, flag, whether every day], ..]}


## Reads the list and goes from room to room.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	no_creatures = true
	var args := OS.get_cmdline_user_args()
	var f := FileAccess.open(args[0], FileAccess.READ)
	var head := f.get_csv_line()
	while not f.eof_reached():
		var line := f.get_csv_line()
		if line.size() < head.size():
			continue
		var r := {}
		for i in head.size():
			r[head[i]] = line[i]
		if r.object == "" or r.object.begins_with("EVA_treasure") or not r.comes_back in ["once", "every day"]:
			continue
		if not _of.has(r.room):
			_of[r.room] = {}
		var n := int(str(r.script).get_slice(".", 1))
		if not _of[r.room].has(n):
			_of[r.room][n] = []
		_of[r.room][n].append([int(r.thing), int(r.count), str(r.flag).hex_to_int(), r.comes_back == "every day"])
	var rooms: Array = _of.keys()
	if args.size() > 1 and "-" in args[1]:
		rooms = rooms.slice(int(args[1].get_slice("-", 0)), int(args[1].get_slice("-", 1)))
	elif args.size() > 1:
		rooms = Array(args.slice(1))
	for room: String in rooms:
		await _all_of(room)
	print("%d rooms" % rooms.size())
	print(preload("res://port/verdict.gd").line("finds_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## Kicks once at what has this number, each time from another place: a kick that meets somebody first is used up. false = there is no place to do it from.
func _kick_it(n: int, trial := 0) -> bool:
	passed = trial * 5
	if await _kick_at(["", n]):
		if trial == 0:
			_near = field.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor and o.id != 1 and o.room == field.people.room and o.actor.at.distance_to(field.jack.at) < 150).map(func(o: PortPeople.One) -> int: return o.id)
		return true
	passed = 0
	if trial > 0 and await _kick_at(["", n]):
		return true
	return await _from_anywhere(n)


## Between furniture the usual places are missing: any open ground from which the object is 55 cm ahead will do (Kick_Floor).
func _from_anywhere(n: int) -> bool:
	for p: Dictionary in field.ground.pieces:
		for t: PackedFloat32Array in p.tri if p.layer == 1 else []:
			var middle := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			if not on_event(n).call(middle):
				continue
			for i in 41 * 41:
				var at := middle + Vector3(i % 41 - 20, 0, i / 41 - 20) * 8
				field.ground.under(at)
				if not field.ground._open() or absf(field.ground.y - middle.y) > 45 or on_event(n).call(at):
					continue
				field.ground.under(at)
				at.y = field.ground.y
				for k in 48:
					var way := k * TAU / 48
					if on_event(n).call(at + Vector3(sin(way), 0, cos(way)) * 55):
						field.jack.enter(field.ground, at, way)
						field.jack.wish_heading = way
						print("   %d is kicked from %s" % [n, Vector3i(at)])
						await play(5)
						field._kick = true
						await play(300)
						return true
	return false


## How much of each of these he has.
func _all_he_has(these: Array) -> Array:
	return these.map(func(x: Array) -> int: return _has(x[0]))


## What came is one of the lines of the list, and nothing of the others.
func _fits(these: Array, had: Array, now: Array) -> bool:
	var came := 0
	for i in these.size():
		if now[i] != had[i]:
			came += 1
			if now[i] - had[i] != these[i][1]:
				return false
	return came == 1


## The finds of one room, then the same again after he has gone out and in, and after a day.
func _all_of(room: String) -> void:
	if not await open(room, 1, [], 12.0, 0):
		return
	await play(400, at_leisure)
	var got := {}
	for n: int in _of[room]:
		var these: Array = _of[room][n]
		var had := _all_he_has(these)
		if got.values().any(func(t: Array) -> bool: return t[0][2] == these[0][2]):      # two objects of one room can share a find (9a): the second has nothing left
			await _kick_it(n)
			tell("%s:%d shares its flag with one that is empty" % [room, n], _all_he_has(these), had)
			continue
		var kicks := 0
		var there := true
		while kicks < KICKS and _all_he_has(these) == had:
			there = await _kick_it(n, kicks)
			if not there:
				break
			kicks += 1
		var now := _all_he_has(these)
		var good := there and _fits(these, had, now) and field.room.id == room
		_cases += 1
		wrong += int(not good)
		print("%s  %s:%d: %s after %d kicks%s, %s%s" % ["right" if good else "WRONG", room, n, range(these.size()).map(func(i: int) -> String: return "%d of %d" % [now[i] - had[i], these[i][0]]), kicks, " (first beside %s)" % [_near] if kicks > 1 else "",
				"flag %d" % field.state.flags[these[0][2]], "" if good else ", should be one of %s; a place to kick from: %s; in %s" % [these, there, field.room.id]])
		if good:
			got[n] = these
			await _kick_it(n)
			if _all_he_has(these) != now:
				tell("%s:%d once more" % [room, n], _all_he_has(these), now)
	if not got:
		return
	field.enter(room, 1)
	await play(400, at_leisure)
	await _again_at(room, got, "after he has been out", false)
	if got.values().any(func(t: Array) -> bool: return t[0][3]):
		field.state.clock += PortState.DAY
		field.people.days.wake(0x0c00, 1)
		field.enter(room, 1)
		await play(600, at_leisure)
		await _again_at(room, got, "after a day", true)


## Kicks all of them again: those of every day have to give something after a night, the others never.
func _again_at(room: String, got: Dictionary, when: String, day: bool) -> void:
	var bad := []
	for n: int in got:
		var had := _all_he_has(got[n])
		for i in KICKS if day and got[n][0][3] else 1:
			await _kick_it(n, i)
			if _all_he_has(got[n]) != had:
				break
		if (_all_he_has(got[n]) != had) != (day and got[n][0][3]):
			bad.append(n)
			print("   %d: flag %d, he is in %s at %s, beside %s, day %d %s" % [n, field.state.flag(got[n][0][2], 1), field.room.id, Vector3i(field.jack.at), _near, field.state.clock / PortState.DAY, field.state.hour_text()])
	tell("%s %s: not as it should be" % [room, when], bad, [])
