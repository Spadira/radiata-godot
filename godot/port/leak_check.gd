extends SceneTree
## Does anything stay behind? Each action is done over and over; after the first times, when all stores are filled, no more objects may be added.
## Objects that hold each other in a ring are never freed, and nobody sees them: a game of an hour only becomes slowly larger.
## Run: --headless --fixed-fps 60 -s port/leak_check.gd [-- one of the actions] [times=N]

const FIRST := 4                   # times that fill the stores
const LINKS := 10                  # as many for links: each of the ten brings figures and movements of its own
var times := 6                     # times that are counted; `times=N`
const FEW := 3.0                   # objects a time that may stay: what comes and goes by the hour

var data := ""                     # folder of the exported data
var mods: Mods
var f: PortField                   # the game that runs
var dice := RandomNumberGenerator.new()      # always the same
var _turn := 0                     # which of the two sets of ailments
var _link := 0                     # number of the last one tried
var wrong := 0                     # how many tests failed
var _cases := 0                    # and how many were tried


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## Every action, or the one named, a few times until the stores are filled and then times over; what is added after that stays behind.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	mods = Mods.new(data.path_join("../mods"), false)
	PortField.silent = true
	PortSettings.kept_in = "user://leak_settings.json"
	PortMap.there(data)
	dice.seed = 1
	await _new_game()
	var all := {
		"a room and back": func() -> void:
			f.enter("a5", 1)
			await _rounds(30)
			f.enter("a3", 1)
			await _rounds(30),
		"a scene in which people walk": _scene,
		"a fight": _fight.bind("nothing"),
		"a game left in a fight": _left.bind("nothing"),
		"a fight with a volty film": _fight.bind("film"),
		"a game left in a volty film": _left.bind("film"),
		"a fight with links": _fight.bind("links"),
		"a game left in a link": _left.bind("links"),
		"a fight with ailments": _fight.bind("ailments"),
		"a game left with ailments": _left.bind("ailments"),
		"the pages of the menu": _pages,
		"a new game": _new_game}
	var args := Array(OS.get_cmdline_user_args())
	if args and args[-1].begins_with("times="):
		times = int(args.pop_back().trim_prefix("times="))
	var only := " ".join(args)
	for what: String in all:
		if only and only != what:
			continue
		_cases += 1
		for i in LINKS if "link" in what else FIRST:
			await all[what].call()
		var before := _outside()
		var alone := Node.get_orphan_node_ids()
		var line := PackedStringArray()
		var kinds := [Performance.OBJECT_NODE_COUNT, Performance.OBJECT_ORPHAN_NODE_COUNT, Performance.OBJECT_RESOURCE_COUNT]
		var were := kinds.map(func(k: int) -> float: return Performance.get_monitor(k))
		for i in times:
			await all[what].call()
			line.append("%d" % (_outside() - before))
		var each := (_outside() - before) / times
		var stay := Node.get_orphan_node_ids().filter(func(id: int) -> bool: return not id in alone and not _in_store(id))
		var bad: bool = each > FEW or stay.size() >= times
		wrong += int(bad)
		print("%s  %s: %.1f objects stay each time (%s); nodes, nodes without a parent, resources: %s" % ["WRONG" if bad else "good ", what, each, " ".join(line),
				range(3).map(func(k: int) -> float: return snappedf((Performance.get_monitor(kinds[k]) - were[k]) / times, 0.1))])
		if bad:
			_name(stay)
	if not only or only == "a new game":
		await _who_stays()
	print(preload("res://port/verdict.gd").line("leak_check", _cases, wrong, "actions"))
	OS.kill(OS.get_process_id())


## Objects that are not in the stores: a set of movements or a figure read for the first time is kept, and that is meant so.
func _outside() -> float:
	return Performance.get_monitor(Performance.OBJECT_COUNT) - PortHuntWatch._objects([PortMoves._read, PortMoves._tasks, PortStock._bodies, PortStock._tasks])


## Is it a figure that stock.gd keeps on purpose, or part of one?
func _in_store(id: int) -> bool:
	var n := instance_from_id(id) as Node
	while n and n.get_parent():
		n = n.get_parent()
	return PortStock._bodies.values().any(func(b: Array) -> bool: return b[0] is Object and is_instance_valid(b[0]) and b[0] == n)


