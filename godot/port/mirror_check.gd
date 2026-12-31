extends SceneTree
## Which point of its picture a mirror shows for a direction, as program 944 of VU0 has it (Reflection_Map 00218240):  -s port/mirror_check.gd      needs a window

const SIZE := 8  # dots of a field
# direction the look is thrown back to (axes of the port), and the point: worked out by running the program of the disc
const ALL := [[0.6957, 0.0767, 0.7142, 0.8752, 0.4717], [-0.3607, 0.7816, -0.5089, 0.3941, 0.1836], [-0.1686, -0.1378, -0.976, 0.4705, 0.5505], [-0.8445, 0.4946, -0.2056, 0.2912, 0.3108],
	[-0.1155, -0.1177, 0.9863, 0.0201, 0.5432], [-0.7707, 0.4202, 0.479, 0.1542, 0.3411], [0.4255, 0.8311, 0.3581, 0.8682, 0.1594], [0.9408, -0.3364, 0.0413, 0.7576, 0.6257]]


## The tree has to stand first.
func _initialize() -> void:
	_run.call_deferred()


## One field for each direction, in colours that say the place in the picture.
func _run() -> void:
	var places := Image.create_empty(256, 256, false, Image.FORMAT_RGBAF)
	for y in 256:
		for x in 256:
			places.set_pixel(x, y, Color((x + 0.5) / 256, (y + 0.5) / 256, 0))
	var shader := Shader.new()
	shader.code = "shader_type spatial;\nrender_mode unshaded;\n#include \"res://surface.gdshaderinc\"\nuniform sampler2D of : filter_linear, repeat_enable;\nuniform vec3 way;\nvoid fragment() { ALBEDO = vec3(0.5 + surface(of, UV, vec2(0.0, 1.0), -way, way, mat4(1.0)).rg / 2.0, 0.0); }"
	var view := SubViewport.new()
	view.size = Vector2i(SIZE * ALL.size(), SIZE)
	view.use_hdr_2d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.own_world_3d = true
	root.add_child(view)
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.size = 1
	eye.position = Vector3((ALL.size() - 1) / 2.0, 0, 5)
	view.add_child(eye)
	for i in ALL.size():
		var field := MeshInstance3D.new()
		field.mesh = QuadMesh.new()
		field.position.x = i
		var paint := ShaderMaterial.new()
		paint.shader = shader
		paint.set_shader_parameter("of", ImageTexture.create_from_image(places))
		paint.set_shader_parameter("way", Vector3(ALL[i][0], ALL[i][1], ALL[i][2]))
		field.material_override = paint
		view.add_child(field)
	for i in 4:
		await process_frame
	var got := view.get_texture().get_image()
	var wrong := 0
	for i in ALL.size():
		var c := got.get_pixel(i * SIZE + SIZE / 2, SIZE / 2) * 2 - Color.WHITE      # the dark half is kept too coarsely
		var good: bool = absf(c.r - ALL[i][3]) < 0.004 and absf(c.g - ALL[i][4]) < 0.004
		wrong += int(not good)
		print("%s  %s: %.4f %.4f, there %s %s" % ["right" if good else "WRONG", ALL[i].slice(0, 3), c.r, c.g, ALL[i][3], ALL[i][4]])
	print("mirror_check: %d WRONG" % wrong)
	quit(wrong)
