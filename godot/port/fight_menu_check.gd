extends SceneTree
## The menu in a fight, by its own buttons, in a fight without pictures:  -s port/fight_menu_check.gd
## Jack, Gantz and Ridley against two of the first enemies: commands to one and to all, a thing on himself, on a friend, on an enemy, for all, and the Flee Ball.

const HERB := 823  # thing that heals
const FOE := 1020  # creature
const SWORD := 81  # Jack's weapon

var data := ""  # folder of the converted data
var wrong := 0  # how many tests failed
var field: PortField  # holds bag and pages
var state: PortState  # of the game
var fight: PortFight  # the one that runs
var jack: PortFighter  # the fighter who is led
var brains := {}  # fighter -> his script, for the link


## Begins; the rest has to wait for pictures.
func _init() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	if here != there:
		wrong += 1
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## A new fight of Jack, person 2 and person 47 against two creatures. Nobody acts by himself.
func _start() -> void:
	if fight:
		fight.queue_free()
	fight = PortFight.new(data)
	root.add_child(fight)
	fight.end = PortFightEnd.new(PortFightEnd.USUAL)
	var order := []
	for i in 2:
		order.append({who = FOE, copy = i, words = [1 + i | PortFight.NO_SCRIPT << 16, 0, 1]})
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	fight.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), order, [1, 2, 47], 1, {}, false, state)
	field.fight = fight
	jack = fight.led.actor
	for f in fight.fighters:                             # nobody acts by himself: only what the menu does is looked at
		brains[f.actor] = (f.actor as PortFighter).brain
		(f.actor as PortFighter).brain = null


## Lets rounds of the fight go by until it is decided. Returns the result, 0 = it still goes on.
func _play(rounds: int) -> int:
	for i in rounds:
		fight.step()
		var over := fight.end.step(fight)
		if over:
			return over
	return 0


## Opens the menu and presses these, one after the other.
func _press(what: String) -> PortFightMenu:
	var m := PortFightMenu.open(field)
	root.add_child(m)
	for one in what.split(",", false):
		m.act(one)
	return m


## Removes a menu that has not closed by itself.
func _shut(m: PortFightMenu) -> void:
	if not m.is_queued_for_deletion():
		m.free()


## With a folder behind -- it leaves pictures there.
func _shot(name: String) -> void:
	var to := OS.get_cmdline_user_args()
	if not to:
		return
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(to[0].path_join("brain_menu_%s.png" % name))


