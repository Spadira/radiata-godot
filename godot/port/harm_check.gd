extends SceneTree
## Every hit of a recording again by our rules: harm_check.gd -- FILE..
## The one who is hit is put where they were in the original, takes the blow, and goes on by our rules alone until they are well or hit again.
## Not known are the half of the round, which part of the blow it was, and the dice; the first two are tried, for the dice the loss has to lie in between.
## As in the original = the same movement at the same time in every round, looking the same way (3 degrees), within 15 cm: where he and the striker were between two recorded rounds is a guess.
## TELL=1 prints the rounds.

## Every hit of every file.
func _init() -> void:
	PortFight.recorded_rate = true                   # the recordings ran 60 pictures a second
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var right := 0
	var all_of_them := 0
	for path in OS.get_cmdline_user_args():
		var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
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
			by[k] = f.actor
			(f.actor as PortFighter).brain = null          # gets up by himself
			f.values.record.merge(r["records"][k], true)
			f.values.reckon()
		for e: Dictionary in r["events"]:
			all_of_them += 1
			right += int(_again(e, r["rounds"], by))
	print("%d of %d hits as in the original" % [right, all_of_them])
	OS.kill(OS.get_process_id())


## Somebody's recorded state in round x: [x, y, z, heading, movement, time, HP].
static func _of(x: Dictionary, k: String) -> Array:
	return x["jack"] + [x["hp"]] if k == "1#0" else x["others"].get(k, [])


## One hit; true = as in the original.
## The list of hits names as striker whoever stood best in line with the push. A missile comes from where it flies, not from the one who sent it:
## if the hit does not fit the one named, everybody of another side who is sending a missile in that round is tried as well.
func _again(e: Dictionary, all: Array, by: Dictionary) -> bool:
	if _again_by(e, all, by, true):
		return true
	var n := int(e["n"])
	for k: String in by:
		var o := _of(all[n - 1], k)
		if k in [e["by"], e["on"]] or not o or (by[k] as PortFighter).side == (by[e["on"]] as PortFighter).side:
			continue
		var hits: Array = (by[k] as PortFighter).blows.attacks.get(str(int(o[4])), {}).get("hits", [])
		if hits and hits.all(func(h: Dictionary) -> bool: return int(h["damage"]) == 0):
			var other := e.duplicate()
			other["by"] = k
			other["motion"] = int(o[4])
			other["flown"] = true
			if _again_by(other, all, by, OS.has_environment("TELL")):
				print("     the list names %s; it was the missile of %s" % [e["by"], k])
				return true
	return false


## One hit by the striker e["by"]. Tries both halves of the round and each part of the blow, and keeps what fits best. tell: print the comparison.
func _again_by(e: Dictionary, all: Array, by: Dictionary, tell: bool) -> bool:
	var n := int(e["n"])
	var striker: PortFighter = by[e["by"]]
	var a: PortFighter = by[e["on"]]
	var attack: Dictionary = striker.blows.attacks.get(str(int(e["motion"])), {})
	var best := {}
	var hits: Array = attack.get("hits", [])
	var missile: bool = hits and hits.all(func(h: Dictionary) -> bool: return int(h["damage"]) == 0)
	if missile:                                          # the movement only sends one off: its numbers are not here, this push fits what was seen
		hits = [hits[0].merged({back = 0.5, up = 30, damage = 4, power = e["loss"]}, true)]
	for hit: Dictionary in hits:
		for half in 2:
			var one := _try(e, all, by, striker, a, attack, hit, half)
			if not best or one.wrong < best.wrong or one.wrong == best.wrong and one.off < best.off:
				best = one
	if not best:
		print("%d: %s has no attack %d" % [n, e["by"], e["motion"]])
		return false
	var least: int = best.least
	var most: int = best.most
	var fits: bool = e["loss"] >= least and (e["loss"] <= most or e["loss"] <= int(most * 1.4)) or e["loss"] == e["hp"] and most >= e["hp"]
	var good: bool = fits and best.wrong == 0 and best.off < 15
	if not tell and not good:
		return false
	print("%d: %s hits %s for %d (%d to %d%s), then %s: %d rounds, %d not the same, place off %.2f at most%s" % [n, e["by"], e["on"], e["loss"], least, most, ", critical" if e["loss"] > most else ", a missile" if missile else "", best.act, best.rounds, best.wrong, best.off, "" if fits else "  THE LOSS DOES NOT FIT"])
	for l: String in best.lines:
		print("     ", l)
	return good


## Where he is at the end of this half, before the blow: as he went on before.
func _put(a: PortFighter, before: Array, was: Array, half: int) -> void:
	var goes: bool = before and before[4] == was[4]
	a.at = Vector3(was[0], was[1], was[2])
	a.heading = was[3]
	if goes:
		a.at += (a.at - Vector3(before[0], before[1], before[2])) * (half + 1) / 2
	a.moves.now = int(was[4])
	a.moves.time = was[5] + half + 1
	a.hurt = PortFighter.FLINCHES if a.moves.now in [PortFighter.FLINCH, PortFighter.FLINCH + 50] else PortFighter.WELL
	if a.hurt:
		a.moves.time = minf(a.moves.time, 0)


