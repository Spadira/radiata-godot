extends "res://port/fight_rules_check.gd"
## How fighters make up their minds, as far as it differs for those the computer leads:  -s port/minds_check.gd
## Walls on the way to an attack, orders with a time, the time after a flinch, combos, an attack out of the walk up to another one, spells.

const MAGE := 36                   # has a big spell


## All of them.
func _go() -> void:
	await process_frame
	_rock()
	_one_order()
	_after_flinch()
	_out_of_the_walk()
	_old_target()
	_combo_at_once()
	_casts()
	_nobody()
	_no_way_up()
	_other_way()
	_chained()
	print("minds_check: %d WRONG" % wrong)
	quit(int(wrong > 0))


## Everybody on his place, and the room's ground of his own.
func _ready_fight(foe := GOBLIN) -> Array:
	var f := _fight([foe])
	for i in 5:
		f.step()
	return [f, _one(f, 2), _one(f, foe)]


## A rock between him and the target, who stands where the room has put her: he goes round it.
func _rock() -> void:
	var x := _ready_fight()
	var f: PortFight = x[0]
	var a: PortFighter = x[1]
	var foe: PortFighter = x[2]
	var goal := foe.at
	var way := (goal - a.at) * Vector3(1, 0, 1)
	var far := way.length()
	way /= far
	_one(f, 1).at = a.at - way * 200
	a.heading = atan2(way.x, way.z) + 0.02
	var mid := a.at + way * far / 2
	var aside := Vector3(way.z, 0, -way.x)
	var c := [mid - way * 40 - aside * 150, mid - way * 40 + aside * 150, mid + way * 40 + aside * 150, mid + way * 40 - aside * 150]
	for on: Dictionary in a.ground.pieces:
		for i in 4:
			var e: Vector3 = c[i]
			var g: Vector3 = c[(i + 1) % 4]
			on.walls.append(PackedFloat32Array([e.x, e.z, g.x, g.z]))
			on.walls.append(PackedFloat32Array([g.x, g.z, e.x, e.z]))
	a.target = foe
	a.attack(0)
	var struck := -1
	var side := 0.0                                      # how far he went aside
	for i in 900:
		foe.at = goal
		f.step()
		side = maxf(side, absf((a.at - mid).dot(aside)))
		if a.striking:
			struck = i
			break
	print("       %.0f to go: he strikes after %d rounds, %.0f from the target, went %.0f aside" % [far, struck, a.at.distance_to(foe.at), side])
	tell("with a rock on his way he goes round it and gets to the enemy", [struck >= 0, side > 150], [true, true])
	f.free()


## Orders_Add: of commands with a time only the last one works.
func _one_order() -> void:
	var x := _ready_fight()
	var a: PortFighter = x[1]
	var atk := int(a.values.bonus.get("atk", 0))
	a.orders.take(PortOrders.POWER_INJECTION, a, null)
	a.effects.start([PortEffects.COMMAND << 12 | 25, 1200 << 16 | 40, 0])
	a.effects.start([PortEffects.THING << 12 | 31, 1200 << 16 | 7, 0])
	var with := int(a.values.bonus.get("atk", 0)) - atk
	a.orders.take(PortOrders.ENDURANCE, a, null)
	tell("ATK from a command, then with the next command, and DEF from a thing", [with, int(a.values.bonus.get("atk", 0)) - atk, int(a.values.bonus.get("def", 0))], [40, 0, 7])
	x[0].free()


## After a flinch he is ready only when he has glided into standing; the player's own fighter at once.
func _after_flinch() -> void:
	var x := _ready_fight()
	for a: PortFighter in [x[1], _one(x[0], 1)]:
		a._be_hurt(PortHarm.FLINCHES, 0, 0.0, false)
		var began := false
		var seen := []
		for i in 200:
			x[0].step()
			began = began or a.hurt == PortFighter.FLINCHES
			if began and not a.hurt:
				seen.append(a.moves.time < 0)
				seen.append(a.state())
				seen.append(a.can_attack())
				break
		tell("%d after a flinch: glides, state, may attack" % a.id, seen, [true, 8, false] if a.id == 2 else [true, 1, true])
	x[0].free()


## An attack his script orders while he walks up to one only ends the walk; ordered once more it begins.
func _out_of_the_walk() -> void:
	var x := _ready_fight()
	var a: PortFighter = x[1]
	a.brain = (x[0] as PortFight).brain_for(x[0].fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0], 1)
	x[2].at = a.at + Vector3(0, 0, 900)
	a.target = x[2]
	var got := []
	for i in 3:
		a.brain._attack(0)
		got.append([a.brain.r[0], a.plan == PortFighter.APPROACH])
	tell("an attack ordered three times: [taken, walks up]", got, [[1, true], [0, false], [1, true]])
	x[0].free()


## Once he turns to strike it makes no difference that he aims at somebody else by now.
func _old_target() -> void:
	var x := _ready_fight()
	var a: PortFighter = x[1]
	a.target = x[2]
	a.attack(0)
	a.plan = PortFighter.TURN
	a._turning = INF
	a.target = null
	a.heading = atan2(x[2].at.x - a.at.x, x[2].at.z - a.at.z) + 1
	a._carry_out()
	tell("his target is lost while he turns: he strikes all the same", a.plan, PortFighter.TURN)
	a.plan = PortFighter.APPROACH
	a._carry_out()
	tell("while he walks up he drops it", a.plan, PortFighter.NO_PLAN)
	x[0].free()


