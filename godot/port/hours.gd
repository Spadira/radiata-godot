extends "res://port/window_wander.gd"
## One program that is not left for as many hours as a player plays: the restless wanderer goes from one game to the next by the title, the menu and New Game, as a player does, and every ten
## minutes of the game it is written down how much there is of everything. What grows without end is a fault.
##   --headless --fixed-fps 60 -s port/hours.gd -- HOURS SEED FOLDER [say]          with a window: --rendering-driver opengl3 --position 4000,4000 --resolution 640x480
## FOLDER gets numbers.csv (every ten minutes), title.csv (each time the title stands there and nothing else: the clearest comparison) and stores.csv (what each store of the game holds).

const HOUR := 216000               # rounds
const EVERY := 36000               # rounds between two lines
const PART := 9000                 # rounds of one game before the next is begun, at most
const LEAST_FREE := 4 << 30        # bytes of the computer's memory that others need; below it stops
const KINDS := ["rich", "new", "states", "rich", "cards", "saved", "rich", "states", "saved"]       # what is played one after the other
const COLUMNS := "hours,part,kind,static MB,nodes,orphans,objects,resources,video MB,textures MB,buffers MB,tunes and noises that play,buses,ms a round,longest ms,free MB,room"

var part_long := PART              # the same, for who wants other parts
var _hours := 0.0
var _into := ""                    # the folder
var _rounds_before := 0            # of the parts that are over
var _next := EVERY                 # the next line
var _since := 0                    # usec when the last line was written
var _since_rounds := 0
var _longest := 0                  # usec of the longest round since then
var _last := 0                     # usec of the last round
var _part := 0                     # which game this is
var _kind := ""
var _wrong := 0
var _rooms: Array = []             # all rooms there are files of
var counts := {rooms = 0, beds = 0, saves = 0, loads = 0, titles = 0, "new games" = 0}


## One game after the other until the hours are over or the computer has too little memory.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	_hours = float(args[0])
	_into = args[2]
	dice.seed = int(args[1])
	seed(int(args[1]))
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	PortField.silent = true
	PortSave.folder = "user://hours"
	PortSave.cards = data.path_join("hunt/card")
	PortSettings.kept_in = "user://hours_settings.json"
	for folder: String in [_into, PortSave.folder]:
		DirAccess.make_dir_recursive_absolute(folder)
	for file in DirAccess.get_files_at(PortSave.folder):
		DirAccess.remove_absolute(PortSave.folder.path_join(file))
	for room in DirAccess.get_directories_at(data.path_join("rooms")):
		if FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % room)):
			_rooms.append(room)
	for name: String in ["numbers", "title"]:
		_write(name, COLUMNS, true)
	_write("stores", "hours,store,values in it", true)
	watch = PortWindowWatch.of(self)
	physics_frame.connect(_time)
	_since = Time.get_ticks_usec()
	PortTitle.open(root, data, mods)
	while _played() < _hours * HOUR and OS.get_memory_info().free > LEAST_FREE:
		_kind = KINDS[_part % KINDS.size()]
		await _game()
		_part += 1
	_line("numbers")
	print("restless: %s" % [did])
	print("done: %s" % [counts])
	print("pages: %s" % [seen.pages])
	print("hours: %.1f hours of the game in %d parts, %d fights, %d rooms%s; %d WRONG" % [_played() / float(HOUR), _part, seen.fights, seen.rooms.size(), "" if _played() >= _hours * HOUR else ", stopped: little memory left", _wrong])
	OS.kill(OS.get_process_id())


func _missing_fixture(title: PortTitle) -> void:
	print("Skipped %s (no usable fixture), playing a new game instead." % _kind)
	_kind = "new"
	counts["new games"] += 1
	title._new_game()


## Rounds of the whole run.
func _played() -> int:
	return _rounds_before + (p.rounds if p else 0)


