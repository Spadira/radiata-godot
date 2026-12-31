extends SceneTree
## Which presses a page takes, one by one and in the same picture:  --headless -s port/press_check.gd
## A page answers once; a direction loses against another button; a slanting stick; what closes a sheet and a notice, and with which noise; questions and the volty lines do not go round.
## The events are real ones, through Input.

const PAD := 7                      # number of a controller that is not there

var wrong := 0                      # how many tests failed


## A page that notes what it hears and what it plays instead of doing it.
class Listens:
	extends PortPage
	var heard := []                    # names of the presses

	## Only notes.
	func act(what: String) -> void:
		heard.append(what)


## The large picture of a thing that notes its noises.
class Big:
	extends PortBigPage
	var played := []                   # numbers of the noises

	## Only notes.
	func noise(n: int) -> void:
		played.append(n)


## A notice that notes its noises.
class Note:
	extends PortNote
	var played := []                   # numbers of the noises

	## Only notes.
	func noise(n: int) -> void:
		played.append(n)


## The volty attacks, with their noises noted.
class Volty:
	extends PortVoltyPage
	var played := []                   # numbers of the noises

	## Only notes.
	func noise(n: int) -> void:
		played.append(n)


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	PortSettings.kept_in = "user://press_settings.json"
	_go()


## One test: prints what came out, and what should have.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## An event as if it came from the player. No picture passes.
func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## A key goes down (on) or up.
func _key(k: Key, on := true) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.pressed = on
	_send(e)


## A button of the controller goes down (on) or up.
func _button(b: JoyButton, on := true) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = on
	e.device = PAD
	_send(e)


