extends SceneTree
## What the playtest has added, by the buttons themselves, in played fights without pictures:  -s port/extras_check.gd
## With a folder behind -- it takes pictures of what is new instead, and needs a window.
## Leads that change hands, auto battle, chosen attacks, spells that grow, healing under the arrow, volty blows for all, the smiths, CP, saving. The numbers are those of its engine.

const WHERE := "142:1020,1020"  # room of the fights and who is fought
const GENIUS := 8                  # Wind Cutter, Healing, Ice Missile
const RIKA := 200                  # Healing for one ally
const FAN := 181                   # heals by his battle script, with a spell that grows

var wrong := 0  # how many tests failed
var data := ""  # folder of the converted data
var field: PortField  # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints what came out, and what should have.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## A button of a controller goes down.
func _press(button: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	root.push_input(e)


## So many rounds of the game.
func _rounds(n: int) -> void:
	for i in n:
		if field.fight and not field.showing:
			_keep()
		field._physics_process(1 / 60.0)


## Nobody falls while something else is looked at.
func _keep() -> void:
	for f in field.fight.fighters:
		if int(f.values.record["hp"]) < _least.get(f, 1):
			f.values.record["hp"] = _least[f]


var _least := {}  # fighter -> HP he is kept at


## A fight in the room of WHERE with these companions; everybody gets 5000 HP.
func _fight(party: Array, foes := WHERE.get_slice(":", 1)) -> void:
	field.state.party.clear()
	for who: int in party:
		field.state.party.append([who, 0])
	field.people.days.back = field.people.room
	field.people.days.fight = {room = WHERE.get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var place := 160
	for who: String in foes.split(","):
		field.people.days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
		place += 1
	field.people.days.fighting = true
	for i in 200:
		if field.fight:
			break
		field._physics_process(1 / 60.0)
	_least.clear()
	if OS.has_environment("SEED"):                           # the same dice for every script, to play one fight again
		for f in field.fight.fighters:
			if f.actor.brain:
				f.actor.brain.dice.seed = hash([int(OS.get_environment("SEED")), f.id, f.copy])
	for f in field.fight.fighters:
		f.values.record["hp_most"] = 5000
		f.values.record["hp_limit"] = 9999
		f.values.record["hp"] = 5000
		_least[f] = 1000


## The fighter with this number, null = not in the fight.
func _of(who: int) -> PortFight.Fighter:
	for f in field.fight.fighters:
		if f.id == who and f.copy == 0:
			return f
	return null


## Rounds until it is so, at most so many; -1 = never.
func _until(what: Callable, most: int) -> int:
	for i in most:
		if what.call():
			return i
		_rounds(1)
	return -1


## Starts a game, then all tests, or the pictures when a folder is named.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	seed(1)
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	field.set_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		OS.kill(OS.get_process_id())
	field.hand_out()
	var keys := []
	for b: String in PortPad.KEYS:
		keys.append_array(PortPad.KEYS[b])
	keys.append_array(PortPad.LOOKS.keys())
	keys.append_array([KEY_F3, KEY_F6, KEY_F11])
	tell("no key has two meanings", keys.filter(func(k: int) -> bool: return keys.count(k) > 1), [])
	PortSettings.kept_in = "user://extras_settings.json"      # SELECT held in a fight writes one
	PortSettings._read()
	for k in ["stick", "battle"]:
		PortSettings.now[k] = 0
	if OS.get_cmdline_user_args():
		await _pictures(OS.get_cmdline_user_args()[0])
		OS.kill(OS.get_process_id())
	_numbers()
	_leads()
	_mage()
	_healer()
	_lost()
	_by_himself()
	_yack()
	_smith()
	for who: int in PortForge.SMITHS:
		_talk_to_smith(who)
	_saved()
	_tempo()
	print("extras_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## What the engine's own tables say of them.
func _numbers() -> void:
	var s := field.state
	s.party = [[2, 0], [GENIUS, 0]]
	tell("Gantz: his combo is the disc's until one is chosen", PortCompanion.combo(s, data, 2), PortCompanion.own_combo(PortCompanion.record(s, data, 2)))
	var begins := PortCompanion.first_level(data, 2)
	var carries := range(begins, 100).map(func(l: int) -> int: return PortCompanion.limit(s, data, 2, l))
	tell("CP never falls with the level", range(1, carries.size()).all(func(i: int) -> bool: return carries[i] >= carries[i - 1]), true)
	tell("at 99 as much as Jack's best weapon", carries[-1], PortCompanion.FULL)
	print("       CP of Gantz at %d, 20, 40, 60, 80, 99: %s" % [begins, [begins, 20, 40, 60, 80, 99].map(func(l: int) -> int: return PortCompanion.limit(s, data, 2, l))])
	var all := PortCompanion.attacks(s, data, 2).map(func(a: Array) -> int: return a[0])
	PortCompanion.choose(s, 2, "circle", [all[-1], all[0], 99])
	tell("a chosen combo, without what he does not have", PortCompanion.combo(s, data, 2), [all[-1], all[0]])
	tell("the computer keeps the disc's", PortCompanion.combo(s, data, 2, false), PortCompanion.own_combo(PortCompanion.record(s, data, 2)))
	PortCompanion.choose(s, 2, "circle", [])
	tell("Genius at 99 knows no more than five at once", PortCompanion.in_turn(s, data, GENIUS, 99).size() <= PortCompanion.MOST, true)
	tell("Ridley's weapon has as many steps as the engine's table", PortForge.most(data, 3), 2)
	tell("and Gantz's", PortForge.most(data, 2), 4)


## L2 and R2 change who is led; what happens when he falls; auto battle.
func _leads() -> void:
	_fight([2, 47])
	var p := field.fight.played
	var jack := _of(1)
	tell("Jack leads", field.fight.led == jack, true)
	_rounds(20)
	_shoulder(p, 1)
	var next := field.fight.led
	tell("R2: another one leads", next != jack, true)
	tell("he has no script now, Jack has", [(next.actor as PortFighter).brain == null, (jack.actor as PortFighter).brain != null], [true, true])
	tell("the bar is his", field.fight_show._bars[0].who == next, true)
	tell("he runs like a leader", (next.actor as PortFighter).pace >= PortFighter.LEADER, true)
	var from := next.actor.at
	field.hand = Vector2(0, -1)
	_rounds(60)
	tell("the stick moves him", (next.actor.at - from).length() > 50, true)
	field.hand = Vector2.ZERO
	var hits := [0]
	var foes := field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)
	var before: int = foes.reduce(func(n: int, f: PortFight.Fighter) -> int: return n + int(f.values.record["hp"]), 0)
	_least[_of(1)] = 1000
	for i in 40:                                         # Jack is left to his script; the one who is led does nothing
		_rounds(30)
	var after: int = foes.reduce(func(n: int, f: PortFight.Fighter) -> int: return n + int(f.values.record["hp"]), 0)
	tell("led by the computer Jack strikes", (jack.actor as PortFighter).blows != null and after < before, true)
	_shoulder(p, -1)
	tell("L2: back", field.fight.led == jack, true)
	tell("Jack has his combo", (jack.actor as PortFighter).blows.combo == field.state.combo(1), true)
	_shoulder(p, 1)
	var fallen := field.fight.led
	_least[fallen] = 0
	(fallen.actor as PortFighter).defeated = true
	_rounds(2)
	tell("the one who is led falls: Jack leads again, no game over", [field.fight.led == jack, field._lost], [true, false])
	(fallen.actor as PortFighter).defeated = false
	_least[fallen] = 1000
	p.set_auto(true)
	tell("auto: Jack has a script and the bar stays his", [(jack.actor as PortFighter).brain != null, field.fight.led == jack], [true, true])
	before = after
	_rounds(900)
	p.set_auto(false)
	tell("off again", (jack.actor as PortFighter).brain, null)
	print("       what was done: ", p.log)
	_end()


## L2 (-1) or R2 (1), pressed again until the lead has changed, two seconds at most: a press while the fight stands still after a hit does not count, that is the rule.
func _shoulder(p: PortPlayed, way: int) -> void:
	var was := field.fight.led
	for i in 120:
		p.shoulder = way
		_rounds(1)
		if field.fight.led != was:
			return


## The fight counts as won, and the page behind it is hurried through.
func _end() -> void:
	field.press_talk()
	_rounds(2)
	for i in 1500:
		if not field.fight:
			break
		field.press_talk()
		field._kick = true
		_rounds(1)
	tell("back in the room", field.fight == null, true)


## The spells Genius has at level 60: one after the other, held back until they are stronger, healing, for the price of a volty blow, and by himself.
func _mage() -> void:
	var s := field.state
	PortRecords.of(s, data, GENIUS)["level"] = 60
	_fight([2, GENIUS])
	var p := field.fight.played
	var f := _of(GENIUS)
	var a := f.actor as PortFighter
	print("       Genius at 60: ", PortCompanion.spells(s, data, GENIUS).map(func(x: Dictionary) -> String: return "%s Lv.%d" % [PortSpellList.called(data, x), x.rank]), ", in turn ", PortCompanion.in_turn(s, data, GENIUS))
	tell("every spell has its movement", PortCompanion.spells(s, data, GENIUS).all(func(x: Dictionary) -> bool: return a.lent.has(PortBlows.motion(PortCompanion.SPELL + x.k))), true)
	p.shoulder = -1
	while field.fight.led != f:
		p.shoulder = 1
		_rounds(1)
	var foe := field.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 1)[0] as PortFight.Fighter
	var cast := []
	for i in 3:
		var n := p.log.size()
		tell("he can begin", _until(func() -> bool: return PortPlayed._can(a), 600) >= 0, true)
		a.target = foe.actor
		for again in 6:                                  # somebody may hit him meanwhile
			field.fight.strike = true
			if _until(func() -> bool: return p.log.slice(n).any(func(x: Array) -> bool: return x[0] == "casts" and x[1] == GENIUS), PortPlayed.PRESS + 2) >= 0:
				break
		cast.append_array(p.log.slice(n).filter(func(x: Array) -> bool: return x[0] == "casts" and x[1] == GENIUS).map(func(x: Array) -> int: return x[2]))
	var turn := PortCompanion.combo(s, data, GENIUS)
	tell("each press the next spell", cast, range(3).map(func(i: int) -> int: return turn[i % turn.size()]))
	_until(func() -> bool: return PortPlayed._can(a), 900)
	field.set_meta("held", true)
	p._cast_next(f, a, false)
	var most := 0.0
	for i in 700:
		p.circle = true
		most = maxf(most, p.factor())
		field.fight.step()
		if p.factor() >= PortPlayed.MOST:
			break
	tell("held long enough: one and a half times", p.factor(), PortPlayed.MOST)
	p.circle = false
	_rounds(2)
	var strong: float = p._scaled[0].blows.attacks[p._scaled[1]]["hits"][0]["power"] / float(p._scaled[2]["hits"][0]["power"]) if p._scaled else 0.0
	tell("the hit of it is as much stronger", snappedf(strong, 0.001), 1.5)
	_until(func() -> bool: return PortPlayed._can(a), 900)
	_least[f] = 100
	f.values.record["hp"] = 100
	var star := a.figure._meshes[a.moves.numbered("healstone1")] as Node3D if a.figure else null
	var seen := []
	var went := []
	p.asks_help = 1
	for i in 900:
		_rounds(1)
		a.show_between(1.0)
		if not went or went[-1] != a.moves.now:
			went.append(a.moves.now)
		if star and (not seen or seen[-1] != star.visible):
			seen.append(star.visible)
		if int(f.values.record["hp"]) > 1000 and seen.size() != 2:
			break
	if star:
		print("       movements on the way: ", went, " ", p.log.slice(-3))
		tell("the star over Genius is only there while he heals", seen, [false, true, false])
	if not _lights():
		print("       without the lengths of missiles: healing is not looked at")
	else:
		tell("Genius's own healing is for himself, 30 %", [int(f.values.record["hp"]) > 1500, p.arrow()], [true, null])
	_least[f] = 1000
	var n := 0
	_until(func() -> bool: return PortPlayed._can(a), 900)
	a.gauge = 100
	n = p.log.size()
	a.target = foe.actor
	p._wishes = PortPlayed.WISH
	_until(func() -> bool: return p.log.size() > n, 200)
	tell("square: the next spell at once, for the price of a volty blow", [p.log.size() > n and p.log[n][0] == "casts", a.gauge <= 91], [true, true])
	_shoulder(p, 1)
	while field.fight.led.id != 2:
		p.shoulder = 1
		_rounds(1)
	var g := field.fight.led.actor as PortFighter
	_until(func() -> bool: return PortPlayed._can(g), 600)
	g.gauge = 100
	n = p.log.size()
	p._wishes = PortPlayed.WISH
	_until(func() -> bool: return p.log.size() > n, 200)
	print("       ", p.log.slice(n), " gauge ", g.gauge)
	var before := p.log.size()
	_rounds(2400)
	tell("the computer's Genius casts what he has learned", p.log.slice(before).any(func(x: Array) -> bool: return x[1] == GENIUS and x[2] >= PortCompanion.SPELL), true)
	_end()


## The light of a healing needs the lengths of movements the missiles take from their figures (missiles.gd); until that is there nobody is healed.
func _lights() -> bool:
	return "lengths" in PortMissiles.Missile.new()


## L3: Rika heals whoever the arrow stands over.
func _healer() -> void:
	var s := field.state
	PortRecords.of(s, data, RIKA)["level"] = 40
	_fight([2, RIKA])
	var p := field.fight.played
	while field.fight.led.id != RIKA:
		p.shoulder = 1
		_rounds(1)
	var a := field.fight.led.actor as PortFighter
	var jack := _of(1)
	var hurt := _of(2)
	for f in [jack, hurt]:
		_least[f] = 100
		f.values.record["hp"] = 300 if f == jack else 100
	var enemy := a.target
	var n := p.log.size()
	p.asks_help = 1
	_until(func() -> bool: return p.arrow() != null, 600)
	tell("L3: the arrow is over the one who is worst off", p.arrow() == hurt.actor, true)
	field._side_way = 1
	_rounds(1)
	var other := p.arrow()
	tell("right: over another one", other != null and other != hurt.actor, true)
	while p.arrow() and p.arrow() != jack.actor:
		field._side_way = 1
		_rounds(1)
	_until(func() -> bool: return int(jack.values.record["hp"]) > 1000, 900)
	print("       ", p.log.slice(n), ", Jack ", jack.values.record["hp"], ", Gantz ", hurt.values.record["hp"], " of 5000")
	if _lights():
		tell("he is healed, by 25 %", absi(int(jack.values.record["hp"]) - 300 - 1250) < 60, true)
	_until(func() -> bool: return PortPlayed._can(a), 600)
	_rounds(3)
	tell("and she looks at an enemy again", a.target == null or a.target.side != 0, true)
	a.spell.pause = PortSpell.PAUSE                      # as after a miracle: it runs out also for whom the player leads
	_rounds(int(PortSpell.PAUSE) + 30)
	tell("led by hand: the next miracle may come", [field.fight.led.actor == a, a.spell.pause], [true, 0.0])
	_end()


## A key of the keyboard goes down or up, as a real event.
func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## Does the fight go on in this round, with neither a freeze, a page nor the sign of a link?
func _goes_on() -> bool:
	return field.fight.still <= 1 and not field.fight.is_held() and not field.fight.blast


## Down in a moment in which everything goes on, one round, up again.
func _tap(k: Key) -> void:
	_until(_goes_on, 600)
	_key(k, true)
	_rounds(1)
	_key(k, false)


## Has L3 been taken as a wish for help within these rounds?
func _wished(p: PortPlayed, most: int) -> bool:
	return _until(func() -> bool: return p._asked > 0 or p.arrow() != null, most) >= 0


## L2, R2 and L3 while the fight stands still after a hit or for the page of the Analysis Ball are lost, also the one that closes the page and one that is still held when the fight goes on.
func _lost() -> void:
	PortRecords.of(field.state, data, RIKA)["level"] = 40
	_fight([2, RIKA])
	var fight := field.fight
	var p := fight.played
	_rounds(20)
	var jack := fight.led
	var foe := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0] as PortFight.Fighter
	_tap(KEY_G)
	tell("G, the key for R2, hands the lead on while the fight goes on", fight.led != jack, true)
	for i in 10:
		if fight.led == jack:
			break
		_tap(KEY_Q)
		_rounds(1)
	tell("and Q, the key for L2, gives it back", fight.led == jack, true)
	for k: Key in [KEY_G, KEY_Q]:
		var called := "R2" if k == KEY_G else "L2"
		_until(_goes_on, 600)
		fight.still = 10
		_key(k, true)
		_rounds(3)
		_key(k, false)
		tell("%s in the freeze after a hit: it still stands" % called, fight.still > 1, true)
		_until(_goes_on, 60)
		_rounds(10)
		tell("%s in the freeze after a hit is lost" % called, fight.led == jack, true)
		_until(_goes_on, 600)
		fight.still = 4
		_key(k, true)
		_rounds(20)
		_key(k, false)
		_rounds(3)
		tell("%s held until it goes on is lost too" % called, fight.led == jack, true)
		_until(_goes_on, 600)
		fight.card = PortEnemyCard.new(fight, foe.actor)
		_rounds(5)
		_key(k, true)
		_rounds(3)
		_key(k, false)
		_rounds(PortEnemyCard.DEAF)
		tell("%s while the page of the Analysis Ball is deaf: it stays, the lead too" % called, [fight.card != null, fight.led == jack], [true, true])
		_key(k, true)
		_rounds(1)
		_key(k, false)
		_rounds(10)
		tell("%s closes the page and does nothing else" % called, [fight.card == null, fight.led == jack], [true, true])
	for i in 200:
		if fight.led.id == RIKA:
			break
		p.shoulder = 1
		_rounds(1)
	_until(_goes_on, 600)
	fight.still = 10
	_key(KEY_R, true)
	_rounds(3)
	_key(KEY_R, false)
	tell("L3 in the freeze after a hit is lost", _wished(p, 60), false)
	_until(_goes_on, 600)
	fight.card = PortEnemyCard.new(fight, foe.actor)
	_rounds(5)
	_key(KEY_R, true)
	_rounds(3)
	_key(KEY_R, false)
	_rounds(PortEnemyCard.DEAF)
	_key(KEY_R, true)
	_rounds(1)
	_key(KEY_R, false)
	tell("L3 on the page of the Analysis Ball only closes it", [_wished(p, 60), fight.card == null, fight.led.id], [false, true, RIKA])
	_tap(KEY_R)
	tell("and calls for help while the fight goes on", _wished(p, 10), true)
	_end()


