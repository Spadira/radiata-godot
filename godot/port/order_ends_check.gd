extends "res://port/minds_check.gd"
## Orders whose person has left the fight, an order after Play Dead, and whom a confused one aims at:  -s port/order_ends_check.gd


## All of them.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_up_again()
	_up_by_word()
	for hp in [0, 1]:
		_bait_gone(hp)
	_friend_gone()
	_told_and_gone()
	_heals_anew()
	_burns()
	_clocks()
	_aims_at_friend()
	print("order_ends_check: %d WRONG" % wrong)
	quit(int(wrong > 0))


## A fight in which the companion is led by his own script; the enemies stand there.
func _led_fight(foes: Array) -> Array:
	var f := _fight(foes)
	for i in 5:
		f.step()
	var two: PortFight.Fighter = f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0]
	var a := two.actor as PortFighter
	a.brain = f.brain_for(two, 1)
	return [f, a, f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != two.side).map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)]


const DIVINE_COAT := 326             # clothes: 1 HP each second
const AUTO_CURE := 22                # abilities
const STATUS_CURE := 21


## Play Dead, then another order: he gets up and does it.
func _up_again() -> void:
	var x := _led_fight([GOBLIN, GOBLIN])
	var f: PortFight = x[0]
	var a: PortFighter = x[1]
	a.orders.take(PortOrders.PLAY_DEAD, _one(f, 1), null)
	var lay := 0
	for i in 600:
		f.step()
		lay += int(a.state() == 10)
	tell("Play Dead: he lies, and goes on lying", [lay > 200, a.state()], [true, 10])
	a.orders.take(PortOrders.GO_NUTS, _one(f, 1), null)
	for i in 300:
		f.step()
	tell("another order afterwards: he has got up", a.state() in [9, 10], false)
	f.free()


## The word "get up" itself makes his script forget that it has thrown him down.
func _up_by_word() -> void:
	var x := _led_fight([GOBLIN])
	var a: PortFighter = x[1]
	a.brain._threw_down = true
	a.brain._do(0x2008, 0, 0, 0)
	tell("told to get up, he has not thrown himself down any more", a.brain._threw_down, false)
	x[0].free()


## Be Bait: the one he lures is gone, defeated (0) or by a leave of his own (1); others are left, and he lures one of them.
func _bait_gone(by_leave: int) -> void:
	var x := _led_fight([GOBLIN, GOBLIN])
	var f: PortFight = x[0]
	var a: PortFighter = x[1]
	var lured: PortFighter = x[2][0]
	var other: PortFighter = x[2][1]
	a.orders.take(PortOrders.BE_BAIT, _one(f, 1), lured)
	for i in 60:
		f.step()
	tell("Be Bait: he goes for the one he was told", a.target == lured, true)
	if by_leave:
		lured.leaves()
	else:
		lured.values.record["hp"] = 0
		lured.die()
		f.step()
		tell("defeated and still there: the order goes on naming him", a.orders.at_hand()[1] == lured, true)
	var turned := 0
	for i in 900:
		f.step()
		turned += int(a.target == other)
	tell("he is gone: the order stays, about nobody", [a.orders.at_hand()[0], a.orders.at_hand()[1] == null], [PortOrders.BE_BAIT, true])
	tell("and he lures the other one", turned > 100, true)
	f.free()


## An order with a time about somebody who is gone names nobody either, and Attack Enemy is over.
func _friend_gone() -> void:
	var x := _led_fight([GOBLIN, GOBLIN])
	var a: PortFighter = x[1]
	var gone: PortFighter = x[2][0]
	a.orders.lasting = [[PortOrders.BACKUP, gone]]
	a.orders.timed = [[PortOrders.LAST_RESORT, gone, 500.0]]
	gone.leaves()
	x[0].step()
	tell("lasting and timed: nobody", [a.orders.lasting[0][1] == null, a.orders.timed[0][1] == null], [true, true])
	a.orders.lasting = [[PortOrders.ATTACK_ENEMY, gone]]
	x[0].step()
	tell("Attack Enemy is over then", a.orders.lasting, [])
	x[0].free()


## Whom a command is for or about leaves before it takes hold: it goes to the whole side, about nobody.
func _told_and_gone() -> void:
	var x := _led_fight([GOBLIN, GOBLIN])
	var f: PortFight = x[0]
	var a: PortFighter = x[1]
	var me := _one(f, 1)
	var gone: PortFighter = x[2][0]
	me.orders.giving = PortOrders.GO_NUTS
	me.orders.on = gone
	me.orders.about = gone
	me.orders.left = 1000.0
	gone.leaves()
	f.step()
	tell("a command whose people have left names nobody", [me.orders.on == null, me.orders.about == null], [true, true])
	me.orders.left = 1.0
	a.orders.lasting = []
	for i in 5:
		f.step()
	tell("and goes to the whole side", [me.orders.giving, a.orders.at_hand().slice(0, 1)], [-1, [PortOrders.GO_NUTS]])
	f.free()


