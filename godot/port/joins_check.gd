extends SceneTree
## Who joins or leaves in the middle of a fight, rushes, and guards and vanishing within an attack: riders of beaten mounts, calls for help, the Tsuchinoko, the Metal Tortoise, Aphelion.
## godot --headless -s port/joins_check.gd

const ORC := 1128                  # on a mount as variant 1
const BUBU := 1136                 # rushes
const TORTOISE := 1049             # vanishes with movement 27
const TSUCHINOKO := 1005
const BITES := 1022                # a usual creature with a script
const APHELION := 162
const HELPERS := {1022: [26, 1022], 1023: [26, 1023], 1051: [28, 1020], 1105: [29, 1090], 1133: [28, 1135], 1089: [29, 1134], 1063: [27, 1063], 1064: [28, 1064], 239: [29, 1170], 290: [26, 1084]}      # who calls -> [movement, who comes]
const MOUNTED := {1128: 1, 1132: 1, 202: 1, 247: 1, 216: 1 | 1 << 12}      # who -> third word of the order
const WALLS := [["107", 3607.0, -15.0, 1547.0, 270.0, false], ["105", 1286.0, -5.0, -947.0, 45.0, true]]      # room, place, direction, does a wall stop a rush of 200 cm: the first is a wall of a third floor, the second one met from behind
const MOUNTED_MODEL := 3           # their figure with the mount

var data := ProjectSettings.globalize_path("res://").path_join("../data")
var wrong := 0                     # faults found


## The tree has to stand first; then _run().
func _initialize() -> void:
	_run.call_deferred()


## All of it.
func _run() -> void:
	var only := OS.get_cmdline_user_args()               # -- _aphelion = only this part
	if only:
		call(only[0])
		OS.kill(OS.get_process_id())
		return
	for who: int in MOUNTED:
		_rider(who)
	for who: int in HELPERS:
		_calls(who)
	_variants()
	_led()
	_places()
	_walls()
	_rush()
	_vanishes()
	_dumpling()
	_aphelion()
	_minds()
	_everybody()
	_glides()
	print("joins_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## One line; false counts as a fault.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = got == should
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## Guards call one of their own variant when it is 1, else one of variant 0: [level, most HP] of who comes.
func _variants() -> void:
	for who: int in [1063, 1064]:
		var got := {}
		var should := {}
		var numbers := PortFightData.new(data)
		for variant: int in [0, 1, 2]:
			var made := _fight(who, 1 | variant << 16)
			var f: PortFight = made[0]
			var row: Array = f.lasting._all["joins"]["%d_3_1" % (who + 386)][str(HELPERS[who][0])][0]
			var new := f.joins.bring(f.fighters[1], row, [[], 0])
			var record := numbers.record(who, int(variant == 1))
			got[variant] = [new.id, new.variant, int(new.values.record["level"]), new.values.most_hp()]
			should[variant] = [who, int(variant == 1), int(record["level"]), PortFightValues.of(numbers, who, int(variant == 1), [], {}).most_hp()]
			f.free()
		print("       level and HP by variant of the caller: %s" % got)
		tell("%d of variant 0, 1, 2 calls [who, variant, level, HP]" % who, got, should)


## Jack against one of these, who does nothing by himself: [fight, Jack, him]. bits: third word of the order.
func _fight(who: int, bits := 1, thinks := false, room := "142", model := 0) -> Array:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % room)))
	var f := PortFight.new(data)
	root.add_child(f)
	f.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	var s := PortState.new()
	s.party = [[1, false]]
	f.begin(data, Mods.new("", false), PortGround.open(info), [{who = who, copy = 0, words = [1 | (1 if thinks else PortFight.NO_SCRIPT) << 16, model << 16, bits]}], [1], 1, {}, false, s)
	var jack := f.led.actor as PortFighter
	jack.unhurt = true
	for o in f.fighters:
		if o.id == who:
			return [f, jack, o.actor as PortFighter]
	return []


## Lets him begin this movement as an attack.
func _begin(a: PortFighter, movement: int) -> void:
	a.stop()
	a._strike(movement - 25, 0)


