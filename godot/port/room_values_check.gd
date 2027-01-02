extends SceneTree
## Lights that shine otherwise by night, wind that swells and falling stars: does the movement of a room change them at the right time (room_values.gd)? And the pictures of wings (part_slides.gd)?
## godot --headless -s port/room_values_check.gd        with "look FOLDER" in a window: pictures, once with these values and once without; with "values FILE": another room_values.json

var data := ""                     # folder of the game's data
var field: PortField               # the game that runs
var wrong := 0                     # how many tests failed


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## One test and its verdict.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## All of them; it ends the program itself.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "values":
		PortRoomValues._all = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	if args.size() == 2 and args[0] == "look":
		await _look(args[1])
	else:
		_palette()
		_sources()
		await _glow()
		await _winds()
		await _stars()
		await _parts()
		await _knight()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A change of target at the same weight still changes the picture.
func _palette() -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.material = StandardMaterial3D.new()
	box.material.resource_name = "base"
	mesh.mesh = box
	var mat := ShaderMaterial.new()
	mat.shader = Room.SOLID
	mesh.set_surface_override_material(0, mat)
	mesh.set_meta("own", true)
	for folder: String in ["user://palette_a", "user://palette_b"]:
		PortKnown.give(folder.path_join("blends.json"), {"test": {"node": folder}})
		tell("palette table", PortStock.blends("test", folder)["node"], folder)
		for target: String in ["one", "two"]:
			var path := folder.path_join("blends/%s.png" % target)
			var texture := GradientTexture1D.new()
			PortStock._goals[path] = texture
			Room.go_over(mesh, [[1, "base", target]], 0.5, folder)
			tell("palette " + path, mat.get_shader_parameter("goal") == texture, true)
			PortStock._goals.erase(path)
	Room.go_over(mesh, [], 0.0)
	tell("palette cleared", mat.get_shader_parameter("gone"), 0.0)
	mesh.free()


## A game in this room at this hour, that goes on only by play().
func open(id: String, hour := 12.0) -> void:
	if field:
		field.queue_free()
		await process_frame
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	PortField.silent = true
	field.start(data, Mods.new(data.path_join("../mods"), false), id, 1)
	field.state.clock = int(hour * PortState.HOUR)
	field.enter(id, 1)


## So many rounds.
func play(many: int) -> void:
	for i in many:
		field._physics_process(1 / 60.0)
		if i % 60 == 59:
			await process_frame


## The glow round bright places by the hour, and in a room without a curve (1465).
func _glow() -> void:
	for x: Array in [["1f8", 12.0, 0.25], ["1f8", 0.5, 0.4], ["9", 12.0, 0.4], ["a3", 12.0, 0.3]]:
		await open(x[0], x[1])
		await play(2)
		tell("%s at %s: strength of the glow" % [x[0], x[1]], snappedf(field.glow.strength, 0.001), x[2])


## Sources of particles; without a screen there are none, so they are made here out of the file.
func _sources() -> void:
	var made := func(id: String) -> PortParticles:
		var p := PortParticles.new()
		for r: Dictionary in PortKnown.json(data.path_join("particles/%s.json" % id))["sources"]:
			var s := PortParticles.Source.new()
			s.row = r
			p.sources[int(r["node"])] = s
		return p
	var info := func(id: String) -> Dictionary: return PortKnown.json(data.path_join("rooms/%s/walk.json" % id))
	var p: PortParticles = made.call("f0")
	var v := PortRoomValues.open(data, "f0", null, info.call("f0"), p)
	var seen := []
	for hour: float in [0.0, 24 / 119.0 * 24, 30 / 119.0 * 24, 12.0, 97 / 119.0 * 24]:
		v.by_hour(hour / 24 * 119)
		seen.append(roundi(p.sources[168].row["fade_acc"][3]))
	tell("f0: how fast the light fades by night, before morning, in the morning, at noon, in the evening", seen, [-2688, -2688, -2176, -2176, -2688])
	v.own(60)
	tell("       the motion of the room does not touch it", roundi(p.sources[168].row["fade_acc"][3]), -2688)
	tell("       nor is the file's own value changed", roundi(PortKnown.json(data.path_join("particles/f0.json"))["sources"].filter(func(r: Dictionary) -> bool: return int(r["node"]) == 168)[0]["fade_acc"][3]), -2688)
	p.free()
	p = made.call("3de")
	v = PortRoomValues.open(data, "3de", null, info.call("3de"), p)
	seen = []
	for time: float in [0.0, 2267.0, 2464.0, 9000.0]:
		v.own(time)
		seen.append(roundi(p.sources[30].row["colour"][0]))
	tell("3de: red of the feathers", seen, [207, 207, 59, 59])
	p.free()
	p = made.call("1b6")
	v = PortRoomValues.open(data, "1b6", null, info.call("1b6"), p)
	v.own(880)
	seen = [roundi(p.sources[23].row["way_speed"])]
	v.at(23, 880)
	v.at(25, 371)
	tell("1b6: speed of the lines without and with an order, height of the smoke's", seen + [roundi(p.sources[23].row["way_speed"]), roundi(p.sources[25].row["speed"][1])], [8000, 14000, -400])
	p.free()
	p = made.call("bb")
	v = PortRoomValues.open(data, "bb", null, info.call("bb"), p)
	seen = []
	for time: float in [0.0, 27.0, 63.0, 73.0, 109.0] if v else []:
		v.own(time)
		seen.append(snappedf(p.sources[5].row["size"][0], 0.001))
	tell("bb: size of the fire", seen, [1.0, 2.0, 1.0, 2.0, 1.0])
	p.free()


