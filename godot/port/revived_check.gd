extends "res://port/fight_rules_check.gd"
## Jack falls while a companion leads, and is brought back by a thing: the computer has to lead him again:  -s port/revived_check.gd


## The lead goes to the companion, Jack falls and is gone, then he comes back.
func _go() -> void:
	await process_frame
	var f := _fight()
	f.played = PortPlayed.open(f, f._state, data)
	f.step()
	var jack := _one(f, 1)
	f.played.hand(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0])
	tell("a companion leads: Jack has a script", jack.brain != null, true)
	jack.values.record["hp"] = 0
	jack.defeated = true
	jack.shown = false
	f.bring_back(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 1)[0])
	tell("he is back", [jack.shown, jack.defeated, jack.alone], [true, false, false])
	tell("and has a script again", jack.brain != null, true)
	var from := jack.at
	var acts := false
	for i in 900:
		f.step()
		acts = acts or jack.striking or jack.at.distance_to(from) > 50
	tell("within 15 seconds he does something", acts, true)
	f.free()
	_where()
	print("revived_check: %d WRONG" % wrong)
	quit(int(wrong > 0))


## A companion falls somewhere: he comes back where he began the fight, or, when somebody stands there, at the nearest free one of the places 150 to 169, and as a new fighter.
func _where() -> void:
	var f := _fight()
	var mine: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0]
	var a := mine.actor as PortFighter
	var foe := _one(f, GOBLIN)
	var began := f.spot_of(mine.place)
	var weight := a.push.weight
	for who: String in ["nobody", "an enemy", "a defeated enemy"]:
		for o in f.fighters:                             # all of them out of the way
			if o.actor != a:
				o.actor.at = began[0] + Vector3(9000, 0, 9000)
		foe.at = began[0] if who != "nobody" else foe.at
		foe.defeated = who == "a defeated enemy"
		a.at = began[0] + Vector3(300, 0, 300)
		a.heading = began[1] + 1.0
		a.target = foe
		a.counted = [3, 2]
		a.hits[0] = [4, 50.0]
		a.taken.count = 7
		a.values.record["hp"] = 0
		a.defeated = true
		a.shown = false
		f.bring_back(mine)
		var should: Array = began
		if who == "an enemy":
			var spare := range(150, 170).map(func(n: int) -> Array: return f._ground.entry(n)).filter(func(x: Array) -> bool: return x and Vector2(x[0].x - foe.at.x, x[0].z - foe.at.z).length() >= a.wide + foe.wide)
			spare.sort_custom(func(x: Array, y: Array) -> bool: return x[0].distance_squared_to(began[0]) < y[0].distance_squared_to(began[0]))
			should = spare[0]
		tell("where he began stands %s: he comes back at %s" % [who, "the nearest free place" if who == "an enemy" else "it"],
			[Vector2(a.at.x - should[0].x, a.at.z - should[0].z).length() < 1, absf(wrapf(a.heading - should[1], -PI, PI)) < 0.01], [true, true])
	tell("he aims at nobody, and his hits count from none", [a.target == null, a.counted, a.hits[0][0], a.taken.count], [true, [0, 0], 0, 0])
	tell("he is as heavy as before", a.push.weight, weight)
	var jack := _one(f, 1)
	foe.taken.by = a
	foe.given.by = a
	foe.taken.damage = 42
	foe.target = a
	jack.given.by = foe
	jack.orders.lasting = [[1, a], [2, foe]]
	jack.orders.timed = [[3, a, 20]]
	a.leaves()
	tell("departed fighter is forgotten without removing orders", [foe.target == null, foe.taken.by == null, foe.given.by == null, foe.taken.damage, jack.given.by == foe, jack.orders.lasting, jack.orders.timed], [true, true, true, 42, true, [[1, null], [2, foe]], [[3, null, 20]]])
	a.defeated = true
	foe.taken.by = a
	f.bring_back(mine)
	tell("reviving a reused fighter cannot restore an old attacker", [a.shown, foe.taken.by == null], [true, true])
	f.free()
