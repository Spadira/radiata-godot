extends SceneTree
## What goes by the hours played and by the clock:  --headless -s port/hours_check.gd
## The paper of the pause menu gets older; the time played goes on in pages; the dial is seen only while the player may lead Jack; a scene that sets the day leaves the plans alone;
## the dial changes to night on the dot; the word PAUSE; what the three answers of a finished game mean; the sign R1 of a shop. With a folder behind -- it also takes a picture of the menu on each of the four papers.

var wrong := 0                      # how many tests failed
var field: PortField                # the game
var data := ""                      # folder of the converted data


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	PortSettings.kept_in = "user://hours_settings.json"
	PortSave.folder = "user://hours"
	PortSave.cards = "user://no_card"
	_go()


## One test: prints what came out, and what should have.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## So many rounds of the game.
func _rounds(n: int) -> void:
	for i in n:
		await physics_frame


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	field = PortField.new()
	root.add_child(field)
	if not field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1):
		tell("a game to try it in", false, true)
		OS.kill(OS.get_process_id())
	field.hand_out()
	await _rounds(60)
	var folder: PackedStringArray = OS.get_cmdline_user_args()
	await _papers(folder[0] if folder else "")
	await _played()
	await _dial()
	_day()
	await _signs()
	print("hours_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Opens a page over the game.
func _open(p: PortPage) -> void:
	_shut()
	field._show_page(p)
	for i in 3:
		await process_frame


## No page any more.
func _shut() -> void:
	if is_instance_valid(field.page):
		field.page.free()
	field.page = null


## The sheets a page of the menu, one of a shop and the page for saving are cut from, after so many hours (PauseMenu_Begin, FieldPage_OrderFiles).
func _papers(folder: String) -> void:
	for t: Array in [[0, "1f"], [9.99, "1f"], [10, "20"], [20, "21"], [29.9, "21"], [30, "22"], [500, "22"]]:
		field.state.rounds = int(t[0] * PortState.HOUR)
		await _open(PortMenu.open(field))
		tell("menu after %s hours" % t[0], _paper(field.page.picture), ["paper_%s" % t[1]])
		if folder and t[0] in [0, 10, 20, 30]:
			DirAccess.make_dir_recursive_absolute(folder)
			for i in 90:
				await process_frame
			root.get_texture().get_image().save_png(folder.path_join("paper_%s.png" % t[1]))
	for p: PortPage in [PortShopPage.open(field, PortGoods.BUY, 113, 1), PortPartyPage.open(field)]:
		await _open(p)
		tell("%s after 500 hours" % p.get_script().get_global_name(), _paper(p.picture), ["paper_1f"])
		if p is PortShopPage:                              # the sign R1 lies on the box with the words, so it moves out with it in a broad picture (ShopMarker_Update)
			var shop := p.picture as PortLookShop
			tell("how far the sign R1 of a shop moves out", shop._sign.side if shop._sign else 0.0, shop._text.side)
	var fights := PortFlat.open(data, "fight")             # a fight orders the aged paper too, but only pages of the pause menu use it (Fight_Begin)
	tell("paper of the pictures of a fight", fights._names.values(), ["common"])
	_shut()
	fights.free()


## The paper sheets the pieces of a picture lie on, of the four kinds.
func _paper(look: PortLook) -> Array:
	var out := {}
	for t in look.things:
		for p in t.pieces:
			var from: String = t._flat._names.get(str(p.place), "")
			if from == "paper_1f":
				var made := t._flat._sheet(p, 0x2c, 2)
				for n: int in [0x1f, 0x20, 0x21, 0x22]:
					if made == t._flat.sheet("paper_%x" % n, 0x2c, 2):
						out["paper_%x" % n] = true
	return out.keys()


## The time played while a page is open, and its end at 999:59:59 (VBlank_Work); the clock of the day stands.
func _played() -> void:
	field.state.rounds = 1000
	var clock := field.state.clock
	await _open(PortMenu.open(field))
	await _rounds(30)
	tell("the time played goes on in the menu", field.state.rounds >= 1030, true)
	tell("the clock of the day does not", field.state.clock, clock)
	field.state.rounds = 1000 * PortState.HOUR - 61
	await _rounds(5)
	tell("it ends at 999:59:59", field.state.rounds, 1000 * PortState.HOUR - 60)
	_shut()
	field.state.rounds = 0


## L1 held: the dial of the clock, but not in a talk or while a script has the pad (FieldClock_MustGo).
func _dial() -> void:
	field.state.flags[0] = 0
	field.state.flags[0x63] = 0
	PortPad.made_up = [7]
	PortPad.begin()
	var e := InputEventJoypadButton.new()
	e.button_index = JOY_BUTTON_LEFT_SHOULDER
	e.device = 7
	e.pressed = true
	Input.parse_input_event(e)
	await _rounds(4)
	var up := func() -> bool: return field._tell._dial._dial != null if field._tell._dial else field._tell.visible
	tell("L1 held while he walks: the dial", up.call(), true)
	var r := PortScripts.open([0, 0, 0, 0x0f], 12, 0, 1)              # a script of the kind an answer runs as: it has the pad
	r.paused = true
	field.people.scripts.runs.append(r)
	await _rounds(4)
	tell("somebody else has him: %s" % field.people.holds_leader(), up.call(), false)
	field.people.scripts.runs.erase(r)
	await _rounds(4)
	tell("he is free again: the dial comes back", up.call(), true)
	await _open(PortMenu.open(field))
	await _rounds(4)
	tell("not over a page", up.call(), false)
	_shut()
	e.pressed = false
	Input.parse_input_event(e)
	# day until 18:00:00 and night right after it (FieldClock_Step)
	var c := PortClock.over(root, data, null, null)
	for t: Array in [[6 * PortState.HOUR, true], [6 * PortState.HOUR + 1, false], [18 * PortState.HOUR, false], [18 * PortState.HOUR + 1, true]]:
		c.show_it(true, t[0])
		tell("night on the dial %d/60 s after midnight" % t[0], c._night, t[1])
	c.free()


## Another day set by a scene: nobody's plan begins anew (Cmd12_Clock).
func _day() -> void:
	var p := field.people
	field.state.clock = 3 * PortState.DAY + 12 * PortState.HOUR
	p.begin_day()
	p.step()
	var parts := func() -> Dictionary:
		var out := {}
		for one: PortPeople.One in p.ones.values():
			if one.plan:
				out[one.id] = [one.kind, one.piece, one.ends, one.clock]
		return out
	var before: Dictionary = parts.call()
	var had := {}
	for id: int in before:
		p.ones[id].clock -= 1234                         # who begins anew forgets how late he is
		had[id] = p.ones[id].clock
	field.state.clock -= 3 * PortState.DAY
	p.step()
	var after: Dictionary = parts.call()
	var anew := after.keys().filter(func(id: int) -> bool: return id != PortDays.EVENT and had.has(id) and absi(after[id][3] - had[id]) > 700 and after[id].slice(0, 3) == before[id].slice(0, 3))
	tell("of %d people who begin their day anew on another day" % before.size(), anew.size(), 0)


## The word of a pause, and the page for a finished game.
func _signs() -> void:
	await _open(PortPause.new())
	tell("the word PAUSE is the original's", field.page.find_children("*", "Label", true, false).size(), 0)
	_shut()
	var under := PortSavePage.to_load(data)
	root.add_child(under)
	var q := PortAgain.ask(data)
	q.set("under", under)
	under.over(q, func(_a: int) -> void: pass)
	await process_frame
	var said := []
	for i in 3:
		said.append(under.asked())
		q.act("down")
	tell("what the answers mean stands in the page under them", [said[0] != said[1], said[2]], [true, ""])
	tell("the hand does not go round", q.list.at, 2)
	tell("three answers on their own paper", [q.picture.get_script() != PortLookAsk, q.picture.spots.size()], [true, 3])
	under.free()
	var alone := PortAgain.ask(data)
	root.add_child(alone)
	await process_frame
	tell("alone it brings a ground as broad as the picture", (alone.picture as PortLook)._ground != null, true)
	alone.free()
