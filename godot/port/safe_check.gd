extends SceneTree
## Whether anything of the player's can be lost or be shut off by one bad file, without pictures:  -s port/safe_check.gd
## Settings and saved games whose writing broke off, that are cut, empty or from a later version; two games that write at the same time; the last controller pulled out; files of data/ and of mods that are damaged.
## Everything lies in a folder of its own under the user folder of the program; data/ is only read.

const HERE := "user://safe_check"  # what the test writes
const ROOM := "a3"                 # is opened with a faulty mod
const PAD := 5                     # number of the made-up controller

var failed := 0  # how many tests failed
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var saves: Script = load("res://port/save.gd")         # called by name, so that the check also runs beside older code
var known: Script = load("res://port/known.gd")


## Begins; the rest has to wait for the first picture.
func _initialize() -> void:
	_go.call_deferred()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## Writes a file of the test, with the folders above it.
func _put(path: String, what: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(what if what is PackedByteArray else str(what).to_utf8_buffer())
	file.close()


## All tests, one after the other.
func _go() -> void:
	await process_frame
	var kept := PortSettings.kept_in
	PortSettings.kept_in = HERE.path_join("settings.json")
	PortSave.folder = HERE.path_join("saves")
	_settings()
	_saves()
	_stopped()
	await _slept()
	await _games()
	_controller()
	_tables()
	Engine.print_error_messages = false                    # every mistake below is named, as it should be
	_mods()
	Engine.print_error_messages = true
	PortSettings.kept_in = kept
	print("safe_check: %d WRONG" % failed)
	OS.kill(OS.get_process_id())


## The settings as the program finds them at its start with these two files; null = there is none.
func _found(file: Variant, fresh: Variant) -> Dictionary:
	for x: Array in [[PortSettings.kept_in, file], [PortSettings.kept_in + ".new", fresh]]:
		DirAccess.remove_absolute(x[0])
		if x[1] != null:
			_put(x[0], x[1])
	PortSettings.now = PortSettings.USUAL.duplicate()
	PortSettings._known = false
	PortSettings._read()
	return PortSettings.now


## The settings: whatever is in the file, each value is usable, and stopping between two steps of writing costs none.
func _settings() -> void:
	var usual := PortSettings.USUAL
	_say(_found("{\"music\": 3}", null).music == 3, "settings: the file is read")
	for x: Array in [["empty", ""], ["cut in half", "{\"music\": 3, \"vol"], ["zeros", PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])], ["a list", "[1, 2]"], ["wrong kinds", "{\"music\": \"loud\", \"vsync\": 7, \"scale\": 3}"]]:
		_say(_found(x[1], null) == usual, "settings, %s: the usual ones" % x[0])
	_say(_found("{\"music\": 99, \"later\": 1}", null).music == 10, "settings, a number too large and one of a later version: brought into range, passed over")
	_say(_found(null, "{\"music\": 3}").music == 3, "settings, stopped after the old file was taken away and before the new one was in its place: the new one counts")
	_say(_found("{\"music\"", "{\"music\": 3}").music == 3, "settings, the file damaged and a whole new one beside it: the new one counts")
	_say(_found("{\"music\": 4}", "{\"music\": 3}").music == 4 and _found("{\"music\": 4}", "{\"mus").music == 4, "settings, a good file: what lies beside it does not matter")
	PortSettings.change("music", 6)
	_say(_found(FileAccess.get_file_as_string(PortSettings.kept_in), null).music == 6 and PortSettings._unsaved == "", "settings: a change is in the file")


