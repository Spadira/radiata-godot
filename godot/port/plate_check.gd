extends SceneTree
## One press of circle with several things in reach: what the floor starts goes before the person, the person before the door, and never two of them.
##   godot --headless -s port/plate_check.gd

const HALL := "21c"                # the hall of a house; before each door the floor starts the script of its name plate
const PLATE := 102                 # that script; one reads it facing 0 degrees
const LIFT := "b9"                 # a hall in the castle
const LIFT_DOOR := 2               # the door of the lift there, and the place before it
const LIFT_SCRIPT := 9             # its script, which leads to room BEHIND
const BEHIND := "8f"
const SPEAKERS := [236, 273, 275, 264, 2]      # whoever speaks to one of these gets his line, at any hour and place, if he takes a word at all
const LONG := 6000                 # rounds a talk or a ride may take

var field: PortField               # the game that is asked
var wrong := 0                     # how many answers were not as they should be
var _him: PortPeople.One           # who stands there
var _spot := Vector3.ZERO          # where he is held
var _turned := 0.0                 # and which way he looks


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## One line, OK or WRONG.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("OK     " if right else "WRONG  ", what)


## The cases; it ends the program itself.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	Engine.physics_ticks_per_second = 1200                # rounds as fast as they go
	Engine.max_physics_steps_per_frame = 20
	field = PortField.new()
	root.add_child(field)
	field.fights = false
	field.start(data, Mods.new("", false), HALL, 1)
	await _rounds(120)
	await _plate()
	field.enter(LIFT, 1)
	_him = field.people._bring(_him.id, 255)
	await _rounds(120)
	await _lift()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## So many rounds of the game; whoever was put there stays where he is.
func _rounds(n: int) -> void:
	for i in n:
		if _him and _him.actor:
			_him.actor.at = _spot
			_him.actor.heading = _turned
			_him.actor.shown = true
			_him.room = field.people.room
		await physics_frame


## Puts Jack at this place, looking that way, and somebody to talk to so far before him.
func _put(at: Vector3, heading: float, away: float) -> void:
	field.jack.enter(field.ground, at, heading)
	_spot = at + Vector3(sin(heading), 0, cos(heading)) * away
	_turned = heading + PI
	_him.actor.enter(field.people.ground, _spot, _turned)
	_him.actor.shown = true


## Presses circle once and gives what runs after that: [a talk, this script of the room].
func _press(script: int) -> Array:
	field.press_talk()
	await _rounds(3)
	return [field.people.scripts.running(13, 0) != null, field.people.scripts.running(3, script) != null]


## Presses now and then until nobody holds Jack any more. false = that never came.
func _to_the_end() -> bool:
	for i in LONG:
		if not (field.people.message.up or field.people.holds_leader() or field.people.scripts.running(13, 0)):
			return true
		if i % 30 == 29:
			field.press_talk()
		await _rounds(1)
	return false


## The name plate: read when he stands before it, whoever is in reach; one step off its floor the same press speaks to the person.
func _plate() -> void:
	for who: int in SPEAKERS:
		_him = field.people._bring(who, 255)
		_him.number = 1                                      # the plan whose words he has
		_put(Vector3(-60, -8, 100), 0.0, 70)
		await _rounds(2)
		if field.people.whom_to_talk_to() == _him:
			break
		print("       %d: manner %d, shown %s, words %d" % [who, field.people.temper(_him), _him.actor.shown, field.people.words_of(13, 0, who).size()])
		_him.actor.at.z += 9000
	var ran: Array = await _press(PLATE)
	_say(ran == [true, false] and field.people.message.up, "off the floor of the name plate circle speaks to the person: talk %s, plate %s" % ran)
	_say(await _to_the_end() and field.state.flags[0] == 0, "the talk ends and he is free")
	await _rounds(60)
	_put(Vector3(-60, -8, 225), 0.0, 70)
	await _rounds(2)
	_say(field.people.whom_to_talk_to() == _him, "he can be spoken to before the name plate as well")
	ran = await _press(PLATE)
	_say(ran == [false, true] and field.state.flags[0] == 1, "but there circle reads the plate: talk %s, plate %s" % ran)
	_say(await _to_the_end() and field.state.flags[0] == 0, "it is read and he is free")


## The lift: with a person in reach the talk wins and the door keeps shut; afterwards it opens and leads on, and nothing is left over.
func _lift() -> void:
	var place: Array = field.ground.entry(LIFT_DOOR)
	var heading: float = place[1] + PI                   # to the door: the place looks away from it
	var at := Vector3.INF
	for x in range(-160, 161, 5):
		for z in range(-160, 161, 5):
			var here := Vector3(place[0].x + x, place[0].y, place[0].z + z)
			field.ground.under(here)
			if field.ground.word >= 0 and field.ground.word >> 16 & 255 == LIFT_DOOR and here.distance_to(place[0]) < at.distance_to(place[0]):
				at = Vector3(here.x, field.ground.y, here.z)
	if not at.is_finite():
		_say(false, "the floor before the lift is not found")
		return
	_put(at, heading, 80)
	await _rounds(2)
	var ran: Array = await _press(LIFT_SCRIPT)
	_say(ran == [true, false], "circle before the lift with a person there speaks to him: talk %s, lift %s" % ran)
	_say(await _to_the_end() and field.people.room == LIFT.hex_to_int(), "the talk ends, he is free and still here")
	_spot += Vector3(0, 0, 9000)                         # he is gone
	await _rounds(60)
	field.jack.enter(field.ground, at, heading)
	await _rounds(2)
	ran = await _press(LIFT_SCRIPT)
	_say(ran == [false, true], "alone before it the same press calls the lift: talk %s, lift %s" % ran)
	_him = null
	var rode := ""
	for i in LONG:
		if field.people.room != LIFT.hex_to_int():
			rode = "%x" % field.people.room if not rode else rode
			if not (field.people.message.up or field.people.holds_leader() or field.state.flags[0] or field.state.flags[0x63]):
				break
			if i % 40 == 39:                                 # in the lift he is asked where to
				field.press_talk()
		await _rounds(1)
	await _rounds(60)
	_say(rode == BEHIND and not (field.people.message.up or field.people.holds_leader() or field.state.flags[0] or field.state.flags[0x63] or field.jack.under_orders()), "it leads to %s, and out of it he is free: first %s, now in %x, flags %d %d" % [BEHIND, rode, field.people.room, field.state.flags[0], field.state.flags[0x63]])
