extends SceneTree
## Walks like a recording of the real game (see check.gd) and lists the steps that would be heard:  godot --headless --path godot -s port/step_check.gd -- FILE.json
## One line each: picture, number of the sound, loudness left and right.

## Every recording: the recorded stick, and each step as it is heard.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	for file in OS.get_cmdline_user_args():
		var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))
		var jack := PortJack.new()
		jack.moves = PortMoves.open(data, r["figure"])
		var ground := PortGround.open(info)
		var rails := PortRails.open(info)
		var sound := PortSound.new()
		root.add_child(sound)
		print(sound.open(data, null))
		sound.room = str(r["room"]).hex_to_int()
		var steps := PortSteps.new()
		steps.sound = sound
		var shoes: Array = PortBodies.open(data).shapes[1]["feet"]
		print("shoes ", shoes)
		var s: Array = r["start"]
		jack.enter(ground, Vector3(s[0], s[1], s[2]), s[3])
		jack.moves.time = r.get("stood", 50.0)
		rails.follow(jack.at, 0)
		var before := 0
		var took := 0
		for k in int(r["last"]) - int(r["first"]) + 1:
			var way := 0.0
			var push := 0.0
			for i: Array in r["input"]:
				if int(i[0]) <= k + int(r["first"]):
					way = deg_to_rad(i[1])
					push = i[2]
			rails.follow(jack.at, ground.camera)
			var look := rails.target - rails.eye
			jack.step(atan2(look.x, look.z) + way, push)
			jack.moves.pose()
			var eye := Vector3(rails.eye.x, -rails.eye.y, -rails.eye.z) * 0.01
			sound.listener = Transform3D(Basis.IDENTITY, eye).looking_at(Vector3(rails.target.x, -rails.target.y, -rails.target.z) * 0.01)
			var t := Time.get_ticks_usec()
			steps.step(1, jack, jack.moves.matrices(jack.at, jack.heading), ground, shoes)
			took += Time.get_ticks_usec() - t
			if steps.made != before:
				before = steps.made
				var both := sound.sides(steps.last[2]) * PortSteps.LOUD / 127
				print("step %d %x %.4f %.4f" % [k + int(r["first"]), steps.last[1], both.x, both.y])
		print("%d steps, %.3f ms a round" % [steps.made, took / 1000.0 / (int(r["last"]) - int(r["first"]) + 1)])
	quit()
