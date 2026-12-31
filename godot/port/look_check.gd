extends SceneTree
## The pages of the menu as they are drawn:  -s port/look_check.gd -- FOLDER-of-saved-games-of-the-original [FOLDER]
## Goes through the pages; in the folder each leaves its picture and a list of its pieces, to be laid beside a recording of the original. Checks by itself that each page has its picture, that the hand
## stands at every line of its list, and that nothing of the texts runs out of the paper to the right.

const FLEE_BALL := 866  # a thing that asks for nobody
const FRIENDS := [44, 63, 146, 283, 28, 12, 13, 14, 15, 16, 17, 18]      # who is made a friend for the page of window 13; more than its ten lines

var failed := 0  # how many tests failed
var folder := ""  # for pictures and lists, "" = none
var field: PortField  # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## The page that lies on top.
func _top() -> PortPage:
	var p := field.page as PortPage
	while p and p.above:
		p = p.above
	return p


## Presses these one after the other, with a comma between them.
func _press(what: String) -> void:
	for one in what.split(",", false):
		(field.page as PortPage).act(one)
		for i in 3:
			await process_frame


## Circle until this page is on top again; how many presses it took.
func _back_to(page: PortPage) -> int:
	var n := 0
	while page.above and n < 5:
		n += 1
		await _press("no")
		await create_timer(1.0).timeout                  # some grow dark first
	return n


## Looks the page on top over; keeps its picture and a list of its pieces.
func _snap(name: String) -> void:
	for i in 40:
		await process_frame
	var p := _top()
	if not p:
		_say(false, name + ": no page")
		return
	_say(p.picture != null, "%s is drawn as the game does" % name)
	if not p.picture:
		return
	for i in 60:
		p.picture.step()
	var lost := range(p.list.first, mini(p.list.first + p.list.shown, p.list.texts.size())).filter(func(i: int) -> bool: return not p.picture.spots.has(i)) if p.list and p.get("opened") != true else []
	_say(not lost, "   lines without a place for the hand: %s" % [lost])
	if not folder:
		return
	var wrong := PortPageList.write(field.page as PortPage, folder.path_join(name + ".json"))
	_say(not wrong, "   the list of the page is written %s" % wrong)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(name + ".png"))


