extends SceneTree
## The title and the menu, by their own buttons:  -s port/menu_check.gd -- FOLDER-of-saved-games-of-the-original [FOLDER for pictures]
## Loads a saved game, opens every page, changes a thing that is worn, throws one away, saves, goes back to the title and continues. Without a folder it runs without pictures too.

var failed := 0  # how many tests failed
var pictures := ""  # folder for them, "" = none
var n := 0  # number of the next


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One test: prints it and counts it if it failed.
func _say(right: bool, what: String) -> void:
	failed += int(not right)
	print("%s  %s" % ["right" if right else "WRONG", what])


## One numbered picture, if a folder was named.
func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	if pictures:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(pictures.path_join("%02d_%s.png" % [n, name]))
	n += 1


## Presses these one after the other, with a comma between them.
func _press(page: PortPage, what: String) -> void:
	for one in what.split(","):
		page.act(one)
		await process_frame
		await process_frame


## Until the menu of this title stands: with pictures the firm's name would come first, and buttons only shorten it.
func _stands(title: PortTitle) -> void:
	if title.stage:
		title.stage.at_once()
		for i in 40:
			await process_frame


## The game that is there now, null = none.
func _field() -> PortField:
	for c in root.get_children():
		if c is PortField and not c.is_queued_for_deletion():
			return c
	return null


