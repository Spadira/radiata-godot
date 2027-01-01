extends SceneTree
## Mouse, keyboard, controller and our own settings where they meet:  --headless -s port/own_hands_check.gd [-- FILE.png: a picture of the message over a running game, needs a window]
## "Restore defaults" while turbo runs, full screen from inside a page, keys with Alt or Ctrl, a trigger whose controller is pulled out, the file of the settings, and clicks on lines that do not have the cursor.
## The events are real ones, through Input. Its settings lie in a file of their own.

const PAD := 7                                # number of a controller that is not there
const KEPT := "user://own_hands_settings.json"  # the settings of this check
const NO_FOLDER := "user://own_hands_no_folder"  # a plain file, so that nothing can be written into it

var wrong := 0  # how many tests failed


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	PortSettings.kept_in = KEPT
	_go()


## One test: prints what came out, and what should have.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## An event as if it came from the player, and a picture for what it does.
func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await process_frame


## A key goes down, comes again `echoes` times and goes up; alt: with Alt held.
func _key(k: Key, alt := false, echoes := 0) -> void:
	for i in echoes + 2:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.alt_pressed = alt
		e.pressed = i <= echoes
		e.echo = i > 0 and e.pressed
		await _send(e)


## A key goes down (on) or up while the keys named in `with` are held: "Alt", "Ctrl", "Shift", also several.
func _hold(k: Key, on: bool, with := "") -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = on
	e.alt_pressed = "Alt" in with
	e.ctrl_pressed = "Ctrl" in with
	e.shift_pressed = "Shift" in with
	await _send(e)


## A left click there, in points of the picture. No movement of the mouse comes before it.
func _click(at: Vector2) -> void:
	for on: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = on
		e.position = root.get_final_transform() * at
		e.global_position = e.position
		await _send(e)