## Winds that blow on hair.
func _winds() -> void:
	await open("56")
	var least := INF
	var most := -INF
	for i in 41:
		await play(1)
		least = minf(least, PortHair.winds[0][0])
		most = maxf(most, PortHair.winds[0][0])
	tell("56: the wind dies down and comes back within 41 rounds", [least < 0.05, least > -0.1, most > 0.95, most < 1.1], [true, true, true, true])
	await open("11c")
	var strong := {}
	for i in 181:
		await play(1)
		strong[roundi(PortHair.winds[0][0])] = true
	tell("11c: strengths of the wind", [strong.has(10), strong.has(2), strong.has(15), strong.has(5)], [true, true, true, true])


## How far each of the five skies of room 18f has gone out, in percent.
func skies() -> Array:
	var out := []
	for b: Array in PortRoomValues._all["18f"]["blends"]["29"][1]:
		out.append(roundi(Room.own_materials(field.room.part(29), str(b[0]))[0].get_shader_parameter("gone") * 100))
	return out


## The sky of the last fight: stars that stand, then falling ones, then burning ones.
func _stars() -> void:
	await open("18f")
	tell("18f: at first only the standing stars are seen", skies(), [0, 100, 100, 100, 100])
	field.motion.play("EVA_star01", 2, 0, 200, 1, 0)
	await play(210)
	tell("18f: falling stars", skies(), [100, 0, 0, 100, 100])
	field.motion.play("EVA_star01", 2, 200, 450, 1, 0)
	await play(260)
	tell("18f: burning ones", skies(), [100, 100, 100, 0, 30])


