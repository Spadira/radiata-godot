extends SceneTree
## The start script of a room, in a fight and when it ends early; what somebody who is hidden does not do:  -s port/room_script_check.gd
## Every room of battle/walls.json is entered as for a fight, then one fight in the whole game from beginning to end, then a room that hands over to a scene before its last words.

const ROOM := 0x142                # of the fight
const FOE := 1020  # creature
const KNOWN := [0x5dc, 0x604]      # flags of the regions of the world map, first and behind the last

var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var field: PortField  # the game
var wrong := 0  # how many tests failed


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	var same := str(here) == str(there)
	wrong += int(not same)
	print("%s  %s: %s%s" % ["right" if same else "WRONG", what, here, "" if same else ", should be %s" % [there]])


## All of them.
func _go() -> void:
	await process_frame
	PortField.silent = true
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.fights = true
	if field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		field.people._of_scene = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/scenes/508.json")))      # the story file that is open when the fight begins
		await _rooms()
		await _game()
		await _early()
		await _hidden()
		_sails()
	else:
		tell("the game begins", false, true)
	print("room_script_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## The regions the map of the world knows.
func _regions() -> Array:
	return range(KNOWN[0], KNOWN[1]).filter(func(f: int) -> bool: return field.state.flags[f] != 0)


## How many of the eight flags for the start script are on.
func _left_out() -> int:
	return PortField.LEAVES_OUT.filter(func(f: int) -> bool: return field.state.flags[f] != 0).size()


## In a fight no room becomes known, none of its own scripts begins, and V35 stays.
func _rooms() -> void:
	var walls: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/walls.json")))
	var bad := []
	for id: String in walls:
		field.state.flags.fill(0)
		field.state.vars[35] = 77
		field.state.flags[PortState.FIGHT_ON] = 1
		field._leave_out([0x10a, 0x10d, 0x10e])
		field.enter(id, 1)
		field._leave_out([])
		var runs := field.people.scripts.runs.filter(func(r: PortScripts.Run) -> bool: return r.pc and (r.kind == 1 or r.number in [297, 298]))
		if _regions() or runs or field.state.vars[35] != 77 or field.people.scripts.running(3, 0):
			bad.append(id)
		await process_frame
	tell("%d rooms in a fight: those that do more than they should" % walls.size(), bad, [])
	field.state.flags.fill(0)
	field.enter("a3", 1)


## A fight that a story scene orders: the flags are on while it runs, the scene does not begin anew, and the room behind it is set up as usual.
func _game() -> void:
	var p := field.people
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	var knew := _regions()
	p.days.back = p.room
	p.days.fight = {room = ROOM, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	p.days.against(FOE, 0, PackedInt64Array([160, 20, 1]))
	p.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
		field._physics_process(1 / 60.0)
	tell("a fight: it is there, its flag, those of the start script", [field.fight != null, field.state.flags[PortState.FIGHT_ON], _left_out()], [true, 1, 0])
	tell("a fight: no story scene runs, the map knows no more than before", [p.scripts.running(1, -1) == null, _regions() == knew], [true, true])
	if not field.fight:
		return
	for i in 30:
		field._physics_process(1 / 60.0)
	field.state.vars[35] = 77
	field._leave_fight()
	field._between()
	for i in 120:
		field._physics_process(1 / 60.0)
	tell("behind it: room, flag of the fight, those of the start script, it is bright", [field.room.id, field.state.flags[PortState.FIGHT_ON], _left_out(), p.dark], ["a3", 0, 0, 0.0])
	tell("behind it the usual part has run again", field.state.vars[35] != 77, true)


## Room 110 with flag 1185 gives way to scene 502 before it takes the flags back.
func _early() -> void:
	field.state.flags[0x1185] = 1
	field._leave_out(PortField.LEAVES_OUT)
	field.enter("110", 1)
	for i in 300:
		if not field._setting_up:
			break
		field._physics_process(1 / 60.0)
		await process_frame
	tell("a start script that ends early: over, 63, the others", [field._setting_up, field.state.flags[0x1185], field.state.flags[0x63], _left_out()], [false, 0, 0, 0])


## A hidden Jack makes no way and starts no script of the floor; the next room shows him again.
func _hidden() -> void:
	field.people.scripts.runs.clear()
	field.state.flags.fill(0)
	field.enter("14c", 1)
	for i in 240:
		field._physics_process(1 / 60.0)
		await process_frame
	var spot := Vector3.INF
	for p: Dictionary in field.ground.pieces:
		for i: int in p.tri.size():
			var t: PackedFloat32Array = p.tri[i]
			var at := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
			if p.layer == 0 and not p.off and spot == Vector3.INF and field.ground.areas(at):
				spot = at
	var started := []
	var went := []
	for shown: bool in [true, false]:
		field.jack.enter(field.ground, spot, 0.0)
		field.jack.shown = shown
		var had := field.people.scripts.runs.size()
		field.people.areas.step(1, field.jack)
		started.append(field.people.scripts.runs.size() > had)
		var far := 0.0
		for way: Vector2 in [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0)]:
			field.hand = way
			for i in 30:
				field._physics_process(1 / 60.0)
				far = maxf(far, field.jack.at.distance_to(spot))
		went.append(far > 30)
		field.hand = Vector2.INF
	tell("seen and hidden: the floor starts a script, the stick moves him", [started, went], [[true, false], [true, false]])
	var second := field.people.scripts.actor(0x126ac, PortScripts.Run.new())
	tell("\"the leader, copy 1\" is a second figure of him, not he himself", [second & 0xffff, second >> 16], [1, 1])
	field.enter("a3", 1)
	tell("the next room shows him", field.jack.shown, true)


## The sails of the windmills hang on the part whose speed the start scripts set (command 4b with bit 2, Room_SetPartSpeed): most of them turn slower or faster than normal.
func _sails() -> void:
	for id: String in ["136", "137", "138"]:
		if not field.enter(id, 1):
			tell("room %s opens" % id, false, true)
			continue
		for i in 60:
			field._physics_process(1 / 60.0)
		var motion: PortMotion = field.people.motion
		var others := []                                     # what hangs on a part with a speed of its own and turns at another
		var slow := 0
		for i: int in motion.orders:
			var up: int = motion.parts[i].up if motion.parts.has(i) else -1
			slow += int(motion.orders[i].speed != 1)
			if motion.orders.has(up) and motion.orders[up].speed != 1 and motion.orders[i].speed != motion.orders[up].speed:
				others.append(motion._names[i])
		print("room %s: %d of %d moving parts have a speed of their own" % [id, slow, motion.orders.size()])
		tell("room %s: parts with a speed of their own, and those below with another" % id, [slow > 0, others], [true, []])
