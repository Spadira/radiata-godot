extends SceneTree
## The battle scripts against a recording of the original: brain_check.gd -- FILE..
## In every recorded round each brain gets the original's variables and surroundings, thinks for the two rounds up to the next recorded one, and must come out where the original's did.
## Where the script rolls dice, one of TRIES rolls has to give the original's result.

const TRIES := 4000  # rolls of the dice before it counts as wrong

## Every file, every round, every brain, as described above.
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
		var fight := PortFight.new(data)
		var ground := PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % file["room"]))))
		fight.begin(data, null, ground, order, [1], 1, clothes, false)
		var by := {}
		var everybody: Array = []
		for f in fight.fighters:
			by["%d#%d" % [f.id, f.copy]] = f.actor
			everybody.append(f.actor)
			f.actor.gauge = 100.0                        # the recording does not say how much they had: enough for every command
			var most := int(file["who"]["%d#%d" % [f.id, f.copy]].get("most", 0))       # where the recording says how many HP he can have
			if most:
				f.values.record["hp_most"] = most - int(f.values.record["hp_bonus"])
				f.values.record["hp_limit"] = maxi(int(f.values.record["hp_limit"]), most)
		var all: Array = file["rounds"]
		var sure := [0, 0]
		var by_dice := [0, 0]
		var told := 0
		for n in range(1, all.size()):
			for k: String in all[n]["brains"]:
				if not all[n - 1]["brains"].has(k):
					continue
				var a: PortFighter = by[k]
				var b := a.brain
				if not b:
					continue
				var want: Dictionary = all[n]["brains"][k]
				var from: Dictionary = all[n - 1]["brains"][k]
				if absf(float(from["timer"]) - float(want["timer"]) - 1) < 0.1:       # half of it stood still
					a.orders.tick(everybody)
					continue
				var tries := 0
				var good := false
				var rolls := 0
				var first := ""
				var o := a.orders
				var commands := [o.giving, o.on, o.about, o.left, o._remark, a.gauge, b._asked]
				while tries < TRIES and not good:
					tries += 1
					o.giving = commands[0]
					o.on = commands[1]
					o.about = commands[2]
					o.left = commands[3]
					o._remark = commands[4]
					a.gauge = commands[5]
					b._asked = commands[6]
					b.dice.seed = tries
					var late := tries % 2                  # what the others did between two recorded rounds is not known: as before or as after
					b.rolled = 0
					_put(b, from, by)
					for half in 2:
						PortFighter.clock = float(all[n - 1]["clock"]) + half + 1
						_world(all[n - 1 + half * late], by)
						var note: Array = all[n if int(want["sees"]) in range(half + 1) else n - 1]["all"][k]["taken"]
						a.taken = {by = _find(note[0], by), damage = int(note[1]), kind = int(note[2]), time = note[3], count = int(note[4])}
						if a.state() == 10 and a.defeated:
							continue
						b.think()
						o.tick(everybody)
						if half == 0:
							_done(a)
					var got := _of(b)
					good = _same(got, want)
					rolls = maxi(rolls, b.rolled)
					if tries == 1:
						first = _short(got)
					if not rolls and tries >= 2:
						break
				var count := by_dice if rolls else sure
				count[1] += 1
				if good:
					count[0] += 1
				elif told < 24:
					told += 1
					print("%d %s doing %d/%d hit %d: %s | the original %s | here %s, dice %d" % [n, k, all[n - 1]["all"][k]["state"], all[n]["all"][k]["state"], want["sees"], _short(from), _short(want), first, rolls])
		print("%s: without dice %d of %d the same, with dice %d of %d" % [path.get_file(), sure[0], sure[1], by_dice[0], by_dice[1]])
		if PortBrain.unknown:
			print("instructions without effect: ", PortBrain.unknown)
		fight.free()
	OS.kill(OS.get_process_id())


## What he has just been told to do counts for the second round.
func _done(a: PortFighter) -> void:
	if a.may_rise:
		a.may_rise = false


## Fighter by "number#copy", null for nobody.
func _find(k: Variant, by: Dictionary) -> PortFighter:
	return by.get(k) if k else null


