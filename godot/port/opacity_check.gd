extends SceneTree
## Opacity up to 255 / 128 against the console's rule (over.gdshaderinc), on one leaf before a plain board: colour x a + behind x (1 - a), added, taken away, each cut to 0..255.
## -s port/opacity_check.gd, needs a window.

const BEHIND := Vector3(196, 170, 106)   # the board: sand, as under the signs of a fight
const COLOUR := Vector3(0.6, 0.3, 0.45)  # of the leaf, 128 / 255 = 1 as the shaders take it

var _wrong := 0


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## A square before the camera, z = how near.
func _leaf(how: Material, wide: float, z: float, alpha: float) -> MeshInstance3D:
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-wide, wide, z), Vector3(wide, wide, z), Vector3(-wide, -wide, z), Vector3(wide, -wide, z)])
	all[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	all[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE])
	var c := Color(COLOUR.x, COLOUR.y, COLOUR.z, alpha)
	all[Mesh.ARRAY_COLOR] = PackedColorArray([c, c, c, c])
	all[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 1, 3, 2])
	var o := MeshInstance3D.new()
	o.mesh = ArrayMesh.new()
	(o.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	o.material_override = how
	return o


## All ways of blending at opacities below and above 1, by the object and by the corners.
func _go() -> void:
	if DisplayServer.get_name() == "headless":
		print("opacity_check needs a window")
		OS.kill(OS.get_process_id())
	await process_frame
	var view := SubViewport.new()
	view.size = Vector2i(64, 64)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var eye := Camera3D.new()
	eye.position.z = 2
	view.add_child(eye)
	var plain := StandardMaterial3D.new()
	plain.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	plain.albedo_color = Color8(int(BEHIND.x), int(BEHIND.y), int(BEHIND.z))
	view.add_child(_leaf(plain, 5, -1, 1))
	var white := ImageTexture.create_from_image(Image.create_from_data(1, 1, false, Image.FORMAT_RGBA8, PackedByteArray([255, 255, 255, 255])))
	for base: Shader in [Room.CLEAR, Room.LIGHT, Room.DARK]:
		for by_corner: bool in [false, true]:
			for a: float in [0.5, 1.0, 1.5, 1.9, 3.0]:
				if by_corner and a > 1.95:
					continue
				var m := ShaderMaterial.new()
				m.shader = Room.over(Room.shader(base, true))
				m.set_shader_parameter("picture", white)
				m.set_shader_parameter("lit", false)
				m.set_shader_parameter("foggy", false)
				m.set_shader_parameter("tint", Vector4(1, 1, 1, 1.0 if by_corner else a))
				if by_corner:
					m.set_shader_parameter("corner", 255.0 / 128.0)
				var o := _leaf(m, 0.8, 0, a * 128 / 255 if by_corner else 1.0)
				view.add_child(o)
				for i in 3:
					await process_frame
				await RenderingServer.frame_post_draw
				var got := view.get_texture().get_image().get_pixel(32, 32)
				o.free()
				var k := minf(a, 255.0 / 128.0)
				var c := (COLOUR * 255.0 / 128.0).minf(1) * 255
				var want := c * k + BEHIND * (1 - k) if base == Room.CLEAR else BEHIND + c * k if base == Room.LIGHT else BEHIND - c * k
				want = want.clampf(0, 255)
				var off := maxf(maxf(absf(got.r8 - want.x), absf(got.g8 - want.y)), absf(got.b8 - want.z))
				_wrong += int(off > 3)
				print("%s  %s, opacity %.1f %s: %d %d %d, by the rule %d %d %d" % ["ok   " if off <= 3 else "WRONG", {Room.CLEAR: "laid over", Room.LIGHT: "added", Room.DARK: "taken away"}[base], a, "in the corners" if by_corner else "of the object", got.r8, got.g8, got.b8, want.x, want.y, want.z])
	print("opacity_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())
