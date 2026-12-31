extends SceneTree
## The autosave (auto.gd), without pictures:  -s port/auto_check.gd
## Rooms are changed as by a door, a night, a fight and a scene go by; what must be saved, what must not, that the places of the player stay as they are, and how long the game is held up by it.

const ROOMS := ["1f8", "1f5", "a3", "1f"]

var failed := 0  # how many tests failed
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var mods := Mods.new(data.path_join("../mods"), false)  # as the game has them


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## Rounds until the autosave holds this room; the number of rounds, -1 = it never came.
func _saved_in(field: PortField, room: String, most := 900) -> int:
	for i in most:
		field._physics_process(1 / 60.0)
		if field._auto.room == room.hex_to_int():
			PortAuto.finish()
			return i + 1
	return -1


## Where the hand stands when one saves: on the game that is being played, never on a newer one of somebody else's story (SavePage_FillLines, saved value +510).
func _hand(a: PortField, data: String, mods: Mods) -> void:
	var stands := func(f: PortField) -> int:
		var page := PortSavePage.to_save(f)
		root.add_child(page)
		var at: int = page._lines[page.list.at]
		page.free()
		return at
	var older := PortSave.take(a)
	older.date = "2998-01-01 00:00:00"
	older.mark = "older"
	var newer := older.duplicate(true)
	newer.date = "2998-06-01 00:00:00"
	newer.mark = "newer"
	PortSave.write(11, older)
	PortSave.write(12, newer)
	var got := []
	var f := PortSave.go_on(root, PortSave.read(11), data, mods)
	f.set_physics_process(false)
	got.append(stands.call(f))
	PortSave.write(PortSave.AUTO, PortSave.take(f))      # the autosave of this game leads back to its own place
	var auto := PortSave.go_on(root, PortSave.read(PortSave.AUTO), data, mods)
	auto.set_physics_process(false)
	got.append(stands.call(auto))
	auto.free()
	var page := PortSavePage.to_save(f)                  # saved at another place: from now on that one is his
	root.add_child(page)
	page._save(14)
	page.free()
	got.append(stands.call(f))
	PortSave.write(14, newer)                            # his place was written over: the newest
	got.append(stands.call(f) in [12, 14])
	f.free()
	older.erase("mark")                                  # games from before the mark was kept
	newer.erase("mark")
	PortSave.write(11, older)
	PortSave.write(12, newer)
	f = PortSave.go_on(root, PortSave.read(11), data, mods)
	f.set_physics_process(false)
	got.append(stands.call(f))
	f.free()
	_say(got == [11, 11, 14, true, 11], "the hand of the save page: older game loaded, its autosave loaded, saved elsewhere, its place written over, a game without a mark: %s" % [got])


