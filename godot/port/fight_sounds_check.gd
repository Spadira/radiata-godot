extends SceneTree
## The noises a fight orders itself, beside those of its movements: how loud, from where, and when none. Every expected number is one of the original's functions named with it.
## Run: --headless -s port/fight_sounds_check.gd

const MARKED := 1 << 24            # in the third word of an order: he brings his voice
const FOES := [[1061, 0], [1062, MARKED], [1063, MARKED], [1064, MARKED]]      # enemies that have a set of voices

var wrong := 0                     # faults
var field: PortField               # the game
var sound: PortSound               # its noises, noted


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Begins a fight in the wood and stops it; then one thing after the other.
func _go() -> void:
	PortField.silent = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new("", true), "12", 1)
	field.state.clock = 12 * 216000
	field.hand_out()
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x12, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	for i in FOES.size():
		field.people.days.against(FOES[i][0], 0, PackedInt64Array([160 + i, 20, 1 | FOES[i][1]]))
	field.people.days.fighting = true
	field.people.sound.noting = true
	for i in 900:
		await physics_frame
		# Do not freeze the fight mid-flinch. The link sound test needs a ready leader.
		if field.fight and i > 200 and field.fight.led and field.fight.led.actor.state() in [1, 2]:
			break
	if not field.fight:
		print("fight_sounds_check: 1 WRONG: no fight")
		OS.kill(OS.get_process_id())
	field.set_physics_process(false)
	sound = field.people.sound
	tell("the room of the fight comes", sound.notes.filter(func(n: Array) -> bool: return n[0] == "0" and n[1] in [0x63, 0x64]).map(func(n: Array) -> Array: return [int(n[1]), int(n[2])]), [[0x63, 112], [0x64, 127]])
	_opening(data)
	_voices()
	_ailments()
	_hits()
	_target()
	_links()
	_full(data)
	await _question()
	_cry()
	print("fight_sounds_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Prints one line and counts it when it is not as it should be.
func tell(what: String, got: Variant, should: Variant) -> void:
	var fits: bool = got == should
	wrong += int(not fits)
	print("%s %s: %s%s" % ["right" if fits else "WRONG", what, got, "" if fits else " in place of %s" % [should]])


## What was ordered since the last time: [number, loudness] each. The room's own noises, which begin when it shows, are for room_sounds_check.
func _ordered() -> Array:
	var out := sound.notes.filter(func(n: Array) -> bool: return not String(n[0]).begins_with("r")).map(func(n: Array) -> Array: return [int(n[1]), int(n[2])])
	sound.notes.clear()
	return out


## The room shows with a noise, and half a second later "Ambushed!" with another, both at full loudness (script 1 of the scenes 1 to 4 beside a fight).
func _opening(data: String) -> void:
	if not field.word:
		field.word = PortBigWord.open(data, Mods.new("", true), PortBigWord.SURPRISE)
	field._seen_for = 0
	_ordered()
	var came := []
	for i in 60:
		field._open_round()
		for n: Array in _ordered():
			came.append([i] + n)
	tell("round, noise and loudness of the opening", came, [[0, 0x64, 127], [30, 0x12, 127]])


## Two enemies at most bring their voices, and only those marked for it (Fight_LoadEnemies).
func _voices() -> void:
	var there := FOES.map(func(x: Array) -> bool: return sound.slots.find_key("a%d" % (10000 + int(x[0]))) != null)
	tell("voices of one without the mark and three with it", there, [false, true, true, false])
	tell("Jack has his", sound.slots.find_key("a10001") != null, true)


## They begin and end louder than a blow, and go along with whoever has them (Fighter_PlaySound, the _Update and _End functions of the ailments).
func _ailments() -> void:
	var foe := _foe()
	var fight := field.fight
	for which in range(PortSigns.PARALYZED, PortSigns.CURSED + 1):
		_ordered()
		var row := []
		for now: int in [which, 0]:
			foe.effects.ailment = now
			fight.signs.step()
			for n: Array in fight.signs.heard:
				field.fight_show._noise_at(0, n[0], n[2] if n.size() > 2 else PortFightShow.LOUD, n[1])
			fight.signs.heard.clear()
			row += _ordered()
		var how: Dictionary = PortSigns.KINDS[which]
		tell("ailment %d begins and ends" % which, row, [[how.heard, 127], [how.over, 127]])
	_moves_with("an ailment", foe)


## The last noise ordered: does it come along when he is somewhere else?
func _moves_with(what: String, who: PortFighter, should := true) -> void:
	if not sound.voices:
		tell(what + " is played", false, true)
		return
	var v: PortSound.Voice = sound.voices[-1]
	var before: Vector3 = v.place.call()
	who.at.x += 300
	tell(what + (": the noise goes along with him" if should else ": the noise stays at the spark"), (v.place.call() as Vector3).distance_to(before) > 299, should)
	who.at.x -= 300


## A blow: missed, guarded, through the guard, plain with and without a spark (Fighter_TakeHit).
func _hits() -> void:
	sound.stop(15, 0, 0, 1)                              # nothing has ended by itself here, and the places are not without number
	for i in 3:
		sound.step(field.state.clock)
	var foe := _foe()
	var f: PortFight.Fighter = field.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.actor == foe)[0]
	var jack := field.fight.led.actor as PortFighter
	for x: Array in [
			["missed", {missed = true}, 4111, [0x11, 220], true],
			["guarded", {how = PortHarm.GUARDED}, 4111, [0x43, 112], false],
			["through the guard", {how = PortHarm.BROKEN}, 4111, [0x45, 112], false],
			["plain, without a spark of its own", {}, 0, [0x40, 112], true]]:
		var d := {damage = 5, missed = false, critical = false, how = 0, by = jack, from = foe.at, hit = {"damage": 1, "m18": 0x40, "m4": x[2], "m3": 0, "me": 1}}
		d.merge(x[1], true)
		_ordered()
		field.fight_show._tell(f, foe, d)
		tell("a blow, " + x[0], _ordered(), [x[3]])
		_moves_with("a blow, " + x[0], foe, x[4])
	_seen_by(f, foe, jack)