## Healing by the second that ends and begins again: the first dose comes a whole second after each beginning.
func _heals_anew() -> void:
	var x := _led_fight([GOBLIN])
	var a: PortFighter = x[1]
	a.values.record["hp"] = 1
	var hp := func() -> int: return int(a.values.record["hp"])
	a.effects.start_own(PortEffects.HEALS, 3)
	for i in 40:
		a.effects.tick()
	a.effects.end_own(PortEffects.HEALS)
	a.effects.tick()
	a.effects.start_own(PortEffects.HEALS, 3)
	var after := []
	for n in [59, 1]:
		for i in n:
			a.effects.tick()
		after.append(hp.call())
	tell("HP 59 and 60 rounds after it began again", after, [1, 4])
	x[0].free()


## Fire takes one percent, rounded up in the floats of the console: 1 of 101, 2 of 102.
func _burns() -> void:
	var took := []
	for most in [100, 101, 102]:
		var x := _led_fight([GOBLIN])
		var a: PortFighter = x[1]
		a.values.record["hp_most"] = most - int(a.values.record["hp_bonus"])
		a.values.record["hp"] = most
		a.effects.fall_ill(PortEffects.BLAZING, -1.0)
		for i in 300:
			a.effects.tick()
			if int(a.values.record["hp"]) < most:
				break
		took.append([a.values.most_hp(), most - int(a.values.record["hp"])])
		x[0].free()
	tell("fire: HP lost of 100, 101, 102", took, [[100, 1], [101, 1], [102, 2]])


## Clothes and an ability lent by a link heal by seconds of their own. A link that begins starts the time of Status Cure anew.
func _clocks() -> void:
	var x := _led_fight([GOBLIN])
	var a: PortFighter = x[1]
	a.values.worn = [DIVINE_COAT]
	a.values.record["ability"] = 0
	a.effects.renew()
	a.values.record["hp"] = 1
	var at := []
	for i in 95:
		if i == 30:
			a.effects.share_abilities([[AUTO_CURE, 3]])
		var had := int(a.values.record["hp"])
		a.effects.tick()
		if int(a.values.record["hp"]) != had:
			at.append([i + 1, int(a.values.record["hp"]) - had])
	tell("clothes and a lent ability: round and HP of each dose", at, [[60, 1], [90, 4]])
	a.effects.keep_to_himself()
	a.values.worn = []
	a.values.record["ability"] = STATUS_CURE
	a.values.record["ability_level"] = 5
	a.effects.renew()
	a.effects.fall_ill(PortEffects.PETRIFIED, PortEffects.SURELY_FOREVER)
	var took := 0
	while a.effects.ailment and took < 3000:
		if took == 300:
			a.effects.share_abilities([[STATUS_CURE, 5]])
		a.effects.tick()
		took += 1
	tell("ill, and a link begins after 300 rounds: cured", took, 300 + 480 + 1)
	x[0].free()


## The one who is led is confused and has a friend as his target: he keeps him, walks up to him and strikes.
func _aims_at_friend() -> void:
	var f := _fight([GOBLIN])
	for i in 5:
		f.step()
	var me := _one(f, 1)
	var friend := _one(f, 2)
	var foe := _one(f, GOBLIN)
	me.effects.fall_ill(PortEffects.CONFUSED, -1.0)
	for i in 60:                                         # it is at work only when its sign is there (Fighter_ActiveAilment 203af480)
		if me.effects.at_work():
			break
		f.step()
	foe.at = me.at + Vector3(sin(me.heading), 0, cos(me.heading)) * -900
	friend.at = me.at + Vector3(sin(me.heading), 0, cos(me.heading)) * 300
	me.blows.combo = [0, 1, 2]                           # without a saved game he has none
	for n: float in [0.0, 0.4, 0.6, 0.9]:                # the throw that picks the friend
		PortHarm.luck = func() -> float: return n
		if me.effects.anybody() == friend:
			break
	f.strike = true
	f.step()
	tell("confused, he aims at a friend and keeps him", me.target == friend, true)
	var struck := false
	for i in 200:
		f.step()
		struck = struck or me.striking and me.target == friend
	tell("he walks up to him and strikes", struck, true)
	friend.leaves()
	f.step()
	tell("who is gone is no target", me.target == friend, false)
	PortHarm.luck = func() -> float: return 0.5
	f.free()
