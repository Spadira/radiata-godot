extends SceneTree
## The bars of a fight and the strip with the name of an action, in a played fight of five:  -s port/fight_bars_check.gd [-- FOLDER]      with FOLDER and a window, pictures as well
## The flash over the full gauge goes; the most HP are written by themselves; a gain is not played for the one who is led; the name of a link stands as long as the link;
## after the menu the bars slide in and the name has its three seconds anew; whose bars there are, and who stands in the lists of the menu.

const PAD := 7                     # number of the made-up controller
const FIRST := 0x6b3               # flags: the four links of the buttons, 8 each
const PARTY := [1, 2, 47, 3, 5]    # who comes along; the fifth has no bar
const LINK := 1                    # the link on the left button
const FLASH := 0x10                # part of the player's bar: the pale flash
const FULL := 0x11                 # and the sign of a full gauge
const NUMBERS := 0xa               # and "HP / most"
const LOST := 8                    # and the bar behind that of the HP

var wrong := 0                     # what failed
var field: PortField               # the game
var folder := ""                   # for pictures, "" = none


## The engine calls it at the start.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, got: Variant, want: Variant) -> void:
	var right: bool = str(got) == str(want)
	wrong += int(not right)
	print("%s  %s: %s%s" % ["right" if right else "WRONG", what, got, "" if right else ", should be %s" % [want]])


## A button goes down and up, as the engine hands it to the game.
func _tap(b: JoyButton) -> void:
	for on: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = on
		e.device = PAD
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await physics_frame


## So many rounds of the whole game.
func rounds(n: int) -> void:
	for i in n:
		await physics_frame


## A picture, if there is a window and a folder.
func _snap(name: String) -> void:
	if folder:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(folder.path_join("bars_%s.png" % name))


## The bar of the one who is led.
func _bar() -> PortFightShow.Bar:
	return field.fight_show._bars[0]


## Is this part of a picture to be seen?
func _seen(t: PortFlat.Thing, n: int) -> bool:
	return not t.part(n).bits & PortFlat.HIDDEN