## Wings, rings of wind and a light of which a movement changes what only rooms knew before.
func _parts() -> void:
	var mods := Mods.new(data.path_join("../mods"), false)
	for c: Array in [["1323", "1323_3_1", 27, "iseria_wingef1", &"stream", 50.0, Vector2(1, 0)], ["2114", "2114_5_1", 1, "WindRing1", &"slide", 153.0, Vector2(-1.658, 0)],
			["2114", "2114_5_1", 1, "WindRing1", &"stream", 143.0, Vector2(-1.658, 0)]]:
		var figure := Person.open(data, c[0], mods)
		root.add_child(figure)
		await process_frame
		var moves := PortMoves.open(data, c[0])
		moves.add(data, 0, c[1])
		moves.begin(c[2], 0)
		moves.time = c[5]
		PortParts.open(data, c[0], figure).show(moves, figure, 1.0)
		var node: int = figure.info["nodes"].find(c[3])
		var there: Vector2 = figure.part(node).get_meta(c[4], Vector2.ZERO)
		tell("%s: %s of %s in movement %d" % [c[0], c[4], c[3], c[2]], there.snappedf(0.01), (c[6] as Vector2).snappedf(0.01))
		figure.queue_free()
	var light := Person.open(data, "1606", mods)
	root.add_child(light)
	await process_frame
	var its := PortMoves.open(data, "1606")
	its.add(data, 0, "1606_5_1")
	its.begin(1, 0)
	var parts := PortParts.open(data, "1606", light)
	var seen := []
	for time: float in [100.0, 262.0]:
		its.time = time
		parts.show(its, light, 1.0)
		seen.append(parts.tone(light.info["nodes"].find("hpasecM"))[1])
	tell("1606: colour of hpasecM at first and after it went out", seen, [Vector3.ONE, Vector3.ZERO])
	light.queue_free()
	var eater := Person.open(data, "1205", mods)
	root.add_child(eater)
	await process_frame
	var meal := PortMoves.open(data, "1205")
	meal.add(data, 0, "1205_3_1")                          # as a fight gives it to him (PortFight)
	meal.begin(27, 0)
	var held := PortParts.open(data, "1205", eater)
	var solid := []
	for time: float in [0.0, 14.0, 16.0, 30.0, 59.0, 62.0, 130.0]:      # there at once when its opacity passes a half
		meal.time = time
		held.show(meal, eater, 1.0)
		solid.append(held.tone(eater.info["nodes"].find("riceball"))[0])
	tell("1205: his rice ball in a fight is there only while he eats", solid, [0.0, 0.0, 1.0, 1.0, 1.0, 0.0, 0.0])
	eater.queue_free()
	var paint := PortPaint.of_tree([["a", -1], ["b", 0]])
	var none: Array[int] = []
	var tones := []
	paint.set_out(PortPaint.WHOLE, 0, none, Vector3.INF, Vector3.ZERO, 10, false, false)
	for i in 7:                                            # the first round shows where it begins
		paint.step()
		tones.append(paint.tone(1).w)
	tell("opacity of the whole over 10 rounds: all or nothing", tones, [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0])
	var b: Array[int] = [1]
	paint.set_out(PortPaint.SIZE, 0, b, Vector3(5, 5, 0), Vector3(5, 5, 0), 0, false, false)
	tell("a size that begins at its goal changes nothing", paint.value(PortPaint.SIZE, 0, 1), Vector3.ONE)
	var m := PortMark.open(data, mods, "2259")
	root.add_child(m)
	m.play(1)
	m._moves.time = 1000
	var still: Array[Transform3D] = []
	still.resize(m._names.size())
	m._paint(still, Transform3D.IDENTITY)
	tell("2259: the wings' second shift", (m._figure.part(m._names.find("wingL01")).get_meta(&"stream", Vector2.ZERO) as Vector2).snappedf(0.01), Vector2(6, 0))
	m.queue_free()


## The armour of the shrine knight glows and fades by itself.
func _knight() -> void:
	var figure := Person.open(data, "1556", Mods.new(data.path_join("../mods"), false))
	root.add_child(figure)
	await process_frame
	var a := PortActor.new()
	a.figure = figure
	a.own = PortOwn.open(data, "1556", figure)
	var node: int = figure.info["nodes"].find("tem_body")
	var seen := []
	for time: float in [0.0, 50.0, 100.0, 200.0]:
		a.own.at(time)
		figure.colours_over(a._over)
		seen.append(roundi(100 * figure.part(node).get_meta("gone", 0.0)))
	tell("1556: percent of the armour's glow within 200 rounds", seen, [0, 25, 50, 0])
	figure.queue_free()


## Pictures of a light by night and by day and of the three skies, each as it is and as it was without these values.
func _look(folder: String) -> void:
	for c: Array in [["f0", 0.0, "night"], ["f0", 19.1, "evening"], ["18f", 12.0, "stars"]]:
		await open(c[0], c[1])
		for with: bool in [true, false]:
			if not with:
				await _without(c[0], c[1])
			if c[0] == "f0":                                     # as near as he comes to it: from far away it rests
				var light: Vector3 = field.particles.sources[168].at.origin
				var best := field.jack.at
				for p: Dictionary in field.ground.pieces:
					if p.layer == 0 and not p.off:
						for t: PackedFloat32Array in p.tri:
							var at: Vector3 = Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3 + p.shift
							if at.distance_to(light) < best.distance_to(light):
								best = at
				field.jack.enter(field.ground, best, atan2(light.x - best.x, light.z - best.z))
			await play(240)
			if c[0] == "18f":
				root.get_camera_3d().global_transform = _view()
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(folder.path_join("values_%s_%s_%s.png" % [c[0], c[2], "after" if with else "before"]))


## The same room without what room_values.json says.
func _without(id: String, hour: float) -> void:
	var all: Dictionary = PortRoomValues._all
	PortRoomValues._all = {}
	await open(id, hour)
	PortRoomValues._all = all


## Up into the sky from where he stands.
func _view() -> Transform3D:
	var spot := Vector3(field.jack.at.x, -field.jack.at.y, -field.jack.at.z) / 100
	return Transform3D(Basis.IDENTITY, spot + Vector3(0, 1, 6)).looking_at(spot + Vector3(0, 8, -6))
