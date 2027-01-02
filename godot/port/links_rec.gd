extends SceneTree
## A link of the original against ours: links_rec.gd -- FIGHT.json LINK.json [LINK.json ..]
## FIGHT.json is the recording of the fight (who, room), LINK.json a recording in which Jack begins a link (tools: see docs/_links.md).
## The party is put where it stood when the link began; then our rule runs, two rounds for each recorded one. Compared: when each member
## leaves the ground, how long he flies, where he lands, and how long the sign holds the fight: these count. Where and how turned they
## stand under the sign counts only for all together: where an enemy was between two recorded rounds is not known, and one round more or less turns a leaping one by 30 degrees.
## The enemies do nothing; they are put where they were in every round, so that they stand in the way as they did.
## TELL=1 in the environment prints places round by round.

const PARTY := ["2#0", "3#0", "8#0"]
const LOOKED := 100                # recorded rounds after the beginning
const NEAR := 12.0                 # units a place under the sign may differ before it is told
const LANDS := 40.0                # units a landing may differ: those who are pushed aside in the air by an enemy come down 20 to 35 off
const TURN := 0.2                  # radians
const OTHERWISE := 7               # so many of the 27 members may stand or look otherwise under the sign
const ROUNDS := 4                  # rounds of ours a moment may differ
const LEADS := 1                   # rounds our members are ahead of the recorded ones: ours leave the ground in round 1, those in 2

var _wrong := 0
var _otherwise := 0                # members of all links so far that stand or look otherwise under the sign


## Arguments: the recorded fight, then one or more recorded links. Prints one line for each and the number of things that are wrong.
func _init() -> void:
	PortFight.recorded_rate = true                       # the recordings ran 60 pictures a second, with the turning in a leap set right for it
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
		_one(data, fight, rec, args[i].get_file())
	if _otherwise > OTHERWISE:
		_bad("%d members stand otherwise under the sign" % _otherwise)
	print("%d WRONG" % _wrong)
	if _wrong:
		quit(1)
		return
	OS.kill(OS.get_process_id())


## Counts and prints one thing that is wrong.
func _bad(what: String) -> void:
	_wrong += 1
	print("   WRONG: " + what)