## Saved games: only what is in the file as it was written counts as saved, and the list bears every file.
func _saves() -> void:
	var field := PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.start(data, Mods.new("", true), ROOM, 1)
	field.hand_out()
	field.set_physics_process(false)
	var whole := JSON.stringify(PortSave.take(field))
	for name: String in ["level", "bed"]:
		for x: Variant in [[], {}, "x"]:
			var d: Dictionary = JSON.parse_string(whole)
			d[name] = x
			_say(not PortSave.sound(d), "a saved game whose %s is %s: damaged, and the list does not stop at it" % [name, x])
	for i in range(1, 6):
		for end: String in ["", ".old", ".new"]:
			DirAccess.remove_absolute(PortSave.path_of(i) + end)
	var later: Dictionary = JSON.parse_string(whole)
	later.version = PortSave.VERSION + 1
	_put(PortSave.path_of(1), JSON.stringify(later))
	_put(PortSave.path_of(2), whole.left(whole.length() / 2))
	_put(PortSave.path_of(3), "")
	_put(PortSave.path_of(4), whole)
	_put(PortSave.path_of(5), PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))
	var page := PortSavePage.to_load(data)
	root.add_child(page)
	var said := []
	for r: Array in page.list.texts:
		said.append(r[0])
	_say(said.size() >= 5 and "newer version" in said[page._lines.find(1)] and not "newer version" in said[page._lines.find(2)], "a game of a later version is called so, a cut one is not: %s" % [said])
	_say([2, 3, 5].all(func(i: int) -> bool: return page._heads[i] == {}) and page._heads[4].get("room") == ROOM, "damaged places do not spoil the good one beside them")
	page.free()
	# two games: each writes its own into the same place, by turns and by two threads
	var other: Dictionary = JSON.parse_string(whole)
	other.mark = "other"
	var mine: Dictionary = JSON.parse_string(whole)
	mine.mark = "mine"
	var odd := [0]
	var writes := func(d: Dictionary) -> void:
		for i in 25:
			if PortSave.write(4, d) == "" and not PortSave.read(4):
				odd[0] += 1
	var second := Thread.new()
	second.start(writes.bind(other))
	writes.call(mine)
	second.wait_to_finish()
	var d := PortSave.read(4)
	_say(odd[0] == 0 and d and d.mark in ["other", "mine"], "two that write into one place at the same time: a whole game is there every time (missing %d times), at the end \"%s\"" % [odd[0], d.get("mark", "none")])
	field.free()
	var path := HERE.path_join("put.txt")
	_say(saves.call("put", path, "text \u00e9") == "" and FileAccess.get_file_as_string(path) == "text \u00e9", "written whole: nothing to tell")
	_say(saves.call("put", HERE.path_join("put.txt/no.txt"), "x") != "", "a file that cannot be opened: told")
	_say(saves.call("why_not", 1000, 999) == "The disk is full." and saves.call("why_not", 1000, 1000) != "The disk is full." and saves.call("why_not", 1000, -1) != "The disk is full.", "a full disk is called so")


