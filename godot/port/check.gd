extends SceneTree
## Walks like a recording of the real game and says how far off it is:  godot --headless --path godot -s port/check.gd -- FILE.json
## FILE: room, figure, first, last (pictures), start [x y z heading], input [[picture, way on the pad in degrees (0 up, 90 right), push]], jack [[x y z heading]], eye, target, half, nodes (12 numbers each) per picture

## One recording after the other.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	for file in OS.get_cmdline_user_args():
		_one(data, JSON.parse_string(FileAccess.get_file_as_string(file)))
	quit()


## Gives Jack the recorded stick in each picture and compares place, height, heading, camera and bones.
## WALK_ALL=N in the environment prints the first N pictures one by one.
func _one(data: String, r: Dictionary) -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))
	var jack := PortJack.new()
	jack.moves = PortMoves.open(data, r["figure"])
	var ground := PortGround.open(info)
	var rails := PortRails.open(info)
	var s: Array = r["start"]
	jack.enter(ground, Vector3(s[0], s[1], s[2]), s[3])
	jack.moves.time = r.get("stood", 50.0)               # how long he had been standing is not in the recording
	rails.follow(jack.at, 0)
	var names: Array = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("persons/%s/person.json" % r["figure"])))["nodes"]
	var bones := []
	for i in names.size():
		if names[i].begins_with("Bip01"):
			bones.append(i)
	var worst := {}
	var sums := {}
	var used := 0
	var took := 0
	var all := int(OS.get_environment("WALK_ALL")) if OS.has_environment("WALK_ALL") else 0
	for k in int(r["last"]) - int(r["first"]) + 1:
		var way := 0.0
		var push := 0.0
		for i: Array in r["input"]:
			if int(i[0]) <= k + int(r["first"]):
				way = deg_to_rad(i[1])
				push = i[2]
		var t0 := Time.get_ticks_usec()
		rails.follow(jack.at, ground.camera)
		var look := rails.target - rails.eye
		jack.step(atan2(look.x, look.z) + way, push)
		jack.moves.pose()
		var m := jack.moves.matrices(jack.at, jack.heading)
		took += Time.get_ticks_usec() - t0
		var real: Array = r["jack"][k]
		var e: Array = r["eye"][k]
		var g: Array = r["target"][k]
		var off := {place = Vector2(jack.at.x - real[0], jack.at.z - real[2]).length(), height = absf(jack.at.y - real[1]), heading = absf(rad_to_deg(wrapf(jack.heading - real[3], -PI, PI))),
				eye = rails.eye.distance_to(Vector3(e[0], e[1], e[2])), target = rails.target.distance_to(Vector3(g[0], g[1], g[2])), view = absf(rad_to_deg(2 * atan(r["half"][k][0])) - rails.view * 4 / 3)}
		var far := 0.0
		var which := ""
		var flat := PackedFloat32Array(r["nodes"][k])
		for i: int in bones:
			var there := Person.matrix(flat, i * 12)
			var d := (m[i].origin - m[0].origin).distance_to(there.origin - Person.matrix(flat, 0).origin) * 100
			if d > far:
				far = d
				which = names[i]
		off["bones"] = far
		for n: String in off:
			sums[n] = sums.get(n, 0.0) + off[n]
			if off[n] > worst.get(n, [-1.0])[0]:
				worst[n] = [off[n], k + int(r["first"]), which if n == "bones" else ""]
		if k < all:
			print(k + int(r["first"]), " move ", jack.moves.now, " time ", snappedf(jack.moves.time, 0.01), " at ", jack.at.snappedf(0.1), " real ", Vector3(real[0], real[1], real[2]).snappedf(0.1), " heading ", snappedf(rad_to_deg(jack.heading), 0.1), " real ", snappedf(rad_to_deg(real[3]), 0.1), " bones ", snappedf(far, 0.01), " ", which, " eye ", snappedf(off["eye"], 0.1))
		used += 1
	if not used:
		push_error("Walk recording has no pictures")
		return
	print("room %s, %d pictures, %.2f ms each. Off by (cm, degrees), on average and at worst [picture]:" % [r["room"], used, took / 1000.0 / used])
	for n: String in sums:
		worst[n][0] = snappedf(worst[n][0], 0.01)
		print("  %-8s %8.3f   %s" % [n, sums[n] / used, worst[n]])
