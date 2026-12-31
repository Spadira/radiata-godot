extends "res://port/brain_check.gd"
## Those the scripts lead, walking and striking, against a recording: follow_check.gd -- FILE..
## Every recorded round begins at the original's place; the movement, the plan and the wishes are his own from the round before.
## Dice: of TRIES rolls the one is taken after which the script stands where the original's stood. What hits do to them is put in from the recording (harm_check.gd looks at that).

const ROLLS := 300  # rolls of the dice before the script counts as lost

## Every file, everybody with a script of his own.
func _init() -> void:
	PortFight.recorded_rate = true                   # the recordings ran 60 pictures a second
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	for path in OS.get_cmdline_user_args():
		var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var order := []
		var clothes := {}
		for k: String in file["who"]:
			var w: Dictionary = file["who"][k]
			order.append({who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(w["place"]), 20, int(w["bits"])]})
			clothes[order.back().who] = int(w["clothes"])
		var ground := PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % file["room"]))))
		var all: Array = file["rounds"]
		for me: String in all[0]["brains"]:
			var fight := PortFight.new(data)
			fight.begin(data, null, ground, order, [1], 1, clothes, false)
			var by := {}
			for f in fight.fighters:
				by["%d#%d" % [f.id, f.copy]] = f.actor
				f.actor.gauge = 100.0                    # as in brain_check.gd: the recording does not say, and "most" is there when it is known
				var most := int(file["who"]["%d#%d" % [f.id, f.copy]].get("most", 0))
				if most:
					f.values.record["hp_most"] = most - int(f.values.record["hp_bonus"])
					f.values.record["hp_limit"] = maxi(int(f.values.record["hp_limit"]), most)
			_follow(path.get_file(), me, by, all)
			fight.free()
	OS.kill(OS.get_process_id())


## Follows one of them through the recording. me: "number#copy", by: that -> fighter, all: the recorded rounds. Prints where he differs, TOLD in the environment says how many lines.
func _follow(name: String, me: String, by: Dictionary, all: Array) -> void:
	var a: PortFighter = by[me]
	var own := 0
	var same := 0
	var far := 0.0
	var worst := 0.0
	var told := 0
	var lost := 0
	var fresh := true
	for n in range(1, all.size()):
		if not all[n]["all"].has(me) or not all[n - 1]["all"].has(me) or not all[n]["brains"].has(me) or not all[n - 1]["brains"].has(me):
			fresh = true
			continue
		var was: Dictionary = all[n - 1]["all"][me]
		var now: Dictionary = all[n]["all"][me]
		if absf(float(all[n - 1]["brains"][me]["timer"]) - float(all[n]["brains"][me]["timer"]) - 1) < 0.1 or int(was["state"]) in [7, 8, 9, 10, 11, 12] or int(now["state"]) in [7, 8, 9, 10, 11, 12]:
			fresh = true
			continue
		if fresh:                                        # taken over from the recording
			a._drop_all()
			a.hurt = PortFighter.WELL
			a.push = PortThrow.new()
			if a.moves.has(int(was["motion"])):
				a.moves.begin(int(was["motion"]))
			a.moves.time = was["time"]
			a.moves.note_way(a.moves._speed_at(a.moves.time)) if a.moves.time > 0 else null
			a._asked = PortFighter.WALK if int(was["state"]) in [2, 3] else PortFighter.STAND
			a._coming = a._asked
			a._later = [a._asked, 1.0]
			_put(a.brain, all[n - 1]["brains"][me], by)
			if int(was["motion"]) != 1 or int(was["plan"]) or int(was["state"]) != 1:      # in the middle of something: wait until it is over
				continue
			fresh = false
		var before := [_all_of(a), _all_of(a.moves), _all_of(a.brain)]
		var want: Dictionary = all[n]["brains"][me]
		var good := false
		var tries := 0
		while tries < ROLLS and not good:
			tries += 1
			if tries > 1:
				_give(a, before[0])
				_give(a.moves, before[1])
				_give(a.brain, before[2])
			a.brain.dice.seed = tries
			a.brain.rolled = 0
			_two_rounds(a, me, by, all, n)
			good = _same(_of(a.brain), want) and (not a.brain.rolled or tries > ROLLS / 2 or a.moves.now == int(now["motion"]))      # whether a blow follows is rolled as well
			if not a.brain.rolled:
				break
		if not good:
			var was_here := _short(_of(a.brain))
			var plan := a.plan
			_put(a.brain, want, by)
			a.plan = plan
			lost += 1
			fresh = true
			if lost < 9:
				print("  %s %d %s lost the script: %s | here %s | the original %s, dice %d" % [name, n, me, _short(all[n - 1]["brains"][me]), was_here, _short(want), a.brain.rolled])
		a.target = _find(now["target"], by)
		own += 1
		var there := Vector3(now["at"][0], now["at"][1], now["at"][2])
		var off := Vector2(a.at.x - there.x, a.at.z - there.z).length()
		far += off
		worst = maxf(worst, off)
		var fits := a.moves.now == int(now["motion"]) and absf(a.moves.time - float(now["time"])) < 0.6
		if fits:
			same += 1
		if (not fits or off > 3) and told < int(OS.get_environment("TOLD") if OS.has_environment("TOLD") else "9"):
			told += 1
			print("  %s %d %s: %.0f %.0f %.2f, %d %.1f | the original %.0f %.0f %.2f, %d %.1f; %s %s, plan %d of %d, off %.1f" % [name, n, me, a.at.x, a.at.z, a.heading, a.moves.now, a.moves.time, there.x, there.z, now["at"][3], now["motion"], now["time"], str(want["at"].slice(0, 3)), "" if good else "script elsewhere", a.plan, now["plan"], off])
	print("%s %s: %d rounds, movement and time the same in %d, place off %.2f on average, %.1f at most; lost %d times" % [name, me, own, same, far / maxi(own, 1), worst, lost])