## A fight of Jack and his four companions, who only stand there, against one enemy.
func _open() -> void:
	PortField.silent = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new("", true), "a3", 1)
	field.hand_out()
	field.state.party.clear()
	for who in PARTY:
		field.state.party.append([who, 0])
	field.state.set_flag(PortLinkChoice.LOCK, 1, 0)      # as the lesson about links leaves it
	field.state.set_flag(FIRST, 7, LINK)
	field.state.flags[PortLinks.KNOWN + LINK] = 1
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.USUAL, order = []}
	field.people.days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	while not field.fight:
		await physics_frame
	for f in field.fight.fighters:
		(f.actor as PortFighter).brain = null
		(f.actor as PortFighter).unhurt = true
	await rounds(200)


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	folder = args[0] if args else ""
	await _open()
	await _gauge()
	await _over_heads()
	await _hp()
	await _fallen()
	await _link()
	await _menu()
	await _who()
	print("fight_bars_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## 1227: up to 100 and down again.
func _gauge() -> void:
	var me := field.fight.led.actor as PortFighter
	var t := _bar().thing
	me.gauge = 100
	await rounds(20)
	tell("full gauge: flash, sign", [_seen(t, FLASH), _seen(t, FULL)], [true, true])
	await _snap("full")
	me.gauge = 50
	await rounds(30)
	tell("50: flash, sign, colours of the flash as before", [_seen(t, FLASH), _seen(t, FULL), t.part(FLASH).colours == _bar().usual[FLASH]], [false, false, true])
	await _snap("half")
	me.gauge = 5
	await rounds(12)
	var runs: Variant = t.runs[_bar().glows]
	me.gauge = 6
	await rounds(3)
	tell("6 after 5: the low gauge blinks on and does not begin anew", is_same(runs, t.runs.get(_bar().glows)), true)
	me.gauge = 50
	await rounds(3)
	tell("50: it blinks no more", _bar().glows, -1)


## "Miss" stands with its middle over the person, in the colour of its sheet; of more than 14 numbers the rest is dropped.
func _over_heads() -> void:
	var show := field.fight_show
	var led := field.fight.led
	show._numbers.clear()
	show.number(led.actor, -1, 1)
	var n: PortFightShow.Number = show._numbers.back()
	var part := n.thing.part(1)
	tell("Miss: half its width to the left, no colour of a side", [n.thing.at.x, part.colours.has(PortFightShow.TONES[1])], [-35.0, false])
	for i in 20:
		show._tell(led, led.actor, {missed = true, damage = 0})
	tell("twenty more in one round: places taken", show._numbers.size() + show._later.size(), PortFightShow.PLACES)
	await rounds(120)


## 1229: the most HP by itself; losses and gains.
func _hp() -> void:
	var led := field.fight.led
	var t := _bar().thing
	var most := led.values.most_hp()
	var hp := int(led.values.record["hp"])
	led.values.record["hp_bonus"] = int(led.values.record["hp_bonus"]) + 40
	var runs := t.runs.size()
	await rounds(2)
	tell("40 more at most, no blow: the number, and nothing moves", [t.part(NUMBERS).number, t.runs.size()], [PortFlat.digits(hp, 4) + [10] + PortFlat.digits(most + 40, 4), runs])
	led.values.record["hp"] = hp - 10
	await rounds(2)
	tell("10 HP lost: a movement, the old HP behind", [t.runs.size() - runs, _seen(t, LOST), _bar().before], [1, true, hp])
	await rounds(30)
	led.values.record["hp"] = hp
	await rounds(2)
	tell("10 HP won: no movement", t.runs.size() - runs, 0)
	var b := field.fight_show._bars[1]
	var record := b.who.values.record
	record["hp"] = int(record["hp"]) - 10
	await rounds(3)
	record["hp"] = int(record["hp"]) + 5
	await rounds(2)
	tell("a companion: loss and gain play in the same place", b.thing.runs.keys().filter(func(k: int) -> bool: return k >= PortFightShow.CHANGES), [PortFightShow.CHANGES + int(b.usual.row)])
	await rounds(30)


## The one who is led has no HP left: the loss is played once, 0 stands there, gauge and blinking stay as they were (PlayerPage_Update).
func _fallen() -> void:
	var led := field.fight.led
	var me := led.actor as PortFighter
	var t := _bar().thing
	var hp := int(led.values.record["hp"])
	var gauge := me.gauge
	var volty := _bar().volty
	var runs := t.runs.size()
	led.values.record["hp"] = 0
	me.gauge = 80
	await rounds(3)
	tell("no HP: number, a movement, the old HP behind", [t.part(NUMBERS).number, t.runs.size() - runs, _bar().before], [PortFlat.digits(0, 4) + [10] + PortFlat.digits(led.values.most_hp(), 4), 1, hp])
	tell("no HP: gauge as before, nothing blinks", [_bar().volty, _bar().blinks], [volty, -1])
	await _snap("falls")
	await rounds(60)
	tell("a second later nothing moves", [t.runs.size() - runs, _bar().hp, _bar().volty], [0, 0, volty])
	await _snap("fallen")
	led.values.record["hp"] = hp
	me.gauge = gauge
	await rounds(30)
	tell("up again: HP and gauge", [_bar().hp, _bar().volty], [hp, int(gauge)])


## 1228: the name of a link.
func _link() -> void:
	var me := field.fight.led.actor as PortFighter
	me.gauge = 100
	await rounds(10)
	await _tap(JOY_BUTTON_DPAD_LEFT)
	await _tap(JOY_BUTTON_DPAD_LEFT)
	var show := field.fight_show
	tell("a link begins: it runs, its name is on the strip", [field.fight.links.leads(me), show.called.thing.part(2).text if show.called else ""], [LINK, field.link_choice.called(LINK)])
	await rounds(100)
	await _snap("link")
	await rounds(300)
	me.gauge = 100
	tell("400 rounds later both are there", [field.fight.links.leads(me), show.called != null], [LINK, true])
	await _tap(JOY_BUTTON_DPAD_LEFT)
	await _tap(JOY_BUTTON_DPAD_LEFT)
	await rounds(2)
	tell("ended: the link, its name", [field.fight.links.leads(me), show.called], [0, null])
	show.called = PortActionName.open(show.flat, "refused")
	show.called.of_link = true
	await rounds(2)
	tell("a link that did not begin: its name goes at once", show.called, null)
	await rounds(60)


## 1230: triangle, and out again.
func _menu() -> void:
	var show := field.fight_show
	show.called = PortActionName.open(show.flat, "name")
	show.called.run_out()
	await rounds(100)
	var old := _bar().thing
	await _tap(JOY_BUTTON_Y)
	for i in 60:
		await physics_frame
		if field.page:
			break
	tell("the menu is open", field.page is PortMenu, true)
	await rounds(60)
	field.page.act("no")
	for i in 60:
		await physics_frame
		if not field.page:
			break
	tell("closed: the bar is a new one and slides in, the companions' too", [_bar().thing != old, _bar().thing.runs.size() > 0, show._comes_in(show._bars[1])], [true, true, true])
	await _snap("comes")
	tell("the name has its time anew", show.called != null and show.called._left > PortActionName.STAYS - 10, true)
	await rounds(100)
	tell("after 100 rounds it stands", show.called != null, true)
	await _snap("in")
	await rounds(100)
	tell("and after 200 it is gone", show.called, null)


## 1231: the first four of the party in its order, the last of them at the right.
func _who() -> void:
	var show := field.fight_show
	var names := func() -> Array: return show._bars.slice(1).map(func(b: PortFightShow.Bar) -> int: return b.who.id)
	tell("bars of the party", names.call(), [2, 47, 3])
	field.state.party = [[1, 0], [5, 0], [3, 0], [2, 0], [47, 0]]
	show.come_in()
	tell("the party in another order", names.call(), [5, 3, 2])
	tell("and their rows", show._bars.slice(1).map(func(b: PortFightShow.Bar) -> int: return b.usual.row), [2, 1, 0])
	field._show_page(PortFightMenu.open(field))
	var m := field.page as PortFightMenu
	tell("the same in the lists of the menu", m._friends().map(func(f: PortFight.Fighter) -> int: return f.id), [1, 5, 3, 2])
	await rounds(20)
