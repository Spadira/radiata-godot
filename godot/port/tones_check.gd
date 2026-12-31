extends SceneTree
## Does a surface come out in the colour it asks for? Every step from 0 to 255 is drawn through the room's own shader and through tones.gdshaderinc alone, and read out of the picture again; more than 1 beside it is a fault.
## Godot --rendering-driver opengl3 --position 4000,4000 -s port/tones_check.gd   (needs a window)

const ALONE := "shader_type spatial; render_mode unshaded; uniform float grey;\n#include \"res://tones.gdshaderinc\"\nvoid fragment() { ALBEDO = shown(vec3(grey), OUTPUT_IS_SRGB); }"


## Two rows of 256 squares, and the colours read out of their middles.
func _initialize() -> void:
	RenderingServer.global_shader_parameter_set("light", Vector3.ONE)
	var view := SubViewport.new()
	view.size = Vector2i(1024, 8)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.size = 2
	eye.position.z = 5
	view.add_child(eye)
	var alone := Shader.new()
	alone.code = ALONE
	for i in 256:
		for row in 2:
			var o := MeshInstance3D.new()
			var sheet := QuadMesh.new()
			o.mesh = sheet
			o.position = Vector3(i - 127.5, 0.5 - row, 0)
			var m := ShaderMaterial.new()
			m.shader = Room.SOLID if row else alone
			if row:
				m.set_shader_parameter("foggy", false)
				m.set_shader_parameter("tint", Color(i / 255.0 * 128 / 255, i / 255.0 * 128 / 255, i / 255.0 * 128 / 255))
			else:
				m.set_shader_parameter("grey", i / 255.0)
			o.material_override = m
			view.add_child(o)
	for i in 4:
		await process_frame
	var picture := view.get_texture().get_image()
	var wrong := 0
	for row in 2:
		var off := []
		for i in 256:
			var got := roundi(picture.get_pixel(i * 4 + 2, row * 4 + 2).g * 255)
			if absi(got - i) > 1:
				off.append("%d came out as %d" % [i, got])
		wrong += off.size()
		print("%s: %d of 256 wrong %s" % ["the room's shader" if row else "alone", off.size(), off.slice(0, 12)])
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
