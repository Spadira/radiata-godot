extends "res://port/minds_check.gd"
## Whom a battle script means, finds and hears of:  -s port/script_rules_check.gd
## The defeated as targets, a hit on a member of a link, the leader of the party, ailments, the order of equal ones, what the last combo did, a link that runs, who has noted a time.


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_table_jumps()
	_script_values()
	_struck_down()
	_head()
	_not_able()
	_share()
	_equal_ones()
	_member_hit()
	_before_the_first_blow()
	_leads_already()
	_marked()
	_gets_up()
	_taken_over()
	_room_there()
	print("script_rules_check: %d WRONG" % wrong)
	quit(int(wrong > 0))


func _table_jumps() -> void:
	var s := PortScripts.new()
	for row in [[1, 0x900001f0, 2, 6], [1, 0x920001f0, 2, 5], [0xffffffff, 0x900001f0, 0, 4]]:
		var r := PortScripts.open([0, 0, 8, 0, 0, 0, row[1], row[1], 2, 6, 7], 3, 0, 1)
		r.pc = 4
		var result := s._do(13, 0x20, PackedInt64Array([row[0]]), r)
		tell("table uses first match, all 20 bits and signed values", [result, r.pc], [row[2], row[3]])
	var cleanup := PortScripts.open([0, 0, 8, 0x80e0010d, 5, 0, 0xf00005f0, 0, 1, 6], 3, 0, 1)
	s.run(cleanup)
	tell("table executes cleanup label", cleanup.cleaned, true)


## Script reads while a battle is active.
func _script_values() -> void:
	var f := _fight([GOBLIN, GOBLIN])
	var p := PortPeople.new()
	p.current_fight = f
	var o: PortFight.Fighter = f.fighters.filter(func(x: PortFight.Fighter) -> bool: return x.id == GOBLIN)[1]
	var a := o.actor as PortFighter
	var who := o.id | (o.copy << 16)
	tell("field script queries the active fighter copy", [p.in_group(who, 7), p.in_group(o.id | (99 << 16), 7)], [true, false])
	p.set_value(who, 0x0a, 5)
	p.set_value(who, 0x0b, 8)
	p.set_value(o.id | (99 << 16), 0x0b, 17)
	tell("field writes counters on the matching body", [a.counted[1], a.counted[0]], [5, 8])
	a.counted[0] += 1
	tell("field reads live counters", [p.value(who, 0x0a), p.value(who, 0x0b), p.value(o.id | (99 << 16), 0x0b)], [5, 9, 0])
	p.scripts.stage = p
	p.scripts.state = PortState.new()
	var run := PortScripts.open([0, 0, 0], 3, 0, who)
	p.scripts._wait(128, PackedInt64Array([1, 0x3f800000]), run)
	tell("one tick query completes immediately", run.answer, 0)
	p.scripts._wait(0, PackedInt64Array([1, 0x40000000]), run)
	tell("two ticks decrement once each", [p.scripts._held(run), p.scripts._held(run)], [true, false])
	for i in 8:
		p.scripts._wait(64, PackedInt64Array([1, 0x40000000]), run)
	p.command(0x44, 0, PackedInt64Array(), run)
	tell("switch proceeds without a ninth wait", [p.leaving, run.waits.size()], [true, 8])
	run.waits.clear()
	tell("room transition alone", [p.scripts._goes_on([9, 0]), p.scripts._goes_on([9, 1])], [true, false])
	p.leaving = false
	p.days.night = 1
	tell("night alone", [p.scripts._goes_on([9, 0]), p.scripts._goes_on([9, 1])], [false, true])
	p.days.night = 0
	p.state = p.scripts.state
	p.room = 0x123
	p.command(0xc1, 0x83, PackedInt64Array([1, p.room]), run)
	tell("same room updates the leader without a wait", [p.led.room, p.leaving, run.waits.size()], [p.room, false, 0])
	run.vars[0] = 0x148
	p.command(0xc1, 0x87, PackedInt64Array([1, 1000]), run)
	tell("leader switches to variable room and waits", [p.led.room, p.ordered, p.leaving, run.waits], [0x148, 0x148, true, [[9, 0, 0, true]]])
	tell("no attack outside battle", p.scripts.holds(19, who, 0, run), false)
	p.scripts.state.flags[PortState.FIGHT_ON] = 1
	a.landed = 2
	a.guarded_landed = 1
	tell("guarded hits optional", [p.scripts.holds(19, who, 3, run), p.scripts.holds(19, who | 0x10000000, 2, run)], [true, true])
	a._attack_ends(false)
	tell("counter cleared between attacks", p.scripts.holds(19, who, 0, run), true)
	tell("absent actor stands at zero height", p.scripts.holds(18, 123, 0, run), true)
	o.variant = 3
	p.set_value(who, 0x3e, 9)
	p.set_value(who, 0, 7)
	p.set_value(who, 0x3f, 48)
	tell("field reads battle HP, max HP, variant and gauge", [p.value(who, 0), p.value(who, 1), p.value(who, 0x3e), p.value(who, 0x3f)], [7, a.values.most_hp(), 3, 48])
	a.stolen.append(42)
	p.set_value(who, 0x42, 99)
	tell("first stolen item is read-only and specific to the copy", [p.value(who, 0x42), p.value(o.id | (99 << 16), 0x42)], [42, 0])
	a.spell.level = 2
	a.spell.need = 28.75
	f.thing = PortFightThing.new()
	f.thing.by = a
	f.thing.number = 42
	tell("spell preparation and item are specific to that copy", [p.value(who, 0x33), p.value(who, 0x36), p.value(who, 0x39), p.value(1, 0x39)], [28, 2, 42, 0])
	f.thing.finished = true
	tell("finished item is gone", p.value(who, 0x39), 0)
	a.leaves()
	tell("departed copy no longer participates", p.in_group(who, 7), false)
	tell("removed fighter has no stolen item", p.value(who, 0x42), 0)
	p.current_fight = null
	tell("no first item outside battle", p.value(who, 0x42), 0)
	p.message.free()
	p.sound.free()
	p.free()
	f.free()


