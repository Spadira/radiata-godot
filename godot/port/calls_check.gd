extends SceneTree
## What is called out in a fight: calls_check.gd -- [FOLDER for pictures]. The leader's command and the answer, the mark in the bar, who comes first in the row,
## what cuts a call off, and the words after the fight.

const WHERE := "142:1020,1020"

var wrong := 0
var to := ""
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


## Saves what is on the screen, if a folder was given.
func picture(name_of: String) -> void:
	if to:
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(to.path_join(name_of + ".png"))


## The numbers of all calls in the row, the one that is heard first.
func numbers(c: PortCalls) -> Array:
	return c.row.map(func(x: PortCalls.Call) -> int: return x.number)


## Rounds until somebody has begun to say this.
func until(c: PortCalls, number: int, most := 400) -> int:
	for i in most:
		if c.heard >= 0 and c.row[0].number == number:
			return i
		rounds(1)
	return -1


## Begins a fight of Jack and three companions against two enemies in a room, `field.fight`.
func open() -> void:
	PortField.silent = true
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	await process_frame
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.set_physics_process(false)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	for who in [2, 47, 3]:
		field.state.party.append([who, 0])
	field.people.days.back = field.people.room
	field.people.days.fight = {room = WHERE.get_slice(":", 0).hex_to_int(), by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	var place := 160
	for who: String in WHERE.get_slice(":", 1).split(","):
		field.people.days.against(int(who), place - 160, PackedInt64Array([place, 20, 1]))
		place += 1
	field.people.days.fighting = true
	for i in 200:
		await physics_frame
		if field.fight:
			break
		rounds(1)


## The check from the first step to the last; it ends the program itself.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	to = args[0] if args else ""
	await open()
	var fight := field.fight
	var c := field.calls
	var data := field.data
	for f in fight.fighters:                             # nobody acts by himself
		(f.actor as PortFighter).brain = null
	var jack := fight.led.actor as PortFighter
	var ganz := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == 2)[0].actor as PortFighter
	var foe := fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side != 0)[0].actor as PortFighter
	rounds(30)
	# the bars come in anew behind a volty attack, to the same places
	var show := field.fight_show
	var spots := func() -> Array: return show._bars.map(func(b: PortFightShow.Bar) -> Vector2: return b.thing.part(1 if not b.usual.has("row") else int(b.usual.row) + 1).at)
	var stood: Array = spots.call()
	show.make_way(true)
	rounds(20)
	show.make_way(false)
	var comes: Array = spots.call()
	rounds(30)
	tell("the bars slide in from outside to where they were", [comes != stood, spots.call()], [true, stood])
	# a command: said, then carried out, then answered
	jack.gauge = 100
	var all := fight.fighters.map(func(f: PortFight.Fighter) -> PortFighter: return f.actor)
	tell("a command is given", jack.orders.start(PortOrders.BACKUP, null, jack, all), true)
	var called := until(c, PortOrders.BACKUP)
	tell("it is called out", called >= 0 and called <= 2, true)
	tell("the words", c.log[-1], [1, 3, "Provide backup!"])
	rounds(40)
	await picture("fmenu_call")
	tell("it does not hold yet", jack.orders.giving, PortOrders.BACKUP)
	rounds(82)
	tell("after two seconds it does", jack.orders.giving, -1)
	var answer := until(c, PortCalls.YES, 90)
	tell("somebody says yes, after a second", answer >= 0 and answer <= 62, true)
	print("       ", c.log[-1], " after ", answer)
	rounds(30)
	await picture("fmenu_answer")
	var marks := field.fight_show._bars.filter(func(b: PortFightShow.Bar) -> bool: return b.told > 0).size()
	tell("the mark in each bar", marks, 3)
	rounds(300)
	tell("the marks are gone", field.fight_show._bars.filter(func(b: PortFightShow.Bar) -> bool: return b.told > 0).size(), 0)
	tell("nothing is said any more", [c.heard, c.message.up, numbers(c)], [-1.0, false, []])
	# who comes first, and what is thrown away
	c._pause = 1000
	ganz.calls_out(PortCalls.LONG)
	ganz.calls_out(PortCalls.DANGER)
	tell("the more important one comes first", numbers(c), [PortCalls.DANGER, PortCalls.LONG])
	tell("the same again is not taken", ganz.calls_out(PortCalls.LONG), false)
	tell("now or never: refused", ganz.calls_out(PortCalls.BEATEN), false)
	tell("enemies say nothing", foe.calls_out(PortCalls.LONG), false)
	c.end_all()
	ganz.silence = 1
	tell("told to be silent", ganz.calls_out(PortCalls.LONG), false)
	ganz.silence = 0
	# ill
	rounds(70)
	ganz.effects.fall_ill(PortEffects.POISONED, PortEffects.SURELY_FOREVER)
	tell("he says that he is ill", until(c, PortCalls.ILL_FROM + PortEffects.POISONED) >= 0, true)
	print("       ", c.log[-1])
	var his := field.fight_show._bars.filter(func(b: PortFightShow.Bar) -> bool: return b.who.actor == ganz)[0] as PortFightShow.Bar
	tell("the picture of it at his face", his.badge.part(2).cut if his.badge else null, Vector2(416, 0))
	rounds(200)
	ganz.effects.cure()
	rounds(1)
	tell("and gone with it", his.badge, null)
	var sheet := his.thing.part(int(his.usual.row) + PortFightShow.OUT_OF_IT)
	var lit := sheet.bits & PortFlat.HIDDEN != 0
	ganz.gone = true
	rounds(1)
	tell("his face is dark only while he is out", [lit, sheet.bits & PortFlat.HIDDEN == 0], [true, true])
	ganz.gone = false
	c.end_all()
	ganz.calls_out(PortCalls.ILL_FROM + PortEffects.POISONED)
	rounds(80)
	tell("what is not true any more is not said", [c.heard, numbers(c)], [-1.0, []])
	# little is left, and somebody cares
	c.end_all()
	ganz.effects.lose(int(ganz.values.record["hp"]) - 3)
	tell("little is left of him", until(c, PortCalls.DANGER) >= 0, true)
	tell("another one cares", until(c, PortCalls.CARES, 300) >= 0, true)
	print("       ", c.log.slice(-2))
	# something is stolen from Jack
	c.end_all()
	var loot := range(1, 1000).filter(func(n: int) -> bool: return not PortBag.important(data, n) and int(PortBag.thing(data, n).get("word", 0)) & PortTheft.CAN_BE != 0)[0] as int
	field.state.things[1] = {loot: 1}
	var chance := PortHarm.luck
	PortHarm.luck = func() -> float: return 0.9          # a throw with which the theft succeeds
	jack.effects.start([PortEffects.FROM_STRIKER << 12 | 21, 0, 9.0], foe)
	PortHarm.luck = chance
	tell("he says that he was robbed", until(c, PortCalls.ROBBED, 200) >= 0, true)
	tell("and of what", (c.log[-1][2] as String).contains(PortBag.thing(data, loot)["name"]), true)
	print("       ", c.log[-1])
	tell("it is noted until he has said so", jack.stolen, [loot])
	c.end_all()
	tell("and not behind it", jack.stolen, [])
	tell("the last item number remains in the first slot", jack.last_stolen, loot)
	rounds(70)
	# who has no words for something begins all the same: what he has stolen is struck from the list
	jack.stolen.assign([loot, loot + 1])
	jack.calls_out(PortCalls.STOLE)
	rounds(5)
	tell("he has no words for his own theft, and it is struck from the list", [jack.stolen, numbers(c), c._pause > 0], [[loot + 1], [], true])
	jack.stolen.clear()
	# the page of the four links
	field.link_choice.up = 100
	var shut := c.can(jack, PortCalls.CRY)
	field.link_choice.up = 0
	tell("nobody begins while the page of the links is open", [shut, c.can(jack, PortCalls.CRY)], [false, true])
	# one that still waits is dropped: the message on the screen goes, if it was the first
	c.end_all()
	c._pause = 1000
	jack.calls_out(PortCalls.LONG)
	jack.calls_out(PortCalls.CARES)
	var first := numbers(c)
	c.message.up = true
	c.take_back(jack, first[1])
	var stays := c.message.up
	c.take_back(jack, first[0])
	tell("the message on the screen after the second and the first of the row are dropped", [stays, c.message.up], [true, false])
	# a picture that fades goes at once with the next cut
	c.end_all()
	jack.calls_out(PortCalls.LONG)
	until(c, PortCalls.LONG)
	rounds(3)
	c.end_heard()
	var fades := c._busts.shows(jack.id)
	c.end_heard(true)
	tell("a picture that fades, before and after everything is cut off at once", [fades, c._busts.shows(jack.id), c._drawn], [true, false, null])
	rounds(70)
	# the menu cuts it off
	rounds(5)
	field.page = null
	c.end_heard(true)
	tell("cut off at once", [c.message.up, c._drawn], [false, null])
	c.over(true)
	rounds(2)
	tell("and the word after the fight", c.log[-1][1] in [PortCalls.WON, PortCalls.HARD_WON, PortCalls.ILL_WON], true)
	print("       ", c.log[-1])
	print("calls_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
