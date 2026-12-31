extends SceneTree
## What the converted models leave out of their surfaces (surface_more.gd). data/surface_more.json; another place for it: PORT_SURFACE_MORE=file.
##   -s port/surface_more_check.gd                    headless too: every room and figure of the file, and the rule of the glint against numbers worked out by hand
##   -s port/surface_more_check.gd -- look OUT ROOM:ENTRY ..   needs a window: OUT/room_1.png without and OUT/room_2.png with it, and the jewels turning, OUT/jewel_1_00.png ..
##   -s port/surface_more_check.gd -- figures OUT               needs a window: all cases, and figures whose pictures their movements shift, OUT/figure_FILE_1_00.png .. without and _2_ with it
##   -s port/surface_more_check.gd -- glow OUT ROOM ..         needs a window: a big spell in each room, OUT/glow_ROOM_1_120.png with the usual glow and _2_ with that of the room, by rounds

const JEWELS := ["1701", "1702", "1703", "1706", "1708", "1711"]

var _wrong := 0
var _cases := 0


## Begins; pictures have to be waited for.
func _initialize() -> void:
	_go.call_deferred()


## Runs the part asked for.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	if args and args[0] == "look":
		await _look(data, args[1], args.slice(2))
	elif args and args[0] == "glow":
		await _spell(data, args[1], args.slice(2))
	else:
		_glows(data)
		_texels(data)
		_rule()
		_without(data)
		_files(data)
		if args and args[0] == "figures":
			await _shifted(data, args[1])
	print(preload("res://port/verdict.gd").line("surface_more_check", _cases, _wrong))
	OS.kill(OS.get_process_id())


## Counts a fault and says which.
func _is(right: bool, what: String) -> void:
	_cases += 1
	if not right:
		_wrong += 1
		if _wrong < 20:
			print("WRONG ", what)


## The glow of a room by BrightGlow_Draw, against numbers worked out by hand: the usual one, one with three copies of the same weight, one switched off; and what the file says of 1d7 and 5f.
func _glows(data: String) -> void:
	var g := PortGlow.new()
	root.add_child(g)
	for x: Array in [[[], 0.3, [25, 38, 57, 86], 0x8c], [[1.5, 0.0, [55, 55, 55], 3, 1], 1.5, [0, 32, 32, 0], 55], [[1.5, 0.2, [220, 220, 220], 4, 0], 0.0, [25 * 134 / 128.0, 30 * pow(134 / 128.0, 2), 36 * pow(134 / 128.0, 3), 44 * pow(134 / 128.0, 4)], 220]]:
		var strong := g.of_room(x[0])
		var w: Vector4 = g._sum.get_shader_parameter("weights") * 128
		_is(is_equal_approx(strong, x[1]) and w.is_equal_approx(Vector4(x[2][0], x[2][1], x[2][2], x[2][3])) and is_equal_approx(g._first.get_shader_parameter("less").x * 255, x[3]), "glow of %s: %s, %s" % [x[0], strong, w])
	for x: Array in [["1d7", 1.5], ["5f", 0.0], ["a3", 0.3]] if PortSurfaceMore.of(data, "rooms", "1d7") else []:      # an older file says nothing of it
		_is(is_equal_approx(g.of_room(PortSurfaceMore.of(data, "rooms", x[0]).get("glow", [])), x[1]), "glow of room %s" % x[0])
	g.free()


