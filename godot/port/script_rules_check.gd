extends "res://port/minds_check.gd"
## Whom a battle script means, finds and hears of:  -s port/script_rules_check.gd
## The defeated as targets, a hit on a member of a link, the leader of the party, ailments, the order of equal ones, what the last combo did, a link that runs, who has noted a time.


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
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
