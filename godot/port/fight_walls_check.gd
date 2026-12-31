extends SceneTree
## Walls that vanish before the camera of a fight:  -s port/fight_walls_check.gd
## Every room of battle/walls.json is asked with the ball inside of each marked part and far away, and one fight in the whole game shows that the part of the room is really gone, and back after the fight.

const ROOM := 0x142                # of the fight
const FOE := 1020  # creature
const FAR := Vector3(0, -90000, 0)      # cm, touched by nothing

var data := ProjectSettings.globalize_path("res://").path_join("../data")  # folder of the converted data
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
	_turns()
	_rooms()
	await _game()
	print("fight_walls_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## The place of the ball turns with the camera: x to the right, y down, z forward in the picture.
func _turns() -> void:
	var w := PortWalls.new()
	w._radius = 10
	w._parts = [[[0], [[false, Vector3.ZERO, Vector3.ONE, Transform3D.IDENTITY]], 1.0, 1.0, 1.0]]
	var finds := func(place: Vector3, eye: Vector3, target: Vector3) -> float:
		w._place = place
		w.step(eye, target, 0.0, true)
		return w.opacity()[0]
	tell("450 ahead, looking along -z and +x", [finds.call(Vector3(0, 0, 450), Vector3(0, 0, 450), Vector3.ZERO), finds.call(Vector3(0, 0, 450), Vector3(-450, 0, 0), Vector3.ZERO)], [0.0, 0.0])
	tell("and not behind", finds.call(Vector3(0, 0, 450), Vector3(0, 0, -450), Vector3(0, 0, -900)), 1.0)
	tell("50 to the upper edge, looking level and straight down", [finds.call(Vector3(0, -50, 0), Vector3(0, 50, 0), Vector3(0, 50, 100)), finds.call(Vector3(0, -50, 0), Vector3(0, 0, -50), Vector3(0, 100, -50))], [0.0, 0.0])
	tell("to the right, looking along +z, is +x: heights grow downwards", finds.call(Vector3(100, 0, 0), Vector3(-100, 0, 0), Vector3(-100, 0, 100)), 0.0)


## Every marked part of every room goes when the eye is in it, in 12 rounds, and comes back in as many.
func _rooms() -> void:
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/walls.json")))
	var parts := 0
	var bad := []
	for id: String in all:
		var w := PortWalls.of_fight(data, id)
		for p: Array in w._parts:
			parts += 1
			var s: Array = p[1][0]
			var eye: Vector3 = s[3] * s[1] - w._place
			w.step(FAR, FAR, 0.0, true)
			var took := [0, 0]
			for way in 2:
				while p[2] != float(way) and took[way] < 99:
					w.step([eye, FAR][way], [eye, FAR][way])
					took[way] += 1
			if took != [12, 12]:
				bad.append([id, p[0][0], took])
	print("    %d rooms, %d parts" % [all.size(), parts])
	var asked := 0
	var near := 0
	var where := {}
	for id: String in all:                               # how often it matters: a leader at each entry, the camera of a fight all around him
		var w := PortWalls.of_fight(data, id)
		var ground := PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id))))
		for n: String in ground.spots:
			var at: Vector3 = ground.entry(int(n))[0]
			for i in 16:
				var eye := at + Vector3(sin(i * TAU / 16) * PortFight.AWAY, -PortFight.ABOVE, cos(i * TAU / 16) * PortFight.AWAY)
				w.step(eye, at, 0.0, true)
				asked += 1
				if w.opacity().values().has(0.0):
					near += 1
					where[id] = where.get(id, 0) + 1
	print("    a wall is gone in %d of %d views from entries, in %d rooms" % [near, asked, where.size()])
	tell("parts that do not go and come in 12 rounds", bad, [])
	tell("a room without an order has none", PortWalls.of_fight(data, "a3").opacity(), {})


## A fight in the game: the eye is put into a wall. Nothing else of the fight goes on meanwhile.
func _game() -> void:
	var field := PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		tell("the game begins", false, true)
		return
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	field.people.days.back = field.people.room
	field.people.days.fight = {room = ROOM, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	field.people.days.against(FOE, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
		field._physics_process(1 / 60.0)
	if not field.fight:
		tell("the fight begins", false, true)
		return
	for i in 30:
		field._physics_process(1 / 60.0)
	var p: Array = field.walls._parts[0]
	var s: Array = p[1][0]
	var live: Array = p[0].map(func(n: float) -> int: return int(n)).filter(func(n: int) -> bool: return field.room._live.has(n))
	var seen := func() -> int: return live.filter(func(n: int) -> bool: return field.room._live[n][0].visible).size()
	var stands := func(eye: Vector3, rounds: int) -> int:
		for i in rounds:
			field.fight.eye = eye
			field.fight.target = eye + Vector3(0, 0, 300)
			field._round_done()
		return seen.call()
	print("    room %x, part %s: %d nodes with a picture" % [ROOM, p[0][0], live.size()])
	tell("far away it is seen, near it is gone, then it comes back", [stands.call(FAR, 30) == live.size() and not live.is_empty(), stands.call(s[3] * s[1], 30), stands.call(FAR, 30) == live.size()], [true, 0, true])
	var near := 0
	for i in 360:                                        # as the player turns the camera around the leader
		field.fight.turning = 1
		field._physics_process(1 / 60.0)
		near += int(field.walls.opacity().values().any(func(x: float) -> bool: return x < 1))
	print("    rounds with a wall that is not whole while the camera goes round: %d of 360" % near)
	field._leave_fight()
	tell("after the fight none of the walls of the fight is asked in the room he comes back to", field.enter("a3", 1) and field.walls._time == 0, true)
