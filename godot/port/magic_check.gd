extends SceneTree
## Missiles, spells and flyers against a recording of the original and against the rules: magic_check.gd -- RECORDING(with a mage, as h2.json)
## 1. the magic ball of the recording: sent at the same moment from where the mage stood, it has to reach the same enemy in the same round for a loss the rule allows.
## 2. a fight that goes by itself: what is sent, what it hits.
## 3. every figure and row of battle/missiles.json is sent once and has to end.

var _hits := 0                     # hits of recordings that were compared


## All parts for each recording, with a mage (34) and another (39) and two priests (54, 60).
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var wrong := 0
	for path in OS.get_cmdline_user_args():
		var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		wrong += _recorded(data, r)
		PortFight.recorded_rate = false
		wrong += _by_itself(data, r)
		wrong += _all_end(data, r)
		wrong += _spells(data, r, 34, 54)
		wrong += _spells(data, r, 39, 60)
	print(preload("res://port/verdict.gd").line("magic_check", _hits, wrong, "recorded hits"))
	OS.kill(OS.get_process_id())


## The recorded fight anew: [fight, "number#copy" -> fighter]. minds: they act by their scripts.
func _fight(data: String, r: Dictionary, minds: bool) -> Array:
	var order := []
	var clothes := {}
	for k: String in r["who"]:
		var w: Dictionary = r["who"][k]
		var one := {who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(w["place"]), 20, int(w["bits"])]}
		if w["worn"] is Array:
			one["worn"] = w["worn"].map(func(n: float) -> int: return int(n))
		clothes[one.who] = int(w["clothes"])
		order.append(one)
	var fight := PortFight.new(data)
	var ground := PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"]))))
	fight.begin(data, null, ground, order, [1], 1, clothes, false)
	var by := {}
	for f in fight.fighters:
		var k := "%d#%d" % [f.id, f.copy]
		by[k] = f
		if not minds:
			(f.actor as PortFighter).brain = null
		if r["records"].has(k):
			f.values.record.merge(r["records"][k], true)
		f.values.reckon()
	return [fight, by]


## The hits of the recording that came from far away while a mage's movement was past the moment it sends something.
func _recorded(data: String, r: Dictionary) -> int:
	PortFight.recorded_rate = true                       # the recording has a picture for every round, and so what flies is tested in each
	var made := _fight(data, r, false)
	var fight: PortFight = made[0]
	var by: Dictionary = made[1]
	var rounds: Array = r["rounds"]
	var far: Array = r["events"].filter(func(e: Dictionary) -> bool:
		var from_: Array = rounds[int(e["n"])]["others"].get(e["by"], rounds[int(e["n"])]["jack"])
		var to_: Array = rounds[int(e["n"]) - 1]["others"].get(e["on"], rounds[int(e["n"])]["jack"])
		return Vector2(from_[0] - to_[0], from_[2] - to_[2]).length() > 300)
	if not far:
		print("recorded: no missile in this recording")
		fight.free()
		return 0
	var last: Dictionary = far[-1]
	var n := int(last["n"])
	far = far.filter(func(e: Dictionary) -> bool: return int(e["n"]) > n - 20)      # one volley
	for k: String in by:
		var f: PortFight.Fighter = by[k]
		var a := f.actor as PortFighter
		var o: Array = rounds[n]["others"].get(k, [])
		if not o or f.side != 0:
			continue
		var rows: Array = fight.missiles._sent.get("%d_3_%d" % [PortPeople.file_of(f.id), f.moves], {}).get(str(int(o[4]) % 50), [])
		if not rows or o[5] < rows[0]["t"]:
			continue
		var from := n                                     # the round in which the movement came to that time
		while from > 0 and rounds[from - 1]["others"].get(k, [0, 0, 0, 0, -1, 0])[4] == o[4] and rounds[from - 1]["others"][k][5] >= rows[0]["t"]:
			from -= 1
		var w: Array = rounds[from]["others"][k]
		a.at = Vector3(w[0], w[1], w[2])
		a.heading = w[3]
		a.moves.begin(int(o[4]) % 50)
		a.moves.time = w[5]
		a.note(true)
		a.target = (by[far[int(OS.get_environment("AIM")) if OS.has_environment("AIM") else 0]["on"]] as PortFight.Fighter).actor      # whom he aimed at is not recorded: the first one hit (AIM=n: the n-th)
		for other: String in by:                         # the others stand where they stood when the first of them was hit
			var one := (by[other] as PortFight.Fighter).actor as PortFighter
			var v: Array = rounds[int(far[0]["n"]) - 1]["others"].get(other, [])
			if other == k:
				continue
			one.shown = v.size() > 0 and (by[other] as PortFight.Fighter).side != 0 and Vector3(v[0], v[1], v[2]) != Vector3.ZERO      # one at zero is gone
			if one.shown:
				one.at = Vector3(v[0], v[1], v[2])
				one.heading = v[3]
				one.note(true)
		for e: Dictionary in far:
			((by[e["on"]] as PortFight.Fighter).actor as PortFighter).values.record["hp"] = int(e["hp"])
		for i in rows.size():
			var sent_ := fight.missiles.send(a, rows[i])
			if sent_:
				sent_.waits = int(rows[i].get("late", i))
		var m := from
		var when := {}
		while fight.missiles.all and m < from + 200:
			m += 1
			var halts := int(rounds[m].get("halts", 0)) if m < rounds.size() else 0
			fight.missiles.step(2 - (halts & 1) - (halts >> 1 & 1))
			for h: Array in fight.missiles.hits:
				if not when.has(h[2]):
					when[h[2]] = [m, h[3]]
		var wrong := 0
		for e: Dictionary in far:
			var got: Array = when.get((by[e["on"]] as PortFight.Fighter).actor, [-1, -1])
			var fits: bool = absi(got[0] - int(e["n"])) <= 1 and (absf(got[1] - e["loss"]) <= e["loss"] * 0.25 or e["loss"] == e["hp"] and got[1] >= e["hp"])
			_hits += 1
			wrong += int(not fits)
			var times := fight.missiles.hits.filter(func(h: Array) -> bool: return h[2] == (by[e["on"]] as PortFight.Fighter).actor).size()
			if times != 1 and fits and not (times > 1 and e["loss"] == e["hp"]):      # the original took HP once; who has none left is met again by the next ball of the volley: in h2 his flight bends for it a round after it began, with half of the new push
				fits = false
				wrong += 1
			print("recorded: %s sends %d at round %d (time %.0f); %s loses %d of %d in round %d, here %d in round %d, hit %d times%s" % [k, rows.size(), from, w[5], e["on"], e["loss"], e["hp"], e["n"], got[1], got[0], times, "" if fits else "  WRONG"])
		fight.free()
		return wrong
	print("recorded: nobody had sent anything")
	fight.free()
	return 1