## Writes down which nodes have no parent.
func _name(ids: Array) -> void:
	print("   new nodes without a parent: ", ", ".join(ids.slice(0, 40).map(func(id: int) -> String:
		var n := instance_from_id(id) as Node
		return "%s %s%s (%d below: %s)" % [n.get_class(), n.name, " of " + n.get_script().resource_path.get_file() if n.get_script() else "", n.get_child_count(true), n.get_children().slice(0, 3)])))


## Which objects of a game are still there when it has gone: all that it held, by class, without what the next one uses as well.
func _who_stays() -> void:
	var old := {}
	var first: Array = [f]
	for c in root.get_children():
		if c is PortTitle:
			first.append(c)
	for o: Object in _held_by(first):
		old[o.get_instance_id()] = "%s" % [(o.get_script() as Script).resource_path.get_file() if o.get_script() else o.get_class()] + (" a " + str((o.get_script() as Script).get_global_name()) if o.get_script() and not (o.get_script() as Script).resource_path else "")
	var alone := Node.get_orphan_node_ids()
	await _new_game()
	_name(Node.get_orphan_node_ids().filter(func(id: int) -> bool: return not id in alone))
	var now := {}
	for o: Object in _held_by(f):
		now[o.get_instance_id()] = true
	var many := {}
	for id: int in old:
		if is_instance_id_valid(id) and not now.has(id):
			many[old[id]] = many.get(old[id], 0) + 1
	var names := many.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return many[a] > many[b])
	print("   of the game before, still there: ", ", ".join(names.slice(0, 20).map(func(n: String) -> String: return "%d %s" % [many[n], n])))


## All objects somebody reaches: his children, and what his own variables and those of what they hold lead to.
static func _held_by(first: Variant) -> Array:
	var seen := {}
	var all := []
	var left: Array = [first]
	while left:
		var x: Variant = left.pop_back()
		if x is Array:
			left.append_array(x)
		elif x is Dictionary:
			left.append_array(x.values())
			left.append_array(x.keys())
		elif x is Callable:
			if x.get_object():
				left.append(x.get_object())
		elif x is Object and is_instance_valid(x) and not seen.has(x.get_instance_id()):
			seen[x.get_instance_id()] = true
			all.append(x)
			if x is Node:
				left.append_array(x.get_children(true))
			if x.get_script() and not x is Script:
				for p: Dictionary in x.get_property_list():
					if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
						left.append(x.get(p.name))
	return all


## n rounds of the game.
func _rounds(n: int) -> void:
	PortHuntWatch.bound("leak_check")
	for i in n:
		await physics_frame


## Scene 413:2 from its beginning until no script of it runs, then another room: who waits for a movement or walks a route must not keep anybody.
func _scene() -> void:
	f.enter("1d3", 1)
	f.people.play_scene(413, 2)
	for i in 3000:
		if not f.people.scripts.running(1, -1):
			break
		if i % 12 == 0:
			f.press_talk()
		await physics_frame
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.enter("a3", 1)
	await _rounds(30)


## The game that ran goes, another one begins, without its first scene.
func _new_game() -> void:
	for c in root.get_children():
		if c is PortField or c is PortTitle:
			c.queue_free()
	await _rounds(3)
	PortTitle.open(root, data, mods)._new_game()
	for c in root.get_children():
		if c is PortField and not c.is_queued_for_deletion():
			f = c
	f.set_meta("pages", true)
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.state.flags[0] = 0
	f.state.flags[0x63] = 0
	f.state.clock_stands = true
	f.enter("a3", 1)
	await _rounds(30)


## Jack against three creatures, for five seconds; then it counts as won and he is back.
## A fight with three creatures begins; false = it does not.
func _begins() -> bool:
	var days := f.people.days
	for one: int in [1, 2, 47]:
		days.party(one, 1, false)
	days.back = f.people.room
	days.fight = {room = 0x16c, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = [], rules = PortFightEnd.USUAL}
	for i in 3:
		days.against([1012, 1039, 1022][i], i, PackedInt64Array([160 + i, 0x70014 if i == 0 else 20, 0x8000001 if i == 0 else 1]))
	days.fighting = true
	for i in 300:
		if f.fight:
			break
		await physics_frame
	await _rounds(60)
	if not f.fight:
		print("WRONG  no fight")
		wrong += 1
		return false
	for o in f.fight.fighters:
		if not o.side:                                   # else he falls after some fights
			o.values.record["hp"] = o.values.most_hp()
	return true


