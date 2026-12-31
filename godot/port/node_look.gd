class_name PortNodeLook
extends RefCounted
## How everything below a node looks, noted once and put back later: what shows, places, materials, bones, shapes of faces and the notes (meta) that room.gd leaves
## on what it colours. For figures that are used again (mark_store.gd).

var _all: Array = []               # [node, property -> value, name -> note, surface -> material, poses of its bones] each
var _paints: Array = []            # [material, its shader, name of a number -> its value] of those that were a node's own already then: what changes them later writes into the same one


## As it is now.
static func of(root: Node) -> PortNodeLook:
	var l := PortNodeLook.new()
	for n: Node in [root] + root.find_children("*", "", true, false):
		var values := {}
		var on := []
		var bones := []
		if n is Node3D:
			for p: StringName in [&"top_level", &"transform", &"visible"]:
				values[p] = n.get(p)
		if n is GeometryInstance3D:
			for p: StringName in [&"material_override", &"layers", &"sorting_offset", &"transparency", &"cast_shadow"]:
				values[p] = n.get(p)
		if n is MeshInstance3D and n.mesh:
			for s in n.mesh.get_surface_count():
				on.append(n.get_surface_override_material(s))
			for s in n.get_blend_shape_count():
				values["blend_shapes/" + n.mesh.get_blend_shape_name(s)] = n.get_blend_shape_value(s)
		if n is Skeleton3D:
			for b in n.get_bone_count():
				bones.append(n.get_bone_pose(b))
		var notes := {}
		for k: StringName in n.get_meta_list():
			notes[k] = n.get_meta(k)
		l._all.append([n, values, notes, on, bones])
		for how: Material in on if n.has_meta("own") else []:
			if how is ShaderMaterial and how.shader:
				var numbers := {}
				for u: Dictionary in how.shader.get_shader_uniform_list():
					numbers[u.name] = how.get_shader_parameter(u.name)
				l._paints.append([how, how.shader, numbers])
	return l


## And so again.
func put_back() -> void:
	for p: Array in _paints:
		p[0].shader = p[1]
		for k: StringName in p[2]:
			var now: Variant = p[0].get_shader_parameter(k)
			if typeof(now) != typeof(p[2][k]) or now != p[2][k]:      # the shader's own list of places is packed, one that was set need not be: those two cannot be compared
				p[0].set_shader_parameter(k, p[2][k])
	for a: Array in _all:
		var n: Node = a[0]
		for p: StringName in a[1]:
			n.set(p, a[1][p])
		for k: StringName in n.get_meta_list():
			if not a[2].has(k):
				n.remove_meta(k)
		for k: StringName in a[2]:
			n.set_meta(k, a[2][k])
		for s in a[3].size():
			n.set_surface_override_material(s, a[3][s])
		for b in a[4].size():
			n.set_bone_pose(b, a[4][b])
