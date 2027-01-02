extends SceneTree
## The lamps for the shadows of figures against saved moments of the real game: godot --headless -s port/shadow_check.gd -- MOMENTS.json
## [{room, clock, bodies: [{flat, bits, hidden, place, rows: [[x, y, z, stands there, plane (4), darkness], ..]}]}]


## Every body of every moment: as many lamps, the first from the same place, as dark, on the same plane? Prints the sums.
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if not args or not FileAccess.file_exists(args[0]):
		printerr("Pass the saved shadow moments JSON after --")
		quit(2)
		return
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var s := PortShadows.new()
	s.open(data)
	var n := {bodies = 0, as_many = 0, lamps = 0, same_way = 0, as_dark = 0, plane = 0}
	for m: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(args[0])):
		var folder := data.path_join("rooms/%s" % m.get("room", ""))
		if not m.get("bodies") or not FileAccess.file_exists(folder.path_join("walk.json")):
			continue
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("walk.json")))
		var ground := PortGround.open(info)
		s.enter(m["room"], ground, PortMotion.open(folder, info, int(m["clock"])))
		var off := []
		for b: Dictionary in m["bodies"]:
			if b["hidden"] or not b["rows"]:
				continue
			n.bodies += 1
			var at := Vector3(b["place"][0], b["place"][1], b["place"][2])
			var mine := s.lamps_for(at, int(b["bits"]))
			var rows: Array = b["rows"]
			n.as_many += int(mine.size() == rows.size() or b["flat"] and mine.size() > 0)
			if not mine:
				off.append("none here, there %s" % [rows])
				continue
			var real: Array = rows[0]
			var point := Vector3(real[0], real[1], real[2])
			n.lamps += 1
			var same: bool = mine[0][0].distance_to(point) < (20.0 if mine[0][1] else 0.02)
			n.same_way += int(same)
			var dark: bool = absf(mine[0][2] - real[8]) < 0.02
			n.as_dark += int(dark)
			if not b["flat"]:
				var way: Vector3 = (at - mine[0][0]).normalized() if mine[0][1] else mine[0][0]
				n.plane += int(absf(s._under(at, way, b.get("feet", at.y), b.get("rise", 0.0), mine[0][0] if mine[0][1] else Vector3.INF).w - real[7]) < 5)
			if not same or not dark:
				off.append("%s %.3f here, there %s %.3f" % [mine[0][0], mine[0][2], point, real[8]])
		if off:
			print(m["room"], " ", int(m["clock"]) % PortState.DAY / 216000, ":00 ", off.slice(0, 2))
	print(n)
	OS.kill(OS.get_process_id())
