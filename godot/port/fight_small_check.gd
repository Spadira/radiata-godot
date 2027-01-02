extends "res://port/fight_rules_check.gd"
## Small rules of fights that no other check asks for, each with the shortest case that fails without it:  -s port/fight_small_check.gd

const CRYSTAL_BALL := 1152         # its variant 1 has a lasting look of its own
const LUCKY := 4                   # two abilities that raise luck,
const LUCKIER := 32
const STRONG := 1                  # and one that raises the attack


## Only the end of a blow lets everybody forget it, not the beginning of the next (745).
func _forgets_whom() -> void:
	var f := _fight()
	var me := _one(f, 1)
	var foe := _one(f, GOBLIN)
	me.blows.orders[me.moves.now] = [[2.0, PortBlows.BLOW, 0, 1, 0, []], [4.0, PortBlows.BLOW, 0, 255, 0, []]]
	me._struck = {foe: 99}
	var met := []
	for time in [2.0, 4.0]:
		me.moves.time = time
		me._blow_goes_on(time - 1)
		met.append(foe in me._struck)
	tell("whom the first blow has met: known when the second begins, and when it ends", met, [true, false])
	f.free()


## When the reward is paid only what the party wears and can counts, not what an enemy had (1249).
func _pays() -> void:
	var f := _fight()
	var s := PortState.new()
	s.leads = 1
	s.party = [[1, false], [2, false]]
	var r := PortRewards.new(s, data)
	for effect: int in [PortRewards.MORE_DAGOLS, PortRewards.MORE_EXPERIENCE]:
		_one(f, 1).effects._own[effect] = 50.0
		_one(f, GOBLIN).effects._own[effect] = 20.0
	_one(f, GOBLIN).effects._own[PortRewards.MORE_THINGS] = 1e6
	r.dagols = 1000
	r.experience = 1000
	r._lucky = [POWDER, 9999]                            # too unlucky for the party, but not for that enemy
	var out := r.hand_out(f, 1 << 8)
	tell("dagols, experience and things paid: an enemy's percents are left out", [out.dagols, out.experience, out.things], [PortRewards.raised(1000, 50), PortRewards.raised(1000, 50), []])
	f.free()


## The computer leads a companion: closing the menu leaves him his own combo; led by hand he gets the player's (1258).
func _keeps_his_combo() -> void:
	var f := _fight()
	var field := PortField.new()
	# start attaches the field's camera, controls and people for teardown.
	root.add_child(field)
	field.people.show_figures = false
	if not field.start(data, Mods.new("", false), "a3", 1):
		tell("combo test field starts", false, true)
		field.free()
		f.free()
		return
	field.state = f._state
	field.data = data
	field.fight = f
	var he := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0] as PortFight.Fighter
	var a := he.actor as PortFighter
	f.led = he
	var got := []
	for alone in [true, false]:
		a.alone = alone
		a.blows.combo = [-7]
		PortFightPause.renew(field, he)
		got.append(a.blows.combo == [-7])
	tell("the menu closes, he keeps his combo: led by the computer, by hand", got, [true, false])
	field.fight = null
	field.free()
	f.free()


## Another kind of weapon while he is thrown down and somebody else leads: the new figure stands (1259).
func _stands_again() -> void:
	var f := _fight()
	var he := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 1)[0] as PortFight.Fighter
	var a := he.actor as PortFighter
	var blow := _blow_of(_one(f, GOBLIN), PortHarm.DOWN)
	a.take(_one(f, GOBLIN), blow[0], blow[1])
	var fell := a.hurt
	var kinds := PortFightData.new(data)
	for n in range(1, 700):
		var t := kinds.thing(n)
		if t and t.get("weapon") and int(t["weapon"]["sort"]) != f._sort(he.values.weapon):
			he.values.dress([n])
			break
	f.refit(he, data, Mods.new("", false), 1)
	tell("thrown down, then with another weapon", [fell, a.hurt, a._comes], [PortFighter.FALLS, PortFighter.WELL, []])
	f.free()


## The look that lasts is laid on a figure that comes later than its fighter (1266).
func _looks_as_he_should() -> void:
	var f := _fight([[CRYSTAL_BALL, 1]])
	var he := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == CRYSTAL_BALL)[0] as PortFight.Fighter
	var a := he.actor as PortFighter
	var mods := Mods.new("", false)
	var file := f._own_file(he, data)
	a.look_now = 2
	a.figure = Person.open(data, file, mods)
	f._dress(a, data, file, mods)
	var usual := PortOwn.open(data, file, a.figure)
	var due := PortOwn.open(data, file, a.figure)
	due.change(f.lasting._figure(he)["2"])
	var said := func(o: PortOwn) -> String: return str([o._length, o._tracks.keys(), o._tracks.values().map(func(t: Array) -> Array: return t.map(func(x: Array) -> Array: return [x[0], x[1], Array(x[2].keys)]))])
	tell("a crystal ball whose figure comes later has the look of its kind, which is not the usual one", [said.call(a.own) == said.call(due), said.call(due) == said.call(usual)], [true, false])
	a.figure.free()
	a.figure = null
	f.free()


## An ability is chosen in the menu while a link lends one with the same effect: it counts once, and after the link only his own is left (1270, 1275).
func _counts_once() -> void:
	for case: Array in [["the same ability", [[STRONG, 3]], STRONG, "atk"], ["one of two that raise luck", [[LUCKY, 3], [LUCKIER, 3]], LUCKY, "luk"]]:
		var f := _fight()
		var a := _one(f, 1)
		a.values.record["ability"] = 0
		a.effects.renew()
		var l := PortLinks.Link.new()
		l.members.assign([a, _one(f, 2)])
		a.link = l
		a.effects.share_abilities(case[1])
		var lent: int = a.values.bonus.get(case[3], 0)
		a.values.record["ability"] = case[2]
		a.values.record["ability_level"] = 3
		a.effects.renew()
		var inside: Array = [a.values.bonus.get(case[3], 0), a.effects._shared_raise.get(case[3], 0)]
		a.effects.keep_to_himself()
		a.link = null
		tell("%s: lent, then chosen: what is still lent, and what is left after the link" % case[0], [lent > 0, inside, a.values.bonus.get(case[3], 0)], [true, [0, 0], 0])
		f.free()


## All of them, then the verdict.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.5
	_forgets_whom()
	_pays()
	_keeps_his_combo()
	_stands_again()
	_looks_as_he_should()
	_counts_once()
	print("fight_small_check: %d WRONG" % wrong)
	PortStock.clear()
	await process_frame
	quit(int(wrong > 0))
