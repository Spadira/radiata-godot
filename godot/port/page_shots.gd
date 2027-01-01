extends SceneTree
## A picture of every page and window as full as it can get:  -s port/page_shots.gd -- FOLDER [ONLY,ONLY..]
## Needs a window; its size is the size of the pictures (--resolution). The bag, the party and the lists are full, names are the longest there are, numbers the highest.
## Beside each picture it says what it can measure: text beyond the edge of the screen, text over other text, and lines without a place for the hand (WRONG). ONLY: beginnings of names, else all.
## With MOMENTS=1 in the environment the first pictures of each page that opens are kept too, NAME.0.png to NAME.5.png, to see whether something flashes.

const PARTY := 3                    # companions
const EDGE := 2.0                   # dots a text may stand beyond the edge: the empty border of its letters
const BORDER := 22.0                # of a paper: its torn edge
const SWAP := 400.0                # so far to the side the found things and the bag stand in the original itself, in 4:3 beyond the screen (GotSwap_LightNew)
const OVER := Vector2(5, 7)         # so far two texts may reach into each other, for the same reason

var wrong := 0                      # what was measured
var folder := ""                    # where the pictures go
var only: PackedStringArray = []    # beginnings of the names that are wanted, empty = all
var data := ""                      # folder of the converted data
var field: PortField                # the game that runs


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## So many pictures.
func _wait(n: int) -> void:
	for i in n:
		await process_frame


## The page that lies on top.
func _top() -> PortPage:
	var p := field.page
	while p and p.above:
		p = p.above
	return p


## Is this picture wanted?
func _wanted(name_of: String) -> bool:
	return only.is_empty() or Array(only).any(func(o: String) -> bool: return name_of.begins_with(o))


## What the page on top shows now, as a picture and measured. moments: it has just been opened.
func _snap(name_of: String, moments := false) -> void:
	if not _wanted(name_of):
		await _wait(2)
		return
	if moments and OS.has_environment("MOMENTS"):
		for i in 6:
			await _keep("%s.%d" % [name_of, i])
	await create_timer(1.2).timeout                      # everything has slid in
	var p := _top()
	if not p:
		_bad(name_of, "no page")
		return
	if p is PortPause:                                   # only its word
		pass
	elif not p.picture:
		_bad(name_of, "it has no picture of the game")
	else:
		_measure(name_of, p)
	await _keep(name_of)


## The screen as it is, into the folder.
func _keep(name_of: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(name_of + ".png"))


## One thing that is not as it should be.
func _bad(name_of: String, what: String) -> void:
	wrong += 1
	print("WRONG  %s: %s" % [name_of, what])


## Where the letters of a piece stand, in dots from the middle of the picture.
func _letters(look: PortLook, t: PortFlat.Thing, q: PortFlat.Piece) -> Rect2:
	var all := Rect2()
	var at := q.at + t.at + t.place + Vector2(look.outwards(t.side), 0)
	for l: Array in look.laid(q, q.text):
		var one := Rect2(at + l[1], Vector2(6, 14))      # at least so large; the exact size of a letter does not matter here
		all = one if not all.size else all.merge(one)
	return all


## Papers that nothing shines through: [where, order] each.
func _papers(look: PortLook) -> Array:
	var out := []
	for t: PortFlat.Thing in look.things:
		for q in t.pieces if t.pieces_shown else []:
			if q.bits & PortFlat.HIDDEN or q.text or q.number or q.turn or q.colours.any(func(c: Color) -> bool: return c.a < 0.9):
				continue
			var big := q.size * q.scale.abs()
			out.append([Rect2(q.at + t.at + t.place + Vector2(look.outwards(t.side), 0) - q.middle * q.scale.abs(), big), q.order])
	return out


