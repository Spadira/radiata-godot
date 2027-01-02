class_name Person
extends Node3D
## One figure out of data/persons/<disc file>: 1083 is Jack, 1084 Ganz. Stands on its own origin, in the pose its file holds.

var info := {}  # person.json
var skeletons: Array[Node] = []  # of the figure
var modded_textures := 0  # how many a mod replaced
var changed_meshes := 0  # how many a mod changed
var _added := []                     # meshes only a mod has
var _main := -1                      # they are seen and coloured like this node
var casters := {}                    # node of the disc's tree -> the simple body that throws the shadow; seen only by shade.gd
var _meshes := {}                    # node of the disc's tree -> its mesh
var _faces := {}                     # node of the disc's tree -> [mesh, which of its shapes, all things that draw it]
var _root := Vector3.ZERO  # where its first part is now
var _alone := false  # its parts have places in the room, no longer under each other
var _boxes := {}                      # node of a bone -> from its box, on which the skin hangs, back to the bone
var _turns: Array = []               # what decides when its parts are drawn (PortFigureOrder)
var _parts: Array = []               # per node of the disc's tree: [skeleton, bone] or [Node3D] or []


var _blend_data := ""
var _blend_rows: Variant = null
static var _infos := {}              # folder -> what the converter wrote down


## Reads a figure and lays the mods over it; null = it is not converted.
static func open(data: String, file: String, mods: Mods) -> Person:
	var folder := data.path_join("persons").path_join(file)
	if not FileAccess.file_exists(folder.path_join("person.gltf")):
		return null
	var changed := mods.models("persons".path_join(file)) if mods else []
	var got := PortStock.body(data, file, mods) if not changed else []
	var body: Node = got[0] if got else null
	if changed:                                          # with meshes of a mod it is read each time
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(folder.path_join("person.gltf"), state) == OK:
			body = doc.generate_scene(state)
			PortCoats.lay(body, folder.path_join("layers.json"))
	if not body:
		return null
	var p := Person.new()
	p._blend_data = data
	if not _infos.has(folder):
		_infos[folder] = got[2] if got else info_of(folder)
	p.info = _infos[folder]
	p.add_child(body)
	p.skeletons = body.find_children("*", "Skeleton3D", true, false)
	for path: String in changed:
		var done := Room.Models.into_person(body, path)
		p.changed_meshes += done[0]
		p._added += done[1]
	p.modded_textures = Room.paint(body, data, mods) if changed else got[1]
	if changed:
		PortFog.on_body(body, data, file)
		PortFigureOrder.prepare(body, data, file, false)
	Room.knows_over(body)
	p._find(body)
	if not changed:
		PortSurfaceMore.begin(p, data, "figures", file, p.mesh_of)
	p._turns = PortFigureOrder.rows_for(data, p, p._meshes, p._parts)
	return p


## What the converter wrote down about the figure in this folder. In whatever thread: with a figure read ahead it comes along.
static func info_of(folder: String) -> Dictionary:
	var out: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("person.json")))
	for name_of: String in ["sides", "depths"]:            # only figures that have such surfaces (Room.front_mixed), or see-through ones that write their depth (Room.writes_depth)
		var path := folder.path_join(name_of + ".json")
		out[name_of] = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	return out


## Its see-through parts are told their turn while it is in the world.
func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE:
		PortFigureOrder.comes(self, _turns)
	elif what == NOTIFICATION_EXIT_TREE:
		PortFigureOrder.goes(self)


## A figure without a body, for what only has particles. file: number of its file.
static func bare(file: String) -> Person:
	var p := Person.new()
	p.info = {"nodes": [], "file": file}
	return p


## Finds bones, meshes, simple bodies for shadows and shapes of the face by the names of the file.
func _find(body: Node) -> void:
	for n: String in info["nodes"]:
		var part := []
		for s: Skeleton3D in skeletons:
			if s.find_bone(n) >= 0:
				part = [s, s.find_bone(n)]
				break
		if not part:
			var plain := body.find_child(n, true, false) as Node3D
			if plain:
				part = [plain]
		var o := body.find_child(n + " mesh", true, false) as Node3D
		if o:
			_meshes[_parts.size()] = o
			for one: MeshInstance3D in PortFigureOrder.things(o) if o is MeshInstance3D else []:
				if info.get("sides", {}).has(str(_parts.size())):
					Room.front_mixed(one, info["sides"][str(_parts.size())])
				if info.get("depths", {}).has(str(_parts.size())):
					Room.writes_depth(one, info["depths"][str(_parts.size())])
			if o is MeshInstance3D and o.skin:
				var box: AABB = o.get_aabb()                 # as he stands; lying and leaping he reaches further
				var far := maxf(box.position.abs()[box.position.abs().max_axis_index()], box.end.abs()[box.end.abs().max_axis_index()]) * 1.5 + 4
				for one: MeshInstance3D in PortFigureOrder.things(o):
					one.custom_aabb = AABB(Vector3.ONE * -far, Vector3.ONE * far * 2)
			if n.to_upper().begins_with("SHADOW"):
				casters[_parts.size()] = o
				(o as MeshInstance3D).layers = 0
		_parts.append(part)
	for i: int in _meshes:
		if not casters.has(i) and (_main < 0 or _meshes[i].skin and not _meshes[_main].skin):
			_main = i
	for n: String in info.get("boxes", {}):
		var b: Array = info["boxes"][n]
		_boxes[int(n)] = Transform3D(Vector3(b[0], b[4], b[8]), Vector3(b[1], b[5], b[9]), Vector3(b[2], b[6], b[10]), Vector3(b[3], b[7], b[11])).affine_inverse()
	for n: String in info.get("faces", {}):
		var f: Array = info["faces"][n]
		if _meshes.has(int(f[0])):
			var which := int(f[1])
			var m := _meshes[int(f[0])].mesh as ArrayMesh          # of a mod: its shapes by name, as many as it has
			if m and changed_meshes:
				var names: Array = _meshes[int(f[0])].get_meta("faces", [])
				if names:
					which = -1
					for k in m.get_blend_shape_count():
						if m.get_blend_shape_name(k) == names[int(f[1])]:
							which = k
			if which >= 0:
				_faces[int(n)] = [_meshes[int(f[0])], which, PortFigureOrder.things(_meshes[int(f[0])])]
			_parts[int(n)] = []


