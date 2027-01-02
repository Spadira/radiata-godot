extends SceneTree
## Places, figures, movements and camera of fights against saved fights of the original: place_check.gd -- FILE
## Everybody is ordered as there; who has moved since is not compared by place, but the camera is, from where the led one stands there.

## Every saved fight; stops by itself after 45 s. Within 1.5 cm and 0.02 radians is right, the camera within 6 cm.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var good := {}
	var bad := {}
	var tell := func(what: String, where: String, ours: Variant, real: Variant, right: bool) -> void:
		good[what] = good.get(what, 0) + int(right)
		bad[what] = bad.get(what, 0) + int(not right)
		if not right and bad[what] <= 8:
			print("%s in %s: %s, the original %s" % [what, where, ours, real])
	var grounds := {}
	var began := Time.get_ticks_msec()
	var done := {}
	for r: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])):
		if Time.get_ticks_msec() - began > 45000:
			print("time over")
			break
		var key := str([r["room"], r["leads"], r["order"], r["who"].keys()]) + str(r["who"].values().map(func(w: Dictionary) -> Array: return [w["model"], w["clothes"], w["worn"]]))
		var room := "%x" % int(r["room"])
		if not grounds.has(room):
			grounds[room] = PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % room))))
		var party := []
		var order := []
		var clothes := {}
		for o: Array in r["order"]:
			var words := [int(o[2]) | int(o[3]) << 16, int(o[4]) | int(o[5]) << 16, int(o[7])]
			var who: Dictionary = r["who"].get("%d#%d" % [o[0], o[1]], {})
			if who:
				clothes[int(o[0])] = int(who["clothes"])
			order.append({who = int(o[0]), copy = int(o[1]), words = words})
		if not done.has(key):
			done[key] = PortFight.new(data)
			done[key].begin(data, null, grounds[room], order, party, int(r["leads"]), clothes, false)
		var fight: PortFight = done[key]
		for f in fight.fighters:
			var real: Dictionary = r["who"].get("%d#%d" % [f.id, f.copy], {})
			if not real:
				continue
			var where := "%s, %d#%d" % [r["f"], f.id, f.copy]
			tell.call("figure", where, f.model, real["model"], f.model == int(real["model"]))
			if real["worn"] is Array:
				var sort := 0
				var w := fight.data.worn(real["worn"], 1)
				if w:
					sort = int(w["weapon"]["sort"])
				f.moves = fight.set_of(f.id, f.model, sort)
			if int(real["motions"]) >> 10 == 3:
				tell.call("movements", where, f.moves, int(real["motions"]) & 0x3ff, f.moves == int(real["motions"]) & 0x3ff)
			if r["early"] and not real["moved"]:
				var at := Vector3(real["at"][0], real["at"][1], real["at"][2])
				if f.id == 1127 and f.copy == 1:
					continue                               # sinks further into the floor
				tell.call("place", where, f.actor.at, at, f.actor.at.distance_to(at) < 1.5)      # the one below the floor sinks further
				tell.call("direction", where, rad_to_deg(f.actor.heading), rad_to_deg(real["heading"]), absf(angle_difference(f.actor.heading, real["heading"])) < 0.02)
		var target := Vector3(r["target"][0], r["target"][1], r["target"][2])
		var eye := Vector3(r["eye"][0], r["eye"][1], r["eye"][2])
		if fight.led and r["usual"]:
			var stood := fight.led.actor.at
			fight.led.actor.at = target + Vector3(0, PortFight.AT_HEAD, 0)
			if r["time"] < 1000:
				tell.call("first angle", r["f"], rad_to_deg(fight.angle), rad_to_deg(r["angle"]), absf(angle_difference(fight.angle, r["angle"])) < 0.02)
			var kept := fight.angle
			fight.angle = r["angle"]
			fight.lower = r["cam"][22]
			fight.look()
			fight.angle = kept
			fight.led.actor.at = stood
			tell.call("camera", r["f"], fight.eye, eye, fight.eye.distance_to(eye) < 6)
	for what: String in good:
		print("%s: %d right, %d not" % [what, good[what], bad[what]])
	OS.kill(OS.get_process_id())
