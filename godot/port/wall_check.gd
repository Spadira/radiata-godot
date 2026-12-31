extends SceneTree
## Room 209 (Storeroom): Jack walks at the back wall of a closet from several sides and presses the button there, so that the script that examines it takes him over in full walk.
## Afterwards he must stand on open ground and get away with the stick. A way that leads him through the wall for good: after ten seconds he is let through. Then a saved game made behind that wall: loading puts him at an entry, and moves nobody who stands well.
##   godot --headless -s port/wall_check.gd
const CLOSED := 0xc3                # kind of ground nobody may enter
const START := Vector3(530, 0, 400) # in the closet between doors 7 and 8

var _wrong := 0


## Begins; the rest is _run().
func _init() -> void:
	_run()


## One line of the answer.
func _say(good: bool, what: String) -> void:
	_wrong += int(not good)
	print("ok     " if good else "WRONG  ", what)


## The closet from five sides, then a way through the wall, by the rounds of the field without pictures.
func _run() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var field := PortField.new()
	root.add_child(field)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "209", 1):
		print("room 209 is not there")
		OS.kill(OS.get_process_id())
		return
	field.set_physics_process(false)
	field.state.clock = 12 * 3600                        # by day, and no scene of the story waits
	for i in 60:
		field._physics_process(1.0 / 60)
	var led := 0
	for way: float in [0.0, 0.3, -0.3, 0.6, -0.6]:
		field.jack.at = START
		for i in 400:
			_push(field, way)
			field._talk = i % 7 == 0
			field._physics_process(1.0 / 60)
			led += int(field._led)
			if i > 200 and not field._led:
				break
		field.hand = Vector2.ZERO
		for i in 60:
			field._physics_process(1.0 / 60)
		field.ground.under(field.jack.at)
		var from := field.jack.at
		_say(field.ground.word & 255 != CLOSED, "looked at from %.1f he stands on open ground, at %s" % [way, from])
		for i in 40:
			_push(field, PI)
			field._physics_process(1.0 / 60)
		_say(field.jack.at.distance_to(from) > 100, "and gets away: %.0f cm" % field.jack.at.distance_to(from))
	_say(led > 0, "the script took him over, %d rounds in all" % led)
	field.jack.at = START
	field.jack.go([[START, 1.0, 40.0, 3, 0, 0], [Vector3(489.294, 0, 566.5652), 1.0, 10.0, 3, 0, 0]], true)      # a scene that would never go on (PortField._net)
	field.jack.set_out(0, true)
	var rounds := 0
	while field.jack.to >= 0 and rounds < 1500:
		field._led_step()
		rounds += 1
		if rounds == PortField.NET_AFTER - 10:
			_say(field.jack.walls and field.jack.to >= 0, "led to a point behind the wall he is held for the first ten seconds, at %s" % field.jack.at)
	_say(field.jack.to < 0 and rounds > PortField.NET_AFTER and field.people.lacks.get("way of the leader", 0) == 1, "then he is let through: there after %d rounds, noted %d times" % [rounds, field.people.lacks.get("way of the leader", 0)])
	field._led_step()
	_say(field.jack.walls, "and behind that way walls hold him again")
	for one: Array in [["behind the wall", Vector3(489.294, 0, 566.5652), true], ["in the closet", START, false]]:
		field.jack.at = one[1]
		var kept: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(field)))      # as from a file
		var next := PortSave.go_on(root, kept, data, field.mods)
		if not next:
			_say(false, "saved %s: the game is not loaded" % one[0])
			continue
		next.set_physics_process(false)
		for i in PortField.FREE_AFTER + 60:
			next._physics_process(1.0 / 60)
		var far := next.jack.at.distance_to(one[1])
		_say(far > 50 and not next.ground.shut_in(next.jack.at) if one[2] else far < 1, "saved %s and loaded: he stands %.0f cm away" % [one[0], far])
		next.free()
	print("%d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## The stick, so that he goes this way in the room.
func _push(field: PortField, way: float) -> void:
	var look := field.rails.target - field.rails.eye
	var turn := way - atan2(look.x, look.z)
	field.hand = Vector2(sin(turn), -cos(turn))
