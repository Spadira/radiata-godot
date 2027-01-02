extends "res://port/auto_combo_check.gd"
## The computer leads Jack: he never stands about for three seconds while he could strike, also when a companion is ill and nearly down, whom he cannot heal:  -s port/auto_stand_check.gd

const LENGTHS := [[3], [0, 1], [2, 4, 6], [5, 5, 0, 1], [1, 0, 1, 0, 1]]
const ROUNDS := 1200               # for each combo: 20 seconds
const LONGEST := 180.0             # rounds he may stand
const LEAST := 5                   # combos of one or two blows in that time; with two hands a blow takes longest


## Plays and gives [longest time he stood, combos begun]. need: the companion is poisoned and has a tenth of her HP.
func _watch(x: Array, mate: PortFight.Fighter, need: bool) -> Array:
	var a := x[1].actor as PortFighter
	var out := [0.0, 0]
	var was := false
	for i in ROUNDS:
		for o: PortFight.Fighter in [x[1], x[2]]:
			o.values.record["hp"] = o.values.most_hp()
		mate.values.record["hp"] = maxi(mate.values.most_hp() / (10 if need else 1), 1)
		mate.actor.effects.ailment = PortEffects.POISONED if need else PortEffects.WELL
		a.volty.points = 0
		x[0].step()
		out[0] = maxf(out[0], a.brain.eager._stands)
		out[1] += int(a.striking and not was)
		was = a.striking
	return out


## All kinds of weapon, combos of one to five blows, a companion who needs nothing and one who needs help.
func _stands() -> void:
	for need: bool in [false, true]:
		var x := _led()
		var mate: PortFight.Fighter = x[0].fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0]
		mate.actor.shown = true
		for kind in 4:
			var long := 0.0
			var few := 1000
			var told := []
			for combo: Array in LENGTHS:
				_give(x, _weapon(kind + 1), combo)
				var got := _watch(x, mate, need)
				told.append(got)
				long = maxf(long, got[0])
				if combo.size() < 3:
					few = mini(few, got[1])
			print("  kind %d: %s" % [kind + 1, told])
			var who := "weapon of kind %d, companion %s" % [kind + 1, "in need" if need else "well"]
			tell(who + ": his script lives", x[1].actor.brain.fault, false)
			tell(who + ": stands three seconds", long > LONGEST, false)
			tell(who + ": short combos in 20 seconds are enough", few >= LEAST, true)
		x[0].free()


## The first weapon of this kind.
func _weapon(kind: int) -> int:
	var all := PortFightData.new(data)
	return range(1, 700).filter(func(n: int) -> bool: return int(all.thing(n).get("weapon", {}).get("sort", 0)) == kind)[0]


## The ways into it: a companion poisoned, or at 40 or 25 of 100 HP, before the first round; an ambush; against a person; and Jack left to the computer because the player leads the companion, auto battle off, and back again.
func _ways() -> void:
	for way: Array in [["poisoned before", 100, true, false, LARGE], ["at 40 before", 40, false, false, LARGE], ["at 25 before", 25, false, false, LARGE], ["ambush, poisoned", 25, true, true, LARGE], ["against a person, poisoned", 25, true, false, 3]]:
		var f := _fight([way[4]], way[3])
		PortExtras.lead_others = true
		f.played = PortPlayed.open(f, f._state, data)
		var jack: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 1)[0]
		var mate: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0]
		f.played.set_auto(true, true)
		_lives(way[0] + ", auto battle", f, jack, mate, way)
		f.played.set_auto(false, true)
		f.played.hand(mate, true)
		_lives(way[0] + ", the player leads the companion", f, jack, mate, way)
		f.played.set_auto(true, true)
		_lives(way[0] + ", auto battle leads the companion", f, jack, mate, way)
		f.played.hand(jack, true)
		_lives(way[0] + ", the lead is back with Jack", f, jack, mate, way)
		f.free()


