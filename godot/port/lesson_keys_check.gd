extends SceneTree
## The questions of the lesson about links, 513.8, answered as a player does it:  -s port/lesson_keys_check.gd            (no pictures)
## Real presses of a controller, once with the direction buttons and once with the stick, move the hand to an answer and take it with cross.
## Everything else in the lesson is done by PortLessonRobot, which sets answers directly and so cannot see whether a button arrives.
## Also asked: neither the page of links nor the menu opens while somebody speaks or asks, and a held direction comes again (MessageCmd_Choice 002f1cd0: in round 13, then in every fourth).

const PAD := 7                     # number of a controller that is not there
const LONGEST := 20000             # rounds one lesson may take
const PATIENCE := 90               # rounds the hand may need for one line

var wrong := 0  # how many tests failed
var field: PortField  # the game that runs


## The robot of the lessons without its answers: those are given by the presses of this check.
class Quiet extends PortLessonRobot:
	## Leaves the hand where it is.
	func _answer(_m: PortMessage) -> void:
		pass


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["ok   " if right else "WRONG", what])


## An event as if it came from the player; the field is moved by hand, so it hears of it here as well.
func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## A direction of the controller, -1 up, 1 down, 0 let go; by the stick or by the direction buttons.
func _direction(way: int, by_stick: bool) -> void:
	if by_stick:
		var s := InputEventJoypadMotion.new()
		s.axis = JOY_AXIS_LEFT_Y
		s.axis_value = way
		s.device = PAD
		_send(s)
		return
	for b: JoyButton in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN]:
		_button(b, way == (-1 if b == JOY_BUTTON_DPAD_UP else 1))


## A button of the controller goes down (on) or up; nothing is sent when it is so already.
func _button(b: JoyButton, on: bool) -> void:
	if Input.is_joy_button_pressed(PAD, b) == on:
		return
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = on
	e.device = PAD
	_send(e)


## One round of the game.
func _round() -> void:
	field._physics_process(1.0 / 60)


## A new game with the lesson's fight ordered, without figures and moved by hand.
func _new() -> void:
	field = PortField.new()
	field.fights = true
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(ProjectSettings.globalize_path("res://").path_join("../data"), Mods.new("", false), "a3", 1)
	field.people.message.sound = null
	for n in range(1, 5):                                # links are known, so that only the lesson itself can keep the page shut
		field.state.flags[PortLinks.KNOWN + n] = 1
	field.state.flags[PortLinkChoice.LOCK] = 0
	var p := field.people
	p.command(6, 0, PackedInt64Array([513]), PortScripts.open([0, 0, 0], 1, 0, 1))
	var r := PortScripts.open(p.words_of(1, 8, 1), 1, 8, 1)
	var i := 3
	while i < r.words.size():
		var w := int(r.words[i])
		var n := w >> 8 & 255 if w & 255 < 0xf0 else 0
		if w & 255 in [0x16, 0x17, 0x18, 0x0a]:
			p.command(w & 255, w >> 16 & 255, r.words.slice(i + 1, i + 1 + n), r)
		i += 1 + n


## Is a question up that listens?
func _asks() -> bool:
	var m := field.people.message
	return m.up and m._choices() > 0 and m._saved == PortMessage.INFINITE and m._deaf <= 0 and not m._slides_out


## Moves the hand to line `to` by presses and takes it with cross. false = the hand did not get there.
func _choose(to: int, by_stick: bool) -> bool:
	var m := field.people.message
	for i in PATIENCE * 4:
		if m._choice == to:
			break
		_direction((1 if to > m._choice else -1) if i % 8 < 3 else 0, by_stick)
		_round()
		if field.link_choice and field.link_choice.up > 0:
			_direction(0, by_stick)
			return false
	_direction(0, by_stick)
	if m._choice != to:
		return false
	while m._deaf > 0:                                   # no button counts while the pen is on its way
		_round()
	_button(JOY_BUTTON_A, true)
	_round()
	_button(JOY_BUTTON_A, false)
	_round()
	return true


## The whole lesson: at the first question the topic, the next time the way out; "You sure?" and the like get their first answer.
func _lesson(by_stick: bool) -> void:
	var name_of := "stick" if by_stick else "direction buttons"
	_new()
	var robot := Quiet.new()
	var asked := 0
	var failed := 0
	var held := false
	var early := false
	for i in LONGEST:
		if i > 100 and not field.fight:
			break
		if field.fight_scene and field.people.message.up and not early:      # the first speech: neither page opens
			early = true
			for b: JoyButton in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_DPAD_UP]:
				_button(b, true)
				_round()
				_button(b, false)
				_round()
			_say(not field.page and field.link_choice.up == 0, "%s: no page opens during the first speech" % name_of)
			if field.page:
				field.page.close(null)
		if not _asks():
			if field.fight:
				robot.step(field, i)
			_round()
			continue
		var m := field.people.message
		var rows := m._choices()
		asked += 1
		if not held:                                     # what is held comes again; a question of this kind stops at its ends
			held = true
			var steps := 0
			for k in 30:
				_direction(1, by_stick)
				field._talk_way = 0                      # the press itself; the round's own question is what counts here
				steps += absi(field._answer_way())
			_direction(0, by_stick)
			field._talk_way = 0
			field._answer_way()
			_say(steps == 6, "%s held for 30 rounds: counts %d times, 6 in the original (0, 13, 17 .., Pad_Read)" % [name_of, steps])
		var said: String = m._pages[m._page]["text"]
		if not _choose(rows if rows > 2 or "What do" in said or "Next is" in said else 1, by_stick):
			failed += 1
			print("    question %s: the hand stays at %d of %d; the page of links is %s" % [m._pages[m._page]["text"].left(24).replace("\n", " "), m._choice, rows, "open" if field.link_choice and field.link_choice.up > 0 else "shut"])
			if failed > 2:
				break
	_say(asked > 0 and failed == 0, "%s: %d questions, at %d the hand did not get to the answer" % [name_of, asked, failed])
	_say(field.fight == null, "%s: the lesson is over" % name_of)
	field.free()


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	await process_frame
	PortPad.made_up = [PAD]
	for by_stick: bool in [false, true]:
		_lesson(by_stick)
	print("lesson_keys_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
