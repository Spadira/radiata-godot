extends SceneTree
## A full bag and one more thing found: a won thing changes places with an own one, and nothing else in the bag may change. Above all when the own one is a single thing of which
## another equal piece is worn (two equal swords): only the piece that lies there goes (Items_Replace 00292690). Point 435 of docs/differences.md.
## Run: --headless -s port/bag_check.gd

const MOST := 100                  # places of a bag

var wrong := 0                     # faults
var field: PortField


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## A new game without sound; then every kind of single thing in a full bag, worn and not worn, changed and thrown away, and the smaller rules behind it.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://bag_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortTitle.open(root, data, Mods.new(data.path_join("../mods"), false))._new_game()
	for c in root.get_children():
		if c is PortField:
			field = c
	field.people.show_figures = false
	field.people.scripts.runs.clear()
	field.people.scene_over()
	var singles := []                                    # equipment, a place for each piece
	for n in range(1, 700):
		if PortBag.thing(data, n) and PortBag.single(data, n) and not PortBag.important(data, n):
			singles.append(n)
	print("%d kinds of single things" % singles.size())
	for worn in [0, 1]:                                  # neither of the two equal pieces is worn, or one is
		await _case(data, singles, worn, false)
		await _case(data, singles, worn, true)
	_hand_over(data, singles)
	_order(data, singles)
	_room(data, singles)
	_old_game(data, singles)
	_dear(data)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Two equal pieces in the middle of a full bag, `worn` of them in use; one goes for a new thing. known: a piece of the new kind lies in the bag already.
func _case(data: String, singles: Array, worn: int, known: bool) -> void:
	var state := field.state
	var who := state.leads
	state.things[who] = {}
	var bag: Dictionary = state.things[who]
	var free := singles.filter(func(n: int) -> bool: return state.wears(who, n) == 0)      # not what he wears from the beginning
	var twice: int = free[0]
	var new: int = free[1] if known else free[-1]
	var kinds := free.slice(1, free.size() - 1)
	for n: int in kinds:                                 # one of each, the two equal ones in the middle
		if PortBag.places(state, data, who) >= MOST / 2:
			break
		bag[n] = 1
	bag[twice] = 2
	var k := 0
	while PortBag.places(state, data, who) < MOST:       # what is still free: more of the kinds behind
		var n: int = kinds[kinds.size() - 1 - k % (kinds.size() - 1)]
		bag[n] = bag.get(n, 0) + 1
		k += 1
	var on := state.wears(who, twice)
	if worn > on:
		PortBag.put_on(state, who, twice, worn - on)
	var name := "%d of two equal ones worn, the new kind %s" % [worn, "is there already" if known else "is not there"]
	var before := bag.duplicate()
	var full := PortBag.places(state, data, who)
	field._show_page(PortExchangePage.open(field, [[new, 1]], null))
	await process_frame
	await process_frame
	var p := field.page as PortExchangePage
	var at := range(p.own.size()).filter(func(i: int) -> bool: return p.own[i][0] == twice and not p.own[i][2])
	if not at or full != MOST or state.wears(who, twice) != worn:
		_say(false, "%s: the case cannot be set up (%s, %d places, worn %d)" % [name, at, full, state.wears(who, twice)])
	else:
		p._exchange(0, at[0])
		var after := before.duplicate()
		after[twice] = 1
		after[new] = after.get(new, 0) + 1
		var now: Dictionary = state.things[who]
		var other := after.keys().filter(func(n: int) -> bool: return now.get(n, 0) != after[n])
		_say(not other and now.size() == after.size() and PortBag.places(state, data, who) == MOST and state.wears(who, twice) == worn and p.won[0][0] == twice,
				"%s: %d places, %d kinds (should be %d), changed wrongly %s, still worn %d" % [name, PortBag.places(state, data, who), now.size(), after.size(), other.slice(0, 8), state.wears(who, twice)])
	field.page = null
	p.queue_free()
	if worn:
		PortBag.put_on(state, who, twice, -worn)
	await process_frame


## Two equal pieces, one of them worn, and one is handed over: one less here, one more there, the worn one stays on.
func _hand_over(data: String, singles: Array) -> void:
	var state := field.state
	var who := state.leads
	var other := 260                                     # somebody with a bag of their own
	var n: int = singles.filter(func(x: int) -> bool: return state.wears(who, x) == 0)[0]
	state.things[who] = {n: 2}
	state.things[other] = {}
	PortBag.put_on(state, who, n, 1)
	var went := PortGoods.move_one(state, data, who, other, n)
	_say(went and state.things[who].get(n, 0) == 1 and state.things[other].get(n, 0) == 1 and state.wears(who, n) == 1,
			"handed over: %d here, %d there, %d worn (should be 1, 1, 1)" % [state.things[who].get(n, 0), state.things[other].get(n, 0), state.wears(who, n)])


## The numbers of the lines, one after the other.
func _row(state: PortState, data: String, who: int) -> Array:
	return PortBag.entries(state, data, who).map(func(e: Array) -> int: return e[0])


