extends SceneTree
## What scripts ask of people and their things, each against what the functions of the original say: godot --headless -s port/person_values_check.gd
## Each line fails with the rule as it was before.

const RIDLEY := 3
const GO := 1 << 31                # top bit of a command: the next one in the same turn
const PILE := 1                    # a thing of the story, many on one place
const WEAPON := 81                 # a thing that takes a place for each piece
const PLAIN := 723                 # a record: many on one place, not of the story

var wrong := 0                     # how many lines differ


## The tree has to stand first; then _run().
func _init() -> void:
	_run.call_deferred()


## Every part, one after the other.
func _run() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_actor_queries(data)
	_wall_between()
	_record_bounds(data)
	_battle_text(data)
	_women(data)
	_places(data)
	_words()
	_field(data)
	_copies(data)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


func _battle_text(data: String) -> void:
	var folder := "user://test_battle_text"
	var missing := "user://unused_data_root"
	var original := Mods.content
	Mods.content = preload("res://content_mods.gd").new()
	Mods.content.layers[folder.path_join("scripts/figures.json")] = [["test", {"1": {"1": "mod_1"}}]]
	tell("mod figure by outfit and copy", PortPeople.figure_of(folder, 0x10001, 1), "mod_1")
	tell("other data has no cached figure", PortPeople.figure_of(missing, 1, 1), "")
	tell("original mod figure remains", PortPeople.figure_of(folder, 1, 1), "mod_1")
	var path := folder.path_join("battle/attack_names.json")
	Mods.content.layers[path] = [["test", {"2": {"0_0": ["Estocada", "Detalle"]}}]]
	tell("battle records use text layers", PortRecords._read(folder, "attack_names.json").get("2", {}).get("0_0", []), ["Estocada", "Detalle"])
	tell("companion reads translated attack", PortCompanion.words(folder, 2, 0), ["Estocada", "Detalle"])
	tell("different data has no cached name", PortCompanion.words(missing, 2, 0), ["", ""])
	Mods.content = original
	var before := PortComboPage.called(data, 1, 0)
	tell("missing menu table uses fallback", PortComboPage.called(missing, 1, 0), ["Attack 1", ""])
	tell("menu name restored", PortComboPage.called(data, 1, 0), before)


func _wall_between() -> void:
	var p := PortPeople.new()
	p.scripts.stage = p
	p.wild = PortWild.new()
	p.wild.people = p
	p.ground = PortGround.new()
	p.ground.pieces = [{shift = Vector3.ZERO, box = PackedFloat32Array([4,0,-2,6,0,2]), off = false, walls = [PackedFloat32Array([5,-2,5,2])]}]
	p.leader = PortJack.new()
	var other := PortPeople.One.new()
	other.id = 2
	other.actor = PortActor.new()
	other.actor.at = Vector3(10,0,0)
	other.actor._piece = 0
	p.ones[2] = other
	var run := PortScripts.open([0, 0, 0],3,0,1)
	var pair := p.scripts.holds(17, 1, 2, run)
	var point := p.scripts.holds(17, 1, 0x805a000a, run)
	other.actor._piece = -1
	var neither := p.scripts.holds(17, 1, 2, run)
	p.leader._piece = 0
	var first := p.scripts.holds(17, 1, 2, run)
	tell("wall on second piece, direction, neither, first", [pair, point, neither, first], [true, false, false, true])
	p.message.free()
	p.sound.free()
	p.free()


