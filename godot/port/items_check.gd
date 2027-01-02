extends SceneTree
## Shops, things and the leader's pages without pictures:  -s port/items_check.gd -- FILE [FOLDER for pictures]
## FILE: shop pages out of saved moments of the original (no part of the repository): lines, prices, how many can be bought, and everybody's bonus.
## Then: buying, selling, wearing two equal things, using, combo, ability, links, saving and loading.

var failed := 0  # how many tests failed
var data := ""  # folder of the converted data
var pictures := ""  # folder for them, "" = none
var pictured := 0  # number of the next


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## Presses these one after the other, with a comma between them.
func _press(page: PortPage, what: String) -> void:
	for one in what.split(","):
		page.act(one)
		await process_frame
		await _stands(page)


## One numbered picture, if a folder was named.
func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	if pictures:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(pictures.path_join("%02d_%s.png" % [pictured, name]))
	pictured += 1


## The state of a game out of a saved moment: clock, books, people.
func _state(m: Dictionary) -> PortState:
	var s := PortState.new()
	s.clock = int(m.clock)
	s.leads = int(m.leads)
	for n: float in m.books:
		s.flags[PortGoods.LEARNED + int(n)] = 1
	for p: Dictionary in m.people:
		_person(s, p)
	return s


## Puts somebody's things and record into it. Bits of a thing: 1 worn, 2 and 4 may be left behind.
func _person(s: PortState, p: Dictionary) -> void:
	var who := int(p.who)
	s.things[who] = {}
	for t: Array in p.things:
		var n := int(t[0])
		s.things[who][n] = s.things[who].get(n, 0) + int(t[1])
		if int(t[2]) & 1:
			PortBag.put_on(s, who, n, 1)
		if int(t[2]) & 6:
			s.marks.get_or_add(who, {})[n] = true
	var r := PortRecords.of(s, data, who)
	for k: String in p:
		if p[k] is float and k != "who":
			r[k] = int(p[k])


## Shops and bonus beside those of the original.
func _original(m: Dictionary) -> void:
	var good := 0
	var all := 0
	for page: Dictionary in m.shops:
		var s := _state(page)
		var ours := PortGoods.lines(s, data, int(page.kind), int(page.seller), int(page.buyer))
		var theirs: Array = page.lines
		all += maxi(theirs.size(), ours.size())
		for i in maxi(ours.size(), theirs.size()):
			var a: Array = [ours[i].thing, ours[i].price, ours[i].many, ours[i].own, ours[i].known] if i < ours.size() else []
			var b: Array = [int(theirs[i][0]), int(theirs[i][3]), int(theirs[i][4]), int(theirs[i][5]), theirs[i][7] != 0] if i < theirs.size() else []
			good += int(a == b)
			if a != b:
				print("   %s: here %s, there %s" % [page.file, a, b])
	_say(good == all and all > 0, "shops of the original: %d of %d lines the same (thing, price, how many, own, known)" % [good, all])
	good = 0
	all = 0
	for p: Dictionary in m.people:
		var s := PortState.new()
		s.clock = int(p.clock)
		s.party.assign(p.party.map(func(n: float) -> Array: return [int(n), false]))
		_person(s, p)
		PortBonus.renew(s, data, int(p.who))
		var r: Dictionary = s.records[int(p.who)]
		var same: bool = ["atk_bonus", "def_bonus", "eva_bonus", "luk_bonus", "hp_bonus", "hp"].all(func(k: String) -> bool: return int(p[k]) == int(r[k]))
		all += 1
		good += int(same)
		if not same:
			print("   %s person %d: here %s, there %s" % [p.file, p.who, ["atk", "def", "eva", "luk", "hp"].map(func(k: String) -> int: return r[k + "_bonus"]), ["atk", "def", "eva", "luk", "hp"].map(func(k: String) -> int: return int(p[k + "_bonus"]))])
	_say(good == all and all > 0, "of these %d with a bonus" % m.people.filter(func(p: Dictionary) -> bool: return ["atk", "def", "eva", "luk", "hp"].any(func(k: String) -> bool: return p[k + "_bonus"] != 0)).size())
	_say(good == all and all > 0, "bonus by things worn and ability: %d of %d people the same" % [good, all])


