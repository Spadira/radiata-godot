extends "res://port/fight_rules_check.gd"
## How fast things are used, spells let go and blows struck:  -s port/fight_speeds_check.gd
## The glide into the movement for a thing and the turn before it, half speed for the paralyzed and from when on it counts, and the glide out of the preparation of a spell.


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_uses()
	_turns()
	_strikes()
	_lets_go()
	print("fight_speeds_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A herb for himself: the movement and four rounds; for the paralyzed twice as many (Motion_UseThing, Motion_SpeedOf).
func _uses() -> void:
	var took := []
	var long := 0.0
	for ill: int in [0, PortEffects.PARALYZED]:
		var f := _fight()
		var me := _one(f, 1)
		for i in 5:
			f.step()
		me.effects.ailment = ill
		me.effects.left = INF
		f.thing = PortFightThing.open(f, 823, me, me)
		if not f.thing:
			tell("he uses it, ailment %d" % ill, false, true)
			return
		long = me.moves.moves[me.moves.now].length
		var n := 0
		while f.thing and not f.thing.finished and n < 600:
			f.step()
			n += 1
		took.append(n)
		f.free()
	tell("rounds for a thing, paralyzed", took, [ceili(long + 4), ceili((long + 4) * 2)])


## Something thrown at somebody 90 degrees aside: he turns 15 degrees a round.
func _turns() -> void:
	var f := _fight()
	var me := _one(f, 1)
	var foe := _one(f, GOBLIN)
	for i in 5:
		f.step()
	me.heading = atan2(foe.at.x - me.at.x, foe.at.z - me.at.z) + PI / 2
	var u := PortFightThing.open(f, POWDER, me, foe)
	if not u:
		tell("he throws it", false, true)
		return
	var n := 0
	while u._turns and n < 100:
		u.step(f)
		n += 1
	tell("rounds he turns before he throws: six, and one in which he sees that he faces him", n, 7)
	f.free()


## A blow that has begun keeps its speed when he gets paralyzed or is freed; the next one has the new speed (Motion_Begin).
func _strikes() -> void:
	var f := _fight()
	var me := _one(f, 1)
	for i in 5:
		f.step()
	var speeds := []
	for ills: Array in [[0, PortEffects.PARALYZED], [PortEffects.PARALYZED, 0]]:
		me.moves.begin(PortBlows.FIRST, 0, 0, true)
		me.striking = true
		for ill: int in ills:
			me.effects.ailment = ill
			me.effects.left = INF
			me._round(false, [], Vector2.ZERO, INF)
			speeds.append(me.moves.speed)
	tell("speed of a blow: whole and then paralyzed, paralyzed and then freed", speeds, [1.0, 1.0, 0.5, 0.5])
	f.free()


## Out of the preparation of a big spell he glides two rounds into letting it go (Motion_BlendTime).
func _lets_go() -> void:
	var f := _fight()
	var me := _one(f, 1)
	for i in 5:
		f.step()
	var n := me.moves.now
	var s := me.spell
	s.state = PortSpell.COUNTS
	s.goes = n
	s.miracle = false
	s.hold = false
	s.need = 0
	s.time = 1000
	me.moves.moves = me.moves.moves.duplicate()          # with this weapon he has no preparation of his own
	me.moves.moves[PortSpell.PREPARE] = me.moves.moves[n]
	me.moves.now = PortSpell.PREPARE
	me.had_critical = true
	s.tick(me)
	tell("let go, and the glide into it", [s.state == PortSpell.GONE, -me.moves.time], [true, 2.0])
	tell("the critical hit of his last combo still counts", me.had_critical, false)      # Fighter_MotionChanged
	f.free()
