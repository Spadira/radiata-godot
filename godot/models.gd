extends RefCounted
## Puts changed and new meshes of a mod into a figure or a room (docs/modding.md). The mod's file has only those; tools/blender_mod.py writes it.
## A mesh with the name of one that is there takes its place, everything else is added to what it hangs on.


## -> [root, names that count, names to take away], or [] when the file cannot be read
static func read(path: String) -> Array:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		Mods.wrong(path, "%s cannot be read" % path)
		return []
	var root := doc.generate_scene(state)
	if not root:
		Mods.wrong(path, "%s cannot be instantiated" % path)
		return []
	var says: Dictionary = {}
	var scenes: Array = state.json.get("scenes", [])
	if scenes:
		says = scenes[0].get("extras", {})
	var only := []
	for n: String in says.get("radiata_only", []):
		only.append(n.validate_node_name())
	var meshes := []
	for o: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not says.has("radiata_only") or String(o.name) in only:
			meshes.append(o)
			_complete(o)
			var bones := o.get_node_or_null(o.skeleton) as Skeleton3D
			if o.skin and bones:                      # the bones by name: the figure counts them differently
				for i in o.skin.get_bind_count():
					if not o.skin.get_bind_name(i):
						o.skin.set_bind_name(i, bones.get_bone_name(o.skin.get_bind_bone(i)))
	return [root, meshes, says.get("radiata_hide", [])]


## What the game's shader needs and other programs leave out: a colour per corner (half grey = the picture as it is) and a material with a name.
static func _complete(o: MeshInstance3D) -> void:
	var old := o.mesh as ArrayMesh
	var lacks := false
	for s in old.get_surface_count():
		lacks = lacks or not old.surface_get_format(s) & Mesh.ARRAY_FORMAT_COLOR
	if lacks:
		var m := ArrayMesh.new()
		m.blend_shape_mode = old.blend_shape_mode
		for i in old.get_blend_shape_count():
			m.add_blend_shape(old.get_blend_shape_name(i))
		for s in old.get_surface_count():
			var a := old.surface_get_arrays(s)
			if a[Mesh.ARRAY_COLOR] == null:
				var c := PackedColorArray()
				c.resize(a[Mesh.ARRAY_VERTEX].size())
				c.fill(Color(128 / 255.0, 128 / 255.0, 128 / 255.0))
				a[Mesh.ARRAY_COLOR] = c
			m.add_surface_from_arrays(old.surface_get_primitive_type(s), a, old.surface_get_blend_shape_arrays(s), {}, old.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
			m.surface_set_material(s, old.surface_get_material(s))
		o.mesh = m
	for s in o.mesh.get_surface_count():
		if not o.mesh.surface_get_material(s):
			var plain := StandardMaterial3D.new()
			plain.resource_name = "plain"
			o.mesh.surface_set_material(s, plain)


## Puts them into a room; how many things changed.
static func into_room(objects: Node3D, path: String) -> int:
	var all := read(path)
	if not all:
		return 0
	for o: MeshInstance3D in all[1]:
		var there := objects.get_node_or_null(NodePath(String(o.name))) as MeshInstance3D
		if not there:
			there = MeshInstance3D.new()
			there.name = o.name
			objects.add_child(there)
		there.mesh = o.mesh
		there.transform = _from(all[0], o)
	var gone := _away(objects, all[2], path)
	all[0].free()
	return all[1].size() + gone


## -> [how many changed, the new meshes]
static func into_person(body: Node3D, path: String) -> Array:
	var all := read(path)
	if not all:
		return [0, []]
	var skeletons := body.find_children("*", "Skeleton3D", true, false)
	var new := []
	var applied := 0
	for o: MeshInstance3D in all[1]:
		var there := body.find_child(String(o.name), true, false) as MeshInstance3D
		if not there:
			there = MeshInstance3D.new()
			there.name = o.name
			new.append(there)
		if o.skin:
			var home := _home(skeletons, o.skin)
			if not home:
				Mods.wrong(path, "%s in %s hangs on bones this figure does not have" % [o.name, path])
				if there in new:
					new.erase(there)
					there.free()
				continue
			_under(there, home)
			there.transform = Transform3D.IDENTITY
			there.skeleton = NodePath("..")
		else:
			_hang(there, o, all[0], body, skeletons)
		if there.mesh and there.mesh.get_blend_shape_count() and not there.has_meta("faces"):
			there.set_meta("faces", range(there.mesh.get_blend_shape_count()).map(func(k: int) -> StringName: return there.mesh.get_blend_shape_name(k)))
		there.mesh = o.mesh
		there.skin = o.skin
		applied += 1
	var gone := _away(body, all[2], path)
	all[0].free()
	return [applied + gone, new]


## Empties the meshes of these names; how many there were.
static func _away(under: Node, names: Array, path: String) -> int:
	var n := 0
	for k: String in names:
		var o := under.find_child(k.validate_node_name(), true, false) as MeshInstance3D
		if o:
			o.mesh = ArrayMesh.new()                  # the game shows and hides it by itself, so it stays, empty
			n += 1
		else:
			push_warning("Mod: %s takes away '%s', which is not there" % [path, k])
	return n


## Its place seen from the root of its file.
static func _from(root: Node, o: Node3D) -> Transform3D:
	var t := o.transform
	var up := o.get_parent()
	while up and up != root:
		if up is Node3D:
			t = up.transform * t
		up = up.get_parent()
	return t


## Hangs it somewhere else, without moving it back.
static func _under(o: Node, parent: Node) -> void:
	if o.get_parent() == parent:
		return
	if o.get_parent():
		o.get_parent().remove_child(o)
	parent.add_child(o)


## The skeleton that has the bones of a skin. Bones it lacks are put on its first one: a mesh lists all bones of the file it comes from, also those it does not use.
static func _home(skeletons: Array[Node], skin: Skin) -> Skeleton3D:
	var best: Skeleton3D = null
	var most := 0
	for s: Skeleton3D in skeletons:
		var n := 0
		for i in skin.get_bind_count():
			n += int(s.find_bone(skin.get_bind_name(i)) >= 0)
		if n > most:
			most = n
			best = s
	if best:
		for i in skin.get_bind_count():
			if best.find_bone(skin.get_bind_name(i)) < 0:
				skin.set_bind_name(i, best.get_bone_name(0))
	return best


## Hangs a mesh on what it hangs on in the mod's file: a bone, a plain node, or the nearest one above that the figure has too.
static func _hang(there: MeshInstance3D, o: Node3D, root: Node, body: Node3D, skeletons: Array[Node]) -> void:
	var at := o.transform
	var up := o.get_parent()
	while up and up != root:
		var n: String = up.bone_name if up is BoneAttachment3D else String(up.name)
		for s: Skeleton3D in skeletons:
			if s.find_bone(n) >= 0:
				var hook: BoneAttachment3D = null
				var now := there.get_parent() as BoneAttachment3D
				if now and now.bone_name == n:
					hook = now
				else:
					hook = BoneAttachment3D.new()
					s.add_child(hook)
					hook.bone_name = n
				_under(there, hook)
				there.transform = at
				return
		var plain := body.find_child(n, true, false) as Node3D
		if plain and not up is Skeleton3D:
			_under(there, plain)
			there.transform = at
			return
		if up is BoneAttachment3D:
			var s := up.get_parent() as Skeleton3D
			at = s.get_bone_global_pose(s.find_bone(n)) * at
		elif up is Node3D:
			at = up.transform * at
		up = up.get_parent()
	push_warning("Mod: %s hangs on no bone, so it stays where the figure stands" % o.name)
	_under(there, body)
	there.transform = at
