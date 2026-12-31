extends SceneTree
## Fur, shine and second pictures (PortCoats).
##   -s port/coats_check.gd                       headless too: every layers.json under data fits its figure or room
##   -s port/coats_check.gd -- rule               needs a window: the shaders against the console's rules, worked out here once more
##   -s port/coats_check.gd -- look OUT FILE ..   needs a window: OUT_FILE_1.png without and OUT_FILE_2.png with what is drawn again; a file may be room:121:NAME OF A THING
##   -s port/coats_check.gd -- speed MANY FILE ..  needs a window: time of the graphics card for so many of each, without and with

const LIGHT := Vector3(0.7, 0.6, 0.5)    # of the room in the first check

var _wrong := 0
var _cases := 0                    # and how many were tried


## Begins; pictures have to be waited for.
func _initialize() -> void:
	_go()


## Runs the part asked for.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	if args and args[0] == "rule":
		await _rule()
	elif args and args[0] == "look":
		await _look(data, args[1], args.slice(2))
	elif args and args[0] == "speed":
		await _speed(data, int(args[1]), args.slice(2))
	else:
		_files(data)
	print(preload("res://port/verdict.gd").line("coats_check", _cases, _wrong))
	OS.kill(OS.get_process_id())


## Counts a fault and says which.
func _is(right: bool, what: String) -> void:
	_cases += 1
	if not right:
		_wrong += 1
		if _wrong < 20:
			print("WRONG ", what)


## The file of a figure or room as Godot reads it, without pictures.
func _read(path: String) -> Node:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	return doc.generate_scene(state) if doc.append_from_file(path, state) == OK else null


## Every mesh that is named is there, and has as many corners and triangles more as the groups ask for.
func _files(data: String) -> void:
	var seen := 0
	var corners := [0, 0]                                # before, after
	for kind: String in ["persons", "rooms"]:
		for one in DirAccess.get_directories_at(data.path_join(kind)):
			var file := data.path_join("%s/%s/layers.json" % [kind, one])
			if not FileAccess.file_exists(file):
				continue
			seen += 1
			var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
			var root_ := _read(data.path_join("%s/%s/%s.gltf" % [kind, one, kind.trim_suffix("s")]))
			var before := {}
			for o: MeshInstance3D in root_.find_children("*", "MeshInstance3D", true, false):
				before[str(o.name)] = [o.mesh, _count(o.mesh)]
			PortCoats.lay(root_, file)
			for n: String in all:
				if not before.has(n):
					_is(false, "%s: no mesh %s" % [one, n])
					continue
				var more := Vector2i.ZERO
				for s: String in all[n]:
					for g: Dictionary in all[n][s]:
						var times: int = (g["fur"]["drawn"].size() if g.has("fur") else 0) + int(g.has("second"))
						for p: Array in g["parts"]:
							more += Vector2i(int(p[1]), int(p[3])) * times
				var now := _count((root_.find_child(n, true, false) as MeshInstance3D).mesh)
				var was: Vector2i = before[n][1]
				corners[0] += was.x
				corners[1] += now.x
				_is(now.y == was.y + more.y, "%s %s: %d triangles instead of %d" % [one, n, now.y, was.y + more.y])
			root_.free()
	print(seen, " figures and rooms; corners of their meshes with something drawn again: ", corners[0], " before, ", corners[1], " now")
	_is(seen > 0, "no layers.json at all")
	_depths(data)


## Corners that are used, and triangles.
func _count(m: ArrayMesh) -> Vector2i:
	var out := Vector2i.ZERO
	for s in m.get_surface_count():
		out += Vector2i(m.surface_get_array_len(s), m.surface_get_array_index_len(s) / 3)
	return out


