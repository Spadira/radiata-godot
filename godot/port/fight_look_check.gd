extends SceneTree
## The menu in a fight as it is drawn, in a real fight:  -s port/fight_look_check.gd -- [FOLDER for pictures]
## Every step has its picture and a place of the hand for each line; the longest names and explanations stay on the paper; the strip with the name goes away by itself.

const THINGS := {823: 2, 829: 1, 837: 1, 838: 2}  # thing -> how many are in the bag

var field: PortField  # the game that runs
var folder := ""  # for pictures, "" = none
var wrong := 0  # how many tests failed


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result: what is, and what it should be. Counts the wrong ones.
func tell(what: String, here: Variant, there: Variant) -> void:
	wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## Checks the open page: each line has a place for the hand, and no text runs out of its paper. Saves a picture if a folder was given.
func _snap(name: String) -> void:
	for i in 3 if name.begins_with("each") else 40:
		await process_frame
	var m := field.page as PortFightMenu
	if m:
		var p := m.picture as PortLookFight
		tell(name + ": lines without a place for the hand", range(m.list.first, mini(m.list.first + m.list.shown, m.list.texts.size())).filter(func(i: int) -> bool: return not p.spots.has(i)), [])
		var half := p.size.x / p.unit().x / 2
		for t in p.things:
			for q: PortFlat.Piece in t.pieces:
				if q.text and not t.leaves:
					var widest := 0.0
					for l in q.text.split("\n"):
						widest = maxf(widest, p.wide(l, q.scale.x))
					var from := q.at.x + t.at.x + p.outwards(t.side)
					if from + widest > (half if from > 0 else 0.0) + 0.5 or q.text.split("\n").size() > 4:
						tell("%s: '%s' runs out of the paper" % [name, q.text], from + widest, half)
	if folder and not name.begins_with("each"):
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(folder.path_join("fmenu_%s.png" % name))


## What the buttons would say, several with commas between them ("down,yes"), with four pictures after each.
func _press(what: String) -> void:
	for one in what.split(",", false):
		if field.page:
			field.page.act(one)
		for i in 4:
			await process_frame


## Opens the menu as soon as it may, five seconds at most.
func _open() -> void:
	for i in 300:
		if PortFightMenu.may_open(field):
			break
		await physics_frame
	field._show_page(PortFightMenu.open(field))


## Goes through every step of the menu: few entries, as many as possible, none.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	folder = args[0] if args else ""
	PortField.silent = true
	await process_frame
	if DisplayServer.get_name() == "headless":             # without a window the picture would be a square, and its half too narrow for the names; only now, the first frame sets the size back
		root.size = Vector2i(PortFlat.COLUMNS, PortFlat.LINES)
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortPage.look(data, Mods.new("", false))
	field = PortField.new()
	field.fights = true
	field.state.clock = 12 * PortState.HOUR
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	field.hand_out()
	var state := field.state
	state.party = [[2, 0], [47, 0]]
	state.things[1].merge(THINGS, true)
	for n: int in [PortFightMenu.COMMANDS, PortFightMenu.LEARNED + 1, PortFightMenu.LEARNED + 2, PortFightMenu.LEARNED + 3, PortFightMenu.LEARNED + 8]:
		state.flags[n] = 1
	var days := field.people.days
	days.back = field.people.room
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	for i in 3:
		days.against(1020, i, PackedInt64Array([160 + i, 20, 1]))
	days.fighting = true
	while not field.fight:
		await process_frame
	for f in field.fight.fighters:                       # they only stand there
		(f.actor as PortFighter).brain = null
	for i in 60:
		await physics_frame
	var jack := field.fight.led.actor as PortFighter
	jack.gauge = 30
	jack.target = field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor
	await _open()
	await _snap("whom")
	var look: PortLook = (field.page as PortFightMenu).picture
	tell("the quill has its picture", look._sheet(look.hand.part(5), look.hand.part(5).kind, look.hand.part(5).palette) != null and not look.hand.part(5).bits & PortFlat.HIDDEN, true)
	await _press("yes")
	await _snap("command")
	await _press("down,down,yes")
	await _snap("about")
	tell("the strip has its name", field.fight_show.called != null, true)
	await _press("yes")
	for i in 20:
		await process_frame
	await _snap("given")
	for i in 200:
		await physics_frame
	tell("and is gone after three seconds", field.fight_show.called, null)
	await _open()
	await _press("L1")
	await _snap("things")
	await _press("yes")
	await _snap("use")
	await _press("no,no")
	tell("back: a new list of people", (field.page as PortFightMenu).step, PortFightMenu.TO_WHOM)
	await _press("no")
	tell("closed", field.page, null)
	await _snap("closed")
	# as much as there can be; the numbers without a command still have a Japanese note for a name, and no book teaches them
	for n in range(1, 31):
		if PortFightMenu.said_of(data, n)[1] and (PortFightMenu.said_of(data, n)[0] as String).unicode_at(0) < 0x3000:
			state.flags[PortFightMenu.LEARNED + n] = 1
	for n: String in field.fight.data.things:
		if int(field.fight.data.thing(int(n)).get("bits", 0)) >> 1 & 2:
			state.things[1][int(n)] = 99
	await _open()
	await _press("up,yes")
	for i in (field.page as PortFightMenu).list.texts.size():
		await _snap("all_%d" % i if i in [0, 9] else "each command")
		await _press("down")
	await _press("no,L1")
	for i in (field.page as PortFightMenu).list.texts.size():
		await _snap("many_%d" % i if i in [0, 9] else "each thing")
		await _press("down")
	# none at all
	state.things[1] = {}
	for n: int in range(1, 31):
		state.flags[PortFightMenu.LEARNED + n] = 0
	await _press("L1")
	await _open()
	await _snap("nothing known")
	await _press("yes")
	await _snap("no command")
	await _press("no,L1")
	await _snap("no thing")
	print("fight_look_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
