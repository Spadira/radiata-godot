extends SceneTree
## The game from its title on, played with a made-up controller and keyboard:  --headless -s port/play_check.gd
## Menus by direction buttons and stick with repeats, one press for one page, dead zone of the original, triggers, twins, controllers that come and go, settings that are kept, no notes for tests.

const PAD := 7  # number of the made-up controller

var wrong := 0  # how many tests failed
var _data := ""  # folder of the converted data


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints what came out, and what should have.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## A button of a controller goes down or up.
func _button(b: JoyButton, on: bool, pad := PAD) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = on
	e.device = pad
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## Waits until the hand has come to its line: no button counts while it is on its way (Menu_Update).
func _hand() -> void:
	for i in 40:
		await process_frame


## Down and up.
func _tap(b: JoyButton) -> void:
	_button(b, true)
	await process_frame
	_button(b, false)
	await process_frame


## A stick or trigger is pushed to x, -1 to 1.
func _axis(a: JoyAxis, x: float, pad := PAD) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = x
	e.device = pad
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## A key goes down and up.
func _key(k: Key) -> void:
	for on: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.pressed = on
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await process_frame


## So many rounds.
func _rounds(n: int) -> void:
	for i in n:
		await physics_frame


## Start while the music fades: the fade waits and goes on where it was. Then out of a pause to the title, in the middle of a fade: the title is as loud as ever and has its music. The game is gone afterwards.
func _music_waits(field: PortField) -> void:
	var s := field.people.sound
	var whole := AudioServer.get_bus_volume_linear(0)
	field.people.scripts.runs.clear()                    # the opening orders music and films of its own
	field.people.scene_over()
	field.people.show.end_film()
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	field.enter("a3", 1)
	await _rounds(120)
	for to: String in ["again", "title"]:
		s.music(2, 6, 25000, 0, 0)
		s.back_to(2)
		await _rounds(12)
		s.music(2, 45, 25000, 90, 0)
		s.back_to(2)
		await _rounds(15)
		await _tap(JOY_BUTTON_START)
		var loud := s._now
		tell("%s: start in the middle of a fade" % to, [field.page is PortPause, s.piece, loud > 0 and loud < 6250], [true, 6, true])
		await _rounds(120)
		tell("%s: two seconds later it is as loud" % to, [s.piece, s._now], [6, loud])
		if to == "title":
			break
		await _tap(JOY_BUTTON_START)
		await _rounds(10)
		tell("again: the fade goes on where it was", field.page == null and s.piece == 6 and s._now < loud and s._now > loud * 0.6, true)
		await _rounds(100)
		tell("again: then the next piece", s.piece, 45)
	field.to_title()
	await _rounds(150)
	var titles := root.get_children().filter(func(n: Node) -> bool: return n is PortTitle)
	tell("out of a pause to the title: one title, no game", [titles.size(), is_instance_valid(field)], [1, false])
	tell("as loud as before", is_equal_approx(AudioServer.get_bus_volume_linear(0), whole), true)
	var of: PortSound = titles[0].stage.sound
	tell("its music does not hang", of.changing(), false)
	titles[0].free()
	PortPad.for_tests = true


## The player's own files that no check may write: each with its text and the second it was written in.
func _of_player() -> Dictionary:
	var all := {}
	for path: String in ["user://settings.json", "user://saves/autosave.json"]:
		all[path] = [FileAccess.get_file_as_string(path), FileAccess.get_modified_time(path)] if FileAccess.file_exists(path) else []
	return all


