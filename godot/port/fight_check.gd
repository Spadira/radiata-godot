extends SceneTree
## The numbers of fighters against those of saved fights of the original: fight_check.gd -- FILE (a list of fighters, one dictionary each)

## Every fighter of the file: record, values, resistances, elements, size, attacks. Prints the first eight of a kind that differ.
func _init() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join("../data")
	var began := Time.get_ticks_msec()
	var d := PortFightData.new(path)
	print("%d ms to load" % (Time.get_ticks_msec() - began))
	var right := {}
	var wrong := {}
	var tell := func(what: String, who: Dictionary, ours: Variant, real: Variant) -> void:
		if str(ours) == str(real):
			right[what] = right.get(what, 0) + 1
			return
		wrong[what] = wrong.get(what, 0) + 1
		if wrong[what] <= 8:
			print("%s of %d (%s): %s, the original %s" % [what, who["id"], who["f"], ours, real])
	for x: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])):
		var v := PortFightValues.of(d, int(x["id"]), int(x["kind"]), x["worn"])
		if not v.record:
			wrong["no record"] = wrong.get("no record", 0) + 1
			continue
		var rec: Array = x["rec"]
		var names := ["atk", "atk_bonus", "def", "def_bonus", "eva", "eva_bonus", "luk", "luk_bonus"]
		if v.creature:
			tell.call("record", x, [int(v.record["hp_most"]), int(v.record["level"])] + names.map(func(n: String) -> int: return int(v.record[n])), ([rec[1], x["level"]] + rec.slice(4)).map(func(n: float) -> int: return int(n)))
		else:                                            # people have grown since the start
			for i in 8:
				v.record[names[i]] = int(rec[4 + i])
			v.dress(x["worn"])
		tell.call("values", x, [v.attack, v.defence, v.resistance, v.extra, v.ailing], x["got"].map(func(n: float) -> int: return int(n)))
		tell.call("resistances", x, Array(v.resist), x["resist"].map(func(n: float) -> int: return int(n)))
		tell.call("elements", x, [v.element, v.element_worn], x["el"].map(func(n: float) -> int: return int(n)))
		tell.call("size", x, v.size, float(x["extra"]))
		if x.has("set") and x.has("attacks"):
			var key: Array = x["set"]
			var a := d.attacks(int(x["id"]), int(key[2]), v.weapon)
			var ours := []
			for motion: String in a.get("attacks", {}):
				var one: Dictionary = a["attacks"][motion]
				ours.append([int(motion), int(one["element"]), int(one["kind"]), int(one["target"]), one["hits"].map(func(h: Dictionary) -> Array: return [snappedf(minf(h["back"], 10) * 20, 0.01), snappedf(h["power"], 0.001), int(h["damage"]), int(h["bits"]), h["effects"].size()])])
			var real := []
			for one: Array in x["attacks"]:
				real.append([int(one[0]), int(one[1]), int(one[2]), int(one[3]), one[5].map(func(h: Array) -> Array: return [snappedf(h[0], 0.01), snappedf(h[5], 0.001), int(h[8]), int(h[9]), int(h[10])])])
			tell.call("attacks", x, ours, real)
	print("right: ", right, ", wrong: ", wrong)
	OS.kill(OS.get_process_id())