## The game's matrix (3 rows, heights downwards, 100 = 1) as Godot's.
static func matrix(m: PackedFloat32Array, k: int) -> Transform3D:
	return Transform3D(Vector3(m[k], -m[k + 4], -m[k + 8]), Vector3(-m[k + 1], m[k + 5], m[k + 9]), Vector3(-m[k + 2], m[k + 6], m[k + 10]),
			Vector3(m[k + 3], -m[k + 7], -m[k + 11]) * 0.01)


## Takes over a pose of the running game: 12 numbers per node, its matrix in the room, heights growing downwards.
func pose(m: PackedFloat32Array, tints: PackedByteArray) -> void:
	_root = matrix(m, 0).origin
	if not _alone:                                       # every part gets its place in the room; effects shrink to nothing, and nothing can be placed under that
		_alone = true
		for part: Array in _parts:
			if part:
				part[0].top_level = true
	for i in mini(_parts.size(), m.size() / 12):
		var part: Array = _parts[i]
		if not part:
			continue
		var t := matrix(m, i * 12)
		if part.size() == 2:
			part[0].set_bone_global_pose(part[1], part[0].transform.affine_inverse() * (t * _boxes[i] if _boxes.has(i) else t))      # what comes is the place of the box
		else:
			part[0].transform = t
	for i: int in _faces:
		if i * 12 < m.size():
			var much := m[i * 12] * 0.01
			face(i, much if is_finite(much) else 0.0)
	for i: int in _meshes:
		Room.tint(_meshes[i], tints, i)
	if _main >= 0:
		for o: Node3D in _added:
			Room.tint(o, tints, _main)


## The same with places worked out here (port/moves.gd): one per node, in the room.
func stand(places: Array[Transform3D]) -> void:
	_root = places[0].origin
	if not _alone:
		_alone = true
		for part: Array in _parts:
			if part:
				part[0].top_level = true
	for s: Skeleton3D in skeletons:                      # goes along with him: what lies far from it counts as out of sight
		s.transform = Transform3D(Basis.IDENTITY, _root)
	var skeleton: Skeleton3D = null                      # the one the last bone belonged to, and the way back out of it: the same for all its bones
	var back := Transform3D.IDENTITY
	for i in mini(_parts.size(), places.size()):
		var part: Array = _parts[i]
		if part.size() == 2:
			if part[0] != skeleton:
				skeleton = part[0]
				back = skeleton.transform.affine_inverse()
			skeleton.set_bone_global_pose(part[1], back * places[i])
		elif part:
			part[0].transform = places[i]
			skeleton = null


## As before its first pose, for another use of it (PortMark.as_new); its meshes are put back by node_look.gd.
func stands_again() -> void:
	_root = Vector3.ZERO
	_alone = false
	_solid = 0x40404040


## Whether its body is drawn: a hidden one throws no shadow.
func seen() -> bool:
	return _solid >> 24 > 0 and (_main < 0 or not _meshes[_main] or _meshes[_main].visible)


var _solid := 0x40404040           # colour and opacity of the whole figure as Room.tint takes them, 64 of each = as it is

## How solid the whole figure is, 0 to 1, and its colour, 1 = as it is. What was hidden before stays hidden.
func fade(much: float, light := Vector3.ONE) -> void:
	var all := bytes(Vector4(light.x, light.y, light.z, much))
	var now := all[3]
	if all.decode_u32(0) == _solid:
		return
	_solid = all.decode_u32(0)
	for o: Node3D in _meshes.values() + _added:
		if o.visible or o.get_meta("faded", false):
			Room.tint(o, all, 0)
			o.set_meta("faded", now == 0)