## The mount is beaten: the rider gets off, the mount goes, the fight goes on until the rider is beaten too.
func _rider(who: int) -> void:
	var made := _fight(who, MOUNTED[who], false, "142", MOUNTED_MODEL)
	var f: PortFight = made[0]
	var mount: PortFighter = made[2]
	for i in 60:
		f.step()
	mount.values.record["hp"] = 0
	mount.die()
	var over := 0
	var came := -1
	for i in 600:
		f.step()
		over |= f.end.step(f)
		if came < 0 and f.fighters.size() == 3:
			came = i
	tell("%d: a rider gets off after the fall, the fight is not over meanwhile" % who, [f.fighters.size(), came > 200, over], [3, true, 0])
	if f.fighters.size() < 3:
		f.free()
		return
	var rider := f.fighters[2]
	var a := rider.actor as PortFighter
	tell("    his number, side, HP, attacks of his own", [rider.id, rider.side, int(rider.values.record["hp"]) == rider.values.most_hp(), a.brain != null, a.returning], [who, 1, true, true, false])
	tell("    the mount is gone", [mount.shown, mount.gone], [false, true])
	a.die()
	for i in 600:
		f.step()
	tell("    beaten too, the fight is won", f.end.step(f) & 0xf00, PortFightEnd.WON)
	f.free()


## A fight against a leader is over with him, whoever he has called: they are of his side and lead nobody (Cmdd0_FighterAct).
func _led() -> void:
	var made := _fight(1022, 1 | 1 << 4)
	var f: PortFight = made[0]
	var caller := f.fighters[1]
	f.end = PortFightEnd.new([[8, 0], [5, 0], [0, 0]])
	var one := f.joins.bring(caller, [0, 1022, 1, 20, 1], [[], 0])
	tell("the caller leads, the one he calls does not", [caller.leads, one.side, one.leads], [true, 1, false])
	(caller.actor as PortFighter).values.record["hp"] = 0
	(caller.actor as PortFighter).die()
	var over := 0
	for i in 900:
		f.step()
		over = f.end.step(f)
		if over:
			break
	tell("the leader is beaten: won, though the other one stands", [over & 0xf00, (one.actor as PortFighter).defeated], [PortFightEnd.WON, false])
	f.free()


## A call: who comes, fades in unharmed, then fights; not when there are enough of them.
func _calls(who: int) -> void:
	var room := "61" if who == 1089 else "142"
	var made := _fight(who, 1, false, room)
	var f: PortFight = made[0]
	var a: PortFighter = made[2]
	for i in 30:
		f.step()
	_begin(a, HELPERS[who][0])
	var first := -1
	for i in 400:
		f.step()
		if first < 0 and f.fighters.size() > 2:
			first = i
			var n := f.fighters[2].actor as PortFighter
			tell("%d calls %d: he cannot be hit or aimed at yet" % [who, HELPERS[who][1]], [f.fighters[2].id, n.untouchable, n.returning], [HELPERS[who][1], true, true])
	if first < 0:
		tell("%d calls" % who, "nobody comes", "somebody")
		f.free()
		return
	var new := f.fighters[2].actor as PortFighter
	tell("    then he fights, on the caller's side, and leaves no thing", [new.untouchable, new.returning, new.brain != null, f.fighters[2].side, f.fighters[2].joined], [false, false, true, 1, true])
	for k in 12:
		_begin(a, HELPERS[who][0])
		for i in 400:
			f.step()
			for o in f.fighters:
				if o.side and o.actor != a:
					(o.actor as PortFighter).brain = null
	print("       in the end there are %d on his side" % f.joins.living(1))
	tell("    no more than there may be", f.joins.living(1) <= 11, true)
	f.free()


