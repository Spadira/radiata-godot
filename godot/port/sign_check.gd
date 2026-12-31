extends SceneTree
## The name of a place on entering, and the words about the party:  -s port/sign_check.gd -- [FOLDER for pictures]

var wrong := 0  # how many tests failed


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		wrong += 1
	print("%s  %s: %s%s" % ["right" if got == want else "WRONG", what, got, "" if got == want else ", should be %s" % [want]])


## Reads what stands there: rounds without a button, then the cross. false = nothing was shown.
func _read(p: PortPeople) -> String:
	if not p.plate.up:
		return ""
	var text := p.plate._plate.part(3).text + p.plate._plate.part(4).text
	for i in 700:
		p.plate.round_of(0, 0)
	if not p.plate.up:
		return "gone by itself"
	p.plate.round_of(0, 0x4000)
	p._party_note_read()
	return text


## The name over a page: the speaker's own, another one of the text file, question marks, or none. Who is in the room does not count here; speaker_check asks for that.
func _over(p: PortPeople) -> void:
	var there := p.message.is_there
	p.message.is_there = Callable()
	for x: Array in [[660, "2", "1", "Lucian"], [660, "2", "2", "Jack"], [400, "1", "7", "Trio"], [403, "1", "1", ""], [400, "1", "0", "???"]]:
		p.command(6, 0, PackedInt64Array([x[0]]), PortScripts.open([0, 0, 0], 1, 0, 1))
		p.message.start(1, p._of_scene[x[1]].text[x[2]], func(n: int) -> String: return p.names.get(str(PortPeople.file_of(n)), ""), 1)
		tell("scene %d:%s line %s, name" % x.slice(0, 3), p.message._name.text, x[3])
	p.message.close()
	p.message.is_there = there


## Has the people order a note as a script would: who, has he to stay, 1 = he leaves and 0 = he joins, and whether the whole party goes.
func _note(p: PortPeople, who: int, stays: bool, leaves: int, all: bool) -> void:
	p._party_note = [who, stays, leaves, all]
	p._windows[20] = 0
	p._show_party_note()


## All that can be said about the party, and the page that asks who shall make room. to: folder for pictures.
func _party(p: PortPeople, to: String) -> void:
	var state := p.state
	p.message.close()
	var who := func() -> Array: return state.party.map(func(x: Array) -> int: return x[0])
	_over(p)
	_note(p, 2, true, 0, false)
	if to:
		for i in 60:
			await physics_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(to.path_join("fmenu_joins.png"))
	tell("one joins", [_read(p), who.call(), p._windows[20]], ["Ganz joins your party!", [2], 1])
	_note(p, 2, true, 0, false)
	tell("again: nothing", [_read(p), who.call(), p._windows[20]], ["", [2], 1])
	_note(p, 47, false, 0, false)
	_read(p)
	_note(p, 47, false, 1, false)
	tell("another one leaves", [_read(p), who.call()], ["Marietta leaves your party!", [2]])
	_note(p, 0, false, 0, true)
	for i in 40:
		p.plate.round_of(0, 0)
	tell("one text alone: the place of the second shows nothing", p.plate._plate.part(4).bits & PortFlat.HIDDEN != 0, true)
	tell("all go but who has to stay", [_read(p), who.call()], ["Party disbanded", [2]])
	_note(p, 0, true, 0, true)
	tell("all go", [_read(p), who.call()], ["Party disbanded", []])
	state.party = [[1, false], [2, false], [47, true], [3, false], [5, false]]
	_note(p, 0, false, 0, true)
	tell("five of them, not all by force: the fifth is not looked at", [_read(p), who.call()], ["Party disbanded", [1, 47, 5]])
	var led := p.state.leads
	p.state.leads = 2
	_note(p, 0, true, 0, true)
	p.state.party = [[1, false], [2, false], [47, true]]
	tell("all have to go while another one leads: Jack, too", [_read(p), who.call()], ["Party disbanded", [2]])
	p.state.leads = led
	# a full party
	state.party = [[1, false], [2, true], [47, false], [3, false]]
	_note(p, 5, false, 0, false)
	var field := p.get_parent() as PortField
	var page := field.page as PortMakeRoomPage
	tell("who makes room is asked", page != null, true)
	if not page:
		return
	tell("not the leader, not who has to stay", page.list.texts.map(func(r: Array) -> bool: return r[2]), [false, false, true, true])
	page.act("no")
	page.act("yes")
	tell("it asks on", field.page == page and not page.above, true)
	page.act("down")                                     # the hand begins at the leader; the second one has to stay
	page.act("down")
	if to:
		for i in 80:
			await process_frame
		root.get_texture().get_image().save_png(to.path_join("fmenu_room.png"))
	page.act("yes")
	if to:
		for i in 60:
			await process_frame
		root.get_texture().get_image().save_png(to.path_join("fmenu_room2.png"))
	page.act("yes")
	tell("nobody has gone yet", [field.page, who.call()], [null, [1, 2, 47, 3]])
	tell("he leaves", _read(p), "Marietta leaves your party!")
	tell("nobody has gone yet", [p._windows[20], who.call()], [0, [1, 2, 47, 3]])
	tell("the other one joins", _read(p).ends_with(" joins your party!"), true)
	tell("out and in", [p._windows[20], who.call()], [1, [1, 2, 3, 5]])
	state.party = []


