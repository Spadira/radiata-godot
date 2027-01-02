extends SceneTree
## Reads pixels: is what is half see-through really mixed with what is behind it, without a pattern of dots? A creature, a person with hair and a weapon, a companion and a wall of the room,
## each with a plain grey board behind it, whole and at half, through the same setters as in the game. Then the same with a shader that makes dots, which the check has to notice.
## At last the particles of living figures, which a headless Godot does not make either.
##   -s port/mix_check.gd [-- FOLDER for the pictures]      needs a window (--rendering-driver opengl3), a headless Godot draws nothing

const ROOM := 0x184                 # a fight with walls that fade
const CREATURE := 1018              # a large lizard
const SIZE := Vector2i(640, 480)    # of the picture it reads
const ROUGH := 1.25                 # so many times as rough as when it is whole, at most
const DOTS := "\tif (tint.a < 0.99 && mod(floor(FRAGCOORD.x) + floor(FRAGCOORD.y), 2.0) < 1.0) { discard; }\n"      # every second pixel

var _wrong := 0
var _eye: Camera3D                 # of the picture it reads
var _view: SubViewport             # shows the same world, without the signs of the fight
var _board: MeshInstance3D         # the plain board behind


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One comparison.
func tell(what: String, ok: bool) -> void:
	print("%s  %s" % ["ok   " if ok else "WRONG", what])
	_wrong += int(not ok)


## What the camera sees now.
func _picture() -> Image:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var p := _view.get_texture().get_image()
	p.convert(Image.FORMAT_RGB8)
	return p


## How much a pixel differs from its four neighbours in the middle, 0 to 255, where the thing stands: where whole and empty differ, and at all neighbours too. Second: how many pixels.
static func rough(p: Image, whole: Image, empty: Image) -> Array:
	var a := p.get_data(); var b := whole.get_data(); var c := empty.get_data()
	var w := p.get_width()
	var on := PackedByteArray()
	on.resize(a.size() / 3)
	for i in on.size():
		on[i] = int(absi(b[i * 3] - c[i * 3]) + absi(b[i * 3 + 1] - c[i * 3 + 1]) + absi(b[i * 3 + 2] - c[i * 3 + 2]) > 12)
	var sum := 0.0
	var n := 0
	for i in range(w, on.size() - w):
		if i % w != 0 and i % w != w - 1 and on[i] and on[i - 1] and on[i + 1] and on[i - w] and on[i + w]:
			var g := i * 3 + 1                             # green says enough
			sum += absf(a[g] - (a[g - 3] + a[g + 3] + a[g - w * 3] + a[g + w * 3]) / 4.0)
			n += 1
	return [sum / maxi(n, 1), n]


## Whole, at half and gone, seen by the camera. seen: sets its opacity. out: folder for pictures or empty. Gives [rough whole, rough at half, pixels, mean distance of the half from the mean of whole and gone].
func _measure(seen: Callable, out: String, name: String) -> Array:
	seen.call(0.0)
	var empty := await _picture()
	seen.call(1.0)
	var whole := await _picture()
	seen.call(0.5)
	var half := await _picture()
	seen.call(1.0)
	if out:
		half.save_png(out.path_join("mix_%s.png" % name))
	var r := rough(whole, whole, empty)
	var h := rough(half, whole, empty)
	return [r[0], h[0], h[1], _off(half, whole, empty)]


## Mean distance of the half picture from the middle between whole and empty, green, 0 to 255.
static func _off(half: Image, whole: Image, empty: Image) -> float:
	var a := half.get_data(); var b := whole.get_data(); var c := empty.get_data()
	var sum := 0.0
	var n := 0
	for i in range(1, a.size(), 3):
		if absi(b[i] - c[i]) > 4:
			sum += absf(a[i] - (b[i] + c[i]) / 2.0)
			n += 1
	return sum / maxi(n, 1)


## Camera at a distance (metres) from the middle of a thing, the board behind it.
func _look(middle: Vector3, from: Vector3, far: float) -> void:
	_eye.look_at_from_position(middle + from.normalized() * far, middle)
	_board.global_transform = Transform3D(_eye.global_basis, middle - from.normalized() * far)


## Flames, breath and dust of living figures: every source, and every mesh some are born on, goes along with the figure; and something is born.
func _body_sparks(data: String) -> void:
	var mods := Mods.new(data.path_join("../mods"), false)
	var far := Vector3(10000, 0, 10000)                    # stands here, cm
	var stays := []
	var seen := 0
	var lives := 0
	for name_: String in DirAccess.get_files_at(data.path_join("particles").simplify_path()):
		if not name_.begins_with("f_"):
			continue
		var file := name_.get_basename().trim_prefix("f_")
		if int(file) >= 1997 or not FileAccess.file_exists(data.path_join("persons/%s/person.gltf" % file)):      # things and marks begin there
			continue
		var s := PortMarkSparks.of_body(data, mods, file)
		var m := PortMoves.open(data, file)
		if not s:
			continue
		if not m or not m.has(PortJack.STAND):
			s.free()
			continue
		m.begin(PortJack.STAND)
		m.pose()
		var at := m.matrices(far, 0)
		for i in 60:
			s.body_step(m, i, at, true)
		seen += 1
		lives += int(s.alive())
		for n: int in s.nodes():
			if n < at.size() and (not s._places.has(n) or (s._places[n] as Transform3D).origin.distance_to(PortMarkSparks._as_the_game(at[n]).origin) > 1):
				stays.append([file, n])
		s.free()
	print("     %d figures with particles, %d give some while they stand" % [seen, lives])
	tell("the sources of all of them go along with them; not so: %s" % [stays], lives > 0 and stays.is_empty())