## Plays one recorded link with our rule and compares it (see the head of this file). `r` the recorded fight, `rec` the link with its rounds.
func _one(data: String, r: Dictionary, rec: Dictionary, name: String) -> void:
	var rounds: Array = rec["rounds"]
	var first := -1
	for i in rounds.size():
		if rounds[i] and int(rounds[i]["link"]):
			first = i
			break
	if first < 1:
		print("%s: no link in the recording" % name)
		_wrong += 1
		return
	for i in range(first - 1, mini(rounds.size(), first + LOOKED + 1)):
		var frame: Variant = rounds[i]
		if not frame is Dictionary or not frame.get("foes") is Dictionary:
			_bad("%s: missing frame or foes at %d" % [name, i])
			return
		for k: String in PARTY + ["1#0"]:
			if not r.who.has(k) or not frame.get(k) is Array or frame[k].size() < 6:
				_bad("%s: missing party data for %s at %d" % [name, k, i])
				return
	var order := []
	var clothes := {}
	for k: String in r["who"]:
		var o: Dictionary = r["who"][k]
		order.append({who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(o["place"]), 20, int(o["bits"])]})
		clothes[int(k.get_slice("#", 0))] = int(o["clothes"])
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))), order, [1], 1, clothes, false)
	var by := {}
	var everybody: Array = []
	var jack := fight.led.actor as PortFighter
	var was: Dictionary = rounds[first - 1]
	for f in fight.fighters:
		var a := f.actor as PortFighter
		var k := "%d#%d" % [f.id, f.copy]
		everybody.append(a)
		by[k] = a
		if f.side == 0:
			a.leads = a == jack
			if a != jack and a.brain:
				a.brain.fault = true
			var o: Array = was[k]
			a.at = Vector3(o[0], o[1], o[2])
			a.heading = o[3]
			a.wish_heading = o[3]
			a._find_ground()
			a.note(true)
		else:                                            # what the enemies did is not played again: they are put where they were in every round
			a.brain = null
			a.shown = was["foes"].has(k) and was["foes"][k][3] > 0
			if a.shown:
				a.at = Vector3(was["foes"][k][0], was["foes"][k][1], was["foes"][k][2])
				a.note(true)
	jack.gauge = 100
	jack.target = null
	for i in 3:
		fight.step()
	var link := int(rec["link"])
	if OS.has_environment("TELL"):
		print("jack ", jack.at, " ", jack.heading, " recorded ", was["1#0"], " members ", PARTY.map(func(k: String) -> Array: return [by[k].at, was[k]]))
	if not fight.links.begin(jack, link, everybody):
		fight.free()
		_bad("%s: our rule refuses link %d" % [name, link])
		return
	if OS.has_environment("TELL"):
		for k: String in PARTY:
			print(k, " leaps ", jack.link.leaps.get(by[k], []), " place ", fight.links.place(jack.link, jack.link.members.find(by[k])), " walls ", by[k]._walls_between(Vector2(by[k].at.x, by[k].at.z), Vector2(fight.links.place(jack.link, jack.link.members.find(by[k]))[0].x, fight.links.place(jack.link, jack.link.members.find(by[k]))[0].z)))
	# The recording: when each one is back on the ground, when nothing moves.
	var landed := {}
	var ours := {}
	var up := {}
	var stalls := {}                                     # member -> rounds in the air in which the recording did not move at all
	var still: Array = []
	var last := first + LOOKED
	for i in range(first, mini(last, rounds.size())):
		var x: Dictionary = rounds[i]
		var same := true
		for k: String in PARTY:
			if absf(x[k][1] - rounds[first - 1][k][1]) > 5:
				if not up.has(k):
					up[k] = (i - first) * 2
			elif up.has(k) and not landed.has(k):
				landed[k] = (i - first) * 2
			if x[k][5] != rounds[i - 1][k][5] or x[k][0] != rounds[i - 1][k][0]:
				same = false
			elif up.has(k) and not landed.has(k) and x[k][1] == rounds[i - 1][k][1]:
				stalls[k] = int(stalls.get(k, 0)) + 2          # the game itself stood for a moment (it loads something): not part of the rule
		if same and landed.size() == up.size():
			still.append((i - first) * 2)
	var held_from := -1
	var held_for := 0
	var high := {}
	var stood := {}
	var told := []
	var later := 0                                       # members that stand or look otherwise under the sign: told here, counted for all links together
	var lands_off := {}                                  # how far from the recorded landing he comes down, units
	for t in LOOKED * 2:
		var now: Array = rounds[mini(first + (t + LEADS) / 2, rounds.size() - 1)]["1#0"]      # Jack is pushed about by the enemies: he is put where he was
		jack.at = Vector3(now[0], now[1], now[2])
		jack.heading = now[3]
		jack.wish_heading = now[3]
		var foes: Dictionary = rounds[mini(first + (t + LEADS) / 2, rounds.size() - 1)]["foes"]
		for k: String in foes:
			if by.has(k) and by[k].shown:
				by[k].at = Vector3(foes[k][0], foes[k][1], foes[k][2])
		fight.step()
		if fight.links.held > 0:
			if held_from < 0:
				held_from = t
			held_for += 1
		for k: String in PARTY:
			var a: PortFighter = by[k]
			if absf(a.at.y - was[k][1]) > 5:
				if not high.has(k):
					high[k] = t
			elif high.has(k) and not ours.has(k):
				ours[k] = t
				var there: Array = rounds[mini(first + int(landed.get(k, 0)) / 2, rounds.size() - 1)][k]
				lands_off[k] = Vector2(a.at.x - there[0], a.at.z - there[2]).length()
			if OS.has_environment("TELL") and t % 6 == 0 and t < 130 and first + t / 2 < rounds.size():
				var o: Array = rounds[first + t / 2][k]
				print(t, " ", k, " ours ", a.at.snappedf(1), " step ", jack.link.how[a].step if jack.link else -1, " speed ", snappedf(jack.link.how[a].speed, 0.01) if jack.link else 0.0, " state ", a.state(), " h ", snappedf(a.heading, 0.01), " | recorded ", [o[0], o[2]], " m", o[4], " h ", snappedf(o[3], 0.01))
			if fight.links.held > 0:                         # where he stands while the sign is shown
				stood[k] = [a.at, a.heading]
	if not still:
		print("%s, link %d: the fight never stood in the recording (somebody was thrown or ailing first?); landings %s, ours %s" % [name, link, landed, ours])
		fight.free()
		return
	var end: Dictionary = rounds[first + int(still[-1]) / 2]
	if OS.has_environment("TELL"):
		print("jack in the end ", jack.at, " ", jack.heading, " recorded ", end["1#0"], " places ", range(1, 4).map(func(i: int) -> Variant: return fight.links.place(jack.link, i)[0] if jack.link else null), " recorded ", PARTY.map(func(k: String) -> Array: return end[k]))
	for k: String in PARTY:
		var o: Array = end[k]
		var mine: Array = stood.get(k, [Vector3.INF, 0.0])
		var off := Vector2(mine[0].x - o[0], mine[0].z - o[2]).length()
		var turn := absf(wrapf(mine[1] - o[3], -PI, PI))
		var flies: int = int(landed.get(k, -1)) - int(up.get(k, 0)) - int(stalls.get(k, 0))          # rounds in the air, recorded (two rounds to a record)
		var flies_ours: int = int(ours.get(k, -1)) - int(high.get(k, 0))
		told.append("%s rises %d (ours %d), flies %d (ours %d), lands %.0f off; under the sign %.0f off and %.0f degrees" % [k.get_slice("#", 0), up.get(k, -1), high.get(k, -1), flies, flies_ours, lands_off.get(k, -1.0), off, rad_to_deg(turn)])
		if absi(flies - flies_ours) > ROUNDS:
			_bad("%s: %s is %d rounds in the air, ours %d" % [name, k, flies, flies_ours])
		if absi(int(up.get(k, 0)) - int(high.get(k, 0))) > ROUNDS:
			_bad("%s: %s leaves the ground in round %d, ours in %d" % [name, k, up.get(k, -1), high.get(k, -1)])
		if float(lands_off.get(k, INF)) > LANDS:
			_bad("%s: %s lands %.0f from the recorded place" % [name, k, lands_off.get(k, -1.0)])
		if off > NEAR or turn > TURN:
			later += 1
			_otherwise += 1
	var theirs_from: int = (still[0] if still else -1) - int(stalls.values().max() if stalls else 0)
	print("%s, link %d from recorded round %d: %s; the fight stands from %d for %d rounds (ours from %d for %d); %d stand otherwise under the sign" % [name, link, first, "; ".join(told), theirs_from, still.size() * 2, held_from, held_for, later])
	if absi(theirs_from - held_from) > ROUNDS + 2 or absi(still.size() * 2 - held_for) > ROUNDS:
		_bad("%s: the sign holds the fight from %d for %d, ours from %d for %d" % [name, theirs_from, still.size() * 2, held_from, held_for])
	fight.free()