## Where somebody new appears: at a part of his caller, or at a free place of the room; and the number he gets.
func _places() -> void:
	var made := _fight(APHELION, 1, false, "18f")
	var f: PortFight = made[0]
	var jack: PortFighter = made[1]
	var a: PortFighter = made[2]
	for i in 30:
		f.step()
	a.at += Vector3(300, 0, 100)
	a.heading = 1.0
	var part := ""                                       # any part of his that is not at his feet
	for n in a._is.size():
		for name: String in ["LOOK", "Head", "HEAD", "Bip01 Head"]:
			if a.moves.numbered(name) == n:
				part = name
	if part:
		var on := PortBlows._back(a._is[a.moves.numbered(part)].origin)
		tell("at a part: 80 cm lower, not ahead (heights grow downwards)", (f.joins._at_part(a, part)[0] - on).round(), Vector3(0, 80, 0))
	else:
		tell("a part to appear at", part, "one")
	tell("a part he has not: from the middle of the room", f.joins._at_part(a, "no such part")[0], Vector3(0, 80, 0))
	var g := f._ground
	var first := []
	for n in range(160, 170):
		if first.is_empty():
			first = g.entry(n)
	a.target = null
	var same := true
	for i in 12:
		same = same and f.joins.free_place(4, a) == first
	tell("nearest to nobody: always the first place", same, true)
	var throws := [0]
	var before := PortHarm.luck
	PortHarm.luck = func() -> float:
		throws[0] += 1
		return 0.5
	var counts := []
	for which: int in [1, 2, 3]:
		throws[0] = 0
		f.joins.free_place(which, a)
		counts.append(throws[0])
	PortHarm.luck = before
	tell("random numbers for places round the hall, round him, both", counts, [19, 9, 29])
	jack.shown = false
	var wide := a.wide
	a.wide = 1e6
	tell("the caller is in the way of the one he calls", f.joins.bring(f.fighters[1], [0, 1022, 1, 20, 1], [[], 0]) == null, true)
	jack.shown = true
	a.at.x += 5e6
	tell("he needs room for his own body, not for the caller's", f.joins.bring(f.fighters[1], [0, 1022, 1, 20, 1], [[], 0]) != null, true)
	a.wide = wide
	f.joins.bring(f.fighters[1], [0, 1022, 1, 20, 1], [[], 0])
	f.fighters[-2].copy = 5
	f.fighters[-1].copy = 1
	var third := f.joins.bring(f.fighters[1], [0, 1022, 1, 20, 1], [[], 0])
	tell("the third gets the lowest number not in use", third.copy if third else -1, 0)
	f.free()


## Which walls stop a rush: those of the floor he stands on and of the floor under the place ahead, no others.
func _walls() -> void:
	for w: Array in WALLS:
		var a := PortFighter.new()
		a.ground = PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % w[0]))))
		a.at = Vector3(w[1], w[2], w[3])
		a.heading = deg_to_rad(w[4])
		tell("room %s, a rush towards %.0f degrees is stopped" % [w[0], w[4]], PortLasting.wall_ahead(a, 200.0), w[5])


## A rush: again and again until it hits, a wall is near, or four times are over.
func _rush() -> void:
	var made := _fight(BUBU)
	var f: PortFight = made[0]
	var jack: PortFighter = made[1]
	var a: PortFighter = made[2]
	for i in 30:
		f.step()
	jack.at = a.at + Vector3(0, 0, 3000)
	for ahead: int in [0, 1]:
		var way := 0.0                                   # the direction with most room, then one with a wall close by
		for k in 72:
			a.heading = k * TAU / 72
			if PortLasting.wall_ahead(a, 1500.0 if ahead == 0 else 190.0) == (ahead == 1):
				way = a.heading
				break
		a.heading = way
		a.wish_heading = way
		if ahead == 1 and not PortLasting.wall_ahead(a, 190.0):
			var spot := a.at
			for step in 100:                             # up to a wall
				a.at += Vector3(sin(way), 0, cos(way)) * 20
				if PortLasting.wall_ahead(a, 150.0):
					break
			print("       walked %.0f cm to a wall" % spot.distance_to(a.at))
		var back := 0
		var before := -1.0
		a.target = null
		_begin(a, 25)
		for i in 300:
			f.step()
			if a.moves.now == 25 and a.moves.time < before:
				back += 1
			before = a.moves.time
			if a.moves.now != 25:
				break
		tell("the rush %s goes back" % ["in the open", "before a wall"][ahead], back, [3, 0][ahead])
	f.free()


