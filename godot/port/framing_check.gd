extends SceneTree
## Is the picture cut as the original cuts it, 448 of 480 lines (Camera_SetUsualLens 0027af70)?  Needs a window:  --rendering-driver opengl3 --position 4000,4000 -s port/framing_check.gd
## A sheet drawn with the room's shader: as wide as without, 480 / 448 times as high, where PortFraming.seen_at says it is; a flat thing laid before the camera (PortMark.flat_room)
## stays as it is; and the camera of the rooms does it.

const SIZE := Vector2i(960, 540)

var _wrong := 0
var _view := SubViewport.new()
var _eye := Camera3D.new()


## One line of the result; counts what is further off than it may be.
func _tell(what: String, got: float, want: float, off := 1.5) -> void:
	_wrong += int(absf(got - want) > off)
	print("%s: %.1f%s" % [what, got, "" if absf(got - want) <= off else "  WRONG, should be %.1f" % want])


## The box round everything white in the picture.
func _white() -> Rect2:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var p := _view.get_texture().get_image()
	var box := Rect2()
	for y in SIZE.y:
		for x in SIZE.x:
			if p.get_pixel(x, y).r > 0.5:
				box = box.expand(Vector2(x, y)) if box.size or box.position else Rect2(x, y, 0.01, 0.01)
				box = box.expand(Vector2(x + 1, y + 1))
	return box


## The same sheet without and with it.
func _initialize() -> void:
	RenderingServer.global_shader_parameter_set("light", Vector3.ONE)
	_view.size = SIZE
	_view.own_world_3d = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_eye.keep_aspect = Camera3D.KEEP_WIDTH
	_eye.fov = rad_to_deg(2 * atan(0.4094))
	_eye.position.z = 5
	_eye.cull_mask = 1
	_view.add_child(_eye)
	var o := MeshInstance3D.new()
	var sheet := QuadMesh.new()
	o.mesh = sheet
	o.position = Vector3(0.3, 0.55, 0)
	var m := ShaderMaterial.new()
	m.shader = Room.SOLID
	m.set_shader_parameter("foggy", false)
	m.set_shader_parameter("tint", Color(0.5, 0.5, 0.5))
	o.material_override = m
	_view.add_child(o)
	var before := await _white()
	_tell("the sheet is seen", float(before.size.x > 50 and before.size.y > 50), 1, 0)
	PortFraming.on(_eye)
	var now := await _white()
	_tell("as wide as before", now.size.x, before.size.x)
	_tell("so much higher", now.size.y, before.size.y * 480 / 448)
	var middle := PortFraming.seen_at(_eye, o.position)
	_tell("its middle across", now.get_center().x, middle.x)
	_tell("its middle down", now.get_center().y, middle.y)
	_tell("the original's half angle up and down", 0.4094 * SIZE.y / SIZE.x / PortFraming.tall(_eye), 0.2149, 0.0002)
	o.transform = PortMark.flat_room(_eye)
	sheet.size = Vector2(1, 1)
	var flat := await _white()
	_eye.cull_mask = 1
	o.transform = PortMark.flat_room(_eye)
	var flat_before := await _white()
	_tell("a flat thing is as high as it was", flat.size.y, flat_before.size.y)
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.set_process(false)
	field.start(ProjectSettings.globalize_path("res://").path_join("../data").simplify_path(), Mods.new("", false), "a3", 1)
	_tell("the camera of the rooms does it", PortFraming.tall(field.camera), 480.0 / 448, 0.001)
	print("framing_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())
