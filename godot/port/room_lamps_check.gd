extends SceneTree
## Lamps on walls, things and people (room_lamps.gd), and those that people carry (carried_lamps.gd): the sums for rooms whose numbers are known from the original or can be worked out by hand. Headless.
## godot --headless -s port/room_lamps_check.gd [-- all]      all: every room is opened once, to find errors
## -s port/room_lamps_check.gd -- shots OUT                   needs a window: all cases, and Jack near the lamps of seven rooms, lit by the place of his feet (_1) and by those of his meshes (_2)
## PORT_CARRIED_LAMPS = another carried_lamps.json than that of data/

var _wrong := 0
var _places := 0                  # held against the choice of the shadows


## Begins; the lamps of a room need a frame first.
func _initialize() -> void:
	_go()


## The three rooms with numbers of their own, then as many sums as there are lamps in the rooms asked for.
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	if not FileAccess.file_exists(data.path_join("room_lights.json")):
		print("room_lights.json is missing: tools/export_room_lights.py makes it. 1 WRONG")
		quit(1)
		return
	_tables()
	_corner_kinds()
	_switched_off()
	var shadows := PortShadows.new()
	root.add_child(shadows)
	shadows.open(data)
	_held(data, shadows)
	_mark(data, shadows)
	var rooms: Dictionary = PortKnown.json(data.path_join("room_lights.json"))
	# one lamp of strength 1 along its own axis, for all alike: 221
	var r := _open(data, "221", shadows)
	var sum := r._sum(Vector3(5000, 0, 5000), 1, r._ones if r._common & 1 else [])
	_is("221: lamps far away from it", sum[0].size(), 1)
	_is("221: strength", snappedf(sum[1][0].x, 0.01), 1.0)
	# the board beside the fire of 310, and the same thing far from it
	r = _open(data, "310", shadows)
	var fire: Dictionary = shadows._lamps.filter(func(l: Dictionary) -> bool: return int(l["node"]) == 29)[0]
	var at := Vector3(fire["place"][0] + 100, fire["place"][1], fire["place"][2])
	sum = r._sum(at, 2, [])
	_is("310: lamps of its fire a metre away", sum[0].size(), 1)
	_is("310: it shines from its place", sum[0][0].snapped(Vector3.ONE * 0.01), Vector3(-1, 0, 0))
	_is("310: lamps out of reach", r._sum(at + Vector3(5000, 0, 0), 2, [])[0].size(), 0)
	_is("310: lamps without a common bit", r._sum(at, 4, [])[0].size(), 0)
	# a spot whose light is worked out for every corner
	r = _open(data, "d9", shadows)
	var part := PortRoomLamps.Part.new()
	part.bits = 1
	part.ball = 10000.0
	_is("d9: spots by corners", r._corners(Vector3.ZERO, part)[0].size(), 1)
	_carried(data, shadows)
	# never more than four lamps for one thing, and each strength is a number
	var many := 0
	var ids: Array = ["310", "109", "13b", "bb", "307"]
	var args := OS.get_cmdline_user_args()
	if args and args[0] == "all":                        # d7 and d8 are not converted
		ids = rooms.keys().filter(func(id: String) -> bool: return FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % id)))
		if args.size() > 2:
			ids = ids.slice(int(args[1]), int(args[2]))
	for id: String in ids:
		r = _open(data, id, shadows)
		for l: Dictionary in shadows._lamps:
			var p: Array = l["place"]
			var here := r._sum(Vector3(p[0] + 30, p[1] + 30, p[2]), -1, [])
			for off: Vector3 in [Vector3(30, 30, 0), Vector3(-120, 210, 90), Vector3(400, 150, -700)]:
				_same_as_shadows(r, shadows, id, Vector3(p[0], p[1], p[2]) + off, [-1, int(l["who"]), 1, 6][many % 4])
			many += 1
			if here[0].size() > PortRoomLamps.PLACES or here[1].any(func(c: Vector3) -> bool: return not c.is_finite()):
				_wrong += 1
				print("WRONG %s, lamp %d: %s" % [id, l["node"], here])
	print("%d rooms, %d places, %d of them beside the shadows: %d WRONG" % [ids.size(), many, _places, _wrong])
	if args.size() > 1 and args[0] == "shots":
		await _shots(data, args[1])
	PortStock.clear()
	quit(int(_wrong > 0))