## Fan led by the computer: his script remembers a friend and keeps the enemy as target. The spell lent for it is for the friend.
func _by_himself() -> void:
	var s := field.state
	PortRecords.of(s, data, FAN)["level"] = 60
	_fight([2, FAN])
	var p := field.fight.played
	var f := _of(FAN)
	var a := f.actor as PortFighter
	var jack := _of(1)
	var foe := field.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 1)[0] as PortFight.Fighter
	var heals := PortCompanion.own_helps(PortCompanion.record(s, data, FAN)).filter(func(h: Dictionary) -> bool: return h.kind == 3 and h.effect == PortCompanion.HEALS)
	tell("Fan has a miracle that heals", heals.is_empty(), false)
	if not field.fight.missiles.get("_names"):
		print("       battle/missiles.json is an older one: whom he heals is not checked")
	elif heals:
		tell("he can begin", _until(func() -> bool: return PortPlayed._can(a), 600) >= 0, true)
		_least[jack] = 100
		_least[foe] = 100
		jack.values.record["hp"] = 300
		foe.values.record["hp"] = 1000
		a.target = foe.actor
		a.brain.remembered = jack.actor
		tell("the script's healing is done with a learned spell", p._by_script(heals[0].n, f), 1)
		var most := 0                                    # the most HP the enemy has had since
		for i in 400:
			a.brain.remembered = jack.actor
			_rounds(1)
			most = maxi(most, int(foe.values.record["hp"]))
			if int(jack.values.record["hp"]) > 1000:
				break
		tell("Jack is healed", int(jack.values.record["hp"]) > 1000, true)
		tell("and not the enemy", most <= 1000, true)
	_end()


