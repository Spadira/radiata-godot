extends SceneTree
## When a button counts in the menus and where the hand begins, as in the original, one case for each:  --headless -s port/menu_ways_check.gd
## Hand and floors of the maps, places of a link, the way through things won, friends, tabs, abilities, commands, Status, cards and names in a fight, the pause, the list for loading, the fades.

const FRIEND := 2                  # who goes along

var failed := 0  # how many tests failed
var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()  # folder of the converted data
var field: PortField               # the game behind the pages
var ears := Ears.new()             # hears the noises of the menus


## Keeps the numbers of the noises instead of making them.
class Ears:
	extends PortSound
	var heard: Array[int] = []     # since the last call of got()

	## Notes the noise.
	func noise(_set_of: int, n: int, _loud: float, _mark: int, _place := Callable(), _side := 64, _pitch := 0, _rises := 0.0, _who := 0) -> bool:
		heard.append(n)
		return true

	## What was heard since the last call.
	func got() -> Array:
		var out := Array(heard.duplicate(), TYPE_NIL, "", null)
		heard.clear()
		return out


## Begins; the rest has to wait for the first picture.
func _initialize() -> void:
	_go.call_deferred()


## One test: prints it and counts it if it failed.
func _tell(what: String, got: Variant, want: Variant) -> void:
	failed += int(got != want)
	print("%s  %s: %s%s" % ["right" if got == want else "WRONG", what, got, "" if got == want else ", should be %s" % [want]])


## So many pictures.
func _wait(n: int) -> void:
	for i in n:
		await process_frame


## Opens a page as the game does.
func _open(p: PortPage) -> void:
	PortPage._speaker = ears
	field._show_page(p)
	await _wait(2)


## Presses as the player does; held: the button is down since before.
func _press(p: PortPage, what: String, held := false) -> void:
	p._press(what, held)


## Closes whatever is open.
func _shut() -> void:
	if field.page:
		field.page.close(null)
	await _wait(2)
	ears.got()


## All of it, one after the other.
func _go() -> void:
	await process_frame
	Engine.max_fps = 60
	field = PortField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field.set_meta("pages", true)
	field.start(data, Mods.new("", true), "a6", 1)
	field.hand_out()
	field.state.party = [[1, false], [FRIEND, false], [3, false], [4, false]]
	root.add_child(ears)
	await _maps()
	await _floors()
	await _places()
	await _won()
	await _friends()
	await _things()
	await _lists()
	await _no_pages()
	await _job()
	await _settings()
	await _status()
	await _load()
	await _fades()
	await _fight()
	print("menu_ways_check: %d WRONG" % failed)
	OS.kill(OS.get_process_id())


## The travel map hears nothing while the hand is on its way (MenuFree_Update).
func _maps() -> void:
	var state := field.state
	PortMap.there(data)                                  # reads the places
	state.vars[PortMap.HERE] = 8
	state.flags[PortMap.NO_MAP] = 0
	for n in [1, 2, 7]:
		state.flags[PortMap.FOUND + n] = 1
	var m := PortMap.of(field, 7)
	await _open(m)
	await _wait(60)
	m.act("R1")
	m.act("no")
	_tell("travel map: circle while the hand is on its way closes", m._leaving, false)
	await _wait(60)
	m.act("no")
	_tell("   when it has come", m._leaving, true)
	await _wait(60)


## The map with floors hears nothing while the picture of a floor moves (MenuFloorMap_Pressed).
func _floors() -> void:
	field.state.vars[PortMap.HERE] = 2005
	var m := PortMap.of(field)
	await _open(m)
	for i in 300:
		if m._fade >= 1:
			break
		await _wait(1)
	await _wait(60)
	var floor_before := m.level
	m.act("up")
	var goes := [m._fade, m.level != floor_before, (m.picture as PortLookMap).moves()]
	m.act("no")
	_tell("map with floors: it is there, another floor comes, its picture moves", goes, [1.0, true, true])
	_tell("   circle while it moves closes", m._leaving, false)
	await _wait(90)
	m.act("no")
	_tell("   when it stands", m._leaving, true)
	await _wait(60)
	await _shut()


