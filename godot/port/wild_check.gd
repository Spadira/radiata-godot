extends SceneTree
## Wild creatures against saved moments of the real game: godot --headless -s port/wild_check.gd -- MOMENTS.json [rounds] [LEAST]
## With world_real.json, 42 moments with 223 creatures (recordings are not in the repository): -- world_real.json 300 214. 214 of the creatures are there and shown, or hidden, as in the game;
## fewer than LEAST = 1 WRONG. The other files of that kind were made for one thing only and give other numbers.
## [{room, clock, flags: those that are on, vars, leader: [x, y, z, ..], wild: [[number and copy, shown, [x, y, z, ..], movement], ..]}]
## Who is there and shown, how far from where they stood; then so many rounds of life: does anybody hang, how far do they stray, what does a round cost.


## Every moment. WHY in the environment prints the scripts that run when somebody is missing.
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var rounds := int(args[1]) if args.size() > 1 else 600
	var total := {both = 0, only_real = 0, only_here = 0, close = 0, middle = 0, far = 0}
	var worst := 0.0
	for m: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(args[0])):
		if not FileAccess.file_exists(data.path_join("rooms/%s/walk.json" % m["room"])):
			continue
		var field := PortField.new()
		field.data = data
		var state := field.state
		var people := field.people
		people.show_figures = false
		field.jack.moves = PortMoves.open(data, "1083")
		people.leader = field.jack
		people.open(data, null, state)
		state.flags.fill(0)
		for f: float in m["flags"]:
			state.flags[int(f)] = 1
		for i in 256:
			state.vars[i] = int(m["vars"][i])
		state.clock = int(m["clock"])
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % m["room"])))
		var ground := PortGround.open(info)
		people.motion = PortMotion.open(data.path_join("rooms/%s" % m["room"]), info, state.clock)
		field.jack.enter(ground, Vector3(m["leader"][0], m["leader"][1], m["leader"][2]), atan2(-m["leader"][3], m["leader"][4]))
		state.flags[0x63] = 0
		var t0 := Time.get_ticks_msec()
		people.enter(m["room"].hex_to_int(), ground, info)
		var enters := Time.get_ticks_msec() - t0
		for i in 5:
			people.step()
		var here := {}
		for one: PortPeople.One in people.ones.values():
			if one.id & 0xffff > 1000 and one.id & 0xffff < 2000 and one.actor:
				here[one.id] = one
		var homes := {}
		var lines := []
		for w: Array in m["wild"]:
			var id := int(w[0])
			if not here.has(id) or here[id].actor.shown != w[1]:
				total.only_real += 1
				lines.append("  only there: %d#%d shown %s%s" % [id & 0xffff, id >> 16, w[1], "" if not here.has(id) else ", hidden here" if w[1] else ", shown here"])
				if OS.has_environment("WHY"):
					lines.append("     runs: %s" % [people.scripts.runs.map(func(r: PortScripts.Run) -> Array: return [r.kind, r.number, r.who & 0xffff, r.pc, r.waits])])
				continue
			total.both += 1
			if w[1]:
				var a: PortActor = here[id].actor
				homes[id] = a.at
				var d := Vector2(a.at.x - w[2][0], a.at.z - w[2][2]).length()
				total["close" if d < 100 else "middle" if d < 1000 else "far"] += 1
				lines.append("  %d#%d %d cm from where it was, movement %d there %d%s" % [id & 0xffff, id >> 16, d, a.moves.now, int(w[3]) & 0xffff, "" if d < 1000 else ", %s there %s" % [Vector3i(a.at), w[2].slice(0, 3)]])
		for id: int in here:
			if not m["wild"].any(func(w: Array) -> bool: return int(w[0]) == id):
				total.only_here += 1
				lines.append("  only here: %d#%d" % [id & 0xffff, id >> 16])
		t0 = Time.get_ticks_usec()
		var strays := {}
		var begun := -1
		for i in rounds:
			state.step()
			people.step()
			if people.days.fighting:
				begun = i
				break
			for id: int in homes:
				var one: PortPeople.One = people.ones.get(id)
				if one and one.actor:
					strays[id] = maxf(strays.get(id, 0.0), one.actor.at.distance_to(homes[id]))
		var cost := (Time.get_ticks_usec() - t0) / 1000.0 / (begun + 1 if begun >= 0 else rounds)
		worst = maxf(worst, cost)
		print("room %s %s, %d there, %d here, %d ms to enter, %.2f ms a round%s" % [m["room"], state.hour_text(), m["wild"].size(), here.size(), enters, cost, ", a fight after %d rounds" % begun if begun >= 0 else ""])
		for l: String in lines:
			print(l)
		print("  strayed: ", ", ".join(strays.keys().map(func(id: int) -> String: return "%d#%d %d" % [id & 0xffff, id >> 16, strays[id]])))
		if people.scripts.unknown:
			print("  not moved over: ", people.scripts.unknown)
		field.free()
	print(total, ", at most %.2f ms a round" % worst)
	if args.size() > 2:
		print("wild_check: %d WRONG" % int(total.both < int(args[2])))
	OS.kill(OS.get_process_id())
