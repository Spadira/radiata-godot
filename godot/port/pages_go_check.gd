extends SceneTree
## How long closed pages of the field's windows stay on the screen, and how long the script waits for them.   -s port/pages_go_check.gd
## The rounds are those of the last movements in the data (Widget_LeaveWith, Window_Update).

const SHELF := 60                  # somebody who has things in a box

var wrong := 0                     # answers that are not as they should be
var field: PortField
var got: Variant                   # answer of the page that was closed last


## Starts.
func _initialize() -> void:
	_go()


## Prints one result.
func _is(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## What a closed page has left on the screen.
func _left_behind() -> Array:
	return field.get_children().filter(func(c: Node) -> bool: return c is CanvasLayer and not c is PortPage and c.get_child_count() and c.get_child(0) is PortFlat and not c.is_queued_for_deletion())


## Rounds until nothing of it is left but the hand.
func _slides() -> int:
	var of := _left_behind()
	for g: Node in of:
		g.set_process(false)
	for i in 60:
		if not of.any(func(g: Node) -> bool: return not g.is_queued_for_deletion() and (g.get_child(0) as PortFlat).things.any(func(t: PortFlat.Thing) -> bool: return t.built != PortLook.HAND)):
			return i
		for g: Node in of:
			if not g.is_queued_for_deletion():
				g._process(1.0001 / 60)
	return 60


## Puts a page over the game and lets it come in.
func _open(p: PortPage) -> PortPage:
	got = null
	field._show_page(p, func(a: Variant) -> void: got = a)
	for i in 4:
		await process_frame
	return p


## An order to a window; returns what variable 18 says then.
func _tell(window: int, order: int) -> int:
	field.people.command(0x1b, 0, PackedInt64Array([order << 16 | window]), PortScripts.open([0, 0, 0], 3, 0, 1))
	return field.state.vars[18]


## Everything.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	PortSave.folder = "user://pages_go_check"
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new("", true), "a3", 1)
	field.set_physics_process(false)
	field.set_meta("pages", true)
	var s := field.state
	var herb := 823
	PortBag.add(s, data, 1, herb, 3)
	field.hand_out()
	PortRecords.set_value(s, data, 1, 0x06, 100000)
	s.things[SHELF] = {herb: 4}
	await _windows()
	await _pages(herb)
	await _jobs()
	await _saving()
	print("pages_go_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A script tells the window to go: it keeps its answer while the page slides out, then it is -1.
func _windows() -> void:
	for w: Array in [[7, func() -> PortPage: return PortBoxPage.open(field, 0, SHELF, 1), "no", 11], [13, func() -> PortPage: return PortPartyPage.open(field), "no,yes", 11],
			[17, func() -> PortPage: return PortLessonsPage.open(field), "no", 9], [24, func() -> PortPage: return PortSwapPage.with(field, [[823, 1]]), "no,no,yes", 9]]:
		field.people._windows[w[0]] = 0
		field._show_page(w[1].call(), func(_a: Variant) -> void: field.people._windows[w[0]] = 1)
		for i in 4:
			await process_frame
		var p := field.page
		for one: String in w[2].split(","):
			p.act(one)
		_is("window %d: closed, it answers" % w[0], [field.page == null, _tell(w[0], 5)], [true, 1])
		_tell(w[0], 12)
		var of := _left_behind()
		for g: Node in of:
			g.set_process(false)
		var rounds := 0
		while _tell(w[0], 5) != -1 and rounds < 60:
			for g: Node in of:
				if is_instance_valid(g) and not g.is_queued_for_deletion():
					g._process(1.0001 / 60)
			rounds += 1
		_is("  told to go: rounds until it is away", rounds, w[3] + 1)
		await process_frame


## Pages that lie over others.
func _pages(herb: int) -> void:
	var shop := await _open(PortShopPage.open(field, PortGoods.BUY, 113, 1)) as PortShopPage
	if shop._lines:
		shop.list.at = maxi(range(shop._lines.size()).filter(func(i: int) -> bool: return shop.list.texts[i][2])[0], 0)
		shop.act("yes")
		await process_frame
		shop.act("no")
		_is("shop: \"how many\" left", [shop.above == null, _slides()], [true, 12])
		await process_frame
		shop.act("yes")
		await process_frame
		shop.act("yes")
		await process_frame
		shop.act("no")
		_is("shop: \"Continue?\" left", [shop.above is PortHowMany, _slides()], [true, 10])
		await process_frame
		shop.act("no")
		_slides()
		await process_frame
	shop.act("no")
	_is("shop left", [got, _slides()], [2, 10])
	await process_frame
	var box := await _open(PortBoxPage.open(field, 0, SHELF, 1)) as PortBoxPage
	for how in range(1, 7):                              # the first kind of box that takes this thing
		if not box._shown:
			box.act("no")
			await process_frame
			box = await _open(PortBoxPage.open(field, how, SHELF, 1)) as PortBoxPage
	box.act("yes")
	await process_frame
	box.act("no")
	_is("box: \"You sure?\" left", [box.above == null, _slides()], [true, 10])
	await process_frame
	box.act("no")
	_slides()
	await process_frame
	field.state.party = [[1, false], [2, false], [47, false], [3, false]]
	var room := await _open(PortMakeRoomPage.open(field, 6))
	room.act("yes")
	await process_frame
	room.act("yes")
	_is("somebody asked to make room: the hand begins at the leader, who cannot go", [room.above == null, got], [true, null])
	room.act("down")
	room.act("yes")
	await process_frame
	room.act("yes")
	_is("somebody makes room: card, places, paper and question go", [got, _slides()], [2, 12])
	await process_frame
	field.state.party = []
	var things := await _open(PortItemsPage.open(field)) as PortItemsPage
	var whom := PortWhomPage.open(field, herb)
	things.over(whom)
	await process_frame
	whom.act("no")
	_is("cards of the page \"on whom\" slide out over the things", things.picture.things.filter(func(t: PortFlat.Thing) -> bool: return t.leaves and t.built == PortLookMenu.CARD).size(), 1)
	field.page.close(null)
	await process_frame
	var told := PortNote.open("Already learned")
	told.style = "whom"
	await _open(told)
	told.act("yes")
	_is("the note over the persons goes on to the right (MenuItemAll_Leave)", _slides(), 12)
	await process_frame
	var wear := await _open(PortQuestion.ask("Equip?", ["Yes", "No"], 0, "wear", true))
	wear.act("yes")
	_is("\"Equip?\" goes down again (ShopPutOn_Leave)", _slides(), 10)
	await process_frame


## The list of jobs goes at once with the script's order 2; the single sheet slides out before the window is away, and it can be closed 60 rounds after it has slid in.
func _jobs() -> void:
	field.state.set_flag(PortJobPage.STATE, 1, 1)
	field.state.vars[PortJobPage.TAKEN] = 0
	_tell(1, 11)
	await process_frame
	field.page.act("no")
	field.page.act("yes")
	_is("jobs left: the list does not stay behind", [_tell(1, 5), _slides()], [2, 12])
	_tell(1, 2)
	await process_frame
	field.state.vars[PortJobPage.TAKEN] = 1
	_tell(1, 11)
	var p := field.page as PortJobPage
	p.set_physics_process(false)
	p.picture.set_process(false)
	var rounds := 0
	while field.page and rounds < 200:
		p.picture.step()
		p._physics_process(1 / 60.0)
		rounds += 1
		p.act("yes")
	_is("single sheet: rounds until cross closes it", rounds, 11 + 60)
	_is("  it slides out and the window waits", _tell(1, 5), 0)
	_slides()
	_is("  then it is away", _tell(1, 5), -1)
	await process_frame


## The page for saving comes out of the black and goes back into it.
func _saving() -> void:
	var p := PortSavePage.to_save(field)
	got = null
	field._show_page(p, func(_a: Variant) -> void: got = "closed")
	p.set_process(false)
	_is("the page for saving is black at first", p._dark.color.a, 1.0)
	for i in 12:
		p._process(1.0001 / 60)
	_is("  bright after 12 rounds", p._dark.color.a, 0.0)
	p.act("no")
	var rounds := 0
	while got == null and rounds < 60:
		p._process(1.0001 / 60)
		rounds += 1
	_is("  left: rounds until it closes", rounds, 12)
	await process_frame
