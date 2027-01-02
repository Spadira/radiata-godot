extends "res://port/fight_rules_check.gd"
## The rules that end a fight, asked one by one, and running away:  -s port/fight_end_check.gd

const NEAR := 200.0                # cm from a wall: less than a second's way


## All of it.
func _go() -> void:
	await process_frame
	_sides()
	_both()
	_departure()
	_times()
	_clock_pose()
	_numbers()
	_lesson_end()
	_runs()
	_turns_round()
	_only_loaded()
	print("fight_end_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Rules 7 and 11 let side 1 flee, 36 both, 12 everybody but Jack's. Rule 11 looks at the leaders only.
func _sides() -> void:
	var e := PortFightEnd.new([[7, 0], [0, 0], [0, 0]])
	for rule: int in [5, 6, 7, 11, 12, 36]:
		e.rules[0][0] = rule
		tell("rule %d: which sides may flee" % rule, [0, 1, 2].filter(e.may_flee), {5: [0], 6: [0], 7: [1], 11: [1], 12: [1, 2], 36: [0, 1]}[rule])
	var f := _fight([GOBLIN, GOBLIN])
	var foes := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 1)
	foes[0].leads = true
	foes[1].leads = false
	e.rules = [[11, 0], [0, 0], [0, 0]]
	e.fled[foes[0]] = true
	tell("11: the leader has fled, one who follows has not", e.step(f), 0x810b)
	foes[1].leads = true
	e = PortFightEnd.new([[11, 0], [0, 0], [0, 0]])
	(foes[0].actor as PortFighter).defeated = true
	foes[0].actor.gone = true
	e.fled[foes[1]] = true
	tell("11: one leader is defeated, the other has fled", e.step(f), 0)
	foes[0].id = 2000
	tell("11: a non-person cannot prevent flight", e.step(f), 0x810b)
	foes[1].id = 1999
	tell("2: person 1999 still counts", e._met(2, 0, f), false)
	foes[1].id = 2001
	tell("2: no people left", e._met(2, 0, f), true)
	tell("7: an empty side has not fled", e._met(7, 0, f), false)
	f.free()


## A side that is beaten and has fled at once: it counts as fled.
func _both() -> void:
	var f := _fight([GOBLIN])
	var e := PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	for o in f.fighters:
		if o.side == 0:
			(o.actor as PortFighter).defeated = not o.leads
			o.actor.gone = not o.leads
	tell("a companion lies, gone long ago: may they flee", e.flee(f, 0), true)
	var over := 0
	for i in 60:
		over = over if over else e.step(f)
	tell("and all have fled after a second", over, 0x8205)
	e = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	for o in f.fighters:
		if o.side == 0:
			o.leads = false
			e.fled[o] = true
	tell("5: no leader left, and all have fled", e.step(f), 0x8205)
	f.free()


## A script removes a fighter without defeat before or during a side's escape.
func _departure() -> void:
	for when: int in [0, 30, 59]:
		var f := _fight([GOBLIN, GOBLIN])
		var e := PortFightEnd.new([[7, 0], [0, 0], [0, 0]])
		var foes := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 1)
		var first := 0
		for i in 60:
			if i == when:
				(foes[0].actor as PortFighter).leaves()
			if i == 0:
				e.flee(f, 1)
			if e.step(f) == 0x8107 and not first:
				first = i + 1
		tell("remaining foe flees after departure at %d" % when, first, 60)
		tell("departure at %d is not a completed escape" % when, [e.runs(foes[0]), e.fled.has(foes[0]), e.fled.has(foes[1])], [false, false, true])
		f.free()


## What the scripts read as the time left.
func _times() -> void:
	var e := PortFightEnd.new([[4, 120], [4, 90], [0, 0]])
	e.time = 10
	tell("two limits: the last one asked", e.left(), 80)
	e.time = 122
	tell("overdue: below 0", e.left(), -2)


## FightActor_Load writes the full difference, including outside the displayed minute range.
func _clock_pose() -> void:
	var f := _fight([GOBLIN])
	f.end = PortFightEnd.new([[4, 6000], [0, 0], [0, 0]])
	var clock := PortFightClock.open(data, Mods.new("", true), f)
	if clock:
		var times := [clock._mark._moves.time]
		clock.step(60)
		times.append(clock._mark._moves.time)
		clock.step(-2)
		clock.hold()
		times.append(clock._mark._moves.time)
		tell("clock before, within, and held after its range", times, [-60.0, 5880.0, 5942.0])
		clock.free()
	else:
		tell("clock figure loaded", false, true)
	f.free()