## Part 2, 900 rounds. Returns 1 if nothing was sent.
func _by_itself(data: String, r: Dictionary) -> int:
	var made := _fight(data, r, true)
	var fight: PortFight = made[0]
	for i in 900:
		fight.step()
	var by := {}
	for h: Array in fight.missiles.hits:
		var k := "%d on %d" % [(h[1] as PortFighter).id, (h[2] as PortFighter).id]
		by[k] = by.get(k, 0) + 1
	print("by itself, 900 rounds: %d sent, %d hits %s, %d still flying" % [fight.missiles.sent, fight.missiles.hits.size(), by, fight.missiles.all.size()])
	var failed := fight.missiles.sent == 0
	fight.free()
	return int(failed)


## Part 3. Returns 1 if anything still flies after 700 rounds.
func _all_end(data: String, r: Dictionary) -> int:
	var made := _fight(data, r, false)
	var fight: PortFight = made[0]
	var a := fight.fighters[0].actor as PortFighter
	a.target = fight.fighters[-1].actor
	var rows := 0
	var kinds := {}
	for set_: String in fight.missiles._sent:
		for movement: String in fight.missiles._sent[set_]:
			for row: Dictionary in fight.missiles._sent[set_][movement]:
				rows += 1
				var m := fight.missiles.send(a, row)
				if m:
					kinds["thrown" if m.thrown else "pushed" if m.way.has("push") else "stays"] = kinds.get("thrown" if m.thrown else "pushed" if m.way.has("push") else "stays", 0) + 1
	var took := 0
	while fight.missiles.all and took < 700:
		fight.missiles.step()
		took += 1
	print("all rows: %d rows, %d missiles with what they leave %s, the last gone after %d rounds, %d left" % [rows, fight.missiles.sent, kinds, took, fight.missiles.all.size()])
	var left := fight.missiles.all.size()
	fight.free()
	return int(left > 0)


## A mage and a priest in the places of two companions of the recording, led by their own scripts: what they cast and what comes of it.
func _spells(data: String, r: Dictionary, mage: int, priest: int) -> int:
	var other := r.duplicate(true)
	for pair: Array in [["8#0", "%d#0" % mage], ["2#0", "%d#0" % priest]]:
		var w: Dictionary = other["who"][pair[0]]
		other["who"].erase(pair[0])
		w["worn"] = 0
		other["who"][pair[1]] = w
	var made := _fight(data, other, true)
	var fight: PortFight = made[0]
	var by: Dictionary = made[1]
	for k: String in by:                                  # so that there is something to heal, and time for it
		var a := (by[k] as PortFight.Fighter).actor as PortFighter
		a.values.record["hp"] = maxi(int(a.values.record["hp"]) / 2, 1) if (by[k] as PortFight.Fighter).side == 0 else int(a.values.record["hp"]) * 20
	var gained := 0
	var before := {}
	for i in 1500:
		for k: String in by:
			before[k] = int(((by[k] as PortFight.Fighter).actor as PortFighter).values.record["hp"])
		fight.step()
		for k: String in by:
			gained += maxi(int(((by[k] as PortFight.Fighter).actor as PortFighter).values.record["hp"]) - before[k], 0)
	var told := []
	var cast := 0
	for k: String in ["%d#0" % mage, "%d#0" % priest]:
		var a := (by[k] as PortFight.Fighter).actor as PortFighter
		cast += a.spell.cast
		told.append("%s cast %d (%s, has a script: %s, moves %s)" % [k, a.spell.cast, "miracle" if a.spell.miracle else "big spell", a.brain != null, a.brain._moves if a.brain else []])
	var figures := {}
	for h: Array in fight.missiles.hits:
		figures[h[4]] = figures.get(h[4], 0) + 1
	print("spells, 1500 rounds: %s; %d sent, hits by figure %s, HP gained %d" % [", ".join(told), fight.missiles.sent, figures, gained])
	fight.free()
	return int(cast == 0)
