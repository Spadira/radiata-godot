extends SceneTree
## Parts of rooms with a switch: hidden from the start (data/switched.json), shown by their own movement or by a script, whichever came last (Model_SetOpacity, MeshBase_Update);
## and parts of figures that are hidden from the start. Headless.
## godot --headless -s port/switched_check.gd

## Every part of the list, room by room, then the figures. One that its own movement has begun to change already is only asked whether what one sees is what the movement says.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var rooms: Dictionary = PortKnown.json(data.path_join("switched.json")).duplicate()
	var figures: Dictionary = rooms.get("figures", {})
	rooms.erase("figures")
	var wrong := 0
	var parts := 0
	var turned := 0
	for id: String in rooms:
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % id)))
		var motion := PortMotion.open(data.path_join("rooms").path_join(id), info, 0)
		for k: String in rooms[id]:
			var n := int(k)
			parts += 1
			var p: PortMotion.Part = motion.parts.get(n)
			var tracks: Array = p.tracks.filter(func(x: Array) -> bool: return x[0] == "opacity") if p else []
			if p and tracks and (str(motion._names[n]).begins_with("WLD_") or not p.by_order):
				var is_now := motion.colour(n).w > 0             # these have begun to move already
				if is_now != (p.shown >= 0.5 and p.colour.w > 0):
					wrong += 1
					print("WRONG %s %d: seen %s at %f" % [id, n, is_now, p.shown])
				continue
			if motion.colour(n).w != 0:
				wrong += 1
				print("WRONG %s %d %s is to be seen at first" % [id, n, motion._names[n]])
			motion.show_node(n, 0.6)
			if motion.colour(n).w <= 0 and not (p and p.colour.w == 0):
				wrong += 1
				print("WRONG %s %d: a script cannot show it" % [id, n])
			motion.show_node(n, 0.4)
			if motion.colour(n).w != 0:
				wrong += 1
				print("WRONG %s %d: a script cannot hide it" % [id, n])
			if tracks and tracks[0][2].times.size() > 1:
				motion._set_values(p, tracks[0][2].times[1])
				turned += int(p.shown >= 0.5)
	for file: String in figures:
		var figure := Person.open(data, file, Mods.new("", true))
		var own := PortParts.open(data, file, figure)
		for n: String in figures[file]:
			if not own or own.tone(figure.info["nodes"].find(n))[0] != 0:
				wrong += 1
				print("WRONG figure %s: %s is to be seen at first" % [file, n])
		if figure:
			figure.free()
	print("%d rooms, %d parts, %d shown by their own movement; %d figures" % [rooms.size(), parts, turned, figures.size()])
	print(preload("res://port/verdict.gd").line("switched_check", parts, wrong, "parts"))
	quit(int(wrong > 0 or parts == 0))
