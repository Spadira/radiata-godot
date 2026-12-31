extends SceneTree
## Fights as sheets of moving pictures, to look for what is not there, stays behind, sits in the wrong place or comes at the wrong time. Needs a window:
##   -s port/fight_film.gd -- FOLDER CHAPTERS          chapters with commas: links, links=1/2/3, ends, page, ailments, ailments=1/2, things, guards, spells, lost
## links: every link of a party by the direction buttons, from the page of links to its end, with one of its members falling on the way.
## ends: every link again, struck while all stand on their places, and ended by its own button.
## page: the page of the pause menu that lays a link on a direction button, its places, and the big page of one link.
## ailments: each twice on the leader, a companion and an enemy; the first time it ends by time, the second time by a cure or by a defeat.
## things: what is eaten, drunk and thrown, the page about an enemy, who is brought back, and running away. guards: guarding, a broken guard, falls and getting up.
## spells: another one leads, a spell grows, healing under the arrow. lost: "Game Over".
## A picture is the whole view; with close views, one beside the other, whoever the chapter is about. film.txt says for each picture when it was and what everybody does.

const PAD := 7                     # number of the made-up controller
const FIRST := 0x6b3               # flags: the four links of the buttons, 8 each
const WAYS := [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN]
const WHOLE := Vector2i(480, 270)  # a picture on the sheet
const CLOSE := 270                 # a close view, square
const ROWS := 6
const MAGE := 8                    # knows spells and a healing
const HELPER := 200                # heals whoever the arrow stands over
const FOE := 180                   # a person, so that every ailment has all its movements
const CREATURE := 1020
const LINK_NAMES := ["", "wave", "box", "line", "guard", "circle", "wide", "arrow", "kamikaze", "square", "attack"]
const ILL_NAMES := ["", "paralyzed", "confused", "frozen", "blazing", "petrified", "poisoned", "bound", "blind", "cursed"]

var field: PortField               # the game
var _data := ""  # folder of the converted data
var _out := ""  # where the sheets go
var _text: FileAccess  # film.txt
var _eyes: Array[Camera3D] = []  # cameras of the close views
var _views: Array[SubViewport] = []  # and what they see
var _about: Array[PortFighter] = []  # whom they follow
var _name := ""  # of the sheets
var _sheet: Image  # that is being filled
var _cells := 0  # pictures on it
var _sheets := 0  # finished, of this name
var _round := 0  # rounds since the fight began
var _keeps := {}  # fighter -> HP he is kept at


## The engine calls it at the start.
func _initialize() -> void:
	_go()


## All chapters that are asked for; ends the program itself.
func _go() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	_data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_out = args[0]
	_text = FileAccess.open(_out.path_join("film_%s.txt" % args[1].validate_filename().replace(",", "_")), FileAccess.WRITE)
	PortField.silent = true
	for i in 3:
		var view := SubViewport.new()
		view.size = Vector2i(CLOSE, CLOSE)
		view.world_3d = root.world_3d
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var eye := Camera3D.new()
		eye.fov = 40
		view.add_child(eye)
		root.add_child(view)
		_views.append(view)
		_eyes.append(eye)
	for x in args[1].split(","):
		var those := Array(x.get_slice("=", 1).split("/")).map(func(n: String) -> int: return int(n)) if "=" in x else []
		match x.get_slice("=", 0):
			"links": await _links(those if those else range(1, 11))
			"ends": await _links(those if those else range(1, 11), true)
			"page": await _page()
			"ailments": await _ailments(those if those else range(1, 10))
			"things": await _things()
			"guards": await _guards()
			"spells": await _spells()
			"lost": await _lost()
	print("fight_film: done")
	OS.kill(OS.get_process_id())


# ---- the fight

