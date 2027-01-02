extends "res://port/special_check.gd"
## Floors that rise and sink, when the room is made anew under him: at midnight, by an order of a script for another hour, by a saved game, by a fight (docs/_phys.md, 763).
## Afterwards he has to stand on a floor and get away with the stick. midnight_floor_check.gd -- [parts, separated by commas, [ROOM or ROOM:CAP ..]]
## Parts: night (each mushroom cap of 123 to 126, three heights, five places on it), saved, fought (the same caps), elsewhere (he wakes in another room), floors (every floor of all rooms that can move),
## rides (the lifts of the Dwarf Tunnel, sand floors and ladders of 18a, 24d, 2f9).

const AWAY := 250.0                # cm he has to get from where he stands
const FOE := 1020                  # whoever is fought
const HOW_FAR := [0.25, 0.6, 1.0]  # of the way down (or up), when it happens
const SIDES := [Vector2.ZERO, Vector2(0.6, 0), Vector2(-0.6, 0), Vector2(0, 0.6), Vector2(0, -0.6)]      # places on the cap, parts of half its width

var _only: PackedStringArray = []  # rooms that are looked at; none = all


## Parts and rooms as they were asked for.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	_only = args.slice(1)
	no_creatures = true
	for part in (args[0].split(",") if args else PackedStringArray(["night", "saved", "fought", "elsewhere"])):
		if preload("res://port/verdict.gd").missing(self, part):
			wrong += 1
			continue
		await call("_" + part)
	print(preload("res://port/verdict.gd").line("midnight_floor_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## How far he gets from here with the stick, cm; INF = out of the room. -1 = there is no floor under him.
## Again and again for half a minute he looks for a way over the floor as it is just then: some caps go up and down without end and can be left only at one end, for a second.
func _gets_away() -> float:
	var id := field.room.id
	var at := field.jack.at
	field.ground.under(at)
	if field.ground.word < 0 or absf(field.ground.y - at.y) > 60:
		return -1.0
	var there := func(p: Vector3) -> bool: return Vector2(p.x - at.x, p.z - at.z).length() > AWAY
	for i in 120:
		if await _walk_once(there, 900) or field.room.id != id:
			break
		await play(15)
	return Vector2(field.jack.at.x - at.x, field.jack.at.z - at.z).length() if field.room.id == id else INF


## Puts him on the cap and lets it carry him until it has come so far of its way. Returns whether it did, with him on it.
func _ride(c: Array, side: Vector2, part: float) -> bool:
	await open(c[0], 1)
	await play(300, at_leisure)
	var cap := _cap(c[1])
	var middle := Vector3((cap.box[0] + cap.box[3]) / 2, 0, (cap.box[2] + cap.box[5]) / 2)
	var rests := _height(cap)
	var start: Vector3 = c[4] if c[3] else _beside(middle, rests)
	field.jack.enter(field.ground, start, 0)
	await play(2)
	if not await walk(on_event(c[2])):
		return false
	var low := rests                                     # where it turns
	if not await play(700, func() -> bool: return absf(_height(cap) - rests) > 40):
		return false
	var whole := 0.0                                     # of its way, from the first ride of this cap
	var key := "%s %d" % [c[0], c[1]]
	if not _ways_of.has(key):
		for i in 700:
			low = _height(cap)
			await play(3)
			if absf(_height(cap) - low) < 0.01:
				_ways_of[key] = absf(low - rests)
				return await _ride(c, side, part)
		tell("%s cap movement settled" % key, false, true)
		return false
	whole = _ways_of[key]
	if not await play(700, func() -> bool: return absf(_height(cap) - rests) >= whole * part - 1):
		return false
	var spot := middle + Vector3(side.x * (cap.box[3] - cap.box[0]) / 2, 0, side.y * (cap.box[5] - cap.box[2]) / 2)
	spot.y = field.jack.at.y
	field.jack.enter(field.ground, spot, 0)
	await play(1)
	field.ground.under(field.jack.at)
	return field.ground.piece >= 0 and field.ground.pieces[field.ground.piece].number == c[1]

var _ways_of := {}                 # "room cap" -> how far it goes, cm


## Goes through all caps, heights and places; `what` lets it happen and says whether it did.
func _each(name_: String, sides: Array, what: Callable) -> void:
	for c: Array in CAPS:
		if _only and not c[0] in _only and not "%s:%d" % [c[0], c[1]] in _only:
			continue
		for part: float in HOW_FAR:
			for side: Vector2 in sides:
				var text := "%s: %s cap %d, %.0f%% of its way, %s" % [name_, c[0], c[1], part * 100, side]
				if not await _ride(c, side, part):
					print("       %s: he does not stand on it there" % text)
					continue
				var before := field.jack.at
				var did: bool = await what.call()
				var after := field.jack.at
				var room := field.room.id
				var far := await _gets_away()
				tell("%s; from %s to %s, gets %.0f cm away" % [text, before.snappedf(1), after.snappedf(1), far], [did, room, far >= AWAY], [true, c[0], true])


## Midnight while he is awake: the clock runs up to it.
func _midnight() -> bool:
	var day: int = field.state.clock / PortState.DAY
	field.state.clock = day * PortState.DAY + PortState.LATEST - 5      # there it is held, and the night begins
	if not await play(400, func() -> bool: return field.state.clock / PortState.DAY > day and not field.people.days.night):
		return false
	return await play(400, at_leisure)


## Eight in the morning by the order of a script, without the picture of the night.
func _morning() -> bool:
	var day: int = field.state.clock / PortState.DAY
	field.people.days.wake(8 << 8, 0)
	if not await play(400, func() -> bool: return field.state.clock / PortState.DAY > day and not field.people.days.night):
		return false
	return await play(400, at_leisure)


## Both ways a day can change.
func _night() -> void:
	await _each("midnight", SIDES, _midnight)
	await _each("another hour", SIDES.slice(0, 2), _morning)


## Saved where he stands and loaded into a new game.
func _saved() -> void:
	await _each("saved", SIDES, func() -> bool:
		var may := field.may_open_menu()
		var d: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(field)))
		var id := field.room.id
		field.queue_free()
		await process_frame
		field = PortField.new()
		root.add_child(field)
		field.set_physics_process(false)
		field.saved = d
		return field.start(data, Mods.new(data.path_join("../mods"), false), id, 1) and may and await play(300, at_leisure))