## The places of a link stop at both ends, the list of links goes round.
func _places() -> void:
	field.state.set_flag(PortLinksPage.CROSS, 7, 1)
	field.state.flags[PortLinksPage.KNOWN + 1] = 1
	var p := PortLinksPage.open(field)
	await _open(p)
	p._link = 1
	p._button = 0
	p.places = PortMore.places(field.state, data, 1)
	p._fill()
	_press(p, "up")
	_tell("places of a link: up from the first one", p.list.at, 0)
	p.list.at = p.list.texts.size() - 1
	_press(p, "down")
	_tell("   down from End", p.list.at, p.list.texts.size() - 1)
	await _shut()


## Through the things won with a button held down (WonDiscard_ReadPad).
func _won() -> void:
	for many: int in [3, 8]:
		var left := []                                     # so many different things
		for n: String in PortMenu.things_of(data).things:
			if left.size() < many and int(PortBag.thing(data, int(n)).get("bits", 0)) & 0x80:
				left.append([int(n), 1])
		var p := PortExchangePage.open(field, left, null)
		await _open(p)
		var said := "%d things won: held down, " % many
		p.things.at = p.things.end() - 1
		_press(p, "down", true)
		_tell(said + "from the last thing to End", p.things.at == p.things.end(), many == 3)
		p.things.at = p.things.end()
		_press(p, "down", true)
		_tell(said + "on from End", p.things.at, p.things.end())
		_press(p, "down")
		_tell("   a new press leads from there to the first", p.things.at, 0)
		_press(p, "up", true)
		_tell("   held up from the first", p.things.at, 0)
		await _shut()


## With a friend open each step takes a press of its own, and none counts before the large picture is there (FriendCard_ReadPad).
func _friends() -> void:
	for who in [2, 3, 4]:
		PortRecords.set_value(field.state, data, who, 0x48, 2)
	var p := PortFriendsPage.open(field)
	await _open(p)
	p.list.at = p._all.find(2)
	p.list.draw_up()
	p.act("yes")
	await _wait(1)
	var first := p.list.at
	_press(p, "down")
	_tell("friends: down while the page still comes in", p.list.at, first)
	await _wait(90)
	_press(p, "down", true)
	_tell("   held down", p.list.at, first)
	_press(p, "down")
	_tell("   a new press leads to another one", p.list.at != first, true)
	p.act("no")
	await _wait(90)
	var by := p._by_group
	ears.got()
	for what in ["left", "right"]:
		_press(p, what)
	_tell("   left and right in the list", [p._by_group == by, ears.got()], [true, []])
	_press(p, "R1")
	_tell("   R1: the other order", [p._by_group == by, ears.got()], [false, [PortFriendsPage.OTHER]])
	await _shut()


