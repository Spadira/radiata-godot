class_name PortRoomShapes
extends RefCounted
## Things of a room that change their shape: the stems of the mushroom lifts, leaves that serve as doors, flowers that close at night, steam, hangings, grass. data/room_shapes.json of
## tools/export_room_shapes.py. Here the objects get their shapes; PortRoomValues lets the movement of the room set how far each has gone, in percent (Motion_SetValues, kinds 62 to 64; Face_SetStrength 001eec30).

static var _all := {}              # the file, read once for a folder
static var _all_of := ""           # that folder
static var _reads := Mutex.new()   # rooms are read in several threads


## What changes its shape in a room: dict(meshes, tracks), {} = nothing. The first call reads the file, so it belongs to the main thread (PortStock.lists).
static func of(data: String, id: String) -> Dictionary:
	_reads.lock()
	if _all_of != data:
		_all_of = data
		var path := PortKnown.tried(data.path_join("room_shapes.json"))
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {}
	var result: Dictionary = _all.get(id, {})
	_reads.unlock()
	return result


## Gives the objects of a room their shapes, each as strong as its file has it at first. Has to come before PortCoats.lay, which makes further surfaces out of these.
static func lay(root: Node, data: String, id: String) -> void:
	var meshes: Dictionary = of(data, id).get("meshes", {})
	for n: String in meshes:
		var o := root.get_node_or_null(NodePath(n)) as MeshInstance3D
		var those := about(meshes, n)
		var made := _shaped(o.mesh, those) if o else null
		if not made:
			push_warning("%s: the shapes of %s are for another object" % [id, n])
			continue
		o.mesh = made
		for k: int in those["shapes"].size():
			set_strength(o, k, those["shapes"][k], those["shapes"][k][1])


## What the file says about an object; several may have the same mesh, then it is written once.
static func about(meshes: Dictionary, called: String) -> Dictionary:
	return meshes[meshes[called].get("like", called)]


## The same mesh with shapes, null = the file is for one with other corners.
static func _shaped(from: ArrayMesh, those: Dictionary) -> ArrayMesh:
	if from.get_surface_count() != those["surfaces"].size():
		return null
	var made := ArrayMesh.new()
	made.resource_name = from.resource_name
	made.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for k: int in those["shapes"].size():
		made.add_blend_shape("shape %d" % k)
	for s in from.get_surface_count():
		var arrays := from.surface_get_arrays(s)
		var shapes: Array[Array] = []
		for moves: Array in those["surfaces"][s]:
			var one := []
			one.resize(Mesh.ARRAY_MAX)
			for column: Array in [[Mesh.ARRAY_VERTEX, moves[0]], [Mesh.ARRAY_NORMAL, moves[1]]]:
				var to: PackedVector3Array = arrays[column[0]].duplicate()
				if column[1] != null:
					var far := Marshalls.base64_to_raw(column[1]).to_float32_array()
					if far.size() < to.size() * 3:           # Godot drops corners at the very end that no triangle uses, so there may be more
						return null
					for i in to.size():
						to[i] += Vector3(far[i * 3], far[i * 3 + 1], far[i * 3 + 2])
				one[column[0]] = to
			shapes.append(one)
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
		made.surface_set_material(s, from.surface_get_material(s))
	return made


## How far one shape of an object has gone, in percent. limits: [number, strength at first, least, most]; what lies outside the two is cut off.
static func set_strength(o: MeshInstance3D, which: int, limits: Array, strength: float) -> void:
	var share := 0.01 * maxf(minf(strength, limits[3]), limits[2])
	for m: Node in [o] + o.get_children():                   # with those of its see-through surfaces that are drawn after it (PortFigureOrder.split)
		if m is MeshInstance3D and which < m.get_blend_shape_count() and (m == o or m.has_meta("then")):
			m.set_blend_shape_value(which, share)