## A fight against a Tsuchinoko leaves the flag behind for which Yack asks (795); one against others does not.
func _yack() -> void:
	field.state.flags[0x1f1] = 0
	_fight([2])
	tell("a fight against others leaves no flag for Yack", field.state.flags[0x1f1], 0)
	_end()
	_fight([2], "1005")
	tell("one against a Tsuchinoko does", field.state.flags[0x1f1], 1)
	_end()


## Somewhere round him from where he can be talked to.
func _stand_by(one: PortPeople.One) -> void:
	for far in [130, 200, 270]:
		for i in 8:
			var way := one.actor.heading + i * PI / 4
			field.jack.enter(field.ground, one.actor.at + Vector3(sin(way), 0, cos(way)) * far, way + PI)
			_rounds(2)
			if field.people.whom_to_talk_to() == one:
				return


## Through his own script: he is talked to, "Forge" is chosen, his page opens; behind it the talk goes on and ends.
func _talk_to_smith(who: int) -> void:
	var people := field.people
	var smith: PortPeople.One = people.ones[who]
	field.state.party = [[2, 0]]
	field.set_meta("pages", true)
	for i in 24:                                         # until an hour at which he is in his shop
		if field.enter("%x" % smith.room, 1):
			_rounds(30)
			if smith.actor and smith.actor.shown:
				_stand_by(smith)
				if people.whom_to_talk_to() == smith:
					break
		field.state.clock += PortState.HOUR
		_rounds(20)
	var asked := false
	var said := []
	_rounds(50)                                          # after a talk nobody answers for 48
	field.press_talk()
	var quiet := 0                                       # rounds without a word: his script stands still between the answer and the page
	for i in 1500:
		_rounds(1)
		quiet = 0 if people.talking() or people.message.up else quiet + 1
		if field.page or quiet > 60:
			break
		var m := people.message
		if m.up and not m.writing():
			var page: Dictionary = m._pages[m._page]
			if not said or said[-1] != page["text"]:
				said.append(page["text"])
			if page.has("forge") and not asked:
				asked = true
				m._choice = 3
			if i % 10 == 0:
				field.press_talk()
	tell("smith %d in room %x offers it" % [who, smith.room], asked, true)
	tell("and opens his page", field.page is PortForgePage, true)
	if not field.page:
		var at := smith.actor.at if smith.actor else Vector3.ZERO
		var near_by := people.whom_to_talk_to()
		print("       he said: %s; he is at %s, seen %s, calm %d, plan %d, Jack at %s, would talk to %d" % [said, at, smith.actor.shown if smith.actor else false, smith.calm, smith.number, field.jack.at, near_by.id if near_by else 0])
		return
	field.page.close(2)
	PortLookGoes.drop()                                  # no picture comes between these rounds, so the page would never have slid out
	for i in 1500:
		_rounds(1)
		if not people.talking() and not people.message.up:
			break
		if i % 10 == 0:
			if people.message.up and people.message._pages[people.message._page].has("forge"):
				people.message._choice = 4
			field.press_talk()
	tell("the talk ends", [people.talking(), field.page], [false, null])