## On the tabs the shoulder buttons do nothing, among the things right does nothing (MenuItemTab_Pressed, MenuItemList_Pressed).
func _things() -> void:
	var p := PortItemsPage.open(field)
	await _open(p)
	_press(p, "right")
	_tell("things: right shows another tab", [p.tab, p.list == p.things, ears.got()], [0, true, []])
	_press(p, "left", true)
	_tell("   left, held since before, leads to the tabs", [p.list == p.tabs, ears.got()], [false, []])
	_press(p, "left")
	ears.got()
	for what in ["L1", "R1", "page down"]:
		_press(p, what)
	_tell("   on the tabs L1, R1 and L2", [p.tab, p.list == p.tabs, ears.got()], [0, true, []])
	_press(p, "down")
	_press(p, "right")
	_tell("   down and right", [p.tab, p.list == p.things], [1, true])
	_press(p, "R1")
	_tell("   R1 among the things: the important ones", p.tab, PortItemsPage.TABS.size() - 1)
	await _shut()
	field.state.things[1] = {}
	for n: String in PortMenu.things_of(data).things:      # one that can be used and thrown away, one that can only be thrown away
		var t := PortBag.thing(data, int(n))
		var can := PortUse.can(field.state, data, int(n), false)
		if int(t.bits) & 1 or field.state.worn.get(1, {}).has(int(n)):      # nor what he wears
			continue
		var sort := 0 if can and int(t.kind) == 7 and not PortUse.for_all(data, int(n)) else 1 if not can and int(t.kind) in [1, 2, 3] else -1
		if sort >= 0 and int(t.bits) & 0x80 and not field.state.things[1].values().has(sort + 1):
			field.state.things[1][int(n)] = sort + 1
	for uses: bool in [true, false]:
		p = PortItemsPage.open(field)
		await _open(p)
		var item: int = field.state.things[1].find_key(1 if uses else 2)
		p.things.at = p._shown.find_custom(func(e: Array) -> bool: return e[0] == item)
		p.act("yes")
		await _wait(2)
		if not p.above:
			_tell("a thing that can %sbe used has a box: things %s, shown %s, line %d" % ["" if uses else "not ", field.state.things[1], p._shown, p.things.at], false, true)
			await _shut()
			continue
		_tell("a thing that can %sbe used: the box begins at" % ("" if uses else "not "), p.above.list.at, 0)
		if uses:
			p.act("yes")
			await _wait(2)
			_tell("   use: for whom", _top(p) is PortWhomPage, true)
			p.act("no")
			await _wait(2)
			_tell("   circle leads back to the box", [_top(p) is PortQuestion, _top(p).list.at], [true, 0])
		p.act("down" if _top(p).list.at == 0 else "")
		p.act("yes")
		await _wait(2)
		_tell("   discard %d: how many" % (1 if uses else 2), _top(p) is PortHowMany, true)
		p.act("yes")
		await _wait(2)
		p.act("yes")                                       # "Naw"
		await _wait(2)
		_tell("   not sure: the number again", _top(p) is PortHowMany, true)
		p.act("no")
		await _wait(2)
		_tell("   circle: the box, at discard", [_top(p) is PortQuestion, _top(p).list.at if _top(p).list else -1], [true, 1])
		await _shut()
	var room := PortMakeRoomPage.open(field, 47)
	await _open(room)
	_tell("full party: the hand begins at", room.list.at, 0)
	await _shut()


## In the settings a value that is stored makes the noise of a choice; at the end of a line there is none (MenuSetting_Pressed).
func _settings() -> void:
	var kept := PortSettings.kept_in
	PortSettings.kept_in = "user://ways_check_settings.json"
	var p := PortSettings.new()
	await _open(p)
	p.list.at = PortSettings.lines().map(func(l: Array) -> String: return l[0]).find("music")
	PortSettings.now["music"] = 9
	ears.got()
	for x: Array in [["right", [PortPage.CHOOSE]], ["right", []], ["left", [PortPage.CHOOSE]]]:
		_press(p, x[0])
		_tell("settings, music at %d after %s: noises" % [PortSettings.now["music"], x[0]], ears.got(), x[1])
	p.list.at = PortSettings.lines().map(func(l: Array) -> String: return l[0]).find("vsync")
	_press(p, "yes")
	_tell("   cross on a line with two values: one noise", ears.got(), [PortPage.CHOOSE])
	PortSettings.change("vsync", PortSettings.USUAL.vsync)
	PortSettings.change("music", PortSettings.USUAL.music)
	await _shut()
	PortSettings.kept_in = kept


## The second before the sheet of his job can be closed counts from when it has come in (JobPage_Step).
func _job() -> void:
	field.state.vars[PortJobPage.TAKEN] = 1
	var p := PortJobPage.open(field)
	await _open(p)
	p._left_of = p.WAITS                                 # nothing of the time before it was there
	p._physics_process(1 / 60.0)
	_tell("the sheet of a job as it comes: rounds left", roundi(p._left_of), 60)
	await _wait(60)
	var left := p._left_of
	p._physics_process(1 / 60.0)
	_tell("   when it is there it counts", p._left_of < left, true)
	field.state.vars[PortJobPage.TAKEN] = 0
	await _shut()