## Pictures that a figure's own movement shifts in whole texels: each is on some surface, and after 50 rounds it is where the track of the file says, whole and wrapped round. And whose clothes are
## counted 1, 3, 5 has the movement of the right ones: the lamps of 1469_18 flicker.
func _texels(data: String) -> void:
	PortSurfaceMore.of(data, "", "")
	var figures: Dictionary = PortSurfaceMore._all.get("figures", {})
	for file: String in figures:
		var texels: Dictionary = figures[file].get("texels", {})
		if not texels:
			continue
		var p := Person.open(data, file, Mods.new("", true))
		var own := PortOwn.open(data, file, p)
		_is(own != null and own.films != null, "%s: its pictures do not move" % file)
		if own and own.films:
			own.at(50)
			var says: Dictionary = texels.sets.get(texels.own, {}).get("1", {})
			for n: String in says:
				var of: Array = texels.of.get(n, [])
				if not of:                               # of other clothes
					continue
				var size := Vector2(of[2], of[3])
				var to := Vector2.ZERO
				for t: Array in says[n]:
					to[int(t[0])] = roundf(PortTrack.open(t.slice(1)).number(fmod(50, texels.length)))
				to = to.posmodv(size) / size
				var on: Array = own.films._films[n].on
				_is(on.all(func(l: Array) -> bool: return not l.is_empty()), "%s %s: no surface shows it" % [file, n])
				for l: Array in on:
					for how: ShaderMaterial in l:
						var is_at: Variant = how.get_shader_parameter("shift")
						_is((is_at if is_at != null else Vector2.ZERO).is_equal_approx(to), "%s %s: shifted by %s, should be %s" % [file, n, is_at, to])
		if p:
			p.free()
	var cart := Person.open(data, "1469_18", Mods.new("", true))
	var its := PortOwn.open(data, "1469_18", cart) if cart else null
	_is(its != null and its._tracks.size() == 2, "1469_18: its lamps do not flicker")
	if cart:
		cart.free()


## Pictures of such figures, each filling its picture, while their own movement runs.
func _shifted(data: String, out: String) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	for file: String in ["1241", "1243", "1532", "1815", "1856"]:
		for with: int in [1, 2]:
			PortSurfaceMore.off = with == 1
			var stage := SubViewport.new()
			stage.own_world_3d = true
			stage.size = Vector2i(320, 240)
			stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(stage)
			var p := Person.open(data, file, Mods.new("", true))
			var own := PortOwn.open(data, file, p)
			stage.add_child(p)
			var box := AABB()
			for m: MeshInstance3D in p.find_children("*", "MeshInstance3D", true, false):
				if m.is_visible_in_tree():
					box = m.global_transform * m.get_aabb() if not box.size else box.merge(m.global_transform * m.get_aabb())
			var eye := Camera3D.new()
			eye.fov = 30
			eye.near = 0.01
			eye.far = 1000
			stage.add_child(eye)
			eye.look_at_from_position(box.get_center() + Vector3(0.5, 0.25, 1).normalized() * box.size.length() * 1.3, box.get_center())
			for k in 20:
				if own:
					own.at(k * 5)
					own.show(null)
				await process_frame
				await RenderingServer.frame_post_draw
				stage.get_texture().get_image().save_png("%s/figure_%s_%d_%02d.png" % [out, file, with, k])
			stage.free()
	PortSurfaceMore.off = false


## A big spell of Fernando in a fight in each of these rooms, once with the usual glow and once with that of the room.
func _spell(data: String, out: String, rooms: Array) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	PortField.silent = true
	for id: String in rooms:
		for with: int in [1, 2]:
			PortSurfaceMore.off = with == 1
			seed(3)
			var field := PortField.new()
			field.fights = true
			field.state.clock = 12 * PortState.HOUR
			root.add_child(field)
			field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
			field.hand_out()
			field.state.party = [[47, 0]]
			var days := field.people.days
			days.back = field.people.room
			days.fight = {room = id.hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
			days.against(1155, 0, PackedInt64Array([160, 20, 1]))
			days.fighting = true
			for i in 600:
				if field.fight:
					break
				await physics_frame
			_is(field.fight != null, "no fight in %s" % id)
			if not field.fight:
				field.queue_free()
				continue
			for f in field.fight.fighters:
				(f.actor as PortFighter).brain = null
				f.values.record["hp"] = 9000
				f.values.bonus["hp"] = 9000
			for i in 150:
				await physics_frame
			var foe := field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor as PortFighter
			var mage := field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == 47)[0].actor as PortFighter
			mage.target = foe
			var calls := false
			for i in 300:
				calls = mage.spell.big(mage, 1, foe)
				if calls:
					break
				await physics_frame
			_is(calls, "no spell in %s" % id)
			for i in 421:
				await physics_frame
				if i % 30 == 0:
					await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png("%s/glow_%s_%d_%03d.png" % [out, id, with, i])
			print("%s, %d: strength %.2f, glows in the last picture: %s" % [id, with, field.glow.strength, field.glow._sheet_.visible])
			field.queue_free()
			for i in 3:
				await process_frame
	PortSurfaceMore.off = false