## A fight of this party against these; at the start everybody has all his HP and nobody loses any.
func _fight(party: Array, foes: Array, where := 0x142, rules := PortFightEnd.USUAL) -> void:
	if field:
		_about = []
		field.queue_free()
		await process_frame
		await process_frame
	seed(1)
	field = PortField.new()
	field.fights = true
	root.add_child(field)
	field.start(_data, Mods.new("", false), "a3", 1)
	field.state.clock = 12 * PortState.HOUR
	field.hand_out()
	var s := field.state
	s.party.clear()
	for who: int in party:
		s.party.append([who, 0])
		var r := PortRecords.of(s, _data, who)
		if int(r["level"]) < 40:
			PortRecords.give(s, _data, who, PortRecords.needs(_data, int(r["curve"]), 40) - int(r["experience"]))
	s.set_flag(PortLinkChoice.LOCK, 1, 0)
	field.people.days.back = field.people.room
	field.people.days.fight = {room = where, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = rules, order = []}
	for i in foes.size():
		field.people.days.against(foes[i], i, PackedInt64Array([160 + i, 20, 1]))
	field.people.days.fighting = true
	while not field.fight:
		await process_frame
	_round = 0
	_keeps.clear()
	for f in field.fight.fighters:
		f.actor.unhurt = true
	await _rounds(200)


## So many rounds of the whole game; whoever is kept gets his HP back.
func _rounds(n: int) -> void:
	for i in n:
		await process_frame
		_round += 1


## The fighters of one side.
func _side(which: int) -> Array:
	return field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == which).map(func(f: PortFight.Fighter) -> PortFighter: return f.actor)


## The fighter with this number.
func _of(who: int) -> PortFighter:
	for f in field.fight.fighters:
		if f.id == who and f.copy == 0:
			return f.actor
	return null


## Everybody is well, has all his HP and gauge, and nobody is out of the fight.
func _fresh() -> void:
	for f in field.fight.fighters:
		var a := f.actor as PortFighter
		if a.defeated:
			for i in 600:
				if not a.shown:
					break
				await _rounds(1)
			field.fight.bring_back(f)
			await _rounds(60)
			if a.defeated:                               # an enemy, whom nothing of the game brings back
				a.come_back(100)
				await _rounds(60)
		a.unhurt = true
		a.values.record["hp"] = a.values.most_hp()
		a.gauge = 100
		if a.effects.ailment:
			a.effects.cure()


## A button of the controller goes down and up.
func _tap(b: JoyButton) -> void:
	_press(b, true)
	await _rounds(1)
	_press(b, false)
	await _rounds(1)


