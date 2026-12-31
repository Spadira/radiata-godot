extends SceneTree
## What bends the picture (PortWarp): lying flat it must show just what lies behind it, bent it must not, and with its opacity at 0 nothing may differ. Needs a window.
## godot --rendering-driver opengl3 -s port/warps_check.gd

const ROOM := "3da"                # laboratory with three of them
const SAME := 4.0                  # of 255, on the average of the dots that differ at all: the copy is 512 dots high and so a little soft

## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## Each of them alone before a camera of its own, four pictures: without it, bent, flat, and with no opacity.
func _go() -> void:
	await process_frame
	PortField.silent = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var room := Room.open(data, ROOM, Mods.new("", true))
	root.add_child(room)
	var warps := PortWarp.open(data, ROOM, room)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = 40
	var wrong := int(warps.size() != 3)
	var said := []
	for n: int in warps:
		var w: PortWarp = warps[n]
		var at := w.global_position
		camera.look_at_from_position(at + Vector3(0.3, 0.4, 4), at)
		var values := w._values.duplicate()
		for other: PortWarp in warps.values():
			other.visible = false
		var bare := await _picture(camera)
		w.visible = true
		var bent := await _picture(camera)
		var how := w.material_override as ShaderMaterial
		how.set_shader_parameter("waves", Vector3.ZERO)
		how.set_shader_parameter("twist", Vector3.ZERO)
		how.set_shader_parameter("zoom", Vector2.ONE)
		var flat := await _picture(camera)
		how.set_shader_parameter("colour", Vector4(1, 1, 1, 0))
		how.set_shader_parameter("rim", Vector4(1, 1, 1, 0))
		var clear := await _picture(camera)
		for k: String in values:
			how.set_shader_parameter(k, values[k])
		var line := [n, _apart(bare, bent), _apart(bare, flat), _apart(bare, clear)]
		said.append(line)
		if line[2] > SAME or line[1] < 2 * line[2] or line[3] > 0.01:
			wrong += 1
			print("WRONG ", line)
	print("node, bent, flat, clear (mean of 255 against the picture without): ", said)
	print("%d WRONG" % wrong)
	quit(int(wrong > 0))


## The picture as this camera has it.
func _picture(camera: Camera3D) -> Image:
	for i in 3:
		PortWarp.show_through(camera)
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


## Mean difference of the dots in the middle of two pictures.
static func _apart(a: Image, b: Image) -> float:
	var sum := 0.0
	var many := 0
	for y in range(a.get_height() / 3, a.get_height() * 2 / 3, 2):
		for x in range(a.get_width() / 3, a.get_width() * 2 / 3, 2):
			var c := a.get_pixel(x, y)
			var d := b.get_pixel(x, y)
			sum += (absf(c.r - d.r) + absf(c.g - d.g) + absf(c.b - d.b)) / 3 * 255
			many += 1
	return snappedf(sum / many, 0.001)
