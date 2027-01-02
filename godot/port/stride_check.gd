extends SceneTree
## Jack led in a fight against a recording of the original with the same stick and buttons: stride_check.gd -- FILE..
## The others are put in every round where they were there, with the movement they had. ANEW=1: each round begins at the original's place.
## What his blows do is not looked at here: harm_check.gd.

const CIRCLE := 0x2000  # bit of the button
const CROSS := 0x4000  # bit
const SQUARE := 0x8000  # bit

## Every file; prints the first 40 rounds that differ.
func _init() -> void:
	PortFight.recorded_rate = true                   # the recordings ran 60 pictures a second
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	PortFighter.quick = false
	for path in OS.get_cmdline_user_args():
		var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not r.get("rounds") is Array or r.rounds.size() < 2:
			print("NO VERDICT  %s needs at least two rounds" % path)
			continue
		var order := []
		var clothes := {}
		for k: String in r["who"]:
			var w: Dictionary = r["who"][k]
			clothes[int(k)] = int(w["clothes"])
			var one := {who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(w["place"]), 20, int(w["bits"])]}
			if w["worn"] is Array:
				one["worn"] = w["worn"].map(func(n: float) -> int: return int(n))
			clothes[one.who] = int(w["clothes"])
			order.append(one)
		var fight := PortFight.new(data)
		var ground := PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"]))))
		fight.begin(data, null, ground, order, [1], 1, clothes, false)
		var j := fight.led.actor as PortFighter
		j.blows.combo = r["combo"]
		if r.get("ail", 0):                              # an ailment that was at work on him all the time
			j.effects._take(int(r["ail"]), INF)
			j.effects.lasted = 100
		if r.has("gauge"):
			j.gauge = r["gauge"][0][0]
		var by := {}
		for f in fight.fighters:
			by["%d#%d" % [f.id, f.copy]] = f.actor
		var all: Array = r["rounds"]
		var first: Array = all[0]["jack"]
		j.at = Vector3(first[0], first[1], first[2])
		j.heading = first[3]
		j.wish_heading = j.heading
		if j.moves.now != int(first[4]):
			j.moves.begin(int(first[4]))
		j.moves.time = first[5]
		var worst := 0.0
		var sum := 0.0
		var same := 0
		var told := 0
		var still := 0.0
		var press := false
		var theirs := 0
		var own := 0
		for n in range(1, all.size()):
			for half in 2:
				var x: Dictionary = all[n - 1 + half]
				var others := []
				for k: String in x["others"]:
					var o: Array = x["others"][k]
					var before: Array = all[n - 1]["others"].get(k, o)
					var a: PortFighter = by[k]
					a.at = Vector3(o[0] + before[0], o[1] + before[1], o[2] + before[2]) / 2      # only every second round is recorded
					a.heading = lerp_angle(before[3], o[3], 0.5)
					others.append([a.at, a.wide, a])
					if a.moves.has(int(before[4])):
						a.moves.now = int(before[4])
						a.moves.time = maxf(before[5] + half * float(o[4] == before[4] and o[5] > before[5]), 0)
						a.note(true)
				j.target = by.get(x["target"])
				press = press or half == 1 and int(x["held"]) & CIRCLE and not int(all[n - 1]["held"]) & CIRCLE
				if still > 1:                            # a blow has landed; blows of others are not known here, so taken from the recording
					still -= 1
					press = false
					continue
				if int(all[n].get("halts", 0)) & 1 << half:
					theirs += int(j.striking)
					press = false
					continue
				j.lead(Vector2(x["stick"][0], x["stick"][1]), x["view"], others, press, int(x["held"]) & CROSS != 0, int(x["held"]) & SQUARE != 0)
				press = false
				j.note()
				still = j.strike_all(others.map(func(o: Array) -> PortFighter: return o[2]))
				own += int(still > 0)
				for k: String in by:                     # whom he meets goes on as recorded
					var o: PortFighter = by[k]
					if o != j:
						o.news.clear()
						o._be_well(0)
						o.push = PortThrow.new()
						o.defeated = false
			var real: Array = all[n]["jack"]
			var off := Vector2(j.at.x - real[0], j.at.z - real[2]).length()
			var ok := j.moves.now == int(real[4]) and absf(j.moves.time - real[5]) < 0.02
			same += int(ok)
			sum += off
			worst = maxf(worst, off)
			if off > 1 or not ok or absf(angle_difference(j.heading, real[3])) > 0.01:
				told += 1
				if told <= 40:
					print("%d: at %.1f %.1f  %.1f, %d %.2f | the original %.1f %.1f  %.1f, %d %.2f  touches %s wall %s plan %d" % [n, j.at.x, j.at.z, rad_to_deg(j.heading), j.moves.now, j.moves.time, real[0], real[2], rad_to_deg(real[3]), real[4], real[5], j.touches, j.walls_met, j.plan])
			if OS.has_environment("ANEW"):
				j.at = Vector3(real[0], real[1], real[2])
		print("%s: %d rounds, movement and time the same in %d, place off %.3f on average, %.2f at most; %d blows landed, %d standstills in blows not from these" % [path.get_file(), all.size() - 1, same, sum / (all.size() - 1), worst, own, theirs])
		fight.free()
	OS.kill(OS.get_process_id())