## A shop waits until the money has run to its new amount.
func _stands(page: Variant) -> void:
	while is_instance_valid(page) and page is PortShopPage and page.waits:
		await process_frame


## All tests, one after the other.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	if args and FileAccess.file_exists(args[0]):
		_original(JSON.parse_string(FileAccess.get_file_as_string(args[0])))
	pictures = args[1] if args.size() > 1 else ""
	PortSave.folder = "user://items_check"
	var field := PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.set_meta("pages", true)
	var s := field.state
	s.things.clear()
	s.worn.clear()
	s.marks.clear()
	s.records.clear()
	field.hand_out()
	_say(PortGoods.money(s, data, 1) == 100, "a new game: Jack has %d dagols" % PortGoods.money(s, data, 1))

	var shop := PortShopPage.open(field, PortGoods.BUY, 113, 1)
	field._show_page(shop)
	await process_frame
	_say(shop._lines.map(func(l: Dictionary) -> int: return l.thing) == s.things[113].keys(), "Robin sells what he carries: %s" % [shop._lines.map(func(l: Dictionary) -> int: return l.thing)])
	shop.list.at = s.things[113].keys().find(823)
	var had: int = s.things[1].get(823, 0)
	await _press(shop, "yes,up,yes")
	shop.act("yes")
	var look := shop.picture as PortLookShop
	if look:
		_say(shop.waits and look._shown > 0, "the money runs, the shop waits")
		shop.act("down")
		shop.act("no")
		_say(shop.waits and look._shown > 0 and not shop.is_queued_for_deletion() and s.things[113].keys()[shop.list.at] == 823, "and takes no other button")
		shop.act("yes")
		_say(look._shown == 0 and shop.above == null, "cross shows all of it")
	await _stands(shop)
	_say(PortGoods.money(s, data, 1) == 0 and s.things[1][823] == had + 2, "two herbs bought for all his money: %d dagols, %d herbs" % [PortGoods.money(s, data, 1), s.things[1].get(823, 0)])
	await _press(shop, "yes")
	_say(shop.above is PortNote and s.things[1][823] == had + 2, "without money it says so")
	await _press(shop, "no")
	_say(shop.above is PortNote, "only the button for yes takes the notice away")
	await _press(shop, "yes,no")
	await process_frame
	_say(field.page == null and field.people._windows.get(7, -1) != 0, "left")

	PortRecords.set_value(s, data, 1, 0x06, 100000)
	var smith := PortShopPage.open(field, PortGoods.BUY, 112, 1)
	field._show_page(smith)
	await process_frame
	var line: int = smith._lines.map(func(l: Dictionary) -> int: return l.thing).find(101)
	smith.list.at = line
	await _shot("shop")
	await _press(smith, "yes")
	await _shot("how_many")
	await _press(smith, "yes,yes")
	_say(smith.above is PortQuestion, "a sword was bought: equip?")
	await _press(smith, "yes")
	_say(101 in s.worn_by(1), "it is in his hand: %s" % [s.worn_by(1)])
	await _press(smith, "no")
	await process_frame

	var armour := PortShopPage.open(field, PortGoods.BUY, 112, 1)
	field._show_page(armour)
	await process_frame
	var bare := field.figure
	armour.list.at = armour._lines.map(func(l: Dictionary) -> int: return l.thing).find(319)
	await _press(armour, "yes,yes,yes,yes,no")
	for i in 5:
		await process_frame
	_say(field.people.led.clothes == 5 and field._dressed == "1083_2" and field.figure != bare and field.jack.moves.parent.size() == field.figure._parts.size() and field.jack.moves.has(PortJack.STAND), "Leather Armor put on: he looks different (%s)" % field._dressed)
	await _shot("armour")

	# a scene puts him into other clothes, over his armour, until it says "his own" or he goes through a door
	var order := func(outfit: int) -> void: field.people.command(0x20, 1, PackedInt64Array([1, 1, 0x100 | outfit]), PortScripts.open([0, 0, 0], 1, 0, 1))
	order.call(43)
	_say(field._dressed == "1083_21" and field.people.led.clothes == 5, "a scene's outfit: %s, his own stays 5" % field._dressed)
	order.call(1)
	_say(field._dressed == "1083", "a scene that wants his first clothes gets them over the armour")
	order.call(255)
	_say(field._dressed == "1083_2", "and his own again")

	# two equal ornaments
	PortBag.add(s, data, 1, 578, 2)
	for n: int in s.worn_by(1):
		if int(PortBag.thing(data, n).kind) == 3:
			PortBag.put_on(s, 1, n, -1)
	var status := PortStatusPage.open(field)
	field._show_page(status)
	await process_frame
	for i in 2:
		status._worn.at = status._what.find([PortStatusPage.THING, 3 + i])
		await _press(status, "yes")
		status._box.at = range(status._fits.size()).filter(func(k: int) -> bool: return status._fits[k] == 578 and status._box.texts[k][2])[0]
		status._moved()
		await _press(status, "yes")
	_say(s.wears(1, 578) == 2 and s.records[1]["atk_bonus"] == 4 + _own(s).atk, "two Power Bangles at once: attack + %d" % s.records[1]["atk_bonus"])
	await _shot("status")
	var before := PortSave.take(field)
	_say(PortSave.write(1, before) == "", "saved")
	var again := PortSave.go_on(root, PortSave.read(1), data, Mods.new(data.path_join("../mods"), false))
	_say(again != null and again.state.wears(1, 578) == 2 and again.state.worn == s.worn and again.state.things == s.things and again.state.records[1] == s.records[1] and again._dressed == field._dressed, "loaded: things, what is worn, Jack's record and his figure are the same")
	if again:
		again.free()
	await _press(status, "no")

	# selling: the worn piece not, the others one by one
	PortBag.add(s, data, 1, 578, 1)
	var sell := PortShopPage.open(field, PortGoods.SELL, 1, 113)
	field._show_page(sell)
	await process_frame
	var three: Array = sell._lines.filter(func(l: Dictionary) -> bool: return l.thing == 578)
	_say(three.size() == 3 and three.filter(func(l: Dictionary) -> bool: return l.worn).size() == 2, "three bangles stand in three lines, two of them worn")
	await _shot("sell")
	var purse := PortGoods.money(s, data, 1)
	sell.list.at = sell._lines.find(three[0])
	await _press(sell, "yes")
	_say(sell.above == null, "what is worn cannot be sold")
	sell.list.at = sell._lines.find(three[2])
	await _press(sell, "yes,yes,yes")
	_say(s.things[1][578] == 2 and s.wears(1, 578) == 2 and PortGoods.money(s, data, 1) == purse + PortGoods.gets(data, 578), "the third one is sold for %d" % PortGoods.gets(data, 578))
	await _press(sell, "no")

	# room
	PortBag.add(s, data, 1, 101, 200)
	_say(PortBag.places(s, data, 1) == 100 and PortGoods.refuses(s, data, 1, PortGoods.lines(s, data, PortGoods.BUY, 112, 1)[0]) == PortGoods.NO_ROOM, "with 100 places full nothing more: %d" % PortBag.places(s, data, 1))
	PortBag.add(s, data, 1, 101, -200)

	# using
	var r := PortRecords.of(s, data, 1)
	r["hp"] = 10
	var page := PortItemsPage.open(field)
	field._show_page(page)
	await process_frame
	if page.picture:                                     # what changes on a page comes in anew
		for n in 60:
			page.picture.step()
		var note: PortFlat.Piece = page.picture._note.part(3)
		var first := [note.text, note.fresh]
		await _press(page, "down")
		var second := [note.text, note.fresh]
		for n in ceili(1 / PortLook.FRESH_GROWS):
			page.picture.step()
		_say(first[1] == 1.0 and second[0] != first[0] and second[1] >= PortLook.FRESH_FROM and second[1] < 1 and note.fresh == 1.0, "another line: its words begin unseen and are full after 15 rounds: %.2f %.2f %.2f" % [first[1], second[1], note.fresh])
		await _press(page, "up")
	page.list.at = page._shown.map(func(e: Array) -> int: return e[0]).find(823)
	var herbs: int = s.things[1][823]
	await _press(page, "yes,yes")
	await _shot("whom")
	await _press(page, "yes,yes")
	var whom := page.above.above as PortWhomPage           # over the box "Use, Discard"
	_say(whom and whom.worked and not whom.written, "a herb: no note, the old values stay a moment")
	await _shot("works")
	for i in 60:
		await physics_frame
	_say(not page.above, "then the page closes by itself")
	_say(r["hp"] == mini(100, PortRecords.most_hp(r)) and s.things[1][823] == herbs - 1, "a herb: 10 HP -> %d, %d left" % [r["hp"], s.things[1].get(823, 0)])
	while field.page:
		await _press(field.page, "no")
	r["hp"] = PortRecords.most_hp(r)
	_say(not PortUse.helps(s, data, 1, 823), "with all HP a herb is of no use")
	r["ailment"] = 6
	_say(PortUse.helps(s, data, 1, 832) and not PortUse.helps(s, data, 1, 833), "poisoned: the cure drop helps, the needle does not")
	PortBag.add(s, data, 1, 832, 1)
	PortUse.use(s, data, [1], 832)
	_say(r["ailment"] == 0, "and he is well")
	var atk := int(r["atk"])
	PortBag.add(s, data, 1, 843, 1)
	PortBag.add(s, data, 1, 773, 1)
	PortUse.use(s, data, [1], 843)
	_say(r["atk"] == atk + 2 and not s.things[1].has(843), "a Strength Berry: attack %d -> %d" % [atk, r["atk"]])
	_say(PortUse.helps(s, data, 1, 773), "a book he does not know")
	PortUse.use(s, data, [1], 773)
	_say(s.flags[PortGoods.LEARNED + 5] == 1 and not PortUse.helps(s, data, 1, 773) and not s.things[1].has(773), "read once, the command is known and the book gone")
	_say(not PortUse.can(s, data, 866) and PortUse.can(s, data, 866, true) and PortUse.why_not(s, data, 866) == "Only in a fight", "the Flee Ball only works in a fight")

	# combo
	var t := PortCombo.weapon(s, data)
	var sort := PortCombo.sort_of(t)
	s.vars[PortCombo.PRACTICE + sort - 1] = 0
	_say(PortCombo.knows(s, data, sort, 1) and not PortCombo.knows(s, data, sort, 2), "without practice two attacks, for weapon %s with %d points" % [t.name, PortCombo.room(t)])
	s.vars[PortCombo.PRACTICE + sort - 1] = 75
	var combo := PortComboPage.open(field)
	field._show_page(combo)
	await process_frame
	combo.list.at = 2
	await _press(combo, "yes")
	await _shot("combo")
	combo.list.at = 0
	await _press(combo, "yes")
	combo.list.at = 10
	await _press(combo, "yes")
	_say(s.combo(sort).slice(0, 3) == [2, 0, -1], "attacks 3 and 1 make the combo: %s" % [s.combo(sort)])
	PortCombo.store(s, sort, [0, 4, 0])
	PortCombo.check(s, data)
	_say(s.combo(sort) == [0, 4, -1, -1, -1], "a weapon of %d points leaves %s" % [PortCombo.room(t), s.combo(sort)])

	# ability
	s.set_flag(PortCombo.LEVELS + 3 * 4, 2, 3)
	var most := PortRecords.most_hp(r)
	PortCombo.abilities(s, data)
	var old := int(r["ability"])
	PortCombo.choose(s, data, 5)
	_say(PortRecords.most_hp(r) == most + 100 and PortCombo.level(s, old) > 0, "Max HP Plus on level 3: %d -> %d" % [most, PortRecords.most_hp(r)])
	PortCombo.choose(s, data, old)
	_say(PortRecords.most_hp(r) == most, "and back")

	# MenuLinkList_Collect preserves empty slots but skips unknown and invalid links.
	var sparse := PortState.new()
	for i in 10:
		sparse.set_flag(PortLinksPage.LIST + 4 * i, 3, [1, 0, 15, 4, 5, 6, 7, 8, 9, 10][i])
		sparse.flags[PortLinksPage.KNOWN + i + 1] = 1
	_say(PortLinksPage.known(sparse, true) == [1, 0, 4, 5, 6, 7, 8, 9, 10], "empty link slot stays distinct from Remove")
	sparse.leads = 1
	sparse.party = [[1, false], [2, true], [3, false], [4, false], [5, false]]
	_say(not PortMakeRoomPage.can_leave(sparse, [5, false]) and not PortMakeRoomPage.can_leave(sparse, [2, false]) and PortMakeRoomPage.can_leave(sparse, [3, true]), "only current slots and their own stay flags count")
	# links
	s.flags[PortLinksPage.KNOWN + 5] = 1
	_say(PortLinksPage.known(s) == [5], "of the links only the one that is known: %s" % [PortLinksPage.known(s)])
	var links := PortLinksPage.open(field)
	field._show_page(links)
	await process_frame
	await _press(links, "up,yes")
	await _shot("links")
	await _press(links, "yes,yes")                       # the hand is at the first link; then the places, and "End" at once
	_say(PortLinksPage.on_button(s, 1) == 5, "link 5 lies on the button up")
	await _press(links, "no")
	var friends := PortFriendsPage.open(field)
	field._show_page(friends)
	await process_frame
	_say(friends._all.size() == 177, "%d people can become friends" % friends._all.size())
	await _shot("friends")
	await _press(friends, "right,no")
	var skills := PortAbilityPage.open(field)
	field._show_page(skills)
	await _shot("ability")
	await _press(skills, "no")
	var book: String = PortBag.more(data).books.keys()[0]
	var reader := PortReadPage.open(PortBag.thing(data, int(book)).name, PortBag.more(data).books[book])
	field._show_page(reader)
	await _shot("read")
	var more := reader.pages.size() > 1
	reader.set_process(false)
	reader.stage = 0                                     # as if it had just come
	reader.dark = 0.0
	var rounds := 0
	while reader.stage < 2 and rounds < 99:
		reader.act("R1")
		reader._process(1.0001 / 60)
		rounds += 1
	_say(rounds == 30 and reader.at == 0, "it takes %d rounds of darkness, and no button counts meanwhile" % rounds)
	_say(reader.stage == 2, "the page stands")
	await _shot("read_page")
	reader.act("L1")
	_say(reader.at == 0, "no page before the first")
	reader.act("R1")
	_say(reader.at == int(more), "R1 turns to the next page")
	await _shot("read_next")
	reader.act("L1")
	_say(reader.at == 0, "L1 turns back")
	reader.act("no")
	rounds = 0
	while not reader.is_queued_for_deletion() and rounds < 99:
		reader._process(1.0001 / 60)
		rounds += 1
	_say(rounds == (30 if reader.picture else 0), "circle: the reader is gone after %d rounds%s" % [rounds, "" if reader.picture else " (no painted page in the data: at once)"])
	await process_frame
	var shelf := PortBoxPage.open(field, 6, 260, 1)
	field._show_page(shelf)
	await _shot("phonograph")
	await _press(shelf, "no")

	# boxes and what is found
	PortBag.add(s, data, 1, 723, 1)
	var many: int = s.things.get(260, {}).get(723, 0)
	_say(PortGoods.box(s, data, 5, 1).size() == 1 and PortGoods.move_one(s, data, 1, 260, 723) and s.things[260][723] == many + 1 and not s.things[1].has(723), "a record goes into the phonograph")
	var sum := PortGoods.money(s, data, 1)
	field.people.command(0x1b, 1, PackedInt64Array([7 << 16 | 10, 1, 500]), PortScripts.open([0, 0, 0], 3, 0, 1))
	_say(PortGoods.money(s, data, 1) == sum + 500 and field.people._windows[10] == 1, "500 dagols found")
	field.people.command(0x1b, 1, PackedInt64Array([7 << 16 | 7, 34, 1]), PortScripts.open([0, 0, 0], 3, 0, 113))
	field.people.command(0x1b, 0, PackedInt64Array([11 << 16 | 7]), PortScripts.open([0, 0, 0], 3, 0, 113))
	await process_frame
	_say(field.page is PortShopPage and field.page.seller == 113 and field.people._windows[7] == 0, "a script opens the shop of 113 and waits")
	if field.page:
		await _press(field.page, "no")
	_say(field.people._windows[7] == 2, "left: the script goes on")
	print("%d WRONG" % failed)
	OS.kill(OS.get_process_id())


## What his ability alone adds.
func _own(s: PortState) -> Dictionary:
	var r: Dictionary = s.records[1]
	return PortBonus.sums(r, PortBonus.effects(data, [], int(r["ability"]), int(r["ability_level"])), s.clock)
