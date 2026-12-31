extends SceneTree
## A scene lets Jack into a room by a way the room has not: he stands in its middle, on the floor:  godot --headless -s port/way_missing_check.gd

var wrong := 0


## The tree has to stand first.
func _init() -> void:
	_run.call_deferred()


## The room of three scenes, by a way it has and by one it has not (Room_Start 00274430).
func _run() -> void:
	await process_frame
	PortField.silent = true
	for x: Array in [[2, Vector3(-154, -1, 58)], [1, Vector3(0, 0, 0)]]:
		var f := PortField.new()
		root.add_child(f)
		f.set_physics_process(false)
		f.set_process(false)
		f.state = PortState.new()
		f.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", true), "182", 2)
		f.enter("182", x[0], [], true)               # as a scene orders it
		var off := Vector2(f.jack.at.x - x[1].x, f.jack.at.z - x[1].z).length()
		wrong += int(off > 1)
		print("%s way %d of room 182: he stands at %s, should be %s" % ["ok   " if off <= 1 else "WRONG", x[0], f.jack.at, x[1]])
		f.free()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