## Begins one game from the title, plays it for a while and goes back to the title.
func _game() -> void:
	p = PortByHand.of(self, _part % 3)
	p.says = "say" in OS.get_cmdline_user_args()
	p.dice = dice
	watch.places.clear()                                 # else the tester himself grows
	_tried = {}
	_was = ""
	_left = {}
	_rich = _kind == "rich"
	var title := await _at_title()
	if not title:
		return
	match _kind:
		"rich":
			title._new_game()
			_rich_one(p.field())
		"new":
			title._new_game()
			counts["new games"] += 1
		"saved":
			var place := PortSave.newest()
			if place == PortSave.NONE:
				title._new_game()
			else:
				counts.loads += 1
				title._go_on(PortSave.read(place))
		"cards":
			var all := PortSaveOriginal.files(PortSave.cards) if DirAccess.dir_exists_absolute(PortSave.cards) else PackedStringArray()
			if not all:
				_missing_fixture(title)
			else:
				title._go_on(JSON.parse_string(JSON.stringify(PortSaveOriginal.read(all[_part % all.size()], data))))
		"states":
			var all := Array(DirAccess.get_files_at(data.path_join("hunt"))).filter(func(one: String) -> bool: return one.ends_with(".json")) if DirAccess.dir_exists_absolute(data.path_join("hunt")) else []
			var loaded := false
			for i in (20 if all else 0):                                 # not one from the middle of a scene: nobody can save there
				var d := data.path_join("hunt").path_join(all[dice.randi() % all.size()])
				if (JSON.parse_string(FileAccess.get_file_as_string(d)) as Dictionary).get("playing", []).is_empty():
					title._go_on(JSON.parse_string(JSON.stringify(PortHuntWatch.of_robot(d, data))))
					loaded = true
					break
			if not loaded:
				_missing_fixture(title)
	var ends := 0
	while p.rounds < part_long and p.ends.size() < 2 and _played() < _hours * HOUR:
		PortHuntWatch.bound("part %d, %s" % [_part, p.where()])
		var f := p.field()
		if f and f.may_open_menu() and _chance(12):
			await _deed(f)
		await _one(p.field())
		if p.ends.size() > ends:
			ends = p.ends.size()
			print("  part %d %s: %s" % [_part, _kind, p.ends[-1]])
	p.hands.rest()
	for i in 600:                                        # the menu, from which one goes to the title, opens only when he is free
		if not p.field() or p.field().may_open_menu():
			break
		await p.goes_on()
	PortTurbo.turn(false)
	var f := p.field()
	if f:
		f.to_title()
	_wrong += p.troubles.size() + p.ends.size()
	_rounds_before += p.rounds
	p = null


## The title stands there and nothing else; the numbers of this moment.
func _at_title() -> PortTitle:
	if p.field():                                        # the wanderer has begun a game himself
		p.field().to_title()
	for i in 90:
		await physics_frame
	var found: PortTitle = null
	for c in root.get_children():
		if c is PortTitle and not c.is_queued_for_deletion():
			if found:
				_wrong += 1
				print("WRONG  two titles at once")
				c.queue_free()
			else:
				found = c
	if not found:
		found = PortTitle.open(root, data, mods)
	if found.above:                                      # the question what is missing in the data
		found.above.close(null)
	PortField.silent = true                              # the title sets it anew
	counts.titles += 1
	_line("title")
	return found


## Everything there is, in the first room, and no first scene.
func _rich_one(f: PortField) -> void:
	f.set_meta("pages", true)
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.enter("a3", 1)
	knows_all(f)
	f.state.set_flag(0, 1, 0)


## The wanderer's next thing. His party does not fall in the fights he is given, or most games would end in the first; errors of the engine without pictures are known (docs/_hunt.md).
func _one(f: PortField) -> void:
	if f and _rich and f.fight:
		for o in f.fight.fighters:
			if not o.side and o.values.record["hp"] * 2 < o.values.most_hp():
				o.values.record["hp"] = o.values.most_hp()
	await super(f)
	if DisplayServer.get_name() == "headless":
		p.troubles = PackedStringArray(Array(p.troubles).filter(func(t: String) -> bool: return not "material_storage.cpp" in t))