## From the title through settings, a new game, pause, menu and a fight. Its settings and saved games are its own; those of the player are not touched.
func _go() -> void:
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	var theirs := _of_player()
	PortPad.made_up = [PAD]
	PortSettings.kept_in = "user://play_settings.json"
	DirAccess.remove_absolute(PortSettings.kept_in)      # of a run that was stopped
	PortSave.folder = "user://play_check"
	PortSave.cards = "user://no_card"
	var title := PortTitle.open(root, _data, Mods.new(_data.path_join("../mods"), false))
	await process_frame
	await process_frame
	var lacks := PortKnown.missing(_data)
	tell("the title says what is missing in the data, if anything is", title.above is PortQuestion, lacks != "")
	if lacks:
		print("       ", lacks)
		await _tap(JOY_BUTTON_A)
		await process_frame
		tell("and goes on after it", title.above == null, true)
	var list := title.list
	list.at = 1
	await _tap(JOY_BUTTON_DPAD_DOWN)
	tell("one press of down moves one line", list.at, 2)
	await _tap(JOY_BUTTON_DPAD_UP)
	tell("and up again", list.at, 1)
	for pushed: float in [0.3, 0.85, 1.0]:                # 32 of 128 is nothing, and 60 of the 90 beyond count as the button
		list.at = 1
		_axis(JOY_AXIS_LEFT_Y, pushed)
		await process_frame
		await process_frame
		tell("stick %.2f down counts as the button" % pushed, list.at == 2, pushed > 0.72)
		_axis(JOY_AXIS_LEFT_Y, 0)
		await process_frame
	list.at = 0
	var moves := []
	_button(JOY_BUTTON_DPAD_DOWN, true)
	var t := 0.0
	var was := 0
	while moves.size() < 6 and t < 2:
		await process_frame
		t += root.get_process_delta_time()
		if list.at != was:
			was = list.at
			moves.append(t)
	_button(JOY_BUTTON_DPAD_DOWN, false)
	await process_frame
	var gaps := []
	for i in range(1, moves.size()):
		gaps.append(moves[i] - moves[i - 1])
	print("       held: again after %s" % [gaps.map(func(g: float) -> String: return "%.3f" % g)])
	tell("held: again after about 0.2 s, then every 0.05 s", gaps.size() > 3 and absf(gaps[0] - 0.2) < 0.04 and absf(gaps[3] + gaps[2] - 0.1) < 0.05, true)

	list.at = 3
	await _tap(JOY_BUTTON_A)
	tell("cross opens the settings", title.above is PortSettings, true)
	var page := title.above as PortSettings
	var before: bool = PortSettings.now.vibration
	page.list.at = PortSettings.lines().map(func(l: Array) -> String: return l[0]).find("vibration")
	await _hand()
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	tell("right switches vibration", PortSettings.now.vibration, not before)
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(PortSettings.kept_in))
	tell("and it is kept", saved.vibration, not before)
	page.list.at = PortSettings.lines().map(func(l: Array) -> String: return l[0]).find("music")
	PortSettings.change("music", 10)
	await _hand()
	await _tap(JOY_BUTTON_DPAD_LEFT)
	tell("music quieter by one, on its own bus", snappedf(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("Music")), 0.01), 0.9)
	page.list.at = PortSettings.lines().size()
	await _hand()
	await _tap(JOY_BUTTON_A)
	tell("the page of the controls", page.above is PortControls and (page.above as PortControls)._by_pad, true)
	await _key(KEY_F9)
	await process_frame
	await _hand()
	tell("a key: it shows the keyboard", page.above is PortControls and not (page.above as PortControls)._by_pad, true)
	await _tap(JOY_BUTTON_B)
	tell("circle closes only that page", page.above == null and title.above == page, true)
	page.list.at = PortSettings.lines().size() + 1
	await _hand()
	await _tap(JOY_BUTTON_A)
	tell("default settings", PortSettings.now, PortSettings.USUAL)
	await _tap(JOY_BUTTON_B)
	tell("circle: back at the title", title.above == null and is_instance_valid(title), true)

	list.at = 1
	await _tap(JOY_BUTTON_A)
	tell("cross on New game: the settings come first", title.above is PortSettings, true)
	await _tap(JOY_BUTTON_DPAD_UP)                       # to their last line
	await _hand()
	await _tap(JOY_BUTTON_A)
	await process_frame
	var field: PortField
	for n in root.get_children():
		if n is PortField:
			field = n
	tell("cross again begins a new game", field != null, true)
	await _rounds(3)
	tell("no notes for tests in it", field._label.visible, false)
	await _key(KEY_F3)
	tell("nor by F3, in a game from the title", field._label.visible, false)
	PortPad.for_tests = true
	await _key(KEY_F3)
	await process_frame
	tell("F3 shows them", field._label.visible, true)
	await _key(KEY_F3)
	PortPad.for_tests = false
	field.people.show.film = 1                           # whatever the scene shows just now: a film runs
	await _tap(JOY_BUTTON_START)
	await _rounds(1)
	tell("start pauses a film", field.people.show.film > 0 and field.page is PortPause, true)      # a wish of the player, from there it can be skipped (2110); the original does nothing (Pause_IsAllowed 002a8cc0)
	await _tap(JOY_BUTTON_START)
	await _rounds(3)
	tell("start again: the film goes on", field.people.show.film > 0 and field.page == null, true)
	field.people.show.end_film()
	await _tap(JOY_BUTTON_START)
	field.people.held_down = -1                            # each round of the scene notes the buttons here; the clock of the day stands in this one
	var played := field.state.rounds
	var bars := [field.people.bars, field.people._bars_to]
	field.people.bars = 0.5
	field.people._bars_to = 1
	await _rounds(5)
	tell("the black bars wait in their way", field.people.bars, 0.5)
	field.people.bars = bars[0]
	field.people._bars_to = bars[1]
	tell("start: the scene stands", field.page is PortPause and field.people.held_down == -1 and field.state.rounds > played, true)
	await _tap(JOY_BUTTON_START)
	await _rounds(3)
	tell("start again: it goes on", field.page == null and field.people.held_down != -1, true)
	await _music_waits(field)

	field = PortField.new()
	field.fights = true
	root.add_child(field)
	field.start(_data, Mods.new(_data.path_join("../mods"), false), "a3", 1)
	await _rounds(5)
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	await _sticks()
	_button(JOY_BUTTON_DPAD_DOWN, true)
	await _tap(JOY_BUTTON_Y)
	tell("triangle opens the menu", field.page is PortMenu, true)
	tell("what is held since before does not move it", field.page.list.at if field.page else -1, 0)
	_button(JOY_BUTTON_DPAD_DOWN, false)
	await process_frame
	_button(JOY_BUTTON_B, true)
	await process_frame
	await _rounds(2)
	tell("circle closes it, and does not talk", field.page == null and not field._talk and not PortPad.down("circle"), true)
	_button(JOY_BUTTON_B, false)
	await process_frame
	PortPad.down("circle")
	_button(JOY_BUTTON_B, true)
	tell("pressed anew it counts", PortPad.down("circle"), true)
	_button(JOY_BUTTON_B, false)

	PortPad.made_up = [PAD, PAD + 1]                       # one controller that two devices report
	await create_timer(0.1).timeout
	field.page = null
	_button(JOY_BUTTON_START, true)
	_button(JOY_BUTTON_START, true, PAD + 1)
	await process_frame
	tell("a press that comes from two devices is one", field.page is PortPause, true)
	for pad: int in PortPad.made_up:
		_button(JOY_BUTTON_START, false, pad)
	await create_timer(0.1).timeout
	await _tap(JOY_BUTTON_A)
	tell("and cross goes on", field.page, null)
	await _rounds(2)
	tell("without a kick", field._kick or field.jack.moves.now == PortJack.KICK, false)
	_axis(JOY_AXIS_LEFT_Y, -1)
	await _rounds(3)
	tell("the stick walks", PortPad.stick().length() > 0.9, true)
	PortPad.made_up = []
	Input.joy_connection_changed.emit(PAD, false)
	await _rounds(3)
	tell("pulled out: he stands", PortPad.stick(), Vector2.ZERO)
	PortPad.made_up = [PAD]
	_axis(JOY_AXIS_LEFT_Y, 0)
	await _rounds(2)
	if PortKnown.fights_there(_data):
		await _fight(field)
	else:
		await _no_fight(field)
	tell("the settings and saved games of the player are as they were", _of_player(), theirs)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Pad_ReadSticks and Pad_Read: x of 128, less 32, at most 90; the length at most 90.