## Gobrey (file 1289) carries a lamp: red .87843 as his usual movements have it, .85882 in fights, 40 centimetres, least share .01; his movements give it strength 1, those of fights a quarter. So it ends 40 metres away, but for the end
## of the lamp itself at (40 / 342)² = 1 / 73.1 of its strength: 29.24 metres (Lights_ForObjectPerCorner 001e4b40). In a fight .25 * 40 / .01 = 10 metres.
func _carried(data: String, shadows: PortShadows) -> void:
	if not FileAccess.file_exists(data.path_join("carried_lamps.json")):
		_is("carried_lamps.json, made by tools/export_carried_lamps.py, is there", false, true)
		return
	var r := _open(data, "117", shadows)
	var usual := shadows._lamps.size()
	var a := PortActor.new()
	a.moves = PortMoves.open(data, "1289")
	a.moves.add(data, 1, "1289_3_1")
	a.figure = Person.open(data, "1289", Mods.new("", false))
	a.at = Vector3(1000, 0, 500)
	a.moves.begin(1)
	a.note(true)
	r.carry([[a.figure, a.at, a]])
	r.step()
	_is("he is there: one lamp more", shadows._lamps.size(), usual + 1)
	var lamp: Dictionary = shadows._lamps[-1]
	var from := Vector3(lamp["place"][0], lamp["place"][1], lamp["place"][2])
	_is("it is on him", from.distance_to(a.at) < 200, true)
	_is("it hangs on his node", from.distance_to(a.part_at(13, Vector3.INF)) < 0.1, true)
	var part := PortRoomLamps.Part.new()
	part.bits = 1
	var near := func(lamp_at: Vector3, far: float) -> Array: return r._corners(lamp_at + Vector3(far, 0, 0), part)
	_is("its strength while he stands", snappedf(near.call(from, 100.0)[2][0].x, 0.001), 0.878)
	_is("reach, just inside and outside", [near.call(from, 2900.0)[0].size(), near.call(from, 2940.0)[0].size()], [1, 0])
	part.bits = 4
	_is("a thing without a common bit", near.call(from, 100.0)[0].size(), 0)
	part.bits = 1
	a.at += Vector3(300, 0, 0)
	a.note(true)
	r.carry([[a.figure, a.at, a]])
	r.step()
	_is("it goes along with him", snappedf(r._corners(from, part)[0][0].x - from.x * 0.01, 0.01), 3.0)
	from += Vector3(300, 0, 0)
	a.moves.begin(PortMoves.SET + 1)
	a.note(true)
	r.carry([[a.figure, a.at, a]])
	r.step()
	from = shadows._place(int(lamp["node"]), shadows._lamps[-1]["place"])
	_is("in a fight", snappedf(near.call(from, 100.0)[2][0].x, 0.0001), 0.2147)
	_is("reach in a fight", [near.call(from, 990.0)[0].size(), near.call(from, 1010.0)[0].size()], [1, 0])
	if PortCarriedLamps._all["moves"].has("1289_4_1"):      # his volty film; before it he stood in a usual movement with strength 1
		a.moves.add(data, 2, "1289_4_1")
		for n: int in [1, PortMoves.SET * 2 + 1]:
			a.moves.begin(n)
			a.note(true)
			r.carry([[a.figure, a.at, a]])
		_is("in his film", snappedf(shadows._lamps[-1]["strength"], 0.0001), 0.25)
	r.carry([])
	r.step()
	_is("he is gone", [shadows._lamps.size(), near.call(from, 100.0)[0].size()], [usual, 0])
	a.figure.free()


