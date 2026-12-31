extends SceneTree
## The menu of a fight in a played one, by the button itself:  -s port/fight_press_check.gd
## L1, a command for all; L1, a thing. The fight has to stand while the menu is open and go on behind it.

const WHERE := "142:1020,1020"  # room and who is fought

var wrong := 0  # how many tests failed
var _field: PortField              # the game


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## Presses a button of the controller once, as soon as the menu takes it (hand and list have to stand: page.gd _deaf_to), and waits two pictures.
func _press(button: JoyButton) -> void:
	for i in 1000:
		var p: PortPage = _field.page
		while p and p.above:
			p = p.above
		if not p or not p._deaf_to("yes" if button == JOY_BUTTON_A else "L1"):
			break
		await process_frame
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	root.push_input(e)
	for i in 2:                                          # a page that has just come takes nothing in the same picture
		await process_frame


## Lets so many rounds of 1/60 s go by at once.
func _rounds(field: PortField, n: int) -> void:
	for i in n:
		field._physics_process(1 / 60.0)


## Until the leader stands: nobody meets him just now.
func _open(field: PortField) -> bool:
	for i in 600:
		await _press(JOY_BUTTON_LEFT_SHOULDER)
		if field.page or not field.fight:
			break
		_rounds(field, 1)
	return field.page is PortFightMenu


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	var field := PortField.new()
	_field = field
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		OS.kill(OS.get_process_id())
	field.hand_out()
	for who in [2, 47]:
		field.state.party.append([who, 0])
	field.people.days.back = field.people.room
	field.people.days.fight = {room = WHERE.get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var place := 160
	for who: String in WHERE.get_slice(":", 1).split(","):
		field.people.days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
		place += 1
	field.people.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
		field._physics_process(1 / 60.0)
	if not field.fight:
		print("no fight")
		OS.kill(OS.get_process_id())
	var jack := field.fight.led.actor as PortFighter
	var s := field.state
	for n in [PortFightMenu.COMMANDS, PortFightMenu.LEARNED + PortOrders.BACK_AWAY, PortFightMenu.LEARNED + PortOrders.ENDURANCE]:
		s.flags[n] = 1
	jack.gauge = 60
	_rounds(field, 20)
	tell("L1 opens the menu", await _open(field), true)
	var was := jack.at
	var clock := PortFighter.clock
	_rounds(field, 30)
	tell("the fight stands", [jack.at, PortFighter.clock], [was, clock])
	field.page.act("up")                                # directions are read from the controller itself
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_A)
	await process_frame
	tell("closed", field.page, null)
	tell("Endurance is given", [jack.orders.giving, int(jack.gauge)], [PortOrders.ENDURANCE, 40])
	_rounds(field, 220)
	tell("the fight goes on", PortFighter.clock > clock, true)
	print("bonus of Jack: ", jack.values.bonus)
	s.things.get_or_add(1, {})[823] = 1
	field.fight.led.values.record["hp"] = 5
	tell("L1 again", await _open(field), true)
	await _press(JOY_BUTTON_LEFT_SHOULDER)
	var m := field.page as PortFightMenu
	m.list.at = m._of_line.find(823)
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_A)
	await process_frame
	tell("a thing at work", field.fight.thing != null, true)
	_rounds(field, 5)
	tell("gone from the bag", s.things[1].has(823), false)
	_rounds(field, 80)
	print("HP of Jack behind it: ", field.fight.led.values.record["hp"] if field.fight else "the fight is over")
	print("fight_press_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
