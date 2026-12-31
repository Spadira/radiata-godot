extends SceneTree
## Pictures of the two creatures whose skin shows what is behind them, and what that costs:  -s port/skins_shots.gd -- FOLDER [speed]
## A creature stands alone in a room it lives in, its second skin wholly on: once with Godot's own copy of the picture (solid things only, upside down: as it was), once with the second view.
## speed: milliseconds of the graphics card, middle and longest of 300 pictures, skin off and on, at 1920 x 1080 and 3840 x 2160.

const WHERE := [["1460", "14a", 1], ["1460", "14c", 1], ["1544", "11c", 1]]     # file of the figure, room, way in


var _field: PortField              # the game that runs, held still


## Begins; pictures have to be waited for.
func _initialize() -> void:
	_go()


## One room after the other.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new("", true)
	PortField.silent = true
	await process_frame
	for one: Array in WHERE:
		var field := PortField.new()
		field.state.clock = 12 * PortState.HOUR
		root.add_child(field)
		field.start(data, mods, one[1], one[2])
		field.hand_out()
		for i in 40:
			await physics_frame
		var who := Person.open(data, one[0], mods)
		field.add_child(who)
		field.set_physics_process(false)
		field.set_process(false)
		var ahead := -field.camera.global_basis.z
		ahead = Vector3(ahead.x, 0, ahead.z).normalized()
		who.global_position = field.jack.at * Vector3(0.01, -0.01, -0.01) + ahead.cross(Vector3.UP) * -1.2
		who.rotation.y = field.camera.global_rotation.y + 0.6
		var middle := who.global_position + Vector3.UP * 0.8
		field.camera.look_at_from_position(middle - ahead * 7 + Vector3.UP * 1.2, middle)
		field.look_round()
		_field = field
		for m: Node3D in who.find_children("*", "MeshInstance3D", true, false):
			if str(m.name).begins_with("SHADOW"):
				m.visible = false
			elif Room.has_own(m):
				Room.tint_own(m, 0x3f404040)      # not quite whole: that gives him materials of his own
		PortWarp.add_skins(who)
		if args.size() > 1:
			await _speed(field, who, one)
		else:
			await _shoot("%s/%s_%s_after.png" % [args[0], one[1], one[0]])
			_as_before(who)
			await _shoot("%s/%s_%s_before.png" % [args[0], one[1], one[0]])
		field.queue_free()
		for i in 4:
			await process_frame
	print("done")
	OS.kill(OS.get_process_id())


## What the field does once a picture for the glow and for what bends.
func _process(_delta: float) -> bool:
	if is_instance_valid(_field) and not _field.is_queued_for_deletion():
		_field.glow.show_through(_field.camera)
		PortWarp.show_through(_field.camera)
	return false


## Saves a picture.
func _shoot(path: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)


## Gives the skin the shader it had: the copy Godot makes once the solid things are drawn, read the wrong way up.
func _as_before(who: Node) -> void:
	var text := FileAccess.get_file_as_string("res://surface.gdshaderinc").replace("ground : hint_default_black", "ground : hint_screen_texture").replace("clip.xy * 0.5 * glass.yz", "clip.xy * vec2(0.5, -0.5) * glass.yz")
	for m: MeshInstance3D in who.find_children("*", "MeshInstance3D", true, false):
		for s in m.get_surface_override_material_count():    # figures of one kind share their materials
			m.set_surface_override_material(s, m.get_surface_override_material(s).duplicate())
		for how in PortWarp._glassy_of(m):
			var old := Shader.new()
			old.code = how.shader.code.replace("#include \"res://surface.gdshaderinc\"", text)
			var tint: Variant = how.get_shader_parameter("tint")
			how.shader = old
			how.set_shader_parameter("tint", tint)


## Times of the graphics card for the usual picture and the second view together.
func _speed(field: PortField, who: Node, one: Array) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var large := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(large, true)
	for size: Vector2i in [Vector2i(1920, 1080), Vector2i(3840, 2160)]:
		root.size = size
		for on: bool in [false, true, false, true]:
			for m: Node3D in who.find_children("*", "MeshInstance3D", true, false):
				if Room.has_own(m):
					Room.tint_own(m, 0x3f404040 if on else 0x00404040)
			var card := []
			var whole := []
			var was := 0
			for i in 330:
				await RenderingServer.frame_post_draw
				if i == 5 and is_instance_valid(PortWarp._view):
					RenderingServer.viewport_set_measure_render_time(PortWarp._view.get_viewport_rid(), true)
				var now := Time.get_ticks_usec()
				if i >= 30:
					var ms := RenderingServer.viewport_get_measured_render_time_gpu(large)
					if on:
						ms += RenderingServer.viewport_get_measured_render_time_gpu(PortWarp._view.get_viewport_rid())
					card.append(ms)
					whole.append((now - was) / 1000.0)
				was = now
			card.sort()
			whole.sort()
			print("room %s, %s, %s, skin %s: card %.2f ms (longest %.2f), picture %.2f ms (longest %.2f)" % [one[1], one[0], root.size, "on " if on else "off", card[150], card[-1], whole[150], whole[-1]])
