extends SceneTree
## The one switch of the fog (fog.gd). Off: no mesh and no source of particles is changed. On: in every room asked every surface has fog but those of nodes with mark 4, and so has every source without it. Without a window there are no particles, and only the meshes are looked at:  -s port/fog_check.gd

var _wrong := 0


## Five rooms, each opened with the switch off and on; last the case that the file of the clear parts is missing.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	if not FileAccess.file_exists(data.path_join("clear_air.json")):
		print("no clear_air.json: nothing to check")
		quit()
		return
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("clear_air.json")))
	var mods := Mods.new("", true)
	for id: String in ["18c", "dc", "129", "63", "a3"]:
		var before := _look(data, id, mods, false)
		var with := _look(data, id, mods, true)
		var clear: Array = all.get(id, []).map(func(n: float) -> String: return with.info["live"].get(str(int(n)), {}).get("name", ""))
		var rose := 0
		for n: String in with.has:
			if n not in clear and not with.has[n]:
				_say(id, "%s has no fog" % n)
			if n in clear and with.has[n] != before.has[n]:
				_say(id, "%s was changed" % n)
			rose += int(with.has[n] and not before.has[n])
		if before.sources.values().has(true):
			_say(id, "particles have fog without the switch")
		for n: int in with.sources:
			if with.sources[n] == bool(with.marks[n] & PortFog.CLEAR):
				_say(id, "source %d" % n)
		print("%s: %d things have fog only with the switch, %d of %d sources" % [id, rose, with.sources.values().count(true), with.sources.size()])
	PortFog._clear = null                                    # and without the file nothing at all
	PortFog.on = true
	if PortFog.over_all(data.path_join("nowhere")):
		_say("switch", "there is fog without the file")
	print("fog_check: %d WRONG" % _wrong)
	quit(int(_wrong > 0))


## A room opened with the switch off or on: {info, has: name -> has it fog, sources: node -> the same, marks: node -> mark}.
func _look(data: String, id: String, mods: Mods, on: bool) -> Dictionary:
	PortFog.on = on
	var room := Room.open(data, id, mods)
	var out := {"info": room.info, "has": {}, "sources": {}, "marks": {}}
	for o: MeshInstance3D in room.objects.find_children("*", "MeshInstance3D", true, false):
		for s in o.mesh.get_surface_count():
			var m := o.get_surface_override_material(s) as ShaderMaterial
			if m:
				out.has[String(o.name)] = out.has.get(String(o.name), true) and m.get_shader_parameter("foggy") != false
	var p := PortParticles.open(data, id, mods)
	if p:
		for t in p.stores:
			out.marks[int(t.row["node"])] = int(t.row["marks"])
			for m in t.paints:
				out.sources[int(t.row["node"])] = m.get_shader_parameter("foggy") == true
		p.free()
	room.free()
	return out


## One thing that is wrong.
func _say(id: String, what: String) -> void:
	_wrong += 1
	print("WRONG  %s: %s" % [id, what])