## Rising stars that leave sparks behind (figure 2278, 760:3): the sparks have no rate of their own, each star has them born.
func _trails(data: String) -> void:
	var s := PortMarkSparks.of_body(data, Mods.new(data.path_join("../mods"), false), "2278")
	s._rates[4] = 20.0                                     # as its movement says
	for i in 60:
		s.particles.step()
	var live := s.particles.stores.map(func(t: PortParticles.Store) -> int: return Array(t.ends).filter(func(e: float) -> bool: return e > t.now).size())
	s.free()
	tell("a second of rising stars and what they leave behind: %s" % [live], live[1] >= 19 and live[0] > 40)


## All of it.
func _go() -> void:
	if DisplayServer.get_name() == "headless":
		print("mix_check needs a window")
		OS.kill(OS.get_process_id())
	await process_frame
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args() else ""
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	PortWarm.done = true
	var field := PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	field.state.party = [[2, 0]]
	var days := field.people.days
	days.back = field.people.room
	days.fight = {room = ROOM, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	days.against(CREATURE, 0, PackedInt64Array([160, 20, 1]))
	for i in 20:
		await process_frame
	days.fighting = true
	for i in 200:
		await process_frame
		if field.fight and i > 60:
			break
	field.set_physics_process(false)                       # everything stands still
	field.set_process(false)
	_view = SubViewport.new()
	_view.size = SIZE
	_view.world_3d = root.world_3d
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_eye = Camera3D.new()
	_view.add_child(_eye)
	_eye.current = true
	_board = MeshInstance3D.new()
	_board.mesh = QuadMesh.new()
	_board.mesh.size = Vector2(60, 60)
	var grey := StandardMaterial3D.new()
	grey.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	grey.albedo_color = Color(0.5, 0.5, 0.5)
	_board.material_override = grey
	root.add_child(_board)
	var things := {}                                       # name -> [setter, middle, from where, how far]
	for f: Variant in field.fight.fighters:
		var a: PortActor = f.actor
		var name: String = "creature" if f.id >= 160 else "Jack, hair and weapon" if f.id == 1 else "companion"
		if not a or things.has(name):
			continue
		var set_it := func(x: float) -> void:
			a.seen = x
			a.show_between(1.0)
			a.dye(a.figure)
			if f.arms:                                     # his weapon fades with him
				f.arms.show_with(a, 1.0)
			a.figure.visible = x > 0
		var hip := maxi(a.moves.numbered("Bip01 Pelvis"), 0)
		things[name] = [set_it, a.figure.global_transform * a._is[hip].origin, Vector3(1, 0.3, 1), 2.6]
	var best := 0.0
	for p: Array in field.walls._parts:                    # the largest wall
		for n: float in p[0]:
			var part := field.room.part(int(n))
			if not part:
				continue
			for m: MeshInstance3D in part.find_children("*", "MeshInstance3D", true, false) + ([part] if part is MeshInstance3D else []):
				var box: AABB = m.global_transform * m.get_aabb()
				if box.get_volume() > best:
					best = box.get_volume()
					var flat := Vector3(box.size.z, 0, box.size.x)      # looks along its thin side
					flat = Vector3(1, 0.2, 0) if box.size.x < box.size.z else Vector3(0, 0.2, 1)
					var set_it := func(x: float) -> void:
						part.visible = x > 0
						field._paint(int(n), x)
						part.visible = x > 0
					things["wall"] = [set_it, box.get_center(), flat, box.size.length() * 0.4]
	tell("there are a creature, Jack, a companion and a wall", things.size() == 4)
	for name: String in things:
		var t: Array = things[name]
		_look(t[1], t[2], t[3])
		var r: Array = await _measure(t[0], out, name.get_slice(",", 0))
		tell("%s at half is smooth: %.2f, whole %.2f, %d pixels; %.1f from the mean of whole and gone" % [name, r[1], r[0], r[2], r[3]], r[2] > 3000 and r[1] <= r[0] * ROUGH + 0.3)
	var turned := []                                       # surfaces of figures that are seen from both sides only while solid: [while half there, afterwards], true = both sides
	for f: Variant in field.fight.fighters:
		if not f.actor:
			continue
		for m: MeshInstance3D in f.actor.figure.find_children("*", "MeshInstance3D", true, false):
			if not m.visible or f.actor.figure.casters.values().has(m):      # what is put away, and the simple body for the shadow, are not coloured
				continue
			for s: int in m.get_meta("front_mixed", PackedInt32Array()):
				var pair := []
				for x: float in [0.5, 1.0]:
					f.actor.figure.dye(func(_n: int) -> Vector4: return Vector4(1, 1, 1, x))
					pair.append((m.get_surface_override_material(s) as ShaderMaterial).shader.code.contains("cull_disabled"))
				turned.append(pair)
	tell("half there only the front of figures is drawn, afterwards both sides again: %s" % [turned], turned.size() > 0 and turned.all(func(p: Array) -> bool: return p == [false, true]))
	# the same with dots: only a check that can fail says something
	for solid: Shader in [Room.SOLID, Room.shader(Room.SOLID, true)]:
		var f := Room.fading(solid)
		var whole := f.code
		f.code = RegEx.create_from_string("ALPHA = p\\.a \\* [^;]*;").sub(whole, "ALPHA = 1.0;\n" + DOTS)
		tell("the shader with dots has them", f.code != whole)
	for name: String in things:
		var t: Array = things[name]
		_look(t[1], t[2], t[3])
		var r: Array = await _measure(t[0], out, "dots_" + name.get_slice(",", 0))
		tell("%s with dots would be noticed: %.2f, whole %.2f" % [name, r[1], r[0]], r[1] > r[0] * ROUGH + 0.3)
	_body_sparks(data)
	_trails(data)
	print("mix_check: %d WRONG" % _wrong)
	OS.kill(OS.get_process_id())