## Which movement of the figure of sparks that is, and its colour by the guarded hits in a row (Fighter_TakeHit; HitSpark_Table counts from 0, movements from 1).
func _seen_by(f: PortFight.Fighter, foe: PortFighter, jack: PortFighter) -> void:
	var show := field.fight_show
	var row: Array = foe.hits[1]
	for x: Array in [
			["guarded once", {how = PortHarm.GUARDED}, 1, 3, Vector3(0.3, 0.4, 1.3)],
			["guarded twice", {how = PortHarm.GUARDED}, 2, 3, Vector3(1, 0.55, 1)],
			["guarded four times", {how = PortHarm.GUARDED}, 4, 3, Vector3(1.7, 0.4, 0.2)],
			["through the guard", {how = PortHarm.BROKEN}, 0, 4, Vector3.ONE],
			["critical", {critical = true}, 0, 8, Vector3.ONE],
			["plain, with a movement of its own", {}, 0, 2, Vector3.ONE]]:
		var d := {damage = 5, missed = false, critical = false, how = 0, by = jack, from = foe.at, hit = {"damage": 1, "m18": 0x40, "m4": 4001, "m3": 2, "me": 1}}
		d.merge(x[1], true)
		foe.hits[1] = [x[2], 75.0]
		show._tell(f, foe, d)
		var m: PortMark = show._sparks[-1]
		tell("the spark of a blow, " + x[0], [m.file, m._moves.now, m.tone], ["1997", x[3], x[4]])
	foe.hits[1] = row
	for number: int in [PortLinks.ATTACK, PortLinks.LINE]:            # only a blow out of an Attack Link has a second one, a metre before the first
		var link := PortLinks.Link.new()
		link.number = number
		jack.link = link
		var had := show._sparks.size()
		show._tell(f, foe, {damage = 5, missed = false, critical = false, how = 0, by = jack, from = foe.at, hit = {"damage": 1, "m18": 0x40, "m4": 4001, "m3": 2, "me": 1}})
		var new_ones := show._sparks.slice(had).map(func(m: PortMark) -> Array: return [m.file, m._moves.now, m.tone])
		tell("the sparks of a blow in link %d" % number, new_ones, [["1997", 2, Vector3.ONE]] + ([["1997", 2, Vector3(0.9, 0.2, 0.1)]] if number == PortLinks.ATTACK else []))
		if number == PortLinks.ATTACK and new_ones.size() == 2:
			tell("how far apart, cm", roundi(show._sparks[-1].at.distance_to(show._sparks[-2].at)), 100)
	jack.link = null
	_ordered()