func _actor_queries(data: String) -> void:
	var p := PortPeople.new()
	p.data = data
	p.state = PortState.new()
	p.state.party = [[45, false]]
	p.scripts.stage = p
	p.scripts.state = p.state
	var run := PortScripts.open([0, 0, 0], 3, 0, 1)
	p.scripts._reckon(PackedInt64Array([0xf20, 0x4b000001, 37]), run)
	tell("invalid actor field is never stored", p.value(1, 0x4b), 0)
	p.set_value(1, 0x4b, 37)
	tell("scripts cannot read outside the actor table", [p.scripts._side(2, 0x4b000001, run), p.scripts.holds(7, 0x4b0001, 0, run)], [0, true])
	tell("absent actor has no ground comparison", [p.scripts.holds(11, 45, 0, run), p.scripts.holds(0x8b, 45, 0, run)], [false, true])
	p.leader = PortJack.new()
	var actor_place := 1 | ((1011 & 255) << 24)
	var distance := (1 << 30) | (90 << 16) | (1011 >> 8)
	p.leader.at = Vector3(90, 0, 0)
	tell("exact distance is near", p.near(actor_place, distance, run), true)
	p.leader.at.y = 0.024
	tell("height takes him just outside the radius", [p.near(actor_place, distance, run), p.near(actor_place, distance | (1 << 31), run)], [false, true])
	p.leader = null
	p.state.leads = 45
	tell("leader placeholder with copy", p.scripts.actor(0x126ac, run), 0x1002d)
	tell("leader condition follows party changes", p.scripts.holds(8, 0x26ac, 0, run), true)
	p.state.leads = 1
	tell("empty slot matches zero in five places", p.scripts.holds(8, 0x010026ae, 0, run), true)
	tell("no speaker keeps placeholder", p.scripts.actor(0x126b2, run), 0x126b2)
	run.vars[9] = 0x05000000
	run.vars[0] = 7
	tell("script copy byte boundaries", [p.scripts.actor(0xc70001, run), p.scripts.actor(0xc80001, run), p.scripts.actor(0xef0001, run), p.scripts.actor(0xf00001, run)], [0xc70001, 0x50001, 0x70001, 0x290001])
	run.vars.fill(0)
	var copy := 45 | (1 << 16)
	tell("leader and party membership are distinct", [p.in_group(1, 0), p.in_group(1, 1), p.in_group(copy, 1)], [true, false, true])
	for bounds in [[2, 1, 304], [3, 1001, 1176], [4, 2001, 2250], [5, 3001, 3186], [6, 4001, 4299]]:
		var g: int = bounds[0]
		var lo: int = bounds[1]
		var hi: int = bounds[2]
		tell("group %d boundaries" % g, [p.in_group(lo - 1, g), p.in_group(lo, g), p.in_group(hi, g), p.in_group(hi + 1, g)], [false, true, true, false])
	PortBag.add(p.state, data, 45, WEAPON, 1)
	tell("copy shares record values", [p.value(copy, 0x2b), p.value(copy, 0x38)], [1, 1])
	p.set_value(45, 0x23, 7)
	tell("daily reset is one bit on the person only", [p.value(45, 0x23), p.value(copy, 0x23)], [1, 0])
	p.set_value(copy, 0x23, 0)
	tell("copy cannot clear reset", p.value(45, 0x23), 1)
	p.set_value(45, 0x11, 256)
	tell("activity above byte range", p.value(45, 0x11), 255)
	p.set_value(45, 0x11, -2)
	tell("negative activity uses the low byte", p.value(45, 0x11), 254)
	p.set_value(1001, 0x38, 1)
	tell("creature has no person record", p.value(1001, 0x38), 0)
	tell("field spell level", p.value(45, 0x36), 1)
	p.set_value(45, PortPeople.JUST_LOADED, 1)
	tell("a script cannot forge the load marker", p.value(45, PortPeople.JUST_LOADED), 0)
	for key in [0x12, 0x1d, 0x1e]:
		p.set_value(45, key, 256)
		tell("story byte %x above range" % key, p.value(45, key), 255)
		p.set_value(45, key, -2)
		tell("story byte %x negative" % key, p.value(45, key), 254)
	p.set_value(45, 0x13, 100000000)
	tell("record +6c maximum", p.value(45, 0x13), 99999999)
	p.set_value(45, 0x13, -1)
	tell("record +6c minimum", p.value(45, 0x13), 0)
	p.days.state = p.state
	p.scripts.state = p.state
	p.command(0x18, 3, PackedInt64Array([copy]), PortScripts.Run.new())
	tell("party mark uses person number", p.state.marked, 45)
	var bad := [0, 0, 0, 0, 0]
	var all := PortMenu.things_of(data).things
	for key: String in all:
		var t: Dictionary = all[key]
		var n := int(key)
		var bits := int(t.bits)
		p.state.flags[PortState.FIGHT_ON] = 0
		bad[0] += int(p.thing_value(n, 1) != (int(t.word) >> 3 & 1))
		bad[1] += int(p.thing_value(n, 2) != (bits >> 1 & 1))
		bad[2] += int(p.thing_value(n, 3) != (bits >> 7 & 1))
		bad[3] += int(p.thing_value(n, 4) != (bits & 1))
		p.state.flags[PortState.FIGHT_ON] = 1
		bad[4] += int(p.thing_value(n, 2) != (bits >> 2 & 1))
	tell("script item flags across %d items, field and battle" % all.size(), bad, [0, 0, 0, 0, 0])
	p.message.free()
	p.sound.free()
	p.free()


