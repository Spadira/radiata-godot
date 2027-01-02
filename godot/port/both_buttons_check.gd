extends SceneTree
## Circle and cross in the same round count as circle (Jack_Update): -s port/both_buttons_check.gd
## Real key presses, in both orders. Alone in a room he does not kick; before somebody who answers the talk begins and nobody is kicked. Cross alone is tried in the same places: there he kicks.

const ROOM := "1f5"
const WHO := [116, 112, 165, 130, 214]      # Camuse, Warc, Vladimir, Lunbar, Goo
const TALK := 13                   # kinds of scripts: who is talked to, who is kicked
const KICKED := 12

var wrong := 0
var field: PortField               # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Each place, each order of the buttons, in a game of its own.
func _go() -> void:
	await process_frame
	for beside: bool in [false, true]:
		for buttons: Array in [["cross"], ["circle", "cross"], ["cross", "circle"]]:
			await _case(beside, buttons)
	await _case(true, ["circle", "cross"], 0x37b)
	await _case(true, ["cross"], 0x37c)
	print("both_buttons_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line of the check.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## A new game at noon, Jack alone or before somebody who can be talked to; the buttons go down in one round.
func _case(beside: bool, buttons: Array, blocked := 0) -> void:
	if is_instance_valid(field):
		field.free()
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	field.start(data, Mods.new(data.path_join("../mods"), false), ROOM, 1)
	field.people.message.sound = null
	field.hand_out()
	field.state.clock = 40 * PortState.DAY + 12 * PortState.HOUR
	for i in 120:
		field._physics_process(1.0 / 60)
	var name := "%s, %s" % ["before somebody" if beside else "alone", " and ".join(buttons)]
	if beside and not _stand_before():
		_say(false, name + ": nobody can be talked to")
		return
	if not beside and field.people.whom_to_talk_to():
		_say(false, name + ": somebody stands near")
		return
	if blocked:
		field.state.flags[blocked] = 1
	for b: String in buttons:
		var e := InputEventKey.new()
		e.physical_keycode = PortPad.KEYS[b][0]
		e.pressed = true
		field._unhandled_input(e)
	var kicks := false
	var talks := false
	var hit := false
	for i in 60:
		field._physics_process(1.0 / 60)
		kicks = kicks or field.jack.moves.now == PortJack.KICK
		talks = talks or field.people.scripts.running(TALK, -1) != null or field.people.message.up
		hit = hit or field.people.scripts.running(KICKED, -1) != null
		if i % 20 == 0:
			await process_frame
	if blocked:
		_say(not kicks and not hit and not talks, "%s: flag %x blocks the action" % [name, blocked])
	elif buttons.size() == 1:
		_say(kicks and not talks, "%s: he kicks" % name)
	else:
		_say(not kicks and not hit and talks == beside, "%s: %s and does not kick (kicks %s, somebody kicked %s, talks %s)" % [name, "he talks" if beside else "he stands", kicks, hit, talks])


## Goes to the smiths one after the other until one of them answers who stands before him; false = none does.
func _stand_before() -> bool:
	for who: int in WHO:
		var one: PortPeople.One = field.people.ones[who]
		if not one.room or one.room == PortPeople.NOWHERE:
			continue
		field.enter("%x" % one.room, 1)
		for i in 60:
			field._physics_process(1.0 / 60)
		if not one.actor:
			continue
		for k in 8:                                          # from in front of him, then from his sides
			var way: float = one.actor.heading + k * TAU / 8
			field.jack.enter(field.ground, one.actor.at + Vector3(sin(way), 0, cos(way)) * 90, way + PI)
			field._physics_process(1.0 / 60)
			if field.people.whom_to_talk_to() == one:
				return true
	return false
