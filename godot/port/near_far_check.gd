extends SceneTree
## Things with one version for near and another for far (near_far.json, DetailGroup_Update 001e6a30): from close by only the near one is there, from far away only the other, and behind the camera the near one.
## godot --headless -s port/near_far_check.gd      NEAR_FAR=file tries another near_far.json; PICTURES=FOLDER, in a window: a picture of each

var wrong := 0
var _cases := 0                    # and how many were tried


## Begins; rooms take some rounds to be there.
func _initialize() -> void:
	_run()


## Every thing of the list, in its room.
func _run() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var other := OS.get_environment("NEAR_FAR")
	var path := other if other else data.path_join("near_far.json")
	if not FileAccess.file_exists(path):
		print("near_far_check: no %s, 1 WRONG" % path)
		quit(1)
		return
	PortFacing._near_far = JSON.parse_string(FileAccess.get_file_as_string(path))
	PortField.silent = true
	await process_frame
	for id: String in PortFacing._near_far:
		var field := PortField.new()
		field.state.clock = 12 * PortState.HOUR
		root.add_child(field)
		field.start(data, Mods.new("", true), id, 1)
		field.hand_out()
		for i in 60:
			await physics_frame
		field.set_physics_process(false)
		field.set_process(false)
		for v: Array in PortFacing._near_far[id]:
			var at := Vector3(v[0], -v[1], -v[2]) * 0.01
			var most := float(v[3]) * 0.01
			for x: Array in [["close by", 0.9 * most, true], ["far away", 1.1 * most, false], ["behind", -2.0 * most, true]]:
				field.camera.global_transform = Transform3D(Basis.IDENTITY, at + Vector3(0.3 * most, 1, x[1]))
				for n in field.facing.look(field.camera.global_transform, field.room):
					field._paint(n)
				for i in 2:
					for n: float in v[4 + i]:
						_is_seen(field, id, int(n), x[0], (i == 0) == x[2])
				if OS.get_environment("PICTURES"):
					field.camera.current = true
					for i in 3:
						await process_frame
					root.get_texture().get_image().save_png("%s/%s_%s.png" % [OS.get_environment("PICTURES"), id, x[0]])
		field.queue_free()
		for i in 4:
			await process_frame
	print(preload("res://port/verdict.gd").line("near_far_check", _cases, wrong))
	quit()


## Says whether node n of the room is there as it should.
func _is_seen(field: PortField, id: String, n: int, where: String, should: bool) -> void:
	_cases += 1
	var o: Node3D = field.room._live[n][0]
	var is_: bool = o.is_visible_in_tree() and field.facing.shares.get(n, 1.0) > 0
	print("%s, %s, from %s: %s" % [id, o.name, where, "there" if is_ else "not there"])
	if is_ != should or (not should and o.is_visible_in_tree()):
		wrong += 1
		print("  WRONG, visible %s, share %s" % [o.is_visible_in_tree(), field.facing.shares.get(n)])