## All tests, one after the other.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if not args:
		print("menu_check: 1 WRONG, it needs the folder of a memory card with saved games of the original")
		quit(1)
		return
	pictures = args[1] if args.size() > 1 else ""
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var mods := Mods.new(data.path_join("../mods"), false)
	PortSave.folder = "user://menu_check"
	PortSave.cards = args[0]
	for i in range(1, PortSave.PLACES + 1):
		DirAccess.remove_absolute(PortSave.path_of(i))
		DirAccess.remove_absolute(PortSave.path_of(i) + ".old")
	var title := PortTitle.open(root, data, mods)
	await _stands(title)
	_say(title.list.at == 1, "without a saved game the cursor is on New game")
	await _shot("title")
	await _press(title, "down,yes,up,up")
	_say(title.above is PortSavePage, "the page for loading")
	await _shot("load")
	await _press(title, "yes")
	await _shot("sure")
	await _press(title, "yes")
	if title.above is PortSavePage and title.above.told:
		await _press(title, "yes")  # acknowledge Loading complete
	for i in 40:                                         # the page for saving grows dark first (save_page.gd close)
		if not _field():
			await create_timer(0.1).timeout
	var field := _field()
	_say(field != null, "a saved game of the original goes on")
	if not field:
		_end()
		return
	field.set_meta("pages", true)
	for i in 90:
		await physics_frame
	await _shot("room")
	var e := InputEventKey.new()
	e.physical_keycode = KEY_ESCAPE
	e.pressed = true
	Input.parse_input_event(e)
	await process_frame
	await process_frame
	_say(field.page is PortMenu, "Escape opens the menu")
	var menu := field.page as PortMenu
	if not menu:
		_end()
		return
	var clock := field.state.clock
	await _shot("menu")
	await _press(menu, "yes")
	_say(menu.list == menu._cards and not menu.above, "Status gives the cursor to the cards of the party")
	await _press(menu, "yes")
	await _shot("status")
	var before := PortMenu.values_of(field.state, data, 1).attack
	await _press(menu, "down,down,yes")
	var page := menu.above as PortStatusPage
	_say(page and page.list == page._box, "the list of weapons: %s" % [page._fits.map(func(x: int) -> String: return page._thing(x))])
	await _press(menu, "down")
	await _shot("weapon")
	var tried: int = page._fits[page._box.at]
	await _press(menu, "yes")
	_say(tried in field.state.worn_by(1) and field.state.worn_by(1).filter(func(x: int) -> bool: return int(PortMenu.things_of(data).thing(x).kind) == 1).size() == 1, "another weapon: attack %d, now %d" % [before, PortMenu.values_of(field.state, data, 1).attack])
	await _press(menu, "no,no,down,yes")
	await _shot("items")
	var items := menu.above as PortItemsPage
	await _press(menu, "left")
	_say(items.list == items.tabs, "left leads to the tabs")
	await _press(menu, "down,right")
	_say(items.list == items.things and items.tab == 1, "down shows the next tab, right goes back to the things")
	var item: int = items._shown[0][0]
	var asks := "down,yes,yes"                             # below "Use"; it asks how many, also of a single piece
	var had: int = field.state.things[1][item]
	await _press(menu, "yes," + asks + ",yes,no,no")        # "Naw" leads back to how many
	_say(field.state.things[1].get(item, 0) == had, "Naw comes first")
	await _press(menu, "yes," + asks)
	await _shot("discard")
	await _press(menu, "up,yes")
	_say(field.state.things[1].get(item, 0) == had - 1, "one thrown away: %d, now %d" % [had, field.state.things[1].get(item, 0)])
	await _press(menu, "R1")
	_say(items.tab == 4, "R1 shows the important things")
	await _shot("important")
	await _press(menu, "no")
	menu.list.at = menu._entries.find("Settings")
	await _press(menu, "yes")
	await _shot("settings")
	await _press(menu, "no,no")
	_say(field.page == null and field.state.clock - clock < 10 * PortState.ROUND, "closed; the clock stood still")
	PortSave.write(3, PortSave.take(field))
	field._show_page(PortSavePage.to_save(field))
	await _shot("save")
	await _press(field.page, "yes")
	await _shot("overwrite")
	await _press(field.page, "no,no")
	for i in 60:                                         # this one, too
		if not field.page:
			break
		await process_frame
	field._show_page(PortMenu.open(field))
	menu = field.page as PortMenu
	menu.list.at = menu._entries.find("Quit")
	await _press(menu, "yes,up,up,yes")
	title = null
	for c in root.get_children():
		if c is PortTitle:
			title = c
	_say(title != null and _field() == null, "back at the title")
	if title:
		await _stands(title)
		_say(title.list.at == 0, "now the cursor is on Continue")
		await _press(title, "yes")
		_say(_field() != null and _field().state.things[1].get(item, 0) == had - 1 and tried in _field().state.worn_by(1), "Continue: the same game")
		field = _field()
		for i in 30:
			await physics_frame
		await _button(JOY_BUTTON_Y)
		_say(field.page is PortMenu, "triangle opens the menu")
		await _button(JOY_BUTTON_A)
		await _button(JOY_BUTTON_A)
		_say(field.page and field.page.above is PortStatusPage, "cross chooses")
		for i in 3:                                      # page, cards, entries
			await _button(JOY_BUTTON_B)
		for i in 20:                                     # the menu grows dark first
			if field.page:
				await create_timer(0.1).timeout
		_say(field.page == null, "circle leaves")
		field.free()
	title = PortTitle.open(root, data, mods)
	await _stands(title)
	title.list.at = 1
	await _press(title, "yes,up,yes")                       # the settings stand before it
	for i in 10:
		await physics_frame
	_say(_field() != null and _field().people.scene == 500 and _field().people.show.film == 7, "a new game begins with scene 500 and its film")
	_end()


## A button of a controller goes down and up, once the page takes it: hand and paper have to stand (page.gd _deaf_to).
func _button(which: JoyButton) -> void:
	for i in 1000:
		var p: PortPage = _field().page if _field() else null
		while p and p.above:
			p = p.above
		if not p or not p._deaf_to("yes" if which == JOY_BUTTON_A else "no"):
			break
		await process_frame
	var e := InputEventJoypadButton.new()
	e.button_index = which
	e.pressed = true
	Input.parse_input_event(e)
	for i in 3:
		await process_frame
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)
	await process_frame
	await process_frame


## Prints the count and ends.
func _end() -> void:
	print("%d WRONG" % failed)
	OS.kill(OS.get_process_id())