## The answer "Forge", its page, prices and what a step adds.
func _smith() -> void:
	var s := field.state
	s.party = [[2, 0]]
	var said := [[0], [{who = 0, text = "What is it?\nBuy\nSell\nLeave", choices = 3, key = true, wait = -1}]]
	var asked := PortForge.asks(s, data, PortForge.SMITHS[0], said)
	tell("one more answer before the last", asked[1][0].text.split("\n"), PackedStringArray(["What is it?", "Buy", "Sell", "Forge", "Leave"]))
	tell("not with anybody else", PortForge.asks(s, data, 113, said) == said, true)
	tell("what his script hears", [1, 2, 3, 4].map(func(i: int) -> int: return PortForge.answer(asked[1][0], i)), [1, 2, 1, 3])
	PortForge.answer(asked[1][0], 3)
	field.set_meta("pages", true)
	PortForge.smith = PortForge.SMITHS[0]
	PortRecords.set_value(s, data, 1, 0x06, 10000)
	field._box_page(PortGoods.BUY, PortForge.SMITHS[0], 0, 0)
	var page := field.page as PortForgePage
	tell("his page opens", page != null, true)
	if page:
		if page.picture:
			page.picture.paint()
			tell("his money stands there at once and does not run up", (page.picture as PortLookForge)._shown, 10000)
		var before := PortMenu.values_of(s, data, 2).attack
		page.act("yes")
		page.above.act("yes")
		tell("a step stronger, 3000 dearer", [PortForge.step(s, 2), PortMenu.values_of(s, data, 2).attack - before, PortGoods.money(s, data, 1)], [1, PortForge.WORTH, 7000])
		page._chosen(0)
		page.above.act("yes")
		tell("the second costs 6000", [PortForge.step(s, 2), PortGoods.money(s, data, 1)], [2, 1000])
		tell("no money for the third", page.list.texts[0][2], false)
		page.close(1)
	field.page = null
	tell("the hammer: seconds, and not silent", [PortForge.hammer(1, false).get_length(), PortForge.hammer(1, true).get_length()], [2.4, 3.0])
	var bare := PortPeople.new()
	bare.free()
	_fight([2])
	var f := _of(2)
	tell("in a fight it counts too", f.values.attack - f.values.with_bonus("atk") - int(f.values.weapon["weapon"]["strength"]), 2 * PortForge.WORTH)
	_end()


