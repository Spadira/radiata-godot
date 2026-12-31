extends SceneTree
## Kicks everything that can be kicked in every nth room and counts what then moves; also counts what moves by itself.
## godot --headless -s port/kick_check.gd -- NTH [FIRST]        or: -- room=1


## Every NTH room: what moves by itself, then a kick at every place with an event of its own. Stops by itself after 48 s.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var args := OS.get_cmdline_user_args()
	var state := PortState.new()
	var people := PortPeople.new()
	people.show_figures = false
	var jack := PortActor.new()
	jack.id = 1
	jack.shown = true
	jack.moves = PortMoves.open(data, "1083")
	people.leader = jack
	people.open(data, null, state)
	var rooms := Array(DirAccess.get_directories_at(data.path_join("rooms")))
	var only := args[0].begins_with("room=")
	if only:
		rooms = [args[0].substr(5)]
	var moved := 0
	var not_met := []
	var still := []
	var alive := 0
	var alive_rooms := 0
	var seen := 0
	var slowest := 0
	var began := Time.get_ticks_msec()
	for k in range(int(args[1]) if args.size() > 1 else 0, rooms.size(), 1 if only else int(args[0])):
		if Time.get_ticks_msec() - began > 48000:
			print("time is up at room ", rooms[k])
			break
		var file := data.path_join("rooms/%s/walk.json" % rooms[k])
		if not FileAccess.file_exists(file):
			continue
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
		var ground := PortGround.open(info)
		state.flags.fill(0)
		state.clock = 12 * PortState.HOUR
		var motion := PortMotion.open(data.path_join("rooms").path_join(rooms[k]), info, state.clock)
		people.motion = motion
		var areas := {}
		for p: Dictionary in ground.pieces:
			for i in p.tri.size():
				var t: PackedFloat32Array = p.tri[i]
				var middle := Vector3(t[0] + t[3] + t[6], t[1] + t[4] + t[7], t[2] + t[5] + t[8]) / 3
				ground.under(middle)
				for s in 3:
					var n := ground.event >> 8 * s & 255
					if n:
						areas.get_or_add(n, []).append(middle)
		people.enter(rooms[k].hex_to_int(), ground, info)
		seen += 1
		var poses := {}
		for i in motion.parts:
			poses[i] = [motion.parts[i].turn, motion.parts[i].place]
		for i in 40:
			var t := Time.get_ticks_usec()
			motion.step(state.clock)
			slowest = maxi(slowest, Time.get_ticks_usec() - t)
		var go := 0
		for i in motion.parts:
			if poses[i][0] != motion.parts[i].turn or poses[i][1] != motion.parts[i].place:
				go += 1
		alive += go
		alive_rooms += int(go > 0)
		for n: int in areas:
			if n < 202:
				continue
			var hit := false
			var met := false
			for middle: Vector3 in areas[n].slice(0, 4):
				for turn in 8:
					jack.heading = turn * TAU / 8
					jack.enter(ground, middle - Vector3(sin(jack.heading), 0, cos(jack.heading)) * 55, jack.heading)
					ground.under(jack.at)
					if ground.event & 0xffffff and _has(ground.event, n):
						continue
					met = true
					var before := motion.orders.size()
					state.flags[0] = 0                             # the start script of the room was not waited for
					people.foot = true
					people.floor_events()
					people.scripts.step()
					people.foot = false
					if motion.orders.size() > before or people.flash > 0 and motion.orders.size() > 0:
						hit = true
						if only:
							print("%d: kick=%.0f,%.0f,%.0f,%d" % [n, jack.at.x, jack.at.y, jack.at.z, turn * 45])
						break
				if hit:
					break
			motion.orders.clear()
			people.scripts.runs.clear()
			if hit:
				moved += 1
			elif met:
				still.append("%s:%d" % [rooms[k], n])
			else:
				not_met.append("%s:%d" % [rooms[k], n])
	print("%d rooms: %d things moved when kicked, %d stayed %s, %d could not be stood in front of %s" % [seen, moved, still.size(), still.slice(0, 14), not_met.size(), not_met.slice(0, 8)])
	print("%d parts move by themselves in %d rooms, slowest %.2f ms" % [alive, alive_rooms, slowest / 1000.0])
	quit()


## Is this number among the three events of a piece of floor?
func _has(events: int, n: int) -> bool:
	for s in 3:
		if events >> 8 * s & 255 == n:
			return true
	return false