## Measures the page: lines without a place for the hand, texts beyond the screen and over each other.
func _measure(name_of: String, p: PortPage) -> void:
	var look := p.picture
	if p.list and p.get("opened") != true and not p.get("told"):      # a message of the saved games stands without a hand
		for i in range(p.list.first, mini(p.list.first + p.list.shown, p.list.texts.size())):
			if not look.spots.has(i):
				_bad(name_of, "line %d has no place for the hand" % i)
	var half := look.size / look.unit() / 2
	var seen := []                                       # [text, its letters, order]
	var papers := _papers(look)
	for t: PortFlat.Thing in look.things:
		if not t.pieces_shown or t.leaves:
			continue
		for q in t.pieces:
			if not q.text.strip_edges() or q.colours[0].a < 0.05:      # the word of an entry of the menu is clear until the hand is there
				continue
			var r := _letters(look, t, q)
			if not r.size:
				continue
			var wide := half.x if not p is PortSwapPage else maxf(half.x, SWAP)
			if r.position.x < -wide - EDGE or r.end.x > wide + EDGE or r.position.y < -half.y - EDGE or r.end.y > half.y + EDGE:
				_bad(name_of, "'%s' leaves the screen: %s, half of it is %s" % [q.text.replace("\n", "/").left(50), r, half])
			for other: Array in seen:
				var both: Rect2 = (other[1] as Rect2).intersection(r)
				var behind := maxi(other[2], q.order)        # a paper between the two hides this one
				var before := mini(other[2], q.order)
				if papers.any(func(x: Array) -> bool: return x[1] < behind and x[1] >= before and (x[0] as Rect2).encloses(both)):
					continue
				if both.size.x > OVER.x and both.size.y > OVER.y:
					_bad(name_of, "'%s' lies over '%s' by %s" % [q.text.replace("\n", "/").left(40), other[0].replace("\n", "/").left(40), both.size.round()])
			seen.append([q.text, r, q.order])



## What is told about a line: all its letters on their paper and on the screen, and above the lines of the settings none of it. what: which line, with which value.
func _told_fits(name_of: String, what: String, look: PortLookLines) -> void:
	var t := look._rows if look._told else look._note
	if not t or not t.pieces_shown:
		return
	var q := look._told if look._told else t.part(3)
	var from := t.at + t.place + Vector2(look.outwards(t.side), 0)
	var paper := t.part(1)
	var sheet := Rect2(from + paper.at - paper.middle * paper.scale.abs(), paper.size * paper.scale.abs())
	var half := look.size / look.unit() / 2
	var room := sheet.grow(-BORDER).intersection(Rect2(-half, half * 2))
	var all := Rect2()
	var lines := q.text.split("\n")
	for i in lines.size():
		var one := Rect2(from + q.at + Vector2(0, i * q.gap + PortLetters.LOW * q.scale.y), Vector2(look.wide(lines[i], q.scale.x), (PortLetters.CELL - 2 * PortLetters.LOW) * q.scale.y))
		all = all.merge(one) if i else one
	if q.text.strip_edges() and not room.encloses(all):
		_bad(name_of, "%s: '%s' is not on its paper: %s in %s" % [what, q.text.replace("\n", "/"), all, room])
	if look._told and all.position.y < from.y + t.part(4 + look.page.list.shown).at.y + (PortLetters.CELL - PortLetters.LOW) * 1.2:
		_bad(name_of, "%s: the text begins on the last line of the list" % what)


## Every line of the settings with each of its values, and what is told when they cannot be saved, for the longest reasons.
func _all_told(p: PortSettings) -> void:
	var lines := PortSettings.lines()
	var n := 0
	for by_pad: bool in [false, true]:
		p._by_pad = by_pad
		for i in p.list.texts.size():
			p.list.at = i
			p.list.draw_up()
			var k: String = lines[i][0] if i < lines.size() else ""
			var was: Variant = PortSettings.now.get(k)
			for x: Variant in [was] if not k else [false, true] if was is bool else PortSettings.VALUES.get(k, [0, 10]):
				if k:
					PortSettings.now[k] = x              # only shown, neither in force nor kept
				p._fill()
				p._moved()
				p.picture.touched = true
				await _wait(3)
				_told_fits("settings", "%s, %s" % [p.list.texts[i][0], x], p.picture)
				n += 1
			if k:
				PortSettings.now[k] = was
	for why: String in [PortSave.UNSURE.trim_suffix("."), "The disk is full", error_string(ERR_FILE_CANT_WRITE), error_string(ERR_FILE_NO_PERMISSION), error_string(ERR_FILE_BAD_PATH)]:
		PortSettings._unsaved = why
		p._moved()
		p.picture.touched = true
		await _wait(3)
		_told_fits("settings", "not saved", p.picture)
		n += 1
		if why == PortSave.UNSURE.trim_suffix("."):
			await _keep("settings_unsaved")
	PortSettings._unsaved = ""
	p._by_pad = PortPad.by_pad
	p._fill()
	p._moved()
	print("settings: %d texts measured" % n)


