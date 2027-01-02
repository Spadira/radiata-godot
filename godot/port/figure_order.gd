class_name PortFigureOrder
extends RefCounted
## The order in which the see-through parts of figures are drawn, by the same rule as those of rooms (room_order.gd): one drawing layer after the other (Mesh_ChooseLayer 0020b060), and in a
## layer the farthest first, by the nearest point of the ball round the part (Models_CullAll 001f3da0). Bones do not move the ball (Mesh_Sphere 0020af40), only the node the mesh belongs to.
## A solid part whose opacity is below 1 has its turn among the see-through ones too. What a mesh has of mixed surfaces is drawn one right after the other, in the order of the file or the other
## way round (Mesh_SortPieces 0020b3d0): each gets a thing of its own to draw, a hair nearer than the one before. The list is data/figure_order.json (tools/export_order.py).

const UNSORTED := [1, 6, 8, 11]    # drawing layers that are left in the order in which their things came into the world (Renderer_OrderPicture 001f1830)
const BEHIND := 50000.0            # metres: where the first of an unsorted layer counts as standing; each one that came later stands one nearer
const NEARER := 0.0005             # metres between two surfaces of one mesh
const BY_NUMBER := 0.03            # the same in an unsorted layer, where numbers are too large for less
const WHOLE := 0x40                # opacity 1, as Room.tint notes it

static var off := false            # the bridge tells each part its turn itself
static var _all := {}              # figure_order.json, read once for a folder
static var _all_of := ""           # that folder
static var _there := {}            # figures in the world -> their rows: [the mesh, its things to draw, the part it belongs to, middle of its ball, radius, drawing layer, its number]
static var _count := 0             # parts of unsorted layers so far
static var _asked := false         # told before every picture
static var _reads := Mutex.new()   # figures are read in several threads


## The rows of a figure: name of a node -> [drawing layer, middle and radius of its ball in the axes of the node, its mixed surfaces in their order]; {} = none.
## The first call reads the list, so it belongs to the main thread (PortStock.lists).
static func of(data: String, file: String) -> Dictionary:
	_reads.lock()
	if _all_of != data:
		var path := data.path_join("figure_order.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {}
		_all_of = data
	var result: Dictionary = _all.get(file, {})
	_reads.unlock()
	return result


## Gives the parts of a body that was just read their drawing layers, and parts their mixed surfaces. as_read: no mod has changed its meshes.
static func prepare(body: Node, data: String, file: String, as_read := true) -> void:
	var made := {}                                       # a material and its layer -> the one with that layer
	var rows := of(data, file)
	for n: String in rows:
		var m := body.find_child(n + " mesh", true, false) as MeshInstance3D
		if not m or not m.mesh:
			continue
		m.sorting_use_aabb_center = false
		var turn: int = PortRoomOrder.TURNS.get(int(rows[n][0]), 0)
		for s in m.mesh.get_surface_count() if int(rows[n][0]) else 0:
			var how := m.get_surface_override_material(s)
			if how and how.render_priority != turn and how.render_priority != Material.RENDER_PRIORITY_MAX:
				var key := [how, turn]
				if not made.has(key):
					made[key] = how.duplicate()
					made[key].render_priority = turn
				m.set_surface_override_material(s, made[key])
		if as_read:
			split(m, rows[n][5] if rows[n].size() > 5 else [])


## Takes all mixed surfaces of a mesh but the first into things of their own, so that their order is certain: among surfaces of one thing Godot promises none. order: numbers of the surfaces
## in its file. A second picture over a surface comes right after it.
static func split(m: MeshInstance3D, order: Array) -> void:
	var starts: PackedInt32Array = m.mesh.get_meta("starts", PackedInt32Array())      # with PortCoats a surface of the file has become several
	var mixed := []
	for s in m.mesh.get_surface_count():
		var name_ := m.mesh.surface_get_material(s).resource_name if m.mesh.surface_get_material(s) else ""
		if name_.contains("_clear") or name_.contains("_layer"):
			mixed.append([order.map(func(x: float) -> int: return int(x)).find(starts.bsearch(s, false) - 1 if starts else s), s])
	if mixed.size() < 2:
		return
	mixed.sort()
	var from := m.mesh as ArrayMesh
	var hows := range(from.get_surface_count()).map(func(s: int) -> Material: return m.get_surface_override_material(s))
	var later := mixed.slice(1).map(func(x: Array) -> int: return x[1])
	m.mesh = _only(from, range(from.get_surface_count()).filter(func(s: int) -> bool: return not s in later))
	var at := 0
	for s in from.get_surface_count():
		if not s in later:
			m.set_surface_override_material(at, hows[s])
			at += 1
	for k in later.size():
		var o := MeshInstance3D.new()
		o.name = "then %d" % (k + 1)
		o.set_meta("then", true)
		o.mesh = _only(from, [later[k]])
		o.skin = m.skin
		o.skeleton = NodePath("../" + str(m.skeleton)) if m.skin else NodePath()
		o.custom_aabb = m.custom_aabb
		o.cast_shadow = m.cast_shadow
		o.layers = m.layers
		o.sorting_use_aabb_center = false
		o.sorting_offset = (k + 1) * NEARER              # for those nobody sorts
		m.add_child(o)
		o.set_surface_override_material(0, hows[later[k]])


## The same mesh with some of its surfaces.
static func _only(from: ArrayMesh, which: Array) -> ArrayMesh:
	var made := ArrayMesh.new()
	made.resource_name = from.resource_name
	for k in from.get_blend_shape_count():
		made.add_blend_shape(from.get_blend_shape_name(k))
	made.blend_shape_mode = from.blend_shape_mode
	for s: int in which:
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, from.surface_get_arrays(s), from.surface_get_blend_shape_arrays(s))
		made.surface_set_material(made.get_surface_count() - 1, from.surface_get_material(s))
	return made