## Through all pages of the menu and the shops.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	folder = args[1] if args.size() > 1 else ""
	if folder:
		DirAccess.make_dir_recursive_absolute(folder)
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new(data.path_join("../mods"), false)
	PortSave.folder = "user://look_check"
	PortSave.cards = args[0]
	var which := PortSaveOriginal.files(args[0])
	field = PortSave.go_on(root, PortSaveOriginal.read(which[mini(4, which.size() - 1)], data), data, mods) if which else null
	if not field:
		_say(false, "the saved game")
		_end()
		return
	field.set_meta("pages", true)
	field.state.set_flag(0x1bb, 1, 0)                    # the entry for links is there
	field.state.set_flag(PortLinksPage.CROSS, 7, 2)
	field.state.flags[PortCommandsPage.SHOWN] = 1
	for n in 50:
		field.state.flags[PortCommandsPage.KNOWN + n] = int(n in [1, 3, 8, 9, 13, 15, 16])
	for n: int in [1, 2, 5]:
		field.state.flags[PortLinksPage.KNOWN + n] = 1
	for i in 30:
		await physics_frame
	var menu := PortMenu.open(field)
	field._show_page(menu)
	await _snap("menu")
	for i in 480:
		menu.picture.step()
	_say(menu.picture._help != null, "the line of help comes")
	await _snap("menu help")
	await _press("yes")
	await _snap("cards")
	await _press("yes")
	await _snap("status")
	_to(PortStatusPage.THING, 2)
	await _press("yes")
	await _snap("worn")
	await _press("no")
	_to(PortStatusPage.ATTACK)
	await _press("yes")
	await _snap("combo")
	await _press("no")
	_to(PortStatusPage.SKILL)
	await _press("yes")
	await _snap("ability")
	await _tried()
	await _press("no")
	_to(PortStatusPage.COMMANDS)
	await _press("yes")
	_say(_top() is PortCommandsPage and _top().all == [1, 3, 8], "the commands for one: %s" % [_top().get("all")])
	await _snap("commands")
	await _press("square")
	await _snap("command")
	await _press("no,R1")
	_say(_top().all.size() == 4, "the commands for all: %d" % _top().all.size())
	await _snap("commands of all")
	await _press("no")
	_to(PortStatusPage.VOLTY)
	await _press("yes")
	_say(_top() is PortVoltyPage, "the volty attacks: %s" % [_top().list.texts])
	await _press("down")
	await _snap("volty")
	await _press("no,no,no,down,yes,down,square")
	_say(_top() is PortBigPage, "Square shows the thing big")
	await _snap("thing")
	await _press("no")
	var had: Dictionary = field.state.things[1].duplicate()
	await _press("select")
	_say(had.size() == field.state.things[1].size() and had.keys().all(func(n: int) -> bool: return had[n] == field.state.things[1][n]) and had.keys() != field.state.things[1].keys(), "Select puts %d things in order" % had.size())
	await _press("select")
	await _snap("items")
	await _press("yes")
	await _snap("use")
	await _press("yes")
	await _snap("whom")
	await _press("yes")
	await _snap("really")
	await _press("no,no,down,yes")                        # the box with Use and Discard stays below
	await _snap("many")
	await _press("no,no,left,down")
	await _snap("important")
	await _press("no")
	await _slides(menu, "yes", [0xa, 0xfc, 0x1f6, 0x202], [0x46, 0x68, 0x6a, 0x6c, 0x6e, 0x84, 0x86])
	menu.list.at = 0
	await _press("yes")
	await _slides(menu, "yes", [0xa, 0xfc, 0x1f6], [0x32, 0xaa, 0xbe, 0x200])
	await _press("yes")
	_to(PortStatusPage.SKILL)
	await _slides(_top(), "yes", [0xaa, 0xbe], [0x212])
	_to(PortStatusPage.VOLTY)
	await _slides(_top(), "yes", [0xaa, 0xbe], [0xc8])
	await _quickly(_top())
	await _press("no,no,down")
	menu.list.at = menu._entries.find("Links")
	if menu.list.at >= 0:
		await _press("yes")
		await _snap("links")
		var cross := _top()
		var went := []
		for way: String in ["down", "up", "right", "right", "left"]:
			cross.act(way)
			went.append(cross.list.at)
		_say(went == [3, 1, 2, 2, 0], "each direction goes to its own button: %s" % [went])
		await _press("yes")
		await _snap("link list")
		await _press("square")
		await _snap("link")
		await _press("no")
		_top().list.at = 0                               # these lists have no pages
		await _press("down,yes")
		var links := _top() as PortLinksPage
		var first := links.places.duplicate()
		var which_link := links._link
		_say(links.list.at == links.list.texts.size() - 1, "End is where the hand begins")
		links.list.at = 0
		await _press("yes")
		await _snap("link places")
		await _press("down,yes")
		links.list.at = links.list.texts.size() - 1
		await _press("yes")
		_say(PortMore.places(field.state, data, which_link) != first and PortLinksPage.on_button(field.state, 0) == which_link, "two changed places: %s, now %s" % [first, PortMore.places(field.state, data, which_link)])
		await _press("no")
	menu.list.at = menu._entries.find("Friends")
	if menu.list.at >= 0:
		await _press("yes,down")
		await _snap("friends")
		var book := _top()
		await _press("down,down,R1")
		_say(book.list.at == 3, "in the other order the hand stays on its line: %d" % book.list.at)
		await _press("L1")
		book.list.move(range(book.list.texts.size()).filter(func(i: int) -> bool: return book.list.texts[i][2]).front() - book.list.at)
		await _press("yes")
		_say((field.page.above as PortFriendsPage).opened, "the page of a friend is open")
		await _snap("friend")
		var at := book.list.at
		await _press("down")
		_say(book.list.at != at and book.list.texts[book.list.at][2], "from friend to friend")
		await _press("no")
		await _press("no")
	menu.list.at = menu._entries.find("Settings")
	await _press("yes")
	await _snap("settings")
	await _press("no")
	menu.list.at = menu._entries.find("Load")
	await _press("yes")
	await _snap("load")
	await _press("yes")
	await _snap("load ask")
	_say(await _back_to(menu) in [1, 2] and not menu.above, "from loading back to the menu")
	menu.list.at = menu._entries.find("Quit")
	await _press("yes")
	await _snap("quit")
	_say(await _back_to(menu) == 1 and field.page == menu, "one press leads from the question back to the menu")
	await _press("no")
	for how: int in [PortGoods.BUY, PortGoods.SELL]:
		field._show_page(PortShopPage.open(field, how, 1 if how == PortGoods.SELL else 200, 1 if how == PortGoods.BUY else 200))
		await _snap("shop %d" % how)
		if (field.page as PortPage).list.texts:
			await _press("down,yes")
			await _snap("shop many %d" % how)
			if _top() is PortHowMany:
				await _press("up,yes")
				await _snap("shop sure %d" % how)
		field.page.free()
		field.page = null
	await _flee()
	await _party()
	_end()


