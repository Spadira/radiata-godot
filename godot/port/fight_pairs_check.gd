extends "res://port/story_check.gd"
## Scenes that order a fight, with one behind it, which the run through the story does not meet:   -s port/fight_pairs_check.gd -- LIST STATE FOLDER SCENE..   (FIGHTS=1)
## STATE is a state of story_check.gd between two scenes. For each SCENE it is loaded, the flags the list names for it are set, and the robot goes where it begins. Then: the fight and the scene
## behind it come, the game does not save by itself in between, and the autosave from before the scene, loaded anew, leads through the same. FOLDER takes the autosaves.

var _wrong := 0  # scenes in which something was not as it must be
var _behind: Array = []  # names of the scenes behind the fight that is tried
var _open := false  # the scene that orders the fight has begun, the one behind it not yet
var _between := 0  # autosaves made in that time
var _tried := ""  # the scene that is tried
var _fought_once := false  # a fight has run


## Tries one scene after the other.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var ways := {}
	var behind := {}
	var file := FileAccess.open(args[0], FileAccess.READ)
	var top := file.get_csv_line()
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() != top.size() or row[2] != "scene":
			continue
		ways["%s.%s" % [row[0], row[1]]] = row[5].get_slice(" | ", 0)
		for way: String in row[5].split(" | "):
			if way.begins_with("after the fight ordered in "):
				(behind.get_or_add(way.trim_prefix("after the fight ordered in ").get_slice(" ", 0), []) as Array).append("%s.%s" % [row[0], row[1]])
	_saves = args[2]
	DirAccess.make_dir_recursive_absolute(_saves)
	PortSave.folder = _saves
	PortAuto.on = true
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	_quiet()
	for name: String in args.slice(3):
		began = Time.get_ticks_msec()
		time = 120000
		_load(args[1])
		await process_frame
		_flags(ways[name])
		field.enter("a3" if field.room.id == "1f5" else "1f5", 1)      # a room before it: there the game saves by itself
		_rounds(120)
		var at := await _through(name, ways[name], behind[name])
		if at <= 0:
			_wrong += 1
			print("WRONG  %s: %s" % [name, "the scene behind the fight does not come" if at < 0 else "it is not saved before the scene"])
			continue
		var old := field
		began = Time.get_ticks_msec()
		field = PortSave.go_on(root, PortSave.read_file(_saves.path_join("%04d.json" % at)), old.data, old.mods, old)
		_quiet()
		await process_frame
		var again := await _through(name, ways[name], behind[name])
		_wrong += int(again < 0)
		print("%s  %s: fight, then %s, no autosave in between; %s out of the autosave before it (%s)" % ["WRONG" if again < 0 else "right", name, behind[name], "NOT" if again < 0 else "the same", at])
	print(preload("res://port/verdict.gd").line("fight_pairs_check", args.slice(3).size(), _wrong, "fights"))
	OS.kill(OS.get_process_id())


## Sets the flags named in a way of the list: "(flag 1fe)" or "(flags 30e-30f = 2)".
func _flags(way: String) -> void:
	if "(flags " in way:
		var which := way.get_slice("(flags ", 1)
		var first := which.get_slice("-", 0).hex_to_int()
		field.state.set_flag(first, which.get_slice("-", 1).get_slice(" ", 0).hex_to_int() - first, int(which.get_slice(" = ", 1)))
	else:
		field.state.set_flag(way.get_slice("(flag ", 1).get_slice(")", 0).hex_to_int(), 0, 1)


## Goes to the scene and through its fight to one of those behind it. The number of the last autosave before the scene, 0 = there was none, -1 = the scene, the fight or the one behind it
## did not come, or the game saved by itself on the way there.
func _through(name: String, way: String, behind: Array) -> int:
	_behind = behind
	_between = 0
	_open = false
	_tried = name
	_fought_once = false
	if not _rounds(120):                                 # else it begins by itself
		await _do(way, name)
	var run := field.people.scripts.running(1, -1)
	var before := _saved                                 # none was made since the scene began: it holds the player
	if not run or "%d.%d" % [field.people.scene, run.number] != name:
		print("   %s does not begin; there is %s" % [name, "%d.%d" % [field.people.scene, run.number] if run else "nothing"])
		return -1
	done.clear()
	await _play()
	var came := behind.any(func(x: String) -> bool: return done.has(x))
	print("   %s: played %s, a fight %s, %d autosaves in between, %d until all was over" % [name, done.keys(), _fought_once, _between, _saved - before])
	return before if came and _fought_once and _between == 0 else -1


## Also sees whether a fight runs.
func _step() -> void:
	super()
	_fought_once = _fought_once or field.fight != null


## Also counts the autosaves between the scene that orders the fight and the one behind it.
func _note(what: String) -> void:
	super(what)
	if what.begins_with("save"):
		_between += int(_open)
	else:
		var name := what.get_slice(" ", 1)
		_open = name == _tried or _open and not name in _behind