## Every piece lies where it was put (Items_Add, Items_RemoveEntry, Items_Replace, ItemSort_Run). Points 501 and 584.
func _order(data: String, singles: Array) -> void:
	var s := PortState.new()
	var a: int = singles[0]
	var b: int = singles[1]
	var c: int = singles[2]
	var pile := _pile(data)
	var story: int = range(1, 1100).filter(func(n: int) -> bool: return PortBag.is_thing(data, n) and PortBag.important(data, n))[0]
	for n: int in [a, b, a, pile, c, b, pile]:
		PortBag.add(s, data, 1, n, 1)
	same("two swords with another between them", _row(s, data, 1), [a, b, a, pile, c, b])
	PortBag.add(s, data, 1, story, 1)
	same("a thing of the story lies before all others", _row(s, data, 1), [story, a, b, a, pile, c, b])
	PortBag.add(s, data, 1, story, -1)
	PortGoods.trade(s, data, PortGoods.SELL, 1, 1, PortGoods.lines(s, data, PortGoods.SELL, 1, 1)[2], 1)
	same("the third line is sold", _row(s, data, 1), [a, b, pile, c, b])
	PortBag.add(s, data, 1, a, 1)
	PortBag.put_on(s, 1, a, 1)
	PortBag.add(s, data, 1, a, -2)
	same("a worn one is passed over and counts as a try", _row(s, data, 1), [a, b, pile, c, b])
	PortBag.add(s, data, 1, b, -1)
	same("without a line named the first piece goes", _row(s, data, 1), [a, pile, c, b])
	PortBag.take_piece(s, 1, pile, false)
	same("a pile of two keeps its place when one goes", _row(s, data, 1), [a, pile, c, b])
	PortGoods.move_one(s, data, 1, 2, c, 2)
	same("handed over", [_row(s, data, 1), _row(s, data, 2)], [[a, pile, b], [c]])
	var again := PortState.new()
	again.things = s.things
	again.lies = JSON.to_native(JSON.parse_string(JSON.stringify(JSON.from_native(s.lies))))
	PortBag.add(again, data, 1, a, 1)
	same("the same through a file", _row(again, data, 1), [a, pile, b, a])
	PortBag.take_piece(s, 1, pile, false)
	if PortMore.sort(s, data, 1):
		same("put in order, equal ones side by side", _row(s, data, 1).size(), 3)


## The first thing of which many lie on one place.
func _pile(data: String) -> int:
	return range(1, 1100).filter(func(n: int) -> bool: return PortBag.is_thing(data, n) and not PortBag.important(data, n) and not PortBag.single(data, n))[0]


## What may be put in, and what cannot be there at all (Box_HasRoom, Items_Add, Box_MoveOne). Points 585 to 588.
func _room(data: String, singles: Array) -> void:
	var s := PortState.new()
	var a: int = singles[0]
	var story: int = range(1, 1100).filter(func(n: int) -> bool: return PortBag.is_thing(data, n) and PortBag.important(data, n))[0]
	same("room for thing 0, for person 305, 304", [PortBag.has_room(s, data, 1, 0), PortBag.has_room(s, data, 305, a), PortBag.has_room(s, data, 304, a)], [false, false, true])
	same("thing 0 put in", [PortBag.add(s, data, 1, 0, 1), s.things.get(1, {})], [0, {}])
	same("out of an empty bag", [PortGoods.move_one(s, data, 2, 3, a), PortGoods.move_one(s, data, 2, 3, _pile(data)), s.things.get(3, {})], [false, false, {}])
	PortBag.add(s, data, 2, a, 1)
	PortBag.put_on(s, 2, a, 1)
	same("the only one is worn", [PortGoods.move_one(s, data, 2, 3, a), s.things.get(3, {}), s.things[2]], [false, {}, {a: 1}])
	for i in MOST:
		PortBag.add(s, data, 1, singles[i], 1)
	same("a hundred things: may one of the story be handed over, does it find a place", [PortBag.has_room(s, data, 1, story), PortBag.add(s, data, 1, story, 1)], [false, 1])


## A game saved before the places were noted, and one where counts and places do not fit: nothing is lost and nothing comes in.
func _old_game(data: String, singles: Array) -> void:
	var s := PortState.new()
	var a: int = singles[0]
	var b: int = singles[1]
	var pile := _pile(data)
	s.things = {1: {a: 2, b: 1, pile: 30}}
	s.worn = {1: {a: 1}}
	same("a game from before", PortBag.entries(s, data, 1), [[a, 1, true, 0], [a, 1, false, 1], [b, 1, false, 2], [pile, 30, false, 3]])
	s.lies = {1: [b, b, 7, a]}
	same("places that do not fit the counts", _row(s, data, 1), [b, a, a, pile])
	same("   how many of each", s.things[1], {a: 2, b: 1, pile: 30})


## What the seller has lies in the shop as he carries it, each kind once (Shop_FillList).
func _dear(data: String) -> void:
	for who: int in field.state.things:
		var seen := {}
		for n: int in _row(field.state, data, who):
			seen[n] = seen.get(n, 0) + 1
		for n: int in field.state.things[who]:
			if seen.get(n, 0) != (int(field.state.things[who][n]) if PortBag.single(data, n) else 1):
				_say(false, "person %d, thing %d: %d lines" % [who, n, seen.get(n, 0)])
				return
	_say(true, "every thing of %d people of a new game has its lines" % field.state.things.size())


## Is it what it should be?
func same(what: String, got: Variant, should: Variant) -> void:
	_say(got == should, "%s: %s%s" % [what, got, "" if got == should else " in place of %s" % [should]])


## A line of the answer: right, or WRONG and counted.
func _say(good: bool, what: String) -> void:
	wrong += int(not good)
	print("%s  %s" % ["right" if good else "WRONG", what])
