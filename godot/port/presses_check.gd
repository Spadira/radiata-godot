extends "res://port/volty_start_check.gd"
## No press is lost that the original hears: square with cross and R1 while a thing is used or he leaps in a link, a very short press, a button that has closed the card of an enemy
## (PadBrain_Update, Fight_CanBlast, PadBrain_PickTarget):  -s port/presses_check.gd

const JUICE := 823  # heals him who uses it


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_blast_from_a_thing()
	_blow_from_a_thing()
	_holds_from_a_thing()
	_leaps()
	_dodges()
	_no_blow_in_a_dodge()
	_no_blow_in_a_dodge_of_a_link()
	_volty_wish_in_a_combo()
	await _short_press()
	_after_the_card()
	print("presses: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A fight in which Jack has just begun to use something on himself. [fight, null, Jack, others..]
func _uses() -> Array:
	var x := _linked(0)
	for i in 5:
		x[0].step()
	x[0].thing = PortFightThing.open(x[0], JUICE, x[2], x[2])
	x[0].step()
	return x


## Also with a full gauge square and cross are lost: he could not strike now (PadBrain_Update, Fighter_CanAttack).
func _blast_from_a_thing() -> void:
	var x := _uses()
	_ready_to_blast(x)
	var used: bool = x[0].thing != null
	x[0].cross = true
	x[0].square = true
	x[0].step()
	tell("uses a thing, square and cross: his volty attack begins, the thing is left", [used, x[0].blast != null, x[0].thing == null], [true, false, false])
	x[0].free()


## Square alone and circle are refused, and nothing of them comes later.
func _blow_from_a_thing() -> void:
	var x := _uses()
	x[2].target = x[6]
	x[2].gauge = 50
	var struck := false
	for i in 200:
		x[0].strike = i == 2
		x[0].square = i == 4
		x[0].step()
		struck = struck or x[2].striking or x[2].plan != PortFighter.NO_PLAN
	tell("uses a thing, circle and square: a blow, the gauge", [struck, int(x[2].gauge)], [false, 50])
	x[0].free()


## R1 holds the target and lets it go; one that lives is not changed meanwhile, one that is defeated is.
func _holds_from_a_thing() -> void:
	var x := _uses()
	var me: PortFighter = x[2]
	me.target = x[6]
	me._kept = 0
	x[7].at = me.at + Vector3(sin(me.heading), 0, cos(me.heading)) * 100
	for i in 3:
		x[0].step()
	var stays: bool = me.target == x[6]
	x[0].hold = true
	x[0].step()
	var held: bool = me.holds
	x[0].hold = true
	x[0].step()
	var free: bool = not me.holds
	x[6].defeated = true
	x[0].step()
	tell("uses a thing: the target stays, R1 holds it, lets it go, a defeated one is changed, still at it", [stays, held, free, me.target == x[7], x[0].thing != null], [true, true, true, true, true])
	x[0].free()


## Who is led and leaps to his place in a link that has not begun its work may still ask for his volty attack.
func _leaps() -> void:
	var x := _linked(PortLinks.LINE, 0)
	var f: PortFight = x[0]
	var who: PortFighter
	for i in 200:
		f.step()
		for m: PortFighter in x.slice(3, 6):
			if f.links.may_end(x[1]) == false and x[1].leaps.has(m) and PortBlast.has(m):
				who = m
		if who:
			break
	if not who:
		tell("somebody leaps", false, true)
		return
	f.led = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == who)[0]
	who.target = x[6]
	who.volty.points = PortVolty.FULL
	f.cross = true
	f.square = true
	f.step()
	tell("leaps to his place, square and cross: his volty attack begins", f.blast != null and f.blast.by == who, true)
	f.free()


## A living target is changed only while he stands, walks or guards.
func _dodges() -> void:
	var x := _linked(0)
	var me: PortFighter = x[2]
	for i in 5:
		x[0].step()
	me.target = x[6]
	me._kept = 0
	x[7].at = me.at + Vector3(sin(me.heading), 0, cos(me.heading)) * 100
	me.dodging = true
	me.pick([x[6], x[7]])
	var stays: bool = me.target == x[6]
	me.dodging = false
	me.pick([x[6], x[7]])
	tell("in a dodge the target stays, afterwards it is changed", [stays, me.target == x[7]], [true, true])
	x[0].free()


