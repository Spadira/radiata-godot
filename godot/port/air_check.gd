extends SceneTree
## Colour and fog of rooms beside those of saved moments of the real game: godot --headless -s port/air_check.gd -- FILE.json


## Every saved moment: works out light and fog for its room and hour, compares, and prints the first that differ.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var all: Array = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var good := {"light": 0, "sky": 0, "fog": 0}
	var bad := {"light": [], "sky": [], "fog": []}
	for x: Dictionary in all:
		var file := data.path_join("rooms/%s/walk.json" % x["room"])
		if not FileAccess.file_exists(file):
			continue
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
		var clock := int(x["clock"])
		var motion := PortMotion.open(data.path_join("rooms").path_join(x["room"]), info, clock)
		motion.shift = x["shift"]
		var air := PortAir.open(info, motion)
		air.step(clock)
		var note := "%s %05.2fh mode %d change %d" % [x["room"], clock % PortState.DAY / float(PortState.HOUR), x["mode"], int(x["change"]) & 1]
		var real := Vector3(x["light"][0], x["light"][1], x["light"][2])
		_count("light", (real - air.light).length() < 0.012, "%s ours %s real %s" % [note, air.light.snappedf(0.01), real.snappedf(0.01)], good, bad)
		if air.foggy:
			var c := str(x["fog"]).hex_to_int()
			var sky := Vector3(c & 255, c >> 8 & 255, c >> 16 & 255) / 255
			_count("sky", (sky - air.sky).length() < 0.012, "%s ours %s real %s" % [note, air.sky.snappedf(0.01), sky.snappedf(0.01)], good, bad)
			var ab := Vector2(x["ab"][0], x["ab"][1]) / 255
			_count("fog", absf(ab.x - air.curve.x) < 0.01 and absf(ab.y - air.curve.y) < 0.01 * absf(ab.y) + 1, "%s ours %s real %s" % [note, air.curve, ab], good, bad)
	for k: String in good:
		print("%s: %d as in the game, %d not" % [k, good[k], bad[k].size()])
		for line: String in bad[k].slice(0, 14):
			print("   ", line)
	quit()


## Counts one value as right, or keeps the line that says how it differs.
func _count(what: String, ok: bool, line: String, good: Dictionary, bad: Dictionary) -> void:
	if ok:
		good[what] += 1
	else:
		bad[what].append(line)
