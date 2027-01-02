extends SceneTree
## Does with the port what a recording did with the original, to lay both beside each other:  -s port/beside_check.gd -- FOLDER-of-saved-games NUMBER FOLDER "STEP STEP .." [SETTINGS]
## Goes on with that saved game of the original (0 = the first). Steps: b:BUTTON[:seconds] presses a button and waits, w:SECONDS waits, p:NAME keeps the picture and the list of the pieces,
## f:SECONDS starts the fight of result_trial.gd and, after so long, wins it, r:ROOM goes there, k:SECONDS only starts it and waits until its menu may open, s:HOW,FROM,TO:SECONDS opens the shop (8 buying, 9 selling), g:X,Z puts the leader there, y:DEGREES turns him, m:X,Y puts the mouse there (parts of the picture, 0 to 1), c clicks, h:BUTTON:SECONDS holds a button. SETTINGS: NAME=VALUE with commas: flag HEX=VALUE, money=, thingN=how many.

var failed := 0  # how many tests failed
var folder := ""  # where the pictures go
var field: PortField  # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Loads the game, does the steps, ends.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	folder = args[2]
	DirAccess.make_dir_recursive_absolute(folder)
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortSave.folder = "user://beside_check"
	PortSave.cards = args[0]
	field = PortSave.go_on(root, PortSaveOriginal.read(PortSaveOriginal.files(args[0])[int(args[1])], data), data, Mods.new(data.path_join("../mods"), false))
	for one in (args[4] if args.size() > 4 else "").split(",", false):
		_setting(one.get_slice("=", 0), int(one.get_slice("=", 1)))
	await _wait(1.0)
	for one in args[3].split(" ", false):
		await _step(one)
	print(preload("res://port/verdict.gd").line("beside_check", args[3].split(" ", false).size(), failed, "steps"))
	OS.kill(OS.get_process_id())


## One of the settings: what is called `name` becomes v.
func _setting(name: String, v: int) -> void:
	if name == "money":
		PortRecords.set_value(field.state, field.data, field.state.leads, 6, v)  # value 6 = dagols
	elif name.begins_with("var"):
		field.state.vars[int(name.trim_prefix("var"))] = v
	elif name.begins_with("thing"):
		field.state.things[1][int(name.trim_prefix("thing"))] = v
	else:
		field.state.flags[name.hex_to_int()] = v


## Lets the game run for so many seconds of 60 rounds.
func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60):
		await physics_frame


## One step, as told at the top.
func _step(one: String) -> void:
	var what := one.split(":")
	match what[0]:
		"b", "h":
			var hold := float(what[2]) if what[0] == "h" else 0.1
			_key(what[1], true)
			await _wait(hold)
			_key(what[1], false)
			await _wait(float(what[2]) if what.size() > 2 and what[0] == "b" else 0.8)
		"w":
			await _wait(float(what[1]))
		"r":
			field.enter(what[1], 0)
		"g":
			field.jack.at.x = float(what[1].get_slice(",", 0))
			field.jack.at.z = float(what[1].get_slice(",", 1))
		"f", "k":
			PortResultTrial.begin(field)
			for i in 600:
				await physics_frame
				if field.fight:
					break
			await _wait(float(what[1]))
			if what[0] == "k":
				while not PortFightMenu.may_open(field):
					await physics_frame
				return
			PortResultTrial.fill(field)
			field.press_talk()
			while not field.showing or field.showing.stage < PortResultShow.CHEER:
				await physics_frame
		"s":
			var n := Array(what[1].split(",")).map(func(x: String) -> int: return int(x))
			field._show_page(PortShopPage.open(field, n[0], n[1], n[2]))
			await _wait(float(what[2]))
		"m", "c":
			var e: InputEventMouse = InputEventMouseMotion.new() if what[0] == "m" else InputEventMouseButton.new()
			if what[0] == "m":
				_mouse = Vector2(float(what[1].get_slice(",", 0)), float(what[1].get_slice(",", 1))) * Vector2(root.size)
			e.position = _mouse
			e.global_position = _mouse
			if e is InputEventMouseButton:
				e.button_index = MOUSE_BUTTON_LEFT
				e.pressed = true
			Input.parse_input_event(e)
			await _wait(0.5)
		"p":
			await RenderingServer.frame_post_draw
			var saved := root.get_texture().get_image().save_png(folder.path_join(what[1] + ".png"))
			var wrong := PortPageList.write(field.page as PortPage, folder.path_join(what[1] + ".json"), field.showing._drawn.flat if field.showing and field.showing._drawn else null)
			if saved != OK or wrong:
				failed += 1
				if saved != OK:
					print("WRONG: picture ", what[1], ": ", error_string(saved))
				if wrong:
					print("WRONG: the list is not written, ", wrong)
			else:
				print("picture ", what[1])

var _mouse := Vector2.ZERO  # where the mouse of this check is


## Presses or lets go of the key that stands for a button of the controller. On a page the key of the circle means yes, so "back" has to be another one.
func _key(button: String, down: bool) -> void:
	var e := InputEventKey.new()
	if button == "-":
		return
	var name := button if button in PortPad.KEYS else button.to_lower()
	e.physical_keycode = KEY_BACKSPACE if name == "circle" and field.page else PortPad.KEYS[name][-1 if name in ["up", "down", "left", "right"] else 0]
	e.keycode = e.physical_keycode
	e.pressed = down
	Input.parse_input_event(e)
