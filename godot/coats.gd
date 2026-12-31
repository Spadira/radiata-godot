class_name PortCoats
extends RefCounted
## What the console draws over a mesh again: fur, shine and second pictures, and pictures that mirror what is around (vector program 0, codes c to 2c; vu1-meshes.md of radiata-decomp, section 8).
## The figure's file holds every corner once; layers.json beside it says which corners are drawn again and how (tools/layers.py). Here the further corners are made, once for each figure read,
## so fur costs corners but no further things to draw. The rest is numbers for surface.gdshaderinc, noted at the material until Room.paint makes the real one.


static var off := false            # for comparisons: figures and rooms without any of it


## Adds to every mesh under root what the file says. Has to come before Room.paint and before models of mods are put in: these have what their maker gave them.
static func lay(root: Node, file: String) -> void:
	if off or not FileAccess.file_exists(file):
		return
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	for o: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if all.has(str(o.name)):
			o.mesh = _again(o.mesh, all[str(o.name)])


## The mesh once more, with the surfaces the groups ask for. those: number of a surface -> its groups, as in the file.
static func _again(from: ArrayMesh, those: Dictionary) -> ArrayMesh:
	var made := ArrayMesh.new()
	made.resource_name = from.resource_name
	for k in from.get_blend_shape_count():
		made.add_blend_shape(from.get_blend_shape_name(k))
	made.blend_shape_mode = from.blend_shape_mode
	var starts := PackedInt32Array()                     # surface of the file -> the first that comes from it here (PortFigureOrder.split)
	for s in from.get_surface_count():
		starts.append(made.get_surface_count())
		var arrays := from.surface_get_arrays(s)
		var shapes := from.surface_get_blend_shape_arrays(s)
		var how := from.surface_get_material(s)
		var groups: Array = those.get(str(s), [])
		if not groups or not _fits(groups, arrays):
			made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
			made.surface_set_material(made.get_surface_count() - 1, how)
			continue
		var rest := _rest(groups, arrays[Mesh.ARRAY_INDEX])
		if rest:
			var only := arrays.duplicate()
			only[Mesh.ARRAY_INDEX] = rest
			made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, only, shapes)
			made.surface_set_material(made.get_surface_count() - 1, how)
		for g: Dictionary in groups:
			_add(made, arrays, shapes, g["parts"], g.get("fur", {}), {})
			made.surface_set_material(made.get_surface_count() - 1, _noted(how, how.resource_name, g))
			if g.has("second"):
				_add(made, arrays, shapes, g["parts"], {}, g["second"])
				made.surface_set_material(made.get_surface_count() - 1, _noted(how, g["second"]["material"], g["second"], g))
	made.set_meta("starts", starts)
	return made


## Do the corners and triangles the groups name exist? If not, the figure's file is another one. Corners at the very end that no triangle uses are dropped by Godot; so a part may be shortened here.
static func _fits(groups: Array, arrays: Array) -> bool:
	var corners: int = arrays[Mesh.ARRAY_VERTEX].size()
	for g: Dictionary in groups:
		for p: Array in g["parts"]:
			if p[0] >= corners or (p[2] + p[3]) * 3 > arrays[Mesh.ARRAY_INDEX].size():
				return false
			p[1] = mini(int(p[1]), corners - int(p[0]))
	return true


## The triangles no group has.
static func _rest(groups: Array, index: PackedInt32Array) -> PackedInt32Array:
	var spans := []
	for g: Dictionary in groups:
		for p: Array in g["parts"]:
			spans.append([int(p[2]) * 3, int(p[2] + p[3]) * 3])
	spans.sort()
	var out := PackedInt32Array()
	var at := 0
	for one: Array in spans:
		out.append_array(index.slice(at, one[0]))
		at = one[1]
	out.append_array(index.slice(at))
	return out


