extends SceneTree
## Figures alone on a plain ground, to be laid beside pictures of them:  -s port/people_shots.gd -- OUT WHO,WHO,..  [save=FILE] [pose=NUMBER] [bodies=FOLDER with persons and textures of another export] [rounds=NUMBER of rounds that have passed]
## WHO = person, person:clothes, or the name of a figure's folder with a letter before it (f1083_1); @1+2 behind it = holds the things 1 and 2. Leaves OUT/WHO.png: from the front, half from the side, half from behind.
## With a saved game (the original's or ours) everybody holds what he has on there; he stands as in a fight then if he has such a movement and pose=fight is asked for.

const VIEW := Vector2i(440, 720)  # points of one picture
const WAYS := [Vector3(0, 0.05, -1), Vector3(-0.75, 0.12, -1), Vector3(0.8, 0.2, 1)]  # where the camera stands, seen from the figure

var _view := SubViewport.new()  # they are drawn in
var _camera := Camera3D.new()  # that looks at them


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One figure after the other: read, dressed, posed, taken from three sides.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	Engine.max_fps = 0
	var none := Mods.new("", true)
	var all_worn := {}
	var pose := 1
	var bodies := data
	var fight := false
	var rounds := 0
	for a in args:
		if a.begins_with("save="):
			all_worn = JSON.to_native(PortSaveOriginal.read(a.substr(5), data).state.worn)
		elif a.begins_with("bodies="):
			bodies = a.substr(7)
		elif a == "pose=fight":
			fight = true
		elif a.begins_with("rounds="):
			rounds = int(a.substr(7))
		elif a.begins_with("pose="):
			pose = int(a.substr(5))
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.size = Vector2i(VIEW.x * WAYS.size(), VIEW.y)
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var around := Environment.new()
	around.background_mode = Environment.BG_COLOR
	around.background_color = Color(0.45, 0.47, 0.5)
	_camera.environment = around
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.far = 300
	_view.add_child(_camera)
	root.add_child(_view)
	RenderingServer.global_shader_parameter_set("light", Vector3.ONE)
	RenderingServer.global_shader_parameter_set("fog_curve", Vector2(1, 0))
	var fights := PortFightData.new(data)
	for asked in args[1].split(",", false):
		var who := asked.get_slice("@", 0)
		var id := int(who.get_slice(":", 0)) if not who.begins_with("f") else 0
		var clothes := int(who.get_slice(":", 1)) if ":" in who else 1
		var file := PortPeople.figure_of(data, id, clothes) if id else who.substr(1)
		var figure := Person.open(bodies, file, none) if file else null
		if not figure:
			print(who, "  no figure")
			continue
		_view.add_child(figure)
		var a := PortActor.new()
		a.id = id
		a.moves = PortMoves.open(data, file)
		a.figure = figure
		a.own = PortOwn.open(data, file, figure)
		a.parts = PortParts.open(data, file, figure)
		a.face = PortFace.open(data, file, a.moves, figure)
		a.on_ground = false
		a.shown = true
		var worn: Array = all_worn.get(id, {}).keys()
		if "@" in asked:
			worn = Array(asked.get_slice("@", 1).split("+")).map(func(s: String) -> int: return int(s))
		if fight:
			var weapon := fights.worn(worn, 1)
			var sets: Dictionary = PortKnown.json(data.path_join("battle/sets.json"))
			var model := PortFight.model_of(data, id, 0, clothes)
			var n := PortFight.set_in(sets, id, model, int(weapon["weapon"]["sort"]) if weapon else 0)
			if n:
				a.moves.add(data, 0, "%d_3_%d" % [PortPeople.file_of(id), n])
		var arms := PortWeapons.open(data, none, worn, a.moves)
		_view.add_child(arms)
		if a.moves.has(pose):
			a.order = pose
			a.moves.begin(pose)
			for i in 20:
				a.moves.step()
		a.note(true)
		for i in rounds:
			a.note()
		a.show_between(1)
		arms.show_with(a, 1)
		var box := AABB(Vector3.UP * 0.02, Vector3.ZERO)
		var bones: Array = figure.info["nodes"].filter(func(n: String) -> bool: return n.begins_with("Bip"))
		for i in a._is.size():                             # the bones, not effects far away
			var t := a._is[i]
			if bones and not figure.info["nodes"][i] in bones:
				continue
			if absf(t.origin.x) < 2.5 and absf(t.origin.z) < 2.5 and t.origin.y > -0.5 and t.origin.y < 5:
				box = box.expand(t.origin)
		var high := maxf(box.end.y, 0.3) * 1.25 + 0.12
		var three := Image.create_empty(VIEW.x * WAYS.size(), VIEW.y, false, Image.FORMAT_RGB8)
		for k in WAYS.size():
			_camera.size = maxf(high, maxf(box.size.x, box.size.z) * 1.1 * VIEW.y / VIEW.x)
			_view.size = VIEW
			var middle := Vector3(0, high / 2 - 0.04, 0)
			_camera.look_at_from_position(middle + WAYS[k].normalized() * 20, middle)
			a.show_between(1)
			await process_frame
			await RenderingServer.frame_post_draw
			var img := _view.get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			three.blit_rect(img, Rect2i(Vector2i.ZERO, VIEW), Vector2i(VIEW.x * k, 0))
		three.save_png(args[0].path_join(asked.replace(":", "_") + ".png"))
		print("%s  %s, %.2f high, holds %s" % [asked, file, high, worn])
		arms.free()
		figure.free()
	OS.kill(OS.get_process_id())