## A mesh and what was taken out of it, in the order in which they are drawn.
static func things(m: Node3D) -> Array:
	return [m] + m.get_children().filter(func(o: Node) -> bool: return o.has_meta("then"))


## What look needs for a figure. meshes, parts: as Person has them, by the number of the node.
static func rows_for(data: String, figure: Person, meshes: Dictionary, parts: Array) -> Array:
	var out := []
	var rows := of(data, str(figure.info["file"]))
	for i: int in meshes:
		var r: Array = rows.get(figure.info["nodes"][i], [])
		if r and parts[i] and meshes[i] is MeshInstance3D:
			_count += int(int(r[0]) in UNSORTED)
			out.append([meshes[i], things(meshes[i]), parts[i], Vector3(r[1], r[2], r[3]), float(r[4]), int(r[0]), _count])
	return out


## A figure is taken again in place of a new one: in the layers that are not sorted it has the turn of the one made last. rows: of rows_for.
static func made_again(rows: Array) -> void:
	for r: Array in rows:
		_count += int(r[5] in UNSORTED)
		r[6] = _count


## A figure comes into the world, or leaves it.
static func comes(figure: Person, rows: Array) -> void:
	if off or not rows:
		return
	_there[figure] = rows
	if not _asked:
		_asked = true
		RenderingServer.frame_pre_draw.connect(_look)


## It is told nothing more.
static func goes(figure: Person) -> void:
	_there.erase(figure)


## Before every picture: how far each part counts as being, for the camera that sees it.
static func _look() -> void:
	var eyes := {}                                       # view -> place of its camera, or null
	for p: Person in _there:
		if not p.is_visible_in_tree():
			continue
		var view := p.get_viewport()
		if not eyes.has(view):
			var camera := view.get_camera_3d()
			eyes[view] = camera.global_transform if camera else null
		if eyes[view] == null:
			continue
		var eye: Transform3D = eyes[view]
		var ahead := -eye.basis.z.normalized()
		for r: Array in _there[p]:
			var m: MeshInstance3D = r[0]
			if not m.visible or not r[5] and int(m.get_meta("tint", WHOLE << 24)) >> 24 >= WHOLE:
				continue
			var far: float = BEHIND - r[6]
			var step := BY_NUMBER
			if not r[5] in UNSORTED:
				var part: Array = r[2]
				var at: Transform3D = part[0].global_transform
				if part.size() > 1:
					at *= (part[0] as Skeleton3D).get_bone_global_pose(part[1])
				far = distance(at, r[3], r[4], eye.origin, ahead)
				step = NEARER
			var from := (m.global_position - eye.origin).dot(ahead)
			for k: int in r[1].size():
				r[1][k].sorting_offset = from - far + k * step


## Depth of the nearest point of a ball: that of its middle minus its radius, which grows with the longest column (Mesh_Sphere). at: where its axes are.
static func distance(at: Transform3D, middle: Vector3, radius: float, eye: Vector3, ahead: Vector3) -> float:
	var size := sqrt(maxf(at.basis.x.length_squared(), maxf(at.basis.y.length_squared(), at.basis.z.length_squared())))
	return (at * middle - eye).dot(ahead) - radius * size