## The program is stopped while it saves, files are write-protected, a later version has saved in between: what the player has stays, and he reads why something could not be saved.
func _stopped() -> void:
	var field := PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.start(data, Mods.new("", true), ROOM, 1)
	field.hand_out()
	field.set_physics_process(false)
	var d := PortSave.take(field)
	field.free()
	var at := func(date: String) -> String: return JSON.stringify(d.merged({date = date}, true))
	var path := PortSave.path_of(6)
	var clear := func() -> void:
		for end: String in ["", ".old", ".new", ".damaged"]:
			FileAccess.set_read_only_attribute(path + end, false)
			DirAccess.remove_absolute(path + end)
		PortSave.fell_back.clear()
	Engine.print_error_messages = false
	clear.call()
	_put(path + ".old", at.call("2026-01-01 10:00:00"))
	_put(path + ".new", at.call("2026-01-02 10:00:00"))
	_say(PortSave.read(6).get("date") == "2026-01-02 10:00:00", "stopped while the new file was put in its place: it is read, not the older one")
	var told := PortSave.mend()
	_say(PortSave.read_file(path).get("date") == "2026-01-02 10:00:00" and FileAccess.file_exists(path + ".old") and told.is_empty(), "and the title puts it there; nothing is lost, nothing told: %s" % [told])
	clear.call()
	_put(path + ".new", at.call("2026-01-02 10:00:00"))
	_say(PortSave.used(6) and PortSave.read(6).get("date") == "2026-01-02 10:00:00", "the same with the first game at this place")
	clear.call()
	_put(path + ".new", "{ cut")
	_say(not PortSave.used(6), "stopped while the first one was written: the place is free")
	_put(path + ".old", at.call("2026-01-01 10:00:00"))
	_say(PortSave.read(6).get("date") == "2026-01-01 10:00:00", "a new file that is cut does not count")
	clear.call()
	_put(path, at.call("2026-01-01 10:00:00"))
	_put(path + ".old", at.call("2025-01-01 10:00:00"))
	for end: String in ["", ".old"]:
		FileAccess.set_read_only_attribute(path + end, true)
	var said: Array = []
	for i in 3:
		said.append(PortSave.write(6, d.merged({date = "2026-02-0%d 10:00:00" % (i + 1)}, true)))
	_say(said == ["", "", ""] and PortSave.read_file(path).get("date") == "2026-02-03 10:00:00" and PortSave.read_file(path + ".old").get("date") == "2026-02-02 10:00:00", "saved over write-protected files, three times: %s" % [said])
	clear.call()
	_every_state(d, at, path, clear)
	var folder := PortSave.folder
	_put(HERE.path_join("no_folder"), "a file")
	PortSave.folder = HERE.path_join("no_folder/saves")
	var why := PortSave.write(6, d)
	PortSave.folder = folder
	_say("write-protected" in why and not "File:" in why, "a folder that cannot be written to is told in plain words: %s" % why)
	for i: int in PortSave.earlier():
		DirAccess.remove_absolute(PortSave.path_of(i))
	_put(PortSave.path_of(PortSave.AUTO), JSON.stringify(d.merged({version = PortSave.VERSION + 1, date = "2027-01-01 10:00:00"}, true)))
	var wrong := PortSave.write(PortSave.AUTO, d)
	_say(wrong == "" and not PortSave.read_file(PortSave.path_of(PortSave.AUTO)).is_empty() and PortSave.earlier().any(func(i: int) -> bool: return PortSave.newer(i)), "the autosave of a later version is set aside, not written over: %s" % [PortSave.earlier()])
	for i: int in PortSave.earlier():
		DirAccess.remove_absolute(PortSave.path_of(i))
	Engine.print_error_messages = true


## Every state in which the three files of a place can be left: each one missing, cut, or whole. at: a saved game with this date, as text; clear: takes all files of the place away.
## Then it is saved twice; or the saving breaks off once the new file has been begun; or another program holds one of the files. The latest game that was whole may not be lost by any of it.
func _every_state(d: Dictionary, at: Callable, path: String, clear: Callable) -> void:
	const DATES := {"": "2026-01-02 10:00:00", ".old": "2026-01-01 10:00:00", ".new": "2025-01-03 10:00:00"}      # the clock was set back before the last
	var ends: Array = DATES.keys()
	var lost := []
	var later := d.merged({date = "2026-03-01 10:00:00"}, true)
	var latest := d.merged({date = "2026-03-02 10:00:00"}, true)
	var many := 0
	for state in 27:
		var kinds := [state % 3, state / 3 % 3, state / 9]
		var best: String = "" if kinds.max() < 2 else DATES[ends[0]] if kinds[0] == 2 else DATES[ends[2]] if kinds[2] == 2 else DATES[ends[1]]
		for how: String in ["read", "mended", "saved", "broken off", "holds ", "holds .old", "holds .new"]:
			clear.call()
			for i in 3:
				if kinds[i]:
					_put(path + ends[i], at.call(DATES[ends[i]]) if kinds[i] == 2 else at.call(DATES[ends[i]]).left(500))
			var want := best
			var held: FileAccess = null
			var right := true
			many += 1
			match how:
				"mended":
					PortSave.read(6)
					PortSave.mend()
					right = not best or PortSave.read_file(path).get("date") == best
				"saved":
					right = PortSave.write(6, later) == "" and (not best or PortSave.read_file(path + ".old").get("date") == best)
					right = right and PortSave.write(6, latest) == "" and PortSave.read_file(path + ".old").get("date") == later.date
					want = latest.date
				"broken off":                            # what is written is no whole game: the new file is spoiled, as if the program had been stopped in it
					right = PortSave.write(6, {date = "cut"}) != ""
				"read":
					pass
				_:
					var which := path + how.trim_prefix("holds ")
					if not FileAccess.file_exists(which):
						continue
					held = FileAccess.open(which, FileAccess.READ)
					var told := PortSave.write(6, later)
					held.close()
					want = later.date if told == "" or PortSave.read(6).get("date") == later.date else best
			if not right or str(PortSave.read(6).get("date", "")) != want:
				lost.append([how, kinds, PortSave.read(6).get("date"), want])
	clear.call()
	_say(lost.is_empty(), "%d ways to be stopped, to save again and to be held by another program: the latest whole game is always there: %s" % [many, lost.slice(0, 6)])


