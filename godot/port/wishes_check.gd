extends SceneTree
## Things the game does for whoever plays it, each with its case:  --headless -s port/wishes_check.gd
## The pause while the player is away, autosaves of earlier games in the list, what the title tells of damaged files, the setting of the voices, and the settings before a new game.
## Settings, saved games and mods lie in a folder of the check. What older code lacks is asked for by its name, so that the check also runs beside it.

const HERE := "user://wishes_check"  # what the check writes
const PAD := 5                     # number of the made-up controller
const FOE := 1023                  # who is fought

var failed := 0  # how many tests failed
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var none := Mods.new("", true)     # no mods


## A sound of which a check knows when a voice speaks.
class Voice:
	extends PortSound
	var speaks := false            # the voice has not come to its end
	var asked := 0                 # how often a line was wanted
	var noises := 0                # and another sound

	## Every line is there.
	func line(_number: int) -> bool:
		asked += 1
		speaks = true
		return true

	## As long as the check says.
	func speaking() -> bool:
		return speaks

	## Counts, and is silent.
	func noise(_set_of: int, _n: int, _loud: float, _mark: int, _place := Callable(), _side := 64, _pitch := 0, _rises := 0.0, _who := 0) -> bool:
		noises += 1
		return true


## Begins; the rest has to wait for the first picture.
func _initialize() -> void:
	_go.call_deferred()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## So many rounds of the game.
func _rounds(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame


## All of it, one after the other.
func _go() -> void:
	await process_frame
	_empty(HERE)
	PortSettings.kept_in = HERE.path_join("settings.json")
	PortSave.folder = HERE.path_join("saves")
	PortSave.cards = HERE.path_join("no_card")
	DirAccess.make_dir_recursive_absolute(PortSave.folder)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS      # without a screen the window has 64 x 64 points
	root.content_scale_size = Vector2i(1280, 720)
	await _away()
	await _earlier()
	await _told()
	_voices()
	await _new_game()
	print("wishes_check: %d WRONG" % failed)
	OS.kill(OS.get_process_id())


## Takes away what an earlier run has left in this folder of the check.
func _empty(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for d in DirAccess.get_directories_at(folder):
		_empty(folder.path_join(d))
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(f))


## A game in room a3, without pictures and without people who might speak to him.
func _game() -> PortField:
	var f := PortField.new()
	f.fights = true
	root.add_child(f)
	f.start(data, none, "a3", 1)
	f.hand_out()
	return f


## The window goes behind another one, or comes back.
func _behind(on: bool) -> void:
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT if on else Node.NOTIFICATION_APPLICATION_FOCUS_IN)


## A button of the made-up controller, or the left one of the mouse, goes down and up.
func _press(button := -1) -> void:
	for on: bool in [true, false]:
		var e: InputEvent
		if button < 0:
			e = InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.position = Vector2(600, 300)
		else:
			e = InputEventJoypadButton.new()
			e.button_index = button
			e.device = PAD
		e.pressed = on
		Input.parse_input_event(e)
		await process_frame
	await process_frame


## The controller is pulled out or put in.
func _plug(there: bool) -> void:
	PortPad.made_up.assign([PAD] if there else [])
	Input.joy_connection_changed.emit(PAD, there)


