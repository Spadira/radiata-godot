class_name PortSurfaceMore
extends RefCounted
## What the files of rooms and figures say about their surfaces and the converted models leave out, and how strong things glow in a room (glow.gd takes that): how far a picture has slid at first, pictures whose shift follows the camera (the glint of jewels), and
## triangles of one colour. data/surface_more.json of tools/export_surface_more.py; without it everything looks as it does without these.

static var off := false            # for comparisons
static var _all := {}              # the file, read once for a folder
static var _all_of := ""           # that folder
static var _reads := Mutex.new()   # rooms and figures are read in several threads


## What the file says of one room (kind "rooms") or figure ("figures"), {} = nothing. The first call reads the file, so it belongs to the main thread (PortStock.lists).
static func of(data: String, kind: String, id: String) -> Dictionary:
	_reads.lock()
	if _all_of != data:
		_all_of = data
		var path := PortKnown.tried(data.path_join("surface_more.json"))
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {}
	var result: Dictionary = _all.get(kind, {}).get(id, {}) if not off else {}
	_reads.unlock()
	return result


## Gives the triangles that the file draws in one colour that of their last corner, and its normal: PRIM of their material has no bit 3 (IIP), so the console takes the colour of the corner that
## comes last and lets nothing go over. Each gets three corners of its own at the end of the surface; so the numbers in layers.json stay right. Has to come before PortCoats.lay and after PortRoomShapes.lay.
static func flatten(root: Node, data: String, kind: String, id: String) -> void:
	var flat: Dictionary = of(data, kind, id).get("flat", {})
	for o: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false) if flat else []:
		if flat.has(str(o.name)):
			var made := _flattened(o.mesh, flat[str(o.name)])
			if made:
				o.mesh = made
			else:
				push_warning("%s: the flat triangles of %s are for another object" % [id, o.name])


## The same mesh with these triangles in one colour, null = it has not so many. those: surface -> [[first triangle, triangles], ..].
static func _flattened(from: ArrayMesh, those: Dictionary) -> ArrayMesh:
	var made := ArrayMesh.new()
	made.resource_name = from.resource_name
	for k in from.get_blend_shape_count():
		made.add_blend_shape(from.get_blend_shape_name(k))
	made.blend_shape_mode = from.blend_shape_mode
	for s in from.get_surface_count():
		var arrays := from.surface_get_arrays(s)
		var shapes := from.surface_get_blend_shape_arrays(s)
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var count: int = arrays[Mesh.ARRAY_VERTEX].size()
		var takes := PackedInt32Array()                  # for each new corner: which it is a copy of
		var last := PackedInt32Array()                   # and which gives it its colour
		for span: Array in those.get(str(s), []):
			if (span[0] + span[1]) * 3 > index.size():
				return null
			for t in range(int(span[0]) * 3, int(span[0] + span[1]) * 3, 3):
				var end := maxi(index[t], maxi(index[t + 1], index[t + 2]))      # corners stand in the order of the strip, so the last has the highest number whichever way the triangle is turned
				for k in 3:
					takes.append(index[t + k])
					last.append(end)
					index[t + k] = count + takes.size() - 1
		if takes:
			arrays[Mesh.ARRAY_INDEX] = index
			for columns: Array in [arrays] + shapes:
				_longer(columns, count, takes, last)
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
		made.surface_set_material(s, from.surface_get_material(s))
	return made


## Adds the new corners to every column that is there; normals, their tangents and colours come from the last corner of the triangle.
static func _longer(columns: Array, count: int, takes: PackedInt32Array, last: PackedInt32Array) -> void:
	for kind in mini(columns.size(), Mesh.ARRAY_INDEX):
		if columns[kind] == null or columns[kind].is_empty():
			continue
		var wide: int = columns[kind].size() / count
		var from := last if kind in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR] else takes
		var all: Variant = columns[kind]
		for i in from:
			for k in wide:
				all.append(all[i * wide + k])
		columns[kind] = all


## Shifts the pictures as the file has them at first, and marks those whose shift follows the camera (surface.gdshaderinc). A movement that names the shift takes its place, as in the original both write +40 and +44 of
## the modifier (ScrollTexture_SetData 0026bc80, Motion_SetValues kinds 65 to 67). which: Room or Person, part: node -> its object.
static func begin(which: Node, data: String, kind: String, id: String, part: Callable) -> void:
	var those := of(data, kind, id)
	for n: String in those.get("shift", {}):
		if part.call(int(n)):                            # a room looks its things up with this
			which.slides(int(n), Vector2(those["shift"][n][0], those["shift"][n][1]))
	for n: String in those.get("shine", {}):
		for p: Array in those["shine"][n]:
			for how: ShaderMaterial in Room.own_materials(part.call(int(n)), p[0]):
				how.set_shader_parameter("glint", Vector3(p[1], p[2], p[3]))


## How far the picture of a thing is shifted, in whole pictures; the same as in surface.gdshaderinc, for checks. place: the thing's own as Godot counts, eye: where the camera is, how: [factor, width, height].
## PictureScroll_Build 0026a920, way 2: the height of the axis is turned round there and that of the way to the camera is not. That is a mistake of the original, kept.
static func shine(place: Transform3D, eye: Vector3, how: Vector3) -> Vector2:
	var axis := (place.basis.y * Vector3(-1, -1, 1)).normalized()
	var way := ((eye - place.origin) * Vector3(1, -1, -1)).normalized()
	var back := 2.0 * axis.dot(way) * axis - way
	var share := Vector2(0.5, 0.5) - 0.159155443 * Vector2(atan2(absf(back.z), back.x), atan2(back.y, back.z))
	var size := Vector2(how.y, how.z)
	return Vector2(Vector2i(how.x * share * size)) / size