## The computer sleeps in the middle of a film; a window larger than the screen.
func _slept() -> void:
	var player := VideoStreamPlayer.new()
	var stream := VideoStreamTheora.new()
	for name in DirAccess.get_files_at(data.path_join("films")):
		if name.ends_with(".ogv"):
			stream.file = data.path_join("films").path_join(name)
			break
	player.stream = stream
	root.add_child(player)
	var pane := PortFilmPane.of(player)
	root.add_child(pane)
	player.play()
	for i in 10:
		await process_frame
	pane._process(3600)
	var rests := player.paused
	pane._process(1 / 60.0)
	_say(rests and not player.paused and player.is_playing() and pane.process_priority < player.process_priority, "a film rests in the picture in which an hour has passed, and goes on (%.2f s)" % player.stream_position)
	pane.free()
	player.free()
	var screen := load("res://port/screen.gd") as Script
	if not screen.get_script_method_list().any(func(m: Dictionary) -> bool: return m.name == "within"):
		_say(false, "a window larger than the screen gets smaller")
		return
	var sizes: Array = [Vector2i(1366, 697), Vector2i(1920, 1009), Vector2i(1000, 2000)].map(func(room: Vector2i) -> Vector2i: return screen.call("within", Vector2i(1280, 720), room))
	_say(sizes == [Vector2i(1239, 697), Vector2i(1280, 720), Vector2i(1000, 562)], "a window larger than the screen gets smaller in its shape, another stays: %s" % [sizes])


## Rounds of a field that nobody else moves.
func _rounds(field: PortField, n: int) -> void:
	for i in n:
		field._physics_process(1 / 60.0)


## A field in the first room, begun as the title does.
func _begin() -> PortField:
	var field := PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.start(data, Mods.new("", true), PortTitle.FIRST_ROOM, 1)
	return field


## The autosaves that were set aside: the room of each.
func _aside() -> Array:
	var out := []
	for name in DirAccess.get_files_at(PortSave.folder):
		if name.begins_with("autosave-"):
			out.append(PortSave.read_file(PortSave.folder.path_join(name)).get("at", [0])[0])
	out.sort()
	return out


