extends SceneTree
## The skin of Zerotone and Skypulsar that shows what is behind it (PortWarp, GLASS in surface.gdshaderinc). Needs a window.
## A see-through board of four colours stands behind a leaf with that material: each corner of the leaf has to show the colour of its own corner of the board, the right way up; at opacity 0
## the second view sleeps. Then both creatures are read, and each must be found.
## godot --rendering-driver opengl3 -s port/skins_check.gd

const COLOURS := [Color(0.9, 0.1, 0.1), Color(0.1, 0.8, 0.1), Color(0.1, 0.2, 0.9), Color(0.8, 0.8, 0.1)]      # above left, above right, below left, below right

var _wrong := 0


## Begins; pictures have to be waited for.
func _initialize() -> void:
	_go()


## Counts a fault and says which.
func _is(right: bool, what: String) -> void:
	if not right:
		_wrong += 1
		print("WRONG ", what)


## Builds the stage and asks for all of it.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	RenderingServer.global_shader_parameter_set("fog_curve", Vector2(1, 0))
	RenderingServer.global_shader_parameter_set("drop_near", 0.0)
	var stage := Node3D.new()
	root.add_child(stage)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.position = Vector3(0, 0, 4)
	camera.cull_mask = 1 | PortWarp.LAYER | PortWarp.BODY
	for i in 4:                                          # see-through, so Godot's own copy of the picture would lack it
		var how := StandardMaterial3D.new()
		how.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		how.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		how.albedo_color = COLOURS[i]
		stage.add_child(_board(Vector3(-5 if i % 2 == 0 else 5, 5 if i < 2 else -5, -2), 10, how))
	var glass := ShaderMaterial.new()
	glass.shader = Room.glassy(false)
	glass.set_shader_parameter("glass", Vector3(0.02, 0.83333, 0.83333))
	glass.set_shader_parameter("lit", false)
	var leaf := _board(Vector3.ZERO, 2, null)
	leaf.set_surface_override_material(0, glass)
	var figure := Node3D.new()
	figure.add_child(leaf)
	stage.add_child(figure)
	PortWarp.add_skins(figure)
	_is(leaf.layers == PortWarp.BODY, "the leaf is not on its layer")
	var shown := await _picture(camera)
	var middle := shown.get_size() / 2
	for i in 4:
		var at := middle + Vector2i(-60 if i % 2 == 0 else 60, -60 if i < 2 else 60)
		var got := shown.get_pixelv(at)
		_is(absf(got.r - COLOURS[i].r) + absf(got.g - COLOURS[i].g) + absf(got.b - COLOURS[i].b) < 0.06, "corner %d: %s instead of %s" % [i, got, COLOURS[i]])
	_is(PortWarp._view.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "the second view sleeps although the skin is seen")
	glass.set_shader_parameter("tint", Vector4(1, 1, 1, 0))
	await _picture(camera)
	_is(PortWarp._view.render_target_update_mode == SubViewport.UPDATE_DISABLED, "the second view is awake at opacity 0")
	figure.free()
	await _picture(camera)
	_is(not is_instance_valid(PortWarp._view), "the second view stays when nothing needs it")
	for file: String in ["1460", "1544", "1083"]:
		var body: Array = PortStock.body(data, file, Mods.new("", true))
		var who := body[0] as Node3D
		stage.add_child(who)
		var before := PortWarp._skins.size()
		PortWarp.add_skins(who)
		_is(PortWarp._skins.size() - before == int(file != "1083"), "%s has %d such meshes" % [file, PortWarp._skins.size() - before])
		who.free()
	print("skins_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())


## A square with this side in metres; its corners have the colour the console shows as it is.
func _board(at: Vector3, side: float, how: Material) -> MeshInstance3D:
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	var h := side / 2
	all[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-h, h, 0), Vector3(h, h, 0), Vector3(-h, -h, 0), Vector3(h, -h, 0)])
	all[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	var c := Color8(128, 128, 128)
	all[Mesh.ARRAY_COLOR] = PackedColorArray([c, c, c, c])
	all[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 1, 3, 2])
	var o := MeshInstance3D.new()
	o.mesh = ArrayMesh.new()
	(o.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	o.material_override = how
	o.position = at
	return o


## The picture as this camera has it.
func _picture(camera: Camera3D) -> Image:
	for i in 4:
		PortWarp.show_through(camera)
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()