func _record_bounds(data: String) -> void:
	var s := PortState.new()
	var r := {hp = 90, hp_most = 100, hp_bonus = 7, hp_limit = 120, group = 1}
	s.records[RIDLEY] = r
	PortRecords.set_value(s, data, RIDLEY, 0x14, 16)
	PortRecords.set_value(s, data, RIDLEY, 0x14, 17)
	tell("group 16 accepted, 17 ignored", r.group, 16)
	PortRecords.set_value(s, data, RIDLEY, 0x14, -1)
	tell("negative group stores low byte", r.group, 255)
	PortRecords.set_value(s, data, RIDLEY, 1, 30)
	tell("lowering the maximum alone leaves HP", r.hp, 90)
	PortRecords.set_value(s, data, RIDLEY, 1, -1)
	tell("negative maximum cuts HP, retaining bonus", [r.hp_most, r.hp], [0, 7])
	PortRecords.set_value(s, data, RIDLEY, 2, -1)
	tell("negative ceiling clears HP", [r.hp_limit, r.hp], [0, 0])
	var missing := "user://unused_data_root"
	PortRecords.more(data)
	PortBag.more(data)
	var v := PortFightValues.new()
	v.data = PortMenu.things_of(data)
	v.record = {level = 1, experience = 0, curve = 0}
	tell("stock level table", PortMenu.to_next(v, 1), PortRecords.needs(data, 0, 2))
	v.data = PortFightData.new(missing)
	tell("another root has no level table", PortMenu.to_next(v, 1), -1)
	v.data = PortMenu.things_of(data)
	tell("level table restored", PortMenu.to_next(v, 1), PortRecords.needs(data, 0, 2))
	v.record.curve = -1
	tell("invalid curve does not alias the final row", [PortMenu.to_next(v, 1), PortRecords.needs(data, -1, 2)], [-1, PortRecords.MOST_EXPERIENCE + 1])
	var spell := PortSpell.new()
	PortSpell.set_up(spell, PortMenu.things_of(data), "1117_3_1")
	tell("preparation of 1117", spell.count_from, 133.0)
	var other := PortSpell.new()
	PortSpell.set_up(other, PortFightData.new(missing), "1117_3_1")
	tell("another root has no preparation table", other.count_from, 1.0)
	tell("another root has no rewards", PortRecords.more(missing).is_empty(), true)
	tell("another root has no prices", PortBag.more(missing).things.is_empty(), true)
	tell("back at the game data", [PortRecords.more(data).is_empty(), PortBag.more(data).things.is_empty()], [false, false])


## Prints what was found, and counts it when it is not what it should be.
func tell(what: String, got: Variant, want: Variant) -> void:
	var same := str(got) == str(want)
	wrong += int(not same)
	print("%s %s: %s%s" % ["ok   " if same else "WRONG", what, got, "" if same else ", should be %s" % str(want)])


## Value 38: Cornelia (45), Flora (59) and Alicia (15) are women; Jack, Gareth (17), nobody and a creature are not (ActorValue_IsWoman).
func _women(data: String) -> void:
	tell("who is a woman", [45, 59, 15, 1, 17, 0, 1080].map(func(n: int) -> int: return PortPersonValues.woman(data, n)), [1, 1, 1, 0, 0, 0, 0])


## Things by their places: those of the story first, also when they came later (Items_At, Person_CountItems).
func _places(data: String) -> void:
	var s := PortState.new()
	PortBag.add(s, data, 1, PLAIN, 3)
	PortBag.add(s, data, 1, WEAPON, 2)
	PortBag.add(s, data, 1, PILE, 1)
	tell("so many places are taken", PortPersonValues.carried(s, data, 1), 4)
	tell("what lies on each", range(5).map(func(n: int) -> int: return PortPersonValues.thing_at(s, data, 1, n)), [PILE, PLAIN, WEAPON, WEAPON, 0])