## L2 and R2 do nothing where the lines are simple neighbours (Menu_Update, PauseMenu_FillList, MenuStatus_FillMenu, MenuLinkList_FillMenu, MenuMovesList_FillMenu).
func _no_pages() -> void:
	for p: PortPage in [PortMenu.open(field), PortStatusPage.open(field), PortLinksPage.open(field), PortComboPage.open(field), PortFriendsPage.open(field)]:
		await _open(p)
		p.list.at = 0
		ears.got()
		_press(p, "page down")
		_tell("R2 on %s: does the hand move" % (p.get_script() as Script).get_global_name(), [p.list.at != 0, ears.got() != []], [p is PortFriendsPage, p is PortFriendsPage])
		await _shut()


## The page that hears the buttons.
func _top(p: PortPage) -> PortPage:
	while p.above:
		p = p.above
	return p


## The abilities begin at the first line; in the list of commands left, right and cross do nothing (MenuAbilityList_Build, MenuStatusCommands_Pressed).
func _lists() -> void:
	var who := field.state.leads
	for n in range(1, 6):
		field.state.set_flag(PortCombo.LEVELS + 3 * (n - 1), 2, 1)
	var all := PortCombo.abilities(field.state, data)
	PortCombo.choose(field.state, data, all[-1])
	var p := PortAbilityPage.open(field, who)
	await _open(p)
	_tell("abilities, the last of %d in use: the hand begins at" % all.size(), [all.size() > 1, p.list.at], [true, 0])
	var kept := p.list.texts
	for many: int in [7, 8]:                             # eight are as many as fit
		p.list.texts = range(many).map(func(i: int) -> Array: return [str(i), "", true])
		p.list.at = many - 1
		_press(p, "down", true)
		_tell("   %d lines, held down at the last" % many, p.list.at, 0 if many == 7 else 7)
	p.list.fill(kept, 0)
	await _shut()
	field.state.flags[PortCommandsPage.KNOWN + 1] = 1
	field.state.flags[PortCommandsPage.KNOWN + 9] = 1
	var c := PortCommandsPage.open(field)
	await _open(c)
	for what in ["left", "right", "right", "yes"]:
		_press(c, what)
		_tell("commands: " + what, [c.party, c.above != null, ears.got()], [false, false, []])
	field.state.flags[PortCommandsPage.KNOWN + 2] = 1
	c._fill()
	_press(c, "down")
	ears.got()
	_press(c, "R1")
	_tell("   R1 from the second line: the other half and one noise", [c.party, c.list.at, ears.got()], [true, 0, [PortPage.PAGE_COMES]])
	_press(c, "square")
	_tell("   square shows it big", c.above != null, true)
	await _shut()


## After L1 or R1 right leads from the name to the first line again (MenuStatus_FillMenu).
func _status() -> void:
	field.state.worn[1] = {}
	for kind in [1, 2]:                                    # a weapon and an armour of his
		for n: String in PortMenu.things_of(data).things:
			var t := PortBag.thing(data, int(n))
			if int(t.kind) == kind:
				field.state.worn[1][int(n)] = 1
				break
	var p := PortStatusPage.open(field)
	await _open(p)
	var first: Array = p._what[2]
	var other: Array = p._what.filter(func(w: Array) -> bool: return w[0] == PortStatusPage.THING)[-1]
	p._worn.at = p._what.find(other)
	_press(p, "left")
	_press(p, "right")
	_tell("Status: left and right again", p._what[p._worn.at], other)
	_press(p, "left")
	for i in p.party.size():
		_press(p, "R1")
	_press(p, "right")
	_tell("   with everybody looked at in between", [other != first, p._what[p._worn.at]], [true, first])
	await _shut()