## Every part its own colour and opacity: node -> four numbers, 1 = as it is. What was hidden before stays hidden.
func dye(tone: Callable) -> void:
	for i: int in _meshes:
		var c: Vector4 = tone.call(i)
		var o: Node3D = _meshes[i]
		if casters.has(i):
			o.set_meta("no_shadow", c.w < 0.5)
		elif o.visible or o.get_meta("faded", false):
			Room.tint(o, bytes(c), 0)
			if Room.has_own(o):                          # what glows by itself fades along
				Room.tint_own(o, bytes(c).decode_u32(0))
			o.set_meta("faded", c.w * 64 < 0.5)
	for o: Node3D in _added:
		if o.visible or o.get_meta("faded", false):
			var c: Vector4 = tone.call(_main)
			Room.tint(o, bytes(c), 0)
			o.set_meta("faded", c.w * 64 < 0.5)


## Lets the colours of its pictures go over into others (tools/export_blends.py). over: node -> {number: how far}; of several only the one that is farthest is seen.
func colours_over(over: Callable) -> void:
	if not _meshes:
		return
	if _blend_rows == null:
		_blend_rows = PortStock.blends(str(info["file"]), _blend_data)
	var all: Dictionary = _blend_rows
	for i: int in _meshes:
		var mine: Array = all.get(str(i), [])
		if not mine:
			continue
		var most := 0.0
		var number := -1
		var now: Dictionary = over.call(i)
		for n: int in now:
			if now[n] > most:
				most = now[n]
				number = n
		Room.go_over(_meshes[i], mine.filter(func(b: Array) -> bool: return int(b[0]) == number), most, _blend_data)


## Colour and opacity as Room.tint takes them: 64 = 1.
static func bytes(c: Vector4) -> PackedByteArray:
	return PackedByteArray([clampi(roundi(c.x * 64), 0, 255), clampi(roundi(c.y * 64), 0, 255), clampi(roundi(c.z * 64), 0, 255), clampi(roundi(c.w * 64), 0, 64)])


## Which nodes the soft glow is for: 1 byte per node, or nothing.
func glows(marks: PackedByteArray) -> void:
	for i: int in _meshes:
		Room.glows(_meshes[i], marks, i)
	if _main >= 0:
		for o: Node3D in _added:
			Room.glows(o, marks, _main)


## The layer the whole figure is seen on: 1 = in the room.
func on_layer(layer: int) -> void:
	for i: int in _meshes:
		if not casters.has(i):
			for m: MeshInstance3D in _meshes[i].find_children("*", "MeshInstance3D", true, false) + ([_meshes[i]] if _meshes[i] is MeshInstance3D else []):
				m.layers = layer
	for o: MeshInstance3D in _added:
		o.layers = layer


## The shapes of the living face by the numbers the game counts them with: number -> node. mesh: the node of MorphObject, for only that mesh can live by itself
## (Face_FindShapes looks for the name); those of other meshes belong to the movements alone.
func face_shapes(mesh: int) -> Dictionary:
	var out := {}
	for i: int in _faces:
		if mesh >= 0 and _faces[i][0] == _meshes.get(mesh):
			var number := _number_of(i)
			if number >= 0 and number < 15:
				out[number + 1] = i
	return out


## The number of the change of a face at this node, as its shape is called ("face 3"); -1 = it has another name.
func _number_of(node: int) -> int:
	var name := str(((_faces[node][0] as MeshInstance3D).mesh as ArrayMesh).get_blend_shape_name(_faces[node][1]))
	return int(name.substr(5)) if name.begins_with("face ") else -1


var _changes := {}                 # Vector2i(node of the mesh, number) -> node of the change, -1 = there is none

## How strong change `number` of the mesh at this node is, 0 to 1; nothing happens when the mesh has no such change.
func change(node: int, number: int, much: float) -> void:
	var key := Vector2i(node, number)
	if not _changes.has(key):
		_changes[key] = -1
		for i: int in _faces:
			if _faces[i][0] == _meshes.get(node) and _number_of(i) == number:
				_changes[key] = i
	if _changes[key] >= 0:
		face(_changes[key], much)


## A shape of the face, by the node that moves it: 0 = not at all, 1 = fully.
func face(node: int, much: float) -> void:
	for m: MeshInstance3D in _faces[node][2]:
		m.set_blend_shape_value(_faces[node][1], clampf(much, 0.0, 1.0))


## Numbers of the nodes that carry a mesh of their own.
func nodes_with_mesh() -> Array:
	return _meshes.keys()


## Do some of its surfaces have a colour of their own?
func has_own(node: int) -> bool:
	return Room.has_own(_meshes[node])


## The mesh of this node, null = none.
func part(node: int) -> Node3D:
	return _meshes.get(node)


## The colour of its surfaces that have one of their own (4 bytes, 64 = 1).
func colour(node: int, now: int) -> void:
	if _meshes.has(node):
		Room.tint_own(_meshes[node], now)


## The mesh of this part, null if it has none.
func mesh_of(node: int) -> Node3D:
	return _meshes.get(node)


## How far the picture of this part has slid.
func slides(node: int, by: Vector2, which := &"slide") -> void:
	if _meshes.has(node):
		Room.slide(_meshes[node], by, which)


## Where the figure's root stands after the last pose.
func spot() -> Vector3:
	return _root