## The white lamp of 23e at (57.52, -311.99, 235.92) lights Jack and his sword by the zero point of each mesh (Mesh_SetLight 0020c770), not by his feet.
func _held(data: String, shadows: PortShadows) -> void:
	var r := _open(data, "23e", shadows)
	var mods := Mods.new("", false)
	var a := PortActor.new()
	a.moves = PortMoves.open(data, "1083")
	a.figure = Person.open(data, "1083", mods)
	root.add_child(a.figure)
	a.at = Vector3(257.52, 0, 235.92)
	a.shown = true
	a.moves.begin(1)
	a.note(true)
	PortWeapons.figure_of(data, 0)
	var things: Array = PortWeapons._held.keys().filter(func(t: String) -> bool: return str(PortWeapons._held[t][2]).begins_with("Weapon") and a.moves.numbered(PortWeapons._held[t][2]) >= 0).map(func(t: String) -> int: return int(t))
	things.sort()
	var arms := PortWeapons.open(data, mods, [things[0]], a.moves)
	root.add_child(arms)
	arms.show_with(a, 1.0)
	var lamp := Vector3(57.52, -311.99, 235.92)
	var towards := func(at: Vector3) -> Vector3: return PortRoomLamps._godot((lamp - at).normalized())
	r.show_people([[a.figure, a.at]])
	var body: PortRoomLamps.Part = a.figure.get_meta("lamps")[0]
	var told := func(p: PortRoomLamps.Part) -> Vector3: return p.paints[0].get_shader_parameter("lamp_from")[0]
	_is("Jack without an actor: by his place", told.call(body).distance_to(towards.call(a.at)) < 0.001, true)
	r.show_people([[a.figure, a.at, a, arms]])
	for p: PortRoomLamps.Part in a.figure.get_meta("lamps"):
		var at := a.part_at(p.node, Vector3.INF)
		_is("Jack, mesh %d at %s: where its light comes from" % [p.node, at], told.call(p).distance_to(towards.call(at)) < 0.02, true)
	_is("his body stands over his feet", a.at.y - a.part_at(18, Vector3.INF).y > 50, true)
	_is("his weapon is lit", arms.get_meta("lamps", []).size() > 0, true)
	for p: PortRoomLamps.Part in arms.get_meta("lamps", []):
		_is("his weapon: where its light comes from", told.call(p).distance_to(towards.call(PortRoomLamps._back(p.held.global_position))) < 0.02, true)
	a.figure.free()
	arms.free()


## The same lamp on figures of spells (mark.gd): 2047 is sent off, 2201 belongs to Gobrey's volty attack. Each lit mesh by its own place, anew when it moves, not in a view of its own; one that is used again
## (mark_store.gd) begins without light and is lit like a new one.
func _mark(data: String, shadows: PortShadows) -> void:
	var r := _open(data, "23e", shadows)
	var mods := Mods.new("", false)
	var lamp := Vector3(57.52, -311.99, 235.92)
	for file: String in ["2047", "2201"]:
		var m := PortMark.open(data, mods, file)
		root.add_child(m)
		_is(file + ": lamps can reach it", m.is_in_group(PortRoomLamps.MARKS), true)
		m.remember()
		var uses := 2 if m.reusable() else 1
		for use in uses:
			for at: Vector3 in [Vector3(257.52, -100, 235.92), Vector3(57.52, -100, 535.92)]:
				m.at = at
				m.play(1)
				m.show_between(1.0, Basis.IDENTITY)
				var meshes := m._figure._meshes.values()
				for o: Node3D in meshes:
					o.visible = false
				r.show_marks([m])
				_is(file + ": what does not show is not told", m._figure.get_meta("lamps", []).any(func(q: PortRoomLamps.Part) -> bool: return not q.was.is_empty() and q.was[0].distance_to(PortRoomLamps._back(m.seen_at[q.node].origin)) < 1), false)
				for o: Node3D in meshes:
					o.visible = true
				r.show_marks([m])
				var parts: Array = m._figure.get_meta("lamps", [])
				_is(file + ": it has lit meshes", parts.size() > 0, true)
				for p: PortRoomLamps.Part in parts.filter(func(q: PortRoomLamps.Part) -> bool: return q.lit):
					var here := PortRoomLamps._back(m.seen_at[p.node].origin)
					var from: Variant = p.paints[0].get_shader_parameter("lamp_from") if p.paints else null
					_is("%s, use %d, mesh %d at %s: where its light comes from" % [file, use, p.node, here], from != null and (from[0] as Vector3).distance_to(PortRoomLamps._godot((lamp - here).normalized())) < 0.02, true)
					_is("%s, mesh %d: what is drawn has it" % [file, p.node], p.paints and p.meshes[0].find_children("*", "MeshInstance3D", true, false).size() + int(p.meshes[0] is MeshInstance3D) > 0 and _drawn(p.meshes[0]).has(p.paints[0]), true)
			if use + 1 < uses:
				root.remove_child(m)                         # as mark_store.gd does it
				m.as_new()
				root.add_child(m)
				_is(file + ": as new, nobody lights it", m._figure.has_meta("lamps"), false)
		m.show_before(Transform3D(Basis.IDENTITY, Vector3.ONE))
		_is(file + ": in a view of its own no lamp reaches it", m.seen_at.size(), 0)
		m.free()