## Presses by the names in page.gd, with a comma between them.
func _press(what: String) -> void:
	for one in what.split(",", false):
		if field.page:
			field.page.act(one)
		await _wait(4)


## Opens a page over the game, takes its picture, and leaves it open.
func _open(name_of: String, p: PortPage) -> void:
	_close()
	field._show_page(p)
	await _snap(name_of, true)


## No page any more.
func _close() -> void:
	if is_instance_valid(field.page):
		field.page.free()
	field.page = null


## The numbers from `from` below `to` with a text, the longest text first. text: number -> its text, "" = none.
func _longest(from: int, to: int, text: Callable) -> Array:
	var all := range(from, to).filter(func(n: int) -> bool: return text.call(n) != "")
	all.sort_custom(func(a: int, b: int) -> bool: return (text.call(a) as String).length() > (text.call(b) as String).length())
	return all


## Everything as full, long and high as the rules allow.
func _fill() -> void:
	var s := field.state
	var name_of := func(who: int) -> String: return PortMenu.name_of(data, who) if PortRecords.of(s, data, who) and PortRecords.value(s, data, who, 0x14) else ""
	var people := _longest(2, PortRecords.PEOPLE, name_of)
	s.party = people.slice(0, PARTY).map(func(who: int) -> Array: return [who, 0])
	print("party: %s" % [s.party.map(func(p: Array) -> String: return name_of.call(p[0]))])
	for who: int in people + [1]:
		var r := PortRecords.of(s, data, who)
		r["level"] = PortRecords.MOST_LEVEL
		r["experience"] = PortRecords.MOST_EXPERIENCE
		r["hp_limit"] = 9999
		for k: String in PortRecords.GROWS:
			r[k] = 9999 if k == "hp_most" else 999
		r["hp"] = PortRecords.most_hp(r)
		r["won_over"] = 1
		r["friend"] = 1
	PortRecords.of(s, data, 1)["money"] = 999999
	PortRecords.set_value(s, data, 1, 0x3f, PortVolty.FULL)
	var thing := func(n: int) -> String: return str(PortBag.thing(data, n).get("name", ""))
	var kinds := {}                                      # kind -> how many of it are in the bag
	for n: int in _longest(1, 1200, thing):
		var kind := int(PortBag.thing(data, n).get("kind", 0))
		if kinds.get(kind, 0) < (20 if not PortBag.important(data, n) else 10):
			kinds[kind] = kinds.get(kind, 0) + (1 if PortBag.add(s, data, 1, n, 1 if PortBag.single(data, n) else PortBag.PILE) else 0)
	print("bag: %d places, kinds %s" % [PortBag.places(s, data, 1), kinds])
	for n in [0x13f, 0x144]:                              # the pages of commands and links are there
		s.flags[n] = 1
	s.set_flag(0x1bb, 1, 0)                               # and so is its entry in the menu
	for n in range(1, 11):
		s.flags[PortLinks.KNOWN + n] = 1
	for n in range(1, 0x1f):
		s.flags[PortCommandsPage.KNOWN + n] = int((PortFightMenu.said_of(data, n)[0] + " ").unicode_at(0) < 0x250)      # some were given up; their Japanese names are left in the data
	for k in range(1, PortCombo.ABILITIES + 1):
		s.set_flag(PortRewards.ABILITIES + (k - 1) * 3, 2, 5)
	for n in range(1, PortJobPage.MOST + 1):
		if field.people._job_texts.has(str(n)) and not field.people._job_texts[str(n)][0].begins_with("Title "):      # those are jobs that were never written
			s.set_flag(PortJobPage.STATE + 2 * (n - 1), 1, 1 + n % 3)
	for kind in 4:
		for n in PortLessonsPage.MANY:
			s.set_flag(PortLessonsPage.FLAGS + 2 * (PortLessonsPage.APART * kind + n), 1, 3 if n < 9 else 2)