## What is tried out in the fight. whole: to its end, else it stops in the middle.
func _with(what: String, whole: bool) -> void:
	var g := f.fight
	var me := g.led.actor as PortFighter
	var everybody := g.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	match what:
		"film":
			f.state.flags[PortVolty.LEARNED + g._sort(g.led.values.weapon)] = 1
			for i in 600:
				if not is_instance_valid(g) or g.blast:
					break
				me.gauge = 100
				me.volty.points = 100
				me.target = everybody.filter(func(a: PortFighter) -> bool: return a.side == 1 and not a.defeated)[0]
				me.asks_blast = true
				await physics_frame
			if not is_instance_valid(g) or not g.blast or not g.blast.film:
				_bad("no film: %s" % ["the fight is gone" if not is_instance_valid(g) else "state %s, hurt %s, defeated %s, gauge %s, held %s, foes %s, blast %s" % [me.state(), me.hurt, me.defeated, me.gauge, me.taken.by != null, everybody.filter(func(a: PortFighter) -> bool: return a.side == 1 and not a.defeated).size(), g.blast]])
			await _rounds(100)
			for i in 3000:
				if not whole or not is_instance_valid(g) or not g.blast:
					break
				await physics_frame
			if whole and is_instance_valid(g) and g.blast:
				_bad("the film does not end")
		"links":
			var began := 0
			for k in 3 if whole else 1:
				_link = _link % 10 + 1                   # each of the ten in turn
				var n := _link
				for a: PortFighter in everybody:
					if a.side == 0:
						a.values.record["hp"] = a.values.most_hp()
						a.gauge = 100
				if g.links.begin(me, n, everybody):
					began += 1
					await _rounds(200)
					g.strike = true                      # what the link does comes with an attack
					await _rounds(120)
					if whole and me.link:
						g.links.end(me.link, false)
						await _rounds(120)
			if not began:
				_bad("no link")
		"ailments":
			_turn = 4 - _turn                            # all nine in two fights, both sets seen while the stores fill
			for i in everybody.size():
				(everybody[i] as PortFighter).effects._take(1 + (i + _turn) % 9, PortEffects.FOREVER)
			await _rounds(90)
			if whole:
				for a: PortFighter in everybody:
					a.effects.cure()
				await _rounds(90)


## A line that counts as wrong.
func _bad(what: String) -> void:
	print("WRONG  ", what)
	wrong += 1


## The game goes in the middle of a fight, with this going on in it: another one is begun or loaded.
func _left(what: String) -> void:
	if await _begins():
		await _with(what, false)
	await _new_game()


## A whole fight with this going on in it ("nothing", "film", "links", "ailments"), won at the end, back into the room.
func _fight(what := "nothing") -> void:
	if not await _begins():
		return
	await _with(what, true)
	if not f.fight:                                      # lost meanwhile
		await _new_game()
		return
	for o: PortFight.Fighter in f.fight.fighters:
		if o.side:
			(o.actor as PortFighter).effects.lose(99999, true)
			(o.actor as PortFighter).die()
	for i in 3000:
		if not f.fight and not f.page and f.people.dark <= 0:
			break
		if f.showing and i % 6 == 0:                     # reads the result
			f.press_talk()
		await physics_frame
	if f.fight:                                          # else the same one would be counted again and again, and nothing would seem to stay
		print("WRONG  the fight is not left")
		wrong += 1
	await _rounds(30)


## The pages the game puts over itself, one after the other: opened, looked at, closed.
func _pages() -> void:
	for open: Callable in [func() -> PortPage: return PortMenu.open(f), func() -> PortPage: return PortMap.of(f), func() -> PortPage: return PortSavePage.to_save(f),
			func() -> PortPage: return PortPause.new(), func() -> PortPage: return PortShopPage.open(f, PortGoods.BUY, 200, 1, 0)]:
		var p: PortPage = open.call()
		f._show_page(p)
		await _rounds(8)
		p.closed.emit(null)
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			p.queue_free()
		await _rounds(4)