## What belongs to one game stays with it: the autosave, the music, what is noted of people, the name of person 45.
func _games() -> void:
	for name in DirAccess.get_files_at(PortSave.folder):
		DirAccess.remove_absolute(PortSave.folder.path_join(name))
	var field := _begin()
	var night := str(field.people._book.get(224, {}))
	field.new_game()
	_say(field.people._book.get(224, {}).is_empty(), "a new game knows nothing of the night dealt for the room it waits in: person 224 had %s, now %s" % [night, field.people._book.get(224, {})])
	# "at" tells one autosave from another here
	var a := PortSave.take(field)
	var other := _begin()
	other.new_game()
	var b := PortSave.take(other)
	other.free()
	var write := func(d: Dictionary, n: int, rounds: int) -> void:
		var c := d.duplicate(true)
		c.at[0] = float(n)
		c.state.rounds = JSON.from_native(rounds)
		_say(PortSave.write(PortSave.AUTO, c) == "", "   autosave %d" % n)
	write.call(a, 1, 100)
	write.call(a, 2, 200)
	_say(_aside() == [], "the same game writes over its own autosave: %s set aside" % [_aside()])
	write.call(b, 3, 10)
	write.call(b, 4, 20)
	_say(_aside() == [2.0] and PortSave.read(PortSave.AUTO).at[0] == 4.0, "another game writes: the last one of the first game is set aside: %s" % [_aside()])
	write.call(a, 5, 150)
	write.call(b, 6, 30)
	_say(_aside() == [2.0, 4.0, 5.0], "back and forth: one with more time played stays beside a later one of the same game: %s" % [_aside()])
	write.call(a, 7, 300)
	write.call(b, 8, 40)
	_say(_aside() == [5.0, 6.0, 7.0], "one that has got further takes the place of its older one: %s" % [_aside()])
	for name in DirAccess.get_files_at(PortSave.folder):
		DirAccess.remove_absolute(PortSave.folder.path_join(name))
	var old := a.duplicate(true)                         # from before the game was noted
	old.erase("game")
	old.mark = "by hand"
	PortSave.write(1, old)
	write.call(old, 9, 100)
	var loaded := PortSave.go_on(root, PortSave.read(1), data, Mods.new("", true))
	loaded.set_physics_process(false)
	write.call(PortSave.take(loaded), 10, 200)
	_say(_aside() == [], "an older saved game and its autosave are one game: %s set aside" % [_aside()])
	loaded.free()
	# loading while the piece of a scene plays
	field.free()
	field = _begin()
	field.hand_out()
	PortSave.write(1, PortSave.take(field))
	var sound := field.people.sound
	sound.music(2, 72, 25000, 0, 0)
	sound.back_to(2)
	for case: String in ["left again", "loaded"]:
		var page := PortSavePage.to_load(data)
		root.add_child(page)
		for i in 90:                                       # it fades out
			sound.step(0)
		var got := [null]
		var gone := [false]
		page.closed.connect(func(d: Variant) -> void:
			gone[0] = true
			if d:
				got[0] = PortSave.go_on(root, d, data, Mods.new("", true), field)
				got[0].set_physics_process(false))
		page.close(PortSave.read(1) if case == "loaded" else null)
		for i in 100:                                      # first it gets dark (SavePage_WaitFade)
			if gone[0]:
				break
			await create_timer(0.05).timeout
		await process_frame
		await process_frame
		if case == "loaded":
			field = got[0]
			_rounds(field, 60)
			_say(not field.people.sound._hold and field.people.sound.playing != 2, "loaded while a scene's piece played: the loaded game has its own music (place %d)" % field.people.sound.playing)
		else:
			for i in 90:
				sound.step(0)
			_say(sound._hold and sound.playing == 2, "the page left without loading: the scene's piece goes on (place %d)" % sound.playing)
	# her name in the list
	var her := PortWornDeeds.SHE
	PortWornDeeds.call_her(field.people)
	for look: int in [1, 3]:
		field.state.party = [[her, false]]
		PortRecords.of(field.state, data, her)["name"] = PortWornDeeds.LOOKS[look][0]
		PortSave.write(look, PortSave.take(field))
	var page := PortSavePage.to_load(data)
	root.add_child(page)
	var names := []
	for place: int in [1, 3]:
		page.list.at = page._lines.find(place)
		page._moved()
		names.append(page._note.text)
	_say(names == ["Cornelia", "Rachel"], "the list has her name as it is in each saved game: %s" % [names])
	page.free()
	field.free()