## Plays 15 seconds: does Jack strike, and never stand for three?
func _lives(what: String, f: PortFight, jack: PortFight.Fighter, mate: PortFight.Fighter, way: Array) -> void:
	var a := jack.actor as PortFighter
	var long := 0.0
	var blows := 0
	var faults := 0
	var was := false
	for i in 900:
		for o in f.fighters:
			o.values.record["hp"] = o.values.most_hp()
		mate.values.record["hp"] = maxi(mate.values.most_hp() * int(way[1]) / 100, 1)
		if way[2]:
			mate.actor.effects.ailment = PortEffects.POISONED
		a.volty.points = 0
		f.step()
		long = maxf(long, a.brain.eager._stands)
		faults += int(a.brain.fault or mate.actor.brain != null and mate.actor.brain.fault)
		blows += int(a.striking and not was)
		was = a.striking
	tell(what + ": strikes, stands three seconds, faults", [blows > 2, long > LONGEST, faults], [true, false, 0])


## He is confused, from the first round on or later: whom he goes for is left to chance, but he goes. Each kind of weapon.
func _dazed() -> void:
	for from: int in [0, 300]:
		for kind in 4:
			var f := _fight([LARGE, LARGE])
			PortExtras.lead_others = true
			f.played = PortPlayed.open(f, f._state, data)
			f.played.set_auto(true, true)
			var x := [f, f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 1)[0]]
			_give(x, _weapon(kind + 1), [0, 1])
			var a := x[1].actor as PortFighter
			var long := 0.0
			var ill := 0
			var blows := 0
			var was := false
			for i in from + 900:
				for o in f.fighters:
					o.values.record["hp"] = o.values.most_hp()
				a.volty.points = 0
				if i >= from and (i - from) % 300 == 0:
					a.effects._take(PortEffects.CONFUSED, PortEffects.LENGTH[PortEffects.CONFUSED])
				f.step()
				if i >= from:
					long = maxf(long, a.brain.eager._stands)
					ill += int(a.effects.ailment == PortEffects.CONFUSED)
					blows += int(a.striking and not was)
				was = a.striking
			print("  kind %d, confused from round %d for %d rounds: stands %d, combos %d" % [kind + 1, from, ill, long, blows])
			tell("weapon of kind %d, confused from round %d: confused, strikes, stands over a second" % [kind + 1, from], [ill > 300, blows > 3, long > 60], [true, true, false])
			f.free()


## The last means: his script stands in a state without end and is not sent either. He strikes past it, and the script goes on afterwards.
func _past_the_script() -> void:
	var x := _led()
	_give(x, _weapon(1), [0, 1])
	var a := x[1].actor as PortFighter
	var b := a.brain
	var long := 0.0
	var made := 0
	for i in ROUNDS:
		for o: PortFight.Fighter in [x[1], x[2]]:
			o.values.record["hp"] = o.values.most_hp()
		a.volty.points = 0
		b.eager._next = INF
		b.timer[0] = 1000.0                              # of his guard
		if b.state != 5 and not a.striking and not a.plan:
			b._again = false
			b._go((b._word(8) >> 16) - 1, 5)
		x[0].step()
		long = maxf(long, b.eager._stands)
		made = maxi(made, a.made)
	tell("a script that stands for ever: blows of his combo", made, 2)
	tell("a script that stands for ever: stands three seconds", long > LONGEST, false)
	x[0].free()


## A fault of any kind, here help for nobody: the script begins anew and he strikes again.
func _after_a_fault() -> void:
	var x := _led()
	_give(x, _weapon(1), [0, 1])
	var a := x[1].actor as PortFighter
	var faults := 0
	var blows := 0                                       # begun after a fault, one for each at most
	var waits := false
	for i in ROUNDS:
		for o: PortFight.Fighter in [x[1], x[2]]:
			o.values.record["hp"] = o.values.most_hp()
		a.volty.points = 0
		if i % 300 == 0:
			a.brain.remembered = null
			a.brain._attack(105)
			faults += int(a.brain.fault)
			waits = true
		x[0].step()
		if waits and a.striking and a.made == 1 and i % 300 > 60:
			blows += 1
			waits = false
	tell("help for nobody is a fault, and he strikes after each", [faults, blows], [4, 4])
	x[0].free()


## Everything, then the verdict.
func _go() -> void:
	await process_frame
	_stands()
	_ways()
	_dazed()
	_past_the_script()
	_after_a_fault()
	print("auto_stand_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
