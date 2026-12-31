extends "res://port/hits_check.gd"
## How the ill walk and stand, who drops his orders when his leader is out, burning while a thing is used, and the number of a healing:  -s port/ill_walk_check.gd
## Each line holds what Motion_Walk, Motion_Stand, MotionRules_LeaveStop, Leader_StopFollowers, Fighter_HurtByBlaze and Fighter_GainHp of the game do.

const E := preload("res://port/effects.gd")      # the names of the ailments
const LONG := 1000.0               # an ailment that lasts through a test, rounds


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_numbers()
	_ways()
	_opening()
	_changes_while_walking()
	_no_first_step()
	_every_set()
	_begins()
	_held()
	_hits_all()
	_orders()
	_uses()
	_healed()
	print("ends: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Gives him an ailment that is at work at once.
func _ill(a: PortFighter, which: int) -> void:
	a.effects.cure()
	if which:
		a.effects._take(which, LONG)
		a.effects.lasted = 100


## Leads him for so many rounds with the stick pushed all the way, or let go. Returns the movements he made, each once as long as it lasted, and the way he made, cm.
func _led(a: PortFighter, rounds: int, pushed: bool) -> Array:
	var seen: Array[int] = []
	var was := a.at
	for i in rounds:
		a.lead(Vector2(0, -1) if pushed else Vector2.ZERO, 0.0, [])
		if seen.is_empty() or seen[-1] != a.moves.now:
			seen.append(a.moves.now)
	return [seen, a.at.distance_to(was)]


## Walks, halts and stands with each ailment: first Jack, whose set has neither a first step nor one to halt, then Ganz, who has all.
func _numbers() -> void:
	var x := _made()
	for a: PortFighter in [x[1], x[2]]:
		var jack: bool = a == x[1]
		for row: Array in [[E.WELL, 0, 1], [E.BLAZING, 50, 1], [E.CONFUSED, 100, 1], [E.POISONED, 0, 51], [E.CURSED, 150, 51]]:
			_ill(a, E.WELL)
			_led(a, 200, false)
			_ill(a, row[0])
			var stood: Array = _led(a, 60, false)[0]
			var g: int = row[1]
			var on: Array = _led(a, 90, true)[0]
			var off: Array = _led(a, 120, false)[0]
			var who := "%s, ailment %d: " % ["Jack" if jack else "Ganz", row[0]]
			tell(who + "stands in", stood[-1], row[2])
			on.erase(row[2])
			tell(who + "sets out with", on.slice(0, 3), [g + 3, g + 4, g + 3] if jack else [g + 2, g + 3, g + 4])
			off = off.filter(func(n: int) -> bool: return not n in [g + 3, g + 4])
			var last: Array = [row[2]] if jack else [off[0], row[2]]      # after his last step he stands as he last did
			tell(who + "comes to a halt with", off, last)
			if not jack:
				tell(who + "the last step is one of his group", off[0] in [g + 5, g + 6], true)
	x[0].free()


## The way of the cursed: Jack makes 2.33 cm in a round where he usually makes 8. Taken from the movements he runs through, so that no wall can hold him.
func _ways() -> void:
	var x := _made()
	var a: PortFighter = x[1]
	var ways := []
	for which: int in [E.WELL, E.CURSED]:
		_ill(a, which)
		_led(a, 60, true)
		var way := 0.0
		var rounds := 0.0
		for n: int in _led(a, 90, true)[0].slice(0, 2):
			way += a.moves.moves[n].way_at(a.moves.moves[n].length).distance_to(a.moves.moves[n].way_at(0))
			rounds += a.moves.moves[n].length
		ways.append(snappedf(way / rounds, 0.01))
	tell("Jack's way in a round, well and cursed", ways, [8.0, 2.33])
	x[0].free()


## An ailment changes the walk only when its sign has appeared: 40 rounds for a curse, at once for fire and for what he has brought along.
func _opening() -> void:
	var x := _made()
	var a: PortFighter = x[1]
	for row: Array in [[E.CURSED, 42], [E.CONFUSED, 27], [E.POISONED, 40], [E.BLAZING, 0]]:
		a.effects.cure()
		a.effects._take(row[0], LONG)
		var n := 0
		while n < 100 and (not a.effects.has_method("at_work") or a.effects.call("at_work") == E.WELL):
			a.effects.tick()
			n += 1
		tell("ailment %d: rounds until it is at work" % row[0], n, row[1])
	a.effects.cure()
	a.effects.begin(a, 0, E.CURSED)
	a.effects.tick()
	a.effects.tick()
	_led(a, 60, true)
	tell("a curse he has brought along: walks at once in", a.moves.now >= 153, true)
	x[0].free()


## The ailment begins and ends in the middle of a walk: the half step is made to its end, then comes the other half in the other group.
func _changes_while_walking() -> void:
	var x := _made()
	var a: PortFighter = x[2]
	_ill(a, E.WELL)
	_led(a, 60, true)
	var half := a.moves.now
	_ill(a, E.CURSED)
	var on: Array = _led(a, 60, true)[0]
	tell("cursed while he walks", on.slice(0, 2), [half, 157 - half])
	half = a.moves.now
	_ill(a, E.WELL)
	on = _led(a, 60, true)[0]
	tell("well again while he walks", on.slice(0, 2), [half, 157 - half])
	x[0].free()


## A mistake of the game: the usual group has a first step, the wanted one none. Who stands does not get off the spot, who walks already goes on.
func _no_first_step() -> void:
	var x := _made()
	var a: PortFighter = x[2]
	a.moves.moves = a.moves.moves.duplicate()
	a.moves.moves.erase(52)
	_ill(a, E.WELL)
	_led(a, 200, false)
	_ill(a, E.BLAZING)
	var r := _led(a, 60, true)
	tell("no first step in the wanted group: movements and way", [r[0], snappedf(r[1], 0.1)], [[1], 0.0])
	_ill(a, E.WELL)
	_led(a, 60, true)
	_ill(a, E.BLAZING)
	tell("the same, when he walks already", _led(a, 90, true)[0][-1] in [53, 54], true)
	x[0].free()


## Nobody is left without a movement: every set, every ailment, walks and stands again. Counts the sets that have the walk of the cursed.
func _every_set() -> void:
	var x := _made()
	var a: PortFighter = x[2]
	var mine := a.moves.moves
	var some: Variant = mine[PortFighter.STAND]
	var files := DirAccess.get_files_at(data.path_join("battle/moves"))
	var sets := 0
	var cursed := 0
	var stuck := {}
	var lost := []
	for file in files:
		if not "_3_" in file:
			continue
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/moves").path_join(file)))
		var has := {}
		for n: String in table:
			if n.is_valid_int():
				has[int(n)] = mine.get(int(n), some)
		if not has.has(PortFighter.STAND) or not has.has(PortFighter.LEFT):
			continue
		sets += 1
		cursed += int(has.has(153) or has.has(154))
		a.moves.moves = has
		for which: int in [E.WELL, E.BLAZING, E.CONFUSED, E.POISONED, E.CURSED]:
			_ill(a, E.WELL)
			a.moves.begin(PortFighter.STAND)
			_led(a, 30, false)
			_ill(a, which)
			_led(a, 30, false)
			var on: Array = _led(a, 60, true)[0]
			var off: Array = _led(a, 240, false)[0]
			if a.moves.now % 50 in [1]:
				if not on.any(func(n: int) -> bool: return n % 50 in [3, 4]):
					stuck[file] = true
			else:
				lost.append([file, which, on, off])
	a.moves.moves = mine
	print("    %d sets that walk, %d with a walk of the cursed; not off the spot: %s" % [sets, cursed, stuck.keys()])
	tell("sets with the walk of the cursed", cursed, 217)
	tell("who does not stand again", lost.slice(0, 3), [])
	tell("sets that do not get off the spot (no first step in the wanted group)", stuck.size(), 9)
	x[0].free()


## Poison takes its first HP 180 rounds after its cloud is there, then every 180; a confused one led by a script gets his target by chance when the sign is there and not before,
## and a paralyzed one is slow from then on. How long an ailment lasts counts from the first round.
func _begins() -> void:
	var x := _made()
	var a: PortFighter = x[2]
	a.effects._take(E.POISONED, INF)
	var at := []
	for n in 600:
		var had: int = a.values.record["hp"]
		a.effects.tick()
		if a.values.record["hp"] < had:
			at.append(n + 1)
	tell("poison: rounds in which HP are lost", at, [219, 399, 579])
	a.effects.cure()
	a.brain = PortBrain.new()
	a.target = null
	a.effects._take(E.CONFUSED, E.LENGTH[E.CONFUSED])
	var chosen := 0
	var over := 0
	for n in 1300:
		a.effects.tick()
		chosen = n + 1 if a.target and not chosen else chosen
		over = n + 1 if not a.effects.ailment and not over else over
	tell("confused: round of the target by chance, round of the end", [chosen, over], [27, 1200])
	a.brain = null
	a.effects._take(E.PARALYZED, E.LENGTH[E.PARALYZED])
	var slow := 0
	over = 0
	for n in 1000:
		a.effects.tick()
		slow = n + 1 if a.effects.slow() and not slow else slow
		over = n + 1 if not a.effects.ailment and not over else over
	tell("paralyzed: slow from, over in", [slow, over], [31, 900])
	x[0].free()


## Ice, stone and ropes hold somebody only when they are there, and then in the pose he has just then; he cannot strike from the first round on. Freed he goes over into standing.
func _held() -> void:
	for row: Array in [["ice", E.FROZEN, 15], ["stone", E.PETRIFIED, 19], ["ropes", E.BOUND, 26]]:
		var x := _made()
		var a: PortFighter = x[1]
		_led(a, 40, true)
		a.effects._take(row[1], LONG)
		var last := 0
		var struck := false
		for n in 60:
			var was := [a.moves.now, a.moves.time, a.at]
			a.effects.tick()
			a.lead(Vector2(0, 1), 0, [], n == 3)
			struck = struck or a.striking or a.plan != a.NO_PLAN
			last = n + 1 if was != [a.moves.now, a.moves.time, a.at] else last
		tell("%s: last round in which he moves, has he struck" % row[0], [last, struck], [row[2] - 1, false])
		tell("%s: stands stiff in the middle of a step" % row[0], a.stance() in [3, 4], true)
		a.effects.cure()
		_led(a, 30, false)
		tell("%s: freed he stands" % row[0], a.stance(), 1)
		a._be_hurt(PortHarm.FLINCHES, 0, 0, false)
		a.effects._take(row[1], LONG)
		for n in 200:
			a.effects.tick()
			a.suffer()
			if n == row[2]:
				last = a.moves.now
		tell("%s: struck he stays stiff in the flinch" % row[0], [a.state(), a.moves.now == last, a.moves.now != 1], [8, true, true])
		a.effects.cure()
		tell("%s: and is well again after it" % row[0], a.hurt, 0)
		x[0].free()


## A confused one hits everybody only when that is at work; what he shoots does so from the first round on.
func _hits_all() -> void:
	var x := _made()
	var a: PortFighter = x[2]
	a.effects._take(E.CONFUSED, LONG)
	tell("confused just now: his blows meet everybody, his missiles do", [a.effects.strikes_all(), a.effects.shoots_all()], [false, true])
	for n in 27:
		a.effects.tick()
	tell("27 rounds later", [a.effects.strikes_all(), a.effects.shoots_all()], [true, true])
	x[0].free()


## The leader turns to stone or falls: nobody of his side keeps an order. Not when it is another one, and not in another ailment.
func _orders() -> void:
	for row: Array in [["leader to stone", 1, E.PETRIFIED, false], ["leader bound", 1, E.BOUND, true], ["the friend to stone", 2, E.PETRIFIED, true], ["leader falls", 1, E.DEFEATED, false]]:
		var x := _made()
		var friend: PortFighter = x[2]
		friend.orders._give(PortOrders.BE_BAIT, null)
		var who: PortFighter = x[row[1]]
		if row[2] == E.DEFEATED:
			who.die()
		else:
			who.effects._take(row[2], LONG)
		tell("%s: the friend keeps his order" % row[0], friend.orders.has(PortOrders.BE_BAIT), row[3])
		x[0].free()


## Who burns shows that it hurts, but not while he uses a thing.
func _uses() -> void:
	var x := _made()
	var a: PortFighter = x[1]
	_led(a, 200, false)
	a.set("uses_thing", true)
	tell("burning while he uses a thing: breaks it off", a.smart(), false)
	a.stop()
	a.hurt = PortFighter.WELL
	a.set("uses_thing", false)
	tell("burning else", a.smart(), true)
	x[0].free()


## A healing shows 9999 at most, also when he has all his HP.
func _healed() -> void:
	var x := _made()
	var a: PortFighter = x[1]
	a.values.record["hp"] = 100
	a.effects.gain(99999)
	a.effects.gain(5)
	tell("healed by 99999, then by 5 with all HP: numbers and HP", [a.news[-2].damage, a.news[-1].damage, a.values.record["hp"]], [9999, 5, a.values.most_hp()])
	x[0].free()