## The last controller is pulled out: the keys are named, and nothing stays pressed. With another one still there its names stay.
func _controller() -> void:
	PortPad.by_pad = true
	PortPad.made_up = []
	PortPad._forget(PAD, false)
	_say(PortPad.by_pad == not Input.get_connected_joypads().is_empty() and (PortControls.in_hand() == "keys" or Input.get_connected_joypads()), "the last controller is gone: the signs are those of the keyboard (%s)" % PortControls.called("circle", PortPad.by_pad))
	PortPad.by_pad = true
	PortPad.made_up = [PAD + 1]
	PortPad._forget(PAD, false)
	_say(PortPad.by_pad, "one of two is gone: those of the other one stay")
	PortPad.made_up = [PAD, PAD + 1]
	PortPad._forget(PAD, true)
	_say(PortPad.by_pad, "it comes back: they stay")
	PortPad.by_pad = false
	PortPad._forget(PAD, true)
	_say(not PortPad.by_pad, "one is put in while the keyboard is used: the names stay until it is used")
	PortPad.made_up = []
	# another window comes to the front while a direction is held: Godot tells this to the tree, and lets go of everything
	PortPad.begin()
	var key := InputEventKey.new()
	key.physical_keycode = KEY_W
	key.pressed = true
	var button := InputEventJoypadButton.new()
	button.device = PAD
	button.button_index = JOY_BUTTON_DPAD_LEFT
	button.pressed = true
	for e: InputEvent in [key, button]:
		Input.parse_input_event(e)
	Input.flush_buffered_events()
	PortPad.made_up = [PAD]
	PortPad._read = -1
	var held := PortPad.stick()
	notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	PortPad._read = -1
	_say(held.length() > 0.9 and held.x < 0 and held.y < 0 and PortPad.stick() == Vector2.ZERO, "another window in front: he stands (held %s, then %s)" % [held, PortPad.stick()])
	_say(Input.ignore_joypad_on_unfocused_application, "a controller that is used meanwhile does not count")      # its driver asks for that; a made-up event does not pass there
	notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	PortPad.made_up = []


## Tables and rooms of data/ that are cut, empty, full of zeros or gone, in a small folder of the test; and the real folder is whole.
func _tables() -> void:
	var small := HERE.path_join("small")                  # all that the title asks for, one of them cut
	_put(small.path_join("persons/1083/person.gltf"), "{}")
	for name: String in PortKnown.NO_FIGHT_WITHOUT:
		_put(small.path_join(name), "{}")
	var before := PortKnown.missing(small)
	_put(small.path_join("battle/things.json"), "{\"a\": ")
	_say(before == "" and "battle/things.json" in PortKnown.missing(small), "the title names a table that is cut: %s" % PortKnown.missing(small))
	var began := Time.get_ticks_usec()
	var real: Variant = known.call("damaged", data)
	_say(real != null and real.is_empty(), "the tables of the real data are whole: %s (%.1f ms)" % [real, (Time.get_ticks_usec() - began) / 1000.0])
	began = Time.get_ticks_usec()
	var fault: Variant = known.call("room_fault", data, ROOM)
	_say(fault == "", "room %s is whole (%.2f ms)" % [ROOM, (Time.get_ticks_usec() - began) / 1000.0])
	var here := HERE.path_join("data")
	var file := here.path_join("battle/things.json")
	for x: Array in [["{\"a\": 1}\r\n", true], ["[]", true], ["{\"a\": [1, 2]", false], ["", false], [PackedByteArray([0, 0, 0, 0]), false], ["{", false], ["{\"a\": 1", false]]:
		_put(file, x[0])
		var got: Variant = known.call("damaged", here)
		_say(got != null and got.is_empty() == x[1], "a table with %s: %s" % [var_to_str(x[0]).left(30), got])
	var room := here.path_join("rooms/77")
	for name: String in ["walk.json", "room.json", "room.gltf"]:
		_put(room.path_join(name), "{}")
	_say(known.call("room_fault", here, "77") == "", "a room without anything that moves is whole")
	for name: String in ["walk.json", "room.json", "room.gltf", "motion.json"]:
		_put(room.path_join(name), "{\"a\": ")
		var told: Variant = known.call("room_fault", here, "77")
		_say(told is String and name in told, "room 77 with %s cut: %s" % [name, told])
		_put(room.path_join(name), "{}")
	DirAccess.remove_absolute(room.path_join("walk.json"))
	_say(str(known.call("room_fault", here, "77")).begins_with("Room 77 is not"), "a room that is not there: told")


