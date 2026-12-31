extends SceneTree
## Does anybody float over the ground or sink into it? -s port/feet_check.gd -- EVERY FIRST | room=ID,ID
## At three hours everybody in the room lives for 160 rounds, and every 20 rounds the lowest corner of the figure is compared with the ground right under it.
## Told is for everybody and each of their movements: the lowest and the highest gap in cm (above 0 = in the air) and where.

const LONG := 85000                # msec of work, then the run stops
const HOURS := [8, 13, 20]
const ROUNDS := 160
const LOOKS := 20

var data := ""
var _corners := {}                 # file of a figure -> its corners: [skeleton or node, bone or -1, places]


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## The rooms somebody lives in, or those asked for, at each of the hours, until they are done or the time is up.
func _run() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	var rooms := _lived_in()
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
		for hour: int in HOURS:
			_room(rooms[k], hour)
	print("done")
	OS.kill(OS.get_process_id())


## The rooms somebody is in at one of the hours, in order.
func _lived_in() -> Array:
	var state := PortState.new()
	var people := PortPeople.new()
	people.show_figures = false
	people.leader = PortJack.new()
	people.open(data, null, state)
	var out := {}
	for hour: int in HOURS:
		state.clock = hour * PortState.HOUR
		people.begin_day()
		for one: PortPeople.One in people.ones.values():
			if one.room >= 0:
				out["%x" % one.room] = true
	people.free()
	var list := out.keys()
	list.sort()
	return list


## One hour of a room.
func _room(room: String, hour: int) -> void:
	var file := data.path_join("rooms/%s/walk.json" % room)
	if not FileAccess.file_exists(file):
		return
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	var state := PortState.new()
	state.clock = hour * PortState.HOUR
	var people := PortPeople.new()
	root.add_child(people)
	var jack := PortActor.new()
	jack.id = 1
	jack.shown = true
	jack.moves = PortMoves.open(data, "1083")
	people.leader = jack
	people.open(data, Mods.new("", true), state)
	people.begin_day()
	var ground := PortGround.open(info)
	people.motion = PortMotion.open(data.path_join("rooms").path_join(room), info, state.clock)
	if not ground.spots:
		people.free()
		return
	var spot := ground.entry(int(ground.spots.keys()[0]))
	jack.enter(ground, spot[0], spot[1])
	people.enter(room.hex_to_int(), ground, info)
	var found := {}                                       # "person movement" -> [least, most, where the least was, where the most]
	for r in ROUNDS:
		jack.live()
		people.step()
		if r % LOOKS != LOOKS - 1:
			continue
		for one: PortPeople.One in people.ones.values():
			var a := one.actor
			if not a or not a.shown or a.hung_on or a.part or not a.on_ground or not a.figure or a.clear < 0.5:
				continue
			a.show_between(1)
			var low := _lowest(a.figure)
			if low == Vector3.INF:
				continue
			ground.under(Vector3(low.x, a.at.y, low.z))
			if ground.word < 0:
				continue
			var gap := ground.y - low.y                      # heights grow downwards
			ground.under(a.at)                               # at the edge of a floor his foot may be over a deeper one: the nearer of the two counts
			if ground.word >= 0 and absf(ground.y - low.y) < absf(gap):
				gap = ground.y - low.y
			var f: Array = found.get_or_add("%d %d" % [one.id, a.moves.now], [INF, -INF, Vector3.ZERO, Vector3.ZERO])
			if gap < f[0]:
				f[0] = gap
				f[2] = a.at
			if gap > f[1]:
				f[1] = gap
				f[3] = a.at
	for key: String in found:
		var f: Array = found[key]
		print("gap %s %d %s %.1f %.1f %s" % [room, hour, key, f[0], f[1], (f[2] as Vector3).snappedf(0.1)])
	people.free()


## The lowest corner of the figure as it stands now, as the game counts (cm, downwards).
func _lowest(p: Person) -> Vector3:
	var best := Vector3.INF
	for i: int in p._meshes:
		var o := p._meshes[i] as MeshInstance3D
		if not o or p.casters.has(i) or not o.visible or not o.mesh:
			continue
		var bones: Dictionary = _by_bone(o)
		var s: Skeleton3D = o.get_node_or_null(o.skeleton) as Skeleton3D if o.skin else null
		for b: int in bones:
			var t := s.global_transform * s.get_bone_global_pose(b) if s and b >= 0 else o.global_transform
			if absf(t.basis.determinant()) < 0.001:            # a part shrunk to nothing
				continue
			var row := Vector3(t.basis.x.y, t.basis.y.y, t.basis.z.y)      # only the height counts, until the lowest is known
			var least := INF
			var which := Vector3.ZERO
			for v: Vector3 in bones[b]:
				var h := row.dot(v)
				if h < least:
					least = h
					which = v
			if least + t.origin.y < best.y:
				best = t * which
	return Vector3(best.x, -best.y, -best.z) * 100 if best != Vector3.INF else best


## The corners of a mesh, each with the bone that holds it most, as that bone counts. Kept, since figures share their meshes.
func _by_bone(o: MeshInstance3D) -> Dictionary:
	if _corners.has(o.mesh):
		return _corners[o.mesh]
	var out := {}
	var s := o.get_node_or_null(o.skeleton) as Skeleton3D if o.skin else null
	for k in o.mesh.get_surface_count():
		var arrays := o.mesh.surface_get_arrays(k)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] else PackedInt32Array()
		var much: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS] if bones else PackedFloat32Array()
		var many := bones.size() / maxi(at.size(), 1)
		for i in at.size():
			var bone := -1
			var v := at[i]
			if s and many:
				var m := 0
				for j in many:
					if much[i * many + j] > much[i * many + m]:
						m = j
				var n := bones[i * many + m]
				bone = o.skin.get_bind_bone(n)
				if bone < 0:
					bone = s.find_bone(o.skin.get_bind_name(n))
				v = o.skin.get_bind_pose(n) * v
			out.get_or_add(bone, PackedVector3Array()).append(v)
	_corners[o.mesh] = out
	return out