## The companion with a script of his own, and three enemies.
func _with_brain() -> Array:
	var f := _fight([GOBLIN, GOBLIN, GOBLIN])
	for i in 5:
		f.step()
	var two: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0]
	var a := two.actor as PortFighter
	a.brain = f.brain_for(two, 1)
	return [f, a, f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != two.side).map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)]


## Who falls defeated stays a target until he lies, but no search finds him.
func _struck_down() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	var foe: PortFighter = x[2][0]
	foe.values.record["hp"] = 0
	foe.die()
	x[0].step()
	tell("defeated he falls first", [foe.defeated, foe.state()], [true, 9])
	tell("while he falls he is fair", PortBrain._fair(foe), true)
	a.brain._set_target(foe)
	tell("and may be taken as target", a.target == foe, true)
	a.brain._search(5, 0, 0)
	tell("a search leaves him out", PortBrain._list.has(foe), false)
	for i in 300:
		if foe.state() == 10:
			break
		x[0].step()
	tell("lying he is not", [foe.state(), PortBrain._fair(foe)], [10, false])
	x[0].free()


## The player leads the companion: the leader of the party is still the first.
func _head() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	var jack := _one(x[0], 1)
	jack.by_hand = false
	a.by_hand = true
	tell("0 is the leader of the party, whomever the player leads", a.brain._whom(0) == jack, true)
	a.brain._search(21 | 0x80000, 0, 0)
	tell("search 21 finds him too", PortBrain._list, [jack])
	x[0].free()


## Search 18: without the confused, the frozen and the petrified; the bound stay.
func _not_able() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	var found := []
	for ill: int in [PortEffects.CONFUSED, PortEffects.FROZEN, PortEffects.PETRIFIED, PortEffects.BOUND]:
		x[2][0].effects.ailment = ill
		a.brain._search(18, 0, 0)
		found.append(PortBrain._list.has(x[2][0]))
	tell("search 18: confused, frozen, petrified, bound", found, [false, false, false, true])
	x[0].free()


## The share of HP is cut before it becomes a percentage.
func _share() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	var most := a.values.most_hp()
	var seen := 0
	var same := true
	for hp in range(1, most + 1):
		var there := int(100.0 * PortHarm.cut(float(hp) / most))
		a.values.record["hp"] = hp
		same = same and a.brain._answer(0, a)[0] == maxi(there, 1)
		seen += int(there != int(100.0 * hp / most))
	tell("the share is cut first (%d of %d differ)" % [seen, most], [same, int(100.0 * PortHarm.cut(0.7))], [true, 69])
	x[0].free()


## Equal ones: smallest first they stay, largest first they change places.
func _equal_ones() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	var three: Array = x[2]
	for turned: bool in [false, true]:
		PortBrain._list.assign(three)
		a.brain._sort(func(_f: PortFighter) -> float: return 1.0, turned)
		tell("three equal ones, %s first" % ("largest" if turned else "smallest"), PortBrain._list.map(func(f: PortFighter) -> int: return three.find(f)), [2, 1, 0] if turned else [0, 1, 2])
	PortBrain._list.assign(x[0].everybody)
	a.brain._sort(func(f: PortFighter) -> float: return -f.at.x, false)
	var last := INF
	var right := true
	for f: PortFighter in PortBrain._list:
		right = right and f.at.x <= last
		last = f.at.x
	tell("five in order", [right, PortBrain._list.size()], [true, 5])
	x[0].free()