## The right trigger is pulled this far, 0 to 1: the event alone, as pad.gd is asked about it.
func _pull(x: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = JOY_AXIS_TRIGGER_RIGHT
	e.axis_value = x
	e.device = PAD
	return e


## The middle of line n of a page on the screen, drawn by the game's parts or plain.
func _line(p: PortPage, n: int) -> Vector2:
	if not p.picture:
		return p.list._lines[n - p.list.first].get_global_rect().get_center()
	var look := p.picture
	var on: Array = look.spots[n]
	var q := (on[0] as PortFlat.Thing).part(on[1])
	return (look._under_it(on) + Vector2(q.size.x * absf(q.scale.x) / 2, q.size.y * absf(q.scale.y) - 17)) * look.unit() + look.size / 2


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	if OS.get_cmdline_user_args():
		await process_frame
		await _picture(OS.get_cmdline_user_args()[0])
		OS.kill(OS.get_process_id())
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS      # without a screen the window has 64 x 64 points
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.content_scale_size = Vector2i(1280, 720)
	await process_frame
	PortPad.begin()                                      # before any page, as in a real game
	await process_frame
	_file()
	await _reset()
	await _full_screen("plain")
	_trigger()
	await _no_file("plain")
	await _clicks("plain")
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortPage.look(data, Mods.new(data.path_join("../mods"), false))
	if PortLook.have():
		await _full_screen("drawn")
		await _no_file("drawn")
		await _clicks("drawn")
	await _with_others("page")
	await _game(data)
	DirAccess.remove_absolute(KEPT)
	print("own_hands_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Reads the settings as at the start of the game, from a file with this text; null = without a file.
func _read(text: Variant) -> Dictionary:
	DirAccess.remove_absolute(KEPT)
	if text != null:
		FileAccess.open(KEPT, FileAccess.WRITE).store_string(text)
	PortSettings._known = false
	PortSettings.now = PortSettings.USUAL.duplicate()
	PortSettings._read()
	return PortSettings.now.duplicate()


## No file, an empty one, and one with values: what is in force, and that reading alone writes nothing.
func _file() -> void:
	tell("no file: the usual settings", _read(null), PortSettings.USUAL)
	tell("and reading makes none", FileAccess.file_exists(KEPT), false)
	tell("an empty file: the usual settings", _read(""), PortSettings.USUAL)
	tell("and it stays empty", FileAccess.get_file_as_string(KEPT), "")
	tell("a file with values", _read('{"music":4,"turbo":8,"vsync":false}'), PortSettings.USUAL.merged({music = 4, turbo = 8, vsync = false}, true))
	_read(null)


## The file cannot be written, because a plain file stands where its folder should be: the new value counts, the open page says so, and once writing works again it says nothing any more. how: the look.
func _no_file(how: String) -> void:
	FileAccess.open(NO_FOLDER, FileAccess.WRITE).store_string("no folder")
	PortSettings.kept_in = NO_FOLDER + "/settings.json"
	PortSettings.change("music", 3)                      # without a page nobody can be told yet
	tell("%s: the value counts although it is not saved" % how, PortSettings.now.music, 3)
	var page := PortSettings.new()
	root.add_child(page)
	await process_frame
	tell("%s: the page opened later says so" % how, page._about.text.contains("not be saved"), true)
	PortSettings.change("music", 4)
	tell("and after the next change", [PortSettings.now.music, page._about.text.contains("not be saved")], [4, true])
	if page.picture:
		await process_frame
		tell("the drawn page shows it", (page.picture as PortLookLines)._told.text.contains("not be saved"), true)
	PortSettings.kept_in = KEPT
	PortSettings.change("music", 10)
	tell("saved again: no word of it", page._about.text.contains("not be saved"), false)
	tell("and it is in the file, with nothing left beside it", [JSON.parse_string(FileAccess.get_file_as_string(KEPT)).music, FileAccess.file_exists(KEPT + ".new")], [10.0, false])
	page.close(null)
	await process_frame
	DirAccess.remove_absolute(NO_FOLDER)


## "Restore defaults" sets back the speed too, when turbo runs, and leaves the usual speed alone when it does not.
func _reset() -> void:
	for on: bool in [true, false]:
		PortSettings.change("turbo", 8)
		PortTurbo.turn(on)
		var fast := 8 if on else 1
		tell("turbo %s: rounds in a second" % ("on" if on else "off"), Engine.physics_ticks_per_second, 60 * fast)
		var page := PortSettings.new()
		root.add_child(page)
		await process_frame
		page._chosen(PortSettings.lines().size() + 1)
		fast = int(PortSettings.USUAL.turbo) if on else 1
		tell("after Restore defaults: rounds in a second", Engine.physics_ticks_per_second, 60 * fast)
		tell("and at most in one picture", Engine.max_physics_steps_per_frame, PortTurbo.most(fast) if on else 3)
		tell("turbo itself is as before", PortTurbo.on, on)
		tell("all settings are the usual ones, in the file too", [PortSettings.now, JSON.parse_string(FileAccess.get_file_as_string(KEPT)).turbo], [PortSettings.USUAL, float(PortSettings.USUAL.turbo)])
		page.close(null)
		await process_frame
	PortTurbo.turn(false)


## Alt+Enter and F11 switch full screen from inside a page, a question and the pause, once for each press, and confirm nothing; Enter alone still confirms. how: the look, for the lines of the result.
func _full_screen(how: String) -> void:
	for with: String in ["Alt+Enter", "F11"]:
		var page := PortSettings.new()
		root.add_child(page)
		await process_frame
		page.list.at = 1                                 # V-Sync
		page.list.draw_up()
		var before: Array = [PortSettings.now.vsync, PortSettings.now.full_screen]
		await _press_for(with)
		tell("%s settings, %s: V-Sync stays, full screen changes" % [how, with], [PortSettings.now.vsync, PortSettings.now.full_screen], [before[0], not before[1]])
		await _press_for(with)
		tell("again: back", [PortSettings.now.vsync, PortSettings.now.full_screen], before)
		page.close(null)
		await process_frame
		var q := PortQuestion.ask("Sure?", ["Yes", "No"])
		var answers := []
		q.closed.connect(func(a: Variant) -> void: answers.append(a))
		root.add_child(q)
		await process_frame
		await _press_for(with)
		tell("%s question, %s: not answered, full screen changes" % [how, with], [answers, PortSettings.now.full_screen], [[], not before[1]])
		if not answers:
			await _key(KEY_ENTER)
		tell("Enter alone answers", answers, [0])
		var pause := PortPause.new()
		root.add_child(pause)
		await process_frame
		await _press_for(with)
		tell("%s pause, %s: it stays, full screen changes back" % [how, with], [is_instance_valid(pause) and not pause.is_queued_for_deletion(), PortSettings.now.full_screen], [true, before[1]])
		if is_instance_valid(pause):
			pause.close(null)
		await process_frame


## The keys for full screen by name, held long enough to come again twice.
func _press_for(with: String) -> void:
	await _key(KEY_ENTER if with == "Alt+Enter" else KEY_F11, with == "Alt+Enter", 2)


## With Alt or Ctrl held no key answers a question, with Shift it does. how: a word for the lines of the result.
func _with_others(how: String) -> void:
	for with: String in ["Alt", "Ctrl", "Alt+Ctrl", "Shift", ""]:
		for k: Key in [KEY_E, KEY_SPACE, KEY_ESCAPE]:
			var q := PortQuestion.ask("Sure?", ["Yes", "No"])
			var answers := []
			q.closed.connect(func(a: Variant) -> void: answers.append(a))
			root.add_child(q)
			await process_frame
			await process_frame
			await _hold(k, true, with)
			await _hold(k, false, with)
			tell("%s: %s with '%s'" % [how, OS.get_keycode_string(k), with], answers, [] if "Alt" in with or "Ctrl" in with else [-1 if k == KEY_ESCAPE else 0])
			if not answers:
				q.close(null)
			await process_frame


## A running game without a window over it: keys with Alt or Ctrl open nothing, start no turbo and are not held; what was held before goes on.
func _game(data: String) -> void:
	var field := PortField.new()
	root.add_child(field)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		tell("a game to try it in", false, true)
		return
	for i in 300:                                        # it gets bright first
		await physics_frame
		if field.people.dark <= 0:
			break
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	await process_frame
	for with: String in ["Alt", "Ctrl"]:
		for k: Key in [KEY_T, KEY_P, KEY_TAB, KEY_F6]:
			await _hold(k, true, with)
			tell("game: %s with %s: page, turbo" % [OS.get_keycode_string(k), with], [field.page != null, PortTurbo.on], [false, false])
			await _hold(k, false, with)
			if field.page:
				field.page.close(null)
			field.page = null
			PortTurbo.turn(false)
		await _hold(KEY_C, true, with)
		tell("game: C with %s does not count as held" % with, PortPad.down("L1"), false)
		await _hold(KEY_C, false, with)
		await _hold(KEY_W, true)
		await _hold(KEY_ALT if with == "Alt" else KEY_CTRL, true, with)
		tell("game: W was held before %s came: he walks on" % with, PortPad.down("up"), true)
		await _hold(KEY_ALT if with == "Alt" else KEY_CTRL, false)
		await _hold(KEY_W, false)
		tell("game: and let go he stands", PortPad.down("up"), false)
	await _hold(KEY_C, true, "Shift")
	tell("game: C with Shift is held", PortPad.down("L1"), true)
	await _hold(KEY_C, false, "Shift")
	PortTurbo.turn(true)
	await create_timer(0.5).timeout
	await _hold(KEY_F6, true, "Alt")
	await _hold(KEY_F6, false)                           # Alt was let go first
	tell("game: turbo runs on after Alt+F6", PortTurbo.on, true)
	PortTurbo.turn(false)
	await _hold(KEY_P, true)
	await _hold(KEY_P, false)
	tell("game: P alone pauses", field.page is PortPause, true)
	if field.page:
		field.page.close(null)
		field.page = null
	await process_frame
	await _told_once(field)


## The settings cannot be saved while a game runs and no page is open: a line over the picture says so at the first change, not again at the next ones, and anew only after it has worked in between.
func _told_once(field: PortField) -> void:
	FileAccess.open(NO_FOLDER, FileAccess.WRITE).store_string("no folder")
	var words := field._tell._words
	var seen := []
	for folder: String in [NO_FOLDER, NO_FOLDER, NO_FOLDER, "", NO_FOLDER]:      # "" = this time it can be saved
		PortSettings.kept_in = folder + "/settings.json" if folder else KEPT
		words.text = ""
		field._tell._left = 0
		await _key(KEY_F11)
		await process_frame
		seen.append(field._tell.visible and words.text.contains("not be saved"))
	tell("game: the message comes at the 1st failure and after a success", seen, [true, false, false, false, true])
	PortSettings.kept_in = KEPT
	PortSettings.change("full_screen", false)
	DirAccess.remove_absolute(NO_FOLDER)


## A picture of that message for people. No key is pressed and no other test runs, because with a window F11 really switches the screen.
func _picture(to: String) -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortPage.look(data, Mods.new(data.path_join("../mods"), false))
	var field := PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	await create_timer(5).timeout                        # it gets bright first
	FileAccess.open(NO_FOLDER, FileAccess.WRITE).store_string("no folder")
	PortSettings.kept_in = NO_FOLDER + "/settings.json"
	PortSettings.change("battle", 1)                     # as SELECT held in a fight does
	await create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(to)
	DirAccess.remove_absolute(NO_FOLDER)


## A trigger that is held while its controller is pulled out counts again once the controller is back. Without that it counts once until it is let go.
func _trigger() -> void:
	tell("a trigger pulled", PortPad.pressed(_pull(1)), "R2")
	tell("still held: no second press", PortPad.pressed(_pull(0.9)), "")
	Input.joy_connection_changed.emit(PAD + 1, false)
	tell("another controller is pulled out: still none", PortPad.pressed(_pull(1)), "")
	Input.joy_connection_changed.emit(PAD, false)
	Input.joy_connection_changed.emit(PAD, true)
	tell("pulled out, put in again and pulled anew", PortPad.pressed(_pull(1)), "R2")
	PortPad.pressed(_pull(0))
	tell("let go and pulled", PortPad.pressed(_pull(1)), "R2")
	PortPad.pressed(_pull(0))


## A click takes the line it lies on, wherever the cursor was, and moves the cursor there; a pale line is only refused. how: the look, for the lines of the result.
func _clicks(how: String) -> void:
	# [answers, line with the cursor, line clicked, what comes of it]
	for t: Array in [[["Yes", "No"], 1, 0, [0]], [["Yes", "No"], 0, 1, [1]], [["Yes", "No"], 0, 0, [0]],
			[[["Use", "", false], "Discard"], 1, 0, []], [[["Use", "", false], "Discard"], 0, 1, [1]]]:
		var q := PortQuestion.ask("Sure?", t[0], t[1])
		var answers := []
		q.closed.connect(func(a: Variant) -> void: answers.append(a))
		root.add_child(q)
		for i in 40:                                     # the drawn one comes in first
			await process_frame
		await _click(_line(q, t[2]))
		tell("%s question, cursor on %d, click on %d%s" % [how, t[1], t[2], "" if t[3] else " (pale)"], answers, t[3])
		if not answers:
			tell("the cursor is where the click was", q.list.at, t[2])
			q.close(null)
		await process_frame
	var page := PortSettings.new()
	root.add_child(page)
	for i in 40:
		await process_frame
	var before: Array = [PortSettings.now.vsync, PortSettings.now.voices]
	page.list.at = PortSettings.lines().map(func(l: Array) -> String: return l[0]).find("voices")
	page.list.draw_up()                                  # seven lines are seen at once, V-Sync among them
	page._moved()
	await process_frame
	await _click(_line(page, 1))                         # V-Sync
	tell("%s settings, cursor on Voice volume, click on V-Sync" % how, [PortSettings.now.vsync, PortSettings.now.voices, page.list.at], [not before[0], before[1], 1])
	PortSettings.change("vsync", before[0])
	page.close(null)
	await process_frame