## The next blow may be asked for from the first moment, by the player only when the movement says so.
func _combo_at_once() -> void:
	var x := _ready_fight()
	var got := []
	for a: PortFighter in [x[1], _one(x[0], 1)]:
		a._strike(0, 0)
		got.append(a._may_ask)
	tell("may ask for the next blow at once: a companion, the player's", got, [true, false])
	x[0].free()


## A spell is a just guard too, and it is called out only when the preparing begins.
func _casts() -> void:
	var x := _ready_fight(MAGE)
	var a: PortFighter = x[2]
	x[1].at = a.at + Vector3(0, 0, 3000)
	a._guarded = 10
	var began := a.spell.big(a, 1, x[1])
	tell("a big spell at one who is far, out of a guard: begins, walks, hits pass through him", [began, a.spell.state, a._through > 0], [true, PortSpell.WALKS, true])
	x[0].free()


## Who has no movement for getting up lies until his script says so, and then glides into standing.
func _no_way_up() -> void:
	var x := _ready_fight()
	var f: PortFight = x[0]
	var foe: PortFighter = x[2]
	foe.moves.moves = foe.moves.moves.duplicate()
	for n in 2:
		foe.moves.moves.erase(PortFighter.RISE + n * PortFighter.BEHIND)
	foe.brain = f.brain_for(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == GOBLIN)[0], 1)
	foe.brain.fault = false
	foe.throw_down(false)
	for i in 400:                                        # the fall, and long enough to lie
		foe.suffer()
		foe.slide([])
	var waits := foe.hurt
	foe.may_rise = true
	foe.suffer()
	tell("without a movement for it: he waits for the word of his script, then he glides", [waits, foe.hurt, foe.moves.now, foe.moves.time <= -14], [PortFighter.LIES, PortFighter.WELL, PortFighter.STAND, true])
	f.free()


## While he walks up to an attack: turning ends it, another way of his script takes its place and the attack comes at the end of that; who holds somebody is not walked up to.
func _other_way() -> void:
	var x := _ready_fight()
	var f: PortFight = x[0]
	var a: PortFighter = x[1]
	a.brain = f.brain_for(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0], 1)
	x[2].at = a.at + Vector3(0, 0, 900)
	a.target = x[2]
	a.attack(0)
	a.brain._data = PackedByteArray()
	a.brain._data.resize(64)                             # the words of an instruction: numbers as they stand, all 0
	a.brain._do(0x2006, 0, 0, 8)
	tell("2006 while he walks up: the attack is dropped", a.plan, PortFighter.NO_PLAN)
	a.brain = null                                       # those words are no script: from here on the check leads him
	a.attack(0)
	var spot := a.at + Vector3(-300, 0, 0)
	a.walk_to(null, 1.0, 0.0, spot)
	a.goes_instead()
	var near := INF
	for i in 400:
		x[2].at = spot + Vector3(1200, 0, 900)
		f.step()
		near = minf(near, Vector2(a.at.x - spot.x, a.at.z - spot.z).length())
		if a.plan != PortFighter.APPROACH:
			break
	tell("a way of his script instead: he goes there first, then he turns to strike", [near < a.near + 10, a.plan], [true, PortFighter.TURN])
	a.halt()
	a.plan = PortFighter.NO_PLAN
	a.walk_to(x[2], 1.0)
	x[2].grab = PortGrab.new()
	a._follow_script(false, [])
	tell("who holds somebody is not walked up to", a._goes.is_empty(), true)
	x[2].grab = null
	f.free()


## Question 5 after a blow the script let follow: 0 until one of his has met somebody unguarded, whatever a guarded one did.
func _chained() -> void:
	var x := _ready_fight()
	var a: PortFighter = x[1]
	a.brain = (x[0] as PortFight).brain_for(x[0].fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0], 1)
	var got := []
	a.striking = true
	a.given["kind"] = 1
	got.append(a.brain._answer(5, a)[0])
	a.brain.style = []
	a.brain.chance = 100
	a.brain.may_go_on()
	got.append(a.brain._answer(5, a)[0])
	a.brain.blow_met()
	got.append(a.brain._answer(5, a)[0])
	tell("question 5: first blow guarded, next one guarded, then one that met", got, [1, 0, 1])
	x[0].free()


## Two who are not there are not the same, and two of nobody's side are on no side.
func _nobody() -> void:
	var x := _ready_fight()
	var a: PortFighter = x[1]
	var b := (x[0] as PortFight).brain_for(x[0].fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0], 1)
	b._threw_down = true
	b._reset(true)
	tell("begun anew, his script is told that he lies", b._threw_down, false)
	a.spell.pause = 0
	tell("who heals nobody does not take Cure Friend", a.orders.take(PortOrders.CURE_FRIEND, a, x[2]), 0 if PortBrain.mends_of(a, true, false) & 1 else -3)
	x[0].free()
