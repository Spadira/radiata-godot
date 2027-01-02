class_name PortFog
extends RefCounted
## The fog of a room on everything that stands in it, as in the original: also on what its light does not count for (lava, lamps, windows, walls of caves), and on fire, sparks, smoke and bubbles.
## Only nodes with mark 4 stay clear (Scene_SetEachDrawn 00238eb0, Particles_SetFog 00200380). Which meshes have it: data/clear_air.json of tools/export_clear_air.py.
## Particles carry the mark with them (particles.gd). On for everybody. Off (RADIATA_FOG=0 in the environment, for comparing): such surfaces and all particles have no fog, as the models say it ("nofog" in the names of their materials).

const CLEAR := 4                   # mark of a node, a source of particles too: the fog leaves it alone

static var on := OS.get_environment("RADIATA_FOG") != "0"      # 0: without it, for tests that compare
static var _source := ""
static var _clear: Variant = null  # the file, once read; by the main thread, before stock.gd lets others ask


## Does the fog lie on everything? Only with the file there, and not switched off; whoever lays fog on something asks here, so that nobody gets half of it.
static func over_all(data: String) -> bool:
	if not on:
		return false
	if _clear == null or data != _source:
		var path := data.path_join("clear_air.json")
		var table: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
		_clear = table if table is Dictionary else {}
		_source = data
	return not _clear.is_empty()


## A room that has its materials: fog on all its meshes but the clear ones.
static func on_room(room: Room, data: String, id: String) -> void:
	if over_all(data):
		var names := []
		for n: float in _clear.get(id, []):
			names.append(room.info["live"].get(str(int(n)), {}).get("name", ""))
		_lay(room.objects, names)


## The body of a figure that has its materials. Its meshes are called after their node, with " mesh" behind it.
static func on_body(body: Node, data: String, file: String) -> void:
	if over_all(data):
		_lay(body, _clear["figures"].get(file, []).map(func(n: String) -> String: return n + " mesh"))


## Fog on every surface under root whose mesh is not one of these. A material that clear meshes use too is copied, once for all others.
static func _lay(root: Node, clear: Array) -> void:
	var foggy := {}
	for o: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if String(o.name) in clear:
			continue
		for s in o.mesh.get_surface_count():
			var m := o.get_surface_override_material(s) as ShaderMaterial
			if m and m.get_shader_parameter("foggy") == false:
				if not foggy.has(m):
					foggy[m] = m.duplicate()
					foggy[m].set_shader_parameter("foggy", true)
				o.set_surface_override_material(s, foggy[m])