## The Metal Tortoise is taken away whole: nothing is got for it, and the fight is over.
func _vanishes() -> void:
	var made := _fight(TORTOISE)
	var f: PortFight = made[0]
	var a: PortFighter = made[2]
	for i in 30:
		f.step()
	_begin(a, 27)
	f.step()
	f.step()
	tell("the Metal Tortoise begins to vanish: can be aimed at", a.aimable(), false)
	for i in 120:
		f.step()
	tell("it is away, whole, not defeated", [a.shown, a.gone, a.defeated, int(a.values.record["hp"]) > 0], [false, true, false, true])
	tell("the fight is won", f.end.step(f) & 0xf00, PortFightEnd.WON)
	f.free()


## The Tsuchinoko: poisoned it fights; cured it gives a dumpling and leaves.
func _dumpling() -> void:
	var made := _fight(TSUCHINOKO, 0x611, true)
	var f: PortFight = made[0]
	var jack: PortFighter = made[1]
	var a: PortFighter = made[2]
	var bag := func() -> int: return int(f.links.state.things.get(1, {}).get(PortBrain.DUMPLING, 0))
	for i in 600:
		f.step()
	tell("the Tsuchinoko is poisoned and stays", [a.effects.ailment, a.shown, bag.call()], [PortEffects.POISONED, true, 0])
	a.effects.cure()
	var n := 0
	while a.shown and n < 3000:
		f.step()
		n += 1
		jack.dodging = false
	for i in 200:
		f.step()
	tell("cured it gives a dumpling and leaves (after %.0f s)" % (n / 60.0), [a.shown, bag.call()], [false, 1])
	f.free()


## Points 191 to 194: a script that a link let go begins anew; the one of a frozen fighter goes on; bait has no hold on the confused; what flies counts for its side.
func _minds() -> void:
	var made := _fight(BITES, 1, true)
	var f: PortFight = made[0]
	var jack: PortFighter = made[1]
	var a: PortFighter = made[2]
	for i in 200:
		f.step()
	a.target = jack
	a.brain.remembered = jack
	a.brain.interrupt()
	tell("a script begins anew: mode, target, whom it noted, last hit", [a.brain.mode, a.target, a.brain.remembered, a.brain._since_taken], [-1, null, null, PortBrain.NEVER])
	for i in 60:
		f.step()
	tell("    and runs again", a.brain.mode >= 0, true)
	a.values.resist = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	a.effects.fall_ill(PortEffects.FROZEN, 1000, jack)
	for i in PortEffects.OPENS[PortEffects.FROZEN] + 2:        # until the ice is there he still moves (Freeze_Update)
		f.step()
	a.brain.timer[0] = 5000.0
	var at := a.at
	for i in 40:
		f.step()
	tell("frozen: his script goes on, he does not move", [a.effects.ailment == PortEffects.FROZEN, a.brain.timer[0] != 5000.0, a.at.distance_to(at) < 1.0], [true, true, true])
	a.effects.cure()
	a.brain._hurried = true
	a.effects.ailment = PortEffects.CONFUSED
	var chosen := {}
	jack.brain = PortBrain.new()
	jack.brain.marked = 5.0
	var third := f.enlist(data, Mods.new("", false), {who = 1019, copy = 0, words = [0, 0, 1]}, false)
	for i in 60:
		a.brain._set_target(jack)
		chosen[a.target] = true
	tell("confused he takes anybody, bait or not", [chosen.has(jack), chosen.has(third.actor)], [true, true])
	a.effects.cure()
	a.brain._set_target(third.actor)
	tell("    well again the bait has him", a.target == jack, true)
	f.free()
	made = _fight(TSUCHINOKO)
	f = made[0]
	jack = made[1]
	a = made[2]
	var before: int = f.links.flying.call(1)
	a.target = jack
	_begin(a, 28)
	var most := 0
	for i in 60:
		f.step()
		most = maxi(most, f.links.flying.call(1))
	tell("what he has shot counts for his side", [before, most], [0, 1])
	f.free()


## A movement that takes nobody out is broken off while he still glides into it: he stays in the fight.
func _glides() -> void:
	var made := _fight(1022, 1, false, "142", 1)
	var f: PortFight = made[0]
	var a: PortFighter = made[1]
	var out := []
	for back: float in [-4.0, -3.0, -2.5, -2.0, -1.5, -1.0, -0.5]:
		a.moves.begin(1)
		a.moves.time = back
		f.lasting.watch(f.led)
		a.moves.begin(3)                                 # he has no 2
		f.lasting.watch(f.led)
		if a.gone:
			out.append(back)
			a.gone = false
			a.shown = true
	tell("a glide broken off takes nobody out of the fight", out, [])
	f.free()