## The left texts of all lines.
func _texts(m: PortFightMenu) -> Array:
	return m.list.texts.map(func(t: Array) -> String: return t[0])


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	await process_frame
	PortHarm.luck = func() -> float: return 0.0
	state = PortState.new()
	field = PortField.new()
	field.data = data
	field.state = state
	var bag := PortState.new()
	bag.things[1] = {HERB: 2, 824: 1}
	bag.lies[1] = [HERB, 824]
	bag.marks[1] = {HERB: true}
	var items := PortFightData.new(data)
	PortFightMenu.take_out(bag, items, HERB)
	tell("partial stack keeps slot and mark", [bag.lies[1], bag.marks[1].has(HERB)], [[HERB, 824], true])
	PortFightMenu.take_out(bag, items, HERB)
	tell("last use clears slot and mark", [bag.lies[1], bag.marks[1].has(HERB)], [[824], false])
	state.party = [[2, false], [47, false]]
	state.things[1] = {SWORD: 1}
	state.worn[1] = {SWORD: 1}
	_start()
	_play(2)
	state.flags[0x1b9] = 1
	tell("without commands and things it does not open", PortFightMenu.may_open(field), false)
	state.flags[0x1b9] = 0
	tell("both menus before the link sign", [PortFightMenu.may_open(field), PortFightPause.may_open(field)], [true, true])
	fight.links.held = 1
	tell("both menus wait during the link sign", [PortFightMenu.may_open(field), PortFightPause.may_open(field)], [false, false])
	fight.links.held = 0
	var hp_before: int = jack.values.record["hp"]
	jack.values.record["hp"] = 0
	tell("zero HP before the defeat motion blocks commands", PortFightMenu.may_open(field), false)
	jack.values.record["hp"] = hp_before
	var m := _press("")
	tell("without the flag for commands: things", m.step, PortFightMenu.WHICH_THING)
	tell("circle closes there, with the noise for back", m._noise_of_no(), PortPage.BACK)
	_shut(m)
	state.flags[PortFightMenu.COMMANDS] = 1
	for n in [1, 3, 5]:
		state.flags[PortFightMenu.LEARNED + n] = 1
	m = _press("")
	await _shot("whom")
	tell("to whom: the others and all", m.list.texts.size(), 3)
	tell("all cannot be chosen yet", m.list.texts[2][2], false)
	m.act("yes")
	await _shot("command")
	tell("commands that are known", _texts(m), [1, 3, 5].map(func(n: int) -> String: return PortFightMenu.said_of(data, n)[0]))
	m.act("down")
	m.act("yes")
	tell("back up whom: not the one who gets it", m.list.texts.size(), 2)
	m.act("no")
	m.act("down")
	m.act("down")
	m.act("yes")
	tell("closed behind it", m.is_queued_for_deletion(), true)
	var one := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == 2)[0].actor as PortFighter
	tell("he gives it", jack.orders.giving, PortOrders.BACK_AWAY)
	_play(130)
	tell("the companion has the order", one.orders.has(PortOrders.BACK_AWAY), true)
	for n in [PortOrders.POWER_INJECTION, PortOrders.CIRCLE_SONG]:
		state.flags[PortFightMenu.LEARNED + n] = 1
	jack.gauge = 25
	m = _press("up,yes")
	tell("for all, what the gauge pays for", m.list.texts.map(func(t: Array) -> bool: return t[2]), [true, false])
	var before := int(one.values.bonus.get("atk", 0))
	m.act("yes")
	tell("price", int(jack.gauge), 5)
	_play(200)
	print("strength of the companion: %s before, bonus now %s" % [before, one.values.bonus])
	tell("Power Injection reaches the companion", int(one.values.bonus.get("atk", 0)) > 0, true)
	# things
	for f in fight.fighters:
		if f.side == 0:
			f.values.record["hp"] = 5
	var names := {}
	for n: String in fight.data.things:
		var t := fight.data.thing(int(n))
		if PortFightThing.possible(t):
			names["%d %d" % [int(t.effect) & 0xfff, PortFightThing.whom(t)]] = int(n)
	print("things of a fight, effect and whom for: ", names.keys())
	state.things[1] = {SWORD: 1, HERB: 2}
	m = _press("L1")
	tell("L1: the things", _texts(m), [fight.data.thing(HERB)["name"]])
	tell("circle leads back to the people, with the noise of L1", m._noise_of_no(), PortFightMenu.TURNS)
	m.act("yes")
	tell("on whom: three of his side", m.list.texts.size() >= 3, true)
	m.act("yes")
	tell("he uses it", fight.thing != null and jack.moves.now == PortFightThing.USES, true)
	tell("it is his until its script begins", state.things[1], {SWORD: 1, HERB: 2})
	_play(5)
	tell("one less", state.things[1], {SWORD: 1, HERB: 1})
	_play(120)
	tell("HP of the first of the list", int(fight.led.values.record["hp"]), mini(95, fight.led.values.most_hp()))
	tell("he is free again", fight.thing, null)
	var ball := -1
	var powder := -1
	for n: String in fight.data.things:
		var t := fight.data.thing(int(n))
		if PortFightThing.possible(t) and int(t.effect) & 0xfff == PortFightThing.FLEE:
			ball = int(n)
		if PortFightThing.possible(t) and int(t.effect) & 0xfff in range(1, 10) and PortFightThing.whom(t) == PortFightThing.FIGHTER and powder < 0:
			powder = int(n)
	if powder >= 0:
		state.things[1] = {powder: 1}
		jack.target = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor
		m = _press("L1,yes,yes")
		tell("%s is to be thrown" % fight.data.thing(powder)["name"], [fight.thing != null, state.things[1]], [true, {powder: 1}])
		PortHarm.luck = func() -> float: return 0.99
		_play(100)
		PortHarm.luck = func() -> float: return 0.0
		tell("and gone from the bag", state.things[1], {})
		tell("the enemy has the ailment", jack.target.effects.ailment, int(fight.data.thing(powder).effect) & 0xfff)
	for f in fight.fighters:
		(f.actor as PortFighter).effects.ailment = 0
		if f.side == 0:
			f.actor.brain = brains[f.actor]
	state.party = [[2, false], [1, false], [47, false]]
	jack.leads = false
	one.leads = true
	one.gauge = 100
	state.flags[PortLinks.KNOWN + PortLinks.LINE] = 1
	tell("the companion begins a link", fight.links.begin(one, PortLinks.LINE, fight.fighters.map(func(f: PortFight.Fighter) -> PortFighter: return f.actor)), true)
	_play(200)
	tell("a member stands and may open the menu, the one who leads the link may not", [jack.link != null, PortFightMenu.is_free(field), fight.links.leads(one) > 0], [true, true, true])
	state.things[1] = {HERB: 1}
	fight.led.values.record["hp"] = 5
	fight.thing = PortFightThing.open(fight, HERB, jack, jack)
	_play(5)
	tell("he uses a thing there", [fight.thing != null, jack.state(), jack.can_attack()], [true, 18, false])
	_play(150)
	tell("it works, and he is in the link still", [int(fight.led.values.record["hp"]) > 5, fight.thing, jack.link != null, jack.state()], [true, null, true, 1])
	fight.links.end(jack.link, true)
	one.leads = false
	jack.leads = true
	for f in fight.fighters:
		(f.actor as PortFighter).brain = null
	_play(60)
	state.things[1] = {ball: 1}
	m = _press("L1,yes")
	tell("Flee Ball: at once, for all", fight.thing != null, true)
	var over := _play(900)
	tell("the fight is over by fleeing", over & 0xff in [5, 6, 36], true)
	print("result %x" % over)
	print("fight_menu_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