## A fight begins there and is won.
func _fought() -> void:
	await _each("fight", SIDES.slice(0, 3), func() -> bool:
		field.fights = true
		var days := field.people.days
		days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
		days.against(FOE, 0, PackedInt64Array([160, 20, 1]))
		days.fighting = true
		if not await play(400, func() -> bool: return field.fight != null):
			return false
		await play(60)
		field._leave_fight()
		field._between(PortFightEnd.WON | 12)
		return await play(1500, at_leisure))


## Where the night is spent elsewhere he comes by the noted way into the other room, whatever the cap would have noted.
func _elsewhere() -> void:
	for how in 2:
		if not await _ride(CAPS[0], Vector2.ZERO, 1.0):
			tell("he rides cap 3 of 123", false, true)
			return
		var p := field.people
		p.led.room = 0x148                               # as a script of the night does it (command 1c, or his plan)
		p.way_in = 1
		var woke := await _morning() if how else await _midnight()
		tell("wake transition finished", woke, true)
		var spot := field.ground.entry(1)
		tell("he wakes in another room by its way 1 (%s)" % ["midnight", "another hour"][how], [field.room.id, field.jack.at.distance_to(spot[0]) < 30 if spot else false], ["148", true])


## Every floor of every room that can move, open to him: put on it, 0, 2 and 6 seconds later midnight. Only told where he could get away before and cannot afterwards.
func _floors() -> void:
	var tried := 0
	var rooms: Array = Array(DirAccess.get_files_at(data.path_join("scripts/rooms"))).map(func(n: String) -> String: return n.get_basename())
	for id: String in rooms:
		if _only and not id in _only or not DirAccess.dir_exists_absolute(data.path_join("rooms/" + id)) or not await open(id, 1, [], 12.0, 5):
			continue
		var numbers := {}
		for q: Dictionary in field.ground.pieces:
			if q.layer == 0 and q.has("node"):
				numbers[q.number] = true
		for n: int in numbers:
			var told := []
			for wait_: int in [0, 120, 360]:
				await open(id, 1)
				await play(300, at_leisure)
				var spot := _on(n)
				if spot == Vector3.INF:
					told.append("closed to him")
					break
				field.jack.enter(field.ground, spot, 0)
				await play(1 + wait_)
				if field.room.id != id:
					told.append("leads out")
					break
				if field.state.flags[0] or field.state.flags[0x63] or field.state.clock_stands:
					told.append("the clock stands")
					continue
				var before := field.jack.at
				var did := await _midnight()
				if not did or field.room.id != id:
					told.append("no midnight (%s)" % field.room.id)
					continue
				var far := await _gets_away()
				tried += 1
				told.append("%.0f down, %s" % [field.jack.at.y - spot.y, "away" if far > AWAY else "%.0f cm" % far])
				if far > AWAY:
					_cases += 1
				else:                              # could he have, without the midnight?
					await open(id, 1)
					await play(300, at_leisure)
					field.jack.enter(field.ground, spot, 0)
					await play(1 + wait_)
					if await _gets_away() <= AWAY:
						_cases += 1
						told[-1] += " (as without midnight)"
						continue
					tell("%s floor %d after %d rounds, %s: gets away after midnight" % [id, n, wait_, before.snappedf(1)], false, true)
			print("       %s floor %d: %s" % [id, n, "; ".join(told)])
	print("%d times midnight" % tried)