## Another page is opened from this one with a press and closed again: going, these moving pictures of the page slide out (gone, by how they are built), and those of the other one coming back;
## in the end nothing is left over and everything stands where it stood.
func _slides(page: PortPage, press: String, gone: Array, back: Array) -> void:
	await _press("")
	_still(page)
	var before := _stands(page)
	page.act(press)
	var other := page.above
	_say(gone.all(func(n: int) -> bool: return n in _leaving(other)), "%s: what makes room slides out: %s" % [other.get_script().get_global_name(), _leaving(other)])
	_still(other)
	_say(_leaving(other).is_empty(), "  and is gone")
	other.act("no")
	_say(back.all(func(n: int) -> bool: return n in _leaving(page)), "  closed, it slides out: %s" % [_leaving(page)])
	await process_frame
	_still(page)
	var after := _stands(page)
	var other_now := []                                  # [how it is built, piece, before, now]
	for n: int in before:
		for i in before[n].size():
			if not after.has(n) or after[n][i] != before[n][i]:
				other_now.append([n, i + 1, before[n][i], after[n][i] if after.has(n) else null])
	_say(_leaving(page).is_empty() and not other_now, "  and all stands as before: %s" % [other_now.slice(0, 3)])


## Presses that come so fast that no slide gets on: from a line of Status to its page and back, three times, then out to the menu and in again. A page that opens shows of what slides only what the page just before it had, and in the end all stands as before.
func _quickly(status: PortPage) -> void:
	var menu := field.page as PortPage
	_still(status)
	var before := _stands(status)
	var strange := []                                    # what slides out though the page just before did not have it
	for i in 3:
		for rounds in 2:                                 # without a round between the presses, and with one
			var had := _shows(status)
			status.act("yes")
			strange.append_array(_leaving(status.above).filter(func(n: int) -> bool: return not n in had))
			_say(_leaving(status).is_empty(), "  nothing is left to slide out later")
			for k in rounds:
				status.above.picture.step()
			had = _shows(status.above)
			status.above.act("no")
			strange.append_array(_leaving(status).filter(func(n: int) -> bool: return not n in had))
			for k in rounds:
				status.picture.step()
	status.act("no")
	menu.act("yes")
	var again := menu.above
	again.act("no")
	menu.act("yes")
	_say(strange.is_empty(), "pressed on during the slides: pieces of an older page: %s" % [strange])
	await process_frame
	_to(PortStatusPage.VOLTY)
	_still(_top())
	var after := _stands(_top())
	_say(_leaving(_top()).is_empty() and before.keys().all(func(n: int) -> bool: return after.get(n) == before[n]), "  and all stands as before: %s" % [before.keys().filter(func(n: int) -> bool: return after.get(n) != before[n])])


## How the moving pictures are built that a page has for itself, without those on their way out.
func _shows(page: PortPage) -> Array:
	return page.picture.things.filter(func(t: PortFlat.Thing) -> bool: return not t.leaves).map(func(t: PortFlat.Thing) -> int: return t.built)


## As many rounds as anything needs to come and to go, after what has changed was written.
func _still(page: PortPage) -> void:
	page.picture.paint()
	for i in 60:
		page.picture.step()