func _sticks() -> void:
	for x: Array in [[0.2, 0.0, Vector2.ZERO], [0.25, 0.0, Vector2.ZERO], [0.5, 0.0, Vector2(32 / 90.0, 0)], [0.96, 0.0, Vector2(1, 0)], [1.0, 1.0, Vector2(1, 1).normalized()]]:
		_axis(JOY_AXIS_LEFT_X, x[0])
		_axis(JOY_AXIS_LEFT_Y, x[1])
		await _rounds(2)
		tell("stick at %.2f, %.2f" % [x[0], x[1]], PortPad.stick().snappedf(0.01), (x[2] as Vector2).snappedf(0.01))
	_axis(JOY_AXIS_LEFT_Y, 0)
	_axis(JOY_AXIS_LEFT_X, 1)
	await _rounds(2)
	PortPad.stick()
	_axis(JOY_AXIS_LEFT_X, -1)
	PortPad._read = -1
	var first := PortPad.stick()
	PortPad._read = -1
	tell("swung over: nothing for one round, then the other side", [first, PortPad.stick()], [Vector2.ZERO, Vector2.LEFT])
	_axis(JOY_AXIS_LEFT_X, 0)
	var n := 0
	for x: float in [0.2, 0.6, 0.8, 1.0, 0.3, 0.9]:
		var e := InputEventJoypadMotion.new()
		e.axis = JOY_AXIS_TRIGGER_RIGHT
		e.axis_value = x
		n += int(PortPad.pressed(e) == "R2")
	tell("a trigger pulled twice is two presses", n, 2)


