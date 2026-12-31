extends "res://port/rooms_check.gd"
## Every door of the game is gone through once in a new game at noon, and what is behind it is judged: the room and the place its record in walk.json names (tools/export_walk.py), ground under him,
## free within 20 seconds, and room to walk. A door that refuses him, talks or begins a scene is told and not judged; one without a script has to lead on.
## For those a line WHY names the script and every question in it with the answer it gets now (kind, both words as on the disc), so that a reader can judge them.
## godot --headless -s port/behind_doors_check.gd [-- FROM-TO | ROOM ..]      places in the list of rooms with doors; 10 rooms with 28 doors took about 4 minutes on a busy computer.

const TRIES := 420                 # rounds at a door
const HANDLE := 20                 # rounds after which a door's script has done more than ask
const LONG := 3000                 # rounds a script may take that has begun
const FREE := 1200                 # rounds until the player has to have him behind it
const BESIDE := 60.0               # cm he may stand from the place of the way in
const STEPS := 60.0                # cm he has to be able to go in one of eight directions

const CARRIED := {"8f:1": Vector2(2785, 3954)}      # way in -> where the room's own script puts him at once, 121 cm further into the lift (script 100 of 8f, command 30)
const HIDDEN := ["254:2", "311:3"]  # behind something that has to be moved away first: a kick at the pad opens the hidden door
## Doors to places that stay shut until these flags are on, by script 0 of the room behind. Nobody comes from this side before: every other way in hangs on the same flags.
const OPENED_BY := {"1c7:2": [0x324], "2f4:1": [0x1f2, 0x1f3, 0x1f4, 0x1f5]}

var _count := {}                   # what came of a door -> which ones
var _anew := true                  # the next door wants a new game
var _slowest := 0                  # msec for one door
var _tried := 0                    # tried so far
var _noon := 0                     # the clock before each door


## The rooms that were asked for.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	no_creatures = true                                  # one that comes by would begin a fight
	var rooms := []
	for id in DirAccess.get_directories_at(data.path_join("rooms")):
		if _doors_of(id):
			rooms.append(id)
	rooms.sort_custom(func(a: String, b: String) -> bool: return a.hex_to_int() < b.hex_to_int())
	var args := Array(OS.get_cmdline_user_args())
	if args and "-" in args[0]:
		rooms = rooms.slice(int(args[0].get_slice("-", 0)), int(args[0].get_slice("-", 1)))
	elif args:
		rooms = args
	for id: String in rooms:
		var numbers := {}
		for d: Array in _doors_of(id):
			numbers[int(d[0])] = true
		for n: int in numbers:
			var since := Time.get_ticks_msec()
			await _one(id, n)
			_slowest = maxi(_slowest, Time.get_ticks_msec() - since)
			_tried += 1
	for how: String in _count:
		print("%4d %s: %s" % [_count[how].size(), how, " ".join(_count[how].slice(0, 40))])
	print("%d rooms, the slowest door took %d ms" % [rooms.size(), _slowest])
	print(preload("res://port/verdict.gd").line("behind_doors_check", _tried, wrong, "doors"))
	OS.kill(OS.get_process_id())


## The records of a room's doors.
func _doors_of(id: String) -> Array:
	var path := data.path_join("rooms/%s/walk.json" % id)
	return JSON.parse_string(FileAccess.get_file_as_string(path)).get("doors", []) if FileAccess.file_exists(path) else []


## Notes what came of one door.
func _note(how: String, door: String) -> void:
	_count.get_or_add(how, []).append(door)


## A fault, told at once.
func _fault(how: String, door: String, more: String) -> void:
	wrong += 1
	_note(how, door)
	print("WRONG  %s %s: %s" % [door, how, more])


## One door: up to it, through it, and what is behind.
func _one(id: String, n: int) -> void:
	var door := "%s:%d" % [id, n]
	if _anew or field.people.message.up or field.state.flags[0]:      # a talk or a scene is left with the whole game
		if not await open(id, 1, [], 12.0, 0):
			return
		_anew = false
	else:
		field.state.clock = _noon
		field.enter(id, 1)
	_noon = field.state.clock
	if not await _leisure() or field.room.id != id:
		_note("not free before it", door)
		return
	var at := field.ground.at_door(n)
	if not at.is_finite():
		_note("only a line on the floor, or shut off", door)
		return
	var d := field.door_now(n)
	if not d:
		_note("no record holds now", door)
		return
	var outward: float = field.ground.entry(n)[1] + PI if field.ground.entry(n) else 0.0
	field.jack.enter(field.ground, at, outward)
	field.jack.wish_heading = outward
	field._left_door = true                              # as if he had walked up to it
	for flag: int in OPENED_BY.get(door, []):
		field.state.flags[flag] = 1
	_anew = _anew or OPENED_BY.has(door)                 # the next door has the game without them
	var before := field.room                             # some doors lead to the same room
	var how := ""
	var ran := 0                                          # rounds its script has run: one that asks for the button ends at once
	var taken := _taken(int(d[1])) if int(d[1]) else 0
	for i in FREE:                                       # somebody comes out or goes in: until he is through the door is not free
		if not taken or not field.state.flags[taken] or field.room != before:
			break
		await play(1)
	var i := -1
	while i < TRIES or i < LONG and int(d[1]) and field.people.scripts.running(3, int(d[1])):
		i += 1
		if i % 20 == 19 and int(d[1]) and i < 240 and not field._busy and not field._led and not field.people.leaving:      # scripts ask which way he looks
			field.jack.heading = outward + (i / 20) * TAU / 8
			field.jack.wish_heading = field.jack.heading
			field.press_talk()
		await play(1)
		if field.room != before:
			how = "through"
			break
		var runs := int(d[1]) and field.people.scripts.running(3, int(d[1])) != null
		ran += int(runs)
		if field.people.message.up:
			how = "refused with words, or asked"
		elif field.people.scripts.running(1, -1):
			how = "a scene"
		elif ran > HANDLE and not runs and not field._busy and not field.people.leaving and not field.state.flags[0]:
			how = "locked, he tries it and stays" if d[2] else "its script ran, no room is behind it"
		if how:
			break
	if how != "through":
		_anew = true
		if how or int(d[1]) or not d[2]:
			_note(how if how else "nothing came of its script" if int(d[1]) else "leads nowhere", door)
			_why(door, how, int(d[1]))
		else:
			if door in HIDDEN:
				_note("hidden until something is moved", door)
			else:
				_fault("does not lead on", door, "to %s" % d[2])
		return
	_behind(door, d)
	if not await _leisure():
		_anew = true
		_fault("not free behind it", door, "in %s, flags %d %d, led %s, dark %.1f" % [field.room.id, field.state.flags[0], field.state.flags[0x63], field._led, field.people.dark])
		return
	var far := await _walks()
	if far < STEPS:
		_fault("cannot walk behind it", door, "%.0f cm in %s at %s" % [far, field.room.id, field.jack.at.round()])