## A member of his link is hit: asked about himself the leader hears who and how, and just now. Only once the link has begun its work.
func _member_hit() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	var l := PortLinks.Link.new()
	var jack := _one(x[0], 1)
	l.number = PortLinks.LINE
	l.members.assign([a, jack])
	a.link = l
	jack.link = l
	a.brain._search(23 | 0x80000, 0, 0)
	tell("on their way they are not in the link yet", PortBrain._list.size(), 0)
	l.taken_in = true
	a.brain._search(23 | 0x80000, 0, 0)
	tell("then they are", PortBrain._list.size(), 2)
	a.brain._of_link = a.brain._link_was_hit()
	a.brain._since_taken = 77.0
	a.brain._last_taken(a)
	tell("nobody was hit: his own", PortBrain.r[3], 77)
	jack.taken = {by = x[2][1], damage = 5, kind = 4, time = PortFighter.clock + 1, count = 1}
	a.brain._of_link = a.brain._link_was_hit()
	a.brain._last_taken(a)
	tell("a member was hit: who, how, when", PortBrain.r.slice(1, 4), [PortBrain.key(x[2][1]), 4, 0])
	a.link = null
	jack.link = null
	x[0].free()


## Question 5 between the order for a first blow and its movement: still what the last combo did (Fighter_BeginAttack, Fighter_MotionChanged); walking up and in the blow nothing.
func _before_the_first_blow() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	var foe: PortFighter = x[2][0]
	var b := a.brain
	a.brain = null
	var goal := foe.at
	a.given["kind"] = 3
	a.target = foe
	a.attack(0)
	var told := {}
	for i in 900:
		foe.at = goal
		var plan := a.plan
		var now: Array = told.get_or_add("strikes" if a.striking else ["", "walks", "turns", "ordered"][plan], [])
		if not now.has(b._answer(5, a)[0]):
			now.append(b._answer(5, a)[0])
		if a.striking:
			break
		x[0].step()
	told.erase("turns")                                  # not on every way
	told.erase("")
	tell("what his blow has done, the last combo having hit", told, {"walks": [0], "ordered": [3], "strikes": [0]})
	b._unmet = true
	a.plan = PortFighter.ORDERED
	a.striking = false
	a.given["kind"] = 3
	tell("nothing if the last blow of that combo met nobody unguarded", b._answer(5, a)[0], 0)
	x[0].free()


## Question 9: a leader whose link runs cannot begin one.
func _leads_already() -> void:
	var x := _with_brain()
	var foes: Array = x[2]
	var foe: PortFighter = foes[0]
	foe.leads = true
	foe.gauge = 100.0
	var before: int = x[1].brain._answer(9, foe)[0]
	var l := PortLinks.Link.new()
	l.number = PortLinks.LINE
	l.members.assign(foes)
	for f: PortFighter in foes:
		f.link = l
	tell("may begin a link: before, and while he leads one", [before, x[1].brain._answer(9, foe)[0]], [1, 0])
	for f: PortFighter in foes:
		f.link = null
	x[0].free()


## Watch 4: an enemy has noted a time, and he is there and can be aimed at.
func _marked() -> void:
	var x := _with_brain()
	var f: PortFight = x[0]
	var a: PortFighter = x[1]
	var foe: PortFighter = x[2][0]
	foe.brain = f.brain_for(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == foe)[0], 1)
	foe.brain.marked = 5.0
	var seen := func() -> bool:
		a.brain._watches = [[PortBrain.W_MARKED, 0, 0.0, 0.0, false, false]]
		a.brain._watch()
		return a.brain._watches[0][4]
	var all := [seen.call()]
	foe.hidden = true
	all.append(seen.call())
	foe.hidden = false
	foe.returning = true
	all.append(seen.call())
	foe.returning = false
	tell("an enemy has noted a time: there, hidden, not quite there yet", all, [true, false, false])
	f.free()


## Instruction 2008: his walk and his turning end too.
func _gets_up() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	a.walk_to(x[2][0], 1.0)
	a.brain._do(0x2008, 0, 0, 0)
	tell("told to get up he goes nowhere", [a._goes, a._faces], [{}, {}])
	x[0].free()


## Somebody else leads him while he holds one: he keeps him, but the target of the picture before is forgotten.
func _taken_over() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	a.target = x[2][0]
	a.brain._target_before = x[2][0]
	a.brain.interrupt(true)
	tell("led by another he keeps his target, not the one before", [a.target == x[2][0], a.brain._target_before], [true, null])
	x[0].free()


## Instruction 3001: whom one can walk through takes no room.
func _room_there() -> void:
	var x := _with_brain()
	var a: PortFighter = x[1]
	var foe: PortFighter = x[2][0]
	foe.at = a.at + Vector3(3000, 0, 0)
	var stands: bool = a.brain._has_room(foe.at)
	foe.defeated = true
	tell("room where one stands, where one lies defeated", [stands, a.brain._has_room(foe.at)], [false, true])
	x[0].free()