## A stick of the controller is pushed so far, -1 to 1.
func _axis(a: JoyAxis, x: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = x
	e.device = PAD
	_send(e)


## So many pictures.
func _wait(n := 2) -> void:
	for i in n:
		await process_frame


## A question on the screen, and what it answers.
func _ask(answers: Array, at := 0) -> Array:
	var q := PortQuestion.ask("Sure?", answers, at, "shop")
	var said := []
	q.closed.connect(func(a: Variant) -> void: said.append(a))
	root.add_child(q)
	await _wait()
	return [q, said]


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	await process_frame
	PortPad.made_up = [PAD]
	PortPad.begin()
	await _wait()
	await _once()
	await _sides()
	await _sheets()
	await _rings()
	await _held()
	await _sticks()
	await _taps()
	await _taps_in_a_talk()
	print("press_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Two confirms in one picture: one answer, and a page that came with the first does not take the second.
func _once() -> void:
	for two: Array in [[_key.bind(KEY_ENTER), _key.bind(KEY_SPACE)], [_button.bind(JOY_BUTTON_A), _key.bind(KEY_E)], [_key.bind(KEY_ENTER), _key.bind(KEY_ESCAPE)]]:
		var q: Array = await _ask(["Yes", "No"])
		for press: Callable in two:
			press.call()
		await _wait()
		tell("two buttons in one picture: one answer", q[1], [0])
		_up()
	var below := PortQuestion.ask("How many?", ["1", "2"])
	var bought := []
	below.closed.connect(func(_a: Variant) -> void:
		var sure := PortQuestion.ask("Buy it?", ["Yes", "No"])
		sure.closed.connect(func(a: Variant) -> void: bought.append(a))
		root.add_child(sure))
	root.add_child(below)
	await _wait()
	_key(KEY_ENTER)
	_key(KEY_SPACE)
	await _wait()
	tell("the question after it still waits", bought, [])
	_up()
	_key(KEY_ENTER)
	await _wait()
	tell("and takes the next press", bought, [0])
	_up()


## All keys and buttons of this check are let go.
func _up() -> void:
	for k: Key in [KEY_ENTER, KEY_SPACE, KEY_E, KEY_ESCAPE, KEY_DOWN, KEY_UP, KEY_P, KEY_R]:
		_key(k, false)
	for b: JoyButton in [JOY_BUTTON_A, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_START, JOY_BUTTON_RIGHT_STICK]:
		_button(b, false)


## A direction in the same picture as another button does not count, in either order; alone it counts in the picture it was pressed in.
func _sides() -> void:
	for order: Array in [[_key.bind(KEY_DOWN), _key.bind(KEY_ENTER)], [_key.bind(KEY_ENTER), _key.bind(KEY_DOWN)], [_button.bind(JOY_BUTTON_DPAD_DOWN), _button.bind(JOY_BUTTON_A)]]:
		var q: Array = await _ask(["Yes", "No"])
		for press: Callable in order:
			press.call()
		await _wait()
		tell("down and confirm in one picture: the first answer", q[1], [0])
		_up()
		await _wait()
	var q: Array = await _ask(["Yes", "No"])
	_key(KEY_DOWN)
	await _wait(1)
	tell("down alone: the second line at the next picture", q[0].list.at, 1)
	_key(KEY_ENTER)
	await _wait()
	tell("and confirm after it", q[1], [1])
	_up()


## Sheets and notices: L3 and Start close them, R3 does not; the noise as the original has it for each place.
func _sheets() -> void:
	for b: JoyButton in [JOY_BUTTON_LEFT_STICK, JOY_BUTTON_START, JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_A]:
		for p: PortPage in [PortNote.open("Full"), PortBigPage.open("Thing", "words", "", 0, "screens")]:
			root.add_child(p)
			await _wait()
			_button(b)
			tell("%s closed by button %d" % ["the notice" if p is PortNote else "the sheet", b], p.is_queued_for_deletion(), b != JOY_BUTTON_RIGHT_STICK)
			_up()
			if not p.is_queued_for_deletion():
				p.free()
			await _wait()
	for k: Key in [KEY_R, KEY_P]:                         # the same two on the keyboard
		var n := PortNote.open("Full")
		root.add_child(n)
		await _wait()
		_key(k)
		tell("the notice closed by %s" % OS.get_keycode_string(k), n.is_queued_for_deletion(), true)
		_up()
		await _wait()
	var only := PortNote.open("No money", true)
	root.add_child(only)
	await _wait()
	_button(JOY_BUTTON_START)
	tell("in the shop only confirm takes a notice away", only.is_queued_for_deletion(), false)
	only.free()
	_up()
	# place -> press -> noises: BoxList_Pressed, ShopList_Button, GotSwap_PressedNew, MenuItemList_Pressed
	var places := {box = {yes = [], no = [], up = []}, shop = {yes = [1], no = [1], up = [], triangle = [1]}, swap = {yes = [1], no = [1], up = [1]}, menu = {yes = [1], no = [1], up = [], triangle = []}}
	for place: String in places:
		for what: String in places[place]:
			var p := Big.new()
			p.set("place", place)
			root.add_child(p)
			p.act(what)
			tell("noise of closing a sheet, %s, %s" % [place, what], p.played, places[place][what])
			await _wait()
	for style: String in ["box", "swap"]:
		var p := Note.new()
		p.style = style
		root.add_child(p)
		p.act("yes")
		tell("noise of closing a notice, %s" % style, p.played, [1] if style == "swap" else [])
		await _wait()


## Questions know up and down only and stop at both ends; so do the leader's two volty lines, where confirm is silent.
func _rings() -> void:
	for what: String in ["L1", "R1", "page up", "page down"]:
		for at in 2:
			var q := PortQuestion.ask("Sure?", ["Yes", "No"], at, "shop")
			root.add_child(q)
			q.act(what)
			tell("question at %d, %s: stays" % [at, what], q.list.at, at)
			q.free()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var field := PortField.new()
	root.add_child(field)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		tell("a game to try it in", false, true)
		return
	var v := Volty.new()
	v.field = field
	field._show_page(v)
	await _wait()
	var went := []
	for what: String in ["up", "down", "down", "up"]:
		v.act(what)
		went.append(v.list.at)
	tell("volty lines: up, down, down, up", went, [0, 1, 1, 0])
	v.played.clear()
	v.act("yes")
	tell("confirm there makes no noise", v.played, [])
	v.free()
	await _slow(field)
	field.free()


## One round of this page and its picture, by the clock of this check.
func _round(p: PortPage) -> void:
	p._process(1 / 60.0)
	p.picture._process(1 / 60.0)


## From now on only _round moves it.
func _hold(p: PortPage) -> void:
	p.set_process(false)
	p.picture.set_process(false)


## How many rounds pass until this button counts, pressed anew in each; done: did it?
func _until(p: PortPage, b: JoyButton, done: Callable) -> int:
	for i in 100:
		_button(b)
		_button(b, false)
		if done.call():
			return i
		_round(p)
	return -1


## Buttons wait for the hand and for what slides in (Menu_Update, SaveAsk_Pressed, HowMany_Button).
func _slow(field: PortField) -> void:
	var p := PortLessonsPage.open(field)
	field._show_page(p)
	await _wait()
	_hold(p)
	for i in 60:
		_round(p)
	_button(JOY_BUTTON_DPAD_DOWN)
	var at := []
	for i in 40:
		var was := p.list.at
		_round(p)
		if p.list.at != was:
			at.append(i)
	_button(JOY_BUTTON_DPAD_DOWN, false)
	tell("down held: the rounds in which the hand sets out; repeats in 13, 17, 21 .., six rounds of its way count nothing", at, [0, 13, 21, 29, 37])
	_round(p)
	_button(JOY_BUTTON_RIGHT_SHOULDER)
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	p.close(null)
	await _wait()
	# style -> rounds until confirm counts: only the first of the two waits for its paper
	for style: String in ["save", "shop"]:
		var q := PortQuestion.ask("Sure?", ["Yes", "No"], 0, style, true)
		root.add_child(q)
		await process_frame
		_hold(q)
		var paper: PortFlat.Thing = (q.picture as PortLookAsk)._answers[0][0]
		paper.begin(PortLookAsk.STYLES[style][2], 0)            # from the beginning
		var long: float = paper.runs[0].move[0]
		var n := _until(q, JOY_BUTTON_A, func() -> bool: return q.is_queued_for_deletion())
		tell("%s: confirm while the paper slides" % style, [long > 5, absf(n - long) <= 1 if style == "save" else n == 0], [true, true])
		await _wait()
	var q := PortQuestion.ask("Sure?", ["Yes", "No"], 0, "shop", true)
	root.add_child(q)
	await process_frame
	_hold(q)
	_button(JOY_BUTTON_DPAD_DOWN)
	_round(q)
	_button(JOY_BUTTON_DPAD_DOWN, false)
	tell("down, then confirm: it counts when the hand is there, after so many rounds", [q.list.at, _until(q, JOY_BUTTON_A, func() -> bool: return q.is_queued_for_deletion())], [1, 6])
	await _wait()
	var many := PortHowMany.ask("", 25)
	root.add_child(many)
	await process_frame
	_hold(many)
	(many.picture as PortLookMany)._label.begin(0x172, 0)
	_button(JOY_BUTTON_DPAD_UP)
	_round(many)
	_button(JOY_BUTTON_DPAD_UP, false)
	var early := many.now
	for i in 60:
		_round(many)
	_button(JOY_BUTTON_DPAD_UP)
	_round(many)
	_button(JOY_BUTTON_DPAD_UP, false)
	tell("how many: up while the label slides in, and after it", [early, many.now], [1, 2])
	for i in 60:
		_round(many)
	for b: JoyButton in [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_X]:
		_button(b)
		_button(b, false)
	for what: String in ["R1", "page up", "page down", "square"]:
		many.act(what)
	tell("L1, R1, L2, R2 and square do nothing there", [many.now, many.by, many.turned], [2, 1, ""])
	many.free()


## So many rounds of a page: [round, line of the hand] for each in which the hand went to another one.
func _goes(p: PortPage, rounds: int, meanwhile := Callable()) -> Array:
	var out := []
	for i in rounds:
		var was := p.list.at
		if meanwhile.is_valid():
			meanwhile.call(i)
		PortPage._button_in = -1                           # each round is a picture of its own
		_round(p)
		if p.list.at != was:
			out.append([i, p.list.at])
	return out


## What is held in a long list: L2 and R2 come again and stop at the ends, any other button begins the wait anew, and keys go by the same clock (Pad_Read, Menu_Update, MenuList_PageDown).
func _held() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var field := PortField.new()
	root.add_child(field)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		tell("a game to try it in", false, true)
		return
	var p := PortLessonsPage.open(field)
	field._show_page(p)
	await _wait()
	_hold(p)
	p.list.at = 3
	p.list.draw_up()
	_goes(p, 60)
	PortPad._way_rests = 0                                 # what is left of the three from an earlier repeat would delay the first one
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	var on := p.list.at
	tell("R2 held: a page on at once, then to the last line, and no further", [on, _goes(p, 60)], [13, [[13, 19]]])
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	_goes(p, 1)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	tell("   a new press leads from there to the first", p.list.at, 0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	_goes(p, 10)
	p.list.at = 3
	p.list.draw_up()
	_goes(p, 10)                                           # the hand gets there
	_button(JOY_BUTTON_RIGHT_SHOULDER)
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	tell("L1 and R1 turn no pages of a list that knows neither", p.list.at, 3)
	_goes(p, 1)
	PortPad._way_rests = 0
	_button(JOY_BUTTON_DPAD_DOWN)
	tell("down held, R1 goes down in round 8: the wait begins anew", _goes(p, 30, func(i: int) -> void:
		if i == 8:
			_button(JOY_BUTTON_RIGHT_SHOULDER)), [[0, 4], [21, 5], [29, 6]])
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	_button(JOY_BUTTON_DPAD_DOWN, false)
	_goes(p, 10)
	PortPad._way_rests = 0
	_key(KEY_DOWN)
	await process_frame
	var once := p.list.at
	for i in 3:
		var e := InputEventKey.new()
		e.physical_keycode = KEY_DOWN
		e.pressed = true
		e.echo = true
		_send(e)
	await process_frame
	tell("a key held: one line, what Windows repeats counts nothing, then the clock of the pad", [once, p.list.at, _goes(p, 30)], [7, 7, [[13, 8], [21, 9], [29, 10]]])
	_key(KEY_DOWN, false)
	p.close(null)
	await _wait()
	var big := Big.new()
	big.place = "menu"
	big._press("down", true)
	var stays := big.is_queued_for_deletion()
	big._press("down", false)
	tell("a big picture: a direction held since before closes it, a new one does", [stays, big.is_queued_for_deletion()], [false, true])
	field.free()


## The stick as direction buttons, and the direction buttons as stick (Pad_Read).
func _sticks() -> void:
	# x and y of the stick from -90 to 90 as the original reads it -> the direction in menus
	for t: Array in [[90, 89, "down"], [-90, -89, "up"], [90, 75, "right"], [75, 90, "down"], [62, 62, "down"], [70, -64, "up"], [90, 0, "right"], [0, 90, "down"], [59, 0, ""], [59, 59, ""]]:
		_axis(JOY_AXIS_LEFT_X, _raw(t[0]))
		_axis(JOY_AXIS_LEFT_Y, _raw(t[1]))
		tell("stick at %d, %d in a menu" % [t[0], t[1]], PortPad.way(), t[2])
	_axis(JOY_AXIS_LEFT_Y, 0)
	_axis(JOY_AXIS_LEFT_X, _raw(90))
	await process_frame
	var went := [PortPad.way()]
	await process_frame
	PortPad.way()
	_axis(JOY_AXIS_LEFT_X, _raw(-90))
	await process_frame
	went.append(PortPad.way())
	await process_frame
	went.append(PortPad.way())
	tell("the stick swings to the other side: a picture in the middle", went, ["right", "", "left"])
	_axis(JOY_AXIS_LEFT_X, 0)
	_axis(JOY_AXIS_LEFT_Y, 1)
	_button(JOY_BUTTON_DPAD_RIGHT)
	await physics_frame
	PortPad._read = -1
	tell("stick down and the button right: slanting", PortPad.stick().snappedf(0.001), Vector2(1, 1).normalized().snappedf(0.001))
	_axis(JOY_AXIS_LEFT_Y, 0)
	PortPad._read = -1
	tell("the button right alone", PortPad.stick(), Vector2.RIGHT)
	_up()
	PortPad._read = -1
	tell("nothing", PortPad.stick(), Vector2.ZERO)


## The stick is pushed there and is back in the middle before anybody looks. slanting: first along x, then along y, and back the same way.
func _flick(x: int, y: int) -> void:
	for at: Array in [[JOY_AXIS_LEFT_X, x], [JOY_AXIS_LEFT_Y, y], [JOY_AXIS_LEFT_Y, 0], [JOY_AXIS_LEFT_X, 0]]:
		_axis(at[0], _raw(at[1]))


## A direction button down and up before anybody looks.
func _hit(b: JoyButton) -> void:
	_button(b)
	_button(b, false)


## A direction pressed and let go within one slow picture counts once, by button, stick and key; one that is held counts no more often than before.
func _taps() -> void:
	var hands := {button = _hit.bind(JOY_BUTTON_DPAD_DOWN), stick = _flick.bind(0, 90), "stick aslant" = _flick.bind(90, 90), key = func() -> void:
		_key(KEY_DOWN)
		_key(KEY_DOWN, false)}
	for hand: String in hands:
		var q: Array = await _ask(["One", "Two", "Three", "Four"])
		hands[hand].call()
		var at := []
		for i in 4:
			await _wait(5)
			at.append(q[0].list.at)
		tell("down by %s, tapped within one picture: one line, once" % hand, at, [1, 1, 1, 1])
		hands[hand].call()
		await _wait(20)
		tell("and tapped again: the next one", q[0].list.at, 2)
		hands[hand].call()
		_key(KEY_ENTER)
		await _wait()
		tell("tapped in the same picture as confirm: only that counts", q[1], [2])
		_up()
	for by: String in ["button", "stick"]:                # held from the picture before, let go and pressed again
		var push := func(on: bool) -> void:
			if by == "button":
				_button(JOY_BUTTON_DPAD_DOWN, on)
			else:
				_axis(JOY_AXIS_LEFT_Y, _raw(90 if on else 0))
		var q: Array = await _ask(["One", "Two", "Three", "Four"])
		push.call(true)
		var at := []
		for i in 3:
			await _wait(3)
			at.append(q[0].list.at)
		push.call(false)
		await _wait(5)
		at.append(q[0].list.at)
		tell("down held by %s for nine pictures and let go: one line" % by, at, [1, 1, 1, 1])
		q[0].close(null)
		await _wait()
	_axis(JOY_AXIS_LEFT_X, _raw(90))
	var q: Array = await _ask(["One", "Two", "Three"], 1)
	_axis(JOY_AXIS_LEFT_X, 0)
	_flick(0, -90)
	await _wait(20)
	tell("the stick held to the right before, then up within one picture: one line up", q[0].list.at, 0)
	_flick(0, 90)
	await _wait(20)
	q[0].close(null)
	await _wait()
	_flick(0, 90)
	var next: Array = await _ask(["One", "Two", "Three"])
	await _wait(20)
	tell("tapped before a page comes: not for that page", next[0].list.at, 0)
	next[0].close(null)
	await _wait()
	var many := PortHowMany.ask("", 25)
	root.add_child(many)
	await _wait(60)
	_flick(0, -90)
	await _wait(20)
	_hit(JOY_BUTTON_DPAD_LEFT)
	await _wait(20)
	_hit(JOY_BUTTON_DPAD_UP)
	await _wait(20)
	tell("how many: up by stick, left and up by button, each within one picture", [many.now, many.by], [12, 10])
	many.free()
	var s := PortSettings.new()
	root.add_child(s)
	await _wait(10)
	s.list.at = 1
	var was: bool = PortSettings.now.vsync
	var kept := []
	for tap: Callable in [_hit.bind(JOY_BUTTON_DPAD_RIGHT), _flick.bind(90, 0), _flick.bind(-90, 0)]:
		tap.call()
		await _wait(20)
		kept.append(PortSettings.now.vsync == was)
	tell("settings: V-Sync by button, stick and stick to the other side", kept, [false, true, false])
	PortSettings.change("vsync", was)
	s.close(null)
	await _wait()


## The same for the question of a talk, which looks once a round; and while he walks a tap is no longer than it was.
func _taps_in_a_talk() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var field := PortField.new()
	root.add_child(field)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		tell("a game to try it in", false, true)
		return
	field.set_physics_process(false)
	await _wait(5)
	for tap: Callable in [_hit.bind(JOY_BUTTON_DPAD_DOWN), _flick.bind(0, 90), _flick.bind(90, 90)]:
		await physics_frame
		field._answer_way()
		tap.call()
		var went := []
		for i in 4:
			await physics_frame
			went.append(field._answer_way())
		tell("a question of a talk, down tapped within one round", went, [1, 0, 0, 0])
	await physics_frame
	_flick(0, 90)
	for i in 4:
		await physics_frame
	tell("a flick of four rounds ago is no answer", field._answer_way(), 0)
	_axis(JOY_AXIS_LEFT_Y, _raw(90))
	var held := []
	for i in 18:
		await physics_frame
		held.append(field._answer_way())
	_axis(JOY_AXIS_LEFT_Y, 0)
	await physics_frame
	held.append(field._answer_way())
	tell("held for 18 rounds: at once, in the 13th after it, then in every fourth (Pad_Read)", held, [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0])
	for tap: Callable in [_hit.bind(JOY_BUTTON_DPAD_DOWN), _flick.bind(0, 90)]:
		tap.call()
		await physics_frame
		var walks := PortPad.stick()
		await physics_frame
		tell("walking: such a tap moves him in no round", [walks, PortPad.stick()], [Vector2.ZERO, Vector2.ZERO])
	field.free()


## What the controller has to send so that this comes out after the middle is taken off.
func _raw(x: int) -> float:
	return (absf(x) + PortPad.DEAD + 0.01) / 128 * signf(x) if x else 0.0
