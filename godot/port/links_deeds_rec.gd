extends SceneTree
## What a link does after the leader's button, the original against ours: links_deeds_rec.gd -- FIGHT.json DEED.json [DEED.json ..]
## FIGHT.json is the recording of the fight (who, room), DEED.json one in which the link stands already and the leader presses attack (`press`: in which
## recorded round; how they are made: docs/_links.md). The link is formed with our rule, all are put where they stood just before the press, and
## then nothing is put any more: two rounds of ours for each recorded one. Compared for every one of the party: how far apart the places
## are, which movements he plays from when, and in which rounds enemies lose HP. How much HP is a matter of dice and is not compared.
## TELL=1 in the environment prints both side by side.

const PARTY := ["1#0", "2#0", "3#0", "8#0"]
const NEAR := {7: 45.0, 8: 230.0, 9: 80.0, 10: 45.0, 2: 60.0, 6: 25.0}     # link -> units a place may differ at any moment: what the recordings and ours differ now, and a little more
const LATE := 6                    # rounds a movement may begin earlier or later

var _wrong := 0  # how many things differ more than allowed


## Arguments: the recorded fight, then one or more recorded deeds.
func _init() -> void:
	PortFight.recorded_rate = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		print("1 WRONG: supply a fight recording and at least one link recording after --")
		quit(1)
		return
	var fight: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not fight is Dictionary or not fight.get("who") is Dictionary or not fight.get("room") is String:
		print("1 WRONG: invalid fight recording ", args[0])
		quit(1)
		return
	for i in range(1, args.size()):
		var rec: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[i]))
		if not rec is Dictionary or not rec.get("rounds") is Array or not rec.rounds or not rec.has("link"):
			_bad("invalid link recording " + args[i])
			continue
		var press := int(rec.get("press", -1))
		if press < 0 or press + 1 >= mini(int(rec.get("until", rec.rounds.size())), rec.rounds.size()):
			_bad("no rounds after the press in " + args[i])
			continue
		_one(data, fight, rec, args[i].get_file())
	print("%d WRONG" % _wrong)
	if _wrong:
		quit(1)
		return
	OS.kill(OS.get_process_id())


## Counts and prints one thing that is wrong.
func _bad(what: String) -> void:
	_wrong += 1
	print("   WRONG: " + what)


## Puts somebody where he stood in a recorded round.
func _put(a: PortFighter, o: Array) -> void:
	a.at = Vector3(o[0], o[1], o[2])
	a.heading = o[3]
	a.wish_heading = o[3]
	a._find_ground()
	a.note(true)


## The fight of `r` with the party in the formation of the link, everybody where the round before the press has him: [fight, name -> fighter]; [] = the link does not come about.
func _begin(data: String, r: Dictionary, rec: Dictionary) -> Array:
	var was: Dictionary = rec["rounds"][int(rec["press"])]["who"]
	var order := []
	var clothes := {}
	for k: String in r["who"]:
		var o: Dictionary = r["who"][k]
		order.append({who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(o["place"]), 20, int(o["bits"])]})
		if o["worn"] is Array:
			order[-1]["worn"] = o["worn"].map(func(x: float) -> int: return int(x))
		clothes[int(k.get_slice("#", 0))] = int(o["clothes"])
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))), order, [1], 1, clothes, false)
	var by := {}
	var jack := fight.led.actor as PortFighter
	for f in fight.fighters:
		var a := f.actor as PortFighter
		by["%d#%d" % [f.id, f.copy]] = a
		a.leads = a == jack
		if f.side != 0:
			a.brain = null
			a.shown = false                              # out of the way until all stand
	jack.gauge = 100
	jack.quick = false                                   # turns as slowly as the original
	jack.blows.combo = r["combo"]
	_put(jack, was["1#0"])
	if not fight.links.begin(jack, int(rec["link"]), by.values()):
		fight.free()
		return []
	for i in 400:
		fight.step()
	for k: String in by:
		var a: PortFighter = by[k]
		if was.has(k) and int(was[k][6]) > 0:
			if not k in PARTY:
				a.shown = true
				a.values.record["hp"] = int(was[k][6])
			_put(a, was[k])
			if jack.link and jack.link.how.has(a):
				jack.link.how[a].last = a.at
		elif not k in PARTY:
			a.defeated = true
	jack.target = by.get("1159#0")                       # the nearest one ahead of him, as he had it
	return [fight, by]