## How the moving pictures are built that are on their way out.
func _leaving(page: PortPage) -> Array:
	return page.picture.things.filter(func(t: PortFlat.Thing) -> bool: return t.leaves).map(func(t: PortFlat.Thing) -> int: return t.built)


## Places, colours and letters of all that can slide out: how it is built -> its pieces, [] for one that is not seen.
func _stands(page: PortPage) -> Dictionary:
	var all := {}
	for t in page.picture.things:
		if PortLook.LEAVES.has(t.built) and t.pieces_shown:
			all[t.built] = t.pieces.map(func(p: PortFlat.Piece) -> Array: return [] if p.bits & PortFlat.HIDDEN and not p.text and not p.number else [p.at.round(), p.size.round(), p.cut, p.bits & PortFlat.HIDDEN, p.colours[0].to_html(), p.text, p.number])
	return all


## The abilities, with some more learned: beside each that would change HP or one of the four values this is written in the colour for more or for less, beside the others all is black.
func _tried() -> void:
	var flags := field.state.flags.duplicate()
	(field.page as PortPage).act("no")
	for k in range(1, PortCombo.ABILITIES + 1):
		field.state.set_flag(PortRewards.ABILITIES + (k - 1) * 3, 2, 5)
	await _press("yes")
	var p := _top() as PortAbilityPage
	var picture := p.picture as PortLookAbility
	var changes := 0
	var wrong := []
	for i in p.list.texts.size():
		p.list.at = i
		p._moved()
		picture._paint()
		var coloured := [0xe, 0x13, 0x14, 0x15, 0x16].filter(func(n: int) -> bool: return picture.values.part(n).tint.a > 0).size()
		changes += int(coloured > 0)
		if coloured != p._about.text.count("  >  "):
			wrong.append(p.list.texts[i][0])
	_say(changes > 0 and not wrong, "the values with the ability at the hand: %d of %d change some; wrong: %s" % [changes, p.list.texts.size(), wrong])
	field.state.flags = flags


## The Flee Ball asks at once and shows no cards (MenuItemWhom_Build).
func _flee() -> void:
	field._show_page(PortWhomPage.open(field, FLEE_BALL))
	for i in 5:
		await process_frame
	var p := field.page as PortWhomPage
	_say(p.above is PortQuestion and (p.picture as PortLookWhom).cards.is_empty(), "the Flee Ball has a question and no cards")
	await _snap("flee")
	p.free()
	field.page = null


## The cursor of the status page goes to this kind of line, the nth of them.
func _to(kind: int, n := 0) -> void:
	var p := _top() as PortStatusPage
	p._worn.at = p._what.find([kind, n])
	p._worn.draw_up()
	p._moved()


## Who comes along (window 13): with nobody, with somebody who has to stay, the friends in every order, the question.
func _party() -> void:
	for who: int in FRIENDS:
		PortRecords.set_value(field.state, field.data, who, PortPartyChoice.FRIEND, 1)
	field.state.party = field.state.party.slice(0, 1) + [[FRIENDS[0], true]]
	var p := PortPartyPage.open(field)
	field._show_page(p)
	await _snap("party")
	_say(p.picture._arrows.size() == 2, "the bar has its two arrows")
	await _press("yes,up")
	var friends := p.list
	var last := friends.texts.size() - 1
	_say(friends.at == last and friends.first == last - 9, "up from the first friend leads to the last of %d" % last)
	await _snap("party last")
	await _press("no,yes")
	_say(p.list == friends and friends.at == last and friends.first == last - 9, "the list stands as it stood when he comes back to it")
	await _press("down,no")
	await _press("R1,R1,yes,down,down")
	await _snap("party friends")
	await _press("yes")
	await _snap("party three")
	_say(p.choice.draft.size() == 3, "a third one comes along")
	await _press("no")
	await _snap("party question")
	_say(p.picture._arrows.is_empty(), "no arrows while the question is open")
	field.page.free()
	field.page = null


## Prints the count and ends.
func _end() -> void:
	print("%d WRONG" % failed)
	OS.kill(OS.get_process_id())
