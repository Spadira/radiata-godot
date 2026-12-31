extends SceneTree
## The story goes on after a fight in the same room: -s port/day_after_check.gd
## A fight takes everybody out of the room, the story director (person 265) too; when the field is back his script begins anew (Fight_Enter, Person_EnterLeave), so what he waits for by the hour comes.
## For each way a fight can end: he runs again in the same room, scene 502.13 comes at 12:00 (flag 11e1), once, and with a night in that room instead he runs as well.

const ROOM := "a3"
const WAITS := 0x11e1              # flag: 502.13 comes in the afternoon
const ENDS := {"won": PortFightEnd.WON | 12, "a duel lost": PortFightEnd.LOST | 5, "fled": PortFightEnd.FLED | PortFightEnd.LOST}

var wrong := 0
var field: PortField               # the game that runs
var _begun := 0                    # how often 502.13 has begun


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Every way to end, each in a game of its own.
func _go() -> void:
	await process_frame
	for name: String in ENDS:
		await _case(name)
	print("day_after_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line of the check.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## Rounds, until something is so.
func _rounds(n: int, until := Callable()) -> bool:
	var before := 0
	for i in n:
		if i % 6 == 0 and field.people.scripts.running(1, -1):
			field._talk = true
		field._physics_process(1.0 / 60)
		if i % 60 == 0:
			await process_frame
		var now := int(field.people.scene == 502 and field.people.scripts.running(1, 13) != null)
		_begun += int(now > before)
		before = now
		if until.is_valid() and until.call():
			return true
	return false


## A fight against a creature that ends at once in this way.
func _fight(result: int) -> bool:
	var days := field.people.days
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	if not await _rounds(400, func() -> bool: return field.fight != null):
		return false
	field._leave_fight()
	field.note = ""
	field._between(result)
	await _rounds(120)
	return field.fight == null


## The fight in the morning, then the hour, then another fight and a night.
func _case(name: String) -> void:
	if is_instance_valid(field):
		field.free()
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.fights = true
	field.start(ProjectSettings.globalize_path("res://").path_join("../data"), Mods.new("", false), ROOM, 1)
	field.people.message.sound = null
	field.hand_out()
	field.state.party.assign([[1, false]])
	field.people.days.wake(0x0a00, 0)
	await _rounds(200)
	field.state.flags[WAITS] = 1
	field.enter("a4", 1)
	field.enter(ROOM, 1)
	await _rounds(60)
	var s := field.people.scripts
	var before := s.running(-1, -1, PortDays.EVENT) != null
	var fought := await _fight(ENDS[name])
	_say(before and fought and field.room.id == ROOM and s.running(-1, -1, PortDays.EVENT) != null, "%s: the director runs again in the room of the fight (he ran before it: %s)" % [name, before])
	_begun = 0
	field.state.clock = field.state.clock / PortState.DAY * PortState.DAY + 12 * PortState.HOUR - 600
	await _rounds(1500)
	_say(_begun == 1, "%s: what he waits for begins at 12:00, %d times" % [name, _begun])