## All tests, one after the other.
func _go() -> void:
	await process_frame
	PortSave.folder = "user://auto_check"
	for i in range(PortSave.AUTO, PortSave.PLACES + 1):
		for end in ["", ".old", ".new"]:
			DirAccess.remove_absolute(PortSave.path_of(i) + end)
	_say(PortSave.newest() == PortSave.NONE, "an empty folder has no newest game")
	var a := PortField.new()
	root.add_child(a)
	a.people.show_figures = false
	a.start(data, mods, "a3", 1)
	a.hand_out()
	a.set_physics_process(false)
	for i in 300:
		a._physics_process(1 / 60.0)
	_say(not PortSave.used(PortSave.AUTO), "switched off, as in checks and with PLAY.cmd ROOM, nothing is written")
	PortSave.write(3, PortSave.take(a))
	var own := FileAccess.get_file_as_string(PortSave.path_of(3))
	PortAuto.on = true
	var longest := 0
	for room: String in ROOMS:
		a.enter(room, 1)
		var began := a.state.rounds
		var n := _saved_in(a, room)
		longest = maxi(longest, a._auto.copied)
		var d := PortSave.read(PortSave.AUTO)
		_say(n > 0 and d.get("room") == room, "room %s: saved after %d rounds, the file holds room %s" % [room, a.state.rounds - began, d.get("room", "none")])
	print("       the game was held up for %.1f ms at most" % (longest / 1000.0))
	_say(PortSave.read_file(PortSave.path_of(PortSave.AUTO) + ".old").get("room") == ROOMS[-2], "the autosave before it is kept beside it")
	# in the same room, and in the middle of something
	var date := FileAccess.get_modified_time(PortSave.path_of(PortSave.AUTO))
	var kept := FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO))
	for i in 200:
		a._physics_process(1 / 60.0)
	PortAuto.finish()
	_say(FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO)) == kept and FileAccess.get_modified_time(PortSave.path_of(PortSave.AUTO)) == date, "nothing is written again while he stays")
	a.enter("1f5", 1)
	a.state.flags[0] = 1                                 # as while a scene runs
	for i in 200:
		a.state.flags[0] = 1
		a._physics_process(1 / 60.0)
	PortAuto.finish()
	_say(FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO)) == kept, "nothing is written while a scene runs")
	a.state.flags[0] = 0
	_say(_saved_in(a, "1f5") > 0, "but as soon as it is over")
	# what goes by in the same room: a night, a fight, a scene
	for what: String in ["a night", "a fight", "a scene"]:
		kept = FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO))
		match what:
			"a night": a.people.days.wake(0x0900, 0)
			"a fight":
				a.fights = false                                   # it counts as won
				a.people.days.fight = {room = 0, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
				a.people.days.fighting = true
			"a scene": a.people.play_scene(800, 2, false)
		var written := false
		for i in 1200:
			if what == "a scene" and not a.people.scripts.running(1, -1):
				a.state.flags[0] = 0                               # this one never takes it back
			a._physics_process(1 / 60.0)
			PortAuto.finish()
			written = written or FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO)) != kept
		_say(written and a.room.id == "1f5", "%s in the same room is saved when it is over" % what)
		kept = FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO))
		for i in 200:
			a._physics_process(1 / 60.0)
		PortAuto.finish()
		_say(FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO)) == kept, "and then not again")
	_say(FileAccess.get_file_as_string(PortSave.path_of(3)) == own, "the player's own game is untouched")
	# a folder that cannot be made: a file stands in its place
	FileAccess.open("user://auto_check_shut", FileAccess.WRITE).store_string("no folder")
	PortSave.folder = "user://auto_check_shut"
	a.enter("a3", 1)
	for i in 400:
		a._physics_process(1 / 60.0)
		PortAuto.finish()
	_say(a._auto._told and a._auto.room == -1, "it could not be written: the player is told, and it is not taken for done")
	PortSave.folder = "user://auto_check"
	var again := _saved_in(a, "a3", 1200)
	_say(again > 0 and PortSave.read(PortSave.AUTO).get("room") == "a3", "tried again in the same room, %d rounds later" % again)
	a._physics_process(1 / 60.0)
	DirAccess.remove_absolute("user://auto_check_shut")
	a.enter("1f5", 1)
	_saved_in(a, "1f5")
	# each time it begins to fail the player is told once, also when a page has waited for the one that worked
	var ear := Ear.new()
	a.add_child(ear)
	a._tell = ear
	a._auto._told = false
	for turn in 2:
		FileAccess.open("user://auto_check_shut", FileAccess.WRITE).store_string("no folder")
		PortSave.folder = "user://auto_check_shut"
		a.enter(["a3", "1f8"][turn], 1)
		for i in 1500:                                   # long enough for a second try
			a._physics_process(1 / 60.0)
			PortAuto.finish()
		DirAccess.remove_absolute("user://auto_check_shut")
		PortSave.folder = "user://auto_check"
		for i in 900:
			a._physics_process(1 / 60.0)
			if PortAuto._writes >= 0:
				PortSave.read(PortSave.AUTO)
				break
		_say(PortSave.read(PortSave.AUTO).get("room") == ["a3", "1f8"][turn] and ear.said.size() == turn + 1, "failure %d, then it works and is read at once: told %d times so far: %s" % [turn + 1, ear.said.size(), ear.said])
		a._physics_process(1 / 60.0)
	a.enter("1f5", 1)
	_saved_in(a, "1f5")
	# what the pages make of it
	var before := PortSave.read(PortSave.AUTO)
	before["date"] = "2999-01-01 00:00:00"
	PortSave.write(PortSave.AUTO, before)
	_say(PortSave.newest() == PortSave.AUTO and PortSave.newest(true) == 3, "Continue takes the autosave when it is the newest; where one saves the hand stands on the own one")
	var to_load := PortSavePage.to_load(data)
	root.add_child(to_load)
	_say(to_load._lines[0] == PortSave.AUTO and to_load._lines.has(3), "Load shows it first: %s" % [to_load._lines])
	to_load.free()
	var to_save := PortSavePage.to_save(a)
	root.add_child(to_save)
	_say(not to_save._lines.has(PortSave.AUTO) and to_save._lines.size() == PortSave.PLACES, "Save does not offer it")
	to_save.free()
	_hand(a, data, mods)
	# loaded again
	var b := PortSave.go_on(root, PortSave.read(PortSave.AUTO), data, mods)
	_say(b != null and b.room.id == "1f5", "it can be loaded")
	if b:
		b.set_physics_process(false)
		var now := FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO))
		for i in 300:
			b._physics_process(1 / 60.0)
		PortAuto.finish()
		_say(b.may_open_menu() and FileAccess.get_file_as_string(PortSave.path_of(PortSave.AUTO)) == now, "he is free there, and what was just loaded is not saved again")
	for f: PortField in [a, b]:
		if f:
			f.free()
	await process_frame
	# the end of the program: what is kept in reserve must not be left over
	for left in root.get_children():
		left.free()
	var nodes := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var began_end := Time.get_ticks_usec()
	PortStock.clear()
	var took := (Time.get_ticks_usec() - began_end) / 1000.0
	_say(PortStock._bodies.is_empty() and took < 500, "the figures kept are freed in %.1f ms: %d nodes without a parent before, %d after; still being read: %d" % [took, nodes, Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), PortStock._tasks.size()])
	print("auto_check: %d WRONG" % failed)
	quit(int(failed > 0))


## Keeps what the player is told about the autosave.
class Ear:
	extends PortTell
	var said := []

	## Keeps what the field says about the autosave, to be looked at afterwards; everything else it says is dropped.
	func say(line: String) -> void:
		if line.begins_with("Autosave"):
			said.append(line)