## What was chosen, forged and lent is in the saved game, and a game without it can be loaded.
func _saved() -> void:
	var s := field.state
	s.party = [[2, 0]]
	PortCompanion.choose(s, 2, "circle", [0])
	var own := int(PortRecords.of(s, data, 2).get("ability", 0))
	s.flags[PortCombo.LEVELS + 3 * 4] = 1
	var there := PortCompanion.abilities(s, data, 2)
	if there.size() > 1:
		PortCompanion.use_ability(s, data, 2, there[-1])
		tell("an ability of Jack's", int(PortRecords.of(s, data, 2)["ability"]), there[-1])
		PortCompanion.rest(s, data, true)
		tell("his own while it is counted up", int(PortRecords.of(s, data, 2)["ability"]), own)
		PortCompanion.rest(s, data, false)
	var all := PortCompanion.ornaments(s, data, 2)
	if all:
		var o: Array = all.filter(func(x: Array) -> bool: return not x[2])[0] if all.any(func(x: Array) -> bool: return not x[2]) else []
		if o:
			tell("an ornament is put on", [PortCompanion.put_on(s, data, 2, 0, o[0], o[1]), s.worn_by(2).has(o[0])], [true, true])
			PortCompanion.take_off(s, data, 2, o[0])
			tell("and off", s.worn_by(2).has(o[0]), false)
	tell("there is an ornament to put on", all.size() > 0, true)
	var kept: Dictionary = JSON.parse_string(JSON.stringify(PortSave.take(field)))
	var fresh := PortState.new()
	for name: String in ["chosen", "lent"]:
		fresh.set(name, JSON.to_native(kept.state[name]))
	tell("saved: what was chosen", fresh.chosen, s.chosen)
	tell("the combo behind it", PortCompanion.combo(fresh, data, 2), [0])