## Names and numbers in a text, with what stands behind them moved along (MessageCmd_Insert).
func _words() -> void:
	var page := {text = "{258 34} for {1 35}!", rests = [[0, 5], [12, 9]], pace = [], faces = [[1, 2, 13]]}
	var full := PortTextWords.fill(page, func(n: int) -> int: return {34: 929, 35: 200}[n], func(n: int) -> String: return "P%d" % n, func(n: int) -> String: return "T%d" % n)
	tell("thing out of a variable and a number", full.text, "T929 for 200!")
	tell("the wait and the face behind the thing", [full.rests, full.faces], [[[0, 5], [8, 9]], [[1, 2, 9]]])
	tell("a number with three places", PortTextWords.fill({text = "{769 1}"}, func(_n: int) -> int: return 7, Callable(), Callable()).text, "  7")
	tell("the page of the file stays as it is", page.text, "{258 34} for {1 35}!")


## Words of the disc: scene 800.2 gives things to five people whom it names as copies, 800.5 heals the four of the party in bed; and an old saved game, where the copies have the things.
func _copies(data: String) -> void:
	var f := PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.set_process(false)
	f.start(data, Mods.new("", true), "1f8", 1)
	var p := f.people
	var s := p.state
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("scripts/scenes/800.json")))
	var give: Array = all["2"][""]
	for who in [83, 84, 85, 238, 239]:
		var copy: int = (0xcb0000 if who > 200 else 0xcc0000) | who
		var at := give.find(float(copy))
		s.things.erase(who)
		s.worn.erase(who)
		p.scripts.run(PortScripts.open([1, 0, 0] + give.slice(at - 1, at + 6) + [0], 1, 2, 0))      # names the copy, gives a thing, puts it on
		var n := int(give[at + 2]) & 0xffff
		tell("%d has thing %d and wears it" % [who, n], [s.things.get(who, {}).has(n), s.wears(who, n), s.things.has(copy)], [true, 1, false])
	var old := {things = {0xcc0053: {248: 1}, 0xcc0054: {7: 1}, 84: {9: 1}}, worn = {0xcc0053: {248: 1}}, marks = {}}
	PortSave._give_back(old)
	tell("an old saved game: the person gets what the copy has, if they have nothing", [old.things.get(83), old.worn.get(83), old.things[84]], [{248: 1}, {248: 1}, {9: 1}])
	var bed: Array = all["5"][""]
	var from := bed.find(float(0x9013))
	var heal: Array = [1, 0, 0] + bed.slice(from - 1, from + 4) + [0]
	for after_fight in [false, true]:                    # days.fight keeps the last fight for ever: only days.fighting says that there is one
		p.days.fight = {room = 1, order = []} if after_fight else {}
		s.party = [[1, 0], [2, 0]]
		var me := PortRecords.of(s, data, 1)
		me["ailment"] = 2
		p.scripts.run(PortScripts.open(heal, 1, 5, 0))
		tell("the bed heals Jack%s" % (", after a fight too" if after_fight else ""), me["ailment"], 0)
	f.queue_free()