## One such try: {least, most: the loss with the lowest and highest dice, act, rounds, wrong: rounds that differ, off: cm, lines}.
func _try(e: Dictionary, all: Array, by: Dictionary, striker: PortFighter, a: PortFighter, attack: Dictionary, hit: Dictionary, half: int) -> Dictionary:
	var n := int(e["n"])
	var out := {act = "", rounds = 0, wrong = 0, off = 0.0, lines = []}
	var hp := int(e["hp"])
	var x: Dictionary = all[n]
	var guards := int(_of(all[n - 1], e["on"])[4]) == PortFighter.GUARD
	for edge: float in [0.0, 0.9999]:
		PortHarm.luck = func() -> float: return edge
		var d := PortHarm.damage(striker.values, a.values, attack, hit, PortHarm.GUARDED if guards else PortHarm.OPEN, int(e["row"][0]))
		out["least" if edge == 0 else "most"] = d.damage if not d.missed else PortHarm.damage(striker.values, a.values, attack, hit.merged({bits = int(hit["bits"]) | PortHarm.SURE}, true), PortHarm.GUARDED if guards else PortHarm.OPEN, int(e["row"][0])).damage
	PortHarm.luck = func() -> float: return 0.5
	a.defeated = false
	a.untouchable = false
	a.shown = true
	a.on_ground = true
	a.push.state = PortThrow.GROUND
	a.push.speed = Vector3.ZERO
	a.hits = [[int(e["row"][0]), 75.0], [0, 0.0], [0, 0.0]]
	a.values.record["hp"] = hp if e["loss"] < hp else 1
	var from := _of(x, e["by"])
	var then := _of(all[n - 1], e["by"])
	striker.at = Vector3(from[0], from[1], from[2]).lerp(Vector3(then[0], then[1], then[2]), 0.0 if half else 0.5)
	_put(a, _of(all[maxi(n - 2, 0)], e["on"]), _of(all[n - 1], e["on"]), half)
	if e.has("flown"):                                   # where the missile came from is not recorded: it is taken from the way the hit one went
		var here := _of(x, e["on"])
		var there := _of(all[mini(n + 1, all.size() - 1)], e["on"])
		var went := Vector3(there[0] - here[0], 0, there[2] - here[2]) if there else Vector3.ZERO
		if went.length() > 1:
			striker.at = a.at - went.normalized() * 100
		a.done_at = PortFighter.clock                    # a missile hits behind everybody's round
	else:
		a.done_at = -1.0
	a.news.clear()
	a.take(striker, hit, attack)
	var act: int = a.news[-1].get("act", 0)
	out.act = ["nothing", "a flinch", "a fall", "a broken guard"][act] if e["loss"] < hp else "defeat"
	if not act:                                          # he goes on with what he was doing: only the push can be seen
		var there := _of(x, e["on"])
		if not Vector2(there[0] - a.at.x, there[2] - a.at.z).length() < 40:
			out.wrong = 1
		return out
	a.slide(_others(all, by, e["on"], n, half))
	if not a.hurt:
		out.act = "nothing, too many in a row"
		return out
	for m in range(n, mini(all.size(), n + 90)):
		var o := _of(all[m], e["on"])
		if not o or m > n and o[6] < _of(all[m - 1], e["on"])[6]:
			break
		if m > n + 1 and e["loss"] >= hp and _turns(_of(all[m - 2], e["on"]), _of(all[m - 1], e["on"]), o):       # the defeated was hit again in the air: no HP show it, his way does
			break
		for h in 2:
			if m == n and h <= half or int(all[m].get("halts", 0)) & 1 << h:
				continue
			a.suffer()
			a.slide(_others(all, by, e["on"], m, h))
		if m == n and half:                              # what comes of it is seen from the next round on
			continue
		if not a.hurt:
			break
		var off := Vector3(o[0], o[1], o[2]).distance_to(a.at)
		var same := a.moves.now == int(o[4]) and absf(a.moves.time - o[5]) < 0.05 and absf(angle_difference(a.heading, o[3])) < 0.05
		out.rounds += 1
		out.wrong += int(not same)
		out.off = maxf(out.off, off)
		if OS.has_environment("TELL") or not same and out.wrong < 5:
			out.lines.append("%d: %.1f %.1f %.1f  %.2f, %d %.2f | %.1f %.1f %.1f  %.2f, %d %.2f" % [m, a.at.x, a.at.y, a.at.z, a.heading, a.moves.now, a.moves.time, o[0], o[1], o[2], o[3], o[4], o[5]])
	return out


## His way along the ground turns by more than 30 degrees from one record to the next.
func _turns(a: Array, b: Array, c: Array) -> bool:
	var before := Vector2(b[0] - a[0], b[2] - a[2])
	var now := Vector2(c[0] - b[0], c[2] - b[2])
	return before.length() > 2 and now.length() > 2 and absf(before.angle_to(now)) > PI / 6


## Where everybody else is in this half round: [place, radius, fighter].
func _others(all: Array, by: Dictionary, but: String, n: int, half: int) -> Array:
	var out := []
	for k: String in by:
		var o := _of(all[n], k)
		var was := _of(all[n - 1], k)
		if k != but and o and was:
			out.append([Vector3(was[0], was[1], was[2]).lerp(Vector3(o[0], o[1], o[2]), 1.0 if half else 0.5), (by[k] as PortFighter).wide, by[k]])
	return out