## The plates for money, a thing and a new friend: each with its noise, and a held cross is enough once they stand. The notes about the party want a new press.
func _obtained(p: PortPeople) -> void:
	var plates := {
		"money": func() -> void: p._found(true, 5),
		"one thing": func() -> void: p._found(false, 900),
		"things": func() -> void:
			p._got = [[900, 1]]
			p._got_done = 0
			p._give_next(),
		"a new friend": func() -> void: p.command(0x1b, 0, PackedInt64Array([7 << 16 | 23, 2]), PortScripts.open([0, 0, 0], 1, 0, 1)),
		"the party": func() -> void: p._party_plate(["a", "b"], 9)}
	p.sound.noting = true
	for what: String in plates:
		p.sound.notes.clear()
		p.plate.clear_plate()
		plates[what].call()
		tell("%s: its noise" % what, p.sound.notes.map(func(n: Array) -> int: return n[1]), [{"a new friend": 11, "the party": 9}.get(what, 6)])
		var rounds := 0
		while p.plate.up and rounds < 200:
			p.plate.round_of(0, 0, 0x4000)
			rounds += 1
		tell("%s: held cross, still there after 200 rounds" % what, p.plate.up, what == "the party")
	p.plate.clear_plate()


## The box with the money (window 2): every step is heard, f up and 11 down (hex). 250 are 16 steps, one in every second round. Cross ends the count without a noise.
func _money(p: PortPeople) -> void:
	var state := p.state
	var had := p.value(state.leads, 0x06)
	var order := func(n: int) -> void: p.command(0x1b, 0, PackedInt64Array([n << 16 | 2]), PortScripts.open([0, 0, 0], 1, 0, 1))
	var heard := func(n: int) -> int: return p.sound.notes.filter(func(x: Array) -> bool: return x[0] == "0" and x[1] == n).size()
	p.set_value(state.leads, 0x06, 1000)
	order.call(1)
	order.call(11)
	p.sound.noting = true
	p.sound.notes.clear()
	for i in 60:                                         # it comes in
		await physics_frame
	tell("the box of money comes without a noise", [p.plate.box, heard.call(15), heard.call(17)], [1, 0, 0])
	for x: Array in [[1250, 15, 17], [1000, 17, 15]]:
		p.sound.notes.clear()
		p.set_value(state.leads, 0x06, x[0])
		for i in 60:
			await physics_frame
		tell("it runs to %d, steps heard" % x[0], [p.plate.shown, heard.call(x[1]), heard.call(x[2])], [x[0], 16, 0])
	p.plate.round_of(1250, 0x4000)
	tell("cross: all at once and silent", [p.plate.shown, p.plate.counts], [1250, -1])
	order.call(2)
	p.set_value(state.leads, 0x06, had)


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	PortField.silent = true
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortPage.look(data, Mods.new("", false))
	var field := PortField.new()
	field.state.clock = 17 * PortState.HOUR
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "224", 1)
	field.hand_out()
	var sign_of := field.people.show.name_of_place
	var began := -1
	for i in 600:
		await physics_frame
		if sign_of.visible and began < 0:
			began = i
		if began >= 0 and i == began + 90 and args:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(args[0].path_join("fmenu_sign.png"))
		if began >= 0 and not sign_of.visible:
			tell("the name of the place stands about so many rounds", absi(i - began - 216) < 8, true)
			break
	tell("it has been there", began >= 0, true)
	tell("its words", sign_of._name.text if sign_of._name else "", PortPage.said(data, "rooms", "224"))
	var long := ""
	for s: String in PortPage._texts.rooms.values():
		long = s if s.length() > long.length() else long
	sign_of.say(long)
	tell("the longest name begins in the picture", sign_of._name.at.x > -320, true)
	field.people.show.sign_order(7, PackedInt64Array([0x70005, 0x30]), "224")
	tell("at the left it begins at the edge", sign_of._name.at.x, -280.0)
	field.people.show.sign_order(12, PackedInt64Array(), "224")
	tell("told to go, it goes", field.people.show.sign_state(), 3)
	var p := field.people
	var state := field.state
	state.party = []
	await _party(p, args[0] if args else "")
	_obtained(p)
	await _money(p)
	p.message.close()
	for device: InputEvent in [InputEventJoypadButton.new(), InputEventKey.new()]:
		if device is InputEventKey:
			(device as InputEventKey).physical_keycode = KEY_W
		device.set("pressed", true)
		Input.parse_input_event(device)
		for i in 3:
			await process_frame
		var pad := device is InputEventJoypadButton
		tell("the names follow the device in use", PortPad.by_pad, pad)
		var names: Dictionary = PortControls.NAMES if pad else PortControls.KEYBOARD
		var same := []
		for part: Array in PortControls.PARTS:
			for line: Array in part[1]:
				if PortControls.called(line[0], pad) == "" or pad and PortControls.called(line[0], pad) == PortControls.KEYBOARD.get(line[0], ""):
					same.append(line[0])
		tell("   each button has a name of that device (%d)" % names.size(), same, [])
	print("sign_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