## The glint by PictureScroll_Build. Upright thing at the origin: axis (0, -1, 0) in the numbers of the function.
func _rule() -> void:
	var how := Vector3(4, 128, 128)
	# eye straight ahead, +z here, so the way is (0, 0, -1): mirrored (0, 0, 1). Across: atan2(1, 0) = a quarter, and as the number for 1 / 2 pi there is a trifle too large, one dot less than 0.25; down: atan2(0, 1) = 0, 0.5
	_is(PortSurfaceMore.shine(Transform3D(), Vector3(0, 0, 5), how).is_equal_approx(Vector2(127 / 128.0, 2)), "eye ahead: %s" % PortSurfaceMore.shine(Transform3D(), Vector3(0, 0, 5), how))
	# eye to the right: mirrored (-1, 0, 0), across: atan2(0, -1) = half a turn: 0
	_is(is_zero_approx(PortSurfaceMore.shine(Transform3D(), Vector3(5, 0, 0), how).x), "eye to the right: %s" % PortSurfaceMore.shine(Transform3D(), Vector3(5, 0, 0), how))
	# eye 45 degrees above: way (0, -s, -s), mirrored (0, -s, s): down atan2(-1, 1) = an eighth back: 0.625
	_is(absf(PortSurfaceMore.shine(Transform3D(), Vector3(0, 5, 5), how).y - 2.5) < 0.009, "eye above: %s" % PortSurfaceMore.shine(Transform3D(), Vector3(0, 5, 5), how))
	# whole dots only
	var s := PortSurfaceMore.shine(Transform3D(Basis(Vector3(1, 2, 3).normalized(), 1.0)), Vector3(3, 1, 2), how) * 128
	_is(s.is_equal_approx(s.round()), "not in whole dots: %s" % s)


## With the file away nothing changes and nothing fails: the same figure and the same room.
func _without(data: String) -> void:
	PortSurfaceMore.off = true
	_is(PortSurfaceMore.of(data, "figures", "1701").is_empty(), "off, and yet something is said")
	var p := Person.open(data, "1701", Mods.new("", true))
	_is(p != null and _marked(p, "glint") == 0, "1701 glints without the file")
	if p:
		p.free()
	PortSurfaceMore.off = false


## How many surfaces of it carry this number for the shader.
func _marked(root_: Node, what: String) -> int:
	var n := 0
	for o: MeshInstance3D in root_.find_children("*", "MeshInstance3D", true, false):
		for s in o.mesh.get_surface_count():
			var how := o.get_surface_override_material(s) as ShaderMaterial
			n += int(how != null and how.get_shader_parameter(what) != null and how.get_shader_parameter(what) != (Vector3.ZERO if what == "glint" else Vector2.ZERO))
	return n


## The engine's `Parameter "material" is null` when a room goes again before the first picture is no fault (docs/_hunt.md).
## Every room and figure of the file: as many surfaces glint and are shifted as it names at least, and its flat triangles have one colour and one normal, at the places they had.
func _files(data: String) -> void:
	PortSurfaceMore.of(data, "", "")
	var all: Dictionary = PortSurfaceMore._all
	for kind: String in all:
		for id: String in all[kind]:
			var those: Dictionary = all[kind][id]
			for what: String in ["shift", "shine"]:
				if those.has(what):
					var o: Node3D = Room.open(data, id, Mods.new("", true)) if kind == "rooms" else Person.open(data, id, Mods.new("", true))
					var has := _marked(o, "slide" if what == "shift" else "glint") if o else 0
					_is(has >= those[what].size(), "%s %s: %d surfaces with %s, the file names %d" % [kind, id, has, what, those[what].size()])
					if o:
						o.free()
			if those.has("flat"):
				_flat(data, kind, id, those["flat"])


