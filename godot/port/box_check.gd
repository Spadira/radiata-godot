extends SceneTree
## The pages of window 7 in all their kinds, with many things, with one and with none, and window 24, which hands over what lies in chests: notes one after another, then the page for what has no room.   -s port/box_check.gd -- [FOLDER for pictures]

const SHELF := 261                 # whose bag the shelf is
const HAS := {0: 4, 1: 4, 2: 4, 3: 4, 4: 5, 5: 5, 6: 5}      # kind of page -> kind of thing in it

const KEEPS := 165                 # a single thing that may not be given away
const LETTER := 893                # one that must be taken
const PILE := 823                  # one that may go

var wrong := 0                     # answers that are not as they should be
var field: PortField
var _to := ""                      # folder for pictures, "" = none


## The room, then every kind.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_to = args[0] if args else ""
	_go()


## Prints one result.
func _is(what: String, here: Variant, there: Variant) -> void:
	if here != there:
		wrong += 1
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## A picture after so many rounds.
func _shot(name: String, rounds := 30) -> void:
	for i in rounds:
		if not field.page:                               # the walk goes on only by hand here
			field._physics_process(1 / 60.0)
		await process_frame
	if _to and DisplayServer.get_name() != "headless":
		root.get_texture().get_image().save_png(_to.path_join("box_%s.png" % name))


## Up to so many different things that this page would show.
func _things(how: int, most: int) -> Array:
	var out := []
	for n in range(1, 1024):
		var t := PortBag.thing(field.data, n)
		var word := PortGoods.word(field.data, n)
		if t and out.size() < most and (int(t.kind) == HAS[how] if how < 7 else int(t.word) & 4 != 0) and (not how in [2, 3] or word & 1):
			out.append(n)
	return out


