extends "res://port/minds_check.gd"
## What becomes of cross and square pressed before or during a flinch, of cross in a combo, and of the stick on guard:  -s port/pad_clocks_check.gd


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_guard_after()
	_cross_before()
	_cross_twice()
	_squares()
	_in_the_stop()
	_how_long_it_stops()
	_worked_in_the_stop()
	_takes_back()
	_on_guard()
	_into_a_volty_blow()
	_stick_and_camera()
	print("pad_clocks_check: %d WRONG" % wrong)
	quit(int(wrong > 0))


## A fight, and Jack in it with a gauge for some volty blows.
func _jack_ready() -> Array:
	var x := _ready_fight()
	var me := _one(x[0], 1)
	me.volty.put(50)
	return [x[0], me]


## Begins a flinch and lets `rounds` of it pass.
func _flinch(f: PortFight, me: PortFighter, rounds: int) -> void:
	me._be_hurt(PortHarm.FLINCHES, 0, 0.0, false)
	for i in rounds:
		f.step()


## Until he is well again.
func _until_well(f: PortFight, me: PortFighter) -> void:
	for i in 300:
		if not me.hurt:
			return
		f.step()
	tell("he gets well", false, true)


## Cross held from the middle of the flinch: its four rounds are over when he is well, and the guard never begins later than for a cross pressed then.
func _guard_after() -> void:
	var took := []
	var waits := []
	for early: bool in [true, false]:
		var x := _jack_ready()
		var f: PortFight = x[0]
		var me: PortFighter = x[1]
		_flinch(f, me, 6)
		f.cross = early
		_until_well(f, me)
		f.cross = true
		f.step()
		waits.append(me._delay)
		var n := 1
		while n < 60 and me.moves.now != PortFighter.GUARD:
			f.step()
			n += 1
		took.append(n)
		f.free()
	print("rounds until the guard: held through the flinch %d, pressed after it %d" % took)
	tell("rounds cross still has to be held after the first one", waits, [0, 3])
	tell("the guard begins no later", took[0] <= took[1], true)


## Cross tapped before the hit: the first cross afterwards is a guard, no dodge.
func _cross_before() -> void:
	var x := _jack_ready()
	var f: PortFight = x[0]
	var me: PortFighter = x[1]
	f.cross = true
	f.step()
	f.cross = false
	for i in 3:
		f.step()
	_flinch(f, me, 20)
	_until_well(f, me)
	f.cross = true
	var dodged := false
	for i in 30:
		f.step()
		dodged = dodged or me.dodging or me._dodge != PortFighter.NONE
	tell("cross before the hit and one after it: dodges, guards", [dodged, me.moves.now == PortFighter.GUARD], [false, true])
	f.free()


## Cross tapped at the very end of the flinch and once more after it: twice, so a dodge.
func _cross_twice() -> void:
	var x := _jack_ready()
	var f: PortFight = x[0]
	var me: PortFighter = x[1]
	_flinch(f, me, 6)
	f.cross = true
	f.step()
	f.cross = false
	f.step()
	var in_flinch := me.hurt == PortFighter.FLINCHES
	tell("in the flinch the first cross is noted", [in_flinch, me._again > 0], [true, true])
	f.free()


## Square before the hit is lost, and so is one whose six rounds run out in the flinch, held or not: no volty blow afterwards (PadBrain_Update).
func _squares() -> void:
	for how: Array in [["before the hit", 2, false], ["in the flinch and held", 0, true], ["in the flinch and let go", 0, false]]:
		var x := _jack_ready()
		var f: PortFight = x[0]
		var me: PortFighter = x[1]
		if how[1]:
			f.square = true
			for i in int(how[1]):
				f.step()
		_flinch(f, me, 6)
		if not how[1]:
			f.square = true
			f.step()
		f.square = how[2]
		_until_well(f, me)
		var blow := false
		for i in 60:
			f.step()
			blow = blow or me.plan and me.planned == PortVolty.BLOW or me.striking and me.made == PortVolty.BLOW
		tell("square %s: a volty blow afterwards" % how[0], blow, false)
		f.free()


## Cross in a combo takes the wish for the next blow back, but not as the second of a dodge, not with square for a volty attack, and not where a guard is forbidden.
func _takes_back() -> void:
	var left := []
	for how: Array in [[0, false, 0], [5, false, 0], [0, true, 0], [0, false, 0x10]]:      # rounds left for a dodge, square too, what is forbidden
		var me := PortFighter.new()
		me._follows = true
		me._again = how[0]
		me.forbidden = how[2]
		me._press_of_cross(true, how[1])
		left.append(me._follows)
	tell("cross in a combo, as the second of a dodge, with square, a guard forbidden: the next blow is still wanted", left, [false, true, true, true])


## On guard with the stick pushed he walks away from it, and guards again when it is let go. Where he may not walk the stick turns him.
func _on_guard() -> void:
	for fast: bool in [false, true]:
		var before := PortFighter.quick
		PortFighter.quick = fast
		var x := _jack_ready()
		var f: PortFight = x[0]
		var me: PortFighter = x[1]
		f.cross = true
		for i in 20:
			f.step()
		var seen := [me.moves.now == PortFighter.GUARD]
		var was := me.at
		f.stick = Vector2(0, 1)
		for i in 40:
			f.step()
		seen.append_array([me.state(), me.at.distance_to(was) > 100])
		f.stick = Vector2.ZERO
		for i in 90:
			f.step()
		seen.append(me.moves.now == PortFighter.GUARD)
		f.forbidden = 8
		was = me.at
		var looked := me.heading
		f.stick = Vector2(1, 0) if absf(angle_difference(me.heading, f.angle + PI + PI / 2)) > 0.5 else Vector2(0, 1)
		for i in 40:
			f.step()
		seen.append_array([me.moves.now == PortFighter.GUARD, me.at.distance_to(was) < 1, absf(angle_difference(me.heading, looked)) > 0.4])
		tell("guards; stick: walks, far; let go: guards; may not walk: guards, stays, turns%s" % (" (quick turning)" if fast else ""), seen, [true, 2, true, true, true, true, true])
		f.free()
		PortFighter.quick = before