## What a player does in hours and the wanderer finds too seldom: far rooms, a night, saving, loading out of the running game.
func _deed(f: PortField) -> void:
	match dice.randi() % 8:
		0, 1, 2, 3:
			counts.rooms += 1
			f._through(_rooms[dice.randi() % _rooms.size()], 1)
			await p.round_(80)
		4:
			counts.beds += 1
			f.people.days.wake(dice.randi_range(5, 23) << 8, dice.randi() % 2)
			await p.round_(120)
		5, 6:
			counts.saves += 1
			f.people.note_here()
			var said := PortSave.write(1 + counts.saves % 5, PortSave.take(f))
			if said:
				p.trouble("not saved: %s" % said)
			await p.round_(5)
		7:
			var place := 1 + dice.randi() % 5
			if PortSave.used(place):
				counts.loads += 1
				if not PortSave.go_on(root, PortSave.read(place), data, mods, f):
					p.trouble("not loaded: %d" % place)
				await p.round_(30)


## After every round: how long it was, and a line when it is time.
func _time() -> void:
	var now := Time.get_ticks_usec()
	_longest = maxi(_longest, now - _last) if _last else 0
	_last = now
	if _played() >= _next:
		_next += EVERY
		_line("numbers")
		_stores()


## How much there is of everything, as one line of this file.
func _line(name: String) -> void:
	var of := func(k: Performance.Monitor) -> float: return Performance.get_monitor(k)
	var now := Time.get_ticks_usec()
	var rounds := maxi(_played() - _since_rounds, 1)
	var f := p.field() if p else null
	var ms := (now - _since) / 1000.0 / rounds
	_write(name, "%.2f,%d,%s,%.0f,%d,%d,%d,%d,%.0f,%.0f,%.0f,%d,%d,%.2f,%.0f,%.0f,%s" % [_played() / float(HOUR), _part, _kind, OS.get_static_memory_usage() / 1048576.0, of.call(Performance.OBJECT_NODE_COUNT),
			of.call(Performance.OBJECT_ORPHAN_NODE_COUNT), of.call(Performance.OBJECT_COUNT), of.call(Performance.OBJECT_RESOURCE_COUNT), of.call(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			of.call(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, of.call(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, _sounds(root), AudioServer.bus_count, ms, _longest / 1000.0,
			OS.get_memory_info().free / 1048576.0, f.room.id if f and f.room else "-"])
	if name == "numbers":
		_since = now
		_since_rounds = _played()
		_longest = 0


## How many players of sounds below this node play.
static func _sounds(from: Node) -> int:
	var n := 0
	for c in from.get_children(true):
		n += int((c is AudioStreamPlayer or c is AudioStreamPlayer3D or c is AudioStreamPlayer2D) and c.playing) + _sounds(c)
	return n


## Every static variable of the game that holds other values, with how many, all the way down.
func _stores() -> void:
	for name in DirAccess.get_files_at("res://port") + DirAccess.get_files_at("res://"):
		if name.get_extension() != "gd" or name.ends_with("_check.gd"):
			continue
		var from := load(("res://port/" if FileAccess.file_exists("res://port/" + name) else "res://") + name) as GDScript
		for v: Dictionary in from.get_property_list():
			var x: Variant = from.get(v.name)
			if x is Array or x is Dictionary:
				var n := _values(x)
				if n > 20:
					_write("stores", "%.2f,%s %s,%d" % [_played() / float(HOUR), name, v.name, n])


## How many values a list or dictionary holds, with those in it; objects count as one.
static func _values(x: Variant) -> int:
	var left: Array = [x]
	var n := 0
	while left:
		var one: Variant = left.pop_back()
		n += one.size()
		for e: Variant in (one if one is Array else one.values()):
			if e is Array or e is Dictionary:
				left.append(e)
	return n


## A line at the end of one of the files, or the first of a new one.
func _write(name: String, line: String, anew := false) -> void:
	var path := _into.path_join(name + ".csv")
	var file := FileAccess.open(path, FileAccess.WRITE if anew or not FileAccess.file_exists(path) else FileAccess.READ_WRITE)
	file.seek_end()
	file.store_line(line)