## Through all pages; ends the program itself.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	folder = args[0]
	only = args[1].split(",") if args.size() > 1 else PackedStringArray()
	DirAccess.make_dir_recursive_absolute(folder)
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortSettings.kept_in = "user://page_shots_settings.json"
	PortSave.folder = "user://page_shots"
	PortSave.cards = "user://no_card"
	await process_frame
	var mods := Mods.new(data.path_join("../mods"), false)
	field = PortField.new()
	root.add_child(field)
	field.set_meta("pages", true)
	if not field.start(data, mods, "a3", 1):
		OS.kill(OS.get_process_id())
	field.hand_out()
	for i in 200:
		await physics_frame
		if i > 20 and field.people.dark <= 0:
			break
	field.set_physics_process(false)
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	field.state.vars[PortMap.HERE] = 2005
	_fill()
	for n in range(1, 13):                               # some places are taken
		PortSave.write(n, PortSave.take(field))
	var hand := OS.get_environment("HAND")               # which signs and names: xbox, dualsense, any other controller; without it the keyboard
	if hand:
		PortPad.by_pad = true
		PortControls.named = hand
	await _menu()
	await _windows()
	await _notes()
	await _title(mods)
	print("page_shots: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## The menu and all that is reached from it.
func _menu() -> void:
	var menu := PortMenu.open(field)
	await _open("menu", menu)
	await _press("yes")
	await _snap("menu_cards")
	await _press("yes")
	await _snap("status", true)
	var status := _top() as PortStatusPage
	for i in status._what.size():
		status._worn.at = i
		status._worn.draw_up()
		status._moved()
		await _snap("status_line%d" % i)
		if status._what[i][0] == PortStatusPage.THING and i < 5:
			await _press("yes")
			await _snap("status_worn%d" % i)
			await _press("no")
			await _snap("status_back%d" % i)
	_close()
	for who: int in [field.state.party[0][0]]:
		await _open("status_companion", PortStatusPage.open(field, 1))
		var other := _top() as PortStatusPage
		for i in other._what.size():
			if other._what[i][0] == PortStatusPage.THING:
				other._worn.at = i
				other._worn.draw_up()
				other._moved()
				await _press("yes")
				await _snap("status_companion_worn")
				await _press("R1")
				await _snap("status_next")
				break
	var items := PortItemsPage.open(field)
	await _open("items", items)
	for i in 5:
		if i < 4:
			items.show_tab(i)
		else:
			await _press("R1")
		await _snap("items_tab%d" % i)
	items.show_tab(0)
	await _press("left")
	await _snap("items_signs")
	await _press("right,yes")
	await _snap("items_ask", true)
	await _press("down,yes")
	await _snap("items_many", true)
	await _press("up,yes")
	await _snap("items_sure")
	await _press("no,no,no")
	await _open("items_big", PortItemsPage.open(field))
	await _press("square")
	await _snap("big", true)
	for n: int in [823, 843, 773]:                       # heals, raises, teaches
		await _open("whom_%d" % n, PortWhomPage.open(field, n))
		await _press("yes")
		await _snap("whom_%d_ask" % n)
	await _open("whom_note", PortWhomPage.open(field, 773))
	var refused := _top()
	refused.list.at = maxi(range(refused.list.texts.size()).find_custom(func(i: int) -> bool: return not refused.list.texts[i][2]), 0)
	refused.list.draw_up()
	await _press("yes")
	await _snap("whom_note_told", true)
	await _open("ability", PortAbilityPage.open(field))
	await _press("up")
	await _snap("ability_last")
	await _open("ability_companion", PortAbilityPage.open(field, field.state.party[0][0]))
	await _open("combo", PortComboPage.open(field))
	await _press("yes")
	await _snap("combo_choice")
	for which: String in ["circle", "select"]:
		await _open("companion_%s" % which, PortCompanionPage.open(field, 2, which))
		await _press("yes")
		await _snap("companion_%s_choice" % which)
	var mage := PortRecords.of(field.state, data, field.state.party[0][0])      # one who still has spells to learn
	mage["level"] = 20
	for which: String in ["circle", "select"]:
		var p := PortCompanionPage.open(field, field.state.party[0][0], which)
		await _open("companion_mage_%s" % which, p)
		for i in p.list.texts.size() - 1:
			await _press("down")
			await _snap("companion_mage_%s_%d" % [which, i + 1])
	mage["level"] = PortRecords.MOST_LEVEL
	await _open("commands", PortCommandsPage.open(field))
	await _press("square")
	await _snap("commands_big")
	await _open("commands_all", PortCommandsPage.open(field, true))
	await _open("volty", PortVoltyPage.open(field, 1))
	await _open("volty_companion", PortVoltyPage.open(field, 2))
	await _open("links", PortLinksPage.open(field))
	await _press("yes")
	await _snap("links_list")
	await _press("square")
	await _snap("links_big")
	await _press("no,down,yes")
	await _snap("links_places")
	await _press("no,no")
	await _snap("links_back")
	await _open("friends", PortFriendsPage.open(field))
	await _press("R1")
	await _snap("friends_group")
	var book := _top()
	book.list.at = maxi(range(book.list.texts.size()).find_custom(func(i: int) -> bool: return book.list.texts[i][2]), 0)
	book.list.draw_up()
	await _press("yes")
	await _snap("friends_one", true)
	var small := PortFriendsPicture.new()
	_close()
	field._show_page(small)
	await create_timer(1.0).timeout
	await _snap("friends_picture")
	await _open("settings", PortSettings.new())
	if _wanted("settings") and field.page.picture:
		await _all_told(field.page)
		for k: String in ["output", "away", "speech"]:      # the longest of the original's texts, the longest of ours, and one of two lines
			field.page.list.at = PortSettings.lines().map(func(l: Array) -> String: return l[0]).find(k)
			field.page.list.draw_up()
			field.page._moved()
			await _snap("settings_" + k)
		field.page.list.at = 0
		field.page.list.draw_up()
	await _press("up")
	await _snap("settings_last")
	for by_pad: bool in [false, true]:                   # with the names of the keys and the longer ones of a controller
		PortPad.by_pad = by_pad
		var controls := PortControls.new()
		await _open("controls_%s" % ("pad" if by_pad else "keys"), controls)
		for i in PortControls.PARTS.size():
			if i:
				await _press("R1")
			for k in controls.list.texts.size():         # each line with what is told about it
				if _wanted("controls") and controls.picture:
					await _wait(20)
					_measure("controls, part %d, line %d" % [i, k], controls)
					_told_fits("controls", "part %d, line %d" % [i, k], controls.picture)
				await _press("down" if k < controls.list.texts.size() - 1 else "")
			await _snap("controls_%s_%d" % ["pad" if by_pad else "keys", i])
	PortPad.by_pad = PortControls.named != ""
	await _open("save", PortSavePage.to_save(field))
	await _press("yes")
	await _snap("save_ask", true)
	await _press("up,yes")
	await _snap("save_done")
	await _open("load", PortSavePage.to_load(data))
	await _press("yes")
	await _snap("load_ask")
	await _press("yes")
	await _snap("load_done")
	PortSave.write(PortSave.AUTO, PortSave.take(field))  # the autosave above, saved games of the original below
	PortSave.cards = OS.get_environment("CARDS") if OS.has_environment("CARDS") else PortSave.cards
	await _open("load_all", PortSavePage.to_load(data))
	field.page.list.at = 0
	field.page.list.draw_up()
	await _snap("load_all_first")
	await _press("up")
	await _snap("load_all_last")
	PortSave.cards = "user://no_card"
	await _open("menu_quit", PortMenu.open(field))
	(field.page as PortPage).list.at = (field.page as PortMenu)._entries.find("Quit")
	await _press("yes")
	await _snap("quit", true)


## The pages people and places open.
func _windows() -> void:
	var s := field.state
	for smith: int in PortForge.SMITHS:
		await _open("forge_%d" % smith, PortForgePage.at_smith(field, smith))
		await _press("yes")
		await _snap("forge_%d_ask" % smith)
	for shop: int in _shops():
		await _open("shop_buy_%d" % shop, PortShopPage.open(field, PortGoods.BUY, shop, 1))
		await _press("yes")
		await _snap("shop_buy_%d_many" % shop, true)
		await _press("up,yes")
		await _snap("shop_buy_%d_sure" % shop, true)
	await _open("shop_sell", PortShopPage.open(field, PortGoods.SELL, 1, 113))
	await _press("down,down,yes")
	await _snap("shop_sell_many")
	await _press("up,yes")
	await _snap("shop_sell_sure")
	await _open("box_phonograph", PortBoxPage.open(field, 6, PortGoods.PHONOGRAPH, 1))
	await _open("room", PortMakeRoomPage.open(field, 47))
	await _press("yes")
	await _snap("room_ask", true)
	await _open("exchange", PortExchangePage.open(field, [[823, 99], [578, 1], [893, 1]], null))
	await _press("down,yes")
	await _snap("exchange_own")
	await _press("no")
	await _snap("exchange_back")
	await _open("swap", PortSwapPage.with(field, [[823, 99], [578, 1], [893, 1]]))
	await _press("yes")
	await _snap("swap_own")
	await _press("no,no")
	await _snap("swap_must")
	await _open("swap_free", PortSwapPage.with(field, [[823, 99], [578, 1]]))
	await _press("no,no")
	await _snap("swap_end", true)
	await _open("party", PortPartyPage.open(field))
	await _press("up,yes")
	await _snap("party_friends")
	for i in PortPartyChoice.ORDERS:
		await _press("R1")
		await _snap("party_order%d" % i)
	await _press("no")
	await _snap("party_back")
	await _press("no")
	await _snap("party_ask", true)
	s.vars[PortJobPage.TAKEN] = 0
	await _open("jobs", PortJobPage.open(field))
	await _press("yes")
	await _snap("jobs_one", true)
	var texts := func(n: int) -> String: return "".join(PackedStringArray(field.people._job_texts.get(str(n), [""])))
	for n: int in _longest(1, PortJobPage.MOST + 1, texts).slice(0, 2):
		s.vars[PortJobPage.TAKEN] = n
		await _open("job_%d" % n, PortJobPage.open(field))
	s.vars[PortJobPage.TAKEN] = 0
	for kind in range(1, 5):
		var p := PortLessonsPage.open(field)
		p.kind = kind
		await _open("lessons_%d" % kind, p)
		await _press("page down")
		await _snap("lessons_%d_last" % kind)
	await _open("reels", PortReelsPage.open(field))
	for i in 100:                                        # all of the land is known
		s.flags[PortMap.REGION + i] = 1
		s.flags[PortMap.FOUND + i] = 1
	PortMap.there(data)
	for here: int in [8, 1005, 2005]:
		s.vars[PortMap.HERE] = here
		await _open("map_%d" % here, PortMap.of(field, 0 if here == 8 else -1))


## The two sellers with the most things and with the longest name of a thing.
func _shops() -> Array:
	var lines := {}
	for who: int in field.state.things:
		if who != 1 and who != PortGoods.PHONOGRAPH:
			lines[who] = PortGoods.lines(field.state, data, PortGoods.BUY, who, 1)
	var by := lines.keys()
	by.sort_custom(func(x: int, y: int) -> bool: return lines[x].size() > lines[y].size())
	var longest := func(who: int) -> int: return lines[who].reduce(func(m: int, l: Dictionary) -> int: return maxi(m, str(PortBag.thing(data, l.thing).get("name", "")).length()), 0)
	var two := [by[0]]
	by.sort_custom(func(x: int, y: int) -> bool: return longest.call(x) > longest.call(y))
	return two + [by[0] if by[0] != two[0] else by[1]]


## Every style of question and note, with the longest words they get.
func _notes() -> void:
	for style: String in PortLookAsk.STYLES:
		await _open("ask_%s" % style, PortQuestion.ask("Shall it be done\nlike this?", ["Yes", ["No", "", false]], 0, style, true))
	await _open("ask_three", PortQuestion.ask("Unsaved progress will be lost.", ["Back to the title", "Quit the game", "Cancel"], 2))
	await _open("ask_again", PortAgain.ask(data))
	await _open("note", PortNote.open(PortShopPage.told(data, 42, "Inventory is full")))
	await _open("pause", PortPause.new())
	_close()


## The title with its pages.
func _title(mods: Mods) -> void:
	field.queue_free()
	await _wait(3)
	var game := field
	var t := PortTitle.open(root, data, mods)
	field = PortField.new()                              # only to hold the page that listens
	field.page = t
	if _wanted("title"):
		await create_timer(1.0).timeout
		t.act("yes")
		await create_timer(12.0).timeout
		await _keep("title")
	field.page = null
	field.free()
	field = game if is_instance_valid(game) else null