## The game stands behind another window and without its controller, walking, in a talk and in a fight.
func _away() -> void:
	var f := _game()
	await _rounds(5)
	_behind(true)
	await _rounds(20)
	_say(f.page == null, "a check without a window in front goes on")
	_behind(false)
	if ResourceLoader.exists("res://port/away.gd"):
		load("res://port/away.gd").set("tried", true)
	await _rounds(20)
	_say(f.page == null, "in front it goes on")
	_behind(true)
	await _rounds(20)
	_say(f.page is PortPause, "walking, another window in front: it pauses")
	var clock := f.state.clock
	await _rounds(20)
	_say(f.state.clock == clock, "and the clock stands")
	_behind(false)
	await _press()
	_say(f.page is PortPause, "the click that brings the window back does not end the pause")
	OS.delay_msec(PortPad.BACK + 50)                      # by the clock on the wall, however fast the rounds go
	await _press()
	await _rounds(2)
	_say(f.page == null and not f._talk and not f._on, "the next one does, and is no other press")
	f._black = 1000                                      # dark behind a door for so many rounds
	f._busy = true
	_behind(true)
	await _rounds(90)
	_say(f.page == null, "on the way through a door it waits")
	f._black = 0
	f._busy = false
	await _rounds(40)
	var early := f.page != null
	await _rounds(40)
	_say(not early and f.page is PortPause, "and comes a second after it")
	_behind(false)
	if f.page:
		f.page.close(null)
	await _rounds(2)
	_behind(true)
	await _rounds(2)
	_behind(false)
	await _rounds(20)
	_say(f.page == null, "back at once: no pause")
	PortSettings.change("away", false)
	_behind(true)
	await _rounds(20)
	_say(f.page == null, "with the setting off it goes on")
	_behind(false)
	PortSettings.change("away", true)
	_plug(true)
	PortPad.by_pad = false
	_plug(false)
	await _rounds(20)
	_say(f.page == null, "a controller that is not in use is pulled out: it goes on")
	_plug(true)
	await _press(JOY_BUTTON_DPAD_UP)
	_plug(false)
	await _rounds(20)
	_say(f.page is PortPause, "the one in use: it pauses")
	_plug(true)
	await _rounds(20)
	_say(f.page is PortPause, "put in again: the pause stays until a button")
	await _press(JOY_BUTTON_START)
	await _rounds(20)
	_say(f.page == null, "and start of it goes on")
	for n in f.get_children():
		if n is PortAway and n.has_method("_process"):
			n.call("_process", 3600.0)
	await _rounds(20)
	_say(f.page is PortPause, "the computer has slept: it pauses")
	await _press(JOY_BUTTON_START)
	await _rounds(20)
	_say(f.page == null, "and start goes on")
	f.people.message.start(1, [[], [{who = 0, text = "A long line that takes its time to be written, letter by letter.", wait = -1, key = true}]], Callable(), 0)
	await _rounds(10)
	_behind(true)
	await _rounds(20)
	var letters := f.people.message._shown
	await _rounds(30)
	_say(f.page is PortPause and f.people.message.up and f.people.message._shown == letters, "in a talk: it pauses in the middle of a line (%d letters)" % letters)
	_behind(false)
	if f.page:
		f.page.close(null)
	await _rounds(30)
	_say(f.people.message.up and f.people.message._shown > letters, "and the line goes on: nothing was pressed")
	f.people.message.close()
	var days := f.people.days
	days.back = f.people.room
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	days.against(FOE, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	for i in 200:
		if f.fight:
			break
		await _rounds(1)
	await _rounds(60)
	_behind(true)
	await _rounds(20)
	var at := func() -> Array: return f.fight.fighters.map(func(x: Variant) -> Array: return [x.actor.at, x.actor.moves.time]) if f.fight else []      # where they stand, and how far their movements are
	var before: Array = at.call()
	await _rounds(20)
	_say(f.fight != null and f.page is PortPause and before == at.call(), "in a fight: it pauses, and nobody moves")
	_behind(false)
	if f.page:
		f.page.close(null)
	await _rounds(20)
	_say(f.fight != null and f.page == null and before != at.call(), "and goes on")
	if ResourceLoader.exists("res://port/away.gd"):
		load("res://port/away.gd").set("tried", false)
	PortPad.made_up = []
	f.free()


## Autosaves that gave way to another game stand in the list for loading, and stay when they are loaded.
func _earlier() -> void:
	var f := _game()
	f.set_physics_process(false)
	f.game = "the first"
	var first := PortSave.take(f)
	first.date = "2020-01-01 10:00:00"
	f.game = "the second"
	var second := PortSave.take(f)
	second.date = "2020-01-02 10:00:00"
	PortSave.write(PortSave.AUTO, first)
	PortSave.write(PortSave.AUTO, second)
	f.free()
	var file := PortSave.folder.path_join("autosave-1.json")
	var page := PortSavePage.to_load(data)
	root.add_child(page)
	await process_frame
	var names := page._lines.map(func(i: Variant) -> String: return str(page.list.texts[page._lines.find(i)][0]))
	var at := -1
	for i in names.size():
		if not names[i].begins_with("Autosave"):
			at = i
	_say(page._lines.size() == 2 and at == 1 and page.list.at == 0, "both are in the list, the present one first: %s" % [names])
	_say(at >= 0 and page._heads[page._lines[at]].get("room") == "a3" and "Day" in str(page.list.texts[at][1]), "the earlier one with its place and day: %s" % [page.list.texts[at] if at >= 0 else []])
	var got := [null]
	page.closed.connect(func(answer: Variant) -> void: got[0] = answer)
	if at >= 0:
		page._load(page._lines[at])
		_say(page.told != "" and page._going == false, "it says so and waits: " + page.told)
		page.act("no")
		_say(page.told != "", "circle does not take that away")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		page._input(click)
		_say(page._going, "a click anywhere does")
		for i in 200:                                    # it gets black first
			if got[0] != null:
				break
			await process_frame
	_say(got[0] is Dictionary and got[0].get("game") == "the first", "it can be loaded")
	_say(FileAccess.file_exists(file) and PortSave.read_file(file).get("game") == "the first", "and is still there afterwards")
	_say(PortSave.newest() == PortSave.AUTO, "Continue means the present one")
	if is_instance_valid(page):
		page.free()
	DirAccess.remove_absolute(PortSave.path_of(PortSave.AUTO))
	DirAccess.remove_absolute(PortSave.path_of(PortSave.AUTO) + ".old")
	var t := PortTitle.open(root, data, none)
	_say(t.list.texts[2][2] and not t.list.texts[0][2], "with nothing else, Load can be chosen at the title and Continue cannot")
	t.free()


## Opens the title and presses through all that it says; the texts.
func _said(mods: Mods) -> Array:
	var t := PortTitle.open(root, data, mods)
	var out := []
	for i in 40:
		await process_frame
		if t.above is PortQuestion:
			out.append((t.above as PortQuestion).text)
			t.act("yes")
	t.free()
	await process_frame
	return out


## A damaged saved game whose backup steps in, and a mod with mistakes: said once.
func _told() -> void:
	var f := _game()
	f.set_physics_process(false)
	var d := PortSave.take(f)
	f.free()
	PortSave.write(3, d)
	PortSave.write(3, d)
	FileAccess.open(PortSave.path_of(3), FileAccess.WRITE).store_string("{ cut")
	for x: Array in [["textures/key.png", "no picture"], ["rooms/a3.json", "{ \"hide\": ["]]:
		var path := HERE.path_join("mods/bright walls").path_join(x[0])
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		FileAccess.open(path, FileAccess.WRITE).store_string(x[1])
	await _said(none)                                    # what the data folder lacks is said once
	_say(not FileAccess.file_exists(PortSave.path_of(3) + ".damaged"), "a check's title changes nothing by itself")
	(load("res://port/title.gd") as Script).set("tried", true)
	Engine.print_error_messages = false                    # the mistakes are named, as they should be
	var mods := Mods.new(HERE.path_join("mods"), false)
	var first := await _said(mods)
	Engine.print_error_messages = true
	_say(first.any(func(s: String) -> bool: return "No. 3" in s and str(d.date).left(16) in s), "a damaged saved game and its backup are told: %s" % [first])
	_say(first.any(func(s: String) -> bool: return "bright walls" in s and "rooms/a3.json" in s and "textures/key.png" in s), "and which mod has mistakes in which files")
	_say(not PortSave.read_file(PortSave.path_of(3)).is_empty() and FileAccess.get_file_as_string(PortSave.path_of(3) + ".damaged") == "{ cut" and FileAccess.file_exists(PortSave.path_of(3) + ".old"),
			"the backup stands in its place, the damaged file beside it")
	var again := await _said(mods)
	_say(first.size() == 2 and again == [], "at the next title nothing of it any more: %s" % [again])
	FileAccess.open(PortSettings.kept_in, FileAccess.WRITE).store_string("{ \"music\": 3, cut")
	PortSettings._known = false
	Engine.print_error_messages = false
	first = await _said(none)
	PortSettings.change("noises", 7)
	again = await _said(none)
	Engine.print_error_messages = true
	_say(first.any(func(s: String) -> bool: return "settings" in s) and again == [], "a damaged file of the settings is told once: %s, then %s" % [first, again])
	_say(FileAccess.get_file_as_string(PortSettings.kept_in + ".damaged") == "{ \"music\": 3, cut", "and lies beside the new one")
	PortSettings.change("noises", 10)
	(load("res://port/title.gd") as Script).set("tried", false)


## One page of a message with a voice, by itself.
func _page(setting: int, voice: bool, more := {}) -> Array:
	PortSettings.now["speech"] = setting
	var m := PortMessage.new()
	root.add_child(m)
	m.look(data, none)
	m.set("portrait", func(_page: int) -> int: return 0)
	var sound := Voice.new()
	m.sound = sound
	var page := {who = 1, text = "Good day", wait = 30, key = true, till = true, sounds = [[1, 2]]}
	if voice:
		page.voice = 1
	page.merge(more, true)
	m.start(1, [[1], [page]], func(_who: int) -> String: return "Jack", 1)
	return [m, sound]


## Letters of what is said that stand on the screen.
func _letters(m: PortMessage) -> int:
	return m._look._lines.reduce(func(all: int, p: PortFlat.Piece) -> int: return all + mini(p.seen if p.seen >= 0 else 999, p.text.length()), 0) if m._look else m._text.text.length()


## "Voice + Text", "Text Only" and "Voice Only" as the original has them.
func _voices() -> void:
	var plain := PortMessage.new()
	var there := "portrait" in plain
	plain.free()
	if not there:
		_say(false, "there is no setting of the voices")
		return
	for x: Array in [["Voice + Text", 0, 1, 1, true], ["Text Only", 1, 0, 0, true], ["Voice Only", 2, 1, 1, false]]:
		var both := _page(x[1], true)
		var m: PortMessage = both[0]
		for i in 25:
			m.step(false)
		_say(both[1].asked == x[2] and both[1].noises == x[3] and (_letters(m) == 8) == x[4], "%s, a line with a voice: voice %d, other sound %d, %d letters" % [x[0], both[1].asked, both[1].noises, _letters(m)])
		for i in 75:
			m.step(false)
		if x[1] == 1:
			_say(not m.up, "   and it goes when its own time is over")
		else:
			m.step(true)
			_say(m.up == (x[1] == 2), "   the button in the middle of the voice: the line %s" % ["stays" if m.up else "goes"])
			if x[1] == 2:
				_say(m._look == null or not m._look._waits, "   no sign that a button goes on")
				both[1].speaks = false
				var n := 0
				while m.up and n < 200:
					m.step(false)
					n += 1
				_say(n > 40 and n < 46, "   after its end the page goes in 42 rounds: %d" % n)
		m.free()
		both[1].free()
	var quiet := _page(2, false)
	for i in 25:
		quiet[0].step(false)
	_say(_letters(quiet[0]) == 8, "Voice Only, a line without a voice: its text is there")
	quiet[0].free()
	quiet[1].free()
	var asks := _page(2, true, {text = "Yes\nNo", choices = 2, wait = -1})
	asks[0].step(false)
	_say(asks[0]._shown == 6 and not asks[0]._unseen, "Voice Only, a question: it is there")
	asks[0].free()
	asks[1].free()
	PortSettings.now["voices"] = 0
	var mute := _page(2, true)
	_say(not mute[0]._unseen, "Voice Only without loudness: the text is there")
	mute[0].free()
	mute[1].free()
	PortSettings.now["voices"] = 10
	PortSettings.now["speech"] = 0
	PortPage.look(data, none)
	var page := PortSettings.new()
	root.add_child(page)
	page.list.at = PortSettings.lines().map(func(l: Array) -> String: return l[0]).find("speech")
	var seen := []
	for by in [-1, -1, 1, 1, 1]:
		page._sideways(by)
		seen.append(page.list.texts[page.list.at][1])
	_say(seen == ["< Voice Only >", "< Voice Only >", "< Voice + Text >", "< Text Only >", "< Text Only >"], "the page has the three in the original's order: %s" % [seen])
	page.free()
	PortSettings.change("speech", 0)


## The settings stand between the title and a new game.
func _new_game() -> void:
	var t := PortTitle.open(root, data, none)
	if t.stage:
		t.stage.at_once()
	for i in 40:
		await process_frame
	var fields := func() -> Array: return root.get_children().filter(func(n: Node) -> bool: return n is PortField and not n.is_queued_for_deletion())
	t.list.at = 1
	t.act("yes")
	await process_frame
	_say(t.above is PortSettings and fields.call() == [], "New game opens the settings and begins nothing yet")
	t.act("no")
	await process_frame
	_say(is_instance_valid(t) and t.above == null and fields.call() == [], "circle: back at the title")
	if is_instance_valid(t) and fields.call() == []:
		t.act("yes")
		await process_frame
		t.act("up")                                      # from the first line to the last
		t.act("yes")
	await process_frame
	await process_frame
	_say(fields.call().size() == 1 and fields.call()[0].people.scene == 500 and not is_instance_valid(t), "the last line begins the game")