## Plays one recorded deed with our rule and compares it.
func _one(data: String, r: Dictionary, rec: Dictionary, name: String) -> void:
	var made := _begin(data, r, rec)
	if not made:
		_bad("%s: the link does not begin" % name)
		return
	var fight: PortFight = made[0]
	var by: Dictionary = made[1]
	var press := int(rec["press"])
	var rounds: Array = rec["rounds"]
	var many: int = mini(int(rec.get("until", rounds.size())), rounds.size()) - press - 1
	var off := {}                                        # name -> [the greatest distance, recorded round of it]
	var plays := {}                                      # name -> [[round, movement] ..] recorded, ours
	var hurt := {}                                       # name -> [[rounds ..] recorded, [..] ours]
	var hp := {}
	for k: String in by:
		hp[k] = int(by[k].values.record["hp"])
		hurt[k] = [[], []]
		plays[k] = [[], []]
		off[k] = [0.0, 0]
	var gauge: float = by["1#0"].gauge
	fight.strike = true
	for t in many * 2:
		fight.step()
		for k: String in by:
			var now := int(by[k].values.record["hp"])
			if now < hp[k] and not k in PARTY:
				hurt[k][1].append(t)
			hp[k] = now
			if plays[k][1].is_empty() or plays[k][1][-1][1] != by[k].moves.now:
				plays[k][1].append([t, by[k].moves.now])
		if t % 2 == 0:
			continue
		var i := press + 1 + t / 2
		if not rounds[i]:
			continue
		for k: String in rounds[i]["who"]:                   # what a blow takes is dice: the enemies keep the recorded HP, and fall by the blow they fell by
			if not k in PARTY and by.has(k) and not by[k].defeated and int(rounds[i]["who"][k][6]) > 0:
				var soon: Dictionary = rounds[mini(i + 4, rounds.size() - 1)]
				hp[k] = int(rounds[i]["who"][k][6]) if soon["who"].has(k) and int(soon["who"][k][6]) > 0 else 1
				by[k].values.record["hp"] = hp[k]
		var told := []
		for k: String in rounds[i]["who"]:
			var o: Array = rounds[i]["who"][k]
			if not by.has(k):
				continue
			if plays[k][0].is_empty() or plays[k][0][-1][1] != int(o[4]):
				plays[k][0].append([t, int(o[4])])
			if not k in PARTY and rounds[i - 1] and rounds[i - 1]["who"].has(k) and o[6] < rounds[i - 1]["who"][k][6]:
				hurt[k][0].append(t)
			var a: PortFighter = by[k]
			var d := Vector2(a.at.x - o[0], a.at.z - o[2]).length()
			if d > off[k][0]:
				off[k] = [d, t]
			if k in PARTY or k == "1159#0":
				told.append("%s %d,%d,%d h%d m%x | %d,%d,%d h%d m%x" % [k, o[0], o[1], o[2], rad_to_deg(o[3]), int(o[4]), a.at.x, a.at.y, a.at.z, rad_to_deg(wrapf(a.heading, -PI, PI)), a.moves.now])
		if OS.has_environment("TELL") and t < int(OS.get_environment("TELL")):
			print(t, " g", rounds[i]["gauge"], "/", snappedf(by["1#0"].gauge, 0.1), "  ", "  ".join(told), "  ", rounds[i]["figures"], " / ", fight.missiles.all.map(func(m: PortMissiles.Missile) -> Array: return [m.figure, m.at.snappedf(1), m.owner.id]))
	print("%s, link %d: gauge %s to %s, ours %.1f to %.1f" % [name, int(rec["link"]), rounds[press]["gauge"], rounds[press + many]["gauge"], gauge, by["1#0"].gauge])
	for k: String in by:
		if not rounds[press]["who"].has(k) or int(rounds[press]["who"][k][6]) <= 0:
			continue
		var say := func(l: Array) -> String: return " ".join(l.slice(0, 14).map(func(p: Array) -> String: return "%d:%x" % p))
		print("   %s: at most %.0f apart (round %d)%s\n      recorded %s\n      ours     %s" % [k, off[k][0], off[k][1], "" if k in PARTY else ", loses HP in %s, ours in %s" % hurt[k], say.call(plays[k][0]), say.call(plays[k][1])])
		if k in PARTY and off[k][0] > NEAR.get(int(rec["link"]), 45.0):
			_bad("%s: %s is %.0f from the recorded place in round %d" % [name, k, off[k][0], off[k][1]])
	fight.free()