## Data without fights: a fight counts as won and the game goes on, and the pages of the menu can be opened.
func _no_fight(field: PortField) -> void:
	for n in 4:
		field.page = null
		var menu := PortMenu.open(field)
		field._show_page(menu)
		await process_frame
		menu._chosen(n)
		await process_frame
		await process_frame
		print("       opened: ", PortMenu.ENTRIES[n][0])
		menu.queue_free()
		await process_frame
	field.page = null
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	field.people.days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	await _rounds(60)
	tell("a fight without its data is over at once", [field.fight == null, field.people.days.fighting], [true, false])


## Buttons in a fight: camera, target, guard.
func _fight(field: PortField) -> void:
	field.hand_out()
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	field.people.days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
	await _rounds(30)
	var me := field.fight.led.actor as PortFighter
	tell("a fight; no notes in it", [field.fight != null, field._label.visible], [true, false])
	PortSettings.now.stick = 2                           # else L2 and R2 change who leads
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	var angle := field.fight.angle
	await _rounds(20)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	PortSettings.now.stick = PortSettings.USUAL.stick
	tell("R2 turns the camera, if the setting says so", absf(angle_difference(angle, field.fight.angle)) > 0.2, true)
	PortExtras.help = false                              # else L3 asks a companion for help
	await _tap(JOY_BUTTON_LEFT_STICK)
	await _rounds(90)
	var to := PortFightCamera.towards(me, field.fight.target)
	tell("L3: behind him towards the enemy (%.0f degrees off)" % rad_to_deg(absf(angle_difference(field.fight.angle, to))), absf(angle_difference(field.fight.angle, to)) < 0.6, true)
	PortExtras.help = true
	await _tap(JOY_BUTTON_RIGHT_SHOULDER)
	await _rounds(60)
	to = PortFightCamera.towards(me, field.fight.target)
	tell("R1 holds the target, and the camera follows (%.1f degrees off)" % rad_to_deg(absf(angle_difference(field.fight.angle, to))), [me.holds, absf(angle_difference(field.fight.angle, to)) < 0.1], [true, true])
	_button(JOY_BUTTON_A, true)
	await _rounds(12)
	tell("cross held: guard", me.moves.now == PortFighter.GUARD or me.hurt, true)
	_button(JOY_BUTTON_A, false)