## The materials a mesh is drawn with now.
func _drawn(o: Node3D) -> Array:
	var out := []
	for m: MeshInstance3D in o.find_children("*", "MeshInstance3D", true, false) + ([o] if o is MeshInstance3D else []):
		for s in m.mesh.get_surface_count():
			out.append(m.get_surface_override_material(s))
	return out


## Pictures of Jack where the lamps of a room light his body otherwise than his feet by most, seen by the camera of the room.
func _shots(data: String, out: String) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	PortField.silent = true
	for id: String in ["57", "1b3", "1a7", "1e4", "307", "129", "23e"]:
		var field := PortField.new()
		field.state.clock = 12 * PortState.HOUR
		root.add_child(field)
		field.start(data, Mods.new("", true), id, 1)
		field.hand_out()
		for i in 30:
			await physics_frame
		var best := 0.0
		var there := field.jack.at
		for l: Dictionary in field.shadows._lamps:
			if not int(l["who"]) & 1 or absf(field.shadows._strength(l)) < 0.1:
				continue
			var from := field.shadows._place(int(l["node"]), l["place"])
			for x in range(-500, 501, 50):
				for z in range(-500, 501, 50):
					var at := from + Vector3(x, 0, z)
					at.y = field.ground.below(at, PackedInt32Array([-1, -1]))
					var most := _apart(field.room_lamps, at) if is_finite(at.y) and at.y > from.y + 150 and field.ground.below(at + Vector3(40, 0, 40), PackedInt32Array([-1, -1])) == at.y else 0.0
					if most > best:
						best = most
						there = at
		field.jack.at = there
		for i in 90:                                         # the camera follows him
			await physics_frame
		field.set_physics_process(false)
		await process_frame
		field.set_process(false)
		print("%s: Jack at %s, his body at %s; the light at both is apart by %.3f" % [id, field.jack.at, field.jack.part_at(18, field.jack.at), _apart(field.room_lamps, field.jack.at)])
		var middle := field.jack.at * Vector3(0.01, -0.01, -0.01) + Vector3.UP * 0.9
		print("   in the picture at %s" % field.camera.unproject_position(middle))
		for with: int in [1, 2]:
			field.room_lamps.show_people([[field.figure, field.jack.at] if with == 1 else [field.figure, field.jack.at, field.jack]])
			for i in 3:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/%s_%d.png" % [out, id, with])
		field.queue_free()
		for i in 4:
			await process_frame
	OS.kill(OS.get_process_id())


## How far apart the light of the lamps is for somebody's feet here and for his body, 1 = full.
static func _apart(r: PortRoomLamps, at: Vector3) -> float:
	var sums := []
	for y: float in [0.0, 147.0]:
		var sum := Vector3.ZERO                              # what falls on it from ahead and from the side
		var s := r._sum(at - Vector3(0, y, 0), 1, [])
		for i: int in s[0].size():
			sum += s[1][i] * maxf(Vector3(s[0][i].x, 0, s[0][i].z).length(), 0.0)
		sums.append(sum)
	return (sums[1] - sums[0]).length()


## The lamps chosen here are those the shadows choose by the same rule (PortShadows._chosen), as strong and in the same order.
func _same_as_shadows(r: PortRoomLamps, shadows: PortShadows, id: String, at: Vector3, bits: int) -> void:
	var here: Array = r._chosen(at, bits).map(func(x: Array) -> Array: return [x[0].node, x[1]])
	var there: Array = shadows._chosen(at, bits).map(func(x: Array) -> Array: return [x[6], x[7]])
	_places += 1
	var same := here.size() == there.size()
	for i in here.size() if same else 0:
		same = same and here[i][0] == there[i][0] and absf(here[i][1] - there[i][1]) < 0.000001
	_is("%s: the lamps at %s for %d" % [id, at, bits], here if not same else [], [] if same else there)


## The lamps of a room as they are at its first moment, without its things.
func _open(data: String, id: String, shadows: PortShadows) -> PortRoomLamps:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id)))
	shadows.enter(id, PortGround.new(), PortMotion.open(data.path_join("rooms").path_join(id), info, 0))
	var r := PortRoomLamps.open(data, id, null, shadows)
	r.step()
	return r