## A square before the camera whose normal, mark and opacity are given.
func _leaf(how: Material, normal: Vector3, step: float, alpha: float) -> MeshInstance3D:
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, 1, 0), Vector3(1, 1, 0), Vector3(-1, -1, 0), Vector3(1, -1, 0)])
	all[Mesh.ARRAY_NORMAL] = PackedVector3Array([normal, normal, normal, normal])
	all[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ONE * 0.5, Vector2.ONE * 0.5, Vector2.ONE * 0.5, Vector2.ONE * 0.5])
	all[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2(0, -step), Vector2(0, -step), Vector2(0, -step), Vector2(0, -step)])
	var c := Color(0.5, 0.4, 0.3, alpha)
	all[Mesh.ARRAY_COLOR] = PackedColorArray([c, c, c, c])
	all[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 1, 3, 2])
	var o := MeshInstance3D.new()
	o.mesh = ArrayMesh.new()
	(o.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	o.material_override = how
	return o


## A small stage: [view, camera].
func _stage(size: Vector2i, ground: Color) -> Array:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = size
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var eye := Camera3D.new()
	var around := Environment.new()
	around.background_mode = Environment.BG_COLOR
	around.background_color = ground
	eye.environment = around
	view.add_child(eye)
	root.add_child(view)
	RenderingServer.global_shader_parameter_set("fog_curve", Vector2(1, 0))
	return [view, eye]


## The middle dot of the next picture, 0 to 255.
func _dot(view: SubViewport) -> Vector3:
	for i in 3:
		await RenderingServer.frame_post_draw
	var c := view.get_texture().get_image().get_pixelv(view.size / 2)
	return Vector3(c.r, c.g, c.b) * 255


## Each rule on one leaf: colour and opacity of a step of fur, opacity by the edge, the place in a mirror's picture.
func _rule() -> void:
	var stage := _stage(Vector2i(32, 32), Color.BLACK)
	var view: SubViewport = stage[0]
	var eye: Camera3D = stage[1]
	eye.position = Vector3(0, 0, 2)
	RenderingServer.global_shader_parameter_set("light", LIGHT)
	var white := ImageTexture.create_from_image(Image.create_from_data(1, 1, false, Image.FORMAT_RGBA8, PackedByteArray([255, 255, 255, 255])))
	var board := Image.create(256, 256, false, Image.FORMAT_RGBA8)      # says where it was read: red = across, green = down
	for y in 256:
		for x in 256:
			board.set_pixel(x, y, Color8(x, y, 0))
	var places := ImageTexture.create_from_image(board)
	for step: float in [0, 2, 4]:                        # fur: rgb = clamp(colour x light + step x change), opacity the same
		var grow := Vector4(0.02, 0.03, 0.04, -0.15)
		var m := _material(white, Room.CLEAR)
		m.set_shader_parameter("grow", grow)
		var o := _leaf(m, Vector3.BACK, step, 0.9)
		view.add_child(o)
		var got := await _dot(view)
		var lit := Vector3(0.5, 0.4, 0.3) * LIGHT + Vector3(grow.x, grow.y, grow.z) * step
		var wanted := (lit * 255 / 128.0).min(Vector3.ONE) * (0.9 + grow.w * step) * 255
		var off := (got - wanted).abs()
		_is(maxf(off.x, maxf(off.y, off.z)) < 2.5, "step %d: %s instead of %s" % [step, got, wanted])
		o.free()
	for turn: float in [0, 40, 70]:                      # edge: opacity = x + y (1 - share of the normal that faces the eye)^2
		var m := _material(white, Room.CLEAR)
		m.set_shader_parameter("edge", Vector2(0.2, 0.6))
		var o := _leaf(m, Vector3(sin(deg_to_rad(turn)), 0, cos(deg_to_rad(turn))), 0, 1)
		view.add_child(o)
		var got := await _dot(view)
		var wanted := 0.3 * LIGHT.z * 255 / 128.0 * (0.2 + 0.6 * pow(1 - cos(deg_to_rad(turn)), 2)) * 255
		_is(absf(got.z - wanted) < 2.5, "edge at %d degrees: %.1f instead of %.1f" % [turn, got.z, wanted])
		o.free()
	for over: bool in [false, true]:                     # beyond the border: held = the last dot, else the picture again. The leaf reads at 1.25 of the width
		var m := _material(places, Room.SOLID)
		m.set_shader_parameter("lit", false)
		m.set_shader_parameter("held", over)
		m.set_shader_parameter("shift", Vector2(0.75, 0))
		var o := _leaf(m, Vector3.BACK, 0, 1)
		view.add_child(o)
		var got := await _dot(view)
		var wanted := (255.0 if over else 63.5) * 0.5 * 255 / 128.0
		_is(absf(got.x - wanted) < 3, "border held %s: %.1f instead of %.1f" % [over, got.x, wanted])
		o.free()
	for n: Vector3 in [Vector3.BACK, Vector3(0.5, 0.2, 0.8).normalized(), Vector3(-0.3, 0.6, 0.7).normalized(), Vector3(0.1, -0.7, 0.7).normalized()]:
		var m := _material(places, Room.SOLID)           # mirror: the console's formula with its own axes, y and z turned
		m.set_shader_parameter("lit", false)
		m.set_shader_parameter("ball", 1)
		var o := _leaf(m, n, 0, 1)
		view.add_child(o)
		var got := await _dot(view)
		var g := Vector3(n.x, -n.y, -n.z)
		var e := Vector3(0, 0, -1)                       # the eye stands before it: +z here is -z there
		var r := 2 * g * g.dot(e) - e
		var q := sqrt(8 * (1 - r.y))
		var uv := Vector2(r.x + q / 2, r.z + q / 2) / q
		var wanted := Vector2(uv.x * 256 - 0.5, uv.y * 256 - 0.5) * Vector2(0.5, 0.4) * 255 / 128.0
		_is(absf(got.x - wanted.x) < 3 and absf(got.y - wanted.y) < 3, "mirror %s: %s instead of %s" % [n, got, wanted])
		o.free()


## A material as Room.paint makes them.
func _material(picture: Texture2D, how: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Room.shader(how, true)
	m.set_shader_parameter("picture", picture)
	return m


## Pictures without and with, seen from the front and a little from the side; the light is that of a clear day.
func _look(data: String, out: String, files: Array) -> void:
	var stage := _stage(Vector2i(640, 720), Color(0.32, 0.36, 0.4))
	var view: SubViewport = stage[0]
	var eye: Camera3D = stage[1]
	view.msaa_3d = Viewport.MSAA_4X
	eye.fov = 30
	RenderingServer.global_shader_parameter_set("light", Vector3.ONE * 0.9)
	var none := Mods.new("", true)
	for f: String in files:
		for with: int in [1, 2]:
			var name_ := f.split(":")
			var folder := data.path_join("rooms/%s/room.gltf" % name_[1] if name_[0] == "room" else "persons/%s/person.gltf" % f)
			var o := _read(folder) as Node3D
			if with == 2:
				PortCoats.lay(o, folder.get_base_dir().path_join("layers.json"))
			Room.paint(o, data, none)
			view.add_child(o)
			var box := AABB()
			var first := true
			for m: MeshInstance3D in o.find_children("*", "MeshInstance3D", true, false):
				var n := str(m.name).to_upper()
				m.visible = not n.begins_with("SHADOW") and (name_.size() < 3 or str(m.name) in name_.slice(2))
				if m.visible:
					var b := m.global_transform * m.get_aabb()
					box = b if first else box.merge(b)
					first = false
			var middle := box.get_center()
			eye.look_at_from_position(middle + Vector3(-0.45, 0.15, -1).normalized() * maxf(box.size.length(), 0.3) * 1.75, middle)
			for i in 4:
				await RenderingServer.frame_post_draw
			view.get_texture().get_image().save_png("%s_%s_%d.png" % [out, f.replace(":", "_").validate_filename(), with])
			o.free()


## Milliseconds of the graphics card and of the drawing thread for a picture of 1600 x 900 with so many of each file side by side: the middle of 300, three times in turn without and with.
func _speed(data: String, many: int, files: Array) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var stage := _stage(Vector2i(1600, 900), Color(0.32, 0.36, 0.4))
	var view: SubViewport = stage[0]
	var eye: Camera3D = stage[1]
	view.msaa_3d = Viewport.MSAA_4X
	eye.position = Vector3(0, 1.2, 6)
	RenderingServer.global_shader_parameter_set("light", Vector3.ONE * 0.9)
	RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
	var none := Mods.new("", true)
	for f: String in files:
		for turn in 3:
			for with: int in [0, 1]:
				var folder := data.path_join("persons/%s/person.gltf" % f)
				var all := Node3D.new()
				var t := Time.get_ticks_usec()
				var first := _read(folder) as Node3D
				var read := Time.get_ticks_usec()
				if with:
					PortCoats.lay(first, folder.get_base_dir().path_join("layers.json"))
				var laid := Time.get_ticks_usec()
				for i in many:
					var o := first.duplicate() as Node3D
					Room.paint(o, data, none)
					o.position = Vector3((i % 5 - 2) * 1.1, 0, -(i / 5) * 1.5)
					o.rotation.y = PI
					all.add_child(o)
				view.add_child(all)
				var card := []
				var hand := []
				for i in 320:
					await RenderingServer.frame_post_draw
					if i >= 20:
						card.append(RenderingServer.viewport_get_measured_render_time_gpu(view.get_viewport_rid()))
						hand.append(RenderingServer.viewport_get_measured_render_time_cpu(view.get_viewport_rid()))
				card.sort()
				hand.sort()
				print("%s x %d %s: card %.3f ms, processor %.3f ms; read in %.1f ms, further corners %.1f ms" % [f, many, ["without", "with   "][with], card[150], hand[150], (read - t) / 1000.0, (laid - read) / 1000.0])
				all.free()
				first.free()


## See-through surfaces that write their depth: only those that are named, also after the opacity of the whole has changed; and every depths.json under data fits its figure or room.
func _depths(data: String) -> void:
	var two := ArrayMesh.new()
	for name_: String in ["0123456789ab_clear_front", "0123456789ab_clear"]:
		two.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, QuadMesh.new().get_mesh_arrays())
		var from := StandardMaterial3D.new()
		from.resource_name = name_
		two.surface_set_material(two.get_surface_count() - 1, from)
	var m := MeshInstance3D.new()
	m.mesh = two
	for s in 2:
		var how := ShaderMaterial.new()
		how.shader = Room.shader(Room.CLEAR, s == 1)
		m.set_surface_override_material(s, how)
	Room.writes_depth(m, ["0123456789ab_clear_nofog_front"])
	for much: int in [64, 32, 64]:
		Room._colour(m, much << 24 | 0x404040, false)
		var writes := range(2).map(func(s: int) -> bool: return (m.get_surface_override_material(s) as ShaderMaterial).shader.code.contains("depth_draw_always"))
		_is(writes == [true, false], "at %d of 64 these write their depth: %s" % [much, writes])
	m.free()
	for kind: String in ["persons", "rooms"]:
		for one in DirAccess.get_directories_at(data.path_join(kind)):
			var folder := data.path_join(kind).path_join(one)
			if not FileAccess.file_exists(folder.path_join("depths.json")):
				continue
			var model := FileAccess.get_file_as_string(folder.path_join("person.gltf" if kind == "persons" else "room.gltf")).replace("_nofog", "")
			var named: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("depths.json")))
			for n: String in named:
				for name_: String in named[n]:
					_is(model.contains(name_.replace("_nofog", "")), "%s %s has no material %s" % [kind, one, name_])