## With a room: clothes, the thing a buyer names by a variable, the answer of the box, who holds the player.
func _field(data: String) -> void:
	PortField.silent = true
	var f := PortField.new()
	root.add_child(f)
	f.set_physics_process(false)
	f.set_process(false)
	f.start(data, Mods.new("", true), "1f8", 1)
	f.hand = Vector2.ZERO
	for i in 20:
		f._physics_process(1 / 60.0)
	var p := f.people
	var here: PortPeople.One = null
	var away: PortPeople.One = null
	for one: PortPeople.One in p.ones.values():
		if one.id > 1 and one.id <= 304:
			if one.actor and not here:
				here = one
			elif not one.actor and not away:
				away = one
	here.wears = 3
	tell("clothes: put on, usual, of somebody who is not in the room", [p.value(here.id, 0x40), p.value(away.id, 0x40)], [3, 0])
	here.wears = 0
	here.clothes = 0
	tell("nothing noted is the first clothes", p.value(here.id, 0x40), 1)
	f.state.things[1] = {PILE: 3}
	var r := PortScripts.Run.new()
	r.vars.resize(10)
	r.vars[4] = PILE
	tell("the condition for a thing by its number, and by a variable of the script", [PILE, 0x26b0].map(func(n: int) -> bool: return p.scripts.holds(16, 1 | n << 14, 3, r)), [true, true])
	r.who = 1 | (2 << 16)
	r.vars[5] = r.who
	tell("a copy sees the person's stack and occupied slots", [p.scripts.holds(16, PILE << 14, 3, r), p.scripts.holds(16, 0x26e6, 1, r)], [true, true])
	tell("inverted item condition on a copy", p.scripts.holds(0x90, 0x26e6 | (PILE << 14), 3, r), false)
	r.who = 0
	p.days.things(1, 2, PackedInt64Array([0x6326b0]), r)
	tell("a buyer takes all of what stands in his variable", f.state.things[1].get(PILE, 0), 0)
	f.state.things[1] = {WEAPON: 2}
	r.vars[4] = WEAPON
	p.command(0x1a, 3, PackedInt64Array([1, 1 << 16 | 0x26b0]), r)
	tell("a weapon that stands in a variable comes into use", f.state.wears(1, WEAPON), 1)
	p.days.things(1, 2, PackedInt64Array([0x6326b0]), r)
	tell("a piece in use is never taken, the other one is", f.state.things[1].get(WEAPON, 0), 1)
	p.command(0x1a, 3, PackedInt64Array([1, 0x26b0]), r)
	p.days.things(1, 2, PackedInt64Array([0x126b0]), r)
	tell("out of use it can be taken", f.state.things[1].get(WEAPON, 0), 0)
	p.handed = PLAIN
	p.command(0x1b, 0, PackedInt64Array([1000 << 16 | 7]), r)
	tell("window 7 says what was handed over", f.state.vars[18], PLAIN)
	p.command(0x1b, 0, PackedInt64Array([1001 << 16 | 7]), r)
	tell("and 0 as its second number", f.state.vars[18], 0)
	here.actor.shown = true
	var stood := here.actor.at
	var own := PortScripts.Run.new()
	own.who = here.id
	own.words = PackedInt64Array([0, 0, 0])                 # an empty one, without marks
	own.pc = 3
	p.scripts.runs.append(own)
	var other := 2 if maxi(here.clothes, 1) == 1 else 1
	p.command(0x20, 0, PackedInt64Array([1, other]), own)
	tell("another model by his own script: he stays, and so does the script", [here.wears, here.actor.shown, here.actor.at.distance_to(stood) < 1, own in p.scripts.runs], [other, true, true, true])
	p.command(0x20, 0, PackedInt64Array([1, 255]), own)
	tell("model 255 is that of his record", [here.has_on, here.wears], [maxi(here.clothes, 1), 0])
	p.command(0x21, 0, PackedInt64Array([0x7fa]), own)
	tell("his model is taken away, his script goes on", [here.actor.shown, own.pc], [false, 3])
	p.command(0x20, 0, PackedInt64Array([1, 1]), own)
	tell("with the next he is seen again", here.actor.shown, true)
	p.command(0x21, 0, PackedInt64Array([6]), own)
	tell("with 4 his scripts end, too", [here.actor.shown, own.pc], [false, 0])
	p.scripts.runs.erase(own)
	_armour(p, f, here)
	_plans(p, here)                                     # last with this person: the figure may be gone afterwards
	_spoken(p, f.state)
	_window(p, f.state)
	PortSave.folder = "user://person_values_check"
	var old := PortSave.take(f)
	old.plans[str(RIDLEY)][3] = 0                        # as files are from when only Jack's armour was noted
	var g := PortSave.go_on(root, old, data, Mods.new("", true))
	tell("a game saved before that was noted", g.people.ones[RIDLEY].clothes if g else -1, 7)


## Cmd1a_Wear: armour with a figure of its own is noted for whoever puts it on. His body stays as it is until a script asks for his own clothes; fights and portraits have it at once.
func _armour(p: PortPeople, f: PortField, here: PortPeople.One) -> void:
	var r := PortScripts.Run.new()
	r.vars.resize(10)
	var put_on := func(who: int, n: int) -> void:
		f.state.things.get_or_add(who, {})[n] = 1
		p.command(0x1a, 3, PackedInt64Array([who, 1 << 16 | n]), r)
	for x: Array in [[RIDLEY, 344, 5], [RIDLEY, 544, 9], [RIDLEY, 546, 7], [2, 341, 11]]:
		put_on.call(x[0], x[1])
		tell("armour %d of %d: noted, in a fight, for the choice of attacks" % [x[1], x[0]], [p.ones[x[0]].clothes, PortFight.model_of(p.data, x[0], 0, p.ones[x[0]].clothes), PortCompanion.outfit.call(x[0])], [x[2], x[2], x[2]])
	here.wears = 0
	here.has_on = 1
	put_on.call(here.id, 546)
	tell("somebody who is here keeps his body", [here.clothes, p.value(here.id, 0x40)], [7, 1])
	p.command(0x20, 1, PackedInt64Array([here.id, 1, 0x1ff]), r)
	tell("until he is asked for his own clothes", [here.has_on, here.wears, p.value(here.id, 0x40)], [7, 0, 7])
	f.state.things[1] = {589: 1, 588: 1}
	f.state.worn[1] = {589: 1}
	PortBonus.renew(f.state, p.data, 1)
	var me := PortRecords.of(f.state, p.data, 1)
	var own := PortRecords.most_hp(me) - 500
	me["hp"] = own + 500
	p.days.change(1, 589, 588)
	tell("an ornament with 500 HP for one with 10: the HP above his own are lost", [int(me["hp"]) - own, PortRecords.most_hp(me) - own], [0, 10])