## Turbo on and off.
func _tempo() -> void:
	PortTurbo.turn(true)
	tell("turbo: rounds in a second", Engine.physics_ticks_per_second, 60 * int(PortSettings.now.turbo))
	PortTurbo.turn(false)
	tell("and back", Engine.physics_ticks_per_second, 60)
	field.fight = null


# ---- pictures

## One picture after so many pictures of waiting.
func _shot(to: String, name: String, wait := 40) -> void:
	for i in wait:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(to.path_join("extras_%s.png" % name))
	print("picture ", name)


## Opens a page in the game.
func _show(p: PortPage) -> PortPage:
	field._show_page(p)
	return p


## Pictures of every page and sign that was added, into this folder.
func _pictures(to: String) -> void:
	var s := field.state
	field.set_process(true)
	for who in [2, GENIUS, RIKA]:
		PortRecords.of(s, data, who)["level"] = 40
	s.party = [[2, 0], [GENIUS, 0], [RIKA, 0]]
	for n in [3, 7, 12]:
		s.flags[PortCombo.LEVELS + 3 * (n - 1)] = 1
	PortRecords.set_value(s, data, 1, 0x06, 25000)
	PortForge.raise(s, 2)
	_rounds(5)
	var page := _show(PortStatusPage.open(field)) as PortStatusPage
	page._turned(1)
	await _shot(to, "status")
	page._turned(1)
	page._chosen(page._what.find([PortStatusPage.ATTACK, 0]))
	await _shot(to, "attacks")
	(page.above as PortCompanionPage)._chosen(1)
	(page.above as PortCompanionPage)._chosen(0)
	await _shot(to, "attacks2")
	page.above.close(false)
	page._turned(1)
	await _shot(to, "status2")
	page._chosen(page._what.find([PortStatusPage.SUPPORT, 0]))
	await _shot(to, "support")
	page.above.close(false)
	page._chosen(page._what.find([PortStatusPage.SKILL, 0]))
	await _shot(to, "skills")
	page.above.close(null)
	page.close(null)
	await process_frame
	PortForge.smith = PortForge.SMITHS[0]
	PortForge.open_next = true
	field.set_meta("pages", true)
	field._box_page(PortGoods.BUY, PortForge.SMITHS[0], 0, 0)
	await _shot(to, "forge")
	field.page.act("yes")
	await _shot(to, "forge2")
	field.page.above.act("yes")
	await _shot(to, "forge3")
	field.page.close(1)
	await process_frame
	var settings := _show(PortSettings.new())
	settings.list.move(9)
	settings._moved()
	await _shot(to, "settings")
	settings.close(null)
	await process_frame
	_show(PortControls.new())
	await _shot(to, "controls")
	field.page.close(null)
	await process_frame
	_fight([2, GENIUS, RIKA])
	var p := field.fight.played
	for i in 200:                                        # the picture that whirls into the fight needs real ones; until then no round counts
		await process_frame
		_rounds(1)
	while field.fight.led.id != RIKA:
		p.shoulder = 1
		_rounds(1)
	_rounds(60)
	await _shot(to, "lead", 3)
	_least[_of(2)] = 100
	_of(2).values.record["hp"] = 100
	var a := field.fight.led.actor as PortFighter
	_until(func() -> bool: return PortPlayed._can(a), 600)
	PortPad.made_up = []
	p.asks_help = 1
	for i in 85:
		p.circle = true
		field.fight.step()
		field.fight_show.step()
		field._round_done()
	await _shot(to, "arrow", 3)
	while field.fight.led.id != GENIUS:
		p.shoulder = 1
		_rounds(1)
	a = field.fight.led.actor as PortFighter
	_until(func() -> bool: return PortPlayed._can(a), 600)
	p._cast_next(field.fight.led, a, false)
	for i in 100:
		p.circle = true
		field.fight.step()
		field.fight_show.step()
		field._round_done()
	await _shot(to, "ring", 3)
	p.circle = false
	_until(func() -> bool: return PortPlayed._can(a), 900)
	p.asks_help = 1
	_until(func() -> bool: return a.moves.now > PortCompanion.SPELL and a.moves.time > 35, 300)
	await _shot(to, "star", 3)
	field.rewards.experience = 9000
	for who in [2, GENIUS, RIKA]:
		var r := PortRecords.of(s, data, who)
		var next := range(41, 90).filter(func(l: int) -> bool: return PortCompanion.limit(s, data, who, l) > PortCompanion.limit(s, data, who, l - 1))[0] as int
		r["experience"] = PortRecords.needs(data, int(r["curve"]), next) - 300
		r["level"] = next - 1
	field.press_talk()
	_rounds(2)
	var cp_up := false
	for i in 3000:
		if not field.showing:
			break
		if field.showing.stage < PortResultShow.COUNT:
			field.press_talk()
		_rounds(1)
		# "CP UP" stands on the card of the new level while that shows its new numbers
		if field.showing and field.showing._rows.any(func(r: Dictionary) -> bool: return r.card and r.new and r.more_cp):
			cp_up = true
			break
	tell("CP UP on the card of a new level", cp_up, true)
	_rounds(10)
	await _shot(to, "cp", 3)