func _lesson_end() -> void:
	var f := _fight([GOBLIN])
	var e := PortFightEnd.new()
	var a := f.led.actor as PortFighter
	a.notes.hit(1)
	a.plan = PortFighter.ORDERED
	tell("lesson waits while an ordered attack reports state 13", [a.state(), e._met(20, 1, f)], [13, false])
	a.plan = PortFighter.NO_PLAN
	a.notes.begins(1)
	a._follows = true
	var ended := e._met(22, 0, f)
	tell("timeout still cancels the next disallowed blow", [ended, a._follows], [true, false])
	f.led = null
	tell("timeout does not require a fighter", e._met(21, 0, f), true)
	f.free()


## Numbers no fight of the disc has.
func _numbers() -> void:
	var f := _fight([GOBLIN])
	var e := PortFightEnd.new()
	tell("32: percentage uses the low byte", e._met(32, 256, f), false)
	f.led.actor.notes = null
	for o in f.fighters:
		if o.side != 0:
			o.actor.gone = true
	tell("16: opponents gone without combat notes", e._met(16, 0, f), true)
	f.led.values.record["hp_limit"] = 0
	f.led.values.record["hp"] = 0
	tell("32: somebody with no HP at all to have", e._met(32, 50, f), true)
	f.led.copy = 1
	tell("32: actor lookup accepts any copy", e._met(32, 50, f), true)
	f.led.copy = 0
	f.led.actor.gone = true
	tell("32: Jack left without defeat", e._met(32, 50, f), false)
	f.led.actor.gone = false
	f.led.actor.notes = PortFightNotes.new()
	f.led.actor.notes.hit(1)
	tell("20: the number has 16 bits", e._met(20, 65537, f), true)
	var ground := PortGround.new()
	ground.pieces = [{off = false, layer = 0, walls = [PackedFloat32Array([-5, 0, 5, 0])]}]
	tell("a wall a kilometre off", PortFightEnd.edge(ground, Vector3(0, 5, 100000)), Vector3(0, 5, 0))
	f.free()


## Who flees runs for the whole second, also when the wall is near, and keeps his direction.
func _runs() -> void:
	var f := _fight([GOBLIN])
	for i in 10:
		f.step()
	var a := f.led.actor as PortFighter
	for i in 400:                                        # up to a wall
		var to := PortFightEnd.edge(f._ground, a.at)
		if to.distance_to(a.at) < NEAR:
			break
		a.at += (to - a.at).normalized() * 20
	var wall := PortFightEnd.edge(f._ground, a.at)
	var way := atan2(wall.x - a.at.x, wall.z - a.at.z)
	f.end = PortFightEnd.new([[12, 0], [0, 0], [36, 0]])
	f.end.flee(f, 0)
	var from := a.at
	var ran := 0
	var off := 0.0
	for i in 60:
		if not f.end.step(f):
			ran += int(a.walks())
			off = maxf(off, absf(angle_difference(a._goes.get("angle", way), way)))
		f.step()
	print("       wall %.0f cm away, he got %.0f cm far" % [wall.distance_to(from), a.at.distance_to(from)])
	tell("he runs in every round until he is gone, towards the wall", [ran, off < 0.01], [59, true])
	f.free()


## Who is just walking up to somebody when his side flees turns round as well, away from him.
func _turns_round() -> void:
	var f := _fight([GOBLIN])
	for i in 10:
		f.step()
	var foe: PortFighter = null
	for o in f.fighters:
		if o.side == 1:
			foe = o.actor as PortFighter
	var a := f.led.actor as PortFighter
	var wall := PortFightEnd.edge(f._ground, foe.at)
	var back := (wall - foe.at) * Vector3(1, 0, 1)
	a.at = foe.at - back.normalized() * 700              # the wall behind him, Jack in front
	foe.target = a
	foe.brain = null
	foe.halt()
	for i in 30:
		f.step()
	a.at = foe.at - back.normalized() * 700
	foe.target = a
	tell("he is walking up to Jack", [foe.attack(0), foe.plan], [true, PortFighter.APPROACH])
	f.end = PortFightEnd.new([[12, 0], [0, 0], [36, 0]])
	f.end.flee(f, 1)
	var from := foe.at.distance_to(a.at)
	for i in 50:
		f.end.step(f)
		f.step()
	tell("he was walking up to Jack, and runs away from him", [foe.plan, foe.at.distance_to(a.at) > from], [PortFighter.NO_PLAN, true])
	f.free()


## Bit 21 of the third word: somebody whose files are wanted and nothing else, as the Treeman of Ganz's lesson (500.7).
func _only_loaded() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	var f := PortFight.new(data)
	root.add_child(f)
	var s := PortState.new()
	s.party = [[1, false]]
	var order := [{who = GOBLIN, copy = 0, words = [1, 0, 1]}, {who = GOBLIN, copy = 1, words = [2, 0, 1 << PortFight.ONLY_LOADED | 1]}]
	f.begin(data, Mods.new("", false), PortGround.open(info), order, [1], 1, {}, false, s)
	tell("one of two is only loaded: enemies in the fight", f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 1).size(), 1)
	f.free()
