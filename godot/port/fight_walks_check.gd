extends "res://port/fight_rules_check.gd"
## Walking and choosing in fights, rule by rule:  -s port/fight_walks_check.gd
## The height of a place, a target without HP, how far flyers look, whom confused ones aim at, how far the player's target may be, the Guard Link, when the next blow may be asked for,
## the bar of the Volty gauge, the rest of a point in it, the picture of who has called, and that of the page Status.


## All of them.
func _go() -> void:
	await process_frame
	var f := _fight()
	for i in 5:
		f.step()
	var a := _one(f, 2)
	var foe := _one(f, GOBLIN)
	_to_a_place(a)
	_without_hp(a, foe)
	_flyer(a)
	_confused(f, a, foe)
	_far_and_high(f, a, foe)
	_guard_link(a)
	_stopped_combo(a)
	_end_of_a_blow(a)
	_bar(f)
	_rest_of_a_point()
	_picture_goes()
	_portrait_slides()
	print("fight_walks_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## He walks as fast to a place high above him as to one on his own height.
func _to_a_place(a: PortFighter) -> void:
	var paces := []
	for high: float in [0.0, -400.0]:
		a.walk_to(null, 1.0, 0.0, a.at + Vector3(0, high, 400), 0)
		a._follow_script(false, [])
		paces.append(snappedf(a._later[1], 0.001))
	tell("walking to a place: the same speed whatever its height", paces, [1.0, 1.0])
	a._goes = {}


## On his way to an attack he stops when the target has no HP left.
func _without_hp(a: PortFighter, foe: PortFighter) -> void:
	var was: int = foe.values.record["hp"]
	var left := []
	for hp: int in [was, 0]:
		foe.values.record["hp"] = hp
		a.target = foe
		a.aimed = foe
		a.plan = PortFighter.APPROACH
		a._arrived = false
		a._carry_out()
		left.append(a.plan == PortFighter.APPROACH)
	tell("on the way to an attack: goes on while the target has HP, else not", left, [true, false])
	foe.values.record["hp"] = was
	a.plan = PortFighter.NO_PLAN
	a.aimed = null


## Somebody 300 and 400 ahead, a little to one side: by how many degrees he goes round.
func _flyer(a: PortFighter) -> void:
	var goal := a.at + Vector3(0, 0, 1000)
	var was := a.flight
	var ground := a.ground.pieces
	a.ground.pieces = []                                 # no walls
	var turns := []
	for flies: bool in [false, true]:
		a.flight = PortFlight.new() if flies else null
		for far: float in [300.0, 400.0]:
			var to := a._around(goal, [[a.at + Vector3(10, 0, far), 40.0, null]], null)
			turns.append(roundi(absf(rad_to_deg(atan2(to.x - a.at.x, to.z - a.at.z)))))
	a.flight = was
	a.ground.pieces = ground
	tell("degrees to the side on foot, then flying", turns, [76, 34, 22, 0])


## Whom a confused one gets, and whom he gets when it is over.
func _confused(f: PortFight, a: PortFighter, foe: PortFighter) -> void:
	var jack := _one(f, 1)
	var around := [jack.around, a.around]
	jack.around = [jack, foe] as Array[PortFighter]
	var was := foe.hurt
	foe.hurt = PortFighter.LIES
	tell("he lies", foe.state(), 10)
	tell("the player's own may get one who lies, others not", [jack.effects.anybody(true) == foe, jack.effects.anybody() == null], [true, true])
	foe.hurt = was
	a.around = [jack, foe] as Array[PortFighter]
	a.brain = PortBrain.new()
	var got := []
	for back: bool in [false, true]:
		foe.returning = back
		a.target = jack
		a.effects._sees_clearly()
		got.append(a.target == foe)
	foe.returning = false
	a.brain = null
	jack.around = around[0]
	a.around = around[1]
	tell("after a confusion: the nearest enemy, but none who only comes back", got, [true, false])


## 1500 counts on the ground: one who is high up may be a little farther off.
func _far_and_high(f: PortFight, a: PortFighter, foe: PortFighter) -> void:
	var other := _one(f, 1)
	var was := [foe.at, other.at]
	a.heading = 0
	foe.at = a.at + Vector3(0, -285, 1494)
	other.at = a.at - Vector3(0, 0, 100)
	a.target = null
	a._kept = 0
	a._pick([other, foe])
	tell("one 1494 off and 285 up is found in front of him", a.target == foe, true)
	foe.at = was[0]
	other.at = was[1]


## In the Guard Link nobody strikes with the leader on the way to his place.
func _guard_link(a: PortFighter) -> void:
	var l := PortLinks.Link.new()
	l.number = PortLinks.GUARD
	var links := PortLinks.new()
	var may := []
	for step: int in [PortLinks.STAND, PortLinks.WALK, PortLinks.FOLLOW]:
		may.append(links._near_enough(l, a, {step = step, last = a.at}, 0))
	tell("Guard Link: strikes with the leader when he stands, walks, follows", may, [true, false, true])


## A blow guarded after the attack was over stops the next combo; the end of that attack wipes it.
func _stopped_combo(a: PortFighter) -> void:
	a.made = 0
	a._stopped = true
	a._strike(0, 0)
	var in_it := a._stopped
	a._drop_all()
	tell("stopped: still in the next combo, not behind it", [in_it, a._stopped], [true, false])


## The next blow may be asked for from where a blow begins, not again where one ends.
func _end_of_a_blow(a: PortFighter) -> void:
	var got := {}
	for n: int in a.blows.orders:
		var all: Array = a.blows.orders[n]
		for o: Array in all:
			if o[1] != PortBlows.BLOW or o[5] or all.filter(func(p: Array) -> bool: return p[0] == o[0]).size() > 1:
				continue
			a.moves.now = n
			a.moves.time = o[0]
			a.moves.ended = false
			a._may_ask = false
			a._blow_goes_on(o[0] - 0.01)
			got[o[3] == 255] = a._may_ask
	tell("the next blow may be asked for where one begins, where one ends", [got.get(false), got.get(true)], [true, false])


## The movement for a loss is played only when the gauge falls.
func _bar(f: PortFight) -> void:
	var show := PortFightShow.new()
	show.flat = PortFlat.open(data, "fight", null)
	var b := PortFightShow.Bar.new()
	b.who = f.led
	b.thing = show.flat.make(PortFightShow.PLAYER[0])
	for n: int in [2, 3, 6, 0xe, 0x10]:
		b.usual[n] = b.thing.part(n).colours.duplicate()
	var played := []
	for gauge: int in [40, 42, 30]:
		(f.led.actor as PortFighter).gauge = gauge
		b.thing.runs.clear()
		show._show_bar(b)
		played.append(b.thing.runs.values().any(func(r: Variant) -> bool: return is_same(r.move, show.flat.move(PortFightShow.VOLTY[0]))))
	tell("gauge 40, 42, 30: a loss is played", played, [false, false, true])


## A script that sets the gauge leaves no part of a point.
func _rest_of_a_point() -> void:
	var v := PortVolty.new()
	v.add(0.9)
	v.set_to(50)
	v.add(1.2)
	tell("0.9 of a point, then set to 50, then 1.2 more", v.now(), 51)


## Who has called: his picture fades from the round on in which it is told to.
func _picture_goes() -> void:
	var busts := PortBusts.new()
	var b := PortBusts.Bust.new()
	b.who = 2
	b.leaves = -1
	busts._all[0] = b
	busts.leave_of(2, 5.0, 0)
	tell("the picture of a call waits so many rounds", b.waits, 0.0)


## Page Status, another person: the picture goes out to one side, the new one comes in from the other, and it stands where it stood.
func _portrait_slides() -> void:
	var look := _Look.new()
	look.read(data, "menu")
	look.figure = look.put(0x32)
	look.figure.finish()
	look.figure.runs.clear()
	var piece := look.figure.part(3)
	var home := piece.at.x
	for back: bool in [false, true]:
		look.shown.clear()
		look._change(back)
		var ways := []
		for i in 30:
			look.step()
			var way := signf(piece.at.x - home) if not is_equal_approx(piece.at.x, home) else 0.0
			if not ways or ways[-1] != way:
				ways.append(way)
		tell("the portrait goes %s" % ("back" if back else "on"), [ways, look.shown.size()], [[0.0, -1.0, 1.0, 0.0] if back else [0.0, 1.0, -1.0, 0.0], 1])


## The page without a game: only notes when the new person is taken over.
class _Look extends PortLookStatus:
	var shown := []  # everybody put into the picture

	## There is no hand that leaves a trail.
	func _trail() -> void:
		pass

	## Nobody's picture is needed.
	func _put_in(who: int) -> void:
		shown.append(who)
