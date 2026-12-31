extends SceneTree
## The way that lies in a movement moves a person only if the order says so (bit 1 of command 23; Player_Next, Actors_AdvanceMotions).
## Scene 417.2: Gawain is put at 4009 88 517 and gets movements that would carry him more than a metre, by orders without that bit; the camera of his lines looks at that place.
## Runs the scene to its fifth line and counts a fault if he is more than 5 cm away. Godot --headless -s port/way_check.gd

const PLACE := Vector3(4009, 88, 517)      # where the script puts him, in cm
const LINE := 5
const LONGEST := 6000                      # rounds of 1/60 s


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Scene 417.2 from its beginning until its line is up; twice, because it only asks for its room the first time. Then his place is measured.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	var wrong := 0
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		print("no room\n1 WRONG")
		OS.kill(OS.get_process_id())
	await process_frame
	var message := field.people.message
	var i := 0
	for part in 2:                                       # the first time the scene only asks for its room
		field.people.play_scene(417, 2, part == 0)
		for k in LONGEST:
			i += 1
			if i % 20 == 0:
				field._talk = true
			field._physics_process(1 / 60.0)
			if i % 60 == 0:
				await process_frame
			if not field.people.scripts.running(1, -1) or message.up and message.line == LINE:
				break
		if message.up and message.line == LINE:
			break
		message.close()
	var gawain: PortPeople.One = field.people.ones.get(10)
	if not message.up or message.line != LINE or not gawain or not gawain.actor:
		print("line %d is not reached" % LINE)
		wrong += 1
	else:
		var off := gawain.actor.at.distance_to(PLACE)
		print("417.2, line %d after %d rounds: Gawain is %.1f cm from his place" % [LINE, i, off])
		wrong += int(off > 5)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