## "No plan" weighs nothing, however heavy the order was: the later plan of weight 1 is taken (Person_SetPlan, Person_DropPlan).
func _plans(p: PortPeople, one: PortPeople.One) -> void:
	var was := [one.number, one.weight]
	var by := PortScripts.Run.new()
	by.who = one.id
	one.weight = 0
	p.command(0xc0, 0, PackedInt64Array([5 << 16]), by)
	tell("no plan, ordered with 5: weight before the round", [one.number, one.weight], [0, 0])
	p.command(0xc0, 0, PackedInt64Array([1 << 16 | 1]), by)
	tell("plan 1 with weight 1 is taken", [one.number, one.weight], [1, 1])
	p.command(0xc0, 0, PackedInt64Array([1]), by)
	tell("one that weighs less is not", [one.number, one.weight], [1, 1])
	one.renewed = false
	p.give_plan(one, 0, 5)
	tell("no plan out of a saved game or at night", [one.number, one.weight], [0, 0])
	p.give_plan(one, was[0], was[1])


## Window 24 as a script works it: each thing arrives once, with a note for each piece of a kind that takes a place of its own (GotSwap_GiveLine).
func _window(p: PortPeople, s: PortState) -> void:
	var r := PortScripts.Run.new()
	r.vars.resize(10)
	s.things[1] = {PLAIN: 98}
	var order := func(n: int, words := []) -> void: p.command(0x1b, 0, PackedInt64Array([n << 16 | 24] + words), r)
	order.call(1)
	order.call(7, [2 << 16 | PILE])
	order.call(7, [2 << 16 | WEAPON])
	order.call(7, [5 << 16 | PLAIN])
	order.call(11)
	for i in 2000:
		p.step()
		order.call(5)
		if s.vars[18] == 1:
			break
		p.pressed = 0x4000 if i % 10 == 0 else 0
	tell("window 24 finished before closing", s.vars[18], 1)
	order.call(2)
	tell("window 24: each thing once, a full pile stays at 99", [s.things[1].get(PILE), s.things[1].get(WEAPON), s.things[1].get(PLAIN)], [2, 2, 99])


## Lines of the game with words to put in, opened as in play: the pay for the fangs, a gathered thing, the offers of Thyme and Few.
func _spoken(p: PortPeople, s: PortState) -> void:
	var line := func(file: String, plan: String, n: String, want: String) -> void:
		var said: Array = PortKnown.json(p.data.path_join(file))[plan]["text"][n]
		p.message.start(int(n), said, func(_who: int) -> String: return "", 0)
		var heard := []
		for i in said[1].size():
			p.message._open(i)
			heard.append(p.message._pages[i]["text"])
		p.message.up = false
		tell("line %s of %s says '%s'" % [n, file.get_file(), want], heard.any(func(x: String) -> bool: return want in x), true)
		tell("and no mark is left in it", heard.any(func(x: String) -> bool: return "{" in x), false)
	s.vars[34] = 7
	s.vars[87] = 12
	s.vars[93] = 5
	line.call("scripts/scenes/509.json", "2", "7", " 7 fangs...\n12500 dagols")
	line.call("scripts/wild/2090.json", "1", "0", "7 pieces.")
	s.vars[34] = 929
	for x: Array in [["136", "31"], ["136", "33"], ["184", "27"], ["184", "29"]]:
		line.call("scripts/people/%s.json" % x[0], "1", x[1], PortBag.thing(p.data, 929).name)