## One more surface out of parts of another. With fur every part comes once as it is and then once for each step that is seen, inner ones first, as the console draws them: batch by batch.
## The places are moved here, along the normals at rest; bones turn both alike. The number of the step goes along as UV2.y below 0. second: a further picture, its places and brightness.
static func _add(to: ArrayMesh, arrays: Array, shapes: Array, parts: Array, fur: Dictionary, second: Dictionary) -> void:
	var steps: Array = [0.0] + fur.get("drawn", [])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	for kind in Mesh.ARRAY_INDEX:                        # all columns, whatever they hold, a whole number of entries for each corner
		if arrays[kind] != null:
			var wide: int = arrays[kind].size() / count
			out[kind] = arrays[kind].slice(0, 0)
			for p: Array in parts:
				var piece: Variant = arrays[kind].slice(int(p[0]) * wide, int(p[0] + p[1]) * wide)
				for k in steps.size():
					out[kind].append_array(piece)
	var moved := []
	for shape: Array in shapes:
		var one := shape.duplicate()
		for kind in shape.size():
			if shape[kind] != null:
				var wide: int = shape[kind].size() / count
				one[kind] = shape[kind].slice(0, 0)
				for p: Array in parts:
					for k in steps.size():
						one[kind].append_array(shape[kind].slice(int(p[0]) * wide, int(p[0] + p[1]) * wide))
		moved.append(one)
	var index := PackedInt32Array()
	var from: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var at := 0
	for p: Array in parts:
		var piece := from.slice(int(p[2]) * 3, int(p[2] + p[3]) * 3)
		for k in steps.size():
			for i in piece:
				index.append(i - int(p[0]) + at)
			at += int(p[1])
	out[Mesh.ARRAY_INDEX] = index
	if fur:
		var places: PackedVector3Array = out[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = out[Mesh.ARRAY_NORMAL]
		var marks: PackedVector2Array = out[Mesh.ARRAY_TEX_UV2] if out[Mesh.ARRAY_TEX_UV2] else PackedVector2Array()
		marks.resize(places.size())
		at = 0
		for p: Array in parts:
			for step: float in steps:
				for i in range(at, at + int(p[1])):
					places[i] += normals[i] * step * fur["thick"]
					marks[i].y = -step
				at += int(p[1])
		out[Mesh.ARRAY_VERTEX] = places
		out[Mesh.ARRAY_TEX_UV2] = marks
	if second:
		out[Mesh.ARRAY_TEX_UV2] = null                   # the shifts of the first picture are not for this one (code 30 against 32)
		if second.has("uv"):
			var own := PackedVector2Array()
			for i in range(0, second["uv"].size(), 2):
				own.append(Vector2(second["uv"][i], second["uv"][i + 1]))
			own.resize(out[Mesh.ARRAY_VERTEX].size())        # see _fits
			out[Mesh.ARRAY_TEX_UV] = own
		if second.has("dim"):
			var colours: PackedColorArray = out[Mesh.ARRAY_COLOR]
			for i in colours.size():
				colours[i] = Color(colours[i].r * second["dim"], colours[i].g * second["dim"], colours[i].b * second["dim"], colours[i].a)
			out[Mesh.ARRAY_COLOR] = colours
	to.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, moved)


## A material of this name that carries the numbers for the shader (Room.paint hands them on). with: the group, or the second picture of the group `of`, whose edge counts for both.
static func _noted(like: Material, name_: String, with: Dictionary, of := {}) -> Material:
	var m := like.duplicate() as Material
	m.resource_name = name_
	var numbers := {}
	if with.has("ball"):
		numbers["ball"] = int(with["ball"])
	var edge: Array = of.get("edge", with.get("edge", []))
	if with.has("held") or of.has("held"):
		numbers["held"] = true
	if with.has("lit") or of.has("lit"):
		numbers["lit"] = false
	if with.has("glass"):
		numbers["glass"] = Vector3(with["glass"][0], with["glass"][1], with["glass"][2])
	if edge:
		numbers["edge"] = Vector2(edge[0], edge[1])
	if with.has("fur"):
		var g: Array = with["fur"]["grow"]
		numbers["grow"] = Vector4(g[0], g[1], g[2], g[3])
		numbers["shake"] = float(with["fur"].get("shake", 0))
	m.set_meta("numbers", numbers)
	return m