## Switching data folders must select the matching tables.
func _tables() -> void:
	for tag: String in ["one", "two", "one"]:
		var root_path := "user://lamp_check_" + tag
		PortKnown.give(root_path + "/room_lights.json", {"figures": {tag: {}}})
		PortKnown.give(root_path + "/carried_lamps.json", {"people": {tag: {}}})
		PortKnown.give(root_path + "/particle_lamps.json", {"bits": {}, "colours": {tag: {}}})
		PortKnown.give(root_path + "/seen_ground.json", {"1": []} if tag == "one" else {})
		PortRoomLamps.open(root_path, "none", null, null)
		_is("lit figures " + tag, PortRoomLamps._all["figures"].keys(), [tag])
		if not OS.has_environment("PORT_CARRIED_LAMPS"):
			_is("carried lamps " + tag, PortCarriedLamps._all["people"].keys(), [tag])
		_is("lamp colours " + tag, PortParticles.lamp_colours(root_path).keys(), [tag])
		_is("grid selection " + tag, PortSeenGround.open(root_path, 1) != null, tag == "one")
	var surface := PortSeenGround.new()
	for heights: Array in [[32767,32767,32767,32767], [1,3,5,7]]:
		var grid := PortSeenGround.Grid.new()
		grid.box = Rect2(0, 0, 1, 1)
		grid.many = Vector2i(2, 2)
		grid.high = PackedInt32Array(heights)
		surface.grids.append(grid)
	var at := Vector3(0.5, 6, 0.5)
	_is("skip holes, no limit at zero, strict positive limit", [surface.below(at, 0), surface.below(at, 2), surface.below(at, 3)], [4.0, INF, 4.0])


func _switched_off() -> void:
	var s := PortShadows.new()
	s.add_child(s._shade)  # This isolated test skips open(), which normally owns the drawing node.
	var row := {node=1, who=1, kind=1, corner=0, place=[0,0,0], axis=[1,0,0], target=[], half=100, fade=1, fades=1, ends=0, least=0, dark=1, shadow=1, below=0}
	s._lamps.append(row)
	for power: float in [0.00009, -0.00009, 0.0001, -0.0001]:
		row.strength = power
		row.corner = 0
		var count := int(absf(power) >= 0.0001)
		_is("regular lamp switch %s" % power, s._chosen(Vector3.ZERO, 1).size(), count)
		row.corner = 1
		_is("corner lamp switch %s" % power, s._corner_lamps(Vector3.ZERO, 0, 1, INF).size(), count)
	s._always = [1, 2, 3]
	for node in [2, 3, 4]:
		var extra := row.duplicate()
		extra.node = node
		extra.strength = 1.0
		s._lamps.append(extra)
	_is("three reserved points leave no shadow slot for a fourth point", s.lamps_for(Vector3.ZERO), [])
	s._always.clear()
	_is("unreserved point casts a shadow", s.lamps_for(Vector3.ZERO).size(), 3)
	s.free()
	var rows := [[1, true, 1.2, 0, true], [2, true, 1.2, 0, true], [3, true, 1.8, 0, true]]
	var order := PortShadows._rank(rows).map(func(x: Array) -> int: return x[0])
	_is("rank before saturation, using original pair swaps", order, [3, 2, 1])
	rows.append([4, true, -0.5, 0, true])
	_is("negative share before saturation", PortShadows._rank(rows)[0][2], 0.9)
	_is("preserve values just above the drawing cutoff", PortShadows._rank([[1, true, 0.00101, 0, true]], true)[0][2], 0.00101)


func _corner_kinds() -> void:
	var r := PortRoomLamps.new()
	var p := PortRoomLamps.Part.new()
	var lamp := PortRoomLamps.Lamp.new()
	r._near_bits = 1
	p.bits = 1
	lamp.who = 1
	lamp.always = true
	lamp.steep = 1
	r._near_ones.append(lamp)
	for kind in 3:
		lamp.kind = kind
		_is("always-on corner light kind %d" % kind, r._corners(Vector3.ZERO, p)[0].size(), int(kind != 0))
	lamp.always = false
	lamp.strength = 1.0
	lamp.half = 0.0
	lamp.least = 0.0
	_is("zero contribution cannot win a slot", r._corners(Vector3.ZERO, p)[0].size(), 0)


## Says it only when something is not as it should be, and counts it.
func _is(what: String, got: Variant, wanted: Variant) -> void:
	if got != wanted:
		_wrong += 1
		print("WRONG %s: %s instead of %s" % [what, got, wanted])