## All kinds one after the other.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.set_physics_process(false)
	field.set_meta("pages", true)
	for how in 8:
		field.state.things.clear()
		for n: int in _things(how, 14):
			PortBag.add(field.state, data, SHELF, n, 2)
		if how in [2, 3]:                                # no book has the mark for the library, so its list is always empty
			continue
		var got := []
		var p := PortBoxPage.open(field, how, SHELF, 1)
		field._show_page(p, func(a: Variant) -> void: got.append(a))
		await _shot("%d" % how)
		var many := p._shown.size()
		if many > 9:
			for i in 8:
				p.act("down")
			await _shot("%d_rolls" % how, 4)
			await _shot("%d_rolled" % how, 20)
		p.act("square")
		_is("kind %d: the thing big" % how, p.above is PortBigPage, true)
		await _shot("%d_big" % how)
		p.act("yes")
		var item: int = p._shown[p.list.at][0]
		var before: int = field.state.things[SHELF][item]
		p.act("yes")
		_is("kind %d: it asks" % how, p.above is PortQuestion, true)
		await _shot("%d_sure" % how)
		p.act("no")
		_is("kind %d: circle moves nothing" % how, [p.above == null, field.state.things[SHELF][item]], [true, before])
		p.act("yes")
		p.act("yes")
		if how == PortBoxPage.PLAY:
			_is("the record plays", [field.state.vars[26] == PortGoods.word(data, item), got], [true, []])
		else:
			_is("kind %d: one piece less" % how, [field.state.things[SHELF][item], got], [before - 1, [1] if how == PortBoxPage.GIVE else []])
		if not got:
			p.act("no")
			_is("kind %d: left" % how, got, [1])
		await process_frame
	var full := []
	for n in range(1, 1024):
		if full.size() < PortBag.PLACES and PortBag.thing(data, n) and PortBag.thing(data, n).get("kind", 9) < 4:
			full.append(n)
			PortBag.add(field.state, data, 1, n, 1)
	PortBag.add(field.state, data, SHELF, _things(0, 1)[0], 1)
	var p := PortBoxPage.open(field, 0, SHELF, 1)
	field._show_page(p)
	p.act("yes")
	_is("a full bag: the notice", p.above is PortNote, true)
	await _shot("full")
	p.act("no")
	p.act("no")
	await process_frame
	field.state.things.clear()
	var got := []
	p = PortBoxPage.open(field, 7, 1, SHELF)
	field._show_page(p, func(a: Variant) -> void: got.append(a))
	p.act("yes")
	_is("nothing to give: no question", p.above == null, true)
	p.act("no")
	await _shot("cancel")
	p.act("yes")
	_is("Cancel? the hand begins at No, which stands above", [p.above == null, got], [true, []])
	p.act("no")
	p.act("down")
	p.act("yes")
	_is("Cancel? Yes", got, [2])
	await _received()
	await _no_way_out()
	print("box_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## An order of a script to window 24, and with 5 its answer.
func _tell(order: int, thing := -1, many := 1) -> int:
	var a := PackedInt64Array([order << 16 | 24])
	if thing >= 0:
		a.append(many << 16 | thing)
	field.people.command(0x1b, 1 if thing >= 0 else 0, a, PortScripts.open([0, 0, 0], 3, 0, 1))
	return field.state.vars[18]


## Asks until the window answers or a page is there; each note is read at once. Returns the last answer.
func _until_done() -> int:
	for i in 40:
		var answer := _tell(5)
		if answer != 0 or field.page:
			return answer
		field.people.plate.clear_plate()
	return -9


## What a chest does: open, name the things, begin, wait, close (rooms 122 and others, script 205).
func _received() -> void:
	var s := field.state
	var data := field.data
	var bag: Dictionary = s.things.get_or_add(s.leads, {})
	var sword := 0                                       # a single thing, a pile, and one that must be taken
	var pile := 0
	var must := 0
	for n in range(1, 1024):
		var t := PortBag.thing(data, n)
		if not t or PortBag.important(data, n) or not t.name:
			continue
		if not int(t.bits) & 0x80:
			must = must if must else n
		elif PortBag.single(data, n):
			sword = sword if sword else n
		else:
			pile = pile if pile else n
	bag.clear()
	_tell(1)
	_tell(7, pile, 3)
	_tell(7, sword, 1)
	_tell(11)
	_is("the first note is there", field.people.plate.up, true)
	await _shot("note")
	_is("chest: both are in the bag, the window answers", [_until_done(), bag.get(pile, 0), bag.get(sword, 0)], [1, 3, 1])
	_tell(12)
	bag.clear()
	var own := []
	for n in range(1, 1024):
		if own.size() < PortBag.PLACES and n != pile and n != must and PortBag.thing(data, n) and not PortBag.single(data, n) and not PortBag.important(data, n):
			own.append(n)
			bag[n] = 5
	var fills := PortBag.PLACES - own.size()
	if fills > 0:
		bag[sword] = fills
	_tell(1)
	_tell(7, pile, 3)
	if must:
		_tell(7, must, 1)
	PortPage.speak_by(field.people.sound)
	field.people.sound.noting = true
	field.people.sound.notes.clear()
	_tell(11)
	_until_done()
	var p := field.page as PortSwapPage
	_is("no room: the page for swapping", p != null, true)
	_is("it opens with a noise", field.people.sound.notes.map(func(n: Array) -> int: return n[1]).count(PortPage.PAGE_COMES), 1)
	if not p:
		return
	await _shot("swap", 60)
	print("  new %s, own %d" % [p.won, p.own.size()])
	if not p.may_leave():
		p.act("no")
		p.act("no")
		_is("what must be taken cannot be left", p.above is PortNote, true)
		await _shot("swap_must")
		p.above.act("yes")
		p.act("up")
	else:
		p.act("no")
		p.act("up")
	for i in p.won.size():                               # the one that must be taken first, else the first
		if not p.may_go(p.won[i][0]):
			p.things.at = i
	var new: int = p.won[p.things.at][0]
	p.act("yes")
	_is("then the own things have the hand", p.list == p.bag, true)
	p.act("square")
	_is("seen big over his own: with a noise", field.people.sound.notes[-1][1], PortPage.CHOOSE)
	field.people.sound.notes.clear()
	p.above.act("no")
	_is("and away without one", [field.people.sound.notes, p.above], [[], null])
	for i in 9:
		p.act("down")
	await _shot("swap_rolls", 4)
	await _shot("swap_own")
	while not p.bag.texts[p.bag.at][2]:
		p.act("down")
	var old: int = p.own[p.bag.at][0]
	p.act("yes")
	_is("they change places", [bag.has(new), bag.has(old), p.won.any(func(e: Array) -> bool: return e[0] == old), p.list == p.things], [true, false, true, true])
	await _shot("swapped")
	p.act("no")
	p.act("no")
	_is("End?", p.above is PortQuestion, true)
	await _shot("swap_end")
	p.act("yes")
	await process_frame
	_is("left, the window answers", [field.page == null, _tell(5)], [true, 1])


## A bag in which nothing may be given away, and one more thing that must be taken: no button leads out, as in the original (GotSwap_CanGive, GotSwap_MayLeave), which has no other way either.
## No creature drops such things; whether a story could hand over a hundred of them is not counted, 34 different ones come by window 24.
func _no_way_out() -> void:
	var s := field.state
	var bag: Dictionary = s.things.get_or_add(s.leads, {})
	bag.clear()
	bag[KEEPS] = PortBag.PLACES
	_tell(1)
	_tell(7, LETTER, 1)
	_tell(11)
	_until_done()
	var p := field.page as PortSwapPage
	_is("a bag of things that must be kept: the page", [p != null, p and p.bag.texts.any(func(l: Array) -> bool: return l[2])], [true, false])
	if not p:
		return
	for what in ["yes", "yes", "square", "no", "no", "no", "no"]:      # to the own things, one refused, seen big, that away, back, to "End", refused
		(p.above if p.above else p as PortPage).act(what)
		await process_frame
	_is("he cannot leave, and nothing is lost", [p.above is PortNote, field.page == p, _tell(5), p.won.map(func(e: Array) -> int: return e[0]), bag], [true, true, 0, [LETTER], {KEEPS: PortBag.PLACES}])
	p.above.act("no")
	bag[KEEPS] -= 1                                      # with one place free by other means
	bag[PILE] = 1
	p._fill()
	p.things.at = 0
	p.act("yes")
	p.bag.at = p.bag.texts.find_custom(func(l: Array) -> bool: return l[2])
	p.act("yes")
	p.act("no")
	p.act("no")
	_is("with one that may go there is a way", p.above is PortQuestion, true)
	p.above.act("yes")
	await process_frame
	_is("and it is taken", [field.page == null, bag.get(LETTER, 0), bag.get(PILE, 0)], [true, 1, 0])