## Circle and square are refused in a dodge, with and without a target, and nothing of them comes behind it (Fighter_Act).
func _no_blow_in_a_dodge() -> void:
	var told := []
	for aims: bool in [false, true]:
		var x := _linked(0)
		var me: PortFighter = x[2]
		me.blows.combo = [0, 1, 2]
		for i in 5:
			x[0].step()
		me.target = x[6] if aims else null
		me.dodging = true
		me._wish_to_strike()
		told.append(me.striking or me.plan != PortFighter.NO_PLAN)
		me.dodging = false
		me._dodge = 0
		me._wish_to_strike()
		told.append(me.striking or me.plan != PortFighter.NO_PLAN)
		me._dodge = PortFighter.NONE
		me._wish_to_strike()
		told.append(me.striking or me.plan != PortFighter.NO_PLAN)
		x[0].free()
	tell("circle in a dodge, turning for it, behind it; without and with a target: a blow", told, [false, false, true, false, false, true])


## As the leader of a Line Link, whose blows begin where he stands.
func _no_blow_in_a_dodge_of_a_link() -> void:
	var x := _linked(PortLinks.LINE)
	var me: PortFighter = x[2]
	me.blows.combo = [0, 1, 2]
	me.target = x[6]
	me.dodging = true
	me._wish_to_strike()
	var began: bool = me.striking or me.plan != PortFighter.NO_PLAN
	me.dodging = false
	me._wish_to_strike()
	tell("leader of a Line Link, circle in a dodge and behind it: a blow", [began, me.striking or me.plan != PortFighter.NO_PLAN], [false, true])
	x[0].free()


## In a combo a volty blow is noted with less than 10 in the gauge, which is asked for only when it begins; outside a combo it is refused (Fighter_Act, Fighter_BeginAttack).
func _volty_wish_in_a_combo() -> void:
	var told := []
	for later: int in [9, 10]:
		var x := _linked(0)
		var me: PortFighter = x[2]
		me.blows.combo = [0, 1, 2]
		for i in 5:
			x[0].step()
		me.target = null
		me.gauge = 9
		me._wish_to_strike(true)
		told.append(me.striking)
		me._wish_to_strike()
		for i in 60:
			if me._may_ask:
				break
			x[0].step()
		me._wish_to_strike(true)
		told.append(me._follows and me._volty_next)
		var volty := false
		for i in 120:
			me.gauge = later
			x[0].step()
			volty = volty or me.striking and me.planned == PortVolty.BLOW
			if volty or not me.striking:
				break
		told.append(volty)
		x[0].free()
	tell("a gauge of 9: a volty blow alone, noted in a combo, begins; and with 10 when it is due", told, [false, true, false, false, true, true])


## Pressed and let go between two rounds: held for one round. An older press does not count.
func _short_press() -> void:
	PortPad.begin()
	await process_frame
	for on: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = JOY_BUTTON_X
		e.pressed = on
		root.push_input(e)
	tell("a short press of square: first round, second", [PortPad.down_or_tapped("square"), PortPad.down_or_tapped("square")], [true, false])
	PortPad._tapped["square"] = Engine.get_physics_frames() - 5
	tell("one of five rounds ago", PortPad.down_or_tapped("square"), false)
	PortPad._tapped["square"] = Engine.get_physics_frames()
	PortPad.sleep()
	tell("one for a page that has closed", PortPad.down_or_tapped("square"), false)


## Square that has closed the card of an enemy is no volty blow when it is still held afterwards.
func _after_the_card() -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_V
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	var before := PortPad.down("square")
	PortPad.sleep(["square"])
	var asleep := PortPad.down("square")
	var up := e.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	PortPad.down("square")
	Input.parse_input_event(e.duplicate())
	Input.flush_buffered_events()
	tell("square held: before, after the card, pressed anew", [before, asleep, PortPad.down("square")], [true, false, true])
