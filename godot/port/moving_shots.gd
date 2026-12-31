extends SceneTree
## Pictures of single things in rooms, from close by, at several moments:  -s port/moving_shots.gd -- FOLDER ROOM:NODE:METRES[:SIDE][:hour=H] ...
## NODE as in moving_pictures.json; the camera stands METRES away on the side its first corner looks to (SIDE turns it, degrees). Three pictures each, 20 rounds apart: FOLDER/ROOM_NODE_0.png and so on.
## With "eyes:FILE:0" the face of a figure instead, with its lids open, half and shut. "fps:ROOM" prints how long a picture takes there, over 300 pictures.


## Begins; the rest is _go().
func _initialize() -> void:
	_go()


## All that was asked for, one after the other.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", true)
	PortField.silent = true
	PortPad.for_tests = true
	var field := PortField.new()
	root.add_child(field)
	var eye := Camera3D.new()
	eye.cull_mask = 3
	eye.fov = 45
	root.add_child(eye)
	var begun := false
	for a in args.slice(1):
		var p := a.split(":")
		if p[0] == "eyes":
			await _eyes(data, mods, p[1], args[0], eye)
			continue
		var room := p[1] if p[0] == "fps" else p[0]
		field.state.clock = int(float(a.get_slice("hour=", 1) if "hour=" in a else "12") * PortState.HOUR)
		if not (field.enter(room, 1) if begun else field.start(data, mods, room, 1)):
			print(a, "  cannot be entered")
			continue
		begun = true
		if p[0] == "fps":
			await _speed(room, field)
			continue
		var o := field.room.part(int(p[1]))
		if not o:
			print(a, "  has nothing to see")
			continue
		var m: MeshInstance3D = o if o is MeshInstance3D else o.find_children("*", "MeshInstance3D", true, false)[0]
		var middle := m.global_transform * m.get_aabb().get_center()
		var normal := (m.global_basis * (m.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL] as PackedVector3Array)[0]).normalized()
		if absf(normal.y) > 0.8:
			normal = Vector3(0.5, 0.7, 0.5).normalized()
		if p.size() > 3 and p[3].is_valid_float():
			normal = normal.rotated(Vector3.UP, deg_to_rad(float(p[3])))
		eye.look_at_from_position(middle + normal * float(p[2]) + Vector3(0.001, 0, 0), middle)
		eye.current = true
		field.jack.shown = false
		for k in 3:
			for i in 20:
				await physics_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(args[0].path_join("%s_%s_%d.png" % [room, p[1], k]))
		print(a, "  moving: ", field.motion.pictures.shown().filter(func(x: Array) -> bool: return x[0] == int(p[1])) if field.motion.pictures else "none")
	OS.kill(OS.get_process_id())


## A figure's face with its lids open, half shut and shut.
func _eyes(data: String, mods: Mods, file: String, to: String, eye: Camera3D) -> void:
	var figure := Person.open(data, file, mods)
	root.add_child(figure)
	figure.position = Vector3(0, 500, 0)
	var moves := PortMoves.open(data, file)
	var face := PortFace.open(data, file, moves, figure)
	var o := figure.part((face._films[PortFace.LIDS] as PortPictures.Moving).node)
	var m: MeshInstance3D = o if o is MeshInstance3D else o.find_children("*", "MeshInstance3D", true, false)[0]
	await process_frame
	var box := m.global_transform * m.get_aabb()
	var middle := box.get_center()
	var far := maxf(box.size.length() * 1.3, 0.3)
	eye.look_at_from_position(middle + Vector3(0.6, 0.25, -0.8).normalized() * far, middle)
	eye.current = true
	for k in 3:
		PortPictures.set_time(face._films[PortFace.LIDS], k * 45)
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(to.path_join("eyes_%s_%d.png" % [file, k]))
	figure.queue_free()


## Milliseconds a picture takes in this room, with the moving pictures and without.
func _speed(room: String, field: PortField) -> void:
	for i in 60:
		await process_frame
	var p := field.motion.pictures
	for with_ in [true, false, true, false]:
		field.motion.pictures = p if with_ else null
		if field.panes:
			for v in field.panes.get_children():
				(v as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS if with_ else SubViewport.UPDATE_DISABLED
		var t := Time.get_ticks_usec()
		for i in 300:
			await process_frame
		print("%s %s: %.3f ms a picture" % [room, "with" if with_ else "without", (Time.get_ticks_usec() - t) / 300000.0])
	if p:
		var n := Time.get_ticks_usec()
		for i in 1000:
			p.own(i)
		print("%s: %d things, %.4f ms a round" % [room, p._moving.size(), (Time.get_ticks_usec() - n) / 1e6])
