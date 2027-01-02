extends SceneTree
## Room 209, the closet the ladder from 190 leads up to: can a player get stuck there? Godot --headless -s port/closet_check.gd
## He comes up the ladder with the stick, or through the door from the hall; then he is put on every place of the closet he could walk to, and has only the stick and the button to get out: past the door or down the ladder.

const FROM := "190"
const ROOM := "209"
const INSIDE := Rect2(960, 317, 170, 170)            # x and z of the closet behind door 12
const BEFORE := Vector3(1034, 0, 81)                  # in the hall, before door 11, whose other side is 12
const LOCKED := 0x1145              # flag: door 11 is locked
const STEP := 20.0                  # cm between two places
const TRIES := 900                  # rounds he has

var f: PortField                   # the game that runs
var wrong := 0


## Waits for a picture first.
func _initialize() -> void:
	_go()


## Up the ladder, then place by place.
func _go() -> void:
	await process_frame
	PortField.silent = true
	Room.bare = true
	f = PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	f.start(data, Mods.new(data.path_join("../mods"), false), FROM, 1)
	f.state.clock = 12 * PortState.HOUR
	for how in 3:                      # by the ladder, through the door from the hall, and before the door while it is locked
		f.state.flags[LOCKED] = int(how == 2)
		if how == 0:
			f.enter(FROM, 9)
			_rounds(120)
			var way := f.ground.at_door(9)
			print("190: he stands at %s, door 9 at %s" % [f.jack.at, way])
			for i in 1500:
				if f.room.id == ROOM and not f._led and not f.people.leaving:
					break
				# Face the ladder from its pad instead of circling its centre.
				_push(Vector3.RIGHT if f.jack.door == 9 and f.jack.at.x < way.x + 5 else way - f.jack.at)
				f._talk = i % 20 == 0
				_rounds(1)
			_say(f.room.id == ROOM, "the ladder of 190 leads to 209")
		else:
			f.enter(ROOM, 1)
			_rounds(120)
			for i in TRIES:            # along the hall to the door
				var way := BEFORE - f.jack.at
				if Vector2(way.x, way.z).length() < 15:
					break
				_push(way)
				_rounds(1)
			f.hand = Vector2.ZERO
			print("209: he stands at %s before the door" % f.jack.at)
			for i in TRIES:
				if f.jack.at.z > INSIDE.position.y and not f._led:
					break
				if not f._led:
					_push(Vector3(1034, 0, 400) - f.jack.at)
				f._talk = i % 20 == 0
				_rounds(1)
			var inside := INSIDE.has_point(Vector2(f.jack.at.x, f.jack.at.z))
			_say(inside == (how == 1), "%s, the door %s him into the closet" % [["", "open", "locked"][how], "lets" if inside else "does not let"])
			if how == 2:
				f.hand = Vector2.ZERO
				_rounds(300)
				var was := f.jack.at
				for i in 60:
					_push(Vector3(-1, 0, 0))
					_rounds(1)
				_say(f.jack.at.distance_to(was) > 50, "and he can walk on from there")
				break
		f.hand = Vector2.ZERO
		_rounds(120)
		print("%s: he stands at %s, flags b %d, 3c %d, 394 %d, led %s" % [f.room.id, f.jack.at, f.state.flags[0xb], f.state.flags[0x3c], f.state.flags[0x394], f._led])
		var start: Vector3 = f.jack.at
		var heading: float = f.jack.heading
		var flags := f.state.flags.duplicate()
		_say(_out(), "from where he comes up he gets out (%s)" % f.jack.at)
		var places := 0
		var stuck := []
		var x := INSIDE.position.x
		while x <= INSIDE.end.x:
			var z := INSIDE.position.y
			while z <= INSIDE.end.y:
				if f.room.id != ROOM:
					f.enter(ROOM, 14)
					_rounds(60)
				f.jack.enter(f.ground, start, heading)
				_rounds(5)
				f.state.flags = flags.duplicate()
				if _reach(Vector3(x, start.y, z)):
					places += 1
					var at := f.jack.at
					if not _out():
						stuck.append([at, f.jack.at])
				z += STEP
			x += STEP
			await process_frame
		_say(places > 3 and not stuck, "%d places he can walk to in the closet, stuck from %d" % [places, stuck.size()])
		for s: Array in stuck.slice(0, 12):
			print("     from %s he ends at %s" % s)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Judges and tells.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print(("right  " if right else "WRONG  ") + what)


## Lets the game run.
func _rounds(n: int) -> void:
	for i in n:
		f._physics_process(1.0 / 60)


## The stick towards this direction of the room, seen from the camera.
func _push(way: Vector3) -> void:
	var look := f.rails.target - f.rails.eye
	var turn := atan2(way.x, way.z) - atan2(look.x, look.z)
	f.hand = Vector2(sin(turn), -cos(turn))


## He walks there; false = he cannot get within 8 cm in three seconds, so nobody stands there.
func _reach(to: Vector3) -> bool:
	for i in 180:
		var way := to - f.jack.at
		if Vector2(way.x, way.z).length() < 8:
			f.hand = Vector2.ZERO
			_rounds(20)
			return f.room.id == ROOM and not f._led and INSIDE.has_point(Vector2(f.jack.at.x, f.jack.at.z))
		_push(way)
		_rounds(1)
	f.hand = Vector2.ZERO
	return false


## What a player tries: he walks against the door with the button now and then, first straight on, then a little to each side. true = he stands in the hall, or the ladder has him.
func _out() -> bool:
	for i in TRIES:
		if f.room.id != ROOM or f.jack.at.z < INSIDE.position.y - 60 and not f._led:
			f.hand = Vector2.ZERO
			return true
		if not f._led:
			_push(Vector3([0.0, 0.5, -0.5][i / 120 % 3], 0, -1))
		f._talk = i % 20 == 0
		_rounds(1)
	f.hand = Vector2.ZERO
	return false
