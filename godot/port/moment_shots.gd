extends SceneTree
## Saved moments of the original, looked at through the original's own camera:  -s port/moment_shots.gd -- FOLDER KEY,KEY,..  [OUT] [own]
## FOLDER holds KEY.save (a saved game in the original's form) and KEY.json {room, clock, eye, target, half, who: [[number, copy, x, y, z, turn as a quaternion], ..]}. Leaves OUT/KEY.png to be laid beside
## the original's picture. "own" keeps the port's own camera. "calm": no enemy begins a fight meanwhile. Prints how far that camera is from the original's, and who is missing or too many.

const Field := preload("res://port/field.gd")  # the script, to have it read before


## Starts the work; the engine wants this to return at once.
func _initialize() -> void:
	_go()


## All moments one after another: the saved part is loaded, runs for four seconds, everybody is put where the original had them, camera likewise, picture. at=X,Y tells what is seen there.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", true)
	var out: String = args[2] if args.size() > 2 else args[0]
	PortField.silent = true
	for key in args[1].split(",", false):
		var d := PortSaveOriginal.read(args[0].path_join(key + ".save"), data)
		var m: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(key + ".json")))
		if not d:
			print(key, "  the saved part cannot be read")
			continue
		d.room = m.room
		d.by_bed = false
		var here: Array = m.who.filter(func(w: Array) -> bool: return w[0] == 1)
		if here:
			d.at = here[0].slice(2, 5)
			d.heading = _way(here[0])
		var field := PortSave.go_on(root, d, data, mods)
		if not field:
			print(key, "  room %s is not converted" % m.room)
			continue
		PortPad.notes = false
		if args.has("calm"):
			field.fights = false
		field.state.clock = int(m.clock) - 255 * 60
		field.people.begin_day()
		for i in 240:                        # so that what falls or rises has come all its way
			await physics_frame
		field.state.clock = int(m.clock)
		var had := {}
		var missing := []
		for w: Array in m.who:
			var id := int(w[0]) | int(w[1]) << 16
			had[id] = true
			var one: PortPeople.One = field.people.ones.get(id)
			var a: PortActor = field.jack if w[0] == 1 else one.actor if one else null
			if not a:
				missing.append("%d.%d" % [w[0], w[1]])
				continue
			if a.hung_on or a.part:                          # for him these numbers count from what he hangs on: his own script has put him there
				continue
			a.at = Vector3(w[2], w[3], w[4])
			a.heading = _way(w)
		for i in 3:
			await physics_frame
		var more := field.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null and not had.has(o.id)).map(func(o: PortPeople.One) -> String: return "%d.%d" % [o.id & 0xffff, o.id >> 16])
		var eye := Vector3(m.eye[0], -m.eye[1], -m.eye[2]) * 0.01
		var to := Vector3(m.target[0], -m.target[1], -m.target[2]) * 0.01
		var off := field.camera.position.distance_to(eye)
		var turned := rad_to_deg((-field.camera.basis.z).angle_to((to - eye).normalized()))
		var wide := absf(tan(deg_to_rad(field.camera.fov) / 2) - m.half[0])
		if not args.has("own"):
			await process_frame
			field.set_physics_process(false)
			field.set_process(false)
			field.camera.look_at_from_position(eye, to + Vector3(0.0001, 0, 0))
			field.camera.fov = rad_to_deg(2 * atan(m.half[0]))
			field.look_round()
			field.glow.show_through(field.camera)            # as the field does once a picture
			field.shadows.show_between(field._who_is_seen(), eye, eye - field.camera.basis.z * 5)
		for i in 3:                                          # the soft glow has views of its own
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join(key + "_p.png"))
		print("%s  room %s %.1f h: camera %.2f m, %.1f degrees, %.3f wide apart; missing %s, more %s" % [key, m.room, fmod(m.clock / 216000.0, 24), off, turned, wide, missing, more])
		for a in args:
			if a.begins_with("at="):
				await _what_is_at(Vector2i(int(a.get_slice("=", 1).get_slice(",", 0)), int(a.get_slice(",", 1))))
		field.free()
	OS.kill(OS.get_process_id())


## Names every object without which this point of the picture looks different.
func _what_is_at(p: Vector2i) -> void:
	var before := root.get_texture().get_image().get_pixelv(p)
	print("  at %s: %s" % [p, before])
	for o: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var g := o as GeometryInstance3D
		if not g.is_visible_in_tree():
			continue
		g.visible = false
		await process_frame
		await RenderingServer.frame_post_draw
		var now := root.get_texture().get_image().get_pixelv(p)
		if absf(now.r - before.r) + absf(now.g - before.g) + absf(now.b - before.b) > 0.04:
			print("  %s  size %s  -> %s  %s %s" % [root.get_path_to(g), g.get_aabb().size.snappedf(0.01), now, g.global_transform, g.custom_aabb])
		g.visible = true


## Heading in radians of somebody in the list `who` (w[5] = turn of the body as a quaternion, which the game holds the other way round).
func _way(w: Array) -> float:
	return -2 * atan2(w[5][1], w[5][3])
