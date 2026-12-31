extends SceneTree
## The end of both sides:  -s port/end_check.gd     (no pictures; about 20 s)
## Scene 808 asks whether to save, saves, and goes to the title. The saved game asks how to go on: before the last battle, or anew with a part of it.

const SIDES := {1: ["2f2", 0x691, "18c", "660.1"], 2: ["148", 0x67c, "", ""]}      # side -> room of the saved game, the flag that opens the last part again, where it begins

var field: PortField  # the game that runs
var wrong := 0  # how many tests failed
var title := false  # the game has asked for the title


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## Nothing drawn, no sound, and the rounds are ours to begin. This one is looked at from now on.
func _quiet(f: PortField) -> void:
	field = f
	title = false
	f.people.show_figures = false
	f.set_physics_process(false)
	f.set_process(false)
	f.people.message.sound = null
	f.ended.connect(func() -> void: title = true)


## Rounds until it is so, at most so many, with a button every half second while somebody speaks; -1 = never.
func _until(until: Callable, most: int) -> int:
	for i in most:
		if until.call():
			return i
		if i % 30 == 29 and field.people.message.up:
			field._talk = true
		if field.people.show and field.people.show.film and field.people.show.film_at > 2:      # the films of the opening are passed over
			field.people.show.end_film()
		field._physics_process(1.0 / 60)
	return -1


## Pictures until it is so, for ten seconds at most: a page that goes into the dark needs them, however fast they come.
func _pictures(until: Callable) -> void:
	var end := Time.get_ticks_msec() + 10000
	while not until.call() and Time.get_ticks_msec() < end:
		await process_frame


## Both sides one after the other: the end, the saved game, and both ways on from it.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", false)
	PortSave.folder = "user://end_check"
	for side: int in SIDES:
		for old in DirAccess.get_files_at(PortSave.folder):     # else it asks whether to write over it
			DirAccess.remove_absolute(PortSave.folder.path_join(old))
		var f := PortField.new()
		f.fights = true
		root.add_child(f)
		f.start(data, mods, "a3", 1)
		_quiet(f)
		f.set_meta("pages", true)
		f.new_game()
		f.people.scripts.runs.clear()
		var s := f.state
		s.set_flag(0x305, 2, side)
		PortRecords.set_value(s, data, 1, 6, 1234)
		PortRecords.of(s, data, 28)["won_over"] = 1
		PortRecords.of(s, data, 28)["friend"] = 1
		s.set_flag(0x708, 2, 3)
		s.set_flag(0x6a5, 0, 1)
		s.vars[23] = 77
		var record := -1
		for n in 1000:
			if int(PortBag.thing(data, n).get("kind", 0)) == PortAgain.RECORD:
				record = n
				break
		PortBag.add(s, data, 1, record, 1)
		f.people.play_scene(808, 1)
		var asked := _until(func() -> bool: return f.page != null, 1500)
		_say(asked >= 0, "side %d: asks to save, the page opens after %d rounds, in room %s" % [side, asked, f.room.id])
		if asked < 0:
			continue
		f.page.act("yes")
		await process_frame
		if f.page and f.page.above:                      # the hand stands at No
			f.page.above.act("up")
			f.page.above.act("yes")
			await process_frame
		_say(f.page and f.page.saved, "it says that it is saved")
		for i in 2:                                      # the message goes, then the page
			if f.page:
				f.page.act("no")
				await process_frame
		await _pictures(func() -> bool: return f.page == null)      # it goes into the dark first
		var out := _until(func() -> bool: return title, 1500)
		_say(out >= 0, "saved, the title comes %d rounds later" % out)
		var d := PortSave.read(1)
		_say(PortAgain.finished(d), "the saved game is marked as finished, in room %s" % d.get("room", "?"))
		_say(d.get("room") == SIDES[side][0], "that is Jack's room of this side")
		f.free()
		# before the last battle
		f = PortSave.go_on(root, d, data, mods)
		_quiet(f)
		_say(f.state.flag(0x1c6, 3) == 1 and f.state.flags[SIDES[side][1]] == 1, "Continue: finished once, the last part is open again")
		print("       party %s, day %d %s" % [f.state.party, f.state.clock / PortState.DAY, f.state.hour_text()])
		_until(func() -> bool: return false, 120)
		_say(not f.state.flags[0], "Jack can walk")
		if SIDES[side][2]:
			f.enter(SIDES[side][2], 1)
			_until(func() -> bool: return f.people.scripts.running(1, -1) != null, 200)
			var run := f.people.scripts.running(1, -1)
			var name_of := "%d.%d" % [f.people.scene, run.number] if run else "nothing"
			_say(name_of == SIDES[side][3], "in room %s begins %s" % [SIDES[side][2], name_of])
		f.free()
		# and anew
		var page := PortSavePage.to_load(data)
		root.add_child(page)
		var got := []
		page.closed.connect(func(a: Variant) -> void: got.append(a))
		page.act("yes")
		_say(page.above is PortAgain.Asked, "loading asks: %s" % [page.above.list.texts.map(func(t: Array) -> String: return t[0]) if page.above else []])
		_say(page.above and page.above.list.at == 0 and page.above.list.texts[0][0] == PortPage.said(data, "save", PortAgain.SAVE + 1, "Continue"), "the hand begins on going on")
		page.above.list.at = 1
		page.act("yes")
		page.act("yes")                                  # "Loading complete."
		await _pictures(func() -> bool: return not got.is_empty())
		_say(got.size() == 1 and got[0] is Dictionary and got[0].get("anew", false), "Strong from Start is taken")
		if not got:
			continue
		f = PortSave.go_on(root, got[0], data, mods)
		_quiet(f)
		s = f.state
		_say(f.people.scene == 500 and s.clock == 0, "the story begins with scene %d, clock %d" % [f.people.scene, s.clock])
		_say(PortRecords.value(s, data, 1, 6) == 1234 and s.flag(0x708, 2) == 3 and s.flags[0x6a5] == 1 and s.vars[23] == 77 and s.things.get(PortGoods.PHONOGRAPH, {}).has(record), "money, abilities, links, practice and records came along")
		_say(PortRecords.value(s, data, 28, 0x48) == 1 and PortRecords.value(s, data, 28, 0xd) == 0, "whoever was won over is noted, but no friend")
		_say(s.flag(0x1c6, 4) == 1, "finished once, and this game is not")
		# the films before it play whole, so it takes about 10100 rounds; 4000 were enough only while they were cut short
		var after := _until(func() -> bool: return f.people.scripts.running(1, 14) != null, 30000)
		_say(after >= 0, "the first scenes run, script 14 begins after %d rounds" % after)
		f.free()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
