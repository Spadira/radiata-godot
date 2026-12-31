extends "res://port/story_check.gd"
## Can a player who closed the game anywhere in the story go on?   -s port/story_saves_check.gd -- LIST SECONDS SIDE FOLDER [PART OF PARTS]
## FOLDER holds the autosaves of a run of story_check.gd with SAVES=FOLDER. The last one before every scene is loaded anew, and the robot goes on from it until a scene begins:
## it must be the one that came in the run. FIGHTS=1 as in the run. ONLY=0012,0040 tries those alone, EVERY=1 also those with another one between them and the scene. SECONDS is for each save.

var _wrong := 0  # saves from which another scene or none came
var _tried := 0  # saves that were loaded


## Goes through the list; replaces the run through the story.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var folder := args[3]
	_saves = ""                                          # nothing is written
	side = int(args[2])
	var file := FileAccess.open(args[0], FileAccess.READ)
	var top := file.get_csv_line()
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() == top.size() and row[2] == "scene" and int(row[0]) >= 400 and row[11] == "yes":
			list.append([int(row[0]), int(row[1]), row[5]])
	list.sort_custom(func(a: Array, b: Array) -> bool: return (a[0] < 500) < (b[0] < 500) or (a[0] < 500) == (b[0] < 500) and a < b)
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	_quiet()
	var before := {}
	var saves: Array[String] = []                        # those since the last scene, as the list names them
	var n := 0
	for line in FileAccess.get_file_as_string(folder.path_join("list.txt")).split("\n", false):
		var word := line.get_slice(" ", 1)
		if line.begins_with("save"):
			saves.append(line)
			continue
		if not OS.has_environment("EVERY") and not OS.get_environment("ONLY"):
			saves = saves.slice(-1)
		for place in saves:
			var name := place.get_slice(" ", 1)
			var chosen := OS.get_environment("ONLY").split(",", false)
			n += 1
			if (chosen and name.trim_suffix(".json") in chosen) or (not chosen and (args.size() < 6 or n % int(args[5]) == int(args[4]))):
				await _try(folder.path_join(name), place, word, before.duplicate(), int(args[1]))
		saves.clear()
		before[word] = true
	if not _tried:
		_wrong += 1
		print("WRONG  no save was tried")
	print("story_saves_check: %d WRONG of %d saves" % [_wrong, _tried])
	OS.kill(OS.get_process_id())


## Loads one save and plays on; before: the scenes that had been played by then.
func _try(path: String, place: String, wanted: String, before: Dictionary, seconds: int) -> void:
	_tried += 1
	done = before
	failed.clear()
	slept = 0
	visits = 0
	began = Time.get_ticks_msec()
	time = seconds * 1000
	var old := field
	var d := PortSave.read_file(path)
	field = PortSave.go_on(root, d, old.data, old.mods, old) if d else null
	if not field:
		field = old
		_wrong += 1
		print("WRONG  %s: cannot be loaded" % place)
		return
	_quiet()
	await process_frame
	var came := ""
	for i in 30:                                         # a night or a visit to the guild ends _next() without a scene
		var more := _rounds(60 if i else 300) or await _next()
		var run := field.people.scripts.running(1, -1)
		if run:
			came = "%d.%d" % [field.people.scene, run.number]
		elif field.fight or field.people.days.fighting:
			var known := done.size()
			await _play()                                # to the end of what comes behind the fight
			failed.clear()                                 # beasts on the way held him up
			came = done.keys()[known] if done.size() > known else ""
		elif not more:
			break
		if came or Time.get_ticks_msec() - began > time:
			break
	_wrong += int(came != wanted)
	print("%s  %s: then %s, in the run %s (%.0f s)" % ["right" if came == wanted else "WRONG", place, came if came else "nothing", wanted, (Time.get_ticks_msec() - began) / 1000.0])