## A volty blow in a combo glides in like the blow it stands in for, the blow behind it by the places of the combo too, and one behind the last blow not at all.
func _into_a_volty_blow() -> void:
	for combo: Array in [[0, 1, 2], [0, 0, 1], [0]]:
		var x := _jack_ready()
		var f: PortFight = x[0]
		var me: PortFighter = x[1]
		me.blows.combo = combo
		me.target = null
		me._wish_to_strike()
		var took := []
		var due := []
		for volty: bool in [true, false]:
			var made := me.made
			for i in 200:
				if me._may_ask or not me.striking:
					break
				f.step()
			me._wish_to_strike(volty)
			for i in 200:
				if me.made != made or not me.striking:
					break
				f.step()
			if me.striking:
				took.append([me.planned == PortVolty.BLOW, absf(me.moves.time)])
				due.append([volty, me.blows.glide(combo[made - 1], combo[made]) if made < combo.size() else 0.0])
		tell("combo %s: a volty blow, and one behind it if there is any; rounds they glide in" % [combo], took, due)
		f.free()


## Behind a turn by hand Homing waits two seconds, or until the stick has moved by more than 20 of 90 within a picture of the original, which is two rounds.
func _stick_and_camera() -> void:
	var out := []
	for by: float in [15.0, 5.0]:
		var c := PortFightCamera.new()
		c.wait = PortFightCamera.AFTER_HAND
		for i in 3:
			c._sticks = [maxf(i - 2, 0) * by, maxf(i - 1, 0) * by]
			c._home(null, 1.0, i * by)
		out.append(c.wait == 0.0)
	tell("the stick pushed by 15 and by 5 in a round: Homing turns again", out, [true, false])


## A hit says how long the world stands, with its own round; a picture has two rounds, and one that is not whole any more is no halt (Module_Update).
func _how_long_it_stops() -> void:
	var stands := []
	for says: float in [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0, 12.0]:
		var x := _jack_ready()
		var f: PortFight = x[0]
		f.still = PortFight.halt_of(says)
		var was := PortFighter.clock
		var n := 0
		for i in 20:
			f.step()
			if PortFighter.clock != was:
				break
			n += 1
		stands.append(n)
		f.free()
	tell("rounds the world stands behind a hit of 1, 2, 3, 4, 5, 6, 8, 10, 12", stands, [0, 0, 2, 2, 4, 4, 6, 8, 10])


## Who is bound works stick and buttons: a push while the world stands does not count for it, neither then nor behind it (the pad notes the stick of every round).
func _worked_in_the_stop() -> void:
	var worked := []
	for stops: bool in [false, true]:
		var x := _jack_ready()
		var f: PortFight = x[0]
		var me: PortFighter = x[1]
		me.effects._take(PortEffects.BOUND, INF)
		f.step()
		if stops:
			f.still = 5
		f.stick = Vector2(1, 0)
		f.cross = true
		for i in 8:
			f.step()
		worked.append(roundi(me.effects._shaken))
		f.free()
	tell("bound, stick and cross pushed: in the fight, in the stop", worked, [2, 0])
	var orders := PortFightOrders.new()
	for i in 2:
		orders.shake_room(PackedInt64Array([1, 514, 1057360530, 0, 1092616192, 0, 0, 0]))
	tell("the room is told to swing twice: one swing", orders.quake._swings[PortShot.ROOM_SWINGS].size(), 1)
	_swings_to_its_end()


## Figure 4136 (script 1) lets room and camera swing without an end, waits ten pictures, ends both and is gone. That it strikes somebody
## meanwhile changes nothing: its script does not ask.
func _swings_to_its_end() -> void:
	var x := _jack_ready()
	var f: PortFight = x[0]
	var orders := PortFightOrders.new()
	f.missiles.noises.shakes = orders
	var shaker := f.missiles.send(x[1], {figure = 4136, t = 0, angles = [0, 0, 0], blow = 0, add = 0, script = 1, solid = 0})
	var swung := 0
	for i in 40:
		f.step()
		if i == 3:
			shaker.landed = 1
		if orders.quake._swings[PortShot.ROOM_SWINGS]:
			swung += 1
	var left := orders.quake._swings.map(func(all: Array) -> int: return all.size())
	tell("the room swung, rounds", swung, 11)
	tell("then nothing swings and the figure is gone", [left, f.missiles.all.size()], [[0, 0, 0], 0])
	f.free()


## During the short stop after a hit nothing is remembered: a tap inside it is lost, a button still held at its end counts.
func _in_the_stop() -> void:
	for held: bool in [false, true]:
		var x := _jack_ready()
		var f: PortFight = x[0]
		var me: PortFighter = x[1]
		_flinch(f, me, 3)
		f.still = 6
		f.cross = true
		for i in 3:
			f.step()
		f.cross = held
		for i in 4:
			f.step()
		tell("cross in the stop after a hit, %s: noted" % ("still held at its end" if held else "a tap"), me._again > 0, held)
		f.free()