## Only a target he picks himself is heard, and holding one ends in silence when somebody else is led (PadBrain_PickTarget, PadBrain_EndLead).
func _target() -> void:
	var show := field.fight_show
	var jack := field.fight.led.actor as PortFighter
	var foes := field.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != 0).map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	jack.target = null
	jack.pick(foes)
	_ordered()
	show._follow_target()
	tell("he picks one", _ordered(), [[0xc, 112]])
	show._follow_target()
	jack.target = foes[1] if jack.target != foes[1] else foes[0]
	show._follow_target()
	tell("another one is given to him", _ordered(), [])
	jack.holds = true
	show._follow_target()
	tell("he holds him", _ordered(), [[1, 112]])
	var other: PortFight.Fighter = field.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != 0)[0]
	var before := field.fight.led
	field.fight.led = other
	other.actor.target = jack
	show._follow_target()
	tell("another one is led", _ordered(), [])
	field.fight.led = before
	show._follow_target()
	tell("and he again: he holds nobody", [_ordered(), jack.holds], [[], false])


## The page of links: it opens, a button without a link, a link not learned (BattleMenu_StepClosed, LinkPage_ReadPad).
func _links() -> void:
	var page := field.link_choice
	page.up = 0
	field.state.flags[PortLinks.KNOWN + 1] = 1
	field.state.flags[PortLinkChoice.LOCK] = 0
	_ordered()
	var key := InputEventJoypadButton.new()
	if not page.may_open():
		tell("the page of links may open", false, true)
		return
	page.pressed(key, "left")
	tell("the page of links opens", _ordered(), [[1, 112]])
	for i in 8 * 4:
		field.state.flags[PortLinksPage.CROSS + i] = 0
	page.choose(0)
	tell("a button without a link", _ordered(), [[3, 112]])
	page.up = 0
	var jack := field.fight.led.actor as PortFighter
	var all := field.fight.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	for a: PortFighter in all:                           # all on one side for once, and none of the party, so that a link is possible
		a.side = 2
	jack.gauge = 100
	var fits := range(1, 11).filter(func(n: int) -> bool: return field.fight.links.can(jack, n, all).size() > 0)
	tell("a link is possible", fits.size() > 0, true)
	if not fits:
		return
	for i in 8:
		field.state.flags[PortLinksPage.CROSS + i] = int(fits[0]) >> i & 1
	for knows: bool in [false, true]:
		field.state.flags[PortLinks.KNOWN + fits[0]] = int(knows)
		page.up = PortLinkChoice.OPEN
		page.choose(0)
		tell("a link he %s: noise, and the page is gone" % ("knows" if knows else "has not learned"), [_ordered(), page.up], [[[1 if knows else 3, 112]], 0])


## "Inventory is full" sounds like something refused, every other notice like news (ResultPage_StepItems).
func _full(data: String) -> void:
	var show := PortResultShow.new(field.fight, data, {}, sound)
	for x: Array in [[{text = "", full = true}, 3], [{text = ""}, 0x12]]:
		var notes: Array[Dictionary] = [x[0]]
		show._notes = notes
		_ordered()
		show._show_note()
		tell("a notice%s" % (": no room" if x[0].has("full") else ""), _ordered(), [[x[1], 112]])
	show.free()


## "End?" of the exchange: yes makes no noise of its own, no does (DiscardQuestion_ReadPad).
func _question() -> void:
	var heard := []
	for at in 2:
		var q := PortQuestion.ask("", ["yes", "no"], at)
		q.silent = 0
		q.picture = null
		heard.append(q._noise_of_yes())
		q.free()
	tell("End? yes, no", heard, [-1, PortPage.CHOOSE])
	PortPage.speak_by(sound)
	var page := PortExchangePage.open(field, [[81, 1]], null)
	field._show_page(page)
	for i in 5:
		await process_frame
	page.things.at = page.things.end()
	_ordered()
	page.act("yes")
	tell("the end of the exchange chosen", _ordered(), [[PortPage.CHOOSE, 112]])
	page.act("yes")
	tell("and \"End?\" answered with yes: nothing until the page before goes", [_ordered(), page._over], [[], true])


## Who is struck while he speaks cries out: words and a noise of his own set (Cmd75_Sound).
func _cry() -> void:
	var c := PortCalls.Call.new()
	c.who = field.fight.led.actor
	c.number = PortCalls.CRY
	c.kind = PortCalls.kind_of(PortCalls.CRY)
	_ordered()
	tell("he cries", field.calls._play(c), true)
	tell("and is heard", _ordered(), [[3, 127]])


## The first enemy.
func _foe() -> PortFighter:
	return field.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != 0)[0].actor
