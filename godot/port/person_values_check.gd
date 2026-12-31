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
	_women(data)
	_places(data)
	_words()
	_field(data)
	_copies(data)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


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
		p.pressed = 0x2000 if i % 10 == 0 else 0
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