## The flag that says somebody is using the door: its script ends at once while it is on. 0 = it asks for none.
func _taken(number: int) -> int:
	var words: Array = field.people.words_of(3, number, 1)
	for pc in range(3, mini(words.size() - 2, 40)):       # the command "end if flag N == 1"
		if int(words[pc]) & 0xffffff == 0x010205 and int(words[pc + 1]) in range(1, 0x40) and int(words[pc + 2]) == 1:
			return int(words[pc + 1])
	return 0


## What a door's script asks, and the answers now; for a scene also which scripts of scenes run.
func _why(door: String, how: String, number: int) -> void:
	var scripts := field.people.scripts
	var words: Array = field.people.words_of(3, number, 1)
	var said := PackedStringArray()
	if words:
		var run := PortScripts.open(words, 3, number, 1)
		var pc := 3
		while pc < words.size():
			var w := int(words[pc])
			var op := w & 255
			var n := w >> 8 & 255 if op < 0xf0 else 0
			var a := words.slice(pc + 1, pc + 1 + n)
			var kind := int(a[0]) >> 24 & 255 if op in [1, 2, 4, 0xb] and a.size() > 2 else w >> 16 & 255 if op == 5 and a.size() > 1 else 0
			if kind:
				var k := 0 if op == 5 else 1
				said.append("%x %x %x %s" % [kind, int(a[k]), int(a[k + 1]), "yes" if scripts.holds(kind, int(a[k]), int(a[k + 1]), run) else "no"])
			pc += 1 + n
	var scenes := scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.kind == 1).map(func(r: PortScripts.Run) -> int: return r.number)
	print("WHY %s | %s | script %d of %d words | scenes %s | %s" % [door, how if how else "nothing", number, words.size(), scenes, "; ".join(said)])


## The first round behind it: which room, which place, and is there ground?
func _behind(door: String, d: Array) -> void:
	if not d[2]:
		_note("its script leads to a room the record does not name", door)
		return
	if field.room.id != d[2]:
		if int(d[1]):
			_note("its script leads elsewhere", door)
		else:
			_fault("another room", door, "%s, should be %s" % [field.room.id, d[2]])
		return
	var spot := field.ground.entry(int(d[3]))
	if not spot:                       # the disc has some that lead to a place the room does not have; then it is the middle (1420, 1421)
		if field.ground.word < 0 or field.ground.word & 0x80:
			_fault("no floor behind it", door, "%s has no place %d, he is at %s" % [d[2], d[3], field.jack.at])
		_note("its place is not there, on the disc either", door)
		return
	var at := field.jack.at
	var beside := Vector2(at.x, at.z).distance_to(CARRIED.get("%s:%d" % [d[2], int(d[3])], Vector2(spot[0].x, spot[0].z)))
	if beside > BESIDE:
		_fault("beside the way in", door, "%.0f cm from place %d of %s" % [beside, d[3], d[2]])
		return
	field.ground.under(at)
	if field.ground.word < 0 or absf(field.ground.y - at.y) > 60:
		_fault("no ground behind it", door, "%s at %s, ground at %.0f" % [d[2], at.round(), field.ground.y])
		return
	_note("led to its room and place, on ground", door)


## Until the player has him; words are read on the way. false = he does not get him.
func _leisure() -> bool:
	for i in FREE:
		if at_leisure() and not field.state.flags[0]:
			return true
		if field.people.message.up and i % 6 == 0:
			field.press_talk()
		await play(1)
	return false


## How far the stick takes him, cm: the first of eight directions in which it is enough, else the farthest. Another room counts as far.
func _walks() -> float:
	var id := field.room.id
	var from := field.jack.at
	var far := 0.0
	for k in 8:
		for i in 50:
			push(k * TAU / 8)
			await play(1)
			far = maxf(far, Vector2(field.jack.at.x - from.x, field.jack.at.z - from.z).length())
			if far >= STEPS or field.room.id != id:
				field.hand = Vector2.ZERO
				return INF if field.room.id != id else far
	field.hand = Vector2.ZERO
	return far
