extends SceneTree
## The walking camera in all rooms, measured: -s port/camera_check.gd -- EVERY FIRST | room=ID,ID [at=N to stop looking at sight every N rounds]
## Jack runs from each entry in 8 directions for 150 rounds, and the camera follows as in the game. Told are
##   leaps     the camera goes more than 60 cm in a round without changing to another rail
##   trembles  it goes to and fro six times in a row while he moves on
##   hidden    something solid stands between it and his chest (looked at every 15 rounds; walls that have vanished do not count): how often, and what

const LONG := 80000                # msec of work, then the run stops
const LEAP := 60.0
const SIGHT := 15
const SCENES := 150                # places from this number on are for scenes and fights: nobody walks in there

var data := ""


## Starts when the tree stands.
func _init() -> void:
	_run.call_deferred()


## All rooms, or those asked for, one after the other, until they are done or the time is up.
func _run() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms")))
	var every := 1
	var first := 0
	if args and args[0].begins_with("room="):
		rooms = Array(args[0].substr(5).split(","))
	elif args:
		every = int(args[0])
		first = int(args[1]) if args.size() > 1 else 0
	var began := Time.get_ticks_msec()
	for k in range(first, rooms.size(), every):
		if Time.get_ticks_msec() - began > LONG:
			print("time is up at %d" % k)
			break
		var file := data.path_join("rooms/%s/walk.json" % rooms[k])
		if FileAccess.file_exists(file):
			_room(rooms[k], JSON.parse_string(FileAccess.get_file_as_string(file)))
	print("done")
	OS.kill(OS.get_process_id())


## One room: Jack is put on many places of its floor, and leaps, trembling and places where a wall hides him are counted. id in hexadecimal; info: its walk.json.
func _room(id: String, info: Dictionary) -> void:
	if not info.get("rails"):
		return
	var ground := PortGround.open(info)
	var room := Room.open(data, id, Mods.new("", true))
	if not room:
		return
	root.add_child(room)
	var motion := PortMotion.open(data.path_join("rooms").path_join(id), info, 10 * PortState.HOUR)
	var facing := PortFacing.open(data, id, motion, room)
	room._know()
	motion.show(room, 1)
	var state := PortState.new()
	state.clock = 10 * PortState.HOUR
	var people := PortPeople.new()
	people.show_figures = false
	root.add_child(people)
	people.leader = PortActor.new()
	people.leader.moves = PortMoves.open(data, "1083")
	people.open(data, null, state)
	people.motion = motion
	people.begin_day()
	people.leader.enter(ground, ground.entry(int(ground.spots.keys()[0]))[0] if ground.spots else Vector3.ZERO, 0)
	people.enter(id.hex_to_int(), ground, info)
	for i in 3:
		people.step()                                        # the room's own scripts hide parts of it
	motion.paint(room)
	for n in motion._names.size():                       # what is not there at this hour or in this part of the story
		var c := motion.colour(n)
		c.w *= people.looks.get(n, 1.0)
		if people.paint and not people.paint.plain():
			c *= people.paint.tone(n)
		room.paint_node(n, c, people.looks.has(n))
	people.free()
	var solid := _solid(room)
	var rails := PortRails.open(info)
	var walls := PortWalls.open(info)
	var jack := PortJack.new()
	jack.moves = PortMoves.open(data, "1083")
	var leaps := 0
	var trembles := 0
	var asked := 0
	var hidden := 0
	var by := {}
	var first := {}
	for n: String in ground.spots if rails.rails else {}:      # without a rail there is no walking camera
		if int(n) >= SCENES:
			continue
		var spot := ground.entry(int(n))
		ground.under(spot[0])
		if ground.word < 0 or ground.word & 0x80:
			continue
		for i in 8:
			jack.enter(ground, spot[0], spot[1])
			rails._now = null
			rails._left = 0
			rails.follow(jack.at, ground.camera)
			walls.step(rails.eye, rails.target, 0.0, true)
			var way := Vector3.ZERO
			var back := 0
			for r in 150:
				var eye := rails.eye
				var rail := rails._now
				var from := jack.at
				jack.step(i * TAU / 8, 90)
				ground.under(jack.at)
				rails.follow(jack.at, ground.camera)
				walls.step(rails.eye, rails.target)
				var gone := rails.eye - eye
				if rails._now == rail and rails._left == 0 and gone.length() > LEAP:
					leaps += 1
					first.get_or_add("leap", "entry %s way %d round %d: %d cm, Jack %s went %.1f" % [n, i, r, gone.length(), jack.at.snapped(Vector3.ONE), jack.at.distance_to(from)])
				back = back + 1 if gone.length() > 0.5 and way.length() > 0.5 and gone.dot(way) < 0 else 0
				if back == 6:
					trembles += 1
					first.get_or_add("trembles", "entry %s way %d round %d at %s" % [n, i, r, jack.at.snapped(Vector3.ONE)])
				way = gone
				if r % SIGHT == 0:
					asked += 1
					var look := Transform3D(Basis.IDENTITY, Vector3(rails.eye.x, -rails.eye.y, -rails.eye.z) * 0.01)
					facing.look(look.looking_at(Vector3(rails.target.x, -rails.target.y, -rails.target.z) * 0.01 + Vector3(0.0001, 0, 0)), room)
					var gone_now := walls.opacity()
					for w: int in facing.shares:
						gone_now[w] = minf(gone_now.get(w, 1.0), facing.shares[w])
					var what := _between(solid, gone_now, rails.eye, jack.at - Vector3(0, 110, 0))
					if what >= 0:
						hidden += 1
						by[what] = by.get(what, 0) + 1
						first.get_or_add("hidden", "entry %s way %d round %d, Jack %s" % [n, i, r, jack.at.snapped(Vector3.ONE)])
	var worst := by.keys()
	worst.sort_custom(func(a: int, b: int) -> bool: return by[a] > by[b])
	print("%s: %d leaps, %d trembles, hidden %d of %d %s %s" % [id, leaps, trembles, hidden, asked, worst.slice(0, 4).map(func(o: int) -> String: return "%d %s %d" % [o, _names.get(o, ""), by[o]]), first if first else ""])
	room.free()