## In a running game the list for loading begins at the game he plays from (SavePage_FillLines), also when that is an autosave set aside.
func _load() -> void:
	PortSave.folder = "user://ways_check"
	PortSave.cards = "user://ways_check/none"
	DirAccess.make_dir_recursive_absolute(PortSave.folder)
	for f in DirAccess.get_files_at(PortSave.folder):
		DirAccess.remove_absolute(PortSave.folder.path_join(f))
	field.game = "mine"
	for place in [3, 5]:
		var d := PortSave.take(field)
		d.mark = "mark %d" % place
		d.date = "2030-01-0%d 10:00:00" % place
		PortSave.write(place, d)
	for whose in ["other", "mine", "third"]:               # those of the first two are set aside
		var d := PortSave.take(field)
		d.game = whose
		d.mark = ""
		d.date = "2030-02-01 10:00:00"
		PortSave.write(PortSave.AUTO, d)
	for x: Array in [["No. 3", "mark 3", "mine", 3], ["an autosave set aside", "", "mine", PortSave.NONE - 2], ["a game that is nowhere", "", "nowhere", PortSave.newest()]]:
		field.save_mark = x[1]
		field.game = x[2]
		var m := PortMenu.open(field)
		await _open(m)
		m._chosen(m._entries.find("Load"))
		var p := m.above as PortSavePage
		_tell("Load, played from %s: begins at" % x[0], p._lines[p.list.at], x[3])
		await _shut()


## What covers the picture: page -> grows dark or bright, one after the other, while the menu, the settings and the friends are opened and closed. No button counts meanwhile.
func _fades() -> void:
	if ResourceLoader.exists("res://port/veil.gd"):
		load("res://port/veil.gd").set("tried", true)
	var seen: Array[String] = []
	var watch := func() -> void:
		var all := root.find_children("*", "CanvasLayer", true, false).filter(func(n: Node) -> bool: return n.get_script() and n.get_script().get_global_name() == &"PortVeil" and not n.is_queued_for_deletion())
		var now := "" if not all else "%s %s" % [all[-1].get_parent().get_script().get_global_name(), "dark" if all[-1]._to > 0 else "bright"]
		if now and (not seen or seen[-1] != now):
			seen.append(now)
	process_frame.connect(watch)
	field._show_unheard(PortMenu.open(field))
	var m := field.page as PortMenu
	await _wait(5)
	_press_all("down")
	await _wait(70)
	_tell("the menu comes, down while it is dark", [seen, m._rows.at], [["PortMenu dark", "PortMenu bright"], 0])
	for entry in ["Settings", "Friends"]:
		seen.clear()
		m._rows.at = m._entries.find(entry)
		_press_all("yes")
		await _wait(10)
		_tell("%s: the menu is still seen while it grows dark" % entry, m.above is PortSettings or m.above is PortFriendsPage, false)
		await _wait(60)
		var page := "PortSettings" if entry == "Settings" else "PortFriendsPage"
		_press_all("no")
		await _wait(5)
		_press_all("no")                                   # nothing hears it
		await _wait(70)
		_tell("   there and back", seen, ["PortMenu dark", page + " bright", page + " dark", "PortMenu bright"])
	seen.clear()
	_press_all("no")
	await _wait(5)
	_tell("the menu closes: it is there until it is dark", field.page != null, true)
	await _wait(50)
	_tell("   then the game", [field.page, seen], [null, ["PortMenu dark", "PortField bright"]])
	process_frame.disconnect(watch)
	if ResourceLoader.exists("res://port/veil.gd"):
		load("res://port/veil.gd").set("tried", false)
	if field.page:
		await _shut()


## One press for whatever page is on top.
func _press_all(what: String) -> void:
	if field.page:
		field.page.act(what)