## Midnight beside what else lifts, lowers or throws him: the lifts of the Dwarf Tunnel at both ends, sand floors and ladders of 18a, the bridge of 24d, the rock of 2f9.
## The clock comes to 23:59 in the middle of it. Where the script has him the night waits until he is free; the lifts stop the clock, so there it comes with the first free round.
func _rides() -> void:
	for id: String in ["1be", "1c0", "1c1", "1c3", "1cb"]:
		if _only and not id in _only or not await open(id, 1):
			continue
		for i in 2:
			await play(400, at_leisure)
			var door := 3 if absf(field.ground.entry(3)[0].y - field.jack.at.y) < absf(field.ground.entry(4)[0].y - field.jack.at.y) else 4
			var from := field.jack.at.y
			await walk(in_door(door))
			await play(600, func() -> bool: return field.state.clock_stands)
			var rides := await play(2400, func() -> bool: return not (field.state.clock_stands or field.state.flags[0] or field.state.flags[0x63]))
			var high := field.jack.at.y
			await _tell_night("%s lift from door %d" % [id, door], rides and absf(high - from) > 300)
			await open(id, 3 if door == 4 else 4)
	for n: int in SAND if not _only or "18a" in _only else {}:
		for wait_: int in [40, 0]:                       # it is just sinking; he falls already
			await open("18a", 1)
			await play(400, at_leisure)
			_put_on(n, 0)
			await play(5)
			var falls := false
			for i in 400:
				_put_on(n + 1, 0)
				await play(1)
				falls = field.state.flags[0] != 0
				if falls or wait_ and i == wait_:
					break
			await _tell_night("18a sand %d, %s" % [n, "sinking" if wait_ else "falling"], falls or wait_ > 0)
	for n: int in LADDERS if not _only or "18a" in _only else {}:
		await open("18a", 1)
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
		await _tell_night("18a ladder %d" % n, on)
	if not _only or "24d" in _only:
		await open("24d", 1)
		await play(300, at_leisure)
		_put_on(100, 0)
		await play(200)
		await _tell_night("24d bridge", field.state.flags[0] != 0)
	if not _only or "2f9" in _only:
		await open("2f9", 1, [0x1f2, 0x1f3, 0x1f4, 0x1f5, 0x1fc, 0x63c])
		await play(300, at_leisure)
		_put_on(100, 0)
		await play(100)
		field.state.clock = field.state.clock / PortState.DAY * PortState.DAY + PortState.LATEST - 5
		await answer(3)
		await _tell_night("2f9 rock", true)


## The clock comes to the night now; when he is up again he must stand and get away.
func _tell_night(text: String, began: bool) -> void:
	var id := field.room.id
	var day: int = field.state.clock / PortState.DAY
	if field.state.second() < PortState.LATEST - 60:
		field.state.clock = day * PortState.DAY + PortState.LATEST - 5
	var did := await play(4000, func() -> bool: return field.state.clock / PortState.DAY > day and not field.people.days.night) and await play(600, at_leisure)
	var at := field.jack.at.round()
	var woke_in := field.room.id  # Walking away can itself cross a doorway.
	var far := await _gets_away()
	tell("%s: he wakes at %s, gets %.0f cm away" % [text, at, far], [began, did, woke_in, far > AWAY], [true, true, id, true])


## A place on this piece of floor that is open to him, nearest its middle; INF = none.
func _on(number: int) -> Vector3:
	for q: Dictionary in field.ground.pieces:
		if q.layer != 0 or q.number != number:
			continue
		var middle := Vector3((q.box[0] + q.box[3]) / 2, _height(q), (q.box[2] + q.box[5]) / 2)
		for ring in 8:
			for k in 12:
				var p := middle + Vector3(sin(k * TAU / 12) * (q.box[3] - q.box[0]), 0, cos(k * TAU / 12) * (q.box[5] - q.box[2])) * ring / 16.0
				field.ground.under(p)
				if field.ground._open() and field.ground.piece >= 0 and field.ground.pieces[field.ground.piece].number == number:
					return Vector3(p.x, field.ground.y, p.z)
	return Vector3.INF
