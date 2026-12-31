extends SceneTree
## The choice of sides (516.2) with real presses: each answer once by the direction buttons of a controller, once by the keyboard and once by clicks on the clouds, up to the scene that follows. The answer read before the pen must be the
## side that comes: the first leads to 750.1, the second to 650.1.  --headless --fixed-fps 60 -s port/sides_check.gd
## The question behind it stands on paper, where the mouse has nothing to do: there the keyboard goes on. -- FOLDER, in a window: also a picture of the first question.

const SCENE := [516, 2]            # file and script
const SIDES := [[750, 2], [650, 1]]      # what follows each answer: the scene, and the side in SIDE
const SIDE := [0x305, 2]           # story flags of the side: 1 people, 2 the others
const PAD := 7                     # number of the made-up controller
const TAPS := 5                    # rounds between two presses of somebody in a hurry
const LONGEST := 6000             # rounds until the next scene must be there

var _wrong := 0                    # results that are not as they should be


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Both answers with both hands.
func _go() -> void:
	PortField.silent = true
	PortPad.made_up.append(PAD)
	await process_frame
	for hand: String in ["controller", "keyboard", "mouse"]:
		for k in SIDES.size():
			await _play(hand, k)
	await _taps()
	print("sides_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## The scene from its beginning; the first question gets answer k, all behind it the first one.
func _play(hand: String, k: int) -> void:
	var f := PortField.new()
	root.add_child(f)
	f.fights = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	f.start(data, Mods.new(data.path_join("../mods"), false), "2f2", 1)
	f.hand_out()
	for i in 30:
		await physics_frame
	var m := f.people.message
	var heard := []
	m.answered.connect(func(which: int) -> void: heard.append(which))
	f.people.play_scene(SCENE[0], SCENE[1])
	var read := []                                       # what stood before the pen at each press
	for i in LONGEST:
		await physics_frame
		if f.people.scene in [SIDES[0][0], SIDES[1][0]]:
			break
		if not m.up or m._slides_out or i % 10:
			continue
		if m._choices() and m._deaf <= 0:
			var to := 1 if read else k + 1
			if not read and k == 1 and hand == "controller" and OS.get_cmdline_user_args():
				await _picture()
			if hand == "mouse" and m._look._clouds.up():
				read.append(m.answers()[to - 1])
				await _click(m, to)
				continue
			if m._choice != to:
				await _press("keyboard" if hand == "mouse" else hand, "down" if m._choice < to else "up")      # the question behind it begins at its second answer and stops at both ends
				continue
			read.append(m.answers()[m._choice - 1])
		await _press("keyboard" if hand == "mouse" else hand, "cross")
	var all := "%s, answer %d" % [hand, k + 1]
	print("       %s: read %s, heard %s, scene %d, side %d" % [all, read, heard, f.people.scene, f.state.flag(SIDE[0], SIDE[1])])
	_tell("%s: the script hears it" % all, heard[0] if heard else 0, k + 1)
	_tell("%s: the scene behind it" % all, f.people.scene, SIDES[k][0])
	_tell("%s: the side" % all, f.state.flag(SIDE[0], SIDE[1]), SIDES[k][1])
	f.queue_free()
	await process_frame
	await process_frame


## Somebody taps cross every TAPS rounds from the beginning of the scene: the question of the sides must not hear it in its first DEAF rounds, and hears the first press behind them.
func _taps() -> void:
	var f := PortField.new()
	root.add_child(f)
	f.fights = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	f.start(data, Mods.new(data.path_join("../mods"), false), "2f2", 1)
	f.hand_out()
	for i in 30:
		await physics_frame
	var m := f.people.message
	var heard := []
	m.answered.connect(func(which: int) -> void: heard.append(which))
	f.people.play_scene(SCENE[0], SCENE[1])
	var asked := 0                                       # rounds since the question is there
	var taps := 0                                        # presses since then
	for i in LONGEST:
		if i % TAPS < 2:                                 # down in one round, up in the next
			var e := InputEventJoypadButton.new()
			e.button_index = JOY_BUTTON_A
			e.device = PAD
			e.pressed = i % TAPS == 0
			taps += int(e.pressed and asked > 0)
			Input.parse_input_event(e)
			Input.flush_buffered_events()
		await physics_frame
		if heard:
			break
		asked += int(m.up and m._choices() > 0)
	print("       cross tapped every %d rounds: answer %s after %d rounds and %d presses" % [TAPS, heard, asked, taps])
	_tell("tapped: some presses fell into the first rounds", taps > 1, true)
	_tell("tapped: nothing is heard in the first %d rounds" % int(PortMessage.DEAF), asked >= int(PortMessage.DEAF), true)
	_tell("tapped: the first press behind them counts", asked <= int(PortMessage.DEAF) + TAPS + 1, true)
	f.queue_free()
	await process_frame
	await process_frame


## One short press, down and up again.
func _press(hand: String, button: String) -> void:
	for on: bool in [true, false]:
		var e: InputEvent
		if hand == "keyboard":
			e = InputEventKey.new()
			e.keycode = {down = KEY_DOWN, up = KEY_UP, cross = PortPad.KEYS["cross"][0]}[button]
			e.physical_keycode = e.keycode
		else:
			e = InputEventJoypadButton.new()
			e.button_index = {down = JOY_BUTTON_DPAD_DOWN, up = JOY_BUTTON_DPAD_UP, cross = JOY_BUTTON_A}[button]
			e.device = PAD
		e.pressed = on
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await physics_frame
		await physics_frame


## A click of the left button on cloud n, a little below its middle, where the next one does not cover it.
func _click(m: PortMessage, n: int) -> void:
	var c := m._look._clouds
	var at := root.get_final_transform() * (c._flat.size / 2 + (c._clouds[n - 1].place + Vector2(128, 74)) * c._flat.unit())
	for on: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = e.position
		e.pressed = on
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await physics_frame
		await physics_frame


## The picture as it is once the clouds stand, into the folder given.
func _picture() -> void:
	for i in 70:
		await physics_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join("scene_%d_%d.png" % SCENE))


## One result: what is, and what it should be.
func _tell(what: String, got: Variant, want: Variant) -> void:
	_wrong += int(got != want)
	print("%s  %s: %s%s" % ["right" if got == want else "WRONG", what, got, "" if got == want else ", should be %s" % [want]])