## A mod with mistakes: the room opens, what is right in it is done, what is wrong is left out.
func _mods() -> void:
	var here := HERE.path_join("mods")
	var file := here.path_join("wrong/rooms/%s.json" % ROOM)
	var plain := Room.open(data, ROOM, Mods.new("", true))
	var some: Array = plain.info.get("pivot", {}).keys().filter(func(n: String) -> bool: return plain.objects.has_node(NodePath(n))).slice(0, 2)
	plain.free()
	for x: Array in [
			["no JSON", "{ \"hide\": [", 0], ["a list", "[1]", 0], ["\"hide\" is a word", "{\"hide\": \"x\"}", 0], ["\"hide\" with a number", "{\"hide\": [4]}", 0], ["\"move\" is a list", "{\"move\": [1]}", 0],
			["names that are not there", "{\"hide\": [\"nobody\"], \"move\": {\"nobody\": {}}}", 0],
			["two numbers for \"by\"", {move = {some[0]: {by = [1, 2]}, some[1]: {by = [1, 2, 3]}}}, 1], ["words for numbers", {move = {some[0]: {turn = "a lot"}, some[1]: {size = 2}}}, 1], ["a number for an object", {move = {some[0]: 5, some[1]: {}}}, 1]]:
		_put(file, x[1] if x[1] is String else JSON.stringify(x[1]))
		var room := Room.open(data, ROOM, Mods.new(here, false))
		_say(room != null and room.changed_objects == x[2], "a mod with %s: the room opens %s, %s changes" % [x[0], room != null, room.changed_objects if room else "no"])
		if room:
			room.free()
	DirAccess.remove_absolute(file)
	var picture := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	var good := picture.save_png_to_buffer()
	for x: Array in [["whole", good, true], ["with a word behind its end", good + "made by".to_utf8_buffer(), true], ["cut", good.slice(0, good.size() - 20), false], ["empty", PackedByteArray(), false], ["really a JPEG", picture.save_jpg_to_buffer(), false]]:
		_put(here.path_join("wrong/textures/key.png"), x[1])
		var mods := Mods.new(here, false)
		_say((mods.texture_path("key", "original") != "original") == x[2] and mods.texture_path("other", "original") == "original", "a picture of a mod, %s: %s" % [x[0], mods.texture_path("key", "original").get_file()])
	var sound := PortSound.new()
	sound._data = data.path_join("sound")
	_put(here.path_join("wrong/music/7.ogg"), "no music")
	sound._mods = Mods.new(here, false)
	var stream: AudioStream = sound._tune(7, 0.0)
	_say(stream != null and stream.get_length() > 1, "a piece of a mod that is no music: the original's plays (%s)" % ("%.0f s" % stream.get_length() if stream else "silence"))
	sound.free()
	_put(here.path_join("wrong/persons/1083.glb"), "no model")
	var jack := Person.open(data, "1083", Mods.new(here, false))
	_say(jack != null and not jack._meshes.is_empty(), "a model of a mod that is none: Jack is there as he was")
	if jack:
		jack.free()