## It goes down, or up.
func _press(b: JoyButton, on: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	e.pressed = on
	e.device = PAD
	Input.parse_input_event(e)
	Input.flush_buffered_events()


# ---- the pictures

## The next pictures belong to this; whom the close views follow.
func _call(name: String, about: Array = []) -> void:
	_end_sheet()
	_name = name
	_sheets = 0
	_about.assign(about)
	_text.store_line("=== %s%s" % [name, "".join(about.map(func(a: PortFighter) -> String: return " | %d" % a.id))])


## So many pictures, one each `every` rounds. note: what happens.
func _film(pictures: int, every: int, note := "") -> void:
	for i in pictures:
		await _picture(note if i == 0 else "")
		await _rounds(every)


## One picture. The camera of a close view stands on the side of the game's camera, so that what always faces that one is seen as there.
func _picture(note := "") -> void:
	var camera := root.get_camera_3d()
	for i in _about.size():
		var a := _about[i]
		var middle := Vector3(a.at.x, -a.at.y + 90, -a.at.z) * 0.01
		if not a._is.is_empty():
			middle = Vector3(a._is[0].origin.x, middle.y, a._is[0].origin.z)
		var back := (camera.global_position - middle).normalized()
		_eyes[i].look_at_from_position(middle + back * 3.6, middle)
		_views[i].render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var large := Vector2i(WHOLE.x + CLOSE * _about.size(), WHOLE.y) if _about else WHOLE
	var columns := 1 if _about else 3
	if not _sheet:
		_sheet = Image.create(large.x * columns, large.y * ROWS, false, Image.FORMAT_RGB8)
	var at := Vector2i(_cells % columns * large.x, _cells / columns * large.y)
	var p := root.get_texture().get_image()
	p.convert(Image.FORMAT_RGB8)
	p.resize(WHOLE.x, WHOLE.y, Image.INTERPOLATE_BILINEAR)
	_sheet.blit_rect(p, Rect2i(Vector2i.ZERO, WHOLE), at)
	for i in _about.size():
		var q := _views[i].get_texture().get_image()
		q.convert(Image.FORMAT_RGB8)
		_sheet.blit_rect(q, Rect2i(0, 0, CLOSE, CLOSE), at + Vector2i(WHOLE.x + CLOSE * i, 0))
	_text.store_line("%s_%02d %02d  round %d %s%s" % [_name, _sheets, _cells + 1, _round, note, _everybody()])
	_text.flush()
	_cells += 1
	if _cells == columns * ROWS:
		_end_sheet()


## What everybody does: place, movement, HP, ailment and rounds left, step of the link and signs that are up.
func _everybody() -> String:
	var g := field.fight
	if not g:
		return " no fight"
	var out := ""
	for f in g.fighters:
		var a := f.actor as PortFighter
		out += " | %d%s at %d,%d,%d m%d.%d s%d hp%d" % [f.id, "" if a.shown else " HIDDEN", a.at.x, a.at.y, a.at.z, a.moves.now, a.moves.time, a.state(), int(a.values.record["hp"])]
		if a.effects.ailment:
			out += " ill%d %.0f" % [a.effects.ailment, a.effects.left]
		if a.clear < 1:
			out += " clear%.2f" % a.clear
	for l in g.links.all:
		out += " || link %d step %d time %.0f" % [l.number, l.step, l.time]
	return out


## The sheet is full, or the next name begins.
func _end_sheet() -> void:
	if _sheet:
		_sheet.save_jpg(_out.path_join("%s_%02d.jpg" % [_name, _sheets]), 0.88)
		_sheets += 1
	_sheet = null
	_cells = 0


# ---- the chapters

## Every link: page, gathering, sign, a walk, a blow and a member who falls; or with `ends` a blow from where they stand, a walk, and its own button again.
func _links(those: Array, ends := false) -> void:
	await _fight([1, 2, 47, 3], [CREATURE, CREATURE])
	var jack := _of(1)
	var last := [2, 47, 3]
	for n: int in those:
		field.state.set_flag(FIRST, 7, n)
		field.state.flags[PortLinks.KNOWN + n] = 1
		await _fresh()
		await _rounds(60)
		_call(("ends" if ends else "link") + "_%02d_%s" % [n, LINK_NAMES[n]])
		for i in 100:                                    # nobody begins one while he is struck
			if field.fight.links.can(jack, n, _side(0)):
				break
			await _rounds(5)
		await _tap(WAYS[0])
		await _rounds(6)
		await _picture("the page")
		await _tap(WAYS[0])
		_text.store_line("    begun: %d" % field.fight.links.leads(jack))
		var running := false
		for i in 30:
			await _picture("they gather" if i == 0 else "")
			await _rounds(12)
			running = field.fight.links.all.any(func(l: PortLinks.Link) -> bool: return l.step >= 3)
			if running or not field.fight.links.leads(jack):
				break
		if ends:
			await _rounds(70)                            # all have come to their places
			field.fight.strike = true
			await _film(14, 12, "he strikes")
			field.hand = Vector2(-0.6, 1)
			await _film(4, 20, "he walks")
			field.hand = Vector2.INF
			await _tap(WAYS[0])
			await _tap(WAYS[0])
			await _film(6, 10, "ended by its button; still leads %d" % field.fight.links.leads(jack))
			continue
		await _film(3, 15, "it runs")
		field.hand = Vector2(0.6, 1)
		await _film(3, 20, "he walks")
		field.hand = Vector2.INF
		for i in 60:
			if jack.can_attack():
				break
			await _rounds(2)
		field.fight.strike = true
		await _film(9, 14, "he strikes")
		var who := _of(last[n % 3])
		who.unhurt = false
		who.values.record["hp"] = 0
		who.die()
		await _film(9, 16, "%d falls" % who.id)
	_end_sheet()


## The page that lays a link on a button: the list, the places, the big page; then the link itself from there, asked for with X on the keyboard.
func _page() -> void:
	await _fight([1, 2, 47, 3], [CREATURE])
	_call("page")
	for n in range(1, 11):
		field.state.flags[PortLinksPage.KNOWN + n] = 1
	var p := PortLinksPage.open(field)
	field._show_page(p)
	for what: String in ["", "up", "yes", "down", "down", "square", "no", "yes", "yes", "down", "yes", "down", "yes"]:
		if what:
			var top: PortPage = p
			while top.above:
				top = top.above
			top.act(what)
		await _film(1, 45 if what == "square" else 20, what)
		if what == "square":                              # the big page needs its time to slide in
			await _film(2, 10, "it is open")
	p.close(null)
	field.page = null
	await _fresh()
	await _rounds(10)
	var e := InputEventKey.new()
	e.keycode = PortLinkChoice.KEY
	e.physical_keycode = PortLinkChoice.KEY
	e.pressed = true
	Input.parse_input_event(e)
	await _film(2, 10, "X; the page is open for %d rounds" % field.fight_links.up if "fight_links" in field else "X")
	await _tap(WAYS[1])
	await _film(8, 14, "up")
	_end_sheet()


## Each ailment on three at once, twice.
func _ailments(those: Array) -> void:
	await _fight([1, 2], [FOE, CREATURE])
	var three := [_of(1), _of(2), _of(FOE)]
	for f in field.fight.fighters:                       # nobody strikes: a blow would wake them
		field.fight.forbidden = 1
		if f.side == 1 or f.id == 2:
			f.actor.brain = null
	for n: int in those:
		await _fresh()
		await _rounds(40)
		_call("ill_%d_%s" % [n, ILL_NAMES[n]], three)
		for again in 2:
			await _picture("before")
			for a: PortFighter in three:
				a.effects.fall_ill(n, -1.0)
			field.hand = Vector2(0.5, 1)
			await _film(3, 3, "ill, time %d" % (again + 1))
			await _film(2, 9)
			await _film(3, 30)
			field.hand = Vector2.INF
			if again == 0:
				for a: PortFighter in three:
					a.effects.left = 1.0
				await _film(5, 9, "ends by time")
			else:
				three[0].effects.cure()
				var falls: PortFighter = three[1 + n % 2]
				three[2 - n % 2].effects.cure()
				falls.unhurt = false
				falls.values.record["hp"] = 0
				falls.die()
				await _film(6, 12, "cured, and %d is defeated" % falls.id)
				await _film(3, 60)
	_end_sheet()


## What is used: each thing with whom it is for.
func _things() -> void:
	await _fight([1, 2], [FOE, CREATURE])
	var jack := _of(1)
	var friend := _of(2)
	var foe := _of(FOE)
	for a: PortFighter in field.fight.fighters.map(func(f: PortFight.Fighter) -> PortFighter: return f.actor).filter(func(a: PortFighter) -> bool: return a != jack):
		a.brain = null
	for x: Array in [[823, friend, "herb"], [838, jack, "cure"], [829, null, "stone_chip"], [852, jack, "pills"], [861, foe, "powder"], [864, foe, "stone_powder"], [867, foe, "analysis"], [868, friend, "nectar"], [866, null, "flee"]]:
		await _fresh()
		for a: PortFighter in [jack, friend]:
			a.values.record["hp"] = 50
		_call("thing_%d_%s" % [x[0], x[2]], [jack, x[1] if x[1] and x[1] != jack else friend])
		if x[0] == 838:
			jack.effects.fall_ill(PortEffects.PARALYZED, -1.0)
			await _rounds(80)
		elif x[0] == 868:
			friend.unhurt = false
			friend.values.record["hp"] = 0
			friend.die()
			await _film(6, 30, "he falls")
			while friend.shown:
				await _rounds(5)
		for i in 100:
			field.fight.thing = PortFightThing.open(field.fight, x[0], jack, x[1])
			if field.fight.thing:
				break
			await _rounds(5)
		_text.store_line("    used: %s" % (field.fight.thing != null))
		await _film(12, 12, "used")
		if x[0] == PortThingShow.ANALYSIS:
			await _film(6, 30, "its page: %s" % (field.fight.card != null))
			await _tap(JOY_BUTTON_B)
			await _film(4, 10, "circle; page %s" % (field.fight.card != null))
		else:
			await _film(6, 25)
		if x[0] == 866:
			for i in 12:
				await _picture("page of the end %s" % (field.showing != null))
				await _rounds(25)
				field._talk = i > 6 and field.showing != null
	_end_sheet()


## Guarding, a guard that breaks, one who lures, falls and getting up, a defeat that a friend survives.
func _guards() -> void:
	await _fight([1, 2], [FOE])
	var jack := _of(1)
	var friend := _of(2)
	var foe := _of(FOE)
	friend.brain = null
	foe.brain = null
	var attack: Dictionary = {}
	for k: String in foe.blows.attacks:
		if foe.blows.attacks[k]["hits"] and int(foe.blows.attacks[k]["kind"]) == 0:
			attack = foe.blows.attacks[k]
			break
	var breaks: Dictionary = attack["hits"][0].duplicate()
	breaks["bits"] = PortHarm.BREAKS | PortHarm.SURE
	var plain: Dictionary = breaks.duplicate()
	plain["bits"] = PortHarm.SURE
	for x: Array in [["guard", plain], ["guard_broken", breaks]]:
		await _fresh()
		_call(x[0], [jack, foe])
		foe.at = jack.at + Vector3(sin(jack.heading), 0, cos(jack.heading)) * 130
		foe.heading = jack.heading + PI
		field.hand_guards = true
		await _film(3, 10, "holds cross")
		jack.take(foe, x[1], attack)
		await _film(7, 6, "struck")
		field.hand_guards = false
		await _film(4, 12, "let go")
	for x: Array in [["falls_ahead", true], ["falls_back", false]]:
		await _fresh()
		_call(x[0], [jack, friend, foe])
		for a: PortFighter in [jack, friend, foe]:
			a.throw_down(x[1])
		await _film(12, 12, "thrown down")
	_end_sheet()
	await _fresh()
	_call("lure", [friend, foe])
	friend.opens_guard()
	foe.opens_guard()
	await _film(12, 8, "open their guard")
	_end_sheet()


## L2 and R2 hand the lead on, circle held lets a spell grow, L3 heals.
func _spells() -> void:
	await _fight([1, MAGE, HELPER], [CREATURE, CREATURE])
	var mage := _of(MAGE)
	var helper := _of(HELPER)
	var jack := _of(1)
	var p := field.fight.played
	_call("lead", [jack, mage, helper])
	for who: PortFighter in [mage, helper]:
		for i in 4:
			if field.fight.led.actor == who:
				break
			p.shoulder = 1
			await _film(4, 8, "R2")
		_text.store_line("    leads: %d" % field.fight.led.id)
		if who == mage:
			_call("charge", [mage, field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side == 1)[0].actor])
			for k in 2:
				for i in 200:
					if PortPlayed._can(mage):
						break
					await _rounds(3)
				_press(JOY_BUTTON_B, true)
				await _film(14 if k == 0 else 5, 12, "holds circle: %s" % [p.log.slice(-1)])
				_press(JOY_BUTTON_B, false)
				await _film(12, 14, "lets go, grown %.2f" % p.factor())
	_call("heal", [helper, jack, mage])
	jack.values.record["hp"] = 60
	mage.values.record["hp"] = 90
	for i in 200:
		if PortPlayed._can(helper):
			break
		await _rounds(3)
	p.asks_help = 1
	await _film(6, 12, "L3")
	field._side_way = 1
	await _film(16, 14, "right: %s" % [p.log.slice(-1)])
	_end_sheet()


## The leader has 1 HP; the fight is lost.
func _lost() -> void:
	await _fight([1, 2], [FOE, CREATURE], 0x142, PortFightEnd.WILD)      # a duel that is lost only brings him home
	_call("lost")
	var jack := _of(1)
	jack.unhurt = false
	jack.values.record["hp"] = 1
	jack.values.record["def"] = 0
	field.fight.forbidden = 0xffff
	for i in 200:
		if jack.defeated:
			break
		await _rounds(6)
	field.ended.connect(func() -> void: _text.store_line("    the title is asked for in round %d" % _round))
	await _film(54, 20, "defeated: %s" % jack.defeated)
	_end_sheet()
