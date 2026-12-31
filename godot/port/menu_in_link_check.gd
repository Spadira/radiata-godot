extends "res://port/fight_rules_check.gd"
## The big menu opened in the middle of a link or by whoever leads instead of Jack, and closed again:  -s port/menu_in_link_check.gd


## What of a fighter has to be the same before a link and after it.
func _all_of(a: PortFighter) -> Dictionary:
	var bonus := {}
	for k: String in a.values.bonus:
		if a.values.bonus[k]:
			bonus[k] = a.values.bonus[k]
	return {own = a.effects._own.duplicate(), attack = a.values.attack, defence = a.values.defence, sharp = a.values.sharp, bonus = bonus, pace = a.effects.much(57)}


## Wave, Guard and Kamikaze Link with shared abilities; the menu is closed once and twice in them.
func _links() -> void:
	for number: int in [PortLinks.WAVE, PortLinks.GUARD, PortLinks.KAMIKAZE]:
		for times in [0, 1, 2]:
			var f := _fight()
			var both: Array[PortFighter] = [_one(f, 1), _one(f, 2)]
			var can := [[22, 2], [1, 3]]                 # HP each second; attack
			for i in 2:
				both[i].values.record["ability"] = can[i][0]
				both[i].values.record["ability_level"] = can[i][1]
				both[i].effects.renew()
			var before := both.map(_all_of)
			var l := PortLinks.Link.new()
			l.number = number
			l.members.assign(both)
			for a in both:
				a.link = l
				l.how[a] = {step = 0, near = a.near}
				a.effects.share_abilities(can)
				f.links._take_in(l, a)
			var inside := both.map(_all_of)
			for i in times:
				for a in both:
					a.effects.renew()
			tell("link %d, menu closed %d times: in the link nothing changes" % [number, times], both.map(_all_of) == inside, true)
			for a in both:
				f.links._let_go(l, a)
				a.link = null
			tell("and after it all is as before", both.map(_all_of) == before, true)
			f.free()


## The computer leads Jack: with another kind of weapon he goes on with combos as its style says, at once and also when he is led by hand meanwhile.
func _style() -> void:
	var f := _fight()
	f.played = PortPlayed.open(f, f._state, data)
	var jack := f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 1)[0] as PortFight.Fighter
	var a := jack.actor as PortFighter
	f.played.hand(f.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id == 2)[0])
	var kinds := []
	var styles := []
	for n: int in _a_weapon_each():
		jack.values.dress([n])
		f.played.other_weapon(jack)
		kinds.append(f._sort(jack.values.weapon))
		styles.append(a.brain.style if a.brain else null)
	tell("a weapon of each kind", kinds, [1, 2, 3, 4])
	tell("the style of each", styles, PortPlayed.STYLES)
	a._guard_in = 1
	f.played.hand(jack)
	tell("the lead comes in the round before his guard begins: he is free to act", [a._guard_in, a.state()], [0, 1])
	jack.values.dress([_a_weapon_each()[0]])
	f.played.other_weapon(jack)
	tell("led by hand he gets no script", a.brain, null)
	f.free()


## The first weapon of each of Jack's four kinds in the disc's list.
func _a_weapon_each() -> Array:
	var all := PortFightData.new(data)
	var out := []
	for kind in [1, 2, 3, 4]:
		for n in range(1, 700):
			var t := all.thing(n)
			if t and t.get("weapon") and int(t["weapon"]["sort"]) == kind:
				out.append(n)
				break
	return out


## A companion with a chosen ability: on the other side in a fight, away from the party and back again; and an opponent's poison ends with the fight, that of the party stays.
func _his_own() -> void:
	var s := PortState.new()
	s.party = [[2, false]]
	var own := int(PortRecords.of(s, data, 2)["ability"])
	var lent := 1 if own != 1 else 2
	s.flags[PortCombo.LEVELS + (lent - 1) * 3] = 1
	PortCompanion.use_ability(s, data, 2, lent)
	tell("chosen for him", int(PortRecords.of(s, data, 2)["ability"]), lent)
	var f := PortFight.new(data)
	root.add_child(f)
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/142/walk.json")))
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0]}, {who = 2, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}], [], 1, {}, false, s)
	tell("against Jack he fights with his own", int(_one(f, 2).values.record["ability"]), own)
	f.free()
	PortCompanion.rest(s, data, false)
	f = PortFight.new(data)
	root.add_child(f)
	f.begin(data, Mods.new(data.path_join("../mods"), false), PortGround.open(info), [{who = 1, copy = 0, words = [PortFight.JACKS_PLACES, 20, 0]}, {who = 2, copy = 1, words = [1 | PortFight.NO_SCRIPT << 16, 20, 1]}], [1, 2], 1, {}, false, s)
	tell("a copy of him against Jack: he himself keeps the chosen one", int(_one(f, 2).values.record["ability"]), lent)
	f.free()
	PortCompanion.rest(s, data, false)
	tell("behind the fight the chosen one again", int(PortRecords.of(s, data, 2)["ability"]), lent)
	s.party = []
	PortCompanion.gives_back(s, data, 2)
	tell("away from the party", int(PortRecords.of(s, data, 2)["ability"]), own)
	s.party = [[2, false]]
	PortCompanion.comes_back(s, data, 2)
	tell("and with it again", int(PortRecords.of(s, data, 2)["ability"]), lent)
	var g := _fight()
	var foe := g.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side == 1)[0] as PortFight.Fighter
	for a: PortFighter in [_one(g, 1), foe.actor]:
		a.effects._take(PortEffects.POISONED, 600)
	g.close()
	tell("poison behind the fight: Jack, the opponent", [_one(g, 1).effects.ailment, (foe.actor as PortFighter).effects.ailment], [PortEffects.POISONED, 0])
	g.free()


## Everything, then the verdict.
func _go() -> void:
	await process_frame
	_links()
	_style()
	_his_own()
	print("menu_in_link_check: %d WRONG" % wrong)
	quit(int(wrong > 0))
