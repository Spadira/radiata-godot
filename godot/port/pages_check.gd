extends SceneTree
## The rules of the pages by presses:  -s port/pages_check.gd [-- FOLDER for pictures, needs a window]
## Paging, how many, tabs of the things, for whom, status, book of friends, combo, purse of a shop. The numbers are those of the original's own functions, named in docs/_likemenu.md.

const HERB := 823  # heals one
const BERRY := 843                 # raises STR for good
const BOOK := 773  # teaches a command
const POISONED := 6  # an ailment

var wrong := 0  # how many tests failed
var pictures := ""  # folder for them, "" = none
var field: PortField  # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints what came out, and what should have.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## These presses one after the other, with a comma between them.
func _press(page: Variant, what: String) -> void:
	for one in what.split(","):
		if is_instance_valid(page):              # with pictures it may have closed by itself meanwhile
			page.act(one)
		await process_frame


## A picture under this name, once everything that slides has come in.
func _shot(name_of: String, rounds := 30) -> void:
	if not pictures:
		return
	for i in rounds:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(pictures.path_join(name_of + ".png"))


## So many 1/60 s of the page.
func _wait(page: PortPage, rounds: int) -> void:
	for i in rounds:
		if is_instance_valid(page) and not page.is_queued_for_deletion():
			page._process(1 / 60.0)


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	pictures = args[0] if args else ""
	var data := ProjectSettings.globalize_path("res://").path_join("../data")
	await process_frame
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		OS.kill(OS.get_process_id())
	field.hand_out()
	for i in 5:
		await process_frame
	var s := field.state
	s.party = [[2, 0], [8, 0], [47, 0]]
	_paging()
	_how_many()
	await _plain()
	await _things(s, data)
	await _whom(s, data)
	await _for_all(s, data)
	await _lessons()
	await _status(s, data)
	await _notes(data)
	_second_weapon(s, data)
	_five_in_the_party(s)
	_numbers(s, data)
	await _friends(s, data)
	await _extra_line(s, data)
	await _combo(s, data)
	print("pages_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A page on and back (List_PageDown, List_PageUp).
func _paging() -> void:
	var rows := PortPage.Rows.new(8)
	rows.fill(range(20).map(func(i: int) -> Array: return [str(i), "", true]), 3)
	var out := []
	for i in 4:
		rows.turn(1)
		out.append([rows.first, rows.at])
	tell("pages on, 20 lines, 8 shown, from line 3", out, [[8, 11], [12, 15], [12, 19], [0, 0]])
	rows.fill(rows.texts, 19)
	rows.turn(1, false)
	tell("held at the end it stays there", rows.at, 19)
	rows.free()


## The number (HowMany_Enter).
func _how_many() -> void:
	var p := PortHowMany.ask("", 25)
	var out := []
	for what in ["down", "down", "left", "down", "down", "down", "right", "down", "up", "up"]:
		p.act(what)
		out.append(p.now)
	tell("how many of 25: ones, tens, stops at the ends, goes round from there", out, [25, 24, 24, 14, 4, 1, 1, 25, 1, 2])
	p.again = true
	p.act("down")
	p.act("down")
	tell("held it stops", p.now, 1)
	p.free()


## The plain page is only laid out when it is seen: without the game's pictures, and on a page that has none.
func _plain() -> void:
	var there := PortLook.data
	for with: bool in [true, false]:
		PortLook.data = there if with else ""
		var p := PortItemsPage.open(field)
		field._show_page(p)
		for i in 3:
			await process_frame
		var rows := p.things
		var drawn := with and PortLook.have()
		tell("things %s: is the plain page laid out, are its lines written" % ("with the game's picture" if drawn else "without it"), [p.picture != null, rows.is_visible_in_tree(), rows._lines.size() > 0], [drawn, not drawn, not drawn])
		p.close(null)
		for i in 3:
			await process_frame
		tell("it goes with its page", is_instance_valid(rows), false)
	PortLook.data = there
	var bare := PortPage.new()
	bare.list = PortPage.Rows.new(3)
	bare.list.fill([["a", "", true], ["b", "", true]], 1)
	bare.ground(bare.list)
	field.add_child(bare)
	for i in 3:
		await process_frame
	tell("a page without a picture of its own is seen as it is", [bare.picture == null, bare.list.is_visible_in_tree(), bare.list._lines.size()], [true, true, 3])
	bare.queue_free()
	await process_frame


## Tabs and list (MenuItemList_Pressed, MenuItemTab_Pressed).
func _things(s: PortState, data: String) -> void:
	for n: int in [HERB, BERRY, BOOK]:
		PortBag.add(s, data, 1, n, 1)
	var p := PortItemsPage.open(field)
	field._show_page(p)
	await process_frame
	tell("the cursor begins in the list", [p.list == p.things, p.tab], [true, 0])
	await _shot("things")
	await _press(p, "left,down,down")
	tell("left leads to the tabs, down to the next ones; the list follows", [p.list == p.tabs, p.tab], [true, 2])
	await _shot("tabs")
	await _press(p, "up")
	await _press(p, "yes")
	tell("yes on a tab: into its list", [p.list == p.things, p.tab, p.things.at], [true, 1, 0])
	await _press(p, "R1")
	tell("R1: the important things", p.tab, 4)
	await _press(p, "left")
	tell("which have no tabs", p.list == p.things, true)
	await _shot("important")
	await _press(p, "L1")
	tell("L1: back to the tab from before", p.tab, 1)
	await _press(p, "no")
	tell("and out", field.page == null, true)


## For whom (MenuItemWhom_Build, MenuItemWhom_Step).
func _whom(s: PortState, data: String) -> void:
	var r := PortRecords.of(s, data, 1)
	r["hp"] = 10
	PortRecords.of(s, data, 2)["ailment"] = POISONED
	var p := PortWhomPage.open(field, HERB)
	field._show_page(p)
	await process_frame
	p.set_process(pictures != "")                       # else pictures that take long count beside _wait
	await _press(p, "yes,yes")
	tell("a herb works at once, the values wait", [r["hp"] > 10, p.worked, p.written], [true, true, false])
	await _shot("herb", 8)
	if not pictures:
		_wait(p, 17)
		tell("16/60 s later they are there", p.written, true)
		_wait(p, 28)
		tell("28/60 s later it is still open", p.is_queued_for_deletion(), false)
		_wait(p, 4)
		tell("then it has closed", not is_instance_valid(p) or p.is_queued_for_deletion(), true)
	else:
		await _shot("herb2", 14)
	var end := Time.get_ticks_msec() + 5000              # by the clock: its rounds go by time, and a fast screen shows 60 pictures in less than it takes
	while field.page and Time.get_ticks_msec() < end:
		await process_frame
	tell("no page left", field.page == null, true)
	await _whom_noises(s, r)
	await _whom_cards()
	await _save_noises()
	await _one_piece(s)
	p = PortWhomPage.open(field, BERRY)
	field._show_page(p)
	await process_frame
	await _shot("berry")
	await _press(p, "yes")
	await _press(p, "down,yes")
	tell("\"Naw\" closes what raises a value", field.page == null and s.things[1].has(BERRY), true)
	p = PortWhomPage.open(field, BERRY)
	field._show_page(p)
	await process_frame
	var atk := int(r["atk"])
	await _press(p, "yes,yes")
	await _shot("berry2", 24)
	tell("STR + 2", int(r["atk"]) - atk, 2)
	await _press(p, "yes")
	await _press(p, "yes")
	tell("two presses hurry it", field.page == null, true)
	p = PortWhomPage.open(field, BOOK)
	field._show_page(p)
	await process_frame
	tell("a book is for who leads", p.party, [1])
	await _shot("book")
	await _press(p, "yes,yes")
	tell("he knows it now: %s" % p.learned(), [p.worked, p.tells()], [true, true])
	await _shot("book2", 40)
	await _press(p, "yes")
	tell("one press closes", field.page == null, true)


## What is heard on that page: refused, "Sure" outside of a fight, a thing that heals and one that works for good; and what "Naw" and a second refusal lead to
## (MenuCard_Pressed, MenuReally_Pressed, MenuItemWhom_Step).
func _whom_noises(s: PortState, r: Dictionary) -> void:
	PortPage.speak_by(field.people.sound)
	field.people.sound.noting = true
	r["hp"] = PortRecords.most_hp(r)
	var p := await _whom_page(HERB)
	tell("no use for it: refused, no box", [await _heard(p, "yes"), p.above == null], [[3], true])
	r["hp"] = 10
	p._fill()
	tell("a herb: chosen, Sure", [await _heard(p, "yes"), await _heard(p, "yes")], [[1], [0x5e]])
	p.close(true)
	await process_frame
	p = await _whom_page(BOOK)
	tell("a book: chosen, Naw", [await _heard(p, "yes"), await _heard(p, "down,yes"), field.page == null], [[1], [0, 1], true])
	var word := PortGoods.LEARNED + PortGoods.word(field.data, BOOK)
	s.flags[word] = 1
	p = await _whom_page(BOOK)
	tell("known already: refused, and why", [await _heard(p, "yes"), (p.above as PortNote).text], [[3], p.said(field.data, "captions", 54, "")])
	await _shot("book_known", 20)
	tell("away without a noise", [await _heard(p, "square,no"), p.above == null, field.page == p], [[], true, true])
	s.flags[word] = 0
	p._fill()
	await _press(p, "yes")
	tell("a book, Sure", await _heard(p, "yes"), [0x12])
	p.close(true)
	await process_frame
	s.flags[word] = 0
	s.things[1][BOOK] = 1
	field.people.sound.noting = false


## Of a single piece, too, it is asked how many are thrown away (MenuItemUse_Pressed).
func _one_piece(s: PortState) -> void:
	var had: int = s.things[1].get(BOOK, 0)
	var p := PortItemsPage.open(field)
	field._show_page(p)
	var box_of := PortQuestion.ask("", ["Use", "Discard"], 0, "use")
	p.over(box_of)
	p._do(box_of, false, BOOK, 1, -1)
	tell("one piece: how many?", [box_of.above is PortHowMany, had], [true, 1])
	box_of.above.act("no")
	await process_frame
	tell("left: he is at the box again, and it stays", [p.above == box_of, box_of.above == null, s.things[1].get(BOOK, 0)], [true, true, had])
	box_of.close(null)
	await process_frame
	p.close(null)
	await process_frame


## The cards stand after nine rounds (movement 100 hex; fe takes thirty).
func _whom_cards() -> void:
	var p := PortWhomPage.open(field, HERB)
	field._show_page(p)
	var look := p.picture as PortLookWhom
	if look:
		var card: PortFlat.Thing = look.cards[1]         # the first one is lit
		var rounds := 0
		while card.runs and rounds < 60:
			look.step()
			rounds += 1
		tell("rounds until a card stands", rounds, 9)
	p.close(false)
	await process_frame


## How saving and loading went, in a folder of its own: noise 4 when it worked, 3 when it failed (SavePage_SaveFile, SavePage_LoadFile).
func _save_noises() -> void:
	var before := PortSave.folder
	var own := "user://noise_check"
	var sound := field.people.sound
	sound.noting = true
	PortSave.folder = own
	var got := []
	for how in ["saved", "no folder to write to", "loaded", "damaged"]:
		if how == "no folder to write to":
			PortSave.folder = PortSave.path_of(3)        # a file stands there
		if how == "loaded":
			PortSave.folder = own
		var p := PortSavePage.to_load(field.data) if how in ["loaded", "damaged"] else PortSavePage.to_save(field)
		field._show_page(p)
		await process_frame
		if how == "damaged":
			var f := FileAccess.open(PortSave.path_of(3), FileAccess.WRITE)
			f.store_string("{")
			f.close()
		sound.notes.clear()
		if p.field:
			p._save(3)
		else:
			p._load(3)
		got.append([how, sound.notes.map(func(n: Array) -> int: return n[1]), p.above != null or p.told != ""])
		if field.page:
			p.close(null)
		await process_frame
	tell("how it went: noise, a message", got, [["saved", [4], true], ["no folder to write to", [3], true], ["loaded", [4], true], ["damaged", [3], true]])
	sound.noting = false
	PortSave.folder = own
	DirAccess.remove_absolute(PortSave.path_of(3))
	DirAccess.remove_absolute(own)
	PortSave.folder = before


## The page for this thing.
func _whom_page(n: int) -> PortWhomPage:
	var p := PortWhomPage.open(field, n)
	field._show_page(p)
	await process_frame
	return p


## Numbers of the noises these presses make.
func _heard(p: PortPage, what: String) -> Array:
	field.people.sound.notes.clear()
	await _press(p, what)
	return field.people.sound.notes.map(func(n: Array) -> int: return n[1])


## Status: its boxes, whose page, an ailment, two ornaments (MenuStatus_FillMenu, MenuStatus_Pressed, MenuStatusWorn_Load).
func _status(s: PortState, data: String) -> void:
	var p := PortStatusPage.open(field)
	field._show_page(p)
	await process_frame
	await _shot("status")
	await _press(p, "up")
	tell("the hand begins at the name, and up leads round to the last line", [p._what[0], p._worn.at], [[PortStatusPage.NAME, 0], p._what.size() - 1])
	await _press(p, "down,down,down,down,left")
	tell("left of the things is the name", p._worn.at, 0)
	await _press(p, "right")
	tell("right back to the line", p._what[p._worn.at], [PortStatusPage.THING, 2])
	await _press(p, "down,down,down,left")
	tell("left of the attacks is the skill", p._what[p._worn.at], [PortStatusPage.SKILL, 0])
	await _press(p, "R1")
	tell("R1: the next one", p._who(), 2)
	await _shot("status_ill")
	if p.picture:
		var look := p.picture as PortLookStatus
		tell("name and picture of his ailment", [look.values.part(5).text, look.values.part(4).cut], ["Poison", Vector2(96, 50)])
	await _press(p, "L1,no")
	for n: int in s.worn_by(1):
		if int(PortBag.thing(data, n).kind) == 3:
			PortBag.put_on(s, 1, n, -1)
	for n: int in [578, 580, 582]:
		PortBag.add(s, data, 1, n, 1)
	PortBag.put_on(s, 1, 578, 1)
	PortBag.put_on(s, 1, 580, 1)
	field.people.days.change(1, 578, 582)
	p = PortStatusPage.open(field)
	field._show_page(p)
	await process_frame
	tell("a new ornament keeps the line it was chosen for", p._lines().slice(3), [582, 580])
	await _press(p, "no")


## What is told about each spell and each attack of a companion stands on the note: no more than four lines, none too wide.
func _notes(data: String) -> void:
	var p := PortCompanionPage.open(field, 2, "circle")
	field._show_page(p)
	await process_frame
	var look := p.picture as PortLookCompanion
	if look:
		var on := look.note.part(3)
		var bad := []
		for all: Array in PortSpellList.ROWS:
			for s: Dictionary in PortSpellList.of(int(all[0])):
				var text := look.fitting(on, "Learned at level %d.\n%s" % [s.level, PortCompanion.about(s)])
				if text.split("\n").size() > 4 or look.wide(text.split("\n")[1], on.scale.x) > look.NOTE_WIDE:
					bad.append(text)
		tell("spells whose words run out of the note", bad, [])
		var broke := []                                  # words of the disc that would be broken anew
		for who in range(2, PortRecords.PEOPLE):
			for n in 12:
				var said: String = PortCompanion.words(data, who, n)[1]
				if said and look.fitting(on, said) != said and not said in broke:
					broke.append(said)
		tell("the disc's own words are left as they are", broke, [])
	await _press(p, "no")


## A companion with two weapons has a line for each; with two ornaments there is no line left for the second weapon (MenuStatusWorn_Load).
func _second_weapon(s: PortState, data: String) -> void:
	var things := func(kind: int) -> Array: return range(1, 900).filter(func(n: int) -> bool: return int(PortBag.thing(data, n).get("kind", 0)) == kind)
	var weapons: Array = things.call(1)
	var armour: int = things.call(2)[0]
	var ornaments: Array = things.call(3)
	var before := s.worn
	var bags := s.things
	s.worn = before.duplicate()
	s.things = bags.duplicate()
	var extras := PortExtras.pages
	PortExtras.pages = false
	var out := []
	for on: Array in [[weapons[0], armour, ornaments[0]], [weapons[0], weapons[1], armour, ornaments[0]], [weapons[0], weapons[1], armour, ornaments[0], ornaments[1]]]:
		s.worn[2] = {}
		for n: int in on:
			s.worn[2][n] = 1
		var p := PortStatusPage.open(field, 1)
		root.add_child(p)
		out.append(p._what.filter(func(w: Array) -> bool: return w[0] == PortStatusPage.THING).map(func(w: Array) -> int: return on.find(p._lines()[w[1]])))
		p.free()
	PortExtras.pages = true                              # the empty line for another ornament goes before the second weapon, but only when there is another one
	var second := []
	for spare: int in [0, ornaments[1]]:
		s.worn[2] = {weapons[0]: 1, weapons[1]: 1, armour: 1, ornaments[0]: 1}
		s.things[2] = s.worn[2].duplicate()
		s.things[1] = {spare: 1} if spare else {}
		var p := PortStatusPage.open(field, 1)
		root.add_child(p)
		second.append([PortStatusPage.THING, PortStatusPage.SECOND] in p._what)
		p.free()
	s.things = bags
	tell("second weapon seen: without another ornament in the bag, with one", second, [true, false])
	s.worn = before
	PortExtras.pages = extras
	tell("things of a companion with one weapon, two, two and two ornaments", out, [[0, 1, 2], [0, 1, 2, 3], [0, 2, 3, 4]])


## A guest is the fifth: the pages show four, and a thing for all helps these (PauseMenu_Begin, MenuItemWhom_Apply).
func _five_in_the_party(s: PortState) -> void:
	var before := s.party.duplicate()
	s.party = [[1, 0], [2, 0], [8, 0], [47, 0], [20, 0]]
	var whom := PortWhomPage.open(field, HERB)
	var status := PortStatusPage.open(field)
	tell("shown of five: for whom, status", [whom.party, status.party], [[1, 2, 8, 47], [1, 2, 8, 47]])
	whom.free()
	status.free()
	s.party = before


## Nothing is missing at the highest level (Status_ExpToNext); the steps of the forge of those who lie half between two.
func _numbers(s: PortState, data: String) -> void:
	var v := PortMenu.values_of(s, data, 2)
	var level := int(v.record["level"])
	v.record["level"] = PortRecords.MOST_LEVEL
	var none := PortMenu.to_next(v, 2)
	v.record["level"] = level
	tell("experience missing at level 99, below it", [none, PortMenu.to_next(v, 2) > 0], [0, true])
	tell("steps of the forge", [18, 112, 152, 207, 281].map(func(who: int) -> int: return PortForge.most(data, who)), [2, 8, 8, 2, 6])


## The book of friends (FriendBook_Collect, FriendBook_Sort, FriendBook_NoLongerNew).
func _friends(s: PortState, data: String) -> void:
	for who: int in [301, 93, 95]:
		PortRecords.set_value(s, data, who, 0x48, 1)
	var p := PortFriendsPage.open(field)
	field._show_page(p)
	await process_frame
	await _press(p, "R1")
	tell("the first by name", PortMenu.name_of(data, p._all[0]), "Achilles")
	await _press(p, "R1")
	tell("by group, each at his place in it", p._all.slice(0, 7), [1, 2, 3, 301, 93, 95, 94])
	await _shot("friends")
	p.list.at = 3
	p.list.draw_up()
	await _press(p, "yes")
	await _shot("friend")
	if p.picture:
		tell("new, and gone from the page of him", [p.opened, p.is_new(301)], [true, true])
		await _card_stands(p)
		await _press(p, "down")
		tell("no longer new; the next one", [p.is_new(301), p._all[p.list.at]], [false, 93])
		await _press(p, "no")
		await _shot("friends2")
	await _press(p, "no")


## Until the card and the large picture of the open friend stand: no button for the next one counts before (FriendCard_ReadPad).
func _card_stands(p: PortFriendsPage) -> void:
	for i in 100:
		if p.picture:
			p.picture._process(1 / 60.0)
	await process_frame


## Everybody a friend: a line more at the top, which no number counts, and its picture (FriendBook_Collect, FriendBook_ShowPicture).
func _extra_line(s: PortState, data: String) -> void:
	for who in range(1, PortRecords.PEOPLE):
		if PortRecords.value(s, data, who, 0x14):
			PortRecords.set_value(s, data, who, 0x48, 2)
	s.set_flag(PortFriendsPage.SEEN_ALL, 0, 0)
	var p := PortFriendsPage.open(field)
	field._show_page(p)
	await process_frame
	tell("a line for the picture, new", [p.list.texts[0][0], p._all[0], p.is_new(0), p.list.texts.size() - p.people, p.friends == p.people], ["Extra", 0, true, 1, true])
	await _shot("extra", 60)
	await _press(p, "yes")
	var shown := p.above as PortFriendsPicture
	var rounds := []
	shown.stage = 0
	shown.dark = 0
	for stage in [1, 2]:
		var n := 0
		while shown.stage < stage and n < 100:
			shown._process(1 / 60.0)
			n += 1
		rounds.append(n)
	tell("dark in 20 rounds, the picture in 15", rounds, [20, 15])
	await _shot("extra2", 5)
	await _press(p, "yes")
	for i in 40:
		if is_instance_valid(shown):
			shown._process(1 / 60.0)
	await process_frame
	tell("back, and no longer new", [p.above == null, p.is_new(0)], [true, false])
	await _press(p, "down,yes")
	tell("the first friend has number 1", p.number(), 1)
	await _card_stands(p)
	await _press(p, "up")
	tell("the friend before him is the last, not the picture", [p.number(), p._all[p.list.at] != 0], [p.people, true])
	await _press(p, "no,no")
	PortRecords.set_value(s, data, 2, 0x48, 0)
	p = PortFriendsPage.open(field)
	field._show_page(p)
	await process_frame
	tell("one missing: no such line", p._all[0] != 0, true)
	await _press(p, "no")


## "End" after a choice with five attacks or without points left (MenuMovesList_Pressed).
func _combo(s: PortState, data: String) -> void:
	var p := PortComboPage.open(field)
	if not p._weapon:
		p.free()
		return
	field._show_page(p)
	await process_frame
	await _press(p, "yes")
	tell("one attack: the cursor stays", p.list.at, 0)
	while PortCombo.sum(data, p._sort, p._taken) < PortCombo.room(p._weapon) and p._taken.size() < PortCombo.MOST:
		p._taken.append(0)
	p._fill()
	tell("no points left with %d attacks: at \"End\"" % p._taken.size(), p.list.at, PortComboPage.END)
	p.list.at = 0
	p.list.draw_up()
	await _press(p, "yes")
	tell("one more tried without points: at \"End\" again, nothing taken", [p.list.at, PortCombo.sum(data, p._sort, p._taken) <= PortCombo.room(p._weapon)], [PortComboPage.END, true])
	p._taken = [0, 0, 0, 0, 0]
	p._fill()
	tell("five: at \"End\"", p.list.at, PortComboPage.END)
	p._taken = [0, 0, 0, 0, 0, 0]
	p.list.at = 1
	p.list.draw_up()
	await _press(p, "no")
	tell("one taken back, still five there: the cursor stays", [p._taken.size(), p.list.at], [5, 1])
	await _press(p, "no,no,no,no,no,no")


## A thing for the whole party: one line, and every card stands out.
func _for_all(s: PortState, data: String) -> void:
	var n := range(1, 1200).filter(func(k: int) -> bool: return PortBag.thing(data, k) and int(PortBag.thing(data, k).get("kind", -1)) != PortUse.BOOK and PortUse._whom(PortBag.thing(data, k)) == 4)
	tell("there are things for the whole party", n.is_empty(), false)
	if not n:
		return
	PortBag.add(s, data, 1, n[0], 1)
	PortRecords.of(s, data, 2)["hp"] = 5
	var p := PortWhomPage.open(field, n[0])
	field._show_page(p)
	await _shot("for_all")
	await _press(p, "down")
	var look := p.picture as PortLookWhom
	tell("%s: one line, the hand stays, cards that stand out" % PortBag.thing(data, n[0]).name, [p.list.texts.size(), p.list.at, look.cards.filter(func(t: PortFlat.Thing) -> bool: return t.get_meta("run", 0) == 0x104).size() if look else 0], [1, 0, p.party.size() if look else 0])
	await _press(p, "no")
	for i in 60:
		await process_frame


## The book of lessons goes round at both ends with a fresh press, and stops when the direction is held.
func _lessons() -> void:
	var p := PortLessonsPage.open(field)
	field._show_page(p)
	await process_frame
	p.list.at = 0
	await _press(p, "up")
	tell("lesson 1 on the plain page", (p.list.texts[0][0] as String).left(2), "01")
	if p.picture:
		p.list.at = 0
		p.list.draw_up()
		p.picture.paint()
		tell("and on that of the game", [(p.picture as PortLookLessons)._book.part(PortLookLessons.NUMBERS).text, (p.picture as PortLookLessons)._book.part(PortLookLessons.NUMBERS + 9).text], ["01", "10"])
		p.list.at = PortLessonsPage.MANY - 1
		p.list.draw_up()
	tell("lessons: up from the first", p.list.at, PortLessonsPage.MANY - 1)
	p.again = true
	p.act("down")
	tell("held down at the last", p.list.at, PortLessonsPage.MANY - 1)
	p.again = false
	await _press(p, "down")
	tell("a fresh press goes on to the first", p.list.at, 0)
	await _press(p, "no")
	for i in 60:
		await process_frame