## Puts the recorded variables of the original into a brain. f: one entry of "brains".
func _put(b: PortBrain, f: Dictionary, by: Dictionary) -> void:
	b.fault = false
	b.mode = int(f["at"][0])
	b.state = int(f["at"][1])
	b.step = int(f["at"][2])
	b._mode_before = int(f["at"][3])
	b.own = f["own"].duplicate()
	b.handed = f["handed"].duplicate()
	b.timer = [f["timer"]]
	b._again = f["new"][0]
	b._new_mode = f["new"][1]
	b._new_state = f["new"][2]
	b.guards = f["guard"][0]
	b._guard_wait = int(f["guard"][1])
	b._guard_then = f["guard"][2]
	b.chance = int(f["chance"])
	b.marked = f["marked"][0]
	b._marks = int(f["marked"][1])
	b._since_taken = f["since"]
	b._seen_taken = f["seen"]
	b._lies = f["lies"]
	b._threw_down = f["threw"]
	b._target_before = _find(f["target"], by)
	b.remembered = _find(f["remembered"], by)
	b._watches = f["watches"].map(func(w: Array) -> Array: return [int(w[0]), int(w[1]), w[2], w[3], w[4], w[5]])
	b.me.plan = PortFighter.NO_PLAN


## Everybody as they were in this round, with what they were doing.
func _world(x: Dictionary, by: Dictionary) -> void:
	for k: String in x["all"]:
		var o: Dictionary = x["all"][k]
		var a: PortFighter = by[k]
		a.at = Vector3(o["at"][0], o["at"][1], o["at"][2])
		a.heading = o["at"][3]
		a.moves.now = int(o["motion"])
		a.shown = true
		a.hurt = PortFighter.WELL
		a.striking = false
		a.dodging = false
		a._dodge = PortFighter.NONE
		a.plan = PortFighter.NO_PLAN
		a.aimed = null
		a.defeated = int(o["hp"]) <= 0
		a.values.record["hp"] = int(o["hp"])
		match int(o["state"]):
			3:
				a.plan = PortFighter.APPROACH
			6:
				a.dodging = true
			7:
				a.hurt = PortFighter.STAGGERS
			8:
				a.hurt = PortFighter.FLINCHES
			9:
				a.hurt = PortFighter.FALLS
			10:
				a.hurt = PortFighter.LIES
			11:
				a.hurt = PortFighter.RISES
			13:
				a.striking = true
		a.hits = [[int(o["row"][0]), 75.0], [int(o["row"][1]), 75.0], [0, 0.0]]
		a.lies_since = o["lies"]
		a.given["kind"] = int(o["given"])
		a.target = _find(o["target"], by)
		a.taken = {by = _find(o["taken"][0], by), damage = int(o["taken"][1]), kind = int(o["taken"][2]), time = o["taken"][3], count = int(o["taken"][4])}


## What is compared of a brain.
func _of(b: PortBrain) -> Dictionary:
	return {at = [b.mode, b.state, b.step], own = b.own, handed = b.handed, timer = b.timer[0], guard = b.guards, target = b.me.target}


## The same in few words, only what is not 0.
static func _short(f: Dictionary) -> String:
	var used := func(a: Array) -> String: return str(range(a.size()).filter(func(i: int) -> bool: return a[i] != 0).map(func(i: int) -> String: return "%d:%d" % [i, a[i]]))
	return "%s own%s handed%s timer %d guard %s" % [str(f["at"].map(func(x: float) -> int: return int(x))), used.call(f["own"]), used.call(f["handed"]), f["timer"], str(f["guard"][0] if f["guard"] is Array else f["guard"])]


## Is it what the original had one recorded round later? The timer may be off by a tenth.
func _same(got: Dictionary, want: Dictionary) -> bool:
	for i in 3:
		if got.at[i] != int(want["at"][i]):
			return false
	for i in 12:
		if absf(float(got.own[i]) - float(want["own"][i])) > 0.01:
			return false
	for i in 8:
		if absf(float(got.handed[i]) - float(want["handed"][i])) > 0.01:
			return false
	return absf(float(got.timer) - float(want["timer"])) < 0.1 and got.guard == want["guard"][0]