## The two rounds between two recorded ones: the others are put where they were, he thinks and acts.
func _two_rounds(a: PortFighter, me: String, by: Dictionary, all: Array, n: int) -> void:
	for half in 2:
		PortFighter.clock = float(all[n - 1]["clock"]) + half + 1
		var others := []
		for k: String in all[n]["all"]:
			if k == me:
				continue
			var o: Array = all[n]["all"][k]["at"]
			var q: Array = all[n - 1]["all"].get(k, all[n]["all"][k])["at"]
			var f: PortFighter = by[k]
			f.at = Vector3(q[0], q[1], q[2]).lerp(Vector3(o[0], o[1], o[2]), 0.5 if half == 0 else 1.0)
			f.heading = lerp_angle(q[3], o[3], 0.5 if half == 0 else 1.0)
			f.moves.now = int(all[n - 1 + half]["all"].get(k, all[n]["all"][k])["motion"])
			if f.moves.has(f.moves.now) and half == 0:
				f.moves.time = maxf(all[n]["all"][k]["time"] - 1, 0)
				f.moves.pose()
			f.hurt = PortFighter.LIES if int(all[n - 1 + half]["all"].get(k, all[n]["all"][k])["state"]) == 10 else PortFighter.WELL
			f.defeated = int(all[n]["all"][k]["hp"]) <= 0
			f.note()
			others.append([f.at, f.wide, f])
		if half == 0:
			var o: Array = all[n - 1]["all"][me]["at"]
			a.at = Vector3(o[0], o[1], o[2])
			a.heading = o[3]
			a.wish_heading = o[3]
		a.given["kind"] = int(all[n - 1 + half]["all"][me]["given"])
		a.brain.think()
		a.act(others)
		a.note()


static var _names := {}  # script -> names of its variables


## Everything an object holds, to be put back later.
static func _all_of(o: Object) -> Dictionary:
	var what: Script = o.get_script()
	if not _names.has(what):
		_names[what] = o.get_property_list().filter(func(p: Dictionary) -> bool: return p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE).map(func(p: Dictionary) -> String: return p["name"])
	var all := {}
	for k: String in _names[what]:
		all[k] = _copy(k, o.get(k))
	return all


## Puts it back.
static func _give(o: Object, all: Dictionary) -> void:
	for k: String in all:
		o.set(k, _copy(k, all[k]))


## Lists are copied, but not those that never change or belong to others.
static func _copy(k: String, v: Variant) -> Variant:
	return v.duplicate() if (v is Array or v is Dictionary) and not k in ["moves", "_moves", "_code", "all"] else v
