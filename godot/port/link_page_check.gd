extends SceneTree
## The page of the four links in a fight: link_page_check.gd -- [FOLDER for a picture]. What its papers say for a link that is possible, one that is not, an empty button
## and one that runs, and that it closes by itself after three seconds.

const FIRST := 0x6b3               # flags: the four links of the buttons, 8 each

var wrong := 0
var field: PortField


## The engine calls it at the start.
func _initialize() -> void:
	_go.call_deferred()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, got: Variant, want: Variant) -> void:
	var right: bool = typeof(got) == typeof(want) and got == want
	wrong += int(not right)
	print("%s  %s: %s%s" % ["right" if right else "WRONG", what, got, "" if right else ", should be %s" % [want]])


## Lets so many rounds of 1/60 s go by at once.
func rounds(n: int) -> void:
	for i in n:
		field._physics_process(1 / 60.0)


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	PortField.silent = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	for who in [2, 47, 3]:
		field.state.party.append([who, 0])
	field.state.set_flag(FIRST, 7, 1)                    # left, above and right; below stays empty
	field.state.set_flag(FIRST + 8, 7, 3)
	field.state.set_flag(FIRST + 16, 7, 9)
	for n in [1, 3, 9]:
		field.state.flags[PortLinks.KNOWN + n] = 1
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.USUAL, order = []}
	field.people.days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	rounds(2)
	for f in field.fight.fighters:                       # nobody acts by himself
		(f.actor as PortFighter).brain = null
	rounds(60)
	var c := field.link_choice
	var me := field.fight.led.actor as PortFighter
	me.gauge = 100
	tell("before the lesson about links it stays shut", c.may_open(), false)
	field.state.flags[PortLinkChoice.LOCK] = 0
	tell("it may open", c.may_open(), true)
	c.up = PortLinkChoice.OPEN
	rounds(20)
	var on := func(i: int) -> String: return c._page.part(PortLinkChoice.NAMES + i).text
	var crossed := func(i: int) -> bool: return c._page.part(PortLinkChoice.CROSSES + i).bits & PortFlat.HIDDEN == 0
	tell("the papers are up", c._page != null and not c._box.visible, true)
	if c._page:
		tell("left, above, right, below", range(4).map(on), [c.called(1), c.called(3), c.called(9), PortLinkChoice.NONE])
		var may := func(i: int) -> bool: return not field.fight.links.can(me, [1, 3, 9][i], field.fight.fighters.map(func(f: PortFight.Fighter) -> PortFighter: return f.actor)).is_empty()
		tell("crosses where a link is not possible", range(4).map(crossed), [not may.call(0), not may.call(1), not may.call(2), false])
	var args := OS.get_cmdline_user_args()
	if args:
		for i in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(args[0].path_join("fmenu_links.png"))
	rounds(PortLinkChoice.OPEN)
	tell("gone after three seconds", c._page == null, true)
	_while_a_thing_is_used(c, me)
	_makes_room(c)
	_bars_go_on()
	_goes_with_the_fight(c)
	print("link_page_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## The page opens while he uses a thing, but no link can be begun then (BattleMenu_MayOpenLinks, Fighter_CanLink).
func _while_a_thing_is_used(c: PortLinkChoice, me: PortFighter) -> void:
	var f := field.fight
	for i in 300:
		if me.state() == 1:
			break
		rounds(1)
	f.thing = PortFightThing.open(f, 823, me, me)
	tell("uses a thing: the page may open", [f.thing != null, c.may_open()], [true, true])
	var all := f.fighters.map(func(o: PortFight.Fighter) -> PortFighter: return o.actor)
	var began := c._possible(me, 1, all)
	f.thing = null
	tell("link 1 while he uses it, and without", [began, c._possible(me, 1, all)], [false, not f.links.can(me, 1, all).is_empty()])


## The page goes when another one is led (order 3ed).
func _makes_room(c: PortLinkChoice) -> void:
	c.up = PortLinkChoice.OPEN
	rounds(5)
	var was := c._page != null
	field.fight.played.handed = true
	rounds(2)
	tell("the page is up; another one is led", [was, c._page != null], [true, false])


## The bars go on while the menu is open (BattleMenu_HoldScreen).
func _bars_go_on() -> void:
	field.state.flags[PortFightMenu.COMMANDS] = 1
	field.state.flags[PortFightMenu.LEARNED + 1] = 1
	var b: PortFightShow.Bar = field.fight_show._bars[0]
	var m := PortFightMenu.open(field)
	field.add_child(m)
	b.thing.runs.clear()
	var place := b.thing.begin(PortFightShow.VOLTY[0])
	var look := m.picture as PortLookFight
	if look:
		for i in 3:
			look.step()
	tell("rounds a movement in the bar has gone on with the menu open", (b.thing.runs[place] as PortFlat.Run).time if look and b.thing.runs.has(place) else -1.0, 3.0)
	m.free()


## The fight is decided: the page goes at once (StatusPage_Update).
func _goes_with_the_fight(c: PortLinkChoice) -> void:
	c.up = PortLinkChoice.OPEN
	rounds(5)
	var was := c._page != null
	field._talk = true                                   # for tests: it counts as won
	for i in 200:
		if field.showing:
			break
		rounds(1)
	tell("the page is up; the fight is decided", [was, field.showing != null, c._page != null], [true, true, false])
