extends SceneTree
## Pictures of the shadows by lamps that light every corner by itself, in the four rooms that have one:  -s port/shadow_corner_shots.gd -- FOLDER
## Jack stands where such a lamp is the strongest within its cone: one picture without its shadow and one with it. In d9 the lamp throws none: there he stands at way in 1, as in the original's picture.

const ROOMS := {"2a": [46, 1], "2b": [7, 1], "53": [13, 1], "d9": [12, 1]}      # room -> node of the lamp, way in


## Begins; pictures have to be waited for.
func _initialize() -> void:
	_go()


## One room after the other, one way in after the other.
func _go() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", true)
	PortField.silent = true
	await process_frame
	for room: String in ROOMS:
		var field := PortField.new()
		field.state.clock = 12 * PortState.HOUR
		root.add_child(field)
		field.start(data, mods, room, ROOMS[room][1])
		field.hand_out()
		for i in 40:
			await physics_frame
		if room != "d9":
			_put(field, ROOMS[room][0])
		for i in 4:                                          # soon, before a door takes him elsewhere
			await physics_frame
		var n: int = field.figure.casters.keys()[0]
		var mesh := field.jack.part_at(field.jack.moves.parent_of(n), field.jack.at)
		print("%s: Jack at %s, lamps %s" % [room, field.jack.at, field.shadows.lamps_for(mesh, 1, NAN, mesh, 121)])
		field.set_physics_process(false)
		field.set_process(false)
		var all: Array = field.shadows._lamps
		for side in ([0] if room == "d9" else [0, 1, 2, 3]):
			if room != "d9":
				_look(field, side)
			field.shadows._lamps = all
			await _shoot(field, "%s/%s_%d_after.png" % [out, room, side])
			field.shadows._lamps = all.filter(func(l: Dictionary) -> bool: return int(l["corner"]) == 0)
			await _shoot(field, "%s/%s_%d_before.png" % [out, room, side])
		field.queue_free()
		for i in 4:
			await process_frame
	print("done")
	OS.kill(OS.get_process_id())


## Puts Jack on the floor before that lamp, where it makes the darkest shadow inside its cone and does not stand at an edge.
func _put(field: PortField, node: int) -> void:
	var l: Dictionary = field.shadows._lamps.filter(func(x: Dictionary) -> bool: return int(x["node"]) == node)[0]
	var from := field.shadows._place(node, l["place"])
	var axis := (field.shadows._place(int(l["looks_at"]), l["target"]) - from).normalized() if l["target"] else Vector3(l["axis"][0], l["axis"][1], l["axis"][2]).normalized()
	var best := INF
	var there := Vector3.INF
	for x in range(-600, 601, 30):
		for z in range(-600, 601, 30):
			var at := from + Vector3(x, 0, z)
			at.y = field.ground.below(at, PackedInt32Array([-1, -1]))
			if not is_finite(at.y) or at.y < from.y + 200:
				continue
			var mesh := at - Vector3(0, 147, 0)
			var edge := false
			for off: Vector3 in [Vector3(80, 0, 0), Vector3(-80, 0, 0), Vector3(0, 0, 80), Vector3(0, 0, -80)]:
				edge = edge or absf(field.ground.below(at + off, PackedInt32Array([-1, -1])) - at.y) > 50
			if not edge and (mesh - from).normalized().dot(axis) > cos(deg_to_rad(float(l["edge"]) * 0.8)) and mesh.distance_to(from) < best:
				best = mesh.distance_to(from)
				there = at
	if there.is_finite():
		field.jack.at = there


## The camera three metres beside Jack, on one of four sides, looking down on him.
func _look(field: PortField, side: int) -> void:
	var middle := field.jack.at * Vector3(0.01, -0.01, -0.01) + Vector3.UP * 0.7
	field.camera.look_at_from_position(middle + Vector3(3, 2.6, 0).rotated(Vector3.UP, PI / 2 * side + 0.4), middle)
	field.look_round()


## Saves what is seen now.
func _shoot(field: PortField, file: String) -> void:
	field.shadows.show_between(field._who_is_seen(), field.camera.position, field.camera.position - field.camera.basis.z * 5)
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(file)