## The flat triangles of one room or figure, against the model without.
func _flat(data: String, kind: String, id: String, flat: Dictionary) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(data.path_join("%s/%s/%s.gltf" % [kind if kind == "rooms" else "persons", id, "room" if kind == "rooms" else "person"]), state) != OK:
		return _is(false, "%s %s: no model" % [kind, id])
	var o := doc.generate_scene(state)
	var before := {}
	for m: MeshInstance3D in o.find_children("*", "MeshInstance3D", true, false):
		before[str(m.name)] = m.mesh
	PortSurfaceMore.flatten(o, data, kind, id)
	for n: String in flat:
		var m := o.find_child(n, true, false) as MeshInstance3D
		if not m or m.mesh == before[n]:
			_is(false, "%s %s: %s has not changed" % [kind, id, n])
			continue
		for s: String in flat[n]:
			var a := (before[n] as ArrayMesh).surface_get_arrays(int(s))
			var b := (m.mesh as ArrayMesh).surface_get_arrays(int(s))
			var i: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var k: PackedInt32Array = b[Mesh.ARRAY_INDEX]
			var right := i.size() == k.size()
			for t in range(0, i.size(), 3) if right else []:
				var mine: bool = flat[n][s].any(func(span: Array) -> bool: return t >= span[0] * 3 and t < (span[0] + span[1]) * 3)
				for c in 3:
					right = right and (a[Mesh.ARRAY_VERTEX][i[t + c]] as Vector3).distance_to(b[Mesh.ARRAY_VERTEX][k[t + c]]) < 0.001 and (mine or i[t + c] == k[t + c])
					if mine:
						var end := maxi(i[t], maxi(i[t + 1], i[t + 2]))
						right = right and (b[Mesh.ARRAY_NORMAL][k[t + c]] as Vector3).distance_to(a[Mesh.ARRAY_NORMAL][end]) < 0.01 and absf(b[Mesh.ARRAY_COLOR][k[t + c]].v - a[Mesh.ARRAY_COLOR][end].v) < 0.01
			_is(right, "%s %s: %s, surface %s" % [kind, id, n, s])
	o.free()


## Pictures of rooms through the eye of the game and of the jewels while they turn, each without and with.
func _look(data: String, out: String, rooms: Array) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	PortField.silent = true
	var field := PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	await process_frame
	field.hand_out()
	for with: int in [1, 2]:
		PortSurfaceMore.off = with == 1
		for x: String in rooms:
			while field._busy:
				await process_frame
			field.people.scripts.runs.clear()
			field.people.message.close()
			field.people.scene_over()
			field.fights = false
			field.people.state.clock = 12 * PortState.HOUR
			if not field.enter(x.get_slice(":", 0), int(x.get_slice(":", 1))):
				continue
			for i in 90:
				while field._busy:
					await process_frame
				field._talk = true
				field._physics_process(1 / 60.0)
				if i % 12 == 0:
					await process_frame
			field.people.fade(0, 0)
			field.people.dark = 0
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/%s_%d.png" % [out, x.replace(":", "-"), with])
			_cases += 1
	PortSurfaceMore.off = false
	var stage := SubViewport.new()
	stage.own_world_3d = true
	stage.size = Vector2i(720, 200)
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	var eye := Camera3D.new()
	eye.fov = 20
	stage.add_child(eye)
	eye.look_at_from_position(Vector3(0, 0.6, 4), Vector3.ZERO)
	for with: int in [1, 2]:
		PortSurfaceMore.off = with == 1
		var all: Array[Person] = []
		for i in JEWELS.size():
			var p := Person.open(data, JEWELS[i], Mods.new("", true))
			stage.add_child(p)
			p.position = Vector3((i - 2.5) * 0.75, 0, 0)
			all.append(p)
		for k in 36:
			for p in all:
				p.basis = Basis(Vector3.UP, k * TAU / 36) * Basis(Vector3.RIGHT, 0.5)
			await process_frame
			await RenderingServer.frame_post_draw
			stage.get_texture().get_image().save_png("%s/jewel_%d_%02d.png" % [out, with, k])
			_cases += 1
		for p in all:
			p.free()
	PortSurfaceMore.off = false
