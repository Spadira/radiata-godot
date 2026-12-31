extends SceneTree
## No page may stay deaf:  --headless --path godot -s port/stuck_check.gd [-- presses for each page, number the chance begins with]
## Pages are pressed wildly, also with the mouse, which waits for nothing. When they are left alone for three seconds, hand and lists have to stand and every button has to count (Menu_Update 0031eca0).

const REST := 180                  # rounds a page is left alone; the longest movement of a list takes less than half of it
const PRESSES := ["up", "down", "left", "right", "yes", "yes", "no", "L1", "R1", "page up", "page down", "square", "select"]
const ASKED := ["up", "down", "left", "right", "yes", "no", "L1", "R1"]      # each has to count at the end

var wrong := 0                     # how many tests failed
var field: PortField               # whose pages they are


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	PortSettings.kept_in = "user://stuck_settings.json"
	PortSave.folder = "user://stuck_check"
	_go()


## One test.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## The pages that lie over one another, the topmost last.
func _pages() -> Array[PortPage]:
	var out: Array[PortPage] = []
	var p := field.page
	while p and is_instance_valid(p):
		out.append(p)
		p = p.above
	return out


## So many rounds of all their pictures; then what was closed is gone.
func _rounds(n: int) -> void:
	for i in n:
		for p in _pages():
			if p.picture and not p.is_queued_for_deletion():
				p.picture._process(1.0001 / 60)
	await process_frame


## The buttons the topmost page does not take, by its name; "" = it takes all.
func _deaf() -> String:
	var all := _pages()
	if not all or all[-1].is_queued_for_deletion() or all[-1]._goes:
		return ""
	var no := ASKED.filter(func(b: String) -> bool: return all[-1]._deaf_to(b))
	return "%s: %s, hand %d" % [(all[-1].get_script() as Script).resource_path.get_file(), no, all[-1].picture._hand_left] if no else ""


## All of it closes.
func _shut() -> void:
	for i in 40:
		if not field.page:
			return
		field.page._is_dark = true                       # none of them has to grow dark first
		field.page.close(null)
		field.page = null
		await process_frame


## A page pressed wildly, so many times, and left alone after each few presses.
func _wild(name_of: String, make: Callable, presses: int) -> void:
	var stuck := {}
	var over := {}                                       # all pages that were on top
	for i in presses:
		if not field.page or not is_instance_valid(field.page) or field.page.is_queued_for_deletion() or field.page._goes:
			await _shut()
			field._show_page(make.call())
			await _rounds(1)
		var p := _pages()[-1]
		over[(p.get_script() as Script).resource_path.get_file().get_basename()] = 1
		if p.list and p.list.texts and randi() % 4 == 0:
			p._point_at(randi() % p.list.texts.size())
		p.again = randi() % 5 == 0
		p.act(PRESSES.pick_random())
		p.again = false
		await _rounds([0, 0, 1, 2, 5, 12].pick_random())
		if i % 5 == 4:
			await _rounds(REST)
			var no := _deaf()
			if no:
				stuck[no] = i
				await _shut()
	await _shut()
	_say(stuck.is_empty(), "%s is never deaf for good, seen %s %s" % [name_of, over.keys(), stuck if stuck else ""])


## The hand is on its way when what it points at goes: the open friend has no list. Its time runs all the same.
func _nothing_left() -> void:
	var p := PortFriendsPage.open(field)
	field._show_page(p)
	await _rounds(REST)
	p._point_at(1)
	p.picture._process(1.0001 / 60)
	var way: bool = p.picture.travels()
	p.act("yes")
	await _rounds(REST)
	_say(way and p.opened and _deaf() == "", "a friend opened while the hand is on its way: %s" % _deaf())
	await _shut()


## All pages of the game's menus, shops and questions.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var many := int(args[0]) if args else 60
	seed(int(args[1]) if args.size() > 1 else 1)
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.set_physics_process(false)
	field.set_meta("pages", true)
	var s := field.state
	PortRecords.set_value(s, data, 1, 0x06, 1000000)
	for n: int in [823, 101, 319, 578, 260, 902]:
		if PortBag.thing(data, n):
			PortBag.add(s, data, 1, n, 3)
	for n in range(1, 300, 9):
		if PortBag.thing(data, n):
			PortBag.add(s, data, 1, n, 1)
	for who in range(2, PortRecords.PEOPLE):
		if who % 3 and PortRecords.value(s, data, who, 0x14):
			PortRecords.set_value(s, data, who, 0x48, 1)
	for who: int in [3, 4, 5]:
		s.party.append([who, false])
	_say(PortLook.have(), "the pictures of the pages are there")
	await _nothing_left()
	var pages := {
		"Items": func() -> PortPage: return PortItemsPage.open(field), "Friends": func() -> PortPage: return PortFriendsPage.open(field),
		"Links": func() -> PortPage: return PortLinksPage.open(field), "Lessons": func() -> PortPage: return PortLessonsPage.open(field),
		"Status": func() -> PortPage: return PortStatusPage.open(field), "Menu": func() -> PortPage: return PortMenu.open(field),
		"Combo": func() -> PortPage: return PortComboPage.open(field), "Commands": func() -> PortPage: return PortCommandsPage.open(field),
		"Volty": func() -> PortPage: return PortVoltyPage.open(field, 1), "Ability": func() -> PortPage: return PortAbilityPage.open(field),
		"Party": func() -> PortPage: return PortPartyPage.open(field), "Jobs": func() -> PortPage: return PortJobPage.open(field),
		"Shop": func() -> PortPage: return PortShopPage.open(field, PortGoods.BUY, 112, 1), "Selling": func() -> PortPage: return PortShopPage.open(field, PortGoods.SELL, 1, 113),
		"Phonograph": func() -> PortPage: return PortBoxPage.open(field, 6, PortGoods.PHONOGRAPH, 1), "Saving": func() -> PortPage: return PortSavePage.to_save(field),
	}
	for name_of: String in pages:
		if args.size() < 3 or name_of in args:
			await _wild(name_of, pages[name_of], many)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())
