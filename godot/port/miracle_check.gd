extends SceneTree
## Every miracle of every priest once, against the rule read from its script and its attack: miracle_check.gd -- RECORDING (a fight with companions and enemies, as h2.json)
## The priest stands in the place of a companion; nobody acts by himself. He is made to pray; told is when he lets go, when the figures come and what each one gets.
## Its name must be shown once, and never the first of the picture, which is that of a link (tools/export_miracle_names.py).
## WRONG: a miracle that helps and gives not what its attack says (HP in percent of the most, a cure), or one that attacks and takes no HP from his target.

const ILL := 1                     # the ailment given before a cure: poison
const OWN := 80                    # HP somebody may gain or lose meanwhile by what he wears or by the poison

## Every miracle, or those of the priests named behind the recording.
func _init() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var spells: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/spells.json")))["people"]
	var ways: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/miracles.json")))["people"]
	var wrong := 0
	var all := 0
	var only := OS.get_cmdline_user_args().slice(1)       # behind the recording: only these priests
	for who: String in ways:
		if only and not who in only:
			continue
		for movement: String in spells[who]["miracles"]:
			all += 1
			wrong += _one(data, r, int(who), movement, spells[who]["miracles"][movement], ways[who][str(int(spells[who]["miracles"][movement]["script"]))])
	print(preload("res://port/verdict.gd").line("miracle_check", all, wrong, "miracles"))
	OS.kill(OS.get_process_id())


## One miracle. attack: its row in spells.json, way: its row in miracles.json. Returns 1 if it is wrong. TELL in the environment prints the figures every five rounds.
func _one(data: String, r: Dictionary, who: int, movement: String, attack: Dictionary, way: Dictionary) -> int:
	var other := r.duplicate(true)
	var w: Dictionary = other["who"]["2#0"]
	other["who"].erase("2#0")
	w["worn"] = 0
	other["who"]["%d#0" % who] = w
	var order := []
	var clothes := {}
	for k: String in other["who"]:
		var o: Dictionary = other["who"][k]
		order.append({who = int(k.get_slice("#", 0)), copy = int(k.get_slice("#", 1)), words = [int(o["place"]), 20, int(o["bits"])]})
		clothes[int(k.get_slice("#", 0))] = int(o["clothes"])
	var fight := PortFight.new(data)
	fight.begin(data, null, PortGround.open(JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % r["room"])))), order, [1], 1, clothes, false)
	var priest: PortFighter
	var friend: PortFighter
	var foe: PortFighter
	var cures: bool = attack["hits"][0][3][0][0] == 19
	for f in fight.fighters:
		var a := f.actor as PortFighter
		if f.id == who:
			priest = a
			a.brain.fault = true
		else:
			a.brain = null
			if f.side == 0 and not friend:
				friend = a
			elif f.side != 0 and not foe:
				foe = a
		a.values.record["hp"] = maxi(a.values.most_hp() / 4, 1) if f.side == 0 else a.values.most_hp()
		if f.side == 0 and cures:
			a.effects._take(ILL, PortEffects.FOREVER)
	priest.target = foe
	priest.brain.remembered = friend
	if int(way["list"]) == PortMiracle.HIS_TARGET:
		foe.at = priest.at + Vector3(0, 0, 400)
	var hp := {}
	var ill := {}
	var told := []
	var began := -1
	var gone := -1
	var first := -1
	var got := {}
	for i in 520:
		if i == 5 and not priest.spell.pray(priest, int(movement)):
			print("%d movement %s: he cannot pray" % [who, movement])
			fight.free()
			return 1
		for f in fight.fighters:
			hp[f] = int(f.values.record["hp"])
			ill[f] = (f.actor as PortFighter).effects.ailment
		var sent := fight.missiles.sent
		fight.step()
		if OS.has_environment("TELL") and i % 5 == 0:
			print("  round %d: %s" % [i, fight.missiles.all.map(func(m: PortMissiles.Missile) -> String: return "%d mv %d t %.0f age %d state %d strikes %s at %.0f %.0f %.0f target %d" % [m.figure, m.now, m.time, m.age, m.state, fight.missiles._strikes(m), m.at.x, m.at.y, m.at.z, m.target.id if m.target else -1])])
		if began < 0 and priest.spell.state == PortSpell.COUNTS:
			began = i
		if gone < 0 and priest.spell.state == PortSpell.GONE:
			gone = i
		if fight.missiles.sent > sent and first < 0 and gone >= 0:
			first = i - gone
		for f in fight.fighters:
			var a := f.actor as PortFighter
			var now := int(f.values.record["hp"])
			if now != hp[f] or a.effects.ailment != ill[f]:
				got[a] = got.get(a, 0) + now - hp[f]
				told.append("%d#%d %+d%s after %d" % [f.id, f.copy, now - hp[f], " (%d%%)" % roundi(100.0 * (now - hp[f]) / a.values.most_hp()) if now > hp[f] else "", i - gone] + ("" if a.effects.ailment == ill[f] else ", ailment %d -> %d" % [ill[f], a.effects.ailment]))
	var listed: Array = fight.missiles.miracles._list(priest, int(way["list"]))
	var bad := false
	var give: Array = attack["hits"][0][3][0]
	if int(attack["kind"]) == 7:
		for a: PortFighter in listed:
			var due: int = a.values.most_hp() * int(give[1]) / 100
			if give[0] == 23 and (got.get(a, 0) < due or got.get(a, 0) > due + OWN):
				bad = true
			if give[0] == 19 and a.effects.ailment != 0:
				bad = true
		for f in fight.fighters:
			if not f.actor in listed and (absi(got.get(f.actor, 0)) > OWN or cures and f.side == 0 and (f.actor as PortFighter).effects.ailment != ILL):
				bad = true
	elif got.get(foe, 0) >= 0 or fight.missiles.hits.is_empty():
		bad = true
	var titled := fight.missiles.miracles.titled
	if titled.size() != 1 or titled[0] == Vector2.ZERO:
		print("  its name: %s" % [titled])
		bad = true
	print("%s%d movement %s (script %d, figure %d, list %d: %d people): prepares %d rounds, first figure %d rounds after letting go, %d figures; %s" % ["WRONG " if bad else "", who, movement, attack["script"], way["figure"], way["list"], listed.size(), gone - began, first, fight.missiles.miracles.put, "; ".join(told) if told else "nothing happens"])
	fight.free()
	return int(bad)
