extends SceneTree
## Goes through every room at three hours of the day and lets its own scripts run: those that begin with the room, and at noon every script of its floor, one after another:
##   -s port/room_check.gd -- RESULTS SECONDS [ROOM,..]
## RESULTS gets a line for each room and hour; what stands there is not done again. tools/sweep_report.py reads it.

const HOURS := [12, 7, 21]  # noon first: only then the scripts of the floor are run
const LIVES := 90                  # rounds the room is left alone
const LONGEST := 4000              # rounds for a script of the floor: some walk him through the whole room, and here he begins at its door
const EVENTS := 99                 # the scripts below this number belong to the floor

var field: PortField  # the game that runs
var was := {}  # the state every room begins with


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## What is not in RESULTS yet, until the time is over.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or not args[1].is_valid_int() or int(args[1]) < 0:
		printerr("Usage: room_check.gd -- RESULTS SECONDS [ROOM,..]")
		quit(1)
		return
	var until := Time.get_ticks_msec() + int(args[1]) * 1000
	var done := {}
	var needs_separator := false
	if FileAccess.file_exists(args[0]):
		var previous := FileAccess.get_file_as_string(args[0])
		for line in previous.split("\n", false):
			var row := JSON.new()
			if row.parse(line) != OK or not row.data is Dictionary or not row.data.get("scene") is String:
				printerr("Invalid room result in ", args[0], ". Existing results left intact.")
				quit(1)
				return
			done[row.data.scene] = true
		if not previous.is_empty() and not previous.ends_with("\n"):
			needs_separator = true
	var rooms: Array = args[2].split(",") if args.size() > 2 else Array(DirAccess.get_directories_at(data.path_join("rooms")))
	rooms = rooms.filter(func(r: String) -> bool: return FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % r)) and FileAccess.file_exists(data.path_join("scripts/rooms/%s.json" % r)))
	await process_frame
	Room.bare = true
	PortActor.blind = true
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		quit(1)
		return
	field.people.message.sound = null
	field.hand_out()
	for p: Dictionary in field.state.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			was[p.name] = _copy(field.state.get(p.name))
	var out := FileAccess.open(args[0], FileAccess.READ_WRITE if FileAccess.file_exists(args[0]) else FileAccess.WRITE)
	if not out:
		printerr("Cannot open room results: ", args[0])
		quit(1)
		return
	out.seek_end()
	if needs_separator:
		out.store_string("\n")
	var many := 0
	var left := 0
	for hour: int in HOURS:
		for r: String in rooms:
			var x := "%s:%d" % [r, hour]
			if done.has(x):
				continue
			if Time.get_ticks_msec() > until:
				left += 1
				continue
			print("@ ", x)
			out.store_line(JSON.stringify(_visit(r, hour)))
			out.flush()
			if out.get_error() != OK:
				printerr("Cannot save room results: ", args[0])
				quit(1)
				return
			many += 1
			await process_frame
	print("%d played, %d left" % [many, left])
	OS.kill(OS.get_process_id())


## Lists are copied, or the rooms would change them for each other.
static func _copy(v: Variant) -> Variant:
	return v.duplicate(true) if v is Dictionary or v is Array else v.duplicate() if v is PackedInt32Array or v is PackedByteArray else v


## The state from the beginning, in this room at this hour, with nothing left of the last.
func _fresh(room: String, hour: int) -> void:
	var people := field.people
	people.scripts.runs.clear()
	people.days.fighting = false
	people.days.night = 0
	people.days.back = -1
	people.message.close()
	people._windows.clear()
	people.scene_over()
	people.fade(0, 0)
	people.dark = 0
	people.leaving = false
	people.to_title = false
	for k: String in was:
		field.state.set(k, _copy(was[k]))
	field.state.clock = hour * PortState.HOUR
	field.enter(room, 1)


## One round, with the button now and then, and the kick after five seconds.
func _round(i: int) -> void:
	if i % 12 == 0:
		field._talk = true
		if i > 300:
			field._kick = true
	field._physics_process(1 / 60.0)


## One room at one hour; what is written into RESULTS for it.
func _visit(room: String, hour: int) -> Dictionary:
	var people := field.people
	var began := Time.get_ticks_msec()
	_fresh(room, hour)
	people.lacks.clear()
	people.scripts.unknown.clear()
	for i in LIVES:
		field._physics_process(1 / 60.0)
	var here := people.ones.values().filter(func(o: Variant) -> bool: return o.actor != null).size()
	var at := []
	var played := 0
	if hour == HOURS[0]:
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../data/scripts/rooms/%s.json" % room)))
		for k: String in all:
			var n := int(k)
			if n == 0 or n >= EVENTS:
				continue
			if field.room.id != room or people.days.fighting or people.scene != -1 and people.scripts.running(1, -1) or field.state.flags[0]:
				_fresh(room, hour)
			people.scripts.start(3, n, 1)
			played += 1
			var i := 0
			var end := false
			while i < LONGEST and not end:
				i += 1
				_round(i)
				end = not people.scripts.running(3, n) or field.room.id != room or people.days.fighting or people.scripts.running(1, -1) != null
			if not end:
				for r in people.scripts.runs:
					if r.kind == 3 and r.number == n:
						at.append("%d at %d (%02x) %s" % [n, r.pc, int(r.words[r.pc]) & 255 if r.pc < r.words.size() else 0, r.waits])
				_fresh(room, hour)
			people.message.close()
	var out := {scene = "%s:%d" % [room, hour], end = "hangs" if at else "ends", at = at, rounds = played, people = here, ms = Time.get_ticks_msec() - began, lines = 0, rooms = [], questions = 0, unknown = {}, lacks = people.lacks.duplicate()}
	for k: Variant in people.scripts.unknown:
		out.unknown[k if k is String else "%02x" % k] = people.scripts.unknown[k]
	return out