## Everybody whose attacks have rows of their own plays each of them once: he must be to be seen, to be hit and to be aimed at again behind it, but for those who leave.
func _everybody() -> void:
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/own_effects.json")))
	var sets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/sets.json")))
	var rows := {}                                       # set of movements -> its attacks with rows
	for list: String in ["moves", "bumps", "fades", "begins", "goes", "rushes", "skips"]:
		for file: String in all[list]:
			for m: String in all[list][file]:
				if int(m) >= 25 and int(m) <= 34:
					rows.get_or_add(file, {})[int(m)] = true
	var odd := []
	var played := 0
	for file: String in rows:
		var part := file.split("_")
		var who := int(part[0]) - (386 if int(part[0]) >= 1386 else 1082)
		var key: Array = sets.get(str(who), {}).get(part[2], [])
		if not key or int(key[0]):                       # a set for the walk or for other words of the fight
			continue
		var made := _fight(who, 1, false, "142", int(key[1]))
		if not made or made[0].fighters[1].moves != int(part[2]):
			odd.append("%s cannot be made" % file)
			if made:
				made[0].free()
			continue
		var f: PortFight = made[0]
		var a: PortFighter = made[2]
		for m: int in rows[file]:
			if all["leaves"].get(file, {}).has(str(m)) or not a.moves.has(m):
				continue
			for i in 30:
				f.step()
			(made[1] as PortFighter).values.record["hp"] = 500
			a.target = made[1]
			_begin(a, m)
			played += 1
			var n := 0
			while a.striking and n < 1500:
				f.step()
				n += 1
			for i in 40:
				f.step()
			if a.striking or not a.shown or not a.aimable() or a.passed_through() or a.clear < 1 or a.lets_through:
				odd.append("%s:%d after %d rounds: strikes %s, shown %s, aimable %s, passes %s, clear %.2f, lets through %s" % [file, m, n, a.striking, a.shown, a.aimable(), a.passed_through(), a.clear, a.lets_through])
		f.free()
	tell("%d attacks with rows of their own leave him as he was" % played, odd, [])


## Aphelion's guard from every side in movement 26, and movement 30: hits pass through, nobody aims at him, he comes back at one of the places nearest to his target.
func _aphelion() -> void:
	var made := _fight(APHELION, 1, false, "18f")
	var f: PortFight = made[0]
	var jack: PortFighter = made[1]
	var a: PortFighter = made[2]
	var spot := f._ground.entry(160)                     # where he comes back in the fight, on the floor of the hall
	a.at = spot[0]
	jack.at = spot[0] + Vector3(0, 0, 400)
	for i in 30:
		f.step()
	a.target = jack
	_begin(a, 26)
	var guards := []
	for i in 900:
		f.step()
		if a.moves.now != 26:
			break
		var now: bool = a.effects.has(97) and a.effects.much(76) >= 100
		if guards.is_empty() or guards[-1][1] != now:
			guards.append([int(a.moves.time), now])
	tell("he guards by himself from every side", guards.map(func(g: Array) -> bool: return g[1]), [false, true, false])
	print("       at the times ", guards)
	a.target = jack
	_begin(a, 30)
	var from := a.at
	var gone := []
	for i in 900:
		f.step()
		if a.moves.now != 30:
			break
		var now := [a.aimable(), a.passed_through(), a.clear < 0.5]
		if gone.is_empty() or gone[-1][1] != now:
			gone.append([int(a.moves.time), now])
	print("       [can be aimed at, hits pass, mostly faded] at the times ", gone)
	tell("he can be aimed at and hit again, and is whole", [a.aimable(), a.passed_through(), a.clear], [true, false, 1.0])
	tell("he was away meanwhile", gone.any(func(g: Array) -> bool: return g[1] == [false, true, true]), true)
	print("       he has moved %.0f cm" % from.distance_to(a.at))
	f.free()