## The menus in a fight, and the pause over the result.
func _fight() -> void:
	var state := field.state
	state.party = [[1, false], [2, false], [3, false], [4, false]]
	state.things[1] = {823: 2, 829: 1}
	for n: int in [PortFightMenu.COMMANDS, PortFightMenu.LEARNED + 1, PortFightMenu.LEARNED + 2, PortFightMenu.LEARNED + 3, PortFightMenu.LEARNED + 8]:
		state.flags[n] = 1
	field.fights = true
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.USUAL, order = []}
	field.people.days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 60:
		field._physics_process(1 / 60.0)
		if i % 10 == 0:
			await process_frame
	var fight := field.fight
	_tell("no page is left open", field.page, null)
	for f in fight.fighters:                             # they only stand there
		(f.actor as PortFighter).brain = null
	for i in 60:
		field._physics_process(1 / 60.0)
	var third := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == 3)[0] as PortFight.Fighter
	fight.fighters.erase(third)
	var p := PortWhomPage.open(field, 823)
	_tell("cards in a fight, the third one is not in it", p.party, [1, 2])
	p.free()
	fight.fighters.append(third)
	(fight.led.actor as PortFighter).gauge = 100
	var show_ := field.fight_show
	if not show_ or not show_.flat.there():
		_tell("the pictures of fights are there", false, true)
		return
	for runs: bool in [true, false]:
		show_.called = PortActionName.open(show_.flat, "Name")
		if runs:
			show_.called.run_out()
		field._show_page(PortFightMenu.open(field))
		await _wait(10)
		_tell("a name that %s, menu opened: it stands" % ("has its time" if runs else "has no end"), show_.called != null, true)
		_press_all("L1")
		await _wait(20)
		_tell("   list of things: it stands", show_.called != null, false)
		_press_all("L1")
		await _wait(20)
	field.state.flags[PortFightMenu.NO_THINGS[0]] = 1        # no page of things: L1 closes at once
	for runs: bool in [true, false]:
		show_.called = PortActionName.open(show_.flat, "Name")
		if runs:
			show_.called.run_out()
		field._show_page(PortFightMenu.open(field))
		await _wait(10)
		_press_all("L1")
		await _wait(20)
		_tell("   closed with L1, a name that %s stands on" % ("has its time" if runs else "has no end"), [field.page, show_.called != null], [null, runs])
		if show_.called:
			show_.called.leave()
			show_.called = null
	field.state.flags[PortFightMenu.NO_THINGS[0]] = 0
	var lit := func() -> int: return show_._bars.filter(func(b: PortFightShow.Bar) -> bool: return b.thing.has_meta("chosen")).size()     # bars whose faces blink
	field._show_page(PortFightMenu.open(field))
	await _wait(5)
	_press_all("yes")
	await _wait(5)
	var those: int = lit.call()
	_tell("commands: the faces of those who get it blink", those > 0, true)
	var m := field.page as PortFightMenu
	m.list.at = m._of_line.find_custom(func(n: int) -> bool: return PortOrders.asks_whom(n))
	_press_all("yes")
	await _wait(5)
	_tell("   on who: they still do", [m.step, lit.call()], [PortFightMenu.ABOUT_WHOM, those])
	_press_all("no")
	await _wait(5)
	_tell("   back to the commands: no more", [m.step, lit.call()], [PortFightMenu.WHICH_COMMAND, 0])
	_press_all("no")
	await _wait(20)
	_press_all("yes")
	await _wait(20)
	_tell("   from the people again: they do", lit.call(), those)
	await _shut()
	for f in fight.fighters:
		if f.side == 1:
			f.values.record["hp"] = 0
			(f.actor as PortFighter).defeated = true
	field._talk = true                                   # a test may say so: it is won
	for i in 600:
		field._physics_process(1 / 60.0)
		if field.showing:
			break
	_tell("the result is there", field.showing != null, true)
	field.call("pause" if field.has_method("pause") else "_pause")
	_tell("   start opens the pause over it", field.page != null, false)
	await _shut()