var _names := {}


## Everything one cannot see through: [node of the disc's tree, its triangles in the room, seen from both sides?, box].
func _solid(room: Room) -> Array:
	var out := []
	var numbers := {}
	for n: int in room._live:
		numbers[room._live[n][0]] = n
	_names.clear()
	for o: MeshInstance3D in room.objects.find_children("*", "MeshInstance3D", true, false):
		if not o.is_visible_in_tree():
			continue
		var node := -1
		var up: Node = o
		while up and up != room and node < 0:                # its number in the disc's tree is what fading goes by
			node = numbers.get(up, -1)
			up = up.get_parent()
		if node < 0:
			node = 100000 + out.size()
		_names[node] = o.name
		for s in o.mesh.get_surface_count():
			var m := o.get_surface_override_material(s) as ShaderMaterial
			if not m:
				m = o.mesh.surface_get_material(s) as ShaderMaterial
			if m and (m.shader.code.contains("blend_") or m.shader.code.contains("depth_draw_never") or m.shader.resource_path.contains("clear")):
				continue
			var one := ArrayMesh.new()
			one.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, o.mesh.surface_get_arrays(s))
			var t := one.generate_triangle_mesh()
			if t:
				out.append([node, t, m == null or m.shader.code.contains("cull_disabled"), o.global_transform.affine_inverse(), t.get_faces()])
	return out


## The number of what stands between two places (as the game counts), -1 = nothing. One-sided surfaces only count from their front.
func _between(solid: Array, gone: Dictionary, a: Vector3, b: Vector3) -> int:
	var from := Vector3(a.x, -a.y, -a.z) * 0.01
	var to := Vector3(b.x, -b.y, -b.z) * 0.01
	for s: Array in solid:
		if gone.get(s[0], 1.0) < 0.5:
			continue
		var x: Vector3 = s[3] * from
		var y: Vector3 = s[3] * to
		var way := (y - x).normalized()
		for i in 8:
			var hit: Dictionary = s[1].intersect_segment(x, y)
			if not hit:
				break
			var f: PackedVector3Array = s[4]
			var k: int = hit["face_index"] * 3
			if s[2] or (f[k + 1] - f[k]).cross(f[k + 2] - f[k]).dot(way) > 0:      # corners run clockwise seen from the front
				return s[0]
			x = hit["position"] + way * 0.005
	return -1
